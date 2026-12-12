"""Check all receipts, in-game observations and a disabled expansion candidate offline."""
from copy import deepcopy
from collections import Counter
from pathlib import Path
import argparse
import json
from receipts import check, load, resources, scoped, DEV


def audit(root):
    e = root / "evidence"
    l = root / "ledger"
    assets = resources(root)
    privacy, fetch = load(e / "privacy.json"), load(e / "preload.json")
    profile = scoped(assets, privacy, fetch)
    check(load(e / "dev-scope.json") == profile, "scoped inventory")
    check(Counter(a["kind"] for a in assets) == {"Image": 13, "Mesh": 18, "Model": 4}, "counts")
    for a in assets:
        if a["kind"] == "Mesh":
            continue
        k = a["key"]
        ops = list(l.glob(k + "-*operation.json"))
        check(len(ops) == 1, k)
        op = ops[0]
        check(load(op)["path"] == "operations/" + a["operationId"], k)
        body = load(op.with_name(op.name.replace("operation.json", "request.json")))
        ctx = body["request"]["creationContext"]
        check(ctx["expectedPrice"] == 0 and ctx["creator"]["userId"] == DEV["ownerId"], k)
        check(body["scope"] == DEV["universeId"] and body["fileSHA256"] == a["uploadSHA256"], k)
        if a["kind"] == "Image":
            check(ctx["assetPrivacy"] == "Restricted", k)
    observed = load(e / "observed01.json")
    ids = set()
    fields = 0
    for name, links in observed["surface"].items():
        for key, obj in links.items():
            check(obj["fetch"] == "Success", name)
            ids.add(obj["uri"])
            fields += key != "mesh"
    check(fields == 89 and len(observed["surface"]) == 18 and observed["bones"] == 6, "scene")
    check(observed["colliders"] == 0 and observed["hp"] == 100 and observed["speed"] == 16, "authority")
    movie = load(e / "show04.json")
    for phase in movie["selections"].values():
        check(phase["loaded"] or phase["label"] == "unknown", phase["label"])
        ids.update(filter(bool, [phase["slot"], phase["detail"]]))
    check(ids == {"rbxassetid://" + aid for aid in fetch}, "31 observed URI set")
    check(movie["tool"] and movie["accessory"] and movie["grip"], "attachment")
    recovery = load(e / "LOD-and-recovery.json")
    check(recovery["atTimeout"] == {"slot": True, "detail": False} and recovery["after"]["loaded"]
          and recovery["after"]["latest"] == observed["Detail"]["id"], "recovery")
    check(not recovery["frames"]["2"]["accepted"] and recovery["frames"]["2"]["retained"], "retain")
    link = load(root / "build/ui/link.json")
    check(not link["active"] and not link["permanentIds"] and link["serverChanges"] == 0 and
          link["uiRevision"] == load(e / "ui-coverage.json")["revision"], "normal candidate isolation")
    # Invalid receipts must never become book rows.
    for mode in ("open", "unavailable", "wrong-id", "missing"):
        statuses = deepcopy(fetch)
        limits = dict(privacy)
        identifier = next(iter(fetch))
        if mode == "open":
            limits[identifier] = "Open Use"
        elif mode == "unavailable":
            statuses[identifier]["ok"] = False
        elif mode == "wrong-id":
            statuses[identifier]["id"] = "0"
        else:
            del limits[identifier]
        try:
            scoped(assets, limits, statuses)
        except ValueError:
            continue
        raise ValueError(mode)
    print("PASS 17 operation / request pairs, 35 approved resources, 31 displayed IDs, 89 maps")
    print("PASS Studio fixture, timeout injection, fallback retention, disabled normal UI, 4 rejection controls")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("root", type=Path)
    audit(parser.parse_args().root)
