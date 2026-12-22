"""Builds Mantis, the agile hover of Unleashed (roster: epic, hover), from code.

Run: blender -b -P make_mantis.py -- [--no-bake] [--only 0,1,2,3] [--no-textures]
Writes games/unleashed/models/mantis/ (four levels and three texture sets) and
art_src/cars/mantis_source.blend. The generator is carkit.py (HOVER=True);
this file gives Mantis's numbers, its four pad arms and its thrusters.

Design (DESIGN.md 4A: "narrow body on four forward-swept pad arms, insect
stance"): a narrow body, a pointed head with a tall bubble of glass over the
cockpit right at the front, a thin waist, then a raised abdomen that swells
and lifts towards the tail. Each pod hangs off a long arm that leaves the body
behind it, climbs to a knee above the pod and drops onto it, all four swept
forward like a mantis's legs; the arms are the silhouette at 40 m. White ring
lights on the pods (Epic), two white sill seams (Rare and up), the white nose
blade across the head and the ember slit across the abdomen's square end,
two thruster nacelles under it.

Built in car space (shown at scale 1, 4.4 m long): pad nodes on the car code's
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
L = 4.40
H = L / 2
PAD_Z = 0.545


def lv():
    return K.LEVEL if isinstance(K.LEVEL, int) else 0


def _bez(pts, t):
    """A point on a Bezier curve through control points pts at t."""
    p = [Vector(q) for q in pts]
    while len(p) > 1:
        p = [p[i].lerp(p[i + 1], t) for i in range(len(p) - 1)]
    return p[0]


def legs(body):
    """Four forward-swept arms: each leaves the flank behind its pod, climbs to a
    knee above the pod and drops onto it; a satin joint at the knee and a collar
    on the pod. Paint, tapering from root to foot, a thin white line on top."""
    level = lv()
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    n = {0: 22, 1: 12, 2: 8, 3: 5}[level]
    sides = {0: 12, 1: 8, 2: 6, 3: 5}[level]
    top = PAD_Z + K.PAD_H
    for sx in (1, -1):
        for cy, back in ((-K.AXLE_Y, 0.62), (K.AXLE_Y, 0.50)):
            ry = cy + back
            rz = K.Z_CREASE(ry) + 0.02
            rx = (K.side_x(ry, rz) or 0.45) - 0.05
            knee = Vector((sx * 0.80, cy + 0.10, top + 0.30))
            ctrl = [Vector((sx * rx, ry, rz)), Vector((sx * 0.70, ry - 0.08, rz + 0.20)), knee,
                    Vector((sx * K.TRACK_X, cy + 0.02, top + 0.16)), Vector((sx * K.TRACK_X, cy, top - 0.02))]
            pts, rad = [], []
            for i in range(n):
                t = i / (n - 1)
                pts.append(_bez(ctrl, t))
                rad.append(0.052 - 0.020 * t)
            K.tube(bm, pts, rad, sides, "paint", uvl)
            if level <= 2:
                # the white line along the top of the arm, from the root to the knee
                line = [p + Vector((0, 0, r * 0.92)) for p, r in zip(pts[1:n // 2 + 2], rad[1:n // 2 + 2])]
                K.tube(bm, line, 0.006, 4, "blade_light", uvl)
                # knee joint and the collar on the pod
                kp = _bez(ctrl, 0.5)
                K.tube(bm, [kp - Vector((sx * 0.055, 0, 0)), kp + Vector((sx * 0.055, 0, 0))], 0.040, sides, "satin", uvl)
                K.tube(bm, [Vector((sx * K.TRACK_X, cy, top - 0.02)), Vector((sx * K.TRACK_X, cy, top + 0.05))], 0.060,
                       sides, "satin", uvl)
            # the root: a dark socket where the arm leaves the flank
            K.tube(bm, [Vector((sx * (rx - 0.05), ry, rz)), Vector((sx * (rx + 0.03), ry, rz))], 0.066, sides, "gloss_black", uvl)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return K.new_object("legs", bm)


def thrusters(body):
    """Two thruster nacelles under the raised abdomen: a satin pod, a metal lip, a teal core."""
    level = lv()
    nc = {0: 6, 1: 4, 2: 3, 3: 2}[level]
    ny = {0: 8, 1: 5, 2: 3, 3: 2}[level]
    hu, hv, r = 0.085, 0.034, 0.030
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    for sx in (1, -1):
        x = sx * 0.17
        zt = K.Z_BOTTOM(H - 0.25) - hv - 0.004
        y0, y1 = H - 0.62, H - 0.05
        loops = []
        for i in range(ny):
            t = i / (ny - 1)
            k = 0.55 + 0.45 * math.sin(math.pi * 0.5 * min(1.0, t * 2.2))
            loops.append([(x + u, y0 + (y1 - y0) * t, zt + v) for u, v in K.rounded_rect(hu * 1.18 * k, hv * 1.25 * k, r * k, nc)])
        K.loft(bm, loops, "satin", uvl, closed=True, cap0=True, cap1=False)
        prof = [(1.18, 0.0, "metal"), (1.10, 0.004, "metal"), (1.0, 0.004, "gloss_black"), (0.92, -0.012, "gloss_black"),
                (0.82, -0.045, "hover_glow"), (0.0, -0.050, "hover_glow")]
        rings = []
        for sc, dy, m in prof:
            if sc == 0.0:
                rings.append(None)
                continue
            rings.append([bm.verts.new((x + u, y1 + dy, zt + v)) for u, v in K.rounded_rect(hu * sc, hv * sc * 1.06, r * sc, nc)])
        m_ = len(rings[0])
        for k in range(len(prof) - 1):
            if rings[k + 1] is None:
                continue
            for i in range(m_):
                i2 = (i + 1) % m_
                K.face(bm, (rings[k][i], rings[k][i2], rings[k + 1][i2], rings[k + 1][i]), prof[k][2], uvl)
        K.face(bm, list(reversed(rings[-2])), "hover_glow", uvl)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return K.new_object("thrusters", bm)


K.setup(
    ID="mantis",
    LENGTH=L,
    HOVER=True, ARCHES=False, SPLITTER=False, DIFFUSER=False,
    AXLE_Y=1.35, TRACK_X=0.82, WHEEL_R=0.36, PAD_Z=PAD_Z, PAD_R=0.25, PAD_H=0.23,
    NOSE_ROUND=0.62, TAIL_ROUND=0.12,
    NOSE_SHEAR=(0.50, 0.10), TAIL_SHEAR=(0.20, 0.02),
    DETAIL_OVERRIDE={0: {"stations": 170, "wheel": {"seg": 80}}, 1: {"stations": 92, "wheel": {"seg": 44}},
                     2: {"stations": 60, "wheel": {"seg": 32}}},
    # a narrow head and thorax, a thin waist, a raised abdomen lifting to the tail
    Z_BOTTOM=C([(-H, 0.80), (-1.7, 0.75), (-1.0, 0.73), (0.2, 0.74), (0.8, 0.79), (1.5, 0.86), (H, 0.92)]),
    Z_CREASE=C([(-H, 0.84), (-1.0, 0.85), (0.2, 0.86), (0.8, 0.92), (1.5, 0.99), (H, 1.02)]),
    Z_SHOULDER=C([(-H, 0.88), (-1.7, 0.95), (-1.0, 1.0), (0.0, 1.0), (0.6, 1.04), (1.2, 1.12), (1.7, 1.15), (H, 1.13)]),
    Z_TOP=C([(-H, 0.87), (-1.7, 0.96), (-1.0, 1.01), (0.0, 1.01), (0.6, 1.06), (1.2, 1.15), (1.7, 1.18), (H, 1.16)]),
    HALF_W=C([(-H, 0.30), (-1.7, 0.44), (-1.1, 0.52), (-0.5, 0.56), (0.05, 0.50), (0.45, 0.42), (0.95, 0.50),
              (1.45, 0.56), (1.85, 0.50), (H, 0.40)]),
    TUMBLE=C([(-H, 0.08), (0.0, 0.10), (1.3, 0.14), (H, 0.10)]),
    UNDER=C([(-H, 0.10), (0.0, 0.12), (H, 0.10)]),
    SHOULDER_FILLET=0.06, BOTTOM_FILLET=0.05, TOP_P=2.2, UPPER_BULGE=0.010,
    UPPER_ALL=[1.0, 0.94, 0.835, 0.82, 0.70, 0.55, 0.535, 0.43, 0.295, 0.28, 0.17, 0.06, 0.045],
    UPPER_KEY=[1.0, 0.835, 0.82, 0.55, 0.535, 0.295, 0.28, 0.06, 0.045],
    SLIT_ROWS=(0.55, 0.82), SLIT_WALLS=((0.535, 0.55), (0.82, 0.835)),
    LOWER_ALL=[0.0, 0.18, 0.30, 0.395, 0.40, 0.52, 0.525, 0.56, 0.64, 0.70, 0.85, 1.0],
    LOWER_KEY=[0.0, 0.395, 0.40, 0.52, 0.525, 0.56, 0.64, 0.70, 1.0],
    SEAMS=[dict(kind="lower", rows=(0.56, 0.64), y0=-1.2, y1=1.6, mat="blade_light")],
    GAPS=[
        dict(kind="st", y=-1.48, a=("top", 0.0), b=("upper", 0.84)),
        dict(kind="row", at=("upper", 0.84), y0=-2.25, y1=-1.48),
        dict(kind="st", y=-1.34, a=("outline", 0.0), b=("lower", 0.50)),
        dict(kind="st", y=0.30, a=("outline", 0.0), b=("lower", 0.50)),
        dict(kind="row", at=("lower", 0.50), y0=-1.34, y1=0.30),
        dict(kind="st", y=0.70, a=("top", 0.0), b=("upper", 0.70)),
        dict(kind="st", y=1.95, a=("top", 0.0), b=("upper", 0.70)),
    ],
    # glass: a tall narrow bubble over the head
    CAN_Y0=-1.50, CAN_Y1=0.42, CAN_RF=0.55, CAN_RR=0.42,
    CAN_WMID=C([(-1.50, 0.30), (-1.1, 0.42), (-0.6, 0.47), (-0.1, 0.44), (0.42, 0.30)]),
    CAN_CROWN=C([(-1.50, 1.00), (-1.25, 1.14), (-0.95, 1.255), (-0.55, 1.32), (-0.15, 1.31), (0.18, 1.24), (0.42, 1.08)]),
    CAN_P=2.2,
    TUB_Y0=-1.30, TUB_Y1=0.30,
    TUB_FLOOR=C([(-1.30, 0.97), (-1.12, 0.86), (-0.98, 0.76), (-0.05, 0.76), (0.08, 0.86), (0.20, 0.96), (0.30, 0.99)]),
    SEAT_X=0.22, SEAT_Y=-0.40, FLOOR_Z=0.76, SEAT_RAKE=36.0, SEAT_H=0.50,
    CABIN_DY=-0.66, CABIN_DZ=0.20, HOOP_Y=0.05, CABIN_CUT_Z=0.88,
    HOOD_EXIT=None,
    TAIL_EXITS=[],
    POD_Y=None, RADAR_Z=0.83, PSENS_X=(-0.18, 0.18), PSENS_REAR_Z=0.96,
    REFLECTOR=(0.26, 0.96), THIRD_LIGHT_Y=None,
    DUST_Z=(0.82, 0.70), MAP_DUST_Z=(0.82, 0.10), TOW_Y=(-H + 0.10, H - 0.06),
    LAMPS=[dict(kind="head", centre=(sx * 0.17, -H - 0.6, 0.885), axis=(0, 1, 0), hu=0.075, hv=0.016, r=0.007,
                depth=0.040, proj=2) for sx in (1, -1)] +
          [dict(kind="tail", centre=(sx * 0.21, H + 0.6, 0.985), axis=(0, -1, 0), hu=0.10, hv=0.018, r=0.007,
                depth=0.035, bar=True) for sx in (1, -1)],
    PLATE=dict(centre=(0.0, H + 0.6, 0.965), axis=(0, -1, 0), hu=0.075, hv=0.02, r=0.005, depth=0.007),
    BADGES=[dict(slot="badge_emblem", centre=(0.0, -H - 0.6, 0.905), axis=(0, 1, 0), hu=0.026, hv=0.012, r=0.006, lift=0.005),
            dict(slot="badge_wordmark", centre=(0.0, H + 0.6, 1.037), axis=(0, -1, 0), hu=0.07, hv=0.009, r=0.003),
            dict(slot="badge_model", centre=(0.21, H + 0.6, 0.945), axis=(0, -1, 0), hu=0.05, hv=0.008, r=0.003)],
    LOOK=dict(name="Mantis (agile hover, epic, hover)", maker="skard", length_m=4.4,
              paints=["#4f7a3a", "#2b2f36", "#c9ccd0", "#1c3f7a", "#c46a1c", "#2f8f83"],
              lights={"nose": "white light blade across the pointed head, projector headlamps either side",
                      "tail": "ember slit across the abdomen's square end",
                      "arms": "a thin white line along the top of each pad arm, root to knee",
                      "seams": "two white sill seams (Rare and up)",
                      "pads": "white ring light round each pod's lip (Epic)",
                      "lift": "soft teal glow from the pod emitters and the two thruster cores"},
              head_note="two projector modules per unit (chrome bowl, dark barrel, lit emitter, domed glass lens) under a lit guide strip",
              brake_note="one round light guide tube per tail unit over a chrome strip",
              note="Built in car space and shown at scale 1 (4.4 m): each pad node's origin is the centre of its pad face, on the car code's mounts (half_track_width 0.82, half_wheelbase 1.35) at the pads' rest height (0.545 m)."),
    EXTRA_PARTS=[legs, thrusters],
)
K.main()
