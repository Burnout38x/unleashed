"""Writes Saltline's Godot materials (G/tracks/saltline/materials/*.tres and
materials/low/*.tres for phones) from the shaders and textures.
python3 write_materials.py   (after build_saltline.py wrote place.json)"""
import os, json

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
G = os.path.join(ROOT, "games", "unleashed", "tracks", "saltline")
RES = "res://games/unleashed/tracks/saltline/"
place = json.load(open(os.path.join(G, "place.json")))
SUN = place["sun_dir"]

T = {k: RES + "textures/" + v for k, v in {
    "asphalt_diff": "asphalt_diff.jpg", "asphalt_nor": "asphalt_nor.jpg", "asphalt_rough": "asphalt_rough.jpg",
    "concrete_diff": "concrete_diff.jpg", "concrete_nor": "concrete_nor.jpg",
    "gravel_diff": "gravel_diff.jpg", "gravel_nor": "gravel_nor.jpg",
    "corr_diff": "corrugated_diff.jpg", "corr_nor": "corrugated_nor.jpg", "macro": "macro.png",
    "crust": "salt_crust_n.png", "water_n": "water_n.png", "signs": "signs.png",
    "cards": "cards.png", "decals": "road_decals.png",
    "pal_a": "palette_albedo.png", "pal_orm": "palette_orm.png", "pal_e": "palette_emit.png",
    # the photoreal layer (make_real.py)
    "road_a": "road_a_diff.jpg", "road_a_n": "road_a_nor.jpg", "road_b": "road_b_diff.jpg",
    "road_b_n": "road_b_nor.jpg", "road_r": "road_rough.png", "road_lap": "road_lap.png",
    "road_a_1k": "road_a_diff_1k.jpg", "road_b_1k": "road_b_diff_1k.jpg", "road_r_1k": "road_rough_1k.png",
    "ground_d": "ground_diff.jpg", "ground_n": "ground_nor.jpg", "ground_r": "ground_rough.jpg",
    "ground_d_1k": "ground_diff_1k.jpg", "gravel_r": "gravel_rough.jpg", "concrete_r": "concrete_rough.jpg"}.items()}

# texel density: every tiling map's scale comes from palette.TEXEL
import sys
sys.path.insert(0, HERE)
import palette
SC = {k: "%.5f" % (1.0 / m) for k, (_f, _px, m) in palette.TEXEL.items()}

_grid = json.load(open(os.path.join(G, "textures", "road_grid.json")))
GRID = "PackedVector2Array(%s)" % ", ".join("%.3f, %.3f" % (a, b) for a, b in _grid["slots"])
# the layered road (shaders/road_body.gdshaderinc): two 4096 px scans over 4 m
# (1024 texels per metre), their roughness and cracks, the lap map
ROAD_TEX = {"detail_albedo": "road_a", "detail_albedo_b": "road_b", "detail_normal": "road_a_n",
            "detail_normal_b": "road_b_n", "rough_pack": "road_r", "macro": "macro", "lap": "road_lap"}
ROAD_P = {"detail_scale": "0.25", "detail_scale_b": "0.25", "lap_length": "%.3f" % _grid["length_m"], "grid_slots": GRID}
MATS = {
    "road_asphalt": ("road", ROAD_TEX, dict(ROAD_P)),
    "road_runoff": ("road", ROAD_TEX, dict(ROAD_P, rubber="0.0", runoff="1.0", tone="Color(0.42, 0.41, 0.395, 1)")),
    "road_kerb": ("kerb", {"macro": "macro", "detail_albedo": "concrete_diff", "detail_normal": "concrete_nor"},
                  {"detail_scale": SC["concrete"]}),
    "road_paint": ("paint", {"macro": "macro", "detail_albedo": "asphalt_diff"}, {"detail_scale": SC["asphalt"]}),
    "road_marks": ("marks", {"decals": "decals"}, {}),
    "gravel_trap": ("gravel", {"detail_albedo": "gravel_diff", "detail_normal": "gravel_nor", "macro": "macro"},
                    {"detail_scale": SC["gravel"]}),
    "ground_salt": ("ground", {"macro": "macro", "crust": "crust", "rock_albedo": "gravel_diff",
                               "scan_albedo": "ground_d", "scan_normal": "ground_n"}, {"scan_metres": "4.0"}),
    "wall_concrete": ("wall", {"detail_albedo": "concrete_diff", "detail_normal": "concrete_nor", "macro": "macro"},
                      {"detail_scale": SC["concrete"]}),
    "props": ("props", {"palette_albedo": "pal_a", "palette_orm": "pal_orm", "palette_emit": "pal_e",
                        "detail_albedo": "concrete_diff", "macro": "macro"}, {"detail_scale": SC["concrete"]}),
    "props_corrugated": ("corrugated", {"albedo_tex": "corr_diff", "normal_tex": "corr_nor", "macro": "macro"},
                         {"metres_per_repeat": "%.3f" % palette.TEXEL["corrugated"][2]}),
    "signs": ("signs", {"atlas": "signs", "colours": "sign_cols", "cards": "cards", "macro": "macro"}, {}),
    "water_lagoon": ("water", {"waves": "water_n", "macro": "macro"}, {}),
    "brine_pool": ("pool", {"waves": "water_n", "crust": "crust", "macro": "macro"}, {}),
    "mountains": ("mountains", {"macro": "macro"}, {}),
}
# phones: decals fade sooner (24-bit depth); the fine normal maps of the
# asphalt, concrete and gravel are left out (flat at phone resolution, and
# 17 MB of video memory saved); the rest as on desktop
LOW_ONLY = {"road_marks": {"decal_far": "130.0"}}
# phones: their own shader and the 1024 px copies of the road scans
LOW_SHADER = {"road_asphalt": "road_low", "road_runoff": "road_low"}
LOW_TEX = {"road_a": "road_a_1k", "road_b": "road_b_1k", "road_r": "road_r_1k", "ground_d": "ground_d_1k"}
LOW_DROP = {"road_asphalt": ["detail_normal", "detail_normal_b"], "road_runoff": ["detail_normal", "detail_normal_b"], "road_kerb": ["detail_normal"],
            "wall_concrete": ["detail_normal"], "gravel_trap": ["detail_normal"], "ground_salt": ["scan_normal"]}
# each sign cell's ground and lettering colour, linear, as uniform arrays
_man = json.load(open(os.path.join(G, "textures", "signs_manifest.json")))


def _lin(c):
    return tuple(((v + 0.055) / 1.055) ** 2.4 if v > 0.04045 else v / 12.92 for v in c)


def _v3arr(rows):
    return "PackedVector3Array(%s)" % ", ".join("%.5f, %.5f, %.5f" % _lin(r) for r in rows)


MATS["signs"][2]["cell_ground"] = _v3arr(_man["cell_ground_srgb"])
MATS["signs"][2]["cell_lettering"] = _v3arr(_man["cell_lettering_srgb"])
MATS["signs"][1].pop("colours", None)
LOW_EXTRA = {"baked_sun": "true", "detail_far": "30.0"}
# desktop: the instanced crowd replaces the crowd cards (crowd/crowd.gd)
MATS["signs"][2]["crowd_cards"] = "false"
LOW_ONLY["signs"] = {"crowd_cards": "true"}


def write(name, shader, tex, params, low):
    lines = []
    if low:
        tex = {k: LOW_TEX.get(v, v) for k, v in tex.items() if k not in LOW_DROP.get(name, [])}
        shader = LOW_SHADER.get(name, shader)
    ext = [("Shader", RES + "shaders/%s.gdshader" % shader)]
    for k, v in tex.items():
        ext.append(("Texture2D", T[v]))
    lines.append('[gd_resource type="ShaderMaterial" load_steps=%d format=3]\n' % (len(ext) + 1))
    for n, (typ, path) in enumerate(ext, 1):
        lines.append('[ext_resource type="%s" path="%s" id="%d"]' % (typ, path, n))
    lines.append("\n[resource]")
    lines.append('resource_name = "%s"' % name)
    lines.append('shader = ExtResource("1")')
    p = dict(params)
    p["sun_dir"] = "Vector3(%f, %f, %f)" % tuple(SUN)
    if low:
        p.update(LOW_EXTRA)
        p.update(LOW_ONLY.get(name, {}))
    for n, k in enumerate(tex.keys(), 2):
        lines.append('shader_parameter/%s = ExtResource("%d")' % (k, n))
    for k, v in p.items():
        lines.append("shader_parameter/%s = %s" % (k, v))
    d = os.path.join(G, "materials", "low" if low else "")
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, name + ".tres"), "w") as f:
        f.write("\n".join(lines) + "\n")


for name, (shader, tex, params) in MATS.items():
    write(name, shader, tex, params, False)
    write(name, shader, tex, params, True)
# materials no longer used (the catch fence is drawn by signs.gdshader)
for stale in ("fence.tres", "low/fence.tres"):
    path = os.path.join(G, "materials", stale)
    if os.path.exists(path):
        os.remove(path)
print("materials written:", len(MATS) * 2)
