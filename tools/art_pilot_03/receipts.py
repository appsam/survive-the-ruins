"""Offline comparison only. No network, upload, permission grant or Registry edits."""
import argparse
import hashlib
import json
import re
from pathlib import Path

LEDGER = Path(__file__).resolve().parents[1] / "art_pilot_01" / "ledger"


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def unique(pairs):
    result = dict(pairs)
    require(len(pairs) == len(result), "duplicate JSON key")
    return result


def read(path):
    return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=unique)


def template(files):
    units = read(LEDGER / "manifest.json")["units"]
    expected = read(LEDGER / "approval-template.json")
    rows = {}
    for item in units:
        digest = hashlib.sha256((files / item["file"]).read_bytes()).hexdigest()
        require(digest == item["uploadSHA256"], item["file"])
        keys = [k for k in expected if k == item["key"] or k.startswith(item["key"] + "/")]
        require(len(keys) == item["expectedIDs"], item["key"])
        for key in keys:
            require(key not in rows and expected[key]["kind"] == item["kind"], key)
            rows[key] = dict(expected[key], fileSHA256=digest, moderation=None, privacy=None)
    require(len(units) == 17 and len(rows) == 31 and rows.keys() == expected.keys(), "coverage")
    return dict(enabled=False, target=dict(ownerType="User", ownerId=None, universeId=None,
                placeId=None), scopeApproved=False, rightsVerified=False, privateVerified=False,
                ownerOnlyVerified=False, costRobux=None, rows=rows)


def numeric_id(value):
    return (isinstance(value, str) and re.fullmatch(r"[1-9][0-9]{0,18}", value)
            and int(value) < 2**63)


def compare(draft, receipt, owner, universe, place, excluded):
    # The operator supplies the live identity separately from the recorded receipts.
    require(all(numeric_id(x) for x in (owner, universe, place, excluded)), "identity")
    require(universe != excluded, "excluded universe")
    target = dict(ownerType="User", ownerId=owner, universeId=universe, placeId=place)
    require(receipt.get("target") == target and receipt.get("enabled") is False, "target or activation")
    for flag in ("scopeApproved", "rightsVerified", "privateVerified", "ownerOnlyVerified"):
        require(receipt.get(flag) is True, flag)
    require(type(receipt.get("costRobux")) is int and receipt["costRobux"] == 0, "cost")
    rows = receipt["rows"]
    require(rows.keys() == draft["rows"].keys(), "resource set")
    seen = set()
    for key, source in draft["rows"].items():
        row = rows[key]
        require(row.get("enabled") is False and row.get("permissionVerified") is True, key)
        require(row.get("privacy") == "Restricted" and row.get("moderation") == "Approved", key)
        require(all(row.get(f) == target[f] for f in ("ownerType", "ownerId", "universeId")), key)
        require(all(row.get(f) == source[f] for f in ("kind", "fileSHA256")), key)
        aid = row.get("assetId")
        require(numeric_id(aid) and aid not in seen, key)
        seen.add(aid)
    return len(seen)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pilot", type=Path, help="Folder containing the frozen files/ directory")
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("--draft", type=Path)
    action.add_argument("--check", type=Path)
    for field in ("owner", "universe", "place", "exclude-universe"):
        parser.add_argument("--" + field)
    args = parser.parse_args()
    draft = template(args.pilot)
    if args.draft:
        with args.draft.open("x", encoding="utf-8") as dest:
            json.dump(draft, dest, indent=2)
            dest.write("\n")
        print("DRAFT_ONLY 17 files, 31 disabled keys, no issued IDs")
        return
    count = compare(draft, read(args.check), args.owner, args.universe,
                    args.place, args.exclude_universe)
    print(f"OFFLINE_MATCH {count} rows. No live verification or activation.")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, TypeError, KeyError, AttributeError) as exc:
        raise SystemExit(f"BLOCKED: {exc}") from None
