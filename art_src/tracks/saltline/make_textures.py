"""Makes Saltline's textures into G/tracks/saltline/textures/.

blender -b --python make_textures.py

- palette_albedo.png / palette_orm.png / palette_emit.png: the prop palette
  (see palette.py)
- signs.png: the banner and sign atlas (invented brands only) as a signed
  distance field of the lettering, so every word stays crisp at any distance;
  set only in the game's two fonts from G/style/fonts (Barlow Condensed for
  wordmarks and numbers, Inter for the small lines). signs_manifest.json lists every
  word with its font file and each cell's ground and lettering colour (checked by tests/track_saltline_test.gd)
- road_decals.png: multiply decals for the road's history (crack sealant,
  patch repairs, oil stains, tyre and launch rubber)
- cards.png: alpha-tested cards: seated crowd strips and saltbush and
  samphire plants, rendered from scripted models in Blender
- macro.png: very low frequency tileable noise (four channels) for large scale
  variation; no fine noise anywhere in base colours
- salt_crust_n.png: tileable salt flat ridge pattern (normal map), used only
  as a distance-faded detail map
- water_n.png: tileable wave normal map, distance faded in the shader
- asphalt_*.jpg, concrete_*.jpg, gravel_*.jpg, corrugated_*.jpg: Poly Haven
  CC0 textures from art_src/tracks/saltline/polyhaven, re-encoded
- sky.hdr: the Poly Haven "Industrial Sunset 02 (Pure Sky)" panorama, CC0,
  re-encoded (Radiance HDR). The sky now belongs to the lighting builder:
  "all" no longer writes it; ask for "sky" by name only.
"""
import bpy, os, sys, math
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import palette

ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
OUT = os.path.join(ROOT, "games", "unleashed", "tracks", "saltline", "textures")
SRC = os.path.join(HERE, "polyhaven")
os.makedirs(OUT, exist_ok=True)
rng = np.random.default_rng(7)
SKY_SOURCE = "industrial_sunset_02_puresky_2k.hdr"


def save(arr, name, fmt="PNG", srgb=True, quality=92, depth="8", codec=None):
    h, w = arr.shape[:2]
    grey = arr.shape[2] == 1
    if grey:
        arr = np.concatenate([arr, arr, arr], axis=2)
    if arr.shape[2] == 3:
        arr = np.concatenate([arr, np.ones((h, w, 1), np.float32)], axis=2)
    img = bpy.data.images.new(name, w, h, alpha=True, float_buffer=(fmt in ("OPEN_EXR", "HDR")))
    if not srgb or fmt in ("OPEN_EXR", "HDR"):
        img.colorspace_settings.name = "Non-Color" if fmt not in ("OPEN_EXR", "HDR") else "Linear Rec.709"
    img.pixels.foreach_set(np.flipud(arr).astype(np.float32).ravel())
    path = os.path.join(OUT, name)
    sc = bpy.context.scene
    s = sc.render.image_settings
    s.file_format = fmt
    if fmt == "JPEG":
        s.quality = quality
        s.color_mode = "RGB"
    elif fmt == "HDR":
        s.color_mode = "RGB"
    elif fmt == "OPEN_EXR":
        s.color_mode = "RGB"
        s.color_depth = "16"
        s.exr_codec = codec or "ZIP"
    else:
        s.color_mode = "BW" if grey else "RGBA"
        s.color_depth = depth
        s.compression = 90
    img.save_render(path, scene=sc)
    bpy.data.images.remove(img)
    print("wrote", path, os.path.getsize(path) // 1024, "KB")


def load(path):
    img = bpy.data.images.load(path)
    img.colorspace_settings.name = "Non-Color"  # raw values
    w, h = img.size
    a = np.empty(w * h * 4, np.float32)
    img.pixels.foreach_get(a)
    a = np.flipud(a.reshape(h, w, 4))
    bpy.data.images.remove(img)
    return a


def blur_fft(a, sigma_px):
    """Gaussian blur with wrap-around (keeps tiling)."""
    h, w = a.shape[:2]
    fy = np.fft.fftfreq(h)[:, None]
    fx = np.fft.fftfreq(w)[None, :]
    g = np.exp(-2 * (math.pi ** 2) * (sigma_px ** 2) * (fx ** 2 + fy ** 2))
    if a.ndim == 2:
        return np.real(np.fft.ifft2(np.fft.fft2(a) * g))
    return np.stack([np.real(np.fft.ifft2(np.fft.fft2(a[..., c]) * g)) for c in range(a.shape[2])], -1)


def norm01(a):
    a = a - a.min()
    return a / max(1e-9, a.max())


# --- palette ---------------------------------------------------------------
def make_palette():
    C, S = palette.CELLS, palette.SIZE
    cell = S // C
    alb = np.zeros((S, S, 4), np.float32); alb[..., 3] = 1
    orm = np.zeros((S, S, 4), np.float32); orm[..., 3] = 1
    emi = np.zeros((S, S, 4), np.float32)
    orm[..., 0] = 1.0; orm[..., 1] = 0.8
    for i, (name, hx, rough, metal, em) in enumerate(palette.SWATCHES):
        cx, cy = i % C, i // C
        sl = (slice(cy * cell, (cy + 1) * cell), slice(cx * cell, (cx + 1) * cell))
        col = palette.hex_to_srgb(hx)
        alb[sl[0], sl[1], :3] = col
        orm[sl[0], sl[1], 1] = rough
        orm[sl[0], sl[1], 2] = metal
        if em > 0:
            emi[sl[0], sl[1], :3] = col
            emi[sl[0], sl[1], 3] = min(1.0, em / 8.0)
    save(alb, "palette_albedo.png")
    save(orm, "palette_orm.png", srgb=False)
    save(emi, "palette_emit.png")


# --- macro noise -----------------------------------------------------------
def make_macro():
    S = 512
    chans = []
    for sig in (40, 18, 9, 5):
        n = blur_fft(rng.standard_normal((S, S)), sig)
        n = norm01(n)
        # gentle contrast curve
        chans.append(np.clip((n - 0.5) * 1.3 + 0.5, 0, 1))
    save(np.stack(chans, -1).astype(np.float32), "macro.png", srgb=False)


def height_to_normal(hm, strength):
    gx = (np.roll(hm, -1, 1) - np.roll(hm, 1, 1)) * 0.5 * strength
    gy = (np.roll(hm, -1, 0) - np.roll(hm, 1, 0)) * 0.5 * strength
    n = np.stack([-gx, gy, np.ones_like(hm)], -1)  # OpenGL convention (green up)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return n * 0.5 + 0.5


# --- salt crust ridges (tileable voronoi edges) ----------------------------
def make_salt():
    S = 1024
    npts = 46
    pts = rng.random((npts, 2)) * S
    yy, xx = np.mgrid[0:S, 0:S].astype(np.float32)
    d1 = np.full((S, S), 1e9, np.float32); d2 = np.full((S, S), 1e9, np.float32)
    for p in pts:
        for ox in (-S, 0, S):
            for oy in (-S, 0, S):
                d = np.hypot(xx - (p[0] + ox), yy - (p[1] + oy))
                m = d < d1
                d2 = np.where(m, d1, np.minimum(d2, d))
                d1 = np.where(m, d, d1)
    edge = d2 - d1
    ridge = np.exp(-(edge / 7.0) ** 2)            # raised rims about 14 px wide
    ridge = blur_fft(ridge, 2.0)
    wob = blur_fft(rng.standard_normal((S, S)), 30) * 0.15
    h = ridge + wob
    n = height_to_normal(h.astype(np.float32), 9.0)
    out = np.concatenate([n, norm01(ridge)[..., None]], -1).astype(np.float32)  # alpha: ridge mask
    save(out, "salt_crust_n.png", srgb=False)


# --- water waves -----------------------------------------------------------
def make_water():
    S = 512
    w = rng.standard_normal((S, S))
    fy = np.fft.fftfreq(S)[:, None]; fx = np.fft.fftfreq(S)[None, :]
    f = np.sqrt(fx ** 2 + fy ** 2) + 1e-9
    ang = np.arctan2(fy, fx)
    # band limited, mostly one wind direction: swell with no fine grain
    spec = np.exp(-((f - 0.02) / 0.012) ** 2) * (0.35 + 0.65 * np.cos(ang) ** 2)
    h = np.real(np.fft.ifft2(np.fft.fft2(w) * spec))
    h = h / np.abs(h).max()
    n = height_to_normal(h.astype(np.float32), 6.0)
    save(n.astype(np.float32), "water_n.png", srgb=False)


# --- Poly Haven re-encodes -------------------------------------------------
def reencode(src, dst, size=None, srgb=True):
    img = bpy.data.images.load(os.path.join(SRC, src))
    if size and img.size[0] != size:
        img.scale(size, size)
    img.colorspace_settings.name = "sRGB" if srgb else "Non-Color"
    sc = bpy.context.scene
    s = sc.render.image_settings
    s.file_format = "JPEG"; s.quality = 90; s.color_mode = "RGB"
    img.save_render(os.path.join(OUT, dst), scene=sc)
    print("wrote", dst, os.path.getsize(os.path.join(OUT, dst)) // 1024, "KB")
    bpy.data.images.remove(img)


def make_polyhaven():
    # 2k sources everywhere, so each map reaches about 1024 texels per metre
    # at its real size (see palette.TEXEL)
    reencode("asphalt_track_diff_2k.jpg", "asphalt_diff.jpg")
    reencode("asphalt_track_nor_gl_2k.jpg", "asphalt_nor.jpg", srgb=False)
    reencode("asphalt_track_rough_2k.jpg", "asphalt_rough.jpg", 1024, srgb=False)
    reencode("concrete_slab_wall_02_diff_2k.jpg", "concrete_diff.jpg")
    reencode("concrete_slab_wall_02_nor_gl_2k.jpg", "concrete_nor.jpg", srgb=False)
    reencode("bicolour_gravel_diff_2k.jpg", "gravel_diff.jpg")
    reencode("bicolour_gravel_nor_gl_2k.jpg", "gravel_nor.jpg", srgb=False)
    reencode("corrugated_iron_02_diff_2k.jpg", "corrugated_diff.jpg")
    reencode("corrugated_iron_02_nor_gl_2k.jpg", "corrugated_nor.jpg", srgb=False)


def sky_info():
    a = load(os.path.join(SRC, SKY_SOURCE))
    lum = a[..., 0] * 0.2126 + a[..., 1] * 0.7152 + a[..., 2] * 0.0722
    y, x = np.unravel_index(np.argmax(lum), lum.shape)
    h, w = lum.shape
    az = (x + 0.5) / w  # fraction around the panorama, 0 = left edge
    el = 90 - (y + 0.5) / h * 180
    print("SKY sun pixel x %d y %d of %dx%d: u %.4f elevation %.2f peak %.1f" % (x, y, w, h, az, el, lum.max()))
    import json
    with open(os.path.join(HERE, "sky_sun.json"), "w") as f:
        json.dump({"source": SKY_SOURCE, "u": round(float(az), 4), "elevation": round(float(el), 2)}, f)
    return a


def make_sky():
    a = sky_info()
    save(a[..., :3].astype(np.float32), "sky.hdr", fmt="HDR")


# --- signs atlas (signed distance field) ------------------------------------
FONT_DIR = os.path.join(ROOT, "games", "unleashed", "style", "fonts")
FONT_WORD = "BarlowCondensed-Bold.ttf"       # wordmarks, numbers, arrows
FONT_SUB = "BarlowCondensed-SemiBold.ttf"    # second words on banners
FONT_SMALL = "InterVariable.ttf"             # small print on boards
BRANDS = [
    # (wordmark, second word, lettering colour, ground colour); invented brands only
    ("TIDECREST", "ENERGY", "1aa7a8", "f2f0ea"),
    ("PELLUM", "MOTOR OIL", "141414", "e8c020"),
    ("QUILLON", "TYRES", "f4f4f4", "1f2a3d"),
    ("SALTLINE", "CAUSEWAY", "e8631a", "16181c"),
    ("ZARVO", "", "ffffff", "e8631a"),
    ("HALOKIN", "SALT CO.", "1f2a3d", "eeeae2"),
    ("NORRAN", "BATTERIES", "f4f4f4", "1d5a3c"),
    ("BRINEWORKS", "", "f0a0b4", "26282c"),
    ("ORVELLA", "TIMING", "1aa7a8", "121a26"),
    ("KORVA", "SODA", "f4f4f4", "c42a20"),
    ("UNLEASHED", "", "e8631a", "0c0c0e"),
    ("OSPREY", "FREIGHT", "1f2a3d", "d8d2c6"),
    ("SOLMERE", "EYEWEAR", "141414", "f2f0ea"),
    ("TORVIK", "TOOLS", "e8c020", "202226"),
    ("PEARLWATER", "", "2b6fa0", "f2f6f8"),
    ("DRIFT FM", "98.4", "f4f4f4", "6a2a8a"),
]
TILES = [
    # bottom half: 8 x 4 tiles of 256 px: (text, lettering, ground, font)
    ("150", "141414", "f2f0ea", FONT_WORD), ("100", "141414", "f2f0ea", FONT_WORD), ("50", "141414", "f2f0ea", FONT_WORD),
    (">>>", "f2f0ea", "c42a20", FONT_WORD), ("<<<", "f2f0ea", "c42a20", FONT_WORD), ("PIT", "f2f0ea", "1f2a3d", FONT_WORD),
    ("1", "141414", "e07020", FONT_WORD), ("2", "141414", "e07020", FONT_WORD), ("3", "141414", "e07020", FONT_WORD),
    ("4", "141414", "e07020", FONT_WORD), ("5", "141414", "e07020", FONT_WORD), ("6", "141414", "e07020", FONT_WORD),
    ("7", "141414", "e07020", FONT_WORD), ("8", "141414", "e07020", FONT_WORD), ("9", "141414", "e07020", FONT_WORD),
    ("10", "141414", "e07020", FONT_WORD),
    ("S1", "f2f0ea", "1aa7a8", FONT_WORD), ("S2", "f2f0ea", "1aa7a8", FONT_WORD), ("S3", "f2f0ea", "1aa7a8", FONT_WORD),
    ("SALTLINE", "e8631a", "16181c", FONT_WORD), ("TC", "1aa7a8", "f2f0ea", FONT_WORD), ("GRID", "f2f0ea", "16181c", FONT_WORD),
    ("", "16181c", "16181c", None), ("", "f2f0ea", "f2f0ea", None),
    # building signs (row 3)
    ("EXIT", "f4f4f4", "1d7a3c", FONT_WORD), ("OFFICE", "1f2a3d", "eeeae2", FONT_WORD),
    ("MEDICAL", "f4f4f4", "c42a20", FONT_WORD), ("DANGER", "141414", "e8c020", FONT_WORD),
    ("KEEP\nCLEAR", "141414", "e8c020", FONT_WORD), ("SALT\nSTORE", "1f2a3d", "eeeae2", FONT_WORD),
    ("RACE\nCONTROL", "f4f4f4", "1f2a3d", FONT_WORD), ("GATE 2", "f4f4f4", "1f2a3d", FONT_WORD),
]
SDF_SPREAD = 8.0      # output texels each side of an edge


def srgb_to_lin(c):
    return tuple(((v + 0.055) / 1.055) ** 2.4 if v > 0.04045 else v / 12.92 for v in c)


def _edt_window(feature, R):
    """Exact Euclidean distance (pixels) to the nearest True pixel, clipped at
    R: exact 1D row distances, then the vertical window of +-R rows."""
    h, w = feature.shape
    BIG = 1e6
    idx = np.arange(w, dtype=np.float32)[None, :]
    hv = np.where(feature, 0.0, BIG).astype(np.float32)
    left = np.minimum.accumulate(hv - idx, axis=1) + idx
    right = (np.minimum.accumulate((hv + idx)[:, ::-1], axis=1)[:, ::-1]) - idx
    row = np.minimum(np.minimum(left, right), R + 1.0)
    best = row * row
    for dy in range(1, int(R) + 1):
        for s in (dy, -dy):
            best = np.minimum(best, np.roll(row, s, axis=0) ** 2 + dy * dy)
    return np.sqrt(best)


def make_signs():
    """Renders the lettering mask at 4096 px with Workbench, then turns it into
    a 2048 px signed distance field (inside > 0.5)."""
    import json
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)
    sc = bpy.context.scene
    fonts = {}

    def font(fn):
        if fn not in fonts:
            fonts[fn] = bpy.data.fonts.load(os.path.join(FONT_DIR, fn))
        return fonts[fn]
    white = bpy.data.materials.new("fg")
    white.diffuse_color = (1, 1, 1, 1)
    manifest = []

    def rect(x0, y0, x1, y1):
        me = bpy.data.meshes.new("r")
        me.from_pydata([(x0, y0, 0), (x1, y0, 0), (x1, y1, 0), (x0, y1, 0)], [], [(0, 1, 2, 3)])
        o = bpy.data.objects.new("r", me)
        o.data.materials.append(white)
        sc.collection.objects.link(o)

    def text(s, fn, cx, cy, maxw, maxh, cell):
        cu = bpy.data.curves.new("t", "FONT")
        cu.body = s
        cu.font = font(fn)
        cu.align_x = "CENTER"; cu.align_y = "CENTER"
        cu.size = 1.0
        cu.space_character = 1.02
        cu.space_line = 0.9
        o = bpy.data.objects.new("t", cu)
        o.data.materials.append(white)
        sc.collection.objects.link(o)
        bpy.context.view_layer.update()
        dw, dh = o.dimensions.x, o.dimensions.y
        k = min(maxw / max(dw, 1e-3), maxh / max(dh, 1e-3))
        o.scale = (k, k, 1)   # uniform: lettering is never stretched
        o.location = (cx, cy, 0.01)
        manifest.append({"cell": cell, "text": s.replace("\n", " "), "font": "res://games/unleashed/style/fonts/" + fn,
                         "scale_x": round(k, 4), "scale_y": round(k, 4)})
        return o

    bg = [(0.0, 0.0, 0.0)] * 64
    fg = [(1.0, 1.0, 1.0)] * 64
    # units: 1 = 1 px of the 2048 atlas, y up, origin bottom left
    for i, (t, sub, fgc, bgc) in enumerate(BRANDS):
        col, row = i % 2, i // 2
        x0 = col * 1024; y1 = 2048 - row * 128; y0 = y1 - 128
        bg[i] = palette.hex_to_srgb(bgc); fg[i] = palette.hex_to_srgb(fgc)
        rect(x0 + 1, y1 - 10, x0 + 1023, y1 - 3)     # accent rules at top and bottom
        rect(x0 + 1, y0 + 3, x0 + 1023, y0 + 10)
        if sub:
            text(t, FONT_WORD, x0 + 400, y0 + 64, 620, 84, i)
            text(sub, FONT_SUB, x0 + 840, y0 + 64, 290, 46, i)
        else:
            text(t, FONT_WORD, x0 + 512, y0 + 64, 900, 88, i)
    for i, (t, fgc, bgc, fn) in enumerate(TILES):
        col, row = i % 8, i // 8
        x0 = col * 256; y1 = 1024 - row * 256; y0 = y1 - 256
        bg[16 + i] = palette.hex_to_srgb(bgc); fg[16 + i] = palette.hex_to_srgb(fgc)
        if t:
            tall = 150 if (len(t) < 4 and "\n" not in t) else (150 if "\n" in t else 90)
            text(t, fn, x0 + 128, y0 + 128, 210, tall, 16 + i)
    cam_d = bpy.data.cameras.new("c")
    cam_d.type = "ORTHO"; cam_d.ortho_scale = 2048
    cam = bpy.data.objects.new("c", cam_d)
    cam.location = (1024, 1024, 10)
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam_d.clip_end = 100
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.display.shading.light = "FLAT"
    sc.display.shading.color_type = "MATERIAL"
    sc.display.render_aa = "16"
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    sc.world = sc.world or bpy.data.worlds.new("w")
    sc.world.color = (0, 0, 0)
    sc.render.resolution_x = 4096; sc.render.resolution_y = 4096; sc.render.resolution_percentage = 100
    sc.render.film_transparent = False
    s = sc.render.image_settings
    s.file_format = "OPEN_EXR"; s.color_mode = "RGB"; s.color_depth = "32"
    tmp = os.path.join(bpy.app.tempdir, "signs_mask.exr")
    sc.render.filepath = tmp
    bpy.ops.render.render(write_still=True)
    img = bpy.data.images.load(tmp)
    w, h = img.size
    a = np.empty(w * h * 4, np.float32)
    img.pixels.foreach_get(a)
    cov = np.flipud(a.reshape(h, w, 4))[..., 0]
    bpy.data.images.remove(img)
    os.remove(tmp)
    inside = cov >= 0.5
    R = SDF_SPREAD * 2 + 2
    d_in = _edt_window(inside, R)       # for outside pixels: distance to the lettering
    d_out = _edt_window(~inside, R)     # for inside pixels: distance to the ground
    sd = np.where(inside, d_out - 0.5, -(d_in - 0.5))   # > 0 inside, in 4096 px
    sd = sd.reshape(2048, 2, 2048, 2).mean(axis=(1, 3)) * 0.5   # 2048 px
    v = np.clip(0.5 + sd / (2.0 * SDF_SPREAD), 0.0, 1.0).astype(np.float32)
    save(v[..., None], "signs.png", srgb=False)
    with open(os.path.join(OUT, "signs_manifest.json"), "w") as f:
        json.dump({"about": "Every word on Saltline's signs atlas, the font it is set in and its scale (1 = not stretched).",
                   "sdf_spread_px": SDF_SPREAD, "words": manifest,
                   "cell_ground_srgb": [[round(c, 4) for c in bg[k]] for k in range(48)],
                   "cell_lettering_srgb": [[round(c, 4) for c in fg[k]] for k in range(48)]}, f, indent=1)
    print("wrote signs.png (distance field) and signs_manifest.json,", len(manifest), "words")


# --- road decals ------------------------------------------------------------
def _stamp_line(canvas, pts, width, value, soft=0.6):
    """Draws a polyline of the given width (px) as a darkening (min) into canvas."""
    h, w = canvas.shape
    r = width / 2 + 2
    for (x0, y0), (x1, y1) in zip(pts[:-1], pts[1:]):
        n = max(1, int(math.hypot(x1 - x0, y1 - y0)))
        for k in range(n):
            t = k / n
            cx, cy = x0 + (x1 - x0) * t, y0 + (y1 - y0) * t
            xa, xb = int(max(0, cx - r)), int(min(w, cx + r + 1))
            ya, yb = int(max(0, cy - r)), int(min(h, cy + r + 1))
            if xa >= xb or ya >= yb:
                continue
            yy, xx = np.mgrid[ya:yb, xa:xb]
            d = np.hypot(xx - cx, yy - cy)
            a = np.clip((width / 2 + soft - d) / (2 * soft), 0, 1)
            canvas[ya:yb, xa:xb] = np.minimum(canvas[ya:yb, xa:xb], 1 - (1 - value) * a)


def _wiggle(rnd, x0, y0, x1, y1, n, amp):
    pts = []
    off = 0.0
    for k in range(n + 1):
        t = k / n
        off = off * 0.7 + rnd.normal() * amp
        nx, ny = -(y1 - y0), (x1 - x0)
        ln = math.hypot(nx, ny)
        pts.append((x0 + (x1 - x0) * t + nx / ln * off, y0 + (y1 - y0) * t + ny / ln * off))
    return pts


def make_decals():
    S = palette.DECAL_SIZE
    rnd = np.random.default_rng(31)
    mul = np.ones((S, S), np.float32)          # luminance multiplier
    warm = np.zeros((S, S), np.float32)        # 1 = brownish (dust), 0 = neutral
    fine = blur_fft(rng.standard_normal((S, S)), 1.2)
    fine = (fine - fine.mean()) / fine.std()
    mid = norm01(blur_fft(rng.standard_normal((S, S)), 14.0))
    for kind, cells in palette.DECALS.items():
        for k, (x, y, w, h) in enumerate(cells):
            c = np.ones((h, w), np.float32)
            yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
            f = fine[y:y + h, x:x + w]
            m = mid[y:y + h, x:x + w]
            if kind == "tyre":
                # rubber streaks across the tyre width, tileable along its length
                u = xx / w
                core = np.exp(-((u - 0.5) / 0.3) ** 6)
                grooves = 1.0 - 0.35 * (np.sin(u * math.pi * 2 * (5 + k)) ** 8)
                streak = blur_fft(rnd.standard_normal((h, w)), 1.0)
                streak = blur_fft(np.repeat(streak[:1, :], h, 0) * 0 + streak, 0.8)
                along = 0.75 + 0.25 * np.sin(yy / h * 2 * math.pi * (1 + k % 2) + k)
                c = 1 - (0.62 * core * grooves * along) * np.clip(0.85 + 0.12 * f, 0, 1.2)
            elif kind == "launch":
                u, v = xx / w, yy / h
                blob = np.exp(-((u - 0.5) / 0.32) ** 4) * np.clip(1.3 - v * 1.1, 0, 1) * np.clip(v * 8, 0, 1)
                c = 1 - 0.72 * blob * (0.85 + 0.15 * m) * (0.92 + 0.08 * f)
            elif kind in ("crack_long", "seam"):
                pts = _wiggle(rnd, w * 0.5, 4, w * 0.5 + rnd.uniform(-10, 10), h - 4, 90, 1.6)
                _stamp_line(c, pts, 5.0 + 2 * (k % 3), 0.58)
                # a branch or two
                for b in range(2):
                    t0 = rnd.uniform(0.2, 0.8)
                    p = pts[int(t0 * (len(pts) - 1))]
                    q = (p[0] + rnd.uniform(-40, 40), p[1] + rnd.uniform(60, 200))
                    _stamp_line(c, _wiggle(rnd, p[0], p[1], q[0], q[1], 30, 1.2), 3.5, 0.66)
                c = blur_fft(c, 0.6)
                # fade the ends
                c = 1 - (1 - c) * np.clip(yy / 30, 0, 1) * np.clip((h - yy) / 30, 0, 1)
            elif kind == "crack_cross":
                pts = _wiggle(rnd, 6, h * 0.5, w - 6, h * 0.5 + rnd.uniform(-12, 12), 110, 1.4)
                _stamp_line(c, pts, 4.5, 0.6)
                c = blur_fft(c, 0.6)
                c = 1 - (1 - c) * np.clip(xx / 40, 0, 1) * np.clip((w - xx) / 40, 0, 1)
            elif kind == "patch":
                # saw-cut repair: newer, darker asphalt, a sealed edge, rounded corners
                m0 = 26
                inner = ((xx > m0) & (xx < w - m0) & (yy > m0) & (yy < h - m0)).astype(np.float32)
                inner = blur_fft(inner, 1.0)
                tone = 0.72 + 0.08 * m + 0.01 * f if k % 2 == 0 else 0.8 + 0.07 * m + 0.01 * f
                c = 1 - (1 - tone) * inner
                edge = np.zeros_like(c) + 1
                pts = [(m0, m0), (w - m0, m0), (w - m0, h - m0), (m0, h - m0), (m0, m0)]
                wig = []
                for a_, b_ in zip(pts[:-1], pts[1:]):
                    wig += _wiggle(rnd, a_[0], a_[1], b_[0], b_[1], 40, 0.8)
                _stamp_line(edge, wig, 6.0, 0.68)
                edge = blur_fft(edge, 1.5)
                c = np.minimum(c, edge)
            elif kind == "stain":
                u, v = xx / w - 0.5, yy / h - 0.5
                r = np.hypot(u * 1.0, v * 0.55)
                blob = np.clip(1 - r / 0.42 + 0.25 * (m - 0.5), 0, 1) ** 0.8
                c = 1 - 0.16 * blob * (0.8 + 0.2 * f)
                warm[y:y + h, x:x + w] = blob
            elif kind == "oil":
                u, v = xx / w - 0.5, yy / h - 0.5
                r = np.hypot(u, v)
                n = 0.22 * (m - 0.5)
                core = np.clip((0.33 + n - r) / 0.08, 0, 1) * (0.9 + 0.1 * m)
                ring = np.exp(-((r - (0.33 + n)) / 0.02) ** 2)
                drops = np.zeros_like(c) + 1
                for d in range(6):
                    px, py = rnd.uniform(0.15, 0.85) * w, rnd.uniform(0.15, 0.85) * h
                    _stamp_line(drops, [(px, py), (px + 1, py)], rnd.uniform(6, 22), 0.7)
                c = np.minimum(1 - 0.32 * core - 0.18 * ring, drops)
                c = blur_fft(c, 0.7)
            mul[y:y + h, x:x + w] = np.clip(c, 0.2, 1.0)
    rgb = np.stack([mul, mul, mul], -1)
    # dust stains are a little brown: multiplier keeps red, drops blue
    rgb[..., 2] *= 1 - 0.06 * warm
    rgb[..., 1] *= 1 - 0.02 * warm
    save(rgb.astype(np.float32), "road_decals.png")


# --- cards: crowd strips and plants, rendered from scripted models ------------
SKIN = ["f1c8a6", "e0ac86", "c68b62", "a26a45", "7a4a2c", "5a3622"]
SHIRTS = ["e2ded6", "1f2a3d", "2d2f33", "a8322b", "2b8c8e", "d0662a", "6b7d8c", "7a8a5b", "cdbfa0", "3f6290",
          "eeebe4", "4a4f55", "8a2a24", "c9a83a", "5a3a6a", "3a4a5a", "6a6460", "9aa4ac"]
HAIR = ["1a1410", "2e2016", "4a3220", "7a5a38", "b89a6a", "8a8a88", "141414"]


def make_cards():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)
    sc = bpy.context.scene
    rnd = np.random.default_rng(57)
    mats = {}

    def mat(hx, rough=0.7):
        key = (hx, rough)
        if key not in mats:
            m = bpy.data.materials.new(hx)
            m.use_nodes = True
            b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
            b.inputs["Base Color"].default_value = srgb_to_lin(palette.hex_to_srgb(hx)) + (1.0,)
            b.inputs["Roughness"].default_value = rough
            mats[key] = m
        return mats[key]

    def ellipsoid(loc, size, hx, seg=16):
        me = bpy.data.meshes.new("e")
        import bmesh as _bm
        bm = _bm.new()
        _bm.ops.create_uvsphere(bm, u_segments=seg, v_segments=max(6, seg // 2), radius=1.0)
        bm.to_mesh(me); bm.free()
        for p in me.polygons:
            p.use_smooth = True
        o = bpy.data.objects.new("e", me)
        o.location = loc; o.scale = size
        o.data.materials.append(mat(hx))
        sc.collection.objects.link(o)
        return o

    def capsule(p0, p1, r, hx):
        from mathutils import Vector
        p0, p1 = Vector(p0), Vector(p1)
        d = p1 - p0
        o = ellipsoid((p0 + p1) / 2, (r, r, d.length / 2 + r * 0.6), hx, 12)
        o.rotation_mode = "QUATERNION"
        o.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(d.normalized())
        return o

    # world units: metres; the crowd strips laid out on a 2048 px sheet at
    # 3.1 m per 1024 px (px = 0.0030273 m)
    PX = palette.CROWD_METRES[0] / 1024.0

    def at(px_x, px_y):     # atlas px (origin top left) -> world x, z
        return px_x * PX, (2048 - px_y) * PX

    for k, (cx0, cy0, cw, ch) in enumerate(palette.CROWD_CELLS):
        ox, oz_top = at(cx0, cy0)
        oz = oz_top - ch * PX        # bottom of the cell = the card's bottom edge (seat level - 0.3)
        for seat in range(5):
            if rnd.random() < 0.12:
                continue
            x = ox + (seat + 0.5) * 0.62 + rnd.uniform(-0.06, 0.06)
            seat_z = oz + 0.3       # seat surface 0.3 m above the card bottom
            skin = SKIN[rnd.integers(len(SKIN))]
            shirt = SHIRTS[rnd.integers(len(SHIRTS))]
            lean = rnd.uniform(-0.05, 0.05)
            sh = rnd.uniform(0.9, 1.08)          # body size
            standing = rnd.random() < 0.1
            base = seat_z + (0.42 if standing else 0.0)
            # thighs towards the viewer, then torso, neck, head
            for sx in (-0.1, 0.1):
                capsule((x + sx * sh, 0.0, seat_z + 0.06), (x + sx * sh * 1.1, -0.38, seat_z + 0.08), 0.075 * sh,
                        ["2d2f33", "3f4a5a", "6b625a", "1f2a3d", "c9b593"][rnd.integers(5)])
            torso = ellipsoid((x + lean, 0.02, base + 0.3 * sh), (0.2 * sh, 0.13 * sh, 0.29 * sh), shirt)
            ellipsoid((x + lean * 1.4, 0.02, base + 0.56 * sh), (0.065, 0.06, 0.06), skin, 10)
            head_z = base + 0.69 * sh
            ellipsoid((x + lean * 1.6, 0.0, head_z), (0.088 * sh, 0.1 * sh, 0.115 * sh), skin, 16)
            hair = HAIR[rnd.integers(len(HAIR))]
            r = rnd.random()
            if r < 0.3:   # cap
                ellipsoid((x + lean * 1.6, 0.01, head_z + 0.045), (0.095, 0.105, 0.07), shirt if rnd.random() < 0.5 else SHIRTS[rnd.integers(len(SHIRTS))], 12)
                ellipsoid((x + lean * 1.6, -0.1, head_z + 0.02), (0.07, 0.06, 0.012), "2d2f33", 10)
            elif r < 0.9:  # hair
                ellipsoid((x + lean * 1.6, 0.025, head_z + 0.035), (0.094 * sh, 0.1 * sh, 0.095 * sh), hair, 12)
            if rnd.random() < 0.35:   # sunglasses
                ellipsoid((x + lean * 1.6, -0.085, head_z + 0.0), (0.07, 0.02, 0.022), "141414", 8)
            # arms: down to the lap, or one or both raised
            pose = rnd.random()
            for side in (-1, 1):
                shx = x + lean + side * 0.2 * sh
                shz = base + 0.5 * sh
                sleeve = shirt if rnd.random() < 0.6 else skin
                if pose < 0.12 or (pose < 0.2 and side > 0):
                    elbow = (shx + side * 0.12, -0.02, shz + 0.25)
                    hand = (shx + side * 0.1, -0.04, shz + 0.5)
                else:
                    elbow = (shx + side * 0.05, 0.0, shz - 0.26 * sh)
                    hand = (x + side * 0.08, -0.3, seat_z + 0.14)
                capsule((shx, 0.0, shz), elbow, 0.048 * sh, sleeve)
                capsule(elbow, hand, 0.04 * sh, skin if sleeve == skin or rnd.random() < 0.5 else sleeve)
                ellipsoid(hand, (0.035, 0.035, 0.04), skin, 8)
            if pose > 0.93:  # a small flag
                fx = x + lean + 0.32
                capsule((fx, -0.05, base + 0.5), (fx, -0.05, base + 1.05), 0.008, "4a4f55")
                ellipsoid((fx + 0.12, -0.05, base + 0.98), (0.12, 0.004, 0.07), ["e8631a", "1aa7a8", "c42a20"][rnd.integers(3)], 8)
    # plants: scaled to their cells (1.4 m real per 256 px)
    for k, (cx0, cy0, cw, ch) in enumerate(palette.PLANT_CELLS):
        kind = palette.PLANT_KINDS[k]
        ox, oz_top = at(cx0, cy0)
        oz = oz_top - ch * PX
        scale = ch * PX / palette.PLANT_METRES
        cxw = ox + cw * PX / 2
        if kind == "saltbush":
            R, H, n = rnd.uniform(0.45, 0.62), rnd.uniform(0.5, 0.78), 1400
            cols = ["7d8a6a", "8f9a7c", "6b7658", "a3ab90", "5e6a4c"]
        elif kind == "samphire":
            R, H, n = rnd.uniform(0.32, 0.45), rnd.uniform(0.22, 0.32), 900
            cols = ["8a4b3c", "a35a40", "7a5a3a", "6e6a3e", "b06a4a"]
        else:
            R, H, n = rnd.uniform(0.4, 0.55), rnd.uniform(0.42, 0.6), 500
            cols = ["8c8060", "7a6e54", "9a8e70", "6a604a"]
        # twigs
        for t in range(14 if kind != "samphire" else 8):
            a = rnd.uniform(0, 6.28)
            rr = rnd.uniform(0.3, 1.0) * R
            capsule((cxw + rnd.uniform(-0.05, 0.05) * scale, 0.0, oz + 0.0),
                    (cxw + math.cos(a) * rr * scale, math.sin(a) * rr * 0.6 * scale, oz + rnd.uniform(0.4, 0.95) * H * scale),
                    0.012 * scale, "5a4a3a")
        for t in range(n):
            # leaves in a dome, denser outside
            while True:
                u, v, w_ = rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(0, 1)
                if u * u + v * v + w_ * w_ <= 1 and u * u + v * v + w_ * w_ > 0.35 * rnd.random():
                    break
            p = (cxw + u * R * scale, v * R * 0.7 * scale, oz + (w_ * H + 0.03) * scale)
            s = (rnd.uniform(0.018, 0.034) if kind != "dry" else rnd.uniform(0.008, 0.015)) * scale
            if kind == "samphire":
                ellipsoid(p, (s * 0.7, s * 0.7, s * 2.2), cols[rnd.integers(len(cols))], 6)
            else:
                ellipsoid(p, (s, s * 0.6, s * 1.4), cols[rnd.integers(len(cols))], 6)
    cam_d = bpy.data.cameras.new("c")
    cam_d.type = "ORTHO"; cam_d.ortho_scale = 2048 * PX
    cam = bpy.data.objects.new("c", cam_d)
    cam.location = (1024 * PX, -20.0, 1024 * PX)
    cam.rotation_euler = (math.pi / 2, 0, 0)
    sc.collection.objects.link(cam)
    sc.camera = cam
    try:
        sc.render.engine = "CYCLES"
        sc.cycles.samples = 64
        sc.cycles.use_denoising = True
        sc.cycles.device = "CPU"
    except (TypeError, AttributeError):
        sc.render.engine = "BLENDER_EEVEE"
    sc.world = sc.world or bpy.data.worlds.new("w")
    sc.world.use_nodes = True
    bgn = next(n for n in sc.world.node_tree.nodes if n.type == "BACKGROUND")
    bgn.inputs[0].default_value = (1, 1, 1, 1); bgn.inputs[1].default_value = 1.0
    sc.render.resolution_x = 2048; sc.render.resolution_y = 2048; sc.render.resolution_percentage = 100
    sc.render.film_transparent = True
    sc.view_settings.view_transform = "Standard"; sc.view_settings.look = "None"
    s = sc.render.image_settings
    s.file_format = "OPEN_EXR"; s.color_mode = "RGBA"; s.color_depth = "32"
    tmp = os.path.join(bpy.app.tempdir, "cards.exr")
    sc.render.filepath = tmp
    bpy.ops.render.render(write_still=True)
    img = bpy.data.images.load(tmp)
    w, h = img.size
    a = np.empty(w * h * 4, np.float32)
    img.pixels.foreach_get(a)
    a = np.flipud(a.reshape(h, w, 4)).copy()
    bpy.data.images.remove(img)
    os.remove(tmp)
    alpha = np.clip(a[..., 3], 0, 1)
    rgb = a[..., :3] / np.maximum(alpha[..., None], 1e-3)       # straight colour
    rgb = np.where(rgb <= 0.0031308, rgb * 12.92, 1.055 * np.power(np.maximum(rgb, 0), 1 / 2.4) - 0.055)
    # bleed colour into the clear areas so mipmaps never darken the edges
    filled = (alpha > 0.5).astype(np.float32)
    col = rgb * filled[..., None]
    wsum = filled.copy()
    for it in range(10):
        col_b = blur_fft(col, 2.0 + it)
        w_b = blur_fft(wsum, 2.0 + it)
        fill = (wsum < 0.5) & (w_b > 1e-3)
        col = np.where(fill[..., None], col_b / np.maximum(w_b, 1e-6)[..., None], col)
        wsum = np.where(fill, 1.0, wsum)
    out = np.concatenate([np.clip(col, 0, 1), alpha[..., None]], -1).astype(np.float32)
    save(out, "cards.png")


what = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else ["all"]
if "all" in what or "palette" in what:
    make_palette()
if "all" in what or "macro" in what:
    make_macro(); make_salt(); make_water()
if "all" in what or "ph" in what:
    make_polyhaven()
if "sky" in what:          # owned by the lighting builder; never part of "all"
    make_sky()
if "skyinfo" in what:
    sky_info()
if "all" in what or "signs" in what:
    make_signs()
if "all" in what or "decals" in what:
    make_decals()
if "all" in what or "cards" in what:
    make_cards()
