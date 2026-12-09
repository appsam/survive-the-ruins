"""Verify PROTO-05 against the actual Rojo ModuleScripts in standalone Luau."""

import runpy
import sys
from pathlib import Path

unit = Path(__file__).resolve().parents[1]

if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: check_power.py build/proto05.rbxlx")
    run = runpy.run_path(str(unit / "core06" / "check_base.py"))["run"]
    run(Path(sys.argv[1]), Path(__file__).with_name("power_spec.luau"))
