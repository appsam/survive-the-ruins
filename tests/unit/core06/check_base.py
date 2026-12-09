"""Check the built CORE-06 server and client and run the composed contracts."""

import runpy
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from xml.etree import ElementTree

unit = Path(__file__).resolve().parents[1]
here = Path(__file__).resolve().parent


def check_client(place: Path) -> None:
    root = ElementTree.parse(place).getroot()
    server = root.find("Item[@class='ServerScriptService']/Item")
    assert server is not None
    assert {item.findtext("Properties/string[@name='Name']") for item in server.findall("Item[@class='Script']")} == {"Main"}
    script = root.find("Item[@class='StarterPlayer']/Item[@class='StarterPlayerScripts']/Item/Item[@class='LocalScript']")
    assert script is not None, "client bootstrap must be a LocalScript"
    source = script.findtext("Properties/ProtectedString[@name='Source']") or script.findtext(
        "Properties/string[@name='Source']"
    )
    assert source and "CoreRemotes" in source and "RuntimeData" not in source
    with TemporaryDirectory() as folder:
        path = Path(folder) / "Bootstrap.client.luau"
        path.write_text(source, encoding="utf-8")
        subprocess.run(["luau-compile", str(path)], stdout=subprocess.DEVNULL, check=True)


def run(place: Path, *extra_tests: Path) -> None:
    check_client(place)
    sys.path.insert(0, str(unit / "core02"))
    from check_place import read_modules
    modules = read_modules(ElementTree.parse(place).getroot())
    assert 'require("./WorldService")' not in modules["ServerScriptService/Server/services/SaveService"]
    check = runpy.run_path(str(unit / "core05" / "check_save.py"))["check"]
    check(place, unit / "review_fix02" / "review02_spec.luau", here / "integration_spec.luau", *extra_tests)


if __name__ == "__main__":
    assert len(sys.argv) == 2, "usage: check_base.py build/core06.rbxlx"
    run(Path(sys.argv[1]))
