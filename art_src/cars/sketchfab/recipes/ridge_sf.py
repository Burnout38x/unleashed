"""Ridge from "Sci - Fi Buggy" by TiyaMakes (CC BY). Kept: the author's body, tub and roll cage, the exposed front and
rear suspension (it stays with the body), the motor, the seats and the author's rims on the game's own fat treaded tyres.
Left out: the stray two triangle part (.Aircraft_055), the projected decals (Examples_*) and the small patch panels
on the hood (main body_Atlas).

The source is a very wide buggy (track 0.6 of its length) with the wheels at its very ends. The game wants a car
inside a coupe's box (track under 1.75 m, width under 2.2 m), so the recipe moves parts before it narrows anything
(SHAPE): the body keeps 0.86 of its width and 0.93 of its height; the wheel groups come inboard on shortened arms
(track 1.73 m), the front pods follow their wheels, and the tyres grow to 0.40 m wide; the wheel groups also move
along the body (front back, rear forward) so the wheelbase fits. Where a tyre now runs under the body, the body's
lower side is tucked in over the tyre's height only, so the wide upper body overhangs the wheel like a fender.
The source has no head lamps and no glass: the recipe models projector lamps and a lit strip on the nose, a small wind
deflector on the cowl and a bolted roof panel on the cage with a light bar (EXTRAS), so the driver has a roof overhead."""
import math
import numpy as np
from mathutils import Vector

HINTS = {"roster_id": "ridge", "note": "Ridge, from a Sketchfab model by TiyaMakes (CC BY). Written by art_src/cars/sketchfab/tools/sf_build.py.",
         "length_m": 4.2, "paint_default": "#5b6470", "maker": "kelvane", "model_cell": "model_ridge", "rim_ratio": 0.64,
         "wheel_design": {"spokes": 6, "split": False}, "arch_gap": 0.03, "crease_deg": 38,
         "tyre_tread": {"blocks": 34, "depth": 0.022}}
BELT, LIGHT_Z, WS_BASE_Y = 0.90, 0.55, -0.95
ARCH = False
TWO_SIDED = [((-0.6, -2.2, 0.25), (0.6, -1.75, 0.61))]   # the nose wedge's recess walls: seen from both sides
SB, SZ, G = 0.86, 0.93, -3.19           # body width kept, height kept (about the ground)
DY_F, DY_R = 0.90, -1.10                # the wheel groups move along the body (source units)
WC = {"f": (1.75, -0.70, 7.66, 1.58), "r": (20.47, -0.70, 7.48, 1.96)}   # source wheel centre y, z, x, tyre width
K = 4.2 / 24.73                          # metres per source unit once the car is 4.2 m long
XC = 0.865 / K                           # new wheel centre x (track 1.73 m)
TW = 0.40 / K                            # new tyre width (0.40 m)
XLIM = 3.75                              # body half width allowed beside a tyre (its inner face is at XC - TW / 2)
KNEE = 3.0                               # the tuck starts here and brings the widest point (6.70 source) to XLIM
TYRE = {"tyre_Material.007_0": "f", "rims_rims_0": "f", "tyre back_Material.007_0": "r", "rim back_rims_0": "r"}


def group(n):
    if n in TYRE: return "wheel_" + TYRE[n]
    if n.startswith("fender_"): return "pod_f"
    if n.startswith(("front suspension", "fender bar 2")) or n.endswith(".008_Atlas_Atlas_0"): return "f"
    if n.startswith(("rear suspension", "motor_")) or n.endswith(".003_Atlas_Atlas_0"): return "r"
    return "body"


def SHAPE(n, co):
    g = group(n); out = co.copy(); sx = np.sign(co[:, 0]); ax = np.abs(co[:, 0])
    out[:, 2] = G + (co[:, 2] - G) * SZ
    if g == "body":
        x = SB * ax; w = np.zeros(len(co))
        for a in "fr":
            yc = WC[a][0] + (DY_F if a == "f" else DY_R); r = 2.49 * SZ
            w = np.maximum(w, np.clip((r + 0.5 - np.abs(co[:, 1] - yc)) / 0.5, 0, 1))
        w *= np.clip((2.4 - co[:, 2]) / 0.8, 0, 1)          # only up to a little over the tyre's top
        # a soft knee, not a clamp: the order of the points across the car is kept, so no panel folds over another
        # (a clamp at XLIM crushed the nose's lower sides into skewed, overlapping panels with gaps between them)
        tuck = np.where(x > KNEE, KNEE + (x - KNEE) * (XLIM - KNEE) / (SB * 6.70 - KNEE), x)
        out[:, 0] = sx * (x * (1 - w) + tuck * w)
        return out
    a = g[-1]; yc, zc, xc, tw = WC[a]; dy = DY_F if a == "f" else DY_R
    if g.startswith("wheel_") or g == "pod_f":
        out[:, 0] = sx * (XC + (ax - xc) * TW / tw)
        out[:, 1] = yc + dy + (co[:, 1] - yc) * (SZ if g.startswith("wheel_") else 1.0)
        return out
    # arms: the inner mounts stay on the body, the outer ends reach the new hub
    out[:, 0] = sx * np.where(ax < 2.0, SB * ax, SB * 2.0 + (ax - 2.0) * (XC - SB * 2.0) / (xc - 2.0))
    out[:, 1] = co[:, 1] + dy
    return out


RIM = ["rim back_rims_0"]
RIM_REPLACES = ("wheel_cover", "metal")
BEAD_RING = True             # closes the step between the tyre bead and the rim edge    # the game's barrel and dark well stay behind the author's rim: no gap to see through
RIM_N = {"top": 8000, 0: 2900, 1: 900, 2: 420, 3: 150}


def rim_faces(c):
    """The author's bronze centre wheel only (slots, bolt ring, hub): the carbon aero disc round it is left out, and
    the centre is scaled up to meet the tyre's bead."""
    yc, zc = WC["r"][0] + DY_R, G + (WC["r"][1] - G) * SZ
    return np.hypot(c[:, 1] - yc, c[:, 2] - zc) < 0.66 * 1.91 * SZ


def rim_slot(rf, x):
    """The author's dark rim: a thin bright lip at the bead, dark face and slots, a metal hub."""
    return "wheel_cover" if rf > 0.94 else "metal" if rf < 0.22 else "gloss_black"


DETAIL = ["main body_main body_0", "fender_main body_0"]   # the body's roughness map (wear); it has no normal map
DETAIL_NORMAL = False
DETAIL_ROUGH = 1.0
SLOTS = {
    "main body_main body_0": "paint", "fender_main body_0": "paint",
    "frame_frame_0": "satin", "battery_battery_0": "satin", "motor_plastic_0": "satin", "plates_rear strip_0": "satin",
    "rear_console.001_0": "satin", "main body_Atlas_Atlas_0": "satin", "underplate_Atlas_Atlas_0": "satin",
    "fender bar 2_rear strip_0": "satin",
    "rear_carbon.005_0": "gloss_black", "tail light_steering wheel_0": "gloss_black",
    "front suspension_front supension_0": "satin", "rear suspension_rear suspension_0": "satin", "rear bar_Atlas_Atlas_0": "metal",
    "air intake back_grill_0": "grille", "air intake front_grill_0": "grille", "motor_grill_0": "grille",
    "rear_Material.005_0": "tail_lens", "motor_Material.004_0": "trim",
    "seat_seat_0": "cabin:leather", "arm rest_armrest_0": "cabin:interior", "console_console_0": "cabin:interior",
    "steering console_steering console_0": "cabin:interior", "steering wheel_steering wheel_0": "cabin:interior",
    "Plane_Atlas_Atlas_0": "cabin:interior", "Plane.005_Atlas_Atlas_0": "cabin:interior", "Cube_Atlas_Atlas_0": "cabin:interior",
    "Cylinder.007_Atlas_Atlas_0": "cabin:interior", "hood.012_Atlas_Atlas_0": "cabin:interior",
}
SLOTS["tail light_Material.006_0"] = lambda c: "brake" if abs(c.x) > 0.30 else "tail_light"
BADGES = [{"slot": "badge_emblem", "centre": (0, -1.80, 0.75), "out": (0, -0.6, 0.8), "w": 0.07, "h": 0.07},
          {"slot": "badge_wordmark", "centre": (0.36, 2.2, 1.02), "out": (0, 1, 0), "w": 0.14, "h": 0.04, "flat": True, "reach": 0.1},
          {"slot": "badge_model", "centre": (-0.36, 2.2, 1.02), "out": (0, 1, 0), "w": 0.12, "h": 0.04, "flat": True, "reach": 0.1},
          {"slot": "badge_plate", "centre": (0, 2.2, 1.0), "out": (0, 1, 0), "w": 0.24, "h": 0.06, "flat": "fixed"}]


def slot_of(name, mat):
    if name.startswith(("Examples_", "Aircraft_055", "main body_Atlas")): return None
    if name in TYRE: return "wheel"
    if name.endswith((".008_Atlas_Atlas_0", ".003_Atlas_Atlas_0")): return "satin"
    return SLOTS.get(name)


def wheels(meshes, vco):
    out = {}
    for n, o, sx in (("wheel_fl", "tyre_Material.007_0", 1), ("wheel_fr", "tyre_Material.007_0", -1),
                     ("wheel_rl", "tyre back_Material.007_0", 1), ("wheel_rr", "tyre back_Material.007_0", -1)):
        c = vco(meshes[o].data); c = c[c[:, 0] * sx > 0]; a, b = c.min(0), c.max(0); r = float(b[2] - a[2]) / 2
        out[n] = {"x": float(a[0] + b[0]) / 2, "y": float(a[1] + b[1]) / 2, "z": float(a[2] + b[2]) / 2, "r": r,
                  "width": float(b[0] - a[0]), "rim_r": r * 0.64}
    return out


def EXTRAS(gb, bvh, level, wheels, T):
    """Head lamps and a lit strip on the nose (the source has none), a wind deflector on the cowl, and a roof panel on the
    roll cage (the source is open; a driver needs a roof over the helmet)."""
    if level == 3:
        return [roof(gb, T, 4, 3)]
    best = None
    for z in np.arange(0.30, 0.90, 0.02):
        loc, nrm = gb.ray_hit(bvh, (0.15, -4.0, float(z)), (0, 1, 0), 8.0)
        if loc is not None and -nrm.y > 0.55 and (best is None or loc.y < best[1] - 0.004):
            best = (float(z), loc.y)
    out = []
    if best is not None:
        z = best[0]
        panels = [{"x0": 0.07, "x1": 0.25, "z": z, "h": 0.08}, {"x0": -0.25, "x1": -0.07, "z": z, "h": 0.08}]
        lu = gb.lamp_units(bvh, panels, level, True, 0.028, 2, "lights_on", "lamp_lens", "head_units")
        for v in lu.data.vertices: v.co.y -= 0.006      # 6 mm proud: the sloped edge of the nose no longer cuts the outer lenses
        out.append(lu)
        n = 24 if level in ("top", 0) else 10
        out.append(gb.strip_light(bvh, np.linspace(-0.15, 0.15, n), z + 0.055, True, "blade_light", h=0.008, proud=0.008,
                                  depth=0.004, lip=0.003, name="head_signature"))
    else:
        gb.log("ridge: no upright nose face found for the head lamps")
    # a small clear wind deflector lying on the cowl in front of the driver (the source has no glass); it rests on the
    # body, so it is there at every level that needs glass
    import bmesh
    p = T @ Vector((2.33 * SB, 4.0, 0.0)); loc, nrm = gb.ray_hit(bvh, (p.x, p.y, 3.0), (0, 0, -1), 4.0)
    if loc is not None:
        bm = bmesh.new(); gb.corner_uv(bm)
        gb._box(bm, (loc.x, loc.y, loc.z + 0.003), (0.26, 0.07, 0.004), "glass")
        out.append(gb.new_obj("cowl_glass", bm))
    else:
        gb.log("ridge: no cowl under the wind deflector")
    out.append(roof(gb, T, 10 if level in ("top", 0) else 6, 8 if level in ("top", 0) else 4))
    return out


CAGE_TOP = [(8.0, 5.40), (9.0, 5.58), (10.0, 5.66), (11.0, 5.74), (12.0, 5.84), (13.0, 5.95), (13.6, 6.00)]   # source (y, top of the tubes)
TUBE_X = 1.0                             # the two top tubes, source x


def roof(gb, T, ny, nx, half=0.60, t=0.018):
    """A designed roof: a rounded plate with a chamfered rim, thickness t, sitting on the cage's two top tubes, held
    by four bolts, with a light bar along its front edge (the roof light). Car space, metres."""
    import bmesh
    ys = np.linspace(CAGE_TOP[0][0] + 0.1, CAGE_TOP[-1][0] - 0.1, ny + 1)
    zs = np.interp(ys, [q[0] for q in CAGE_TOP], [q[1] for q in CAGE_TOP])
    pts = [T @ Vector((0.0, float(y), G + (float(z) - G) * SZ)) for y, z in zip(ys, zs)]
    y0, y1 = pts[0].y, pts[-1].y
    zat = lambda y: float(np.interp(y, [p.y for p in pts], [p.z for p in pts])) + 0.003
    rc = 0.07; ch = 0.008                       # corner radius, chamfer
    outline = []                                # rounded rectangle, counter clockwise seen from above
    for cx, cy, a0 in ((half - rc, y1 - rc, 0.0), (-half + rc, y1 - rc, 90.0), (-half + rc, y0 + rc, 180.0), (half - rc, y0 + rc, 270.0)):
        for k in range(5):
            a = math.radians(a0 + 90.0 * k / 4)
            outline.append((cx + rc * math.cos(a), cy + rc * math.sin(a)))
    bm = bmesh.new(); gb.corner_uv(bm)
    crown = lambda x: -0.02 * (x / half) ** 2
    def ring(scale_in, dz):
        out = []
        for x, y in outline:
            cx_, cy_ = 0.0, (y0 + y1) / 2
            xi, yi = cx_ + (x - cx_) * scale_in[0], cy_ + (y - cy_) * scale_in[1]
            out.append(bm.verts.new((xi, yi, zat(yi) + crown(xi) + dz)))
        return out
    sx_in = (half - ch) / half; sy_in = ((y1 - y0) / 2 - ch) / ((y1 - y0) / 2)
    top_in = ring((sx_in, sy_in), t); top_out = ring((1, 1), t - ch); bot = ring((1, 1), 0.0)
    fs = []
    n = len(outline)
    for i in range(n):
        j = (i + 1) % n
        fs.append(bm.faces.new([top_in[i], top_out[i], top_out[j], top_in[j]]))
        fs.append(bm.faces.new([top_out[i], bot[i], bot[j], top_out[j]]))
    fs.append(bm.faces.new(top_in)); fs.append(bm.faces.new(list(reversed(bot))))
    for f in fs: f.material_index = gb.SLOT["satin"]; f.smooth = False
    # bolts into the tubes, and the light bar on the front edge
    tx = TUBE_X * SB * (T.to_scale().x)
    for x in (tx, -tx):
        for y in (y0 + 0.10, y1 - 0.10):
            r_ = bmesh.ops.create_cone(bm, cap_ends=True, segments=8, radius1=0.012, radius2=0.010, depth=0.008)
            for v in r_["verts"]: v.co += Vector((x, y, zat(y) + crown(x) + t + 0.004))
            for f in {f for v in r_["verts"] for f in v.link_faces}: f.material_index = gb.SLOT["metal"]
    yb = y0 + 0.035; zb = zat(yb) + crown(0.0) + t + 0.016
    gb._box(bm, (0.0, yb, zb), (2 * half * 0.72, 0.034, 0.030), "gloss_black")
    gb._box(bm, (0.0, yb - 0.0172, zb), (2 * half * 0.68, 0.002, 0.016), "lights_on")
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    gb.corner_uv(bm)
    return gb.new_obj("roof_panel", bm)
