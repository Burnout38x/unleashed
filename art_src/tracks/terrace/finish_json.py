"""Adds the Terrace Pass's own keys to the track.json the shared import tool
wrote (tools/track_import/import_track.gd): the name, the hover lane, the
Updraft gap, the covered stretches, the Sprint layout, the
place sections and the hidden shortcut.
python3 finish_json.py
"""
import json, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import layout

ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
G = os.path.join(ROOT, "games", "unleashed", "tracks", "terrace")
path = os.path.join(G, "track.json")
d = json.load(open(path))
pd = json.load(open(os.path.join(HERE, "place_data.json")))
LAP = layout.Lap()
d["name"] = "Terrace Pass"
# the game skips a place with this flag until the lead approves it (keep it until then)
# approved by the lead (round four): no "unfinished" flag, the game offers the place
d.pop("unfinished", None)
# The shared tool puts s = 0 eight metres ahead of the pole; this grid's pole
# is 4 m behind the line, so turn the samples to start on the line at (150, h, 0).
c = d["centre"]
k0 = min(range(len(c)), key=lambda k: (c[k][0] - 150.0) ** 2 + (c[k][2] - 0.0) ** 2)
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
# the spans in place_data.json are distances in plan (layout.py); on a
# mountain the lap measured along the road is longer, so each is moved to
# the lap distance of the centre sample at the same place
_cl = d["centre"]
_step = d["length_m"] / len(_cl)


def to3d(s_plan):
    i = LAP.index(s_plan)
    x, y = LAP.xy[i]
    k = min(range(len(_cl)), key=lambda k: (_cl[k][0] - x) ** 2 + (_cl[k][2] + y) ** 2)
    return round(k * _step, 1)


for key in ("hover_lanes", "low_roofs"):
    pd[key] = [[to3d(r[0]), to3d(r[1])] + list(r[2:]) for r in pd[key]]
for key in ("updraft_gap", "wheeled_sector", "switchbacks", "sprint"):
    a3 = to3d(pd[key][0]) if pd[key][0] > 0 else pd[key][0]
    pd[key] = [a3, round(a3 + (to3d(pd[key][1]) - to3d(pd[key][0]) if key != "updraft_gap" else pd[key][1] - pd[key][0]), 1)]
d["hover_lanes"] = pd["hover_lanes"]
d["updraft_gap"] = pd["updraft_gap"]
d["low_roofs"] = pd["low_roofs"]
d["wheeled_sector"] = pd["wheeled_sector"]
d["switchbacks"] = pd["switchbacks"]
s0, s1 = pd["sprint"]
d["sprints"] = [[s0, s1]]
cl = d["centre"]
step = d["length_m"] / len(cl)


def at(s):
    k = int(round(s / step)) % len(cl)
    return [round(cl[k][0], 3), round(cl[k][1], 3), round(cl[k][2], 3)]


# the Sprint as a layout of its own: the same road run once from s0 to s1, its
# grid on the Valley Straight 80 m further on, three gates (lap gates inside the span) and the finish
grid = [[round(sp[0] + s0, 3), sp[1], sp[2], sp[3]] for sp in d["spawns"]]
sgates = [round(g - s0, 3) for g in d["gates"] if s0 + 60.0 < g < s1 - 60.0][:3]
d["variants_layout"] = {
    "circuit": {"loop": True, "length_m": d["length_m"]},
    "sprint": {"loop": False, "s0": s0, "s1": s1, "length_m": round(s1 - s0, 3),
               "gates": sgates, "finish": round(s1 - s0, 3), "spawns": grid,
               "start": at(s0), "finish_point": at(s1)},
    "reverse": {"note": "the same centre line run backwards; the grid faces west on the Valley Straight"},
}
# sound: the ambience bed and its emitters (Godot coordinates)


def g(s, side=0.0, up=3.0):
    i = LAP.index(s)
    x, y, z = LAP.point(i, side, up)
    return [round(x, 1), round(z, 1), round(-y, 1)]


d["ambience"] = "saltline"
d["ambience_emitters"] = [
    {"kind": "crowd", "pos": g(0.0, 18.0, 5.0), "radius": 70.0},
    {"kind": "crowd", "pos": g(LAP.sec("H2 Hairpin", 0.5), 20.0, 5.0), "radius": 45.0},
    {"kind": "crowd", "pos": g(LAP.sec("T9 Weir", 0.5), 20.0, 5.0), "radius": 50.0},
    {"kind": "startline", "pos": g(0.0, 0.0, 1.5), "radius": 40.0},
]
d.setdefault("place", {})
d["place"]["sections"] = pd["sections"]
# the hidden shortcut (shortcuts.py, SHORTCUTS.md): its own centre line every
# 2 m in Godot terms, where it leaves and rejoins the lap, who may use it, its
# speed profile for the computer drivers, and the time it gains
import shortcuts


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
    # a centimetre past the sample: s / step must not fall a hair short of it
    s_in = lap_s(line.xy[0][0], -line.xy[0][1]) + 0.01
    s_out = lap_s(line.xy[-1][0], -line.xy[-1][1]) + 0.01
    v_in = d["speed_kmh"][int(s_in / step) % len(cl)] / 3.6
    v_out = d["speed_kmh"][int(s_out / step) % len(cl)] / 3.6
    wheels = shortcuts.speed_profile(line, v_in=v_in, v_out=v_out)
    hover = shortcuts.speed_profile(line, lat_accel=17.5 * 0.77, brake=12.0 * 0.8333, v_in=v_in, v_out=v_out)
    w = sc_def["width"]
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
    out.append({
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
        # the plan's s to the s along the road (the lap climbs)
        "openings": [[round(to3d(a), 2), round(to3d(b), 2)] for a, b in sc["openings"]],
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
        "map_found_key": "shortcuts_found/terrace/" + sc_def["id"],
    })
d["shortcuts"] = out
json.dump(d, open(path, "w"))
# the lamps (Godot coordinates) for the place script's live light pool:
# [x, y, z, r, g, b, foot light, reach]
place_path = os.path.join(G, "place.json")
pj = json.load(open(place_path)) if os.path.exists(place_path) else {}
pj["lamps"] = [[round(l[0], 2), round(l[2], 2), round(-l[1], 2), l[3], l[4], l[5], l[6], l[7]]
               for l in pd["lamps"] if l[6] >= 0.3]
pj["sections"] = pd["sections"]
json.dump(pj, open(place_path, "w"), indent=1)
print("finish_json: place.json %d lamps" % len(pj["lamps"]))
print("finish_json: %s (%.1f m, %d samples, %d gates, %d cams, %d shortcuts)" % (
    path, d["length_m"], len(d["centre"]), len(d["gates"]), len(d["cams"]), len(d["shortcuts"])))
