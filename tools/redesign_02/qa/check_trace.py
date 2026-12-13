"""Check measured placements and live target changes in an isolated Play run."""
from pathlib import Path
import json, sys

def turns(data):
    rows = data["events"]
    assert data["ok"] and data["okSize"] == data["okTurn"] == len(rows) == 8
    assert {(r["id"], r["requested"]) for r in rows} == {
        (key, turn) for key in ("FAC-01","FAC-06") for turn in (0,90,180,270)}
    for r in rows:
        assert r["code"] == "OK" and r["aligned"] and r["collidable"]
        assert r["centerGap"] < .005
        assert r["saved"] == r["requested"] == r["hitYaw"] == r["modelYaw"]
        base = next(z for z in rows if z["id"] == r["id"] and z["requested"] == 0)
        for axes in (("w","d"),("width","depth"),("artWidth","artDepth")):
            target = axes[::-1] if r["requested"] % 180 else axes
            for a,b in zip(axes,target):
                assert abs(r[a]-base[b]) < .005, (r["id"],r["requested"],a,b)
    print("PASS 8/8 placements. Persisted turn, collision axes, rendered pivot, center and uniform scale.")

def gate(data):
    assert data["status"] == "observed"
    trace = data["samples"]
    blocks = [[r for r in trace if r[0] == phase] for phase in ("sealed","dismantle","opening")]
    assert all(blocks) and sum(blocks,[]) == trace
    assert all(a[1] <= b[1] for a,b in zip(trace,trace[1:]))
    assert all(abs(r[10]+66) < .01 and abs(r[11]+54) < .01 for r in trace)
    assert trace[0][5:7] == [100,200]
    assert all(r[5] == 100 for r in trace[:-1]) and trace[-1][5] == 88
    assert data["wallAtOpening"] < 200
    assert all(r[6] == data["wallAtOpening"] for r in blocks[-1])
    remaining = data["events"][-7:]
    assert len({tuple(z[:2]) for z in remaining}) == 7
    assert {(x,z) for x,z,_ in remaining} == {
        (x,z) for x in (-18,-17,-16) for z in (-15,-14,-13) if (x,z) not in ((-17,-14),(-16,-14))}
    for x,z,hp in remaining:
        assert hp == (data["wallAtOpening"] if (x,z)==(-18,-14) else 200)
    # The closed side is west. Reaching the east half of the opening and
    # coming into range from there rules out a hit through the west wall.
    assert max(r[2] for r in blocks[-1]) > -60
    assert trace[-1][2] > -66 and abs(trace[-1][4]+54) < 2 and trace[-1][7] <= 4
    assert any(r[8] <= 4 for r in blocks[0])
    print("PASS sealed -> dismantling -> entry from east. Samples", len(trace), "front hp",
          data["wallAtOpening"], "hit distance",round(trace[-1][7],3))

if __name__ == "__main__":
    turns(json.loads(Path(sys.argv[1]).read_bytes()))
    gate(json.loads(Path(sys.argv[2]).read_bytes()))
