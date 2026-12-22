"""Shared helpers for the generated car pipeline (Blender's Python).

Car space here is carkit's: metres, nose to -Y, left (the driver's left seen
from behind) to +X, ground at z = 0. The glTF export turns it into the game's
model space (nose +Z); the look loader turns that to face -Z.
"""
import bpy
import bmesh
import json
import math
import os
import sys
import numpy as np
from mathutils import Vector, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
GEN = os.path.normpath(os.path.join(HERE, ".."))
U = os.path.normpath(os.path.join(GEN, "..", "..", ".."))
G = os.path.join(U, "games", "unleashed")
MAT_DIR = os.path.join(G, "materials", "car")


def args():
    return sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def log(*a):
    print("[gen]", *a, flush=True)


def load_hints(src_id):
    p = os.path.join(GEN, "hints", src_id + ".json")
    h = {}
    if os.path.exists(p):
        h = json.load(open(p))
    return h


def work_dir(src_id):
    d = os.path.join(GEN, "work", src_id)
    os.makedirs(d, exist_ok=True)
    return d


def mesh_arrays(me):
    nv, nf, nl = len(me.vertices), len(me.polygons), len(me.loops)
    co = np.empty(nv * 3, np.float64)
    me.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    ls = np.empty(nf, np.int64)
    lt = np.empty(nf, np.int64)
    me.polygons.foreach_get("loop_start", ls)
    me.polygons.foreach_get("loop_total", lt)
    lv = np.empty(nl, np.int64)
    me.loops.foreach_get("vertex_index", lv)
    le = np.empty(nl, np.int64)
    me.loops.foreach_get("edge_index", le)
    return co, ls, lt, lv, le


def tri_faces(me):
    """Vertex indices of a triangle mesh (n, 3); asserts every face is a triangle."""
    co, ls, lt, lv, le = mesh_arrays(me)
    assert (lt == 3).all(), "expected triangles"
    return lv.reshape(-1, 3)


def face_uv_centres(me, layer=None):
    uvl = me.uv_layers[layer] if layer else me.uv_layers.active
    uv = np.empty(len(me.loops) * 2, np.float64)
    uvl.data.foreach_get("uv", uv)
    uv = uv.reshape(-1, 2)
    ls = np.empty(len(me.polygons), np.int64)
    lt = np.empty(len(me.polygons), np.int64)
    me.polygons.foreach_get("loop_start", ls)
    me.polygons.foreach_get("loop_total", lt)
    sums = np.add.reduceat(uv, ls, axis=0)
    return sums / lt[:, None], uv


def image_array(img):
    w, h = img.size
    px = np.empty(w * h * 4, np.float32)
    img.pixels.foreach_get(px)
    return px.reshape(h, w, 4)


def sample(arr, uv):
    h, w = arr.shape[:2]
    x = np.clip((uv[:, 0] % 1.0) * w, 0, w - 1).astype(np.int64)
    y = np.clip((uv[:, 1] % 1.0) * h, 0, h - 1).astype(np.int64)
    return arr[y, x]


def rgb_to_hsv(rgb):
    r, g, b = rgb[:, 0], rgb[:, 1], rgb[:, 2]
    mx = np.max(rgb[:, :3], 1)
    mn = np.min(rgb[:, :3], 1)
    d = mx - mn
    h = np.zeros_like(mx)
    m = d > 1e-6
    rm = m & (mx == r)
    gm = m & (mx == g) & ~rm
    bm_ = m & ~rm & ~gm
    h[rm] = ((g[rm] - b[rm]) / d[rm]) % 6.0
    h[gm] = (b[gm] - r[gm]) / d[gm] + 2.0
    h[bm_] = (r[bm_] - g[bm_]) / d[bm_] + 4.0
    h = h * 60.0
    s = np.where(mx > 1e-6, d / np.maximum(mx, 1e-6), 0.0)
    return np.stack([h, s, mx], 1)


def face_pairs(me):
    """Pairs of faces sharing an edge (m, 2)."""
    ne = len(me.edges)
    le = np.empty(len(me.loops), np.int64)
    me.loops.foreach_get("edge_index", le)
    ls = np.empty(len(me.polygons), np.int64)
    lt = np.empty(len(me.polygons), np.int64)
    me.polygons.foreach_get("loop_start", ls)
    me.polygons.foreach_get("loop_total", lt)
    lf = np.repeat(np.arange(len(me.polygons)), lt)
    order = np.argsort(le, kind="stable")
    e_s = le[order]
    f_s = lf[order]
    same = e_s[1:] == e_s[:-1]
    a = f_s[:-1][same]
    b = f_s[1:][same]
    return np.stack([a, b], 1)


def components(n, pairs, mask=None):
    """Connected components over pairs (both ends inside mask). Returns label per item (-1 outside)."""
    parent = np.arange(n)
    if mask is not None:
        keep = mask[pairs[:, 0]] & mask[pairs[:, 1]]
        pairs = pairs[keep]
    # iterative pointer jumping union (vectorised)
    a, b = pairs[:, 0].copy(), pairs[:, 1].copy()
    for _ in range(200):
        pa = parent[a]
        pb = parent[b]
        lo = np.minimum(pa, pb)
        hi = np.maximum(pa, pb)
        ch = lo != hi
        if not ch.any():
            break
        np.minimum.at(parent, hi[ch], lo[ch])
        for _ in range(30):
            nxt = parent[parent]
            if (nxt == parent).all():
                break
            parent = nxt
    for _ in range(60):
        nxt = parent[parent]
        if (nxt == parent).all():
            break
        parent = nxt
    lab = parent
    if mask is not None:
        lab = np.where(mask, lab, -1)
    return lab


def majority_smooth(labels, pairs, n_classes, iters=3, keep=None):
    """Each face takes the most common label among itself and its edge neighbours."""
    lab = labels.copy()
    for _ in range(iters):
        cnt = np.zeros((len(lab), n_classes), np.int32)
        np.add.at(cnt, (np.arange(len(lab)), lab), 2)
        np.add.at(cnt, (pairs[:, 0], lab[pairs[:, 1]]), 1)
        np.add.at(cnt, (pairs[:, 1], lab[pairs[:, 0]]), 1)
        new = cnt.argmax(1)
        if keep is not None:
            new = np.where(keep, lab, new)
        lab = new
    return lab


def new_mat(name, colour, metallic=0.0, roughness=0.5, emission=None, strength=0.0):
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*colour, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if emission is not None:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = strength
    mat.diffuse_color = (*colour, 1.0)
    return mat


def srgb(hexstr):
    hexstr = hexstr.lstrip("#")
    c = [int(hexstr[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
    return tuple(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in c)


def render_sheet(path, objs_center=(0, 0, 0.6), size=(800, 450), views=None, engine="WORKBENCH", colour="MATERIAL",
                 light="STUDIO", matcap=None):
    """Renders a 2 x 2 sheet of the scene (front34, rear34, side, top) to path."""
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH" if engine == "WORKBENCH" else engine
    if engine == "WORKBENCH":
        scene.display.shading.light = light
        if matcap:
            scene.display.shading.studio_light = matcap
        scene.display.shading.color_type = colour
        scene.display.shading.show_cavity = False
    scene.render.resolution_x, scene.render.resolution_y = size
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    cam_data = bpy.data.cameras.get("_sheetcam") or bpy.data.cameras.new("_sheetcam")
    cam_data.lens = 50
    cam = bpy.data.objects.get("_sheetcam") or bpy.data.objects.new("_sheetcam", cam_data)
    if cam.name not in scene.collection.objects:
        scene.collection.objects.link(cam)
    scene.camera = cam
    c = Vector(objs_center)
    views = views or [("front34", (-5.2, -6.0, 2.0)), ("rear34", (5.2, 6.0, 2.2)), ("side", (-9.0, 0.0, 0.9)), ("top", (0.0, 0.01, 12.0))]
    tiles = []
    for name, pos in views:
        p = Vector(pos)
        cam.location = p
        d = (c - p)
        cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
        tmp = path + "_%s.png" % name
        scene.render.filepath = tmp
        bpy.ops.render.render(write_still=True)
        im = bpy.data.images.load(tmp)
        tiles.append(image_array(im)[:, :, :3].copy())
        bpy.data.images.remove(im)
        os.remove(tmp)
    h, w = tiles[0].shape[:2]
    sheet = np.ones((h * 2, w * 2, 4), np.float32)
    # rows are bottom to top in Blender's pixel order
    sheet[h:, :w, :3] = tiles[0]
    sheet[h:, w:, :3] = tiles[1]
    sheet[:h, :w, :3] = tiles[2]
    sheet[:h, w:, :3] = tiles[3]
    save_rgb(path, sheet)


def save_rgb(path, arr, non_color=False):
    """arr (h, w, 3 or 4), rows bottom to top, values 0..1 (display values)."""
    h, w = arr.shape[:2]
    img = bpy.data.images.new("_save_tmp", w, h, alpha=False, float_buffer=False)
    img.colorspace_settings.name = "Non-Color"
    px = np.ones((h, w, 4), np.float32)
    px[:, :, :3] = np.clip(arr[:, :, :3], 0, 1)
    img.pixels.foreach_set(px.ravel())
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)
