"""Lowtide Quarter: the lap as data (the street circuit).

Pure Python (math only) so it runs inside Blender and on its own. Built from
the master list in research/street-circuit.md section 3.1, the same walk and
solve as the first track's layout.py. Map coordinates: x east, y north, h up,
metres. Headings in degrees, 0 = east, left turns positive. The lap runs
clockwise seen from above. Godot coordinates are (x, h, -y).

Distances: d runs from the map origin (the end of T13, heading north), s from
the start line, which is 150 m up Foundry Row: s = d - 150 (mod the length).
The design's height and width keys are in d.
"""
import math

SAMPLE = 2.0
START_HEADING = 90.0
LINE_D = 150.0          # the start line, metres from the origin

SEGMENTS = [
    ("straight", 420.0, 0, "Foundry Row"),
    ("arc", 28.0, -90.0, "T1 Foundry Gate"),
    ("straight", 220.0, 0, "Cooper Lane"),
    ("arc", 24.0, 90.0, "T2 Weaver Dogleg"),
    ("straight", 30.0, 0, "Weaver link"),
    ("arc", 24.0, -90.0, "T3 Weaver Dogleg"),
    ("straight", 140.0, 0, "Market Row"),
    ("arc", 45.0, 40.0, "T4 Atrium Chicane"),
    ("arc", 45.0, -80.0, "T5 Atrium Chicane"),
    ("arc", 45.0, 40.0, "T6 Atrium Chicane"),
    ("straight", 70.0, 0, "Lock approach"),
    ("arc", 300.0, -12.0, "T7 Lock Kink"),
    ("arc", 300.0, 12.0, "T7 Lock Kink exit"),
    ("straight", None, 0, "Meridian Avenue"),      # solved (heading 0)
    ("arc", 17.5, -180.0, "T8 Pier Hairpin"),
    ("straight", 650.0, 0, "Waterfront"),
    ("arc", 24.0, 90.0, "T9 Quay Corner"),
    ("straight", None, 0, "Harbour Park"),         # solved (heading -90)
    ("arc", 150.0, 30.0, "T10 Park Esses"),
    ("arc", 150.0, -30.0, "T11 Park Esses exit"),
    ("straight", 40.0, 0, "Park exit"),
    ("arc", 24.0, -90.0, "T12 Rail Turn"),
    ("straight", 340.0, 0, "Yard run"),
    ("arc", 28.0, -90.0, "T13 Works Corner"),
]

# design keys (distance d from the origin, value), cosine eased, on the loop
H_KEYS = [(60, 4.0), (684, 5.5), (789, 6.0), (929, 6.0), (1055, 5.2), (1125, 4.0), (1157, 4.9), (1250.7, 3.8),
          (1530, 2.6), (1585, 2.2), (2235, 2.0), (2280, 2.0), (2390, 7.0), (2430, 7.0), (2540, 2.0), (2780, 2.0),
          (2900, -2.0), (2970, -2.0), (3100, 3.0)]
W_KEYS = [(0, 16), (420, 16), (464, 14), (534, 11), (789, 12), (930, 14), (1250, 14), (1530, 16), (1585, 14),
          (1600, 18), (2235, 18), (2273, 14), (2540, 14), (2737, 12), (3000, 12), (3115, 14)]

SHOULDER = 1.0      # gutter strip each side, drivable (road_shoulder)
CROWN = 0.015       # each half of the road falls 1.5 % to the gutter

# spans in s (from the start line): the design's section 3.5 and 3.2
HOVER_LANE = (1470.0, 2070.0)       # the old tram bed, right of the Waterfront
WHEELED = (779.0, 905.0)            # the Atrium Chicane
UPDRAFT_GAP = (1000.0, 1012.0)      # the Lock Bridge leaves
TUNNEL = (2690.0, 2890.0)           # the underpass box (covered: no Updraft)
DECK = (1980.0 + 150.0 - 150.0, 0)  # replaced below
GATES = [790.0, 1250.0, 1900.0, 2260.0, 2890.0]
SPRINT = (230.0 - 150.0, 2200.0 - 150.0)   # in s: start 80, finish 2050 (1,970 m)
TRAM_W = 5.0


def _walk(lengths):
    pts = [(0.0, 0.0)]
    curv = [0.0]
    secs = []
    x, y, h = 0.0, 0.0, math.radians(START_HEADING)
    li = 0
    step = 0.25
    for kind, a, b, name in SEGMENTS:
        i0 = len(pts) - 1
        if kind == "straight":
            L = a if a is not None else lengths[li]
            if a is None:
                li += 1
            n = max(1, int(math.ceil(abs(L) / step)))
            dx, dy = math.cos(h), math.sin(h)
            for k in range(1, n + 1):
                pts.append((x + dx * L * k / n, y + dy * L * k / n))
                curv.append(0.0)
            x, y = pts[-1]
        else:
            R, turn = a, math.radians(b)
            side = 1.0 if turn > 0 else -1.0
            nx, ny = -math.sin(h), math.cos(h)
            cx, cy = x + nx * R * side, y + ny * R * side
            n = max(2, int(math.ceil(abs(turn) * R / step)))
            for k in range(1, n + 1):
                hh = h + turn * k / n
                pts.append((cx + math.sin(hh) * R * side, cy - math.cos(hh) * R * side))
                curv.append(side / R)
            h += turn
            x, y = pts[-1]
        secs.append((name, i0, len(pts) - 1))
    return pts, curv, secs


def _solve():
    p0, _, _ = _walk([0.0, 0.0])
    ex, ey = p0[-1]
    ua = (1.0, 0.0)       # Meridian Avenue, heading 0
    ub = (0.0, -1.0)      # Harbour Park, heading -90
    det = ua[0] * ub[1] - ua[1] * ub[0]
    La = (-ex * ub[1] + ey * ub[0]) / det
    Lb = (ua[0] * -ey - ua[1] * -ex) / det
    return La, Lb


def smooth_keys(keys, s, L):
    keys = sorted(keys)
    n = len(keys)
    for i in range(n):
        s0, v0 = keys[i]
        s1, v1 = keys[(i + 1) % n]
        if i == n - 1:
            s1 += L
        ss = s if s >= s0 else s + L
        if s0 <= ss <= s1:
            t = (ss - s0) / max(1e-6, s1 - s0)
            t = 0.5 - 0.5 * math.cos(math.pi * t)
            return v0 + (v1 - v0) * t
    return keys[0][1]


def in_span(s, span, L):
    a, b = span
    s %= L
    if b < a:
        return s >= a or s <= b
    return a <= s <= b


class Lap:
    def __init__(self):
        La, Lb = _solve()
        self.free = (La, Lb)
        dense, dcurv, dsecs = _walk([La, Lb])
        ds = [0.0]
        for i in range(1, len(dense)):
            ds.append(ds[-1] + math.dist(dense[i], dense[i - 1]))
        self.length = ds[-1]
        L = self.length
        self.closure_error = math.dist(dense[0], dense[-1])
        n = int(round(self.length / SAMPLE))
        self.n = n
        self.step = self.length / n
        self.sections_d = [(name, ds[a], ds[b]) for name, a, b in dsecs]
        # resample from the start line (d = 150)
        xy, kap = [], []
        j = 0
        dvals = [(LINE_D + i * self.step) % L for i in range(n)]
        for d in dvals:
            j = 0 if d < ds[j] else j
            lo, hi = 0, len(ds) - 2
            while lo < hi:                     # binary search: ds[lo] <= d < ds[lo+1]
                mid = (lo + hi + 1) // 2
                if ds[mid] <= d:
                    lo = mid
                else:
                    hi = mid - 1
            j = lo
            t = (d - ds[j]) / max(1e-9, ds[j + 1] - ds[j])
            xy.append((dense[j][0] + (dense[j + 1][0] - dense[j][0]) * t,
                       dense[j][1] + (dense[j + 1][1] - dense[j][1]) * t))
            kap.append(dcurv[j + 1])
        self.xy = xy
        self.s = [i * self.step for i in range(n)]
        self.d = dvals
        self.kappa = kap
        self.kappa_smooth = self._box(kap, 6)
        self.tangent = []
        for i in range(n):
            a = xy[(i - 1) % n]
            b = xy[(i + 1) % n]
            dd = math.dist(a, b)
            self.tangent.append(((b[0] - a[0]) / dd, (b[1] - a[1]) / dd))
        self.left = [(-t[1], t[0]) for t in self.tangent]
        self.sections = [(nm, (a - LINE_D) % L, (b - LINE_D) % L) for nm, a, b in self.sections_d]
        self._profiles()

    def _box(self, arr, r):
        n = len(arr)
        out = []
        for i in range(n):
            acc = 0.0
            for k in range(-r, r + 1):
                acc += arr[(i + k) % n]
            out.append(acc / (2 * r + 1))
        return out

    def sec(self, name, frac=0.0):
        for nm, a, b in self.sections:
            if nm == name:
                if b < a:
                    b += self.length
                return (a + (b - a) * frac) % self.length
        raise KeyError(name)

    def sec_span(self, name):
        for nm, a, b in self.sections:
            if nm == name:
                return (a, b)
        raise KeyError(name)

    def in_span(self, s, span):
        return in_span(s, span, self.length)

    def index(self, s):
        return int(round((s % self.length) / self.step)) % self.n

    def _profiles(self):
        L = self.length
        self.h = [smooth_keys(H_KEYS, d, L) for d in self.d]
        self.width = [smooth_keys(W_KEYS, d, L) for d in self.d]
        # banking: the Park Esses lean 3 degrees into each turn (positive = right side low)
        S = self.sec
        bk = [(0.0, 0.0), (S("Harbour Park", 0.9), 0.0), (S("T10 Park Esses", 0.5), -3.0),
              (S("T11 Park Esses exit", 0.0), 0.0), (S("T11 Park Esses exit", 0.5), 3.0), (S("Park exit", 0.6), 0.0)]
        self.bank = [smooth_keys(bk, s, L) for s in self.s]
        self.deck = (S("Harbour Park", 0.02), S("T10 Park Esses", 0.02))
        self.tunnel = TUNNEL
        self.cutting = (S("Yard run", 0.0), S("T13 Works Corner", 0.3))
        self.lock = (S("T7 Lock Kink", 0.05), S("T7 Lock Kink", 0.55))
        self.pit = (3030.0 - 150.0 + 150.0 - 150.0, 180.0)   # s 2880 to 180 is pit lane country
        # run off each side beyond the shoulder (street: small, more on the
        # outside of the heavy braking corners)
        extra = [
            ("T1 Foundry Gate", 1, 4.5), ("T8 Pier Hairpin", 1, 7.0), ("T9 Quay Corner", -1, 3.5),
            ("T4 Atrium Chicane", -1, 2.0), ("T5 Atrium Chicane", 1, 2.5), ("T6 Atrium Chicane", -1, 1.5),
            ("T13 Works Corner", 1, 3.0), ("T12 Rail Turn", 1, 2.0), ("T2 Weaver Dogleg", -1, 1.5),
            ("T3 Weaver Dogleg", 1, 1.5),
        ]
        n = self.n
        rl = [0.6] * n
        rr = [0.6] * n
        for nm, side, amt in extra:
            a, b = self.sec_span(nm)
            if b < a:
                b += L
            for i in range(n):
                s = self.s[i]
                for ss in (s, s + L):
                    if a - 10 <= ss <= b + 25:
                        t = min(1.0, (ss - (a - 10)) / 12.0, (b + 25 - ss) / 18.0)
                        t = max(0.0, t)
                        if side > 0:
                            rl[i] = max(rl[i], 0.6 + amt * t)
                        else:
                            rr[i] = max(rr[i], 0.6 + amt * t)
        # the tram bed (hover lane) widens the right side of the Waterfront
        a, b = HOVER_LANE
        self.tram = [0.0] * n
        for i in range(n):
            s = self.s[i]
            if a - 30 <= s <= b + 30:
                t = min(1.0, (s - (a - 30)) / 30.0, (b + 30 - s) / 30.0)
                self.tram[i] = TRAM_W * max(0.0, t)
        self.runoff_l, self.runoff_r = self._box(rl, 3), self._box(rr, 3)
        for i in range(n):
            k = self.kappa_smooth[i]
            half = self.width[i] * 0.5 + SHOULDER
            if k > 1e-4:
                self.runoff_l[i] = max(0.4, min(self.runoff_l[i], 0.85 / k - half))
            elif k < -1e-4:
                self.runoff_r[i] = max(0.4, min(self.runoff_r[i], 0.85 / -k - half))

    def wall_offset(self, i, side):
        """Lateral distance from the centre line to the road face of the barrier."""
        r = self.runoff_l[i] if side > 0 else self.runoff_r[i] + self.tram[i]
        return self.width[i] * 0.5 + SHOULDER + r

    def crown_z(self, i, lateral):
        half = self.width[i] * 0.5
        c = CROWN * max(0.0, 1.0 - abs(self.bank[i]) / 2.0)
        return -c * min(abs(lateral), half)

    def point(self, i, lateral, lift=0.0):
        (x, y), (lx, ly) = self.xy[i], self.left[i]
        b = math.radians(self.bank[i])
        z = self.h[i] + lateral * math.tan(b) + self.crown_z(i, lateral) + lift
        return (x + lx * lateral, y + ly * lateral, z)


if __name__ == "__main__":
    lap = Lap()
    print("length %.2f m, samples %d, step %.4f, closure %.2e, free straights %.3f %.3f" % (
        lap.length, lap.n, lap.step, lap.closure_error, lap.free[0], lap.free[1]))
    for nm, a, b in lap.sections:
        print("  %-22s %7.1f %7.1f" % (nm, a, b))
    print("start", lap.xy[0], "h", lap.h[0], "w", lap.width[0])
    for s in (0, 500, 1007, 1250, 1900, 2260, 2790):
        i = lap.index(s)
        print("s %5d  xy (%.1f, %.1f) h %.2f w %.1f" % (s, lap.xy[i][0], lap.xy[i][1], lap.h[i], lap.width[i]))
