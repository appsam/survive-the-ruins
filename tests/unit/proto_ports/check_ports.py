"""Run the R11–R13 contract tests against the built Rojo place."""

import sys
from pathlib import Path

folder = Path(__file__).resolve().parent
unit = folder.parent
sys.path.insert(0, str(unit / "core02"))

from check_place import main


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: python3 tests/unit/proto_ports/check_ports.py path/to/place.rbxlx")
    main(Path(sys.argv[1]), unit / "core05" / "FakeDataStore.luau", folder / "ports_spec.luau")
