"""Saltline Causeway's hidden shortcuts (design: SHORTCUTS.md next to this file).

Two ways off the lap that only a player who looks for them finds:
  dyke_culvert   the old brine drain on the inside of T4: off the right of the
                 Pan Crest run out through a gap behind the Brine S hoarding,
                 down a concrete drain cut and under the dyke of the works'
                 concentrator pond in a box culvert, back onto the link of the
                 Brine S across a paved marshals' crossing of the T5 gravel.
                 Wheels and hover (no Updraft under its roof).
  salt_pans      across the old salt pans on the inside of T1: off the right
                 of the start straight just past the grandstand, down a
                 slipway onto the brine, over the pan dykes and the lagoon
                 shallows, up a slipway onto the causeway. Hover only (water).

Pure Python for the geometry and track.json (python3 shortcuts.py json, after
the shared import tool wrote track.json); setup() and build() run inside
Blender from build_saltline.py and add the floors, walls, the culvert, the
pans, lamps, signs and dressing. Map coordinates: x east, y north, z up.
Godot gets (x, z, -y).

Each shortcut leaves the lap at entry_s and rejoins it at exit_s with the
lap's own direction at both ends (a cubic from the lap's tangents), so a car
never meets a kink where it leaves or rejoins. Floors are analytic (the lap's
height where they meet it, a designed profile between), so the data needs no
Blender.
"""
import math
import os
import sys
import json

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import layout

DEFS = [
    {
        "id": "service_tunnel",
        "name": "Service Tunnel",
        "entry_s": 36.0, "exit_s": 292.0,
        "handles": (70.0, 60.0),
        "side": -1,                       # leaves and rejoins on the right of the road
        "width": 8.0,                     # carriageway, plus a 0.5 m gutter each side
        "drive_types": ["wheels", "hover"],
        "surface": "road",
        "covered": True,
        "ceiling": 5.7,                   # clear height over the floor (camera safe)
        "sag": 1.7,                       # the cutting runs this far below a straight grade
        "design_gain": [1.0, 2.5],
        # measured by tests/shortcut_test.gd (benchmark autopilot, gate to gate)
        "measured_gain": {"wheels": 1.94, "hover": 1.81},
        "frame_share": 0.078,
        "ai": {"min_difficulty": "pro", "take_rate": {"rookie": 0.0, "pro": 0.2, "legend": 0.6}},
        "hidden_by": "a gap in the right hand barrier just past the grandstand's end wall, across the road from "
                     "the racing line, which holds the left for T1; behind it the service road drops into a "
                     "cutting below the barrier line, and the spectator bank it runs under reads as scenery",
    },
    {
        "id": "salt_pans",
        "name": "Salt Pans",
        "entry_s": 740.0, "exit_s": 1360.0,
        "handles": (170.0, 170.0),
        "side": -1,
        "width": 6.5,
        "drive_types": ["hover"],
        "surface": "gravel",
        "covered": False,
        "design_gain": [1.0, 2.5],
        "measured_gain": {"hover": 1.19},
        "frame_share": 0.11,
        "ai": {"min_difficulty": "pro", "take_rate": {"rookie": 0.0, "pro": 0.2, "legend": 0.6}},
        "hidden_by": "a gap in the inside barrier where the causeway bends into the Saltbowl, as the road "
                     "banks away to the left; the old pans on the island lie below the barrier line, the "
                     "path between them is unmarked salt gravel and the white hover posts start once you are through",
    },
]
GUTTER = 0.5
WALL_T = 0.62
BRINE_Z = 2.0           # the island pans' brine level
LAGOON_Z = 0.0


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
        m = self.edge + 12.0
        self.bbox = (min(xs) - m, max(xs) + m, min(ys) - m, max(ys) + m)
        self.kappa = self._curvature()
        self.floor = [0.0] * n
        self.water = []          # [(u0, u1, level)] where the line runs on open water
        self.roof = None
        self.pans = []
        self.clear_in = max(self.first_clear(1), self.first_clear(-1))
        self.clear_out = min(self.first_clear(1, from_end=True), self.first_clear(-1, from_end=True))
        heights(self)
        if d.get("covered"):
            self.roof = roof_span(self)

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
        lo = self.ia - 40
        hi = self.ib + 40
        best, bi = 1e18, lo
        for k in range(lo, hi + 1):
            i = k % lap.n
            d2 = (lap.xy[i][0] - x) ** 2 + (lap.xy[i][1] - y) ** 2
            if d2 < best:
                best, bi = d2, i
        (cx, cy), (lx, ly) = lap.xy[bi], lap.left[bi]
        return bi, (x - cx) * lx + (y - cy) * ly

    def outside_main(self, x, y, extra=0.0):
        """True when a map point lies beyond the lap's barrier line on this
        shortcut's side."""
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

    def first_clear(self, lat_sign, extra=0.0, from_end=False):
        """u where the wall line on one side first lies beyond the lap's
        barrier (from the entry, or the last such u counted from the exit)."""
        ks = range(self.n - 1, -1, -1) if from_end else range(self.n)
        for k in ks:
            (x, y), (lx, ly) = self.xy[k], self.left[k]
            if self.outside_main(x + lx * lat_sign * self.edge, y + ly * lat_sign * self.edge, extra):
                return self.u[k]
        return None

    def wet(self, u):
        for a, b, lvl in self.water:
            if a <= u <= b:
                return lvl
        return None


def lap_z(lap, x, y, c):
    i, lat = c.main_lat(x, y)
    return lap.point(i, lat, 0.0)[2]


def barrier_gap(c, k, lat_sign):
    """Metres from the wall line on one side at sample k to the lap's barrier
    line (how wide a pan may stand there)."""
    (x, y), (lx, ly) = c.xy[k], c.left[k]
    best = 1e9
    for d in range(0, 80, 2):
        px, py = x + lx * lat_sign * (c.edge + d), y + ly * lat_sign * (c.edge + d)
        if not c.outside_main(px, py, 4.0):
            return d
    return best


def plan_pans(c):
    """The island's old evaporation pans along the line: rectangles on its
    own axis, the line through the middle of each, dykes between."""
    PAN_L, PITCH = 50.0, 58.0
    u = c.clear_in + 52.0
    while u + PAN_L * 0.5 < c.clear_out - 46.0:
        k = int(round(u / c.step))
        hw = 20.0
        for sgn in (1, -1):
            for kk in (max(0, k - 12), k, min(c.n - 1, k + 12)):
                hw = min(hw, barrier_gap(c, kk, sgn) + c.edge - 3.0)
        (x, y), t = c.xy[k], c.tangent[k]
        if hw >= 10.0:
            c.pans.append((x, y, PAN_L * 0.5, hw, t, u))
        u += PITCH


def heights(c):
    """Floor height along the line, designed per shortcut, smoothed so there
    is never a step: the lap's own surface where it leaves and rejoins.
      service_tunnel: a straight grade from the start straight to the
        causeway, sagging into a cutting in the middle (sag metres below the
        grade), so the tunnel's roof sits low under the spectator bank.
      salt_pans: down off the Saltbowl's banking onto the dykes of the old
        island pans, across the brine of each pan, up onto the Island run."""
    n = c.n
    lap = c.lap
    z0 = lap_z(lap, *c.xy[0], c)
    z1 = lap_z(lap, *c.xy[-1], c)
    L = c.length
    raw = []
    if c.id == "service_tunnel":
        # the cutting sags only where both walls stand clear of the lap's
        # barrier line: where it still runs beside the lap it keeps its level
        a, b = c.clear_in + 2.0, c.clear_out - 2.0
        for k in range(n):
            t = c.u[k] / L
            grade = z0 + (z1 - z0) * smoothstep(0.0, 1.0, t)
            tt = min(1.0, max(0.0, (c.u[k] - a) / (b - a)))
            raw.append(grade - c.d["sag"] * math.sin(math.pi * tt) ** 2)
    else:
        plan_pans(c)
        dyke = BRINE_Z + 0.4
        for k in range(n):
            u = c.u[k]
            # the dyke level in the middle, eased to the lap over 40 m at each end
            w = smoothstep(c.clear_in - 10.0, c.clear_in + 30.0, u) * (1.0 - smoothstep(c.clear_out - 30.0, c.clear_out + 10.0, u))
            z = (z0 + (z1 - z0) * u / L) * (1 - w) + dyke * w
            for (_x, _y, hl, _hw, _t, uc) in c.pans:
                ww = smoothstep(uc - hl - 2.0, uc - hl + 8.0, u) * (1.0 - smoothstep(uc + hl - 8.0, uc + hl + 2.0, u))
                z = z * (1 - ww) + (BRINE_Z + 0.03) * ww
            raw.append(z)
    # the lap's own (banked) surface where the line still runs over it, up to
    # where both walls stand clear of its barrier line
    for k in range(n):
        u = c.u[k]
        w = smoothstep(c.clear_in - 8.0, c.clear_in + 12.0, u) * (1.0 - smoothstep(c.clear_out - 12.0, c.clear_out + 8.0, u))
        x, y = c.xy[k]
        raw[k] = lap_z(lap, x, y, c) * (1 - w) + raw[k] * w
    for _ in range(10):
        raw = [raw[0]] + [(raw[k - 1] + 2 * raw[k] + raw[k + 1]) / 4.0 for k in range(1, n - 1)] + [raw[-1]]
    # on the brine: the water level exactly, where the line runs over a pan
    for (_x, _y, hl, _hw, _t, uc) in c.pans:
        a, b = uc - hl + 4.0, uc + hl - 4.0
        ks = [k for k in range(n) if a <= c.u[k] <= b and raw[k] < BRINE_Z + 0.03 + 0.04]
        for k in ks:
            raw[k] = BRINE_Z + 0.03
        c.water.append((c.u[ks[0]], c.u[ks[-1]], BRINE_Z))
    c.floor = raw
    return raw


def roof_span(c):
    """The culvert: under the dyke, the stretch where the floor runs deepest
    (the dyke crest stands over the middle of the drain cut)."""
    lo = min(range(c.n), key=lambda k: c.floor[k])
    um = c.u[lo]
    return (max(c.clear_in + 14.0, um - 22.0), min(c.clear_out - 14.0, um + 22.0))


def make(lap=None):
    lap = lap or layout.Lap()
    return [Cut(d, lap) for d in DEFS]


def openings(c):
    """Lap samples on the shortcut's side whose barrier the shortcut passes
    through: [(i0, i1)] at the entry and the exit (inclusive)."""
    lap = c.lap
    side = c.side
    hits = []
    for k in range(c.ia - 6, c.ib + 7):
        i = k % lap.n
        wo = lap.wall_offset(i, side)
        bx, by, _z = lap.point(i, side * (wo + WALL_T * 0.5), 0.0)
        pr = c.project(bx, by)
        if pr is None:
            continue
        u, lat = pr
        # the barrier stands back a car's width from each wall line at the gap
        if 0.0 < u < c.length and abs(lat) <= c.edge + 1.6:
            hits.append(i)
    spans = []
    for i in hits:
        if spans and (i - spans[-1][1]) % lap.n <= 1:
            spans[-1][1] = i
        else:
            spans.append([i, i])
    return [tuple(s) for s in spans]


def speed_profile(c, lat_accel=17.5, brake=12.0, accel=7.0, top=60.0, v_in=None, v_out=None, wet_grip=1.0):
    """What a clean run carries along the line (m/s): grip in the bends,
    braking before, acceleration after (the Track API's constants)."""
    n = c.n
    sp = []
    for k in range(n):
        g = lat_accel * (wet_grip if c.wet(c.u[k]) is not None else 1.0)
        kk = abs(c.kappa[k])
        sp.append(top if kk < 1e-4 else min(top, math.sqrt(g / kk)))
    if v_in is not None:
        sp[0] = min(sp[0], v_in)
    if v_out is not None:
        sp[-1] = min(sp[-1], v_out)
    for _ in range(2):
        for i in range(n - 2, -1, -1):
            sp[i] = min(sp[i], math.sqrt(sp[i + 1] ** 2 + 2 * brake * c.step))
        for i in range(1, n):
            sp[i] = min(sp[i], math.sqrt(sp[i - 1] ** 2 + 2 * accel * c.step))
    return sp


def respawns(c):
    """Three put back poses inside: [x, y, z, yaw] in Godot terms (yaw about
    +Y, 0 = facing -Z), on dry floor (hover cars float on the water too, but
    the race puts a car back on solid ground)."""
    out = []
    for f in (0.2, 0.5, 0.8):
        u = c.clear_in + 4.0 + (c.clear_out - c.clear_in - 8.0) * f
        k = int(round(u / c.step))
        x, y = c.xy[k]
        t = c.tangent[k]
        fx, fz = t[0], -t[1]
        yaw = math.degrees(math.atan2(-fx, -fz))
        out.append([round(x, 3), round(c.floor[k] + 0.05, 3), round(-y, 3), round(yaw, 2)])
    return out


# ==========================================================================
# track.json: python3 shortcuts.py json (after import_track.gd)
# ==========================================================================
def write_json():
    G = os.path.abspath(os.path.join(HERE, "..", "..", "..", "games", "unleashed", "tracks", "saltline"))
    path = os.path.join(G, "track.json")
    d = json.load(open(path))
    lap = layout.Lap()
    cuts = make(lap)
    cl = d["centre"]
    N = len(cl)
    step = d["length_m"] / N

    def lap_s(x, z):
        k = min(range(N), key=lambda k: (cl[k][0] - x) ** 2 + (cl[k][2] - z) ** 2)
        # a hair past the sample, so int(s / step) names it
        return round(k * step + 0.01, 2)

    out = []
    for c in cuts:
        sd = c.d
        s_in = lap_s(c.xy[0][0], -c.xy[0][1])
        s_out = lap_s(c.xy[-1][0], -c.xy[-1][1])
        v_in = d["speed_kmh"][int(s_in / step) % N] / 3.6
        v_out = d["speed_kmh"][int(s_out / step) % N] / 3.6
        wheels = speed_profile(c, v_in=v_in, v_out=v_out)
        # hover on the pans' salt gravel holds 0.9 of its road grip, 0.8 on the brine
        hg = 0.9 if sd["surface"] == "gravel" else 1.0
        hover = speed_profile(c, lat_accel=17.5 * 0.77 * hg, brake=12.0 * 0.8333 * hg, v_in=v_in, v_out=v_out, wet_grip=0.8 / 0.9)
        if c.id == "salt_pans":
            # off the Saltbowl's banking onto the flat gravel a hover car has
            # lost its bank: computer drivers lift to 105 km/h for the gap,
            # then build speed again (the skill a human needs here too)
            cap = 105.0 / 3.6
            for k in range(c.n):
                if 24.0 <= c.u[k] <= c.clear_in + 24.0:
                    hover[k] = min(hover[k], cap)
            for _ in range(2):
                for i in range(c.n - 2, -1, -1):
                    hover[i] = min(hover[i], math.sqrt(hover[i + 1] ** 2 + 2 * 10.0 * c.step))
                for i in range(1, c.n):
                    hover[i] = min(hover[i], math.sqrt(hover[i - 1] ** 2 + 2 * 6.0 * c.step))
        w = sd["width"]
        proj = []
        for (x, y) in c.xy:
            z = -y
            k = min(range(N), key=lambda k: (cl[k][0] - x) ** 2 + (cl[k][2] - z) ** 2)
            best = None
            for kk in (k - 1, k):
                a0, a1 = cl[kk % N], cl[(kk + 1) % N]
                dx, dz = a1[0] - a0[0], a1[2] - a0[2]
                ll = dx * dx + dz * dz
                t = max(0.0, min(1.0, ((x - a0[0]) * dx + (z - a0[2]) * dz) / max(ll, 1e-9)))
                px, pz = a0[0] + dx * t, a0[2] + dz * t
                d2 = (x - px) ** 2 + (z - pz) ** 2
                if best is None or d2 < best[0]:
                    best = (d2, (kk + t) * step, a0[3])
            proj.append((best[1], best[0] ** 0.5 - best[2] * 0.5))
        n = c.n
        k_in = next(k for k in range(n) if proj[k][1] > 1.0)
        k_out = next(k for k in range(n - 1, -1, -1) if proj[k][1] > 1.0)
        L = d["length_m"]
        lap_s_list = []
        for k in range(n):
            if k <= k_in or k >= k_out:
                v = proj[k][0]
            else:
                a0, a1 = proj[k_in][0], proj[k_out][0]
                if a1 < a0:
                    a1 += L
                f = (k - k_in) / float(k_out - k_in)
                v = a0 + (a1 - a0) * f
            lap_s_list.append(v)
        # unwrap across the start line, then keep it growing
        for k in range(1, n):
            while lap_s_list[k] < lap_s_list[k - 1] - L * 0.5:
                lap_s_list[k] += L
            lap_s_list[k] = max(lap_s_list[k], lap_s_list[k - 1] + 0.05)
        lap_s_list = [round(v, 2) for v in lap_s_list]
        spans = openings(c)
        rec = {
            "id": c.id, "name": sd["name"],
            "entry_s": s_in, "exit_s": s_out,
            "side": "left" if sd["side"] > 0 else "right",
            "length_m": round(c.length, 2), "width_m": w,
            "centre": [[round(p[0], 3), round(z, 3), round(-p[1], 3), w] for p, z in zip(c.xy, c.floor)],
            "lap_s": lap_s_list,
            "replaces_checkpoints": [cp for cp in d["checkpoints"] if s_in < cp < s_out],
            "drive_types": sd["drive_types"],
            "surface": sd["surface"] + "_",
            "hidden": True,
            "hidden_by": sd["hidden_by"],
            "openings": [[round(lap.s[a], 2), round(lap.s[e], 2)] for a, e in spans],
            "low_roofs": [[round(c.roof[0], 2), round(c.roof[1], 2)]] if c.roof else [],
            "ceiling_m": sd.get("ceiling", 0.0),
            "water": [[round(a, 2), round(b, 2)] for a, b, _l in c.water],
            "pans": [[round(p[0], 2), round(-p[1], 2), p[2], round(p[3], 2)] for p in c.pans],
            "speed_kmh": [round(v * 3.6, 1) for v in wheels],
            "hover_speed_kmh": [round(v * 3.6, 1) for v in hover],
            "respawns": respawns(c),
            "time_gain_s": sd.get("measured_gain", {}),
            "hidden_frame_share": sd.get("frame_share", 0.0),
            "design_gain_s": sd["design_gain"],
            "ai": sd["ai"],
            "map_found_key": "shortcuts_found/saltline/" + c.id,
            "lamps": [[round(l[0], 2), round(l[2], 2), round(-l[1], 2)] for l in lamps(c)],
        }
        out.append(rec)
    d["shortcuts"] = out
    json.dump(d, open(path, "w"))
    print("shortcuts.py: track.json %d shortcuts (%s)" % (len(out), ", ".join(
        "%s s %.0f to %.0f, %.0f m, open %s, roof %s, water %s" % (r["id"], r["entry_s"], r["exit_s"], r["length_m"],
                                                                  r["openings"], r["low_roofs"], r["water"]) for r in out)))


def lamps(c):
    """Lamps inside the culvert (map xyz under the ceiling): the desktop
    scene lights them (dressing/cut_lights.gd); the fittings glow on every tier."""
    if not c.roof:
        return []
    out = []
    u = c.roof[0] + 7.0
    while u < c.roof[1] - 3.0:
        k, f, (x, y), z = c.at_u(u)
        out.append((x, y, z + c.d["ceiling"] - 0.5))
        u += 9.0
    return out


# ==========================================================================
# Inside Blender (build_saltline.py): setup before the place, the keep out
# test the place's makers ask, and the geometry after it
# ==========================================================================
B = None
CUTS = []
OPEN = {}          # (main sample, side) -> shortcut id: the barrier is open there


def setup(b):
    """Lines, floors and barrier openings, before anything is built."""
    global B, CUTS
    B = b
    CUTS = make(b.LAP)
    OPEN.clear()
    for c in CUTS:
        c.spans = openings(c)
        for i0, i1 in c.spans:
            k = i0
            while True:
                OPEN[(k, c.side)] = c.id
                if k == i1:
                    break
                k = (k + 1) % b.N
    print("shortcuts: %s" % ", ".join("%s %.0f m (open %s, roof %s, water %s)" % (
        c.id, c.length, [(round(b.LAP.s[a]), round(b.LAP.s[e])) for a, e in c.spans], c.roof,
        [(round(a), round(e)) for a, e, _l in c.water]) for c in CUTS))


def is_open(i, side):
    return B is not None and (i % B.N, side) in OPEN


def keep_out(x, y, z=None, margin=0.3, above=9.0):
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
            if z < f - 0.6 or z > f + above:
                continue
        return True
    for c in CUTS:
        for (cx, cy, rx, ry, ax, _u) in c.pans:
            if _in_rect(x, y, cx, cy, rx + margin, ry + margin, ax):
                return True
    return False


def near_cut(x, y, reach):
    """Is a map point within reach of any shortcut's walls (beyond the lap's barrier)?"""
    for c in CUTS:
        r = c.inside(x, y, reach)
        if r is not None and c.outside_main(x, y, -0.5):
            return True
    for c in CUTS:
        for (cx, cy, rx, ry, ax, _u) in c.pans:
            if _in_rect(x, y, cx, cy, rx + reach, ry + reach, ax):
                return True
    return False


def _in_rect(x, y, cx, cy, rx, ry, ax):
    dx, dy = x - cx, y - cy
    a = dx * ax[0] + dy * ax[1]
    b = -dx * ax[1] + dy * ax[0]
    return abs(a) <= rx and abs(b) <= ry


def ground_cap(x, y):
    """The highest the terrain may stand at (x, y): under a shortcut's floor
    (and its pan); None elsewhere."""
    best = None
    for c in CUTS:
        r = c.inside(x, y, 3.0)
        if r is None:
            continue
        u, lat = r
        if not c.outside_main(x, y, -2.0):
            continue
        cap = c.floor_at(u) - 0.5
        best = cap if best is None else min(best, cap)
    for c in CUTS:
        for (cx, cy, rx, ry, ax, _u) in c.pans:
            if _in_rect(x, y, cx, cy, rx + 4.0, ry + 4.0, ax):
                cap = BRINE_Z - 0.6
                best = cap if best is None else min(best, cap)
    return best


# --------------------------------------------------------------------------
# geometry (inside Blender): b is build_saltline
# --------------------------------------------------------------------------
ZONE_BARE = 0.5 / 8.0        # wall.gdshader paint zone 0 (bare concrete)
ZONE_TOP = 3.5 / 8.0         # unpainted top and back
DARK_MOUTH = 10.0            # metres of unlit bore inside each portal


def _mb(c, part, mat, smooth=False, bake=True):
    return B.mb("sc_%s_%s" % (c.id, part), mat, bake, smooth)


def convex_object(name, pts):
    """A collision piece: the convex hull of pts, its own object (Godot makes a
    ConvexPolygonShape3D of each -convcolonly mesh)."""
    import bpy, bmesh
    bm = bmesh.new()
    vs = [bm.verts.new(p) for p in pts]
    bmesh.ops.convex_hull(bm, input=vs)
    for v in [v for v in bm.verts if not v.link_faces]:
        bm.verts.remove(v)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    return o


COLLIDERS = []      # (name, points): made after the scene's own objects


def _collider(name, pts):
    COLLIDERS.append((name, pts))


def _frame(x, y, z, t):
    return B.world_frame(x, y, z, math.atan2(t[1], t[0]))


def _clip_row(c, k, lats, into=0.0):
    """The row of cross section points at sample k: each [lat, x, y, keep];
    points inside the lap's barrier line (less into metres) move out to it."""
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


def _surface_z(c, k, x, y):
    """Floor height at a point: the lap's own (banked) surface at its barrier
    line, the shortcut's floor 6 m beyond it."""
    i, ml = c.main_lat(x, y)
    wo = B.LAP.wall_offset(i, c.side)
    out = ml * c.side - wo
    mz = B.LAP.point(i, ml, 0.0)[2]
    w = smoothstep(0.0, 6.0, out)
    return mz * (1.0 - w) + c.floor[k] * w


def _covered(c, u):
    return c.roof is not None and c.roof[0] - 0.01 <= u <= c.roof[1] + 0.01


def _wall_pt(c, u, lat):
    kk, f, (x, y), fl = c.at_u(u)
    lx, ly = c.left[kk]
    return (x + lx * lat, y + ly * lat), fl, (lx, ly)


def terrain_at(x, y):
    """The place's terrain surface as its grid draws it (bilinear between the
    grid's nodes), so an apron meets the terrain it replaces without a crack."""
    res, x0, y0 = B.TERRAIN_GRID
    fx, fy = (x - x0) / res, (y - y0) / res
    ix, iy = math.floor(fx), math.floor(fy)
    tx, ty = fx - ix, fy - iy
    h = B.terrain_node_h
    a = h(x0 + ix * res, y0 + iy * res)
    b_ = h(x0 + (ix + 1) * res, y0 + iy * res)
    c_ = h(x0 + ix * res, y0 + (iy + 1) * res)
    d = h(x0 + (ix + 1) * res, y0 + (iy + 1) * res)
    return (a * (1 - tx) + b_ * tx) * (1 - ty) + (c_ * (1 - tx) + d * tx) * ty


def wall_top(c, u, lat_sign):
    """Height of a wall's top above the floor: a barrier in the open, a
    retaining wall with a 0.9 m parapet where the floor runs below the
    ground, the ceiling under the roof."""
    (x, y), fl, (lx, ly) = _wall_pt(c, u, lat_sign * (c.edge + WALL_T + 1.5))
    if _covered(c, u):
        return c.d["ceiling"]
    g = terrain_at(x, y) + (0.9 if c.id == "service_tunnel" else 0.25) - fl
    low = 0.6 if c.id == "service_tunnel" else 0.45
    return max(low, g)


def _wall_runs(c, lat_sign):
    """Runs of u where the wall line on one side lies beyond the lap's
    barrier line (ends found exactly); without the stretches over open water."""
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
        for which, (lo, hi) in (("a", (c.u[k - 1], c.u[k]) if k > 0 else None), ("b", (c.u[j], c.u[j + 1]) if j < c.n - 1 else None)):
            if (lo, hi) == (None, None) or lo is None:
                continue
        if k > 0:
            lo, hi = c.u[k - 1], c.u[k]
            for _ in range(16):
                mid = (lo + hi) * 0.5
                (p, _f, _l) = _wall_pt(c, mid, lat)
                if c.outside_main(p[0], p[1], 0.0):
                    hi = mid
                else:
                    lo = mid
            u0 = hi
        if j < c.n - 1:
            lo, hi = c.u[j], c.u[j + 1]
            for _ in range(16):
                mid = (lo + hi) * 0.5
                (p, _f, _l) = _wall_pt(c, mid, lat)
                if c.outside_main(p[0], p[1], 0.0):
                    lo = mid
                else:
                    hi = mid
            u1 = lo
        runs.append((u0, u1))
        k = j + 1
    if not c.water:
        return runs
    out = []
    for a, b_ in runs:
        pieces = [(a, b_)]
        for w0, w1, _l in c.water:
            nxt = []
            for p0, p1 in pieces:
                if p1 <= w0 or p0 >= w1:
                    nxt.append((p0, p1))
                    continue
                if p0 < w0:
                    nxt.append((p0, w0))
                if p1 > w1:
                    nxt.append((w1, p1))
            pieces = nxt
        out.extend(p for p in pieces if p[1] - p[0] > 1.0)
    return out


def build_floor(c):
    """The driving surface: a worn concrete service road (the tunnel) or a
    salt gravel path on the dykes (the pans); rows clipped at the lap's
    barrier line, where it meets the lap's own surface without a step.
    Collision: one convex slab per 2 m (the scene's own collision stays as it
    was)."""
    hi = B.HI
    hw, e = c.hw, c.edge
    lats = [-e, -hw, -hw / 2, 0.0, hw / 2, hw, e] if hi else [-e, -hw, 0.0, hw, e]
    gravel = c.d["surface"] == "gravel"
    if gravel:
        vis = _mb(c, "path", "gravel_trap", smooth=True)
    else:
        vis = _mb(c, "floor", "props")
        vis.use_flags = True
    rows = [_clip_row(c, k, lats) for k in range(c.n)]
    rows_c = [_clip_row(c, k, [-e + e * f / 2.0 for f in range(5)], 0.4) for k in range(c.n)]
    sw = palette_uv("asphalt_old")
    gutter_sw = palette_uv("concrete_dark")
    for k in range(c.n - 1):
        r0, r1 = rows[k], rows[k + 1]
        if r0 is None or r1 is None:
            continue
        uk = c.u[k]
        if c.wet((uk + c.u[k + 1]) * 0.5) is not None and c.wet(uk) is not None and c.wet(c.u[k + 1]) is not None:
            continue          # over open brine: the pan's surface takes over
        for m in range(len(r0) - 1):
            a0, b0, a1, b1 = r0[m], r0[m + 1], r1[m], r1[m + 1]
            if abs(a0[0] - b0[0]) < 0.02 and abs(a1[0] - b1[0]) < 0.02:
                continue
            P = lambda kk, r: (r[1], r[2], _surface_z(c, kk, r[1], r[2]))
            q = [P(k, a0), P(k + 1, a1), P(k + 1, b1), P(k, b0)]
            if gravel:
                _pf(vis, q, [(p[0], p[1]) for p in q], (0, 0, 1))
            else:
                gut = abs(a0[0]) > hw - 0.01 and abs(b0[0]) > hw - 0.01
                _pf(vis, q, [gutter_sw if gut else sw] * 4, (0, 0, 1), 0.0)
    # collision slabs
    surf = "gravel" if gravel else "road"
    for k in range(c.n - 1):
        r0, r1 = rows_c[k], rows_c[k + 1]
        if r0 is None or r1 is None:
            continue
        # one slab per quarter of the width, so a banked or blended floor is followed closely
        # neighbouring slabs overlap by 0.15 m each way: a ray (or a hover
        # car's ground probe) along a shared face never falls through
        tk = c.tangent[k]
        for m in range(len(r0) - 1):
            pts = []
            for kk, r, along in ((k, r0, -0.15), (k + 1, r1, 0.15)):
                lk = c.left[kk]
                for q, out in ((r[m], -0.15), (r[m + 1], 0.15)):
                    x = q[1] + tk[0] * along + lk[0] * out
                    y = q[2] + tk[1] * along + lk[1] * out
                    z = _surface_z(c, kk, q[1], q[2])
                    pts.append((x, y, z))
                    pts.append((x, y, z - 0.6))
            if max(abs(pts[0][0] - pts[2][0]), abs(pts[0][1] - pts[2][1]), abs(pts[4][0] - pts[6][0]), abs(pts[4][1] - pts[6][1])) < 0.05:
                continue
            _collider("%s_sc_%s_%03d_%d-convcolonly" % (surf, c.id, k, m), pts)


def palette_uv(name):
    import palette
    return palette.uv(name)


def build_walls(c, count):
    """Concrete walls on both sides (retaining walls in the cutting), their
    tops and backs; collision: box pieces along straight stretches."""
    wb = _mb(c, "wall", "wall_concrete")
    wb.use_flags = True
    for lat_sign in (1, -1):
        lat = lat_sign * c.edge
        for u0, u1 in _wall_runs(c, lat_sign):
            us = [u0] + [u for u in c.u if u0 + 0.3 < u < u1 - 0.3] + [u1]
            for a, b_ in zip(us[:-1], us[1:]):
                (pa, za, la), (pb, zb, lb) = _wall_pt(c, a, lat), _wall_pt(c, b_, lat)
                ta, tb = wall_top(c, a, lat_sign), wall_top(c, b_, lat_sign)
                cov = _covered(c, (a + b_) * 0.5)
                P = lambda p, l, d, z: (p[0] + l[0] * lat_sign * d, p[1] + l[1] * lat_sign * d, z)
                face = [P(pa, la, 0, za - 0.3), P(pb, lb, 0, zb - 0.3), P(pb, lb, 0, zb + tb), P(pa, la, 0, za + ta)]
                inward = (-la[0] * lat_sign, -la[1] * lat_sign, 0.0)
                _pf(wb, face, [(a, -0.3), (b_, -0.3), (b_, tb), (a, ta)], inward, ZONE_BARE)
                if not cov:
                    top = [P(pa, la, 0, za + ta), P(pb, lb, 0, zb + tb), P(pb, lb, WALL_T, zb + tb), P(pa, la, WALL_T, za + ta)]
                    _pf(wb, top, [(a, ta), (b_, tb), (b_, tb + WALL_T), (a, ta + WALL_T)], (0, 0, 1), ZONE_TOP)
                    back_lo_a = min(za - 1.0, terrain_at(*P(pa, la, WALL_T + 0.3, 0)[:2]) - 0.6)
                    back_lo_b = min(zb - 1.0, terrain_at(*P(pb, lb, WALL_T + 0.3, 0)[:2]) - 0.6)
                    back = [P(pa, la, WALL_T, za + ta), P(pb, lb, WALL_T, zb + tb), P(pb, lb, WALL_T, back_lo_b), P(pa, la, WALL_T, back_lo_a)]
                    _pf(wb, back, [(a, ta), (b_, tb), (b_, back_lo_b - zb), (a, back_lo_a - za)], (-inward[0], -inward[1], 0.0), ZONE_TOP)
            # end caps where a wall starts or stops in the open
            for ue in (u0, u1):
                if _covered(c, ue):
                    continue
                (p, z, l) = _wall_pt(c, ue, lat)
                t = wall_top(c, ue, lat_sign)
                q = [(p[0], p[1], z - 0.3), (p[0] + l[0] * lat_sign * WALL_T, p[1] + l[1] * lat_sign * WALL_T, z - 0.3),
                     (p[0] + l[0] * lat_sign * WALL_T, p[1] + l[1] * lat_sign * WALL_T, z + t), (p[0], p[1], z + t)]
                kk = c.at_u(ue)[0]
                tg = c.tangent[kk]
                n_want = (-tg[0], -tg[1], 0.0) if ue == u0 else (tg[0], tg[1], 0.0)
                _pf(wb, q, [(0, -0.3), (0.62, -0.3), (0.62, t), (0, t)], n_want, ZONE_TOP)
            # collision: box pieces along straight stretches (at most 12 m)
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
                        if abs((pm[0] - pa[0]) * dy - (pm[1] - pa[1]) * dx) / dl > 0.015:
                            straight = False
                            break
                    if not straight:
                        break
                    ue = nxt
                pts = []
                (pa, za, la) = _wall_pt(c, u, lat)
                (pb, zb, lb) = _wall_pt(c, ue, lat)
                # one frame for both ends so the piece is a true box (8 corners)
                dx, dy = pb[0] - pa[0], pb[1] - pa[1]
                dl = math.hypot(dx, dy) or 1.0
                nx, ny = -dy / dl * lat_sign, dx / dl * lat_sign      # outwards
                zlo = min(za, zb) - 1.5
                zhi = max(za + max(4.2, wall_top(c, u, lat_sign) + 0.3), zb + max(4.2, wall_top(c, ue, lat_sign) + 0.3))
                for (px, py) in (pa, pb):
                    for d in (-0.02, WALL_T + 0.6):
                        for zz in (zlo, zhi):
                            pts.append((px + nx * d, py + ny * d, zz))
                _collider("wall_sc_%s_%03d-convcolonly" % (c.id, count[0]), pts)
                count[0] += 1
                u = ue


def _pf(bld, q, uvs, n_want, flag=None):
    """Adds the polygon q with its winding turned so its normal points along
    n_want (Blender: counter clockwise seen from the front)."""
    ax, ay, az = q[1][0] - q[0][0], q[1][1] - q[0][1], q[1][2] - q[0][2]
    bx, by, bz = q[2][0] - q[0][0], q[2][1] - q[0][1], q[2][2] - q[0][2]
    n = (ay * bz - az * by, az * bx - ax * bz, ax * by - ay * bx)
    if len(q) > 3 and abs(n[0]) + abs(n[1]) + abs(n[2]) < 1e-9:
        cx, cy, cz = q[3][0] - q[0][0], q[3][1] - q[0][1], q[3][2] - q[0][2]
        n = (ay * cz - az * cy, az * cx - ax * cz, ax * cy - ay * cx)
    if n[0] * n_want[0] + n[1] * n_want[1] + n[2] * n_want[2] < 0:
        q, uvs = list(q)[::-1], list(uvs)[::-1]
    if flag is not None:
        bld.flag = flag
        bld.use_flags = True
    bld.poly(q, uvs, False)


# --------------------------------------------------------------------------
# the service tunnel: box culvert under the T1 spectator bank
# --------------------------------------------------------------------------
def roof_top(c, u):
    return c.floor_at(u) + c.d["ceiling"] + 0.7


def bank_h(c, x, y):
    """Height of the spectator bank over the tunnel at (x, y), or None off it:
    a flat crest over the roof slab, 1 in 1.8 slopes down to the ground."""
    if not c.roof:
        return None
    pr = c.project(x, y)
    if pr is None:
        return None
    u, lat = pr
    r0, r1 = c.roof
    du = max(0.0, r0 - u, u - r1)
    dl = max(0.0, abs(lat) - (c.edge + WALL_T + 2.0))
    d = math.hypot(du * 1.4, dl)
    crest = roof_top(c, min(r1, max(r0, u))) + 0.45
    return crest - d / 1.8


def build_tunnel(c):
    """The covered stretch: ceiling, roof slab, portal headwalls and wing
    walls, sodium lamps every 4.5 m (phones every 9 m) past a dark mouth,
    a cable tray and conduits, a drainage channel, EXIT and chevron signs."""
    b = B
    u0, u1 = c.roof
    wb = _mb(c, "wall", "wall_concrete")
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
        # ceiling with a haunch into each wall
        for (l0, h0), (l1, h1) in (((-e, H - 0.45), (-e + 0.45, H)), ((-e + 0.45, H), (e - 0.45, H)), ((e - 0.45, H), (e, H - 0.45))):
            q = [P(pa, la, l0, za + h0), P(pb, lb, l0, zb + h0), P(pb, lb, l1, zb + h1), P(pa, la, l1, za + h1)]
            _pf(wb, q, [(a, l0), (b_, l0), (b_, l1), (a, l1)], (0, 0, -1), ZONE_BARE)
        # roof slab edges (seen from the bank's portal faces only): top under the bank
        q = [P(pa, la, -o - 0.3, za + H + 0.7), P(pb, lb, -o - 0.3, zb + H + 0.7), P(pb, lb, o + 0.3, zb + H + 0.7), P(pa, la, o + 0.3, za + H + 0.7)]
        _pf(wb, q, [(a, -o), (b_, -o), (b_, o), (a, o)], (0, 0, 1), ZONE_TOP)
    # portals: headwall from the floor to the bank crest, across the cutting and its walls, both ends
    for ue, look in ((u0, -1), (u1, 1)):
        kk = c.at_u(ue)[0]
        (p, z, l) = _wall_pt(c, ue, 0.0)
        tg = c.tangent[kk]
        M = _frame(p[0], p[1], z, tg)
        crest = roof_top(c, ue) + 0.45 - z
        wide = o + 4.5
        # the headwall: its face towards the open cutting, above the opening and each side of it
        x0, x1 = (-0.45, 0.0) if look < 0 else (0.0, 0.45)
        pw = wb_box(c)
        for (y0, y1, z0, z1) in ((-wide, wide, H, crest + 0.25), (-wide, -o, -0.4, H), (o, wide, -0.4, H)):
            b.box(pw, M, x0, x1, y0, y1, z0, z1, "concrete")
        # a coping on top and a darker lintel band (soot and salt) over the opening
        b.box(pw, M, x0 - 0.12, x1 + 0.12, -wide - 0.1, wide + 0.1, crest + 0.25, crest + 0.45, "concrete_dark")
        lx0, lx1 = (x0 - 0.06, x0 + 0.01) if look < 0 else (x1 - 0.01, x1 + 0.06)
        b.box(pr, M, lx0, lx1, -e - 0.2, e + 0.2, H - 0.05, H + 0.5, "concrete_dark")
        # wing walls: out from the portal along the cutting, stepping down with the bank
        for side in (1, -1):
            for kstep in range(5):
                d0, d1 = kstep * 2.5, kstep * 2.5 + 2.5
                h_top = crest - (kstep + 1.0) * 2.5 * 1.4 / 1.8
                if h_top < 1.2:
                    break
                xa, xb = (-d1, -d0) if look < 0 else (d0, d1)
                ya, yb = (o, o + 0.5) if side > 0 else (-o - 0.5, -o)
                b.box(pw, M, xa, xb, ya, yb, -0.4, h_top, "concrete")
                b.box(pw, M, xa, xb, ya - 0.06, yb + 0.06, h_top, h_top + 0.15, "concrete_dark")
        # KEEP CLEAR over the mouth
        tile = b.tile_rect(b.TILE["KEEP CLEAR"])
        R = M @ _rotz(-math.pi / 2)
        b.sign_quad(sg, R, -1.5, 1.5, H + 0.65, H + 1.45, (x0 - 0.02) if look < 0 else (x1 + 0.02), tile, flip=(look < 0))
    # lamps: sodium fittings on the ceiling, sparse in the dark mouth
    step = 4.5 if B.HI else 9.0
    u = u0 + 2.0
    n = 0
    while u < u1 - 1.0:
        dark = u < u0 + DARK_MOUTH or u > u1 - DARK_MOUTH
        if not dark or n % 3 == 0:
            kk = c.at_u(u)[0]
            (p, z, l) = _wall_pt(c, u, 0.0)
            M = _frame(p[0], p[1], z + H, c.tangent[kk])
            for side in (1, -1):
                yc = side * (e - 1.2)
                b.box(pr, M, -0.65, 0.65, yc - 0.16, yc + 0.16, -0.16, -0.02, "steel_dark")
                if not dark:
                    b.box(pr, M, -0.55, 0.55, yc - 0.11, yc + 0.11, -0.19, -0.16, "lamp_warm")
                else:
                    b.box(pr, M, -0.55, 0.55, yc - 0.11, yc + 0.11, -0.19, -0.16, "glass_warm")
        u += step
        n += 1
    # cable tray along the left wall and conduits along the right, full length
    for side, z_, kind in ((1, H - 1.0, "galvanised"), (-1, H - 0.8, "pipe_cream"), (-1, H - 1.15, "pipe_red")):
        u = u0 - 0.2
        while u < u1:
            ue = min(u1 + 0.2, u + 6.0)
            (pa, za, la) = _wall_pt(c, u, side * (e - 0.25))
            (pb, zb, lb) = _wall_pt(c, ue, side * (e - 0.25))
            if kind == "galvanised":
                b.beam(pr, (pa[0], pa[1], za + z_), (pb[0], pb[1], zb + z_), 0.42, 0.1, "galvanised")
                b.beam(pr, (pa[0], pa[1], za + z_ + 0.09), (pb[0], pb[1], zb + z_ + 0.09), 0.38, 0.08, "black_rubber")
            else:
                b.tube(pr, (pa[0], pa[1], za + z_), (pb[0], pb[1], zb + z_), 0.09, kind, 8 if B.HI else 5)
            u = ue
    # brackets every 3 m
    u = u0 + 1.0
    while u < u1:
        kk = c.at_u(u)[0]
        (p, z, l) = _wall_pt(c, u, 0.0)
        M = _frame(p[0], p[1], z, c.tangent[kk])
        b.box(pr, M, -0.04, 0.04, e - 0.5, e, H - 1.05, H - 0.95, "steel_dark")
        b.box(pr, M, -0.04, 0.04, -e, -e + 0.35, H - 1.25, H - 0.7, "steel_dark")
        u += 3.0
    # EXIT signs low on the walls past the dark mouth, chevrons where the line bends
    ex = b.tile_rect(b.TILE["EXIT"], 2.0)
    u = u0 + DARK_MOUTH + 6.0
    while u < u1 - DARK_MOUTH:
        for side in (1, -1):
            kk = c.at_u(u)[0]
            (p, z, l) = _wall_pt(c, u, side * (e - 0.03))
            M = _frame(p[0], p[1], z + 1.4, c.tangent[kk])
            R = M @ _rotz(0.0)
            b.sign_quad(sg, R, -0.5, 0.5, 0.0, 0.5, 0.0, ex, flip=(side > 0))
        u += 18.0


def build_roof_collision(c):
    """The roof as box pieces every 6 m: nothing climbs out, no Updraft."""
    u0, u1 = c.roof
    H = c.d["ceiling"]
    o = c.edge + WALL_T + 0.3
    u = u0
    n = 0
    while u < u1 - 0.1:
        ue = min(u1, u + 6.0)
        (pa, za, la) = _wall_pt(c, u, 0.0)
        (pb, zb, lb) = _wall_pt(c, ue, 0.0)
        dx, dy = pb[0] - pa[0], pb[1] - pa[1]
        dl = math.hypot(dx, dy) or 1.0
        lx, ly = -dy / dl, dx / dl
        pts = []
        for (px, py), zf in ((pa, za), (pb, zb)):
            for lat in (-o, o):
                for zz in (zf + H, zf + H + 0.7):
                    pts.append((px + lx * lat, py + ly * lat, zz))
        _collider("wall_scroof_%s_%02d-convcolonly" % (c.id, n), pts)
        n += 1
        u = ue


def _rotz(a):
    from mathutils import Matrix
    return Matrix.Rotation(a, 4, "Z")


def wb_box(c):
    """Portal concrete: props material (concrete swatch, triplanar grain)."""
    return _mb(c, "portal", "props")


def build_cutting_dressing(c):
    """The open cutting either side of the tunnel: a drainage channel grate
    line, salt staining at the foot of the walls, a works pipe crossing over
    on a trestle, old marker posts, a few drifted salt heaps in the corners."""
    b = B
    pr = _mb(c, "props", "props")
    # a pipe bridge over the cutting, 18 m before the tunnel (works pipeline)
    for uu in (c.roof[0] - 24.0, c.roof[1] + 20.0):
        if uu < c.clear_in + 6 or uu > c.clear_out - 6:
            continue
        kk = c.at_u(uu)[0]
        (p, z, l) = _wall_pt(c, uu, 0.0)
        M = _frame(p[0], p[1], z, c.tangent[kk])
        top = max(wall_top(c, uu, 1), wall_top(c, uu, -1)) + 0.6
        top = max(top, 6.2)
        for side in (1, -1):
            b.box(pr, M, -0.18, 0.18, side * (c.edge + WALL_T + 0.6) - 0.18, side * (c.edge + WALL_T + 0.6) + 0.18, wall_top(c, uu, side) - 0.2, top + 0.2, "rust")
        b.box(pr, M, -0.25, 0.25, -(c.edge + WALL_T + 1.0), c.edge + WALL_T + 1.0, top + 0.2, top + 0.42, "rust")
        for yy, rr, sw in ((0.0, 0.32, "pipe_cream"), (0.0, 0.18, "pipe_red")):
            off = 0.62 if rr < 0.3 else 0.62 - 0.0
            p0 = b.tr(M, (-0.0, -(c.edge + WALL_T + 8.0), top + 0.42 + rr + (0.5 if rr < 0.3 else 0.0)))
            p1 = b.tr(M, (-0.0, c.edge + WALL_T + 8.0, top + 0.42 + rr + (0.5 if rr < 0.3 else 0.0)))
            b.tube(pr, p0, p1, rr, sw, 10 if B.HI else 6)
    # drifted salt against the walls in the open cutting
    import random
    rnd = random.Random(17)
    u = c.clear_in + 4.0
    while u < c.clear_out - 4.0:
        if not _covered(c, u):
            for side in (1, -1):
                if rnd.random() < (0.5 if B.HI else 0.0):
                    kk = c.at_u(u)[0]
                    (p, z, l) = _wall_pt(c, u, side * (c.edge - 0.25))
                    M = _frame(p[0], p[1], z, c.tangent[kk])
                    ln = rnd.uniform(1.5, 4.0)
                    b.box(pr, M, -ln / 2, ln / 2, -0.25, 0.25, -0.02, rnd.uniform(0.05, 0.14), "salt_white")
        u += 2.5


def build_lap_gap_caps(c):
    """Where the lap's barrier stops for the gap: the precast unit's end
    face, so the barrier reads as two ends of a run, not a cut mesh."""
    lap = B.LAP
    wb = B.mb("s%02d_wall" % B.sector_of_index(c.ia), "wall_concrete")
    for i0, i1 in c.spans:
        for i, d in (((i0 - 1) % B.N, 1), ((i1 + 1) % B.N, -1)):
            wo = lap.wall_offset(i, c.side)
            base = lap.point(i, c.side * wo)[2]
            (x, y), (lx, ly), (tx, ty) = lap.xy[i], lap.left[i], lap.tangent[i]
            prof = [(0.0, -0.15), (0.0, 0.08), (0.08, 0.3), (0.2, B.WALL_H), (0.42, B.WALL_H), (0.54, 0.3), (WALL_T, 0.08), (WALL_T, -0.4)]
            pts = []
            for lat, z in prof:
                o = c.side * (wo + lat)
                pts.append((x + lx * o, y + ly * o, base + z))
            n_want = (tx * d, ty * d, 0.0)
            _pf(wb, pts, [(lat, z) for lat, z in prof], n_want, ZONE_TOP)


# --------------------------------------------------------------------------
# the salt pans on the island
# --------------------------------------------------------------------------
def pans_into_ponds(b):
    """The pans join the place's own pond list before the terrain is built, so
    the ground settles into shallow pans round them (h_base)."""
    for c in CUTS:
        for (cx, cy, hl, hw, t, _u) in c.pans:
            b.PONDS.append((cx, cy, hl * 2.0, hw * 2.0, math.atan2(t[1], t[0]), BRINE_Z))


def build_pans(c):
    """Brine in each pan (the place's brine_pool look: UV = metres to the
    nearest bank, COLOR.b = tint), salt dykes round each with a gap where the
    path crosses, the brine as water collision (hover only), white hover posts,
    low lamps on the dykes, a sluice and pump house, rakes of harvested salt."""
    import random
    b = B
    rnd = random.Random(31)
    pb = b.mb("pools", "brine_pool", bake=False)
    pb.use_flags = True
    pr = _mb(c, "props", "props")
    for n_pan, (cx, cy, hl, hw, t, uc) in enumerate(c.pans):
        rot = math.atan2(t[1], t[0])
        M = b.world_frame(cx, cy, 0.0, rot)
        z = BRINE_Z
        pb.flag = (0.15 + 0.23 * n_pan) % 1.0
        for sx in (-1, 1):
            for sy in (-1, 1):
                xs = (0.0, sx * hl)
                ys = (0.0, sy * hw)
                q = [b.tr(M, (xs[0], ys[0], z)), b.tr(M, (xs[1], ys[0], z)), b.tr(M, (xs[1], ys[1], z)), b.tr(M, (xs[0], ys[1], z))]
                uv = [(hl, hw), (0.0, hw), (0.0, 0.0), (hl, 0.0)]
                _pf(pb, [tuple(v) for v in q], uv, (0, 0, 1))
        # water collision: the whole pan, at the path's level over the brine
        pts = []
        for sx in (-1, 1):
            for sy in (-1, 1):
                v = b.tr(M, (sx * hl, sy * hw, z + 0.03))
                pts.append((v.x, v.y, v.z))
                pts.append((v.x, v.y, v.z - 0.8))
        _collider("water_sc_%s_%02d-convcolonly" % (c.id, n_pan), pts)
        # dykes: rounded salt banks round the pan, broken where the path runs
        db = _mb(c, "dykes", "ground_salt", smooth=True)
        corners = [(-hl, -hw), (hl, -hw), (hl, hw), (-hl, hw)]
        for k in range(4):
            (ax, ay), (bx, by) = corners[k], corners[(k + 1) % 4]
            ln = math.hypot(bx - ax, by - ay)
            dx, dy = (bx - ax) / ln, (by - ay) / ln
            nx_, ny_ = dy, -dx          # outwards for a counter clockwise ring
            prof = [(-2.4, z - 0.4), (-1.0, z + 0.42), (1.0, z + 0.42), (2.6, z - 0.6)]
            steps = max(2, int(ln / (3.0 if B.HI else 8.0)))
            for m in range(steps):
                t0, t1 = m / steps, (m + 1) / steps
                pa = (ax + (bx - ax) * t0, ay + (by - ay) * t0)
                pb_ = (ax + (bx - ax) * t1, ay + (by - ay) * t1)
                mid = b.tr(M, ((pa[0] + pb_[0]) / 2, (pa[1] + pb_[1]) / 2, 0.0))
                if c.inside(mid.x, mid.y, 1.0) is not None:
                    continue
                for j in range(3):
                    q = [b.tr(M, (pa[0] + nx_ * prof[j][0], pa[1] + ny_ * prof[j][0], prof[j][1])),
                         b.tr(M, (pb_[0] + nx_ * prof[j][0], pb_[1] + ny_ * prof[j][0], prof[j][1])),
                         b.tr(M, (pb_[0] + nx_ * prof[j + 1][0], pb_[1] + ny_ * prof[j + 1][0], prof[j + 1][1])),
                         b.tr(M, (pa[0] + nx_ * prof[j + 1][0], pa[1] + ny_ * prof[j + 1][0], prof[j + 1][1]))]
                    q = [tuple(v) for v in q]
                    _pf(db, q, [(v[0] / 8, v[1] / 8) for v in q], (0, 0, 1))
        # rakes of harvested salt along the far dyke, a sluice gate, a pump house on every other pan
        for m in range(int(hl * 2 / 7)):
            if rnd.random() < (0.6 if B.HI else 0.2):
                x = -hl + 3.5 + m * 7.0
                y = (hw + 4.2) * (1 if (n_pan + m) % 2 else -1)
                v = b.tr(M, (x, y, 0.0))
                if c.inside(v.x, v.y, 2.0) is None and c.outside_main(v.x, v.y, 3.0):
                    Mh = b.world_frame(v.x, v.y, b.h_base(v.x, v.y) - 0.1, rot + rnd.uniform(-0.2, 0.2))
                    b.lathe(pr, Mh, 0, 0, [(1.6, -0.1), (1.3, 0.5), (0.7, 1.0), (0.05, 1.25)], "salt_white", 10 if B.HI else 6)
        side = 1 if n_pan % 2 else -1
        v = b.tr(M, (hl * 0.5, side * (hw + 6.0), 0.0))
        if c.inside(v.x, v.y, 4.0) is None and c.outside_main(v.x, v.y, 6.0) and n_pan % 2 == 0:
            Mp = b.world_frame(v.x, v.y, b.h_base(v.x, v.y) - 0.1, rot)
            b.box(pr, Mp, -1.8, 1.8, -1.6, 1.6, 0.0, 2.7, "offwhite", "roof_grey")
            b.box(pr, Mp, -1.9, 1.9, -1.7, 1.7, 2.7, 2.85, "roof_grey")
            b.box(pr, Mp, -0.5, 0.5, -1.62, -1.6, 0.0, 2.0, "steel_dark")
            b.tube(pr, b.tr(Mp, (0, -1.6, 0.5)), b.tr(Mp, (0, -6.5, 0.5)), 0.18, "pipe_red", 6)
        # the sluice where the pan meets the next: two posts and a board
        v0 = b.tr(M, (hl + 1.2, -side * (hw - 6.0), 0.0))
        if c.inside(v0.x, v0.y, 2.0) is None:
            Ms = b.world_frame(v0.x, v0.y, z - 0.3, rot)
            for yy in (-0.8, 0.8):
                b.box(pr, Ms, -0.12, 0.12, yy - 0.12, yy + 0.12, 0.0, 1.5, "wood")
            b.box(pr, Ms, -0.05, 0.05, -0.8, 0.8, 0.2, 0.95, "rust")
    # white hover posts on both sides once the path is out of sight of the road, low lamps
    u = c.clear_in + 6.0
    n = 0
    while u < c.clear_out - 4.0:
        for side in (1, -1):
            (p, z, l) = _wall_pt(c, u, side * (c.edge + 0.35))
            kk = c.at_u(u)[0]
            wet = c.wet(u) is not None
            M = _frame(p[0], p[1], (BRINE_Z - 0.4) if wet else z + wall_top(c, u, side), c.tangent[kk])
            hgt = 1.6 if wet else 0.6
            b.box(pr, M, -0.07, 0.07, -0.07, 0.07, 0.0, hgt, "white_paint")
            b.box(pr, M, -0.075, 0.075, -0.075, 0.075, hgt, hgt + 0.12, "lamp_cool")
        n += 1
        u += 8.0


# --------------------------------------------------------------------------
# the ground round the shortcuts: terrain cells replaced by a finer apron
# --------------------------------------------------------------------------
DROPPED_CELLS = []


def _zone(x, y):
    for c in CUTS:
        r = c.inside(x, y, 4.0)
        if r is not None and c.outside_main(x, y, -3.0):
            return True
        if c.roof:
            bh = bank_h(c, x, y)
            if bh is not None and bh > B.terrain_node_h(x, y) - 0.2:
                return True
    return False


def drop_cell(xa, ya, size):
    """Called by build_terrain for each cell of its near grid: True when the
    cell touches a shortcut (its cutting, walls or bank); the apron replaces it."""
    if not CUTS:
        return False
    for fx in (0.0, 0.25, 0.5, 0.75, 1.0):
        for fy in (0.0, 0.25, 0.5, 0.75, 1.0):
            if _zone(xa + fx * size, ya + fy * size):
                DROPPED_CELLS.append((xa, ya, size))
                return True
    return False


def _apron_vertex(x, y):
    """(x, y, z, inside) of an apron vertex: the terrain (or the bank over
    the tunnel); a vertex inside a shortcut's walls moves out to the wall's
    back edge at the wall's top (or onto the portal plane, under the bank)."""
    z = terrain_at(x, y)
    for c in CUTS:
        pr = c.project(x, y)
        if pr is None:
            continue
        u, lat = pr
        if u <= 0.05 or u >= c.length - 0.05:
            continue
        if c.roof:
            bh = bank_h(c, x, y)
            if bh is not None:
                z = max(z, bh)
        lim = c.edge + WALL_T + 0.03
        if abs(lat) < lim and c.outside_main(x, y, -0.6):
            if c.roof and c.roof[0] - 0.01 <= u <= c.roof[1] + 0.01:
                return (x, y, bank_h(c, x, y), False)
            if c.roof and (c.roof[0] - 3.0 < u < c.roof[0] or c.roof[1] < u < c.roof[1] + 3.0):
                uu = c.roof[0] if u < c.roof[0] else c.roof[1]
                (p, fl, l) = _wall_pt(c, uu, lat)
                return (p[0], p[1], bank_h(c, p[0], p[1]), True)
            sgn = 1 if lat >= 0 else -1
            (p, fl, l) = _wall_pt(c, u, sgn * lim)
            return (p[0], p[1], min(fl + wall_top(c, u, sgn) - 0.02, terrain_at(p[0], p[1])), True)
    return (x, y, z, False)


def build_apron():
    ab = B.mb("sc_apron", "ground_salt", bake=False, smooth=True)
    n_cells = 0
    for (xa, ya, size) in DROPPED_CELLS:
        m = 6 if B.HI else 3       # phones: a coarser apron (their triangle budget)
        st = size / m
        grid = [[_apron_vertex(xa + i * st, ya + j * st) for i in range(m + 1)] for j in range(m + 1)]
        for j in range(m):
            for i in range(m):
                q = [grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i]]
                if all(v[3] for v in q):
                    continue
                pts = [(v[0], v[1], v[2]) for v in q]
                area = abs((pts[2][0] - pts[0][0]) * (pts[3][1] - pts[1][1]) - (pts[3][0] - pts[1][0]) * (pts[2][1] - pts[0][1]))
                if area < 0.05:
                    continue
                _pf(ab, pts, [(p[0] / 8.0, p[1] / 8.0) for p in pts], (0, 0, 1))
                n_cells += 1
    return n_cells


def verge_blocked(pts):
    """build_verge asks: does this verge strip run into a shortcut?"""
    return any(_zone_tight(p[0], p[1]) for p in pts)


def _zone_tight(x, y):
    for c in CUTS:
        r = c.inside(x, y, 1.5)
        if r is not None and c.outside_main(x, y, -1.0):
            return True
        if c.roof:
            bh = bank_h(c, x, y)
            if bh is not None and bh > B.terrain_node_h(x, y) - 0.2:
                return True
    return False


# --------------------------------------------------------------------------
# hooks: nothing of the place stands in a shortcut
# --------------------------------------------------------------------------
DROPPED = {"polys": 0, "scatter": 0}
FILTERED = ("_props", "_props_near", "_signs_near", "_corrugated", "_heaps")


def install_hooks(b):
    """Wraps the mesh builder so props, signs, sheds and heaps that would
    stand inside a shortcut (or its bank) are left out, polygon by polygon."""
    MB = b.MB
    if not hasattr(MB, "_plain_poly"):
        MB._plain_poly = MB.poly
    op = MB._plain_poly

    def poly(self, pts, uvs, smooth=None):
        nm = self.name
        if not nm.startswith("sc_") and (nm.endswith(FILTERED) or nm in ("turbines", "powerline", "buoys")):
            n = len(pts)
            x = sum(p[0] for p in pts) / n
            y = sum(p[1] for p in pts) / n
            z = sum(p[2] for p in pts) / n
            if keep_out(x, y, z, margin=0.5) or _under_bank(x, y):
                DROPPED["polys"] += 1
                return
        return op(self, pts, uvs, smooth)
    MB.poly = poly


def _under_bank(x, y):
    for c in CUTS:
        if c.roof:
            bh = bank_h(c, x, y)
            if bh is not None and bh > B.terrain_node_h(x, y) + 0.3:
                return True
    return False


def filter_scatter(b):
    keep = []
    for it in b.SCATTER:
        x, y = it[0], -it[2]
        if keep_out(x, y, None, margin=1.5) or _under_bank(x, y) or _zone_tight(x, y):
            DROPPED["scatter"] += 1
            continue
        keep.append(it)
    b.SCATTER[:] = keep


def build(b):
    """Everything of every shortcut (after the place and its props)."""
    count = [0]
    for c in CUTS:
        build_floor(c)
        build_walls(c, count)
        build_lap_gap_caps(c)
        if c.roof:
            build_tunnel(c)
            build_roof_collision(c)
            build_cutting_dressing(c)
        if c.pans:
            build_pans(c)
    cells = build_apron()
    filter_scatter(b)
    print("shortcuts: %d wall pieces, %d colliders, %d apron cells; dropped %d polygons, %d scatter items" % (
        count[0], len(COLLIDERS), cells, DROPPED["polys"], DROPPED["scatter"]))


def make_colliders():
    """The collision pieces as objects (after the place's own objects)."""
    for name, pts in COLLIDERS:
        convex_object(name, pts)


def reset():
    COLLIDERS.clear()
    DROPPED_CELLS.clear()
    DROPPED["polys"] = 0
    DROPPED["scatter"] = 0


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "json":
        write_json()
    else:
        lap = layout.Lap()
        for c in make(lap):
            sp = openings(c)
            print(c.id, "length %.1f" % c.length, "lap span %.1f" % (c.d["exit_s"] - c.d["entry_s"]),
                  "open", [(round(lap.s[a]), round(lap.s[e])) for a, e in sp], "clear", round(c.clear_in, 1), round(c.clear_out, 1),
                  "roof", c.roof, "water", c.water)
            print("   floor min %.2f max %.2f, worst 2 m rise %.3f, min radius %.1f" % (
                min(c.floor), max(c.floor), max(abs(c.floor[k + 1] - c.floor[k]) for k in range(c.n - 1)),
                1.0 / max(abs(k) for k in c.kappa)))
