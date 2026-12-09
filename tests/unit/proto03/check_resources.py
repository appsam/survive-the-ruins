"""Verify the real Rojo ModuleScripts with the PROTO-03 resource scenarios."""

import runpy
import sys
from pathlib import Path


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: check_resources.py build/core06.rbxlx")
    folder = Path(__file__).resolve().parent
    run = runpy.run_path(str(folder.parent / "core06" / "check_base.py"))["run"]
    run(Path(sys.argv[1]), folder / "resource_spec.luau")
