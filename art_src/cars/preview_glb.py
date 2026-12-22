"""Renders a quick four view contact sheet of a GLB with Workbench, for judging a mesh.

Run: blender -b -P preview_glb.py -- <in.glb> <out_prefix>
Writes <out_prefix>_front34.png, _side.png, _rear34.png, _top.png and prints size and triangles.
"""
import math
import sys

import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:]
SRC, OUT = argv[0], argv[1]

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
lo = Vector((1e9, 1e9, 1e9))
hi = Vector((-1e9, -1e9, -1e9))
tris = 0
for o in meshes:
    for c in o.bound_box:
        w = o.matrix_world @ Vector(c)
        lo = Vector(map(min, lo, w))
        hi = Vector(map(max, hi, w))
    tris += sum(len(p.vertices) - 2 for p in o.data.polygons)
size = hi - lo
centre = (hi + lo) / 2
print("SIZE", tuple(round(v, 3) for v in size), "TRIS", tris, "OBJECTS", [o.name for o in meshes])

scene = bpy.context.scene
scene.render.engine = "BLENDER_WORKBENCH"
scene.display.shading.light = "STUDIO"
scene.display.shading.color_type = sys.argv[-1] == "--material" and "MATERIAL" or "SINGLE"
scene.display.shading.single_color = (0.7, 0.7, 0.72)
scene.display.shading.show_cavity = True
scene.display.shading.show_specular_highlight = True
scene.render.resolution_x = 1000
scene.render.resolution_y = 600
scene.world = bpy.data.worlds.new("w")
cam_data = bpy.data.cameras.new("c")
cam_data.lens = 50
cam = bpy.data.objects.new("c", cam_data)
scene.collection.objects.link(cam)
scene.camera = cam
r = max(size) * 2.2
views = {
    "front34": Vector((0.8, -1.0, 0.45)),
    "side": Vector((1.0, 0.0, 0.08)),
    "rear34": Vector((-0.8, 1.0, 0.45)),
    "top": Vector((0.0, -0.01, 1.0)),
    "front": Vector((0.0, -1.0, 0.1)),
}
for name, d in views.items():
    d = d.normalized()
    cam.location = centre + d * r
    cam.rotation_euler = (centre - cam.location).to_track_quat("-Z", "Y").to_euler()
    scene.render.filepath = "%s_%s.png" % (OUT, name)
    bpy.ops.render.render(write_still=True)
