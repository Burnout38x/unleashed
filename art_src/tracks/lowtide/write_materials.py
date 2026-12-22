"""Writes Lowtide Quarter's Godot materials (G/tracks/lowtide/materials/*.tres
and materials/low/*.tres for phones) from the shaders and textures.
python3 write_materials.py   (after make_textures.py and make_lightmap.py)

Every tiling scale comes from palette.TEXEL (UV in metres times 1 / the
metres one repeat covers), so each map lands at about 1024 texels per metre;
the test checks it. Phones drop the fine normal maps (flat at phone
resolution, and video memory saved); everything else is shared.
"""
import os, sys, json, struct, zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import palette

ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
G = os.path.join(ROOT, "games", "unleashed", "tracks", "lowtide")
RES = "res://games/unleashed/tracks/lowtide/"
TEX = os.path.join(G, "textures")

T = {k: RES + "textures/" + v for k, v in {
    "asphalt_diff": "asphalt_diff.jpg", "asphalt_nor": "asphalt_nor.jpg", "asphalt_rough": "asphalt_rough.jpg",
    "road2_diff": "road2_diff.jpg", "road2_nor": "road2_nor.jpg", "road2_rough": "road2_rough.jpg",
    "concrete_diff": "concrete_diff.jpg", "concrete_nor": "concrete_nor.jpg",
    "brick_diff": "brick_diff.jpg", "brick_nor": "brick_nor.jpg", "plaster_diff": "plaster_diff.jpg",
    "stone_diff": "stone_diff.jpg", "setts_diff": "setts_diff.jpg", "setts_nor": "setts_nor.jpg",
    "paving_diff": "paving_diff.jpg", "paving_nor": "paving_nor.jpg",
    "macro": "macro.png", "signs": "signs.png", "cards": "cards.png", "lightmap": "lightmap.png",
    "pal_a": "props_albedo.png", "pal_orm": "props_orm.png", "pal_e": "props_emit.png"}.items()}


def sc(key):
    return "%.5f" % (1.0 / palette.TEXEL[key][2])


def _png_black(path, w, h):
    raw = b"".join(b"\x00" + b"\x00\x00\x00" * w for _ in range(h))

    def chunk(t, d):
        c = struct.pack(">I", len(d)) + t + d
        return c + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


if not os.path.exists(os.path.join(TEX, "lightmap.png")):
    os.makedirs(TEX, exist_ok=True)
    _png_black(os.path.join(TEX, "lightmap.png"), 64, 48)
    print("write_materials: lightmap.png missing, wrote a black stand in (run make_lightmap.py)")

COMMON_TEX = {"lightmap": "lightmap"}
COMMON = {"lm_rect": "Vector4(%.3f, %.3f, %.3f, %.3f)" % (palette.LM_X0, palette.LM_Y1, palette.LM_W, palette.LM_H),
          "lm_scale": "%.3f" % palette.LM_SCALE}

MATS = {
    "road_asphalt": ("road", {"detail_albedo": "asphalt_diff", "detail_normal": "asphalt_nor", "detail_rough": "asphalt_rough",
                              "scan2_albedo": "road2_diff", "scan2_normal": "road2_nor", "scan2_rough": "road2_rough",
                              "setts_albedo": "setts_diff", "setts_normal": "setts_nor", "macro": "macro"},
                     {"detail_scale": sc("asphalt"), "scan2_scale": sc("road2"), "setts_scale": sc("setts"), "lm_strength": "1.9", "tunnel_strength": "3.2",
                      # the desktop scene on the phone renderer (tier high there): its lift
                      "road_phone_lift": "0.6"}),
    "road_kerb": ("kerb", {"detail_albedo": "concrete_diff", "detail_normal": "concrete_nor", "macro": "macro"},
                  {"detail_scale": sc("concrete"), "lm_strength": "1.8", "tunnel_strength": "2.5"}),
    "road_paint": ("paint", {"macro": "macro"}, {"lm_strength": "1.6"}),
    "wall_concrete": ("wall", {"detail_albedo": "concrete_diff", "detail_normal": "concrete_nor", "macro": "macro"},
                      {"detail_scale": sc("concrete")}),
    "ground": ("ground", {"detail_albedo": "paving_diff", "detail_normal": "paving_nor", "setts_albedo": "setts_diff",
                          "setts_normal": "setts_nor", "concrete_albedo": "concrete_diff", "macro": "macro"},
               {"detail_scale": sc("paving"), "setts_scale": sc("setts"), "concrete_scale": sc("concrete"), "lm_strength": "1.7"}),
    "water": ("water", {"macro": "macro"}, {}),
    "water_pond": ("water", {"macro": "macro"}, {"ripple_scale": "0.3", "streak_strength": "0.12", "skyline_strength": "0.35"}),
    "facade": ("facade", {"brick_albedo": "brick_diff", "brick_normal": "brick_nor", "plaster_albedo": "plaster_diff",
                          "stone_albedo": "stone_diff", "concrete_albedo": "concrete_diff", "macro": "macro"},
               {"brick_scale": sc("brick"), "plaster_scale": sc("plaster"), "stone_scale": sc("stone"),
                "concrete_scale": sc("concrete")}),
    "signs": ("signs", {"atlas": "signs", "cards": "cards", "macro": "macro"}, {}),
    "light_beam": ("beam", {}, {}),
    "lamp_halo": ("halo", {}, {}),
    "props": ("props", {"props_albedo": "pal_a", "props_orm": "pal_orm", "props_emit": "pal_e", "macro": "macro"}, {}),
}
LOW_DROP = {"road_asphalt": ["detail_normal", "setts_normal", "scan2_normal"], "road_kerb": ["detail_normal"],
            "wall_concrete": ["detail_normal"], "ground": ["detail_normal", "setts_normal"], "facade": ["brick_normal"]}


def _lin(c):
    return tuple(((v + 0.055) / 1.055) ** 2.4 if v > 0.04045 else v / 12.92 for v in c)


def _v3arr(rows):
    return "PackedVector3Array(%s)" % ", ".join("%.5f, %.5f, %.5f" % _lin(r) for r in rows)


MATS["facade"][2]["tints"] = _v3arr([palette.hex_to_srgb(h) for h in palette.TINTS])
man_path = os.path.join(TEX, "signs_manifest.json")
if os.path.exists(man_path):
    _man = json.load(open(man_path))
    MATS["signs"][2]["cell_ground"] = _v3arr(_man["cell_ground_srgb"])
    MATS["signs"][2]["cell_lettering"] = _v3arr(_man["cell_lettering_srgb"])
    MATS["signs"][2]["sdf_spread"] = "%.1f" % float(_man.get("sdf_spread_px", 8.0))


LOW_LIGHT = {"road_asphalt": {"lm_strength": "1.7", "road_phone_lift": "0.28"}, "road_kerb": {"lm_strength": "1.3"},
             "road_paint": {"lm_strength": "1.2"}, "ground": {"lm_strength": "1.3"}}


def write(name, shader, tex, params, low):
    tex = dict(tex)
    if low:
        tex = {k: v for k, v in tex.items() if k not in LOW_DROP.get(name, [])}
    tex.update(COMMON_TEX)
    ext = [("Shader", RES + "shaders/%s.gdshader" % shader)]
    for k, v in tex.items():
        ext.append(("Texture2D", T[v]))
    lines = ['[gd_resource type="ShaderMaterial" load_steps=%d format=3]\n' % (len(ext) + 1)]
    for n, (typ, path) in enumerate(ext, 1):
        lines.append('[ext_resource type="%s" path="%s" id="%d"]' % (typ, path, n))
    lines.append("\n[resource]")
    lines.append('resource_name = "%s"' % name)
    lines.append('shader = ExtResource("1")')
    for n, k in enumerate(tex.keys(), 2):
        lines.append('shader_parameter/%s = ExtResource("%d")' % (k, n))
    p = dict(COMMON)
    p.update(params)
    if low:
        p["detail_far"] = "35.0"
        # the phone renderer shows the baked street light brighter than
        # Forward+ (no glow, a different tonemap response): calibrated by eye
        # against the desktop captures in build-lowtide
        p.update(LOW_LIGHT.get(name, {}))
    for k, v in p.items():
        lines.append("shader_parameter/%s = %s" % (k, v))
    d = os.path.join(G, "materials", "low" if low else "")
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, name + ".tres"), "w") as f:
        f.write("\n".join(lines) + "\n")


for name, (shader, tex, params) in MATS.items():
    write(name, shader, tex, params, False)
    write(name, shader, tex, params, True)
print("materials written:", len(MATS) * 2)
