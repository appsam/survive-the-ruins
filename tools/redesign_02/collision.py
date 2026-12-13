"""RD02B. Add only fixed, non-loot proxy cores to a local RD01 XML tree."""

from collections import Counter
from hashlib import sha256
import json
import math
import xml.etree.ElementTree as ET

NAME = "RD02B_Solids"
PINS = {
    "S01": "4457ee00d75e7cea296155515a6c9ea8416eefcdd2b5b8076676db2be5ddb20e",
    "S02": "a77a24a44f510ef77560cb23a47c7affdcfbd3c9071b1c4ac97c4d5f2fd3c0a2",
}


def name(i):
    return i.findtext("Properties/string[@name='Name']")


def one(parent, k):
    (i,) = (i for i in parent.findall("Item") if name(i) == k)
    return i


def check_plan(root):
    (plan,) = (
        i
        for i in root.iter("Item")
        if i.get("class") == "Folder" and name(i) == "WorldPlan"
    )
    data = json.loads(
        "".join(
            i.findtext("Properties/string[@name='Value']")
            for i in sorted(plan.findall("Item"), key=lambda q: int(name(q)))
        )
    )
    for block, digest in PINS.items():
        rows = [
            r
            for lod in ("Optimized", "Distant")
            for r in data["blocks"][block][lod]
            if r["owner"] == "streets" or r["owner"].startswith("Verge-")
        ]
        bindings = [
            (r["key"], r["geometry"], r["center"], data["assets"][r["geometry"]])
            for r in rows
        ]
        if sha256(json.dumps(bindings, sort_keys=True).encode()).hexdigest() != digest:
            raise ValueError(f"{block} native layout or registration changed")


def apply(root):
    (ws,) = (i for i in root.iter("Item") if i.get("class") == "Workspace")
    if any(name(i) == NAME for i in ws.findall("Item")):
        raise ValueError("RD02B already installed")
    check_plan(root)
    refs = {i.get("referent") for i in root.iter("Item")}
    counts = Counter()

    def ref(s):
        r = "RBX" + sha256((NAME + "/" + s).encode()).hexdigest()[:32].upper()
        if r in refs:
            raise ValueError("RD02B reference conflict")
        refs.add(r)
        return r

    folder = ET.Element("Item", {"class": "Folder", "referent": ref("root")})
    ET.SubElement(
        ET.SubElement(folder, "Properties"), "string", name="Name"
    ).text = NAME

    def core(kind, x, z, w, d, top, yaw=0, bottom=0.045):
        counts[kind] += 1
        label = f"{kind}_{counts[kind]:02d}"
        item = ET.SubElement(folder, "Item", {"class": "Part", "referent": ref(label)})
        p = ET.SubElement(item, "Properties")
        ET.SubElement(p, "string", name="Name").text = label
        for key in ("Anchored", "CanCollide", "CanQuery", "CanTouch", "CastShadow"):
            ET.SubElement(p, "bool", name=key).text = (
                "true" if key in ("Anchored", "CanCollide", "CanQuery") else "false"
            )
        ET.SubElement(p, "float", name="Transparency").text = "1"
        ET.SubElement(p, "token", name="shape").text = "1"
        ET.SubElement(p, "token", name="Material").text = "272"
        t = math.radians(yaw)
        c, s = math.cos(t), math.sin(t)
        cf = ET.SubElement(p, "CoordinateFrame", name="CFrame")
        for key, value in zip(
            (
                "X",
                "Y",
                "Z",
                "R00",
                "R01",
                "R02",
                "R10",
                "R11",
                "R12",
                "R20",
                "R21",
                "R22",
            ),
            (x, (bottom + top) * 0.5, z, c, 0, s, 0, 1, 0, -s, 0, c),
        ):
            ET.SubElement(cf, key).text = str(round(value, 9))
        size = ET.SubElement(p, "Vector3", name="size")
        for k, v in zip("XYZ", (w, top - bottom, d)):
            ET.SubElement(size, k).text = str(round(v, 6))

    # Fixed v2 support posts. Never close the span or fill the canopy.
    canopy = one(one(ws, "RD_B01"), "SplitCanopy")
    piers = [
        tuple(
            float(q.text)
            for q in i.find("Properties/CoordinateFrame[@name='CFrame']")[:3]
        )
        for i in canopy.findall("Item")
        if name(i) == "Pier"
    ]
    if sorted((x, z) for x, y, z in piers) != [(-72, -36), (-60, -36)]:
        raise ValueError("unexpected shelter")
    for x, _, z in piers:
        core("Pier", x, z, 0.34, 0.34, 6.6)
    # Source yaw uses Blender +Z = Roblox +Y. Keep windshields below the roof and hoods low.
    for x, z, yaw in [
        (-188, -249, 15),
        (-214, -156, -22),
        (-163, -172, 76),
        (-219, -120, 80),
    ]:
        core("Sedan", x, z, 3.62, 9.46, 1.88, yaw)
        t = math.radians(yaw)
        core(
            "Cab",
            x - 0.17 * math.sin(t),
            z - 0.17 * math.cos(t),
            2.96,
            3.26,
            3.65,
            yaw,
            1.88,
        )
    # The west mesh runs inside the repair shop. Stop at the exterior face.
    core("Wire", -282, -154.08, 0.24, 19.66, 5.18)
    core("Wire", -122, -209, 0.24, 23.94, 5.18)
    for x, z in [(-234.7, -275.29), (-122.7, -275.29), (-277.3, -200.71)]:
        core("Rail", x, z, 0.28, 17.18, 2.61)
    for x, z in [(-167.5, -193.6), (-112.5, -132), (-287.5, -116)]:
        core("WasteSkip", x, z, 3.72, 5.68, 3.79)
    for x, z in [
        (-185.6, -277),
        (-185.6, -222),
        (-185.6, -167),
        (-214.4, -281),
        (-214.4, -226),
        (-214.4, -171),
    ]:
        core("Utility", x, z + 0.08, 0.68, 0.68, 7.8)
    # Fixed S02 transit benches, their backboards and poles have separate footprints.
    for x, z, sign in [(213, -245, 1), (188, -164, -1)]:
        core("Seat", x + 0.64 * sign, z, 1.17, 8.1, 1.58)
        core("Back", x - 1.37 * sign, z, 0.18, 9.43, 3.72)
        for end in (-4.7, 4.7):
            for side in (-1.4, 1.4):
                core("ShelterPost", x + side, z + end, 0.24, 0.24, 7.05)
    core("Directory", 237.6, -147.8, 3.52, 0.25, 5.31, bottom=2.1)
    for x in (236.2, 239):
        core("DirectoryPost", x, -147.8, 0.24, 0.24, 2.10)
    # Retaining walls are discontinuous at module four. Both LODs agree on the gap.
    for x, z, yaw in [
        (222, -119, 90),
        (278, -168, -12),
        (120, -235, 5),
        (175, -263, 35),
        (226, -271, 90),
        (157, -169, 9),
    ]:
        t = math.radians(yaw)
        for offset, length, top in [(-6.09, 16.13, 1.36), (10.15, 8.03, 1.77)]:
            core(
                "Masonry",
                x + offset * math.cos(t),
                z - offset * math.sin(t),
                length,
                0.79,
                top,
                yaw,
            )
    ws.append(folder)
    return dict(
        path="Workspace/" + NAME,
        counts=dict(counts),
        parts=sum(counts.values()),
        sha256=sha256(ET.tostring(folder)).hexdigest(),
    )
