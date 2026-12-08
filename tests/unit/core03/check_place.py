# /// script
# requires-python = ">=3.12"
# dependencies = []
# ///
"""Compile the built Roblox entry point and run CORE-02/03 with built modules."""

import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from xml.etree import ElementTree

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "core02"))
from check_place import REQUIRE, REQUIRE_CALL, main, read_modules


def check_bootstrap(place: Path) -> None:
    root = ElementTree.parse(place).getroot()
    scripts = [
        script
        for server in root.findall("Item[@class='ServerScriptService']/Item[@class='Folder']")
        if server.findtext("Properties/string[@name='Name']") == "Server"
        for script in server.findall("Item[@class='Script']")
        if script.findtext("Properties/string[@name='Name']") == "Main"
    ]
    assert len(scripts) == 1, "Main must be a server Script under ServerScriptService/Server"
    script = scripts[0]
    source = script.findtext("Properties/ProtectedString[@name='Source']")
    if source is None:
        source = script.findtext("Properties/string[@name='Source']")
    assert source, "Main has no source"
    modules = read_modules(root)
    imports = REQUIRE.findall(source)
    assert len(imports) == len(REQUIRE_CALL.findall(source))
    for name in imports:
        assert name.startswith("./") and f"ServerScriptService/Server/{name[2:]}" in modules, name
    with TemporaryDirectory() as folder:
        file = Path(folder) / "Main.server.luau"
        file.write_text(source, encoding="utf-8")
        subprocess.run(["luau-compile", str(file)], stdout=subprocess.DEVNULL, check=True)
    print("Compiled Rojo server entry point and verified its require targets.", flush=True)


if __name__ == "__main__":
    assert len(sys.argv) == 2, "usage: python3 tests/unit/core03/check_place.py build/core-03.rbxlx"
    place = Path(sys.argv[1])
    check_bootstrap(place)
    main(place, Path(__file__).with_name("world_spec.luau"))
