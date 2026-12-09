"""Exercise the real Rojo ModuleScripts through PROTO-04's local fixture."""

import sys
from pathlib import Path

folder = Path(__file__).resolve().parent
sys.path.insert(0, str(folder.parent / "core02"))

from check_place import main


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: check_crafting.py build/proto04.rbxlx")
    main(Path(sys.argv[1]), folder / "crafting_spec.luau")
