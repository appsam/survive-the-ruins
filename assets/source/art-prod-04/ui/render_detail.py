"""Render one native 512px transparent product plate per item. Run inside Blender."""
import argparse
from functools import lru_cache
import hashlib
import json
import math
from pathlib import Path
import sys

import bpy
from mathutils import Vector
import numpy as np

SIZE = 512
OCCUPANCY = .84
DIRECTION = Vector((.85, -1.12, .83)).normalized()
CAMERA_AXES = (-DIRECTION).to_track_quat("-Z", "Y").to_matrix().to_4x4().inverted()
C_COMMIT = "0351b17b4f1754ffc17bfdd47f93ba09d76f9a7b"


@lru_cache(maxsize=None)
def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def sunlight(scene, name, direction, energy, color):
    light = bpy.data.lights.new(name, "SUN")
    light.energy, light.color, light.angle = energy, color, math.radians(19)
    obj = bpy.data.objects.new(name, light)
    scene.collection.objects.link(obj)
    obj.rotation_euler = Vector(direction).to_track_quat("-Z", "Y").to_euler()


def material_finish(material):
    """ART-PROD-03D exhibit lighting and procedural finish on D05 swatches."""
    if not material.use_nodes or material.get("FieldPlateFinish"):
        return
    material["FieldPlateFinish"] = True
    nodes, links = material.node_tree.nodes, material.node_tree.links
    shader = next((node for node in nodes if node.type == "BSDF_PRINCIPLED"), None)
    if not shader:
        return
    swatch = material.name.partition(".")[0]
    metal = swatch in ("iron", "oxide", "slate", "gold")
    shader.inputs["Metallic"].default_value = .56 if metal else .03
    shader.inputs["Roughness"].default_value = .42 if metal else .68
    base = tuple(shader.inputs["Base Color"].default_value)
    grain = nodes.new("ShaderNodeTexNoise")
    grain.inputs["Scale"].default_value = 13 if swatch == "wood" else 24
    grain.inputs["Detail"].default_value = 2.5
    grain.inputs["Roughness"].default_value = .7
    ramp = nodes.new("ShaderNodeValToRGB")
    for stop, factor, level in zip(ramp.color_ramp.elements, (.52, 1.17), (.18, .76)):
        stop.color = tuple(min(1, c * factor) for c in base[:3]) + (1,)
        stop.position = level
    links.new(grain.outputs["Fac"], ramp.inputs["Fac"])
    links.new(ramp.outputs[0], shader.inputs["Base Color"])
    bevel = nodes.new("ShaderNodeBevel")
    bevel.inputs["Radius"].default_value, bevel.samples = .0024, 3
    links.new(bevel.outputs["Normal"], shader.inputs["Normal"])


def booth():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples, scene.cycles.max_bounces = 12, 4
    scene.cycles.use_denoising = True
    scene.render.film_transparent = True
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.image_settings.color_depth = "8"
    scene.render.resolution_x = scene.render.resolution_y = SIZE
    scene.render.resolution_percentage = 100
    scene.view_settings.view_transform = "AgX"
    world = bpy.data.worlds.new("Examination booth")
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value, bg.inputs["Strength"].default_value = (.64,.70,.76,1), .8
    scene.world = world
    sunlight(scene, "Upper left key", (.42,-.65,-1), 3.2, (1,.91,.78))
    sunlight(scene, "Cool rim", (-.85,.1,.3), 2.1, (.72,.88,1))
    sunlight(scene, "Front fill", (-.35,.52,-1), .8, (.86,.95,1))
    camera = bpy.data.cameras.new("Orthographic product lens")
    camera.type = "ORTHO"
    scene.camera = bpy.data.objects.new("Display camera", camera)
    scene.collection.objects.link(scene.camera)
    return scene


def silhouette(path):
    im = bpy.data.images.load(str(path), check_existing=False)
    rgba = np.empty(SIZE*SIZE*4, dtype=np.float32)
    im.pixels.foreach_get(rgba)
    bpy.data.images.remove(im)
    ys, xs = np.nonzero(rgba.reshape(SIZE,SIZE,4)[:,:,3] >= 16/255)
    if not len(xs):
        raise ValueError(f"Empty silhouette in {path}")
    return np.array([xs.min(),ys.min(),xs.max()+1,ys.max()+1], dtype=int)


def render_one(mesh_path, output, original_finish):
    scene = booth()
    bpy.ops.import_scene.gltf(filepath=str(mesh_path), import_pack_images=True)
    bpy.context.view_layer.update()
    meshes = [obj for obj in scene.objects if obj.type == "MESH"]
    projected = []
    for obj in meshes:
        if original_finish:
            for material in obj.data.materials:
                if material:
                    material_finish(material)
        transform = CAMERA_AXES @ obj.matrix_world.copy()
        projected.extend(transform @ v.co for v in obj.data.vertices)
        obj.parent = None
        obj.modifiers.clear()
        obj.matrix_world = transform
    low = Vector(tuple(min(v[i] for v in projected) for i in range(3)))
    high = Vector(tuple(max(v[i] for v in projected) for i in range(3)))
    middle = (low + high)/2
    cam = scene.camera
    cam.location = (middle.x, middle.y, high.z+10)
    cam.data.ortho_scale = max(high.x-low.x, high.y-low.y)/OCCUPANCY
    cam.data.clip_end = max(100, high.z-low.z+20)
    scene.render.filepath = str(output)
    for attempt in range(4):
        bpy.ops.render.render(write_still=True)
        bounds = silhouette(output)
        width, height = bounds[2:]-bounds[:2]
        center = (bounds[2:]+bounds[:2])/2 - SIZE/2
        reach = max(width,height)
        if abs(reach - SIZE*OCCUPANCY) < 3 and max(abs(center)) <= 2:
            x0,y0,x1,y1 = map(int,bounds)
            return dict(alphaBounds=[x0,SIZE-y1,x1,SIZE-y0], cameraPasses=attempt+1,
                        orthoScale=cam.data.ortho_scale)
        # Adjust the actual lens and rerender mesh geometry at 512. The PNG is never resampled.
        factor = cam.data.ortho_scale/SIZE
        cam.location.x += center[0]*factor
        cam.location.y += center[1]*factor
        cam.data.ortho_scale *= reach/(SIZE*OCCUPANCY)
    raise ValueError(f"Unstable framing {mesh_path}: {bounds}")


def main():
    parser = argparse.ArgumentParser()
    for name in ("repo", "c_product", "output"):
        parser.add_argument(name, type=Path)
    parser.add_argument("--shard", type=int, default=0)
    parser.add_argument("--shards", type=int, default=1)
    parser.add_argument("--id", action="append", default=[])
    args = parser.parse_args(sys.argv[sys.argv.index("--")+1:])
    stage = args.output
    for name in ("plates","proofs"):
        (stage/name).mkdir(parents=True, exist_ok=True)
    d03 = json.loads((args.repo/"assets/source/art-prod-03/ui/render-sources.json").read_text())["items"]
    products = json.loads(Path(__file__).with_name("c03-sources.json").read_text())["items"]
    for i, key in enumerate(sorted(d03)):
        if i % args.shards != args.shard or (args.id and key not in args.id):
            continue
        target, proof = stage/"plates"/(key+".png"), stage/"proofs"/(key+".json")
        if key in products:
            base = args.c_product
            mesh, blend = products[key]["mesh"], products[key]["blend"]
            source = "C03"
            if (digest(base/mesh),digest(base/blend)) != (products[key]["meshSha256"],products[key]["blendSha256"]):
                raise ValueError("C03 model or Blender original differs from frozen source: "+key)
        else:
            base = args.repo
            mesh, blend = d03[key]["sourceFile"], "assets/source/skin/content05/FieldLibrary.blend"
            source = "D05"
            assert digest(base/mesh) == d03[key]["sha256"], key
        mesh_hash, blend_hash = digest(base/mesh), digest(base/blend)
        if target.exists() and proof.exists():
            older = json.loads(proof.read_text())
            if (older["meshSha256"],older["blendSha256"],older["pngSha256"]) == (mesh_hash,blend_hash,digest(target)):
                continue
        meta = render_one(base/mesh, target, key not in products)
        meta.update(id=key, source=source, mesh=mesh, meshSha256=mesh_hash, blend=blend,
                    blendSha256=blend_hash, pngSha256=hashlib.sha256(target.read_bytes()).hexdigest(),
                    sourceRevision=C_COMMIT if source=="C03" else None, nativePixels=SIZE)
        proof.write_text(json.dumps(meta, indent=2, sort_keys=True)+"\n")
        print("D04D_RENDERED",key,meta["cameraPasses"],flush=True)

if __name__ == "__main__":
    main()
