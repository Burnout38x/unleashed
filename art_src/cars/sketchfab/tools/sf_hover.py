"""Hover cars for the ready made converter (sf_build.py): a recipe with HOVER = True gets four hover pads in place of wheels.

How the game draws a hover car (cars/skiff.json, tests/car_look_test.gd _pads): no wheels; four pad nodes pad_fl, pad_fr,
pad_rl, pad_rr whose origins are the centres of their pad faces, on the car code's mounts (half track 0.82 m, half wheelbase
1.35 m) at the hover ride height (FACE, 0.545 m: hover_defaults.json rest length 0.70 less the sag of a quarter of 950 kg on
15000 N/m). The pad faces are the model's lowest points; the hull floats just above. Each pad is its own node so the game can
tilt it about its face centre (hover_feel.gd: yaw with steering, pitch and bank), and its emitter is the hover_glow slot.

Used in two places:
  recipe.wheels(meshes, vco)  returns pad_wheels(meshes, vco, R): stand-ins for the four wheels on the pad mounts, so the
                              converter's scale, ground and physics block come out right with no change to it. It also keeps
                              copies of the author's own pad parts (recipe PAD_PARTS) before the converter frees the source.
  sf_build.py, one line before the levels:  make_wheels, extras = sf_hover.hook(globals())
                              pads (the author's, or modelled: housing, emitter face, white lip ring, a hub with the badge cap)
                              at every level of detail, and the body extras: badges, lights, recipe parts. No arch liners,
                              calipers or tyres.
The look file's hover fields come from look_fields(), which the recipe puts in HINTS["look"] (make_look.py copies them).
"""
import math, types
import numpy as np
import bpy, bmesh
from mathutils import Vector, Matrix

FACE = 0.545
MOUNT = (0.82, 1.35)
NAMES = ("pad_fl", "pad_fr", "pad_rl", "pad_rr")
WHEEL_OF = dict(zip(NAMES, ("wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr")))
EXTRA_SLOTS = ("hover_glow", "rim_light")
SEG = {"top": 64, 0: 48, 1: 32, 2: 20, 3: 12}
_AUTHOR = {}
_CANOPY_SRC = []
_SKIN_SRC = []
_FIELDS = []
_FINS = []


# ---------------------------------------------------------------- before the converter's scale
def pad_wheels(meshes, vco, R):
    """Four stand-in wheels (source units, after the recipe's TRANSFORM) whose centres land on the pad mounts at the pad
    face height once sf_build.py scales the car to R.HINTS length_m and puts its lowest body part at R.HULL_Z."""
    if isinstance(R, dict):
        R = types.SimpleNamespace(**R)
    used = []
    for n, o in meshes.items():
        m = o.data.materials[0].name if o.data.materials and o.data.materials[0] else ""
        if R.slot_of(n, m) not in (None, "wheel"):
            used.append(o)
    lo = np.min([vco(o.data).min(0) for o in used], 0); hi = np.max([vco(o.data).max(0) for o in used], 0)
    k = R.HINTS["length_m"] / float(hi[1] - lo[1])
    cx = float(lo[0] + hi[0]) / 2 if getattr(R, "CENTRE_X", False) else 0.0
    cy = float(lo[1] + hi[1]) / 2
    ground = float(lo[2]) - R.HULL_Z / k
    out = {}
    mx, my = getattr(R, "PAD", {}).get("mount", MOUNT)     # within the car code's 5 cm of its mount
    for pn, sx, sy in (("pad_fl", 1, -1), ("pad_fr", -1, -1), ("pad_rl", 1, 1), ("pad_rr", -1, 1)):
        out[WHEEL_OF[pn]] = {"x": cx + sx * mx / k, "y": cy + sy * my / k, "z": ground + FACE / k,
                             "r": FACE / k, "width": 0.30 / k, "rim_r": 0.20 / k}
    T = Matrix.Scale(k, 4) @ Matrix.Translation((-cx, -cy, -ground))
    for n, how in getattr(R, "THIN", {}).items():
        for mn in [m for m in meshes if _key(m) == n]: thin_slats(meshes[mn].data, *how)
    if hasattr(R, "TEXSPLIT"): texture_split(meshes, R, T)
    for n in getattr(R, "CANOPY", {}).get("parts", ()):
        bm = bmesh.new(); bm.from_mesh(meshes[n].data); _CANOPY_SRC.append(bm)
    for key in getattr(R, "FIN_BOXES", ()):      # thin fins rebuilt as plain boxes, one per fin (they shred when simplified)
        for mn in [m for m in meshes if _key(m) == key]: _FINS.extend(_fin_boxes(meshes[mn].data))
    for key in getattr(R, "PANEL_FIELDS", ()):      # slat fields that cannot survive simplifying: one closed panel each
        key, at = (key, "back") if isinstance(key, str) else key       # ("name", "mid"): the panel halfway up the slats
        pts = np.concatenate([vco(meshes[mn].data) for mn in meshes if _key(mn) == key]) if any(_key(mn) == key for mn in meshes) else None
        if pts is not None: _FIELDS.extend(_field_panels(pts, at))
    for n in getattr(R, "CANOPY", {}).get("skin", ()):      # the author's whole paint shell, for the seam (class Seam)
        bm = bmesh.new(); bm.from_mesh(meshes[n].data); _SKIN_SRC.append(bm)
    # the author's pads, kept before the converter frees the source (moved to car space in hook())
    for pn, parts in getattr(R, "PAD_PARTS", {}).items():
        for n in parts:
            me = meshes[n].data
            bm = bmesh.new(); bm.from_mesh(me)
            for layer in list(bm.loops.layers.uv.values()): bm.loops.layers.uv.remove(layer)
            _AUTHOR.setdefault(pn, []).append((bm, R.pad_slot(n, me.materials[0].name if me.materials and me.materials[0] else "")))
    return out


def _hull2(P):
    P = sorted(set(map(tuple, np.round(P, 6))))
    if len(P) < 3: return P
    cr = lambda o, a, b: (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])
    lo, up = [], []
    for p in P:
        while len(lo) >= 2 and cr(lo[-2], lo[-1], p) <= 0: lo.pop()
        lo.append(p)
    for p in reversed(P):
        while len(up) >= 2 and cr(up[-2], up[-1], p) <= 0: up.pop()
        up.append(p)
    return lo[:-1] + up[:-1]


def _field_panels(pts, at="back"):
    """The four slat fields of a part (one per quadrant: side and upper or lower half) as flat panels: each the convex
    outline of its slats in their mean plane, set at the back of the slats (source units)."""
    out = []
    xm = 0.5 * (pts[:, 0].min() + pts[:, 0].max()); zm = float(np.median(pts[:, 2]))
    for sx in (1, -1):
        for sz in (1, -1):
            q = pts[((pts[:, 0] - xm) * sx > 0) & ((pts[:, 2] - zm) * sz > 0)]
            if len(q) < 12: continue
            c = q.mean(0); u_, s_, vt = np.linalg.svd(q - c, full_matrices=False); n = vt[2]
            if n @ (c - np.array([xm, c[1] - 1.0, zm])) < 0: n = -n        # facing out of the car
            a, b = vt[0], vt[1]; uv = np.stack([(q - c) @ a, (q - c) @ b], 1); d = (q - c) @ n
            hull = _hull2(uv)
            back = float(d.min()) if at == "back" else float(0.5 * (d.min() + d.max()))
            out.append({"c": c, "a": a, "b": b, "n": n, "hull": hull, "back": back})
    return out


def _fin_boxes(me):
    """Each loose piece of a part as its oriented box (principal axes of its vertices), source units."""
    bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=2e-5)
    left = set(bm.verts); out = []
    while left:
        v0 = left.pop(); isl = [v0]; st = [v0]
        while st:
            for e in st.pop().link_edges:
                w = e.other_vert(isl[0]) if False else None
                for u in e.verts:
                    if u in left: left.remove(u); st.append(u); isl.append(u)
        q = np.array([tuple(v.co) for v in isl])
        if len(q) < 4: continue
        c = q.mean(0); _, _, vt = np.linalg.svd(q - c, full_matrices=False)
        lo = ((q - c) @ vt.T).min(0); hi = ((q - c) @ vt.T).max(0)
        out.append((c, vt, lo, hi))
    bm.free()
    return out


def fins_obj(gb, T, slot, bvh=None, floor=None, off=0.03, log=None, name="fins"):
    """The fin boxes in car space; a box reaching below `floor` or standing more than `off` off the skin is left out."""
    bm = bmesh.new(); kept = dropped = 0
    for c, vt, lo, hi in _FINS:
        corners = [T @ Vector(c + vt[0] * (hi[0] if dx else lo[0]) + vt[1] * (hi[1] if dy else lo[1]) + vt[2] * (hi[2] if dz else lo[2]))
                   for dz in (0, 1) for dy in (0, 1) for dx in (0, 1)]
        cc = sum(corners, Vector()) / 8
        if floor is not None and min(p.z for p in corners) < floor: dropped += 1; continue
        if bvh is not None:
            h_ = bvh.find_nearest(cc, 1.0)
            if h_[0] is None or (h_[0] - cc).length > off: dropped += 1; continue
        kept += 1
        vs = []
        for dz in (0, 1):
            for dy in (0, 1):
                for dx in (0, 1):
                    vs.append(bm.verts.new(corners[dz * 4 + dy * 2 + dx]))
        for q in ((0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)):
            try: f = bm.faces.new([vs[i] for i in q]); f.material_index = gb.SLOT[slot]
            except ValueError: pass
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:]); gb.corner_uv(bm)
    if log: log("hover: fin boxes: %d kept, %d left out (below the hull or off the skin)" % (kept, dropped))
    return gb.new_obj(name, bm)


def field_obj(gb, T, slot, thick, name="slat_fields"):
    """The panels of _FIELDS in car space: a flat polygon at the back of each field and a rim `thick` deep behind it."""
    bm = bmesh.new()
    for F in _FIELDS:
        top = [T @ Vector(F["c"] + F["a"] * u + F["b"] * v + F["n"] * F["back"]) for u, v in F["hull"]]
        n = (T.to_3x3() @ Vector(F["n"])).normalized()
        vt = [bm.verts.new(p) for p in top]; vb = [bm.verts.new(p - n * thick) for p in top]
        f = bm.faces.new(vt); f.material_index = gb.SLOT[slot]; f.normal_update()
        if f.normal.dot(n) < 0: f.normal_flip()
        g = bm.faces.new(vb[::-1]); g.material_index = gb.SLOT[slot]; g.normal_update()
        if g.normal.dot(n) > 0: g.normal_flip()
        k = len(vt)
        for i in range(k):
            s = bm.faces.new([vt[i], vt[(i + 1) % k], vb[(i + 1) % k], vb[i]]); s.material_index = gb.SLOT[slot]
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    gb.corner_uv(bm)
    o = gb.new_obj(name, bm)
    return o


def _key(name):
    return name.split("|")[1].split("_L_")[0] if "|" in name else name


def thin_slats(me, keep_every, widen):
    """Fewer, thicker blades: a part drawn as a row of small blades keeps every keep_every-th blade, each made widen
    times as thick along the row, so the row reads as solid bars at a distance instead of breaking into dashes."""
    bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table()
    left = set(bm.faces); isl = []
    while left:
        st = [left.pop()]; cur = set(st)
        while st:
            for e in st.pop().edges:
                for f in e.link_faces:
                    if f in left: left.remove(f); st.append(f); cur.add(f)
        isl.append(cur)
    if len(isl) < 4:
        bm.free(); return
    cen = np.array([np.mean([v.co[:] for f in I for v in f.verts], 0) for I in isl])
    c0 = cen.mean(0); u = np.linalg.svd(cen - c0)[2][0]
    order = np.argsort((cen - c0) @ u)
    dead = []
    for rank, i in enumerate(order):
        if rank % keep_every:
            dead += list(isl[i]); continue
        vs = {v for f in isl[i] for v in f.verts}; c = cen[i]
        for v in vs:
            p = np.array(v.co[:]); d = (p - c) @ u
            v.co = Vector((p + u * d * (widen - 1)).tolist())
    bmesh.ops.delete(bm, geom=dead, context="FACES")
    bm.to_mesh(me); bm.free()


_SPLIT = {}


def texture_split(meshes, R, T):
    """Splits parts by the author's own texture colour: each face of a part named in R.TEXSPLIT samples the base colour
    texture at its UV centre and R.TEXSPLIT[material](rgb, centre in car space) names its slot. split_slot() reads it back."""
    from mathutils.kdtree import KDTree
    for n, o in meshes.items():
        mat = o.data.materials[0] if o.data.materials else None
        if mat is None or mat.name not in R.TEXSPLIT: continue
        tex = next((nd.image for nd in mat.node_tree.nodes if nd.type == "TEX_IMAGE" and nd.image and any(
            l.to_socket.name == "Base Color" for out in nd.outputs for l in out.links)), None) if mat.use_nodes else None
        if tex is None: continue
        W, H = tex.size
        px = np.empty(W * H * 4, np.float32); tex.pixels.foreach_get(px); px = px.reshape(H, W, 4)
        bm = bmesh.new(); bm.from_mesh(o.data)
        bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=2e-5); bmesh.ops.triangulate(bm, faces=bm.faces[:])
        uvl = bm.loops.layers.uv.active
        for f in bm.faces:
            uv = sum((l[uvl].uv for l in f.loops), Vector((0, 0))) / len(f.loops)
            rgb = px[int((uv.y % 1) * (H - 1)), int((uv.x % 1) * (W - 1)), :3]
            c = T @ f.calc_center_median()
            _SPLIT.setdefault(mat.name, []).append((c, R.TEXSPLIT[mat.name](rgb, c)))
        bm.free()
    for m, lst in _SPLIT.items():
        kd = KDTree(len(lst))
        for i, (c, _) in enumerate(lst): kd.insert(c, i)
        kd.balance(); _SPLIT[m] = (kd, [s_ for _, s_ in lst])


def split_slot(mat, default):
    """For a recipe's slot_of: a per face slot from texture_split (default where the part was not split)."""
    if mat not in _SPLIT: return default
    kd, slots = _SPLIT[mat]
    return lambda c: slots[kd.find(c)[1]]


# ---------------------------------------------------------------- the look file
def look_fields(slot_files=None, lights=None, extra_slots=()):
    """Hover fields for HINTS["look"] (make_look.py copies them into the look file over its own)."""
    slots = ["paint", "glass", "trim", "blade_light", "tail_light", "wheel_cover", "rim_light", "satin", "gloss_black", "metal",
             "interior", "leather", "grille", "lens", "lamp_lens", "tail_lens", "lamp_bowl", "reflector", "hover_glow",
             "lights_on", "brake", "reverse", "indicator", "badge_emblem", "badge_wordmark", "badge_model", "badge_cap", "badge_plate"]
    slots += [s for s in extra_slots if s not in slots]
    files = {"glass": "glass.tres", "blade_light": "lamp_blade.tres", "tail_light": "lamp_tail.tres", "satin": "satin.tres",
             "gloss_black": "gloss_black.tres", "metal": "metal.tres", "interior": "interior.tres", "leather": "leather.tres",
             "grille": "grille.tres", "lens": "lens.tres", "lamp_lens": "lamp_lens.tres", "tail_lens": "tail_lens.tres",
             "lamp_bowl": "lamp_bowl.tres", "reflector": "reflector.tres", "hover_glow": "hover_glow.tres", "rim_light": "rim_light.tres",
             "wheel_cover": "wheel_cover.tres", "lights_on": "lights_on.tres", "brake": "brake.tres", "reverse": "reverse.tres",
             "indicator": "indicator.tres"}
    files.update(slot_files or {})
    d = {"drive_type": "hover", "pad_face_height": FACE, "pad_mounts": list(MOUNT),
         "nodes": {"body": "body", "cabin": "cabin", "wheels": [], "pads": list(NAMES)},
         "model_wheels": {}, "model_wheel_radius": 0.0,
         "model_wheel_note": "No wheels: a hover car. Each pad node's origin is the centre of its pad face, on the car code's mounts "
                             "(half_track_width 0.82, half_wheelbase 1.35) at the pads' rest height (0.545 m above the ground); "
                             "the hull floats just above.",
         "slots": slots, "slot_files": files}
    if lights:
        d["lights"] = lights
    return d


# ---------------------------------------------------------------- modelled pads
def _lathe(bm, prof, n, idx, uvl):
    """Revolves a profile [(r, z, slot of the segment to the next point)] about the pad axis; r = 0 points are single vertices."""
    ang = [2 * math.pi * j / n for j in range(n)]
    rings = []
    for r, z, s in prof:
        if r < 1e-6:
            v = bm.verts.new((0.0, 0.0, z)); rings.append([v] * n)
        else:
            rings.append([bm.verts.new((r * math.cos(a), r * math.sin(a), z)) for a in ang])
    for k_ in range(len(prof) - 1):
        for j in range(n):
            j2 = (j + 1) % n
            vs = []
            for v in (rings[k_][j], rings[k_][j2], rings[k_ + 1][j2], rings[k_ + 1][j]):
                if v not in vs: vs.append(v)
            if len(vs) < 3: continue
            f = bm.faces.new(vs); f.material_index = idx[prof[k_][2]]


def _box(bm, c, size, rotz, slot, idx):
    ca, sa = math.cos(rotz), math.sin(rotz)
    vs = []
    for dz in (-1, 1):
        for dy in (-1, 1):
            for dx in (-1, 1):
                x, y = dx * size[0] / 2, dy * size[1] / 2
                vs.append(bm.verts.new((c[0] + x * ca - y * sa, c[1] + x * sa + y * ca, c[2] + dz * size[2] / 2)))
    for q in ((0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)):
        f = bm.faces.new([vs[i] for i in q]); f.material_index = idx[slot]


def ring_pad(bm, level, idx, P):
    """An open ring pod: a ring housing (lower band in the dark pad metal, upper part and top in the body colour), its
    underside the emitter face with a white lip ring round it, the inner wall gloss black; inside the ring a hub on three
    spokes, its underside glowing and its top the badge cap. Face centre at the origin, z up."""
    n = SEG[level]
    ro, ri, H = P.get("ro", 0.23), P.get("ri", 0.13), P.get("h", 0.10)
    up = P.get("upper", "paint")
    if level == 3:
        prof = [(ri, 0.0, "hover_glow"), (ro - 0.02, 0.0, "rim_light"), (ro, 0.01, "wheel_cover"), (ro, H, up), (ri, H, "gloss_black"), (ri, 0.0, None)]
    else:
        prof = [(ri + 0.010, 0.0, "hover_glow"), (ro - 0.026, 0.0, "rim_light"), (ro - 0.008, 0.0, "rim_light"),
                (ro, 0.010, "wheel_cover"), (ro, H * 0.45, "wheel_cover"), (ro, H * 0.52, up), (ro - 0.004, H - 0.010, up),
                (ro - 0.016, H, up), (ri + 0.014, H, up), (ri + 0.002, H - 0.010, "gloss_black"), (ri, 0.014, "hover_glow"),
                (ri + 0.010, 0.0, None)]
    _lathe(bm, prof, n, idx, None)
    rh, zb, zt = P.get("hub_r", 0.065), P.get("hub_z0", 0.018), P.get("hub_z1", H * 0.72)
    hn = max(8, n // 2 // 4 * 4)
    _lathe(bm, [(0.0, zb, "hover_glow"), (rh * 0.85, zb, "satin"), (rh, zb + 0.012, "satin"), (rh, zt, "badge_cap"), (0.0, zt, None)]
           if level != 3 else [(0.0, zb, "hover_glow"), (rh, zb, "satin"), (rh, zt, "badge_cap"), (0.0, zt, None)], hn, idx, None)
    if level != 3:
        for j in range(3):
            a = math.pi / 2 + j * 2 * math.pi / 3
            mid = (rh + ri) / 2
            _box(bm, (mid * math.cos(a), mid * math.sin(a), (zb + zt) / 2), (ri - rh + 0.02, 0.018, (zt - zb) * 0.55), a, "satin", idx)
    return P.get("ro", 0.23)


def _prism(bm, c0, c1, ax, ay, n, slot, idx):
    """An elliptic post from c0 up to c1 (half widths ax across, ay along the car), closed at both ends."""
    ang = [2 * math.pi * j / n for j in range(n)]
    rings = [[bm.verts.new((c[0] + ax * math.cos(a), c[1] + ay * math.sin(a), c[2])) for a in ang] for c in (c0, c1)]
    for j in range(n):
        f = bm.faces.new([rings[0][j], rings[0][(j + 1) % n], rings[1][(j + 1) % n], rings[1][j]]); f.material_index = idx[slot]
    for r in rings:
        f = bm.faces.new(r); f.material_index = idx[slot]


def pylon_spot(bvh, w, P, log, pn):
    """Where the pad's post meets the hull: the hub if the hull is above it, else the point of the ring nearest the
    car's middle with hull above. Returns (x, y, base z, top z) in pad space, or None (the pad floats free)."""
    H = P.get("h", 0.10); ro, ri = P.get("ro", 0.23), P.get("ri", 0.13); zt = P.get("hub_z1", H * 0.72)
    rm = (ro + ri) / 2; inward = -1.0 if w["x"] > 0 else 1.0
    cands = [(0.0, 0.0, zt)] + [(inward * rm * math.cos(a), rm * math.sin(a), H) for a in (0, 0.5, -0.5, 1.0, -1.0, 1.5, -1.5)]
    for x, y, z0 in cands:
        h = bvh.ray_cast(Vector((w["x"] + x, w["y"] + y, FACE + z0 + 0.002)), Vector((0, 0, 1)), P.get("pylon_max", 0.40))
        if h[0] is not None:
            return (x, y, z0 - 0.004, h[0].z - FACE + 0.025)
    log("hover: no hull above %s within %.2f m, it floats free" % (pn, P.get("pylon_max", 0.40)))
    return None


def open_ring(bm, level, idx, P):
    """The open ring pad: a slim graphite ring (wheel_cover) with a thin body coloured band round its top edge, the white
    lip ring (rim_light) and the emitter face (hover_glow) underneath, gloss black inside; nothing in the middle, so the
    road shows through it from above. The badge cap is a small disc set into the ring's top, opposite the arm."""
    n = SEG[level]
    ro, ri, H = P.get("ro", 0.22), P.get("ri", 0.15), P.get("h", 0.06)
    if level == 3:
        prof = [(ri, 0.0, "hover_glow"), (ro - 0.02, 0.0, "rim_light"), (ro, 0.0, "wheel_cover"), (ro, H, "wheel_cover"), (ri, H, "gloss_black"), (ri, 0.0, None)]
    else:
        prof = [(ri + 0.008, 0.0, "hover_glow"), (ro - 0.020, 0.0, "rim_light"), (ro - 0.006, 0.0, "rim_light"),
                (ro, 0.008, "wheel_cover"), (ro, H - 0.016, "paint"), (ro - 0.002, H - 0.004, "paint"), (ro - 0.010, H, "wheel_cover"),
                (ri + 0.008, H, "wheel_cover"), (ri, H - 0.008, "gloss_black"), (ri, 0.010, "hover_glow"), (ri + 0.008, 0.0, None)]
    _lathe(bm, prof, n, idx, None)
    if level != 3:
        a = P.get("_cap_angle", 0.0); rm = (ro + ri) / 2; r = min(0.03, (ro - ri) / 2 - 0.006)
        old = set(bm.faces)
        _lathe(bm, [(0.0, H + 0.002, "badge_cap"), (r, H + 0.002, "wheel_cover"), (r, H - 0.004, None)], 16, idx, None)
        new = set(bm.faces) - old
        vs = {v for f in new for v in f.verts}
        bmesh.ops.translate(bm, verts=list(vs), vec=Vector((rm * math.cos(a), rm * math.sin(a), 0)))


def arm_spot(bvh, w, P, log, pn):
    """Where the pad's arm grows out of the body: the nearest underside above a ring of points round the pad, the arm
    swept along the car (front pads back into the wing plate, rear pads forward into the fork). Returns (root on the ring,
    end in the body), both in car space, or None."""
    ro, ri, H = P.get("ro", 0.22), P.get("ri", 0.15), P.get("h", 0.06)
    best = None
    sweep = 1.0 if w["y"] < 0 else -1.0
    inward = -1.0 if w["x"] > 0 else 1.0
    for dx in np.arange(-0.30, 0.301, 0.05):
        for dy in np.arange(-0.10, 0.701, 0.05):
            p = Vector((w["x"] + dx, w["y"] + sweep * dy, FACE + H + 0.01))
            h = bvh.ray_cast(p, Vector((0, 0, 1)), P.get("arm_max", 0.45))
            if h[0] is None: continue
            dz = h[0].z - p.z
            want = P.get("arm_sweep", 0.30)
            cost = dz + P.get("arm_sweep_weight", 0.6) * abs(dy - want) + 0.4 * abs(dx - inward * 0.05)
            if best is None or cost < best[0]: best = (cost, dx, sweep * dy, h[0].z)
    if best is None:
        log("hover: no body near %s for its arm" % pn); return None
    _, dx, dy, zt = best
    ang = math.atan2(dy, dx) if abs(dx) + abs(dy) > 1e-6 else math.atan2(0, inward)
    rm = (ro + ri) / 2
    root = Vector((w["x"] + rm * math.cos(ang), w["y"] + rm * math.sin(ang), FACE + H - 0.01))
    end = Vector((w["x"] + dx, w["y"] + dy, zt + 0.035))
    if (end - root).length < 0.08:
        end = root + Vector((0, 0, 0.08))
    return root, end, ang


def arm_obj(gb, root, end, level, P, name):
    """A swept, tapered arm: an angular six sided section, thin at the pad, broad where it meets the body."""
    d = (end - root).normalized()
    side = d.cross(Vector((0, 0, 1)))
    side = side.normalized() if side.length > 1e-4 else Vector((1, 0, 0))
    up = side.cross(d).normalized()
    if up.z < 0: up = -up
    n = {"top": 10, 0: 8, 1: 5, 2: 3, 3: 2}[level]
    w0, t0 = P.get("arm_w", (0.05, 0.10)), P.get("arm_t", (0.026, 0.045))
    sec = [(-0.5, 0.0), (-0.32, 0.5), (0.32, 0.5), (0.5, 0.0), (0.32, -0.5), (-0.32, -0.5)]
    bm = bmesh.new(); rings = []
    for i in range(n + 1):
        t = i / n
        c = root.lerp(end, t)
        ww = w0[0] + (w0[1] - w0[0]) * t; tt = t0[0] + (t0[1] - t0[0]) * t
        rings.append([bm.verts.new(c + side * (a * ww) + up * (b * tt)) for a, b in sec])
    sl = gb.SLOT[P.get("arm_slot", "paint")]
    for i in range(n):
        for j in range(6):
            f = bm.faces.new([rings[i][j], rings[i][(j + 1) % 6], rings[i + 1][(j + 1) % 6], rings[i + 1][j]]); f.material_index = sl
    for r in (rings[0], rings[-1]):
        f = bm.faces.new(r); f.material_index = sl
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    gb.corner_uv(bm)
    o = gb.new_obj(name, bm)
    o.data.shade_smooth(); o.data.set_sharp_from_angle(angle=math.radians(30))
    return o


def bubble(gb, level, B, name="canopy_bubble"):
    """One clean glass bubble over the cockpit: stations along y from B["y0"] to B["y1"]; at each a half ellipse from the
    sill (B["base"]) up to a crown that rises to B["peak"] and falls back into the body; narrow at the nose end."""
    nt = {"top": 40, 0: 30, 1: 18, 2: 10, 3: 6}[level]; na = {"top": 28, 0: 20, 1: 12, 2: 8, 3: 6}[level]
    y0, y1, base, peak, W = B["y0"], B["y1"], B["base"], B["peak"], B["w"]
    tp = B.get("t_peak", 0.5)
    bm = bmesh.new(); rows = []
    for i in range(nt + 1):
        t = i / nt
        y = y0 + (y1 - y0) * t
        u = t / tp if t < tp else (1 - t) / (1 - tp)
        top = base + (peak - base) * (math.sin(u * math.pi / 2) ** B.get("bulge", 0.7)) + B.get("tail_drop", 0.0) * (0 if t < tp else 0)
        if t >= tp: top = max(top, B.get("tail_top", base))
        w = W * min(1.0, 0.35 + 0.65 * math.sin(min(1.0, t / B.get("t_full", 0.35)) * math.pi / 2))
        rows.append([bm.verts.new((w * math.cos(a), y, base + (top - base) * math.sin(a))) for a in [math.pi * j / na for j in range(na + 1)]])
    for i in range(nt):
        for j in range(na):
            f = bm.faces.new([rows[i][j], rows[i][j + 1], rows[i + 1][j + 1], rows[i + 1][j]]); f.material_index = gb.SLOT["glass"]
    for f in bm.faces:
        f.normal_update()
        c = f.calc_center_median()
        if f.normal.dot(Vector((c.x, 0, c.z - base + 0.05))) < 0: f.normal_flip()
    gb.corner_uv(bm)
    o = gb.new_obj(name, bm); o.data.shade_smooth()
    return o


def box_obj(gb, boxes, name):
    """Plain boxes (cabin floor, walls, dash, seat): each (centre, size, slot, tilt about x in degrees)."""
    bm = bmesh.new()
    for c, sz, sl, tilt in boxes:
        R_ = Matrix.Rotation(math.radians(tilt), 3, "X")
        vs = [bm.verts.new(Vector(c) + R_ @ Vector((dx * sz[0] / 2, dy * sz[1] / 2, dz * sz[2] / 2)))
              for dz in (-1, 1) for dy in (-1, 1) for dx in (-1, 1)]
        for q in ((0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)):
            f = bm.faces.new([vs[i] for i in q]); f.material_index = gb.SLOT[sl]
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    gb.corner_uv(bm)
    o = gb.new_obj(name, bm); o.data.shade_flat() if hasattr(o.data, "shade_flat") else None
    return o


def tail_ring(gb, level, Rg, bvh, name="tail_ring"):
    """The ring pod circling the tail: a superelliptic hoop round the body at y Rg["y"] (centre z Rg["z"], half sizes
    Rg["a"] across and Rg["b"] up, power Rg["n"]), a band Rg["depth"] long and Rg["t"] thick: body colour outside, the
    hover glow inside, its trailing face the ember tail light, its leading face satin. Four short struts join it to the body."""
    n = {"top": 128, 0: 96, 1: 56, 2: 32, 3: 32}[level]     # LOD3 too: fewer cut the square corners off the outline
    a, b, pw, t, d, y0, zc = Rg["a"], Rg["b"], Rg.get("n", 4.0), Rg["t"], Rg["depth"], Rg["y"], Rg["z"]

    def pt(th, grow):
        c, s_ = math.cos(th), math.sin(th)
        return ((a + grow) * math.copysign(abs(c) ** (2 / pw), c), (b + grow) * math.copysign(abs(s_) ** (2 / pw), s_))
    bm = bmesh.new()
    # section corners: (grow outward, y) round the band; the slot of the face from this corner to the next
    sec = [(0.0, y0 - d / 2, "satin"), (t, y0 - d / 2, "paint"), (t, y0 + d / 2, "tail_light"), (0.0, y0 + d / 2, "hover_glow")]
    rings = []
    for i in range(n):
        th = 2 * math.pi * i / n
        rings.append([bm.verts.new((pt(th, g)[0], y, zc + pt(th, g)[1])) for g, y, _ in sec])
    idx = dict(gb.SLOT); idx["hover_glow"] = len(gb.MATS)
    for i in range(n):
        j = (i + 1) % n
        for k in range(4):
            f = bm.faces.new([rings[i][k], rings[j][k], rings[j][(k + 1) % 4], rings[i][(k + 1) % 4]]); f.material_index = idx[sec[k][2]]
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    for th in Rg.get("struts", (0.6, math.pi - 0.6, math.pi + 0.6, -0.6)):
        x, z = pt(th, 0.0); o = Vector((x, y0, zc + z)); dirv = Vector((-x, 0, -z)).normalized()
        h = bvh.ray_cast(o, dirv, 0.6)
        if h[0] is None: continue
        L = (h[0] - o).length + 0.02
        side = dirv.cross(Vector((0, 1, 0))).normalized()
        sw, sd = 0.022, d * 0.6
        vs = [bm.verts.new(o + dirv * (L * u) + side * (sw * sx) + Vector((0, sd / 2 * sy, 0))) for u in (0, 1) for sy in (-1, 1) for sx in (-1, 1)]
        for q in ((0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)):
            f = bm.faces.new([vs[i] for i in q]); f.material_index = idx["satin"]
    gb.corner_uv(bm)
    o = gb.new_obj(name, bm)
    o.data.materials.append(bpy.data.materials.get("hover_glow"))
    o.data.shade_smooth(); o.data.set_sharp_from_angle(angle=math.radians(40))
    return o


def gap_strips(o, width, log, cap=10 ** 9, skip=()):
    """Panel gaps drawn solid: every open edge of the paint gets a dark strip `width` wide lying on its panel (0.5 mm
    proud), so a gap thinner than a pixel reads as one line at a distance instead of breaking into dots."""
    names = [m.name.split(".")[0] if m else "" for m in o.data.materials]
    if "paint" not in names or "gloss_black" not in names: return
    pi, gi = names.index("paint"), names.index("gloss_black")
    bm = bmesh.new(); bm.from_mesh(o.data); uvl = bm.loops.layers.uv.active
    edges = [e for e in bm.edges if len(e.link_faces) == 1 and e.link_faces[0].material_index == pi and e.calc_length() > 1e-4]
    # only real gaps: an open paint edge with another open paint edge across from it within 8 mm (two panels meeting),
    # not the paint's border with another part
    from mathutils.kdtree import KDTree
    kd = KDTree(max(1, len(edges)))
    for i, e in enumerate(edges): kd.insert((e.verts[0].co + e.verts[1].co) / 2, i)
    kd.balance()
    keep = []
    for e in edges:
        vs = set(e.verts)
        for _, j, d in kd.find_range((e.verts[0].co + e.verts[1].co) / 2, 0.008):
            if not (set(edges[j].verts) & vs) and edges[j] is not e:
                keep.append(e); break
    edges = keep
    def skipped(e):          # the recipe's GAP_SKIP boxes: no strips there
        c = (e.verts[0].co + e.verts[1].co) / 2
        return any(all(lo[k] <= c[k] <= hi[k] for k in range(3)) for lo, hi in skip)
    if skip:
        n0 = len(edges); edges = [e for e in edges if not skipped(e)]
        log("hover: %s: %d panel gap edges left without a strip (GAP_SKIP)" % (o.name, n0 - len(edges)))
    if len(edges) > cap:      # within the level's triangle budget: the longest edges first
        edges = sorted(edges, key=lambda e: -e.calc_length())[:cap]
    new = []
    for e in edges:
        f = e.link_faces[0]; a, b = e.verts[0].co.copy(), e.verts[1].co.copy(); n = f.normal.copy()
        t = (b - a).normalized(); d = n.cross(t)
        if d.dot(f.calc_center_median() - (a + b) / 2) < 0: d = -d
        lift = n * 0.0005
        vs = [bm.verts.new(a + lift), bm.verts.new(b + lift), bm.verts.new(b + d * width + lift), bm.verts.new(a + d * width + lift)]
        g = bm.faces.new(vs); g.material_index = gi; g.smooth = False
        if g.normal.dot(n) < 0: g.normal_flip()
        new.append(g)
    if uvl:
        for g in new:
            for l in g.loops: l[uvl].uv = (0.995, 0.995)
    bm.to_mesh(o.data); bm.free()
    log("hover: %s: %d panel gap edges drawn as %.0f mm strips" % (o.name, len(edges), width * 1000))


def smooth_normals(o, reg, log):
    """The author's shallow ripples smoothed out of the reflection: in the box reg["min"]..reg["max"] (car space), on faces
    of slot reg.get("slot", "paint") whose normal leans along reg["axis"], each corner takes the mean normal within reg["r"]."""
    from mathutils.kdtree import KDTree
    me = o.data
    names = [m.name.split(".")[0] if m else "" for m in me.materials]
    si = names.index(reg.get("slot", "paint")) if reg.get("slot", "paint") in names else -1
    n_l = len(me.loops)
    cn = np.empty(n_l * 3, np.float32); me.corner_normals.foreach_get("vector", cn); cn = cn.reshape(-1, 3)
    lv = np.empty(n_l, np.int64); me.loops.foreach_get("vertex_index", lv)
    co = np.empty(len(me.vertices) * 3, np.float32); me.vertices.foreach_get("co", co); co = co.reshape(-1, 3)
    lf = np.empty(n_l, np.int64)
    for f in me.polygons: lf[f.loop_start:f.loop_start + f.loop_total] = f.index
    mi = np.empty(len(me.polygons), np.int64); me.polygons.foreach_get("material_index", mi)
    lo, hi, ax = np.array(reg["min"]), np.array(reg["max"]), reg.get("axis", 0)
    p = co[lv]
    sel = (mi[lf] == si) & np.all((p >= lo) & (p <= hi), 1) & (np.abs(cn[:, ax]) > 0.5)
    ids = np.flatnonzero(sel)
    if len(ids) < 10: return
    kd = KDTree(len(ids))
    for k, i in enumerate(ids): kd.insert(p[i].tolist(), k)
    kd.balance()
    out = cn.copy()
    for k, i in enumerate(ids):
        near = [ids[j] for _, j, _ in kd.find_range(p[i].tolist(), reg["r"])]
        near = [j for j in near if cn[j] @ cn[i] > 0.7]
        m_ = cn[near].mean(0); out[i] = m_ / max(np.linalg.norm(m_), 1e-9)
    if "sharp_edge" in me.attributes: pass
    me.normals_split_custom_set([tuple(v) for v in out])
    log("hover: %s: %d corners smoothed over %.0f cm" % (o.name, len(ids), reg["r"] * 200))


class Canopy:
    """A new glasshouse fitted to the author's outer shape: stations along the car, each a superelliptic arch from the
    belt (half width w, height zb) to the crown (top), all sampled from the author's glass (and the roof above it) and
    smoothed. surface(t, u, side): t 0..1 nose to tail, u 0 at the belt to 1 at the crown."""

    def __init__(self, C, bvh_glass, bvh_body, log):
        y0, y1 = C["y"]; n = 60; self.C = C
        ys = np.linspace(y0, y1, n); W, ZB, TOP = [], [], []
        for y in ys:
            best = None
            for x in np.arange(0.0, 0.8, 0.005):
                h = bvh_glass.ray_cast(Vector((x, y, 3.0)), Vector((0, 0, -1)), 4.0)
                if h[0] is not None: best = (x, h[0].z)
            tops = [b.ray_cast(Vector((0, y, 3.0)), Vector((0, 0, -1)), 4.0)[0] for b in (bvh_glass, bvh_body)]
            top = max([q.z for q in tops if q is not None] or [0.0])
            W.append(best[0] if best else np.nan); ZB.append(best[1] if best else np.nan); TOP.append(top)
        W, ZB, TOP = (np.array(a, float) for a in (W, ZB, TOP))
        ok = ~np.isnan(W)
        W = np.interp(ys, ys[ok], W[ok]); ZB = np.interp(ys, ys[ok], ZB[ok])
        k = np.ones(7) / 7
        sm = lambda a: np.convolve(np.pad(a, 3, mode="edge"), k, mode="valid")
        self.ys, self.W, self.ZB, self.TOP = ys, sm(sm(W)), sm(sm(ZB)), sm(sm(np.maximum(TOP, ZB + 0.02)))
        self.W = np.maximum(self.W * C.get("w_scale", 1.0), 0.03)
        log("canopy stations: y %.2f..%.2f, half width %.2f..%.2f, belt %.2f..%.2f, crown %.2f..%.2f" % (
            y0, y1, self.W.min(), self.W.max(), self.ZB.min(), self.ZB.max(), self.TOP.min(), self.TOP.max()))

        self.U = np.linspace(0, 1, 21); self.YC = np.full(21, self.ys[-1]); self.YS = np.full(21, self.ys[-1]); self.HE = np.full(21, np.nan)

    def sec(self, y):
        top = np.interp(y, self.ys, self.TOP)
        if y > self.ys[-1] and getattr(self, "HY", None) is not None:      # behind the last station: under the hump's top
            top = min(top, float(np.interp(y, self.HY, self.HT)) - 0.012)
        return np.interp(y, self.ys, self.W), np.interp(y, self.ys, self.ZB), top

    def Y(self, t, u, end="surf"):
        ye = np.interp(u, self.U, self.YS if end == "surf" else self.YC)
        return self.ys[0] + (ye - self.ys[0]) * t

    def at(self, t, u=0.0):
        y = self.Y(t, u); w, zb, top = self.sec(y)
        return y, w, zb, top

    def point(self, y, u, side=1):
        w, zb, top = self.sec(y); p = self.C.get("p", 2.6); a = u * math.pi / 2
        return Vector((side * w * math.cos(a) ** (2 / p), y, zb + (top - zb) * math.sin(a) ** (2 / p)))

    def surface(self, t, u, side=1, lift=0.0):
        q = self.point(self.Y(t, u), u, side)
        if lift:
            e = 1e-3
            du = self.surface(t, min(1, u + e), side) - self.surface(t, max(0, u - e), side)
            dt = self.surface(min(1, t + e), u, side) - self.surface(max(0, t - e), u, side)
            nrm = dt.cross(du)
            if nrm.length > 1e-9:
                nrm.normalize()
                if nrm.dot(Vector((side * 0.3, 0, 1))) < 0: nrm = -nrm
                q = q + nrm * lift
        return q

    def u_of(self, y, z):
        w, zb, top = self.sec(y); p = self.C.get("p", 2.6)
        r = np.clip((z - zb) / max(top - zb, 1e-6), 0, 1) ** (p / 2)
        return float(np.arcsin(r) / (math.pi / 2))

    def fit_end(self, bvh, log):
        """The last arch follows the hump's real front edge: per height, the hump surface met looking back from inside
        the glasshouse; the glass runs on under the paint by C["overlap"]."""
        self.HY = np.linspace(self.ys[-1], self.ys[-1] + 0.6, 13); ht = []
        for y in self.HY:
            h = bvh.ray_cast(Vector((0, y, 3.0)), Vector((0, 0, -1)), 4.0)
            ht.append(h[0].z if h[0] is not None else self.TOP[-1])
        self.HT = np.array(ht)
        for i, u in enumerate(self.U):
            q = self.point(self.ys[-1] - 0.35, min(u, 0.97))
            o = Vector((q.x * 0.8, q.y, q.z - 0.01 if u > 0.05 else q.z + 0.01))
            h = bvh.ray_cast(o, Vector((0, 1, 0)), 0.9)
            self.HE[i] = h[0].y if h[0] is not None and h[0].y < self.ys[-1] + 0.6 else np.nan
        log("canopy: the hump's edge behind the last arch: %s" % [None if np.isnan(v) else round(float(v), 2) for v in self.HE[::4]])

    def inside(self, c, margin=0.01, out=0.0):
        if c.y < self.ys[0] - 0.02: return False
        w, zb, top = self.sec(c.y)
        if abs(c.x) > w + margin + out or c.z < zb - margin: return False
        return c.y < np.interp(self.u_of(c.y, c.z), self.U, self.YC) - 0.005


def _grid(bm, pts, slot_idx, rows, cols):
    vs = [[bm.verts.new(p) for p in row] for row in pts]
    for i in range(rows - 1):
        for j in range(cols - 1):
            f = bm.faces.new([vs[i][j], vs[i][j + 1], vs[i + 1][j + 1], vs[i + 1][j]]); f.material_index = slot_idx


def canopy_objs(gb, cp, level, log):
    """The glass, the belt lip, the cross bar, the two A pillars and the arch at the hump, as one object."""
    C = cp.C
    nt = {"top": 64, 0: 48, 1: 26, 2: 14, 3: 8}[level]; nu = {"top": 20, 0: 16, 1: 10, 2: 6, 3: 4}[level]
    bm = bmesh.new(); G, P, K = gb.SLOT["glass"], gb.SLOT["paint"], gb.SLOT["gloss_black"]
    # glass: both halves, belt to crown
    for side in (1, -1):
        _grid(bm, [[cp.surface(i / nt, j / nu, side) for j in range(nu + 1)] for i in range(nt + 1)], G, nt + 1, nu + 1)
    solid = C.get("solid")
    # the lip along the belt: closed from 3 cm up the glass down over the cut shell to 3 cm below the belt, on the body
    for side in (() if solid else (1, -1)):
        rows = []
        for i in range(nt + 1):
            y, w, zb, top = cp.at(i / nt)
            up = cp.point(y, C.get("lip_u", 0.10), side); up = Vector((up.x + side * 0.003, up.y, up.z))
            mid = Vector((side * (w + 0.005), y, zb))
            row = [up, mid]; prev = mid
            for dz in C.get("lip_rows", (0.02, 0.04, 0.07, 0.10)):
                h = cp.body.ray_cast(Vector((side * (w + 0.3), y, zb - dz)), Vector((-side, 0, 0)), 0.9) if cp.body else (None,)
                q = (h[0] - Vector((side * 0.004, 0, 0))) if h[0] is not None else Vector((prev.x, y, zb - dz))
                row.append(q); prev = q
            rows.append(row)
        _grid(bm, rows, P, nt + 1, len(rows[0]))
    # the wedge between the last arch and the hump's leaning front edge, closed in body colour (3 cm under the hump)
    for side in (() if solid else (1, -1)):
        rows = []
        for j, u in enumerate(cp.U):
            a_ = cp.surface(1.0, u, side)
            he = cp.HE[j]
            yb = (he if not np.isnan(he) else a_.y) + 0.03
            hz = cp.body.ray_cast(Vector((a_.x, yb, 3.0)), Vector((0, 0, -1)), 4.0)[0] if cp.body else None
            b_ = Vector((a_.x, yb, min(a_.z, hz.z - 0.01) if hz is not None else a_.z))
            rows.append([a_ + Vector((0, -0.01, 0)), b_])
        g0 = len(bm.faces)
        _grid(bm, rows, P, len(rows), 2)
        bm.faces.ensure_lookup_table()
        for f in bm.faces[g0:]:
            f.normal_update()
            if f.normal.dot(Vector((side * 0.5, 0, 1))) < 0: f.normal_flip()
    # a satin bulkhead across the hump opening, just behind the glass, so nothing behind it shows
    fan = []
    for side in (1, -1):
        for j in range(nu + 1):
            u = j / nu if side > 0 else 1 - j / nu
            q = cp.point(float(np.interp(u, cp.U, cp.YC)) + 0.008, u, side); fan.append(q)
    if not solid:
        yc = float(np.mean(cp.YC)) + 0.012; w_, zb_, top_ = cp.sec(yc)
        cv = bm.verts.new((0, yc, zb_ + 0.3 * (top_ - zb_))); fv = [bm.verts.new(q) for q in fan]
        for j in range(len(fv) - 1):
            f = bm.faces.new([cv, fv[j], fv[j + 1]]); f.material_index = gb.SLOT["satin"]
    def band(path, width, lift, slot):
        """A strip along a path of (t, u, side) points on the surface, width across it, lifted off the glass."""
        pts = [cp.surface(t, u, sd, lift) for t, u, sd in path]
        rows = []
        for k, (t, u, sd) in enumerate(path):
            a = pts[max(0, k - 1)]; b = pts[min(len(pts) - 1, k + 1)]
            tan = (b - a).normalized(); nrm = (cp.surface(t, u, sd, 0.01) - cp.surface(t, u, sd)).normalized()
            off = tan.cross(nrm).normalized() * (width / 2)
            rows.append([pts[k] - off, pts[k] + off])
        _grid(bm, rows, slot, len(rows), 2)
    m = {"top": 24, 0: 18, 1: 10, 2: 6, 3: 4}[level]
    bars = []
    tb = C["bar_t"]
    bars.append([(tb, 1 - j / m, 1) for j in range(m + 1)] + [(tb, j / m, -1) for j in range(1, m + 1)])
    for sd in (1, -1):
        (t0, u0), (t1, u1) = C["pillar"]
        bars.append([(t0 + (t1 - t0) * j / m, u0 + (u1 - u0) * j / m, sd) for j in range(m + 1)])
    ends = [[(te, 1 - j / m, 1) for j in range(m + 1)] + [(te, j / m, -1) for j in range(1, m + 1)] for te in (0.0, 1.0)]
    wd = C.get("bar_w", 0.042)
    for path in (() if solid else ends):
        band(path, C.get("arch_w", 0.07), 0.004, P)
    for path in bars:
        if level != 3: band(path, wd + 0.012, 0.0015, K)       # the thin gloss black edge next to the glass
        band(path, wd, 0.004, P)
    gb.corner_uv(bm)
    for f in bm.faces:        # every face outward (away from the canopy's middle line); the bulkhead faces forward
        f.normal_update(); c = f.calc_center_median()
        if f.material_index == gb.SLOT["satin"]:
            if f.normal.y > 0: f.normal_flip()
        elif f.normal.dot(Vector((c.x, 0, 0.6))) < 0: f.normal_flip()
    o = gb.new_obj("canopy_new", bm); o.data.shade_smooth(); o.data.set_sharp_from_angle(angle=math.radians(35))
    return o


class Seam:
    """The glass seam made loop first (the author's paint is a closed shell about 8 mm thick):
    C2, one smooth loop on the intact outer skin round the old window, the same for every level; the shell cut along it
    with an exact knife (a ruled band through C2), everything inside gone, so the shell keeps one chain on its outer face
    and one on its inner face; per level one patch: an even quad grid from C2 to C1 (the glass border, the Canopy
    surface's rounded outline) on the outer face, the same 8 mm in on the inner face, closed at C1, and the glass inside C1
    on the Canopy surface. Patch and skin share the chain vertices, glass and paint share C1."""

    def __init__(self, gb, cp, skin, form_bm, log, C):
        from mathutils.bvhtree import BVHTree
        from mathutils.kdtree import KDTree
        self.gb, self.cp, self.log, self.C = gb, cp, log, C
        P = dict(drop=0.075, side_out=0.02, nose_ahead=0.07, hump_back=0.22, h=0.02, rc_t=0.035, rc_s=0.22, t_nose=0.03, relax=0.08)
        P.update(C.get("seam", {}) if isinstance(C.get("seam"), dict) else {}); self.P = P
        bmesh.ops.remove_doubles(skin, verts=skin.verts[:], dist=1e-5)
        skin.normal_update()
        for reg in C.get("relax_regions", ()): _relax_region(skin, reg, log)
        self.old_open = old_open = sum(1 for e in skin.edges if e.is_boundary)
        log("seam: the author's paint welded: %d faces, %d open edges" % (len(skin.faces), old_open))
        # the outer face: faces whose normal ray (either way) escapes past the skin, the old glass and the frame
        occ = skin.copy(); t_ = bpy.data.meshes.new("t"); form_bm.to_mesh(t_); occ.from_mesh(t_); bpy.data.meshes.remove(t_)
        bvh_occ = BVHTree.FromBMesh(occ); occ.free()
        skin.faces.ensure_lookup_table()
        outer = []
        for f in skin.faces:
            c = f.calc_center_median(); n = f.normal
            outer.append(any(bvh_occ.ray_cast(c + d * 0.002, d, 6.0)[0] is None for d in (n, -n)))
        lay = skin.faces.layers.int.new("seam_out")
        ob = bmesh.new(); vm = {}
        for f, o_ in zip(skin.faces, outer):
            f[lay] = 1 if o_ else 2
            if not o_: continue
            vs = []
            for v in f.verts:
                if v.index not in vm: vm[v.index] = ob.verts.new(v.co)
                vs.append(vm[v.index])
            ob.faces.new(vs)
        ob.normal_update(); self.bvh_out = bvh_out = BVHTree.FromBMesh(ob)
        def seen(f):              # any of a cone of rays round either normal escapes (a crevice beside an arm is seen)
            c = f.calc_center_median(); n = f.normal
            t1 = n.orthogonal().normalized(); t2 = n.cross(t1)
            for s in (1, -1):
                for a, b in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1), (0.7, 0.7), (-0.7, 0.7), (0.7, -0.7), (-0.7, -0.7)):
                    d = (n * s + (t1 * a + t2 * b) * 0.9).normalized()
                    if bvh_occ.ray_cast(c + d * 0.002, d, 6.0)[0] is None: return True
            return False
        nb_ = 0
        for f, o_ in zip(skin.faces, outer):      # the shell's back face (within 2.5 cm of the outer face, never seen): 0
            if not o_:
                c = f.calc_center_median(); hh = bvh_out.find_nearest(c, 0.025)
                if hh[0] is not None and not seen(f): f[lay] = 0; nb_ += 1
        log("seam: %d faces are the shell's back face (left out at LOD2 and LOD3)" % nb_)
        inner_pts = [f.calc_center_median() for f, o_ in zip(skin.faces, outer) if not o_]
        inner_pts = [q for q in inner_pts if (bvh_out.find_nearest(q, 1.0)[0] - q).length > 0.015]
        kd_in = KDTree(len(inner_pts) + old_open + 1)
        for i, q in enumerate(inner_pts): kd_in.insert(q, i)
        for e in skin.edges:
            if e.is_boundary: kd_in.insert((e.verts[0].co + e.verts[1].co) / 2, len(inner_pts))
        kd_in.balance()
        # the author's outer form for the band: outer skin, window frame, old glass
        form = form_bm.copy()
        for f in ob.faces: form.faces.new([form.verts.new(v.co) for v in f.verts])
        self.bvh_form = BVHTree.FromBMesh(form); form.free(); ob.free()
        self.ref = skin.copy(); self.ref.normal_update(); self.ref.faces.ensure_lookup_table(); self.bvh_ref = BVHTree.FromBMesh(self.ref)
        # the skin's sill (top of the flank) per y
        bvh_sk = BVHTree.FromBMesh(skin); self.bvh_sk = bvh_sk
        RY = np.linspace(-1.95, 0.75, 55); RZ = []
        for y in RY:
            top = None
            for z in np.arange(0.74, 1.3, 0.005):
                h = bvh_sk.ray_cast(Vector((-1.5, y, z)), Vector((1, 0, 0)), 1.4)
                if h[0] is None or h[0].x > -0.2: break
                top = z
            RZ.append(top if top is not None else np.nan)
        RZ = np.array(RZ, float); ok = ~np.isnan(RZ); RZ = np.interp(RY, RY[ok], RZ[ok])
        RZ = np.convolve(np.pad(RZ, 3, mode="edge"), np.ones(7) / 7, mode="valid")
        sill = lambda y: float(np.interp(y, RY, RZ))
        # C1 and C2 at full density
        self.na0, self.ns0 = 26, 100
        rp0 = self.ring_param(self.na0, self.ns0); N = len(rp0); na = self.na0; NH = N // 2
        C1 = [self.surf(t, s) for t, s in rp0]

        def guess(i):
            t, s = rp0[i]; c = C1[i]; sd = 1 if s >= 0 else -1
            if na <= i <= NH - na or NH + na <= i <= N - na:
                return Vector((c.x + sd * P["side_out"], c.y, min(c.z, sill(c.y)) - P["drop"]))
            if i < na or i > N - na:
                return Vector((c.x * 1.15 + sd * 0.02, c.y - P["nose_ahead"], c.z - 0.04))
            return Vector((c.x * 1.1 + sd * 0.02, c.y + P["hump_back"], c.z + 0.02))
        onto = lambda G: [(bvh_out.find_nearest(p, 0.5)[0] or p).copy() for p in G]
        C2 = onto([guess(i) for i in range(N)])
        for _ in range(12): C2 = _symm(onto(_smooth_closed(C2, 6)))
        for rnd in range(6):
            bad = 0
            for i in range(N):
                q, j, dist = kd_in.find(C2[i])
                if dist < 0.07:
                    away = C2[i] - Vector(q)
                    C2[i] = C2[i] + (away.normalized() if away.length > 1e-6 else Vector((0, 0, -1))) * (0.07 - dist) * 1.2; bad += 1
            C2 = onto(C2)
            for _ in range(4): C2 = _symm(onto(_smooth_closed(C2, 6)))
            if not bad: break
        C2 = onto(C2)
        clr = [kd_in.find(p)[2] for p in C2]
        log("seam: C2 %.2f m long, %d points, clearance from the torn zone min %.1f cm, median %.1f cm; on the flanks %.1f cm under the skin's sill"
            % (sum((C2[i] - C2[i - 1]).length for i in range(N)), N, min(clr) * 100, float(np.median(clr)) * 100, P["drop"] * 100))
        self.C2full = C2
        # the knife: a ruled band (2h along the skin normal) through C2, exact intersect, then the cut edges split
        dense = _resample_closed(C2, N * 3); DN, DB = [], []
        cut = bmesh.new(); rings = []
        for i, p in enumerate(dense):
            n = bvh_out.find_nearest(p)[1].copy()
            if n.dot(p - _axisq(p)) < 0: n = -n
            tg = (dense[(i + 1) % len(dense)] - dense[i - 1]).normalized(); b = n.cross(tg).normalized()
            c1n = min(C1, key=lambda q: (q - p).length)
            if b.dot(p - c1n) < 0: b = -b
            DN.append(n); DB.append(b)
            rings.append([cut.verts.new(p + n * a * P["h"]) for a in (1, -1)])
        for i in range(len(rings)):
            r0, r1 = rings[i], rings[(i + 1) % len(rings)]
            f = cut.faces.new([r0[0], r0[1], r1[1], r1[0]]); f.material_index = 1
        bvh_cut = BVHTree.FromBMesh(cut)
        kd2 = KDTree(len(dense))
        for i, p in enumerate(dense): kd2.insert(p, i)
        kd2.balance()
        for f in skin.faces: f.material_index = 0
        both = skin.copy(); t_ = bpy.data.meshes.new("t"); cut.to_mesh(t_); both.from_mesh(t_); bpy.data.meshes.remove(t_); cut.free()
        me = bpy.data.meshes.new("seam_knife"); both.to_mesh(me); both.free()
        ko = bpy.data.objects.new("seam_knife", me); bpy.context.scene.collection.objects.link(ko)
        for o_ in bpy.context.view_layer.objects: o_.select_set(False)
        bpy.context.view_layer.objects.active = ko; ko.select_set(True)
        bpy.ops.object.mode_set(mode="EDIT")
        eb = bmesh.from_edit_mesh(me)
        for f in eb.faces: f.select_set(f.material_index == 1)
        bmesh.update_edit_mesh(me)
        bpy.ops.mesh.intersect(mode="SELECT_UNSELECT", separate_mode="CUT", threshold=1e-6, solver="EXACT")
        bpy.ops.object.mode_set(mode="OBJECT")
        bm = bmesh.new(); bm.from_mesh(me); bpy.data.objects.remove(ko, do_unlink=True); bpy.data.meshes.remove(me)
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index == 1], context="FACES")
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")

        def onband(p):
            h = bvh_cut.find_nearest(p, 0.01); return h[0] is not None and (h[0] - p).length < 1e-3
        near = lambda e: onband(e.verts[0].co) and onband(e.verts[1].co)
        cut_e = [e for e in bm.edges if near(e) and onband((e.verts[0].co + e.verts[1].co) / 2)]
        bmesh.ops.split_edges(bm, edges=cut_e)

        def side_of(edges):
            s = 0.0; n = 0
            for e in edges:
                for f in e.link_faces:
                    c = f.calc_center_median(); q, j, d = kd2.find(c); s += (c - Vector(q)).dot(DB[j]); n += 1
            return s / max(n, 1)
        cs = _components(bm); dead = set()
        for c in cs[1:]:
            ed = [e for f in c for e in f.edges if e.is_boundary and near(e)]
            if (ed and side_of(ed) < 0) or len(c) < 20: dead.update(c)
        poly = np.array([(p.x, p.y) for p in C2]); zmin = min(p.z for p in C2)
        for c in cs[1:]:
            cc = sum((f.calc_center_median() for f in c), Vector()) / len(c)
            if _in_plan(poly, cc.x, cc.y) and cc.z > zmin - 0.25: dead.update(c)
        bmesh.ops.delete(bm, geom=list(dead), context="FACES")
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
        bv0 = list(set(v for e in bm.edges if e.is_boundary and near(e) for v in e.verts))
        bmesh.ops.remove_doubles(bm, verts=bv0, dist=0.0015)
        bmesh.ops.dissolve_degenerate(bm, dist=1e-5, edges=bm.edges[:])
        bnd = [e for e in bm.edges if e.is_boundary]
        c2b = [e for e in bnd if near(e)]
        chs = _edge_chains(c2b)
        kd_old = KDTree(old_open + 1); k_ = 0
        for e in skin.edges:
            if e.is_boundary: kd_old.insert((e.verts[0].co + e.verts[1].co) / 2, k_); k_ += 1
        kd_old.insert((99, 99, 99), k_); kd_old.balance()
        new_other = [e for e in bnd if not near(e) and kd_old.find((e.verts[0].co + e.verts[1].co) / 2)[2] > 1e-4]
        self.kept_old = len(bnd) - len(c2b) - len(new_other)

        def on_inner(v):
            q, j, d = kd2.find(v.co); n = DN[j]
            return bvh_sk.ray_cast(v.co + n * 0.0015, n, 0.02)[0] is not None
        cv = [list(set(v for e in c for v in e.verts)) for c in chs]
        frac = [sum(1 for v in c if on_inner(v)) / len(c) for c in cv]
        good = len(chs) == 2 and min(frac) < 0.05 and max(frac) > 0.95
        ko_ = min(range(len(cv)), key=lambda k: frac[k]) if cv else 0
        out_o, okO = _walk(cv[ko_], C2[0]) if cv else ([], False)
        in_o, okI = _walk(cv[1 - ko_], C2[0]) if len(cv) == 2 else ([], False)
        log("CHECK (a) seam cut, the same for every level: chains on C2 = %d (outer face %d vertices, closed %s, share under the outer face %.2f; inner face %d vertices, closed %s); "
            "new open edges other than C2 and the skin's old borders = %d; old borders kept %d of %d (the rest were inside the loop): %s"
            % (len(chs), len(out_o), okO, frac[ko_] if cv else -1, len(in_o), okI, len(new_other), self.kept_old, old_open,
               "ok" if good and okO and okI and not new_other else "FAIL"))
        if not (good and okO and okI):
            raise RuntimeError("seam: the cut along C2 did not give one closed chain per face")
        self.TH = max(0.004, float(np.median([(bvh_out.find_nearest(v.co)[0] - v.co).length for v in in_o])))
        bm.verts.index_update()
        self.out_i = [v.index for v in out_o]; self.in_i = [v.index for v in in_o]
        self.cut_me = bpy.data.meshes.new("seam_cut"); bm.to_mesh(self.cut_me); bm.free(); skin.free()
        self.objs = {}; self.c1 = {}

    # ---------------------------------------------------------------- parameter space of the glass
    def surf(self, t, s):
        sd, u = (1 if s >= 0 else -1), 1 - abs(s)
        return self.cp.surface(min(max(t, 0), 1), min(max(u, 0), 1), sd)

    def ring_param(self, na, ns):
        rt, rs, TN, TH = self.P["rc_t"], self.P["rc_s"], self.P["t_nose"], 1.0
        pts = []
        for k in range(na + 1):
            a = k / na
            if a < 0.5: pts.append((TN, (1 - rs) * a / 0.5))
            else:
                th = (a - 0.5) / 0.5 * math.pi / 4; pts.append((TN + rt - rt * math.cos(th), 1 - rs + rs * math.sin(th)))
        for k in range(1, ns):
            a = k / ns
            if a < 0.06:
                th = math.pi / 4 + a / 0.06 * math.pi / 4; pts.append((TN + rt - rt * math.cos(th), 1 - rs + rs * math.sin(th)))
            elif a > 0.94:
                th = math.pi / 4 + (1 - a) / 0.06 * math.pi / 4; pts.append((TH - rt + rt * math.cos(th), 1 - rs + rs * math.sin(th)))
            else: pts.append((TN + rt + (TH - TN - 2 * rt) * (a - 0.06) / 0.88, 1.0))
        for k in range(na + 1):
            a = k / na
            if a <= 0.5:
                th = math.pi / 4 - a / 0.5 * math.pi / 4; pts.append((TH - rt + rt * math.cos(th), 1 - rs + rs * math.sin(th)))
            else: pts.append((TH, (1 - rs) * (1 - (a - 0.5) / 0.5)))
        return pts + [(t, -s) for t, s in pts[-2:0:-1]]

    def c2_at(self, na, ns):
        """C2 at a level's grid: the full loop read at the same place of each of its four runs (one C2 for every level)."""
        na0, ns0 = self.na0, self.ns0; G = self.C2full; N0 = len(G)
        def full_index(i):
            NH = 2 * na + ns; side = 1
            if i > NH: i = 2 * NH - i; side = -1
            if i <= na: f = i / na * na0
            elif i <= na + ns: f = na0 + (i - na) / ns * ns0
            else: f = na0 + ns0 + (i - na - ns) / na * na0
            return f if side > 0 else (N0 - f) % N0
        out = []
        for i in range(2 * (2 * na + ns)):
            f = full_index(i); a = int(math.floor(f)) % N0; b = (a + 1) % N0
            out.append(G[a].lerp(G[b], f - math.floor(f)))
        return out

    # ---------------------------------------------------------------- one level
    def paint(self, level):
        """The author's paint cut along C2, the patch and the glass, one object (slot paint, glass faces in the glass slot)."""
        from mathutils.bvhtree import BVHTree
        from mathutils.kdtree import KDTree
        if level in self.objs: return self.objs[level]
        gb, log, P = self.gb, self.log, self.P
        dens = {"top": 1.0, 0: 1.0, 1: 0.5, 2: 0.3, 3: 0.15}[level]
        na = max(5, int(26 * dens)); ns = max(12, int(100 * dens)); N = 2 * (2 * na + ns); NH = N // 2
        rp = self.ring_param(na, ns); C1 = [self.surf(t, s) for t, s in rp]; C2 = self.c2_at(na, ns)
        bm = bmesh.new(); bm.from_mesh(self.cut_me); bm.verts.ensure_lookup_table()
        order = [bm.verts[i] for i in self.out_i]; iorder = [bm.verts[i] for i in self.in_i]
        PATCH = bm.faces.layers.int.new("seam_patch")
        bvh_body = BVHTree.FromBMesh(bm)
        kd_ch = KDTree(len(order))
        for i, v in enumerate(order): kd_ch.insert(v.co, i)
        kd_ch.balance()
        BIN = []
        for i in range(N):
            n = self.bvh_out.find_nearest(C2[i])[1]
            tg = (C2[(i + 1) % N] - C2[i - 1]).normalized(); b = n.cross(tg).normalized()
            if b.dot(C2[i] - C1[i]) < 0: b = -b
            BIN.append(b)
        CC = [Vector(kd_ch.find(C2[i])[0]) for i in range(N)]
        rings = []
        for dd in (0.012, 0.03):          # the kept skin carried straight on across C2 (its tangent held)
            rr = []
            for i in range(N):
                sp = bvh_body.find_nearest(CC[i] + BIN[i] * dd, 0.05)[0]
                rr.append(CC[i] * 2 - sp if sp is not None else CC[i].copy())
            rings.append(rr)
        K = 7

        def outermost(p):
            q = _axisq(p); d = (p - q).normalized(); h = self.bvh_form.ray_cast(p + d * 0.6, -d, 1.2)
            return h[0].copy() if h[0] is not None else p
        for k in range(3, K):
            a = (k - 2) / (K - 2); a = a * a * (3 - 2 * a)
            rings.append([outermost(rings[1][i].lerp(C1[i], a)) for i in range(N)])
        rings.append([c.copy() for c in C1])
        G = rings
        for it in range(400):
            for k in range(2, len(G) - 1):
                G[k] = [G[k][i] * 0.4 + (G[k - 1][i] + G[k + 1][i]) * 0.2 + (G[k][i - 1] + G[k][(i + 1) % N]) * 0.1 for i in range(N)]
            if it == 9:
                for k in range(2, len(G) - 1): G[k] = [G[k][i].lerp(outermost(G[k][i]), 0.5) for i in range(N)]
        G = [_symm(r) for r in G]
        P_, GL = gb.SLOT["paint"], gb.SLOT["glass"]
        RV = [[bm.verts.new(p) for p in ring] for ring in G]

        def quad(vs, mat):
            f = bm.faces.new(vs); f.material_index = mat; f[PATCH] = 1; return f
        for k in range(len(RV) - 1):
            for i in range(N): quad([RV[k][i], RV[k][(i + 1) % N], RV[k + 1][(i + 1) % N], RV[k + 1][i]], P_)
        _zip(order, RV[0], lambda vs: quad(vs, P_))
        # the inner face, the shell's thickness in, from the inner chain to C1
        def nrm_at(k, i):
            a = G[k][(i + 1) % N] - G[k][i - 1]; b = G[min(k + 1, len(G) - 1)][i] - G[max(k - 1, 0)][i]
            n = a.cross(b).normalized()
            return -n if n.dot(G[k][i] - _axisq(G[k][i])) < 0 else n
        GI = [[bm.verts.new(G[k][i] - nrm_at(k, i) * self.TH) for i in range(N)] for k in range(len(G) - 1)]
        INN = bm.faces.layers.int.new("seam_inner")
        def iquad(vs):
            f = quad(vs, P_); f[INN] = 1
        for k in range(len(GI) - 1):
            for i in range(N): iquad([GI[k][i], GI[k][(i + 1) % N], GI[k + 1][(i + 1) % N], GI[k + 1][i]])
        for i in range(N): iquad([GI[-1][i], GI[-1][(i + 1) % N], RV[-1][(i + 1) % N], RV[-1][i]])
        _zip(iorder, GI[0], iquad)
        # the glass: a Coons grid in parameter space inside C1
        bot = lambda j: (N - na + j) % N; topi = lambda j: NH + na - j
        ridx = lambda side, k: (na + k) if side > 0 else (N - na - k) % N
        A = lambda idx: np.array(rp[idx]); gv = {}
        for k in range(ns + 1):
            for j in range(2 * na + 1):
                if k == 0: gv[k, j] = RV[-1][bot(j)]; continue
                if k == ns: gv[k, j] = RV[-1][topi(j)]; continue
                if j == 0: gv[k, j] = RV[-1][ridx(-1, k)]; continue
                if j == 2 * na: gv[k, j] = RV[-1][ridx(1, k)]; continue
                u_, v_ = j / (2 * na), k / ns
                pp = (1 - v_) * A(bot(j)) + v_ * A(topi(j)) + (1 - u_) * A(ridx(-1, k)) + u_ * A(ridx(1, k)) \
                    - ((1 - u_) * (1 - v_) * A(bot(0)) + u_ * (1 - v_) * A(bot(2 * na)) + (1 - u_) * v_ * A(topi(0)) + u_ * v_ * A(topi(2 * na)))
                gv[k, j] = bm.verts.new(self.surf(pp[0], pp[1]))
        for k in range(ns):
            for j in range(2 * na): quad([gv[k, j], gv[k, j + 1], gv[k + 1, j + 1], gv[k + 1, j]], GL)
        # faces outward (inner face inward), the skin's own winding kept
        bm.normal_update()
        for f in bm.faces:
            if not f[PATCH]: continue
            c = f.calc_center_median(); want = not f[INN]
            if (f.normal.dot(c - _axisq(c)) > 0) != want: f.normal_flip()
        bm.normal_update()
        # relax the form over both sides of C2: the outer skin within P["relax"] of C2 together with the outer patch,
        # moved along the surface normal only; held: the band's far edge, C1 and the glass
        self._relax(bm, order, RV, PATCH, INN, C2)
        # the inner patch follows the relaxed outer one
        for k in range(len(GI)):
            for i in range(N): GI[k][i].co = RV[k][i].co - nrm_at_live(RV, k, i, N) * self.TH
        bm.normal_update()
        # the tub hangs 6 mm inside the patch's inner face, from under C1 down to C2, then to the floor
        self.tubrings = getattr(self, "tubrings", {})
        self.tubrings[level] = [[GI[k][i].co - nrm_at_live(RV, k, i, N) * 0.012 for i in range(N)] for k in (len(GI) - 1, len(GI) // 2, 0)]
        # marks for the checks after simplifying: C2 and C1 vertices, the protected seam
        c2set = set(order) | set(iorder); c1set = set(RV[-1])
        patchv = set(v for f in bm.faces if f[PATCH] for v in f.verts)
        ns_c2 = sum(1 for v in c2set if not (any(f[PATCH] for f in v.link_faces) and any(not f[PATCH] for f in v.link_faces)))
        ns_c1 = sum(1 for v in c1set if not (any(f.material_index == GL for f in v.link_faces) and any(f.material_index == P_ for f in v.link_faces)))
        cs = _components(bm)
        log("CHECK (b) LOD %s before simplifying: patch to skin, vertices on C2 not shared = %d of %d; glass to paint, vertices on C1 not shared = %d of %d; pieces %d"
            % (level, ns_c2, len(c2set), ns_c1, len(c1set), len(cs)))
        if level in (2, 3):      # far levels: the shell's back face and the patch's inner face are not seen
            so_ = bm.faces.layers.int.get("seam_out")
            drop = [f for f in bm.faces if (f[INN]) or (so_ is not None and not f[PATCH] and f[so_] == 0)]
            bmesh.ops.delete(bm, geom=drop, context="FACES")
            gone = set(v for v in bm.verts if not v.link_faces)
            bmesh.ops.delete(bm, geom=list(gone), context="VERTS")
            c2set = {v for v in c2set if v.is_valid}; c1set = {v for v in c1set if v.is_valid}; patchv = {v for v in patchv if v.is_valid}
            log("seam LOD %s: %d faces of the shell's back face and the patch's inner face left out" % (level, len(drop)))
        loop_n = self._normals(bm, PATCH, INN, C2)
        SRC_ = bm.faces.layers.int.new("seam_src")
        for f in bm.faces: f[SRC_] = 1
        gb.corner_uv(bm)
        me = bpy.data.meshes.new("seam_paint_%s" % level)
        vidx = {v: i for i, v in enumerate(bm.verts)}
        kc2 = [vidx[v] for v in c2set]; kc1 = [vidx[v] for v in c1set]; kp = [vidx[v] for v in patchv]
        bm.to_mesh(me); bm.free()
        o = bpy.data.objects.new("seam_paint_%s" % level, me)
        for m in gb.MATS: me.materials.append(m)
        gb.link(o)
        for nm, ids in (("seam_c2", kc2), ("seam_c1", kc1)):
            vg = o.vertex_groups.new(name=nm); vg.add(ids, 1.0, "REPLACE")
        if level in (2, 3):       # far levels: only the glass and C1 are held, so the glass stays smooth and whole
            bmg_ = bmesh.new(); bmg_.from_mesh(me)
            kp = [v.index for v in bmg_.verts if any(f.material_index == GL for f in v.link_faces)]; bmg_.free()
        vg = o.vertex_groups.new(name="seam_keep"); vg.add(list(range(len(me.vertices))), 1.0, "REPLACE"); vg.add(kp, 0.0, "REPLACE")
        gb.shade(o, self.C.get("crease_deg", 38)); o.hide_render = True
        if loop_n is not None and len(loop_n) == len(me.loops):
            if "sharp_edge" in me.attributes: me.attributes.remove(me.attributes["sharp_edge"])
            me.normals_split_custom_set(loop_n)
        self.objs[level] = o; self.c1[level] = C1; self.rp = rp
        return o

    def _normals(self, bm, PATCH, INN, C2):
        """Shading normals per corner: on the paint near C2 the uncut author's skin's smooth normal, blended into the
        patch's own smooth normal over 6 cm inside C2 (and kept on the skin outside it); the glass and the inner face
        their own smooth normals. In the order of the mesh's corners after to_mesh."""
        from mathutils.interpolate import poly_3d_calc
        from mathutils.kdtree import KDTree
        GL = self.gb.SLOT["glass"]
        dC = _resample_closed(C2, len(C2) * 4); kd = KDTree(len(dC))
        for i, p in enumerate(dC): kd.insert(p, i)
        kd.balance()
        grp = lambda f: 2 if f.material_index == GL else (1 if f[INN] else 0)
        acc = {}
        for f in bm.faces:
            g = grp(f); n = f.normal * f.calc_area()
            for v in f.verts: acc[(v, g)] = acc.get((v, g), Vector()) + n
        def skin_n(p):
            h = self.bvh_ref.find_nearest(p, 0.03)
            if h[0] is None: return None
            f = self.ref.faces[h[2]]; w = poly_3d_calc([v.co for v in f.verts], h[0])
            n = sum((v.normal * wi for v, wi in zip(f.verts, w)), Vector())
            if n.length < 1e-6: return None
            n.normalize()
            return n if n.dot(p - _axisq(p)) > 0 else -n
        cache = {}; out = []
        for f in bm.faces:
            g = grp(f)
            for l in f.loops:
                v = l.vert; own = acc[(v, g)].normalized() if acc[(v, g)].length > 1e-9 else f.normal.copy()
                if g == 0:
                    if v not in cache:
                        d = kd.find(v.co)[2]; is_patch = any(ff[PATCH] for ff in v.link_faces)
                        a = 0.0 if not is_patch else min(1.0, d / 0.06)
                        a = a * a * (3 - 2 * a)
                        sn = skin_n(v.co) if (a < 1.0 and d < 0.08) else None
                        if sn is not None and abs(sn.dot(own)) < 0.6: sn = None       # the shell's other face, not this one
                        cache[v] = own if sn is None else sn.lerp(own if own.dot(sn) > 0 else -own, a).normalized()
                    n = cache[v]
                    if n.dot(f.normal) < 0: n = -n
                else:
                    n = own
                out.append(tuple(n))
        return out

    def _relax(self, bm, order, RV, PATCH, INN, C2):
        from mathutils.kdtree import KDTree
        R_ = self.P["relax"]
        kd = KDTree(len(C2) * 4)
        dC = _resample_closed(C2, len(C2) * 4)
        for i, p in enumerate(dC): kd.insert(p, i)
        kd.balance()
        chain = set(order)
        # the outer face of the skin near C2: reached from the chain over skin faces not under the outer face
        outer_v = set(); st = list(chain); seen = set(chain)
        while st:
            v = st.pop(); outer_v.add(v)
            for e in v.link_edges:
                w = e.other_vert(v)
                if w in seen: continue
                if any(f[PATCH] for f in e.link_faces): continue
                if kd.find(w.co)[2] > R_ + 0.02: continue
                if self.bvh_sk.ray_cast(w.co + _nrm_out(w) * 0.0015, _nrm_out(w), 0.02)[0] is not None: continue
                seen.add(w); st.append(w)
        free = set()
        for v in outer_v:
            if kd.find(v.co)[2] < R_: free.add(v)
        for ring in RV[:-1]: free.update(ring)
        for f in bm.faces:
            if f[PATCH] and not f[INN] and f.material_index != self.gb.SLOT["glass"]:
                free.update(v for v in f.verts if v not in set(RV[-1]))
        free = [v for v in free]
        idx = {v: i for i, v in enumerate(free)}
        nbr = []
        for v in free:
            ns_ = [e.other_vert(v) for e in v.link_edges if e.link_faces and not all(f[INN] for f in e.link_faces)]
            nbr.append(ns_)
        start = {v: v.co.copy() for v in free}
        bm.normal_update()
        nrm = {v: _nrm_out(v) for v in free}
        patch_v = set(v for f in bm.faces if f[PATCH] for v in f.verts)
        wt = {}
        for v in free:      # full on the patch and at C2, fading to nothing at the band's far edge
            a = 1.0 if v in patch_v else max(0.0, 1 - kd.find(v.co)[2] / R_)
            wt[v] = a * a * (3 - 2 * a)
        for it in range(int(self.P.get("relax_it", 24))):
            lam = 0.5 if it % 2 == 0 else -0.53
            new = {}
            for v, ns_ in zip(free, nbr):
                if not ns_: continue
                c = sum((w.co for w in ns_), Vector()) / len(ns_)
                d = (c - v.co).dot(nrm[v])
                new[v] = v.co + nrm[v] * (d * lam * wt[v])
            for v, p in new.items(): v.co = p
        # the inner face of the skin under the band follows its nearest outer vertex
        kdo = KDTree(len(free))
        for i, v in enumerate(free): kdo.insert(start[v], i)
        kdo.balance()
        moved = 0; worst = 0.0
        for v in bm.verts:
            if v in idx or any(f[PATCH] for f in v.link_faces): continue
            q, i, d = kdo.find(v.co)
            if q is not None and d < 0.02:
                dv = free[i].co - start[free[i]]
                if dv.length > 1e-6: v.co = v.co + dv; moved += 1
        for v in free: worst = max(worst, (v.co - start[v]).length)
        self.log("seam: relaxed %d vertices over both sides of C2 (skin within %.0f cm and the patch), largest move %.1f mm; %d of the inner face followed"
                 % (len(free), R_ * 100, worst * 1000, moved))

    # ---------------------------------------------------------------- what goes on it
    def gasket(self, level, width=0.014):
        """One gloss black round gasket centred on C1 (sunk half into glass and paint)."""
        gb = self.gb; C1 = _smooth_closed(self.c1[level], 0); n = len(C1); ns = {"top": 10, 0: 8, 1: 6, 2: 4, 3: 3}[level]
        bm = bmesh.new(); rings = []
        for i in range(n):
            tg = (C1[(i + 1) % n] - C1[i - 1]).normalized()
            a_ = tg.cross(Vector((0, 0, 1)))
            if a_.length < 1e-3: a_ = tg.cross(Vector((1, 0, 0)))
            a_.normalize(); b_ = tg.cross(a_).normalized()
            rings.append([bm.verts.new(C1[i] + (a_ * math.cos(2 * math.pi * j / ns) + b_ * math.sin(2 * math.pi * j / ns)) * width / 2) for j in range(ns)])
        for i in range(n):
            for j in range(ns):
                f = bm.faces.new([rings[i][j], rings[i][(j + 1) % ns], rings[(i + 1) % n][(j + 1) % ns], rings[(i + 1) % n][j]]); f.material_index = gb.SLOT["gloss_black"]
                f.normal_update()
                if f.normal.dot(f.calc_center_median() - (C1[i] + C1[(i + 1) % n]) / 2) < 0: f.normal_flip()     # away from the centre line
        gb.corner_uv(bm)
        o = gb.new_obj("gasket", bm); o.data.shade_smooth()
        return o

    def bars(self, level):
        """The cross bar and the two diagonal A pillars as they were: body colour with a thin gloss black edge."""
        gb, cp, C = self.gb, self.cp, self.C
        bm = bmesh.new()
        def band(path, width, lift, slot):
            pts = [cp.surface(t, u, sd, lift) for t, u, sd in path]; rows = []
            for k, (t, u, sd) in enumerate(path):
                a = pts[max(0, k - 1)]; b = pts[min(len(pts) - 1, k + 1)]
                tan = (b - a).normalized(); nrm = (cp.surface(t, u, sd, 0.01) - cp.surface(t, u, sd)).normalized()
                off = tan.cross(nrm).normalized() * (width / 2); rows.append([pts[k] - off, pts[k] + off])
            _grid(bm, rows, slot, len(rows), 2)
        m = {"top": 24, 0: 18, 1: 10, 2: 6, 3: 4}[level]; tb = C["bar_t"]
        bars = [[(tb, 1 - j / m, 1) for j in range(m + 1)] + [(tb, j / m, -1) for j in range(1, m + 1)]]
        for sd in (1, -1):
            (t0, u0), (t1, u1) = C["pillar"]
            bars.append([(t0 + (t1 - t0) * j / m, u0 + (u1 - u0) * j / m, sd) for j in range(m + 1)])
        wd = C.get("bar_w", 0.042)
        for path in bars:
            if level != 3: band(path, wd + 0.012, 0.0015, gb.SLOT["gloss_black"])
            band(path, wd, 0.004, gb.SLOT["paint"])
        gb.corner_uv(bm)
        for f in bm.faces:
            f.normal_update(); c = f.calc_center_median()
            if f.normal.dot(Vector((c.x, 0, 0.6))) < 0: f.normal_flip()
        o = gb.new_obj("canopy_bars", bm); o.data.shade_smooth()
        return o

    def tub(self, level):
        """The cockpit tub: its rim just under C1 from inside (below the glass), walls down to the floor, closed all
        round; its end under the hump is the closed bulkhead behind the seat."""
        gb, C = self.gb, self.C; C1 = self.c1[level]; rp = self.rp; n = len(C1); K = 4
        bm = bmesh.new(); src_rows = self.tubrings[level]
        lowest = src_rows[-1]; floor = []
        for i in range(n):
            t, s = rp[i]; q = lowest[i]
            zf = min(C.get("floor", 0.64) + C.get("floor_rise", 0.25) * (1 - t) ** 3, q.z - 0.05)
            floor.append(Vector((q.x * C.get("tub_in", 0.75), q.y, zf)))
        rows = [[bm.verts.new(q) for q in r] for r in src_rows + [floor]]; K = len(rows) - 1
        for k in range(K):
            for i in range(n):
                f = bm.faces.new([rows[k][i], rows[k][(i + 1) % n], rows[k + 1][(i + 1) % n], rows[k + 1][i]]); f.material_index = gb.SLOT["interior"]
        fl = rows[-1]; NH = n // 2
        for i in range(NH):           # the floor: strips across between the two sides
            a, b = fl[i], fl[(i + 1) % n]; c, d = fl[(n - i - 1) % n], fl[(n - i) % n]
            vs = [a, b, c, d] if i else [a, b, c]
            vs = list(dict.fromkeys(vs))
            if len(vs) >= 3:
                try: f = bm.faces.new(vs); f.material_index = gb.SLOT["interior"]
                except ValueError: pass
        for f in bm.faces:           # every face toward the cockpit's middle
            f.normal_update(); c = f.calc_center_median()
            if f.normal.dot(Vector((0, c.y, 1.0)) - c) < 0: f.normal_flip()
        gb.corner_uv(bm)
        o = gb.new_obj("cabin_tub", bm); o.data.shade_smooth()
        return o


def _relax_region(bm, reg, log):
    """Smooths a fold out of the author's skin inside a box (both faces of the shell, each within itself), the move
    fading to nothing at the box's edge; symmetric about x = 0. reg: {"x": half width, "z": (lo, hi), "y": (lo, hi),
    "facing": (0, -1, 0), "it": iterations}."""
    hx = reg["x"]; z0, z1 = reg["z"]; y0, y1 = reg["y"]; fd = Vector(reg.get("facing", (0, -1, 0)))
    def w(v):
        p = v.co
        if abs(p.x) > hx or not (z0 < p.z < z1) or not (y0 < p.y < y1): return 0.0
        d = min(hx - abs(p.x), p.z - z0, z1 - p.z) / reg.get("fade", 0.03)
        return min(1.0, d)
    sets = []
    if "path" in reg:         # a fold along a path (x, z) on the front, both sides: every vertex within reg["r"] of it
        from mathutils.geometry import intersect_point_line
        pts = [Vector((x, 0, z)) for x, z in reg["path"]]; pts = pts + [Vector((-p.x, 0, p.z)) for p in pts]
        segs = [(pts[i], pts[i + 1]) for i in range(len(reg["path"]) - 1)] + [(pts[len(reg["path"]) + i], pts[len(reg["path"]) + i + 1]) for i in range(len(reg["path"]) - 1)]
        def dpath(p):
            q = Vector((p.x, 0, p.z)); best = 9.0
            for a, b in segs:
                c, t = intersect_point_line(q, a, b); c = a if t < 0 else (b if t > 1 else c); best = min(best, (q - c).length)
            return best
        r_ = reg["r"]
        def w(v):
            if not (y0 < v.co.y < y1): return 0.0
            d = dpath(v.co); return 0.0 if d > r_ else min(1.0, (r_ - d) / reg.get("fade", 0.01))
        sets.append(set(v for v in bm.verts if w(v) > 0))
    else:
        for sgn in (1, -1):
            vs = [v for v in bm.verts if w(v) > 0 and v.normal.dot(fd) * sgn > 0.3]
            sets.append(set(vs))
    start = {}; moved = 0
    for S in sets:
        ws = {v: w(v) for v in S}
        for v in S: start[v] = v.co.copy()
        nr = {v: v.normal.copy() for v in S}; cap = reg.get("max", 0.015)
        for it in range(int(reg.get("it", 40))):
            lam = 0.5 if it % 2 == 0 else -0.53
            new = {}
            for v in S:          # along the surface normal only (Taubin pairs: the form does not shrink)
                nb = [e.other_vert(v) for e in v.link_edges]
                if not nb: continue
                c = sum((u.co for u in nb), Vector()) / len(nb)
                q = (v.co.lerp(c, 0.5 * ws[v]) if "path" in reg else v.co + nr[v] * ((c - v.co).dot(nr[v]) * lam * ws[v]))
                d = q - start[v]
                new[v] = start[v] + d * min(1.0, cap / max(d.length, 1e-9))
            for v, p in new.items(): v.co = p
        # both sides alike: each vertex takes the mean of its own move and its mirror's
    kd_m = None
    from mathutils.kdtree import KDTree
    allv = [v for S in sets for v in S]
    if allv:
        kd_m = KDTree(len(allv))
        for i, v in enumerate(allv): kd_m.insert(Vector((-start[v].x, start[v].y, start[v].z)), i)
        kd_m.balance()
        dv = {v: v.co - start[v] for v in allv}
        for v in allv:
            q, i, d = kd_m.find(start[v])
            if d < 0.004:
                m = dv[allv[i]]; v.co = start[v] + (dv[v] + Vector((-m.x, m.y, m.z))) / 2
        moved = max((v.co - start[v]).length for v in allv)
    bm.normal_update()
    log("seam: the author's skin relaxed in %s: %d vertices (both faces of the shell), largest move %.1f mm" % (reg.get("name", "a box"), len(allv), moved * 1000))


def nrm_at_live(RV, k, i, N):
    a = RV[k][(i + 1) % N].co - RV[k][i - 1].co; b = RV[min(k + 1, len(RV) - 1)][i].co - RV[max(k - 1, 0)][i].co
    n = a.cross(b).normalized(); p = RV[k][i].co
    return -n if n.dot(p - _axisq(p)) < 0 else n


def _nrm_out(v):
    n = v.normal.copy()
    if n.length < 1e-6: n = v.co - _axisq(v.co)
    n.normalize()
    return -n if n.dot(v.co - _axisq(v.co)) < 0 else n


def _axisq(p):
    return Vector((0, min(max(p.y, -1.6), 0.25), 0.9))


def _smooth_closed(G, it, lam=0.5):
    G = [g.copy() for g in G]; n = len(G)
    for _ in range(it):
        G = [G[i] * (1 - lam) + (G[i - 1] + G[(i + 1) % n]) * (lam / 2) for i in range(n)]
    return G


def _resample_closed(G, n):
    L = [0.0]
    for a, b in zip(G, G[1:] + G[:1]): L.append(L[-1] + (b - a).length)
    out = []
    for k in range(n):
        d = L[-1] * k / n; j = max(0, min(len(G) - 1, int(np.searchsorted(L, d, side="right") - 1)))
        a, b = G[j], G[(j + 1) % len(G)]; out.append(a.lerp(b, (d - L[j]) / max(L[j + 1] - L[j], 1e-9)))
    return out


def _symm(G):
    n = len(G); H = [g.copy() for g in G]
    for i in range(n):
        j = (n - i) % n; a, b = G[i], G[j]
        H[i] = Vector(((a.x - b.x) / 2, (a.y + b.y) / 2, (a.z + b.z) / 2))
    H[0].x = 0; H[n // 2].x = 0
    return H


def _in_plan(poly, x, y):
    xs, ys = poly[:, 0], poly[:, 1]; xj, yj = np.roll(xs, 1), np.roll(ys, 1)
    c = ((ys > y) != (yj > y)) & (x < (xj - xs) * (y - ys) / (yj - ys + 1e-12) + xs)
    return bool(np.count_nonzero(c) % 2)


def _components(bm):
    left = set(bm.faces); out = []
    while left:
        f0 = left.pop(); isl = [f0]; st = [f0]
        while st:
            for e in st.pop().edges:
                for g in e.link_faces:
                    if g in left: left.remove(g); st.append(g); isl.append(g)
        out.append(isl)
    return sorted(out, key=len, reverse=True)


def _edge_chains(edges):
    adj = {}
    for e in edges:
        for v in e.verts: adj.setdefault(v, []).append(e)
    seen = set(); out = []
    for e in edges:
        if e in seen: continue
        comp = []; st = [e]; seen.add(e)
        while st:
            x = st.pop(); comp.append(x)
            for v in x.verts:
                for y in adj[v]:
                    if y not in seen: seen.add(y); st.append(y)
        out.append(comp)
    return out


def _walk(VS, ref):
    """The chain's vertices in order along its border edges, from the one nearest ref, toward +x first."""
    VS = set(VS); adj = {v: [e.other_vert(v) for e in v.link_edges if e.is_boundary and e.other_vert(v) in VS] for v in VS}
    start = min(VS, key=lambda v: (v.co - ref).length)
    if not adj[start]: return list(VS), False
    nxt = max(adj[start], key=lambda v: v.co.x)
    out = [start, nxt]; seen = {start, nxt}
    while True:
        cand = [w for w in adj[out[-1]] if w not in seen]
        if not cand: break
        out.append(cand[0]); seen.add(cand[0])
    return out, len(out) == len(VS) and start in adj[out[-1]]


def _zip(chain, ring, face):
    """Triangles between a chain of M vertices and a ring of N, both closed, same start and direction, by arc length."""
    def arclen(ps):
        L = [0.0]
        for a, b in zip(ps, ps[1:] + ps[:1]): L.append(L[-1] + (b - a).length)
        return [x / L[-1] for x in L]
    M, N = len(chain), len(ring)
    La = arclen([v.co for v in chain]); Lb = arclen([v.co for v in ring])
    i = j = 0
    while i < M or j < N:
        a0, b0 = chain[i % M], ring[j % N]
        if j >= N or (i < M and La[i + 1] < Lb[j + 1]): face([a0, chain[(i + 1) % M], b0]); i += 1
        else: face([a0, ring[(j + 1) % N], b0]); j += 1


def seam_check(o, level, gasket_pts, log, GL):
    """After simplifying: C2 and C1 still shared, the gasket on C1, the paint and glass in one piece."""
    me = o.data; gi = {vg.name: vg.index for vg in o.vertex_groups}
    if "seam_c2" not in gi: return
    bm = bmesh.new(); bm.from_mesh(me); dl = bm.verts.layers.deform.active
    pa = bm.faces.layers.int.get("seam_patch")
    if dl is None or pa is None: bm.free(); return
    w = lambda v, k: v[dl][gi[k]] if gi[k] in v[dl] else 0.0
    c2 = [v for v in bm.verts if w(v, "seam_c2") > 0.5]
    c1 = [v for v in bm.verts if w(v, "seam_c1") > 0.5]
    nc2 = sum(1 for v in c2 if not (any(f[pa] for f in v.link_faces) and any(not f[pa] for f in v.link_faces)))
    nc1 = sum(1 for v in c1 if not (any(f.material_index == GL for f in v.link_faces) and any(f.material_index != GL for f in v.link_faces)))
    worst = 0.0
    if c1 and gasket_pts:
        from mathutils.kdtree import KDTree
        kd = KDTree(len(c1))
        for i, v in enumerate(c1): kd.insert(v.co, i)
        kd.balance()
        for p in gasket_pts: worst = max(worst, kd.find(p)[2])
    sl = bm.faces.layers.int.get("seam_src")
    if sl is not None:
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if not f[sl]], context="FACES")
    pieces = len(_components(bm)); opn = sum(1 for e in bm.edges if e.is_boundary)
    bm.free()
    log("CHECK LOD %s after simplifying: (b) vertices on C2 not shared = %d of %d, on C1 not shared = %d of %d; (c) gasket to C1 largest %.1f mm; "
        "(d) paint and glass pieces = %d; open edges %d" % (level, nc2, len(c2), nc1, len(c1), worst * 1000, pieces, opn))


def ray_check(objs, log, n=200):
    """Holes in the closed body: rays from n points round the car (a sphere of 6 m) to points on the car's middle line
    inside the hull; glass counts as solid. A ray that reaches its inside point without crossing a surface is a hole."""
    from mathutils.bvhtree import BVHTree
    bm = bmesh.new()
    for o in objs:
        t_ = o.data.copy(); t_.transform(o.matrix_world); bm.from_mesh(t_); bpy.data.meshes.remove(t_)
    bvh = BVHTree.FromBMesh(bm)
    zs = [v.co.z for v in bm.verts]; ys = [v.co.y for v in bm.verts]; bm.free()
    zmid = (min(zs) + max(zs)) / 2 + 0.05; y0, y1 = min(ys) * 0.6, max(ys) * 0.6
    leaks = []
    for i in range(n):
        z = 1 - (i + 0.5) / n * 1.6; a = i * 2.399963; r = math.sqrt(max(0, 1 - z * z))
        o = Vector((r * math.cos(a) * 6, r * math.sin(a) * 6, 0.9 + z * 4))
        p = Vector((0, y0 + (y1 - y0) * ((i * 0.618) % 1), zmid))
        d = p - o
        if bvh.ray_cast(o, d.normalized(), d.length)[0] is None: leaks.append(tuple(round(q, 2) for q in o))
    log("hover: ray check: %d of %d rays from outside reach the inside without crossing a surface %s" % (len(leaks), n, leaks[:6]))
    return len(leaks)


def _finish(bm, uv, idx, recalc=True):
    if recalc:     # only our own closed solids; the author's faces keep the way they were drawn
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    cap = idx["badge_cap"]
    xs = [v.co for f in bm.faces if f.material_index == cap for v in f.verts]
    if xs:
        x0, x1 = min(p.x for p in xs), max(p.x for p in xs); y0, y1 = min(p.y for p in xs), max(p.y for p in xs)
    for f in bm.faces:
        for l in f.loops:
            if f.material_index == cap:
                # seen from above, u to the right with the nose ahead (model -y is the nose; x left)
                l[uv].uv = ((x1 - l.vert.co.x) / max(x1 - x0, 1e-6), (y1 - l.vert.co.y) / max(y1 - y0, 1e-6))
            else:
                l[uv].uv = (0.995, 0.995)


# ---------------------------------------------------------------- the hook
def hook(g):
    R, gb, wheels, dims, log = g["R"], g["gb"], g["wheels"], g["dims"], g["log"]
    extra = {}
    for s in EXTRA_SLOTS:
        extra[s] = bpy.data.materials.get(s) or gb.gc.new_mat(s, (0.35, 0.9, 1.0) if s == "hover_glow" else (0.96, 0.95, 0.93), metallic=0.0, roughness=0.4)
    idx = dict(gb.SLOT); base = len(gb.MATS)
    for i, s in enumerate(EXTRA_SLOTS): idx[s] = base + i
    P = dict(getattr(R, "PAD", {}))
    T = g["T"]
    # the author's pads in car space: one object per pad, its face centre at the origin, simplified once to a working size
    masters = {}
    for pn, lst in _AUTHOR.items():
        bm = bmesh.new()
        for b0, sl in lst:
            b2 = b0.copy(); b2.transform(T)
            for f in b2.faces: f.material_index = idx[sl]
            t = bpy.data.meshes.new("t"); b2.to_mesh(t); b2.free(); bm.from_mesh(t); bpy.data.meshes.remove(t)
        bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=2e-5)
        xs = [v.co.x for v in bm.verts]; ys = [v.co.y for v in bm.verts]; zs = [v.co.z for v in bm.verts]
        c = Vector(((min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2, min(zs)))
        sc = P.get("author_scale", 1.0)
        bm.transform(Matrix.Scale(sc, 4) @ Matrix.Translation(-c))
        o = gb.new_obj("master_" + pn, bm)
        for s_ in EXTRA_SLOTS: o.data.materials.append(extra[s_])
        n0 = len(o.data.polygons)
        if n0 > P.get("author_master", 16000): _dec_plain(gb, o, P.get("author_master", 16000))
        o.hide_render = True; masters[pn] = o
        # far levels draw a modelled ring of the same size (the author's many small parts cannot be simplified further)
        P.setdefault("ro", (max(xs) - min(xs)) * sc / 2); P.setdefault("ri", P["ro"] * 0.55); P.setdefault("h", (max(zs) - min(zs)) * sc)
        log("hover: author pad %s from %d faces, %d kept, %.3f m across, %.3f m tall" % (pn, n0, len(o.data.polygons), (max(xs) - min(xs)) * sc, (max(zs) - min(zs)) * sc))
    w0 = {pn: wheels[WHEEL_OF[pn]] for pn in NAMES}
    cp = None; seam = None
    if hasattr(R, "CANOPY"):
        from mathutils.bvhtree import BVHTree
        bmg = bmesh.new()
        for b0 in _CANOPY_SRC:
            b2 = b0.copy(); b2.transform(T); t_ = bpy.data.meshes.new("t"); b2.to_mesh(t_); b2.free(); bmg.from_mesh(t_); bpy.data.meshes.remove(t_)
        cp = Canopy(R.CANOPY, BVHTree.FromBMesh(bmg), g["bvh_all"], log); cp.body = None
        if R.CANOPY.get("seam"):      # the loop first seam (class Seam): one cut for every level, the patch per level
            sk = bmesh.new()
            for b0 in _SKIN_SRC:
                b2 = b0.copy(); b2.transform(T); t_ = bpy.data.meshes.new("t"); b2.to_mesh(t_); b2.free(); sk.from_mesh(t_); bpy.data.meshes.remove(t_)
            seam = Seam(gb, cp, sk, bmg, log, R.CANOPY)
        bmg.free()
        cut_slots = R.CANOPY.get("cut_slots", ("paint",))
    for sl_, lo_, hi_ in getattr(R, "FILL_BOXES", ()):      # holes the visibility step cut in a panel: closed again
        if sl_ in g["src"]: fill_box(g["src"][sl_], lo_, hi_, log)
    if hasattr(R, "FLATTEN") and "paint" in g["src"]:
        flatten_spots(g["src"]["paint"], R.FLATTEN, log)
    if seam is not None:
        pass
    elif cp is not None:

        def cut(test, why):  # noqa
            for sl in cut_slots:
                o = g["src"].get(sl)
                if o is None: continue
                b2 = bmesh.new(); b2.from_mesh(o.data)
                dead = [f for f in b2.faces if test(f)]
                bmesh.ops.delete(b2, geom=dead, context="FACES")
                left = set(b2.faces); crumbs = []
                while left:
                    st = [left.pop()]; isl = [st[0]]
                    while st:
                        for e in st.pop().edges:
                            for f in e.link_faces:
                                if f in left: left.remove(f); st.append(f); isl.append(f)
                    if sum(f.calc_area() for f in isl) < R.CANOPY.get("crumb_m2", 0.004): crumbs += isl
                bmesh.ops.delete(b2, geom=crumbs, context="FACES")
                b2.to_mesh(o.data); b2.free()
                log("canopy: %s: %d faces of %s cut away, %d in scraps" % (why, len(dead), sl, len(crumbs)))
        # the old shell above the belt anywhere inside the glasshouse (and up to 6 cm outside it: old pillars), both sides
        cut(lambda f: cp.inside(f.calc_center_median(), R.CANOPY.get("cut_margin", 0.004)), "under the glass")
        bmb = bmesh.new()
        for sl in cut_slots:
            if sl in g["src"]: bmb.from_mesh(g["src"][sl].data)
        cp.fit_end(BVHTree.FromBMesh(bmb), log); bmb.free()
        cut(lambda f: any(cp.inside(v.co, -0.01, 0.06) for v in f.verts) and min(v.co.z for v in f.verts) > float(cp.sec(f.calc_center_median().y)[1]) + 0.01, "old skin inside the loft")
        bmb = bmesh.new()
        for sl in cut_slots:
            if sl in g["src"]: bmb.from_mesh(g["src"][sl].data)
        cp.body = BVHTree.FromBMesh(bmb); bmb.free()
    if hasattr(R, "BELLY"):     # the old underside just below the belly goes: the belly is the underside there
        for (c_, sz, _, _) in R.BELLY:
            o = g["src"].get("paint")
            if o is None: continue
            b2 = bmesh.new(); b2.from_mesh(o.data)
            dead = [f for f in b2.faces if f.normal.z < -0.3 and abs(f.calc_center_median().x - c_[0]) < sz[0] / 2 - 0.06
                    and abs(f.calc_center_median().y - c_[1]) < sz[1] / 2 - 0.06 and f.calc_center_median().z < c_[2] - sz[2] / 2 + 0.03]
            bmesh.ops.delete(b2, geom=dead, context="FACES"); b2.to_mesh(o.data); b2.free()
            log("belly: %d faces of the old underside under it dropped" % len(dead))
    # the collapse decimator can place a vertex far off the skin (a spike); every simplified vertex more than
    # 2 cm from the source is put back on the nearest point of the source
    _dec, bvh = gb.decimate, g["bvh_all"]

    def decimate(o, target, keep_mirrors=False):
        vg = o.vertex_groups.get("seam_keep")
        lvl_ = o.name.split("_")[1] if o.name.startswith("body_") else ""
        hold = getattr(R, "DEC_HOLD", None)
        if vg is None and hold and o.name.endswith("_paint") and lvl_ in hold.get("levels", ("top", "0")):
            # the recipe's boxes simplify last (shallow ripples the collapse would turn into teeth)
            co_ = vco_(o.data); w_ = np.ones(len(co_))
            for lo_, hi_ in hold["boxes"]:
                inside = np.all((co_ >= np.array(lo_)) & (co_ <= np.array(hi_)), 1)
                w_[inside] = hold.get("weight", 0.0)
            vg = o.vertex_groups.new(name="seam_keep")
            for wv in np.unique(w_): vg.add(np.flatnonzero(w_ == wv).tolist(), float(wv), "REPLACE")
            log("%s: %d vertices held by DEC_HOLD (weight %.2f)" % (o.name, int((w_ < 1).sum()), hold.get("weight", 0.0)))
        zmin0 = float(vco_(o.data)[:, 2].min()) if len(o.data.vertices) else 0.0
        if vg is not None and lvl_ in ("top", "0", "1", "2", "3") and gb.tri_count([o]) > target:
            m = o.modifiers.new("dec", "DECIMATE"); m.decimate_type = "COLLAPSE"; m.ratio = target / gb.tri_count([o])
            m.use_collapse_triangulate = True; m.vertex_group = "seam_keep"; m.vertex_group_factor = 1000.0
            gb.apply_mods(o); r = None
        else:
            r = _dec(o, target, keep_mirrors)
        moved = 0
        if not o.name.startswith("body_"):     # the cabin is not part of the source tree
            return r
        vg = o.vertex_groups.get("seam_keep")
        for v in o.data.vertices:
            if vg is not None and any(gg.group == vg.index and gg.weight < 0.5 for gg in v.groups): continue
            h = bvh.find_nearest(v.co, 1.0)
            if h[0] is None or (h[0] - v.co).length > 0.02:
                if h[0] is not None: v.co = h[0]
                moved += 1
        if moved: log("hover: %d vertices of %s put back on the skin" % (moved, o.name))
        low = 0
        for v in o.data.vertices:      # the collapse never takes a part below its own lowest point (the pads stay lowest)
            if v.co.z < zmin0 - 0.001:
                h = bvh.find_nearest(v.co, 0.1)
                v.co = h[0] if h[0] is not None and h[0].z >= zmin0 - 0.001 else Vector((v.co.x, v.co.y, zmin0)); low += 1
        if low: log("hover: %d vertices of %s were below its lowest point, put back" % (low, o.name))
        return r
    gb.decimate = decimate
    # at export: panel gaps drawn solid (LOD0 and the top model) and the recipe's smoothed regions (every level)
    _exp = gb.export

    def export(objs, path):
        lvl = "top" if path.endswith("_250k.glb") else int(path[-5])
        for o in objs:
            if o.name != "body": continue
            # nothing of the body below the pad faces (a far level's coarse arm sweep can dip under them)
            co_ = vco_(o.data); lowv = co_[:, 2] < FACE - 1e-4
            if lowv.any():
                co_[lowv, 2] = FACE; o.data.vertices.foreach_set("co", co_.ravel()); o.data.update()
                log("hover: %s level %s: %d vertices below the pad faces raised to them" % (o.name, lvl, int(lowv.sum())))
            if getattr(R, "GAP_STRIP", 0) and lvl in ("top", 0):
                room = int(gb.LEVEL_TARGET[lvl] * (1.04 if lvl == 0 else 1.0)) - gb.tri_count(objs)
                gap_strips(o, R.GAP_STRIP, log, max(0, room // 2), getattr(R, "GAP_SKIP", ()))
            for reg in getattr(R, "SMOOTH_NORMALS", []): smooth_normals(o, reg, log)
        if seam is not None and lvl in (0, 1):
            for o in objs:
                if o.name == "body": seam_check(o, lvl, [p for p in seam.c1.get(lvl, [])], log, gb.SLOT["glass"])
        if lvl == 0: ray_check(objs, log)
        return _exp(objs, path)
    gb.export = export
    pylons = {} if not P.get("pylons", True) or P.get("style") == "open_ring" else {pn: pylon_spot(g["bvh_all"], w0[pn], P, log, pn) for pn in NAMES if pn not in masters}
    log("hover: pylons", {k: v and [round(q, 3) for q in v] for k, v in pylons.items()})
    arms = {pn: arm_spot(g["bvh_all"], w0[pn], P, log, pn) for pn in NAMES if pn not in masters or P.get("arms")} if P.get("style") == "open_ring" or P.get("arms") else {}
    # both sides alike: the right arms mirror the left ones
    for a_, b_ in (("pad_fl", "pad_fr"), ("pad_rl", "pad_rr")):
        if arms.get(a_):
            r_, e_, g_ = arms[a_]
            arms[b_] = (Vector((-r_.x, r_.y, r_.z)), Vector((-e_.x, e_.y, e_.z)), math.pi - g_)
    log("hover: arms", {k: v and [[round(q, 3) for q in v[0]], [round(q, 3) for q in v[1]]] for k, v in arms.items()})

    def make_pads(level):
        out = []
        for pn in NAMES:
            w = w0[pn]
            bm = bmesh.new(); uv = bm.loops.layers.uv.new("UVMap")
            if pn in masters and level in P.get("author_levels", ("top", 0, 1, 2, 3)):
                bm.free()
                o = gb.copy_obj(masters[pn], pn + "_t"); o.hide_render = False
                tgt = P.get("author_tris", {}).get(level)
                if tgt and len(o.data.polygons) > tgt: _dec_plain(gb, o, tgt)
                bm = bmesh.new(); bm.from_mesh(o.data); bpy.data.objects.remove(o, do_unlink=True)
                uv = bm.loops.layers.uv.get("UVMap") or bm.loops.layers.uv.new("UVMap")
                # simplifying moves the outline a little: the face centre goes back on the pivot
                xs = [v.co.x for v in bm.verts]; ys = [v.co.y for v in bm.verts]
                bmesh.ops.translate(bm, verts=bm.verts[:], vec=Vector((-(min(xs) + max(xs)) / 2, -(min(ys) + max(ys)) / 2, -min(v.co.z for v in bm.verts))))
                if level != 3: _cap(bm, idx, P)
                if P.get("emitter"): _emitter(bm, idx, P["emitter"], SEG[level])
            elif P.get("style") == "open_ring":
                P["_cap_angle"] = arms[pn][2] + math.pi if arms.get(pn) else 0.0
                open_ring(bm, level, idx, P)
                py = None
            else:
                ring_pad(bm, level, idx, P)
                py = pylons.get(pn)
                if py:
                    n = {"top": 24, 0: 16, 1: 12, 2: 8, 3: 6}[level]
                    _prism(bm, (py[0], py[1], py[2]), (py[0], py[1], py[3]), P.get("pylon_w", 0.026), P.get("pylon_l", 0.075), n, P.get("pylon_slot", "satin"), idx)
            _finish(bm, uv, idx, pn not in masters or level not in P.get("author_levels", ("top", 0, 1, 2, 3)))
            o = gb.new_obj(pn, bm)
            for s in EXTRA_SLOTS: o.data.materials.append(extra[s])
            o.location = (w["x"], w["y"], FACE)
            out.append(o)
        return out

    def extras(level):
        ex = []
        if level != 3:
            for b in R.BADGES:
                e = gb.spot(g["bvh_all"], b["centre"], b["out"], b["w"], b["h"], b["slot"], lift=0.003, name=b["slot"])
                if e: ex.append(e)
        for L in getattr(R, "LIGHTS", []):
            if level == 3 and (L.get("kind") == "lamps" or not L.get("far", True)): continue
            if L.get("kind") == "strip":
                nn = L.get("n", 28 if level in ("top", 0) else 14 if level in (1, 2) else 6)
                xs = np.linspace(L["x0"], L["x1"], nn)
                e = gb.strip_light(g["bvh_all"], xs, L["z"], L["front"], L["slot"], h=L.get("h", 0.02), proud=L.get("proud", 0.012),
                                   depth=L.get("depth", 0.008), lip=L.get("lip", 0.006), name=L.get("name", "strip"))
                if e is not None and L.get("whole"): _strip_whole(e, g["bvh_all"], L["front"], log)
            else:
                e = gb.lamp_units(g["bvh_all"], L["panels"], level, L["front"], L["r"], L["k"], L["emitter"], L["lens"], L.get("name", "lamps"))
            if e: ex.append(e)
            else: log("hover light missed the skin:", L.get("name"), L.get("slot", L.get("emitter")))
        for pn, a in arms.items():
            if a: ex.append(arm_obj(gb, a[0], a[1], level, P, "arm_" + pn))
        if hasattr(R, "RING"):
            ex.append(tail_ring(gb, level, R.RING, g["bvh_all"]))
        if seam is not None:          # this level's paint (cut skin, patch, glass) goes in as the paint part
            g["src"]["paint"] = seam.paint(level)
            ex += [seam.bars(level), seam.gasket(level), seam.tub(level)]
        elif cp is not None:
            ex.append(canopy_objs(gb, cp, level, log))
        if hasattr(R, "BELLY"):      # a closed belly over the underside's openings, every level
            ex.append(box_obj(gb, R.BELLY, "belly"))
        if hasattr(R, "CABIN_BOXES") and level != 3:
            ex.append(box_obj(gb, R.CABIN_BOXES, "cabin_tub"))
        if _FINS and level != 3:
            ex.append(fins_obj(gb, T, getattr(R, "FIN_BOXES_SLOT", "gloss_black"), g["bvh_all"], R.HULL_Z + 0.01, 0.03, log))
        if _FIELDS:
            ex.append(field_obj(gb, T, getattr(R, "PANEL_FIELDS_SLOT", "gloss_black"), 0.006))
        if hasattr(R, "PANELS"):      # closed panels the recipe places at every level
            ex.append(box_obj(gb, R.PANELS, "panels"))
        if hasattr(R, "FAR_BOXES") and level == 3:      # the few cabin walls that close a see through at LOD3
            ex.append(box_obj(gb, R.FAR_BOXES, "far_boxes"))
        if hasattr(R, "BUBBLE"):
            ex.append(bubble(gb, level, R.BUBBLE))
        if hasattr(R, "extras"):
            ex += [o for o in R.extras(level, g) if o is not None]
        return ex

    # the look file's model_dimensions: LOD0's box runs from the pad faces to the roof, as wide as the pads reach
    reach = P.get("ro", 0.22 if P.get("style") == "open_ring" else 0.23)
    dims[0] = 2 * (P.get("mount", MOUNT)[0] + reach) if getattr(R, "PADS_WIDEST", False) else max(dims[0], 2 * (MOUNT[0] + reach))
    dims[2] = dims[2] - FACE
    log("hover: pads on the mounts at %.3f m, hull from %.3f m, box %s" % (FACE, R.HULL_Z, [round(x, 3) for x in dims]))
    return make_pads, extras


def fill_box(o, lo, hi, log):
    """Every loop of open edges lying wholly inside the box is closed with faces (the panel's own slot)."""
    bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
    inb = lambda p: all(lo[k] <= p[k] <= hi[k] for k in range(3))
    open_e = [e for e in bm.edges if e.is_boundary]; seen = set(); filled = 0
    for e0 in open_e:
        if e0 in seen: continue
        loop = []; st = [e0]
        while st:
            e = st.pop()
            if e in seen: continue
            seen.add(e); loop.append(e)
            for v in e.verts:
                for e2 in v.link_edges:
                    if e2.is_boundary and e2 not in seen: st.append(e2)
        if len(loop) < 3 or not all(inb(v.co) for e in loop for v in e.verts): continue
        r = bmesh.ops.holes_fill(bm, edges=loop, sides=0); t = bmesh.ops.triangulate(bm, faces=r["faces"])["faces"]
        ref = sum((f.normal for e in loop for f in e.link_faces if f not in t), Vector())
        for f in t:
            f.normal_update()
            if f.normal.dot(ref) < 0: f.normal_flip()
        filled += len(t)
    bm.to_mesh(o.data); bm.free(); o.data.update()
    log("fill: %s: %d faces close the holes inside %s..%s" % (o.name, filled, lo, hi))


def flatten_spots(o, spots, log):
    """Where a removed emblem left its outline cut into the paint: the vertices within r of the centre go onto the
    smooth surface fitted (a quadric along the local normal) to the paint in the ring r..1.8 r round it, and the cut
    lines close (vertices closer than 1.5 mm merged)."""
    bm = bmesh.new(); bm.from_mesh(o.data); bm.normal_update()
    for sp in spots:
        c = Vector(sp["centre"]); r = sp["r"]
        ring = [v for v in bm.verts if r < (v.co - c).length < 1.8 * r]
        if len(ring) < 12: log("flatten: too few vertices round", sp); continue
        n = sum((v.normal for v in ring), Vector())
        if "out" in sp and n.dot(Vector(sp["out"])) < 0: n = -n
        n.normalize(); t1 = n.orthogonal().normalized(); t2 = n.cross(t1)
        A = np.array([[1, (v.co - c).dot(t1), (v.co - c).dot(t2), (v.co - c).dot(t1) ** 2, (v.co - c).dot(t1) * (v.co - c).dot(t2), (v.co - c).dot(t2) ** 2] for v in ring])
        b = np.array([(v.co - c).dot(n) for v in ring]); k = np.linalg.lstsq(A, b, rcond=None)[0]
        inner = [v for v in bm.verts if (v.co - c).length <= r]
        for v in inner:
            d = v.co - c; u, w = d.dot(t1), d.dot(t2)
            v.co = c + t1 * u + t2 * w + n * float(k @ np.array([1, u, w, u * u, u * w, w * w]))
        bmesh.ops.remove_doubles(bm, verts=inner, dist=sp.get("merge", 0.0015))
        bmesh.ops.dissolve_degenerate(bm, dist=1e-5, edges=bm.edges[:])
        hole = [e for e in bm.edges if e.is_boundary and (e.verts[0].co - c).length < r]
        if hole: bmesh.ops.holes_fill(bm, edges=hole, sides=0)
        bm.normal_update()
        for f in bm.faces:       # a face folded over inside the spot turns to face out like the fitted surface
            if (f.calc_center_median() - c).length < r and f.normal.dot(n) < 0 and f.calc_area() > 0: f.normal_flip()
        opn = sum(1 for e in bm.edges if e.is_boundary and (e.verts[0].co - c).length < r)
        log("flatten: %s: %d vertices onto the fitted surface, %d open edges left inside" % (sp.get("name", "spot"), len(inner), opn))
    bm.to_mesh(o.data); bm.free(); o.data.update()


def _strip_whole(o, bvh, front, log, clear=0.003):
    """A strip light whose ends the skin bites into (its path is smoothed, the skin curves away faster at the ends):
    each ring of the strip (8 vertices, gen_build.strip_light's profile) moves straight forward until its emitter
    stands `clear` ahead of the skin."""
    me = o.data; ydir = 1.0 if front else -1.0; moved = 0; worst = 0.0
    for r0 in range(0, len(me.vertices) - 7, 8):
        ring = [me.vertices[r0 + k] for k in range(8)]
        need = 0.0
        for v in ring[3:5]:
            h = bvh.ray_cast(Vector((v.co.x, -4.0 * ydir, v.co.z)), Vector((0, ydir, 0)), 8.0)
            if h[0] is None: continue
            # the emitter must be ahead of the skin (front: smaller y)
            need = max(need, (v.co.y - (h[0].y - ydir * clear)) * ydir)
        if need > 0:
            for v in ring: v.co.y -= ydir * need
            moved += 1; worst = max(worst, need)
    me.update()
    log("hover: %s: %d of %d rings moved forward to stand clear of the skin, at most %.1f mm" % (o.name, moved, len(me.vertices) // 8, worst * 1000))


def vco_(me):
    a = np.empty(len(me.vertices) * 3, np.float32); me.vertices.foreach_get("co", a); return a.reshape(-1, 3)


def _dec_plain(gb, o, target):
    m = o.modifiers.new("dec", "DECIMATE"); m.decimate_type = "COLLAPSE"; m.ratio = target / max(1, gb.tri_count([o])); m.use_collapse_triangulate = True
    gb.apply_mods(o)


def _emitter(bm, idx, radii, n):
    """One clean emitter face under the author's pad: a glowing disc ring 3 mm below its old underside, with a white lip."""
    ro, ri = radii
    bmesh.ops.translate(bm, verts=bm.verts[:], vec=Vector((0, 0, 0.003)))
    old = set(bm.faces)
    _lathe(bm, [(ri, 0.006, "hover_glow"), (ri, 0.0, "hover_glow"), (ro - 0.014, 0.0, "rim_light"), (ro, 0.0, "rim_light"), (ro, 0.006, None)], n, idx, None)
    for f in set(bm.faces) - old:
        f.normal_update(); c = f.calc_center_median()
        want = Vector((0, 0, -1)) if abs(f.normal.z) > 0.5 else Vector((c.x, c.y, 0)) * (1 if math.hypot(c.x, c.y) > (ro + ri) / 2 else -1)
        if f.normal.dot(want) < 0: f.normal_flip()


def _cap(bm, idx, P):
    """The badge cap the author's pad lacks: a flat disc on its crown."""
    r = P.get("cap_r", 0.05)
    top = max([v.co.z for v in bm.verts if math.hypot(v.co.x, v.co.y) < r * 1.5] or [max(v.co.z for v in bm.verts)])
    old = set(bm.faces)
    _lathe(bm, [(0.0, top + 0.003, "badge_cap"), (r, top + 0.003, "satin"), (r, top - 0.006, None)], 16, idx, None)
    for f in set(bm.faces) - old:
        f.normal_update(); c = f.calc_center_median()
        want = Vector((0, 0, 1)) if f.material_index == idx["badge_cap"] else Vector((c.x, c.y, 0))
        if f.normal.dot(want) < 0: f.normal_flip()
