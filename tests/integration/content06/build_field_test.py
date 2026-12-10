"""Add one local server-side diagnostic or contract test to a disposable product copy."""
import argparse
from pathlib import Path
from xml.etree import ElementTree

def build(product: Path, destination: Path, case: str) -> None:
    if destination.exists() or product.resolve() == destination.resolve():
        raise ValueError("Use an unused local output filename")
    tree = ElementTree.parse(product)
    main, = (item for item in tree.iter("Item") if item.get("class") == "Script"
             and item.findtext("Properties/string[@name='Name']") == "Main")
    source = main.find("Properties/*[@name='Source']")
    assert source is not None and source.text
    source.text += "\n" + Path(__file__).with_name(case + ".luau").read_text()
    tree.write(destination, encoding="utf-8")

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("product", type=Path)
    parser.add_argument("destination", type=Path)
    parser.add_argument("case", choices=["field_trace", "harvest_feedback", "boss_warnings", "pursuit_probe"])
    args = parser.parse_args()
    build(args.product, args.destination, args.case)
