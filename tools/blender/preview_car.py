"""Renders preview images of an HD car .glb (Cycles, CPU).

    blender -b --python tools/blender/preview_car.py -- car.glb out_prefix [reference.obj]

The four wheels are placed from the .glb's WheelFront / WheelRear (the left
ones mirrored), as the game does. An optional reference .obj (for example
an export of the original car, kept on your own machine) is drawn as a
wireframe for comparing size.
"""
import math
import sys

import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:]
glb, out = argv[0], argv[1]
ref = argv[2] if len(argv) > 2 else ""

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=glb)
sc = bpy.context.scene
for name in ("WheelFront", "WheelRear"):
    ob = bpy.data.objects[name]
    twin = ob.copy()
    sc.collection.objects.link(twin)
    twin.location.x = -ob.location.x
    twin.rotation_euler = (0, 0, math.pi)
if ref:
    bpy.ops.wm.obj_import(filepath=ref, forward_axis='Y', up_axis='Z')
    for ob in bpy.context.selected_objects:
        ob.display_type = "WIRE"
        mod = ob.modifiers.new("wf", "WIREFRAME")
        mod.thickness = 0.03
        mat = bpy.data.materials.new("ref")
        mat.diffuse_color = (0, 1, 0, 1)
        ob.data.materials.clear()
        ob.data.materials.append(mat)

ground = bpy.data.meshes.new("ground")
ground.from_pydata([(-60, -60, -3.93), (60, -60, -3.93), (60, 60, -3.93), (-60, 60, -3.93)], [], [(0, 1, 2, 3)])
g = bpy.data.objects.new("ground", ground)
sc.collection.objects.link(g)
gm = bpy.data.materials.new("ground")
gm.use_nodes = True
gm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.35, 0.3, 0.25, 1)
ground.materials.append(gm)

sc.render.engine = "CYCLES"
sc.cycles.samples = 24
sc.cycles.device = "CPU"
sc.render.resolution_x = 1200
sc.render.resolution_y = 720
w = bpy.data.worlds.new("w")
sc.world = w
w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (0.55, 0.65, 0.8, 1)
w.node_tree.nodes["Background"].inputs[1].default_value = 0.8
sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
sc.collection.objects.link(sun)
sun.rotation_euler = (math.radians(50), math.radians(10), math.radians(140))
sun.data.energy = 4
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
sc.collection.objects.link(cam)
sc.camera = cam
cam.data.lens = 50
views = {"front34": (24, 30, 9), "rear34": (-26, -28, 11), "side": (42, 0, 0), "front": (0, 44, 1), "top": (0, 0.01, 50)}
for n, p in views.items():
    cam.location = p
    d = Vector((0, 0.3, -0.5)) - cam.location
    cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    sc.render.filepath = out + "_" + n + ".png"
    bpy.ops.render.render(write_still=True)
