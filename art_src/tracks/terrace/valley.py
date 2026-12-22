"""Terrace Pass's landmarks and life (runs inside Blender from build_terrace.py,
stage 2): the wind masts on the ridge with their rotors, the gondola line
over the second hairpin with its pylons, stations and cabins, the mill and
its stream by the esses, the gallery as weathered concrete, the village and
the little station in the valley, the stands and the crowd at the grid and
the switchbacks, sheep on the meadows, invented sponsor boards.

Moving parts are their own objects with an origin (kit.MB.origin), listed in
place.json for place.gd: "rotors" [{name, axis (Godot), rpm}], "gondola"
{a, b (Godot), sag, period, return, cabins [{name, phase}]}.
Everything is seeded: both variants get the same valley.
"""
import math, random
import kit, palette, city, props
from kit import mb, tr, box, cyl, beam, tube, wall_box

B = None
ROTORS = []
GONDOLA = {}
RESERVED = []
STREAM = []          # the stream's line (map x, y), from the spring down to the river
fit_sign = city.fit_sign
sign_face = city.sign_face


def init(b):
    global B
    B = b
    ROTORS.clear(); GONDOLA.clear(); RESERVED.clear()
    city.init(b)
    props.init(b)
    city.zone_reserved = reserved
    props.build_fence_skip = lambda s: True
    _stream_line()


def _G(p):
    return [round(p[0], 3), round(p[2], 3), round(-p[1], 3)]


def near_workings(x, y, r=120.0):
    for c in B.shortcuts.CUTS:
        if c.roof:
            k = c.n // 2
            if math.hypot(x - c.xy[k][0], y - c.xy[k][1]) < r:
                return True
    return False


def reserved(x, y):
    sc = B.shortcuts
    if any(c.inside(x, y, 8.0) is not None for c in sc.CUTS) or sc.in_pond(x, y, 6.0):
        return True
    for cx, cy, r in RESERVED:
        if (x - cx) ** 2 + (y - cy) ** 2 < r * r:
            return True
    return False


def lamp_list():
    return props.lamp_list()


def cell_blocked(x, y, cell):
    return city.cell_blocked(x, y, cell)


def zone_kind(x, y):
    return B.terrain.kind(x, y)


# --------------------------------------------------------------------------
# The stream: from the spring above the esses, beside them on their west,
# under the bridge at T1, across the valley floor to the river
# --------------------------------------------------------------------------
def _stream_line():
    STREAM.clear()
    a, b = B.span("Mill Esses")
    s = b
    while s > a - 1.0:
        i = B.I(s)
        o = B.LAP.wall_offset(i, 1) + B.WALL_T + 16.0
        p = B.LAP.point(i, o, 0.0)
        STREAM.append((p[0], p[1]))
        s -= 10.0
    # under the bridge at T1 and down to the river
    i = B.I(B.S("T1 Bridge Turn", 0.5))
    x, y = B.LAP.xy[i]
    for k in range(0, 26):
        STREAM.append((x - 6.0 + 2.0 * math.sin(k * 0.7), y - 4.0 - k * 9.5))


def stream_depth(x, y):
    """How far the stream's bed lies below the land at (x, y) (0 away from it)."""
    if not STREAM:
        return 0.0
    best = 1e9
    for k in range(len(STREAM) - 1):
        ax, ay = STREAM[k]
        bx, by = STREAM[k + 1]
        if abs(x - ax) > 60 and abs(x - bx) > 60:
            continue
        dx, dy = bx - ax, by - ay
        ll = dx * dx + dy * dy
        t = max(0.0, min(1.0, ((x - ax) * dx + (y - ay) * dy) / max(ll, 1e-6)))
        d = math.hypot(x - ax - dx * t, y - ay - dy * t)
        best = min(best, d)
    if best > 7.0:
        return 0.0
    return 1.6 * (1.0 - (best / 7.0) ** 2)


def build_stream():
    w = mb("water", "water", smooth=False)
    for k in range(len(STREAM) - 1):
        (ax, ay), (bx, by) = STREAM[k], STREAM[k + 1]
        dx, dy = bx - ax, by - ay
        ln = math.hypot(dx, dy) or 1.0
        lx, ly = -dy / ln * 2.2, dx / ln * 2.2
        za = B.terrain.height(ax, ay) - 0.9
        zb = B.terrain.height(bx, by) - 0.9
        if B.road_clear(ax, ay) < 0.5 or B.road_clear(bx, by) < 0.5:
            continue
        q = [(ax + lx, ay + ly, za), (bx + lx, by + ly, zb), (bx - lx, by - ly, zb), (ax - lx, ay - ly, za)]
        q = kit.oriented(q, (0, 0, 1))[0]
        w.poly(q, [(p[0], p[1]) for p in q], False, None, [(0.0, 1.0, 0.0, 1.0)] * 4)


# --------------------------------------------------------------------------
# The mill (a stone mill with a slate roof and an overshot wheel that turns)
# --------------------------------------------------------------------------
def mill(rnd):
    i = B.I(B.S("Mill Esses", 0.3))
    o = B.LAP.wall_offset(i, 1) + B.WALL_T + 26.0
    p = B.LAP.point(i, o, 0.0)
    t = B.LAP.tangent[i]
    sec = B.sector_of_index(i)
    M = kit.frame((p[0], p[1], B.terrain.height(p[0], p[1]) - 0.4), t)
    city.building(sec, M, 16.0, 11.0, 2, "stucco", 8, lit=0.0, seed=41.0, ground="none", roof="pitch", rnd=rnd,
                  near=True, detail=True)
    RESERVED.append((p[0], p[1], 14.0))
    # the wheel on the stream side (toward the road), its own object so it turns
    hub = tr(M, (8.0, -1.6, 3.6))
    name = "rotor_mill"
    wb = kit.mb(name, "props")
    wb.origin = (hub.x, hub.y, hub.z)
    Mw = kit.frame((hub.x, hub.y, hub.z), (t[0], t[1]))
    for k in range(12):
        a = 2 * math.pi * k / 12
        c, s_ = math.cos(a), math.sin(a)
        beam(wb, tr(Mw, (0.0, 0.0, 0.0)), tr(Mw, (c * 3.2, 0.0, s_ * 3.2)), 0.16, 0.16, "larch")
        box(wb, kit.frame(tr(Mw, (c * 3.2, 0.0, s_ * 3.2)), (t[0], t[1])), -0.35, 0.35, -0.55, 0.55, -0.12, 0.12, "wood_dark")
    for side in (-0.55, 0.55):
        ring = [tr(Mw, (math.cos(2 * math.pi * k / 16) * 3.3, side, math.sin(2 * math.pi * k / 16) * 3.3)) for k in range(17)]
        for k in range(16):
            beam(wb, ring[k], ring[k + 1], 0.12, 0.12, "wood_dark")
    lft = (-t[1], t[0])
    ROTORS.append({"name": name, "axis": [round(lft[0], 4), 0.0, round(-lft[1], 4)], "rpm": 4.0})
    sg = mb("s%02d_signs" % sec, "signs")
    rect = palette.sign_rect(palette.SIGN_INDEX["MILLRACE"])
    x0, x1, z0, z1 = fit_sign(2.0, 14.0, 5.6, 1.1, rect)
    sign_face(sg, M, x0, x1, z0, z1, -0.06, rect, glow=0.0)


# --------------------------------------------------------------------------
# Wind masts on the ridge
# --------------------------------------------------------------------------
def masts(rnd):
    spots = [(960.0, 520.0), (1000.0, 380.0), (1020.0, 240.0), (1010.0, 100.0), (930.0, 680.0), (760.0, 800.0)]
    k = 0
    for x, y in spots:
        if B.road_clear(x, y) < 40.0:
            continue
        z = B.terrain.height(x, y) - 0.5
        sec = B.sector_at(x, y)
        pr = mb("s%02d_props" % sec, "props")
        M = kit.world_frame(x, y, z, 0.0)
        H = 62.0
        cyl(pr, M, 0, 0, -1.0, H, 2.1, 1.2, "mast_white", 12 if B.HI else 8)
        # the nacelle faces the prevailing wind (from the south west)
        a = math.radians(225.0 + rnd.uniform(-8, 8))
        f = (math.cos(a), math.sin(a))
        Mn = kit.frame((x, y, z + H), f)
        box(pr, Mn, -3.0, 4.2, -1.3, 1.3, -1.2, 1.6, "mast_white")
        hub = tr(Mn, (4.6, 0.0, 0.2))
        name = "rotor_%02d" % k
        rb = kit.mb(name, "props")
        rb.origin = (hub.x, hub.y, hub.z)
        Mh = kit.frame((hub.x, hub.y, hub.z), f)
        cyl(rb, kit.frame((hub.x, hub.y, hub.z), (f[1], -f[0])), 0, 0, -0.9, 0.9, 1.0, 1.0, "mast_white", 10) if False else None
        box(rb, Mh, -0.6, 1.4, -0.9, 0.9, -0.9, 0.9, "mast_white")
        for b in range(3):
            ang = 2 * math.pi * b / 3 + rnd.uniform(0, 1)
            tip = tr(Mh, (0.4, math.cos(ang) * 28.0, math.sin(ang) * 28.0))
            root = tr(Mh, (0.4, math.cos(ang) * 1.0, math.sin(ang) * 1.0))
            beam(rb, root, tip, 0.25, 1.6, "mast_white", up=kit.Vector((f[0], f[1], 0.0)))
        ROTORS.append({"name": name, "axis": [round(f[0], 4), 0.0, round(-f[1], 4)], "rpm": round(rnd.uniform(11.0, 15.0), 1)})
        RESERVED.append((x, y, 8.0))
        k += 1
    print("valley: %d wind masts" % k)


# --------------------------------------------------------------------------
# The gondola: a valley station above the mill, a top station above the
# High Terrace, the cable over the second hairpin, lattice pylons, cabins
# --------------------------------------------------------------------------
def gondola(rnd):
    a = (300.0, 175.0)
    b = (470.0, 790.0)
    za = B.terrain.height(*a) + 11.0
    zb = B.terrain.height(*b) + 11.0
    ln = math.hypot(b[0] - a[0], b[1] - a[1])
    f = ((b[0] - a[0]) / ln, (b[1] - a[1]) / ln)
    sag = 10.0
    # where the line crosses the road it must clear 20 m over it: lift the ends if needed
    lift = 0.0
    for k in range(101):
        u = k / 100.0
        x, y = a[0] + (b[0] - a[0]) * u, a[1] + (b[1] - a[1]) * u
        z = za + (zb - za) * u - sag * 4.0 * u * (1.0 - u)
        if B.road_clear(x, y) < 2.0:
            i = B.nearest(x, y)[0]
            lift = max(lift, B.LAP.h[i] + 22.0 - z)
        g = B.terrain.height(x, y)
        lift = max(lift, g + 12.0 - z)
    za += lift
    zb += lift
    stations = []
    for (x, y), z, look in ((a, za, f), (b, zb, (-f[0], -f[1]))):
        sec = B.sector_at(x, y)
        g = B.terrain.height(x, y)
        M = kit.frame((x, y, g - 0.5), look)
        city.building(sec, kit.frame(tr(M, (-7.0, -6.0, 0.0)), look), 14.0, 12.0, 1, "slab", 11, lit=0.1, seed=7.0,
                      ground="none", roof="flat", rnd=rnd, near=True)
        pr = mb("s%02d_props" % sec, "props")
        # the bull wheel house on stilts up to the cable
        for sx in (-4.0, 4.0):
            for sy in (-3.0, 3.0):
                box(pr, M, sy - 0.3, sy + 0.3, sx - 0.3, sx + 0.3, 4.0, z - g + 1.0, "cherry")
        box(pr, M, -5.0, 5.0, -5.0, 5.0, z - g + 1.0, z - g + 3.4, "cream", "slate_roof")
        sg = mb("s%02d_signs" % sec, "signs")
        rect = palette.sign_rect(palette.SIGN_INDEX["CRESTLINE"])
        x0, x1, z0, z1 = fit_sign(-4.5, 4.5, z - g + 2.2, 1.6, rect)
        sign_face(sg, kit.frame(tr(M, (0.0, 0.0, 0.0)), (-look[1], look[0])), x0, x1, z0, z1, -5.06, rect, glow=0.0)
        RESERVED.append((x, y, 16.0))
        stations.append((x, y, z))
    # pylons every ~150 m along the line where the ground is free
    n = int(ln / 150.0)
    for k in range(1, n + 1):
        u = k / (n + 1.0)
        x, y = a[0] + (b[0] - a[0]) * u, a[1] + (b[1] - a[1]) * u
        if B.road_clear(x, y) < 8.0:
            continue
        g = B.terrain.height(x, y)
        z = za + (zb - za) * u - sag * 4.0 * u * (1.0 - u)
        sec = B.sector_at(x, y)
        pr = mb("s%02d_props" % sec, "props")
        Mp = kit.frame((x, y, g - 0.5), f)
        for sx in (-1.6, 1.6):
            for sy in (-1.6, 1.6):
                beam(pr, tr(Mp, (sx, sy, 0.0)), tr(Mp, (sx * 0.4, sy * 0.4, z - g + 0.5)), 0.22, 0.22, "steel_dark")
        box(pr, Mp, -0.4, 0.4, -4.0, 4.0, z - g + 0.5, z - g + 1.1, "steel_dark")
        RESERVED.append((x, y, 5.0))
    # the two cables (out and back, 6 m apart), drawn as thin beams in pieces
    rt = (-f[1] * 6.0, f[0] * 6.0)
    for off in ((0.0, 0.0), rt):
        prev = None
        for k in range(41):
            u = k / 40.0
            x, y = a[0] + (b[0] - a[0]) * u + off[0], a[1] + (b[1] - a[1]) * u + off[1]
            z = za + (zb - za) * u - sag * 4.0 * u * (1.0 - u) + 0.6
            if prev is not None:
                sec = B.sector_at(x, y)
                beam(mb("s%02d_cables" % sec, "props"), prev, (x, y, z), 0.06, 0.06, "steel_dark")
            prev = (x, y, z)
    # cabins: cherry red with cream bands and dark glass, hung under the cable
    cabins = []
    nc = 8 if B.HI else 6
    for k in range(nc):
        name = "cabin_%02d" % k
        cb = kit.mb(name, "props")
        x, y, z = a[0], a[1], za
        cb.origin = (x, y, z)
        M = kit.frame((x, y, z), f)
        box(cb, M, -0.1, 0.1, -0.1, 0.1, -2.4, 0.6, "steel_dark")
        box(cb, M, -1.3, 1.3, -1.0, 1.0, -4.9, -2.4, "cherry", "cream")
        box(cb, M, -1.32, 1.32, -1.02, 1.02, -3.5, -2.9, "glass", faces=("front", "back", "left", "right"))
        box(cb, M, -1.33, 1.33, -1.03, 1.03, -2.7, -2.55, "cream", faces=("front", "back", "left", "right"))
        cabins.append({"name": name, "phase": round(k / float(nc), 3)})
    GONDOLA.update({"a": _G((a[0], a[1], za)), "b": _G((b[0], b[1], zb)), "sag": sag, "period": 90.0,
                    "return": [round(rt[0], 3), 0.0, round(-rt[1], 3)], "cabins": cabins})
    print("valley: gondola %.0f m, lifted %.1f m, %d cabins" % (ln, lift, nc))


# --------------------------------------------------------------------------
# The village below the chapel and the little station by the valley road
# --------------------------------------------------------------------------
def village(rnd):
    n = 0
    houses = [(-170.0, 40.0), (-150.0, 75.0), (-200.0, 95.0), (-130.0, 120.0), (-230.0, 60.0), (-175.0, 150.0),
              (-115.0, 170.0), (-250.0, 130.0), (-205.0, 190.0), (-260.0, 15.0), (-150.0, 215.0)]
    for x, y in houses:
        if B.road_clear(x, y) < 10.0 or reserved(x, y):
            continue
        a = rnd.uniform(-0.3, 0.3) + (math.pi / 2 if rnd.random() < 0.4 else 0.0)
        M = kit.world_frame(x, y, B.terrain.height(x, y) - 0.4, a)
        w, d = rnd.uniform(9.0, 14.0), rnd.uniform(8.0, 11.0)
        if not city.lot_free(M, w, d, 4.0):
            continue
        city.building(B.sector_at(x, y), M, w, d, rnd.randint(1, 3), rnd.choice(["stucco", "plaster"]), rnd.choice([8, 8, 9, 17]),
                      lit=0.05, seed=rnd.uniform(0, 400), ground="none", roof="pitch", rnd=rnd, near=True, detail=True)
        # cherry red shutters either side of the front windows
        pr = mb("s%02d_props_near" % B.sector_at(x, y), "props")
        for fx in (2.0, w - 2.0):
            for fz in (1.4, 4.6):
                box(pr, M, fx - 1.05, fx - 0.75, -0.06, 0.0, fz, fz + 1.4, "cherry")
                box(pr, M, fx + 0.75, fx + 1.05, -0.06, 0.0, fz, fz + 1.4, "cherry")
        RESERVED.append((x + w * 0.5 * math.cos(a), y + w * 0.5 * math.sin(a), 9.0))
        n += 1
    # the chapel: tall nave, a bell tower
    i = B.I(B.S("T10 Chapel", 0.5))
    o = B.LAP.wall_offset(i, -1) + B.WALL_T + 26.0
    p = B.LAP.point(i, -o, 0.0)
    M = kit.frame((p[0], p[1], B.terrain.height(p[0], p[1]) - 0.4), (-B.LAP.tangent[i][0], -B.LAP.tangent[i][1]))
    if city.lot_free(M, 10.0, 18.0, 4.0):
        city.building(B.sector_at(p[0], p[1]), M, 10.0, 18.0, 2, "stucco", 8, lit=0.0, seed=3.0, ground="none", roof="pitch",
                      rnd=rnd, near=True)
        f = mb("s%02d_facade" % B.sector_at(p[0], p[1]), "facade")
        f.has_uv2 = True
        f.c = city.col(8, 0.15)
        wall_box(f, M, -4.0, 0.0, 2.0, 6.0, -1.0, 21.0, uv2=(0.0, 3.0))
        f.c = city.col(14, 0.05, 0.6)
        P = lambda xx, yy, zz: tr(M, (xx, yy, zz))
        for q in ((P(-4, 2, 21), P(0, 2, 21), P(-2, 4, 25)), (P(0, 2, 21), P(0, 6, 21), P(-2, 4, 25)),
                  (P(0, 6, 21), P(-4, 6, 21), P(-2, 4, 25)), (P(-4, 6, 21), P(-4, 2, 21), P(-2, 4, 25))):
            f.poly(list(q), [(0, 0), (4, 0), (2, 4)], False, [(0.0, 0.0)] * 3)
        f.c = (1.0, 1.0, 0.0, 1.0)
        n += 1
    # the station: a platform, a waiting room, a short line along the valley
    sx, sy = 120.0, 62.0
    if B.road_clear(sx, sy) > 6.0:
        M = kit.world_frame(sx, sy, B.terrain.height(sx, sy) - 0.3, 0.0)
        pr = mb("s%02d_props" % B.sector_at(sx, sy), "props")
        box(pr, M, -40.0, 40.0, -3.0, 3.0, 0.0, 0.9, "stone_grey", "concrete")
        city.building(B.sector_at(sx, sy), kit.world_frame(sx - 8.0, sy + 3.0, B.terrain.height(sx, sy) - 0.3, 0.0),
                      16.0, 7.0, 1, "stucco", 8, lit=0.05, seed=9.0, ground="none", roof="pitch", rnd=rnd, near=True)
        for rail in (-5.2, -3.8):
            box(pr, M, -160.0, 160.0, rail - 0.04, rail + 0.04, 0.0, 0.18, "steel")
        sg = mb("s%02d_signs" % B.sector_at(sx, sy), "signs")
        rect = palette.sign_rect(palette.SIGN_INDEX["VALLORE STATION"])
        x0, x1, z0, z1 = fit_sign(-12.0, -2.0, 3.6, 0.8, rect)
        sign_face(sg, M, x0, x1, z0, z1, -3.1, rect, glow=0.0)
        RESERVED.append((sx, sy, 30.0))
    print("valley: village %d buildings" % n)


# --------------------------------------------------------------------------
# Sheep on the meadows, the stands, the crowd, the boards
# --------------------------------------------------------------------------
def sheep(rnd):
    n = 0
    cap = 110 if B.HI else 10
    for _ in range(400):
        if n >= cap:
            break
        x = rnd.uniform(-300.0, 1300.0)
        y = rnd.uniform(-150.0, 900.0)
        cr = B.road_clear(x, y)
        if cr < 30.0 or cr > 400.0 or reserved(x, y) or B.terrain.kind(x, y) not in (0.35, 0.45):
            continue
        # in little flocks
        for m in range(rnd.randint(2, 6)):
            px, py = x + rnd.uniform(-8, 8), y + rnd.uniform(-8, 8)
            z = B.terrain.height(px, py)
            a = rnd.uniform(0, 2 * math.pi)
            M = kit.world_frame(px, py, z, a)
            pr = mb("s%02d_props_near" % B.sector_at(px, py), "props")
            box(pr, M, -0.6, 0.6, -0.3, 0.3, 0.35, 0.95, "wool")
            box(pr, M, 0.55, 0.85, -0.14, 0.14, 0.65, 0.95, "black_rubber")
            for lx in (-0.4, 0.4):
                for ly in (-0.18, 0.18):
                    box(pr, M, lx - 0.05, lx + 0.05, ly - 0.05, ly + 0.05, 0.0, 0.38, "black_rubber",
                        faces=("front", "back", "left", "right"))
            n += 1
    print("valley: %d sheep" % n)


def stands(rnd):
    out = []
    for nm, f, side, length in (("Valley Straight", 0.5, 1, 60.0), ("H2 Hairpin", 0.5, -1, 30.0),
                                ("H1 Hairpin", 0.5, 1, 26.0), ("T9 Weir", 0.4, 1, 34.0), ("T2 Terrace Gate", 0.5, -1, 30.0)):
        s = B.S(nm, f)
        i = B.I(s)
        o = B.LAP.wall_offset(i, side) + B.WALL_T + (11.0 if nm == "Valley Straight" else 7.0)
        p = B.LAP.point(i, side * o, 0.0)
        t = B.LAP.tangent[i]
        l = B.LAP.left[i]
        fx, fy = -l[0] * side, -l[1] * side
        if abs(B.LAP.kappa_smooth[i]) > 1e-3:
            ax, ay = -fy, fx
        else:
            ax, ay = t
        x0, y0 = p[0] - ax * length / 2, p[1] - ay * length / 2
        x1, y1 = p[0] + ax * length / 2, p[1] + ay * length / 2
        if not all(B.road_clear(x0 + (x1 - x0) * k / 6, y0 + (y1 - y0) * k / 6) > 1.0 for k in range(7)):
            continue
        props.grandstand(x0, y0, x1, y1, (fx, fy), 7, B.sector_of_index(i), rnd)
        RESERVED.append(((x0 + x1) / 2, (y0 + y1) / 2, length / 2 + 4.0))
        out.append(nm)
    print("valley: stands at", ", ".join(out))


def boards(rnd):
    S = B.S
    props.hoardings(S("Valley Straight", 0.05), S("Valley Straight", 0.45), -1, [3, 4, 8, 13], glow=0.0)
    props.hoardings(S("Valley Straight", 0.55), S("Valley Straight", 0.95), 1, [5, 9, 1, 14], glow=0.0)
    props.hoardings(S("Riverside", 0.75), S("Riverside", 0.95), 1, [10, 15, 6, 12], glow=0.0)
    props.braking_boards()


# --------------------------------------------------------------------------
# The gallery: weathered concrete, a heavy roof on frames, open to the valley
# --------------------------------------------------------------------------
def build_roofs():
    Z = B.ROOF_Z
    for a, b_ in B.LAP.low_roofs:
        idx = [i for i in range(B.N) if B.in_span(B.LAP.s[i], (a, b_))]
        for i in idx[:-1]:
            j = (i + 1) % B.N
            sec = B.sector_of_index(i)
            wb = mb("s%02d_wall" % sec, "wall_concrete")
            wi_l = B.LAP.wall_offset(i, 1) + B.WALL_T + 1.2
            wj_l = B.LAP.wall_offset(j, 1) + B.WALL_T + 1.2
            wi_r = B.LAP.wall_offset(i, -1) + B.WALL_T
            wj_r = B.LAP.wall_offset(j, -1) + B.WALL_T
            P2 = lambda k, o, z: (B.LAP.xy[k][0] + B.LAP.left[k][0] * o, B.LAP.xy[k][1] + B.LAP.left[k][1] * o, z)
            zi, zj = B.LAP.h[i] + Z, B.LAP.h[j] + Z
            for zz, want, alpha in ((0.0, (0, 0, -1), 0.0), (1.2, (0, 0, 1), 1.0)):
                q = [P2(i, -wi_r, zi + zz), P2(j, -wj_r, zj + zz), P2(j, wj_l, zj + zz), P2(i, wi_l, zi + zz)]
                q, uvs = kit.oriented(q, want, [(B.LAP.s[i], 0), (B.LAP.s[i] + 2, 0), (B.LAP.s[i] + 2, 14), (B.LAP.s[i], 14)])
                wb.poly(q, uvs, False, None, [(1.0, 0.7, 0.55, alpha)] * 4)
            # the roof's outer edge (a deep fascia)
            q = [P2(i, wi_l, zi - 0.6), P2(j, wj_l, zj - 0.6), P2(j, wj_l, zj + 1.2), P2(i, wi_l, zi + 1.2)]
            lx, ly = B.LAP.left[i]
            q, uvs = kit.oriented(q, (lx, ly, 0.0), [(B.LAP.s[i], 0), (B.LAP.s[i] + 2, 0), (B.LAP.s[i] + 2, 1.8), (B.LAP.s[i], 1.8)])
            wb.poly(q, uvs, False, None, [(1.0, 0.9, 0.55, 1.0)] * 4)
        s = a
        while s <= b_ + 0.1:
            i = B.I(s)
            sec = B.sector_of_index(i)
            wb = mb("s%02d_wall" % sec, "wall_concrete")
            M = B.frame_at(i, 0.0)
            M.translation.z = B.LAP.h[i]
            o = B.LAP.wall_offset(i, 1) + B.WALL_T + 0.6
            # a raking frame on the valley side: a column and a knee brace
            wall_box(wb, M, -0.35, 0.35, o - 0.4, o + 0.4, -0.5, Z, top=False)
            beam(wb, tr(M, (0.0, o, Z * 0.55)), tr(M, (0.0, o - 2.2, Z - 0.05)), 0.5, 0.45, "concrete")
            s += 6.0


# --------------------------------------------------------------------------
# Trees in the hill country's character: cypress, pine clumps, scrub; rock
# outcrops on the crests and fallen blocks below the cuttings
# --------------------------------------------------------------------------
def _cypress(pr, x, y, z, h, rnd):
    M = kit.world_frame(x, y, z, rnd.uniform(0, 6.28))
    seg = 7 if B.HI else 5
    cyl(pr, M, 0, 0, -0.3, 1.2, 0.18, 0.15, "bark", 5, caps=False)
    cyl(pr, M, 0, 0, 1.0, h * 0.55, 0.9 + 0.1 * h / 10, 0.75, "hedge", seg, caps=False)
    cyl(pr, M, 0, 0, h * 0.55, h, 0.75, 0.0, "hedge", seg, caps=False)


def _pine(pr, x, y, z, h, rnd):
    M = kit.world_frame(x, y, z, rnd.uniform(0, 6.28))
    seg = 7 if B.HI else 5
    cyl(pr, M, 0, 0, -0.3, h * 0.45, 0.25, 0.18, "bark", 5, caps=False)
    for k, (z0, z1, r) in enumerate(((0.3, 0.7, 2.6), (0.55, 0.88, 2.0), (0.75, 1.0, 1.3))):
        cyl(pr, M, 0, 0, h * z0, h * z1, r * h / 12.0 + 0.6, 0.0, "grass_dark" if k % 2 else "hedge", seg)


def _scrub(pr, x, y, z, rnd):
    M = kit.world_frame(x, y, z, rnd.uniform(0, 6.28))
    r = rnd.uniform(0.8, 1.8)
    cyl(pr, M, 0, 0, -0.2, r * 0.9, r, r * 0.35, rnd.choice(["hedge", "grass_dark", "moss"]), 5)


def _rock(pr, x, y, z, s, rnd):
    a = rnd.uniform(0, 6.28)
    M = kit.world_frame(x, y, z, a)
    M2 = M.copy()
    tilt = kit.Matrix.Rotation(rnd.uniform(-0.25, 0.25), 4, "X") @ kit.Matrix.Rotation(rnd.uniform(-0.2, 0.2), 4, "Y")
    M2 = M @ tilt
    box(pr, M2, -s, s * rnd.uniform(0.6, 1.2), -s * rnd.uniform(0.5, 0.9), s * 0.7, -s * 0.5, s * rnd.uniform(0.5, 1.1),
        rnd.choice(["slate", "stone_grey", "concrete_dark"]))


def planting(rnd):
    nt = nr = 0
    cap = 900 if B.HI else 0     # phones: the woods are the flora multimesh
    for _ in range(9000):
        if nt >= cap:
            break
        x = rnd.uniform(-450.0, 1450.0)
        y = rnd.uniform(-600.0, 1100.0)
        cr = B.road_clear(x, y)
        if cr < 9.0 or cr > 520.0 or reserved(x, y) or B.terrain.water(x, y):
            continue
        # clumps: dense where a slow noise is high, none on the terrace treads
        clump = math.sin(x * 0.011 + 1.3) * math.cos(y * 0.013 - 0.4) + 0.5 * math.sin((x + y) * 0.021)
        if clump < 0.35 or B.terrain.in_terraces(x, y) and rnd.random() < 0.85:
            continue
        z = B.terrain.height(x, y) - 0.2
        pr = mb("s%02d_trees%s" % (B.sector_at(x, y), "_near" if cr < 120 else ""), "props")
        k = rnd.random()
        if z > 70.0 and k < 0.7:
            _pine(pr, x, y, z, rnd.uniform(8.0, 15.0), rnd)
        elif k < 0.45:
            _cypress(pr, x, y, z, rnd.uniform(7.0, 13.0), rnd)
        elif k < 0.75:
            _pine(pr, x, y, z, rnd.uniform(7.0, 12.0), rnd)
        else:
            _scrub(pr, x, y, z, rnd)
        nt += 1
    # cypress rows by the chapel and along the station road
    for k in range(10):
        x, y = -40.0 - k * 9.0, 30.0 + k * 1.5
        if B.road_clear(x, y) > 6.0 and not reserved(x, y):
            _cypress(mb("s%02d_trees_near" % B.sector_at(x, y), "props"), x, y, B.terrain.height(x, y) - 0.2, 11.0, rnd)
            nt += 1
    # outcrops on the high ground: broken crests
    capr = 220 if B.HI else 12
    for _ in range(5000):
        if nr >= capr:
            break
        x = rnd.uniform(-500.0, 1600.0)
        y = rnd.uniform(-300.0, 1200.0)
        cr = B.road_clear(x, y)
        if cr < 25.0 or reserved(x, y) or B.terrain.in_terraces(x, y) or near_workings(x, y):
            continue
        z = B.terrain.height(x, y)
        around = sum(B.terrain.height(x + dx, y + dy) for dx, dy in ((30, 0), (-30, 0), (0, 30), (0, -30))) / 4.0
        if z < around + 3.0:
            continue
        pr = mb("s%02d_rocks" % B.sector_at(x, y), "props")
        for m in range(rnd.randint(3, 7)):
            _rock(pr, x + rnd.uniform(-7, 7), y + rnd.uniform(-7, 7), z - 0.6, rnd.uniform(1.5, 4.5), rnd)
        nr += 1
    # fallen blocks at the foot of the cuttings beside the road
    nf = 0
    s = 0.0
    while s < B.L:
        i = B.I(s)
        for side in (1, -1):
            if B.terrain.DOWN[i] == side:
                continue
            o = B.LAP.wall_offset(i, side) + B.WALL_T + rnd.uniform(1.5, 4.0)
            p = B.LAP.point(i, side * o, 0.0)
            g = B.terrain.height(p[0], p[1])
            if g > B.LAP.h[i] + 4.0 and rnd.random() < 0.6 and (B.HI or rnd.random() < 0.25):
                # rubble at the foot: one block and a spill of smaller stones
                near = mb("s%02d_props_near" % B.sector_of_index(i), "props")
                _rock(near, p[0], p[1], g - 0.4, rnd.uniform(0.6, 1.5), rnd)
                t = B.LAP.tangent[i]
                for m in range(rnd.randint(2, 5) if B.HI else 0):
                    a = rnd.uniform(-3.0, 3.0)
                    qx, qy = p[0] + t[0] * a, p[1] + t[1] * a
                    _rock(near, qx, qy, B.terrain.height(qx, qy) - 0.15, rnd.uniform(0.2, 0.5), rnd)
                nf += 1
        s += 17.0
    no = 0   # (the box slabs over the cuttings are left out: the rock kit brings real ones)
    nw, nb = 0, boulders(rnd)   # (the field walls are left out: as segmented boxes they read as planks from the road)
    print("valley: %d field walls, %d boulder fields" % (nw, nb))
    print("valley: %d trees and scrub, %d outcrops, %d fallen blocks, %d overhangs" % (nt, nr, nf, no))


def overhangs(rnd):
    """A few beds of slate that stand out over the road side of the highest
    cuttings: a thick slab jutting 1.2 to 2 m over a dark undercut, grass on
    its top; the three tallest faces only."""
    import kit
    found = []
    s = 0.0
    while s < B.L:
        i = B.I(s)
        for side in (1, -1):
            if B.terrain.DOWN[i] == side or B.covered(s):
                continue
            base = B.LAP.wall_offset(i, side) + B.WALL_T
            # the face: where the land stands 5 m over the road, within 14 m of the barrier
            for o in (2.0, 4.0, 6.0, 8.0, 10.0, 12.0, 14.0):
                p = B.LAP.point(i, side * (base + o), 0.0)
                g = B.terrain.height(p[0], p[1])
                if g > B.LAP.h[i] + 5.0:
                    top = B.terrain.height(*B.LAP.point(i, side * (base + o + 8.0), 0.0)[:2])
                    found.append((top - B.LAP.h[i], s, i, side, base + o))
                    break
        s += 11.0
    found.sort(reverse=True)
    picked = []
    for f in found:
        if all(abs(f[1] - q[1]) > 150.0 for q in picked):
            picked.append(f)
        if len(picked) == 3:
            break
    for tall, s, i, side, o in picked:
        p = B.LAP.point(i, side * o, 0.0)
        t = B.LAP.tangent[i]
        # local x along the road, y towards the hill (+) / road (-)
        fwd = (t[0], t[1]) if side > 0 else (-t[0], -t[1])
        M = kit.frame((p[0], p[1], B.LAP.h[i] + 4.6), fwd)
        b = mb("s%02d_props_near" % B.sector_of_index(i), "props")
        ln = rnd.uniform(5.0, 8.0)
        th = rnd.uniform(0.6, 1.0)
        out = rnd.uniform(1.2, 2.0)
        # the slab, back deep into the face, out over the road side
        kit.box(b, M, -ln / 2, ln / 2, -out, 3.0, 0.0, th, "stone_grey", top_sw="moss")
        # the dark undercut under it, set back
        kit.box(b, M, -ln / 2 + 0.4, ln / 2 - 0.4, 0.3, 3.0, -1.4, 0.0, "slate_roof")
        # a second, thinner bed above, set back a little
        kit.box(b, M, -ln / 2 + 0.8, ln / 2 + 0.6, -out * 0.5, 3.0, th + 0.9, th + 1.3, "stone_grey", top_sw="moss")
    return len(picked)


def build_valley():
    rnd = random.Random(7)
    masts(random.Random(3))
    gondola(random.Random(5))
    mill(random.Random(9))
    village(random.Random(11))
    stands(random.Random(13))
    boards(random.Random(17))
    sheep(random.Random(19))
    planting(random.Random(23))
    build_stream()


def write_extras(out):
    import json, os
    with open(os.path.join(out, "crowd.json"), "w") as f:
        json.dump({"about": "Desktop spectators on the stands (build_terrace.py, valley.py). [x, y, z, yaw, standing]",
                   "seats": props.CROWD}, f)
    p = os.path.join(out, "place.json")
    pj = json.load(open(p)) if os.path.exists(p) else {}
    pj["rotors"] = ROTORS
    pj["gondola"] = GONDOLA
    pj["mist_area"] = MIST_AREA
    pj["gallery_lamps"] = list(B.shortcuts.GALLERY_LAMPS)
    pj["gallery"], pj["rock_props"] = gallery_and_rocks()
    write_flora(out)
    pj["mist_height"] = write_mist_height(out)
    json.dump(pj, open(p, "w"), indent=1)
    print("wrote crowd.json %d spectators; place.json %d rotors, gondola %s" % (len(props.CROWD), len(ROTORS), bool(GONDOLA)))


# --------------------------------------------------------------------------
# The land's height under the mist, for the sea's shore fade (both renderers:
# the phone cannot read depth cheaply). Godot area [x0, z0, x1, z1].
# --------------------------------------------------------------------------
MIST_AREA = [-1600.0, -1300.0, 2700.0, 1600.0]
MIST_PX = 256
MIST_LO, MIST_HI = -10.0, 245.0


def write_mist_height(out):
    import os, struct, zlib
    from terrain import height
    x0, z0, x1, z1 = MIST_AREA
    rows = []
    for r in range(MIST_PX):
        gz = z0 + (z1 - z0) * (r + 0.5) / MIST_PX
        row = bytearray([0])
        for c in range(MIST_PX):
            gx = x0 + (x1 - x0) * (c + 0.5) / MIST_PX
            h = height(gx, -gz)
            v = int(round(255.0 * (h - MIST_LO) / (MIST_HI - MIST_LO)))
            row.append(max(0, min(255, v)))
        rows.append(bytes(row))
    raw = b"".join(rows)

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", MIST_PX, MIST_PX, 8, 0, 0, 0, 0)) + \
        chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    path = os.path.join(out, "textures", "mist_height.png")
    with open(path, "wb") as f:
        f.write(png)
    print("wrote mist_height.png %dx%d" % (MIST_PX, MIST_PX))
    return {"texture": "res://games/unleashed/tracks/terrace/textures/mist_height.png", "lo": MIST_LO, "hi": MIST_HI}


# --------------------------------------------------------------------------
# Woods and tufts for the multimeshes (dressing/flora.gd): pine woods in real
# masses on the steeper and the shaded (north facing) slopes, lone pines and
# scrub at their edges; grass tufts along the verges at the wall foot.
# [x, y, z, yaw, scale] in Godot terms.
# --------------------------------------------------------------------------
def write_flora(out):
    import json, os
    from terrain import height, in_terraces, water, _noise
    rnd = random.Random(23)
    trees = []
    step = 9.0
    x = -1000.0
    while x < 1900.0:
        y = -520.0
        while y < 1500.0:
            px, py = x + rnd.uniform(-3.5, 3.5), y + rnd.uniform(-3.5, 3.5)
            y += step
            cr = B.road_clear(px, py)
            if cr < 16.0 or reserved(px, py) or in_terraces(px, py) or water(px, py):
                continue
            h = height(px, py)
            gx = height(px + 4.0, py) - height(px - 4.0, py)
            gy = height(px, py + 4.0) - height(px, py - 4.0)
            slope = math.hypot(gx, gy) / 8.0
            if slope > 1.1:
                continue
            shaded = gy > 0.6          # the land rises to the south: a north facing slope
            # facing the road: the land rises away from the nearest road point
            ri, _rd = B.nearest(px, py)
            rx, ry = B.LAP.xy[ri]
            dx, dy = px - rx, py - ry
            dl = math.hypot(dx, dy) or 1.0
            facing = (gx * dx + gy * dy) / (dl * 8.0) > 0.08 and cr < 450.0
            mask = 0.5 + 0.5 * _noise(px + 300.0, py - 170.0, 0.006) + 0.25 * (_noise(px, py, 0.02))
            want = 0.62 - (0.18 if slope > 0.3 else 0.0) - (0.12 if shaded else 0.0) - (0.12 if facing else 0.0)
            if h < 4.0 or h > 260.0:
                continue
            around = (height(px + 40.0, py) + height(px - 40.0, py) + height(px, py + 40.0) + height(px, py - 40.0)) / 4.0
            ridge = h > around + 6.0
            yaw = round(rnd.uniform(0, 6.28), 2)
            if mask > want:
                # the woods: tall and slender spruces in masses, worn ones on the ridges
                if ridge and rnd.random() < 0.5:
                    kind, sc = "worn", rnd.uniform(0.6, 0.75)
                elif rnd.random() < 0.72:
                    kind, sc = "tall", rnd.uniform(0.45, 0.62)
                else:
                    kind, sc = "slender", rnd.uniform(0.48, 0.65)
                trees.append([round(px, 2), round(h - 0.3, 2), round(-py, 2), yaw, round(sc, 3), kind])
            elif mask > want - 0.08 and rnd.random() < 0.3:
                # the edge: young spruces, and a worn one alone here and there
                if rnd.random() < 0.7:
                    kind, sc = "young", rnd.uniform(0.8, 1.6)
                else:
                    kind, sc = "worn", rnd.uniform(0.6, 0.72)
                trees.append([round(px, 2), round(h - 0.2, 2), round(-py, 2), yaw, round(sc, 3), kind])
        x += step
    tufts = []
    s = 0.0
    while s < B.L:
        i = B.I(s)
        for side in (1, -1):
            if B.covered(s) or B.shortcuts.is_open(i, side):
                continue
            lat = side * (B.LAP.wall_offset(i, side) - rnd.uniform(0.25, 0.9))
            p = B.LAP.point(i, lat, 0.0)
            tufts.append([round(p[0], 2), round(p[2], 2), round(-p[1], 2), round(rnd.uniform(0, 6.28), 2), round(rnd.uniform(0.7, 1.4), 2)])
        s += 1.6
    with open(os.path.join(out, "flora.json"), "w") as f:
        json.dump({"about": "Terrace Pass woods and tufts (valley.py): [x, y, z, yaw, scale], Godot terms", "trees": trees, "tufts": tufts}, f)
    print("wrote flora.json %d trees, %d tufts" % (len(trees), len(tufts)))


def field_walls(rnd):
    """Dry stone walls across the gentle meadows, along the contours, in
    lengths of 30 to 90 m, broken where they meet steeper ground (desktop)."""
    if not B.HI:
        return 0
    from terrain import height, in_terraces
    n = 0
    tries = 0
    while n < 70 and tries < 4000:
        tries += 1
        x, y = rnd.uniform(-700.0, 1500.0), rnd.uniform(-200.0, 1300.0)
        if B.road_clear(x, y) < 25.0 or reserved(x, y) or in_terraces(x, y):
            continue
        gx = height(x + 3.0, y) - height(x - 3.0, y)
        gy = height(x, y + 3.0) - height(x, y - 3.0)
        sl = math.hypot(gx, gy) / 6.0
        if not (0.05 < sl < 0.25):
            continue
        # along the contour: at right angles to the fall of the land
        d = (-gy / (sl * 6.0), gx / (sl * 6.0))
        length = rnd.uniform(30.0, 90.0)
        pr = mb("s%02d_props" % B.sector_at(x, y), "props")
        k = 0.0
        px, py = x, y
        while k < length:
            qx, qy = px + d[0] * 3.0, py + d[1] * 3.0
            if B.road_clear(qx, qy) < 20.0 or reserved(qx, qy):
                break
            za, zb = height(px, py), height(qx, qy)
            if abs(zb - za) > 1.2:
                break
            M = kit.frame((px, py, min(za, zb) - 0.3), d)
            box(pr, M, 0.0, 3.05, -0.32, 0.32, 0.0, 1.35 + rnd.uniform(-0.15, 0.1), "stone_grey", top_sw="moss")
            px, py = qx, qy
            k += 3.0
            # the line wanders a little, as old walls do
            a = rnd.uniform(-0.08, 0.08)
            d = (d[0] * math.cos(a) - d[1] * math.sin(a), d[0] * math.sin(a) + d[1] * math.cos(a))
        n += 1
    return n


def boulders(rnd):
    """Fields of fallen boulders on the steep slopes (desktop; phones a few)."""
    from terrain import height
    cap = 160 if B.HI else 25
    n = 0
    for _ in range(6000):
        if n >= cap:
            break
        x, y = rnd.uniform(-700.0, 1600.0), rnd.uniform(-250.0, 1400.0)
        if B.road_clear(x, y) < 14.0 or reserved(x, y) or near_workings(x, y):
            continue
        gx = height(x + 3.0, y) - height(x - 3.0, y)
        gy = height(x, y + 3.0) - height(x, y - 3.0)
        if math.hypot(gx, gy) / 6.0 < 0.5:
            continue
        pr = mb("s%02d_rocks" % B.sector_at(x, y), "props")
        for m in range(rnd.randint(2, 6) if B.HI else 1):
            bx, by = x + rnd.uniform(-6, 6), y + rnd.uniform(-6, 6)
            _rock(pr, bx, by, height(bx, by) - 0.4, rnd.uniform(0.8, 2.6), rnd)
        n += 1
    return n


def gallery_and_rocks():
    """For dressing/rocks.gd: the Old Workings' floor line under its roof
    (Godot terms, every 2 m, with the inside half width and ceiling), and a
    few of the rock kit's boulders and one outcrop on Weir Knoll and at the
    foot of the spoil tip: [x, y, z, yaw, scale, piece]."""
    from terrain import height, KNOLL
    sc = B.shortcuts
    gal = {}
    for c in sc.CUTS:
        if not c.roof:
            continue
        u0, u1 = c.roof
        pts = []
        u = u0
        while u < u1 + 0.01:
            k, f, (x, y), fl = c.at_u(min(u, c.length))
            pts.append([round(x, 3), round(fl, 3), round(-y, 3)])
            u += 2.0
        gal = {"points": pts, "step_m": 2.0, "half_width_m": c.edge, "ceiling_m": c.d["ceiling"], "roof_u": [round(u0, 2), round(u1, 2)]}
    rnd = random.Random(61)
    rocks = []

    def ok(x, y):
        if B.road_clear(x, y) < 6.0:
            return False
        for c in sc.CUTS:
            if c.inside(x, y, 3.0) is not None:
                return False
        return True
    kx, ky, kh, kr = KNOLL
    # the outcrop on the knoll's shoulder, boulders down its flanks
    for tries in range(400):
        a = rnd.uniform(0, 6.28)
        r = rnd.uniform(0.1, 0.35) * kr
        x, y = kx + math.cos(a) * r, ky + math.sin(a) * r
        if ok(x, y):
            rocks.append([round(x, 2), round(height(x, y), 2), round(-y, 2), round(rnd.uniform(0, 6.28), 2), 1.0, "outcrop_2"])
            break
    n = 0
    for tries in range(800):
        if n >= 9:
            break
        a = rnd.uniform(0, 6.28)
        r = rnd.uniform(0.35, 1.0) * kr
        x, y = kx + math.cos(a) * r, ky + math.sin(a) * r
        if not ok(x, y):
            continue
        rocks.append([round(x, 2), round(height(x, y), 2), round(-y, 2), round(rnd.uniform(0, 6.28), 2), round(rnd.uniform(0.7, 1.3), 2), "boulder_%d" % rnd.randint(1, 5)])
        n += 1
    if sc.TIP:
        tx, ty = sc.TIP["c"]
        n = 0
        for tries in range(300):
            if n >= 6:
                break
            a = rnd.uniform(0, 6.28)
            r = rnd.uniform(2.0, 11.0)
            x, y = tx + math.cos(a) * r, ty + math.sin(a) * r
            if not ok(x, y):
                continue
            rocks.append([round(x, 2), round(sc._land(x, y), 2), round(-y, 2), round(rnd.uniform(0, 6.28), 2), round(rnd.uniform(0.6, 1.2), 2), "boulder_%d" % rnd.randint(1, 5)])
            n += 1
    print("valley: gallery %d points, %d rock kit pieces" % (len(gal.get("points", [])), len(rocks)))
    return gal, rocks
