"""Render the project-owned Blender exports as one orthographic contact sheet per atlas page.
blender -b -t 4 -P render_tiles.py -- D_REPO C_PRODUCT OUTPUT
"""
import hashlib
import json
import math
from pathlib import Path
import sys
import bpy
from mathutils import Matrix, Vector

repo, product, output = map(Path, sys.argv[sys.argv.index("--")+1:])
output.mkdir(parents=True, exist_ok=True)
legacy = repo/"assets/source/skin/content05/exports"
approved = json.loads((repo/"assets/source/art-prod-02/ui/render-manifest.json").read_text())
assets = sorted(legacy.glob("*.glb"))
cell, columns, rows = 128, 8, 8
direction = Vector((.85,-1.12,.83)).normalized()
rotation = (-direction).to_track_quat("-Z","Y").to_matrix().to_4x4().inverted()
manifest = {"cell": cell, "columns": columns, "rows": rows, "occupancy": .84,
            "cameraDirection": list(direction), "engine": "Cycles CPU", "samples": 12, "items": {}}

def sunlight(scene,name,direction,energy,color):
    light = bpy.data.lights.new(name,"SUN")
    light.energy, light.color, light.angle = energy, color, math.radians(19)
    obj = bpy.data.objects.new(name,light)
    scene.collection.objects.link(obj)
    obj.rotation_euler = Vector(direction).to_track_quat("-Z","Y").to_euler()

def finish_legacy_material(material):
    """Preserve authored swatches while bringing bare D05 material roughness into the same lamp rig."""
    if not material.use_nodes or material.get("FieldPlateFinish"):
        return
    material["FieldPlateFinish"]=True
    nodes,links=material.node_tree.nodes,material.node_tree.links
    bsdf=next((n for n in nodes if n.type=="BSDF_PRINCIPLED"),None)
    if not bsdf:
        return
    swatch=material.name.partition(".")[0]
    metal=swatch in ("iron","oxide","slate","gold")
    wood=swatch=="wood"
    bsdf.inputs["Metallic"].default_value=.56 if metal else .03
    bsdf.inputs["Roughness"].default_value=.42 if metal else .68
    base=tuple(bsdf.inputs["Base Color"].default_value)
    grain=nodes.new("ShaderNodeTexNoise")
    grain.inputs["Scale"].default_value=13 if wood else 24
    grain.inputs["Detail"].default_value=2.5
    grain.inputs["Roughness"].default_value=.7
    ramp=nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color=tuple(v*.52 for v in base[:3])+(1,)
    ramp.color_ramp.elements[0].position=.18
    ramp.color_ramp.elements[1].color=tuple(min(1,v*1.17) for v in base[:3])+(1,)
    ramp.color_ramp.elements[1].position=.76
    links.new(grain.outputs["Fac"],ramp.inputs["Fac"])
    links.new(ramp.outputs[0],bsdf.inputs["Base Color"])
    bevel=nodes.new("ShaderNodeBevel")
    bevel.inputs["Radius"].default_value=.0024
    bevel.samples=3
    links.new(bevel.outputs["Normal"],bsdf.inputs["Normal"])

for page, start in enumerate(range(0,len(assets),columns*rows)):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = manifest["samples"]
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 4
    scene.render.film_transparent=True
    scene.view_settings.view_transform="AgX"
    world = bpy.data.worlds.new("Examination booth")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value=(.64,.70,.76,1)
    world.node_tree.nodes["Background"].inputs["Strength"].default_value=.8
    scene.world=world
    sunlight(scene,"Upper left key",(.42,-.65,-1),3.2,(1,.91,.78))
    sunlight(scene,"Cool rim",(-.85,.1,.3),2.1,(.72,.88,1))
    sunlight(scene,"Front fill",(-.35,.52,-1),.8,(.86,.95,1))
    camera=bpy.data.cameras.new("Orthographic")
    camera.type="ORTHO"
    camera.ortho_scale=columns
    cam=bpy.data.objects.new("Plate camera",camera)
    scene.collection.objects.link(cam)
    count=min(columns*rows,len(assets)-start)
    page_rows=math.ceil(count/columns)
    cam.location=(columns/2,page_rows/2,20)
    scene.camera=cam
    scene.render.resolution_x=columns*cell
    scene.render.resolution_y=page_rows*cell
    scene.render.resolution_percentage=100
    for offset,old in enumerate(assets[start:start+count]):
        content=old.stem
        auth=approved.get(content)
        path=product/auth["mesh"] if auth else old
        checksum=hashlib.sha256(path.read_bytes()).hexdigest()
        if auth and checksum!=auth["meshSha256"]:
            raise ValueError("C model hash differs from D02 release: "+content)
        before=set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=str(path),import_pack_images=True)
        imported=set(bpy.data.objects)-before
        meshes=[x for x in imported if x.type=="MESH"]
        if not auth:
            for obj in meshes:
                for material in obj.data.materials:
                    if material: finish_legacy_material(material)
        vertices=[rotation @ obj.matrix_world @ vert.co for obj in meshes for vert in obj.data.vertices]
        minp=Vector([min(v[k] for v in vertices) for k in range(3)])
        maxp=Vector([max(v[k] for v in vertices) for k in range(3)])
        size=maxp-minp
        scale=.84/max(size.x,size.y)
        center=Vector((offset%columns+.5,page_rows-offset//columns-.5,0))
        placement=Matrix.Translation(center) @ Matrix.Scale(scale,4) @ Matrix.Translation(-(minp+maxp)/2) @ rotation
        for obj in meshes:
            transform=obj.matrix_world.copy()
            obj.parent=None
            obj.modifiers.clear()
            obj.matrix_world=placement @ transform
        for obj in imported-set(meshes):
            bpy.data.objects.remove(obj,do_unlink=True)
        manifest["items"][content]={"page":page+1,"col":offset%columns,"row":offset//columns,
            "source":"C02" if auth else "D05","sha256":checksum,
            "sourceFile":auth["mesh"] if auth else str(old.relative_to(repo))}
    scene.render.image_settings.color_mode="RGBA"
    scene.render.filepath=str(output/f"Page{page+1}.png")
    bpy.ops.render.render(write_still=True)
(output/"render-sources.json").write_text(json.dumps(manifest,indent=2,sort_keys=True)+"\n")
