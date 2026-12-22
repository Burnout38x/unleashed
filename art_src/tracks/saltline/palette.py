"""The prop palette: every flat-painted surface of Saltline's props is one
swatch of a 256 x 256 atlas (16 x 16 cells of 16 px). A face points its UVs at
the centre of its swatch, so the whole prop set is one material and one draw
call per sector. Albedo is sRGB; roughness and metallic go to the ORM atlas;
emissive swatches glow (lamps, screens).

Values are physically plausible: no albedo above 0.9 or below 0.03 linear,
roughness never below 0.08.
"""

CELLS = 16
SIZE = 256

# name: (srgb hex, roughness, metallic, emission strength)
SWATCHES = [
    ("white_paint", "e9e6df", 0.45, 0.0, 0),
    ("offwhite", "d8d2c6", 0.6, 0.0, 0),
    ("concrete", "a39d93", 0.85, 0.0, 0),
    ("concrete_dark", "6f6a63", 0.9, 0.0, 0),
    ("steel", "8d9298", 0.38, 1.0, 0),
    ("steel_dark", "4a4f55", 0.45, 1.0, 0),
    ("galvanised", "a7aaa8", 0.42, 1.0, 0),
    ("rust", "7a4a32", 0.8, 0.3, 0),
    ("black_rubber", "1d1d1f", 0.88, 0.0, 0),
    ("tyre_red", "b0281e", 0.75, 0.0, 0),
    ("tyre_white", "d9d6cf", 0.75, 0.0, 0),
    ("ember", "e8631a", 0.5, 0.0, 0),        # game ember orange, as paint
    ("teal", "1aa7a8", 0.5, 0.0, 0),         # game ion teal, as paint
    ("navy", "1f2a3d", 0.55, 0.0, 0),
    ("salt_white", "eeeae2", 0.75, 0.0, 0),
    ("salt_pink", "e7c9c4", 0.8, 0.0, 0),
    ("sand", "c9b593", 0.9, 0.0, 0),
    ("rock", "6b625a", 0.9, 0.0, 0),
    ("rock_dark", "48423d", 0.92, 0.0, 0),
    ("wood", "8a6a4a", 0.8, 0.0, 0),
    ("glass", "2a3a44", 0.08, 0.0, 0),
    ("glass_warm", "5a4a3a", 0.1, 0.0, 0),
    ("seat_red", "a8322b", 0.6, 0.0, 0),
    ("seat_teal", "2b8c8e", 0.6, 0.0, 0),
    ("seat_grey", "8a8c8f", 0.6, 0.0, 0),
    ("roof_grey", "5c6166", 0.55, 0.7, 0),
    ("roof_blue", "3d5a73", 0.5, 0.4, 0),
    ("marshal_orange", "e07020", 0.55, 0.0, 0),
    ("yellow", "e0b820", 0.5, 0.0, 0),
    ("green_flag", "2a8a3a", 0.6, 0.0, 0),
    ("lamp_warm", "ffd9a0", 0.3, 0.0, 6.0),
    ("lamp_cool", "e0f0ff", 0.3, 0.0, 5.0),
    ("lamp_red_off", "3a0a08", 0.25, 0.0, 0),
    ("screen", "101418", 0.15, 0.0, 0),
    ("screen_lit", "60b8d0", 0.2, 0.0, 2.5),
    ("pipe_cream", "d6c9a8", 0.5, 0.2, 0),
    ("pipe_red", "9a3a2c", 0.5, 0.2, 0),
    ("brine_crust", "f0e0dc", 0.7, 0.0, 0),
    ("conveyor", "3a3c3f", 0.7, 0.2, 0),
    ("chevron_red", "c42a20", 0.5, 0.0, 0),
    ("asphalt_old", "3c3b3a", 0.9, 0.0, 0),
    ("crowd_a", "c8584a", 0.8, 0.0, 0),
    ("crowd_b", "3f6fa0", 0.8, 0.0, 0),
    ("crowd_c", "e3d2b0", 0.8, 0.0, 0),
    ("crowd_d", "2d2f33", 0.8, 0.0, 0),
    ("turbine_white", "e4e6e6", 0.35, 0.0, 0),
    ("turbine_grey", "b8bcbe", 0.4, 0.0, 0),
    ("nav_red", "ff3020", 0.3, 0.0, 4.0),
    ("buoy_orange", "e8631a", 0.6, 0.0, 0),
    ("canvas", "c9c0ae", 0.85, 0.0, 0),
    ("fence_post", "777b80", 0.45, 0.9, 0),
    ("scrub", "5e6248", 0.9, 0.0, 0),
    ("samphire", "8a4b3c", 0.85, 0.0, 0),
    ("scrub_dry", "8c8060", 0.9, 0.0, 0),
]

INDEX = {name: i for i, (name, *_rest) in enumerate(SWATCHES)}


def uv(name):
    """UV of the centre of a swatch (glTF convention: v grows downwards in the
    image, Blender's v grows upwards; Blender's exporter flips, so this is the
    Blender UV)."""
    i = INDEX[name]
    cx = (i % CELLS + 0.5) / CELLS
    cy = (i // CELLS + 0.5) / CELLS
    return (cx, 1.0 - cy)


def hex_to_srgb(h):
    return tuple(int(h[k:k + 2], 16) / 255.0 for k in (0, 2, 4))


# --------------------------------------------------------------------------
# Atlas layouts shared by make_textures.py (which draws them) and
# build_saltline.py (which points UVs at them). Rects are (x, y, w, h) in
# pixels, origin top left.
# --------------------------------------------------------------------------
DECAL_SIZE = 2048
# road_decals.png: multiply decals. "tyre" cells tile along their length.
DECALS = {
    "tyre": [(k * 128, 0, 128, 1024) for k in range(4)],              # 0.30 x 2.4 m of rubber streaks
    "launch": [(512 + k * 256, 0, 256, 512) for k in range(2)],       # 0.6 x 1.2 m launch smudge
    "crack_long": [(1024 + k * 128, 0, 128, 1024) for k in range(4)],  # 0.6 x 4.8 m sealed crack
    "stain": [(512 + k * 256, 512, 256, 512) for k in range(2)],      # 1.2 x 2.4 m dust and water stains
    "seam": [(1536, 0, 512, 1024)],                                   # spare long sealant run
    "crack_cross": [(0, 1024 + k * 128, 1024, 128) for k in range(4)],  # 6 x 0.75 m transverse crack
    "patch": [(1024 + (k % 2) * 512, 1024 + (k // 2) * 512, 512, 512) for k in range(4)],  # 3 x 3 m repair
    "oil": [((k % 4) * 256, 1536 + (k // 4) * 256, 256, 256) for k in range(8)],  # 1.2 m oil drops
}
# Real size in metres of each decal kind (w, h).
DECAL_METRES = {"tyre": (0.30, 2.4), "launch": (0.6, 1.2), "crack_long": (0.6, 4.8), "stain": (1.2, 2.4),
                "seam": (1.2, 2.4), "crack_cross": (6.0, 0.75), "patch": (3.0, 3.0), "oil": (1.2, 1.2)}

CARD_SIZE = 2048
# cards.png: crowd strips (five seats of 0.62 m, 3.1 x 1.356 m) and plants.
CROWD_CELLS = [((k % 2) * 1024, (k // 2) * 448, 1024, 448) for k in range(8)]
CROWD_METRES = (3.1, 1.356)
PLANT_CELLS = [(k * 256, 1792, 256, 256) for k in range(8)]
PLANT_METRES = 1.4          # each plant cell is 1.4 x 1.4 m
PLANT_KINDS = ["saltbush", "saltbush", "saltbush", "samphire", "samphire", "dry", "dry", "saltbush"]


# Texel density: metres covered by one repeat of each tiling map, and its
# size in pixels. write_materials.py sets each shader's scale from this and
# tests/track_saltline_test.gd checks pixels / metres = 1024 +- 25 %.
TEXEL = {
    "asphalt": ("asphalt_diff.jpg", 2048, 2.0),     # Poly Haven real size 2.0 m
    "concrete": ("concrete_diff.jpg", 2048, 2.1),   # real size 2.1 m
    "gravel": ("gravel_diff.jpg", 2048, 1.9),       # real size 1.9 m
    "corrugated": ("corrugated_diff.jpg", 2048, 2.2),  # real size 2.7 m, laid at 2.2 m (62 mm ribs)
}
