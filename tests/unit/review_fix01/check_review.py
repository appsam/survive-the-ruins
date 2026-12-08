# /// script
# requires-python = ">=3.12"
# dependencies = []
# ///
"""Run review evidence against the baseline or the repaired Rojo build."""

import runpy
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from xml.etree import ElementTree

unit = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(unit / "core02"))
from check_place import main, read_modules

BASELINE = "4f970307a27729c7a0f4a95fc96b6cffff90e20e"


def check_baseline(place: Path) -> None:
    modules = read_modules(ElementTree.parse(place).getroot())
    source = modules["ServerScriptService/Server/services/WorldService"]
    assert "SpatialIndex.new(64)" in source
    print("R04 baseline: built WorldService uses a 64-stud cell, with a 32-stud configured cell.", flush=True)
    with TemporaryDirectory() as temporary:
        folder = Path(temporary)
        for name in ("check_place.py", "FakePorts.luau", "run.luau"):
            source = subprocess.check_output(
                ["git", "show", f"{BASELINE}:tests/unit/core02/{name}"],
                cwd=unit.parents[1],
            )
            (folder / name).write_bytes(source)
        baseline_main = runpy.run_path(str(folder / "check_place.py"))["main"]
        baseline_main(place, Path(__file__).with_name("baseline_spec.luau"))


if __name__ == "__main__":
    args = sys.argv[1:]
    if len(args) == 2 and args[0] == "--baseline":
        check_baseline(Path(args[1]))
    elif len(args) == 1:
        place = Path(args[0])
        runpy.run_path(str(unit / "core03" / "check_place.py"))["check_bootstrap"](place)
        modules = read_modules(ElementTree.parse(place).getroot())
        world = modules["ServerScriptService/Server/services/WorldService"]
        assert "SpatialIndex.new(RuntimeData.rules.ai.spatialCellStuds)" in world
        print("R04 passed: built WorldService uses the canonical spatial cell setting.", flush=True)
        main(place, unit / "core03" / "world_spec.luau", unit / "core04" / "inventory_spec.luau",
             Path(__file__).with_name("review_spec.luau"))
    else:
        sys.exit("usage: check_review.py [--baseline] build/review.rbxlx")
