"""Run the pinned CONTENT-02 BuildingService against the C product without changing its checkout."""
import runpy
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from xml.etree import ElementTree

HERE = Path(__file__).resolve().parent
UNIT = HERE.parents[1] / "unit"
B_HEAD = "122600e7793b3d6bc5b81ce84bcce65425203a48"


def check(product: Path) -> None:
    place = ElementTree.parse(product)
    building, = (m for m in place.iter("Item") if m.get("class") == "ModuleScript"
                 and m.findtext("Properties/string[@name='Name']") == "BuildingService")
    source = building.find("Properties/*[@name='Source']")
    assert source is not None
    source.text = subprocess.check_output(
        ["git", "show", f"{B_HEAD}:src/server/services/BuildingService.luau"], cwd=HERE, text=True
    )
    with TemporaryDirectory() as folder:
        overlay = Path(folder) / "repair.rbxlx"
        place.write(overlay, encoding="utf-8")
        run = runpy.run_path(str(UNIT / "core02" / "check_place.py"))["main"]
        run(overlay, UNIT / "proto06" / "robot_spec.luau", HERE / "repair_overlay.luau")


if __name__ == "__main__":
    check(Path(sys.argv[1]))
