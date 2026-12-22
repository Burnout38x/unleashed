"""Builds Terrace Pass (the mountain road) in Blender and exports it.

blender -b --factory-startup --python build_terrace.py -- [high|low|both] [stage1]

Writes G/tracks/terrace/track.glb (desktop) and track_low.glb (phones) and
place_data.json. Everything comes from layout.py (the lap) and terrain.py
(the hillside: stepped terraces, cut banks and cliffs, the valley and its
river, the far ridges); nothing is hand placed.

Names follow DESIGN.md section 9 (as the Kiln District's build):
  - collision: road_asphalt-colonly, road_shoulder, road_runoff, gravel_terrace
    (the rough terrace strip inside the Col Sweep, the hover lane); the
    barriers are convex pieces wall_barrier_NNNN-convcolonly; the gallery's
    roof wall_roof_NN-convcolonly
  - visual meshes per sector: sNN_<part>[_near]
  - empties spawn_00..11, gate_00.., cam_00..; edge loops line_centre, line_race
Map coordinates: x east, y north, z up (= Blender). Godot gets (x, z, -y).
"""
import bpy, os, sys, math, json, random
from mathutils import Vector, Matrix, kdtree
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import layout, kit, shortcuts, terrain
from kit import mb, tr, box, cyl, beam, tube, quad_m, wall_box

ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
OUT = os.path.join(ROOT, "games", "unleashed", "tracks", "terrace")
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else ["both"]
VARIANTS = ["high", "low"] if ("both" in ARGS or not [a for a in ARGS if a in ("high", "low")]) else \
    [a for a in ARGS if a in ("high", "low")]
STAGE = 2
for a in ARGS:
    if a.startswith("stage"):
        STAGE = int(a[5:])

LAP = layout.Lap()
N = LAP.n
L = LAP.length
HI = True
N_SECTORS = 12
WALL_T = 0.62
WALL_H = 1.05
COL_H = 4.2          # collision barrier height
SH = layout.SHOULDER
PAVE_UP = 0.15       # kerb height of the pavements behind the barriers
ROOF_Z = 6.4         # clear height of the covered stretches over the road

KD = kdtree.KDTree(N)
for _i, _p in enumerate(LAP.xy):
    KD.insert((_p[0], _p[1], 0.0), _i)
KD.balance()


def nearest(x, y):
    co, i, d = KD.find((x, y, 0.0))
    return i, d


def sector_of_index(i):
    return min(N_SECTORS - 1, int((i % N) * N_SECTORS / N))


def sector_at(x, y):
    return sector_of_index(nearest(x, y)[0])


def S(name, frac=0.0):
    return LAP.sec(name, frac)


def I(s):
    return LAP.index(s)


def span(name):
    return LAP.sec_span(name)


def in_span(s, sp):
    return LAP.in_span(s, sp)


def lateral(i, x, y):
    (cx, cy), (lx, ly) = LAP.xy[i], LAP.left[i]
    return (x - cx) * lx + (y - cy) * ly


def road_clear(x, y, margin=0.0):
    """Metres between (x, y) and the outer face of the nearest barrier (negative
    inside the road corridor). Checks the nearest few samples."""
    best = 1e9
    for co, i, d in KD.find_n((x, y, 0.0), 6):
        lat = lateral(i, x, y)
        side = 1 if lat >= 0 else -1
        lim = LAP.wall_offset(i, side) + WALL_T
        best = min(best, abs(lat) - lim)
    return best - margin


def frame_at(i, lat=0.0, lift=0.0):
    p = LAP.point(i, lat, lift)
    return kit.frame(p, LAP.tangent[i])


def is_water(x, y):
    return False


def in_alley(s):
    return False


def covered(s):
    return any(in_span(s, r) for r in LAP.low_roofs)


# --------------------------------------------------------------------------
# Ground levels: the yards follow the street they stand on
# --------------------------------------------------------------------------
REF = np.array(LAP.h)
XY = np.array(LAP.xy)


def ground_h(x, y):
    """The hillside at (x, y): terrain.py's surface, which meets the roads."""
    return terrain.height(x, y) - pit_depth(x, y)


def pave_z(i, side):
    lat = side * (LAP.wall_offset(i, side) + WALL_T)
    road = LAP.point(i, lat, 0.0)[2]
    return max(road, REF[i]) + PAVE_UP


# --------------------------------------------------------------------------
# The loading pit (the Updraft gap): a sunken bay under a steel plate bridge
# --------------------------------------------------------------------------
PIT_S = ((LAP.updraft_gap[0] + LAP.updraft_gap[1]) * 0.5)
PIT_I = None
PIT = {}


def setup_pit():
    i = I(PIT_S)
    (x, y), t = LAP.xy[i], LAP.tangent[i]
    PIT.update({"c": (x, y), "t": t, "along": 6.5, "across": 40.0, "depth": 9.0, "i": i})


def pit_local(x, y):
    if not PIT:
        return None
    cx, cy = PIT["c"]
    t = PIT["t"]
    dx, dy = x - cx, y - cy
    return dx * t[0] + dy * t[1], -dx * t[1] + dy * t[0]


def pit_depth(x, y):
    """How far the pit floor lies below the street at (x, y) (0 outside)."""
    q = pit_local(x, y)
    if q is None:
        return 0.0
    a, b = q
    if abs(a) <= PIT["along"] and abs(b) <= PIT["across"]:
        return PIT["depth"]
    return 0.0


# --------------------------------------------------------------------------
# The road: surface, gutters, kerbs, run off, the gravel yard
# --------------------------------------------------------------------------
def kerb_mask():
    k = np.abs(np.array(LAP.kappa_smooth))
    m = (k > 1.0 / 60.0).astype(float)
    m = np.maximum(m, np.roll(m, 4))
    out = m.copy()
    for _ in range(3):
        out = (np.roll(out, 1) + np.roll(out, -1) + out) / 3
    for i in range(N):
        if in_alley(LAP.s[i]):
            out[i] = 0.0
    return np.clip(out * 1.4, 0, 1)


KERB = kerb_mask()


def racing_line():
    c = np.array(LAP.xy)
    nrm = np.array(LAP.left)
    lim = np.array(LAP.width) * 0.5 - 1.4
    off = np.zeros(N)
    for k in (30, 18, 10, 6, 3):
        for _ in range(160):
            p = c + nrm * off[:, None]
            mid = (np.roll(p, k, 0) + np.roll(p, -k, 0)) * 0.5
            target = np.sum((mid - c) * nrm, 1)
            off = np.clip(off + (target - off) * 0.5, -lim, lim)
    for _ in range(20):
        off = np.clip((np.roll(off, 1) + np.roll(off, -1) + 2 * off) / 4, -lim, lim)
    return off


RACE = racing_line()


def braking_zones():
    k = np.abs(np.array(LAP.kappa_smooth))
    out = np.zeros(N)
    for i in range(N):
        best = 0.0
        for a in range(0, 61):
            kk = k[(i + a) % N]
            if kk > 1 / 60.0:
                best = max(best, (1.0 - a / 61.0) * min(1.0, kk * 40.0))
                break
        out[i] = best
    for _ in range(6):
        out = (np.roll(out, 1) + np.roll(out, -1) + out) / 3
    return np.clip(out * 1.3, 0, 1)


BRAKE = braking_zones()


def vis_pairs():
    if HI:
        return [(i, (i + 1) % N) for i in range(N)]
    k = np.abs(np.array(LAP.kappa_smooth))
    out = []
    i = 0
    while i < N:
        st = 1
        # phones: pieces up to 12 m where the bend is gentle (a chord off the
        # curve by under 7 cm) and the road's height and widths run straight
        for c in (6, 5, 4, 3, 2):
            if i + c > N:
                continue
            ok = all(k[(i + t) % N] < 1 / 250.0 and KERB[(i + t) % N] < 0.01 for t in range(c + 1))
            if ok:
                for arr in (LAP.h, LAP.width, LAP.tram, LAP.runoff_l, LAP.runoff_r):
                    a0, a1 = arr[i % N], arr[(i + c) % N]
                    for t in range(1, c):
                        if abs(arr[(i + t) % N] - (a0 + (a1 - a0) * t / c)) > 0.05:
                            ok = False
            if ok and any(shortcuts.is_open((i + t) % N, sd) for t in range(c + 1) for sd in (1, -1)):
                ok = False
            if ok:
                st = c
                break
        out.append((i, (i + st) % N))
        i += st
    return out


VIS = []


def road_colour(i, lat):
    """road shader: r = half width / 16, g = patch weight, b = paint flags, a = street light."""
    s = LAP.s[i]
    flags = 0.5 if LAP.width[i] >= 13.0 else 0.25
    return (LAP.width[i] / 32.0, 0.0, flags, 0.0 if covered(s) else 1.0)


def build_road():
    col_asph = mb("road_asphalt-colonly", "road_asphalt", smooth=True)
    col_sh = mb("road_shoulder-colonly", "road_shoulder", smooth=True)
    col_ro = mb("road_runoff-colonly", "road_runoff", smooth=True)
    col_yard = mb("gravel_terrace-colonly", "gravel_terrace", smooth=True)
    lats_vis = [-1.0, -2 / 3, -1 / 3, 0.0, 1 / 3, 2 / 3, 1.0] if HI else [-1.0, 0.0, 1.0]
    lats_col = [-1.0, -2 / 3, -1 / 3, 0.0, 1 / 3, 2 / 3, 1.0]
    KH = 0.06

    def P(i, lat, lift=0.0):
        return LAP.point(i, lat, lift)

    def strip(b, i, j, a_i, c_i, a_j, c_j, la=(0, 0), lc=(0, 0), uvfun=None, colfun=None):
        q = [P(i, a_i, la[0]), P(j, a_j, la[1]), P(j, c_j, lc[1]), P(i, c_i, lc[0])]
        sv0 = LAP.s[i]
        sv1 = sv0 + ((j - i) % N) * LAP.step
        uvs = [(a_i, sv0), (a_j, sv1), (c_j, sv1), (c_i, sv0)]
        if uvfun:
            uvs = uvfun(uvs)
        cols = [colfun(i, a_i), colfun(j, a_j), colfun(j, c_j), colfun(i, c_i)] if colfun else None
        uv2 = None
        if b.mat == "road_asphalt":
            b.has_uv2 = True
            uv2 = [(float(RACE[i]), float(BRAKE[i])), (float(RACE[j]), float(BRAKE[j])),
                   (float(RACE[j]), float(BRAKE[j])), (float(RACE[i]), float(BRAKE[i]))]
        if c_i < a_i:
            q = q[::-1]; uvs = uvs[::-1]
            cols = cols[::-1] if cols else None
            uv2 = uv2[::-1] if uv2 else None
        b.poly(q, uvs, None, uv2, cols)

    def segment(i, j, visual, collide):
        sec = sector_of_index(i)
        wi, wj = LAP.width[i] * 0.5, LAP.width[j] * 0.5
        if collide:
            for a, c in zip(lats_col[:-1], lats_col[1:]):
                strip(col_asph, i, j, a * wi, c * wi, a * wj, c * wj)
        if visual:
            road = mb("s%02d_road" % sec, "road_asphalt", smooth=True)
            for a, c in zip(lats_vis[:-1], lats_vis[1:]):
                strip(road, i, j, a * wi, c * wi, a * wj, c * wj, colfun=road_colour)
        for side in (1, -1):
            kerb = max(KERB[i], KERB[j]) > 0.02
            ki, kj = KERB[i], KERB[j]
            if visual:
                if kerb:
                    kb = mb("s%02d_kerb" % sec, "road_kerb", smooth=True)
                    prof = [(0.0, 0.0), (0.06, 0.6), (0.2, 1.0), (0.75, 0.95), (0.92, 0.4), (1.0, 0.0)] if HI else \
                        [(0.0, 0.0), (0.2, 0.9), (1.0, 0.0)]
                    for k in range(len(prof) - 1):
                        (fa, ha), (fb, hb) = prof[k], prof[k + 1]
                        strip(kb, i, j, side * (wi + fa * SH), side * (wi + fb * SH), side * (wj + fa * SH),
                              side * (wj + fb * SH), la=(ha * KH * ki, ha * KH * kj), lc=(hb * KH * ki, hb * KH * kj),
                              uvfun=lambda u, fa=fa, fb=fb: [(fa, u[0][1]), (fa, u[1][1]), (fb, u[2][1]), (fb, u[3][1])])
                elif HI:
                    road = mb("s%02d_road" % sec, "road_asphalt", smooth=True)
                    strip(road, i, j, side * wi, side * (wi + SH), side * wj, side * (wj + SH), colfun=road_colour)
            if collide:
                strip(col_sh, i, j, side * wi, side * (wi + SH), side * wj, side * (wj + SH),
                      la=(0, 0), lc=(0.03 * ki, 0.03 * kj))
            ri = LAP.runoff_l[i] if side > 0 else LAP.runoff_r[i]
            rj = LAP.runoff_l[j] if side > 0 else LAP.runoff_r[j]
            e_i, e_j = wi + SH, wj + SH
            if visual:
                road = mb("s%02d_road" % sec, "road_asphalt", smooth=True)
                if HI or kerb:
                    strip(road, i, j, side * e_i, side * (e_i + ri), side * e_j, side * (e_j + rj), colfun=road_colour)
                else:
                    strip(road, i, j, side * wi, side * (e_i + ri), side * wj, side * (e_j + rj), colfun=road_colour)
            if collide:
                strip(col_ro, i, j, side * e_i, side * (e_i + ri), side * e_j, side * (e_j + rj))
            if side < 0 and (LAP.tram[i] > 0.01 or LAP.tram[j] > 0.01):
                t0i, t0j = e_i + ri, e_j + rj
                t1i, t1j = t0i + LAP.tram[i], t0j + LAP.tram[j]
                if visual:
                    tb = mb("s%02d_ground" % sec, "ground", smooth=True)
                    strip(tb, i, j, -t0i, -t1i, -t0j, -t1j, colfun=lambda ii, lat: (0.0, 1.0, 0.35, 1.0))
                if collide:
                    strip(col_yard, i, j, -t0i, -t1i, -t0j, -t1j)

    for i in range(N):
        segment(i, (i + 1) % N, False, True)
    for i, j in VIS:
        segment(i, j, True, False)


# --------------------------------------------------------------------------
# Barriers: visual precast units, the gallery's rock side, convex collision
# --------------------------------------------------------------------------
def wall_kind(i, side):
    """wall shader COLOR.b: 0.05 bare concrete, 0.15 red and white (corners),
    0.35 rock cut (the hill side of the gallery), 0.45 the gully bridge's
    parapet, 0.55 the gallery, 0.95 top and back."""
    s = LAP.s[i]
    if covered(s):
        return 0.35 if side < 0 else 0.55
    if in_span(s, (LAP.updraft_gap[0] - 14, LAP.updraft_gap[1] + 14)):
        return 0.45
    if abs(LAP.kappa_smooth[i]) > 1 / 80.0 or KERB[i] > 0.5:
        return 0.15
    return 0.05


def wall_top(i, side):
    """The gallery's hill side wall rises to its roof; elsewhere a barrier."""
    if covered(LAP.s[i]) and side < 0:
        return ROOF_Z + 0.8
    return WALL_H


def build_walls():
    sv = lambda i: LAP.s[i]
    for i, j in VIS:
        sec = sector_of_index(i)
        for side in (1, -1):
            wb = mb("s%02d_wall" % sec, "wall_concrete")
            if any(shortcuts.is_open(t % N, side) for t in range(i, i + ((j - i) % N) + 1)):
                continue
            wo_i, wo_j = LAP.wall_offset(i, side), LAP.wall_offset(j, side)
            bi = LAP.point(i, side * wo_i, 0.0)[2]
            bj = LAP.point(j, side * wo_j, 0.0)[2]
            ti, tj = wall_top(i, side), wall_top(j, side)
            tall = max(ti, tj) > WALL_H + 0.3
            if STAGE >= 2 and HI and not tall and is_drop(i, side):   # phones: a stone parapet everywhere, no view down the drop
                guard_rail(i, j, side, sec)
                continue
            if STAGE >= 2 and not HI and not tall and is_drop(i, side):
                # phones: a planted bank behind the parapet where the land falls
                # away, so the eye stays on the far side of the valley
                pr_ = mb("s%02d_props_near" % sec, "props")
                o_ = LAP.wall_offset(i, side) + WALL_T + 1.1
                x_, y_, z_ = LAP.point(i, side * o_, 0.0)
                M_ = kit.frame((x_, y_, LAP.point(i, side * LAP.wall_offset(i, side), 0.0)[2] + 0.5), LAP.tangent[i])
                L_ = max(1.0, ((j - i) % N) * LAP.step)
                box(pr_, M_, 0.0, L_ + 0.4, -0.7, 0.7, 0.0, 1.25 + 0.25 * math.sin(i * 1.7), "moss", top_sw="moss", faces=("front", "back", "top"))
            if STAGE >= 2 and not tall:
                # a dry stone parapet with a coping of flat stones (wall shader: quay stone)
                prof = [(0.0, -0.15), (0.0, 0.85), (0.08, 0.95), (WALL_T, 0.95), (WALL_T, -0.3)] if HI else \
                    [(0.0, -0.15), (0.0, 0.95), (WALL_T, 0.95)]
            elif HI and not tall:
                prof = [(0.0, -0.15), (0.0, 0.08), (0.06, 0.3), (0.18, 1.0), (0.18, WALL_H), (0.44, WALL_H),
                        (0.44, 1.0), (WALL_T, 0.08), (WALL_T, -0.3)]
            elif not tall:
                prof = [(0.0, -0.15), (0.18, WALL_H), (WALL_T, WALL_H)]
            else:
                prof = None
            (xi, yi), (lxi, lyi) = LAP.xy[i], LAP.left[i]
            (xj, yj), (lxj, lyj) = LAP.xy[j], LAP.left[j]
            sv0 = sv(i)
            sv1 = sv0 + ((j - i) % N) * LAP.step
            kind = wall_kind(i, side)

            def Q(x, y, lx, ly, off, base, lat, z):
                o = side * (off + lat)
                return (x + lx * o, y + ly * o, base + z)
            if prof is None:
                prof_i = [(0.0, -0.15), (0.0, ti), (0.5, ti), (0.5, ti - 0.4)]
                prof_j = [(0.0, -0.15), (0.0, tj), (0.5, tj), (0.5, tj - 0.4)]
            else:
                prof_i = prof_j = prof
            va = 0.0
            for k in range(len(prof_i) - 1):
                a_i, c_i = prof_i[k], prof_i[k + 1]
                a_j, c_j = prof_j[k], prof_j[k + 1]
                q = [Q(xi, yi, lxi, lyi, wo_i, bi, a_i[0], a_i[1]), Q(xj, yj, lxj, lyj, wo_j, bj, a_j[0], a_j[1]),
                     Q(xj, yj, lxj, lyj, wo_j, bj, c_j[0], c_j[1]), Q(xi, yi, lxi, lyi, wo_i, bi, c_i[0], c_i[1])]
                vc = va + math.hypot(c_i[0] - a_i[0], c_i[1] - a_i[1])
                uvs = [(sv0, va), (sv1, va), (sv1, vc), (sv0, vc)]
                k_here = kind if (a_i[1] < WALL_H - 0.01 and c_i[0] < 0.01) or (prof is None and k < 1) else 0.95
                if STAGE >= 2 and prof is not None and not covered(LAP.s[i]):
                    k_here = 0.45 if k < len(prof_i) - 2 else 0.95
                c = (1.0, 1.0, k_here, 0.0 if covered(LAP.s[i]) else 1.0)
                n_lat, n_z = -(c_i[1] - a_i[1]), (c_i[0] - a_i[0])
                lx, ly = LAP.left[i]
                want = (side * lx * n_lat, side * ly * n_lat, n_z)
                q, uvs = kit.oriented(q, want, uvs)
                wb.poly(q, uvs, False, None, [c] * 4)
                va = vc
            for k_end, nb in ((i, (i - 1) % N), (j, (j + 1) % N)):
                if not shortcuts.is_open(nb, side):
                    continue
                (xk, yk), (lxk, lyk) = LAP.xy[k_end], LAP.left[k_end]
                wo_k = LAP.wall_offset(k_end, side)
                bk = LAP.point(k_end, side * wo_k, 0.0)[2]
                tk = wall_top(k_end, side)
                q = [Q(xk, yk, lxk, lyk, wo_k, bk, 0.0, -0.15), Q(xk, yk, lxk, lyk, wo_k, bk, WALL_T, -0.15),
                     Q(xk, yk, lxk, lyk, wo_k, bk, WALL_T, tk), Q(xk, yk, lxk, lyk, wo_k, bk, 0.0, tk)]
                tg = LAP.tangent[k_end]
                want = (tg[0], tg[1], 0.0) if k_end == j else (-tg[0], -tg[1], 0.0)
                q, uvs = kit.oriented(q, want, [(0.0, -0.15), (WALL_T, -0.15), (WALL_T, tk), (0.0, tk)])
                wb.poly(q, uvs, False, None, [(1.0, 1.0, 0.95, 1.0)] * 4)


def is_drop(i, side):
    """True where the land falls away beyond the barrier (a guard rail there)."""
    for extra in (8.0, 16.0):
        o = LAP.wall_offset(i, side) + WALL_T + extra
        p = LAP.point(i, side * o, 0.0)
        if ground_h(p[0], p[1]) < LAP.h[i] - 1.5 * extra / 8.0:
            return True
    return False


def guard_rail(i, j, side, sec):
    """A galvanised W beam rail on posts every 4 m along the barrier line."""
    pr = mb("s%02d_props_near" % sec, "props")
    sw = kit.puv("galvanised")
    ps = []
    for k in (i, j):
        o = LAP.wall_offset(k, side) + 0.18
        base = LAP.point(k, side * o, 0.0)[2]
        (x, y), (lx, ly) = LAP.xy[k], LAP.left[k]
        ps.append([(x + lx * side * (o + d), y + ly * side * (o + d), base + z) for d, z in
                   ((0.0, 0.55), (0.0, 0.9), (0.1, 0.92), (0.1, 0.53))])
    a, b = ps
    for m in (range(3) if HI else (0,)):     # phones: the beam's face only
        q = [a[m], b[m], b[m + 1], a[m + 1]]
        lx, ly = LAP.left[i]
        want = (-side * lx, -side * ly, 0.0) if m == 0 else ((0, 0, 1) if m == 1 else (side * lx, side * ly, 0.0))
        q = kit.oriented(q, want)[0]
        pr.poly(q, [sw] * 4, False)
    # an apron of rock below the rail's foot, down the first metres of the
    # drop: no gap under the road's edge where the land falls away
    gb = mb("s%02d_ground" % sec, "ground", smooth=True)
    ap = []
    for k in (i, j):
        o = LAP.wall_offset(k, side) + 0.25
        x, y, z = LAP.point(k, side * o, 0.0)
        # down to just under the land beside the rail, no further (no panel
        # standing out of the slope below)
        lx_, ly_ = LAP.left[k]
        # the land's mesh beside the rail is coarser than the land: reach the
        # lowest of it within a cell's width, so no slit shows under the rail
        g = min(terrain.height(x + lx_ * side * d, y + ly_ * side * d) for d in (1.5, 6.0, 12.0, 18.0))
        ap.append(((x, y, z + 0.02), (x, y, min(z - 0.3, g - 0.8))))
    q = [ap[0][0], ap[1][0], ap[1][1], ap[0][1]]
    lx, ly = LAP.left[i]
    q = kit.oriented(q, (side * lx, side * ly, 0.0))[0]
    gb.poly(q, [(p[0] + p[1], p[2]) for p in q], None, None, [(0.0, 1.0, 0.65, 1.0)] * 4)
    if HI and int(round(LAP.s[i])) % 4 < 2:
        o = LAP.wall_offset(i, side) + 0.3
        p = LAP.point(i, side * o, 0.0)
        M = kit.frame(p, LAP.tangent[i])
        box(pr, M, -0.05, 0.05, -0.08, 0.08, -0.4, 0.88, "galvanised", faces=("front", "back", "left", "right"))


def collision_walls():
    """Convex barrier pieces: each spans samples i..j where the barrier face
    is straight (within 1.5 cm) and its foot climbs evenly, at most 24 m."""
    count = 0
    for side in (1, -1):
        i = 0
        while i < N:
            if shortcuts.is_open(i % N, side):
                i += 1
                continue
            j = i + 1
            while j - i < 12 and j < N:
                jj = j + 1
                if jj > N or shortcuts.is_open(jj % N, side):
                    break
                ok = True
                pa = Vector(LAP.point(i % N, side * LAP.wall_offset(i % N, side), 0.0))
                pb = Vector(LAP.point(jj % N, side * LAP.wall_offset(jj % N, side), 0.0))
                d = (pb - pa)
                dl = Vector((d.x, d.y, 0)).length
                for t in range(i + 1, jj):
                    pt = Vector(LAP.point(t % N, side * LAP.wall_offset(t % N, side), 0.0))
                    f = ((pt.x - pa.x) * d.x + (pt.y - pa.y) * d.y) / max(dl * dl, 1e-6)
                    on = pa + d * f
                    if math.hypot(pt.x - on.x, pt.y - on.y) > 0.015 or abs(pt.z - on.z) > 0.04:
                        ok = False
                        break
                if not ok:
                    break
                j = jj
            pts = []
            for k in (i, j):
                kk = k % N
                wo = LAP.wall_offset(kk, side)
                base = LAP.point(kk, side * wo, 0.0)[2]
                (x, y), (lx, ly) = LAP.xy[kk], LAP.left[kk]
                # neighbouring pieces overlap by 6 cm: no seam a ray or a wheel can slip through
                ext = -0.03 if k == i else 0.03
                tx, ty = LAP.tangent[kk]
                x, y = x + tx * ext, y + ty * ext
                top = base + max(COL_H, wall_top(kk, side) + 0.3)
                for lat in (wo - 0.02, wo + WALL_T + 0.6):
                    for z in (base - 1.5, top):
                        pts.append((x + lx * side * lat, y + ly * side * lat, z))
            kit.convex_object("wall_barrier_%04d-convcolonly" % count, pts)
            count += 1
            i = j
    count += build_separator(collide=True)
    # the covered stretches' roofs: no Updraft under them
    k = 0
    for a, b in LAP.low_roofs:
        s = a
        while s < b - 0.05:
            s1 = min(b, s + 20.0)
            pts = []
            for ss in (s, s1):
                ii = I(ss)
                w = max(LAP.wall_offset(ii, 1), LAP.wall_offset(ii, -1)) + 1.5
                for lat in (-w, w):
                    for z in (ROOF_Z, ROOF_Z + 1.0):
                        p = LAP.point(ii, lat, 0.0)
                        pts.append((p[0], p[1], LAP.h[ii] + z))
            kit.convex_object("wall_roof_%02d-convcolonly" % k, pts)
            k += 1
            s = s1
    print("collision: %d barrier pieces, %d roof pieces" % (count, k))


def separator_span():
    return LAP.separator


def sep_off(k):
    """Road face of the separator: 0.6 m past the asphalt edge, so a wheeled
    car's centre never leaves the asphalt beside the hover only yard."""
    s = LAP.s[k]
    a, b = LAP.separator
    t = min(1.0, max(0.0, (s - a) / layout.SEP_TAPER), max(0.0, (b - s) / layout.SEP_TAPER))
    t = t * t * (3 - 2 * t)
    yard = LAP.wall_offset(k, -1) - LAP.tram[k] + 2.8
    # the ends lean out into the yard: a car that runs wide glances off them
    return LAP.width[k] * 0.5 + 0.6 + (1.0 - t) * (yard - (LAP.width[k] * 0.5 + 0.6))


def build_separator(collide=False):
    """The low precast separator between the Dock Road and the gravel yard:
    wheeled cars keep to the road, hover cars enter the yard at its mouths."""
    a, b = separator_span()
    ia, ib = I(a), I(b)
    T_ = 0.7
    count = 0
    i = ia
    while i < ib:
        j = min(ib, i + (2 if (LAP.s[i] - LAP.separator[0] < layout.SEP_TAPER or LAP.separator[1] - LAP.s[i] < layout.SEP_TAPER + 2) else 6))
        if collide:
            pts = []
            for k, ext in ((i, -0.03), (j, 0.03)):
                o = sep_off(k)
                base = LAP.point(k, -o, 0.0)[2]
                (x, y), (lx, ly) = LAP.xy[k], LAP.left[k]
                tx, ty = LAP.tangent[k]
                x, y = x + tx * ext, y + ty * ext
                for lat in (o - 0.02, o + 0.7):
                    for z in (base - 1.5, base + COL_H):
                        pts.append((x - lx * lat, y - ly * lat, z))
            kit.convex_object("wall_separator_%03d-convcolonly" % count, pts)
        else:
            wb = mb("s%02d_wall" % sector_of_index(i), "wall_concrete")
            for k0, k1 in ((i, j),):
                q = []
                for k, lat_add, zt in ((k0, 0.0, 0.0), (k1, 0.0, 0.0)):
                    pass
                o0 = sep_off(k0)
                o1 = sep_off(k1)
                P = lambda k, o, z: (LAP.xy[k][0] - LAP.left[k][0] * o, LAP.xy[k][1] - LAP.left[k][1] * o,
                                     LAP.point(k, -o, 0.0)[2] + z)
                faces = [([P(k0, o0, -0.15), P(k1, o1, -0.15), P(k1, o1, 0.8), P(k0, o0, 0.8)], 1, 0.15),
                         ([P(k0, o0, 0.8), P(k1, o1, 0.8), P(k1, o1 + T_, 0.8), P(k0, o0 + T_, 0.8)], 0, 0.95),
                         ([P(k0, o0 + T_, -0.15), P(k1, o1 + T_, -0.15), P(k1, o1 + T_, 0.8), P(k0, o0 + T_, 0.8)], -1, 0.05)]
                lx, ly = LAP.left[k0]
                for qq, d, kind in faces:
                    want = (lx * d, ly * d, 0.0) if d else (0, 0, 1)
                    uvs = [(LAP.s[k0], 0.0), (LAP.s[k0] + (k1 - k0) * LAP.step, 0.0),
                           (LAP.s[k0] + (k1 - k0) * LAP.step, 0.95), (LAP.s[k0], 0.95)]
                    qq, uvs = kit.oriented(qq, want, uvs)
                    wb.poly(qq, uvs, False, None, [(1.0, 1.0, kind, 1.0)] * 4)
            for k in (ia, ib):
                if (k == i and k == ia) or (k == j and k == ib):
                    o = sep_off(k)
                    P = lambda oo, z: (LAP.xy[k][0] - LAP.left[k][0] * oo, LAP.xy[k][1] - LAP.left[k][1] * oo,
                                       LAP.point(k, -oo, 0.0)[2] + z)
                    qq = [P(o, -0.15), P(o + T_, -0.15), P(o + T_, 0.8), P(o, 0.8)]
                    tg = LAP.tangent[k]
                    want = (-tg[0], -tg[1], 0) if k == ia else (tg[0], tg[1], 0)
                    qq, uvs = kit.oriented(qq, want, [(0, 0), (T_, 0), (T_, 0.95), (0, 0.95)])
                    wb.poly(qq, uvs, False, None, [(1.0, 1.0, 0.95, 1.0)] * 4)
        count += 1
        i = j
    return count


# --------------------------------------------------------------------------
# Pavements, ground, the pit, the covered stretches
# --------------------------------------------------------------------------
FRONT = {}   # (i, side) -> frontage offset, filled by district.py


def pavement_width(i, side):
    return FRONT.get((i, side), 3.0)


def build_pavements():
    for i, j in VIS:
        sec = sector_of_index(i)
        for side in (1, -1):
            if shortcuts.is_open(i, side) or shortcuts.is_open(j, side):
                continue
            if in_alley(LAP.s[i]) or in_alley(LAP.s[j]):
                continue
            pb = mb("s%02d_ground" % sec, "ground", smooth=True)
            oi = LAP.wall_offset(i, side) + WALL_T
            oj = LAP.wall_offset(j, side) + WALL_T
            wi, wj = pavement_width(i, side), pavement_width(j, side)
            zi, zj = pave_z(i, side), pave_z(j, side)
            (xi, yi), (lxi, lyi) = LAP.xy[i], LAP.left[i]
            (xj, yj), (lxj, lyj) = LAP.xy[j], LAP.left[j]
            P = lambda x, y, lx, ly, o, z: (x + lx * side * o, y + ly * side * o, z)
            q = [P(xi, yi, lxi, lyi, oi, zi), P(xj, yj, lxj, lyj, oj, zj),
                 P(xj, yj, lxj, lyj, oj + wj, zj), P(xi, yi, lxi, lyi, oi + wi, zi)]
            if any(pit_depth(p[0], p[1]) > 0 for p in q):
                continue
            cols = [(0.0, 0.35, 0.15, 1.0), (0.0, 0.35, 0.15, 1.0), (0.0, 1.0, 0.15, 1.0), (0.0, 1.0, 0.15, 1.0)]
            uvs = [(p[0], p[1]) for p in q]
            q, uvs, cols = kit.oriented(q, (0, 0, 1), uvs, cols)
            pb.poly(q, uvs, None, None, cols)


BOUNDS = (-420.0, 1500.0, -560.0, 760.0)


def build_ground():
    """The yard level everywhere the halls and roads leave open: an 8 m grid
    (phones 12 m) near the roads, coarser away from them; cells are dropped
    where a hall stands, vertices pushed under the roads."""
    fine = 8.0 if HI else 12.0
    coarse = 8.0 if HI else 24.0
    push = 0.5 if HI else 2.8
    x0, x1, y0, y1 = BOUNDS
    cache = {}

    def vert(x, y):
        key = (round(x, 2), round(y, 2))
        if key in cache:
            return cache[key]
        clear = road_clear(x, y)
        if clear > (420.0 if HI else 230.0):
            v = (-50.0, 0.15, clear)
        else:
            h = ground_h(x, y)
            if clear < push and pit_depth(x, y) == 0.0:
                h -= 0.8
            cap = shortcuts.ground_cap(x, y)
            if cap is not None:
                h = min(h, cap - 0.08)
            v = (h + 0.08, ZONE_KIND(x, y), clear)
        cache[key] = v
        return v

    def quad(xa, ya, c):
        cx, cy = xa + c / 2, ya + c / 2
        if CELL_BLOCKED(cx, cy, c) or terrain.water(cx, cy):
            return
        vs = [vert(xa, ya), vert(xa + c, ya), vert(xa + c, ya + c), vert(xa, ya + c)]
        hs = [v[0] for v in vs]
        if min(hs) < -40.0:
            return
        kind = vert(xa, ya)[1]
        g = mb("s%02d_ground" % sector_at(cx, cy), "ground", smooth=True)
        pts = [(xa, ya, hs[0]), (xa + c, ya, hs[1]), (xa + c, ya + c, hs[2]), (xa, ya + c, hs[3])]
        g.poly(pts, [(p[0], p[1]) for p in pts], None, None, [(0.0, 1.0, kind, 1.0)] * 4)

    nx, ny = int((x1 - x0) / coarse), int((y1 - y0) / coarse)
    k = int(round(coarse / fine))
    for gy in range(ny):
        for gx in range(nx):
            xa, ya = x0 + gx * coarse, y0 + gy * coarse
            if k > 1 and road_clear(xa + coarse / 2, ya + coarse / 2) < coarse + 4.0:
                for a in range(k):
                    for c in range(k):
                        quad(xa + a * fine, ya + c * fine, fine)
            else:
                quad(xa, ya, coarse)


def ZONE_KIND(x, y):
    """ground shader COLOR.b: 0.15 verge by the road, else terrain.py's kind."""
    if road_clear(x, y) < 3.0:
        return 0.15
    return terrain.kind(x, y)


def CELL_BLOCKED(x, y, cell):
    return district.cell_blocked(x, y, cell) if district is not None else False


def build_pit():
    """The loading pit's walls (concrete) and floor, both sides of the bridge,
    and the bridge's steel girders under the road edges."""
    if not PIT:
        return
    i = PIT["i"]
    sec = sector_of_index(i)
    wb = mb("s%02d_wall" % sec, "wall_concrete")
    gb = mb("s%02d_ground" % sec, "ground", smooth=True)
    cx, cy = PIT["c"]
    t = PIT["t"]
    lft = (-t[1], t[0])
    A, B_, D = PIT["along"], PIT["across"], PIT["depth"]
    top = LAP.h[i]
    floor = top - D
    W = lambda a, b, z: (cx + t[0] * a + lft[0] * b, cy + t[1] * a + lft[1] * b, z)
    for side in (1, -1):
        b0 = side * (LAP.wall_offset(i, side) + WALL_T + 0.05)
        b1 = side * B_
        # floor
        q = [W(-A, b0, floor), W(A, b0, floor), W(A, b1, floor), W(-A, b1, floor)]
        q, uvs = kit.oriented(q, (0, 0, 1), [(p[0], p[1]) for p in q])
        gb.poly(q, uvs, None, None, [(0.0, 1.0, 0.55, 1.0)] * 4)
        # the four walls (faces into the pit)
        for (pa, pb_, want) in (((-A, b0), (A, b0), (lft[0] * side, lft[1] * side, 0)),
                                ((A, b1), (-A, b1), (-lft[0] * side, -lft[1] * side, 0)),
                                ((-A, b1), (-A, b0), (t[0], t[1], 0)), ((A, b0), (A, b1), (-t[0], -t[1], 0))):
            q = [W(pa[0], pa[1], floor), W(pb_[0], pb_[1], floor), W(pb_[0], pb_[1], top + 0.15), W(pa[0], pa[1], top + 0.15)]
            ln = math.hypot(pb_[0] - pa[0], pb_[1] - pa[1])
            q, uvs = kit.oriented(q, want, [(0, floor), (ln, floor), (ln, top), (0, top)])
            wb.poly(q, uvs, False, None, [(1.0, 1.0, 0.05, 1.0)] * 4)
    # the steel plate bridge's girders, both road edges
    for side in (1, -1):
        for k in range(-5, 6):
            ii = (i + k) % N
            o = LAP.wall_offset(ii, side) + WALL_T * 0.5
            p = LAP.point(ii, side * o, 0.0)
            M = kit.frame((p[0], p[1], p[2] - 1.3), LAP.tangent[ii])
            wall_box(wb, M, -1.0, 1.0, -0.35, 0.35, 0.0, 1.2, top=False)


def build_roofs():
    """The gallery on the Ridge Descent: a roof slab on piers (stage 1)."""
    if district is not None and hasattr(district, "build_roofs"):
        district.build_roofs()
        return
    for a, b in LAP.low_roofs:
        idx = [i for i in range(N) if in_span(LAP.s[i], (a, b))]
        for i in idx[:-1]:
            j = (i + 1) % N
            sec = sector_of_index(i)
            wb = mb("s%02d_wall" % sec, "wall_concrete")
            wi = max(LAP.wall_offset(i, 1), LAP.wall_offset(i, -1)) + 1.5
            wj = max(LAP.wall_offset(j, 1), LAP.wall_offset(j, -1)) + 1.5
            P2 = lambda k, o, z: (LAP.xy[k][0] + LAP.left[k][0] * o, LAP.xy[k][1] + LAP.left[k][1] * o, z)
            zi, zj = LAP.h[i] + ROOF_Z, LAP.h[j] + ROOF_Z
            q = [P2(i, -wi, zi), P2(j, -wj, zj), P2(j, wj, zj), P2(i, wi, zi)]
            q, uvs = kit.oriented(q, (0, 0, -1), [(LAP.s[i], 0), (LAP.s[i] + 2, 0), (LAP.s[i] + 2, 14), (LAP.s[i], 14)])
            wb.poly(q, uvs, False, None, [(1.0, 0.7, 0.55, 0.0)] * 4)
            q = [P2(i, -wi, zi + 0.8), P2(j, -wj, zj + 0.8), P2(j, wj, zj + 0.8), P2(i, wi, zi + 0.8)]
            q, uvs = kit.oriented(q, (0, 0, 1), [(LAP.s[i], 0), (LAP.s[i] + 2, 0), (LAP.s[i] + 2, 14), (LAP.s[i], 14)])
            wb.poly(q, uvs, False, None, [(1.0, 0.7, 0.95, 1.0)] * 4)
        s = a
        while s <= b:
            i = I(s)
            M = frame_at(i, 0.0)
            M.translation.z = LAP.h[i]
            sec = sector_of_index(i)
            wb = mb("s%02d_wall" % sec, "wall_concrete")
            for side in (1, -1):
                o = LAP.wall_offset(i, side) + WALL_T + 0.6
                wall_box(wb, M, -0.3, 0.3, side * o - 0.3, side * o + 0.3, -0.3, ROOF_Z + 0.8, top=False)
            s += 12.0


# --------------------------------------------------------------------------
# Paint: the start line and the grid boxes
# --------------------------------------------------------------------------
def paint_quad(b, i, x0, x1, y0, y1, lift=0.012, kind=0.0):
    M = frame_at(i, 0.0)

    def P(x, y):
        p = tr(M, (x, y, 0.0))
        ii = I(LAP.s[i] + x)
        z = LAP.point(ii, y, lift)[2]
        return (p.x, p.y, z)
    q = [P(x0, y0), P(x1, y0), P(x1, y1), P(x0, y1)]
    b.poly(q, [(0, 0), (1, 0), (1, 1), (0, 1)], True, None, [(kind, 1.0, 0.0, 1.0)] * 4)


def build_paint():
    pb = mb("s%02d_paint" % sector_of_index(0), "road_paint", smooth=False)
    w = LAP.width[0] / 2 - 0.3
    squares = int(2 * w / 0.8)
    for row in range(2):
        for c in range(squares):
            if (c + row) % 2:
                continue
            paint_quad(pb, 0, row * 0.8, row * 0.8 + 0.8, -w + c * (2 * w / squares), -w + (c + 1) * (2 * w / squares), 0.014)
    paint_quad(pb, 0, -0.6, -0.15, -w, w, 0.013)
    for g in range(12):
        s = -(4.0 + g * 8.0) - (0.0 if g % 2 == 0 else 4.0)
        lat = 3.4 if g % 2 == 0 else -3.4
        ii = I(s)
        b = mb("s%02d_paint" % sector_of_index(ii), "road_paint", smooth=False)
        for (x0, x1, y0, y1) in ((0.0, 0.18, lat - 1.3, lat + 1.3), (-2.4, 0.0, lat + 1.12, lat + 1.3),
                                 (-2.4, 0.0, lat - 1.3, lat - 1.12)):
            paint_quad(b, ii, x0, x1, y0, y1, 0.014)


# --------------------------------------------------------------------------
# Spawns, gates, cameras, lines
# --------------------------------------------------------------------------
CAM_SPOTS = [  # (s it looks at, side, metres beyond the barrier, height)
    (-55.0, 1, 8.0, 9.0), (330.0, -1, 12.0, 10.0), (560.0, -1, 10.0, 12.0), (830.0, 1, 8.0, 14.0),
    (1100.0, -1, 8.0, 14.0), (1370.0, 1, 8.0, 14.0), (1700.0, -1, 10.0, 16.0), (2050.0, 1, 14.0, 12.0),
    (2340.0, 1, 10.0, 10.0), (2540.0, 1, 12.0, 10.0), (2900.0, 1, 10.0, 12.0), (3540.0, 1, 12.0, 10.0),
    (3720.0, 1, 10.0, 9.0),
]


def place_empties():
    """The grid: twelve slots two by two, 8 m rows, the pole 4 m behind the line."""
    for g in range(12):
        s = -(4.0 + g * 8.0) - (0.0 if g % 2 == 0 else 4.0)
        lat = 3.4 if g % 2 == 0 else -3.4
        i = I(s)
        p = LAP.point(i, lat, 0.05)
        kit.empty_object("spawn_%02d" % g, p, (LAP.tangent[i][0], LAP.tangent[i][1], 0))
    for k, s in enumerate(LAP.gates):
        i = I(s)
        p = LAP.point(i, 0, 0.0)
        kit.empty_object("gate_%02d" % k, p, (LAP.tangent[i][0], LAP.tangent[i][1], 0))
    cams = []
    for k, (s, side, beyond, hgt) in enumerate(CAM_SPOTS):
        i = I(s + 25.0 * (1 if k else 0))
        o = LAP.wall_offset(i, side) + WALL_T + beyond
        p = LAP.point(i, side * o, 0.0)
        p = (p[0], p[1], max(LAP.h[i], ground_h(p[0], p[1])) + hgt)
        t = LAP.point(I(s), 0.0, 0.8)
        kit.empty_object("cam_%02d" % k, p, (t[0] - p[0], t[1] - p[1], t[2] - p[2]))
        cams.append((p, s))
    return cams


district = None


def build(variant):
    global HI, N_SECTORS, VIS, district
    HI = variant == "high"
    N_SECTORS = 12 if HI else 8
    kit.BUILDERS.clear(); kit.MATS.clear()
    FRONT.clear()

    bpy.ops.wm.read_factory_settings(use_empty=True)
    setup_pit()
    district = None
    terrain.init(sys.modules[__name__])
    # the shortcuts' floors follow the hillside, so they come after the terrain
    shortcuts.setup(sys.modules[__name__])
    VIS = vis_pairs()
    if STAGE >= 2:
        import importlib
        import valley as _v
        importlib.reload(_v)
        district = _v
        district.init(sys.modules[__name__])
        terrain.CARVE.append(district.stream_depth)
        terrain._BASE.clear(); terrain._CACHE.clear()
    terrain.build_features()
    if district is not None:
        district.build_valley()
    shortcuts.build(sys.modules[__name__])
    build_road()
    build_walls()
    build_separator()
    build_pavements()
    terrain.build_ground()
    terrain.build_terraces()
    terrain.build_river()
    terrain.build_far_ridges()
    build_pit()
    build_roofs()
    build_paint()
    collision_walls()
    cams = place_empties()
    objs = []
    for name, b in kit.BUILDERS.items():
        o = kit.to_object(b, collision=name.endswith("colonly"))
        if o is not None:
            objs.append(o)
    kit.line_object("line_centre", [LAP.point(i, 0.0, 0.0) for i in range(N)])
    kit.line_object("line_race", [LAP.point(i, float(RACE[i]), 0.0) for i in range(N)])
    tris = {}
    total = 0
    for o in objs:
        if "colonly" in o.name:
            continue
        t = sum(len(p.vertices) - 2 for p in o.data.polygons)
        total += t
        key = o.name.split("_", 1)[1] if o.name[0] == "s" and o.name[1:3].isdigit() else o.name
        tris[key] = tris.get(key, 0) + t
    print("VARIANT", variant, "visual triangles", total, "objects", len(objs))
    for k, v in sorted(tris.items(), key=lambda kv: -kv[1])[:30]:
        print("   %-28s %8d" % (k, v))
    name = "track.glb" if HI else "track_low.glb"
    path = os.path.join(OUT, name)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_yup=True, export_apply=False,
                              export_vertex_color="ACTIVE", export_all_vertex_colors=False,
                              export_normals=True, export_tangents=False, export_materials="EXPORT",
                              export_image_format="NONE", use_mesh_edges=True, export_cameras=False,
                              export_lights=False, export_extras=False)
    print("wrote", path, os.path.getsize(path) // 1024, "KB")
    if HI and district is not None:
        district.write_extras(OUT)
    return cams


def write_place_data():
    data = {
        "sections": [[nm, round(a, 2), round(b, 2)] for nm, a, b in LAP.sections],
        "hover_lanes": [[LAP.hover_span[0], LAP.hover_span[1], "right", "gravel_"]],
        "updraft_gap": list(LAP.updraft_gap),
        "low_roofs": [list(r) for r in LAP.low_roofs],
        "wheeled_sector": list(LAP.wheeled),
        "switchbacks": list(LAP.switchbacks),
        "sprint": list(LAP.sprint),
        "gates": LAP.gates,
        "lamps": [],
        "shortcuts": shortcuts.place_data(),
    }
    with open(os.path.join(HERE, "place_data.json"), "w") as f:
        json.dump(data, f)
    print("wrote place_data.json")


for v in VARIANTS:
    build(v)
write_place_data()
print("length %.2f m, samples %d" % (L, N))
