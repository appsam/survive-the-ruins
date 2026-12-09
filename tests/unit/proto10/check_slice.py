"""Run the vertical-slice composition against ModuleScripts in the built place."""

import runpy
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
run = runpy.run_path(str(HERE.parent / "core06" / "check_base.py"))["run"]

if __name__ == "__main__":
    assert len(sys.argv) == 2, "usage: check_slice.py path/to/place.rbxlx"
    run(Path(sys.argv[1]), HERE / "slice_spec.luau")
