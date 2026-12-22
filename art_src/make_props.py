"""Unleashed front page props, built entirely from code.

Run:  Blender -b --python make_props.py -- [out.glb] [--preview]
Blender axes: X along the car, Y across, Z up (exported Y up).
Everything is merged into one mesh per material so the launcher draws ~15 meshes.
All names on banners are invented. Writes card/props.glb and, with --preview,
build/props-preview-1.png and -2.png (stand-in box for the car, not exported).
"""
import bpy, bmesh, math, random, sys, os
from mathutils import Vector, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = next((a for a in args if a.endswith(".glb")), os.path.join(HERE, "..", "card", "props.glb"))
PREVIEW = "--preview" in args
random.seed(7)

bpy.ops.wm.read_factory_settings(use_empty=True)

# ---------------------------------------------------------------- materials
def mat(name, rgb, rough=0.6, metal=0.0, emit=None, strength=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if emit:
        b.inputs["Emission Color"].default_value = (*emit, 1)
        b.inputs["Emission Strength"].default_value = strength
    return m

def srgb(h):
    h = h.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple(((x + 0.055) / 1.055) ** 2.4 if x > 0.04045 else x / 12.92 for x in c)

M = {
    "concrete": mat("concrete", srgb("#8d8b86"), 0.92),
    "concrete_dark": mat("concrete_dark", srgb("#55544f"), 0.95),
    "red": mat("paint_red", srgb("#b3161c"), 0.42),
    "white": mat("paint_white", srgb("#e9e6de"), 0.5),
    "road_white": mat("road_white", srgb("#d8d6cf"), 0.8),
    "road_yellow": mat("road_yellow", srgb("#e0b21c"), 0.8),
    "black": mat("black_paint", srgb("#111214"), 0.7),
    "rubber": mat("rubber", srgb("#161616"), 0.88),
    "orange": mat("cone_orange", srgb("#f0520f"), 0.45),
    "steel": mat("steel", srgb("#aeb2b5"), 0.38, 1.0),
    "darkmetal": mat("dark_metal", srgb("#26292d"), 0.5, 0.85),
    "plastic_blue": mat("plastic_blue", srgb("#1b4a9c"), 0.4),
    "lamp": mat("lamp", srgb("#fff2d0"), 0.3, 0.0, srgb("#ffd69a"), 6.0),
    "startlight": mat("start_light", srgb("#ff2a1a"), 0.3, 0.0, srgb("#ff2010"), 5.0),
    "tarp_teal": mat("cloth_teal", srgb("#0f8c8a"), 0.75),
    "tarp_yellow": mat("cloth_yellow", srgb("#f2b705"), 0.75),
    "tarp_navy": mat("cloth_navy", srgb("#14284b"), 0.75),
    "tarp_red": mat("cloth_red", srgb("#c3202a"), 0.75),
    "tarp_cream": mat("cloth_cream", srgb("#ece4cf"), 0.75),
    "tarp_green": mat("cloth_green", srgb("#1e6b3a"), 0.75),
}
BM = {k: bmesh.new() for k in M}

# ------------------------------------------------------------ geometry helpers
def T(x, y, z=0.0, rz=0.0):
    return Matrix.Translation((x, y, z)) @ Matrix.Rotation(rz, 4, "Z")

def finish(bm, faces, smooth):
    for f in faces:
        f.smooth = smooth

def box(key, mtx, sx, sy, sz, bevel=0.0, base=True):
    """Box sx*sy*sz with its bottom centre at the matrix origin."""
    bm = BM[key]
    n0 = set(bm.faces)
    r = bmesh.ops.create_cube(bm, size=1.0, matrix=mtx @ Matrix.Translation((0, 0, sz / 2)) @ Matrix.Diagonal((sx, sy, sz, 1)))
    if bevel > 0:
        edges = list({e for v in r["verts"] for e in v.link_edges})
        bmesh.ops.bevel(bm, geom=edges, offset=bevel, segments=1, affect="EDGES")
    finish(bm, [f for f in bm.faces if f not in n0], False)

def prism(key, mtx, pts, depth, smooth=False):
    """Extrude a 2D profile (in Y,Z) along X, centred; mtx places it on the ground."""
    bm = BM[key]
    n0 = set(bm.faces)
    vs = [bm.verts.new(mtx @ Vector((-depth / 2, y, z))) for y, z in pts]
    f = bm.faces.new(vs)
    r = bmesh.ops.extrude_face_region(bm, geom=[f])
    ve = [v for v in r["geom"] if isinstance(v, bmesh.types.BMVert)]
    bmesh.ops.translate(bm, vec=mtx.to_3x3() @ Vector((depth, 0, 0)), verts=ve)
    bmesh.ops.recalc_face_normals(bm, faces=[x for x in bm.faces if x not in n0])
    finish(bm, [x for x in bm.faces if x not in n0], smooth)

def cyl(key, mtx, r1, r2, h, seg=16, smooth=True, cap=True):
    bm = BM[key]
    n0 = set(bm.faces)
    bmesh.ops.create_cone(bm, cap_ends=cap, segments=seg, radius1=r1, radius2=r2, depth=h,
                          matrix=mtx @ Matrix.Translation((0, 0, h / 2)))
    finish(bm, [f for f in bm.faces if f not in n0], smooth)

def torus(key, mtx, R, r, seg=12, rseg=6):
    bm = BM[key]
    n0 = set(bm.faces)
    verts = []
    for i in range(seg):
        a = 2 * math.pi * i / seg
        row = []
        for j in range(rseg):
            b = 2 * math.pi * j / rseg
            d = R + r * math.cos(b)
            row.append(bm.verts.new(mtx @ Vector((d * math.cos(a), d * math.sin(a), r * math.sin(b)))))
        verts.append(row)
    for i in range(seg):
        for j in range(rseg):
            bm.faces.new((verts[i][j], verts[(i + 1) % seg][j], verts[(i + 1) % seg][(j + 1) % rseg], verts[i][(j + 1) % rseg]))
    fs = [f for f in bm.faces if f not in n0]
    bmesh.ops.recalc_face_normals(bm, faces=fs)
    finish(bm, fs, True)

def quad(key, mtx, pts):
    bm = BM[key]
    f = bm.faces.new([bm.verts.new(mtx @ Vector(p)) for p in pts])
    f.smooth = False

def flat(key, x, y, sx, sy, rz=0.0, z=0.012):
    """Thin painted decal, top face only, 1.2 cm above ground."""
    m = T(x, y, z, rz)
    quad(key, m, [(-sx / 2, -sy / 2, 0), (sx / 2, -sy / 2, 0), (sx / 2, sy / 2, 0), (-sx / 2, sy / 2, 0)])

def text(key, s, mtx, size, extrude=0.012, align="CENTER"):
    """Real text turned into mesh (Blender default font), standing in the mtx XZ plane facing -Y."""
    c = bpy.data.curves.new("t", "FONT")
    c.body = s
    c.size = size
    c.extrude = extrude
    c.align_x = align
    c.align_y = "CENTER"
    c.resolution_u = 1
    o = bpy.data.objects.new("t", c)
    bpy.context.scene.collection.objects.link(o)
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(o.evaluated_get(dg))
    bpy.data.objects.remove(o)
    bm = BM[key]
    me.transform(mtx @ Matrix.Rotation(math.pi / 2, 4, "X"))
    bm.from_mesh(me)
    bpy.data.meshes.remove(me)
    bpy.data.curves.remove(c)

# ------------------------------------------------------------------ props
def kerb_run(x0, x1, y, side, seg=1.0):
    """Red and white kerb stones, inner edge at |y|, sloping down towards the track."""
    n = int((x1 - x0) / seg)
    for i in range(n):
        x = x0 + (i + 0.5) * seg
        key = "red" if i % 2 == 0 else "white"
        w = 0.8
        yc = y + side * w / 2
        pts = [(-side * w / 2, 0), (side * w / 2, 0), (side * w / 2, 0.06), (-side * w / 2, 0.025)]
        prism(key, T(x, yc), pts if side > 0 else [(p[0], p[1]) for p in pts], seg * 0.98)

def tyre_stack(x, y, n=3, rz=0.0, tint=None):
    for i in range(n):
        ox = 0.04 * math.sin(i * 2.3 + x)
        oy = 0.04 * math.cos(i * 1.7 + y)
        torus("rubber", T(x + ox, y + oy, 0.16 + i * 0.30, rz + i * 0.5), 0.27, 0.15)
        if tint and i == n - 1:
            # painted sidewall ring on top tyre
            torus(tint, T(x + ox, y + oy, 0.16 + i * 0.30 + 0.005, rz + i * 0.5), 0.27, 0.152, 12, 3)

def tyre_wall(x, y0, y1, along_y=True):
    y = y0
    row = 0
    while y <= y1:
        for h in range(2):
            torus("rubber", T(x, y + (0.3 if h else 0), 0.16 + h * 0.30, 0.3 * h), 0.27, 0.15)
        y += 0.6
        row += 1

def cone(x, y, rz=0.0, tipped=False):
    base = T(x, y, 0.0, rz)
    box("orange", base, 0.34, 0.34, 0.025, 0.006)
    cyl("orange", base @ Matrix.Translation((0, 0, 0.025)), 0.13, 0.025, 0.45, 12)
    cyl("white", base @ Matrix.Translation((0, 0, 0.17)), 0.092, 0.07, 0.08, 12, cap=False)

CONCRETE_PROFILE = [(-0.27, 0), (0.27, 0), (0.2, 0.28), (0.09, 0.8), (-0.09, 0.8), (-0.2, 0.28)]

def barrier_run(x0, x1, y, key="concrete", rz=0.0, seg=3.0, gap=0.05, paint_band=None):
    n = max(1, int(round((x1 - x0) / seg)))
    for i in range(n):
        x = x0 + (i + 0.5) * seg
        m = T(x, y, 0, rz)
        prism(key, m, CONCRETE_PROFILE, seg - gap)
        if paint_band and i % 2 == 0:
            prism(paint_band, m @ Matrix.Translation((0, 0, 0.005)), [(-0.2, 0.28), (0.2, 0.28), (0.168, 0.46), (-0.168, 0.46)], seg - gap - 0.4)

def water_barrier(x, y, rz=0.0, key="red"):
    m = T(x, y, 0, rz)
    pts = [(-0.22, 0), (0.22, 0), (0.2, 0.15), (0.16, 0.8), (0.1, 0.84), (-0.1, 0.84), (-0.16, 0.8), (-0.2, 0.15)]
    prism(key, m, pts, 1.45)
    prism("white", m @ Matrix.Translation((0, 0, 0.0)), [(-0.2, 0.42), (0.2, 0.42), (0.19, 0.55), (-0.19, 0.55)], 1.47)

def banner_fence(x0, x1, y, side, names):
    """Hoarding: posts and a taut printed banner with invented sponsor names, readable on both sides."""
    n = len(names)
    seg = (x1 - x0) / n
    for i, (txt, bg, fg) in enumerate(names):
        xc = x0 + (i + 0.5) * seg
        w, h = seg - 0.15, 1.25
        for dx in (-seg / 2 + 0.05, seg / 2 - 0.05):
            box("darkmetal", T(xc + dx, y), 0.08, 0.08, h + 0.55, 0.01)
        box(bg, T(xc, y, 0.35), w, 0.04, h, 0.004)
        for s in (-1, 1):
            m = T(xc, y + s * 0.026, 0.35 + h / 2, 0) @ (Matrix.Rotation(math.pi, 4, "Z") if s > 0 else Matrix.Identity(4))
            text(fg, txt, m, h * 0.42 if len(txt) < 9 else h * 0.34, 0.006)
            if fg != "white":
                pass
        # thin accent stripe along the bottom edge
        box("black" if bg == "tarp_cream" else "white", T(xc, y, 0.37), w, 0.047, 0.06)

def light_pole(x, y, rz, h=9.0):
    """Tall floodlight pole, arm reaching towards the track (rz = direction of the arm in the XY plane)."""
    box("steel", T(x, y), 0.3, 0.3, 0.25, 0.03)
    cyl("steel", T(x, y, 0.25), 0.13, 0.08, h - 0.25, 12)
    m = T(x, y, h, rz)
    box("steel", m @ Matrix.Translation((0.7, 0, -0.04)) @ Matrix.Rotation(0, 4, "Z"), 1.5, 0.1, 0.1, 0.012)
    for k in range(2):
        yy = (k - 0.5) * 0.7
        hm = m @ Matrix.Translation((1.45, yy, -0.28))
        box("darkmetal", hm, 0.8, 0.5, 0.28, 0.04)
        box("lamp", hm @ Matrix.Translation((0, 0, -0.01)), 0.7, 0.4, 0.03)

def distance_board(x, y, txt, rz=0.0):
    box("darkmetal", T(x, y), 0.07, 0.07, 1.7, 0.008)
    m = T(x, y, 1.0, rz)
    box("tarp_navy", m @ Matrix.Translation((0, 0, 0.3)), 0.95, 0.05, 0.7, 0.01)
    for s in (-1, 1):
        mm = m @ Matrix.Translation((0, s * 0.032, 0.65)) @ (Matrix.Rotation(math.pi, 4, "Z") if s > 0 else Matrix.Identity(4))
        text("white", txt, mm, 0.42, 0.006)
    for z in (0.33, 0.37):
        pass
    box("red", m @ Matrix.Translation((0, 0, 0.3)), 0.95, 0.056, 0.05)

def gantry(x, span=11.5, h=7.2):
    """Start gantry across the circuit with five start lights and a banner."""
    for s in (-1, 1):
        y = s * span
        box("concrete_dark", T(x, y), 1.0, 1.0, 0.35, 0.04)
        for dx in (-0.35, 0.35):
            box("steel", T(x + dx, y - s * 0.0, 0.35), 0.14, 0.14, h - 0.35, 0.015)
        # cross braces
        for k in range(5):
            z0 = 0.5 + k * (h - 1.0) / 5
            box("steel", T(x, y, z0), 0.7, 0.07, 0.07)
    # truss beam: two chords + lattice
    zb, zt = h - 0.9, h
    for z in (zb, zt):
        box("steel", T(x, 0, z), 0.16, 2 * span + 1.0, 0.16, 0.02)
    n = 30
    for i in range(n):
        y0 = -span - 0.5 + i * (2 * span + 1.0) / n
        y1 = y0 + (2 * span + 1.0) / n
        a = (y0, zb + 0.16) if i % 2 == 0 else (y0, zt)
        b = (y1, zt) if i % 2 == 0 else (y1, zb + 0.16)
        L = math.hypot(b[0] - a[0], b[1] - a[1])
        ang = math.atan2(b[1] - a[1], b[0] - a[0])
        m = Matrix.Translation((x, a[0], a[1])) @ Matrix.Rotation(ang, 4, "X")
        # box along Y rotated about X
        bm = BM["steel"]
        n0 = set(bm.faces)
        bmesh.ops.create_cube(bm, size=1.0, matrix=m @ Matrix.Translation((0, L / 2, 0)) @ Matrix.Diagonal((0.06, L, 0.06, 1)))
        finish(bm, [f for f in bm.faces if f not in n0], False)
    # banner hanging below the front of the beam, readable from both sides
    bw = 9.0
    box("tarp_navy", T(x, 0, zb - 1.15), 0.05, bw, 1.15, 0.004)
    for s in (-1, 1):
        mm = Matrix.Translation((x + s * 0.03, 0, zb - 0.58)) @ Matrix.Rotation(s * math.pi / 2, 4, "Z")
        text("tarp_yellow", "UNLEASHED", mm, 0.8, 0.006)
    # start light housing
    box("darkmetal", T(x + 0.3, 0, zb - 1.75 - 0.0), 0.3, 3.6, 0.55, 0.05)
    for k in range(5):
        for dx in (-0.16, 0.16):
            pass
        cyl("startlight", Matrix.Translation((x + 0.46, (k - 2) * 0.66, zb - 1.75 + 0.27)) @ Matrix.Rotation(-math.pi / 2, 4, "Y"), 0.2, 0.2, 0.03, 14, cap=True)
        cyl("startlight", Matrix.Translation((x - 0.16, (k - 2) * 0.66, zb - 1.75 + 0.27)) @ Matrix.Rotation(math.pi / 2, 4, "Y"), 0.2, 0.2, 0.03, 14, cap=True)

# ------------------------------------------------------------------ layout
HALF = 9.0           # half track width, kerbs sit here
# painted ground: start line, grid boxes, edge lines
for i in range(2 * 18):
    for j in range(2):
        if (i + j) % 2 == 0:
            flat("black", 8.2 + j * 0.25, -HALF + 0.25 + i * 0.5, 0.25, 0.5, z=0.013)
        else:
            flat("road_white", 8.2 + j * 0.25, -HALF + 0.25 + i * 0.5, 0.25, 0.5, z=0.013)
# edge lines
for s in (-1, 1):
    flat("road_white", -2, s * (HALF - 0.45), 58, 0.16)
# grid slots: car slot corners, then two staggered rows behind
def slot(x, y):
    L, W, t = 5.8, 2.9, 0.12
    for sx in (-1, 1):
        for sy in (-1, 1):
            flat("road_white", x + sx * (L / 2 - 0.45), y + sy * W / 2, 0.9, t)
            flat("road_white", x + sx * L / 2, y + sy * (W / 2 - 0.45), t, 0.9)
slot(0.0, 0.0)
slot(-8.0, 2.6)
slot(-8.0, -2.6)
slot(-16.0, 2.6)
slot(-16.0, -2.6)
for xg in (-8.0, -16.0):
    flat("road_white", xg + 3.6, 0, 0.12, 5.5)  # grid cross bar
# pit lane yellow line at far +Y
flat("road_yellow", -4, HALF - 1.4, 40, 0.14)

# kerbs
for s in (-1, 1):
    kerb_run(-30, -1, s * HALF, s, 1.0)
    kerb_run(9, 28, s * HALF, s, 1.0)
    kerb_run(-1, 9, s * HALF, s, 1.0)

# concrete barrier walls at the track edge, broken up on purpose
for s in (-1, 1):
    barrier_run(-33, -9, s * 14.2, "concrete", 0, 3.0, paint_band="red" if s > 0 else "white")
    barrier_run(-6, 12, s * 14.2, "concrete", 0, 3.0)
    barrier_run(15, 33, s * 14.2, "concrete", 0, 3.0, paint_band="white" if s > 0 else "red")
# water filled plastic barriers near the kerbs on the apex sides
for i in range(7):
    water_barrier(-31 + i * 1.6, -11.4, 0, "red" if i % 2 == 0 else "white")
for i in range(6):
    water_barrier(14 + i * 1.6, 11.4, 0, "tarp_red" if i % 2 == 0 else "white")
for i in range(5):
    water_barrier(-12 + i * 1.6, 11.6, 0, "plastic_blue")

# tyre stacks in front of the barriers
for x, y, n in [(-24, 12.2, 3), (-24.6, 12.4, 3), (-24.3, 12.9, 2), (-18, -12.3, 3), (-18.6, -12.3, 2),
                (-10, 12.2, 3), (-3, -12.2, 3), (-3.6, -12.4, 2), (12, -12.2, 3), (12.6, -12.5, 2),
                (20, 12.3, 3), (20.6, 12.1, 3), (20.3, 12.6, 2), (28, -12.3, 3), (-30, -12.3, 3), (-30.5, -12.3, 2)]:
    tyre_stack(x, y, n, rz=random.random() * 6)
# a tyre wall at the far ends of the circuit
tyre_wall(31, -8, 8)
tyre_wall(-36, -8, 8)

# cones: a slalom lane behind the car, scattered edge cones
for i in range(7):
    cone(-14 - i * 2.8, 1.6 if i % 2 else -1.6)
for i in range(4):
    cone(16 + i * 3.4, 2.2 if i % 2 else -2.2)
for x, y in [(-13.5, -8.2), (-13.0, -7.7), (9.5, 8.0), (26, 8.2), (-28, 8.2), (-27.4, 8.4)]:
    cone(x, y, random.random() * 3)

# banner fence behind the barriers
names = [("ZENFUEL", "tarp_yellow", "black"), ("HALCYON TYRES", "tarp_navy", "white"), ("NOVAK OIL", "tarp_red", "white"),
         ("KITEWAVE", "tarp_teal", "white"), ("ORBITEK", "tarp_cream", "black"), ("BRAVURA", "tarp_green", "white")]
banner_fence(-34, -10, 16.6, +1, names)
banner_fence(-34, -10, -16.6, -1, list(reversed(names[2:] + names[:2])))
banner_fence(14, 36, 16.6, +1, [names[3], names[0], names[5], names[1]])
banner_fence(14, 36, -16.6, -1, [names[4], names[2], names[1], names[0]])
banner_fence(-8, 12, 16.6, +1, [("MERIDIAN", "tarp_navy", "white"), ("ZENFUEL", "tarp_yellow", "black")])
banner_fence(-8, 12, -16.6, -1, [("ORBITEK", "tarp_cream", "black"), ("NOVAK OIL", "tarp_red", "white")])

# distance boards and light poles / gantry (tall things stay outside the camera orbit)
for x, y, t in [(-14, 10.4, "200"), (-22, -10.4, "150"), (-30, 10.4, "100"), (14, -10.4, "100"), (23, 10.4, "50")]:
    distance_board(x, y, t)
gantry(-25.0)
gantry_x = -25.0
for x, y, rz in [(-14, 21.5, -math.pi / 2), (-14, -21.5, math.pi / 2), (6, 21.5, -math.pi / 2), (6, -21.5, math.pi / 2),
                 (-36, 20, -math.pi / 2), (-36, -20, math.pi / 2), (24, 21.5, -math.pi / 2), (24, -21.5, math.pi / 2),
                 (34, 12, math.pi), (-38, 6, 0)]:
    light_pole(x, y, rz)

# --------------------------------------------------------------- build meshes
objs = []
for key, bm in BM.items():
    if not bm.faces:
        continue
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0005)
    me = bpy.data.meshes.new(key)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(M[key])
    o = bpy.data.objects.new("props_" + key, me)
    bpy.context.scene.collection.objects.link(o)
    objs.append(o)

tris = 0
for o in objs:
    me = o.data
    me.calc_loop_triangles()
    tris += len(me.loop_triangles)
print("TRIANGLES", tris, "objects", len(objs))
for o in objs:
    o.data.calc_loop_triangles(); print("  ", o.name, len(o.data.loop_triangles))

os.makedirs(os.path.dirname(os.path.abspath(OUT)), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True, export_apply=True,
                          export_lights=False, export_cameras=False, export_animations=False,
                          export_image_format="NONE", export_texcoords=False, export_materials="EXPORT")
print("WROTE", OUT, os.path.getsize(OUT))

# ------------------------------------------------------------------- preview
if PREVIEW:
    sc = bpy.context.scene
    # asphalt ground and stand-in car
    gm = mat("asphalt", srgb("#3a3a3c"), 0.9)
    bpy.ops.mesh.primitive_plane_add(size=300)
    g = bpy.context.object
    g.data.materials.append(gm)
    bpy.ops.mesh.primitive_cube_add()
    car = bpy.context.object
    car.scale = (2.3, 0.95, 0.625)
    car.location = (0, 0, 0.625)
    car.data.materials.append(mat("car", srgb("#b0141a"), 0.3))
    # sky and sun
    w = bpy.data.worlds.new("w")
    w.use_nodes = True
    bg = w.node_tree.nodes["Background"]
    bg.inputs[0].default_value = (0.55, 0.68, 0.9, 1)
    bg.inputs[1].default_value = 1.0
    sc.world = w
    sun = bpy.data.lights.new("sun", "SUN")
    sun.energy = 4.0
    sun.color = (1.0, 0.78, 0.55)
    sun.angle = math.radians(2)
    so = bpy.data.objects.new("sun", sun)
    sc.collection.objects.link(so)
    so.rotation_euler = (math.radians(75), 0, math.radians(125))
    sc.render.engine = "CYCLES" if False else "BLENDER_EEVEE"
    try:
        sc.render.engine = "BLENDER_EEVEE_NEXT"
    except TypeError:
        pass
    sc.render.resolution_x, sc.render.resolution_y = 1600, 900
    sc.view_settings.view_transform = "AgX"
    cam = bpy.data.cameras.new("c")
    cam.lens = 28
    co = bpy.data.objects.new("c", cam)
    sc.collection.objects.link(co)
    sc.camera = co
    views = [(-30, 2.2, 0.0), (140, 1.8, 0.0)]  # angle deg around, height
    build = os.path.join(ROOT, "build")
    os.makedirs(build, exist_ok=True)
    for i, (ang, hgt, _) in enumerate(views, 1):
        a = math.radians(ang)
        co.location = (12 * math.cos(a), 12 * math.sin(a), hgt)
        d = Vector((0, 0, 0.7)) - co.location
        co.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = os.path.join(build, "props-preview-%d.png" % i)
        bpy.ops.render.render(write_still=True)
        print("RENDERED", sc.render.filepath)
