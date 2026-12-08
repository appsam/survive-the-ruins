# /// script
# requires-python = ">=3.12"
# dependencies = []
# ///
# How to run: python3 tests/unit/core01/check_data.py [build/core-01.rbxlx]
"""Exercise the validator's rejection paths and check the optional real Rojo build."""

import copy
import shutil
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import Final
from xml.etree import ElementTree

ROOT: Final = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools"))

from contract_data import ContractError, Index, array, load_sources, record
from validate_catalog import validate_catalog
from validate_world import validate_world


def expect_rejection(sources: Index, expected: str) -> None:
    try:
        validate_world(sources, validate_catalog(sources))
    except ContractError as error:
        assert expected in str(error), str(error)
    else:
        raise AssertionError(f"expected rejection containing {expected!r}")


def check_rejection_paths() -> None:
    sources = load_sources(ROOT / "docs/spec")

    duplicate = copy.deepcopy(sources)
    definitions = array(duplicate["content.json"]["definitions"], "definitions")
    record(definitions[1], "definition")["id"] = record(definitions[0], "definition")["id"]
    expect_rejection(duplicate, "duplicate id")

    invalid_ref = copy.deepcopy(sources)
    sites = array(invalid_ref["map-loot-site-refs.json"]["sites"], "sites")
    record(sites[0], "site")["buildingId"] = "MISSING-BUILDING"
    expect_rejection(invalid_ref, "unknown or ineligible reference MISSING-BUILDING")

    cycle = copy.deepcopy(sources)
    recipes = array(cycle["recipes.json"]["recipes"], "recipes")
    recipe = record(recipes[0], "recipe")
    recipe["materials"] = [[recipe["outputId"], 1]]
    expect_rejection(cycle, "material dependency cycle")

    product_id = copy.deepcopy(sources)
    passes = array(product_id["products.json"]["passes"], "passes")
    record(passes[0], "pass")["prodPlatformId"] = 1
    expect_rejection(product_id, "both platform IDs must remain null")

    with TemporaryDirectory() as folder:
        temp_spec = Path(folder) / "spec"
        shutil.copytree(ROOT / "docs/spec", temp_spec)
        path = temp_spec / "data/content.json"
        raw = path.read_bytes()
        path.write_bytes(raw.replace(b"INITIAL_CONFIG_REVIEW_PENDING", b"INITIAL_CONFIG_REVIEW_PENDINX", 1))
        try:
            load_sources(temp_spec)
        except ContractError as error:
            assert "source SHA-256" in str(error), str(error)
        else:
            raise AssertionError("changed source bytes must be rejected by SHA-256")


def _child(parent: ElementTree.Element, kind: str, name: str) -> ElementTree.Element:
    matches = [
        element for element in parent.findall(f"./Item[@class='{kind}']")
        if element.findtext("./Properties/string[@name='Name']") == name
    ]
    assert len(matches) == 1, f"expected one {kind} named {name}"
    return matches[0]


def check_place(path: Path) -> None:
    place = ElementTree.parse(path).getroot()
    server_service = place.find("./Item[@class='ServerScriptService']")
    replicated = place.find("./Item[@class='ReplicatedStorage']")
    storage = place.find("./Item[@class='ServerStorage']")
    starter = place.find("./Item[@class='StarterPlayer']/Item[@class='StarterPlayerScripts']")
    assert server_service is not None and replicated is not None and storage is not None and starter is not None
    server = _child(server_service, "Folder", "Server")
    _child(_child(server, "Folder", "config"), "ModuleScript", "RuntimeData")
    shared = _child(replicated, "Folder", "Shared")
    _child(_child(shared, "Folder", "definitions"), "ModuleScript", "ContentDisplay")
    _child(starter, "Folder", "Client")
    _child(storage, "Folder", "ServerAssets")
    module_names = [
        element.findtext("./Properties/string[@name='Name']")
        for element in place.findall(".//Item[@class='ModuleScript']")
    ]
    assert module_names.count("RuntimeData") == 1
    assert module_names.count("ContentDisplay") == 1
    print("Built Place contains server-only RuntimeData and public-only ContentDisplay at their mapped paths.")


if __name__ == "__main__":
    check_rejection_paths()
    print("Rejected duplicate ID, invalid reference, recipe cycle, product ID and changed source SHA-256.")
    if len(sys.argv) == 2:
        check_place(Path(sys.argv[1]))
