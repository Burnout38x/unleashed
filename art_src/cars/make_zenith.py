"""Builds Zenith, the drafter of Unleashed (roster: odyssey, hover), from code.

Run: blender -b -P make_zenith.py -- [--no-bake] [--only 0,1,2,3] [--no-textures]
Writes games/unleashed/models/zenith/ (four levels and three texture sets) and
art_src/cars/zenith_source.blend. The generator is carkit.py (HOVER=True,
PAD_STYLE "ring"); this file gives Zenith's numbers, its fin and its lift gear.

Design (DESIGN.md 4A: "thin tall fin over a flat glass hull, pads as four open
rings"; 4C): a thin, flat hull pinched at the waist where the pads are, almost
all of its top one flat sheet of glass. Out of the glass's centre line rises
one thin swept fin, taller than the car is wide is long is not: its tip stands
1.5 m off the road, so from behind and at 40 m the car is a flat bar under a
blade. The fin's leading edge is a white spine light (Legendary and up), its
trailing edge an ember line that runs down into the tail slit; the slit is
split in two by the fin's root (Odyssey). The four pads are open rings on
short arms, a white lit lip inside each (Epic and up), the teal emitter band
under. A dark lift plate with two teal strips under the hull; two thruster
slots low in the square tail. Two white sill seams (Rare and up).

Built in car space (shown at scale 1, 4.4 m long): the pad nodes on the car
code's mounts (half_track_width 0.82, half_wheelbase 1.35), each origin at the
centre of its pad face at the pads' rest height (0.545 m).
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
FIN_LE = ((0.0, 0.62, 1.12), (0.0, 1.74, 1.555))     # the fin's leading edge, root to tip
FIN_CHORD = (1.58, 0.42)


def lv():
    return K.LEVEL if isinstance(K.LEVEL, int) else 0


def fin(body):
    """The fin: a thin swept aerofoil standing on the glass's centre line, a white
    spine light along its leading edge, an ember line down its trailing edge, a
    dark root fairing where it meets the hull."""
    level = lv()
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    ns = {0: 14, 1: 8, 2: 5, 3: 3}[level]
    sec = {0: 16, 1: 10, 2: 8, 3: 6}[level]
    a, b = Vector(FIN_LE[0]), Vector(FIN_LE[1])
    path, chord, thick = [], [], []
    for i in range(ns):
        t = i / (ns - 1)
        p = a.lerp(b, t)
        path.append(p)
        chord.append(FIN_CHORD[0] + (FIN_CHORD[1] - FIN_CHORD[0]) * t ** 0.9)
        thick.append(0.060 - 0.034 * t)
    # path runs root to tip; the section's chord runs nose to tail
    K.foil(bm, uvl, path, chord, thick, (0.0, 1.0, 0.0), "paint", te_mat="tail_light" if level <= 2 else None, n_sec=sec)
    # the spine light along the leading edge, set just proud of it
    if level <= 2:
        nl = {0: 16, 1: 9, 2: 5}[level]
        pts = []
        for i in range(nl):
            t = 0.03 + 0.94 * i / (nl - 1)
            pts.append(a.lerp(b, t) + Vector((0.0, -0.004, 0.0)))
        K.tube(bm, pts, 0.0065, 6 if level <= 1 else 4, "blade_light", uvl)
    # the tip cap: a satin sensor fairing
    if level <= 1:
        K.tube(bm, [b + Vector((0, -0.02, 0.004)), b + Vector((0, FIN_CHORD[1] * 0.85, 0.004))], 0.012, 8, "satin", uvl)
    # root fairing: a low dark collar where the fin meets the glass and the deck
    nr = {0: 12, 1: 7, 2: 4, 3: 3}[level]
    loops = []
    for i in range(nr):
        t = i / (nr - 1)
        y = a.y + 0.06 + (a.y + FIN_CHORD[0] - 0.06 - (a.y + 0.06)) * t
        z0 = max(K.body_z(0.0, y), K.canopy_z(0.0, y) or 0.0) - 0.02
        w = 0.040 * math.sin(math.pi * min(1.0, 0.08 + t * 0.92)) ** 0.5 + 0.004
        loops.append([(-w, y, z0), (w, y, z0), (w * 0.7, y, z0 + 0.06), (-w * 0.7, y, z0 + 0.06)])
    K.loft(bm, loops, "gloss_black", uvl, closed=True, cap0=True, cap1=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return K.new_object("fin", bm)


def slit_split(body):
    """The Odyssey split tail slit: a gloss black post across the slit at the fin root."""
    from mathutils.bvhtree import BVHTree
    import bpy
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    zs = 0.5 * (K.Z_CREASE(H) + K.Z_SHOULDER(H))
    hit = bvh.ray_cast(Vector((0.0, H + 1.0, zs + 0.03)), Vector((0, -1, 0)))
    y = hit[0].y if hit[0] is not None else H
    K.box(bm, (0.0, y - 0.008, zs + 0.004), (0.06, 0.04, 0.085), "gloss_black", uvl, bevel=0.006 if lv() <= 1 else 0.0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return K.new_object("slit_split", bm)


def pad_arms(body):
    """A slim arm from the hull's waist out to the top of each ring pad: paint over
    a satin underside, a small lit tip where it holds the ring."""
    from mathutils.bvhtree import BVHTree
    import bpy
    level = lv()
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    nx = {0: 10, 1: 6, 2: 4, 3: 3}[level]
    for sx in (1, -1):
        for cy in (-K.AXLE_Y, K.AXLE_Y):
            hit = bvh.ray_cast(Vector((sx * 2.0, cy, PAD_Z + 0.25)), Vector((-sx, 0, 0)))
            xh = abs(hit[0].x) if hit[0] is not None else 0.6
            x0, x1 = xh - 0.03, K.TRACK_X
            loops = []
            for i in range(nx):
                t = i / (nx - 1)
                x = x0 + (x1 - x0) * t
                zt = PAD_Z + 0.27 - 0.07 * t
                zb = PAD_Z + 0.20 - 0.04 * t
                half = 0.10 - 0.05 * t
                loops.append([(sx * x, cy - half, zb), (sx * x, cy - half * 0.7, zt), (sx * x, cy + half * 1.0, zt - 0.01),
                              (sx * x, cy + half * 1.2, zb + 0.01)])
            K.loft(bm, loops, "paint", uvl, closed=True, cap0=False, cap1=True, flip=(sx < 0))
            # the clamp on the ring: a satin collar down to the ring's top
            K.box(bm, (sx * x1, cy, PAD_Z + K.PAD_H + 0.012), (0.06, 0.09, 0.03), "satin", uvl,
                  bevel=0.006 if level <= 1 else 0.0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return K.new_object("pad_arms", bm)


def lift_plate(body):
    """The lift plate under the hull: a dark slab, two teal strips along it, ribs across."""
    level = lv()
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    zb = K.Z_BOTTOM(0.0)
    y0, y1 = -1.05, 1.05
    ny = {0: 20, 1: 10, 2: 6, 3: 3}[level]
    loops = []
    for i in range(ny):
        y = y0 + (y1 - y0) * i / (ny - 1)
        w = 0.36 * math.sin(math.pi * (0.12 + 0.76 * i / (ny - 1))) ** 0.5
        loops.append([(w, y, zb + 0.004), (w - 0.02, y, zb - 0.018), (-w + 0.02, y, zb - 0.018), (-w, y, zb + 0.004)])
    K.loft(bm, loops, "gloss_black", uvl, closed=True, cap0=True, cap1=True)
    for sx in (1, -1):
        loops = []
        for i in range(ny):
            y = y0 + 0.12 + (y1 - y0 - 0.24) * i / (ny - 1)
            x = sx * 0.20
            loops.append([(x + 0.016, y, zb - 0.019), (x + 0.016, y, zb - 0.024), (x - 0.016, y, zb - 0.024), (x - 0.016, y, zb - 0.019)])
        K.loft(bm, loops, "hover_glow", uvl, closed=True, cap0=True, cap1=True)
    if level <= 2:
        for k in range(6 if level <= 1 else 3):
            y = y0 + 0.2 + (y1 - y0 - 0.4) * k / (5 if level <= 1 else 2)
            K.box(bm, (0.0, y, zb - 0.022), (0.30, 0.016, 0.010), "satin", uvl)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    for f in bm.faces:
        f.normal_update()
        if f.calc_center_median().z < zb - 0.012 and f.normal.z > 0.5:
            f.normal_flip()
    return K.new_object("lift_plate", bm)


def thrusters(body):
    """Two thruster nacelles tucked under the tail: a satin pod along the car, a metal
    lip, a dark cowl and a soft teal core facing back (not round lamps: wide slots)."""
    level = lv()
    nc = {0: 6, 1: 4, 2: 3, 3: 2}[level]
    ny = {0: 8, 1: 5, 2: 3, 3: 2}[level]
    hu, hv, r = 0.12, 0.034, 0.030
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    for sx in (1, -1):
        x = sx * 0.36
        zt = K.Z_BOTTOM(H - 0.25) - hv - 0.004
        y0, y1 = H - 0.50, H - 0.03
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
            pts = K.rounded_rect(hu * sc, hv * sc * 1.06, r * sc, nc)
            rings.append([bm.verts.new((x + u, y1 + dy, zt + v)) for u, v in pts])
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


def deck(body):
    """Shape for the deck under the fin: a raised cowl either side of the fin root with a
    slatted heat exit in each, and a gloss black strake along each flank to the tail."""
    level = lv()
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    top = K.top_surf()
    nu = {0: 6, 1: 4, 2: 3, 3: 2}[level]
    nv = {0: 12, 1: 7, 2: 4, 3: 2}[level]
    for sx in (1, -1):
        x0, x1 = sorted((sx * 0.09, sx * 0.50))
        K.plate(bm, uvl, top, x0, x1, 1.24, 2.06, off=0.024, mat="paint", edge="gloss_black", nu=nu, nv=nv, ch=0.016)
        if level <= 2:
            # the heat exit: a dark recess with slats across the cowl's rear half
            xs0, xs1 = sorted((sx * 0.17, sx * 0.42))
            K.plate(bm, uvl, top, xs0, xs1, 1.62, 1.98, off=0.027, mat="gloss_black", edge="gloss_black", nu=3, nv=3, ch=0.006)
            if level <= 1:
                for k in range(6):
                    y = 1.66 + 0.28 * k / 5
                    p, n = top(sx * 0.295, y)
                    K.box(bm, (p[0], y, p[2] + 0.033), (0.24, 0.010, 0.008), "satin", uvl)
        K.plate(bm, uvl, K.flank_surf(sx), 0.55, 2.12, K.Z_CREASE(1.4) - 0.035, K.Z_CREASE(1.4) + 0.005, off=0.012,
                mat="gloss_black", edge="gloss_black", nu={0: 16, 1: 8, 2: 4, 3: 2}[level], nv=2, ch=0.006)
    return K.new_object("deck", bm)


K.setup(
    ID="zenith",
    LENGTH=L,
    HOVER=True, ARCHES=False, SPLITTER=False, DIFFUSER=False, PAD_STYLE="ring",
    AXLE_Y=1.35, TRACK_X=0.82, WHEEL_R=0.36, PAD_Z=PAD_Z, PAD_R=0.29, PAD_H=0.15,
    NOSE_ROUND=0.42, TAIL_ROUND=0.10,
    NOSE_SHEAR=(0.55, 0.05), TAIL_SHEAR=(0.20, 0.02),
    DETAIL_OVERRIDE={0: {"stations": 186, "wheel": {"seg": 72}}, 1: {"stations": 84, "wheel": {"seg": 40}},
                     2: {"stations": 56, "wheel": {"seg": 28}}, 3: {"wheel": {"seg": 16}}},
    # a thin, flat hull: underside well above the rings, a nearly level top
    Z_BOTTOM=C([(-H, 0.80), (-1.85, 0.74), (-1.35, 0.72), (-0.85, 0.665), (0.75, 0.665), (1.35, 0.72), (1.85, 0.71), (H, 0.70)]),
    Z_CREASE=C([(-H, 0.83), (0.0, 0.855), (H, 0.88)]),
    Z_SHOULDER=C([(-H, 0.90), (-1.7, 0.955), (-1.0, 0.985), (0.0, 0.995), (1.0, 1.0), (1.7, 1.005), (H, 1.0)]),
    Z_TOP=C([(-H, 0.885), (-1.7, 0.945), (-1.25, 0.97), (0.0, 0.975), (1.4, 0.99), (1.8, 0.995), (H, 0.99)]),
    # plan: a long lozenge pinched at the pad stations so the rings stand clear
    HALF_W=C([(-H, 0.48), (-1.85, 0.60), (-1.35, 0.62), (-0.85, 0.74), (-0.2, 0.80), (0.5, 0.78), (0.95, 0.70),
              (1.35, 0.62), (1.85, 0.63), (H, 0.60)]),
    TUMBLE=C([(-H, 0.07), (0.0, 0.09), (H, 0.07)]),
    UNDER=C([(-H, 0.08), (H, 0.08)]),
    SHOULDER_FILLET=0.05, BOTTOM_FILLET=0.05, TOP_P=4.0, UPPER_BULGE=0.006,
    UPPER_ALL=[1.0, 0.94, 0.835, 0.82, 0.70, 0.55, 0.535, 0.43, 0.295, 0.28, 0.17, 0.06, 0.045],
    UPPER_KEY=[1.0, 0.835, 0.82, 0.55, 0.535, 0.295, 0.28, 0.06, 0.045],
    SLIT_ROWS=(0.55, 0.82), SLIT_WALLS=((0.535, 0.55), (0.82, 0.835)),
    LOWER_ALL=[0.0, 0.18, 0.30, 0.395, 0.40, 0.52, 0.525, 0.56, 0.62, 0.70, 0.85, 1.0],
    LOWER_KEY=[0.0, 0.395, 0.40, 0.52, 0.525, 0.56, 0.62, 0.70, 1.0],
    SEAMS=[dict(kind="lower", rows=(0.56, 0.62), y0=-1.15, y1=1.15, mat="blade_light")],
    GAPS=[
        dict(kind="st", y=-1.30, a=("top", 0.0), b=("upper", 0.86)),
        dict(kind="row", at=("upper", 0.86), y0=-2.30, y1=-1.30),
        dict(kind="st", y=-1.05, a=("outline", 0.0), b=("lower", 0.50)),
        dict(kind="st", y=0.95, a=("outline", 0.0), b=("lower", 0.50)),
        dict(kind="row", at=("lower", 0.50), y0=-1.05, y1=0.95),
        dict(kind="st", y=1.62, a=("top", 0.0), b=("top", 0.78)),
        dict(kind="row", at=("top", 0.78), y0=1.62, y1=2.08),
    ],
    # glass: one flat sheet over most of the hull
    CAN_Y0=-1.30, CAN_Y1=1.10, CAN_RF=0.62, CAN_RR=0.42,
    CAN_WMID=C([(-1.30, 0.42), (-0.8, 0.62), (-0.2, 0.69), (0.4, 0.66), (0.8, 0.58), (1.10, 0.44)]),
    CAN_CROWN=C([(-1.30, 0.99), (-1.05, 1.12), (-0.72, 1.225), (-0.35, 1.275), (0.15, 1.29), (0.60, 1.275),
                 (0.90, 1.22), (1.10, 1.10)]),
    CAN_P=5.2,
    TUB_Y0=-1.14, TUB_Y1=1.00,
    TUB_FLOOR=C([(-1.14, 0.96), (-0.96, 0.82), (-0.80, 0.68), (0.40, 0.68), (0.52, 0.80), (0.66, 0.95), (1.00, 0.97)]),
    SEAT_X=0.28, SEAT_Y=0.0, FLOOR_Z=0.68, SEAT_RAKE=40.0, SEAT_H=0.52,
    CABIN_DY=-0.10, CABIN_DZ=0.27, HOOP_Y=0.62, CABIN_CUT_Z=0.86,
    HOOD_EXIT=dict(centre=(0.0, -1.62, 2.5), axis=(0, 0, -1), udir=(1, 0, 0), hu=0.15, hv=0.04, r=0.02, depth=0.012),
    TAIL_EXITS=[],
    POD_Y=None, RADAR_Z=0.84, PSENS_X=(-0.28, 0.28), PSENS_REAR_Z=0.80,
    REFLECTOR=(0.40, 0.82), THIRD_LIGHT_Y=1.45,
    DUST_Z=(0.80, 0.70), MAP_DUST_Z=(0.80, 0.10), TOW_Y=(-H + 0.10, H - 0.06),
    LAMPS=[dict(kind="head", centre=(sx * 0.27, -H - 0.6, 0.905), axis=(0, 1, 0), hu=0.10, hv=0.018, r=0.008,
                depth=0.045, proj=2) for sx in (1, -1)] +
          [dict(kind="tail", centre=(sx * 0.40, H + 0.6, 0.835), axis=(0, -1, 0), hu=0.13, hv=0.020, r=0.008,
                depth=0.040, bar=True) for sx in (1, -1)],
    PLATE=dict(centre=(0.0, H + 0.6, 0.765), axis=(0, -1, 0), hu=0.12, hv=0.024, r=0.006, depth=0.008),
    BADGES=[dict(slot="badge_emblem", centre=(0.0, -H - 0.6, 0.91), axis=(0, 1, 0), hu=0.030, hv=0.014, r=0.008, lift=0.005),
            dict(slot="badge_wordmark", centre=(0.0, H + 0.6, 0.905), axis=(0, -1, 0), hu=0.085, hv=0.011, r=0.003),
            dict(slot="badge_model", centre=(0.0, H + 0.6, 0.835), axis=(0, -1, 0), hu=0.06, hv=0.010, r=0.003)],
    LOOK=dict(name="Zenith (drafter, odyssey, hover)", maker="orrel", length_m=4.4,
              paints=["#e8eaec", "#2b2f36", "#7d8a91", "#1c3f7a", "#2f8f83", "#c46a1c"],
              lights={"nose": "white light blade across the round nose, projector headlamps either side",
                      "tail": "ember slit across the square tail, split in two by the fin root (Odyssey)",
                      "fin": "white spine light up the fin's leading edge (Legendary and up), ember line down its trailing edge",
                      "seams": "two white sill seams (Rare and up)",
                      "pads": "white lit lip inside each open ring pad (Epic and up)",
                      "lift": "soft teal glow from the ring emitters, the lift plate strips and the two thruster cores"},
              head_note="two projector modules per unit (chrome bowl, dark barrel, lit emitter, domed glass lens) under a lit guide strip",
              brake_note="one round light guide tube per tail unit over a chrome strip",
              note="Built in car space and shown at scale 1 (4.4 m): each pad node's origin is the centre of its pad face, on the car code's mounts (half_track_width 0.82, half_wheelbase 1.35) at the pads' rest height (0.545 m); the pads are open rings."),
    EXTRA_PARTS=[fin, slit_split, pad_arms, lift_plate, thrusters, deck],
)
K.main()
