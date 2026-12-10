"""Seeded day-one search model. All quantities, weights, sites, costs and day length come from canonical JSON."""
import json
import random
from collections import Counter
from itertools import accumulate
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3] / "docs/spec/data"
RUNS = 10_000
SEED = 10402

def read(name):
    return json.loads((ROOT / f"{name}.json").read_text())

def table(values, weights):
    return values, list(accumulate(weights))

def draw(rng, distribution):
    values, cutoffs = distribution
    return rng.choices(values, cum_weights=cutoffs, k=1)[0]

def main():
    loot = read("loot")
    recipes = {r["outputId"]: dict(r["materials"]) for r in read("recipes")["recipes"]}
    buildings = {b["id"]: b["type"] for b in read("map-buildings")["buildings"] if b["regionId"] == "S"}
    sites = [(buildings[s["buildingId"]], s["kind"]) for s in read("map-loot-site-refs")["sites"]
             if s["buildingId"] in buildings]
    groups = {g["group"]: table(g["entries"], (e["weight"] for e in g["entries"])) for g in loot["groups"]}
    weights = {w["buildingType"]: table(loot["groupOrder"], w["weights"]) for w in loot["buildingWeights"]}
    stacks = table(*zip(*loot["containerStackCountWeights"]))
    rng = random.Random(SEED)
    cost = Counter(recipes["FAC-01"])
    settlement = cost + Counter(recipes["FAC-14"])
    minutes = read("rules")["world"]["dayDurationMs"] / 60_000
    print(f"seed={SEED} trials={RUNS} unlocked S slots={len(sites)} day={minutes:g} min")
    for visits in (12, 24, 36):
        ready = settled = tool = 0
        quantities = Counter()
        for _ in range(RUNS):
            bag = Counter()
            for kind, slot in rng.sample(sites, visits):
                count = loot["floorStackCount"] if slot == "FLOOR" else draw(rng, stacks)
                for _ in range(count):
                    entry = draw(rng, groups[draw(rng, weights[kind])])
                    bag[entry["contentId"]] += rng.randint(entry["min"], entry["max"])
            quantities.update(bag)
            ready += bag >= cost
            settled += bag >= settlement
            tool += any(key.startswith("TOOL-") for key in bag)
        print(f"{visits} sites | wood/min {quantities['MAT-01']/RUNS/minutes:.3f} | "
              f"scrap/min {quantities['MAT-03']/RUNS/minutes:.3f} | bench {ready/RUNS:.2%} | "
              f"bench+storage {settled/RUNS:.2%} | any tool {tool/RUNS:.2%}")

if __name__ == "__main__":
    main()
