"""Add local presentation data to the frozen normal Place, never to a published Place."""
import argparse
import base64
import csv
from compression import zstd
from hashlib import sha256
import json
from pathlib import Path
import struct
import subprocess
import xml.etree.ElementTree as ET
from zipfile import ZipFile

HERE = Path(__file__).resolve().parent
LOCK = {
    "normal": "a55c7c79e6961f1bfc6bea983afdc1aa2b2bde778d5cc213d152314836887893",
    "city": "c4e69f4f0f73913a320c8fd567895ed50ad542f63b9459b73bf510cff046b90f",
    "Models.rbxmx": "3a9bf676fb5bd0fe2cb5c2e0ac0168c6d6717d30c88252e87b41dbe6e6f0f66c",
    "model-packets.json": "4da38a107e0d0406f58cc7ee38305834c894dd5c818ad08ff7f172b32410ffa2",
    "FieldPlates.rbxmx": "7a540e7432f63dcddc98493e60c5c49ffbdfe71beb0a762894ab89077ac0cdaf",
    "DetailPlates.rbxmx": "27a9d7d6f5537d93de9554e6aa0ee645ac8ffb3a11b1a42cd502ead7cbbda765",
}

def digest(raw):
    return sha256(raw).hexdigest()

def compact(obj):
    return json.dumps(obj, ensure_ascii=False, separators=(",", ":"), allow_nan=False)

def name(i):
    return i.findtext("Properties/*[@name='Name']", i.get("class"))

def src(i):
    return i.find("Properties/*[@name='Source']")

def children(i):
    return {name(el): el for el in i.findall("Item")}

def item(parent, label, value=None):
    e = ET.SubElement(parent, "Item", {"class": "Folder" if value is None else "StringValue"})
    p = ET.SubElement(e, "Properties")
    ET.SubElement(p, "string", name="Name").text = label
    if value is not None:
        ET.SubElement(p, "string", name="Value").text = value
    return e

def packet(root, label, raw):
    dest = item(root, label)
    encoded = base64.b64encode(zstd.compress(raw, level=5)).decode()
    for n in range(0, len(encoded), 120000):
        item(dest, str(n // 120000 + 1), encoded[n:n+120000])

def geometry(raw):
    length, = struct.unpack_from("<I", raw, 12)
    doc = json.loads(raw[20:20+length])
    node, = doc["nodes"]
    assert set(node) <= {"name","mesh"} and not doc.get("skins")
    prim, = doc["meshes"][node["mesh"]]["primitives"]
    def read(index, fmt):
        a = doc["accessors"][index]
        v = doc["bufferViews"][a["bufferView"]]
        at = 28+length+v.get("byteOffset",0)+a.get("byteOffset",0)
        codec = struct.Struct("<"+fmt)
        assert v.get("byteStride",codec.size) == codec.size
        return list(codec.iter_unpack(raw[at:at+a["count"]*codec.size]))
    pos, normals, uv = (read(prim["attributes"][k],fmt) for k,fmt in
                        [("POSITION","3f"),("NORMAL","3f"),("TEXCOORD_0","2f")])
    center = [(min(col)+max(col))/2/.28 for col in zip(*pos)]
    indices = read(prim["indices"],{5123:"H",5125:"I"}[doc["accessors"][prim["indices"]]["componentType"]])
    assert len(indices)%3 == 0 and max(indices)[0]<len(pos)
    blob = bytearray()
    for p,n,u in zip(pos,normals,uv,strict=True):
        blob.extend(struct.pack("<8f",*(v/.28-c for v,c in zip(p,center)),*n,*u))
    blob.extend(struct.pack("<"+"I"*len(indices),*(v for v, in indices)))
    return blob, len(pos), len(indices)//3, center

def city(pack, z):
    placements = json.loads(z.read("placements.json"))
    assert len(placements)==9
    s01 = json.loads(children(pack)["MaterialManifest"].findtext("Properties/*[@name='Value']"))
    images = {r["pixelHash"]:dict(w=r["w"],h=r["h"],id=k) for k,r in s01["images"].items()}
    pool = item(pack,"DistrictPool")
    shapes = item(pool,"Shapes")
    img = item(pool,"Images")
    meta, blocks, files, ledger = {}, {}, {}, []
    image_hashes = set()
    for key,region in placements.items():
        limits = [[10000,-10000] for _ in range(3)]
        block = blocks[key] = {"bounds": limits, "roads": region["roadsXZWD"]}
        for mode,suffix in (("Optimized","near"),("Distant","far")):
            plan = json.loads(z.read(f"plans/{key}_{suffix}.json"))
            assert block.setdefault("materials",plan["bindings"]) == plan["bindings"]
            rows = []
            for r in plan["parts"]:
                asset = r["asset"]
                assert not any(r[a] for a in ("CanCollide","CanQuery","CanTouch"))
                if asset not in meta:
                    raw = z.read(r["file"])
                    assert digest(raw)==r["sha256"]
                    data,nv,nf,center = geometry(raw)
                    packet(shapes,asset,data)
                    meta[asset] = nv,nf,center,r["sha256"]
                    ledger.append([key,"Mesh",r["file"],r["sha256"],asset,nf])
                nv,nf,center,h = meta[asset]
                assert h == r["sha256"] and nf==r["triangles"] and nf<=10000
                for j,c in enumerate(r["centerStuds"]):
                    assert abs(c-r["pivotStuds"][j]-center[j])<.001,(asset,c,r["pivotStuds"],center)
                    limits[j][0] = min(limits[j][0],c-r["sizeStuds"][j]/2)
                    limits[j][1] = max(limits[j][1],c+r["sizeStuds"][j]/2)
                layer = r["layer"]
                if layer=="Roof":
                    layer="roof"
                if layer=="interaction":
                    assert r["owner"] in region["loot"] or r["owner"] in region["nodes"]
                    layer="loot" if r["owner"] in region["loot"] else "static"
                rows.append(dict(owner=r["owner"], layer=layer, mat=r["material"], asset=asset,
                                 center=r["centerStuds"], nv=nv, nf=nf, offset=0))
            item(pool,key+mode,compact(rows))
            files[key+mode]=dict(groups=len(rows),triangles=sum(a["nf"] for a in rows))
        for channels in block["materials"].values():
            for label in channels.values():
                if label in image_hashes:
                    continue
                image_hashes.add(label)
                path=f"images/{label}.png"
                png=z.read(path)
                w,h=struct.unpack_from(">II",png,16)
                pixels=subprocess.check_output(["ffmpeg","-v","error","-i","pipe:0","-f","rawvideo",
                                                "-pix_fmt","rgba","pipe:1"],input=png)
                assert len(pixels)==w*h*4 and digest(pixels)==label
                ledger.append([key,"Image",path,digest(png),label,""])
                if label not in images:
                    packet(img,label,pixels)
                    images[label]=dict(w=w,h=h)
    assert len(meta)==788 and len(image_hashes)==41
    blocks["S01"]=dict(bounds=json.loads(children(pack)["Bounds"].findtext("Properties/*[@name='Value']")),
                        materials={k:{ch:s01["images"][i]["pixelHash"] for ch,i in v.items()}
                                   for k,v in s01["materials"].items()},roads=[])
    item(pool,"Index",compact(dict(images=images,blocks=blocks)))
    return ledger,files

def models(root, cp):
    groups = children(ET.parse(cp/"Models.rbxmx").find("Item"))
    index = json.loads((cp/"model-packets.json").read_bytes())
    products = root["ProductMeshes"]
    surface = children(children(root["MeshLibrary"])["HeroSurface04"])["Models"]
    assert len(groups)==50 and groups.keys()==index.keys() and not groups.keys() & children(products).keys()
    assert groups.keys() <= children(root["Catalog"]).keys()
    ledger = []
    for key, group in groups.items():
        surface.append(group)
        marker = item(products,key)
        item(marker,"LocalSurface","C04")
        row = index[key]
        assert row["LOD0"]["rest"] == row["LOD1"]["rest"]
        for lod in ("LOD0","LOD1"):
            m=row[lod]
            assert len(m["rest"])==(6 if key.startswith("BOT-") else 0)
            parts = children(children(group)[lod])
            data = base64.b64decode("".join(parts[str(n)].findtext("Properties/*[@name='Value']") for n in range(len(parts))))
            nv,ni=struct.unpack_from("<II",data)
            assert digest(data)==m["packetSha256"] and nv==m["vertices"] and ni==3*m["triangles"]
            assert len(data)==20+nv*33+ni*2
            assert children(group)[lod+"SHA"].findtext("Properties/*[@name='Value']")==m["glbSha256"]
            assert set(data[52:20+33*nv:33]) <= (set(range(1,7)) if m["rest"] else {0})
            item(marker,lod,compact(dict(sourceSha256=m["glbSha256"],joints=m["rest"],geometry="")))
            ledger.append([key,"Mesh",f"game/{lod}/{key}.glb",m["glbSha256"],m["packetSha256"],ni//3])
    assert len(children(products))==62
    return ledger

def main():
    if not __debug__:
        raise RuntimeError("Run without -O. Frozen source checks are mandatory.")
    parser=argparse.ArgumentParser()
    for key in ["normal","city","packets","icons","output"]:
        parser.add_argument(key,type=Path)
    a=parser.parse_args()
    assert not a.output.exists() and a.output.suffix==".rbxlx"
    for key,expected in LOCK.items():
        path = getattr(a,key,None) or (a.icons if "Plates" in key else a.packets)/key
        assert digest(path.read_bytes())==expected,key
    tree=ET.parse(a.normal)
    byname={name(n):n for n in tree.iter("Item")}
    pack=byname["Art02Geometry"]
    with ZipFile(a.city) as z:
        rows,stats=city(pack,z)
    rows += models(byname,a.packets)
    for label in ("DetailPlates","FieldPlates"):
        old=byname[label]
        new=ET.parse(a.icons/(label+".rbxmx")).find("Item")
        assert name(new)==label and old.get("class")==new.get("class")
        assert children(old).keys()==children(new).keys()
        for e in old.findall("Item"):
            old.remove(e)
        old.extend(new.findall("Item"))
    lib=src(byname["MeshLibrary"])
    match="if not group then return nil,nil end"
    assert lib.text.count(match)==1
    lib.text=lib.text.replace(match,match+"""
    if group:FindFirstChild("LocalSurface") and not (game:GetService("RunService"):IsStudio()
        and game.GameId==0 and game.PlaceId==0) then return nil,nil end""")
    env=src(byname["Art02Environment"])
    env.text=(HERE/"Districts.client.luau").read_text()
    seen=set()
    for n,e in enumerate(tree.iter("Item")):
        ref=e.attrib.setdefault("referent","AP02_"+str(n))
        assert ref not in seen,ref
        seen.add(ref)
    a.output.parent.mkdir(parents=True,exist_ok=True)
    tree.write(a.output,encoding="utf-8")
    with a.output.with_suffix(".csv").open("w",newline="") as f:
        wr=csv.writer(f)
        wr.writerow(["firstUse","type","source","sha256","packetOrPoolKey","triangles"])
        wr.writerows(rows)
    print(compact(dict(sha=digest(a.output.read_bytes()),bytes=a.output.stat().st_size,city=stats)))
if __name__=="__main__":
    main()
