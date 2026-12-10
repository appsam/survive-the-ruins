"""Translate the kit's GLB primitive instances into portable Studio Parts and write placement inputs."""
import hashlib
import itertools
import json
import math
import struct
from pathlib import Path
from xml.etree import ElementTree as XML

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
OUT = ROOT / "src/server_assets/content04"
IDS = itertools.count()
def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()
def prop(parent, kind, name, value):
    node = XML.SubElement(parent, kind, name=name)
    node.text = str(value)
    return node
def item(parent, kind, name):
    node = XML.SubElement(parent,"Item",{"class":kind,"referent":f"RBX{next(IDS)}"})
    properties = XML.SubElement(node,"Properties")
    prop(properties,"string","Name",name)
    return node,properties
def vec(parent, names, values):
    for key,val in zip(names,values,strict=True):
        XML.SubElement(parent,key).text = f"{val:.7g}"
def matrix(quat):
    x,y,z,w=quat
    return (1-2*(y*y+z*z),2*(x*y-z*w),2*(x*z+y*w),2*(x*y+z*w),1-2*(x*x+z*z),
            2*(y*z-x*w),2*(x*z-y*w),2*(y*z+x*w),1-2*(x*x+y*y))
def srgb(v):
    return round(255*(12.92*v if v<.0031308 else 1.055*v**(1/2.4)-.055))
def convert(path, kit):
    buf = path.read_bytes()
    magic,version,total,length,tag = struct.unpack_from("<4sIIII",buf)
    assert magic==b"glTF" and version==2 and total==len(buf) and tag==0x4E4F534A
    doc=json.loads(buf[20:20+length])
    model,_=item(kit,"Model",path.stem)
    lo=[math.inf]*3
    hi=[-math.inf]*3
    triangles=colliders=0
    colors=set()
    for node in doc["nodes"]:
        meta=node["extras"]
        assert "children" not in node and "scale" not in node and "matrix" not in node
        pos=[v/.28 for v in node.get("translation",[0]*3)]
        rot=matrix(node.get("rotation",[0,0,0,1]))
        prim,=doc["meshes"][node["mesh"]]["primitives"]
        box=doc["accessors"][prim["attributes"]["POSITION"]]
        size=[(b-a)/.28 for a,b in zip(box["min"],box["max"])]
        for i in range(3):
            radius=sum(abs(rot[i*3+j])*size[j]/2 for j in range(3))
            lo[i]=min(lo[i],pos[i]-radius)
            hi[i]=max(hi[i],pos[i]+radius)
        triangles+=doc["accessors"][prim["indices"]]["count"]//3
        mat=doc["materials"][prim["material"]]
        colors.add(mat["name"])
        rgb=[srgb(v) for v in mat["pbrMetallicRoughness"]["baseColorFactor"][:3]]
        part,props=item(model,"Part",meta["part"])
        prop(props,"Color3uint8","Color3uint8",(255<<24)+(rgb[0]<<16)+(rgb[1]<<8)+rgb[2])
        frame=XML.SubElement(props,"CoordinateFrame",name="CFrame")
        vec(frame,["X","Y","Z"]+[f"R{i}{j}" for i in range(3) for j in range(3)],pos+list(rot))
        vec(XML.SubElement(props,"Vector3",name="size"),"XYZ",size)
        prop(props,"token","shape",0 if meta["form"]=="ellipsoid" else 1)
        prop(props,"token","TopSurface",0)
        prop(props,"token","BottomSurface",0)
        steel=mat["name"] in ("iron","soot","slate","signal")
        prop(props,"token","Material",1088 if steel else 848 if mat["name"]=="plaster" else 256)
        for key,val in (("Anchored",True),("CanCollide",meta["collision"]),("CanTouch",False),
                        ("CanQuery",meta["collision"] or "Roof" in meta["part"])):
            prop(props,"bool",key,str(val).lower())
        colliders+=meta["collision"]
        if path.stem=="LAMP" and meta["part"]=="Lens":
            socket,_=item(part,"Attachment","LightSocket")
            _,light=item(socket,"PointLight","PoweredLight")
            prop(light,"bool","Enabled","false")
            prop(light,"float","Range",24)
            prop(light,"float","Brightness",2)
            vec(XML.SubElement(light,"Color3",name="Color"),"RGB",[244/255,211/255,158/255])
    return dict(id=path.stem,export=str(path.relative_to(ROOT)),sha256=digest(path),triangles=triangles,
                materials=sorted(colors),parts=len(doc["nodes"]),colliders=colliders,
                boundsStuds=[[round(v,3) for v in bound] for bound in (lo,hi)])
def main():
    root=XML.Element("roblox",version="4")
    kit,_=item(root,"Folder","Kit")
    entries=[convert(path,kit) for path in sorted((HERE/"exports").glob("*.glb"))]
    assert len(entries)==18
    output=OUT/"Kit.rbxmx"
    XML.ElementTree(root).write(output,encoding="utf-8")
    sources=[HERE/"kit.py", HERE/"blender_build.py", HERE/"DistrictKit.blend", Path(__file__).resolve(), output]
    ledger=dict(author="appsam / Session D",origin="original procedural modelling for Survive the Ruins",
        rights="Project-authored; no third-party geometry, images, weights or audio.",robloxAssetId=None,
        source=str(sources[2].relative_to(ROOT)),pipeline="Blender 5.2.5 GLB to local Roblox primitive kit, 0.28 m/stud",
        pivot="Authoring origin at floor, +Z front. Map places parts relative to this origin.",
        rig="Walker and worker each have a six-joint rigid-weight GLB; Studio static display uses Parts.",
        rigged={p.stem:{"path":str(p.relative_to(ROOT)),"sha256":digest(p)} for p in sorted((HERE/"rigged").glob("*.glb"))},
        importStatus="Local Rojo kit; ellipsoid proxy replaces faceted crown/mineral only.",
        adoption="Review candidate",hashes={str(p.relative_to(ROOT)):digest(p) for p in sources},models=entries)
    data=ROOT/"docs/spec/data"
    layout=json.loads((data/"map-buildings.json").read_text())
    layout["nodes"]=json.loads((data/"map-nodes.json").read_text())["nodes"]
    layout["sites"]=json.loads((data/"map-loot-site-refs.json").read_text())["sites"]
    (HERE/"Layout.json").write_text(json.dumps(layout,indent=1)+"\n")
    for source in (HERE/"Layout.json", HERE/"District.luau"):
        ledger["hashes"][str(source.relative_to(ROOT))]=digest(source)
    district=OUT/"RuinsDistrict.rbxm"
    if district.exists():
        ledger["hashes"][str(district.relative_to(ROOT))]=digest(district)
    ledger["map"]={"id":"RuinsDistrict","template":str(district.relative_to(ROOT)),
        "source":"assets/source/content04/District.luau","placement":"assets/source/content04/Layout.json",
        "evidence":"docs/evidence/CONTENT-04/studio.json","robloxAssetId":None}
    (ROOT/"assets/manifest/content04.json").write_text(json.dumps(ledger,indent=2)+"\n")
if __name__=="__main__":
    main()
