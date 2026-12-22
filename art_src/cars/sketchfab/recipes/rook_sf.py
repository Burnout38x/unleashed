"""Rook from "Predator LTA Military Vehicle" by Vijaysarathi (CC BY). The source is one mesh with one material, so
every face takes its slot from its loose piece, its place and the source's own textures (face_slot): the emission
map marks the lamps, the metal map the windows, the colour map's brightness the bare metal of the springs.
Left out: the roof gun, its mount and both barrels (cut, and the hole in the roof closed, see cut), and the source's
wheels (the game's modelled wheels take their place). The lettering ("XT - N 2021", the maker line on the sill) lives
only in the colour map, which the game never uses; the normal map is flattened under it (DETAIL_MASK).
The ends are stretched by 1.2 cm each (SHAPE) so the wheelbase fits the game's box."""
import numpy as np

HINTS = {"note": "Rook, from a Sketchfab model by Vijaysarathi (CC BY). Written by art_src/cars/sketchfab/tools/sf_build.py.",
         "length_m": 4.2, "paint_default": "#34373b", "maker": "kelvane", "model_cell": "model_rook", "rim_ratio": 0.62,
         "wheel_design": {"spokes": 10, "split": False}, "arch_gap": 0.03, "crease_deg": 38,
         "tyre_tread": {"blocks": 36, "depth": 0.018}, "roster_id": "rook",
         "look": {"paint_params": {"clearcoat_amount": 0.15, "clearcoat_roughness": 0.35, "roughness": 0.55, "metallic": 0.1, "flake_amount": 0.0}}}
BELT, LIGHT_Z, WS_BASE_Y = 0.84, 0.63, -1.04
MIRROR_FILL = [((0.15, -2.2, 0.25), (0.85, -1.7, 0.9))]   # the front bumper round the right tow hook, from the left side
FILL_HOLES = 0.3             # close small holes in the panels (a torn triangle in the left head lamp box)
VIS_LOW = True
ARCH = False                 # the body has its own arches
FACE_TEX = {"defaultMaterial", "defaultMaterial.001"}
DETAIL = ["defaultMaterial"]          # the author's normal map (panel lines, rivets, dents) and roughness (wear)
DETAIL_NORMAL = True
DETAIL_GAIN = 1.0
DETAIL_ROUGH = 0.6
DETAIL_MASK_GROW = 3
LENS = [(["lights_on", "blade_light"], "lamp_lens", 0.0025), (["brake", "tail_light"], "tail_lens", 0.0025)]
# the author's dark turbine rim (rear left), on the game's tyre with an open block tread
RIM = ["defaultMaterial"]
RIM_REPLACES = ("wheel_cover", "metal")
BEAD_RING = True             # closes the step between the tyre bead and the rim edge     # the game's barrel and dark well stay behind it: nothing to see through
RIM_N = {"top": 6000, 0: 3600, 1: 1300, 2: 500, 3: 170}


def rim_faces(c):
    x, y, z, r, w = W_R
    return (c[:, 0] > 0.36) & (np.hypot(c[:, 1] - y, c[:, 2] - z) < 0.64 * r)


def rim_slot(rf, x):
    return "wheel_cover" if rf > 0.93 else "metal" if rf < 0.22 else "gloss_black"


# source wheel centres (x, y, z), radius, width: the front wheels are smaller than the rear
W_F, W_R = (0.387, -0.7335, -0.2225, 0.1515, 0.17), (0.390, 0.656, -0.1895, 0.1815, 0.204)
BADGES = [{"slot": "badge_emblem", "centre": (0, -1.87, 0.74), "out": (0, -0.7, 0.7), "w": 0.08, "h": 0.08},
          {"slot": "badge_wordmark", "centre": (0.415, 2.1, 0.66), "out": (0, 1, 0), "w": 0.12, "h": 0.05, "flat": "fixed"},
          {"slot": "badge_model", "centre": (-0.415, 2.1, 0.66), "out": (0, 1, 0), "w": 0.12, "h": 0.05, "flat": "fixed"},
          {"slot": "badge_plate", "centre": (0, 2.1, 0.50), "out": (0, 1, 0), "w": 0.26, "h": 0.11}]


def SHAPE(n, co):
    out = co.copy(); a = np.abs(co[:, 1]); t = np.clip((a - 0.86) / 0.11, 0, 1)
    out[:, 1] += np.sign(co[:, 1]) * 0.012 * t * t * (3 - 2 * t)
    return out


def slot_of(name, mat):
    return "per face" if name in FACE_TEX else None


def cut(n, c):
    """The gun mount on the roof behind the cabin (the roof itself is below z 0.215)."""
    return (c[:, 1] > 0.06) & (c[:, 1] < 0.45) & (c[:, 2] > 0.22) & (np.abs(c[:, 0]) < 0.30)


def _in_wheel(c):
    out = np.zeros(len(c), bool)
    for x, y, z, r, w in (W_F, W_R):
        out |= (np.abs(np.abs(c[:, 0]) - x) < w / 2 + 0.03) & (np.hypot(c[:, 1] - y, c[:, 2] - z) < r + 0.01)
    return out


def face_slot(n, c, nrm, tex, isl):
    ic = (isl["lo"] + isl["hi"]) / 2; size = isl["hi"] - isl["lo"]
    wheel_isl = _in_wheel(ic) & (np.abs(ic[:, 0]) > 0.33)
    under_isl = (np.abs(ic[:, 0]) < 0.33) & (isl["hi"][:, 2] < -0.0) & (size[:, 1] < 0.4)   # suspension, springs
    gun_isl = ((isl["lo"][:, 2] > 0.255) & (isl["hi"][:, 1] < 0.5)) | \
              ((isl["lo"][:, 2] > 0.235) & (isl["lo"][:, 1] > -0.65) & (isl["hi"][:, 1] < 0.2) & (np.abs(ic[:, 0]) < 0.15) & (size[:, 0] < 0.12))   # barrel slivers
    rack_isl = (isl["lo"][:, 2] > 0.1) & (isl["hi"][:, 1] < -0.15) & (size[:, 0] > 0.5)
    base = tex.get("base", np.zeros((len(c), 3))); emit = tex.get("emit", np.zeros((len(c), 3))); orm = tex.get("orm", np.zeros((len(c), 3)))
    lum = base.mean(1); el = emit.max(1); rough, metal = orm[:, 1], orm[:, 2]
    # a lamp is symmetric: an emissive face without an emissive twin on the other side is light bled from the map
    em = np.flatnonzero(el > 0.2); twin = np.zeros(len(c), bool)
    if len(em):
        P = c[em]; Q = P * np.array([-1, 1, 1])
        d = np.sqrt(((Q[:, None, :] - P[None, :, :]) ** 2).sum(-1)).min(1) if len(em) < 4000 else np.zeros(len(em))
        twin[em] = d < 0.012
    out = []
    for i in range(len(c)):
        k = isl["id"][i]; x, y, z = c[i]
        if el[i] > 0.2 and not twin[i]:
            out.append("gloss_black"); continue
        if wheel_isl[k]: out.append("wheel"); continue
        if gun_isl[k]: out.append(None); continue
        if rack_isl[k]: out.append("grille"); continue
        if el[i] > 0.2 and abs(nrm[i, 1]) < 0.5:
            out.append("gloss_black"); continue     # light from the emission map bled onto a side wall of a lamp box
        if el[i] > 0.2:
            if y < 0: out.append("lights_on" if el[i] > 0.75 else "blade_light")
            elif emit[i, 1] > 0.5 * emit[i, 0]: out.append("tail_light")
            else: out.append("brake" if z > -0.1 else "tail_light")
            continue
        if under_isl[k]: out.append("metal" if lum[i] > 0.5 else "satin"); continue
        if metal[i] > 0.6 and lum[i] < 0.4 and rough[i] > 0.35 and z > 0.0 and -0.56 < y < 0.25 and abs(x) < 0.42:
            out.append("glass"); continue
        if metal[i] > 0.6:
            out.append("satin" if lum[i] > 0.45 else "gloss_black"); continue     # the source's bare metal is dark and dull
        out.append("paint")
    return out


def DETAIL_MASK(col):
    """Lettering painted in the colour map (linear values): yellow figures, and light strokes that stand out of
    the panel around them (the maker line on the sill)."""
    r, g, b = col[..., 0], col[..., 1], col[..., 2]
    yellow = (r > 0.22) & (g > 0.12) & (b < 0.4 * g) & (r - b > 0.18)
    lum = col.mean(-1); k = 9; c = np.cumsum(np.cumsum(np.pad(lum, k), 0), 1)
    loc = (c[2 * k:, 2 * k:] - c[:-2 * k, 2 * k:] - c[2 * k:, :-2 * k] + c[:-2 * k, :-2 * k]) / (2 * k) ** 2
    loc = np.pad(loc, ((0, lum.shape[0] - loc.shape[0]), (0, lum.shape[1] - loc.shape[1])), mode="edge")
    return yellow | ((lum - loc > 0.13) & (lum > 0.14))


def wheels(meshes, vco):
    out = {}
    for n, (x, y, z, r, w), sx in (("wheel_fl", W_F, 1), ("wheel_fr", W_F, -1), ("wheel_rl", W_R, 1), ("wheel_rr", W_R, -1)):
        out[n] = {"x": sx * x, "y": y, "z": z, "r": r, "width": w, "rim_r": r * 0.62}
    return out


def struts(gb, bvh, T):
    """Four short posts under the windscreen grid down to the shell (the source's grid floats over its screen)."""
    import bmesh
    from mathutils import Vector
    bm = bmesh.new(); gb.corner_uv(bm); made = 0
    for sx in (-0.26, 0.26):
        for sy in (-0.44, -0.23):
            p = T @ Vector((sx, sy, 0.0)); hits = []; z = 2.5
            for _ in range(6):
                loc, nrm = gb.ray_hit(bvh, (p.x, p.y, z), (0, 0, -1), 3.0)
                if loc is None: break
                hits.append(loc.z); z = loc.z - 0.004
            if len(hits) < 2: continue
            top = hits[0]; low = next((h for h in hits[1:] if h < top - 0.02), None)
            if low is None: continue
            gb._box(bm, (p.x, p.y, (top + low) / 2), (0.016, 0.016, top - low + 0.006), "gloss_black"); made += 1
    gb.log("rook: %d posts under the windscreen grid" % made)
    return gb.new_obj("grid_posts", bm) if made else None


def EXTRAS(gb, bvh, level, wheels, T):
    """The game's ember slit across the tail (the source has only round lamps): a lit strip in a dark channel on
    the rear box between the lamp pods; posts under the windscreen grid."""
    out = [struts(gb, bvh, T)]
    if level == 3:
        return out
    n = 16 if level in ("top", 0) else 8
    return out + [gb.strip_light(bvh, np.linspace(-0.27, 0.27, n), 0.93, False, "tail_light", h=0.012, proud=0.008,
                                 depth=0.004, lip=0.003, name="tail_ember")]


# ---- real windows and a simple cabin (the source paints its windows on the shell)
PAINT_ROUGH_ADD = 0.38      # a matt to satin armour: rougher paint through the rough_metal map
PAINT_METAL_OFF = 0.85      # and almost no metal flop
WINDOW_INSET = 0.015
DUST = 0.25                 # the road dust bake read as a pale smear on the dark sill
WINDOW_FRAME = "gloss_black"
SIDE_WIN = np.array([(-0.171, 0.047), (-0.120, 0.140), (0.120, 0.145), (0.150, 0.135), (0.176, 0.052)])   # source (y, z)


def _inside(p, poly):
    y, z = p[:, 0], p[:, 1]; out = np.zeros(len(p), bool); j = len(poly) - 1
    for i in range(len(poly)):
        yi, zi = poly[i]; yj, zj = poly[j]
        cross = ((zi > z) != (zj > z)) & (y < (yj - yi) * (z - zi) / (zj - zi + 1e-12) + yi)
        out ^= cross; j = i
    return out


def window(n, c, nrm, isl):
    if n != "defaultMaterial":
        return np.zeros(len(c), bool)
    size = isl["hi"] - isl["lo"]
    rack = ((isl["lo"][:, 2] > 0.1) & (isl["hi"][:, 1] < -0.15) & (size[:, 0] > 0.5))[isl["id"]]
    gun = ((isl["lo"][:, 2] > 0.235) & (isl["hi"][:, 1] < 0.5))[isl["id"]]      # the barrels lie over the screen: never glass
    side = (np.abs(c[:, 0]) > 0.25) & (nrm[:, 0] * np.sign(c[:, 0]) > 0.5) & _inside(c[:, 1:3], SIDE_WIN)
    screen = ~rack & (nrm[:, 2] > 0.5) & (c[:, 1] > -0.45) & (c[:, 1] < -0.21) & (np.abs(c[:, 0]) < 0.27) & (c[:, 2] > 0.10) & (c[:, 2] < 0.23) & ~gun
    return side | screen


def CABIN(gb, T, level):
    """Floor, dash, rear wall and two seats (source units, inside the shell)."""
    import bmesh
    from mathutils import Vector
    bm = bmesh.new(); gb.corner_uv(bm); k = T.to_scale().x
    def box(lo, hi, slot):
        lo_, hi_ = T @ Vector(lo), T @ Vector(hi)
        gb._box(bm, (lo_ + hi_) / 2, tuple(abs(a - b) for a, b in zip(hi_, lo_)), slot)
    box((-0.30, -0.42, -0.17), (0.30, 0.10, -0.15), "interior")           # floor
    box((-0.30, -0.44, -0.15), (0.30, -0.36, 0.06), "interior")           # dash
    box((-0.30, 0.08, -0.15), (0.30, 0.11, 0.18), "interior")             # rear wall
    box((-0.03, -0.36, -0.15), (0.03, 0.05, -0.06), "interior")           # tunnel between the seats
    for sx in (1, -1):
        x0, x1 = sorted((sx * 0.05, sx * 0.25))
        box((x0, -0.12, -0.15), (x1, 0.06, -0.09), "leather")             # cushion
        box((x0, 0.04, -0.09), (x1, 0.075, 0.05), "leather")              # back, below the side window's rear half
        xm = (x0 + x1) / 2
        box((xm - 0.035, 0.045, 0.05), (xm + 0.035, 0.07, 0.10), "leather")  # a narrow head rest
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return [gb.new_obj("cab_box", bm)]
