"""Convert the five finished ART-PROD-01C GLBs to the existing local D05 face-colour packet format.

Pass the art-C release directory and the D checkout. Requires Python 3.10+ and ffmpeg for local PNG decoding.
The package contains both geometry LODs. BaseColor is sampled at seven texture coordinates per triangle.
"""
import argparse
import base64
from collections import Counter
import hashlib
import json
import math
from pathlib import Path
import struct
import subprocess
import sys
from xml.etree import ElementTree as ET

MODELS = ("FAC-01", "FAC-17", "FAC-20", "FAC-21", "BOT-01")
LODS = ("LOD1", "LOD0")
LINEAR = [x / 3294.6 if x <= 10 else ((x/255 + .055)/1.055)**2.4 for x in range(256)]
# One interior sample and two symmetric three-point rings (no sampling across UV seams).
WEIGHTS = [(1/3,1/3,1/3),(.70,.15,.15),(.15,.70,.15),(.15,.15,.70),(.10,.45,.45),(.45,.10,.45),(.45,.45,.10)]


def digest(data):
    return hashlib.sha256(data).hexdigest()


def encode_srgb(x):
    return min(255,max(0,round(255*(12.92*x if x <= .0031308 else 1.055*x**(1/2.4)-.055))))


def open_glb(raw):
    magic,version,size = struct.unpack_from("<4sII",raw)
    assert magic==b"glTF" and version==2 and size==len(raw)
    n,tag = struct.unpack_from("<I4s",raw,12)
    assert tag == b"JSON"
    doc=json.loads(raw[20:20+n])
    length,tag=struct.unpack_from("<I4s",raw,20+n)
    binary=raw[28+n:]
    assert tag==b"BIN\0" and len(binary)==length
    return doc,binary


def read_accessor(doc,binary,index):
    accessor=doc["accessors"][index]
    view=doc["bufferViews"][accessor["bufferView"]]
    layout=struct.Struct("<"+{5121:"B",5123:"H",5125:"I",5126:"f"}[accessor["componentType"]]*{"SCALAR":1,"VEC2":2}[accessor["type"]])
    offset=view.get("byteOffset",0)+accessor.get("byteOffset",0)
    return [layout.unpack_from(binary,offset+i*view.get("byteStride",layout.size)) for i in range(accessor["count"])]


def load_png(image):
    width,height=struct.unpack_from(">II",image,16)
    assert image[:8]==b"\x89PNG\r\n\x1a\n" and 0<width<=2048 and 0<height<=2048
    decoded=subprocess.run(["ffmpeg","-v","error","-i","pipe:0","-frames:v","1","-f","rawvideo","-pix_fmt","rgb24","pipe:1"],input=image,capture_output=True,check=True).stdout
    assert len(decoded)==width*height*3
    return width,height,decoded


def face_colors(doc,binary,atlas_cache):
    embedded_hashes=set()
    mesh,=doc["meshes"]
    node,=(n for n in doc["nodes"] if "mesh" in n)
    assert node['mesh']==0 and not any(n in node for n in ("matrix","translation","rotation","scale")), "unexpected mesh transform"
    primitive_faces=[]
    for primitive in mesh["primitives"]:
        assert primitive.get("mode",4)==4
        pbr=doc["materials"][primitive["material"]]["pbrMetallicRoughness"]
        ref=pbr["baseColorTexture"]
        assert ref.get("texCoord",0)==0 and not ref.get("extensions")
        tex=doc["textures"][ref["index"]]
        sampler=doc["samplers"][tex["sampler"]]
        assert all(sampler.get(k,10497)==10497 for k in ("wrapS","wrapT"))
        image=doc["images"][tex["source"]]
        view=doc["bufferViews"][image["bufferView"]]
        offset=view.get("byteOffset",0)
        assert image["mimeType"]=="image/png"
        source=binary[offset:offset+view["byteLength"]]
        key=digest(source)
        if key not in atlas_cache:atlas_cache[key]=load_png(source)
        width,height,pixels=atlas_cache[key]
        embedded_hashes.add(key)
        factor=pbr.get("baseColorFactor",[1,1,1,1])
        assert factor[3]==1
        uv=read_accessor(doc,binary,primitive["attributes"]["TEXCOORD_0"])
        indices=read_accessor(doc,binary,primitive["indices"])
        assert len(indices)%3==0
        for i in range(0,len(indices),3):
            a,b,c=[uv[j[0]] for j in indices[i:i+3]]
            colors=[0.,0.,0.]
            for k,l,m in WEIGHTS:
                u=(k*a[0]+l*b[0]+m*c[0])%1
                v=(k*a[1]+l*b[1]+m*c[1])%1
                start=(int(v*height)*width+int(u*width))*3
                for channel in range(3):
                    colors[channel]+=LINEAR[pixels[start+channel]]
            primitive_faces.append(tuple(encode_srgb(colors[j]*factor[j]/len(WEIGHTS)) for j in range(3)))
    return primitive_faces,sorted(embedded_hashes)


def palette_for(colors):
    """Deterministic weighted median cut within the packet's unsigned-byte palette."""
    weights=Counter(colors)
    boxes=[list(sorted(weights))]
    while len(boxes)<255:
        choices=[]
        for i,box in enumerate(boxes):
            if len(box)<2: continue
            spans=[max(c[ch] for c in box)-min(c[ch] for c in box) for ch in range(3)]
            axis=max(range(3),key=spans.__getitem__)
            choices.append((spans[axis]*math.sqrt(sum(weights[c] for c in box)),i,axis))
        if not choices:break
        _,i,axis=max(choices)
        box=sorted(boxes.pop(i),key=lambda c:(c[axis],c))
        half=sum(weights[c] for c in box)/2
        covered=0
        for split,color in enumerate(box[:-1],1):
            covered+=weights[color]
            if covered>=half:break
        boxes.extend([box[:split],box[split:]])
    palette=[];indices={}
    for i,box in enumerate(boxes):
        mass=sum(weights[c] for c in box)
        palette.append(tuple(round(sum(weights[c]*c[j] for c in box)/mass) for j in range(3)))
        for c in box:indices[c]=i
    return palette,indices


def unpack_bounds(raw):
    verts,faces,nc=struct.unpack_from("<HHB",raw)
    coords=[struct.unpack_from("<hhhB",raw,5+nc*3+i*7) for i in range(verts)]
    assert len(raw)==5+nc*3+(verts+faces)*7
    return [[op(v[k] for v in coords)/1024 for k in range(3)] for op in (min,max)]


def nonzero(verts,triangle):
    a,b,c=(verts[i] for i in triangle)
    u=[b[i]-a[i] for i in range(3)]
    v=[c[i]-a[i] for i in range(3)]
    return any(u[(k+1)%3]*v[(k+2)%3]!=u[(k+2)%3]*v[(k+1)%3] for k in range(3))


def build(c_root,repo,out):
    sys.path.insert(0,str(repo/"assets/source/skin/content05"))
    import package_art as d05
    originals={}
    for node in ET.parse(repo/"src/client/art/MeshPackets.rbxmx").iter("Item"):
        if node.get("class")=="StringValue":
            originals[node.findtext("Properties/string[@name='Name']")]=json.loads(node.findtext("Properties/string[@name='Value']"))
    root=ET.Element("roblox",version="4")
    folder,_=d05.item(root,"Folder","ProductMeshes")
    atlas_bytes=(c_root/"textures/Game_BaseColor.png").read_bytes()
    atlas_cache={}
    ledger={"source":"ART-PROD-01C (project-owned authored assets)","format":"D05 mesh packet, 1 stud = 0.28m, six rigid joints when present","baseColorSha256":digest(atlas_bytes),"sampling":"7 UV samples in linear light per face; weighted median cut up to 255 RGB entries; D05 geometric face normals. Normal/ORM/emissive maps and animation clips remain in author GLB.","models":{}}
    for id in MODELS:
        group,_=d05.item(folder,"Folder",id)
        qa_raw=(c_root/"qa"/(id+".json")).read_bytes()
        qa=json.loads(qa_raw)
        old=originals[id]
        bounds=unpack_bounds(base64.b64decode(old["geometry"]))
        item=ledger["models"][id]={"qaSha256":digest(qa_raw),"authorBlendSha256":digest((c_root/"source"/(id+".blend")).read_bytes()),"legacyBounds":bounds}
        for lod in LODS:
            path=c_root/"game"/lod/(id+".glb")
            raw=path.read_bytes();doc,binary=open_glb(raw)
            verts,faces,rest=d05.glb(path)
            assert raw==path.read_bytes(), f"{id} changed during packaging"
            colors,texture_hashes=face_colors(doc,binary,atlas_cache)
            assert len(colors)==len(faces)==qa[lod]["triangles"]
            assert len(verts)<=60000 and len(faces)<=20000
            joints=[rest[n] for n in d05.JOINTS] if rest else []
            assert joints==old["joints"] and (len(joints)==6)==(id=="BOT-01")
            if joints:assert {v[3] for v in verts}==set(range(6))
            source_bounds=[[op(v[k] for v in verts) for k in range(3)] for op in (min,max)]
            desired=[[round(q*1024) for q in side] for side in bounds]
            discrepancy=max(abs(a-b) for side,target in zip(source_bounds,desired) for a,b in zip(side,target))
            assert discrepancy<=16, f"{id} {lod}: source geometry exceeds 1/64 stud alignment tolerance"
            if discrepancy:
                # LOD simplification can shift extreme vertices slightly; keep the floor and full extents at the approved D pivot.
                def snap(v):
                    return tuple(round(desired[0][k]+(v[k]-source_bounds[0][k])*(desired[1][k]-desired[0][k])/(source_bounds[1][k]-source_bounds[0][k])) for k in range(3))+(v[3],)
                verts=[snap(v) for v in verts]
            triangles=[(face[:3],color) for face,color in zip(faces,colors,strict=True) if nonzero(verts,face[:3])]
            palette,col_index=palette_for([c for _,c in triangles])
            data=bytearray(struct.pack("<HHB",len(verts),len(triangles),len(palette)))
            for rgb in palette:data.extend(rgb)
            for v in verts:data.extend(struct.pack("<hhhB",*v))
            for face,color in triangles:data.extend(struct.pack("<HHHB",*face,col_index[color]))
            actual=unpack_bounds(data)
            delta=max(abs(x-y) for a,b in zip(bounds,actual) for x,y in zip(a,b))
            assert delta<=1/1024, f"{id} {lod} bounds drift {delta}"
            _,props=d05.item(group,"StringValue",lod)
            d05.prop(props,"string","Value",json.dumps({"geometry":base64.b64encode(data).decode(),"joints":joints,"sourceSha256":digest(raw)},separators=(",",":")))
            item[lod]={"glbSha256":digest(raw),"embeddedBaseColorSha256":texture_hashes,"meshPacketSha256":digest(data),"vertices":len(verts),"sourceTriangles":len(faces),"triangles":len(triangles),"degenerateRemoved":len(faces)-len(triangles),"palette":len(palette),"sourceBoundsDeltaStuds":discrepancy/1024,"boundsDeltaStuds":delta,"joints":joints}
    target=out/"ProductMeshes.rbxmx"
    out.mkdir(parents=True,exist_ok=True)
    d05.write_xml(root,target)
    ledger["productSha256"]=digest(target.read_bytes())
    (out/"product-meshes.json").write_text(json.dumps(ledger,ensure_ascii=False,indent=2)+"\n")
    print("PACKED",target.stat().st_size,ledger["productSha256"])


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    for option in ("art-c","repo","out"):p.add_argument("--"+option,type=Path,required=True)
    a=p.parse_args()
    build(a.art_c,a.repo,a.out)
