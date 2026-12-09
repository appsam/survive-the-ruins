"""Add a setup/read-only observation port to a disposable local PROTO-10 Place."""

import argparse
import runpy
from pathlib import Path
from tempfile import TemporaryDirectory
from xml.etree import ElementTree as ET

HERE = Path(__file__).resolve().parent
engine_fixture = runpy.run_path(str(HERE.parent / "proto10" / "build_t2_fixture.py"))["build"]
insert = runpy.run_path(str(HERE.parent / "core06" / "build_probe.py"))["insert"]


def build(source: Path, target: Path) -> None:
    assert source.resolve() != target.resolve(), "use a separate disposable Place"
    with TemporaryDirectory() as folder:
        temp = Path(folder) / "engine.rbxlx"
        engine_fixture(source, temp)
        place = ET.parse(temp)
    server = place.find("Item[@class='ServerScriptService']/Item")
    assert server is not None
    main = next(script for script in server.findall("Item[@class='Script']")
                if script.findtext("Properties/string[@name='Name']") == "Main")
    prop = next(node for node in main.find("Properties") if node.get("name") == "Source")
    code = prop.text
    module = 'local EngineFixture = require("./EngineFixture")'
    result = "commandResult:FireClient(player, reply)"
    for marker in (module, result):
        assert code.count(marker) == 1, marker
    code = code.replace(module, module + '\nlocal MobileFixture = require("./MobileFixture")')
    code = code.replace(result, 'MobileFixture.record(raw, reply)\n\t\t' + result)
    prop.text = code + "\nMobileFixture.attach(script, function() return binding end, fixtureClock)\n"
    insert(server, "ModuleScript", "MobileFixture", HERE / "MobileFixture.luau")
    place.write(target, encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("target", type=Path)
    settings = parser.parse_args()
    build(settings.source, settings.target)
