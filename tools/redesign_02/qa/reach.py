"""Headless PERSISTENT corridor and target audit, no Studio, no server actions."""

from collections import deque, Counter
from pathlib import Path
import math
import sys,hashlib
import json
from xml.etree import ElementTree as ET
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import solid as collision

# Geometry helpers and frozen routes from the RD01 station audit.
def cross(a,b):
    return (a[1]*b[2]-b[1]*a[2], a[2]*b[0]-b[2]*a[0], a[0]*b[1]-b[0]*a[1])


def sha(b):
    return hashlib.sha256(b).hexdigest()


def prop(i, k):
    return i.find(f"Properties/*[@name='{k}']")


def name(i):
    return prop(i, "Name").text


def vec(v):
    return tuple(float(t.text) for t in v)


def box(i):
    cf = vec(prop(i, "CFrame"))
    size = vec(prop(i, "size"))
    axes = [cf[3 + j : 12 : 3] for j in range(3)]
    assert (
        min(size) > 0.01
        and math.dist(cross(*axes[:2]), axes[2]) < 1e-5
        and all(abs(math.hypot(*u) - 1) < 1e-5 for u in axes)
    )
    extent = [sum(abs(ax[k]) * s for ax, s in zip(axes, size)) / 2 for k in range(3)]
    return tuple(round(x + t * d, 5) for t in (-1, 1) for x, d in zip(cf, extent))


def overlap(a, b):
    return all(a[k] < b[k + 3] and b[k] < a[k + 3] for k in range(3))


def intersect(a, b, box, r=0):
    lo, hi = 0.0, 1.0
    for j, (s, e) in enumerate(zip(a, b)):
        lower, h = box[j] - r, box[j + 3] + r
        if abs(e - s) < 1e-9:
            if not lower <= s <= h:
                return False
        else:
            d, f = sorted(((lower - s) / (e - s), (h - s) / (e - s)))
            lo = max(lo, d)
            hi = min(hi, f)
            if lo > hi:
                return False
    return True


def v(at, y=3):
    return (at[0], y, at[1])


def blockers(route, items, r=0):
    return sorted(
        set(
            n
            for a, b in zip(route, route[1:])
            for n, q in items
            if intersect(v(a), v(b), q, r)
        )
    )


base = Path(sys.argv[1]).read_bytes()
assert sha(base) == "c5a30a7f6f8e74b5cdcc4ec607c90c23ec497adff736387c1c6375d940dc2076"
root = ET.fromstring(base)
before = sha(ET.tostring(root))
(district,) = [i for i in root.iter("Item") if name(i) == "RuinsDistrict"]
ws = root.find(".//Item[@class='Workspace']")
report = collision.apply(root)
patch = ws[-1]
try:
    collision.apply(root)
except ValueError as e:
    assert "already installed" in str(e)
else:
    raise AssertionError("duplicate")
ws.remove(patch)
assert sha(ET.tostring(root)) == before
assert collision.apply(root) == report
ws.remove(ws[-1])
added = []
for i in patch.findall("Item"):
    assert all(
        prop(i, k).text == "true" for k in ("Anchored", "CanQuery", "CanCollide")
    )
    assert all(prop(i, k).text == "false" for k in ("CanTouch", "CastShadow"))
    assert prop(i, "Transparency").text == "1" and i.get("class") == "Part"
    b = box(i)
    assert not overlap(b, (-84, -0.1, -64, -52, 15, -40))
    added.append((name(i), b))
roads = []
existing = []
targets = {}
doors = {}
resources = {}
shortAxis = {}
world = Counter()
for g in district.findall("Item"):
    for b in g.findall("Item"):
        tag = name(b)
        if name(g) == "Buildings":
            world["buildings"] += 1
            if tag[:3] in ("S01", "S02"):
                piers = [
                    vec(prop(i, "CFrame"))
                    for i in b.findall("Item")
                    if name(i) == "FrontPier"
                ]
                assert len(piers) == 2
                f = vec(prop(collision.one(b, "Floor"), "CFrame"))
                front = round(piers[0][2] + math.copysign(0.5, piers[0][2] - f[2]))
                doors[tag] = [
                    (int(f[0]), int(front + math.copysign(k, front - f[2])))
                    for k in (6, 0)
                ] + [(int(f[0]), int(front - math.copysign(5, front - f[2])))]
        for i in b.iter("Item"):
            if prop(i, "size") is None:
                continue
            q = box(i)
            n = name(i)
            if n == "Road":
                roads.append(q)
            if "-FLOOR-" in n or "-CONTAINER-" in n:
                world["loot"] += 1
                if tag[:3] in ("S01", "S02"):
                    x, y, z = vec(prop(i, "CFrame"))[:3]
                    targets[n] = (x, y + 1, z)
            if n.startswith("Outdoor-") and n in ("Outdoor-06", "Outdoor-10"):
                x, y, z = vec(prop(i, "CFrame"))[:3]
                targets[n] = (x, y + 1, z)
            if n in ("Trunk", "Base") and name(g) == "ResourceNodes":
                world[n] += 1
                assert prop(i, "CanCollide").text == "true"
                if tag[:3] in ("S01", "S02"):
                    x, y, z = vec(prop(i, "CFrame"))[:3]
                    resources[tag] = (x, 3, z)
                    if n == "Base":
                        cf = vec(prop(i, "CFrame"))
                        shortAxis[tag] = (cf[5], cf[11], vec(prop(i, "size"))[2] / 2)
                    n = tag
            if prop(i, "CanCollide").text == "true" and q[4] > 0.15 and q[1] < 5.6:
                existing.append((n, q))
for i in ws.iter("Item"):
    if i.get("class") == "Terrain":
        continue
    if (
        prop(i, "CanCollide") is not None
        and prop(i, "CanCollide").text == "true"
        and prop(i, "size") is not None
    ):
        existing.append((name(i), box(i)))
assert not [(n, a) for n, b in added for a, q in existing if overlap(b, q)]
assert not [
    (n, q)
    for n, b in added
    for q in roads
    if overlap(b, (q[0], 0, q[2], q[3], 6, q[5]))
]
assert len(doors) == 12 and len(targets) == 56 and len(resources) == 28
routes = json.loads(Path(__file__).with_name("routes.json").read_text())
routes.update(
    spawn=[(-76, -32), (-96, -40)],
    returnLot=[(-76, -32), (-85, -35), (-90, -46), (-68, -52)],
    freight=[(-102, -23), (-102, -153), (-125, -153)],
    coast=[(-10, -23), (-76, -23)],
)
for k, points in routes.items():
    assert not blockers(points, added, 2), (k, blockers(points, added, 2))
for k, pts in doors.items():
    assert not blockers(pts, added + existing, 2), k


def reach(radius, obs):
    # Sweep a conservative square around each collidable box, then search at a one-stud spacing.
    stride = 803
    center = 401 * stride + 401
    grid = bytearray(stride * stride)
    grid[:stride] = grid[-stride:] = b"1" * stride
    for i in range(stride):
        grid[i * stride] = grid[(i + 1) * stride - 1] = 1
    for _, b in obs:
        left = max(-400, math.ceil(b[0] - radius))
        right = min(400, math.floor(b[3] + radius))
        if left > right:
            continue
        row = bytes([1]) * (right - left + 1)
        for z in range(
            max(-400, math.ceil(b[2] - radius)), min(400, math.floor(b[5] + radius)) + 1
        ):
            grid[center + z * stride + left : center + z * stride + right + 1] = row
    start = center - 32 * stride - 76
    assert grid[start] == 0
    todo = deque([start])
    grid[start] = 2
    while todo:
        u = todo.popleft()
        for nxt in (u - 1, u + 1, u - stride, u + stride):
            if grid[nxt] == 0:
                grid[nxt] = 2
                todo.append(nxt)

    def ok(x, z):
        return grid[center + z * stride + x] == 2

    witnesses = {}
    exactApproaches = {}
    for key, pts in doors.items():
        assert all(ok(x, z) for x, z in pts), (radius, key)
    for key, target in (targets | resources).items():
        x, _, z = target
        maxDist = 4 if key in resources else 10
        choices = sorted(
            (math.dist((i, 3, j), target), i, j)
            for i in range(round(x) - maxDist, round(x) + maxDist + 1)
            for j in range(round(z) - maxDist, round(z) + maxDist + 1)
            if ok(i, j)
        )
        nearby = [
            q
            for n, q in obs
            if n != key and q[0] - 10 <= x <= q[3] + 10 and q[2] - 10 <= z <= q[5] + 10
        ]
        for d, i, j in choices:
            if d > maxDist:
                break
            if not any(intersect((i, 3, j), target, b) for b in nearby):
                witnesses[key] = [i, j, round(d, 3)]
                break
        # A 4x3 rotated base may reach past radius four in its world AABB.
        # On the final step, test its real short face, including clearance along the segment.
        if key not in witnesses and key in shortAxis:
            dx, dz, half = shortAxis[key]
            for sign in (1, -1):
                dest = (x + sign * dx * 3.92, 3, z + sign * dz * 3.92)
                a, b = round(x + sign * dx * 7), round(z + sign * dz * 7)
                start = (a, 3, b)
                if (
                    not ok(a, b)
                    or min(
                        sign * ((p[0] - x) * dx + (p[2] - z) * dz)
                        for p in (start, dest)
                    )
                    <= half + radius
                ):
                    continue
                if any(
                    intersect(start, dest, q, radius) or intersect(dest, target, q)
                    for q in nearby
                ):
                    continue
                witnesses[key] = [round(dest[0], 4), round(dest[2], 4), 3.92]
                exactApproaches[key] = [a, b]
                break
    return dict(
        rotatedBaseApproachFrom=exactApproaches,
        count=len(witnesses),
        unreachable=sorted((targets | resources).keys() - witnesses.keys()),
        points=witnesses,
    )


checks = {}
for rad in (1.5, 2):
    ref = reach(rad, existing)
    result = reach(rad, existing + added)
    assert not set(result["unreachable"]) - set(ref["unreachable"])
    checks[rad] = dict(baselineMissing=ref["unreachable"], after=result)
out = dict(
    input=sha(base),
    module=sha(Path(collision.__file__).read_bytes()),
    proxy=report,
    world=dict(world),
    subset=dict(doors=doors, lootAndOutdoor=len(targets), nodes=len(resources)),
    checks=checks,
    routeCount=len(routes),
    roadOverlaps=0,
    oldSolidsOverlap=0,
    lotOverlap=0,
    restored=True,
    scope="Static conservative XZ boxes, no runtime NPC, jump, visual streaming or loot action.",
)
if __name__ == "__main__":
    print(json.dumps(out, indent=2))
