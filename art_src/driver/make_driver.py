# Builds the race driver figure for Unleashed, by script, in Blender.
#   tools/one_at_a_time.sh /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup \
#       --python-exit-code 1 -P art_src/driver/make_driver.py -- games/unleashed/models/driver
# Writes <out>/driver.glb and <out>/driver_rig.json.
#
# The figure is modelled in its seated driving pose (that is the rest pose), so the
# still silhouette level needs no skeleton and the moving levels stay close to rest.
# Blender space: +Y forward (glTF -Z, the car's nose), Z up, +X the driver's right.
# Origin: the hip point (H point) on the seat centre line.
#
# Parts: race suit (one watertight surface from lofted tubes, voxel remeshed), gloves
# wrapped round the rim, boots, HANS collar, six point harness with a cam lock buckle,
# closed helmet with a visor, a rear spoiler and visor pivots, a racing steering wheel
# with column, and a simple bucket seat for cars that have none.
# One material for everything: the colour attribute carries the region (red), cavity
# shading (green) and a fold mask (blue); UV and UV2 carry the rest position, so the
# game shader draws seams, panels, folds and helmet paint per pixel (driver/driver.gdshader).
import bpy, bmesh, math, sys, os, json
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = os.path.abspath(argv[0] if argv else "games/unleashed/models/driver")
os.makedirs(OUT, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene

# Regions (colour red = region / 16, read back in the shader with round(r * 16)).
SUIT, GLOVE, BOOT, BELT, METAL, HANS, SHELL, VISOR, RIM, HUB, SEAT, COLLAR = range(12)

V = Vector
X = V((1, 0, 0)); Y = V((0, 1, 0)); Z = V((0, 0, 1))

# ---------------------------------------------------------------- the pose
RECLINE = math.radians(23)
UP = V((0, -math.sin(RECLINE), math.cos(RECLINE)))      # spine direction
J = {}
J["hips"] = V((0, -0.015, 0.03))
J["spine"] = J["hips"] + UP * 0.14
J["chest"] = J["hips"] + UP * 0.31
J["neck"] = J["hips"] + UP * 0.52
J["head"] = J["neck"] + V((0, 0.035, 0.07))
HC = J["head"] + V((0, 0.035, 0.105))                     # helmet centre
J["head_end"] = HC + V((0, 0.0, 0.14))

TILT = math.radians(22)
WC = V((0, 0.335, 0.405))                                 # wheel centre
W_UP = V((0, math.sin(TILT), math.cos(TILT)))             # wheel 12 o'clock direction
W_N = X.cross(W_UP).normalized()                          # wheel axis (toward the driver)
if W_N.y > 0:
    W_N = -W_N
WR = 0.168                                                # rim centre radius
RIM_T = 0.0135                                            # rim tube radius


def rim_point(ang_deg):
    a = math.radians(ang_deg)                              # 0 = 12 o'clock, +90 = 3 o'clock (driver's right)
    return WC + (W_UP * math.cos(a) + X * math.sin(a)) * WR


GRIP = {"l": rim_point(-82), "r": rim_point(82)}           # just above 9 and 3


def two_bone(a, b, la, lb, pole):
    d = b - a
    dist = min(d.length, (la + lb) * 0.999)
    dn = d.normalized()
    x = (la * la - lb * lb + dist * dist) / (2 * dist)
    h = math.sqrt(max(la * la - x * x, 0.0))
    p = pole - a
    perp = (p - dn * p.dot(dn)).normalized()
    return a + dn * x + perp * h


for s, sx in (("l", -1), ("r", 1)):
    J["clavicle_" + s] = J["neck"] + V((sx * 0.025, 0.01, -0.045))
    J["upper_arm_" + s] = J["neck"] + V((sx * 0.185, 0.005, -0.06))
    g = GRIP[s]
    radial = (g - WC).normalized()
    wrist = g + radial * 0.035 - W_N * -0.055 - W_UP * 0.01
    J["hand_" + s] = wrist
    J["hand_end_" + s] = g + radial * 0.005
    J["forearm_" + s] = two_bone(J["upper_arm_" + s], wrist, 0.285, 0.265,
                                 J["upper_arm_" + s] + V((sx * 0.35, 0.10, -0.30)))
    J["thigh_" + s] = V((sx * 0.092, 0.0, 0.0))
    J["shin_" + s] = V((sx * 0.125, 0.425, 0.165))
    J["foot_" + s] = V((sx * 0.135, 0.735, -0.095))
    J["toe_" + s] = J["foot_" + s] + V((0, 0.165, 0.05))

# ---------------------------------------------------------------- mesh helpers
def frame(t, ref):
    t = t.normalized()
    s = ref - t * ref.dot(t)
    if s.length < 1e-5:
        s = t.orthogonal()
    s.normalize()
    return s, t.cross(s).normalized()


def loft(bm, pts, n=16, ref=X, cap=(True, True)):
    """pts: list of (centre, rx, ry); rx along ref (side), ry across."""
    rings = []
    for i, (c, rx, ry) in enumerate(pts):
        if i == 0:
            t = pts[1][0] - c
        elif i == len(pts) - 1:
            t = c - pts[i - 1][0]
        else:
            t = pts[i + 1][0] - pts[i - 1][0]
        s, u = frame(t, ref)
        ring = []
        for k in range(n):
            a = 2 * math.pi * k / n
            ring.append(bm.verts.new(c + s * (math.cos(a) * rx) + u * (math.sin(a) * ry)))
        rings.append(ring)
    for r0, r1 in zip(rings, rings[1:]):
        for k in range(n):
            bm.faces.new((r0[k], r0[(k + 1) % n], r1[(k + 1) % n], r1[k]))
    if cap[0]:
        bm.faces.new(list(reversed(rings[0])))
    if cap[1]:
        bm.faces.new(rings[-1])
    return rings


def ellipsoid(bm, c, rx, ry, rz, seg=16, rings=10, rot=None):
    m = bmesh.ops.create_uvsphere(bm, u_segments=seg, v_segments=rings, radius=1.0)
    for v in m["verts"]:
        p = V((v.co.x * rx, v.co.y * ry, v.co.z * rz))
        if rot is not None:
            p = rot @ p
        v.co = c + p
    return m["verts"]


def new_obj(name, bm):
    me = bpy.data.meshes.new(name)
    bm.normal_update()
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    scene.collection.objects.link(ob)
    return ob


def lerp(a, b, t):
    return a + (b - a) * t


# ---------------------------------------------------------------- suit (remeshed)
parts = []      # (name, side, object) for weighting and regions


def part(name, side, bm):
    ob = new_obj(name, bm)
    parts.append((name, side, ob))
    return ob


def torso_ref(t):
    return X


bm = bmesh.new()
H = J["hips"]
D = UP.cross(X).normalized()   # torso front direction (forward, a little up)
if D.y < 0:
    D = -D
sections = [(-0.10, 0.150, 0.105), (-0.04, 0.172, 0.125), (0.04, 0.165, 0.118), (0.13, 0.150, 0.110),
            (0.22, 0.163, 0.115), (0.31, 0.180, 0.122), (0.39, 0.190, 0.118), (0.45, 0.175, 0.100),
            (0.50, 0.110, 0.080), (0.53, 0.060, 0.058)]
pts = []
for h, rx, ry in sections:
    c = H + UP * h + D * (0.012 if 0.2 < h < 0.42 else 0.0)
    pts.append((c, rx, ry))
loft(bm, pts, n=20)
part("torso", 0, bm)

bm = bmesh.new()      # neck (balaclava under the helmet)
loft(bm, [(J["neck"] - UP * 0.02, 0.055, 0.055), (J["head"] + V((0, 0, 0.03)), 0.058, 0.060)], n=14)
part("neck", 0, bm)

for s, sx in (("l", -1), ("r", 1)):
    S = J["upper_arm_" + s]; E = J["forearm_" + s]; W = J["hand_" + s]
    bm = bmesh.new()
    ellipsoid(bm, S + V((sx * -0.01, 0, 0.0)), 0.068, 0.07, 0.066, 14, 8)
    loft(bm, [(lerp(S, E, -0.05), 0.062, 0.058), (lerp(S, E, 0.35), 0.056, 0.052), (lerp(S, E, 0.8), 0.047, 0.046),
              (lerp(S, E, 1.03), 0.044, 0.044)], n=14, ref=Z)
    ellipsoid(bm, E, 0.045, 0.045, 0.045, 12, 8)
    loft(bm, [(lerp(E, W, -0.02), 0.044, 0.043), (lerp(E, W, 0.3), 0.046, 0.040), (lerp(E, W, 0.85), 0.034, 0.030),
              (lerp(E, W, 0.98), 0.032, 0.029)], n=14, ref=Z)
    part("arm_" + s, sx, bm)

    K = J["shin_" + s]; A = J["foot_" + s]; Hp = J["thigh_" + s]; T = J["toe_" + s]
    bm = bmesh.new()
    loft(bm, [(Hp + V((0, -0.06, 0.02)), 0.090, 0.085), (lerp(Hp, K, 0.35), 0.088, 0.078), (lerp(Hp, K, 0.8), 0.068, 0.062),
              (lerp(Hp, K, 1.04), 0.060, 0.058)], n=14, ref=X)
    ellipsoid(bm, K, 0.058, 0.06, 0.058, 12, 8)
    loft(bm, [(lerp(K, A, -0.02), 0.057, 0.056), (lerp(K, A, 0.3), 0.058, 0.052), (lerp(K, A, 0.85), 0.042, 0.040),
              (lerp(K, A, 1.0), 0.040, 0.040)], n=14, ref=X)
    part("leg_" + s, sx, bm)

    bm = bmesh.new()       # boot
    heel = A + V((0, -0.035, -0.045))
    loft(bm, [(A + V((0, 0, 0.05)), 0.045, 0.045), (heel, 0.040, 0.035), (lerp(heel, T, 0.5) + V((0, 0, -0.005)), 0.046, 0.034),
              (T, 0.040, 0.030), (T + V((0, 0.035, 0.008)), 0.026, 0.020)], n=12, ref=X)
    part("boot_" + s, sx, bm)

suit_objs = [p[2] for p in parts]
source = {}            # name -> bvh of the source part (for regions and weights)
for name, side, ob in parts:
    bm = bmesh.new(); bm.from_mesh(ob.data)
    source[name] = (side, BVHTree.FromBMesh(bm))
    bm.free()

bpy.ops.object.select_all(action="DESELECT")
for ob in suit_objs:
    ob.select_set(True)
bpy.context.view_layer.objects.active = suit_objs[0]
bpy.ops.object.duplicate()
dups = list(bpy.context.selected_objects)
bpy.context.view_layer.objects.active = dups[0]
bpy.ops.object.join()
suit = bpy.context.active_object
suit.name = "suit"
for ob in suit_objs:
    ob.hide_set(True)
rm = suit.modifiers.new("remesh", "REMESH")
rm.mode = "VOXEL"; rm.voxel_size = 0.0065; rm.use_smooth_shade = True
bpy.ops.object.modifier_apply(modifier="remesh")
sm = suit.modifiers.new("smooth", "SMOOTH"); sm.factor = 0.6; sm.iterations = 4
bpy.ops.object.modifier_apply(modifier="smooth")
dc = suit.modifiers.new("dec", "DECIMATE"); dc.ratio = 1.0
tris = sum(len(p.vertices) - 2 for p in suit.data.polygons)
dc.ratio = min(1.0, 3600.0 / max(tris, 1))
bpy.ops.object.modifier_apply(modifier="dec")


# ---------------------------------------------------------------- gloves
def glove(s, sx):
    bm = bmesh.new()
    g = GRIP[s]
    W = J["hand_" + s]
    radial = (g - WC).normalized()
    tang = W_N.cross(radial).normalized()             # along the rim
    # cuff (gauntlet) and back of the hand
    E = J["forearm_" + s]
    cuff0 = lerp(E, W, 0.70)
    loft(bm, [(cuff0, 0.040, 0.036), (lerp(E, W, 0.86), 0.047, 0.041), (W + (W - E).normalized() * 0.005, 0.045, 0.038),
              (lerp(W, g, 0.55), 0.044, 0.026), (g + radial * 0.012 - W_N * -0.012, 0.041, 0.022)], n=12, ref=tang)
    # fingers: a band wrapped round the rim tube, from the outside over the front to the inside
    ring = []
    n_wrap = 9
    for i in range(n_wrap):
        a = math.radians(-40 + 250 * i / (n_wrap - 1))
        d = (radial * math.cos(a) + (-W_N) * math.sin(a))
        ring.append((g + d * (RIM_T + 0.014), 0.040 - 0.004 * abs(i - 4) / 4, 0.013))
    loft(bm, ring, n=10, ref=tang)
    # thumb, along the rim on the inside top
    th0 = W + tang * (0.03 * (1 if s == "l" else 1)) - radial * 0.01
    loft(bm, [(lerp(W, g, 0.3) + tang * 0.025, 0.016, 0.014), (g + tang * 0.045 - radial * 0.012 + W_N * 0.012, 0.012, 0.011),
              (g + tang * 0.055 - radial * 0.022 + W_N * 0.004, 0.010, 0.009)], n=8, ref=radial)
    ob = new_obj("glove_" + s, bm)
    return ob


gloves = [glove("l", -1), glove("r", 1)]

# ---------------------------------------------------------------- HANS collar
bm = bmesh.new()
nb = J["neck"]
pts = []
for i in range(9):
    a = math.radians(-115 + 230 * i / 8)            # behind the neck, round to the chest
    side = math.sin(a); back = math.cos(a)
    c = nb + X * (side * 0.105) - D * (back * 0.075) - UP * (0.045 + 0.07 * max(0.0, -back)) + D * 0.01
    pts.append((c, 0.030, 0.012))
loft(bm, pts, n=8, ref=UP)
# collar post up the back of the helmet
loft(bm, [(nb - D * 0.08 - UP * 0.04, 0.03, 0.012), (nb - D * 0.085 + UP * 0.05, 0.026, 0.010)], n=8, ref=X)
hans = new_obj("hans", bm)

# ---------------------------------------------------------------- helmet
bm = bmesh.new()
m = bmesh.ops.create_uvsphere(bm, u_segments=28, v_segments=16, radius=1.0)
for v in m["verts"]:
    p = v.co.copy()
    q = V((p.x * 0.142, p.y * 0.160, p.z * 0.150))
    fwd = max(0.0, p.y)
    # chin bar: the front comes further down; the back is cut at the neck
    if p.z < -0.35:
        bottom = lerp(-0.098, -0.138, fwd) if p.y > -0.2 else -0.095
        q.z = max(q.z, bottom)
        q.x *= 0.95
    if p.z < -0.6 and p.y > 0.2:
        q.y += 0.012 * fwd
    v.co = HC + q
helmet = new_obj("helmet", bm)
# rear spoiler, visor pivots, top vent
bm = bmesh.new()
loft(bm, [(HC + V((-0.07, -0.145, 0.075)), 0.016, 0.006), (HC + V((0.0, -0.162, 0.085)), 0.02, 0.007),
          (HC + V((0.07, -0.145, 0.075)), 0.016, 0.006)], n=6, ref=Z)
for sx in (-1, 1):
    loft(bm, [(HC + V((sx * 0.140, 0.035, 0.005)), 0.018, 0.018), (HC + V((sx * 0.150, 0.035, 0.005)), 0.016, 0.016)], n=10, ref=Z)
loft(bm, [(HC + V((0, 0.06, 0.140)), 0.024, 0.006), (HC + V((0, 0.0, 0.153)), 0.024, 0.006)], n=8, ref=X)
helmet_bits = new_obj("helmet_bits", bm)
# visor: a shell just outside the helmet over the eye port
bm = bmesh.new()
nu, nv = 14, 5
grid = []
for j in range(nv):
    el = lerp(-0.42, 0.30, j / (nv - 1))
    row = []
    for i in range(nu):
        az = lerp(-1.25, 1.25, i / (nu - 1))
        d = V((math.sin(az) * math.cos(el), math.cos(az) * math.cos(el), math.sin(el)))
        row.append(bm.verts.new(HC + V((d.x * 0.1475, d.y * 0.1665, d.z * 0.155))))
    grid.append(row)
for j in range(nv - 1):
    for i in range(nu - 1):
        bm.faces.new((grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i]))
visor = new_obj("visor", bm)
sol = visor.modifiers.new("sol", "SOLIDIFY"); sol.thickness = 0.004; sol.offset = 1.0
bpy.context.view_layer.objects.active = visor
bpy.ops.object.modifier_apply(modifier="sol")


# ---------------------------------------------------------------- harness
def surface_path(points, bvh, out=0.007):
    res = []
    for p in points:
        loc, nrm, idx, dist = bvh.find_nearest(p)
        res.append(loc + nrm * out if loc is not None else p)
    return res


bm = bmesh.new(); bm.from_mesh(suit.data)
suit_bvh = BVHTree.FromBMesh(bm); bm.free()


def strap(points, width, normal_hint, bm):
    pts = surface_path(points, suit_bvh)
    rings = []
    for i, c in enumerate(pts):
        t = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        loc, nrm, idx, dist = suit_bvh.find_nearest(c)
        nrm = nrm if nrm is not None else normal_hint
        side = t.cross(nrm).normalized()
        ring = [bm.verts.new(c + side * width * 0.5 + nrm * 0.002), bm.verts.new(c - side * width * 0.5 + nrm * 0.002),
                bm.verts.new(c - side * width * 0.5 - nrm * 0.002), bm.verts.new(c + side * width * 0.5 - nrm * 0.002)]
        rings.append(ring)
    for r0, r1 in zip(rings, rings[1:]):
        for k in range(4):
            bm.faces.new((r0[k], r0[(k + 1) % 4], r1[(k + 1) % 4], r1[k]))


bm = bmesh.new()
buckle = H + UP * 0.10 + D * 0.15
for sx in (-1, 1):
    top = J["neck"] + X * (sx * 0.075) - D * 0.10 + UP * 0.02
    over = J["neck"] + X * (sx * 0.085) + D * 0.02 - UP * 0.02
    chest = J["chest"] + X * (sx * 0.075) + D * 0.16
    strap([top, over, lerp(over, chest, 0.5) + D * 0.06, chest, lerp(chest, buckle, 0.6) + D * 0.03, buckle + X * (sx * 0.02)],
          0.068, D, bm)
    hip = J["thigh_" + ("l" if sx < 0 else "r")] + X * (sx * 0.07) + V((0, 0.0, 0.07))
    strap([hip, lerp(hip, buckle, 0.5) + D * 0.04, buckle + X * (sx * 0.03)], 0.068, D, bm)
strap([V((0, 0.10, 0.03)), lerp(V((0, 0.10, 0.03)), buckle, 0.5) + D * 0.04, buckle - UP * 0.02], 0.05, D, bm)
belts = new_obj("belts", bm)
bm = bmesh.new()
loc, nrm, _, _ = suit_bvh.find_nearest(buckle)
bc = loc + nrm * 0.016
loft(bm, [(bc - nrm * 0.008, 0.04, 0.04), (bc + nrm * 0.008, 0.038, 0.038)], n=14, ref=X)
loft(bm, [(bc + nrm * 0.008, 0.012, 0.012), (bc + nrm * 0.016, 0.008, 0.008)], n=8, ref=X)
buckle_ob = new_obj("buckle", bm)

# ---------------------------------------------------------------- steering wheel
bm = bmesh.new()
pts = []
for i in range(32):
    a = 360.0 * i / 32
    p = rim_point(a)
    # flat bottom (D shape) between 150 and 210 degrees
    if 140 < a < 220:
        bottom = WC - W_UP * (WR * 0.86)
        p = p - W_UP * ((p - WC).dot(W_UP) - (bottom - WC).dot(W_UP)) * 1.0 if (p - WC).dot(W_UP) < (bottom - WC).dot(W_UP) else p
    pts.append((p, RIM_T, RIM_T * 1.15))
rings = []
n = 8
for i, (c, rx, ry) in enumerate(pts):
    t = pts[(i + 1) % len(pts)][0] - pts[i - 1][0]
    s, u = frame(t, W_N)
    rings.append([bm.verts.new(c + s * math.cos(2 * math.pi * k / n) * rx + u * math.sin(2 * math.pi * k / n) * ry) for k in range(n)])
for a_, b_ in zip(rings, rings[1:] + rings[:1]):
    for k in range(n):
        bm.faces.new((a_[k], a_[(k + 1) % n], b_[(k + 1) % n], b_[k]))
rim = new_obj("rim", bm)
bm = bmesh.new()
hub = WC + W_N * 0.03
loft(bm, [(hub - W_N * 0.015, 0.055, 0.045), (hub + W_N * 0.01, 0.058, 0.048), (hub + W_N * 0.02, 0.045, 0.036)], n=14, ref=X)
for ang in (-95, 95, 180):
    e = rim_point(ang)
    loft(bm, [(hub + (e - hub).normalized() * 0.04, 0.018, 0.006), (e - (e - WC).normalized() * 0.006, 0.014, 0.005)], n=6, ref=W_N)
loft(bm, [(hub - W_N * 0.015, 0.03, 0.03), (hub - W_N * 0.30, 0.032, 0.032)], n=10, ref=X)       # column into the dash
wheel_hub = new_obj("hub", bm)
bm = bmesh.new()          # the 12 o'clock marker
for i in range(5):
    pass
mk = []
for a in (-5, 0, 5):
    mk.append((rim_point(a), RIM_T * 1.08, RIM_T * 1.25))
loft(bm, mk, n=10, ref=W_N)
marker = new_obj("marker", bm)

# ---------------------------------------------------------------- bucket seat
bm = bmesh.new()
cush = []
for i, f in enumerate((-0.14, 0.0, 0.18, 0.34)):
    cush.append((V((0, f, -0.085 + 0.03 * max(0, f) / 0.34)), 0.21, 0.045))
loft(bm, cush, n=14, ref=X)
back = []
for h in (0.0, 0.20, 0.42, 0.62, 0.74):
    back.append((H + UP * h - D * 0.17 + V((0, -0.02, -0.05 if h == 0 else 0)), 0.23 - 0.05 * (h / 0.74), 0.045))
loft(bm, back, n=14, ref=X)
for sx in (-1, 1):       # bolsters
    loft(bm, [(H + UP * 0.05 - D * 0.10 + X * sx * 0.22, 0.045, 0.06), (H + UP * 0.40 - D * 0.10 + X * sx * 0.22, 0.04, 0.05),
              (H + UP * 0.60 - D * 0.12 + X * sx * 0.18, 0.035, 0.04)], n=10, ref=D)
    loft(bm, [(V((sx * 0.20, -0.05, -0.02)), 0.04, 0.045), (V((sx * 0.20, 0.30, 0.0)), 0.035, 0.04)], n=10, ref=Z)
seat = new_obj("seat", bm)


# ---------------------------------------------------------------- attributes
def set_attrs(ob, region_fn, fold_fn=None):
    me = ob.data
    if "Col" not in me.color_attributes:
        me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    col = me.color_attributes["Col"]
    me.color_attributes.active_color = col
    if "UVMap" not in me.uv_layers:
        me.uv_layers.new(name="UVMap")
    if "UV2" not in me.uv_layers:
        me.uv_layers.new(name="UV2")
    uv1 = me.uv_layers["UVMap"]; uv2 = me.uv_layers["UV2"]
    for poly in me.polygons:
        for li in poly.loop_indices:
            vi = me.loops[li].vertex_index
            co = me.vertices[vi].co
            r = region_fn(co, vi)
            f = fold_fn(co) if fold_fn else 0.0
            col.data[li].color = (r / 16.0 + 1.0 / 64.0, 1.0, f, 1.0)
            uv1.data[li].uv = (co.x + 0.5, co.z)
            uv2.data[li].uv = (co.y + 0.5, 0.0)


def nearest_part(co):
    best, bd = "torso", 1e9
    for name, (side, bvh) in source.items():
        loc, nrm, idx, dist = bvh.find_nearest(co)
        if loc is not None and dist < bd:
            best, bd = name, dist
    return best


part_of = [nearest_part(v.co) for v in suit.data.vertices]


def suit_region(co, vi):
    p = part_of[vi]
    if p.startswith("boot"):
        return BOOT
    if p == "neck":
        return COLLAR
    return SUIT


def fold_mask(co):
    f = 0.0
    for s in ("l", "r"):
        f = max(f, 1.0 - (co - J["forearm_" + s]).length / 0.09)
        f = max(f, 1.0 - (co - J["shin_" + s]).length / 0.11)
        f = max(f, 1.0 - (co - (J["thigh_" + s] + V((0, 0.05, 0.08)))).length / 0.12)
    f = max(f, 1.0 - abs((co - (H + UP * 0.12)).dot(UP)) / 0.07 if (co - H).dot(D) > 0.0 else 0.0)
    return max(0.0, min(1.0, f))


set_attrs(suit, suit_region, fold_mask)
for g in gloves:
    set_attrs(g, lambda co, vi: GLOVE)
set_attrs(hans, lambda co, vi: HANS)
set_attrs(helmet, lambda co, vi: SHELL)
set_attrs(helmet_bits, lambda co, vi: SHELL)
set_attrs(visor, lambda co, vi: VISOR)
set_attrs(belts, lambda co, vi: BELT)
set_attrs(buckle_ob, lambda co, vi: METAL)
set_attrs(rim, lambda co, vi: RIM)
set_attrs(wheel_hub, lambda co, vi: HUB)
set_attrs(marker, lambda co, vi: METAL + 0)
set_attrs(seat, lambda co, vi: SEAT)

# marker is a coloured band: its own region number 12 (shader: yellow)
col = marker.data.color_attributes["Col"]
for d in col.data:
    d.color = (12 / 16.0 + 1.0 / 64.0, 1.0, 0.0, 1.0)


def join(objs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.hide_set(False)
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    o = bpy.context.active_object
    o.name = name
    o.data.name = name
    return o


figure = join([suit] + gloves + [hans, helmet, helmet_bits, visor, belts, buckle_ob], "driver_lod0")
wheel = join([rim, wheel_hub, marker], "steering_rim")  # not "_wheel": Godot reads that as a vehicle wheel
for o in (figure, wheel, seat):
    for p in o.data.polygons:
        p.use_smooth = True

# cavity shading into green, only on the figure: a vertex whose neighbours rise in
# front of its normal sits in a crease (folds, under the belts, the helmet's lip).
# Smoothed twice over the edges. (Blender's dirty vertex colour operator does not run
# in background mode.)
bm = bmesh.new(); bm.from_mesh(figure.data)
bm.verts.ensure_lookup_table()
cav = [0.0] * len(bm.verts)
for v in bm.verts:
    acc, n = 0.0, 0
    for e in v.link_edges:
        o = e.other_vert(v)
        d = o.co - v.co
        if d.length > 1e-6:
            acc += max(0.0, v.normal.dot(d.normalized()))
            n += 1
    cav[v.index] = acc / n if n else 0.0
for _ in range(2):
    cav = [0.5 * cav[v.index] + 0.5 * (sum(cav[e.other_vert(v).index] for e in v.link_edges) / max(len(v.link_edges), 1))
           for v in bm.verts]
bm.free()
cd = figure.data.color_attributes["Col"].data
for poly in figure.data.polygons:
    for li in poly.loop_indices:
        vi = figure.data.loops[li].vertex_index
        c = cd[li].color
        cd[li].color = (c[0], max(0.35, 1.0 - cav[vi] * 2.2), c[2], 1.0)

# ---------------------------------------------------------------- armature
arm_data = bpy.data.armatures.new("driver_skeleton")
arm = bpy.data.objects.new("driver_rig", arm_data)
scene.collection.objects.link(arm)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.select_all(action="DESELECT"); arm.select_set(True)
bpy.ops.object.mode_set(mode="EDIT")
BONES = [  # name, head, tail, parent
    ("hips", J["hips"], J["spine"], None),
    ("spine", J["spine"], J["chest"], "hips"),
    ("chest", J["chest"], J["neck"], "spine"),
    ("neck", J["neck"], J["head"], "chest"),
    ("head", J["head"], J["head_end"], "neck"),
]
for s in ("l", "r"):
    BONES += [
        ("clavicle_" + s, J["clavicle_" + s], J["upper_arm_" + s], "chest"),
        ("upper_arm_" + s, J["upper_arm_" + s], J["forearm_" + s], "clavicle_" + s),
        ("forearm_" + s, J["forearm_" + s], J["hand_" + s], "upper_arm_" + s),
        ("hand_" + s, J["hand_" + s], J["hand_end_" + s], "forearm_" + s),
        ("thigh_" + s, J["thigh_" + s], J["shin_" + s], "hips"),
        ("shin_" + s, J["shin_" + s], J["foot_" + s], "thigh_" + s),
        ("foot_" + s, J["foot_" + s], J["toe_" + s], "shin_" + s),
    ]
eb = arm_data.edit_bones
for name, h, t, par in BONES:
    b = eb.new(name)
    b.head = h; b.tail = t
    b.roll = 0.0
    if par:
        b.parent = eb[par]
bpy.ops.object.mode_set(mode="OBJECT")

SEG = {name: (h.copy(), t.copy()) for name, h, t, par in BONES}


def seg_dist(p, a, b):
    ab = b - a
    t = max(0.0, min(1.0, (p - a).dot(ab) / max(ab.dot(ab), 1e-9)))
    return (a + ab * t - p).length


CAND = {
    "torso": ["hips", "spine", "chest", "neck", "clavicle_l", "clavicle_r", "thigh_l", "thigh_r"],
    "neck": ["neck", "head", "chest"],
    "arm_l": ["chest", "clavicle_l", "upper_arm_l", "forearm_l", "hand_l"],
    "arm_r": ["chest", "clavicle_r", "upper_arm_r", "forearm_r", "hand_r"],
    "leg_l": ["hips", "thigh_l", "shin_l", "foot_l"],
    "leg_r": ["hips", "thigh_r", "shin_r", "foot_r"],
    "boot_l": ["shin_l", "foot_l"],
    "boot_r": ["shin_r", "foot_r"],
}


def weights_for(co, cands, sharp=4.0):
    ds = [(seg_dist(co, *SEG[b]), b) for b in cands]
    ds.sort()
    ds = ds[:3]
    ws = [(1.0 / (d ** sharp + 1e-9), b) for d, b in ds]
    tot = sum(w for w, b in ws)
    return [(w / tot, b) for w, b in ws if w / tot > 0.02]


def weight_mesh(ob, kind_fn):
    for name, *_ in BONES:
        if name not in ob.vertex_groups:
            ob.vertex_groups.new(name=name)
    for v in ob.data.vertices:
        kind = kind_fn(v)
        if isinstance(kind, str) and kind in SEG:
            ws = [(1.0, kind)]
        else:
            ws = weights_for(v.co, kind)
        tot = sum(w for w, b in ws)
        for w, b in ws:
            ob.vertex_groups[b].add([v.index], w / tot, "REPLACE")


reg_layer = figure.data.color_attributes["Col"]
vreg = {}
for poly in figure.data.polygons:
    for li in poly.loop_indices:
        vreg[figure.data.loops[li].vertex_index] = int(round((reg_layer.data[li].color[0] - 1 / 64.0) * 16))

fig_src = dict(source)


def figure_kind(v):
    r = vreg.get(v.index, SUIT)
    co = v.co
    if r in (SHELL, VISOR):
        return "head"
    if r == GLOVE:
        return ["forearm_l", "hand_l"] if co.x < 0 else ["forearm_r", "hand_r"]
    if r == HANS:
        return ["chest", "neck"]
    if r in (BELT, METAL):
        return ["chest", "spine", "hips", "clavicle_l", "clavicle_r"]
    name = nearest_part(co)
    return CAND.get(name, CAND["torso"])


weight_mesh(figure, figure_kind)
mod = figure.modifiers.new("Armature", "ARMATURE"); mod.object = arm
figure.parent = arm

# ---------------------------------------------------------------- levels of detail
def lod_copy(src, name, target_tris, skinned):
    bpy.ops.object.select_all(action="DESELECT")
    src.select_set(True)
    bpy.context.view_layer.objects.active = src
    bpy.ops.object.duplicate()
    o = bpy.context.active_object
    o.name = name; o.data.name = name
    for md in list(o.modifiers):
        if md.type == "ARMATURE":
            o.modifiers.remove(md)
    tris = sum(len(p.vertices) - 2 for p in o.data.polygons)
    d = o.modifiers.new("dec", "DECIMATE"); d.ratio = min(1.0, target_tris / tris)
    d.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier="dec")
    if skinned:
        md = o.modifiers.new("Armature", "ARMATURE"); md.object = arm
        o.parent = arm
    else:
        o.parent = None
        o.vertex_groups.clear()
    return o


lod1 = lod_copy(figure, "driver_lod1", 1500, True)
lod2 = lod_copy(figure, "driver_lod2", 360, False)


def tri_count(o):
    return sum(len(p.vertices) - 2 for p in o.data.polygons)


# one material (the game swaps in driver/driver.gdshader)
mat = bpy.data.materials.new("driver")
for o in (figure, lod1, lod2, wheel, seat):
    o.data.materials.clear()
    o.data.materials.append(mat)
    o.data.color_attributes.active_color = o.data.color_attributes["Col"]

# drop the source parts
for name, side, ob in parts:
    bpy.data.objects.remove(ob, do_unlink=True)

out_glb = os.path.join(OUT, "driver.glb")
kw = dict(filepath=out_glb, export_format="GLB", use_selection=False, export_yup=True, export_skins=True,
          export_animations=False, export_apply=False, export_texcoords=True, export_normals=True)
try:
    bpy.ops.export_scene.gltf(export_vertex_color="ACTIVE", **kw)
except TypeError:
    bpy.ops.export_scene.gltf(export_colors=True, **kw)


def g(v):   # Blender to Godot space
    return [round(v.x, 4), round(v.z, 4), round(-v.y, 4)]


rig = {
    "note": "Key points of the driver in Godot space (metres, nose -Z, origin at the hip point), written by art_src/driver/make_driver.py.",
    "wheel_centre": g(WC), "wheel_up": g(W_UP), "wheel_axis": g(W_N), "rim_radius": WR,
    "grip_l": g(GRIP["l"]), "grip_r": g(GRIP["r"]), "helmet_centre": g(HC), "helmet_radius": 0.16,
    "joints": {k: g(v) for k, v in J.items()},
    "triangles": {"driver_lod0": tri_count(figure), "driver_lod1": tri_count(lod1), "driver_lod2": tri_count(lod2),
                  "steering_wheel": tri_count(wheel), "seat": tri_count(seat)},
}
with open(os.path.join(OUT, "driver_rig.json"), "w") as f:
    json.dump(rig, f, indent=1)
print("[driver] wrote", out_glb, rig["triangles"])
