"""Build the unpublished charging-only Studio place from an ordinary Rojo build."""

import argparse
from pathlib import Path
from xml.etree import ElementTree as ET

HERE = Path(__file__).resolve().parent


def named(parent, name):
    return next(item for item in parent.findall("Item")
                if item.findtext("Properties/string[@name='Name']") == name)


def source(item):
    return item.find("Properties/*[@name='Source']")


def inject(parent, name, kind, file):
    item = ET.SubElement(parent, "Item", {"class": kind, "referent": f"RBXCharge{name}"})
    props = ET.SubElement(item, "Properties")
    ET.SubElement(props, "string", {"name": "Name"}).text = name
    ET.SubElement(props, "ProtectedString", {"name": "Source"}).text = (HERE / file).read_text()


def build(source_place: Path, destination: Path):
    assert source_place.resolve() != destination.resolve()
    tree = ET.parse(source_place)
    server = named(tree.find("Item[@class='ServerScriptService']"), "Server")
    main = source(named(server, "Main"))
    marker = "type Binding = {"
    assert main.text.count(marker) == 1
    main.text = main.text.split(marker)[0] + """
require("./ChargeFixture").attach({
    map = geometry, spawn = spawn, computePath = computePath, project = projectWorld,
})
"""
    # Expose the actual robot and facilities ports only inside the isolated fixture place.
    vertical = source(named(named(server, "bootstrap"), "VerticalWorld"))
    marker = "planners = planners, inventoryAccess = accessInventory, beforeCommand = settle, step = step,"
    assert vertical.text.count(marker) == 1
    vertical.text = vertical.text.replace(marker, marker + "\n\t\tchargeRobot = robot, chargeFacilities = supplyFacilities,")
    inject(server, "ChargeFixture", "ModuleScript", "ChargeFixture.luau")

    scripts = tree.find("Item[@class='StarterPlayer']/Item[@class='StarterPlayerScripts']")
    bootstrap = named(named(scripts, "Client"), "Bootstrap")
    ET.SubElement(bootstrap.find("Properties"), "bool", {"name": "Disabled"}).text = "true"
    inject(scripts, "ChargeFixtureUI", "LocalScript", "ChargeFixture.client.luau")
    tree.write(destination, encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    options = parser.parse_args()
    build(options.source, options.destination)
