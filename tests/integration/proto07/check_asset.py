"""Verify provenance, map isolation and canonical references in the Rojo Place."""

import argparse
import hashlib
import json
from collections import Counter
from pathlib import Path
from xml.etree import ElementTree as ET

REPO = Path(__file__).resolve().parents[3]
MAP_ID = "DEV-PROTO-07"


def name(item: ET.Element) -> str:
    return item.findtext("Properties/string[@name='Name']", "")


def child(parent: ET.Element, key: str) -> ET.Element:
    matches = [item for item in parent.findall("Item") if name(item) == key]
    assert len(matches) == 1, (name(parent), key, len(matches))
    return matches[0]


def read_json(path: str) -> dict:
    return json.loads((REPO / path).read_text(encoding="utf-8"))


def verify(path: Path) -> None:
    manifest = read_json("assets/manifest/prototype-map.json")
    assert manifest["mapId"] == MAP_ID and manifest["environment"] == "local-unpublished-studio"
    assert manifest["externalAssets"] == []
    for entry in [*manifest["sources"], manifest["model"]]:
        assert hashlib.sha256((REPO / entry["path"]).read_bytes()).hexdigest() == entry["sha256"], entry["path"]

    model_path = "src/server_assets/prototype/DEV-PROTO-07.rbxmx"
    assert manifest["model"]["path"] == model_path
    asset = child(ET.parse(REPO / model_path).getroot(), MAP_ID)
    container = ET.parse(path).getroot()
    storage = container.find("Item[@class='ServerStorage']")
    assert storage is not None
    part = child(child(child(storage, "ServerAssets"), "prototype"), MAP_ID)
    assert [item.get("class") for item in part.iter("Item")] == [item.get("class") for item in asset.iter("Item")]
    assert [name(item) for item in part.iter("Item")] == [name(item) for item in asset.iter("Item")]
    assert sum(name(item) == MAP_ID for item in container.iter("Item")) == 1
    assert {item.get("class") for item in part.iter("Item")} == {"Model", "Part", "SpawnLocation", "SurfaceGui", "TextLabel"}
    assert container.find("Item[@class='Workspace']/Item") is None
    assert not {"MapProbe", "WalkProbe", "BarrierFixture", "RouteProbe"} & {name(item) for item in container.iter("Item")}

    canonical = read_json("docs/spec/data/map-buildings.json")
    assert canonical["worldSizeStuds"] == 2000 and canonical["status"] == "CANDIDATE_GEOMETRY"
    assert MAP_ID not in {entry["id"] for entry in canonical["buildings"]}
    assert read_json("docs/spec/data/rules.json")["world"]["startingItemGrant"] == []
    ground = child(part, "Ground")
    assert [float(ground.findtext(f"Properties/Vector3[@name='size']/{axis}")) for axis in "XYZ"] == [250, 2, 250]

    buildings = child(part, "Buildings").findall("Item")
    kinds = {entry["id"]: entry["type"] for entry in canonical["buildings"]}
    assert Counter(kinds[name(building)] for building in buildings) == {
        "HOUSE": 3, "GROCERY": 1, "REPAIR_SHOP": 1, "WAREHOUSE": 1,
    }
    references = read_json("docs/spec/data/map-loot-site-refs.json")["sites"]
    for building in buildings:
        expected = {site["templateSlot"] for site in references if site["buildingId"] == name(building)}
        assert {name(slot) for slot in child(building, "LootSites").findall("Item")} == expected

    kinds = {entry["id"]: entry["type"] for entry in read_json("docs/spec/data/map-nodes.json")["nodes"]}
    assert Counter(kinds[name(node)] for node in child(part, "ResourceNodes").findall("Item")) == {
        "WOOD": 1, "STONE": 1, "SCRAP": 1, "ORE": 1,
    }
    print("[P07 ASSET] SHA-256, server-only model, separate QA fixture, map dimensions and canonical references PASS")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("place", type=Path, help="default.project.json Rojo build")
    verify(parser.parse_args().place)
