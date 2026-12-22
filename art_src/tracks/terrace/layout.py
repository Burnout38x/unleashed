"""Terrace Pass: the lap as data (a mountain road over terraced hillsides).

Pure Python (math only) so it runs inside Blender and on its own; the same
walk and solve as the Kiln District's layout.py. Map coordinates: x east,
y north (uphill), h up, metres. Headings in degrees, 0 = east, left turns
positive. Godot coordinates are (x, h, -y).

What was taken from real roads and terraced hillsides (nothing copied):
  - Alpine pass roads (the Stelvio's north face: about 7.4 % on average,
    11 to 13 % at worst, its hairpins numbered and stacked up one face):
    grades held at 8 to 9 % on the climbing legs, flatter (about 3 %)
    through each hairpin, hairpins stacked on one face of the hill with the
    legs running across the slope, a number board at each.
  - Douro valley vineyard terraces (low schist walls following the contours
    on the old narrow terraces, higher straight walls holding wide ones,
    machine cut earth banks on the newest; ramps and stairs between): the
    hillside is cut into steps of 2.5 to 4 m, walls following the contours,
    the old narrow ones on the steep upper slope, wide ones lower down.
  - Mountain roads in general: a gallery (a roofed shelf, open on the valley
    side on pillars) where the road runs under a cliff; blind crests on the
    ridge where the road tips over; the valley floor with its river and a
    weir; the far ridges in layers.

The lap (clockwise seen from above), in order. Stage 1b: the line follows
the contours, in round each gully and out round each spur; every bend is
entered and left on an easing curve, and nothing outside the grid straight
runs straight for more than about 100 m (layout.py prints the measures):
  Valley Straight   the grid (360 m) along the river: overtaking place one
  T1 Bridge Turn    a left over the mill bridge, the climb begins
  Mill Esses        quick esses beside the stream (right, left, right)
  T2 Terrace Gate   a left onto the switchbacks
  First to Third Terrace and H1 to H3: three hairpins at different headings
                    and radii (16, 16.5, 18 m), legs of 190, 181 and 143 m,
                    a kink in the first leg: the wheeled sector
  High Terrace      a contour road, in and out round a gully and a spur
  T7 Col Sweep      one long fast right over the blind crest at the top
                    (marker posts before it), the rough terrace strip on its
                    inside (the hover lane)
  Ridge Descent     fast open bends with the drop on one side, changing
                    sides once; the gallery, the Updraft gap over the gully
  T8 Lookout        a right onto the river road
  Riverside         flat out over fast kinks and the second blind crest
                    (marker posts), ending in T9 Weir: the hardest braking
                    of the lap (overtaking place two)
  Weir Rise, T10 Chapel  back onto the Valley Straight
"""
import math

SAMPLE = 2.0
START_HEADING = 0.0
LINE_D = 150.0          # the start line, metres from the origin

# The lap as linked pieces, section by section (stage 1b: a line that follows
# the contours). Each piece: ("S", length) a straight; ("B", angle, radius,
# ease) a bend of that many degrees (+ left) at that radius, entered and
# left on easing curves (curvature growing linearly over `ease` metres);
# ("X",) a straight whose length is solved so the lap closes; ("F", radius,
# ease) the bend whose angle is solved so the lap closes in heading.
PIECES = [
    ("Valley Straight", [("S", 360.0)]),
    ("T1 Bridge Turn", [("B", 92.0, 52.0, 30.0)]),
    ("Mill Esses", [("B", 3.0, 480.0, 10.0), ("B", -28.0, 90.0, 25.0), ("B", 2.0, 480.0, 10.0), ("B", 34.0, 68.0, 25.0),
                    ("B", -2.0, 480.0, 10.0), ("B", -22.0, 110.0, 25.0), ("B", -3.0, 480.0, 10.0)]),
    ("T2 Terrace Gate", [("B", 100.0, 38.0, 25.0)]),
    ("First Terrace", [("B", 5.0, 480.0, 10.0), ("B", -9.0, 160.0, 20.0), ("B", 4.0, 480.0, 10.0),
                       ("B", 6.0, 200.0, 20.0), ("B", -2.0, 480.0, 10.0)]),
    ("H1 Hairpin", [("B", -172.0, 16.0, 12.0)]),
    ("Second Terrace", [("B", -4.0, 480.0, 10.0), ("B", 8.0, 250.0, 20.0), ("B", -6.0, 480.0, 10.0), ("B", 2.0, 480.0, 10.0)]),
    ("H2 Hairpin", [("B", 178.0, 16.5, 12.0)]),
    ("Third Terrace", [("B", 5.0, 480.0, 10.0), ("B", -6.0, 300.0, 20.0), ("B", 2.0, 480.0, 10.0), ("B", -1.5, 480.0, 10.0)]),
    ("H3 Hairpin", [("B", -180.0, 18.0, 14.0)]),
    ("High Terrace", [("B", 3.0, 480.0, 10.0), ("B", 16.0, 320.0, 40.0), ("B", 3.0, 480.0, 10.0),
                      ("B", -22.0, 260.0, 40.0), ("B", 2.0, 480.0, 10.0)]),
    ("T7 Col Sweep", [("B", -95.0, 165.0, 60.0)]),
    ("Ridge Descent", [("B", 3.0, 480.0, 10.0), ("B", 18.0, 220.0, 40.0), ("B", -3.0, 480.0, 10.0),
                       ("B", -26.0, 200.0, 40.0), ("B", 3.0, 480.0, 10.0)]),
    ("T8 Lookout", [("B", -74.0, 65.0, 30.0)]),
    ("Riverside", [("B", -1.5, 480.0, 10.0), ("B", 10.0, 420.0, 30.0), ("B", -3.0, 480.0, 10.0), ("B", -12.0, 350.0, 30.0),
                   ("B", 4.0, 480.0, 10.0), ("B", 14.0, 380.0, 30.0), ("B", -3.0, 480.0, 10.0),
                   ("B", -9.0, 450.0, 30.0), ("B", 5.0, 480.0, 10.0), ("B", -5.0, 480.0, 10.0),
                   ("X",), ("B", -4.0, 480.0, 10.0), ("B", 4.0, 480.0, 10.0), ("B", 6.0, 500.0, 20.0),
                   ("B", -1.5, 480.0, 10.0)]),
    ("T9 Weir", [("B", -125.0, 26.0, 20.0)]),
    ("Weir Rise", [("X",)]),
    ("T10 Chapel", [("F", 45.0, 25.0)]),
]

SHOULDER = 1.0
CROWN = 0.015
# heights (section, fraction, metres): the valley floor about 0, the top about 122
# heights (section, fraction, metres): the valley floor about 0, the top about
# 122, with small dips and crests (2 to 5 m) rolling through the climbs
H_SECT = [("Valley Straight", 0.0, 1.0), ("Valley Straight", 0.5, -1.0), ("Valley Straight", 0.8, 0.5),
          ("T1 Bridge Turn", 0.5, -2.0), ("Mill Esses", 0.1, -1.0), ("Mill Esses", 0.4, 7.5),
          ("Mill Esses", 0.52, 7.0), ("Mill Esses", 1.0, 21.0), ("T2 Terrace Gate", 1.0, 23.5),
          ("First Terrace", 0.5, 32.5), ("First Terrace", 0.62, 33.0), ("First Terrace", 1.0, 39.5),
          ("H1 Hairpin", 1.0, 41.5), ("Second Terrace", 1.0, 58.5), ("H2 Hairpin", 1.0, 60.5),
          ("Third Terrace", 1.0, 74.0), ("H3 Hairpin", 1.0, 76.0), ("High Terrace", 0.35, 87.0),
          ("High Terrace", 0.47, 88.5), ("High Terrace", 1.0, 105.5), ("T7 Col Sweep", 0.45, 119.2),
          ("T7 Col Sweep", 1.0, 112.5), ("Ridge Descent", 0.3, 104.5), ("Ridge Descent", 0.45, 103.5),
          ("Ridge Descent", 0.55, 104.0), ("Ridge Descent", 1.0, 89.5), ("T8 Lookout", 1.0, 81.5),
          ("Riverside", 0.2, 78.0), ("Riverside", 0.62, 44.5), ("Riverside", 0.86, 24.0), ("Riverside", 1.0, 18.5),
          ("T9 Weir", 1.0, 14.5), ("Weir Rise", 1.0, 9.0), ("T10 Chapel", 1.0, 1.5)]
# (the Weir is nearly level, so the old workings under Weir Knoll fall at under 10 %)
W_SECT = [("Valley Straight", 0.0, 15.0), ("Valley Straight", 0.9, 15.0), ("T1 Bridge Turn", 0.5, 14.0),
          ("Mill Esses", 0.5, 13.0), ("T2 Terrace Gate", 0.5, 14.5), ("First Terrace", 0.2, 13.5),
          ("First Terrace", 0.7, 12.5), ("H1 Hairpin", 0.5, 15.0), ("Second Terrace", 0.15, 13.5),
          ("Second Terrace", 0.85, 13.5), ("H2 Hairpin", 0.5, 15.0), ("Third Terrace", 0.15, 12.5),
          ("Third Terrace", 0.85, 12.5), ("H3 Hairpin", 0.5, 15.0), ("High Terrace", 0.2, 12.5),
          ("High Terrace", 0.9, 13.0), ("T7 Col Sweep", 0.5, 14.0), ("Ridge Descent", 0.5, 12.5),
          ("T8 Lookout", 0.5, 15.0), ("Riverside", 0.1, 15.0), ("Riverside", 0.9, 15.0), ("T9 Weir", 0.5, 15.0),
          ("Weir Rise", 0.5, 14.0), ("T10 Chapel", 0.5, 14.0)]
# banking in the fast bends (degrees, + = the left side low: a right hander leans right side low)
BANK_SECT = [("T7 Col Sweep", 0.5, -3.0), ("Ridge Descent", 0.25, 2.0), ("Ridge Descent", 0.7, -2.0),
             ("T1 Bridge Turn", 0.5, 2.0)]

GRAVEL_W = 7.0          # the rough terrace strip inside the Col Sweep (hover lane)
TRAM_W = GRAVEL_W
SEP_GAP = 16.0          # its mouths
SEP_TAPER = 14.0
SEP_T = 0.5


def _pieces(fit_angle, lengths):
    """(kind, length, k0, k1, turn) for every piece, per section."""
    out = []
    li = 0
    for name, ps in PIECES:
        sec = []
        for p in ps:
            if p[0] == "S":
                sec.append((p[1], 0.0, 0.0))
            elif p[0] == "X":
                sec.append((lengths[li], 0.0, 0.0))
                li += 1
            else:
                if p[0] == "B":
                    ang, R, e = p[1], p[2], p[3]
                else:
                    ang, R, e = fit_angle, p[1], p[2]
                sign = 1.0 if ang > 0 else -1.0
                k = sign / R
                turn = math.radians(abs(ang))
                e = min(e, turn * R * 0.5)            # the easings take at most the whole bend
                arc = turn * R - e                     # two easings of e turn as much as one arc of e
                sec.append((e, 0.0, k))
                sec.append((max(0.0, arc), k, k))
                sec.append((e, k, 0.0))
        out.append((name, sec))
    return out


def _walk_pieces(fit_angle, lengths):
    pts = [(0.0, 0.0)]
    curv = [0.0]
    secs = []
    x, y, h = 0.0, 0.0, math.radians(START_HEADING)
    step = 0.25
    for name, sec in _pieces(fit_angle, lengths):
        i0 = len(pts) - 1
        for L, k0, k1 in sec:
            n = max(1, int(math.ceil(abs(L) / step)))
            ds = L / n
            for m in range(n):
                k = k0 + (k1 - k0) * (m + 0.5) / n
                h += k * ds
                x += math.cos(h) * ds
                y += math.sin(h) * ds
                pts.append((x, y))
                curv.append(k)
        secs.append((name, i0, len(pts) - 1))
    return pts, curv, secs, h


def _turn_total():
    tot = 0.0
    for name, ps in PIECES:
        for p in ps:
            if p[0] == "B":
                tot += p[1]
    return tot


def _solve():
    fit = -360.0 + START_HEADING * 0 - _turn_total()
    p0, _, _, _ = _walk_pieces(fit, [0.0, 0.0])
    ex, ey = p0[-1]
    # the directions of the two solved straights
    dirs = []
    for k in range(2):
        lens = [0.0, 0.0]
        lens[k] = 1.0
        p1, _, _, _ = _walk_pieces(fit, lens)
        dirs.append((p1[-1][0] - ex, p1[-1][1] - ey))
    ua, ub = dirs
    det = ua[0] * ub[1] - ua[1] * ub[0]
    La = (-ex * ub[1] + ey * ub[0]) / det
    Lb = (ua[0] * -ey - ua[1] * -ex) / det
    return fit, La, Lb


def _walk(lengths):
    fit = -360.0 - _turn_total()
    pts, curv, secs, _h = _walk_pieces(fit, lengths)
    return pts, curv, secs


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


def linear_keys(keys, s, L):
    """Piecewise linear (constant grades between keys), eased afterwards."""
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
        fit, La, Lb = _solve()
        self.fit_angle = fit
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
        # the switchbacks (wheeled sector): from T2's exit to H3's exit
        self.wheeled = (r(S("First Terrace", 0.0)), r(S("Third Terrace", 1.0) + 60.0))
        # the stacked legs (the High Terrace runs above the second hairpin)
        self.switchbacks = (r(S("T2 Terrace Gate", 0.0)), r(S("High Terrace", 0.6)))
        # the gallery under the cliff on the Ridge Descent (covered: no Updraft)
        self.gallery = (r(S("Ridge Descent", 0.42)), r(S("Ridge Descent", 0.72)))
        self.low_roofs = [self.gallery]
        # the Updraft gap: a bridge over the gully below the gallery's end
        a = S("Ridge Descent", 0.86)
        self.updraft_gap = (r(a), r(a + 12.0))
        # the rough terrace strip inside the Col Sweep (hover lane), right side
        self.hover_lane = (r(S("High Terrace", 0.9)), r(S("Ridge Descent", 0.28)))
        self.separator = (r(self.hover_lane[0] + SEP_GAP), r(self.hover_lane[1] - SEP_GAP))
        self.hover_span = (r(self.separator[0] + SEP_TAPER), r(self.separator[1] - SEP_TAPER))
        self.gates = [r(S("Valley Straight", 0.8)), r(S("Second Terrace", 0.5)), r(S("High Terrace", 0.6)),
                      r(S("Riverside", 0.3)), r(S("Riverside", 0.85))]
        # the Sprint: from the Valley Straight up the switchbacks, over the col,
        # down the ridge, finishing above the gully
        self.sprint = (80.0, r(S("Ridge Descent", 0.4)))
        self.deck = self.tunnel = self.cutting = (-1.0, -1.0)

    def _profiles(self):
        L = self.length
        S = self.sec
        hk = [(((S(nm, f) + LINE_D) % L), v) for nm, f, v in H_SECT]
        wk = [(((S(nm, f) + LINE_D) % L), v) for nm, f, v in W_SECT]
        raw = [linear_keys(hk, d, L) for d in self.d]
        # ease the grade changes over about 50 m (vertical curves, no kinks)
        self.h = self._box(self._box(self._box(raw, 8), 8), 6)
        self.width = [smooth_keys(wk, d, L) for d in self.d]
        bank = []
        for nm, f, v in BANK_SECT:
            c = S(nm, f)
            span = 0.5 * (lambda ab: (ab[1] - ab[0]) % L)(self.sec_span(nm))
            bank += [((c - span - 40.0 + LINE_D) % L, 0.0), ((c + LINE_D) % L, v), ((c + span + 40.0 + LINE_D) % L, 0.0)]
        self.bank = [smooth_keys(bank, d, L) if self._near_bank(d, bank) else 0.0 for d in self.d]
        extra = [("T1 Bridge Turn", -1, 3.0), ("T2 Terrace Gate", -1, 4.0), ("H1 Hairpin", 1, 2.5),
                 ("H2 Hairpin", -1, 2.5), ("H3 Hairpin", 1, 2.5), ("T7 Col Sweep", 1, 2.0),
                 ("T8 Lookout", 1, 3.5), ("T9 Weir", 1, 4.0), ("T10 Chapel", 1, 3.0)]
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
        a, b = self.hover_lane
        self.tram = [0.0] * n
        for i in range(n):
            s = self.s[i]
            if self.in_span(s, (a - 30, b + 30)):
                t = min(1.0, ((s - (a - 30)) % L) / 30.0, ((b + 30 - s) % L) / 30.0)
                self.tram[i] = GRAVEL_W * max(0.0, t)
                rr[i] = 0.3
        self.runoff_l, self.runoff_r = self._box(rl, 3), self._box(rr, 3)
        for i in range(n):
            k = self.kappa_smooth[i]
            half = self.width[i] * 0.5 + SHOULDER
            if k > 1e-4:
                self.runoff_l[i] = max(0.3, min(self.runoff_l[i], 0.85 / k - half))
            elif k < -1e-4:
                self.runoff_r[i] = max(0.3, min(self.runoff_r[i], 0.85 / -k - half))

    def _near_bank(self, d, keys):
        L = self.length
        for k in range(0, len(keys), 3):
            a, b = keys[k][0], keys[k + 2][0]
            if in_span(d, (a, b), L):
                return True
        return False

    def wall_offset(self, i, side):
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

    def grade(self, i):
        return (self.h[(i + 1) % self.n] - self.h[(i - 1) % self.n]) / (2 * self.step)


def measure(lap):
    """The plan's character: the share of the lap that is straight (radius
    over 800 m, curvature smoothed over 10 m), the longest straight (and the
    longest outside the grid straight), the number of direction changes
    (left to right or back, ignoring bends gentler than 800 m) and the
    tightest radius of each bend, in order."""
    n = lap.n
    k = lap._box(lap.kappa, 2)
    straight = [abs(v) < 1.0 / 800.0 for v in k]
    share = sum(straight) / n
    runs = []
    i0 = next(i for i in range(n) if not straight[i])
    i = i0
    run = 0
    for c in range(n + 1):
        j = (i0 + c) % n
        if straight[j]:
            run += 1
        else:
            if run:
                runs.append((run * lap.step, lap.s[(j - run) % n]))
            run = 0
    grid = lap.sec_span("Valley Straight")
    longest = max(runs)
    off = max([r for r in runs if not lap.in_span(r[1] + r[0] * 0.5, grid)] or [(0.0, 0.0)])
    changes = 0
    last = 0
    corners = []
    cur = None
    for c in range(n):
        j = (i0 + c) % n
        sg = 0 if straight[j] else (1 if k[j] > 0 else -1)
        if sg != 0 and sg != last and last != 0:
            changes += 1
        if sg != 0:
            last = sg
        if sg != 0 and (cur is None or cur[0] != sg):
            if cur is not None:
                corners.append(("L" if cur[0] > 0 else "R", int(round(1.0 / cur[1]))))
            cur = [sg, abs(k[j])]
        elif sg != 0:
            cur[1] = max(cur[1], abs(k[j]))
        elif cur is not None:
            corners.append(("L" if cur[0] > 0 else "R", int(round(1.0 / cur[1]))))
            cur = None
    if cur is not None:
        corners.append(("L" if cur[0] > 0 else "R", int(round(1.0 / cur[1]))))
    return {"straight_share": share, "longest": longest[0], "longest_at": "s %.0f" % longest[1],
            "longest_off_grid": off[0], "changes": changes, "corners": corners}


if __name__ == "__main__":
    lap = Lap()
    print("length %.2f m, samples %d, closure %.2e, free straights %.1f %.1f" % (
        lap.length, lap.n, lap.closure_error, lap.free[0], lap.free[1]))
    for nm, a, b in lap.sections:
        i = lap.index((a + b) / 2)
        print("  %-18s %7.1f %7.1f  h %.1f" % (nm, a, b, lap.h[i]))
    print("height %.1f to %.1f (climb %.1f)" % (min(lap.h), max(lap.h), max(lap.h) - min(lap.h)))
    g = [lap.grade(i) * 100 for i in range(lap.n)]
    print("grades %.1f %% to %.1f %%" % (min(g), max(g)))
    # vertical radius at crests and dips
    rv = 1e9
    for i in range(lap.n):
        d2 = (lap.h[(i + 10) % lap.n] - 2 * lap.h[i] + lap.h[(i - 10) % lap.n]) / (20.0 * lap.step) ** 2 * 4
        if abs(d2) > 1e-6:
            rv = min(rv, 1.0 / abs(d2))
    print("tightest vertical radius %.0f m" % rv)
    print("wheeled", lap.wheeled, "gallery", lap.gallery, "updraft", lap.updraft_gap, "hover", lap.hover_span)
    print("gates", lap.gates, "sprint", lap.sprint, lap.sprint[1] - lap.sprint[0])
    worst = (1e9, 0, 0)
    for i in range(0, lap.n, 3):
        for j in range(i + 1, lap.n, 3):
            along = min(abs(j - i), lap.n - abs(j - i)) * lap.step
            if along < 150:
                continue
            if lap.in_span(lap.s[i], lap.switchbacks) and lap.in_span(lap.s[j], lap.switchbacks):
                continue
            d = math.dist(lap.xy[i], lap.xy[j])
            if d < worst[0]:
                worst = (d, lap.s[i], lap.s[j])
    print("nearest unrelated stretches %.1f m at s %.0f and %.0f" % worst)
    sw = 1e9
    for i in range(0, lap.n):
        for j in range(i + 1, lap.n):
            along = min(abs(j - i), lap.n - abs(j - i)) * lap.step
            if along < 120 or not (lap.in_span(lap.s[i], lap.switchbacks) and lap.in_span(lap.s[j], lap.switchbacks)):
                continue
            sw = min(sw, math.dist(lap.xy[i], lap.xy[j]))
    print("switchback legs at least %.1f m apart (centre to centre)" % sw)
    m = measure(lap)
    print("straight share (radius over 800 m) %.1f %%, longest straight %.0f m (%s), outside the grid %.0f m" % (
        m["straight_share"] * 100, m["longest"], m["longest_at"], m["longest_off_grid"]))
    print("direction changes %d" % m["changes"])
    print("corner radii in order:", ", ".join("%s %d" % (d, r) for d, r in m["corners"]))
