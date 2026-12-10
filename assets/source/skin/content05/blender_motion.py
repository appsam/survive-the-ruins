"""Save the editable six-joint motion study and export all five named actions."""
import bpy
import json
import math
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
TRACKS = json.loads((ROOT / "src/client/art/Motions.json").read_text())
bpy.ops.wm.read_factory_settings(use_empty=True)
with bpy.data.libraries.load(str(HERE / "FieldLibrary.blend"), link=False) as (src, dst):
    dst.objects = ["BOT-01", "BOT-01 rig"]
mesh, rig = dst.objects
for obj in (mesh, rig):
    bpy.context.scene.collection.objects.link(obj)
    obj.select_set(True)
rig.location = (0, 0, 0)
bpy.context.view_layer.objects.active = rig
bpy.context.scene.render.fps = 100
bpy.context.preferences.edit.keyframe_new_interpolation_type = "LINEAR"
animation = rig.animation_data_create()
for name, frames in TRACKS.items():
    action = bpy.data.actions.new(name)
    animation.action = action
    for time, pitch, roll, yaw, leg_l, leg_r, arm_l, arm_r, balance_l, balance_r, lift in frames:
        rotations = {"Body": (pitch, 0, roll), "Head": (0, yaw, 0),
                     "Left": (leg_l, 0, 0), "Right": (leg_r, 0, 0),
                     "ArmL": (arm_l, 0, balance_l), "ArmR": (arm_r, 0, balance_r)}
        for joint, euler in rotations.items():
            bone = rig.pose.bones[joint]
            bone.rotation_mode = "XYZ"
            # Blender bone-local +Y is vertical. Local -Z points towards the actor front.
            bone.rotation_euler = tuple(math.radians(a) for a in euler)
            bone.keyframe_insert("rotation_euler", frame=round(time * 100))
        body = rig.pose.bones["Body"]
        body.location = (0, lift * .28, 0)
        body.keyframe_insert("location", frame=round(time * 100))
    track = animation.nla_tracks.new()
    track.name = name
    strip = track.strips.new(name, 0, action)
    strip.extrapolation = "NOTHING"
    track.mute = True
    animation.action = None
bpy.context.scene.frame_start = 0
bpy.context.scene.frame_set(0)
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=str(HERE / "WorkerMotions.blend"), compress=True)
bpy.ops.export_scene.gltf(filepath=str(HERE / "WorkerMotions.glb"), export_format="GLB",
                         use_selection=True, export_skins=True, export_animations=True,
                         export_animation_mode="ACTIONS", export_force_sampling=True,
                         export_frame_step=3)
