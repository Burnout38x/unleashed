"""Mesh building kit for Lowtide Quarter (runs inside Blender).

MB collects polygons with per vertex colour (r, g, b, a) and two UV sets.
Each named builder becomes one Blender object; its material name is the
Godot material (tracks/lowtide/materials/<name>.tres) the import script
swaps in.
"""
import math
import bpy, bmesh
from mathutils import Vector, Matrix
import numpy as np
import palette


class MB:
    def __init__(self, name, mat, smooth=False):
        self.name, self.mat, self.smooth = name, mat, smooth
        self.v, self.f, self.uv, self.uv2, self.sm, self.col = [], [], [], [], [], []
        self.c = (1.0, 1.0, 0.0, 1.0)     # current vertex colour
        self.u2 = (0.0, 0.0)              # current second UV (per face corner)
        self.has_uv2 = False

    def vert(self, p, c=None):
        self.v.append((float(p[0]), float(p[1]), float(p[2])))
        self.col.append(c if c is not None else self.c)
        return len(self.v) - 1

    def face(self, idx, uvs, smooth=None, uv2=None):
        self.f.append(tuple(idx))
        self.uv.extend(uvs)
        if uv2 is None:
            self.uv2.extend([self.u2] * len(idx))
        else:
            self.uv2.extend(uv2)
        self.sm.append(self.smooth if smooth is None else smooth)

    def poly(self, pts, uvs, smooth=None, uv2=None, cols=None):
        if cols is None:
            self.face([self.vert(p) for p in pts], uvs, smooth, uv2)
        else:
            self.face([self.vert(p, c) for p, c in zip(pts, cols)], uvs, smooth, uv2)

    def tris(self):
        return sum(len(f) - 2 for f in self.f)


BUILDERS = {}


def mb(name, mat, smooth=False):
    if name not in BUILDERS:
        BUILDERS[name] = MB(name, mat, smooth)
    return BUILDERS[name]


def tr(M, p):
    return M @ Vector(p)


def frame(origin, fwd, up=(0, 0, 1)):
    """Matrix with local x = fwd (flattened), y = left, z = up at origin."""
    f = Vector((fwd[0], fwd[1], 0.0)).normalized()
    u = Vector(up)
    l = u.cross(f).normalized()
    m = Matrix.Identity(4)
    for r in range(3):
        m[r][0], m[r][1], m[r][2], m[r][3] = f[r], l[r], u[r], origin[r]
    return m


def world_frame(x, y, z, yaw):
    m = Matrix.Rotation(yaw, 4, "Z")
    m.translation = (x, y, z)
    return m


def puv(name):
    return palette.uv(name)


def box(b, M, x0, x1, y0, y1, z0, z1, sw, top_sw=None, faces="all"):
    """A palette box (props): every face points at one swatch."""
    uv = puv(sw)
    tu = puv(top_sw) if top_sw else uv
    c = [tr(M, (x, y, z)) for z in (z0, z1) for y in (y0, y1) for x in (x0, x1)]
    fl = [((0, 2, 3, 1), uv, "bottom"), ((4, 5, 7, 6), tu, "top"), ((0, 1, 5, 4), uv, "front"),
          ((2, 6, 7, 3), uv, "back"), ((0, 4, 6, 2), uv, "left"), ((1, 3, 7, 5), uv, "right")]
    for idx, u, nm in fl:
        if faces != "all" and nm not in faces:
            continue
        b.poly([c[k] for k in idx], [u] * 4, False)


def cyl(b, M, cx, cy, z0, z1, r0, r1, sw, seg=8, caps=True, smooth=True, top_sw=None):
    uv = puv(sw)
    ring0, ring1 = [], []
    for k in range(seg):
        a = 2 * math.pi * k / seg
        ring0.append(tr(M, (cx + math.cos(a) * r0, cy + math.sin(a) * r0, z0)))
        ring1.append(tr(M, (cx + math.cos(a) * r1, cy + math.sin(a) * r1, z1)))
    for k in range(seg):
        k2 = (k + 1) % seg
        b.poly([ring0[k], ring0[k2], ring1[k2], ring1[k]], [uv] * 4, smooth)
    if caps:
        if r1 > 0.001:
            b.poly(ring1, [puv(top_sw or sw)] * seg, False)
        if r0 > 0.001:
            b.poly(list(reversed(ring0)), [uv] * seg, False)


def beam(b, p0, p1, w, h, sw, up=Vector((0, 0, 1))):
    p0, p1 = Vector(p0), Vector(p1)
    d = (p1 - p0)
    ln = d.length
    if ln < 1e-4:
        return
    f = d / ln
    s = up.cross(f)
    if s.length < 1e-4:
        s = Vector((1, 0, 0)).cross(f)
    s.normalize()
    u = f.cross(s)
    m = Matrix.Identity(4)
    for r in range(3):
        m[r][0], m[r][1], m[r][2], m[r][3] = f[r], s[r], u[r], p0[r]
    box(b, m, 0, ln, -w / 2, w / 2, -h / 2, h / 2, sw)


def tube(b, p0, p1, r, sw, seg=6):
    p0, p1 = Vector(p0), Vector(p1)
    d = p1 - p0
    if d.length < 1e-4:
        return
    f = d.normalized()
    s = Vector((0, 0, 1)).cross(f)
    if s.length < 1e-4:
        s = Vector((1, 0, 0)).cross(f)
    s.normalize(); u = f.cross(s)
    m = Matrix.Identity(4)
    for rr in range(3):
        m[rr][0], m[rr][1], m[rr][2], m[rr][3] = s[rr], u[rr], f[rr], p0[rr]
    cyl(b, m, 0, 0, 0, d.length, r, r, sw, seg, caps=False)


# --- wall surfaces in true metres (facade, wall, ground materials) ---------
def quad_m(b, p0, p1, p2, p3, u0, v0, u1, v1, smooth=False, uv2=None):
    """Quad p0 (u0,v0) p1 (u1,v0) p2 (u1,v1) p3 (u0,v1), counter-clockwise
    seen from the front."""
    b.poly([p0, p1, p2, p3], [(u0, v0), (u1, v0), (u1, v1), (u0, v1)], smooth,
           None if uv2 is None else [uv2] * 4)


def wall_box(b, M, x0, x1, y0, y1, z0, z1, uv2=None, top=True, bottom=False, sides=("front", "back", "left", "right"),
             u_off=0.0):
    """A box whose faces carry UVs in metres (u along the face, v up): for the
    facade and wall materials. Local x along, y depth, z up; 'front' is the
    face at y0 looking to -y."""
    P = lambda x, y, z: tr(M, (x, y, z))
    w, d = x1 - x0, y1 - y0
    if "front" in sides:
        quad_m(b, P(x0, y0, z0), P(x1, y0, z0), P(x1, y0, z1), P(x0, y0, z1), u_off, z0, u_off + w, z1, uv2=uv2)
    if "right" in sides:
        quad_m(b, P(x1, y0, z0), P(x1, y1, z0), P(x1, y1, z1), P(x1, y0, z1), u_off + w, z0, u_off + w + d, z1, uv2=uv2)
    if "back" in sides:
        quad_m(b, P(x1, y1, z0), P(x0, y1, z0), P(x0, y1, z1), P(x1, y1, z1), u_off + w + d, z0, u_off + 2 * w + d, z1, uv2=uv2)
    if "left" in sides:
        quad_m(b, P(x0, y1, z0), P(x0, y0, z0), P(x0, y0, z1), P(x0, y1, z1), u_off - d, z0, u_off, z1, uv2=uv2)
    if top:
        p = [P(x0, y0, z1), P(x1, y0, z1), P(x1, y1, z1), P(x0, y1, z1)]
        b.poly(p, [(x0, y0), (x1, y0), (x1, y1), (x0, y1)], False, None if uv2 is None else [uv2] * 4)
    if bottom:
        p = [P(x0, y1, z0), P(x1, y1, z0), P(x1, y0, z0), P(x0, y0, z0)]
        b.poly(p, [(x0, y1), (x1, y1), (x1, y0), (x0, y0)], False, None if uv2 is None else [uv2] * 4)


# --------------------------------------------------------------------------
# Blender objects
# --------------------------------------------------------------------------
MATS = {}
METRE_MATS = ("road_asphalt", "road_kerb", "wall_concrete", "ground", "facade", "water")


def material(name):
    if name not in MATS:
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        vc = m.node_tree.nodes.new("ShaderNodeVertexColor")
        vc.layer_name = "Col"
        MATS[name] = m
    return MATS[name]


def to_object(b, collision=False):
    if not b.f:
        return None
    me = bpy.data.meshes.new(b.name)
    me.from_pydata(b.v, [], b.f)
    me.validate(clean_customdata=False)
    if not collision:
        uvl = me.uv_layers.new(name="UVMap")
        # glTF stores v downwards (the exporter writes 1 - v): materials whose
        # UVs are metres (heights, distances) are written pre-flipped so the
        # shaders read them as built; atlas materials keep the usual flip
        if b.mat in METRE_MATS:
            flat = [c for uv in b.uv for c in (uv[0], 1.0 - uv[1])]
        else:
            flat = [c for uv in b.uv for c in uv]
        if len(flat) == len(me.loops) * 2:
            uvl.data.foreach_set("uv", flat)
        else:
            print("UV mismatch", b.name, len(flat), len(me.loops) * 2)
        if b.has_uv2:
            uv2 = me.uv_layers.new(name="UV2")
            flat2 = [c for uv in b.uv2 for c in (uv[0], 1.0 - uv[1])]
            if len(flat2) == len(me.loops) * 2:
                uv2.data.foreach_set("uv", flat2)
        me.polygons.foreach_set("use_smooth", b.sm)
        if len(b.col) == len(me.vertices):
            attr = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
            attr.data.foreach_set("color", np.array(b.col, np.float32).ravel())
            me.color_attributes.active_color = attr
        else:
            print("colour mismatch", b.name, len(b.col), len(me.vertices))
        if b.smooth:
            bm = bmesh.new()
            bm.from_mesh(me)
            bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.003)
            bm.to_mesh(me)
            bm.free()
    me.materials.append(material(b.mat))
    o = bpy.data.objects.new(b.name, me)
    bpy.context.scene.collection.objects.link(o)
    if getattr(b, "origin", None) is not None:
        me.transform(Matrix.Translation(Vector(b.origin) * -1.0))
        o.location = b.origin
    return o


def convex_object(name, pts):
    """One convex collision piece from its corner points (Godot makes a
    ConvexPolygonShape3D of a -convcolonly mesh)."""
    import itertools
    bm = bmesh.new()
    for p in pts:
        bm.verts.new(p)
    bmesh.ops.convex_hull(bm, input=bm.verts)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    return o


def line_object(name, pts):
    me = bpy.data.meshes.new(name)
    edges = [(k, (k + 1) % len(pts)) for k in range(len(pts))]
    me.from_pydata(pts, edges, [])
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    return o


def empty_object(name, pos, fwd):
    """An empty whose -Z (Godot forward after the Y-up export) looks along fwd."""
    f = Vector(fwd).normalized()
    up = Vector((0, 0, 1))
    x = f.cross(up)
    if x.length < 1e-4:
        x = Vector((1, 0, 0))
    x.normalize()
    y = f
    z = x.cross(y)
    m = Matrix.Identity(4)
    for r in range(3):
        m[r][0], m[r][1], m[r][2], m[r][3] = x[r], y[r], z[r], pos[r]
    e = bpy.data.objects.new(name, None)
    e.empty_display_type = "ARROWS"
    e.matrix_world = m
    bpy.context.scene.collection.objects.link(e)
    return e


def newell(q):
    nx = ny = nz = 0.0
    n = len(q)
    for k in range(n):
        a, c = q[k], q[(k + 1) % n]
        nx += (a[1] - c[1]) * (a[2] + c[2])
        ny += (a[2] - c[2]) * (a[0] + c[0])
        nz += (a[0] - c[0]) * (a[1] + c[1])
    return (nx, ny, nz)


def oriented(q, want, *lists):
    """Reverses q (and the per corner lists with it) when its normal points
    away from want."""
    nrm = newell(q)
    if nrm[0] * want[0] + nrm[1] * want[1] + nrm[2] * want[2] < 0:
        return [q[::-1]] + [None if l is None else l[::-1] for l in lists]
    return [q] + list(lists)
