"""Builds Blade, the starter car of Unleashed, entirely from code, and exports it.

Run (from anywhere), one command for every model and texture:
    blender -b -P make_blade.py -- [--no-bake] [--only 0,1,t400] [--no-textures]

Writes (games/unleashed/models/blade/ unless noted)
    blade_lod0.glb ... blade_lod3.glb   about 80 k, 30 k, 15 k and 5 k triangles
    blade_150k.glb, blade_250k.glb      the race models of Ultra and Apex
    blade_400k.glb                      the garage and photo model (full cabin)
    blade_ao_<n>.png                    body occlusion             } n = 4096 (top tier),
    blade_normal_<n>.png                body normal map            } 2048 (desktop),
    blade_rough_metal_<n>.png           R roughness offset,        }  512 (phones)
                                        G metal reduction, B dust  }
    games/unleashed/materials/car/tyre_detail.png   shared tyre sidewall marks (RG normal, B gloss)
    art_src/cars/blade_source.blend     the LOD0 scene

One source: every level is the same profiles, rows and parts below sampled at a
density (DETAIL). Every border row (the crease, the light bands and their walls,
the paint, satin and trim lines, the air slot) exists at every level, so the
silhouette, colours and light positions are the same at every step. Panel gaps
are real geometry from LOD0 up; the normal map carries them on the lower steps.

UV layout of the body: U is a canonical position round the half section (the
same surface point gets the same U at every level), V the station parameter
along the car. Both sides share the map. The texture sets are drawn and baked
in that layout, so one set serves every level.

Axes: Blender +Z up, the nose points to -Y, so the glTF export puts the nose at
+Z in Godot. The origin is on the ground at the centre of the car. Real size
about 4.4 x 1.9 x 1.15 m. Blender +X is the car's left.

Design (DESIGN.md 4A, roster row 1): a low canopy coupe. One continuous glass
canopy with a dark frit band and a rubber seal, wheels enclosed under layered
covers with recessed lit rims, one full width white light blade across the nose,
one ember slit across the tail, exactly one hard crease round the flank. No
grille, no round lamps, no maker's intake; slim camera pods instead of mirrors.
Third detail pass (the owner: more detail, glass like glass, real headlights,
logos): lamps as real units behind clear lenses, the invented maker's badges
(art_src/cars/badges: Blade is a KELVANE), race trim, mesh grilles in the exits,
small parts, a metal frame, glass with a visible edge.

Nodes: body, canopy, cabin, wheel_fl, wheel_fr, wheel_rl, wheel_rr (each wheel's
origin on its axle, spin about local X); from the third detail pass also lamps
(LOD0, LOD1, top models), badges, decals (race trim) and cabin_marks (a child
of cabin). Material slots by name (see SLOT_ORDER);
Godot replaces each with the shared material of games/unleashed/materials/car/
named in cars/blade.json. Every mesh carries a vertex colour: R baked ambient
occlusion, G one minus dust.
"""
import math
import os
import sys
import time

import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

HERE = os.path.dirname(os.path.abspath(__file__))
U = os.path.normpath(os.path.join(HERE, "..", ".."))
OUT_DIR = os.path.join(U, "games", "unleashed", "models", "blade")
MAT_DIR = os.path.join(U, "games", "unleashed", "materials", "car")
SOURCE_BLEND = os.path.join(HERE, "blade_source.blend")
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
BAKE = "--no-bake" not in ARGS
TEXTURES = "--no-textures" not in ARGS
T0 = time.time()

LEVELS = [0, 1, 2, 3, "t150", "t250", "t400"]
if "--only" in ARGS:
    _only = ARGS[ARGS.index("--only") + 1].split(",")
    LEVELS = [int(v) if v.isdigit() else v for v in _only]
FILES = {0: "blade_lod0.glb", 1: "blade_lod1.glb", 2: "blade_lod2.glb", 3: "blade_lod3.glb",
         "t150": "blade_150k.glb", "t250": "blade_250k.glb", "t400": "blade_400k.glb"}
TARGETS = {0: 80000, 1: 30000, 2: 15000, 3: 5000, "t150": 150000, "t250": 250000, "t400": 400000}


def log(*a):
    print("[blade %5.1fs]" % (time.time() - T0), *a, flush=True)


# --- Dimensions (metres) ----------------------------------------------------
LENGTH = 4.40
Y_NOSE = -LENGTH / 2.0
Y_TAIL = LENGTH / 2.0
AXLE_Y = 1.38            # front axle at -AXLE_Y, rear at +AXLE_Y
WHEEL_R = 0.36
WHEEL_W = 0.26
TRACK_X = 0.80           # wheel centre from the centre line
ARCH_R = 0.398           # third detail pass: a real car's small arch gap over the tyre
NOSE_ROUND = 0.36        # plan view rounding of the nose (m along Y)
TAIL_ROUND = 0.20

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


# --- Materials (names are the contract; values only for previews) ----------

def material(name, colour, metallic=0.0, roughness=0.5, emission=None, strength=0.0, alpha=1.0):
    mat = bpy.data.materials.new(name)
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*colour, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if emission is not None:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = strength
    if alpha < 1.0:
        bsdf.inputs["Alpha"].default_value = alpha
    return mat


def srgb(hexstr):
    c = [int(hexstr[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
    return tuple(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in c)


MATS = {
    "paint": material("paint", (0.10, 0.22, 0.45), metallic=0.4, roughness=0.3),
    "glass": material("glass", (0.01, 0.012, 0.016), roughness=0.03, alpha=0.85),
    "trim": material("trim", (0.012, 0.012, 0.014), roughness=0.75),
    "blade_light": material("blade_light", srgb("f4f2ed"), emission=srgb("f4f2ed"), strength=8.0),
    "tail_light": material("tail_light", srgb("ff6b1a"), emission=srgb("ff6b1a"), strength=8.0),
    "wheel_cover": material("wheel_cover", (0.05, 0.052, 0.058), metallic=0.6, roughness=0.35),
    "rim_light": material("rim_light", srgb("f4f2ed"), emission=srgb("f4f2ed"), strength=6.0),
    "tyre": material("tyre", (0.025, 0.025, 0.026), roughness=0.9),
    "satin": material("satin", (0.02, 0.02, 0.022), roughness=0.45),
    "gloss_black": material("gloss_black", (0.008, 0.008, 0.009), roughness=0.08),
    "metal": material("metal", (0.55, 0.55, 0.56), metallic=1.0, roughness=0.3),
    "lens": material("lens", (0.01, 0.008, 0.014), roughness=0.05),
    "reflector": material("reflector", (0.25, 0.03, 0.01), roughness=0.15),
    "interior": material("interior", (0.03, 0.03, 0.032), roughness=0.8),
    "stitch": material("stitch", (0.25, 0.24, 0.23), roughness=0.8),
    "screen": material("screen", (0.01, 0.01, 0.012), emission=(0.2, 0.3, 0.3), strength=1.0),
    "frit": material("frit", (0.006, 0.006, 0.007), roughness=0.2),
    # third detail pass (appended: every earlier slot keeps its index)
    "headlamp": material("headlamp", (0.08, 0.085, 0.095), roughness=0.04, emission=srgb("f4f2ed"), strength=8.0),
    "brake_light": material("brake_light", srgb("ff6b1a"), emission=srgb("ff6b1a"), strength=2.0),
    "reverse_light": material("reverse_light", (0.55, 0.55, 0.56), roughness=0.25),
    "indicator_left": material("indicator_left", (0.45, 0.30, 0.12), roughness=0.25),
    "indicator_right": material("indicator_right", (0.45, 0.30, 0.12), roughness=0.25),
    "lamp_lens": material("lamp_lens", (0.03, 0.032, 0.036), roughness=0.0, alpha=0.1),
    "tail_lens": material("tail_lens", (0.26, 0.01, 0.008), roughness=0.0, alpha=0.4),
    "lamp_bowl": material("lamp_bowl", (0.86, 0.86, 0.87), metallic=1.0, roughness=0.05),
    "badge_metal": material("badge_metal", (0.9, 0.9, 0.91), metallic=1.0, roughness=0.07),
    "badge_inlay": material("badge_inlay", (0.006, 0.007, 0.009), roughness=0.12),
    "badge": material("badge", (0.9, 0.9, 0.9), roughness=0.3),
    "etch": material("etch", (0.8, 0.8, 0.8), roughness=0.5, alpha=0.4),
    "frame_metal": material("frame_metal", (0.46, 0.465, 0.48), metallic=1.0, roughness=0.3),
    "grille": material("grille", (0.035, 0.036, 0.04), metallic=0.7, roughness=0.38),
    "glass_edge": material("glass_edge", (0.10, 0.16, 0.13), roughness=0.04),
    "leather": material("leather", (0.035, 0.03, 0.028), roughness=0.45),
    "brake_disc": material("brake_disc", (0.3, 0.3, 0.31), metallic=0.9, roughness=0.5),
}
SLOT_ORDER = ["paint", "glass", "trim", "blade_light", "tail_light", "wheel_cover", "rim_light",
              "tyre", "satin", "gloss_black", "metal", "lens", "reflector", "interior", "stitch", "screen", "frit",
              "headlamp", "brake_light", "reverse_light", "indicator_left", "indicator_right", "lamp_lens", "tail_lens",
              "lamp_bowl", "badge_metal", "badge_inlay", "badge", "etch", "frame_metal", "grille", "glass_edge", "leather", "brake_disc"]
SLOT = {n: i for i, n in enumerate(SLOT_ORDER)}


def give_slots(obj):
    """Every slot in SLOT_ORDER, in order (only on a mesh without slots: clearing
    slots would reset the faces' material indices)."""
    if len(obj.data.materials) == 0:
        for n in SLOT_ORDER:
            obj.data.materials.append(MATS[n])


# --- Smooth key curves --------------------------------------------------------

class Curve:
    """Cubic Hermite curve through (y, value) keys, flat beyond the ends."""

    def __init__(self, keys):
        self.k = sorted(keys)

    def __call__(self, y):
        k = self.k
        if y <= k[0][0]:
            return k[0][1]
        if y >= k[-1][0]:
            return k[-1][1]
        i = 0
        while k[i + 1][0] < y:
            i += 1
        y0, v0 = k[i]
        y1, v1 = k[i + 1]
        t = (y - y0) / (y1 - y0)
        h = y1 - y0

        def slope(j):
            if j <= 0:
                return (k[1][1] - k[0][1]) / (k[1][0] - k[0][0])
            if j >= len(k) - 1:
                return (k[-1][1] - k[-2][1]) / (k[-1][0] - k[-2][0])
            return (k[j + 1][1] - k[j - 1][1]) / (k[j + 1][0] - k[j - 1][0])
        m0 = slope(i) * h
        m1 = slope(i + 1) * h
        t2, t3 = t * t, t * t * t
        return (2 * t3 - 3 * t2 + 1) * v0 + (t3 - 2 * t2 + t) * m0 + (-2 * t3 + 3 * t2) * v1 + (t3 - t2) * m1


def smoothstep(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


# Side and plan profiles of the body (Y from nose -2.2 to tail +2.2).
Z_BOTTOM = Curve([(-2.2, 0.25), (-1.95, 0.17), (-1.2, 0.135), (1.2, 0.135), (1.85, 0.19), (2.2, 0.31)])
Z_CREASE = Curve([(-2.2, 0.47), (2.2, 0.60)])          # one straight rising line: the wedge
Z_SHOULDER = Curve([(-2.2, 0.60), (-1.85, 0.74), (-1.38, 0.845), (-0.95, 0.80), (0.0, 0.78),
                    (0.9, 0.82), (1.38, 0.87), (1.9, 0.875), (2.2, 0.87)])
# The hood is a tensioned panel between the fenders, not a valley: it stays
# within about 6 cm of the fender tops and runs straight into the windscreen.
Z_TOP = Curve([(-2.2, 0.58), (-1.85, 0.695), (-1.40, 0.79), (-1.05, 0.765), (-0.75, 0.70), (-0.35, 0.645),
               (0.6, 0.645), (1.15, 0.775), (1.55, 0.845), (2.2, 0.86)])
# third detail pass: stronger haunches over the wheels and a tighter waist, so the
# flank has surface tension and the highlights break over the arches
HALF_W = Curve([(-2.2, 0.865), (-1.85, 0.93), (-1.38, 0.952), (-0.95, 0.912), (0.0, 0.895),
                (0.95, 0.918), (1.38, 0.958), (1.9, 0.94), (2.2, 0.905)])
TUMBLE = Curve([(-2.2, 0.13), (-1.0, 0.15), (0.0, 0.17), (1.0, 0.15), (2.2, 0.12)])
UNDER = Curve([(-2.2, 0.07), (2.2, 0.08)])
SHOULDER_FILLET = 0.075  # a crisper shoulder line (third detail pass)
BOTTOM_FILLET = 0.06
TOP_P = 2.35             # hood and roof section: flatter in the middle, tension at the fenders
UPPER_BULGE = 0.024      # the flank above the crease is full, not flat (zero slope at the shoulder)

# Rows on the upper side, measured from the crease (0) to the shoulder fillet (1).
# The blade sits in 0.06..0.43 at the nose, the slit in 0.60..0.82 at the tail (third
# detail pass: both made taller so the lamp units inside them read).
UPPER_ALL = [1.0, 0.94, 0.835, 0.82, 0.76, 0.70, 0.60, 0.585, 0.445, 0.43, 0.295, 0.17, 0.06, 0.045]
UPPER_KEY = [1.0, 0.835, 0.82, 0.60, 0.585, 0.445, 0.43, 0.06, 0.045]   # every border row, kept at every step
BLADE_ROWS = (0.06, 0.43)
BLADE_WALLS = ((0.045, 0.06), (0.43, 0.445))
SLIT_ROWS = (0.60, 0.82)
SLIT_WALLS = ((0.585, 0.60), (0.82, 0.835))
# Rows on the lower side, from the crease (0) to the bottom fillet (1). From 0.70
# down is satin cladding (the rocker); the bottom fillet and floor are trim.
# 0.395..0.525 is the air curtain slot across the nose (recessed where it faces forward).
LOWER_ALL = [0.0, 0.18, 0.30, 0.395, 0.40, 0.52, 0.525, 0.62, 0.70, 0.85, 1.0]
LOWER_KEY = [0.0, 0.395, 0.40, 0.52, 0.525, 0.70, 1.0]
SLOT_ROWS = (0.40, 0.52)
SLOT_WALLS = ((0.395, 0.40), (0.52, 0.525))
SATIN_FROM = 0.70
STEP_ROW = 0.705         # the rocker sits 8 mm in from the paint (LOD0 and up)

# --- Panel gaps -------------------------------------------------------------
# A gap is five samples across: the centre sunk GAP_DEPTH, the two next to it
# half that, the outer two on the surface, so both panel edges roll and catch a
# highlight. GAP_W is the sample spacing (the open gap is about 2 x GAP_W).
GAP_W = 0.0030
GAP_DEPTH = 0.0060
# "st": a gap across the stations at y, from section position a to b.
# "row": a gap along the car at a section position, from y0 to y1.
# A section position is (kind, value): ("top", column fraction), ("upper", f),
# ("lower", f) or ("outline", 0) for the canopy edge at that station.
GAPS = [
    # front clamshell: across the hood in front of the windscreen, then along
    # each side just under the shoulder and round the nose above the blade
    dict(kind="st", y=-1.16, a=("top", 0.0), b=("upper", 0.88)),
    dict(kind="row", at=("upper", 0.88), y0=-2.40, y1=-1.16),
    # doors: front and rear edges from the canopy seal to the sill, sill edge
    dict(kind="st", y=-0.86, a=("outline", 0.0), b=("lower", 0.64)),
    dict(kind="st", y=0.78, a=("outline", 0.0), b=("lower", 0.64)),
    dict(kind="row", at=("lower", 0.64), y0=-0.86, y1=0.78),
    # charge flap behind the door, above the crease
    dict(kind="st", y=0.86, a=("upper", 0.88), b=("upper", 0.45)),
    dict(kind="st", y=1.00, a=("upper", 0.88), b=("upper", 0.45)),
    dict(kind="row", at=("upper", 0.88), y0=0.86, y1=1.00),
    dict(kind="row", at=("upper", 0.45), y0=0.86, y1=1.00),
    # rear deck lid behind the canopy
    dict(kind="st", y=1.84, a=("top", 0.0), b=("top", 0.80)),
    dict(kind="st", y=2.10, a=("top", 0.0), b=("top", 0.80)),
    dict(kind="row", at=("top", 0.80), y0=1.84, y1=2.10),
]

# Levels of detail: the same surfaces sampled at other densities, plus which
# parts exist. Every border row is kept at every step.
WHEEL_DETAIL = {
    # seg: segments round the wheel (a multiple of 5 for the five cover slots)
    # cover "spokes": the third detail pass's multi piece wheel; sp: segments along a spoke,
    # ch: machined chamfers on the spoke faces; "slots" (the first covers) is kept for reference
    "t400": dict(seg=240, tyre=3, cover="spokes", sp=8, ch=True, disc=True, blocks=True, bolts=12, fins=True),
    "t250": dict(seg=160, tyre=3, cover="spokes", sp=6, ch=True, disc=True, blocks=True, bolts=10, fins=True),
    "t150": dict(seg=110, tyre=3, cover="spokes", sp=5, ch=True, disc=True, blocks=True, bolts=8, fins=True),
    0: dict(seg=50, tyre=2, cover="spokes", sp=4, ch=True, disc=True, blocks=False, bolts=6, fins=True),
    1: dict(seg=30, tyre=1, cover="spokes", sp=2, ch=False, disc=True, blocks=False, bolts=6, fins=False),
    2: dict(seg=28, tyre=1, cover="spokes", sp=1, ch=False, disc=False, blocks=False, bolts=0, fins=False),
    3: dict(seg=16, tyre=0, cover="flat", disc=False, blocks=False, bolts=0, fins=False),
}
DETAIL = {
    "t400": dict(stations=420, top=44, shoulder=18, bfillet=8, bottom=14, upper=UPPER_ALL + [0.97, 0.90, 0.80, 0.64, 0.50, 0.36, 0.23, 0.12],
                 lower=LOWER_ALL + [0.09, 0.24, 0.35, 0.46, 0.58, 0.66, 0.775, 0.925], gaps=True, gap_samples=5, step=True, cut=True,
                 canopy=(150, 30), seal=12, arch=240, cabin=3, extras=3),
    "t250": dict(stations=320, top=34, shoulder=14, bfillet=7, bottom=10, upper=UPPER_ALL + [0.97, 0.90, 0.64, 0.50, 0.36, 0.23, 0.12],
                 lower=LOWER_ALL + [0.09, 0.24, 0.46, 0.58, 0.775, 0.925], gaps=True, gap_samples=5, step=True, cut=True,
                 canopy=(110, 24), seal=10, arch=180, cabin=3, extras=3),
    "t150": dict(stations=230, top=24, shoulder=11, bfillet=6, bottom=8, upper=UPPER_ALL + [0.90, 0.64, 0.23],
                 lower=LOWER_ALL + [0.09, 0.775], gaps=True, gap_samples=5, step=True, cut=True,
                 canopy=(80, 18), seal=8, arch=140, cabin=2, extras=2),
    0: dict(stations=132, top=15, shoulder=7, bfillet=4, bottom=5, upper=UPPER_ALL, lower=LOWER_ALL,
            gaps=True, gap_samples=3, step=True, cut=True, canopy=(52, 11), seal=6, arch=96, cabin=2, extras=2),
    1: dict(stations=76, top=9, shoulder=5, bfillet=2, bottom=3, upper=UPPER_KEY + [0.56, 0.17],
            lower=LOWER_KEY + [0.18, 0.85], gaps=False, step=False, cut=True, canopy=(30, 6), seal=5,
            arch=64, cabin=1, extras=1),
    2: dict(stations=52, top=6, shoulder=4, bfillet=2, bottom=2, upper=UPPER_KEY + [0.56],
            lower=LOWER_KEY, gaps=False, step=False, cut=False, canopy=(24, 6), seal=4, arch=40, cabin=0, extras=0),
    3: dict(stations=30, top=4, shoulder=3, bfillet=1, bottom=1, upper=UPPER_KEY, lower=LOWER_KEY,
            gaps=False, step=False, cut=False, canopy=(16, 5), seal=0, arch=24, cabin=None, extras=-1),
}
for _k in DETAIL:
    DETAIL[_k]["wheel"] = WHEEL_DETAIL[_k]
D = DETAIL[0]
LEVEL = 0


# --- Section --------------------------------------------------------------

def plan_factor(y):
    """Plan view rounding: 1 along the body, falling to 0 at the nose and tail tips."""
    f = 1.0
    if y < Y_NOSE + NOSE_ROUND:
        t = (Y_NOSE + NOSE_ROUND - y) / NOSE_ROUND
        f = max(0.0, 1.0 - t ** 2.3) ** (1.0 / 2.3)
    elif y > Y_TAIL - TAIL_ROUND:
        t = (y - (Y_TAIL - TAIL_ROUND)) / TAIL_ROUND
        f = max(0.0, 1.0 - t ** 3.0) ** (1.0 / 3.0)
    return f


def qbez(a, c, b, t):
    return ((1 - t) ** 2) * a + 2 * (1 - t) * t * c + (t ** 2) * b


class Frame:
    """The construction points of the half section at y."""

    def __init__(self, y):
        zb, zc, zs, zt = Z_BOTTOM(y), Z_CREASE(y), Z_SHOULDER(y), Z_TOP(y)
        hw, ti, bi = HALF_W(y), TUMBLE(y), UNDER(y)
        self.zt, self.zs = zt, zs
        self.K = Vector((hw, zc))
        self.Cs = Vector((hw - ti, zs))
        self.Cb = Vector((hw - bi, zb))
        side_up = (self.Cs - self.K).normalized()
        self.B = self.Cs - side_up * SHOULDER_FILLET
        self.ax = self.Cs.x - SHOULDER_FILLET
        self.A = Vector((self.ax, self.top_z(self.ax)))
        side_dn = (self.Cb - self.K).normalized()
        self.Dp = self.Cb - side_dn * BOTTOM_FILLET
        self.E = self.Cb + Vector((-BOTTOM_FILLET, 0.0))
        kb = self.B - self.K
        self.up_n = Vector((kb.y, -kb.x)).normalized()   # outward normal of the upper side

    def top_z(self, x):
        return self.zt + (self.zs - self.zt) * (abs(x) / self.Cs.x) ** TOP_P

    def point(self, kind, t):
        if kind == "top":
            x = self.ax * t
            return Vector((x, self.top_z(x)))
        if kind == "shoulder":
            return qbez(self.A, self.Cs, self.B, t)
        if kind == "upper":            # t is f: 0 at the crease, 1 at the fillet
            f = t
            return self.K + (self.B - self.K) * f + self.up_n * (UPPER_BULGE * 6.75 * f * (1 - f) ** 2)
        if kind == "lower":
            return self.K + (self.Dp - self.K) * t
        if kind == "bfillet":
            return qbez(self.Dp, self.Cb, self.E, t)
        if kind == "bottom":
            return Vector((self.E.x * (1.0 - t), self.E.y))
        raise ValueError(kind)


KINDS = ["top", "shoulder", "upper", "lower", "bfillet", "bottom"]


def _span_lengths():
    fr = Frame(0.0)
    out = {}
    for kind in KINDS:
        n = 400
        if kind == "upper":
            pts = [fr.point(kind, 1.0 - i / n) for i in range(n + 1)]
        else:
            pts = [fr.point(kind, i / n) for i in range(n + 1)]
        out[kind] = sum((pts[i + 1] - pts[i]).length for i in range(n))
    return out


SPAN_LEN = _span_lengths()
S_TOTAL = sum(SPAN_LEN.values())
SPAN0 = {}
_acc = 0.0
for _k in KINDS:
    SPAN0[_k] = _acc / S_TOTAL
    _acc += SPAN_LEN[_k]


def canon_s(kind, t):
    """Canonical position round the half section (0 top centre, 1 bottom centre)."""
    local = (1.0 - t) if kind == "upper" else t
    return SPAN0[kind] + local * SPAN_LEN[kind] / S_TOTAL


def kind_of_s(s):
    for kind in reversed(KINDS):
        if s >= SPAN0[kind] - 1e-9:
            local = (s - SPAN0[kind]) * S_TOTAL / SPAN_LEN[kind]
            return kind, (1.0 - local) if kind == "upper" else local
    return "top", 0.0


_DENSE = {}


def dense_half(y):
    """A dense half section at y without plan rounding: lists x, z, s, top to bottom."""
    key = round(y, 4)
    if key in _DENSE:
        return _DENSE[key]
    fr = Frame(y)
    xs, zs, ss = [], [], []
    spec = [("top", [i / 64 for i in range(64)]), ("shoulder", [i / 24 for i in range(24)]),
            ("upper", [1.0 - i / 48 for i in range(48)]), ("lower", [i / 48 for i in range(49)]),
            ("bfillet", [i / 8 for i in range(1, 8)]), ("bottom", [i / 16 for i in range(17)])]
    for kind, ts in spec:
        for t in ts:
            p = fr.point(kind, t)
            xs.append(p.x)
            zs.append(p.y)
            ss.append(canon_s(kind, t))
    if len(_DENSE) > 20000:
        _DENSE.clear()
    _DENSE[key] = (xs, zs, ss)
    return _DENSE[key]


def _interp(xq, xs, vs):
    if xq <= xs[0]:
        return vs[0]
    for i in range(len(xs) - 1):
        if xs[i] <= xq <= xs[i + 1]:
            t = (xq - xs[i]) / max(1e-12, xs[i + 1] - xs[i])
            return vs[i] + (vs[i + 1] - vs[i]) * t
    return vs[-1]


def body_z(x, y):
    """Height of the upper body surface at |x| (top, shoulder and upper side)."""
    xs, zs, ss = dense_half(y)
    n = 64 + 24 + 48
    return _interp(abs(x), xs[:n], zs[:n])


def s_of_x(x, y):
    xs, zs, ss = dense_half(y)
    n = 64 + 24 + 48
    return _interp(abs(x), xs[:n], ss[:n])


def z_of_s(s, y):
    xs, zs, ss = dense_half(y)
    return _interp(s, ss, zs), _interp(s, ss, xs)


def body_normal(x, y):
    e = 0.004
    dzdx = (body_z(x + e, y) - body_z(x - e, y)) / (2 * e)
    dzdy = (body_z(x, y + e) - body_z(x, y - e)) / (2 * e)
    n = Vector((-dzdx * (1 if x >= 0 else -1), -dzdy, 1.0))
    return n.normalized()


def nose_tail_shear(kind, f, s_y):
    """Side view of the nose and tail: the crease is the most forward (and most
    rearward) line, the faces above and below it lean back, so the nose and tail
    are sharp chevrons in profile instead of flat walls."""
    if kind in ("top", "shoulder"):
        lean = 1.0
    elif kind == "upper":
        lean = f * 0.85
    elif kind == "lower":
        lean = f * 0.7
    else:
        lean = 0.75
    dy = 0.0
    wn = max(0.0, 1.0 - (s_y - Y_NOSE) / 0.55)
    if wn > 0.0:
        dy += lean * 0.16 * (wn ** 1.5)
    wt = max(0.0, 1.0 - (Y_TAIL - s_y) / 0.45)
    if wt > 0.0:
        dy -= lean * 0.07 * (wt ** 1.5)
    return dy


# --- Stations and rows (with the gap samples inserted) ----------------------

def s_of_t(t):
    return 0.55 * t + 0.45 * (0.5 - 0.5 * math.cos(math.pi * t))


def t_of_y(y):
    target = (y - Y_NOSE) / LENGTH
    lo, hi = 0.0, 1.0
    for _ in range(50):
        mid = 0.5 * (lo + hi)
        if s_of_t(mid) < target:
            lo = mid
        else:
            hi = mid
    return 0.5 * (lo + hi)


def y_of_t(t):
    return Y_NOSE + LENGTH * s_of_t(t)


def resolve_at(at, y=None):
    """Canonical s of a section position; ("outline", 0) needs the station y."""
    kind, v = at
    if kind == "outline":
        w = canopy_w(y)
        return s_of_x(w, y) if w > 0.0 else 0.0
    return canon_s(kind, v)


def merge_samples(base, extra, min_gap, keep=()):
    """Adds extra samples to base, dropping base samples (not in keep) closer than min_gap to an extra."""
    out = [b for b in base if b in keep or all(abs(b - e) >= min_gap for e in extra)]
    out += extra
    out = sorted(set(round(v, 7) for v in out))
    return out


def gap_offsets(w_units):
    """Samples across a gap: five on the top tier models (centre, two walls, two
    rolled edges), three at LOD0 (the neighbouring stations make the roll)."""
    if D.get("gap_samples", 5) == 3:
        return [-w_units * 1.2, 0.0, w_units * 1.2]
    return [-2 * w_units, -w_units, 0.0, w_units, 2 * w_units]


def section_spec():
    """Per level: the sample lists of each kind, with gap samples when gaps are on."""
    cols = [i / D["top"] for i in range(D["top"])]
    upper = sorted(set(D["upper"]), reverse=True)
    lower = sorted(set(D["lower"]))
    if D["step"]:
        lower = sorted(set(lower + [STEP_ROW]))
    if D["gaps"]:
        fr = Frame(0.0)
        len_up = (fr.B - fr.K).length
        len_lo = (fr.Dp - fr.K).length
        add_c, add_u, add_l = [], [], []
        for g in GAPS:
            if g["kind"] != "row":
                continue
            kind, v = g["at"]
            if kind == "top":
                add_c += [v + o for o in gap_offsets(GAP_W / fr.ax)]
            elif kind == "upper":
                add_u += [v + o for o in gap_offsets(GAP_W / len_up)]
            elif kind == "lower":
                add_l += [v + o for o in gap_offsets(GAP_W / len_lo)]
        cols = merge_samples(cols, add_c, 0.012, keep=(0.0,))
        upper = sorted(merge_samples(upper, add_u, 0.012, keep=tuple(UPPER_KEY)), reverse=True)
        lower = merge_samples(lower, add_l, 0.012, keep=tuple(LOWER_KEY) + (STEP_ROW,))
    return cols, upper, lower


def station_ts():
    n = D["stations"]
    ts = [i / (n - 1) for i in range(n)]
    if D["gaps"]:
        extra = []
        for g in GAPS:
            if g["kind"] == "st":
                for o in gap_offsets(GAP_W):
                    extra.append(t_of_y(g["y"] + o))
        # drop uniform stations closer than about 3 gap widths
        min_gap = abs(t_of_y(0.0 + 3 * GAP_W) - t_of_y(0.0))
        ts = merge_samples(ts, extra, min_gap, keep=(0.0, 1.0))
    return ts


def half_rows():
    """(kind, t) of every sample of the half section, top centre to bottom centre."""
    cols, upper, lower = section_spec()
    rows = [("top", c) for c in cols]
    rows += [("shoulder", i / D["shoulder"]) for i in range(D["shoulder"])]
    rows += [("upper", f) for f in upper]
    rows += [("lower", f) for f in lower]
    rows += [("bfillet", i / D["bfillet"]) for i in range(1, D["bfillet"])]
    rows += [("bottom", i / D["bottom"]) for i in range(D["bottom"] + 1)]
    return rows


# --- Canopy plan (needed by the body for its cut and the door gaps) ---------

CAN_Y0, CAN_Y1 = -1.02, 1.80
CAN_RF, CAN_RR = 0.34, 0.26          # plan radius of the front and rear ends of the glass
CAN_WMID = Curve([(-1.02, 0.585), (-0.70, 0.650), (-0.20, 0.685), (0.40, 0.685), (0.90, 0.655),
                  (1.30, 0.590), (1.60, 0.500), (1.80, 0.400)])
# The glass crown, absolute. The glass meets the body exactly on its outline.
CAN_CROWN = Curve([(-1.02, 0.70), (-0.82, 0.835), (-0.55, 0.975), (-0.20, 1.075), (0.20, 1.115),
                   (0.60, 1.095), (1.00, 1.035), (1.35, 0.955), (1.62, 0.90), (1.80, 0.86)])
CAN_P = 2.9          # section of the glass: z = base + rise * (1 - a^P); higher P, flatter roof and steeper sides
FRIT_W = 0.052       # dark ceramic band along the glass edge (m along the glass)
FRIT_SOLID = 0.030   # solid part of the band; dots fade out beyond


def canopy_w(y):
    if y <= CAN_Y0 or y >= CAN_Y1:
        return 0.0
    w = CAN_WMID(y)
    if y < CAN_Y0 + CAN_RF:
        t = (CAN_Y0 + CAN_RF - y) / CAN_RF
        w *= max(0.0, 1.0 - t ** 2) ** 0.5
    if y > CAN_Y1 - CAN_RR:
        t = (y - (CAN_Y1 - CAN_RR)) / CAN_RR
        w *= max(0.0, 1.0 - t ** 2) ** 0.5
    return w


def canopy_base(y):
    """Height of the body on the glass outline at station y."""
    return body_z(canopy_w(y), y)


def canopy_crown(y):
    return max(canopy_base(y) + 0.0005, CAN_CROWN(y))


def canopy_z(x, y):
    """Height of the glass over (x, y), or None outside its outline."""
    w = canopy_w(y)
    if w <= 0.0 or abs(x) >= w:
        return None
    zb = canopy_base(y)
    return zb + (canopy_crown(y) - zb) * (1.0 - (abs(x) / w) ** CAN_P)


# --- Mesh helpers -----------------------------------------------------------

def new_object(name, bm):
    me = bpy.data.meshes.new(name)
    for n in SLOT_ORDER:
        me.materials.append(MATS[n])
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    scene.collection.objects.link(o)
    give_slots(o)
    return o


def join(objs, name):
    objs = [o for o in objs if o is not None]
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1:
        bpy.ops.object.join()
    o = bpy.context.active_object
    o.name = name
    o.data.name = name
    o.select_set(False)
    return o


def uv_layer(bm):
    return bm.loops.layers.uv.get("UVMap") or bm.loops.layers.uv.new("UVMap")


def face(bm, verts, mat, uvl=None, uvs=None):
    try:
        f = bm.faces.new(verts)
    except ValueError:
        return None
    f.material_index = SLOT[mat]
    if uvl is not None:
        if uvs is None:
            f.normal_update()
            for l in f.loops:
                c = l.vert.co
                n = f.normal if f.normal.length > 0 else Vector((0, 0, 1))
                ax = max(range(3), key=lambda i: abs(n[i]))
                a, b = [(1, 2), (0, 2), (0, 1)][ax]
                l[uvl].uv = (c[a], c[b])
        else:
            for l, uv in zip(f.loops, uvs):
                l[uvl].uv = uv
    return f


def loft(bm, loops, mat, uvl, closed=True, cap0=False, cap1=False, mats=None, flip=False):
    """Skins a list of point loops (same count each). UV: u along the loop (m), v along the loft (m)."""
    vs = [[bm.verts.new(p) for p in loop] for loop in loops]
    n = len(loops[0])
    vacc = [0.0]
    for i in range(1, len(loops)):
        vacc.append(vacc[-1] + (Vector(loops[i][0]) - Vector(loops[i - 1][0])).length)
    uacc = [0.0]
    for j in range(1, n + (1 if closed else 0)):
        uacc.append(uacc[-1] + (Vector(loops[0][j % n]) - Vector(loops[0][j - 1])).length)
    faces = []
    for i in range(len(loops) - 1):
        for j in range(n if closed else n - 1):
            j2 = (j + 1) % n
            q = [vs[i][j], vs[i][j2], vs[i + 1][j2], vs[i + 1][j]]
            uv = [(uacc[j], vacc[i]), (uacc[j + 1], vacc[i]), (uacc[j + 1], vacc[i + 1]), (uacc[j], vacc[i + 1])]
            if flip:
                q.reverse()
                uv.reverse()
            m = mats(i, j) if mats else mat
            f = face(bm, q, m, uvl, uv)
            if f:
                faces.append(f)
    for cap, ring, rev in ((cap0, vs[0], not flip), (cap1, vs[-1], flip)):
        if cap:
            ring2 = list(reversed(ring)) if rev else ring
            f = face(bm, ring2, mat, uvl)
            if f:
                faces.append(f)
    return vs, faces


def tube(bm, path, radius, sides, mat, uvl, closed_path=False, caps=True, up=None):
    """A round tube along a path of points (radius may be a list)."""
    path = [Vector(p) for p in path]
    n = len(path)
    loops = []
    prev_side = None
    for i in range(n):
        if closed_path:
            t = (path[(i + 1) % n] - path[(i - 1) % n])
        else:
            t = path[min(i + 1, n - 1)] - path[max(i - 1, 0)]
        t.normalize()
        if prev_side is None:
            ref = up if up is not None else (Vector((0, 0, 1)) if abs(t.z) < 0.9 else Vector((1, 0, 0)))
            side = t.cross(ref)
            if side.length < 1e-6:
                side = t.orthogonal()
        else:
            # parallel transport: no twist where the path turns
            side = prev_side - t * prev_side.dot(t)
            if side.length < 1e-6:
                side = t.orthogonal()
        side.normalize()
        prev_side = side
        up2 = side.cross(t).normalized()
        r = radius[i] if isinstance(radius, (list, tuple)) else radius
        loops.append([path[i] + (side * math.cos(a) + up2 * math.sin(a)) * r
                      for a in [2 * math.pi * k / sides for k in range(sides)]])
    if closed_path:
        loops.append(loops[0])
    return loft(bm, loops, mat, uvl, closed=True, cap0=caps and not closed_path, cap1=caps and not closed_path)


def box(bm, centre, size, mat, uvl, rot=None, bevel=0.0, segs=1):
    """A box (optionally bevelled) appended to bm."""
    tmp = bmesh.new()
    bmesh.ops.create_cube(tmp, size=1.0)
    for v in tmp.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    if bevel > 0.0:
        bmesh.ops.bevel(tmp, geom=tmp.edges[:], offset=bevel, segments=segs, affect="EDGES", profile=0.5)
    for v in tmp.verts:
        co = v.co.copy()
        if rot is not None:
            co = rot @ co
        v.co = co + Vector(centre)
    _append(bm, tmp, mat, uvl)
    tmp.free()


def _append(bm, tmp, mat, uvl):
    m = {}
    for v in tmp.verts:
        m[v] = bm.verts.new(v.co)
    for f in tmp.faces:
        face(bm, [m[v] for v in f.verts], mat, uvl)


def rot_x(a):
    from mathutils import Matrix
    return Matrix.Rotation(a, 3, "X")


def rot_y(a):
    from mathutils import Matrix
    return Matrix.Rotation(a, 3, "Y")


def rot_z(a):
    from mathutils import Matrix
    return Matrix.Rotation(a, 3, "Z")


def rounded_rect(hu, hv, r, n):
    """Outline of a rounded rectangle (half sizes hu, hv, corner radius r), n points per corner."""
    pts = []
    for cx, cy, a0 in ((hu - r, hv - r, 0.0), (-hu + r, hv - r, 0.5 * math.pi),
                       (-hu + r, -hv + r, math.pi), (hu - r, -hv + r, 1.5 * math.pi)):
        for i in range(n):
            a = a0 + 0.5 * math.pi * i / max(1, n - 1)
            pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


# --- Body -------------------------------------------------------------------

def build_body():
    rows = half_rows()
    ts = station_ts()
    bm = bmesh.new()
    uvl = uv_layer(bm)
    lay_y = bm.verts.layers.float.new("gy")
    lay_s = bm.verts.layers.float.new("gs")
    lay_r = bm.verts.layers.int.new("row")
    rings = []
    half_len = len(rows)
    srow = [canon_s(k, t) for k, t in rows]
    for t in ts:
        y = y_of_t(t)
        fr = Frame(y)
        f = plan_factor(y)
        half = []
        for j, (kind, tt) in enumerate(rows):
            p = fr.point(kind, tt)
            half.append((p.x, p.y, j, kind, tt))
        full = [(h[0] * f, h[1], h[2], h[3], h[4]) for h in half]
        full += [(-h[0] * f, h[1], h[2], h[3], h[4]) for h in reversed(half)][1:-1]
        ring = []
        for x, z, j, kind, tt in full:
            v = bm.verts.new((x, y + nose_tail_shear(kind, tt, y), z))
            v[lay_y] = y
            v[lay_s] = srow[j]
            v[lay_r] = j
            ring.append(v)
        rings.append(ring)
    m = len(rings[0])
    ring_rows = list(range(half_len)) + list(range(half_len - 2, 0, -1))
    for i in range(len(rings) - 1):
        for k in range(m):
            k2 = (k + 1) % m
            u1, u2 = srow[ring_rows[k]], srow[ring_rows[k2]]
            v1, v2 = ts[i], ts[i + 1]
            face(bm, (rings[i][k], rings[i][k2], rings[i + 1][k2], rings[i + 1][k]), "paint", uvl,
                 [(0.01 + 0.98 * u1, 0.01 + 0.98 * v1), (0.01 + 0.98 * u2, 0.01 + 0.98 * v1),
                  (0.01 + 0.98 * u2, 0.01 + 0.98 * v2), (0.01 + 0.98 * u1, 0.01 + 0.98 * v2)])
    bmesh.ops.remove_doubles(bm, verts=rings[0] + rings[-1], dist=1e-5)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges[:], dist=1e-6)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.normal_update()
    obj = new_object("body", bm)
    return obj, rows


def body_materials(obj, rows):
    """Paint, satin rocker, trim floor, the nose blade, the tail slit, the air slot."""
    me = obj.data
    rl = me.attributes["row"].data
    for poly in me.polygons:
        vr = sorted(set(rl[v].value for v in poly.vertices))
        kinds = [rows[r] for r in vr]
        n = poly.normal
        mat = "paint"
        lowers = [t for k, t in kinds if k == "lower"]
        if any(k in ("bfillet", "bottom") for k, t in kinds):
            mat = "trim"
        elif lowers and min(lowers) >= SATIN_FROM - 1e-6:
            mat = "satin"
            if D["step"] and min(lowers) < STEP_ROW - 1e-6:
                mat = "trim"   # the 5 mm step face under the paint
        uppers = [t for k, t in kinds if k == "upper"]
        if len(uppers) == 2 and len(kinds) == 2:
            lo, hi = min(uppers), max(uppers)
            if BLADE_ROWS[0] <= lo and hi <= BLADE_ROWS[1] and n.y < -0.30:
                mat = "blade_light"
            elif SLIT_ROWS[0] <= lo and hi <= SLIT_ROWS[1] and n.y > 0.45:
                mat = "tail_light"
            elif ((lo, hi) in BLADE_WALLS and n.y < -0.30) or ((lo, hi) in SLIT_WALLS and n.y > 0.45):
                mat = "gloss_black"
        if len(lowers) == 2 and len(kinds) == 2:
            lo, hi = min(lowers), max(lowers)
            if SLOT_ROWS[0] <= lo and hi <= SLOT_ROWS[1] and n.y < -0.55:
                mat = "trim"
            elif (lo, hi) in SLOT_WALLS and n.y < -0.55:
                mat = "gloss_black"
        if not D["cut"]:
            c = poly.center
            cz = canopy_z(c.x, c.y)
            if cz is not None and c.z < cz and c.z > 0.45 and abs(c.x) < canopy_w(c.y) * 0.985:
                mat = "trim"
        poly.material_index = SLOT[mat]


def shape_body(obj, rows):
    """Vertex moves on the loft: recessed lights and air slot, panel gaps, the rocker step, arch lips."""
    me = obj.data
    rl = me.attributes["row"].data
    gy = me.attributes["gy"].data
    gs = me.attributes["gs"].data
    me.update()
    normals = [v.normal.copy() for v in me.vertices]
    fr0 = Frame(0.0)
    moves = [Vector() for _ in me.vertices]
    groove = [0.0] * len(me.vertices)
    # resolved gaps
    gaps = []
    for g in GAPS:
        if g["kind"] == "row":
            gaps.append(("row", resolve_at(g["at"]), g["y0"], g["y1"]))
        else:
            gaps.append(("st", g["y"], g["a"], g["b"]))

    def prof(d):
        q = d / (2 * GAP_W)
        return 0.0 if q >= 1.0 else (1.0 - q * q) ** 2
    for v in me.vertices:
        i = v.index
        kind, tt = rows[rl[i].value]
        n = normals[i]
        # lights: sink the blade and the slit where they face forward or back
        if kind == "upper" and BLADE_ROWS[0] <= tt <= BLADE_ROWS[1]:
            w = min(1.0, max(0.0, (-n.y - 0.2) / 0.4))
            moves[i] -= n * (NOSE_DEPTH if lamp_level() > 0 else 0.009) * w
        elif kind == "upper" and SLIT_ROWS[0] <= tt <= SLIT_ROWS[1]:
            w = min(1.0, max(0.0, (n.y - 0.35) / 0.35))
            moves[i] -= n * (TAIL_DEPTH if lamp_level() > 0 else 0.009) * w
        elif kind == "lower" and SLOT_ROWS[0] <= tt <= SLOT_ROWS[1]:
            w = min(1.0, max(0.0, (-n.y - 0.45) / 0.3))
            moves[i] -= n * 0.022 * w
        # the rocker steps in from the paint
        if D["step"] and ((kind == "lower" and tt >= STEP_ROW - 1e-6) or kind == "bfillet"):
            h = Vector((n.x, n.y, 0.0))
            if h.length > 0.2:
                moves[i] -= h.normalized() * 0.008
        # panel gaps
        if D["gaps"]:
            y, s = gy[i].value, gs[i].value
            depth = 0.0
            for g in gaps:
                if g[0] == "st":
                    d = abs(y - g[1])
                    if d >= 2 * GAP_W:
                        continue
                    sa, sb = resolve_at(g[2], g[1]), resolve_at(g[3], g[1])
                    lo, hi = min(sa, sb), max(sa, sb)
                    if lo - 1e-4 <= s <= hi + GAP_W * 2.5 / S_TOTAL:
                        depth = max(depth, prof(d))
                else:
                    d = abs(s - g[1]) * S_TOTAL
                    if d >= 2 * GAP_W or not (g[2] - GAP_W * 2.5 <= y <= g[3] + GAP_W * 2.5):
                        continue
                    depth = max(depth, prof(d))
            if depth > 0.0:
                moves[i] -= n * GAP_DEPTH * depth
                groove[i] = depth
        # wheel arch lips: the paint swells out a few mm along each arch edge
        for ay in (-AXLE_Y, AXLE_Y):
            r = math.hypot(v.co.y - ay, v.co.z - WHEEL_R)
            if ARCH_R - 0.02 < r < ARCH_R + 0.06 and abs(v.co.x) > 0.6 and v.co.z > 0.16:
                # a defined lip: a sharp rolled edge at the arch, easing out over 6 cm
                q = max(0.0, (r - ARCH_R)) / 0.06
                h = Vector((n.x, 0.0, 0.0))
                if h.length > 0.3:
                    moves[i] += h.normalized() * 0.011 * (1.0 - q) ** 3
    for v in me.vertices:
        v.co += moves[v.index]
    attr = me.attributes.new("groove", "FLOAT", "POINT")
    for i, g in enumerate(groove):
        attr.data[i].value = g
    me.update()


def pocket_cutter(name, centre, axis, udir, hu, hv, r, depth, bvh, n=6):
    """A prism cutter: rounded rectangle (half sizes hu, hv) around centre, cut along axis to depth under the surface."""
    axis = Vector(axis).normalized()
    udir = Vector(udir).normalized()
    vdir = axis.cross(udir).normalized()
    outline = rounded_rect(hu, hv, r, n)
    far = 0.0
    for a, b in outline + [(0.0, 0.0)]:
        o = Vector(centre) + udir * a + vdir * b
        hit = bvh.ray_cast(o, axis)
        if hit[0] is not None:
            far = max(far, (hit[0] - o).dot(axis))
    bm = bmesh.new()
    uvl = uv_layer(bm)
    top = [bm.verts.new(Vector(centre) + udir * a + vdir * b - axis * 0.05) for a, b in outline]
    bot = [bm.verts.new(Vector(centre) + udir * a + vdir * b + axis * (far + depth)) for a, b in outline]
    m = len(outline)
    for i in range(m):
        face(bm, (top[i], top[(i + 1) % m], bot[(i + 1) % m], bot[i]), "trim", uvl)
    face(bm, list(reversed(top)), "trim", uvl)
    face(bm, bot, "trim", uvl)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    for f in bm.faces:
        for l in f.loops:
            l[uvl].uv = (0.995, 0.995)
    o = new_object(name, bm)
    return o, far


HOOD_EXIT = dict(centre=(0.0, -1.74, 1.3), axis=(0, 0, -1), udir=(1, 0, 0), hu=0.20, hv=0.075, r=0.03, depth=0.040)
TAIL_EXITS = [dict(centre=(sx * 0.50, 2.8, 0.50), axis=(0, -1, 0), udir=(1, 0, 0), hu=0.105, hv=0.03,
                   r=0.012, depth=0.055) for sx in (1, -1)]


def cut_body(body):
    """Round wheel arches and the cooling exits, cut with one boolean."""
    cutters = []
    for sx in (1, -1):
        for sy in (-1, 1):
            bpy.ops.mesh.primitive_cylinder_add(vertices=D["arch"], radius=ARCH_R, depth=0.9,
                                                location=(sx * 1.09, sy * AXLE_Y, WHEEL_R),
                                                rotation=(0.0, math.pi / 2, 0.0))
            c = bpy.context.active_object
            give_slots(c)
            for p in c.data.polygons:
                p.material_index = SLOT["trim"]
            for loop_uv in c.data.uv_layers[0].data:
                loop_uv.uv = (0.995, 0.995)
            cutters.append(c)
    if D["extras"] >= 0:
        bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
        ex = [HOOD_EXIT] + TAIL_EXITS
        if D["extras"] >= 1:
            ex.append(PLATE)     # the licence plate's recess
        for i, e in enumerate(ex):
            c, _ = pocket_cutter("exit%d" % i, e["centre"], e["axis"], e["udir"], e["hu"], e["hv"], e["r"], e["depth"], bvh)
            cutters.append(c)
    cutter = join(cutters, "cutter")
    mod = body.modifiers.new("cut", "BOOLEAN")
    mod.operation = "DIFFERENCE"
    mod.solver = "EXACT"
    mod.object = cutter
    mod.material_mode = "TRANSFER"
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.modifier_apply(modifier=mod.name)
    bpy.data.objects.remove(cutter, do_unlink=True)


TUB_Y0, TUB_Y1 = -0.93, 1.70


def tub_floor(y):
    return Curve([(-0.93, 0.66), (-0.72, 0.46), (-0.50, 0.25), (0.52, 0.25), (0.62, 0.40), (0.70, 0.60),
                  (1.70, 0.66)])(y)


def tub_depth(y):
    """0 at the tub ends (flush under the body skin), 1 inside."""
    return smoothstep(TUB_Y0, TUB_Y0 + 0.08, y) * (1.0 - smoothstep(TUB_Y1 - 0.08, TUB_Y1, y))


def cut_cabin(body):
    """Opens the body under the glass (the tub below closes it)."""
    bm = bmesh.new()
    bm.from_mesh(body.data)
    dead = []
    for f in bm.faces:
        ok = True
        for v in f.verts:
            x, y, z = v.co
            if not (TUB_Y0 + 0.03 < y < TUB_Y1 - 0.03) or z < 0.45:
                ok = False
                break
            if abs(x) > canopy_w(y) - 0.025:
                ok = False
                break
        if ok:
            dead.append(f)
    bmesh.ops.delete(bm, geom=dead, context="FACES")
    bm.to_mesh(body.data)
    bm.free()


def build_tub():
    """The cabin tub: sill caps under the glass edge, door cards, floor, tunnel, dash cowl and rear shelf.
    Part of the body (always drawn, so near cars never show a hole)."""
    n = max(12, D["canopy"][0] // 2)
    bm = bmesh.new()
    uvl = uv_layer(bm)
    loops = []
    for i in range(n):
        t = i / (n - 1)
        y = TUB_Y0 + (TUB_Y1 - TUB_Y0) * t
        w = max(0.06, canopy_w(y))
        zb = canopy_base(y)
        k = tub_depth(y)
        fl = min(tub_floor(y), zb - 0.05)
        half = [(w + 0.004, zb - 0.004), (w - 0.07, zb - 0.010), (w - 0.09, zb - 0.045),
                (w - 0.105, fl + 0.11), (w - 0.16, fl), (0.17, fl), (0.115, fl + 0.15), (0.0, fl + 0.17)]
        # clamp: points move inwards in order and stay under the outline height
        pts = []
        lastx = 10.0
        for x, z in half:
            x = max(0.0, min(x, lastx - 0.004))
            lastx = x
            zs_ = body_z(x, y) - 0.006
            z = min(z, zb - 0.004)
            # blend towards the body skin at the ends
            z = zs_ + (z - zs_) * k if k < 1.0 else z
            pts.append((x, z))
        full = [(x, y, z) for x, z in pts] + [(-x, y, z) for x, z in reversed(pts[:-1])]
        loops.append(full)

    def mats(i, j):
        m = len(loops[0])
        jj = min(j, m - 2 - j)
        if jj <= 0:
            return "satin"       # sill cap under the glass edge
        if jj in (1, 2, 4, 5):
            return "interior"    # door cards and the carpeted floor
        return "trim"
    vs, faces = loft(bm, loops, "trim", uvl, closed=False, mats=mats, flip=False)
    # end walls up to the outline height
    for ring, flip in ((vs[0], True), (vs[-1], False)):
        y = ring[0].co.y
        zb = canopy_base(y)
        top = [bm.verts.new((v.co.x, y, max(v.co.z, zb - 0.004))) for v in ring]
        for j in range(len(ring) - 1):
            q = [ring[j], ring[j + 1], top[j + 1], top[j]]
            if flip:
                q.reverse()
            face(bm, q, "trim", uvl)
    # every face looks into the cabin: towards a point above the middle (the
    # tunnel's sides look out towards the footwells)
    ymid = 0.5 * (TUB_Y0 + TUB_Y1)
    for f in bm.faces:
        f.normal_update()
        c = f.calc_center_median()
        if abs(c.x) < 0.175 and c.z > tub_floor(c.y) + 0.01 and TUB_Y0 + 0.1 < c.y < TUB_Y1 - 0.1:
            target = Vector((math.copysign(0.6, c.x if abs(c.x) > 1e-4 else 1.0), c.y, c.z + 0.3))
        else:
            target = Vector((0.0, ymid, 1.05))
        if (target - c).dot(f.normal) < 0:
            f.normal_flip()
    o = new_object("tub", bm)
    return o


# --- Exterior parts joined into the body -----------------------------------

def body_point(y, kind, t, side=1.0):
    fr = Frame(y)
    p = fr.point(kind, t)
    f = plan_factor(y)
    return Vector((side * p.x * f, y + nose_tail_shear(kind, t, y), p.y))


def build_splitter():
    """A thin satin lip under the nose, proud of the body by about 3 cm."""
    bm = bmesh.new()
    uvl = uv_layer(bm)
    n = {3: 7, 2: 10, 1: 14}.get(LEVEL, 22)
    ys = [Y_NOSE + 0.005 + 0.75 * (i / (n - 1)) ** 1.4 for i in range(n)]
    outer, inner = [], []
    for y in ys:
        p = body_point(y, "lower", 1.0)
        h = Vector((p.x, 0.0, 0.0))
        out = Vector((p.x + 0.028 * plan_factor(y), p.y - 0.028 * (1.0 - plan_factor(y)) - 0.012, p.z - 0.012))
        inn = Vector((p.x * 0.6, p.y + 0.10, p.z - 0.012))
        outer.append(out)
        inner.append(inn)
    # mirrored ring round the nose: right side from the rear to the tip, then left back
    o_full = [Vector((-v.x, v.y, v.z)) for v in reversed(outer[1:])] + outer
    i_full = [Vector((-v.x, v.y, v.z)) for v in reversed(inner[1:])] + inner
    th = 0.010
    loops = []
    for a, b in zip(o_full, i_full):
        loops.append([b, a, a - Vector((0, 0, th)), b - Vector((0, 0, th))])
    # loft along the ring: each loop is a small rectangle section (inner top, outer top, outer bottom, inner bottom)
    loft(bm, loops, "satin", uvl, closed=True, cap0=True, cap1=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return new_object("splitter", bm)


def build_diffuser():
    """Strakes under the tail (the body floor already ramps up there)."""
    bm = bmesh.new()
    uvl = uv_layer(bm)
    xs = [0.0, 0.21, -0.21, 0.42, -0.42, 0.60, -0.60] if D["extras"] >= 1 else [0.25, -0.25, 0.55, -0.55]
    ny = 10 if D["extras"] >= 1 else 4
    for x in xs:
        th = 0.007 if abs(x) < 0.59 else 0.012
        y0, y1 = 1.30, 2.03
        top, bot = [], []
        for i in range(ny):
            y = y0 + (y1 - y0) * i / (ny - 1)
            ztop = Z_BOTTOM(y) + 0.03
            zbot = max(0.132, Z_BOTTOM(y) - 0.040 * (1.0 - 0.5 * smoothstep(1.9, 2.04, y)))
            zbot = min(zbot, ztop - 0.01)
            top.append((ztop, y))
            bot.append((zbot, y))
        loops = []
        for (zt, y), (zb, _) in zip(top, bot):
            loops.append([(x - th, y, zt), (x + th, y, zt), (x + th, y, zb), (x - th, y, zb)])
        loft(bm, loops, "satin", uvl, closed=True, cap0=True, cap1=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return new_object("diffuser", bm)


def build_underbody():
    """Floor ribs, motor housing, suspension arms, drive shafts and brake calipers (fixed to the body)."""
    bm = bmesh.new()
    uvl = uv_layer(bm)
    ex = D["extras"]
    sides = 6 if ex <= 1 else 10
    # longitudinal floor ribs and a front undertray step
    for x in (-0.36, -0.12, 0.12, 0.36):
        box(bm, (x, 0.0, 0.128), (0.03, 2.2, 0.012), "trim", uvl)
    box(bm, (0.0, -1.62, 0.150), (1.2, 0.35, 0.012), "satin", uvl)
    # motor housings between each pair of wheels
    for cy in (-AXLE_Y, AXLE_Y):
        path = [(-0.32, cy, 0.30), (0.32, cy, 0.30)]
        tube(bm, path, 0.12, sides * 2, "satin", uvl)
        for sx in (1, -1):
            hub = Vector((sx * (TRACK_X - 0.10), cy, WHEEL_R))
            tube(bm, [(sx * 0.30, cy, 0.30), hub], 0.028, sides, "metal", uvl)        # drive shaft
            for dy in (-0.16, 0.16):
                tube(bm, [(sx * 0.40, cy + dy, 0.20), hub + Vector((0, 0, -0.12))], 0.017, sides, "frame_metal", uvl)
                tube(bm, [(sx * 0.42, cy + dy * 0.8, 0.56), hub + Vector((0, 0, 0.13))], 0.015, sides, "frame_metal", uvl)
            # upright behind the brake disc (cast)
            box(bm, hub + Vector((sx * 0.025, 0.0, 0.0)), (0.035, 0.07, 0.24), "grille", uvl, bevel=0.008, segs=1)
            if D["wheel"]["disc"]:
                build_caliper(bm, uvl, sx, cy)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return new_object("underbody", bm)


def build_caliper(bm, uvl, sx, cy):
    """A brake caliper fixed to the body, straddling the disc at the trailing top of each wheel."""
    seg = max(8, D["wheel"]["seg"] // 10)
    a0, a1 = math.radians(18), math.radians(62)     # angle from the rearward horizontal, upward
    rin, rout = 0.168, 0.236
    # section in (x outward, r): a rounded C round the disc edge
    sec = [(0.005, rin), (0.098, rin), (0.103, rin + 0.008), (0.103, rout - 0.008), (0.098, rout),
           (0.005, rout), (0.0, rout - 0.008), (0.0, rin + 0.008)]
    loops = []
    for i in range(seg + 1):
        a = a0 + (a1 - a0) * i / seg
        ca, sa = math.cos(a), math.sin(a)
        loop = []
        for x, r in sec:
            r2 = r - 0.010 * (1.0 - math.sin(math.pi * i / seg)) ** 4
            loop.append((sx * (TRACK_X + x), cy + r2 * ca, WHEEL_R + r2 * sa))
        loops.append(loop)
    loft(bm, loops, "grille", uvl, closed=True, cap0=True, cap1=True)     # cast, dark anodised
    # two bolts on the outer face
    for a in (a0 + 0.12, a1 - 0.12):
        c = Vector((sx * (TRACK_X + 0.106), cy + 0.202 * math.cos(a), WHEEL_R + 0.202 * math.sin(a)))
        tube(bm, [c - Vector((sx * 0.004, 0, 0)), c + Vector((sx * 0.004, 0, 0))], 0.0075, 6, "metal", uvl)


def project_patch(bvh, centre, axis, udir, outline, offset, rings_in=(), mats=("gloss_black",), fan_mat="lens"):
    """A thin patch laid on the body: outline points (u, v) round centre are cast along axis
    onto the surface and lifted by offset. rings_in: inner outlines (scale factors) each with its material."""
    bm = bmesh.new()
    uvl = uv_layer(bm)
    axis = Vector(axis).normalized()
    udir = Vector(udir).normalized()
    vdir = axis.cross(udir).normalized()

    def cast(a, b):
        o = Vector(centre) + udir * a + vdir * b - axis * 0.5
        hit = bvh.ray_cast(o, axis)
        if hit[0] is None:
            return None
        n = hit[1].normalized()
        if n.dot(axis) > 0:
            n = -n
        return hit[0] + n * offset
    scales = [1.0] + [s for s, _ in rings_in]
    rings = []
    for sc in scales:
        ring = []
        for a, b in outline:
            p = cast(a * sc, b * sc)
            if p is None:
                bm.free()
                return None
            ring.append(bm.verts.new(p))
        rings.append(ring)
    m = len(outline)
    for k in range(len(rings) - 1):
        mat = mats[min(k, len(mats) - 1)]
        for i in range(m):
            face(bm, (rings[k][i], rings[k][(i + 1) % m], rings[k + 1][(i + 1) % m], rings[k + 1][i]), mat, uvl)
    cpt = cast(0.0, 0.0)
    cv = bm.verts.new(cpt)
    for i in range(m):
        face(bm, (rings[-1][i], rings[-1][(i + 1) % m], cv), fan_mat, uvl)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    for f in bm.faces:
        if f.normal.dot(axis) > 0:
            f.normal_flip()
    return bm


def build_details(body):
    """Sensor windows, parking sensors, reflectors, the third light, camera pods, hood and tail louvres."""
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    parts = []
    ex = D["extras"]
    cn = 3 if ex <= 1 else 5

    def add(bm, name):
        if bm is not None:
            parts.append(new_object(name, bm))
    # forward radar window low in the nose, under the air slot
    if ex >= 0:
        add(project_patch(bvh, (0.0, -2.6, 0.336), (0, 1, 0), (1, 0, 0), rounded_rect(0.075, 0.017, 0.010, cn),
                          0.0015, rings_in=[(0.86, "gloss_black")], mats=("gloss_black",), fan_mat="lens"), "radar")
    if ex >= 1:
        # parking sensors, front and rear
        for x in (-0.50, -0.2, 0.2, 0.50):
            add(project_patch(bvh, (x, -2.6, 0.336), (0, 1, 0), (1, 0, 0), rounded_rect(0.011, 0.011, 0.0105, 4),
                              0.001, rings_in=[(0.7, "gloss_black")], mats=("gloss_black",), fan_mat="lens"), "psens")
            add(project_patch(bvh, (x * (0.96 if abs(x) > 0.3 else 1.0), 2.8, 0.405), (0, -1, 0), (-1, 0, 0), rounded_rect(0.011, 0.011, 0.0105, 4),
                              0.001, rings_in=[(0.7, "gloss_black")], mats=("gloss_black",), fan_mat="lens"), "psens")
        # rear reflectors, low on the tail corners
        for sx in (1, -1):
            add(project_patch(bvh, (sx * 0.72, 2.8, 0.425), (0, -1, 0), (-1, 0, 0), rounded_rect(0.055, 0.007, 0.006, 3),
                              0.0012, rings_in=[(0.8, "reflector")], mats=("gloss_black",), fan_mat="reflector"), "reflector")
    if ex >= 0 and lamp_level() == 0:
        # third stop light on the rear deck just behind the glass (lamps node from LOD1 up)
        add(project_patch(bvh, (0.0, 1.885, 1.5), (0, 0, -1), (1, 0, 0), rounded_rect(0.17, 0.009, 0.008, 3),
                          0.0015, rings_in=[(0.8, "brake_light")], mats=("gloss_black",), fan_mat="brake_light"), "third_light")
        parts.append(build_pods())
    if ex >= 1 and lamp_level() == 0:
        parts.append(build_louvres(bvh))
    if lamp_level() >= 1:
        parts.append(build_exit_grilles(body))
        parts.append(build_small_parts(body))
    return parts


def build_pods():
    """Slim rear view camera pods on the shoulders instead of mirrors: a thin fin
    rising from the shoulder ledge just ahead of the door, a slim pod on top, a
    lens looking back."""
    bm = bmesh.new()
    uvl = uv_layer(bm)
    lv = D["extras"]
    sides = {-1: 6, 0: 8, 1: 10, 2: 14, 3: 18}[lv]
    nl = {-1: 4, 0: 6, 1: 8, 2: 12, 3: 16}[lv]
    for sx in (1, -1):
        yb = -0.72
        xb = sx * (canopy_w(yb) + 0.07)
        zb = body_z(xb, yb)
        L = 0.135
        pod_c = Vector((xb + sx * 0.035, yb + 0.02, zb + 0.050))
        # fin: a thin swept plate from the shoulder to the pod's belly
        fin = []
        for i in range(nl):
            t = i / (nl - 1)
            y = yb - 0.025 + 0.075 * t
            xf = xb + sx * 0.035 * smoothstep(0.0, 1.0, 1.0)
            z0 = body_z(xb + sx * 0.012 * t, y) - 0.006
            z1 = pod_c.z - 0.010
            xlo = xb + sx * 0.008
            xhi = pod_c.x
            fin.append([(xlo - 0.003, y, z0), (xlo + 0.003, y, z0), (xhi + 0.003, y, z1), (xhi - 0.003, y, z1)])
        loft(bm, fin, "gloss_black", uvl, closed=True, cap0=True, cap1=True)
        # pod: a slim teardrop along the car, flat sided, lens at the back
        loops = []
        for i in range(nl + 1):
            t = i / nl
            y = pod_c.y - 0.06 + L * t
            rr = 0.0165 * (math.sin(math.pi * min(1.0, 0.06 + t * 0.94)) ** 0.45) + 0.0008
            if t > 0.88:
                rr = max(rr, 0.0105)
            loops.append([(pod_c.x + rr * 1.05 * math.cos(a), y, pod_c.z + rr * 0.72 * math.sin(a))
                          for a in [2 * math.pi * k / sides for k in range(sides)]])
        vs, _ = loft(bm, loops, "gloss_black", uvl, closed=True, cap0=True, cap1=False)
        last = vs[-1]
        c = bm.verts.new(Vector((pod_c.x, pod_c.y - 0.06 + L - 0.003, pod_c.z)))
        for k in range(sides):
            face(bm, (last[k], last[(k + 1) % sides], c), "lens", uvl)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return new_object("pods", bm)


def build_louvres(bvh):
    """Slats in the hood exit and the two tail exits."""
    bm = bmesh.new()
    uvl = uv_layer(bm)
    e = HOOD_EXIT
    n_sl = 5
    nx = 10 if D["extras"] >= 2 else 6
    for k in range(n_sl):
        yc = e["centre"][1] - e["hv"] + 0.022 + (2 * e["hv"] - 0.044) * k / (n_sl - 1)
        loops = []
        for i in range(nx):
            x = -e["hu"] + 0.012 + (2 * e["hu"] - 0.024) * i / (nx - 1)
            hit = bvh.ray_cast(Vector((x, yc, 1.5)), Vector((0, 0, -1)))
            zt = (hit[0].z if hit[0] is not None else 0.7) - 0.003
            zb_ = zt - 0.030
            loops.append([(x, yc - 0.012, zt), (x, yc - 0.008, zt + 0.002), (x, yc + 0.010, zb_), (x, yc + 0.006, zb_ - 0.002)])
        loft(bm, loops, "gloss_black", uvl, closed=True, cap0=True, cap1=True)
    for e in TAIL_EXITS:
        for dz in (-0.012, 0.012):
            x0 = e["centre"][0]
            loops = []
            for i in range(5):
                x = x0 - e["hu"] + 0.006 + (2 * e["hu"] - 0.012) * i / 4
                hit = bvh.ray_cast(Vector((x, 2.8, e["centre"][2] + dz)), Vector((0, -1, 0)))
                yt = (hit[0].y if hit[0] is not None else 2.1) + 0.004
                z = e["centre"][2] + dz
                loops.append([(x, yt, z + 0.003), (x, yt - 0.03, z + 0.0), (x, yt - 0.03, z - 0.004), (x, yt, z - 0.001)])
            loft(bm, loops, "satin", uvl, closed=True, cap0=True, cap1=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return new_object("louvres", bm)


# --- Canopy -----------------------------------------------------------------

def canopy_rows(n_y):
    out = []
    for i in range(n_y):
        t = i / (n_y - 1)
        t = 0.5 - 0.5 * math.cos(math.pi * t)   # denser at both ends
        out.append(CAN_Y0 + (CAN_Y1 - CAN_Y0) * t)
    return out


def canopy_section(y, n_mid, band):
    """Half section of the glass at y, from the edge (a = 1) to the centre (a = 0):
    list of (x, z, d) where d is the distance from the edge along the glass (m).
    The first samples sit at the band distances, so the frit band ends on a row."""
    w = canopy_w(y)
    zb = canopy_base(y)
    zc = canopy_crown(y)
    if w <= 1e-5:
        return [(0.0, zb, 0.0)] * (len(band) + n_mid)
    m = 200
    pts = []
    for i in range(m + 1):
        a = 1.0 - i / m
        a2 = a ** 0.7      # dense near the edge
        x = w * a2
        pts.append((x, zb + (zc - zb) * (1.0 - a2 ** CAN_P)))
    acc = [0.0]
    for i in range(1, len(pts)):
        acc.append(acc[-1] + math.dist(pts[i], pts[i - 1]))
    total = acc[-1]

    def at(d):
        d = min(d, total)
        for i in range(len(acc) - 1):
            if acc[i] <= d <= acc[i + 1]:
                t = (d - acc[i]) / max(1e-12, acc[i + 1] - acc[i])
                return (pts[i][0] + (pts[i + 1][0] - pts[i][0]) * t, pts[i][1] + (pts[i + 1][1] - pts[i][1]) * t, d)
        return (pts[-1][0], pts[-1][1], total)
    out = []
    for d in band:
        out.append(at(d * min(1.0, total / (FRIT_W * 1.6))))
    d0 = out[-1][2]
    for k in range(1, n_mid + 1):
        out.append(at(d0 + (total - d0) * k / n_mid))
    return out


def canopy_surface_z(x, y):
    """The glass surface extended a little past its outline (for normals)."""
    w = max(canopy_w(y), 1e-4)
    zb = canopy_base(y)
    a = min(abs(x) / w, 1.0)
    return zb + (canopy_crown(y) - zb) * (1.0 - a ** CAN_P)


def canopy_normal(x, y):
    e = 0.003
    w = canopy_w(y)
    xi = max(-w + e, min(w - e, x)) if w > 2 * e else 0.0
    dzdx = (canopy_surface_z(xi + e, y) - canopy_surface_z(xi - e, y)) / (2 * e)
    dzdy = (canopy_surface_z(xi, y + e) - canopy_surface_z(xi, y - e)) / (2 * e)
    return Vector((-dzdx, -dzdy, 1.0)).normalized()


def _layer(grid, faces_of, offset, mat, n_y, ncol, uvs_of, flip=False):
    """One sheet of the canopy from the grid (rows of (x, y, z, d)), lifted along the glass normal."""
    bm = bmesh.new()
    uvl = uv_layer(bm)
    vs = {}
    for i in range(n_y):
        for j in range(ncol):
            x, y, z, d = grid[i][j]
            n = canopy_normal(x, y)
            vs[(i, j)] = bm.verts.new(Vector((x, y, z)) + n * offset)
    for i, j in faces_of:
        q = [vs[(i, j)], vs[(i, j + 1)], vs[(i + 1, j + 1)], vs[(i + 1, j)]]
        uv = uvs_of(i, j)
        if flip:
            q.reverse()
            uv = list(reversed(uv))
        face(bm, q, mat, uvl, uv)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-6)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges[:], dist=1e-7)
    return bm


def build_canopy():
    """One glass canopy, 5 mm thick (inner sheet drawn first so the far side shows through the near side),
    with the dark frit band printed on the inside of the outer sheet."""
    n_y, n_mid = D["canopy"]
    if LEVEL == 3:
        band = [0.0, FRIT_W]
    elif LEVEL == 2:
        band = [0.0, FRIT_SOLID, FRIT_W]
    else:
        band = [0.0, 0.006, 0.014, FRIT_SOLID * 0.8, FRIT_SOLID, 0.040, FRIT_W]
    nb = len(band)
    ys = canopy_rows(n_y)
    grid = []
    for y in ys:
        sec = canopy_section(y, n_mid, band)
        grid.append([(-x, y, z, d) for x, z, d in sec] + [(x, y, z, d) for x, z, d in reversed(sec[:-1])])
    ncol = len(grid[0])
    allf = [(i, j) for i in range(n_y - 1) for j in range(ncol - 1)]
    # winding: rows run along +y, columns from -x to +x; (i,j),(i,j+1),(i+1,j+1) faces down, so flip for up
    glass_uv = lambda i, j: [(j / ncol, i / n_y), ((j + 1) / ncol, i / n_y), ((j + 1) / ncol, (i + 1) / n_y), (j / ncol, (i + 1) / n_y)]
    outer = _layer(grid, allf, 0.0, "glass", n_y, ncol, glass_uv, flip=True)
    along = [0.0]
    for i in range(1, n_y):
        along.append(along[-1] + math.hypot(ys[i] - ys[i - 1], canopy_w(ys[i]) - canopy_w(ys[i - 1])))
    band_faces = [(i, j) for i in range(n_y - 1) for j in list(range(0, nb - 1)) + list(range(ncol - nb, ncol - 1))]

    def frit_uv(i, j):
        return [(along[i], grid[i][j][3]), (along[i], grid[i][j + 1][3]),
                (along[i + 1], grid[i + 1][j + 1][3]), (along[i + 1], grid[i + 1][j][3])]
    frit = _layer(grid, band_faces, -0.0012, "frit", n_y, ncol, frit_uv, flip=True)
    layers = [outer, frit]
    if D["cut"]:
        inner = _layer(grid, allf, -0.005, "glass", n_y, ncol, glass_uv, flip=False)
        layers = [inner, outer, frit]
    out = bmesh.new()
    ouv = uv_layer(out)
    for src in layers:
        m = {}
        suv = src.loops.layers.uv.get("UVMap")
        for v in src.verts:
            m[v] = out.verts.new(v.co)
        for f in src.faces:
            face(out, [m[v] for v in f.verts], SLOT_ORDER[f.material_index], ouv, [l[suv].uv.copy() for l in f.loops])
        src.free()
    if D["cut"]:
        # the glass's own edge: a strip closing the two sheets all round, green grey like a real cut edge
        ring = [(i, 0) for i in range(n_y)] + [(n_y - 1, j) for j in range(1, ncol)] + \
               [(i, ncol - 1) for i in range(n_y - 2, -1, -1)] + [(0, j) for j in range(ncol - 2, 0, -1)]
        pts = []
        for i, j in ring:
            x, y, z, d = grid[i][j]
            n = canopy_normal(x, y)
            pts.append((Vector((x, y, z)), Vector((x, y, z)) - n * 0.005))
        for k in range(len(pts)):
            a0, a1 = pts[k]
            b0, b1 = pts[(k + 1) % len(pts)]
            if (a0 - b0).length < 1e-6:
                continue
            q = [out.verts.new(a0), out.verts.new(b0), out.verts.new(b1), out.verts.new(a1)]
            f = face(out, q, "glass_edge", ouv, [(0.995, 0.995)] * 4)
            if f is not None:
                f.normal_update()
                c = f.calc_center_median()
                if f.normal.dot(Vector((c.x, c.y - 0.4, 0.0))) < 0:
                    f.normal_flip()
    out.normal_update()
    obj = new_object("canopy", out)
    obj.data.shade_smooth()
    return obj


def build_seal():
    """A rubber bead round the glass edge, on the body."""
    n_y = D["canopy"][0]
    ys = canopy_rows(n_y)[1:-1]
    sides = D["seal"]
    if sides <= 0:
        return None
    right = [Vector((canopy_w(y), y, canopy_base(y))) for y in ys]
    left = [Vector((-p.x, p.y, p.z)) for p in reversed(right)]
    loop = right + left
    bm = bmesh.new()
    uvl = uv_layer(bm)
    m = len(loop)
    rings = []
    for i in range(m):
        p = loop[i]
        t = (loop[(i + 1) % m] - loop[(i - 1) % m]).normalized()
        nb = body_normal(p.x, p.y)
        out = t.cross(nb).normalized()
        if out.dot(Vector((p.x, 0, 0))) < 0 and abs(p.x) > 0.05:
            out = -out
        elif abs(p.x) <= 0.05 and out.dot(Vector((0, p.y - 0.4, 0))) < 0:
            out = -out
        r = 0.0062
        ring = []
        for k in range(sides + 1):
            a = math.pi * k / sides
            ring.append(p + nb * 0.0012 + (out * math.cos(a) + nb * math.sin(a)) * r)
        rings.append(ring)
    rings.append(rings[0])
    loft(bm, rings, "trim", uvl, closed=False)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return new_object("seal", bm)


# --- Cabin ------------------------------------------------------------------

SEAT_X = 0.30
SEAT_Y = 0.30
FLOOR_Z = 0.25


def seat_back_section(w, depth_b, bolster, k, nsec):
    """Front (x, forward) profile of the backrest at width w; returns points left to right then the shell back."""
    pts = []
    for i in range(nsec + 1):
        u = -1.0 + 2.0 * i / nsec
        x = u * w
        ax = abs(u)
        fwd = bolster * smoothstep(0.55, 0.95, ax) - 0.010 * (1.0 - smoothstep(0.0, 0.5, ax))
        # the seam between centre panel and bolster
        fwd -= 0.006 * math.exp(-((ax - 0.56) / 0.035) ** 2)
        fwd *= k
        if ax > 0.97:
            fwd -= (ax - 0.97) / 0.03 * 0.03
        pts.append((x, fwd))
    # shell: back side, rounded
    for i in range(nsec - 1, 0, -1):
        u = -1.0 + 2.0 * i / nsec
        pts.append((u * w * 0.98, -depth_b * (1.0 - 0.35 * u * u)))
    return pts


def build_seat(bm, uvl, sx, detail):
    """A bucket seat: shaped backrest with bolsters and an integrated head rest, cushion, stitching."""
    nsec = {1: 8, 2: 14, 3: 26}[detail]
    nh = {1: 8, 2: 18, 3: 36}[detail]
    rake = math.radians(24)
    base = Vector((sx, SEAT_Y + 0.18, FLOOR_Z + 0.10))
    up = Vector((0, math.sin(rake), math.cos(rake)))
    fwd = Vector((0, -math.cos(rake), math.sin(rake)))
    loops = []
    seam_lines = {-1: [], 1: []}
    for i in range(nh + 1):
        h = i / nh
        height = 0.70 * h
        w = 0.235 - 0.03 * smoothstep(0.55, 0.72, h) - 0.05 * smoothstep(0.70, 0.78, h) + 0.0 * h
        if h > 0.78:
            w = 0.145 + 0.01 * math.sin((h - 0.78) / 0.22 * math.pi)
        bol = 0.075 * (1.0 - smoothstep(0.6, 0.78, h)) + 0.012
        k = 1.0
        dep = 0.075
        sec = seat_back_section(w, dep, bol, k, nsec)
        if h > 0.95:
            s2 = 1.0 - (h - 0.95) / 0.05 * 0.6
            sec = [(x * s2, f * s2) for x, f in sec]
        c = base + up * height
        loops.append([tuple(c + Vector((x, 0, 0)) + fwd * f) for x, f in sec])
        if detail >= 2 and 0.06 < h < 0.74:
            for side in (-1, 1):
                for off in (-0.006, 0.006):
                    u = side * (0.56 + off / max(w, 0.01))
                    fw = bol * smoothstep(0.55, 0.95, abs(u)) - 0.006 * math.exp(-((abs(u) - 0.56) / 0.035) ** 2) + 0.0015
                    seam_lines.setdefault((side, off), []).append(tuple(c + Vector((u * w, 0, 0)) + fwd * fw))
    nfront = nsec + 1

    def mats(i, j):
        # woven centre panel, leather bolsters, a gloss shell behind
        if j >= nfront - 1:
            return "gloss_black"
        return "leather" if abs(-1.0 + 2.0 * (j + 0.5) / nsec) > 0.56 else "interior"
    loft(bm, loops, "interior", uvl, closed=True, cap0=True, cap1=True, mats=mats)
    # cushion
    cl = []
    nc = {1: 5, 2: 10, 3: 20}[detail]
    for i in range(nc + 1):
        t = i / nc
        y = SEAT_Y + 0.20 - 0.50 * t
        zt = FLOOR_Z + 0.11 + 0.035 * t + 0.02 * math.sin(math.pi * t) - (0.03 * (t - 0.85) / 0.15 if t > 0.85 else 0.0)
        w = 0.24 - 0.02 * t
        sec = []
        for j in range(nsec + 1):
            u = -1.0 + 2.0 * j / nsec
            ax = abs(u)
            z = zt + 0.055 * smoothstep(0.55, 0.95, ax) - 0.005 * math.exp(-((ax - 0.56) / 0.035) ** 2)
            if ax > 0.97:
                z -= (ax - 0.97) / 0.03 * 0.03
            sec.append((sx + u * w, y, z))
        sec.append((sx + w * 0.98, y, FLOOR_Z + 0.02))
        sec.append((sx - w * 0.98, y, FLOOR_Z + 0.02))
        cl.append(sec)
        if detail >= 2 and 0.05 < t < 0.9:
            for side in (-1, 1):
                for off in (-0.006, 0.006):
                    u = side * (0.56 + off / w)
                    z = zt + 0.055 * smoothstep(0.55, 0.95, abs(u)) - 0.005 * math.exp(-((abs(u) - 0.56) / 0.035) ** 2) + 0.0015
                    seam_lines.setdefault(("c", side, off), []).append((sx + u * w, y, z))

    def cmats(i, j):
        if j >= nsec:
            return "gloss_black"
        return "leather" if abs(-1.0 + 2.0 * (j + 0.5) / nsec) > 0.56 else "interior"
    loft(bm, cl, "interior", uvl, closed=True, cap0=True, cap1=True, mats=cmats)
    # stitching: two thin lines either side of each seam
    for key, line in seam_lines.items():
        if len(line) >= 3:
            tube(bm, line, 0.0011, 4 if detail >= 3 else 3, "stitch", uvl, caps=False)
    if detail >= 3:
        # seat rails and the side shell trim
        for dx in (-0.16, 0.16):
            box(bm, (sx + dx, SEAT_Y - 0.02, FLOOR_Z + 0.015), (0.025, 0.62, 0.02), "metal", uvl, bevel=0.004, segs=2)
    return loops


def build_cabin():
    detail = D["cabin"]
    bm = bmesh.new()
    uvl = uv_layer(bm)
    if detail == 0:
        # phones: block seats and a dash under the tinted glass (no tub at this level)
        for sx in (SEAT_X, -SEAT_X):
            box(bm, (sx, 0.22, 0.60), (0.44, 0.48, 0.10), "interior", uvl, bevel=0.04, segs=1)
            box(bm, (sx, 0.48, 0.78), (0.42, 0.10, 0.40), "interior", uvl, rot=rot_x(math.radians(-24)), bevel=0.045, segs=1)
        box(bm, (0.0, -0.55, 0.80), (1.15, 0.28, 0.10), "interior", uvl, rot=rot_x(math.radians(12)), bevel=0.04, segs=1)
        tube(bm, [(-0.30 + 0.17 * math.cos(a), -0.30, 0.84 + 0.17 * math.sin(a)) for a in
                  [2 * math.pi * k / 16 for k in range(16)]], 0.018, 4, "satin", uvl, closed_path=True)
        return new_object("cabin", bm)
    seats = []
    for sx in (SEAT_X, -SEAT_X):
        seats.append(build_seat(bm, uvl, sx, detail))
    # dash: a slim beam between the sill caps, a driver display and a centre screen
    yd = -0.66
    wd = canopy_w(yd) - 0.10
    nx = {1: 8, 2: 16, 3: 40}[detail]
    loops = []
    for i in range(nx + 1):
        x = -wd + 2 * wd * i / nx
        zt = 0.705 + 0.012 * math.cos(math.pi * x / (2 * wd))
        loops.append([(x, yd - 0.16, zt - 0.01), (x, yd + 0.03, zt + 0.004), (x, yd + 0.07, zt - 0.03),
                      (x, yd + 0.05, zt - 0.075), (x, yd - 0.16, zt - 0.06)])
    loft(bm, loops, "interior", uvl, closed=True, cap0=True, cap1=True)
    for cx, cy, cz, sw, sh, tilt in ((-SEAT_X, -0.55, 0.80, 0.27, 0.095, 18), (0.0, -0.50, 0.745, 0.19, 0.12, 34)):
        R = rot_x(math.radians(tilt))
        box(bm, (cx, cy, cz), (sw + 0.012, 0.014, sh + 0.012), "gloss_black", uvl, rot=R, bevel=0.004, segs=1)
        n = R @ Vector((0, 1, 0))
        c = Vector((cx, cy, cz)) + n * 0.0075
        a = R @ Vector((sw / 2, 0, 0))
        b = R @ Vector((0, 0, sh / 2))
        vs = [bm.verts.new(c - a - b), bm.verts.new(c + a - b), bm.verts.new(c + a + b), bm.verts.new(c - a + b)]
        f = face(bm, vs, "screen", uvl, [(0, 0), (1, 0), (1, 1), (0, 1)])
        f.normal_update()
        if f.normal.dot(n) < 0:
            f.normal_flip()
            for l in f.loops:
                l[uvl].uv = (1.0 - l[uvl].uv.x, l[uvl].uv.y)
        if detail >= 2:
            box(bm, (cx, cy + 0.03, cz - sh / 2 - 0.03), (0.03, 0.03, 0.06), "gloss_black", uvl, bevel=0.006, segs=1)
    # steering yoke: open topped grips, two spokes, a hub with a small pad; column to the dash
    yc = Vector((-SEAT_X, -0.40, 0.69))
    R = rot_x(math.radians(24))
    path = [(-0.130, 0.055), (-0.145, 0.02), (-0.145, -0.03), (-0.12, -0.075), (-0.06, -0.088), (0.0, -0.090),
            (0.06, -0.088), (0.12, -0.075), (0.145, -0.03), (0.145, 0.02), (0.130, 0.055)]
    pts = [yc + R @ Vector((x, 0.0, z)) for x, z in path]
    radius = [0.016 if abs(x) > 0.1 else 0.012 for x, z in path]
    tube(bm, pts, radius, {1: 5, 2: 8, 3: 14}[detail], "interior", uvl)
    for x0 in (-0.13, 0.13):
        tube(bm, [yc + R @ Vector((x0, 0.0, -0.005)), yc + R @ Vector((0.0, 0.0, -0.01))], 0.010, 6, "gloss_black", uvl)
    hub = [yc + R @ Vector((0, -0.012, -0.012)), yc + R @ Vector((0, 0.012, -0.012))]
    tube(bm, hub, 0.045, 12 if detail >= 2 else 6, "gloss_black", uvl)
    tube(bm, [yc + R @ Vector((0, -0.012, -0.012)), Vector((-SEAT_X, -0.58, 0.64))], 0.03, 8, "gloss_black", uvl)
    if detail >= 3:
        # air vents in the dash face, pedals, door pulls, floor mats
        for vx in (-0.52, -0.08, 0.08, 0.52):
            for k in range(5):
                box(bm, (vx, yd + 0.058, 0.655 + k * 0.007), (0.10, 0.012, 0.0025), "gloss_black", uvl, rot=rot_x(math.radians(-20)))
            box(bm, (vx, yd + 0.052, 0.669), (0.112, 0.006, 0.044), "satin", uvl, bevel=0.003, segs=2)
        for px, w_ in ((-SEAT_X - 0.07, 0.05), (-SEAT_X + 0.05, 0.08)):
            box(bm, (px, -0.80, FLOOR_Z + 0.14), (w_, 0.012, 0.09), "metal", uvl, rot=rot_x(math.radians(-35)), bevel=0.004, segs=2)
        for sx_ in (1, -1):
            yy = 0.05
            ww = canopy_w(yy) - 0.105
            tube(bm, [(sx_ * ww, yy - 0.12, 0.61), (sx_ * (ww - 0.025), yy - 0.08, 0.60), (sx_ * (ww - 0.025), yy + 0.08, 0.60),
                      (sx_ * ww, yy + 0.12, 0.61)], 0.009, 8, "satin", uvl)
    if detail >= 2:
        for sx_ in (1, -1):
            # floor mats (the model name is printed on them, cabin_marks), speaker grilles in the door cards
            box(bm, (sx_ * SEAT_X, -0.42, FLOOR_Z + 0.006), (0.40, 0.42, 0.008), "interior", uvl, bevel=0.003, segs=2 if detail >= 3 else 1)
            yy = -0.25
            ww = canopy_w(yy) - 0.118
            c = Vector((sx_ * ww, yy, 0.47))
            ring_disc(bm, uvl, c, Vector((-sx_, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1)), 0.0, 0.055, 16 if detail >= 3 else 10, "grille")
            ring_disc(bm, uvl, c + Vector((sx_ * 0.001, 0, 0)), Vector((-sx_, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1)), 0.055, 0.062,
                      16 if detail >= 3 else 10, "metal")
        # switchgear on the yoke's spokes: two small buttons each side
        Ry = rot_x(math.radians(24))
        ycy = Vector((-SEAT_X, -0.40, 0.69))
        for bx in (-0.085, -0.06, 0.06, 0.085):
            box(bm, ycy + Ry @ Vector((bx, 0.012, -0.006)), (0.014, 0.006, 0.010), "gloss_black", uvl, rot=Ry, bevel=0.002, segs=1)
    # console on the tunnel
    box(bm, (0.0, -0.10, FLOOR_Z + 0.20), (0.15, 0.80, 0.05), "gloss_black", uvl, bevel=0.012, segs=2 if detail >= 2 else 1)
    if detail >= 2:
        for i in range(4):
            box(bm, (0.0, -0.36 + i * 0.045, FLOOR_Z + 0.228), (0.05, 0.022, 0.008), "metal", uvl, bevel=0.003, segs=1)
    # roll hoop behind the seats, following the glass
    yh = 0.64
    wh = canopy_w(yh) - 0.07
    hp = []
    nh = 16 if detail >= 2 else 8
    for i in range(nh + 1):
        x = -wh + 2 * wh * i / nh
        cz = canopy_z(x, yh)
        hp.append((x, yh, (cz if cz is not None else 0.8) - 0.055))
    hp = [(hp[0][0], yh, canopy_base(yh) - 0.02)] + hp + [(hp[-1][0], yh, canopy_base(yh) - 0.02)]
    tube(bm, hp, 0.021, {1: 5, 2: 8, 3: 16}[detail], "frame_metal", uvl)
    # forward camera housing behind the glass at the top of the windscreen
    yc2 = -0.45
    cz = canopy_z(0.0, yc2)
    box(bm, (0.0, yc2, cz - 0.03), (0.11, 0.07, 0.035), "gloss_black", uvl, bevel=0.01, segs=1)
    # belts: three point, lying on the empty seats
    if detail >= 2:
        sb = bmesh.new()
        sbuv = uv_layer(sb)
        for sx in (SEAT_X, -SEAT_X):
            build_seat(sb, sbuv, sx, detail)
        seat_obj = new_object("_seats_tmp", sb)
        sbvh = BVHTree.FromObject(seat_obj, bpy.context.evaluated_depsgraph_get())
        bpy.data.objects.remove(seat_obj, do_unlink=True)
        for sx in (SEAT_X, -SEAT_X):
            out = 1.0 if sx > 0 else -1.0
            rake = math.radians(24)
            fwd = Vector((0, -math.cos(rake), math.sin(rake)))
            a = Vector((sx + out * 0.13, SEAT_Y + 0.18 + 0.66 * math.sin(rake), FLOOR_Z + 0.10 + 0.66 * math.cos(rake)))
            b = Vector((sx - out * 0.20, SEAT_Y + 0.04, FLOOR_Z + 0.16))
            c = Vector((sx + out * 0.23, SEAT_Y + 0.10, FLOOR_Z + 0.15))
            for p0, p1, dirn in ((a, b, -fwd), (c, b, Vector((0, 0.3, -1)).normalized())):
                path = []
                for i in range(13):
                    t = i / 12
                    p = p0.lerp(p1, t)
                    d = dirn if t < 0.75 else (dirn.lerp(Vector((0, 0, -1)), (t - 0.75) / 0.25)).normalized()
                    hit = sbvh.ray_cast(p - d * 0.25, d)
                    path.append((hit[0] - d * 0.004) if hit[0] is not None else p)
                strap(bm, uvl, path, 0.044, 0.0025, "satin")
            box(bm, b + Vector((0, 0, 0.01)), (0.03, 0.05, 0.018), "metal", uvl, bevel=0.004, segs=1)
    return new_object("cabin", bm)


def strap(bm, uvl, path, width, th, mat):
    path = [Vector(p) for p in path]
    loops = []
    for i in range(len(path)):
        t = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
        side = t.cross(Vector((0, 0, 1)))
        if side.length < 1e-4:
            side = Vector((1, 0, 0))
        side.normalize()
        nrm = side.cross(t).normalized()
        p = path[i]
        loops.append([p - side * width / 2, p + side * width / 2, p + side * width / 2 + nrm * th, p - side * width / 2 + nrm * th])
    loft(bm, loops, mat, uvl, closed=True, cap0=True, cap1=True)


# --- Wheels -----------------------------------------------------------------

def tyre_profile(level):
    """(x, r, tag) from the inner bead round the tread to the outer bead; x outward.
    level 0: outline only; 1: two grooves; 2: four grooves and a full sidewall; 3: plus the rim protector."""
    side_in = [(-0.112, 0.262), (-0.121, 0.278), (-0.127, 0.298), (-0.1295, 0.318), (-0.1275, 0.336), (-0.121, 0.348),
               (-0.112, 0.3555), (-0.100, 0.3597)]
    if level <= 1:
        side_in = [side_in[0], side_in[2], side_in[4], side_in[6], side_in[7]] if level == 1 else \
                  [side_in[0], side_in[3], side_in[6]]
    side_out = [(-x, r) for x, r in reversed(side_in)]
    grooves = [-0.066, -0.022, 0.022, 0.066] if level >= 2 else ([-0.04, 0.04] if level == 1 else [])
    tread = []
    if grooves:
        xs = [-0.090]
        for g in grooves:
            xs += [g - 0.0055, g - 0.004, g + 0.004, g + 0.0055]
        xs += [0.090]
        for x in xs:
            r = 0.3600
            for g in grooves:
                if abs(x - g) < 0.0045:
                    r = 0.3540
            tread.append((x, r))
    else:
        tread = [(0.0, 0.3602)]
    prof = [(x, r, "side_in") for x, r in side_in] + [(x, r, "tread") for x, r in tread] + \
           [(x, r, "side_out") for x, r in side_out]
    if level >= 3:
        # rim protector bead on the outer sidewall
        prof = prof[:-1] + [(0.120, 0.2745, "side_out"), (0.1245, 0.2715, "side_out"), (0.118, 0.2675, "side_out"),
                            (0.112, 0.262, "side_out")]
    return prof


# The tyre UV: U round the wheel, V by canonical arc length of the full profile (same at every level).
def _tyre_v_table():
    prof = tyre_profile(3)
    acc = [0.0]
    for i in range(1, len(prof)):
        acc.append(acc[-1] + math.dist(prof[i][:2], prof[i - 1][:2]))
    return prof, acc


_TV_PROF, _TV_ACC = _tyre_v_table()
TYRE_V_TOTAL = _TV_ACC[-1]


def tyre_v(x, r):
    """Canonical V of a profile point (nearest point on the full profile)."""
    best, bv = 1e9, 0.0
    for i in range(len(_TV_PROF) - 1):
        a = Vector(_TV_PROF[i][:2])
        b = Vector(_TV_PROF[i + 1][:2])
        p = Vector((x, r))
        ab = b - a
        t = max(0.0, min(1.0, (p - a).dot(ab) / max(1e-12, ab.dot(ab))))
        d = (a + ab * t - p).length
        if d < best:
            best = d
            bv = (_TV_ACC[i] + ab.length * t) / TYRE_V_TOTAL
    return bv


# Right side wheels mirror the tyre's U so the moulded lettering reads the right way on both sides.
TYRE_MIRROR_RIGHT = True
# V range of the outer sidewall's lettering band (computed from the full profile)
SIDEWALL_BAND = (tyre_v(0.1275, 0.336), tyre_v(0.121, 0.278))


def _orient(f, out):
    if f is None:
        return
    f.normal_update()
    if f.normal.dot(out) < 0:
        f.normal_flip()


def spoke_wheel(bm, uvl, outer, wd):
    """Five twin spokes from a hub to a polished lip, machined faces (metal) with dark painted
    sides (wheel_cover), a centre cap, five bolts, the lit ring in the lip's groove."""
    seg = wd["seg"]
    n_sp = 10
    r_hub, r_rim = 0.074, 0.251
    nsp = wd["sp"]
    ch = wd["ch"]
    ox = Vector((outer, 0.0, 0.0))

    def P(r, a, x):
        return Vector((x * outer, r * math.cos(a), r * math.sin(a)))

    def uvp(p):
        return (0.5 + 0.5 * p.y / 0.28, 0.5 + 0.5 * p.z / 0.28)

    def quad(vs, mat, out):
        f = face(bm, vs, mat, uvl, [uvp(v.co) for v in vs])
        _orient(f, out)
        return f

    # spokes
    for k in range(n_sp):
        base = 2 * math.pi * (k // 2) / 5 + (0.115 if k % 2 else -0.115)
        rings = []
        for i in range(nsp + 1):
            t = i / nsp
            r = r_hub + (r_rim - r_hub) * t
            w = 0.0165 - 0.0050 * t
            # twin spokes meet at the hub and part towards the rim
            a = base * 1.0 + (0.0 if True else 0.0)
            a = 2 * math.pi * (k // 2) / 5 + (0.115 if k % 2 else -0.115) * (0.35 + 0.65 * t)
            xf = 0.1110 + 0.0150 * t ** 0.8         # dished: the hub sits deeper
            xb = xf - 0.034 + 0.010 * t
            if ch:
                sec = [(-w, xf - 0.0032), (-w * 0.80, xf), (w * 0.80, xf), (w, xf - 0.0032), (w * 0.85, xb), (-w * 0.85, xb)]
            else:
                sec = [(-w, xf), (w, xf), (w * 0.85, xb), (-w * 0.85, xb)]
            rings.append([bm.verts.new(P(r, a + s / r, x)) for s, x in sec])
        m = len(rings[0])
        for i in range(nsp):
            t = (i + 0.5) / nsp
            r = r_hub + (r_rim - r_hub) * t
            a = 2 * math.pi * (k // 2) / 5 + (0.115 if k % 2 else -0.115) * (0.35 + 0.65 * t)
            for j in range(m):
                j2 = (j + 1) % m
                vs = [rings[i][j], rings[i][j2], rings[i + 1][j2], rings[i + 1][j]]
                c = sum((v.co for v in vs), Vector()) / 4
                axis_pt = P(r, a, 0.1110 + 0.0150 * t ** 0.8 - 0.015)
                face_top = (ch and j in (0, 1, 2)) or ((not ch) and j == 0)
                quad(vs, "metal" if face_top else "wheel_cover", c - axis_pt)
    # hub: centre cap, groove, machined face, chamfer down to the spokes' roots
    hub = [(0.0, 0.1175, "metal"), (0.031, 0.1175, "gloss_black"), (0.034, 0.1135, "metal"),
           (0.080, 0.1110, "wheel_cover"), (0.088, 0.0960, None)]
    hs = max(12, seg // 2)
    prev = None
    for k, (r, x, mat) in enumerate(hub):
        ring = [bm.verts.new(P(r, 2 * math.pi * i / hs, x)) for i in range(hs)] if r > 0 else None
        if prev is not None and pmat is not None:
            for i in range(hs):
                i2 = (i + 1) % hs
                if prev == "c":
                    vs = [cv, ring[i], ring[i2]]
                    f = face(bm, vs, pmat, uvl, [uvp(v.co) for v in vs])
                    _orient(f, ox)
                else:
                    quad([prev[i], ring[i], ring[i2], prev[i2]], pmat, ox)
        if r == 0:
            cv = bm.verts.new(P(0, 0, x))
            prev = "c"
        else:
            prev = ring
        pmat = mat
    # bolts on the hub face
    for j in range(5):
        a = 2 * math.pi * (j + 0.5) / 5
        c = P(0.056, a, 0.1110)
        r0, r1, r2 = [], [], []
        for h in range(6):
            b = 2 * math.pi * h / 6 + a
            off = Vector((0, math.cos(b), math.sin(b)))
            r0.append(bm.verts.new(c + off * 0.0085 - ox * 0.001))
            r1.append(bm.verts.new(c + off * 0.0085 + ox * 0.0050))
            r2.append(bm.verts.new(c + off * 0.0062 + ox * 0.0062))
        for h in range(6):
            h2 = (h + 1) % 6
            for ra, rb in ((r0, r1), (r1, r2)):
                quad([ra[h], ra[h2], rb[h2], rb[h]], "metal", (ra[h].co + ra[h2].co) / 2 - c + ox * 0.002)
        f = face(bm, list(r2), "metal", uvl, [uvp(v.co) for v in r2])
        _orient(f, ox)
    # the lip: barrel face behind the spokes, the lit groove, the polished lip curling over the bead
    lip = [(0.2470, 0.1040, "rim_light"), (0.2470, 0.1205, "gloss_black"), (0.2510, 0.1235, "metal"),
           (0.2580, 0.1268, "metal"), (0.2665, 0.1262, "metal"), (0.2745, 0.1215, None)]
    prev = None
    for k, (r, x, mat) in enumerate(lip):
        ring = [bm.verts.new(P(r, 2 * math.pi * i / seg, x)) for i in range(seg)]
        if prev is not None:
            pr, px, pm = lip[k - 1]
            for i in range(seg):
                i2 = (i + 1) % seg
                a = 2 * math.pi * (i + 0.5) / seg
                radial = Vector((0, math.cos(a), math.sin(a)))
                out = -radial if abs(r - pr) < 1e-6 else ox
                quad([prev[i], ring[i], ring[i2], prev[i2]], pm, out)
        prev = ring
    if not wd["disc"]:
        # no brake at this level: a dark back plate behind the spokes
        back = [bm.verts.new(P(0.25, 2 * math.pi * i / seg, 0.06)) for i in range(seg)]
        c = bm.verts.new(P(0, 0, 0.06))
        for i in range(seg):
            vs = [back[i], back[(i + 1) % seg], c]
            f = face(bm, vs, "trim", uvl, [uvp(v.co) for v in vs])
            _orient(f, ox)


def build_wheel(name, cx, cy):
    wd = D["wheel"]
    seg = wd["seg"]
    outer = 1.0 if cx > 0 else -1.0
    bm = bmesh.new()
    uvl = uv_layer(bm)
    prof = tyre_profile(wd["tyre"])
    vv = [tyre_v(x, r) for x, r, _ in prof]
    rings = []
    for i in range(seg):
        a = 2.0 * math.pi * i / seg
        ca, sa = math.cos(a), math.sin(a)
        ring = []
        for k, (x, r, tag) in enumerate(prof):
            rr = r
            if wd["blocks"] and tag == "tread" and abs(x) > 0.072 and (i % 4 == 0):
                rr -= 0.0045   # lateral grooves between shoulder blocks
            ring.append(bm.verts.new((x * outer, rr * ca, rr * sa)))
        rings.append(ring)
    for i in range(seg):
        i2 = (i + 1) % seg
        u1, u2 = i / seg, (i + 1) / seg
        for k in range(len(prof) - 1):
            q = (rings[i][k], rings[i2][k], rings[i2][k + 1], rings[i][k + 1])
            uv = [(u1, vv[k]), (u2, vv[k]), (u2, vv[k + 1]), (u1, vv[k + 1])]
            if outer < 0 and TYRE_MIRROR_RIGHT:
                uv = [(1.0 - a, b) for a, b in uv]     # the sidewall marks read right way round on both sides
            if outer < 0:
                q = tuple(reversed(q))
                uv = list(reversed(uv))
            face(bm, q, "tyre", uvl, uv)
    if wd["cover"] == "spokes":
        # third detail pass: a real multi piece wheel (twin spokes with machined faces, a hub,
        # a polished lip), so the brake shows through and the wheel reads as metal, not a disc
        spoke_wheel(bm, uvl, outer, wd)
    else:
        # the cover: a polar grid from the centre to the rim flange
        # (r, x, material of the band outward from this ring)
        if wd["cover"] == "slots":
            cov = [(0.0, 0.1315, "metal"), (0.024, 0.1305, "metal"), (0.031, 0.1295, "metal"), (0.0335, 0.1245, "gloss_black"),
                   (0.038, 0.1240, "wheel_cover"), (0.094, 0.1240, "wheel_cover"), (0.0985, 0.1285, "wheel_cover"),
                   (0.148, 0.1290, "gloss_black"), (0.1515, 0.1225, "wheel_cover"), (0.170, 0.1232, "wheel_cover"),
                   (0.222, 0.1255, "wheel_cover"), (0.2345, 0.1268, "gloss_black"), (0.2395, 0.1270, "gloss_black"),
                   (0.2425, 0.1165, "rim_light"), (0.2585, 0.1165, "gloss_black"), (0.2615, 0.1265, "gloss_black"),
                   (0.2715, 0.1255, "gloss_black"), (0.2745, 0.1215, "gloss_black")]
        elif wd["seg"] >= 24:
            cov = [(0.0, 0.1295, "metal"), (0.031, 0.1290, "wheel_cover"), (0.150, 0.1260, "gloss_black"),
                   (0.153, 0.1245, "wheel_cover"), (0.2345, 0.1268, "gloss_black"), (0.2425, 0.1180, "rim_light"),
                   (0.2585, 0.1180, "gloss_black"), (0.2745, 0.1215, "gloss_black")]
        else:
            cov = [(0.0, 0.1290, "wheel_cover"), (0.2345, 0.1268, "gloss_black"), (0.2425, 0.1180, "rim_light"),
                   (0.2585, 0.1180, "gloss_black"), (0.2745, 0.1215, "gloss_black")]
        slot_band = (0.170, 0.222)
        n_slots = 5
        per = seg // n_slots
        slot_len = max(1, int(round(per * 0.42)))

        def slot_seg(i):
            return (i % per) < slot_len

        def is_hole(k, i):
            if wd["cover"] != "slots":
                return False
            r0, r1 = cov[k][0], cov[k + 1][0]
            return abs(r0 - slot_band[0]) < 1e-6 and abs(r1 - slot_band[1]) < 1e-6 and slot_seg(i)
        cv = []
        for k, (r, x, m) in enumerate(cov):
            if r == 0.0:
                cv.append([bm.verts.new((x * outer, 0.0, 0.0))] * seg)
                continue
            ring = []
            for i in range(seg):
                a = 2.0 * math.pi * i / seg
                xx = x
                if wd["fins"] and 0.0985 <= r <= 0.148 and ((i + per // 2) % per) in (0,):
                    xx += 0.0035
                ring.append(bm.verts.new((xx * outer, r * math.cos(a), r * math.sin(a))))
            cv.append(ring)
        hole_edges = []
        for k in range(len(cov) - 1):
            m = cov[k][2]
            for i in range(seg):
                i2 = (i + 1) % seg
                if is_hole(k, i):
                    continue
                mm = m
                if cov[k][0] == 0.0:
                    q = (cv[k][0], cv[k + 1][i], cv[k + 1][i2])
                else:
                    q = (cv[k][i], cv[k + 1][i], cv[k + 1][i2], cv[k][i2])
                if outer < 0:
                    q = tuple(reversed(q))
                uvs = [((0.5 + 0.5 * v.co.y / 0.28), (0.5 + 0.5 * v.co.z / 0.28)) for v in q]
                face(bm, q, mm, uvl, uvs)
        # slot walls (the cover is 8 mm thick)
        if wd["cover"] == "slots":
            kb = next(k for k in range(len(cov) - 1) if abs(cov[k][0] - slot_band[0]) < 1e-6)
            wall = 0.009
            for i in range(seg):
                if not slot_seg(i):
                    continue
                i2 = (i + 1) % seg
                edges = [(cv[kb][i2], cv[kb][i]), (cv[kb + 1][i], cv[kb + 1][i2])]
                if not slot_seg((i - 1) % seg):
                    edges.append((cv[kb][i], cv[kb + 1][i]))
                if not slot_seg((i + 1) % seg):
                    edges.append((cv[kb + 1][i2], cv[kb][i2]))
                for a, b in edges:
                    a2 = bm.verts.new(a.co - Vector((outer * wall, 0, 0)))
                    b2 = bm.verts.new(b.co - Vector((outer * wall, 0, 0)))
                    q = (a, b, b2, a2)
                    if outer < 0:
                        q = tuple(reversed(q))
                    face(bm, q, "wheel_cover", uvl, [(0.5, 0.5)] * 4)
            # bolts round the centre lock
            nb = wd["bolts"]
            if nb:
                for j in range(5):
                    a = 2.0 * math.pi * (j + 0.5) / 5 + 2.0 * math.pi * (slot_len / 2) / seg
                    c = Vector((0.1240 * outer, 0.068 * math.cos(a), 0.068 * math.sin(a)))
                    ring0, ring1, ring2 = [], [], []
                    for h in range(6):
                        b = a + math.pi / 6 + 2 * math.pi * h / 6
                        off = Vector((0, math.cos(b), math.sin(b)))
                        ring0.append(bm.verts.new(c + off * 0.0095 - Vector((outer * 0.001, 0, 0))))
                        ring1.append(bm.verts.new(c + off * 0.0095 + Vector((outer * 0.0055, 0, 0))))
                        ring2.append(bm.verts.new(c + off * 0.0070 + Vector((outer * 0.0068, 0, 0))))
                    for h in range(6):
                        h2 = (h + 1) % 6
                        for ra, rb in ((ring0, ring1), (ring1, ring2)):
                            q = (ra[h], ra[h2], rb[h2], rb[h])
                            if outer < 0:
                                q = tuple(reversed(q))
                            face(bm, q, "metal", uvl, [(0.5, 0.5)] * 4)
                    top = list(ring2) if outer > 0 else list(reversed(ring2))
                    face(bm, top, "metal", uvl, [(0.5, 0.5)] * 6)
    # rim barrel and the back of the wheel, seen through the slots
    if wd["disc"]:
        nb_ = seg
        barrel = []
        for x, r in ((0.118, 0.2600), (-0.110, 0.2600), (-0.110, 0.04)):
            barrel.append([bm.verts.new((x * outer, r * math.cos(2 * math.pi * i / nb_), r * math.sin(2 * math.pi * i / nb_)))
                           for i in range(nb_)])
        for k, m in ((0, "satin"), (1, "trim")):
            for i in range(nb_):
                i2 = (i + 1) % nb_
                q = (barrel[k][i], barrel[k][i2], barrel[k + 1][i2], barrel[k + 1][i])
                if outer < 0:
                    q = tuple(reversed(q))
                face(bm, q, m, uvl, [(0.5, 0.5)] * 4)
        # vented brake disc and its hat
        # friction faces in brushed steel (darker than the machined spokes), vented edge, dark hat
        disc = [(0.030, 0.124, "brake_disc"), (0.030, 0.206, "vent"), (0.066, 0.206, "brake_disc"), (0.066, 0.124, "trim"),
                (0.078, 0.118, "trim"), (0.078, 0.045, None)]
        dv = []
        for x, r, m in disc:
            dv.append([bm.verts.new((x * outer, r * math.cos(2 * math.pi * i / seg), r * math.sin(2 * math.pi * i / seg)))
                       for i in range(seg)])
        for k in range(len(disc) - 1):
            m = disc[k][2]
            for i in range(seg):
                i2 = (i + 1) % seg
                mm = m
                if mm == "vent":      # the rim of the disc: vents between the two plates
                    mm = "trim" if i % 2 == 0 else "brake_disc"
                q = (dv[k][i], dv[k][i2], dv[k + 1][i2], dv[k + 1][i])
                if outer < 0:
                    q = tuple(reversed(q))
                r0 = disc[k][1]
                uvs = [((i + (1 if v in (dv[k][i2], dv[k + 1][i2]) else 0)) / seg * 12.0,
                        disc[k + (1 if v in (dv[k + 1][i], dv[k + 1][i2]) else 0)][1] * 4.0) for v in q]
                face(bm, q, mm, uvl, uvs)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-6)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges[:], dist=1e-7)
    if badge_level() >= 1 and wd["cover"] in ("slots", "spokes"):
        # the maker's emblem on the centre cap: raised bright metal, enamel inlay
        mk = Marks("cap")
        mk.emblem(None, Vector((0.1315 * outer, 0.0, 0.0)), (-outer, 0.0, 0.0), (0.0, outer, 0.0), 0.046, 0.0014,
                  MAKER["id"], flat=True)
        _merge_bm(bm, mk.bm)
    bm.normal_update()
    o = new_object(name, bm)
    o.location = (cx, cy, WHEEL_R)
    return o


# --- Third detail pass: lamps, badges, race trim, finer detail ---------------
#
# Lamps (LOD0, LOD1 and the top models; LOD2 and LOD3 keep the flat glowing
# band, which reads the same at their distance): the nose blade and the tail
# slit are sunk into real channels behind a clear outer lens with a thin seal.
# Inside the nose: a light guide along the top of the channel (the daytime
# light, slot blade_light), a row of small projector lenses at each corner
# (slot headlamp: a glass element with a dark throat, a chrome bezel and a
# faceted chrome bowl, heat sink fins behind), a row of LED emitters on a
# carrier in the middle and an indicator element at each outer end. Inside
# the tail: two layered light guides (tail_light), a brake LED strip behind
# them (brake_light), a reverse element in the middle, indicators at the
# ends, behind a red tinted lens. Vertex colour B marks emitter faces (1) and
# the lit housing floor (GLOW_FLOOR), read by materials/car/lamp.gdshader.
#
# Badges (art_src/cars/badges): the maker's emblem on the nose as raised bright
# metal with an enamel inlay, the wordmark across the tail and the model name
# on its right corner as separate raised letters, emblems on the wheel centre
# caps and the steering yoke, the maker's mark printed on the calipers, etched
# in a corner of the windscreen and on the headlamp lens, the licence plate in
# its recess, the model name on the floor mats. Printed marks read the
# distance field atlas materials/car/badges.png; vertex colour RGB is their
# ink, A whether the backing panel shows.
#
# Race trim (node "decals"): number panels on the doors and three sponsor
# plates; the loader shows it on race cars and hides it in the showroom.

sys.path.insert(0, os.path.join(HERE, "badges"))
import marks as MK  # noqa: E402

MAKER = MK.maker_of("blade")
EMITTERS = {"blade_light", "headlamp", "tail_light", "brake_light", "reverse_light", "indicator_left", "indicator_right"}
GLOW_FLOOR = 0.45            # the lit channel floor behind the lens
NOSE_DEPTH = 0.040           # how deep the blade channel is sunk at lamp levels
TAIL_DEPTH = 0.030
LAMP_DETAIL = {"t400": 3, "t250": 3, "t150": 2, 0: 2, 1: 1, 2: 0, 3: 0}
BADGE_DETAIL = {"t400": 3, "t250": 3, "t150": 2, 0: 2, 1: 1, 2: 1, 3: -1}
PLATE = dict(centre=(0.0, 2.8, 0.50), axis=(0, -1, 0), udir=(1, 0, 0), hu=0.178, hv=0.047, r=0.008, depth=0.008)
INK_DARK = (0.012, 0.012, 0.014)
INK_WHITE = (0.85, 0.85, 0.84)
TEAL = srgb("1fe0cf")
EMBER = srgb("ff6b1a")


def lamp_level():
    return LAMP_DETAIL[LEVEL]


def badge_level():
    return BADGE_DETAIL[LEVEL]


def band_normal(y, f, side):
    """Outward normal of the upper side at station y, row f, on one side."""
    e = 1e-3
    dy = body_point(y + e, "upper", f, side) - body_point(y - e, "upper", f, side)
    df = body_point(y, "upper", min(1.0, f + e), side) - body_point(y, "upper", max(0.0, f - e), side)
    n = dy.cross(df)
    if n.length < 1e-9:
        return Vector((0.0, -1.0 if y < 0 else 1.0, 0.0))
    n.normalize()
    p = body_point(y, "upper", f, side)
    if n.dot(Vector((p.x, p.y, p.z - 0.45))) < 0:
        n = -n
    return n


def band_weight(n, where):
    """How far a lamp channel is sunk at a point (1 where it faces fully forward or back)."""
    if where == "nose":
        return min(1.0, max(0.0, (-n.y - 0.2) / 0.4))
    return min(1.0, max(0.0, (n.y - 0.35) / 0.35))


def band_stations(where, count, f=None):
    """(y, side) across the full width of the nose blade or the tail slit, even in arc length,
    from the car's right end (u = -1) through the tip to its left end (u = +1)."""
    if where == "nose":
        f = f if f is not None else 0.5 * sum(BLADE_ROWS)
        y0, sgn, lim = Y_NOSE + 2e-4, 1.0, -0.30
    else:
        f = f if f is not None else 0.5 * sum(SLIT_ROWS)
        y0, sgn, lim = Y_TAIL - 2e-4, -1.0, 0.45
    ys = []
    y = y0
    while abs(y - y0) < 0.9:
        n = band_normal(y, f, 1.0)
        if (where == "nose" and n.y > lim) or (where == "tail" and n.y < lim):
            break
        ys.append(y)
        y += sgn * 0.0015
    pts = [body_point(yy, "upper", f, 1.0) for yy in ys]
    acc = [0.0]
    for i in range(1, len(pts)):
        acc.append(acc[-1] + (pts[i] - pts[i - 1]).length)
    half = max(3, count // 2)
    out = []
    for k in range(half + 1):
        s = acc[-1] * k / half
        i = 0
        while i < len(acc) - 2 and acc[i + 1] < s:
            i += 1
        t = (s - acc[i]) / max(1e-9, acc[i + 1] - acc[i])
        out.append(ys[i] + (ys[i + 1] - ys[i]) * t)
    st = [(yy, -1.0) for yy in reversed(out[1:])] + [(yy, 1.0) for yy in out]
    return st, acc[-1]


def band_point(where, y, side, f, inset):
    """A point inside the lamp channel: on the body at row f, moved in by inset (scaled by the sink weight)."""
    p = body_point(y, "upper", f, side)
    n = band_normal(y, f, side)
    w = band_weight(n, where)
    return p - n * inset * w, n, w


def u_of(i, count):
    return -1.0 + 2.0 * i / (count - 1)


def frame_at(where, y, side, f):
    """Local frame of the channel: (outward normal, along the band towards +u, up the band)."""
    n = band_normal(y, f, side)
    up = body_point(y, "upper", min(1.0, f + 0.01), side) - body_point(y, "upper", max(0.0, f - 0.01), side)
    up = (up - n * up.dot(n)).normalized()
    along = up.cross(n).normalized()
    # along points to +x on the nose (u grows to the car's left) and to -x on the tail (seen from behind)
    return n, along, up


def ring_disc(bm, uvl, c, n, a, b, r0, r1, sides, mat, z0=0.0, z1=0.0):
    """A flat (or coned) ring round centre c in the plane (a, b), from radius r0 at height z0 to r1 at z1 along n."""
    inner, outer = [], []
    for k in range(sides):
        t = 2 * math.pi * k / sides
        d = a * math.cos(t) + b * math.sin(t)
        inner.append(bm.verts.new(c + d * r0 + n * z0))
        outer.append(bm.verts.new(c + d * r1 + n * z1))
    for k in range(sides):
        k2 = (k + 1) % sides
        f = face(bm, (inner[k], outer[k], outer[k2], inner[k2]), mat, uvl)
        if f is not None:
            f.normal_update()
            if f.normal.dot(n) < 0:
                f.normal_flip()


def dome(bm, uvl, c, n, a, b, r, h, sides, rings, mat):
    """A shallow lens dome on centre c facing n."""
    prev = None
    for j in range(rings + 1):
        t = j / rings
        rr = r * math.cos(t * math.pi / 2)
        zz = h * math.sin(t * math.pi / 2)
        if j == rings:
            tip = bm.verts.new(c + n * h)
            for k in range(sides):
                f = face(bm, (prev[k], prev[(k + 1) % sides], tip), mat, uvl)
                if f is not None:
                    f.normal_update()
                    if f.normal.dot(n) < 0:
                        f.normal_flip()
            break
        ring = [bm.verts.new(c + (a * math.cos(2 * math.pi * k / sides) + b * math.sin(2 * math.pi * k / sides)) * rr + n * zz)
                for k in range(sides)]
        if prev is not None:
            for k in range(sides):
                k2 = (k + 1) % sides
                f = face(bm, (prev[k], prev[k2], ring[k2], ring[k]), mat, uvl)
                if f is not None:
                    f.normal_update()
                    if f.normal.dot(n) < 0:
                        f.normal_flip()
        prev = ring


def band_strip(bm, uvl, where, st, f0, f1, inset, mat, i0=0, i1=None, nf=2):
    """A surface across rows f0..f1 at an inset, over stations i0..i1 (a lens, a carrier, a floor)."""
    i1 = len(st) - 1 if i1 is None else i1
    loops = []
    for i in range(i0, i1 + 1):
        y, side = st[i]
        loops.append([tuple(band_point(where, y, side, f0 + (f1 - f0) * k / nf, inset)[0]) for k in range(nf + 1)])
    vs, faces = loft(bm, loops, mat, uvl, closed=False)
    return faces


def band_tube(bm, uvl, where, st, f, inset, radius, sides, mat, i0=0, i1=None):
    i1 = len(st) - 1 if i1 is None else i1
    path = [band_point(where, st[i][0], st[i][1], f, inset)[0] for i in range(i0, i1 + 1)]
    return tube(bm, path, radius, sides, mat, uvl)


def build_lamps():
    """The nose and tail lamp units, the third stop light and the side markers (node "lamps")."""
    lv = lamp_level()
    out = bmesh.new()
    bm = bmesh.new()
    uvl = uv_layer(bm)
    nn = {1: 40, 2: 90, 3: 150}[lv]
    sides = {1: 4, 2: 6, 3: 10}[lv]
    # --- nose
    st, _ = band_stations("nose", nn)
    n_st = len(st)
    f_lo, f_hi = BLADE_WALLS[0][0], BLADE_WALLS[1][1]
    f_guide, f_proj = BLADE_ROWS[1] - 0.065, BLADE_ROWS[0] + 0.125
    # outer lens on the original surface, 0.8 mm proud, and its seal
    band_strip(bm, uvl, "nose", st, f_lo, f_hi, -0.0008, "lamp_lens", nf=3 if lv >= 2 else 2)
    if lv >= 2:
        for f in (f_lo, f_hi):
            band_tube(bm, uvl, "nose", st, f, -0.0004, 0.0016, 4, "trim")
    # light guide along the top of the channel, a chrome channel behind it
    band_tube(bm, uvl, "nose", st, f_guide, 0.014, 0.0052, sides, "blade_light", 1, n_st - 2)
    band_strip(bm, uvl, "nose", st, f_guide - 0.05, f_guide + 0.05, 0.022, "lamp_bowl", 1, n_st - 2, nf=2)
    # projectors: three at each corner, in the lower part of the channel
    proj_u = [0.47, 0.585, 0.70]
    for side_u in (-1.0, 1.0):
        for pu in proj_u:
            i = int(round((side_u * pu + 1.0) / 2.0 * (n_st - 1)))
            y, side = st[i]
            c, n, w = band_point("nose", y, side, f_proj, 0.0)
            if w < 0.75:
                continue
            nrm, along, up = frame_at("nose", y, side, f_proj)
            ps = {1: 8, 2: 12, 3: 18}[lv]
            r = 0.0145
            c_face = c - nrm * 0.014
            # faceted chrome bowl from the bezel back into the channel
            ring_disc(bm, uvl, c_face - nrm * 0.0005, nrm, along, up, 0.0195, 0.0290, 8 if lv < 3 else 10, "lamp_bowl",
                      z0=0.0, z1=-0.018)
            ring_disc(bm, uvl, c_face, nrm, along, up, r, 0.0195, ps, "lamp_bowl")              # bezel
            ring_disc(bm, uvl, c_face - nrm * 0.0045, nrm, along, up, 0.0, r, ps, "gloss_black")      # dark throat behind the element
            dome(bm, uvl, c_face - nrm * 0.0035, nrm, along, up, r * 0.86, 0.0045, ps, 2 if lv < 3 else 3, "headlamp")
            if lv >= 2:
                for k in range(3):   # heat sink fins behind
                    off = (k - 1) * 0.006
                    q = c_face - nrm * 0.024 + along * off
                    vs = [bm.verts.new(q + up * 0.011 + nrm * 0.006), bm.verts.new(q + up * 0.011 - nrm * 0.006),
                          bm.verts.new(q - up * 0.011 - nrm * 0.006), bm.verts.new(q - up * 0.011 + nrm * 0.006)]
                    face(bm, vs, "satin", uvl)
                    face(bm, list(reversed(vs)), "satin", uvl)
    # LED emitter row on a carrier, across the middle
    i_a = int(round((1.0 - 0.36) / 2.0 * (n_st - 1)))
    i_b = n_st - 1 - i_a
    band_strip(bm, uvl, "nose", st, f_proj - 0.06, f_proj + 0.06, 0.024, "satin", i_a, i_b, nf=1)
    step = {1: 3, 2: 2, 3: 1}[lv]
    for i in range(i_a + 1, i_b, step):
        y, side = st[i]
        c, n, w = band_point("nose", y, side, f_proj, 0.0225)
        nrm, along, up = frame_at("nose", y, side, f_proj)
        q = c + nrm * 0.0015
        vs = [bm.verts.new(q + along * 0.0032 + up * 0.0045), bm.verts.new(q - along * 0.0032 + up * 0.0045),
              bm.verts.new(q - along * 0.0032 - up * 0.0045), bm.verts.new(q + along * 0.0032 - up * 0.0045)]
        f_ = face(bm, vs, "blade_light", uvl)
        if f_ is not None:
            f_.normal_update()
            if f_.normal.dot(nrm) < 0:
                f_.normal_flip()
    # indicator elements at the outer ends (u > 0 is the car's left, +X)
    k_end = max(2, int(0.09 * n_st))
    for side_u, mat in ((1.0, "indicator_left"), (-1.0, "indicator_right")):
        if side_u > 0:
            i0, i1 = n_st - 1 - k_end, n_st - 2
        else:
            i0, i1 = 1, k_end
        band_strip(bm, uvl, "nose", st, BLADE_ROWS[0] + 0.03, BLADE_ROWS[0] + 0.20, 0.012, mat, i0, i1, nf=1)
    orient_open(bm, Vector((0.0, Y_NOSE + 1.0, 0.0)))
    _merge_bm(out, bm)
    bm = bmesh.new()
    uvl = uv_layer(bm)
    # --- tail
    st, _ = band_stations("tail", nn)
    n_st = len(st)
    f_lo, f_hi = SLIT_WALLS[0][0], SLIT_WALLS[1][1]
    band_strip(bm, uvl, "tail", st, f_lo, f_hi, -0.0008, "tail_lens", nf=2)
    if lv >= 2:
        for f in (f_lo, f_hi):
            band_tube(bm, uvl, "tail", st, f, -0.0004, 0.0014, 4, "trim")
    # two layered guides at two depths, brake strip behind, a chrome back
    band_tube(bm, uvl, "tail", st, SLIT_ROWS[1] - 0.022, 0.008, 0.0034, sides, "tail_light", 1, n_st - 2)
    band_tube(bm, uvl, "tail", st, SLIT_ROWS[1] - 0.065, 0.015, 0.0030, sides, "tail_light", 1, n_st - 2)
    i_a = int(round(0.12 * (n_st - 1)))
    i_b = n_st - 1 - i_a
    i_c0 = int(round((1.0 - 0.10) / 2.0 * (n_st - 1)))
    i_c1 = n_st - 1 - i_c0
    band_strip(bm, uvl, "tail", st, SLIT_ROWS[0] + 0.012, SLIT_ROWS[0] + 0.115, 0.016, "brake_light", i_a, i_c0, nf=1)
    band_strip(bm, uvl, "tail", st, SLIT_ROWS[0] + 0.012, SLIT_ROWS[0] + 0.115, 0.016, "brake_light", i_c1, i_b, nf=1)
    band_strip(bm, uvl, "tail", st, SLIT_ROWS[0] + 0.012, SLIT_ROWS[0] + 0.115, 0.014, "reverse_light", i_c0, i_c1, nf=1)
    band_strip(bm, uvl, "tail", st, SLIT_ROWS[0] - 0.012, SLIT_ROWS[1] + 0.012, 0.027, "lamp_bowl", 1, n_st - 2, nf=1)
    # tail stations run from u = -1 (side -1, car's right) to +1 (car's left)
    band_strip(bm, uvl, "tail", st, SLIT_ROWS[0] + 0.012, SLIT_ROWS[0] + 0.115, 0.012, "indicator_left", i_b, n_st - 2, nf=1)
    band_strip(bm, uvl, "tail", st, SLIT_ROWS[0] + 0.012, SLIT_ROWS[0] + 0.115, 0.012, "indicator_right", 1, i_a, nf=1)
    orient_open(bm, Vector((0.0, Y_TAIL - 1.0, 0.0)))
    _merge_bm(out, bm)
    bm = out
    uvl = uv_layer(bm)
    # --- third stop light on the rear deck: a slim gloss housing, an LED strip, a clear lens
    bvh_body = _BODY_BVH[0]
    third = project_patch(bvh_body, (0.0, 1.885, 1.5), (0, 0, -1), (1, 0, 0), rounded_rect(0.17, 0.010, 0.009, 3 if lv < 3 else 5),
                          0.0016, rings_in=[(0.92, "gloss_black"), (0.85, "brake_light")], mats=("gloss_black", "brake_light"),
                          fan_mat="brake_light")
    if third is not None:
        _merge_bm(bm, third)
    lens3 = project_patch(bvh_body, (0.0, 1.885, 1.5), (0, 0, -1), (1, 0, 0), rounded_rect(0.172, 0.011, 0.010, 3 if lv < 3 else 5),
                          0.0042, rings_in=[], mats=("lamp_lens",), fan_mat="lamp_lens")
    if lens3 is not None:
        _merge_bm(bm, lens3)
    # --- side markers: repeaters behind the front arches (indicators), ember markers ahead of the rear arches
    for sx, ind in ((1.0, "indicator_left"), (-1.0, "indicator_right")):
        for yy, mat, hu in ((-0.93, ind, 0.028), (1.84, "tail_light", 0.022)):
            p = body_point(yy, "upper", 0.30, sx)
            pm = project_patch(bvh_body, (p.x + sx * 0.3, p.y, p.z), (-sx, 0, 0), (0, sx, 0), rounded_rect(hu, 0.0055, 0.005, 3),
                               0.0012, rings_in=[(0.8, mat)], mats=("gloss_black",), fan_mat=mat)
            if pm is not None:
                _merge_bm(bm, pm)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-7)
    o = new_object("lamps", bm)
    set_glow(o, 1.0)
    return o


_BODY_BVH = [None]


def orient_open(bm, behind):
    """Closed parts (tubes) get outward normals; open parts (lens, strips, rings, bowls) face away
    from a point behind the lamp, towards the viewer."""
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.faces.index_update()
    seen = set()
    for f0 in bm.faces:
        if f0.index in seen:
            continue
        comp, stack, open_ = [], [f0], False
        seen.add(f0.index)
        while stack:
            f = stack.pop()
            comp.append(f)
            for e in f.edges:
                if len(e.link_faces) < 2:
                    open_ = True
                for g in e.link_faces:
                    if g.index not in seen:
                        seen.add(g.index)
                        stack.append(g)
        if open_:
            for f in comp:
                c = f.calc_center_median()
                out = c - Vector((behind.x, behind.y, c.z))
                f.normal_update()
                if f.normal.dot(out) < 0:
                    f.normal_flip()


def _merge_bm(dst, src):
    """Appends a bmesh (with its UVs and materials) to another."""
    suv = src.loops.layers.uv.get("UVMap")
    duv = uv_layer(dst)
    m = {}
    for v in src.verts:
        m[v] = dst.verts.new(v.co)
    for f in src.faces:
        uvs = [l[suv].uv.copy() for l in f.loops] if suv is not None else None
        face(dst, [m[v] for v in f.verts], SLOT_ORDER[f.material_index], duv, uvs)
    src.free()


def set_glow(obj, value, mats=EMITTERS):
    """Vertex colour B (via the "glow" attribute): value on the vertices of emitter faces, 0 elsewhere."""
    me = obj.data
    g = [0.0] * len(me.vertices)
    for p in me.polygons:
        if SLOT_ORDER[p.material_index] in mats if p.material_index < len(SLOT_ORDER) else False:
            for vi in p.vertices:
                g[vi] = max(g[vi], value)
    if "glow" in me.attributes:
        me.attributes.remove(me.attributes["glow"])
    a = me.attributes.new("glow", "FLOAT", "POINT")
    for i, v in enumerate(g):
        a.data[i].value = v
    write_colours(obj)


def write_colours(obj, ink=None):
    """The vertex colour the shaders read before any bake: R occlusion 1, G clean, B glow, A 1
    (or the ink colour of printed marks)."""
    me = obj.data
    if "Col" in me.color_attributes:
        me.color_attributes.remove(me.color_attributes["Col"])
    ca = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    glow = me.attributes["glow"].data if "glow" in me.attributes else None
    for i in range(len(me.vertices)):
        ca.data[i].color = (1.0, 1.0, glow[i].value if glow else 0.0, 1.0)
    me.color_attributes.active_color = ca
    try:
        me.color_attributes.render_color_index = me.color_attributes.active_color_index
    except Exception:
        pass


# --- marks: raised emblems and letters, printed quads ----------------------

class Marks:
    """Collects marks into one bmesh with a per vertex ink colour (Col) and atlas UVs."""

    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()
        self.uvl = uv_layer(self.bm)
        self.col = self.bm.verts.layers.float_color.new("Col")

    def _v(self, co, ink=(1.0, 1.0, 1.0), panel=0.0):
        v = self.bm.verts.new(co)
        v[self.col] = (ink[0], ink[1], ink[2], panel)
        return v

    def quad_on(self, bvh, centre, axis, xdir, w, h, cell, ink, panel, mat="badge", offset=0.0012, nu=1, nv=1, flat=False):
        """A printed mark: a (nu x nv) grid laid on the surface hit along axis (or flat, at centre)."""
        axis = Vector(axis).normalized()
        xdir = Vector(xdir)
        xdir = (xdir - axis * xdir.dot(axis)).normalized()
        ydir = (-axis).cross(xdir).normalized()
        u0, v0, u1, v1 = MK.uv_rect_blender(cell, inset=2.0)
        grid = []
        for j in range(nv + 1):
            row = []
            for i in range(nu + 1):
                a = -w / 2 + w * i / nu
                b = -h / 2 + h * j / nv
                p = Vector(centre) + xdir * a + ydir * b
                if not flat:
                    hit = bvh.ray_cast(p - axis * 0.25, axis)
                    if hit[0] is None:
                        return False
                    nrm = hit[1] if hit[1].dot(axis) < 0 else -hit[1]
                    p = hit[0] + nrm * offset
                row.append((self._v(p, ink, panel), (u0 + (u1 - u0) * i / nu, v0 + (v1 - v0) * j / nv)))
            grid.append(row)
        for j in range(nv):
            for i in range(nu):
                q = [grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i]]
                face(self.bm, [x[0] for x in q], mat, self.uvl, [x[1] for x in q])
        return True

    def emblem(self, bvh, centre, axis, xdir, width, depth, maker_id, flat=False, inlay_depth=None):
        """The maker's emblem as raised metal with its inlay sunk a little into it."""
        axis = Vector(axis).normalized()
        xdir = Vector(xdir)
        xdir = (xdir - axis * xdir.dot(axis)).normalized()
        ydir = (-axis).cross(xdir).normalized()
        k = width / 2.0
        # the enamel sits just proud of the metal top, inside a bright rim
        inlay_depth = depth + 0.0002 if inlay_depth is None else inlay_depth

        def place(x, y, z):
            p = Vector(centre) + xdir * (x * k) + ydir * (y * k)
            if flat:
                return p - axis * z
            hit = bvh.ray_cast(p - axis * 0.25, axis)
            if hit[0] is None:
                return p - axis * z
            nrm = hit[1] if hit[1].dot(axis) < 0 else -hit[1]
            return hit[0] + nrm * z
        for role, poly in MK.emblem(maker_id):
            if role == "inlay":
                vs = [self._v(place(x, y, inlay_depth)) for x, y in poly]
                face(self.bm, vs, "badge_inlay", self.uvl, [(0.995, 0.995)] * len(vs))
                continue
            top = [self._v(place(x, y, depth)) for x, y in poly]
            bot = [self._v(place(x, y, 0.0)) for x, y in poly]
            face(self.bm, top, "badge_metal", self.uvl, [(0.995, 0.995)] * len(top))
            n = len(poly)
            for i in range(n):
                i2 = (i + 1) % n
                face(self.bm, (bot[i], bot[i2], top[i2], top[i]), "badge_metal", self.uvl, [(0.995, 0.995)] * 4)

    def letters(self, bvh, centre, axis, xdir, text, font_name, height, depth, spacing=1.0, resolution=3):
        """Separate raised letters laid on the surface (bright metal)."""
        import badgekit as BK
        axis = Vector(axis).normalized()
        xdir = Vector(xdir)
        xdir = (xdir - axis * xdir.dot(axis)).normalized()
        ydir = (-axis).cross(xdir).normalized()
        tb, width = BK.raised_text(text, font_name, height, depth, spacing=spacing, resolution=resolution)
        m = {}
        for v in tb.verts:
            p = Vector(centre) + xdir * v.co.x + ydir * v.co.y
            hit = bvh.ray_cast(p - axis * 0.25, axis)
            if hit[0] is not None:
                nrm = hit[1] if hit[1].dot(axis) < 0 else -hit[1]
                p = hit[0] + nrm * (v.co.z + 0.0003)
            else:
                p = p - axis * v.co.z
            m[v] = self._v(p)
        for f in tb.faces:
            face(self.bm, [m[v] for v in f.verts], "badge_metal", self.uvl, [(0.995, 0.995)] * len(f.verts))
        tb.free()
        return width

    def finish(self):
        if len(self.bm.faces) == 0:
            self.bm.free()
            return None
        o = new_object(self.name, self.bm)
        me = o.data
        ca = me.color_attributes.get("Col")
        if ca is not None:
            me.color_attributes.active_color = ca
            try:
                me.color_attributes.render_color_index = me.color_attributes.active_color_index
            except Exception:
                pass
        o["keep_col"] = True
        return o


def build_badges(body):
    """The car's marks fixed to the body (node "badges")."""
    lv = badge_level()
    if lv < 0:
        return None
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    mk = Marks("badges")
    mid = MAKER["id"]
    # nose emblem: on the nose tip above the blade, facing forward and a little up
    p = body_point(Y_NOSE + 0.0005, "upper", 0.66, 1.0)
    nrm = band_normal(Y_NOSE + 0.004, 0.66, 1.0)
    nrm = Vector((0.0, nrm.y, nrm.z)).normalized()
    if lv >= 1:
        mk.emblem(bvh, p, -nrm, (1, 0, 0), 0.105, 0.0028 if lv >= 2 else 0.0020, mid)
    else:
        mk.quad_on(bvh, p, -nrm, (1, 0, 0), 0.105, 0.105, "emblem_" + mid, INK_WHITE, 0.0)
    # tail: wordmark across the middle below the crease, model name on the right corner
    zc = Z_CREASE(Y_TAIL) - 0.030
    if lv >= 2:
        mk.letters(bvh, (0.0, 2.6, zc), (0, -1, 0), (-1, 0, 0), MAKER["name"], MK.FONT_BOLD, 0.024, 0.0022, spacing=1.35)
        mk.letters(bvh, (-0.60, 2.6, zc), (0, -1, 0), (-1, 0, 0), "BLADE", MK.FONT_SEMI, 0.020, 0.0018, spacing=1.12)
    elif lv == 1:
        mk.quad_on(bvh, (0.0, 2.6, zc), (0, -1, 0), (-1, 0, 0), 0.30, 0.15 * 0.5, "word_" + mid, INK_WHITE, 0.0, nu=4)
        mk.quad_on(bvh, (-0.56, 2.6, zc), (0, -1, 0), (-1, 0, 0), 0.18, 0.09 * 0.5, "model_blade", INK_WHITE, 0.0, nu=4)
    if lv >= 1 and D["extras"] >= 1:
        # licence plate on the floor of its recess (flat)
        c = Vector(PLATE["centre"])
        hit = bvh.ray_cast(c, Vector(PLATE["axis"]))
        if hit[0] is not None:
            mk.quad_on(bvh, (0.0, hit[0].y + 0.0015, c.z), (0, -1, 0), (-1, 0, 0), 0.34, 0.085, "plate", INK_DARK, 1.0, flat=True)
    if lv >= 1 and D["wheel"]["disc"]:
        # maker's mark printed on each caliper's outer face
        for sx in (1, -1):
            for cy in (-AXLE_Y, AXLE_Y):
                a = math.radians(40.0)
                c = Vector((sx * (TRACK_X + 0.1045), cy + 0.202 * math.cos(a), WHEEL_R + 0.202 * math.sin(a)))
                tang = Vector((0.0, -math.sin(a), math.cos(a)))
                xdir = -tang if sx > 0 else tang
                mk.quad_on(None, c, (-sx, 0, 0), xdir, 0.060, 0.030, "word_" + mid, INK_WHITE, 0.0, flat=True)
    if lv >= 1:
        # etched in the lower left corner of the windscreen and on the left headlamp lens
        yv = -0.86
        wv = canopy_w(yv)
        xv = wv - FRIT_W - 0.07
        zv = canopy_z(xv, yv)
        if zv is not None:
            n = canopy_normal(xv, yv)
            c = Vector((xv, yv, zv)) - n * 0.0026
            mk.quad_on(None, c, -n, (1, 0, 0), 0.060, 0.030, "etch_" + mid, (1, 1, 1), 0.0, mat="etch", flat=True)
        st, _ = band_stations("nose", 60)
        i = int(0.86 * (len(st) - 1))
        y, side = st[i]
        c, n, w = band_point("nose", y, side, BLADE_WALLS[1][1] - 0.035, -0.0014)
        nrm, along, up = frame_at("nose", y, side, BLADE_ROWS[1])
        mk.quad_on(None, c, -nrm, along, 0.016, 0.016, "emblem_" + mid, (1, 1, 1), 0.0, mat="etch", flat=True)
    return mk.finish()


def build_decals(body):
    """Race trim (node "decals"): the race number on both doors, three sponsor plates."""
    if badge_level() < 1:
        return None
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    mk = Marks("decals")
    nu = 6 if badge_level() >= 2 else 3
    for sx in (1, -1):
        xdir = (0, sx, 0)
        p = body_point(-0.06, "lower", 0.26, sx)
        mk.quad_on(bvh, (p.x + sx * 0.3, p.y, p.z), (-sx, 0, 0), xdir, 0.24, 0.24, "number", INK_DARK, 1.0, offset=0.0010, nu=nu, nv=nu)
        p = body_point(1.22, "lower", 0.20, sx)
        mk.quad_on(bvh, (p.x + sx * 0.3, p.y, p.z), (-sx, 0, 0), xdir, 0.22, 0.11, "sponsor_pellum", EMBER, 1.0, offset=0.0010, nu=nu, nv=2)
        p = body_point(1.22, "lower", 0.48, sx)
        mk.quad_on(bvh, (p.x + sx * 0.3, p.y, p.z), (-sx, 0, 0), xdir, 0.17, 0.085, "sponsor_quillon", INK_DARK, 1.0, offset=0.0010, nu=nu, nv=2)
    mk.quad_on(bvh, (0.0, -1.55, 1.5), (0, 0, -1), (1, 0, 0), 0.32, 0.16, "sponsor_tidecrest", TEAL, 1.0, offset=0.0010, nu=nu, nv=3)
    return mk.finish()


def build_cabin_marks():
    """Marks inside the cabin (node "cabin_marks", a child of the cabin): the model name on the floor mats
    and the emblem on the steering yoke's hub."""
    if D["cabin"] is None or D["cabin"] < 2:
        return None
    mk = Marks("cabin_marks")
    for sx in (SEAT_X, -SEAT_X):
        mk.quad_on(None, (sx, -0.52, FLOOR_Z + 0.0115), (0, 0, -1), (-1, 0, 0), 0.20, 0.10, "model_blade", (0.20, 0.20, 0.21), 0.0, flat=True)
    R = rot_x(math.radians(24))
    yc = Vector((-SEAT_X, -0.40, 0.69))
    c = yc + R @ Vector((0, 0.0125, -0.012))
    face_n = R @ Vector((0, 1, 0))
    mk.emblem(None, c, -face_n, (-1, 0, 0), 0.040, 0.0012, MAKER["id"], flat=True)
    return mk.finish()


def grille_in(bm, uvl, centre, axis, udir, hu, hv, inset, pitch, bar, depth, bvh, mat="grille"):
    """A diamond mesh grille across a pocket opening (two families of bars at 45 degrees)."""
    axis = Vector(axis).normalized()
    udir = Vector(udir).normalized()
    vdir = axis.cross(udir).normalized()
    # the opening's plane: where the skin is just outside the pocket's rim
    o = Vector(centre) + udir * (hu + 0.03)
    hit = bvh.ray_cast(o, axis)
    if hit[0] is None:
        return
    base = Vector(centre) + axis * ((hit[0] - o).dot(axis) + inset)
    span = hu + hv
    k = -span
    while k <= span:
        for sgn in (1, -1):
            # bar along (1, sgn) through (k, 0) in (u, v), clipped to the opening
            ts = []
            d = Vector((1.0, sgn, 0.0)).normalized()
            for t in (-3.0, 3.0):
                pass
            t0, t1 = -10.0, 10.0
            ox, oy = k, 0.0
            for o, dd, lim in ((ox, d.x, hu - 0.003), (oy, d.y, hv - 0.003)):
                if abs(dd) < 1e-9:
                    continue
                a = (-lim - o) / dd
                b = (lim - o) / dd
                t0 = max(t0, min(a, b))
                t1 = min(t1, max(a, b))
            if t1 - t0 < 0.004:
                continue
            p0 = base + udir * (ox + d.x * t0) + vdir * (oy + d.y * t0)
            p1 = base + udir * (ox + d.x * t1) + vdir * (oy + d.y * t1)
            along = (p1 - p0).normalized()
            side = along.cross(axis).normalized()
            ring = [side * bar / 2, -side * bar / 2, -side * bar / 2 + axis * depth, side * bar / 2 + axis * depth]
            loft(bm, [[tuple(p0 + r) for r in ring], [tuple(p1 + r) for r in ring]], mat, uvl, closed=True)
        k += pitch


def build_exit_grilles(body):
    """Mesh grilles in the hood exit and the two tail exits, with depth behind them."""
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    bm = bmesh.new()
    uvl = uv_layer(bm)
    pitch = {1: 0.022, 2: 0.014, 3: 0.011}[max(1, lamp_level())]
    e = HOOD_EXIT
    grille_in(bm, uvl, e["centre"], e["axis"], e["udir"], e["hu"], e["hv"], 0.008, pitch, 0.0022, 0.005, bvh)
    for e in TAIL_EXITS:
        grille_in(bm, uvl, e["centre"], e["axis"], e["udir"], e["hu"], e["hv"], 0.008, pitch * 0.8, 0.0018, 0.004, bvh)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return new_object("grilles", bm)


def build_small_parts(body):
    """Door touch pads, washer nozzles, the parked wiper, splitter end plates, stays and
    fasteners, the charge flap's release notch."""
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    bm = bmesh.new()
    uvl = uv_layer(bm)
    lv = max(1, lamp_level())
    for sx in (1, -1):
        # flush touch pad near the rear edge of each door, just under the shoulder
        p = body_point(0.62, "upper", 0.62, sx)
        pad = project_patch(bvh, (p.x + sx * 0.3, p.y, p.z), (-sx, 0, 0), (0, sx, 0), rounded_rect(0.032, 0.0085, 0.008, 4),
                            0.0009, rings_in=[(0.82, "satin")], mats=("gloss_black",), fan_mat="satin")
        if pad is not None:
            _merge_bm(bm, pad)
        # charge flap release notch at its front edge
        p = body_point(0.875, "upper", 0.66, sx)
        notch = project_patch(bvh, (p.x + sx * 0.3, p.y, p.z), (-sx, 0, 0), (0, sx, 0), rounded_rect(0.006, 0.012, 0.005, 3),
                              0.0006, rings_in=[], mats=("gloss_black",), fan_mat="gloss_black")
        if notch is not None:
            _merge_bm(bm, notch)
        # washer nozzles at the base of the windscreen
        hit = bvh.ray_cast(Vector((sx * 0.22, -1.10, 1.5)), Vector((0, 0, -1)))
        if hit[0] is not None:
            box(bm, hit[0] + Vector((0, 0, 0.003)), (0.012, 0.018, 0.006), "gloss_black", uvl, bevel=0.002, segs=1)
            tube(bm, [hit[0] + Vector((0, -0.006, 0.004)), hit[0] + Vector((0, -0.008, 0.0065))], 0.0012, 6, "metal", uvl)
    # one wiper parked along the base of the windscreen: arm, blade, pivot cap
    ywb = -0.93
    pts = []
    for i in range(9):
        x = 0.36 - 0.66 * i / 8
        cz = canopy_z(x, ywb)
        if cz is None:
            continue
        n = canopy_normal(x, ywb)
        pts.append((Vector((x, ywb, cz)), n))
    if len(pts) >= 3:
        blade = [p + n * 0.006 for p, n in pts]
        arm = [p + n * 0.013 for p, n in pts[:7]]
        tube(bm, blade, 0.0035, 4 if lv < 3 else 6, "trim", uvl)
        tube(bm, arm, 0.0040, 4 if lv < 3 else 6, "gloss_black", uvl)
        piv = pts[0][0] + pts[0][1] * 0.010 + Vector((0.03, -0.03, -0.004))
        tube(bm, [piv - Vector((0, 0, 0.006)), piv + Vector((0, 0, 0.006))], 0.010, 8, "gloss_black", uvl)
    # the plate's two screws
    hit = bvh.ray_cast(Vector(PLATE["centre"]), Vector(PLATE["axis"]))
    if hit[0] is not None:
        for x in (-0.150, 0.150):
            c = Vector((x, hit[0].y + 0.0015, PLATE["centre"][2] + 0.026))
            tube(bm, [c, c + Vector((0, 0.0022, 0))], 0.0042, 8, "metal", uvl)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return new_object("small_parts", bm)


# --- Finishing ----------------------------------------------------------------

def smooth(obj, angle_deg=30.0):
    me = obj.data
    me.shade_smooth()
    me.set_sharp_from_angle(angle=math.radians(angle_deg))
    if "groove" in me.attributes and "sharp_edge" in me.attributes:
        g = me.attributes["groove"].data
        sh = me.attributes["sharp_edge"].data
        for e in me.edges:
            a, b = e.vertices
            if g[a].value > 0.01 and g[b].value > 0.01:
                sh[e.index].value = False


def tri_count(objs):
    n = 0
    for o in objs:
        n += sum(len(p.vertices) - 2 for p in o.data.polygons)
    return n


def cycles_setup(samples):
    scene.render.engine = "CYCLES"
    scene.cycles.samples = samples
    try:
        prefs = bpy.context.preferences.addons["cycles"].preferences
        prefs.compute_device_type = "METAL"
        prefs.get_devices()
        for d in prefs.devices:
            d.use = True
        scene.cycles.device = "GPU"
    except Exception as e:  # CPU is fine, only slower
        print("bake on CPU:", e)
    scene.world = scene.world or bpy.data.worlds.new("w")
    scene.world.light_settings.distance = 0.6


def bake_vertex_ao(parts):
    """R: ambient occlusion per vertex (every part occludes every other), G: one minus dust,
    B: the lamp glow attribute (0 where there is none). Printed marks keep their ink colour
    (objects tagged keep_col are left out)."""
    parts = [o for o in parts if not o.get("keep_col")]
    cycles_setup(48)
    scene.render.bake.target = "VERTEX_COLORS"
    for o in parts:
        me = o.data
        if "Col" in me.color_attributes:
            me.color_attributes.remove(me.color_attributes["Col"])
        ca = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
        me.color_attributes.active_color = ca
    bpy.ops.object.select_all(action="DESELECT")
    for o in parts:
        o.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    try:
        bpy.ops.object.bake(type="AO", use_clear=True)
    except Exception as e:
        print("vertex AO bake failed:", e)
    for o in parts:
        o.select_set(False)
        me = o.data
        ca = me.color_attributes["Col"]
        mw = o.matrix_world
        is_wheel = o.name.startswith("wheel_")
        is_cabin = o.name == "cabin"
        for i, v in enumerate(me.vertices):
            ao = ca.data[i].color[0]
            p = mw @ v.co
            dust = smoothstep(0.42, 0.10, p.z) * 0.85
            if is_cabin or (o.name == "body" and TUB_Y0 - 0.02 < p.y < TUB_Y1 + 0.02 and abs(p.x) < canopy_w(p.y) + 0.01 and p.z > 0.2):
                dust = 0.0     # the cabin and its tub stay clean
            elif is_wheel:
                r = (v.co.y ** 2 + v.co.z ** 2) ** 0.5
                dust = 0.35 + 0.5 * smoothstep(0.20, 0.34, r)
            glow = me.attributes["glow"].data[i].value if "glow" in me.attributes else 0.0
            ca.data[i].color = (ao, 1.0 - dust, glow, 1.0)
    scene.render.bake.target = "IMAGE_TEXTURES"


def bake_body_ao(body, occluders, size, path):
    cycles_setup(64)
    img = bpy.data.images.new("blade_ao_%d" % size, size, size, alpha=False, float_buffer=True)
    img.colorspace_settings.name = "Non-Color"
    nodes_added = []
    for mat in body.data.materials:
        nt = mat.node_tree
        n = nt.nodes.new("ShaderNodeTexImage")
        n.image = img
        nt.nodes.active = n
        nodes_added.append((nt, n))
    bpy.ops.object.select_all(action="DESELECT")
    body.select_set(True)
    bpy.context.view_layer.objects.active = body
    hidden = []
    for o in scene.objects:
        if o not in occluders and o is not body:
            hidden.append((o, o.hide_render))
            o.hide_render = True
    body.data.uv_layers.active = body.data.uv_layers["UVMap"]
    bpy.ops.object.bake(type="AO", margin=12, use_clear=True)
    img.filepath_raw = path
    img.file_format = "OPEN_EXR"
    img.save()
    for nt, n in nodes_added:
        nt.nodes.remove(n)
    for o, h in hidden:
        o.hide_render = h
    bpy.data.images.remove(img)


def export_glb(objs, path):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_apply=True,
                              export_yup=True, export_materials="EXPORT", export_image_format="NONE",
                              export_texcoords=True, export_normals=True, export_tangents=False,
                              export_vertex_color="ACTIVE", export_all_vertex_colors=False,
                              export_extras=False, export_animations=False)


def clear_scene():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    for me in list(bpy.data.meshes):
        bpy.data.meshes.remove(me)


def build(level):
    """Builds every part at one level of detail; returns the node objects."""
    global D, LEVEL
    D = DETAIL[level]
    LEVEL = level
    clear_scene()
    body, rows = build_body()
    body_materials(body, rows)
    shape_body(body, rows)
    for a in ("row", "gy", "gs"):
        if a in body.data.attributes:
            body.data.attributes.remove(body.data.attributes[a])
    cut_body(body)
    extra = build_details(body)
    if D["cut"]:
        cut_cabin(body)
        extra.append(build_tub())
    extra.append(build_seal())
    extra.append(build_splitter())
    extra.append(build_diffuser())
    if D["extras"] >= 0:
        extra.append(build_underbody())
    _BODY_BVH[0] = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    lamps = build_lamps() if lamp_level() > 0 else None
    badges = build_badges(body)
    decals = build_decals(body)
    smooth(body, 45.0)
    for e in extra:
        if e is not None:
            smooth(e, 40.0)
            for luv in e.data.uv_layers[0].data:
                luv.uv = (0.995, 0.995)
    body = join([body] + extra, "body")
    for a in ("groove",):
        if a in body.data.attributes:
            body.data.attributes.remove(body.data.attributes[a])
    # the channel floors glow a little behind the lamp parts (all of the band glows where there are none)
    set_glow(body, GLOW_FLOOR if lamp_level() > 0 else 1.0, mats={"blade_light", "tail_light", "brake_light"})
    parts = [body, build_canopy()]
    cab = None
    if D["cabin"] is not None:
        cab = build_cabin()
        smooth(cab, 40.0)
        parts.append(cab)
    parts += [
        build_wheel("wheel_fl", TRACK_X, -AXLE_Y),
        build_wheel("wheel_fr", -TRACK_X, -AXLE_Y),
        build_wheel("wheel_rl", TRACK_X, AXLE_Y),
        build_wheel("wheel_rr", -TRACK_X, AXLE_Y),
    ]
    for o in parts[-4:]:
        smooth(o, 35.0)
    if lamps is not None:
        smooth(lamps, 40.0)
        parts.append(lamps)
    for o in (badges, decals):
        if o is not None:
            smooth(o, 30.0)
            parts.append(o)
    if cab is not None:
        cm = build_cabin_marks()
        if cm is not None:
            cm.parent = cab
            parts.append(cm)
    return parts


# --- Texture sets --------------------------------------------------------------

def body_maps(ao_exr):
    """Normal, rough_metal (R +roughness, G -metal, B dust) and occlusion maps at 4096, 2048 and 512."""
    import numpy as np
    N = 4096
    t = (np.arange(N) + 0.5) / N
    vpar = (t - 0.01) / 0.98                     # station parameter per row
    spar = (t - 0.01) / 0.98                     # canonical s per column
    yv = Y_NOSE + LENGTH * (0.55 * vpar + 0.45 * (0.5 - 0.5 * np.cos(np.pi * vpar)))
    dy_dv = LENGTH * (0.55 + 0.45 * 0.5 * np.pi * np.sin(np.pi * vpar)) / 0.98 / N   # m per texel along V
    du = S_TOTAL / 0.98 / N                      # m per texel along U
    H = np.zeros((N, N), np.float32)             # height (m), rows = V, cols = U
    G = np.zeros((N, N), np.float32)             # gap mask
    w = 0.0020
    for g in GAPS:
        if g["kind"] == "st":
            rows = np.where(np.abs(yv - g["y"]) < 4 * w)[0]
            for r in rows:
                sa, sb = resolve_at(g["a"], g["y"]), resolve_at(g["b"], g["y"])
                lo, hi = min(sa, sb), max(sa, sb)
                cols = np.where((spar >= lo) & (spar <= hi + 0.002))[0]
                prof = np.exp(-((yv[r] - g["y"]) / w) ** 2)
                H[r, cols] = np.minimum(H[r, cols], -0.0020 * prof)
                G[r, cols] = np.maximum(G[r, cols], prof)
        else:
            s0 = resolve_at(g["at"])
            cols = np.where(np.abs((spar - s0) * S_TOTAL) < 4 * w)[0]
            rows = np.where((yv >= g["y0"] - 0.002) & (yv <= g["y1"] + 0.002))[0]
            prof = np.exp(-(((spar[cols] - s0) * S_TOTAL) / w) ** 2)
            H[np.ix_(rows, cols)] = np.minimum(H[np.ix_(rows, cols)], -0.0020 * prof[None, :])
            G[np.ix_(rows, cols)] = np.maximum(G[np.ix_(rows, cols)], prof[None, :])
    # tow point covers (front and rear, both sides share the map): round shut lines
    for ty, ts_ in ((-2.10, canon_s("lower", 0.60)), (2.13, canon_s("lower", 0.58))):
        r_m = 0.022
        cy_ = np.argmin(np.abs(yv - ty))
        cs_ = int((0.01 + 0.98 * ts_) * N)
        for rr in range(max(0, cy_ - 60), min(N, cy_ + 60)):
            dyv = (yv[rr] - ty)
            cols = np.arange(max(0, cs_ - 120), min(N, cs_ + 120))
            dsv = (spar[cols] - ts_) * S_TOTAL
            d = np.sqrt(dyv ** 2 + dsv ** 2)
            prof = np.exp(-((d - r_m) / w) ** 2)
            H[rr, cols] = np.minimum(H[rr, cols], -0.0010 * prof)
            G[rr, cols] = np.maximum(G[rr, cols], prof)
    # normal from height (OpenGL convention: +Y along +V)
    gx = np.zeros_like(H)
    gy = np.zeros_like(H)
    gx[:, 1:-1] = (H[:, 2:] - H[:, :-2]) / (2 * du)
    gy[1:-1, :] = (H[2:, :] - H[:-2, :]) / (2 * dy_dv[1:-1, None])
    nx, ny = -gx, -gy
    nz = np.ones_like(H)
    ln = np.sqrt(nx * nx + ny * ny + nz * nz)
    nrm = np.stack([nx / ln, ny / ln, nz / ln], -1)
    # dust: by height of the surface, more behind the wheels and on the rocker
    zmap = np.zeros((N, N), np.float32)
    ss_dense = np.linspace(0, 1, 512)
    for r in range(0, N, 8):
        xs, zs, ssd = dense_half(float(yv[r]))
        zrow = np.interp(spar, np.array(ssd), np.array(zs))
        zmap[r:r + 8, :] = zrow[None, :]
    dust = np.clip((0.46 - zmap) / 0.30, 0, 1) ** 1.3 * 0.8
    for ay in (-AXLE_Y, AXLE_Y):
        behind = np.exp(-((yv - (ay + 0.55)) / 0.35) ** 2)[:, None] * np.clip((0.62 - zmap) / 0.4, 0, 1)
        dust = np.maximum(dust, behind * 0.75)
    rough = np.clip(G * 0.35 + dust * 0.0, 0, 1)
    metal = np.clip(G * 0.6, 0, 1)
    rm = np.stack([rough, metal, np.clip(dust, 0, 1)], -1)
    # occlusion from the bake, with the gaps darkened (they read on levels without real gaps)
    ao = None
    if ao_exr and os.path.exists(ao_exr):
        img = bpy.data.images.load(ao_exr)
        a = np.array(img.pixels[:], dtype=np.float32).reshape(img.size[1], img.size[0], 4)[:, :, 0]
        bpy.data.images.remove(img)
        if a.shape[0] != N:
            k = N // a.shape[0]
            a = np.kron(a, np.ones((k, k), np.float32)) if k > 1 else a
        ao = np.clip(a, 0, 1) * (1.0 - 0.7 * G)
    else:
        old = os.path.join(OUT_DIR, "blade_ao_4096.png")
        print("no fresh occlusion bake; keeping the occlusion maps on disk")
    for size, tag in ((4096, "4096"), (2048, "2048"), (512, "512")):
        k = N // size

        def down(arr):
            if k == 1:
                return arr
            sh = arr.shape
            return arr.reshape(size, k, size, k, *sh[2:]).mean(axis=(1, 3))
        n2 = down(nrm)
        n2 = n2 / np.linalg.norm(n2, axis=-1, keepdims=True)
        save_png(os.path.join(OUT_DIR, "blade_normal_%s.png" % tag), n2 * 0.5 + 0.5, "RGB")
        save_png(os.path.join(OUT_DIR, "blade_rough_metal_%s.png" % tag), down(rm), "RGB")
        if ao is not None:
            save_png(os.path.join(OUT_DIR, "blade_ao_%s.png" % tag), down(ao)[:, :, None].repeat(3, -1), "BW")


def save_png(path, arr, mode):
    """arr rows go bottom to top (Blender's pixel order), values 0..1."""
    import numpy as np
    h, w = arr.shape[:2]
    img = bpy.data.images.new("tmp_save", w, h, alpha=False, float_buffer=False)
    img.colorspace_settings.name = "Non-Color"
    px = np.ones((h, w, 4), np.float32)
    px[:, :, :3] = np.clip(arr[:, :, :3], 0, 1)
    img.pixels[:] = px.ravel()
    s = scene.render.image_settings
    s.file_format = "PNG"
    s.color_mode = mode
    s.color_depth = "8"
    s.compression = 100
    try:
        s.color_management = "OVERRIDE"
        s.view_settings.view_transform = "Standard"
        s.display_settings.display_device = "sRGB"
        s.linear_colorspace_settings.name = "Non-Color"
    except Exception:
        pass
    img.save_render(path, scene=scene)
    bpy.data.images.remove(img)
    print("WROTE", path, os.path.getsize(path))


def tyre_texture():
    """Shared tyre detail (materials/car/tyre_detail.png): RG normal, B gloss of the moulded marks.
    U round the tyre, V along the profile. Invented marks only: a blade emblem, a chevron row,
    a code of bars and dots, rings. No letters, no brands."""
    import numpy as np
    W, Hh = 4096, 256
    h = np.zeros((Hh, W), np.float32)
    gloss = np.zeros((Hh, W), np.float32)
    v0, v1 = SIDEWALL_BAND
    vv = (np.arange(Hh) + 0.5) / Hh
    uu = (np.arange(W) + 0.5) / W
    circ = 2 * math.pi * 0.31          # metres round the lettering band
    band = (vv >= min(v0, v1)) & (vv <= max(v0, v1))
    vmid = 0.5 * (v0 + v1)
    vh = abs(v1 - v0) * TYRE_V_TOTAL   # metres across the band
    mv = ((vv - vmid) * TYRE_V_TOTAL)[:, None]   # m from the band centre
    mu = (uu * circ)[None, :]
    raise_h = 0.0006

    def rect(u0, u1, a, b, val=1.0):
        m = (mu >= u0) & (mu <= u1) & (mv >= a) & (mv <= b)
        return m.astype(np.float32) * val
    shapes = np.zeros((Hh, W), np.float32)
    # the invented tyre maker's name and the tread line, moulded twice round the sidewall
    # (art_src/cars/badges: QUILLON is the game's own tyre brand on Saltline's boards)
    import badgekit as BK
    brand_t = BK.text_tris(MK.TYRE_BRAND[0], MK.FONT_BOLD, spacing=1.18)
    line_t = BK.text_tris(MK.TYRE_BRAND[1], MK.FONT_SEMI, spacing=1.10)
    ss = 3
    mask = np.zeros((Hh * ss, W * ss), bool)
    for rep in range(2):
        base = rep * circ / 2
        for tris, cu, hgt in ((brand_t, base + 0.20, vh * 0.62), (line_t, base + 0.52, vh * 0.34)):
            x0, y0, x1, y1 = BK.bounds(tris)
            k = hgt / max(1e-6, y1 - y0)
            cx_, cy_ = 0.5 * (x0 + x1), 0.5 * (y0 + y1)

            def xf(x, y, k=k, cx_=cx_, cy_=cy_, cu=cu):
                # letters stand with their tops to the tread, as moulded on a real tyre
                mu_ = cu - (x - cx_) * k
                mv_ = -(y - cy_) * k
                return (mu_ / circ * W * ss, ((vmid + mv_ / TYRE_V_TOTAL) * Hh) * ss)
            mask |= BK.rasterise(tris, W * ss, Hh * ss, xf)
        # a small maker's mark of the car (the blade emblem) between the words
        et = []
        for role, poly in MK.emblem(MAKER["id"]):
            if role == "metal":
                et += BK.poly_tris(poly)

        def exf(x, y, base=base):
            return ((base + 0.40 - x * 0.012) / circ * W * ss, ((vmid - y * 0.012 / TYRE_V_TOTAL) * Hh) * ss)
        mask |= BK.rasterise(et, W * ss, Hh * ss, exf)
    shapes = np.maximum(shapes, mask.reshape(Hh, ss, W, ss).mean(axis=(1, 3)).astype(np.float32))
    shapes *= band[:, None]
    # two thin rings bounding the band
    for off in (-vh * 0.5 + 0.002, vh * 0.5 - 0.002):
        ring = (np.abs(mv - off) <= 0.0006).astype(np.float32) * np.ones((1, W), np.float32)
        shapes = np.maximum(shapes, ring * band[:, None] * 0.6)
    # soften edges a little (box blur)
    k = np.ones(3, np.float32) / 3
    for _ in range(2):
        shapes = np.apply_along_axis(lambda r: np.convolve(r, k, mode="same"), 1, shapes)
        shapes = np.apply_along_axis(lambda c: np.convolve(c, k, mode="same"), 0, shapes)
    h = shapes * raise_h
    gloss = shapes
    du = circ / W
    dv = TYRE_V_TOTAL / Hh
    gx = np.zeros_like(h)
    gy = np.zeros_like(h)
    gx[:, 1:-1] = (h[:, 2:] - h[:, :-2]) / (2 * du)
    gy[1:-1, :] = (h[2:, :] - h[:-2, :]) / (2 * dv)
    nx, ny = -gx, -gy
    ln = np.sqrt(nx * nx + ny * ny + 1)
    out = np.stack([nx / ln * 0.5 + 0.5, ny / ln * 0.5 + 0.5, gloss], -1)
    save_png(os.path.join(MAT_DIR, "tyre_detail.png"), out, "RGB")


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    counts = {}
    ao_exr = os.path.join(HERE, "_ao_tmp.exr")
    order = [l for l in ["t400", "t250", "t150", 0, 1, 2, 3] if l in LEVELS]
    for level in order:
        parts = build(level)
        n = tri_count(parts)
        counts[level] = n
        log("LEVEL %s TRIS %d (target %d)" % (level, n, TARGETS[level]), {o.name: tri_count([o]) for o in parts})
        if BAKE:
            bake_vertex_ao(parts)
            log("vertex occlusion baked")
        if level == "t400" and BAKE and TEXTURES:
            body = next(o for o in parts if o.name == "body")
            # printed marks and trim lie a millimetre over the paint: they must not shade it
            bake_body_ao(body, [p for p in parts if not p.get("keep_col")], 4096, ao_exr)
            log("body occlusion baked")
        if level == 0:
            bpy.ops.wm.save_as_mainfile(filepath=SOURCE_BLEND)
        export_glb(parts, os.path.join(OUT_DIR, FILES[level]))
        log("exported", FILES[level], os.path.getsize(os.path.join(OUT_DIR, FILES[level])))
    if TEXTURES:
        body_maps(ao_exr if os.path.exists(ao_exr) else None)
        tyre_texture()
        if os.path.exists(ao_exr):
            os.remove(ao_exr)
    log("TRIS", counts)


if __name__ == "__main__":
    main()
