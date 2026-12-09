"""Build an isolated unpublished engine fixture from the ordinary Rojo place."""

import argparse
from pathlib import Path
from xml.etree import ElementTree as ET

HERE = Path(__file__).resolve().parent


def build(source: Path, destination: Path) -> None:
    assert source.resolve() != destination.resolve()
    tree = ET.parse(source)
    server = tree.find("Item[@class='ServerScriptService']/Item")
    assert server is not None
    main = next(item for item in server.findall("Item[@class='Script']")
                if item.findtext("Properties/string[@name='Name']") == "Main")
    body = main.find("Properties/ProtectedString[@name='Source']")
    if body is None:
        body = main.find("Properties/string[@name='Source']")
    assert body is not None and body.text
    marker = "local store = MemoryDataStore(unixMs)"
    clock = "activeMs = function() return os.clock() * 1000 end"
    assert body.text.count(marker) == body.text.count(clock) == 1
    body.text = body.text.replace(marker, marker + """
local EngineFixture = require("./EngineFixture")
local fixtureClock = EngineFixture.clock(os.clock)
""").replace(clock, "activeMs = fixtureClock.read")
    body.text += """
EngineFixture.attach(script, {
    clock = fixtureClock,
    binding = function() return binding end,
    reconnect = function()
        local entry = assert(binding)
        assert(not entry.closing)
        close(entry)
        start(entry.player)
    end,
    revive = function(position)
        return safeRevivePosition(assert(binding).player, position)
    end,
})
"""
    fixture = ET.SubElement(server, "Item", {"class": "ModuleScript", "referent": "RBXProto10EngineFixture"})
    props = ET.SubElement(fixture, "Properties")
    ET.SubElement(props, "string", {"name": "Name"}).text = "EngineFixture"
    ET.SubElement(props, "ProtectedString", {"name": "Source"}).text = (HERE / "EngineFixture.luau").read_text()
    tree.write(destination, encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    options = parser.parse_args()
    build(options.source, options.destination)
