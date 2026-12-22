"""Terrace Pass's two hidden shortcuts. Skill pays, rails don't: both leave
the lap through a gap a driver has to know, and neither is a rail to lean on.

  old_workings  through the old slate workings in Weir Knoll, the rock spur
                inside the T9 Weir: off the right of the Riverside through a
                gap in the wall behind a spoil heap, along the old gallery
                round its pillar (covered: no Updraft), out onto the Weir
                Rise. Wheels and hover.
  mill_pond     inside the T1 Bridge Turn: off the left of the Valley
                Straight through a gap in the wall at a field gate, across the
                meadow and the mill's pond where the stream is held back
                (open water: hover only), up onto the Mill Esses.

Pure Python for the geometry (finish_json.py imports it outside Blender);
build() runs inside Blender from build_terrace.py. Map coordinates: x east,
y north, z up. Godot gets (x, z, -y). The code is Kiln's (the Kiln Hall) and
Lowtide's (the Boating Pond), with the pond set where the cut meets the stream.
"""
import math

DEFS = [
    {
        "id": "old_workings",
        "name": "Old Workings",
        "entry_s": 3350.6, "exit_s": 3622.0,
        "handles": (60.0, 60.0),
        "mid_push": (-4.0, 20.0),             # the kink round the old working's pillar
        "side": -1,
        "width": 11.0,                    # room round the pillar's kink for a sliding hover car
        "drive_types": ["wheels", "hover"],
        "surface": "road",
        "covered": True,
        "ceiling": 6.0,
        "design_gain": [1.0, 2.5],
        "measured_gain": {},
        "frame_share": 0.0,
        "ai": {"min_difficulty": "pro", "take_rate": {"rookie": 0.0, "pro": 0.2, "legend": 0.6}},
        "hidden_by": "a gap in the right hand wall at the end of the Riverside behind a spoil heap of broken slate; "
                     "an old quarry track runs into the slate workings under Weir Knoll and out onto the Weir Rise",
    },
    {
        "id": "mill_pond",
        "name": "Mill Pond",
        "entry_s": 150.0, "exit_s": 430.0,
        "handles": (90.0, 70.0),
        "side": 1,
        "width": 10.0,
        "drive_types": ["hover"],
        "surface": "gravel",
        "covered": False,
        "pond": True,
        "design_gain": [1.0, 2.5],
        "measured_gain": {},
        "frame_share": 0.0,
        "ai": {"min_difficulty": "pro", "take_rate": {"rookie": 0.0, "pro": 0.2, "legend": 0.6}},
        "hidden_by": "a field gate in the left hand wall of the Valley Straight, past the grandstand; a cart track "
                     "runs across the meadow, over the mill's pond and up beside the stream to the Mill Esses",
    },
]
GUTTER = 0.5
EDGE_CLEAR = 5.0      # metres past the barrier line before the gallery's grade begins
WALL_T = 0.62


def _bezier(p0, t0, l0, p3, t3, l3, n=600):
    p1 = (p0[0] + t0[0] * l0, p0[1] + t0[1] * l0)
    p2 = (p3[0] - t3[0] * l3, p3[1] - t3[1] * l3)
    out = []
    for k in range(n + 1):
        t = k / float(n)
        a, b, c, d = (1 - t) ** 3, 3 * (1 - t) ** 2 * t, 3 * (1 - t) * t * t, t ** 3
        out.append((a * p0[0] + b * p1[0] + c * p2[0] + d * p3[0], a * p0[1] + b * p1[1] + c * p2[1] + d * p3[1]))
    return out


def _resample(pts, step=2.0):
    d = [0.0]
    for i in range(1, len(pts)):
        d.append(d[-1] + math.dist(pts[i], pts[i - 1]))
    total = d[-1]
    n = max(2, int(round(total / step)))
    out = []
    j = 0
    for k in range(n + 1):
        u = total * k / n
        while j < len(d) - 2 and d[j + 1] < u:
            j += 1
        t = (u - d[j]) / max(1e-9, d[j + 1] - d[j])
        out.append((pts[j][0] + (pts[j + 1][0] - pts[j][0]) * t, pts[j][1] + (pts[j + 1][1] - pts[j][1]) * t))
    return out, total


def smoothstep(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


class Cut:
    """One shortcut's line (map xy every 2 m) and its queries."""

    def __init__(self, d, lap):
        self.d = d
        self.id = d["id"]
        self.lap = lap
        self.side = d["side"]
        self.hw = d["width"] * 0.5
        self.edge = self.hw + GUTTER           # road face of the walls
        ia, ib = lap.index(d["entry_s"]), lap.index(d["exit_s"])
        self.ia, self.ib = ia, ib
        p0, p3 = lap.xy[ia], lap.xy[ib]
        t0, t3 = lap.tangent[ia], lap.tangent[ib]
        la, lb = d["handles"]
        if "mid_push" in d:
            # a bend round the kiln chambers in the middle of the hall: the
            # plain curve's midpoint pushed out (left) by push metres
            push, lm = d["mid_push"]
            plain, _l = _resample(_bezier(p0, t0, la, p3, t3, lb), 2.0)
            km = len(plain) // 2
            a, b = plain[km - 1], plain[km + 1]
            dd = math.dist(a, b)
            tx, ty = (b[0] - a[0]) / dd, (b[1] - a[1]) / dd
            mx, my = plain[km][0] - ty * push, plain[km][1] + tx * push
            raw = _bezier(p0, t0, la, (mx, my), (tx, ty), lm) + _bezier((mx, my), (tx, ty), lm, p3, t3, lb)[1:]
        elif "mid" in d:
            (mx, my), (tx, ty), lm = d["mid"]
            raw = _bezier(p0, t0, la, (mx, my), (tx, ty), lm) + _bezier((mx, my), (tx, ty), lm, p3, t3, lb)[1:]
        else:
            raw = _bezier(p0, t0, la, p3, t3, lb)
        self.xy, self.length = _resample(raw, 2.0)
        self.xy[0], self.xy[-1] = p0, p3
        n = len(self.xy)
        self.n = n
        self.step = self.length / (n - 1)
        self.u = [k * self.step for k in range(n)]
        self.tangent = []
        for k in range(n):
            a = self.xy[max(0, k - 1)]
            b = self.xy[min(n - 1, k + 1)]
            dd = math.dist(a, b)
            self.tangent.append(((b[0] - a[0]) / dd, (b[1] - a[1]) / dd))
        self.left = [(-t[1], t[0]) for t in self.tangent]
        xs = [p[0] for p in self.xy]
        ys = [p[1] for p in self.xy]
        m = self.edge + 90.0
        self.bbox = (min(xs) - m, max(xs) + m, min(ys) - m, max(ys) + m)
        self.floor = [0.0] * n     # set by heights()
        self.kappa = self._curvature()

    def _curvature(self):
        n = self.n
        out = []
        for k in range(n):
            a = self.xy[max(0, k - 3)]
            b = self.xy[k]
            c = self.xy[min(n - 1, k + 3)]
            h1 = math.atan2(b[1] - a[1], b[0] - a[0]) if b != a else math.atan2(c[1] - b[1], c[0] - b[0])
            h2 = math.atan2(c[1] - b[1], c[0] - b[0]) if c != b else h1
            dh = (h2 - h1 + math.pi) % (2 * math.pi) - math.pi
            out.append(dh / max(0.5, (math.dist(a, b) + math.dist(b, c)) * 0.5))
        return out

    # --- queries -------------------------------------------------------------
    def project(self, x, y):
        """(u, lateral) of the nearest point on the line (lateral + left)."""
        if not (self.bbox[0] <= x <= self.bbox[1] and self.bbox[2] <= y <= self.bbox[3]):
            return None
        best = None
        for k in range(self.n - 1):
            ax, ay = self.xy[k]
            bx, by = self.xy[k + 1]
            dx, dy = bx - ax, by - ay
            ll = dx * dx + dy * dy
            t = max(0.0, min(1.0, ((x - ax) * dx + (y - ay) * dy) / max(ll, 1e-9)))
            px, py = ax + dx * t, ay + dy * t
            d2 = (x - px) ** 2 + (y - py) ** 2
            if best is None or d2 < best[0]:
                lx, ly = -dy, dx
                ln = math.sqrt(ll) or 1.0
                lat = ((x - px) * lx + (y - py) * ly) / ln
                best = (d2, self.u[k] + t * self.step, lat)
        return best[1], best[2]

    def main_lat(self, x, y):
        """(main sample, lateral from the lap's centre) for a map point."""
        lap = self.lap
        i = self._main_hint(x, y)
        (cx, cy), (lx, ly) = lap.xy[i], lap.left[i]
        return i, (x - cx) * lx + (y - cy) * ly

    def _main_hint(self, x, y):
        lap = self.lap
        lo = self.ia - 40
        hi = self.ib + 40
        best, bi = 1e18, lo
        for k in range(lo, hi + 1):
            i = k % lap.n
            d2 = (lap.xy[i][0] - x) ** 2 + (lap.xy[i][1] - y) ** 2
            if d2 < best:
                best, bi = d2, i
        return bi

    def outside_main(self, x, y, extra=0.0):
        """True when a map point lies beyond the lap's barrier line on this
        shortcut's side (or past the lap entirely)."""
        i, lat = self.main_lat(x, y)
        return lat * self.side >= self.lap.wall_offset(i, self.side) + extra

    def point(self, k, lat, lift=0.0):
        (x, y), (lx, ly) = self.xy[k], self.left[k]
        return (x + lx * lat, y + ly * lat, self.floor[k] + lift)

    def at_u(self, u):
        k = max(0, min(self.n - 2, int(u / self.step)))
        f = max(0.0, min(1.0, (u - self.u[k]) / self.step))
        a, b = self.xy[k], self.xy[k + 1]
        return k, f, (a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f), self.floor[k] + (self.floor[k + 1] - self.floor[k]) * f

    def floor_at(self, u):
        return self.at_u(u)[3]

    def inside(self, x, y, margin=0.0):
        pr = self.project(x, y)
        if pr is None:
            return None
        u, lat = pr
        if u <= 0.01 or u >= self.length - 0.01:
            return None
        if abs(lat) > self.edge + WALL_T + margin:
            return None
        return u, lat

    # --- where it leaves the lap ---------------------------------------------
    def first_clear(self, lat_sign, extra=0.0, from_end=False):
        """u where the wall line on one side (lat_sign +1 left of the shortcut)
        first lies beyond the lap's barrier (from the entry, or the last such
        u counted from the exit)."""
        ks = range(self.n - 1, -1, -1) if from_end else range(self.n)
        for k in ks:
            x, y, _z = self.point(k, lat_sign * self.edge)
            if self.outside_main(x, y, extra):
                return self.u[k]
        return None


def make(lap):
    return [Cut(d, lap) for d in DEFS]


def heights(cut, ground_h, main_z):
    """Floor height along the line: the lap's own surface wherever the line
    still runs within the lap's barrier line (the long merges at both ends),
    then a steady grade between where it leaves and where it comes back
    (through the mountain, or across the meadow whose land is cut down to
    it: bank_cap), eased over 12 m beyond the barrier line; a light
    smoothing after, so there is no step anywhere."""
    n = cut.n
    lap = cut.lap
    out_d = []
    mzs = []
    for k in range(n):
        x, y = cut.xy[k]
        i, lat = cut.main_lat(x, y)
        out_d.append(lat * cut.side - lap.wall_offset(i, cut.side))
        mzs.append(main_z(x, y))
    outside = [k for k in range(n) if out_d[k] > 0.0]
    if cut.d.get("covered"):
        # the gallery's grade starts where its lap side edge clears the
        # barrier line, so the whole width leaves the lap's surface together
        edge_out = []
        for k in range(n):
            x, y, _z = cut.point(k, -cut.side * cut.edge)
            i, lat = cut.main_lat(x, y)
            edge_out.append(lat * cut.side - lap.wall_offset(i, cut.side) - EDGE_CLEAR)
        outside = [k for k in range(n) if edge_out[k] > 0.0] or outside
    ka, kb = (outside[0], outside[-1]) if outside else (0, n - 1)
    za, zb = mzs[ka], mzs[kb]
    far = [k for k in range(n) if out_d[k] >= 12.0]
    k12a, k12b = (far[0], far[-1]) if far else (n, -1)
    ua, ub = cut.u[ka], cut.u[kb]
    raw = []
    for k in range(n):
        u = cut.u[k]
        if cut.d.get("covered"):
            # the lap's own surface up to where the line crosses the barrier
            # line, one steady grade between the two crossings (through the
            # mountain), the lap's surface again after
            if k <= ka or k >= kb:
                raw.append(mzs[k])
            else:
                raw.append(za + (zb - za) * (u - ua) / max(1.0, ub - ua))
            continue
        gz = za + (zb - za) * min(1.0, max(0.0, (u - ua) / max(1.0, ub - ua)))
        # eased only at the two merges: in between it keeps its own grade
        w = 1.0 if k12a <= k <= k12b else smoothstep(0.0, 12.0, out_d[k])
        raw.append(mzs[k] * (1 - w) + gz * w)
    for _ in range(8):
        raw = [raw[0]] + [(raw[k - 1] + 2 * raw[k] + raw[k + 1]) / 4.0 for k in range(1, n - 1)] + [raw[-1]]
    cut.floor = raw
    return raw


def openings(cut):
    """Lap samples on the shortcut's side whose barrier the shortcut passes
    through: [(i0, i1)] at the entry and the exit (inclusive)."""
    lap = cut.lap
    side = cut.side
    hits = []
    for k in range(cut.ia - 6, cut.ib + 7):
        i = k % lap.n
        wo = lap.wall_offset(i, side)
        bx, by, _z = lap.point(i, side * (wo + WALL_T * 0.5), 0.0)
        pr = cut.project(bx, by)
        if pr is None:
            continue
        u, lat = pr
        if 0.0 < u < cut.length and abs(lat) <= cut.edge + 0.3:
            hits.append(i)
    spans = []
    for i in hits:
        if spans and (i - spans[-1][1]) % lap.n <= 1:
            spans[-1][1] = i
        else:
            spans.append([i, i])
    # 4 m more each end: the barrier's ends (with their thick backs) stand clear of the corridor
    return [((s[0] - 2) % lap.n, (s[1] + 2) % lap.n) for s in spans]


def speed_profile(cut, lat_accel=17.5, brake=12.0, accel=7.0, top=60.0, v_in=None, v_out=None):
    """What a clean run carries along the line (m/s), like the Track API's
    profile from curvature: grip in the bends, braking before, acceleration after."""
    n = cut.n
    sp = [top if abs(k) < 1e-4 else min(top, math.sqrt(lat_accel / abs(k))) for k in cut.kappa]
    if v_in is not None:
        sp[0] = min(sp[0], v_in)
    if v_out is not None:
        sp[-1] = min(sp[-1], v_out)
    for _ in range(2):
        for i in range(n - 2, -1, -1):
            sp[i] = min(sp[i], math.sqrt(sp[i + 1] ** 2 + 2 * brake * cut.step))
        for i in range(1, n):
            sp[i] = min(sp[i], math.sqrt(sp[i - 1] ** 2 + 2 * accel * cut.step))
    return sp


# ==========================================================================
# Inside Blender: setup (before the city), the keep out test, the geometry
# ==========================================================================
B = None
CUTS = []
OPEN = {}          # (main sample, side) -> shortcut id: the barrier is open there
POND = {}          # boating pond: centre, radii, axis, water level
TIP = {}           # the spoil tip's foot (map x, y), for the rock kit's boulders
GALLERY_LAMPS = []  # the hung lamps in the old workings, Godot terms (place.gd lights them)


def setup(b):
    """Lines, floor heights and barrier openings, before anything is built."""
    global B, CUTS
    B = b
    CUTS = make(b.LAP)
    OPEN.clear()
    GALLERY_LAMPS.clear()
    for c in CUTS:
        def main_z(x, y, c=c):
            # the lap's surface, held at its barrier line beyond it (a banked
            # road's plane carried 15 m out would rise or fall by a metre)
            i, lat = c.main_lat(x, y)
            lat = max(-b.LAP.wall_offset(i, -1), min(b.LAP.wall_offset(i, 1), lat))
            return b.LAP.point(i, lat, 0.0)[2]
        heights(c, b.ground_h, main_z)
        c.spans = openings(c)
        for i0, i1 in c.spans:
            k = i0
            while True:
                OPEN[(k, c.side)] = c.id
                if k == i1:
                    break
                k = (k + 1) % b.N
        c.clear_in = max(c.first_clear(1), c.first_clear(-1))
        c.clear_out = min(c.first_clear(1, from_end=True), c.first_clear(-1, from_end=True))
        if c.d.get("covered"):
            # the portal set back behind Weir Knoll's shoulder, out of the racing line's view
            c.roof = (c.clear_in + 20.0, c.clear_out + 3.5)
        else:
            c.roof = None
        if c.d.get("pond"):
            k = int(c.n * 0.52)
            (x, y), (lx, ly) = c.xy[k], c.left[k]
            # the pond lies mostly on the park side of the path (away from the road)
            cx, cy = x + lx * 6.0, y + ly * 6.0
            t = c.tangent[k]
            POND.update({"c": (cx, cy), "ax": t, "r": (30.0, 15.0), "level": c.floor[k] - 0.28, "k": k})
            # slipways: the path runs down to the water over 10 m and out again
            wet = [kk for kk in range(c.n) if in_pond(*c.xy[kk], -1.0)]
            if wet:
                for kk in range(c.n):
                    du = min(abs(c.u[kk] - c.u[wet[0]]), abs(c.u[kk] - c.u[wet[-1]]))
                    if wet[0] <= kk <= wet[-1]:
                        c.floor[kk] = POND["level"] + 0.03
                    else:
                        w = 1.0 - smoothstep(0.0, 24.0, du)
                        c.floor[kk] = c.floor[kk] * (1 - w) + (POND["level"] + 0.03) * w
    print("shortcuts: %s" % ", ".join("%s %.0f m (open %s, roof %s)" % (c.id, c.length, [(round(b.LAP.s[a]), round(b.LAP.s[e])) for a, e in c.spans], c.roof) for c in CUTS))


def is_open(i, side):
    return (i % B.N, side) in OPEN


def in_pond(x, y, grow=0.0):
    if not POND:
        return False
    cx, cy = POND["c"]
    ax = POND["ax"]
    dx, dy = x - cx, y - cy
    a = dx * ax[0] + dy * ax[1]
    bb = -dx * ax[1] + dy * ax[0]
    ra, rb = POND["r"]
    return (a / (ra + grow)) ** 2 + (bb / (rb + grow)) ** 2 <= 1.0


def keep_out(x, y, z=None, margin=0.3, above=7.5):
    """True when a point stands where a shortcut needs room: inside its walls
    (plus margin), beyond the lap's barrier line, below its clear height."""
    for c in CUTS:
        r = c.inside(x, y, margin)
        if r is None:
            continue
        u, lat = r
        if not c.outside_main(x, y, -0.3):
            continue
        if z is not None:
            f = c.floor_at(u)
            if z < f - 0.6 or z > f + (c.d.get("ceiling", 0) + 1.4 if c.roof else above):
                continue
        return True
    if in_pond(x, y, 1.0):
        return True
    return False


def bank_cap(x, y, h):
    """The land beside an open shortcut: no higher than its floor at the
    edge, rising from there at 1 in 3 (soft banks, no trench); the pond's
    hollow 1.2 m below its water, its banks rising at 1 in 3 from the rim."""
    if POND:
        cx, cy = POND["c"]
        ax = POND["ax"]
        ra, rb = POND["r"]
        dx, dy = x - cx, y - cy
        a = dx * ax[0] + dy * ax[1]
        bb = -dx * ax[1] + dy * ax[0]
        q = math.sqrt((a / ra) ** 2 + (bb / rb) ** 2)
        out = (q - 1.0) * rb          # roughly metres beyond the rim
        if out < 60.0:
            lim = POND["level"] - 1.2 if out < -1.5 else POND["level"] + 0.25 + max(0.0, out) / 3.0
            h = min(h, lim)
    for c in CUTS:
        r = c.project(x, y)
        if r is None:
            if not (c.bbox[0] - 60.0 <= x <= c.bbox[1] + 60.0 and c.bbox[2] - 60.0 <= y <= c.bbox[3] + 60.0):
                continue
            continue
        u, lat = r
        if u <= 0.5 or u >= c.length - 0.5:
            continue
        # only away from the lap (the lap's own shelf stays as it is)
        w = smoothstep(0.0, 30.0, u) * smoothstep(0.0, 30.0, c.length - u)
        # the covered cut through the knoll: steeper banks (1 in 0.9), rounded
        # back into the knoll, never a knife ridge between it and the lap
        lim = c.floor_at(u) - 0.3 + max(0.0, abs(lat) - c.edge - 1.0) / (0.9 if c.roof else 3.0)
        if h > lim:
            h = h * (1.0 - w) + lim * w
    return h


def portal_hole(xa, ya, size):
    return False
    """Ground cells left out round the gallery's two mouths: there the land
    steps from the cutting's floor to over the roof, and a headwall of rock
    (build_tunnel) stands in the gap instead of a slope through the bore."""
    for c in CUTS:
        if not c.roof:
            continue
        for fx in (0.0, 0.5, 1.0):
            for fy in (0.0, 0.5, 1.0):
                r = c.inside(xa + fx * size, ya + fy * size, 6.0 + size)
                if r is None:
                    continue
                u = r[0]
                # only over the roof's side of each mouth: in front of it the
                # cutting's own land stays
                if c.roof[0] - 1.0 <= u <= c.roof[0] + size + 1.0 or c.roof[1] - size - 1.0 <= u <= c.roof[1] + 1.0:
                    return True
    return False


def _land(x, y):
    """The land as built: the hillside, cut down where a shortcut needs room."""
    h = B.ground_h(x, y)
    cap = ground_cap(x, y)
    return h if cap is None else min(h, cap)


def ground_cap(x, y):
    """The highest the street level may stand at (x, y): under a shortcut's
    road and in the pond; None elsewhere."""
    best = None
    for c in CUTS:
        r = c.inside(x, y, 6.0 if c.roof else 1.0)
        if r is None:
            continue
        u, lat = r
        cap = c.floor_at(u) - 0.45
        # (a ground cell's width in from each portal, so no slope of land reaches into the bore)
        if False:   # (the land is cut down to the gallery's floor its whole length: a covered gallery in a slot through the spur)
            # inside the mountain the hill only comes down onto the gallery's roof
            cap = c.floor_at(u) + c.d.get("ceiling", 6.0) + 1.6
        best = cap if best is None else min(best, cap)
    return best


def drop_cell(xa, ya, size):
    """Terrace Pass keeps its ground under the pond: bank_cap lowers the land
    into a hollow below the water, so the shore is where the two meet."""
    return False
    if not POND:
        return False
    for fx in (0.0, 0.5, 1.0):
        for fy in (0.0, 0.5, 1.0):
            if in_pond(xa + fx * size, ya + fy * size, 1.0):
                return True
    return False


class Scratch:
    """Runs a builder call into throw away meshes, so the random numbers it
    draws are drawn all the same (the rest of the place stays as it was)."""

    def __enter__(self):
        import kit, city, props
        self.saved = kit.BUILDERS
        kit.BUILDERS = {}
        self.n_lights = len(city.LIGHTS)
        self.n_lamps = len(props.LAMPS)
        return self

    def __exit__(self, *a):
        import kit, city, props
        kit.BUILDERS = self.saved
        del city.LIGHTS[self.n_lights:]
        del props.LAMPS[self.n_lamps:]
        return False


DROPPED = {"buildings": 0, "trees": 0, "props": 0, "polys": 0}


def install_hooks(city, props, kit):
    """Wraps the city and street furniture makers so nothing stands in a
    shortcut, and filters stray polygons of signs and props."""
    import functools
    ob = city.building

    @functools.wraps(ob)
    def building(sec, M, w, d, *a, **k):
        hit = False
        nx, ny = max(2, int(w / 2.0) + 1), max(2, int(d / 2.0) + 1)
        for p in range(nx + 1):
            for q in range(ny + 1):
                v = kit.tr(M, (w * p / nx, d * q / ny, 0.0))
                if keep_out(v.x, v.y, None, margin=2.0) or any(c.inside(v.x, v.y, 2.0) for c in CUTS):
                    hit = True
                    break
            if hit:
                break
        if not hit:
            return ob(sec, M, w, d, *a, **k)
        DROPPED["buildings"] += 1
        with Scratch():
            return ob(sec, M, w, d, *a, **k)
    city.building = building

    def guard(fn, where):
        @functools.wraps(fn)
        def inner(*a, **k):
            x, y = where(*a, **k)
            if keep_out(x, y, None, margin=1.5) or in_pond(x, y, 3.0):
                DROPPED["props"] += 1
                with Scratch():
                    return fn(*a, **k)
            return fn(*a, **k)
        return inner

    def at_barrier(i, side, extra):
        o = B.LAP.wall_offset(i, side) + B.WALL_T + extra
        p = B.LAP.point(i, side * o, 0.0)
        return p[0], p[1]

    ot = props.tree

    def tree(sec, x, y, z, h, rnd, lit=False):
        if keep_out(x, y, None, margin=h * 0.33) or in_pond(x, y, 3.0):
            DROPPED["trees"] += 1
            with Scratch():
                return ot(sec, x, y, z, h, rnd, lit)
        return ot(sec, x, y, z, h, rnd, lit)
    props.tree = tree
    props.lamp = guard(props.lamp, lambda i, side, kind, h, stagger=0.0: at_barrier(i, side, 0.7))
    props.furniture = guard(props.furniture, lambda s, side, kind: at_barrier(B.I(s), side, 1.4))
    props.race_tower = guard(props.race_tower, lambda i, side: at_barrier(i, side, 2.0))
    # stray polygons: fence panels, hoardings, posts that stand in an opening
    MB = kit.MB
    if not hasattr(MB, "_plain_poly"):
        MB._plain_poly = MB.poly
    op = MB._plain_poly

    def poly(self, pts, uvs, smooth=None, uv2=None, cols=None):
        nm = self.name
        if not nm.startswith("sc_") and ("_props" in nm or "_signs" in nm or "_halo" in nm or "_facade" in nm):
            n = len(pts)
            x = sum(p[0] for p in pts) / n
            y = sum(p[1] for p in pts) / n
            z = sum(p[2] for p in pts) / n
            if keep_out(x, y, z, margin=0.4):
                DROPPED["polys"] += 1
                return
        return op(self, pts, uvs, smooth, uv2, cols)
    MB.poly = poly


# --------------------------------------------------------------------------
# geometry
# --------------------------------------------------------------------------
def _mb(c, part, mat, smooth=False):
    import kit
    return kit.mb("sc_%s_%s_near" % (c.id, part), mat, smooth)


def _clip_row(c, k, lats, into=0.0):
    """The row of cross section points at sample k: each (lat, x, y, keep);
    points inside the lap's barrier line (less into metres) move out to it
    along the row."""
    out = []
    for lat in lats:
        x, y, _z = c.point(k, lat)
        out.append([lat, x, y, c.outside_main(x, y, -into)])
    keep = [r[3] for r in out]
    if all(keep):
        return out
    if not any(keep):
        return None
    for r in out:
        if r[3]:
            continue
        # nearest kept point in the row: bisect towards it
        best = min((q for q in out if q[3]), key=lambda q: abs(q[0] - r[0]))
        lo, hi = r[0], best[0]
        for _ in range(18):
            mid = (lo + hi) * 0.5
            x, y, _z = c.point(k, mid)
            if c.outside_main(x, y, -into):
                hi = mid
            else:
                lo = mid
        x, y, _z = c.point(k, hi)
        r[0], r[1], r[2], r[3] = hi, x, y, True
    return out


def _surface_z(c, k, lat, x, y):
    """Road height at a point of the shortcut: the lap's own surface where
    they meet (no step), the shortcut's floor 6 m beyond the barrier line."""
    # away from the two merges the shortcut is its own road: its floor only
    # (where it passes close to the lap's barrier, as at the T8 apex, the
    # lap's surface must not pull it up or down)
    uk = c.u[k]
    own = smoothstep(c.clear_in + 4.0, c.clear_in + 40.0, uk) * smoothstep(c.clear_out - 4.0, c.clear_out - 40.0, uk)
    if own >= 1.0:
        return c.floor[k]
    i, ml = c.main_lat(x, y)
    wo = B.LAP.wall_offset(i, c.side)
    out = ml * c.side - wo
    mz = B.LAP.point(i, max(-B.LAP.wall_offset(i, -1), min(B.LAP.wall_offset(i, 1), ml)), 0.0)[2]
    w = smoothstep(0.0, 12.0, out)
    z = mz * (1.0 - w) + c.floor[k] * w
    return z * (1.0 - own) + c.floor[k] * own


def _covered(c, u):
    return c.roof is not None and c.roof[0] - 0.01 <= u <= c.roof[1] + 0.01


DARK_MOUTH = 82.0


def _lit(c, u):
    """Under the strips (tunnel light, vertex alpha 0): the covered stretch
    past its dark mouth, which keeps the street light map like a loading bay."""
    return _covered(c, u) and u >= c.roof[0] + DARK_MOUTH


def _alpha(c, u):
    """Street light weight (vertex alpha) at u: 1 in the open and the dark
    mouth; then a dim stretch on sparse strips (a sixth of the tunnel light),
    so nothing bright shows down the bore from the road; full strips from
    DARK_MOUTH on, round towards the bend out. Eased, no hard seam."""
    if not _covered(c, u):
        return 1.0
    m0 = c.roof[0] + 16.0
    m = c.roof[0] + DARK_MOUTH
    return 1.0 - 0.15 * smoothstep(m0 - 6.0, m0 + 6.0, u) - 0.85 * smoothstep(m - 8.0, m + 2.0, u)


def build_road(c):
    import kit
    hi = B.HI
    hw, e = c.hw, c.edge
    if hi:
        lats = [-e, -hw, -hw * 2 / 3, -hw / 3, 0.0, hw / 3, hw * 2 / 3, hw, e]
    else:
        lats = [-e, -hw, 0.0, hw, e]
    lats_col = [-e, -hw, 0.0, hw, e]
    gravel = c.d["surface"] == "gravel"
    vis = _mb(c, "path" if gravel else "road", "ground" if gravel else "road_asphalt", smooth=True)
    col = kit.mb("%s_sc_%s-colonly" % ("gravel" if gravel else "road", c.id), "gravel_trambed" if gravel else "road_asphalt", smooth=True)
    water = POND if c.d.get("pond") else None
    rows = [_clip_row(c, k, lats) for k in range(c.n)]
    rows_c = [_clip_row(c, k, lats_col, 0.3) for k in range(c.n)]
    brake = [0.0] * c.n
    for k in range(c.n):
        for a in range(0, 40):
            kk = min(c.n - 1, k + a)
            if abs(c.kappa[kk]) > 1 / 60.0:
                brake[k] = max(brake[k], 1.0 - a / 40.0)
                break

    def emit(b, rows_, collide):
        for k in range(c.n - 1):
            r0, r1 = rows_[k], rows_[k + 1]
            if r0 is None or r1 is None:
                continue
            if water is not None and (in_pond(*c.xy[k], -1.0) and in_pond(*c.xy[k + 1], -1.0)):
                continue     # over open water: the pond surface takes over
            for m in range(len(r0) - 1):
                a0, b0, a1, b1 = r0[m], r0[m + 1], r1[m], r1[m + 1]
                if abs(a0[0] - b0[0]) < 0.02 and abs(a1[0] - b1[0]) < 0.02:
                    continue
                P = lambda kk, r: (r[1], r[2], _surface_z(c, kk, r[0], r[1], r[2]))
                q = [P(k, a0), P(k + 1, a1), P(k + 1, b1), P(k, b0)]
                uk0, uk1 = c.u[k], c.u[k + 1]
                if collide:
                    q2 = kit.oriented(q, (0, 0, 1))[0]
                    b.poly(q2, [(0, 0)] * 4, None)
                    continue
                uvs = [(a0[0], uk0), (a1[0], uk1), (b1[0], uk1), (b0[0], uk0)]
                if gravel:
                    uvs = [(p[0], p[1]) for p in q]
                    cols = [(0.0, 0.0, 0.15, 0.0)] * 4
                    q2, uvs2, cols2 = kit.oriented(q, (0, 0, 1), uvs, cols)
                    b.poly(q2, uvs2, None, None, cols2)
                else:
                    def colr(kk, r):
                        a = _alpha(c, c.u[kk])
                        # no paint on the open approach: an unmarked works access, edge lines under the roof
                        # the works floor: brick setts all the way, no road paint (a yard access, not a lane)
                        return (c.hw * 2.0 / 32.0, 1.0, 0.0, a)
                    cols = [colr(k, a0), colr(k + 1, a1), colr(k + 1, b1), colr(k, b0)]
                    b.has_uv2 = True
                    uv2 = [(0.0, brake[k]), (0.0, brake[k + 1]), (0.0, brake[k + 1]), (0.0, brake[k])]
                    q2, uvs2, cols2, uv22 = kit.oriented(q, (0, 0, 1), uvs, cols, uv2)
                    b.poly(q2, uvs2, None, uv22, cols2)
    emit(vis, rows, False)
    emit(col, rows_c, True)


def _wall_runs(c, lat_sign):
    """Runs of samples where the wall line on one side lies beyond the lap's
    barrier line: [(u0, u1)] with the ends found exactly."""
    lat = lat_sign * c.edge
    ok = []
    for k in range(c.n):
        x, y, _z = c.point(k, lat)
        ok.append(c.outside_main(x, y, 0.0))
    runs = []
    k = 0
    while k < c.n:
        if not ok[k]:
            k += 1
            continue
        j = k
        while j + 1 < c.n and ok[j + 1]:
            j += 1
        u0, u1 = c.u[k], c.u[j]
        if k > 0:
            lo, hi = c.u[k - 1], c.u[k]
            for _ in range(16):
                mid = (lo + hi) * 0.5
                kk, f, (x, y), _f = c.at_u(mid)
                lx = c.left[kk][0] * lat
                ly = c.left[kk][1] * lat
                if c.outside_main(x + lx, y + ly, 0.0):
                    hi = mid
                else:
                    lo = mid
            u0 = hi
        if j < c.n - 1:
            lo, hi = c.u[j], c.u[j + 1]
            for _ in range(16):
                mid = (lo + hi) * 0.5
                kk, f, (x, y), _f = c.at_u(mid)
                lx = c.left[kk][0] * lat
                ly = c.left[kk][1] * lat
                if c.outside_main(x + lx, y + ly, 0.0):
                    lo = mid
                else:
                    hi = mid
            u1 = lo
        runs.append((u0, u1))
        k = j + 1
    # the gore wall between the shortcut and the lap starts 10 m in and ends
    # 10 m short: no blunt nose where the two lines part at a shallow angle
    if lat_sign == -c.side and runs:
        a0, a1 = runs[0]
        runs[0] = (a0 + (25.0 if c.roof else 10.0) if a0 > 0.5 else a0, a1)
        b0, b1 = runs[-1]
        runs[-1] = (b0, b1 - 10.0 if b1 < c.length - 0.5 else b1)
        runs = [r for r in runs if r[1] - r[0] > 2.0]
    return runs


def _wall_pt(c, u, lat):
    kk, f, (x, y), fl = c.at_u(u)
    lx, ly = c.left[kk]
    return (x + lx * lat, y + ly * lat), fl, (lx, ly)


def _hash3(x, y, z):
    v = math.sin(x * 12.9898 + y * 78.233 + z * 37.719) * 43758.5453
    return v - math.floor(v)


def _rock_face(b, q, want, top, c=None):
    """A rough rock wall in place of the flat quad q (bottom a, bottom b, top
    b, top a): rows every 0.8 m to `top` above the foot, each vertex pushed
    in or out by up to 0.3 m, so the beds of slate stand out and fall back."""
    import kit
    (ax, ay, az), (bx, by, bz) = q[0], q[1]
    za0, zb0 = q[0][2], q[1][2]
    nx, ny = want[0], want[1]
    rows = max(3, int(round(top / 0.8))) if B.HI else 3
    def pt(f, r):
        x = ax + (bx - ax) * f
        y = ay + (by - ay) * f
        z0 = za0 + (zb0 - za0) * f
        zr = z0 + (top + 0.3) * r / rows
        bed = 0.18 * math.sin(zr * 2.3 + 0.7 * math.sin(x * 0.3 + y * 0.2))
        d = (_hash3(round(x, 1), round(y, 1), round(zr, 1)) - 0.5) * 0.55 + bed * 1.6
        if r == 0:
            d = 0.0
        # push along the line from the shortcut's centre line, so two wall
        # pieces that share a corner move it the same way (no slit between them)
        ox, oy = -nx, -ny
        if c is not None:
            pr = c.project(x, y)
            if pr is not None:
                _k, _f, (cx_, cy_), _fl = c.at_u(pr[0])
                dl = math.hypot(x - cx_, y - cy_) or 1.0
                ox, oy = (x - cx_) / dl, (y - cy_) / dl
        return (x + ox * d, y + oy * d, zr)
    for r in range(rows):
        quad = [pt(0.0, r), pt(1.0, r), pt(1.0, r + 1), pt(0.0, r + 1)]
        q2, uv2, cl = kit.oriented(quad, want, [(p_[0] + p_[1], p_[2]) for p_ in quad], [(0.0, 1.0, 0.92, 1.0)] * 4)
        b.poly(q2, uv2, False, None, cl)


def wall_height(c, u, lat_sign):
    """Visual height of a wall above the floor: barrier height in the open,
    to the ceiling under the roof, to the street (plus a parapet) where the
    floor runs below it."""
    (x, y), fl, _l = _wall_pt(c, u, lat_sign * c.edge)
    if _covered(c, u):
        return c.d["ceiling"]
    g = B.ground_h(x, y) + 0.15 + 1.0 - fl
    top = max(1.05 if c.d["surface"] == "road" else 0.85, g)
    return top


def _dry_runs(c, lat_sign):
    """Wall runs, cut where the line crosses open water (the pond)."""
    runs = _wall_runs(c, lat_sign)
    if not c.d.get("pond") or not POND:
        return runs
    wet = [c.u[k] for k in range(c.n) if in_pond(*c.xy[k], 1.5)]
    if not wet:
        return runs
    w0, w1 = wet[0], wet[-1]
    out = []
    for a, b in runs:
        if b <= w0 or a >= w1:
            out.append((a, b))
            continue
        if a < w0:
            out.append((a, w0))
        if b > w1:
            out.append((w1, b))
    return out


def build_walls(c, count):
    import kit
    vis = _mb(c, "wall", "wall_concrete")
    rock = _mb(c, "rockwall", "ground", smooth=False)
    stone = c.d["surface"] == "gravel"
    for lat_sign in (1, -1):
        lat = lat_sign * c.edge
        for u0, u1 in _dry_runs(c, lat_sign):
            # stations every 2 m plus the exact ends
            us = [u0] + [u for u in c.u if u0 + 0.3 < u < u1 - 0.3] + [u1]
            for a, b_ in zip(us[:-1], us[1:]):
                (pa, za, la), (pb, zb, lb) = _wall_pt(c, a, lat)[0:3], _wall_pt(c, b_, lat)[0:3]
                ta, tb = wall_height(c, a, lat_sign), wall_height(c, b_, lat_sign)
                cov = _covered(c, (a + b_) * 0.5)
                kind = (0.55 if (a + b_) * 0.5 > c.roof[0] + 16.0 else 0.35) if cov else (0.45 if stone else (0.35 if max(ta, tb) > 1.3 else 0.05))
                al_a, al_b = _alpha(c, a), _alpha(c, b_)
                out = (la[0] * lat_sign, la[1] * lat_sign)      # away from the road, outwards
                # face (towards the road), top, back
                P = lambda p, l, d, z: (p[0] + l[0] * lat_sign * d, p[1] + l[1] * lat_sign * d, z)
                faces = [
                    ([P(pa, la, 0, za - 0.3), P(pb, lb, 0, zb - 0.3), P(pb, lb, 0, zb + tb), P(pa, la, 0, za + ta)], (-out[0], -out[1], 0.0), (0.0, ta)),
                ]
                if not cov:
                    faces.append(([P(pa, la, 0, za + ta), P(pb, lb, 0, zb + tb), P(pb, lb, WALL_T, zb + tb), P(pa, la, WALL_T, za + ta)], (0, 0, 1), None))
                    faces.append(([P(pa, la, WALL_T, za + ta), P(pb, lb, WALL_T, zb + tb), P(pb, lb, WALL_T, zb - 1.0), P(pa, la, WALL_T, za - 1.0)], (out[0], out[1], 0.0), None))
                for q, want, vv in faces:
                    k_here = kind if vv is not None else 0.95
                    if vv is not None:
                        uvs = [(a, -0.3), (b_, -0.3), (b_, tb), (a, ta)]
                    else:
                        uvs = [(a, 0.0), (b_, 0.0), (b_, 0.6), (a, 0.6)]
                    cols = [(1.0, 1.0, k_here, al_a), (1.0, 1.0, k_here, al_b), (1.0, 1.0, k_here, al_b), (1.0, 1.0, k_here, al_a)]
                    if cov and c.d.get("covered") and vv is not None:
                        # inside the old workings: the slate itself, rough, no
                        # paint: the face in rows that bulge and recede with
                        # the beds, up past the ceiling so no light shows over it
                        # (the inside walls are the shared rock kit's panels, placed by
                        # dressing/rocks.gd: nothing of ours stands behind them)
                        continue
                    if c.d.get("covered") and vv is not None and max(ta, tb) > 1.3:
                        # the cutting's side walls out in the open: rock too, not a concrete ramp
                        _rock_face(rock, q, want, max(ta, tb), c)
                        continue
                    q2, uvs2, cols2 = kit.oriented(q, want, uvs, cols)
                    vis.poly(q2, uvs2, False, None, cols2)
            # end caps where a wall starts or stops in the open
            for ue in (u0, u1):
                (p, z, l) = _wall_pt(c, ue, lat)
                t = wall_height(c, ue, lat_sign)
                q = [(p[0], p[1], z - 0.3), (p[0] + l[0] * lat_sign * WALL_T, p[1] + l[1] * lat_sign * WALL_T, z - 0.3),
                     (p[0] + l[0] * lat_sign * WALL_T, p[1] + l[1] * lat_sign * WALL_T, z + t), (p[0], p[1], z + t)]
                kk = c.at_u(ue)[0]
                tg = c.tangent[kk]
                want = (-tg[0], -tg[1], 0.0) if ue == u0 else (tg[0], tg[1], 0.0)
                q2, uvs2 = kit.oriented(q, want, [(0, -0.3), (0.62, -0.3), (0.62, t), (0, t)])
                vis.poly(q2, uvs2, False, None, [(1.0, 1.0, 0.95, 1.0)] * 4)
            # collision: convex pieces along straight stretches (at most 12 m)
            u = u0
            while u < u1 - 0.05:
                ue = min(u1, u + 2.0)
                while ue < u1 - 0.05 and ue - u < 12.0:
                    nxt = min(u1, ue + 2.0)
                    (pa, _z, _l) = _wall_pt(c, u, lat)
                    (pb, _z2, _l2) = _wall_pt(c, nxt, lat)
                    straight = True
                    for t in (0.25, 0.5, 0.75):
                        (pm, _zm, _lm) = _wall_pt(c, u + (nxt - u) * t, lat)
                        dx, dy = pb[0] - pa[0], pb[1] - pa[1]
                        dl = math.hypot(dx, dy) or 1.0
                        off = abs((pm[0] - pa[0]) * dy - (pm[1] - pa[1]) * dx) / dl
                        if off > 0.015:
                            straight = False
                            break
                    if not straight:
                        break
                    ue = nxt
                pts = []
                for uu in (u, ue):
                    (p, z, l) = _wall_pt(c, uu, lat)
                    top = z + max(4.2, wall_height(c, uu, lat_sign) + 0.3)
                    for d in (-0.02, WALL_T + 0.6):
                        for zz in (z - 1.5, top):
                            pts.append((p[0] + l[0] * lat_sign * d, p[1] + l[1] * lat_sign * d, zz))
                kit.convex_object("wall_sc_%s_%03d-convcolonly" % (c.id, count[0]), pts)
                count[0] += 1
                u = ue


def build_tunnel(c):
    """The covered stretch: ceiling, roof slab with the estate's podium deck
    on top, outer walls down to the street, portal frames, LED strips every
    4 m (phones 8 m), a roller shutter that stands half open at the entry,
    EXIT signs and chevrons on the bend out."""
    import kit, palette
    from kit import box, wall_box
    city = B.district
    u0, u1 = c.roof
    wb = _mb(c, "wall", "wall_concrete")
    gb = _mb(c, "deck", "ground", smooth=True)
    rk = _mb(c, "rockwall", "ground", smooth=False)
    pr = _mb(c, "props", "props")
    sg = _mb(c, "signs", "signs")
    H = c.d["ceiling"]
    e = c.edge
    o = e + WALL_T
    us = [u0] + [u for u in c.u if u0 + 0.3 < u < u1 - 0.3] + [u1]
    for a, b_ in zip(us[:-1], us[1:]):
        (pa, za, la) = _wall_pt(c, a, 0.0)
        (pb, zb, lb) = _wall_pt(c, b_, 0.0)
        P = lambda p, l, lat, z: (p[0] + l[0] * lat, p[1] + l[1] * lat, z)
        # ceiling (faces down), lit by the strips (a = 0); u along for the strip phase
        q = [P(pa, la, -o - 0.2, za + H), P(pb, lb, -o - 0.2, zb + H), P(pb, lb, o + 0.2, zb + H), P(pa, la, o + 0.2, za + H)]
        cl = [(1.0, 0.7, 0.35, _alpha(c, a)), (1.0, 0.7, 0.35, _alpha(c, b_)), (1.0, 0.7, 0.35, _alpha(c, b_)), (1.0, 0.7, 0.35, _alpha(c, a))]
        # (the ceiling is the rock kit's panels)
        # roof slab top: the podium deck's paving (street light from the map)
        rt_a, rt_b = za + H + 0.7, zb + H + 0.7
        q = [P(pa, la, -o - 0.4, rt_a), P(pb, lb, -o - 0.4, rt_b), P(pb, lb, o + 0.4, rt_b), P(pa, la, o + 0.4, rt_a)]
        q2, uv2, cl = kit.oriented(q, (0, 0, 1), [(p[0], p[1]) for p in q], [(0.0, 1.0, 0.15, 1.0)] * 4)
        gb.poly(q2, uv2, None, None, cl)
        # outer faces from the street (and below) to the parapet top
        for side in (1, -1):
            ga = B.ground_h(*P(pa, la, side * (o + 0.4), 0)[:2]) - 0.8
            gb_ = B.ground_h(*P(pb, lb, side * (o + 0.4), 0)[:2]) - 0.8
            q = [P(pa, la, side * (o + 0.4), ga), P(pb, lb, side * (o + 0.4), gb_), P(pb, lb, side * (o + 0.4), rt_b + 1.0),
                 P(pa, la, side * (o + 0.4), rt_a + 1.0)]
            q2, uv2 = kit.oriented(q, (la[0] * side, la[1] * side, 0.0), [(a, ga), (b_, gb_), (b_, rt_b + 1.0), (a, rt_a + 1.0)])
            rk.poly(q2, [(p_[0] + p_[1], p_[2]) for p_ in q2], False, None, [(0.0, 1.0, 0.92, 1.0)] * 4)
            # parapet inner face and cap
            q = [P(pa, la, side * (o - 0.0), rt_a), P(pb, lb, side * (o - 0.0), rt_b), P(pb, lb, side * o, rt_b + 1.0),
                 P(pa, la, side * o, rt_a + 1.0)]
            q2, uv2 = kit.oriented(q, (-la[0] * side, -la[1] * side, 0.0), [(a, 0), (b_, 0), (b_, 1.0), (a, 1.0)])
            rk.poly(q2, [(p_[0] + p_[1], p_[2]) for p_ in q2], False, None, [(0.0, 1.0, 0.92, 1.0)] * 4)
            q = [P(pa, la, side * o, rt_a + 1.0), P(pb, lb, side * o, rt_b + 1.0), P(pb, lb, side * (o + 0.4), rt_b + 1.0),
                 P(pa, la, side * (o + 0.4), rt_a + 1.0)]
            q2, uv2 = kit.oriented(q, (0, 0, 1), [(a, 0), (b_, 0), (b_, 0.4), (a, 0.4)])
            rk.poly(q2, [(p_[0], p_[1]) for p_ in q2], False, None, [(0.0, 1.0, 0.92, 1.0)] * 4)
    # portal frames: the lintel band from the ceiling to the parapet top, both ends
    for ue, look in ((u0, -1), (u1, 1)):
        kk = c.at_u(ue)[0]
        (p, z, l) = _wall_pt(c, ue, 0.0)
        tg = c.tangent[kk]
        M = kit.frame((p[0], p[1], z), (tg[0], tg[1]))
        # (the mine mouth is the rock kit's, placed by dressing/rocks.gd)
        pass
    if B.STAGE < 2:
        _roof_collision(c, o, H)
        return
    import props
    # timber props every 6 m (two posts and a cap under the roof), hung lamps
    # every 12 m on short chains, and the narrow rail line of the old workings
    # along the right hand side
    u = u0 + 3.0
    n = 0
    while u < u1 - 2.0:
        kk = c.at_u(u)[0]
        (p, z, l) = _wall_pt(c, u, 0.0)
        tg = c.tangent[kk]
        M = kit.frame((p[0], p[1], z), (tg[0], tg[1]))
        for yy in (-e + 0.25, e - 0.25):
            box(pr, M, -0.14, 0.14, yy - 0.14, yy + 0.14, -0.05, H - 0.32, "larch")
        box(pr, M, -0.16, 0.16, -e + 0.05, e - 0.05, H - 0.34, H - 0.02, "larch")
        if n % 2 == 1:
            box(pr, M, -0.015, 0.015, -0.015, 0.015, H - 0.9, H - 0.34, "steel_dark")
            box(pr, M, -0.12, 0.12, -0.12, 0.12, H - 1.12, H - 0.9, "lamp_warm")
            props.LAMPS.append((p[0], p[1], z + H - 1.0, 1.0, 0.86, 0.62, 0.35, 9.0))
            GALLERY_LAMPS.append([round(p[0], 2), round(z + H - 1.2, 2), round(-p[1], 2)])
        n += 1
        u += 6.0
    u = u0 + 1.0
    rs = 1.0 if B.HI else 3.0
    while u < u1 - 1.0:
        kk = c.at_u(max(0.0, u))[0]
        (p, z, l) = _wall_pt(c, max(0.0, u), 0.0)
        tg = c.tangent[kk]
        M = kit.frame((p[0], p[1], z), (tg[0], tg[1]))
        # on the road's own surface at the rails' line (it is not level at the ends)
        x_r, y_r = p[0] + l[0] * (-e + 1.2), p[1] + l[1] * (-e + 1.2)
        kr = c.at_u(max(0.0, u))[0]
        dz = _surface_z(c, kr, -e + 1.2, x_r, y_r) - z
        for yy in (-e + 0.9, -e + 1.5):
            box(pr, M, -rs * 0.5, rs * 0.5, yy - 0.03, yy + 0.03, dz, dz + 0.1, "steel_dark", faces=("top", "left", "right"))
        if B.HI:
            box(pr, M, -0.1, 0.1, -e + 0.7, -e + 1.7, dz - 0.02, dz + 0.05, "larch", faces=("top",))
        u += rs
    # signs: WORKS ENTRANCE over the entry (painted, unlit), EXIT every 40 m past the dark mouth, chevrons on the bend out
    rect = palette.sign_rect(palette.SIGN_INDEX["OLD WORKINGS"])
    (p, z, l) = _wall_pt(c, u0 - 0.65, 0.0)
    M = kit.frame((p[0], p[1], z), (-tg[0], -tg[1]))
    x0, x1, z0, z1 = city.fit_sign(-e + 0.3, e - 0.3, H + 0.85, 0.75, rect)
    city.sign_face(sg, M, x0, x1, z0, z1, -0.01, rect, glow=0.0)
    ex = palette.tile_rect(palette.TILE_INDEX["EXIT"], 2.0)
    u = u0 + DARK_MOUTH + 12.0
    while u < u1 - 10.0:
        for side in (1, -1):
            kk = c.at_u(u)[0]
            (p, z, l) = _wall_pt(c, u, side * (e - 0.02))
            tg2 = c.tangent[kk]
            fwd = (tg2[0], tg2[1]) if side > 0 else (-tg2[0], -tg2[1])
            M = kit.frame((p[0], p[1], z + 2.4), fwd)
            x0, x1, z0, z1 = city.fit_sign(-0.6, 0.6, 0.3, 0.6, ex)
            city.sign_face(sg, M, x0, x1, z0, z1, 0.0, ex, glow=1.0)
        u += 40.0
    ch = palette.tile_rect(palette.TILE_INDEX[">>>"], 1.0)
    for k in range(c.n):
        if c.u[k] < u0 or c.u[k] > c.length - 8.0 or c.kappa[k] > -1 / 70.0 or k % 2:
            continue
        side = 1          # a right hander: the chevrons stand on the left (outer) wall
        (p, z, l) = _wall_pt(c, c.u[k], side * (e - 0.02))
        tg2 = c.tangent[k]
        M = kit.frame((p[0], p[1], z + 1.2), (tg2[0], tg2[1]))
        x0, x1, z0, z1 = city.fit_sign(-0.45, 0.45, 0.0, 0.9, ch)
        city.sign_face(sg, M, x0, x1, z0, z1, 0.0, ch, glow=0.6)
    _roof_collision(c, o, H)
    # a lamp at the way out only (the street light map): the entry stays dark
    import props
    for ue, d in ((u1 + 4.0, -1),):
        (p, z, l) = _wall_pt(c, ue, 0.0)
        props.LAMPS.append((p[0], p[1], z + H + 0.3, 1.0, 0.72, 0.42, 0.9, 16.0))



def _roof_collision(c, o, H):
    import kit
    u0, u1 = c.roof
    # roof collision (no Updraft, nothing climbs out): slabs every 12 m
    u = u0
    n = 0
    while u < u1 - 0.1:
        ue = min(u1, u + 12.0)
        pts = []
        for uu in (u, ue):
            (p, z, l) = _wall_pt(c, uu, 0.0)
            for lat in (-(o + 0.4), o + 0.4):
                for zz in (z + H, z + H + 0.7):
                    pts.append((p[0] + l[0] * lat, p[1] + l[1] * lat, zz))
        kit.convex_object("wall_scroof_%s_%02d-convcolonly" % (c.id, n), pts)
        n += 1
        u = ue


def build_pond(c):
    """The boating pond: water (hover only: water_ under the path), a stone
    rim, the path's stone walls with a clipped hedge on top, white hover
    posts once you are in, low lamps along the path."""
    import kit, palette
    from kit import box
    wv = _mb(c, "water", "water")
    wcol = kit.mb("water_sc_%s-colonly" % c.id, "water", smooth=False)
    wb = _mb(c, "wall", "wall_concrete")
    pr = _mb(c, "props", "props")
    sg = _mb(c, "signs", "signs")
    lvl = POND["level"]
    cx, cy = POND["c"]
    ax = POND["ax"]
    ra, rb = POND["r"]
    seg = 40 if B.HI else 20
    ring = []
    for k in range(seg):
        t = 2 * math.pi * k / seg
        a, bb = math.cos(t) * ra, math.sin(t) * rb
        ring.append((cx + ax[0] * a - ax[1] * bb, cy + ax[1] * a + ax[0] * bb))
    # water surface: a fan from the centre
    for k in range(seg):
        p0, p1 = ring[k], ring[(k + 1) % seg]
        q = [(cx, cy, lvl), (p0[0], p0[1], lvl), (p1[0], p1[1], lvl)]
        q2, uv2, cl = kit.oriented(q, (0, 0, 1), [(p[0], p[1]) for p in q], [(0.0, 1.0, 0.0, 1.0)] * 3)
        wv.poly(q2, uv2, False, None, cl)
    # collision water where the path crosses it, as one strip at the water level
    for k in range(c.n - 1):
        if not (in_pond(*c.xy[k], -1.0) and in_pond(*c.xy[k + 1], -1.0)):
            continue
        q = [c.point(k, -c.edge), c.point(k + 1, -c.edge), c.point(k + 1, c.edge), c.point(k, c.edge)]
        q = [(p[0], p[1], lvl) for p in q]
        wcol.poly(kit.oriented(q, (0, 0, 1))[0], [(0, 0)] * 4)
    # stone rim (a kerb 0.35 m above the water) round the pond, open where the path runs in and out
    for k in range(seg):
        p0, p1 = ring[k], ring[(k + 1) % seg]
        mx, my = (p0[0] + p1[0]) * 0.5, (p0[1] + p1[1]) * 0.5
        if c.inside(mx, my, 0.5) is not None:
            continue
        g0, g1 = B.ground_h(*p0) + 0.08, B.ground_h(*p1) + 0.08
        dx, dy = p1[0] - p0[0], p1[1] - p0[1]
        dl = math.hypot(dx, dy) or 1.0
        nx, ny = dy / dl, -dx / dl       # outward for a counter clockwise ring
        top0, top1 = max(g0, lvl + 0.35), max(g1, lvl + 0.35)
        inner = [(p0[0], p0[1], lvl - 0.4), (p1[0], p1[1], lvl - 0.4), (p1[0], p1[1], top1), (p0[0], p0[1], top0)]
        q2, uv2 = kit.oriented(inner, (-nx, -ny, 0), [(0, 0), (dl, 0), (dl, top1 - lvl + 0.4), (0, top0 - lvl + 0.4)])
        wb.poly(q2, uv2, False, None, [(1.0, 1.0, 0.45, 1.0)] * 4)
        cap = [(p0[0], p0[1], top0), (p1[0], p1[1], top1), (p1[0] + nx * 0.5, p1[1] + ny * 0.5, top1), (p0[0] + nx * 0.5, p0[1] + ny * 0.5, top0)]
        q2, uv2 = kit.oriented(cap, (0, 0, 1), [(0, 0), (dl, 0), (dl, 0.5), (0, 0.5)])
        wb.poly(q2, uv2, False, None, [(1.0, 1.0, 0.45, 1.0)] * 4)
        if c.outside_main(mx, my, 0.0):
            pts = []
            for (px, py, t) in ((p0[0], p0[1], top0), (p1[0], p1[1], top1)):
                for d in (-0.02, 0.6):
                    for zz in (lvl - 1.5, t + 0.5):
                        pts.append((px + nx * d, py + ny * d, zz))
            kit.convex_object("wall_sc_%s_rim_%02d-convcolonly" % (c.id, k), pts)
    # the lawn round the pond (the ground cells it replaces were dropped): world
    # metre UVs and the park's ground kind, so it meets the street level unseen
    gb = _mb(c, "lawn", "ground", smooth=True)
    radii = [0.5, 3.0, 7.0, 12.5]
    for k in (range(seg) if drop_cell(0.0, 0.0, 0.0) else ()):
        t0, t1 = 2 * math.pi * k / seg, 2 * math.pi * (k + 1) / seg
        for r0, r1 in zip(radii[:-1], radii[1:]):
            pts = []
            for (t, r) in ((t0, r0), (t1, r0), (t1, r1), (t0, r1)):
                a, bb = math.cos(t) * (ra + r), math.sin(t) * (rb + r)
                x, y = cx + ax[0] * a - ax[1] * bb, cy + ax[1] * a + ax[0] * bb
                pts.append((x, y, B.ground_h(x, y) + 0.09))
            mx = sum(p[0] for p in pts) / 4
            my = sum(p[1] for p in pts) / 4
            if c.inside(mx, my, 0.8) is not None and c.outside_main(mx, my, -0.5):
                continue
            if not c.outside_main(mx, my, 0.0):
                continue
            # the street level's own kind under each corner (park lawn, paving),
            # so where the ring lies over the ground the two look the same
            q2, uv2, cl = kit.oriented(pts, (0, 0, 1), [(p[0], p[1]) for p in pts],
                                       [(0.0, 1.0, B.ZONE_KIND(p[0], p[1]), 1.0) for p in pts])
            gb.poly(q2, uv2, None, None, cl)
    # hedge on the path walls (clipped box hedge cards on both faces), not over the water
    S_ = float(palette.CARD_SIZE)
    hx, hy, hw_, hh = palette.FOLIAGE_CELLS[6]
    u_0, u_1 = 2.0 + hx / S_, 2.0 + (hx + hw_) / S_
    v_0, v_1 = 1 - (hy + hh) / S_, 1 - hy / S_
    for lat_sign in (1, -1):
        for a, b_ in _dry_runs(c, lat_sign):
            u = a
            while u < b_ - 0.5:
                ue = min(b_, u + 4.0)
                (pa, za, la) = _wall_pt(c, u, lat_sign * (c.edge + WALL_T * 0.5))
                (pb, zb, lb) = _wall_pt(c, ue, lat_sign * (c.edge + WALL_T * 0.5))
                if in_pond(pa[0], pa[1], 0.0) and in_pond(pb[0], pb[1], 0.0):
                    u = ue
                    continue
                ta, tb = wall_height(c, u, lat_sign), wall_height(c, ue, lat_sign)
                q = [(pa[0], pa[1], za + ta - 0.1), (pb[0], pb[1], zb + tb - 0.1), (pb[0], pb[1], zb + tb + 1.1), (pa[0], pa[1], za + ta + 1.1)]
                fr = (ue - u) / 4.0
                uvs = [(u_0, v_0), (u_0 + (u_1 - u_0) * fr, v_0), (u_0 + (u_1 - u_0) * fr, v_1), (u_0, v_1)]
                cl = [(0.0, 0.5, 0.0, 1.0)] * 4
                sg.poly(q, uvs, False, None, cl)
                sg.poly(q[::-1], uvs[::-1], False, None, cl)
                u = ue
    # white hover posts on both walls once the path is out of sight of the road, and low lamps
    import props
    u = c.clear_in + 6.0
    n = 0
    while u < c.clear_out - 4.0:
        for lat_sign in (1, -1):
            (p, z, l) = _wall_pt(c, u, lat_sign * (c.edge + 0.25))
            kk = c.at_u(u)[0]
            if in_pond(p[0], p[1], 1.5):
                M = kit.frame((p[0], p[1], lvl - 0.6), c.tangent[kk])
                box(pr, M, -0.07, 0.07, -0.07, 0.07, 0.0, 1.5, "white_paint")
                box(pr, M, -0.075, 0.075, -0.075, 0.075, 1.5, 1.62, "led_strip")
            else:
                M = kit.frame((p[0], p[1], z + wall_height(c, u, lat_sign)), c.tangent[kk])
                box(pr, M, -0.07, 0.07, -0.07, 0.07, 0.0, 0.5, "white_paint")
                box(pr, M, -0.075, 0.075, -0.075, 0.075, 0.5, 0.62, "led_strip")
        if n % 3 == 1:
            (p, z, l) = _wall_pt(c, u, 0.0)
            props.LAMPS.append((p[0], p[1], z + 1.0, 0.95, 0.97, 1.0, 0.3, 7.0))
        n += 1
        u += 8.0


def build_entry_screens(c):
    """What hides an entry from the racing line: the estate's hoarding on the
    gore wall facing the road, and a screen of the same panels on posts in
    the lay by behind the gap (the tunnel); the hedge (the pond)."""
    import kit, palette, city
    from kit import box
    sg = kit.mb("s%02d_signs" % B.sector_of_index(c.ia), "signs")
    pr = _mb(c, "props", "props")
    lap = B.LAP
    if not c.d.get("covered"):
        return
    # hoardings on the shortcut's road side wall (the one between it and the lap), facing the lap
    lat_sign = -c.side          # the shortcut's wall nearest the lap
    brands = [palette.SIGN_INDEX[t] for t in ("BRANA", "FALLING ROCK", "PINEFOLD", "STONEWAY")]
    # the spoil tip in the gore, between the lap and the quarry track, that
    # hides the portal: a fan of broken slate tipped from the workings, thin
    # flakes lying down the slope, a few big slabs at its foot
    import random
    rnd = random.Random(31)
    tip = kit.mb("s%02d_props_near" % B.sector_of_index(c.ia), "props")
    land = kit.mb("s%02d_ground" % B.sector_of_index(c.ia), "ground", smooth=True)
    (p0, z0, l0) = _wall_pt(c, c.clear_in + 20.0, lat_sign * (c.edge + WALL_T + 8.0))
    ax, ay = p0[0], p0[1]
    base = _land(ax, ay)
    R, Ht = 12.0, 6.0
    TIP.update({"c": (ax, ay), "z": base})
    # (the flakes are left out: as boxes they read as stacked blocks; the rock kit brings boulders)
    # (the big slabs at the foot are left out: on the steep bank they stood in the air)
    runs = _wall_runs(c, lat_sign)
    if not runs:
        return
    a, b_ = runs[0]
    u = a + 0.5
    k = 0
    while u < min(b_, a + 34.0) - 6.0:
        (pa, za, la) = _wall_pt(c, u, lat_sign * (c.edge + WALL_T + 0.02))
        (pb, zb, lb) = _wall_pt(c, u + 6.0, lat_sign * (c.edge + WALL_T + 0.02))
        fwd = (pb[0] - pa[0], pb[1] - pa[1])
        # facing the lap: local -y must point away from the shortcut (towards the lap)
        if lat_sign > 0:
            M = kit.frame((pb[0], pb[1], zb), (-fwd[0], -fwd[1]))
        else:
            M = kit.frame((pa[0], pa[1], za), fwd)
        w = math.hypot(*fwd)
        rect = palette.sign_rect(brands[k % len(brands)])
        x0, x1, z0, z1 = city.fit_sign(0.0, w, 1.05 + 0.15 + w / 22.0, 1.2, rect)
        city.sign_face(sg, M, x0, x1, z0, z1, 0.0, rect, 0.2)
        k += 1
        u += 6.5


def build(b):
    """Everything of every shortcut (after the city and the props)."""
    count = [0]
    for c in CUTS:
        build_road(c)
        build_walls(c, count)
        if c.roof:
            build_tunnel(c)
        if c.d.get("pond"):
            build_pond(c)
        if B.STAGE >= 2:
            build_entry_screens(c)
    print("shortcuts: %d wall pieces; dropped %d buildings, %d trees, %d props, %d stray polygons" % (
        count[0], DROPPED["buildings"], DROPPED["trees"], DROPPED["props"], DROPPED["polys"]))


def respawns(c):
    """Three put back poses inside: [x, y, z, yaw] in Godot terms (yaw about
    +Y, 0 = facing -Z)."""
    out = []
    for f in (0.2, 0.5, 0.8):
        u = c.clear_in + 4.0 + (c.clear_out - c.clear_in - 8.0) * f
        k = int(round(u / c.step))
        x, y = c.xy[k]
        t = c.tangent[k]
        # Godot forward -Z; map (tx, ty) -> Godot (tx, -ty); yaw = atan2(-fx, -fz)
        fx, fz = t[0], -t[1]
        yaw = math.degrees(math.atan2(-fx, -fz))
        out.append([round(x, 3), round(c.floor[k] + 0.05, 3), round(-y, 3), round(yaw, 2)])
    return out


def place_data():
    """For place_data.json (finish_json.py writes track.json's "shortcuts")."""
    out = []
    for c in CUTS:
        out.append({
            "id": c.id, "xy": [[round(p[0], 3), round(p[1], 3)] for p in c.xy],
            "floor": [round(z, 3) for z in c.floor],
            "openings": [[round(B.LAP.s[a], 2), round(B.LAP.s[e], 2)] for a, e in c.spans],
            "roof": [round(c.roof[0], 2), round(c.roof[1], 2)] if c.roof else [],
            "pond": [[round(c.u[k], 2) for k in range(c.n) if in_pond(*c.xy[k], -1.0)][:1] +
                     [round(c.u[k], 2) for k in range(c.n) if in_pond(*c.xy[k], -1.0)][-1:]] if c.d.get("pond") else [],
            "respawns": respawns(c),
        })
    return out
