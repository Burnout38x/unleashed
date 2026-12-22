"""Builds Skiff, the entry hover car of Unleashed (roster: rare, hover), from code.

Run: blender -b -P make_skiff.py -- [--no-bake] [--only 0,1,2,3] [--no-textures]
Writes games/unleashed/models/skiff/ (four levels and three texture sets) and
art_src/cars/skiff_source.blend. The generator is carkit.py (HOVER=True: pads
instead of wheels); this file gives Skiff's numbers and its lift hardware.

Design (DESIGN.md 4A: "flat glass-topped teardrop on four round pad pods"; 4C):
a low hull, widest at the cockpit and narrowing to both ends, a long flat glass
top, no wheels and no arches. Four round pods sit where wheels would be, each
on a swept pylon from the hull side, with a white ring light round its lip (the
"hover pods with ring lights" of section 7) and a teal emitter dish underneath.
Under the hull a dark lift plate carries two soft teal glow strips. The nose has
the white light blade across its round front; the tail is cut off square with
the ember slit high across it and two thruster nozzles under it, so front and
rear read at a glance. Rare level: two white sill seams along the flanks.

Built in car space (the loader shows it at scale 1, 4.2 m long, the physics
body's length): the origin on the ground at the centre, each pad node's origin
at the centre of its pad face, on the car code's mounts (half_track_width 0.82,
half_wheelbase 1.35) and at the rest height of the pads (0.55 m, hover_pads.gd
rest_gap() for Skiff's numbers). The hull underside sits just above the pad
faces, where hover_pads.gd hull_lift() puts the car's body box.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bmesh  # noqa: E402
from mathutils import Vector  # noqa: E402

import carkit as K  # noqa: E402

C = K.Curve
L = 4.20
H = L / 2
PAD_Z = 0.545
NOZZLE = (0.30, 0.705)        # x and z of the two thruster slots (hover_feel.gd draws its plumes at x 0.45, z 0.92)


def lv():
    return K.LEVEL if isinstance(K.LEVEL, int) else 0


def lift_plate(body):
    """The lift plate under the hull: a dark recessed panel with two teal glow
    strips along it and a ring emitter at its middle; ribs across it."""
    level = lv()
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    zb = K.Z_BOTTOM(0.0)
    y0, y1 = -1.0, 0.95
    ny = {0: 24, 1: 12, 2: 6, 3: 3}[level]
    # the plate: a shallow rounded slab
    loops = []
    for i in range(ny):
        y = y0 + (y1 - y0) * i / (ny - 1)
        w = 0.42 * math.sin(math.pi * (0.12 + 0.76 * i / (ny - 1))) ** 0.5
        loops.append([(w, y, zb + 0.004), (w - 0.02, y, zb - 0.020), (-w + 0.02, y, zb - 0.020), (-w, y, zb + 0.004)])
    K.loft(bm, loops, "gloss_black", uvl, closed=True, cap0=True, cap1=True)
    # two glow strips along it
    for sx in (1, -1):
        loops = []
        for i in range(ny):
            y = y0 + 0.12 + (y1 - y0 - 0.24) * i / (ny - 1)
            x = sx * 0.24
            loops.append([(x + 0.018, y, zb - 0.021), (x + 0.018, y, zb - 0.026), (x - 0.018, y, zb - 0.026), (x - 0.018, y, zb - 0.021)])
        K.loft(bm, loops, "hover_glow", uvl, closed=True, cap0=True, cap1=True)
    # ribs across between the strips
    if level <= 2:
        for k in range(7 if level <= 1 else 4):
            y = y0 + 0.2 + (y1 - y0 - 0.4) * k / (6 if level <= 1 else 3)
            K.box(bm, (0.0, y, zb - 0.024), (0.36, 0.018, 0.010), "satin", uvl)
    # the centre ring emitter
    seg = {0: 32, 1: 20, 2: 12, 3: 8}[level]
    yc = -0.02
    for r0, r1, mat, dz in ((0.17, 0.13, "metal", 0.030), (0.13, 0.09, "hover_glow", 0.031), (0.09, 0.0, "gloss_black", 0.029)):
        a_ = [bm.verts.new((r0 * math.cos(2 * math.pi * i / seg), yc + r0 * math.sin(2 * math.pi * i / seg), zb - dz)) for i in range(seg)]
        if r1 > 0.0:
            b_ = [bm.verts.new((r1 * math.cos(2 * math.pi * i / seg), yc + r1 * math.sin(2 * math.pi * i / seg), zb - dz)) for i in range(seg)]
            for i in range(seg):
                K.face(bm, (a_[i], b_[i], b_[(i + 1) % seg], a_[(i + 1) % seg]), mat, uvl)
        else:
            c = bm.verts.new((0.0, yc, zb - dz))
            for i in range(seg):
                K.face(bm, (a_[i], c, a_[(i + 1) % seg]), mat, uvl)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    for f in bm.faces:
        f.normal_update()
        if f.calc_center_median().z < zb - 0.015 and f.normal.z > 0.5:
            f.normal_flip()
    return K.new_object("lift_plate", bm)


def pylons(body):
    """A swept pylon from the hull side to the top of each pod: paint above, satin under."""
    from mathutils.bvhtree import BVHTree
    import bpy
    level = lv()
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    nx = {0: 10, 1: 6, 2: 4, 3: 3}[level]
    for sx in (1, -1):
        for cy in (-K.AXLE_Y, K.AXLE_Y):
            hit = bvh.ray_cast(Vector((sx * 2.0, cy, PAD_Z + 0.20)), Vector((-sx, 0, 0)))
            xh = abs(hit[0].x) if hit[0] is not None else 0.6
            x0, x1 = xh - 0.03, K.TRACK_X
            loops = []
            for i in range(nx):
                t = i / (nx - 1)
                x = x0 + (x1 - x0) * t
                zt = PAD_Z + 0.30 - 0.035 * t * t          # top of the pylon, falling to the pod
                zb = PAD_Z + 0.20 + 0.03 * t
                half = 0.15 - 0.05 * t                     # along the car, slimmer at the pod
                loops.append([(sx * x, cy - half, zb), (sx * x, cy - half * 0.8, zt), (sx * x, cy + half * 0.9, zt - 0.01),
                              (sx * x, cy + half * 1.1, zb + 0.01)])
            K.loft(bm, loops, "paint", uvl, closed=True, cap0=False, cap1=False, flip=(sx < 0))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return K.new_object("pylons", bm)


def thrusters(body):
    """Two thruster slots low in the cut off tail, under the ember slit: wide
    rounded slots (not round lamps), a dark cowl, a metal lip and a soft teal core."""
    from mathutils.bvhtree import BVHTree
    import bpy
    level = lv()
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    nc = {0: 6, 1: 4, 2: 3, 3: 2}[level]
    hu, hv, r = 0.115, 0.036, 0.030
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    for sx in (1, -1):
        x, z = sx * NOZZLE[0], NOZZLE[1]
        hit = bvh.ray_cast(Vector((x, H + 1.0, z)), Vector((0, -1, 0)))
        yt = hit[0].y if hit[0] is not None else H - 0.05
        prof = [(1.18, -0.05, "satin"), (1.22, 0.008, "satin"), (1.12, 0.022, "metal"), (1.0, 0.024, "metal"),
                (0.92, 0.008, "gloss_black"), (0.82, -0.035, "hover_glow"), (0.0, -0.040, "hover_glow")]
        rings = []
        for sc, dy, m in prof:
            if sc == 0.0:
                rings.append(None)
                continue
            pts = K.rounded_rect(hu * sc, hv * sc, r * sc, nc)
            rings.append([bm.verts.new((x + u, yt + dy, z + v)) for u, v in pts])
        m_ = len(rings[0])
        for k in range(len(prof) - 1):
            for i in range(m_):
                i2 = (i + 1) % m_
                if rings[k + 1] is None:
                    continue
                q = (rings[k][i], rings[k][i2], rings[k + 1][i2], rings[k + 1][i])
                K.face(bm, q, prof[k][2], uvl)
        # the core: a flat glowing face across the innermost ring
        K.face(bm, list(reversed(rings[-2])), "hover_glow", uvl)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return K.new_object("thrusters", bm)


K.setup(
    ID="skiff",
    LENGTH=L,
    HOVER=True, ARCHES=False, SPLITTER=False, DIFFUSER=False,
    AXLE_Y=1.35, TRACK_X=0.82, WHEEL_R=0.36, PAD_Z=PAD_Z, PAD_R=0.30, PAD_H=0.27,
    NOSE_ROUND=0.34, TAIL_ROUND=0.12,
    NOSE_SHEAR=(0.45, 0.05), TAIL_SHEAR=(0.25, 0.02),
    DETAIL_OVERRIDE={0: {"stations": 170, "wheel": {"seg": 90}}, 1: {"stations": 92, "wheel": {"seg": 50}},
                     2: {"stations": 60, "wheel": {"seg": 36}}},
    # a low hull: underside just above the pad faces, a flat top
    Z_BOTTOM=C([(-H, 0.70), (-1.85, 0.62), (-1.3, 0.585), (1.3, 0.585), (1.85, 0.60), (H, 0.625)]),
    Z_CREASE=C([(-H, 0.775), (0.0, 0.80), (H, 0.795)]),
    Z_SHOULDER=C([(-H, 0.875), (-1.7, 0.945), (-1.0, 0.975), (0.0, 0.985), (1.0, 0.99), (1.7, 1.0), (H, 1.0)]),
    Z_TOP=C([(-H, 0.86), (-1.7, 0.935), (-1.25, 0.96), (-1.05, 0.962), (0.0, 0.96), (1.4, 0.985), (1.75, 0.995), (H, 0.99)]),
    # plan: a teardrop, widest at the cockpit, the pods outboard at the four corners
    HALF_W=C([(-H, 0.50), (-1.85, 0.62), (-1.35, 0.70), (-0.8, 0.83), (-0.2, 0.875), (0.5, 0.84), (1.0, 0.74),
              (1.35, 0.66), (1.8, 0.58), (H, 0.55)]),
    TUMBLE=C([(-H, 0.10), (0.0, 0.12), (H, 0.10)]),
    UNDER=C([(-H, 0.12), (H, 0.12)]),
    SHOULDER_FILLET=0.075, BOTTOM_FILLET=0.07, TOP_P=2.6, UPPER_BULGE=0.014,
    # upper side rows: a deeper ember slit across the tail (0.55..0.82)
    UPPER_ALL=[1.0, 0.94, 0.835, 0.82, 0.70, 0.55, 0.535, 0.43, 0.295, 0.28, 0.17, 0.06, 0.045],
    UPPER_KEY=[1.0, 0.835, 0.82, 0.55, 0.535, 0.295, 0.28, 0.06, 0.045],
    SLIT_ROWS=(0.55, 0.82), SLIT_WALLS=((0.535, 0.55), (0.82, 0.835)),
    # lower side rows: the two white sill seams (Rare) at 0.56..0.60
    LOWER_ALL=[0.0, 0.18, 0.30, 0.395, 0.40, 0.52, 0.525, 0.56, 0.60, 0.70, 0.85, 1.0],
    LOWER_KEY=[0.0, 0.395, 0.40, 0.52, 0.525, 0.56, 0.60, 0.70, 1.0],
    SEAMS=[dict(kind="lower", rows=(0.56, 0.60), y0=-1.05, y1=1.05, mat="blade_light")],
    GAPS=[
        # nose cone: across in front of the glass, along each side under the shoulder
        dict(kind="st", y=-1.12, a=("top", 0.0), b=("upper", 0.86)),
        dict(kind="row", at=("upper", 0.86), y0=-2.30, y1=-1.12),
        # canopy side panels (the cockpit sills open with the glass)
        dict(kind="st", y=-0.95, a=("outline", 0.0), b=("lower", 0.50)),
        dict(kind="st", y=0.90, a=("outline", 0.0), b=("lower", 0.50)),
        dict(kind="row", at=("lower", 0.50), y0=-0.95, y1=0.90),
        # tail service hatch behind the glass
        dict(kind="st", y=1.42, a=("top", 0.0), b=("top", 0.78)),
        dict(kind="st", y=1.98, a=("top", 0.0), b=("top", 0.78)),
        dict(kind="row", at=("top", 0.78), y0=1.42, y1=1.98),
    ],
    # glass: one long flat topped teardrop
    CAN_Y0=-1.08, CAN_Y1=1.34, CAN_RF=0.46, CAN_RR=0.50,
    CAN_WMID=C([(-1.08, 0.58), (-0.6, 0.70), (-0.2, 0.725), (0.4, 0.68), (0.9, 0.56), (1.34, 0.40)]),
    CAN_CROWN=C([(-1.08, 0.975), (-0.84, 1.10), (-0.55, 1.21), (-0.20, 1.27), (0.30, 1.295), (0.80, 1.255),
                 (1.10, 1.15), (1.34, 1.02)]),
    CAN_P=3.4,
    TUB_Y0=-1.0, TUB_Y1=1.26,
    TUB_FLOOR=C([(-1.0, 0.94), (-0.84, 0.80), (-0.66, 0.65), (0.40, 0.65), (0.50, 0.78), (0.62, 0.92), (1.26, 0.94)]),
    SEAT_X=0.29, SEAT_Y=0.02, FLOOR_Z=0.63, SEAT_RAKE=38.0, SEAT_H=0.58,
    CABIN_DY=-0.06, CABIN_DZ=0.27, HOOP_Y=0.66, CABIN_CUT_Z=0.80,
    HOOD_EXIT=dict(centre=(0.0, -1.55, 2.5), axis=(0, 0, -1), udir=(1, 0, 0), hu=0.16, hv=0.05, r=0.02, depth=0.014),
    TAIL_EXITS=[],
    POD_Y=None, RADAR_Z=0.72, PSENS_X=(-0.30, 0.30), PSENS_REAR_Z=0.74,
    REFLECTOR=(0.30, 0.76), THIRD_LIGHT_Y=1.45,
    DUST_Z=(0.70, 0.55), MAP_DUST_Z=(0.68, 0.10), TOW_Y=(-H + 0.10, H - 0.06),
    # lamp units (head: LED emitters, guide, turn element, clear lens; tail: layered guides, reverse, turn)
    LAMPS=[dict(kind="head", centre=(sx * 0.3, -H - 0.6, 0.835), axis=(0, 1, 0), hu=0.085, hv=0.02, r=0.010, depth=0.032)
           for sx in (1, -1)] +
          [dict(kind="tail", centre=(sx * 0.4, H + 0.6, 0.83), axis=(0, -1, 0), hu=0.1, hv=0.022, r=0.010, depth=0.030)
           for sx in (1, -1)],
    PLATE=dict(centre=(0.0, H + 0.6, 0.705), axis=(0, -1, 0), hu=0.14, hv=0.04, r=0.008, depth=0.009),
    # badge spots (UV 0..1 over each face; see the look file's "badges")
    BADGES=[dict(slot="badge_emblem", centre=(0.0, -H - 0.6, 0.855), axis=(0, 1, 0), hu=0.035, hv=0.018, r=0.010, lift=0.006),
            dict(slot="badge_wordmark", centre=(0.0, H + 0.6, 0.83), axis=(0, -1, 0), hu=0.09, hv=0.014, r=0.004),
            dict(slot="badge_model", centre=(0.0, H + 0.6, 0.765), axis=(0, -1, 0), hu=0.055, hv=0.01, r=0.003)],
    EXTRA_PARTS=[lift_plate, pylons, thrusters],
)
K.main()
