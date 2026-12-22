"""Blender side helpers of the badge set: text in the game's fonts as
triangles or as a raised mesh, polygon triangulation, a triangle rasteriser
and a signed distance field, all with numpy (no other packages).
Used by make_badges.py (the atlas) and make_blade.py (raised letters, tyre marks).
"""
import os

import bmesh
import bpy
import numpy as np
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
U = os.path.normpath(os.path.join(HERE, "..", "..", ".."))
FONT_DIR = os.path.join(U, "games", "unleashed", "style", "fonts")


def font(name):
    return bpy.data.fonts.load(os.path.join(FONT_DIR, name), check_existing=True)


def text_mesh(text, font_name, size=1.0, spacing=1.0, resolution=4):
    """A flat mesh of the text (faces in the XY plane), centred on the origin.
    Returns a new bpy mesh (the caller removes it)."""
    cu = bpy.data.curves.new("txt", "FONT")
    cu.body = text
    cu.font = font(font_name)
    cu.size = size
    cu.space_character = spacing
    cu.resolution_u = resolution
    cu.align_x = "CENTER"
    cu.align_y = "CENTER"
    ob = bpy.data.objects.new("txt", cu)
    bpy.context.scene.collection.objects.link(ob)
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
    bpy.data.objects.remove(ob, do_unlink=True)
    bpy.data.curves.remove(cu)
    # centre on the glyphs' own bounds (align_y centres on the font's line box)
    if len(me.vertices):
        xs = [v.co.x for v in me.vertices]
        ys = [v.co.y for v in me.vertices]
        cx, cy = 0.5 * (min(xs) + max(xs)), 0.5 * (min(ys) + max(ys))
        for v in me.vertices:
            v.co.x -= cx
            v.co.y -= cy
            v.co.z = 0.0
    return me


def mesh_tris_2d(me):
    me.calc_loop_triangles()
    out = []
    for t in me.loop_triangles:
        out.append([(me.vertices[i].co.x, me.vertices[i].co.y) for i in t.vertices])
    return out


def text_tris(text, font_name, spacing=1.0):
    me = text_mesh(text, font_name, spacing=spacing)
    tris = mesh_tris_2d(me)
    bpy.data.meshes.remove(me)
    return tris


def poly_tris(poly):
    """Triangles of a simple polygon (ear clipping by Blender's fill)."""
    bm = bmesh.new()
    vs = [bm.verts.new((x, y, 0.0)) for x, y in poly]
    f = bm.faces.new(vs)
    bmesh.ops.triangulate(bm, faces=[f])
    out = [[(v.co.x, v.co.y) for v in t.verts] for t in bm.faces]
    bm.free()
    return out


def bounds(tris):
    xs = [p[0] for t in tris for p in t]
    ys = [p[1] for t in tris for p in t]
    return min(xs), min(ys), max(xs), max(ys)


def rasterise(tris, w, h, xf):
    """Boolean mask (rows top to bottom) of the triangles mapped by xf(x, y) -> (px, py)."""
    mask = np.zeros((h, w), bool)
    for t in tris:
        p = [xf(x, y) for x, y in t]
        x0 = max(0, int(min(q[0] for q in p)) - 1)
        x1 = min(w, int(max(q[0] for q in p)) + 2)
        y0 = max(0, int(min(q[1] for q in p)) - 1)
        y1 = min(h, int(max(q[1] for q in p)) + 2)
        if x1 <= x0 or y1 <= y0:
            continue
        gx, gy = np.meshgrid(np.arange(x0, x1) + 0.5, np.arange(y0, y1) + 0.5)
        (ax, ay), (bx, by), (cx, cy) = p
        d = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
        if abs(d) < 1e-12:
            continue
        w0 = ((bx - gx) * (cy - gy) - (by - gy) * (cx - gx)) / d
        w1 = ((cx - gx) * (ay - gy) - (cy - gy) * (ax - gx)) / d
        w2 = 1.0 - w0 - w1
        inside = (w0 >= 0) & (w1 >= 0) & (w2 >= 0)
        mask[y0:y1, x0:x1] |= inside
    return mask


def _chamfer(mask, maxd):
    """Distance (px, 8 neighbour chamfer) from each pixel to the nearest True pixel, capped at maxd."""
    inf = float(maxd) + 2.0
    d = np.where(mask, 0.0, inf).astype(np.float32)
    h, w = d.shape
    steps = ((1, 0, 1.0), (-1, 0, 1.0), (0, 1, 1.0), (0, -1, 1.0),
             (1, 1, 1.4142), (1, -1, 1.4142), (-1, 1, 1.4142), (-1, -1, 1.4142))
    for _ in range(int(maxd) + 2):
        nd = d.copy()
        for dx, dy, wt in steps:
            src = d[max(0, -dy):h - max(0, dy), max(0, -dx):w - max(0, dx)]
            dst = nd[max(0, dy):h - max(0, -dy), max(0, dx):w - max(0, -dx)]
            np.minimum(dst, src + wt, out=dst)
        if np.array_equal(nd, d):
            break
        d = nd
    return np.minimum(d, inf)


def sdf(mask_ss, ss, spread):
    """Signed distance field (0.5 on the edge, 1 deep inside) of a supersampled
    mask, averaged down by ss. spread is in final pixels."""
    maxd = spread * ss + 2
    d_out = _chamfer(mask_ss, maxd)
    d_in = _chamfer(~mask_ss, maxd)
    sd = np.where(mask_ss, d_in - 0.5, -(d_out - 0.5)) / ss
    h, w = sd.shape
    sd = sd.reshape(h // ss, ss, w // ss, ss).mean(axis=(1, 3))
    return np.clip(0.5 + sd / (2.0 * spread), 0.0, 1.0)


def save_png(path, rgba_top_down):
    """Writes an RGBA float array (rows top to bottom, 0..1) as an 8 bit PNG."""
    h, w = rgba_top_down.shape[:2]
    img = bpy.data.images.new("badge_save", w, h, alpha=True, float_buffer=False)
    img.colorspace_settings.name = "Non-Color"
    img.alpha_mode = "STRAIGHT"
    img.pixels.foreach_set(np.ascontiguousarray(rgba_top_down[::-1]).astype(np.float32).ravel())
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)


def raised_text(text, font_name, height, depth, spacing=1.0, resolution=3):
    """A bmesh of the text as separate raised letters: glyph faces lifted by
    depth along +Z with side walls, scaled so the capitals are height tall.
    Returns (bmesh, width)."""
    me = text_mesh(text, font_name, spacing=spacing, resolution=resolution)
    bm = bmesh.new()
    bm.from_mesh(me)
    bpy.data.meshes.remove(me)
    xs = [v.co.x for v in bm.verts]
    ys = [v.co.y for v in bm.verts]
    k = height / max(1e-6, max(ys) - min(ys))
    for v in bm.verts:
        v.co = Vector((v.co.x * k, v.co.y * k, 0.0))
    for f in bm.faces:
        f.normal_update()
        if f.normal.z < 0:
            f.normal_flip()
    faces = list(bm.faces)
    ret = bmesh.ops.extrude_face_region(bm, geom=faces)
    top = [g for g in ret["geom"] if isinstance(g, bmesh.types.BMVert)]
    for v in top:
        v.co.z += depth
    # the bottom caps lie on the car and are never seen
    bmesh.ops.delete(bm, geom=faces, context="FACES_ONLY")
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    width = (max(xs) - min(xs)) * k
    return bm, width
