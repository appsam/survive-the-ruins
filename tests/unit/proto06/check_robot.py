"""Type-check the Rojo build and run the power, robot, and CORE regressions."""

import runpy
import sys
from pathlib import Path

unit = Path(__file__).resolve().parents[1]

if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: check_robot.py build/proto06.rbxlx")
    run = runpy.run_path(str(unit / "core06" / "check_base.py"))["run"]
    run(
        Path(sys.argv[1]),
        unit / "review_fix03" / "review03_spec.luau",
        unit / "proto05" / "power_spec.luau",
        Path(__file__).with_name("robot_spec.luau"),
    )
