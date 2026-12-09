"""Run the CORE-05 review reproductions or the repaired contracts from a Rojo build."""

import runpy
import sys
from pathlib import Path

folder = Path(__file__).resolve().parent
unit = folder.parent
sys.path.insert(0, str(unit / "core02"))
from check_place import main


if __name__ == "__main__":
    args = sys.argv[1:]
    if len(args) == 2 and args[0] == "--baseline":
        main(Path(args[1]), unit / "core05" / "FakeDataStore.luau", folder / "baseline_spec.luau")
    elif len(args) == 1:
        check = runpy.run_path(str(unit / "core05" / "check_save.py"))["check"]
        check(Path(args[0]), folder / "review02_spec.luau")
    else:
        sys.exit("usage: check_review.py [--baseline] build/review.rbxlx")
