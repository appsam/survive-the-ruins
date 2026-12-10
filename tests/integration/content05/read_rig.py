"""Extract the rigid skinned D04 GLB into a local Studio QA packet without an upload."""
import json
from pathlib import Path
import struct
import sys

def extract(path):
    data=path.read_bytes()
    length=struct.unpack_from("<I",data,12)[0]
    doc=json.loads(data[20:20+length])
    binary=data[28+length:]
    def accessor(index):
        a=doc["accessors"][index]
        v=doc["bufferViews"][a["bufferView"]]
        fmt="<"+{5121:"B",5123:"H",5125:"I",5126:"f"}[a["componentType"]]*{"SCALAR":1,"VEC3":3,"VEC4":4,"MAT4":16}[a["type"]]
        start=v.get("byteOffset",0)+a.get("byteOffset",0)
        return [struct.unpack_from(fmt,binary,start+i*v.get("byteStride",struct.calcsize(fmt))) for i in range(a["count"])]
    skin,=doc["skins"]
    joints=skin["joints"]
    rest=accessor(skin["inverseBindMatrices"])
    bones=[]
    for i,n in enumerate(joints):
        matrix=rest[i]
        parent=next((j+1 for j,k in enumerate(joints) if n in doc["nodes"][k].get("children",[])),0)
        bones.append([doc["nodes"][n]["name"],parent,
            [round(matrix[j]/.28,6) for j in (12,13,14)]+[round(matrix[j],6) for j in (0,4,8,1,5,9,2,6,10)]])
    parts=[]
    for node in doc["nodes"]:
        if "mesh" not in node: continue
        for p in doc["meshes"][node["mesh"]]["primitives"]:
            attrib=p["attributes"];weights=accessor(attrib["WEIGHTS_0"])
            vertices=[]
            for xyz,joint,weight in zip(accessor(attrib["POSITION"]),accessor(attrib["JOINTS_0"]),weights):
                assert max(weight)>.999
                vertices.append([round(a/.28,5) for a in xyz]+[joint[weight.index(max(weight))]+1])
            color=doc["materials"][p["material"]]["pbrMetallicRoughness"]["baseColorFactor"]
            rgb=[round(255*(1.055*x**(1/2.4)-.055 if x>.0031308 else 12.92*x)) for x in color[:3]]
            parts.append([vertices,[x[0]+1 for x in accessor(p["indices"])],rgb])
    return {"bones":bones,"parts":parts}

if __name__=="__main__":
    print(json.dumps(extract(Path(sys.argv[1])),separators=(",",":")))
