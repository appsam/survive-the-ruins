"""Validate the actual Rojo atlas rectangles, RLE stream and optional C handoff."""
import argparse
import base64
import hashlib
import json
from pathlib import Path
import runpy
import struct
from xml.etree import ElementTree as ET

ROOT = Path(__file__).resolve().parents[3]
ASSETS = ROOT / "assets/source/art-prod-01/ui"
REQUIRED = {"MAT-01", "MAT-03", "TOOL-07", "BOT-01", "FAC-01", "FAC-17", "FAC-20", "FAC-21"}


def check(place, product, manifest_path=ASSETS / "render-manifest.json"):
    folders = [node for node in ET.parse(place).iter("Item") if node.get("class") == "Folder"
               and node.findtext("Properties/string[@name='Name']") == "ProductIcons"]
    folder, = folders
    packed = base64.b64decode(folder.findtext("Item[@class='StringValue']/Properties/string[@name='Value']"), validate=True)
    width, height = struct.unpack_from("<HH", packed)
    assert 0 < width <= 1024 and 0 < height <= 1024
    pixels = bytearray()
    for count, color in struct.iter_unpack("<HI", packed[4:]):
        assert 0 < count and len(pixels) + count * 4 <= width * height * 4
        pixels.extend(struct.pack("<I", color) * count)
    assert len(pixels) == width * height * 4
    manifest = json.loads(manifest_path.read_text())
    assert REQUIRED <= manifest.keys()
    render = runpy.run_path(str(ASSETS / "package_icons.py"))["render"]
    names, origins = set(), set()
    for image in folder.findall("Item[@class='ImageLabel']/Properties"):
        name = image.findtext("string[@name='Name']")
        entry = manifest[name]
        def vector(field):
            vector = image.find(f"Vector2[@name='{field}']")
            return tuple(int(vector.findtext(axis)) for axis in ("X", "Y"))
        x, y = vector("ImageRectOffset")
        w, h = vector("ImageRectSize")
        assert w == h == 144 and x % w == y % h == 0 and 0 <= x <= width-w and 0 <= y <= height-h
        assert name not in names and (x, y) not in origins
        names.add(name)
        origins.add((x, y))
        tile = b"".join(pixels[(row*width+x)*4:(row*width+x+w)*4] for row in range(y,y+h))
        assert min(tile[3::4]) == 0 and max(tile[3::4]) >= 250
        if product:
            for field, digest in (("render","sha256"),("blender","blenderSha256"),("mesh","meshSha256")):
                assert hashlib.sha256((product / entry[field]).read_bytes()).hexdigest() == entry[digest], name
            assert tile == render(product / entry["render"]), name
    assert names == manifest.keys()
    print(f"PASS {len(names)} unique model renders; {width}x{height} RGBA; source comparison={bool(product)}")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("place", type=Path)
    cli.add_argument("--product", type=Path)
    cli.add_argument("--manifest", type=Path, default=ASSETS / "render-manifest.json")
    args = cli.parse_args()
    check(args.place, args.product, args.manifest)
