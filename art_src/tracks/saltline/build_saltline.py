"""Builds Saltline Causeway in Blender and exports it for Godot.

blender -b --factory-startup --python build_saltline.py -- [high|low|both]

Writes G/tracks/saltline/track.glb (desktop, "high") and track_low.glb
(phones, "low"). place.json (sun, sky, turbines) belongs to the lighting
builder now: this script only checks that its turbine list still matches. Everything is generated from layout.py
(the lap) and palette.py (prop colours); nothing is hand placed in a .blend.

Naming follows DESIGN.md section 9:
  - collision meshes end in -colonly; their names start with the surface:
    road_asphalt (between the edge lines), road_shoulder (kerbs and
    shoulders), road_runoff (paved run off), gravel_trap, wall_barrier
  - visual meshes are split per sector: sNN_<part>[_near]; "_near" parts are
    small props that may be culled by distance
  - empties spawn_00..11, gate_00.., cam_00..; edge loops line_centre and
    line_race; turbine_rotor_NN spin about their local Z in Godot
Vertex colour (COLOR_0): r = baked sun visibility, g = ambient occlusion,
b = road: racing line offset (0.5 + metres / 20); walls: paint zone
(zone + 0.5) / 8; props: surface kind (FLAG_*); road decals: strength; pools:
tint; a = 1.
Map coordinates: x east, y north, z up (= Blender). Godot gets (x, z, -y).
"""
import bpy, bmesh, os, sys, math, json, random
from mathutils import Vector, Matrix, kdtree
from mathutils.bvhtree import BVHTree
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import layout, palette

ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
OUT = os.path.join(ROOT, "games", "unleashed", "tracks", "saltline")
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else ["both"]
VARIANTS = ["high", "low"] if ("both" in ARGS or not ARGS) else ARGS

SUN_AZ = math.radians(layout.SUN_AZIMUTH)
SUN_EL = math.radians(layout.SUN_ELEVATION)
SUN = Vector((math.cos(SUN_EL) * math.cos(SUN_AZ), math.cos(SUN_EL) * math.sin(SUN_AZ), math.sin(SUN_EL)))
SUN_H = Vector((math.cos(SUN_AZ), math.sin(SUN_AZ), 0.0))
N_SECTORS = 10
WALL_T = 0.62      # barrier thickness at the base
WALL_H = 1.1       # visible barrier height
COL_H = 2.2        # collision wall height above the surface
KERB_W = 1.2

LAP = layout.Lap()
N = LAP.n
L = LAP.length
import shortcuts   # the hidden shortcuts (shortcuts.py, SHORTCUTS.md)
SELF = sys.modules[__name__]
HI = True
SEG = 12


# --------------------------------------------------------------------------
# Mesh builder
# --------------------------------------------------------------------------
class MB:
    def __init__(self, name, mat, bake=True, smooth=False):
        self.name, self.mat, self.bake, self.smooth = name, mat, bake, smooth
        self.v, self.f, self.uv, self.sm = [], [], [], []
        self.extra = {}   # vertex index -> b channel value
        self.flags = []   # per vertex: the b channel for flagged builders
        self.flag = 0.0
        self.use_flags = False

    def vert(self, p):
        self.v.append((p[0], p[1], p[2]))
        self.flags.append(self.flag)
        return len(self.v) - 1

    def face(self, idx, uvs, smooth=None):
        self.f.append(tuple(idx))
        self.uv.extend(uvs)
        self.sm.append(self.smooth if smooth is None else smooth)

    def poly(self, pts, uvs, smooth=None):
        self.face([self.vert(p) for p in pts], uvs, smooth)


BUILDERS = {}
# props surface kinds (COLOR.b), read by props.gdshader
FLAG_CLAD = 0.15      # sheet cladding: panel seams every 1 m, rain streaks
FLAG_BLOCK = 0.30     # block wall: courses 0.2 x 0.4 m
FLAG_ROLLER = 0.45    # roller door: horizontal ribs every 0.1 m
FLAG_LOUVRE = 0.60    # louvres: slats every 0.15 m
FLAG_GLAZING = 0.75   # glazing: mullions every 1.5 m, transoms at 2.4 m


class flagged:
    """with flagged(builder, FLAG_X): faces made inside get that kind."""
    def __init__(self, b, f):
        self.b, self.f = b, f

    def __enter__(self):
        self.old = self.b.flag
        self.b.flag = self.f
        self.b.use_flags = True

    def __exit__(self, *a):
        self.b.flag = self.old


def mb(name, mat, bake=True, smooth=False):
    if name not in BUILDERS:
        BUILDERS[name] = MB(name, mat, bake, smooth)
    return BUILDERS[name]


def sector_of_index(i):
    return min(N_SECTORS - 1, int((i % N) * N_SECTORS / N))


KD = kdtree.KDTree(N)
for _i, _p in enumerate(LAP.xy):
    KD.insert((_p[0], _p[1], 0.0), _i)
KD.balance()


def nearest(x, y):
    co, i, d = KD.find((x, y, 0.0))
    return i, d


def sector_at(x, y):
    return sector_of_index(nearest(x, y)[0])


def S(name, frac=0.0):
    return LAP.sec(name, frac)


def I(s):
    return LAP.index(s)


# --------------------------------------------------------------------------
# Frames and primitives
# --------------------------------------------------------------------------
def frame_at(i, lateral=0.0, lift=0.0, level=True):
    """Matrix: local x forward along the lap, y left, z up, origin on the
    surface at lateral metres left of the centre line."""
    (x, y), (tx, ty), (lx, ly) = LAP.xy[i], LAP.tangent[i], LAP.left[i]
    p = LAP.point(i, lateral, lift)
    fwd = Vector((tx, ty, 0)); left = Vector((lx, ly, 0)); up = Vector((0, 0, 1))
    m = Matrix.Identity(4)
    for r in range(3):
        m[r][0], m[r][1], m[r][2], m[r][3] = fwd[r], left[r], up[r], p[r]
    return m


def world_frame(x, y, z, yaw):
    m = Matrix.Rotation(yaw, 4, "Z")
    m.translation = (x, y, z)
    return m


def tr(M, p):
    return M @ Vector(p)


def box(b, M, x0, x1, y0, y1, z0, z1, sw, top_sw=None):
    uv = palette.uv(sw)
    tu = palette.uv(top_sw) if top_sw else uv
    c = [tr(M, (x, y, z)) for z in (z0, z1) for y in (y0, y1) for x in (x0, x1)]
    # c index: z*4 + y*2 + x
    faces = [((0, 2, 3, 1), uv), ((4, 5, 7, 6), tu), ((0, 1, 5, 4), uv), ((2, 6, 7, 3), uv),
             ((0, 4, 6, 2), uv), ((1, 3, 7, 5), uv)]
    for idx, u in faces:
        b.poly([c[k] for k in idx], [u] * 4, False)


def cyl(b, M, cx, cy, z0, z1, r0, r1, sw, seg=None, caps=True, smooth=True, top_sw=None):
    seg = seg or SEG
    uv = palette.uv(sw)
    ring0, ring1 = [], []
    for k in range(seg):
        a = 2 * math.pi * k / seg
        ring0.append(tr(M, (cx + math.cos(a) * r0, cy + math.sin(a) * r0, z0)))
        ring1.append(tr(M, (cx + math.cos(a) * r1, cy + math.sin(a) * r1, z1)))
    for k in range(seg):
        k2 = (k + 1) % seg
        b.poly([ring0[k], ring0[k2], ring1[k2], ring1[k]], [uv] * 4, smooth)
    if caps:
        if r1 > 0.001:
            b.poly(ring1, [palette.uv(top_sw or sw)] * seg, False)
        if r0 > 0.001:
            b.poly(list(reversed(ring0)), [uv] * seg, False)


def lathe(b, M, cx, cy, profile, sw, seg=None):
    """profile: list of (radius, z) from bottom to top."""
    seg = seg or SEG
    uv = palette.uv(sw)
    rings = []
    for r, z in profile:
        rings.append([tr(M, (cx + math.cos(2 * math.pi * k / seg) * r, cy + math.sin(2 * math.pi * k / seg) * r, z))
                      for k in range(seg)])
    for a, c in zip(rings[:-1], rings[1:]):
        for k in range(seg):
            k2 = (k + 1) % seg
            b.poly([a[k], a[k2], c[k2], c[k]], [uv] * 4, True)


def beam(b, p0, p1, w, h, sw, up=Vector((0, 0, 1))):
    """A box beam between two world points."""
    p0, p1 = Vector(p0), Vector(p1)
    d = (p1 - p0)
    ln = d.length
    f = d / ln
    s = up.cross(f)
    if s.length < 1e-4:
        s = Vector((1, 0, 0)).cross(f)
    s.normalize()
    u = f.cross(s)
    m = Matrix.Identity(4)
    for r in range(3):
        m[r][0], m[r][1], m[r][2], m[r][3] = f[r], s[r], u[r], p0[r]
    box(b, m, 0, ln, -w / 2, w / 2, -h / 2, h / 2, sw)


def tube(b, p0, p1, r, sw, seg=8):
    p0, p1 = Vector(p0), Vector(p1)
    d = p1 - p0
    f = d.normalized()
    s = Vector((0, 0, 1)).cross(f)
    if s.length < 1e-4:
        s = Vector((1, 0, 0)).cross(f)
    s.normalize(); u = f.cross(s)
    m = Matrix.Identity(4)
    for rr in range(3):
        m[rr][0], m[rr][1], m[rr][2], m[rr][3] = s[rr], u[rr], f[rr], p0[rr]
    cyl(b, m, 0, 0, 0, d.length, r, r, sw, seg, caps=False)


def sign_quad(b, M, x0, x1, z0, z1, y, rect, flip=False):
    """A sign face in the local xz plane at y, facing +y (or -y if flip).
    rect = (u0, v0, u1, v1) in atlas pixels (2048, origin top left)."""
    u0, v0, u1, v1 = [c / 2048.0 for c in rect]
    # Blender UV: v up
    a, bb, c, d = (u0, 1 - v1), (u1, 1 - v1), (u1, 1 - v0), (u0, 1 - v0)
    p = [tr(M, (x0, y, z0)), tr(M, (x1, y, z0)), tr(M, (x1, y, z1)), tr(M, (x0, y, z1))]
    if not flip:
        b.poly([p[1], p[0], p[3], p[2]], [a, bb, c, d], False)
    else:
        b.poly(p, [a, bb, c, d], False)


BRAND_RATIO = 1020.0 / 120.0   # width / height of a banner cell: every banner keeps it (no stretched text)


def brand_rect(k):
    col, row = k % 2, k // 2
    return (col * 1024 + 2, row * 128 + 4, col * 1024 + 1022, row * 128 + 124)


def tile_rect(k, aspect=1.0):
    """A square tile, or its middle band at width / height = aspect."""
    col, row = k % 8, k // 8
    h = 248.0 / aspect
    cy = 1024 + row * 256 + 128
    return (col * 256 + 4, cy - h / 2, col * 256 + 252, cy + h / 2)


TILE = {"150": 0, "100": 1, "50": 2, ">>>": 3, "<<<": 4, "PIT": 5, "S1": 16, "SALTLINE": 19, "TC": 20,
        "GRID": 21, "black": 22, "white": 23, "EXIT": 24, "OFFICE": 25, "MEDICAL": 26, "DANGER": 27,
        "KEEP CLEAR": 28, "SALT STORE": 29, "RACE CONTROL": 30, "GATE 2": 31}


def marshal_tile(n):
    return 6 + (n - 1)


# --------------------------------------------------------------------------
# Terrain height
# --------------------------------------------------------------------------
ISLAND = Vector(((LAP.xy[I(S("T2 Saltbowl", 0.0))][0] + LAP.xy[I(S("T2 Saltbowl", 1.0))][0]) / 2,
                 (LAP.xy[I(S("T2 Saltbowl", 0.0))][1] + LAP.xy[I(S("T2 Saltbowl", 1.0))][1]) / 2, 0))
CREST = LAP.xy[I(S("Pan Crest", 0.52))]
CREST_T = LAP.tangent[I(S("Pan Crest", 0.52))]


def smoothstep(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def land_sd(x, y):
    """Signed distance into land (positive = land)."""
    d_west = 70.0 - x
    d_south = 165.0 - y
    d_isl = 235.0 - math.hypot(x - ISLAND.x, y - ISLAND.y)
    return max(d_west, d_south, d_isl)


def h_base(x, y):
    d = land_sd(x, y)
    h = -2.6 + 3.1 * smoothstep(-45.0, 25.0, d)  # land at 0.5, lagoon floor -2.6
    # slow rise to the far hills (west and south)
    far = max(0.0, -x - 500.0) * 0.03 + max(0.0, -y - 450.0) * 0.03
    h += min(60.0, far)
    # island dune plateau
    r = math.hypot(x - ISLAND.x, y - ISLAND.y)
    h += 2.2 * smoothstep(200.0, 90.0, r)
    # Pan Crest: the spoil ridge the road climbs over (ridge runs across the road)
    dx, dy = x - CREST[0], y - CREST[1]
    along = dx * CREST_T[0] + dy * CREST_T[1]          # along the road
    across = -dx * CREST_T[1] + dy * CREST_T[0]       # along the ridge
    h += 8.6 * math.exp(-(along / 55.0) ** 2) * math.exp(-(across / 260.0) ** 2)
    # evaporation ponds sit in shallow pans
    for (px, py, pw, ph, rot, z) in PONDS:
        ddx, ddy = x - px, y - py
        lx = ddx * math.cos(rot) + ddy * math.sin(rot)
        ly = -ddx * math.sin(rot) + ddy * math.cos(rot)
        if abs(lx) < pw / 2 + 26 and abs(ly) < ph / 2 + 26:
            k = smoothstep(26.0, 8.0, max(abs(lx) - pw / 2, abs(ly) - ph / 2, 0.0))
            h = h + (min(h, z - 0.35) - h) * k
    return h


# --------------------------------------------------------------------------
# Racing line (elastic band, minimum curvature)
# --------------------------------------------------------------------------
def racing_line():
    c = np.array(LAP.xy)
    nrm = np.array(LAP.left)
    lim = np.array(LAP.width) * 0.5 - 1.3
    off = np.zeros(N)
    for k in (40, 24, 14, 8, 4, 2):
        for _ in range(160):
            p = c + nrm * off[:, None]
            mid = (np.roll(p, k, 0) + np.roll(p, -k, 0)) * 0.5
            target = np.sum((mid - c) * nrm, 1)
            off = np.clip(off + (target - off) * 0.5, -lim, lim)
    # smooth
    for _ in range(20):
        off = np.clip((np.roll(off, 1) + np.roll(off, -1) + 2 * off) / 4, -lim, lim)
    return off


RACE = racing_line()
VIS = []


# --------------------------------------------------------------------------
# The track surface
# --------------------------------------------------------------------------
def kerb_mask():
    k = np.abs(np.array(LAP.kappa_smooth))
    m = (k > 1.0 / 260.0).astype(float)
    # extend kerbs a bit on exit and smooth the ends into ramps
    m = np.maximum(m, np.roll(m, 6))
    out = m.copy()
    for _ in range(3):
        out = (np.roll(out, 1) + np.roll(out, -1) + out) / 3
    return np.clip(out * 1.4, 0, 1)


KERB = kerb_mask()


def gravel_side(i, side):
    r = LAP.runoff_l[i] if side > 0 else LAP.runoff_r[i]
    return r > 6.5


def vis_pairs():
    """Sample pairs for the visual track strips. Desktop: every sample (2 m).
    Phones: up to three samples (6 m) per quad where the road is straight,
    flat, unbanked, without kerbs and with a steady width and wall line, so
    a chord is never more than a few millimetres off. Collision is always at
    full resolution, in both variants."""
    if HI:
        return [(i, (i + 1) % N) for i in range(N)]
    k = np.abs(np.array(LAP.kappa_smooth))

    def lin_ok(i, c):
        for arr in (LAP.h, LAP.width, LAP.bank):
            a0, a1 = arr[i % N], arr[(i + c) % N]
            for t in range(1, c):
                if abs(arr[(i + t) % N] - (a0 + (a1 - a0) * t / c)) > 0.012:
                    return False
        for side in (1, -1):
            a0, a1 = LAP.wall_offset(i % N, side), LAP.wall_offset((i + c) % N, side)
            for t in range(1, c):
                if abs(LAP.wall_offset((i + t) % N, side) - (a0 + (a1 - a0) * t / c)) > 0.03:
                    return False
        return True
    out = []
    i = 0
    while i < N:
        st = 1
        for c in (3, 2):
            if i + c > N:
                continue
            if all(k[(i + t) % N] < 1 / 900.0 and KERB[(i + t) % N] < 0.01 for t in range(c + 1)) and lin_ok(i, c):
                st = c
                break
        out.append((i, (i + st) % N))
        i += st
    return out


def build_track():
    col_asph = mb("road_asphalt-colonly", "road_asphalt", bake=False, smooth=True)
    col_sh = mb("road_shoulder-colonly", "road_shoulder", bake=False, smooth=True)
    col_ro = mb("road_runoff-colonly", "road_runoff", bake=False, smooth=True)
    col_gr = mb("gravel_trap-colonly", "gravel_trap", bake=False, smooth=True)
    col_wall = mb("wall_barrier-colonly", "wall_barrier", bake=False)

    def pt(i, lat, lift=0.0):
        return LAP.point(i, lat, lift)

    asph_lats = [-1.0, -2 / 3, -1 / 3, 0.0, 1 / 3, 2 / 3, 1.0] if HI else [-1.0, -0.5, 0.0, 0.5, 1.0]
    col_lats = [-1.0, -2 / 3, -1 / 3, 0.0, 1 / 3, 2 / 3, 1.0]
    # kerb profile across its 1.2 m: (fraction across, lift as a share of 0.05 m)
    if HI:
        kprof = [(0.0, 0.0), (0.05, 0.55), (0.14, 0.92), (0.3, 1.0), (0.72, 0.9), (0.9, 0.45), (1.0, 0.0)]
    else:
        kprof = [(0.0, 0.0), (0.14, 0.9), (0.72, 0.9), (1.0, 0.0)]
    KH = 0.05

    def segment(i, j, visual, collide):
        sec = sector_of_index(i)
        sv0 = i * LAP.step
        sv1 = sv0 + ((j - i) % N) * LAP.step
        wi, wj = LAP.width[i] * 0.5, LAP.width[j] * 0.5
        if visual:
            road = mb("s%02d_road" % sec, "road_asphalt", smooth=True)
            for a, c in zip(asph_lats[:-1], asph_lats[1:]):
                q = [pt(i, a * wi), pt(j, a * wj), pt(j, c * wj), pt(i, c * wi)]
                road.poly(q, [(a * wi, sv0), (a * wj, sv1), (c * wj, sv1), (c * wi, sv0)])
        if collide:
            for a, c in zip(col_lats[:-1], col_lats[1:]):
                q = [pt(i, a * wi), pt(j, a * wj), pt(j, c * wj), pt(i, c * wi)]
                col_asph.poly(q, [(a * wi, sv0), (a * wj, sv1), (c * wj, sv1), (c * wi, sv0)])
        for side in (1, -1):
            mk_i, mk_j = KERB[i], KERB[j]
            kerb = max(mk_i, mk_j) > 0.02
            if visual:
                prof = kprof if kerb else [(0.0, 0.0), (0.5, 0.0), (1.0, 0.0)]
                target = mb("s%02d_kerb" % sec, "road_kerb", smooth=True) if kerb else mb("s%02d_road" % sec, "road_asphalt", smooth=True)
                for k in range(len(prof) - 1):
                    (fa, la), (fb, lb) = prof[k], prof[k + 1]
                    q = [pt(i, side * (wi + fa * KERB_W), la * KH * mk_i), pt(j, side * (wj + fa * KERB_W), la * KH * mk_j),
                         pt(j, side * (wj + fb * KERB_W), lb * KH * mk_j), pt(i, side * (wi + fb * KERB_W), lb * KH * mk_i)]
                    if kerb:
                        uvs = [(fa, sv0), (fa, sv1), (fb, sv1), (fb, sv0)]
                    else:
                        uvs = [(side * (wi + fa * KERB_W), sv0), (side * (wj + fa * KERB_W), sv1),
                               (side * (wj + fb * KERB_W), sv1), (side * (wi + fb * KERB_W), sv0)]
                    if side < 0:
                        q = q[::-1]; uvs = uvs[::-1]
                    target.poly(q, uvs)
            if collide:
                lats_i = [wi, wi + KERB_W * 0.5, wi + KERB_W]
                lats_j = [wj, wj + KERB_W * 0.5, wj + KERB_W]
                lifts_i = [0.0, KH * mk_i, 0.025 * mk_i]
                lifts_j = [0.0, KH * mk_j, 0.025 * mk_j]
                for k in range(2):
                    q = [pt(i, side * lats_i[k], lifts_i[k]), pt(j, side * lats_j[k], lifts_j[k]),
                         pt(j, side * lats_j[k + 1], lifts_j[k + 1]), pt(i, side * lats_i[k + 1], lifts_i[k + 1])]
                    if side < 0:
                        q = q[::-1]
                    col_sh.poly(q, [(0, 0)] * 4)
            # run off: from the kerb edge to the wall face
            wo_i, wo_j = LAP.wall_offset(i, side), LAP.wall_offset(j, side)
            e_i, e_j = wi + KERB_W, wj + KERB_W
            mid_i, mid_j = (e_i + wo_i) / 2, (e_j + wo_j) / 2
            grav = gravel_side(i, side)
            sink = -0.06 if grav else 0.0
            for (a0, a1), (b0, b1), (l0, l1) in (((e_i, mid_i), (e_j, mid_j), (0.0, sink)),
                                                ((mid_i, wo_i), (mid_j, wo_j), (sink, sink))):
                q = [pt(i, side * a0, l0), pt(j, side * b0, l0), pt(j, side * b1, l1), pt(i, side * a1, l1)]
                uvs = [(side * a0, sv0), (side * b0, sv1), (side * b1, sv1), (side * a1, sv0)]
                if side < 0:
                    q = q[::-1]; uvs = uvs[::-1]
                if visual:
                    surf = mb("s%02d_gravel" % sec, "gravel_trap", smooth=True) if grav else \
                        mb("s%02d_runoff" % sec, "road_runoff", smooth=True)
                    surf.poly(q, uvs)
                if collide:
                    (col_gr if grav else col_ro).poly(q, uvs)
            build_wall_segment(i, j, side, sec, col_wall, visual, collide)

    for i in range(N):
        segment(i, (i + 1) % N, False, True)
    for i, j in VIS:
        segment(i, j, True, False)
    build_verge()
    build_bridge()


def wall_zone(i, side):
    """Barrier paint scheme, painted per 4 m precast unit by wall.gdshader:
    0 bare and limewashed concrete, 1 pit wall navy and white, 2 corner red
    and white; 3 = unpainted top and back."""
    s = i * LAP.step
    if abs(LAP.kappa_smooth[i]) > 1 / 200.0:
        return 2
    if LAP.in_span(s, LAP.pit):
        return 1
    return 0


def build_wall_segment(i, j, side, sec, col_wall, visual=True, collide=True):
    """Precast barrier: UV = (metres along the lap, metres up the profile),
    COLOR.b = the paint swatch's palette index / 255 (wall.gdshader).
    None where a hidden shortcut passes through the barrier line."""
    if any(shortcuts.is_open(k, side) for k in range(i, i + ((j - i) % N) + 1)):
        return
    wo_i, wo_j = LAP.wall_offset(i, side), LAP.wall_offset(j, side)
    # jersey profile: (lateral from face, height)
    if HI:
        prof = [(0.0, -0.15), (0.0, 0.08), (0.08, 0.3), (0.2, WALL_H), (0.42, WALL_H), (0.54, 0.3), (WALL_T, 0.08), (WALL_T, -0.4)]
    else:
        prof = [(0.0, -0.15), (0.06, 0.3), (0.2, WALL_H), (0.42, WALL_H), (WALL_T, -0.4)]
    base_i, base_j = LAP.point(i, side * wo_i)[2], LAP.point(j, side * wo_j)[2]
    (lxi, lyi), (lxj, lyj) = LAP.left[i], LAP.left[j]
    (xi, yi), (xj, yj) = LAP.xy[i], LAP.xy[j]
    sv0 = i * LAP.step
    sv1 = sv0 + ((j - i) % N) * LAP.step

    def P(x, y, lx, ly, off, base, lat, z):
        o = side * (off + lat)
        return (x + lx * o, y + ly * o, base + z)
    if visual:
        wb = mb("s%02d_wall" % sec, "wall_concrete")
        top_k = 3 if HI else 2
        zone = wall_zone(i, side)
        for k in range(len(prof) - 1):
            a, c = prof[k], prof[k + 1]
            q = [P(xi, yi, lxi, lyi, wo_i, base_i, a[0], a[1]), P(xj, yj, lxj, lyj, wo_j, base_j, a[0], a[1]),
                 P(xj, yj, lxj, lyj, wo_j, base_j, c[0], c[1]), P(xi, yi, lxi, lyi, wo_i, base_i, c[0], c[1])]
            # v runs up the face and on over the top and down the back, so the
            # concrete grain is never stretched
            va = sum(math.hypot(prof[m + 1][0] - prof[m][0], prof[m + 1][1] - prof[m][1]) for m in range(k))
            vc = va + math.hypot(c[0] - a[0], c[1] - a[1])
            uvs = [(sv0, va), (sv1, va), (sv1, vc), (sv0, vc)]
            if side > 0:
                q = q[::-1]; uvs = uvs[::-1]
            wb.flag = ((zone if k < top_k else 3) + 0.5) / 8.0
            wb.use_flags = True
            wb.poly(q, uvs, False)
    if collide:
        cp = [(-0.05, -1.0), (-0.05, COL_H), (WALL_T + 0.3, COL_H), (WALL_T + 0.3, -1.0)]
        for k in range(4):
            a, c = cp[k], cp[(k + 1) % 4]
            q = [P(xi, yi, lxi, lyi, wo_i, base_i, a[0], a[1]), P(xj, yj, lxj, lyj, wo_j, base_j, a[0], a[1]),
                 P(xj, yj, lxj, lyj, wo_j, base_j, c[0], c[1]), P(xi, yi, lxi, lyi, wo_i, base_i, c[0], c[1])]
            if side < 0:
                q = q[::-1]
            col_wall.poly(q, [(0, 0)] * 4)


def build_verge():
    """Ground beyond the walls: embankments down to the terrain or lagoon."""
    for side in (1, -1):
        prev = None
        idx = [p_[0] for p_ in VIS] + [0]
        for ii in idx:
            s = ii * LAP.step
            if LAP.in_span(s, LAP.bridge):
                prev = None
                continue
            wo = LAP.wall_offset(ii, side) + WALL_T
            base = LAP.point(ii, side * wo)[2]
            (x, y), (lx, ly) = LAP.xy[ii], LAP.left[ii]
            far_x, far_y = x + lx * side * (wo + 12), y + ly * side * (wo + 12)
            hb = h_base(far_x, far_y)
            dh = base - hb
            D = max(6.0, min(40.0, abs(dh) * 2.4 + 5.0))
            pts = []
            for lat, z in ((0.0, base - 0.4), (0.0, base), (1.4, base - 0.03), (D * 0.45, None), (D, None)):
                o = side * (wo + lat)
                px, py = x + lx * o, y + ly * o
                if z is None:
                    t = lat / D
                    hh = h_base(px, py) - 0.45
                    z = base + (hh - base) * (t * t * (3 - 2 * t) if lat < D else 1.0)
                pts.append((px, py, z))
            if shortcuts.verge_blocked(pts) or (prev is not None and shortcuts.verge_blocked(prev)):
                prev = None
                continue
            if prev is not None:
                sec = sector_of_index(ii)
                vb = mb("s%02d_verge" % sec, "ground_salt", smooth=True)
                for k in range(len(pts) - 1):
                    q = [prev[k], pts[k], pts[k + 1], prev[k + 1]]
                    if side < 0:
                        q = q[::-1]
                    vb.poly(q, [(p[0] / 8.0, p[1] / 8.0) for p in q])
            prev = pts


def build_bridge():
    """The channel bridge in the middle of the causeway: deck edges, soffit,
    piers, and lamp standards."""
    b0, b1 = LAP.bridge
    i0, i1 = I(b0), I(b1)
    idx = list(range(i0, i1 + 1)) if i1 > i0 else list(range(i0, N)) + list(range(0, i1 + 1))
    deck_depth = 1.7
    for a, c in zip(idx[:-1], idx[1:]):
        sec = sector_of_index(a)
        bb = mb("s%02d_bridge" % sec, "props")
        for side in (1, -1):
            wa = LAP.wall_offset(a, side) + WALL_T + 0.4
            wc = LAP.wall_offset(c, side) + WALL_T + 0.4
            pa, pc = LAP.point(a, side * wa), LAP.point(c, side * wc)
            pa2 = (pa[0], pa[1], pa[2] - deck_depth); pc2 = (pc[0], pc[1], pc[2] - deck_depth)
            # deck top strip from wall back to edge
            wa0 = LAP.wall_offset(a, side) + WALL_T; wc0 = LAP.wall_offset(c, side) + WALL_T
            qa0, qc0 = LAP.point(a, side * wa0), LAP.point(c, side * wc0)
            q = [qa0, qc0, pc, pa] if side < 0 else [pa, pc, qc0, qa0]
            bb.poly(q, [palette.uv("concrete")] * 4, False)
            q = [pa, pc, pc2, pa2] if side < 0 else [pa2, pc2, pc, pa]
            bb.poly(q, [palette.uv("offwhite")] * 4, False)
        # soffit
        la = LAP.wall_offset(a, 1) + WALL_T + 0.4; lc = LAP.wall_offset(c, 1) + WALL_T + 0.4
        ra = LAP.wall_offset(a, -1) + WALL_T + 0.4; rc = LAP.wall_offset(c, -1) + WALL_T + 0.4
        A = LAP.point(a, la); C = LAP.point(c, lc); Bq = LAP.point(a, -ra); D = LAP.point(c, -rc)
        q = [(A[0], A[1], A[2] - deck_depth), (C[0], C[1], C[2] - deck_depth),
             (D[0], D[1], D[2] - deck_depth), (Bq[0], Bq[1], Bq[2] - deck_depth)]
        bb.poly(q, [palette.uv("concrete_dark")] * 4, False)
    # piers every 30 m
    span = (b1 - b0) % L
    k = 0
    while k * 30.0 <= span:
        i = I(b0 + k * 30.0)
        sec = sector_of_index(i)
        bb = mb("s%02d_bridge" % sec, "props")
        M = frame_at(i, 0.0)
        top = LAP.h[i] - deck_depth
        z0 = M.translation.z
        for lat in (-6.0, 6.0):
            cyl(bb, M, 0, lat, -4.0 - z0 + 0.0, top - z0, 1.1, 0.95, "concrete", seg=10 if HI else 8)
        wl = LAP.wall_offset(i, 1) + 1.0; wr = LAP.wall_offset(i, -1) + 1.0
        box(bb, M, -1.0, 1.0, -wr, wl, top - z0 - 1.0, top - z0, "concrete")
        k += 1


# --------------------------------------------------------------------------
# Paint: lines, start line, grid boxes; tyre marks
# --------------------------------------------------------------------------
def paint_strip(b, i, j, lat0, lat1, lift=0.012, v0=0.0, v1=1.0, lat0j=None, lat1j=None):
    lat0j = lat0 if lat0j is None else lat0j
    lat1j = lat1 if lat1j is None else lat1j
    q = [LAP.point(i, lat0, lift), LAP.point(j, lat0j, lift), LAP.point(j, lat1j, lift), LAP.point(i, lat1, lift)]
    if lat1 < lat0:
        q = [q[3], q[2], q[1], q[0]]
        b.poly(q, [(1, v0), (1, v1), (0, v1), (0, v0)], True)
    else:
        b.poly(q, [(0, v0), (0, v1), (1, v1), (1, v0)], True)


def build_paint():
    for i, j in VIS:
        sec = sector_of_index(i)
        pb = mb("s%02d_paint" % sec, "road_paint", bake=False, smooth=True)
        wi, wj = LAP.width[i] / 2, LAP.width[j] / 2
        for side in (1, -1):
            a_i, b_i = side * (wi - 0.32), side * (wi - 0.08)
            a_j, b_j = side * (wj - 0.32), side * (wj - 0.08)
            paint_strip(pb, i, j, a_i, b_i, lat0j=a_j, lat1j=b_j)
    # start line: chequer as alternating white strips across, and a solid white line
    i = 0
    pb = mb("s00_paint", "road_paint", bake=False, smooth=True)
    w = LAP.width[0] / 2 - 0.35
    # solid line 1.0 m deep just after s=0
    M = frame_at(0, 0)
    squares = int(2 * w / 0.8)
    for row in range(2):
        for c in range(squares):
            if (c + row) % 2:
                continue
            x0 = row * 0.8
            y0 = -w + c * (2 * w / squares)
            y1 = y0 + 2 * w / squares
            q = [tr(M, (x0, y0, 0.014)), tr(M, (x0 + 0.8, y0, 0.014)), tr(M, (x0 + 0.8, y1, 0.014)), tr(M, (x0, y1, 0.014))]
            pb.poly(q, [(0, 0), (0, 1), (1, 1), (1, 0)], True)
    q = [tr(M, (-0.6, -w, 0.013)), tr(M, (-0.15, -w, 0.013)), tr(M, (-0.15, w, 0.013)), tr(M, (-0.6, w, 0.013))]
    pb.poly(q, [(0, 0), (0, 1), (1, 1), (1, 0)], True)
    # grid boxes: 12 places, two columns, 8 m apart, staggered
    for g in range(12):
        s = -(8.0 + g * 8.0) - (0.0 if g % 2 == 0 else 4.0)
        lat = 3.4 if g % 2 == 0 else -3.4
        ii = I(s)
        M = frame_at(ii, lat)
        bxw = 2.6
        sec = sector_of_index(ii)
        pb = mb("s%02d_paint" % sec, "road_paint", bake=False, smooth=True)
        for (x0, x1, y0, y1) in ((0.0, 0.18, -bxw / 2, bxw / 2), (-2.2, 0.0, bxw / 2 - 0.18, bxw / 2),
                                 (-2.2, 0.0, -bxw / 2, -bxw / 2 + 0.18)):
            q = [tr(M, (x0, y0, 0.014)), tr(M, (x1, y0, 0.014)), tr(M, (x1, y1, 0.014)), tr(M, (x0, y1, 0.014))]
            pb.poly(q, [(0, 0), (0, 1), (1, 1), (1, 0)], True)


def road_pt(s_, lat, lift):
    """A point on the road surface at any distance s (metres), interpolated
    between the 2 m samples."""
    f = (s_ % L) / LAP.step
    i = int(math.floor(f)) % N
    t = f - math.floor(f)
    a = LAP.point(i, lat, lift); c = LAP.point((i + 1) % N, lat, lift)
    return tuple(a[k] + (c[k] - a[k]) * t for k in range(3))


def decal_uv(kind, k):
    x, y, w, h = palette.DECALS[kind][k]
    S_ = float(palette.DECAL_SIZE)
    return x / S_, 1 - (y + h) / S_, (x + w) / S_, 1 - y / S_


def decal(kind, k, s_, lat, strength=1.0, scale=1.0, rot=0.0, segs=None):
    """A multiply decal lying on the road, centred at (s, lateral), its height
    along the lap. Long decals are split along the lap so they follow crests."""
    w, h = palette.DECAL_METRES[kind]
    w *= scale; h *= scale
    u0, v0, u1, v1 = decal_uv(kind, k)
    sec = sector_of_index(I(s_))
    b = mb("s%02d_marks_near" % sec, "road_marks", bake=False)
    b.use_flags = True
    b.flag = strength
    n = segs or max(1, int(h / 1.5))
    ca, sa = math.cos(rot), math.sin(rot)

    def P(du, dv):   # du across (left +), dv along
        ds = dv * ca - du * sa
        dl = dv * sa + du * ca
        return road_pt(s_ + ds, lat + dl, 0.01)
    for m in range(n):
        t0, t1 = m / n, (m + 1) / n
        va, vb = v0 + (v1 - v0) * t0, v0 + (v1 - v0) * t1
        # counter-clockwise from above: right edge first (atlas u1 on the right)
        q = [P(-w / 2, -h / 2 + h * t0), P(-w / 2, -h / 2 + h * t1), P(w / 2, -h / 2 + h * t1), P(w / 2, -h / 2 + h * t0)]
        b.poly(q, [(u1, va), (u1, vb), (u0, vb), (u0, va)], True)


def tyre_ribbon(i0, length, base, drift, strength, k, half=0.15):
    """Two rear-tyre rubber ribbons following the lap from sample i0, faded
    at both ends (COLOR.b). UV.x = 1 + k + across, UV.y = metres / 2.4."""
    for wheel in (-0.8, 0.8):
        for t in range(length):
            a = (i0 + t) % N; c = (i0 + t + 1) % N
            o0 = base + wheel + drift * t
            o1 = base + wheel + drift * (t + 1)
            o0 = max(-LAP.width[a] / 2 + 0.5, min(LAP.width[a] / 2 - 0.5, o0))
            o1 = max(-LAP.width[c] / 2 + 0.5, min(LAP.width[c] / 2 - 0.5, o1))
            sec = sector_of_index(a)
            b = mb("s%02d_marks_near" % sec, "road_marks", bake=False)
            b.use_flags = True
            f0 = max(0.0, math.sin(math.pi * t / length)) ** 0.7 * strength
            f1 = max(0.0, math.sin(math.pi * (t + 1) / length)) ** 0.7 * strength
            v0 = t * LAP.step / 2.4; v1 = (t + 1) * LAP.step / 2.4
            b.flag = f0
            pa, pd = b.vert(LAP.point(a, o0 + half, 0.008)), b.vert(LAP.point(a, o0 - half, 0.008))
            b.flag = f1
            pb, pc = b.vert(LAP.point(c, o1 + half, 0.008)), b.vert(LAP.point(c, o1 - half, 0.008))
            b.face([pd, pc, pb, pa], [(2 + k - 0.001, v0), (2 + k - 0.001, v1), (1 + k, v1), (1 + k, v0)], True)


def build_marks():
    """The road's history, as multiply decals in one material per sector:
    rubber through the corners and in the braking zones, launch rubber on
    the grid, sealed cracks, saw-cut repairs, oil drops and dust."""
    rnd = random.Random(4)
    k = np.abs(np.array(LAP.kappa_smooth))
    for i in range(0, N, 3):
        if k[i] < 1 / 140.0 or rnd.random() < 0.35:
            continue
        tyre_ribbon(i, rnd.randint(14, 34), RACE[i] + rnd.uniform(-1.2, 1.2), rnd.uniform(-0.04, 0.04),
                    rnd.uniform(0.55, 0.9), rnd.randrange(4))
    # braking zones: straight lock-up and heavy-braking rubber before each corner
    entries = [i for i in range(N) if KERB[i] > 0.05 and KERB[(i - 1) % N] <= 0.05]
    for e in entries:
        for n_ in range(rnd.randint(3, 6)):
            back = rnd.randint(8, 45)
            i0 = (e - back) % N
            tyre_ribbon(i0, rnd.randint(4, 14), RACE[i0] + rnd.uniform(-0.9, 0.9), rnd.uniform(-0.015, 0.015),
                        rnd.uniform(0.35, 0.75), rnd.randrange(4))
    # the grid: launch rubber on every slot and a darker strip off the line
    for g in range(12):
        s_ = -(8.0 + g * 8.0) - (0.0 if g % 2 == 0 else 4.0)
        lat = 3.4 if g % 2 == 0 else -3.4
        ii = I(s_)
        tyre_ribbon(ii, 4, lat, 0.0, 0.6, g % 4, 0.14)
        for wheel in (-0.8, 0.8):
            decal("launch", g % 2, s_ + 1.2, lat + wheel, rnd.uniform(0.8, 1.0))
        if rnd.random() < 0.6:
            decal("oil", rnd.randrange(8), s_ - 1.8 + rnd.uniform(-0.3, 0.3), lat + rnd.uniform(-0.4, 0.4),
                  rnd.uniform(0.5, 0.8), rnd.uniform(0.6, 0.9), rnd.uniform(0, 6.28))
    # a paving joint off the centre, sealed over its whole length on straights
    s_ = 0.0
    while s_ < L:
        i = I(s_)
        if k[i] < 1 / 300.0 and rnd.random() < 0.8:
            decal("crack_long", rnd.randrange(4), s_ + 2.4, -1.6 + rnd.uniform(-0.05, 0.05), rnd.uniform(0.55, 0.85), 1.0, 0.0, 4)
        s_ += 4.8
    # cracks, repairs, oil and dust scattered round the lap (seeded)
    for n_ in range(90):
        s_ = rnd.uniform(0, L); i = I(s_); w = LAP.width[i] / 2
        decal("crack_cross", rnd.randrange(4), s_, rnd.uniform(-w + 3.2, w - 3.2), rnd.uniform(0.6, 1.0),
              1.0, math.pi / 2 + rnd.uniform(-0.15, 0.15), 1)
    for n_ in range(70):
        s_ = rnd.uniform(0, L); i = I(s_); w = LAP.width[i] / 2
        decal("crack_long", rnd.randrange(4), s_, rnd.uniform(-w + 0.8, w - 0.8), rnd.uniform(0.6, 1.0),
              1.0, rnd.uniform(-0.25, 0.25), 4)
    for n_ in range(34):
        s_ = rnd.uniform(0, L); i = I(s_); w = LAP.width[i] / 2
        sc_ = rnd.uniform(0.8, 1.25)
        decal("patch", rnd.randrange(4), s_, rnd.uniform(-w + 1.6 * sc_, w - 1.6 * sc_), rnd.uniform(0.8, 1.0), sc_, 0.0, 2)
    for n_ in range(120):
        s_ = rnd.uniform(0, L); i = I(s_); w = LAP.width[i] / 2
        lat = RACE[i] + rnd.uniform(-2.5, 2.5) if rnd.random() < 0.6 else rnd.uniform(-w + 1, w - 1)
        decal("oil", rnd.randrange(8), s_, max(-w + 0.8, min(w - 0.8, lat)), rnd.uniform(0.35, 0.8),
              rnd.uniform(0.5, 1.0), rnd.uniform(0, 6.28))
    for n_ in range(110):
        s_ = rnd.uniform(0, L); i = I(s_); w = LAP.width[i] / 2
        side = rnd.choice((1, -1))
        decal("stain", rnd.randrange(2), s_, side * (w - rnd.uniform(0.7, 1.6)), rnd.uniform(0.6, 1.0),
              rnd.uniform(0.9, 1.6), rnd.uniform(-0.2, 0.2), 2)


# --------------------------------------------------------------------------
# Terrain, water, mountains, ponds
# --------------------------------------------------------------------------
TERRAIN_GRID = (12.0, -420.0, -520.0)     # (cell size, x0, y0) of the near terrain grid


def terrain_node_h(x, y):
    """Height of the near terrain grid at one of its nodes (the shortcuts'
    apron reads it between nodes)."""
    h = h_base(x, y)
    i, d = nearest(x, y)
    wo = max(LAP.wall_offset(i, 1), LAP.wall_offset(i, -1))
    if d < wo + 6.0:
        h = min(h, LAP.h[i] - 0.8)
    return h


def build_terrain():
    global TERRAIN_GRID
    res = 12.0 if HI else 18.0
    x0, x1, y0, y1 = -420.0, 1180.0, -520.0, 760.0
    TERRAIN_GRID = (res, x0, y0)
    nx, ny = int((x1 - x0) / res) + 1, int((y1 - y0) / res) + 1
    b = mb("terrain_inner", "ground_salt", bake=False, smooth=True)
    grid = []
    for iy in range(ny):
        row = []
        for ix in range(nx):
            x, y = x0 + ix * res, y0 + iy * res
            h = terrain_node_h(x, y)
            # sink at the rim to tuck under the far terrain
            edge = min(ix, iy, nx - 1 - ix, ny - 1 - iy)
            if edge == 0:
                h -= 0.6
            row.append((x, y, h))
        grid.append(row)
    for iy in range(ny - 1):
        for ix in range(nx - 1):
            # cells a shortcut runs through: its finer apron replaces them
            if shortcuts.drop_cell(x0 + ix * res, y0 + iy * res, res):
                continue
            q = [grid[iy][ix], grid[iy][ix + 1], grid[iy + 1][ix + 1], grid[iy + 1][ix]]
            b.poly(q, [(p[0] / 8.0, p[1] / 8.0) for p in q])
    # far terrain: a coarse ring, rising to the hills, with a hole under the near grid
    fr = 120.0 if HI else 180.0
    X0, X1, Y0, Y1 = -3600.0, 4400.0, -3600.0, 4200.0
    b2 = mb("terrain_far", "ground_salt", bake=False, smooth=True)
    nx2, ny2 = int((X1 - X0) / fr) + 1, int((Y1 - Y0) / fr) + 1
    g2 = [[(X0 + ix * fr, Y0 + iy * fr, h_base(X0 + ix * fr, Y0 + iy * fr) - 0.3) for ix in range(nx2)] for iy in range(ny2)]
    for iy in range(ny2 - 1):
        for ix in range(nx2 - 1):
            cx, cy = X0 + (ix + 0.5) * fr, Y0 + (iy + 0.5) * fr
            if x0 + fr * 0.6 < cx < x1 - fr * 0.6 and y0 + fr * 0.6 < cy < y1 - fr * 0.6:
                continue
            q = [g2[iy][ix], g2[iy][ix + 1], g2[iy + 1][ix + 1], g2[iy + 1][ix]]
            b2.poly(q, [(p[0] / 8.0, p[1] / 8.0) for p in q])
    # lagoon water: one plane, subdivided for fog and precision
    wb = mb("water", "water_lagoon", bake=False, smooth=True)
    wr = 400.0
    for iy in range(int(-3600 / wr), int(4200 / wr)):
        for ix in range(int(-3600 / wr), int(4400 / wr)):
            xa, ya = ix * wr, iy * wr
            q = [(xa, ya, 0.0), (xa + wr, ya, 0.0), (xa + wr, ya + wr, 0.0), (xa, ya + wr, 0.0)]
            wb.poly(q, [(p[0] / 8.0, p[1] / 8.0) for p in q])


def _vnoise(x, y, seed):
    """Smooth value noise in [0, 1] (hash lattice, quintic fade)."""
    xi, yi = math.floor(x), math.floor(y)
    xf, yf = x - xi, y - yi

    def hsh(i, j):
        n = (i * 374761393 + j * 668265263 + seed * 1442695041) & 0xFFFFFFFF
        n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
        return (n & 0xFFFF) / 65535.0
    u = xf * xf * xf * (xf * (xf * 6 - 15) + 10)
    v = yf * yf * yf * (yf * (yf * 6 - 15) + 10)
    a = hsh(xi, yi) + (hsh(xi + 1, yi) - hsh(xi, yi)) * u
    c = hsh(xi, yi + 1) + (hsh(xi + 1, yi + 1) - hsh(xi, yi + 1)) * u
    return a + (c - a) * v


def _ridged(x, y, seed, octaves=6):
    """Ridged multifractal: sharp crests, soft valleys, spurs off each ridge."""
    total, amp, freq, weight, norm = 0.0, 1.0, 1.0, 1.0, 0.0
    for o in range(octaves):
        n = 1.0 - abs(2.0 * _vnoise(x * freq, y * freq, seed + o) - 1.0)
        n = n * n * weight
        weight = min(1.0, n * 2.0)
        total += n * amp
        norm += amp
        amp *= 0.5
        freq *= 2.03
    return total / norm


def build_mountains():
    """Distant ranges in three layers: low eroded hills 3.6 to 5 km out, a
    middle range to 7.5 km and the high range 8 to 11 km out, higher to the
    west and south, broken to the north and east over the lagoon. Ridged
    noise gives crests, spurs and gullies; COLOR.b carries the layer
    (0, 0.5, 1) for the distance tint in mountains.gdshader."""
    b = mb("mountains", "mountains", bake=False, smooth=True)
    b.use_flags = True
    centre = (400.0, 100.0)
    layers = [  # (r0, r1, rings, peak m, facing weight, seed, layer)
        (3600.0, 5000.0, 7, 260.0, 0.6, 3, 0.0),
        (5400.0, 7600.0, 8, 720.0, 0.8, 11, 0.5),
        (8000.0, 11000.0, 8, 1250.0, 1.0, 23, 1.0),
    ]
    na = 540 if HI else 150
    for r0, r1, nr, peak, fw, seed, layer in layers:
        if not HI:
            nr = max(4, nr - 3)
        else:
            nr = nr * 3
        b.flag = layer
        grid = []
        for j in range(nr):
            t = j / (nr - 1)
            row = []
            for k in range(na):
                a = 2 * math.pi * k / na
                rr = r0 + (r1 - r0) * t + 260 * math.sin(a * 3 + seed) + 140 * math.sin(a * 7 + seed * 2)
                x, y = centre[0] + math.cos(a) * rr, centre[1] + math.sin(a) * rr
                facing = 0.5 - 0.5 * math.cos(a - math.radians(215))
                env = math.sin(math.pi * t) ** 0.9
                ridge = _ridged(x / 2600.0, y / 2600.0, seed)
                h = peak * env * (0.25 + 0.75 * ridge) * (1.0 - fw + fw * facing ** 0.8)
                h = h - 14.0 if j in (0, nr - 1) else h
                row.append((x, y, max(-14.0, h)))
            grid.append(row)
        for j in range(nr - 1):
            for k in range(na):
                k2 = (k + 1) % na
                q = [grid[j][k], grid[j + 1][k], grid[j + 1][k2], grid[j][k2]]
                b.poly(q, [(0, 0)] * 4)


PONDS = []


def build_ponds():
    """Evaporation ponds in the infield and south flats: pink brine in a grid
    of salt dykes."""
    rnd = random.Random(5)
    pb = mb("pools", "brine_pool", bake=False)
    pb.use_flags = True
    # a rotated grid of ponds in the infield salt pans and south of the S
    fields = [((250.0, 60.0), math.radians(-28), 4, 3, 64.0, 42.0),
              ((330.0, -160.0), math.radians(-28), 3, 2, 70.0, 46.0),
              ((-10.0, -330.0), math.radians(10), 4, 2, 60.0, 44.0),
              ((-330.0, 120.0), math.radians(0), 2, 3, 66.0, 48.0)]
    tints = []
    for (cx, cy), rot, nx, ny, pw, ph in fields:
        ca, sa = math.cos(rot), math.sin(rot)
        for gx in range(nx):
            for gy in range(ny):
                lx = (gx - (nx - 1) / 2) * (pw + 6.0)
                ly = (gy - (ny - 1) / 2) * (ph + 6.0)
                px, py = cx + lx * ca - ly * sa, cy + lx * sa + ly * ca
                # keep well clear of the track
                ok = True
                for ox, oy in ((-pw / 2, -ph / 2), (pw / 2, -ph / 2), (pw / 2, ph / 2), (-pw / 2, ph / 2), (0, 0)):
                    qx, qy = px + ox * ca - oy * sa, py + ox * sa + oy * ca
                    i, d = nearest(qx, qy)
                    if d < LAP.wall_offset(i, 1) + 22 or land_sd(qx, qy) < 12:
                        ok = False
                if not ok:
                    continue
                M = world_frame(px, py, 0.0, rot)
                z = 0.62
                PONDS.append((px, py, pw, ph, rot, z))
                # brine surface: u carries a per-pond tint value (0..1)
                # brine surface in four quarters: UV = metres to the nearest
                # edge along each axis (linear inside a quarter), COLOR.b = tint
                pb.flag = rnd.random()
                for sx in (-1, 1):
                    for sy in (-1, 1):
                        xs = (0.0, sx * pw / 2); ys = (0.0, sy * ph / 2)
                        q = [tr(M, (xs[0], ys[0], z)), tr(M, (xs[1], ys[0], z)), tr(M, (xs[1], ys[1], z)), tr(M, (xs[0], ys[1], z))]
                        uv = [(pw / 2, ph / 2), (0.0, ph / 2), (0.0, 0.0), (pw / 2, 0.0)]
                        if sx * sy < 0:
                            q = q[::-1]; uv = uv[::-1]
                        pb.poly(q, uv)
                # dykes: low rounded salt walls around the pond
                db = mb("s%02d_dykes" % sector_at(px, py), "ground_salt", smooth=True)
                for (ax, ay, bx, by) in ((-pw / 2, -ph / 2, pw / 2, -ph / 2), (pw / 2, -ph / 2, pw / 2, ph / 2),
                                         (pw / 2, ph / 2, -pw / 2, ph / 2), (-pw / 2, ph / 2, -pw / 2, -ph / 2)):
                    dx, dy = bx - ax, by - ay
                    ln = math.hypot(dx, dy)
                    nx_, ny_ = -dy / ln, dx / ln
                    prof = [(-2.6, z - 0.5), (-1.0, z + 0.45), (1.0, z + 0.45), (2.6, z - 0.5)]
                    ext = 2.6
                    a0 = (ax - dx / ln * ext, ay - dy / ln * ext); a1 = (bx + dx / ln * ext, by + dy / ln * ext)
                    for k in range(3):
                        pa = [tr(M, (a0[0] + nx_ * prof[k][0], a0[1] + ny_ * prof[k][0], prof[k][1])),
                              tr(M, (a1[0] + nx_ * prof[k][0], a1[1] + ny_ * prof[k][0], prof[k][1])),
                              tr(M, (a1[0] + nx_ * prof[k + 1][0], a1[1] + ny_ * prof[k + 1][0], prof[k + 1][1])),
                              tr(M, (a0[0] + nx_ * prof[k + 1][0], a0[1] + ny_ * prof[k + 1][0], prof[k + 1][1]))]
                        db.poly(pa[::-1], [(p[0] / 8, p[1] / 8) for p in pa[::-1]])
    print("ponds", len(PONDS))


# --------------------------------------------------------------------------
# Props
# --------------------------------------------------------------------------
def P(sec, near=False):
    return mb("s%02d_props%s" % (sec, "_near" if near else ""), "props")


def SG(sec):
    return mb("s%02d_signs_near" % sec, "signs")


def card_uv(rect):
    """UV of a cards.png cell in the trackside material (cards live at u + 2)."""
    x, y, w, h = rect
    S_ = float(palette.CARD_SIZE)
    return 2 + x / S_, 1 - (y + h) / S_, 2 + (x + w) / S_, 1 - y / S_


def card_quad(b, p0, p1, z0, z1, rect, both=False):
    """An upright card from p0 to p1 (world xy), z0..z1, facing the side
    where p0 -> p1 runs left to right. both: also the back face."""
    u0, v0, u1, v1 = card_uv(rect)
    q = [(p0[0], p0[1], z0[0] if isinstance(z0, tuple) else z0), (p1[0], p1[1], z0[1] if isinstance(z0, tuple) else z0),
         (p1[0], p1[1], z1[1] if isinstance(z1, tuple) else z1), (p0[0], p0[1], z1[0] if isinstance(z1, tuple) else z1)]
    uv = [(u0, v0), (u1, v0), (u1, v1), (u0, v1)]
    b.poly(q, uv, False)
    if both:
        b.poly([q[1], q[0], q[3], q[2]], [(u0, v0), (u1, v0), (u1, v1), (u0, v1)], False)


def light_pole(i, side, height=16.0, twin=False):
    lat = side * (LAP.wall_offset(i, side) + WALL_T + 1.2)
    M = frame_at(i, lat)
    sec = sector_of_index(i)
    b = P(sec)
    seg = 8 if HI else 6
    cyl(b, M, 0, 0, -0.3, height, 0.26, 0.14, "galvanised", seg)
    # arm reaching over the track
    reach = -side * 2.4
    beam(b, tr(M, (0, 0, height - 0.3)), tr(M, (0, reach, height + 0.25)), 0.14, 0.14, "galvanised")
    box(b, M, -0.45, 0.45, reach - 0.35, reach + 0.35, height + 0.0, height + 0.35, "steel_dark")
    box(b, M, -0.38, 0.38, reach - 0.28, reach + 0.28, height - 0.04, height + 0.02, "lamp_warm")


def marshal_post(i, side, number):
    lat = side * (LAP.wall_offset(i, side) + WALL_T + 2.6)
    M = frame_at(i, lat)
    sec = sector_of_index(i)
    b = P(sec, True)
    # stilts
    for x in (-1.1, 1.1):
        for y in (-0.9, 0.9):
            cyl(b, M, x, y, -0.5, 1.6, 0.08, 0.08, "steel", 6, caps=False)
    box(b, M, -1.3, 1.3, -1.1, 1.1, 1.6, 1.75, "steel_dark")
    box(b, M, -1.2, 1.2, -1.0, 1.0, 1.75, 2.85, "white_paint")
    # window band facing the track
    box(b, M, -1.0, 1.0, -side * 1.02 - 0.01, -side * 1.02 + 0.01, 2.15, 2.7, "glass")
    box(b, M, -1.45, 1.45, -1.25, 1.25, 2.85, 3.05, "marshal_orange")
    # flag pole and green flag
    cyl(b, M, 1.25, side * 0.9, 1.75, 5.0, 0.04, 0.03, "galvanised", 5, caps=False)
    box(b, M, 1.28, 2.2, side * 0.9 - 0.01, side * 0.9 + 0.01, 4.3, 4.9, "green_flag")
    # number plate on the side facing traffic (backwards along the lap)
    sg = SG(sec)
    sign_quad(sg, M @ Matrix.Rotation(math.pi / 2, 4, "Z"), -0.45, 0.45, 3.15, 4.05, 0.0, tile_rect(marshal_tile(number)))
    box(b, M, -0.04, 0.04, -0.55, 0.55, 3.05, 4.1, "steel_dark")


def distance_boards(s_corner, side):
    for d, key in ((150, "150"), (100, "100"), (50, "50")):
        i = I(s_corner - d)
        lat = side * (LAP.wall_offset(i, side) + 0.3)
        M = frame_at(i, lat)
        sec = sector_of_index(i)
        b = P(sec, True)
        cyl(b, M, 0.1, -0.5, 0.0, 2.0, 0.05, 0.05, "galvanised", 6, caps=False)
        cyl(b, M, 0.1, 0.5, 0.0, 2.0, 0.05, 0.05, "galvanised", 6, caps=False)
        box(b, M, 0.12, 0.2, -0.85, 0.85, 1.3, 3.0, "steel_dark")
        # the face looks back down the lap (towards -x)
        R = M @ Matrix.Rotation(-math.pi / 2, 4, "Z")
        sign_quad(SG(sec), R, -0.8, 0.8, 1.35, 2.95, -0.11, tile_rect(TILE[key]))


def chevrons(s0, s1, side, key):
    s = s0
    while s < s1:
        i = I(s)
        lat = side * (LAP.wall_offset(i, side) + 0.25)
        M = frame_at(i, lat)
        sec = sector_of_index(i)
        b = P(sec, True)
        # face towards the centre of the corner (across the track)
        box(b, M, -1.1, 1.1, side * 0.05, side * 0.14, WALL_H, WALL_H + 1.3, "steel_dark")
        R = M @ Matrix.Rotation(math.pi if side > 0 else 0.0, 4, "Z")
        sign_quad(SG(sec), R, -1.0, 1.0, WALL_H + 0.08, WALL_H + 1.22, -0.03, tile_rect(TILE[key], 2.0 / 1.14))
        s += 6.0


def tyre_wall(s0, s1, side):
    """Stacked tyres bolted in front of the barrier, with a red and white belt."""
    i0, i1 = I(s0), I(s1)
    i = i0
    seg = 9 if HI else 6
    col_wall = BUILDERS["wall_barrier-colonly"]
    while i != i1:
        sec = sector_of_index(i)
        wo = LAP.wall_offset(i, side)
        M = frame_at(i, side * (wo - 0.45))
        b = P(sec, True)
        if HI:
            for dx in (-0.5, 0.5):
                for lvl in range(2):
                    z0 = lvl * 0.27
                    cyl(b, M, dx, 0.0, z0, z0 + 0.26, 0.3, 0.3, "black_rubber", 8, caps=False)
                # the top tyre: a real tyre section with its hole, bolted to the ones below
                z0 = 0.54
                lathe(b, M, dx, 0.0, [(0.29, z0), (0.3, z0 + 0.04), (0.3, z0 + 0.21), (0.27, z0 + 0.26),
                                      (0.2, z0 + 0.26), (0.17, z0 + 0.22), (0.17, z0 + 0.08)], "black_rubber", 8)
            # belt
            beltc = "tyre_red" if (i // 2) % 2 else "tyre_white"
            box(b, M, -1.0, 1.0, -side * 0.32, -side * 0.30, 0.02, 0.8, beltc)
        else:
            beltc = "tyre_red" if (i // 2) % 2 else "tyre_white"
            box(b, M, -1.0, 1.0, -0.32, 0.32, 0.0, 0.8, beltc, "black_rubber")
        i = (i + 1) % N
    # collision for the tyre bank as a strip of boxes
    i = i0
    while i != i1:
        j = (i + 1) % N
        wo_i, wo_j = LAP.wall_offset(i, side), LAP.wall_offset(j, side)
        a = [LAP.point(i, side * (wo_i - 0.8), -0.3), LAP.point(j, side * (wo_j - 0.8), -0.3),
             LAP.point(j, side * (wo_j - 0.8), 1.4), LAP.point(i, side * (wo_i - 0.8), 1.4)]
        if side < 0:
            a = a[::-1]
        col_wall.poly(a, [(0, 0)] * 4)
        i = j


def fence(s0, s1, side, banners=True, brand_seed=0):
    """Catch fence on top of the barrier: posts every 4 m, mesh panels, and
    hoardings along the bottom."""
    rnd = random.Random(brand_seed)
    s = s0
    span = (s1 - s0) % L
    t = 0.0
    k = 0
    while t < span:
        i = I(s0 + t); j = I(s0 + t + 4.0)
        sec = sector_of_index(i)
        wo_i = LAP.wall_offset(i, side) + 0.32
        wo_j = LAP.wall_offset(j, side) + 0.32
        pi = LAP.point(i, side * wo_i); pj = LAP.point(j, side * wo_j)
        b = P(sec, True)
        tube(b, (pi[0], pi[1], pi[2] + WALL_H - 0.05), (pi[0], pi[1], pi[2] + WALL_H + 3.4), 0.06, "fence_post", 6 if HI else 4)
        # chain-link mesh: in the trackside material at u = 4 + metres along,
        # v = metres up (signs.gdshader draws the wire), both faces
        fb = SG(sec)
        ln = math.dist(pi[:2], pj[:2])
        q = [(pi[0], pi[1], pi[2] + WALL_H + 0.05), (pj[0], pj[1], pj[2] + WALL_H + 0.05),
             (pj[0], pj[1], pj[2] + WALL_H + 3.3), (pi[0], pi[1], pi[2] + WALL_H + 3.3)]
        uv = [(4.0, 0.0), (4.0 + ln, 0.0), (4.0 + ln, 3.25), (4.0, 3.25)]
        fb.poly(q, uv, False)
        fb.poly([q[1], q[0], q[3], q[2]], [uv[1], uv[0], uv[3], uv[2]], False)
        if HI:
            # tension cables and a top rail
            for zc, r in ((WALL_H + 0.12, 0.012), (WALL_H + 1.7, 0.012), (WALL_H + 3.28, 0.03)):
                tube(b, (pi[0], pi[1], pi[2] + zc), (pj[0], pj[1], pj[2] + zc), r, "galvanised", 4)
        else:
            # phones: the top rail and a mid rail (thicker than life so they
            # hold a pixel), plus a bottom rail, so the posts carry a fence
            # even where the chain-link has thinned out with distance
            for zc, r in ((WALL_H + 0.1, 0.035), (WALL_H + 1.7, 0.03), (WALL_H + 3.28, 0.045)):
                tube(b, (pi[0], pi[1], pi[2] + zc), (pj[0], pj[1], pj[2] + zc), r, "galvanised", 3)
        if banners and k % 2 == 0:
            j2 = I(s0 + t + 8.0)
            wo_2 = LAP.wall_offset(j2, side) + 0.25
            p2 = LAP.point(j2, side * wo_2)
            p1 = LAP.point(i, side * (wo_i - 0.07))
            brand = rnd.randrange(16)
            u0, v0, u1, v1 = [c / 2048 for c in brand_rect(brand)]
            z0 = WALL_H + 0.1
            z1 = z0 + math.dist(p1[:2], p2[:2]) / BRAND_RATIO
            q = [(p1[0], p1[1], p1[2] + z0), (p2[0], p2[1], p2[2] + z0), (p2[0], p2[1], p2[2] + z1), (p1[0], p1[1], p1[2] + z1)]
            uv = [(u0, 1 - v1), (u1, 1 - v1), (u1, 1 - v0), (u0, 1 - v0)]
            sg = SG(sec)
            if side > 0:   # left side: face points to -left (towards the road)
                sg.poly(q, uv, False)
            else:
                sg.poly([q[1], q[0], q[3], q[2]], [uv[0], uv[1], uv[2], uv[3]], False)
        t += 4.0
        k += 1


def hoarding(x, y, z, yaw, brand, w=12.0, h=3.0, legs=2.2, sec=None):
    """A two-row billboard on legs: two banners, both faces."""
    M = world_frame(x, y, z, yaw)
    sec = sector_at(x, y) if sec is None else sec
    b = P(sec)
    rh = w / BRAND_RATIO
    h = 2 * rh + 0.2
    for lx in (-w * 0.35, w * 0.35):
        cyl(b, M, lx, 0.1, -0.5, legs + 0.1, 0.12, 0.12, "steel_dark", 6, caps=False)
    box(b, M, -w / 2 - 0.1, w / 2 + 0.1, 0.0, 0.2, legs, legs + h, "steel_dark")
    for row, br in ((0, brand), (1, (brand + 5) % 16)):
        z0 = legs + 0.07 + row * (rh + 0.06)
        sign_quad(SG(sec), M @ Matrix.Rotation(math.pi, 4, "Z"), -w / 2, w / 2, z0, z0 + rh, 0.01, brand_rect(br))
        sign_quad(SG(sec), M, -w / 2, w / 2, z0, z0 + rh, 0.21, brand_rect(br))


def gantry_start():
    i = 0
    M = frame_at(i, 0)
    sec = 0
    b = P(sec)
    wl = LAP.wall_offset(i, 1) + 1.4
    wr = LAP.wall_offset(i, -1) + 1.4
    H = 7.4
    for y in (wl, -wr):
        box(b, M, -0.6, 0.6, y - 0.6, y + 0.6, -0.5, H + 1.6, "navy")
        box(b, M, -0.7, 0.7, y - 0.7, y + 0.7, -0.5, 0.6, "concrete")
    box(b, M, -0.5, 0.5, -wr, wl, H, H + 1.6, "navy")
    # light pod facing the grid (looking back down the lap, -x)
    lights = mb("start_lights", "props")
    box(b, M, -0.8, -0.5, -3.2, 3.2, H - 1.1, H + 0.05, "screen")
    for k in range(5):
        y = -2.4 + k * 1.2
        for z in (H - 0.75, H - 0.3):
            cyl(lights, M @ Matrix.Rotation(math.pi / 2, 4, "Y"), -z, y, 0.81, 0.86, 0.17, 0.17, "lamp_red_off", 10)
    sg = SG(sec)
    # banner on both faces of the beam
    R = M @ Matrix.Rotation(-math.pi / 2, 4, "Z")
    u = brand_rect(3)
    hw = 1.3 * BRAND_RATIO / 2
    sign_quad(sg, R, -hw, hw, H + 0.15, H + 1.45, 0.51, u)
    sign_quad(sg, R @ Matrix.Rotation(math.pi, 4, "Z"), -hw, hw, H + 0.15, H + 1.45, 0.51, u)


def gantry_banner(s, brand, kind="truss"):
    """An advertising bridge across the track."""
    i = I(s)
    M = frame_at(i, 0)
    sec = sector_of_index(i)
    b = P(sec)
    wl = LAP.wall_offset(i, 1) + 1.6
    wr = LAP.wall_offset(i, -1) + 1.6
    H = 7.0
    for y in (wl, -wr):
        for x in (-0.9, 0.9):
            box(b, M, x - 0.18, x + 0.18, y - 0.18, y + 0.18, -0.5, H + 2.4, "galvanised")
        for z in range(0, int(H), 2):
            beam(b, tr(M, (-0.9, y, z)), tr(M, (0.9, y, z + 2)), 0.08, 0.08, "galvanised")
    for z in (H, H + 2.2):
        for x in (-0.9, 0.9):
            beam(b, tr(M, (x, -wr, z)), tr(M, (x, wl, z)), 0.2, 0.2, "galvanised")
    n = int((wl + wr) / 2.2)
    for k in range(n):
        ya = -wr + k * (wl + wr) / n; yb = ya + (wl + wr) / n
        beam(b, tr(M, (-0.9, ya, H)), tr(M, (-0.9, yb, H + 2.2)), 0.07, 0.07, "galvanised")
        beam(b, tr(M, (0.9, yb, H)), tr(M, (0.9, ya, H + 2.2)), 0.07, 0.07, "galvanised")
    R = M @ Matrix.Rotation(-math.pi / 2, 4, "Z")
    sg = SG(sec)
    u = brand_rect(brand)
    span = min(16.0, wl + wr - 2)
    hh = span / BRAND_RATIO
    zc = H + 1.1
    sign_quad(sg, R, -span / 2, span / 2, zc - hh / 2, zc + hh / 2, 1.0, u)
    sign_quad(sg, R @ Matrix.Rotation(math.pi, 4, "Z"), -span / 2, span / 2, zc - hh / 2, zc + hh / 2, 1.0, u)


def pipe_bridge(s):
    i = I(s)
    M = frame_at(i, 0)
    sec = sector_of_index(i)
    b = P(sec)
    wl = LAP.wall_offset(i, 1) + 2.0
    wr = LAP.wall_offset(i, -1) + 2.0
    H = 8.5
    for y in (wl, -wr):
        for x in (-1.2, 1.2):
            box(b, M, x - 0.2, x + 0.2, y - 0.2, y + 0.2, -0.5, H + 0.4, "rust")
        beam(b, tr(M, (-1.2, y, H)), tr(M, (1.2, y, H)), 0.3, 0.3, "rust")
    for x, r, c in ((-0.7, 0.45, "pipe_cream"), (0.0, 0.3, "pipe_red"), (0.6, 0.38, "pipe_cream")):
        tube(b, tr(M, (x, -wr - 30, H + 0.4 + r)), tr(M, (x, wl + 30, H + 0.4 + r)), r, c, 10 if HI else 6)
    for x in (-1.2, 1.2):
        beam(b, tr(M, (x, -wr, H + 0.1)), tr(M, (x, wl, H + 0.1)), 0.25, 0.3, "rust")
    R = M @ Matrix.Rotation(-math.pi / 2, 4, "Z")
    sg = SG(sec)
    hw = 1.5 * BRAND_RATIO / 2
    sign_quad(sg, R, -hw, hw, H - 1.6, H - 0.1, 1.25, brand_rect(5))
    sign_quad(sg, R @ Matrix.Rotation(math.pi, 4, "Z"), -hw, hw, H - 1.6, H - 0.1, 1.25, brand_rect(7))
    box(b, M, -1.24, 1.24, -7.2, 7.2, H - 1.7, H, "steel_dark")


def grandstand(s0, s1, side, rows=11, depth_off=5.0, roof=True):
    i0, i1 = I(s0), I(s1)
    im = I((s0 + s1) / 2)
    sec = sector_of_index(im)
    b = P(sec)
    near = P(sec, True)
    length = (s1 - s0) % L
    M = frame_at(im, side * (LAP.wall_offset(im, side) + depth_off))
    seat_cols = ["seat_teal", "seat_red", "seat_grey"]
    d = side  # rows go away from the track
    rnd = random.Random(3)
    for r in range(rows):
        y0 = d * (r * 0.85); y1 = d * ((r + 1) * 0.85)
        z = 0.6 + r * 0.55
        box(b, M, -length / 2, length / 2, min(y0, y1), max(y0, y1), -0.5, z, "concrete")
        # seat rows as a coloured band with a pattern of blocks
        nblocks = 6
        for k in range(nblocks):
            xa = -length / 2 + k * length / nblocks
            col = seat_cols[(k + r // 4) % 3] if r % 4 != 3 else "seat_grey"
            box(b, M, xa + 0.15, xa + length / nblocks - 0.15, min(y0, y1) + 0.35 * (1 if d > 0 else 0) + 0.05,
                max(y0, y1) - 0.35 * (0 if d > 0 else 1) - 0.05, z, z + 0.42, col)
        # spectators: crowd cards of five seats (cards.png), the same cards on
        # both tiers; a few blocks of seats stay empty
        sg = SG(sec)
        cw = palette.CROWD_METRES[0]
        ncard = int(length / cw)
        x0c = -ncard * cw / 2
        yc = d * (r * 0.85 + 0.5)
        zb = z + 0.42 - 0.3
        fullness = 0.92 - 0.25 * (r / max(1, rows - 1)) ** 2
        if HI:
            # desktop: every seat a spectator figure, drawn by place.gd as an
            # instanced crowd (crowd.json): seated, some standing, gaps left
            for c_ in range(ncard):
                if rnd.random() > fullness:
                    continue
                for seat in range(5):
                    if rnd.random() < 0.12:
                        continue
                    xs = x0c + c_ * cw + (seat + 0.5) * cw / 5
                    p_ = tr(M, (xs, yc, z + 0.42))
                    fwd = (M[0][1] * -d, M[1][1] * -d)
                    CROWD.append([round(p_.x, 3), round(p_.z, 3), round(-p_.y, 3),
                                  round(math.atan2(fwd[0], -fwd[1]), 4), 1 if rnd.random() < 0.18 else 0])
            continue
        for c_ in range(ncard):
            if rnd.random() > fullness:
                continue
            xa, xb = x0c + c_ * cw, x0c + (c_ + 1) * cw
            if d < 0:
                xa, xb = xb, xa
            pa, pb = tr(M, (xa, yc, zb)), tr(M, (xb, yc, zb))
            card_quad(sg, pa, pb, (pa.z, pb.z), (pa.z + palette.CROWD_METRES[1], pb.z + palette.CROWD_METRES[1]),
                      palette.CROWD_CELLS[rnd.randrange(len(palette.CROWD_CELLS))])
    back = d * rows * 0.85
    top = 0.6 + rows * 0.55
    if HI:
        grandstand_detail(b, near, M, d, length, rows, back, top, roof)
    # the back: clad wall on a block base, steel columns and a girt line
    # outside, a banner facing the land, stair towers at both ends
    with flagged(b, FLAG_CLAD):
        box(b, M, -length / 2, length / 2, min(back, back + d * 0.4), max(back, back + d * 0.4), 2.2, top + 4.0, "offwhite")
    with flagged(b, FLAG_BLOCK):
        box(b, M, -length / 2, length / 2, min(back, back + d * 0.4), max(back, back + d * 0.4), -0.5, 2.2, "concrete")
    yo = back + d * 0.4
    for k in range(int(length / 6.0) + 1):
        x = -length / 2 + k * length / int(length / 6.0)
        box(b, M, x - 0.15, x + 0.15, min(yo, yo + d * 0.3), max(yo, yo + d * 0.3), -0.5, top + 4.0, "steel_dark")
    box(b, M, -length / 2, length / 2, min(yo, yo + d * 0.12), max(yo, yo + d * 0.12), top + 3.6, top + 4.1, "steel_dark")
    for k in range(0, int(length / 6.0), 2):
        x = -length / 2 + (k + 0.5) * length / int(length / 6.0)
        downpipe(b, M, x, yo + d * 0.1, -0.3, top + 3.6)
    pw = 1.6 * BRAND_RATIO
    R = M @ Matrix.Rotation(math.pi if d < 0 else 0.0, 4, "Z")
    for k in range(max(1, int(length / (pw + 8)))):
        xc = (k - (int(length / (pw + 8)) - 1) / 2) * (pw + 8)
        sign_quad(SG(sec), R, xc - pw / 2, xc + pw / 2, 3.0, 4.6, abs(yo) + 0.02, brand_rect((11, 13, 6, 0)[k % 4]))
    for x in (-length / 2, length / 2):
        box(b, M, x - 0.2, x + 0.2, min(0, back), max(0, back), -0.5, top + 0.6, "offwhite")
        sx = 1 if x > 0 else -1
        with flagged(b, FLAG_CLAD):
            box(b, M, min(x, x + sx * 3.2), max(x, x + sx * 3.2), min(back * 0.4, back), max(back * 0.4, back), -0.5, top + 1.2,
                "offwhite", "roof_grey")
        with flagged(b, FLAG_GLAZING):
            box(b, M, min(x + sx * 3.2, x + sx * 3.24), max(x + sx * 3.2, x + sx * 3.24), min(back * 0.55, back * 0.85),
                max(back * 0.55, back * 0.85), 1.0, top, "glass")
    if roof:
        n = int(length / 12) + 1
        for k in range(n):
            x = -length / 2 + k * length / (n - 1)
            box(b, M, x - 0.25, x + 0.25, back - d * 0.1, back + d * 0.3, top, top + 4.6, "steel_dark")
            beam(b, tr(M, (x, back, top + 4.6)), tr(M, (x, -d * 1.5, top + 3.4)), 0.25, 0.5, "steel_dark")
        q = [tr(M, (-length / 2 - 1, back + d * 0.3, top + 4.75)), tr(M, (length / 2 + 1, back + d * 0.3, top + 4.75)),
             tr(M, (length / 2 + 1, -d * 1.8, top + 3.6)), tr(M, (-length / 2 - 1, -d * 1.8, top + 3.6))]
        if d < 0:
            q = q[::-1]
        b.poly(q, [palette.uv("roof_grey")] * 4, False)
        b.poly(q[::-1], [palette.uv("white_paint")] * 4, False)
        # fascia with a brand
        R = M @ Matrix.Rotation(0 if d > 0 else math.pi, 4, "Z")
        pw = 0.75 * BRAND_RATIO
        npan = max(1, int((length - 4) / (pw + 1.0)))
        for k in range(npan):
            xc = (k - (npan - 1) / 2) * (pw + 1.0)
            sign_quad(SG(sec), R, xc - pw / 2, xc + pw / 2, top + 2.8, top + 3.55, -1.85 if d > 0 else 1.85,
                      brand_rect((3, 0, 8, 2)[k % 4]), flip=False)


def grandstand_detail(b, near, M, d, length, rows, back, top, roof):
    """Desktop only: what makes a stand read as built, not modelled: a glass
    balustrade and handrail along the front, aisle stairs with handrails up
    through the tiers, a lattice truss under the roof's leading edge with a
    fascia of real depth and floodlights, and a glazed hospitality row along
    the top with its rooms lit inside."""
    # front: a 1.1 m glass balustrade on a kerb, a steel handrail on posts
    yf = -d * 0.15
    box(b, M, -length / 2, length / 2, min(yf, yf - d * 0.2), max(yf, yf - d * 0.2), -0.5, 0.75, "concrete_dark")
    box(near, M, -length / 2, length / 2, yf - 0.012, yf + 0.012, 0.75, 1.75, "glass")
    box(near, M, -length / 2, length / 2, yf - 0.04, yf + 0.04, 1.75, 1.82, "galvanised")
    for k in range(int(length / 2.0) + 1):
        x = -length / 2 + k * 2.0
        box(near, M, x - 0.025, x + 0.025, yf - 0.025, yf + 0.025, 0.75, 1.75, "galvanised")
    # aisles: steps up through the tiers every 14 m, a handrail up the middle
    na = max(2, int(length / 14.0))
    for k in range(1, na):
        x = -length / 2 + k * length / na
        for r in range(rows):
            y0 = d * (r * 0.85); y1 = d * ((r + 1) * 0.85)
            z = 0.6 + r * 0.55
            box(b, M, x - 0.6, x + 0.6, min(y0, y1), max(y0, y1), z - 0.02, z + 0.02, "concrete_dark")
            box(b, M, x - 0.6, x + 0.6, min(y0, y0 + d * 0.42), max(y0, y0 + d * 0.42), z, z + 0.27, "concrete_dark")
        tube(near, tr(M, (x, 0.0, 1.5)), tr(M, (x, back, top + 1.0)), 0.025, "galvanised", 5)
    # hospitality row at the top: glazed rooms lit warm inside, a slab above
    yb0, yb1 = back - d * 2.6, back
    box(b, M, -length / 2 + 4, length / 2 - 4, min(yb0, yb1), max(yb0, yb1), top, top + 0.15, "concrete")
    with flagged(b, FLAG_GLAZING):
        box(b, M, -length / 2 + 4, length / 2 - 4, min(yb0, yb0 + d * 0.03), max(yb0, yb0 + d * 0.03), top + 0.15, top + 2.6, "glass_warm")
    box(b, M, -length / 2 + 4, length / 2 - 4, min(yb0, yb1), max(yb0, yb1), top + 2.6, top + 2.85, "concrete")
    if roof:
        # lattice truss along the leading edge: chords and diagonals
        yt = -d * 1.6
        zt0, zt1 = top + 2.7, top + 3.5
        tube(near, tr(M, (-length / 2, yt, zt0)), tr(M, (length / 2, yt, zt0)), 0.09, "steel_dark", 6)
        tube(near, tr(M, (-length / 2, yt, zt1)), tr(M, (length / 2, yt, zt1)), 0.09, "steel_dark", 6)
        nseg = int(length / 2.4)
        for k in range(nseg):
            xa = -length / 2 + k * length / nseg
            xb = -length / 2 + (k + 1) * length / nseg
            za, zb = (zt0, zt1) if k % 2 == 0 else (zt1, zt0)
            tube(near, tr(M, (xa, yt, za)), tr(M, (xb, yt, zb)), 0.045, "steel_dark", 4)
        # fascia with depth, and floodlights hung under it every 9 m
        box(b, M, -length / 2 - 1, length / 2 + 1, min(-d * 1.8, -d * 2.05), max(-d * 1.8, -d * 2.05), top + 3.35, top + 4.0, "roof_grey")
        for k in range(int(length / 9.0)):
            x = -length / 2 + 4.5 + k * 9.0
            box(near, M, x - 0.35, x + 0.35, -d * 1.5 - 0.2, -d * 1.5 + 0.2, top + 2.3, top + 2.65, "steel_dark")
            box(near, M, x - 0.3, x + 0.3, -d * 1.5 - 0.16, -d * 1.5 + 0.16, top + 2.27, top + 2.3, "lamp_cool")


def camera_tower(i, side, height=5.0):
    """A TV camera on a scaffold tower behind the barrier: four standards,
    ledgers and braces, a boarded platform with a rail, the camera under a
    small canopy."""
    lat = side * (LAP.wall_offset(i, side) + WALL_T + 3.5)
    M = frame_at(i, lat)
    b = P(sector_of_index(i), True)
    for x in (-0.9, 0.9):
        for y in (-0.9, 0.9):
            cyl(b, M, x, y, -0.3, height + 1.1, 0.024, 0.024, "galvanised", 5, caps=False)
    for z in (0.2, height * 0.5, height):
        for (xa, ya, xb, yb) in ((-0.9, -0.9, 0.9, -0.9), (-0.9, 0.9, 0.9, 0.9), (-0.9, -0.9, -0.9, 0.9), (0.9, -0.9, 0.9, 0.9)):
            tube(b, tr(M, (xa, ya, z)), tr(M, (xb, yb, z)), 0.024, "galvanised", 4)
    tube(b, tr(M, (-0.9, -0.9, 0.2)), tr(M, (0.9, -0.9, height * 0.5)), 0.02, "galvanised", 4)
    tube(b, tr(M, (0.9, 0.9, height * 0.5)), tr(M, (-0.9, 0.9, height)), 0.02, "galvanised", 4)
    box(b, M, -1.0, 1.0, -1.0, 1.0, height, height + 0.06, "wood")
    box(b, M, -1.0, 1.0, -1.0, -0.96, height + 0.9, height + 0.95, "marshal_orange")
    box(b, M, -0.25, 0.35, -side * 0.2 - 0.2, -side * 0.2 + 0.2, height + 1.1, height + 1.5, "steel_dark")
    cyl(b, M, 0.0, -side * 0.2, height + 0.06, height + 1.1, 0.04, 0.04, "steel_dark", 5, caps=False)
    box(b, M, -0.8, 0.8, -0.8, 0.8, height + 2.1, height + 2.16, "canvas")
    for x in (-0.75, 0.75):
        cyl(b, M, x, 0.75, height + 0.06, height + 2.1, 0.02, 0.02, "galvanised", 4, caps=False)


def paddock():
    """The paddock behind the pit garages: team marquees, vans and trucks,
    tyre racks and a few cabins, on the far side from the track."""
    rnd = random.Random(41)
    s0, s1, side = -125.0, 70.0, 1
    t = 0.0
    while t < (s1 - s0):
        i = I(s0 + t)
        base = LAP.wall_offset(i, side) + 9.0 + 16.0
        M = frame_at(i, side * (base + rnd.uniform(4.0, 7.0)))
        b = P(sector_of_index(i), True)
        kind = rnd.random()
        if kind < 0.4:
            # a marquee: frame, white canvas walls and a ridge roof
            w, dpt, h = rnd.uniform(5, 8), rnd.uniform(5, 7), 2.6
            box(b, M, -w / 2, w / 2, 0, side * dpt if side > 0 else 0, -0.1, h, "canvas")
            q = [tr(M, (-w / 2, 0, h)), tr(M, (w / 2, 0, h)), tr(M, (w / 2, side * dpt / 2, h + 1.4)), tr(M, (-w / 2, side * dpt / 2, h + 1.4))]
            b.poly(q if side < 0 else q[::-1], [palette.uv("canvas")] * 4, False)
            q = [tr(M, (-w / 2, side * dpt / 2, h + 1.4)), tr(M, (w / 2, side * dpt / 2, h + 1.4)), tr(M, (w / 2, side * dpt, h)), tr(M, (-w / 2, side * dpt, h))]
            b.poly(q if side < 0 else q[::-1], [palette.uv("canvas")] * 4, False)
            t += w + rnd.uniform(3, 6)
        elif kind < 0.8:
            # a van: body, cab, glass, wheels
            ln = rnd.uniform(5.2, 6.2)
            col = rnd.choice(["white_paint", "offwhite", "navy", "steel", "ember"])
            box(b, M, -ln / 2, ln / 2 - 1.2, side * 0.2, side * 2.2, 0.45, 2.6, col)
            box(b, M, ln / 2 - 1.2, ln / 2, side * 0.25, side * 2.15, 0.45, 1.8, col)
            box(b, M, ln / 2 - 1.15, ln / 2 + 0.01, side * 0.3, side * 2.1, 1.25, 1.75, "glass")
            for x in (-ln / 2 + 0.9, ln / 2 - 0.8):
                for y in (side * 0.25, side * 2.15):
                    box(b, M, x - 0.33, x + 0.33, y - 0.11, y + 0.11, 0.0, 0.66, "black_rubber")
            t += ln + rnd.uniform(2, 5)
        else:
            # tyre racks: stacks of slick tyres under a cover
            for k in range(4):
                for lvl in range(rnd.randint(3, 6)):
                    cyl(b, M, -1.5 + k * 0.75, side * 1.0, lvl * 0.3, lvl * 0.3 + 0.28, 0.33, 0.33, "black_rubber", 8, caps=True)
            t += 5.0


SCATTER = []


def scatter_plan():
    """Desktop: rocks and dry scrub on the land round the track, by a density
    map (value noise: clusters and bare stretches), kept off the track, the
    ponds and the water. place.gd draws them instanced from scatter.json with
    the scanned models in scatter.glb (build_scatter.py)."""
    rnd = random.Random(57)
    tries = 0
    while len(SCATTER) < 1400 and tries < 40000:
        tries += 1
        i = rnd.randrange(N)
        side = rnd.choice((1, -1))
        wo = LAP.wall_offset(i, side)
        o = side * (wo + 3.0 + rnd.random() ** 1.6 * 160.0)
        (x, y), (lx, ly) = LAP.xy[i], LAP.left[i]
        px, py = x + lx * o, y + ly * o
        dens = _vnoise(px / 90.0, py / 90.0, 5) * 0.7 + _vnoise(px / 23.0, py / 23.0, 9) * 0.3
        if rnd.random() > smoothstep(0.42, 0.75, dens):
            continue
        if land_sd(px, py) < 6 or not clear_of_track(px, py, 2.0):
            continue
        if any(abs(px - p_[0]) < p_[2] / 2 + 6 and abs(py - p_[1]) < p_[3] / 2 + 6 for p_ in PONDS):
            continue
        g = h_base(px, py)
        kind = 2 if rnd.random() < 0.45 else rnd.randrange(2)
        sc = rnd.uniform(0.35, 1.0) if kind < 2 else rnd.uniform(0.7, 1.4)
        if kind < 2 and rnd.random() < 0.08:
            sc *= 2.2
        SCATTER.append([round(px, 2), round(g - 0.05 * sc, 3), round(-py, 2), round(rnd.random() * 6.283, 3), round(sc, 3), kind])


def power_line():
    """A transmission line across the flats east of the island: lattice
    pylons every 300 m and three conductors sagging between them."""
    pts = []
    x0, y0, x1, y1 = 1500.0, -1700.0, 1300.0, 1900.0
    n = 13
    for k in range(n):
        t = k / (n - 1)
        pts.append((x0 + (x1 - x0) * t, y0 + (y1 - y0) * t))
    b = mb("powerline", "props", bake=False)
    yaw = math.atan2(y1 - y0, x1 - x0)
    tips = []
    for (x, y) in pts:
        g = h_base(x, y)
        M = world_frame(x, y, g, yaw)
        H = 34.0
        legs = [(-3, -3), (3, -3), (3, 3), (-3, 3)]
        for (lx, ly) in legs:
            tube(b, tr(M, (lx, ly, 0)), tr(M, (lx * 0.25, ly * 0.25, H)), 0.18, "galvanised", 4)
        for z in (8.0, 16.0, 24.0):
            f = 1 - 0.75 * z / H
            for a_, c_ in ((0, 1), (1, 2), (2, 3), (3, 0)):
                p0 = tr(M, (legs[a_][0] * f, legs[a_][1] * f, z)); p1 = tr(M, (legs[c_][0] * f, legs[c_][1] * f, z))
                tube(b, p0, p1, 0.08, "galvanised", 4)
        for zc, half in ((H - 2.0, 7.0), (H - 8.0, 9.0)):
            tube(b, tr(M, (0, -half, zc)), tr(M, (0, half, zc)), 0.15, "galvanised", 4)
        tips.append([tr(M, (0, -7.0, H - 2.6)), tr(M, (0, 7.0, H - 2.6)), tr(M, (0, 9.0, H - 8.6))])
    # a service road along the line, with a lamp every 90 m: distant lights
    # at dusk, beyond the flats
    rb = mb("farroad", "props", bake=False)
    ox, oy = -math.sin(yaw) * 70.0, math.cos(yaw) * 70.0
    for k in range(len(pts) - 1):
        (xa, ya), (xb, yb) = pts[k], pts[k + 1]
        for t0 in range(0, 300, 30):
            ta, tb = t0 / 300.0, (t0 + 30) / 300.0
            p0 = (xa + (xb - xa) * ta + ox, ya + (yb - ya) * ta + oy)
            p1 = (xa + (xb - xa) * tb + ox, ya + (yb - ya) * tb + oy)
            M = world_frame(p0[0], p0[1], h_base(*p0) + 0.05, yaw)
            ln = math.dist(p0, p1)
            box(rb, M, 0, ln, -3.5, 3.5, -0.3, 0.0, "asphalt_old")
            if t0 % 90 == 0:
                cyl(rb, M, 0.0, 4.2, 0.0, 9.0, 0.12, 0.08, "galvanised", 5, caps=False)
                box(rb, M, -0.35, 0.35, 3.0, 4.2, 9.0, 9.2, "steel_dark")
                box(rb, M, -0.3, 0.3, 3.1, 3.9, 8.97, 9.0, "lamp_warm")
    for k in range(len(tips) - 1):
        for c in range(3):
            a_, c_ = tips[k][c], tips[k + 1][c]
            seg = 10
            prev = a_
            for m in range(1, seg + 1):
                t = m / seg
                p = a_.lerp(c_, t) - Vector((0, 0, 6.0 * 4 * t * (1 - t)))
                tube(b, prev, p, 0.035, "steel_dark", 3)
                prev = p


def front_sign(sg, M, d, x0, x1, z0, z1, off, rect):
    """A sign on a building face that looks towards the track (-d * y in M)."""
    R = M @ Matrix.Rotation(math.pi if d > 0 else 0.0, 4, "Z")
    xa, xb = (-x1, -x0) if d > 0 else (x0, x1)
    sign_quad(sg, R, xa, xb, z0, z1, off, rect)


def downpipe(b, M, x, y, z0, z1):
    cyl(b, M, x, y, z0, z1, 0.055, 0.055, "steel_dark", 6 if HI else 4, caps=False)


def pit_building(s0, s1, side):
    """Pit garages with roller doors between concrete piers, team boards,
    a hospitality floor of glazing with a balcony, a parapet with roof plant,
    and the race control tower."""
    im = I((s0 + s1) / 2)
    sec = sector_of_index(im)
    b = P(sec)
    sg = SG(sec)
    length = (s1 - s0) % L
    off = LAP.wall_offset(im, side) + 9.0
    M = frame_at(im, side * off)
    d = side
    depth = 16.0
    y_in, y_out = (0, depth) if d > 0 else (-depth, 0)
    # the shell: clad walls, a block plinth
    with flagged(b, FLAG_CLAD):
        box(b, M, -length / 2, length / 2, y_in, y_out, 4.5, 7.6, "offwhite", "roof_grey")
    def Y(a, b_):   # a band in front of the face, a to b_ metres towards the track
        return (-d * b_, -d * a) if d > 0 else (a, b_)

    def B(a, b_):   # a band behind the face, a to b_ metres into the building
        return (d * a, d * b_) if d > 0 else (d * b_, d * a)

    # ground floor: real garages, 7 m deep, behind the door line. The block
    # shell starts at the garages' back wall; in front of it each garage is
    # its own room (party walls, a ceiling, a floor), so an open door shows
    # depth, light and kit instead of a painted plane.
    GD = 7.0
    ng = int(length / 6.5)
    bay = length / ng
    with flagged(b, FLAG_BLOCK):
        box(b, M, -length / 2, length / 2, *B(GD, depth), -0.5, 4.5, "concrete", "roof_grey")
        box(b, M, -length / 2, length / 2, *B(0.0, GD), 4.0, 4.5, "concrete")     # slab over the garages
        for xe in (-length / 2, length / 2 - 0.3):
            box(b, M, xe, xe + 0.3, *B(0.0, GD), -0.5, 4.5, "concrete")          # end walls
    for k in range(ng + 1):
        x = -length / 2 + k * bay
        box(b, M, x - 0.15, x + 0.15, *B(0.0, GD), -0.2, 4.0, "white_paint")   # party walls
    box(b, M, -length / 2, length / 2, *B(0.0, GD), -0.2, 0.02, "concrete_dark")   # epoxy floor
    with flagged(b, FLAG_CLAD):
        box(b, M, -length / 2, length / 2, *B(GD - 0.05, GD), 0.0, 4.0, "white_paint")   # garage back walls
    # parapet, coping and roof plant
    box(b, M, -length / 2 - 0.1, length / 2 + 0.1, -d * 0.1 if d > 0 else -0.25, 0.25 if d > 0 else d * -0.1, 7.6, 8.3, "white_paint")
    box(b, M, -length / 2 - 0.1, length / 2 + 0.1, depth - 0.25 if d > 0 else -depth, depth if d > 0 else -depth + 0.25, 7.6, 8.3, "white_paint")
    rnd = random.Random(12)
    for k in range(int(length / 18)):
        x = -length / 2 + 9 + k * 18 + rnd.uniform(-2, 2)
        yy = d * rnd.uniform(5, 11)
        with flagged(b, FLAG_LOUVRE):
            box(b, M, x - 1.4, x + 1.4, yy - 1.0, yy + 1.0, 7.6, 8.9, "galvanised", "steel_dark")
        if HI:
            cyl(b, M, x, yy, 8.9, 9.1, 0.7, 0.7, "steel_dark", 10)
    # garages: piers, roller doors, team boards and numbers
    ng = int(length / 6.5)
    bay = length / ng
    for k in range(ng + 1):
        x = -length / 2 + k * bay
        box(b, M, x - 0.35, x + 0.35, -d * 0.35 if d > 0 else 0.0, 0.0 if d > 0 else 0.35, -0.2, 4.5, "concrete")
    for k in range(ng):
        x = -length / 2 + (k + 0.5) * bay
        open_ = k % 4 == 1
        with flagged(b, FLAG_ROLLER):
            if open_:   # half open: the lit garage shows under it
                box(b, M, x - 2.6, x + 2.6, -d * 0.12 if d > 0 else 0.02, -0.02 if d > 0 else 0.12, 2.4, 4.0, "offwhite")
            else:
                box(b, M, x - 2.6, x + 2.6, -d * 0.12 if d > 0 else 0.02, -0.02 if d > 0 else 0.12, 0.0, 4.0,
                    "offwhite" if k % 3 else "galvanised")
        # every garage has its strip lights; the open ones show their kit
        for xl in (x - 1.4, x + 1.4):
            box(b, M, xl - 0.08, xl + 0.08, *B(0.8, GD - 0.8), 3.86, 4.0, "lamp_warm")
        if open_:
            r2 = random.Random(100 + k)
            # tool chests along the back wall, a bench, wall cabinets
            xc = x - 2.5
            while xc < x + 1.2:
                w = r2.choice((0.7, 0.9, 1.1))
                box(b, M, xc, xc + w - 0.04, *B(GD - 0.65, GD - 0.05), 0.0, r2.choice((0.95, 1.05, 1.3)),
                    r2.choice(("navy", "ember", "steel_dark", "nav_red")), "steel")
                xc += w
            box(b, M, x - 2.5, x + 2.5, *B(GD - 0.4, GD - 0.05), 1.9, 2.6, "offwhite", "steel")
            box(b, M, x - 2.5, x + 2.5, *B(GD - 0.06, GD - 0.04), 2.7, 3.5, "screen")   # team wall graphic
            # tyre sets on a rack and a tyre warmer stack
            for t2 in range(4):
                cyl(b, M, x + 1.7, d * (GD - 1.0), 0.02 + t2 * 0.27, 0.27 + t2 * 0.27, 0.33, 0.33,
                    "black_rubber", 10 if HI else 6)
                cyl(b, M, x + 1.7, d * (GD - 1.75), 0.02 + t2 * 0.27, 0.27 + t2 * 0.27, 0.33, 0.33,
                    "black_rubber", 10 if HI else 6)
            if HI:
                # an air line reel, a trolley jack and a car cover hump on the floor
                cyl(b, M, x - 2.2, d * 3.0, 2.6, 2.75, 0.25, 0.25, "yellow", 10)
                box(b, M, x - 0.6, x + 0.2, *B(2.0, 3.2), 0.02, 0.22, "nav_red", "steel_dark")
                box(b, M, x - 1.0, x + 1.0, *B(3.2, 6.0), 0.02, 0.9, "canvas", "canvas")
        # door head box
        box(b, M, x - 2.7, x + 2.7, -d * 0.4 if d > 0 else 0.0, 0.0 if d > 0 else 0.4, 4.0, 4.5, "steel_dark")
        # team board above the door, garage number beside it
        front_sign(sg, M, d, x - 2.0, x + 2.0, 4.02, 4.02 + 4.0 / BRAND_RATIO, 0.42, brand_rect((k * 5 + 2) % 16))
        if HI:
            # the board has depth: a steel tray behind the print, with a lip
            box(b, M, x - 2.06, x + 2.06, -d * 0.41 - 0.04 if d > 0 else 0.37, -d * 0.41 if d > 0 else 0.41,
                3.98, 4.06 + 4.0 / BRAND_RATIO, "steel_dark")
        front_sign(sg, M, d, x + 2.0, x + 2.5, 3.3, 3.8, 0.37, tile_rect(marshal_tile(k % 10 + 1)))
    # hospitality floor: glazing band, slab edge and balcony
    with flagged(b, FLAG_GLAZING):
        box(b, M, -length / 2 + 0.3, length / 2 - 0.3, -d * 0.04 if d > 0 else 0.0, 0.0 if d > 0 else 0.04, 5.0, 7.0, "glass")
    q = [tr(M, (-length / 2, 0, 4.72)), tr(M, (length / 2, 0, 4.72)), tr(M, (length / 2, -d * 3.2, 4.6)), tr(M, (-length / 2, -d * 3.2, 4.6))]
    if d > 0:
        q = q[::-1]
    b.poly(q, [palette.uv("concrete")] * 4, False)
    b.poly(q[::-1], [palette.uv("steel_dark")] * 4, False)
    box(b, M, -length / 2, length / 2, -d * 3.25 if d > 0 else 3.05, -d * 3.05 if d > 0 else 3.25, 4.35, 4.72, "ember")
    # balustrade: glass panes between posts, a handrail
    rail_y = -d * 3.1
    box(b, M, -length / 2, length / 2, rail_y - 0.015, rail_y + 0.015, 4.72, 5.75, "glass")
    box(b, M, -length / 2, length / 2, rail_y - 0.05, rail_y + 0.05, 5.75, 5.82, "galvanised")
    if HI:
        for k in range(int(length / 2.0) + 1):
            x = -length / 2 + k * 2.0
            box(b, M, x - 0.03, x + 0.03, rail_y - 0.03, rail_y + 0.03, 4.72, 5.75, "galvanised")
    # gutters and downpipes on the track face
    box(b, M, -length / 2, length / 2, -d * 0.4 if d > 0 else 0.0, 0.0 if d > 0 else 0.4, 7.45, 7.6, "steel_dark")
    for k in range(0, ng + 1, 3):
        x = -length / 2 + k * bay + 0.5
        downpipe(b, M, x, -d * 0.45, 4.5, 7.45)
    # a cantilevered canopy over the balcony: a thin roof plate with a deep
    # fascia, slim steel columns on the balcony edge, sun fins on the glass.
    # It shades the glazing and the doors, so the face is no longer one flat box.
    box(b, M, -length / 2 - 0.2, length / 2 + 0.2, *Y(-0.3, 4.3), 8.05, 8.2, "steel_dark", "roof_grey")
    box(b, M, -length / 2 - 0.2, length / 2 + 0.2, *Y(4.1, 4.3), 7.75, 8.4, "white_paint")
    for xe in (-length / 2 - 0.2, length / 2):
        box(b, M, xe, xe + 0.2, *Y(-0.3, 4.3), 7.75, 8.4, "white_paint")
    for k in range(0, ng + 1, 2):
        x = -length / 2 + k * bay
        cyl(b, M, x, -d * 3.55, 4.72, 8.05, 0.09, 0.09, "galvanised", 8 if HI else 4, caps=False)
    if HI:
        for k in range(int(length / 3.0) + 1):
            x = -length / 2 + k * 3.0
            box(b, M, x - 0.05, x + 0.05, *Y(0.0, 0.5), 4.72, 7.45, "white_paint")
        for k in range(int(length / 4.0)):
            x = -length / 2 + 2.0 + k * 4.0
            box(b, M, x - 0.25, x + 0.25, *Y(2.2, 2.5), 7.98, 8.05, "lamp_warm")
    # race control tower at the end
    x = length / 2 - 8
    ty0, ty1 = (2, 14) if d > 0 else (-14, -2)
    with flagged(b, FLAG_CLAD):
        box(b, M, x - 6, x + 6, ty0, ty1, 7.5, 11.0, "white_paint", "roof_grey")
        box(b, M, x - 6.3, x + 6.3, ty0 - 0.3, ty1 + 0.3, 15.0, 16.0, "white_paint", "roof_grey")
    with flagged(b, FLAG_GLAZING):
        box(b, M, x - 5.9, x + 5.9, ty0 + 0.1, ty1 - 0.1, 11.0, 15.0, "glass")
    box(b, M, x - 6.2, x + 6.2, ty0 - 0.2, ty1 + 0.2, 10.85, 11.05, "steel_dark")
    cyl(b, M, x + 4.0, (ty0 + ty1) / 2, 16.0, 22.0, 0.06, 0.04, "galvanised", 5, caps=False)
    box(b, M, x - 1.0, x + 1.0, (ty0 + ty1) / 2 - 1.0, (ty0 + ty1) / 2 + 1.0, 16.0, 17.2, "galvanised")
    front_sign(sg, M, d, x - 1.5, x + 1.5, 7.9, 10.9, -ty0 + 0.02 if d > 0 else ty1 + 0.02, tile_rect(TILE["RACE CONTROL"]))
    pw = 0.6 * BRAND_RATIO
    for k, xc in enumerate((-length / 2 + 8, -length / 2 + 40, -length / 2 + 72)):
        if xc + pw / 2 < x - 7:
            front_sign(sg, M, d, xc - pw / 2, xc + pw / 2, 7.68, 8.28, 0.27, brand_rect((8, 3, 12)[k]))
    # pit wall roof stands on top of the wall
    wo = LAP.wall_offset(im, side)
    for k in range(int(length / 14)):
        ii = I(s0 + 7 + k * 14)
        M2 = frame_at(ii, side * (wo + WALL_T + 1.2))
        bb = P(sector_of_index(ii), True)
        for x2 in (-2.5, 2.5):
            cyl(bb, M2, x2, 0, -0.2, 3.2, 0.06, 0.06, "steel", 6, caps=False)
        box(bb, M2, -3.0, 3.0, -1.6, 1.6, 3.2, 3.35, "navy")
        box(bb, M2, -2.6, 2.6, -1.0, 1.0, 0.0, 1.1, "steel_dark", "screen_lit")
        if HI:
            box(bb, M2, -2.4, 2.4, -0.12, 0.12, 3.12, 3.2, "steel_dark")
            box(bb, M2, -2.3, 2.3, -0.05, 0.05, 3.1, 3.12, "lamp_cool")


def marshal_and_board_plan():
    t1 = S("T1 Gantry", 0.0)
    distance_boards(t1, 1)
    distance_boards(S("T6 Brine Hook", 0.0), -1 if False else 1)
    distance_boards(S("T4 Brine S", 0.0), 1)
    distance_boards(S("T2 Saltbowl", 0.0), 1)
    posts = [("T1 Gantry", 0.9, 1), ("Causeway entry", 0.6, -1), ("Causeway exit", 0.8, -1), ("T2 Saltbowl", 0.45, 1),
             ("Island run", 0.5, 1), ("T3 Kink", 0.4, -1), ("Pan Crest", 0.75, 1), ("T5 Brine S", 0.2, 1),
             ("T6 Brine Hook", 0.6, 1), ("Works run", 0.6, -1)]
    for n, (nm, fr, side) in enumerate(posts, 1):
        marshal_post(I(S(nm, fr)), side, n)


def light_plan():
    s = S("Start straight", 0.02)
    end = S("T1 Gantry", 0.5)
    t = 0.0
    span = (end - s) % L
    while t < span:
        i = I(s + t)
        light_pole(i, -1)
        light_pole(I(s + t + 22), 1)
        t += 44.0
    # causeway: standard lamps both sides
    c0, c1 = S("Causeway entry", 0.2), S("Causeway exit", 0.9)
    t = 0.0
    span = (c1 - c0) % L
    k = 0
    while t < span:
        light_pole(I(c0 + t), 1 if k % 2 else -1, 11.0)
        t += 32.0
        k += 1
    for nm, fr, side in (("T6 Brine Hook", 0.2, 1), ("T6 Brine Hook", 0.8, 1), ("T2 Saltbowl", 0.3, 1),
                         ("T2 Saltbowl", 0.6, 1), ("T2 Saltbowl", 0.85, 1), ("Works run", 0.3, 1), ("T4 Brine S", 0.5, 1)):
        light_pole(I(S(nm, fr)), side, 15.0)


def salt_heap(x, y, r, h, sec=None):
    sec = sector_at(x, y) if sec is None else sec
    b = mb("s%02d_heaps" % sec, "ground_salt", smooth=True)
    M = world_frame(x, y, h_base(x, y) - 0.3, 0)
    prof = [(r * 1.08, -0.2), (r, h * 0.04), (r * 0.75, h * 0.3), (r * 0.5, h * 0.58), (r * 0.25, h * 0.85),
            (r * 0.08, h * 0.98), (0.01, h)]
    seg = 20 if HI else 12
    uvs = []
    rings = []
    rnd = random.Random(int(x * 7 + y))
    ph = rnd.random() * 6.0
    for rr, z in prof:
        ring = []
        for k in range(seg):
            a = 2 * math.pi * k / seg
            wob = 1.0 + (0.1 * math.sin(a * 3 + ph) + 0.05 * math.sin(a * 7 + ph * 2)) * (1 - max(z, 0) / h)
            ring.append(tr(M, (math.cos(a) * rr * wob, math.sin(a) * rr * wob, z)))
        rings.append(ring)
    for a, c in zip(rings[:-1], rings[1:]):
        for k in range(seg):
            k2 = (k + 1) % seg
            q = [a[k], a[k2], c[k2], c[k]]
            b.poly(q, [(p[0] / 8, p[1] / 8) for p in q])


def shed(x, y, yaw, w, d, h, sec=None):
    """A salt works shed: corrugated walls on a block plinth, a corrugated
    roof with ridge cap, gutters and downpipes, roller doors and a personnel
    door in the gable, clerestory windows with frames and sills, louvres,
    lamps and a store sign. Corrugation is UV-mapped in metres (1024 px/m)."""
    sec = sector_at(x, y) if sec is None else sec
    M = world_frame(x, y, h_base(x, y) - 0.2, yaw)
    b = P(sec)
    sg = SG(sec)
    cb = mb("s%02d_corrugated" % sec, "props_corrugated")
    rnd = random.Random(int(x * 13 + y * 7))
    pl = 0.7   # plinth height
    pts = [(-w / 2, -d / 2), (w / 2, -d / 2), (w / 2, d / 2), (-w / 2, d / 2)]
    for k in range(4):
        a, c = pts[k], pts[(k + 1) % 4]
        ln = math.hypot(c[0] - a[0], c[1] - a[1])
        q = [tr(M, (a[0], a[1], pl)), tr(M, (c[0], c[1], pl)), tr(M, (c[0], c[1], h)), tr(M, (a[0], a[1], h))]
        cb.poly(q, [(0, pl), (ln, pl), (ln, h), (0, h)], False)
    with flagged(b, FLAG_BLOCK):
        box(b, M, -w / 2 - 0.06, w / 2 + 0.06, -d / 2 - 0.06, d / 2 + 0.06, -0.3, pl, "concrete")
    ridge = h + d * 0.22
    slope = math.hypot(d / 2 + 0.6, ridge - h + 0.15)
    for sx in (-1, 1):
        q = [tr(M, (sx * w / 2, -d / 2, h)), tr(M, (sx * w / 2, d / 2, h)), tr(M, (sx * w / 2, 0, ridge))]
        if sx < 0:
            q = q[::-1]
            cb.poly(q, [(d, h), (0, h), (d / 2, ridge)], False)
        else:
            cb.poly(q, [(0, h), (d, h), (d / 2, ridge)], False)
    # roof: corrugated sheets with their ribs running down the slope
    for sy in (-1, 1):
        q = [tr(M, (-w / 2 - 0.5, sy * (d / 2 + 0.6), h - 0.15)), tr(M, (w / 2 + 0.5, sy * (d / 2 + 0.6), h - 0.15)),
             tr(M, (w / 2 + 0.5, 0, ridge)), tr(M, (-w / 2 - 0.5, 0, ridge))]
        uv = [(0, 0), (w + 1, 0), (w + 1, slope), (0, slope)]
        if sy > 0:
            q = q[::-1]; uv = uv[::-1]
        cb.poly(q, uv, False)      # the material draws both faces
        # gutter and downpipes on each eave
        gy = sy * (d / 2 + 0.68)
        box(b, M, -w / 2 - 0.5, w / 2 + 0.5, gy - 0.09, gy + 0.09, h - 0.32, h - 0.14, "galvanised")
        for gx in (-w / 2 - 0.2, 0.0 if w > 30 else None, w / 2 + 0.2):
            if gx is not None:
                downpipe(b, M, gx, sy * (d / 2 + 0.1), 0.0, h - 0.3)
        # clerestory windows: frame, glass set back, sill
        nwin = int(w / 6)
        for k in range(nwin):
            wx = -w / 2 + (k + 0.5) * w / nwin
            fy = sy * (d / 2)
            box(b, M, wx - 0.75, wx + 0.75, fy - 0.07, fy + 0.07, h - 2.2, h - 1.1, "steel_dark")
            with flagged(b, FLAG_GLAZING):
                box(b, M, wx - 0.65, wx + 0.65, fy - 0.03 if sy > 0 else fy - 0.04, fy + 0.04 if sy > 0 else fy + 0.03,
                    h - 2.1, h - 1.2, "glass")
            box(b, M, wx - 0.8, wx + 0.8, fy - 0.14, fy + 0.14, h - 2.28, h - 2.2, "galvanised")
        # wall lamps
        for k in range(2):
            lx = (-0.25 + k * 0.5) * w
            box(b, M, lx - 0.2, lx + 0.2, sy * (d / 2) - 0.25, sy * (d / 2) + 0.25, 4.4, 4.6, "steel_dark")
            box(b, M, lx - 0.16, lx + 0.16, sy * (d / 2) - 0.2, sy * (d / 2) + 0.2, 4.36, 4.4, "lamp_warm")
    # ridge cap and corner flashings
    box(b, M, -w / 2 - 0.5, w / 2 + 0.5, -0.25, 0.25, ridge - 0.05, ridge + 0.08, "galvanised")
    for cx_, cy_ in pts:
        box(b, M, cx_ - 0.1, cx_ + 0.1, cy_ - 0.1, cy_ + 0.1, pl, h, "offwhite")
    # the gable end facing -x: a roller door with its hood and guides, a
    # personnel door with a frame and a sign, louvres up high
    gx = -w / 2
    door_w = min(6.0, d * 0.45)
    dh = min(5.5, h - 1.6)
    with flagged(b, FLAG_ROLLER):
        box(b, M, gx - 0.12, gx + 0.02, -door_w / 2, door_w / 2, 0.0, dh, "galvanised" if rnd.random() < 0.5 else "offwhite")
    box(b, M, gx - 0.55, gx + 0.0, -door_w / 2 - 0.1, door_w / 2 + 0.1, dh, dh + 0.6, "steel_dark")
    for sy in (-1, 1):
        box(b, M, gx - 0.2, gx + 0.0, sy * door_w / 2 - 0.1, sy * door_w / 2 + 0.1, 0.0, dh, "steel_dark")
    py0 = door_w / 2 + 1.2
    box(b, M, gx - 0.1, gx + 0.0, py0, py0 + 1.1, 0.0, 2.25, "steel_dark")      # frame
    box(b, M, gx - 0.06, gx + 0.0, py0 + 0.08, py0 + 1.02, 0.0, 2.15, "navy")     # door leaf, 0.94 x 2.15 m
    box(b, M, gx - 0.4, gx + 0.0, py0 - 0.2, py0 + 1.3, 2.35, 2.45, "galvanised")  # canopy
    R = M @ Matrix.Rotation(-math.pi / 2, 4, "Z")
    sign_quad(sg, R, -(py0 + 1.0), -(py0 + 0.1), 2.55, 3.45, gx - 0.03, tile_rect(TILE["EXIT"]), flip=True)
    sign_quad(sg, R, -0.7, 0.7, dh + 0.75, dh + 2.15, gx - 0.03, tile_rect(TILE["SALT STORE"]), flip=True)
    with flagged(b, FLAG_LOUVRE):
        box(b, M, gx - 0.08, gx + 0.0, -1.2, 1.2, h + 0.4, h + 1.4, "galvanised")
    return M


def silo(x, y, r, h):
    """A salt silo: ringed shell, cone roof with a vent and handrail, legs
    on a slab, a caged ladder and a discharge hopper."""
    sec = sector_at(x, y)
    b = P(sec)
    M = world_frame(x, y, h_base(x, y) - 0.2, 0)
    seg = 16 if HI else 10
    lift = 4.0
    with flagged(b, FLAG_CLAD):
        cyl(b, M, 0, 0, lift, h, r, r, "galvanised", seg, caps=False)
    cyl(b, M, 0, 0, h, h + r * 0.45, r + 0.05, 0.5, "galvanised", seg)
    cyl(b, M, 0, 0, h + r * 0.45, h + r * 0.45 + 0.6, 0.3, 0.3, "steel_dark", 8)
    cyl(b, M, 0, 0, lift - 2.2, lift, 0.4, r, "galvanised", seg, caps=False)      # hopper cone
    for zr in ([lift + 0.1 + k * (h - lift) / 4 for k in range(5)] if HI else [lift + 0.1, h - 0.1]):
        cyl(b, M, 0, 0, zr, zr + 0.12, r + 0.04, r + 0.04, "steel_dark", seg, caps=False)
    for k in range(4):
        a = k * math.pi / 2 + math.pi / 4
        cyl(b, M, math.cos(a) * r * 0.85, math.sin(a) * r * 0.85, -0.3, lift + 0.4, 0.2, 0.2, "steel_dark", 6, caps=False)
    box(b, M, -r - 0.6, r + 0.6, -r - 0.6, r + 0.6, -0.5, 0.15, "concrete")
    # caged ladder up the side
    lx = r + 0.25
    for yy in (-0.25, 0.25):
        box(b, M, lx - 0.03, lx + 0.03, yy - 0.03, yy + 0.03, 0.3, h + 0.6, "galvanised")
    if HI:
        for zz in range(2, int(h), 1):
            box(b, M, lx - 0.02, lx + 0.02, -0.25, 0.25, zz, zz + 0.04, "galvanised")
        for zz in range(3, int(h), 2):
            for k in range(5):
                a = math.pi * (k / 4.0) - math.pi / 2
                box(b, M, lx + 0.35 + math.cos(a) * 0.35 - 0.02, lx + 0.35 + math.cos(a) * 0.35 + 0.02,
                    math.sin(a) * 0.35 - 0.02, math.sin(a) * 0.35 + 0.02, zz, zz + 1.6, "galvanised")
    box(b, M, -r - 0.05, r + 0.05, -0.15, 0.15, h * 0.62, h * 0.62 + 0.8, "ember")


def conveyor(p0, p1, width=1.6):
    sec = sector_at(p0[0], p0[1])
    b = P(sec)
    beam(b, p0, p1, width, 0.9, "conveyor")
    d = Vector(p1) - Vector(p0)
    n = max(2, int(d.length / 14))
    for k in range(1, n):
        p = Vector(p0) + d * (k / n)
        g = h_base(p.x, p.y) - 0.3
        beam(b, (p.x, p.y, g), (p.x, p.y, p.z - 0.4), 0.35, 0.35, "rust")


def pipeline(points, z_off=1.2, r=0.45):
    for a, c in zip(points[:-1], points[1:]):
        sec = sector_at((a[0] + c[0]) / 2, (a[1] + c[1]) / 2)
        b = P(sec)
        za = h_base(*a) + z_off
        zc = h_base(*c) + z_off
        tube(b, (a[0], a[1], za + r), (c[0], c[1], zc + r), r, "pipe_cream", 10 if HI else 6)
        tube(b, (a[0], a[1], za + r * 2.6), (c[0], c[1], zc + r * 2.6), r * 0.55, "pipe_red", 8 if HI else 6)
        n = max(1, int(math.dist(a, c) / 9))
        for k in range(n + 1):
            t = k / n
            x, y = a[0] + (c[0] - a[0]) * t, a[1] + (c[1] - a[1]) * t
            g = h_base(x, y) - 0.3
            zz = za + (zc - za) * t
            box(b, world_frame(x, y, g, math.atan2(c[1] - a[1], c[0] - a[0])), -0.2, 0.2, -0.8, 0.8, 0, zz - g + 0.1, "concrete")


def clear_of_track(x, y, margin):
    i, d = nearest(x, y)
    return d > max(LAP.wall_offset(i, 1), LAP.wall_offset(i, -1)) + margin and not shortcuts.near_cut(x, y, margin)


def works_plan():
    """Salt works on the west mainland and around the hairpin."""
    rnd = random.Random(9)
    sheds = [(-230, -120, 0.3, 46, 22, 9), (-260, -40, 0.3, 36, 18, 8), (-205, -205, 1.2, 40, 20, 10),
             (-300, 60, 0.0, 30, 16, 7), (130, -250, -0.5, 34, 18, 8), (-120, 140, 1.57, 28, 14, 7)]
    for k, (x, y, yaw, w, d, h) in enumerate(sheds):
        if clear_of_track(x, y, 45):
            M = shed(x, y, yaw, w, d, h)
            # the works' name painted on both long walls
            sec = sector_at(x, y)
            for side in (-1, 1):
                R = M if side > 0 else M @ Matrix.Rotation(math.pi, 4, "Z")
                sign_quad(SG(sec), R, -w * 0.4, w * 0.4, h * 0.55, h * 0.55 + w * 0.8 / BRAND_RATIO, d / 2 + 0.12,
                          brand_rect(5 if k % 2 == 0 else 7))
    heaps = [(-330, -230, 26, 17), (-380, -170, 22, 14), (-300, -300, 30, 19), (-170, -300, 18, 11),
             (210, -40, 14, 8), (360, 20, 16, 9)]
    for x, y, r, h in heaps:
        if clear_of_track(x, y, r + 12):
            salt_heap(x, y, r, h)
    # heaps on the crest ridge beside the road: the "salt heap ridge"
    ic = I(S("Pan Crest", 0.52))
    for side, fwd, r, h in ((1, -40, 14, 7), (-1, 25, 17, 9), (1, 55, 12, 6), (-1, -70, 13, 6)):
        i = I(S("Pan Crest", 0.52) + fwd)
        wo = LAP.wall_offset(i, side)
        (x, y), (lx, ly) = LAP.xy[i], LAP.left[i]
        o = side * (wo + r + 10)
        salt_heap(x + lx * o, y + ly * o, r, h + max(0.0, LAP.h[i] - h_base(x + lx * o, y + ly * o)) * 0.6)
    for x, y in ((-190, -160), (-205, -150), (-250, -80)):
        if clear_of_track(x, y, 12):
            silo(x, y, 4.0, 16.0)
    conveyor((-215, -130, 9.5), (-310, -215, 18.0))
    conveyor((-262, -45, 8.0), (-365, -160, 14.0))
    # pipeline along the shore
    pipeline([(-150, 260), (-110, 120), (-70, -20), (-60, -110), (-20, -260), (120, -330), (330, -260)])
    # pump houses by the ponds
    for (px, py, pw, ph, rot, z) in PONDS[::3]:
        x = px + math.cos(rot) * (pw / 2 + 4); y = py + math.sin(rot) * (pw / 2 + 4)
        if clear_of_track(x, y, 10):
            M = world_frame(x, y, h_base(x, y) - 0.1, rot)
            b = P(sector_at(x, y), True)
            box(b, M, -1.6, 1.6, -1.6, 1.6, 0, 2.6, "offwhite", "roof_grey")
            tube(b, tr(M, (0, 0, 0.6)), tr(M, (-6, 0, 0.6)), 0.18, "pipe_red", 6)


def turbine_tower(x, y, hub_h, sec_name="turbines"):
    b = mb(sec_name, "props", bake=False)
    g = h_base(x, y)
    M = world_frame(x, y, min(g, 0.6) - 0.5, math.atan2(SUN_H.y, SUN_H.x))
    seg = 14 if HI else 10
    base_z = min(g, 0.6)
    if g < 0.3:
        # offshore platform
        cyl(b, M, 0, 0, -3, 2.4, 4.2, 4.2, "concrete", seg)
        cyl(b, M, 0, 0, 2.4, 3.0, 3.6, 3.6, "yellow", seg)
    top = hub_h - base_z + 0.5
    cyl(b, M, 0, 0, 0, top - 2.0, 2.3, 1.35, "turbine_white", seg, caps=False)
    # nacelle facing the sun (wind)
    box(b, M, -3.2, 5.8, -1.6, 1.6, top - 2.6, top + 0.8, "turbine_white")
    cyl(b, M, -3.0, 0, top + 0.8, top + 1.0, 0.1, 0.1, "nav_red", 6)


ROTORS = []


def turbine_rotor(x, y, hub_h, radius, idx, phase):
    """A rotor at the hub, its own object (spins in Godot)."""
    me_b = MB("turbine_rotor_%02d" % idx, "props", bake=False)
    seg = 10 if HI else 8
    # local frame: rotor axis = local +Y (Godot local -Z), blades in local XZ
    I4 = Matrix.Identity(4)
    lathe(me_b, I4 @ Matrix.Rotation(-math.pi / 2, 4, "X"), 0, 0,
          [(1.5, -1.2), (1.6, 0.0), (1.3, 1.2), (0.6, 2.4), (0.05, 2.9)], "turbine_white", seg)
    for k in range(3):
        a = phase + k * 2 * math.pi / 3
        R = Matrix.Rotation(a, 4, "Y")
        pts = []
        nsec = 7 if HI else 4
        for t in range(nsec + 1):
            u = t / nsec
            r = 1.4 + (radius - 1.4) * u
            chord = (3.4 * (1 - u) ** 0.8 + 0.5) if u > 0.08 else 1.6
            lead = chord * 0.35
            pts.append([tr(R, (-lead, 0.15, r)), tr(R, (chord - lead, -0.1, r)), tr(R, (chord * 0.3 - lead, -0.35, r))])
        for a0, a1 in zip(pts[:-1], pts[1:]):
            for m in range(3):
                m2 = (m + 1) % 3
                me_b.poly([a0[m], a1[m], a1[m2], a0[m2]], [palette.uv("turbine_white")] * 4, True)
    ROTORS.append((me_b, (x, y, hub_h), radius))


def turbine_plan():
    tl = 1.0 / math.tan(SUN_EL)
    targets = [("Start straight", 0.35, 74), ("Causeway", 0.15, 78), ("Causeway exit", 0.65, 72),
               ("T2 Saltbowl", 0.5, 70), ("Pan Crest", 0.3, 76), ("Works run", 0.5, 68)]
    placed = []
    idx = 0
    for nm, fr, hub in targets:
        best = None
        for shift in (0, 30, -30, 60, -60, 90, -90, 120, -120):
            i = I(S(nm, fr) + shift)
            x, y = LAP.xy[i]
            for hh in (hub, hub - 8, hub + 8):
                dist = (hh - LAP.h[i]) * tl
                bx, by = x + SUN_H.x * dist, y + SUN_H.y * dist
                ii, d = nearest(bx, by)
                if d < 70:
                    continue
                if any(math.dist((bx, by), p[:2]) < 160 for p in placed):
                    continue
                best = (bx, by, hh)
                break
            if best:
                break
        if not best:
            print("no turbine for", nm)
            continue
        placed.append(best)
        bx, by, hh = best
        turbine_tower(bx, by, hh)
        turbine_rotor(bx, by, hh, 40.0, idx, idx * 0.7)
        idx += 1
    SHADOW_TURBINES = list(placed)
    # far rows: offshore to the north east, and on the south hills
    rnd = random.Random(2)
    far = []
    for k in range(9 if HI else 6):
        far.append((200 + k * 230 + rnd.uniform(-40, 40), 1250 + k * 35 + rnd.uniform(-60, 60), 70))
    for k in range(5 if HI else 3):
        far.append((-900 - k * 160, -700 + k * 260, 66))
    for x, y, hh in far:
        turbine_tower(x, y, hh)
        turbine_rotor(x, y, hh, 38.0, idx, rnd.random() * 2)
        idx += 1
    return SHADOW_TURBINES


def scrub():
    """Low saltbush and samphire clumps on the land near the track: something
    to read speed against on every stretch."""
    rnd = random.Random(21)
    count = 900 if HI else 260
    placed = 0
    tries = 0
    while placed < count and tries < count * 6:
        tries += 1
        i = rnd.randrange(N)
        side = rnd.choice((1, -1))
        wo = LAP.wall_offset(i, side)
        o = side * (wo + rnd.uniform(4.0, 70.0))
        (x, y), (lx, ly) = LAP.xy[i], LAP.left[i]
        px, py = x + lx * o, y + ly * o
        if land_sd(px, py) < 8 or not clear_of_track(px, py, 3.0):
            continue
        if any(abs(px - p[0]) < p[2] / 2 + 8 and abs(py - p[1]) < p[3] / 2 + 8 for p in PONDS):
            continue
        g = h_base(px, py)
        sec = sector_at(px, py)
        # crossed plant cards (cards.png): three on desktop, two on phones
        b = SG(sec)
        yaw = rnd.random() * 6.28
        size = palette.PLANT_METRES * rnd.uniform(0.6, 1.25)
        cell = palette.PLANT_CELLS[rnd.randrange(len(palette.PLANT_CELLS))]
        n_c = 3 if HI else 2
        for c_ in range(n_c):
            a = yaw + c_ * math.pi / n_c
            dx, dy = math.cos(a) * size / 2, math.sin(a) * size / 2
            card_quad(b, (px - dx, py - dy), (px + dx, py + dy), g - 0.08, g - 0.08 + size, cell, both=True)
        placed += 1


def island_works():
    for dx, dy, r, h in ((-30, 40, 16, 9), (20, -50, 13, 7), (60, 30, 18, 10)):
        x, y = ISLAND.x + dx, ISLAND.y + dy
        if clear_of_track(x, y, r + 10):
            salt_heap(x, y, r, h)
    x, y = ISLAND.x - 60, ISLAND.y - 10
    if clear_of_track(x, y, 25):
        shed(x, y, 0.9, 30, 16, 8)
    x, y = ISLAND.x + 10, ISLAND.y + 80
    if clear_of_track(x, y, 15):
        silo(x, y, 3.5, 14)


def buoys():
    rnd = random.Random(8)
    b = mb("buoys", "props", bake=False)
    for k in range(14):
        i = I(S("Causeway entry", 0.5) + k * 40)
        side = 1 if k % 2 else -1
        x, y = LAP.xy[i]
        lx, ly = LAP.left[i]
        o = side * (60 + rnd.uniform(0, 50))
        px, py = x + lx * o, y + ly * o
        if h_base(px, py) > -0.5:
            continue
        M = world_frame(px, py, -0.4, 0)
        cyl(b, M, 0, 0, 0, 1.4, 0.7, 0.5, "buoy_orange", 8)
        cyl(b, M, 0, 0, 1.4, 2.6, 0.06, 0.06, "steel_dark", 4, caps=False)


def props_plan():
    gantry_start()
    grandstand(-75.0, 45.0, -1)
    pit_building(-130.0, 80.0, 1)
    fence(S("Start straight", 0.05), S("T1 Gantry", 0.3), 1, True, 1)
    fence(S("Start straight", 0.05), S("T1 Gantry", 0.3), -1, True, 2)
    fence(S("T1 Gantry", 0.3), S("Causeway exit", 0.4), 1, True, 3)
    fence(S("T1 Gantry", 0.6), S("Causeway exit", 0.4), -1, True, 4)
    fence(S("T2 Saltbowl", 0.0), S("T2 Saltbowl", 1.0), 1, True, 5)
    fence(S("Pan Crest", 0.3), S("Pan Crest", 0.75), 1, True, 6)
    fence(S("Pan Crest", 0.3), S("Pan Crest", 0.75), -1, True, 7)
    fence(S("Works run", 0.1), S("T7 Pipeline", 1.0), -1, True, 8)
    marshal_and_board_plan()
    light_plan()
    for nm, side in (("T1 Gantry", 1), ("T6 Brine Hook", 1), ("T4 Brine S", 1), ("T5 Brine S", -1), ("T7 Pipeline", -1)):
        tyre_wall(S(nm, 0.0) - 8, S(nm, 1.0) + 24, side)
    chevrons(S("T6 Brine Hook", 0.1), S("T6 Brine Hook", 0.9), 1, ">>>")
    chevrons(S("T1 Gantry", 0.2), S("T1 Gantry", 0.8), 1, ">>>")
    chevrons(S("T4 Brine S", 0.3), S("T4 Brine S", 0.8), 1, ">>>")
    chevrons(S("T5 Brine S", 0.3), S("T5 Brine S", 0.8), -1, "<<<")
    gantry_banner(S("Island run", 0.45), 0)
    gantry_banner(S("Pan Crest", 0.12), 10)
    pipe_bridge(S("Works run", 0.55))
    grandstand(S("T2 Saltbowl", 0.42), S("T2 Saltbowl", 0.58), 1, rows=8, depth_off=6.0)
    grandstand(S("T6 Brine Hook", 0.95) + 10, S("Works run", 0.0) + 50, -1, rows=7, depth_off=6.0)
    # hoardings on the land around corners
    rnd = random.Random(6)
    for nm, fr, side, br in (("T1 Gantry", 0.5, 1, 1), ("T2 Saltbowl", 0.2, 1, 2), ("T2 Saltbowl", 0.75, 1, 9),
                             ("T3 Kink", 0.6, -1, 12), ("T4 Brine S", 0.6, 1, 13), ("T6 Brine Hook", 0.5, 1, 4),
                             ("Hook approach", 0.4, -1, 14), ("Works run", 0.8, 1, 15), ("Island run", 0.2, -1, 6),
                             ("Causeway entry", 0.5, 1, 11)):
        i = I(S(nm, fr))
        wo = LAP.wall_offset(i, side) + 7.0
        (x, y), (lx, ly), (tx, ty) = LAP.xy[i], LAP.left[i], LAP.tangent[i]
        px, py = x + lx * side * wo, y + ly * side * wo
        yaw = math.atan2(ty, tx)
        # face the road: the sign's front looks towards -left*side
        hoarding(px, py, max(h_base(px, py), LAP.h[i] - 1.0), yaw + (math.pi if side > 0 else 0.0), br)
    works_plan()
    island_works()
    scrub()
    buoys()
    if HI:
        for nm, fr, side in (("T1 Gantry", 0.2, 1), ("T2 Saltbowl", 0.55, -1), ("T6 Brine Hook", 0.4, 1),
                             ("T3 Kink", 0.1, 1), ("T7 Pipeline", 0.5, 1), ("Causeway", 0.5, 1)):
            camera_tower(I(S(nm, fr)), side)
        paddock()
        power_line()
        scatter_plan()


# --------------------------------------------------------------------------
# Empties and lines
# --------------------------------------------------------------------------
EMPTIES = []


def empty(name, pos, fwd):
    f = Vector(fwd).normalized()
    up = Vector((0, 0, 1))
    x = f.cross(up).normalized()
    y = f
    z = x.cross(y)
    m = Matrix.Identity(4)
    for r in range(3):
        m[r][0], m[r][1], m[r][2], m[r][3] = x[r], y[r], z[r], pos[r]
    EMPTIES.append((name, m))


def place_empties():
    for g in range(12):
        s = -(8.0 + g * 8.0) - (0.0 if g % 2 == 0 else 4.0) + 0.0
        lat = 3.4 if g % 2 == 0 else -3.4
        i = I(s)
        p = LAP.point(i, lat, 0.05)
        t = LAP.tangent[i]
        empty("spawn_%02d" % g, p, (t[0], t[1], 0))
    # Supply Gates: on straights, in lap order
    for k, (nm, fr) in enumerate((("Causeway", 0.25), ("Island run", 0.5), ("Pan Crest", 0.18), ("Works run", 0.35))):
        i = I(S(nm, fr))
        p = LAP.point(i, 0, 0.0)
        t = LAP.tangent[i]
        empty("gate_%02d" % k, p, (t[0], t[1], 0))
    cams = [(S("Start straight", 0.5), -1, 18.0, 10.0, 0.0), (S("T1 Gantry", 0.5), 1, 14.0, 6.0, 0.0),
            (S("Causeway", 0.5), -1, 10.0, 9.0, 60.0), (S("T2 Saltbowl", 0.5), 1, 18.0, 12.0, 0.0),
            (S("Island run", 0.45), 0, 0.0, 9.5, -40.0), (S("Pan Crest", 0.55), -1, 16.0, 8.0, 40.0),
            (S("T6 Brine Hook", 0.5), 1, 12.0, 8.0, 0.0), (S("Works run", 0.55), -1, 14.0, 10.0, -30.0)]
    for k, (s, side, out, up, look_ahead) in enumerate(cams):
        i = I(s)
        lat = side * (LAP.wall_offset(i, side) + out) if side else 0.0
        p = LAP.point(i, lat, up)
        tgt = LAP.point(I(s + look_ahead), 0.0, 0.5)
        empty("cam_%02d" % k, p, (tgt[0] - p[0], tgt[1] - p[1], tgt[2] - p[2]))


def line_object(name, pts):
    me = bpy.data.meshes.new(name)
    edges = [(k, (k + 1) % len(pts)) for k in range(len(pts))]
    me.from_pydata(pts, edges, [])
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    return o


# --------------------------------------------------------------------------
# Objects, baking, export
# --------------------------------------------------------------------------
MATS = {}
MAT_COLOURS = {"road_asphalt": (0.05, 0.05, 0.05), "road_runoff": (0.08, 0.08, 0.08), "road_kerb": (0.6, 0.1, 0.1),
               "road_paint": (0.9, 0.9, 0.9), "road_marks": (0.02, 0.02, 0.02), "gravel_trap": (0.5, 0.45, 0.4),
               "ground_salt": (0.8, 0.75, 0.7), "wall_concrete": (0.5, 0.5, 0.5), "props": (0.6, 0.6, 0.6),
               "props_corrugated": (0.5, 0.5, 0.5), "signs": (0.8, 0.8, 0.8), "fence": (0.3, 0.3, 0.3),
               "water_lagoon": (0.05, 0.15, 0.2), "brine_pool": (0.8, 0.3, 0.45), "mountains": (0.3, 0.3, 0.4)}


def material(name):
    if name not in MATS:
        m = bpy.data.materials.new(name)
        c = MAT_COLOURS.get(name, (0.5, 0.5, 0.5))
        m.diffuse_color = c + (1.0,)
        m.use_nodes = True
        bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        bsdf.inputs["Base Color"].default_value = c + (1.0,)
        # use the vertex colour in the material so the exporter keeps it
        vc = m.node_tree.nodes.new("ShaderNodeVertexColor")
        vc.layer_name = "Col"
        MATS[name] = m
    return MATS[name]


def to_object(b, matrix_world=None):
    if not b.f:
        return None
    me = bpy.data.meshes.new(b.name)
    me.from_pydata(b.v, [], b.f)
    me.validate(clean_customdata=False)
    uvl = me.uv_layers.new(name="UVMap")
    flat = [c for uv in b.uv for c in uv]
    if len(flat) == len(me.loops) * 2:
        uvl.data.foreach_set("uv", flat)
    else:
        print("UV mismatch", b.name, len(flat), len(me.loops) * 2)
    me.polygons.foreach_set("use_smooth", b.sm)
    if b.smooth:
        # weld shared corners so smooth shading, LODs and edges are watertight
        bm = bmesh.new()
        bm.from_mesh(me)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.003)
        bm.to_mesh(me)
        bm.free()
    me.materials.append(material(b.mat))
    o = bpy.data.objects.new(b.name, me)
    bpy.context.scene.collection.objects.link(o)
    if matrix_world is not None:
        o.matrix_world = matrix_world
    return o


AO_DIRS = []
for _k in range(8):
    _a = _k * 2.399963
    _z = 0.25 + 0.7 * ((_k + 0.5) / 8)
    _r = math.sqrt(1 - _z * _z)
    AO_DIRS.append(Vector((math.cos(_a) * _r, math.sin(_a) * _r, _z)))


def bake_colours(objs, occluders):
    verts, polys = [], []
    for o in occluders:
        me = o.data
        base = len(verts)
        verts.extend([v.co.copy() for v in me.vertices])
        polys.extend([[base + k for k in p.vertices] for p in me.polygons])
    bvh = BVHTree.FromPolygons(verts, polys, all_triangles=False, epsilon=0.0)
    print("bvh", len(verts), "verts")
    sun = SUN.normalized()
    for o in objs:
        me = o.data
        n = len(me.vertices)
        b = o["_mb"]
        cols = np.ones((n, 4), np.float32)
        cols[:, 2] = 0.0
        do_bake = BUILDERS[b].bake
        is_road = b.endswith("_road") or b.endswith("_runoff")
        is_salt = b.endswith("_heaps") or b.endswith("_dykes")
        mbx = BUILDERS[b]
        if mbx.use_flags and len(mbx.flags) == n:
            cols[:, 2] = np.array(mbx.flags, np.float32)
        elif mbx.use_flags:
            print("flags lost (vertex count changed)", b, len(mbx.flags), n)
        for v in me.vertices:
            p = v.co; nm = v.normal
            if do_bake:
                o0 = p + nm * 0.06
                if nm.dot(sun) <= 0.02:
                    vis = 0.0
                else:
                    hit = bvh.ray_cast(o0 + sun * 0.03, sun, 500.0)
                    vis = 0.0 if hit[0] is not None else 1.0
                # ambient occlusion in the normal's hemisphere
                t = nm.orthogonal().normalized(); bt = nm.cross(t)
                occ = 0.0; wsum = 0.0
                for d in AO_DIRS:
                    dd = (t * d.x + bt * d.y + nm * d.z)
                    h = bvh.ray_cast(o0, dd, 5.0)
                    w = d.z
                    wsum += w
                    if h[0] is not None:
                        occ += w * (1.0 - h[3] / 5.0)
                ao = 1.0 - 0.85 * occ / wsum
                cols[v.index, 0] = vis
                cols[v.index, 1] = ao
            if is_salt:
                cols[v.index, 2] = 1.0
            if is_road:
                ci, _d = nearest(p.x, p.y)
                cols[v.index, 2] = 0.5 + float(RACE[ci]) / 20.0
        attr = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
        attr.data.foreach_set("color", cols.ravel())
        me.color_attributes.active_color = attr


CROWD = []


def build(variant):
    global HI, SEG
    HI = variant == "high"
    SEG = 12 if HI else 8
    BUILDERS.clear(); PONDS.clear(); ROTORS.clear(); EMPTIES.clear(); MATS.clear()
    CROWD.clear()
    SCATTER.clear()
    global VIS, N_SECTORS
    # phones: five sectors, so each material is half as many draw calls
    N_SECTORS = 10 if HI else 5
    VIS = vis_pairs()
    print("visual track quads per side:", len(VIS), "of", N)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    shortcuts.setup(SELF)
    shortcuts.reset()
    shortcuts.install_hooks(SELF)
    build_ponds()
    shortcuts.pans_into_ponds(SELF)
    build_track()
    build_paint()
    build_marks()
    build_terrain()
    build_mountains()
    props_plan()
    shadow_turbines = turbine_plan()
    shortcuts.build(SELF)
    place_empties()
    objs = []
    for name, b in BUILDERS.items():
        o = to_object(b)
        if o is not None:
            o["_mb"] = name
            objs.append(o)
    # rotors: built at the origin, placed at the hub
    for b, (x, y, hh), radius in ROTORS:
        yaw = math.atan2(SUN_H.y, SUN_H.x)
        # local +Y (rotor axis) must point at the sun's azimuth
        m = Matrix.Rotation(yaw - math.pi / 2, 4, "Z")
        m.translation = (x, y, hh)
        BUILDERS[b.name] = b
        o = to_object(b, m)
        o["_mb"] = b.name
        objs.append(o)
    shortcuts.make_colliders()
    # line_centre and line_race at the road surface
    line_object("line_centre", [LAP.point(i, 0.0, 0.0) for i in range(N)])
    line_object("line_race", [LAP.point(i, float(RACE[i]), 0.0) for i in range(N)])
    for name, m in EMPTIES:
        e = bpy.data.objects.new(name, None)
        e.empty_display_type = "ARROWS"
        e.matrix_world = m
        bpy.context.scene.collection.objects.link(e)
    # bake vertex colours (sun visibility and AO)
    occl = [o for o in objs if not o.name.endswith("-colonly") and
            not any(k in o.name for k in ("paint", "marks", "water", "pools", "rotor", "turbines", "mountains", "fence", "terrain_far", "signs"))]
    bake_colours(objs, occl)
    for o in objs:
        del o["_mb"]
    # stats
    tris = {}
    total = 0
    for o in objs:
        if o.name.endswith("-colonly"):
            continue
        t = sum(len(p.vertices) - 2 for p in o.data.polygons)
        total += t
        key = o.name.split("_", 1)[1] if o.name[0] == "s" and o.name[1:3].isdigit() else o.name
        tris[key] = tris.get(key, 0) + t
    print("VARIANT", variant, "visual triangles", total)
    for k, v in sorted(tris.items(), key=lambda kv: -kv[1])[:25]:
        print("   %-28s %8d" % (k, v))
    if HI:
        # the desktop crowd, one figure a seat: [x, y, z (Godot), yaw facing the
        # track (radians about +Y, 0 = facing +Z), standing]
        with open(os.path.join(OUT, "crowd.json"), "w") as f:
            json.dump({"about": "Desktop grandstand spectators, one per seat (build_saltline.py). [x, y, z, yaw, standing]",
                       "seats": CROWD}, f)
        print("wrote crowd.json", len(CROWD), "spectators")
        with open(os.path.join(OUT, "scatter.json"), "w") as f:
            json.dump({"about": "Desktop rocks and scrub (build_saltline.py scatter_plan): [x, y, z, yaw, scale, kind]; "
                       "kind 0, 1 = scanned boulders, 2 = dry scrub (scatter.glb)", "items": SCATTER}, f)
        print("wrote scatter.json", len(SCATTER), "items")
    name = "track.glb" if HI else "track_low.glb"
    path = os.path.join(OUT, name)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_yup=True, export_apply=False,
                              export_vertex_color="ACTIVE", export_all_vertex_colors=False,
                              export_normals=True, export_tangents=False, export_materials="EXPORT",
                              export_image_format="NONE", use_mesh_edges=True, export_cameras=False,
                              export_lights=False, export_extras=False)
    print("wrote", path, os.path.getsize(path) // 1024, "KB")
    return shadow_turbines


def check_place(shadow_turbines):
    """place.json is the lighting builder's file: never write it, only warn
    when the turbines it names no longer match the scene."""
    path = os.path.join(OUT, "place.json")
    try:
        data = json.load(open(path))
    except (OSError, ValueError):
        print("WARNING place.json missing or unreadable; the lighting builder writes it")
        return
    have = [t.get("rotor") for t in data.get("shadow_turbines", [])]
    want = ["turbine_rotor_%02d" % k for k in range(len(shadow_turbines))]
    hubs_ok = all(abs(t["hub"][0] - round(x, 3)) < 0.01 and abs(t["hub"][2] + round(y, 3)) < 0.01
                  for t, (x, y, hh) in zip(data.get("shadow_turbines", []), shadow_turbines))
    if have != want or not hubs_ok:
        print("WARNING place.json shadow_turbines do not match the scene; tell the lighting builder")
    else:
        print("place.json turbines match")


st = None
for v in VARIANTS:
    st = build(v)
if st is not None:
    check_place(st)
print("length %.1f m, samples %d" % (L, N))
