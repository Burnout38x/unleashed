"""Builds Cinder, the heavy tank of Unleashed (roster: epic, wheels), from code.

Run: blender -b -P make_cinder.py -- [--no-bake] [--only 0,1,2,3] [--no-textures]
Writes games/unleashed/models/cinder/ (four levels and three texture sets) and
art_src/cars/cinder_source.blend. The generator is carkit.py; this file gives
Cinder's numbers and its armour.

Design (DESIGN.md 4A: "wide armoured hull of dark heat-scarred plates"): the
widest car in the game, low and heavy: tall flat flanks, a sloped upper
glacis, a short armoured canopy with narrow glass. Over the painted hull lie
separate plates of dark steel (the cover metal): three a side on the upper
flank, two on the bonnet, one on the roof behind the glass and a glacis plate
on the nose, each chamfered at its edge and bolted at its corners, so the car
reads as plates, not panels. Heat exits with slats across the square tail,
big bar tail lamps under the ember slit, a deep sill and a push bar low on
the nose. Two white sill seams (Rare and up), lit rims (Epic). The heat
scarring is in the plates' dark steel against a darker hull, and the soot
black chamfers. About 4.6 x 2.2 m at model scale, shown at 4.4 m.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bmesh  # noqa: E402
from mathutils import Vector  # noqa: E402

import carkit as K  # noqa: E402

C = K.Curve
L = 4.60
H = L / 2


def lv():
    return K.LEVEL if isinstance(K.LEVEL, int) else 0


def armour(body):
    """The steel plates: three a side on the upper flank, two on the bonnet, one
    on the rear deck, chamfered soot black edges, bolts at the corners."""
    level = lv()
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    nu = {0: 12, 1: 7, 2: 4, 3: 3}[level]
    nv = {0: 5, 1: 3, 2: 2, 3: 2}[level]
    bolts = 4 if level <= 1 else 0
    off = 0.014
    for sx in (1, -1):
        surf = K.flank_surf(sx)
        for y0, y1 in ((-1.92, -1.02), (-0.88, 0.80), (0.95, 1.98)):
            zc0 = K.Z_CREASE(0.5 * (y0 + y1)) + 0.035
            zc1 = K.Z_SHOULDER(0.5 * (y0 + y1)) - 0.075
            K.plate(bm, uvl, surf, y0, y1, zc0, zc1, off=off, mat="wheel_cover", edge="gloss_black", nu=nu, nv=nv,
                    ch=0.012, bolts=bolts)
    top = K.top_surf()
    for x0, x1 in ((0.10, 0.62), (-0.62, -0.10)):
        K.plate(bm, uvl, top, x0, x1, -2.00, -1.02, off=off, mat="wheel_cover", edge="gloss_black", nu=max(3, nu // 2),
                nv=max(3, nv + 2), ch=0.012, bolts=bolts)
    K.plate(bm, uvl, top, -0.62, 0.62, 1.40, 2.08, off=off, mat="wheel_cover", edge="gloss_black", nu=max(3, nu // 2 + 2),
            nv=max(3, nv + 1), ch=0.012, bolts=bolts)
    return K.new_object("armour", bm)


def push_bar(body):
    """A low steel push bar across the nose under the blade, on two stays, with a rubber face."""
    from mathutils.bvhtree import BVHTree
    import bpy
    level = lv()
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    n = {0: 21, 1: 13, 2: 9, 3: 5}[level]
    z = 0.36
    pts = []
    for i in range(n):
        t = -1.0 + 2.0 * i / (n - 1)
        x = 0.86 * t
        hit = bvh.ray_cast(Vector((x, -H - 1.0, z)), Vector((0, 1, 0)))
        y = (hit[0].y if hit[0] is not None else -H) - 0.05
        pts.append((x, y, z))
    loops = [[(x, y - a, z + b) for a, b in ((0.0, 0.055), (0.05, 0.045), (0.05, -0.045), (0.0, -0.055))] for x, y, z in pts]
    K.loft(bm, loops, "satin", uvl, closed=True, cap0=True, cap1=True)
    if level <= 2:
        loops = [[(x, y - 0.05 - a, z + b) for a, b in ((0.0, 0.022), (0.012, 0.018), (0.012, -0.018), (0.0, -0.022))]
                 for x, y, z in pts[1:-1]]
        K.loft(bm, loops, "trim", uvl, closed=True, cap0=True, cap1=True)
    for sx in (1, -1):
        K.box(bm, (sx * 0.50, -H + 0.12, z), (0.07, 0.34, 0.08), "satin", uvl, bevel=0.008 if level <= 1 else 0.0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return K.new_object("push_bar", bm)


K.setup(
    ID="cinder",
    LENGTH=L,
    AXLE_Y=1.45, WHEEL_R=0.40, WHEEL_W=0.32, TRACK_X=0.90, ARCH_R=0.46, ARCH_X=1.20,
    NOSE_ROUND=0.22, TAIL_ROUND=0.10,
    NOSE_SHEAR=(0.50, 0.18), TAIL_SHEAR=(0.25, 0.02),
    DETAIL_OVERRIDE={0: {"stations": 112}, 1: {"stations": 56, "wheel": {"seg": 35}}, 2: {"stations": 40}},
    # low and wide: tall flat flanks, a sloped glacis, a flat deck
    Z_BOTTOM=C([(-H, 0.30), (-2.0, 0.20), (-1.3, 0.17), (1.3, 0.17), (2.0, 0.22), (H, 0.34)]),
    Z_CREASE=C([(-H, 0.56), (H, 0.66)]),
    Z_SHOULDER=C([(-H, 0.70), (-1.9, 0.86), (-1.4, 0.93), (-0.8, 0.94), (0.0, 0.95), (1.0, 0.97), (1.6, 0.99), (H, 0.99)]),
    Z_TOP=C([(-H, 0.68), (-1.9, 0.83), (-1.4, 0.91), (-0.9, 0.925), (0.0, 0.94), (1.0, 0.965), (1.6, 0.985), (H, 0.985)]),
    HALF_W=C([(-H, 1.0), (-1.9, 1.08), (-1.45, 1.10), (-0.8, 1.08), (0.0, 1.07), (0.8, 1.08), (1.45, 1.10), (2.0, 1.09), (H, 1.05)]),
    TUMBLE=C([(-H, 0.20), (0.0, 0.24), (H, 0.20)]),
    UNDER=C([(-H, 0.07), (H, 0.07)]),
    SHOULDER_FILLET=0.06, BOTTOM_FILLET=0.06, TOP_P=3.6, UPPER_BULGE=0.0,
    LOWER_ALL=[0.0, 0.18, 0.30, 0.395, 0.40, 0.52, 0.525, 0.56, 0.60, 0.70, 0.85, 1.0],
    LOWER_KEY=[0.0, 0.395, 0.40, 0.52, 0.525, 0.56, 0.60, 0.70, 1.0],
    SEAMS=[dict(kind="lower", rows=(0.56, 0.60), y0=-0.92, y1=0.94, mat="blade_light")],
    SATIN_FROM=0.70, STEP_ROW=0.705,
    GAPS=[
        dict(kind="st", y=-0.60, a=("outline", 0.0), b=("lower", 0.64)),
        dict(kind="st", y=0.86, a=("outline", 0.0), b=("lower", 0.64)),
        dict(kind="row", at=("lower", 0.64), y0=-0.60, y1=0.86),
    ],
    # canopy: short, armoured, narrow glass
    CAN_Y0=-0.86, CAN_Y1=1.26, CAN_RF=0.30, CAN_RR=0.30,
    CAN_WMID=C([(-0.86, 0.60), (-0.5, 0.68), (0.2, 0.71), (0.9, 0.68), (1.26, 0.56)]),
    CAN_CROWN=C([(-0.86, 0.96), (-0.62, 1.12), (-0.32, 1.24), (0.10, 1.29), (0.70, 1.29), (1.05, 1.21), (1.26, 1.08)]),
    CAN_P=5.0,
    TUB_Y0=-0.76, TUB_Y1=1.16,
    TUB_FLOOR=C([(-0.76, 0.92), (-0.60, 0.64), (-0.44, 0.34), (0.76, 0.34), (0.86, 0.60), (0.96, 0.88), (1.16, 0.94)]),
    CABIN_DY=0.12, CABIN_DZ=0.09, HOOP_Y=0.92, CABIN_CUT_Z=0.56,
    HOOD_EXIT=None,
    TAIL_EXITS=[dict(centre=(sx * 0.56, H + 0.6, 0.48), axis=(0, -1, 0), udir=(1, 0, 0), hu=0.22, hv=0.06,
                     r=0.012, depth=0.045, slats=5) for sx in (1, -1)],
    DIFFUSER_XS=[0.0, 0.26, -0.26, 0.52, -0.52, 0.74, -0.74],
    POD_Y=-0.50, RADAR_Z=0.46, PSENS_X=(-0.66, -0.25, 0.25, 0.66), PSENS_REAR_Z=0.38,
    REFLECTOR=(0.88, 0.40), THIRD_LIGHT_Y=1.32,
    DUST_Z=(0.50, 0.20), MAP_DUST_Z=(0.52, 0.30), TOW_Y=(-H + 0.12, H - 0.06),
    LAMPS=[dict(kind="head", centre=(sx * 0.66, -H - 0.6, 0.625), axis=(0, 1, 0), hu=0.16, hv=0.026, r=0.008,
                depth=0.060, proj=3) for sx in (1, -1)] +
          [dict(kind="tail", centre=(sx * 0.62, H + 0.6, 0.725), axis=(0, -1, 0), hu=0.26, hv=0.036, r=0.010,
                depth=0.055, bar=True) for sx in (1, -1)],
    PLATE=dict(centre=(0.0, H + 0.6, 0.53), axis=(0, -1, 0), hu=0.20, hv=0.05, r=0.008, depth=0.009),
    BADGES=[dict(slot="badge_emblem", centre=(0.0, -H - 0.6, 0.63), axis=(0, 1, 0), hu=0.040, hv=0.022, r=0.009, lift=0.006),
            dict(slot="badge_wordmark", centre=(0.0, H + 0.6, 0.73), axis=(0, -1, 0), hu=0.12, hv=0.016, r=0.004),
            dict(slot="badge_model", centre=(0.0, H + 0.6, 0.665), axis=(0, -1, 0), hu=0.07, hv=0.012, r=0.003)],
    LOOK=dict(name="Cinder (heavy tank, epic, wheels)", maker="stavek", length_m=4.4,
              paints=["#2b2724", "#3e4a3c", "#1c1e22", "#5c1a1a", "#4a4036", "#7d8a91"],
              lights={"nose": "white light blade across the glacis, three projector headlamps a side",
                      "tail": "ember slit across the square tail over two long bar tail lamps",
                      "seams": "two white sill seams (Rare and up)",
                      "wheels": "white lit rims (Epic)"},
              head_note="three projector modules per unit (chrome bowl, dark barrel, lit emitter, domed glass lens) under a lit guide strip",
              brake_note="one round light guide tube per tail unit over a chrome strip",
              note="Shown at 4.4 m (model metres x 4.4 / 4.6). Armour plates are the cover metal (wheel_cover) over the paint."),
    EXTRA_PARTS=[armour, push_bar],
)
K.main()
