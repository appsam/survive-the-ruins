"""Archive the original PNGs and pack each into an independent local Studio frame."""
import argparse
import base64
import hashlib
import json
from pathlib import Path
import struct
import subprocess
from xml.etree import ElementTree as ET
from zipfile import ZipFile, ZipInfo, ZIP_STORED

EDGE = 512
CHUNK = 60000
C_ARCHIVE = "ae94f73cf3994add4207bf59b4a6f2b4800cd7927ac1bb46b7bdca5fac9b3f55"
C_MAPPING = "5ca2b30ed9b8eccf17b75d2794fd2bc1b10a607787ea6838cb1ead9102b05650"
FROZEN_D = "45c4b84e545a6c1415decffaaeb0b6bd5e5a447d"


def sha(data):
    return hashlib.sha256(data).hexdigest()


def png_rgba(data):
    if not data.startswith(b"\x89PNG\r\n\x1a\n") or data[12:16] != b"IHDR":
        raise ValueError("Invalid source PNG")
    if struct.unpack_from(">II2B", data, 16) != (EDGE, EDGE, 8, 6):
        raise ValueError("Expected a native 512 × 512 RGBA8 image")
    pixels = subprocess.check_output(["ffmpeg", "-v", "error", "-i", "pipe:0", "-frames:v", "1",
                                      "-f", "rawvideo", "-pix_fmt", "rgba", "pipe:1"], input=data)
    if len(pixels) != EDGE * EDGE * 4:
        raise ValueError("Incomplete PNG")
    return pixels


def node(parent, kind, name):
    child = ET.SubElement(parent, "Item", {"class": kind})
    props = ET.SubElement(child, "Properties")
    ET.SubElement(props, "string", name="Name").text = name
    return child, props


def frame(parent, key, pixels):
    raw = struct.pack("<HH", EDGE, EDGE) + pixels
    compressed = subprocess.check_output(["zstd","-q","-12","--stdout",f"--stream-size={len(raw)}"],input=raw)
    folder, _ = node(parent, "Folder", key)
    pieces = 0
    for offset in range(0, len(compressed), CHUNK):
        pieces += 1
        _, props = node(folder, "StringValue", f"Pixels{pieces:03}")
        blob = compressed[offset:offset+CHUNK]
        ET.SubElement(props, "string", name="Value").text = base64.b64encode(blob).decode("ascii")
    return {"rgbaSha256": sha(pixels), "compressedBytes":len(compressed),
            "compressedSha256":sha(compressed), "chunkCount":pieces}


def approved(c_zip, source_dir):
    if sha(c_zip.read_bytes()) != C_ARCHIVE:
        raise ValueError("Unapproved C PNG archive")
    rows = {}
    with ZipFile(c_zip) as archive:
        source = archive.read("03_UI/mapping.json")
        if sha(source) != C_MAPPING:
            raise ValueError("Unapproved C mapping")
        mapping = json.loads(source)
        if set(mapping) != {"MAT-01","MAT-03","TOOL-07"}:
            raise ValueError("Invalid C IDs")
        for key, entry in mapping.items():
            image = entry["images"]["detail"]
            data = archive.read("03_UI/" + image["path"])
            if image["sha256"] != sha(data) or image["px"] != EDGE:
                raise ValueError(key)
            rows[key] = (entry, data)
        (source_dir/"c04-icon-mapping.json").write_bytes(source)
    return rows


def pack(repo, rendered, c_zip, out_repo):
    ui = out_repo/"assets/source/art-prod-04/ui"
    target = out_repo/"src/client/art/DetailPlates.rbxmx"
    ui.mkdir(parents=True, exist_ok=True)
    target.parent.mkdir(parents=True, exist_ok=True)
    replacements = approved(c_zip, ui)
    c_inputs = json.loads(Path(__file__).with_name("c03-sources.json").read_text())
    d03 = json.loads((repo/"assets/source/art-prod-03/ui/render-sources.json").read_text())
    xml = ET.Element("roblox", version="4")
    root, _ = node(xml, "Folder", "DetailPlates")
    archive_name = ui/"detail-pngs.zip"
    items = {}
    with ZipFile(archive_name.with_suffix(".zip.new"), "w", compression=ZIP_STORED) as originals:
        for key in sorted(d03["items"]):
            record = json.loads((rendered/"proofs"/(key+".json")).read_text())
            if key in c_inputs["items"]:
                frozen = c_inputs["items"][key]
                if any(record[k] != frozen[k] for k in ("mesh","blend","meshSha256","blendSha256")):
                    raise ValueError("C03 source differs from approved commit: "+key)
            if key in replacements:
                entry, data = replacements[key]
                image = entry["images"]["detail"]
                if (record["meshSha256"],record["blendSha256"]) != (entry["glbSHA256"],entry["sourceBlendSHA256"]):
                    raise ValueError("Frozen C mesh/master differs for "+key)
                for field in ("orthoScale","cameraPasses"):
                    record.pop(field)
                record.update(source="C04", pngSha256=image["sha256"], alphaBounds=image["alphaBounds"],
                              sourceImage="03_UI/"+image["path"], suppliedMaster=entry["images"]["master"])
            else:
                data = (rendered/"plates"/(key+".png")).read_bytes()
                if record["pngSha256"] != sha(data):
                    raise ValueError("Render digest differs for "+key)
            archive_entry = ZipInfo(key+".png", date_time=(1980,1,1,0,0,0))
            archive_entry.external_attr = 0o100644 << 16
            originals.writestr(archive_entry, data)
            pixels = png_rgba(data)
            record.update(frame(root, key, pixels))
            items[key] = record
    archive_name.with_suffix(".zip.new").replace(archive_name)
    temporary = target.with_suffix(".rbxmx.new")
    ET.ElementTree(xml).write(temporary, encoding="utf-8")
    temporary.replace(target)
    counts = {key:sum(row["source"]==key for row in items.values()) for key in ("D05","C03","C04")}
    manifest = {
        "assets":len(items), "sources":counts, "originals":"detail-pngs.zip",
        "originalsSha256":sha(archive_name.read_bytes()), "packetSha256":sha(target.read_bytes()),
        "rights":"Project-owned Blender models and materials. C04 images supplied by Session C. No external media or permanent asset IDs.",
        "sourceRoots":{"D05":{"revision": FROZEN_D,"prefix":""},
                       "C03":{"revision":c_inputs["revision"],"prefix":c_inputs["root"],"ledger":"c03-sources.json"}},
        "C04":{"inputArchive":"C04-icons.zip","sha256":C_ARCHIVE,"mapping":"c04-icon-mapping.json",
               "mappingSha256":C_MAPPING,"modelSource":"C03"},
        "D04Render":{"source":"render_detail.py","blender":"5.2.5 LTS","camera":"Orthographic",
                     "direction":[.85,-1.12,.83],"engine":"Cycles CPU","samples":12,"maxBounces":4,
                     "transfer":"AgX","background":"transparent","size":[512,512],"targetContour":.84,
                     "measurement":"D renders use alpha >= 16, C supplies original nonzero-alpha bounds. Rectangle max edges are exclusive."},
        "encoding":{"image":"RGBA8 sRGB straight alpha","header":"uint16_le width, uint16_le height",
                    "level":12,"encodedRawBytes":EDGE*EDGE*4+4,"maximumCompressedChunkBytes":CHUNK,
                    "order":"ascending Pixels001, Pixels002, ...; decode Base64 separately before concatenation"},
        "items":items,
    }
    (ui/"detail-manifest.json").write_text(json.dumps(manifest, indent=2, sort_keys=True)+"\n")
    print(json.dumps({"models":len(items),"sources":counts,"archiveBytes":archive_name.stat().st_size,
                      "packetBytes":target.stat().st_size,"archiveSha256":manifest["originalsSha256"]}))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("repo","rendered","c_zip","out_repo"):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    pack(args.repo,args.rendered,args.c_zip,args.out_repo)
