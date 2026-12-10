"""Run with blender --background --factory-startup --python blender_build.py."""
import math
import sys
from pathlib import Path
import bpy
from mathutils import Euler, Matrix, Vector

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from kit import KIT, PALETTE

OUT = HERE / "exports"
OUT.mkdir(exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = "METRIC"
UNIT = .28
basis = Matrix(((1,0,0),(0,0,-1),(0,1,0)))
def linear(n):
    v = int(n,16)/255
    return v/12.92 if v < .04045 else ((v+.055)/1.055)**2.4
materials = {}
for key, value in PALETTE.items():
    m = bpy.data.materials.new(key)
    m.diffuse_color = tuple(linear(value[i:i+2]) for i in (0,2,4))+(1,)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = m.diffuse_color
    bsdf.inputs["Roughness"].default_value = .82
    materials[key] = m

def articulated(name, originals):
    """Rigid weights on a shared four-branch skeleton for animation handoff."""
    rig_collection=bpy.data.collections.new(name+" articulated")
    rig_collection.use_fake_user=True
    scene.collection.children.link(rig_collection)
    arm=bpy.data.armatures.new(name+" skeleton")
    rig=bpy.data.objects.new(name+" rig",arm)
    rig_collection.objects.link(rig)
    bpy.context.view_layer.objects.active=rig
    rig.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    dimensions=(3.4,4.55,.7) if name=="WALKER" else (1.6,2.15,1.48)
    h,neck,offset=dimensions
    for bone_name,start,end,parent in (
        ("Body",(0,h,0),(0,neck,0),None),("Head",(0,neck,0),(0,neck+1,0),"Body"),
        ("Left",(-offset,h,0),(-offset,.5,0),"Body"),("Right",(offset,h,0),(offset,.5,0),"Body"),
        ("ArmL",(-offset,h,0),(-offset*2,h-.9,.6),"Body"),
        ("ArmR",(offset,h,0),(offset*2,h-.9,.6),"Body")):
        bone=arm.edit_bones.new(bone_name)
        bone.head=basis @ Vector(start)*UNIT
        bone.tail=basis @ Vector(end)*UNIT
        if parent: bone.parent=arm.edit_bones[parent]
    bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.select_all(action="DESELECT")
    rig.select_set(True)
    for src in originals:
        obj=src.copy()
        obj.data=src.data.copy()
        rig_collection.objects.link(obj)
        obj.parent=rig
        label=src["part"]
        left=src.location.x<0
        if label in ("Leg","Boot","Hub","Tread"): joint="Left" if left else "Right"
        elif label in ("Sleeve","Forearm"): joint="ArmL" if left else "ArmR"
        elif label in ("Head","Brow","Cab","Mast","Beacon","Faceplate","Optic"): joint="Head"
        else: joint="Body"
        obj.vertex_groups.new(name=joint).add(list(range(len(obj.data.vertices))),1,"REPLACE")
        modifier=obj.modifiers.new("Rigid skin","ARMATURE")
        modifier.object=rig
        obj.select_set(True)
    rig_dir=HERE/"rigged"
    rig_dir.mkdir(exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=str(rig_dir/(name+".glb")),use_selection=True,
                              export_format="GLB",export_skins=True,export_extras=True)
    scene.collection.children.unlink(rig_collection)

# Collections keep each model editable at its own origin; the gallery uses collection instances.
gallery = {"HOUSE":(-19,0,-13),"REPAIR_SHOP":(30,0,-28),"WOOD":(-35,0,2),
           "ORE":(-24,0,7),"STONE":(-28,0,5),"SCRAP":(-20,0,8),
           "FURNITURE":(-9,0,6),"WORKBENCH":(7,0,8),"STORAGE":(13,0,7),
           "BARRICADE":(18,0,7),"WALKER":(-4,0,12),"WORKER":(2,0,13),"SALVAGE_PIPE":(6,0,14)}
for name, specs in KIT.items():
    collection = bpy.data.collections.new(name)
    collection.use_fake_user = True
    scene.collection.children.link(collection)
    bpy.ops.object.select_all(action="DESELECT")
    objects = []
    for label, pos, size, color, rot, solid in specs:
        rounded = label in ("Crown","Seam")
        if rounded:
            bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1,radius=.5)
        else:
            bpy.ops.mesh.primitive_cube_add(size=1)
        obj = bpy.context.object
        for owner in list(obj.users_collection): owner.objects.unlink(obj)
        collection.objects.link(obj)
        obj.name = name+"."+label
        obj.data.transform(Matrix.Diagonal(Vector((size[0]*UNIT,size[2]*UNIT,size[1]*UNIT,1))))
        obj.location = basis @ Vector(pos)*UNIT
        rotation = Euler(tuple(math.radians(r) for r in rot)).to_matrix()
        obj.rotation_euler = (basis @ rotation @ basis.transposed()).to_euler()
        obj.data.materials.append(materials[color])
        obj["part"] = label
        obj["collision"] = solid
        obj["form"] = "ellipsoid" if rounded else "box"
        objects.append(obj)
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects: obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(OUT/(name+".glb")),export_format="GLB",
                              use_selection=True,export_extras=True,export_yup=True)
    if name in ("WALKER","WORKER"): articulated(name,objects)
    scene.collection.children.unlink(collection)
    if name in gallery:
        instance = bpy.data.objects.new(name+" gallery",None)
        scene.collection.objects.link(instance)
        instance.instance_type = "COLLECTION"
        instance.instance_collection = collection
        instance.location = basis @ Vector(gallery[name])*UNIT

def orient(obj, at):
    obj.rotation_euler=(Vector(at)-obj.location).to_track_quat("-Z","Y").to_euler()
world = bpy.data.worlds.new("Overcast")
scene.world=world
world.use_nodes=True
world.node_tree.nodes["Background"].inputs["Color"].default_value=(.66,.72,.77,1)
world.node_tree.nodes["Background"].inputs["Strength"].default_value=.5
bpy.ops.mesh.primitive_plane_add(size=160)
ground=bpy.context.object
ground.name="Gallery ground"
ground.location.z=-.05
ground.data.materials.append(materials["slate"])
bpy.ops.object.light_add(type="SUN",location=(-10,-18,20))
sun=bpy.context.object
sun.data.energy=3
sun.data.angle=math.radians(12)
orient(sun,(0,0,0))
bpy.ops.object.camera_add()
cam=bpy.context.object
scene.camera=cam
cam.data.type="ORTHO"
scene.render.engine="CYCLES"
scene.cycles.samples=12
scene.cycles.use_denoising=True
scene.render.resolution_x,scene.render.resolution_y=1400,900
scene.render.resolution_percentage=100
evidence=HERE.parents[2]/"docs/evidence/CONTENT-04"
def frame(at,scale):
    direction=Vector((.4056,-.4056,.81915))
    cam.location=Vector(at)+direction*45
    orient(cam,at)
    cam.data.ortho_scale=scale
    for area in bpy.context.screen.areas:
        if area.type=="VIEW_3D":
            area.spaces.active.region_3d.view_perspective="CAMERA"
            area.spaces.active.shading.color_type="MATERIAL"
frame((3.5,4.2,1),37)
bpy.context.preferences.filepaths.save_version=0
bpy.ops.wm.save_as_mainfile(filepath=str(HERE/"DistrictKit.blend"),compress=True)
for file,at,scale in (("district-render",(3.5,4.2,1),37),("salvage-yard",(.7,-3,.6),9)):
    frame(at,scale)
    scene.render.filepath=str(evidence/(file+".png"))
    bpy.ops.render.render(write_still=True)
