# Mountain spruces for Unleashed: one detailed source per tree, the textures rendered from it, the game levels.
# Run (heavy, through the shared queue):
#   tools/one_at_a_time.sh /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup \
#       -P art_src/props/pines/build_pines.py -- <shared/flora dir> <art_src/props/pines dir>
# Writes:
#   <flora>/pines_albedo.png, pines_nrt.png (2048) and *_1k.png (phones)
#       albedo: RGB colour (sRGB), A coverage.  nrt: R,G tangent normal (OpenGL, Y up), B roughness, A translucency
#   <src>/pines_meshes.json  (every game level, Godot axes, read by make_res.gd)
#   <src>/pines_source.blend (the four source trees, the needle sprays and the bark)
# Atlas (pixels, top left origin, 2048 square):
#   sprays 1024x512: dense (0,0) slender (1024,0) sparse (0,512) young (1024,512)
#   impostors 256x512 at (k*256, 1024): tall 0/1, slender 2/3, worn 4/5, young 6/7 (two views 90 degrees apart)
#   bark 512x512 at (0,1536), leader tip 512x512 at (512,1536), dead twigs 1024x512 at (1024,1536)
import bpy, math, random, json, os, sys, time
import numpy as np
from mathutils import Vector, Matrix

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
FLORA = argv[0]
SRC = argv[1]
QUICK = '--quick' in argv
TMP = os.path.join(SRC, '_render_tmp')
os.makedirs(TMP, exist_ok=True)
T0 = time.time()
def log(*a):
    print('[pines %5.1fs]' % (time.time() - T0), *a, flush=True)

A = 2048
CELLS = {
    'dense': (0, 0, 1024, 512), 'slender': (1024, 0, 1024, 512),
    'sparse': (0, 512, 1024, 512), 'young': (1024, 512, 1024, 512),
    'bark': (0, 1536, 512, 512), 'tip': (512, 1536, 512, 512), 'dead': (1024, 1536, 1024, 512),
}
for k in range(8):
    CELLS['imp%d' % k] = (k * 256, 1024, 256, 512)

def srgb_to_lin(c):
    c = np.asarray(c, dtype=np.float64)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
def lin_to_srgb(c):
    c = np.clip(c, 0, 1)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * np.power(c, 1 / 2.4) - 0.055)
def C8(r, g, b):
    return tuple(float(x) for x in srgb_to_lin(np.array([r, g, b]) / 255.0))

# ---------------------------------------------------------------- scene and render helpers
def clear_scene():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    for m in list(bpy.data.meshes):
        bpy.data.meshes.remove(m)

def setup_render():
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'
    try:
        prefs = bpy.context.preferences.addons['cycles'].preferences
        prefs.compute_device_type = 'METAL'
        prefs.get_devices()
        for d in prefs.devices:
            d.use = True
        sc.cycles.device = 'GPU'
    except Exception as e:
        log('GPU not set', e)
    sc.cycles.use_denoising = False
    sc.cycles.max_bounces = 0
    sc.cycles.transparent_max_bounces = 128
    sc.cycles.filter_width = 1.2
    sc.render.film_transparent = True
    sc.view_settings.view_transform = 'Standard'
    sc.render.image_settings.file_format = 'OPEN_EXR'
    sc.render.image_settings.color_depth = '32'
    w = bpy.data.worlds.new('black') if not sc.world else sc.world
    sc.world = w
    w.use_nodes = True
    bg = next(n for n in w.node_tree.nodes if n.type == 'BACKGROUND')
    bg.inputs['Strength'].default_value = 0.0

def camera_ortho(loc, rot, scale):
    cam = bpy.data.objects.get('cam')
    if cam is None:
        cd = bpy.data.cameras.new('cam')
        cam = bpy.data.objects.new('cam', cd)
        bpy.context.scene.collection.objects.link(cam)
    cam.data.type = 'ORTHO'
    cam.data.ortho_scale = scale
    cam.data.clip_start = 0.01
    cam.data.clip_end = 200
    cam.location = loc
    cam.rotation_euler = rot
    bpy.context.scene.camera = cam
    return cam

def render(name, rx, ry, samples):
    sc = bpy.context.scene
    sc.render.resolution_x, sc.render.resolution_y = rx, ry
    sc.render.resolution_percentage = 100
    sc.cycles.samples = samples
    path = os.path.join(TMP, name + '.exr')
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)
    img = bpy.data.images.load(path)
    a = np.array(img.pixels[:], dtype=np.float32).reshape(ry, rx, 4)[::-1].copy()
    bpy.data.images.remove(img)
    return a  # linear, premultiplied, top-left origin

def unpremul(a):
    out = a.copy()
    al = a[..., 3:4]
    out[..., :3] = np.where(al > 1e-4, a[..., :3] / np.maximum(al, 1e-4), 0)
    return out

def down2(a):
    return 0.25 * (a[0::2, 0::2] + a[1::2, 0::2] + a[0::2, 1::2] + a[1::2, 1::2])

def emit_material(name):
    """Emission material reading point attributes col (albedo), bn (normal), rt (rough, transl)."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    em = nt.nodes.new('ShaderNodeEmission')
    nt.links.new(em.outputs[0], out.inputs['Surface'])
    for an in ('col', 'bn', 'rt'):
        at = nt.nodes.new('ShaderNodeAttribute')
        at.attribute_name = an
        at.name = 'attr_' + an
    return m

def set_emit_pass(m, which):
    nt = m.node_tree
    em = next(n for n in nt.nodes if n.type == 'EMISSION')
    for l in list(em.inputs['Color'].links):
        nt.links.remove(l)
    src = nt.nodes['attr_' + which]
    nt.links.new(src.outputs['Color'], em.inputs['Color'])

def mesh_object(name, verts, faces, attrs, mat=None, uvs=None):
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], faces)
    me.update()
    for an, (dom, vals) in attrs.items():
        typ = 'FLOAT_COLOR' if len(vals[0]) == 4 else 'FLOAT_VECTOR'
        at = me.attributes.new(an, typ, dom)
        flat = np.array(vals, dtype=np.float32).ravel()
        at.data.foreach_set('color' if typ == 'FLOAT_COLOR' else 'vector', flat)
    if uvs is not None:
        uvl = me.uv_layers.new(name='UVMap')
        loop_uv = []
        for f in faces:
            for vi in f:
                loop_uv.append(uvs[vi])
        uvl.data.foreach_set('uv', np.array(loop_uv, dtype=np.float32).ravel())
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    if mat:
        me.materials.append(mat)
    return ob

# ---------------------------------------------------------------- needle sprays (real needle geometry)
NEEDLE_OLD = C8(30, 44, 38)
NEEDLE_MID = C8(40, 60, 52)     # dark bluish green
NEEDLE_TIP = C8(74, 92, 52)     # warmer new growth
STEM = C8(78, 60, 44)
DEAD_STEM = C8(104, 94, 82)
DEAD_NEEDLE = C8(92, 70, 46)

class Geo:
    def __init__(s):
        s.v, s.f, s.col, s.bn, s.rt = [], [], [], [], []
    def quad(s, p, n, col, rt):
        i = len(s.v)
        s.v += [tuple(x) for x in p]
        s.f.append((i, i + 1, i + 2, i + 3))
        s.col += [col] * 4
        s.bn += [tuple(x) for x in n] if isinstance(n, list) else [tuple(n)] * 4
        s.rt += [rt] * 4

def mixc(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))

def shoot(g, rng, p0, d, length, width, age, density, dead=False, nlen=(0.018, 0.029), z=0.0):
    """One shoot: a thin stem and needles all round it. age 0 = this year's tip growth, 1 = old."""
    d = d.normalized()
    up = Vector((0, 0, 1))
    side = d.cross(up).normalized()
    p1 = p0 + d * length
    sw = side * width
    stc = DEAD_STEM if dead else STEM
    g.quad([p0 - sw + up * z, p0 + sw + up * z, p1 + sw * 0.5 + up * z, p1 - sw * 0.5 + up * z],
           [(0, 0, 1)] * 4, (*stc, 1.0), (0.85, 0.05, 0, 1))
    if dead:
        n = int(length * 40)
    else:
        n = int(length * density)
    for _ in range(n):
        s = rng.random() ** 0.85
        p = p0 + d * (length * s)
        a = rng.uniform(0, 2 * math.pi)
        radial = side * math.cos(a) + up * math.sin(a)
        if radial.z < -0.2 and rng.random() < 0.6:   # fewer needles under the shoot (comb above)
            continue
        nd = (radial * 0.8 + d * rng.uniform(0.35, 0.7)).normalized()
        L = rng.uniform(*nlen) * (0.8 if dead else 1.0)
        tip = p + nd * L
        pv = nd.cross(up)
        if pv.length < 1e-3:
            pv = side.copy()
        perp = pv.normalized() * 0.0015
        loc_age = min(1.0, max(0.0, age + (1 - s) * 0.5))   # older toward the shoot base
        if dead:
            c = mixc(DEAD_NEEDLE, DEAD_STEM, rng.random() * 0.5)
        else:
            c = mixc(NEEDLE_TIP, NEEDLE_MID, min(1, loc_age * 1.6)) if loc_age < 0.6 else mixc(NEEDLE_MID, NEEDLE_OLD, (loc_age - 0.6) / 0.4)
            j = rng.uniform(0.85, 1.12)
            c = tuple(x * j for x in c)
        nrm = (radial * 0.75 + up * 0.45).normalized()
        zz = up * z
        g.quad([p - perp + zz, p + perp + zz, tip + perp * 0.25 + zz, tip - perp * 0.25 + zz], nrm,
               (*c, 1.0), (0.55 + rng.uniform(-0.08, 0.08), 0.9, 0, 1))

def build_spray(kind, rng):
    """A flattened spruce branch spray in the XY plane: base at x=0, tip toward +x (2 m), y in -0.5..0.5."""
    g = Geo()
    P = dict(dense=dict(fill=1.0, nlat=26, lat=0.44, ang=58, sub=3, dens=760, gap=0.0, curve=0.06, old=0.35),
             slender=dict(fill=0.85, nlat=24, lat=0.32, ang=50, sub=3, dens=760, gap=0.0, curve=0.04, old=0.3),
             sparse=dict(fill=0.7, nlat=20, lat=0.38, ang=62, sub=3, dens=660, gap=0.1, curve=0.08, old=0.55),
             young=dict(fill=0.9, nlat=22, lat=0.36, ang=52, sub=3, dens=780, gap=0.0, curve=0.03, old=0.1),
             dead=dict(fill=0.0, nlat=14, lat=0.38, ang=60, sub=3, dens=0, gap=0.2, curve=0.05, old=1.0))[kind]
    dead = kind == 'dead'
    L = 1.9
    # main axis as a gently curved polyline
    pts = []
    for i in range(13):
        s = i / 12
        pts.append(Vector((0.04 + L * s, P['curve'] * math.sin(s * 2.4) - 0.02, 0)))
    for i in range(12):
        a, b = pts[i], pts[i + 1]
        s = i / 12
        bare = s < P['old'] * 0.5
        shoot(g, rng, a, b - a, (b - a).length, 0.008 * (1 - s * 0.6), age=1 - s,
              density=(40 if bare else P['dens']) if not dead else 0, dead=dead)
    # laterals, alternating, longer in the middle third
    for k in range(P['nlat']):
        s = 0.1 + 0.88 * k / (P['nlat'] - 1)
        if rng.random() < P['gap']:
            continue
        idx = min(11, int(s * 12))
        base = pts[idx].lerp(pts[idx + 1], s * 12 - idx)
        side = 1 if k % 2 == 0 else -1
        ll = P['lat'] * (0.45 + 1.1 * math.sin(math.pi * min(1, s * 1.05)) ** 0.7) * rng.uniform(0.8, 1.1)
        ll *= 1.0 - 0.45 * max(0, s - 0.7) / 0.3
        ang = math.radians(P['ang'] + rng.uniform(-14, 14))
        bendf = rng.uniform(0.04, 0.22)
        segs = 4
        d = Vector((math.cos(ang), side * math.sin(ang), 0))
        p = base.copy()
        for j in range(segs):
            dd = Vector((d.x + bendf * j, d.y, 0)).normalized()     # bends forward
            seg = ll / segs
            age = max(0.0, (1 - s) * 0.6 + (1 - (j + 1) / segs) * 0.5)
            shoot(g, rng, p, dd, seg, 0.004, age=age, density=P['dens'], dead=dead)
            # sub laterals
            if P['sub'] and rng.random() < 0.95:
                for at in ((0.3, 0.75) if P['fill'] > 0.6 else (0.5,)):
                    for sgn in (1, -1):
                        sa = math.radians(55 + rng.uniform(-12, 12))
                        sd = Matrix.Rotation(sgn * sa, 3, 'Z') @ dd
                        sl = seg * rng.uniform(0.7, 1.3) * (1 - 0.6 * j / segs)
                        shoot(g, rng, p + dd * seg * at, sd, sl, 0.003, age=age * 0.8, density=P['dens'], dead=dead)
            p = p + dd * seg
    if P['fill'] > 0:
        x = 0.16
        while x < 1.85:
            s = x / L
            idx = min(11, int(s * 12))
            base = pts[idx].lerp(pts[idx + 1], s * 12 - idx)
            for sgn in (1, -1):
                a = math.radians(rng.uniform(55, 85))
                d = Vector((math.cos(a), sgn * math.sin(a), 0))
                ln = rng.uniform(0.07, 0.17) * P['fill'] * (1.0 - 0.5 * max(0.0, s - 0.6))
                shoot(g, rng, base, d, ln, 0.003, age=0.3 + 0.5 * (1 - s), density=P['dens'])
            x += rng.uniform(0.03, 0.05) / max(0.4, P['fill'])
    # keep everything inside the cell (y within +-0.46): a straight cut edge shows from the road
    ym = max(abs(v[1]) for v in g.v)
    if ym > 0.46:
        k = 0.46 / ym
        g.v = [(v[0], v[1] * k, v[2]) for v in g.v]
    return g

def build_tip(rng):
    """Leader: an upright shoot (along +x) with a whorl of short shoots near its base, 1 m square."""
    g = Geo()
    base = Vector((0.03, 0, 0))
    shoot(g, rng, base, Vector((1, 0, 0)), 0.9, 0.007, age=0.0, density=700)
    for k in range(6):
        s = 0.12 + 0.5 * k / 5
        for sgn in (1, -1):
            a = math.radians(48 + rng.uniform(-6, 6))
            d = Vector((math.cos(a), sgn * math.sin(a), 0))
            shoot(g, rng, base + Vector((s * 0.9, 0, 0)), d, 0.32 * (1 - s * 0.9) + 0.06, 0.004, age=0.2, density=650)
    return g

def render_geo(g, name, frame_w, frame_h, center, rx, ry, samples, mat):
    clear_scene()
    ob = mesh_object(name, g.v, g.f, {'col': ('POINT', g.col),
                                      'bn': ('POINT', [(n[0] * 0.5 + 0.5, n[1] * 0.5 + 0.5, n[2] * 0.5 + 0.5) for n in g.bn]),
                                      'rt': ('POINT', g.rt)}, mat)
    # 8 % margin so no needle touches the cell edge (a straight cut edge shows from the road)
    camera_ortho((center[0], center[1], 5), (0, 0, 0), max(frame_w, frame_h) * 1.08)
    res = {}
    for which in ('col', 'bn', 'rt'):
        set_emit_pass(mat, which)
        res[which] = unpremul(down2(render(name + '_' + which, rx * 2, ry * 2, samples)))
    out = res
    # alpha from the downsampled premultiplied average
    return out

# ---------------------------------------------------------------- bark (4D noise on a flat torus, so it tiles)
def build_bark_material():
    m = bpy.data.materials.new('bark_src')
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    N = nt.nodes.new
    L = nt.links.new
    out = N('ShaderNodeOutputMaterial')
    em = N('ShaderNodeEmission')
    L(em.outputs[0], out.inputs['Surface'])
    tc = N('ShaderNodeTexCoord')
    sep = N('ShaderNodeSeparateXYZ')
    L(tc.outputs['UV'], sep.inputs[0])
    def math_node(op, a, b=None, val=None):
        n = N('ShaderNodeMath'); n.operation = op
        if isinstance(a, float): n.inputs[0].default_value = a
        else: L(a, n.inputs[0])
        if b is not None:
            if isinstance(b, float): n.inputs[1].default_value = b
            else: L(b, n.inputs[1])
        return n.outputs[0]
    tau = 2 * math.pi
    def circ(sock, R):
        ang = math_node('MULTIPLY', sock, tau)
        return math_node('MULTIPLY', math_node('COSINE', ang), R), math_node('MULTIPLY', math_node('SINE', ang), R)
    def torus(Ru, Rv):
        cu, su = circ(sep.outputs['X'], Ru)
        cv, sv = circ(sep.outputs['Y'], Rv)
        comb = N('ShaderNodeCombineXYZ')
        L(cu, comb.inputs[0]); L(su, comb.inputs[1]); L(cv, comb.inputs[2])
        return comb.outputs[0], sv
    # elongated scales: more cells around than up (tile = 0.6 m around, 0.6 m up; scales ~4 x 6 cm)
    vec, w = torus(1.0, 0.68)
    vor = N('ShaderNodeTexVoronoi'); vor.voronoi_dimensions = '4D'; vor.feature = 'DISTANCE_TO_EDGE'
    vor.inputs['Scale'].default_value = 3.0
    L(vec, vor.inputs['Vector']); L(w, vor.inputs['W'])
    vor2 = N('ShaderNodeTexVoronoi'); vor2.voronoi_dimensions = '4D'; vor2.feature = 'F1'
    vor2.inputs['Scale'].default_value = 3.0
    L(vec, vor2.inputs['Vector']); L(w, vor2.inputs['W'])
    vec2, w2 = torus(1.0, 1.0)
    noi = N('ShaderNodeTexNoise'); noi.noise_dimensions = '4D'
    noi.inputs['Scale'].default_value = 3.0; noi.inputs['Detail'].default_value = 8.0
    L(vec2, noi.inputs['Vector']); L(w2, noi.inputs['W'])
    noi2 = N('ShaderNodeTexNoise'); noi2.noise_dimensions = '4D'
    noi2.inputs['Scale'].default_value = 2.5; noi2.inputs['Detail'].default_value = 3.0
    L(vec2, noi2.inputs['Vector']); L(w2, noi2.inputs['W'])
    # height: plates (edge distance), each plate tilted (F1 distance), plus fine noise
    edge = math_node('MINIMUM', math_node('MULTIPLY', vor.outputs['Distance'], 14.0), 1.0)
    plate = math_node('MULTIPLY', math_node('SUBTRACT', 1.0, math_node('MULTIPLY', vor2.outputs['Distance'], 1.3)), 0.35)
    fine = math_node('MULTIPLY', noi.outputs['Fac'], 0.4)
    h = math_node('ADD', math_node('MULTIPLY', edge, 0.6), math_node('ADD', plate, fine))
    h.node.name = 'height'
    # colour: grey brown plates, reddish brown cracks, faint grey green lichen
    ramp = N('ShaderNodeValToRGB')
    L(edge, ramp.inputs[0])
    ramp.color_ramp.elements[0].color = (*C8(70, 50, 40), 1)
    ramp.color_ramp.elements[0].position = 0.05
    ramp.color_ramp.elements[1].color = (*C8(104, 92, 82), 1)
    ramp.color_ramp.elements[1].position = 0.5
    var = N('ShaderNodeMix'); var.data_type = 'RGBA'; var.blend_type = 'MULTIPLY'
    var.inputs['Factor'].default_value = 0.6
    L(ramp.outputs[0], var.inputs['A'])
    vr = N('ShaderNodeValToRGB')
    L(noi.outputs['Fac'], vr.inputs[0])
    vr.color_ramp.elements[0].color = (0.62, 0.6, 0.6, 1); vr.color_ramp.elements[0].position = 0.3
    vr.color_ramp.elements[1].color = (1.05, 1.0, 0.98, 1); vr.color_ramp.elements[1].position = 0.7
    L(vr.outputs[0], var.inputs['B'])
    lich = N('ShaderNodeMix'); lich.data_type = 'RGBA'
    lf = N('ShaderNodeValToRGB'); L(noi2.outputs['Fac'], lf.inputs[0])
    lf.color_ramp.elements[0].position = 0.64; lf.color_ramp.elements[0].color = (0, 0, 0, 1)
    lf.color_ramp.elements[1].position = 0.75; lf.color_ramp.elements[1].color = (0.25, 0.25, 0.25, 1)
    L(lf.outputs[0], lich.inputs['Factor'])
    L(var.outputs[2], lich.inputs['A'])
    lich.inputs['B'].default_value = (*C8(120, 126, 108), 1)
    col_out = lich.outputs[2]
    hv = N('ShaderNodeCombineXYZ')
    L(h, hv.inputs[0]); L(h, hv.inputs[1]); L(h, hv.inputs[2])
    m['col_sock'] = 'lich'
    return m, col_out, hv.outputs[0], em

def render_bark():
    clear_scene()
    m, col, hgt, em = build_bark_material()
    bpy.ops.mesh.primitive_plane_add(size=1.0, location=(0.5, 0.5, 0))
    pl = bpy.context.active_object
    pl.data.materials.append(m)
    camera_ortho((0.5, 0.5, 3), (0, 0, 0), 1.0)
    nt = m.node_tree
    nt.links.new(col, em.inputs['Color'])
    c = render('bark_col', 1024, 1024, 8)
    nt.links.new(hgt, em.inputs['Color'])
    h = render('bark_h', 1024, 1024, 8)[..., 0]
    c = down2(c); h = down2(h[..., None])[..., 0]
    # normal from height (wraps), tile is 0.6 m across 512 px
    k = 3.0
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * k
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * k
    n = np.stack([-dx, dy, np.ones_like(h)], -1)   # rows go down, so +y is -row
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    rough = 0.82 + 0.12 * (1 - np.clip(h, 0, 1))
    return c[..., :3], n, rough

# ---------------------------------------------------------------- the atlas
alb = np.zeros((A, A, 4), np.float32)     # linear rgb, alpha
nrt = np.zeros((A, A, 4), np.float32)     # normal xyz (-1..1) , rough, transl packed later
nrt[..., 2] = 1.0

def put(cell, col, bn, rt):
    x, y, w, h = CELLS[cell]
    assert col.shape[:2] == (h, w), (cell, col.shape)
    alb[y:y + h, x:x + w, :3] = col[..., :3]
    alb[y:y + h, x:x + w, 3] = col[..., 3]
    if bn is not None:
        nrt[y:y + h, x:x + w, :3] = bn[..., :3] * 2 - 1
    if rt is not None:
        nrt[y:y + h, x:x + w, 3] = rt[..., 0]
        nrt_rough[y:y + h, x:x + w] = rt[..., 0]
        nrt_trans[y:y + h, x:x + w] = rt[..., 1]

nrt_rough = np.full((A, A), 0.6, np.float32)
nrt_trans = np.zeros((A, A), np.float32)

setup_render()
mat_emit = emit_material('emit')
SAMP = 8 if QUICK else 24
sprays = {}
for i, kind in enumerate(['dense', 'slender', 'sparse', 'young', 'dead']):
    rng = random.Random(100 + i)
    g = build_spray(kind, rng)
    log('spray', kind, len(g.f), 'needle quads')
    r = render_geo(g, 'spray_' + kind, 2.0, 1.0, (1.0, 0.0), 1024, 512, SAMP, mat_emit)
    r['col'][..., 3] = r['col'][..., 3]
    put(kind, r['col'], r['bn'], r['rt'])
g = build_tip(random.Random(7))
r = render_geo(g, 'tip', 1.0, 1.0, (0.5, 0.0), 512, 512, SAMP, mat_emit)
put('tip', r['col'], r['bn'], r['rt'])
bc, bnrm, brough = render_bark()
x, y, w, h = CELLS['bark']
alb[y:y + h, x:x + w, :3] = bc
alb[y:y + h, x:x + w, 3] = 1.0
nrt[y:y + h, x:x + w, :3] = bnrm
nrt_rough[y:y + h, x:x + w] = brough
nrt_trans[y:y + h, x:x + w] = 0.0
log('sprays and bark done')

# ---------------------------------------------------------------- trees: skeletons
TREES = {
    'tall': dict(H=22.0, cb=1.6, Lmax=3.3, sp=0.52, per=6, elev_bot=-18, elev_top=28, droop=22, tipup=14,
                 gap=0.04, spray='dense', r0=0.30, prof=0.92, seed=11, flag=0.0, dead=0.25),
    'slender': dict(H=20.0, cb=3.2, Lmax=1.75, sp=0.44, per=5, elev_bot=-30, elev_top=10, droop=26, tipup=8,
                    gap=0.06, spray='slender', r0=0.24, prof=0.8, seed=12, flag=0.0, dead=0.35),
    'worn': dict(H=15.5, cb=1.4, Lmax=2.6, sp=0.5, per=7, elev_bot=-14, elev_top=22, droop=18, tipup=10,
                 gap=0.1, spray='sparse', r0=0.27, prof=1.0, seed=13, flag=0.75, dead=0.5),
    'young': dict(H=4.6, cb=0.15, Lmax=1.25, sp=0.33, per=5, elev_bot=-4, elev_top=40, droop=10, tipup=16,
                  gap=0.0, spray='young', r0=0.07, prof=0.95, seed=14, flag=0.0, dead=0.0),
}
TREE_ORDER = ['tall', 'slender', 'worn', 'young']

def trunk_center(T, y):
    if T.get('flag'):
        t = max(0.0, y / T['H'] - 0.6) / 0.4
        return Vector((0.9 * t * t, 0, y))     # wind worn top leans off the wind (+x)
    return Vector((0, 0, y))

def trunk_radius(T, y):
    return max(0.02, T['r0'] * (1 - y / T['H']) ** 0.9 + 0.015)

def skeleton(T):
    rng = random.Random(T['seed'])
    H, cb = T['H'], T['cb']
    br = []
    y = cb
    wi = 0
    while y < H - 0.45:
        t = (y - cb) / (H - cb)
        L = T['Lmax'] * (1 - t) ** T['prof'] * min(1.0, 0.75 + t * 4) + 0.18
        n = max(3, T['per'] + rng.randint(-1, 1))
        ph = rng.random() * 2 * math.pi
        gp = T['gap'] * (1.0 if 0.1 < t < 0.85 else 0.4)
        for i in range(n):
            az = ph + 2 * math.pi * i / n + rng.uniform(-0.35, 0.35)
            if rng.random() < gp:
                continue
            Li = L * rng.uniform(0.78, 1.1)
            if T['flag']:
                Li *= 0.5 + 0.5 * (0.5 + 0.5 * math.cos(az))  # longer on the lee side (+x)
            dead = rng.random() < 0.35 * T['dead'] * max(0, 0.25 - t) / 0.25
            br.append(dict(y=y, az=az, L=Li, t=t, whorl=wi, dead=dead, rnd=rng.random()))
        # inter whorl branchlets
        if T['per'] >= 5 and t < 0.9:
            for i in range(2):
                az = rng.random() * 2 * math.pi
                br.append(dict(y=y + T['sp'] * 0.5, az=az, L=L * 0.45, t=t, whorl=wi, dead=False, inter=True, rnd=rng.random()))
        y += T['sp'] * rng.uniform(0.85, 1.15) * (0.75 + 0.5 * t if T is TREES['young'] else 1.0)
        wi += 1
    return br

def branch_curve(T, b, n):
    """Points along a branch from the trunk surface: up at first in the top, drooping below, tips turned up."""
    t = b['t']
    e0 = math.radians(T['elev_bot'] + (T['elev_top'] - T['elev_bot']) * t ** 0.8)
    droop = math.radians(T['droop'] * (1 - t)) * (0.7 + 0.6 * b['rnd'])
    tipup = math.radians(T['tipup']) * (1.3 - 0.6 * ((b['rnd'] * 3.7) % 1.0))
    c = trunk_center(T, b['y'])
    hor = Vector((math.cos(b['az']), math.sin(b['az']), 0))
    p = c + hor * trunk_radius(T, b['y'])
    pts = [p.copy()]
    steps = 12
    acc = []
    for i in range(steps):
        s = (i + 0.5) / steps
        e = e0 - droop * math.sin(s * math.pi * 0.8) * 1.4 + tipup * s ** 3
        d = hor * math.cos(e) + Vector((0, 0, math.sin(e)))
        p = p + d * (b['L'] / steps)
        acc.append(p.copy())
    pts += acc
    # resample to n segments
    out = []
    for k in range(n + 1):
        f = k / n * steps
        i = min(steps - 1, int(f))
        out.append(pts[i].lerp(pts[i + 1], f - i))
    return out

def crown_radius(T, y):
    t = (y - T['cb']) / (T['H'] - T['cb'])
    return max(0.35, T['Lmax'] * (1 - max(0, min(1, t))) ** T['prof'] * 0.95 + 0.3)

def bent(T, p, face_n, k=0.25):
    c = trunk_center(T, p.z)
    rad = Vector((p.x - c.x, p.y - c.y, 0))
    R = crown_radius(T, p.z)
    o = rad / R
    n = Vector((o.x, o.y, 0.55 + 0.25 * (p.z / T['H'])))
    if n.length < 1e-4:
        n = Vector((0, 0, 1))
    n = n.normalized().lerp(face_n if face_n.z >= 0 else -face_n, k)
    return n.normalized()

def ao_at(T, p):
    c = trunk_center(T, p.z)
    d = Vector((p.x - c.x, p.y - c.y, 0)).length / crown_radius(T, p.z)
    tz = max(0, min(1, p.z / T['H']))
    return max(0.0, min(1.0, (0.18 + 0.82 * min(1, d) ** 1.2) * (0.72 + 0.28 * tz)))

# ---------------------------------------------------------------- card strips (shared by source and game levels)
class Out:
    """Triangle mesh in Blender axes with per vertex normal, uv (atlas, 0..1 top left), uv2, colour."""
    def __init__(s):
        s.v, s.n, s.uv, s.uv2, s.c, s.tri = [], [], [], [], [], []
    def vert(s, p, n, uv, uv2, c):
        s.v.append(tuple(p)); s.n.append(tuple(n)); s.uv.append(tuple(uv)); s.uv2.append(tuple(uv2)); s.c.append(tuple(c))
        return len(s.v) - 1

def cell_uv(cell, fx, fy):
    x, y, w, h = CELLS[cell]
    return ((x + fx * w) / A, (y + fy * h) / A)

def strip(o, T, pts, side_fn, halfw, cell, roll_flip=False, u0=0.0, u1=1.0, wind_base=0.0, darken=1.0):
    """Quad strip along pts; texture x (base->tip) along the branch, texture y across."""
    n = len(pts) - 1
    rows = []
    for k, p in enumerate(pts):
        s = k / n
        tng = (pts[min(n, k + 1)] - pts[max(0, k - 1)]).normalized()
        side = side_fn(tng)
        w = halfw * (0.55 + 0.45 * math.sin(min(1, s * 1.6 + 0.15) * math.pi * 0.5))
        face = tng.cross(side).normalized()
        fx = u0 + (u1 - u0) * s
        row = []
        for j, sgn in enumerate((-1, 1)):
            q = p + side * (w * sgn)
            nn = bent(T, q, face)
            fy = 0.5 + 0.47 * sgn * (-1 if roll_flip else 1)
            ao = ao_at(T, q) * darken
            wind = min(1.0, wind_base + 0.8 * s)
            row.append(o.vert(q, nn, cell_uv(cell, fx, fy), (0, 0), (ao, wind, 0, 1)))
        rows.append(row)
    for k in range(n):
        a, b = rows[k]; c, d = rows[k + 1]
        o.tri += [(a, b, d), (a, d, c)]

def branch_cards(o, T, b, nseg, cards, wscale=1.0, cell=None):
    pts = branch_curve(T, b, nseg)
    cell = cell or ('dead' if b.get('dead') else T['spray'])
    # cards start a little out from the trunk: inner part of spruce branches is bare
    start = 0.12 if not b.get('inter') else 0.0
    if start:
        a = pts[0].lerp(pts[-1], start)
        pts = [a] + [p for p in pts[1:]]
    hw = b['L'] * 0.33 * wscale
    up = Vector((0, 0, 1))
    def flat(tng, r=0.0):
        s = tng.cross(up)
        if s.length < 1e-4:
            s = Vector((1, 0, 0))
        s.normalize()
        if r:
            s = Matrix.Rotation(r, 3, tng) @ s
        return s
    r2 = (b['rnd'] * 7.31) % 1.0
    rolls = [b['rnd'] * 0.5 - 0.25, math.radians(60 + 24 * r2), math.radians(-35), math.radians(30)][:cards]
    if b.get('dead'):
        rolls = rolls[:1]
        hw *= 0.45
    for i, r in enumerate(rolls):
        strip(o, T, pts, lambda tng, r=r: flat(tng, r), hw * (1.0 if i == 0 else 0.85), cell,
              roll_flip=(i % 2 == 1), wind_base=0.1, darken=1.0 if i == 0 else 0.9)

def trunk_mesh(o, T, sides, rings, top=None):
    H = T['H'] if top is None else top
    circ_tiles = 1.0
    for k in range(rings + 1):
        y = H * k / rings
        c = trunk_center(T, y)
        r = trunk_radius(T, y)
        for j in range(sides + 1):
            a = 2 * math.pi * j / sides
            d = Vector((math.cos(a), math.sin(a), 0))
            p = c + d * r
            u = circ_tiles * j / sides * max(1, round(2 * math.pi * T['r0'] / 0.6))
            v = y / 0.6
            o.vert(p, d, cell_uv('bark', 0.5, 0.5), (u, v), (min(1.0, 0.35 + 0.65 * y / H) * (0.6 if y > T['cb'] else 1.0), 0.0, 1.0, 1))
    base = len(o.v) - (rings + 1) * (sides + 1)
    for k in range(rings):
        for j in range(sides):
            a = base + k * (sides + 1) + j
            b = a + 1
            c = a + sides + 1
            d = c + 1
            o.tri += [(a, c, d), (a, d, b)]

def leader(o, T, scale=1.0, crossed=2):
    top = T['H'] + 0.15
    ln = min(1.6, T['H'] * 0.12) * scale
    c = trunk_center(T, T['H'] - ln)
    for i in range(crossed):
        ang = math.pi * i / crossed + 0.3
        side = Vector((math.cos(ang), math.sin(ang), 0))
        base = c
        tipp = trunk_center(T, top)
        hw = ln * 0.5
        rows = []
        for k, (p, fx) in enumerate(((base, 0.0), (tipp, 1.0))):
            row = []
            for sgn in (-1, 1):
                q = p + side * hw * sgn
                n = Vector((side.x * sgn * 0.6, side.y * sgn * 0.6, 0.8)).normalized()
                row.append(o.vert(q, n, cell_uv('tip', fx, 0.5 + 0.48 * sgn), (0, 0), (0.95, 0.8, 0, 1)))
            rows.append(row)
        a, b = rows[0]; cc, d = rows[1]
        o.tri += [(a, b, d), (a, d, cc)]

def build_level(T, br, level):
    o = Out()
    if level == 'source':
        trunk_mesh(o, T, 12, 24, top=T['H'] * 0.86)
        for b in br:
            branch_cards(o, T, b, 6, 4 if not b.get('inter') else 2)
        leader(o, T, 1.0, 3)
        return o
    cfg = dict(near=dict(sides=7, rings=6, nseg=2, cards=2, keep=5, stride=1, ws=1.1, inter=False),
               mid=dict(sides=4, rings=1, nseg=1, cards=2, keep=4, stride=2, ws=1.4, inter=False),
               phone=dict(sides=4, rings=1, nseg=1, cards=2, keep=3, stride=3, ws=1.6, inter=False))[level]
    if level == 'mid' and T['H'] > 18:
        cfg['keep'] = 3
    if level == 'phone' and T['H'] < 18:
        cfg['stride'] = 2
    if T is TREES['worn'] and level == 'near':
        cfg = dict(cfg)
        cfg['keep'] += 1
    if T is TREES['young']:
        cfg = dict(cfg)
        cfg['keep'] += 1
        cfg['sides'] = min(cfg['sides'], 5)
        if level == 'near':
            cfg['nseg'] = 3
            cfg['cards'] = 3
    if level == 'near':
        trunk_mesh(o, T, cfg['sides'], cfg['rings'], top=T['H'] * 0.9)
    else:
        # mid and phone: the impostor's two crossed cards (trunk included) as the core, cards around it
        impostor_level(T, TREE_ORDER.index([k for k, v in TREES.items() if v is T][0]) * 2, o, shrink=0.9)
    whorls = sorted(set(b['whorl'] for b in br))
    for wi in whorls[::cfg['stride']]:
        ws = [b for b in br if b['whorl'] == wi and not b.get('inter')]
        ws.sort(key=lambda b: -b['L'])
        keep = ws[:cfg['keep']]
        if len(ws) > cfg['keep'] and cfg['stride'] > 1:
            # spread round the trunk rather than the longest
            ws.sort(key=lambda b: b['az'] % (2 * math.pi))
            st = len(ws) / cfg['keep']
            keep = [ws[int(i * st)] for i in range(cfg['keep'])]
        for b in keep:
            bb = dict(b)
            if cfg['stride'] > 1:
                bb['L'] = b['L'] * 1.08
            branch_cards(o, T, bb, cfg['nseg'], cfg['cards'], wscale=cfg['ws'])
    leader(o, T, 1.0, 2 if level == 'near' else 1)
    return o

def impostor_level(T, k0, o=None, shrink=1.0):
    """Two crossed cards with the two side views of the source tree."""
    o = o or Out()
    fh, fw = IMP_FRAME[id(T)]
    for i, ang in enumerate((0.0, math.pi / 2)):
        side = Vector((math.cos(ang), math.sin(ang), 0))
        cell = 'imp%d' % (k0 + i)
        rows = []
        for fy, z in ((1.0, -0.1), (0.0, fh - 0.1)):
            row = []
            for fx, sgn in ((0.0, -1), (1.0, 1)):
                q = side * (fw * 0.5 * sgn * shrink) + Vector((0, 0, z))
                n = Vector((side.x * sgn * 0.6, side.y * sgn * 0.6, 0.8 + 0.3 * z / fh)).normalized()
                row.append(o.vert(q, n, cell_uv(cell, fx, fy), (0, fw * 0.5 * shrink), (0.9, 0.25 * z / fh, 0, 0)))
            rows.append(row)
        a, b = rows[0]; c, d = rows[1]
        o.tri += [(a, b, d), (a, d, c)]
    return o

# ---------------------------------------------------------------- the atlas as a linear image for the source renders
def straight_dilate(img_rgb, alpha, iters=24):
    """Push colour out from covered pixels so mips and filtering never pull in black."""
    rgb = img_rgb.copy()
    w = (alpha > 0.02).astype(np.float32)
    acc = rgb * w[..., None]
    for _ in range(iters):
        if w.min() > 0:
            break
        s = np.zeros_like(acc); sw = np.zeros_like(w)
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, -1), (1, -1), (-1, 1)):
            s += np.roll(np.roll(acc, dy, 0), dx, 1)
            sw += np.roll(np.roll(w, dy, 0), dx, 1)
        fill = (w == 0) & (sw > 0)
        acc[fill] = s[fill] / sw[fill][:, None]
        w[fill] = 1.0
    acc[w == 0] = np.array(NEEDLE_MID)
    return acc

def make_bpy_image(name, arr):
    h, w = arr.shape[:2]
    img = bpy.data.images.new(name, w, h, alpha=True, float_buffer=True)
    img.colorspace_settings.name = 'Non-Color'
    img.pixels.foreach_set(arr[::-1].astype(np.float32).ravel())
    img.pack()
    return img

def card_material(img, bark_img):
    m = bpy.data.materials.new('cards_src')
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    N = nt.nodes.new; L = nt.links.new
    out = N('ShaderNodeOutputMaterial')
    uvn = N('ShaderNodeUVMap'); uvn.uv_map = 'UVMap'
    tex = N('ShaderNodeTexImage'); tex.image = img; tex.interpolation = 'Linear'; tex.extension = 'EXTEND'
    L(uvn.outputs[0], tex.inputs[0])
    ao = N('ShaderNodeAttribute'); ao.attribute_name = 'vc'
    sao = N('ShaderNodeSeparateColor'); L(ao.outputs['Color'], sao.inputs[0])
    bark = N('ShaderNodeAttribute'); bark.attribute_name = 'uv2'
    btex = N('ShaderNodeTexImage'); btex.image = bark_img; btex.extension = 'REPEAT'
    L(bark.outputs['Vector'], btex.inputs[0])
    mixb = N('ShaderNodeMix'); mixb.data_type = 'RGBA'
    L(sao.outputs[2], mixb.inputs['Factor'])
    L(tex.outputs['Color'], mixb.inputs['A']); L(btex.outputs['Color'], mixb.inputs['B'])
    mul = N('ShaderNodeMix'); mul.data_type = 'RGBA'; mul.blend_type = 'MULTIPLY'; mul.inputs['Factor'].default_value = 1.0
    L(mixb.outputs[2], mul.inputs['A'])
    # ao (r) -> darker inner crown: 0.45 .. 1
    aom = N('ShaderNodeMapRange'); L(sao.outputs[0], aom.inputs[0])
    # lighter than the game's inner darkening: the impostor is lit flatter than the near cards
    aom.inputs[3].default_value = 0.64; aom.inputs[4].default_value = 1.0
    cmb = N('ShaderNodeCombineColor')
    for i in range(3): L(aom.outputs[0], cmb.inputs[i])
    L(cmb.outputs[0], mul.inputs['B'])
    em = N('ShaderNodeEmission'); L(mul.outputs[2], em.inputs['Color'])
    tr = N('ShaderNodeBsdfTransparent')
    cut = N('ShaderNodeMath'); cut.operation = 'GREATER_THAN'; cut.inputs[1].default_value = 0.5
    L(tex.outputs['Alpha'], cut.inputs[0])
    alpha = N('ShaderNodeMath'); alpha.operation = 'MAXIMUM'
    L(cut.outputs[0], alpha.inputs[0]); L(sao.outputs[2], alpha.inputs[1])
    mix = N('ShaderNodeMixShader')
    L(alpha.outputs[0], mix.inputs[0]); L(tr.outputs[0], mix.inputs[1]); L(em.outputs[0], mix.inputs[2])
    L(mix.outputs[0], out.inputs['Surface'])
    return m

def out_to_object(o, name, mat):
    faces = o.tri
    me = bpy.data.meshes.new(name)
    me.from_pydata(o.v, [], faces)
    me.update()
    uvl = me.uv_layers.new(name='UVMap')
    loops = [o.uv[vi] for f in faces for vi in f]
    uvl.data.foreach_set('uv', np.array([(u, 1 - v) for u, v in loops], np.float32).ravel())
    at = me.attributes.new('vc', 'FLOAT_COLOR', 'POINT')
    at.data.foreach_set('color', np.array(o.c, np.float32).ravel())
    at2 = me.attributes.new('uv2', 'FLOAT_VECTOR', 'POINT')
    at2.data.foreach_set('vector', np.array([(u, v, 0) for u, v in o.uv2], np.float32).ravel())
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    me.materials.append(mat)
    return ob

# albedo so far, dilated, for the source trees
alb_d = alb.copy()
alb_d[..., :3] = straight_dilate(alb[..., :3], alb[..., 3])
atlas_img = make_bpy_image('atlas_lin', alb_d)
xb, yb, wb, hb = CELLS['bark']
bark_img = make_bpy_image('bark_lin', np.concatenate([alb_d[yb:yb + hb, xb:xb + wb, :3], np.ones((hb, wb, 1), np.float32)], -1))
cmat = card_material(atlas_img, bark_img)

IMP_FRAME, IMP_CX = {}, {}
levels = {}
clear_scene()
for ti, name in enumerate(TREE_ORDER):
    T = TREES[name]
    br = skeleton(T)
    src = build_level(T, br, 'source')
    log(name, 'branches', len(br), 'source tris', len(src.tri))
    ob = out_to_object(src, 'src_' + name, cmat)
    ob.location.x = ti * 12.0
    # impostor views: orthographic from the side, cell 1:2
    xs = [v[0] for v in src.v]; ys = [v[1] for v in src.v]
    rad = max(max(abs(min(xs)), abs(max(xs))), max(abs(min(ys)), abs(max(ys))))
    fh = max(T['H'] + 0.4, rad * 2 * 2 * 1.02)
    IMP_FRAME[id(T)] = (fh, fh * 0.5)
    IMP_CX[id(T)] = [0.0, 0.0]
    # hide the others
    for other in bpy.data.objects:
        if other.name.startswith('src_'):
            other.hide_render = other is not ob
    for i, ang in enumerate((0.0, math.pi / 2)):
        # camera looks along the card normal; card i spans 'side' = (cos ang, sin ang)
        side = Vector((math.cos(ang), math.sin(ang), 0))
        look = Vector((0, 0, 1)).cross(side)  # horizontal, perpendicular to side
        cam_pos = Vector((ob.location.x, 0, 0)) - look * 40 + Vector((0, 0, fh * 0.5 - 0.1))
        rot = look.to_track_quat('-Z', 'Y').to_euler()
        camera_ortho(cam_pos, rot, fh)
        im = render('imp_%s_%d' % (name, i), 512, 1024, SAMP * 2)
        im = unpremul(down2(im))
        # albedo is linear already (emission of atlas linear * ao)
        x, y, w, h = CELLS['imp%d' % (ti * 2 + i)]
        im[..., :3] *= np.array([0.94, 1.0, 1.07], np.float32)   # a touch cooler, to meet the near cards
        alb[y:y + h, x:x + w, :3] = im[..., :3]
        alb[y:y + h, x:x + w, 3] = im[..., 3]
        nrt[y:y + h, x:x + w, :3] = (0, 0, 1)
        nrt_rough[y:y + h, x:x + w] = 0.7
        nrt_trans[y:y + h, x:x + w] = 0.6
    levels[name] = {lv: build_level(T, br, lv) for lv in ('near', 'mid', 'phone')}
    levels[name]['far'] = impostor_level(T, ti * 2)
    for lv, o in levels[name].items():
        log('  ', name, lv, len(o.tri), 'tris')
for other in bpy.data.objects:
    other.hide_render = False

# ---------------------------------------------------------------- write textures
def save_png(path, arr, size=None):
    h, w = arr.shape[:2]
    if size and size != w:
        f = w // size
        arr = arr.reshape(size, f, size, f, arr.shape[2]).mean(axis=(1, 3))
        h = w = size
    img = bpy.data.images.new('save', w, h, alpha=True, float_buffer=False)
    img.colorspace_settings.name = 'Non-Color'
    img.pixels.foreach_set(np.clip(arr[::-1], 0, 1).astype(np.float32).ravel())
    img.filepath_raw = path
    img.file_format = 'PNG'
    img.save()
    bpy.data.images.remove(img)

rgb = straight_dilate(alb[..., :3], alb[..., 3], iters=40)
alb_out = np.concatenate([lin_to_srgb(rgb), alb[..., 3:4]], -1)
# coverage kept for mips: the shader also loosens the scissor with distance
n = nrt[..., :3]
n = n / np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-5)
nrt_out = np.stack([n[..., 0] * 0.5 + 0.5, n[..., 1] * 0.5 + 0.5, nrt_rough, nrt_trans], -1)
# dilate the data too where no coverage (except bark which is opaque)
for ch in range(4):
    pass
cov = alb[..., 3]
data = straight_dilate(nrt_out[..., :3], cov, iters=40)
nrt_out = np.concatenate([data, straight_dilate(np.repeat(nrt_out[..., 3:4], 3, -1), cov, iters=40)[..., :1]], -1)
for sz, suf in ((2048, ''), (1024, '_1k')):
    save_png(os.path.join(FLORA, 'pines_albedo%s.png' % suf), alb_out, sz)
    save_png(os.path.join(FLORA, 'pines_nrt%s.png' % suf), nrt_out, sz)
log('textures written')

# ---------------------------------------------------------------- meshes (Godot axes: x, z, -y)
def to_godot(o):
    def g(v):
        return [round(v[0], 4), round(v[2], 4), round(-v[1], 4)]
    return dict(
        pos=[c for v in o.v for c in g(v)],
        nrm=[c for v in o.n for c in g(v)],
        uv=[round(c, 5) for t in o.uv for c in t],
        uv2=[round(c, 4) for t in o.uv2 for c in t],
        col=[round(c, 3) for t in o.c for c in t],
        idx=[i for t in o.tri for i in (t[0], t[2], t[1])],   # Godot winds clockwise
        tris=len(o.tri))
outj = {'trees': {}}
for name in TREE_ORDER:
    T = TREES[name]
    outj['trees'][name] = {lv: to_godot(o) for lv, o in levels[name].items()}
    outj['trees'][name]['height'] = T['H']
with open(os.path.join(SRC, 'pines_meshes.json'), 'w') as f:
    json.dump(outj, f)
summary = {n: {lv: levels[n][lv].tri.__len__() for lv in levels[n]} for n in TREE_ORDER}
log('tris', json.dumps(summary))

# a preview of the atlas for eyes
save_png(os.path.join(TMP, 'atlas_preview.png'), np.concatenate([lin_to_srgb(alb[..., :3]) * alb[..., 3:4] + 0.5 * (1 - alb[..., 3:4]), np.ones_like(alb[..., :1])], -1), 1024)
if not QUICK:
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(SRC, 'pines_source.blend'), compress=True)
log('done')
