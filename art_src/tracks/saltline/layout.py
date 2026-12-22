"""Saltline Causeway: the lap as data.

Pure Python (math only) so it runs inside Blender and on its own. Map
coordinates: x east, y north, h up, metres. Headings in degrees, 0 = east,
left turns positive. The lap runs clockwise seen from above.

Godot coordinates (what the glb and track.json use) are (x, h, -y).

Corners, in driving order:
  Start straight (north, pits on the right, grandstand on the left)
  T1 "Gantry"        medium right, 90 deg, onto the causeway
  Causeway           the long straight east across the lagoon, over the
                     channel bridge (a gentle hump) with offshore turbines
  T2 "Saltbowl"      fast banked right sweeper, 180 deg, on the island
  Island run         short straight west
  T3 "Kink"          fast left
  Pan Crest          straight over the salt heap ridge, light at the top
  T4-T5 "Brine S"    right then left, through the evaporation ponds
  T6 "Brine Hook"    tight right hairpin, made for drifting
  Works run          straight past the salt works
  T7 "Pipeline"      medium left back onto the start straight
"""
import math

SAMPLE = 2.0  # target spacing of the centre line samples (m)

# The sun (golden hour). Direction TO the sun: azimuth from +x (east) towards
# +y (north), elevation above the horizon. Shared with Godot via track.json.
SUN_AZIMUTH = 105.0
SUN_ELEVATION = 9.0

# Segments: (kind, a, b, name). Straights with length None are solved so the
# loop closes. kind "arc": a = radius, b = turn in degrees (left positive).
START_HEADING = 90.0
SEGMENTS = [
    ("straight", None, 0, "Start straight"),      # heading 90, solved (y)
    ("arc", 52.0, -90.0, "T1 Gantry"),
    ("straight", 70.0, 0, "Causeway entry"),
    ("arc", 900.0, 9.0, "Causeway bend"),
    ("straight", None, 0, "Causeway"),            # heading 9, solved (x)
    ("arc", 900.0, -9.0, "Causeway exit"),
    ("arc", 165.0, -180.0, "T2 Saltbowl"),
    ("straight", 170.0, 0, "Island run"),
    ("arc", 150.0, 32.0, "T3 Kink"),
    ("straight", 340.0, 0, "Pan Crest"),
    ("arc", 48.0, -68.0, "T4 Brine S"),
    ("straight", 18.0, 0, "Brine S link"),
    ("arc", 48.0, 68.0, "T5 Brine S"),
    ("straight", 125.0, 0, "Hook approach"),
    ("arc", 17.0, -162.0, "T6 Brine Hook"),
    ("straight", 175.0, 0, "Works run"),
    ("arc", 62.0, 40.0, "T7 Pipeline"),
]


def _walk(lengths):
    """Walks the segments with the given straight lengths. Returns dense points
    (x, y), signed curvature per point and section spans in dense indices."""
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
    # free straights: start straight heading 90 (0,1); causeway heading 9.
    # Their directions are fixed by the turns before them.
    ua = (math.cos(math.radians(START_HEADING)), math.sin(math.radians(START_HEADING)))
    hb = START_HEADING - 90.0 + 9.0
    ub = (math.cos(math.radians(hb)), math.sin(math.radians(hb)))
    # La*ua + Lb*ub = -(ex, ey)
    det = ua[0] * ub[1] - ua[1] * ub[0]
    La = (-ex * ub[1] + ey * ub[0]) / det
    Lb = (ua[0] * -ey - ua[1] * -ex) / det
    return La, Lb


def _smooth_keys(keys, s, L):
    """Cosine interpolation through (s, value) keys on a loop of length L."""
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


class Lap:
    def __init__(self):
        La, Lb = _solve()
        self.free = (La, Lb)
        dense, dcurv, dsecs = _walk([La, Lb])
        # arc length of dense points
        ds = [0.0]
        for i in range(1, len(dense)):
            ds.append(ds[-1] + math.dist(dense[i], dense[i - 1]))
        self.length = ds[-1]
        self.closure_error = math.dist(dense[0], dense[-1])
        n = int(round(self.length / SAMPLE))
        self.n = n
        self.step = self.length / n
        self.sections = [(name, ds[a], ds[b]) for name, a, b in dsecs]
        # resample uniformly
        xy, kap = [], []
        j = 0
        for i in range(n):
            s = i * self.step
            while j < len(ds) - 2 and ds[j + 1] < s:
                j += 1
            t = (s - ds[j]) / max(1e-9, ds[j + 1] - ds[j])
            xy.append((dense[j][0] + (dense[j + 1][0] - dense[j][0]) * t,
                       dense[j][1] + (dense[j + 1][1] - dense[j][1]) * t))
            kap.append(dcurv[j + 1])
        self.xy = xy
        self.s = [i * self.step for i in range(n)]
        # smooth curvature a little (for runoff and kerbs, not geometry)
        self.kappa = kap
        self.kappa_smooth = self._box(kap, 12)
        self.tangent = []
        for i in range(n):
            a = xy[(i - 1) % n]
            b = xy[(i + 1) % n]
            d = math.dist(a, b)
            self.tangent.append(((b[0] - a[0]) / d, (b[1] - a[1]) / d))
        self.left = [(-t[1], t[0]) for t in self.tangent]
        self._profiles()
        # s = 0 at the start line, 62% along the start straight: the grid of
        # twelve fits behind it on the straight.
        self._rotate(self.sec("Start straight", 0.62))

    def _rotate(self, s0):
        k = int(round(s0 / self.step))
        s0 = k * self.step
        self.line_offset = s0
        for name in ("xy", "kappa", "kappa_smooth", "tangent", "left", "h", "bank", "width",
                     "runoff_l", "runoff_r"):
            arr = getattr(self, name)
            setattr(self, name, arr[k:] + arr[:k])
        L = self.length
        self.sections = [(nm, (a - s0) % L, (b - s0) % L) for nm, a, b in self.sections]
        self.bridge = tuple((v - s0) % L for v in self.bridge)
        self.causeway = tuple((v - s0) % L for v in self.causeway)
        self.pit = tuple((v - s0) % L for v in self.pit)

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

    def _profiles(self):
        S, L = self.sec, self.length
        # Elevation (m above the lagoon).
        hk = [
            (0.0, 1.6),
            (S("Start straight", 0.85), 1.6),
            (S("Causeway entry", 0.5), 2.2),
            (S("Causeway bend", 0.55), 2.5),
            (S("Causeway", 0.5), 6.8),      # channel bridge hump
            (S("Causeway exit", 0.45), 2.6),
            (S("T2 Saltbowl", 0.15), 2.9),
            (S("T2 Saltbowl", 0.55), 5.2),  # up onto the island
            (S("Island run", 0.6), 4.6),
            (S("T3 Kink", 0.8), 3.0),
            (S("Pan Crest", 0.52), 10.5),   # crest
            (S("T4 Brine S", 0.3), 2.2),
            (S("T5 Brine S", 0.6), 1.4),
            (S("T6 Brine Hook", 0.5), 1.2),
            (S("Works run", 0.6), 1.5),
        ]
        bk = [  # bank in degrees, positive = right side low
            (0.0, 0.0),
            (S("T1 Gantry", 0.0), 0.0), (S("T1 Gantry", 0.5), 3.5), (S("Causeway entry", 0.6), 0.0),
            (S("Causeway exit", 0.5), 0.0),
            (S("T2 Saltbowl", 0.22), 9.0), (S("T2 Saltbowl", 0.8), 9.0), (S("Island run", 0.7), 0.0),
            (S("T3 Kink", 0.5), -2.5), (S("Pan Crest", 0.2), 0.0),
            (S("T4 Brine S", 0.5), 2.0), (S("Brine S link", 0.5), 0.0), (S("T5 Brine S", 0.5), -2.0),
            (S("Hook approach", 0.5), 0.0), (S("T6 Brine Hook", 0.5), 4.0), (S("Works run", 0.25), 0.0),
            (S("T7 Pipeline", 0.5), -2.0), (S("Start straight", 0.12), 0.0),
        ]
        wk = [
            (0.0, 16.0), (S("Start straight", 0.9), 16.0), (S("T1 Gantry", 0.5), 15.0),
            (S("Causeway", 0.1), 14.0), (S("Causeway exit", 0.5), 14.0), (S("T2 Saltbowl", 0.3), 15.0),
            (S("T2 Saltbowl", 0.9), 15.0), (S("Pan Crest", 0.3), 14.0), (S("T4 Brine S", 0.4), 13.0),
            (S("T5 Brine S", 0.8), 13.0), (S("T6 Brine Hook", 0.0), 14.5), (S("T6 Brine Hook", 1.0), 14.5),
            (S("Works run", 0.7), 14.0), (S("T7 Pipeline", 1.0), 15.0), (S("Start straight", 0.3), 16.0),
        ]
        self.h = [_smooth_keys(hk, s, L) for s in self.s]
        self.bank = [_smooth_keys(bk, s, L) for s in self.s]
        self.width = [_smooth_keys(wk, s, L) for s in self.s]
        # zones
        b0, b1 = S("Causeway bend", 0.85), S("Causeway exit", 0.15)
        self.bridge = (b0, b1)
        c0, c1 = S("Causeway entry", 0.3), S("Causeway exit", 0.6)
        self.causeway = (c0, c1)
        self.pit = (S("Start straight", 0.05), S("Start straight", 0.92))
        # run off each side (beyond the 1.2 m kerb or shoulder)
        self.runoff_l, self.runoff_r = [], []
        n = self.n
        # look ahead: the outside of a corner needs room on exit too
        ahead = 18
        for i in range(n):
            s = self.s[i]
            kmax_r = 0.0
            kmax_l = 0.0
            for k in range(-6, ahead):
                kk = self.kappa[(i + k) % n]
                if kk < 0:
                    kmax_l = max(kmax_l, -kk)  # right turn: outside is left
                else:
                    kmax_r = max(kmax_r, kk)
            base = 3.0
            if self._in(s, self.causeway):
                base = 2.0
            if self._in(s, self.bridge):
                base = 1.2
            if self._in(s, self.pit):
                base = 2.6
            out_l = base + min(12.0, 700.0 * kmax_l * kmax_l * 60 + 3.0 * (kmax_l > 0.004))
            out_r = base + min(12.0, 700.0 * kmax_r * kmax_r * 60 + 3.0 * (kmax_r > 0.004))
            self.runoff_l.append(out_l)
            self.runoff_r.append(out_r)
        self.runoff_l = self._box(self.runoff_l, 8)
        self.runoff_r = self._box(self.runoff_r, 8)
        # inside of tight corners: keep the wall offset well inside the radius
        for i in range(n):
            k = self.kappa_smooth[i]
            half = self.width[i] * 0.5 + 1.2
            if k > 1e-4:  # left turn, inside is left
                lim = 0.8 / k - half
                self.runoff_l[i] = max(1.0, min(self.runoff_l[i], lim))
            elif k < -1e-4:
                lim = 0.8 / -k - half
                self.runoff_r[i] = max(1.0, min(self.runoff_r[i], lim))

    def _in(self, s, span):
        a, b = span
        if b < a:
            return s >= a or s <= b
        return a <= s <= b

    def in_span(self, s, span):
        return self._in(s % self.length, span)

    def index(self, s):
        return int(round((s % self.length) / self.step)) % self.n

    def wall_offset(self, i, side):
        """Lateral distance from the centre line to the inner face of the wall."""
        r = self.runoff_l[i] if side > 0 else self.runoff_r[i]
        return self.width[i] * 0.5 + 1.2 + r

    def frame(self, i):
        """(x, y, h), tangent (tx, ty), left (lx, ly), bank (rad) at sample i."""
        return self.xy[i] + (self.h[i],), self.tangent[i], self.left[i], math.radians(self.bank[i])

    def point(self, i, lateral, lift=0.0):
        """Map point at sample i, lateral metres to the left, on the banked surface."""
        (x, y), (lx, ly) = self.xy[i], self.left[i]
        b = math.radians(self.bank[i])
        # positive bank lowers the right side (right side = negative lateral)
        z = self.h[i] + lateral * math.tan(b) + lift
        return (x + lx * lateral, y + ly * lateral, z)


if __name__ == "__main__":
    lap = Lap()
    print("length %.1f m, samples %d, step %.4f, closure %.4f, free straights %.1f %.1f" % (
        lap.length, lap.n, lap.step, lap.closure_error, lap.free[0], lap.free[1]))
    for nm, a, b in lap.sections:
        print("  %-16s %7.1f %7.1f  (%5.1f m)" % (nm, a, b, b - a))
