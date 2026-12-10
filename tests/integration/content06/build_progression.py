"""Instrument a disposable product place for a prepared fixture or a free progression run."""
from argparse import ArgumentParser
from pathlib import Path
from xml.etree import ElementTree as ET
from build_fixture import build

HERE = Path(__file__).parent
parser = ArgumentParser(description=__doc__)
parser.add_argument("product", type=Path)
parser.add_argument("target", type=Path)
modes = parser.add_mutually_exclusive_group()
modes.add_argument("--fixture", action="store_true")
modes.add_argument("--door", action="store_true")
modes.add_argument("--worker", action="store_true")
args = parser.parse_args()
if args.target.exists():
    parser.error("Choose a fresh output file")
if args.fixture:
    build(args.product, args.target)
tree = ET.parse(args.target if args.fixture else args.product)
main, = [i for i in tree.iter("Item") if i.get("class") == "Script" and i.findtext("Properties/string[@name='Name']") == "Main"]
source = main.find("Properties/*[@name='Source']")
if args.fixture:
    anchor = 'assert(tested==6)'
    assert source.text.count(anchor) == 1
    source.text = source.text.replace(anchor, anchor + "\n" + (HERE / "barricade_repair.luau").read_text())
elif args.door or args.worker:
    scenario = "formal_door.luau" if args.door else "worker_chain.luau"
    source.text += "\n" + (HERE / scenario).read_text()
else:
    anchor = "local world = assert(controller.world())\n\tpublishView(entry)"
    assert source.text.count(anchor) == 1
    source.text = source.text.replace(anchor, "local world = assert(controller.world())\n" +
                                      (HERE / "restore_probe.luau").read_text() + "\n\tpublishView(entry)")
    source.text += "\n" + (HERE / "field_trace.luau").read_text()
    source.text += "\n" + (HERE / "progression_observer.luau").read_text()
tree.write(args.target, encoding="utf-8")
