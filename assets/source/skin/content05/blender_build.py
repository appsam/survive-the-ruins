"""Build the original D05 library and per-model glTF exports with Blender 5.2 LTS."""
import math
import sys
from pathlib import Path
import bpy
from mathutils import Vector

HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE))
from design import COLORS,JOINTS,ROOT
from geometry import designs,joints,poly

UNIT=.28
# Load approved material swatches from the approved D04 .blend.
bpy.ops.wm.read_factory_settings(use_empty=True)
with bpy.data.libraries.load(str(ROOT/"assets/source/content04/DistrictKit.blend"),link=False) as (source,dest):
    dest.materials=[k for k in source.materials if k in COLORS]

def linear(v):
    v=int(v,16)/255
    return v/12.92 if v<.04045 else ((v+.055)/1.055)**2.4

for key,value in COLORS.items():
    if bpy.data.materials.get(key):continue
    mat=bpy.data.materials.new(key)
    rgba=tuple(linear(value[i:i+2]) for i in (0,2,4))+(1,)
    mat.diffuse_color=rgba
    mat.use_nodes=True
    bsdf=mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value=rgba
    bsdf.inputs["Roughness"].default_value=.8

def to_blender(p):
    return Vector((p[0]*UNIT,-p[2]*UNIT,p[1]*UNIT))

def attach_rig(obj,weights,rest,asset):
    # Reuse D04 bind hierarchy; weights are rigid for small mobile meshes.
    arm=bpy.data.armatures.new(asset.key+" skeleton")
    rig=bpy.data.objects.new(asset.key+" rig",arm)
    bpy.context.scene.collection.objects.link(rig)
    bpy.context.view_layer.objects.active=rig
    rig.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    for j in JOINTS:
        x,y,z=rest[j]
        bone=arm.edit_bones.new(j)
        bone.head=to_blender((x,y,z))
        bone.tail=to_blender((x,y+.45,z))
        if j!="Body":bone.parent=arm.edit_bones["Body"]
    bpy.ops.object.mode_set(mode="OBJECT")
    obj.parent=rig
    for j,indices in weights.items():
        group=obj.vertex_groups.new(name=j)
        if indices:group.add(indices,1,"REPLACE")
    modifier=obj.modifiers.new("Field rig skin","ARMATURE")
    modifier.object=rig
    return rig

def build(asset):
    verts,faces,mat_indices=[],[],[]
    weights={j:[] for j in JOINTS}
    colors=sorted({p.color for p in asset.pieces})
    for piece in asset.pieces:
        points,polys=poly(piece)
        first=len(verts)
        verts.extend(to_blender(p) for p in points)
        weights[piece.joint].extend(range(first,len(verts)))
        faces.extend(tuple(i+first for i in face) for face in polys)
        mat_indices.extend([colors.index(piece.color)]*len(polys))
    mesh=bpy.data.meshes.new(asset.key)
    mesh.from_pydata(verts,[],faces)
    mesh.update()
    obj=bpy.data.objects.new(asset.key,mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj["contentId"]=asset.key
    for c in colors:obj.data.materials.append(bpy.data.materials[c])
    for face,m in zip(mesh.polygons,mat_indices):
        face.material_index=m
    bpy.ops.object.select_all(action="DESELECT")
    rig=attach_rig(obj,weights,joints(asset),asset) if asset.animated else None
    obj.select_set(True)
    bpy.context.view_layer.objects.active=obj
    out=HERE/"exports"
    out.mkdir(exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=str(out/(asset.key+".glb")),export_format="GLB",
                             use_selection=True,export_extras=True,export_skins=True,export_animations=False)
    # Source sheet is laid out after each origin-relative export.
    return rig or obj

assets=designs()
for i,asset in enumerate(assets):
    obj=build(asset)
    obj.location=Vector(((i%12)*2.5,(i//12)*2.5,0))
bpy.context.preferences.filepaths.save_version=0
bpy.ops.wm.save_as_mainfile(filepath=str(HERE/"FieldLibrary.blend"),compress=True)
