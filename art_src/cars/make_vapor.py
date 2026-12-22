"""Builds Vapor, the top speed car of Unleashed (roster: rare, wheels), from code.

Run: blender -b -P make_vapor.py -- [--no-bake] [--only 0,1,2,3] [--no-textures]
Writes games/unleashed/models/vapor/ (four levels and three texture sets) and
art_src/cars/vapor_source.blend. The generator is carkit.py; this file gives
Vapor's numbers, its rear wheel spats and its needle tail.

Design (DESIGN.md 4A: "long dart with faired rear wheels and a needle tail"):
long, low and narrow in front: a pointed nose, a long bonnet, a small glass
set well back, the body widest over the rear wheels and then drawing in hard
to a short tapering tail from which a needle runs on past the body. The rear
wheels are covered by spats (smooth panels flush with the flank, a lit white
lower edge, the bottom of the tyre just showing under them), so from the side
the car is one unbroken dart. The ember slit runs across the tapering tail and
on along the top of the needle as a thin ember line. Two white sill seams
(Rare). About 4.95 m at model scale including the needle, shown at 4.65 m.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bmesh  # noqa: E402
from mathutils import Vector  # noqa: E402

import carkit as K  # noqa: E402

C = K.Curve
L = 4.70
H = L / 2
NEEDLE = 0.27          # how far the needle runs past the body


def lv():
    return K.LEVEL if isinstance(K.LEVEL, int) else 0


def spat_lights(body):
    """The rear wheels run faired inside the body (no rear arches): a white lit line
    along the bottom edge of each spat panel, the panel itself drawn by its shut lines."""
    level = lv()
    if level >= 3:
        return None
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    n = {0: 24, 1: 12, 2: 6}[level]
    y0, y1 = K.AXLE_Y - K.ARCH_R - 0.02, K.AXLE_Y + K.ARCH_R + 0.02
    z = 0.20
    for sx in (1, -1):
        pts = []
        for i in range(n):
            y = y0 + (y1 - y0) * i / (n - 1)
            x = (K.side_x(y, z) or 0.95) + 0.002
            pts.append((sx * x, y, z))
        K.tube(bm, pts, 0.0055, 5, "rim_light", uvl)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return K.new_object("spat_lights", bm)


def needle(body):
    """The needle: a tapering spike from the tail's centre on past the body, an ember line along its top."""
    level = lv()
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    n = {0: 16, 1: 9, 2: 6, 3: 4}[level]
    sides = {0: 14, 1: 10, 2: 6, 3: 5}[level]
    zc = K.Z_CREASE(H) + 0.035
    y0, y1 = H - 0.35, H + NEEDLE
    pts, rad = [], []
    for i in range(n):
        t = i / (n - 1)
        pts.append((0.0, y0 + (y1 - y0) * t, zc + 0.012 * t))
        rad.append(0.050 * (1 - t) ** 0.85 + 0.003)
    K.tube(bm, pts, rad, sides, "paint", uvl)
    if level <= 2:
        line = [(0.0, p[1], p[2] + r * 0.96) for p, r in zip(pts, rad)][2:-1]
        K.tube(bm, line, 0.0042, 4, "tail_light", uvl)
        # a satin collar where the needle leaves the tail
        K.tube(bm, [(0.0, H - 0.03, zc), (0.0, H + 0.015, zc)], 0.050, sides, "satin", uvl)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return K.new_object("needle", bm)


def greenhouse(body):
    """A painted roof over the glass with black trims, A pillars along the screen's sides
    and long rear quarters running into the tail, so the glass reads as screen, side
    windows and a small rear window."""
    level = lv()
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    nu = {0: 18, 1: 9, 2: 5, 3: 3}[level]
    nv = {0: 10, 1: 6, 2: 4, 3: 2}[level]
    K.plate(bm, uvl, K.glass_surf(1.0), -0.18, 0.86, -0.70, 0.70, off=0.014, mat="paint", edge="gloss_black",
            nu=nu, nv=nv, ch=0.012)
    for sx in (1, -1):
        surf = K.glass_surf(sx)
        for y0, y1, n in ((-0.74, -0.18, 7), (0.86, 1.56, 7)):
            K.plate(bm, uvl, surf, y0, y1, 0.72, 1.0, off=0.010, mat="paint", edge="gloss_black",
                    nu=max(2, n if level <= 1 else 3), nv=max(2, nv // 2), ch=0.009)
    return K.new_object("greenhouse", bm)


def sill_blades(body):
    """A gloss black sill blade along each side between the front arch and the spat."""
    level = lv()
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    for sx in (1, -1):
        K.plate(bm, uvl, K.flank_surf(sx), -K.AXLE_Y + K.ARCH_R + 0.05, 0.92, 0.15, 0.24, off=0.014,
                mat="gloss_black", edge="gloss_black", nu={0: 14, 1: 7, 2: 4, 3: 2}[level], nv=2, ch=0.008)
    return K.new_object("sill_blades", bm)


K.setup(
    ID="vapor",
    LENGTH=L,
    AXLE_Y=1.60, WHEEL_R=0.375, WHEEL_W=0.27, TRACK_X=0.82, ARCH_R=0.43, ARCH_X=1.12, ARCH_REAR=False,
    NOSE_ROUND=0.62, TAIL_ROUND=0.45,
    NOSE_SHEAR=(0.75, 0.24), TAIL_SHEAR=(0.30, 0.02),
    DETAIL_OVERRIDE={0: {"stations": 140}, 1: {"stations": 66, "wheel": {"seg": 35}}, 2: {"stations": 48}},
    # long and low: a pointed nose, a long bonnet, widest over the rear wheels
    Z_BOTTOM=C([(-H, 0.22), (-2.0, 0.15), (-1.3, 0.12), (1.2, 0.12), (1.95, 0.17), (H, 0.30)]),
    Z_CREASE=C([(-H, 0.36), (-1.0, 0.44), (1.0, 0.53), (H, 0.58)]),
    Z_SHOULDER=C([(-H, 0.46), (-2.0, 0.58), (-1.55, 0.69), (-1.1, 0.70), (-0.4, 0.72), (0.6, 0.80), (1.5, 0.86),
                  (2.0, 0.82), (H, 0.74)]),
    Z_TOP=C([(-H, 0.44), (-2.0, 0.555), (-1.55, 0.645), (-1.0, 0.655), (-0.5, 0.66), (0.9, 0.70), (1.55, 0.80),
             (2.0, 0.80), (H, 0.74)]),
    HALF_W=C([(-H, 0.70), (-2.0, 0.80), (-1.5, 0.87), (-0.8, 0.88), (0.0, 0.90), (0.9, 0.96), (1.5, 0.99),
              (1.95, 0.92), (H, 0.70)]),
    TUMBLE=C([(-H, 0.12), (0.0, 0.16), (1.5, 0.15), (H, 0.10)]),
    UNDER=C([(-H, 0.07), (1.3, 0.04), (H, 0.06)]),
    SHOULDER_FILLET=0.10, BOTTOM_FILLET=0.05, TOP_P=2.2, UPPER_BULGE=0.016,
    LOWER_ALL=[0.0, 0.18, 0.30, 0.395, 0.40, 0.52, 0.525, 0.56, 0.60, 0.70, 0.85, 1.0],
    LOWER_KEY=[0.0, 0.395, 0.40, 0.52, 0.525, 0.56, 0.60, 0.70, 1.0],
    SEAMS=[dict(kind="lower", rows=(0.56, 0.60), y0=-1.0, y1=0.98, mat="blade_light")],
    GAPS=[
        dict(kind="st", y=-0.82, a=("top", 0.0), b=("upper", 0.88)),
        dict(kind="row", at=("upper", 0.88), y0=-2.55, y1=-0.82),
        dict(kind="st", y=-0.58, a=("outline", 0.0), b=("lower", 0.64)),
        dict(kind="st", y=0.82, a=("outline", 0.0), b=("lower", 0.64)),
        dict(kind="row", at=("lower", 0.64), y0=-0.58, y1=0.82),
        # the rear wheel spat: a panel over each faired rear wheel
        dict(kind="st", y=1.10, a=("upper", 0.55), b=("lower", 0.92)),
        dict(kind="st", y=2.10, a=("upper", 0.55), b=("lower", 0.92)),
        dict(kind="row", at=("upper", 0.55), y0=1.10, y1=2.10),
        dict(kind="st", y=1.70, a=("top", 0.0), b=("top", 0.80)),
        dict(kind="st", y=2.05, a=("top", 0.0), b=("top", 0.80)),
        dict(kind="row", at=("top", 0.80), y0=1.70, y1=2.05),
    ],
    # glass: small and set well back, a teardrop into the tail deck
    CAN_Y0=-0.78, CAN_Y1=1.62, CAN_RF=0.42, CAN_RR=0.55,
    CAN_WMID=C([(-0.78, 0.56), (-0.40, 0.65), (0.10, 0.68), (0.70, 0.64), (1.20, 0.50), (1.62, 0.34)]),
    CAN_CROWN=C([(-0.78, 0.70), (-0.52, 0.86), (-0.20, 0.99), (0.20, 1.05), (0.60, 1.045), (1.0, 0.99),
                 (1.35, 0.92), (1.62, 0.84)]),
    CAN_P=2.8,
    TUB_Y0=-0.62, TUB_Y1=1.10,
    TUB_FLOOR=C([(-0.62, 0.66), (-0.42, 0.44), (-0.22, 0.24), (0.66, 0.24), (0.76, 0.40), (0.86, 0.60), (1.10, 0.68)]),
    CABIN_DY=0.26, CABIN_DZ=-0.01, HOOP_Y=0.92, CABIN_CUT_Z=0.44,
    HOOD_EXIT=dict(centre=(0.0, -1.48, 2.5), axis=(0, 0, -1), udir=(1, 0, 0), hu=0.22, hv=0.07, r=0.025, depth=0.018),
    TAIL_EXITS=[dict(centre=(sx * 0.38, H + 0.6, 0.40), axis=(0, -1, 0), udir=(1, 0, 0), hu=0.10, hv=0.032,
                     r=0.010, depth=0.030) for sx in (1, -1)],
    DIFFUSER_XS=[0.0, 0.18, -0.18, 0.36, -0.36, 0.52, -0.52],
    POD_Y=-0.42, RADAR_Z=0.28, PSENS_X=(-0.42, -0.16, 0.16, 0.42), PSENS_REAR_Z=0.36,
    REFLECTOR=(0.46, 0.38), THIRD_LIGHT_Y=1.68,
    DUST_Z=(0.40, 0.10), MAP_DUST_Z=(0.44, 0.30), TOW_Y=(-H + 0.14, H - 0.10),
    LAMPS=[dict(kind="head", centre=(sx * 0.46, -H - 0.6, 0.41), axis=(0, 1, 0), hu=0.14, hv=0.030, r=0.008,
                depth=0.055, proj=2) for sx in (1, -1)] +
          [dict(kind="tail", centre=(sx * 0.37, H + 0.6, 0.545), axis=(0, -1, 0), hu=0.15, hv=0.030, r=0.008,
                depth=0.045, bar=True) for sx in (1, -1)],
    PLATE=dict(centre=(0.0, H + 0.6, 0.46), axis=(0, -1, 0), hu=0.15, hv=0.040, r=0.007, depth=0.008),
    BADGES=[dict(slot="badge_emblem", centre=(0.0, -H - 0.6, 0.42), axis=(0, 1, 0), hu=0.034, hv=0.014, r=0.007, lift=0.005),
            dict(slot="badge_wordmark", centre=(0.0, H + 0.6, 0.545), axis=(0, -1, 0), hu=0.085, hv=0.011, r=0.003),
            dict(slot="badge_model", centre=(0.0, H + 0.6, 0.517), axis=(0, -1, 0), hu=0.05, hv=0.009, r=0.003)],
    LOOK=dict(name="Vapor (top speed, rare, wheels)", maker="tarne", length_m=4.65,
              paints=["#1f4fa0", "#b9c2c8", "#2b2f36", "#7a2c1d", "#c46a1c", "#e8eaec"],
              lights={"nose": "white light blade across the pointed nose, projector headlamps either side",
                      "tail": "ember slit across the tapering tail, running on as an ember line along the needle",
                      "seams": "two white sill seams (Rare), and a white lit lower edge on each rear spat",
                      "wheels": "white lit rims on the front wheels; the rear wheels are faired"},
              head_note="two projector modules per unit (chrome bowl, dark barrel, lit emitter, domed glass lens) under a lit guide strip",
              brake_note="one round light guide tube per tail unit over a chrome strip",
              note="Shown at 4.65 m including the needle (model metres x 4.65 / model_length)."),
    EXTRA_PARTS=[spat_lights, needle, greenhouse, sill_blades],
)
K.main()
