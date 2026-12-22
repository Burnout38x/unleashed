"""Kiln District's street furniture and race build (research section 5.4,
5.5 and the block notes): street lamps by district, the debris fence on the
barriers, trees in grates, grandstands with crowds, the start gantry, race
light rigs, hoardings, lantern strings, traffic lights, bollards, benches and
bins, the pier light, boats, the docks' cranes and containers, the tram and
the train in the yard.

Every lamp is also listed for the light map (make_lightmap.py), so its pool
of light is baked into the street from above; heads glow through the props
palette's emissive swatches.
"""
import math, random
from mathutils import Vector, Matrix
import kit, palette
from kit import mb, tr, box, cyl, beam, tube

B = None
LAMPS = []     # (x, y, z, r, g, b, foot E, reach)
# desktop crowd, one figure a spectator, in Godot axes: [x, y, z, yaw facing
# the track (radians about +Y, 0 = facing +Z), standing]; build_lowtide.py
# writes it to crowd.json and place.gd draws it instanced (dressing/crowd.gd)
CROWD = []
CROWD_RND = random.Random(5)

K_SODIUM = (1.0, 0.72, 0.38)
K_WARM = (1.0, 0.78, 0.52)
K_NEUTRAL = (1.0, 0.88, 0.72)
K_COOL = (0.86, 0.92, 1.0)
K_RACE = (0.95, 0.97, 1.0)


def init(b):
    global B
    B = b
    LAMPS.clear()
    CROWD.clear()
    CROWD_RND.seed(5)


def crowd_seat(p, face, standing):
    """One spectator for the desktop crowd: p the seat top (seated) or 0.42 m
    above the feet (standing), Blender axes; face the (x, y) they look to."""
    CROWD.append([round(p[0], 3), round(p[2], 3), round(-p[1], 3),
                  round(math.atan2(face[0], -face[1]), 4), 1 if standing else 0])


def lamp_list():
    import city
    out = []
    for l in LAMPS + city.LIGHTS:
        h = max(1.0, l[2] - B.ground_h(l[0], l[1]))
        out.append([round(v, 3) for v in l] + [round(h, 2)])
    return out


def near(sec):
    return mb("s%02d_props_near" % sec, "props")


def far(sec):
    return mb("s%02d_props" % sec, "props")


def signs(sec, near_=True):
    return mb("s%02d_signs%s" % (sec, "_near" if near_ else ""), "signs")


# --------------------------------------------------------------------------
# Lamps
# --------------------------------------------------------------------------
LAMP_PLAN = [
    # (s0, s1, spacing, kind, height, sides) kind: wall, pole, mast, led, sodium
    (2995.0, 270.0, 40.0, "mast", 12.0, (1,)),
    (270.0, 534.0, 30.0, "wall", 4.6, (1, -1)),
    (534.0, 640.0, 28.0, "wall", 4.6, (1, -1)),
    (640.0, 780.0, 35.0, "pole", 8.0, (1, -1)),
    (780.0, 975.0, 36.0, "led", 10.0, (1, -1)),
    (975.0, 1101.0, 32.0, "pole", 8.0, (1, -1)),
    (1101.0, 1380.0, 40.0, "led", 12.0, (1, -1)),
    (1380.0, 1440.0, 30.0, "mast", 12.0, (1,)),
    (1440.0, 2085.0, 40.0, "mast", 14.0, (1,)),
    (1450.0, 2085.0, 40.0, "pole", 8.0, (-1,)),
    (2085.0, 2130.0, 30.0, "pole", 8.0, (1, -1)),
    (2130.0, 2390.0, 32.0, "led", 10.0, (1, -1)),
    (2390.0, 2625.0, 25.0, "pole", 8.0, (1, -1)),
    (2625.0, 2690.0, 25.0, "sodium", 10.0, (1, -1)),
    (2890.0, 2995.0, 25.0, "sodium", 10.0, (1, -1)),
]


def lamp(i, side, kind, h, stagger=0.0):
    sec = B.sector_of_index(i)
    off = B.LAP.wall_offset(i, side) + B.WALL_T + 0.7
    p = B.LAP.point(i, side * off, 0.0)
    base = B.pave_z(i, side) if not B.in_span(B.LAP.s[i], B.LAP.deck) else p[2] + 1.0
    t = B.LAP.tangent[i]
    M = kit.frame((p[0], p[1], base), t)    # local y points left of travel; arm reaches to the road
    arm = -side * 1.8
    sw_pole = {"wall": "iron_black", "pole": "iron_green", "mast": "galvanised", "led": "steel_dark",
               "sodium": "galvanised"}[kind]
    head = {"wall": "lamp_warm", "pole": "lamp_neutral", "mast": "lamp_neutral", "led": "lamp_cool",
            "sodium": "lamp_sodium"}[kind]
    colour = {"wall": K_WARM, "pole": K_NEUTRAL, "mast": K_NEUTRAL, "led": K_COOL, "sodium": K_SODIUM}[kind]
    foot = {"wall": 1.1, "pole": 1.15, "mast": 1.25, "led": 1.2, "sodium": 1.05}[kind]
    seg = 8 if B.HI else 4
    pr = far(sec) if kind in ("mast",) else near(sec)
    if kind == "wall":
        # a bracket lamp on a slim post at the kerb (old quarter cast iron)
        cyl(pr, M, 0, 0, 0, h, 0.09, 0.07, sw_pole, seg)
        beam(pr, tr(M, (0, 0, h - 0.1)), tr(M, (0, arm * 0.6, h)), 0.06, 0.06, sw_pole)
        hp = tr(M, (0, arm * 0.6, h - 0.35))
        box(pr, kit.frame(hp, t), -0.18, 0.18, -0.18, 0.18, 0.0, 0.42, head, "iron_black")
        lx, ly, lz = hp.x, hp.y, hp.z
    else:
        cyl(pr, M, 0, 0, 0, h, 0.14 if kind != "mast" else 0.2, 0.08, sw_pole, seg)
        tip = tr(M, (0, arm, h + 0.2))
        beam(pr, tr(M, (0, 0, h - 0.2)), tip, 0.08, 0.08, sw_pole)
        hm = kit.frame((tip.x, tip.y, tip.z - 0.12), t)
        if B.HI:
            box(pr, hm, -0.35, 0.35, -0.22, 0.22, -0.1, 0.06, sw_pole)
            box(pr, hm, -0.3, 0.3, -0.17, 0.17, -0.13, -0.1, head)
        else:
            box(pr, hm, -0.32, 0.32, -0.2, 0.2, -0.13, 0.04, head, sw_pole, faces=("bottom", "top", "front", "back"))
        lx, ly, lz = tip.x, tip.y, tip.z - 0.2
    LAMPS.append((lx, ly, lz, colour[0], colour[1], colour[2], foot, h * 3.2))


def build_lamps():
    for (s0, s1, sp, kind, h, sides) in LAMP_PLAN:
        total = (s1 - s0) % B.L
        for side in sides:
            t = sp * (0.25 if side > 0 else 0.75) if len(sides) > 1 else sp * 0.5
            while t < total:
                s = (s0 + t) % B.L
                i = B.I(s)
                if not B.in_span(s, B.LAP.tunnel):
                    lamp(i, side, kind, h)
                t += sp
    # race light towers at the grid and the Quay Corner, 5,000 K aimed along the road
    for s, side in ((-90.0, 1), (-20.0, 1), (40.0, 1), (110.0, 1), (2070.0, -1), (2110.0, 1)):
        race_tower(B.I(s % B.L), side)
    # side streets and the fill: lamps on a 34 m street grid where nothing stands
    rnd = random.Random(5)
    import city
    for gx in range(-330, 1330, 34):
        for gy in range(-260, 900, 34):
            x, y = gx + 1.0, gy + 1.0
            if B.is_water(x, y) or (int(math.floor(x / 2)), int(math.floor(y / 2))) in city.OCC:
                continue
            clear = B.road_clear(x, y)
            if clear < 6.0 or clear > 260.0:
                continue
            z = B.ground_h(x, y)
            kind = "sodium" if city._in(city.WORKS_YARD, x, y) or city._in(city.DOCKS, x, y) else \
                "led" if x > 460 and y > 520 else "pole"
            col = {"sodium": K_SODIUM, "led": K_COOL, "pole": K_WARM}[kind]
            if rnd.random() < 0.75:
                LAMPS.append((x, y, z + 7.0, col[0], col[1], col[2], 0.8, 22.0))
                if not B.HI and clear > 60.0:
                    continue
                sec = B.sector_at(x, y)
                pr = near(sec)
                M = kit.frame((x, y, z), (1, 0))
                cyl(pr, M, 0, 0, 0, 7.0, 0.1, 0.07, "iron_black", 5)
                box(pr, M, -0.25, 0.25, -0.25, 0.25, 7.0, 7.3, "lamp_warm" if kind == "pole" else "lamp_sodium" if kind == "sodium" else "lamp_cool")


def race_tower(i, side):
    """A portable 14 m race light mast: trailer, telescopic pole, a bank of
    six heads aimed along the road."""
    sec = B.sector_of_index(i)
    off = B.LAP.wall_offset(i, side) + B.WALL_T + 2.0
    p = B.LAP.point(i, side * off, 0.0)
    base = B.pave_z(i, side)
    t = B.LAP.tangent[i]
    M = kit.frame((p[0], p[1], base), t)
    pr = far(sec)
    box(pr, M, -1.6, 1.6, -0.8, 0.8, 0.3, 1.1, "yellow")
    cyl(pr, M, 0, 0, 1.1, 14.0, 0.16, 0.1, "galvanised", 6)
    hm = kit.frame(tr(M, (0, 0, 14.0)), t)
    box(pr, hm, -1.3, 1.3, -0.15, 0.15, -0.6, 0.6, "steel_dark")
    for a in range(3):
        for c in range(2):
            box(pr, hm, -1.15 + a * 0.85, -0.45 + a * 0.85, -side * 0.18 - 0.02, -side * 0.18 + 0.02,
                -0.5 + c * 0.55, -0.05 + c * 0.55, "lamp_race")
    q = tr(M, (0, -side * 6.0, 14.0))
    LAMPS.append((q.x, q.y, q.z, K_RACE[0], K_RACE[1], K_RACE[2], 1.0, 55.0))


# --------------------------------------------------------------------------
# Debris fence on the barriers, hoardings, crowds
# --------------------------------------------------------------------------
build_fence_skip = None


def build_fence():
    """Chain link panels from the barrier top to 3.5 m above the road, both
    faces (signs material, u >= 3.5: wires drawn in metres), and posts every
    3 m (desktop)."""
    pairs = B.VIS
    if not B.HI:
        # phones: long panels on the straights (the wires are drawn in metres)
        pairs = []
        k = 0
        while k < B.N:
            st = 1
            for c in (8, 6, 4, 2):
                if k + c <= B.N and all(abs(B.LAP.kappa_smooth[(k + t) % B.N]) < 1 / 900.0 for t in range(c + 1)) \
                        and abs(B.LAP.h[(k + c) % B.N] - B.LAP.h[k] - (B.LAP.h[(k + c // 2) % B.N] - B.LAP.h[k]) * 2) < 0.05:
                    st = c
                    break
            pairs.append((k, (k + st) % B.N))
            k += st
    for i, j in pairs:
        s = B.LAP.s[i]
        if B.in_span(s, B.LAP.tunnel) or B.in_span(s, (B.LAP.cutting[0] + 10, B.LAP.tunnel[0])) \
                or B.in_span(s, (B.LAP.tunnel[1], B.LAP.cutting[1])):
            continue
        if build_fence_skip is not None and build_fence_skip(s):
            continue
        sec = B.sector_of_index(i)
        sg = mb("s%02d_signs" % sec, "signs")
        for side in (1, -1):
            if B.shortcuts.is_open(i, side) or B.shortcuts.is_open(j, side):
                continue
            oi = B.LAP.wall_offset(i, side) + 0.31
            oj = B.LAP.wall_offset(j, side) + 0.31
            zi = B.LAP.point(i, side * oi, 0)[2]
            zj = B.LAP.point(j, side * oj, 0)[2]
            P = lambda k, o, z: (B.LAP.xy[k][0] + B.LAP.left[k][0] * side * o, B.LAP.xy[k][1] + B.LAP.left[k][1] * side * o, z)
            s0 = s
            s1 = s + ((j - i) % B.N) * B.LAP.step
            q = [P(i, oi, zi + B.WALL_H), P(j, oj, zj + B.WALL_H), P(j, oj, zj + 3.5), P(i, oi, zi + 3.5)]
            uvs = [(4.0 + s0, B.WALL_H), (4.0 + s1, B.WALL_H), (4.0 + s1, 3.5), (4.0 + s0, 3.5)]
            lx, ly = B.LAP.left[i]
            q, uvs = kit.oriented(q, (-side * lx, -side * ly, 0.0), uvs)
            sg.poly(q, uvs, False, None, [(0.0, 1.0, 0.0, 1.0)] * 4)
            if B.HI:
                sg.poly(q[::-1], uvs[::-1], False, None, [(0.0, 1.0, 0.0, 1.0)] * 4)
    if not B.HI:
        return
    for side in (1, -1):
        s = 0.0
        while s < B.L:
            i = B.I(s)
            if not B.in_span(s, (B.LAP.cutting[0] + 10, B.LAP.cutting[1])) and not (build_fence_skip and build_fence_skip(s)) \
                    and not B.shortcuts.is_open(i, side):
                o = B.LAP.wall_offset(i, side) + 0.31
                p = B.LAP.point(i, side * o, 0.0)
                pr = near(B.sector_of_index(i))
                box(pr, kit.frame((p[0], p[1], p[2] + B.WALL_H), B.LAP.tangent[i]), -0.04, 0.04, -0.04, 0.04, 0.0,
                    3.5 - B.WALL_H + 0.1, "steel_dark", faces=("front", "back", "left", "right"))
            s += 3.0


def hoardings(s0, s1, side, brands, glow=0.0):
    """Sponsor banners on the fence, both faces, invented brands only."""
    s = s0
    k = 0
    while s < s1 - 6.0:
        i = B.I(s)
        j = B.I(s + 6.0)
        sec = B.sector_of_index(i)
        sg = mb("s%02d_signs" % sec, "signs")
        o = B.LAP.wall_offset(i, side) + 0.28
        p0 = B.LAP.point(i, side * o, 0.0)
        p1 = B.LAP.point(j, side * (B.LAP.wall_offset(j, side) + 0.28), 0.0)
        fwd = (p1[0] - p0[0], p1[1] - p0[1])
        w = math.hypot(*fwd)
        if side > 0:
            M = kit.frame((p0[0], p0[1], p0[2]), fwd)
        else:
            M = kit.frame((p1[0], p1[1], p1[2]), (-fwd[0], -fwd[1]))
        if abs(B.LAP.kappa_smooth[i]) > 1 / 120.0 or abs(B.LAP.kappa_smooth[j]) > 1 / 120.0:
            s += 6.5
            continue
        rect = palette.sign_rect(brands[k % len(brands)])
        import city
        x0, x1, z0, z1 = city.fit_sign(0.0, w, B.WALL_H + 0.15 + w / 22.0, 1.2, rect)
        city.sign_face(sg, M, x0, x1, z0, z1, -0.01, rect, glow)
        k += 1
        s += 6.5


def crowd_strip(sg, M, x0, x1, z, standing=True, rnd=None):
    """Crowd cards (signs material, u 2..3: cards.png) along local x at y=0,
    facing -y, both faces. sg None draws nothing but takes the same random
    numbers (the desktop, whose crowd is figures: the rest keeps its layout)."""
    w = palette.CROWD_METRES[0]
    hgt = 1.8 if standing else 1.25
    x = x0
    while x < x1 - 0.5:
        k = rnd.randint(0, 3) if standing else rnd.randint(4, 7)
        cx, cy, cw, ch = palette.CROWD_CELLS[k]
        S_ = float(palette.CARD_SIZE)
        u0, u1 = 2.0 + cx / S_, 2.0 + (cx + cw) / S_
        v0, v1 = 1 - (cy + ch) / S_, 1 - cy / S_
        ww = min(w, x1 - x)
        uu1 = u0 + (u1 - u0) * ww / w
        q = [tr(M, (x, 0, z)), tr(M, (x + ww, 0, z)), tr(M, (x + ww, 0, z + hgt)), tr(M, (x, 0, z + hgt))]
        if sg is not None:
            sg.poly(q, [(u0, v0), (uu1, v0), (uu1, v1), (u0, v1)], False, None, [(0.0, 1.0, 0.0, 1.0)] * 4)
        x += ww


def grandstand(x0, y0, x1, y1, facing, rows, sec, rnd):
    """A temporary scaffold stand: stepped decks with seated crowd cards,
    a roof canopy, floodlights. facing: unit (fx, fy) the crowd looks to."""
    fx, fy = facing
    length = math.hypot(x1 - x0, y1 - y0)
    # local x along the stand, y away from the road (back), z up
    fwd = ((x1 - x0) / length, (y1 - y0) / length)
    M = kit.frame((x0, y0, B.ground_h(x0, y0)), fwd)
    # local y is left of fwd: make sure it points away from the facing direction
    left = (-fwd[1], fwd[0])
    if left[0] * fx + left[1] * fy > 0:
        M = kit.frame((x1, y1, B.ground_h(x1, y1)), (-fwd[0], -fwd[1]))
    pr = far(sec)
    sg = mb("s%02d_signs" % sec, "signs")
    rh, rd = 0.45, 0.85
    # the way the crowd looks: local -y, toward the road
    o_, f_ = tr(M, (0, 0, 0)), tr(M, (0, -1, 0))
    look = (f_.x - o_.x, f_.y - o_.y)
    for r in range(rows):
        z = 1.0 + r * rh
        y = r * rd
        box(pr, M, 0, length, y, y + rd, z - 0.12, z, "seat_grey", faces=("top", "front"))
        box(pr, M, 0, length, y + 0.02, y + 0.08, z - 0.12 - rh, z - 0.12, "steel_dark", faces=("front",))
        crowd_strip(None if B.HI else sg, kit_offset(M, 0, y + 0.35, 0), 0.3, length - 0.3, z - 0.05,
                    standing=False, rnd=rnd)
        if not B.HI:
            continue
        cr = CROWD_RND
        # desktop: a figure a seat, sitting on the front edge of the step with
        # their feet on the step below; the front step stands at the rail.
        # Blocks of five seats fill less toward the back, a few seats empty.
        fullness = 0.93 - 0.3 * (r / max(1, rows - 1)) ** 2
        n_seat = int((length - 0.6) / 0.55)
        for k in range(n_seat):
            if k % 5 == 0:
                block_full = cr.random() < fullness
            if not block_full or cr.random() < 0.1:
                continue
            xs = 0.3 + (k + 0.5) * (length - 0.6) / n_seat + cr.uniform(-0.05, 0.05)
            if r == 0:
                if cr.random() < 0.45:
                    crowd_seat(tr(M, (xs, 0.35 + cr.uniform(-0.05, 0.1), z + 0.42)), look, True)
            elif cr.random() < 0.08:
                crowd_seat(tr(M, (xs, y + 0.3, z + 0.42)), look, True)
            else:
                crowd_seat(tr(M, (xs, y + 0.15, z)), look, False)
    top = 1.0 + rows * rh
    dep = rows * rd
    # back wall with sponsors, scaffold legs, roof
    box(pr, M, 0, length, dep, dep + 0.1, 0.0, top + 3.0, "steel_dark")
    for x in range(0, int(length) + 1, 4):
        box(pr, M, x - 0.06, x + 0.06, -0.1, 0.02, 0.0, 1.0, "galvanised")
    box(pr, M, -0.3, length + 0.3, -1.5, dep + 0.2, top + 3.0, top + 3.25, "steel_dark", "white_paint")
    for x in range(4, int(length), 12):
        hp = tr(M, (x, -1.0, top + 2.9))
        LAMPS.append((hp.x, hp.y, hp.z, 1.0, 0.95, 0.88, 0.9, 30.0))
        box(pr, M, x - 0.5, x + 0.5, -1.2, -0.8, top + 2.6, top + 2.9, "lamp_race")


def kit_offset(M, x, y, z):
    m = M.copy()
    m.translation = tr(M, (x, y, z))
    return m


def spectators(s0, s1, side, rnd, depth=1.2):
    """A standing crowd behind the fence on the pavement."""
    s = s0
    while s < s1 - 4:
        i = B.I(s)
        j = B.I(s + 4.0)
        sec = B.sector_of_index(i)
        sg = signs(sec)
        o = B.LAP.wall_offset(i, side) + B.WALL_T + depth
        p0 = B.LAP.point(i, side * o, 0.0)
        p1 = B.LAP.point(j, side * (B.LAP.wall_offset(j, side) + B.WALL_T + depth), 0.0)
        z = B.pave_z(i, side)
        fwd = (p1[0] - p0[0], p1[1] - p0[1])
        if B.HI:
            # desktop: people standing two or three deep behind the fence,
            # looking at the road (each a figure of the instanced crowd)
            ranks = [B.WALL_T + 0.4, B.WALL_T + 0.95] + ([B.WALL_T + 1.55] if depth >= 1.9 else [])
            for rank, off in enumerate(ranks):
                t = CROWD_RND.uniform(0.0, 0.5)
                while t < 4.0:
                    k = B.I(s + t)
                    oo = B.LAP.wall_offset(k, side) + off + CROWD_RND.uniform(-0.12, 0.12)
                    p = B.LAP.point(k, side * oo, 0.0)
                    c = B.LAP.point(B.I(s + t + CROWD_RND.uniform(-6.0, 6.0)), 0.0, 0.0)
                    crowd_seat((p[0], p[1], B.pave_z(k, side) + 0.42), (c[0] - p[0], c[1] - p[1]), True)
                    t += CROWD_RND.uniform(0.55, 0.85) * (1.0 + 0.35 * rank)
            crowd_strip(None, kit.frame((p0[0], p0[1], z), fwd), 0.0, math.hypot(*fwd), 0.0, standing=True, rnd=rnd)
            s += 4.0
            continue
        M = kit.frame((p0[0], p0[1], z), fwd) if side > 0 else kit.frame((p1[0], p1[1], z), (-fwd[0], -fwd[1]))
        crowd_strip(sg, M, 0.0, math.hypot(*fwd), 0.0, standing=True, rnd=rnd)
        s += 4.0


# --------------------------------------------------------------------------
# Trees, lanterns, small furniture
# --------------------------------------------------------------------------
def tree(sec, x, y, z, h, rnd, lit=False):
    pr = near(sec)
    sg = signs(sec)
    M = kit.frame((x, y, z), (1, 0))
    cyl(pr, M, 0, 0, -0.2, h * 0.55, 0.22, 0.14, "bark", 6 if B.HI else 4)
    box(pr, M, -0.7, 0.7, -0.7, 0.7, -0.05, 0.03, "iron_black", faces=("top",))
    k = rnd.randint(0, 3)
    cx, cy, cw, ch = palette.FOLIAGE_CELLS[k]
    S_ = float(palette.CARD_SIZE)
    u0, u1 = 2.0 + cx / S_, 2.0 + (cx + cw) / S_
    v0, v1 = 1 - (cy + ch) / S_, 1 - cy / S_
    r = h * 0.32
    zc = h * 0.62
    for a in (0.0, math.pi / 2, math.pi / 4) if B.HI else (0.0, math.pi / 2):
        ca, sa = math.cos(a + rnd.random()), math.sin(a + rnd.random())
        q = [(x - ca * r, y - sa * r, z + zc - r), (x + ca * r, y + sa * r, z + zc - r),
             (x + ca * r, y + sa * r, z + zc + r), (x - ca * r, y - sa * r, z + zc + r)]
        uvs = [(u0, v0), (u1, v0), (u1, v1), (u0, v1)]
        c = (0.0, 0.5, 0.0, 1.0)
        sg.poly(q, uvs, False, None, [c] * 4)
        sg.poly(q[::-1], uvs[::-1], False, None, [c] * 4)
    # a flat canopy card seen from below and above
    q = [(x - r, y - r, z + zc), (x + r, y - r, z + zc), (x + r, y + r, z + zc), (x - r, y + r, z + zc)]
    uvs = [(u0, v0), (u1, v0), (u1, v1), (u0, v1)]
    sg.poly(q, uvs, False, None, [(0.0, 0.5, 0.0, 1.0)] * 4)
    sg.poly(q[::-1], uvs[::-1], False, None, [(0.0, 0.5, 0.0, 1.0)] * 4)
    if lit:
        LAMPS.append((x, y, z + 2.5, 1.0, 0.8, 0.55, 0.35, 8.0))


def street_trees(s0, s1, side, spacing, rnd, h=(8.0, 11.0), extra=1.6, lit=False):
    s = s0 + spacing * 0.5
    while s < s1:
        i = B.I(s)
        o = B.LAP.wall_offset(i, side) + B.WALL_T + extra
        p = B.LAP.point(i, side * o, 0.0)
        tree(B.sector_of_index(i), p[0], p[1], B.pave_z(i, side), rnd.uniform(*h), rnd, lit)
        s += spacing


def lanterns(s, rnd):
    """A string of festival lanterns across the lane at 7 m."""
    i = B.I(s)
    sec = B.sector_of_index(i)
    pr = near(sec)
    a = B.LAP.point(i, B.LAP.wall_offset(i, 1) + 3.0, 0.0)
    c = B.LAP.point(i, -(B.LAP.wall_offset(i, -1) + 3.0), 0.0)
    z = max(a[2], c[2]) + 7.0
    n = 9
    pts = []
    for k in range(n + 1):
        t = k / n
        sag = 1.0 * 4 * t * (1 - t)
        pts.append((a[0] + (c[0] - a[0]) * t, a[1] + (c[1] - a[1]) * t, z - sag))
    for k in range(n):
        tube(pr, pts[k], pts[k + 1], 0.012, "iron_black", 3)
        if 0 < k:
            p = pts[k]
            box(pr, kit.frame((p[0], p[1], p[2] - 0.4), (1, 0)), -0.09, 0.09, -0.09, 0.09, 0.0, 0.24, "lantern")
            LAMPS.append((p[0], p[1], p[2] - 0.3, 1.0, 0.7, 0.4, 0.22, 7.0))


def bollards(s0, s1, side, spacing):
    s = s0
    while s < s1:
        i = B.I(s)
        o = B.LAP.wall_offset(i, side) + B.WALL_T + 0.5
        p = B.LAP.point(i, side * o, 0.0)
        pr = near(B.sector_of_index(i))
        cyl(pr, kit.frame((p[0], p[1], B.pave_z(i, side)), (1, 0)), 0, 0, 0, 0.95, 0.1, 0.09, "iron_black", 5)
        s += spacing


def furniture(s, side, kind):
    """Benches, bins, utility boxes, bus shelters, traffic lights, phone boxes."""
    i = B.I(s)
    sec = B.sector_of_index(i)
    pr = near(sec)
    o = B.LAP.wall_offset(i, side) + B.WALL_T + 1.4
    p = B.LAP.point(i, side * o, 0.0)
    z = B.pave_z(i, side)
    t = B.LAP.tangent[i]
    M = kit.frame((p[0], p[1], z), t)
    if kind == "bench":
        box(pr, M, -0.9, 0.9, -0.22, 0.22, 0.42, 0.48, "wood")
        box(pr, M, -0.9, 0.9, side * 0.2 - 0.03, side * 0.2 + 0.03, 0.48, 0.9, "wood")
        for x in (-0.8, 0.8):
            box(pr, M, x - 0.03, x + 0.03, -0.2, 0.2, 0.0, 0.42, "iron_black")
    elif kind == "bin":
        cyl(pr, M, 0, 0, 0, 1.0, 0.28, 0.3, "iron_green", 8)
    elif kind == "box":
        box(pr, M, -0.6, 0.6, -0.25, 0.25, 0.0, 1.3, "iron_green", "concrete_dark")
    elif kind == "phone":
        box(pr, M, -0.5, 0.5, -0.5, 0.5, 0.0, 2.4, "red")
        box(pr, M, -0.45, 0.45, -0.51, -0.5, 0.9, 2.1, "window_warm")
        LAMPS.append((p[0], p[1], z + 2.0, 1.0, 0.8, 0.55, 0.25, 5.0))
    elif kind == "shelter":
        for x in (-2.0, 2.0):
            box(pr, M, x - 0.05, x + 0.05, -0.6, 0.6, 0.0, 2.5, "steel")
        box(pr, M, -2.2, 2.2, -0.8, 0.8, 2.5, 2.6, "steel_dark")
        box(pr, M, -1.9, 1.9, side * 0.6 - 0.02, side * 0.6 + 0.02, 0.2, 2.3, "glass")
        box(pr, M, 1.2, 1.9, side * 0.55 - 0.03, side * 0.55 + 0.03, 0.4, 2.2, "window_warm")
        box(pr, M, -1.6, 0.6, side * 0.3 - 0.2, side * 0.3 + 0.2, 0.45, 0.5, "steel")
        LAMPS.append((p[0], p[1], z + 2.4, 0.95, 0.95, 1.0, 0.45, 7.0))
    elif kind == "signal":
        cyl(pr, M, 0, 0, 0, 3.4, 0.07, 0.07, "iron_black", 6)
        hm = kit.frame(tr(M, (0, 0, 2.4)), t)
        box(pr, hm, -0.15, 0.15, -0.15, 0.15, 0.0, 0.95, "iron_black")
        box(pr, hm, -0.16, -0.15, -0.09, 0.09, 0.55, 0.73, "signal_amber")
        LAMPS.append((p[0], p[1], z + 3.0, 1.0, 0.6, 0.1, 0.12, 5.0))


# --------------------------------------------------------------------------
# Race build: start gantry, marshal posts
# --------------------------------------------------------------------------
def start_gantry():
    i = 0
    sec = B.sector_of_index(i)
    pr = far(sec)
    sg = mb("s%02d_signs" % sec, "signs")
    t = B.LAP.tangent[i]
    wl = B.LAP.wall_offset(i, 1) + 0.3
    wr = B.LAP.wall_offset(i, -1) + 0.3
    pl = B.LAP.point(i, wl, 0.0)
    prr = B.LAP.point(i, -wr, 0.0)
    for p in (pl, prr):
        M = kit.frame(p, t)
        box(pr, M, -0.35, 0.35, -0.35, 0.35, 0.0, 7.6, "steel_dark")
    M = kit.frame(B.LAP.point(i, 0.0, 6.4), t)
    box(pr, M, -0.6, 0.6, -wr, wl, 0.0, 1.6, "navy")
    # start lights: five pairs facing the grid
    for k in range(5):
        y = -2.0 + k * 1.0
        box(pr, M, -0.66, -0.6, y - 0.18, y + 0.18, 0.35, 0.7, "iron_black")
    rect = palette.tile_rect(palette.TILE_INDEX["KILN\n4"], 4.0)
    from city import sign_face, fit_sign
    Mf = kit.frame(B.LAP.point(i, 0.0, 6.4), (-t[0], -t[1]))
    # facing the grid (local -y of a frame pointing left): use a frame along the road's left
    left = B.LAP.left[i]
    Ms = kit.frame(B.LAP.point(i, wl - 0.2, 6.4), (-left[0], -left[1]))
    x0, x1, z0, z1 = fit_sign(1.0, wl + wr - 1.4, 0.8, 1.2, rect)
    sign_face(sg, Ms, x0, x1, z0, z1, -0.65, rect, glow=0.6)


def marshal_posts():
    for s in range(150, 3150, 300):
        if B.in_span(float(s), B.LAP.deck) or B.in_span(float(s), B.LAP.cutting):
            continue
        i = B.I(float(s))
        side = 1 if (s // 300) % 2 else -1
        o = B.LAP.wall_offset(i, side) + B.WALL_T + 1.2
        p = B.LAP.point(i, side * o, 0.0)
        pr = near(B.sector_of_index(i))
        M = kit.frame((p[0], p[1], B.pave_z(i, side)), B.LAP.tangent[i])
        box(pr, M, -0.9, 0.9, -0.9, 0.9, 0.0, 2.4, "orange", "white_paint")
        box(pr, M, -1.0, 1.0, -1.0, 1.0, 2.4, 2.55, "white_paint")


# --------------------------------------------------------------------------
# Harbour, pier, docks, rail
# --------------------------------------------------------------------------
def pier_light():
    x, y = 1010.0, 495.5
    z = B.ground_h(x, y)
    sec = B.sector_at(x, y)
    pr = far(sec)
    M = kit.frame((x, y, z), (1, 0))
    seg = 12 if B.HI else 8
    cyl(pr, M, 0, 0, 0, 9.0, 1.9, 1.5, "white_paint", seg)
    cyl(pr, M, 0, 0, 5.0, 6.4, 1.72, 1.66, "red", seg, caps=False)
    cyl(pr, M, 0, 0, 9.0, 9.3, 2.3, 2.3, "iron_black", seg)
    cyl(pr, M, 0, 0, 9.3, 11.0, 1.1, 1.1, "lamp_cool", seg)
    cyl(pr, M, 0, 0, 11.0, 12.0, 1.3, 0.2, "iron_black", seg)
    LAMPS.append((x, y, z + 10.0, 0.9, 0.95, 1.0, 0.9, 40.0))
    # the sweeping beam: two crossed cards 45 m long, turned by place.gd
    bm = mb("pier_beam", "light_beam")
    bm.origin = (x, y, z + 10.2)
    ln = 45.0
    for (ay, az) in ((1.0, 0.0), (0.0, 1.0)):
        q = [(x + 1.0, y - 0.4 * ay, z + 10.2 - 0.4 * az), (x + ln, y - 6.0 * ay, z + 10.2 - 6.0 * az),
             (x + ln, y + 6.0 * ay, z + 10.2 + 6.0 * az), (x + 1.0, y + 0.4 * ay, z + 10.2 + 0.4 * az)]
        bm.poly(q, [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)], False)
    import city
    city.LANDMARKS["pier_light"] = (x, y, z + 10.2)


def boats(rnd):
    spots = [(560, 455, 0.0), (640, 452, 0.1), (760, 456, -0.05), (880, 453, 0.08), (980, 450, 0.0), (1110, 470, 1.4),
             (1115, 520, 1.6), (700, 400, 0.4), (900, 380, -0.3)]
    for k, (x, y, yaw) in enumerate(spots):
        sec = B.sector_at(x, y)
        pr = far(sec)
        L_ = rnd.uniform(10, 18)
        W_ = L_ * 0.3
        M = kit.world_frame(x, y, 0.0, yaw)
        box(pr, M, -L_ / 2, L_ / 2, -W_ / 2, W_ / 2, -0.4, 1.2, rnd.choice(["hull_white", "hull_dark"]), "wood")
        box(pr, M, -L_ / 2 + 1.5, -L_ / 2 + 1.5 + L_ * 0.35, -W_ / 2 + 0.5, W_ / 2 - 0.5, 1.2, 3.0, "hull_white")
        if B.HI:
            box(pr, M, -L_ / 2 + 1.45, -L_ / 2 + 1.55 + L_ * 0.35, -W_ / 2 + 0.45, W_ / 2 - 0.45, 2.0, 2.6, "window_warm")
            cyl(pr, M, L_ * 0.15, 0, 1.2, 8.0, 0.08, 0.05, "steel", 4)
        box(pr, kit.world_frame(x, y, 8.0, yaw), L_ * 0.15 - 0.1, L_ * 0.15 + 0.1, -0.1, 0.1, 0.0, 0.2, "nav_red")
        LAMPS.append((x, y, 3.0, 1.0, 0.8, 0.55, 0.3, 10.0))


def docks(rnd):
    """Across the harbour: container stacks and two cranes with red lights."""
    for k in range(40):
        x = rnd.uniform(520, 1250)
        y = rnd.uniform(140, 195)
        sec = B.sector_at(x, y)
        pr = far(sec)
        n = rnd.randint(1, 4)
        M = kit.world_frame(x, y, 2.0, 0.0)
        cols_ = [rnd.choice(["container_red", "container_blue", "container_green", "galvanised"]) for c in range(n)]
        if B.HI:
            for c in range(n):
                box(pr, M, -6.1, 6.1, -1.25, 1.25, c * 2.6, c * 2.6 + 2.55, cols_[c], faces=("top", "front", "back", "left", "right"))
        elif k % 2 == 0:
            box(pr, M, -6.1, 6.1, -1.25, 1.25, 0.0, n * 2.6, cols_[0], faces=("top", "front", "back", "left", "right"))
    for (x, y) in ((760.0, 175.0), (1010.0, 175.0)):
        sec = B.sector_at(x, y)
        pr = far(sec)
        M = kit.world_frame(x, y, 2.0, 0.0)
        for lx in (-8, 8):
            for ly in (-6, 6):
                box(pr, M, lx - 0.6, lx + 0.6, ly - 0.6, ly + 0.6, 0.0, 40.0, "crane_yellow")
        box(pr, M, -10, 10, -7, 7, 40.0, 44.0, "crane_yellow")
        box(pr, M, -1.5, 1.5, -50, 30, 44.0, 47.0, "crane_yellow")
        box(pr, M, -0.4, 0.4, -50, -49.2, 47.0, 47.8, "nav_red")
        box(pr, M, -0.4, 0.4, 29.2, 30, 47.0, 47.8, "nav_red")
    for k in range(18):
        x = 520 + k * 42.0
        LAMPS.append((x, 175.0, 18.0, 1.0, 0.72, 0.38, 0.5, 40.0))


def rail_yard(rnd):
    """Sidings under the Skyline Deck with wagons and a lit train."""
    sec = B.sector_at(300, 300)
    pr = far(sec)
    for k, y in enumerate((270.0, 282.0, 294.0, 306.0, 318.0, 330.0)):
        M = kit.world_frame(120.0, y, 2.05, 0.0)
        for ry in ((-0.75, 0.75) if B.HI else ()):
            box(pr, M, 0, 350, ry - 0.04, ry + 0.04, 0.0, 0.16, "steel")
        x = rnd.uniform(10, 80)
        while x < 330 and k % 2 == 0:
            ln = rnd.uniform(14, 20)
            lit = k == 2
            box(pr, M, x, x + ln, -1.5, 1.5, 0.9, 4.2, "tram_body" if lit else rnd.choice(["container_red", "rust", "container_blue"]))
            if lit:
                box(pr, M, x + 1, x + ln - 1, -1.52, 1.52, 2.4, 3.3, "tram_lit")
                LAMPS.append((120 + x + ln / 2, y, 5.0, 1.0, 0.9, 0.7, 0.4, 10.0))
            x += ln + rnd.uniform(0.8, 6.0)
    for x in (180.0, 260.0, 420.0):
        LAMPS.append((x, 300.0, 20.0, 0.86, 0.92, 1.0, 0.9, 60.0))
        M = kit.world_frame(x, 300.0, 2.0, 0.0)
        cyl(pr, M, 0, 0, 0, 20, 0.35, 0.25, "galvanised", 6)
        box(pr, M, -1.2, 1.2, -0.3, 0.3, 19.0, 20.5, "lamp_cool")


def tram():
    """A lit tram standing at the esplanade stop (Meridian Avenue)."""
    x, y = 870.0, 495.5
    sec = B.sector_at(x, y)
    pr = far(sec)
    M = kit.world_frame(x, y, B.ground_h(x, y), 0.0)
    box(pr, M, -15, 15, -1.3, 1.3, 0.4, 3.4, "tram_body", "slate")
    box(pr, M, -14.5, 14.5, -1.32, 1.32, 1.4, 2.7, "tram_lit")
    LAMPS.append((x, y, B.ground_h(x, y) + 2.0, 1.0, 0.92, 0.75, 0.6, 14.0))
    for px in (-25.0, 25.0):
        furniture(B.LAP.sec("Meridian Avenue", 0.5) + px, -1, "shelter")


def footbridge(s):
    """The atrium's glass footbridge, 12 m over the chicane: deck, glass
    sides, LED strips under it, stair towers on both pavements."""
    i = B.I(s)
    sec = B.sector_of_index(i)
    pr = far(sec)
    wl = B.LAP.wall_offset(i, 1) + B.WALL_T + 3.0
    wr = B.LAP.wall_offset(i, -1) + B.WALL_T + 3.0
    t = B.LAP.tangent[i]
    M = kit.frame(B.LAP.point(i, 0.0, 0.0), t)
    z0 = 12.0
    box(pr, M, -2.2, 2.2, -wr, wl, z0 - 0.6, z0, "steel_dark")
    box(pr, M, -2.2, -2.1, -wr, wl, z0, z0 + 3.0, "glass")
    box(pr, M, 2.1, 2.2, -wr, wl, z0, z0 + 3.0, "glass")
    box(pr, M, -2.25, 2.25, -wr, wl, z0 + 3.0, z0 + 3.3, "steel_dark")
    for x in (-1.6, -0.5, 0.6, 1.7):
        box(pr, M, x - 0.06, x + 0.06, -wr, wl, z0 - 0.64, z0 - 0.6, "led_strip")
    box(pr, M, -2.15, 2.15, -wr, wl, z0 + 0.9, z0 + 1.0, "window_warm")
    for k in range(4):
        q = tr(M, (0, -wr + (wl + wr) * (k + 0.5) / 4, z0 - 0.7))
        LAMPS.append((q.x, q.y, q.z, 0.92, 0.95, 1.0, 0.8, 18.0))


def scaffold(s, side):
    """Scaffolding on one old quarter front: standards, ledgers, boards and
    a debris net, 6 bays of 2 m over 4 lifts."""
    i = B.I(s)
    sec = B.sector_of_index(i)
    pr = near(sec)
    off = B.LAP.wall_offset(i, side) + B.WALL_T + 2.5 - 1.3
    p = B.LAP.point(i, side * off, 0.0)
    t = B.LAP.tangent[i]
    M = kit.frame((p[0], p[1], B.pave_z(i, side)), t)
    for x in range(7):
        for y in (0.0, side * 1.0):
            tube(pr, tr(M, (x * 2.0, y, 0)), tr(M, (x * 2.0, y, 12.5)), 0.03, "galvanised", 4)
    for lift in range(1, 6):
        z = lift * 2.4
        for y in (0.0, side * 1.0):
            tube(pr, tr(M, (0, y, z)), tr(M, (12.0, y, z)), 0.03, "galvanised", 4)
        box(pr, M, 0.0, 12.0, min(0, side * 1.0), max(0, side * 1.0), z - 0.05, z, "wood")
    box(pr, M, 0.0, 12.0, -0.02 * side - 0.01, -0.02 * side + 0.01, 0.0, 12.5, "tarp_blue", faces=("front", "back"))


def market_square(rnd):
    """Stalls stacked under tarpaulin, the wrapped fountain, the tram stop's
    overhead wires across Market Row, planters and benches."""
    for k in range(9):
        x = 316.0 + (k % 3) * 34.0 + rnd.uniform(-3, 3)
        y = 570.0 + (k // 3) * 12.0
        z = B.ground_h(x, y)
        sec = B.sector_at(x, y)
        pr = near(sec)
        M = kit.world_frame(x, y, z, rnd.uniform(-0.1, 0.1))
        box(pr, M, -1.5, 1.5, -1.0, 1.0, 0.0, 1.0, "wood_dark")
        box(pr, M, -1.6, 1.6, -1.1, 1.1, 1.0, 1.9, rnd.choice(["tarp_blue", "tarp_grey", "canvas_green"]))
    x, y = 380.0, 590.0
    z = B.ground_h(x, y)
    pr = far(B.sector_at(x, y))
    M = kit.world_frame(x, y, z, 0.0)
    cyl(pr, M, 0, 0, 0, 0.6, 4.0, 4.0, "concrete", 12)
    cyl(pr, M, 0, 0, 0.6, 2.6, 1.6, 1.0, "tarp_grey", 10)
    LAMPS.append((x, y, z + 6.0, 1.0, 0.8, 0.55, 0.5, 18.0))
    # tram wires along Market Row on span poles
    a, b = B.span("Market Row")
    s = a + 10.0
    while s < b:
        i = B.I(s)
        for side in (1, -1):
            o = B.LAP.wall_offset(i, side) + B.WALL_T + 0.5
            p = B.LAP.point(i, side * o, 0.0)
            cyl(near(B.sector_of_index(i)), kit.frame((p[0], p[1], B.pave_z(i, side)), (1, 0)), 0, 0, 0, 7.5, 0.1, 0.08, "iron_black", 5)
        pl = B.LAP.point(i, B.LAP.wall_offset(i, 1) + B.WALL_T + 0.5, 7.2)
        pr_ = B.LAP.point(i, -(B.LAP.wall_offset(i, -1) + B.WALL_T + 0.5), 7.2)
        tube(near(B.sector_of_index(i)), pl, pr_, 0.015, "iron_black", 3)
        s += 30.0
    for lat in (-1.5, 1.5):
        pts = [B.LAP.point(B.I(t), lat, 6.6) for t in range(int(a), int(b) + 1, 10)]
        for p0, p1 in zip(pts[:-1], pts[1:]):
            tube(near(B.sector_of_index(B.I(a))), p0, p1, 0.012, "steel_dark", 3)


def hover_lane_posts():
    """White light posts along the edge between the Waterfront road and the
    tram bed (the hover lane), read by wheeled drivers as a wall (DESIGN 4C)."""
    a, b = 1470.0, 2070.0
    s = a
    while s <= b:
        i = B.I(s)
        o = B.LAP.width[i] * 0.5 + B.SH + B.LAP.runoff_r[i] + 0.15
        p = B.LAP.point(i, -o, 0.0)
        pr = near(B.sector_of_index(i))
        M = kit.frame(p, B.LAP.tangent[i])
        box(pr, M, -0.07, 0.07, -0.07, 0.07, 0.0, 0.9, "white_paint")
        box(pr, M, -0.075, 0.075, -0.075, 0.075, 0.9, 1.05, "led_strip")
        s += 8.0
    for s in range(1470, 2071, 24):
        i = B.I(float(s))
        q = B.LAP.point(i, -(B.LAP.width[i] * 0.5 + 2.0), 1.0)
        LAMPS.append((q[0], q[1], q[2], 0.95, 0.97, 1.0, 0.25, 6.0))


def tunnel_signs():
    """Lit EXIT signs every 40 m on the underpass walls, both sides."""
    import city
    a, b = B.LAP.tunnel
    rect = palette.tile_rect(palette.TILE_INDEX["EXIT"], 2.0)
    s = a + 20.0
    while s < b:
        i = B.I(s)
        sg = signs(B.sector_of_index(i))
        for side in (1, -1):
            o = B.LAP.wall_offset(i, side) - 0.02
            p = B.LAP.point(i, side * o, 0.0)
            t = B.LAP.tangent[i]
            fwd = (t[0], t[1]) if side > 0 else (-t[0], -t[1])
            M = kit.frame((p[0], p[1], p[2] + 2.4), fwd)
            x0, x1, z0, z1 = city.fit_sign(-0.6, 0.6, 0.3, 0.6, rect)
            city.sign_face(sg, M, x0, x1, z0, z1, 0.0, rect, glow=1.0)
        s += 40.0


def far_skyline(rnd):
    """The city beyond the map (900 m to 1.7 km out) so Lowtide carries on to
    the horizon: a low ring of offices and flats, and three downtown clusters
    of towers (up to about 200 m) that read against the sky across the water.
    Towers step back as they rise; the tall ones carry lit crowns, masts and
    red aircraft warning lights at the top and part way up. One mesh for the
    facades and the far props of their sector: no extra draw calls."""
    import city
    cx, cy = 500.0, 300.0
    fr = random.Random(4242)
    f = mb("far_skyline", "facade")
    f.has_uv2 = True
    towers = []
    # the low ring
    for k in range(90):
        a = fr.uniform(0, 2 * math.pi)
        if -0.9 < a < 0.6:          # open sea to the east and south east
            continue
        r = fr.uniform(950, 1700)
        towers.append((cx + math.cos(a) * r, cy + math.sin(a) * r, a, fr.randint(6, 22), False))
    # downtown clusters (angle from the map centre, spread, count)
    for (a0, r0, n) in ((math.radians(200), 1250.0, 16), (math.radians(-110), 1150.0, 14), (math.radians(120), 1350.0, 12)):
        for k in range(n):
            a = a0 + fr.gauss(0, 0.07)
            r = r0 + fr.gauss(0, 90)
            towers.append((cx + math.cos(a) * r, cy + math.sin(a) * r, a, fr.randint(20, 55), True))
    for q, (x, y, a, n, core) in enumerate(towers):
        if not B.HI and not core and q % 2 == 1:
            continue          # phones: a thinner low ring (the clusters carry the skyline)
        w = fr.choice([24.0, 30.0, 36.0, 42.0]) if core else fr.choice([24.0, 30.0, 36.0])
        d = w * fr.uniform(0.7, 1.0)
        M = kit.frame((x, y, 0.0), (math.cos(a + 1.3), math.sin(a + 1.3)))
        st = fr.choice(["glass", "office", "office_c", "panel"] if core else ["glass", "office", "office_c", "slab"])
        kind, pat, gh, sh, sp = city.STYLES[st]
        tint = fr.choice([11, 12, 13, 16, 10] if core else [11, 12, 13, 16])
        lit = fr.uniform(0.4, 0.75) if core else fr.uniform(0.3, 0.6)
        seed = fr.uniform(0, 500)
        f.c = city.col(tint, kind, 1.0, 0.0)
        x0, x1, y0, y1 = 0.0, w, 0.0, d
        z = 0.0
        H = gh + n * sh
        tiers = 1 if not core else fr.choice([1, 2, 2, 3])
        if not B.HI:
            tiers = 1
        left = n
        for t in range(tiers):
            ns = left if t == tiers - 1 else max(3, int(left * fr.uniform(0.45, 0.7)))
            left -= ns
            ztop = (gh if t == 0 else z) + ns * sh
            kit.wall_box(f, M, x0, x1, y0, y1, z, ztop, uv2=(pat + lit, seed), top=B.HI, u_off=x0)
            z = ztop
            if left <= 0:
                break
            ins = fr.uniform(2.5, 5.0)
            x0, x1, y0, y1 = x0 + ins, x1 - ins, y0 + ins, y1 - ins
            if x1 - x0 < 8.0 or y1 - y0 < 8.0:
                break
        pr = far(B.sector_at(x, y))
        xm, ym = (x0 + x1) / 2, (y0 + y1) / 2
        if ((core and fr.random() < 0.8) or fr.random() < 0.15) and B.HI:
            # a lit crown band round the top
            sw = fr.choice(["lamp_cool", "lamp_cool", "lamp_warm", "screen_violet"])
            box(pr, M, x0 - 0.1, x1 + 0.1, y0 - 0.1, y1 + 0.1, z - 1.6, z - 0.9, sw)
        if (z > 60.0 or fr.random() < 0.35) and (B.HI or (core and z > 100.0)):
            # aircraft warning lights at the corners of the roof, and a mast
            # (phones: one light on the roof, the mast only on the tallest)
            corners = ((x0 + 0.5, y0 + 0.5), (x1 - 0.5, y0 + 0.5), (x1 - 0.5, y1 - 0.5), (x0 + 0.5, y1 - 0.5))
            for (px, py) in (corners if B.HI else corners[:1]):
                box(pr, M, px - 0.6, px + 0.6, py - 0.6, py + 0.6, z, z + 1.2, "nav_red", faces=("top", "front", "back", "left", "right"))
            if z > 110.0 and (B.HI or z > 150.0):
                box(pr, M, xm - 0.5, xm + 0.5, ym - 0.5, ym + 0.5, z, z + 26.0, "steel_dark", faces=("front", "back", "left", "right"))
                box(pr, M, xm - 0.9, xm + 0.9, ym - 0.9, ym + 0.9, z + 25.0, z + 27.0, "nav_red")
                box(pr, M, -0.6, 0.6, -0.6, 0.6, z * 0.5, z * 0.5 + 1.2, "nav_red")
                box(pr, M, w - 0.6, w + 0.6, d - 0.6, d + 0.6, z * 0.5, z * 0.5 + 1.2, "nav_red")
    f = mb("far_skyline", "facade")
    f.c = (1.0, 1.0, 0.0, 1.0)
    f.u2 = (0.0, 0.0)


def balconies():
    """Balconies on the Park Esses apartment slabs (desktop detail)."""
    if not B.HI:
        return


def braking_boards():
    """Distance boards (150, 100, 50 m) before the heavy stops and chevron
    boards on the outside of the slow corners, lit from inside so the
    braking points read at night."""
    import city
    for corner, side in (("T1 Stack Corner", 1), ("T5 Kiln Door", 1), ("T9 Dock Corner", 1),
                         ("T10 Slag Corner", 1), ("T6 Crane Chicane", -1)):
        s0 = B.S(corner, 0.0)
        for dist, word in ((150.0, "150"), (100.0, "100"), (50.0, "50")):
            i = B.I(s0 - dist)
            o = B.LAP.wall_offset(i, side) + 0.9
            p = B.LAP.point(i, side * o, 0.0)
            t = B.LAP.tangent[i]
            sg = signs(B.sector_of_index(i), False)
            rect = palette.tile_rect(palette.TILE_INDEX[word], 1.6)
            Mf = _facing(p, t, B.WALL_H + 0.25)
            x0, x1, z0, z1 = city.fit_sign(-0.8, 0.8, 0.5, 1.0, rect)
            city.sign_face(sg, Mf, x0, x1, z0, z1, 0.0, rect, glow=0.6)
            box(far(B.sector_of_index(i)), Mf, x0 - 0.05, x1 + 0.05, 0.02, 0.1, z0 - 0.05, z1 + 0.05, "steel_dark")
    for corner, side in (("T1 Stack Corner", 1), ("T5 Kiln Door", 1), ("T9 Dock Corner", 1), ("T10 Slag Corner", 1),
                         ("T2 Saggar Turn", -1), ("T3 Alley Mouth", 1)):
        a, b = B.span(corner)
        word = "<<<" if side > 0 else ">>>"
        rect = palette.tile_rect(palette.TILE_INDEX[word], 2.0)
        s = a + 4.0
        while s < b:
            i = B.I(s)
            o = B.LAP.wall_offset(i, side) + 0.35
            p = B.LAP.point(i, side * o, 0.0)
            Mf = _facing(p, B.LAP.tangent[i], B.WALL_H + 0.2, across=-side)
            x0, x1, z0, z1 = city.fit_sign(-0.9, 0.9, 0.45, 0.9, rect)
            city.sign_face(signs(B.sector_of_index(i), False), Mf, x0, x1, z0, z1, 0.0, rect, glow=0.5)
            s += 7.0


def _facing(p, t, lift, across=0):
    """Frame at p + lift whose -y face looks back down the road at the
    oncoming cars (across = 0), or across the road (across = +1 / -1: the
    side the face looks to, + left)."""
    if across == 0:
        # local y must point along travel so the -y face looks back at the cars
        fwd = (t[1], -t[0])
    elif across > 0:
        fwd = (-t[0], -t[1])
    else:
        fwd = (t[0], t[1])
    return kit.frame((p[0], p[1], p[2] + lift), fwd)


def quay_and_lock(rnd):
    """The quay wall along the harbour (stone face, iron bollards, a chain)
    and the lock: gates, ladders, narrowboats in the basin."""
    wb_name = None
    a, b = B.span("Waterfront")
    s = a + 2.0
    prev = None
    while s < b + 1.0:
        i = B.I(s)
        o = B.LAP.wall_offset(i, 1) + B.WALL_T + B.pavement_width(i, 1)
        p = B.LAP.point(i, o, 0.0)
        z = B.pave_z(i, 1)
        if prev is not None and p[0] > 470.0:
            sec = B.sector_of_index(i)
            wb = mb("s%02d_wall" % sec, "wall_concrete")
            q = [(prev[0], prev[1], -1.5), (p[0], p[1], -1.5), (p[0], p[1], z), (prev[0], prev[1], prev[2])]
            uvs = [(s - 4.0, -1.5), (s, -1.5), (s, z), (s - 4.0, prev[2])]
            lx, ly = B.LAP.left[i]
            q, uvs = kit.oriented(q, (lx, ly, 0.0), uvs)
            wb.poly(q, uvs, False, None, [(1.0, 1.0, 0.45, 1.0)] * 4)
            if int(s) % 12 < 4:
                cyl(near(sec), kit.frame((p[0] - lx * 0.4, p[1] - ly * 0.4, z), (1, 0)), 0, 0, 0, 0.6, 0.16, 0.2, "iron_black", 6)
        prev = (p[0], p[1], z)
        s += 4.0
    # lock gates and boats in the basin
    sec = B.sector_at(655, 560)
    pr = far(sec)
    for y in (545.0, 606.0):
        M = kit.world_frame(655.0, y, 0.0, 0.0)
        box(pr, M, -6.0, 6.0, -0.4, 0.4, -1.0, 3.6, "wood_dark")
        box(pr, M, -6.2, 6.2, -0.5, 0.5, 3.6, 3.8, "white_paint")
    for k, (x, y) in enumerate(((646.0, 565.0), (668.0, 585.0))):
        M = kit.world_frame(x, y, 0.6, math.pi / 2)
        box(pr, M, -9.0, 9.0, -1.0, 1.0, -0.3, 0.9, "canvas_green" if k else "red", "wood")
        box(pr, M, -6.0, 5.0, -0.8, 0.8, 0.9, 2.0, "hull_dark")
        box(pr, M, -5.8, 4.8, -0.82, 0.82, 1.2, 1.7, "window_warm")
        LAMPS.append((x, y, 2.0, 1.0, 0.78, 0.5, 0.35, 9.0))
    # the keeper's cottage window glow
    LAMPS.append((680.0, 600.0, 4.0, 1.0, 0.75, 0.45, 0.4, 10.0))


def overhead_banner(s, brands):
    """A truss over the road with an invented brand banner on each face."""
    import city
    i = B.I(s)
    sec = B.sector_of_index(i)
    pr = far(sec)
    sg = mb("s%02d_signs" % sec, "signs")
    t = B.LAP.tangent[i]
    wl = B.LAP.wall_offset(i, 1) + B.WALL_T + 0.8
    wr = B.LAP.wall_offset(i, -1) + B.WALL_T + 0.8
    for lat in (wl, -wr):
        p = B.LAP.point(i, lat, 0.0)
        box(pr, kit.frame((p[0], p[1], p[2]), t), -0.25, 0.25, -0.25, 0.25, 0.0, 8.4, "galvanised")
    M = kit.frame(B.LAP.point(i, 0.0, 7.4), t)
    box(pr, M, -0.4, 0.4, -wr, wl, 0.0, 1.0, "steel_dark")
    for k, face in enumerate((1, -1)):
        rect = palette.sign_rect(brands[k % len(brands)])
        fwd = (t[1], -t[0]) if face > 0 else (-t[1], t[0])
        Mf = kit.frame(B.LAP.point(i, 0.0, 7.4), fwd)
        x0, x1, z0, z1 = city.fit_sign(-min(wl, wr) + 0.6, min(wl, wr) - 0.6, -0.6, 1.3, rect)
        city.sign_face(sg, Mf, x0, x1, z0, z1, -0.42, rect, glow=0.8)


def bunting(s, rnd):
    """A string of pennants across the lane."""
    i = B.I(s)
    pr = near(B.sector_of_index(i))
    a = B.LAP.point(i, B.LAP.wall_offset(i, 1) + 3.0, 0.0)
    c = B.LAP.point(i, -(B.LAP.wall_offset(i, -1) + 3.0), 0.0)
    z = max(a[2], c[2]) + 8.5
    n = 16
    cols = ["red", "yellow", "navy", "white_paint", "canvas_green", "orange"]
    for k in range(n):
        t0, t1 = k / n, (k + 1) / n
        p0 = (a[0] + (c[0] - a[0]) * t0, a[1] + (c[1] - a[1]) * t0, z - 1.2 * 4 * t0 * (1 - t0))
        p1 = (a[0] + (c[0] - a[0]) * t1, a[1] + (c[1] - a[1]) * t1, z - 1.2 * 4 * t1 * (1 - t1))
        m = ((p0[0] + p1[0]) / 2, (p0[1] + p1[1]) / 2, (p0[2] + p1[2]) / 2 - 0.45)
        uv = kit.puv(cols[k % len(cols)])
        pr.poly([p0, p1, m], [uv] * 3, False)
        pr.poly([m, p1, p0], [uv] * 3, False)


def parked(rnd):
    """Delivery pods and scooters parked on the pavements of the old quarter
    and the market (nose to the wall), and A frame boards by the shops."""
    for s0, s1, side in ((330.0, 520.0, 1), (330.0, 520.0, -1), (650.0, 770.0, -1), (1110.0, 1370.0, 1)):
        s = s0 + rnd.uniform(5, 20)
        while s < s1:
            i = B.I(s)
            o = B.LAP.wall_offset(i, side) + B.WALL_T + B.pavement_width(i, side) - 1.0
            p = B.LAP.point(i, side * o, 0.0)
            z = B.pave_z(i, side)
            t = B.LAP.tangent[i]
            pr = near(B.sector_of_index(i))
            M = kit.frame((p[0], p[1], z), t)
            kind = rnd.random()
            if kind < 0.7:
                # scooters by the shop fronts (the parked cars stand nearer the barrier: street_life)
                scooter(pr, M, rnd.choice(["red", "white_paint", "seat_blue", "yellow", "canvas_green", "iron_black"]))
            else:
                box(pr, M, -0.3, 0.3, -0.02, 0.02, 0.0, 1.0, "slate")
                box(pr, M, -0.27, 0.27, -0.03, 0.03, 0.15, 0.95, "wood_dark")
            s += rnd.uniform(6.0, 16.0)


# --------------------------------------------------------------------------
# Street life (desktop): parked cars and vans, scooters, cafe tables, wheelie
# bins, cones, camera towers, overhead cables, string lights, flags, bunting
# on the fence and the steam grates (positions for dressing/street.gd)
# --------------------------------------------------------------------------
CAR_PAINT = ["red", "navy", "white_paint", "hull_white", "seat_blue", "container_blue", "canvas_green", "slate",
             "steel", "galvanised", "container_red", "hull_dark", "tram_body", "seat_grey", "canvas_ochre", "iron_black"]
STEAM = []      # (x, y, z, strength, on_road) in map coordinates
USED = []       # (x, y, r) footprints already taken by street life


def _prism(pr, M, prof, hw, edge_sw, side_sw):
    """A side profile [(x, z)] (counter clockwise seen from local -y)
    extruded across local y: half widths hw (one per point), one swatch per
    edge k -> k+1 (None leaves it open), side_sw on both side faces."""
    n = len(prof)
    L = [tr(M, (x, hw[k], z)) for k, (x, z) in enumerate(prof)]
    R = [tr(M, (x, -hw[k], z)) for k, (x, z) in enumerate(prof)]
    us = kit.puv(side_sw)
    pr.poly(R, [us] * n, False)
    pr.poly(L[::-1], [us] * n, False)
    for k in range(n):
        if edge_sw[k] is None:
            continue
        k2 = (k + 1) % n
        pr.poly([L[k], L[k2], R[k2], R[k]], [kit.puv(edge_sw[k])] * 4, False)


def _wheels(pr, M, xs, hw, r=0.32, w=0.22):
    Mw = M @ Matrix.Rotation(math.pi / 2, 4, "X")
    for x in xs:
        for sgn in (1, -1):
            y0, y1 = (hw - w, hw + 0.01) if sgn > 0 else (-hw - 0.01, -hw + w)
            cyl(pr, Mw, x, r, -y1, -y0, r, r, "black_rubber", 8, smooth=True)


def saloon(pr, M, paint):
    """A four door saloon, 4.65 x 1.8 x 1.45 m: shaped body, glass house,
    lit tail lamps, headlamps, plates."""
    body = [(-2.30, 0.30), (2.25, 0.30), (2.33, 0.60), (2.22, 0.80), (0.95, 0.92), (-1.82, 0.96), (-2.28, 0.92), (-2.35, 0.62)]
    _prism(pr, M, body, [0.9] * 8, [None, paint, paint, paint, paint, paint, paint, paint], paint)
    house = [(-1.80, 0.95), (0.93, 0.91), (0.12, 1.42), (-1.02, 1.44)]
    _prism(pr, M, house, [0.84, 0.84, 0.70, 0.70], [None, "glass", paint, "glass"], "glass")
    # the B pillar and the roof rails in paint
    box(pr, M, -0.42, -0.30, -0.80, 0.80, 0.95, 1.42, paint, faces=("left", "right", "front", "back"))
    _wheels(pr, M, (1.45, -1.40), 0.86)
    for sgn in (1, -1):
        box(pr, M, -2.37, -2.29, sgn * 0.52, sgn * 0.84, 0.70, 0.84, "signal_red", faces=("left", "front", "back", "top"))
        box(pr, M, 2.24, 2.33, sgn * 0.48, sgn * 0.80, 0.62, 0.72, "white_kerb", faces=("right", "front", "back", "top"))
    box(pr, M, -2.37, -2.35, -0.26, 0.26, 0.42, 0.54, "yellow", faces=("left",))
    box(pr, M, 2.33, 2.35, -0.26, 0.26, 0.36, 0.48, "white_paint", faces=("right",))
    box(pr, M, -2.0, 2.0, -0.82, 0.82, 0.22, 0.30, "black_rubber", faces=("front", "back"))


def van(pr, M, paint):
    """A panel van, 5.2 x 1.95 x 2.1 m: tall box with a raked nose, cab
    glass, lit tail lamps up the rear corners."""
    body = [(-2.60, 0.34), (2.45, 0.34), (2.56, 0.72), (2.40, 1.06), (1.72, 1.18), (0.95, 2.02), (-2.60, 2.08)]
    _prism(pr, M, body, [0.97] * 7, [None, paint, paint, paint, "glass", paint, paint], paint)
    for sgn in (1, -1):
        box(pr, M, 0.95, 1.65, sgn * 0.97 - 0.012, sgn * 0.97 + 0.012, 1.24, 1.80, "glass", faces=("front", "back"))
        box(pr, M, -2.63, -2.58, sgn * 0.78, sgn * 0.95, 0.75, 1.45, "signal_red", faces=("left", "front", "back"))
        box(pr, M, 2.40, 2.57, sgn * 0.55, sgn * 0.88, 0.80, 0.94, "white_kerb", faces=("right", "front", "back", "top"))
    box(pr, M, -2.62, -2.60, -0.02, 0.02, 0.4, 2.0, "steel_dark", faces=("left",))
    _wheels(pr, M, (1.75, -1.75), 0.93, r=0.34)


def scooter(pr, M, paint):
    """A step through scooter on its stand."""
    Mw = M @ Matrix.Rotation(math.pi / 2, 4, "X")
    for x in (-0.62, 0.6):
        cyl(pr, Mw, x, 0.22, -0.05, 0.05, 0.22, 0.22, "black_rubber", 8)
    box(pr, M, -0.75, -0.05, -0.17, 0.17, 0.30, 0.62, paint)            # rear body
    box(pr, M, -0.70, -0.15, -0.15, 0.15, 0.62, 0.74, "black_rubber")   # seat
    box(pr, M, -0.10, 0.40, -0.12, 0.12, 0.22, 0.30, paint)             # floor
    beam(pr, tr(M, (0.42, 0, 0.25)), tr(M, (0.55, 0, 1.0)), 0.16, 0.10, paint)
    box(pr, M, 0.50, 0.60, -0.36, 0.36, 0.98, 1.03, "steel_dark")       # bars
    box(pr, M, 0.58, 0.64, -0.08, 0.08, 0.86, 0.96, "white_kerb")
    box(pr, M, -0.78, -0.74, -0.07, 0.07, 0.50, 0.56, "signal_red", faces=("left",))


def cafe(pr, M, rnd):
    """A cafe table, two chairs and a parasol."""
    cyl(pr, M, 0, 0, 0.0, 0.72, 0.04, 0.04, "iron_black", 5, caps=False)
    cyl(pr, M, 0, 0, 0.72, 0.75, 0.36, 0.36, rnd.choice(["white_paint", "wood", "iron_black"]), 10)
    for sgn in (1, -1):
        Mc = M @ Matrix.Rotation(sgn * math.pi / 2 + rnd.uniform(-0.3, 0.3), 4, "Z")
        box(pr, Mc, -0.2, 0.2, 0.5, 0.9, 0.44, 0.48, "wood")
        box(pr, Mc, -0.2, 0.2, 0.86, 0.9, 0.48, 0.88, "wood")
        for x in (-0.17, 0.17):
            box(pr, Mc, x - 0.02, x + 0.02, 0.52, 0.56, 0.0, 0.44, "iron_black", faces=("front", "back", "left", "right"))
    cyl(pr, M, 0, 0, 0.75, 2.3, 0.025, 0.025, "steel", 4, caps=False)
    canvas = rnd.choice(["canvas_cream", "canvas_red", "canvas_green", "canvas_navy", "canvas_stripe"])
    cyl(pr, M, 0, 0, 2.05, 2.45, 1.25, 0.03, canvas, 8, caps=False)
    cyl(pr, M, 0, 0, 2.45, 2.05, 0.03, 1.25, canvas, 8, caps=False)      # the underside


def wheelie_bin(pr, M, colour):
    box(pr, M, -0.29, 0.29, -0.36, 0.36, 0.05, 1.0, colour, faces=("front", "back", "left", "right"))
    box(pr, M, -0.32, 0.32, -0.40, 0.38, 1.0, 1.06, colour)
    Mw = M @ Matrix.Rotation(math.pi / 2, 4, "X")
    cyl(pr, Mw, -0.22, 0.1, -0.4, 0.4, 0.1, 0.1, "black_rubber", 6, caps=False)


def cone(pr, M):
    box(pr, M, -0.19, 0.19, -0.19, 0.19, 0.0, 0.04, "black_rubber", faces=("top", "front", "back", "left", "right"))
    cyl(pr, M, 0, 0, 0.04, 0.30, 0.15, 0.105, "orange", 6, caps=False)
    cyl(pr, M, 0, 0, 0.30, 0.42, 0.106, 0.08, "white_paint", 6, caps=False)
    cyl(pr, M, 0, 0, 0.42, 0.70, 0.081, 0.02, "orange", 6, caps=False)


def person(pr, M, jacket, legs="navy"):
    """A standing figure (camera operators, marshals), 1.78 m."""
    for y in (-0.1, 0.1):
        box(pr, M, -0.07, 0.07, y - 0.065, y + 0.065, 0.0, 0.84, legs)
    box(pr, M, -0.13, 0.12, -0.22, 0.22, 0.82, 1.42, jacket)
    for y in (-0.27, 0.27):
        box(pr, M, -0.06, 0.12, y - 0.05, y + 0.05, 0.92, 1.40, jacket)
    cyl(pr, M, 0, 0, 1.42, 1.50, 0.06, 0.06, "wood", 5, caps=False)
    cyl(pr, M, 0, 0, 1.50, 1.74, 0.105, 0.095, "wood", 6)
    cyl(pr, M, -0.01, 0, 1.66, 1.78, 0.115, 0.08, "iron_black", 6)   # hair, cap or headset band


def camera_tower(i, side, rnd):
    """A TV camera tower: 2 x 2 m scaffold, 4.5 m deck with rails and a
    skirt, a broadcast camera on a tripod and its operator."""
    sec = B.sector_of_index(i)
    pr = far(sec)
    o = B.LAP.wall_offset(i, side) + B.WALL_T + 1.8
    p = B.LAP.point(i, side * o, 0.0)
    z = B.pave_z(i, side)
    t = B.LAP.tangent[i]
    M = kit.frame((p[0], p[1], z), t)
    hgt = 4.5
    for x in (-1.0, 1.0):
        for y in (-1.0, 1.0):
            tube(pr, tr(M, (x, y, 0)), tr(M, (x, y, hgt + 1.05)), 0.03, "galvanised", 4)
    for zz in (1.5, 3.0):
        for y in (-1.0, 1.0):
            tube(pr, tr(M, (-1.0, y, zz)), tr(M, (1.0, y, zz)), 0.025, "galvanised", 4)
        tube(pr, tr(M, (-1.0, -1.0, zz - 1.4)), tr(M, (-1.0, 1.0, zz)), 0.02, "galvanised", 4)
        tube(pr, tr(M, (1.0, 1.0, zz - 1.4)), tr(M, (1.0, -1.0, zz)), 0.02, "galvanised", 4)
    box(pr, M, -1.05, 1.05, -1.05, 1.05, hgt - 0.08, hgt, "wood")
    box(pr, M, -1.05, 1.05, -1.06, 1.06, hgt, hgt + 0.55, "iron_black", faces=("front", "back", "left", "right"))
    for y in (-1.0, 1.0):
        tube(pr, tr(M, (-1.0, y, hgt + 1.0)), tr(M, (1.0, y, hgt + 1.0)), 0.025, "galvanised", 4)
    for x in (-1.0, 1.0):
        tube(pr, tr(M, (x, -1.0, hgt + 1.0)), tr(M, (x, 1.0, hgt + 1.0)), 0.025, "galvanised", 4)
    # ladder on the back
    for y in (-0.25, 0.25):
        tube(pr, tr(M, (-1.08, y, 0)), tr(M, (-1.08, y, hgt)), 0.02, "galvanised", 3)
    # camera: tripod, head, body, lens aimed up the road and slightly in
    Mc = kit.frame(tr(M, (0.1, 0.0, hgt)), t)
    for a in range(3):
        ang = a * 2 * math.pi / 3
        tube(pr, tr(Mc, (0.35 * math.cos(ang), 0.35 * math.sin(ang), 0.0)), tr(Mc, (0, 0, 1.25)), 0.02, "iron_black", 3)
    aim = Matrix.Rotation(-side * 0.35, 4, "Z")
    Mh = kit_offset(Mc, 0, 0, 1.25) @ aim
    box(pr, Mh, -0.30, 0.25, -0.12, 0.12, 0.0, 0.30, "iron_black")
    box(pr, Mh, -0.10, 0.05, -0.18, -0.12, 0.30, 0.42, "steel_dark")
    Ml = Mh @ Matrix.Rotation(math.pi / 2, 4, "Y")
    cyl(pr, Ml, -0.15, 0, 0.25, 0.65, 0.09, 0.11, "black_rubber", 8)
    box(pr, Mh, 0.58, 0.66, -0.13, 0.13, 0.03, 0.27, "black_rubber", faces=("right", "top", "left"))
    box(pr, Mh, -0.33, -0.30, -0.06, 0.06, 0.30, 0.34, "signal_red", faces=("left", "top"))   # tally light
    # the operator behind it, the broadcaster's tabard
    person(pr, kit_offset(Mc, -0.75, 0.0, 0.0) @ aim, rnd.choice(["navy", "iron_black", "canvas_navy"]))
    box(pr, M, -0.6, 0.6, -1.0, -0.3, hgt + 0.55, hgt + 0.95, "yellow", faces=("front", "back", "left", "right", "top"))
    USED.append((p[0], p[1], 3.0))


def overhead_cables(s, rnd, n=3):
    """Telephone and power cables slung across the street between the
    house fronts (old quarter, market)."""
    i = B.I(s)
    sec = B.sector_of_index(i)
    pr = near(sec)
    wl = B.LAP.wall_offset(i, 1) + B.WALL_T + B.pavement_width(i, 1) - 0.1
    wr = B.LAP.wall_offset(i, -1) + B.WALL_T + B.pavement_width(i, -1) - 0.1
    if wl + wr > 48.0:
        return
    for k in range(n):
        z0 = rnd.uniform(8.5, 11.5)
        z1 = z0 + rnd.uniform(-1.2, 1.2)
        d = rnd.uniform(-3.0, 3.0)
        a = B.LAP.point(i, wl, z0)
        j = B.I(s + d)
        c = B.LAP.point(j, -wr, z1)
        sag = rnd.uniform(0.5, 1.4)
        m = 8
        pts = []
        for q in range(m + 1):
            u = q / m
            pts.append((a[0] + (c[0] - a[0]) * u, a[1] + (c[1] - a[1]) * u, a[2] + (c[2] - a[2]) * u - sag * 4 * u * (1 - u)))
        for p0, p1 in zip(pts[:-1], pts[1:]):
            tube(pr, p0, p1, 0.014, "iron_black", 3)
        # a wall bracket at each end
        for p_ in (pts[0], pts[-1]):
            box(pr, kit.frame(p_, (1, 0)), -0.06, 0.06, -0.06, 0.06, -0.2, 0.05, "iron_black", faces=("front", "back", "left", "right"))


def string_lights(a, c, z, rnd, sag=0.9, n=22, foot=0.3):
    """Festoon lights between two points: a wire with warm bulbs, one weak
    lamp for the light map."""
    s_ = B.sector_at((a[0] + c[0]) / 2, (a[1] + c[1]) / 2)
    pr = near(s_)
    za, zc = z[0], z[1]
    pts = []
    for q in range(n + 1):
        u = q / n
        pts.append((a[0] + (c[0] - a[0]) * u, a[1] + (c[1] - a[1]) * u, za + (zc - za) * u - sag * 4 * u * (1 - u)))
    for k in range(n):
        tube(pr, pts[k], pts[k + 1], 0.01, "iron_black", 3)
        if k:
            p = pts[k]
            box(pr, kit.frame((p[0], p[1], p[2] - 0.16), (1, 0)), -0.05, 0.05, -0.05, 0.05, 0.0, 0.12, "fairy",
                faces=("bottom", "front", "back", "left", "right"))
    mid = pts[n // 2]
    LAMPS.append((mid[0], mid[1], mid[2] - 0.2, 1.0, 0.78, 0.5, foot, 10.0))


def street_strings(s, rnd, zig=0.0):
    """Festoon lights across the street at 6.5 m from fence top to fence top."""
    i = B.I(s)
    j = B.I(s + zig)
    a = B.LAP.point(i, B.LAP.wall_offset(i, 1) + B.WALL_T + 0.8, 0.0)
    c = B.LAP.point(j, -(B.LAP.wall_offset(j, -1) + B.WALL_T + 0.8), 0.0)
    z = max(a[2], c[2]) + 6.8
    string_lights(a, c, (z, z), rnd, sag=1.1, n=26)


def flag(pr, M, cols, h=6.5, w=1.5, fh=1.0, phase=0.0):
    """A flag pole with a waving flag of horizontal stripes (invented
    colours), both faces."""
    cyl(pr, M, 0, 0, 0, h, 0.05, 0.035, "galvanised", 5, caps=False)
    cyl(pr, M, 0, 0, h, h + 0.08, 0.06, 0.06, "galvanised", 5)
    xs = [0.0, w * 0.33, w * 0.66, w]
    ys = [0.0, 0.14 * math.sin(phase + 1.0), -0.12 * math.sin(phase + 2.1), 0.16 * math.sin(phase + 3.0)]
    n = len(cols)
    for k in range(3):
        for b_ in range(n):
            z0 = h - 0.1 - fh * (b_ + 1) / n
            z1 = h - 0.1 - fh * b_ / n
            droop0, droop1 = 0.08 * k, 0.08 * (k + 1)
            q = [tr(M, (xs[k] + 0.05, ys[k], z0 - droop0)), tr(M, (xs[k + 1] + 0.05, ys[k + 1], z0 - droop1)),
                 tr(M, (xs[k + 1] + 0.05, ys[k + 1], z1 - droop1)), tr(M, (xs[k] + 0.05, ys[k], z1 - droop0))]
            uv = kit.puv(cols[b_])
            pr.poly(q, [uv] * 4, False)
            pr.poly(q[::-1], [uv] * 4, False)


FLAG_SETS = [["red", "white_paint", "navy"], ["yellow", "canvas_green"], ["navy", "yellow", "navy"],
             ["white_paint", "red"], ["canvas_green", "white_paint", "orange"], ["seat_blue", "white_paint"]]


def fence_bunting(s0, s1, side, rnd, z_top=3.45, every=6.0):
    """Pennants along the top of the debris fence, sagging between posts."""
    cols = ["red", "yellow", "navy", "white_paint", "canvas_green", "orange"]
    s = s0
    k = 0
    while s < s1:
        i, j = B.I(s), B.I(s + every)
        o_i = B.LAP.wall_offset(i, side) + 0.31
        o_j = B.LAP.wall_offset(j, side) + 0.31
        a = B.LAP.point(i, side * o_i, z_top)
        c = B.LAP.point(j, side * o_j, z_top)
        pr = near(B.sector_of_index(i))
        n = 8
        for q in range(n):
            t0, t1 = q / n, (q + 1) / n
            p0 = (a[0] + (c[0] - a[0]) * t0, a[1] + (c[1] - a[1]) * t0, a[2] + (c[2] - a[2]) * t0 - 0.35 * 4 * t0 * (1 - t0))
            p1 = (a[0] + (c[0] - a[0]) * t1, a[1] + (c[1] - a[1]) * t1, a[2] + (c[2] - a[2]) * t1 - 0.35 * 4 * t1 * (1 - t1))
            m = ((p0[0] + p1[0]) / 2, (p0[1] + p1[1]) / 2, (p0[2] + p1[2]) / 2 - 0.3)
            uv = kit.puv(cols[k % len(cols)])
            k += 1
            pr.poly([p0, p1, m], [uv] * 3, False)
            pr.poly([m, p1, p0], [uv] * 3, False)
        s += every


def _slot(s, side, depth):
    """(i, M facing travel, x, y, z, pavement width) of a pavement spot
    depth metres behind the barrier's back face, or None when it is not
    free (a shortcut, the pond, the tunnel mouth, the pit lane, taken)."""
    import shortcuts as _sc
    s = s % B.L
    i = B.I(s)
    if _sc.is_open(i, side) or B.in_span(s, B.LAP.tunnel) or B.in_span(s, B.LAP.deck) or B.in_span(s, B.LAP.cutting):
        return None
    for a_, b_, sd in ((2340.0, 2500.0, -1), (2600.0, 2700.0, -1), (1990.0, 2165.0, 1)):
        if side == sd and a_ <= s <= b_:
            return None
    if side == -1 and (s > 2985.0 or s < 280.0):       # the pit lane behind Foundry Row's right barrier
        return None
    o = B.LAP.wall_offset(i, side) + B.WALL_T + depth
    p = B.LAP.point(i, side * o, 0.0)
    if _sc.keep_out(p[0], p[1], None, margin=4.0) or _sc.in_pond(p[0], p[1], 4.0):
        return None
    if B.road_clear(p[0], p[1]) < depth - 0.2:
        return None
    for (x, y, r) in USED:
        if (x - p[0]) ** 2 + (y - p[1]) ** 2 < (r + 1.0) ** 2:
            return None
    t = B.LAP.tangent[i]
    return i, kit.frame((p[0], p[1], B.pave_z(i, side)), t), p[0], p[1], B.pave_z(i, side), B.pavement_width(i, side)


# furniture, marshal posts, race towers, trees and the scaffold that stand at the kerb: (s, side, half length)
KERB_TAKEN = [(360, 1, 3), (420, -1, 3), (470, 1, 3), (500, -1, 3), (700, -1, 4), (720, -1, 3), (560, 1, 2),
              (630, -1, 2), (1150, -1, 3), (1300, -1, 3), (1700, -1, 4), (1800, -1, 3), (2000, -1, 3), (100, 1, 3),
              (-90, 1, 4), (-20, 1, 4), (40, 1, 4), (110, 1, 4), (2070, -1, 4), (2110, 1, 4), (478, 1, 10)]
KERB_TAKEN += [(s, 1 if (s // 300) % 2 else -1, 3) for s in range(150, 3150, 300)]
KERB_TAKEN += [(356 + 40 * k, 1, 3) for k in range(5)]                     # Cooper Lane trees


def _kerb_free(s, side, half):
    s = s % B.L
    for (a, sd, h) in KERB_TAKEN:
        if sd == side and abs(((s - a + B.L / 2) % B.L) - B.L / 2) < half + h:
            return False
    return True


def parked_cars(s0, s1, side, rnd, cafes=False):
    """A kerbside row of parked saloons and vans behind the barrier (and
    the odd cafe table by the shop fronts)."""
    s = s0 + rnd.uniform(1.0, 5.0)
    while s < s1:
        r = rnd.random()
        is_van = r < 0.18
        half = 2.7 if is_van else 2.45
        sc = s + half
        if not _kerb_free(sc, side, half):
            s += 3.0
            continue
        pw0 = B.pavement_width(B.I(sc % B.L), side)
        sl = _slot(sc, side, min(2.0, pw0 - 1.0))
        if sl is None or sl[5] < 2.7:
            # too narrow for a car: a cafe table by the shop front instead
            if cafes and pw0 >= 2.4 and rnd.random() < 0.55:
                sl2 = _slot(sc, side, pw0 - 1.2)
                if sl2 is not None:
                    cafe(near(B.sector_of_index(sl2[0])), sl2[1] @ Matrix.Rotation(rnd.uniform(0, 3), 4, "Z"), rnd)
                    USED.append((sl2[2], sl2[3], 1.2))
                    s += 4.5
                    continue
            s += 3.0
            continue
        i, M, x, y, z, pw = sl
        pr = near(B.sector_of_index(i))
        if rnd.random() < 0.5:
            M = M @ Matrix.Rotation(math.pi, 4, "Z")
        M = M @ Matrix.Rotation(rnd.uniform(-0.03, 0.03), 4, "Z")
        paint = rnd.choice(CAR_PAINT)
        taken = None
        if r < 0.82:
            (van if is_van else saloon)(pr, M, paint)
            taken = (x, y, half - 0.6)
        if cafes and pw >= 5.2 and rnd.random() < 0.6:
            sl2 = _slot(sc, side, pw - 1.3)
            if sl2 is not None:
                cafe(near(B.sector_of_index(sl2[0])), sl2[1] @ Matrix.Rotation(rnd.uniform(0, 3), 4, "Z"), rnd)
        elif pw >= 4.6 and rnd.random() < 0.25:
            sl2 = _slot(sc, side, pw - 0.6)
            if sl2 is not None:
                for k in range(rnd.randint(1, 3)):
                    wheelie_bin(near(B.sector_of_index(sl2[0])), kit_offset(sl2[1], k * 0.7 - 0.7, 0, 0),
                                rnd.choice(["container_green", "slate", "seat_blue", "iron_black"]))
        if taken:
            USED.append(taken)
        s += half * 2 + rnd.uniform(0.6, 2.5)


def cone_row(s0, s1, side, every=2.5, depth=0.35):
    s = s0
    while s < s1:
        sl = _slot(s, side, depth)
        if sl is not None:
            cone(near(B.sector_of_index(sl[0])), sl[1])
        s += every


def steam_grate(s, side, depth, strength=1.0, road=False):
    """A steaming grate: on the pavement an iron grille flush with the
    paving; on the road a manhole (the road has its own covers)."""
    s = s % B.L
    i = B.I(s)
    if road:
        lat = side * (B.LAP.width[i] * 0.5 - depth)
        p = B.LAP.point(i, lat, 0.0)
        STEAM.append((p[0], p[1], p[2] + 0.02, strength, 1))
        return
    sl = _slot(s, side, depth)
    if sl is None:
        return
    i, M, x, y, z, pw = sl
    box(near(B.sector_of_index(i)), M, -0.45, 0.45, -0.3, 0.3, 0.0, 0.012, "iron_black", faces=("top",))
    STEAM.append((x, y, z + 0.02, strength, 0))


def write_steam():
    import json, os
    out = [[round(x, 2), round(z, 2), round(-y, 2), round(st, 2), int(rd)] for (x, y, z, st, rd) in STEAM]
    d = os.path.join(B.OUT, "dressing")
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, "steam.json"), "w") as f:
        json.dump({"_about": "Steam grates for dressing/street.gd: [x, y, z, strength, on_road] in the "
                   "track's own space (Godot axes). Written by art_src/tracks/kiln/props.py.", "grates": out}, f, indent=0)
    print("street life: %d steam grates" % len(out))


def street_life(rnd):
    STEAM.clear()
    USED.clear()
    S = B.S
    L = B.L
    # steam: manholes on the grid and the old quarter's grates, the market, the harbour, the pond approach
    for s, side, d in ((-70.0, 1, 2.2), (-28.0, -1, 2.6), (12.0, -1, 2.4), (35.0, 1, 3.0), (62.0, 1, 2.6), (130.0, -1, 2.4),
                       (205.0, 1, 2.0), (372.0, 1, 2.0), (420.0, -1, 2.0), (470.0, 1, 2.2), (690.0, -1, 2.2),
                       (735.0, 1, 2.0), (1390.0, -1, 2.5), (1500.0, -1, 2.5), (1680.0, -1, 3.0), (1720.0, 1, 2.5),
                       (1760.0, 1, 3.0), (2010.0, -1, 2.2), (2058.0, -1, 2.5)):
        steam_grate(s, side, d, 1.0, road=True)
    for s, side in ((-40.0, 1), (60.0, 1), (340.0, 1), (385.0, -1), (430.0, 1), (455.0, -1), (515.0, 1),
                    (660.0, -1), (705.0, -1), (765.0, -1), (1395.0, 1), (1420.0, -1), (1600.0, 1), (2040.0, -1)):
        steam_grate(s, side, 0.6, 0.8)
    # camera towers: the grid, Cooper Lane, the hairpin's outside, the harbour straight, the pond approach
    for s, side in ((-60.0, 1), (20.0 - 0.0, 1), (S("T8 Pier Hairpin", 0.0) - 30.0, 1), (1660.0, 1), (1985.0, -1)):
        if _kerb_free(s, side, 1.5) and _slot(s, side, 1.8) is not None:
            camera_tower(B.I(s % L), side, rnd)
    # parked cars and vans
    for s0, s1, side, cf in ((S("Foundry Row", 0.0), L, 1, False), (0.0, 255.0, 1, False),
                             (330.0, 525.0, 1, True), (330.0, 525.0, -1, True),
                             (645.0, 778.0, -1, True), (1110.0, 1370.0, 1, False), (1112.0, 1372.0, -1, False),
                             (1765.0, 2080.0, -1, True), (1455.0, 1990.0, 1, False), (2130.0, 2380.0, -1, False)):
        parked_cars(s0, s1, side, rnd, cf)
    # cones: behind the barrier at the hairpin and Foundry Gate, the grid's pit wall end
    cone_row(S("T8 Pier Hairpin", 0.0) - 60, S("T8 Pier Hairpin", 0.0) - 38, 1)
    cone_row(S("T1 Foundry Gate", 0.0) - 30, S("T1 Foundry Gate", 0.0) - 12, 1)
    cone_row(S("Waterfront", 0.02), S("Waterfront", 0.06), -1, every=3.0)
    # overhead cables over the old quarter and the market
    for s in (322.0, 345.0, 372.0, 405.0, 438.0, 462.0, 495.0, 522.0, 650.0, 676.0, 712.0, 748.0, 770.0):
        overhead_cables(s, rnd, n=rnd.randint(2, 4))
    for s in (-150.0, -95.0, 175.0, 230.0):
        overhead_cables(s % L, rnd, n=2)
    # festoon lights over Market Row and the market square, Cooper Lane's end, the pond approach
    for k, s in enumerate(range(648, 778, 13)):
        street_strings(float(s), rnd, zig=6.0 if k % 2 else -6.0)
    for s in (318.0, 528.0, 1995.0, 2030.0):
        street_strings(s, rnd, zig=5.0)
    cx, cy = 333.0, 576.0
    cz = B.ground_h(cx, cy)
    pr = near(B.sector_at(cx, cy))
    cyl(pr, kit.world_frame(cx, cy, cz, 0.0), 0, 0, 0, 8.0, 0.09, 0.07, "iron_black", 6)
    for k in range(8):
        a = k * math.pi / 4 + 0.2
        ex, ey = cx + math.cos(a) * 26.0, cy + math.sin(a) * 14.0
        if B.road_clear(ex, ey) < 2.0:
            continue
        string_lights((cx, cy), (ex, ey), (cz + 7.9, B.ground_h(ex, ey) + 4.5), rnd, sag=0.7, n=20, foot=0.25)
        cyl(pr, kit.world_frame(ex, ey, B.ground_h(ex, ey), 0.0), 0, 0, 0, 4.6, 0.06, 0.05, "iron_black", 5, caps=False)
    # flags: poles behind the barrier down the grid straight and along the harbour
    k = 0
    for s0, s1, side, every in ((-260.0, 240.0, 1, 18.0), (1460.0, 2000.0, 1, 30.0), (S("T8 Pier Hairpin", 0.0) - 50, S("T8 Pier Hairpin", 0.0), 1, 12.0)):
        s = s0
        while s < s1:
            if _kerb_free(s, side, 1.0):
                sl = _slot(s, side, 0.45)
                if sl is not None:
                    i, M, x, y, z, pw = sl
                    flag(far(B.sector_of_index(i)), M @ Matrix.Rotation(-math.pi * 0.5 * side + 0.4, 4, "Z"),
                         FLAG_SETS[k % len(FLAG_SETS)], h=7.0, phase=k * 1.7)
                    k += 1
            s += every
    # pennants along the fence top on the grid straight, Market Row, the hairpin approach
    fence_bunting(-300.0 % L, L - 0.5, 1, rnd)
    fence_bunting(0.0, 250.0, 1, rnd)
    fence_bunting(0.0, 250.0, -1, rnd)
    fence_bunting(645.0, 775.0, -1, rnd)
    fence_bunting(S("T8 Pier Hairpin", 0.0) - 120, S("T8 Pier Hairpin", 0.0) - 5, -1, rnd)
    write_steam()


def halos():
    """One haze halo card per lamp head (lamp_halo material, see
    shaders/halo.gdshader): the harbour mist catching the light."""
    for l in LAMPS:
        x, y, z, r, g, b, foot, reach = l[:8]
        if foot < 0.5:
            continue
        rad = 1.2 + 0.18 * min(reach, 40.0)
        sec = B.sector_at(x, y)
        h = mb("s%02d_halo_near" % sec, "lamp_halo")
        h.has_uv2 = True
        c = (min(1.0, r), min(1.0, g), min(1.0, b), min(1.0, 0.35 + foot * 0.35))
        e = 0.02     # a hair of real size, so no importer drops the card as degenerate
        zc = z - 0.15
        h.poly([(x - e, y, zc - e), (x + e, y, zc - e), (x + e, y, zc + e), (x - e, y, zc + e)], [(0, 0), (1, 0), (1, 1), (0, 1)], False,
               [(-rad, -rad), (rad, -rad), (rad, rad), (-rad, rad)], [c] * 4)


def works_yard(rnd):
    """Block 11's yard south of the Yard run: container stacks, a gantry
    crane over them, a fuel canopy lit white, pallets and tyre stacks; sodium
    floods on 20 m towers."""
    for k in range(26):
        x = rnd.uniform(-60, 380)
        y = rnd.uniform(-230, -70)
        if B.road_clear(x, y) < 6.0:
            continue
        z = B.ground_h(x, y)
        pr = far(B.sector_at(x, y))
        n = rnd.randint(1, 3)
        M = kit.world_frame(x, y, z, rnd.choice([0.0, math.pi / 2]))
        c = rnd.choice(["container_red", "container_blue", "container_green", "rust", "galvanised"])
        box(pr, M, -6.1, 6.1, -1.25, 1.25, 0.0, n * 2.6, c, faces=("top", "front", "back", "left", "right"))
    # the gantry crane
    x, y = 200.0, -120.0
    z = B.ground_h(x, y)
    pr = far(B.sector_at(x, y))
    M = kit.world_frame(x, y, z, 0.0)
    for lx in (-14.0, 14.0):
        for ly in (-20.0, 20.0):
            box(pr, M, lx - 0.5, lx + 0.5, ly - 0.5, ly + 0.5, 0.0, 16.0, "crane_yellow")
        box(pr, M, lx - 0.6, lx + 0.6, -21.0, 21.0, 16.0, 17.4, "crane_yellow")
    box(pr, M, -15.0, 15.0, -1.0, 1.0, 17.4, 18.6, "crane_yellow")
    box(pr, M, -1.5, 1.5, -1.6, 1.6, 15.0, 17.4, "steel_dark")
    box(pr, M, -0.4, 0.4, -0.4, 0.4, 18.6, 19.2, "nav_red")
    # fuel canopy
    x, y = 60.0, -75.0
    z = B.ground_h(x, y)
    pr = far(B.sector_at(x, y))
    M = kit.world_frame(x, y, z, 0.0)
    for lx in (-6.0, 6.0):
        box(pr, M, lx - 0.25, lx + 0.25, -0.25, 0.25, 0.0, 5.0, "white_paint")
    box(pr, M, -10.0, 10.0, -6.0, 6.0, 5.0, 5.8, "white_paint")
    box(pr, M, -9.5, 9.5, -5.5, 5.5, 4.98, 5.0, "led_strip")
    for lx in (-3.0, 3.0):
        box(pr, M, lx - 0.4, lx + 0.4, -0.3, 0.3, 0.0, 1.8, "seat_grey")
    LAMPS.append((x, y, z + 5.0, 0.95, 0.97, 1.0, 1.6, 22.0))
    for (x, y) in ((40.0, -160.0), (160.0, -200.0), (300.0, -150.0), (120.0, -70.0)):
        z = B.ground_h(x, y)
        pr = far(B.sector_at(x, y))
        M = kit.world_frame(x, y, z, 0.0)
        cyl(pr, M, 0, 0, 0, 20.0, 0.35, 0.25, "galvanised", 6)
        box(pr, M, -1.2, 1.2, -0.3, 0.3, 19.0, 20.4, "lamp_sodium")
        LAMPS.append((x, y, z + 20.0, 1.0, 0.72, 0.38, 1.0, 60.0))


def build_props():
    rnd = random.Random(77)
    build_lamps()
    build_fence()
    start_gantry()
    marshal_posts()
    S = B.S
    # spectator areas and hoardings: the start straight, the square, the chicane, the hairpin, the park
    hoardings(-140.0 % B.L, B.L - 1.0, -1, [0, 3, 7, 13, 22, 24], glow=0.3)
    hoardings(1.0, 120.0, -1, [24, 25, 21, 19], glow=0.3)
    hoardings(S("Market Row", 0.05), S("Market Row", 0.9), 1, [1, 2, 17, 5, 22], glow=0.2)
    hoardings(S("T8 Pier Hairpin", -0.0) - 40, S("Waterfront", 0.05), 1, [21, 6, 24, 25], glow=0.3)
    hoardings(S("Harbour Park", 0.55), S("T10 Park Esses", 0.9), 1, [17, 18, 19, 25], glow=0.2)
    spectators(S("Market Row", 0.05), S("Market Row", 0.95), 1, rnd)
    spectators(S("T10 Park Esses", 0.0), S("T11 Park Esses exit", 0.9), 1, rnd, depth=2.0)
    spectators(S("Lock approach", 0.0), S("Lock approach", 0.9), 1, rnd)
    spectators(S("Meridian Avenue", 0.1), S("Meridian Avenue", 0.9), -1, rnd, depth=1.2)
    # grandstands
    grandstand(23.0, 92.0, 23.0, 206.0, (-1.0, 0.0), 14, B.sector_at(30, 150), rnd)
    grandstand(312.0, 541.0, 420.0, 541.0, (0.0, -1.0), 18, B.sector_at(360, 545), rnd)
    grandstand(1064.0, 470.0, 1064.0, 528.0, (-1.0, 0.0), 16, B.sector_at(1066, 500), rnd)
    # trees: the avenue's double row, the esplanade, the old quarter, the park
    street_trees(S("Meridian Avenue", 0.0), S("Meridian Avenue", 1.0), -1, 16.0, rnd, h=(10, 13), extra=2.0, lit=True)
    street_trees(S("Meridian Avenue", 0.0), S("Meridian Avenue", 1.0), -1, 16.0, rnd, h=(9, 12), extra=9.0)
    street_trees(S("Waterfront", 0.05), S("Waterfront", 0.5), -1, 20.0, rnd, h=(9, 12), extra=1.8)
    street_trees(S("Cooper Lane", 0.1), S("Cooper Lane", 0.9), 1, 40.0, rnd, h=(5, 7), extra=1.0)
    street_trees(S("T10 Park Esses", 0.0), S("Park exit", 1.0), 1, 18.0, rnd, h=(11, 15), extra=4.0, lit=True)
    street_trees(S("Harbour Park", 0.05), S("Harbour Park", 0.3), 1, 15.0, rnd, h=(11, 14), extra=5.0, lit=True)
    for k in range(40):
        x, y = rnd.uniform(410, 465), rnd.uniform(-30, 200)
        if B.road_clear(x, y) > 3:
            tree(B.sector_at(x, y), x, y, B.ground_h(x, y), rnd.uniform(10, 15), rnd)
    for k in range(25):
        x, y = rnd.uniform(380, 465), rnd.uniform(350, 455)
        if B.road_clear(x, y) > 3:
            tree(B.sector_at(x, y), x, y, B.ground_h(x, y), rnd.uniform(10, 15), rnd, lit=k % 3 == 0)
    # Cooper Lane: lanterns, bollards, phone box, bins
    for s in (330.0, 390.0, 450.0, 510.0):
        lanterns(s, rnd)
    bollards(S("Cooper Lane", 0.05), S("Cooper Lane", 0.95), 1, 4.0)
    bollards(S("Cooper Lane", 0.05), S("Cooper Lane", 0.95), -1, 4.0)
    for s, side, kind in ((360, 1, "phone"), (420, -1, "bin"), (470, 1, "box"), (500, -1, "bench"), (700, -1, "shelter"),
                          (720, -1, "bench"), (560, 1, "signal"), (630, -1, "signal"), (1150, -1, "bin"),
                          (1300, -1, "bench"), (1700, -1, "shelter"), (1800, -1, "bench"), (2000, -1, "bin"),
                          (2450, -1, "bin"), (2550, -1, "box"), (100, 1, "box")):
        furniture(float(s), side, kind)
    footbridge(840.0)
    for s_, br in ((706.0, [5, 18]), (1240.0, [24, 25]), (2560.0, [19, 13]), (60.0, [22, 23])):
        overhead_banner(s_, br)
    if B.HI:
        # desktop clutter on its own random stream (phones skip it; the rest
        # of the place stays identical on both)
        r2 = random.Random(31)
        for s_ in (360.0, 420.0, 480.0, 660.0, 740.0):
            bunting(s_, r2)
        parked(r2)
        street_life(random.Random(41))
    braking_boards()
    quay_and_lock(rnd)
    hover_lane_posts()
    tunnel_signs()
    far_skyline(random.Random(99))
    market_square(rnd)
    scaffold(472.0, 1)
    pier_light()
    boats(rnd)
    docks(rnd)
    rail_yard(rnd)
    works_yard(random.Random(55))
    tram()
    halos()
    print("props: %d lamps" % len(LAMPS))
