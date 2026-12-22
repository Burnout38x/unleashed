"""Builds Ridge, the all terrain car of Unleashed (roster: common, wheels), from code.

Run: blender -b -P make_ridge.py -- [--no-bake] [--only 0,1,2,3] [--no-textures]
Writes games/unleashed/models/ridge/ (four levels and three texture sets) and
art_src/cars/ridge_source.blend. The generator is carkit.py; this file gives
Ridge's numbers, its exposed suspension, its skid plates and its roof light.

Design (DESIGN.md 4A: "raised wedge on exposed long-travel arms, a single roof
light strip"): a wedge body lifted high off the road (0.46 m under the sill),
big wheels set out wide in deep open arches, and between them, in plain view
under the body, the long-travel suspension: an upper and a lower arm to each
wheel's hub carrier, a coil spring over damper standing up into the body, and
dark skid plates under the nose and tail. On the canopy's front edge, one
light strip right across the roof (the look line's single roof light). A
short tail with the ember slit and a lamp unit either side. Common level:
only the nose blade and the tail slit.
Second pass (lead's notes): big wheels flush with flared arches and short
overhangs; a greenhouse with a painted roof, A, B and C pillars and black
window trims over the glass; black cladding sills; deep bumpers front and
rear with tow points, fog lamps, a step and exit slots; plate recess.
About 4.4 x 2.0 x 1.6 m at model scale, shown at 4.25 m.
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


def lv():
    return K.LEVEL if isinstance(K.LEVEL, int) else 0


def suspension(body):
    """At each wheel: an upper and a lower arm (two tubes each, a wishbone) from the
    body's underside to the hub carrier, the carrier itself, and a coil spring over
    a damper from the lower arm up into the arch. Fixed to the body (they do not
    steer or spin), so they stop short of the wheel."""
    level = lv()
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    sides = {0: 10, 1: 7, 2: 5, 3: 4}[level]
    xin = 0.36
    xhub = K.TRACK_X - K.WHEEL_W * 0.5 - 0.10        # the carrier, inside the wheel's back face
    zc = K.WHEEL_R
    for sx in (1, -1):
        for cy in (-K.AXLE_Y, K.AXLE_Y):
            for zi, zo, r in ((K.Z_BOTTOM(cy) + 0.07, zc + 0.13, 0.020), (0.27, zc - 0.13, 0.024)):
                for dy in (-0.20, 0.20):
                    K.tube(bm, [(sx * xin, cy + dy, zi), (sx * xhub, cy + dy * 0.15, zo)], r, sides, "satin", uvl)
                # the ball joint at the carrier
                K.tube(bm, [(sx * (xhub - 0.03), cy, zo), (sx * (xhub + 0.02), cy, zo)], r * 1.8, sides, "metal", uvl)
            # the carrier: an upright from the lower to the upper joint
            K.tube(bm, [(sx * (xhub + 0.01), cy, zc - 0.15), (sx * (xhub + 0.01), cy, zc + 0.15)], 0.030, sides, "satin", uvl)
            # coil over damper: from the lower arm up and in to the body
            a = Vector((sx * (xhub - 0.10), cy + 0.06, 0.30))
            b = Vector((sx * (xin + 0.12), cy + 0.06, K.Z_BOTTOM(cy) + 0.30))
            K.tube(bm, [a, b], 0.018, sides, "metal", uvl)
            K.tube(bm, [a.lerp(b, 0.45), b], 0.032, sides, "satin", uvl)
            if level <= 2:
                turns, nper = 7, {0: 10, 1: 6, 2: 4}[level]
                ax = (b - a).normalized()
                u = ax.orthogonal().normalized()
                w = ax.cross(u)
                pts = []
                for i in range(turns * nper + 1):
                    t = i / (turns * nper)
                    ang = 2 * math.pi * turns * t
                    pts.append(a.lerp(b, 0.08 + 0.80 * t) + (u * math.cos(ang) + w * math.sin(ang)) * 0.052)
                K.tube(bm, pts, 0.0075, 5 if level <= 1 else 4, "metal", uvl)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return K.new_object("suspension", bm)


def skid_plates(body):
    """Dark steel skid plates under the nose and the tail, on the body's underside."""
    level = lv()
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    nx = {0: 8, 1: 5, 2: 3, 3: 2}[level]
    for y0, y1, z0, z1 in ((-H + 0.06, -K.AXLE_Y + 0.12, 0.43, 0.42), (K.AXLE_Y + 0.10, H - 0.06, 0.42, 0.45)):
        loops = []
        for i in range(nx):
            t = i / (nx - 1)
            y = y0 + (y1 - y0) * t
            z = z0 + (z1 - z0) * t
            w = 0.56
            loops.append([(w, y, z + 0.02), (w - 0.03, y, z - 0.01), (-w + 0.03, y, z - 0.01), (-w, y, z + 0.02)])
        K.loft(bm, loops, "metal", uvl, closed=True, cap0=True, cap1=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return K.new_object("skid_plates", bm)


def greenhouse(body):
    """Roof and pillars over the glass: a painted roof panel with a black window trim round
    it, A, B and C pillars down each side, so the glass reads as windscreen, side windows
    and rear window, not one bubble."""
    level = lv()
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    nu = {0: 20, 1: 10, 2: 6, 3: 3}[level]
    nv = {0: 10, 1: 6, 2: 4, 3: 2}[level]
    K.plate(bm, uvl, K.glass_surf(1.0), -0.30, 1.50, -0.80, 0.80, off=0.016, mat="paint", edge="gloss_black",
            nu=nu, nv=nv, ch=0.014)
    for sx in (1, -1):
        surf = K.glass_surf(sx)
        for y0, y1, a0, n in ((-0.62, -0.30, 0.90, 5), (0.36, 0.50, 0.80, 3), (1.10, 1.62, 0.80, 6)):
            K.plate(bm, uvl, surf, y0, y1, a0, 1.0, off=0.012, mat="paint", edge="gloss_black",
                    nu=max(2, n if level <= 1 else 2), nv=max(2, nv // 2), ch=0.010)
    return K.new_object("greenhouse", bm)


def cladding(body):
    """Black cladding along each sill between the arches, and flares round every arch."""
    level = lv()
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    nu = {0: 14, 1: 7, 2: 4, 3: 2}[level]
    for sx in (1, -1):
        K.plate(bm, uvl, K.flank_surf(sx), -K.AXLE_Y + K.ARCH_R + 0.07, K.AXLE_Y - K.ARCH_R - 0.07, 0.47, 0.62,
                off=0.016, mat="satin", edge="satin", nu=nu, nv=3, ch=0.012)
    o = K.new_object("sills", bm)
    return K.join([o, K.arch_flares(body, width=0.10, out=0.045, mat="satin")], "cladding")


def bumpers(body):
    """Deep bumpers: a satin beam wrapped round the nose with tow points and two fog
    lamps, a dark lower valance; at the tail a beam with a ribbed step, two exit slots
    and a tow hitch."""
    from mathutils.bvhtree import BVHTree
    import bpy
    level = lv()
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    n = {0: 31, 1: 17, 2: 11, 3: 7}[level]
    seg = {0: 16, 1: 10, 2: 8, 3: 6}[level]
    for fwd, zc, hh in ((-1.0, 0.60, 0.075), (1.0, 0.63, 0.080)):
        o = Vector((0.0, fwd * 1.3, zc))
        pts = []
        for i in range(n):
            t = -1.0 + 2.0 * i / (n - 1)
            th = math.radians(60.0) * math.copysign(abs(t) ** 0.8, t)
            d = Vector((math.sin(th), fwd * math.cos(th), 0.0))
            hit = bvh.ray_cast(o + d * 3.0, -d)
            p = hit[0].copy() if hit[0] is not None else o + d
            p.z = zc
            pts.append((p, d))
        dd = 0.085
        loops = [[tuple(p + d * (u - 0.01) + Vector((0, 0, w))) for u, w in ((dd, hh), (-0.01, hh), (-0.01, -hh), (dd, -hh))]
                 for p, d in pts]
        K.loft(bm, loops, "satin", uvl, closed=True, cap0=True, cap1=True)
        # the dark lower valance under the beam
        loops = [[tuple(p + d * (u - 0.03) + Vector((0, 0, w))) for u, w in ((0.05, -hh), (-0.02, -hh), (-0.02, -hh - 0.05), (0.035, -hh - 0.05))]
                 for p, d in pts[2:-2]]
        K.loft(bm, loops, "gloss_black", uvl, closed=True, cap0=True, cap1=True)
        mid = pts[n // 2]
        face_y = mid[0].y + fwd * (dd - 0.01)
        if fwd < 0:
            for sx in (1, -1):
                # tow points
                K.box(bm, (sx * 0.30, face_y - 0.03, zc - 0.02), (0.05, 0.07, 0.035), "metal", uvl,
                      bevel=0.006 if level <= 1 else 0.0)
                # fog lamps set into the beam: a chrome ring, a lit disc behind glass
                c = Vector((sx * 0.62, face_y + 0.004, zc + 0.01))
                if level <= 2:
                    K._lathe(bm, uvl, c, Vector((0, 1, 0)), Vector((1, 0, 0)), Vector((0, 0, 1)),
                             [(0.052, 0.0, "gloss_black"), (0.048, 0.006, "metal"), (0.040, 0.004, "lights_on"),
                              (0.040, 0.0045, "glass"), (0.02, 0.010, "glass")], seg, close=True)
        else:
            if level <= 1:
                for k in range(7):
                    x = -0.30 + 0.60 * k / 6
                    K.box(bm, (x, face_y - 0.04, zc + hh + 0.004), (0.022, 0.08, 0.008), "metal", uvl)
            for sx in (1, -1):
                # exit slots in the beam's lower face, with two slats
                K.box(bm, (sx * 0.56, face_y + 0.002, zc - 0.035), (0.20, 0.012, 0.045), "gloss_black", uvl)
                if level <= 1:
                    for dz in (-0.012, 0.012):
                        K.box(bm, (sx * 0.56, face_y + 0.006, zc - 0.035 + dz), (0.19, 0.008, 0.006), "metal", uvl)
            # tow hitch
            K.tube(bm, [(0.0, face_y - 0.05, zc - hh - 0.03), (0.0, face_y + 0.10, zc - hh - 0.03)], 0.025, seg, "satin", uvl)
            K.tube(bm, [(0.0, face_y + 0.10, zc - hh - 0.03), (0.0, face_y + 0.10, zc - hh + 0.03)], 0.022, seg, "metal", uvl)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return K.new_object("bumpers", bm)


def roof_light(body):
    """The single roof light strip: a slim satin housing on the roof's front edge, its
    forward face one white light strip under a clear lens."""
    level = lv()
    bm = bmesh.new()
    uvl = K.uv_layer(bm)
    n = {0: 15, 1: 9, 2: 5, 3: 3}[level]
    y = -0.27
    span = 0.56
    pts = []
    for i in range(n):
        t = -1.0 + 2.0 * i / (n - 1)
        x = span * t
        zc = K.canopy_surface_z(x * 0.98, y) + 0.016 + 0.034
        pts.append((x, y, zc))
    loops = [[(x, yy + a, z + b) for a, b in ((-0.030, 0.022), (0.050, 0.018), (0.050, -0.022), (-0.030, -0.024))]
             for x, yy, z in pts]
    K.loft(bm, loops, "satin", uvl, closed=True, cap0=True, cap1=True)
    loops = [[(x, yy - 0.031 - a, z + b) for a, b in ((0.0, 0.014), (0.006, 0.011), (0.006, -0.012), (0.0, -0.015))]
             for x, yy, z in pts[1:-1]]
    K.loft(bm, loops, "blade_light", uvl, closed=True, cap0=True, cap1=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return K.new_object("roof_light", bm)


K.setup(
    ID="ridge",
    LENGTH=L,
    AXLE_Y=1.47, WHEEL_R=0.41, WHEEL_W=0.31, TRACK_X=0.83, ARCH_R=0.47, ARCH_X=1.15,
    WHEEL_SLOTS=(6, 0.36),
    NOSE_ROUND=0.20, TAIL_ROUND=0.10,
    NOSE_SHEAR=(0.40, 0.14), TAIL_SHEAR=(0.22, 0.02),
    DETAIL_OVERRIDE={0: {"stations": 104}, 1: {"stations": 46, "wheel": {"seg": 36}}, 2: {"stations": 38}},
    # a raised wedge: high sills, short overhangs, one crease rising to the tail
    Z_BOTTOM=C([(-H, 0.58), (-1.95, 0.48), (-1.45, 0.44), (1.45, 0.44), (1.95, 0.49), (H, 0.58)]),
    Z_CREASE=C([(-H, 0.80), (H, 0.88)]),
    Z_SHOULDER=C([(-H, 0.95), (-1.9, 1.02), (-1.45, 1.045), (-0.8, 1.04), (0.0, 1.05), (1.0, 1.07), (1.8, 1.075), (H, 1.06)]),
    Z_TOP=C([(-H, 0.93), (-1.9, 1.00), (-1.45, 1.03), (-0.9, 1.025), (0.0, 1.04), (1.0, 1.06), (1.8, 1.07), (H, 1.055)]),
    HALF_W=C([(-H, 0.90), (-1.9, 0.955), (-1.45, 0.965), (-0.8, 0.95), (0.0, 0.945), (0.8, 0.95), (1.45, 0.965), (1.9, 0.955), (H, 0.93)]),
    TUMBLE=C([(-H, 0.10), (0.0, 0.11), (H, 0.10)]),
    UNDER=C([(-H, 0.06), (H, 0.06)]),
    SHOULDER_FILLET=0.08, BOTTOM_FILLET=0.06, TOP_P=3.4, UPPER_BULGE=0.008,
    GAPS=[
        # bonnet, a fuel flap, front and rear doors with their sill line, the tailgate
        dict(kind="st", y=-0.78, a=("top", 0.0), b=("upper", 0.88)),
        dict(kind="row", at=("upper", 0.88), y0=-2.30, y1=-0.78),
        dict(kind="st", y=-0.64, a=("outline", 0.0), b=("lower", 0.55)),
        dict(kind="st", y=0.42, a=("outline", 0.0), b=("lower", 0.55)),
        dict(kind="st", y=0.48, a=("outline", 0.0), b=("lower", 0.55)),
        dict(kind="st", y=1.16, a=("outline", 0.0), b=("lower", 0.55)),
        dict(kind="row", at=("lower", 0.55), y0=-0.64, y1=1.16),
        dict(kind="st", y=1.34, a=("upper", 0.80), b=("upper", 0.45)),
        dict(kind="st", y=1.46, a=("upper", 0.80), b=("upper", 0.45)),
        dict(kind="row", at=("upper", 0.80), y0=1.34, y1=1.46),
        dict(kind="row", at=("upper", 0.45), y0=1.34, y1=1.46),
        dict(kind="st", y=1.80, a=("top", 0.0), b=("upper", 0.90)),
    ],
    # glass: an upright cabin under a flat roof (roof, pillars and trims laid over it)
    CAN_Y0=-0.74, CAN_Y1=1.68, CAN_RF=0.20, CAN_RR=0.16,
    CAN_WMID=C([(-0.74, 0.70), (-0.5, 0.77), (0.2, 0.79), (1.0, 0.785), (1.45, 0.75), (1.68, 0.68)]),
    CAN_CROWN=C([(-0.74, 1.10), (-0.56, 1.27), (-0.36, 1.43), (-0.16, 1.495), (0.30, 1.515), (1.20, 1.51),
                 (1.48, 1.46), (1.68, 1.30)]),
    CAN_P=7.0,
    TUB_Y0=-0.64, TUB_Y1=1.56,
    TUB_FLOOR=C([(-0.64, 1.08), (-0.50, 0.82), (-0.36, 0.60), (1.10, 0.60), (1.22, 0.84), (1.36, 1.06), (1.56, 1.10)]),
    CABIN_DY=0.12, CABIN_DZ=0.33, HOOP_Y=0.95, CABIN_CUT_Z=0.80,
    HOOD_EXIT=dict(centre=(0.0, -1.42, 2.5), axis=(0, 0, -1), udir=(1, 0, 0), hu=0.24, hv=0.055, r=0.02, depth=0.022),
    TAIL_EXITS=[],
    SPLITTER=False, DIFFUSER=False,
    POD_Y=-0.58, RADAR_Z=0.775, PSENS_X=(-0.52, -0.2, 0.2, 0.52), PSENS_REAR_Z=0.56,
    REFLECTOR=(0.82, 0.70), THIRD_LIGHT_Y=1.86,
    DUST_Z=(0.80, 0.30), MAP_DUST_Z=(0.82, 0.40), TOW_Y=(-H + 0.12, H - 0.08),
    LAMPS=[dict(kind="head", centre=(sx * 0.61, -H - 0.6, 0.872), axis=(0, 1, 0), hu=0.17, hv=0.042, r=0.010,
                depth=0.065, proj=2) for sx in (1, -1)] +
          [dict(kind="tail", centre=(sx * 0.65, H + 0.6, 0.795), axis=(0, -1, 0), hu=0.16, hv=0.058, r=0.012,
                depth=0.055, bar=True) for sx in (1, -1)],
    PLATE=dict(centre=(0.0, H + 0.6, 0.745), axis=(0, -1, 0), hu=0.21, hv=0.052, r=0.008, depth=0.012),
    BADGES=[dict(slot="badge_emblem", centre=(0.0, -H - 0.6, 0.885), axis=(0, 1, 0), hu=0.040, hv=0.022, r=0.009, lift=0.006),
            dict(slot="badge_wordmark", centre=(0.0, H + 0.6, 0.915), axis=(0, -1, 0), hu=0.12, hv=0.014, r=0.004),
            dict(slot="badge_model", centre=(0.0, H + 0.6, 0.836), axis=(0, -1, 0), hu=0.065, hv=0.010, r=0.003)],
    LOOK=dict(name="Ridge (all terrain, common, wheels)", maker="nimway", length_m=4.25,
              paints=["#c46a1c", "#3e5a3c", "#b9b4a8", "#2b2f36", "#1c3f7a", "#8c1d24"],
              lights={"nose": "white light blade across the nose, projector headlamps either side, fog lamps in the bumper",
                      "tail": "ember slit across the tail over two tall bar lamp units",
                      "roof": "one white light strip across the front edge of the roof",
                      "wheels": "white lit rims"},
              head_note="two projector modules per unit (chrome bowl, dark barrel, lit emitter, domed glass lens) under a lit guide strip; two fog lamps in the front bumper",
              brake_note="one round light guide tube per tail unit over a chrome strip",
              note="Shown at 4.25 m (model metres x 4.25 / 4.4). The suspension arms are fixed to the body; the wheel nodes steer and spin inside them."),
    EXTRA_PARTS=[suspension, skid_plates, greenhouse, cladding, bumpers, roof_light],
)
K.main()
