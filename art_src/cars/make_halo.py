"""Builds Halo, the flying hover of Unleashed (roster: legendary, hover), from code.

Run: blender -b -P make_halo.py -- [--no-bake] [--only 0,1,2,3] [--no-textures]
Writes games/unleashed/models/halo/ (four levels and three texture sets) and
art_src/cars/halo_source.blend. The generator is carkit.py (HOVER=True); this
file gives Halo's numbers, its tail ring and its pod stays.

Design (DESIGN.md 4A: "saucer-flat body with a ring pod circling the tail"):
the front two thirds are a saucer: round in plan, thin, a sharp rim all round
(the crease) with the upper and lower faces sloping away from it, a low glass
dome in the middle. Behind the dome the saucer draws in to a short raised tail
boom, and round that boom stands the ring pod: an upright ring of wing section,
1.0 m across, on three stays, its inner face glowing teal, a white lit lip at
its leading edge and an ember band all round its trailing edge. From behind
the car is an ember O round a small tail; at 40 m, a disc with a hoop. Four
round pods under the rim on short stays, white rings round their lips (Epic
and up); a white spine light along the boom (Legendary); two sill seams
(Rare and up) along the rim.

Built in car space (shown at scale 1, 4.3 m long): pad nodes on the car code's
mounts (0.82, 1.35), origins at the pad faces at the rest height (0.545 m).
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bmesh  # noqa: E402
from mathutils import Vector  # noqa: E402

import carkit as K  # noqa: E402

C = K.Curve
L = 4.30
H = L / 2
PAD_Z = 0.545
RING_Y, RING_Z, RING_R, RING_CHORD = 1.80, 1.045, 0.455, 0.30


def lv():
    return K.LEVEL if isinstance(K.LEVEL, int) else 0


def ring(body):
    """The ring pod round the tail boom: an upright ring of wing section (paint
    outside, a teal glowing inner face, a white lit lip at the front and an ember
    band round the trailing edge) on three swept stays from the boom."""
    level = lv()
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    n = {0: 72, 1: 40, 2: 28, 3: 18}[level]
    sec = {0: 14, 1: 10, 2: 8, 3: 6}[level]
    c = Vector((0.0, RING_Y, RING_Z))
    path = []
    for i in range(n + 1):
        a = 2.0 * math.pi * i / n
        path.append(c + Vector((RING_R * math.cos(a), -RING_CHORD * 0.5, RING_R * math.sin(a))))
    K.foil(bm, uvl, path, RING_CHORD, 0.060, (0.0, 1.0, 0.0), "paint", te_mat="tail_light", n_sec=sec, caps=False)
    if level <= 2:
        # the lit lip just inside the leading edge, and the teal band on the inner face
        lip = [c + Vector(((RING_R - 0.020) * math.cos(2 * math.pi * i / n), -RING_CHORD * 0.5 + 0.035,
                           (RING_R - 0.020) * math.sin(2 * math.pi * i / n))) for i in range(n)]
        K.tube(bm, lip, 0.0075, 6 if level <= 1 else 4, "rim_light", uvl, closed_path=True)
        for k, (dy, mat) in enumerate(((0.10, "hover_glow"), (0.16, "hover_glow"))):
            band = [c + Vector(((RING_R - 0.024) * math.cos(2 * math.pi * i / n), -RING_CHORD * 0.5 + dy,
                                (RING_R - 0.024) * math.sin(2 * math.pi * i / n))) for i in range(n)]
            K.tube(bm, band, 0.005, 4, mat, uvl, closed_path=True)
    # three stays from the boom to the ring: up, and down to each side
    ns = {0: 8, 1: 5, 2: 4, 3: 3}[level]
    for ang in (90.0, 215.0, 325.0):
        a = math.radians(ang)
        d = Vector((math.cos(a), 0.0, math.sin(a)))
        loops = []
        for i in range(ns):
            t = i / (ns - 1)
            r = 0.12 + (RING_R - 0.03 - 0.12) * t
            p = c + d * r + Vector((0.0, 0.02 - 0.06 * t, 0.0))
            side = Vector((-d.z, 0.0, d.x)) * 0.010
            ln = Vector((0.0, 0.08 - 0.02 * t, 0.0))
            loops.append([tuple(p - ln - side), tuple(p - ln + side), tuple(p + ln + side), tuple(p + ln - side)])
        K.loft(bm, loops, "paint", uvl, closed=True, cap0=True, cap1=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return K.new_object("tail_ring", bm)


def spine(body):
    """The Legendary roof spine: a thin white light along the boom's crown, from the dome to the ring."""
    level = lv()
    if level >= 3:
        return None
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    n = {0: 14, 1: 8, 2: 5}[level]
    y0, y1 = K.CAN_Y1 + 0.06, RING_Y + 0.20
    pts = [(0.0, y0 + (y1 - y0) * i / (n - 1), K.body_z(0.0, y0 + (y1 - y0) * i / (n - 1)) + 0.004) for i in range(n)]
    loops = [[(x - 0.011, y, z - 0.004), (x + 0.011, y, z - 0.004), (x + 0.007, y, z + 0.004), (x - 0.007, y, z + 0.004)]
             for x, y, z in pts]
    K.loft(bm, loops, "gloss_black", uvl, closed=True, cap0=True, cap1=True)
    K.tube(bm, [(x, y, z + 0.0045) for x, y, z in pts], 0.0042, 5, "blade_light", uvl)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return K.new_object("spine", bm)


def pod_stays(body):
    """Short stays from the saucer's underside down to each pod, and a satin collar."""
    from mathutils.bvhtree import BVHTree
    import bpy
    level = lv()
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    nx = {0: 8, 1: 5, 2: 4, 3: 3}[level]
    top = PAD_Z + K.PAD_H
    for sx in (1, -1):
        for cy in (-K.AXLE_Y, K.AXLE_Y):
            # where the body is above the pod's centre, or the hull side nearest it
            hit = bvh.ray_cast(Vector((sx * K.TRACK_X, cy, top - 0.01)), Vector((0, 0, 1)))
            if hit[0] is not None and hit[0].z - top < 0.25:
                zt = hit[0].z + 0.01
                K.tube(bm, [(sx * K.TRACK_X, cy, top - 0.01), (sx * K.TRACK_X, cy, zt)], 0.055, 10 if level <= 1 else 6, "satin", uvl)
            else:
                hit = bvh.ray_cast(Vector((sx * 2.0, cy, top + 0.04)), Vector((-sx, 0, 0)))
                xh = abs(hit[0].x) if hit[0] is not None else 0.5
                loops = []
                for i in range(nx):
                    t = i / (nx - 1)
                    x = xh - 0.03 + (K.TRACK_X - xh + 0.03) * t
                    zt = top + 0.08 - 0.06 * t
                    zb = top - 0.01
                    half = 0.11 - 0.04 * t
                    loops.append([(sx * x, cy - half, zb), (sx * x, cy - half * 0.8, zt), (sx * x, cy + half, zt - 0.01),
                                  (sx * x, cy + half * 1.1, zb)])
                K.loft(bm, loops, "paint", uvl, closed=True, cap0=False, cap1=True, flip=(sx < 0))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return K.new_object("pod_stays", bm)


K.setup(
    ID="halo",
    LENGTH=L,
    HOVER=True, ARCHES=False, SPLITTER=False, DIFFUSER=False,
    AXLE_Y=1.35, TRACK_X=0.82, WHEEL_R=0.36, PAD_Z=PAD_Z, PAD_R=0.27, PAD_H=0.22,
    NOSE_ROUND=0.80, TAIL_ROUND=0.12,
    NOSE_SHEAR=(0.30, 0.02), TAIL_SHEAR=(0.15, 0.01),
    DETAIL_OVERRIDE={0: {"stations": 150, "wheel": {"seg": 84}}, 1: {"stations": 84, "wheel": {"seg": 48}},
                     2: {"stations": 56, "wheel": {"seg": 32}}},
    # a thin saucer with a sharp rim, drawing in to a raised tail boom
    Z_BOTTOM=C([(-H, 0.84), (-1.7, 0.81), (-1.0, 0.795), (0.5, 0.795), (1.1, 0.82), (1.5, 0.86), (H, 0.88)]),
    Z_CREASE=C([(-H, 0.855), (-1.0, 0.87), (0.4, 0.875), (1.1, 0.89), (1.5, 0.925), (H, 0.935)]),
    Z_SHOULDER=C([(-H, 0.875), (-1.7, 0.935), (-1.0, 0.975), (0.0, 0.985), (0.8, 0.99), (1.3, 1.02), (1.6, 1.06), (H, 1.07)]),
    Z_TOP=C([(-H, 0.87), (-1.7, 0.95), (-1.0, 1.0), (0.0, 1.01), (0.8, 1.01), (1.3, 1.04), (1.6, 1.085), (H, 1.09)]),
    HALF_W=C([(-H, 0.48), (-1.75, 0.84), (-1.15, 0.97), (-0.45, 1.0), (0.25, 0.97), (0.80, 0.84), (1.20, 0.58),
              (1.50, 0.38), (1.80, 0.30), (H, 0.28)]),
    TUMBLE=C([(-H, 0.20), (-0.5, 0.26), (0.6, 0.22), (1.3, 0.10), (H, 0.06)]),
    UNDER=C([(-H, 0.16), (-0.5, 0.20), (0.6, 0.16), (1.3, 0.06), (H, 0.05)]),
    SHOULDER_FILLET=0.06, BOTTOM_FILLET=0.04, TOP_P=1.8, UPPER_BULGE=0.0,
    UPPER_ALL=[1.0, 0.94, 0.835, 0.82, 0.70, 0.55, 0.535, 0.43, 0.295, 0.28, 0.17, 0.06, 0.045],
    UPPER_KEY=[1.0, 0.835, 0.82, 0.55, 0.535, 0.295, 0.28, 0.06, 0.045],
    SLIT_ROWS=(0.55, 0.82), SLIT_WALLS=((0.535, 0.55), (0.82, 0.835)),
    LOWER_ALL=[0.0, 0.18, 0.30, 0.395, 0.40, 0.52, 0.525, 0.56, 0.64, 0.70, 0.85, 1.0],
    LOWER_KEY=[0.0, 0.395, 0.40, 0.52, 0.525, 0.56, 0.64, 0.70, 1.0],
    SEAMS=[dict(kind="lower", rows=(0.56, 0.64), y0=-1.3, y1=0.70, mat="blade_light")],
    GAPS=[
        dict(kind="st", y=-1.12, a=("top", 0.0), b=("upper", 0.80)),
        dict(kind="row", at=("upper", 0.80), y0=-2.20, y1=-1.12),
        dict(kind="st", y=-0.86, a=("outline", 0.0), b=("lower", 0.50)),
        dict(kind="st", y=0.62, a=("outline", 0.0), b=("lower", 0.50)),
        dict(kind="row", at=("lower", 0.50), y0=-0.86, y1=0.62),
        dict(kind="st", y=1.10, a=("top", 0.0), b=("upper", 0.70)),
    ],
    # glass: a low round dome in the saucer's middle
    CAN_Y0=-1.02, CAN_Y1=0.86, CAN_RF=0.60, CAN_RR=0.55,
    CAN_WMID=C([(-1.02, 0.50), (-0.6, 0.64), (-0.15, 0.68), (0.35, 0.64), (0.86, 0.46)]),
    CAN_CROWN=C([(-1.02, 1.02), (-0.75, 1.15), (-0.40, 1.245), (-0.05, 1.28), (0.30, 1.265), (0.62, 1.20), (0.86, 1.07)]),
    CAN_P=2.4,
    TUB_Y0=-0.88, TUB_Y1=0.74,
    TUB_FLOOR=C([(-0.88, 0.97), (-0.74, 0.88), (-0.60, 0.80), (0.30, 0.80), (0.42, 0.88), (0.56, 0.97), (0.74, 1.0)]),
    SEAT_X=0.27, SEAT_Y=-0.06, FLOOR_Z=0.80, SEAT_RAKE=40.0, SEAT_H=0.50,
    CABIN_DY=-0.14, CABIN_DZ=0.21, HOOP_Y=0.50, CABIN_CUT_Z=0.88,
    HOOD_EXIT=dict(centre=(0.0, -1.50, 2.5), axis=(0, 0, -1), udir=(1, 0, 0), hu=0.20, hv=0.04, r=0.02, depth=0.012),
    TAIL_EXITS=[],
    POD_Y=None, RADAR_Z=0.86, PSENS_X=(-0.30, 0.30), PSENS_REAR_Z=0.90,
    REFLECTOR=(0.20, 0.90), THIRD_LIGHT_Y=1.45,
    DUST_Z=(0.86, 0.70), MAP_DUST_Z=(0.86, 0.10), TOW_Y=(-H + 0.10, H - 0.06),
    LAMPS=[dict(kind="head", centre=(sx * 0.30, -H - 0.6, 0.905), axis=(0, 1, 0), hu=0.11, hv=0.016, r=0.007,
                depth=0.045, proj=2) for sx in (1, -1)] +
          [dict(kind="tail", centre=(sx * 0.165, H + 0.6, 0.905), axis=(0, -1, 0), hu=0.075, hv=0.016, r=0.006,
                depth=0.035, bar=True) for sx in (1, -1)],
    PLATE=None,
    BADGES=[dict(slot="badge_emblem", centre=(0.0, -H - 0.6, 0.925), axis=(0, 1, 0), hu=0.030, hv=0.013, r=0.007, lift=0.005),
            dict(slot="badge_wordmark", centre=(0.0, H + 0.6, 0.905), axis=(0, -1, 0), hu=0.062, hv=0.009, r=0.003),
            dict(slot="badge_model", centre=(0.0, H + 0.6, 0.955), axis=(0, -1, 0), hu=0.045, hv=0.008, r=0.003)],
    LOOK=dict(name="Halo (flying hover, legendary, hover)", maker="orrel", length_m=4.3,
              paints=["#c9ccd0", "#2b2f36", "#1c3f7a", "#7d8a91", "#2f8f83", "#c46a1c"],
              lights={"nose": "white light blade round the saucer's nose, projector headlamps either side",
                      "tail": "ember slit across the tail boom, and an ember band round the ring pod's trailing edge",
                      "ring": "white lit lip inside the ring pod's leading edge, teal glow on its inner face",
                      "spine": "white spine light along the tail boom (Legendary)",
                      "seams": "two white seams along the rim (Rare and up)",
                      "pads": "white ring light round each pod's lip (Epic and up)"},
              head_note="two projector modules per unit (chrome bowl, dark barrel, lit emitter, domed glass lens) under a lit guide strip",
              brake_note="one round light guide tube per tail unit over a chrome strip",
              note="Built in car space and shown at scale 1 (4.3 m): each pad node's origin is the centre of its pad face, on the car code's mounts (half_track_width 0.82, half_wheelbase 1.35) at the pads' rest height (0.545 m)."),
    EXTRA_PARTS=[ring, spine, pod_stays],
)
K.main()
