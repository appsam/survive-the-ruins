"""Validate the catalog and its content references before generating modules."""

from dataclasses import dataclass
from graphlib import CycleError, TopologicalSorter

from contract_data import (
    ContractError, Index, Json, Record, array, indexed, integer, record, reference,
    require, rows, string,
)


@dataclass(frozen=True, slots=True)
class Catalog:
    definitions: Index
    loot: Index
    repairs: Index
    bosses: Index
    enemies: Index
    blueprints: dict[str, str]


def _materials(value: Json, definitions: Index, location: str) -> set[str]:
    ids: set[str] = set()
    ingredients = array(value, location)
    require(bool(ingredients), location, "materials are required")
    for value_pair in ingredients:
        pair = array(value_pair, location)
        require(len(pair) == 2, location, "expected [contentId, quantity]")
        key = reference(pair[0], definitions, location)
        require(key not in ids, location, f"duplicate material {key}")
        require(integer(pair[1], location) > 0, location, "quantity must be positive")
        ids.add(key)
    return ids


def _recipes(
    data: Record, definitions: Index, stations: set[str], blueprints: dict[str, str],
) -> None:
    recipes = indexed(rows(data, "recipes"), "id", "recipes")
    require(len(recipes) == 85, "recipes", "expected 85 recipes")
    outputs: dict[str, set[str]] = {}
    used_blueprints: set[str] = set()
    for key, recipe in recipes.items():
        output = reference(recipe.get("outputId"), definitions, key)
        require(output not in outputs, key, f"duplicate output {output}")
        require(integer(recipe.get("outputQuantity"), key) > 0, key, "output quantity must be positive")
        outputs[output] = _materials(recipe.get("materials"), definitions, key)
        duration = integer(recipe.get("durationMs"), key)
        mode = recipe.get("mode")
        station = recipe.get("stationTypeId")
        match mode:
            case "TIMED_STATION":
                reference(station, stations, key)
                require(duration > 0, key, "timed recipe requires a positive duration")
            case "INSTANT_INVENTORY" | "DIRECT_PLACEMENT":
                require(station is None and duration == 0, key, "instant recipe must have no station or duration")
                placed = definitions[output].get("form") == "DIRECT_PLACEMENT"
                require(placed == (mode == "DIRECT_PLACEMENT"), key, "recipe mode must match output form")
            case _:
                raise ContractError(key, f"unknown recipe mode {mode!r}")
        blueprint = recipe.get("blueprintId")
        boss = recipe.get("unlockBossId")
        if blueprint is None:
            require(boss is None, key, "boss unlock requires a blueprint")
        else:
            blueprint_id = reference(blueprint, blueprints, key)
            require(blueprint_id not in used_blueprints, key, "duplicate blueprint recipe")
            require(blueprints[blueprint_id] == boss, key, "blueprint boss does not match")
            require(blueprint_id == f"BP-{output}", key, "blueprint must unlock the matching output")
            used_blueprints.add(blueprint_id)
    require(used_blueprints == blueprints.keys(), "recipes", "boss blueprint has no recipe")
    # The approved cycle contract covers material inputs. A station is a use prerequisite.
    try:
        TopologicalSorter(outputs).prepare()
    except CycleError as error:
        raise ContractError("recipes", f"material dependency cycle {error.args[1]}") from error


def _repairs(data: Record, definitions: Index, stations: set[str]) -> Index:
    repairs = indexed(rows(data, "repairs"), "contentId", "repairs")
    require(len(repairs) == 64, "repairs", "expected 64 repair contracts")
    for key, repair in repairs.items():
        reference(key, definitions, "repair.contentId")
        stats = record(definitions[key].get("stats"), key)
        max_value = integer(repair.get("maxValue"), key)
        require(max_value > 0 and max_value == stats.get("maxDurability", stats.get("maxHP")), key, "repair max differs from content")
        _materials(repair.get("fullLossMaterials"), definitions, key)
        match repair.get("mode"):
            case "BENCH":
                reference(repair.get("stationTypeId"), stations, key)
                require(integer(repair.get("fullLossDurationMs"), key) > 0, key, "invalid bench duration")
            case "FIELD":
                require(repair.get("stationTypeId") is None, key, "field repair has no station")
                for field in ("fullLossWrenchMs", "fullLossPoweredMs"):
                    require(integer(repair.get(field), key) > 0, key, f"invalid {field}")
            case mode:
                raise ContractError(key, f"unknown repair mode {mode!r}")
    return repairs


def _loot(data: Record, definitions: Index) -> Index:
    groups = indexed(rows(data, "groups"), "group", "loot groups")
    order = [string(value, "loot.groupOrder") for value in array(data.get("groupOrder"), "loot.groupOrder")]
    require(len(order) == len(groups) and set(order) == groups.keys(), "loot.groupOrder", "does not match groups")
    combined: list[Record] = []
    for key, group in groups.items():
        entries = rows(group, "entries")
        weight_sum = 0
        for entry in entries:
            item = reference(entry.get("contentId"), definitions, key)
            weight = integer(entry.get("weight"), item)
            minimum = integer(entry.get("min"), item)
            maximum = integer(entry.get("max"), item)
            require(weight > 0 and 0 < minimum <= maximum, item, "invalid loot weight or quantity")
            weight_sum += weight
        require(weight_sum == group.get("expectedSum") and len(entries) == group.get("expectedCount"),
                key, "loot weight sum or count differs from contract")
        combined.extend(entries)
    loot = indexed(combined, "contentId", "loot")
    ordinary = {k for k, item in definitions.items() if item.get("category") not in {"BOSS_ITEM", "ROBOT", "FACILITY"}}
    require(len(loot) == 106 and loot.keys() == ordinary, "loot", "expected the 106 ordinary content definitions")
    return loot


def validate_catalog(sources: Index) -> Catalog:
    rules = sources["rules.json"]
    definitions = indexed(rows(sources["content.json"], "definitions"), "id", "definitions")
    require(len(definitions) == 137, "definitions", "expected 137 definitions")
    indexed(list(definitions.values()), "nameKo", "definitions")
    for category, expected in (("ROBOT", 6), ("FACILITY", 21), ("BOSS_ITEM", 4)):
        require(sum(item.get("category") == category for item in definitions.values()) == expected,
                "definitions", f"expected {expected} {category} definitions")
    bosses = indexed(rows(rules, "bosses"), "id", "bosses")
    enemies = indexed(rows(rules, "enemies"), "id", "enemies")
    require(len(bosses) == 2 and len(enemies) == 5, "rules", "expected two bosses and five ordinary enemies")
    require(not bosses.keys() & enemies.keys(), "rules", "boss/enemy IDs must be distinct")
    blueprints: dict[str, str] = {}
    cores: dict[str, str] = {}
    for boss_id, boss in bosses.items():
        core = reference(boss.get("coreId"), definitions, boss_id)
        require(core not in cores and definitions[core].get("category") == "BOSS_ITEM", boss_id, "expected a unique boss core")
        cores[core] = boss_id
        for value in array(boss.get("blueprints"), boss_id):
            bp = string(value, boss_id)
            require(bp not in blueprints, boss_id, f"duplicate blueprint {bp}")
            blueprints[bp] = boss_id

    stations: set[str] = set()
    ammo = {key for key, row in definitions.items() if row.get("category") == "AMMO"}
    fuels = {key for key, row in definitions.items() if row.get("category") == "FUEL"}
    node_types = record(sources["map-nodes.json"].get("nodeDefinitions"), "nodeDefinitions")
    for key, item in definitions.items():
        string(item.get("category"), f"{key}.category")
        string(item.get("form"), f"{key}.form")
        stats = record(item.get("stats"), key)
        if stats.get("role") == "CRAFT_STATION":
            require(item.get("category") == "FACILITY", key, "station must be a facility")
            stations.add(key)
        if "ammoId" in (combat := record(stats.get("combat", {}), key)):
            reference(combat["ammoId"], ammo, key)
        if "fuelId" in stats:
            reference(stats["fuelId"], fuels, key)
        for value in array(stats.get("outputContentIds", []), key):
            reference(value, definitions, key)
        for value in array(record(stats.get("harvest", {}), key).get("nodeTypes", []), key):
            reference(value, node_types, key)
        require(stats.get("dropFromBoss") == cores.get(key), key, "boss core and source boss do not match")

    _recipes(sources["recipes.json"], definitions, stations, blueprints)
    repairs = _repairs(sources["repair.json"], definitions, stations)
    loot = _loot(sources["loot.json"], definitions)
    return Catalog(definitions, loot, repairs, bosses, enemies, blueprints)
