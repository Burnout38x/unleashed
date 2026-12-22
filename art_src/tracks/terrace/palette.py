"""Terrace Pass's prop palette and shared atlas layouts.

props.png: every flat painted surface of the street furniture is one swatch
of a 256 x 256 atlas (16 x 16 cells of 16 px), so all props are one material.
Emissive swatches glow (lamp heads, signals, lit panels). Albedo sRGB.
"""
CELLS = 16
SIZE = 256

# name: (srgb hex, roughness, metallic, emission strength)
SWATCHES = [
    ("white_paint", "e6e3dc", 0.45, 0.0, 0),
    ("offwhite", "cfc9bd", 0.6, 0.0, 0),
    ("concrete", "9d978d", 0.85, 0.0, 0),
    ("concrete_dark", "605b55", 0.9, 0.0, 0),
    ("steel", "8a8f95", 0.38, 1.0, 0),
    ("steel_dark", "3c4146", 0.45, 1.0, 0),
    ("galvanised", "a4a7a5", 0.42, 1.0, 0),
    ("rust", "6e4430", 0.8, 0.3, 0),
    ("black_rubber", "1b1b1d", 0.88, 0.0, 0),
    ("iron_black", "1e2023", 0.5, 0.8, 0),      # cast iron street furniture
    ("iron_green", "1f3a2e", 0.5, 0.6, 0),      # old quarter lamp posts and railings
    ("red", "a8281e", 0.6, 0.0, 0),
    ("white_kerb", "dcd8d0", 0.6, 0.0, 0),
    ("navy", "1c2638", 0.55, 0.0, 0),
    ("yellow", "d8b21e", 0.5, 0.0, 0),
    ("orange", "d06a1e", 0.55, 0.0, 0),
    ("blue_barrier", "2a4f8a", 0.6, 0.0, 0),
    ("wood", "7a5c40", 0.8, 0.0, 0),
    ("wood_dark", "4a3828", 0.8, 0.0, 0),
    ("glass", "1c262e", 0.08, 0.0, 0),
    ("canvas_red", "8e2c26", 0.85, 0.0, 0),
    ("canvas_green", "2e4a36", 0.85, 0.0, 0),
    ("canvas_navy", "24304a", 0.85, 0.0, 0),
    ("canvas_cream", "d2c6a8", 0.85, 0.0, 0),
    ("canvas_stripe", "b8b0a0", 0.85, 0.0, 0),
    ("canvas_ochre", "a8782a", 0.85, 0.0, 0),
    ("seat_grey", "7c7f83", 0.6, 0.0, 0),
    ("seat_blue", "28507a", 0.6, 0.0, 0),
    ("tarp_blue", "2c4c74", 0.8, 0.0, 0),
    ("tarp_grey", "6a6c66", 0.85, 0.0, 0),
    ("container_red", "8a3424", 0.7, 0.4, 0),
    ("container_blue", "2a4a6a", 0.7, 0.4, 0),
    ("container_green", "3a5a3e", 0.7, 0.4, 0),
    ("brick_dark", "5a2e24", 0.9, 0.0, 0),
    ("slate", "33373c", 0.7, 0.0, 0),
    ("bark", "3e3428", 0.9, 0.0, 0),
    ("hull_white", "d4d2cc", 0.5, 0.0, 0),
    ("hull_dark", "22303a", 0.5, 0.0, 0),
    ("lamp_sodium", "ffb860", 0.3, 0.0, 7.0),    # yard sodium heads, about 2,000 K
    ("lamp_warm", "ffd29a", 0.3, 0.0, 7.0),      # old quarter wall lamps, 2,200 K
    ("lamp_neutral", "fff0d8", 0.3, 0.0, 7.0),   # 3,000 to 3,500 K masts
    ("lamp_cool", "e8f0ff", 0.3, 0.0, 7.0),      # glass district LED, 4,000 K
    ("lamp_race", "f4f8ff", 0.25, 0.0, 8.0),     # race light rigs, 5,000 K
    ("lantern", "ffc070", 0.4, 0.0, 5.0),        # festival lantern strings
    ("signal_red", "ff2a18", 0.3, 0.0, 5.0),
    ("signal_amber", "ffa010", 0.3, 0.0, 5.0),
    ("signal_green", "30ff70", 0.3, 0.0, 5.0),
    ("nav_red", "ff2010", 0.3, 0.0, 6.0),
    ("led_strip", "f0f4ff", 0.3, 0.0, 6.0),      # tunnel and footbridge strips
    ("exit_green", "18c860", 0.3, 0.0, 4.0),
    ("clock_face", "f6e2b0", 0.4, 0.0, 4.0),
    ("window_warm", "ffcf8a", 0.3, 0.0, 2.5),
    ("screen_pink", "ff4a9a", 0.3, 0.0, 4.0),    # media wall and neon (never teal)
    ("screen_violet", "9a5aff", 0.3, 0.0, 4.0),
    ("neon_yellow", "ffe040", 0.3, 0.0, 4.0),
    ("fairy", "ffd8a0", 0.3, 0.0, 6.0),
    ("tree_lit", "ffcf90", 0.4, 0.0, 3.0),
    ("hedge", "2c3a24", 0.9, 0.0, 0),
    ("grass_dark", "34402a", 0.95, 0.0, 0),
    ("water_dark", "0c1418", 0.1, 0.0, 0),
    ("chrome", "c8ccd0", 0.2, 1.0, 0),
    ("crane_yellow", "c89a1e", 0.6, 0.6, 0),
    ("tram_body", "c8c0a8", 0.5, 0.2, 0),
    ("tram_lit", "fff0c8", 0.3, 0.0, 3.0),
    ("cherry", "b4182a", 0.5, 0.0, 0),         # Terrace's signal red: markers, shutters, the gondola
    ("cream", "efe6cf", 0.55, 0.0, 0),         # markers, house walls, boards
    ("moss", "4e6b34", 0.9, 0.0, 0),
    ("slate_roof", "3b4148", 0.7, 0.0, 0),
    ("stone_grey", "8c8a82", 0.9, 0.0, 0),
    ("larch", "8a6a44", 0.85, 0.0, 0),         # timber: sheds, log piles, the mill
    ("wool", "d9d3c4", 0.95, 0.0, 0),
    ("mast_white", "e8eaea", 0.45, 0.2, 0),
    ("reflector", "ffb040", 0.3, 0.0, 3.0),    # marker post reflectors, lit a little
    ("window_lit", "ffd49a", 0.3, 0.0, 2.0),
]
INDEX = {name: i for i, (name, *_rest) in enumerate(SWATCHES)}


def uv(name):
    i = INDEX[name]
    cx = (i % CELLS + 0.5) / CELLS
    cy = (i // CELLS + 0.5) / CELLS
    return (cx, 1.0 - cy)


def hex_to_srgb(h):
    return tuple(int(h[k:k + 2], 16) / 255.0 for k in (0, 2, 4))


# Facade tints (sRGB), the facade shader multiplies its texture by one of
# these (vertex colour r = index / 63).
TINTS = [
    "b8b2a8",  # 0 neutral
    "9a5a46",  # 1 red brick
    "7a4436",  # 2 dark red brick
    "a87a52",  # 3 buff brick
    "d2b27a",  # 4 ochre plaster
    "8e9468",  # 5 olive plaster
    "7f93a3",  # 6 faded blue plaster
    "7a3a34",  # 7 oxblood plaster
    "d8d0c0",  # 8 cream stucco
    "cdbb98",  # 9 sandstone
    "b9ab90",  # 10 pale stone
    "9ea2a4",  # 11 concrete
    "6e747a",  # 12 dark panel
    "c4c8cc",  # 13 light panel
    "4a5560",  # 14 slate roof
    "6a3c2e",  # 15 roof tile
    "3a3f44",  # 16 dark metal
    "a8a49a",  # 17 grey stucco
    "c8a888",  # 18 pink stucco
    "5f6b55",  # 19 green paint
    "2a2c30",  # 20 near black trim
    "e4e0d6",  # 21 white trim
    "8c6a4c",  # 22 timber
    "565656",  # 23 tarmac grey
]

# Texel density: metres covered by one repeat of each tiling map and its size
# in pixels; write_materials.py sets every scale from this and the test checks
# pixels / metres = 1024 +- 25 %.
TEXEL = {
    "asphalt": ("asphalt_diff.jpg", 4096, 4.04),
    "road2": ("road2_diff.jpg", 2048, 2.2),
    "concrete": ("concrete_diff.jpg", 2048, 2.1),
    "brick": ("brick_diff.jpg", 2048, 2.0),
    "plaster": ("plaster_diff.jpg", 2048, 2.0),
    "stone": ("stone_diff.jpg", 2048, 2.1),
    "setts": ("setts_diff.jpg", 2048, 2.0),
    "paving": ("paving_diff.jpg", 2048, 2.0),
}

# --------------------------------------------------------------------------
# signs.png (2048 x 2048, a distance field of the lettering; make_textures.py
# draws it, city.py and props.py point UVs at it). Rects are (x0, y0, x1, y1)
# in pixels, origin top left.
#   top 1536 px: 32 wide cells, 2 columns x 16 rows of 1024 x 96 (fascias,
#     hoardings, street name boards): (word, second word, lettering, ground)
#   bottom 512 px: 16 square tiles, 8 x 2 of 256 x 256 (blade signs, EXIT,
#     numbers, arrows): (text, lettering, ground)
# Invented names only (research/street-circuit.md section 5.8).
# --------------------------------------------------------------------------
SIGN_FONT_WORD = "BarlowCondensed-Bold.ttf"
SIGN_FONT_SUB = "BarlowCondensed-SemiBold.ttf"
SIGN_FONT_SMALL = "InterVariable.ttf"
SIGNS = [
    ("TERRACE PASS", "1,912 M", "ffffff", "1c3a2e"),
    ("VALLORE", "2 KM", "ffffff", "1c3a2e"),
    ("COL DE BRANA", "", "ffffff", "1c3a2e"),
    ("ALDERMOSS", "DAIRY", "1c2638", "efe6cf"),
    ("CRESTLINE", "GONDOLAS", "ffffff", "b4182a"),
    ("HOLLAND & PEAK", "OUTDOOR", "f2f0ea", "2e4a36"),
    ("MILLRACE", "FLOUR", "3a2a1c", "efe6cf"),
    ("SKYWARD", "WIND", "ffffff", "2a5aa0"),
    ("FERNHOLT", "CIDER", "efe6cf", "6a2a24"),
    ("TALLWEATHER", "COATS", "ffffff", "1c2638"),
    ("BRANA", "SLATE CO", "efe6cf", "3b4148"),
    ("ORCHARD LANE", "HONEY", "3a2a1c", "e0b820"),
    ("KESTREL", "OPTICS", "ffffff", "141414"),
    ("PINEFOLD", "TIMBER", "efe6cf", "4a3828"),
    ("HIGHCROFT", "CHEESE", "1c2638", "f2e2b0"),
    ("STONEWAY", "TYRES", "141414", "e8631a"),
    ("MILL ESSES", "", "ffffff", "1c3a2e"),
    ("FIRST TERRACE", "", "ffffff", "1c3a2e"),
    ("HIGH TERRACE", "", "ffffff", "1c3a2e"),
    ("RIDGE ROAD", "", "ffffff", "1c3a2e"),
    ("RIVERSIDE", "", "ffffff", "1c3a2e"),
    ("VALLORE STATION", "", "ffffff", "1c3a2e"),
    ("HUT CAFE", "OPEN", "3a2a1c", "efe6cf"),
    ("BLIND CREST", "SLOW", "efe6cf", "b4182a"),
    ("FALLING ROCK", "", "141414", "e0b820"),
    ("GONDOLA", "OVERHEAD", "efe6cf", "b4182a"),
    ("NO OVERTAKING", "", "efe6cf", "b4182a"),
    ("SNOW CHAINS", "WHEN SIGNED", "ffffff", "2a5aa0"),
    ("CRESTLINE", "VALLEY STATION", "ffffff", "b4182a"),
    ("ALDERMOSS", "SINCE 1902", "1c2638", "efe6cf"),
    ("SKYWARD", "CLEAN POWER", "ffffff", "2a5aa0"),
    ("OLD WORKINGS", "KEEP OUT", "141414", "e0b820"),
]
SIGN_INDEX = {t: k for k, (t, *_r) in enumerate(SIGNS)}
TILES = [
    ("EXIT", "ffffff", "18884a"), ("1", "141414", "efe6cf"), ("2", "141414", "efe6cf"),
    ("3", "141414", "efe6cf"), ("10%", "141414", "efe6cf"), ("P", "ffffff", "2a5aa0"),
    ("150", "141414", "f2f0ea"), ("100", "141414", "f2f0ea"), ("50", "141414", "f2f0ea"),
    (">>>", "efe6cf", "b4182a"), ("<<<", "efe6cf", "b4182a"), ("PASS", "efe6cf", "1c3a2e"),
    ("H1", "efe6cf", "1c3a2e"), ("H2", "efe6cf", "1c3a2e"), ("H3", "efe6cf", "1c3a2e"), ("", "f2f0ea", "f2f0ea"),
]
TILE_INDEX = {t: k for k, (t, *_r) in enumerate(TILES)}
SIGN_ATLAS = 2048
SIGN_CELL_RATIO = 1024.0 / 96.0       # every wide sign keeps width / height = 10.67


def sign_rect(k):
    """Pixel rect of wide cell k (with a 2 px margin)."""
    col, row = k % 2, k // 2
    return (col * 1024 + 2, row * 96 + 2, col * 1024 + 1022, row * 96 + 94)


def tile_rect(k, aspect=1.0):
    """A square tile k, or its middle band at width / height = aspect."""
    col, row = k % 8, k // 8
    h = 248.0 / aspect
    cy = 1536 + row * 256 + 128
    return (col * 256 + 4, cy - h / 2, col * 256 + 252, cy + h / 2)


def cell_of_pixel(px, py):
    """Index (0..47) of the cell holding atlas pixel (px, py): 0..31 wide
    cells, 32..47 tiles (the shader repeats this to pick colours)."""
    if py < 1536:
        return int(py // 96) * 2 + int(px // 1024)
    return 32 + int((py - 1536) // 256) * 8 + int(px // 256)


# cards.png (2048 x 2048, alpha tested, sRGB): crowd strips and foliage.
#   rows 0..3 (y 0..1024): 8 crowd strips of 1024 x 256, 4 standing, 4 seated:
#     each strip is 5.0 m wide x 1.25 m tall (standing: 1.8 m tall, cell
#     1024 x 368?) -> kept simple: strips are 1024 x 256 px = 4.0 x 1.0 m
#   rows y 1024..2048: 4 x 4 foliage cells of 512 x 512 (plane tree canopy
#     clusters, shrubs, a hedge, climbing plant), each 4 x 4 m
CARD_SIZE = 2048
CROWD_CELLS = [((k % 2) * 1024, (k // 2) * 256, 1024, 256) for k in range(8)]
CROWD_METRES = (4.0, 1.0)      # a strip of standing people (k 0..3) is drawn 1.8 tall: see city.py
FOLIAGE_CELLS = [((k % 4) * 512, 1024 + (k // 4) * 512, 512, 512) for k in range(8)]   # 0-3 canopy, 4-5 shrub, 6 hedge, 7 climber
FOLIAGE_METRES = 4.0

# Light map (lightmap.png): street light on the ground seen from above,
# x -330..1330, y -300..900 (map metres), 2048 x 1536 px, sRGB-free:
# value = sqrt(E / LM_SCALE). Godot: u = (x - LM_X0) / LM_W, v = (LM_Y1 + z) / LM_H.
LM_X0, LM_X1, LM_Y0, LM_Y1 = -420.0, 1500.0, -560.0, 760.0
LM_W, LM_H = LM_X1 - LM_X0, LM_Y1 - LM_Y0
LM_PX = (2048, 1408)
LM_SCALE = 6.0
