"""Add the A measurement and existing normal driver to a disposable observed Place."""
import argparse
from pathlib import Path
from xml.etree import ElementTree as ET

HERE = Path(__file__).parent


def build(observed, output):
    if output.exists():
        raise FileExistsError(output)
    tree = ET.parse(observed)
    parent, = tree.iterfind(".//Item[@class='StarterPlayerScripts']")
    main, = [node for node in tree.iter("Item") if node.get("class") == "Script" and
             node.findtext("Properties/string[@name='Name']") == "Main"]
    source = main.find("Properties/*[@name='Source']")
    marker = 'script:SetAttribute("RestoredBeforeActivation",HttpService:JSONEncode(result))'
    assert source.text.count(marker) == 1, "requires content06/build_progression.py observation build"
    source.text = source.text.replace(marker, marker + '\n\tprint("[ART-A-RESTORE]",HttpService:JSONEncode(result))')
    script = ET.SubElement(parent, "Item", {"class": "LocalScript"})
    props = ET.SubElement(script, "Properties")
    ET.SubElement(props, "string", name="Name").text = "ArtBaselineProbe"
    ET.SubElement(props, "ProtectedString", name="Source").text = (
        (HERE / "baseline_client.luau").read_text() + "\n" +
        (HERE.parent / "content06/free_progression.luau").read_text())
    tree.write(output, encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("observed", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    build(args.observed, args.output)
