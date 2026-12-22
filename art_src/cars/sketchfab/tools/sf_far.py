"""The far model (LOD3) of a ready made car as one whole skin.

Blender -b --factory-startup -P sf_far.py -- <near.glb> <present_lod3.glb> <out.glb> [key=value ...]

<near.glb>     the car's LOD1 (or LOD0): the shape and the materials come from its body
<present_lod3> the LOD3 the build made: node names, wheels, origin, axes, slot names and badges come from it
<out.glb>      the new LOD3 (may be the same path as <present_lod3>)

keys: voxel=0.025 (m)  budget=4950 (triangles, all in)  thick=1.3 (sheet thickness in voxels)
      discs=1|0 (plain disc wheels, 108 triangles each; 0 keeps the present wheels)  ovcap=700 (dark pieces)
      lamps=260 (lamp pieces)  amin=0.006 (m2, smallest dark piece kept)  cabin=1|0 (the near cabin joins the skin)
An open car (ridge) needs nothing special: the voxel skin keeps the cage bars and the cabin opening as they are.

What it does: the body's outside parts are joined, thin sheets thickened inward, the whole voxel remeshed into one
closed skin and only the outer shell kept (cavities and loose crumbs go). Every face takes the material of the nearest
face of the near body (glass dark and opaque, trim and lamp backs dark); material borders are held while the skin is
reduced to the budget, so they stay clean. Lamps and light strips are copied from the near body as their own small
pieces lying on the skin; the badges come unchanged from the present LOD3. Normals are smooth on the paint with
sharp creases; the UVs and vertex colours are carried over from the near body."""
import math, os, sys, time
import numpy as np
import bpy, bmesh
from mathutils import Vector
from mathutils.bvhtree import BVHTree

T0 = time.time()
A = sys.argv[sys.argv.index("--") + 1:]
NEAR, PRESENT, OUT = A[:3]
KV = dict(a.split("=", 1) for a in A[3:])
VOX = float(KV.get("voxel", 0.025))
BUDGET = int(KV.get("budget", 4950))
THICK = float(KV.get("thick", 1.3))
DISCS = KV.get("discs", "1") == "1"
CREASE = float(KV.get("crease", 40))

LAMPS = ("lights_on", "blade_light", "tail_light", "brake")
BADGE = "badge_"
SKIN_MAP = {"glass": "gloss_black", "trim": "gloss_black", "lamp_bowl": "gloss_black", "lamp_lens": "gloss_black",
            "tail_lens": "gloss_black", "lights_on": "gloss_black", "tail_light": "gloss_black", "brake": "gloss_black",
            "blade_light": "gloss_black", "brake_disc": "gloss_black", "badge_cap": "paint", "satin": "gloss_black",
            "interior": "gloss_black", "leather": "gloss_black"}


DARK = {"gloss_black", "reflector"}
OVERLAY_ON = KV.get("overlay", "1") == "1"


def log(*a):
    print("[sf_far %5.1fs]" % (time.time() - T0), *a, flush=True)


def base(n):
    return n.split(".")[0] if n[-4:-3] == "." and n[-3:].isdigit() else n


def tris(o):
    o.data.calc_loop_triangles(); return len(o.data.loop_triangles)


def apply_mods(o):
    dg = bpy.context.evaluated_depsgraph_get(); ev = o.evaluated_get(dg)
    me = bpy.data.meshes.new_from_object(ev, preserve_all_data_layers=True, depsgraph=dg)
    old = o.data; o.modifiers.clear(); o.data = me; bpy.data.meshes.remove(old)


def new_obj(name, me):
    o = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(o); return o


def import_glb(p):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=p)
    return [o for o in bpy.data.objects if o not in before]


# ---------------------------------------------------------------- the two models
bpy.ops.wm.read_factory_settings(use_empty=True)
pres = import_glb(PRESENT)
pres_body = next(o for o in pres if o.name == "body")
wheels = [o for o in pres if o.type == "MESH" and o.name.startswith("wheel_")]
SLOTMAT = {}      # slot name -> the present LOD3's material (exported under the same name)
for o in pres:
    if o.type == "MESH":
        for m in o.data.materials:
            if m is not None: SLOTMAT.setdefault(base(m.name), m)
near = import_glb(NEAR)
src = next(o for o in near if o.type == "MESH" and base(o.name) == "body")
# the near model's cabin (seats, door insides) is seen through its open windows: far off it is part of the dark shape
keep = [o for o in near if o.type == "MESH" and base(o.name) == "cabin" and KV.get("cabin", "1") == "1"]


def wheel_face(w):
    """What covers most of a near wheel's outer face inside the tyre: (slot, vertex colour) for its tyre and its rim,
    from rays along the axle onto the outer side (slots of badges are left out: their UVs are fixed)."""
    me = w.data; me.calc_loop_triangles(); mw = w.matrix_world
    co = [mw @ v.co for v in me.vertices]; tv = [tuple(t.vertices) for t in me.loop_triangles]
    tree = BVHTree.FromPolygons([tuple(v) for v in co], tv)
    nm = [base(m_.name) if m_ else "" for m_ in me.materials]
    ca = me.color_attributes[0] if len(me.color_attributes) else None
    P = np.array([v[:] for v in co]); lo, hi = P.min(0), P.max(0); c = (lo + hi) / 2; r = max(hi[1] - lo[1], hi[2] - lo[2]) / 2
    sd = 1.0 if c[0] > 0 else -1.0; d = Vector((-sd, 0, 0)); got = {}
    for gy in np.linspace(-1, 1, 25):
        for gz in np.linspace(-1, 1, 25):
            rr = math.hypot(gy, gz)
            if rr > 1: continue
            h = tree.ray_cast(Vector((c[0] + sd, c[1] + gy * r * 0.95, c[2] + gz * r * 0.95)), d, 3.0)
            if h[0] is None: continue
            t = me.loop_triangles[h[2]]; sl = nm[t.material_index]
            if sl.startswith(BADGE): continue
            if ca is not None:
                col = np.mean([ca.data[(t.vertices[k] if ca.domain == "POINT" else t.loops[k])].color[:] for k in range(3)], 0)
            else: col = np.array([1.0, 0.7, 1.0, 1.0])
            got.setdefault("tyre" if rr > 0.66 else ("rim" if rr > 0.45 else "hub"), []).append((sl, col))
    out = {}
    for k, lst in got.items():
        names_ = [q[0] for q in lst if not (k != "tyre" and q[0] == "tyre")] or [q[0] for q in lst]
        top = max(set(names_), key=names_.count)
        out[k] = (top, np.mean([q[1] for q in lst if q[0] == top], 0))
    return out


NEAR_WHEEL = {}
for o in near:
    if o.type == "MESH" and base(o.name).startswith("wheel_"):
        try: NEAR_WHEEL[base(o.name)] = wheel_face(o)
        except Exception as e: log("wheel face of %s not read: %s" % (o.name, e))
log("near wheel faces", {k: (v.get("rim", ("-",))[0], [round(float(x), 2) for x in v.get("rim", ("", [0, 0, 0, 0]))[1]]) for k, v in NEAR_WHEEL.items()})
for o in near:
    if o is not src and o not in keep: bpy.data.objects.remove(o, do_unlink=True)
for o in [src] + keep:
    o.data.transform(o.matrix_world); o.matrix_world.identity()
if keep:
    bpy.ops.object.select_all(action="DESELECT")
    for o in [src] + keep: o.select_set(True)
    bpy.context.view_layer.objects.active = src; bpy.ops.object.join()
src.name = "near_src"
smats = [base(m.name) if m else "paint" for m in src.data.materials]
log("present body %d tris, wheels %d; near body %d tris" % (tris(pres_body), sum(tris(w) for w in wheels), tris(src)))


def material_bank():
    """Slot name -> material; slots the present model lacks borrow the near model's material under its slot name."""
    for m in src.data.materials:
        if m is not None and base(m.name) not in SLOTMAT:
            SLOTMAT[base(m.name)] = m
    return SLOTMAT


# ---------------------------------------------------------------- 1. one closed skin
# clear covers over the lamps (lenses, and glass lying just in front of a lamp) stay out of the skin and the dark
# pieces: far off they would close dark over the lamps
_m = src.data; _m.calc_loop_triangles()
_lt = BVHTree.FromPolygons([v.co[:] for v in _m.vertices], [tuple(t.vertices) for t in _m.loop_triangles if smats[t.material_index] in LAMPS])
_lamp_tris = [t for t in _m.loop_triangles if smats[t.material_index] in LAMPS]
COVERS = set()
if KV.get("lens", "0") == "0" and _lamp_tris:
    for p_ in _m.polygons:
        n_ = smats[p_.material_index]
        if n_ in ("lamp_lens", "tail_lens"): COVERS.add(p_.index); continue
        if n_ == "glass":
            for sg in (1, -1):
                if _lt.ray_cast(p_.center, p_.normal * sg, 0.12)[0] is not None: COVERS.add(p_.index); break
log("clear lamp covers left out: %d faces" % len(COVERS))
sk = new_obj("skin", src.data.copy())
bm = bmesh.new(); bm.from_mesh(sk.data); bm.faces.ensure_lookup_table()
bmesh.ops.delete(bm, geom=[bm.faces[i] for i in COVERS], context="FACES")
bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=0.0015)
bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
bm.to_mesh(sk.data); bm.free()
m = sk.modifiers.new("thick", "SOLIDIFY"); m.thickness = VOX * THICK; m.offset = -1.0; m.use_even_offset = False
m.use_quality_normals = True
apply_mods(sk)


def carved_fill(o, cell):
    """The car as seen from its six sides: a cell is inside when, along each of the six axis directions, it lies
    behind the first surface met from outside. Eroded by one cell so it stays under the real skin; it closes the
    underside, the wheel arches' backs and every cavity no axis can look into, so the voxel skin has no inside."""
    me = o.data; me.calc_loop_triangles()
    co = np.array([v.co[:] for v in me.vertices]); tv = [tuple(t.vertices) for t in me.loop_triangles]
    tree = BVHTree.FromPolygons([tuple(v) for v in co], tv)
    lo = co.min(0) - cell; hi = co.max(0) + cell; n = np.ceil((hi - lo) / cell).astype(int)
    ctr = [lo[a] + (np.arange(n[a]) + 0.5) * cell for a in range(3)]
    inside = np.ones(n, bool)
    for ax in range(3):
        o1, o2 = [a for a in range(3) if a != ax]
        for sg in (1, -1):
            d = Vector([0, 0, 0]); d[ax] = sg; dep = np.full((n[o1], n[o2]), np.nan)
            start = lo[ax] - 0.05 if sg > 0 else hi[ax] + 0.05
            for i, u in enumerate(ctr[o1]):
                for j, w in enumerate(ctr[o2]):
                    pt = [0, 0, 0]; pt[ax] = start; pt[o1] = u; pt[o2] = w
                    h = tree.ray_cast(Vector(pt), d, 20.0)
                    if h[0] is not None: dep[i, j] = h[0][ax]
            c = ctr[ax].reshape([-1 if a == ax else 1 for a in range(3)])
            dd = np.moveaxis(dep[:, :, None], 2, ax) if False else None
            shp = [1, 1, 1]; shp[o1] = n[o1]; shp[o2] = n[o2]
            dmap = dep.reshape(shp)
            ok = ~np.isnan(dmap)
            behind = (c >= dmap) if sg > 0 else (c <= dmap)
            inside &= ok & behind
    for _ in range(int(KV.get("erode", 1))):
        e = inside.copy()
        for ax in range(3):
            for sh in (1, -1): e &= np.roll(inside, sh, axis=ax)
        inside = e
    # the boundary faces of the inside cells, as one closed surface
    verts = {}; faces = []
    def vid(i, j, k):
        key = (i, j, k)
        if key not in verts: verts[key] = len(verts)
        return verts[key]
    pad = np.pad(inside, 1)
    for ax in range(3):
        for sg in (1, -1):
            nb = np.roll(pad, -sg, axis=ax)[1:-1, 1:-1, 1:-1]
            for i, j, k in np.argwhere(inside & ~nb):
                base_ = [i, j, k]; base_[ax] += 1 if sg > 0 else 0
                o1, o2 = [a for a in range(3) if a != ax]
                q = []
                for a_, b_ in ((0, 0), (1, 0), (1, 1), (0, 1)):
                    c_ = list(base_); c_[o1] += a_; c_[o2] += b_; q.append(vid(*c_))
                faces.append(q if sg > 0 else q[::-1])
    vs = np.zeros((len(verts), 3))
    for key, i in verts.items(): vs[i] = lo + np.array(key) * cell
    me2 = bpy.data.meshes.new("fill"); me2.from_pydata([tuple(v) for v in vs], [], faces)
    log("carved fill: %d of %d cells inside, %d faces" % (int(inside.sum()), inside.size, len(faces)))
    return new_obj("fill", me2)


if KV.get("fill", "1") == "1":
    fo = carved_fill(src, float(KV.get("fillcell", 0.03)))
    bpy.ops.object.select_all(action="DESELECT"); fo.select_set(True); sk.select_set(True)
    bpy.context.view_layer.objects.active = sk; bpy.ops.object.join()
m = sk.modifiers.new("vox", "REMESH"); m.mode = "VOXEL"; m.voxel_size = VOX; m.adaptivity = 0.0; m.use_smooth_shade = False
apply_mods(sk)
if int(KV.get("smooth", 4)):     # panel gaps, studs and the voxel steps smoothed out a little (keeps the volume)
    m = sk.modifiers.new("sm", "LAPLACIANSMOOTH"); m.iterations = int(KV.get("smooth", 4)); m.lambda_factor = 0.5
    m.use_volume_preserve = True; m.use_normalized = True
    apply_mods(sk)
log("voxel skin %.3f m: %d faces" % (VOX, len(sk.data.polygons)))

# keep the outer shell: islands that enclose a positive volume and are not crumbs
bm = bmesh.new(); bm.from_mesh(sk.data); bm.faces.ensure_lookup_table()
left = set(bm.faces); isl = []
while left:
    st = [left.pop()]; cur = [st[0]]
    while st:
        for e in st.pop().edges:
            for g in e.link_faces:
                if g in left: left.remove(g); st.append(g); cur.append(g)
    vol = sum(f.calc_center_median().dot(f.normal) * f.calc_area() for f in cur) / 3.0
    isl.append((vol, cur))
isl.sort(key=lambda q: -q[0])
big = isl[0][0]
dead = [f for vol, cur in isl if vol < float(KV.get("vmin", 0.0015)) for f in cur]
log("islands: %d, kept %d (volumes %s)" % (len(isl), sum(1 for v, _ in isl if v >= float(KV.get("vmin", 0.0015))),
                                           [round(v, 3) for v, _ in isl[:6]]))
bmesh.ops.delete(bm, geom=dead, context="FACES")
if KV.get("sym", "0") == "1":     # one side mirrored onto the other, so the reduction can keep the two sides alike
    bmesh.ops.symmetrize(bm, input=bm.verts[:] + bm.edges[:] + bm.faces[:], direction="X", dist=VOX * 0.2)
bmesh.ops.triangulate(bm, faces=bm.faces[:])
bm.to_mesh(sk.data); bm.free()

# ---------------------------------------------------------------- 2. materials from the nearest near face
bank = material_bank()
order = ["paint", "gloss_black"]
for n in smats:
    q = SKIN_MAP.get(n, n)
    if q.startswith(BADGE): q = "paint"
    if q not in order: order.append(q)
for n in bank:
    if n not in order: order.append(n)
IDX = {n: i for i, n in enumerate(order)}

sm = src.data; sm.calc_loop_triangles()
sco = np.array([v.co[:] for v in sm.vertices]); stv = np.array([t.vertices[:] for t in sm.loop_triangles])
stp = np.array([t.polygon_index for t in sm.loop_triangles])
smi = np.empty(len(sm.polygons), np.int32); sm.polygons.foreach_get("material_index", smi)
snr = np.array([t.normal[:] for t in sm.loop_triangles])
stree = BVHTree.FromPolygons([tuple(v) for v in sco], [tuple(int(x) for x in t) for t in stv])


def slot_at(p, nr, reach):
    """The slot of the near face seen from just outside p looking in; else the nearest one facing the same way."""
    best = None
    st = p + nr * 0.06
    h = stree.ray_cast(st, -nr, 0.06 + reach * 1.5)
    if h[0] is not None:
        best = (0, h[2])
    else:
      for h in stree.find_nearest_range(p, reach):
        d = h[3] - 0.5 * reach * max(0.0, Vector(snr[h[2]]).dot(nr))
        if best is None or d < best[0]: best = (d, h[2])
    for h in stree.find_nearest_range(p, reach):
        d = h[3] - 0.5 * reach * max(0.0, Vector(snr[h[2]]).dot(nr))
        if best is None or d < best[0]: best = (d, h[2])
    if best is None:
        h = stree.find_nearest(p)
        if h[0] is None: return "paint"
        best = (0, h[2])
    n = smats[smi[stp[best[1]]]]
    q = SKIN_MAP.get(n, n)
    return "paint" if q.startswith(BADGE) else q


def paint_slots(o, reach):
    me = o.data
    for m_ in list(me.materials): pass
    me.materials.clear()
    for n in order: me.materials.append(bank[n])
    mi = []
    for p in me.polygons:      # the centre and three points toward the corners vote; the centre breaks a tie
        vs = [me.vertices[i].co for i in p.vertices]
        votes = [slot_at(p.center, p.normal, reach)] * 2 + [slot_at(p.center.lerp(v, 0.6), p.normal, reach) for v in vs]
        win = max(set(votes), key=votes.count)
        if win in DARK and len(set(votes)) > 1 and OVERLAY_ON:     # dark only where the whole face is: the crisp
            rest = [v for v in votes if v not in DARK]                 # dark pieces on top cover the rest
            if rest: win = max(set(rest), key=rest.count)
        mi.append(IDX[win])
    mi = np.array(mi, np.int32)
    me.polygons.foreach_set("material_index", mi)
    return mi


mi = paint_slots(sk, VOX * 2.5)
from collections import Counter as _C
if "debug" in KV: log("BAND dense", dict(_C(order[p.material_index] for p in sk.data.polygons if p.center.x > 0.5 and 0.85 < p.center.z < 1.0 and abs(p.center.y) < 0.3)))
# a face alone among other slots takes theirs (clean borders)
bm = bmesh.new(); bm.from_mesh(sk.data)
for _ in range(2):
    ch = 0
    for f in bm.faces:
        nb = [g.material_index for e in f.edges for g in e.link_faces if g is not f]
        if nb and f.material_index not in nb:
            f.material_index = max(set(nb), key=nb.count); ch += 1
    if not ch: break
bm.to_mesh(sk.data); bm.free()

# ---------------------------------------------------------------- 3. lamps as their own pieces
VIEWS = {"front": Vector((0, 1, 0)), "rear": Vector((0, -1, 0))}     # the car's nose is at -y


def lamp_area(objs, cell=0.01):
    """Cells (1 cm) of each lamp slot seen first from the front and from the rear, among objs: {(slot, view): n}."""
    co, tv, sl = [], [], []
    for o in objs:
        me = o.data; me.calc_loop_triangles(); mw = o.matrix_world; k = len(co)
        co += [mw @ v.co for v in me.vertices]
        names = [base(m_.name) if m_ else "" for m_ in me.materials]
        for t in me.loop_triangles:
            tv.append(tuple(k + i for i in t.vertices)); sl.append(names[t.material_index] if names else "")
    if not tv: return {}
    tree = BVHTree.FromPolygons([tuple(v) for v in co], tv); out = {}
    xs = np.arange(-1.3, 1.3, cell); zs = np.arange(0.0, 1.8, cell)
    for vn, d in VIEWS.items():
        y0 = -4.0 * d.y
        for x in xs:
            for z in zs:
                o_ = Vector((x, y0, z)); h = tree.ray_cast(o_, d, 9.0)
                for _ in range(4):      # clear covers (lenses, glass) are looked through
                    if h[0] is None or sl[h[2]] not in ("lamp_lens", "tail_lens", "glass"): break
                    o_ = h[0] + d * 0.0005; h = tree.ray_cast(o_, d, 9.0)
                if h[0] is not None and sl[h[2]] in LAMPS: out[(sl[h[2]], vn)] = out.get((sl[h[2]], vn), 0) + 1
    return out


def lamp_piece(o_src, names, name):
    """The faces of o_src in the lamp slots, as their own object in our slot list (UVs and colours kept)."""
    c = new_obj(name, o_src.data.copy()); c.matrix_world = o_src.matrix_world.copy(); me = c.data
    nm = [base(m_.name) if m_ else "" for m_ in me.materials]
    bm = bmesh.new(); bm.from_mesh(me)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if nm[f.material_index] not in names], context="FACES")
    bm.to_mesh(me); bm.free()
    me.transform(c.matrix_world); c.matrix_world.identity()
    mi_ = np.empty(len(me.polygons), np.int32); me.polygons.foreach_get("material_index", mi_)
    me.materials.clear()
    for n in order: me.materials.append(bank[n])
    me.polygons.foreach_set("material_index", np.array([IDX[nm[i]] for i in mi_], np.int32))
    if not len(me.polygons): bpy.data.objects.remove(c, do_unlink=True); return None
    return c


# each lamp slot comes whole from the present LOD3 where its lamp shows as much as LOD1's (lamp faces alone, front
# and rear); otherwise from LOD1's own outline, flat parts merged
ref_l = lamp_area([lamp_piece(src, LAMPS, "ref_l")]) if any(n in LAMPS for n in smats) else {}
bpy.data.objects.remove(bpy.data.objects["ref_l"], do_unlink=True) if "ref_l" in bpy.data.objects else None
pre = lamp_piece(pres_body, LAMPS, "pre_l"); pre_a = lamp_area([pre]) if pre else {}
from_pre, from_src = set(), set()
for n in LAMPS:
    if n not in smats: continue
    r = sum(v for (s_, _), v in ref_l.items() if s_ == n); p_ = sum(v for (s_, _), v in pre_a.items() if s_ == n)
    (from_pre if r == 0 or p_ >= 0.9 * r else from_src).add(n)
    log("lamp %s: LOD1 %d cells, present LOD3 %d -> from %s" % (n, r, p_, "present LOD3" if n in from_pre else "LOD1"))
lamp_objs = []
if pre is not None: bpy.data.objects.remove(pre, do_unlink=True)
if from_pre:
    q = lamp_piece(pres_body, from_pre, "lamps_pre")
    if q: lamp_objs.append(q)
if from_src:
    q = lamp_piece(src, from_src, "lamps_src")
    if q:
        bm = bmesh.new(); bm.from_mesh(q.data)
        bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=0.001)
        bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(6), verts=bm.verts[:], edges=bm.edges[:], delimit={"MATERIAL"})
        bmesh.ops.triangulate(bm, faces=bm.faces[:], quad_method="BEAUTY", ngon_method="BEAUTY")
        bm.to_mesh(q.data); bm.free()
        n_ = tris(q); cap = int(KV.get("lamps", 500))
        if n_ > cap:
            m = q.modifiers.new("dec", "DECIMATE"); m.ratio = cap / n_; m.use_collapse_triangulate = True; apply_mods(q)
        lamp_objs.append(q)
for q in lamp_objs:      # long thin triangles of a strip would dip under the faceted skin: short edges hug it
    for _ in range(3):
        if sum(tris(o) for o in lamp_objs) > int(KV.get("lampmax", 900)): break
        bm = bmesh.new(); bm.from_mesh(q.data)
        long_ = [e for e in bm.edges if e.calc_length() > float(KV.get("lampedge", 0.05))]
        if not long_: bm.free(); break
        bmesh.ops.subdivide_edges(bm, edges=long_, cuts=1, use_grid_fill=True)
        bmesh.ops.triangulate(bm, faces=bm.faces[:]); bm.to_mesh(q.data); bm.free()
for q in lamp_objs:
    log("lamp piece %s: %d tris %s" % (q.name, tris(q), sorted({base(q.data.materials[p.material_index].name) for p in q.data.polygons})))
lamp_parts = []

# dark shapes (windows, stripes, vents, grilles) as their own thin pieces with the near body's own outlines
FAR_DIRS = []
for i in range(14):
    z = 1 - (i + 0.5) * 2 / 14; a_ = i * 2.399963; r_ = math.sqrt(max(0, 1 - z * z))
    FAR_DIRS.append(Vector((r_ * math.cos(a_), r_ * math.sin(a_), z)))
overlay = None
if OVERLAY_ON:
    ov = new_obj("overlay", src.data.copy()); me = ov.data
    bm = bmesh.new(); bm.from_mesh(me); bm.normal_update(); bm.faces.index_update()
    dk = {i for i, n in enumerate(smats) if SKIN_MAP.get(n, n) in DARK and n not in LAMPS and SKIN_MAP.get(n, n) != "paint"
          and n not in ("lamp_lens", "tail_lens")}
    dead = []
    for f in bm.faces:
        if f.material_index not in dk or f.index in COVERS: dead.append(f); continue
        ctr = f.calc_center_median(); nr = f.normal
        if not any(stree.ray_cast(ctr + d * 0.004, d, 30.0)[0] is None for d in FAR_DIRS if d.dot(nr) > 0.1):
            dead.append(f)
    bmesh.ops.delete(bm, geom=dead, context="FACES")
    # islands too small to read far off go
    left = set(bm.faces); crumbs = []
    while left:
        st = [left.pop()]; cur = [st[0]]
        while st:
            for e in st.pop().edges:
                for g in e.link_faces:
                    if g in left: left.remove(g); st.append(g); cur.append(g)
        if sum(g.calc_area() for g in cur) < float(KV.get("amin", 0.006)): crumbs += cur
    bmesh.ops.delete(bm, geom=crumbs, context="FACES")
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=0.002)
    bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(float(KV.get("ovangle", 12))), verts=bm.verts[:], edges=bm.edges[:], delimit={"MATERIAL"})
    bmesh.ops.triangulate(bm, faces=bm.faces[:], quad_method="BEAUTY", ngon_method="BEAUTY")
    bm.to_mesh(me); bm.free()
    mi_ = np.empty(len(me.polygons), np.int32); me.polygons.foreach_get("material_index", mi_)
    me.materials.clear()
    for n in order: me.materials.append(bank[n])
    me.polygons.foreach_set("material_index", np.array([IDX[SKIN_MAP.get(smats[i], smats[i])] for i in mi_], np.int32))
    n_ov = tris(ov); cap = int(KV.get("ovcap", 700))
    if n_ov > cap:
        m = ov.modifiers.new("dec", "DECIMATE"); m.ratio = cap / n_ov; m.use_collapse_triangulate = True; apply_mods(ov)
    m = ov.modifiers.new("onskin", "SHRINKWRAP"); m.target = sk; m.wrap_method = "NEAREST_SURFACEPOINT"
    m.wrap_mode = "OUTSIDE"; m.offset = 0.003; apply_mods(ov)
    log("dark pieces: %d -> %d tris" % (n_ov, tris(ov)))
    if len(ov.data.polygons): overlay = ov; lamp_parts.append(ov)
    else: bpy.data.objects.remove(ov, do_unlink=True)

# badges, unchanged from the present LOD3 (their UVs span 0..1), lifted onto the skin
bm = bmesh.new(); bm.from_mesh(pres_body.data)
pm = [base(m_.name) if m_ else "" for m_ in pres_body.data.materials]
bmesh.ops.delete(bm, geom=[f for f in bm.faces if not pm[f.material_index].startswith(BADGE)], context="FACES")
badges = None
if bm.faces:
    me = bpy.data.meshes.new("badges"); bm.to_mesh(me); badges = new_obj("badges", me)
    me.transform(pres_body.matrix_world)
    mi_ = np.empty(len(me.polygons), np.int32); me.polygons.foreach_get("material_index", mi_)
    me.materials.clear()
    for n in order: me.materials.append(bank[n])
    me.polygons.foreach_set("material_index", np.array([IDX[pm[i]] for i in mi_], np.int32))
    m = badges.modifiers.new("onskin", "SHRINKWRAP"); m.target = sk; m.wrap_method = "NEAREST_SURFACEPOINT"
    m.wrap_mode = "OUTSIDE"; m.offset = 0.005
    apply_mods(badges)
bm.free()

# ---------------------------------------------------------------- wheels
if DISCS:
    for w in wheels:
        me = w.data; me.calc_loop_triangles()
        co = np.array([v.co[:] for v in me.vertices]); lo, hi = co.min(0), co.max(0); c = (lo + hi) / 2
        r = max(hi[1] - lo[1], hi[2] - lo[2]) / 2; hw = (hi[0] - lo[0]) / 2
        bm = bmesh.new(); seg = 14
        ring = lambda x, rr: [bm.verts.new((x, c[1] + rr * math.cos(a), c[2] + rr * math.sin(a))) for a in [i * 2 * math.pi / seg for i in range(seg)]]
        oL, oR = ring(c[0] - hw, r), ring(c[0] + hw, r); iL, iR = ring(c[0] - hw - 0.002, r * 0.62), ring(c[0] + hw + 0.002, r * 0.62)
        cL, cR = ring(c[0] - hw - 0.002, r * 0.62), ring(c[0] + hw + 0.002, r * 0.62)     # the rim face: its own corners
        hL, hR = ring(c[0] - hw - 0.002, r * 0.43), ring(c[0] + hw + 0.002, r * 0.43)     # an outer ring and a hub, as LOD1
        hL2, hR2 = ring(c[0] - hw - 0.002, r * 0.43), ring(c[0] + hw + 0.002, r * 0.43)
        info = NEAR_WHEEL.get(base(w.name), {})
        rim_slot, rim_col = info.get("rim", ("wheel_cover", np.array([1.0, 0.7, 1.0, 1.0])))
        ty_col = info.get("tyre", ("tyre", np.array([1.0, 0.7, 1.0, 1.0])))[1]
        hub_slot, hub_col = info.get("hub", (rim_slot, rim_col))
        if "rim" in KV: rim_slot = hub_slot = KV["rim"]     # a recipe may name the rim's slot when LOD1's majority is dark
        if rim_slot not in bank: rim_slot = "wheel_cover"
        if hub_slot not in bank: hub_slot = rim_slot
        mats = [base(m_.name) for m_ in me.materials]
        for q_ in (rim_slot, hub_slot):
            if q_ not in mats: me.materials.append(bank[q_]); mats.append(q_)
        ty, rim, hub = mats.index("tyre"), mats.index(rim_slot), mats.index(hub_slot)
        for i in range(seg):
            j = (i + 1) % seg
            f = bm.faces.new((oL[i], oL[j], oR[j], oR[i])); f.material_index = ty
            for a_, b_ in ((oL, iL), (oR, iR)):
                f = bm.faces.new((a_[i], a_[j], b_[j], b_[i])); f.material_index = ty
        for a_, b_, fl in ((cL, hL, True), (cR, hR, False)):
            for i in range(seg):
                j = (i + 1) % seg; q_ = (a_[i], a_[j], b_[j], b_[i])
                f = bm.faces.new(q_[::-1] if fl else q_); f.material_index = rim
        for rr_, fl in ((hL2, True), (hR2, False)):
            f = bm.faces.new(rr_[::-1] if fl else rr_); f.material_index = hub
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:]); bmesh.ops.triangulate(bm, faces=bm.faces[:])
        bm.normal_update()
        for f in bm.faces:      # every face looks out of the wheel: the caps along the axle, the tread away from it
            ctr = f.calc_center_median(); want = Vector((ctr.x - c[0], 0, 0)) if abs(ctr.x - c[0]) > hw * 0.98 else Vector((0, ctr.y - c[1], ctr.z - c[2]))
            if f.normal.dot(want) < 0: f.normal_flip()
        bm.normal_update()
        bm.verts.index_update(); capv = {v.index for v in cL + cR + hL + hR if v.is_valid}; hubv = {v.index for v in hL2 + hR2}
        names = [ca.name for ca in me.color_attributes]
        bm.to_mesh(me); bm.free()
        # what the shared shaders read: one UV (the map's plain corner) and the vertex colour of a wheel
        while len(me.uv_layers): me.uv_layers.remove(me.uv_layers[0])
        me.uv_layers.new(name="UVMap").data.foreach_set("uv", np.full(len(me.loops) * 2, 0.995, np.float32))
        for ca in list(me.color_attributes): me.color_attributes.remove(ca)
        ca = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
        cols = np.tile(np.asarray(ty_col, np.float32), (len(me.vertices), 1))
        cols[sorted(capv)] = np.asarray(rim_col, np.float32); cols[sorted(hubv)] = np.asarray(hub_col, np.float32)
        ca.data.foreach_set("color", cols.ravel())
        log("disc %s: rim ring %s %s, hub %s %s" % (w.name, rim_slot, [round(float(x), 2) for x in rim_col], hub_slot, [round(float(x), 2) for x in hub_col]))
        me.attributes.active_color_name = "Col"; me.attributes.default_color_name = "Col"
        w.data.shade_smooth(); w.data.set_sharp_from_angle(angle=math.radians(35))

# ---------------------------------------------------------------- 4. reduce to the budget, borders held
fixed = sum(tris(w) for w in wheels) + sum(tris(o) for o in lamp_parts + lamp_objs) + (tris(badges) if badges else 0)
target = BUDGET - fixed - 20
SYM = KV.get("sym", "0") == "1"


def collapse(o, ratio, group=None, factor=0.0):
    m = o.modifiers.new("dec", "DECIMATE"); m.decimate_type = "COLLAPSE"; m.use_collapse_triangulate = True
    m.ratio = min(1.0, ratio); m.use_symmetry = SYM; m.symmetry_axis = "X"
    if group: m.vertex_group = group; m.vertex_group_factor = factor
    apply_mods(o)


def tidy(o, passes=3, teeth=None):
    teeth = KV.get("teeth", "0") == "1" if teeth is None else teeth
    """A face whose slot none of its neighbours share takes theirs; so does a face with one neighbour of its slot
    when the other two agree (no teeth along a border)."""
    bm = bmesh.new(); bm.from_mesh(o.data)
    for _ in range(passes):
        ch = 0
        for f in bm.faces:
            nb = [g.material_index for e in f.edges for g in e.link_faces if g is not f]
            if len(nb) < 2: continue
            top = max(set(nb), key=nb.count)
            if f.material_index not in nb or (teeth and nb.count(f.material_index) == 1 and nb.count(top) >= 2 and len(nb) == 3):
                if top != f.material_index: f.material_index = top; ch += 1
        if not ch: break
    bm.to_mesh(o.data); bm.free()


n0 = tris(sk); stage = int(target * float(KV.get("stage", 1)))
if stage < n0 * 0.9 and float(KV.get("stage", 1)) > 1: collapse(sk, stage / n0)
log("skin shape stage %d -> %d tris" % (n0, tris(sk)))
paint_slots(sk, VOX * 2.5); band(sk, "stage raw") if False else None; tidy(sk, 4, True)


def merge_small(o, amin):
    """Slot regions smaller than amin (m2) take the slot around them: far off only the big shapes stay (windows,
    stripes, grilles), and every border left costs triangles."""
    bm = bmesh.new(); bm.from_mesh(o.data); bm.faces.ensure_lookup_table(); tot = 0
    for _ in range(4):
        left = set(bm.faces); regs = []
        while left:
            f0 = left.pop(); st = [f0]; cur = [f0]
            while st:
                for e in st.pop().edges:
                    for g in e.link_faces:
                        if g in left and g.material_index == f0.material_index: left.remove(g); st.append(g); cur.append(g)
            regs.append(cur)
        ch = 0
        for cur in sorted(regs, key=lambda r: sum(f.calc_area() for f in r)):
            if sum(f.calc_area() for f in cur) >= amin: continue
            cs = set(cur); m0 = cur[0].material_index
            nb = [g.material_index for f in cur for e in f.edges for g in e.link_faces if g not in cs and g.material_index != m0]
            if not nb: continue
            t = max(set(nb), key=nb.count)
            for f in cur: f.material_index = t
            ch += 1
        tot += ch
        if not ch: break
    bm.to_mesh(o.data); bm.free(); return tot


def band(o, tag):
    if "debug" not in KV: return
    from collections import Counter
    me = o.data; c = Counter(order[p.material_index] for p in me.polygons if p.center.x > 0.5 and 0.85 < p.center.z < 1.0 and abs(p.center.y) < 0.3)
    log("BAND", tag, dict(c))


band(sk, "painted")
log("small slot regions merged: %d" % merge_small(sk, float(KV.get("amin", 0.012))))
tidy(sk, 3, True); band(sk, "merged")
# borders are held (a vertex out of the "free" group never moves); each round frees about half of the border
# vertices, so the borders thin out evenly and keep their line while the open areas take the reduction
rng = np.random.default_rng(7); frac = float(KV.get("free", 1.0))
for rnd in range(12):
    if tris(sk) <= target: break
    bm = bmesh.new(); bm.from_mesh(sk.data); bm.verts.ensure_lookup_table()
    free_ = [v.index for v in bm.verts if len({f.material_index for f in v.link_faces}) == 1 or rng.random() < frac]
    bm.free()
    sk.vertex_groups.clear(); sk.vertex_groups.new(name="free").add(free_, 1.0, "REPLACE")
    n1 = tris(sk); collapse(sk, target / n1, "free", 1.0)
    log("  round %d: %d -> %d tris" % (rnd, n1, tris(sk)))
    if tris(sk) > n1 * 0.995: frac = min(1.0, frac + 0.2)
sk.vertex_groups.clear()
if tris(sk) > target: collapse(sk, target / tris(sk) * 0.995)
if KV.get("repaint", "1") == "1": paint_slots(sk, VOX * 2.5)     # the collapse carries slots across borders: read them again from the near body
tidy(sk, 3)
log("skin reduced %d -> %d tris (target %d)" % (n0, tris(sk), target))
for o in lamp_parts + lamp_objs + ([badges] if badges else []):     # the pieces lie on the reduced skin, never under it
    m = o.modifiers.new("onskin", "SHRINKWRAP"); m.target = sk; m.wrap_method = "NEAREST_SURFACEPOINT"     # lamps a
    m.wrap_mode = "OUTSIDE"; m.offset = float(KV.get("lift", 0.006)) + (0.006 if o in lamp_objs else 0.0); apply_mods(o)     # further out
    bm = bmesh.new(); bm.from_mesh(o.data)     # the wrap can fold a triangle flat: such slivers would shade wrong
    bmesh.ops.dissolve_degenerate(bm, dist=0.0015, edges=bm.edges[:])
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.calc_area() < 2e-7], context="FACES")
    bmesh.ops.triangulate(bm, faces=bm.faces[:]); bm.to_mesh(o.data); bm.free()

# a lamp the skin closed over (a deep recess the voxels filled) is brought forward onto the skin in front of it
if lamp_objs:
    _sm = sk.data; _sm.calc_loop_triangles()
    _st = BVHTree.FromPolygons([v.co[:] for v in _sm.vertices], [tuple(t.vertices) for t in _sm.loop_triangles])
    for q in lamp_objs:
        q.data.update(); moved = 0
        for v in q.data.vertices:
            n_ = v.normal; best = None
            dirs = [n_] + ([Vector((0, 1.0 if n_.y > 0 else -1.0, 0))] if abs(n_.y) > 0.3 else [])     # and straight back or ahead
            for d_ in dirs:
                h = _st.ray_cast(v.co + d_ * 0.001, d_, float(KV.get("reach", 0.10)))
                if h[0] is not None and (best is None or h[3] > best[0]): best = (h[3], h[0] + d_ * (float(KV.get("lift", 0.006)) + 0.006))
            if best is not None: v.co = best[1]; moved += 1
        if moved: log("lamp piece %s: %d of %d corners brought out in front of the skin" % (q.name, moved, len(q.data.vertices)))

# ---------------------------------------------------------------- 5. normals, UVs, vertex colours
for o in [sk] + lamp_parts:
    o.data.shade_smooth(); o.data.set_sharp_from_angle(angle=math.radians(CREASE))
# slot borders are sharp too, so a dark window does not smear the paint's shading
bm = bmesh.new(); bm.from_mesh(sk.data)
sh = bm.edges.layers.bool.get("sharp_edge") or bm.edges.layers.bool.new("sharp_edge")
for e in bm.edges:
    if len(e.link_faces) == 2 and e.link_faces[0].material_index != e.link_faces[1].material_index: e[sh] = True
bm.to_mesh(sk.data); bm.free()


def carry(o):
    """UVs and vertex colours from the near body."""
    me = o.data
    while len(me.uv_layers): me.uv_layers.remove(me.uv_layers[0])
    me.uv_layers.new(name=src.data.uv_layers[0].name if len(src.data.uv_layers) else "UVMap")
    for ca in list(me.color_attributes): me.color_attributes.remove(ca)
    m = o.modifiers.new("dt", "DATA_TRANSFER"); m.object = src
    if len(src.data.uv_layers):
        m.use_loop_data = True; m.data_types_loops = {"UV"}; m.loop_mapping = "POLYINTERP_NEAREST"
        m.layers_uv_select_src = "ALL"; m.layers_uv_select_dst = "NAME"
    if len(src.data.color_attributes):
        ca = src.data.color_attributes[0]
        me.color_attributes.new(ca.name, ca.data_type, "POINT" if ca.domain == "POINT" else "CORNER")
        if ca.domain == "POINT":
            m.use_vert_data = True; m.data_types_verts = {"COLOR_VERTEX"}; m.vert_mapping = "NEAREST"
        else:
            m.use_loop_data = True; m.data_types_loops = set(m.data_types_loops) | {"COLOR_CORNER"}
            m.loop_mapping = "POLYINTERP_NEAREST"
    apply_mods(o)


for o in [sk] + lamp_parts: carry(o)
if KV.get("normals", "0") == "1":     # the paint reflects like the near body: corner normals from its nearest face
    m = sk.modifiers.new("nrm", "DATA_TRANSFER"); m.object = src; m.use_loop_data = True
    m.data_types_loops = {"CUSTOM_NORMAL"}; m.loop_mapping = "POLYINTERP_LNORPROJ" if KV.get("lnor", "0") == "1" else "NEAREST_POLYNOR"
    apply_mods(sk)

# ---------------------------------------------------------------- 6. into the present model's place, and out
for q in lamp_objs:      # a lamp keeps its own UVs; its vertex colour is a lamp's: lit all over
    me = q.data
    if not len(me.uv_layers): me.uv_layers.new(name="UVMap")
    want = sk.data.color_attributes[0].name if len(sk.data.color_attributes) else "Col"
    for ca in list(me.color_attributes): me.color_attributes.remove(ca)
    ca = me.color_attributes.new(want, "FLOAT_COLOR", "POINT")
    ca.data.foreach_set("color", np.ones(len(me.vertices) * 4, np.float32))
parts = [sk] + lamp_parts + lamp_objs + ([badges] if badges else [])
for o in parts[1:]:
    if len(o.data.uv_layers) == 0: o.data.uv_layers.new(name="UVMap")
bpy.ops.object.select_all(action="DESELECT")
for o in parts: o.select_set(True)
bpy.context.view_layer.objects.active = sk
bpy.ops.object.join()
body = sk
for ca in list(body.data.color_attributes): pass
pname = pres_body.name; pmat = pres_body.matrix_world.copy(); pparent = pres_body.parent
bpy.data.objects.remove(pres_body, do_unlink=True)
body.name = "body"; body.data.name = "body"
body.data.transform(pmat.inverted()); body.matrix_world = pmat; body.parent = pparent
# drop unused slots
me = body.data; mi = np.empty(len(me.polygons), np.int32); me.polygons.foreach_get("material_index", mi)
used = sorted(set(mi.tolist())); remap = np.zeros(len(me.materials), np.int32)
mats = [me.materials[i] for i in used]
for k, i in enumerate(used): remap[i] = k
me.materials.clear()
for m_ in mats: me.materials.append(m_)
me.polygons.foreach_set("material_index", remap[mi])
if len(me.color_attributes):
    me.attributes.active_color_name = me.color_attributes[0].name; me.attributes.default_color_name = me.color_attributes[0].name
src_full = src     # kept for the lamp area check (not exported)

out_objs = [o for o in bpy.context.scene.objects if o.type == "MESH" and o is not src_full]
for o in out_objs: o.data.validate(clean_customdata=False)
total = sum(tris(o) for o in out_objs)
from collections import Counter
me.calc_loop_triangles()
log("body slots", dict(Counter(base(me.materials[t.material_index].name) for t in me.loop_triangles)))
log("OUT %s: %d triangles (%s)" % (OUT, total, ", ".join("%s %d" % (o.name, tris(o)) for o in out_objs)))
new_a = lamp_area(out_objs)
src_a = lamp_area([src_full]) if src_full is not None else {}
for n in LAMPS:
    for vn in VIEWS:
        r = src_a.get((n, vn), 0); c_ = new_a.get((n, vn), 0)
        if r == 0: continue
        pc = 100.0 * c_ / r
        log("LAMP AREA %s %s: %d of LOD1's %d cells (%.0f%%)" % (n, vn, c_, r, pc))
        if pc < 80 and r < 10: log("(%s from the %s: LOD1 shows only %d cm2, too small to judge)" % (n, vn, r))
        elif pc < 80: log("WARNING: %s seen from the %s shows only %.0f%% of LOD1's area (under 80%%)" % (n, vn, pc))
if total > BUDGET: raise SystemExit("over budget: %d > %d" % (total, BUDGET))
bpy.data.objects.remove(src_full, do_unlink=True)
bpy.ops.object.select_all(action="DESELECT")
for o in bpy.context.scene.objects: o.select_set(True)
bpy.context.view_layer.objects.active = body
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", use_selection=True, export_apply=True,
                          export_yup=True, export_materials="EXPORT", export_image_format="NONE",
                          export_texcoords=True, export_normals=True, export_tangents=False,
                          export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_extras=False,
                          export_animations=False)
log("done")
