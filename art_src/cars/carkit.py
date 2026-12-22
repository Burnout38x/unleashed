"""carkit: the shared car generator of Unleashed (Blade's pipeline, made general).

Blade itself is still built by make_blade.py, which is left as it was; this
module is that script's code with every car specific number moved into
settings a car definition file gives. A car file looks like:

    import os, sys
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import carkit as K
    K.setup(ID="bruiser", LENGTH=4.5, Z_TOP=K.Curve([...]), ...)
    K.main()

Run: blender -b -P make_<id>.py -- [--no-bake] [--only 0,1,2,3] [--no-textures]

Writes (games/unleashed/models/<id>/)
    <id>_lod0.glb ... <id>_lod3.glb    about 80 k, 30 k, 15 k and 5 k triangles
    <id>_150k.glb                      only with --only t150 (optional top model)
    <id>_ao_<n>.png, <id>_normal_<n>.png, <id>_rough_metal_<n>.png   n = 4096, 2048, 512
    art_src/cars/<id>_source.blend     the LOD0 scene
The shared tyre_detail.png is never written here (Blade's script owns it).

Every rule of make_blade.py holds: one UV layout shared by every level, panel
gaps as geometry from LOD0 up, the border rows (crease, light bands, paint,
satin and trim lines) kept at every level. Axes: Blender +Z up, nose to -Y,
origin on the ground at the centre; Blender +X is the car's left.

A wheeled car has nodes body, canopy, cabin, wheel_fl, wheel_fr, wheel_rl,
wheel_rr. A hover car (HOVER=True) has body, canopy, cabin and pad_fl, pad_fr,
pad_rl, pad_rr, each pad's origin at the centre of its pad face.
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
MAT_DIR = os.path.join(U, "games", "unleashed", "materials", "car")
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
BAKE = "--no-bake" not in ARGS
TEXTURES = "--no-textures" not in ARGS
T0 = time.time()

ID = "car"
LEVELS = [0, 1, 2, 3]
if "--only" in ARGS:
    _only = ARGS[ARGS.index("--only") + 1].split(",")
    LEVELS = [int(v) if v.isdigit() else v for v in _only]
TARGETS = {0: 80000, 1: 30000, 2: 15000, 3: 5000, "t150": 150000, "t250": 250000, "t400": 400000}
OUT_DIR = ""
SOURCE_BLEND = ""
FILES = {}


def log(*a):
    print("[%s %5.1fs]" % (ID, time.time() - T0), *a, flush=True)


# --- Dimensions (metres) ----------------------------------------------------
LENGTH = 4.40
Y_NOSE = -LENGTH / 2.0
Y_TAIL = LENGTH / 2.0
AXLE_Y = 1.38            # front axle at -AXLE_Y, rear at +AXLE_Y
WHEEL_R = 0.36
WHEEL_W = 0.26
TRACK_X = 0.80           # wheel centre from the centre line
ARCH_R = 0.415
NOSE_ROUND = 0.36        # plan view rounding of the nose (m along Y)
TAIL_ROUND = 0.20
HOVER = False            # pads instead of wheels (no arches, no tyres, no drive shafts)
ARCHES = True            # round wheel arches cut in the body
ARCH_X = 1.09            # x of the arch cutter's centre
NOSE_SHEAR = (0.55, 0.16)   # (reach, lean) of the nose chevron in side view
TAIL_SHEAR = (0.45, 0.07)
SPLITTER = True
DIFFUSER = True
DIFFUSER_XS = [0.0, 0.21, -0.21, 0.42, -0.42, 0.60, -0.60]
POD_Y = -0.72            # camera pods on the shoulders (None: none)
RADAR_Z = 0.336          # sensor windows and reflectors (z on the nose and tail faces)
PSENS_X = (-0.50, -0.2, 0.2, 0.50)
PSENS_REAR_Z = 0.405
REFLECTOR = (0.72, 0.425)
THIRD_LIGHT_Y = 1.885
CABIN_DY = 0.0           # the cabin's fixed parts (seats, dash, yoke, console) move by this
CABIN_DZ = 0.0
CABIN_CUT_Z = 0.45
DUST_Z = (0.42, 0.10)    # dust from none at the first height to full at the second
MAP_DUST_Z = (0.46, 0.30)
TOW_Y = (-2.10, 2.13)
EXTRA_PARTS = []         # functions(body) -> object or None, joined into the body
SLOT_EXTRA = []          # added material slots (name, colour, emission strength)
SEAMS = []               # lit seams on the flanks: dict(kind="lower", rows=(a, b), y0, y1, mat)
PAD_R = 0.30             # hover pads: radius and height of the pod
PAD_H = 0.27
# Added for the eight roster cars (every default keeps Blade, Pip, Bruiser and Skiff as they were):
PAD_STYLE = "pod"        # "pod": a closed pod; "ring": an open ring round its emitter (Zenith)
WHEEL_SLOTS = (5, 0.42)  # cover slots: count and share of each pitch that is open ("blade" wheels: more, thinner)
WHEEL_TREAD = False      # raised tread blocks round the cover's outer band (Rook)
ARCH_REAR = True         # False: no rear arches, the rear wheels run faired inside the body (Vapor)
# lamp dicts may also carry: proj=<n> (head: n projector modules, each a chrome bowl,
# a dark barrel, a lit emitter and a domed glass lens, under the guide strip) and
# bar=True (tail: one round lit light guide tube across the unit over a chrome strip)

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
    # the soft teal of a hover car's lift hardware (materials/car/hover_glow.tres)
    "hover_glow": material("hover_glow", (0.35, 0.9, 1.0), emission=(0.35, 0.9, 1.0), strength=4.0),
    # lamp units (the game drives these by name: lights on, brake, reverse, indicators)
    "lights_on": material("lights_on", srgb("f4f2ed"), emission=srgb("f4f2ed"), strength=6.0),
    "brake": material("brake", srgb("ff6b1a"), emission=srgb("ff6b1a"), strength=3.0),
    "reverse": material("reverse", (0.8, 0.8, 0.8), emission=srgb("f4f2ed"), strength=0.3),
    "indicator": material("indicator", srgb("ff6b1a"), emission=srgb("ff6b1a"), strength=0.5),
    # badge spots: each its own slot with UV 0..1 over the spot, so a badge atlas cell can be mapped on later
    "badge_emblem": material("badge_emblem", (0.6, 0.6, 0.62), metallic=1.0, roughness=0.25),
    "badge_wordmark": material("badge_wordmark", (0.6, 0.6, 0.62), metallic=1.0, roughness=0.25),
    "badge_model": material("badge_model", (0.6, 0.6, 0.62), metallic=1.0, roughness=0.25),
    "badge_cap": material("badge_cap", (0.6, 0.6, 0.62), metallic=1.0, roughness=0.25),
    "badge_plate": material("badge_plate", (0.05, 0.05, 0.055), roughness=0.6),
}
SLOT_ORDER = ["paint", "glass", "trim", "blade_light", "tail_light", "wheel_cover", "rim_light",
              "tyre", "satin", "gloss_black", "metal", "lens", "reflector", "interior", "stitch", "screen", "frit",
              "hover_glow", "lights_on", "brake", "reverse", "indicator",
              "badge_emblem", "badge_wordmark", "badge_model", "badge_cap", "badge_plate"]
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
HALF_W = Curve([(-2.2, 0.87), (-1.85, 0.935), (-1.38, 0.955), (-0.95, 0.935), (0.0, 0.918),
                (0.95, 0.94), (1.38, 0.955), (1.9, 0.945), (2.2, 0.915)])
TUMBLE = Curve([(-2.2, 0.13), (-1.0, 0.15), (0.0, 0.17), (1.0, 0.15), (2.2, 0.12)])
UNDER = Curve([(-2.2, 0.07), (2.2, 0.08)])
SHOULDER_FILLET = 0.10
BOTTOM_FILLET = 0.06
TOP_P = 2.35             # hood and roof section: flatter in the middle, tension at the fenders
UPPER_BULGE = 0.016      # the flank above the crease is full, not flat (zero slope at the shoulder)

# Rows on the upper side, measured from the crease (0) to the shoulder fillet (1).
# The blade sits in 0.06..0.28 at the nose, the slit in 0.70..0.82 at the tail.
UPPER_ALL = [1.0, 0.94, 0.835, 0.82, 0.76, 0.70, 0.685, 0.56, 0.43, 0.295, 0.28, 0.17, 0.06, 0.045]
UPPER_KEY = [1.0, 0.835, 0.82, 0.70, 0.685, 0.295, 0.28, 0.06, 0.045]   # every border row, kept at every step
BLADE_ROWS = (0.06, 0.28)
BLADE_WALLS = ((0.045, 0.06), (0.28, 0.295))
SLIT_ROWS = (0.70, 0.82)
SLIT_WALLS = ((0.685, 0.70), (0.82, 0.835))
# Rows on the lower side, from the crease (0) to the bottom fillet (1). From 0.70
# down is satin cladding (the rocker); the bottom fillet and floor are trim.
# 0.395..0.525 is the air curtain slot across the nose (recessed where it faces forward).
LOWER_ALL = [0.0, 0.18, 0.30, 0.395, 0.40, 0.52, 0.525, 0.62, 0.70, 0.85, 1.0]
LOWER_KEY = [0.0, 0.395, 0.40, 0.52, 0.525, 0.70, 1.0]
SLOT_ROWS = (0.40, 0.52)
SLOT_WALLS = ((0.395, 0.40), (0.52, 0.525))
SATIN_FROM = 0.70
STEP_ROW = 0.705         # the rocker sits 5 mm in from the paint (LOD0 and up)

# --- Panel gaps -------------------------------------------------------------
# A gap is five samples across: the centre sunk GAP_DEPTH, the two next to it
# half that, the outer two on the surface, so both panel edges roll and catch a
# highlight. GAP_W is the sample spacing (the open gap is about 2 x GAP_W).
GAP_W = 0.0022
GAP_DEPTH = 0.0032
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
    "t400": dict(seg=240, tyre=3, cover="slots", disc=True, blocks=True, bolts=12, fins=True),
    "t250": dict(seg=160, tyre=3, cover="slots", disc=True, blocks=True, bolts=10, fins=True),
    "t150": dict(seg=110, tyre=3, cover="slots", disc=True, blocks=True, bolts=8, fins=True),
    0: dict(seg=60, tyre=2, cover="slots", disc=True, blocks=False, bolts=6, fins=True),
    1: dict(seg=35, tyre=1, cover="slots", disc=True, blocks=False, bolts=6, fins=False),
    2: dict(seg=28, tyre=1, cover="flat", disc=False, blocks=False, bolts=0, fins=False),
    3: dict(seg=16, tyre=0, cover="flat", disc=False, blocks=False, bolts=0, fins=False),
}
DETAIL_OVERRIDE = {}      # per car: {level: {key: value}} on top of the table below


def make_detail():
    """The detail table from the current rows (a car may change rows and densities)."""
    out = {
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
    for k in out:
        ov = dict(DETAIL_OVERRIDE.get(k, {}))
        w = dict(WHEEL_DETAIL[k])
        w.update(ov.pop("wheel", {}))
        out[k].update(ov)
        out[k]["wheel"] = w
    return out


DETAIL = make_detail()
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


def side_x(y, z):
    """The flank's half width at height z on station y (the outermost crossing of the
    half section, plan rounding applied), before any cut: for skirts and armour plates
    laid on the side, also over the wheel arches. None above or below the flank."""
    xs, zs, _ = dense_half(y)
    best = None
    for i in range(len(xs) - 1):
        z0, z1 = zs[i], zs[i + 1]
        if (z0 - z) * (z1 - z) <= 0.0 and z0 != z1:
            x = xs[i] + (xs[i + 1] - xs[i]) * (z - z0) / (z1 - z0)
            best = x if best is None else max(best, x)
    return None if best is None else best * plan_factor(y)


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
    wn = max(0.0, 1.0 - (s_y - Y_NOSE) / NOSE_SHEAR[0])
    if wn > 0.0:
        dy += lean * NOSE_SHEAR[1] * (wn ** 1.5)
    wt = max(0.0, 1.0 - (Y_TAIL - s_y) / TAIL_SHEAR[0])
    if wt > 0.0:
        dy -= lean * TAIL_SHEAR[1] * (wt ** 1.5)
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


def _lathe(bm, uvl, centre, axis, udir, vdir, prof, seg, close=False, loop=False):
    """A turned part round an axis: prof is [(radius, lift, material of the band to the next ring)],
    lift measured outward (against axis) from centre. close: a fan over the last ring.
    loop: the profile is a closed section (the last ring joins the first), for rings."""
    axis, udir, vdir = Vector(axis), Vector(udir), Vector(vdir)
    rings = []
    for r, lift, _ in prof:
        rings.append([bm.verts.new(Vector(centre) - axis * lift + (udir * math.cos(2 * math.pi * i / seg) +
                                                                     vdir * math.sin(2 * math.pi * i / seg)) * r)
                      for i in range(seg)])
    pairs = list(range(len(prof) - 1)) + ([len(prof) - 1] if loop else [])
    for k in pairs:
        k2 = (k + 1) % len(prof)
        for i in range(seg):
            i2 = (i + 1) % seg
            face(bm, (rings[k][i], rings[k][i2], rings[k2][i2], rings[k2][i]), prof[k][2], uvl,
                 [(i / seg, k / len(prof)), ((i + 1) / seg, k / len(prof)), ((i + 1) / seg, (k + 1) / len(prof)), (i / seg, (k + 1) / len(prof))])
    if close:
        c = bm.verts.new(Vector(centre) - axis * prof[-1][1])
        for i in range(seg):
            face(bm, (rings[-1][i], rings[-1][(i + 1) % seg], c), prof[-1][2], uvl, [(0.5, 0.5)] * 3)
    return rings


def foil(bm, uvl, path, chord, thick, cdir, mat, te_mat=None, n_sec=10, caps=True):
    """A wing, fin or blade: a rounded aerofoil section swept along a span path.
    path: span points (the leading edge); chord and thick: numbers or one per point;
    cdir: chord direction, leading to trailing edge (a vector or one per point);
    te_mat: the trailing edge band (a lit edge, say) in its own material."""
    path = [Vector(p) for p in path]
    n = len(path)
    loops, mats = [], []
    half = max(3, n_sec // 2)
    # upper and lower surface stations along the chord (0 leading, 1 trailing)
    us = [0.5 - 0.5 * math.cos(math.pi * i / half) for i in range(half + 1)]
    for i, p in enumerate(path):
        c = chord[i] if isinstance(chord, (list, tuple)) else chord
        t = thick[i] if isinstance(thick, (list, tuple)) else thick
        cd = Vector(cdir[i] if isinstance(cdir, list) else cdir).normalized()
        sp = (path[min(i + 1, n - 1)] - path[max(i - 1, 0)]).normalized()
        nrm = sp.cross(cd).normalized()
        if nrm.z < 0 or (abs(nrm.z) < 1e-6 and nrm.x < 0):
            nrm = -nrm
        sec = []
        for u in us:                                    # upper, leading to trailing
            hh = t * (2.4 * math.sqrt(max(u, 0.0)) * (1.0 - u) + 0.08)
            sec.append(p + cd * (c * u) + nrm * hh * 0.5)
        for u in reversed(us[1:-1]):                    # lower, trailing back to leading
            hh = t * (2.4 * math.sqrt(max(u, 0.0)) * (1.0 - u) + 0.08)
            sec.append(p + cd * (c * u) - nrm * hh * 0.5)
        loops.append(sec)
    # the trailing edge band (last chord station, both surfaces) in te_mat

    def mats_(i, j):
        return te_mat if j in (half - 1, half) else mat
    return loft(bm, loops, mat, uvl, closed=True, cap0=caps, cap1=caps, mats=mats_ if te_mat else None)


def plate(bm, uvl, surf, u0, u1, v0, v1, off=0.012, mat="paint", edge="satin", nu=8, nv=4, ch=0.010, bolts=0,
          bolt_mat="metal"):
    """An armour plate laid on the body: surf(u, v) -> (point, outward normal) on the skin;
    the plate's face stands off by off, its edge band (ch wide, in edge) chamfers back down
    to the skin; bolt heads near the corners. For skirts, plates and spats on any car."""
    def at(u, v, o):
        p, n = surf(u, v)
        return Vector(p) + Vector(n).normalized() * o
    us = [u0 + (u1 - u0) * i / (nu - 1) for i in range(nu)]
    vs = [v0 + (v1 - v0) * k / (nv - 1) for k in range(nv)]
    face_rows = [[at(u, v, off) for v in vs] for u in us]
    # the face, inset by the chamfer: shrink towards the middle in u and v
    du, dv = (u1 - u0), (v1 - v0)
    fu = lambda u: u0 + ch * 1.0 + (u - u0) * (du - 2 * ch) / du if du > 2 * ch else u
    fv = lambda v: v0 + ch * 1.0 + (v - v0) * (dv - 2 * ch) / dv if dv > 2 * ch else v
    top = [[at(fu(u), fv(v), off) for v in vs] for u in us]
    pc, n0 = surf(0.5 * (u0 + u1), 0.5 * (v0 + v1))
    pc, n0 = Vector(pc), Vector(n0).normalized()
    new_faces = loft(bm, [[tuple(p) for p in r] for r in top], mat, uvl, closed=False)[1]
    # the chamfer band all round: from the inset face out and down to the skin
    ring_top, ring_bot = [], []
    for i in range(nu):
        ring_top.append(top[i][0]); ring_bot.append(at(us[i], vs[0], 0.001))
    for k in range(1, nv):
        ring_top.append(top[-1][k]); ring_bot.append(at(us[-1], vs[k], 0.001))
    for i in range(nu - 2, -1, -1):
        ring_top.append(top[i][-1]); ring_bot.append(at(us[i], vs[-1], 0.001))
    for k in range(nv - 2, 0, -1):
        ring_top.append(top[0][k]); ring_bot.append(at(us[0], vs[k], 0.001))
    m = len(ring_top)
    a = [bm.verts.new(p) for p in ring_top]
    b = [bm.verts.new(p) for p in ring_bot]
    band = []
    for i in range(m):
        j = (i + 1) % m
        band.append(face(bm, (a[i], a[j], b[j], b[i]), edge, uvl))
    # orient explicitly (open sheets: a later normal recalculation may not know outside from in)
    for f in new_faces:
        f.normal_update()
        if f.normal.dot(n0) < 0:
            f.normal_flip()
    for f in band:
        if f is None:
            continue
        f.normal_update()
        d = f.calc_center_median() - pc
        d -= n0 * d.dot(n0)
        if f.normal.dot(d) < 0:
            f.normal_flip()
    for k in range(bolts):
        cu = u0 + 2.2 * ch + (du - 4.4 * ch) * (k % 2)
        cv = v0 + 2.2 * ch + (dv - 4.4 * ch) * (k // 2 % 2)
        p, n = surf(cu, cv)
        n = Vector(n).normalized()
        c = Vector(p) + n * off
        tube(bm, [c - n * 0.002, c + n * 0.006], 0.0085, 6, bolt_mat, uvl)
    return face_rows


def flank_surf(sx):
    """surf(y, z) for plate(): the flank of side sx (+1 left, -1 right), uncut, with its normal."""
    def f(y, z):
        x = side_x(y, z) or 0.9
        x2 = side_x(y, z + 0.01) or x
        x3 = side_x(y + 0.01, z) or x
        t_z = Vector((sx * (x2 - x), 0.0, 0.01))
        t_y = Vector((sx * (x3 - x), 0.01, 0.0))
        n = t_y.cross(t_z) if sx > 0 else t_z.cross(t_y)
        if n.x * sx < 0:
            n = -n
        return (sx * x, y, z), n.normalized()
    return f


def glass_surf(sx=1.0):
    """surf(y, a) for plate(): the glass, a = |x| / the glass's half width at y (0 the crown
    line, 1 its edge), on side sx. For roofs, pillars and window trims laid over the canopy."""
    def f(y, a):
        w = max(canopy_w(y), 1e-3)
        x = sx * min(a, 0.999) * w
        return (x, y, canopy_surface_z(x, y)), canopy_normal(x, y)
    return f


def arch_flares(body, width=0.085, out=0.040, mat="satin", rear=True):
    """Wheel arch flares (cladding): a deep band standing proud round each arch, squared
    off at the sill (as Bruiser's armour). Returns an object for EXTRA_PARTS."""
    lv = LEVEL if isinstance(LEVEL, int) else 0
    n = {0: 40, 1: 22, 2: 12, 3: 7}[lv]
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    bm = bmesh.new()
    uvl = uv_layer(bm)
    r0, r1 = ARCH_R + 0.004, ARCH_R + width
    for sx in (1, -1):
        for cy in ((-AXLE_Y, AXLE_Y) if rear and ARCH_REAR else (-AXLE_Y,)):
            loops = []
            for i in range(n):
                a = math.radians(-8.0 + 196.0 * i / (n - 1))
                ca, sa = math.cos(a), math.sin(a)
                ring = []
                for rr, o in ((r0, 0.0), (r0, out), (r1, out * 0.72), (r1, 0.0)):
                    y = cy - rr * ca
                    z = WHEEL_R + rr * sa
                    hit = bvh.ray_cast(Vector((sx * 2.0, y, z)), Vector((-sx, 0, 0)))
                    x = hit[0].x if hit[0] is not None else sx * (side_x(y, z) or 0.95)
                    ring.append((x + sx * (o - 0.004), y, z))
                loops.append(ring)
            loft(bm, loops, mat, uvl, closed=True, cap0=True, cap1=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return new_object("arch_flares", bm)


def top_surf():
    """surf(x, y) for plate(): the hood, roof and deck (the upper body), with its normal."""
    def f(x, y):
        z = body_z(x, y)
        zx = body_z(x + 0.01, y)
        zy = body_z(x, y + 0.01)
        n = Vector((0.01, 0.0, zx - z)).cross(Vector((0.0, 0.01, zy - z)))
        if n.z < 0:
            n = -n
        return (x, y, z), n.normalized()
    return f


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
        for sm in SEAMS:
            rows_ = lowers if sm["kind"] == "lower" else uppers
            if len(rows_) == 2 and len(kinds) == 2:
                lo, hi = min(rows_), max(rows_)
                if sm["rows"][0] <= lo and hi <= sm["rows"][1] and abs(n.x) > 0.5 and sm["y0"] <= poly.center.y <= sm["y1"]:
                    mat = sm["mat"]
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
            moves[i] -= n * 0.009 * w
        elif kind == "upper" and SLIT_ROWS[0] <= tt <= SLIT_ROWS[1]:
            w = min(1.0, max(0.0, (n.y - 0.35) / 0.35))
            moves[i] -= n * 0.009 * w
        elif kind == "lower" and SLOT_ROWS[0] <= tt <= SLOT_ROWS[1]:
            w = min(1.0, max(0.0, (-n.y - 0.45) / 0.3))
            moves[i] -= n * 0.022 * w
        # the rocker steps in from the paint
        if D["step"] and ((kind == "lower" and tt >= STEP_ROW - 1e-6) or kind == "bfillet"):
            h = Vector((n.x, n.y, 0.0))
            if h.length > 0.2:
                moves[i] -= h.normalized() * 0.005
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
        for ay in (((-AXLE_Y, AXLE_Y) if ARCH_REAR else (-AXLE_Y,)) if ARCHES else ()):
            r = math.hypot(v.co.y - ay, v.co.z - WHEEL_R)
            if ARCH_R - 0.02 < r < ARCH_R + 0.055 and abs(v.co.x) > TRACK_X - 0.2 and v.co.z > Z_BOTTOM(ay) + 0.025:
                q = max(0.0, (r - ARCH_R)) / 0.055
                h = Vector((n.x, 0.0, 0.0))
                if h.length > 0.3:
                    moves[i] += h.normalized() * 0.0065 * (1.0 - q) ** 2
    for v in me.vertices:
        v.co += moves[v.index]
    attr = me.attributes.new("groove", "FLOAT", "POINT")
    for i, g in enumerate(groove):
        attr.data[i].value = g
    me.update()


def pocket_cutter(name, centre, axis, udir, hu, hv, r, depth, bvh, n=6, wall="trim", floor="trim"):
    """A prism cutter: rounded rectangle (half sizes hu, hv) around centre, cut along axis to depth under the surface."""
    axis = Vector(axis).normalized()
    udir = Vector(udir).normalized()
    vdir = axis.cross(udir).normalized()
    outline = rounded_rect(hu, hv, r, n)
    ds = []
    for a, b in outline + [(0.0013, 0.0)]:
        o = Vector(centre) + udir * a + vdir * b
        hit = bvh.ray_cast(o, axis)
        if hit[0] is not None:
            ds.append((hit[0] - o).dot(axis))
    # a ray that slips through a seam of the skin finds the far side of the car: ignore it
    far = max([d for d in ds if d < min(ds) + 0.35]) if ds else 0.0
    bm = bmesh.new()
    uvl = uv_layer(bm)
    top = [bm.verts.new(Vector(centre) + udir * a + vdir * b - axis * 0.05) for a, b in outline]
    bot = [bm.verts.new(Vector(centre) + udir * a + vdir * b + axis * (far + depth)) for a, b in outline]
    m = len(outline)
    for i in range(m):
        face(bm, (top[i], top[(i + 1) % m], bot[(i + 1) % m], bot[i]), wall, uvl)
    face(bm, list(reversed(top)), wall, uvl)
    fb = face(bm, bot, floor, uvl)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    for f in bm.faces:
        for l in f.loops:
            l[uvl].uv = (0.995, 0.995)
    if fb is not None and floor.startswith("badge"):
        # the floor carries UV 0..1 over the spot (a badge atlas cell maps onto it)
        for l in fb.loops:
            d = l.vert.co - Vector(centre)
            l[uvl].uv = (0.5 + 0.5 * d.dot(udir) / hu, 0.5 + 0.5 * d.dot(vdir) / hv)
    o = new_object(name, bm)
    return o, far


LAMPS = []               # lamp units: dict(kind="head"|"tail", centre (outside the car), axis (into it), hu, hv, r, depth)
PLATE = None             # licence plate recess: dict(centre, axis, hu, hv, r, depth)
BADGES = []              # badge spots: dict(slot, centre (outside), axis, hu, hv, r, lift)
_LAMPS = []


def _frame(lp):
    axis = Vector(lp["axis"]).normalized()
    udir = Vector((1, 0, 0))
    vdir = axis.cross(udir).normalized()
    if vdir.z < 0:
        vdir = -vdir
    return axis, udir, vdir


def _surface_ring(bvh, lp, k, n=5):
    """Points of a rounded rectangle (scaled k) cast along the lamp's axis onto the surface."""
    axis, udir, vdir = _frame(lp)
    out = []
    for a, b in rounded_rect(lp["hu"] * k, lp["hv"] * k, lp["r"] * k, n):
        o = Vector(lp["centre"]) + udir * a + vdir * b
        hit = bvh.ray_cast(o, axis)
        out.append((a, b, hit[0].copy() if hit[0] is not None else None, hit[1].copy() if hit[0] is not None else -axis))
    return out


def build_lamps(body):
    """The lamp units in their housings: LED emitters, a light guide, an amber turn
    element and a clear outer lens (head); layered light guides, a reverse lamp and
    a turn element under a clear lens (tail). Slot names are the game's handles."""
    if not _LAMPS:
        return None
    bm = bmesh.new()
    uvl = uv_layer(bm)
    lv = LEVEL if isinstance(LEVEL, int) else 0
    for lp, far, ring in _LAMPS:
        axis, udir, vdir = _frame(lp)
        hu, hv = lp["hu"], lp["hv"]
        c0 = Vector(lp["centre"])
        floor = c0 + axis * (far + lp["depth"])          # the chrome floor of the housing
        outer = 1.0 if lp["centre"][0] > 0 else -1.0       # +u towards the car's side
        tc = 0.30 * hu                                      # turn element width at the outer end

        def blk(u0, u1, v0, v1, lift, th, mat):
            cu, cv = 0.5 * (u0 + u1), 0.5 * (v0 + v1)
            ctr = floor - axis * (lift + th * 0.5) + udir * cu + vdir * cv
            size = Vector((abs(u1 - u0), th, abs(v1 - v0)))
            tmp = bmesh.new()
            bmesh.ops.create_cube(tmp, size=1.0)
            for v in tmp.verts:
                q = Vector((v.co.x * size.x, v.co.y * size.y, v.co.z * size.z))
                v.co = ctr + udir * q.x - axis * q.y + vdir * q.z
            _append(bm, tmp, mat, uvl)
            tmp.free()
        uin, uout = -outer * hu * 0.86, outer * hu * 0.86
        uturn = uout - outer * tc
        if lp["kind"] == "head" and lp.get("proj"):
            # projector modules: a chrome bowl round each, a dark barrel, the lit emitter
            # and a domed glass lens in front; the lit guide strip runs over them all
            n = int(lp["proj"])
            seg = {0: 24, 1: 14, 2: 10}.get(lv, 24)
            span = (uturn - uin) / n
            rr = min(abs(span) * 0.40, hv * 0.62)
            dep = lp["depth"]
            for k in range(n):
                cu = uin + span * (k + 0.5)
                cc = floor + udir * cu - vdir * hv * 0.12
                prof = [(rr * 1.22, 0.0, "metal"), (rr * 1.10, dep * 0.30, "metal"), (rr * 0.80, dep * 0.42, "gloss_black"),
                        (rr * 0.74, dep * 0.40, "gloss_black"), (rr * 0.72, dep * 0.62, "gloss_black"),
                        (rr * 0.66, dep * 0.64, "metal"), (rr * 0.60, dep * 0.62, "lights_on")]
                _lathe(bm, uvl, cc, axis, udir, vdir, prof, seg, close=True)
                if lv <= 1:
                    lens = [(rr * 0.66, dep * 0.645, "glass"), (rr * 0.55, dep * 0.70, "glass"), (rr * 0.32, dep * 0.75, "glass")]
                    _lathe(bm, uvl, cc, axis, udir, vdir, lens, seg, close=True)
            blk(uin, uturn, hv * 0.50, hv * 0.70, 0.010, 0.006, "lights_on")
            blk(uin, uturn, hv * 0.44, hv * 0.76, 0.004, 0.004, "gloss_black")
            blk(uturn + outer * 0.006, uout, -hv * 0.55, hv * 0.62, 0.004, 0.008, "indicator")
        elif lp["kind"] == "tail" and lp.get("bar"):
            # one round light guide tube across the unit, standing off a chrome strip,
            # a smoked inner bezel above and below, a reverse lamp inside, a turn element outside
            ur = uin + outer * 0.22 * hu
            dep = lp["depth"]
            sides = {0: 10, 1: 8, 2: 6}.get(lv, 10)
            rt = min(hv * 0.32, 0.012)
            blk(ur + outer * 0.006, uturn, -hv * 0.30, hv * 0.30, 0.002, 0.004, "metal")
            a0 = floor + udir * (ur + outer * 0.010) - axis * (dep * 0.45)
            a1 = floor + udir * (uturn - outer * 0.004) - axis * (dep * 0.45)
            tube(bm, [a0, a1], rt, sides, "brake", uvl)
            blk(ur + outer * 0.006, uturn, hv * 0.40, hv * 0.66, 0.004, 0.006, "brake")
            blk(ur + outer * 0.006, uturn, -hv * 0.66, -hv * 0.40, 0.004, 0.006, "gloss_black")
            blk(uin, ur, -hv * 0.62, hv * 0.62, 0.006, 0.006, "reverse")
            blk(uturn + outer * 0.006, uout, -hv * 0.62, hv * 0.62, 0.004, 0.008, "indicator")
        elif lp["kind"] == "head":
            n = {0: 5, 1: 4, 2: 3}.get(lv, 5)
            # LED emitters in a row, each in its own dark cell, a guide line above them
            for k in range(n):
                a = uin + (uturn - uin) * (k + 0.12) / n
                b = uin + (uturn - uin) * (k + 0.88) / n
                blk(a, b, -hv * 0.55, hv * 0.25, 0.004, 0.010, "gloss_black")
                blk(a + 0.12 * (b - a), b - 0.12 * (b - a), -hv * 0.45, hv * 0.15, 0.014, 0.004, "lights_on")
            blk(uin, uturn, hv * 0.42, hv * 0.62, 0.006, 0.006, "lights_on")
            blk(uturn + outer * 0.006, uout, -hv * 0.55, hv * 0.62, 0.004, 0.008, "indicator")
        else:
            # three stacked light guides at three depths, a reverse lamp inside, a turn element outside
            ur = uin + outer * 0.22 * hu
            for k, (v0, v1, lift) in enumerate(((-hv * 0.70, -hv * 0.38, 0.004), (-hv * 0.22, hv * 0.10, 0.010),
                                                (hv * 0.26, hv * 0.62, 0.016))):
                if lv >= 2 and k == 1:
                    continue
                blk(ur + outer * 0.008, uturn, v0, v1, lift, 0.005, "brake")
                blk(ur + outer * 0.008, uturn, v0 - hv * 0.06, v0, lift - 0.002, 0.004, "gloss_black")
            blk(uin, ur, -hv * 0.62, hv * 0.62, 0.006, 0.006, "reverse")
            blk(uturn + outer * 0.006, uout, -hv * 0.62, hv * 0.62, 0.004, 0.008, "indicator")
        # the outer lens: the outline on the surface, swelling a few millimetres at the middle
        pts = [p for a, b, p, nrm in ring]
        if any(p is None for p in pts):
            continue
        hit = None
        cc = sum(pts, Vector()) / len(pts)
        ring_v = [bm.verts.new(p - axis * 0.0012) for p in pts]
        mid_v = [bm.verts.new((p - axis * 0.0012).lerp(cc, 0.5) - axis * 0.0025) for p in pts]
        cv_ = bm.verts.new(cc - axis * 0.0035)
        m = len(ring_v)
        for i in range(m):
            j = (i + 1) % m
            face(bm, (ring_v[i], ring_v[j], mid_v[j], mid_v[i]), "glass", uvl)
            face(bm, (mid_v[i], mid_v[j], cv_), "glass", uvl)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return new_object("lamps", bm)


def build_badges(body):
    """Badge spots on the body: raised plinths with a flat face (UV 0..1 over the face,
    its own slot) for the emblem on the nose, the wordmark and model name on the tail."""
    if not BADGES and not PLATE:
        return None
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    bm = bmesh.new()
    uvl = uv_layer(bm)
    if PLATE:
        # the licence plate recess: a satin frame standing 10 mm off the tail with the
        # plate face sunk 6 mm inside it (built on the skin: a boolean pocket fails on
        # the centre line of a tail that closes to a seam)
        axis, udir, vdir = _frame(PLATE)
        ring = _surface_ring(bvh, PLATE, 1.0, n=4)
        if all(p is not None for a, b, p, nrm in ring):
            k = 1.0 - 0.018 / PLATE["hv"]
            base = [bm.verts.new(p - axis * 0.0004) for a, b, p, nrm in ring]
            top = [bm.verts.new(p - axis * 0.010) for a, b, p, nrm in ring]
            cc = sum((p for a, b, p, nrm in ring), Vector()) / len(ring)
            lip = [bm.verts.new(cc.lerp(p, k) - axis * 0.010) for a, b, p, nrm in ring]
            flo = [bm.verts.new(cc.lerp(p, k) - axis * 0.004) for a, b, p, nrm in ring]
            m = len(ring)
            for i in range(m):
                j = (i + 1) % m
                face(bm, (base[i], base[j], top[j], top[i]), "satin", uvl)
                face(bm, (top[i], top[j], lip[j], lip[i]), "satin", uvl)
                face(bm, (lip[i], lip[j], flo[j], flo[i]), "trim", uvl)
            f = face(bm, flo, "badge_plate", uvl)
            if f is not None:
                for l, (a, b, p, nrm) in zip(f.loops, ring):
                    l[uvl].uv = (0.5 + 0.5 * a / PLATE["hu"], 0.5 + 0.5 * b / PLATE["hv"])
    for bd in BADGES:
        axis, udir, vdir = _frame(bd)
        ring = _surface_ring(bvh, bd, 1.0, n=4)
        if any(p is None for a, b, p, nrm in ring):
            continue
        rise = bd.get("lift", 0.003)
        base = [bm.verts.new(p - axis * 0.0004) for a, b, p, nrm in ring]
        top = [bm.verts.new(p - axis * rise) for a, b, p, nrm in ring]
        m = len(base)
        for i in range(m):
            j = (i + 1) % m
            face(bm, (base[i], base[j], top[j], top[i]), "metal", uvl)
        f = face(bm, top, bd["slot"], uvl)
        if f is not None:
            for l, (a, b, p, nrm) in zip(f.loops, ring):
                l[uvl].uv = (0.5 + 0.5 * a / bd["hu"], 0.5 + 0.5 * b / bd["hv"])
            f.normal_update()
            if f.normal.dot(axis) > 0:
                f.normal_flip()
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    for f in bm.faces:
        f.normal_update()
        if f.material_index in (SLOT["badge_plate"], SLOT["badge_emblem"], SLOT["badge_wordmark"], SLOT["badge_model"]):
            ax = Vector(PLATE["axis"]) if (PLATE and f.material_index == SLOT["badge_plate"]) else None
            c = f.calc_center_median()
            out = Vector((0, 1 if c.y > 0 else -1, 0))
            if f.normal.dot(out) < 0:
                f.normal_flip()
    return new_object("badges", bm)


HOOD_EXIT = dict(centre=(0.0, -1.74, 1.3), axis=(0, 0, -1), udir=(1, 0, 0), hu=0.20, hv=0.075, r=0.03, depth=0.016)
TAIL_EXITS = [dict(centre=(sx * 0.50, 2.8, 0.50), axis=(0, -1, 0), udir=(1, 0, 0), hu=0.105, hv=0.03,
                   r=0.012, depth=0.024) for sx in (1, -1)]


def cut_body(body):
    """Round wheel arches and the cooling exits, cut with one boolean."""
    cutters = []
    for sx in ((1, -1) if ARCHES else ()):
        for sy in ((-1, 1) if ARCH_REAR else (-1,)):
            bpy.ops.mesh.primitive_cylinder_add(vertices=D["arch"], radius=ARCH_R, depth=0.9,
                                                location=(sx * ARCH_X, sy * AXLE_Y, WHEEL_R),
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
        ex = ([HOOD_EXIT] if HOOD_EXIT else []) + TAIL_EXITS
        for i, e in enumerate(ex):
            c, _ = pocket_cutter("exit%d" % i, e["centre"], e["axis"], e["udir"], e["hu"], e["hv"], e["r"], e["depth"], bvh)
            cutters.append(c)
        # lamp housings: a dark pocket with a chrome reflector floor; the lens points
        # are found on the uncut surface and kept for build_lamps()
        _LAMPS.clear()
        for i, lp in enumerate(LAMPS):
            c, far = pocket_cutter("lamp%d" % i, lp["centre"], lp["axis"], (1, 0, 0), lp["hu"], lp["hv"], lp["r"],
                                   lp["depth"], bvh, n=5, wall="gloss_black", floor="metal")
            cutters.append(c)
            _LAMPS.append((lp, far, _surface_ring(bvh, lp, 0.985)))

    if not cutters:
        return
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
TUB_FLOOR = Curve([(-0.93, 0.66), (-0.72, 0.46), (-0.50, 0.25), (0.52, 0.25), (0.62, 0.40), (0.70, 0.60),
                   (1.70, 0.66)])


def tub_floor(y):
    return TUB_FLOOR(y)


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
            if not (TUB_Y0 + 0.03 < y < TUB_Y1 - 0.03) or z < CABIN_CUT_Z:
                ok = False
                break
            if abs(x) > canopy_w(y) - 0.025:
                ok = False
                break
        if ok:
            dead.append(f)
    bmesh.ops.delete(bm, geom=dead, context="FACES")
    # the hole's edge follows the glass outline instead of the stations' staircase:
    # each vertex on it moves to the nearest point of the outline drawn 2 cm in
    ring = []
    for i in range(801):
        y = CAN_Y0 + (CAN_Y1 - CAN_Y0) * i / 800
        w = canopy_w(y) - 0.02
        if w > 0.0:
            ring.append((w, y))
    for v in bm.verts:
        x, y, z = v.co
        if z < CABIN_CUT_Z or not (TUB_Y0 < y < TUB_Y1) or not any(e.is_boundary for e in v.link_edges):
            continue
        best, bp = 1e9, None
        for w, yy in ring:
            d = (abs(x) - w) ** 2 + (y - yy) ** 2
            if d < best:
                best, bp = d, (w, yy)
        if bp is not None and best < 0.06 ** 2:
            nx = math.copysign(bp[0], x if abs(x) > 1e-6 else 1.0)
            v.co = Vector((nx, bp[1], body_z(nx, bp[1])))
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
    xmax = max(abs(x) for x in DIFFUSER_XS)
    xs = DIFFUSER_XS if D["extras"] >= 1 else [0.25, -0.25, xmax - 0.05, -(xmax - 0.05)]
    ny = 10 if D["extras"] >= 1 else 4
    zfloor = Z_BOTTOM(0.0) - 0.003
    for x in xs:
        th = 0.007 if abs(x) < xmax - 0.01 else 0.012
        y0, y1 = AXLE_Y - 0.08, Y_TAIL - 0.17
        top, bot = [], []
        for i in range(ny):
            y = y0 + (y1 - y0) * i / (ny - 1)
            ztop = Z_BOTTOM(y) + 0.03
            zbot = max(zfloor, Z_BOTTOM(y) - 0.040 * (1.0 - 0.5 * smoothstep(y1 - 0.13, y1 + 0.01, y)))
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
    zf = Z_BOTTOM(0.0)
    for x in (-0.36, -0.12, 0.12, 0.36):
        box(bm, (x, 0.0, zf - 0.007), (0.03, LENGTH * 0.5, 0.012), "trim", uvl)
    box(bm, (0.0, Y_NOSE + 0.58, zf + 0.015), (1.2, 0.35, 0.012), "satin", uvl)
    # motor housings between each pair of wheels
    zm = WHEEL_R - 0.06
    for cy in (-AXLE_Y, AXLE_Y):
        path = [(-0.32, cy, zm), (0.32, cy, zm)]
        tube(bm, path, 0.12, sides * 2, "satin", uvl)
        for sx in (1, -1):
            hub = Vector((sx * (TRACK_X - 0.10), cy, WHEEL_R))
            tube(bm, [(sx * 0.30, cy, zm), hub], 0.028, sides, "metal", uvl)        # drive shaft
            for dy in (-0.16, 0.16):
                tube(bm, [(sx * 0.40, cy + dy, WHEEL_R - 0.16), hub + Vector((0, 0, -0.12))], 0.017, sides, "satin", uvl)
                tube(bm, [(sx * 0.42, cy + dy * 0.8, WHEEL_R + 0.20), hub + Vector((0, 0, 0.13))], 0.015, sides, "satin", uvl)
            # upright behind the brake disc
            box(bm, hub + Vector((sx * 0.025, 0.0, 0.0)), (0.035, 0.07, 0.24), "satin", uvl, bevel=0.008, segs=1)
            if D["wheel"]["disc"]:
                build_caliper(bm, uvl, sx, cy)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return new_object("underbody", bm)


def build_caliper(bm, uvl, sx, cy):
    """A brake caliper fixed to the body, straddling the disc at the trailing top of each wheel."""
    seg = max(8, D["wheel"]["seg"] // 10)
    a0, a1 = math.radians(18), math.radians(62)     # angle from the rearward horizontal, upward
    kr, kw = WHEEL_R / 0.36, WHEEL_W / 0.26
    rin, rout = 0.168 * kr, 0.236 * kr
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
            loop.append((sx * (TRACK_X + x * kw), cy + r2 * ca, WHEEL_R + r2 * sa))
        loops.append(loop)
    loft(bm, loops, "satin", uvl, closed=True, cap0=True, cap1=True)
    # two bolts on the outer face
    for a in (a0 + 0.12, a1 - 0.12):
        c = Vector((sx * (TRACK_X + 0.106 * kw), cy + 0.202 * kr * math.cos(a), WHEEL_R + 0.202 * kr * math.sin(a)))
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
        add(project_patch(bvh, (0.0, Y_NOSE - 0.4, RADAR_Z), (0, 1, 0), (1, 0, 0), rounded_rect(0.075, 0.017, 0.010, cn),
                          0.0015, rings_in=[(0.86, "gloss_black")], mats=("gloss_black",), fan_mat="lens"), "radar")
    if ex >= 1:
        # parking sensors, front and rear
        for x in PSENS_X:
            add(project_patch(bvh, (x, Y_NOSE - 0.4, RADAR_Z), (0, 1, 0), (1, 0, 0), rounded_rect(0.011, 0.011, 0.0105, 4),
                              0.001, rings_in=[(0.7, "gloss_black")], mats=("gloss_black",), fan_mat="lens"), "psens")
            add(project_patch(bvh, (x * (0.96 if abs(x) > 0.3 else 1.0), Y_TAIL + 0.6, PSENS_REAR_Z), (0, -1, 0), (-1, 0, 0), rounded_rect(0.011, 0.011, 0.0105, 4),
                              0.001, rings_in=[(0.7, "gloss_black")], mats=("gloss_black",), fan_mat="lens"), "psens")
        # rear reflectors, low on the tail corners
        for sx in (1, -1):
            add(project_patch(bvh, (sx * REFLECTOR[0], Y_TAIL + 0.6, REFLECTOR[1]), (0, -1, 0), (-1, 0, 0), rounded_rect(0.055, 0.007, 0.006, 3),
                              0.0012, rings_in=[(0.8, "reflector")], mats=("gloss_black",), fan_mat="reflector"), "reflector")
    if ex >= 0:
        # third stop light on the rear deck just behind the glass (dark until braking)
        if THIRD_LIGHT_Y is not None:
            add(project_patch(bvh, (0.0, THIRD_LIGHT_Y, 2.5), (0, 0, -1), (1, 0, 0), rounded_rect(0.17, 0.009, 0.008, 3),
                              0.0015, rings_in=[(0.8, "reflector")], mats=("gloss_black",), fan_mat="reflector"), "third_light")
        if POD_Y is not None:
            parts.append(build_pods())
    if ex >= 1:
        parts.append(build_louvres(bvh))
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
        yb = POD_Y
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
    n_sl = 5 if e else 0
    nx = 10 if D["extras"] >= 2 else 6
    for k in range(n_sl):
        yc = e["centre"][1] - e["hv"] + 0.022 + (2 * e["hv"] - 0.044) * k / (n_sl - 1)
        loops = []
        for i in range(nx):
            x = -e["hu"] + 0.012 + (2 * e["hu"] - 0.024) * i / (nx - 1)
            hit = bvh.ray_cast(Vector((x, yc, 2.5)), Vector((0, 0, -1)))
            zt = (hit[0].z if hit[0] is not None else 0.7) - 0.003
            zb_ = zt - 0.030
            loops.append([(x, yc - 0.012, zt), (x, yc - 0.008, zt + 0.002), (x, yc + 0.010, zb_), (x, yc + 0.006, zb_ - 0.002)])
        loft(bm, loops, "gloss_black", uvl, closed=True, cap0=True, cap1=True)
    for e in TAIL_EXITS:
        ns = e.get("slats")       # more slats for a taller exit (two by default; 0: none)
        if ns == 0:
            continue
        dzs = (-0.012, 0.012) if not ns else [e["hv"] * (-0.78 + 1.56 * k / (ns - 1)) for k in range(ns)]
        for dz in dzs:
            x0 = e["centre"][0]
            loops = []
            for i in range(5):
                x = x0 - e["hu"] + 0.006 + (2 * e["hu"] - 0.012) * i / 4
                hit = bvh.ray_cast(Vector((x, Y_TAIL + 0.6, e["centre"][2] + dz)), Vector((0, -1, 0)))
                yt = (hit[0].y if hit[0] is not None else Y_TAIL - 0.1) + 0.004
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
        # the glass edge: a band closing the 5 mm between the sheets all round the outline
        edge = bmesh.new()
        euv = uv_layer(edge)
        for j in (0, ncol - 1):
            col = []
            for i in range(n_y):
                x, y, z, d = grid[i][j]
                nn = canopy_normal(x, y)
                col.append((edge.verts.new(Vector((x, y, z))), edge.verts.new(Vector((x, y, z)) + nn * -0.005)))
            for i in range(n_y - 1):
                q = [col[i][0], col[i + 1][0], col[i + 1][1], col[i][1]]
                if j == 0:
                    q.reverse()
                face(edge, q, "glass", euv, [(0, 0), (1, 0), (1, 1), (0, 1)])
        bmesh.ops.remove_doubles(edge, verts=edge.verts[:], dist=1e-6)
        bmesh.ops.dissolve_degenerate(edge, edges=edge.edges[:], dist=1e-7)
        layers = [inner, outer, frit, edge]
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
        elif abs(p.x) <= 0.05 and out.dot(Vector((0, p.y - 0.5 * (CAN_Y0 + CAN_Y1), 0))) < 0:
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
HOOP_Y = 0.64
SEAT_RAKE = 24.0         # backrest rake (degrees) and height (m)
SEAT_H = 0.70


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
    rake = math.radians(SEAT_RAKE)
    base = Vector((sx, SEAT_Y + 0.18, FLOOR_Z + 0.10))
    up = Vector((0, math.sin(rake), math.cos(rake)))
    fwd = Vector((0, -math.cos(rake), math.sin(rake)))
    loops = []
    seam_lines = {-1: [], 1: []}
    for i in range(nh + 1):
        h = i / nh
        height = SEAT_H * h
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
        return "interior" if j < nfront - 1 else "gloss_black"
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
        return "interior" if j < nsec else "gloss_black"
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
            box(bm, (sx, 0.22 + CABIN_DY, 0.60 + CABIN_DZ), (0.44, 0.48, 0.10), "interior", uvl, bevel=0.04, segs=1)
            box(bm, (sx, 0.48 + CABIN_DY, 0.78 + CABIN_DZ), (0.42, 0.10, 0.40), "interior", uvl, rot=rot_x(math.radians(-24)), bevel=0.045, segs=1)
        wd0 = min(0.575, canopy_w(-0.55 + CABIN_DY) - 0.02)
        box(bm, (0.0, -0.55 + CABIN_DY, 0.80 + CABIN_DZ), (2 * wd0, 0.28, 0.10), "interior", uvl, rot=rot_x(math.radians(12)), bevel=0.04, segs=1)
        tube(bm, [(-SEAT_X + 0.17 * math.cos(a), -0.30 + CABIN_DY, 0.84 + CABIN_DZ + 0.17 * math.sin(a)) for a in
                  [2 * math.pi * k / 16 for k in range(16)]], 0.018, 4, "satin", uvl, closed_path=True)
        return new_object("cabin", bm)
    seats = []
    for sx in (SEAT_X, -SEAT_X):
        seats.append(build_seat(bm, uvl, sx, detail))
    # dash: a slim beam between the sill caps, a driver display and a centre screen
    yd = -0.66 + CABIN_DY
    wd = canopy_w(yd) - 0.10
    nx = {1: 8, 2: 16, 3: 40}[detail]
    loops = []
    for i in range(nx + 1):
        x = -wd + 2 * wd * i / nx
        zt = 0.705 + CABIN_DZ + 0.012 * math.cos(math.pi * x / (2 * wd))
        loops.append([(x, yd - 0.16, zt - 0.01), (x, yd + 0.03, zt + 0.004), (x, yd + 0.07, zt - 0.03),
                      (x, yd + 0.05, zt - 0.075), (x, yd - 0.16, zt - 0.06)])
    loft(bm, loops, "interior", uvl, closed=True, cap0=True, cap1=True)
    for cx, cy, cz, sw, sh, tilt in ((-SEAT_X, -0.55 + CABIN_DY, 0.80 + CABIN_DZ, 0.27, 0.095, 18),
                                     (0.0, -0.50 + CABIN_DY, 0.745 + CABIN_DZ, 0.19, 0.12, 34)):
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
    yc = Vector((-SEAT_X, -0.40 + CABIN_DY, 0.69 + CABIN_DZ))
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
    tube(bm, [yc + R @ Vector((0, -0.012, -0.012)), Vector((-SEAT_X, -0.58 + CABIN_DY, 0.64 + CABIN_DZ))], 0.03, 8, "gloss_black", uvl)
    if detail >= 3:
        # air vents in the dash face, pedals, door pulls, floor mats
        vxs = [v for v in (-0.52, -0.08, 0.08, 0.52) if abs(v) < wd - 0.08]
        for vx in vxs:
            for k in range(5):
                box(bm, (vx, yd + 0.058, 0.655 + CABIN_DZ + k * 0.007), (0.10, 0.012, 0.0025), "gloss_black", uvl, rot=rot_x(math.radians(-20)))
            box(bm, (vx, yd + 0.052, 0.669 + CABIN_DZ), (0.112, 0.006, 0.044), "satin", uvl, bevel=0.003, segs=2)
        for px, w_ in ((-SEAT_X - 0.07, 0.05), (-SEAT_X + 0.05, 0.08)):
            box(bm, (px, -0.80 + CABIN_DY, FLOOR_Z + 0.14), (w_, 0.012, 0.09), "metal", uvl, rot=rot_x(math.radians(-35)), bevel=0.004, segs=2)
        for sx_ in (1, -1):
            yy = 0.05 + CABIN_DY
            ww = canopy_w(yy) - 0.105
            zp = min(0.61 + CABIN_DZ, canopy_base(yy) - 0.05)
            tube(bm, [(sx_ * ww, yy - 0.12, zp), (sx_ * (ww - 0.025), yy - 0.08, zp - 0.01), (sx_ * (ww - 0.025), yy + 0.08, zp - 0.01),
                      (sx_ * ww, yy + 0.12, zp)], 0.009, 8, "satin", uvl)
            box(bm, (sx_ * SEAT_X, -0.42 + CABIN_DY, FLOOR_Z + 0.006), (0.40, 0.42, 0.008), "interior", uvl, bevel=0.003, segs=2)
    # console on the tunnel
    box(bm, (0.0, -0.10 + CABIN_DY, FLOOR_Z + 0.20), (0.15, 0.80, 0.05), "gloss_black", uvl, bevel=0.012, segs=2 if detail >= 2 else 1)
    if detail >= 2:
        for i in range(4):
            box(bm, (0.0, -0.36 + CABIN_DY + i * 0.045, FLOOR_Z + 0.228), (0.05, 0.022, 0.008), "metal", uvl, bevel=0.003, segs=1)
    # roll hoop behind the seats, following the glass
    yh = HOOP_Y
    wh = canopy_w(yh) - 0.07
    hp = []
    nh = 16 if detail >= 2 else 8
    for i in range(nh + 1):
        x = -wh + 2 * wh * i / nh
        cz = canopy_z(x, yh)
        hp.append((x, yh, (cz if cz is not None else 0.8) - 0.055))
    hp = [(hp[0][0], yh, canopy_base(yh) - 0.02)] + hp + [(hp[-1][0], yh, canopy_base(yh) - 0.02)]
    tube(bm, hp, 0.021, {1: 5, 2: 8, 3: 16}[detail], "satin", uvl)
    # forward camera housing behind the glass at the top of the windscreen
    yc2 = -0.45 + CABIN_DY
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
            rake = math.radians(SEAT_RAKE)
            fwd = Vector((0, -math.cos(rake), math.sin(rake)))
            a = Vector((sx + out * 0.13, SEAT_Y + 0.18 + 0.94 * SEAT_H * math.sin(rake), FLOOR_Z + 0.10 + 0.94 * SEAT_H * math.cos(rake)))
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


# V range of the outer sidewall's lettering band (computed from the full profile)
SIDEWALL_BAND = (tyre_v(0.1275, 0.336), tyre_v(0.121, 0.278))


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
            if outer < 0:
                q = tuple(reversed(q))
                uv = list(reversed(uv))
            face(bm, q, "tyre", uvl, uv)
    # the cover: a polar grid from the centre to the rim flange
    # (r, x, material of the band outward from this ring)
    if wd["cover"] == "slots":
        cov = [(0.0, 0.1315, "badge_cap"), (0.024, 0.1305, "metal"), (0.031, 0.1295, "metal"), (0.0335, 0.1245, "gloss_black"),
               (0.038, 0.1240, "wheel_cover"), (0.094, 0.1240, "wheel_cover"), (0.0985, 0.1285, "wheel_cover"),
               (0.148, 0.1290, "gloss_black"), (0.1515, 0.1225, "wheel_cover"), (0.170, 0.1232, "wheel_cover"),
               (0.222, 0.1255, "wheel_cover"), (0.2345, 0.1268, "gloss_black"), (0.2395, 0.1270, "gloss_black"),
               (0.2425, 0.1165, "rim_light"), (0.2585, 0.1165, "gloss_black"), (0.2615, 0.1265, "gloss_black"),
               (0.2715, 0.1255, "gloss_black"), (0.2745, 0.1215, "gloss_black")]
    elif wd["seg"] >= 24:
        cov = [(0.0, 0.1295, "badge_cap"), (0.031, 0.1290, "wheel_cover"), (0.150, 0.1260, "gloss_black"),
               (0.153, 0.1245, "wheel_cover"), (0.2345, 0.1268, "gloss_black"), (0.2425, 0.1180, "rim_light"),
               (0.2585, 0.1180, "gloss_black"), (0.2745, 0.1215, "gloss_black")]
    else:
        cov = [(0.0, 0.1290, "wheel_cover"), (0.2345, 0.1268, "gloss_black"), (0.2425, 0.1180, "rim_light"),
               (0.2585, 0.1180, "gloss_black"), (0.2745, 0.1215, "gloss_black")]
    slot_band = (0.170, 0.222)
    n_slots = WHEEL_SLOTS[0]
    per = max(1, seg // n_slots)
    slot_len = max(1, int(round(per * WHEEL_SLOTS[1])))

    def slot_seg(i):
        return (i % per) < slot_len

    def is_hole(k, i):
        if wd["cover"] != "slots" or WHEEL_TREAD:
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
            if mm == "badge_cap":
                # the centre cap: UV 0..1 over the flat disc, as seen from outside the wheel
                rc = cov[1][0]
                uvs = [(0.5 + 0.5 * outer * v.co.y / rc, 0.5 + 0.5 * v.co.z / rc) for v in q]
            face(bm, q, mm, uvl, uvs)
    # tread blocks: raised chevrons on the cover's outer band, like a track's links (Rook)
    if WHEEL_TREAD and wd["seg"] >= 24:
        nblk = 16 if wd["cover"] == "slots" else 10
        for j in range(nblk):
            a0 = 2.0 * math.pi * j / nblk
            for half, (ra, rb) in enumerate(((0.168, 0.196), (0.198, 0.226))):
                sk = 0.06 * (1 if half == 0 else -1)
                pts = []
                for (r, da) in ((ra, -0.11 + sk), (ra, 0.11 + sk), (rb, 0.11 - sk), (rb, -0.11 - sk)):
                    a = a0 + da
                    pts.append((r * math.cos(a), r * math.sin(a)))
                lo = [bm.verts.new((0.1235 * outer, y, z)) for y, z in pts]
                hi = [bm.verts.new((0.1345 * outer, y * 0.985, z * 0.985)) for y, z in pts]
                bc = sum((v.co for v in lo + hi), Vector()) / 8.0
                for q in [(lo[i], lo[(i + 1) % 4], hi[(i + 1) % 4], hi[i]) for i in range(4)] + [tuple(hi)]:
                    f = face(bm, q, "wheel_cover", uvl, [(0.5, 0.5)] * len(q))
                    if f is not None:
                        f.normal_update()
                        if f.normal.dot(f.calc_center_median() - bc) < 0:
                            f.normal_flip()
    # slot walls (the cover is 8 mm thick)
    if wd["cover"] == "slots" and not WHEEL_TREAD:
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
        disc = [(0.030, 0.124, "metal"), (0.030, 0.206, "vent"), (0.066, 0.206, "metal"), (0.066, 0.124, "trim"),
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
                    mm = "trim" if i % 2 == 0 else "metal"
                q = (dv[k][i], dv[k][i2], dv[k + 1][i2], dv[k + 1][i])
                if outer < 0:
                    q = tuple(reversed(q))
                r0 = disc[k][1]
                uvs = [((i + (1 if v in (dv[k][i2], dv[k + 1][i2]) else 0)) / seg * 12.0,
                        disc[k + (1 if v in (dv[k + 1][i], dv[k + 1][i2]) else 0)][1] * 4.0) for v in q]
                face(bm, q, mm, uvl, uvs)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-6)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges[:], dist=1e-7)
    kr, kw = WHEEL_R / 0.36, WHEEL_W / 0.26      # the wheel is drawn at Blade's size, then scaled
    for v in bm.verts:
        v.co = Vector((v.co.x * kw, v.co.y * kr, v.co.z * kr))
    bm.normal_update()
    o = new_object(name, bm)
    o.location = (cx, cy, WHEEL_R)
    return o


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
    """R: ambient occlusion per vertex (every part occludes every other), G: one minus dust."""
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
            dust = smoothstep(DUST_Z[0], DUST_Z[1], p.z) * 0.85
            if is_cabin or (o.name == "body" and TUB_Y0 - 0.02 < p.y < TUB_Y1 + 0.02 and abs(p.x) < canopy_w(p.y) + 0.01 and p.z > 0.2):
                dust = 0.0     # the cabin and its tub stay clean
            elif is_wheel:
                r = (v.co.y ** 2 + v.co.z ** 2) ** 0.5 * 0.36 / WHEEL_R
                dust = 0.35 + 0.5 * smoothstep(0.20, 0.34, r)
            elif o.name.startswith("pad_"):
                dust = 0.25 + 0.45 * smoothstep(0.10, -0.05, v.co.z)
            ca.data[i].color = (ao, 1.0 - dust, ao, 1.0)
    scene.render.bake.target = "IMAGE_TEXTURES"


def bake_body_ao(body, occluders, size, path):
    cycles_setup(64)
    img = bpy.data.images.new("%s_ao_%d" % (ID, size), size, size, alpha=False, float_buffer=True)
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


def build_ring_pad(name, cx, cy):
    """An open ring pad (PAD_STYLE "ring"): a flat ring of rounded section round an open
    centre, a lit white lip on its inner wall, a teal emitter band under it and a satin
    cap band on top; three thin spokes hold a small emitter hub in the middle."""
    lvl = LEVEL if isinstance(LEVEL, int) else 0
    seg = max(16, D["wheel"]["seg"])
    r0, h = PAD_R, PAD_H
    ri = r0 * 0.66                     # inner radius of the ring
    bm = bmesh.new()
    uvl = uv_layer(bm)
    rf = 0.018 if lvl <= 1 else 0.0
    # the closed section, round the ring: (radius, height, material of the band to the next point)
    # dark: cover metal outside, satin on top, gloss black inside; only a thin lit lip
    sec = [(ri + 0.010, 0.000, "gloss_black"), (r0 * 0.80, 0.000, "hover_glow"), (r0 * 0.93, 0.000, "gloss_black"),
           (r0 - rf, 0.004, "wheel_cover"), (r0, 0.004 + rf, "wheel_cover"), (r0, h * 0.55, "wheel_cover"),
           (r0 - 0.004, h * 0.70, "wheel_cover"), (r0 - rf - 0.006, h, "satin"), (ri + 0.020, h, "satin"),
           (ri, h - 0.010, "rim_light"), (ri - 0.003, h - 0.022, "gloss_black"), (ri - 0.004, h * 0.55, "gloss_black"),
           (ri, 0.012, "gloss_black")]
    if rf == 0.0:
        del sec[3]
    _lathe(bm, uvl, Vector((0, 0, 0)), Vector((0, 0, -1)), Vector((1, 0, 0)), Vector((0, 1, 0)),
           [(r, z, m) for r, z, m in sec], seg, loop=True)
    if lvl <= 2:
        # spokes and the hub (an emitter cone pointing down)
        for j in range(3):
            a = 2.0 * math.pi * (j + 0.25) / 3
            d = Vector((math.cos(a), math.sin(a), 0.0))
            tube(bm, [d * 0.055 + Vector((0, 0, h * 0.45)), d * (ri + 0.006) + Vector((0, 0, h * 0.45))],
                 0.011, 6 if lvl <= 1 else 4, "satin", uvl)
        _lathe(bm, uvl, Vector((0, 0, 0)), Vector((0, 0, -1)), Vector((1, 0, 0)), Vector((0, 1, 0)),
               [(0.004, h * 0.75, "metal"), (0.060, h * 0.62, "satin"), (0.064, h * 0.30, "gloss_black"),
                (0.050, 0.020, "hover_glow"), (0.0, 0.012, "hover_glow")], 12 if lvl <= 1 else 8)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.normal_update()
    o = new_object(name, bm)
    o.location = (cx, cy, PAD_Z)
    return o


def build_pad(name, cx, cy):
    """A hover pod round its pad face (the node's origin, at the hull underside's height):
    a squat round shell, a white ring light round its lower lip, and underneath the
    lift emitter: a recessed dish of teal rings between dark vanes."""
    if PAD_STYLE == "ring":
        return build_ring_pad(name, cx, cy)
    wd = D["wheel"]
    seg = max(16, wd["seg"])
    r0 = PAD_R
    h = PAD_H
    bm = bmesh.new()
    uvl = uv_layer(bm)
    # outer shell profile (r, z) from the top centre down to the lip, then into the dish
    lvl = LEVEL if isinstance(LEVEL, int) else 0
    fine = lvl <= 1
    prof = [(0.0, h, "badge_cap"), (r0 * 0.30, h - 0.001, "wheel_cover"), (r0 * 0.55, h - 0.004, "wheel_cover"), (r0 * 0.80, h - 0.018, "gloss_black"),
            (r0 * 0.83, h - 0.022, "wheel_cover")]
    if fine:
        prof += [(r0 * 0.93, h - 0.045, "wheel_cover"), (r0 * 0.985, h - 0.085, "paint"), (r0, h - 0.13, "paint"),
                 (r0 * 0.995, 0.085, "gloss_black"), (r0 * 0.99, 0.078, "paint")]
    else:
        prof += [(r0 * 0.97, h - 0.06, "paint"), (r0, h - 0.13, "paint"), (r0 * 0.99, 0.08, "paint")]
    prof += [(r0 * 0.98, 0.050, "gloss_black"), (r0 * 0.985, 0.046, "rim_light"), (r0 * 0.94, 0.018, "rim_light"),
             (r0 * 0.92, 0.010, "gloss_black"), (r0 * 0.88, 0.004, "gloss_black"), (r0 * 0.86, 0.016, "trim")]
    # the emitter dish: rings of teal glow and dark between, sunk into the pod
    rings = [0.80, 0.70, 0.62, 0.50, 0.42, 0.30, 0.22] if fine else ([0.70, 0.55, 0.40, 0.25] if lvl <= 2 else [0.55, 0.30])
    z = 0.030
    for i, rr in enumerate(rings):
        prof.append((r0 * rr, z + (0.004 if i % 2 else 0.0), "hover_glow" if i % 2 == 0 else "gloss_black"))
    prof.append((0.0, z + 0.012, "metal"))
    n = len(prof)
    vs = []
    for k, (r, zz, _) in enumerate(prof):
        if r == 0.0:
            vs.append([bm.verts.new((0.0, 0.0, zz))] * seg)
            continue
        vs.append([bm.verts.new((r * math.cos(2 * math.pi * i / seg), r * math.sin(2 * math.pi * i / seg), zz)) for i in range(seg)])
    for k in range(n - 1):
        m = prof[k][2]
        for i in range(seg):
            i2 = (i + 1) % seg
            if prof[k][0] == 0.0:
                q = (vs[k][0], vs[k + 1][i2], vs[k + 1][i])
            elif prof[k + 1][0] == 0.0:
                q = (vs[k][i], vs[k][i2], vs[k + 1][0])
            else:
                q = (vs[k][i], vs[k][i2], vs[k + 1][i2], vs[k + 1][i])
            uvs = [(0.5 + 0.5 * v.co.x / 0.4, 0.5 + 0.5 * v.co.y / 0.4) for v in q]
            if m == "badge_cap":
                rc = r0 * 0.30      # the cap on top of the pod: UV 0..1, nose up, as seen from above
                uvs = [(0.5 - 0.5 * v.co.x / rc, 0.5 - 0.5 * v.co.y / rc) for v in q]
            face(bm, q, m, uvl, uvs)
    # vanes across the dish (a cross of four) on the finer levels
    if lvl <= 2:
        nv = 6 if fine else 4
        for j in range(nv):
            a = math.pi * j / nv
            c = Vector((0.0, 0.0, 0.022))
            L = r0 * 1.62
            tmp = bmesh.new()
            bmesh.ops.create_cube(tmp, size=1.0)
            for v in tmp.verts:
                v.co = Vector((v.co.x * L, v.co.y * 0.007, v.co.z * 0.016))
                v.co = rot_z(a) @ v.co + c
            _append(bm, tmp, "satin", uvl)
            tmp.free()
    # a small sensor lens facing outward on the shell, and the pod's tie down ring on top
    if fine:
        out = 1.0 if cx > 0 else -1.0
        tube(bm, [(out * (r0 - 0.004), 0.0, h * 0.55), (out * (r0 + 0.006), 0.0, h * 0.55)], 0.016, 10, "lens", uvl)
        tube(bm, [(r0 * 0.45 * math.cos(2 * math.pi * i / 24), r0 * 0.45 * math.sin(2 * math.pi * i / 24), h - 0.002)
                  for i in range(24)], 0.004, 5, "satin", uvl, closed_path=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.normal_update()
    o = new_object(name, bm)
    o.location = (cx, cy, PAD_Z)
    return o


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
    if SPLITTER:
        extra.append(build_splitter())
    if DIFFUSER:
        extra.append(build_diffuser())
    if D["extras"] >= 0 and not HOVER:
        extra.append(build_underbody())
    for fn in EXTRA_PARTS:
        extra.append(fn(body))
    keep_uv = []
    if D["extras"] >= 0:
        keep_uv = [build_lamps(body), build_badges(body)]
    smooth(body, 45.0)
    for e in extra:
        if e is not None:
            smooth(e, 40.0)
            for luv in e.data.uv_layers[0].data:
                luv.uv = (0.995, 0.995)
    for e in keep_uv:
        if e is not None:
            smooth(e, 30.0)
            extra.append(e)
    body = join([body] + extra, "body")
    for a in ("groove",):
        if a in body.data.attributes:
            body.data.attributes.remove(body.data.attributes[a])
    parts = [body, build_canopy()]
    if D["cabin"] is not None:
        cab = build_cabin()
        smooth(cab, 40.0)
        parts.append(cab)
    if HOVER:
        parts += [
            build_pad("pad_fl", TRACK_X, -AXLE_Y),
            build_pad("pad_fr", -TRACK_X, -AXLE_Y),
            build_pad("pad_rl", TRACK_X, AXLE_Y),
            build_pad("pad_rr", -TRACK_X, AXLE_Y),
        ]
    else:
        parts += [
            build_wheel("wheel_fl", TRACK_X, -AXLE_Y),
            build_wheel("wheel_fr", -TRACK_X, -AXLE_Y),
            build_wheel("wheel_rl", TRACK_X, AXLE_Y),
            build_wheel("wheel_rr", -TRACK_X, AXLE_Y),
        ]
    for o in parts[-4:]:
        smooth(o, 35.0)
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
    w = 0.0016
    for g in GAPS:
        if g["kind"] == "st":
            rows = np.where(np.abs(yv - g["y"]) < 4 * w)[0]
            for r in rows:
                sa, sb = resolve_at(g["a"], g["y"]), resolve_at(g["b"], g["y"])
                lo, hi = min(sa, sb), max(sa, sb)
                cols = np.where((spar >= lo) & (spar <= hi + 0.002))[0]
                prof = np.exp(-((yv[r] - g["y"]) / w) ** 2)
                H[r, cols] = np.minimum(H[r, cols], -0.0012 * prof)
                G[r, cols] = np.maximum(G[r, cols], prof)
        else:
            s0 = resolve_at(g["at"])
            cols = np.where(np.abs((spar - s0) * S_TOTAL) < 4 * w)[0]
            rows = np.where((yv >= g["y0"] - 0.002) & (yv <= g["y1"] + 0.002))[0]
            prof = np.exp(-(((spar[cols] - s0) * S_TOTAL) / w) ** 2)
            H[np.ix_(rows, cols)] = np.minimum(H[np.ix_(rows, cols)], -0.0012 * prof[None, :])
            G[np.ix_(rows, cols)] = np.maximum(G[np.ix_(rows, cols)], prof[None, :])
    # tow point covers (front and rear, both sides share the map): round shut lines
    for ty, ts_ in ((TOW_Y[0], canon_s("lower", 0.60)), (TOW_Y[1], canon_s("lower", 0.58))):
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
    dust = np.clip((MAP_DUST_Z[0] - zmap) / MAP_DUST_Z[1], 0, 1) ** 1.3 * 0.8
    for ay in (-AXLE_Y, AXLE_Y):
        behind = np.exp(-((yv - (ay + 0.55)) / 0.35) ** 2)[:, None] * np.clip((MAP_DUST_Z[0] + 0.16 - zmap) / 0.4, 0, 1)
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
        save_png(os.path.join(OUT_DIR, "%s_normal_%s.png" % (ID, tag)), n2 * 0.5 + 0.5, "RGB")
        save_png(os.path.join(OUT_DIR, "%s_rough_metal_%s.png" % (ID, tag)), down(rm), "RGB")
        if ao is not None:
            save_png(os.path.join(OUT_DIR, "%s_ao_%s.png" % (ID, tag)), down(ao)[:, :, None].repeat(3, -1), "BW")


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


def _derive():
    """Recomputes everything that follows from the settings."""
    global Y_NOSE, Y_TAIL, SPAN_LEN, S_TOTAL, SPAN0, DETAIL, D, OUT_DIR, SOURCE_BLEND, FILES
    Y_NOSE = -LENGTH / 2.0
    Y_TAIL = LENGTH / 2.0
    _DENSE.clear()
    SPAN_LEN = _span_lengths()
    S_TOTAL = sum(SPAN_LEN.values())
    SPAN0 = {}
    acc = 0.0
    for k in KINDS:
        SPAN0[k] = acc / S_TOTAL
        acc += SPAN_LEN[k]
    DETAIL = make_detail()
    D = DETAIL[0]
    OUT_DIR = os.path.join(U, "games", "unleashed", "models", ID)
    SOURCE_BLEND = os.path.join(HERE, "%s_source.blend" % ID)
    if os.environ.get("CARKIT_OUT"):
        # a trial build (regression checks of the kit): everything goes to that folder instead
        OUT_DIR = os.path.join(os.environ["CARKIT_OUT"], ID)
        SOURCE_BLEND = os.path.join(OUT_DIR, "%s_source.blend" % ID)
    FILES = {0: "%s_lod0.glb" % ID, 1: "%s_lod1.glb" % ID, 2: "%s_lod2.glb" % ID, 3: "%s_lod3.glb" % ID,
             "t150": "%s_150k.glb" % ID, "t250": "%s_250k.glb" % ID, "t400": "%s_400k.glb" % ID}


PAD_Z = 0.55             # hover pads: height of the pad face (the car origin in the game)
LOOK = None              # dict: when set, main() writes the car's look file (cars/<id>.json) from LOD0 and the
#                          per car badge cell materials (Blade, Pip, Bruiser and Skiff keep their own files)

_SLOT_FILES = {"tyre": "tyre.tres", "satin": "satin.tres", "gloss_black": "gloss_black.tres", "metal": "metal.tres",
               "lens": "lens.tres", "reflector": "reflector.tres", "interior": "interior.tres", "stitch": "stitch.tres",
               "screen": "screen.tres", "frit": "frit.tres", "hover_glow": "hover_glow.tres", "lights_on": "lights_on.tres",
               "brake": "brake.tres", "reverse": "reverse.tres", "indicator": "indicator.tres", "badge_emblem": "badge.tres",
               "badge_wordmark": "badge.tres", "badge_model": "badge.tres", "badge_cap": "badge.tres",
               "badge_plate": "badge_plate.tres"}


def _cell_material(path, name, uv, plate, aspect, flip_u):
    """One badge spot's material: an atlas cell (as art_src/cars/badges/make_badges.py writes them)."""
    if plate:
        params = [("ink_colour", "Color(0.012, 0.012, 0.014, 1)"), ("panel_on", "1.0"), ("ink_metallic", "0.0"), ("ink_roughness", "0.4")]
    else:
        params = [("ink_colour", "Color(0.86, 0.86, 0.87, 1)"), ("panel_on", "0.0"), ("ink_metallic", "1.0"), ("ink_roughness", "0.12")]
    params += [("cell_rect", "Vector4(%s, %s, %s, %s)" % tuple(uv)), ("use_vertex_ink", "false"), ("fill_background", "true"),
               ("atlas", 'ExtResource("2")'), ("spot_aspect", "%.3f" % aspect), ("flip_u", "true" if flip_u else "false")]
    lines = ['[gd_resource type="ShaderMaterial" load_steps=3 format=3]', '',
             '[ext_resource type="Shader" path="res://games/unleashed/materials/car/badge.gdshader" id="1"]',
             '[ext_resource type="Texture2D" path="res://games/unleashed/materials/car/badges.png" id="2"]', '',
             '[resource]', 'resource_name = "badge_%s"' % name, 'shader = ExtResource("1")']
    lines += ["shader_parameter/%s = %s" % kv for kv in params]
    with open(path, "w") as f:
        f.write("\n".join(lines) + "\n")


def write_look(parts):
    """cars/<ID>.json from LOD0's parts and LOOK (paints, light notes, maker), in the
    form the loader reads (as cars/bruiser.json and cars/skiff.json)."""
    import json
    G = os.path.join(U, "games", "unleashed")
    lo = Vector((1e9,) * 3)
    hi = Vector((-1e9,) * 3)
    used = set()
    for o in parts:
        for c in o.bound_box:
            w = o.matrix_world @ Vector(c)
            lo = Vector(map(min, lo, w))
            hi = Vector(map(max, hi, w))
        for pl in o.data.polygons:
            used.add(o.material_slots[pl.material_index].material.name if o.material_slots else "paint")
    size = hi - lo
    res = "res://games/unleashed/models/%s/" % ID
    slots = [n for n in SLOT_ORDER if n in used or n in SLOT_ORDER[:7]]
    cells = json.load(open(os.path.join(G, "cars", "badges.json")))["cells"]
    maker = LOOK["maker"]
    fr = Frame(Y_NOSE + 0.05)
    look = {
        "format": 1,
        "note": "Look data only for %s: models per level of detail, texture sets, material slots, paints, node names. "
                "Stats live in roster/cars.json. Read by cars/car_look.gd. Built by art_src/cars/make_%s.py on "
                "art_src/cars/carkit.py (written by its LOOK setting). %s" % (LOOK["name"], ID, LOOK.get("note", "")),
        "id": ID,
        "lods": [res + FILES[k] for k in (0, 1, 2, 3)],
        "lod_triangles": [TARGETS[k] for k in (0, 1, 2, 3)],
        "detail_note": "Detail steps: -3 photo_400k, -2 race_250k, -1 race_150k, 0..3 the lods. 'camera' is the camera car per tier, "
                       "'garage' the garage and photo car per tier (DESIGN.md section 10). Near cars use one step lower than the "
                       "camera car, far cars the last lod. A top model that is not installed falls back to LOD0.",
        "detail": {"camera": {"low": 2, "medium": 1, "high": 0, "ultra": -1, "apex": -2},
                   "garage": {"low": 1, "medium": 1, "high": -1, "ultra": -1, "apex": -3}},
    }
    for kind, stem in (("occlusion", "ao"), ("normal", "normal"), ("rough_metal", "rough_metal")):
        look[kind] = {"desktop": res + "%s_%s_2048.png" % (ID, stem), "phone": res + "%s_%s_512.png" % (ID, stem),
                      "top": res + "%s_%s_4096.png" % (ID, stem)}
    look["texture_sets"] = {"low": "phone", "medium": "phone", "high": "desktop", "ultra": "top", "apex": "top"}
    look["default_paint"] = LOOK["paints"][0]
    look["paints"] = LOOK["paints"]
    look["length_m"] = LOOK.get("length_m", LENGTH)
    # a part that reaches past the body (a needle tail, say) makes the model longer than LENGTH
    look["model_length"] = LENGTH if abs(size.y - LENGTH) < 0.1 else round(size.y, 3)
    look["model_dimensions"] = [round(size.x, 3), round(size.z, 3), round(size.y, 3)]
    if not HOVER:
        look["model_wheel_radius"] = WHEEL_R
    look["model_light_mount"] = [0.0, round(fr.K.y + (fr.zs - fr.K.y) * 0.17, 3), round(-Y_NOSE - 0.05, 3)]
    look["lights"] = LOOK["lights"]
    look["nodes"] = {"body": "body", "canopy": "canopy", "cabin": "cabin",
                     "wheels": [] if HOVER else ["wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"]}
    if HOVER:
        look["nodes"]["pads"] = ["pad_fl", "pad_fr", "pad_rl", "pad_rr"]
    look["slots"] = slots
    look["slot_files"] = {k: v for k, v in _SLOT_FILES.items() if k in slots}
    if HOVER:
        look["drive_type"] = "hover"
        look["pad_face_height"] = PAD_Z
        look["pad_mounts"] = [TRACK_X, AXLE_Y]
    # badge spots: the maker's emblem on the nose, wordmark and model mark on the tail, the plate
    b = {"note": "Badge spots: each is its own material slot whose faces carry UV 0..1 over the spot (u to the viewer's right, "
                 "v up as seen from outside); the loader gives each spot slot its atlas cell material. Present on LOD0 to LOD2; "
                 "the far LOD3 has none."}
    cell_dir = os.path.join(G, "materials", "car", "badge_cells")
    spots = {bd["slot"]: bd for bd in BADGES}
    rows = [("emblem", "badge_emblem", "emblem_" + maker, "raised plinth on the nose, centred above the light blade", False),
            ("wordmark", "badge_wordmark", "word_" + maker, "tail, centred", True),
            ("model_name", "badge_model", "model_" + ID, "tail, centred under or beside the wordmark", True)]
    for key, slot, cell, where, flip in rows:
        bd = spots.get(slot)
        if bd is None or slot not in slots:
            continue
        asp = bd["hu"] / bd["hv"]
        _cell_material(os.path.join(cell_dir, "%s_%s.tres" % (ID, key)), cell, cells[cell]["uv"], False, asp, flip)
        b[key] = {"slot": slot, "mesh": "body", "where": where, "cell": cell, "material": "badge_cells/%s_%s.tres" % (ID, key),
                  "spot": {"aspect": round(asp, 3), "flip_u": flip}}
    if PLATE and "badge_plate" in slots:
        asp = PLATE["hu"] / PLATE["hv"]
        _cell_material(os.path.join(cell_dir, "%s_plate.tres" % ID), "plate", cells["plate"]["uv"], True, asp, True)
        b["plate"] = {"slot": "badge_plate", "mesh": "body", "where": "licence plate recess low on the tail (left blank: no lettering)",
                      "cell": "plate", "material": "badge_cells/%s_plate.tres" % ID, "spot": {"aspect": round(asp, 3), "flip_u": True}}
    if "badge_cap" in slots:
        b["pod_caps" if HOVER else "wheel_caps"] = {
            "slot": "badge_cap", "mesh": "pad_fl, pad_fr, pad_rl, pad_rr (top cap)" if HOVER else
            "wheel_fl, wheel_fr, wheel_rl, wheel_rr (centre cap, LOD0 to LOD2)", "where": "flat disc",
            "cell": "emblem_" + maker, "material": "badge_cells/emblem_%s.tres" % maker}
    b["atlas"] = "res://games/unleashed/materials/car/badges.png"
    b["atlas_data"] = "res://games/unleashed/cars/badges.json"
    b["cells"] = {v["slot"]: v["cell"] for k, v in b.items() if isinstance(v, dict) and "slot" in v}
    b["maker"] = maker
    b["maker_note"] = "Invented marque set (cars/badges.json, art_src/cars/badges): this car's maker, its emblem, wordmark and model mark."
    look["badges"] = b
    look["lamps"] = {
        "note": "Lamp units behind a clear outer lens (slot glass). The game drives the slots by name.",
        "lights_on": LOOK.get("head_note", "head unit emitters and guide line (white)"),
        "brake": LOOK.get("brake_note", "tail unit light guides (ember)"),
        "reverse": "tail unit inner lamp (white, off by default)",
        "indicator": "turn elements at the outer end of every unit (ember amber, off by default)",
        "running": "blade_light (nose blade) and tail_light (tail slit) stay the always on signature lights"}
    path = os.path.join(G, "cars", "%s.json" % ID)
    if os.environ.get("CARKIT_OUT"):
        path = os.path.join(OUT_DIR, "%s.json" % ID)
    with open(path, "w") as f:
        json.dump(look, f, indent=1)
    log("wrote", path, "size", look["model_dimensions"])


def setup(**cfg):
    """Sets a car's numbers (any module level name above) and derives the rest."""
    g = globals()
    for k, v in cfg.items():
        if k not in g:
            raise KeyError("carkit has no setting " + k)
        g[k] = v
    if "SEAT_Y" not in cfg:
        g["SEAT_Y"] = 0.30 + g["CABIN_DY"]
    if "FLOOR_Z" not in cfg:
        g["FLOOR_Z"] = 0.25 + g["CABIN_DZ"]
    _derive()


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    counts = {}
    ao_exr = os.path.join(HERE, "_%s_ao_tmp.exr" % ID)
    order = [l for l in ["t400", "t250", "t150", 0, 1, 2, 3] if l in LEVELS]
    for level in order:
        parts = build(level)
        n = tri_count(parts)
        counts[level] = n
        log("LEVEL %s TRIS %d (target %d)" % (level, n, TARGETS[level]), {o.name: tri_count([o]) for o in parts})
        if BAKE:
            bake_vertex_ao(parts)
            log("vertex occlusion baked")
        if level == 0 and BAKE and TEXTURES:
            # the body map is baked on LOD0 here (Blade bakes it on its 400 k model); same UV layout
            body = next(o for o in parts if o.name == "body")
            bake_body_ao(body, parts, 2048, ao_exr)
            log("body occlusion baked")
        if level == 0:
            if LOOK:
                write_look(parts)
            bpy.ops.wm.save_as_mainfile(filepath=SOURCE_BLEND)
        export_glb(parts, os.path.join(OUT_DIR, FILES[level]))
        log("exported", FILES[level], os.path.getsize(os.path.join(OUT_DIR, FILES[level])))
    if TEXTURES:
        body_maps(ao_exr if os.path.exists(ao_exr) else None)
        if os.path.exists(ao_exr):
            os.remove(ao_exr)
    log("TRIS", counts)
