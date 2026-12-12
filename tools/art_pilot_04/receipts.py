"""Offline only. Join 17 immutable receipts to 35 resources. No upload capability."""
import argparse
import json
import subprocess
from pathlib import Path

DEV = dict(ownerType="User", ownerId="11384580889", universeId="10785089729",
           placeId="134180887388155")
BASE = "2cf70088e8e902bc999dcbb91f37871d927d9f8b"
GROCERY = "district.S01.near.094"


def load(p):
    return json.loads(p.read_text())


def check(ok, key):
    if not ok:
        raise ValueError(key)


def resources(root):
    ledger, evidence = root / "ledger", root / "evidence"
    manifest = json.loads(subprocess.check_output([
        "git", "show", BASE + ":tools/art_pilot_01/ledger/manifest.json"]))
    result, jobs = [], set()
    for u in manifest["units"]:
        key = u["key"]
        r = load(ledger / (key + "-registered.json"))
        check(r["key"] == key and r["file"] == u["file"] and
              all(r[k] == u[k] for k in ("uploadSHA256", "sourceSHA256")), key)
        check(r["scope"] == DEV["universeId"] and r["creator"] == DEV["ownerId"]
              and r["priceCapRobux"] == 0 and r["state"] == "Active"
              and r["moderation"] == "Approved", key)
        check(r["operationId"] and r["operationId"] not in jobs, key)
        jobs.add(r["operationId"])
        image = u["kind"] == "Image"
        check(r["assetType"] == ("Image" if image else "Model"), key)
        meta = {k: r[k] for k in ("file", "uploadSHA256", "sourceSHA256", "operationId",
                                  "creator", "scope", "priceCapRobux", "moderation")}
        result.append(dict(meta, key=key, kind=r["assetType"], assetId=r["assetId"], parent=""))
        if image:
            continue
        if key == GROCERY:
            m = load(evidence / "first-model.json")["mesh"]
            parts = [dict(part="Grocery-FrontWall", assetId=m["assetId"], owner=m["creationContext"]["creator"]["userId"],
                          moderation=m["moderationResult"]["moderationState"], state=m["state"], assetType=m["assetType"])]
        else:
            parts = load(ledger / (key + "-mesh-receipts.json"))
        model = load(evidence / ("grocery-isolated.json" if key == GROCERY else key + "-model.json"))
        meshes = {v["name"]: v["mesh"] for v in model["parts"].values()}
        check(model["asset"] == r["assetId"] and len(parts) == len(meshes) == u["primitiveCount"]
              and set(meshes) == set(u["nodeNames"]), key)
        for m in parts:
            name = m["part"]
            check(m["owner"] == DEV["ownerId"] and m["moderation"] == "Approved"
                  and m["assetType"] == "Mesh" and m["state"] == "Active"
                  and meshes[name] == "rbxassetid://" + m["assetId"], name)
            sub = key + "/" + name if len(parts) > 1 else key
            result.append(dict(meta, key=sub, kind="Mesh", part=name,
                               assetId=m["assetId"], parent=r["assetId"]))
    check(len(result) == len({r["assetId"] for r in result}) == 35 and len(jobs) == 17, "counts")
    return result


def scoped(records, privacy, preloads):
    rows, containers = {}, {}
    check(set(privacy) == {r["assetId"] for r in records}, "incomplete access review")
    for r in records:
        aid, key = r["assetId"], r["key"]
        check(aid.isdecimal() and privacy[aid] == "Restricted", aid)
        if r["kind"] == "Model":
            containers[key] = aid
            continue
        p = preloads[aid]
        check(p["ok"] and p["kind"] == r["kind"] and p["id"] == aid, aid)
        obs = p["observations"]
        outcomes = list(obs.values()) if isinstance(obs, dict) else obs
        check(outcomes and all(o["uri"] == aid and o["result"] == "Success" for o in outcomes), aid)
        rows[key] = dict(DEV, enabled=True, assetId=aid, kind=r["kind"],
                         fileSHA256=r["uploadSHA256"], privacy="Restricted",
                         moderation="Approved", permissionVerified=True)
    check(len(rows) == 31 and len(containers) == 4, "render scope")
    return dict(profile="REGISTERED_PILOT", enabled=True, target=DEV, scopeApproved=True,
                rightsVerified=True, privateVerified=True, costRobux=0, rows=rows,
                containers=containers)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("root", type=Path)
    parser.add_argument("--scope", action="store_true")
    args = parser.parse_args()
    entries = resources(args.root)
    out = args.root / "evidence"
    if args.scope:
        book = scoped(entries, load(out / "privacy.json"), load(out / "preload.json"))
        dest, obj = "dev-scope.json", book
    else:
        dest, obj = "resources.json", entries
    (out / dest).write_text(json.dumps(obj, indent=2) + "\n")
    print(dest, len(entries))
