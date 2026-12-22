"""Builds the Unleashed front page car and exports it as card/hero.glb.

Run: blender -b --python make_hero_car.py -- <out.glb> [preview.png]
The car is an original design made from code: a lofted body, cabin glass,
wheels, lights, splitter and wing. No outside assets are used.
"""
import math
import sys

import bmesh
import bpy

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT_GLB = argv[0]
OUT_PNG = argv[1] if len(argv) > 1 else None

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


def material(name, color, metallic=0.0, roughness=0.5, emission=None, strength=0.0, coat=0.0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if coat and "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = coat
        bsdf.inputs["Coat Roughness"].default_value = 0.08
    if emission is not None:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = strength
    return mat


PAINT = material("paint", (0.95, 0.20, 0.07), metallic=0.55, roughness=0.26, coat=1.0)
GLASS = material("glass", (0.02, 0.03, 0.06), metallic=0.9, roughness=0.08)
TRIM = material("trim", (0.015, 0.015, 0.02), metallic=0.2, roughness=0.55)
RUBBER = material("rubber", (0.02, 0.02, 0.022), roughness=0.85)
RIM = material("rim", (0.80, 0.82, 0.86), metallic=1.0, roughness=0.22)
ACCENT = material("accent", (1.0, 0.72, 0.18), metallic=0.3, roughness=0.3,
                  emission=(1.0, 0.62, 0.12), strength=1.5)
HEAD = material("headlight", (1.0, 0.95, 0.8), emission=(1.0, 0.9, 0.7), strength=6.0)
TAIL = material("taillight", (1.0, 0.05, 0.12), emission=(1.0, 0.04, 0.10), strength=5.0)

# Stations along the car, rear to front:
# x, half width, floor z, shoulder z, roof z (== shoulder where there is no cabin), cabin half width
STATIONS = [
    (-2.20, 0.70, 0.40, 0.80, 0.80, 0.0),
    (-2.05, 0.88, 0.27, 0.90, 0.90, 0.0),
    (-1.55, 0.97, 0.20, 0.93, 0.93, 0.0),
    (-1.15, 0.98, 0.19, 0.91, 0.91, 0.0),
    (-0.75, 0.98, 0.19, 0.89, 1.17, 0.60),
    (-0.20, 0.97, 0.19, 0.87, 1.25, 0.66),
    (0.35, 0.97, 0.19, 0.85, 1.21, 0.67),
    (1.00, 0.96, 0.19, 0.82, 0.82, 0.0),
    (1.50, 0.95, 0.20, 0.74, 0.74, 0.0),
    (1.95, 0.92, 0.22, 0.61, 0.61, 0.0),
    (2.18, 0.86, 0.26, 0.50, 0.50, 0.0),
    (2.26, 0.80, 0.30, 0.46, 0.46, 0.0),
]


def half_section(w, z0, zb, zt, wc):
    has_cabin = wc > 0.0
    crown = 0.035
    if has_cabin:
        glass_lo = (wc + 0.10, zb + (zt - zb) * 0.10)
        glass_hi = (wc * 0.90, zt - 0.035)
        top = zt
    else:
        glass_lo = (w * 0.66, zb + crown * 0.6)
        glass_hi = (w * 0.36, zb + crown * 0.9)
        top = zb + crown
    return [
        (0.0, z0), (w * 0.84, z0), (w, z0 + 0.11), (w, zb - 0.10),
        (w * 0.94, zb), glass_lo, glass_hi, (0.0, top),
    ]


def build_body():
    bm = bmesh.new()
    rings = []
    for (x, w, z0, zb, zt, wc) in STATIONS:
        half = half_section(w, z0, zb, zt, wc)
        ring_points = half + [(-y, z) for (y, z) in reversed(half[1:-1])]
        rings.append([bm.verts.new((x, y, z)) for (y, z) in ring_points])
    count = len(rings[0])
    for k in range(len(rings) - 1):
        cab_a = STATIONS[k][5] > 0.0
        cab_b = STATIONS[k + 1][5] > 0.0
        for i in range(count):
            j = (i + 1) % count
            face = bm.faces.new((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]))
            side_glass = i in (5, count - 6)
            sloped_glass = i in (5, 6, 7, count - 6, count - 7, 8) and (cab_a != cab_b)
            if (cab_a and cab_b and side_glass) or sloped_glass:
                face.material_index = 1
    bm.faces.new(rings[0])
    bm.faces.new(list(reversed(rings[-1])))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new("body")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new("body", mesh)
    scene.collection.objects.link(obj)
    mesh.materials.append(PAINT)
    mesh.materials.append(GLASS)
    for poly in mesh.polygons:
        poly.use_smooth = True
    sub = obj.modifiers.new("subsurf", "SUBSURF")
    sub.levels = 2
    sub.render_levels = 2
    return obj


def box(name, size, location, mat, rotation=(0.0, 0.0, 0.0), bevel=0.02):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=location, rotation=rotation)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = size
    obj.data.materials.append(mat)
    if bevel > 0.0:
        mod = obj.modifiers.new("bevel", "BEVEL")
        mod.width = bevel
        mod.segments = 2
    return obj


def cylinder(name, radius, depth, location, mat, vertices=40):
    bpy.ops.mesh.primitive_cylinder_add(radius=radius, depth=depth, vertices=vertices,
                                        location=location, rotation=(math.radians(90.0), 0.0, 0.0))
    obj = bpy.context.active_object
    obj.name = name
    obj.data.materials.append(mat)
    for poly in obj.data.polygons:
        poly.use_smooth = True
    return obj


def wheel(x, side):
    radius, width, y = 0.36, 0.27, side * 0.90
    tyre = cylinder("tyre", radius, width, (x, y, radius), RUBBER)
    bevel = tyre.modifiers.new("bevel", "BEVEL")
    bevel.width = 0.05
    bevel.segments = 3
    cylinder("rim", radius * 0.68, width + 0.012, (x, y, radius), RIM)
    cylinder("rim_ring", radius * 0.50, width + 0.030, (x, y, radius), ACCENT)
    cylinder("hub", radius * 0.36, width + 0.046, (x, y, radius), TRIM)
    # dark wheel well behind the wheel so it reads as an arch
    cylinder("arch", radius * 1.10, 0.34, (x, side * 0.74, radius + 0.02), TRIM)


build_body()
for wx in (-1.38, 1.36):
    for s in (-1.0, 1.0):
        wheel(wx, s)

# front: splitter, light bars
box("splitter", (0.26, 1.62, 0.03), (2.12, 0.0, 0.235), TRIM, bevel=0.01)
box("grille", (0.05, 1.10, 0.09), (2.215, 0.0, 0.345), TRIM, bevel=0.01)
for s in (-1.0, 1.0):
    box("headlight", (0.10, 0.34, 0.055), (2.15, s * 0.52, 0.455), HEAD,
        rotation=(0.0, math.radians(-10.0), math.radians(-s * 16.0)), bevel=0.014)
# rear: full width light bar, diffuser, wing
box("taillight", (0.05, 1.36, 0.05), (-2.215, 0.0, 0.70), TAIL, bevel=0.015)
box("diffuser", (0.30, 1.50, 0.07), (-2.06, 0.0, 0.27), TRIM, bevel=0.01)
box("wing", (0.36, 1.66, 0.035), (-1.86, 0.0, 1.16), TRIM, rotation=(0.0, math.radians(7.0), 0.0), bevel=0.012)
for s in (-1.0, 1.0):
    box("wing_post", (0.20, 0.04, 0.22), (-1.84, s * 0.62, 1.04), TRIM, bevel=0.008)
    box("wing_end", (0.42, 0.03, 0.14), (-1.86, s * 0.84, 1.17), ACCENT, bevel=0.008)
    box("skirt", (2.06, 0.08, 0.07), (0.0, s * 0.93, 0.235), TRIM, bevel=0.012)
    box("mirror", (0.14, 0.16, 0.07), (0.62, s * 0.90, 0.90), TRIM, bevel=0.02)
    box("stripe", (2.5, 0.03, 0.045), (-0.1, s * 0.945, 0.56), ACCENT, bevel=0.0)
# bonnet vents
for s in (-1.0, 1.0):
    box("vent", (0.42, 0.16, 0.02), (1.38, s * 0.36, 0.800), TRIM, rotation=(0.0, math.radians(8.5), 0.0), bevel=0.006)

bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.gltf(filepath=OUT_GLB, export_format="GLB", export_apply=True, use_selection=True)
print("HERO GLB WRITTEN", OUT_GLB)

if OUT_PNG:
    bpy.ops.mesh.primitive_plane_add(size=60.0, location=(0.0, 0.0, 0.0))
    ground = bpy.context.active_object
    ground.data.materials.append(material("ground", (0.03, 0.03, 0.045), roughness=0.35))
    bpy.ops.object.light_add(type="SUN", location=(4.0, -4.0, 8.0),
                             rotation=(math.radians(52.0), 0.0, math.radians(38.0)))
    bpy.context.active_object.data.energy = 3.2
    bpy.ops.object.light_add(type="AREA", location=(-3.0, 4.0, 3.0))
    bpy.context.active_object.data.energy = 900.0
    bpy.context.active_object.data.size = 6.0
    world = bpy.data.worlds.new("world")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.20, 0.09, 0.22, 1.0)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.9
    scene.world = world
    bpy.ops.object.camera_add(location=(5.6, -5.2, 2.0))
    cam = bpy.context.active_object
    target = bpy.data.objects.new("target", None)
    target.location = (0.0, 0.0, 0.55)
    scene.collection.objects.link(target)
    track = cam.constraints.new("TRACK_TO")
    track.target = target
    cam.data.lens = 55
    scene.camera = cam
    for engine in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
        try:
            scene.render.engine = engine
            break
        except TypeError:
            continue
    scene.render.resolution_x, scene.render.resolution_y = 1280, 720
    scene.render.filepath = OUT_PNG
    bpy.ops.render.render(write_still=True)
    print("HERO PREVIEW WRITTEN", OUT_PNG)
