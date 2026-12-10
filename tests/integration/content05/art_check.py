"""Check the GLB-to-runtime conversion, true skin weights, five motion clips and atlas pixels."""
import base64
from hashlib import sha256
import json
from pathlib import Path
import struct
import sys
from xml.etree import ElementTree
import zlib

ROOT = Path(__file__).resolve().parents[3]
SOURCE = ROOT / "assets/source/skin/content05"
sys.path.insert(0, str(SOURCE))
from design import JOINTS, THEMES
from package_art import glb, packet

def read_json(path):
    return json.loads(path.read_text())

def index(filename):
    root = ElementTree.parse(ROOT / "src/client/art" / filename)
    objects = root.getroot().findall("./Item/Item")
    return {x.findtext("Properties/string[@name='Name']"): x for x in objects}

def file_hash(path):
    return sha256(path.read_bytes()).hexdigest()

def png_pixels(path):
    b = path.read_bytes()
    assert b[:8] == b"\x89PNG\r\n\x1a\n"
    pos, packed = 8, bytearray()
    while pos < len(b):
        size, code = struct.unpack_from(">I4s", b, pos)
        payload = b[pos + 8:pos + 8 + size]
        assert zlib.crc32(code + payload) == struct.unpack_from(">I", b, pos + size + 8)[0]
        if code == b"IHDR":
            width, height, depth, fmt, _, _, _ = struct.unpack(">IIBBBBB", payload)
            assert depth == 8 and fmt == 6
        if code == b"IDAT":
            packed.extend(payload)
        pos += size + 12
    decoded = zlib.decompress(packed)
    row_bytes = width * 4 + 1
    assert len(decoded) == row_bytes * height
    assert all(decoded[i] == 0 for i in range(0, len(decoded), row_bytes))
    return width, height, b"".join(decoded[i+1:i+row_bytes] for i in range(0, len(decoded), row_bytes))

def run():
    manifest = read_json(ROOT / "assets/manifest/content05-art.json")
    assert manifest["robloxAssetId"] is None and manifest["rights"]
    for name, expected in manifest["files"].items():
        assert file_hash(ROOT / name) == expected, name
    definitions = read_json(ROOT / "docs/spec/data/content.json")["definitions"]
    rules = read_json(ROOT / "docs/spec/data/rules.json")
    required = {row["id"] for row in definitions}
    robots = {row["id"] for row in definitions if row["category"] == "ROBOT"}
    mobs = {row["id"] for row in rules["enemies"] + rules["bosses"]}
    themed = {f"{bot}_{theme}" for bot in robots for theme in THEMES}
    rigs = set(THEMES) | robots | themed | mobs
    required |= rigs
    rows = {row["id"]: row for row in manifest["models"]}
    assets, packets, icons = index("Catalog.rbxmx"), index("MeshPackets.rbxmx"), index("Icons.rbxmx")
    pixels = icons.pop("Pixels").findtext("Properties/string[@name='Value']")
    assert required == rows.keys() == assets.keys() == packets.keys() == icons.keys()
    assert len(rows) == len(manifest["models"]) == len(list((SOURCE/"exports").glob("*.glb")))
    max_tris = 0
    for key, row in rows.items():
        path = ROOT / row["export"]
        assert path.stem == key and file_hash(path) == row["sha256"]
        coords, faces, rest = glb(path)
        assert len(coords) == row["vertices"] and len(faces) == row["triangles"]
        assert 0 < len(faces) < 3000
        max_tris = max(max_tris, len(faces))
        assert all(len(set(tri[:3])) == 3 for tri in faces), key
        assert len(rest) == row["bones"] == (6 if key in rigs else 0)
        if rest:
            assert set(rest) == set(JOINTS) and {v[3] for v in coords} == set(range(6)), key
        expected = packet(coords, faces, rest)
        assert expected == packets[key].findtext("Properties/string[@name='Value']"), key
        parts = assets[key].findall(".//Item[@class='Part']")
        assert parts
        for part in parts:
            for flag in ("Anchored","CanQuery","CanTouch","CanCollide"):
                assert part.findtext(f"Properties/bool[@name='{flag}']") == ("true" if flag=="Anchored" else "false")

    width, height, png = png_pixels(SOURCE / "icons.png")
    rle = base64.b64decode(pixels, validate=True)
    assert struct.unpack_from("<HH", rle) == (width,height)
    decoded = bytearray()
    for length, color in struct.iter_unpack("<H4s", rle[4:]):
        assert length > 0
        decoded.extend(color * length)
    assert bytes(decoded) == png
    tiles = set()
    for key, row in rows.items():
        props = icons[key].find("Properties")
        offset = props.find("Vector2[@name='ImageRectOffset']")
        x,y,w,h = row["tile"]
        assert (int(offset.findtext("X")),int(offset.findtext("Y"))) == (x,y)
        assert (x,y) not in tiles and 0 <= x < width and 0 <= y < height
        tiles.add((x,y))
        tile = b"".join(png[4*(j*width+x):4*(j*width+x+w)] for j in range(y,y+h))
        assert tile[3::4].count(255) > 100 and tile[3::4].count(0) > 100, key

    motion = (SOURCE / "WorkerMotions.glb").read_bytes()
    header_size = struct.unpack_from("<I",motion,12)[0]
    d = json.loads(motion[20:20+header_size])
    vertex_data = motion[28+header_size:]
    tracks = read_json(ROOT / "src/client/art/Motions.json")
    assert {a["name"] for a in d["animations"]} == set(manifest["animationClips"]) == set(tracks)
    for action in d["animations"]:
        targets = {d["nodes"][c["target"]["node"]]["name"] for c in action["channels"]}
        assert targets == set(JOINTS)
        arm = next(c for c in action["channels"] if d["nodes"][c["target"]["node"]]["name"] == "ArmR"
                   and c["target"]["path"] == "rotation")
        output = d["accessors"][action["samplers"][arm["sampler"]]["output"]]
        view = d["bufferViews"][output["bufferView"]]
        offset = view.get("byteOffset",0) + output.get("byteOffset",0)
        assert output["componentType"] == 5126 and output["type"] == "VEC4"
        quats = [struct.unpack_from("<4f",vertex_data,offset+view.get("byteStride",16)*i)
                 for i in range(output["count"])]
        assert max(max(col)-min(col) for col in zip(*quats)) > .1, action["name"]
        assert all(len(r) == 11 for r in tracks[action["name"]])
        assert all(a[0] < b[0] for a,b in zip(tracks[action["name"]],tracks[action["name"]][1:]))
    print(f"PASS {len(required)} GLBs and icons, {len(rigs)} six-joint weighted rigs, "
          f"{len(tracks)} authored clips, {width}×{height} pixel-identical atlas, max {max_tris} triangles/model")

if __name__ == "__main__":
    run()
