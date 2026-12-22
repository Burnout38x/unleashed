# Rock kit meshes for Unleashed: tunnel wall panels, ceiling panel, mine mouth, boulders, outcrops,
# and the mine mouth's timber texture (rendered from displaced wood geometry).
#   tools/one_at_a_time.sh <Blender> -b --factory-startup -P art_src/props/rocks/build_rocks.py -- <rocks dir> <src dir> <slate dir>
# Writes <src>/rocks_meshes.json (Godot axes; make_res.gd turns it into .res) and the mouth atlas
# <rocks>/mouth_{albedo,normal,orm}(_1k).png: left half timber (tiles in its rect), right half slate.
# Vertex colour: r = occlusion, g = wetness, b = texture mode (0 atlas uv, 0.5 tile in rect by UV2,
# 1 triplanar in rect, object space).
import bpy, bmesh, math, random, json, os, sys
import numpy as np
from mathutils import Vector, Matrix, noise
from mathutils.bvhtree import BVHTree

argv = sys.argv[sys.argv.index('--') + 1:]
ROCKS, SRC, SLATE = argv[0], argv[1], argv[2]
TMP = os.path.join(SRC, '_rocks_tmp'); os.makedirs(TMP, exist_ok=True)
TILE = 6.0          # panels: the slate tile spans 6 m (beds about 0.5 m), joins stay seamless
OUT = {}

def clear():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)

# ------------------------------------------------------------------ helpers
def ao_bake(verts, normals, tris, extra=None, rays=14, dist=1.5, ground=None):
    """Hemisphere occlusion per vertex by ray casting against the mesh (and optional extra tris)."""
    V = [Vector(v) for v in verts]
    allv = list(V); allt = list(tris)
    if extra:
        off = len(allv); allv += [Vector(v) for v in extra[0]]; allt += [tuple(i + off for i in t) for t in extra[1]]
    bvh = BVHTree.FromPolygons(allv, allt)
    r = random.Random(5)
    dirs = []
    for k in range(rays):
        a = r.uniform(0, 2 * math.pi); z = r.uniform(0.15, 1.0)
        s = math.sqrt(1 - z * z); dirs.append(Vector((s * math.cos(a), s * math.sin(a), z)))
    out = []
    for p, n in zip(V, normals):
        n = Vector(n).normalized()
        q = n.to_track_quat('Z', 'Y')
        hit = 0
        for d in dirs:
            w = q @ d
            loc, nn, i, dd = bvh.ray_cast(p + n * 0.02, w, dist)
            if loc is not None:
                hit += 1
            elif ground is not None and w.z < 0 and (p.z - ground) / max(1e-3, -w.z) < dist:
                hit += 1
        out.append(1.0 - 0.8 * hit / rays)
    return out

def smooth_normals(verts, tris):
    acc = [Vector((0, 0, 0)) for _ in verts]
    for a, b, c in tris:
        n = (Vector(verts[b]) - Vector(verts[a])).cross(Vector(verts[c]) - Vector(verts[a]))
        for i in (a, b, c):
            acc[i] += n
    return [tuple(n.normalized()) if n.length > 0 else (0, 0, 1) for n in acc]

def godot(name, verts, tris, uv, uv2, col, normals=None):
    normals = normals or smooth_normals(verts, tris)
    g = lambda v: [round(v[0], 4), round(v[2], 4), round(-v[1], 4)]
    OUT[name] = dict(pos=[c for v in verts for c in g(v)], nrm=[c for v in normals for c in g(v)],
                     uv=[round(c, 5) for t in uv for c in t], uv2=[round(c, 4) for t in uv2 for c in t],
                     col=[round(c, 3) for t in col for c in t], idx=[i for t in tris for i in (t[0], t[2], t[1])],
                     tris=len(tris))
    print('mesh', name, len(tris), flush=True)

def fbm(p, oct=4, seed=0):
    s = 0.0; a = 1.0; f = 1.0
    for _ in range(oct):
        s += a * noise.noise(Vector(p) * f + Vector((seed * 7.1, seed * 3.3, seed * 1.7)))
        a *= 0.5; f *= 2.1
    return s

# ------------------------------------------------------------------ wall and ceiling panels
L, H = 6.0, 6.0
def end_profile(z):
    """Depth (m into the rock) shared by every panel end: the joints match in any order."""
    return 0.32 + 0.12 * math.sin(z * 1.9 + 0.4) + 0.06 * math.sin(z * 4.3 + 1.1)

def wall_depth(x, z, seed):
    r = random.Random(seed)
    # beds 0.45..1.1 m thick, each standing out by its own amount, broken into blocks
    beds = []; zz = 0.0
    while zz < H + 1:
        t = r.uniform(0.45, 1.1); beds.append((zz, t, r.uniform(0, 1), [r.uniform(0, L) for _ in range(r.randint(1, 3))], r.uniform(-0.15, 0.15)))
        zz += t
    zw = z + 0.12 * math.sin(x * 0.9 + seed) + 0.06 * fbm((x * 0.5, seed, 0), 2)
    for (z0, t, out, cuts, sl) in beds:
        if z0 <= zw < z0 + t:
            f = (zw - z0) / t
            blk = sum(1 for c in cuts if x + sl * f * 3 > c)
            bo = random.Random(seed * 100 + int(z0 * 10) * 7 + blk).uniform(-0.12, 0.12)
            lip = min(1.0, (1 - f) / 0.25) ** 0.6         # the top of a bed breaks back
            d = 0.12 + 0.38 * (1 - out) - bo
            d = d + (1 - lip) * 0.14
            d += 0.04 * fbm((x * 1.3, z * 1.3, seed), 3)
            return max(0.0, min(0.6, d))
    return 0.3

def panel(seed, cols, rows, name):
    verts, uv, uv2, col, tris = [], [], [], [], []
    for j in range(rows + 1):
        z = H * j / rows
        for i in range(cols + 1):
            x = L * i / cols
            de = min(x, L - x)
            w = max(0.0, min(1.0, (de - 0.3) / 0.8)); w = w * w * (3 - 2 * w)
            d = end_profile(z) * (1 - w) + wall_depth(x, z, seed) * w
            if j == 0: d = 0.15
            if j == rows: d = 0.45
            if j == 1 and rows > 10: d = 0.5 * d + 0.5 * 0.15
            verts.append((x, d, z)); uv.append((0, 0)); uv2.append((x / TILE, z / TILE))
    for j in range(rows):
        for i in range(cols):
            a = j * (cols + 1) + i; b = a + 1; c = a + cols + 1; dd = c + 1
            tris += [(a, b, dd), (a, dd, c)]
    nr = smooth_normals(verts, tris)
    # occlusion: recesses darker (ray cast against the panel and the floor)
    ao = ao_bake(verts, nr, tris, rays=10, dist=1.2)
    for k, v in enumerate(verts):
        wet = max(0.0, 0.5 + 0.8 * fbm((v[0] * 0.35, seed, v[2] * 0.08), 2)) * (1 - v[2] / H) * 0.8
        col.append((ao[k], min(1.0, wet), 0.5, 1.0))
    # the road side normal points to -y in Blender (y goes into the rock)
    godot(name, verts, tris, uv, uv2, col, nr)

def ceiling(seed, cols, rows, name):
    W2 = 6.45
    verts, uv, uv2, col, tris = [], [], [], [], []
    for j in range(rows + 1):
        y = -W2 + 2 * W2 * j / rows
        for i in range(cols + 1):
            x = L * i / cols
            edge = min(W2 - abs(y), 9) / 1.2
            w = max(0.0, min(1.0, edge)); w = w * w * (3 - 2 * w)
            de = min(x, L - x); we = max(0.0, min(1.0, (de - 0.3) / 0.8)); we = we * we * (3 - 2 * we)
            up_end = 0.25 + 0.1 * math.sin(y * 1.3)
            up_mid = 0.22 + 0.16 * fbm((x * 0.35, y * 0.25, seed), 3) + 0.05 * fbm((x * 1.1, y * 1.1, seed + 1), 2)
            up = (up_end * (1 - we) + up_mid * we) * w
            if j in (0, rows): up = 0.0
            ca, sa = math.cos(0.6), math.sin(0.6)       # beds turned off the road's line on the roof
            verts.append((x, y, H + up)); uv.append((0, 0)); uv2.append(((x * ca - y * sa) / TILE, (x * sa + y * ca) / TILE))
    for j in range(rows):
        for i in range(cols):
            a = j * (cols + 1) + i; b = a + 1; c = a + cols + 1; dd = c + 1
            tris += [(a, dd, b), (a, c, dd)]       # faces down
    nr = smooth_normals(verts, tris)
    ao = ao_bake(verts, nr, tris, rays=10, dist=1.2)
    for k, v in enumerate(verts):
        col.append((ao[k] * 0.85, 0.2, 0.5, 1.0))
    godot(name, verts, tris, uv, uv2, col, nr)

WOOD_ONLY = '--wood-only' in argv
for k in range(0 if WOOD_ONLY else 3):
    panel(100 + k, 24, 30, 'wall_%d_near' % (k + 1))
    panel(100 + k, 6, 8, 'wall_%d_phone' % (k + 1))
if not WOOD_ONLY:
    ceiling(200, 24, 26, 'ceiling_near')
    ceiling(200, 6, 8, 'ceiling_phone')

# ------------------------------------------------------------------ boulders and outcrops
def rock_object(seed, size, kind):
    r = random.Random(seed)
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=5, radius=1.0)
    ob = bpy.context.active_object
    me = ob.data
    if kind == 'boulder':
        sx, sy, sz = r.uniform(0.85, 1.2), r.uniform(0.7, 1.0), r.uniform(0.6, 0.9)
        planes = [(Vector((r.uniform(-1, 1), r.uniform(-1, 1), r.uniform(-0.6, 1))).normalized(), r.uniform(0.45, 0.75)) for _ in range(10)]
        dip = Vector((r.uniform(-0.3, 0.3), r.uniform(-0.3, 0.3), 1)).normalized()
        step = 0.22
    else:
        sx, sy, sz = 1.0, 0.55, 0.5
        planes = [(Vector((r.uniform(-1, 1), r.uniform(-1, 1), r.uniform(-0.2, 1))).normalized(), r.uniform(0.6, 0.9)) for _ in range(9)]
        dip = Vector((0.35, 0.0, 1)).normalized()
        step = 0.12
    for v in me.vertices:
        p = Vector((v.co.x * sx, v.co.y * sy, v.co.z * sz))
        p *= 1 + 0.22 * fbm(p * 1.1, 3, seed)
        for n, d in planes:                       # fracture faces: flat, sharp
            e = p.dot(n) - d
            if e > 0: p -= n * e
        t = p.dot(dip)                            # bedding: small ledges along the dip
        q = math.floor(t / step) * step
        frac = (t - q) / step
        p -= dip * (frac - 0.5) * step * 0.35 * (1 if kind == 'outcrop' else 0.15)
        p += Vector((0, 0, 0)) + p.normalized() * 0.03 * fbm(p * 5, 2, seed + 3)
        v.co = p
    if kind == 'outcrop':
        # two more ledges stepping down the slope, joined by a voxel remesh
        for k in range(2):
            bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=4, radius=1.0)
            o2 = bpy.context.active_object
            for v in o2.data.vertices:
                p = Vector((v.co.x * r.uniform(0.6, 0.9), v.co.y * 0.45, v.co.z * 0.35))
                for n, d in planes[:5]:
                    e = p.dot(n) - d * 0.8
                    if e > 0: p -= n * e
                v.co = p + Vector((0.55 * (k + 1) * (1 if k % 2 == 0 else -0.7), -0.35 * (k + 1), -0.28 * (k + 1)))
            o2.select_set(True); ob.select_set(True); bpy.context.view_layer.objects.active = ob
            bpy.ops.object.join()
        m = ob.modifiers.new('rm', 'REMESH'); m.mode = 'VOXEL'; m.voxel_size = 0.035
        bpy.ops.object.modifier_apply(modifier='rm')
        for v in ob.data.vertices:
            p = v.co.copy()
            t = p.dot(dip); q = math.floor(t / step) * step
            p -= dip * ((t - q) / step - 0.5) * step * 0.4
            v.co = p + Vector((0, 0, 0.02 * fbm(p * 6, 2, seed)))
    # sink: pivot at ground level, the lowest quarter below it
    zs = [v.co.z for v in ob.data.vertices]
    zmin, zmax = min(zs), max(zs)
    sink = zmin + (zmax - zmin) * (0.28 if kind == 'boulder' else 0.35)
    for v in ob.data.vertices:
        v.co.z -= sink
    xs = [v.co.x for v in ob.data.vertices]; ys = [v.co.y for v in ob.data.vertices]
    ext = max(max(xs) - min(xs), max(ys) - min(ys))
    s = size / ext
    for v in ob.data.vertices:
        v.co *= s
    return ob

def decimated(ob, target):
    o = ob.copy(); o.data = ob.data.copy(); bpy.context.scene.collection.objects.link(o)
    n = sum(len(p.vertices) - 2 for p in o.data.polygons)
    m = o.modifiers.new('d', 'DECIMATE'); m.ratio = min(1.0, target / n)
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.modifier_apply(modifier='d')
    bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.triangulate(bm, faces=bm.faces); bm.to_mesh(o.data); bm.free()
    verts = [tuple(v.co) for v in o.data.vertices]
    tris = [tuple(p.vertices) for p in o.data.polygons]
    bpy.data.objects.remove(o, do_unlink=True)
    return verts, tris

def rock_levels(name, seed, size, kind, near):
    clear()
    ob = rock_object(seed, size, kind)
    for lv, tgt in (('near', near), ('far', 60), ('phone', 24)):
        verts, tris = decimated(ob, tgt)
        sn = smooth_normals(verts, tris)
        # split per face: half the face normal, so the fracture faces read sharp
        fv, ft, nr = [], [], []
        for t in tris:
            a, b, c = (Vector(verts[i]) for i in t)
            fn = (b - a).cross(c - a).normalized()
            for i in t:
                fv.append(verts[i]); nr.append(tuple((Vector(sn[i]) * 0.45 + fn * 0.55).normalized()))
            ft.append((len(fv) - 3, len(fv) - 2, len(fv) - 1))
        verts, tris = fv, ft
        ao = ao_bake(verts, nr, tris, rays=12, dist=size * 0.5, ground=0.0) if lv != 'phone' else [0.8] * len(verts)
        col = [(a * (0.75 + 0.25 * min(1, max(0, v[2] / (size * 0.3) + 0.5))), max(0.0, 0.3 - v[2] * 0.3), 1.0, 1.0) for a, v in zip(ao, verts)]
        godot('%s_%s' % (name, lv), verts, tris, [(0, 0)] * len(verts), [(0, 0)] * len(verts), col, nr)

for k, (sz, near) in enumerate([] if WOOD_ONLY else [(0.5, 300), (1.0, 420), (1.8, 560), (2.8, 700), (4.0, 800)]):
    rock_levels('boulder_%d' % (k + 1), 300 + k, sz, 'boulder', near)
if not WOOD_ONLY:
    rock_levels('outcrop_1', 401, 7.0, 'outcrop', 800)
    rock_levels('outcrop_2', 402, 9.0, 'outcrop', 800)

# ------------------------------------------------------------------ mine mouth
def beveled_box(x0, x1, y0, y1, z0, z1, bev, jit, seed):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector(((x0 + x1) / 2 + v.co.x * (x1 - x0), (y0 + y1) / 2 + v.co.y * (y1 - y0), (z0 + z1) / 2 + v.co.z * (z1 - z0)))
    if bev > 0.01:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bev, segments=2, profile=0.7, affect='EDGES')
    r = random.Random(seed)
    for v in bm.verts:
        v.co += Vector((r.uniform(-jit, jit), r.uniform(-jit, jit), r.uniform(-jit, jit)))
    bmesh.ops.triangulate(bm, faces=bm.faces)
    verts = [tuple(v.co) for v in bm.verts]
    tris = [tuple(v.index for v in f.verts) for f in bm.faces]
    bm.free()
    return verts, tris

def rough_stone(x0, x1, y0, y1, z0, z1, seed):
    """A rough dressed block: a rounded, lumpy body with a flat dressed face front and back."""
    r = random.Random(seed)
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=2, radius=1.0)
    c = Vector(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2))
    e = Vector(((x1 - x0) / 2, (y1 - y0) / 2, (z1 - z0) / 2))
    for v in bm.verts:
        p = v.co.copy()
        sp = lambda t, k: math.copysign(abs(t) ** k, t)                    # toward a block, corners knocked off
        p = Vector((sp(p.x, 0.35), sp(p.y, 0.45), sp(p.z, 0.45)))
        p.x = max(-0.9, min(0.9, p.x))                                    # dressed faces
        p.y = max(-0.98, min(0.98, p.y)); p.z = max(-0.97, min(0.97, p.z))
        n = fbm(p * 1.7, 2, seed)
        p *= 1 + 0.07 * n
        v.co = c + Vector((p.x * e.x, p.y * e.y, p.z * e.z)) + Vector((r.uniform(-1, 1), r.uniform(-1, 1), r.uniform(-1, 1))) * 0.01
    bmesh.ops.dissolve_limit(bm, angle_limit=0.06, verts=bm.verts, edges=bm.edges)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    verts = [tuple(v.co) for v in bm.verts]
    tris = [tuple(v.index for v in f.verts) for f in bm.faces]
    bm.free()
    return verts, tris

def mouth(level):
    verts, tris, uv, uv2, col = [], [], [], [], []
    def add(vs, ts, mode, uvfn):
        off = len(verts)
        verts.extend(vs); tris.extend([(a + off, b + off, c + off) for a, b, c in ts])
        for v in vs:
            uv.append((0, 0)); uv2.append(uvfn(v)); col.append((1.0, 0.0, mode, 1.0))
    r = random.Random(77)
    hi = level == 'near'
    # timber: lintel 5.9..6.75 across, posts just outside the wall line (inner face at 6.0)
    seg = 3 if hi else 1
    for k in range(seg):
        x0 = -7.45 + 14.9 * k / seg; x1 = -7.45 + 14.9 * (k + 1) / seg
        sag = lambda xx: -0.05 * (1 - (xx / 7.45) ** 2)
        vs, ts = beveled_box(-0.45, 0.45, x0, x1, 5.9, 6.75, 0.05 if hi else 0.001, 0.0, 1)
        vs = [(v[0], v[1], v[2] + sag(v[1])) for v in vs]
        add(vs, ts, 0.5, lambda v: ((v[0] + v[2]) / 0.6, v[1] / 1.2))
    for side in (1, -1):
        vs, ts = beveled_box(-0.4, 0.4, side * 6.0, side * 6.62, -0.3, 5.9, 0.05 if hi else 0.001, 0.01, 3 + side)
        add(vs, ts, 0.5, lambda v: ((v[0] + v[1]) / 0.6, v[2] / 1.2))
    # stone jambs from 6.62 to 7.5, rough dressed blocks in courses, and rock above the lintel
    courses = 7 if hi else 2
    zc = -0.3
    for c in range(courses):
        dz = (9.0 + 0.3) / courses * r.uniform(0.85, 1.15) if c < courses - 1 else 9.0 - zc
        for side in (1, -1):
            jog = r.uniform(-0.12, 0.12)
            y0, y1 = (6.66, 7.5) if side > 0 else (-7.5, -6.66)
            if zc > 5.9:
                continue
            if hi:
                vs, ts = rough_stone(-0.7 + jog, 0.6 + jog, y0, y1, zc, min(5.86, zc + dz - 0.05), c * 2 + side + 50)
            else:
                vs, ts = beveled_box(-0.7 + jog, 0.6 + jog, y0, y1, zc, min(5.86, zc + dz - 0.05), 0.001, 0.0, c * 2 + side)
            add(vs, ts, 1.0, lambda v: (0, 0))
        zc += dz
    # above the lintel: a course of large blocks to 9 m
    nab = 7 if hi else 2
    for k in range(nab):
        y0 = -7.5 + 15.0 * k / nab; y1 = -7.5 + 15.0 * (k + 1) / nab - 0.05
        for zz0, zz1 in ((6.8, 7.9), (7.95, 9.0)) if hi else ((6.8, 9.0),):
            a0, a1, b0 = -0.6 + r.uniform(-0.1, 0.1), 0.5 + r.uniform(-0.1, 0.1), y0 + r.uniform(0, 0.4) * (zz0 > 7)
            if hi:
                vs, ts = rough_stone(a0, a1, b0, y1, zz0, zz1, k * 7 + int(zz0) + 90)
            else:
                vs, ts = beveled_box(a0, a1, b0, y1, zz0, zz1, 0.001, 0.0, k * 7 + int(zz0))
            add(vs, ts, 1.0, lambda v: (0, 0))
    nr = smooth_normals(verts, tris)
    # flat shading for boxes reads better: use face normals per triangle via duplicated verts
    fv, ft, fuv, fuv2, fcol, fn = [], [], [], [], [], []
    for t in tris:
        a, b, c = (Vector(verts[i]) for i in t)
        n = (b - a).cross(c - a).normalized()
        base = len(fv)
        for i in t:
            fv.append(verts[i]); fuv.append(uv[i]); fuv2.append(uv2[i]); fcol.append(col[i])
            fn.append(tuple((Vector(nr[i]) * 0.35 + n * 0.65).normalized()))
        ft.append((base, base + 1, base + 2))
    if hi:
        ao = ao_bake(fv, fn, ft, rays=8, dist=1.0, ground=-0.3)
        fcol = [(a, c[1], c[2], 1.0) for a, c in zip(ao, fcol)]
    # Blender axes here: x across the portal plane's normal, y across the opening, z up -> rotate so the
    # opening runs along Godot x is not wanted: the gallery runs along x, so the mouth's plane is y-z.
    godot('mouth_' + level, fv, ft, fuv, fuv2, fcol, fn)

if not WOOD_ONLY:
    mouth('near'); mouth('phone')
    with open(os.path.join(SRC, 'rocks_meshes.json'), 'w') as f:
        json.dump(OUT, f)
print('counts', json.dumps({k: v['tris'] for k, v in OUT.items()}), flush=True)

# ------------------------------------------------------------------ timber texture (displaced grain) + mouth atlas
clear()
R = 2048
bpy.ops.mesh.primitive_grid_add(x_subdivisions=500, y_subdivisions=1000, size=1.0, location=(0, 0, 0))
ob = bpy.context.active_object
co = np.zeros(len(ob.data.vertices) * 3, np.float32); ob.data.vertices.foreach_get('co', co); co = co.reshape(-1, 3)
x = co[:, 0] + 0.5; y = co[:, 1] + 0.5               # 0..1 across (0.6 m) and along (1.2 m)
X = x * 0.6; Y = y * 1.2
def per(a, n):                                         # periodic helper waves along y (1.2 m) and x
    return a
rngn = np.random.default_rng(9)
# growth rings as wavy lines along the length (periodic in x via whole waves, in y via whole waves)
ring = np.zeros_like(X)
for k in range(8):
    kx = rngn.integers(1, 4); ky = rngn.integers(1, 3)
    ring += rngn.uniform(0.2, 0.6) * np.sin(2 * np.pi * (kx * x + ky * y) + rngn.uniform(0, 6))
phase = 2 * np.pi * (x * 22 + ring * 0.22)
grain = 0.5 + 0.5 * np.sin(phase)
# checks (drying cracks) along the grain: deep narrow grooves, a few
chk = np.zeros_like(X)
for k in range(6):
    cx = rngn.uniform(0, 1); w = rngn.uniform(0.002, 0.005); y0 = rngn.uniform(0, 1); ln = rngn.uniform(0.3, 0.9)
    dx = np.abs(x - cx - 0.01 * np.sin(2 * np.pi * (y * 2 + k))); dx = np.minimum(dx, 1 - dx)
    dy = np.mod(y - y0, 1.0)
    chk = np.maximum(chk, np.clip(1 - dx / w, 0, 1) * (dy < ln) * np.abs(np.sin(np.pi * np.clip(dy / ln, 0, 1))) ** 0.3)
fib = np.zeros_like(X)
for k in range(20):
    kx = rngn.integers(20, 120); ky = rngn.integers(0, 3)
    fib += np.sin(2 * np.pi * (kx * x + ky * y) + rngn.uniform(0, 6)) / 20
h = 0.004 * grain + 0.0015 * fib - 0.012 * chk
co[:, 2] = h / 0.6
co[:, 0] *= 0.5                                   # the render frames 0.5 x 1
ob.data.vertices.foreach_set('co', co.ravel()); ob.data.update()
for p in ob.data.polygons: p.use_smooth = True
lin = lambda c: (np.asarray(c) / 255.0) ** 2.2
dark, lightw, grey = lin((70, 58, 48)), lin((122, 108, 92)), lin((112, 110, 104))
c = dark * (1 - grain[:, None] * 0.5) + lightw * grain[:, None] * 0.5
weath = np.clip(0.5 + 0.5 * np.sin(2 * np.pi * (x * 3 + y * 1)) * 0.6 + 0.3 * fib, 0, 1)[:, None]
c = c * (1 - 0.45 * weath) + grey * 0.45 * weath             # silvered, weathered larch
c *= (1 - 0.7 * chk)[:, None]
at = ob.data.attributes.new('col', 'FLOAT_COLOR', 'POINT')
at.data.foreach_set('color', np.concatenate([c, np.ones((len(c), 1))], 1).astype(np.float32).ravel())
at2 = ob.data.attributes.new('rgh', 'FLOAT_COLOR', 'POINT')
at2.data.foreach_set('color', np.stack([0.82 + 0.1 * grain - 0.1 * chk, np.zeros_like(x), np.zeros_like(x), np.ones_like(x)], 1).astype(np.float32).ravel())
sc = bpy.context.scene
sc.render.engine = 'CYCLES'
try:
    prefs = bpy.context.preferences.addons['cycles'].preferences
    prefs.compute_device_type = 'METAL'; prefs.get_devices()
    for d in prefs.devices: d.use = True
    sc.cycles.device = 'GPU'
except Exception:
    pass
sc.cycles.max_bounces = 0; sc.cycles.use_denoising = False; sc.cycles.samples = 16
sc.view_settings.view_transform = 'Standard'
sc.render.image_settings.file_format = 'OPEN_EXR'; sc.render.image_settings.color_depth = '32'
w = bpy.data.worlds.new('w'); sc.world = w; w.use_nodes = True
next(n for n in w.node_tree.nodes if n.type == 'BACKGROUND').inputs['Strength'].default_value = 0.0
cd = bpy.data.cameras.new('cam'); cam = bpy.data.objects.new('cam', cd); sc.collection.objects.link(cam)
cd.type = 'ORTHO'; cd.ortho_scale = 1.0; cam.location = (0, 0, 1.0); sc.camera = cam
m = bpy.data.materials.new('wood'); m.use_nodes = True; nt = m.node_tree; nt.nodes.clear()
on = nt.nodes.new('ShaderNodeOutputMaterial'); em = nt.nodes.new('ShaderNodeEmission'); nt.links.new(em.outputs[0], on.inputs['Surface'])
ac = nt.nodes.new('ShaderNodeAttribute'); ac.attribute_name = 'col'
ar = nt.nodes.new('ShaderNodeAttribute'); ar.attribute_name = 'rgh'
geo = nt.nodes.new('ShaderNodeNewGeometry')
nm = nt.nodes.new('ShaderNodeVectorMath'); nm.operation = 'MULTIPLY_ADD'
nm.inputs[1].default_value = (0.5, 0.5, 0.5); nm.inputs[2].default_value = (0.5, 0.5, 0.5)
nt.links.new(geo.outputs['Normal'], nm.inputs[0])
aon = nt.nodes.new('ShaderNodeAmbientOcclusion'); aon.inputs['Distance'].default_value = 0.01
ob.data.materials.append(m)
sc.render.resolution_x = 1024; sc.render.resolution_y = 2048; sc.render.resolution_percentage = 100
sc.render.film_transparent = False
def rpass(name, sock):
    for l in list(em.inputs['Color'].links): nt.links.remove(l)
    nt.links.new(sock, em.inputs['Color'])
    sc.render.filepath = os.path.join(TMP, name + '.exr')
    bpy.ops.render.render(write_still=True)
    img = bpy.data.images.load(sc.render.filepath)
    a = np.array(img.pixels[:], np.float32).reshape(2048, 1024, 4)[::-1, :, :3].copy()
    bpy.data.images.remove(img)
    return a
print('WOOD', [o.name for o in sc.objects], sc.camera, ob.location[:], len(ob.data.vertices), co[:, 2].min(), co[:, 2].max(), co[:, 0].min(), co[:, 0].max(), flush=True)
wa = rpass('w_alb', ac.outputs['Color']); wn = rpass('w_nrm', nm.outputs[0]); wr = rpass('w_r', ar.outputs['Color']); wo = rpass('w_ao', aon.outputs['AO'])
# the ortho camera frames a 1 x 1 square; the render is 1 x 2: rescale the plane instead
def srgb(c):
    c = np.clip(c, 0, 1); return np.where(c <= 0.0031308, c * 12.92, 1.055 * np.power(c, 1 / 2.4) - 0.055)
def load_png(p):
    img = bpy.data.images.load(p); img.colorspace_settings.name = 'Non-Color'
    W, Hh = img.size
    a = np.array(img.pixels[:], np.float32).reshape(Hh, W, 4)[::-1, :, :3].copy(); bpy.data.images.remove(img); return a
def save(path, arr):
    hh, ww = arr.shape[:2]
    img = bpy.data.images.new('s', ww, hh, alpha=False, float_buffer=False); img.colorspace_settings.name = 'Non-Color'
    img.pixels.foreach_set(np.concatenate([np.clip(arr, 0, 1), np.ones((hh, ww, 1))], -1)[::-1].astype(np.float32).ravel())
    tmp = path + '.tmp.png'; img.filepath_raw = tmp; img.file_format = 'PNG'; img.save(); bpy.data.images.remove(img); os.replace(tmp, path)
def down(a, s):
    f = a.shape[0] // s; g = a.shape[1] // (s // 2) if a.shape[1] != a.shape[0] else f
    return a.reshape(a.shape[0] // f, f, a.shape[1] // f, f, a.shape[2]).mean(axis=(1, 3))
n = wn * 2 - 1; n /= np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-5)
wood = dict(alb=srgb(wa * (0.6 + 0.4 * wo[..., :1])), nrm=n * 0.5 + 0.5, orm=np.concatenate([wo[..., :1], wr[..., :1], np.zeros_like(wo[..., :1])], -1))
sl = dict(alb=load_png(os.path.join(SLATE, 'rock_albedo.png')), nrm=load_png(os.path.join(SLATE, 'rock_normal.png')), orm=load_png(os.path.join(SLATE, 'rock_orm.png')))
for key, fname in (('alb', 'mouth_albedo'), ('nrm', 'mouth_normal'), ('orm', 'mouth_orm')):
    atlas = np.zeros((2048, 2048, 3), np.float32)
    atlas[:, :1024] = wood[key]
    s2 = sl[key].reshape(1024, 2, 1024, 2, 3).mean(axis=(1, 3))
    atlas[:1024, 1024:] = s2; atlas[1024:, 1024:] = s2
    save(os.path.join(ROCKS, fname + '.png'), atlas)
    save(os.path.join(ROCKS, fname + '_1k.png'), atlas.reshape(1024, 2, 1024, 2, 3).mean(axis=(1, 3)))
print('rocks done', flush=True)
