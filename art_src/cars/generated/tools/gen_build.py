"""Steps 2 to 7 of the generated car pipeline: split, clean, rebuild, bake, export.

blender -b --factory-startup -P gen_build.py -- <src_id> <car_id> [--fast]

Reads work/<src_id>/prep.blend and prep.json (gen_prep.py) and writes the game
ready car to games/unleashed/models/<car_id>/: <car_id>_lod0..3.glb, the top
model <car_id>_250k.glb and the texture sets <car_id>_{ao,normal,rough_metal}_{512,2048,4096}.png,
plus work/<src_id>/build.json (numbers for the look file and the test).
"""
import os
import sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import json
import math
import time
import numpy as np
import bpy
import bmesh
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree
import gencommon as gc
import genwheel

T0 = time.time()
A = gc.args()
SRC, CAR = A[0], A[1]
FAST = "--fast" in A
HINTS = gc.load_hints(SRC)
WD = gc.work_dir(SRC)
INFO = json.load(open(os.path.join(WD, "prep.json")))
# the build writes into a staging folder outside the game; make_gen_car.sh moves the whole
# set into models/<car>/ when it is complete, so nothing reads a half written file
FINAL = os.path.join(gc.G, "models", CAR)
OUT = os.path.join(WD, "staging", CAR)
import shutil
shutil.rmtree(OUT, ignore_errors=True)
os.makedirs(OUT, exist_ok=True)
PARTS = INFO["parts"]
PT = {n: i for i, n in enumerate(PARTS)}

SLOTS = ["paint", "glass", "trim", "blade_light", "tail_light", "wheel_cover", "tyre", "satin", "gloss_black", "metal",
         "brake_disc", "interior", "leather", "grille", "lens", "lamp_lens", "tail_lens", "lamp_bowl", "reflector",
         "lights_on", "brake", "reverse", "indicator",
         "badge_emblem", "badge_wordmark", "badge_model", "badge_cap", "badge_plate"]
SLOT = {n: i for i, n in enumerate(SLOTS)}
PREVIEW = {
    "paint": ((0.11, 0.25, 0.48), 0.4, 0.3), "glass": ((0.02, 0.025, 0.03), 0.0, 0.05), "trim": ((0.016, 0.016, 0.017), 0.0, 0.8),
    "blade_light": ((0.95, 0.95, 0.92), 0.0, 0.2), "tail_light": ((1.0, 0.25, 0.05), 0.0, 0.2),
    "wheel_cover": ((0.16, 0.165, 0.175), 0.85, 0.3), "tyre": ((0.03, 0.03, 0.031), 0.0, 0.92), "satin": ((0.02, 0.02, 0.022), 0.0, 0.42),
    "gloss_black": ((0.008, 0.008, 0.009), 0.0, 0.06), "metal": ((0.62, 0.62, 0.63), 1.0, 0.2), "brake_disc": ((0.3, 0.3, 0.3), 1.0, 0.4),
    "interior": ((0.048, 0.046, 0.046), 0.0, 0.7), "leather": ((0.05, 0.04, 0.035), 0.0, 0.5), "grille": ((0.035, 0.036, 0.04), 0.7, 0.4),
    "lens": ((0.006, 0.005, 0.009), 0.0, 0.04), "lamp_lens": ((0.03, 0.03, 0.035), 0.0, 0.0), "tail_lens": ((0.26, 0.01, 0.008), 0.0, 0.0), "lamp_bowl": ((0.86, 0.86, 0.87), 1.0, 0.05),
    "reflector": ((0.2, 0.03, 0.01), 0.0, 0.12), "lights_on": ((0.957, 0.949, 0.929), 0.0, 0.2), "brake": ((1.0, 0.42, 0.1), 0.0, 0.2),
    "reverse": ((0.8, 0.8, 0.8), 0.0, 0.2), "indicator": ((1.0, 0.42, 0.1), 0.0, 0.2),
    "badge_emblem": ((0.6, 0.6, 0.62), 1.0, 0.25), "badge_wordmark": ((0.6, 0.6, 0.62), 1.0, 0.25), "badge_model": ((0.6, 0.6, 0.62), 1.0, 0.25),
    "badge_cap": ((0.6, 0.6, 0.62), 1.0, 0.25), "badge_plate": ((0.05, 0.05, 0.055), 0.0, 0.6),
}
scene = bpy.context.scene
BUILD = {"levels": {}}
LEVELS = ["top", 0, 1, 2, 3]
LEVEL_TARGET = {"top": 248000, 0: 79500, 1: 29800, 2: 14900, 3: 4980}
BODY_TARGET = {"top": 175000, 0: 45000, 1: 14500, 2: 9200, 3: 2850}
FILES = {"top": "%s_250k.glb" % CAR, 0: "%s_lod0.glb" % CAR, 1: "%s_lod1.glb" % CAR, 2: "%s_lod2.glb" % CAR, 3: "%s_lod3.glb" % CAR}


def log(*a):
    gc.log("%6.1fs" % (time.time() - T0), *a)


def mats():
    out = []
    for n in SLOTS:
        c, m, r = PREVIEW[n]
        out.append(gc.new_mat(n, c, metallic=m, roughness=r))
    return out


def link(obj):
    scene.collection.objects.link(obj)
    return obj


def new_obj(name, bm):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    for m in MATS:
        me.materials.append(m)
    return link(o)


def copy_obj(o, name):
    c = o.copy()
    c.data = o.data.copy()
    c.name = name
    return link(c)


def apply_mods(o):
    dg = bpy.context.evaluated_depsgraph_get()
    ev = o.evaluated_get(dg)
    me = bpy.data.meshes.new_from_object(ev)
    o.modifiers.clear()
    old = o.data
    o.data = me
    bpy.data.meshes.remove(old)


def tri_count(objs):
    return sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in objs)


def face_attr(me, name, dtype=np.int32):
    at = me.attributes[name]
    arr = np.empty(len(me.polygons), dtype)
    at.data.foreach_get("value", arr)
    return arr


def select_only(objs, active):
    for o in scene.objects:
        o.select_set(False)
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = active


# --- 2a. the working body ---------------------------------------------------------

def body_from_source(src):
    """Copy of the source without its wheels, badge marks flattened; keeps the source material."""
    body = copy_obj(src, "hi")
    me = body.data
    part = face_attr(me, "part")
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.faces.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[bm.faces[i] for i in np.where(part == PT["wheel"])[0]], context="FACES")
    # loose verts and edges
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    # weld first: the source is split along its UV seams, which would read as holes
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=0.0006)
    # the cut round each wheel leaves a saw toothed rim: relax the open borders along themselves
    bverts = [v for v in bm.verts if v.is_boundary]
    for _ in range(int(HINTS.get("arch_relax_iters", 25))):
        newco = {}
        for v in bverts:
            nb = [e.other_vert(v) for e in v.link_edges if e.is_boundary]
            if len(nb) == 2:
                newco[v] = v.co * 0.5 + (nb[0].co + nb[1].co) * 0.25
        for v, c in newco.items():
            v.co = c
    bm.to_mesh(me)
    bm.free()
    if HINTS.get("remove_spikes", False):
        remove_spikes(me)
    part = face_attr(me, "part")
    # the zone of each mark: its faces and everything within a margin round it (the relief)
    co, ls, lt, lv, le = gc.mesh_arrays(me)
    cen = co[lv.reshape(-1, 3)].mean(1)
    zone = part == PT["badge"]
    margin = float(HINTS.get("badge_margin", 0.03))
    for b in INFO["badges"]:
        zone |= np.linalg.norm(cen - np.array(b["centre"]), axis=1) < b["extent"] / 2 + margin
    zone &= ~np.isin(part, [PT["mirror"], PT["glass"], PT["head"], PT["tail"]])
    part[zone] = PT["badge"]
    me.attributes["part"].data.foreach_set("value", part.astype(np.int32))
    # each mark's zone is cut out and the skin closed over it: a membrane relaxed between
    # the zone's rim (works for a raised crest, a crest set in a hole and a separate shell alike)
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.faces.ensure_lookup_table()
    pl = bm.faces.layers.int.get("part")
    cs = [(Vector(b["centre"]), b["extent"] / 2 + margin + 0.08) for b in INFO["badges"]]
    # every open loop lying wholly near a mark is closed (the wheel arches are left open)
    be = [e for e in bm.edges if e.is_boundary]
    seen = set()
    bnd = []
    for e0 in be:
        if e0 in seen:
            continue
        loop, stack = [], [e0]
        seen.add(e0)
        while stack:
            e = stack.pop()
            loop.append(e)
            for v in e.verts:
                for e2 in v.link_edges:
                    if e2.is_boundary and e2 not in seen:
                        seen.add(e2)
                        stack.append(e2)
        if all(any((e.verts[0].co - c).length < 0.35 for c, r in cs) for e in loop):
            bnd += loop
    res = bmesh.ops.holes_fill(bm, edges=bnd, sides=4000)
    newf = list(res["faces"])
    if newf:
        tr = bmesh.ops.triangulate(bm, faces=newf)
        newf = list(tr["faces"])
        es = list({e for f in newf for e in f.edges if not e.is_boundary})
        inner = [e for e in es if all(f in set(newf) for f in e.link_faces)]
        sd = bmesh.ops.subdivide_edges(bm, edges=inner, cuts=2, use_grid_fill=False)
        bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3])
        for f in bm.faces:
            if f[pl] == 0 and f.calc_area() >= 0:
                pass
    # mark every face of the closed zones (new faces carry part 0 = paint, set them to badge)
    for f in bm.faces:
        c = f.calc_center_median()
        if any((c - cc).length < r - 0.08 for cc, r in cs):
            f[pl] = PT["badge"]
    bm.to_mesh(me)
    bm.free()
    me.update()
    part = face_attr(me, "part")
    zone = part == PT["badge"]
    log("mark zones cut and closed:", len(newf), "fill faces")
    flatten_badges(me, zone)
    return body


def remove_spikes(me):
    """Takes off a thin mast standing on the roof (an aerial) and closes the skin under it."""
    co, ls, lt, lv, le = gc.mesh_arrays(me)
    top = co[:, 2].max()
    axis = co[np.argmax(co[:, 2]), :2]
    d = np.linalg.norm(co[:, :2] - axis, axis=1)
    ring = (d > 0.07) & (d < 0.14)
    base = co[ring, 2].max() if ring.any() else top
    if top - base < 0.03:
        log("no spike on the roof (the highest point stands %.3f m over its surroundings)" % (top - base))
        return
    bm = bmesh.new()
    bm.from_mesh(me)
    kill = [f for f in bm.faces if np.linalg.norm(np.array(f.calc_center_median()[:2]) - axis) < 0.05
            and f.calc_center_median().z > base - 0.004]
    bmesh.ops.delete(bm, geom=kill, context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    res = bmesh.ops.holes_fill(bm, edges=[e for e in bm.edges if e.is_boundary], sides=80)
    bmesh.ops.triangulate(bm, faces=res["faces"])
    bm.to_mesh(me)
    bm.free()
    me.update()
    log("roof spike removed at", axis.round(3), "height %.3f m" % (top - base), len(kill), "faces")


def flatten_badges(me, mask):
    """Relaxes the vertices of badge like marks into the surrounding surface (boundary fixed)."""
    if not mask.any():
        return
    co, ls, lt, lv, le = gc.mesh_arrays(me)
    tri = lv.reshape(-1, 3)
    inner = np.zeros(len(co), bool)
    inner[tri[mask].ravel()] = True
    border = np.zeros(len(co), bool)
    border[tri[~mask].ravel()] = True
    move = inner & ~border
    ed = np.empty(len(me.edges) * 2, np.int64)
    me.edges.foreach_get("vertices", ed)
    ed = ed.reshape(-1, 2)
    ed = ed[move[ed[:, 0]] | move[ed[:, 1]]]
    # a part lying wholly inside a zone (a mirror, a small separate piece) has nothing to hold
    # it and would shrink to a point: such pieces are left alone
    inner_e = ed[move[ed[:, 0]] & move[ed[:, 1]]]
    lab = np.arange(len(co))
    for _ in range(400):
        lo_ = np.minimum(lab[inner_e[:, 0]], lab[inner_e[:, 1]])
        nl = lab.copy()
        np.minimum.at(nl, inner_e[:, 0], lo_)
        np.minimum.at(nl, inner_e[:, 1], lo_)
        nl = nl[nl]
        if (nl == lab).all():
            break
        lab = nl
    anchored = np.zeros(len(co), bool)
    rim_e = ed[move[ed[:, 0]] != move[ed[:, 1]]]
    for a_, b_ in rim_e:
        m_ = a_ if move[a_] else b_
        anchored[lab[m_]] = True
    free = move & ~anchored[lab]
    if free.any():
        log("flatten: %d vertices in pieces without a rim left as they are" % int(free.sum()))
    move &= anchored[lab]
    for _ in range(300):
        acc = np.zeros_like(co)
        cnt = np.zeros(len(co))
        np.add.at(acc, ed[:, 0], co[ed[:, 1]])
        np.add.at(acc, ed[:, 1], co[ed[:, 0]])
        np.add.at(cnt, ed[:, 0], 1)
        np.add.at(cnt, ed[:, 1], 1)
        avg = acc / np.maximum(cnt, 1)[:, None]
        co[move] = avg[move]
    me.vertices.foreach_set("co", co.ravel())
    me.update()
    log("badge marks flattened:", int(move.sum()), "vertices")


def denoise(me, iters_n=None, iters_v=None, sigma=None, keep=None):
    """Bilateral normal filtering: face normals are averaged with neighbours of a
    similar normal (creases, whose normals differ, stay sharp), then vertices move
    to fit the filtered normals. Removes the lumps, keeps the edges."""
    iters_n = iters_n or int(HINTS.get("denoise_normal_iters", 24))
    iters_v = iters_v or int(HINTS.get("denoise_vertex_iters", 12))
    sigma = sigma or float(HINTS.get("denoise_sigma", 0.32))
    co, ls, lt, lv, le = gc.mesh_arrays(me)
    assert (lt == 3).all(), "denoise needs triangles"
    tri = lv.reshape(-1, 3)
    pairs = gc.face_pairs(me)
    # open boundary vertices stay put
    ne = len(me.edges)
    ecount = np.bincount(le, minlength=ne)
    ed = np.empty(ne * 2, np.int64)
    me.edges.foreach_get("vertices", ed)
    ed = ed.reshape(-1, 2)
    fixed = np.zeros(len(co), bool)
    fixed[ed[ecount == 1].ravel()] = True
    if keep is not None:
        fixed[tri[keep].ravel()] = True

    def normals(c):
        cr = np.cross(c[tri[:, 1]] - c[tri[:, 0]], c[tri[:, 2]] - c[tri[:, 0]])
        ar = np.linalg.norm(cr, axis=1)
        return cr / np.maximum(ar, 1e-15)[:, None], ar * 0.5
    n0, ar = normals(co)
    n = n0.copy()
    a, b = pairs[:, 0], pairs[:, 1]
    for _ in range(iters_n):
        d2 = ((n[a] - n[b]) ** 2).sum(1)
        w = np.exp(-d2 / (2 * sigma * sigma))
        acc = n * ar[:, None]
        np.add.at(acc, a, n[b] * (w * ar[b])[:, None])
        np.add.at(acc, b, n[a] * (w * ar[a])[:, None])
        n = acc / np.maximum(np.linalg.norm(acc, axis=1), 1e-15)[:, None]
    cnt = np.bincount(tri.ravel(), minlength=len(co)).astype(float)
    for _ in range(iters_v):
        c = co[tri].mean(1)
        acc = np.zeros_like(co)
        for k in range(3):
            d = c - co[tri[:, k]]
            np.add.at(acc, tri[:, k], n * (n * d).sum(1)[:, None])
        step = acc / np.maximum(cnt, 1)[:, None]
        step[fixed] = 0.0
        co = co + step
    me.vertices.foreach_set("co", co.ravel())
    me.update()
    n1, _ = normals(co)
    log("denoised: mean normal change %.2f deg" % np.degrees(np.arccos(np.clip((n0 * n1).sum(1), -1, 1))).mean())


def relax_borders(me):
    """The borders between parts (paint and glass, paint and trim, lamps) follow the generated
    texture's pixels and the triangles: a saw tooth that catches the light as a bright jagged
    edge. Each border is relaxed along itself into a smooth line, and the glass is relaxed
    inside its border into one fair surface."""
    co, ls, lt, lv, le = gc.mesh_arrays(me)
    tri = lv.reshape(-1, 3)
    mi = np.empty(len(tri), np.int32)
    me.polygons.foreach_get("material_index", mi)
    ne = len(me.edges)
    ed = np.empty(ne * 2, np.int64)
    me.edges.foreach_get("vertices", ed)
    ed = ed.reshape(-1, 2)
    lf = np.repeat(np.arange(len(tri)), 3)
    order = np.argsort(le, kind="stable")
    e_s, f_s = le[order], lf[order]
    cnt = np.bincount(le, minlength=ne)
    same = e_s[1:] == e_s[:-1]
    ea, fa, fb = e_s[:-1][same], f_s[:-1][same], f_s[1:][same]
    border_e = ea[mi[fa] != mi[fb]]
    bdeg = np.bincount(ed[border_e].ravel(), minlength=len(co))
    openv = np.zeros(len(co), bool)
    openv[ed[cnt == 1].ravel()] = True
    movable = (bdeg == 2) & ~openv
    be = ed[border_e]

    def fnorm(c):
        cr = np.cross(c[tri[:, 1]] - c[tri[:, 0]], c[tri[:, 2]] - c[tri[:, 0]])
        return cr / np.maximum(np.linalg.norm(cr, axis=1, keepdims=True), 1e-15)
    n_orig = fnorm(co)
    for _ in range(int(HINTS.get("border_relax_iters", 20))):
        acc = np.zeros_like(co)
        np.add.at(acc, be[:, 0], co[be[:, 1]])
        np.add.at(acc, be[:, 1], co[be[:, 0]])
        avg = acc / np.maximum(bdeg, 1)[:, None]
        new = co.copy()
        new[movable] = co[movable] * 0.6 + avg[movable] * 0.4
        # a step that would turn a triangle over (a fold) is not taken for that triangle's vertices
        bad = (fnorm(new) * n_orig).sum(1) < 0.3
        hold = np.zeros(len(co), bool)
        hold[tri[bad].ravel()] = True
        new[hold] = co[hold]
        co = new
    # the glass: interior vertices relaxed (Taubin) with its border held
    g = mi == SLOT["glass"]
    gv = np.zeros(len(co), bool)
    gv[tri[g].ravel()] = True
    other = np.zeros(len(co), bool)
    other[tri[~g].ravel()] = True
    gin = gv & ~other & ~openv
    gedges = ed[gv[ed[:, 0]] & gv[ed[:, 1]]]
    deg = np.bincount(gedges.ravel(), minlength=len(co)).astype(float)
    for _ in range(int(HINTS.get("glass_relax_iters", 60))):
        for f in (0.55, -0.58):
            acc = np.zeros_like(co)
            np.add.at(acc, gedges[:, 0], co[gedges[:, 1]])
            np.add.at(acc, gedges[:, 1], co[gedges[:, 0]])
            d = acc / np.maximum(deg, 1)[:, None] - co
            co[gin] += f * d[gin]
    me.vertices.foreach_set("co", co.ravel())
    me.update()
    log("borders relaxed: %d border vertices, %d glass vertices" % (int(movable.sum()), int(gin.sum())))


def fair(me, iters=None, crease_deg=None, lam=0.55, mu=-0.58, slots_fixed=None):
    """Taubin smoothing (no shrinking) of the skin. Vertices on sharp creases (dihedral
    above crease_deg), on open borders and on material borders stay put, so edges and
    part outlines keep their place while the lumps between them relax."""
    iters = iters or int(HINTS.get("fair_iters", 30))
    crease_deg = crease_deg or float(HINTS.get("fair_crease_deg", 32))
    co, ls, lt, lv, le = gc.mesh_arrays(me)
    assert (lt == 3).all(), "fair needs triangles"
    tri = lv.reshape(-1, 3)
    ne = len(me.edges)
    ed = np.empty(ne * 2, np.int64)
    me.edges.foreach_get("vertices", ed)
    ed = ed.reshape(-1, 2)
    lf = np.repeat(np.arange(len(tri)), 3)
    order = np.argsort(le, kind="stable")
    e_s, f_s = le[order], lf[order]
    cnt = np.bincount(le, minlength=ne)
    fixed = np.zeros(len(co), bool)
    fixed[ed[cnt != 2].ravel()] = True
    cr = np.cross(co[tri[:, 1]] - co[tri[:, 0]], co[tri[:, 2]] - co[tri[:, 0]])
    fn = cr / np.maximum(np.linalg.norm(cr, axis=1), 1e-15)[:, None]
    same = e_s[1:] == e_s[:-1]
    ea, fa, fb = e_s[:-1][same], f_s[:-1][same], f_s[1:][same]
    dih = np.degrees(np.arccos(np.clip((fn[fa] * fn[fb]).sum(1), -1, 1)))
    sharp = ea[dih > crease_deg]
    fixed[ed[sharp].ravel()] = True
    mi = np.empty(len(tri), np.int32)
    me.polygons.foreach_get("material_index", mi)
    if HINTS.get("fair_pin_material_borders", False):
        border = ea[mi[fa] != mi[fb]]
        fixed[ed[border].ravel()] = True
    if slots_fixed is not None:
        fixed[tri[np.isin(mi, slots_fixed)].ravel()] = True
    deg = np.bincount(ed.ravel(), minlength=len(co)).astype(float)
    move = ~fixed
    for _ in range(iters):
        for f in (lam, mu):
            acc = np.zeros_like(co)
            np.add.at(acc, ed[:, 0], co[ed[:, 1]])
            np.add.at(acc, ed[:, 1], co[ed[:, 0]])
            d = acc / np.maximum(deg, 1)[:, None] - co
            co[move] += f * d[move]
    me.vertices.foreach_set("co", co.ravel())
    me.update()
    log("faired: %d iterations, %.0f %% of vertices pinned" % (iters, 100.0 * fixed.mean()))


def clean_topology(o):
    me = o.data
    bm = bmesh.new()
    bm.from_mesh(me)
    nv = len(bm.verts)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=0.0006)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges[:], dist=1e-5)
    # small holes closed (up to 10 sided)
    bnd = [e for e in bm.edges if e.is_boundary]
    try:
        res = bmesh.ops.holes_fill(bm, edges=bnd, sides=10)
        nfill = len(res["faces"])
        bmesh.ops.triangulate(bm, faces=res["faces"])
    except Exception as e:
        nfill = 0
    before = sum(1 for f in bm.faces if f.normal.length > 0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3])
    bm.to_mesh(me)
    bm.free()
    me.update()
    log("topology: welded %d vertices, %d hole faces" % (nv - len(me.vertices), nfill))


def assign_slots(o):
    """Material slot per face from the part labels (and colour inside the lamps)."""
    me = o.data
    part = face_attr(me, "part")
    col = np.empty(len(me.polygons) * 4, np.float32)
    me.attributes["base_rgb"].data.foreach_get("color", col)
    col = col.reshape(-1, 4)
    v = col[:, :3].max(1)
    slot = np.full(len(part), SLOT["paint"])
    table = {"glass": "glass", "roof": "gloss_black", "satin": "satin", "gloss": "gloss_black", "grille": "grille",
             "mirror": "gloss_black", "metal": "metal", "badge": "paint", "paint": "paint"}
    for k, s in table.items():
        slot[part == PT[k]] = SLOT[s]
    head = part == PT["head"]
    # the lit elements: the brightest texels of the lamp, at least a quarter of it (a dark lamp still lights)
    v_on = 0.75
    if head.sum() > 20 and (head & (v > v_on)).sum() < 0.04 * head.sum():
        v_on = float(np.percentile(v[head], 92))
    slot[head & (v > v_on)] = SLOT["lights_on"]
    slot[head & (v <= v_on) & (v > 0.45)] = SLOT["lamp_bowl"]
    slot[head & (v <= 0.45)] = SLOT["gloss_black"]
    if HINTS.get("head_rebuild", True):
        # the generated lamp interior (lumpy, it breaks into shards in reflections) becomes a
        # dark housing; modelled units sit in front of it (extras: head_units)
        slot[head] = SLOT["lens"]
    if head.any() and not HINTS.get("head_rebuild", True):
        pairs = gc.face_pairs(me)
        lab = np.where(head, slot, 0)
        idx = {SLOT["lights_on"]: 1, SLOT["lamp_bowl"]: 2, SLOT["gloss_black"]: 3}
        small = np.vectorize(lambda s: idx.get(s, 0))(lab)
        small = gc.majority_smooth(small, pairs, 4, iters=4)
        back = {1: SLOT["lights_on"], 2: SLOT["lamp_bowl"], 3: SLOT["gloss_black"]}
        for k, s in back.items():
            slot[head & (small == k)] = s
    tail = part == PT["tail"]
    red = col[:, 0] > 1.6 * np.maximum(col[:, 1], col[:, 2]) + 0.03
    slot[tail & red] = SLOT["brake"]
    slot[tail & ~red] = SLOT["gloss_black"]
    if HINTS.get("tail_rebuild"):
        # flat painted lamps: the whole lamp area becomes a dark panel; round units go on it (extras)
        slot[tail] = SLOT["gloss_black"]
    me.materials.clear()
    for m in MATS:
        me.materials.append(m)
    me.polygons.foreach_set("material_index", slot.astype(np.int32))
    me.update()


def protect_group(o):
    """Vertex group for the decimator: 1 inside a material region, 0 on its border (kept)."""
    me = o.data
    co, ls, lt, lv, le = gc.mesh_arrays(me)
    tri = lv.reshape(-1, 3)
    mi = np.empty(len(me.polygons), np.int32)
    me.polygons.foreach_get("material_index", mi)
    pairs = gc.face_pairs(me)
    diff = mi[pairs[:, 0]] != mi[pairs[:, 1]]
    edge_v = np.zeros(len(co), bool)
    for k in (0, 1):
        f = pairs[diff, k]
        edge_v[tri[f].ravel()] = True
    vg = o.vertex_groups.get("decim") or o.vertex_groups.new(name="decim")
    idx = np.arange(len(co))
    vg.add(idx[~edge_v].tolist(), 1.0, "REPLACE")
    vg.add(idx[edge_v].tolist(), 0.0, "REPLACE")


def decimate(o, target, keep_mirrors=False):
    if keep_mirrors:
        return _decimate_keep_wide(o, target)
    n = tri_count([o])
    if n <= target:
        return
    m = o.modifiers.new("dec", "DECIMATE")
    m.decimate_type = "COLLAPSE"
    m.ratio = target / n
    m.use_collapse_triangulate = True
    if keep_mirrors and "part" in o.data.attributes:
        # the mirrors are small and stand out of the silhouette: the decimator keeps them
        part = face_attr(o.data, "part")
        co, ls, lt, lv, le = gc.mesh_arrays(o.data)
        keep = np.zeros(len(co), bool)
        mirror = np.repeat(part == PT["mirror"], lt)
        keep[lv[mirror]] = True
        # and whatever stands out widest above the wheels (body coloured mirrors are labelled paint)
        wide = (np.abs(co[:, 0]) > 0.93 * np.abs(co[:, 0]).max()) & (co[:, 2] > 0.5 * co[:, 2].max())
        keep |= wide
        vg = o.vertex_groups.get("keep_shape") or o.vertex_groups.new(name="keep_shape")
        idx = np.arange(len(co))
        vg.add(idx[~keep].tolist(), 1.0, "REPLACE")
        if keep.any():
            vg.add(idx[keep].tolist(), 0.0, "REPLACE")
        m.vertex_group = "keep_shape"
        m.vertex_group_factor = 100.0
    if o.vertex_groups.get("decim") and HINTS.get("decimate_keep_borders", False):
        m.vertex_group = "decim"
        m.vertex_group_factor = 8.0
    apply_mods(o)


def transfer_uv(src, dst):
    """UVs from src onto dst: each face takes the UVs of the source face its centre lies on
    (whole faces, so no face straddles two islands)."""
    me = dst.data
    while len(me.uv_layers) > 0:
        me.uv_layers.remove(me.uv_layers[0])
    me.uv_layers.new(name="UVMap")
    bvh = BVHTree.FromObject(src, bpy.context.evaluated_depsgraph_get())
    sme = src.data
    suv = np.empty(len(sme.loops) * 2, np.float32)
    sme.uv_layers[0].data.foreach_get("uv", suv)
    suv = suv.reshape(-1, 2)
    sco, sls, slt, slv, sle = gc.mesh_arrays(sme)
    co, ls, lt, lv, le = gc.mesh_arrays(me)
    out = np.zeros((len(me.loops), 2), np.float32)
    from mathutils.geometry import barycentric_transform
    for fi in range(len(me.polygons)):
        s0 = ls[fi]
        vids = lv[s0:s0 + lt[fi]]
        c = Vector(co[vids].mean(0))
        loc, nrm, idx, d = bvh.find_nearest(c)
        if idx is None:
            continue
        a0 = sls[idx]
        sv = slv[a0:a0 + 3]
        A_, B_, C_ = (Vector(sco[k]) for k in sv)
        ua, ub, uc = (Vector((suv[a0 + k][0], suv[a0 + k][1], 0.0)) for k in range(3))
        for j, vid in enumerate(vids):
            p = Vector(co[vid])
            # project onto the source triangle's plane, then barycentric
            q = barycentric_transform(p, A_, B_, C_, ua, ub, uc)
            out[s0 + j] = (q.x, q.y)
    me.uv_layers[0].data.foreach_set("uv", out.ravel())


def _decimate_keep_wide(o, target):
    """Decimates all but the parts standing out widest above the wheels (the mirrors), which
    are lifted out first and joined back simplified only by half, so the far level keeps its width."""
    me = o.data
    bm = bmesh.new()
    bm.from_mesh(me)
    xs = [abs(v.co.x) for v in bm.verts]
    zs = [v.co.z for v in bm.verts]
    xmax, zmax = max(xs), max(zs)
    wide = [f for f in bm.faces if abs(f.calc_center_median().x) > 0.90 * xmax and f.calc_center_median().z > 0.5 * zmax]
    if not wide:
        bm.free()
        return decimate(o, target)
    side = bmesh.new()
    keep_ids = {f.index for f in wide}
    bm.to_mesh(me)
    bm.free()
    part_o = copy_obj(o, o.name + "_wide")
    pb = bmesh.new()
    pb.from_mesh(part_o.data)
    pb.faces.ensure_lookup_table()
    bmesh.ops.delete(pb, geom=[f for f in pb.faces if f.index not in keep_ids], context="FACES")
    pb.to_mesh(part_o.data)
    pb.free()
    rb = bmesh.new()
    rb.from_mesh(me)
    rb.faces.ensure_lookup_table()
    bmesh.ops.delete(rb, geom=[rb.faces[i] for i in sorted(keep_ids)], context="FACES")
    rb.to_mesh(me)
    rb.free()
    side.free()
    n_wide = tri_count([part_o])
    # kept as it is: a decimated mirror shell collapses to nothing
    decimate(o, max(100, target - tri_count([part_o])))
    name = o.name
    j = join([o, part_o], name)
    bm = bmesh.new()
    bm.from_mesh(j.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=0.002)
    bm.to_mesh(j.data)
    bm.free()
    return j


def smart_uv(o):
    select_only([o], o)
    me = o.data
    while len(me.uv_layers) > 0:
        me.uv_layers.remove(me.uv_layers[0])
    me.uv_layers.new(name="UVMap")
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(float(HINTS.get("uv_angle", 62))), island_margin=0.0015,
                             area_weight=0.0, correct_aspect=True, scale_to_bounds=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    # keep the top right 2 % free: the corner texel (0.995, 0.995) is neutral for the extras
    uv = np.empty(len(me.loops) * 2, np.float32)
    me.uv_layers[0].data.foreach_get("uv", uv)
    me.uv_layers[0].data.foreach_set("uv", uv * 0.975)


def normal_proxy(body_clean):
    """A smoother twin of the body for its shading normals: the faired body brought down to
    about 60 k triangles (longer edges, so the same fairing reaches further) and faired again
    with the creases held. Reflections then run over smooth panels while the silhouette and
    the fine detail (normal map) stay the body's own."""
    p = copy_obj(body_clean, "normal_proxy")
    p.hide_render = True
    decimate(p, int(HINTS.get("normal_proxy_tris", 60000)))
    fair(p.data, iters=int(HINTS.get("normal_proxy_iters", 300)), crease_deg=float(HINTS.get("normal_proxy_crease", 70)))
    shade(p)
    return p


def wave_regions(geo, wheels):
    """Car space boxes (Blender axes) of the hood and the left flank for the waviness measure."""
    yf, yr = wheels["wheel_fl"]["y"], wheels["wheel_rl"]["y"]
    return {
        "hood": {"min": [-0.45, geo["y_nose"] + 0.30, 0.0], "max": [0.45, geo["ws_base_y"] - 0.10, 9.0],
                 "normal_axis": 2, "normal_min": 0.5},
        "flank": {"min": [0.5, yf + 0.5, 0.30], "max": [9.0, yr - 0.5, geo["belt_z"] - 0.05],
                  "normal_axis": 0, "normal_min": 0.5},
    }


def waviness(pos, nrm, reg, r_small=0.03, r_large=0.15):
    """Reflection waviness of a panel (degrees): the median angle between the normal averaged
    over 3 cm and over 15 cm round each point. A fair panel turns its normal smoothly, so the
    two agree; a lumpy one bends a reflected line wherever they differ. (The same measure is
    in tests/car_gen_test.gd.)"""
    from mathutils.kdtree import KDTree
    lo, hi = np.array(reg["min"]), np.array(reg["max"])
    m = np.all((pos >= lo) & (pos <= hi), axis=1) & (nrm[:, reg["normal_axis"]] > reg["normal_min"])
    if m.sum() < 30:
        return None
    p, n = pos[m], nrm[m]
    kd = KDTree(len(p))
    for i, c in enumerate(p):
        kd.insert(c, i)
    kd.balance()
    step = max(1, len(p) // 1500)
    ang = []
    for i in range(0, len(p), step):
        res = []
        for r in (r_small, r_large):
            f = kd.find_range(p[i], r)
            idx = np.fromiter((x[1] for x in f), np.int64, len(f))
            d = np.fromiter((x[2] for x in f), np.float64, len(f))
            w = np.exp(-d * d / (2 * (r * 0.5) ** 2))
            v = (n[idx] * w[:, None]).sum(0)
            res.append(v / max(np.linalg.norm(v), 1e-9))
        ang.append(np.degrees(np.arccos(np.clip(res[0] @ res[1], -1, 1))))
    return float(np.median(ang))


def mesh_corner_normals(o, paint_only=True):
    me = o.data
    co = np.empty(len(me.vertices) * 3, np.float64)
    me.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    lv = np.empty(len(me.loops), np.int64)
    me.loops.foreach_get("vertex_index", lv)
    cn = np.empty(len(me.loops) * 3, np.float64)
    me.corner_normals.foreach_get("vector", cn)
    mw = np.array(o.matrix_world)
    cn = cn.reshape(-1, 3)
    p = co[lv] @ mw[:3, :3].T + mw[:3, 3]
    if paint_only:
        # the paint only (the panel the reflections run over): the part labels on the source,
        # the paint slot on a level
        if "part" in me.attributes:
            keep_f = face_attr(me, "part") == PT["paint"]
        else:
            mi = np.empty(len(me.polygons), np.int32)
            me.polygons.foreach_get("material_index", mi)
            keep_f = mi == SLOT["paint"]
        lt0 = np.empty(len(me.polygons), np.int64)
        me.polygons.foreach_get("loop_total", lt0)
        keep_l = np.repeat(keep_f, lt0)
        p, cn, lv = p[keep_l], cn[keep_l], lv[keep_l]
        if (lt0 == 3).all():
            pc = p.reshape(-1, 3, 3).mean(1)
            nc = cn.reshape(-1, 3, 3).sum(1)
            nc /= np.maximum(np.linalg.norm(nc, axis=1, keepdims=True), 1e-9)
            return np.concatenate([p, pc]), np.concatenate([cn, nc])
        return p, cn
    # and each triangle's centre with its interpolated normal (as tests/car_gen_test.gd samples it)
    lt = np.empty(len(me.polygons), np.int64)
    me.polygons.foreach_get("loop_total", lt)
    if (lt == 3).all():
        pc = p.reshape(-1, 3, 3).mean(1)
        nc = cn.reshape(-1, 3, 3).sum(1)
        nc /= np.maximum(np.linalg.norm(nc, axis=1, keepdims=True), 1e-9)
        p = np.concatenate([p, pc])
        cn = np.concatenate([cn, nc])
    return p, cn


def zebra_sheet(objs_rows, path, centre):
    """Horizontal reflection lines on the panels, before (row 1) and after (row 2)."""
    sc = scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.display.shading.light = "MATCAP"
    sc.display.shading.studio_light = "check_reflection_horizontal.exr"
    sc.display.shading.color_type = "SINGLE"
    sc.display.shading.single_color = (0.8, 0.8, 0.8)
    tiles = []
    views = [("hood", (-1.6, -4.2, 2.3)), ("door", (-4.6, -0.6, 0.9))]
    for o in objs_rows:
        keep = {}
        for x in scene.objects:
            keep[x] = x.hide_render
            x.hide_render = x is not o
        tmp = path + "_row.png"
        gc.render_sheet(tmp, objs_center=centre, size=(640, 360), views=views + [("front34", (-5.2, -6.0, 2.0)), ("side", (-9.0, 0.0, 0.9))],
                        colour="SINGLE", light="MATCAP", matcap="check_reflection_horizontal.exr")
        im = bpy.data.images.load(tmp)
        tiles.append(gc.image_array(im)[:, :, :3].copy())
        bpy.data.images.remove(im)
        os.remove(tmp)
        for x, h in keep.items():
            x.hide_render = h
    # before above after (rows bottom to top in Blender's pixel order)
    gc.save_rgb(path, np.concatenate([tiles[1], np.ones((8, tiles[0].shape[1], 3)), tiles[0]], 0))


def transfer_normals(o, src):
    """Shading normals from the smooth proxy: each vertex takes the proxy's face normals within a
    few centimetres, weighted by distance and by how close each is to the vertex's own normal
    (so a crease, where the normals turn sharply, is not averaged across)."""
    from mathutils.kdtree import KDTree
    radius = float(HINTS.get("normal_radius", 0.14))
    pme = src.data
    pco, pls, plt, plv, ple = gc.mesh_arrays(pme)
    ptri = plv.reshape(-1, 3)
    pc = pco[ptri].mean(1)
    pcr = np.cross(pco[ptri[:, 1]] - pco[ptri[:, 0]], pco[ptri[:, 2]] - pco[ptri[:, 0]])
    par = np.linalg.norm(pcr, axis=1)
    pn = pcr / np.maximum(par, 1e-15)[:, None]
    kd = KDTree(len(pc))
    for i, c in enumerate(pc):
        kd.insert(c, i)
    kd.balance()
    me = o.data
    me.shade_smooth()
    co = np.empty(len(me.vertices) * 3, np.float64)
    me.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    vn = np.empty(len(me.vertices) * 3, np.float64)
    me.vertices.foreach_get("normal", vn)
    vn = vn.reshape(-1, 3)
    out = vn.copy()
    s2 = 2 * (radius * 0.5) ** 2
    # vertices on a border between paint and another part keep their own normal (a borrowed
    # normal there makes the seam glint)
    mi = np.empty(len(me.polygons), np.int32)
    me.polygons.foreach_get("material_index", mi)
    ls_ = np.empty(len(me.polygons), np.int64)
    lt_ = np.empty(len(me.polygons), np.int64)
    me.polygons.foreach_get("loop_start", ls_)
    me.polygons.foreach_get("loop_total", lt_)
    lv_ = np.empty(len(me.loops), np.int64)
    me.loops.foreach_get("vertex_index", lv_)
    lm = np.repeat(mi == SLOT["paint"], lt_)
    has_p = np.zeros(len(co), bool)
    has_o = np.zeros(len(co), bool)
    has_p[lv_[lm]] = True
    has_o[lv_[~lm]] = True
    seam = has_p & has_o
    for i in range(len(co)):
        found = kd.find_range(co[i], radius)
        if not found:
            continue
        idx = np.fromiter((f[1] for f in found), np.int64, len(found))
        d = np.fromiter((f[2] for f in found), np.float64, len(found))
        nn = pn[idx]
        ref = vn[i]
        for _ in range(2):
            sim = 1.0 - nn @ ref
            w = np.exp(-d * d / s2) * np.exp(-(sim / float(HINTS.get("normal_sim", 0.2))) ** 2) * par[idx]
            acc = (nn * w[:, None]).sum(0)
            ln = np.linalg.norm(acc)
            if ln < 1e-9:
                break
            ref = acc / ln
        out[i] = ref
    me.normals_split_custom_set_from_vertices([tuple(v) for v in out])
    # material borders stay hard (glass, lamps and trim edges)


def _unused_transfer_normals(o, src):
    """Custom normals from the faired full detail body: the reflections flow as on the
    smooth surface, whatever the decimator left (so LOD triangles do not show as facets)."""
    m = o.modifiers.new("nrm", "DATA_TRANSFER")
    m.object = src
    m.use_loop_data = True
    m.data_types_loops = {"CUSTOM_NORMAL"}
    m.loop_mapping = "POLYINTERP_NEAREST"
    m.mix_mode = "REPLACE"
    m.mix_factor = 1.0
    apply_mods(o)


def shade(o, angle=None):
    me = o.data
    me.shade_smooth()
    me.set_sharp_from_angle(angle=math.radians(angle or float(HINTS.get("crease_deg", 60))))
    # material borders are hard edges too (lamps, glass, trim)
    mi = np.empty(len(me.polygons), np.int32)
    me.polygons.foreach_get("material_index", mi)
    if "sharp_edge" in me.attributes:
        le = np.empty(len(me.loops), np.int64)
        me.loops.foreach_get("edge_index", le)
        ls = np.empty(len(me.polygons), np.int64)
        lt = np.empty(len(me.polygons), np.int64)
        me.polygons.foreach_get("loop_start", ls)
        me.polygons.foreach_get("loop_total", lt)
        lf = np.repeat(np.arange(len(mi)), lt)
        emin = np.full(len(me.edges), 999, np.int32)
        emax = np.full(len(me.edges), -1, np.int32)
        np.minimum.at(emin, le, mi[lf])
        np.maximum.at(emax, le, mi[lf])
        sh = np.empty(len(me.edges), bool)
        me.attributes["sharp_edge"].data.foreach_get("value", sh)
        sh |= (emin != emax) & (emax >= 0)
        me.attributes["sharp_edge"].data.foreach_set("value", sh)


# --- 2b. the extras ----------------------------------------------------------------------

def corner_uv(bm):
    uvl = bm.loops.layers.uv.get("UVMap") or bm.loops.layers.uv.new("UVMap")
    for f in bm.faces:
        for l in f.loops:
            l[uvl].uv = (0.995, 0.995)
    return uvl


def ray_hit(bvh, origin, direction, dist=3.0):
    loc, nrm, idx, d = bvh.ray_cast(Vector(origin), Vector(direction).normalized(), dist)
    return (loc, nrm) if loc is not None else (None, None)


def strip_light(bvh, xs, z, from_front, emitter, h=0.020, proud=0.014, depth=0.009, lip=0.007, name="bar"):
    """A lit strip in a gloss black channel, swept across the nose or tail along the skin.
    The emitter sits `depth` behind the channel's lips, so it reads recessed."""
    bm = bmesh.new()
    uvl = corner_uv(bm)
    ydir = 1.0 if from_front else -1.0
    y0 = -4.0 if from_front else 4.0
    pts = []
    for x in xs:
        loc, nrm = ray_hit(bvh, (x, y0, z), (0, ydir, 0), 8.0)
        if loc is None:
            continue
        if nrm.dot(Vector((0, -ydir, 0))) < 0:
            nrm = -nrm
        pts.append((loc, nrm))
    if len(pts) < 3:
        bm.free()
        return None
    # smooth the path (the skin is not perfectly fair)
    locs = [p[0].copy() for p in pts]
    for _ in range(4):
        locs = [locs[0]] + [(locs[i - 1] + locs[i] * 2 + locs[i + 1]) / 4 for i in range(1, len(locs) - 1)] + [locs[-1]]
    nrms = [p[1] for p in pts]
    up = Vector((0, 0, 1))
    # profile in (outward, up): lips proud of the skin, emitter recessed between them
    prof = [(-0.004, h / 2 + lip, "gloss_black"), (proud, h / 2 + lip, "gloss_black"), (proud, h / 2, "gloss_black"),
            (proud - depth, h / 2, emitter), (proud - depth, -h / 2, "gloss_black"), (proud, -h / 2, "gloss_black"),
            (proud, -h / 2 - lip, "gloss_black"), (-0.004, -h / 2 - lip, None)]
    rings = []
    frames = []
    for p, n in zip(locs, nrms):
        n = Vector((n.x, n.y, 0.0)).normalized() if abs(n.z) < 0.9 else n
        u = (up - n * up.dot(n)).normalized()
        frames.append((n, u))
        rings.append([bm.verts.new(p + n * o + u * v) for o, v, m in prof])
    for i in range(len(rings) - 1):
        n, u = frames[i]
        for k in range(len(prof) - 1):
            vs = [rings[i][k], rings[i][k + 1], rings[i + 1][k + 1], rings[i + 1][k]]
            f = bm.faces.new(vs)
            f.material_index = SLOT[prof[k][2]]
            # the outward side of each wall: the profile runs round the housing, so it is
            # the segment's direction turned a quarter
            do, dv = prof[k + 1][0] - prof[k][0], prof[k + 1][1] - prof[k][1]
            want = n * (-dv) + u * do
            f.normal_update()
            if f.normal.dot(want) < 0:
                f.normal_flip()
    for ring, end in ((rings[0], locs[0] - locs[1]), (rings[-1], locs[-1] - locs[-2])):
        f = bm.faces.new(list(ring))
        f.material_index = SLOT["gloss_black"]
        f.normal_update()
        if f.normal.dot(end) < 0:
            f.normal_flip()
    corner_uv(bm)
    return new_obj(name, bm)


def round_lamps(bvh, geo, level):
    """Round tail lamp units on the dark panel: a chrome bowl ring, a recessed lit element, a red lens."""
    tr = HINTS.get("tail_rebuild")
    if not tr or not geo.get("tail_panels"):
        return None
    return lamp_units(bvh, geo["tail_panels"], level, False, float(tr.get("radius", 0.045)), int(tr.get("rounds_per_side", 2)),
                      "brake", "tail_lens", "tail_units")


def head_units(bvh, geo, level):
    """Modelled headlamps in place of the generated interiors: per side a row of projector units
    (chrome bowl, lit element, clear lens) and the car's light signature, a thin lit strip along
    the lamp's top edge in the style of its light bar."""
    if not HINTS.get("head_rebuild", True) or not geo.get("head_panels") or level == 3:
        return []
    out = []
    hr = HINTS.get("head_units", {})
    for panel in geo["head_panels"]:
        R = float(hr.get("radius", min(0.04, 0.36 * panel["h"])))
        u = lamp_units(bvh, [panel], level, True, R, int(hr.get("count", 2)), "lights_on", "lamp_lens", "head_units")
        if u is not None:
            out.append(u)
        if level != 3:
            n = 24 if level in ("top", 0) else 10
            xs = np.linspace(panel["x0"], panel["x1"], n)
            s_ = strip_light(bvh, xs, panel["z"] + 0.22 * panel["h"], True, "blade_light", h=0.007, proud=0.008, depth=0.004, lip=0.003, name="head_signature")
            if s_ is not None:
                out.append(s_)
    return out


def lamp_units(bvh, panels, level, from_front, R, k, emitter, lens, name):
    n_seg = 28 if level in ("top", 0) else 16 if level == 1 else 10
    bm = bmesh.new()
    uvl = corner_uv(bm)
    y0, d = (-4.0, 1.0) if from_front else (4.0, -1.0)
    for panel in panels:
        x0, x1, z = panel["x0"], panel["x1"], panel["z"]
        for i in range(k):
            x = x0 + (x1 - x0) * (i + 0.5) / k
            loc, nrm = ray_hit(bvh, (x, y0, z), (0, d, 0), 8.0)
            if loc is None:
                continue
            if nrm.y * d > 0:
                nrm = -nrm
            u = Vector((0, 0, 1))
            u = (u - nrm * u.dot(nrm)).normalized()
            rt = nrm.cross(u).normalized()
            prof = [(R * 1.12, 0.002, "gloss_black"), (R * 1.08, 0.006, "lamp_bowl"), (R * 0.95, 0.006, "lamp_bowl"),
                    (R * 0.80, 0.001, emitter), (0.0, 0.001, None)]
            rings = []
            for r, o, m in prof:
                if r == 0.0:
                    rings.append([bm.verts.new(loc + nrm * o)] * n_seg)
                else:
                    rings.append([bm.verts.new(loc + nrm * o + (rt * math.cos(a) + u * math.sin(a)) * r)
                                  for a in [2 * math.pi * j / n_seg for j in range(n_seg)]])
            for kk in range(len(prof) - 1):
                for j in range(n_seg):
                    j2 = (j + 1) % n_seg
                    if prof[kk + 1][0] == 0.0:
                        vs = [rings[kk][j], rings[kk][j2], rings[kk + 1][0]]
                    else:
                        vs = [rings[kk][j], rings[kk][j2], rings[kk + 1][j2], rings[kk + 1][j]]
                    f = bm.faces.new(vs)
                    f.material_index = SLOT[prof[kk][2]]
                    f.normal_update()
                    if f.normal.dot(nrm) < 0:
                        f.normal_flip()
            # the red lens over the element
            ring_l = [bm.verts.new(loc + nrm * (0.007 + 0.006 * math.cos(0.5 * math.pi * rr / R)) + (rt * math.cos(a) + u * math.sin(a)) * rr)
                    for rr in (R * 0.95,) for a in [2 * math.pi * j / n_seg for j in range(n_seg)]]
            c_ = bm.verts.new(loc + nrm * 0.013)
            for j in range(n_seg):
                f = bm.faces.new([ring_l[j], ring_l[(j + 1) % n_seg], c_])
                f.material_index = SLOT[lens]
                f.normal_update()
                if f.normal.dot(nrm) < 0:
                    f.normal_flip()
    corner_uv(bm)
    if not bm.faces:
        bm.free()
        return None
    return new_obj(name, bm)


def spot(bvh, centre, outward, w, h, slot, nu=6, nv=3, lift=0.0015, name="spot"):
    """A badge spot projected onto the skin: UV 0..1, u to the viewer's right, v up, seen from outside."""
    out = Vector(outward).normalized()
    up0 = Vector((0, 0, 1))
    if out.z > 0.5:
        # on a deck facing up, the top of the picture is toward the nose for a viewer behind the car
        up0 = Vector((0, -1, 0))
    f_ = -out
    right = f_.cross(up0).normalized()
    up = right.cross(f_).normalized()
    c = Vector(centre)
    loc, nrm = ray_hit(bvh, c + out * 0.4, -out, 1.0)
    for dx, dz in ((0.02, 0), (-0.02, 0), (0, 0.02), (0, -0.02), (0.05, 0), (-0.05, 0)):
        if loc is not None:
            break
        loc, nrm = ray_hit(bvh, c + out * 0.4 + right * dx + up * dz, -out, 1.0)
        if loc is not None:
            loc = loc - right * dx - up * dz
    if loc is None:
        log("badge spot missed the skin:", slot, tuple(round(v, 3) for v in c))
        return None
    bm = bmesh.new()
    uvl = bm.loops.layers.uv.new("UVMap")
    grid = []
    for j in range(nv + 1):
        row = []
        for i in range(nu + 1):
            p = loc + right * (w * (i / nu - 0.5)) + up * (h * (j / nv - 0.5))
            l2, n2 = ray_hit(bvh, p + out * 0.2, -out, 0.5)
            q = (l2 if l2 is not None else p) + out * lift
            row.append((bm.verts.new(q), (i / nu, j / nv)))
        grid.append(row)
    for j in range(nv):
        for i in range(nu):
            cs = [grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i]]
            f = bm.faces.new([c_[0] for c_ in cs])
            f.material_index = SLOT[slot]
            for l, c_ in zip(f.loops, cs):
                l[uvl].uv = c_[1]
            f.normal_update()
            if f.normal.dot(out) < 0:
                f.normal_flip()
    return new_obj(name, bm)


def arch_liner(w, name):
    """Dark inner wheel arch: a half tube over the wheel and a wall behind it."""
    bm = bmesh.new()
    corner_uv(bm)
    sx = 1 if w["x"] > 0 else -1
    R = w["r"] + float(HINTS.get("arch_gap", 0.05))
    x_in = abs(w["x"]) - w["width"] / 2 - 0.09
    x_out = abs(w["x"]) + w["width"] / 2 - 0.01
    n = 24
    a0, a1 = math.radians(8), math.radians(172)
    rings = []
    for i in range(n + 1):
        a = a0 + (a1 - a0) * i / n
        y = w["y"] + R * math.cos(a)
        z = w["z"] + R * math.sin(a)
        rings.append((bm.verts.new((sx * x_in, y, z)), bm.verts.new((sx * x_out, y, z))))
    for i in range(n):
        vs = [rings[i][0], rings[i + 1][0], rings[i + 1][1], rings[i][1]]
        if sx < 0:
            vs.reverse()
        f = bm.faces.new(vs)
        f.material_index = SLOT["trim"]
    centre = bm.verts.new((sx * x_in, w["y"], w["z"] - 0.05))
    for i in range(n):
        vs = [centre, rings[i + 1][0], rings[i][0]]
        if sx < 0:
            vs.reverse()
        f = bm.faces.new(vs)
        f.material_index = SLOT["trim"]
    bm.normal_update()
    # the faces must look toward the wheel
    for f in bm.faces:
        to_axle = Vector((sx * (x_in + x_out) / 2, w["y"], w["z"])) - f.calc_center_median()
        if f.normal.dot(to_axle) < 0:
            f.normal_flip()
    corner_uv(bm)
    return new_obj(name, bm)


def seal_tubes(body, geo, level):
    """Rubber seals as continuous round tubes along every glass border and every border of the
    black window surround (and the mirror mounts) above the waist: each border is chained,
    smoothed along itself and swept with a closed tube, so the generated saw tooth is covered
    by one clean line."""
    me = body.data
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.normal_update()
    g, gb, pt = SLOT["glass"], SLOT["gloss_black"], SLOT["paint"]
    zmin = geo["belt_z"] - 0.15
    adj = {}
    for e in bm.edges:
        if len(e.link_faces) != 2:
            continue
        a, b = e.link_faces[0].material_index, e.link_faces[1].material_index
        if a == b:
            continue
        trims = {gb, SLOT["satin"], SLOT["grille"], SLOT["lens"]}
        # glass borders, and every cut between the paint and a dark trim part (window surround,
        # mirror mounts, intakes, the lamp housings and the tail's recesses)
        seal = (a == g or b == g) or (level in ("top", 0) and pt in (a, b) and (a in trims or b in trims))
        if not seal:
            continue
        i, j = e.verts[0].index, e.verts[1].index
        adj.setdefault(i, []).append(j)
        adj.setdefault(j, []).append(i)
    co = {v.index: v.co.copy() for v in bm.verts}
    nr = {v.index: v.normal.copy() for v in bm.verts}
    bm.free()
    seen = set()
    chains = []
    for s in adj:
        if s in seen:
            continue
        # walk from an end if this piece has one
        start = s
        stack, comp = [s], set()
        while stack:
            v = stack.pop()
            if v in comp:
                continue
            comp.add(v)
            stack += adj[v]
        ends = [v for v in comp if len(adj[v]) == 1]
        start = ends[0] if ends else s
        chain, prev, cur = [start], None, start
        seen.add(start)
        while True:
            nxt = [w for w in adj[cur] if w != prev and w not in seen]
            if not nxt:
                break
            prev, cur = cur, nxt[0]
            seen.add(cur)
            chain.append(cur)
        seen |= comp
        if len(chain) >= 4:
            chains.append(chain)
    if not chains:
        return None
    out = bmesh.new()
    corner_uv(out)
    rad = float(HINTS.get("seal_radius", 0.0045))
    sides = 5 if level == "top" else 4 if level == 0 else 3
    for ch in chains:
        pts = [co[i].copy() for i in ch]
        nrm = [nr[i].copy() for i in ch]
        closed = ch[0] in adj.get(ch[-1], [])
        for _ in range(20):
            new = [p.copy() for p in pts]
            for k in range(len(pts)):
                if not closed and k in (0, len(pts) - 1):
                    continue
                new[k] = pts[k] * 0.5 + (pts[k - 1] + pts[(k + 1) % len(pts)]) * 0.25
            pts = new
        rings = []
        for k, p in enumerate(pts):
            a = pts[(k + 1) % len(pts)] if (closed or k < len(pts) - 1) else p
            b = pts[k - 1] if (closed or k > 0) else p
            tg = (a - b)
            if tg.length < 1e-9:
                tg = Vector((1, 0, 0))
            tg.normalize()
            n = nrm[k] - tg * nrm[k].dot(tg)
            if n.length < 1e-9:
                n = Vector((0, 0, 1))
            n.normalize()
            bi = tg.cross(n)
            c = p + n * (rad * 0.6)
            rings.append([out.verts.new(c + (n * math.cos(2 * math.pi * s_ / sides) + bi * math.sin(2 * math.pi * s_ / sides)) * rad)
                          for s_ in range(sides)])
        segs = len(rings) if closed else len(rings) - 1
        for k in range(segs):
            r0, r1 = rings[k], rings[(k + 1) % len(rings)]
            for s_ in range(sides):
                s2 = (s_ + 1) % sides
                try:
                    f = out.faces.new([r0[s_], r0[s2], r1[s2], r1[s_]])
                    f.material_index = SLOT["trim"]
                except ValueError:
                    pass
        if not closed:
            for ring in (rings[0], rings[-1]):
                try:
                    f = out.faces.new(ring)
                    f.material_index = SLOT["trim"]
                except ValueError:
                    pass
    bmesh.ops.recalc_face_normals(out, faces=out.faces[:])
    corner_uv(out)
    log("level", level, "seals:", len(chains), "chains")
    return new_obj("seal", out)


def glass_seals(body, level):
    """A thin rubber seal over every seam between the glass and the body: a strip 12 mm wide
    lifted 1.5 mm off the seam, so the speckled border of the generated glass is covered."""
    me = body.data
    bm = bmesh.new()
    bm.from_mesh(me)
    g = SLOT["glass"]
    out = bmesh.new()
    corner_uv(out)
    hw = float(HINTS.get("seal_half_width", 0.006))
    n = 0
    for e in bm.edges:
        if len(e.link_faces) != 2:
            continue
        a, b = e.link_faces
        if (a.material_index == g) == (b.material_index == g):
            continue
        nrm = (a.normal + b.normal).normalized()
        v0, v1 = e.verts[0].co, e.verts[1].co
        sd = (v1 - v0).cross(nrm).normalized() * hw
        lift = nrm * 0.0015
        # a little past each end so the pieces overlap into one strip
        dv = (v1 - v0) * 0.08
        q = [out.verts.new(v0 - dv - sd + lift), out.verts.new(v1 + dv - sd + lift), out.verts.new(v1 + dv + sd + lift),
             out.verts.new(v0 - dv + sd + lift)]
        f = out.faces.new(q)
        f.material_index = SLOT["trim"]
        f.normal_update()
        if f.normal.dot(nrm) < 0:
            f.normal_flip()
        n += 1
    bm.free()
    if n == 0:
        out.free()
        return None
    corner_uv(out)
    return new_obj("glass_seal", out)


def lens_cover(body, slot_from, slot_to, offset, name):
    """A clear cover over the lamp faces, lifted off them along their normals."""
    me = body.data
    bm = bmesh.new()
    bm.from_mesh(me)
    keep = set(SLOT[s] for s in slot_from)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index not in keep], context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    if not bm.faces:
        bm.free()
        return None
    bm.normal_update()
    for v in bm.verts:
        v.co += v.normal * offset
    for f in bm.faces:
        f.material_index = SLOT[slot_to]
    corner_uv(bm)
    o = new_obj(name, bm)
    return o


def cabin_parts(geo, level):
    """Dash, two seats, the tunnel and a wheel rim: a simple dark cabin behind the glass."""
    bm = bmesh.new()
    corner_uv(bm)
    ws, bulk, belt, floor = geo["ws_base_y"], geo["bulk_y"], geo["belt_z"], geo["floor_z"]

    def box(cx, cy, cz, sx, sy, sz, mat, rot=0.0, bev=0.02):
        r = bmesh.ops.create_cube(bm, size=1.0)
        vs = r["verts"]
        for v in vs:
            v.co = Vector((v.co.x * sx, v.co.y * sy, v.co.z * sz))
        if rot:
            bmesh.ops.rotate(bm, verts=vs, cent=(0, 0, 0), matrix=Matrix.Rotation(math.radians(rot), 3, "X"))
        bmesh.ops.translate(bm, verts=vs, vec=(cx, cy, cz))
        for f in {f for v in vs for f in v.link_faces}:
            f.material_index = SLOT[mat]
        if bev > 0 and level in ("top", 0):
            es = list({e for v in vs for e in v.link_edges})
            bmesh.ops.bevel(bm, geom=es, offset=bev, segments=2, affect="EDGES", profile=0.5, material=-1)
    seat_y = bulk - 0.42
    for sx in (1, -1):
        x = sx * geo["seat_x"]
        box(x, seat_y - 0.18, floor + 0.10, 0.48, 0.50, 0.16, "leather")
        box(x, seat_y + 0.10, floor + 0.42, 0.48, 0.13, 0.62, "leather", rot=-14.0)
        box(x, seat_y + 0.14, floor + 0.78, 0.26, 0.10, 0.16, "leather", rot=-14.0)
    box(0.0, seat_y - 0.25, floor + 0.08, 0.22, 1.1, 0.22, "interior", bev=0.03)
    box(0.0, ws + 0.30, belt - 0.12, 1.45, 0.42, 0.24, "interior", bev=0.04)
    # the steering wheel rim on the left (driver's) side
    n = 20 if level in ("top", 0) else 12
    c = Vector((geo["seat_x"], ws + 0.62, belt - 0.02))
    tilt = Matrix.Rotation(math.radians(-62), 3, "X")
    ring = []
    for i in range(n):
        a = 2 * math.pi * i / n
        ring.append([bm.verts.new(c + tilt @ Vector((0.185 * math.cos(a) + 0.016 * math.cos(a) * math.cos(b), 0.016 * math.sin(b),
                                                       0.185 * math.sin(a) + 0.016 * math.sin(a) * math.cos(b))))
                     for b in [2 * math.pi * k / 6 for k in range(6)]])
    for i in range(n):
        i2 = (i + 1) % n
        for k in range(6):
            k2 = (k + 1) % 6
            f = bm.faces.new([ring[i][k], ring[i2][k], ring[i2][k2], ring[i][k2]])
            f.material_index = SLOT["leather"]
    bm.normal_update()
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    corner_uv(bm)
    return new_obj("cabin", bm)


def cabin_liner(body, geo, name):
    """The inside of the shell round the cabin: the body faces there, moved in and turned to face in."""
    me = body.data
    bm = bmesh.new()
    bm.from_mesh(me)
    y0, y1 = geo["ws_base_y"] - 0.1, geo["bulk_y"] + 0.05
    drop = []
    for f in bm.faces:
        c = f.calc_center_median()
        ok_ = (y0 < c.y < y1) and c.z > geo["belt_z"] - 0.30 and f.material_index != SLOT["glass"] \
            and f.material_index in (SLOT["paint"], SLOT["gloss_black"], SLOT["satin"])
        if not ok_:
            drop.append(f)
    bmesh.ops.delete(bm, geom=drop, context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.normal_update()
    for v in bm.verts:
        v.co -= v.normal * 0.03
    for f in bm.faces:
        f.normal_flip()
        f.material_index = SLOT["interior"]
    # floor and the rear bulkhead
    hw = geo["inner_half_w"]
    fz, bz = geo["floor_z"], geo["roof_z"] - 0.06
    vs = [bm.verts.new(p) for p in ((-hw, y0 + 0.1, fz), (hw, y0 + 0.1, fz), (hw, y1, fz), (-hw, y1, fz))]
    f = bm.faces.new(vs)
    f.material_index = SLOT["interior"]
    if f.normal.z < 0:
        f.normal_flip()
    corner_uv(bm)
    return new_obj(name, bm)


# --- 5. texture bakes ----------------------------------------------------------------------

def cycles(samples):
    scene.render.engine = "CYCLES"
    scene.cycles.samples = samples
    try:
        prefs = bpy.context.preferences.addons["cycles"].preferences
        prefs.compute_device_type = "METAL"
        prefs.get_devices()
        for d in prefs.devices:
            d.use = True
        scene.cycles.device = "GPU"
    except Exception as e:
        log("bake on CPU:", e)
    scene.world = scene.world or bpy.data.worlds.new("w")
    scene.world.light_settings.distance = 0.5


def bake_image(target, name, size, kind, src=None, samples=1, **kw):
    img = bpy.data.images.new(name, size, size, alpha=False, float_buffer=True)
    img.colorspace_settings.name = "Non-Color"
    added = []
    for m in target.data.materials:
        if m is None or not m.use_nodes:
            continue
        nt = m.node_tree
        nd = nt.nodes.new("ShaderNodeTexImage")
        nd.image = img
        nt.nodes.active = nd
        added.append((nt, nd))
    cycles(samples)
    sel = [target] + ([src] if src else [])
    select_only(sel, target)
    bk = scene.render.bake
    bk.use_selected_to_active = src is not None
    bk.cage_extrusion = 0.02
    bk.max_ray_distance = 0.06
    bk.margin = 16
    bk.target = "IMAGE_TEXTURES"
    bpy.ops.object.bake(type=kind, use_clear=True, **kw)
    arr = gc.image_array(img).copy()
    for nt, nd in added:
        nt.nodes.remove(nd)
    bpy.data.images.remove(img)
    return arr


def blur(arr, mask, radius):
    """Masked box blur, three passes (close to a gaussian), along both axes."""
    def box1(x, r, axis):
        c = np.cumsum(x, axis=axis, dtype=np.float64)
        n = x.shape[axis]
        pad = [(0, 0)] * x.ndim
        pad[axis] = (1, 0)
        c = np.pad(c, pad)
        i = np.arange(n)
        lo = np.clip(i - r, 0, n)
        hi = np.clip(i + r + 1, 0, n)
        return (np.take(c, hi, axis=axis) - np.take(c, lo, axis=axis)).astype(np.float32)
    m = mask.astype(np.float32)
    x = arr * (m[..., None] if arr.ndim == 3 else m)
    for _ in range(3):
        for ax in (0, 1):
            x = box1(x, radius, ax)
            m = box1(m, radius, ax)
    return x / np.maximum(m[..., None] if arr.ndim == 3 else m, 1e-6)


def downsize(arr, size):
    k = arr.shape[0] // size
    if k <= 1:
        return arr
    sh = arr.shape
    return arr.reshape(size, k, size, k, *sh[2:]).mean(axis=(1, 3))


def upsize(arr, size):
    k = size // arr.shape[0]
    if k <= 1:
        return arr
    return np.repeat(np.repeat(arr, k, 0), k, 1)


def save_png(path, arr, mode):
    h, w = arr.shape[:2]
    img = bpy.data.images.new("tmp_save", w, h, alpha=False, float_buffer=False)
    img.colorspace_settings.name = "Non-Color"
    px = np.ones((h, w, 4), np.float32)
    px[:, :, :3] = np.clip(arr[:, :, :3], 0, 1)
    img.pixels.foreach_set(px.ravel())
    s = scene.render.image_settings
    s.file_format = "PNG"
    s.color_mode = mode
    s.color_depth = "8"
    s.compression = 100
    try:
        s.color_management = "OVERRIDE"
        s.view_settings.view_transform = "Standard"
        s.display_settings.display_device = "sRGB"
        s.linear_colorspace_settings.name = "Non-Color"
    except Exception:
        pass
    img.save_render(path, scene=scene)
    bpy.data.images.remove(img)
    log("wrote", os.path.basename(path), os.path.getsize(path))


def body_maps(lod0, hi):
    """Normal (the source's fine detail, lumps filtered out), occlusion (with the
    painted panel gaps) and rough_metal (B dust) in LOD0's layout."""
    N = 2048 if FAST else 4096
    M = 1024 if FAST else 2048
    # masks: R paint, G badge mark, B height (EMIT from a face colour)
    me = lod0.data
    part_slot = np.empty(len(me.polygons), np.int32)
    me.polygons.foreach_get("material_index", part_slot)
    co, ls, lt, lv, le = gc.mesh_arrays(me)
    zc = np.add.reduceat(co[lv][:, 2], ls) / lt
    badge = np.zeros(len(part_slot), np.float32)
    if "badge_zone" in me.attributes:
        badge = face_attr(me, "badge_zone", np.float32)
    col = np.ones((len(part_slot), 4), np.float32)
    col[:, 0] = part_slot == SLOT["paint"]
    col[:, 1] = 0.5 + 0.5 * badge
    col[:, 2] = np.clip(zc / 2.0, 0, 1)
    at = me.attributes.new("bakecol", "FLOAT_COLOR", "FACE")
    at.data.foreach_set("color", col.ravel())
    mm = bpy.data.materials.new("bakemask")
    mm.use_nodes = True
    nt = mm.node_tree
    for nd in list(nt.nodes):
        if nd.type != "OUTPUT_MATERIAL":
            nt.nodes.remove(nd)
    an = nt.nodes.new("ShaderNodeAttribute")
    an.attribute_name = "bakecol"
    an.attribute_type = "GEOMETRY"
    em = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(an.outputs["Color"], em.inputs["Color"])
    nt.links.new(em.outputs["Emission"], next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL").inputs["Surface"])
    mcopy = copy_obj(lod0, "maskbake")
    mcopy.data.materials.clear()
    mcopy.data.materials.append(mm)
    lod0.hide_render = True
    mask = bake_image(mcopy, "mask", M, "EMIT", samples=1)
    lod0.hide_render = False
    bpy.data.objects.remove(mcopy, do_unlink=True)
    me.attributes.remove(me.attributes["bakecol"])
    paint = mask[:, :, 0] > 0.5
    badge_m = mask[:, :, 1] > 0.75
    covered = mask[:, :, 1] > 0.25
    zmap = mask[:, :, 2] * 2.0
    log("mask baked")
    # occlusion on LOD0 among every part of the car
    ao = bake_image(lod0, "ao", M, "AO", samples=24 if FAST else 64)[:, :, 0]
    log("occlusion baked")
    # the source's colour (for the painted panel gaps)
    hi.hide_render = False
    dif = bake_image(lod0, "dif", M, "DIFFUSE", src=hi, samples=1, pass_filter={"COLOR"})
    v = dif[:, :, :3].max(2)
    vb = blur(v, paint, 6)
    gaps = np.clip((vb - v) / np.maximum(vb, 0.02), 0, 1)       # darker than the surroundings: a gap or seam
    gaps = np.where(paint & ~badge_m, np.clip((gaps - 0.12) * 1.6, 0, 0.75), 0.0)
    log("colour baked")
    nrm = bake_image(lod0, "nrm", N, "NORMAL", src=hi, samples=1, normal_space="TANGENT")[:, :, :3]
    hi.hide_render = True
    log("normal baked")
    n = nrm * 2.0 - 1.0
    big = upsize(paint, N) if N != M else paint
    bdg = upsize(badge_m, N) if N != M else badge_m
    # a few texels round each zone too (the zone's rim faces blend into it)
    bdg = blur(bdg.astype(np.float32), np.ones(bdg.shape, bool), 3) > 0.02
    valid = upsize(covered, N) if N != M else covered
    # high pass: the lumps (several centimetres) go, panel lines and vents (millimetres) stay
    r = int(HINTS.get("normal_highpass_px", 14)) * N // 4096
    low = blur(n, valid, max(2, r))
    hp = n - low
    hp[:, :, 2] = 0
    flat = np.zeros_like(n)
    flat[:, :, 2] = 1.0
    out = flat + hp * float(HINTS.get("normal_detail", 1.0))
    # a dead zone keeps the paint calm (and the file small): tiny tilts are dropped
    tilt = np.linalg.norm(out[:, :, :2], axis=2)
    dz = float(HINTS.get("normal_deadzone", 0.035))
    k = np.clip((tilt - dz) / np.maximum(tilt, 1e-6), 0, 1)
    out[:, :, :2] *= k[:, :, None]
    out[bdg] = flat[bdg]
    out[~valid] = flat[~valid]
    out = out / np.linalg.norm(out, axis=2, keepdims=True)
    # the corner texels the extras use: neutral
    cz = int(0.985 * N)
    out[cz:, cz:] = flat[cz:, cz:]
    aoc = np.clip(ao, 0, 1) * (1.0 - gaps)
    aoc[int(0.985 * M):, int(0.985 * M):] = 1.0
    dust = np.clip((0.46 - zmap) / 0.30, 0, 1) ** 1.3 * 0.8
    dust = np.where(paint, dust, 0.0)
    rm = np.stack([np.zeros_like(dust), np.zeros_like(dust), dust], -1)
    rm[int(0.985 * M):, int(0.985 * M):] = 0.0
    for size, tag in ((4096, "4096"), (2048, "2048"), (512, "512")):
        nn = downsize(upsize(out, size), size) if size >= N else downsize(out, size)
        nn = nn / np.maximum(np.linalg.norm(nn, axis=2, keepdims=True), 1e-6)
        save_png(os.path.join(OUT, "%s_normal_%s.png" % (CAR, tag)), nn * 0.5 + 0.5, "RGB")
        a_ = upsize(aoc, size) if size > M else downsize(aoc, size)
        save_png(os.path.join(OUT, "%s_ao_%s.png" % (CAR, tag)), a_[:, :, None].repeat(3, -1), "BW")
        r_ = upsize(rm, size) if size > M else downsize(rm, size)
        save_png(os.path.join(OUT, "%s_rough_metal_%s.png" % (CAR, tag)), r_, "RGB")
    # a picture of the paint mask, the badge mask and the gaps for the record
    gc.save_rgb(os.path.join(WD, "maps_check.png"), np.stack([paint.astype(float), badge_m.astype(float), gaps * 2], -1))


# --- 6. levels and export --------------------------------------------------------------------

def rim_of(w):
    """The rim radius: the generated rim's, at least a believable share of the tyre."""
    return min(max(w["rim_r"], float(HINTS.get("rim_ratio", 0.72)) * w["r"]), w["r"] - 0.075)


def wheel_objects(level, wheels):
    objs = []
    if level == 3 and HINTS.get("lod3_wheel_seg"):
        genwheel.DETAIL[3]["seg"] = int(HINTS["lod3_wheel_seg"])
    for nm in ("wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"):
        w = wheels[nm]
        side = 1 if w["x"] > 0 else -1
        bm = bmesh.new()
        bm.loops.layers.uv.new("UVMap")
        design = HINTS.get("wheel_design", {})
        genwheel.build_wheel(bm, SLOT, w["r"], w["width"], rim_of(w), level, side, spokes=int(design.get("spokes", 7)),
                             split=bool(design.get("split", True)), tread=HINTS.get("tyre_tread"))
        bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-6)
        o = new_obj(nm, bm)
        o.location = (w["x"], w["y"], w["z"])
        objs.append(o)
    return objs


def calipers(wheels, level):
    if level in (2, 3):
        return []
    out = []
    for nm, w in wheels.items():
        side = 1 if w["x"] > 0 else -1
        bm = bmesh.new()
        bm.loops.layers.uv.new("UVMap")
        genwheel.build_caliper(bm, SLOT, w["r"], w["width"], rim_of(w), side)
        o = new_obj("caliper_" + nm, bm)
        o.location = (w["x"], w["y"], w["z"])
        out.append(o)
    return out


def join(objs, name):
    objs = [o for o in objs if o is not None]
    for o in objs:
        o.data.transform(o.matrix_world)
        o.matrix_world = Matrix.Identity(4)
    select_only(objs, objs[0])
    bpy.ops.object.join()
    o = objs[0]
    o.name = name
    o.data.name = name
    return o


def vertex_ao(objs):
    """Vertex colour as the shared shaders read it: R occlusion (baked among all the parts),
    G one minus dust (low on the body), B 1 (a lamp face is all emitter)."""
    for o in objs:
        me = o.data
        if "Col" in me.color_attributes:
            me.color_attributes.remove(me.color_attributes["Col"])
        ca = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
        ca.data.foreach_set("color", np.ones(len(me.vertices) * 4, np.float32))
        me.color_attributes.active_color = ca
    if "--no-vao" not in A:
        cycles(16 if FAST else 32)
        scene.render.bake.target = "VERTEX_COLORS"
        scene.render.bake.use_selected_to_active = False
        hidden = [(o, o.hide_render) for o in scene.objects if o not in objs]
        for o, h in hidden:
            o.hide_render = True
        select_only(objs, objs[0])
        try:
            bpy.ops.object.bake(type="AO", use_clear=True)
        except Exception as e:
            log("vertex occlusion bake failed:", e)
        for o, h in hidden:
            o.hide_render = h
        scene.render.bake.target = "IMAGE_TEXTURES"
    for o in objs:
        me = o.data
        ca = me.color_attributes["Col"]
        c = np.empty(len(me.vertices) * 4, np.float32)
        ca.data.foreach_get("color", c)
        c = c.reshape(-1, 4)
        co = np.empty(len(me.vertices) * 3, np.float32)
        me.vertices.foreach_get("co", co)
        z = co.reshape(-1, 3)[:, 2] + o.matrix_world.translation.z
        ao = np.clip(c[:, 0], 0, 1) if "--no-vao" not in A else np.ones(len(z))
        dust = np.clip((0.42 - z) / 0.32, 0, 1) * 0.6 if o.name == "body" else np.full(len(z), 0.3 if o.name.startswith("wheel") else 0.0)
        c[:, 0] = 0.25 + 0.75 * ao
        c[:, 1] = 1.0 - dust
        c[:, 2] = 1.0
        c[:, 3] = 1.0
        ca.data.foreach_set("color", c.ravel())
        me.attributes.default_color_name = "Col"
        me.attributes.active_color_name = "Col"


def export(objs, path):
    vertex_ao(objs)
    select_only(objs, objs[0])
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_apply=True,
                              export_yup=True, export_materials="EXPORT", export_image_format="NONE",
                              export_texcoords=True, export_normals=True, export_tangents=False,
                              export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_extras=False, export_animations=False)


def geometry(top):
    """Where the cabin, the light bar and the badges go, from the parts of the top body."""
    me = top.data
    co, ls, lt, lv, le = gc.mesh_arrays(me)
    mi = np.empty(len(me.polygons), np.int32)
    me.polygons.foreach_get("material_index", mi)
    cen = np.add.reduceat(co[lv], ls, axis=0) / lt[:, None]
    glass = cen[mi == SLOT["glass"]]
    belt = INFO["belt_z"]
    ws = glass[(glass[:, 2] < belt + 0.15) & (np.abs(glass[:, 0]) < 0.3)]
    ws_base = float(ws[:, 1].min()) if len(ws) else -0.7
    roof_z = float(co[:, 2].max())
    head = cen[np.isin(mi, [SLOT["lights_on"], SLOT["lamp_bowl"]]) | ((mi == SLOT["gloss_black"]) & (cen[:, 1] < co[:, 1].min() + 0.5) & (cen[:, 2] > 0.5))]
    lamp = cen[np.isin(mi, [SLOT["lights_on"], SLOT["lamp_bowl"], SLOT["lens"]])]
    hl = lamp[lamp[:, 0] > 0]
    x_in_h = float(np.percentile(hl[:, 0], 2))
    z_in_h = float(np.median(hl[hl[:, 0] < x_in_h + 0.06, 2]))
    part = face_attr(me, "part") if "part" in me.attributes else np.zeros(len(mi), np.int32)
    tailp = (part == PT["tail"])
    panels = []
    if tailp.any():
        # the lamp area: the tail lamp faces and the dark lens round them, mirrored to both sides
        z_t0 = float(np.median(cen[tailp, 2]))
        area_ = tailp | ((mi == SLOT["gloss_black"]) & (cen[:, 1] > co[:, 1].max() - 0.3) & (np.abs(cen[:, 2] - z_t0) < 0.08)
                         & (np.abs(cen[:, 0]) > 0.2))
        xs_ = np.abs(cen[area_, 0])
        x0, x1 = float(np.percentile(xs_, 5)), float(np.percentile(xs_, 92))
        for sx in (1, -1):
            panels.append({"x0": sx * x0, "x1": sx * x1, "z": z_t0})
    headp = part == PT["head"]
    head_panels = []
    if headp.any():
        for sx in (1, -1):
            hp = cen[headp & (cen[:, 0] * sx > 0) & (cen[:, 1] < co[:, 1].min() + 0.7)]
            if len(hp) > 30:
                xs_ = np.abs(hp[:, 0])
                zlo, zhi = np.percentile(hp[:, 2], [10, 90])
                head_panels.append({"x0": sx * float(np.percentile(xs_, 12)), "x1": sx * float(np.percentile(xs_, 80)),
                                    "z": float(np.median(hp[:, 2])), "z_top": float(zhi - 0.008), "h": float(zhi - zlo)})
    tl = cen[((mi == SLOT["brake"]) | (tailp & (mi == SLOT["gloss_black"]))) & (cen[:, 0] > 0)]
    x_in_t = float(np.percentile(tl[:, 0], 2))
    z_t = float(np.median(tl[:, 2]))
    hw = float(np.percentile(np.abs(co[(co[:, 2] > belt - 0.3) & (co[:, 2] < belt) & (np.abs(co[:, 1] - 0.1) < 0.3), 0]), 90))
    g = {"ws_base_y": ws_base, "bulk_y": ws_base + float(HINTS.get("cabin_len", 1.40)), "belt_z": belt, "floor_z": 0.27,
         "roof_z": roof_z, "seat_x": float(HINTS.get("seat_x", 0.36)), "inner_half_w": hw - 0.09,
         "head_inner_x": x_in_h, "head_inner_z": z_in_h, "tail_inner_x": x_in_t, "tail_z": z_t,
         "y_nose": float(co[:, 1].min()), "y_tail": float(co[:, 1].max()), "tail_panels": panels, "head_panels": head_panels}
    lb = HINTS.get("light_bar", {})
    g["bar_z"] = float(lb["z"]) if lb.get("z") is not None else z_in_h
    g["strip_z"] = float(HINTS.get("tail_strip_z") or z_t)
    log("geometry", {k: (round(v, 3) if isinstance(v, float) else v) for k, v in g.items()})
    return g


def flat_spot(centre, w, h, slot, name):
    """A badge spot on a flat panel facing the tail: UV 0..1, u to the viewer's right, v up."""
    bm = bmesh.new()
    uvl = bm.loops.layers.uv.new("UVMap")
    c = Vector(centre)
    right, up = Vector((-1, 0, 0)), Vector((0, 0, 1))
    vs = [bm.verts.new(c + right * (w * (u - 0.5)) + up * (h * (v - 0.5))) for u, v in ((0, 0), (1, 0), (1, 1), (0, 1))]
    f = bm.faces.new(vs)
    f.material_index = SLOT[slot]
    for l, uv in zip(f.loops, ((0, 0), (1, 0), (1, 1), (0, 1))):
        l[uvl].uv = uv
    f.normal_update()
    if f.normal.y < 0:
        f.normal_flip()
    return new_obj(name, bm)


def extras(level, body, geo, bvh, wheels):
    """Every part added to the body at a level: lamps' covers, light bar, tail strip, badges, liners."""
    ex = []
    if HINTS.get("lower_covers", True) and level != 3:
        ex += lower_covers(bvh, geo, wheels, level)
        # the generated geometry behind the valance and the lip (torn diffuser shards) goes
        me = body.data
        bm = bmesh.new()
        bm.from_mesh(me)
        kill = []
        for f in bm.faces:
            c = f.calc_center_median()
            rc, fc = geo.get("rear_cut"), geo.get("front_cut")
            if rc and c.z < rc[0] and c.y > rc[1] and abs(c.x) < rc[2]:
                kill.append(f)
            elif fc and c.z < fc[0] and c.y < fc[1] and abs(c.x) < fc[2]:
                kill.append(f)
        bmesh.ops.delete(bm, geom=kill, context="FACES")
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
        bm.to_mesh(me)
        bm.free()
        log("level", level, "generated faces behind the covers removed:", len(kill))
    xs = np.linspace(-geo["head_inner_x"] - 0.02, geo["head_inner_x"] + 0.02, 72 if level in ("top", 0) else 30 if level == 1 else 14)
    if not (level == 3 and HINTS.get("lod3_no_light_bar", False)):
        ex.append(strip_light(bvh, xs, geo["bar_z"], True, "blade_light", h=float(HINTS.get("light_bar_h", 0.030)), name="light_bar"))
    xt = np.linspace(-geo["tail_inner_x"] - 0.02, geo["tail_inner_x"] + 0.02, 60 if level in ("top", 0) else 24 if level == 1 else 12)
    if HINTS.get("tail_strip", True) and not (level == 3 and HINTS.get("lod3_no_tail_strip", False)):
        ex.append(strip_light(bvh, xt, geo["strip_z"], False, "tail_light", h=0.014, proud=0.011, depth=0.007, lip=0.005, name="tail_strip"))
    ex.append(round_lamps(bvh, geo, level))
    ex += head_units(bvh, geo, level)
    if level in ("top", 0, 1):
        if HINTS.get("head_rebuild", True):
            ex.append(lens_cover(body, ["lens"], "lamp_lens", 0.016, "head_lens"))
        else:
            ex.append(lens_cover(body, ["lights_on", "lamp_bowl"], "lamp_lens", 0.004, "head_lens"))
        if HINTS.get("glass_seals", False):
            ex.append(glass_seals(body, level))
    if HINTS.get("seal_tubes", True) and level in ("top", 0, 1):
        ex.append(seal_tubes(body, geo, level))
        ex.append(lens_cover(body, ["brake"], "tail_lens", 0.003, "tail_cover"))
    if level != 3:
        for b in geo["spots"]:
            if b.get("plate") and geo.get("plate"):
                ex.append(flat_spot(geo["plate"], 0.24, 0.12, b["slot"], b["slot"]))
            else:
                ex.append(spot(bvh, b["centre"], b["out"], b["w"], b["h"], b["slot"], name=b["slot"]))
        for nm, w in wheels.items():
            ex.append(arch_liner(w, "arch_" + nm))
    if level in ("top", 0, 1, 2):
        ex.append(cabin_liner(body, geo, "liner"))
    ex += calipers(wheels, level)
    return [e for e in ex if e is not None]


def _fit2(a, b, y):
    """Least squares y = c0 + c1 a + c2 b + c3 a^2 + c4 a^4 (a smooth panel: curved across,
    straight up its height, so it never curls over at its edges)."""
    A = np.stack([np.ones_like(a), a, b, a * a, a ** 4], 1)
    c, *_ = np.linalg.lstsq(A, y, rcond=None)
    return lambda aa, bb: c[0] + c[1] * aa + c[2] * bb + c[3] * aa * aa + c[4] * aa ** 4


def _sample(bvh, pts, direction):
    out = []
    for p in pts:
        loc, nrm = ray_hit(bvh, p, direction, 8.0)
        out.append(None if loc is None else (loc.x, loc.y, loc.z))
    return out


def _slab(bm, grid, inward, thick, mat):
    """A closed panel from a grid of outer points (rows x cols of Vectors): the outer sheet,
    an inner sheet `thick` along `inward`, and the rim between them (no open edge)."""
    R, C = len(grid), len(grid[0])
    outer = [[bm.verts.new(grid[r][c]) for c in range(C)] for r in range(R)]
    inner = [[bm.verts.new(grid[r][c] + inward * thick) for c in range(C)] for r in range(R)]
    faces = []
    for r in range(R - 1):
        for c in range(C - 1):
            faces.append(bm.faces.new([outer[r][c], outer[r][c + 1], outer[r + 1][c + 1], outer[r + 1][c]]))
            faces.append(bm.faces.new([inner[r][c], inner[r + 1][c], inner[r + 1][c + 1], inner[r][c + 1]]))
    rim = [(outer[0][c], inner[0][c]) for c in range(C)] + [(outer[r][C - 1], inner[r][C - 1]) for r in range(1, R)] + \
          [(outer[R - 1][c], inner[R - 1][c]) for c in range(C - 2, -1, -1)] + [(outer[r][0], inner[r][0]) for r in range(R - 2, 0, -1)]
    for i in range(len(rim)):
        a, b = rim[i], rim[(i + 1) % len(rim)]
        faces.append(bm.faces.new([a[0], b[0], b[1], a[1]]))
    for f in faces:
        f.material_index = SLOT[mat]
    return outer


def _box(bm, centre, size, mat, rot=None):
    r = bmesh.ops.create_cube(bm, size=1.0)
    for v in r["verts"]:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
        if rot is not None:
            v.co = rot @ v.co
        v.co += Vector(centre)
    for f in {f for v in r["verts"] for f in v.link_faces}:
        f.material_index = SLOT[mat]


def _tube(bm, centre, axis_len, radius, n, mats):
    """An exhaust tip along +Y (car space): outer shell, lip and a dark recessed inside, closed."""
    cx, cy, cz = centre
    ring = lambda y, r: [bm.verts.new((cx + r * math.cos(2 * math.pi * i / n), y, cz + r * math.sin(2 * math.pi * i / n))) for i in range(n)]
    back = ring(cy - axis_len, radius)
    front = ring(cy, radius)
    lip = ring(cy, radius * 0.82)
    inner = ring(cy - 0.05, radius * 0.82)
    def band(a, b, mat):
        for i in range(n):
            j = (i + 1) % n
            f = bm.faces.new([a[i], a[j], b[j], b[i]])
            f.material_index = SLOT[mat]
    band(back, front, mats[0])
    band(front, lip, mats[0])
    band(lip, inner, mats[1])
    for cap, mat in ((back, mats[0]), (inner, mats[1])):
        f = bm.faces.new(cap)
        f.material_index = SLOT[mat]


def lower_covers(bvh, geo, wheels, level):
    """Modelled lower edges where the generated geometry is torn: a rear valance with a clean
    straight diffuser (fins), exhaust tips and a flat plate panel; a front lip; side skirts.
    Each is a smooth panel fitted to the generated surface and set just outside it, closed."""
    out = []
    yt, yn = geo["y_tail"], geo["y_nose"]
    yf, yr = wheels["wheel_fl"]["y"], wheels["wheel_rl"]["y"]
    hw = geo["inner_half_w"] + 0.09
    r_w = wheels["wheel_fl"]["r"]
    tz = min(geo["tail_z"], geo["strip_z"])
    # --- rear valance: from just above the lowest rear skin up to below the lamps
    xs = np.linspace(-0.8 * hw, 0.8 * hw, 17)
    zs_all = np.linspace(0.08, tz, 24)
    pts = [Vector((x, 6.0, z)) for z in zs_all for x in xs]
    hits = _sample(bvh, pts, Vector((0, -1, 0)))
    good = [h for h in hits if h is not None and h[1] > yt - 0.45]
    if len(good) > 40:
        good = np.array(good)
        z_bot = float(np.percentile(good[:, 2], 3)) + 0.02
        # a lower valance, not a wall: at most valance_h tall, and below the lamps
        z_top = min(tz - float(HINTS.get("valance_gap", 0.10)), z_bot + float(HINTS.get("valance_h", 0.17)))
        sel = (good[:, 2] >= z_bot) & (good[:, 2] <= z_top)
        if sel.sum() > 20 and z_top - z_bot > 0.12:
            fy = _fit2(good[sel, 0], good[sel, 2], good[sel, 1])
            # the panel stands just outside the furthest skin (its hits are all inside it)
            lift = float(np.percentile(good[sel, 1] - fy(good[sel, 0], good[sel, 2]), 90)) + 0.006
            n_x = 17 if level in ("top", 0, 1) else 9
            gx = np.linspace(-0.8 * hw, 0.8 * hw, n_x)
            gz = np.linspace(z_bot, z_top, 5 if level in ("top", 0, 1) else 3)
            bm = bmesh.new()
            corner_uv(bm)
            grid = [[Vector((x, min(float(fy(x, z)) + lift, yt - 0.004), z)) for x in gx] for z in gz]
            _slab(bm, grid, Vector((0, -1, 0)), 0.08, "satin")
            # its floor under the car (hides the underside's torn edge)
            yb = min(float(fy(0.0, z_bot)) + lift, yt - 0.004)
            geo["rear_cut"] = (z_top - 0.01, float(np.min([fy(x, z_top) for x in gx])) + lift - 0.45, 0.8 * hw)
            _box(bm, (0.0, yb - 0.22, z_bot - 0.005), (1.6 * hw, 0.44, 0.012), "satin")
            # diffuser: straight fins under the valance
            nf = 7 if level in ("top", 0, 1) else 3
            for i in range(nf):
                x = (i - (nf - 1) / 2) * (1.2 * hw / (nf - 1))
                _box(bm, (x, yb - 0.16, z_bot + 0.05), (0.012, 0.34, 0.10), "gloss_black")
            # exhaust tips: two, through the valance
            for sx in ((-1, 1) if level != 3 else ()):
                ex_x = sx * 0.55 * hw
                yy = min(float(fy(ex_x, z_bot + 0.08)) + lift, yt - 0.03)
                _tube(bm, (ex_x, yy + 0.03, z_bot + 0.08), 0.10, 0.042, 20 if level in ("top", 0) else 10, ("metal", "gloss_black"))
            # a flat plate panel on the valance (the plate badge sits on it)
            pz = float(np.clip(z_top - 0.09, z_bot + 0.10, z_top - 0.06))
            py = min(float(fy(0.0, pz)) + lift, yt - 0.004) + 0.006
            _box(bm, (0.0, py, pz), (0.40, 0.012, 0.13), "gloss_black")
            geo["plate"] = (0.0, py + 0.007, pz)
            corner_uv(bm)
            out.append(new_obj("rear_valance", bm))
    # --- front lip
    xs = np.linspace(-0.8 * hw, 0.8 * hw, 17)
    pts = [Vector((x, -6.0, z)) for z in np.linspace(0.06, 0.40, 18) for x in xs]
    hits = [h for h in _sample(bvh, pts, Vector((0, 1, 0))) if h is not None and h[1] < yn + 0.45]
    if len(hits) > 40:
        good = np.array(hits)
        z_bot = float(np.percentile(good[:, 2], 3)) + 0.01
        z_top = z_bot + 0.07
        sel = (good[:, 2] >= z_bot - 0.01) & (good[:, 2] <= z_top + 0.03)
        if sel.sum() > 15:
            fy = _fit2(good[sel, 0], good[sel, 2], good[sel, 1])
            lift = float(np.percentile(good[sel, 1] - fy(good[sel, 0], good[sel, 2]), 10)) - 0.006
            gx = np.linspace(-0.8 * hw, 0.8 * hw, 17 if level in ("top", 0, 1) else 9)
            gz = np.linspace(z_bot, z_top, 3)
            bm = bmesh.new()
            corner_uv(bm)
            grid = [[Vector((x, max(float(fy(x, z)) + lift, yn + 0.004), z)) for x in gx] for z in gz]
            _slab(bm, grid, Vector((0, 1, 0)), 0.06, "satin")
            yb = max(float(fy(0.0, z_bot)) + lift, yn + 0.004)
            geo["front_cut"] = (z_top - 0.01, float(np.max([fy(x, z_top) for x in gx])) + lift + 0.35, 0.8 * hw)
            _box(bm, (0.0, yb + 0.16, z_bot - 0.004), (1.6 * hw, 0.32, 0.012), "satin")
            corner_uv(bm)
            out.append(new_obj("front_lip", bm))
    # --- side skirts, between the wheels
    for sx in (1, -1):
        ys = np.linspace(yf + r_w + 0.12, yr - r_w - 0.12, 15)
        pts = [Vector((sx * 4.0, y, z)) for z in np.linspace(0.06, 0.35, 16) for y in ys]
        hits = [h for h in _sample(bvh, pts, Vector((-sx, 0, 0))) if h is not None and abs(h[0]) > 0.6 * hw]
        if len(hits) < 30:
            continue
        good = np.array(hits)
        z_bot = float(np.percentile(good[:, 2], 3)) + 0.01
        z_top = z_bot + 0.08
        sel = (good[:, 2] >= z_bot - 0.01) & (good[:, 2] <= z_top + 0.03)
        if sel.sum() < 12:
            continue
        fx = _fit2(good[sel, 1], good[sel, 2], good[sel, 0])
        lift = (np.percentile(sx * (good[sel, 0] - fx(good[sel, 1], good[sel, 2])), 90) + 0.006) * sx
        gy = np.linspace(ys[0], ys[-1], 13 if level in ("top", 0, 1) else 7)
        gz = np.linspace(z_bot, z_top, 3)
        bm = bmesh.new()
        corner_uv(bm)
        grid = [[Vector((float(fx(y, z)) + lift, y, z)) for y in gy] for z in gz]
        _slab(bm, grid, Vector((-sx, 0, 0)), 0.03, "satin")
        corner_uv(bm)
        out.append(new_obj("skirt_%s" % ("left" if sx > 0 else "right"), bm))
    for o in out:
        me = o.data
        bm = bmesh.new()
        bm.from_mesh(me)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        bm.to_mesh(me)
        bm.free()
    return out


def badge_spots(geo, bvh):
    """Badge slots: where the generated marks were, and where the maker's marks go."""
    sp = []
    tail_marks = [b for b in INFO["badges"] if abs(b["centre"][0]) < 0.08 and b["centre"][1] > 1.5]
    deck = [b for b in tail_marks if b["normal"][2] > 0.5]
    face = [b for b in tail_marks if b["normal"][2] <= 0.5]
    zs = geo["strip_z"]
    # the emblem: nose centre above the light bar, and where the tail deck crest was
    sp.append({"slot": "badge_emblem", "centre": (0.0, geo["y_nose"], geo["bar_z"] + 0.07), "out": (0, -1, 0), "w": 0.075, "h": 0.075})
    if deck:
        c = deck[0]["centre"]
        sp.append({"slot": "badge_emblem", "centre": tuple(c), "out": tuple(deck[0]["normal"]), "w": 0.07, "h": 0.07})
    # the wordmark where the tail face crest was (else under the strip), the model mark at the right
    wz = face[0]["centre"][2] if face else zs - 0.07
    if face and abs(wz - zs) < 0.06:
        wz = zs - 0.07
    sp.append({"slot": "badge_wordmark", "centre": (0.0, geo["y_tail"], wz), "out": (0, 1, 0), "w": 0.24, "h": 0.12})
    sp.append({"slot": "badge_model", "centre": (-0.40, geo["y_tail"], wz), "out": (0, 1, 0), "w": 0.15, "h": 0.075})
    pz = float(HINTS.get("plate_z", 0.42))
    sp.append({"slot": "badge_plate", "centre": (0.0, geo["y_tail"], pz), "out": (0, 1, 0), "w": 0.36, "h": 0.18, "plate": True})
    return sp


def removed_marks(lod0):
    me = lod0.data
    co, ls, lt, lv, le = gc.mesh_arrays(me)
    cen = np.add.reduceat(co[lv], ls, axis=0) / lt[:, None]
    uv = np.empty(len(me.loops) * 2, np.float32)
    me.uv_layers[0].data.foreach_get("uv", uv)
    uv = uv.reshape(-1, 2)
    fuv = np.add.reduceat(uv, ls, axis=0) / lt[:, None]
    mi = np.empty(len(me.polygons), np.int32)
    me.polygons.foreach_get("material_index", mi)
    out = []
    zone = face_attr(me, "badge_zone", np.float32) > 0.5 if "badge_zone" in me.attributes else np.zeros(len(mi), bool)
    # a face deep in the zone: every neighbour in the zone too, and the biggest of the nearest
    pairs = gc.face_pairs(me)
    edge_of_zone = np.zeros(len(mi), bool)
    cross = zone[pairs[:, 0]] != zone[pairs[:, 1]]
    edge_of_zone[pairs[cross].ravel()] = True
    deep = zone & ~edge_of_zone & (mi == SLOT["paint"])
    ar = np.zeros(len(mi))
    tri = lv.reshape(-1, 3) if (lt == 3).all() else None
    if tri is not None:
        ar = np.linalg.norm(np.cross(co[tri[:, 1]] - co[tri[:, 0]], co[tri[:, 2]] - co[tri[:, 0]]), axis=1) / 2
    for b in INFO["badges"]:
        c = np.array(b["centre"])
        d = np.linalg.norm(cen - c, axis=1)
        d[~deep] = 1e9
        near = np.argsort(d)[:6]
        near = near[d[near] < 0.06]
        if len(near) == 0:
            continue
        f = int(near[np.argmax(ar[near])])
        u, v = float(fuv[f, 0]), 1.0 - float(fuv[f, 1])
        h = 0.0007
        out.append({"centre": [round(x, 3) for x in b["centre"]], "uv": [u - h, v - h, u + h, v + h]})
    return out


def main():
    global MATS
    bpy.ops.wm.open_mainfile(filepath=os.path.join(WD, "prep.blend"))
    global scene
    scene = bpy.context.scene
    MATS = mats()
    src = bpy.data.objects["gen_src"]
    wheels = INFO["wheels"]
    # 2a. split off the wheels, flatten badge marks; the bake source keeps the source material
    hi = body_from_source(src)
    bpy.data.objects.remove(src, do_unlink=True)
    log("source without wheels", len(hi.data.polygons), "faces")
    body = copy_obj(hi, "body_clean")
    hi.hide_render = True
    hi.hide_viewport = False
    me = body.data
    # badge zones stay flat in the normal map
    part = face_attr(me, "part")
    bz = me.attributes.new("badge_zone", "FLOAT", "FACE")
    bz.data.foreach_set("value", (part == PT["badge"]).astype(np.float32))
    clean_topology(body)
    assign_slots(body)
    # 4. lumps out, creases kept
    if HINTS.get("surface_filter", "fair") == "bilateral":
        denoise(body.data)
    else:
        fair(body.data, iters=int(HINTS.get("fair_iters", 400)), crease_deg=float(HINTS.get("fair_crease_deg", 80)))
    relax_borders(body.data)
    # 6. the top model, its UV layout, the levels from it
    protect_group(body)
    top = copy_obj(body, "body_top")
    decimate(top, BODY_TARGET["top"])
    log("top body", tri_count([top]))
    smart_uv(top)
    log("uv done")
    body_clean = body
    body_clean.hide_render = True
    shade(body_clean)
    shade(top)
    proxy = normal_proxy(body_clean)
    log("normal proxy", tri_count([proxy]))
    transfer_normals(top, proxy)
    bvh = BVHTree.FromObject(top, bpy.context.evaluated_depsgraph_get())
    geo = geometry(top)
    # the light bar and tail strip sit on the upright nose and tail faces, not on a lip
    # that faces the sky: step down from the lamps' height until the skin faces forward
    for key, y0, d in (("bar_z", -4.0, 1.0), ("strip_z", 4.0, -1.0)):
        z0 = geo[key]
        for k in range(0, 30):
            z = z0 - 0.01 * k
            loc, nrm = ray_hit(bvh, (0.0, y0, z), (0, d, 0), 8.0)
            if loc is not None and -nrm.y * d > float(HINTS.get("bar_face_min", 0.85)):
                geo[key] = z
                break
        log("%s: %.3f m (lamps at %.3f)" % (key, geo[key], z0))
    geo["spots"] = badge_spots(geo, bvh)
    BUILD["geometry"] = {k: v for k, v in geo.items() if k not in ("spots", "tail_panels", "head_panels")}
    BUILD["spots"] = geo["spots"]
    bodies = {"top": top}
    for lv_ in (0, 1, 2, 3):
        b = copy_obj(top, "body_%s" % lv_)
        b = decimate(b, BODY_TARGET[lv_], keep_mirrors=(lv_ == 3)) or b
        if tri_count([b]) > BODY_TARGET[lv_] * 1.15:
            # the UV seams hold the decimator back: decimate the clean body and take the top's UVs
            bpy.data.objects.remove(b, do_unlink=True)
            b = copy_obj(body_clean, "body_%s" % lv_)
            decimate(b, BODY_TARGET[lv_])
            transfer_uv(top, b)
        shade(b)
        transfer_normals(b, proxy)
        bodies[lv_] = b
        log("body", lv_, tri_count([b]))
    for b in bodies.values():
        b.hide_render = True
    # reflection waviness of the hood and a door: the source brought to LOD0's density (before)
    # against LOD0 as shipped (after)
    regs = wave_regions(geo, wheels)
    base = copy_obj(hi, "before")
    base.hide_render = True
    base.data.materials.clear()
    decimate(base, BODY_TARGET[0])
    base.data.shade_smooth()
    wav = {}
    for nm_, reg in regs.items():
        pb, nb = mesh_corner_normals(base)
        pa, na = mesh_corner_normals(bodies[0])
        wav[nm_] = {"before": waviness(pb, nb, reg), "after": waviness(pa, na, reg), "region": reg}
    BUILD["waviness"] = wav
    log("waviness (deg) before -> after:", {k: (round(v["before"] or -1, 2), round(v["after"] or -1, 2)) for k, v in wav.items()})
    zdir = os.path.join(gc.U, "build-gen", CAR)
    os.makedirs(zdir, exist_ok=True)
    try:
        zebra_sheet([base, bodies[0]], os.path.join(zdir, "zebra_before_after.png"), (0.0, -0.6, 0.7))
    except Exception as e:
        log("zebra sheet failed:", e)
    for b in bodies.values():
        b.hide_render = True
    bpy.data.objects.remove(base, do_unlink=True)
    # where the generated marks were, in LOD0's UV (Godot's UV: v from the top), for the test
    BUILD["removed_marks"] = removed_marks(bodies[0])
    # 5. bake on LOD0 with its wheels and cabin as occluders
    lod0 = bodies[0]
    lod0.hide_render = False
    occ = wheel_objects(0, wheels) + [cabin_parts(geo, 0)]
    if "--no-bake" not in A:
        body_maps(lod0, hi)
    for o in occ:
        bpy.data.objects.remove(o, do_unlink=True)
    # 7. levels
    for level in LEVELS:
        b = bodies[level]
        b.hide_render = False
        ex = extras(level, b, geo, bvh, wheels)
        # the whole level within its triangle budget: the body gives way to the extras, cabin and wheels
        cab = cabin_parts(geo, level) if level in ("top", 0, 1) else None
        ws = wheel_objects(level, wheels)
        others = tri_count(ex + ws + ([cab] if cab else []))
        budget = LEVEL_TARGET[level] - others
        for _try in range(3):
            if tri_count([b]) <= budget:
                break
            b = decimate(b, budget, keep_mirrors=(level == 3)) or b
            shade(b)
            transfer_normals(b, proxy)
            log("level", level, "body brought to", tri_count([b]))
        body_full = join([b] + ex, "body")
        if "badge_zone" in body_full.data.attributes:
            body_full.data.attributes.remove(body_full.data.attributes["badge_zone"])
        for nm_ in ("cls", "part", "rough", "metal", "base_rgb"):
            if nm_ in body_full.data.attributes:
                body_full.data.attributes.remove(body_full.data.attributes[nm_])
        body_full.vertex_groups.clear()
        parts = [body_full]
        if cab is not None:
            parts.append(cab)
        for w in ws:
            w.data.shade_smooth()
            w.data.set_sharp_from_angle(angle=math.radians(35))
        parts += ws
        n = tri_count(parts)
        export(parts, os.path.join(OUT, FILES[level]))
        BUILD["levels"][str(level)] = {"tris": n, "file": FILES[level], "bytes": os.path.getsize(os.path.join(OUT, FILES[level])),
                                     "parts": {o.name: tri_count([o]) for o in parts}}
        log("LEVEL", level, "tris", n, BUILD["levels"][str(level)]["parts"])
        if level == 0:
            bpy.ops.wm.save_as_mainfile(filepath=os.path.join(WD, "lod0.blend"), copy=True)
            if "--sheet" in A:
                for o in scene.objects:
                    o.hide_render = o not in parts
                gc.render_sheet(os.path.join(WD, "build_lod0.png"), colour="MATERIAL")
        for o in parts:
            bpy.data.objects.remove(o, do_unlink=True)
    BUILD["wheels"] = wheels
    BUILD["dimensions"] = INFO["dimensions"]
    BUILD["seconds"] = time.time() - T0
    json.dump(BUILD, open(os.path.join(WD, "build.json"), "w"), indent=1)
    log("build done")


MATS = []
if not os.environ.get("GEN_NO_MAIN"):
    main()
