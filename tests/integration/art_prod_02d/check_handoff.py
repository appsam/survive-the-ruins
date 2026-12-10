"""Read the D02 evidence without launching Studio; check build, transfer and input invariants."""
import hashlib
import json
from pathlib import Path

evidence = Path(__file__).resolve().parents[3] / "docs/evidence/ART-PROD-02D"
report = json.loads((evidence/"regression.json").read_text())
assert len(report["results"]) == 37 and all(row["exit"] == 0 for row in report["results"])
assert report["source_hash_before"] == report["source_hash_after"]
cases = json.loads((evidence/"action/combat-harvest-evidence.json").read_text())
changes = {}
for name, case in cases.items():
    video = evidence/"action"/name/"capture.mp4"
    assert hashlib.sha256(video.read_bytes()).hexdigest() == case["videoSHA256"]
    first, last = case["authority"][0], case["authority"][-1]
    changes[name] = {field:(first[field],last[field]) for field in ("enemyHp","hp","wood","healthTool","pickup")}
    assert {v["name"] for v in case["visuals"]} >= {"impact","splinters","glint"}
assert changes["before"] == changes["after"] == {
    "enemyHp":(60,46),"hp":(55,45),"wood":(20,28),"healthTool":(150,146),"pickup":(1,3),
}
modes = ("base","base2","full","full2","ui-off","actor-off","b-off","b-texture-off","new")
processes=set()
for mode in modes:
    root = evidence/"performance"/mode
    info = json.loads((root/"run-info.json").read_text())
    assert info["variant"] == mode and info["pid"] not in processes
    processes.add(info["pid"])
    assert json.loads((root/"events.json").read_text())
challenge=[r[2] for r in json.loads((evidence/"performance/new/events.json").read_text()) if r[1]=="challenge"]
for row in challenge:
    assert len(row["cache"]["keys"]) == len(set(row["cache"]["keys"]))
assert sum(1 for row in challenge if row["step"].startswith("both-destroyed") and row["cache"]["refs"]==0)==3

for variant in ("baseline", "revision"):
    folder = evidence / "world" / variant
    scene = json.loads((folder / "world-proof.json").read_text())
    for name, digest in scene["captures"].items():
        assert hashlib.sha256((folder / name).read_bytes()).hexdigest() == digest, name
    assert scene["phasesAtSeconds"] == {"day": 240, "sunset": 525, "night": 568}
    assert {"RETURN_CHARGE", "CHARGING"} <= set(scene["authorityActiveStates"])
    assert any(r["ok"] for r in scene["charges"]) and len(scene["chargeEnergy"]) >= 2
    assert max(scene["chargeEnergy"]) > min(scene["chargeEnergy"])
    assert {r["enabled"] for r in scene["lights"] if r["ok"]} == {False, True}
    assert scene["robotEffects"]["charge"] > 0 and "MOVE" in scene["robotPoses"]
    assert all(s["range"] == 24 and s["radius"] == 24 for s in scene["nightSwitch"])

folder = evidence / "world/revision"
scene = json.loads((folder / "world-proof.json").read_text())
product = json.loads((folder / "intake.json").read_text())
assert product["productSha256"] == report["place_sha256"]
assert any(s.endswith(" READY 33 54497 0") and s.startswith(product["sha256"]) for s in scene["artState"])
assert {"FAC-01", "FAC-17", "FAC-20", "FAC-21", "BOT-01"} == set(scene["visibleCModels"])
assert all(p["scene"] == "READY" for p in scene["phases"].values())
print("PASS product regression, action and world captures, authority, 9 isolated runs and repeated cache release")
