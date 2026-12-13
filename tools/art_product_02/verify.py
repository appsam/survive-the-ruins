"""Cross-check authority data, delivered GLBs, Studio output and the proposed bills of materials."""
from collections import Counter
from pathlib import Path
import csv
import json
import sys
import xml.etree.ElementTree as ET
from zipfile import ZipFile
from assemble import LOCK, children, name, src, digest

def load(f):
    return json.loads(f.read_bytes())

def readcsv(f):
    with f.open(encoding="utf-8-sig",newline="") as h:
        return list(csv.DictReader(h))

def coords(el):
    p=el.find('Properties/*[@name="CFrame"]')
    return [float(p.findtext(k)) for k in 'XYZ']

def assert_near(a,b):
    assert len(a)==len(b) and max(abs(x-y) for x,y in zip(a,b))<.001,(a,b)

def scripts(t):
    return {e.get('referent'):(name(e),digest((src(e).text or '').encode()))
            for e in t.iter("Item") if src(e) is not None}

def authority(t):
    return next(e for e in t.iter("Item") if name(e)=="RuinsDistrict")

def world(t, districts, s02):
    with ZipFile(districts/"review/A-local-input.zip") as z:
        placement=json.loads(z.read('placements.json'))
    data=Path("docs/spec/data")
    results={}
    m=children(authority(t))
    originals={k:children(m[n]) for k,n in [('buildings','Buildings'),('nodes','ResourceNodes')]}
    originals['loot']={name(i):i for house in originals["buildings"].values()
                          for i in children(house)['LootSites'].findall('Item')}
    for f,k,records,n in [('buildings','buildings','buildings',66),('nodes','nodes','nodes',188),
                          ('loot-site-refs','loot','sites',314)]:
        rows=load(data/("map-"+f+".json"))[records]
        assert len(rows)==n and {r["id"] for r in rows}==originals[k].keys()
        for r in rows:
            key=r['id']
            owner=originals[k][key]
            if k=='loot':
                v=coords(owner)
                if not key.startswith("S01"):
                    assert_near(v,placement[key[:3]][k][key]['target'])
            else:
                parts=[p for p in owner.iter('Item') if p.findtext('Properties/*[@name="CanCollide"]')=='true']
                assert len(parts)==(1 if k=='nodes' else 10),key
                base=next(p for p in parts if k=='nodes' or name(p)=='Floor')
                x,_,z=coords(base)
                assert_near([x,z],[r["x"],r["z"]])
            if key.startswith("S01"): continue
            fixed=placement[key[:3]][k][key]
            assert all(fixed[a]==v for a,v in r.items()),key
    for key,p in placement.items():
        ledger=(s02 if key=="S02" else districts/key)/"ledger"
        routes=load(ledger/"routes.json")
        ids=set(p["buildings"])|set(p["loot"])|set(p["nodes"])
        for radius in ("1","1.5"):
            checks=routes["byRadius"][radius]
            assert ids==set(checks),(key,len(checks),len(ids))
            assert all((r.get("entranceSteps",1)>0 and r.get("centerSteps",1)>0 and
                        r.get("travelSteps",1)>=0 and r.get("studsToTarget",0)<=5) for r in checks.values())
        count=10*len(p["buildings"])+len(p["nodes"])
        assert len(routes['boxes'])==count
        # Match each physical proxy by owner, center and size, not just a count.
        unmatched={}
        for k in ("buildings","nodes"):
            for oid in p[k]:
                unmatched[oid]=[i for i in originals[k][oid].iter('Item')
                                if i.findtext('Properties/*[@name="CanCollide"]')=='true']
        for owner,x,z,w,d,y,h,yaw in routes['boxes']:
            actual=min(unmatched[owner], key=lambda i:sum(abs(a-b) for a,b in zip(coords(i),[x,y,z])))
            assert_near(coords(actual),[x,y,z])
            actualSize=[float(actual.findtext('Properties/*[@name="size"]/'+axis)) for axis in "XYZ"]
            assert_near(sorted(actualSize),sorted([w,h,d]))
            unmatched[owner].remove(actual)
        results[key]=dict(proxies=count,routesPerRadius=len(ids),radii=[1,1.5],
                          source=digest((ledger/"routes.json").read_bytes()))
    assert sum(r['proxies'] for r in results.values())==774
    return results

def verify(normal, place, districts, s02, batch1, packet, d, pilot, out):
    out.mkdir(parents=True,exist_ok=True)
    assert digest(normal.read_bytes())==LOCK["normal"]
    t=ET.parse(place)
    old=ET.parse(normal)
    def physical(tree):
        return digest(ET.tostring(authority(tree)))
    assert physical(t)==physical(old)
    before,after=scripts(old),scripts(t)
    assert before.keys()==after.keys()
    delta=[a[0] for k,a in after.items() if a!=before[k]]
    assert sorted(delta)==["Art02Environment","MeshLibrary"],delta
    del old
    block=world(t,districts,s02)
    catalog=next(e for e in t.iter("Item") if name(e)=="ProductMeshes")
    installed=set(children(catalog))
    assert len(installed)==62
    packets=load(packet/"model-packets.json")
    slots=readcsv(d/"candidate-images.csv")
    assert {r["contentId"] for r in slots if r["batch"]!="unchanged"}==packets.keys()
    assert len({(i['page'],i['col'],i['row']) for i in slots})==len(slots)==165
    allkeys={r['id'] for r in load(Path("docs/spec/data/content.json"))["definitions"]}
    rules=load(Path("docs/spec/data/rules.json"))
    allkeys.update(r["id"] for r in rules["enemies"]+rules["bosses"])
    for product in load(Path("docs/spec/data/products.json"))["passes"]:
        benefit=product.get("benefit",{})
        if isinstance(benefit,dict) and "themeId" in benefit:
            theme=benefit["themeId"]
            allkeys.add(theme)
            allkeys.update(k+"_"+theme for k in benefit["robotTypes"])
    assert allkeys=={i["contentId"] for i in slots}
    records=load(pilot/"evidence/resources.json")
    assert len(records)==35 and len(set(r["assetId"] for r in records))==35
    assert all(str(r["scope"])=="10785089729" and str(r["creator"])=="11384580889"
               and r["priceCapRobux"]==0 for r in records)
    existing={r["uploadSHA256"]:r['assetId'] for r in records if r["kind"]=="Image"}
    ledger=[]
    pool=load(districts/'review/reuse.json')
    for key,v in pool["groups"].items():
        ledger.append(["B",v["first"],key,v["file"],v["sha256"],1,0,1,'NEEDS_REVIEW'])
    for key,v in pool["images"].items():
        prior=v.get("pilotPixelMatch")
        ledger.append(["B","shared",key,v["file"],v["sha256"],0,0 if prior else 1,0,prior or "NEEDS_REVIEW"])
    m2=packet.parents[1]
    batchPaths=[batch1,batch1.parent/"batch02",batch1.parent/"batch03"]+[m2/f"B0{i}" for i in range(4,9)]
    models,poses={},0
    for j,folder in enumerate(batchPaths,1):
        stage="LOCAL" if j<=3 else "NEXT"
        content=load(folder/"ledger/models.json")
        for channel,record in load(folder/"ledger/channels.json").items():
            assert record["sha256"] in existing,(channel,record["sha256"])
        if j==3:
            skin=load(folder/"qa/skin.json")
            pose=load(folder/"qa/pose_check.json")
            for key in ["BOT-02","BOT-03","BOT-04","BOT-05","BOT-06"]:
                assert len(skin[key]["names"])==6
                for lod in skin[key]["lods"].values():
                    assert lod["unweighted"]==lod["maxBindDiff"]==0 and lod["skinPreserved"]
                action="WORK" if key in ("BOT-02","BOT-05") else "ATTACK"
                expected={"MOVE",action,"CHARGE","HIT","DESTROY"}
                for lod in ("LOD0","LOD1"):
                    assert set(content[key][lod]["animationClips"])==expected
                for clip in expected:
                    assert pose[key][clip]["maxPoseMatrixDelta"]==0
                    poses+=1
        for key,rec in content.items():
            assert key not in models and key in allkeys and ((key in installed)==(j<=3)),key
            models[key]=stage
            for lod in ["LOD0","LOD1"]:
                meta=rec[lod]
                assert meta["maxDeltaStud"]<.001 and meta["triangles"]<=10000
                native=meta['nativeCandidate']
                assert digest((folder/native['path']).read_bytes())==native['sha256']
                if j<=3:
                    assert digest((folder/meta['game']['path']).read_bytes())==packets[key][lod]["glbSha256"]
                    assert packets[key][lod]["triangles"]==meta['triangles']
                ledger.append(["C",stage,key+"/"+lod,"B0"+str(j)+"/"+native['path'],native['sha256'],1,0,1,"PBR5_REUSE"])
            icon=folder/"icons/detail"/(key+".png")
            ledger.append(["D",stage,key,"B0"+str(j)+"/icons/detail/"+icon.name,digest(icon.read_bytes()),0,1,0,"NEEDS_REVIEW"])
    for stage,folder in [("LOCAL",batchPaths[2]),("NEXT",batchPaths[-1])]:
        pages=load(folder/"icons/pages.json")
        for key,v in pages.items():
            img=folder/v["path"]
            assert digest(img.read_bytes())==v["sha256"]
            ledger.append(["D",stage,key,folder.name+"/"+v["path"],v["sha256"],0,1,0,"ALTERNATIVE_PAGE_SETS"])
    assert len(models)==153 and allkeys==installed|set(models)
    assert len(installed-set(models))==12
    with (out/'batch-ledger.csv').open("w",newline="") as h:
        w=csv.writer(h)
        w.writerow(["team","stage","key","relativeSource","sha256","meshMax","imageMax","modelMax","reuseOrPending"])
        w.writerows(ledger)
    summary=dict(sha=digest(place.read_bytes()),base=LOCK["normal"],changed=delta,sources=len(after),
                 worldSHA256=physical(t),blocks=block,local=sorted(installed),future=len(allkeys-installed),
                 rigPoseComparisons=poses,slotCount=len(slots),pilot=Counter(r["kind"] for r in records))
    (out/'authority.json').write_text(json.dumps(summary,indent=2))
    print("PASS",len(block),"additional blocks, 774 proxies,",len(installed),"local products,",len(models),"new candidates")
if __name__=="__main__":
    if not __debug__:
        raise RuntimeError("Run with assertions enabled")
    verify(*map(Path,sys.argv[1:]))
