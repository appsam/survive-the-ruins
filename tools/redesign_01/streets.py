"""Coastal transfer 08. Local additive dressing after RD-B01 v2 and v3."""

import hashlib
import math
import random
from copy import deepcopy
from xml.etree import ElementTree as ET

NAME = "RD_B01_Streets"
ASPHALT, CONCRETE, METAL, SMOOTH = 1376, 816, 1088, 272
TAR = (63, 70, 72)
SEAL = (44, 51, 54)
GAP = (36, 43, 42)
FOG = (201, 195, 162)
OCHRE = (208, 152, 72)
VERDIGRIS = (58, 126, 123)
MOSS = (65, 80, 49)
RUST = (144, 83, 54)


def prop(i, k):
    return i.find(f"Properties/*[@name='{k}']")


def child(i, k):
    (node,) = (
        a
        for a in i.findall("Item")
        if a.findtext("Properties/string[@name='Name']") == k
    )
    return node


def apply(root):
    (ws,) = (i for i in root.iter("Item") if i.get("class") == "Workspace")
    if any(
        i.findtext("Properties/string[@name='Name']") == NAME
        for i in ws.findall("Item")
    ):
        raise ValueError("streets already applied")
    src = child(child(ws, "RD_B01_Transit"), "Coach")
    if src.get("class") != "Part" or src.findall("Item"):
        raise ValueError("v3 Coach required")
    rng = random.Random(838008)
    refs = {i.get("referent") for i in root.iter("Item")}
    counts = {}

    def ref(s):
        key = "RBX" + hashlib.sha256((NAME + "/" + s).encode()).hexdigest()[:32].upper()
        if key in refs:
            raise ValueError("reference conflict")
        refs.add(key)
        return key

    def group(k, kind="Model"):
        g = ET.Element("Item", {"class": kind, "referent": ref(k)})
        ET.SubElement(ET.SubElement(g, "Properties"), "string", name="Name").text = k
        if kind == "Model":
            folder.append(g)
            counts[k] = 0
        return g

    folder = group(NAME, "Folder")

    def part(label, center, size, axes, color, mat, roundPart=False):
        i = deepcopy(src)
        k = prop(model, "Name").text
        counts[k] += 1
        i.set("referent", ref(f"{k}-{counts[k]}"))
        r, g, b = color
        for key, value in {
            "Name": label,
            "Material": mat,
            "shape": 2 if roundPart else 1,
            "Color3uint8": 0xFF000000 | (r << 16) | (g << 8) | b,
            "CanTouch": "false",
            "CanQuery": "false",
            "CanCollide": "false",
            "Anchored": "true",
            "CastShadow": "false",
        }.items():
            prop(i, key).text = str(value)
        for entry, n in zip(prop(i, "size"), size):
            entry.text = str(round(n, 6))
        for entry, n in zip(
            prop(i, "CFrame"), [*center, *[a for row in zip(*axes) for a in row]]
        ):
            entry.text = str(round(n, 9))
        model.append(i)

    def bed(label, x, z, w, d, top, color, angle=0, mat=CONCRETE, disc=False):
        c, s = math.cos(angle), math.sin(angle)
        axes = ((c, 0, s), (0, 1, 0), (-s, 0, c))
        thickness = top + 0.04
        if disc:
            axes = ((0, 1, 0), (-1, 0, 0), (0, 0, 1))
        part(
            label,
            (x, (top - 0.04) / 2, z),
            (thickness, w, w) if disc else (w, thickness, d),
            axes,
            color,
            mat,
            disc,
        )

    def stroke(label, a, b, width, h, c, mat=CONCRETE):
        x, z = a
        u, v = b
        bed(
            label,
            (x + u) / 2,
            (z + v) / 2,
            math.dist(a, b) + width * 0.35,
            width,
            h,
            c,
            math.atan2(v - z, u - x),
            mat,
        )

    def chain(label, pts, w, h, c, mat=CONCRETE):
        for j, (a, b) in enumerate(zip(pts, pts[1:])):
            stroke(label, a, b, w, h + (j % 2) * 0.004, c, mat)

    def tint(c, n):
        k = rng.randint(-n, n)
        return tuple(i + k for i in c)

    model = group("HarbourLink")
    # Asymmetric two-lane elbow. Leave an eastern walkway for the supply and old stop.
    bed("CoastRoad", -60.5, -23, 102, 15, 0.067, TAR, mat=ASPHALT)
    bed("FreightRoad", -104.5, -92.4, 14, 123.9, 0.071, (67, 74, 74), mat=ASPHALT)
    bed("MarketApron", -114.8, -153, 22, 10, 0.077, TAR, mat=ASPHALT)
    bed("Knee", -103.33, -151.6, 8.2, 8.25, 0.079, TAR, 0.785, ASPHALT)
    bed("DepotBend", -98.8, -31.4, 6.45, 4.35, 0.074, TAR, -0.78, ASPHALT)
    bed("Junction", -111.4, -96, 5.3, 9.8, 0.121, (65, 71, 73), mat=ASPHALT)
    # The old canopy's three slabs, leaf piles and yellow bay stay above the new foundation.
    bed("StationFooting", -75.54, -35.1, 44.2, 9.19, 0.046, (110, 113, 102))
    bed("Apron", -93.98, -94.85, 7.04, 110.35, 0.058, (112, 117, 104))
    bed("SouthVerge", -60, -13.64, 102.8, 3.73, 0.064, (128, 125, 106))
    bed("LoadingKerb", -113, -58.63, 3, 86.28, 0.063, (110, 115, 105))
    bed("Paving", -34.5, -32.8, 37.9, 4.6, 0.064, (121, 124, 109))
    # Slightly different bedding planes and eroded joints break up the paving.
    for j in range(14):
        x = -94.61 + j * 5.79
        bed(
            "SaltSlab",
            x,
            -32.68,
            5.68,
            4.21,
            0.0785 + j * 0.00037,
            tint((149, 146, 127), 10),
        )
    for j in range(18):
        z = -42.9 - 6.05 * j
        bed(
            "Walk",
            -94.03,
            z,
            6.68,
            5.94,
            0.083 + j * 0.00041,
            tint((141, 142, 126), 10),
        )
    for j in range(4):
        bed(
            "OldPad",
            -96.27 + 5.45 * j,
            -37.26,
            5.35,
            4.53,
            0.071 + j * 0.001,
            tint((138, 135, 115), 10),
        )
    for x, z, end in [(-97.6, -30.56, -14), (-111.5, -15.53, -13)]:
        while x < end - 0.5:
            length = min(rng.uniform(4.1, 7.1), end - x)
            bed(
                "Kerb",
                x + length / 2,
                z,
                length - 0.09,
                0.57,
                rng.uniform(0.154, 0.213),
                tint((174, 166, 139), 18),
                rng.uniform(-0.012, 0.012),
            )
            x += length
    for x in [-97.52, -111.47]:
        for j in range(20):
            if x < -110 and j in (9, 10, 11):
                continue
            z = -33.5 - j * 6.02
            bed(
                "Kerb",
                x,
                z,
                0.59,
                5.92,
                rng.uniform(0.148, 0.209),
                tint((156, 155, 133), 14),
                rng.uniform(-0.008, 0.008),
            )
    for x in (-110.91, -98.09):
        for a, b in [(-31, -90.4), (-101.4, -148)]:
            stroke("Scupper", (x, a), (x, b), 0.54, 0.091, SEAL, ASPHALT)
    for z in (-29.98, -16.05):
        stroke("Scupper", (-97, z), (-12, z), 0.54, 0.093, SEAL, ASPHALT)
    model = group("Route08")
    for j in range(10):
        x = -99 + j * 9.21
        bed(
            "OchreDash",
            x,
            -23,
            rng.uniform(3.1, 5.3),
            0.31,
            0.102,
            tint(OCHRE, 18),
            rng.uniform(-0.016, 0.016),
        )
    for j in range(13):
        if j in (0, 7, 8):
            continue
        bed(
            "OchreDash",
            -104.5,
            -32.6 - j * 9.1,
            0.33,
            rng.uniform(3.3, 5.5),
            0.104,
            tint(OCHRE, 15),
        )
    chain(
        "Bend", [(-101.7, -23), (-103.65, -23.91), (-104.5, -26.2)], 0.31, 0.101, OCHRE
    )
    for x in [-110.05, -98.94]:
        for j, (a, b) in enumerate(
            [(-39, -58), (-59, -73.4), (-74.4, -86.2), (-103, -126), (-128, -146)]
        ):
            stroke("Edge", (x, a), (x, b), 0.18, 0.098, tint(FOG, 20))
    for a, b in [(-93, -80), (-55, -35), (-34, -14)]:
        stroke("Edge", (a, -29.12), (b, -29.12), 0.21, 0.096, FOG)
    # Ivory zebra crossings have missing ends and a gap below the bus stop.
    for x in [-87.25, -24]:
        for j in range(6):
            bed(
                "Crosswalk",
                x + rng.uniform(-0.19, 0.19),
                -28.43 + 2.15 * j,
                rng.uniform(3.3, 4.9),
                1.02,
                0.11,
                tint(FOG, 17),
            )
    for j in range(6):
        bed(
            "Crosswalk",
            -109.65 + 2.09 * j,
            -89.29,
            0.97,
            rng.uniform(3.2, 4.14),
            0.114,
            tint(FOG, 22),
        )
    for x in (-91.35, -83.41):
        bed("StopBar", x, -23, 0.45, 11.48, 0.107, FOG)
    # A worn hand-painted 08 tile. Its orientation follows the transit coach stencil.
    bed("RouteInlay", -74.8, -26.32, 6.75, 4.87, 0.107, VERDIGRIS, mat=CONCRETE)
    for n, x in enumerate((-76.07, -73.53)):
        for z in (-27.8, -24.84) if not n else (-27.8, -26.32, -24.84):
            bed("Stencil", x, z, 1.89, 0.39, 0.128, FOG)
        for dx in (-0.79, 0.79):
            bed("Stencil", x + dx, -26.32, 0.36, 2.91, 0.131, FOG)
    for j in range(5):
        bed(
            "BoardingTile", -76.6 + j * 3.54, -31.28, 3.39, 0.62, 0.124, tint(OCHRE, 10)
        )
    model = group("StormWorks")
    for x, z, angle in [
        (-80, -29.7, 0),
        (-92, -29.66, 0),
        (-98.45, -65, 1.57),
        (-110.45, -132, 1.57),
    ]:
        bed("DrainLip", x, z, 3.31, 1.31, 0.119, (113, 99, 78), angle, METAL)
        bed("Drain", x, z, 3.02, 1.09, 0.13, GAP, angle, METAL)
        for j in range(-2, 3):
            bed(
                "Grate",
                x + j * 0.54 * math.cos(angle),
                z + j * 0.54 * math.sin(angle),
                0.16,
                1.12,
                0.156,
                (119, 125, 113),
                angle,
                METAL,
            )
    for x, z in [(-80.3, -20.28), (-107.62, -59.36), (-101.32, -110.85)]:
        for j, (d, c) in enumerate(
            [(3.42, SEAL), (2.99, (134, 111, 83)), (2.51, (57, 64, 64))]
        ):
            bed("Manhole", x, z, d, d, 0.109 + j * 0.013, c, 0, METAL, True)
        for j in range(-1, 2):
            bed(
                "Grip",
                x + j * 0.43,
                z + j * 0.45,
                1.93 - abs(j) * 0.42,
                0.105,
                0.151,
                (130, 131, 114),
                -0.76,
                METAL,
            )
    model = group("Fracture")
    for x, z, w, d, a in [
        (-66, -20, 8, 4, 0.09),
        (-95, -24, 4, 5, -0.19),
        (-81, -26.8, 2.77, 3.6, -0.17),
        (-104, -46, 4, 5, 0.15),
        (-100, -76, 3, 7, -0.07),
        (-107, -121, 4.3, 6, 0.14),
        (-104, -143, 5, 4, -0.35),
        (-38, -25, 6, 4, 0.17),
    ]:
        bed("ColdPatch", x, z, w, d, 0.085, SEAL, a, ASPHALT)
        bed(
            "Aggregate",
            x,
            z,
            w - 0.32,
            d - 0.38,
            0.092,
            tint((77, 80, 77), 8),
            a,
            ASPHALT,
        )
    for x, z, a in [
        (-83, -21, -0.9),
        (-68, -28, 0.64),
        (-96, -32, 1.8),
        (-101, -51, 2.3),
        (-108, -81, 0.19),
        (-105, -108, -0.54),
        (-107, -134, 0.9),
        (-55, -24, 0.85),
    ]:
        pts = [(x, z)]
        for j in range(5):
            ang = a + rng.uniform(-0.88, 0.88)
            span = rng.uniform(0.74, 1.83)
            pts.append(
                (pts[-1][0] + span * math.cos(ang), pts[-1][1] + span * math.sin(ang))
            )
        chain("Fissure", pts, 0.113, 0.141, GAP)
        stroke(
            "Spall",
            pts[2],
            (pts[2][0] + math.sin(a) * 1.57, pts[2][1] - math.cos(a) * 1.57),
            0.084,
            0.139,
            GAP,
        )
    # Loose, grounded cable from the former station towards the service sleeve.
    chain(
        "Conduit",
        [
            (-72, -36),
            (-74.5, -34.8),
            (-78, -36.61),
            (-80.83, -36.2),
            (-82.32, -35.67),
            (-84, -36.65),
            (-87.17, -37),
            (-89.4, -36.74),
        ],
        0.142,
        0.166,
        (46, 52, 50),
        METAL,
    )
    bed("Ferrule", -89.44, -36.74, 0.59, 0.31, 0.199, RUST, -0.17, METAL)
    model = group("SaltGrass")
    for x, z in [
        (-78.8, -38.83),
        (-88.31, -38.9),
        (-93.81, -30.56),
        (-70, -15.28),
        (-61, -30.37),
        (-98, -52),
        (-91.38, -71),
        (-111.5, -84),
        (-98, -118),
        (-107, -155),
    ]:
        bed("Moss", x, z, 2.73, 1.4, 0.149, MOSS, rng.uniform(-0.8, 0.8), CONCRETE)
        for j in range(5):
            heading = rng.uniform(0, math.tau)
            c, s = math.cos(heading), math.sin(heading)
            ang = rng.uniform(0.29, 0.99)
            u, t = math.cos(ang), math.sin(ang)
            h = rng.uniform(0.6, 1.46)
            axes = ((c * u, -t, s * u), (c * t, u, s * t), (-s, 0, c))
            part(
                "Sedge",
                (
                    x + c * (h * t * 0.5 + 0.33),
                    0.04 + h * u * 0.5,
                    z + s * (h * t * 0.5 + 0.33),
                ),
                (0.235, h, 0.092),
                axes,
                rng.choice(
                    [(94, 126, 72), (137, 146, 66), (163, 154, 80), (72, 106, 66)]
                ),
                SMOOTH,
            )
    total = sum(counts.values())
    if total > 400:
        raise ValueError(counts)
    ws.append(folder)
    return dict(
        id="RD-B01-Streets",
        path="Workspace/" + NAME,
        parts=total,
        groups=counts,
        sha256=hashlib.sha256(ET.tostring(folder)).hexdigest(),
    )
