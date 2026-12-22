"""Turns a bought or free ready made car (art_src/cars/sketchfab/<src>/<src>.glb) into a game ready car.

blender -b --factory-startup -P sf_build.py -- <src> <car_id>

Unlike the generated sculpts, these files come with real parts (paint, glass, lamps), so nothing is guessed:
recipes/<src>.py names the slot of every part and what is left out (plates, logos, guns, stands).
Reuses the wheels, badge spots, occlusion bake and export of art_src/cars/generated/tools/gen_build.py
(imported, not changed). Writes work/<src>/staging/<car_id>/ and work/<src>/build.json in the generated
folder's layout, so make_look.py and the game need no special case.
"""
import importlib.util, json, math, os, sys, time
import numpy as np
import bpy, bmesh
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

HERE = os.path.dirname(os.path.abspath(__file__))
SF = os.path.normpath(os.path.join(HERE, ".."))
GT = os.path.normpath(os.path.join(SF, "..", "generated", "tools"))
sys.path.insert(0, GT)
import gencommon as gc
A = gc.args()
SRC, CAR = A[0], A[1]
sp = importlib.util.spec_from_file_location("recipe", os.path.join(SF, "recipes", SRC + ".py"))
R = importlib.util.module_from_spec(sp); sp.loader.exec_module(R)
WD = gc.work_dir(SRC)
os.makedirs(os.path.join(gc.GEN, "hints"), exist_ok=True)
json.dump(R.HINTS, open(os.path.join(gc.GEN, "hints", SRC + ".json"), "w"), indent=1)


def vco(me):
    a = np.empty(len(me.vertices) * 3, np.float32); me.vertices.foreach_get("co", a)
    return a.reshape(-1, 3)


# ---------------------------------------------------------------- read
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=os.path.join(SF, SRC, SRC + ".glb"))
meshes = {}
for o in [o for o in bpy.data.objects if o.type == "MESH"]:
    o.data = o.data.copy()
    o.data.transform(o.matrix_world)
    if o.matrix_world.determinant() < 0:
        o.data.flip_normals()
    meshes[o.name] = o
for o in meshes.values():
    o.parent = None; o.matrix_world = Matrix.Identity(4)
for o in [o for o in bpy.data.objects if o.type != "MESH"]:
    bpy.data.objects.remove(o, do_unlink=True)
M0 = getattr(R, "TRANSFORM", Matrix.Identity(4))
for o in meshes.values():
    o.data.transform(M0)
if hasattr(R, "SHAPE"):     # the recipe's reshaping, in source units (a narrower track, wheels moved along the body)
    for n, o in meshes.items():
        o.data.vertices.foreach_set("co", np.ascontiguousarray(R.SHAPE(n, vco(o.data)), np.float32).ravel()); o.data.update()
used =[o for n, o in meshes.items() if R.slot_of(n, o.data.materials[0].name if o.data.materials and o.data.materials[0] else "") not in (None, "wheel")]
lo = np.min([vco(o.data).min(0) for o in used], 0); hi = np.max([vco(o.data).max(0) for o in used], 0)
wheels = R.wheels(meshes, vco)
ground = min(w["z"] - w["r"] for w in wheels.values())
k = R.HINTS["length_m"] / float(hi[1] - lo[1])
T = Matrix.Scale(k, 4) @ Matrix.Translation((-(lo[0] + hi[0]) / 2 if getattr(R, "CENTRE_X", False) else 0, -(lo[1] + hi[1]) / 2, -ground))
for o in meshes.values():
    o.data.transform(T)
for w in wheels.values():
    p = T @ Vector((w["x"], w["y"], w["z"]))
    w.update(x=p.x, y=p.y, z=p.z, r=w["r"] * k, width=w["width"] * k, rim_r=w["rim_r"] * k)
# both sides alike, each on the ground
for a, b in (("wheel_fl", "wheel_fr"), ("wheel_rl", "wheel_rr")):
    x = (wheels[a]["x"] - wheels[b]["x"]) / 2
    for key in ("y", "r", "width", "rim_r"):
        wheels[a][key] = wheels[b][key] = (wheels[a][key] + wheels[b][key]) / 2
    wheels[a]["x"], wheels[b]["x"] = x, -x
    for n in (a, b): wheels[n]["z"] = wheels[n]["r"]
size = (hi - lo) * k
dims = [float(size[0]), float(size[1]), float(hi[2] - ground) * k]
wheelbase = abs(wheels["wheel_fl"]["y"] - wheels["wheel_rl"]["y"])
json.dump({"src": SRC, "parts": ["paint", "tail", "head", "mirror", "badge"], "badges": [], "wheels": wheels, "belt_z": R.BELT, "dimensions": dims, "paint_hex": R.HINTS["paint_default"]},
          open(os.path.join(WD, "prep.json"), "w"), indent=1)
os.environ["GEN_NO_MAIN"] = "1"
import gen_build as gb
gb.scene = bpy.context.scene
gb.MATS = gb.mats()
log = gb.log
log("size w l h", [round(x, 3) for x in dims], "wheelbase %.3f" % wheelbase, {n: [round(w[q], 3) for q in "xyzr"] for n, w in wheels.items()})

# ---------------------------------------------------------------- parts to slots
by_slot, cabin_src, removed = {}, {}, []
_IMG = {}


def _images(mat):
    """The material's textures by use: base, emit, orm (occlusion, roughness, metal), as arrays (cached)."""
    out = {}
    for nd in (mat.node_tree.nodes if mat and mat.node_tree else []):
        lk = [l for o_ in nd.outputs for l in o_.links] if nd.type == "TEX_IMAGE" and nd.image is not None else []
        if not lk: continue
        to = lk[0].to_socket.name; tn = lk[0].to_node.type
        key = "base" if to == "Base Color" else "emit" if to == "Emission Color" else "orm" if tn == "SEPARATE_COLOR" else "rough" if to == "Roughness" else None
        if key is None: continue
        if nd.image.name not in _IMG:
            w, h = nd.image.size; a = np.empty(w * h * 4, np.float32); nd.image.pixels.foreach_get(a)
            _IMG[nd.image.name] = a.reshape(h, w, 4)[::2, ::2, :4].copy()
        out[key] = _IMG[nd.image.name]
    return out


def _islands(bm, c):
    bm.faces.index_update(); bm.faces.ensure_lookup_table(); nf = len(bm.faces)
    isl = -np.ones(nf, np.int64); k = 0
    for f in bm.faces:
        if isl[f.index] >= 0: continue
        st = [f]; isl[f.index] = k
        while st:
            g = st.pop()
            for v in g.verts:
                for h_ in v.link_faces:
                    if isl[h_.index] < 0: isl[h_.index] = k; st.append(h_)
        k += 1
    lo = np.full((k, 3), 9e9); hi = np.full((k, 3), -9e9)
    np.minimum.at(lo, isl, c); np.maximum.at(hi, isl, c)
    return isl, lo, hi, k


def enclosed(bm, cand, name, gap=0.06):
    """For faces of `name`: True where no ray from the face escapes to the open air without first meeting glass,
    and the face lies `gap` or more from the glass's border (its frame). Car space."""
    allb, glass = bmesh.new(), bmesh.new()
    for n2, o2 in meshes.items():
        m2 = o2.data.materials[0].name if o2.data.materials and o2.data.materials[0] else ""
        s2 = R.slot_of(n2, m2)
        if s2 is None or n2 == name: continue
        (glass if s2 == "glass" else allb).from_mesh(o2.data)
    allb.from_mesh(bm_copy_mesh(bm))
    bv_all = BVHTree.FromBMesh(allb); bv_gl = BVHTree.FromBMesh(glass) if len(glass.faces) else None
    from mathutils.kdtree import KDTree       # points along the glass's border (its open edges), 1 cm apart
    bmesh.ops.remove_doubles(glass, verts=glass.verts[:], dist=1e-4)
    pts = []
    for e in glass.edges:
        if len(e.link_faces) == 1:
            a_, b_ = e.verts[0].co, e.verts[1].co; k2 = max(1, int((b_ - a_).length / 0.01))
            pts += [a_.lerp(b_, t / k2) for t in range(k2 + 1)]
    kd = KDTree(max(1, len(pts)))
    for i, p_ in enumerate(pts): kd.insert(p_, i)
    kd.balance()
    dirs_ = []
    for i in range(48):     # evenly over the sphere
        z = 1 - (i + 0.5) * 2 / 48; a = i * 2.399963; r_ = math.sqrt(max(0, 1 - z * z))
        dirs_.append(Vector((r_ * math.cos(a), r_ * math.sin(a), z)))
    bm.faces.ensure_lookup_table(); out = np.zeros(len(cand), bool); nb_ = [0, 0]
    for k_, i in enumerate(cand):
        f = bm.faces[int(i)]; c = f.calc_center_median()
        if pts and kd.find(c)[2] < gap: nb_[0] += 1; continue
        seen = False
        for d in dirs_:
            if d.z < -0.25: continue        # no one looks at a car from under the road
            d = d.normalized(); o_ = c + d * 0.002
            h = bv_all.ray_cast(o_, d, 20.0); hg = bv_gl.ray_cast(o_, d, 20.0) if bv_gl is not None else (None, None, None, None)
            if h[0] is None and hg[0] is None: seen = True; break              # straight out into the air
        out[k_] = not seen; nb_[1] += seen
    log("%s: %d border points; %d candidates by the glass border, %d seen from outside" % (name, len(pts), nb_[0], nb_[1]))
    allb.free(); glass.free()
    return out


def bm_copy_mesh(bm):
    me = bpy.data.meshes.new("tmp_cut"); bm.to_mesh(me); return me


def face_slots(n, o, bm):
    """Slots face by face for a part drawn as one mesh (FACE_TEX): the recipe may first cut faces away (R.cut; the
    holes left are closed), then names each face's slot from its place, its island (loose piece) and its textures."""
    Ti = T.inverted(); bm.faces.ensure_lookup_table()
    cs = lambda: np.array([(Ti @ f.calc_center_median())[:] for f in bm.faces])
    if hasattr(R, "cut") or hasattr(R, "cut_inside"):
        c_ = cs(); kill = R.cut(n, c_) if hasattr(R, "cut") else np.zeros(len(c_), bool)
        if hasattr(R, "cut_inside"):     # parts standing free inside the cabin: only faces no one sees from outside
            cand = np.flatnonzero(R.cut_inside(n, c_) & ~kill); ok_ = enclosed(bm, cand, n)
            kill[cand[ok_]] = True; log("%s: %d inside candidates, %d cut (hidden from outside, 6 cm or more from the glass)" % (n, len(cand), int(ok_.sum())))
        if kill.any():
            key = lambda e: frozenset(tuple(round(c, 6) for c in v.co) for v in e.verts)
            old = {key(e) for e in bm.edges if e.is_boundary}
            bmesh.ops.delete(bm, geom=[f for f, k in zip(bm.faces, kill) if k], context="FACES")
            bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
            new = [e for e in bm.edges if e.is_boundary and key(e) not in old]
            r = bmesh.ops.holes_fill(bm, edges=new, sides=0); tf = bmesh.ops.triangulate(bm, faces=r["faces"])["faces"]
            tfs = set(tf); left_ = set(tf)
            while left_:      # each patch turns the way the panel round it faces (one hole at a time: several holes
                st = [left_.pop()]; patch = [st[0]]       # in different panels must not vote together)
                while st:
                    for e in st.pop().edges:
                        for g in e.link_faces:
                            if g in left_: left_.remove(g); st.append(g); patch.append(g)
                ref = sum((g.normal for f in patch for v in f.verts for g in v.link_faces if g not in tfs), Vector())
                for f in patch:
                    f.normal_update()
                    if f.normal.dot(ref) < 0: f.normal_flip()
            r = {"faces": tf}
            log("%s: %d faces cut away, %d open edges left, %d faces close the holes" % (n, int(kill.sum()), len(new), len(r["faces"])))
            bm.faces.ensure_lookup_table()
    wl = None
    if hasattr(R, "window"):    # painted windows become real ones: the panel is cut out, glass set inside, a frame wall round it
        c0 = cs(); n0_ = np.array([(Ti.to_3x3() @ f.normal).normalized()[:] for f in bm.faces])
        i0, lo0, hi0, k0 = _islands(bm, c0)
        win = R.window(n, c0, n0_, {"id": i0, "lo": lo0, "hi": hi0, "n": np.bincount(i0, minlength=k0)})
        if win.any():
            d_ = float(getattr(R, "WINDOW_INSET", 0.015)); wl = bm.faces.layers.int.new("win")
            wf = [f for f, k_ in zip(bm.faces, win) if k_]; ws = set(wf)
            vn = {}
            for f in wf:
                for v in f.verts: vn[v] = vn.get(v, Vector()) + f.normal * f.calc_area()
            r = bmesh.ops.duplicate(bm, geom=wf); vm = r["vert_map"]
            for v_old, v_new in list(vm.items()):
                if isinstance(v_old, bmesh.types.BMVert) and v_old in vn: v_new.co -= vn[v_old].normalized() * d_
            for g in r["geom"]:
                if isinstance(g, bmesh.types.BMFace): g[wl] = 1
            walls = 0
            for e in {e for f in wf for e in f.edges}:
                inside = [f for f in e.link_faces if f in ws]
                if len(inside) != 1: continue
                a_, b_ = e.verts
                try: fw = bm.faces.new([a_, b_, vm[b_], vm[a_]])
                except ValueError: continue
                fw.normal_update()
                if fw.normal.dot(inside[0].calc_center_median() - (a_.co + b_.co) / 2) < 0: fw.normal_flip()
                fw[wl] = 2; walls += 1
            bmesh.ops.delete(bm, geom=wf, context="FACES_ONLY")
            bm.faces.ensure_lookup_table()
            log("%s: %d window faces cut out, glass set %.3f m inside, %d frame wall faces" % (n, len(wf), d_, walls))
    c = cs(); nf = len(bm.faces)
    uvl = bm.loops.layers.uv.active; uv = np.array([np.mean([l[uvl].uv[:] for l in f.loops], 0) for f in bm.faces]) if uvl else np.zeros((nf, 2))
    tex = {}
    for k, a in _images(o.data.materials[0] if o.data.materials else None).items():
        h, w = a.shape[:2]; px = a[np.clip(((uv[:, 1] % 1) * h).astype(int), 0, h - 1), np.clip(((uv[:, 0] % 1) * w).astype(int), 0, w - 1)]
        tex[k] = px[:, :3]; tex[k + "_alpha"] = px[:, 3]
    isl, lo, hi, k = _islands(bm, c)
    nrm = np.array([(Ti.to_3x3() @ f.normal).normalized()[:] for f in bm.faces])
    out = R.face_slot(n, c, nrm, tex, {"id": isl, "lo": lo, "hi": hi, "n": np.bincount(isl, minlength=k)})
    if wl is not None:
        for i, f in enumerate(bm.faces):
            if f[wl] == 1: out[i] = "glass"
            elif f[wl] == 2: out[i] = getattr(R, "WINDOW_FRAME", "gloss_black")
    cnt = {}
    for t in out: cnt[t] = cnt.get(t, 0) + 1
    log("%s: %d faces in %d loose pieces: %s" % (n, nf, k, cnt))
    gone = [i for i, t in enumerate(out) if t is None]
    if gone: removed.append((n + " (cut)", (T @ Vector(c[gone].mean(0))).to_tuple()))
    return out

PROXY = {} if os.environ.get("SF_NO_PROXY") else getattr(R, "PROXY", {}); PROXY_ME = {}
for n, (ps, vox, ntri) in PROXY.items():
    # a part too heavy or too open to keep (a honeycomb, a mesh grille) becomes one closed sheet of its own shape:
    # a voxel shell, reduced, in the given slot; the panel it stood for is closed again
    o = meshes[n]; sm_ = o.modifiers.new("thick", "SOLIDIFY"); sm_.thickness = 2.5 * vox; sm_.offset = 0
    m_ = o.modifiers.new("vox", "REMESH"); m_.mode = "VOXEL"; m_.voxel_size = vox; gb.apply_mods(o)
    keep = getattr(R, "PROXY_KEEP", {}).get(n)
    if keep:      # only the fields the recipe names (car space boxes); a sheet elsewhere would come up through the paint
        bm = bmesh.new(); bm.from_mesh(o.data)
        out_ = [f for f in bm.faces if not any(all(lo_[k] <= f.calc_center_median()[k] <= hi_[k] for k in range(3)) for lo_, hi_ in keep)]
        bmesh.ops.delete(bm, geom=out_, context="FACES"); bm.to_mesh(o.data); bm.free()
    gb.decimate(o, ntri); PROXY_ME[n] = o.data.copy(); log("proxy %s: a closed %s sheet of %d faces (voxel %.3f m)" % (n, ps, len(o.data.polygons), vox))
for n, o in meshes.items():
    m = o.data.materials[0].name if o.data.materials and o.data.materials[0] else ""
    if n in PROXY: continue      # joined after the visibility step: a new sheet must not hide the author's panels from the sky
    s = R.slot_of(n, m)
    if s is None:
        c = vco(o.data); removed.append((n, ((c.min(0) + c.max(0)) / 2).tolist()))
    if s in (None, "wheel"):
        continue
    bm = bmesh.new(); bm.from_mesh(o.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=2e-5)
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    groups = {}
    if n in getattr(R, "FACE_TEX", ()):
        per_face = face_slots(n, o, bm)
        for f, t in zip(bm.faces, per_face):
            groups.setdefault(None if t == "wheel" else t, []).append(f.index)
    else:
        for f in bm.faces:
            t = s(f.calc_center_median()) if callable(s) else s
            groups.setdefault(t, []).append(f.index)
    bm.to_mesh(o.data); bm.free()
    for t, ids in groups.items():
        if t is None: continue
        dst, t2 = (cabin_src, t[6:]) if t.startswith("cabin:") else (by_slot, t)
        dst.setdefault(t2, []).append((o.data, set(ids)))


def gather(lst, slot, name):
    bm = bmesh.new()
    for me, ids in lst:
        b2 = bmesh.new(); b2.from_mesh(me)
        if len(ids) < len(b2.faces):
            bmesh.ops.delete(b2, geom=[f for f in b2.faces if f.index not in ids], context="FACES")
        for layer in list(b2.loops.layers.uv.values()): b2.loops.layers.uv.remove(layer)
        t = bpy.data.meshes.new("t"); b2.to_mesh(t); b2.free()
        for at in list(t.attributes):
            if at.name not in ("position", ".edge_verts", ".corner_vert", ".corner_edge") and not at.is_required:
                try: t.attributes.remove(at)
                except Exception: pass
        bm.from_mesh(t); bpy.data.meshes.remove(t)
    for f in bm.faces:
        f.material_index = gb.SLOT[slot]; f.smooth = True
    return gb.new_obj(name, bm)


src = {s: gather(v, s, "src_" + s) for s, v in by_slot.items()}
cab = {s: gather(v, s, "cab_" + s) for s, v in cabin_src.items()}
RIM_ME = {n: meshes[n].data.copy() for n in getattr(R, 'RIM', ())}
# the author's detail (normal map, roughness) of the parts the recipe names, kept with their UVs and materials for the LOD0 bake
DETAIL = {n: meshes[n].data.copy() for n in getattr(R, "DETAIL", ()) if n in meshes}
for o in meshes.values(): bpy.data.objects.remove(o, do_unlink=True)

# ---------------------------------------------------------------- keep the skin the world sees
# Ready made panels are often two skins a few millimetres apart: simplified, they cross and flicker. Each face is
# scored by how much open sky reaches it; unseen faces go, and so does a face lying within SKIN of a much better seen one.
SEE = {"glass", "lamp_lens", "tail_lens"}
SKIN = getattr(R, "SKIN", 0.014)
bm = bmesh.new(); owner = []
for s, o in src.items():
    if s not in SEE:
        bm.from_mesh(o.data); owner += [s] * len(o.data.polygons)
bvh = BVHTree.FromBMesh(bm); bm.free()
N = 36; dirs = []
ZSPAN = 1.22
for i in range(N):
    z = 1 - (i + 0.5) * ZSPAN / N; a = i * 2.399963; r_ = math.sqrt(max(0, 1 - z * z))
    dirs.append(Vector((r_ * math.cos(a), r_ * math.sin(a), z)))
if getattr(R, "VIS_LOW", False):     # VIS_LOW: low faces seen from in front and below count too; sixteen more directions
    for i in range(16):              # below the usual ones, so the sky above is sampled as densely as before
        z = -0.22 - (i + 0.5) * 0.48 / 16; a = i * 2.399963 + 0.7; r_ = math.sqrt(max(0, 1 - z * z))
        dirs.append(Vector((r_ * math.cos(a), r_ * math.sin(a), z)))


def score(o):
    b = bmesh.new(); b.from_mesh(o.data); b.normal_update(); fr, bk = [], []
    for f in b.faces:
        c = f.calc_center_median(); nr = f.normal; q = [0, 0]
        for d in dirs:
            dn = d.dot(nr)
            if abs(dn) < 0.05: continue
            i = 0 if dn > 0 else 1
            if bvh.ray_cast(c + nr * (0.0004 if i == 0 else -0.0004), d, 8.0)[0] is None: q[i] += 1
        fr.append(q[0]); bk.append(q[1])
    return b, fr, bk


def sheets_to_turn(b, fr, bk):
    """Whole sheets are turned, never single faces: faces that already agree along a shared edge vote together,
    so one badly lit face inside a smooth panel cannot end up facing the other way (it would show as a dark chip)."""
    n = len(b.faces); up = list(range(n))

    def root(i):
        while up[i] != i: up[i] = up[up[i]]; i = up[i]
        return i
    key = {}; vid = [key.setdefault(tuple(round(c, 5) for c in v.co), len(key)) for v in b.verts]
    half = {}
    for i, f in enumerate(b.faces):
        vs = [vid[v.index] for v in f.verts]
        for a_, b_ in zip(vs, vs[1:] + vs[:1]): half.setdefault((a_, b_), []).append(i)
    for (a_, b_), fs in half.items():
        for i in fs:
            for j in half.get((b_, a_), ()): up[root(i)] = root(j)
    vote = {}
    for i, f in enumerate(b.faces): vote[root(i)] = vote.get(root(i), 0.0) + (bk[i] - fr[i]) * f.calc_area()
    return [vote[root(i)] > 0 for i in range(n)]


SC, seen = {}, []
from mathutils.kdtree import KDTree
_pos = [(tuple(v.co), s) for s, o in src.items() for v in o.data.vertices]
KD_ALL = KDTree(len(_pos)); [KD_ALL.insert(p_, i) for i, (p_, _) in enumerate(_pos)]; KD_ALL.balance()
SLOT_OF_POS = [s for _, s in _pos]
for s, o in src.items():
    SC[s] = score(o)
    if s not in SEE: seen += [max(x, y) for x, y in zip(SC[s][1], SC[s][2])]
for s, o in src.items():
    b, fr, bk = SC[s]; b.faces.ensure_lookup_table(); hid = skin = flip = 0; dead = []
    turn = sheets_to_turn(b, fr, bk)
    for i, f in enumerate(b.faces):
        v = max(fr[i], bk[i])
        if v == 0 and s not in SEE: dead.append(f); hid += 1; continue
        if s not in SEE:
            c = f.calc_center_median(); under = False
            for sd in (1, -1):
                h = bvh.ray_cast(c + f.normal * sd * 0.0002, f.normal * sd, SKIN)
                if h[0] is not None and abs(h[1].dot(f.normal)) > 0.6 and v < 0.45 * seen[h[2]]: under = True; break
                if s == "satin":        # the dark inner shell close behind the paint never shows on purpose
                    h = bvh.ray_cast(c + f.normal * sd * 0.0002, f.normal * sd, 0.035)
                    if h[0] is not None and owner[h[2]] == "paint" and abs(h[1].dot(f.normal)) > 0.6 and v < 0.9 * seen[h[2]]: under = True; break
            if under: dead.append(f); skin += 1; continue
        fv, bv_ = (bk[i], fr[i]) if turn[i] else (fr[i], bk[i])
        if fv == 0 and bv_ >= 3: turn[i] = not turn[i]      # a face no sky reaches from its front, but some from its back,
        if turn[i]: f.normal_flip(); flip += 1             # faces the wrong way whatever its sheet votes (recess walls)
    n0 = len(b.faces); bmesh.ops.delete(b, geom=dead, context="FACES")
    # crumbs left by the two rules: islands smaller than 4 cm2 of a panel slot
    left = set(b.faces); crumbs = []
    while left and s in ("paint", "satin", "gloss_black", "trim", "grille"):
        st = [left.pop()]; isl = [st[0]]
        while st:
            for e in st.pop().edges:
                for g in e.link_faces:
                    if g in left: left.remove(g); st.append(g); isl.append(g)
        if sum(g.calc_area() for g in isl) < 0.0004:
            # a small piece that borders another slot is part of a larger surface (a face split by colour): keep it
            vs = {v for g in isl for v in g.verts}
            if not any(SLOT_OF_POS[j] != s for v in vs for _, j, _ in KD_ALL.find_range(v.co, 1e-5)): crumbs += isl
    bmesh.ops.delete(b, geom=crumbs, context="FACES")
    if getattr(R, "FILL_HOLES", 0) and s in ("paint", "satin", "gloss_black"):
        # small holes in a panel (a missing or torn triangle): closed loops of open edges under FILL_HOLES metres round,
        # not bordering another slot (those are seams, not holes)
        bmesh.ops.remove_doubles(b, verts=b.verts[:], dist=1e-5)
        open_e = {e for e in b.edges if len(e.link_faces) == 1}; seen_e = set(); filled = 0
        for e0 in list(open_e):
            if e0 in seen_e: continue
            loop = []; st = [e0]
            while st:
                e = st.pop()
                if e in seen_e: continue
                seen_e.add(e); loop.append(e)
                for v in e.verts:
                    for e2 in v.link_edges:
                        if e2 in open_e and e2 not in seen_e: st.append(e2)
            per = sum(e.calc_length() for e in loop)
            if per > float(R.FILL_HOLES) or len(loop) < 3: continue
            vs = {v for e in loop for v in e.verts}
            if any(SLOT_OF_POS[j] != s for v in vs for _, j, _ in KD_ALL.find_range(v.co, 1e-5)): continue
            r_ = bmesh.ops.holes_fill(b, edges=loop, sides=0); t_ = bmesh.ops.triangulate(b, faces=r_["faces"])["faces"]; filled += len(t_)
            ref = sum((f.normal for e in loop for f in e.link_faces if f not in t_), Vector())
            for f in t_:
                f.normal_update()
                if f.normal.dot(ref) < 0: f.normal_flip()
        log("slot %s: %d faces close small holes" % (s, filled))
    b.to_mesh(o.data); b.free()
    log("slot %-12s faces %7d unseen %6d inner skin %6d crumbs %5d turned %6d left %6d" % (s, n0, hid, skin, len(crumbs), flip, len(o.data.polygons)))
src = {s: o for s, o in src.items() if len(o.data.polygons)}
if hasattr(R, "MIRROR_FILL"):
    # a car is near symmetric: inside the recipe's boxes (car space, the good side's x), a face of the good side whose
    # mirror image has no face on the other side is copied across (a panel lost or never drawn on one side)
    from mathutils.kdtree import KDTree
    cen_all = [(Vector(f.center), s) for s, o in src.items() for f in o.data.polygons]
    kdc = KDTree(len(cen_all)); [kdc.insert(c_, i) for i, (c_, _) in enumerate(cen_all)]; kdc.balance()
    for (lo_, hi_) in R.MIRROR_FILL:
        added = 0
        for s, o in src.items():
            bm = bmesh.new(); bm.from_mesh(o.data); bm.faces.ensure_lookup_table(); new_ = []
            for f in list(bm.faces):
                c_ = f.calc_center_median()
                if not all(lo_[k] <= c_[k] <= hi_[k] for k in range(3)): continue
                m_ = Vector((-c_.x, c_.y, c_.z))
                if kdc.find(m_)[2] is not None and kdc.find(m_)[2] < 0.006: continue
                vs = [bm.verts.new((-v.co.x, v.co.y, v.co.z)) for v in reversed(f.verts)]
                try: g = bm.faces.new(vs); g.material_index = f.material_index; g.smooth = f.smooth; new_.append(g)
                except ValueError: pass
            added += len(new_); bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5); bm.to_mesh(o.data); bm.free()
        log("mirror fill in %s..%s: %d faces copied across" % (tuple(lo_), tuple(hi_), added))
if hasattr(R, "CLEAR_ABOVE_PAINT") and "paint" in src:
    # inside the recipe's boxes (car space) no dark part may stand on the outside of the paint: faces of other panel
    # slots lying within 15 mm of the paint skin, outside or just under it, go (they show as dark flecks through it)
    bvP = BVHTree.FromObject(src["paint"], bpy.context.evaluated_depsgraph_get())
    for s in ("satin", "gloss_black", "grille", "trim", "metal"):
        if s not in src: continue
        bm = bmesh.new(); bm.from_mesh(src[s].data); dead = []
        for f in bm.faces:
            c_ = f.calc_center_median()
            if not any(all(lo_[k] <= c_[k] <= hi_[k] for k in range(3)) for lo_, hi_ in R.CLEAR_ABOVE_PAINT): continue
            q = bvP.find_nearest(c_, 0.015)
            if q[0] is not None: dead.append(f)     # outside, or a liner close under it that pokes through once reduced
        bmesh.ops.delete(bm, geom=dead, context="FACES"); bm.to_mesh(src[s].data); bm.free()
        if dead: log("clear above paint: %d %s faces" % (len(dead), s))
for lo_, hi_ in getattr(R, "CABIN_CUT", []):
    # cabin parts reaching out past the glass (a dash poking through the windscreen's foot) go inside the recipe's boxes
    for s, o_ in cab.items():
        bm = bmesh.new(); bm.from_mesh(o_.data)
        dead = [f for f in bm.faces if all(lo_[k] <= f.calc_center_median()[k] <= hi_[k] for k in range(3))]
        bmesh.ops.delete(bm, geom=dead, context="FACES"); bm.to_mesh(o_.data); bm.free()
        if dead: log("cabin cut: %d %s faces" % (len(dead), s))
if hasattr(R, "TWO_SIDED"):
    # an open body (a buggy's shell) sees sky from inside too, so the turning vote can leave a recess wall facing in:
    # inside the recipe's boxes (car space) each panel face gets a copy facing the other way
    for (lo_, hi_) in R.TWO_SIDED:
        for s in ("paint", "satin", "gloss_black"):
            if s not in src: continue
            bm = bmesh.new(); bm.from_mesh(src[s].data); n_ = 0
            for f in list(bm.faces):
                c_ = f.calc_center_median()
                if all(lo_[k] <= c_[k] <= hi_[k] for k in range(3)):
                    vs = [bm.verts.new(v.co) for v in reversed(f.verts)]
                    g = bm.faces.new(vs); g.material_index = f.material_index; g.smooth = f.smooth; n_ += 1
            bm.to_mesh(src[s].data); bm.free(); log("two sided %s in %s..%s: %d faces" % (s, tuple(lo_), tuple(hi_), n_))
for n, (ps, _, _) in PROXY.items():
    me_ = PROXY_ME[n]
    me_.polygons.foreach_set("material_index", np.zeros(len(me_.polygons), np.int32))
    if ps in src:
        b_ = bmesh.new(); b_.from_mesh(src[ps].data); t_ = gather([(me_, set(range(len(me_.polygons))))], ps, "px")
        b_.from_mesh(t_.data); b_.to_mesh(src[ps].data); b_.free()
    else:
        src[ps] = gather([(me_, set(range(len(me_.polygons))))], ps, "src_" + ps)
if hasattr(R, "SIDE_GLASS"):
    # a door window the author left open: inside the recipe's box (car space: y range, z range), the cells a ray from
    # the side passes through to the middle of the car, closed above, below, in front and behind, get a pane of the
    # game's glass; its x follows the frame round it (each open cell takes the mean of its neighbours until it settles)
    bmA = bmesh.new()
    for k_, o in src.items():
        if k_.startswith("cabin"): continue
        me = o.data.copy(); bmA.from_mesh(me); bpy.data.meshes.remove(me)
    bvA = BVHTree.FromBMesh(bmA); bmA.free()
    (ya, yb), (za, zb) = R.SIDE_GLASS["y"], R.SIDE_GLASS["z"]; cs = 0.02
    ys_ = np.arange(ya, yb + 1e-6, cs); zs_ = np.arange(za, zb + 1e-6, cs)
    gl = bmesh.new(); made = 0
    for sd in (1, -1):
        hx = np.full((len(zs_), len(ys_)), np.nan)
        for i, z in enumerate(zs_):
            for j, y in enumerate(ys_):
                h = bvA.ray_cast(Vector((sd * 3.0, y, z)), Vector((-sd, 0, 0)), 3.0)
                if h[0] is not None: hx[i, j] = h[0].x
        op = np.isnan(hx); enc = op.copy()
        for i in range(len(zs_)):
            for j in range(len(ys_)):
                if op[i, j]:
                    enc[i, j] = (~op[:i, j]).any() and (~op[i + 1:, j]).any() and (~op[i, :j]).any() and (~op[i, j + 1:]).any()
        x = np.where(op, np.nanmean(hx), hx)
        for _ in range(200):
            xp = np.pad(x, 1, mode="edge"); avg = (xp[:-2, 1:-1] + xp[2:, 1:-1] + xp[1:-1, :-2] + xp[1:-1, 2:]) / 4
            x = np.where(op, avg, hx)
        enc &= np.abs(x) >= R.SIDE_GLASS.get("xmin", 0.5)      # a pane deep inside (at the cowl, the bulkhead) is not a window
        vid = {}
        def V(i, j):
            if (i, j) not in vid:
                ii, jj = min(i, len(zs_) - 1), min(j, len(ys_) - 1)
                vid[(i, j)] = gl.verts.new((float(x[ii, jj]) - sd * 0.004, float(ya + j * cs - cs / 2), float(za + i * cs - cs / 2)))
            return vid[(i, j)]
        for i in range(len(zs_)):
            for j in range(len(ys_)):
                if enc[i, j]:
                    q = [V(i, j), V(i, j + 1), V(i + 1, j + 1), V(i + 1, j)]
                    f = gl.faces.new(q if sd < 0 else list(reversed(q))); made += 1
        log("side glass %s: %d open cells of %d cm closed with glass" % ("left" if sd > 0 else "right", int(enc.sum()), int(cs * 100)))
    if made:
        bmesh.ops.triangulate(gl, faces=gl.faces[:])
        for f in gl.faces: f.material_index = gb.SLOT["glass"]; f.smooth = True
        me_ = bpy.data.meshes.new("sg"); gl.to_mesh(me_)
        if "glass" in src:
            gl2 = bmesh.new(); gl2.from_mesh(src["glass"].data); gl2.from_mesh(me_); gl2.to_mesh(src["glass"].data); gl2.free()
            bpy.data.meshes.remove(me_)
        else:
            src["glass"] = gather([(me_, set(range(made * 2)))], "glass", "src_glass")
    gl.free()
for o in list(src.values()) + list(cab.values()): gb.shade(o, R.HINTS.get("crease_deg", 38))

# ---------------------------------------------------------------- levels
WEIGHT = {"paint": 5.0, "glass": 1.2, "satin": 1.6, "gloss_black": 1.0, "grille": 0.7, "trim": 0.4, "metal": 0.8}
WEIGHT.update(getattr(R, "WEIGHT", {}))
FAR_SKIP = {"trim", "lamp_bowl", "lamp_lens", "tail_lens"}   # lamp insides and trim, far below a pixel at LOD3
FAR_KEEP = {"glass", "lights_on", "blade_light", "tail_light", "brake"}


def far_clean(o, s, level):
    """The far levels (LOD2, LOD3) start from the outside skin: panels welded into one skin, faces no one sees from
    outside (the cabin, the underside's insides, the backs of brackets) and small loose bits (bolts, studs) gone, flat
    regions merged first; the decimation then shapes what is left. Glass and lamps stay whole."""
    c = gb.copy_obj(o, "far_" + s); bm = bmesh.new(); bm.from_mesh(c.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=0.001)
    n0 = len(bm.faces); hid = small = 0
    if s == "glass":     # one sheet of glass: the inner skin (its face sees no sky through the outer one) goes
        bm.normal_update(); dead = []
        for f in bm.faces:
            ctr = f.calc_center_median(); nr = f.normal
            if not any(bvh_all.ray_cast(ctr + (d if d.dot(nr) > 0 else -d) * 0.003, d if d.dot(nr) > 0 else -d, 30.0)[0] is None for d in FAR_DIRS):
                dead.append(f)
        if len(dead) < len(bm.faces): hid = len(dead); bmesh.ops.delete(bm, geom=dead, context="FACES")
        if level == 3:      # glass panels are near flat: merge them by angle (no collapse, so no holes), then triangles
            bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(7), verts=bm.verts[:], edges=bm.edges[:], delimit={"NORMAL"})
            bmesh.ops.triangulate(bm, faces=bm.faces[:], quad_method="BEAUTY", ngon_method="BEAUTY")
    if s not in FAR_KEEP:
        bm.normal_update(); dead = []
        for f in bm.faces:
            ctr = f.calc_center_median(); nr = f.normal; seen_ = False
            for sd in (1, -1):
                for d in FAR_DIRS:
                    d2 = d if d.dot(nr * sd) > 0 else -d
                    if bvh_all.ray_cast(ctr + d2 * 0.003, d2, 30.0)[0] is None: seen_ = True; break
                if seen_: break
            if not seen_: dead.append(f)
        hid = len(dead); bmesh.ops.delete(bm, geom=dead, context="FACES")
        amin = 0.004 if level == 3 else 0.0015; left = set(bm.faces); crumbs = []
        while left:
            st = [left.pop()]; isl = [st[0]]
            while st:
                for e in st.pop().edges:
                    for g in e.link_faces:
                        if g in left: left.remove(g); st.append(g); isl.append(g)
            if sum(g.calc_area() for g in isl) < amin: crumbs += isl
        small = len(crumbs); bmesh.ops.delete(bm, geom=crumbs, context="FACES")
        bmesh.ops.triangulate(bm, faces=bm.faces[:])
    if s == "glass" and level == 3:     # far off, the cabin behind is gone: the windows are dark and opaque
        for f in bm.faces: f.material_index = gb.SLOT["gloss_black"]
    bm.to_mesh(c.data); bm.free()
    log("far %s %s: %d faces, %d unseen, %d in small bits, %d left" % (level, s, n0, hid, small, len(c.data.polygons)))
    return c


FAR_DIRS = []
for i in range(14):
    z = 1 - (i + 0.5) * 2 / 14; a = i * 2.399963; r_ = math.sqrt(max(0, 1 - z * z))
    FAR_DIRS.append(Vector((r_ * math.cos(a), r_ * math.sin(a), z)))


def share(counts, budget):
    out, left, todo = {}, budget, dict(counts)
    while todo:
        tw = sum(WEIGHT.get(s, 0.5) for s in todo)
        done = [s for s in todo if todo[s] <= left * WEIGHT.get(s, 0.5) / tw]
        if not done:
            for s in todo: out[s] = max(8, int(left * WEIGHT.get(s, 0.5) / tw))
            break
        for s in done: out[s] = todo.pop(s); left -= out[s]
    return out


_SRC_N = {}


def source_normals(o, src_o):
    """The simplified panel reflects like the one the author drew: every corner takes the author's smoothed normal at
    the nearest point of a source face that faces the same way, so an edge never takes the normal of the wall behind it."""
    if src_o.name not in _SRC_N:
        m = src_o.data; m.calc_loop_triangles(); nt = len(m.loop_triangles)
        tl = np.empty(nt * 3, np.int64); m.loop_triangles.foreach_get("loops", tl); tl = tl.reshape(-1, 3)
        tv = np.empty(nt * 3, np.int64); m.loop_triangles.foreach_get("vertices", tv); tv = tv.reshape(-1, 3)
        cn = np.empty(len(m.loops) * 3, np.float32); m.corner_normals.foreach_get("vector", cn); cn = cn.reshape(-1, 3)
        co = np.empty(len(m.vertices) * 3, np.float32); m.vertices.foreach_get("co", co); co = co.reshape(-1, 3)
        _SRC_N[src_o.name] = (BVHTree.FromPolygons([tuple(v) for v in co], [tuple(int(x) for x in r) for r in tv]), co[tv], cn[tl])
    tree, P, C = _SRC_N[src_o.name]; me = o.data; out = np.zeros((len(me.loops), 3), np.float64); lost = 0
    for f in me.polygons:
        fn = f.normal; mid = f.center
        for l in f.loop_indices:
            q = me.vertices[me.loops[l].vertex_index].co.lerp(mid, 0.04); h = tree.find_nearest(q); hit = None
            if h[0] is not None and h[1].dot(fn) > 0.7: hit = h
            else:
                near = [x for x in tree.find_nearest_range(q, 0.02) if x[1].dot(fn) > 0.7]
                if near: hit = min(near, key=lambda x: x[3])
            if hit is None: out[l] = fn; lost += 1; continue
            a, b_, c = P[hit[2]]; pt = np.array(hit[0]); v0, v1, v2 = b_ - a, c - a, pt - a
            d00, d01, d11, d20, d21 = v0 @ v0, v0 @ v1, v1 @ v1, v2 @ v0, v2 @ v1; den = d00 * d11 - d01 * d01
            w1, w2 = ((d11 * d20 - d01 * d21) / den, (d00 * d21 - d01 * d20) / den) if abs(den) > 1e-18 else (1 / 3, 1 / 3)
            k_ = np.clip([1 - w1 - w2, w1, w2], 0, 1); n_ = k_ @ C[hit[2]]
            out[l] = n_ if n_ @ np.array(fn) > 0.3 * np.linalg.norm(n_) else fn
    out /= np.maximum(np.linalg.norm(out, axis=1, keepdims=True), 1e-9)
    # corners of one vertex that nearly agree share one normal (fewer vertices, no faceting)
    lv = np.empty(len(me.loops), np.int64); me.loops.foreach_get("vertex_index", lv)
    order = np.argsort(lv, kind="stable"); lim = math.cos(math.radians(22))
    for g in np.split(order, np.flatnonzero(np.diff(lv[order])) + 1):
        left = list(g)
        while left:
            near = out[left] @ out[left[0]] > lim; near[0] = True; same = [l for l, k_ in zip(left, near) if k_]
            m_ = out[same].mean(0); out[same] = m_ / max(np.linalg.norm(m_), 1e-9); left = [l for l, k_ in zip(left, near) if not k_]
    if "sharp_edge" in me.attributes: me.attributes.remove(me.attributes["sharp_edge"])
    me.normals_split_custom_set([tuple(v) for v in out]); log("author's normals on %s: %d corners, %d without a match" % (o.name, len(out), lost))


def split4(c, room):
    """Splits the largest triangles of c in four on their own plane (all of them if there is room), and the
    neighbours of a split edge in two or three, so no crack opens. Plain arrays (the bmesh subdivider crashes on some
    sliver triangles)."""
    me = c.data; me.calc_loop_triangles()
    co = vco(me).astype(np.float64); tv = np.empty(len(me.loop_triangles) * 3, np.int64); me.loop_triangles.foreach_get("vertices", tv); tv = tv.reshape(-1, 3)
    mat = me.polygons[0].material_index if len(me.polygons) else 0
    area = np.linalg.norm(np.cross(co[tv[:, 1]] - co[tv[:, 0]], co[tv[:, 2]] - co[tv[:, 0]]), axis=1)
    n_split = len(tv) if 3 * len(tv) <= room else max(1, int(room / 3.6))
    sel = np.zeros(len(tv), bool); sel[np.argsort(-area)[:n_split]] = True
    mid = {}; verts = [tuple(v) for v in co]
    def m_(a, b):
        k = (a, b) if a < b else (b, a)
        if k not in mid: mid[k] = len(verts); verts.append(tuple((co[a] + co[b]) / 2))
        return mid[k]
    for t in tv[sel]:
        for i in range(3): m_(t[i], t[(i + 1) % 3])
    faces = []
    for t, sp in zip(tv, sel):
        a, b, c3 = (int(x) for x in t)
        if sp:
            ab, bc, ca = mid[tuple(sorted((a, b)))], mid[tuple(sorted((b, c3)))], mid[tuple(sorted((c3, a)))]
            faces += [(a, ab, ca), (ab, b, bc), (ca, bc, c3), (ab, bc, ca)]
        else:
            loop = []
            for x, y in ((a, b), (b, c3), (c3, a)):
                loop.append(x); k = (x, y) if x < y else (y, x)
                if k in mid: loop.append(mid[k])
            faces += [(loop[0], loop[i], loop[i + 1]) for i in range(1, len(loop) - 1)]
    new = bpy.data.meshes.new(me.name + "_s"); new.from_pydata(verts, [], faces)
    for m in me.materials: new.materials.append(m)
    new.polygons.foreach_set("material_index", np.full(len(faces), mat, np.int32))
    old = c.data; c.data = new; bpy.data.meshes.remove(old)


def level_of(parts, budget, name):
    parts = {s: o for s, o in parts.items() if not (name == "body_3" and s in FAR_SKIP)}
    far = {}
    if name in ("body_2", "body_3") and getattr(R, "FAR_CLEAN", True):     # FAR_CLEAN = False in a recipe: off
        far = {s: far_clean(o, s, int(name[-1])) for s, o in parts.items()}
        far = {s: f for s, f in far.items() if len(f.data.polygons)}
        parts = {s: o for s, o in parts.items() if s in far}
    cnt = {s: len((far.get(s) or o).data.polygons) for s, o in parts.items()}
    tgt = share(cnt, budget); objs = []
    if "glass" in tgt and getattr(R, "FAR_CLEAN", True):       # every window stays glass, at every level
        tgt["glass"] = min(cnt["glass"], max(tgt["glass"], 1500 if name == "body_3" else int(os.environ.get("SF_GLASS2", 2200))))
    for s, o in parts.items():
        c = gb.copy_obj(far.get(s) or o, name + "_" + s)
        if name == "body_3" and s == "glass":     # far off, nothing is drawn behind the windows: dark and opaque
            mi_ = np.full(len(c.data.polygons), gb.SLOT["gloss_black"], np.int32); c.data.polygons.foreach_set("material_index", mi_)
        if tgt[s] < cnt[s]:
            gb.decimate(c, tgt[s])
            gb.shade(c, R.HINTS.get("crease_deg", 38))
            if s in ("paint", "glass", "gloss_black"): source_normals(c, o)
        objs.append(c)
    for _ in range(3):      # many small loose pieces stop the collapse short of its share: ask again, a little lower
        have = sum(len(c.data.polygons) for c in objs)
        if have <= budget: break
        for c, s in zip(objs, parts):
            if tgt[s] < cnt[s]:
                gb.decimate(c, int(len(c.data.polygons) * budget / have * 0.92)); gb.shade(c, R.HINTS.get("crease_deg", 38))
                if s in ("paint", "glass", "gloss_black"): source_normals(c, parts[s])
    for c, s in zip(objs, parts):    # the collapse can fling a vertex of a tiny piece far off: such faces go
        q = vco(parts[s].data); lo_, hi_ = q.min(0) - 0.02, q.max(0) + 0.02; v = vco(c.data); out_ = np.any((v < lo_) | (v > hi_), 1)
        if out_.any():
            bm = bmesh.new(); bm.from_mesh(c.data); bm.verts.ensure_lookup_table()
            bmesh.ops.delete(bm, geom=[bm.verts[i] for i in np.flatnonzero(out_)], context="VERTS"); bm.to_mesh(c.data); bm.free()
            log("%s %s: %d stray vertices left the part's box, removed" % (name, s, int(out_.sum())))
    # the top model of a source lighter than its budget: the most weighted panels are split, each triangle in four on
    # its own plane (the shape does not change), and take the author's normals again
    have = sum(len(c.data.polygons) for c in objs)
    for c, s in sorted(zip(objs, parts), key=lambda q: -WEIGHT.get(q[1], 0.5)) * 2:   # twice: a light source splits again
        n0 = len(c.data.polygons)
        room = 0.86 * budget - have
        if name != "body_top" or room < 1000 or s not in ("paint", "satin", "gloss_black", "glass", "metal"):
            continue
        split4(c, room); have += len(c.data.polygons) - n0
        gb.shade(c, R.HINTS.get("crease_deg", 38))
        if s in ("paint", "glass", "gloss_black"): source_normals(c, parts[s])
        log("top: %s split, %d to %d faces" % (s, n0, len(c.data.polygons)))
    return gb.join(objs, name)


def body_uv0(o):
    while len(o.data.uv_layers): o.data.uv_layers.remove(o.data.uv_layers[0])
    o.data.uv_layers.new(name="UVMap")
    o.data.uv_layers[0].data.foreach_set("uv", np.full(len(o.data.loops) * 2, 0.995, np.float32))


def weld_uv(o, tol=0.02):
    """Corners of one vertex whose UVs nearly agree get one UV: otherwise every triangle ships its own vertices."""
    me = o.data; n = len(me.loops)
    uv = np.empty(n * 2, np.float32); me.uv_layers[0].data.foreach_get("uv", uv); uv = np.nan_to_num(uv.reshape(-1, 2), nan=0.995)
    lv = np.empty(n, np.int64); me.loops.foreach_get("vertex_index", lv)
    order = np.argsort(lv, kind="stable"); cut = np.flatnonzero(np.diff(lv[order])) + 1
    for g in np.split(order, cut):
        left = list(g)
        while left:
            a = left[0]; d = np.abs(uv[left] - uv[a]).max(1) < tol; d[0] = True     # never loops on a missing UV
            same = [l for l, k_ in zip(left, d) if k_]; uv[same] = uv[same].mean(0)
            left = [l for l, k_ in zip(left, d) if not k_]
    me.uv_layers[0].data.foreach_set("uv", uv.ravel())


def detail_maps(b, size):
    """The author's fine detail on the paint, baked from the source parts the recipe names (DETAIL) onto the LOD0
    atlas: the normal map (panel lines, vents) and how much rougher than the rest each spot is (wear). Never colour."""
    objs = []
    for n, me in DETAIL.items():
        o = bpy.data.objects.new("det_" + n, me); gb.link(o); objs.append(o)
    src_o = gb.join(objs, "detail_src")
    hid = {o: o.hide_render for o in gb.scene.objects}
    for o in gb.scene.objects: o.hide_render = o not in (b, src_o)
    nrm = np.zeros((size, size, 3), np.float32); nrm[:] = (0.5, 0.5, 1.0)
    if getattr(R, "DETAIL_NORMAL", True):
        a = gb.bake_image(b, "dn", size, "NORMAL", src=src_o, normal_space="TANGENT")[:, :, :3]
        hit = a[:, :, 2] > 0.3
        v = a * 2 - 1
        # only the fine detail: what differs from its own neighbourhood (the broad tilt is our simplified shape
        # disagreeing with the author's, which the shading normals already carry)
        rad = max(2, size // 256); wgt = hit.astype(np.float32)
        def box(x):
            for ax in (0, 1):
                c = np.cumsum(np.pad(x, [(rad + 1, rad) if i == ax else (0, 0) for i in range(x.ndim)], mode="edge"), axis=ax)
                x = (np.take(c, range(2 * rad + 1, c.shape[ax]), axis=ax) - np.take(c, range(0, c.shape[ax] - 2 * rad - 1), axis=ax)) / (2 * rad + 1)
            return x
        lowxy = box(v[:, :, :2] * wgt[..., None]) / np.maximum(box(wgt), 1e-3)[..., None]
        v[:, :, :2] = (v[:, :, :2] - lowxy) * float(getattr(R, "DETAIL_GAIN", 1.0)); v[:, :, 2] = 1.0
        v /= np.maximum(np.linalg.norm(v, axis=2, keepdims=True), 1e-6); nrm[hit] = (v[hit] + 1) / 2
        log("detail normal: %.1f%% of the atlas" % (100 * hit.mean()))
    for i, m in enumerate(src_o.data.materials):      # each part's roughness as light: 0.1 + 0.8 r (0 = no hit)
        mc = m.copy(); nt = mc.node_tree; bs = next(x for x in nt.nodes if x.type == "BSDF_PRINCIPLED"); ri = bs.inputs["Roughness"]
        ma = nt.nodes.new("ShaderNodeMath"); ma.operation = "MULTIPLY_ADD"; ma.inputs[1].default_value = 0.8; ma.inputs[2].default_value = 0.1
        if ri.links: nt.links.new(ri.links[0].from_socket, ma.inputs[0])
        else: ma.inputs[0].default_value = ri.default_value
        em = nt.nodes.new("ShaderNodeEmission"); nt.links.new(ma.outputs[0], em.inputs["Strength"])
        out = next(x for x in nt.nodes if x.type == "OUTPUT_MATERIAL" and x.is_active_output)
        nt.links.new(em.outputs[0], out.inputs["Surface"]); src_o.data.materials[i] = mc
    a = gb.bake_image(b, "dr", size, "EMIT", src=src_o)[:, :, 0]; hit = a > 0.05; r = (a - 0.1) / 0.8
    rough = np.zeros((size, size), np.float32)
    if hit.any():
        rough[hit] = np.clip((r[hit] - np.median(r[hit])) * float(getattr(R, "DETAIL_ROUGH", 1.0)), 0, 0.5)
    log("detail roughness: %.1f%% of the atlas, median %.2f, rougher spots %.1f%%" % (100 * hit.mean(), float(np.median(r[hit])) if hit.any() else 0, 100 * (rough > 0.03).mean()))
    if hasattr(R, "DETAIL_MASK"):    # lettering and marks painted in the source's colour map: flat in our maps
        for i, m in enumerate(src_o.data.materials):
            nt = m.node_tree; bs = next(x for x in nt.nodes if x.type == "BSDF_PRINCIPLED"); bi = bs.inputs["Base Color"]
            em = nt.nodes.new("ShaderNodeEmission")
            if bi.links: nt.links.new(bi.links[0].from_socket, em.inputs["Color"])
            else: em.inputs["Color"].default_value = bi.default_value
            out = next(x for x in nt.nodes if x.type == "OUTPUT_MATERIAL" and x.is_active_output); nt.links.new(em.outputs[0], out.inputs["Surface"])
        col = gb.bake_image(b, "dc", size, "EMIT", src=src_o)[:, :, :3]
        mk = R.DETAIL_MASK(col)
        gb.save_png(os.path.join(WD, "detail_colour.png"), np.clip(col, 0, 1) ** (1 / 2.2), "RGB"); gb.save_png(os.path.join(WD, "detail_mask.png"), mk[..., None].repeat(3, -1).astype(np.float32), "RGB")
        k_ = max(1, size // 512)
        for _ in range(int(getattr(R, "DETAIL_MASK_GROW", k_ * 2))):     # grow the mask a few pixels
            g = mk.copy(); g[1:] |= mk[:-1]; g[:-1] |= mk[1:]; g[:, 1:] |= mk[:, :-1]; g[:, :-1] |= mk[:, 1:]; mk = g
        nrm[mk] = (0.5, 0.5, 1.0); rough[mk] = 0
        log("detail mask (painted marks): %.2f%% of the atlas flattened" % (100 * mk.mean()))
    for o, h in hid.items(): o.hide_render = h
    bpy.data.objects.remove(src_o, do_unlink=True)
    return nrm, rough


all_src = gb.join([gb.copy_obj(o, "all_" + s) for s, o in src.items()], "all_src")
all_src.hide_render = True
bvh_all = BVHTree.FromObject(all_src, bpy.context.evaluated_depsgraph_get())


_FLAT = {}


def flat_badge(b):
    """A badge as a flat plate on the flattest patch near its place: a 3 by 3 grid of rays over its rectangle must
    meet one plane (within 4 mm, normals within 12 degrees, facing out at least 50 degrees); the nearest such patch to
    the asked place wins. The plate lies on that plane 3 mm out, so nothing cuts it and it never bends over an edge."""
    key = b["slot"]
    if key not in _FLAT:
        out = Vector(b["out"]).normalized(); up0 = Vector((0, 0, 1)) if abs(out.z) < 0.5 else Vector((0, -1, 0))
        f_ = -out; right = f_.cross(up0).normalized(); up = right.cross(f_).normalized(); c0 = Vector(b["centre"])
        best = None
        if b.get("flat") == "fixed":     # exactly here: the plate stands 4 mm off the deepest of five rays over it
            hs = [gb.ray_hit(bvh_all, c0 + right * (u * b["w"]) + up * (v * b["h"]) + out * 0.5, -out, 1.2) for u, v in ((0, 0), (-0.45, -0.45), (0.45, -0.45), (-0.45, 0.45), (0.45, 0.45))]
            hs = [h for h in hs if h[0] is not None]
            if hs:      # on the plane of the panel there, in front of its most proud point
                n_ = sum((h[1] if h[1].dot(out) > 0 else -h[1] for h in hs), Vector()).normalized()
                if n_.dot(out) < 0.5: n_ = out
                d_ = max((h[0] - c0).dot(out) for h in hs)       # along the recipe's own direction, so the height stays
                best = (0, c0 + out * d_ + n_ * 0.004, n_)
        reach = -1 if b.get("flat") == "fixed" else b.get("reach", 0.2)
        for dx in (0, 0.03, -0.03, 0.06, -0.06, 0.1, -0.1, 0.14, -0.14, 0.2, -0.2):
            for dz in (0, 0.02, -0.02, 0.04, -0.04, 0.07, -0.07, 0.1, -0.1, 0.14, -0.14):
                if abs(dx) > reach or abs(dz) > reach: continue
                c = c0 + right * dx + up * dz; hits = []
                for u in (-0.55, 0, 0.55):
                    for v in (-0.6, 0, 0.6):
                        p = c + right * (u * b["w"]) + up * (v * b["h"])
                        loc, nrm = gb.ray_hit(bvh_all, p + out * 0.5, -out, 1.2)
                        if loc is None: hits = None; break
                        hits.append((loc, nrm if nrm.dot(out) > 0 else -nrm))
                    if hits is None: break
                if hits is None: continue
                if b.get("flat") == "front":     # stand in front of whatever is there (grille bars), upright, touching the most proud
                    d_ = max((h[0] - c).dot(out) for h in hits); d0 = min((h[0] - c).dot(out) for h in hits)
                    if d_ - d0 > b.get("spread", 0.06): continue
                    cost = abs(dx) + abs(dz)
                    if best is None or cost < best[0]: best = (cost, c + out * (d_ + 0.003), out)
                    continue
                n_ = sum((h[1] for h in hits), Vector()).normalized()
                if n_.dot(out) < 0.64 or min(h[1].dot(n_) for h in hits) < math.cos(math.radians(12)): continue
                cen = sum((h[0] for h in hits), Vector()) / len(hits)
                if max(abs((h[0] - cen).dot(n_)) for h in hits) > b.get("tol", 0.004): continue
                cost = abs(dx) + abs(dz)
                if best is None or cost < best[0]: best = (cost, cen + n_ * 0.003, n_)
        if best is None:
            _FLAT[key] = None
        else:
            n_ = best[2]; r_ = (right - n_ * right.dot(n_)).normalized(); u_ = n_.cross(r_).normalized()
            if u_.dot(up) < 0: u_ = -u_
            _FLAT[key] = (best[1], r_, u_, n_)
        log("flat badge %s: %s" % (key, "no flat patch near %s" % (tuple(b["centre"]),) if best is None else tuple(round(q, 3) for q in best[1])))
    if _FLAT[key] is None: return None
    c, right, up, out = _FLAT[key]
    bm = bmesh.new(); uvl = bm.loops.layers.uv.new("UVMap")
    vs = [bm.verts.new(c + right * (b["w"] * (u - 0.5)) + up * (b["h"] * (v - 0.5))) for u, v in ((0, 0), (1, 0), (1, 1), (0, 1))]
    f = bm.faces.new(vs); f.material_index = gb.SLOT[b["slot"]]
    for l, uv in zip(f.loops, ((0, 0), (1, 0), (1, 1), (0, 1))): l[uvl].uv = uv
    f.normal_update()
    if f.normal.dot(out) < 0: f.normal_flip()
    return gb.new_obj(b["slot"], bm)


def extras(level):
    ex = []
    if level != 3:
        for b in R.BADGES:
            if b.get("flat", getattr(R, "FLAT_BADGES", False)):
                e = flat_badge(b)
            else:
                e = gb.spot(bvh_all, b["centre"], b["out"], b["w"], b["h"], b["slot"], lift=0.003, name=b["slot"])
            if e: ex.append(e)
        if getattr(R, "ARCH", True):     # an open wheel has no arch to line
            for n, w in wheels.items(): ex.append(gb.arch_liner(w, "arch_" + n))
    if hasattr(R, "EXTRAS"):    # parts the source lacks (lamps, a gauge glass), modelled by the recipe in car space
        ex += [e for e in R.EXTRAS(gb, bvh_all, 2 if level == 3 else level, wheels, T) if e is not None]   # LOD3 keeps its lamps
    return ex + gb.calipers(wheels, level)


rim_src = None
if hasattr(R, "RIM"):
    bm = bmesh.new()
    for n in R.RIM: bm.from_mesh(RIM_ME[n])
    w0 = wheels["wheel_rl"]; ox = Vector((w0["x"], w0["y"], w0["z"]))
    if hasattr(R, "rim_faces"):     # the rim is part of a larger mesh: the recipe picks its faces (source units)
        Ti = T.inverted(); bm.faces.ensure_lookup_table()
        keep = R.rim_faces(np.array([(Ti @ f.calc_center_median())[:] for f in bm.faces]))
        bmesh.ops.delete(bm, geom=[f for f, k in zip(bm.faces, keep) if not k], context="FACES")
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=2e-5)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.calc_center_median().x < 0], context="FACES")
    for v in bm.verts: v.co -= ox
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    for f in bm.faces: f.material_index = gb.SLOT["wheel_cover"]; f.smooth = True
    RIM_R = max(math.hypot(v.co.y, v.co.z) for v in bm.verts); RIM_X = max(v.co.x for v in bm.verts)
    if hasattr(R, "rim_slot"):      # the rim's own finish by radius (0 the axle, 1 the lip), and by its colour map if asked
        img = _images(RIM_ME[R.RIM[0]].materials[0]).get("base") if getattr(R, "RIM_TEX", False) else None
        uvl = bm.loops.layers.uv.active
        for f in bm.faces:
            c = f.calc_center_median(); rf = math.hypot(c.y, c.z) / RIM_R
            if img is not None and uvl is not None:
                u, v = np.mean([l[uvl].uv[:] for l in f.loops], 0); h_, w_ = img.shape[:2]
                rgb = img[min(h_ - 1, max(0, int((v % 1) * h_))), min(w_ - 1, max(0, int((u % 1) * w_)))]
                f.material_index = gb.SLOT[R.rim_slot(rf, c.x, rgb)]
            else:
                f.material_index = gb.SLOT[R.rim_slot(rf, c.x)]
    for l in list(bm.loops.layers.uv.values()): bm.loops.layers.uv.remove(l)
    gb.corner_uv(bm)
    rim_src = gb.new_obj("rim_src", bm); rim_src.hide_render = True
    log("rim of the source: radius %.3f outer face %.3f faces %d" % (RIM_R, RIM_X, len(rim_src.data.polygons)))
RIM_N = getattr(R, "RIM_N", {"top": 5200, 0: 2700, 1: 1150, 2: 480, 3: 170})


def floating(objs, gap=0.03, report=None):
    """Loose pieces (vertex connected) of the car in world space whose nearest other piece is more than `gap` away."""
    from mathutils.kdtree import KDTree
    co_all, own, info, tri_all, tri_glass = [], [], [], [], []
    base = 0; vbase = 0
    for o in objs:
        me = o.data; m = o.matrix_world; n = len(me.vertices)
        if n == 0: continue
        co = np.array([(m @ v.co)[:] for v in me.vertices])
        me.calc_loop_triangles(); tv = np.empty(len(me.loop_triangles) * 3, np.int64); me.loop_triangles.foreach_get("vertices", tv)
        tri_all.append(tv.reshape(-1, 3) + vbase); vbase += n
        tm = np.empty(len(me.loop_triangles), np.int64); me.loop_triangles.foreach_get("material_index", tm)
        gl = {i_ for i_, m_ in enumerate(me.materials) if m_ is not None and m_.name.split(".")[0] == "glass"}
        tri_glass.append(np.isin(tm, list(gl)) if gl else np.zeros(len(tm), bool))
        ev = np.empty(len(me.edges) * 2, np.int64); me.edges.foreach_get("vertices", ev); ev = ev.reshape(-1, 2)
        up = np.arange(n)
        def root(i):
            while up[i] != i: up[i] = up[up[i]]; i = up[i]
            return i
        for a_, b_ in ev:
            ra, rb = root(a_), root(b_)
            if ra != rb: up[ra] = rb
        lab = np.array([root(i) for i in range(n)])
        _, lab = np.unique(lab, return_inverse=True)
        co_all.append(co); own.append(lab + base); info += [(o, vbase - n) for k in range(lab.max() + 1)]; base += lab.max() + 1
    co = np.concatenate(co_all); own = np.concatenate(own)
    tris_all = np.concatenate(tri_all); tglass = np.concatenate(tri_glass)
    # glass is no support for anything but glass: a vertex used only by glass triangles does not hold a painted part
    vg = np.zeros(len(co), bool); vg[tris_all[tglass].ravel()] = True; vng = np.zeros(len(co), bool); vng[tris_all[~tglass].ravel()] = True
    glass_only = vg & ~vng
    kd = KDTree(len(co))
    for i, p in enumerate(co): kd.insert(p, i)
    kd.balance()
    out = []
    for k in range(base):
        if report is not None and info[k][0] not in report: continue
        idx = np.flatnonzero(own == k)
        if len(idx) == len(co): continue
        samp = idx[np.linspace(0, len(idx) - 1, min(len(idx), 40)).astype(int)]
        is_glass = bool(glass_only[idx].all())
        ok = False; best = 9.0
        for i in samp:
            for p, j, d in kd.find_range(co[i], gap):
                if own[j] != k and (is_glass or not glass_only[j]): ok = True; break
            if ok: break
        if ok: continue
        for i in samp:
            for p, j, d in kd.find_n(co[i], 64):
                if own[j] != k and (is_glass or not glass_only[j]): best = min(best, d); break
        # vertices are far apart on coarse pieces: measure to the other pieces' surfaces
        tris = tris_all; keep = (own[tris[:, 0]] != k) & (~tglass if not is_glass else True)
        if keep.any():
            bv = BVHTree.FromPolygons([tuple(p) for p in co], [tuple(int(q) for q in t) for t in tris[keep]])
            # its vertices and the middles of its triangles (a plate has vertices only round its edge)
            mine = tris[own[tris[:, 0]] == k]; cen = co[mine].mean(1) if len(mine) else np.zeros((0, 3))
            pts = np.concatenate([co[idx[np.linspace(0, len(idx) - 1, min(len(idx), 400)).astype(int)]], cen[np.linspace(0, len(cen) - 1, min(len(cen), 400)).astype(int)] if len(cen) else cen])
            best = min(bv.find_nearest(Vector(p_))[3] for p_ in pts)
            if best <= gap: continue
        c_ = co[idx].mean(0)
        link = None
        if keep.any():
            ds = [(bv.find_nearest(Vector(co[i]))[3], i) for i in idx[np.linspace(0, len(idx) - 1, min(len(idx), 400)).astype(int)]]
            d0, i0 = min(ds); link = (Vector(co[i0]), bv.find_nearest(Vector(co[i0]))[0])
        out.append((info[k][0], idx - info[k][1], "(%.2f, %.2f, %.2f)" % tuple(c_), best * 1000, link))
    return out


def make_wheels(level):
    ws = gb.wheel_objects(level, wheels)
    if rim_src is None or (level == 3 and getattr(R, "LOD3_PLAIN_WHEELS", True)): return ws    # LOD3: the game's plain disc
    r0 = gb.copy_obj(rim_src, "rim"); gb.decimate(r0, RIM_N[level])
    if level in ("top", 0):     # the lip as a true circle: its ring edges are split (once by default) and the new points put on the ring
        for _ in range(int(getattr(R, "RIM_LIP_SPLITS", 1))):
            bm = bmesh.new(); bm.from_mesh(r0.data)
            rad = lambda v: math.hypot(v.co.y, v.co.z)
            es = [e for e in bm.edges if min(rad(e.verts[0]), rad(e.verts[1])) > 0.8 * RIM_R and abs(rad(e.verts[0]) - rad(e.verts[1])) < 0.02 * RIM_R
                  and abs(e.verts[0].co.x - e.verts[1].co.x) < 0.004]
            want = {tuple(round(q, 6) for q in ((e.verts[0].co + e.verts[1].co) / 2)): (rad(e.verts[0]) + rad(e.verts[1])) / 2 for e in es}
            r_ = bmesh.ops.subdivide_edges(bm, edges=es, cuts=1)
            for v in r_["geom_inner"]:
                if isinstance(v, bmesh.types.BMVert):
                    t_ = want.get(tuple(round(q, 6) for q in v.co))
                    if t_ and rad(v) > 1e-6:
                        k2 = t_ / rad(v); v.co.y *= k2; v.co.z *= k2
            bmesh.ops.triangulate(bm, faces=bm.faces[:]); bm.to_mesh(r0.data); bm.free()
        r0.data.shade_smooth()
    for o in ws:
        w = wheels[o.name]; sx = 1 if w["x"] > 0 else -1
        b = bmesh.new(); b.from_mesh(o.data)
        kill = {gb.SLOT[q] for q in getattr(R, "RIM_REPLACES", ("wheel_cover", "gloss_black", "metal", "satin"))}
        bmesh.ops.delete(b, geom=[f for f in b.faces if f.material_index in kill], context="FACES")
        q = gb.rim_of(w) * getattr(R, "RIM_FIT", 1.03) / RIM_R
        me = r0.data.copy(); me.transform(Matrix.Diagonal((sx * w["width"] / wheels["wheel_rl"]["width"], q, q, 1)))
        if sx < 0: me.flip_normals()
        # the game's maker cap lies flat on the bottom of the author's hub recess, on the axle, 60% of its width:
        # the recess edge is the first ring, going out from the axle, that stands proudest
        rv = np.array([(sx * v.co.x, math.hypot(v.co.y, v.co.z)) for v in me.vertices])     # x outward
        n0 = len(b.faces); b.from_mesh(me); bpy.data.meshes.remove(me)
        cap = {v for f in b.faces if f.material_index == gb.SLOT["badge_cap"] for v in f.verts}
        rr = q * RIM_R
        hw_ = w["width"] / 2
        outer = rv[rv[:, 1] > 0.9 * rr]
        if getattr(R, "BEAD_RING", False) and len(outer):     # close the step between the tyre's bead and the rim's edge
            xr = float(outer[:, 0].max()); RRb = gb.rim_of(w); seg = 64 if level in ("top", 0) else 32
            ring = [[b.verts.new((sx * x_, r_ * math.cos(2 * math.pi * i / seg), r_ * math.sin(2 * math.pi * i / seg))) for i in range(seg)]
                    for x_, r_ in ((hw_ * 0.88, RRb + 0.006), (xr, min(RRb, rr) * 0.985))]     # 5 mm into the sidewall
            for i in range(seg):
                j = (i + 1) % seg
                f = b.faces.new([ring[0][i], ring[0][j], ring[1][j], ring[1][i]]); f.material_index = gb.SLOT[getattr(R, "BEAD_RING_SLOT", "satin")]
                f.normal_update()
                if f.normal.x * sx < 0: f.normal_flip()
        near = rv[rv[:, 1] < 0.45 * rr]
        if len(near) > 8 and cap:
            bins = np.linspace(0, 0.45 * rr, 19); top = [near[(near[:, 1] >= a) & (near[:, 1] < b_), 0].max(initial=-1) for a, b_ in zip(bins, bins[1:])]
            k_ = int(np.argmax(top)); r_edge = max(bins[k_ + 1], 0.04 * rr)
            inner = near[near[:, 1] < 0.5 * r_edge]; floor_x = float(np.median(inner[:, 0])) if len(inner) else top[k_]
            if getattr(R, "CAP_FLAT", False):   # a knob on the axle: the cap lies at the hub face round it, the knob under it goes
                r_edge = float(R.CAP_FLAT)      # the hub face's radius (m)
                ringv = rv[(rv[:, 1] > 0.75 * r_edge) & (rv[:, 1] < 1.15 * r_edge)]
                if len(ringv): floor_x = float(np.median(ringv[:, 0]))
                kill = [f for f in b.faces if f.material_index != gb.SLOT["badge_cap"] and math.hypot(f.calc_center_median().y, f.calc_center_median().z) < 0.62 * r_edge
                        and sx * f.calc_center_median().x > floor_x + 0.003]
                bmesh.ops.delete(b, geom=kill, context="FACES")
            cr = max(math.hypot(v.co.y, v.co.z) for v in cap); ks = 0.6 * r_edge / max(cr, 1e-6)
            cx0 = max(sx * v.co.x for v in cap)
            for v in cap:
                v.co.y *= ks; v.co.z *= ks; v.co.x = sx * (floor_x + 0.0015 - (cx0 - sx * v.co.x) * 0.3)
            if o.name == "wheel_fl": log("maker cap: recess edge r %.3f, floor x %.3f, cap r %.3f" % (r_edge, floor_x, 0.6 * r_edge))
        b.to_mesh(o.data); b.free()
    log("LEVEL %s wheels: rim %d faces, each wheel %d triangles" % (level, len(r0.data.polygons), gb.tri_count([ws[0]])))
    bpy.data.objects.remove(r0, do_unlink=True)
    return ws


if getattr(R, "HOVER", False): sys.path.insert(0, HERE); import sf_hover; make_wheels, extras = sf_hover.hook(globals())   # hover pads in place of wheels (tools/sf_hover.py)
CAB = {"top": 22000, 0: 6000, 1: 1400}
REF1 = {}
HULL = {}
if os.environ.get("SF_FAR_CLEAN") in ("0", "1"): R.FAR_CLEAN = os.environ["SF_FAR_CLEAN"] == "1"     # experiments
if os.environ.get("SF_LOD3"):     # an experiment only (staging): a different LOD3 budget than the game's
    gb.LEVEL_TARGET = dict(gb.LEVEL_TARGET); gb.LEVEL_TARGET[3] = int(os.environ["SF_LOD3"])
SIL_VIEWS = {"front": (Vector((0, 1, 0)), Vector((0, 0, 1))), "rear": (Vector((0, -1, 0)), Vector((0, 0, 1))),
             "left": (Vector((-1, 0, 0)), Vector((0, 0, 1))), "right": (Vector((1, 0, 0)), Vector((0, 0, 1))),
             "top": (Vector((0, 0, -1)), Vector((0, 1, 0))), "front34": (Vector((-0.6, 0.7, -0.38)).normalized(), Vector((0, 0, 1)))}


BADGE_LOG = []


def badge_check(objs, need=95.0):
    """Every badge tile (an island of badge_* faces) must be the first thing a ray from outside hits over at least
    `need` % of its face: points over its larger flat side, rays coming in along that side's normal. Returns failures."""
    bm = bmesh.new(); mat = []
    for o in objs:
        me = o.data.copy(); me.transform(o.matrix_world); bm.from_mesh(me)
        mat += [me.materials[p.material_index].name.split(".")[0] if me.materials else "" for p in me.polygons]; bpy.data.meshes.remove(me)
    bm.faces.ensure_lookup_table(); bv = BVHTree.FromBMesh(bm); BADGE_LOG.clear(); bad = []
    left = {f for f in bm.faces if mat[f.index].startswith("badge_")}
    while left:
        st = [left.pop()]; isl = [st[0]]
        while st:
            for e in st.pop().edges:
                for g in e.link_faces:
                    if g in left: left.remove(g); st.append(g); isl.append(g)
        area = sum(f.calc_area() for f in isl)
        if area < 2e-4: continue
        best = 0.0
        groups = {}
        for f in isl:
            k = tuple(np.round(np.array(f.normal), 1)); groups.setdefault(k, []).append(f)
        for fs in sorted(groups.values(), key=lambda q: -sum(f.calc_area() for f in q))[:2]:
            hit = tot = 0
            for f in fs:
                vs = [v.co for v in f.verts]; c = f.calc_center_median()
                for p in [c] + [c.lerp(v, 0.8) for v in vs]:
                    h = bv.ray_cast(p + f.normal * 0.5, -f.normal, 0.6)
                    tot += 1; hit += int(h[2] is not None and mat[h[2]].startswith("badge_"))
            best = max(best, 100.0 * hit / max(tot, 1))
        c = sum((f.calc_center_median() for f in isl), Vector()) / len(isl)
        q = (mat[isl[0].index], "(%.2f, %.2f, %.2f)" % tuple(c), int(best)); BADGE_LOG.append(q)
        if best < need and q[0] != "badge_cap": bad.append(q)     # the hub cap sits in the rim's recess by design: logged only
    bm.free(); return bad


def silhouettes(objs, cell=0.02):
    """Where the car covers the view, from six sides (orthographic, 2 cm cells): view -> bool grid."""
    bm = bmesh.new()
    for o in objs:
        me = o.data.copy(); me.transform(o.matrix_world); bm.from_mesh(me); bpy.data.meshes.remove(me)
    bv = BVHTree.FromBMesh(bm); bm.free(); out = {}
    for v, (d, up0) in SIL_VIEWS.items():
        right = d.cross(up0).normalized(); up = right.cross(d).normalized()
        n_ = int(5.0 / cell); grid = np.zeros((n_, n_), bool); org = Vector((0, 0, 0.7)) - d * 5
        for i in range(n_):
            for j in range(n_):
                p = org + right * ((j - n_ / 2) * cell) + up * ((i - n_ / 2) * cell)
                grid[i, j] = bv.ray_cast(p, d, 12.0)[0] is not None
        out[v] = grid
    return out
src_count = sum(len(o.data.polygons) for o in src.values())
bodies, build = {}, {"levels": {}}
for level in (0, "top", 1, 2, 3):
    ws = make_wheels(level); ex = extras(level)
    if level in getattr(R, "HULL_LEVELS", (3,)) and HULL.get("obj") is not None: ex.append(gb.copy_obj(HULL["obj"], "inner_hull_%s" % level))
    fixed = gb.tri_count(ws + ex)
    cab_o = None
    if level in CAB and cab:
        cab_o = level_of(cab, CAB[level], "cabin")
    if level in CAB and hasattr(R, "CABIN"):     # a simple cabin the recipe models where the source has none
        cab_o = gb.join([cab_o] + R.CABIN(gb, T, level), "cabin")
    if cab_o is not None:
        body_uv0(cab_o); fixed += gb.tri_count([cab_o])
    if level in (0, "top", 1) and gb.LEVEL_TARGET[level] - fixed < 0.3 * gb.LEVEL_TARGET[level]:
        raise RuntimeError("LEVEL %s: wheels, cabin and extras take %d of %d triangles; the body would starve" % (level, fixed, gb.LEVEL_TARGET[level]))
    b = level_of(src, gb.LEVEL_TARGET[level] - fixed - (350 if level == 3 else 0), "body_%s" % level)
    if level in ("top", 0, 1):      # clear covers lifted off lamps drawn without one (LENS: [(from slots, lens slot, lift)])
        for i, (fr, to, lift) in enumerate(getattr(R, "LENS", ())):
            e = gb.lens_cover(b, fr, to, lift, "lens_%d" % i)
            if e is not None: ex.append(e)
    if level == 0:
        gb.smart_uv(b)
        for o in gb.scene.objects: o.hide_render = not (o is b or o in ws or o in ex or o is cab_o)
        bodies[0] = gb.copy_obj(b, "uv0"); bodies[0].hide_render = True
        n_, m_ = 2048, 2048
        ao = gb.bake_image(b, "ao", m_, "AO", samples=48)[:, :, 0]
        ao = np.clip(ao, 0, 1); ao[int(.985 * m_):, int(.985 * m_):] = 1
        # road dust low on the paint, by height (the same amounts as the generated cars)
        me = b.data
        co = vco(me); lv = np.empty(len(me.loops), np.int32); me.loops.foreach_get("vertex_index", lv)
        at = me.attributes.new("bakecol", "FLOAT_COLOR", "POINT")
        col = np.ones((len(co), 4), np.float32); col[:, 0] = col[:, 1] = col[:, 2] = np.clip(co[:, 2] / 2, 0, 1)
        at.data.foreach_set("color", col.ravel())
        mm = bpy.data.materials.new("z"); mm.use_nodes = True; nt = mm.node_tree
        for nd in list(nt.nodes):
            if nd.type != "OUTPUT_MATERIAL": nt.nodes.remove(nd)
        an = nt.nodes.new("ShaderNodeAttribute"); an.attribute_name = "bakecol"; em = nt.nodes.new("ShaderNodeEmission")
        nt.links.new(an.outputs["Color"], em.inputs["Color"]); nt.links.new(em.outputs[0], next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL").inputs["Surface"])
        zc = gb.copy_obj(b, "zc"); zc.data.materials.clear(); zc.data.materials.append(mm); b.hide_render = True
        z = gb.bake_image(zc, "z", m_, "EMIT")[:, :, 0] * 2; bpy.data.objects.remove(zc, do_unlink=True); b.hide_render = False
        me.attributes.remove(me.attributes["bakecol"])
        dust = np.where(z > 1e-4, np.clip((0.46 - z) / 0.30, 0, 1) ** 1.3 * 0.8, 0) * float(getattr(R, "DUST", 1.0)); dust[int(.985 * m_):, int(.985 * m_):] = 0
        flat = np.zeros((512, 512, 3), np.float32); flat[:] = (0.5, 0.5, 1.0)
        for sz in (4096, 2048, 512):
            f = lambda a: gb.upsize(a, sz) if sz > m_ else gb.downsize(a, sz)
            gb.save_png(os.path.join(gb.OUT, "%s_normal_%d.png" % (CAR, sz)), gb.upsize(flat, sz), "RGB")
            gb.save_png(os.path.join(gb.OUT, "%s_ao_%d.png" % (CAR, sz)), f(ao)[:, :, None].repeat(3, -1), "BW")
            gb.save_png(os.path.join(gb.OUT, "%s_rough_metal_%d.png" % (CAR, sz)), np.stack([0 * f(dust), 0 * f(dust), f(dust)], -1), "RGB")
        # where logos and plates were: the maps must be flat there
        me = b.data; mi = np.empty(len(me.polygons), np.int32); me.polygons.foreach_get("material_index", mi)
        cen = np.empty(len(me.polygons) * 3, np.float32); me.polygons.foreach_get("center", cen); cen = cen.reshape(-1, 3)
        uvc, _ = gc.face_uv_centres(me); marks = []
        for n, c in removed + [("nose", [0, -R.HINTS["length_m"] / 2, 0.5])]:
            d = np.linalg.norm(cen - np.array(c), axis=1); d[mi != gb.SLOT["paint"]] = 9
            i = int(d.argmin()); u, v = float(uvc[i][0]), 1 - float(uvc[i][1])
            marks.append({"centre": [round(float(q), 3) for q in cen[i]], "uv": [u - .0007, v - .0007, u + .0007, v + .0007]})
        build["removed_marks"] = marks[:12]
        if DETAIL or hasattr(R, "PAINT_ROUGH_ADD"):
            if DETAIL: nrm, rough = detail_maps(b, m_)
            else: nrm, rough = np.tile(np.array((0.5, 0.5, 1.0), np.float32), (m_, m_, 1)), np.zeros((m_, m_), np.float32)
            for mk in marks[:12]:       # flat where a mark was left out
                u0, v0, u1, v1 = mk["uv"]; r0, r1 = int((1 - v1 - .004) * m_), int((1 - v0 + .004) * m_) + 1; c0, c1 = int((u0 - .004) * m_), int((u1 + .004) * m_) + 1
                nrm[max(r0, 0):r1, max(c0, 0):c1] = (0.5, 0.5, 1.0); rough[max(r0, 0):r1, max(c0, 0):c1] = 0
            if hasattr(R, "FLAT_SPOTS"):     # marks the colour mask cannot see (lettering only in the normal map): flat there
                me_ = b.data; uvd = me_.uv_layers[0].data; nfl = 0
                for f in me_.polygons:
                    cc = Vector(f.center)
                    if any((cc - Vector(p_)).length < r_ for p_, r_ in R.FLAT_SPOTS):
                        us = [uvd[l].uv for l in f.loop_indices]
                        c0, c1 = int(min(u.x for u in us) * m_) - 2, int(max(u.x for u in us) * m_) + 3
                        r0, r1 = int(min(u.y for u in us) * m_) - 2, int(max(u.y for u in us) * m_) + 3
                        nrm[max(r0, 0):r1, max(c0, 0):c1] = (0.5, 0.5, 1.0); rough[max(r0, 0):r1, max(c0, 0):c1] = 0; nfl += 1
                log("flat spots: %d faces' map areas flattened" % nfl)
            rough = np.clip(rough + float(getattr(R, "PAINT_ROUGH_ADD", 0.0)), 0, 1)     # a matt finish, through the map
            moff = np.full_like(rough, float(getattr(R, "PAINT_METAL_OFF", 0.0)))
            for sz in (4096, 2048, 512):
                f = lambda a: gb.upsize(a, sz) if sz > m_ else gb.downsize(a, sz)
                gb.save_png(os.path.join(gb.OUT, "%s_normal_%d.png" % (CAR, sz)), f(nrm), "RGB")
                gb.save_png(os.path.join(gb.OUT, "%s_rough_metal_%d.png" % (CAR, sz)), np.stack([f(rough), f(moff), f(dust)], -1), "RGB")
        geo = {"y_nose": float(co[:, 1].min()), "y_tail": float(co[:, 1].max()), "belt_z": R.BELT, "bar_z": R.LIGHT_Z, "ws_base_y": R.WS_BASE_Y, "roof_z": float(co[:, 2].max())}
        build["geometry"] = geo; build["waviness"] = {}
        for nm, reg in gb.wave_regions(geo, wheels).items():
            p0, n0 = gb.mesh_corner_normals(all_src); p1, n1 = gb.mesh_corner_normals(b)
            build["waviness"][nm] = {"before": gb.waviness(p0, n0, reg), "after": gb.waviness(p1, n1, reg), "region": reg}
        log("waviness", {a: (c["before"], c["after"]) for a, c in build["waviness"].items()})
    else:
        gb.transfer_uv(bodies[0], b); weld_uv(b, 0.02 if level in ("top", 1) else 0.04)
    b = gb.join([b] + ex, "body")
    parts = [b] + ([cab_o] if cab_o else []) + ws
    for w in ws:
        w.data.shade_smooth(); w.data.set_sharp_from_angle(angle=math.radians(35))
    for o in gb.scene.objects: o.hide_render = o not in parts
    # nothing may hang in the air: small loose pieces of the body or cabin standing off everything else (crumbs of the
    # simplification, slivers) are dropped; what is left is listed. Wheels are measured on their own.
    car_parts = [o for o in parts if not o.name.startswith("wheel_")]
    had = {o_.name: {o_.data.materials[p_.material_index].name for p_ in o_.data.polygons} for o_ in parts}
    for rnd in range(3):
        fl = floating(parts, report=set(car_parts))
        keep_slots = {gb.SLOT[q_] for q_ in ("lights_on", "blade_light", "tail_light", "brake", "lamp_lens", "tail_lens", "glass")} | \
                     {gb.SLOT[q_] for q_ in gb.SLOTS if q_.startswith("badge")}
        def lit(q):
            vs = set(int(i) for i in q[1]); return any(p_.material_index in keep_slots for p_ in q[0].data.polygons if p_.vertices[0] in vs)
        drop = [q for q in fl if len(q[1]) < 12 and not lit(q)]
        tie = [q for q in fl if len(q[1]) >= 12 and q[4] is not None]
        for q in tie:       # a real part whose mount the visibility step removed: a short dark post to the nearest surface
            a_, b_ = q[4]; o_ = q[0]; mi_ = o_.matrix_world.inverted(); d_ = b_ - a_
            bm = bmesh.new(); bm.from_mesh(o_.data)
            r_ = bmesh.ops.create_cone(bm, cap_ends=True, segments=8, radius1=0.006, radius2=0.006, depth=d_.length + 0.01)
            rot = d_.normalized().to_track_quat("Z", "Y").to_matrix().to_4x4()
            for v in r_["verts"]: v.co = mi_ @ (Matrix.Translation((a_ + b_) / 2) @ rot @ v.co)
            for f in {f for v in r_["verts"] for f in v.link_faces}: f.material_index = gb.SLOT["gloss_black"]
            bm.to_mesh(o_.data); bm.free()
        if tie: log("LEVEL %s tied %d floating parts to the body with posts: %s" % (level, len(tie), ", ".join("%s at %s, %.0f mm" % (q[0].name, q[2], q[3]) for q in tie)))
        dslots = set()
        for q in drop:
            vs = set(int(i) for i in q[1]); dslots |= {gb.SLOTS[p_.material_index] for p_ in q[0].data.polygons if p_.vertices[0] in vs}
        for o_ in {q[0] for q in drop}:
            bm = bmesh.new(); bm.from_mesh(o_.data); bm.verts.ensure_lookup_table()
            bmesh.ops.delete(bm, geom=[bm.verts[int(i)] for q in drop if q[0] is o_ for i in q[1]], context="VERTS"); bm.to_mesh(o_.data); bm.free()
        if drop: log("LEVEL %s dropped %d small floating pieces (%d vertices; slots %s)" % (level, len(drop), sum(len(q[1]) for q in drop), sorted(dslots)))
        if not fl: break
    lost = {n_: sorted(m_ - {o_.data.materials[p_.material_index].name for p_ in o_.data.polygons}) for o_ in parts for n_, m_ in [(o_.name, had[o_.name])]}
    lost = {k_: v_ for k_, v_ in lost.items() if v_}
    if lost: raise RuntimeError("the floating piece step removed whole surfaces: %s" % lost)
    fl = floating(parts, report=set(car_parts)) + [q for w in ws for q in floating([w])]
    log("LEVEL %s floating pieces: %s" % (level, "none" if not fl else "; ".join("%s %d vertices at %s, %.0f mm from the rest" % (q[0].name, len(q[1]), q[2], q[3]) for q in fl)))
    build.setdefault("floating", {})[str(level)] = len(fl)
    if level in (0, "top", 1):
        bad = badge_check(parts)
        log("LEVEL %s badges seen from outside: %s" % (level, "; ".join("%s at %s %d%%" % q for q in BADGE_LOG) or "none found"))
        if bad and os.environ.get("SF_BADGE_STOP", "1") == "1":
            raise RuntimeError("LEVEL %s: badge tiles hidden behind other parts: %s" % (level, bad))
    sil = silhouettes(parts)
    if level == 1:
        REF1.update(sil)
        if getattr(R, "INNER_HULL", True):     # for LOD3: one closed dark shape a few cm inside the skin, behind every gap
            h_ = gb.join([gb.copy_obj(o_, "hull_" + o_.name) for o_ in parts if not o_.name.startswith("wheel_")], "inner_hull")
            m_ = h_.modifiers.new("vox", "REMESH"); m_.mode = "VOXEL"; m_.voxel_size = 0.07; gb.apply_mods(h_)
            gb.decimate(h_, 260)
            bm = bmesh.new(); bm.from_mesh(h_.data); bm.normal_update()
            for v in bm.verts: v.co -= v.normal * 0.045
            for f in bm.faces: f.material_index = gb.SLOT["gloss_black"]; f.smooth = False
            bm.to_mesh(h_.data); bm.free(); h_.data.materials.clear()
            for m2 in gb.MATS: h_.data.materials.append(m2)
            h_.hide_render = True; HULL["obj"] = h_
            log("inner hull for LOD3: %d triangles" % gb.tri_count([h_]))
    if level in (2, 3) and REF1:     # the far levels keep LOD1's outline and cover: no new holes through the car
        res = []
        for v, ref in REF1.items():
            cur = sil[v]; cov = cur.sum() / max(ref.sum(), 1)
            # a missed pixel whose neighbours two cells away on all four sides are covered is a hole
            mis = ref & ~cur; nb = np.ones_like(cur)
            for ax in (0, 1):
                for sh in (2, -2): nb &= np.roll(cur, sh, axis=ax)
            holes = int((mis & nb).sum())
            res.append((v, round(float(cov) * 100, 1), holes))
        ok_ = all(c_ >= (97.0 if level == 2 else 95.0) for _, c_, _ in res)     # hole cells are logged, not judged
        log("LEVEL %s cover against LOD1 (%%, hole cells of 2 cm; at least %d%%): %s -> %s" % (level, 97 if level == 2 else 95, res, "ok" if ok_ else "FAILS"))
        build.setdefault("cover", {})[str(level)] = {"views": res, "ok": ok_}
        if not ok_ and (getattr(R, "COVER_STOP", False) or os.environ.get("SF_COVER_STOP") == "1"):
            raise RuntimeError("LEVEL %s does not keep LOD1's outline and cover: %s" % (level, res))
    n = gb.tri_count(parts)
    gb.export(parts, os.path.join(gb.OUT, gb.FILES[level]))
    build["levels"][str(level)] = {"tris": n, "file": gb.FILES[level], "bytes": os.path.getsize(os.path.join(gb.OUT, gb.FILES[level])), "parts": {o.name: gb.tri_count([o]) for o in parts}}
    log("LEVEL", level, "tris", n, build["levels"][str(level)]["parts"])
    if level == 0: bpy.ops.wm.save_as_mainfile(filepath=os.path.join(WD, "lod0.blend"), copy=True)
    for o in parts: bpy.data.objects.remove(o, do_unlink=True)
build.update(wheels=wheels, dimensions=dims, seconds=time.time() - gb.T0, source_triangles=src_count)
for fn, text in getattr(R, "EXTRA_FILES", {}).items():     # the car's own material files, next to its model
    open(os.path.join(gb.OUT, fn), "w").write(text)
if getattr(R, "FAR_SKIN", True):     # LOD3 as one closed skin (sf_far.py), made from the LOD1 just written
    import subprocess
    l1, l3 = (os.path.join(gb.OUT, gb.FILES[k]) for k in (1, 3))     # gb.OUT is staging: sf_make's tests still guard it
    import shutil; shutil.copy(l3, os.path.join(WD, "lod3_reduced.glb"))     # kept beside, to compare with the skin by eye
    subprocess.run([bpy.app.binary_path, "-b", "--factory-startup", "-P", os.path.join(os.path.dirname(os.path.abspath(__file__)), "sf_far.py"), "--", l1, l3, l3] + list(getattr(R, "FAR_ARGS", ())), check=True)
    # the cover check and the count again, on the new file
    before = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=l3)
    new_ = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
    n3 = 0
    for o in new_:
        o.data.calc_loop_triangles(); n3 += len(o.data.loop_triangles)
    if REF1:
        sil = silhouettes(new_); res = []
        for v, ref in REF1.items():
            cur = sil[v]; mis = ref & ~cur; nb = np.ones_like(cur)
            for ax in (0, 1):
                for sh in (2, -2): nb &= np.roll(cur, sh, axis=ax)
            res.append((v, round(float(cur.sum() / max(ref.sum(), 1)) * 100, 1), int((mis & nb).sum())))
        ok_ = all(c_ >= 95.0 for _, c_, _ in res)
        log("LEVEL 3 far skin: %d triangles; cover against LOD1 (%%, hole cells of 2 cm; at least 95%%): %s -> %s" % (n3, res, "ok" if ok_ else "FAILS"))
        build.setdefault("cover", {})["3"] = {"views": res, "ok": ok_}
        if not ok_ and (getattr(R, "COVER_STOP", False) or os.environ.get("SF_COVER_STOP") == "1"):
            raise RuntimeError("LEVEL 3 far skin does not keep LOD1's outline and cover: %s" % res)
    for o in [o for o in bpy.data.objects if o not in before]: bpy.data.objects.remove(o, do_unlink=True)
    lv3 = build["levels"].get("3", {}); lv3.update(tris=n3, bytes=os.path.getsize(l3), far_skin=True); build["levels"]["3"] = lv3
json.dump(build, open(os.path.join(WD, "build.json"), "w"), indent=1)
log("build done")
