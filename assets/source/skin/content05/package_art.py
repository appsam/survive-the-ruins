"""Package Blender exports into local Studio visuals. No uploads or external assets."""
from base64 import b64encode
from hashlib import sha256
from itertools import count
import json
import math
from pathlib import Path
import struct
from xml.etree import ElementTree as E
import zlib

from design import ROOT,HERE,COLORS,JOINTS
from geometry import designs,rotate

OUT=ROOT/"src/client/art"
IDENT=count()
CELL,COLS=48,16

def rgb(hexcolor):
    return tuple(bytes.fromhex(hexcolor))
def digest(p):
    return sha256(p.read_bytes()).hexdigest()
def prop(parent,kind,key,value):
    node=E.SubElement(parent,kind,name=key)
    node.text=str(value)
    return node
def item(parent,kind,key):
    node=E.SubElement(parent,"Item",{"class":kind,"referent":f"RBX{next(IDENT)}"})
    props=E.SubElement(node,"Properties")
    prop(props,"string","Name",key)
    return node,props
def vec(parent,tag,k,vals,fields):
    g=E.SubElement(parent,tag,name=k)
    for f,v in zip(fields,vals,strict=True):E.SubElement(g,f).text=f"{v:.7g}"
def write_asset(path,data):
    if path.exists() and path.read_bytes()==data:
        return
    temporary=path.with_suffix(path.suffix+".new")
    temporary.write_bytes(data)
    temporary.replace(path)
def write_xml(node,path):
    path.parent.mkdir(parents=True,exist_ok=True)
    write_asset(path,E.tostring(node,encoding="utf-8"))
def frame(props,p):
    basis=[rotate(e,p.rot) for e in ((1,0,0),(0,1,0),(0,0,1))]
    fields=["X","Y","Z"]+[f"R{i}{j}" for i in range(3) for j in range(3)]
    vec(props,"CoordinateFrame","CFrame",list(p.pos)+[basis[j][i] for i in range(3) for j in range(3)],fields)

def local_template(asset,catalog):
    model,_=item(catalog,"Model",asset.key)
    groups={}
    for p in asset.pieces:
        if p.joint not in groups:groups[p.joint]=item(model,"Model",p.joint)[0]
        _,props=item(groups[p.joint],"Part",p.label)
        frame(props,p)
        vec(props,"Vector3","size",p.size,"XYZ")
        for flag in ("Anchored","CanCollide","CanTouch","CanQuery","CastShadow"):
            prop(props,"bool",flag,"true" if flag=="Anchored" else "false")
        prop(props,"Color3uint8","Color3uint8",(255<<24)+int(COLORS[p.color],16))
        prop(props,"token","shape",0 if p.form in ("orb","round") else 1)
        prop(props,"token","TopSurface",0);prop(props,"token","BottomSurface",0)

def glb(path):
    b=path.read_bytes()
    n=struct.unpack_from("<I",b,12)[0]
    d=json.loads(b[20:20+n]);binary=b[28+n:]
    def read(index):
        a=d["accessors"][index];v=d["bufferViews"][a["bufferView"]]
        char={5120:"b",5121:"B",5122:"h",5123:"H",5125:"I",5126:"f"}[a["componentType"]]
        fmt="<"+char*{"SCALAR":1,"VEC2":2,"VEC3":3,"VEC4":4,"MAT4":16}[a["type"]]
        start=v.get("byteOffset",0)+a.get("byteOffset",0)
        return [struct.unpack_from(fmt,binary,start+i*v.get("byteStride",struct.calcsize(fmt))) for i in range(a["count"])]
    mesh,=d["meshes"]
    skin=d.get("skins",[None])[0]
    bone_map=[JOINTS.index(d["nodes"][i]["name"]) for i in skin["joints"]] if skin else []
    rest={}
    if skin:
        matrices=read(skin["inverseBindMatrices"])
        for ordinal,matrix in zip(bone_map,matrices,strict=True):
            # The district skeleton uses translation-only rest poses in glTF Y-up space.
            basis=[matrix[k] for k in (0,1,2,4,5,6,8,9,10)]
            assert all(abs(a-b)<1e-5 for a,b in zip(basis,(1,0,0,0,1,0,0,0,1)))
            rest[JOINTS[ordinal]]=[round(-matrix[k]/.28,6) for k in (12,13,14)]
    coords=[];faces=[];lookup={}
    for primitive in mesh["primitives"]:
        attrs=primitive["attributes"]
        pos=read(attrs["POSITION"]);color=d["materials"][primitive["material"]]["name"]
        indices=read(primitive["indices"])
        if skin:
            js=read(attrs["JOINTS_0"]);ws=read(attrs["WEIGHTS_0"])
            assert all(max(weight)>.999 for weight in ws)
        unique=[]
        for i,point in enumerate(pos):
            v=tuple(round(p/.28*1024) for p in point)+(bone_map[js[i][ws[i].index(max(ws[i]))]] if skin else 0,)
            if v not in lookup:
                lookup[v]=len(coords)
                coords.append(v)
            unique.append(lookup[v])
        for i in range(0,len(indices),3):
            faces.append((*[unique[indices[i+j][0]] for j in range(3)],color))
    return coords,faces,rest

def packet(coords,faces,rest):
    palette=sorted(set(f[3] for f in faces))
    b=bytearray(struct.pack("<HHB",len(coords),len(faces),len(palette)))
    for color in palette:b.extend(bytes(rgb(COLORS[color])))
    for v in coords:b.extend(struct.pack("<hhhB",*v))
    for a,c,d,material in faces:b.extend(struct.pack("<HHHB",a,c,d,palette.index(material)))
    return json.dumps({"geometry":b64encode(b).decode(),"joints":[rest[j] for j in JOINTS] if rest else []},separators=(",",":"))

def normalize(a):
    n=math.sqrt(sum(v*v for v in a));return tuple(v/n for v in a)
def dot(a,b):
    return sum(x*y for x,y in zip(a,b))
def cross(a,b):
    return (a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0])
def raster(coords,faces):
    view=normalize((.53,.67,.84));right=normalize((view[2],0,-view[0]));up=cross(view,right)
    xyz=[v[:3] for v in coords]
    projected=[(dot(v,right),dot(v,up),dot(v,view)) for v in xyz]
    xs,ys,_=zip(*projected)
    scale=(CELL-5)/max(max(xs)-min(xs),max(ys)-min(ys))
    mx,my=(min(xs)+max(xs))/2,(min(ys)+max(ys))/2
    pts=[((x-mx)*scale+CELL/2,CELL/2-(y-my)*scale,z) for x,y,z in projected]
    pixels=[(0,0,0,0)]*(CELL*CELL);depth=[-math.inf]*(CELL*CELL)
    lamp=normalize((-.32,.84,.62))
    for a,b,c,col in faces:
        normal=cross(tuple(i-j for i,j in zip(xyz[b],xyz[a])),tuple(i-j for i,j in zip(xyz[c],xyz[a])))
        if dot(normal,view)<=0:continue
        amount=.72+.3*max(0,dot(normalize(normal),lamp))
        color=tuple(min(255,round(j*amount)) for j in rgb(COLORS[col]))+(255,)
        (ax,ay,az),(bx,by,bz),(cx,cy,cz)=(pts[k] for k in (a,b,c))
        denom=(by-cy)*(ax-cx)+(cx-bx)*(ay-cy)
        if abs(denom)<.00001:continue
        for y in range(max(0,int(min(ay,by,cy))),min(CELL,math.ceil(max(ay,by,cy)))):
            for x in range(max(0,int(min(ax,bx,cx))),min(CELL,math.ceil(max(ax,bx,cx)))):
                dx,dy=x+.5-cx,y+.5-cy
                u=((by-cy)*dx+(cx-bx)*dy)/denom;v=((cy-ay)*dx+(ax-cx)*dy)/denom
                w=1-u-v
                if min(u,v,w)<-.000001:continue
                z=u*az+v*bz+w*cz
                k=y*CELL+x
                if z>depth[k]:depth[k]=z;pixels[k]=color
    return pixels

def atlas(tiles,root):
    width=COLS*CELL;height=math.ceil(len(tiles)/COLS)*CELL
    pixels=[(0,0,0,0)]*(width*height)
    icons,props=item(root,"Folder","Icons")
    for index,(asset,tile) in enumerate(tiles):
        x=index%COLS*CELL;y=index//COLS*CELL
        for k in range(CELL):pixels[(y+k)*width+x:(y+k)*width+x+CELL]=tile[k*CELL:(k+1)*CELL]
        _,props=item(icons,"ImageLabel",asset.key)
        prop(props,"float","BackgroundTransparency",1)
        vec(props,"Vector2","ImageRectSize",(CELL,CELL),"XY")
        vec(props,"Vector2","ImageRectOffset",(x,y),"XY")
    def chunk(k,b):
        return struct.pack(">I",len(b))+k+b+struct.pack(">I",zlib.crc32(k+b))
    data=b"".join(b"\0"+b"".join(bytes(c) for c in pixels[y*width:(y+1)*width]) for y in range(height))
    png=b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">IIBBBBB",width,height,8,6,0,0,0))+chunk(b"IDAT",zlib.compress(data,9))+chunk(b"IEND",b"")
    write_asset(HERE/"icons.png",png)
    output=bytearray(struct.pack("<HH",width,height))
    # RLE uses exact RGBA bytes so the local image matches the archived PNG.
    runs=[]
    for c in pixels:
        if runs and c==runs[-1][0] and runs[-1][1]<65535:runs[-1][1]+=1
        else:runs.append([c,1])
    for color,count in runs:output.extend(struct.pack("<H4B",count,*color))
    _,props=item(icons,"StringValue","Pixels")
    prop(props,"string","Value",b64encode(output).decode())

def run():
    catalog_root=E.Element("roblox",version="4");catalog,_=item(catalog_root,"Folder","Catalog")
    packet_root=E.Element("roblox",version="4");packets,_=item(packet_root,"Folder","MeshPackets")
    icon_root=E.Element("roblox",version="4");tiles=[]
    rows=[]
    for index,asset in enumerate(designs()):
        path=HERE/"exports"/(asset.key+".glb")
        coords,faces,rest=glb(path)
        local_template(asset,catalog)
        _,values=item(packets,"StringValue",asset.key)
        prop(values,"string","Value",packet(coords,faces,rest))
        tiles.append((asset,raster(coords,faces)))
        rows.append(dict(id=asset.key,family=asset.family,export=str(path.relative_to(ROOT)),
                         sha256=digest(path),vertices=len(coords),triangles=len(faces),bones=6 if asset.animated else 0,
                         bounds=[[round(op(v[i] for v in coords)/1024,3) for i in range(3)] for op in (min,max)],
                         materials=sorted(set(p.color for p in asset.pieces)),tile=[index%COLS*CELL,index//COLS*CELL,CELL,CELL]))
    atlas(tiles,icon_root)
    for key,root in (("Catalog",catalog_root),("MeshPackets",packet_root),("Icons",icon_root)):
        write_xml(root,OUT/(key+".rbxmx"))
    files=[HERE/"FieldLibrary.blend",HERE/"WorkerMotions.blend",HERE/"WorkerMotions.glb",HERE/"blender_motion.py",
           OUT/"Motions.json",HERE/"icons.png",HERE/"design.py",HERE/"geometry.py",HERE/"equipment.py",
           HERE/"blender_build.py",Path(__file__).resolve(),ROOT/"assets/source/content04/DistrictKit.blend",
           ROOT/"assets/source/content04/kit.py",*(OUT/(n+".rbxmx") for n in ("Catalog","MeshPackets","Icons"))]
    manifest=dict(author="appsam / Session D",rights="Original artwork authored for Survive the Ruins. Reuses project-owned D04 kit and material swatches. No external assets.",
                  robloxAssetId=None,pivot="ground origin, Y up, +Z front; 0.28 metre per stud",
                  pipeline="Blender 5.2.5 GLB → indexed skinned geometry at 1/1024 stud precision → local EditableMesh/MeshPart with a native Part fallback. Icons are rasterized from the same GLB.",
                  collision="All visual models locally anchored; visual collision, touch and query disabled. Authority markers remain separate.",
                  rig="D04 six-joint hierarchy. Rigid weights. WorkerMotions.glb contains five editable source actions. Gameplay and Blender read the same authored motion tracks.",
                  animationClips=["MOVE","ATTACK","WORK","HIT","DESTROY"],
                  models=rows,files={str(p.relative_to(ROOT)):digest(p) for p in files})
    write_asset(ROOT/"assets/manifest/content05-art.json",(json.dumps(manifest,ensure_ascii=False,indent=2)+"\n").encode())
    print("Packed",len(rows),"models,",sum(r["triangles"] for r in rows),"triangles;",len(tiles),"icon tiles")
if __name__=="__main__":run()
