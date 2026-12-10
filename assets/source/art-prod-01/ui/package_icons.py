"""Build an unpublished Rojo atlas from the product team's transparent Blender renders."""
import argparse
import base64
import hashlib
import itertools
import json
import math
from pathlib import Path
import re
import struct
import subprocess
from tempfile import TemporaryDirectory
from xml.etree import ElementTree as ET

CELL = 144


def render(path):
    command = ["ffmpeg", "-v", "error", "-i", str(path), "-frames:v", "1", "-vf",
               f"format=rgba,scale={CELL}:{CELL}:force_original_aspect_ratio=decrease:flags=lanczos,pad={CELL}:{CELL}:(ow-iw)/2:(oh-ih)/2:color=black@0",
               "-f", "rawvideo", "-pix_fmt", "rgba", "pipe:1"]
    data = subprocess.check_output(command)
    if len(data) != CELL * CELL * 4 or not any(data[3::4]):
        raise ValueError(f"No visible render in {path}")
    return data


def pack(mapping, source, target):
    columns = math.ceil(math.sqrt(len(mapping)))
    width = columns * CELL
    height = math.ceil(len(mapping) / columns) * CELL
    if max(width, height) > 1024:
        raise ValueError("Too many icons for one editable atlas")
    rgba = bytearray(width * height * 4)
    root = ET.Element("roblox", version="4")
    folder = ET.SubElement(root, "Item", {"class": "Folder"})
    props = ET.SubElement(folder, "Properties")
    ET.SubElement(props, "string", name="Name").text = target.stem
    for index, (content_id, entry) in enumerate(sorted(mapping.items())):
        if not re.fullmatch(r"[A-Z]+-[A-Z0-9]+", content_id):
            raise ValueError(content_id)
        path = source / entry["render"]
        if hashlib.sha256(path.read_bytes()).hexdigest() != entry["sha256"]:
            raise ValueError(f"Render hash mismatch for {content_id}")
        tile = render(path)
        x, y = index % columns * CELL, index // columns * CELL
        for row in range(CELL):
            offset = ((y + row) * width + x) * 4
            rgba[offset:offset + CELL * 4] = tile[row * CELL * 4:(row + 1) * CELL * 4]
        props = ET.SubElement(ET.SubElement(folder, "Item", {"class": "ImageLabel"}), "Properties")
        ET.SubElement(props, "string", name="Name").text = content_id
        for name, a, b in (("ImageRectOffset", x, y), ("ImageRectSize", CELL, CELL)):
            vec = ET.SubElement(props, "Vector2", name=name)
            ET.SubElement(vec, "X").text = str(a)
            ET.SubElement(vec, "Y").text = str(b)
    payload = bytearray(struct.pack("<HH", width, height))
    for pixel, group in itertools.groupby(struct.iter_unpack("<I", rgba)):
        count = sum(1 for _ in group)
        while count:
            chunk = min(count, 65535)
            payload.extend(struct.pack("<HI", chunk, pixel[0]))
            count -= chunk
    props = ET.SubElement(ET.SubElement(folder, "Item", {"class": "StringValue"}), "Properties")
    ET.SubElement(props, "string", name="Name").text = "Pixels"
    ET.SubElement(props, "string", name="Value").text = base64.b64encode(payload).decode("ascii")
    ET.ElementTree(root).write(target, encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--console", action="store_true", help="rebuild the original nine-slice frame")
    for name in ("manifest", "source", "target"):
        parser.add_argument(name, type=Path, nargs="?")
    args = parser.parse_args()
    if args.console:
        here = Path(__file__).resolve().parent
        with TemporaryDirectory() as temp:
            icon = Path(temp) / "console.png"
            subprocess.run(["rsvg-convert", str(here / "console.svg"), "-o", str(icon)], check=True)
            frame = {"CASING-01": {"render": icon.name, "sha256": hashlib.sha256(icon.read_bytes()).hexdigest()}}
            pack(frame, icon.parent, here.parents[3] / "src/client/art/ConsoleFrame.rbxmx")
    elif args.manifest and args.source and args.target:
        pack(json.loads(args.manifest.read_text()), args.source, args.target)
    else:
        parser.error("supply MANIFEST SOURCE TARGET or --console")
