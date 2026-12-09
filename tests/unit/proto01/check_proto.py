"""Run PROTO-01 against the built Rojo place and the shared Luau harness."""

import sys
from pathlib import Path

here = Path(__file__).resolve().parent
unit = here.parent
sys.path.insert(0, str(unit / "core02"))

from check_place import main


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: python3 tests/unit/proto01/check_proto.py path/to/place.rbxlx")
    main(Path(sys.argv[1]), unit / "core05" / "FakeDataStore.luau", here / "proto01_spec.luau")
