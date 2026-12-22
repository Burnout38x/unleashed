# Tiling slate for Unleashed's rock kit, rendered from real displaced geometry.
#   tools/one_at_a_time.sh <Blender> -b --factory-startup -P art_src/props/rocks/build_slate.py -- <out dir> [--quick]
# Writes rock_albedo.png (sRGB), rock_normal.png (OpenGL, Y up), rock_orm.png (R occlusion, G roughness,
# B height), each 2048 and *_1k. One tile is 3 m square (6 m panels hold exactly two).
# The height field is periodic (Fourier noise with whole wave numbers, wrapped Voronoi), so the mesh
# (a little bigger than the tile) and every render pass tile without a seam.
import bpy, sys, os, math
import numpy as np

argv = sys.argv[sys.argv.index('--') + 1:]
OUT = argv[0]
QUICK = '--quick' in argv
TMP = os.path.join(OUT, '_slate_tmp')
os.makedirs(TMP, exist_ok=True)
rng = np.random.default_rng(31)
TILE = 3.0          # metres

def fourier(u, v, n, kmin, kmax, aniso=(1.0, 1.0), power=1.0, seed=0):
    """Periodic noise on the unit square: sum of waves with whole wave numbers."""
    r = np.random.default_rng(seed)
    out = np.zeros_like(u)
    for _ in range(n):
        while True:
            kx = r.integers(-kmax, kmax + 1); ky = r.integers(-kmax, kmax + 1)
            k = math.hypot(kx, ky)
            if kmin <= k <= kmax:
                break
        a = 1.0 / (k ** power)
        out += a * np.cos(2 * math.pi * (kx * u * aniso[0] + ky * v * aniso[1]) + r.uniform(0, 2 * math.pi))
    return out / max(1e-6, np.abs(out).max())

def wrapped_voronoi(u, v, pts):
    """Distance to nearest and second nearest point, wrapped on the unit square; also the nearest id."""
    d1 = np.full(u.shape, 9.0); d2 = np.full(u.shape, 9.0); idx = np.zeros(u.shape, np.int32)
    for i, (px, py) in enumerate(pts):
        dx = np.abs(u - px); dx = np.minimum(dx, 1 - dx)
        dy = np.abs(v - py); dy = np.minimum(dy, 1 - dy)
        d = np.sqrt((dx * 1.0) ** 2 + (dy * 2.2) ** 2)     # cells longer across than up
        m = d < d1
        d2 = np.where(m, d1, np.minimum(d2, d))
        idx = np.where(m, i, idx)
        d1 = np.where(m, d, d1)
    return d1, d2, idx

def lin(c):
    c = np.asarray(c, float) / 255.0
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)

def field(u, v):
    """Height (metres), colour (linear rgb), roughness, all periodic in u and v (v is up the wall)."""
    uu = np.mod(u, 1.0); vv = np.mod(v, 1.0)
    warp = fourier(uu, vv, 30, 1, 9, power=1.6, seed=1) * 0.012
    # bedding: 12 beds a tile of uneven thickness (cumulative random thickness)
    NB = 12
    th = rng.uniform(0.4, 1.6, NB); edges = np.concatenate([[0], np.cumsum(th) / th.sum()])
    vb = np.mod(vv + warp, 1.0)
    bed = np.clip(np.searchsorted(edges, vb, side='right') - 1, 0, NB - 1)
    f = (vb - edges[bed]) / (edges[bed + 1] - edges[bed])          # 0 bottom .. 1 top of the bed
    bed_out = rng.uniform(0.0, 1.0, NB)
    bed_dark = rng.uniform(0.85, 1.12, NB)
    bed_rust = (rng.uniform(0, 1, NB) < 0.3) * rng.uniform(0.3, 0.9, NB)
    # blocks: each bed broken by its own joints across it (wrapped), slanted and wobbly
    nb_max = 9
    cuts = [np.sort(rng.uniform(0, 1, rng.integers(3, nb_max))) for _ in range(NB)]
    slant = rng.uniform(-0.12, 0.12, NB)
    uj = np.mod(uu + slant[bed] * f + 0.012 * fourier(uu, vv, 20, 4, 24, seed=11), 1.0)
    dist = np.full(uu.shape, 9.0); blk_id = np.zeros(uu.shape, np.int32)
    for k in range(NB):
        m = bed == k
        if not m.any():
            continue
        c = cuts[k]
        x = uj[m]
        d = np.abs(x[:, None] - c[None, :]); d = np.minimum(d, 1 - d)
        dist[m] = d.min(1)
        blk_id[m] = k * nb_max + np.searchsorted(c, x) % len(c)
    nblk = NB * nb_max
    blk = rng.uniform(-1, 1, nblk)
    tilt = rng.uniform(-1, 1, (nblk, 2))
    # chipped bed edges: the top of each bed breaks back by a noisy amount (the lip), the bottom less
    chip_w = 0.15 + 0.3 * (0.5 + 0.5 * fourier(uu, vv, 24, 4, 20, seed=3))
    top = np.clip((1 - f) / chip_w, 0, 1); bot = np.clip(f / (chip_w * 0.5), 0, 1)
    chip = np.minimum(top ** 0.5, bot ** 0.9)
    h = 0.11 * bed_out[bed] + 0.05 * blk[blk_id] + 0.03 * (tilt[blk_id, 0] * (uj - 0.5) * 3 % 0.3 + tilt[blk_id, 1] * f * 0.5)
    h = h * (0.3 + 0.7 * chip) - 0.035 * (1 - chip)
    # joints: real grooves where blocks meet (wider at the bed edges), some open deep
    jw = 0.004 + 0.004 * (1 - chip)
    crack = np.clip(1 - dist / jw, 0, 1)
    deep = (rng.uniform(0, 1, nblk) < 0.4)[blk_id]
    h -= crack * np.where(deep, 0.05, 0.018)
    # bed partings: thin open seams between beds
    part = np.clip(1 - np.minimum(f, 1 - f) * (edges[bed + 1] - edges[bed]) / 0.006, 0, 1)
    h -= 0.04 * part
    # surface: cleavage steps (irregular) and fine pitting
    fine = fourier(uu, vv, 80, 14, 80, power=0.7, seed=4)
    clv = fourier(uu * 0.3, vv, 40, 6, 60, aniso=(0.4, 1.0), power=1.0, seed=5)
    h += 0.005 * fine + 0.006 * np.round(clv * 2) / 2 + 0.008 * fourier(uu, vv, 40, 6, 30, power=1.0, seed=12)
    # colour: dark blue grey slate; beds vary, some greyer, some with rust
    base = lin((54, 59, 69)); grey = lin((66, 68, 70)); rust = lin((112, 70, 44)); light = lin((92, 96, 104))
    col = base * np.ones_like(h)[..., None]
    mixg = np.clip(0.5 + 0.5 * fourier(uu, vv, 16, 1, 6, seed=6), 0, 1)[..., None] * 0.6
    col = col * (1 - mixg) + grey * mixg
    mott = fourier(uu, vv, 40, 6, 30, power=1.0, seed=12)
    col *= (bed_dark[bed] * (0.92 + 0.1 * blk[blk_id]) * (1 + 0.1 * fine + 0.1 * mott))[..., None]
    # weathered lighter on the lips and the faces that stand out
    weather = np.clip((h - 0.06) / 0.08, 0, 1) * 0.5 + np.clip(1 - top, 0, 1) * 0.35 * (chip > 0.2)
    col = col * (1 - weather[..., None] * 0.4) + light * weather[..., None] * 0.4
    # rust stains from joints and some beds, patchy, bleeding a little down
    patch = np.clip(fourier(uu, vv, 24, 2, 12, seed=7) * 1.6 - 0.3, 0, 1)
    rmask = np.clip(crack * patch * 0.7 + part * patch * 0.3 + bed_rust[bed] * patch * (1 - f) * 0.9, 0, 1)
    col = col * (1 - rmask[..., None] * 0.75) + rust * rmask[..., None] * 0.75
    # damp: streaks start under a bed parting and fade downward; each bed its own
    su = np.mod(uu + bed * 0.377, 1.0)
    sn = 0.5 + 0.5 * fourier(su, su * 0, 40, 8, 60, aniso=(1.0, 0.0), seed=8)
    gate = np.clip(0.5 + 0.5 * fourier(uu, vv, 12, 1, 4, seed=9) * 1.4, 0, 1)
    wet = np.clip((sn - 0.66) / 0.12, 0, 1) * gate * f ** 1.5
    wet = np.maximum(wet, part * 0.6 * gate)
    col = col * (1 - 0.45 * wet[..., None])
    rough = 0.8 + 0.05 * fine + 0.06 * rmask - 0.45 * wet - 0.1 * crack
    return h, np.clip(col, 0, 1), np.clip(rough, 0.25, 0.95)

# ------------------------------------------------------------------ geometry
for o in list(bpy.data.objects):
    bpy.data.objects.remove(o, do_unlink=True)
N = 520 if QUICK else 1100          # vertices across the mesh (covers -0.08..1.08 of the tile)
M = 1.16
bpy.ops.mesh.primitive_grid_add(x_subdivisions=N, y_subdivisions=N, size=M, location=(0.5, 0.5, 0))
ob = bpy.context.active_object
me = ob.data
co = np.zeros(len(me.vertices) * 3, np.float32)
me.vertices.foreach_get('co', co)
co = co.reshape(-1, 3)
co[:, 0] += 0.5; co[:, 1] += 0.5        # grid made around origin; object at 0.5 -> apply below
u = co[:, 0] - 0.5 + 0.5; v = co[:, 1]
# grid coordinates are in object space around 0; world = +0.5
u = co[:, 0] - 0.5; v = co[:, 1] - 0.5
uw = u + 0.5; vw = v + 0.5
h, col, rough = field(uw, vw)
co[:, 0] = u; co[:, 1] = v
co[:, 2] = h / TILE                        # tile units
me.vertices.foreach_set('co', co.ravel())
me.update()
for p in me.polygons:
    p.use_smooth = True
at = me.attributes.new('col', 'FLOAT_COLOR', 'POINT')
at.data.foreach_set('color', np.concatenate([col, np.ones((len(col), 1))], 1).astype(np.float32).ravel())
at2 = me.attributes.new('rgh', 'FLOAT_COLOR', 'POINT')
hn = (h - h.min()) / (h.max() - h.min())
at2.data.foreach_set('color', np.stack([rough, hn, np.zeros_like(h), np.ones_like(h)], 1).astype(np.float32).ravel())

# ------------------------------------------------------------------ render passes
sc = bpy.context.scene
sc.render.engine = 'CYCLES'
try:
    prefs = bpy.context.preferences.addons['cycles'].preferences
    prefs.compute_device_type = 'METAL'; prefs.get_devices()
    for d in prefs.devices: d.use = True
    sc.cycles.device = 'GPU'
except Exception as e:
    print('no gpu', e)
sc.cycles.use_denoising = False
sc.cycles.max_bounces = 0
sc.render.film_transparent = False
sc.view_settings.view_transform = 'Standard'
sc.render.image_settings.file_format = 'OPEN_EXR'
sc.render.image_settings.color_depth = '32'
w = bpy.data.worlds.new('w'); sc.world = w; w.use_nodes = True
next(n for n in w.node_tree.nodes if n.type == 'BACKGROUND').inputs['Strength'].default_value = 0.0
cd = bpy.data.cameras.new('cam'); cam = bpy.data.objects.new('cam', cd); sc.collection.objects.link(cam)
cd.type = 'ORTHO'; cd.ortho_scale = 1.0; cam.location = (0.5, 0.5, 2.0); sc.camera = cam
ob.location = (0.5, 0.5, 0)

m = bpy.data.materials.new('slate'); m.use_nodes = True
nt = m.node_tree; nt.nodes.clear()
outn = nt.nodes.new('ShaderNodeOutputMaterial'); em = nt.nodes.new('ShaderNodeEmission')
nt.links.new(em.outputs[0], outn.inputs['Surface'])
a_col = nt.nodes.new('ShaderNodeAttribute'); a_col.attribute_name = 'col'
a_rg = nt.nodes.new('ShaderNodeAttribute'); a_rg.attribute_name = 'rgh'
geo = nt.nodes.new('ShaderNodeNewGeometry')
nm = nt.nodes.new('ShaderNodeVectorMath'); nm.operation = 'MULTIPLY_ADD'
nm.inputs[1].default_value = (0.5, 0.5, 0.5); nm.inputs[2].default_value = (0.5, 0.5, 0.5)
nt.links.new(geo.outputs['Normal'], nm.inputs[0])
aon = nt.nodes.new('ShaderNodeAmbientOcclusion'); aon.inputs['Distance'].default_value = 0.06; aon.samples = 16
ob.data.materials.append(m)
RES = 1024 if QUICK else 4096
sc.render.resolution_x = sc.render.resolution_y = RES
sc.render.resolution_percentage = 100
sc.cycles.samples = 8 if QUICK else 24
sc.cycles.filter_width = 1.0

def rpass(name, sock):
    for l in list(em.inputs['Color'].links):
        nt.links.remove(l)
    nt.links.new(sock, em.inputs['Color'])
    sc.render.filepath = os.path.join(TMP, name + '.exr')
    bpy.ops.render.render(write_still=True)
    img = bpy.data.images.load(sc.render.filepath)
    a = np.array(img.pixels[:], np.float32).reshape(RES, RES, 4)[::-1, :, :3].copy()
    bpy.data.images.remove(img)
    return a

alb = rpass('alb', a_col.outputs['Color'])
nrm = rpass('nrm', nm.outputs[0])
rg = rpass('rg', a_rg.outputs['Color'])
aov = rpass('ao', aon.outputs['AO'])
print('passes done', flush=True)

def down(a, size):
    f = a.shape[0] // size
    return a.reshape(size, f, size, f, a.shape[2]).mean(axis=(1, 3))

def to_srgb(c):
    c = np.clip(c, 0, 1)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * np.power(c, 1 / 2.4) - 0.055)

def save(path, arr):
    hh, ww = arr.shape[:2]
    img = bpy.data.images.new('s', ww, hh, alpha=False, float_buffer=False)
    img.colorspace_settings.name = 'Non-Color'
    px = np.concatenate([np.clip(arr, 0, 1), np.ones((hh, ww, 1))], -1)[::-1]
    img.pixels.foreach_set(px.astype(np.float32).ravel())
    tmp = path + '.tmp.png'
    img.filepath_raw = tmp; img.file_format = 'PNG'; img.save()
    bpy.data.images.remove(img)
    os.replace(tmp, path)

n = nrm * 2 - 1
n /= np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-5)
nrm_o = n * 0.5 + 0.5
ao = np.clip(aov[..., :1], 0, 1) ** 0.8
albedo = to_srgb(alb * (0.55 + 0.45 * ao))       # a little occlusion in the colour, the rest in orm.r
orm = np.concatenate([ao, rg[..., :1], rg[..., 1:2]], -1)
for size, suf in (((1024, ''), (512, '_1k')) if QUICK else ((2048, ''), (1024, '_1k'))):
    save(os.path.join(OUT, 'rock_albedo%s.png' % suf), down(albedo, size))
    save(os.path.join(OUT, 'rock_normal%s.png' % suf), down(nrm_o, size))
    save(os.path.join(OUT, 'rock_orm%s.png' % suf), down(orm, size))
# the height field itself, for the panels and boulders (metres, 512 square)
np.save(os.path.join(OUT if QUICK else TMP, 'slate_height.npy'), down(rg[..., 1:2], 512)[..., 0] * (h.max() - h.min()) + h.min())
print('slate done', flush=True)
