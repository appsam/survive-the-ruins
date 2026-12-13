"""Add only the eastern merge between CoastRoad and the v7 Bridge03 through road."""

import hashlib
import math
from copy import deepcopy
from xml.etree import ElementTree as ET

NAME = "RD_B01_EastMerge"


def prop(i, key):
    return i.find(f"Properties/*[@name='{key}']")


def child(parent, name):
    (hit,) = (
        i
        for i in parent.findall("Item")
        if i.findtext("Properties/string[@name='Name']") == name
    )
    return hit


def apply(root):
    (ws,) = (i for i in root.iter("Item") if i.get("class") == "Workspace")
    if any(
        i.findtext("Properties/string[@name='Name']") == NAME
        for i in ws.findall("Item")
    ):
        raise ValueError("east merge already installed")
    road = child(child(child(ws, "RD_B01_Streets"), "HarbourLink"), "CoastRoad")
    if (
        road.get("class") != "Part"
        or road.findall("Item")
        or tuple(round(float(a.text), 6) for a in prop(road, "size"))
        != (102, 0.107, 15)
        or tuple(round(float(a.text), 6) for a in prop(road, "CFrame")[:3])
        != (-60.5, 0.0135, -23)
    ):
        raise ValueError("Unexpected CoastRoad geometry")
    # Studio round-trips include identity metadata. Keep only the visual template fields.
    template = ET.Element("Item", {"class": "Part"})
    properties = ET.SubElement(template, "Properties")
    for key in (
        "Name",
        "Anchored",
        "CanCollide",
        "CanTouch",
        "CanQuery",
        "CastShadow",
        "shape",
        "Material",
        "TopSurface",
        "BottomSurface",
        "Color3uint8",
        "CFrame",
        "size",
    ):
        properties.append(deepcopy(prop(road, key)))
    for node in template.iter():
        node.tail = None
        if len(node):
            node.text = None
    refs = {i.get("referent") for i in root.iter("Item")}

    def ref(index):
        key = (
            "RBX" + hashlib.sha256(f"{NAME}/{index}".encode()).hexdigest()[:32].upper()
        )
        if key in refs:
            raise ValueError("east merge ref conflict")
        refs.add(key)
        return key

    model = ET.Element("Item", {"class": "Model", "referent": ref(0)})
    ET.SubElement(ET.SubElement(model, "Properties"), "string", name="Name").text = NAME

    def slab(label, x, z, w, d, y, color, angle=0, mat=1376):
        i = deepcopy(template)
        i.set("referent", ref(len(model)))
        r, g, b = color
        co, si = math.cos(angle), math.sin(angle)
        for k, val in {
            "Name": label,
            "Material": mat,
            "Color3uint8": 0xFF000000 | (r << 16) | (g << 8) | b,
            "CanQuery": "false",
            "CanTouch": "false",
            "CanCollide": "false",
            "CastShadow": "false",
            "Anchored": "true",
        }.items():
            prop(i, k).text = str(val)
        for n, v in zip(prop(i, "size"), (w, y + 0.04, d)):
            n.text = str(round(v, 7))
        for n, v in zip(
            prop(i, "CFrame"), (x, (y - 0.04) * 0.5, z, co, 0, -si, 0, 1, 0, si, 0, co)
        ):
            n.text = str(round(v, 9))
        model.append(i)

    def line(label, a, b, w, y, c, mat=816):
        x, z = a
        u, v = b
        slab(
            label,
            (x + u) * 0.5,
            (z + v) * 0.5,
            math.dist(a, b) + w * 0.21,
            w,
            y,
            c,
            math.atan2(v - z, u - x),
            mat,
        )

    # Bridge03 tops at .105. Cover the old white shoulder but keep its centre paint and zebra fans visible.
    asphalt = (68, 74, 75)
    slab("TieIn", -9.84, -23, 8.23, 15.05, 0.129, asphalt)
    slab("NorthBell", -8.15, -30.08, 5.32, 5.32, 0.124, (71, 76, 77), math.pi / 4)
    slab("SouthBell", -8.83, -15.99, 5.57, 5.57, 0.121, (70, 76, 77), math.pi / 4)
    slab("NorthLanding", -13.14, -32.68, 4.86, 4.53, 0.114, (131, 132, 116), mat=816)
    slab("SouthLanding", -11.78, -13.94, 3.68, 3.61, 0.115, (137, 135, 115), mat=816)
    for curve in [
        [
            (-14.03, -30.55),
            (-11.64, -30.55),
            (-9.73, -31.46),
            (-8.13, -33.45),
            (-8.13, -35.24),
        ],
        [
            (-13.12, -15.51),
            (-11.72, -15.51),
            (-9.84, -14.85),
            (-8.14, -12.92),
            (-8.14, -11.11),
        ],
    ]:
        for j, (a, b) in enumerate(zip(curve, curve[1:])):
            line(
                "CornerKerb",
                a,
                b,
                0.51,
                0.192 + j * 0.006,
                [(154, 150, 126), (182, 169, 135), (155, 149, 127), (137, 138, 120)][j],
            )
    line("YieldBar", (-12.04, -28.86), (-12.04, -23.63), 0.41, 0.151, (189, 182, 149))
    line("Guideline", (-16.84, -23), (-14.51, -23), 0.31, 0.118, (197, 145, 67))
    for j in range(3):
        line(
            "BrokenShoulder",
            (-7.52, -26.88 + 3.9 * j),
            (-7.52, -25.48 + 3.9 * j),
            0.19,
            0.151,
            (156, 153, 132),
        )
    line("Seal", (-13.42, -18.51), (-11.15, -19.73), 0.105, 0.152, (43, 49, 50))
    line("Seal", (-11.15, -19.73), (-9.76, -19.54), 0.097, 0.154, (43, 49, 50))
    ws.append(model)
    return dict(
        id="RD-B01-EastMerge",
        path="Workspace/" + NAME,
        parts=len(model) - 1,
        sha256=hashlib.sha256(ET.tostring(model)).hexdigest(),
    )
