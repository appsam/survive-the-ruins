"""Run the CONTENT-02 matrix and the no-grant growth route against the Rojo place."""
import sys
from pathlib import Path

folder = Path(__file__).resolve().parent
sys.path.insert(0, str(folder.parent / "core02"))
from check_place import main

if __name__ == "__main__":
    main(Path(sys.argv[1]), folder / "EconomyWorld.luau", folder / "matrix.luau", folder / "growth.luau")
