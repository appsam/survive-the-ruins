"""Validate world coordinates, content links, products and achievements."""

from itertools import combinations
from typing import Final

from contract_data import Index, Json, Record, array, indexed, integer, record, reference, require, rows, string
from validate_catalog import Catalog

type Point = tuple[int, int]
type Bounds = tuple[int, int, int, int]

# The source contract requires at least this spacing between candidate resource nodes.
NODE_SPACING_STUDS: Final = 16


def _point(value: Json, label: str) -> Point:
    pair = array(value, label)
    require(len(pair) == 2, label, "expected two coordinates")
    return integer(pair[0], label), integer(pair[1], label)


def _inside(bounds: Bounds, size: int, label: str) -> None:
    require(all(-size <= edge <= size for edge in bounds), label, "outside map bounds")


def _bounds(center: Point, size: Point, label: str) -> Bounds:
    # Double the coordinates so an odd-sized footprint still has exact edges.
    x, z = center
    width, depth = size
    require(width > 0 and depth > 0, label, "footprint must be positive")
    return 2 * x - width, 2 * z - depth, 2 * x + width, 2 * z + depth


def _weights(loot: Record) -> Index:
    weights = indexed(rows(loot, "buildingWeights"), "buildingType", "loot.buildingWeights")
    size = len(array(loot.get("groupOrder"), "loot.groupOrder"))
    for name, row in weights.items():
        values = [integer(value, name) for value in array(row.get("weights"), name)]
        require(len(values) == size and all(value >= 0 for value in values) and sum(values) == 100,
                name, "building loot weights must match the group order and sum to 100")
    return weights


def _regions(data: Record, rules: Record, catalog: Catalog) -> set[str]:
    world_size = integer(data.get("worldSizeStuds"), "worldSizeStuds")
    start_size = integer(data.get("startSizeStuds"), "startSizeStuds")
    require(0 < start_size <= world_size, "map", "invalid starting or world size")
    start = string(record(rules.get("world"), "world").get("startRegionId"), "world.startRegionId")
    spawn_x, spawn_z = _point(data.get("spawnXZ"), "spawnXZ")
    _inside((2 * spawn_x, 2 * spawn_z, 2 * spawn_x, 2 * spawn_z), start_size, "spawnXZ")
    entrances = record(data.get("regionEntrances"), "regionEntrances")
    arenas = record(data.get("bossArenas"), "bossArenas")
    future = [string(value, "lockedFutureRegions") for value in array(data.get("lockedFutureRegions"), "lockedFutureRegions")]
    require(len(future) == len(set(future)) and not set(future) & arenas.keys()
            and set(entrances) == arenas.keys() | set(future) and start not in entrances,
            "map", "entrances must cover playable and locked regions")
    for name, value in entrances.items():
        x, z = _point(value, name)
        _inside((2 * x, 2 * z, 2 * x, 2 * z), start_size, name)
    for name, value in arenas.items():
        arena = record(value, name)
        _inside(_bounds(_point(arena.get("centerXZ"), name), _point(arena.get("size"), name), name),
                world_size, name)
        record(record(rules.get("expansion"), "expansion").get(name), f"expansion.{name}")
    boss_regions = [reference(boss.get("regionId"), arenas, name) for name, boss in catalog.bosses.items()]
    require(len(boss_regions) == len(arenas) and set(boss_regions) == arenas.keys(), "bosses", "expected one boss per arena")
    return {start, *arenas}


def _locations(sources: Index, catalog: Catalog) -> Record:
    map_data = sources["map-buildings.json"]
    node_data = sources["map-nodes.json"]
    site_data = sources["map-loot-site-refs.json"]
    world_size = integer(map_data.get("worldSizeStuds"), "worldSizeStuds")
    require(map_data.get("mapVersion") == node_data.get("mapVersion") == site_data.get("mapVersion"),
            "map", "inconsistent map versions")
    regions = _regions(map_data, sources["rules.json"], catalog)
    weights = _weights(sources["loot.json"])
    buildings = indexed(rows(map_data, "buildings"), "id", "buildings")
    nodes = indexed(rows(node_data, "nodes"), "id", "nodes")
    sites = indexed(rows(site_data, "sites"), "id", "sites")
    require((len(buildings), len(nodes), len(sites)) == (66, 188, 314), "map", "expected 66 buildings, 188 nodes and 314 site references")
    require(len(buildings.keys() | nodes.keys() | sites.keys()) == 66 + 188 + 314, "map", "duplicate map entity ID")
    tally: dict[str, dict[str, int]] = {region: dict.fromkeys(("buildings", "nodes", "sites"), 0) for region in regions}

    footprints: dict[str, Bounds] = {}
    for key, row in buildings.items():
        region = reference(row.get("regionId"), regions, key)
        block = string(row.get("blockId"), key)
        require(block.startswith(region) and key.startswith(f"{block}-"), key, "inconsistent region or block ID")
        reference(row.get("type"), weights, key)
        center = integer(row.get("x"), key), integer(row.get("z"), key)
        size = integer(row.get("sizeX"), key), integer(row.get("sizeZ"), key)
        footprint = _bounds(center, size, key)
        _inside(footprint, world_size, key)
        footprints[key] = footprint
        tally[region]["buildings"] += 1
    for (a, (ax1, az1, ax2, az2)), (b, (bx1, bz1, bx2, bz2)) in combinations(footprints.items(), 2):
        require(ax2 <= bx1 or bx2 <= ax1 or az2 <= bz1 or bz2 <= az1, a, f"footprint overlaps {b}")

    node_types = record(node_data.get("nodeDefinitions"), "nodeDefinitions")
    for key, value in node_types.items():
        node = record(value, key)
        reference(node.get("rewardId"), catalog.definitions, key)
        require(integer(node.get("rewardQty"), key) > 0 and integer(node.get("maxHP"), key) > 0, key, "invalid node definition")
    points: dict[str, Point] = {}
    for key, row in nodes.items():
        region = reference(row.get("regionId"), regions, key)
        reference(row.get("type"), node_types, key)
        x, z = integer(row.get("x"), key), integer(row.get("z"), key)
        _inside((2 * x, 2 * z, 2 * x, 2 * z), world_size, key)
        points[key] = x, z
        tally[region]["nodes"] += 1
    for (a, (ax, az)), (b, (bx, bz)) in combinations(points.items(), 2):
        require((ax - bx) ** 2 + (az - bz) ** 2 >= NODE_SPACING_STUDS ** 2, a, f"too close to {b}")

    for key, row in sites.items():
        building = reference(row.get("buildingId"), buildings, key)
        kind = reference(row.get("kind"), {"FLOOR", "CONTAINER"}, key)
        slot = string(row.get("templateSlot"), key)
        require(slot.startswith(f"{kind}-") and key == f"{building}-{slot}", key, "site ID must match its building and slot")
        tally[string(buildings[building].get("regionId"), key)]["sites"] += 1

    summary: Record = {
        "definitions": len(catalog.definitions), "recipes": len(rows(sources["recipes.json"], "recipes")),
        "lootEntries": len(catalog.loot), "repair": len(catalog.repairs), "buildingTypes": len(weights),
        "buildings": len(buildings), "nodes": len(nodes), "lootSiteTemplateRefs": len(sites),
        "recipeCycle": False, "errors": [],
        "tally": {region: {key: value for key, value in counts.items()} for region, counts in tally.items()},
    }
    require(summary == sources["validation.json"], "validation.json", "recomputed counts or regional tally differ from source evidence")
    return summary


def _rules(rules: Record, catalog: Catalog, map_data: Record) -> None:
    difficulty = record(rules.get("difficulty"), "difficulty")
    order = [reference(value, catalog.enemies, "enemyWeightOrder") for value in array(difficulty.get("enemyWeightOrder"), "enemyWeightOrder")]
    require(len(order) == len(catalog.enemies) and set(order) == catalog.enemies.keys(), "enemyWeightOrder", "must list every ordinary enemy once")
    arenas = record(map_data.get("bossArenas"), "bossArenas")
    start = string(record(rules.get("world"), "world").get("startRegionId"), "startRegionId")
    roam = record(difficulty.get("ordinaryRoamWeights"), "ordinaryRoamWeights")
    require(set(roam) == {start, *arenas}, "ordinaryRoamWeights", "expected weights for every playable region")
    for region, values in roam.items():
        weights = [integer(value, region) for value in array(values, region)]
        require(len(weights) == len(order) and all(weight >= 0 for weight in weights) and sum(weights) == 100,
                region, "roam weights must follow enemy order and sum to 100")
    for region in array(difficulty.get("spitterAllowedRegions"), "spitterAllowedRegions"):
        reference(region, arenas, "spitterAllowedRegions")
    enemy_loot = indexed(rows(record(rules.get("enemyLoot"), "enemyLoot"), "entries"), "id", "enemyLoot")
    total = 0
    for key, row in enemy_loot.items():
        reference(key, catalog.definitions, "enemyLoot")
        weight = integer(row.get("weight"), key)
        require(weight > 0 and 0 < integer(row.get("min"), key) <= integer(row.get("max"), key),
                key, "invalid enemy loot weight or quantity")
        total += weight
    require(total == 100, "enemyLoot", "enemy loot weights must sum to 100")


def _products(data: Record) -> int:
    passes = indexed(rows(data, "passes"), "key", "passes")
    developer_products = indexed(rows(data, "developerProducts"), "key", "developerProducts")
    require(len(passes) == 5 and len(developer_products) == 18 and not passes.keys() & developer_products.keys(),
            "products", "expected 5 passes and 18 distinct developer products")
    require(data.get("saleStatus") == "DISABLED_UNTIL_VERIFIED_AND_APPROVED", "products", "sale gate must remain disabled")
    for products, product_type in ((passes, "GAME_PASS"), (developer_products, "DEVELOPER_PRODUCT")):
        for key, row in products.items():
            require(row.get("type") == product_type and integer(row.get("price"), key) > 0, key, "invalid product type or price")
            require(row.get("enabled") is False and "devPlatformId" in row and row["devPlatformId"] is None
                    and "prodPlatformId" in row and row["prodPlatformId"] is None,
                    key, "product must be disabled and both platform IDs must remain null")
    tiers: set[int] = set()
    for key, row in developer_products.items():
        tier = integer(row.get("baseTier"), key)
        require(row.get("price") == tier and key == f"REVIVE_{tier}", key, "revival product key, tier and price must agree")
        tiers.add(tier)
    matrix = [array(row, "priceMatrix") for row in array(data.get("priceMatrix"), "priceMatrix")]
    bands = array(data.get("dayBands"), "dayBands")
    column_count = integer(data.get("successfulReviveCountMaxPriceIndex"), "price index") + 1
    require(len(matrix) == len(bands) and all(len(row) == column_count for row in matrix),
            "priceMatrix", "dimensions differ from the day bands or price indices")
    require({integer(value, "priceMatrix") for row in matrix for value in row} == tiers,
            "priceMatrix", "must reference every revival tier and no other tier")
    return len(passes) + len(developer_products)


def _achievements(data: Record, catalog: Catalog, map_data: Record) -> int:
    achievements = indexed(rows(data, "achievements"), "id", "achievements")
    require(len(achievements) == 30, "achievements", "expected 30 achievements")
    for key, row in achievements.items():
        require(integer(row.get("threshold"), key) > 0, key, "achievement threshold must be positive")
        match row.get("metric"):
            case "regionFirstOpened":
                reference(row.get("targetId"), record(map_data.get("bossArenas"), "bossArenas"), key)
            case "lifetimeBossKills":
                reference(row.get("targetId"), catalog.bosses, key)
            case "specialCraftFirstClaim":
                target = reference(row.get("targetId"), catalog.definitions, key)
                reference(f"BP-{target}", catalog.blueprints, key)
            case "bestCompletedDays" | "lifetimeEnemyKills" | "lifetimeHarvestUnits" | "lifetimeFacilitiesPlaced" | "lifetimeRobotsClaimed":
                require(row.get("targetId") is None, key, "aggregate metric cannot have a target")
            case _:
                require(False, key, f"unknown achievement metric {row.get('metric')!r}")
    return len(achievements)


def validate_world(sources: Index, catalog: Catalog) -> Record:
    result = _locations(sources, catalog)
    map_data = sources["map-buildings.json"]
    _rules(sources["rules.json"], catalog, map_data)
    return {
        **result, "products": _products(sources["products.json"]),
        "achievements": _achievements(sources["achievements.json"], catalog, map_data),
    }
