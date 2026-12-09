"""Type-check the built server modules and run CORE-01–05 contract regressions."""

import runpy
import sys
from pathlib import Path
from xml.etree import ElementTree

unit = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(unit / "core02"))
from check_place import main, read_modules


def check(place: Path, *extra_tests: Path) -> None:
    runpy.run_path(str(unit / "core03" / "check_place.py"))["check_bootstrap"](place)
    modules = read_modules(ElementTree.parse(place).getroot())
    world = modules["ServerScriptService/Server/services/WorldService"]
    assert "SpatialIndex.new(RuntimeData.rules.ai.spatialCellStuds)" in world
    print("R04 passed: built WorldService uses the canonical spatial cell setting.", flush=True)
    assert "ServerScriptService/Server/services/SaveService" in modules
    main(place, unit / "core03" / "world_spec.luau", unit / "core04" / "inventory_spec.luau",
         unit / "review_fix01" / "review_spec.luau", Path(__file__).with_name("FakeDataStore.luau"),
         Path(__file__).with_name("save_spec.luau"), *extra_tests)


if __name__ == "__main__":
    assert len(sys.argv) == 2, "usage: python3 tests/unit/core05/check_save.py build/core05.rbxlx"
    check(Path(sys.argv[1]))
