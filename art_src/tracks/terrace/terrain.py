"""Terrace Pass's land (runs inside Blender from build_terrace.py).

The hillside meets the road everywhere and is stepped into terraces away
from it:
  - near the road the ground follows the road's own height (an inverse
    distance blend of the nearest road samples), so the road sits on a shelf
    cut into the slope: steep banks and rock where the hill stands high above
    it, a drop to the next terrace where it falls away
  - away from the road the natural hillside takes over: the river plain in
    the south (about -4 m), the slope rising north to the col (about 160 m),
    the ridge east of the switchbacks falling away to a side valley
  - on the farmed slope (between about 4 and 150 m) the ground is cut into
    terraces 3 m high with near vertical risers (the walls), wide ones low
    down and narrow ones on the steep upper slope
  - far ridges all round, in layers, out to about 4 km
The ground is one mesh family: 6 m cells by the road (phones 12 m), 24 m
further out, 96 m in the far country; coarse cells carry short skirts so no
seam shows where cell sizes meet.
"""
import math
import kit
from kit import mb, box, cyl, wall_box, tr

B = None
_CACHE = {}
CARVE = []          # functions (x, y) -> metres to cut into the land (the stream's bed)
RIVER_Y = -232.0


DOWN = []           # per lap sample: the side the land falls away (+1 left, -1 right, 0 none)
DOWN_SIDES = [("Valley Straight", -1), ("Mill Esses", 1), ("T2 Terrace Gate", 1), ("First Terrace", 1),
              ("Second Terrace", -1), ("Third Terrace", 1), ("High Terrace", -1), ("T7 Col Sweep", 1),
              ("Ridge Descent", 1), ("T8 Lookout", 1), ("Riverside", 1)]


def _downhill():
    DOWN[:] = [0] * B.N
    for nm, side in DOWN_SIDES:
        a, b = B.span(nm)
        for i in range(B.N):
            if B.in_span(B.LAP.s[i], (a, b)):
                DOWN[i] = side


def init(b):
    global B
    B = b
    _CACHE.clear()
    _BASE.clear()
    LAT.clear()
    CARVE.clear()
    _downhill()


def smoothstep(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def _noise(x, y, f):
    return (math.sin(x * f * 1.7 + 1.3) * math.cos(y * f * 1.3 + 0.7) + math.sin((x + y) * f * 0.9 + 2.1) * 0.6
            + math.sin(x * f * 3.1 - y * f * 2.3) * 0.25) / 1.85


LAT = {}


def _build_lattice():
    """The road's own surface, spread over the land: an inverse distance
    blend (power 2.5, softened over 30 m) of the road samples, on a 24 m
    lattice (numpy), sampled bilinearly. The hillside between the stacked
    switchback legs comes out as the steep headwall they climb."""
    import numpy as np
    xy = np.array(B.LAP.xy)[::3]
    hh = np.array(B.REF)[::3]
    x0, y0, c = -2700.0, -2800.0, 24.0
    nx, ny = int(6400 / c) + 2, int(5800 / c) + 2
    gx = x0 + np.arange(nx) * c
    gy = y0 + np.arange(ny) * c
    X, Y = np.meshgrid(gx, gy, indexing="ij")
    num = np.zeros_like(X)
    den = np.zeros_like(X)
    for k in range(len(xy)):
        d2 = (X - xy[k, 0]) ** 2 + (Y - xy[k, 1]) ** 2 + 900.0
        w = d2 ** -1.25
        num += w * hh[k]
        den += w
    LAT.update({"x0": x0, "y0": y0, "c": c, "nx": nx, "ny": ny, "h": num / den})


def _lattice(x, y):
    c = LAT["c"]
    fx = (x - LAT["x0"]) / c
    fy = (y - LAT["y0"]) / c
    i = max(0, min(LAT["nx"] - 2, int(fx)))
    j = max(0, min(LAT["ny"] - 2, int(fy)))
    tx = min(1.0, max(0.0, fx - i))
    ty = min(1.0, max(0.0, fy - j))
    h = LAT["h"]
    return (h[i, j] * (1 - tx) * (1 - ty) + h[i + 1, j] * tx * (1 - ty) + h[i, j + 1] * (1 - tx) * ty
            + h[i + 1, j + 1] * tx * ty)


def natural(x, y):
    """The hillside without the road's shelf."""
    if not LAT:
        _build_lattice()
    h = _lattice(x, y)
    # north of the top terrace (and well away from the road) the mountain keeps rising
    h += 0.4 * max(0.0, y - 720.0)
    # east of the ridge the land falls to a side valley
    h -= min(70.0, 0.45 * max(0.0, x - 1110.0))
    # west of the chapel the hill rises gently
    h += 0.22 * max(0.0, -80.0 - x)
    # south of the river road a steep bank down to the river and its plain
    river = smoothstep(178.0, -(RIVER_Y + 18.0), -y)
    h = h * (1.0 - river) + (-4.0 + 0.04 * max(0.0, x - 100.0)) * river
    if y < RIVER_Y - 20:
        h = -4.0 + 0.22 * (RIVER_Y - 20 - y)
    h += 3.0 * _noise(x, y, 0.006) + 1.2 * _noise(x, y, 0.02)
    return h


def far_mountains(x, y):
    """The far ridges: rising beyond about 1.2 km from the middle of the lap."""
    cx, cy = 560.0, 60.0
    r = math.hypot(x - cx, y - cy)
    a = math.atan2(y - cy, x - cx)
    rise = smoothstep(1100.0, 2600.0, r)
    peaks = 260.0 + 160.0 * math.sin(a * 3.0 + 0.4) + 110.0 * math.sin(a * 7.0 + 1.9) + 60.0 * math.sin(a * 13.0)
    # rock crests: ridged noise sharpens the skyline into broken outlines
    n1 = 1.0 - abs(_noise(x, y, 0.0021))
    n2 = 1.0 - abs(_noise(x + 900.0, y - 400.0, 0.0057))
    crest = 140.0 * n1 ** 4 + 45.0 * n2 ** 3
    return rise * (peaks + 80.0 * _noise(x, y, 0.0012) + crest)


def road_blend(x, y):
    """(height the road gives here, distance to the nearest barrier face)."""
    pts = B.KD.find_n((x, y, 0.0), 12)
    num = den = 0.0
    for co, i, d in pts:
        w = 1.0 / (d * d + 9.0)
        num += B.REF[i] * w
        den += w
    return num / den, B.road_clear(x, y)


TERRACE_STEP = 2.0
# where the hillside is cut into terraces (map x0, x1, y0, y1): above the
# switchbacks, the bowl the High Terrace looks across, the slopes above the village
TERRACE_AREAS = [(140.0, 560.0, 380.0, 720.0), (470.0, 820.0, 230.0, 600.0), (-280.0, 140.0, 90.0, 420.0)]
_BASE = {}


def in_terraces(x, y):
    for x0, x1, y0, y1 in TERRACE_AREAS:
        if x0 <= x <= x1 and y0 <= y <= y1:
            return True
    return False


# Weir Knoll: the rock spur inside the T9 Weir that the old slate workings
# (the covered shortcut) run through; a broken crest, steep on the river side
KNOLL = (-30.0, -150.0, 30.0, 66.0)     # centred in the bend's infield: its shoulder stands between the lap and the gallery


def knoll(x, y):
    """Weir Knoll: a rounded rocky top on broken ledges. A broad dome (flat
    over its middle third), its flanks stepped in uneven 3 to 5 m benches
    that wander round it, so the slopes read as ledges, not a cone."""
    kx, ky, kh, kr = KNOLL
    d = math.hypot(x - kx, y - ky) / kr
    if d > 1.6:
        return 0.0
    t = 1.0 - smoothstep(0.3, 1.45, d + 0.08 * _noise(x, y, 0.05))
    h = kh * t * t * (3.0 - 2.0 * t)
    # ledges: the height steps a little at each bench, unevenly
    step = 3.5 + 1.5 * (0.5 + 0.5 * _noise(x + 40.0, y, 0.03))
    f = h / step
    lv = math.floor(f)
    ledge = (lv + smoothstep(0.55, 1.0, f - lv)) * step
    w = smoothstep(0.35, 0.6, d) * (1.0 - smoothstep(1.2, 1.5, d))
    return h * (1.0 - 0.6 * w) + ledge * 0.6 * w


def base_height(x, y):
    """The land before it is cut into terraces: the hill, the road's shelf,
    the drop below the outside rail, the stream's bed."""
    key = (round(x, 2), round(y, 2))
    if key in _BASE:
        return _BASE[key]
    nat = natural(x, y) + far_mountains(x, y) + knoll(x, y)
    rh, clear = road_blend(x, y)
    # the road's shelf: its height out to 10 m past the barrier, then the
    # bank to the natural hill over a width that grows with the difference
    diff = abs(nat - rh)
    reach = 8.0 + min(45.0, diff * 0.7)
    w = smoothstep(4.0, reach, clear)
    h = rh * (1.0 - w) + nat * w
    # the outside edge falls away: on the downhill side of the road the land
    # drops below the rail at about 45 degrees, so the player looks down and out
    i, _d = B.nearest(x, y)
    side = DOWN[i] if DOWN else 0
    if side != 0 and clear > 0.0 and B.LAP.h[i] > 12.0 and B.lateral(i, x, y) * side > 0:
        drop = B.LAP.h[i] - 1.2 - 1.05 * max(0.0, clear - 1.0)
        # no trench: below the drop the land eases back up to the hill over a
        # couple of hundred metres (a hollow falling away, not a canyon)
        dip = 38.0 * (1.0 - smoothstep(30.0, 280.0, clear))
        h = max(min(h, max(drop, nat - dip)), -6.0)
    for f in CARVE:
        h -= f(x, y)
    if B.shortcuts.CUTS:
        h = B.shortcuts.bank_cap(x, y, h)
    _BASE[key] = (h, clear)
    return h, clear


def base_slope(x, y):
    hx = base_height(x + 4.0, y)[0] - base_height(x - 4.0, y)[0]
    hy = base_height(x, y + 4.0)[0] - base_height(x, y - 4.0)[0]
    return math.hypot(hx, hy) / 8.0


def terrace_weight(x, y, h, clear):
    """Terraces only on slopes gentle enough for a real tread: a 2 m riser on
    a slope of 0.1 to 0.25 gives treads 8 to 20 m deep. Steeper ground (the
    drops below the rail, the cuttings) stays rock, scree and scrub."""
    if not in_terraces(x, y) or not (2.0 < h < 150.0):
        return 0.0
    # no terraces in the first 40 m from the road (seen up close they read as planks)
    return smoothstep(40.0, 70.0, clear) * (1.0 - smoothstep(0.24, 0.34, base_slope(x, y)))


def height(x, y):
    key = (round(x, 2), round(y, 2))
    if key in _CACHE:
        return _CACHE[key]
    h, clear = base_height(x, y)
    t = terrace_weight(x, y, h, clear)
    if t > 0.0:
        f = h / TERRACE_STEP
        lv = math.floor(f)
        # phones sample the land at 8 to 12 m: a sharp riser between two
        # samples makes slivers, so their risers are a steep ramp instead
        stepped = (lv + (smoothstep(0.9, 1.0, f - lv) if B.HI else smoothstep(0.55, 1.0, f - lv))) * TERRACE_STEP
        h = h * (1.0 - t) + stepped * t
    _CACHE[key] = h
    return h


def terrace_dir(x, y):
    """(contour direction 0..1 of a half turn, crop rows here) for the ground's vertex colour."""
    h1 = base_height(x + 3.0, y)[0] - base_height(x - 3.0, y)[0]
    h2 = base_height(x, y + 3.0)[0] - base_height(x, y - 3.0)[0]
    a = (math.atan2(h2, h1) + math.pi * 0.5) % math.pi
    lv = math.floor(base_height(x, y)[0] / TERRACE_STEP)
    rows = 1.0 if (lv * 7919) % 5 in (0, 2) else 0.0
    return a / math.pi, rows


def terrace_walls(g, xa, ya, c, sec):
    """Dry stone risers in one ground cell: where a terrace level's contour
    crosses the cell (marching squares on the unstepped land), a wall from
    the tread below to the tread above, facing downhill, with a coping."""
    pts = [(xa, ya), (xa + c, ya), (xa + c, ya + c), (xa, ya + c)]
    hb = [base_height(px, py) for px, py in pts]
    hs = [v[0] for v in hb]
    if min(v[1] for v in hb) < 45.0 or not all(in_terraces(px, py) for px, py in pts):
        return 0
    if max(base_slope(px, py) for px, py in pts) > 0.3:
        return 0
    lo, hi = min(hs), max(hs)
    n = 0
    L = (math.floor(lo / TERRACE_STEP) + 1) * TERRACE_STEP
    while L <= hi:
        iso = L - 0.05 * TERRACE_STEP
        cross = []
        for k in range(4):
            a, b = k, (k + 1) % 4
            ha, hb_ = hs[a], hs[b]
            if (ha - iso) * (hb_ - iso) < 0:
                t = (iso - ha) / (hb_ - ha)
                cross.append((pts[a][0] + (pts[b][0] - pts[a][0]) * t, pts[a][1] + (pts[b][1] - pts[a][1]) * t))
        if len(cross) >= 2:
            (x0, y0), (x1, y1) = cross[0], cross[1]
            z0, z1 = L - TERRACE_STEP - 0.3, L + 0.22
            # downhill: towards the lowest corner
            low = pts[hs.index(lo)]
            q = [(x0, y0, z0), (x1, y1, z0), (x1, y1, z1), (x0, y0, z1)]
            mx, my = (x0 + x1) * 0.5, (y0 + y1) * 0.5
            q = kit.oriented(q, (low[0] - mx, low[1] - my, 0.0))[0]
            uvs = [(p[0] + p[1], p[2]) for p in q]
            g.poly(q, [(p[0], p[1]) for p in q], False, None, [(0.0, 1.0, 0.35, 1.0)] * 4)
            n += 1
        L += TERRACE_STEP
    return n


def kind(x, y):
    """ground shader COLOR.b: 0.35 terraces (turf or crop rows on the treads,
    dry stone on the risers), 0.45 meadow, 0.55 river gravel and bare earth,
    0.65 slate rock, 0.75 scree below the cuttings."""
    h = height(x, y)
    hx = height(x + 4.0, y) - h
    hy = height(x, y + 4.0) - h
    slope = math.hypot(hx, hy) / 4.0
    if in_terraces(x, y) and B.road_clear(x, y) > 12.0 and terrace_weight(x, y, h, B.road_clear(x, y)) > 0.5:
        return 0.35
    if slope > 0.85:
        return 0.65
    if slope > 0.55 and B.road_clear(x, y) < 40.0:
        return 0.75
    if y < RIVER_Y + 40:
        return 0.55
    return 0.45


def water(x, y):
    return abs(y - RIVER_Y) < 14.0 + 4.0 * math.sin(x * 0.01) and x > -400.0


# --------------------------------------------------------------------------
def build_ground():
    hi = B.HI
    fine = 6.0 if hi else 12.0
    mid = 24.0
    far = 96.0 if hi else 192.0
    x0, x1, y0, y1 = -2600.0, 3600.0, -2700.0, 2900.0
    cells = 0

    def vert(x, y):
        h = height(x, y)
        cap = B.shortcuts.ground_cap(x, y)
        if cap is not None:
            h = min(h, cap)
        if B.road_clear(x, y) < (0.5 if hi else 1.0):
            h -= 0.8
        return h + 0.08

    def quad(xa, ya, c, skirt):
        nonlocal cells
        cx, cy = xa + c / 2, ya + c / 2
        if water(cx, cy) and c <= mid:
            return
        if c <= mid and (B.shortcuts.drop_cell(xa, ya, c) or B.shortcuts.portal_hole(xa, ya, c)):
            return
        hs = [vert(xa, ya), vert(xa + c, ya), vert(xa + c, ya + c), vert(xa, ya + c)]
        sec = B.sector_at(cx, cy) if c < far else 0
        name = "s%02d_ground" % sec if c < far else "terrain_far"
        g = mb(name, "ground", smooth=True)
        k = kind(cx, cy) if c < far else 0.45
        pts = [(xa, ya, hs[0]), (xa + c, ya, hs[1]), (xa + c, ya + c, hs[2]), (xa, ya + c, hs[3])]
        cr, rows = (0.0, 0.0)
        if c <= mid and in_terraces(cx, cy):
            cr, rows = terrace_dir(cx, cy)
        # COLOR.g: how far from the road (0 at the barrier, 1 from 40 m): the
        # ground shader lays the cuttings' layered earth and grass lip near it
        near = [min(1.0, max(0.0, B.road_clear(p[0], p[1]) / 40.0)) if c <= mid else 1.0 for p in pts]
        g.poly(pts, [(p[0], p[1]) for p in pts], None, None, [(cr, nr, k, rows) for nr in near])
        cells += 1
        if c < mid and in_terraces(cx, cy) and hi:
            terrace_walls(g, xa, ya, c, sec)
        # phones: a skirt only on the edges that meet finer cells (the 12 m
        # band by the road, the terraces), where a slit would show
        if skirt and (hi or (c < far and B.road_clear(cx, cy) < 140.0)):
            for (a, b), (ex, ey) in zip(((0, 1), (1, 2), (2, 3), (3, 0)), ((0, -1), (1, 0), (0, 1), (-1, 0))):
                if not hi:
                    nxc, nyc = cx + ex * c, cy + ey * c
                    if not (B.road_clear(nxc, nyc) < mid + 46.0 or in_terraces(nxc, nyc)):
                        continue
                pa, pb = pts[a], pts[b]
                q = [pb, pa, (pa[0], pa[1], pa[2] - 3.0), (pb[0], pb[1], pb[2] - 3.0)]
                g.poly(q, [(0, 0)] * 4, None, None, [(0.0, 1.0, k, 1.0)] * 4)

    nx, ny = int((x1 - x0) / far), int((y1 - y0) / far)
    for gy in range(ny):
        for gx in range(nx):
            xa, ya = x0 + gx * far, y0 + gy * far
            cx, cy = xa + far / 2, ya + far / 2
            if not (B.BOUNDS[0] - far < cx < B.BOUNDS[1] + far and B.BOUNDS[2] - far < cy < B.BOUNDS[3] + far):
                quad(xa, ya, far, True)
                continue
            if B.road_clear(cx, cy) > 230.0:
                quad(xa, ya, far, True)
                continue
            nm = int(round(far / mid))
            big = set()
            if not hi:
                # phones: 48 m cells well away from the road (a quarter of the triangles)
                for a in range(0, nm, 2):
                    for c in range(0, nm, 2):
                        xb, yb = xa + a * mid, ya + c * mid
                        corners = [(xb + u * 2 * mid, yb + v * 2 * mid) for u in (0.0, 0.5, 1.0) for v in (0.0, 0.5, 1.0)]
                        if min(B.road_clear(px, py) for px, py in corners) > 90.0 and not any(in_terraces(px, py) for px, py in corners):
                            quad(xb, yb, 2 * mid, True)
                            big.update({(a, c), (a + 1, c), (a, c + 1), (a + 1, c + 1)})
            for a in range(nm):
                for c in range(nm):
                    if (a, c) in big:
                        continue
                    xm, ym = xa + a * mid, ya + c * mid
                    if in_terraces(xm + mid / 2, ym + mid / 2):
                        # phones: the bowl the High Terrace looks across stays stepped
                        tf = 4.0 if hi else (12.0 if (TERRACE_AREAS[1][0] <= xm < TERRACE_AREAS[1][1] and TERRACE_AREAS[1][2] <= ym < TERRACE_AREAS[1][3]) or B.road_clear(xm + mid / 2, ym + mid / 2) < mid + 34.0 else 24.0)
                        k = int(round(mid / tf))
                        for p in range(k):
                            for q in range(k):
                                quad(xm + p * tf, ym + q * tf, tf, False)
                    elif B.road_clear(xm + mid / 2, ym + mid / 2) < mid + (50.0 if hi else 34.0):
                        k = int(round(mid / fine))
                        for p in range(k):
                            for q in range(k):
                                quad(xm + p * fine, ym + q * fine, fine, False)
                    else:
                        quad(xm, ym, mid, True)
    print("terrain: %d ground cells" % cells)


def build_terraces():
    """Stage 1: the terraces are the ground's own steps (terrain.height);
    their dry stone walls and crops come with the art."""
    pass


def build_river():
    w = mb("water", "water", smooth=False)
    x = -400.0
    while x < 1500.0:
        xb = x + 40.0
        ya0 = RIVER_Y - 14.0 - 4.0 * abs(math.sin(x * 0.01)) - 2.0
        ya1 = RIVER_Y + 14.0 + 4.0 * abs(math.sin(x * 0.01)) + 2.0
        pts = [(x, ya0, -5.2), (xb, ya0, -5.2), (xb, ya1, -5.2), (x, ya1, -5.2)]
        w.poly(pts, [(p[0], p[1]) for p in pts], False, None, [(0.0, 1.0, 0.0, 1.0)] * 4)
        x = xb


def build_far_ridges():
    """The far country is the ground mesh itself (far_mountains); nothing more at stage 1."""
    pass


def build_features():
    """Stage 1 shapes: the mill by the bridge, the chapel by T10, farm sheds
    on the terraces, the weir."""
    build_crest_posts()
    # the valley's own buildings (valley.py) replace the stage one shapes


def build_crest_posts():
    """A cue before each blind crest: white marker posts with red reflector
    heads behind both barriers every 10 m over the 100 m before the crest,
    so the line of posts shows where the road goes before the road does."""
    pr_name = "s%02d_props_near"
    for nm, f in (("T7 Col Sweep", 0.45), ("Riverside", 0.7)):
        crest = B.S(nm, f)
        for k in range(11):
            s = crest - 100.0 + k * 10.0
            i = B.I(s)
            pr = mb(pr_name % B.sector_of_index(i), "props")
            for side in (1, -1):
                o = B.LAP.wall_offset(i, side) + B.WALL_T + 0.35
                p = B.LAP.point(i, side * o, 0.0)
                M = kit.frame((p[0], p[1], p[2]), B.LAP.tangent[i])
                # cream posts with a cherry red band and an amber reflector
                box(pr, M, -0.08, 0.08, -0.08, 0.08, -0.3, 1.9, "cream")
                box(pr, M, -0.09, 0.09, -0.09, 0.09, 1.45, 1.85, "cherry")
                box(pr, M, -0.04, 0.04, -0.1, -0.08, 1.55, 1.75, "reflector", faces=("front",))
