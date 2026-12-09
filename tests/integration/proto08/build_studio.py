"""Assemble an unpublished PROTO-08 QA place from the standard Rojo output."""

import argparse
import runpy
from pathlib import Path
from xml.etree import ElementTree as ET

HERE = Path(__file__).resolve().parent
insert = runpy.run_path(str(HERE.parent / "core06" / "build_probe.py"))["insert"]


def build(source: Path, target: Path) -> None:
    assert source.resolve() != target.resolve()
    place = ET.parse(source)
    root = place.getroot()
    server = root.find("Item[@class='ServerScriptService']/Item")
    client = root.find("Item[@class='StarterPlayer']/Item[@class='StarterPlayerScripts']/Item")
    replicated = root.find("Item[@class='ReplicatedStorage']")
    assert server is not None and client is not None and replicated is not None

    main = next(item for item in server.findall("Item[@class='Script']")
                if item.findtext("Properties/string[@name='Name']") == "Main")
    script = next(prop for prop in main.find("Properties") if prop.get("name") == "Source")
    assert script.text and script.text.count("local spawnXZ = Data.mapBuildings.spawnXZ") == 1
    assert script.text.count("floor.Parent = workspace") == 1
    script.text = script.text.replace("local spawnXZ = Data.mapBuildings.spawnXZ", "local spawnXZ = { 0, 100 }")
    script.text = script.text.replace("floor.Parent = workspace", "floor:Destroy()")

    publish = "publish = function(sync) if player.Parent == Players then stateSync:FireClient(player, sync) end end,"
    assert script.text.count(publish) == 1
    script.text = script.text.replace("local controller = ServerSession.new({", "local skipped = false\n\tlocal controller = ServerSession.new({")
    script.text = script.text.replace(publish, """publish = function(sync)
            if not skipped and sync.kind == "SESSION" then
                skipped = true
                print("[P08 CORE] dropped first SESSION for owner recovery test")
            elseif player.Parent == Players then
                stateSync:FireClient(player, sync)
            end
        end,""")

    fixture = ET.SubElement(replicated, "Item", {"class": "Folder", "referent": "RBXPROTO08Fixture"})
    properties = ET.SubElement(fixture, "Properties")
    ET.SubElement(properties, "string", {"name": "Name"}).text = "Proto08Fixture"
    exchange = ET.SubElement(fixture, "Item", {"class": "RemoteEvent", "referent": "RBXPROTO08Exchange"})
    properties = ET.SubElement(exchange, "Properties")
    ET.SubElement(properties, "string", {"name": "Name"}).text = "Exchange"
    insert(server, "Script", "Proto08MockPorts", HERE / "MockPorts.server.luau")
    insert(client, "LocalScript", "Proto08Probe", HERE / "StudioProbe.client.luau")
    place.write(target, encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("target", type=Path)
    args = parser.parse_args()
    build(args.source, args.target)
