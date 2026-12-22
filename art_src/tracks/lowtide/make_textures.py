"""Makes Lowtide Quarter's textures into G/tracks/lowtide/textures/.

blender -b --factory-startup --python make_textures.py -- all|palette|macro|ph|signs|cards

- props_albedo.png / props_orm.png / props_emit.png: the street furniture
  palette (palette.SWATCHES), one material for every prop
- macro.png: very low frequency tileable noise (four channels) for large
  scale variation; no fine noise in base colours
- asphalt_*, concrete_*, brick_*, plaster_*, stone_*, setts_*, paving_*:
  Poly Haven CC0 textures (2k, real sizes in palette.TEXEL) re-encoded from
  art_src/tracks/lowtide/polyhaven
- signs.png: every shop fascia, street name board and tile as a signed
  distance field of its lettering (palette.SIGNS, palette.TILES), set only in
  the game's two typefaces (Barlow Condensed and Inter, G/style/fonts), at
  uniform scale; signs_manifest.json lists every word, its font and scale and
  each cell's ground and lettering colour
- cards.png: alpha tested cards: standing and seated crowd strips and
  foliage (plane tree canopy clumps, shrubs, a hedge, a climbing plant),
  drawn here with numpy, colour bled into the clear areas so mips hold
"""
import bpy, os, sys, math, json
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import palette

ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
OUT = os.path.join(ROOT, "games", "unleashed", "tracks", "lowtide", "textures")
SRC = os.path.join(HERE, "polyhaven")
FONT_DIR = os.path.join(ROOT, "games", "unleashed", "style", "fonts")
os.makedirs(OUT, exist_ok=True)
rng = np.random.default_rng(11)


def save(arr, name, fmt="PNG", srgb=True, quality=92, depth="8"):
    h, w = arr.shape[:2]
    grey = arr.shape[2] == 1
    if grey:
        arr = np.concatenate([arr, arr, arr], axis=2)
    if arr.shape[2] == 3:
        arr = np.concatenate([arr, np.ones((h, w, 1), np.float32)], axis=2)
    img = bpy.data.images.new(name, w, h, alpha=True)
    if not srgb:
        img.colorspace_settings.name = "Non-Color"
    img.pixels.foreach_set(np.flipud(arr).astype(np.float32).ravel())
    path = os.path.join(OUT, name)
    sc = bpy.context.scene
    s = sc.render.image_settings
    s.file_format = fmt
    if fmt == "JPEG":
        s.quality = quality
        s.color_mode = "RGB"
    else:
        s.color_mode = "BW" if grey else "RGBA"
        s.color_depth = depth
        s.compression = 90
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    img.save_render(path, scene=sc)
    bpy.data.images.remove(img)
    print("wrote", path, os.path.getsize(path) // 1024, "KB")


def blur_fft(a, sigma_px):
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


def srgb_to_lin(c):
    return tuple(((v + 0.055) / 1.055) ** 2.4 if v > 0.04045 else v / 12.92 for v in c)


# --- palette ---------------------------------------------------------------
def make_palette():
    C, S = palette.CELLS, palette.SIZE
    cell = S // C
    alb = np.zeros((S, S, 4), np.float32); alb[..., 3] = 1
    orm = np.zeros((S, S, 4), np.float32); orm[..., 3] = 1
    emi = np.zeros((S, S, 4), np.float32); emi[..., 3] = 1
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
    save(alb, "props_albedo.png")
    save(orm, "props_orm.png", srgb=False)
    save(emi, "props_emit.png")


def make_macro():
    S = 512
    chans = []
    for sig in (40, 18, 9, 5):
        n = norm01(blur_fft(rng.standard_normal((S, S)), sig))
        chans.append(np.clip((n - 0.5) * 1.3 + 0.5, 0, 1))
    save(np.stack(chans, -1).astype(np.float32), "macro.png", srgb=False)


# --- Poly Haven re-encodes -------------------------------------------------
def reencode(src, dst, size=None, srgb=True):
    img = bpy.data.images.load(os.path.join(SRC, src))
    if size and img.size[0] != size:
        img.scale(size, size)
    img.colorspace_settings.name = "sRGB" if srgb else "Non-Color"
    sc = bpy.context.scene
    s = sc.render.image_settings
    s.file_format = "JPEG"; s.quality = 90; s.color_mode = "RGB"
    sc.view_settings.view_transform = "Standard"
    img.save_render(os.path.join(OUT, dst), scene=sc)
    print("wrote", dst, os.path.getsize(os.path.join(OUT, dst)) // 1024, "KB")
    bpy.data.images.remove(img)


def make_polyhaven():
    # the road: a 4 k scan of worn asphalt (4.04 m) and a 2 k scan of a
    # repaired, patched road (2.2 m) blended by a large mask
    reencode("asphalt_04_diff_4k.jpg", "asphalt_diff.jpg")
    reencode("asphalt_04_nor_gl_4k.jpg", "asphalt_nor.jpg", srgb=False)
    reencode("asphalt_04_rough_4k.jpg", "asphalt_rough.jpg", 2048, srgb=False)
    reencode("road_damaged_diff_2k.jpg", "road2_diff.jpg")
    reencode("road_damaged_nor_gl_2k.jpg", "road2_nor.jpg", srgb=False)
    reencode("road_damaged_rough_2k.jpg", "road2_rough.jpg", 1024, srgb=False)
    for src, dst in (("concrete_slab_wall_02", "concrete"), ("worn_brick_wall", "brick"),
                     ("painted_plaster_wall", "plaster"), ("rectangular_facade_tiles_02", "stone"),
                     ("square_cobblestone", "setts"), ("brick_pavement_02", "paving")):
        reencode(src + "_diff_2k.jpg", dst + "_diff.jpg")
        reencode(src + "_nor_gl_2k.jpg", dst + "_nor.jpg", srgb=False)


# --- signs atlas (signed distance field) ------------------------------------
SDF_SPREAD = 8.0


def _edt_window(feature, R):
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
        cu.space_character = 1.03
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

    bg = [(0.0, 0.0, 0.0)] * 48
    fg = [(1.0, 1.0, 1.0)] * 48
    # units: 1 = 1 px of the 2048 atlas, y up, origin bottom left
    for i, (t, sub, fgc, bgc) in enumerate(palette.SIGNS):
        col, row = i % 2, i // 2
        x0 = col * 1024; y1 = 2048 - row * 96; y0 = y1 - 96
        bg[i] = palette.hex_to_srgb(bgc); fg[i] = palette.hex_to_srgb(fgc)
        rect(x0 + 8, y1 - 9, x0 + 1016, y1 - 6)     # fine accent rules top and bottom
        rect(x0 + 8, y0 + 6, x0 + 1016, y0 + 9)
        if sub:
            text(t, palette.SIGN_FONT_WORD, x0 + 370, y0 + 48, 640, 60, i)
            text(sub, palette.SIGN_FONT_SUB, x0 + 830, y0 + 46, 300, 34, i)
        else:
            text(t, palette.SIGN_FONT_WORD, x0 + 460, y0 + 48, 820, 60, i)
    for i, (t, fgc, bgc) in enumerate(palette.TILES):
        col, row = i % 8, i // 8
        x0 = col * 256; y1 = 512 - row * 256; y0 = y1 - 256
        bg[32 + i] = palette.hex_to_srgb(bgc); fg[32 + i] = palette.hex_to_srgb(fgc)
        if t:
            tall = 150 if (len(t) < 4 and "\n" not in t) else (140 if "\n" in t else 80)
            text(t, palette.SIGN_FONT_WORD, x0 + 128, y0 + 128, 210, tall, 32 + i)
    # small print words in Inter on the wide street boards (district line)
    for i, (t, sub, fgc, bgc) in enumerate(palette.SIGNS):
        if sub == "" and i >= 26 and i <= 30:
            col, row = i % 2, i // 2
            x0 = col * 1024; y1 = 2048 - row * 96; y0 = y1 - 96
            text("LOWTIDE QUARTER", palette.SIGN_FONT_SMALL, x0 + 958, y0 + 48, 110, 12, i)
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
    tmp = os.path.join(bpy.app.tempdir, "lt_signs_mask.exr")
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
    d_in = _edt_window(inside, R)
    d_out = _edt_window(~inside, R)
    sd = np.where(inside, d_out - 0.5, -(d_in - 0.5))
    sd = sd.reshape(2048, 2, 2048, 2).mean(axis=(1, 3)) * 0.5
    v = np.clip(0.5 + sd / (2.0 * SDF_SPREAD), 0.0, 1.0).astype(np.float32)
    save(v[..., None], "signs.png", srgb=False)
    with open(os.path.join(OUT, "signs_manifest.json"), "w") as f:
        json.dump({"about": "Every word on Lowtide Quarter's signs atlas, the font it is set in and its scale (1 = not stretched). Invented names only.",
                   "sdf_spread_px": SDF_SPREAD, "words": manifest,
                   "cell_ground_srgb": [[round(c, 4) for c in bg[k]] for k in range(48)],
                   "cell_lettering_srgb": [[round(c, 4) for c in fg[k]] for k in range(48)]}, f, indent=1)
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)
    print("wrote signs.png (distance field) and signs_manifest.json,", len(manifest), "words")


# --- cards ---------------------------------------------------------------------
SS = 2   # supersampling for coverage


def _ellipse(cov, cx, cy, rx, ry):
    h, w = cov.shape
    x0, x1 = max(0, int(cx - rx - 2)), min(w, int(cx + rx + 3))
    y0, y1 = max(0, int(cy - ry - 2)), min(h, int(cy + ry + 3))
    if x1 <= x0 or y1 <= y0:
        return None
    yy, xx = np.mgrid[y0:y1, x0:x1]
    d = ((xx + 0.5 - cx) / rx) ** 2 + ((yy + 0.5 - cy) / ry) ** 2
    return (slice(y0, y1), slice(x0, x1)), d <= 1.0


def paint_ellipse(rgb, a, cx, cy, rx, ry, col):
    r = _ellipse(a, cx, cy, rx, ry)
    if r is None:
        return
    sl, m = r
    rgb[sl][m] = col
    a[sl][m] = 1.0


def paint_rect(rgb, a, x0, y0, x1, y1, col, round_px=0):
    h, w = a.shape
    xa, xb = max(0, int(x0)), min(w, int(x1))
    ya, yb = max(0, int(y0)), min(h, int(y1))
    if xb <= xa or yb <= ya:
        return
    rgb[ya:yb, xa:xb] = col
    a[ya:yb, xa:xb] = 1.0
    if round_px:
        paint_ellipse(rgb, a, (x0 + x1) / 2, y0 + round_px * 0.5, (x1 - x0) / 2, round_px, col)


CLOTHES = ["1f2226", "2a2f38", "3a3530", "1c2638", "4a3a2e", "5a1e1e", "2e4a36", "6a6a6a", "8a7a5a", "202020",
           "3a4a6a", "7a2a3a", "c8c0b0"]
SKIN = ["e0b090", "c89070", "a87050", "805038", "5a3a28", "f0c8a8"]
HAIR = ["1a1410", "3a2a1c", "6a4a2a", "2a2a2a", "8a8070", "a07040"]


def make_cards():
    S = 2048 * SS
    rgb = np.zeros((S, S, 3), np.float32)
    a = np.zeros((S, S), np.float32)
    r = np.random.default_rng(23)

    def C(hx, k=1.0):
        c = np.array(palette.hex_to_srgb(hx), np.float32) * k
        return np.clip(c, 0, 1)
    # crowd strips
    for k, (cx0, cy0, cw, ch) in enumerate(palette.CROWD_CELLS):
        X0, Y0, W, H = cx0 * SS, cy0 * SS, cw * SS, ch * SS
        standing = k < 4
        # pixels per metre: x 256 px / m; y: standing strips are drawn 1.8 m tall
        ppm_x = W / 4.0
        ppm_y = H / (1.8 if standing else 1.0)
        n = 9 if standing else 7
        xs = sorted(r.uniform(0.15, 3.85, n))
        # back row (smaller, darker) first, then the front row
        for row_k in ((0, 1) if standing else (1,)):
            for x in xs if row_k == 1 else r.uniform(0.1, 3.9, 6):
                dark = 0.55 if row_k == 0 else 1.0
                ht = (r.uniform(1.55, 1.85) if standing else r.uniform(0.88, 1.0)) * (0.95 if row_k == 0 else 1.0)
                px = X0 + x * ppm_x
                base = Y0 + H
                shirt = C(CLOTHES[r.integers(len(CLOTHES))], dark)
                skin = C(SKIN[r.integers(len(SKIN))], dark)
                hair = C(HAIR[r.integers(len(HAIR))], dark)
                sw = r.uniform(0.40, 0.50) * ppm_x
                head_r = 0.11 * ppm_x
                top = base - ht * ppm_y
                head_cy = top + 0.12 * ppm_y
                if standing:
                    paint_rect(rgb, a, px - sw * 0.33, base - 0.85 * ppm_y, px + sw * 0.33, base, C(CLOTHES[r.integers(4)], dark * 0.8))
                    paint_rect(rgb, a, px - sw / 2, head_cy + 0.1 * ppm_y, px + sw / 2, base - 0.8 * ppm_y, shirt, round_px=0.1 * ppm_y)
                else:
                    paint_rect(rgb, a, px - sw / 2, head_cy + 0.1 * ppm_y, px + sw / 2, base, shirt, round_px=0.1 * ppm_y)
                # arms raised sometimes
                if r.random() < 0.25:
                    side = 1 if r.random() < 0.5 else -1
                    ax = px + side * sw * 0.45
                    paint_rect(rgb, a, ax - 0.04 * ppm_x, top - 0.25 * ppm_y, ax + 0.04 * ppm_x, head_cy + 0.25 * ppm_y, shirt)
                    paint_ellipse(rgb, a, ax, top - 0.25 * ppm_y, 0.05 * ppm_x, 0.05 * ppm_y, skin)
                paint_rect(rgb, a, px - 0.04 * ppm_x, head_cy, px + 0.04 * ppm_x, head_cy + 0.14 * ppm_y, skin)
                paint_ellipse(rgb, a, px, head_cy, head_r, 0.12 * ppm_y, skin)
                if r.random() < 0.8:
                    paint_ellipse(rgb, a, px, head_cy - 0.04 * ppm_y, head_r * 1.02, 0.09 * ppm_y, hair)
                    rr = _ellipse(a, px, head_cy + 0.02 * ppm_y, head_r * 0.8, 0.09 * ppm_y)
                    if rr is not None:
                        sl, m = rr
                        rgb[sl][m] = skin
                # a light stick or phone screen (warm white) sometimes
                if r.random() < 0.15:
                    paint_rect(rgb, a, px + sw * 0.5, top, px + sw * 0.5 + 0.03 * ppm_x, top + 0.2 * ppm_y, C("fff0c8"))
    # foliage cells
    for k, (cx0, cy0, cw, ch) in enumerate(palette.FOLIAGE_CELLS):
        if cy0 + ch > 2048:
            continue      # only the cells inside the sheet (k 0..7) are drawn
        X0, Y0, W = cx0 * SS, cy0 * SS, cw * SS
        kind = "canopy" if k < 4 else ("shrub" if k < 6 else ("hedge" if k < 7 else "climber"))
        field = np.zeros((W, W), np.float32)
        yy, xx = np.mgrid[0:W, 0:W].astype(np.float32)
        nl = {"canopy": 26, "shrub": 18, "hedge": 30, "climber": 40}[kind]
        for _ in range(nl):
            if kind == "canopy":
                cx, cy = r.uniform(0.2, 0.8) * W, r.uniform(0.18, 0.75) * W
                rad = r.uniform(0.08, 0.17) * W
            elif kind == "shrub":
                cx, cy = r.uniform(0.25, 0.75) * W, r.uniform(0.45, 0.85) * W
                rad = r.uniform(0.07, 0.14) * W
            elif kind == "hedge":
                cx, cy = r.uniform(0.05, 0.95) * W, r.uniform(0.45, 0.8) * W
                rad = r.uniform(0.07, 0.12) * W
            else:
                cx, cy = r.uniform(0.15, 0.85) * W, r.uniform(0.05, 0.95) * W
                rad = r.uniform(0.04, 0.08) * W
            field = np.maximum(field, 1.0 - ((xx - cx) ** 2 + (yy - cy) ** 2) / (rad * rad))
        if kind == "hedge":
            field = np.maximum(field, ((yy > 0.6 * W) & (yy < 0.98 * W)).astype(np.float32))
        n1 = blur_fft(r.standard_normal((W, W)), 3.0 * SS)
        n1 = n1 / (np.abs(n1).max() + 1e-6)
        n2 = blur_fft(r.standard_normal((W, W)), 1.0 * SS)
        n2 = n2 / (np.abs(n2).max() + 1e-6)
        cov = (field + 0.35 * n1 + 0.2 * n2) > 0.25
        base = {"canopy": "34442a", "shrub": "2e3e26", "hedge": "26341f", "climber": "2e4428"}[kind]
        light = np.clip(0.55 + 0.6 * (1 - yy / W) * (kind != "climber") + 0.35 * n2 + 0.25 * n1, 0.25, 1.4)
        col = np.array(palette.hex_to_srgb(base), np.float32)[None, None, :] * light[..., None]
        # a few yellowed leaves
        col = np.where((n2 > 0.55)[..., None], col * np.array([1.25, 1.1, 0.7], np.float32), col)
        if kind == "canopy":
            # a hint of trunk and branches at the bottom centre
            trunk = (np.abs(xx - W * 0.5) < 0.025 * W) & (yy > 0.7 * W)
            cov = cov | trunk
            col = np.where(trunk[..., None], np.array(palette.hex_to_srgb("3e3428"), np.float32)[None, None, :], col)
        sl = (slice(Y0, Y0 + W), slice(X0, X0 + W))
        rgb[sl] = np.where(cov[..., None], np.clip(col, 0, 1), rgb[sl])
        a[sl] = np.maximum(a[sl], cov.astype(np.float32))
    # downsample (coverage alpha)
    a2 = a.reshape(2048, SS, 2048, SS).mean(axis=(1, 3))
    rgb2 = (rgb * a[..., None]).reshape(2048, SS, 2048, SS, 3).sum(axis=(1, 3)) / np.maximum(
        a.reshape(2048, SS, 2048, SS).sum(axis=(1, 3)), 1e-6)[..., None]
    filled = (a2 > 0.5).astype(np.float32)
    col = rgb2 * filled[..., None]
    wsum = filled.copy()
    for it in range(8):
        col_b = blur_fft(col, 2.0 + it * 2)
        w_b = blur_fft(wsum, 2.0 + it * 2)
        fill = (wsum < 0.5) & (w_b > 1e-3)
        col = np.where(fill[..., None], col_b / np.maximum(w_b, 1e-6)[..., None], col)
        wsum = np.where(fill, 1.0, wsum)
    out = np.concatenate([np.clip(col, 0, 1), a2[..., None]], -1).astype(np.float32)
    save(out, "cards.png")


what = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else ["all"]
if "all" in what or "palette" in what:
    make_palette()
if "all" in what or "macro" in what:
    make_macro()
if "all" in what or "ph" in what:
    make_polyhaven()
if "all" in what or "signs" in what:
    make_signs()
if "all" in what or "cards" in what:
    make_cards()
