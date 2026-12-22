"""Halo from "(Free) sci-fi flying car cyberpunk edition" by NIXO (CC BY 4.0; the author asks that it never be fed to a
generative model). A saucer flat body; the paint is ours and no source texture ships, so the side picture of an armoured
character (a texture) cannot appear; the parts drawn in its material (Beta_HighLimbsGeoSG3) are left out too. Also left
out: the plate panel (Object_153), the small metal emblems front and rear (Object_137, 139, 141, 145) and a cluster of
small bits on one rear corner only (Object_75 to 91, Material.002 at x > 10).
Added: four modelled open ring pads under the body on swept arms, and the ring pod circling the tail (RING): a hoop round
the body's rear, body coloured outside, its trailing face the ember tail light, joined to the body by four short struts."""
import math, os, sys
import numpy as np
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
import sf_hover

HOVER = True
FAR_CLEAN = False    # sf_build's far level clean up and glass minimum: off (LOD3 stays under 5,000)
HULL_Z = 0.60
CENTRE_X = True
PAD = {"style": "open_ring", "ro": 0.22, "ri": 0.155, "h": 0.055, "arm_slot": "satin", "arm_sweep": 0.25, "arm_sweep_weight": 1.0}
FAR_SKIN = False     # accepted as it is: its LOD3 stays the reduced model
HINTS = {"roster_id": "halo", "note": "Halo, from \"(Free) sci-fi flying car cyberpunk edition\" by NIXO (CC BY 4.0). Written by art_src/cars/sketchfab/tools/sf_build.py.",
         "length_m": 4.2, "paint_default": "#2f8f83", "maker": "orrel", "model_cell": "model_halo", "crease_deg": 38,
         "look": sf_hover.look_fields(lights={
             "nose": "white light seam across the nose (blade_light) over the author's two rows of head lamp elements (lights_on behind a clear lens)",
             "tail": "the ring pod circling the tail: its trailing face is the ember tail light (tail_light); brake lamp units on the tail face",
             "pads": "white lip ring round each open ring pad (rim_light)",
             "lift": "teal glow from each pad's emitter face and inner wall (hover_glow)"})}
BELT, LIGHT_Z, WS_BASE_Y = 1.05, 0.85, -1.14   # the windscreen (Object_97) starts at y -1.14
O = lambda *a: {"Object_%d" % i for i in a}
DROP = O(153, 137, 139, 141, 145, 75, 79, 81, 83, 85, 87, 91, 149)
# the intake above the light blade: its grille (Object_149, left out above) tore into spikes; one closed gloss black
# panel just behind where it stood, the full width of the opening, at every level
PANELS = [((0, -2.026, 0.8905), (0.86, 0.008, 0.109), "gloss_black", 0),
          ((0.545, -1.985, 0.883), (0.25, 0.008, 0.094), "gloss_black", 0), ((-0.545, -1.985, 0.883), (0.25, 0.008, 0.094), "gloss_black", 0)]
SLOTS = {}
for s, ids in {"paint": (27, 77, 69, 5), "satin": (93,), "gloss_black": (95, 129, 125, 89, 151, 7, 73, 149), "metal": (111, 133),
               "glass": (97, 127, 131, 135, 123), "lamp_lens": (101, 105)}.items():
    for i in ids: SLOTS["Object_%d" % i] = s
RING = {"y": 1.50, "z": 0.89, "a": 0.99, "b": 0.30, "n": 4.0, "t": 0.035, "depth": 0.12}
LIGHTS = [
    {"kind": "strip", "name": "nose_seam", "slot": "blade_light", "x0": -0.56, "x1": 0.56, "z": 0.745, "front": True, "h": 0.02, "whole": True},
    {"kind": "lamps", "name": "brake_units", "emitter": "brake", "lens": "tail_lens", "front": False, "r": 0.035, "k": 2,
     "panels": [{"x0": 0.3, "x1": 0.62, "z": 0.80}, {"x0": -0.62, "x1": -0.3, "z": 0.80}]},
]
BADGES = [{"slot": "badge_emblem", "centre": (0, -2.10, 0.70), "out": (0, -1, 0), "w": 0.07, "h": 0.07},
          {"slot": "badge_plate", "centre": (0, 2.04, 0.695), "out": (0, 1, 0), "w": 0.22, "h": 0.07},
          {"slot": "badge_wordmark", "centre": (0, 2.0, 0.79), "out": (0, 1, 0.2), "w": 0.18, "h": 0.07},
          {"slot": "badge_model", "centre": (0, 1.9, 0.89), "out": (0, 1, 0.4), "w": 0.14, "h": 0.06}]
# the underside is open in places (seen from a low camera): a satin belly closes it just inside the hull
BELLY = [((0, -0.08, 0.632), (1.56, 3.75, 0.02), "satin", 0)]
# panel gaps drawn as solid 9 mm strips (sf_hover gap_strips) and the author's shallow ripples on the front flanks,
# ahead of the door line: smoothing them (SMOOTH_NORMALS_TRIED, not used) broke the shading along the whole flank
GAP_STRIP = 0     # tried: 9 mm strips drew the jagged double skin edges of the lower flank as zigzags
# the outline the removed rear emblem (Object_137, 139, 141) left cut into the paint: closed flat
FLATTEN = [{"name": "rear emblem", "centre": (0.0, 1.79, 0.958), "r": 0.045, "out": (0, 0.6, 0.8), "merge": 0.004}]
# the ripples are in the author's mesh, faint there; simplifying turned them into dark teeth: the front flanks simplify last
DEC_HOLD = {"levels": ("top", "0"), "weight": 0.0, "boxes": [((0.55, -1.95, 0.62), (1.1, -0.48, 1.15)), ((-1.1, -1.95, 0.62), (-0.55, -0.48, 1.15))]}
SMOOTH_NORMALS_TRIED = [{"min": [-1.1, -1.95, 0.62], "max": [1.1, -0.48, 1.15], "axis": 0, "r": 0.065}]
# a cabin a person can sit in, inside the closed shell under the glasshouse (car space metres, Blender axes)
CABIN_BOXES = [((0, -0.05, 0.655), (1.2, 1.9, 0.03), "interior", 0), ((0.6, -0.05, 0.9), (0.03, 1.9, 0.48), "interior", 0),
               ((-0.6, -0.05, 0.9), (0.03, 1.9, 0.48), "interior", 0), ((0, -0.80, 0.87), (1.1, 0.26, 0.08), "satin", 0),
               ((0, -0.98, 0.82), (1.2, 0.04, 0.32), "interior", 0), ((0, 0.88, 0.95), (1.2, 0.04, 0.58), "interior", 0),
               ((0, 0.02, 0.70), (0.52, 0.66, 0.08), "leather", 0), ((0, 0.36, 0.86), (0.52, 0.08, 0.34), "leather", -22),
               ((0, -0.62, 0.92), (0.3, 0.05, 0.24), "gloss_black", 25)]


# LOD3 has no cabin: its rear wall stays, or the slot under the glasshouse shows light through the car (front and rear)
FAR_BOXES = [((0, 0.88, 0.95), (1.2, 0.04, 0.58), "interior", 0)]
# the source closes its glasshouse with a satin deck at 1.05 m (Object_93's top): under the glass it is cut open so the
# cabin below (CABIN_BOXES) has room for a seated driver
FACE_TEX = ["Object_93"]


def face_slot(name, c, nrm, tex, isl):
    deck = (c[:, 2] > 6.1) & (np.abs(c[:, 0]) < 8.9) & (c[:, 1] > -15.4) & (c[:, 1] < 12.9)
    return [None if d else "satin" for d in deck]


def slot_of(name, mat):
    if name in DROP or mat.startswith("Beta_HighLimbsGeoSG3"):
        return None
    if mat.startswith("Emission"):
        return "lights_on"
    return SLOTS.get(name)


def wheels(meshes, vco):
    return sf_hover.pad_wheels(meshes, vco, globals())
