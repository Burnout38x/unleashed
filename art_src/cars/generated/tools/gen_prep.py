"""Step 1 of the generated car pipeline: orient, scale, ground and read the mesh.

blender -b --factory-startup -P gen_prep.py -- <src_id>

Reads art_src/cars/generated/<src_id>/<src_id>.glb (untrusted data: only
Blender's importer touches it), puts it in car space (nose -Y, ground z 0,
centred, real length), samples its textures per face and labels every face
(paint, dark trim, glass, red lamp, bright lamp or chrome, wheel metal), finds
the four wheels by their metal and the ground, and writes
work/<src_id>/prep.blend (the oriented mesh with a face attribute "cls") and
work/<src_id>/prep.json (wheels, dimensions, symmetry, class areas).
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
from mathutils.kdtree import KDTree
import gencommon as gc

CLS = ["paint", "dark", "glass", "red", "bright", "metal", "grey"]
P_, DARK, GLASS, RED, BRIGHT, METAL, GREY = range(7)


PARTS = ["paint", "glass", "roof", "satin", "gloss", "grille", "head", "tail", "wheel", "badge", "metal", "mirror"]
(PT_PAINT, PT_GLASS, PT_ROOF, PT_SATIN, PT_GLOSS, PT_GRILLE, PT_HEAD, PT_TAIL, PT_WHEEL, PT_BADGE, PT_METAL,
 PT_MIRROR) = range(len(PARTS))


def grow(mask, pairs, allowed, rings):
    m = mask.copy()
    for _ in range(rings):
        a, b = pairs[:, 0], pairs[:, 1]
        add = np.zeros_like(m)
        add[b[m[a]]] = True
        add[a[m[b]]] = True
        m = m | (add & allowed)
    return m


def comp_stats(lab_c, mask, area, cen):
    ids = np.unique(lab_c[mask])
    idx = np.searchsorted(ids, lab_c[mask])
    n = len(ids)
    ar = np.bincount(idx, weights=area[mask], minlength=n)
    lo = np.full((n, 3), 1e9)
    hi = np.full((n, 3), -1e9)
    np.minimum.at(lo, idx, cen[mask])
    np.maximum.at(hi, idx, cen[mask])
    mc = np.stack([np.bincount(idx, weights=cen[mask][:, k] * area[mask], minlength=n) for k in range(3)], 1) / np.maximum(ar, 1e-12)[:, None]
    return ids, ar, lo, hi, mc


def segment(me, tri, co, cen, fn, area, lab, pairs, wheels, dims, hints, metal, rough, hsv, dchroma, vr):
    n = len(tri)
    height = dims[2]
    belt = float(hints.get("belt_z_frac", 0.62)) * height
    y_nose, y_tail = co[:, 1].min(), co[:, 1].max()
    lab_s = gc.majority_smooth(lab, pairs, 7, iters=2)
    part = np.full(n, PT_PAINT, np.int64)
    # the wheels: everything inside each tyre's cylinder (and the brake behind it)
    wheel = np.zeros(n, bool)
    for w in wheels.values():
        sx = 1 if w["x"] > 0 else -1
        rad = np.hypot(cen[:, 1] - w["y"], cen[:, 2] - w["z"])
        ax = cen[:, 0] * sx
        wheel |= (rad < w["r"] + float(hints.get("arch_cut", 0.028))) & (ax > w["x_in"] - 0.12) & (ax < w["x_out"] + 0.03)
    part[wheel] = PT_WHEEL
    # badge like marks: small islands of non paint on paint, before smoothing
    np_raw = (lab != P_) & ~wheel
    lc = gc.components(n, pairs, np_raw)
    ids, ar, lo, hi, mc = comp_stats(lc, np_raw, area, cen)
    ext = np.linalg.norm(hi - lo, axis=1)
    # paint share of each island's border
    a, b = pairs[:, 0], pairs[:, 1]
    cross = np_raw[a] != np_raw[b]
    inner = np.where(np_raw[a[cross]], a[cross], b[cross])
    outer = np.where(np_raw[a[cross]], b[cross], a[cross])
    ci = np.searchsorted(ids, lc[inner])
    border = np.bincount(ci, minlength=len(ids)).astype(float)
    border_paint = np.bincount(ci, weights=(lab[outer] == P_).astype(float), minlength=len(ids))
    share = border_paint / np.maximum(border, 1)
    # the island's main colour class: a mark is chrome, silver or bright, not a dark gap
    bright_share = np.bincount(np.searchsorted(ids, lc[np_raw]), weights=area[np_raw] * np.isin(lab[np_raw], [BRIGHT, METAL, GREY, RED]) * (hsv[np_raw, 2] > 0.22),
                               minlength=len(ids)) / np.maximum(ar, 1e-12)
    compact = ar / np.maximum(ext * ext, 1e-9)
    # a mark stands out from the paint: in colour or in brightness
    m_idx = np.searchsorted(ids, lc[np_raw])
    con_face = np.maximum(dchroma[np_raw] / 0.12, np.abs(np.log(np.maximum(vr[np_raw], 1e-3))) / 0.5)
    contrast = np.bincount(m_idx, weights=area[np_raw] * con_face, minlength=len(ids)) / np.maximum(ar, 1e-12)
    small = (ar < float(hints.get("badge_area_max", 0.012))) & (ext < float(hints.get("badge_extent_max", 0.2))) \
        & (ext > 0.025) & (share > 0.9) & (bright_share > 0.5) & (compact > float(hints.get("badge_compact_min", 0.05))) \
        & (contrast > float(hints.get("badge_contrast_min", 1.0)))
    # every other small island on the paint is texture noise or a painted gap: it becomes paint
    absorb_ids = ids[(ar < 0.02) & (share > 0.85) & ~small]
    cap = int(hints.get("badge_max", 30))
    if small.sum() > cap:
        # the strongest marks only: the rest are texture noise
        score = np.where(small, contrast * np.sqrt(ar), -1.0)
        small = np.zeros_like(small)
        small[np.argsort(-score)[:cap]] = True
    badge_ids = ids[small]
    badge = np.isin(lc, badge_ids) & np_raw
    badge_list = []
    for k in np.where(small)[0]:
        m_ = lc == ids[k]
        nrm = (fn[m_] * area[m_, None]).sum(0)
        nrm = nrm / max(np.linalg.norm(nrm), 1e-9)
        badge_list.append({"centre": mc[k].tolist(), "normal": nrm.tolist(), "extent": float(ext[k]), "area": float(ar[k])})
    for e in hints.get("badges_extra", []):
        c = np.array(e["centre"], float)
        m_ = np.linalg.norm(cen - c, axis=1) < float(e["extent"]) / 2
        badge |= m_ & ~wheel
        nrm = (fn[m_] * area[m_, None]).sum(0) if m_.any() else np.array([0, 1.0, 0])
        nrm = nrm / max(np.linalg.norm(nrm), 1e-9)
        badge_list.append({"centre": c.tolist(), "normal": nrm.tolist(), "extent": float(e["extent"]), "area": float(area[m_].sum()), "hint": True})
    badge = grow(badge, pairs, ~wheel, 3)
    part[badge] = PT_BADGE
    absorbed = np.isin(lc, absorb_ids) & np_raw & ~badge
    lab = lab.copy()
    lab[absorbed] = P_
    gc.log("badge like marks", len(badge_list), [(round(bl["centre"][0], 2), round(bl["centre"][1], 2), round(bl["centre"][2], 2), round(bl["extent"], 3)) for bl in badge_list])
    lab_s = gc.majority_smooth(lab, pairs, 7, iters=2)
    nonp = (lab_s != P_) & ~wheel & ~badge
    # the greenhouse: big non paint regions above the belt; small lateral ones are mirrors
    gh = nonp & (cen[:, 2] > belt) & (cen[:, 1] > y_nose + float(hints.get("glass_front_m", 1.0))) \
        & (cen[:, 1] < y_tail - float(hints.get("glass_rear_m", 0.45)))
    lc = gc.components(n, pairs, gh)
    ids, ar, lo, hi, mc = comp_stats(lc, gh, area, cen)
    glass_ids = ids[ar > 0.05]
    glass = np.isin(lc, glass_ids) & gh
    mirror = nonp & (cen[:, 2] > belt - 0.1) & ~glass & (np.abs(cen[:, 0]) > 0.75 * dims[0] / 2) \
        & (cen[:, 1] > y_nose + 1.0) & (cen[:, 1] < 0.0)
    part[glass] = PT_GLASS
    part[mirror] = PT_MIRROR
    # holes in the glass (painted reflections read as dark trim): islands bordered by glass become glass
    hole = gh & ~glass
    lc2 = gc.components(n, pairs, hole)
    if hole.any():
        ids2, ar2, lo2, hi2, mc2 = comp_stats(lc2, hole, area, cen)
        a, b = pairs[:, 0], pairs[:, 1]
        cr2 = hole[a] != hole[b]
        inn = np.where(hole[a[cr2]], a[cr2], b[cr2])
        out = np.where(hole[a[cr2]], b[cr2], a[cr2])
        ci2 = np.searchsorted(ids2, lc2[inn])
        tot = np.bincount(ci2, minlength=len(ids2)).astype(float)
        gl = np.bincount(ci2, weights=glass[out].astype(float), minlength=len(ids2))
        fill = ids2[(gl / np.maximum(tot, 1) > 0.6) & (ar2 < 0.2)]
        glass |= np.isin(lc2, fill) & hole
        part[glass] = PT_GLASS
    # paint coloured islands inside the windows (a light car's reflections) are glass too
    pis = (lab_s == P_) & (cen[:, 2] > belt) & ~wheel
    lc3 = gc.components(n, pairs, pis)
    if pis.any() and glass.any():
        ids3, ar3, lo3, hi3, mc3 = comp_stats(lc3, pis, area, cen)
        a, b = pairs[:, 0], pairs[:, 1]
        cr3 = pis[a] != pis[b]
        inn = np.where(pis[a[cr3]], a[cr3], b[cr3])
        out = np.where(pis[a[cr3]], b[cr3], a[cr3])
        ci3 = np.searchsorted(ids3, lc3[inn])
        tot = np.bincount(ci3, minlength=len(ids3)).astype(float)
        gl = np.bincount(ci3, weights=glass[out].astype(float), minlength=len(ids3))
        fill = ids3[(gl / np.maximum(tot, 1) > 0.6) & (ar3 < 0.4)]
        add = np.isin(lc3, fill) & pis
        glass |= add
        part[add] = PT_GLASS
        gc.log("paint islands in the windows made glass:", int(add.sum()), "faces")
    # no mark is taken off a mirror (flattening would melt the mirror into the door)
    if mirror.any():
        mk = KDTree(int(mirror.sum()))
        for i, p_ in enumerate(cen[mirror]):
            mk.insert(p_, i)
        mk.balance()
        kept = []
        for bl in badge_list:
            if mk.find(bl["centre"])[2] < bl["extent"] / 2 + 0.08:
                m_ = badge & (np.linalg.norm(cen - np.array(bl["centre"]), axis=1) < bl["extent"] / 2 + 0.05)
                badge &= ~m_
                part[m_] = PT_MIRROR
            else:
                kept.append(bl)
        badge_list[:] = kept
    zt = cen[glass, 2].max() if glass.any() else height
    roof = glass & (fn[:, 2] > float(hints.get("roof_nz", 0.95))) & (cen[:, 2] > zt - float(hints.get("roof_drop", 0.07)))
    part[roof] = PT_ROOF
    # head lamps
    front = cen[:, 1] < y_nose + 0.85
    hz = float(hints.get("head_z_frac", 0.42)) * height
    head = nonp & front & (cen[:, 2] > hz) & (cen[:, 2] < belt) & (np.abs(cen[:, 0]) > 0.18)
    lc = gc.components(n, pairs, head)
    ids, ar, lo, hi, mc = comp_stats(lc, head, area, cen)
    head = np.isin(lc, ids[ar > 0.008]) & head
    part[head] = PT_HEAD
    # marks right beside a lamp are lamp parts (side markers, lamp ends), not badges
    if head.any():
        from mathutils.kdtree import KDTree as _KD
        hk = _KD(int(head.sum()))
        for i, p in enumerate(cen[head]):
            hk.insert(p, i)
        hk.balance()
        keep_b = []
        for bl in badge_list:
            if hk.find(bl["centre"])[2] < 0.06:
                bm_ = badge & (np.linalg.norm(cen - np.array(bl["centre"]), axis=1) < bl["extent"] + 0.03)
                badge &= ~bm_
                part[bm_] = PT_HEAD
                head |= bm_
            else:
                keep_b.append(bl)
        badge_list[:] = keep_b
        gc.log("badge like marks kept", len(badge_list))
    # tail lamps: the red, and the dark lens round it
    # tail lamps live on the rear half (red at the nose is a reflector or a painted detail)
    tail = (lab_s == RED) & ~wheel & (cen[:, 1] > 0.25 * y_tail)
    tail = grow(tail, pairs, nonp & ~glass & (cen[:, 1] > y_tail - 0.9), 3)
    part[tail] = PT_TAIL
    rest = nonp & ~glass & ~mirror & ~head & ~tail
    low = rest & (cen[:, 2] < 0.30)
    part[low] = PT_SATIN
    grille = rest & ~low & front & (cen[:, 2] < hz + 0.05)
    part[grille] = PT_GRILLE
    exhaust = rest & ~low & (lab == METAL) & (cen[:, 1] > y_tail - 0.7) & (cen[:, 2] < 0.6)
    part[exhaust] = PT_METAL
    other = rest & ~low & ~grille & ~exhaust
    part[other & (cen[:, 2] > belt - 0.05)] = PT_GLOSS
    part[other & (cen[:, 2] <= belt - 0.05)] = PT_SATIN
    # tidy: one more majority pass that leaves wheels and badges alone
    part = gc.majority_smooth(part, pairs, len(PARTS), iters=int(hints.get("label_smooth_iters", 6)), keep=(part == PT_WHEEL) | (part == PT_BADGE))
    # small trim islands on the paint (shadows painted into the texture) become paint
    trimlike = np.isin(part, [PT_SATIN, PT_GLOSS, PT_GRILLE, PT_METAL])
    lc4 = gc.components(n, pairs, trimlike)
    if trimlike.any():
        ids4, ar4, lo4, hi4, mc4 = comp_stats(lc4, trimlike, area, cen)
        a, b = pairs[:, 0], pairs[:, 1]
        cr4 = trimlike[a] != trimlike[b]
        inn = np.where(trimlike[a[cr4]], a[cr4], b[cr4])
        out = np.where(trimlike[a[cr4]], b[cr4], a[cr4])
        ci4 = np.searchsorted(ids4, lc4[inn])
        tot = np.bincount(ci4, minlength=len(ids4)).astype(float)
        pp = np.bincount(ci4, weights=(part[out] == PT_PAINT).astype(float), minlength=len(ids4))
        to_paint = ids4[(ar4 < float(hints.get("trim_island_max", 0.06))) & (pp / np.maximum(tot, 1) > 0.75)]
        m4 = np.isin(lc4, to_paint) & trimlike
        part[m4] = PT_PAINT
        gc.log("small trim islands made paint:", int(m4.sum()), "faces")
    for k, nm in enumerate(PARTS):
        gc.log(" part %-7s faces %7d area %.3f m2" % (nm, (part == k).sum(), area[part == k].sum()))
    return part, badge_list


def main():
    t0 = time.time()
    src_id = gc.args()[0]
    hints = gc.load_hints(src_id)
    wd = gc.work_dir(src_id)
    src = os.path.join(gc.GEN, src_id, src_id + ".glb")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=src)
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    if len(meshes) > 1:
        bpy.ops.object.select_all(action="DESELECT")
        for o in meshes:
            o.select_set(True)
        bpy.context.view_layer.objects.active = meshes[0]
        bpy.ops.object.join()
    obj = meshes[0]
    obj.name = "gen_src"
    for o in list(bpy.data.objects):
        if o is not obj:
            bpy.data.objects.remove(o, do_unlink=True)
    obj.parent = None
    me = obj.data
    me.transform(obj.matrix_world)
    obj.matrix_world = Matrix.Identity(4)
    # triangulate (generated meshes are triangles already; this makes sure)
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3])
    bm.to_mesh(me)
    bm.free()

    # --- textures per face -------------------------------------------------
    mat = me.materials[0]
    nodes = mat.node_tree.nodes
    imgs = {}
    for n in nodes:
        if n.type == "TEX_IMAGE" and n.image is not None:
            lk = [l.to_node.type + ":" + l.to_socket.name for l in n.outputs["Color"].links]
            imgs[n.image.name] = (n.image, lk)
    base = next(im for im, lk in imgs.values() if any("Base Color" in s for s in lk))
    mr = next((im for im, lk in imgs.values() if any("SEPARATE" in s for s in lk)), None)
    nrm = next((im for im, lk in imgs.values() if any("NORMAL_MAP" in s for s in lk)), None)
    uvc, _ = gc.face_uv_centres(me)
    A = gc.image_array(base)
    rgb = gc.sample(A, uvc)[:, :3]
    del A
    if mr is not None:
        M = gc.image_array(mr)
        rmv = gc.sample(M, uvc)
        rough, metal = rmv[:, 1], rmv[:, 2]
        del M
    else:
        rough = np.full(len(rgb), 0.5)
        metal = np.zeros(len(rgb))
    gc.log("textures sampled", time.time() - t0)

    # --- orientation ---------------------------------------------------------
    co, ls, lt, lv, le = gc.mesh_arrays(me)
    up = hints.get("up_axis", "z")
    if up == "y":
        R = Matrix.Rotation(math.radians(90), 4, "X")
        me.transform(R)
        co, ls, lt, lv, le = gc.mesh_arrays(me)
    ext = co.max(0) - co.min(0)
    if ext[0] > ext[1]:
        me.transform(Matrix.Rotation(math.radians(90), 4, "Z"))
        co, ls, lt, lv, le = gc.mesh_arrays(me)
    tri = lv.reshape(-1, 3)
    cen = co[tri].mean(1)
    hsv = gc.rgb_to_hsv(rgb)
    # the paint colour: what covers the doors (the middle of the flanks, facing sideways)
    ext = co.max(0) - co.min(0)
    mid = (co.max(0) + co.min(0)) / 2
    cr0 = np.cross(co[tri[:, 1]] - co[tri[:, 0]], co[tri[:, 2]] - co[tri[:, 0]])
    fn0 = cr0 / np.maximum(np.linalg.norm(cr0, axis=1, keepdims=True), 1e-12)
    zr = (cen[:, 2] - co[:, 2].min()) / ext[2]
    door = (np.abs(cen[:, 1] - mid[1]) < 0.12 * ext[1]) & (zr > 0.25) & (zr < 0.5) & (np.abs(fn0[:, 0]) > 0.8) & (metal < 0.5)
    if "paint_rgb" in hints:
        pc = np.array(hints["paint_rgb"], float)
    else:
        pc = np.median(rgb[door], axis=0)
    pch = pc / max(pc.sum(), 1e-4)
    pv = pc.max()
    p_sat = (pc.max() - pc.min()) / max(pc.max(), 1e-4)
    chroma = rgb / np.maximum(rgb.sum(1, keepdims=True), 1e-4)
    dchroma = np.linalg.norm(chroma - pch, axis=1)
    vr = rgb.max(1) / max(pv, 1e-4)
    if p_sat > 0.2:
        paint_like = (dchroma < float(hints.get("paint_chroma_tol", 0.07))) & (vr > 0.25) & (vr < 2.2)
    else:
        # a neutral paint (white, silver, black): close in brightness, no colour
        paint_like = (hsv[:, 1] < 0.18) & (vr > 0.6) & (vr < 1.6)
    gc.log("paint colour (linear)", pc.round(3), "saturation %.2f" % p_sat, "door faces", int(door.sum()))
    red = (hsv[:, 0] < 20) | (hsv[:, 0] > 340)
    red &= (hsv[:, 1] > 0.6) & (hsv[:, 2] > 0.25) & ~paint_like
    paint_red = p_sat > 0.2 and (np.degrees(np.arctan2(np.sqrt(3) * (pc[1] - pc[2]), 2 * pc[0] - pc[1] - pc[2])) % 360 < 25
                                 or np.degrees(np.arctan2(np.sqrt(3) * (pc[1] - pc[2]), 2 * pc[0] - pc[1] - pc[2])) % 360 > 335)
    if paint_red:
        gc.log("red paint: the tail lamps cannot be told by colour; the nose comes from the hints")
        red &= dchroma > 0.12
    tail_sign = np.sign(np.mean(cen[red, 1])) if red.sum() > 50 and not paint_red else 1.0
    nose = hints.get("nose")
    if nose in ("+y", "-y"):
        tail_sign = -1.0 if nose == "+y" else 1.0
    gc.log("red lamp faces", int(red.sum()), "tail at", "+Y" if tail_sign > 0 else "-Y")
    if tail_sign < 0:
        me.transform(Matrix.Rotation(math.pi, 4, "Z"))
    co, ls, lt, lv, le = gc.mesh_arrays(me)
    length = float(hints.get("length_m", 4.4))
    s = length / (co[:, 1].max() - co[:, 1].min())
    me.transform(Matrix.Scale(s, 4))
    co, ls, lt, lv, le = gc.mesh_arrays(me)
    c = (co.max(0) + co.min(0)) / 2.0
    me.transform(Matrix.Translation(Vector((-c[0], -c[1], -co[:, 2].min()))))
    co, ls, lt, lv, le = gc.mesh_arrays(me)
    me.update()
    tri = lv.reshape(-1, 3)
    cen = co[tri].mean(1)
    e1 = co[tri[:, 1]] - co[tri[:, 0]]
    e2 = co[tri[:, 2]] - co[tri[:, 0]]
    cr = np.cross(e1, e2)
    area = np.linalg.norm(cr, axis=1) / 2.0
    fn = cr / np.maximum(np.linalg.norm(cr, axis=1, keepdims=True), 1e-12)
    dims = co.max(0) - co.min(0)
    gc.log("scale", s, "dimensions (w, l, h)", dims)

    # --- symmetry ------------------------------------------------------------
    kd = KDTree(len(co))
    for i, p in enumerate(co):
        kd.insert(p, i)
    kd.balance()
    rng = np.random.default_rng(1)
    pick = rng.choice(len(co), min(20000, len(co)), replace=False)
    dd = np.array([kd.find((-co[i, 0], co[i, 1], co[i, 2]))[2] for i in pick])
    sym = {"median_mm": float(np.median(dd) * 1000), "p95_mm": float(np.percentile(dd, 95) * 1000),
           "max_mm": float(dd.max() * 1000)}
    gc.log("symmetry (mirror distance) mm", sym)

    # --- face classes ------------------------------------------------------------
    H, S, V = hsv[:, 0], hsv[:, 1], hsv[:, 2]
    paint_hue = float(H[door].mean()) if door.any() else 0.0
    height = dims[2]
    belt = float(hints.get("belt_z_frac", 0.62)) * height
    lab = np.full(len(tri), GREY, np.int64)
    lab[paint_like & (metal < 0.5)] = P_
    lab[(V < 0.11) & ~((pv < 0.11) & paint_like)] = DARK
    lab[red] = RED
    lab[(V > 0.42) & (S < 0.22) & ~paint_like] = BRIGHT
    lab[(metal > 0.5) & (lab != P_)] = METAL
    glass = (rough < float(hints.get("glass_rough_max", 0.2))) & (metal < 0.4) & (cen[:, 2] > belt) & (lab != P_)
    if p_sat < 0.2:
        # a light neutral paint looks like the sky in the glass: there, smoothness decides
        paint_rough = float(np.median(rough[door])) if door.any() else 0.5
        glass |= (rough < min(float(hints.get("glass_rough_max", 0.2)), paint_rough - 0.12)) & (metal < 0.4) & (cen[:, 2] > belt)
        gc.log("neutral paint: roughness %.2f on the doors; smoother faces above the belt are glass" % paint_rough)
    lab[glass] = GLASS
    gc.log("paint hue", paint_hue, "belt z", belt)
    for k, n in enumerate(CLS):
        gc.log(" class %-7s faces %7d area %.3f m2" % (n, (lab == k).sum(), area[lab == k].sum()))

    # --- wheels ------------------------------------------------------------------
    zmin = co[:, 2].min()
    wheels = {}
    pairs = gc.face_pairs(me)
    hw = dims[0] / 2.0
    for nm, sx, sy in (("wheel_fl", 1, -1), ("wheel_fr", -1, -1), ("wheel_rl", 1, 1), ("wheel_rr", -1, 1)):
        # the tyre's contact with the ground: the lowest points out at this corner
        zmin_all = co[:, 2].min()
        contact = (np.sign(co[:, 0]) == sx) & (np.sign(co[:, 1]) == sy) & (np.abs(co[:, 0]) > 0.5 * hw) \
            & (co[:, 2] < zmin_all + 0.02)
        cy_c = float(np.median(co[contact, 1])) if contact.sum() > 5 else None
        q = (np.sign(cen[:, 0]) == sx) & (cen[:, 2] < 0.55 * height)
        if cy_c is not None:
            q &= np.abs(cen[:, 1] - cy_c) < 0.45
        else:
            q &= np.sign(cen[:, 1]) == sy
        mq = q & (metal > 0.5) & (np.abs(cen[:, 0]) > 0.62 * hw) & (fn[:, 0] * sx > -0.2)
        if mq.sum() < 500:
            # rims not marked metal in the maps: silver by colour instead
            mq = q & (hsv[:, 2] > 0.3) & (hsv[:, 1] < 0.3) & (np.abs(cen[:, 0]) > 0.62 * hw) & (fn[:, 0] * sx > -0.2)
            gc.log(nm, "rim found by colour (no metal in the maps)")
        # the largest connected cluster (the rim face) and the clusters round it
        labc = gc.components(len(tri), pairs, mq)
        ids, cnt = np.unique(labc[mq], return_counts=True)
        order = ids[np.argsort(-cnt)]
        keep = labc == order[0]
        cy0 = float(np.median(cen[keep, 1]))
        for b in order[1:8]:
            m_ = labc == b
            if abs(float(np.median(cen[m_, 1])) - cy0) < 0.3 and m_.sum() > 50:
                keep |= m_
        mq = keep
        p = cen[mq]
        lo_y, hi_y = np.percentile(p[:, 1], [0.5, 99.5])
        lo_z, hi_z = np.percentile(p[:, 2], [0.5, 99.5])
        cy = cy_c if cy_c is not None else (lo_y + hi_y) / 2.0
        cz_rim = (lo_z + hi_z) / 2.0
        rim_r = ((hi_y - lo_y) + (hi_z - lo_z)) / 4.0
        # the ground under this wheel: lowest vertices within the rim's y span
        near = (np.abs(co[:, 1] - cy) < rim_r) & (np.sign(co[:, 0]) == sx)
        ground = float(co[near, 2].min())
        r = cz_rim - ground
        # the tyre's chord near the ground gives its radius (a circle resting on the ground):
        # at height h the half chord c says r = (c^2 + h^2) / 2h
        tyre_f = (hsv[:, 2] < 0.3) & (lab != P_) & (np.sign(cen[:, 0]) == sx) & (np.abs(cen[:, 0]) > 0.62 * hw) \
            & (np.abs(cen[:, 1] - cy) < 0.5)
        rs = []
        for h in (0.10, 0.14, 0.18):
            band_ = tyre_f & (np.abs(cen[:, 2] - ground - h) < 0.008)
            if band_.sum() > 10:
                ys = cen[band_, 1] - cy
                c_ = (np.percentile(ys, 99) - np.percentile(ys, 1)) / 2.0
                rs.append((c_ * c_ + h * h) / (2 * h))
        if rs and 0.25 < np.median(rs) < 0.5:
            r_ch = float(np.median(rs))
            gc.log(nm, "tyre radius from its chord %.3f, from the rim %.3f" % (r_ch, r))
            r = r_ch
            cz_rim = ground + r
        # tread band (lower half, between 0.88 r and 1.03 r from the axle): the tyre's x extent
        dy = co[:, 1] - cy
        dz = co[:, 2] - cz_rim
        rad = np.sqrt(dy * dy + dz * dz)
        band = near & (rad > 0.88 * r) & (rad < 1.03 * r) & (dz < -0.5 * r) & (np.abs(co[:, 0]) > 0.45 * hw)
        xs = np.abs(co[band, 0])
        x_out = float(np.percentile(xs, 99.5))
        x_in = float(np.percentile(xs, 1.0))
        wheels[nm] = {"y": float(cy), "z": float(cz_rim), "r": float(r), "rim_r": float(rim_r), "ground": ground,
                      "x_out": x_out, "x_in": x_in, "width": x_out - x_in, "x": sx * (x_out + x_in) / 2.0,
                      "metal_faces": int(mq.sum())}
        gc.log(nm, {k: (round(v, 4) if isinstance(v, float) else v) for k, v in wheels[nm].items()})
    for a_, b_ in (("wheel_fl", "wheel_fr"), ("wheel_rl", "wheel_rr")):
        wa, wb_ = wheels[a_], wheels[b_]
        r = (wa["r"] + wb_["r"]) / 2.0
        y = (wa["y"] + wb_["y"]) / 2.0
        x = (abs(wa["x"]) + abs(wb_["x"])) / 2.0
        width = min(wa["width"], wb_["width"])
        rim_r = min(wa["rim_r"], wb_["rim_r"])
        for w_, sx in ((wa, 1), (wb_, -1)):
            w_.update({"r": r, "y": y, "x": sx * x, "width": width, "rim_r": rim_r, "z": r + w_["ground"],
                       "x_out": x + width / 2, "x_in": x - width / 2})
    # the same size front and rear unless they clearly differ
    rf, rr_ = wheels["wheel_fl"]["r"], wheels["wheel_rl"]["r"]
    if abs(rf - rr_) / ((rf + rr_) / 2) < float(hints.get("wheel_same_tol", 0.07)):
        for w_ in wheels.values():
            w_["r"] = (rf + rr_) / 2
            w_["z"] = w_["r"] + w_["ground"]
    # centre across the car on the wheels (a lopsided mirror or wing must not shift it)
    x_off = np.mean([w_["x"] for w_ in wheels.values()])
    me.transform(Matrix.Translation(Vector((-x_off, 0, 0))))
    for w_ in wheels.values():
        w_["x"] -= x_off
    gc.log("centred on the wheels: moved %.3f m across" % -x_off)
    wb = (wheels["wheel_rl"]["y"] + wheels["wheel_rr"]["y"] - wheels["wheel_fl"]["y"] - wheels["wheel_fr"]["y"]) / 2
    track_f = wheels["wheel_fl"]["x"] - wheels["wheel_fr"]["x"]
    track_r = wheels["wheel_rl"]["x"] - wheels["wheel_rr"]["x"]
    gc.log("wheelbase %.3f track front %.3f rear %.3f" % (wb, track_f, track_r))
    # ground: the wheels rest on z = 0
    g = np.mean([w["ground"] for w in wheels.values()])
    me.transform(Matrix.Translation(Vector((0, 0, -g))))
    for w in wheels.values():
        w["z"] -= g
        w["ground"] -= g
    co, ls, lt, lv, le = gc.mesh_arrays(me)
    if hints.get("height_m"):
        # a body generated too tall: the part above the wheel arches is brought down to the
        # stated roof height (the wheels and arches keep their shape)
        z0 = max(w["z"] + w["r"] for w in wheels.values()) + 0.10
        roof = float(np.percentile(co[:, 2], 99.7))
        k = (float(hints["height_m"]) - z0) / max(roof - z0, 1e-3)
        hi_ = co[:, 2] > z0
        co[hi_, 2] = z0 + (co[hi_, 2] - z0) * k
        me.vertices.foreach_set("co", co.ravel())
        me.update()
        gc.log("height brought from %.3f to %.3f m above %.3f m (factor %.3f)" % (roof, hints["height_m"], z0, k))
        co, ls, lt, lv, le = gc.mesh_arrays(me)
        cr = np.cross(co[tri[:, 1]] - co[tri[:, 0]], co[tri[:, 2]] - co[tri[:, 0]])
        area = np.linalg.norm(cr, axis=1) / 2.0
        fn = cr / np.maximum(np.linalg.norm(cr, axis=1, keepdims=True), 1e-12)
    cen = co[tri].mean(1)
    dims = co.max(0) - co.min(0)

    part, badges = segment(me, tri, co, cen, fn, area, lab, pairs, wheels, dims, hints, metal, rough, hsv, dchroma, vr)

    # store labels and features as face attributes
    for nm_, arr, kind in (("cls", lab, "INT"), ("part", part, "INT"), ("rough", rough, "FLOAT"), ("metal", metal, "FLOAT")):
        if nm_ in me.attributes:
            me.attributes.remove(me.attributes[nm_])
        at = me.attributes.new(nm_, kind, "FACE")
        at.data.foreach_set("value", arr.astype(np.int32 if kind == "INT" else np.float32))
    col = me.attributes.new("base_rgb", "FLOAT_COLOR", "FACE")
    rgba = np.ones((len(rgb), 4), np.float32)
    rgba[:, :3] = rgb
    col.data.foreach_set("color", rgba.ravel())
    me.update()
    def to_srgb(c):
        c = np.clip(c, 0, 1)
        return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)
    # the texture is stored display encoded (sRGB): its numbers are the hex colour already
    paint_hex = "#" + "".join("%02x" % int(round(min(max(v, 0), 1) * 255)) for v in pc)
    info = {"src": src_id, "scale": s, "paint_rgb": pc.tolist(), "paint_hex": paint_hex, "dimensions": dims.tolist(), "symmetry": sym, "paint_hue": paint_hue,
            "belt_z": belt, "wheels": wheels, "wheelbase": wb, "track_front": track_f, "track_rear": track_r,
            "images": {"base": base.name, "mr": mr.name if mr else None, "normal": nrm.name if nrm else None},
            "class_area": {CLS[k]: float(area[lab == k].sum()) for k in range(len(CLS))},
            "parts": PARTS, "badges": badges}
    json.dump(info, open(os.path.join(wd, "prep.json"), "w"), indent=1)
    # pack the images so the work file stands alone
    for im in bpy.data.images:
        if im.packed_file is None and im.size[0] > 0:
            im.pack()
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(wd, "prep.blend"))
    gc.log("prep done %.1f s" % (time.time() - t0))
    if "--sheet" in sys.argv:
        colours = [(0.1, 0.2, 0.8), (0.3, 0.9, 0.9), (0.0, 0.4, 0.3), (0.25, 0.25, 0.25), (0.02, 0.02, 0.02), (0.6, 0.4, 0.1),
                   (1, 1, 0.5), (1, 0, 0), (0.9, 0.5, 0.9), (0, 1, 0), (0.8, 0.8, 0.8), (1, 0.5, 0)]
        me.materials.clear()
        for k, n in enumerate(PARTS):
            me.materials.append(gc.new_mat("part_" + n, colours[k]))
        me.polygons.foreach_set("material_index", part.astype(np.int32))
        me.update()
        gc.render_sheet(os.path.join(wd, "prep_classes.png"))


main()
