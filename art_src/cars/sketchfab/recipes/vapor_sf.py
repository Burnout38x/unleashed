"""Vapor from "Fictional supercar - V12 Goblin" by ollitei (CC BY). Kept: the author's body (its glossy black panels
take the player's paint), its glass, its normal map (panel lines, vents) and its bronze rims on the game's tyres.
Left out: the clear coat shell drawn over the paint (a second skin), the shadow plane, the brake parts and every
mark of a maker: the colour map's badges, names and plate are never used, the normal map is flattened under them
(DETAIL_MASK), and the small badge plate on the tail is cut. The source draws its lamps in the colour map only; the
game's own lamps are built in their place (EXTRAS): round projector pairs and a light blade on the nose, round tail
lamps and the ember slit on the tail, so no lamp copies the car it resembles. The file is drawn at 1:35 with the
nose to +y: the recipe turns it (TRANSFORM)."""
import math
import numpy as np
from mathutils import Matrix

HINTS = {"note": "Vapor, from a Sketchfab model by ollitei (CC BY). Written by art_src/cars/sketchfab/tools/sf_build.py.",
         "length_m": 4.2, "paint_default": "#101215", "maker": "kelvane", "model_cell": "model_vapor", "rim_ratio": 0.7,
         "wheel_design": {"spokes": 10, "split": False}, "arch_gap": 0.03, "crease_deg": 38,
         "slot_files_extra": {"reflector": "../../models/sf_vapor/sf_vapor_rim.tres"}, "roster_id": "vapor"}
BELT, LIGHT_Z, WS_BASE_Y = 0.72, 0.42, -0.85
TRANSFORM = Matrix.Rotation(math.pi, 4, "Z")
CENTRE_X = True
BODY, GLASS = "car_body_car_body_0", "car_glass_car_glass_0"
WHEEL = {"wheel_fl": "car_wheel_FL_car_tire_0", "wheel_fr": "car_wheel_FR_car_tire_0", "wheel_rl": "car_wheel_BL_car_tire_0", "wheel_rr": "car_wheel_BR_car_tire_0"}
FACE_TEX = {BODY}
TWO_SIDED = [((-1.1, -2.25, 0.0), (1.1, -1.75, 0.22))]   # the front lip's top face turned in: a thin open line
FAR_SKIN = False             # its reduced LOD3 with the dark inner hull is whole and crisper than the wrapped skin
LOD3_PLAIN_WHEELS = False    # the author's copper rims stay at LOD3 (the plain far wheel turned them grey blue)
HULL_LEVELS = (2, 3)        # the cabin is gone from LOD2 on: a dark inner hull closes the door windows below the glass
FILL_HOLES = 0.3            # close small holes in the panels (a torn triangle by the left front sensor)
VIS_LOW = True              # the low bumper faces round the sensors face down and forward: keep them
DETAIL = [BODY]
DETAIL_NORMAL = True
DETAIL_ROUGH = 0.5
DETAIL_MASK_GROW = 3
RIM = ["car_wheel_BL_car_body_0"]
RIM_TEX = True
RIM_REPLACES = ("wheel_cover", "metal")
BEAD_RING = True
BEAD_RING_SLOT = "wheel_cover"
LENS = [(["lights_on", "blade_light"], "lamp_lens", 0.0025), (["brake", "tail_light"], "tail_lens", 0.0025)]
EXTRA_FILES = {"sf_vapor_rim.tres": """[gd_resource type="ShaderMaterial" load_steps=2 format=3]

[ext_resource type="Shader" path="res://games/unleashed/materials/car/car_part.gdshader" id="1"]

[resource]
resource_name = "sf_vapor_rim"
shader = ExtResource("1")
shader_parameter/albedo = Color(0.36, 0.25, 0.14, 1)
shader_parameter/roughness = 0.3
shader_parameter/metallic = 0.85
shader_parameter/specular = 0.5
shader_parameter/pattern = 0
shader_parameter/pattern_scale = 1400.0
shader_parameter/pattern_strength = 0.0
shader_parameter/pattern_roughness = 0.0
shader_parameter/dust_amount = 0.10
shader_parameter/env_amount = 0.8
"""}
BADGES = [{"slot": "badge_emblem", "centre": (0, -1.95, 0.62), "out": (0, -0.5, 0.86), "w": 0.07, "h": 0.07},
          {"slot": "badge_wordmark", "centre": (0.551, 1.95, 0.701), "out": (0, 1, 0), "w": 0.16, "h": 0.045, "flat": "fixed"},
          {"slot": "badge_model", "centre": (-0.58, 2.2, 0.66), "out": (0, 1, 0), "w": 0.12, "h": 0.045, "flat": True},
          {"slot": "badge_plate", "centre": (0, 2.2, 0.40), "out": (0, 1, 0), "w": 0.26, "h": 0.11, "flat": "front"}]


def slot_of(name, mat):
    if name in WHEEL.values() or name.startswith(("car_wheel_", "car_brake_")): return "wheel"
    if name == BODY: return "per face"
    if name == GLASS: return "glass"
    return None             # the clear coat shell, the shadow plane


def face_slot(n, c, nrm, tex, isl):
    """Panels from the colour map and its roughness map: glossy black is paint, dull black is trim, everything the
    source paints in colour (its lamps, badges, plate) turns dark, for the game's own lamps and marks."""
    b = tex.get("base", np.zeros((len(c), 3))); r = tex.get("rough", np.zeros((len(c), 3)))[:, 0]
    lum = b.mean(1); sat = b.max(1) - b.min(1)
    ic = (isl["lo"] + isl["hi"]) / 2; size = isl["hi"] - isl["lo"]
    # the tail's small badge plate (a piece of its own on the centre line)
    badge = (np.abs(ic[:, 0] + 0.10) < 0.004) & (ic[:, 1] > 0.05) & (size[:, 0] < 0.012) & (size[:, 2] < 0.008)
    # raised lettering ("V12" on the flanks): small loose pieces drawn light in the colour map
    nis = len(isl["n"]); lsum = np.bincount(isl["id"], weights=lum, minlength=nis); ilum = lsum / np.maximum(isl["n"], 1)
    letters = (size.max(1) < 0.006) & (ilum > 0.15) & (isl["n"] < 400) & (np.abs(ic[:, 1] - (isl["lo"][:, 1].min() + isl["hi"][:, 1].max()) / 2) < 0.045)
    # the cockpit (seats, dash, tunnel, door cards): the cabin insert, inside the shell and under the roof
    lo_, hi_ = c.min(0), c.max(0); cx_ = (lo_[0] + hi_[0]) / 2; cy_ = (lo_[1] + hi_[1]) / 2
    cabin = (np.abs(c[:, 0] - cx_) < 0.0225) & (c[:, 1] > cy_ - 0.026) & (c[:, 1] < cy_ + 0.012) & (c[:, 2] < hi_[2] - 0.0055)
    # the raised emblem in the middle of the grille (a small piece of its own on the centre line at the nose)
    ylo = isl["lo"][:, 1].min(); xc = (isl["lo"][:, 0].min() + isl["hi"][:, 0].max()) / 2
    emblem = (np.abs(ic[:, 0] - xc) < 0.003) & (ic[:, 1] < ylo + 0.006) & (size.max(1) < 0.004)
    out = []
    for i in range(len(c)):
        if badge[isl["id"][i]] or letters[isl["id"][i]] or emblem[isl["id"][i]]: out.append(None); continue
        if cabin[i]: out.append("cabin:leather" if b[i].mean() > 0.02 else "cabin:interior"); continue
        if lum[i] < 0.15 and sat[i] < 0.1:
            out.append("paint" if r[i] < 0.35 else "satin")
        elif lum[i] > 0.45 and sat[i] < 0.15 and abs(c[i, 1]) < 0.05:
            out.append("paint")         # the light lettering on the flanks ("V12") goes under the paint
        elif abs(c[i, 1]) > 0.04:
            out.append("gloss_black")   # the painted lamps at the ends: dark, the game's lamps go in front
        else:
            out.append("paint")         # anything painted on the flanks (lettering) goes under the paint
    return out


def DETAIL_MASK(col):
    """Anything the colour map paints in colour or light (badges, names, plate, lamp graphics) is flat in our maps."""
    lum = col.mean(-1); sat = col.max(-1) - col.min(-1)
    return (lum > 0.08) | (sat > 0.06)


def rim_slot(rf, x, rgb=None):
    """The author's rims in its bronze (the car's own file), the hub nut dark under the maker cap."""
    return "gloss_black" if rf < 0.2 else "reflector"


CAP_FLAT = 0.08             # the hub nut's radius (m): the maker cap lies over it


def wheels(meshes, vco):
    out = {}
    for n, o in WHEEL.items():
        c = vco(meshes[o].data); a, b = c.min(0), c.max(0); r = float(b[2] - a[2]) / 2
        out[n] = {"x": float(a[0] + b[0]) / 2, "y": float(a[1] + b[1]) / 2, "z": float(a[2] + b[2]) / 2, "r": r,
                  "width": float(b[0] - a[0]), "rim_r": r * 0.7}
    return out


def _upright(gb, bvh, x, zs, front, min_y=1.75):
    best = None; y0, d = (-4.0, 1.0) if front else (4.0, -1.0)
    for z in zs:
        loc, nrm = gb.ray_hit(bvh, (x, y0, float(z)), (0, d, 0), 8.0)
        if loc is not None and -nrm.y * d > 0.6 and abs(loc.y) > min_y and (best is None or (loc.y < best[1] - 0.004 if front else loc.y > best[1] + 0.004)):
            best = (float(z), loc.y)
    return best


def EXTRAS(gb, bvh, level, wheels, T):
    """The game's lamps in place of the painted ones: two round projectors per side and a light blade across the
    nose; one round tail lamp per side, outboard, and the ember slit across the tail between the fins."""
    if level == 3:
        return []
    out = []; n = 24 if level in ("top", 0) else 10
    f = _upright(gb, bvh, 0.5, np.arange(0.30, 0.65, 0.01), True)
    if f:
        out.append(gb.lamp_units(bvh, [{"x0": 0.36, "x1": 0.66, "z": f[0], "h": 0.08}, {"x0": -0.66, "x1": -0.36, "z": f[0], "h": 0.08}],
                                 level, True, 0.032, 2, "lights_on", "lamp_lens", "head_units"))
    b = _upright(gb, bvh, 0.0, np.arange(0.25, 0.60, 0.01), True)
    if b:
        out.append(gb.strip_light(bvh, np.linspace(-0.30, 0.30, n), b[0], True, "blade_light", h=0.009, proud=0.008, depth=0.004, lip=0.003, name="nose_blade"))
    t = _upright(gb, bvh, 0.55, np.arange(0.45, 0.85, 0.01), False)
    if t:
        out.append(gb.lamp_units(bvh, [{"x0": 0.56, "x1": 0.70, "z": t[0], "h": 0.08}, {"x0": -0.70, "x1": -0.56, "z": t[0], "h": 0.08}],
                                 level, False, 0.036, 1, "brake", "tail_lens", "tail_units"))      # one round lamp per side, outboard
    e = _upright(gb, bvh, 0.0, np.arange(0.68, 0.95, 0.01), False)
    if e:
        out.append(gb.strip_light(bvh, np.linspace(-0.26, 0.26, n), e[0], False, "tail_light", h=0.018, proud=0.008, depth=0.004, lip=0.003, name="tail_ember"))
    gb.log("vapor: head %s, blade %s, tail lamps %s, ember %s" % (f, b, t, e))
    return out
