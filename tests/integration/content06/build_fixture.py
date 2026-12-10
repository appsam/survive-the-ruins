"""Append Studio-only scenarios to a separate copy of the real product Place."""
from argparse import ArgumentParser
from pathlib import Path
from xml.etree import ElementTree

HERE = Path(__file__).resolve().parent


def build(product: Path, destination: Path) -> None:
    if destination.resolve() == product.resolve() or destination.exists():
        raise ValueError("Choose a new output path for the disposable test Place")
    document = ElementTree.parse(product)
    main, = (item for item in document.iter("Item") if item.get("class") == "Script"
             and item.findtext("Properties/string[@name='Name']") == "Main")
    source = main.find("Properties/*[@name='Source']")
    assert source is not None and source.text
    for name in ("field_repair", "restore", "economy", "boss", "defense"):
        source.text += "\n" + (HERE / f"{name}.server-fragment.luau").read_text()
    document.write(destination, encoding="utf-8")


if __name__ == "__main__":
    args = ArgumentParser(description=__doc__)
    args.add_argument("product", type=Path)
    args.add_argument("destination", type=Path)
    parsed = args.parse_args()
    build(parsed.product, parsed.destination)
