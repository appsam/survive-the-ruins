"""Extract the original, script-free DEV-PROTO-07 model from a local Studio XML Place."""

import argparse
from pathlib import Path
from xml.etree import ElementTree as ET

MAP_ID = "DEV-PROTO-07"
PART = {
    "Anchored", "CanCollide", "CanQuery", "CanTouch", "CFrame", "Color3uint8",
    "Material", "BottomSurface", "TopSurface", "shape", "size",
}
PROPERTIES = {
    "Model": set(),
    "Part": PART,
    "SpawnLocation": PART | {"Duration", "Enabled", "Neutral"},
    "SurfaceGui": {"Face", "PixelsPerStud", "SizingMode"},
    "TextLabel": {"BackgroundTransparency", "FontFace", "Size", "Text", "TextColor3", "TextScaled"},
}


def export(place: Path, destination: Path) -> None:
    storage = ET.parse(place).getroot().find("./Item[@class='ServerStorage']")
    if storage is None:
        raise ValueError("local authoring Place must contain ServerStorage")
    candidates = [
        item for item in storage.findall("Item")
        if item.findtext("Properties/string[@name='Name']") == MAP_ID
    ]
    if len(candidates) != 1 or candidates[0].get("class") != "Model":
        raise ValueError(f"expected exactly one authored {MAP_ID} model")
    model = candidates[0]

    for index, item in enumerate(model.iter("Item")):
        allowed = PROPERTIES[item.attrib["class"]] | {"AttributesSerialize", "Name"}
        item.set("referent", f"RBX{index:04}")
        properties = item.find("Properties")
        assert properties is not None
        for prop in list(properties):
            if prop.get("name") not in allowed or (prop.get("name") == "AttributesSerialize" and not prop.text):
                properties.remove(prop)
            elif prop.get("name") == "AttributesSerialize":
                prop.text = "".join(prop.text.split())
        properties[:] = sorted(properties, key=lambda prop: prop.attrib["name"])

    root = ET.Element("roblox", {"version": "4"})
    root.append(model)
    ET.indent(root, space="\t")
    result = ET.tostring(root, encoding="utf-8")
    destination.write_bytes(result + b"\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("place", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    export(args.place, args.destination)
