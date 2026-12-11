"""Run the merged B/C repair contract and integration accounting against the unmodified Rojo Place."""
from pathlib import Path
import runpy
import sys

folder = Path(__file__).resolve().parent
unit = folder.parents[1] / "unit"
runner = runpy.run_path(str(unit / "core02/check_place.py"))["main"]
runner(Path(sys.argv[1]), unit / "proto06/robot_spec.luau",
       folder.parent / "content03/repair_overlay.luau", folder / "account.luau")
