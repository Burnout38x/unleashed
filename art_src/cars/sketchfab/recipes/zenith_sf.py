"""Zenith from "Synthracer 01" by radekstepan (CC BY 4.0): a hover racer, thin tall fins over a flat glass hull.
Left out: the display stand (LP_stand) with its lettering. The "22" and the name lettering live only in the author's
textures, and no source texture ships, so neither shows. The white upper hull takes the paint; the bright lower hull keeps
its own colour through the leather slot (unused otherwise on this car), drawn by models/sf_zenith/sf_zenith_lower.tres.
The pads are modelled (tools/sf_hover.py open_ring): four slim open rings on the car code's pad mounts, each carried by
a swept, tapered arm out of the wing plate (front) or the fork (rear). The author's low windscreen and its open cockpit
are replaced by one glass bubble that runs back over the driver's helmet into the rear deck (BUBBLE)."""
import math, os, sys
from mathutils import Matrix
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
import sf_hover

HOVER = True
HULL_Z = 0.575          # the lowest hull part above the ground (car space metres); the pad faces ride at 0.545
TRANSFORM = Matrix.Rotation(-math.pi / 2, 4, "Z")    # the author's nose is +x; the converter wants it at -y
CENTRE_X = True
PAD = {"style": "open_ring", "ro": 0.22, "ri": 0.155, "h": 0.055, "arm_slot": "paint", "arm_sweep": 0.42, "arm_sweep_weight": 1.6}
BUBBLE = {"y0": -0.66, "y1": 0.86, "base": 1.385, "peak": 1.535, "t_peak": 0.55, "w": 0.33, "t_full": 0.40, "bulge": 0.55}
FAR_SKIN = False     # accepted as it is: its LOD3 stays the reduced model
HINTS = {"roster_id": "zenith", "note": "Zenith, from \"Synthracer 01\" by radekstepan (CC BY 4.0). Written by art_src/cars/sketchfab/tools/sf_build.py.",
         "length_m": 4.2, "paint_default": "#dfe3e6", "maker": "orrel", "model_cell": "model_zenith", "crease_deg": 38,
         "look": sf_hover.look_fields(
             slot_files={"leather": "../../models/sf_zenith/sf_zenith_lower.tres"},
             lights={"nose": "white light seam across the nose lip (blade_light) over two head lamp units (lights_on behind a clear lens)",
                     "tail": "ember strip across each tail fork end (tail_light) with brake lamp units below (brake behind a red lens)",
                     "pads": "white lip ring round each open ring pad (rim_light)",
                     "lift": "teal glow from each pad's emitter face, inner wall and hub (hover_glow)"})}
BELT, LIGHT_Z, WS_BASE_Y = 1.10, 1.02, -0.45

LOWER = "leather"
GAP_STRIP = 0.009     # panel gaps drawn as solid 9 mm strips (sf_hover gap_strips)
# but not along the rear edge of the front fork panels, where the strips drew ragged black dashes
GAP_SKIP = [((0.45, -1.40, 0.55), (0.90, -1.00, 1.65)), ((-0.90, -1.40, 0.55), (-0.45, -1.00, 1.65))]
# the fork slats and the front wing rods: every second blade kept, twice as thick (sf_hover.thin_slats)
THIN = {"rods": (2, 2.0), "darkening_rods": (2, 2.0)}
# the cooling fins on the inner sides of the rear arms (Cube.004) stood off as spikes; boxes did not stay on the skin
# (40 of 48 left the arm): they are left out, and the dark panel of their louvre field (Plane.031) closes the field
WEIGHT = {"satin": 2.0}
# colours the author painted into the texture: the fork's inner and lower faces are dark slate; the front wing floor
# carries a dark line pattern over the lime (front of y -1.25 only: the race number on the lower flanks must not come back)
# a dark mark the author painted on the left of the wing floor (left of the outer head lamp), not part of the line
# pattern: it stays lime (as gloss black it was dropped as a hidden skin and showed the white panel above as a grey mark)
_MARK = lambda p: p.x < -0.44 and -1.42 < p.y < -1.28
# the mark's faces were then taken for unseen by the visibility step: the hole they left in the lime is closed
FILL_BOXES = [("leather", (-0.58, -1.45, 0.98), (-0.40, -1.25, 1.06)),
              # the gap in the rear deck right of centre that let two rays of the ray check in
              ("paint", (0.12, 1.02, 1.18), (0.38, 1.25, 1.45)), ("satin", (0.12, 1.02, 1.18), (0.38, 1.25, 1.45)),
              ("gloss_black", (0.12, 1.02, 1.18), (0.38, 1.25, 1.45))]
_lum = lambda c: 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
TEXSPLIT = {"synthrace_metal": lambda c, p: "satin" if _lum(c) < 0.25 else "paint",
            "synthrace_paint2": lambda c, p: "gloss_black" if p.y < -1.25 and _lum(c) < 0.18 and not _MARK(p) else LOWER}
BY_MAT = {"synthracer_paint": "paint", "synthrace_paint2": LOWER, "synthrace_darker": "satin", "synthracer_darker2": "gloss_black",
          "synthracer_blackening": "gloss_black", "synthrace_chrome": "metal", "synthrace_metal": "paint", "synthrace_glass": "glass",
          "synthrace_interior1": "cabin:interior", "synthrace_interior2": "cabin:interior", "synthrace_rgb": "grille",
          "synthrace_red_emissive": "brake", "synthrace_White_emissive": "lights_on"}
# the louvre fields at the four fork ends (Plane.035): their thin slats shred when simplified; each field is one closed
# dark panel at the back of its slats instead (sf_hover PANEL_FIELDS)
PANEL_FIELDS = ("Plane.035", ("Plane.031", "mid"))     # and the two dark louvre fields on each rear arm, halfway up their slats
BY_KEY = {"Cube.034": "metal", "Cube.002": "blade_light", "Cube.006": "tail_light", "Plane.016": None, "Plane.035": None, "Plane.031": None, "Cube.004": None}
LIGHTS = [
    {"kind": "strip", "name": "nose_seam", "slot": "blade_light", "x0": -0.70, "x1": 0.70, "z": 0.752, "front": True, "h": 0.014, "proud": 0.008, "lip": 0.004},
    {"kind": "strip", "name": "nose_seam_high", "slot": "blade_light", "x0": -0.44, "x1": 0.44, "z": 1.045, "front": True, "h": 0.018, "far": False},
    {"kind": "lamps", "name": "head_units", "emitter": "lights_on", "lens": "lamp_lens", "front": True, "r": 0.032, "k": 2,
     "panels": [{"x0": 0.16, "x1": 0.44, "z": 0.985}, {"x0": -0.44, "x1": -0.16, "z": 0.985}]},
    {"kind": "strip", "name": "tail_line", "slot": "tail_light", "x0": -0.34, "x1": 0.34, "z": 1.295, "front": False, "h": 0.045, "proud": 0.016, "lip": 0.005},
    {"kind": "strip", "name": "tail_strip", "slot": "tail_light", "x0": -0.40, "x1": 0.40, "z": 0.888, "front": False, "h": 0.022, "proud": 0.010, "lip": 0.004, "far": False},
    {"kind": "strip", "name": "tail_upper_l", "slot": "tail_light", "x0": 0.565, "x1": 0.755, "z": 1.445, "front": False, "h": 0.024, "lip": 0.004, "far": False},
    {"kind": "strip", "name": "tail_upper_r", "slot": "tail_light", "x0": -0.755, "x1": -0.565, "z": 1.445, "front": False, "h": 0.024, "lip": 0.004, "far": False},
    {"kind": "strip", "name": "tail_lower_l", "slot": "tail_light", "x0": 0.565, "x1": 0.755, "z": 0.70, "front": False, "h": 0.03, "lip": 0.005, "far": False},
    {"kind": "strip", "name": "tail_lower_r", "slot": "tail_light", "x0": -0.755, "x1": -0.565, "z": 0.70, "front": False, "h": 0.03, "lip": 0.005, "far": False},
    {"kind": "lamps", "name": "brake_units", "emitter": "brake", "lens": "tail_lens", "front": False, "r": 0.03, "k": 2,
     "panels": [{"x0": 0.56, "x1": 0.76, "z": 1.375}, {"x0": -0.76, "x1": -0.56, "z": 1.375}]},
]
# the emblem on the flat top of the nose (it was torn over the fold of the nose's front face)
BADGES = [{"slot": "badge_emblem", "centre": (0, -1.5, 1.108), "out": (0, -0.17, 0.99), "w": 0.07, "h": 0.07},
          {"slot": "badge_wordmark", "centre": (0, 1.1, 1.5), "out": (0, 0, 1), "w": 0.20, "h": 0.10},
          {"slot": "badge_model", "centre": (0, 0.82, 1.5), "out": (0, 0, 1), "w": 0.16, "h": 0.08},
          {"slot": "badge_plate", "centre": (0, 0.95, 1.22), "out": (0, 1, 0), "w": 0.20, "h": 0.10}]


def key(name):
    return name.split("|")[1].split("_L_")[0] if "|" in name else name


def slot_of(name, mat):
    if name.startswith("LP_stand") or mat == "stand_LP":
        return None
    k = key(name)
    if k in BY_KEY: return BY_KEY[k]
    s = BY_MAT.get(mat)
    return sf_hover.split_slot(mat, s) if mat in TEXSPLIT and k != "Cube.034" else s


def wheels(meshes, vco):
    return sf_hover.pad_wheels(meshes, vco, globals())
