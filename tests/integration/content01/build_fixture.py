"""Package A contract cases and real Workspace raycast trials in a local QA Place."""
import argparse
from pathlib import Path
from xml.etree import ElementTree as ET

HERE = Path(__file__).resolve().parent
UNIT = HERE.parents[1] / "unit"


def build(source: Path, destination: Path) -> None:
    if source.resolve() == destination.resolve():
        raise ValueError("Use a separate local fixture Place")
    tree = ET.parse(source)
    storage = tree.find("Item[@class='ServerStorage']")
    assert storage is not None
    folder = ET.SubElement(storage, "Item", {"class": "Folder", "referent": "CONTENT01"})
    ET.SubElement(ET.SubElement(folder, "Properties"), "string", {"name": "Name"}).text = "Content01"
    for name, path, suffix in (
        ("FakeDataStore", UNIT / "core05/FakeDataStore.luau", ""),
        ("EnemyCases", UNIT / "proto02/enemy_spec.luau", "\nreturn fixture"),
        ("CombatCases", UNIT / "proto01/proto01_spec.luau", "\nreturn fixture"),
        ("StudioCases", HERE / "StudioCases.luau", ""),
    ):
        item = ET.SubElement(folder, "Item", {"class": "ModuleScript", "referent": "CONTENT01" + name})
        props = ET.SubElement(item, "Properties")
        ET.SubElement(props, "string", {"name": "Name"}).text = name
        ET.SubElement(props, "ProtectedString", {"name": "Source"}).text = path.read_text() + suffix
    tree.write(destination, encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    build(args.source, args.destination)
