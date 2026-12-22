"""Adds Lowtide Quarter's own keys to the track.json the shared import tool
wrote (tools/track_import/import_track.gd): the name, the hover lane, the
Updraft gap, the covered section, the Sprint layout and the place sections.
python3 finish_json.py
"""
import json, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import layout

ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
G = os.path.join(ROOT, "games", "unleashed", "tracks", "lowtide")
path = os.path.join(G, "track.json")
d = json.load(open(path))
pd = json.load(open(os.path.join(HERE, "place_data.json")))
d["name"] = "Lowtide Quarter"
# The shared tool puts s = 0 eight metres ahead of the pole (the first
# track's grid); this grid's pole is 4 m behind the line (design 3.6), so turn
# the samples to start on the line at (0, 4.0, -150).
c = d["centre"]
k0 = min(range(len(c)), key=lambda k: (c[k][0] - 0.0) ** 2 + (c[k][2] + 150.0) ** 2)
if k0 != 0:
    n = len(c)
    step = d["length_m"] / n
    shift = (n - k0) * step if k0 > n // 2 else -k0 * step
    for key in ("centre", "race", "speed_kmh"):
        if len(d.get(key, [])) == n:
            d[key] = d[key][k0:] + d[key][:k0]
    L = d["length_m"]
    d["gates"] = sorted(round((g + shift) % L, 3) for g in d["gates"])
    d["cams"] = [[cm[0], cm[1], cm[2], round((cm[3] + shift) % L, 3)] for cm in d["cams"]]
    print("finish_json: start line moved by %.2f m (sample %d)" % (shift, k0))
d["hover_lanes"] = pd["hover_lanes"]
d["updraft_gap"] = pd["updraft_gap"]
d["low_roofs"] = pd["low_roofs"]
d["wheeled_sector"] = pd["wheeled_sector"]
s0, s1 = layout.SPRINT
d["sprints"] = [[s0, s1]]
# the Sprint as a layout of its own: same road, run once from s 80 to s 2,050
# (1,970 m), its grid on Foundry Row 80 m further on, gates at sprint s 480,
# 960, 1,440 (lap s plus 80) and the finish
grid = []
for k, sp in enumerate(d["spawns"]):
    grid.append([sp[0], sp[1], round(sp[2] - 80.0, 3), sp[3]])
d["variants_layout"] = {
    "circuit": {"loop": True, "length_m": d["length_m"]},
    "sprint": {"loop": False, "s0": s0, "s1": s1, "length_m": round(s1 - s0, 3),
               "gates": [480.0, 960.0, 1440.0], "finish": round(s1 - s0, 3), "spawns": grid,
               "start": [0.0, 4.0, -230.0], "finish_point": [410.8, 2.0, -477.9]},
    "reverse": {"note": "the same centre line run backwards; the grid faces south at z -154 to -242"},
}
# sound: the ambience and its emitters (Godot coordinates), for the race's
# sound to place without editing this place's files
d["ambience"] = "city"
d["ambience_emitters"] = [
    {"kind": "crowd", "pos": [30.0, 6.0, -150.0], "radius": 70.0},     # grid grandstand
    {"kind": "crowd", "pos": [366.0, 8.0, -545.0], "radius": 55.0},    # market square stand
    {"kind": "crowd", "pos": [1068.0, 4.0, -499.0], "radius": 45.0},   # pier hairpin stand
    {"kind": "crowd", "pos": [405.0, 3.0, -80.0], "radius": 70.0},     # park fence (esses)
    {"kind": "crowd", "pos": [900.0, 3.5, -498.0], "radius": 90.0},    # Meridian esplanade
    {"kind": "crowd", "pos": [700.0, 6.0, -535.0], "radius": 50.0},    # lock approach fence
    {"kind": "startline", "pos": [0.0, 4.5, -150.0], "radius": 40.0},
    {"kind": "pit", "pos": [16.0, 4.5, -180.0], "radius": 150.0},
    {"kind": "machinery", "pos": [180.0, 2.5, 60.0], "radius": 140.0},  # works yard
    {"kind": "gulls", "pos": [700.0, 3.0, -470.0], "radius": 220.0},   # waterfront
    {"kind": "gulls", "pos": [655.0, 5.0, -540.0], "radius": 60.0},    # lock bridge
]
d.setdefault("place", {})
d["place"]["sections"] = pd["sections"]
# the hidden shortcuts (shortcuts.py, SHORTCUTS.md): each one's own centre
# line every 2 m in Godot terms, where it leaves and rejoins the lap, who may
# use it, its speed profile for the computer drivers, and the time it gains
import shortcuts
cl = d["centre"]
step = d["length_m"] / len(cl)


def lap_s(x, z):
    k = min(range(len(cl)), key=lambda k: (cl[k][0] - x) ** 2 + (cl[k][2] - z) ** 2)
    return round(k * step, 2)


class _Line:
    pass


out = []
for sc_def, sc in zip(shortcuts.DEFS, pd.get("shortcuts", [])):
    assert sc_def["id"] == sc["id"]
    line = _Line()
    line.xy = [tuple(p) for p in sc["xy"]]
    n = len(line.xy)
    length = sum(((line.xy[k + 1][0] - line.xy[k][0]) ** 2 + (line.xy[k + 1][1] - line.xy[k][1]) ** 2) ** 0.5 for k in range(n - 1))
    line.n, line.step = n, length / (n - 1)
    line.kappa = shortcuts.Cut._curvature(line)
    s_in = lap_s(line.xy[0][0], -line.xy[0][1])
    s_out = lap_s(line.xy[-1][0], -line.xy[-1][1])
    v_in = d["speed_kmh"][int(s_in / step) % len(cl)] / 3.6
    v_out = d["speed_kmh"][int(s_out / step) % len(cl)] / 3.6
    wheels = shortcuts.speed_profile(line, v_in=v_in, v_out=v_out)
    hover = shortcuts.speed_profile(line, lat_accel=17.5 * 0.77, brake=12.0 * 0.8333, v_in=v_in, v_out=v_out)
    w = sc_def["width"]
    # the lap distance each centre point stands for: where it runs beside the
    # lap (until its centre is a metre past the road edge) its projection on
    # the lap, in between a straight share of the span it replaces
    proj = []
    for (x, y) in line.xy:
        z = -y
        k = min(range(len(cl)), key=lambda k: (cl[k][0] - x) ** 2 + (cl[k][2] - z) ** 2)
        best = None
        for kk in (k - 1, k):
            a0, a1 = cl[kk % len(cl)], cl[(kk + 1) % len(cl)]
            dx, dz = a1[0] - a0[0], a1[2] - a0[2]
            ll = dx * dx + dz * dz
            t = max(0.0, min(1.0, ((x - a0[0]) * dx + (z - a0[2]) * dz) / max(ll, 1e-9)))
            px, pz = a0[0] + dx * t, a0[2] + dz * t
            d2 = (x - px) ** 2 + (z - pz) ** 2
            if best is None or d2 < best[0]:
                best = (d2, (kk + t) * step, a0[3])
        proj.append((best[1], best[0] ** 0.5 - best[2] * 0.5))
    k_in = next(k for k in range(n) if proj[k][1] > 1.0)
    k_out = next(k for k in range(n - 1, -1, -1) if proj[k][1] > 1.0)
    lap_s_list = []
    for k in range(n):
        if k <= k_in or k >= k_out:
            v = proj[k][0]
        else:
            f = (k - k_in) / float(k_out - k_in)
            v = proj[k_in][0] + (proj[k_out][0] - proj[k_in][0]) * f
        lap_s_list.append(round(v, 2))
    for k in range(1, n):
        lap_s_list[k] = max(lap_s_list[k], lap_s_list[k - 1] + 0.05)
    rec = {
        "id": sc_def["id"], "name": sc_def["name"],
        "entry_s": s_in, "exit_s": s_out,
        "side": "left" if sc_def["side"] > 0 else "right",
        "length_m": round(length, 2), "width_m": w,
        "centre": [[round(p[0], 3), z, round(-p[1], 3), w] for p, z in zip(line.xy, sc["floor"])],
        "lap_s": lap_s_list,
        "replaces_checkpoints": [cp for cp in d["checkpoints"] if s_in < cp < s_out],
        "drive_types": sc_def["drive_types"],
        "surface": sc_def["surface"] + "_",
        "hidden": True,
        "hidden_by": sc_def["hidden_by"],
        "openings": sc["openings"],
        "low_roofs": [sc["roof"]] if sc["roof"] else [],
        "ceiling_m": sc_def.get("ceiling", 0.0),
        "water": [sc["pond"]] if sc.get("pond") else [],
        "speed_kmh": [round(v * 3.6, 1) for v in wheels],
        "hover_speed_kmh": [round(v * 3.6, 1) for v in hover],
        "respawns": sc["respawns"],
        "time_gain_s": sc_def.get("measured_gain", {}),
        "hidden_frame_share": sc_def.get("frame_share", 0.0),
        "design_gain_s": sc_def["design_gain"],
        "ai": sc_def["ai"],
        "map_found_key": "shortcuts_found/lowtide/" + sc_def["id"],
    }
    out.append(rec)
d["shortcuts"] = out
json.dump(d, open(path, "w"))
# the lamps (Godot coordinates) for the place script's live light pool on
# desktop: [x, y, z, r, g, b, foot light, reach]
place_path = os.path.join(G, "place.json")
pj = json.load(open(place_path))
pj["lamps"] = [[round(l[0], 2), round(l[2], 2), round(-l[1], 2), l[3], l[4], l[5], l[6], l[7]]
               for l in pd["lamps"] if l[6] >= 0.3]
pj["sections"] = pd["sections"]
json.dump(pj, open(place_path, "w"), indent=1)
print("finish_json: place.json %d lamps" % len(pj["lamps"]))
print("finish_json: %s (%.1f m, %d samples, %d gates, %d cams, %d shortcuts)" % (
    path, d["length_m"], len(d["centre"]), len(d["gates"]), len(d["cams"]), len(d["shortcuts"])))
