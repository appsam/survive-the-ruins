"""RD-B01 v3. Add once to a local XML tree after v2/level.py. No asset or script dependencies."""

from copy import deepcopy
import hashlib
import math
from xml.etree import ElementTree as ET

NAME = "RD_B01_Transit"
IRON = (76, 87, 82)
IVORY = (235, 220, 173)
MUSTARD = (212, 151, 55)
TEAL = (56, 142, 140)
RUST = (145, 75, 41)
SLATE = (43, 78, 80)
METAL, SMOOTH, CONCRETE = 1088, 272, 816


def field(item, key):
    return item.find(f"Properties/*[@name='{key}']")


def child(parent, key):
    (obj,) = [
        i
        for i in parent.findall("Item")
        if field(i, "Name") is not None and field(i, "Name").text == key
    ]
    return obj


def apply(root):
    (ws,) = (i for i in root.iter("Item") if i.get("class") == "Workspace")
    if any(
        i.findtext("Properties/string[@name='Name']") == NAME
        for i in ws.findall("Item")
    ):
        raise ValueError("RD-B01 transit already installed")
    shelter = child(child(ws, "RD_B01"), "SplitCanopy")
    template = child(shelter, "Crossbar")
    if (
        template.get("class") != "Part"
        or template.findall("Item")
        or tuple(float(t.text) for t in field(template, "CFrame")[:3])
        != (-66, 6.48, -36)
    ):
        raise ValueError("Expected v2 SplitCanopy geometry")
    refs = {i.get("referent") for i in root.iter("Item")}

    def ref(key):
        code = (
            "RBX" + hashlib.sha256((NAME + "/" + key).encode()).hexdigest()[:32].upper()
        )
        if code in refs:
            raise ValueError("Duplicate transit reference")
        refs.add(code)
        return code

    model = ET.Element("Item", {"class": "Model", "referent": ref("model")})
    ET.SubElement(ET.SubElement(model, "Properties"), "string", name="Name").text = NAME

    def part(label, center, size, axes, color, material, disc=False):
        i = deepcopy(template)
        i.set("referent", ref(f"{len(model)}-{label}"))
        r, g, b = color
        for key, val in {
            "Name": label,
            "Material": material,
            "shape": 2 if disc else 1,
            "Color3uint8": 0xFF000000 | (r << 16) | (g << 8) | b,
            "CanCollide": "false",
            "CanTouch": "false",
            "CanQuery": "false",
            "CastShadow": "false",
            "Anchored": "true",
        }.items():
            field(i, key).text = str(val)
        for entry, length in zip(field(i, "size"), size):
            entry.text = str(round(length, 6))
        for node, t in zip(
            field(i, "CFrame"), [*center, *[x for row in zip(*axes) for x in row]]
        ):
            node.text = str(round(t, 9))
        model.append(i)

    # Every skin, strap and painted motif follows the v2 1:5 roof pitch.
    c = 1 / math.sqrt(1.04)
    tangent = (1, 0, 0)
    normal = (0, c, -0.2 * c)
    slope = (0, 0.2 * c, c)

    def skin(label, x, z, w, d, base, top, color, m=SMOOTH, disc=False):
        delta = (base + top) * 0.5
        center = (x, 7.03 + 0.2 * (z + 36) + delta * c, z - 0.2 * delta * c)
        axes = (normal, (-1, 0, 0), slope) if disc else (tangent, normal, slope)
        size = (top - base, w, w) if disc else (w, top - base, d / c)
        part(label, center, size, axes, color, m, disc)

    skin("Enamel", -68.9, -36, 2.31, 5.77, 0.081, 0.216, (55, 125, 126))
    skin("TransitYellow", -64.68, -36, 5.97, 5.77, 0.081, 0.222, MUSTARD)
    skin("Salvage", -59.66, -36.53, 1.36, 4.71, 0.081, 0.196, TEAL)
    for x in (-73.07, -67.71, -61.64, -58.97):
        skin("StandingSeam", x, -36, 0.19, 6.03, 0.073, 0.32, IRON, METAL)
    skin("OxidizedGutter", -66, -33.1, 14.2, 0.24, 0.067, 0.33, (130, 112, 79), METAL)
    skin("ShearedLip", -59.46, -33.95, 0.76, 0.32, 0.09, 0.26, RUST, METAL)
    skin("OldPatch", -69.38, -34.12, 0.99, 0.78, 0.20, 0.249, (117, 157, 140), METAL)
    # The former bus line's stencil is baked into the canopy, with no floating label.
    skin("Coach", -64.72, -36.02, 4.53, 1.98, 0.215, 0.263, SLATE)
    for x, w in [(-66.12, 1.09), (-64.8, 1.04), (-63.39, 1.18)]:
        skin("Glazing", x, -36.37, w, 0.74, 0.255, 0.297, IVORY)
    for x in (-66.05, -63.44):
        skin("Wheel", x, -34.99, 0.81, 0, 0.213, 0.29, SLATE, SMOOTH, True)
    skin("WornStripe", -65.15, -35.46, 3.49, 0.14, 0.259, 0.301, IVORY)
    skin("Scuff", -62.96, -38.33, 1.27, 0.19, 0.207, 0.25, RUST)
    topCount = len(model) - 1

    # Set into the soil. Contacts stay below the avatar's feet and the existing travel lane stays open.
    def inset(label, x, z, w, d, deg, top, color, m=CONCRETE):
        a = math.radians(deg)
        co, si = math.cos(a), math.sin(a)
        part(
            label,
            (x, (top - 0.04) * 0.5, z),
            (w, top + 0.04, d),
            ((co, 0, si), (0, 1, 0), (-si, 0, co)),
            color,
            m,
        )

    for x, z, w, d, ang, tint, h in [
        (-71.73, -35.44, 5.36, 6.76, -2, (121, 119, 102), 0.079),
        (-66.38, -35.51, 5.18, 6.72, 0, (146, 137, 114), 0.084),
        (-60.92, -35.44, 5.51, 6.69, 1, (124, 125, 111), 0.073),
        (-75.43, -35.88, 2.49, 3.8, -9, (109, 104, 83), 0.058),
        (-83.25, -34.39, 4.26, 2.36, 21, (114, 97, 73), 0.061),
        (-86.03, -35.81, 3.33, 1.65, 31, (106, 94, 76), 0.052),
        (-89.89, -42.5, 3.84, 1.9, -23, (113, 102, 77), 0.062),
        (-90.52, -43.39, 2.45, 1.36, 6, (119, 106, 81), 0.069),
    ]:
        inset("WornApron", x, z, w, d, ang, h, tint)
    for x, z, w, d, ang in [
        (-74.8, -30.97, 3.7, 0.32, 0),
        (-70.52, -30.97, 3.96, 0.32, 0),
        (-64.7, -30.97, 5.81, 0.32, 0),
        (-59.4, -30.97, 2.79, 0.32, 0),
        (-77.8, -29.84, 3.5, 0.34, -44),
        (-56.87, -29.85, 3.29, 0.34, 46),
    ]:
        inset("FadedBay", x, z, w, d, ang, 0.111, (218, 170, 75))
    for x in (-64.4, -62.88, -61.36):
        inset("Hatch", x, -32.8, 1.86, 0.41, -49, 0.12, IVORY)
    # Windward drifts, irregular rather than a continuous decorative border.
    for x, z, ang in [(-74.2, -37.47, 32), (-86.6, -34.73, 8), (-91.1, -43.66, -54)]:
        inset("LeafLitter", x, z, 2.41, 0.88, ang, 0.107, (106, 75, 44))
        for j, (dx, dz, turn, tint) in enumerate(
            [
                (-0.74, 0.33, 56, (185, 130, 54)),
                (0.23, -0.24, -35, (161, 92, 42)),
                (0.94, 0.61, 22, (191, 153, 74)),
                (-0.1, 0.52, 78, (126, 137, 66)),
            ]
        ):
            inset(
                "Leaf",
                x + dx,
                z + dz,
                0.71 - 0.055 * j,
                0.33,
                ang + turn,
                0.158 + 0.014 * j,
                tint,
                SMOOTH,
            )
    ws.append(model)
    return dict(
        id="RD-B01-Transit",
        path="Workspace/" + NAME,
        parts=len(model) - 1,
        roof=topCount,
        ground=len(model) - 1 - topCount,
        sha256=hashlib.sha256(ET.tostring(model)).hexdigest(),
    )
