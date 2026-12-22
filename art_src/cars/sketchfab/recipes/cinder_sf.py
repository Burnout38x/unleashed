"""Cinder from "Futuristic Muscle car (Launch Control Ready)" by Jungle Jim (CC BY). Kept: the author's black armour
body (the player's paint, dark charcoal by default, a satin heat scarred finish), its burnt orange accents and rims
(a fixed burnt orange satin, the car's own material file sf_cinder_accent.tres, in the "reflector" slot), the round front lamps, the
round tail lamps, the windows and the author's orange rims on the game's treaded tyres.
Left out: the stud like knobs on the roof (cut, the roof closed over them, see cut).
Added (EXTRAS): the game's light blade across the nose and its ember slit across the tail."""
import numpy as np

HINTS = {"note": "Cinder, from a Sketchfab model by Jungle Jim (CC BY). Written by art_src/cars/sketchfab/tools/sf_build.py.",
         "length_m": 4.2, "paint_default": "#26282b", "maker": "kelvane", "model_cell": "model_cinder", "rim_ratio": 0.6,
         "wheel_design": {"spokes": 8, "split": False}, "arch_gap": 0.03, "crease_deg": 38,
         "tyre_tread": {"blocks": 36, "depth": 0.018},
         "roster_id": "cinder",
         "slot_files_extra": {"reflector": "../../models/sf_cinder/sf_cinder_accent.tres",    # the burnt orange accents and rim rings
                              "glass": "../../models/sf_cinder/sf_cinder_glass.tres"},       # a lighter glass, so the driver shows
         "look": {"paint_params": {"roughness": 0.45, "clearcoat_amount": 0.4, "clearcoat_roughness": 0.25, "metallic": 0.15, "flake_amount": 0.0}}}
BELT, LIGHT_Z, WS_BASE_Y = 0.85, 0.55, -0.92
CENTRE_X = True
BODY, ACCENT, GLASS, LAMPS = "Plane_Body_gameasset_Mat_1_0", "Plane_Body_gameasset_Mat_5_0", "Plane_Body_gameasset_Mat_2_0", "Plane_Body_gameasset_Mat_6_0"
WHEEL = {"wheel_fl": "Wheel FL_gameasset_Wheel FL_gameasset_Mat_1_0", "wheel_fr": "Wheel FR_gameasset_Wheel FR_gameasset_Mat_1_0",
         "wheel_rl": "Wheel RL_gameasset_Wheel RL_gameasset_Mat_1_0", "wheel_rr": "Wheel RR_gameasset_Wheel RR_gameasset_Mat_1_0"}
FACE_TEX = {BODY}
RIM = [WHEEL["wheel_rl"]]
RIM_REPLACES = ("wheel_cover", "metal")
RIM_N = {"top": 6000, 0: 3200, 1: 1000, 2: 420, 3: 150}
RL_AXLE = (5.655, 1.415, 0.375, 0.425)        # source x, y, z, tyre radius
LENS = [(["lights_on", "blade_light"], "lamp_lens", 0.0025), (["brake", "tail_light"], "tail_lens", 0.0025)]
KNOBS = [(4.66, -0.05, 0.13), (4.68, 0.45, 0.13)]   # source x, y, radius of the roof studs
BADGES = [{"slot": "badge_emblem", "centre": (0, -1.80, 0.82), "out": (0, -0.6, 0.8), "w": 0.08, "h": 0.08, "flat": True, "reach": 0.1},
         ]     # the maker word and the model name are flat plates on the tail (EXTRAS), like the number plate
RIM_TEX = True
BEAD_RING = True
FAR_ARGS = ("rim=reflector",)   # the far skin keeps the orange wheels
CAP_FLAT = 0.055            # the orange hub face's radius (m): the cap lies on it, the knob on the axle goes
BEAD_RING_SLOT = "wheel_cover"   # a thin bright lip where the rim meets the tyre
ACCENT_RGB = "Color(0.722, 0.282, 0.102, 1)"     # burnt orange, #b8481a
EXTRA_FILES = {
    "sf_cinder_accent.tres": """[gd_resource type="ShaderMaterial" load_steps=2 format=3]

[ext_resource type="Shader" path="res://games/unleashed/materials/car/car_part.gdshader" id="1"]

[resource]
resource_name = "sf_cinder_accent"
shader = ExtResource("1")
shader_parameter/albedo = %s
shader_parameter/roughness = 0.4
shader_parameter/metallic = 0.0
shader_parameter/specular = 0.45
shader_parameter/pattern = 3
shader_parameter/pattern_scale = 1400.0
shader_parameter/pattern_strength = 0.10
shader_parameter/pattern_roughness = 0.06
shader_parameter/dust_amount = 0.10
shader_parameter/env_amount = 0.55
""" % ACCENT_RGB,
    "sf_cinder_glass.tres": """[gd_resource type="ShaderMaterial" load_steps=2 format=3]

[ext_resource type="Shader" path="res://games/unleashed/materials/car/glass.gdshader" id="1"]

[resource]
resource_name = "sf_cinder_glass"
render_priority = 0
shader = ExtResource("1")
shader_parameter/tint = Color(0.030, 0.036, 0.038, 1)
shader_parameter/opacity_facing = 0.20
shader_parameter/opacity_grazing = 0.80
shader_parameter/fresnel_power = 4.0
shader_parameter/roughness = 0.01
shader_parameter/env_fallback_phone = 1.3
"""}


def SHAPE(n, co):
    """The body 1.5% narrower about its centre line: its widest point (the rear flares) is the car's width, and the
    far level's simplified flares would otherwise pass 2.2 m."""
    if n in WHEEL.values(): return co
    out = co.copy(); out[:, 0] = 4.66 + (co[:, 0] - 4.66) * 0.985
    return out


def slot_of(name, mat):
    if name in WHEEL.values(): return "wheel"
    if name == BODY: return "per face"
    if name == ACCENT: return "reflector"
    if name == GLASS: return "glass"
    if name == LAMPS: return lambda c: ("lights_on" if c.y < 0 else "brake")
    return None


def cut(n, c):
    """The roof studs: everything standing over the roof (z 1.205) round each stud, and the raised strip in front."""
    k = np.zeros(len(c), bool)
    for x, y, r in KNOBS:
        k |= (np.hypot(c[:, 0] - x, c[:, 1] - y) < r) & (c[:, 2] > 1.205)
    k |= (c[:, 0] > 4.45) & (c[:, 0] < 4.95) & (c[:, 1] > -0.36) & (c[:, 1] < -0.17) & (c[:, 2] > 1.215)
    for x, y in ((4.48, 0.70), (4.89, 0.70)):            # the two small studs at the roof's rear corners
        k |= (np.hypot(c[:, 0] - x, c[:, 1] - y) < 0.065) & (c[:, 2] > 1.152)
    return k


def _cut_inside_unused(n, c):
    """Candidates for the bars inside the cabin. Not used: sf_build's check (enclosed) found every one of them seen
    from outside without glass in between (the cabin is open to the air), so by the rule none may be cut."""
    return (np.abs(c[:, 0] - 4.66) < 0.62) & (c[:, 1] > -0.70) & (c[:, 1] < 0.70) & (c[:, 2] > 0.80) & (c[:, 2] < 1.18)


def face_slot(n, c, nrm, tex, isl):
    return ["paint"] * len(c)


def rim_faces(c):
    x, y, z, r = RL_AXLE
    return (c[:, 0] > x - 0.02) & (np.hypot(c[:, 1] - y, c[:, 2] - z) < 0.62 * r)


def rim_slot(rf, x, rgb=None):
    """The source's rim: an orange outer ring and hub, dark spokes and barrel (read from its colour map)."""
    orange = rgb is not None and rgb[0] > 0.3 and rgb[0] > 1.6 * rgb[2] and rgb[0] > rgb[1]
    if rf > 0.95: return "wheel_cover"
    return "reflector" if orange else "gloss_black"


def wheels(meshes, vco):
    out = {}
    for n, o in WHEEL.items():
        c = vco(meshes[o].data); a, b = c.min(0), c.max(0); r = float(b[2] - a[2]) / 2
        out[n] = {"x": float(a[0] + b[0]) / 2, "y": float(a[1] + b[1]) / 2, "z": float(a[2] + b[2]) / 2, "r": r,
                  "width": float(b[0] - a[0]) * 0.88, "rim_r": r * 0.6}
    return out


def _upright(gb, bvh, x, zs, front):
    best = None; y0, d = (-4.0, 1.0) if front else (4.0, -1.0)
    for z in zs:
        loc, nrm = gb.ray_hit(bvh, (x, y0, float(z)), (0, d, 0), 8.0)
        if loc is not None and -nrm.y * d > 0.5 and abs(loc.y) > 1.75 and (best is None or (loc.y < best[1] - 0.004 if front else loc.y > best[1] + 0.004)):
            best = (float(z), loc.y)
    return best


def EXTRAS(gb, bvh, level, wheels, T):
    """The light blade across the nose and the ember slit across the tail, each in a gloss black channel."""
    if level == 3:
        return []
    out = []; n = 24 if level in ("top", 0) else 10
    f = _upright(gb, bvh, 0.22, np.arange(0.45, 0.85, 0.01), True)
    if f: out.append(gb.strip_light(bvh, np.linspace(-0.42, 0.42, n), f[0], True, "blade_light", h=0.010, proud=0.008, depth=0.004, lip=0.003, name="nose_blade"))
    r = _upright(gb, bvh, 0.0, np.arange(0.55, 0.85, 0.01), False)
    if r: out.append(gb.strip_light(bvh, np.linspace(-0.45, 0.45, n), r[0], False, "tail_light", h=0.014, proud=0.008, depth=0.004, lip=0.003, name="tail_ember"))
    gb.log("cinder: nose blade at z %s, tail ember at z %s" % (f, r))
    # the number plate flat and upright on the flattest upright patch of the tail below the stripes
    best = None
    for z in np.arange(0.28, 0.62, 0.01):
        hs = [gb.ray_hit(bvh, (x, 4.0, float(z)), (0, -1, 0), 8.0) for x in (-0.14, 0.0, 0.14)]
        if all(h[0] is not None and h[1].y > 0.85 for h in hs):
            ys = [h[0].y for h in hs]
            if max(ys) - min(ys) < 0.012 and (best is None or z > best[0]): best = (float(z), max(ys))
    if best:     # it stands in front of the bumper's most proud point below it, so the bumper never hides its lower half
        h_ = 0.11 if best[0] > 0.33 else 0.09; yb = best[1]
        for x in (-0.13, 0.0, 0.13):
            for z in np.arange(best[0] - h_ / 2 - 0.01, best[0] + h_ / 2, 0.005):
                q = gb.ray_hit(bvh, (x, 4.0, float(z)), (0, -1, 0), 8.0)[0]
                if q is not None: yb = max(yb, q.y)
        best = (best[0], yb)
        out.append(gb.flat_spot((0.0, best[1] + 0.004, best[0]), 0.26, h_, "badge_plate", "plate"))
    gb.log("cinder: plate at %s" % (best,))
    # the maker word and model name: flat, on the flattest upright patch of the dark panel above each tail lamp
    # each side's flattest patch as before; then both at the mean of their heights, standing 4 mm in front of the most
    # proud point under the plate, so they read as one pair
    found = {}
    for slot, sx, w_ in (("badge_wordmark", 1, 0.14), ("badge_model", -1, 0.12)):
        for x0 in (0.60, 0.55, 0.65, 0.50, 0.70, 0.45):
            for z in np.arange(0.72, 0.98, 0.01):
                hs = [gb.ray_hit(bvh, (sx * x0 + dx, 4.0, float(z)), (0, -1, 0), 8.0) for dx in (-w_ / 2, 0.0, w_ / 2)]
                hz = [gb.ray_hit(bvh, (sx * x0, 4.0, float(z) + dz), (0, -1, 0), 8.0) for dz in (-0.022, 0.022)]
                if all(h[0] is not None and h[1].y > 0.8 for h in hs + hz):
                    ys = [h[0].y for h in hs + hz]
                    if max(ys) - min(ys) < 0.012: found[slot] = (sx * x0, float(z), w_); break
            if slot in found: break
    pair = None
    if len(found) == 2:
        zc = (found["badge_wordmark"][1] + found["badge_model"][1]) / 2; pair = []
        for slot, (x_, _, w_) in found.items():
            ys = [gb.ray_hit(bvh, (x_ + dx, 4.0, zc + dz), (0, -1, 0), 8.0)[0] for dx in (-w_ / 2, 0.0, w_ / 2) for dz in (-0.02, 0.0, 0.02)]
            yb = max(q.y for q in ys if q is not None)
            out.append(gb.flat_spot((x_, yb + 0.004, zc), w_, 0.04, slot, slot)); pair.append((slot, x_, round(yb, 3), round(zc, 3)))
    gb.log("cinder: maker word and model name at %s" % (pair,))
    return out
