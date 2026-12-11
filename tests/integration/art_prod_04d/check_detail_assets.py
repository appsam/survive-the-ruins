"""Verify the exact image each content ID can decode from StarterPlayerScripts."""
import argparse
import base64
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
import struct
import subprocess
from xml.etree import ElementTree as ET
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[3]
EDGE, RAW_BYTES = 512, 4+512*512*4


def hash_bytes(data):
    return sha256(data).hexdigest()


def named(element):
    return element.findtext("Properties/string[@name='Name']")


def assert_frame_size(packet):
    assert packet[:4] == bytes.fromhex("28b52ffd"), "single zstd frame magic"
    flags = packet[4]
    single = bool(flags & 0x20)
    dict_size = [0,1,2,4][flags & 3]
    field = (1 if single else 0,2,4,8)[flags >> 6]
    offset = 5 + (0 if single else 1) + dict_size
    size = int.from_bytes(packet[offset:offset+field], "little") + (256 if field == 2 else 0)
    assert field and size == RAW_BYTES, "explicit decoded length"


def raw_png(png):
    assert png[:8] == b"\x89PNG\r\n\x1a\n" and png[12:16] == b"IHDR"
    assert struct.unpack_from(">II2B", png, 16) == (EDGE,EDGE,8,6)
    return subprocess.check_output(["ffmpeg","-v","error","-i","pipe:0","-frames:v","1",
                                    "-f","rawvideo","-pix_fmt","rgba","pipe:1"], input=png)


def bounds(pixels, threshold):
    alpha = pixels[3::4]
    rows = [alpha[y*EDGE:(y+1)*EDGE] for y in range(EDGE)]
    cols = [alpha[x::EDGE] for x in range(EDGE)]
    y = [i for i,line in enumerate(rows) if max(line) >= threshold]
    x = [i for i,line in enumerate(cols) if max(line) >= threshold]
    assert min(alpha)==0 and max(alpha)==255 and len(y) and len(x)
    return [x[0],y[0],x[-1]+1,y[-1]+1]


def find_folder(path):
    for _,element in ET.iterparse(path, events=("end",)):
        if element.tag=="Item" and element.get("class")=="Folder" and named(element)=="DetailPlates":
            return element
    raise AssertionError(f"Missing DetailPlates folder in {path}")


def chunks(group):
    values = sorted(group.findall("Item"), key=named)
    for i, val in enumerate(values,1):
        assert val.get("class") == "StringValue" and named(val) == f"Pixels{i:03}", named(group)
        text = val.findtext("Properties/string[@name='Value']")
        assert 0 < len(text) <= 80000
        yield base64.b64decode(text, validate=True)


def run(repo, generated, c_product, place):
    ui = generated/"assets/source/art-prod-04/ui"
    manifest = json.loads((ui/"detail-manifest.json").read_text())
    ids = set(json.loads((repo/"assets/source/art-prod-03/ui/render-sources.json").read_text())["items"])
    catalog = json.loads((repo/"docs/spec/data/content.json").read_text())["definitions"]
    assert {item["id"] for item in catalog} <= ids
    assert len(ids) == manifest["assets"] == 165 and ids == manifest["items"].keys()
    packet_file = generated/"src/client/art/DetailPlates.rbxmx"
    assert hash_bytes(packet_file.read_bytes()) == manifest["packetSha256"]
    original_zip = ui/manifest["originals"]
    assert hash_bytes(original_zip.read_bytes()) == manifest["originalsSha256"]
    c_map = ui/manifest["C04"]["mapping"]
    assert hash_bytes(c_map.read_bytes()) == manifest["C04"]["mappingSha256"]
    c_details = json.loads(c_map.read_text())
    assert set(c_details) == {"MAT-01","MAT-03","TOOL-07"}
    groups = find_folder(place or packet_file).findall("Item")
    assert len(groups) == len(ids) and {named(g) for g in groups} == ids
    seen_sources = {}
    counts = Counter()
    sizes = []
    with ZipFile(original_zip) as originals:
        assert len(originals.namelist())==len(ids) and set(originals.namelist())=={i+".png" for i in ids}
        for group in groups:
            key = named(group)
            row = manifest["items"][key]
            counts[row["source"]] += 1
            assert group.get("class") == "Folder" and row["id"] == key
            pieces = list(chunks(group))
            data = b"".join(pieces)
            assert len(pieces)==row["chunkCount"] and len(data)==row["compressedBytes"]
            assert hash_bytes(data)==row["compressedSha256"]
            assert_frame_size(data)
            raw = subprocess.check_output(["zstd","-d","-q","--stdout"], input=data)
            assert len(raw)==RAW_BYTES and struct.unpack_from("<HH",raw)==(EDGE,EDGE)
            original = originals.read(key+".png")
            assert hash_bytes(original)==row["pngSha256"]
            expected = raw_png(original)
            assert raw[4:]==expected and hash_bytes(expected)==row["rgbaSha256"], key
            measured = bounds(expected, 1 if key in c_details else 16)
            assert measured == row["alphaBounds"], (key, measured, row["alphaBounds"])
            l,t,r,b = measured
            assert abs(max(r-l,b-t) - .84*EDGE) < 3, key
            assert max(abs((r+l-EDGE)/2), abs((t+b-EDGE)/2)) <= 2, key
            if key in c_details:
                c = c_details[key]
                assert (row["pngSha256"],row["meshSha256"],row["blendSha256"]) == (
                    c["images"]["detail"]["sha256"],c["glbSHA256"],c["sourceBlendSHA256"])
                assert row["suppliedMaster"] == c["images"]["master"]
            else:
                assert 1 <= row["cameraPasses"] <= 4 and row["orthoScale"] > 0
            base = repo if row["source"]=="D05" else c_product
            if base:
                for field in ("mesh","blend"):
                    path = base/row[field]
                    if path not in seen_sources:
                        seen_sources[path] = hash_bytes(path.read_bytes())
                    assert seen_sources[path] == row[field+"Sha256"], path
            sizes.append(len(data))
    assert counts == manifest["sources"] == {"D05":153,"C03":9,"C04":3}
    print(f"PASS {len(groups)} native 512px plates, {len(catalog)} canonical IDs, {sum(counts.values())-len(catalog)} presentation IDs, "
          f"{sum(sizes):,} zstd bytes; every RGBA pixel, alpha contour, original PNG, header and chunk verified.")
    print(f"Verified {len(seen_sources)} available original model/source files; "
          f"C04 supplied bytes identical for {', '.join(sorted(c_details))}.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo",type=Path,default=ROOT)
    parser.add_argument("--generated",type=Path)
    parser.add_argument("--c-product",type=Path)
    parser.add_argument("--place",type=Path,help="Verify decoded values in the built XML place")
    args = parser.parse_args()
    run(args.repo,args.generated or args.repo,args.c_product,args.place)
