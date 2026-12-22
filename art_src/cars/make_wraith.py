"""Builds Wraith, the late braker of Unleashed (roster: epic, wheels), from code.

Run: blender -b -P make_wraith.py -- [--no-bake] [--only 0,1,2,3] [--no-textures]
Writes games/unleashed/models/wraith/ (four levels and three texture sets) and
art_src/cars/wraith_source.blend. The generator is carkit.py; this file gives
Wraith's numbers and its tail blade.

Design (DESIGN.md 4A: "black glass wedge on blade wheels, one thin seam"): a
low, sharp wedge whose glass runs from the short nose almost to the tail, so
from above and behind it reads as one dark glass slab on a black body. One
straight crease rises from the nose to the cut off tail; the flanks tuck in
hard above it (more tumblehome than Blade). The rear is the car's face: a
square, high tail with the ember slit across its full width, two bar tail
lamp units that meet in the middle as one black light band under it, a deep diffuser, and a thin tail blade on two swan neck
stays whose trailing edge is a third brake light. Wheels with ten thin blade
slots (the "blade wheels"), lit rims (Epic), two white sill seams (Rare and
up), the single thin seam the look line names. Projector headlamps in deep
housings either side of the nose blade. About 4.6 x 2.0 x 1.13 m at model
scale, shown at 4.45 m. No grille, no round lamps, no badge but its own.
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


def tail_blade(body):
    """The tail blade: a thin wing across the tail on two swan neck stays rising from
    the deck, its trailing edge a lit brake strip (the third brake light)."""
    from mathutils.bvhtree import BVHTree
    import bpy
    level = lv()
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    ns = {0: 15, 1: 9, 2: 5, 3: 3}[level]
    sec = {0: 14, 1: 10, 2: 6, 3: 6}[level]
    y_le, z_w, span = H - 0.34, 1.035, 0.74
    path, chord, thick, cd = [], [], [], []
    for i in range(ns):
        t = -1.0 + 2.0 * i / (ns - 1)
        x = span * t
        # a slight droop at the tips (end plates read in the silhouette)
        z = z_w - 0.03 * abs(t) ** 3
        path.append((x, y_le + 0.03 * abs(t) ** 2, z))
        chord.append(0.23 - 0.04 * abs(t) ** 2)
        thick.append(0.026)
        cd.append((0.0, 1.0, 0.10))
    K.foil(bm, uvl, path, chord, thick, cd, "gloss_black", te_mat="brake" if level <= 2 else None, n_sec=sec)
    # end plates
    for sx in (1, -1):
        x = sx * (span + 0.004)
        K.box(bm, (x, y_le + 0.15, z_w - 0.035), (0.012, 0.30, 0.11), "gloss_black", uvl,
              bevel=0.004 if level <= 1 else 0.0, segs=1)
    # swan neck stays: from the deck up and over to the wing's underside
    nk = {0: 9, 1: 6, 2: 4, 3: 3}[level]
    for sx in (1, -1):
        x = sx * 0.46
        hit = bvh.ray_cast(Vector((x, H - 0.30, 2.0)), Vector((0, 0, -1)))
        zd = hit[0].z if hit[0] is not None else 0.88
        loops = []
        for i in range(nk):
            t = i / (nk - 1)
            y = H - 0.30 + 0.06 * math.sin(math.pi * 0.5 * t) - 0.02
            z = zd - 0.01 + (z_w - 0.012 - (zd - 0.01)) * t
            hw = 0.010 - 0.003 * t
            hl = 0.075 - 0.025 * t
            # a lens section: a thin aerofoil stay, not a flat strap
            loops.append([(x, y - hl, z), (x + hw * 0.7, y - hl * 0.5, z), (x + hw, y, z), (x + hw * 0.6, y + hl * 0.6, z),
                          (x, y + hl, z), (x - hw * 0.6, y + hl * 0.6, z), (x - hw, y, z), (x - hw * 0.7, y - hl * 0.5, z)])
        K.loft(bm, loops, "gloss_black", uvl, closed=True, cap0=True, cap1=True)
        # a foot plate where the stay meets the deck
        K.box(bm, (x, H - 0.31, zd - 0.006), (0.04, 0.17, 0.012), "gloss_black", uvl, bevel=0.004 if level <= 1 else 0.0)
    # the ducktail lip along the tail's top edge: a small gloss black aerofoil that kicks up
    nl = {0: 17, 1: 9, 2: 5, 3: 3}[level]
    lip = []
    for i in range(nl):
        t = -1.0 + 2.0 * i / (nl - 1)
        x = 0.84 * t
        hit = bvh.ray_cast(Vector((x, H - 0.06, 2.0)), Vector((0, 0, -1)))
        z = (hit[0].z if hit[0] is not None else 0.88) - 0.004
        lip.append((x, H - 0.10, z))
    K.foil(bm, uvl, lip, 0.13, 0.018, (0.0, 1.0, 0.22), "gloss_black", n_sec={0: 10, 1: 8, 2: 6, 3: 6}[level])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return K.new_object("tail_blade", bm)


def side_blades(body):
    """A thin gloss black blade along each sill ahead of the rear wheel: the air
    inlet to the rear brakes, a dark slot with vanes behind it."""
    from mathutils.bvhtree import BVHTree
    import bpy
    level = lv()
    if level >= 3:
        return None
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    y0, y1 = 0.35, K.AXLE_Y - K.ARCH_R - 0.03
    ny = {0: 10, 1: 6, 2: 3}[level]
    for sx in (1, -1):
        loops = []
        for i in range(ny):
            t = i / (ny - 1)
            y = y0 + (y1 - y0) * t
            z = 0.36 + 0.06 * t
            hit = bvh.ray_cast(Vector((sx * 2.0, y, z)), Vector((-sx, 0, 0)))
            x = abs(hit[0].x) if hit[0] is not None else 0.95
            dz = 0.010 + 0.028 * math.sin(math.pi * t) ** 0.6
            loops.append([(sx * (x - 0.004), y, z + dz), (sx * (x + 0.022), y, z + dz * 0.7),
                          (sx * (x + 0.022), y, z - dz * 0.7), (sx * (x - 0.004), y, z - dz)])
        K.loft(bm, loops, "gloss_black", uvl, closed=True, cap0=True, cap1=True, flip=(sx < 0))
        if level <= 1:
            for k in range(5):
                y = y0 + (y1 - y0) * (0.35 + 0.12 * k)
                z = 0.36 + 0.06 * (0.35 + 0.12 * k)
                hit = bvh.ray_cast(Vector((sx * 2.0, y, z)), Vector((-sx, 0, 0)))
                x = abs(hit[0].x) if hit[0] is not None else 0.95
                K.box(bm, (sx * (x + 0.012), y, z), (0.012, 0.006, 0.045), "satin", uvl)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return K.new_object("side_blades", bm)


K.setup(
    ID="wraith",
    LENGTH=L,
    AXLE_Y=1.42, WHEEL_R=0.375, WHEEL_W=0.28, TRACK_X=0.83, ARCH_R=0.43, ARCH_X=1.13,
    WHEEL_SLOTS=(10, 0.30),
    NOSE_ROUND=0.30, TAIL_ROUND=0.10,
    NOSE_SHEAR=(0.62, 0.20), TAIL_SHEAR=(0.32, 0.03),
    DETAIL_OVERRIDE={0: {"stations": 128, "wheel": {"seg": 60}}, 1: {"stations": 62, "wheel": {"seg": 40}},
                     2: {"stations": 50}},
    # a sharp wedge: a low nose, one straight crease rising to a high cut tail
    Z_BOTTOM=C([(-H, 0.25), (-1.95, 0.16), (-1.2, 0.125), (1.2, 0.125), (1.9, 0.18), (H, 0.34)]),
    Z_CREASE=C([(-H, 0.41), (H, 0.67)]),
    Z_SHOULDER=C([(-H, 0.53), (-1.9, 0.665), (-1.45, 0.775), (-1.0, 0.76), (0.0, 0.765), (0.9, 0.83),
                  (1.45, 0.90), (2.0, 0.925), (H, 0.915)]),
    Z_TOP=C([(-H, 0.51), (-1.9, 0.625), (-1.45, 0.715), (-1.15, 0.70), (-0.9, 0.665), (0.6, 0.67),
             (1.25, 0.82), (1.8, 0.885), (H, 0.90)]),
    HALF_W=C([(-H, 0.86), (-1.9, 0.95), (-1.45, 0.98), (-0.9, 0.945), (0.0, 0.925), (0.9, 0.965),
              (1.45, 1.0), (2.0, 0.99), (H, 0.955)]),
    TUMBLE=C([(-H, 0.13), (-1.0, 0.17), (0.0, 0.20), (1.0, 0.18), (H, 0.14)]),
    UNDER=C([(-H, 0.07), (H, 0.08)]),
    SHOULDER_FILLET=0.085, BOTTOM_FILLET=0.06, TOP_P=2.6, UPPER_BULGE=0.010,
    # lower side rows: the two white sill seams (Rare and up) at 0.56..0.60
    LOWER_ALL=[0.0, 0.18, 0.30, 0.395, 0.40, 0.52, 0.525, 0.56, 0.60, 0.70, 0.85, 1.0],
    LOWER_KEY=[0.0, 0.395, 0.40, 0.52, 0.525, 0.56, 0.60, 0.70, 1.0],
    SEAMS=[dict(kind="lower", rows=(0.56, 0.60), y0=-1.05, y1=1.02, mat="blade_light")],
    GAPS=[
        # front clamshell
        dict(kind="st", y=-1.20, a=("top", 0.0), b=("upper", 0.88)),
        dict(kind="row", at=("upper", 0.88), y0=-2.50, y1=-1.20),
        # doors
        dict(kind="st", y=-0.92, a=("outline", 0.0), b=("lower", 0.64)),
        dict(kind="st", y=0.74, a=("outline", 0.0), b=("lower", 0.64)),
        dict(kind="row", at=("lower", 0.64), y0=-0.92, y1=0.74),
        # rear clamshell behind the door, over the rear arch
        dict(kind="st", y=0.84, a=("upper", 0.88), b=("lower", 0.64)),
        # tail deck service panel behind the glass
        dict(kind="st", y=1.98, a=("top", 0.0), b=("top", 0.78)),
        dict(kind="st", y=2.22, a=("top", 0.0), b=("top", 0.78)),
        dict(kind="row", at=("top", 0.78), y0=1.98, y1=2.22),
    ],
    # glass: one long dark slab from the short nose almost to the tail
    CAN_Y0=-1.16, CAN_Y1=1.94, CAN_RF=0.40, CAN_RR=0.34,
    CAN_WMID=C([(-1.16, 0.60), (-0.70, 0.70), (-0.20, 0.735), (0.50, 0.725), (1.10, 0.66), (1.55, 0.56), (1.94, 0.44)]),
    CAN_CROWN=C([(-1.16, 0.68), (-0.86, 0.85), (-0.52, 0.995), (-0.15, 1.09), (0.25, 1.125), (0.70, 1.105),
                 (1.15, 1.04), (1.55, 0.975), (1.94, 0.925)]),
    CAN_P=3.1,
    TUB_Y0=-0.98, TUB_Y1=1.30,
    TUB_FLOOR=C([(-0.98, 0.64), (-0.76, 0.44), (-0.54, 0.24), (0.52, 0.24), (0.64, 0.40), (0.74, 0.60), (1.30, 0.70)]),
    CABIN_DY=-0.02, CABIN_DZ=-0.01, HOOP_Y=0.66, CABIN_CUT_Z=0.45,
    HOOD_EXIT=dict(centre=(0.0, -1.62, 2.5), axis=(0, 0, -1), udir=(1, 0, 0), hu=0.24, hv=0.06, r=0.02, depth=0.020),
    TAIL_EXITS=[dict(centre=(sx * 0.60, H + 0.6, 0.57), axis=(0, -1, 0), udir=(1, 0, 0), hu=0.17, hv=0.048,
                     r=0.014, depth=0.040, slats=4) for sx in (1, -1)],
    DIFFUSER_XS=[0.0, 0.20, -0.20, 0.40, -0.40, 0.58, -0.58],
    POD_Y=-0.66, RADAR_Z=0.30, PSENS_X=(-0.52, -0.2, 0.2, 0.52), PSENS_REAR_Z=0.44,
    REFLECTOR=(0.76, 0.46), THIRD_LIGHT_Y=1.90,
    DUST_Z=(0.42, 0.10), MAP_DUST_Z=(0.46, 0.30), TOW_Y=(-H + 0.12, H - 0.06),
    # projector headlamps in deep housings; bar tail lamps under the slit
    LAMPS=[dict(kind="head", centre=(sx * 0.60, -H - 0.6, 0.468), axis=(0, 1, 0), hu=0.15, hv=0.030, r=0.010,
                depth=0.060, proj=2) for sx in (1, -1)] +
          [dict(kind="tail", centre=(sx * 0.405, H + 0.6, 0.735), axis=(0, -1, 0), hu=0.395, hv=0.038, r=0.012,
                depth=0.055, bar=True) for sx in (1, -1)],
    PLATE=dict(centre=(0.0, H + 0.6, 0.562), axis=(0, -1, 0), hu=0.21, hv=0.046, r=0.008, depth=0.009),
    BADGES=[dict(slot="badge_emblem", centre=(0.0, -H - 0.6, 0.475), axis=(0, 1, 0), hu=0.040, hv=0.016, r=0.008, lift=0.005),
            dict(slot="badge_wordmark", centre=(0.0, H + 0.6, 0.656), axis=(0, -1, 0), hu=0.10, hv=0.011, r=0.004),
            dict(slot="badge_model", centre=(0.0, H + 0.6, 0.629), axis=(0, -1, 0), hu=0.055, hv=0.009, r=0.003)],
    LOOK=dict(name="Wraith (late braker, epic, wheels)", maker="tarne", length_m=4.45,
              paints=["#121418", "#2b2f36", "#3a3f46", "#5c1a1a", "#1c3f7a", "#b9b4a8"],
              lights={"nose": "white light blade across the low nose, projector headlamps either side",
                      "tail": "ember slit across the full width of the high tail; the tail blade's trailing edge is a third brake light",
                      "seams": "two white sill seams (Rare and up): the one thin seam of the look line",
                      "wheels": "white lit rims (Epic) on ten slot blade wheels"},
              head_note="two projector modules per unit (chrome bowl, dark barrel, lit emitter, domed glass lens) under a lit guide strip",
              brake_note="one round light guide tube per tail unit over a chrome strip, and the tail blade's trailing edge",
              note="Shown at 4.45 m (model metres x 4.45 / 4.6)."),
    EXTRA_PARTS=[tail_blade, side_blades],
)
K.main()
