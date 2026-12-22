"""A clean modelled wheel in the generated wheel's spoke design (Blender bmesh).

Built round its own axle at the origin, axle along X, the outer face toward
+X for a left wheel (side = 1) or -X for a right wheel (side = -1).
Materials (slot names): tyre, wheel_cover (spokes, lip), satin (barrel),
gloss_black (hub ring, wheel well behind), metal (bolts), brake_disc (disc),
badge_cap (centre cap, UV 0..1 over the disc as seen from outside).
"""
import math
import bmesh
from mathutils import Vector

# per level: segments round the wheel, tyre profile detail, spoke rows, disc
DETAIL = {
    "top": dict(seg=96, prof=2, spoke_rows=4, disc=True, bolts=True, cap=True),
    0: dict(seg=64, prof=2, spoke_rows=3, disc=True, bolts=True, cap=True),
    1: dict(seg=40, prof=1, spoke_rows=2, disc=True, bolts=False, cap=True),
    2: dict(seg=24, prof=0, spoke_rows=1, disc=False, bolts=False, cap=True),
    3: dict(seg=14, prof=-1, spoke_rows=1, disc=False, bolts=False, cap=False),
}


def tyre_profile(R, W, RR, level):
    """(x, r) from the inner bead round the tread to the outer bead, x outward."""
    hw = W / 2.0
    side = R - RR
    pts_in = [(-hw * 0.86, RR), (-hw * 0.97, RR + side * 0.25), (-hw, RR + side * 0.5), (-hw * 0.985, RR + side * 0.72),
              (-hw * 0.94, RR + side * 0.88), (-hw * 0.86, R - 0.004)]
    if level < 1:
        pts_in = [pts_in[0], pts_in[2], pts_in[4], pts_in[5]] if level == 0 else [pts_in[0], pts_in[2], pts_in[5]]
    tread = []
    if level >= 1:
        grooves = [-0.5, -0.17, 0.17, 0.5] if level >= 2 else [-0.3, 0.3]
        xs = [-hw * 0.8]
        for g in grooves:
            gx = g * hw
            xs += [gx - 0.007, gx - 0.0055, gx + 0.0055, gx + 0.007]
        xs += [hw * 0.8]
        for x in xs:
            r = R
            for g in grooves:
                if abs(x - g * hw) < 0.006:
                    r = R - 0.006
            tread.append((x, r))
    else:
        tread = [(-hw * 0.4, R), (hw * 0.4, R)]
    pts_out = [(-x, r) for x, r in reversed(pts_in)]
    return pts_in + tread + pts_out


def _quad(bm, vs, mat_idx, uvl, uvs, flip):
    if flip:
        vs = list(reversed(vs))
        uvs = list(reversed(uvs))
    try:
        f = bm.faces.new(vs)
    except ValueError:
        return None
    f.material_index = mat_idx
    for l, uv in zip(f.loops, uvs):
        l[uvl].uv = uv
    return f


def _box_sweep(bm, path, widths, x0, x1, mat, uvl, flip):
    """A spoke arm: a quad tube along a polar path in the wheel plane.
    path: list of (r, a) points; widths: half width (m) at each point; x0..x1 its depth."""
    rings = []
    n = len(path)
    for i, (r, a) in enumerate(path):
        p = Vector((0.0, r * math.cos(a), r * math.sin(a)))
        # direction along the path
        j0, j1 = max(0, i - 1), min(n - 1, i + 1)
        q0 = Vector((0.0, path[j0][0] * math.cos(path[j0][1]), path[j0][0] * math.sin(path[j0][1])))
        q1 = Vector((0.0, path[j1][0] * math.cos(path[j1][1]), path[j1][0] * math.sin(path[j1][1])))
        t = (q1 - q0).normalized()
        sd = Vector((0.0, -t.z, t.y))
        w = widths[i]
        # the face is crowned: centre a little proud of the edges
        xf = x1 + (0.004 if x1 >= x0 else -0.004)
        ring = [bm.verts.new((x0, *(p - sd * w * 0.8)[1:])), bm.verts.new((x1, *(p - sd * w)[1:])),
                bm.verts.new((xf, *p[1:])), bm.verts.new((x1, *(p + sd * w)[1:])),
                bm.verts.new((x0, *(p + sd * w * 0.8)[1:]))]
        rings.append(ring)
    for i in range(n - 1):
        for k in range(4):
            vs = [rings[i][k], rings[i + 1][k], rings[i + 1][k + 1], rings[i][k + 1]]
            _quad(bm, vs, mat, uvl, [(0.5, 0.5)] * 4, flip)
    return rings


def _lug(bm, mat, a0, a1, x0, x1, r0, r1, r_out=None):
    """One rubber block on the tyre: angles a0..a1, x0..x1 across, radii r0 (root) to r1 (top); r_out, when given,
    is the top radius at x1 (a shoulder block running down the sidewall)."""
    r_out = r1 if r_out is None else r_out
    vs = []
    for x, rt in ((x0, r1), (x1, r_out)):
        for a in (a0, a1):
            for r in (r0, rt):
                vs.append(bm.verts.new((x, r * math.cos(a), r * math.sin(a))))
    q = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (1, 5, 7, 3), (0, 2, 6, 4)]
    fs = []
    for f in q:
        try:
            fs.append(bm.faces.new([vs[i] for i in f]))
        except ValueError:
            pass
    for f in fs:
        f.material_index = mat
    bmesh.ops.recalc_face_normals(bm, faces=fs)
    return fs


def tread_blocks(bm, mats, R, W, side, level, tread):
    """An open block tread: two staggered rows of blocks on the crown and shoulder blocks that run down onto the
    sidewall, standing `depth` proud of the tyre's crown (built at R - depth)."""
    n = int(tread.get("blocks", 40)) * (3 if level == 1 else 5) // 5
    dp = float(tread.get("depth", 0.016))
    hw = W / 2.0
    pitch = 2 * math.pi / n
    for i in range(n):
        for row in (-1, 1):
            a = pitch * (i + (0.5 if row > 0 else 0.0))
            w = pitch * 0.30
            x0, x1 = sorted((row * hw * 0.06, row * hw * 0.46))
            _lug(bm, mats["tyre"], a - w, a + w, x0 * side, x1 * side, R - dp - 0.003, R)
            b = a + pitch * 0.5
            xs, xe = row * hw * 0.52, row * hw * 0.99
            _lug(bm, mats["tyre"], b - w * 1.1, b + w * 1.1, xs * side, xe * side, R - dp - 0.003, R, R - 0.006)
            if level != 1:
                xe2 = row * hw * 1.035
                _lug(bm, mats["tyre"], b - w * 0.9, b + w * 0.9, xe * side, xe2 * side, R - 0.05, R - 0.01, R - 0.03)


def build_wheel(bm, mats, R, W, RR, level, side, spokes=7, split=True, uv_name="UVMap", tread=None):
    """Adds the wheel to bm (axle at the origin). mats: slot name -> material index. tread: an open block tread
    (dict: blocks, depth) at the top level, LOD0 and LOD1; None (the default) keeps the plain road tyre."""
    d = DETAIL[level]
    seg = d["seg"]
    uvl = bm.loops.layers.uv.get(uv_name) or bm.loops.layers.uv.new(uv_name)
    flip = side < 0
    hw = W / 2.0
    # tyre
    if tread and level in ("top", 0, 1):
        tread_blocks(bm, mats, R, W, side, level, tread)
        R = R - float(tread.get("depth", 0.016))
    prof = tyre_profile(R, W, RR, d["prof"])
    if tread and level in ("top", 0, 1):
        # the carcass: a closed inner wall from bead to bead, both faces, so nothing shows through past the rim
        for rr_, inward in ((RR - 0.001, True), (RR - 0.003, False)):
            ring = [[bm.verts.new((x * side, rr_ * math.cos(2 * math.pi * i / seg), rr_ * math.sin(2 * math.pi * i / seg))) for i in range(seg)]
                    for x in (-hw * 0.9, hw * 0.9)]
            for i in range(seg):
                i2 = (i + 1) % seg
                f = _quad(bm, [ring[0][i], ring[0][i2], ring[1][i2], ring[1][i]], mats["tyre"], uvl, [(0.5, 0.02)] * 4, False)
                if f is not None:
                    f.normal_update(); c = f.calc_center_median(); out = Vector((0.0, c.y, c.z))
                    if (f.normal.dot(out) > 0) == inward: f.normal_flip()
    acc = [0.0]
    for i in range(1, len(prof)):
        acc.append(acc[-1] + math.dist(prof[i], prof[i - 1]))
    vv = [a / acc[-1] for a in acc]
    rings = []
    for i in range(seg):
        a = 2 * math.pi * i / seg
        rings.append([bm.verts.new((x * side, r * math.cos(a), r * math.sin(a))) for x, r in prof])
    for i in range(seg):
        i2 = (i + 1) % seg
        u1, u2 = i / seg, (i + 1) / seg
        for k in range(len(prof) - 1):
            vs = [rings[i][k], rings[i2][k], rings[i2][k + 1], rings[i][k + 1]]
            _quad(bm, vs, mats["tyre"], uvl, [(u1, vv[k]), (u2, vv[k]), (u2, vv[k + 1]), (u1, vv[k + 1])], flip)
    # rim: the lip (outer flange) and the barrel behind the spokes
    x_face = hw * 0.80          # spoke face plane
    lip = [(RR, hw * 0.86, "wheel_cover"), (RR - 0.004, hw * 0.93, "wheel_cover"), (RR - 0.016, hw * 0.92, "wheel_cover"),
           (RR - 0.024, hw * 0.78, "satin"), (RR - 0.026, -hw * 0.80, "satin"), (RR * 0.42, -hw * 0.80, None)]
    if level == 3:
        lip = [(RR, hw * 0.86, "wheel_cover"), (RR - 0.02, hw * 0.86, "satin"), (RR - 0.026, -hw * 0.7, "satin"), (RR * 0.42, -hw * 0.7, None)]
    lr = []
    for r, x, m in lip:
        lr.append([bm.verts.new((x * side, r * math.cos(2 * math.pi * i / seg), r * math.sin(2 * math.pi * i / seg))) for i in range(seg)])
    for k in range(len(lip) - 1):
        m = lip[k][2]
        for i in range(seg):
            i2 = (i + 1) % seg
            vs = [lr[k][i], lr[k][i2], lr[k + 1][i2], lr[k + 1][i]]
            _quad(bm, vs, mats[m if k < len(lip) - 2 else "gloss_black"], uvl, [(0.5, 0.5)] * 4, flip)
    # the hub: a raised boss with the centre cap
    hub_r = 0.075
    cap_r = 0.034
    hub = [(0.0, x_face + 0.012, "badge_cap"), (cap_r, x_face + 0.012, "wheel_cover"), (cap_r + 0.006, x_face + 0.010, "wheel_cover"),
           (hub_r, x_face + 0.004, "wheel_cover"), (hub_r + 0.004, x_face - 0.02, None)]
    if not d["cap"]:
        hub = [(0.0, x_face + 0.010, "wheel_cover"), (hub_r, x_face + 0.004, "wheel_cover"), (hub_r + 0.004, x_face - 0.02, None)]
    hv = []
    for r, x, m in hub:
        if r == 0.0:
            hv.append([bm.verts.new((x * side, 0.0, 0.0))] * seg)
        else:
            hv.append([bm.verts.new((x * side, r * math.cos(2 * math.pi * i / seg), r * math.sin(2 * math.pi * i / seg))) for i in range(seg)])
    for k in range(len(hub) - 1):
        m = hub[k][2]
        for i in range(seg):
            i2 = (i + 1) % seg
            if hub[k][0] == 0.0:
                vs = [hv[k][0], hv[k + 1][i], hv[k + 1][i2]]
                # UV 0..1 over the cap as seen from outside (u to the viewer's right)
                uvs = [(0.5 + 0.5 * (-side) * v.co.y / cap_r * -1.0, 0.5 + 0.5 * v.co.z / cap_r) for v in vs]
            else:
                vs = [hv[k][i], hv[k + 1][i], hv[k + 1][i2], hv[k][i2]]
                uvs = [(0.5, 0.5)] * 4
            if flip:
                vs = list(reversed(vs))
                uvs = list(reversed(uvs))
            try:
                f = bm.faces.new(vs)
            except ValueError:
                continue
            f.material_index = mats[m]
            for l, uv in zip(f.loops, uvs):
                l[uvl].uv = uv
    # bolts
    if d["bolts"]:
        for j in range(5):
            a = 2 * math.pi * (j + 0.5) / 5
            c = Vector((0.0, 0.052 * math.cos(a), 0.052 * math.sin(a)))
            r0, r1 = [], []
            for h in range(6):
                b = 2 * math.pi * h / 6
                off = Vector((0.0, math.cos(b), math.sin(b))) * 0.009
                r0.append(bm.verts.new(((x_face + 0.006) * side, *(c + off)[1:])))
                r1.append(bm.verts.new(((x_face + 0.013) * side, *(c + off * 0.8)[1:])))
            for h in range(6):
                h2 = (h + 1) % 6
                _quad(bm, [r0[h], r0[h2], r1[h2], r1[h]], mats["metal"], uvl, [(0.5, 0.5)] * 4, flip)
            top = r1 if not flip else list(reversed(r1))
            f = bm.faces.new(top)
            f.material_index = mats["metal"]
    # spokes: each leaves the hub as one arm and splits in two toward the rim
    rows = d["spoke_rows"]
    r_hub, r_split, r_rim = hub_r - 0.004, 0.45 * RR + 0.03, RR - 0.018
    sp = 2 * math.pi / spokes
    for s in range(spokes):
        a0 = sp * s + math.pi / 2
        n1 = rows + 1
        path = [(r_hub + (r_split - r_hub) * t / rows, a0) for t in range(n1)]
        x0, x1 = (x_face - 0.034), x_face
        if side < 0:
            x0, x1 = -x0, -x1
        _box_sweep(bm, path, [0.019 - 0.004 * t / rows for t in range(n1)], x0, x1, mats["wheel_cover"], uvl, flip ^ (side < 0))
        if split:
            for arm in (-1, 1):
                spread = sp * 0.17
                pa = [(r_split + (r_rim - r_split) * t / rows, a0 + arm * spread * (math.sin(0.5 * math.pi * t / rows))) for t in range(n1)]
                _box_sweep(bm, pa, [0.0115 - 0.002 * t / rows for t in range(n1)], x0, x1, mats["wheel_cover"], uvl, flip ^ (side < 0))
    # brake disc (spins with the wheel), seen through the spokes
    if d["disc"]:
        disc = [(0.30 * RR + 0.06, -0.02, "brake_disc"), (RR - 0.045, -0.02, "brake_disc"), (RR - 0.045, -0.055, "gloss_black"),
                (0.30 * RR + 0.06, -0.055, "gloss_black")]
        dv = [[bm.verts.new((x * side, r * math.cos(2 * math.pi * i / seg), r * math.sin(2 * math.pi * i / seg))) for i in range(seg)]
              for r, x, m in disc]
        for k in range(3):
            m = disc[k][2]
            for i in range(seg):
                i2 = (i + 1) % seg
                vs = [dv[k][i], dv[k][i2], dv[k + 1][i2], dv[k + 1][i]]
                uvs = [((i + (1 if v in (dv[k][i2], dv[k + 1][i2]) else 0)) / seg * 8.0, (0 if v in dv[k] else 1)) for v in vs]
                _quad(bm, vs, mats[m], uvl, uvs, not flip if k == 0 else flip)


def build_caliper(bm, mats, R, W, RR, side, uv_name="UVMap"):
    """The caliper (fixed to the car: it does not spin), behind the spokes at the
    trailing upper side of the disc. Axle at the origin, same axes as the wheel."""
    uvl = bm.loops.layers.uv.get(uv_name) or bm.loops.layers.uv.new(uv_name)
    flip = side < 0
    r0, r1 = RR - 0.075, RR - 0.025
    a_c = math.radians(35.0)      # up and toward the tail (+Y)
    a_span = math.radians(28.0)
    n = 8
    rings = []
    for i in range(n + 1):
        a = a_c - a_span + 2 * a_span * i / n
        ca, sa = math.cos(a), math.sin(a)
        ring = []
        for r, x in ((r0, -0.005), (r1, -0.005), (r1 + 0.004, -0.04), (r1, -0.075), (r0, -0.075), (r0 - 0.004, -0.04)):
            ring.append(bm.verts.new((x * side, r * sa, r * ca)))
        rings.append(ring)
    m = mats["satin"]
    for i in range(n):
        for k in range(6):
            k2 = (k + 1) % 6
            _quad(bm, [rings[i][k], rings[i + 1][k], rings[i + 1][k2], rings[i][k2]], m, uvl, [(0.995, 0.995)] * 4, not flip)
    for ring, fl in ((rings[0], flip), (rings[-1], not flip)):
        vs = ring if not fl else list(reversed(ring))
        try:
            f = bm.faces.new(vs)
            f.material_index = m
        except ValueError:
            pass
