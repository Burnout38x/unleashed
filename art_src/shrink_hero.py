# Shrinks art_src/hero-original.glb into card/hero.glb (self contained, JPEG textures).
# Run: Blender -b --python art_src/shrink_hero.py
import bpy, bmesh, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "hero-original.glb")
DST = os.path.join(HERE, "..", "card", "hero.glb")
MAX_TRIS = 120000   # decimate only above this
TARGET_TRIS = 50000 # ...and then down to this (car is seen from 9-20 m; needed for the size budget)
COLOR_MAX = 1024
OTHER_MAX = 1024   # normal maps keep detail; roughness/metallic could go lower
ROUGH_MAX = 512

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)

def tri_count():
    n = 0
    for o in bpy.data.objects:
        if o.type == 'MESH':
            n += sum(max(len(p.vertices) - 2, 0) for p in o.data.polygons)
    return n

# which images feed which socket
usage = {}
for m in bpy.data.materials:
    if not m.use_nodes: continue
    for n in m.node_tree.nodes:
        if n.type == 'BSDF_PRINCIPLED':
            for sock in n.inputs:
                for l in sock.links:
                    src = l.from_node
                    while src and src.type != 'TEX_IMAGE':
                        ins = [i for i in src.inputs if i.links]
                        src = ins[0].links[0].from_node if ins else None
                    if src: usage[src.image.name] = sock.name

print("SRC_BYTES", os.path.getsize(SRC))
before_tris = tri_count()
print("TRIS_BEFORE", before_tris)
for im in bpy.data.images:
    print("IMAGE_BEFORE", im.name, tuple(im.size), usage.get(im.name, "?"))

for im in bpy.data.images:
    if im.size[0] == 0: continue
    s = usage.get(im.name, "?")
    lim = COLOR_MAX if s in ("Base Color", "?") else (ROUGH_MAX if s in ("Roughness", "Metallic") else OTHER_MAX)
    w, h = im.size
    k = max(w, h)
    if k > lim:
        f = lim / k
        im.scale(max(1, round(w * f)), max(1, round(h * f)))
    print("IMAGE_AFTER", im.name, tuple(im.size), s)

if before_tris > MAX_TRIS:
    ratio = TARGET_TRIS / before_tris
    for o in bpy.data.objects:
        if o.type == 'MESH':
            bpy.context.view_layer.objects.active = o
            mod = o.modifiers.new("dec", 'DECIMATE'); mod.ratio = ratio
            bpy.ops.object.modifier_apply(modifier=mod.name)
after_tris = tri_count()
print("TRIS_AFTER", after_tris)

bpy.ops.export_scene.gltf(
    filepath=DST, export_format='GLB', export_image_format='JPEG',
    export_jpeg_quality=85, export_apply=True, export_yup=True)
print("DST_BYTES", os.path.getsize(DST), "from", os.path.getsize(SRC))
