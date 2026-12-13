"""Attach to a disposable local v5 copy. No publishing or interaction with Studio."""

import argparse
import hashlib
import json
from pathlib import Path
import xml.etree.ElementTree as ET

HERE = Path(__file__).resolve().parent
SOURCE = "4ff7daf690e630f4b9d98848e1a26d442bc35c7fca357e4083a73d07f1edbc67"
DEV = "faf2ccc40114ce8d08864fccf65f6d3fdd9bbace7b9de8deb47393f178c0404d"
DEFAULT_PLAN = "facf5a2e0d4bd3ccb0f8f233542e0747e00addb6b6fc41bf8b2d4bd642565fdd"
BOOT = """--!strict
local World = require(script:WaitForChild("WorldNative") :: ModuleScript)
local stop = World.start(script:WaitForChild("WorldPlan"))
script.Destroying:Connect(stop)
"""


def sha(data):
    return hashlib.sha256(data).hexdigest()


def attach(tree, plan_path):
    return _attach(tree, plan_path, None)


def _attach(tree, plan_path, reviewed):
    if not __debug__:
        raise ValueError("Assertions required")
    raw = Path(plan_path).read_bytes()
    if sha(raw) != DEFAULT_PLAN:
        raise ValueError("Expected locked v5 plan")
    plan = json.loads(raw)
    if reviewed is not None:
        candidate = json.loads(reviewed)
        original = plan["assets"]
        if (
            any(candidate["assets"].get(h) != v for h, v in original.items())
            or dict(candidate, assets=original) != plan
        ):
            raise ValueError("binding cannot alter geometry, materials or existing IDs")
        plan, raw = candidate, reviewed
    assert plan["source"] == SOURCE and len(plan["blocks"]) == 10
    (root,) = [i for i in tree.iter("Item") if i.get("class") == "StarterPlayerScripts"]
    assert not any(
        n.findtext("Properties/*[@name='Name']") == "ReleaseWorld"
        for n in root.findall("Item")
    )
    used = {n.get("referent") for n in tree.iter("Item")}

    def add(parent, kind, key, v=None):
        ref = "STR01B_" + key
        assert ref not in used
        used.add(ref)
        ob = ET.SubElement(parent, "Item", {"class": kind, "referent": ref})
        props = ET.SubElement(ob, "Properties")
        ET.SubElement(props, "string", name="Name").text = key
        if v is not None:
            if kind == "StringValue":
                ET.SubElement(props, "string", name="Value").text = v
            else:
                ET.SubElement(props, "ProtectedString", name="Source").text = v
        return ob

    module = (HERE / "WorldNative.luau").read_text()
    if (
        sha(module.encode())
        != "29b711baf448d2c31fc334eed6cf5c24b466fbbfd9c71a1b955e47225d0cac43"
    ):
        raise ValueError("RC loader mismatch")
    host = add(root, "LocalScript", "ReleaseWorld", BOOT)
    add(host, "ModuleScript", "WorldNative", module)
    folder = add(host, "Folder", "WorldPlan")
    text = raw.decode()
    for i in range(0, len(text), 64000):
        add(folder, "StringValue", str(1 + i // 64000), text[i : i + 64000])
    return dict(
        plan=sha(raw),
        loader=sha(module.encode()),
        boot=sha(BOOT.encode()),
        registered=len(plan["assets"]),
        chunks=len(folder.findall("Item")),
    )


if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("Assertions required")
    p = argparse.ArgumentParser()
    for k in ("v5", "plan", "out"):
        p.add_argument(k, type=Path)
    a = p.parse_args()
    assert a.out.suffix == ".rbxlx" and not a.out.exists()
    buf = a.v5.read_bytes()
    assert sha(buf) == DEV
    tree = ET.ElementTree(ET.fromstring(buf))
    audit = attach(tree, a.plan)
    with a.out.open("xb") as stream:
        tree.write(stream, encoding="utf-8")
    new = ET.parse(a.out)
    (parent,) = [
        n for n in new.iter("Item") if n.get("class") == "StarterPlayerScripts"
    ]
    (child,) = [
        n for n in parent.findall("Item") if n.get("referent") == "STR01B_ReleaseWorld"
    ]
    parent.remove(child)
    assert ET.tostring(new.getroot()) == ET.tostring(ET.fromstring(buf))
    print(
        json.dumps(
            dict(**audit, output=sha(a.out.read_bytes()), originalTreeUnchanged=True)
        )
    )
