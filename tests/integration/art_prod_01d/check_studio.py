"""Check the retained Studio comparison against its native input and authority traces."""
from pathlib import Path
import json
import math

folder = Path(__file__).resolve().parents[3] / "docs/evidence/ART-PROD-01D/studio"
for stage in ("before", "after"):
    root = folder / stage
    entries = json.loads((root / "observer.json").read_text())
    snapshots = [r["data"] for r in entries if r["event"] == "perf"]
    scenes = {(s["device"]["width"], s["device"]["height"], s["world"]["seconds"])
              for s in snapshots if s["frame"]["n"] == 90 and s["world"]["map"] == "RuinsDistrict"}
    assert {(w,h,t) for w,h in [(1057,417),(749,388)] for t in (240,568)} <= scenes
    for sample in snapshots:
        y = float(sample["camera"]["look"].split(",")[1])
        assert math.isclose(math.degrees(math.asin(-y)), 55, abs_tol=.05)
    kinds = {r["data"]["kind"] for r in entries if r["event"] == "pointer"}
    assert {"MouseButton1", "Touch"} <= kinds
    imports = [r["data"] for r in entries if r["event"] == "art"]
    assert any(i["b"] == "READY" and i["mesh"] == 23 and i["tri"] == 42013 for i in imports)
    for device in ("pc", "mobile"):
        for state in ("hud-day","hud-night","bag","recipes"):
            assert (root / f"{device}-{state}.jpg").stat().st_size > 10000
        assert (root / f"{device}-controls.mp4").stat().st_size > 20000
    if stage == "after":
        assert any(i["visible"] >= 3 and "EquipmentPortrait" in i.get("slots", []) for i in imports)
        received = {r["data"]["code"] for r in entries if r["event"] == "result"}
        assert {"OK","INVALID_TARGET"} <= received
        inventory = [dict(s["view"]["items"]) for s in snapshots]
        assert any(bag.get("MAT-01")==20 and not bag.get("MELEE-01") for bag in inventory)
        assert any(bag.get("MAT-01")==18 and bag.get("MELEE-01")==1 for bag in inventory)
    print(stage, "Studio input, 55-degree S01 scene samples and 8 views verified")
