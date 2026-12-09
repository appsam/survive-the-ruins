"""Run the mobile command feedback regression against the normal Rojo Place."""

import argparse
import runpy
from pathlib import Path

HERE = Path(__file__).resolve().parent

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("place", type=Path)
    args = parser.parse_args()
    run = runpy.run_path(str(HERE.parents[1] / "unit" / "core06" / "check_base.py"))["run"]
    run(args.place, HERE / "client_spec.luau")
