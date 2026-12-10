"""Verify the external reference delivery against the current S01 Rojo build."""
import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import csv
import hashlib
import json
from pathlib import Path
import struct
import subprocess
from xml.etree import ElementTree as ET

ROOT = Path(__file__).resolve().parents[3]


def keyed(rows):
    by_id = {row["id"]: row for row in rows}
    assert len(by_id) == len(rows), "duplicate registry ID"
    return by_id


def registry(ref, filename):
    with (ref / filename).open(encoding="utf-8-sig", newline="") as source:
        return keyed(list(csv.DictReader(source)))


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def check_images(ref, data, qa, env):
    expected_files = {row["file"] for row in data.values()}
    assert expected_files == {p.relative_to(ref).as_posix() for p in (ref / "assets").glob("*.png")}
    assert len(expected_files) == len({r["sha256"] for r in data.values()}) == 225
    assert data.keys() == qa.keys()
    assert {key for key in data if key.startswith("ENV-")} == env.keys()

    def check(row):
        ident = row["id"]
        path = ref / row["file"]
        status = qa[ident]
        assert status["file"] == row["file"] and row["file"] == f"assets/{ident}.png", ident
        assert digest(path) == row["sha256"], ident
        assert (ref / "source_boards" / row["source"]).is_file(), ident
        raw = path.read_bytes()
        assert raw[:8] == b"\x89PNG\r\n\x1a\n" and raw[12:16] == b"IHDR", ident
        dims = struct.unpack(">II", raw[16:24])
        for contract in (row, status):
            assert dims == (int(contract["width"]), int(contract["height"])), ident
        subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-xerror", "-i", str(path),
                        "-frames:v", "1", "-f", "null", "-"], check=True)
        if ident in env:
            assert (env[ident]["reference_file"], env[ident]["sha256"]) == (row["file"], row["sha256"]), ident

    with ThreadPoolExecutor(max_workers=4) as workers:
        list(workers.map(check, data.values()))


def name(node):
    return node.findtext("Properties/string[@name='Name']")


def child(node, key):
    result, = [i for i in node.findall("Item") if name(i) == key]
    return result


def xz(node, size=False):
    field = "Vector3[@name='size']" if size else "CoordinateFrame[@name='CFrame']"
    return tuple(round(float(node.findtext(f"Properties/{field}/{axis}")), 4) for axis in "XZ")


def check_scene(spec, place, layout):
    folder = ET.parse(place).find("Item[@class='ServerStorage']")
    model = child(child(child(folder, "ServerAssets"), "content04"), "RuinsDistrict")
    houses, resources = child(model, "Buildings"), child(model, "ResourceNodes")
    buildings = keyed(layout["buildings"])
    nodes, sites = keyed(layout["nodes"]), keyed(layout["sites"])
    assert (len(buildings), len(nodes), len(sites)) == (66, 188, 314)
    assert (spec["worldSizeStuds"], spec["startSizeStuds"]) == (layout["worldSizeStuds"], layout["startSizeStuds"])
    structures = keyed(spec["buildingInstances"])
    assert structures.keys() == {k for k,b in buildings.items() if b["blockId"] == "S01"}
    assert keyed(spec["nodes"]).keys() == {k for k in nodes if k.startswith("S01-")}
    assert keyed(spec["lootSites"]).keys() == {k for k,v in sites.items() if v["buildingId"] in structures}
    for key, row in structures.items():
        assert all(buildings[key][k] == row[k] for k in ("type", "x", "z", "sizeX", "sizeZ")), key
        floor = child(child(houses, key), "Floor")
        assert xz(floor) == (row["x"], row["z"]) and xz(floor, True) == (row["sizeX"], row["sizeZ"]), key
        sign = round(float(floor.findtext("Properties/CoordinateFrame[@name='CFrame']/R22")))
        assert (row["yawDeg"], row["entranceXZ"]) == (0 if sign == 1 else 180, [row["x"], row["z"] + sign*(row["sizeZ"]/2+5)]), key
    for row in spec["nodes"]:
        key = row["id"]
        assert nodes[key]["type"] == row["type"], key
        anchor = child(child(resources, key), "Trunk" if row["type"] == "WOOD" else "Base")
        assert xz(anchor) == (row["x"], row["z"]), key
    for row in spec["lootSites"]:
        site = sites[row["id"]]
        assert row["kind"] == site["kind"]
        marker = child(child(child(houses, site["buildingId"]), "LootSites"), row["id"])
        house = structures[site["buildingId"]]
        sign = 1 if house["yawDeg"] == 0 else -1
        dx, dz = row["localXZ"]
        assert xz(marker) == tuple(row["worldXZ"]) == (house["x"]+sign*dx, house["z"]+sign*dz), row["id"]
    roads = Counter(xz(p) + xz(p, True) for p in child(model, "Terrain").findall("Item") if name(p) == "Road")
    for road in spec["roads"]:
        assert roads[tuple(road[k] for k in ("x","z","sizeX","sizeZ"))] == 1, road
    assert (len(structures), len({b["type"] for b in structures.values()}), len(spec["nodes"]),
            len(spec["lootSites"]),len(spec["roads"])) == (6,4,14,28,3)


def run(ref, place):
    manifest = {}
    for line in (ref / "SHA256SUMS.txt").read_text().splitlines():
        want, filename = line.split("  ", 1)
        assert filename not in manifest and digest(ref / filename) == want, filename
        manifest[filename] = want
    data = registry(ref, "asset_registry.csv")
    qa = registry(ref, "ART_QA_registry.csv")
    env = registry(ref, "environment_registry.csv")
    assert all(row["file"] in manifest for row in data.values())
    check_images(ref, data, qa, env)
    spec = json.loads((ref / "VISUAL_SLICE_01.json").read_text())
    sources = ["docs/spec/data/content.json", "assets/manifest/content05-art.json",
               "assets/source/content04/Layout.json", "assets/source/content04/District.luau"]
    for source in sources:
        blob = subprocess.check_output(["git", "hash-object", source], cwd=ROOT, text=True).strip()
        assert blob == spec["sourceBlobs"][Path(source).name], source
    content, art, layout = [json.loads((ROOT / s).read_text()) for s in sources[:3]]
    models = keyed(art["models"])
    assert len(models) == 165 and models.keys() == (data.keys() - env.keys())
    assert len(content["definitions"]) == 137 and len(env) == 60
    assert all(data[d["id"]]["name_ko"] == d["nameKo"] for d in content["definitions"])
    check_scene(spec, place, layout)
    print(f"PASS {len(manifest)} package hashes, 225 unique decoded PNGs, 165 model IDs, 137 names, 60 environment IDs")
    print("PASS S01 6 buildings / 4 types, 14 node anchors, 28 loot markers, 3 road strips against Rojo place")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference", type=Path)
    parser.add_argument("place", type=Path)
    args = parser.parse_args()
    run(args.reference, args.place)
