"""Offline A adapter. No request, upload, save, network, permissions or Studio access."""

from collections import defaultdict
from pathlib import Path
import csv
import hashlib
import json
import re
import xml.etree.ElementTree as ET

HERE = Path(__file__).resolve().parent
PLAYABLE = "0638bebccd55fe9c46529f89119bd1df4301dae67af142d5a9ff6be3f82ac043"
PLAN = "facf5a2e0d4bd3ccb0f8f233542e0747e00addb6b6fc41bf8b2d4bd642565fdd"
BOOT = "58ce742e7c4cf4efa926e224d269fb7ad5e668c1f3ddaec6eff46469a568ee1a"
OLD = "29b711baf448d2c31fc334eed6cf5c24b466fbbfd9c71a1b955e47225d0cac43"
NEW = "d8f20bd2f3100ac6b4ebaa2df2ab539295ae1c24df728dc243bde20087d29090"
LOCK = {
    "01.csv": "dba8e45cb5d21dfd163bda8cc30ad60ec7789da97f7c26581d1ed430eee5cf04",
    "02.csv": "fcd320669327ed813c107f214d288620a3d481aa68e07361e5cdd88124d9dc90",
    "03.csv": "6ade5e880451911f52b8863bea54cd02b4fc8dbe26d6c59cd35e686ad653ec73",
    "existing70.csv": "83cf0f28becebcd9bc9637772db1872c766f9cc3631a1477fdd5476a7629f5f5",
    "world/resources.csv": "530b9312d602ee446fda44e6e1a4491289e8b7b1137a9f65d1fe586551f6bc33",
    "world/placements.csv": "2e792ea92c630b0b0dab0e2ae6fd588f545e76f39a7db362acb008b862961c7a",
}


def sha(b):
    return hashlib.sha256(b).hexdigest()


def require(ok, why):
    if not ok:
        raise ValueError(why)


def checked(path, pin):
    b = Path(path).read_bytes()
    require(sha(b) == pin, "digest mismatch: " + str(path))
    return b


def entries(review):
    reg = Path(review) / "registration"

    def rows(f):
        return list(
            csv.DictReader(checked(reg / f, LOCK[f]).decode("utf-8-sig").splitlines())
        )

    prior = {r["assetId"] for r in rows("existing70.csv")}
    used = rows("world/placements.csv")
    require(len(used) == 2209 and len(prior) == 70, "source counts")
    table = {}
    foreign = set()
    for no in ["01", "02", "03"]:
        for r in rows(no + ".csv"):
            h = r["sha256"]
            if r["area"] not in {"WorldGroup", "WorldMap"}:
                foreign.add(h)
                continue
            require(
                h not in table and no != "03" and r["batch"] == no,
                "duplicate world source",
            )
            table[h] = r
    require(not foreign.intersection(table), "shared source ambiguity")
    by_upload = defaultdict(dict)
    for r in rows("world/resources.csv"):
        if r["assetId"]:
            require(r["assetId"] in prior, "existing ID absent")
            continue
        h = r["containerSHA256"] or r["nativeSHA"]
        child = r["childName"]
        require(h in table and child not in by_upload[h], "unmatched world source")
        require(table[h]["batch"] == ("01" if r["stage"] == "start" else "02"), "stage")
        require((child == "") == (r["kind"] == "Image"), "child type")
        by_upload[h][child] = r["sha256"]
    for h, item in table.items():
        children = by_upload[h]
        require(
            len(children) == int(item["meshes"]) + int(item["images"]), "child count"
        )
        require(("" in children) == (item["area"] == "WorldMap"), "container type")
    return prior, table, dict(by_upload), foreign


def unique_object(pairs):
    d = dict(pairs)
    require(len(d) == len(pairs), "duplicate JSON field")
    return d


def asset_id(s):
    return type(s) is str and re.fullmatch(r"[1-9][0-9]{0,18}", s) and int(s) < 2**63


# Only the two exact, independently inspected rows of each observed pair
# can share an ID. This is not an epsilon-based runtime equivalence rule.
PAIR_PROOF = "4d3cfa04cf23360420c3e83be2d38c3f3758f22b13a243cd0cb1d735efe5ee7a"


def shared_slots():
    proof = json.loads(checked(HERE / "evidence/pairs.json", PAIR_PROOF))
    slots = {}
    for mesh, pair in proof["pairs"].items():
        for r in pair["bindings"]:
            slots[r["uploadSHA256"], r["part"]] = (
                mesh,
                r["parent"],
                r["operationId"],
                r["geometry"],
            )
    return slots


def check_shared(rows, table, lookup):
    slots = shared_slots()
    reserved = {v[0] for v in slots.values()}
    models = {h: (parent, op) for (h, part), (mesh, parent, op, geo) in slots.items()}
    matched = set()
    shared = set()
    has_world = False
    for row in rows:
        require(type(row) is dict, "invalid receipt")
        h = row.get("uploadSHA256")
        require(type(h) is str, "missing file hash")
        uid = row.get("assetId")
        require(type(uid) is str, "expected assetId string")
        if h in table:
            has_world = True
        if row.get("kind") == "Model" and h in models:
            require(
                (uid, row.get("operationId")) == models[h], "unexpected model identity"
            )
        slot = (h, row.get("part"))
        if uid not in reserved and slot not in slots:
            continue
        require(
            slot in slots and slot not in matched and row.get("kind") == "Mesh",
            "unexpected shared ID or duplicate slot",
        )
        mesh, parent, op, geo = slots[slot]
        require(
            (uid, row.get("parent"), row.get("operationId")) == (mesh, parent, op),
            "shared receipt mismatch",
        )
        require(
            table[h]["area"] == "WorldGroup"
            and table[h]["batch"] == "01"
            and lookup[h][slot[1]] == geo,
            "unexpected shared source",
        )
        matched.add(slot)
        shared.add(mesh)
    if has_world:
        require(matched == set(slots), "missing shared mesh counterpart")
    return shared


def reconcile(review, receipt, pin):
    prior, table, lookup, foreign = entries(review)
    if receipt is None and pin is None:
        return {}, []
    doc = json.loads(checked(receipt, pin), object_pairs_hook=unique_object)
    require(type(doc) is dict and type(doc.get("assets")) is list, "expected A assets")
    shared = check_shared(doc["assets"], table, lookup)
    files = defaultdict(list)
    ids = set()
    for r in doc["assets"]:
        require(
            type(r) is dict and type(r.get("uploadSHA256")) is str, "missing file hash"
        )
        h = r["uploadSHA256"]
        require(h in table or h in foreign, "unknown source")
        asset = r.get("assetId")
        if h in foreign:
            if asset_id(asset):
                require(asset not in ids, "cross-area duplicate ID")
                ids.add(asset)
            continue
        csvrow = table[h]
        require(
            asset_id(asset)
            and asset not in prior
            and (asset not in ids or (r.get("kind") == "Mesh" and asset in shared)),
            "invalid or reused ID",
        )
        ids.add(asset)
        require(
            r.get("key") == csvrow["key"]
            and r.get("creator") == csvrow["owner"]
            and r.get("scope") == csvrow["universe"]
            and r.get("place") == csvrow["place"],
            "wrong key or scope",
        )
        require(
            r.get("moderation") == "Approved" and r.get("verifiedInPlace") is True,
            "unverified asset",
        )
        require(
            type(r.get("priceCapRobux")) in (int, float) and r["priceCapRobux"] == 0,
            "unexpected price",
        )
        require(
            type(r.get("operationId")) is str and r["operationId"].strip(),
            "missing operation",
        )
        require(
            r.get("privacy")
            == ("Private" if r.get("kind") == "Model" else "Restricted"),
            "unexpected privacy",
        )
        files[h].append(r)
    batches = sorted({table[h]["batch"] for h in files})
    require(batches in ([], ["01"], ["01", "02"]), "batch 01 must precede 02")
    require(
        set(files) == {h for h, r in table.items() if r["batch"] in batches},
        "incomplete world batch",
    )
    bound = {}
    for h, group in files.items():
        children = lookup[h]
        if "" in children:
            require(len(group) == 1 and group[0].get("kind") == "Image", "wrong image")
            bound[children[""]] = group[0]["assetId"]
            continue
        parents = [r for r in group if r.get("kind") == "Model"]
        require(
            len(parents) == 1 and len(group) == 1 + len(children), "incomplete group"
        )
        parent = parents[0]
        seen = set()
        for r in group:
            if r is parent:
                continue
            part = r.get("part")
            require(
                r.get("kind") == "Mesh" and r.get("parent") == parent["assetId"],
                "wrong parent",
            )
            require(part in children and part not in seen, "unknown or duplicate child")
            require(
                r.get("pivotVerified") is True and r.get("sizeVerified") is True,
                "unverified import",
            )
            seen.add(part)
            bound[children[part]] = r["assetId"]
    require(len(bound) == {0: 0, 1: 258, 2: 937}[len(batches)], "binding count")
    return bound, batches


def name(n):
    return n.findtext("Properties/*[@name='Name']")


def child(n, key, kind):
    hits = [i for i in n.findall("Item") if name(i) == key]
    require(
        len(hits) == 1 and hits[0].get("class") == kind, "missing or duplicate " + key
    )
    return hits[0]


def locate(tree):
    roots = [i for i in tree.iter("Item") if i.get("class") == "StarterPlayerScripts"]
    require(len(roots) == 1, "StarterPlayerScripts")
    boot = child(roots[0], "ReleaseWorld", "LocalScript")
    mod = child(boot, "WorldNative", "ModuleScript")
    folder = child(boot, "WorldPlan", "Folder")

    def src(n):
        return n.find("Properties/*[@name='Source']")

    require(sha(src(boot).text.encode()) == BOOT, "owner guard changed")
    rows = folder.findall("Item")
    chunks = [
        child(folder, str(i + 1), "StringValue").find("Properties/*[@name='Value']")
        for i in range(len(rows))
    ]
    raw = "".join(i.text for i in chunks).encode()
    return src(mod), chunks, raw


CHANNELS = ("ColorMap", "MetalnessMap", "NormalMap", "RoughnessMap")


def _images(review, assets, bound):
    # New image IDs arrive exclusively via reconcile. Reused images must also
    # match the pinned prior receipt, including the historical reuse aliases.
    def rows(f):
        raw = checked(Path(review) / "registration" / f, LOCK[f])
        return csv.DictReader(raw.decode("utf-8-sig").splitlines())

    prior = {r["assetId"]: r for r in rows("existing70.csv")}
    approved = {}
    for r in rows("world/resources.csv"):
        if r["kind"] != "Image":
            continue
        h = r["sha256"]
        if h not in assets:
            continue
        uid = assets[h]
        require(asset_id(uid), "invalid image ID")
        if r["assetId"]:
            old = prior.get(uid)
            require(
                old
                and uid == r["assetId"]
                and old["kind"] == "Image"
                and old["creator"] == "11384580889"
                and old["scope"] == "10785089729"
                and old["moderation"] == "Approved"
                and old["key"] == r["registeredKey"]
                and old["uploadSHA256"] == r["registeredSHA"],
                "unverified reused image",
            )
        else:
            require(
                bound.get(h) == uid and r["nativeSHA"] == h and uid not in prior,
                "unverified image",
            )
        approved[h] = uid
    return approved


def _surface_folder(tree, materials, approved):
    used = {n.get("referent") for n in tree.iter("Item")}

    def item(kind, key):
        ref = "RBX" + sha(("STR02B/" + kind + "/" + key).encode())[:32]
        require(ref not in used, "template referent collision")
        used.add(ref)
        obj = ET.Element("Item", {"class": kind, "referent": ref})
        props = ET.SubElement(obj, "Properties")
        ET.SubElement(props, "string", name="Name").text = key
        return obj, props

    folder, _ = item("Folder", "NativePBR")
    selected = {}
    for key, channels in sorted(materials.items()):
        require(
            re.fullmatch("[0-9a-f]{16}", key) and set(channels) == set(CHANNELS),
            "invalid material",
        )
        if not all(h in approved for h in channels.values()):
            continue
        obj, props = item("SurfaceAppearance", key)
        ET.SubElement(props, "token", name="AlphaMode").text = "0"
        color = ET.SubElement(props, "Color3", name="Color")
        for axis in "RGB":
            ET.SubElement(color, axis).text = "1"
        selected[key] = {}
        for role in CHANNELS:
            uid = approved[channels[role]]
            require(asset_id(uid), "unexpected channel ID")
            node = ET.SubElement(props, "Content", name=role + "Content")
            ET.SubElement(node, "uri").text = "rbxassetid://" + uid
            selected[key][role] = uid
        ET.SubElement(props, "token", name="ResampleMode").text = "0"
        ET.SubElement(props, "int", name="SurfaceSlot").text = "-1"
        # Never inherit a template's TexturePackContent, tags or unrelated IDs.
        folder.append(obj)
    return folder, selected


def apply(tree, review, receipt=None, receipt_sha256=None):
    """On A's in-memory tree only. A pins the actual reviewed file outside that file."""
    module, chunks, raw = locate(tree)
    require(
        sha(raw) == PLAN and sha(module.text.encode()) == OLD, "expected clean B inputs"
    )
    bound, batches = reconcile(review, receipt, receipt_sha256)
    if not bound:
        return dict(changed=False, batches=[], plan=PLAN, loader=OLD, registered=11)
    module_text = checked(HERE / "WorldNative.luau", NEW).decode()
    plan = json.loads(raw)
    require(not set(bound).intersection(plan["assets"]), "prior binding collision")
    plan["assets"].update(bound)
    (host,) = [
        n for n in tree.iter("Item") if n.find("Properties/*[@name='Source']") is module
    ]
    require(
        not any(name(i) == "NativePBR" for i in host.findall("Item")),
        "duplicate NativePBR",
    )
    images = _images(review, plan["assets"], bound)
    folder, selected = _surface_folder(tree, plan["materials"], images)
    expected = (23, 6) if batches == ["01"] else (48, 14)
    require((len(images), len(selected)) == expected, "unexpected PBR coverage")
    text = json.dumps(plan, ensure_ascii=False, separators=(",", ":"), allow_nan=False)
    # Preserve the 12 StringValue referents. Complete validation before mutating the tree.
    length = (len(text) + len(chunks) - 1) // len(chunks)
    require(length < 90000, "chunk size")
    values = [text[i : i + length] for i in range(0, len(text), length)]
    require(len(values) == len(chunks) and "".join(values) == text, "chunk split")
    for node, v in zip(chunks, values):
        node.text = v
    module.text = module_text
    host.append(folder)
    return dict(
        changed=True,
        batches=batches,
        plan=sha(text.encode()),
        loader=NEW,
        registered=len(plan["assets"]),
        receipt=receipt_sha256,
        nativePBRTemplates=len(selected),
        nativePBRImages=len(images),
        nativePBRKeys=sorted(selected),
    )
