"""Saltline's scanned scatter models for the desktop scene:
    blender -b --factory-startup --python build_scatter.py
Imports the Poly Haven models in polyhaven/models/ (two Namaqualand boulders
and Dry Branches Medium 01), reduces each to a game budget (boulders about 600
triangles, the scrub about 1,500), sets each on its base at the origin and
writes G/tracks/saltline/scatter.glb with the meshes rock_0, rock_1 and
scrub_0, their scanned textures embedded at 1024 px. place.gd draws them
instanced from scatter.json; the importer adds the distance levels of detail."""
import bpy, os
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "..", "..", "games", "unleashed", "tracks", "saltline", "scatter.glb")
MODELS = [("namaqualand_boulder_03", "rock_0", 600), ("namaqualand_boulder_05", "rock_1", 600),
          ("dry_branches_medium_01", "scrub_0", 1500)]
bpy.ops.wm.read_factory_settings(use_empty=True)
for src, name, target in MODELS:
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(HERE, "polyhaven", "models", src, src + ".gltf"))
    objs = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1:
        bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    tris = sum(len(p.vertices) - 2 for p in o.data.polygons)
    if tris > target:
        m = o.modifiers.new("dec", "DECIMATE")
        m.ratio = target / tris
        bpy.ops.object.modifier_apply(modifier="dec")
    # base at the origin, centred
    xs = [v.co.x for v in o.data.vertices]; ys = [v.co.y for v in o.data.vertices]; zs = [v.co.z for v in o.data.vertices]
    cx, cy, z0 = (min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2, min(zs)
    for v in o.data.vertices:
        v.co.x -= cx; v.co.y -= cy; v.co.z -= z0
    for p in o.data.polygons:
        p.use_smooth = True
    o.name = name
    o.data.name = name
    print("SCATTER", name, "triangles", sum(len(p.vertices) - 2 for p in o.data.polygons),
          "size %.2f x %.2f x %.2f" % (max(xs) - min(xs), max(ys) - min(ys), max(zs) - z0))
for o in list(bpy.data.objects):
    if o.type != "MESH":
        bpy.data.objects.remove(o)
bpy.ops.export_scene.gltf(filepath=os.path.abspath(OUT), export_format="GLB", export_yup=True,
                          export_image_format="JPEG", export_materials="EXPORT", export_tangents=False)
print("wrote", os.path.abspath(OUT))
