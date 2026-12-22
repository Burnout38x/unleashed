"""Wraith from "Selva Hypercar concept by Max Hordin 2019" (CC BY). Left out: the number plate (its material is named
after a real maker's game model), the small nose and tail emblems, the honeycomb grille meshes (230 k triangles; the
dark panels behind them take the game's grille material), the steered front wheels and their brakes."""
HINTS = {"note": "Wraith, from a Sketchfab model by Max Hordin (CC BY). Written by art_src/cars/sketchfab/tools/sf_build.py.",
         "length_m": 4.5, "paint_default": "#0b0c0f", "maker": "kelvane", "model_cell": "model_wraith", "roster_id": "wraith", "rim_ratio": 0.8,
         "wheel_design": {"spokes": 8, "split": False}, "arch_gap": 0.03, "crease_deg": 38}
BELT, LIGHT_Z, WS_BASE_Y = 0.80, 0.34, -0.95
O = lambda *a: {"Object_%d" % i for i in a}
RIM = ["Object_96"]   # the author's eight blade rim, on the game's own tyre
BEAD_RING = True       # closes the step between the tyre bead and the rim edge
FAR_CLEAN = False      # far_clean opens more than it closes on this body at the 5,000 budget (cover check numbers)
SIDE_GLASS = {"y": (-0.65, 0.5), "z": (0.72, 1.12)}   # the author left the door windows open: our glass closes them
FAR_SKIN = False       # its reduced LOD3 with the dark inner hull is crisper than the wrapped skin (build-sf/sf_wraith/lod3_hull_vs_skin.png)
FILL_HOLES = 0.35        # the author's shield, pressed into the tail paint, is an open hole once its recess goes: closed flat
CAP_FLAT = 0.065       # the author's hub crest (an M) goes under the game's maker cap
DROP = O(5, 90, 105, 106, 107, 10, 22, 20, 123, 122, 120, 14, 15, 16)
# the honeycomb fields (230 k triangles) become closed grille sheets of their own shape: no look through to the wheels
PROXY_KEEP = {k: [((-1.2, -3.0, 0.0), (1.2, -1.6, 0.52)), ((-1.2, 1.6, 0.0), (1.2, 3.0, 0.75))] for k in ("Object_18", "Object_19")}   # nose and tail fields only
PROXY = {"Object_18": ("grille", 0.012, 1200), "Object_19": ("grille", 0.012, 1200)}
WHEEL = O(39, 40, 41, 43, 44, 46, 47, 48, 50, 53, 54, 55, 57, 58, 60, 61, 62, 64, 96, 97, 99, 100, 101, 103)
SLOTS = {}
for s, ids in {"grille": (11,), "gloss_black": (25, 94, 126, 92, 67, 70, 129), "lamp_bowl": (26,), "lights_on": (27,), "blade_light": (24, 111),
               "satin": (9, 110, 134, 7, 32, 34), "metal": (87, 73, 83, 74, 36, 88, 112, 12), "trim": (29,), "paint": (4, 109, 86), "glass": (128, 125),
               "cabin:interior": (116, 119, 121, 118, 114, 130, 80, 77, 79), "cabin:leather": (113, 117, 78, 132)}.items():
    for i in ids: SLOTS["Object_%d" % i] = s
SLOTS["Object_28"] = lambda c: "lamp_lens" if c.y < 0 else "tail_lens"
SLOTS["Object_30"] = lambda c: "brake" if abs(c.x) > 0.62 else "tail_light"
BADGES = [{"slot": "badge_emblem", "centre": (0, -2.2, 0.52), "out": (0, -0.5, 0.86), "w": 0.075, "h": 0.075},
          {"slot": "badge_wordmark", "centre": (0.37, 2.2, 0.66), "out": (0, 1, 0), "w": 0.20, "h": 0.10},
          {"slot": "badge_model", "centre": (-0.37, 2.2, 0.66), "out": (0, 1, 0), "w": 0.14, "h": 0.07},
          {"slot": "badge_plate", "centre": (0, 2.2, 0.575), "out": (0, 1, 0), "w": 0.26, "h": 0.13},
          # the game's own emblem, flat, where the author's shield was cut out of the tail panel
          {"slot": "badge_emblem", "centre": (0, 2.2, 0.695), "out": (0, 1, 0), "w": 0.09, "h": 0.09, "flat": "fixed"}]
import os as _os
if _os.environ.get("SF_NO_TAIL_EMBLEM"): BADGES = BADGES[:-1]     # a check only: the tail panel without our emblem


# the shield with an M pressed into the tail panel above the plate (its chrome badge, Object_10, is already left out):
# the recess is cut out and the panel closed flat over it
FACE_TEX = {"Object_9", "Object_11"}


def cut(n, c):
    import numpy as np
    if n == "Object_11": return np.zeros(len(c), bool)
    teeth = (c[:, 1] > 1.85) & (c[:, 2] > 0.425) & (c[:, 2] < 0.475) & (np.abs(c[:, 0]) > 0.12) & (np.abs(c[:, 0]) < 0.62)
    return teeth | ((np.abs(c[:, 0]) < 0.036) & (c[:, 1] > 2.14) & (c[:, 2] > 0.63) & (c[:, 2] < 0.726))


def face_slot(n, c, nrm, tex, isl):
    return ["grille" if n == "Object_11" else "satin"] * len(c)


def slot_of(name, mat):
    if name in DROP: return None
    if name in FACE_TEX: return "per face"
    if name in WHEEL: return "wheel"
    return SLOTS.get(name)


def wheels(meshes, vco):
    out = {}
    for n, o, sx in (("wheel_fl", "Object_50", 1), ("wheel_fr", "Object_64", -1), ("wheel_rl", "Object_103", 1), ("wheel_rr", "Object_103", -1)):
        c = vco(meshes[o].data); c = c[c[:, 0] * sx > 0]; a, b = c.min(0), c.max(0); r = float(b[2] - a[2]) / 2
        front = n[6] == "f"
        out[n] = {"x": float(a[0] + b[0]) / 2, "y": float(a[1] + b[1]) / 2, "z": float(a[2] + b[2]) / 2, "r": r, "width": 0.25 if front else float(b[0] - a[0]), "rim_r": r * 0.8}
    return out


def EXTRAS(gb, bvh, level, wheels, T):
    """One closed dark strip behind the rear grille sheet: the sheet's small holes no longer show the cabin."""
    import bmesh
    ys = [gb.ray_hit(bvh, (x, 4.0, z), (0, -1, 0), 8.0)[0] for x in (-0.4, 0.0, 0.4) for z in (0.38, 0.42, 0.46)]
    ys = [q.y for q in ys if q is not None]
    if not ys: gb.log("wraith: no rear grille for the dark strip"); return []
    y = min(ys) - 0.05
    bm = bmesh.new(); gb.corner_uv(bm); gb._box(bm, (0.0, y, 0.41), (1.3, 0.04, 0.16), "gloss_black")
    gb.log("wraith: dark strip behind the rear grille at y %.3f" % y)
    return [gb.new_obj("rear_grille_back", bm)]
