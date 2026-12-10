"""Add local-only lighting test controls to a disposable copy of the normal Rojo place."""
import argparse
import importlib.util
from pathlib import Path
from xml.etree import ElementTree as ET

HERE = Path(__file__).resolve().parent

def build(source, destination):
    spec = importlib.util.spec_from_file_location("t2", HERE.parent / "proto10/build_t2_fixture.py")
    t2 = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(t2)
    t2.build(source, destination)
    tree = ET.parse(destination)
    engine = next(item for item in tree.iter("Item") if item.findtext("Properties/string[@name='Name']") == "EngineFixture")
    body = engine.find("Properties/ProtectedString[@name='Source']")
    marker = "\tlocal cases = { doorway = doorway"
    assert body.text.count(marker) == 1
    body.text = body.text.replace(marker, (HERE / "Driver.server.fragment").read_text() + "\n" + marker)
    tree.write(destination, encoding="utf-8")

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    build(args.source, args.destination)
