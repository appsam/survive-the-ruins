# /// script
# requires-python = ">=3.12"
# dependencies = []
# ///
"""Verify the built bootstrap and run CORE-02, CORE-03, and CORE-04 in Luau."""

import runpy
import sys
from pathlib import Path

prior = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(prior / "core02"))
from check_place import main

if __name__ == "__main__":
    assert len(sys.argv) == 2, "usage: python3 tests/unit/core04/check_inventory.py build/core-04.rbxlx"
    place = Path(sys.argv[1])
    runpy.run_path(str(prior / "core03" / "check_place.py"))["check_bootstrap"](place)
    main(place, prior / "core03" / "world_spec.luau", Path(__file__).with_name("inventory_spec.luau"))
