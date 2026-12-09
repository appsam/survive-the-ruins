"""Add isolated Studio probes to a disposable Rojo Place."""

import sys
from pathlib import Path
from xml.etree import ElementTree as ET

repo = Path(__file__).resolve().parents[3]
here = Path(__file__).resolve().parent


def insert(parent: ET.Element, class_name: str, name: str, path: Path) -> None:
    item = ET.SubElement(parent, "Item", {"class": class_name, "referent": f"RBXCORE06{name}"})
    properties = ET.SubElement(item, "Properties")
    ET.SubElement(properties, "string", {"name": "Name"}).text = name
    ET.SubElement(properties, "ProtectedString", {"name": "Source"}).text = path.read_text()
    if class_name != "ModuleScript":
        ET.SubElement(properties, "bool", {"name": "Disabled"}).text = "false"


if __name__ == "__main__":
    assert len(sys.argv) == 3, "usage: build_probe.py build/core06.rbxlx build/core06-studio-probe.rbxlx"
    source, target = map(Path, sys.argv[1:])
    assert source.resolve() != target.resolve(), "use a separate disposable output Place"
    place = ET.parse(source)
    root = place.getroot()
    server = root.find("Item[@class='ServerScriptService']/Item")
    client = root.find("Item[@class='StarterPlayer']/Item[@class='StarterPlayerScripts']/Item")
    assert server is not None and client is not None
    insert(server, "ModuleScript", "FakeDataStore", repo / "tests/unit/core05/FakeDataStore.luau")
    insert(server, "Script", "Core06Probe", repo / "tests/unit/core06/integration_spec.luau")
    insert(client, "LocalScript", "StudioProbe", here / "StudioProbe.client.luau")
    place.write(target, encoding="utf-8")
