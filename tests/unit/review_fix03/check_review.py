"""Run the R08/R09 reproduction or the full verified Rojo suite."""

import runpy
import sys
from pathlib import Path

folder = Path(__file__).resolve().parent
unit = folder.parent


if __name__ == "__main__":
    args = sys.argv[1:]
    if len(args) == 2 and args[0] == "--baseline":
        sys.path.insert(0, str(unit / "core02"))
        from check_place import main
        main(Path(args[1]), unit / "core05" / "FakeDataStore.luau", folder / "baseline_spec.luau")
    elif len(args) == 1:
        run = runpy.run_path(str(unit / "core06" / "check_base.py"))["run"]
        run(Path(args[0]), folder / "review03_spec.luau")
    else:
        sys.exit("usage: check_review.py [--baseline] build/review.rbxlx")
