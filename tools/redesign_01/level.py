"""RD-B01. Append the wayfinding layer once, before serialising the local play copy."""

import hashlib
import math
import xml.etree.ElementTree as ET

NAME = "RD_B01"
LOT = (-84, -64, -52, -40)  # x min, z min, x max, z max
IRON, RUST, BONE, GOLD, SEA, WICK, DARK = (
    (49, 61, 65),
    (143, 71, 43),
    (220, 207, 166),
    (227, 142, 38),
    (37, 112, 116),
    (255, 193, 97),
    (41, 48, 48),
)
METAL, CONCRETE, FABRIC, NEON, PLATE = 1088, 816, 1312, 288, 1056


def unit(a):
    return tuple(x / math.hypot(*a) for x in a)


def cross(a, b):
    return tuple(a[i - 2] * b[i - 1] - a[i - 1] * b[i - 2] for i in range(3))


def value(parent, kind, name, v):
    ET.SubElement(parent, kind, name=name).text = str(v)


def apply(root):
    (ws,) = (i for i in root.iter("Item") if i.get("class") == "Workspace")
    if any(
        i.findtext("Properties/string[@name='Name']") == NAME
        for i in ws.findall("Item")
    ):
        raise ValueError("RD_B01 already installed")
    refs = {i.get("referent") for i in root.iter("Item")}
    made = []

    def item(parent, kind, name):
        ref = (
            "RBX"
            + hashlib.sha256(f"{NAME}/{len(made)}/{name}".encode())
            .hexdigest()[:32]
            .upper()
        )
        if ref in refs:
            raise ValueError("RD_B01 referent conflict")
        refs.add(ref)
        i = ET.Element("Item", {"class": kind, "referent": ref})
        made.append(i)
        value(ET.SubElement(i, "Properties"), "string", "Name", name)
        if parent is not None:
            parent.append(i)
        return i

    folder = item(None, "Folder", NAME)

    def beam(name, a, b, h, w, color, material=METAL, pipe=False):
        v = tuple(t - s for s, t in zip(a, b))
        x = unit(v)
        z = unit(cross(x, (0, 1, 0) if abs(x[1]) < 0.99 else (0, 0, 1)))
        axes = (x, cross(z, x), z)
        i = item(group, "Part", name)
        p = i.find("Properties")
        for key, state in [
            ("Anchored", True),
            ("CanCollide", False),
            ("CanTouch", False),
            ("CanQuery", False),
            ("CastShadow", material != NEON and h > 0.22),
        ]:
            value(p, "bool", key, str(state).lower())
        for key, token in [
            ("shape", 2 if pipe else 1),
            ("Material", material),
            ("TopSurface", 0),
            ("BottomSurface", 0),
        ]:
            value(p, "token", key, token)
        r, g, blue = color
        value(p, "Color3uint8", "Color3uint8", 0xFF000000 | (r << 16) | (g << 8) | blue)
        cf = ET.SubElement(p, "CoordinateFrame", name="CFrame")
        size = ET.SubElement(p, "Vector3", name="size")
        for j, k in enumerate("XYZ"):
            ET.SubElement(size, k).text = str(round((math.hypot(*v), h, w)[j], 7))
            ET.SubElement(cf, k).text = str(round((a[j] + b[j]) / 2, 7))
        for j in range(3):
            for k in range(3):
                ET.SubElement(cf, f"R{j}{k}").text = str(round(axes[k][j], 9))
        return i

    def tube(name, x, z, y, top, d, c, m=METAL):
        return beam(name, (x, y, z), (x, top, z), d, d, c, m, True)

    def lamp(x, z, y):
        tube("Basket", x, z, y - 0.19, y, 0.89, IRON)
        i = tube("OilGlass", x, z, y, y + 0.78, 0.62, WICK, NEON)
        tube("RainCap", x, z, y + 0.78, y + 0.94, 1.01, RUST)
        p = item(i, "PointLight", "WarmPool").find("Properties")
        value(p, "float", "Range", 12)
        value(p, "float", "Brightness", 0.84)
        value(p, "bool", "Shadows", "false")
        rgb = ET.SubElement(p, "Color3", name="Color")
        for k, v in zip("RGB", (1, 0.64, 0.29)):
            ET.SubElement(rgb, k).text = str(v)

    def vane(x, z, y, dx, dz, color, lit=False):
        # A bent pair of salvaged semaphore blades. The seam faces the path.
        tube("Casting", x, z, -0.12, 0.6, 1.47, IRON, PLATE)
        tube("Oxide", x, z, 0.48, 1.64, 0.83, RUST)
        tube("Stanchion", x, z, 1.51, y, 0.34, IRON)
        tube("Band", x, z, 1.65, 2.13, 0.51, BONE)
        for k, (f, c) in enumerate([(1, color), (0.69, BONE)]):
            a = y - 0.64 - k * 1.13
            beam(
                "WindFin",
                (x, a, z),
                (x + dx * f, a - 0.48 * f, z + dz * f),
                0.9,
                0.19,
                c,
                FABRIC,
            )
        if lit:
            lamp(x, z, y)

    def track(x, z, dx, dz, length, side=1):
        u, v = unit((dx, dz))
        for off, span, c in [(0, length, DARK), (2.65 * side, length * 0.72, RUST)]:
            a, b = x - v * off, z + u * off
            beam(
                "InlaidRut",
                (a, 0.04, b),
                (a + u * span, 0.04, b + v * span),
                0.208,
                0.42,
                c,
                CONCRETE,
            )
        beam(
            "BrokenReflector",
            (x, 0.057, z),
            (x + u * 1.4, 0.057, z + v * 1.4),
            0.225,
            0.5,
            GOLD,
            PLATE,
        )

    group = item(folder, "Model", "Fork")
    track(-5, -2, -12, -5, 8)
    track(-20, -8, -11, -6, 6.4)
    vane(-17, -12, 6.4, -4, -1.6, GOLD, True)
    track(-34, -15, -8, -3, 7)
    track(-50, -21, -12, -5, 9, -1)
    group = item(folder, "Model", "SplitCanopy")
    # Former dispatch stop. Open at both ends. No solid wall or fake container.
    for x in (-72, -60):
        tube("Foot", x, -36, -0.14, 0.67, 1.12, RUST)
        tube("Pier", x, -36, 0.59, 6.88, 0.33, IRON)
        tube("Hoop", x, -36, 1.4, 2.07, 0.45, GOLD)
        beam("Yoke", (x, 6.22, -39), (x, 7.42, -33), 0.29, 0.31, IRON)
        for s in (-1, 1):
            beam(
                "Brace",
                (x, 4.7, -36),
                (x, 6.79 + 0.44 * s, -36 + 2.2 * s),
                0.23,
                0.23,
                RUST,
            )
    for z1, z2, y1, y2, c in [(-39, -36, 6.43, 7.03, SEA), (-36, -33, 7.03, 7.63, SEA)]:
        beam("Canvas", (-66, y1, z1), (-66, y2, z2), 0.21, 14.4, c, FABRIC)
    for z, y, c in [(-39, 6.43, IRON), (-33, 7.63, GOLD)]:
        beam("Hem", (-73.38, y - 0.19, z), (-58.62, y - 0.19, z), 0.5, 0.28, c)
    for x in (-71.25, -70.4, -60.8):
        beam("RepairTape", (x, 6.55, -39), (x, 7.75, -33), 0.075, 0.46, BONE, FABRIC)
    beam("Crossbar", (-72, 6.48, -36), (-60, 6.48, -36), 0.25, 0.28, IRON)
    lamp(-72, -36, 6.9)
    track(-68, -28, -7, -3, 7.7)
    track(-83, -35, -9, -4, 6)
    group = item(folder, "Model", "MarketTurn")
    vane(-108, -44, 7.4, 0.35, -4.6, GOLD, True)
    track(-97, -54, -1, -8, 9)
    track(-101, -75, 0, -9, 8, -1)
    vane(-107, -84, 5.8, 0.3, -3.5, GOLD)
    track(-103, -102, 0, -9, 8)
    track(-102, -122, 0, -8, 7, -1)
    vane(-109, -143, 7.1, -3.6, -2.8, GOLD)
    track(-106, -153, -8, -3, 9)
    track(-126, -161, -6, -5, 8, -1)
    vane(-150, -157, 6, 1.2, -3.5, GOLD)
    group = item(folder, "Model", "ServiceFork")
    # Cool fins repeat in pairs at the garage, distinct from the market approach.
    vane(17, -14, 5.6, 3.5, -1.5, SEA)
    track(26, -11, 7, -3, 6)
    track(48, -20, 7, -3, 9)
    track(74, -31, 7, -3, 7)
    vane(98, -51, 6.8, 2.6, -3.1, SEA)
    track(109, -57, 4, -6, 7)
    track(124, -76, 5, -6, 7)
    vane(151, -99, 5.9, -3, -1, SEA)
    ws.append(folder)
    return {
        "id": "RD-B01",
        "path": "Workspace/" + NAME,
        "models": [
            i.findtext("Properties/string[@name='Name']")
            for i in folder.findall("Item")
        ],
        "parts": sum(i.get("class") == "Part" for i in made),
        "lights": sum(i.get("class") == "PointLight" for i in made),
        "clearXZ": list(LOT),
        "sha256": hashlib.sha256(ET.tostring(folder)).hexdigest(),
    }
