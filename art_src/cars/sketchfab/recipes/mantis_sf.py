"""Mantis from "AIR BUBBLE Hover Vehicle" by VertaScan (CC BY 4.0; the author asks that it never be fed to a generative
model). Roster: a narrow body on four forward swept pad arms, an insect stance, one seat in the middle.
Left out: the landing pad (Object_63) and the two seat slabs (Object_6; a cabin is built in their place, CABIN_BOXES).
To meet the size limits the body is made narrower (0.72 across, the author's curved pad arms with it) and, for the 1.55 m
roof over a body floating 0.55 m up, 0.85 as tall; its length and side profile are the author's. The width goes to the
pads: the author's four round pads (outer ring with its light studs, dark dome) at 0.56 of their size on the arms' ends,
centred 0.80 m out and 1.39 m along (inside the car code's 5 cm of its mounts), standing clear of the flanks. Each pad's
underside is one clean emitter disc with a white lip (sf_hover _emitter). LOD1 to LOD3 draw each pad as a modelled ring
of the same size: the author's pad is too many small parts to simplify."""
import os, sys
import numpy as np
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
import sf_hover

HOVER = True
HULL_Z = 0.55
CENTRE_X = True
PADS_WIDEST = True     # the pads are the widest part
O = lambda *a: ["Object_%d" % i for i in a]
PAD_PARTS = {"pad_fl": O(26, 27, 29, 28, 32, 31, 30, 18, 8, 9), "pad_fr": O(34, 35, 37, 36, 40, 39, 38, 20, 12, 11),
             "pad_rl": O(42, 43, 45, 44, 48, 47, 46, 22, 14), "pad_rr": O(50, 51, 53, 52, 56, 55, 54, 24, 16)}
PAD_OF = {n: p for p, ns in PAD_PARTS.items() for n in ns}
PAD = {"author_scale": 0.555, "author_master": 16000, "author_tris": {"top": 8000, 0: 4500}, "author_levels": ("top", 0),
       "cap_r": 0.05, "pylons": False, "upper": "paint", "hub_r": 0.08, "mount": (0.80, 1.39), "emitter": (0.21, 0.0)}
FAR_SKIN = False     # accepted as it is: its LOD3 stays the reduced model
HINTS = {"roster_id": "mantis", "note": "Mantis, from \"AIR BUBBLE Hover Vehicle\" by VertaScan (CC BY 4.0). Written by art_src/cars/sketchfab/tools/sf_build.py.",
         "length_m": 4.2, "paint_default": "#8c1d24", "maker": "skard", "model_cell": "model_mantis", "crease_deg": 38,
         "look": sf_hover.look_fields(slot_files={"glass": "../../models/sf_mantis/sf_mantis_glass.tres"}, lights={
             "nose": "white light seam low across the nose (blade_light) and head lamp units (lights_on behind a clear lens)",
             "tail": "ember slit across the tail (tail_light) with brake lamp units (brake behind a red lens)",
             "pads": "the author's round pads: white light dots round each rim (rim_light), the underside the emitter (hover_glow)"})}
BELT, LIGHT_Z, WS_BASE_Y = 1.15, 0.85, -1.93   # the windscreen (Object_4) runs down to the nose
SLOTS = {"Object_5": "paint"}
# the glasshouse ahead of the painted hump is built new (sf_hover Canopy and Seam), fitted to the author's glass and roof.
# The author's paint is a closed shell about 8 mm thick: it is cut once along C2, a smooth loop on its intact outer skin
# (7.5 cm under the flank's sill, ahead of the windscreen, over the hump behind its front edge), and everything inside
# goes. One patch per level fills the hole: an even grid from C2 to C1 (the glass border: belt, nose end and hump arch,
# corners rounded) on the outer face and 8 mm in on the inner face, sharing the chain's vertices; the glass inside C1
# shares C1. A cross bar and two diagonal A pillars in body colour with a thin gloss black edge; one gloss black gasket
# along C1. The author's glass (Object_4, 59, 60) and window frame (Object_58) are used only as the shape to fit.
CANOPY = {"parts": O(4, 59, 60, 58), "y": (-1.95, 0.55), "p": 2.6, "bar_t": 0.49, "pillar": ((0.12, 0.12), (0.50, 0.55)),
          "bar_w": 0.042, "seam": True, "skin": ["Object_5"],
          # the fold in the author's chin runs up into the left head lamp: smoothed out, both sides alike
          "relax_regions": [{"name": "the chin", "x": 0.27, "z": (0.555, 0.725), "y": (-2.2, -1.85), "it": 30, "r": 0.025,
                             "path": [(-0.225, 0.70), (-0.22, 0.67), (-0.20, 0.645), (-0.18, 0.63), (-0.16, 0.62), (-0.14, 0.61),
                                      (-0.12, 0.60), (-0.08, 0.59), (-0.04, 0.585), (0.0, 0.58)]}], "floor": 0.64, "floor_rise": 0.25, "tub_in": 0.6}
# the cabin: the tub under C1 (sf_hover Seam.tub, its end under the hump the bulkhead behind the seat); in it the dash,
# seat, seat back and wheel
CABIN_BOXES = [((0, -0.85, 0.86), (0.6, 0.24, 0.08), "interior", 0),
               ((0, -0.12, 0.70), (0.46, 0.56, 0.08), "leather", 0), ((0, 0.26, 0.86), (0.46, 0.08, 0.34), "leather", -22),
               ((0, -0.6, 0.95), (0.28, 0.04, 0.26), "gloss_black", 25)]
LIGHTS = [
    {"kind": "strip", "name": "nose_seam", "slot": "blade_light", "x0": -0.30, "x1": 0.30, "z": 0.80, "front": True, "h": 0.018},
    {"kind": "lamps", "name": "head_units", "emitter": "lights_on", "lens": "lamp_lens", "front": True, "r": 0.03, "k": 1,
     "panels": [{"x0": 0.13, "x1": 0.29, "z": 0.69}, {"x0": -0.29, "x1": -0.13, "z": 0.69}]},
    {"kind": "strip", "name": "tail_slit", "slot": "tail_light", "x0": -0.31, "x1": 0.31, "z": 1.06, "front": False, "h": 0.035, "proud": 0.014},
    {"kind": "lamps", "name": "brake_units", "emitter": "brake", "lens": "tail_lens", "front": False, "r": 0.032, "k": 1,
     "panels": [{"x0": 0.17, "x1": 0.31, "z": 0.975}, {"x0": -0.31, "x1": -0.17, "z": 0.975}]},
]
BADGES = [{"slot": "badge_emblem", "centre": (0, -2.06, 0.875), "out": (0, -1, 0), "w": 0.06, "h": 0.06},
          {"slot": "badge_plate", "centre": (0, 2.1, 0.975), "out": (0, 1, 0), "w": 0.18, "h": 0.06},
          {"slot": "badge_wordmark", "centre": (0, 2.09, 1.125), "out": (0, 1, 0), "w": 0.16, "h": 0.05},
          {"slot": "badge_model", "centre": (0, 1.98, 1.20), "out": (0, 1, 0.5), "w": 0.12, "h": 0.05}]
# a closed belly just inside the hull's underside (no see through from a low camera)
# (no belly: the body is one closed solid, its underside the author's)
NARROW, LOWER, BASE = 0.72, 0.85, 1.13


def slot_of(name, mat):
    if name in ("Object_63", "Object_6", "Object_4", "Object_59", "Object_60", "Object_58"):
        return None
    if name in PAD_OF:
        return "wheel"
    return SLOTS.get(name)


def pad_slot(name, mat):
    return {"Car_Paint": "paint", "steel": "metal", "RUBBER": "wheel_cover", "lights": "rim_light"}.get(mat, "satin")


def SHAPE(name, co):
    if name in PAD_OF or name in ("Object_63", "Object_6"):
        return co
    co = co.copy()
    co[:, 0] *= NARROW
    co[:, 2] = BASE + (co[:, 2] - BASE) * LOWER
    # beyond the flanks the arms and the fenders round the pads shrink with the pads (0.555 about the author's pad
    # centre) and move with them to their new centres (0.80 m out, 1.39 m from the middle); blended in from the body side
    t = np.clip((np.abs(co[:, 0]) - 0.48) / 0.22, 0, 1)[:, None]
    sx = np.sign(co[:, 0]); front = co[:, 1] < 1.15
    old = np.stack([sx * 1.2 * NARROW, np.where(front, 0.0, 2.4)], 1)
    new = np.stack([sx * 0.80 / 1.029, np.where(front, 1.15 - 1.39 / 1.029, 1.15 + 1.39 / 1.029)], 1)
    moved = new + (co[:, :2] - old) * PAD["author_scale"]
    co[:, :2] = co[:, :2] * (1 - t) + moved * t
    return co


def wheels(meshes, vco):
    return sf_hover.pad_wheels(meshes, vco, globals())
