"""Verify the shipped Rojo model, source hashes and the recorded Studio route matrix."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
from xml.etree import ElementTree as ET

ROOT = Path(__file__).resolve().parents[3]
def read(path):
    return json.loads((ROOT/path).read_text())
def name(node):
    return node.findtext("Properties/string[@name='Name']")
def child(node,key):
    result=[i for i in node.findall("Item") if name(i)==key]
    assert len(result)==1,(name(node),key)
    return result[0]
def coord(node,axis):
    return float(node.findtext("Properties/CoordinateFrame[@name='CFrame']/"+axis))
def close(actual,expected):
    assert abs(actual-expected)<.01,(actual,expected)
def run(path):
    root=ET.parse(path).getroot()
    pack=child(child(root.find("Item[@class='ServerStorage']"),"ServerAssets"),"content04")
    model=child(pack,"RuinsDistrict")
    assert all(x.get("class") in {"Model","Folder","Part"} for x in model.iter("Item"))
    layout=read("docs/spec/data/map-buildings.json")
    nodes=read("docs/spec/data/map-nodes.json")["nodes"]
    sites=read("docs/spec/data/map-loot-site-refs.json")["sites"]
    compiled=read("assets/source/content04/Layout.json")
    assert compiled=={**layout,"nodes":nodes,"sites":sites}
    ground=child(child(model,"Terrain"),"Ground")
    for axis in ("X","Z"):
        close(float(ground.findtext("Properties/Vector3[@name='size']/"+axis)),layout["worldSizeStuds"])
    houses=child(model,"Buildings")
    assert len(houses.findall("Item"))==66
    for b in layout["buildings"]:
        floor=child(child(houses,b["id"]),"Floor")
        close(coord(floor,"X"),b["x"])
        close(coord(floor,"Z"),b["z"])
        for axis in ("X","Z"):
            close(float(floor.findtext("Properties/Vector3[@name='size']/"+axis)),b["size"+axis])
    assert Counter((name(h),name(s)) for h in houses.findall("Item") for s in child(h,"LootSites").findall("Item"))==Counter(
        (s["buildingId"],s["id"]) for s in sites)
    resource=child(model,"ResourceNodes")
    assert len(resource.findall("Item"))==len(nodes)==188
    for n in nodes:
        anchor=child(child(resource,n["id"]),"Trunk" if n["type"]=="WOOD" else "Base")
        close(coord(anchor,"X"),n["x"])
        close(coord(anchor,"Z"),n["z"])
    assert sorted(name(c) for c in child(model,"Candidates").findall("Item"))==sorted(
        [f"Outdoor-{i:02}" for i in range(1,17)]+[f"Recovery-{i}" for i in range(1,5)])
    for key,pos in layout["regionEntrances"].items():
        gate=child(child(model,"Gates"),key)
        assert gate.findtext("Properties/bool[@name='CanCollide']","true")=="true"
        close(coord(gate,"X"),pos[0]); close(coord(gate,"Z"),pos[1])
    for key,a in layout["bossArenas"].items():
        arena=child(child(model,"Arenas"),key)
        for axis,val in zip("XZ",a["centerXZ"]):
            close(coord(arena,axis),val)
    ledger=read("assets/manifest/content04.json")
    for relative,checksum in ledger["hashes"].items():
        assert hashlib.sha256((ROOT/relative).read_bytes()).hexdigest()==checksum,relative
    for m in ledger["models"]:
        assert hashlib.sha256((ROOT/m["export"]).read_bytes()).hexdigest()==m["sha256"]
        assert len(child(child(pack,"Kit"),m["id"]).findall("Item"))==m["parts"]
    for rig in ledger["rigged"].values():
        assert hashlib.sha256((ROOT/rig["path"]).read_bytes()).hexdigest()==rig["sha256"]
    report=read("docs/evidence/CONTENT-04/studio.json")
    assert not report["final"]["failures"]
    expected={"entry":66,"street":66,"loot":314,"node":188,"candidate":20,"closed":4,"open":2,"arena":2}
    assert report["final"]["cases"]=={f"{k}{r}":v for k,v in expected.items() for r in (2,3)}
    assert report["authority"]["build"]==report["authority"]["loot"]=="OK"
    assert report["authority"]["overlap"]==report["authority"]["arena"]=="BLOCKED"
    print("PASS CONTENT-04 release model, GLB hashes, canonical coordinates and Studio route matrix")

if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("place",type=Path)
    run(parser.parse_args().place)
