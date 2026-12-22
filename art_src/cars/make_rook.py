"""Builds Rook, the rammer of Unleashed (roster: rare, wheels), from code.

Run: blender -b -P make_rook.py -- [--no-bake] [--only 0,1,2,3] [--no-textures]
Writes games/unleashed/models/rook/ (four levels and three texture sets) and
art_src/cars/rook_source.blend. The generator is carkit.py (WHEEL_TREAD on);
this file gives Rook's numbers, its bumpers and its side armour.

Design (DESIGN.md 4A: "slab-sided armoured shuttle with tread-patterned wheel
covers"): a tall box. Vertical slab flanks with almost no tumblehome, a blunt
upright nose and tail, and a long glass house from the bonnet's end almost
to the tail under a flat roof: a shuttle, not a wedge (Bruiser, its stable
mate, is the low wedge). Full length armour strakes on each flank at the
crease, a deep rubber faced bumper beam front and rear, and wheel covers
patterned like track links. Two white sill seams (Rare). The tail is a flat
wall: a full width ember slit, two square lamp units, a step plate.
Second pass: big wheels flush with armoured flares, short overhangs, a painted
roof with four pillars and black window trims over the glass, exit slots in
the rear beam. About 4.5 x 2.0 x 1.5 m at model scale, shown at 4.3 m.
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


def lv():
    return K.LEVEL if isinstance(K.LEVEL, int) else 0


def bumpers(body):
    """A deep bumper beam wrapped round the nose and the tail at the bottom of the
    flanks, a rubber strike strip on each, a step plate on the rear one."""
    from mathutils.bvhtree import BVHTree
    import bpy
    level = lv()
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    n = {0: 31, 1: 17, 2: 11, 3: 7}[level]
    for fwd, zc in ((-1.0, 0.36), (1.0, 0.38)):
        o = Vector((0.0, fwd * 1.4, zc))
        pts = []
        for i in range(n):
            t = -1.0 + 2.0 * i / (n - 1)
            th = math.radians(58.0) * math.copysign(abs(t) ** 0.8, t)
            d = Vector((math.sin(th), fwd * math.cos(th), 0.0))
            hit = bvh.ray_cast(o + d * 3.0, -d)
            p = hit[0].copy() if hit[0] is not None else o + d
            p.z = zc
            pts.append((p, d))
        hh, dd = 0.085, 0.075
        loops = [[tuple(p + d * (u + 0.012) + Vector((0, 0, w))) for u, w in ((dd, hh), (0.0, hh), (0.0, -hh), (dd, -hh))]
                 for p, d in pts]
        K.loft(bm, loops, "satin", uvl, closed=True, cap0=True, cap1=True)
        if level <= 2:
            loops = [[tuple(p + d * (dd + 0.012 + a) + Vector((0, 0, b))) for a, b in ((0.0, 0.03), (0.012, 0.024), (0.012, -0.024), (0.0, -0.03))]
                     for p, d in pts[1:-1]]
            K.loft(bm, loops, "trim", uvl, closed=True, cap0=True, cap1=True)
        if fwd > 0:
            # the step plate: a ribbed tread on top of the rear beam's middle
            mid = [pd for pd in pts if abs(pd[0].x) < 0.42]
            if level <= 1:
                for k in range(6):
                    t = k / 5.0
                    p, d = mid[int(t * (len(mid) - 1))]
                    K.box(bm, (p.x, p.y + 0.045, zc + hh + 0.004), (0.02, 0.06, 0.008), "metal", uvl)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return K.new_object("bumpers", bm)


def strakes(body):
    """Full length armour strakes along each flank at the crease, chamfered and bolted."""
    level = lv()
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    nu = {0: 24, 1: 12, 2: 6, 3: 3}[level]
    for sx in (1, -1):
        surf = K.flank_surf(sx)
        for y0, y1 in ((-H + 0.36, -K.AXLE_Y - K.ARCH_R - 0.03), (-K.AXLE_Y + K.ARCH_R + 0.03, K.AXLE_Y - K.ARCH_R - 0.03),
                       (K.AXLE_Y + K.ARCH_R + 0.03, H - 0.30)):
            zc = K.Z_CREASE(0.5 * (y0 + y1))
            K.plate(bm, uvl, surf, y0, y1, zc - 0.075, zc + 0.035, off=0.018, mat="wheel_cover", edge="gloss_black",
                    nu=max(2, int(nu * (y1 - y0) / 2.0) + 2), nv=2 if level >= 2 else 3, ch=0.010, bolts=4 if level <= 1 else 0)
    return K.new_object("strakes", bm)


def greenhouse(body):
    """Roof and pillars over the long glass house: a painted roof with black window trims,
    A, B, C and D pillars down each side (three side windows, a shuttle's)."""
    level = lv()
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    nu = {0: 24, 1: 12, 2: 6, 3: 3}[level]
    nv = {0: 10, 1: 6, 2: 4, 3: 2}[level]
    K.plate(bm, uvl, K.glass_surf(1.0), -0.86, 1.70, -0.82, 0.82, off=0.016, mat="paint", edge="gloss_black",
            nu=nu, nv=nv, ch=0.014)
    for sx in (1, -1):
        surf = K.glass_surf(sx)
        for y0, y1, n in ((-1.20, -0.86, 6), (0.12, 0.26, 3), (0.98, 1.10, 3), (1.66, 1.92, 5)):
            K.plate(bm, uvl, surf, y0, y1, 0.82, 1.0, off=0.012, mat="paint", edge="gloss_black",
                    nu=max(2, n if level <= 1 else 2), nv=max(2, nv // 2), ch=0.010)
    return K.new_object("greenhouse", bm)


def flares(body):
    """Armoured flares round every arch in the cover metal."""
    return K.arch_flares(body, width=0.095, out=0.040, mat="wheel_cover")


def exits(body):
    """Two exit slots with slats low in the rear beam's face, and a dark valance under the front beam."""
    level = lv()
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    from mathutils.bvhtree import BVHTree
    import bpy
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    for sx in (1, -1):
        hit = bvh.ray_cast(Vector((sx * 0.55, H + 1.0, 0.38)), Vector((0, -1, 0)))
        yf = (hit[0].y if hit[0] is not None else H) + 0.012 + 0.075 + 0.012
        K.box(bm, (sx * 0.55, yf + 0.002, 0.35), (0.22, 0.012, 0.05), "gloss_black", uvl)
        if level <= 1:
            for dz in (-0.014, 0.0, 0.014):
                K.box(bm, (sx * 0.55, yf + 0.006, 0.35 + dz), (0.21, 0.008, 0.005), "metal", uvl)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return K.new_object("exits", bm)


K.setup(
    ID="rook",
    LENGTH=L,
    AXLE_Y=1.50, WHEEL_R=0.415, WHEEL_W=0.31, TRACK_X=0.84, ARCH_R=0.475, ARCH_X=1.16,
    WHEEL_TREAD=True,
    NOSE_ROUND=0.20, TAIL_ROUND=0.12,
    NOSE_SHEAR=(0.35, 0.04), TAIL_SHEAR=(0.20, 0.01),
    DETAIL_OVERRIDE={0: {"stations": 104}, 1: {"stations": 48, "wheel": {"seg": 35}}, 2: {"stations": 36}},
    # a tall box: slab flanks, an upright nose and tail
    Z_BOTTOM=C([(-H, 0.34), (-2.0, 0.27), (-1.3, 0.24), (1.3, 0.24), (2.0, 0.27), (H, 0.34)]),
    Z_CREASE=C([(-H, 0.64), (H, 0.68)]),
    Z_SHOULDER=C([(-H, 0.86), (-1.95, 0.94), (-1.5, 0.98), (0.0, 1.0), (1.5, 1.02), (H, 1.0)]),
    Z_TOP=C([(-H, 0.84), (-1.95, 0.925), (-1.5, 0.965), (-1.2, 0.975), (0.0, 0.99), (1.5, 1.01), (H, 0.99)]),
    HALF_W=C([(-H, 0.94), (-1.9, 0.99), (-1.4, 1.0), (0.0, 0.99), (1.4, 1.0), (1.9, 0.99), (H, 0.95)]),
    TUMBLE=C([(-H, 0.06), (0.0, 0.07), (H, 0.06)]),
    UNDER=C([(-H, 0.05), (H, 0.05)]),
    SHOULDER_FILLET=0.07, BOTTOM_FILLET=0.06, TOP_P=4.5, UPPER_BULGE=0.0,
    LOWER_ALL=[0.0, 0.18, 0.30, 0.395, 0.40, 0.52, 0.525, 0.56, 0.60, 0.70, 0.85, 1.0],
    LOWER_KEY=[0.0, 0.395, 0.40, 0.52, 0.525, 0.56, 0.60, 0.70, 1.0],
    SEAMS=[dict(kind="lower", rows=(0.56, 0.60), y0=-0.92, y1=0.92, mat="blade_light")],
    GAPS=[
        dict(kind="st", y=-1.30, a=("top", 0.0), b=("upper", 0.86)),
        dict(kind="row", at=("upper", 0.86), y0=-2.40, y1=-1.30),
        dict(kind="st", y=-0.92, a=("outline", 0.0), b=("lower", 0.62)),
        dict(kind="st", y=0.50, a=("outline", 0.0), b=("lower", 0.62)),
        dict(kind="row", at=("lower", 0.62), y0=-0.92, y1=0.50),
        dict(kind="st", y=0.56, a=("outline", 0.0), b=("lower", 0.62)),
        dict(kind="st", y=1.52, a=("outline", 0.0), b=("lower", 0.62)),
        dict(kind="row", at=("lower", 0.62), y0=0.56, y1=1.52),
    ],
    # glass: a long glass house under a flat roof
    CAN_Y0=-1.22, CAN_Y1=1.92, CAN_RF=0.22, CAN_RR=0.20,
    CAN_WMID=C([(-1.22, 0.70), (-0.9, 0.80), (-0.4, 0.83), (0.6, 0.83), (1.5, 0.80), (1.92, 0.70)]),
    CAN_CROWN=C([(-1.22, 1.02), (-1.02, 1.24), (-0.78, 1.40), (-0.45, 1.48), (0.40, 1.50), (1.40, 1.48),
                 (1.72, 1.38), (1.92, 1.18)]),
    CAN_P=8.0,
    TUB_Y0=-1.10, TUB_Y1=1.80,
    TUB_FLOOR=C([(-1.10, 0.92), (-0.92, 0.64), (-0.74, 0.38), (1.20, 0.38), (1.40, 0.60), (1.60, 0.86), (1.80, 0.94)]),
    CABIN_DY=-0.30, CABIN_DZ=0.14, HOOP_Y=0.40, CABIN_CUT_Z=0.62,
    HOOD_EXIT=dict(centre=(0.0, -1.68, 2.5), axis=(0, 0, -1), udir=(1, 0, 0), hu=0.26, hv=0.06, r=0.02, depth=0.016),
    TAIL_EXITS=[],
    DIFFUSER_XS=[0.0, 0.26, -0.26, 0.52, -0.52],
    POD_Y=-1.08, RADAR_Z=0.52, PSENS_X=(-0.62, -0.25, 0.25, 0.62), PSENS_REAR_Z=0.56,
    REFLECTOR=(0.82, 0.56), THIRD_LIGHT_Y=None,
    DUST_Z=(0.56, 0.22), MAP_DUST_Z=(0.58, 0.30), TOW_Y=(-H + 0.12, H - 0.08),
    LAMPS=[dict(kind="head", centre=(sx * 0.64, -H - 0.6, 0.72), axis=(0, 1, 0), hu=0.17, hv=0.042, r=0.008,
                depth=0.060, proj=2) for sx in (1, -1)] +
          [dict(kind="tail", centre=(sx * 0.66, H + 0.6, 0.745), axis=(0, -1, 0), hu=0.16, hv=0.058, r=0.010,
                depth=0.050, bar=True) for sx in (1, -1)],
    PLATE=dict(centre=(0.0, H + 0.6, 0.60), axis=(0, -1, 0), hu=0.22, hv=0.055, r=0.008, depth=0.009),
    BADGES=[dict(slot="badge_emblem", centre=(0.0, -H - 0.6, 0.72), axis=(0, 1, 0), hu=0.040, hv=0.024, r=0.010, lift=0.006),
            dict(slot="badge_wordmark", centre=(0.0, H + 0.6, 0.77), axis=(0, -1, 0), hu=0.13, hv=0.018, r=0.004),
            dict(slot="badge_model", centre=(0.0, H + 0.6, 0.715), axis=(0, -1, 0), hu=0.07, hv=0.012, r=0.003)],
    LOOK=dict(name="Rook (rammer, rare, wheels)", maker="stavek", length_m=4.3,
              paints=["#5a6b3e", "#b9b4a8", "#2b2f36", "#7a2c1d", "#c46a1c", "#1c3f7a"],
              lights={"nose": "white light blade across the upright nose, projector headlamps either side",
                      "tail": "ember slit across the flat tail over two square lamp units",
                      "seams": "two white sill seams (Rare)",
                      "wheels": "white lit rims round covers patterned like track links"},
              head_note="two projector modules per unit (chrome bowl, dark barrel, lit emitter, domed glass lens) under a lit guide strip",
              brake_note="one round light guide tube per tail unit over a chrome strip",
              note="Shown at 4.3 m (model metres x 4.3 / 4.5)."),
    EXTRA_PARTS=[bumpers, strakes, greenhouse, flares, exits],
)
K.main()
