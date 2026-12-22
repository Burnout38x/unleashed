"""Builds Pip, the tiny nimble car of Unleashed (roster: common, wheels), from code.

Run: blender -b -P make_pip.py -- [--no-bake] [--only 0,1,2,3] [--no-textures]
Writes games/unleashed/models/pip/ (four levels and three texture sets) and
art_src/cars/pip_source.blend. The generator is carkit.py; this file only gives
Pip's numbers and its corner guards.

Design (DESIGN.md 4A: "bubble canopy two seater, short as a hatch, wheel rings
pushed to the corners"): 3.7 m long on a 2.56 m wheelbase, so the wheels sit
right at the corners under round arches; a tall, round bubble of glass for an
upright cabin; a short soft nose with the light blade wrapping its round plan
like a grin; a cut off tail with the ember slit high across it; one hard crease
that runs nearly level round the body; rubber corner guards. Friendly, but it
sits wide on its wheels. About 3.7 x 1.8 x 1.32 m. No grille, no round lamps,
no badge.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bmesh  # noqa: E402
from mathutils import Vector  # noqa: E402

import carkit as K  # noqa: E402

C = K.Curve
L = 3.70
H = L / 2
_GUARD = {}


def corner_guards(body):
    """Rubber guards on the four corners, low on the nose and tail where a small
    car gets nudged: a rounded strip following the body's plan round each corner."""
    from mathutils.bvhtree import BVHTree
    import bpy
    lv = K.LEVEL if isinstance(K.LEVEL, int) else 0
    n = {0: 15, 1: 9, 2: 5, 3: 3}[lv]
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    zc, hh = 0.33, 0.042
    for fwd in (-1.0, 1.0):
        o = Vector((0.0, fwd * 1.30, zc))
        for side in (1.0, -1.0):
            key = (fwd, side)
            if key not in _GUARD:
                dense = []
                for i in range(25):
                    a = math.radians(28.0 + 46.0 * i / 24)
                    d = Vector((side * math.sin(a), fwd * math.cos(a), 0.0))
                    hit = bvh.ray_cast(o + d * 3.0, -d)
                    p = hit[0].copy() if hit[0] is not None else o + d
                    nrm = hit[1].copy() if hit[0] is not None else d
                    nrm.z = 0.0
                    nrm.normalize()
                    dense.append((p, nrm))
                _GUARD[key] = dense
            dense = _GUARD[key]
            path = [dense[round(i * 24 / (n - 1))] for i in range(n)]
            loops = []
            for k, (p, nrm) in enumerate(path):
                t = k / (n - 1)
                taper = math.sin(math.pi * min(1.0, 0.08 + t * 0.84)) ** 0.35
                th = 0.022 * taper
                h2 = hh * (0.6 + 0.4 * taper)
                base = Vector((p.x, p.y, zc))
                loops.append([tuple(base - nrm * 0.004 + Vector((0, 0, h2))), tuple(base + nrm * th + Vector((0, 0, h2 * 0.7))),
                              tuple(base + nrm * th - Vector((0, 0, h2 * 0.7))), tuple(base - nrm * 0.004 - Vector((0, 0, h2)))])
            K.loft(bm, loops, "trim", uvl, closed=True, cap0=True, cap1=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return K.new_object("corner_guards", bm)


K.setup(
    ID="pip",
    LENGTH=L,
    AXLE_Y=1.28, WHEEL_R=0.33, WHEEL_W=0.24, TRACK_X=0.76, ARCH_R=0.383, ARCH_X=1.04,
    NOSE_ROUND=0.42, TAIL_ROUND=0.26,
    NOSE_SHEAR=(0.42, 0.06), TAIL_SHEAR=(0.30, 0.015),
    Z_BOTTOM=C([(-H, 0.27), (-1.6, 0.17), (-1.0, 0.14), (1.0, 0.14), (1.55, 0.18), (H, 0.30)]),
    Z_CREASE=C([(-H, 0.50), (H, 0.55)]),
    Z_SHOULDER=C([(-H, 0.66), (-1.55, 0.755), (-1.28, 0.79), (-0.9, 0.785), (0.0, 0.79), (0.9, 0.81),
                  (1.28, 0.83), (1.6, 0.82), (H, 0.79)]),
    Z_TOP=C([(-H, 0.64), (-1.55, 0.735), (-1.28, 0.77), (-1.05, 0.765), (-0.9, 0.755), (0.0, 0.76),
             (0.9, 0.78), (1.3, 0.81), (1.6, 0.815), (H, 0.79)]),
    HALF_W=C([(-H, 0.80), (-1.55, 0.875), (-1.28, 0.895), (-0.6, 0.87), (0.0, 0.865), (0.6, 0.87),
              (1.28, 0.895), (1.6, 0.88), (H, 0.84)]),
    TUMBLE=C([(-H, 0.15), (0.0, 0.17), (H, 0.15)]),
    UNDER=C([(-H, 0.07), (H, 0.08)]),
    SHOULDER_FILLET=0.12, BOTTOM_FILLET=0.06, TOP_P=2.0, UPPER_BULGE=0.022,
    GAPS=[
        # short bonnet: across in front of the glass, along each side under the shoulder
        dict(kind="st", y=-1.00, a=("top", 0.0), b=("upper", 0.88)),
        dict(kind="row", at=("upper", 0.88), y0=-2.10, y1=-1.00),
        # doors
        dict(kind="st", y=-0.82, a=("outline", 0.0), b=("lower", 0.64)),
        dict(kind="st", y=0.50, a=("outline", 0.0), b=("lower", 0.64)),
        dict(kind="row", at=("lower", 0.64), y0=-0.82, y1=0.50),
        # charge flap behind the right door
        dict(kind="st", y=0.60, a=("upper", 0.88), b=("upper", 0.50)),
        dict(kind="st", y=0.72, a=("upper", 0.88), b=("upper", 0.50)),
        dict(kind="row", at=("upper", 0.88), y0=0.60, y1=0.72),
        dict(kind="row", at=("upper", 0.50), y0=0.60, y1=0.72),
        # tail hatch behind the glass, down over the slit
        dict(kind="st", y=1.30, a=("top", 0.0), b=("upper", 0.88)),
        dict(kind="row", at=("upper", 0.88), y0=1.30, y1=2.10),
    ],
    # canopy: a tall round bubble over an upright cabin
    CAN_Y0=-0.98, CAN_Y1=1.26, CAN_RF=0.46, CAN_RR=0.40,
    CAN_WMID=C([(-0.98, 0.60), (-0.60, 0.705), (0.0, 0.735), (0.60, 0.72), (1.00, 0.645), (1.26, 0.55)]),
    CAN_CROWN=C([(-0.98, 0.80), (-0.76, 1.02), (-0.46, 1.20), (-0.10, 1.29), (0.35, 1.315), (0.80, 1.27),
                 (1.06, 1.13), (1.26, 0.92)]),
    CAN_P=2.4,
    TUB_Y0=-0.90, TUB_Y1=1.18,
    TUB_FLOOR=C([(-0.90, 0.78), (-0.72, 0.50), (-0.56, 0.27), (0.46, 0.27), (0.56, 0.45), (0.66, 0.72), (1.18, 0.78)]),
    SEAT_X=0.285, CABIN_DY=-0.02, CABIN_DZ=0.02, HOOP_Y=0.66, CABIN_CUT_Z=0.47,
    HOOD_EXIT=None,
    TAIL_EXITS=[dict(centre=(sx * 0.42, H + 0.6, 0.40), axis=(0, -1, 0), udir=(1, 0, 0), hu=0.09, hv=0.026,
                     r=0.010, depth=0.022) for sx in (1, -1)],
    DIFFUSER_XS=[0.0, 0.20, -0.20, 0.40, -0.40, 0.54, -0.54],
    POD_Y=-0.80, RADAR_Z=0.30, PSENS_X=(-0.42, -0.15, 0.15, 0.42), PSENS_REAR_Z=0.36,
    REFLECTOR=(0.60, 0.385), THIRD_LIGHT_Y=1.33,
    DUST_Z=(0.40, 0.10), MAP_DUST_Z=(0.44, 0.28), TOW_Y=(-H + 0.10, H - 0.07),
    # lamp units (head: LED emitters, guide, turn element, clear lens; tail: layered guides, reverse, turn)
    LAMPS=[dict(kind="head", centre=(sx * 0.46, -H - 0.6, 0.565), axis=(0, 1, 0), hu=0.12, hv=0.024, r=0.010, depth=0.032)
           for sx in (1, -1)] +
          [dict(kind="tail", centre=(sx * 0.46, H + 0.6, 0.61), axis=(0, -1, 0), hu=0.14, hv=0.03, r=0.010, depth=0.030)
           for sx in (1, -1)],
    PLATE=dict(centre=(0.0, H + 0.6, 0.47), axis=(0, -1, 0), hu=0.21, hv=0.052, r=0.008, depth=0.009),
    # badge spots (UV 0..1 over each face; see the look file's "badges")
    BADGES=[dict(slot="badge_emblem", centre=(0.0, -H - 0.6, 0.6), axis=(0, 1, 0), hu=0.04, hv=0.022, r=0.010, lift=0.006),
            dict(slot="badge_wordmark", centre=(0.0, H + 0.6, 0.61), axis=(0, -1, 0), hu=0.1, hv=0.016, r=0.004),
            dict(slot="badge_model", centre=(0.0, H + 0.6, 0.575), axis=(0, -1, 0), hu=0.06, hv=0.011, r=0.003)],
    EXTRA_PARTS=[corner_guards],
)
K.main()
