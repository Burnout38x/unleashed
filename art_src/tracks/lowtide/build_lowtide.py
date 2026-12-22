"""Builds Lowtide Quarter (the street circuit) in Blender and exports it.

blender -b --factory-startup --python build_lowtide.py -- [high|low|both]

Writes G/tracks/lowtide/track.glb (desktop) and track_low.glb (phones) and
place_data.json (lamps, sections, probes) for the place script and the light
map. Everything comes from layout.py (the lap), city.py (the twelve street
blocks) and props.py (street furniture); nothing is hand placed.

Names follow DESIGN.md section 9:
  - collision: road_asphalt-colonly (between the edge lines), road_shoulder
    (gutter and kerbs), road_runoff (escape asphalt), gravel_trambed (the old
    tram bed, the hover lane), road_pitlane; the barriers are convex pieces
    wall_barrier_NNNN-convcolonly (box segments, never a single sided mesh);
    the underpass roof wall_roof_NN-convcolonly
  - visual meshes per sector: sNN_<part>[_near]; _near parts fade at the
    tier's draw distance
  - empties spawn_00..11, gate_00.., cam_00..; edge loops line_centre, line_race
Vertex colour: see each shader's header in G/tracks/lowtide/shaders/.
Map coordinates: x east, y north, z up (= Blender). Godot gets (x, z, -y).
"""
import bpy, os, sys, math, json, random
from mathutils import Vector, Matrix, kdtree
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import layout, palette, kit, shortcuts
from kit import mb, tr, box, cyl, beam, tube, quad_m, wall_box

ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
OUT = os.path.join(ROOT, "games", "unleashed", "tracks", "lowtide")
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else ["both"]
VARIANTS = ["high", "low"] if ("both" in ARGS or not ARGS) else [a for a in ARGS if a in ("high", "low")]
STAGE = 3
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
COL_H = 4.2          # collision barrier height (the debris fence is 3.5 m above the road)
SH = layout.SHOULDER
PAVE_UP = 0.15       # kerb height of the pavements behind the barriers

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


# --------------------------------------------------------------------------
# Heights of the city: the ground follows the street it stands on
# --------------------------------------------------------------------------
def ref_height(i):
    s = LAP.s[i]
    h = LAP.h[i]
    if in_span(s, LAP.deck):
        return 2.0
    if in_span(s, LAP.cutting):
        return max(h, 2.0)
    return h


REF = np.array([ref_height(i) for i in range(N)])
XY = np.array(LAP.xy)


def ground_h(x, y):
    """Street level at (x, y): a blend of the nearest streets' levels."""
    pts = KD.find_n((x, y, 0.0), 10)
    num = 0.0
    den = 0.0
    for co, i, d in pts:
        w = 1.0 / (d * d + 4.0)
        num += REF[i] * w
        den += w
    return num / den


def pave_z(i, side):
    """Pavement level behind the barrier at sample i."""
    lat = side * (LAP.wall_offset(i, side) + WALL_T)
    road = LAP.point(i, lat, 0.0)[2]
    return max(road, REF[i]) + PAVE_UP if not in_span(LAP.s[i], LAP.deck) else road


# --------------------------------------------------------------------------
# Zones of the map (water, park, squares)
# --------------------------------------------------------------------------
CANAL = (649.0, 661.0, 492.0, 640.0)     # x0, x1, y0, y1 (the lock)


def is_water(x, y):
    if CANAL[0] <= x <= CANAL[1] and CANAL[2] <= y <= CANAL[3]:
        return True
    if 640 <= x <= 676 and 540 <= y <= 610:   # the lock basin, north of the road
        return True
    if x > 470 and 205 < y < 462:
        return True
    if x > 1092 and 120 < y < 640:
        return True
    return False


# --------------------------------------------------------------------------
# The road: surface, gutters, kerbs, run off, tram bed
# --------------------------------------------------------------------------
def kerb_mask():
    k = np.abs(np.array(LAP.kappa_smooth))
    m = (k > 1.0 / 60.0).astype(float)
    m = np.maximum(m, np.roll(m, 4))
    out = m.copy()
    for _ in range(3):
        out = (np.roll(out, 1) + np.roll(out, -1) + out) / 3
    # the chicane gets bolted kerbs its whole length
    for i in range(N):
        if in_span(LAP.s[i], (layout.WHEELED[0] - 4, layout.WHEELED[1] + 4)):
            out[i] = max(out[i], 1.0)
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
    """1 in the 120 m before a slow corner and through its entry, fading out
    after the apex: where rubber and tyre streaks build up."""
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
        for c in (4, 3, 2):
            if i + c > N:
                continue
            ok = all(k[(i + t) % N] < 1 / 900.0 and KERB[(i + t) % N] < 0.01 for t in range(c + 1))
            if ok:
                for arr in (LAP.h, LAP.width, LAP.tram, LAP.runoff_l, LAP.runoff_r):
                    a0, a1 = arr[i % N], arr[(i + c) % N]
                    for t in range(1, c):
                        if abs(arr[(i + t) % N] - (a0 + (a1 - a0) * t / c)) > 0.01:
                            ok = False
            if ok:
                st = c
                break
        out.append((i, (i + st) % N))
        i += st
    return out


VIS = []


def road_colour(i, lat):
    """road shader: r = half width / 16, g = setts weight, b = paint flags, a = 1."""
    s = LAP.s[i]
    setts = 1.0 if in_span(s, (330.0, 520.0)) and abs(lat) <= LAP.width[i] * 0.5 + 0.01 else 0.0
    # paint: 0.25 = edge lines only, 0.5 = edge lines and dashed centre
    flags = 0.5 if (LAP.width[i] >= 14.0 and not in_span(s, (layout.WHEELED[0] - 20, layout.WHEELED[1] + 10))) else 0.25
    return (LAP.width[i] / 32.0, setts, flags, 0.0 if in_span(s, LAP.tunnel) else 1.0)


def build_road():
    col_asph = mb("road_asphalt-colonly", "road_asphalt", smooth=True)
    col_sh = mb("road_shoulder-colonly", "road_shoulder", smooth=True)
    col_ro = mb("road_runoff-colonly", "road_runoff", smooth=True)
    col_tram = mb("gravel_trambed-colonly", "gravel_trambed", smooth=True)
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
        if colfun:
            cols = [colfun(i, a_i), colfun(j, a_j), colfun(j, c_j), colfun(i, c_i)]
        else:
            cols = None
        uv2 = None
        if b.mat == "road_asphalt":
            # UV2: the racing line's offset and the braking zone weight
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
            # gutter / kerb strip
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
            # run off: from the gutter to the barrier (or to the tram bed)
            ri = LAP.runoff_l[i] if side > 0 else LAP.runoff_r[i]
            rj = LAP.runoff_l[j] if side > 0 else LAP.runoff_r[j]
            e_i, e_j = wi + SH, wj + SH
            if visual:
                road = mb("s%02d_road" % sec, "road_asphalt", smooth=True)
                if HI or kerb:
                    strip(road, i, j, side * e_i, side * (e_i + ri), side * e_j, side * (e_j + rj), colfun=road_colour)
                else:
                    # phones: gutter and run off in one flat strip
                    strip(road, i, j, side * wi, side * (e_i + ri), side * wj, side * (e_j + rj), colfun=road_colour)
            if collide:
                strip(col_ro, i, j, side * e_i, side * (e_i + ri), side * e_j, side * (e_j + rj))
            if side < 0 and (LAP.tram[i] > 0.01 or LAP.tram[j] > 0.01):
                t0i, t0j = e_i + ri, e_j + rj
                t1i, t1j = t0i + LAP.tram[i], t0j + LAP.tram[j]
                if visual:
                    tb = mb("s%02d_ground" % sec, "ground", smooth=True)
                    strip(tb, i, j, -t0i, -t1i, -t0j, -t1j, la=(0.0, 0.0), lc=(0.0, 0.0),
                          colfun=lambda ii, lat: (0.0, 1.0, 0.35, 1.0))
                if collide:
                    strip(col_tram, i, j, -t0i, -t1i, -t0j, -t1j)

    for i in range(N):
        segment(i, (i + 1) % N, False, True)
    for i, j in VIS:
        segment(i, j, True, False)


# --------------------------------------------------------------------------
# Barriers: visual precast units and convex collision pieces
# --------------------------------------------------------------------------
def wall_kind(i, side):
    """wall shader COLOR.b: 0.05 bare concrete, 0.15 red and white (corners),
    0.25 navy and white (pit and grid), 0.35 retaining wall, 0.45 quay stone,
    0.55 tunnel wall, 0.65 parapet (deck), 0.95 top and back (unpainted)."""
    s = LAP.s[i]
    if in_span(s, LAP.tunnel):
        return 0.55
    if abs(LAP.kappa_smooth[i]) > 1 / 80.0 or KERB[i] > 0.5:
        return 0.15
    if in_span(s, (2860.0, 300.0)):
        return 0.25
    if in_span(s, LAP.deck):
        return 0.65
    return 0.05


def wall_top(i, side):
    """Height above the barrier base of its visual top: retaining walls in the
    cutting rise to the street above."""
    base = LAP.point(i, side * LAP.wall_offset(i, side), 0.0)[2]
    s = LAP.s[i]
    top = WALL_H
    if in_span(s, LAP.cutting) or in_span(s, LAP.tunnel):
        top = max(top, REF[i] + PAVE_UP + 1.0 - base)
    return top


def build_walls():
    """Visual barrier per sector; collision as convex pieces, merged along
    straight runs so the face has no seams to catch on."""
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
            if HI and not tall:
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
                c = (1.0, 1.0, k_here, 0.0 if in_span(LAP.s[i], LAP.tunnel) else 1.0)
                n_lat, n_z = -(c_i[1] - a_i[1]), (c_i[0] - a_i[0])
                lx, ly = LAP.left[i]
                want = (side * lx * n_lat, side * ly * n_lat, n_z)
                q, uvs = kit.oriented(q, want, uvs)
                wb.poly(q, uvs, False, None, [c] * 4)
                va = vc
            # an end cap where the barrier stops at a shortcut's gap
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
                top = base + max(COL_H, wall_top(kk, side) + 0.3)
                for lat in (wo - 0.02, wo + WALL_T + 0.6):
                    for z in (base - 1.5, top):
                        pts.append((x + lx * side * lat, y + ly * side * lat, z))
            kit.convex_object("wall_barrier_%04d-convcolonly" % count, pts)
            count += 1
            i = j
    # the underpass roof: no Updraft under it
    a, b = LAP.tunnel
    k = 0
    s = a
    while s < b:
        s1 = min(b, s + 20.0)
        pts = []
        for ss in (s, s1):
            ii = I(ss)
            w = LAP.wall_offset(ii, 1) + 1.0
            for lat in (-w, w):
                for z in (TUNNEL_ROOF, TUNNEL_ROOF + 1.0):
                    p = LAP.point(ii, lat, 0.0)
                    pts.append((p[0], p[1], z))
        kit.convex_object("wall_roof_%02d-convcolonly" % k, pts)
        k += 1
        s = s1
    print("collision: %d barrier pieces, %d roof pieces" % (count, k))


TUNNEL_ROOF = 6.2


# --------------------------------------------------------------------------
# Pavements behind the barriers, ground and water
# --------------------------------------------------------------------------
FRONT = {}   # (i, side) -> frontage offset, filled by city.py


def pavement_width(i, side):
    return FRONT.get((i, side), 3.0)


def build_pavements():
    """From the barrier's back face to the building line: paving at kerb
    height, with a kerb face down to the road where the barrier stops."""
    for i, j in VIS:
        s = LAP.s[i]
        if in_span(s, LAP.deck):
            continue
        sec = sector_of_index(i)
        for side in (1, -1):
            if shortcuts.is_open(i, side) or shortcuts.is_open(j, side):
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
            # UV in world metres (paving); colour: g = grime near the barrier, b = kind 0.15 paving
            cols = [(0.0, 0.35, 0.15, 1.0), (0.0, 0.35, 0.15, 1.0), (0.0, 1.0, 0.15, 1.0), (0.0, 1.0, 0.15, 1.0)]
            uvs = [(p[0], p[1]) for p in q]
            q, uvs, cols = kit.oriented(q, (0, 0, 1), uvs, cols)
            pb.poly(q, uvs, None, None, cols)


def build_ground():
    """The street level everywhere the buildings and roads leave open: an
    8 m grid (phones 12 m) near the roads (fine enough that no cell spans a carriageway),
    coarser cells (phones: 24 m) away from them; cells are dropped where a
    building stands, vertices pushed under the roads, water cells go below
    the harbour surface."""
    fine = 8.0 if HI else 12.0
    coarse = 8.0 if HI else 24.0
    push = 0.5 if HI else 2.8
    x0, x1, y0, y1 = -330.0, 1330.0, -300.0, 900.0
    cache = {}

    def vert(x, y):
        key = (round(x, 2), round(y, 2))
        if key in cache:
            return cache[key]
        if is_water(x, y):
            v = (-1.6, 0.55, 1e9)
        else:
            clear = road_clear(x, y)
            if clear > (420.0 if HI else 230.0):
                v = (-50.0, 0.15, clear)
            else:
                h = ground_h(x, y)
                if clear < push:
                    h -= 0.8
                cap = shortcuts.ground_cap(x, y)
                if cap is not None:
                    h = min(h, cap - 0.08)
                v = (h + 0.08, ZONE_KIND(x, y), clear)
        cache[key] = v
        return v

    def quad(xa, ya, c):
        cx, cy = xa + c / 2, ya + c / 2
        if CELL_BLOCKED(cx, cy, c) or shortcuts.drop_cell(xa, ya, c):
            return
        vs = [vert(xa, ya), vert(xa + c, ya), vert(xa + c, ya + c), vert(xa, ya + c)]
        hs = [v[0] for v in vs]
        if max(hs) < -1.0 or min(hs) < -40.0:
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
    return city.zone_kind(x, y) if city else 0.15


def CELL_BLOCKED(x, y, cell):
    return city.cell_blocked(x, y, cell) if city else False


def build_water():
    """Harbour, lock and canal surfaces (one material) and the quay walls."""
    w = mb("water", "water", smooth=False)
    rects = [(470, 1330, 205, 462), (1092, 1330, 120, 640), (CANAL[0], CANAL[1], CANAL[2], CANAL[3]),
             (640, 676, 540, 610), (470, 1330, -300, 205)]
    for k, (xa, xb, ya, yb) in enumerate(rects):
        z = 0.0 if k != 2 and k != 3 else 0.6
        if k == 4:
            continue   # the docks (land) south of the basin
        steps = 6 if HI else 3
        for a in range(steps):
            for c in range(steps):
                ax = xa + (xb - xa) * a / steps; bx = xa + (xb - xa) * (a + 1) / steps
                ay = ya + (yb - ya) * c / steps; by = ya + (yb - ya) * (c + 1) / steps
                pts = [(ax, ay, z), (bx, ay, z), (bx, by, z), (ax, by, z)]
                w.poly(pts, [(p[0], p[1]) for p in pts], False, None, [(0.0, 1.0, 0.0, 1.0)] * 4)


# --------------------------------------------------------------------------
# Structures: the Skyline Deck, the underpass, the Lock Bridge
# --------------------------------------------------------------------------
def build_deck():
    """The viaduct over the rail yard: fascia beams under both road edges,
    the soffit and piers every 24 m down to the yard (2.0 m)."""
    a, b = LAP.deck
    idx = [i for i in range(N) if in_span(LAP.s[i], (a, b))]
    for i in idx[:-1]:
        j = (i + 1) % N
        sec = sector_of_index(i)
        wb = mb("s%02d_wall" % sec, "wall_concrete")
        for side in (1, -1):
            oi = LAP.wall_offset(i, side) + WALL_T
            oj = LAP.wall_offset(j, side) + WALL_T
            zi = LAP.point(i, side * oi, 0)[2]; zj = LAP.point(j, side * oj, 0)[2]
            di = max(2.0 - 0.3, zi - 1.6) if zi - 2.0 > 2.2 else 1.6
            dj = max(2.0 - 0.3, zj - 1.6) if zj - 2.0 > 2.2 else 1.6
            P = lambda k, o, z: (LAP.xy[k][0] + LAP.left[k][0] * side * o, LAP.xy[k][1] + LAP.left[k][1] * side * o, z)
            q = [P(i, oi, di), P(j, oj, dj), P(j, oj, zj - 0.3), P(i, oi, zi - 0.3)]
            uvs = [(LAP.s[i], di), (LAP.s[i] + 2, dj), (LAP.s[i] + 2, zj), (LAP.s[i], zi)]
            q, uvs = kit.oriented(q, (side * LAP.left[i][0], side * LAP.left[i][1], 0.0), uvs)
            wb.poly(q, uvs, False, None, [(1.0, 0.8, 0.35, 1.0)] * 4)
        # soffit
        oi_l, oi_r = LAP.wall_offset(i, 1) + WALL_T, LAP.wall_offset(i, -1) + WALL_T
        oj_l, oj_r = LAP.wall_offset(j, 1) + WALL_T, LAP.wall_offset(j, -1) + WALL_T
        zi = LAP.h[i] - 1.6; zj = LAP.h[j] - 1.6
        if zi < 2.2:
            continue
        P2 = lambda k, o, z: (LAP.xy[k][0] + LAP.left[k][0] * o, LAP.xy[k][1] + LAP.left[k][1] * o, z)
        q = [P2(i, oi_l, zi), P2(j, oj_l, zj), P2(j, -oj_r, zj), P2(i, -oi_r, zi)]
        uvs = [(LAP.s[i], 0), (LAP.s[i] + 2, 0), (LAP.s[i] + 2, 14), (LAP.s[i], 14)]
        q, uvs = kit.oriented(q, (0, 0, -1), uvs)
        wb.poly(q, uvs, False, None, [(1.0, 0.5, 0.35, 1.0)] * 4)
    s = a + 30
    while s < b - 25:
        i = I(s)
        if LAP.h[i] - 2.0 > 3.0:
            sec = sector_of_index(i)
            wb = mb("s%02d_wall" % sec, "wall_concrete")
            M = frame_at(i, 0.0)
            M.translation.z = 2.0
            top = LAP.h[i] - 1.6 - 2.0
            for lat in (-4.0, 4.0):
                wall_box(wb, M, -0.7, 0.7, lat - 0.9, lat + 0.9, -0.5, top, uv2=None, top=False)
            wall_box(wb, M, -0.9, 0.9, -6.5, 6.5, top - 1.0, top, top=False, bottom=True)
        s += 24.0


def build_tunnel():
    """The underpass box: roof slab, LED strips and the Works Square on top;
    the walls are the barriers (retaining walls) of the cutting."""
    a, b = LAP.tunnel
    idx = [i for i in range(N) if in_span(LAP.s[i], (a, b))]
    for i in idx[:-1]:
        j = i + 1
        sec = sector_of_index(i)
        wb = mb("s%02d_wall" % sec, "wall_concrete")
        oi_l, oi_r = LAP.wall_offset(i, 1) + WALL_T, LAP.wall_offset(i, -1) + WALL_T
        oj_l, oj_r = LAP.wall_offset(j, 1) + WALL_T, LAP.wall_offset(j, -1) + WALL_T
        P2 = lambda k, o, z: (LAP.xy[k][0] + LAP.left[k][0] * o, LAP.xy[k][1] + LAP.left[k][1] * o, z)
        z = TUNNEL_ROOF
        # ceiling (faces down), unlit by the street light map (a = 0)
        q = [P2(i, -oi_r, z), P2(j, -oj_r, z), P2(j, oj_l, z), P2(i, oi_l, z)]
        uvs = [(LAP.s[i], 0), (LAP.s[i] + 2, 0), (LAP.s[i] + 2, 14), (LAP.s[i], 14)]
        q, uvs = kit.oriented(q, (0, 0, -1), uvs)
        wb.poly(q, uvs, False, None, [(1.0, 0.7, 0.55, 0.0)] * 4)
        # walls from the barrier top to the roof
        for side in (1, -1):
            oi = LAP.wall_offset(i, side); oj = LAP.wall_offset(j, side)
            zi = LAP.point(i, side * oi, 0)[2] + wall_top(i, side)
            zj = LAP.point(j, side * oj, 0)[2] + wall_top(j, side)
            q = [P2(i, side * oi, min(zi, z)), P2(j, side * oj, min(zj, z)), P2(j, side * oj, z), P2(i, side * oi, z)]
            uvs = [(LAP.s[i], 0), (LAP.s[i] + 2, 0), (LAP.s[i] + 2, 3), (LAP.s[i], 3)]
            q, uvs = kit.oriented(q, (-side * LAP.left[i][0], -side * LAP.left[i][1], 0.0), uvs)
            wb.poly(q, uvs, False, None, [(1.0, 0.8, 0.55, 0.0)] * 4)
        # the Works Square deck on top (street level paving)
        g = mb("s%02d_ground" % sec, "ground", smooth=True)
        zt = z + 0.9
        q = [P2(i, -oi_r - 3, zt), P2(j, -oj_r - 3, zt), P2(j, oj_l + 3, zt), P2(i, oi_l + 3, zt)]
        g.poly(q, [(p[0], p[1]) for p in q], None, None, [(0.0, 1.0, 0.15, 1.0)] * 4)
        # the box's outer faces down to the yard (arched viaduct walls)
        for side, oi, oj in ((1, oi_l + 3, oj_l + 3), (-1, oi_r + 3, oj_r + 3)):
            gi, gj = REF[i] - 0.5, REF[j] - 0.5
            q = [P2(i, side * oi, gi), P2(j, side * oj, gj), P2(j, side * oj, zt), P2(i, side * oi, zt)]
            uvs = [(LAP.s[i], gi), (LAP.s[i] + 2, gj), (LAP.s[i] + 2, zt), (LAP.s[i], zt)]
            q, uvs = kit.oriented(q, (side * LAP.left[i][0], side * LAP.left[i][1], 0.0), uvs)
            wb.poly(q, uvs, False, None, [(1.0, 1.0, 0.35, 1.0)] * 4)
    # portal faces
    for s in (a, b):
        i = I(s)
        sec = sector_of_index(i)
        wb = mb("s%02d_wall" % sec, "wall_concrete")
        M = frame_at(i, 0.0)
        M.translation.z = TUNNEL_ROOF
        w = LAP.wall_offset(i, 1) + WALL_T + 3
        sgn = -1 if s == a else 1
        wall_box(wb, M, -0.6 if s == a else -0.6, 0.6, -w, w, 0.0, 1.6, top=True, bottom=True)


def build_lock():
    """Lock walls (stone) along the canal and the Lock Bridge's girders."""
    wb = mb("s%02d_wall" % sector_at(655, 520), "wall_concrete")
    x0, x1, y0, y1 = CANAL
    for x in (x0, x1):
        for (ya, yb) in ((y0, 505.0), (535.0, y1)):
            z_top = ground_h(x, (ya + yb) / 2) + 0.1
            sgn = 1 if x == x0 else -1
            q = [(x, ya, -1.0), (x, yb, -1.0), (x, yb, z_top), (x, ya, z_top)]
            q = kit.oriented(q, (sgn, 0, 0))[0]
            wb.poly(q, [(p[1], p[2]) for p in q], False, None, [(1.0, 1.0, 0.45, 1.0)] * 4)
    # bridge girders under the road edges where it crosses the canal
    i = I(1007.0)
    for side in (1, -1):
        for k in range(-4, 5):
            ii = (i + k) % N
            o = LAP.wall_offset(ii, side) + WALL_T
            p = LAP.point(ii, side * o, 0.0)
            M = kit.frame((p[0], p[1], p[2] - 1.2), LAP.tangent[ii])
            wall_box(wb, M, -1.0, 1.0, -0.3, 0.3, 0.0, 1.0, top=False)


# --------------------------------------------------------------------------
# Paint geometry: start line, grid boxes, crossings, stop lines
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


def build_pitlane():
    """The pit lane behind the right hand barrier of Foundry Row (x +12 to
    +20, z -30 to -330): asphalt, a white edge line and the pit wall face.
    Closed to the lap (no entry or exit opening in the barrier yet)."""
    g = mb("s%02d_road" % sector_of_index(I(60.0)), "road_asphalt", smooth=True)
    y0, y1 = 30.0, 330.0
    for k in range(int((y1 - y0) / 10)):
        ya, yb = y0 + k * 10, y0 + (k + 1) * 10
        za, zb = ground_h(16.0, ya) + 0.13, ground_h(16.0, yb) + 0.13
        q = [(13.4, ya, za), (21.4, ya, za), (21.4, yb, zb), (13.4, yb, zb)]
        # UV: lateral metres (left of the pit lane's direction of travel, north) and distance
        uvs = [(4.0, ya), (-4.0, ya), (-4.0, yb), (4.0, yb)]
        g.poly(q, uvs, None, None, [(8.0 / 32.0, 0.0, 0.25, 1.0)] * 4)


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
    # pedestrian crossings (worn through by the cars' lines): zebra bars
    for s in (360.0, 700.0, 960.0, 1180.0, 1600.0, 2000.0, 2500.0, 3080.0):
        ii = I(s)
        b = mb("s%02d_paint" % sector_of_index(ii), "road_paint", smooth=False)
        w = LAP.width[ii] / 2 - 0.4
        n = int(2 * w / 1.0)
        for k in range(n):
            y0 = -w + k * (2 * w / n) + 0.1
            paint_quad(b, ii, 0.0, 3.0, y0, y0 + 0.5, 0.013, kind=0.5)
        paint_quad(b, ii, -1.8, -1.5, -w, w, 0.013, kind=0.5)


# --------------------------------------------------------------------------
# Spawns, gates, cameras, lines
# --------------------------------------------------------------------------
def place_empties():
    grid = [[-3.4, 4.05, -146, 0], [3.4, 4.05, -134, 0], [-3.4, 4.05, -130, 0], [3.4, 4.05, -118, 0],
            [-3.4, 4.05, -114, 0], [3.4, 4.05, -102, 0], [-3.4, 4.05, -98, 0], [3.4, 4.05, -86, 0],
            [-3.4, 4.05, -82, 0], [3.4, 4.05, -70, 0], [-3.4, 4.05, -66, 0], [3.4, 4.04, -54, 0]]
    for g, (gx, gy, gz, _yaw) in enumerate(grid):
        x, y = gx, -gz
        i, _d = nearest(x, y)
        lat = lateral(i, x, y)
        p = LAP.point(i, lat, 0.05)
        kit.empty_object("spawn_%02d" % g, (x, y, p[2]), (LAP.tangent[i][0], LAP.tangent[i][1], 0))
    for k, s in enumerate(layout.GATES):
        i = I(s)
        p = LAP.point(i, 0, 0.0)
        kit.empty_object("gate_%02d" % k, p, (LAP.tangent[i][0], LAP.tangent[i][1], 0))
    cams = [[14.0, 13.0, -150.0, 0], [-11.5, 10.0, -456.7, 290], [164.0, 10.5, -437.0, 450],
            [292.0, 10.7, -486.3, 586], [496.4, 14.5, -516.8, 850], [655.6, 11.9, -542.2, 1007],
            [895.8, 7.1, -500.9, 1250], [1013.3, 12.4, -495.9, 1407], [710.8, 7.1, -497.9, 1750],
            [342.5, 7.0, -485.6, 2104], [367.8, 4.0, -316.6, 2260], [300.0, 8.5, 44.0, 2700],
            [93.3, 5.4, 48.0, 2900]]
    for k, (gx, gy, gz, s) in enumerate(cams):
        p = (gx, -gz, gy)
        if k == 0:
            s = -55.0     # the pit roof looks back down the grid, past the gantry post
        t = LAP.point(I(s), 0.0, 0.8)
        kit.empty_object("cam_%02d" % k, p, (t[0] - p[0], t[1] - p[1], t[2] - p[2]))
    return cams


city = None
props = None


def build(variant):
    global HI, N_SECTORS, VIS, city, props
    HI = variant == "high"
    N_SECTORS = 12 if HI else 8
    kit.BUILDERS.clear(); kit.MATS.clear()
    FRONT.clear()
    VIS = vis_pairs()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    shortcuts.setup(sys.modules[__name__])
    if STAGE >= 2:
        import importlib
        import city as _city
        importlib.reload(_city)
        city = _city
        import props as _props0
        importlib.reload(_props0)
        shortcuts.install_hooks(city, _props0, kit)
        city.init(sys.modules[__name__])
        city.build_city()
    else:
        city = None
    if STAGE >= 3:
        import props as _props
        props = _props
        props.init(sys.modules[__name__])
        props.build_props()
        shortcuts.build(sys.modules[__name__])
    build_road()
    build_walls()
    build_pavements()
    build_ground()
    build_water()
    build_deck()
    build_tunnel()
    build_lock()
    build_paint()
    build_pitlane()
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
    if HI and props is not None:
        # the desktop crowd, one figure a spectator (props.CROWD): [x, y, z
        # (Godot), yaw facing the track (radians about +Y, 0 = facing +Z), standing]
        with open(os.path.join(OUT, "crowd.json"), "w") as f:
            json.dump({"about": "Desktop spectators, grandstand seats and standing crowds behind the fences "
                                "(build_lowtide.py, props.py). [x, y, z, yaw, standing]",
                       "seats": props.CROWD}, f)
        print("wrote crowd.json", len(props.CROWD), "spectators")
    return cams


def write_place_data():
    """Sections and spans for place.json and track.json (the place script and
    the post step read it)."""
    data = {
        "sections": [[nm, round(a, 2), round(b, 2)] for nm, a, b in LAP.sections],
        "hover_lanes": [[layout.HOVER_LANE[0], layout.HOVER_LANE[1], "right", "gravel_"]],
        "updraft_gap": list(layout.UPDRAFT_GAP),
        "low_roofs": [list(layout.TUNNEL)],
        "wheeled_sector": list(layout.WHEELED),
        "sprint": list(layout.SPRINT),
        "lamps": LAMPS_OUT,
        "shortcuts": shortcuts.place_data(),
    }
    with open(os.path.join(HERE, "place_data.json"), "w") as f:
        json.dump(data, f)
    print("wrote place_data.json")


LAMPS_OUT = []
for v in VARIANTS:
    build(v)
if props is not None:
    LAMPS_OUT = props.lamp_list()
write_place_data()
print("length %.2f m, samples %d" % (L, N))
