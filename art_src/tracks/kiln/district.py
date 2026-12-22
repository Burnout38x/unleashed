"""The Kiln District's buildings, kilns, cranes and yards (runs inside Blender
from build_kiln.py, stage 2 on).

A brick and steel works district a little ahead of now: long brick halls
with sawtooth north lights and pitched slate roofs set back at different
depths, bottle kilns and stacked chamber kilns whose doors glow, a tall
chimney stack that stands over the whole lap as its landmark, portal cranes
over the Gantry Run that travel along their rails, the Number 4 Kiln Hall
built round the hidden shortcut (its big door on the Kiln Door corner opens
on lap two), the drying sheds over the Dock Road, the conveyor bridge over
Saggar Alley, and the yards between them full of pallets of brick, saggar
stacks, clay heaps, kiln cars, gas tanks, skips and containers.

The street kit (city.py, props.py) is Lowtide's, shared: building(),
frontage(), lamps, fences, hoardings and stands. Everything is seeded, so
both variants get the same district. Invented brands only (palette.SIGNS).
"""
import math, random
from mathutils import Vector
import kit, palette, city, props
from kit import mb, tr, box, cyl, beam, tube, wall_box

B = None
fit_sign = city.fit_sign
sign_face = city.sign_face
RESERVED = []      # (cx, cy, r): round zones nothing else may take
RECTS = []         # (x0, x1, y0, y1): rectangular zones (map)
CRANES = []        # {"name", "axis": [x, y, z] Godot, "travel", "period", "trolley"}
STACK = {}         # the landmark chimney
DOOR = {}          # the kiln door
GLOWS = []         # kiln glows for the light map: (x, y, z, r, g, b, foot, reach)
K_GLOW = (1.0, 0.48, 0.16)


def init(b):
    global B
    B = b
    RESERVED.clear(); RECTS.clear(); CRANES.clear(); STACK.clear(); DOOR.clear(); GLOWS.clear(); KILN_TOPS.clear(); LANDMARKS.clear()
    props.STEAM.clear()
    city.init(b)
    props.init(b)
    city.zone_reserved = reserved
    city.zone_kind = zone_kind
    props.build_fence_skip = no_fence


def reserved(x, y):
    for cx, cy, r in RESERVED:
        if (x - cx) ** 2 + (y - cy) ** 2 < r * r:
            return True
    for x0, x1, y0, y1 in RECTS:
        if x0 <= x <= x1 and y0 <= y <= y1:
            return True
    if B.pit_depth(x, y) > 0:
        return True
    return False


def zone_kind(x, y):
    """ground shader COLOR.b: 0.15 paving by the roads, 0.55 yard concrete
    (oil stains) in the yards, 0.65 rail ballast in the bands where the kiln
    car tracks run, 0.75 granite setts round the great stacks."""
    cr = B.road_clear(x, y)
    if cr < 4.0:
        return 0.15
    if STACK and math.hypot(x - STACK["x"], y - STACK["y"]) < 50.0:
        return 0.75
    if (int((x + 1000) // 140) + int((y + 1000) // 110)) % 5 == 0 and cr > 25.0:
        return 0.65
    return 0.55


def cell_blocked(x, y, cell):
    return city.cell_blocked(x, y, cell)


def no_fence(s):
    return B.in_alley(s) or B.covered(s)


def lamp_list():
    out = props.lamp_list()
    for l in GLOWS:
        h = max(1.0, l[2] - B.ground_h(l[0], l[1]))
        out.append([round(v, 3) for v in l] + [round(h, 2)])
    return out


def kiln_door():
    return dict(DOOR)


def _G(p):
    """Map point to Godot coordinates."""
    return [round(p[0], 3), round(p[2], 3), round(-p[1], 3)]


# --------------------------------------------------------------------------
# Shapes
# --------------------------------------------------------------------------
def lathe(b, cx, cy, z0, prof, seg, tint, kind=0.05, seed=0.0, cap=True):
    """A brick body of revolution on the facade material: prof [(r, h)] from
    the base up; UV in metres (round, up), no windows."""
    b.has_uv2 = True
    c = city.col(tint, kind, 0.9)
    for k in range(len(prof) - 1):
        (r0, h0), (r1, h1) = prof[k], prof[k + 1]
        for m in range(seg):
            a0 = 2 * math.pi * m / seg
            a1 = 2 * math.pi * (m + 1) / seg
            q = [(cx + math.cos(a0) * r0, cy + math.sin(a0) * r0, z0 + h0), (cx + math.cos(a1) * r0, cy + math.sin(a1) * r0, z0 + h0),
                 (cx + math.cos(a1) * r1, cy + math.sin(a1) * r1, z0 + h1), (cx + math.cos(a0) * r1, cy + math.sin(a0) * r1, z0 + h1)]
            u0, u1 = a0 * max(r0, r1), a1 * max(r0, r1)
            b.poly(q, [(u0, h0), (u1, h0), (u1, h1), (u0, h1)], True, [(0.0, seed)] * 4, [c] * 4)
    if cap:
        r, h = prof[-1]
        ring = [(cx + math.cos(2 * math.pi * m / seg) * r, cy + math.sin(2 * math.pi * m / seg) * r, z0 + h) for m in range(seg)]
        b.poly(ring, [(p[0], p[1]) for p in ring], False, [(0.0, seed)] * seg, [city.col(20, 0.05, 0.3)] * seg)


def glow_box(sec, M, x0, x1, y0, y1, z0, z1, light=True, strength=1.0, reach=14.0):
    pr = mb("s%02d_props" % sec, "props")
    box(pr, M, x0, x1, y0, y1, z0, z1, "kiln_glow")
    if light:
        p = tr(M, ((x0 + x1) / 2, y0 - 1.0, (z0 + z1) / 2))
        GLOWS.append((p.x, p.y, p.z, K_GLOW[0], K_GLOW[1], K_GLOW[2], 1.3 * strength, reach))


def bottle_kiln(x, y, h=19.0, r=7.0, rnd=None, sec=None):
    sec = B.sector_at(x, y) if sec is None else sec
    z = B.ground_h(x, y) - 0.4
    f = mb("s%02d_facade" % sec, "facade")
    seg = 20 if B.HI else 10
    prof = [(r, 0.0), (r * 1.04, 1.5), (r * 1.06, 4.0), (r * 0.98, 7.0), (r * 0.78, 10.5), (r * 0.48, 14.0),
            (r * 0.3, h - 2.5), (r * 0.28, h - 0.6), (r * 0.34, h)]
    lathe(f, x, y, z, prof, seg, rnd.choice([1, 2, 2, 3]), seed=rnd.uniform(0, 300))
    KILN_TOPS.append((x, y, z + h + 0.3))
    pr = mb("s%02d_props" % sec, "props")
    M = kit.world_frame(x, y, z, 0.0)
    if B.HI:
        for hh, rr in ((2.6, 1.055), (5.2, 1.04), (8.0, 0.93), (11.0, 0.72)):
            cyl(pr, M, 0, 0, hh, hh + 0.18, r * rr + 0.05, r * rr + 0.05, "iron_black", seg, caps=False)
    # the clammins (the door) and two firemouths glowing
    a = rnd.uniform(0, 2 * math.pi)
    for k, (aa, w, hgt, s) in enumerate(((a, 2.0, 2.6, 0.9), (a + 2.1, 0.9, 0.8, 0.6), (a - 2.1, 0.9, 0.8, 0.6))):
        px, py = x + math.cos(aa) * (r * 1.04 - 0.2), y + math.sin(aa) * (r * 1.04 - 0.2)
        Mk = kit.frame((px, py, z + 0.4), (-math.sin(aa), math.cos(aa)))
        box(pr, Mk, -w / 2 - 0.25, w / 2 + 0.25, -0.35, 0.05, 0.0, hgt + 0.3, "firebrick")
        glow_box(sec, Mk, -w / 2, w / 2, -0.38, -0.3, 0.1, hgt, strength=s, reach=8.0 + 6.0 * s)
    RESERVED.append((x, y, r + 3.0))
    city.occupy(kit.world_frame(x - r, y - r, 0, 0.0), 2 * r, 2 * r)
    return z


def chimney(x, y, h, r0, r1, rnd, sec=None, tint=2, band=True):
    sec = B.sector_at(x, y) if sec is None else sec
    z = B.ground_h(x, y) - 0.4
    f = mb("s%02d_facade" % sec, "facade")
    seg = 12 if B.HI else 8
    # a plinth, the shaft (tapered) and a corbelled cap
    prof = [(r0 * 1.25, 0.0), (r0 * 1.25, 5.0), (r0, 5.4), (r1, h - 2.2), (r1 * 1.18, h - 1.6), (r1 * 1.18, h - 0.8),
            (r1 * 1.05, h)]
    lathe(f, x, y, z, prof, seg, tint, seed=rnd.uniform(0, 300))
    if band and B.HI:
        pr = mb("s%02d_props" % sec, "props")
        M = kit.world_frame(x, y, z, 0.0)
        for k in range(1, int(h / 9)):
            hh = 5.4 + k * 9.0
            rr = r0 + (r1 - r0) * (hh - 5.4) / (h - 7.6) + 0.04
            cyl(pr, M, 0, 0, hh, hh + 0.2, rr, rr, "iron_black", seg, caps=False)
    RESERVED.append((x, y, r0 * 1.25 + 3.0))
    city.occupy(kit.world_frame(x - r0 * 1.3, y - r0 * 1.3, 0, 0.0), 2.6 * r0, 2.6 * r0)
    return z + h


def chamber_kiln(sec, M, w, d, rnd, doors=4):
    """A stacked chamber kiln: a long brick block, a row of arched doors (a
    few open and glowing), a steel flue on the back and a pipe rack."""
    f = mb("s%02d_facade" % sec, "facade")
    f.has_uv2 = True
    tint = rnd.choice([1, 2, 3])
    f.c = city.col(tint, 0.05, 0.9)
    f.u2 = (0.0, rnd.uniform(0, 300))
    H = rnd.uniform(6.0, 8.0)
    wall_box(f, M, 0, w, 0, d, -1.0, H, uv2=f.u2, top=True)
    f.c = city.col(14, 0.05, 0.6)
    # a low pitched roof
    P = lambda x, y, z: tr(M, (x, y, z))
    f.poly([P(-0.3, -0.4, H), P(w + 0.3, -0.4, H), P(w + 0.3, d / 2, H + 1.6), P(-0.3, d / 2, H + 1.6)],
           [(0, 0), (w, 0), (w, d / 2), (0, d / 2)], False, [(0.0, 0.0)] * 4)
    f.poly([P(w + 0.3, d + 0.4, H), P(-0.3, d + 0.4, H), P(-0.3, d / 2, H + 1.6), P(w + 0.3, d / 2, H + 1.6)],
           [(0, 0), (w, 0), (w, d / 2), (0, d / 2)], False, [(0.0, 0.0)] * 4)
    f.c = (1.0, 1.0, 0.0, 1.0)
    f.u2 = (0.0, 0.0)
    pr = mb("s%02d_props" % sec, "props")
    sp = w / doors
    for k in range(doors):
        x = sp * (k + 0.5)
        box(pr, M, x - 1.35, x + 1.35, -0.3, 0.02, 0.0, 3.3, "firebrick")
        if k % 2 == 0 or rnd.random() < 0.3:
            glow_box(sec, M, x - 1.0, x + 1.0, -0.34, -0.28, 0.05, 2.9, strength=0.9, reach=12.0)
        else:
            box(pr, M, x - 1.0, x + 1.0, -0.36, -0.28, 0.05, 2.9, "rust")
    # flue
    stk = tr(M, (w * 0.7, d + 1.4, 0.0))
    Ms = kit.world_frame(stk.x, stk.y, stk.z, 0.0)
    cyl(pr, Ms, 0, 0, 0.0, H + rnd.uniform(10.0, 16.0), 0.9, 0.8, rnd.choice(["rust", "steel_dark"]), 12 if B.HI else 6)
    city.occupy(M, w, d + 2.5)


def sawtooth(sec, M, w, d, H, tint):
    """North light roof teeth on a hall: slate backs, glazed fronts."""
    f = mb("s%02d_facade" % sec, "facade")
    pr = mb("s%02d_props" % sec, "props")
    f.has_uv2 = True
    n = max(2, int(d / 6.0))
    step = d / n
    P = lambda x, y, z: tr(M, (x, y, z))
    for k in range(n):
        y0, y1 = k * step, (k + 1) * step
        th = min(2.8, step * 0.5)
        f.c = city.col(14, 0.05, 0.6)
        f.poly([P(0, y0, H), P(w, y0, H), P(w, y1, H + th), P(0, y1, H + th)], [(0, 0), (w, 0), (w, step), (0, step)], False,
               [(0.0, 0.0)] * 4)
        for x in (0.0, w):
            tri = [P(x, y0, H), P(x, y1, H), P(x, y1, H + th)]
            if x == w:
                tri = tri[::-1]
            f.c = city.col(tint, 0.05, 0.8)
            f.poly(tri, [(0, H), (step, H), (step, H + th)], False, [(0.0, 0.0)] * 3)
        g = [P(w, y1, H), P(0, y1, H), P(0, y1, H + th), P(w, y1, H + th)]
        pr.poly(g, [palette.uv("glass")] * 4, False)
    f.c = (1.0, 1.0, 0.0, 1.0)


# --------------------------------------------------------------------------
# Yard clutter
# --------------------------------------------------------------------------
def brick_pallets(pr, M, rnd):
    n = rnd.randint(1, 3)
    for k in range(n):
        x = k * 1.3
        box(pr, M, x, x + 1.15, 0, 1.15, 0.0, 0.14, "pallet")
        hh = rnd.choice([0.7, 0.95, 1.1])
        box(pr, M, x + 0.04, x + 1.11, 0.04, 1.11, 0.14, 0.14 + hh, rnd.choice(["brick_red", "brick_red", "firebrick"]))
        if rnd.random() < 0.5:
            box(pr, M, x + 0.02, x + 1.13, 0.02, 1.13, 0.14 + hh, 0.14 + hh + 0.03, "tarp_grey")


def saggar_stack(pr, M, rnd):
    seg = 8 if B.HI else 6
    for k in range(rnd.randint(2, 5)):
        x, y = (k % 3) * 0.75, (k // 3) * 0.75
        n = rnd.randint(4, 9)
        cyl(pr, M, x, y, 0.0, n * 0.22, 0.33, 0.33, "saggar", seg)


def clay_heap(pr, M, rnd):
    r = rnd.uniform(1.6, 3.2)
    cyl(pr, M, 0, 0, 0.0, r * 0.55, r, 0.25, rnd.choice(["clay", "clay_grey", "clay"]), 10 if B.HI else 6)


def gas_tank(pr, M, rnd):
    l = rnd.uniform(4.0, 6.0)
    for x in (0.6, l - 0.6):
        box(pr, M, x - 0.15, x + 0.15, -0.7, 0.7, 0.0, 0.7, "concrete")
    tube(pr, tr(M, (0, 0, 1.3)), tr(M, (l, 0, 1.3)), 0.8, "gas_white", 12 if B.HI else 6)


def skip(pr, M, rnd):
    box(pr, M, 0, 3.6, 0, 1.8, 0.0, 1.3, rnd.choice(["yellow", "rust", "container_blue"]), "rust")
    box(pr, M, 0.15, 3.45, 0.15, 1.65, 1.0, 1.32, rnd.choice(["clay_grey", "soot", "saggar"]))


def _ribbed(pr, M, x0, y0, z0, c):
    """A 20 ft container at (x0, y0, z0): corner posts, rails, corrugated sides
    (ribs every 0.28 m on the desktop), doors with locking bars on one end."""
    L, W, H = 6.06, 2.44, 2.6
    box(pr, M, x0 + 0.06, x0 + L - 0.06, y0 + 0.04, y0 + W - 0.04, z0, z0 + H, c)
    for x in (x0, x0 + L - 0.16):
        for y in (y0, y0 + W - 0.16):
            box(pr, M, x, x + 0.16, y, y + 0.16, z0, z0 + H, c)
    for z in (z0, z0 + H - 0.12):
        for y in (y0, y0 + W - 0.1):
            box(pr, M, x0, x0 + L, y, y + 0.1, z, z + 0.12, c)
    if B.HI:
        x = x0 + 0.3
        while x < x0 + L - 0.3:
            for y in (y0 - 0.02, y0 + W - 0.04):
                box(pr, M, x, x + 0.12, y, y + 0.06, z0 + 0.14, z0 + H - 0.14, c, faces=("front", "back", "left", "right"))
            x += 0.28
        for y in (y0 + 0.5, y0 + 0.9, y0 + 1.5, y0 + 1.9):
            box(pr, M, x0 + L - 0.02, x0 + L + 0.03, y - 0.03, y + 0.03, z0 + 0.1, z0 + H - 0.1, "steel_dark")


def container(pr, M, rnd):
    c = rnd.choice(["container_red", "container_blue", "container_green", "rust"])
    _ribbed(pr, M, 0.0, 0.0, 0.0, c)
    if rnd.random() < 0.4:
        _ribbed(pr, M, 0.1, 0.05, 2.6, rnd.choice(["container_red", "container_blue", "container_green"]))


def kiln_car(pr, M, rnd):
    box(pr, M, 0, 3.0, 0, 1.6, 0.25, 0.6, "steel_dark")
    box(pr, M, 0.1, 2.9, 0.1, 1.5, 0.6, 0.85, "firebrick")
    for x in (0.2, 0.9, 1.6, 2.3):
        hh = rnd.uniform(0.6, 1.4)
        cyl(pr, M, x + 0.3, 0.8, 0.85, 0.85 + hh, 0.3, 0.3, "saggar", 8 if B.HI else 5)
    for x in (0.4, 2.6):
        for y in (0.15, 1.45):
            cyl(pr, M, x, y, 0.0, 0.3, 0.16, 0.16, "iron_black", 6)


def forklift(pr, M, rnd):
    box(pr, M, 0, 2.4, 0, 1.2, 0.3, 1.2, "yellow")
    box(pr, M, 0.2, 1.4, 0.05, 1.15, 1.2, 2.2, "steel_dark", faces=("top",))
    for x in (0.2, 1.4):
        for y in (0.0, 1.2):
            box(pr, M, x - 0.02, x + 0.06, y - 0.02, y + 0.04, 1.2, 2.2, "steel_dark")
    box(pr, M, 2.4, 2.5, 0.1, 1.1, 0.0, 2.6, "steel_dark")
    box(pr, M, 2.5, 3.6, 0.25, 0.4, 0.05, 0.12, "steel")
    box(pr, M, 2.5, 3.6, 0.8, 0.95, 0.05, 0.12, "steel")
    for x in (0.45, 1.9):
        for y in (-0.05, 1.05):
            cyl(pr, Mx(M, x, y), 0, 0, 0.0, 0.2, 0.3, 0.3, "black_rubber", 8) if False else \
                box(pr, M, x - 0.3, x + 0.3, y, y + 0.2, 0.0, 0.6, "black_rubber")


def Mx(M, x, y):
    m = M.copy()
    m.translation = tr(M, (x, y, 0))
    return m


CLUTTER = [(brick_pallets, 1.6, 4), (saggar_stack, 1.4, 3), (clay_heap, 3.4, 2), (gas_tank, 1.0, 1), (skip, 2.0, 2),
           (container, 1.6, 2), (kiln_car, 1.0, 2), (forklift, 1.0, 1)]


def clutter_free(x, y, r):
    if B.road_clear(x, y) < r + 0.6:
        return False
    if any(c.inside(x, y, r + 2.0) for c in B.shortcuts.CUTS) or B.shortcuts.keep_out(x, y, None, margin=r + 1.0):
        return False
    if reserved(x, y) or B.pit_depth(x, y) > 0:
        return False
    if city.cell_blocked(x, y, 2.0 * r):
        return False
    for (ux, uy, ur) in USED:
        if (x - ux) ** 2 + (y - uy) ** 2 < (r + ur) ** 2:
            return False
    return True


USED = []


def yards(rnd):
    """Clutter in the yards in front of the halls (where they stand back)
    and round the kilns."""
    n = 0
    for side in (1, -1):
        s = 0.0
        while s < B.L:
            i = B.I(s)
            sb = B.FRONT.get((i, side), 3.0)
            if sb >= 5.0 and not B.in_alley(s) and not B.covered(s):
                fn, r, w = rnd.choice([c for c in CLUTTER for _k in range(c[2])])
                off = B.LAP.wall_offset(i, side) + B.WALL_T + 1.2 + rnd.uniform(0.6, max(0.8, sb - 2.0 * r - 1.0)) + r
                p = B.LAP.point(i, side * off, 0.0)
                if clutter_free(p[0], p[1], r):
                    sec = B.sector_of_index(i)
                    pr = mb("s%02d_props%s" % (sec, "_near"), "props")
                    t = B.LAP.tangent[i]
                    a = math.atan2(t[1], t[0]) + rnd.choice([0.0, math.pi / 2, math.pi]) + rnd.uniform(-0.15, 0.15)
                    M = kit.world_frame(p[0], p[1], B.ground_h(p[0], p[1]), a)
                    M.translation = tr(M, (-r * 0.6, -r * 0.5, 0.0))
                    fn(pr, M, rnd)
                    USED.append((p[0], p[1], r))
                    n += 1
            s += rnd.uniform(7.0, 14.0) * (1.0 if B.HI else 1.6)
    print("district: %d clutter groups in the yards" % n)


# --------------------------------------------------------------------------
# The landmark stack, kiln groups
# --------------------------------------------------------------------------
STACK_AT = (600.0, 230.0)    # in view ahead out of T1, T5 and T9 (within the chase camera's width)


def kilns(rnd):
    # the landmark: the Ashcombe stack, 74 m, over the infield (seen from
    # T1, T2, T5, T9 and T10 over the halls), with a ring of bottle kilns
    x, y = STACK_AT
    top = chimney(x, y, 66.0, 3.4, 2.1, rnd, tint=2)
    STACK.update({"x": x, "y": y, "top": top})
    # sight lines: from the corners' apexes toward the stack, the first 160 m
    # stays low (yards, no halls), so the stack stands in view through each corner
    for nm in ("T1 Stack Corner", "T5 Kiln Door", "T9 Dock Corner", "T10 Slag Corner"):
        ax, ay = B.LAP.xy[B.I(B.S(nm, 0.5))]
        d = math.hypot(x - ax, y - ay)
        for t in range(40, 170, 16):
            f = t / d
            if f < 0.9:
                RESERVED.append((ax + (x - ax) * f, ay + (y - ay) * f, 12.0))
    for k, a in enumerate((0.3, 1.5, 2.7, 4.0, 5.2)):
        r = 34.0 + 6.0 * (k % 2)
        bottle_kiln(x + math.cos(a) * r, y + math.sin(a) * r, h=rnd.uniform(17.0, 21.0), r=rnd.uniform(6.2, 7.4), rnd=rnd)
    # bottle kilns along the lap where the yards open up
    for nm, f, side, n in (("Kiln Row", 0.62, 1, 2), ("Clay Street", 0.55, -1, 1), ("Gantry Run", 0.55, 1, 2),
                           ("Furnace Lane", 0.3, 1, 1), ("Dock Road", 0.62, -1, 2), ("Kiln Row", 0.3, -1, 1)):
        s = B.S(nm, f)
        for m in range(n):
            ii = B.I(s + (m - (n - 1) / 2) * 24.0)
            off = B.LAP.wall_offset(ii, side) + B.WALL_T + 19.0
            p = B.LAP.point(ii, side * off, 0.0)
            if B.road_clear(p[0], p[1]) < 10.0 or reserved(p[0], p[1]) or any(c.inside(p[0], p[1], 16.0) for c in B.shortcuts.CUTS):
                continue
            bottle_kiln(p[0], p[1], h=rnd.uniform(16.0, 20.0), r=rnd.uniform(6.0, 7.2), rnd=rnd)
    # the stacks by T1 (Stack Corner)
    for m in range(2):
        ii = B.I(B.S("T1 Stack Corner", 0.5) + (m - 0.5) * 20.0)
        off = B.LAP.wall_offset(ii, 1) + B.WALL_T + 24.0
        p = B.LAP.point(ii, off, 0.0)
        chimney(p[0], p[1], 48.0 - m * 8.0, 2.4, 1.5, rnd, tint=1)
    # chamber kilns in the infield yard (seen down the side streets)
    for (x0, y0, a, w) in ((560.0, 420.0, 0.0, 26.0), (380.0, 200.0, 0.4, 22.0), (700.0, 340.0, -0.3, 24.0)):
        M = kit.world_frame(x0, y0, B.ground_h(x0, y0) - 0.3, a)
        if city.lot_free(M, w, 9.0, 4.0):
            chamber_kiln(B.sector_at(x0, y0), M, w, 9.0, rnd)


# --------------------------------------------------------------------------
# Frontages: halls and works along the lap, set back at different depths
# --------------------------------------------------------------------------
def halls(rnd):
    S = B.S
    roof = lambda r: "pitch" if r.random() < 0.45 else "flat"
    styles_old = ["industrial", "warehouse", "brick", "warehouse"]
    tints_brick = [1, 2, 3, 2, 1, 16, 2]
    chunks = [
        # (from, to, side, setbacks, storeys)
        (B.L - 140.0, 270.0, 1, (6.0, 16.0), (1, 3)),
        (B.L - 140.0, 270.0, -1, (2.0, 9.0), (1, 4)),
        (325.0, 505.0, 1, (1.0, 10.0), (2, 4)),
        (325.0, 505.0, -1, (4.0, 18.0), (1, 3)),
        (S("Saggar Alley", 0.0), S("Saggar Alley", 1.0), 1, (0.5, 0.5), (3, 4)),
        (S("Saggar Alley", 0.0), S("Saggar Alley", 1.0), -1, (0.5, 0.5), (3, 4)),
        (S("Yard Gate", 0.0), S("Gantry Run", 1.0), 1, (3.0, 18.0), (1, 4)),
        (S("Yard Gate", 0.0), S("Gantry Run", 1.0), -1, (6.0, 20.0), (1, 3)),
        (S("Furnace Lane", 0.0), S("T6 Crane Chicane", 0.0), 1, (3.0, 16.0), (1, 4)),
        (S("Furnace Lane", 0.0), S("T6 Crane Chicane", 0.0), -1, (8.0, 22.0), (1, 3)),
        (S("Chicane exit", 0.1), S("Chicane exit", 1.0), 1, (4.0, 12.0), (1, 3)),
        (S("Dock Road", 0.0), S("Dock Road", 1.0), 1, (3.0, 14.0), (1, 4)),
        (S("Dock Road", 0.0), S("Dock Road", 1.0), -1, (6.0, 16.0), (1, 3)),
    ]
    brands = list(range(16))
    for s0, s1, side, sb, st in chunks:
        total = (s1 - s0) % B.L
        t = 0.0
        while t < total - 8.0:
            seg = min(total - t, rnd.uniform(45.0, 110.0))
            setback = rnd.uniform(*sb)
            n = city.frontage((s0 + t) % B.L, (s0 + t + seg) % B.L, side, setback, styles_old, st, tints_brick,
                              0.12, rnd, depth=(14.0, 34.0), ground="none", roof=roof, brands=brands,
                              gap_every=(50.0, 120.0), widths=[12.0, 18.0, 24.0, 30.0, 36.0])
            t += seg
    # behind the frontages: more halls on a loose grid, so the district never ends at the barrier
    k = 0
    x0, x1, y0, y1 = B.BOUNDS
    for gx in range(int(x0), int(x1), 46):
        for gy in range(int(y0), int(y1), 40):
            x = gx + rnd.uniform(-8, 8)
            y = gy + rnd.uniform(-8, 8)
            cr = B.road_clear(x, y)
            if cr < 24.0 or cr > 260.0:
                continue
            w, d = rnd.uniform(18.0, 36.0), rnd.uniform(14.0, 28.0)
            a = rnd.choice([0.0, math.pi / 2]) + rnd.uniform(-0.05, 0.05)
            M = kit.world_frame(x, y, B.ground_h(x, y) - 0.2, a)
            if not city.lot_free(M, w, d, 8.0):
                continue
            ok = True
            for fx in (0, 0.5, 1):
                for fy in (0, 0.5, 1):
                    v = tr(M, (w * fx, d * fy, 0))
                    if reserved(v.x, v.y) or any(c.inside(v.x, v.y, 6.0) for c in B.shortcuts.CUTS):
                        ok = False
            if not ok:
                continue
            sec = B.sector_at(x, y)
            far = cr > 70.0 and not B.HI
            H = city.building(sec, M, w, d, rnd.randint(1, 3), rnd.choice(styles_old), rnd.choice(tints_brick), lit=0.08,
                              seed=rnd.uniform(0, 500), ground="none", roof=roof(rnd), rnd=rnd, near=False, simple=far)
            if not far and rnd.random() < 0.35:
                sawtooth(sec, M, w, d, H + 0.9, rnd.choice(tints_brick))
            k += 1
    print("district: %d halls behind the frontages" % k)


# --------------------------------------------------------------------------
# Number 4 Kiln Hall round the shortcut, and the kiln door
# --------------------------------------------------------------------------
def kiln_hall(rnd):
    c = B.shortcuts.CUTS[0]
    u0, u1 = c.roof
    o = c.edge + B.WALL_T + 0.45
    HH = 13.0
    sec = B.sector_at(*c.xy[c.n // 2])
    f = mb("s%02d_facade" % sec, "facade")
    f.has_uv2 = True
    pr = mb("s%02d_props" % sec, "props")
    tint = 2
    seed = 77.37
    lit_code = 6 + 0.1
    # the long brick walls on both sides, following the floor; the eaves at HH over the floor
    us = [u0 - 1.0] + [u for u in c.u if u0 < u < u1] + [u1 + 1.0]
    for side in (1, -1):
        for a, b_ in zip(us[:-1], us[1:]):
            (pa, za, la) = c.at_u(a)[2], c.floor_at(a), c.left[c.at_u(a)[0]]
            (pb, zb, lb) = c.at_u(b_)[2], c.floor_at(b_), c.left[c.at_u(b_)[0]]
            ga = B.ground_h(pa[0] + la[0] * side * o, pa[1] + la[1] * side * o) - 1.0
            gb = B.ground_h(pb[0] + lb[0] * side * o, pb[1] + lb[1] * side * o) - 1.0
            P = lambda p, l, z: (p[0] + l[0] * side * o, p[1] + l[1] * side * o, z)
            q = [P(pa, la, ga), P(pb, lb, gb), P(pb, lb, zb + HH), P(pa, la, za + HH)]
            uvs = [(a, ga - za), (b_, gb - zb), (b_, HH), (a, HH)]
            q, uvs = kit.oriented(q, (la[0] * side, la[1] * side, 0.0), uvs)
            f.poly(q, uvs, False, [(lit_code, seed)] * 4, [city.col(tint, 0.05)] * 4)
        # pilasters every 6 m
        u = u0 + 3.0
        while u < u1 - 2.0:
            if side > 0 and abs(u - (u0 + 14.0)) < 12.5:
                u += 6.0
                continue      # the hall's name board spans these bays
            kk = c.at_u(u)[0]
            p = c.at_u(u)[2]
            l = c.left[kk]
            Mp = kit.frame((p[0] + l[0] * side * (o + 0.25), p[1] + l[1] * side * (o + 0.25), c.floor_at(u) - 1.0), c.tangent[kk])
            f.c = city.col(tint, 0.05, 0.85)
            wall_box(f, Mp, -0.45, 0.45, -0.3, 0.3, 0.0, HH + 1.3, uv2=(0.0, seed), top=True)
            u += 6.0
    f.c = (1.0, 1.0, 0.0, 1.0)
    # the roof: pitched bays across the hall (gables to the ends), slate
    u = u0 - 1.0
    span = o + 0.6
    while u < u1 + 0.5:
        ub = min(u1 + 1.0, u + 6.0)
        kk_a, kk_b = c.at_u(u)[0], c.at_u(ub)[0]
        pa, pb = c.at_u(u)[2], c.at_u(ub)[2]
        za, zb = c.floor_at(u) + HH, c.floor_at(ub) + HH
        la, lb = c.left[kk_a], c.left[kk_b]
        for side in (1, -1):
            q = [(pa[0] + la[0] * side * span, pa[1] + la[1] * side * span, za), (pb[0] + lb[0] * side * span, pb[1] + lb[1] * side * span, zb),
                 (pb[0], pb[1], zb + 4.2), (pa[0], pa[1], za + 4.2)]
            q, uvs = kit.oriented(q, (la[0] * side, la[1] * side, 1.0), [(0, 0), (6, 0), (6, span), (0, span)])
            f.poly(q, uvs, False, [(0.0, 0.0)] * 4, [city.col(14, 0.05, 0.6)] * 4)
        if B.HI:
            # roof lights down the ridge
            tg = c.tangent[kk_a]
            Mr = kit.frame((pa[0], pa[1], za + 4.2), tg)
            box(pr, Mr, 0.5, 5.0, -1.0, 1.0, 0.0, 0.5, "glass", "glass")
        u = ub
    # gable ends with a ventilator lantern
    for ue in (u0 - 1.0, u1 + 1.0):
        kk = c.at_u(ue)[0]
        p = c.at_u(ue)[2]
        l = c.left[kk]
        z = c.floor_at(ue)
        tri = [(p[0] - l[0] * span, p[1] - l[1] * span, z + HH), (p[0] + l[0] * span, p[1] + l[1] * span, z + HH), (p[0], p[1], z + HH + 4.2)]
        tg = c.tangent[kk]
        want = (-tg[0], -tg[1], 0) if ue < u0 else (tg[0], tg[1], 0)
        tri, uvs = kit.oriented(tri, want, [(0, HH), (2 * span, HH), (span, HH + 4.2)])
        f.poly(tri, uvs, False, [(0.0, seed)] * 3, [city.col(tint, 0.05)] * 3)
    # a hall sign on the long wall facing the Gantry Run
    um = u0 + 14.0
    kk = c.at_u(um)[0]
    p = c.at_u(um)[2]
    l = c.left[kk]
    tg = c.tangent[kk]
    sg = mb("s%02d_signs" % sec, "signs")
    M = kit.frame((p[0] + l[0] * (o + 0.62), p[1] + l[1] * (o + 0.62), c.floor_at(um)), (-tg[0], -tg[1]))
    rect = palette.sign_rect(palette.SIGN_INDEX["NUMBER 4"])
    # a flat board on brackets, standing clear of the curving wall
    x0, x1, z0, z1 = fit_sign(-6.5, 6.5, HH - 2.0, 1.4, rect)
    sign_face(sg, M, x0, x1, z0, z1, -1.05, rect, glow=0.0)
    box(pr, M, x0 - 0.15, x1 + 0.15, -1.0, -0.9, z0 - 0.15, z1 + 0.15, "steel_dark")
    for xb in (x0 + 0.6, x1 - 0.6):
        box(pr, M, xb - 0.06, xb + 0.06, -0.9, 0.6, z0 + 0.1, z0 + 0.22, "steel_dark")
        box(pr, M, xb - 0.06, xb + 0.06, -0.9, 0.6, z1 - 0.22, z1 - 0.1, "steel_dark")
    # inside: kiln chambers along the walls, their doors glowing
    u = u0 + 20.0
    k = 0
    while u < u1 - 16.0:
        kk = c.at_u(u)[0]
        p = c.at_u(u)[2]
        tg = c.tangent[kk]
        l = c.left[kk]
        for side in (1, -1):
            if (k + (0 if side > 0 else 1)) % 2:
                continue
            e = c.edge + B.WALL_T
            Mk = kit.frame((p[0] + l[0] * side * (e - 0.02), p[1] + l[1] * side * (e - 0.02), c.floor_at(u)),
                           (tg[0] * side, tg[1] * side))
            # the frame faces into the hall: local -y points at the road
            box(pr, Mk, -1.8, 1.8, -0.25, 0.0, 0.0, 3.8, "firebrick")
            glow_box(sec, Mk, -1.3, 1.3, -0.29, -0.24, 0.1, 3.2, strength=1.2, reach=16.0)
            box(pr, Mk, -1.9, 1.9, -0.3, 0.0, 3.8, 4.2, "iron_black")
        u += 18.0
        k += 1
    RESERVED.append((c.xy[c.n // 2][0], c.xy[c.n // 2][1], 6.0))
    _kiln_door(c, o, HH, sec, rnd)


def _kiln_door(c, o, HH, sec, rnd):
    """The big door on the hall's outer wall that faces the Kiln Door corner
    (T5). Kept as its own objects so the place script opens it on lap two:
    kiln_door (the steel door, slides up), kiln_door_glow (the open kiln
    behind it), kiln_door_frame (always there)."""
    apex_s = B.S("T5 Kiln Door", 0.5)
    ia = B.I(apex_s)
    ax, ay = B.LAP.xy[ia]
    # the hall wall point nearest the corner (left side of the cut faces the lap)
    best = None
    for k in range(c.n):
        if not (c.roof[0] + 10 < c.u[k] < c.roof[1] - 10):
            continue
        p = c.xy[k]
        l = c.left[k]
        for side in (1, -1):
            q = (p[0] + l[0] * side * o, p[1] + l[1] * side * o)
            d = math.hypot(q[0] - ax, q[1] - ay)
            if best is None or d < best[0]:
                best = (d, k, side, q)
    d, k, side, q = best
    l = c.left[k]
    tg = c.tangent[k]
    z = c.floor_at(c.u[k])
    # local frame: x along the wall, y into the hall (away from the corner), z up
    out = (l[0] * side, l[1] * side)
    fwd = (tg[0] * side, tg[1] * side) if side < 0 else (-tg[0], -tg[1])
    M = kit.frame((q[0] + out[0] * 0.05, q[1] + out[1] * 0.05, z), fwd)
    # make sure local -y looks out of the hall (toward the corner)
    o_, f_ = tr(M, (0, 0, 0)), tr(M, (0, -1, 0))
    if (f_.x - o_.x) * out[0] + (f_.y - o_.y) * out[1] < 0:
        M = kit.frame((q[0] + out[0] * 0.05, q[1] + out[1] * 0.05, z), (-fwd[0], -fwd[1]))
    W, H = 7.0, 6.2
    fr = mb("kiln_door_frame", "props")
    # steel jambs and lintel round the opening
    for x0, x1 in ((-W / 2 - 0.6, -W / 2), (W / 2, W / 2 + 0.6)):
        box(fr, M, x0, x1, -0.5, 0.0, 0.0, H + 0.8, "iron_black", faces=("front", "top", "left", "right"))
    box(fr, M, -W / 2, W / 2, -0.5, 0.0, H, H + 0.8, "iron_black", faces=("front", "bottom", "top"))
    box(fr, M, -W / 2 - 0.6, W / 2 + 0.6, -0.9, -0.5, H + 0.2, H + 0.8, "hazard_black")
    dr = mb("kiln_door", "props")
    for k2 in range(7):
        z0 = k2 * H / 7.0
        box(dr, M, -W / 2, W / 2, -0.62, -0.52, z0 + 0.02, z0 + H / 7.0 - 0.02, "rust")
    gl = mb("kiln_door_glow", "props")
    # the open kiln: a glowing face just behind the door, in front of the brick (the door uncovers it)
    box(gl, M, -W / 2, W / 2, -0.12, -0.06, 0.0, H, "kiln_glow", faces=("front", "back"))
    pr = mb("s%02d_props" % sec, "props")
    box(pr, M, -W / 2, W / 2, 0.0, 1.6, -0.02, 0.0, "soot", faces=("top",))
    # keep the way from the door to the corner open: nothing stands between them
    for f in (0.15, 0.35, 0.55, 0.75):
        RESERVED.append((q[0] + (ax - q[0]) * f, q[1] + (ay - q[1]) * f, 9.0))
    centre = tr(M, (0, -0.6, H * 0.5))
    ap = B.LAP.point(ia, 0.0, 0.0)
    look = Vector(ap)
    DOOR.update({"pos": _G((centre.x, centre.y, centre.z)), "look": _G((look.x, look.y, look.z)),
                 "width": W, "height": H, "corner_s": round(apex_s, 1), "lap": 2,
                 "colour": [1.0, 0.5, 0.18], "about": "kiln_door slides up by height on lap two; kiln_door_glow shows; "
                                                          "a warm spot light from pos toward look floods the corner"})


# --------------------------------------------------------------------------
# Cranes over the Gantry Run and Furnace Lane
# --------------------------------------------------------------------------
def cranes(rnd):
    k = 0
    for nm, f, travel in (("Gantry Run", 0.12, 18.0), ("Gantry Run", 0.42, 22.0), ("Gantry Run", 0.74, 16.0),
                          ("Furnace Lane", 0.42, 14.0), ("Yard Gate", 0.65, 12.0)):
        i = B.I(B.S(nm, f))
        t = B.LAP.tangent[i]
        p = B.LAP.point(i, 0.0, 0.0)
        o = max(B.LAP.wall_offset(i, 1), B.LAP.wall_offset(i, -1)) + B.WALL_T + 2.6
        base = B.LAP.h[i]
        name = "crane_%02d" % k
        b = kit.mb(name, "props")
        b.origin = (p[0], p[1], base)
        M = kit.frame((p[0], p[1], base), t)
        H = 17.0
        # legs (A frames) on bogies, both sides; the girder pair across; the cab
        for side in (1, -1):
            y = side * o
            box(b, M, -3.2, 3.2, y - 0.7, y + 0.7, -0.1, 0.9, "crane_yellow")
            for x in (-2.6, 2.6):
                beam(b, tr(M, (x, y, 0.9)), tr(M, (x * 0.25, y, H)), 0.7, 0.7, "crane_yellow")
            beam(b, tr(M, (-2.2, y, 6.0)), tr(M, (2.2, y, 6.0)), 0.35, 0.35, "crane_yellow")
            beam(b, tr(M, (-1.4, y, 11.0)), tr(M, (1.4, y, 11.0)), 0.28, 0.28, "crane_yellow")
            beam(b, tr(M, (-2.2, y, 6.0)), tr(M, (1.4, y, 11.0)), 0.18, 0.18, "crane_yellow")
            beam(b, tr(M, (2.2, y, 6.0)), tr(M, (-1.4, y, 11.0)), 0.18, 0.18, "crane_yellow")
            # ladder up the leg
            if B.HI:
                beam(b, tr(M, (2.9, y + 0.5, 0.9)), tr(M, (0.95, y + 0.5, H)), 0.05, 0.05, "steel_dark")
            box(b, M, -1.6, 1.6, y - 0.6, y + 0.6, H - 0.4, H + 0.6, "crane_yellow")
            for x in (-2.0, 2.0):
                cyl(b, Mx(M, x, y), 0, 0, -0.1, 0.0, 0.5, 0.5, "steel_dark", 8) if B.HI else None
        for x in (-0.9, 0.9):
            box(b, M, x - 0.35, x + 0.35, -o - 3.5, o + 3.5, H, H + 0.35, "crane_yellow")
            box(b, M, x - 0.35, x + 0.35, -o - 3.5, o + 3.5, H + 1.45, H + 1.8, "crane_yellow")
            # the girder's lattice web (phones: a plain girder face)
            y = -o - 3.5 if B.HI else o + 3.5
            if not B.HI:
                box(b, M, x - 0.3, x + 0.3, -o - 3.5, o + 3.5, H + 0.35, H + 1.45, "crane_yellow", faces=("front", "back"))
            while y < o + 3.5 - 0.1:
                y1 = min(o + 3.5, y + 1.6)
                beam(b, tr(M, (x, y, H + 0.3)), tr(M, (x, y1, H + 1.5)), 0.12, 0.12, "crane_yellow")
                box(b, M, x - 0.08, x + 0.08, y - 0.06, y + 0.06, H + 0.3, H + 1.5, "crane_yellow")
                y = y1
        # walkway and hand rail along the girders
        if B.HI:
            box(b, M, 1.25, 1.9, -o - 3.5, o + 3.5, H + 1.8, H + 1.85, "steel_dark")
            box(b, M, 1.86, 1.9, -o - 3.5, o + 3.5, H + 2.8, H + 2.85, "yellow")
            yy = -o - 3.5
            while yy <= o + 3.5:
                box(b, M, 1.86, 1.9, yy, yy + 0.04, H + 1.85, H + 2.85, "yellow")
                yy += 1.5
        box(b, M, -1.2, 1.2, o - 3.0, o - 0.4, H - 2.6, H - 0.1, "steel_dark")
        box(b, M, -1.1, 1.1, o - 2.9, o - 0.5, H - 2.0, H - 0.6, "glass", faces=("front", "back", "left", "right"))
        sg = mb("s%02d_signs" % B.sector_of_index(i), "signs")
        rect = palette.sign_rect(palette.SIGN_INDEX["FERRANT"])
        x0, x1, z0, z1 = fit_sign(-o + 2.0, o - 4.0, H + 0.9, 1.4, rect)
        Ms = kit.frame(tr(M, (-1.26, 0, 0)), (0, 0)) if False else None
        # the girder's side panel, facing the approaching cars (local -x side)
        Mg = kit.frame(tr(M, (0, 0, 0)), (-t[1], t[0]))
        o_, f_ = tr(Mg, (0, 0, 0)), tr(Mg, (0, -1, 0))
        if (f_.x - o_.x) * t[0] + (f_.y - o_.y) * t[1] > 0:
            Mg = kit.frame(tr(M, (0, 0, 0)), (t[1], -t[0]))
        sign_face(sg, Mg, x0, x1, z0, z1, -1.27, rect, glow=0.0) if False else None
        # the trolley and its hook block (a separate node: it runs across)
        tb = kit.mb(name + "_trolley", "props")
        yt = rnd.uniform(-o * 0.4, o * 0.4)
        tb.origin = tuple(tr(M, (0, yt, H + 1.8)))
        box(tb, M, -1.6, 1.6, yt - 1.4, yt + 1.4, H + 1.8, H + 3.0, "crane_yellow")
        for dx in (-0.4, 0.4):
            beam(tb, tr(M, (dx, yt, H + 1.8)), tr(M, (dx, yt, H - 7.0)), 0.04, 0.04, "steel_dark")
        box(tb, M, -0.6, 0.6, yt - 0.4, yt + 0.4, H - 8.2, H - 7.0, "yellow")
        # the rails on sleepers behind the barriers, both sides, 80 m
        for side in (1, -1):
            for s in range(-40, 41, 4):
                ii = B.I(B.LAP.s[i] + s)
                pp = B.LAP.point(ii, side * o, 0.0)
                Mr = kit.frame((pp[0], pp[1], B.LAP.h[ii] - 0.05), B.LAP.tangent[ii])
                rb = mb("s%02d_props_near" % B.sector_of_index(ii), "props")
                box(rb, Mr, -2.05, 2.05, -0.12, 0.12, 0.0, 0.16, "steel")
        a = (t[0], 0.0, -t[1])
        CRANES.append({"name": name, "axis": [round(a[0], 4), 0.0, round(a[2], 4)], "travel": travel,
                       "period": round(rnd.uniform(38.0, 56.0), 1), "phase": round(rnd.uniform(0, 1), 3),
                       "trolley": name + "_trolley", "trolley_axis": [round(-t[1], 4), 0.0, round(-t[0], 4)],
                       "trolley_travel": round(o * 0.5, 2)})
        RECTS.append((p[0] - 3, p[0] + 3, p[1] - 3, p[1] + 3))
        k += 1


# --------------------------------------------------------------------------
# The covered stretches: drying sheds and the conveyor bridge
# --------------------------------------------------------------------------
def build_roofs():
    """Replaces build_kiln.build_roofs: steel portal frames every 6 m under a
    corrugated roof over the Dock Road (the drying sheds, open sides with
    racks of greenware), and a clad steel truss carrying the conveyor over
    Saggar Alley. Both keep the roof collision build_kiln makes."""
    Z = B.ROOF_Z
    for (a, b_), kind in zip(B.LAP.low_roofs, ("conveyor", "sheds")):
        idx = [i for i in range(B.N) if B.in_span(B.LAP.s[i], (a, b_))]
        for i in idx[:-1]:
            j = (i + 1) % B.N
            sec = B.sector_of_index(i)
            wb = mb("s%02d_wall" % sec, "wall_concrete")
            wi = max(B.LAP.wall_offset(i, 1), B.LAP.wall_offset(i, -1)) + 1.5
            wj = max(B.LAP.wall_offset(j, 1), B.LAP.wall_offset(j, -1)) + 1.5
            P2 = lambda k, o, z: (B.LAP.xy[k][0] + B.LAP.left[k][0] * o, B.LAP.xy[k][1] + B.LAP.left[k][1] * o, z)
            zi, zj = B.LAP.h[i] + Z, B.LAP.h[j] + Z
            # soffit (lit by the strips: alpha 0) and, for the sheds, corrugated roof planes above
            q = [P2(i, -wi, zi), P2(j, -wj, zj), P2(j, wj, zj), P2(i, wi, zi)]
            q, uvs = kit.oriented(q, (0, 0, -1), [(B.LAP.s[i], 0), (B.LAP.s[i] + 2, 0), (B.LAP.s[i] + 2, 14), (B.LAP.s[i], 14)])
            wb.poly(q, uvs, False, None, [(1.0, 0.7, 0.55, 0.0)] * 4)
            if kind == "sheds":
                for side in (1, -1):
                    q = [P2(i, side * (wi + 2.0), zi + 0.8), P2(j, side * (wj + 2.0), zj + 0.8), P2(j, 0.0, zj + 4.0), P2(i, 0.0, zi + 4.0)]
                    q, uvs = kit.oriented(q, (side * B.LAP.left[i][0], side * B.LAP.left[i][1], 1.0),
                                          [(B.LAP.s[i], 0), (B.LAP.s[i] + 2, 0), (B.LAP.s[i] + 2, 9), (B.LAP.s[i], 9)])
                    wb.poly(q, uvs, False, None, [(1.0, 0.85, 0.45, 1.0)] * 4)
            else:
                for zz, want in ((zi + 4.2, (0, 0, 1)),):
                    q = [P2(i, -wi, zz), P2(j, -wj, zz), P2(j, wj, zz), P2(i, wi, zz)]
                    q, uvs = kit.oriented(q, want, [(B.LAP.s[i], 0), (B.LAP.s[i] + 2, 0), (B.LAP.s[i] + 2, 14), (B.LAP.s[i], 14)])
                    wb.poly(q, uvs, False, None, [(1.0, 0.85, 0.45, 1.0)] * 4)
                for side in (1, -1):
                    q = [P2(i, side * wi, zi), P2(j, side * wj, zj), P2(j, side * wj, zj + 4.2), P2(i, side * wi, zi + 4.2)]
                    q, uvs = kit.oriented(q, (side * B.LAP.left[i][0], side * B.LAP.left[i][1], 0.0),
                                          [(B.LAP.s[i], 0), (B.LAP.s[i] + 2, 0), (B.LAP.s[i] + 2, 4.2), (B.LAP.s[i], 4.2)])
                    wb.poly(q, uvs, False, None, [(1.0, 0.85, 0.45, 1.0)] * 4)
        # frames
        s = a
        step = 6.0 if kind == "sheds" else 8.0
        while s <= b_ + 0.1:
            i = B.I(s)
            sec = B.sector_of_index(i)
            pr = mb("s%02d_props" % sec, "props")
            M = B.frame_at(i, 0.0)
            M.translation.z = B.LAP.h[i]
            for side in (1, -1):
                o = B.LAP.wall_offset(i, side) + B.WALL_T + 0.6
                box(pr, M, -0.2, 0.2, side * o - 0.2, side * o + 0.2, -0.3, Z + (0.8 if kind == "sheds" else 4.2), "steel_dark")
            if kind == "sheds" and B.HI:
                w = max(B.LAP.wall_offset(i, 1), B.LAP.wall_offset(i, -1)) + 1.5
                box(pr, M, -0.15, 0.15, -w, w, Z - 0.45, Z, "steel_dark")
                # greenware drying racks outside the walls
                for side in (1, -1):
                    o = B.LAP.wall_offset(i, side) + B.WALL_T + 1.6
                    box(pr, M, 0.4, 5.4, side * o - 0.5, side * o + 0.5, 0.0, 2.2, "pallet", faces=("front", "back", "top"))
                    for zz in (0.6, 1.2, 1.8):
                        box(pr, M, 0.5, 5.3, side * o - 0.45, side * o + 0.45, zz, zz + 0.25, "saggar", faces=("top", "front", "back"))
            s += step
        # a sign on each mouth
        for s_end, look in ((a, -1), (b_, 1)):
            i = B.I(s_end)
            sec = B.sector_of_index(i)
            sg = mb("s%02d_signs" % sec, "signs")
            t = B.LAP.tangent[i]
            M = kit.frame(B.LAP.point(i, 0.0, 0.0), (-t[0], -t[1]) if look < 0 else (t[0], t[1]))
            rect = palette.sign_rect(palette.SIGN_INDEX["DRYING SHEDS" if kind == "sheds" else "ASHCOMBE"])
            x0, x1, z0, z1 = fit_sign(-7.0, 7.0, B.ROOF_Z + 2.0, 1.6, rect)
            # the sign faces the oncoming cars on the entry only
            if look < 0:
                M2 = kit.frame(B.LAP.point(i, 0.0, 0.0), (t[0], t[1]))
                o_, f_ = tr(M2, (0, 0, 0)), tr(M2, (0, -1, 0))
                Mf = kit.frame((B.LAP.xy[i][0], B.LAP.xy[i][1], B.LAP.h[i]), (-t[1], t[0]))
                Mf = kit.frame((B.LAP.xy[i][0] - t[0] * 0.3, B.LAP.xy[i][1] - t[1] * 0.3, B.LAP.h[i]), (t[1], -t[0]))
                sign_face(sg, Mf, x0, x1, z0, z1, 0.0, rect, glow=0.15)


# --------------------------------------------------------------------------
# Furniture: lamps, fences, hoardings, stands, boards
# --------------------------------------------------------------------------
def lamps():
    for side in (1, -1):
        s = 10.0 if side > 0 else 30.0
        while s < B.L:
            i = B.I(s)
            if not B.in_alley(s) and not B.covered(s) and not any(B.shortcuts.is_open((i + d) % B.N, side) for d in range(-4, 5)) \
                    and B.pit_depth(*B.LAP.point(i, side * (B.LAP.wall_offset(i, side) + 1.3), 0.0)[:2]) == 0:
                props.lamp(i, side, "sodium" if (int(s / 400) % 2) else "mast", 11.0)
            s += 30.0


def stands(rnd):
    """Temporary stands where the crowd sees the corners: the grid, Stack
    Corner, the Kiln Door corner and the Crane Chicane."""
    out = []
    for nm, f, side, length in (("Kiln Row", 0.82, 1, 60.0), ("T1 Stack Corner", 0.4, 1, 36.0), ("T5 Kiln Door", 0.6, 1, 34.0),
                                ("T7 Crane Chicane", 0.5, 1, 40.0), ("T9 Dock Corner", 0.4, 1, 30.0)):
        s = B.S(nm, f)
        i = B.I(s)
        o = B.LAP.wall_offset(i, side) + B.WALL_T + 6.5
        p = B.LAP.point(i, side * o, 0.0)
        t = B.LAP.tangent[i]
        if abs(B.LAP.kappa_smooth[i]) > 1e-3:
            # on a corner: a straight stand across the outside, facing the apex
            l = B.LAP.left[i]
            fx, fy = -l[0] * side, -l[1] * side
            x0, y0 = p[0] - fy * length / 2 * -1, p[1] + fx * length / 2 * -1
            ax, ay = (-fy, fx)
            x0, y0 = p[0] - ax * length / 2, p[1] - ay * length / 2
            x1, y1 = p[0] + ax * length / 2, p[1] + ay * length / 2
        else:
            fx, fy = -B.LAP.left[i][0] * side, -B.LAP.left[i][1] * side
            x0, y0 = p[0] - t[0] * length / 2, p[1] - t[1] * length / 2
            x1, y1 = p[0] + t[0] * length / 2, p[1] + t[1] * length / 2
        ok = all(B.road_clear(x0 + (x1 - x0) * k / 6, y0 + (y1 - y0) * k / 6) > 1.0 for k in range(7))
        if not ok:
            continue
        props.grandstand(x0, y0, x1, y1, (fx, fy), 8, B.sector_of_index(i), rnd)
        cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
        RESERVED.append((cx, cy, length / 2 + 4.0))
        out.append(nm)
    print("district: stands at", ", ".join(out))


def furniture(rnd):
    S = B.S
    props.build_fence()
    props.hoardings(B.L - 120.0, B.L - 1.0, -1, [0, 8, 1, 2], glow=0.0)
    props.hoardings(2.0, 110.0, -1, [8, 0, 5, 12], glow=0.0)
    props.hoardings(S("Clay Street", 0.1), S("Clay Street", 0.9), 1, [2, 6, 11], glow=0.0)
    props.hoardings(S("Gantry Run", 0.05), S("Gantry Run", 0.55), -1, [4, 9, 13, 24], glow=0.0)
    props.hoardings(S("Furnace Lane", 0.05), S("Furnace Lane", 0.55), 1, [8, 1, 10, 24], glow=0.0)
    props.hoardings(S("Chicane exit", 0.1), S("Chicane exit", 0.9), 1, [7, 15, 3], glow=0.0)
    props.hoardings(S("Dock Road", 0.65), S("Dock Road", 0.95), 1, [0, 8, 1, 12], glow=0.0)
    props.braking_boards()
    stands(rnd)
    # no crowd standing at the wall: everyone watches from the stands, 8 m and more from the racing line


# --------------------------------------------------------------------------
def door_yard(rnd):
    """The yard between the kiln door and the corner: a kiln car track out of
    the door (rails on sleepers), kiln cars and brick pallets on it, saggar
    stacks, a forklift, and steam from the floor vents."""
    if not DOOR:
        return
    gp, gl = DOOR["pos"], DOOR["look"]
    px, py = gp[0], -gp[2]
    lx, ly = gl[0], -gl[2]
    dx, dy = lx - px, ly - py
    dl = math.hypot(dx, dy)
    ux, uy = dx / dl, dy / dl
    a = math.atan2(uy, ux)
    sec = B.sector_at(px, py)
    pr = mb("s%02d_props" % sec, "props")
    run = max(8.0, dl - 26.0)
    # the track: two rails, sleepers every 0.8 m (1.2 m on phones)
    t = 0.6
    while t < run:
        x, y = px + ux * t, py + uy * t
        z = B.ground_h(x, y) + 0.08
        M = kit.world_frame(x, y, z, a)
        box(pr, M, -0.11, 0.11, -0.9, 0.9, -0.06, 0.06, "wood_dark")
        t += 0.8 if B.HI else 1.2
    for side in (-0.55, 0.55):
        t = 0.0
        while t < run:
            t1 = min(run, t + 6.0)
            x0, y0 = px + ux * t - uy * side, py + uy * t + ux * side
            x1, y1 = px + ux * t1 - uy * side, py + uy * t1 + ux * side
            beam(pr, (x0, y0, B.ground_h(x0, y0) + 0.16), (x1, y1, B.ground_h(x1, y1) + 0.16), 0.07, 0.12, "steel")
            t = t1
    # kiln cars on the track, coming out of the kiln
    for t in (4.0, 8.2):
        if t + 3.0 > run:
            break
        x, y = px + ux * t, py + uy * t
        M = kit.world_frame(x, y, B.ground_h(x, y) + 0.1, a)
        M.translation = tr(M, (0.0, -0.8, 0.0))
        kiln_car(pr, M, rnd)
    # pallets and saggars along both sides, a forklift, a gas tank
    k = 0
    for t in range(3, int(run), 5):
        for side in (-1, 1):
            x = px + ux * t - uy * side * rnd.uniform(3.2, 6.0)
            y = py + uy * t + ux * side * rnd.uniform(3.2, 6.0)
            if not clutter_free(x, y, 1.2):
                continue
            M = kit.world_frame(x, y, B.ground_h(x, y), a + rnd.uniform(-0.2, 0.2))
            [brick_pallets, saggar_stack, brick_pallets, forklift][k % 4](pr, M, rnd)
            USED.append((x, y, 1.6))
            k += 1
    # steam from the floor vents (cooling ware): dressing/street.gd draws it
    for t, side in ((2.5, 1.6), (6.0, -2.4), (11.0, 2.2)):
        x = px + ux * t - uy * side
        y = py + uy * t + ux * side
        z = B.ground_h(x, y) + 0.05
        Mg = kit.world_frame(x, y, z, a)
        box(pr, Mg, -0.6, 0.6, -0.4, 0.4, -0.02, 0.03, "iron_black")
        props.STEAM.append((x, y, z + 0.03, 0.9, 0))


def water_tower(x, y, rnd):
    sec = B.sector_at(x, y)
    pr = mb("s%02d_props" % sec, "props")
    z = B.ground_h(x, y)
    M = kit.world_frame(x, y, z, rnd.uniform(0, 1.0))
    H = 22.0
    for (lx, ly) in ((-3, -3), (3, -3), (3, 3), (-3, 3)):
        beam(pr, tr(M, (lx * 1.2, ly * 1.2, 0)), tr(M, (lx, ly, H)), 0.35, 0.35, "rust")
    for hh in (6.0, 12.0, 18.0):
        f = hh / H
        r = 3.6 - 0.6 * f
        for (a0, a1) in (((-r, -r), (r, -r)), ((r, -r), (r, r)), ((r, r), (-r, r)), ((-r, r), (-r, -r))):
            beam(pr, tr(M, (a0[0], a0[1], hh)), tr(M, (a1[0], a1[1], hh)), 0.16, 0.16, "rust")
    cyl(pr, M, 0, 0, H, H + 7.0, 5.2, 5.2, "rust", 16 if B.HI else 8)
    cyl(pr, M, 0, 0, H + 7.0, H + 8.6, 5.3, 0.6, "steel_dark", 16 if B.HI else 8)
    sg = mb("s%02d_signs" % sec, "signs")
    RESERVED.append((x, y, 9.0))


def silos(x, y, a, rnd):
    sec = B.sector_at(x, y)
    pr = mb("s%02d_props" % sec, "props")
    z = B.ground_h(x, y)
    M = kit.world_frame(x, y, z, a)
    for k in range(3):
        cyl(pr, M, k * 8.2, 0, 0, 3.0, 0.5, 0.5, "steel_dark", 6) if False else None
        cyl(pr, M, k * 8.2, 0, 4.0, 26.0, 3.8, 3.8, "concrete", 16 if B.HI else 8)
        cyl(pr, M, k * 8.2, 0, 1.0, 4.0, 0.9, 3.8, "concrete", 16 if B.HI else 8, caps=False)
        for (lx, ly) in ((-2.6, -2.6), (2.6, -2.6), (2.6, 2.6), (-2.6, 2.6)):
            box(pr, M, k * 8.2 + lx - 0.3, k * 8.2 + lx + 0.3, ly - 0.3, ly + 0.3, 0.0, 4.2, "concrete_dark")
    box(pr, M, -4.0, 20.4, -2.0, 2.0, 26.0, 29.0, "galvanised")
    beam(pr, tr(M, (20.4, 0, 27.5)), tr(M, (44.0, 0, 3.0)), 1.6, 1.4, "galvanised")
    sg = mb("s%02d_signs" % sec, "signs")
    rect = palette.sign_rect(palette.SIGN_INDEX["QUARRELL"])
    Ms = kit.world_frame(x, y, z, a)
    x0, x1, z0, z1 = fit_sign(-3.0, 19.4, 27.5, 1.9, rect)
    sign_face(sg, Ms, x0, x1, z0, z1, -2.05, rect, glow=0.0)
    for k in range(3):
        RESERVED.append((tr(M, (k * 8.2, 0, 0)).x, tr(M, (k * 8.2, 0, 0)).y, 7.0))


def gasholder(x, y, rnd):
    """A disused gasholder guide frame: a ring of lattice columns with three
    tiers of girders, the bell long gone."""
    sec = B.sector_at(x, y)
    pr = mb("s%02d_props" % sec, "props")
    z = B.ground_h(x, y)
    M = kit.world_frame(x, y, z, 0.0)
    R, H, n = 24.0, 30.0, 14 if B.HI else 10
    for k in range(n):
        a0 = 2 * math.pi * k / n
        a1 = 2 * math.pi * (k + 1) / n
        p0 = (math.cos(a0) * R, math.sin(a0) * R)
        p1 = (math.cos(a1) * R, math.sin(a1) * R)
        beam(pr, tr(M, (p0[0], p0[1], 0)), tr(M, (p0[0], p0[1], H)), 0.6, 0.6, "iron_green")
        for hh in (10.0, 20.0, H):
            beam(pr, tr(M, (p0[0], p0[1], hh)), tr(M, (p1[0], p1[1], hh)), 0.4, 0.4, "iron_green")
        if B.HI:
            beam(pr, tr(M, (p0[0], p0[1], 0.5)), tr(M, (p1[0], p1[1], 10.0)), 0.16, 0.16, "iron_green")
            beam(pr, tr(M, (p1[0], p1[1], 10.0)), tr(M, (p0[0], p0[1], 20.0)), 0.16, 0.16, "iron_green")
    cyl(pr, M, 0, 0, -0.3, 0.4, R - 1.0, R - 1.0, "concrete_dark", 24 if B.HI else 12)
    RESERVED.append((x, y, R + 4.0))


def luffing_crane(x, y, a, rnd):
    sec = B.sector_at(x, y)
    pr = mb("s%02d_props" % sec, "props")
    z = B.ground_h(x, y)
    M = kit.world_frame(x, y, z, a)
    for (lx, ly) in ((-4, -4), (4, -4), (4, 4), (-4, 4)):
        beam(pr, tr(M, (lx, ly, 0)), tr(M, (lx * 0.4, ly * 0.4, 14.0)), 0.7, 0.7, "red")
    box(pr, M, -3.0, 3.0, -3.0, 3.0, 14.0, 17.0, "red")
    box(pr, M, -2.4, 4.4, -2.2, 2.2, 17.0, 22.0, "white_paint")
    beam(pr, tr(M, (0, 0, 22.0)), tr(M, (0, 0, 32.0)), 0.8, 0.8, "red")
    beam(pr, tr(M, (2.0, 0, 18.0)), tr(M, (34.0, 0, 38.0)), 1.1, 1.1, "red")
    beam(pr, tr(M, (0, 0, 32.0)), tr(M, (34.0, 0, 38.0)), 0.12, 0.12, "steel_dark")
    beam(pr, tr(M, (34.0, 0, 38.0)), tr(M, (34.0, 0, 20.0)), 0.06, 0.06, "steel_dark")
    box(pr, M, -6.0, -2.4, -2.0, 2.0, 17.0, 20.0, "concrete_dark")
    RESERVED.append((x, y, 8.0))


def gable_sign(x, y, a, rnd, brand="MARLSTONE"):
    """A tall brick warehouse end with the works' name painted across it."""
    sec = B.sector_at(x, y)
    M = kit.world_frame(x, y, B.ground_h(x, y) - 0.2, a)
    if not city.lot_free(M, 22.0, 30.0, 4.0):
        return False
    H = city.building(sec, M, 22.0, 30.0, 4, "warehouse", 2, lit=0.05, seed=rnd.uniform(0, 500), ground="none",
                      roof="pitch", rnd=rnd, near=True, detail=True)
    sg = mb("s%02d_signs" % sec, "signs")
    rect = palette.sign_rect(palette.SIGN_INDEX[brand])
    x0, x1, z0, z1 = fit_sign(1.0, 21.0, H - 2.2, 2.0, rect)
    sign_face(sg, M, x0, x1, z0, z1, -0.08, rect, glow=0.0)
    return True


def end_views(rnd):
    """Each straight ends on its own landmark, seen down its length."""
    S = B.S
    def ahead(sec_name, dist, lat=0.0):
        i = B.I(S(sec_name, 1.0))
        t = B.LAP.tangent[i]
        x, y = B.LAP.xy[i]
        l = B.LAP.left[i]
        return x + t[0] * dist + l[0] * lat, y + t[1] * dist + l[1] * lat, math.atan2(t[1], t[0])
    placed = []
    # Clay Street ends on the Marlstone warehouse gable (beyond T2)
    for d in (55.0, 70.0, 85.0):
        x, y, a = ahead("Clay Street", d, -6.0)
        if B.road_clear(x - 11, y) > 6.0 and gable_sign(x - 11 * math.sin(a), y, a + math.pi / 2, rnd):
            placed.append("Marlstone gable")
            break
    # Saggar Alley ends on the water tower (beyond T3)
    for d in (50.0, 65.0, 80.0):
        x, y, a = ahead("Saggar Alley", d)
        if B.road_clear(x, y) > 10.0 and not reserved(x, y):
            water_tower(x, y, rnd)
            placed.append("water tower")
            break
    # the Gantry Run ends on the clay silos beyond the Kiln Door corner
    for d in (60.0, 80.0, 100.0):
        x, y, a = ahead("Gantry Run", d, -4.0)
        if all(B.road_clear(x + math.cos(a + math.pi / 2) * k * 8.2, y + math.sin(a + math.pi / 2) * k * 8.2) > 8.0 for k in range(3)):
            silos(x, y, a + math.pi / 2, rnd)
            placed.append("silos")
            break
    # Furnace Lane ends on the dock crane beyond the chicane and T9
    for d in (70.0, 90.0, 110.0):
        x, y, a = ahead("Chicane exit", d, 6.0)
        if B.road_clear(x, y) > 10.0 and not reserved(x, y):
            luffing_crane(x, y, a + math.pi, rnd)
            placed.append("dock crane")
            break
    # the Dock Road ends on the old gasholder beyond T10
    for d in (70.0, 95.0, 120.0):
        x, y, a = ahead("Dock Road", d, -10.0)
        if B.road_clear(x, y) > 30.0 and not reserved(x, y):
            gasholder(x, y, rnd)
            placed.append("gasholder")
            break
    # the two great stacks, each standing at the end of a long straight's
    # axis: the Ashcombe stack beyond Stack Corner (seen down all of Kiln Row,
    # out of T10 and into T1), the Brennor stack beyond Slag Corner (seen down
    # all of the Dock Road, out of T9 and into T10), 92 m and 84 m
    for sec_name, d, lat, h, name in (("Kiln Row", 90.0, 14.0, 92.0, "ashcombe"), ("Dock Road", 150.0, -16.0, 84.0, "brennor")):
        for dd in (d, d + 20.0, d + 40.0):
            x, y, a = ahead(sec_name, dd, lat)
            if B.road_clear(x, y) > 12.0 and not reserved(x, y):
                top = chimney(x, y, h, 4.2, 2.5, rnd, tint=2)
                LANDMARKS.append({"name": name, "pos": _G((x, y, top))})
                placed.append(name + " stack")
                break
    print("district: end views:", ", ".join(placed))


def build_district():
    rnd = random.Random(31)
    USED.clear()
    kiln_hall(random.Random(5))
    end_views(random.Random(19))
    kilns(random.Random(7))
    cranes(random.Random(9))
    halls(random.Random(11))
    furniture(random.Random(13))
    lamps()
    door_yard(random.Random(23))
    yards(random.Random(17))
    kiln_smoke()
    props.write_steam()
    print("district: %d kiln glows, %d cranes, door %s" % (len(GLOWS), len(CRANES), "yes" if DOOR else "no"))


def kiln_smoke():
    """Heat shimmer and vapour from the bottle kilns' tops and the drying sheds
    (steam plumes, dressing/street.gd)."""
    for cx, cy, r in list(RESERVED):
        pass
    for p in KILN_TOPS:
        props.STEAM.append((p[0], p[1], p[2], 1.4, 0))


KILN_TOPS = []
LANDMARKS = []


def write_extras(out):
    import json, os
    with open(os.path.join(out, "crowd.json"), "w") as f:
        json.dump({"about": "Desktop spectators, stand seats and standing crowds (build_kiln.py, district.py). "
                            "[x, y, z, yaw, standing]", "seats": props.CROWD}, f)
    p = os.path.join(out, "place.json")
    pj = json.load(open(p)) if os.path.exists(p) else {}
    pj["cranes"] = CRANES
    pj["kiln_door"] = DOOR
    pj["stack"] = _G((STACK.get("x", 0), STACK.get("y", 0), STACK.get("top", 0)))
    pj["landmarks"] = LANDMARKS
    json.dump(pj, open(p, "w"), indent=1)
    print("wrote crowd.json %d spectators; place.json cranes %d" % (len(props.CROWD), len(CRANES)))
