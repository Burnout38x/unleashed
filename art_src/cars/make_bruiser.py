"""Builds Bruiser, the heavy rammer of Unleashed (roster: common, wheels), from code.

Run: blender -b -P make_bruiser.py -- [--no-bake] [--only 0,1,2,3] [--no-textures]
Writes games/unleashed/models/bruiser/ (four levels and three texture sets) and
art_src/cars/bruiser_source.blend. The generator is carkit.py; this file only
gives Bruiser's numbers and its ram bar.

Design (DESIGN.md 4A: "armoured wedge with a bull plate under the blade, six
flat panels"): tall, wide and blunt. A flat high hood, slab flanks with very
little tumble, one hard crease that runs nearly level and rises a little to the
tail (the wedge), a short upright canopy with a flat roof, a thick satin sill
the full length, and a ram bar wrapped round the nose below the light blade
with a bull plate in its middle. Bigger wheels (0.39 m) under square arches
lips. About 4.5 x 2.0 x 1.45 m. No grille, no round lamps, no badge.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bmesh  # noqa: E402
from mathutils import Vector  # noqa: E402

import carkit as K  # noqa: E402

C = K.Curve
L = 4.50
H = L / 2


_BAR_PATH = {}


def ram_bar(body, rear=False):
    """The ram bar: a deep beam wrapped round the nose from arch to arch, a rubber
    strike strip on its face, bolt heads, and the bull plate on top of it under the
    light blade (a solid plate, no openings). rear: the lighter push bar on the tail."""
    from mathutils.bvhtree import BVHTree
    import bpy
    lv = K.LEVEL if isinstance(K.LEVEL, int) else 0
    n = {0: 47, 1: 27, 2: 17, 3: 11}[lv]      # odd: a sample on the centre line at every level
    if rear:
        n = max(9, n * 2 // 3) | 1
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    zc = 0.45 if not rear else 0.46       # bar centre height
    hh, dd = (0.095, 0.10) if not rear else (0.07, 0.07)
    fwd = -1.0 if not rear else 1.0
    o = Vector((0.0, fwd * 1.50, zc))
    span = 64.0 if not rear else 52.0
    key = "rear" if rear else "front"
    if key not in _BAR_PATH:
        # the path is found once on LOD0's body (built first) and reused by every
        # level, so the bar sits in the same place on all of them
        dense = []
        for i in range(97):
            t = -1.0 + 2.0 * i / 96
            th = math.radians(span) * math.copysign(abs(t) ** 0.85, t)
            d = Vector((math.sin(th), fwd * math.cos(th), 0.0))
            hit = bvh.ray_cast(o + d * 3.0, -d)
            p = hit[0].copy() if hit[0] is not None else o + d * 1.0
            p.z = zc
            dense.append((p, d))
        _BAR_PATH[key] = dense
    dense = _BAR_PATH[key]
    path = [dense[round(i * (len(dense) - 1) / (n - 1))] for i in range(n)]
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    r = 0.018 if lv <= 1 else 0.0
    # section: rounded rectangle in (out, up); outer face slightly forward at the middle
    if lv <= 1:
        sec = []
        for cx, cz, a0 in ((dd - r, hh - r, 0.0), (-0.0 + r, hh - r, 90.0), (0.0 + r, -hh + r, 180.0), (dd - r, -hh + r, 270.0)):
            for k in range(4):
                a = math.radians(a0 + 90.0 * k / 3)
                sec.append((cx + r * math.cos(a), cz + r * math.sin(a)))
    else:
        sec = [(dd, hh), (0.0, hh), (0.0, -hh), (dd, -hh)]
    loops = []
    for p, d in path:
        side = Vector((0, 0, 1))
        loops.append([tuple(p + d * (u + 0.025) + side * w) for u, w in sec])
    K.loft(bm, loops, "satin", uvl, closed=True, cap0=True, cap1=True)
    # rubber strike strip along the front face
    if lv <= 2:
        loops = []
        for p, d in path[1:-1]:
            loops.append([tuple(p + d * (dd + 0.025 + a) + Vector((0, 0, b))) for a, b in
                          ((0.0, 0.030), (0.014, 0.024), (0.014, -0.024), (0.0, -0.030))])
        K.loft(bm, loops, "trim", uvl, closed=True, cap0=True, cap1=True)
    # bolt heads either side of the strip
    if lv <= 1:
        for j in (2, n // 4, n - 1 - n // 4, n - 3):
            if j >= len(path):
                continue
            p, d = path[j]
            for b in (0.055, -0.055):
                c = p + d * (dd + 0.025) + Vector((0, 0, b))
                K.tube(bm, [c - d * 0.003, c + d * 0.007], 0.0095, 6, "metal", uvl)
    # the bull plate: a vertical armour plate in the middle, from the bar up to under the slot
    if lv <= 2 and not rear:
        mid = [path[i] for i in range(len(path)) if abs(path[i][0].x) < 0.42]
        if len(mid) >= 2:
            loops = []
            for p, d in mid:
                hit = bvh.ray_cast(Vector((p.x, -3.0, zc + 0.12)), Vector((0, 1, 0)))
                yb = hit[0].y if hit[0] is not None else p.y
                base = Vector((p.x, yb - 0.004, zc + hh - 0.01))
                loops.append([tuple(base + Vector((0, 0.010, 0.0))), tuple(base + Vector((0, -0.034, 0.0))),
                              tuple(base + Vector((0, -0.022, 0.045))), tuple(base + Vector((0, 0.010, 0.045)))])
            K.loft(bm, loops, "satin", uvl, closed=True, cap0=True, cap1=True)
    # two mounts from the bar back under the body
    for sx in (1, -1):
        K.box(bm, (sx * 0.55, fwd * 1.98, zc - 0.02), (0.08, 0.30, 0.10), "satin", uvl, bevel=0.01 if lv <= 1 else 0.0, segs=1)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return K.new_object("ram_bar" if not rear else "push_bar", bm)


def push_bar(body):
    return ram_bar(body, rear=True)


def sill_guards(body):
    """Armour strakes along the thick sill: two raised satin bars with end caps."""
    lv = K.LEVEL if isinstance(K.LEVEL, int) else 0
    if lv >= 3:
        return None
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    y0, y1 = -K.AXLE_Y + K.ARCH_R + 0.06, K.AXLE_Y - K.ARCH_R - 0.06
    ny = {0: 18, 1: 8, 2: 4}[lv]
    for sx in (1, -1):
        for zc, hh in ((0.34, 0.022),):
            loops = []
            for i in range(ny):
                y = y0 + (y1 - y0) * i / (ny - 1)
                fr = K.Frame(y)
                # the sill face at this height
                t = (K.Z_CREASE(y) - zc) / max(0.01, K.Z_CREASE(y) - fr.Dp.y)
                p = fr.point("lower", min(1.0, max(0.0, t)))
                x = p.x - 0.004
                loops.append([(sx * x, y, zc + hh), (sx * (x + 0.026), y, zc + hh - 0.006),
                              (sx * (x + 0.026), y, zc - hh + 0.006), (sx * x, y, zc - hh)])
            K.loft(bm, loops, "satin", uvl, closed=True, cap0=True, cap1=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return K.new_object("sill_guards", bm)


def arch_guards(body):
    """Armour round each wheel arch: a deep satin band standing proud of the flank,
    squared off where it meets the sill."""
    from mathutils.bvhtree import BVHTree
    import bpy
    lv = K.LEVEL if isinstance(K.LEVEL, int) else 0
    n = {0: 40, 1: 22, 2: 12, 3: 7}[lv]
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    r0, r1 = K.ARCH_R + 0.004, K.ARCH_R + 0.085
    for sx in (1, -1):
        for cy in (-K.AXLE_Y, K.AXLE_Y):
            loops = []
            for i in range(n):
                a = math.radians(-8.0 + 196.0 * i / (n - 1))      # from the front low, over the top, to the rear low
                ca, sa = math.cos(a), math.sin(a)
                ring = []
                for rr, out in ((r0, 0.0), (r0, 0.042), (r1, 0.030), (r1, 0.0)):
                    y = cy - rr * ca
                    z = K.WHEEL_R + rr * sa
                    hit = bvh.ray_cast(Vector((sx * 2.0, y, z)), Vector((-sx, 0, 0)))
                    x = hit[0].x if hit[0] is not None else sx * 0.95
                    ring.append((x + sx * (out - 0.004), y, z))
                loops.append(ring)
            K.loft(bm, loops, "satin", uvl, closed=True, cap0=True, cap1=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return K.new_object("arch_guards", bm)


K.setup(
    ID="bruiser",
    LENGTH=L,
    AXLE_Y=1.42, WHEEL_R=0.41, WHEEL_W=0.32, TRACK_X=0.84, ARCH_R=0.468, ARCH_X=1.15,
    NOSE_ROUND=0.22, TAIL_ROUND=0.13,
    DETAIL_OVERRIDE={1: {"stations": 64}, 2: {"stations": 46}},
    NOSE_SHEAR=(0.50, 0.12), TAIL_SHEAR=(0.30, 0.03),
    # side and plan profiles: a high flat hood, slab flanks, one crease nearly level
    Z_BOTTOM=C([(-H, 0.36), (-2.0, 0.23), (-1.2, 0.20), (1.2, 0.20), (1.95, 0.25), (H, 0.38)]),
    Z_CREASE=C([(-H, 0.60), (H, 0.81)]),
    Z_SHOULDER=C([(-H, 0.80), (-1.95, 0.89), (-1.42, 0.945), (-0.9, 0.965), (0.0, 0.99), (0.9, 1.03),
                  (1.42, 1.07), (1.95, 1.09), (H, 1.08)]),
    Z_TOP=C([(-H, 0.78), (-1.95, 0.865), (-1.42, 0.91), (-1.0, 0.93), (-0.72, 0.94), (0.0, 0.97),
             (0.9, 1.0), (1.35, 1.04), (1.8, 1.07), (H, 1.07)]),
    HALF_W=C([(-H, 0.92), (-1.95, 0.995), (-1.42, 1.015), (-0.9, 1.00), (0.0, 0.99), (0.9, 1.00),
              (1.42, 1.02), (1.95, 1.01), (H, 0.97)]),
    TUMBLE=C([(-H, 0.09), (0.0, 0.11), (H, 0.08)]),
    UNDER=C([(-H, 0.09), (H, 0.10)]),
    SHOULDER_FILLET=0.075, BOTTOM_FILLET=0.075, TOP_P=4.2, UPPER_BULGE=0.0,
    # lower side: air slot just under the crease, a thick satin sill from half way down
    LOWER_ALL=[0.0, 0.12, 0.175, 0.18, 0.30, 0.305, 0.40, 0.50, 0.68, 0.84, 1.0],
    LOWER_KEY=[0.0, 0.175, 0.18, 0.30, 0.305, 0.50, 1.0],
    SLOT_ROWS=(0.18, 0.30), SLOT_WALLS=((0.175, 0.18), (0.30, 0.305)),
    SATIN_FROM=0.50, STEP_ROW=0.505,
    GAPS=[
        # bonnet: across in front of the glass and along each side under the shoulder
        dict(kind="st", y=-0.66, a=("top", 0.0), b=("upper", 0.86)),
        dict(kind="row", at=("upper", 0.86), y0=-2.40, y1=-0.66),
        # doors, front and rear edges and the sill line
        dict(kind="st", y=-0.50, a=("outline", 0.0), b=("lower", 0.48)),
        dict(kind="st", y=0.70, a=("outline", 0.0), b=("lower", 0.48)),
        dict(kind="row", at=("lower", 0.48), y0=-0.50, y1=0.70),
        # rear quarter armour panel
        dict(kind="st", y=0.92, a=("upper", 0.86), b=("lower", 0.48)),
        dict(kind="row", at=("upper", 0.86), y0=0.70, y1=0.92),
        # rear deck lid
        dict(kind="st", y=1.74, a=("top", 0.0), b=("top", 0.82)),
        dict(kind="st", y=2.16, a=("top", 0.0), b=("top", 0.82)),
        dict(kind="row", at=("top", 0.82), y0=1.74, y1=2.16),
    ],
    # canopy: short, upright, a flat roof
    CAN_Y0=-0.62, CAN_Y1=1.64, CAN_RF=0.22, CAN_RR=0.22,
    CAN_WMID=C([(-0.62, 0.66), (-0.35, 0.735), (0.2, 0.76), (1.0, 0.755), (1.35, 0.71), (1.64, 0.60)]),
    CAN_CROWN=C([(-0.62, 0.96), (-0.42, 1.15), (-0.18, 1.29), (0.15, 1.355), (0.90, 1.37), (1.32, 1.335),
                 (1.52, 1.25), (1.64, 1.13)]),
    CAN_P=6.0,
    TUB_Y0=-0.54, TUB_Y1=1.58,
    TUB_FLOOR=C([(-0.54, 0.98), (-0.38, 0.66), (-0.24, 0.40), (0.96, 0.40), (1.06, 0.62), (1.16, 0.90), (1.58, 0.98)]),
    CABIN_DY=0.22, CABIN_DZ=0.15, HOOP_Y=1.10, CABIN_CUT_Z=0.62,
    HOOD_EXIT=dict(centre=(0.0, -1.42, 2.5), axis=(0, 0, -1), udir=(1, 0, 0), hu=0.27, hv=0.07, r=0.02, depth=0.018),
    TAIL_EXITS=[dict(centre=(sx * 0.56, H + 0.6, 0.56), axis=(0, -1, 0), udir=(1, 0, 0), hu=0.13, hv=0.032,
                     r=0.010, depth=0.026) for sx in (1, -1)],
    DIFFUSER_XS=[0.0, 0.24, -0.24, 0.48, -0.48, 0.66, -0.66],
    POD_Y=-0.38, RADAR_Z=0.585, PSENS_X=(-0.62, -0.25, 0.25, 0.62), PSENS_REAR_Z=0.48,
    REFLECTOR=(0.80, 0.50), THIRD_LIGHT_Y=1.71,
    DUST_Z=(0.56, 0.22), MAP_DUST_Z=(0.58, 0.30), TOW_Y=(-H + 0.12, H - 0.08),
    # lamp units (head: LED emitters, guide, turn element, clear lens; tail: layered guides, reverse, turn)
    LAMPS=[dict(kind="head", centre=(sx * 0.62, -H - 0.6, 0.69), axis=(0, 1, 0), hu=0.15, hv=0.034, r=0.010, depth=0.032)
           for sx in (1, -1)] +
          [dict(kind="tail", centre=(sx * 0.6, H + 0.6, 0.87), axis=(0, -1, 0), hu=0.18, hv=0.04, r=0.010, depth=0.030)
           for sx in (1, -1)],
    PLATE=dict(centre=(0.0, H + 0.6, 0.7), axis=(0, -1, 0), hu=0.26, hv=0.065, r=0.008, depth=0.009),
    # badge spots (UV 0..1 over each face; see the look file's "badges")
    BADGES=[dict(slot="badge_emblem", centre=(0.0, -H - 0.6, 0.69), axis=(0, 1, 0), hu=0.042, hv=0.024, r=0.010, lift=0.006),
            dict(slot="badge_wordmark", centre=(0.0, H + 0.6, 0.87), axis=(0, -1, 0), hu=0.13, hv=0.018, r=0.004),
            dict(slot="badge_model", centre=(0.0, H + 0.6, 0.83), axis=(0, -1, 0), hu=0.07, hv=0.012, r=0.003)],
    EXTRA_PARTS=[ram_bar, push_bar, sill_guards, arch_guards],
)
K.main()
