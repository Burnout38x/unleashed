"""Kiln District: the lap as data (an industrial street circuit).

Pure Python (math only) so it runs inside Blender and on its own. The same
walk and solve as Lowtide's layout.py. Map coordinates: x east, y north, h up,
metres. Headings in degrees, 0 = east, left turns positive. The lap runs
clockwise seen from above. Godot coordinates are (x, h, -y).

The lap, in order (DESIGN.md section 7, row 2):
  Kiln Row        the grid and the start, between the stacked kilns
  T1 Stack Corner a 90 degree right under the chimney stacks
  Clay Street     a short run past the clay stores
  T2 Saggar Turn  a 90 degree left into the alley
  Saggar Alley    11 m between brick walls, half of it under a conveyor bridge
  T3 Alley Mouth  a 90 degree right out of the alley
  Yard Gate, T4   a fast kink under the first crane
  Gantry Run      flat out under the crane gantries
  T5 Kiln Door    the kiln door corner: on lap two the door opens and floods
                  it with orange (the hidden Kiln Hall shortcut cuts inside it)
  Furnace Lane    downhill, over the loading pit (the Updraft gap)
  T6 to T8        the Crane Chicane (the wheeled sector: hard braking)
  T9 Dock Corner  a 90 degree right onto the dock
  Dock Road       the long full throttle run: under the drying sheds (covered),
                  then beside the gravel yard (the hover lane)
  T10 Slag Corner a 90 degree right back onto Kiln Row

Distances: d runs from the map origin (the end of T10, heading north), s from
the start line, 150 m up Kiln Row: s = d - 150 (mod the length).
"""
import math

SAMPLE = 2.0
START_HEADING = 90.0
LINE_D = 150.0          # the start line, metres from the origin

SEGMENTS = [
    ("straight", 430.0, 0, "Kiln Row"),
    ("arc", 26.0, -90.0, "T1 Stack Corner"),
    ("straight", 190.0, 0, "Clay Street"),
    ("arc", 24.0, 90.0, "T2 Saggar Turn"),
    ("straight", 170.0, 0, "Saggar Alley"),
    ("arc", 21.0, -90.0, "T3 Alley Mouth"),
    ("straight", 140.0, 0, "Yard Gate"),
    ("arc", 260.0, -14.0, "T4 Gantry Kink"),
    ("arc", 260.0, 14.0, "T4 Gantry Kink exit"),
    ("straight", None, 0, "Gantry Run"),          # solved (heading 0)
    ("arc", 24.0, -90.0, "T5 Kiln Door"),
    ("straight", None, 0, "Furnace Lane"),        # solved (heading -90)
    ("arc", 44.0, 40.0, "T6 Crane Chicane"),
    ("arc", 44.0, -80.0, "T7 Crane Chicane"),
    ("arc", 44.0, 40.0, "T8 Crane Chicane"),
    ("straight", 130.0, 0, "Chicane exit"),
    ("arc", 22.0, -90.0, "T9 Dock Corner"),
    ("straight", 880.0, 0, "Dock Road"),
    ("arc", 30.0, -90.0, "T10 Slag Corner"),
]

# the Dock Road ends where T10 begins at (30, -30); T10 ends at the origin.

SHOULDER = 1.0      # gutter strip each side, drivable (road_shoulder)
CROWN = 0.015       # each half of the road falls 1.5 % to the gutter

# Heights and widths are keyed by section (fraction along it), so they follow
# the solved lengths: (section, fraction, value).
H_SECT = [("Kiln Row", 0.0, 4.0), ("Kiln Row", 0.9, 4.6), ("Clay Street", 0.5, 5.4), ("Saggar Alley", 0.1, 6.0),
          ("Saggar Alley", 0.9, 6.0), ("Yard Gate", 0.6, 7.0), ("Gantry Run", 0.3, 8.0), ("Gantry Run", 0.85, 8.0),
          ("Furnace Lane", 0.15, 7.4), ("Furnace Lane", 0.75, 4.6), ("T7 Crane Chicane", 0.5, 3.8),
          ("Chicane exit", 0.8, 3.0), ("Dock Road", 0.1, 2.4), ("Dock Road", 0.9, 2.6), ("T10 Slag Corner", 0.6, 3.6)]
W_SECT = [("Kiln Row", 0.0, 16.0), ("Kiln Row", 0.85, 16.0), ("T1 Stack Corner", 0.6, 14.0), ("Clay Street", 0.8, 13.0),
          ("T2 Saggar Turn", 0.8, 11.0), ("Saggar Alley", 1.0, 11.0), ("T3 Alley Mouth", 1.0, 12.0),
          ("Yard Gate", 0.7, 14.0), ("Gantry Run", 0.2, 15.0), ("Gantry Run", 0.9, 14.0), ("T5 Kiln Door", 1.0, 13.0),
          ("Furnace Lane", 0.2, 14.0), ("Furnace Lane", 0.9, 13.0), ("T6 Crane Chicane", 0.1, 12.0),
          ("T8 Crane Chicane", 1.0, 12.0), ("Chicane exit", 0.7, 14.0), ("Dock Road", 0.05, 15.0),
          ("Dock Road", 0.95, 15.0), ("T10 Slag Corner", 0.8, 16.0)]

# spans in s (from the start line), set from the sections in Lap._spans()
GRAVEL_W = 5.4      # the gravel yard strip beside the Dock Road (hover lane), past its separator
SEP_T = 0.4         # the low separator between the road and the yard
SEP_GAP = 18.0      # the yard's mouths at both ends (no separator)
SEP_TAPER = 16.0    # the separator's ends angle out into the yard over this length
TRAM_W = GRAVEL_W   # the name the shared build code reads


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
    ua = (1.0, 0.0)       # Gantry Run, heading 0
    ub = (0.0, -1.0)      # Furnace Lane, heading -90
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
        xy, kap = [], []
        dvals = [(LINE_D + i * self.step) % L for i in range(n)]
        for d in dvals:
            lo, hi = 0, len(ds) - 2
            while lo < hi:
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
        self._spans()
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

    def _spans(self):
        S = self.sec
        r = lambda v: round(v, 1)
        # the Crane Chicane (wheeled sector): from its braking zone to its exit
        self.wheeled = (r(S("T6 Crane Chicane") - 30.0), r(S("Chicane exit", 0.15)))
        # the loading pit on Furnace Lane: a steel plate bridge, 12 m (the Updraft gap)
        a = S("Furnace Lane", 0.62)
        self.updraft_gap = (r(a), r(a + 12.0))
        # covered: the conveyor bridge over Saggar Alley and the drying sheds over the Dock Road
        self.alley_roof = (r(S("Saggar Alley", 0.38)), r(S("Saggar Alley", 0.78)))
        self.sheds = (r(S("Dock Road", 0.08)), r(S("Dock Road", 0.36)))
        self.low_roofs = [self.alley_roof, self.sheds]
        # spans the shared street kit asks about (none here)
        self.deck = self.tunnel = self.cutting = (-1.0, -1.0)
        # the gravel yard beside the Dock Road (hover lane), on the right (the infield)
        self.hover_lane = (r(S("Dock Road", 0.42)), r(S("Dock Road", 0.9)))
        # the span that is hover only: between the yard's mouths, behind the separator
        self.separator = (r(self.hover_lane[0] + SEP_GAP), r(self.hover_lane[1] - SEP_GAP))
        self.hover_span = (r(self.separator[0] + SEP_TAPER), r(self.separator[1] - SEP_TAPER))
        # five Supply Gates spread round the lap
        self.gates = [r(S("Clay Street", 0.45)), r(S("Gantry Run", 0.35)), r(S("Chicane exit", 0.6)),
                      r(S("Dock Road", 0.25)), r(S("Dock Road", 0.97) - 40.0)]
        # the Sprint: from Kiln Row (s 80) through the alley, the cranes, the kiln door,
        # the chicane and the dock, finishing under the last shed of the Dock Road
        self.sprint = (80.0, r(S("Dock Road", 0.38)))

    def _profiles(self):
        L = self.length
        S = self.sec
        hk = [(((S(nm, f) + LINE_D) % L), v) for nm, f, v in H_SECT]
        wk = [(((S(nm, f) + LINE_D) % L), v) for nm, f, v in W_SECT]
        self.h = [smooth_keys(hk, d, L) for d in self.d]
        self.width = [smooth_keys(wk, d, L) for d in self.d]
        self.bank = [0.0] * self.n
        extra = [
            ("T1 Stack Corner", 1, 4.0), ("T2 Saggar Turn", -1, 1.2), ("T3 Alley Mouth", 1, 2.0),
            ("T5 Kiln Door", 1, 4.0), ("T6 Crane Chicane", -1, 2.0), ("T7 Crane Chicane", 1, 3.0),
            ("T8 Crane Chicane", -1, 2.0), ("T9 Dock Corner", 1, 4.0), ("T10 Slag Corner", 1, 3.5),
            ("T4 Gantry Kink", 1, 1.5),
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
        # the alley: no run off, the walls stand at the gutter
        a, b = self.sec_span("Saggar Alley")
        for i in range(n):
            if a + 6 <= self.s[i] <= b - 6:
                rl[i] = rr[i] = 0.35
        # the gravel yard (hover lane) widens the right side of the Dock Road
        a, b = self.hover_lane
        self.tram = [0.0] * n
        for i in range(n):
            s = self.s[i]
            if a - 30 <= s <= b + 30:
                t = min(1.0, (s - (a - 30)) / 30.0, (b + 30 - s) / 30.0)
                self.tram[i] = GRAVEL_W * max(0.0, t)
        # along the yard the run off on the right is the separator's foot
        for i in range(n):
            if a - 30 <= self.s[i] <= b + 30:
                rr[i] = 0.3
        self.runoff_l, self.runoff_r = self._box(rl, 3), self._box(rr, 3)
        for i in range(n):
            k = self.kappa_smooth[i]
            half = self.width[i] * 0.5 + SHOULDER
            if k > 1e-4:
                self.runoff_l[i] = max(0.3, min(self.runoff_l[i], 0.85 / k - half))
            elif k < -1e-4:
                self.runoff_r[i] = max(0.3, min(self.runoff_r[i], 0.85 / -k - half))

    def wall_offset(self, i, side):
        """Lateral distance from the centre line to the road face of the barrier."""
        r = self.runoff_l[i] if side > 0 else self.runoff_r[i] + self.tram[i]
        return self.width[i] * 0.5 + SHOULDER + r

    def crown_z(self, i, lateral):
        half = self.width[i] * 0.5
        return -CROWN * min(abs(lateral), half)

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
    print("wheeled", lap.wheeled, "updraft", lap.updraft_gap, "roofs", lap.low_roofs, "hover", lap.hover_lane)
    print("gates", lap.gates, "sprint", lap.sprint, lap.sprint[1] - lap.sprint[0])
    print("start", lap.xy[0], "h", lap.h[0], "w", lap.width[0])
    # nearest unrelated stretches (the test's overlap rule)
    import itertools
    worst = (1e9, 0, 0)
    for i in range(0, lap.n, 3):
        for j in range(i + 1, lap.n, 3):
            along = min(abs(j - i), lap.n - abs(j - i)) * lap.step
            if along < 150:
                continue
            d = math.dist(lap.xy[i], lap.xy[j])
            if d < worst[0]:
                worst = (d, lap.s[i], lap.s[j])
    print("nearest unrelated stretches %.1f m at s %.0f and %.0f" % worst)
    print("heights %.1f to %.1f, widths %.1f to %.1f" % (min(lap.h), max(lap.h), min(lap.width), max(lap.width)))
