"""Lowtide Quarter's street blocks (research/street-circuit.md section 4).

Buildings are made from a small kit by script: a mass whose walls carry the
facade shader's procedural windows (pattern, lit fraction and seed in UV2),
ground floor shopfronts (stallriser, lit display glass, pilasters, a fascia
sign with an invented name, awnings, roller shutters), cornices, parapets,
pitched roofs and chimneys. Frontages follow the lap; the rest of the city
(side streets and the blocks behind) is filled on a street grid so the city
never ends at the kerb. Everything is seeded: both variants get the same city.

Facade vertex data: UV (u metres along, v metres up from the base), UV2
(pattern + lit fraction, seed), COLOR (tint / 63, AO, kind, light map weight).
"""
import math, random
from mathutils import Vector, Matrix
import kit, palette
from kit import mb, tr, wall_box, quad_m, box

B = None
OCC = {}           # 2 m grid cells -> True where a building stands
LIGHTS = []        # (x, y, z, r, g, b, intensity, reach): shop windows etc. for the light map
DEEP_FRONTS = ""     # the street kind while a frontage gets deep fronts (desktop): see FRONT_FN
CELL = 2.0
LANDMARKS = {}

# style: (facade kind, window pattern, ground floor height, storey height, spacing)
STYLES = {
    "brick": (0.05, 1, 4.2, 3.2, 2.0),
    "plaster": (0.15, 1, 4.2, 3.2, 2.0),
    "civic": (0.25, 2, 4.6, 3.8, 3.0),
    "slab": (0.35, 3, 4.2, 3.0, 3.0),
    "office": (0.25, 4, 5.0, 3.6, 1.5),
    "office_c": (0.35, 4, 5.0, 3.6, 1.5),
    "glass": (0.55, 5, 6.0, 3.6, 1.5),
    "panel": (0.45, 4, 5.0, 3.6, 1.5),
    "industrial": (0.05, 6, 4.2, 4.0, 3.0),
    "warehouse": (0.05, 7, 4.2, 3.6, 3.0),
    "stucco": (0.15, 2, 4.4, 3.4, 3.0),
}
SHOP_BRANDS = [k for k in range(26)]


def init(b):
    global B
    B = b
    OCC.clear()
    LIGHTS.clear()
    LANDMARKS.clear()


def col(tint, kind, ao=1.0, a=1.0):
    return (tint / 63.0, ao, kind, a)


# --------------------------------------------------------------------------
# Occupancy
# --------------------------------------------------------------------------
def _cells_of(M, x0, x1, y0, y1, pad=0.0):
    out = []
    n_x = max(1, int((x1 - x0) / 1.5) + 1)
    n_y = max(1, int((y1 - y0) / 1.5) + 1)
    for a in range(n_x + 1):
        for c in range(n_y + 1):
            p = tr(M, (x0 - pad + (x1 - x0 + 2 * pad) * a / n_x, y0 - pad + (y1 - y0 + 2 * pad) * c / n_y, 0))
            out.append((int(math.floor(p.x / CELL)), int(math.floor(p.y / CELL))))
    return out


def lot_free(M, w, d, margin=0.4):
    cells = _cells_of(M, 0, w, 0, d)
    hit = sum(1 for c in cells if c in OCC)
    if hit > 0:
        return False
    for (x, y) in ((0, 0), (w, 0), (w, d), (0, d), (w / 2, d / 2), (w / 2, d), (0, d / 2), (w, d / 2), (w / 2, 0)):
        p = tr(M, (x, y, 0))
        if B.road_clear(p.x, p.y) < margin:
            return False
        if B.is_water(p.x, p.y) or zone_reserved(p.x, p.y):
            return False
    return True


def occupy(M, w, d):
    for c in _cells_of(M, 0, w, 0, d, pad=-0.5):
        OCC[c] = True


def cell_blocked(x, y, cell):
    for dx in (-0.45, 0.0, 0.45):
        for dy in (-0.45, 0.0, 0.45):
            c = (int(math.floor((x + dx * cell) / CELL)), int(math.floor((y + dy * cell) / CELL)))
            if c not in OCC:
                return False
    return True


# --------------------------------------------------------------------------
# Zones
# --------------------------------------------------------------------------
SQUARE = (296.0, 446.0, 538.0, 612.0)        # the market square (north of Market Row)
PARK_QUAY = (366.0, 470.0, 346.0, 460.0)     # Harbour Park along the quay
PARK_ESSES = (404.0, 470.0, -40.0, 205.0)    # the park beside the esses
RAIL_YARD = (120.0, 470.0, 258.0, 344.0)     # under the Skyline Deck
WORKS_YARD = (-120.0, 430.0, -250.0, -48.0)  # south of the Yard run
DOCKS = (470.0, 1330.0, -300.0, 205.0)
PIER = (990.0, 1030.0, 486.0, 505.0)
ESPLANADE = (690.0, 1012.0, 487.0, 504.0)
PITS = (10.0, 48.0, -10.0, 345.0)   # pit lane, pit building (y 214 to 334) and the grid stand (y 90 to 210)


def _in(r, x, y):
    return r[0] <= x <= r[1] and r[2] <= y <= r[3]


def zone_reserved(x, y):
    for r in (SQUARE, PARK_QUAY, PARK_ESSES, RAIL_YARD, WORKS_YARD, DOCKS, PIER, ESPLANADE, PITS):
        if _in(r, x, y):
            return True
    return False


def zone_kind(x, y):
    if _in(SQUARE, x, y) or _in(PIER, x, y):
        return 0.75
    if _in(PARK_QUAY, x, y) or _in(PARK_ESSES, x, y):
        return 0.45
    if _in(RAIL_YARD, x, y):
        return 0.65
    if _in(WORKS_YARD, x, y) or _in(DOCKS, x, y) or _in(PITS, x, y):
        return 0.55
    return 0.15


# --------------------------------------------------------------------------
# A building
# --------------------------------------------------------------------------
def building(sec, M, w, d, storeys, style, tint, lit=0.35, seed=0.0, ground="shops", roof="flat",
             rnd=None, brands=None, cornice=True, back_lit=None, near=True, simple=False, detail=False,
             outline=True):
    """M: frame at the front left corner on the base (local x along the
    front, y into the lot, z up; the front looks to -y)."""
    kind, pat, gh, sh, sp = STYLES[style]
    H = gh + storeys * sh
    # whole part picks the window rhythm (shader and window_layout agree on it)
    seed = math.floor(seed) + 0.37
    f = mb("s%02d_facade" % sec, "facade")
    f.has_uv2 = True
    lit_code = pat + min(0.99, lit)
    f.c = col(tint, kind)
    f.u2 = (lit_code, seed)
    # the mass, from 1.5 m below the base (slopes) to the eaves
    if simple:
        # far from the lap on phones: the mass and its roof only
        wall_box(f, M, 0, w, 0, d, -1.5, H, uv2=(lit_code, seed), top=True)
        f.c = (1.0, 1.0, 0.0, 1.0)
        f.u2 = (0.0, 0.0)
        occupy(M, w, d)
        return H
    wall_box(f, M, 0, w, 0, d, -1.5, H, uv2=(lit_code, seed), top=(roof == "flat"))
    top = "none"
    if roof == "flat" and outline and (B.HI or detail):
        top = roofline(sec, M, w, d, H, style, tint, lit_code, seed, storeys, simple_far=not near)
    if roof == "flat":
        if top != "mansard":
            # parapet ring (no windows) and the roof
            f.c = col(tint, kind)
            f.u2 = (0.0, seed)
            if B.HI:
                wall_box(f, M, -0.05, w + 0.05, -0.05, d + 0.05, H, H + 0.9, uv2=(0.0, seed), top=False)
                # coping stones along the parapet
                f.c = col(10 if kind < 0.3 else 16, 0.7)
                wall_box(f, M, -0.12, w + 0.12, -0.12, 0.2, H + 0.9, H + 1.02, uv2=(0.0, seed), top=True,
                         bottom=True, sides=("front", "left", "right"))
            f.c = col(14 if kind < 0.3 else 16, 0.65)
            P = lambda x, y, z: tr(M, (x, y, z))
            f.poly([P(0.25, 0.25, H + 0.6), P(w - 0.25, 0.25, H + 0.6), P(w - 0.25, d - 0.25, H + 0.6), P(0.25, d - 0.25, H + 0.6)],
                   [(0, 0), (w, 0), (w, d), (0, d)], False, [(0.0, seed)] * 4)
        if cornice and kind < 0.3 and B.HI:
            f.c = col(21 if tint not in (8, 21) else 10, 0.75)
            wall_box(f, M, -0.3, w + 0.3, -0.45, 0.0, H - 0.1, H + 0.35, uv2=(0.0, seed), top=True, bottom=True,
                     sides=("front", "left", "right"))
    else:
        # pitched: ridge along the street, slate or tile
        rh = min(3.2, d * 0.35)
        f.c = col(14 if rnd.random() < 0.6 else 15, 0.65)
        P = lambda x, y, z: tr(M, (x, y, z))
        f.poly([P(-0.2, -0.4, H), P(w + 0.2, -0.4, H), P(w + 0.2, d / 2, H + rh), P(-0.2, d / 2, H + rh)],
               [(0, 0), (w, 0), (w, d / 2), (0, d / 2)], False, [(0.0, seed)] * 4)
        f.poly([P(w + 0.2, d + 0.4, H), P(-0.2, d + 0.4, H), P(-0.2, d / 2, H + rh), P(w + 0.2, d / 2, H + rh)],
               [(0, 0), (w, 0), (w, d / 2), (0, d / 2)], False, [(0.0, seed)] * 4)
        f.c = col(tint, kind)
        for x in (0.0, w):
            tri = [P(x, 0, H), P(x, d, H), P(x, d / 2, H + rh)]
            if x == 0.0:
                tri = tri[::-1]
            f.poly(tri, [(0, H), (d, H), (d / 2, H + rh)], False, [(0.0, seed)] * 3)
        # chimney stacks on the party walls
        f.c = col(2, 0.05)
        for x in (0.3, w - 0.9):
            if rnd.random() < 0.7 and B.HI:
                wall_box(f, M, x, x + 0.6, d / 2 - 0.5, d / 2 + 0.5, H + rh - 0.6, H + rh + 1.2, uv2=(0.0, seed))
    f.c = (1.0, 1.0, 0.0, 1.0)
    f.u2 = (0.0, 0.0)
    detail_rnd = random.Random(int(seed * 1000) + 17)
    facade_detail(sec, M, w, H, style, tint, storeys, detail_rnd, windows=detail, roof=roof, d=d, seed=seed)
    if ground in ("shops", "lobby") and roof == "flat" and storeys >= 3 and w >= 12.0 and rnd.random() < 0.3:
        # a lit roof sign: an invented brand on a steel frame above the parapet
        sg = mb("s%02d_signs" % sec, "signs")
        pr = mb("s%02d_props" % sec, "props")
        k = rnd.randrange(26)
        rect = palette.sign_rect(k)
        x0, x1, z0, z1 = fit_sign(1.0, w - 1.0, H + 2.4, 1.6, rect)
        box(pr, M, x0 - 0.1, x1 + 0.1, 0.4, 0.55, H + 0.6, z1 + 0.1, "steel_dark")
        sign_face(sg, M, x0, x1, z0, z1, 0.38, rect, glow=1.0)
    if ground == "shops":
        shopfronts(sec, M, w, gh, tint, rnd, brands, near)
    elif ground == "lobby":
        lobby(sec, M, w, gh, tint, rnd)
    elif ground == "arches":
        arches(sec, M, w, gh, tint, rnd)
    if DEEP_FRONTS and B.HI and detail:
        FRONT_FN[DEEP_FRONTS](sec, M, w, H, style, tint, storeys, seed)
    occupy(M, w, d)
    return H


PATTERN = {1: (2.0, 1.1, 1.7, 3.2, 4.2), 2: (3.0, 1.4, 2.4, 3.8, 4.6), 3: (3.0, 2.4, 1.5, 3.0, 4.2),
           4: (1.5, 1.3, 2.6, 3.6, 5.0), 5: (1.5, 1.42, 2.9, 3.6, 6.0), 6: (3.0, 2.4, 2.6, 4.0, 4.2),
           7: (3.0, 1.6, 2.6, 3.6, 4.2)}


def window_layout(pat, seed, c, k):
    """Where the facade shader draws window column c of storey k: (centre
    offset from the bay centre, width, shown). Mirrors the rhythm block in
    facade.gdshader (whole numbers only, so both agree)."""
    sw, ww, wh, st, gf = PATTERN[pat]
    r0 = int(math.floor(seed))
    rm = r0 % 6
    off, blank = 0.0, False
    if rm == 1:
        kk = min(sw * 0.2, max(0.0, (sw - ww) * 0.5 - 0.08))
        off = kk if c % 2 == 0 else -kk
    elif rm == 2:
        blank = (c + r0) % 3 >= 2
    elif rm == 3 and pat in (3, 4, 5):
        ww = sw - 0.1
    elif rm in (3, 4):
        ww = min(sw - 0.3, ww * 1.45) if c % 2 == 0 else ww * 0.75
    if pat <= 2 or pat >= 6:
        blank = blank or (c * 7 + k * 3 + r0) % 17 == 0
    return off, ww, not blank


def window_face(f, M, x0, x1, y, z0, z1, pat, lit_code, seed, c=None):
    """A quad (facing -y at depth y) framing exactly one window of the
    shader's pattern: dormers, attic lights, landmark openings."""
    sw, ww, wh, st, gf = PATTERN[pat]
    sill = 0.35 if pat == 5 else max(0.25, (st - wh) * 0.42)
    s0 = math.floor(seed) - (int(math.floor(seed)) % 6) + 0.37     # a regular rhythm
    if c is None:
        c = 0
        while not window_layout(pat, s0, c, 0)[2]:
            c += 1
    uc = (c + 0.5) * sw
    hw_ = (x1 - x0) / 2
    vc = gf + sill + wh / 2
    hz = (z1 - z0) / 2
    quad_m(f, tr(M, (x0, y, z0)), tr(M, (x1, y, z0)), tr(M, (x1, y, z1)), tr(M, (x0, y, z1)),
           uc - hw_, vc - hz, uc + hw_, vc + hz, uv2=(lit_code, s0))


def facade_detail(sec, M, w, H, style, tint, storeys, r, windows=False, roof="flat", d=10.0, seed=0.37):
    """Desktop only: string courses at each floor, iron balconies and shutters
    on the old quarter, balconies on the slabs, fins on offices. Its own
    random stream, so the phone city (which skips this) stays the same."""
    if not B.HI:
        return
    kind, pat, gh, sh, sp = STYLES[style]
    sw, ww, wh, st, gf = PATTERN[pat]
    f = mb("s%02d_facade_near" % sec, "facade")
    f.has_uv2 = True
    pr = mb("s%02d_props_near" % sec, "props")
    f.u2 = (0.0, 0.0)
    trim = 21 if tint not in (8, 21) else 10
    if kind < 0.3 and pat in (1, 2, 6, 7):
        f.c = col(trim if pat in (1, 2) else 2, 0.75)
        for k in range(storeys + 1):
            z = gf + k * st - 0.12
            if z > H - 0.3:
                break
            wall_box(f, M, -0.02, w + 0.02, -0.12, 0.0, z, z + 0.16, uv2=(0.0, 0.0), sides=("front",), top=True,
                     bottom=True)
    sill = max(0.25, (st - wh) * 0.42)
    n_cols = int(w / sw)
    for c in range(n_cols):
        for k in range(storeys):
            off, ww, shown = window_layout(pat, seed, c, k)
            xc = (c + 0.5) * sw + off
            z0 = gf + k * st + sill
            if z0 + wh > H:
                break
            if not shown and style != "slab" and pat != 4:
                continue
            if windows and pat in (1, 2, 6, 7):
                # stone sill and lintel round the shader's window: real relief
                f.c = col(10 if pat in (1, 2) else 2, 0.75)
                wall_box(f, M, xc - ww / 2 - 0.12, xc + ww / 2 + 0.12, -0.11, 0.0, z0 - 0.1, z0, uv2=(0.0, 0.0),
                         sides=("front", "left", "right"), top=True, bottom=True)
                if pat != 7:
                    wall_box(f, M, xc - ww / 2 - 0.08, xc + ww / 2 + 0.08, -0.05, 0.0, z0 + wh, z0 + wh + 0.22,
                             uv2=(0.0, 0.0), sides=("front", "left", "right"), bottom=True)
            if style == "slab":
                if (c % 2 == 0):
                    box(pr, M, xc - 1.4, xc + 1.4, -1.2, 0.0, z0 - 0.35, z0 - 0.2, "concrete")
                    box(pr, M, xc - 1.4, xc + 1.4, -1.2, -1.15, z0 - 0.2, z0 + 0.8, "white_paint" if r.random() < 0.7 else "rust")
            elif pat == 1 and k >= 0:
                roll = r.random()
                if roll < 0.18:
                    # a small iron balcony
                    box(pr, M, xc - 0.75, xc + 0.75, -0.55, 0.0, z0 - 0.08, z0, "iron_black")
                    for x in (xc - 0.75, xc + 0.72):
                        box(pr, M, x, x + 0.03, -0.55, 0.0, z0, z0 + 0.9, "iron_black")
                    box(pr, M, xc - 0.75, xc + 0.75, -0.56, -0.52, z0 + 0.85, z0 + 0.9, "iron_black")
                    box(pr, M, xc - 0.75, xc + 0.75, -0.55, -0.53, z0 + 0.05, z0 + 0.12, "iron_black")
                elif roll < 0.5 and style == "plaster":
                    sw_ = r.choice(["iron_green", "wood", "canvas_green", "white_paint"])
                    for x0 in (xc - ww / 2 - 0.5, xc + ww / 2 + 0.02):
                        box(pr, M, x0, x0 + 0.48, -0.06, -0.01, z0, z0 + wh, sw_)
                elif roll < 0.6:
                    box(pr, M, xc - 0.6, xc + 0.6, -0.3, 0.0, z0 - 0.05, z0 + 0.22, "wood_dark")
            elif pat == 4 and c % 2 == 0:
                f.c = col(16, 0.45)
                wall_box(f, M, c * sw - 0.06, c * sw + 0.06, -0.35, 0.0, gf, H, uv2=(0.0, 0.0), sides=("front", "left", "right"))
                break
    if windows and roof == "flat":
        # roof clutter breaks the box silhouettes: plant rooms, AC units,
        # a water tank, an aerial
        n = r.randint(1, 4)
        for k in range(n):
            x = r.uniform(1.5, max(1.6, w - 2.5))
            y = r.uniform(2.0, max(2.1, d - 2.5))
            kind_ = r.random()
            if kind_ < 0.45:
                box(pr, M, x, x + 1.3, y, y + 0.9, H + 0.6, H + 1.6, "galvanised", "steel_dark")
            elif kind_ < 0.7:
                # a timber water tank on a steel stand, conical cap
                for (lx_, ly_) in ((-0.8, -0.8), (0.8, -0.8), (0.8, 0.8), (-0.8, 0.8)):
                    box(pr, M, x + lx_ - 0.06, x + lx_ + 0.06, y + ly_ - 0.06, y + ly_ + 0.06, H + 0.6, H + 2.6,
                        "steel_dark")
                box(pr, M, x - 0.95, x + 0.95, y - 0.95, y + 0.95, H + 2.55, H + 2.7, "steel_dark")
                kit.cyl(pr, M, x, y, H + 2.7, H + 5.0, 1.15, 1.15, "wood_dark", 10)
                kit.cyl(pr, M, x, y, H + 5.0, H + 5.9, 1.25, 0.05, "slate", 10, caps=False)
            elif kind_ < 0.85:
                box(pr, M, x, x + 3.5, y, y + 2.5, H + 0.6, H + 3.2, "concrete_dark", "steel_dark")
            else:
                box(pr, M, x, x + 0.08, y, y + 0.08, H + 0.6, H + 5.5, "steel_dark")
                box(pr, M, x - 0.6, x + 0.7, y, y + 0.05, H + 4.8, H + 4.85, "steel_dark")
    f.c = (1.0, 1.0, 0.0, 1.0)


def deep_front(sec, M, w, H, style, tint, storeys, seed):
    """Desktop only, for a street the player meets first (Foundry Row): the
    front stops being one flat wall. Brick piers every second bay standing
    0.3 m proud, each window set in a brick surround (jambs and a soldier
    course head) so its glass sits 0.25 m back with lit reveals, stone sills,
    a stone band over the ground floor, corbels under the cornice, cast iron
    downpipes with hoppers, and the ground floor workshops given deep
    frames, fascia boards, doors and a canvas awning over the lit ones.
    Same window rhythm as the shader (window_layout), its own random stream,
    no new draw call (the sector's facade_near and props_near meshes)."""
    kind, pat, gh, sh, sp = STYLES[style]
    sw, ww, wh, st, gf = PATTERN[pat]
    r = random.Random(int(seed * 1000) + 4049)
    f = mb("s%02d_facade_near" % sec, "facade")
    f.has_uv2 = True
    pr = mb("s%02d_props_near" % sec, "props")
    sg = mb("s%02d_signs" % sec, "signs")
    brick = col(tint, kind)
    stone = col(10, 0.75)
    n_cols = int(w / sw)
    sill = max(0.25, (st - wh) * 0.42)
    # piers: every second bay line, full height, with a stone cap at the band
    for c in range(0, n_cols + 1, 2):
        x = min(c * sw, w)
        x0, x1 = max(0.0, x - 0.3), min(w, x + 0.3)
        f.c = brick
        wall_box(f, M, x0, x1, -0.3, 0.0, -0.2, H - 0.1, uv2=(0.0, 0.0), sides=("front", "left", "right"))
        f.c = stone
        wall_box(f, M, x0 - 0.05, x1 + 0.05, -0.38, 0.0, gf - 0.25, gf, uv2=(0.0, 0.0),
                 sides=("front", "left", "right"), top=True, bottom=True)
    # a stone band over the ground floor, the full width
    f.c = stone
    wall_box(f, M, 0.0, w, -0.22, 0.0, gf - 0.2, gf + 0.05, uv2=(0.0, 0.0), sides=("front",), top=True, bottom=True)
    # window surrounds: brick jambs and a soldier course head, 0.25 m proud
    for c in range(n_cols):
        for k in range(storeys):
            off, ww_, shown = window_layout(pat, seed, c, k)
            if not shown:
                continue
            xc = (c + 0.5) * sw + off
            z0 = gf + k * st + sill
            if z0 + wh > H - 0.4:
                break
            f.c = brick
            for xa, xb in ((xc - ww_ / 2 - 0.2, xc - ww_ / 2), (xc + ww_ / 2, xc + ww_ / 2 + 0.2)):
                wall_box(f, M, xa, xb, -0.25, 0.0, z0 - 0.02, z0 + wh + 0.02, uv2=(0.0, 0.0),
                         sides=("front", "left", "right"))
            f.c = col(tint, kind, ao=0.85)
            wall_box(f, M, xc - ww_ / 2 - 0.2, xc + ww_ / 2 + 0.2, -0.27, 0.0, z0 + wh, z0 + wh + 0.34,
                     uv2=(0.0, 0.0), sides=("front", "left", "right"), bottom=True, top=True)
            f.c = stone
            wall_box(f, M, xc - ww_ / 2 - 0.26, xc + ww_ / 2 + 0.26, -0.32, 0.0, z0 - 0.14, z0 - 0.02,
                     uv2=(0.0, 0.0), sides=("front", "left", "right"), top=True, bottom=True)
    # corbels under the cornice, every 0.9 m
    f.c = stone
    x = 0.45
    while x < w - 0.3:
        wall_box(f, M, x - 0.12, x + 0.12, -0.36, 0.0, H - 0.55, H - 0.1, uv2=(0.0, 0.0),
                 sides=("front", "left", "right"), bottom=True)
        x += 0.9
    # cast iron downpipes with hoppers, on every fourth pier line
    for c in range(2, n_cols, 4):
        x = c * sw + 0.42
        if x > w - 0.5:
            break
        box(pr, M, x - 0.16, x + 0.16, -0.46, -0.3, H - 0.75, H - 0.4, "iron_black")
        kit.cyl(pr, M, x, -0.38, 0.0, H - 0.75, 0.065, 0.065, "iron_black", 8, caps=False)
        for z in range(2, int(H - 1), 3):
            box(pr, M, x - 0.1, x + 0.1, -0.32, -0.3, z, z + 0.06, "iron_black")
    # the workshops: deep frames, a fascia board, doors, awnings over the lit ones
    x = 0.0
    while x + 7.0 <= w:
        f.c = brick
        for xa, xb in ((x + 1.0, x + 1.35), (x + 6.65, x + 7.0)):
            wall_box(f, M, xa, xb, -0.45, -0.05, 0.0, gh - 0.6, uv2=(0.0, 0.0), sides=("front", "left", "right"))
        f.c = col(19, 0.75)
        wall_box(f, M, x + 1.0, x + 7.0, -0.5, -0.05, gh - 0.6, gh - 0.1, uv2=(0.0, 0.0),
                 sides=("front", "left", "right"), bottom=True, top=True)
        roll = r.random()
        if roll < 0.5:
            k = r.randrange(26)
            rect = palette.sign_rect(k)
            x0, x1, z0, z1 = fit_sign(x + 1.6, x + 6.4, gh - 0.35, 0.4, rect)
            sign_face(sg, M, x0, x1, z0, z1, -0.52, rect, glow=0.6 if roll < 0.25 else 0.0)
        if roll < 0.3:
            # a canvas awning on iron arms over a lit bay
            P = lambda xx, yy, zz: tr(M, (xx, yy, zz))
            ca = mb("s%02d_props_near" % sec, "props")
            box(ca, M, x + 1.35, x + 6.65, -1.9, -0.5, gh - 1.25, gh - 1.2, "canvas_green")
            box(ca, M, x + 1.35, x + 6.65, -1.95, -1.9, gh - 1.55, gh - 1.2, "canvas_green")
            for xx in (x + 1.5, x + 6.45):
                box(ca, M, xx - 0.02, xx + 0.02, -1.9, -0.5, gh - 1.24, gh - 1.2, "iron_black")
        elif roll < 0.55:
            # a side door in the bay: frame, panel, a lit fanlight
            box(pr, M, x + 5.2, x + 6.3, -0.2, -0.08, 0.0, 2.3, "wood_dark")
            box(pr, M, x + 5.1, x + 6.4, -0.26, -0.08, 2.3, 2.42, "steel_dark")
        x += 7.0
    f.c = (1.0, 1.0, 0.0, 1.0)


def _quoins(f, M, x_edges, z0, z1, stone):
    """Long and short stone blocks up a corner, 0.06 m proud."""
    f.c = stone
    for xe, sgn in x_edges:
        z = z0
        k = 0
        while z + 0.3 < z1:
            ln = 0.5 if k % 2 == 0 else 0.28
            xa, xb = (xe, xe + ln) if sgn > 0 else (xe - ln, xe)
            wall_box(f, M, xa, xb, -0.06, 0.0, z + 0.02, z + 0.3, uv2=(0.0, 0.0), sides=("front", "left", "right"),
                     top=True)
            z += 0.32
            k += 1


def _windows(pat, seed, w, storeys, gf, st, H):
    """(centre x, width, bottom z, height, storey) of every window the shader draws."""
    sw, ww, wh, st_, gf_ = PATTERN[pat]
    sill = max(0.25, (st - wh) * 0.42)
    out = []
    for c in range(int(w / sw)):
        for k in range(storeys):
            off, ww_, shown = window_layout(pat, seed, c, k)
            z0 = gf + k * st + sill
            if z0 + wh > H - 0.4:
                break
            if shown:
                out.append(((c + 0.5) * sw + off, ww_, z0, wh, k))
    return out


def front_terrace(sec, M, w, H, style, tint, storeys, seed):
    """Cooper Lane's terraces: a first floor oriel on the wider houses,
    stone quoins at the party walls and iron balconettes under some upper
    windows."""
    kind, pat, gh, sh, sp = STYLES[style]
    sw, ww, wh, st, gf = PATTERN[pat]
    r = random.Random(int(seed * 1000) + 811)
    f = mb("s%02d_facade_near" % sec, "facade")
    f.has_uv2 = True
    pr = mb("s%02d_props_near" % sec, "props")
    stone = col(10, 0.75)
    _quoins(f, M, [(0.0, 1), (w, -1)], gf, H - 0.2, stone)
    if w >= 6.0 and storeys >= 2 and r.random() < 0.7:
        # an oriel: a timber and stucco box on corbels, glazed on three sides
        xc = w / 2
        z0, z1 = gf + 0.35, gf + st - 0.25
        f.c = col(r.choice([9, 8, 21]), 0.75)
        wall_box(f, M, xc - 1.45, xc + 1.45, -0.7, 0.0, z0 - 0.3, z0, uv2=(0.0, 0.0), sides=("front", "left", "right"),
                 top=True, bottom=True)
        wall_box(f, M, xc - 1.45, xc + 1.45, -0.7, 0.0, z1, z1 + 0.25, uv2=(0.0, 0.0), sides=("front", "left", "right"),
                 top=True, bottom=True)
        for xa in (xc - 1.45, xc - 0.07, xc + 1.31):
            wall_box(f, M, xa, xa + 0.14, -0.7, -0.56, z0, z1, uv2=(0.0, 0.0), sides=("front", "left", "right"))
        window_face(f, M, xc - 1.31, xc - 0.07, -0.66, z0 + 0.05, z1 - 0.05, pat, pat + 0.6, seed, c=0)
        window_face(f, M, xc + 0.07, xc + 1.31, -0.66, z0 + 0.05, z1 - 0.05, pat, pat + 0.6, seed, c=1)
        f.c = (1.0, 1.0, 0.0, 1.0)
    for xc, ww_, z0, wh_, k in _windows(pat, seed, w, storeys, gf, st, H):
        if k >= 1 and r.random() < 0.22:
            box(pr, M, xc - ww_ / 2 - 0.05, xc + ww_ / 2 + 0.05, -0.35, 0.0, z0 - 0.06, z0, "iron_black")
            for x in (xc - ww_ / 2 - 0.05, xc + ww_ / 2 + 0.02):
                box(pr, M, x, x + 0.03, -0.35, -0.32, z0, z0 + 0.75, "iron_black")
            box(pr, M, xc - ww_ / 2 - 0.05, xc + ww_ / 2 + 0.05, -0.36, -0.32, z0 + 0.72, z0 + 0.77, "iron_black")
            box(pr, M, xc - ww_ / 2, xc + ww_ / 2, -0.35, -0.33, z0 + 0.12, z0 + 0.6, "iron_black", faces="all")
    f.c = (1.0, 1.0, 0.0, 1.0)


def front_stucco(sec, M, w, H, style, tint, storeys, seed):
    """Weaver link: a rusticated ground floor (banded stucco), raised
    architraves round the windows, quoins and console brackets under the
    cornice."""
    kind, pat, gh, sh, sp = STYLES[style]
    sw, ww, wh, st, gf = PATTERN[pat]
    f = mb("s%02d_facade_near" % sec, "facade")
    f.has_uv2 = True
    band = col(tint, kind, ao=0.95)
    f.c = band
    z = gf - 1.2
    while z < gf - 0.1:
        wall_box(f, M, 0.0, w, -0.07, 0.0, z, z + 0.36, uv2=(0.0, 0.0), sides=("front",), top=True, bottom=True)
        z += 0.42
    _quoins(f, M, [(0.0, 1), (w, -1)], gf, H - 0.3, col(10, 0.75))
    f.c = col(21 if tint not in (8, 21) else 10, 0.75)
    for xc, ww_, z0, wh_, k in _windows(pat, seed, w, storeys, gf, st, H):
        for xa, xb in ((xc - ww_ / 2 - 0.16, xc - ww_ / 2), (xc + ww_ / 2, xc + ww_ / 2 + 0.16)):
            wall_box(f, M, xa, xb, -0.09, 0.0, z0, z0 + wh_ + 0.16, uv2=(0.0, 0.0), sides=("front", "left", "right"))
        if k == 0:
            # a pediment over the first floor windows
            P = lambda x, y, zz: tr(M, (x, y, zz))
            zt = z0 + wh_ + 0.3
            f.poly([P(xc - ww_ / 2 - 0.3, -0.12, zt), P(xc + ww_ / 2 + 0.3, -0.12, zt), P(xc, -0.12, zt + 0.42)],
                   [(0, 0), (1, 0), (0.5, 0.4)], False, [(0.0, 0.0)] * 3)
            wall_box(f, M, xc - ww_ / 2 - 0.3, xc + ww_ / 2 + 0.3, -0.12, 0.0, zt - 0.12, zt, uv2=(0.0, 0.0),
                     sides=("front", "left", "right"), bottom=True)
    x = 0.6
    while x < w - 0.4:
        wall_box(f, M, x - 0.1, x + 0.1, -0.32, 0.0, H - 0.6, H - 0.1, uv2=(0.0, 0.0), sides=("front", "left", "right"),
                 bottom=True)
        x += 1.2
    f.c = (1.0, 1.0, 0.0, 1.0)


def front_civic(sec, M, w, H, style, tint, storeys, seed):
    """Market Row: giant sandstone pilasters with capitals, a rusticated
    base, a modillion cornice with a balustraded parapet, and striped market
    awnings over the shops."""
    kind, pat, gh, sh, sp = STYLES[style]
    sw, ww, wh, st, gf = PATTERN[pat]
    r = random.Random(int(seed * 1000) + 977)
    f = mb("s%02d_facade_near" % sec, "facade")
    f.has_uv2 = True
    pr = mb("s%02d_props_near" % sec, "props")
    stone = col(tint, kind)
    dark = col(tint, kind, ao=0.8)
    f.c = dark
    z = 0.2
    while z < gf - 0.3:
        wall_box(f, M, 0.0, w, -0.1, 0.0, z, z + 0.5, uv2=(0.0, 0.0), sides=("front",), top=True, bottom=True)
        z += 0.58
    n = int(w / sw)
    for c in range(0, n + 1, 2):
        x = min(c * sw, w)
        f.c = stone
        wall_box(f, M, max(0.0, x - 0.35), min(w, x + 0.35), -0.28, 0.0, gf, H - 0.7, uv2=(0.0, 0.0),
                 sides=("front", "left", "right"))
        f.c = col(10, 0.75)
        wall_box(f, M, max(0.0, x - 0.48), min(w, x + 0.48), -0.4, 0.0, H - 0.7, H - 0.45, uv2=(0.0, 0.0),
                 sides=("front", "left", "right"), top=True, bottom=True)
    f.c = col(10, 0.75)
    x = 0.35
    while x < w - 0.2:
        wall_box(f, M, x - 0.08, x + 0.08, -0.38, 0.0, H - 0.2, H - 0.05, uv2=(0.0, 0.0), sides=("front", "left", "right"),
                 bottom=True)
        x += 0.6
    # balustrade on the parapet line
    wall_box(f, M, 0.0, w, -0.2, 0.05, H + 0.95, H + 1.07, uv2=(0.0, 0.0), sides=("front",), top=True)
    x = 0.2
    while x < w - 0.1:
        wall_box(f, M, x - 0.05, x + 0.05, -0.16, -0.06, H + 0.35, H + 0.95, uv2=(0.0, 0.0), sides=("front", "left", "right"))
        x += 0.32
    # market awnings, one per shop bay, sloping out over the pavement
    P = lambda xx, yy, zz: tr(M, (xx, yy, zz))
    x = 0.4
    while x + 3.2 < w:
        sw_ = r.choice(["canvas_stripe", "canvas_red", "canvas_ochre", "canvas_green", "canvas_cream"])
        b = mb("s%02d_props_near" % sec, "props")
        uv = kit.puv(sw_)
        z_top = gf - 0.55
        b.poly([P(x, 0.0, z_top), P(x + 3.0, 0.0, z_top), P(x + 3.0, -1.8, z_top - 0.75), P(x, -1.8, z_top - 0.75)],
               [uv] * 4, False)
        b.poly([P(x, -1.8, z_top - 0.75), P(x + 3.0, -1.8, z_top - 0.75), P(x + 3.0, 0.0, z_top), P(x, 0.0, z_top)],
               [uv] * 4, False)
        box(pr, M, x, x + 3.0, -1.82, -1.78, z_top - 1.05, z_top - 0.75, sw_)
        x += 3.4
    f.c = (1.0, 1.0, 0.0, 1.0)


def front_harbour(sec, M, w, H, style, tint, storeys, seed):
    """Lock Bridge warehouses: a stack of timber loading doors in white
    painted frames with a hoist beam, chain and pulley over them, iron tie
    plates at each floor, and a timber canopy over the ground floor."""
    kind, pat, gh, sh, sp = STYLES[style]
    sw, ww, wh, st, gf = PATTERN[pat]
    r = random.Random(int(seed * 1000) + 353)
    pr = mb("s%02d_props_near" % sec, "props")
    n = int(w / sw)
    stacks = [c for c in range(1, n - 1) if c % 4 == 2] or ([n // 2] if n >= 2 else [])
    for c in stacks:
        xc = (c + 0.5) * sw
        for k in range(storeys):
            z0 = gf + k * st + 0.1
            if z0 + 2.2 > H - 0.3:
                break
            box(pr, M, xc - 0.95, xc + 0.95, -0.14, 0.0, z0 - 0.08, z0 + 2.3, "white_paint")
            box(pr, M, xc - 0.85, xc - 0.02, -0.2, -0.12, z0, z0 + 2.2, r.choice(["wood_dark", "iron_green", "wood"]))
            box(pr, M, xc + 0.02, xc + 0.85, -0.2, -0.12, z0, z0 + 2.2, r.choice(["wood_dark", "iron_green", "wood"]))
        box(pr, M, xc - 0.12, xc + 0.12, -1.5, 0.0, H - 0.6, H - 0.35, "wood_dark")
        kit.cyl(pr, M, xc, -1.35, H - 0.9, H - 0.6, 0.12, 0.12, "steel_dark", 8)
        box(pr, M, xc - 0.02, xc + 0.02, -1.37, -1.33, gf + 1.0, H - 0.9, "iron_black")
    for k in range(1, storeys + 1):
        z = gf + k * st - 0.2
        if z > H - 0.5:
            break
        x = 1.5
        while x < w - 1.0:
            kit.cyl(pr, M, x, -0.04, z - 0.12, z + 0.12, 0.12, 0.12, "iron_black", 6)
            x += 6.0
    box(pr, M, 0.2, w - 0.2, -1.6, 0.0, gf - 0.45, gf - 0.3, "wood_dark")
    x = 1.0
    while x < w - 0.5:
        box(pr, M, x - 0.04, x + 0.04, -1.5, -0.05, gf - 0.85, gf - 0.45, "iron_black")
        x += 3.0


def front_seafront(sec, M, w, H, style, tint, storeys, seed):
    """Waterfront: a continuous first floor balcony with an iron railing,
    and a glazed veranda canopy on slim iron columns over the pavement."""
    kind, pat, gh, sh, sp = STYLES[style]
    sw, ww, wh, st, gf = PATTERN[pat]
    pr = mb("s%02d_props_near" % sec, "props")
    zb = gf + 0.25
    box(pr, M, 0.1, w - 0.1, -0.9, 0.0, zb - 0.15, zb, "concrete")
    box(pr, M, 0.1, w - 0.1, -0.92, -0.86, zb + 0.95, zb + 1.02, "iron_black")
    box(pr, M, 0.1, w - 0.1, -0.9, -0.88, zb + 0.08, zb + 0.14, "iron_black")
    x = 0.15
    while x < w - 0.1:
        box(pr, M, x, x + 0.025, -0.9, -0.875, zb, zb + 0.96, "iron_black")
        x += 0.22
    box(pr, M, 0.0, w, -2.6, 0.0, gf - 0.5, gf - 0.38, "canvas_navy" if int(seed) % 2 else "canvas_cream")
    box(pr, M, 0.0, w, -2.65, -2.55, gf - 0.75, gf - 0.38, "white_paint")
    x = 1.2
    while x < w - 0.3:
        kit.cyl(pr, M, x, -2.45, 0.0, gf - 0.5, 0.06, 0.06, "iron_black", 8, caps=False)
        x += 3.0


FRONT_FN = {"foundry": deep_front, "terrace": front_terrace, "stucco": front_stucco, "civic": front_civic,
            "harbour": front_harbour, "seafront": front_seafront}


def roofline(sec, M, w, d, H, style, tint, lit_code, seed, storeys, simple_far=False):
    """Breaks the box tops: a mansard with dormers, a stepped Dutch gable, a
    set back attic storey (one or two steps on offices), north light saw
    teeth on works. Its own random stream from the seed, so the rest of the
    city (and the shortcuts' clearances) stays exactly where it was. The
    massing goes to both variants (a few polygons in the sector's facade
    mesh, no extra draw call); dormers and copings only on desktop.
    Returns the kind of top it made."""
    r = random.Random(int(seed) * 7919 + 101)
    kind, pat, gh, sh, sp = STYLES[style]
    f = mb("s%02d_facade" % sec, "facade")
    f.has_uv2 = True
    P = lambda x, y, z: tr(M, (x, y, z))
    roll = r.random()
    old = style in ("brick", "plaster", "stucco", "civic")
    top = "none"
    if old and storeys >= 2 and roll < 0.3 and d >= 8.0:
        top = "mansard"
    elif old and w <= 12.5 and roll < 0.5 and B.HI:
        top = "gable"
    elif style in ("office", "office_c", "glass", "panel", "civic") and storeys >= 4 and roll < 0.75:
        top = "setback"
    elif old and storeys >= 3 and roll < 0.62:
        top = "setback"
    elif style in ("industrial", "warehouse") and roll < 0.45 and w >= 12.0:
        top = "saw"
    elif style == "slab" and roll < 0.5:
        top = "setback"
    if top == "mansard":
        mh, inset = min(3.2, sh), 1.3
        f.c = col(14 if r.random() < 0.7 else 16, 0.7)
        a = [P(0, 0, H), P(w, 0, H), P(w, d, H), P(0, d, H)]
        b = [P(inset * 0.6, inset, H + mh), P(w - inset * 0.6, inset, H + mh), P(w - inset * 0.6, d - inset, H + mh),
             P(inset * 0.6, d - inset, H + mh)]
        for k in range(4):
            k2 = (k + 1) % 4
            f.poly([a[k], a[k2], b[k2], b[k]], [(0, 0), (w, 0), (w, mh), (0, mh)], False, [(0.0, seed)] * 4)
        f.poly(b, [(0, 0), (w, 0), (w, d), (0, d)], False, [(0.0, seed)] * 4)
        if B.HI:
            # dormers over the window bays of the front slope
            psw = PATTERN[pat][0]
            n = int(w / psw)
            for c in range(n):
                if c % 2 == 1 and psw < 2.5:
                    continue
                xc = (c + 0.5) * psw
                if xc < 1.4 or xc > w - 1.4:
                    continue
                dw = 1.25
                y0, z0, z1 = 0.35, H + 0.35, H + 2.55
                f.c = col(tint, kind)
                window_face(f, M, xc - dw / 2, xc + dw / 2, y0, z0, z1, 1, lit_code, seed)
                f.c = col(14, 0.6)
                for sx in (xc - dw / 2, xc + dw / 2):
                    tri = [P(sx, y0, z0), P(sx, 1.15, z1), P(sx, y0, z1)]
                    if sx < xc:
                        tri = tri[::-1]
                    f.poly(tri, [(0, 0), (1, 0), (0, 1)], False, [(0.0, seed)] * 3)
                f.poly([P(xc - dw / 2 - 0.1, y0 - 0.1, z1), P(xc + dw / 2 + 0.1, y0 - 0.1, z1),
                        P(xc + dw / 2 + 0.1, y0 + 1.1, z1 + 0.35), P(xc - dw / 2 - 0.1, y0 + 1.1, z1 + 0.35)],
                       [(0, 0), (1, 0), (1, 1), (0, 1)], False, [(0.0, seed)] * 4)
    elif top == "gable":
        # a stepped Dutch gable on the street face, with a round attic light
        f.c = col(tint, kind)
        steps = 3 if w > 7 else 2
        sw_ = w / (2 * steps + 1)
        for k in range(steps):
            x0, x1 = k * sw_, w - k * sw_
            wall_box(f, M, x0, x1, 0.0, 0.45, H + k * 1.1, H + (k + 1) * 1.1, uv2=(0.0, seed), top=True,
                     sides=("front", "back", "left", "right"))
            if B.HI:
                f.c = col(10, 0.75)
                wall_box(f, M, x0 - 0.08, x0 + 0.5, -0.06, 0.5, H + (k + 1) * 1.1, H + (k + 1) * 1.1 + 0.12,
                         uv2=(0.0, seed), top=True, sides=("front", "left", "right"))
                wall_box(f, M, x1 - 0.5, x1 + 0.08, -0.06, 0.5, H + (k + 1) * 1.1, H + (k + 1) * 1.1 + 0.12,
                         uv2=(0.0, seed), top=True, sides=("front", "left", "right"))
                f.c = col(tint, kind)
        x0, x1 = steps * sw_, w - steps * sw_
        wall_box(f, M, x0, x1, 0.0, 0.45, H + steps * 1.1, H + steps * 1.1 + 0.9, uv2=(0.0, seed), top=True)
        if B.HI and steps >= 2:
            f.c = col(tint, kind)
            window_face(f, M, w / 2 - 0.55, w / 2 + 0.55, -0.02, H + 1.0, H + 2.75, 1, lit_code, seed)
    elif top == "setback":
        n_steps = 2 if (storeys >= 9 and r.random() < 0.6) else 1
        x0, x1, y0, y1 = 0.0, w, 0.0, d
        z = H
        for k in range(n_steps):
            ins = r.choice([1.5, 2.5, 3.0])
            x0, x1 = x0 + ins * 0.6, x1 - ins * 0.6
            y0, y1 = y0 + ins, y1 - ins * 0.5
            if x1 - x0 < 5.0 or y1 - y0 < 4.0:
                break
            ns = 1 if k == 0 and storeys < 9 else r.choice([1, 2])
            f.c = col(tint, kind)
            # u continues the facade's own grid so the rhythm carries up
            wall_box(f, M, x0, x1, y0, y1, z, z + ns * sh, uv2=(lit_code, seed), top=True, u_off=x0)
            if B.HI:
                f.c = col(tint, kind)
                wall_box(f, M, x0 - 0.05, x1 + 0.05, y0 - 0.05, y1 + 0.05, z + ns * sh, z + ns * sh + 0.8,
                         uv2=(0.0, seed), top=False)
            z += ns * sh
    elif top == "saw":
        # north light saw teeth across the roof: slope + glazed face
        tooth = 6.0
        n = int(w / tooth)
        for k in range(n):
            xa, xb = k * tooth + 0.3, (k + 1) * tooth - 0.3
            f.c = col(16, 0.7)
            f.poly([P(xa, 0.3, H + 0.6), P(xb, 0.3, H + 2.8), P(xb, d - 0.3, H + 2.8), P(xa, d - 0.3, H + 0.6)],
                   [(0, 0), (6, 0), (6, d), (0, d)], False, [(0.0, seed)] * 4)
            f.c = col(13, 0.55)
            f.poly([P(xb, 0.3, H + 0.6), P(xb, d - 0.3, H + 0.6), P(xb, d - 0.3, H + 2.8), P(xb, 0.3, H + 2.8)],
                   [(0, 0.6), (d, 0.6), (d, 2.8), (0, 2.8)], False, [(0.0, seed)] * 4)
            f.c = col(16, 0.7)
            for yy in (0.3, d - 0.3):
                tri = [P(xa, yy, H + 0.6), P(xb, yy, H + 0.6), P(xb, yy, H + 2.8)]
                if yy > 1.0:
                    tri = tri[::-1]
                f.poly(tri, [(0, 0), (6, 0), (6, 2.2)], False, [(0.0, seed)] * 3)
    f.c = (1.0, 1.0, 0.0, 1.0)
    f.u2 = (0.0, 0.0)
    return top


def sign_face(b, M, x0, x1, z0, z1, y, rect, glow=0.0):
    """A sign face in the local xz plane at y looking to -y, its atlas rect
    (pixels, origin top left) mapped without stretching."""
    S_ = float(palette.SIGN_ATLAS)
    u0, v0, u1, v1 = rect[0] / S_, rect[1] / S_, rect[2] / S_, rect[3] / S_
    p = [tr(M, (x0, y, z0)), tr(M, (x1, y, z0)), tr(M, (x1, y, z1)), tr(M, (x0, y, z1))]
    b.poly(p, [(u0, 1 - v1), (u1, 1 - v1), (u1, 1 - v0), (u0, 1 - v0)], False, None, [(glow, 1.0, 0.0, 1.0)] * 4)


def fit_sign(x0, x1, zc, max_h, rect):
    """Centred sign box keeping the rect's aspect."""
    aspect = (rect[2] - rect[0]) / (rect[3] - rect[1])
    w = x1 - x0
    h = min(max_h, w / aspect)
    w2 = h * aspect
    xc = (x0 + x1) / 2
    return xc - w2 / 2, xc + w2 / 2, zc - h / 2, zc + h / 2


def shopfronts(sec, M, w, gh, tint, rnd, brands, near):
    """Ground floor units: pilasters, stallriser, lit display or a closed
    shutter, a fascia board with the shop's name, awnings on some."""
    f = mb("s%02d_facade" % sec, "facade")
    sg = mb("s%02d_signs" % sec, "signs")
    pr = mb("s%02d_props_near" % sec, "props") if near else mb("s%02d_props" % sec, "props")
    trim = rnd.choice([20, 21, 19, 13, 2])
    x = 0.0
    while x < w - 3.5:
        uw = min(w - x, rnd.choice([4.0, 5.0, 6.0, 6.0]))
        if w - (x + uw) < 3.5:
            uw = w - x
        a, c = x + 0.25, x + uw - 0.25
        f.c = col(trim, 0.75)
        # pilasters, stallriser, fascia board (phones: flat fronts only)
        if B.HI:
            wall_box(f, M, x, x + 0.3, -0.16, 0.0, -0.2, gh - 0.4, uv2=(0.0, 0.0), sides=("front", "left", "right"))
            wall_box(f, M, a, c, -0.1, 0.0, -0.2, 0.45, uv2=(0.0, 0.0), sides=("front",), top=True)
            wall_box(f, M, a, c, -0.22, 0.0, gh - 1.25, gh - 0.45, uv2=(0.0, 0.0), sides=("front", "left", "right"),
                     top=True, bottom=True)
        else:
            wall_box(f, M, a, c, -0.22, 0.0, gh - 1.25, gh - 0.45, uv2=(0.0, 0.0), sides=("front",), top=False)
        closed = rnd.random() < 0.18
        if closed:
            f.c = col(rnd.choice([11, 16, 12]), 0.95)
        else:
            f.c = col(tint, 0.85)
        quad_m(f, tr(M, (a + 0.1, -0.04, 0.45)), tr(M, (c - 0.1, -0.04, 0.45)), tr(M, (c - 0.1, -0.04, gh - 1.25)),
               tr(M, (a + 0.1, -0.04, gh - 1.25)), a, 0.45, c, gh - 1.25, uv2=(0.0, rnd.random() * 100))
        # the sign
        k = brands.pop(0) if brands else rnd.choice(SHOP_BRANDS)
        if brands is not None:
            brands.append(k)
        rect = palette.sign_rect(k)
        x0, x1, z0, z1 = fit_sign(a + 0.15, c - 0.15, gh - 0.85, 0.62, rect)
        sign_face(sg, M, x0, x1, z0, z1, -0.225, rect, glow=0.0 if closed else rnd.choice([0.0, 0.5, 1.0]))
        if not closed:
            p = tr(M, ((a + c) / 2, -2.0, 0.0))
            LIGHTS.append((p.x, p.y, p.z + 2.6, 1.0, 0.78, 0.5, 0.09 * uw, 9.0))
        if near and not closed and rnd.random() < 0.45:
            awning(pr, M, a, c, gh - 1.3, rnd)
        if not closed and rnd.random() < 0.22:
            # a projecting neon blade sign at first floor, both faces
            rect = palette.tile_rect(palette.TILE_INDEX["OPEN"], 1.0)
            Mb = kit.frame(tr(M, (a + 0.35, 0.0, 0.0)), (M[0][1] * -1.0, M[1][1] * -1.0))
            sign_face(sg, Mb, 0.1, 0.9, gh + 0.4, gh + 1.2, -0.02, rect, glow=1.0)
            Mb2 = kit.frame(tr(M, (a + 0.35, 0.0, 0.0)), (M[0][1], M[1][1]))
            sign_face(sg, Mb2, -0.9, -0.1, gh + 0.4, gh + 1.2, -0.02, rect, glow=1.0)
        x += uw
    f.c = col(trim, 0.75)
    if B.HI:
        wall_box(f, M, w - 0.3, w, -0.16, 0.0, -0.2, gh - 0.4, uv2=(0.0, 0.0), sides=("front", "left", "right"))
    f.c = (1.0, 1.0, 0.0, 1.0)


def awning(pr, M, a, c, z, rnd):
    sw = rnd.choice(["canvas_red", "canvas_green", "canvas_navy", "canvas_cream", "canvas_ochre", "canvas_stripe"])
    uv = kit.puv(sw)
    P = lambda x, y, zz: tr(M, (x, y, zz))
    d = 1.5
    pts = [P(a, 0.0, z), P(c, 0.0, z), P(c, -d, z - 0.55), P(a, -d, z - 0.55)]
    pr.poly(pts[::-1], [uv] * 4, False)
    pr.poly(pts, [uv] * 4, False)
    # valance
    q = [P(a, -d, z - 0.8), P(c, -d, z - 0.8), P(c, -d, z - 0.55), P(a, -d, z - 0.55)]
    pr.poly(q, [uv] * 4, False)
    pr.poly(q[::-1], [uv] * 4, False)


def lobby(sec, M, w, gh, tint, rnd):
    f = mb("s%02d_facade" % sec, "facade")
    f.c = col(20, 0.75)
    for x in range(0, int(w) + 1, 6):
        wall_box(f, M, x - 0.3, x + 0.3, -0.5, 0.0, -0.2, gh, uv2=(0.0, 0.0), sides=("front", "left", "right"))
    f.c = col(tint, 0.85)
    quad_m(f, tr(M, (0.3, -0.03, 0.0)), tr(M, (w - 0.3, -0.03, 0.0)), tr(M, (w - 0.3, -0.03, gh - 0.4)),
           tr(M, (0.3, -0.03, gh - 0.4)), 0.3, 0.0, w - 0.3, gh - 0.4, uv2=(8.0, rnd.random() * 100))
    p = tr(M, (w / 2, -3.0, 0.0))
    LIGHTS.append((p.x, p.y, p.z + 3.0, 0.95, 0.92, 0.85, 0.03 * w, 12.0))
    f.c = (1.0, 1.0, 0.0, 1.0)


def arches(sec, M, w, gh, tint, rnd):
    """Viaduct arch workshops: roller doors, some lit."""
    f = mb("s%02d_facade" % sec, "facade")
    x = 0.0
    while x + 7.0 <= w:
        f.c = col(2, 0.05)
        wall_box(f, M, x, x + 1.0, -0.3, 0.0, -0.2, gh, uv2=(0.0, 0.0), sides=("front", "left", "right"))
        lit = rnd.random() < 0.35
        f.c = col(tint, 0.85) if lit else col(rnd.choice([11, 16, 12, 19]), 0.95)
        quad_m(f, tr(M, (x + 1.0, -0.05, 0.0)), tr(M, (x + 7.0, -0.05, 0.0)), tr(M, (x + 7.0, -0.05, gh - 0.6)),
               tr(M, (x + 1.0, -0.05, gh - 0.6)), x + 1, 0.0, x + 7, gh - 0.6, uv2=(0.0, rnd.random() * 100))
        if lit:
            p = tr(M, (x + 4.0, -2.0, 0.0))
            LIGHTS.append((p.x, p.y, p.z + 2.5, 1.0, 0.75, 0.45, 2.5, 9.0))
        x += 7.0
    f.c = (1.0, 1.0, 0.0, 1.0)


# --------------------------------------------------------------------------
# Frontages along the lap
# --------------------------------------------------------------------------
def frontage(s0, s1, side, setback, styles, storeys, tints, lit, rnd, depth=(10.0, 16.0), ground="shops",
             roof="flat", brands=None, gap_every=(40.0, 80.0), widths=None):
    """Buildings shoulder to shoulder along the lap from s0 to s1 on one side
    (+1 left, -1 right), their fronts setback metres behind the barrier.
    A gap (side street) every 40 to 80 m."""
    L = B.L
    total = (s1 - s0) % L
    t = 0.0
    next_gap = rnd.uniform(*gap_every)
    placed = 0
    while True:
        s = (s0 + t) % L
        rem = total - t
        if rem < 6.0:
            break
        style = rnd.choice(styles)
        kind, pat, gh, sh, sp = STYLES[style]
        want = rnd.choice(widths) if widths else rnd.choice([6.0, 8.0, 9.0, 12.0])
        bw = sp * max(2, int(round(min(want, rem) / sp)))
        if bw > rem:
            bw = sp * max(1, int(rem / sp))
        if t >= next_gap:
            t += rnd.uniform(8.0, 12.0)
            next_gap = t + rnd.uniform(*gap_every)
            continue
        i0 = B.I(s)
        i1 = B.I(s + bw)
        if abs(B.LAP.kappa_smooth[i0]) > 1 / 80.0 or abs(B.LAP.kappa_smooth[i1]) > 1 / 80.0:
            t += 2.0
            continue
        off0 = B.LAP.wall_offset(i0, side) + B.WALL_T + setback
        off1 = B.LAP.wall_offset(i1, side) + B.WALL_T + setback
        p0 = B.LAP.point(i0, side * off0, 0.0)
        p1 = B.LAP.point(i1, side * off1, 0.0)
        base = min(B.pave_z(i0, side), B.pave_z(i1, side)) - 0.02
        if side > 0:
            o, fwd = p0, (p1[0] - p0[0], p1[1] - p0[1])
        else:
            o, fwd = p1, (p0[0] - p1[0], p0[1] - p1[1])
        w = math.hypot(*fwd)
        M = kit.frame((o[0], o[1], base), fwd)
        d = rnd.uniform(*depth)
        d = max(sp * 2, sp * int(d / sp))
        ok = False
        for dd in (d, d * 0.7, 6.0):
            if lot_free(M, w, dd):
                d = dd
                ok = True
                break
        if not ok:
            t += 2.0
            continue
        n_st = rnd.randint(*storeys)
        tint = rnd.choice(tints)
        sec = B.sector_of_index(i0)
        building(sec, M, w, d, n_st, style, tint, lit=lit * rnd.uniform(0.6, 1.3), seed=rnd.uniform(0, 500),
                 ground=ground if not callable(ground) else ground(rnd), roof=roof if not callable(roof) else roof(rnd),
                 rnd=rnd, brands=brands, detail=True)
        for tt in range(i0, i0 + int(bw / B.LAP.step) + 1):
            B.FRONT[(tt % B.N, side)] = setback
        placed += 1
        t += bw
    print("frontage %.0f-%.0f side %d: %d buildings" % (s0, s1, side, placed))
    return placed


# --------------------------------------------------------------------------
# The blocks
# --------------------------------------------------------------------------
def blocks(rnd):
    S, span = B.S, B.span
    br = list(range(26))
    rnd.shuffle(br)
    old_tints = [1, 2, 3, 4, 5, 6, 7, 8, 18, 17]
    pitch = lambda r: "pitch" if r.random() < 0.55 else "flat"
    # Block 1: Foundry Row. Left: the Harrow Foundry (one long brick works,
    # 4 storeys, tall windows) with a chimney; right: pit building + stand.
    a = S("T13 Works Corner", 0.9)
    global DEEP_FRONTS
    DEEP_FRONTS = "foundry"
    frontage(a, 265.0, 1, 4.0, ["industrial"], (3, 4), [2, 1], 0.3, rnd, depth=(18.0, 24.0), ground="arches",
             gap_every=(120.0, 160.0), widths=[18.0, 24.0])
    DEEP_FRONTS = ""
    # Block 2: Cooper Lane, terraces both sides, narrow lane
    a, b = span("Cooper Lane")
    DEEP_FRONTS = "terrace"
    for side in (1, -1):
        frontage(a + 4, b - 4, side, 2.5, ["brick", "plaster", "brick", "plaster", "stucco"], (2, 4), old_tints, 0.35, rnd,
                 depth=(9.0, 14.0), roof=pitch, brands=br, gap_every=(45.0, 70.0), widths=[4.0, 6.0, 6.0, 8.0, 10.0])
    DEEP_FRONTS = ""
    # Weaver link (pharmacy corner)
    a, b = span("Weaver link")
    DEEP_FRONTS = "stucco"
    frontage(a - 6, b + 6, -1, 2.5, ["stucco"], (3, 3), [9, 8], 0.35, rnd, depth=(12, 14), brands=[8, 8])
    frontage(a - 6, b + 6, 1, 2.5, ["brick"], (3, 4), [1, 3], 0.35, rnd, depth=(12, 14), brands=br)
    DEEP_FRONTS = ""
    # Block 3: Market Row: civic sandstone on the right; the square on the left
    a, b = span("Market Row")
    DEEP_FRONTS = "civic"
    frontage(a + 2, b + 10, -1, 3.0, ["civic", "civic", "stucco"], (3, 4), [9, 10, 8], 0.4, rnd, depth=(8.0, 12.0),
             brands=[22, 1, 23, 0, 5], gap_every=(70.0, 90.0), widths=[9.0, 12.0, 18.0])
    DEEP_FRONTS = ""
    # Block 4: the glass district: podium with arcade (left), long 6 storey block (right)
    a, b = span("T4 Atrium Chicane")
    a2 = S("Lock approach", 0.6)
    frontage(a, a2, 1, 5.0, ["office", "glass", "panel"], (2, 3), [13, 12, 11], 0.35, rnd, depth=(14.0, 20.0),
             ground="lobby", gap_every=(60.0, 90.0), widths=[18.0, 24.0])
    frontage(a, a2, -1, 4.0, ["office_c", "office"], (4, 5), [11, 13, 10], 0.5, rnd, depth=(8.0, 12.0),
             ground="lobby", gap_every=(200.0, 300.0), widths=[18.0, 24.0])
    # Block 5: Lock Bridge: warehouses either side of the canal
    a, b = span("T7 Lock Kink")
    DEEP_FRONTS = "harbour"
    for side in (1, -1):
        frontage(a, b, side, 3.0, ["warehouse"], (3, 4), [1, 2, 3], 0.3, rnd, depth=(9.0, 14.0), ground="arches",
                 gap_every=(400, 500), widths=[18.0, 24.0])
    DEEP_FRONTS = ""
    # Block 6: Meridian Avenue: offices and hotels 8 to 12 storeys on the left
    a, b = span("Meridian Avenue")
    frontage(S("T7 Lock Kink exit", 0.4), b - 6, 1, 6.0, ["office", "office_c", "glass", "civic", "panel"], (7, 11),
             [10, 11, 13, 9, 12], 0.35, rnd, depth=(16.0, 22.0), ground="lobby", gap_every=(70.0, 110.0), widths=[18.0, 24.0])
    # Block 8: Waterfront: harbour front buildings (right, where the strip allows)
    a, b = span("Waterfront")
    DEEP_FRONTS = "seafront"
    frontage(S("Waterfront", 0.55), b - 8, -1, 3.0, ["stucco", "brick", "plaster"], (3, 4), [8, 18, 17, 1, 4], 0.4, rnd,
             depth=(6.0, 9.0), brands=[6, 21, 7, 1], gap_every=(60.0, 90.0), widths=[9.0, 12.0, 18.0])
    DEEP_FRONTS = ""
    # Block 9: Harbour Park: backs of the old quarter on the right
    a, b = span("Harbour Park")
    frontage(a + 6, S("Harbour Park", 0.32), -1, 3.0, ["brick", "industrial"], (2, 4), [1, 2, 17], 0.25, rnd,
             depth=(10.0, 14.0), ground="arches", gap_every=(50.0, 70.0))
    # Block 10: Park Esses: 1960s apartment slabs on the right
    a = S("T10 Park Esses", 0.0)
    b = S("Park exit", 1.0)
    frontage(a, b, -1, 5.0, ["slab"], (7, 8), [11, 13, 17], 0.6, rnd, depth=(12.0, 14.0), gap_every=(60.0, 80.0),
             widths=[30.0, 36.0], brands=[11, 25, 17, 15])
    # Block 11: Yard run: viaduct arches and the Works Square buildings (right)
    a, b = span("Yard run")
    frontage(a + 6, B.LAP.tunnel[0] - 4, 1, 3.0, ["industrial", "warehouse"], (1, 2), [1, 2, 3, 11], 0.15, rnd,
             depth=(10.0, 16.0), ground="arches", gap_every=(80, 100))
    frontage(a + 6, b - 4, -1, 6.0, ["industrial"], (1, 2), [11, 16, 12], 0.1, rnd, depth=(16.0, 24.0),
             ground="arches", gap_every=(60, 90), widths=[21.0, 28.0])


def fill(rnd):
    """Blocks behind the frontages: a street grid of 34 m cells with 26 m
    buildings, so side streets run away from the lap."""
    zones = [
        # (x0, x1, y0, y1, styles, storeys, tints, lit)
        (-330, -10, -260, 900, ["brick", "plaster", "stucco", "industrial"], (2, 6), [1, 2, 3, 8, 17, 18], 0.35),
        (20, 360, 0, 440, ["brick", "plaster", "stucco"], (2, 5), [1, 2, 3, 4, 5, 6, 7, 8, 18], 0.35),
        (-10, 300, 455, 900, ["brick", "plaster", "stucco", "civic"], (3, 6), [1, 2, 4, 6, 8, 9, 18], 0.35),
        (300, 460, 612, 900, ["civic", "stucco", "office"], (4, 8), [8, 9, 10, 13], 0.4),
        (460, 700, 520, 900, ["glass", "office", "panel"], (8, 20), [11, 12, 13], 0.3),
        (700, 1100, 540, 900, ["office", "office_c", "glass", "civic"], (8, 16), [9, 10, 11, 13], 0.3),
        (330, 470, -40, 210, ["slab"], (6, 9), [11, 13, 17], 0.6),
        (-120, 430, -260, -48, ["industrial", "warehouse"], (1, 2), [11, 16, 12, 1], 0.08),
    ]
    count = 0
    for (x0, x1, y0, y1, styles, storeys, tints, lit) in zones:
        y = y0
        while y < y1:
            x = x0
            while x < x1:
                cx, cy = x + 17, y + 17
                big = styles[0] in ("glass", "office")
                w = rnd.choice([18.0, 24.0, 26.0])
                d = rnd.choice([18.0, 24.0, 26.0])
                yaw = 0.0
                M = kit.frame((x + 4, y + 4, 0.0), (1.0, 0.0))
                if lot_free(M, w, d, margin=6.0) and not _in(PARK_QUAY, cx, cy):
                    gz = min(B.ground_h(x + 4, y + 4), B.ground_h(x + 4 + w, y + 4 + d), B.ground_h(cx, cy))
                    M = kit.frame((x + 4, y + 4, gz), (1.0, 0.0))
                    st = rnd.choice(styles)
                    n = rnd.randint(*storeys)
                    dist = min(abs(B.road_clear(cx, cy)), 400.0)
                    sec = B.sector_at(cx, cy)
                    ground = "none"
                    if st in ("brick", "plaster", "stucco") and dist < 60 and rnd.random() < 0.5:
                        ground = "shops"
                    roof = "pitch" if st in ("brick", "plaster") and rnd.random() < 0.5 else "flat"
                    building(sec, M, w, d, n, st, rnd.choice(tints), lit=lit * rnd.uniform(0.5, 1.3),
                             seed=rnd.uniform(0, 500), ground=ground, roof=roof,
                             rnd=rnd, brands=None, cornice=False, near=True,
                             simple=(not B.HI and dist > 40.0 and ground == "none" and roof == "flat"))
                    count += 1
                x += 34.0
            y += 34.0
    return count


def towers(rnd):
    """The glass district's four towers (14 to 22 storeys): the tall glass
    tower wears a lit crown and a mast, the office tower at the square's
    corner is the Lowtide hotel with a neon top, the others step back."""
    spots = [(520.0, 560.0, 22, "glass", 13), (580.0, 575.0, 16, "panel", 12), (610.0, 548.0, 18, "glass", 11),
             (470.0, 590.0, 14, "office", 13)]
    for k, (x, y, n, st, tint) in enumerate(spots):
        z = B.ground_h(x, y)
        M = kit.frame((x, y, z), (1.0, 0.0))
        sec = B.sector_at(x, y)
        seed = rnd.uniform(0, 500)
        H = building(sec, M, 24.0, 24.0, n, st, tint, lit=0.35, seed=seed, ground="lobby", rnd=rnd,
                     outline=(k in (1, 2)))
        if k == 0:
            glass_crown(sec, M, H, seed)
        elif k == 3:
            hotel_crown(sec, M, H, seed)


def glass_crown(sec, M, H, seed):
    """A two storey glass lantern set back on the tower, a ring of cool light
    round its top, vertical light fins and a mast with warning lights."""
    f = mb("s%02d_facade" % sec, "facade")
    f.has_uv2 = True
    pr = mb("s%02d_props" % sec, "props")
    f.c = col(13, 0.55)
    wall_box(f, M, 3.0, 21.0, 3.0, 21.0, H, H + 7.2, uv2=(5.0 + 0.85, math.floor(seed) + 0.37), top=True, u_off=3.0)
    # light ring at the tower's parapet and at the lantern's top
    for (a, b_, z0) in ((-0.1, 24.1, H + 0.55), (2.9, 21.1, H + 7.0))[:2 if B.HI else 1]:
        box(pr, M, a, b_, a, a + 0.15, z0, z0 + 0.35, "lamp_cool")
        box(pr, M, a, b_, b_ - 0.15, b_, z0, z0 + 0.35, "lamp_cool")
        box(pr, M, a, a + 0.15, a, b_, z0, z0 + 0.35, "lamp_cool")
        box(pr, M, b_ - 0.15, b_, a, b_, z0, z0 + 0.35, "lamp_cool")
    if B.HI:
        # light fins up the lantern's corners and faces
        for t in (3.0, 7.5, 12.0, 16.5, 21.0):
            for (x0, y0) in ((t, 2.85), (t, 21.0), (2.85, t), (21.0, t)):
                box(pr, M, x0 - 0.07, x0 + 0.07, y0, y0 + 0.15, H + 7.2, H + 10.5, "lamp_cool")
    box(pr, M, 11.7, 12.3, 11.7, 12.3, H + 7.2, H + 22.0, "steel")
    box(pr, M, 11.5, 12.5, 11.5, 12.5, H + 21.8, H + 22.6, "nav_red")
    box(pr, M, 11.75, 12.25, 11.75, 12.25, H + 14.0, H + 14.5, "nav_red")
    for (x, y) in ((0.3, 0.3), (23.4, 0.3), (23.4, 23.4), (0.3, 23.4)):
        box(pr, M, x, x + 0.4, y, y + 0.4, H + 0.9, H + 1.3, "nav_red")
    p = tr(M, (12.0, -6.0, H))
    LIGHTS.append((p.x, p.y, p.z, 0.8, 0.88, 1.0, 0.6, 30.0))
    LANDMARKS["glass_crown"] = tuple(tr(M, (12.0, 12.0, H + 8.0)))


def hotel_crown(sec, M, H, seed):
    """The Lowtide hotel: a stepped top with its name lit on two faces and
    pink and gold neon tracing every edge."""
    f = mb("s%02d_facade" % sec, "facade")
    f.has_uv2 = True
    pr = mb("s%02d_props" % sec, "props")
    sg = mb("s%02d_signs" % sec, "signs")
    s0 = math.floor(seed) + 0.37
    f.c = col(13, 0.45)
    wall_box(f, M, 2.0, 22.0, 2.0, 22.0, H, H + 3.6, uv2=(4.0 + 0.7, s0), top=True, u_off=2.0)
    wall_box(f, M, 5.0, 19.0, 5.0, 19.0, H + 3.6, H + 7.2, uv2=(4.0 + 0.7, s0), top=True, u_off=5.0)
    tubes = (("screen_pink", -0.05, 24.05, H + 0.95), ("neon_yellow", 1.95, 22.05, H + 3.6),
             ("screen_pink", 4.95, 19.05, H + 7.2))
    for (sw, a, b_, z0) in tubes:
        box(pr, M, a, b_, a - 0.1, a, z0, z0 + 0.18, sw)
        box(pr, M, a, b_, b_, b_ + 0.1, z0, z0 + 0.18, sw)
        box(pr, M, a - 0.1, a, a, b_, z0, z0 + 0.18, sw)
        box(pr, M, b_, b_ + 0.1, a, b_, z0, z0 + 0.18, sw)
        if B.HI:
            for (x, y) in ((a, a), (b_, a), (b_, b_), (a, b_)):
                box(pr, M, x - 0.09, x + 0.09, y - 0.09, y + 0.09, z0 - 3.4, z0, sw)
    # the name on a steel frame above the top step, both faces to the streets
    rect = palette.tile_rect(palette.TILE_INDEX["LOWTIDE"], 4.0)
    Mn = kit.frame(tr(M, (24.0, 24.0, 0.0)), (-M[0][0], -M[1][0]))
    for Mf in (M, Mn):
        x0, x1, z0, z1 = fit_sign(5.5, 18.5, H + 9.6, 3.2, rect)
        sign_face(sg, Mf, x0, x1, z0, z1, 4.9, rect, glow=1.0)
        box(pr, Mf, x0 - 0.2, x1 + 0.2, 4.92, 5.1, H + 7.2, z0, "steel_dark")
        box(pr, Mf, x0 - 0.2, x1 + 0.2, 4.84, 4.88, z1, z1 + 0.15, "screen_pink")
        box(pr, Mf, x0 - 0.2, x1 + 0.2, 4.84, 4.88, z0 - 0.15, z0, "screen_pink")
    p = tr(M, (12.0, -5.0, H))
    LIGHTS.append((p.x, p.y, p.z, 1.0, 0.45, 0.7, 0.5, 25.0))
    LANDMARKS["hotel"] = tuple(tr(M, (12.0, 12.0, H + 9.6)))


def landmarks(rnd):
    """Landmarks made by hand-written script: the clock tower on the square,
    the foundry chimney with its lit clock, the pit building."""
    # clock tower, 5 storeys of stone at the far side of the square, a lit
    # belfry of round arches and a copper spire
    x, y = 420.0, 596.0
    z = B.ground_h(x, y)
    sec = B.sector_at(x, y)
    M = kit.frame((x - 5, y - 5, z), (1.0, 0.0))
    building(sec, M, 10.0, 10.0, 5, "civic", 9, lit=0.0, seed=7.0, ground="none", rnd=rnd, outline=False)
    pr = mb("s%02d_props" % sec, "props")
    H = 4.6 + 5 * 3.8
    for k, (fx, fy) in enumerate(((0, -1), (0, 1), (1, 0), (-1, 0))):
        c = Vector((x + fx * 5.05, y + fy * 5.05, z + H - 3.5))
        kit.cyl(pr, kit.frame(c, (fx, fy)) @ Matrix.Rotation(math.pi / 2, 4, "Y"), 0, 0, -0.05, 0.05, 1.6, 1.6,
                "clock_face", seg=16)
    f = mb("s%02d_facade" % sec, "facade")
    f.has_uv2 = True
    f.c = col(10, 0.25)
    # belfry: a stone stage set in from the walls, two arches each face, lit
    Mb = kit.frame((x - 4, y - 4, z), (1.0, 0.0))
    wall_box(f, Mb, 0.0, 8.0, 0.0, 8.0, H + 0.9, H + 6.0, uv2=(0.0, 7.37), top=True)
    for (fx, fy) in ((1, 0), (0, 1), (-1, 0), (0, -1)):
        # face frame: x along the face seen from outside, y into the tower
        o = Vector((x + 4 * fx + 4 * fy, y + 4 * fy - 4 * fx, z))
        Mf = kit.frame(o, (-fy, fx))
        for xa in (1.4, 4.6):
            window_face(f, Mf, xa, xa + 2.0, -0.02, H + 1.6, H + 5.4, 7, 7.99, 7.0)
        f.c = col(10, 0.25)
    if B.HI:
        f.c = col(21, 0.6)
        wall_box(f, M, -0.4, 10.4, -0.4, 10.4, H, H + 0.9, uv2=(0.0, 7.37), top=True)
        wall_box(f, Mb, -0.3, 8.3, -0.3, 8.3, H + 6.0, H + 6.5, uv2=(0.0, 7.37), top=True)
    Ms = kit.frame(Vector((x, y, z + H + 6.5)), (1.0, 1.0))
    kit.cyl(pr, Ms, 0, 0, 0.0, 11.0, 4.0 * 1.414 + 0.3, 0.05, "iron_green", 4, caps=False, smooth=False)
    kit.cyl(pr, Ms, 0, 0, 11.0, 13.0, 0.08, 0.04, "steel_dark", 6)
    LANDMARKS["clock"] = (x, y, z + H - 3.5)
    LIGHTS.append((x, y - 8, z + H - 3.5, 1.0, 0.85, 0.6, 1.0, 20.0))
    LIGHTS.append((x, y - 5, z + H + 3.0, 1.0, 0.8, 0.55, 0.8, 14.0))
    # the foundry chimney (west of Foundry Row) with its clock: a tapering
    # brick stack on a plinth, iron bands, a corbelled crown, warning lights
    x, y = -40.0, 90.0
    z = B.ground_h(x, y)
    sec = B.sector_at(x, y)
    f = mb("s%02d_facade" % sec, "facade")
    f.has_uv2 = True
    M = kit.frame((x, y, z), (1.0, 0.0))
    pr = mb("s%02d_props" % sec, "props")
    f.c = col(10, 0.25)
    wall_box(f, M, -4.2, 4.2, -4.2, 4.2, -1.0, 4.5, uv2=(0.0, 3.0), top=True)
    f.c = col(2, 0.05)
    radii = [3.2, 2.9, 2.6, 2.3, 2.0, 1.7, 1.5, 1.35]
    for k, r0 in enumerate(radii):
        wall_box(f, M, -r0, r0, -r0, r0, 4.5 + k * 6.5 - (0 if k else 0), 4.5 + (k + 1) * 6.5 + 0.3, uv2=(0.0, 3.0),
                 top=False)
        if B.HI and k > 0:
            box(pr, M, -r0 - 0.12, r0 + 0.12, -r0 - 0.12, r0 + 0.12, 4.5 + k * 6.5 - 0.1, 4.5 + k * 6.5 + 0.2,
                "iron_black")
    top = 4.5 + len(radii) * 6.5 + 0.3
    r0 = radii[-1]
    f.c = col(2, 0.05)
    wall_box(f, M, -r0 - 0.25, r0 + 0.25, -r0 - 0.25, r0 + 0.25, top, top + 0.8, uv2=(0.0, 3.0), top=False, bottom=True)
    wall_box(f, M, -r0 - 0.5, r0 + 0.5, -r0 - 0.5, r0 + 0.5, top + 0.8, top + 1.6, uv2=(0.0, 3.0), top=True, bottom=True)
    f.c = col(20, 0.05)
    f.poly([tr(M, (-r0 + 0.3, -r0 + 0.3, top + 1.55)), tr(M, (r0 - 0.3, -r0 + 0.3, top + 1.55)),
            tr(M, (r0 - 0.3, r0 - 0.3, top + 1.55)), tr(M, (-r0 + 0.3, r0 - 0.3, top + 1.55))],
           [(0, 0), (1, 0), (1, 1), (0, 1)], False, [(0.0, 3.0)] * 4)
    for (sx, sy) in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
        px, py = sx * (r0 + 0.3), sy * (r0 + 0.3)
        box(pr, M, px - 0.2, px + 0.2, py - 0.2, py + 0.2, top + 1.6, top + 2.0, "nav_red")
        box(pr, M, sx * 2.45 - 0.2, sx * 2.45 + 0.2, sy * 2.45 - 0.2, sy * 2.45 + 0.2, 26.0, 26.35, "nav_red")
    # the clock stage: a collar of brick with stone bands round the shaft
    f.c = col(2, 0.05)
    wall_box(f, M, -2.25, 2.25, -2.25, 2.25, 33.8, 38.3, uv2=(0.0, 3.0), top=True, bottom=True)
    f.c = col(10, 0.25)
    wall_box(f, M, -2.4, 2.4, -2.4, 2.4, 38.3, 38.7, uv2=(0.0, 3.0), top=True, bottom=True)
    wall_box(f, M, -2.4, 2.4, -2.4, 2.4, 33.4, 33.8, uv2=(0.0, 3.0), top=True, bottom=True)
    for (fx, fy) in ((1, 0), (0, 1), (0, -1), (-1, 0)):
        c = Vector((x + fx * 2.3, y + fy * 2.3, z + 36.0))
        kit.cyl(pr, kit.frame(c, (fx, fy)) @ Matrix.Rotation(math.pi / 2, 4, "Y"), 0, 0, -0.05, 0.08, 1.3, 1.3,
                "clock_face", seg=16)
        if B.HI:
            kit.cyl(pr, kit.frame(c, (fx, fy)) @ Matrix.Rotation(math.pi / 2, 4, "Y"), 0, 0, -0.05, 0.0, 1.45, 1.45,
                    "iron_black", seg=16)
    LANDMARKS["chimney"] = (x, y, z + 36.0)
    LIGHTS.append((x + 6.0, y, z + 2.0, 1.0, 0.75, 0.5, 1.2, 18.0))
    # the pit building
    pit_building(rnd)


def pit_building(rnd):
    """Two storeys along the pit lane (x 24 to 38, y 214 to 334), front to
    the west: twenty garages (roller doors, some up on lit bays) under team
    boards; above, a recessed band of full height glazing behind a terrace
    slab, steel mullion fins, a deep roof canopy with a light strip."""
    y0, y1 = 214.0, 334.0
    zb = B.ground_h(30.0, (y0 + y1) / 2)
    M2 = kit.frame((24.0, y1, zb), (0.0, -1.0))
    sec = B.sector_at(30.0, (y0 + y1) / 2)
    W = y1 - y0
    building(sec, M2, W, 14.0, 1, "panel", 13, lit=0.0, seed=11.0, ground="none", rnd=rnd, outline=False)
    rnd.random()           # the lobby's draw before: the rest of the city stays put
    pr = mb("s%02d_props" % sec, "props")
    sg = mb("s%02d_signs" % sec, "signs")
    f = mb("s%02d_facade" % sec, "facade")
    f.has_uv2 = True
    gr = random.Random(77)
    teams = ["OSTREL", "TAMSIN", "FOXCOMBE", "CORVANE", "TRELLIS", "MERROW LANE", "BRINDLEWICK", "GREYFELL",
             "SALTMOOR", "WESTERLING"]
    bay = 6.0
    n = int(W / bay)
    for k in range(n):
        a, c = k * bay + 0.35, (k + 1) * bay - 0.35
        up = gr.random() < 0.55
        if up:
            # door up: the lit bay behind (shop glass draws a deep room)
            f.c = col(13, 0.85)
            quad_m(f, tr(M2, (a, -0.03, 0.0)), tr(M2, (c, -0.03, 0.0)), tr(M2, (c, -0.03, 3.6)), tr(M2, (a, -0.03, 3.6)),
                   a, 0.0, c, 3.6, uv2=(0.0, 40.0 + k * 3.1))
            f.c = col(12, 0.95)
            quad_m(f, tr(M2, (a, -0.05, 3.0)), tr(M2, (c, -0.05, 3.0)), tr(M2, (c, -0.05, 3.6)), tr(M2, (a, -0.05, 3.6)),
                   a, 3.0, c, 3.6, uv2=(0.0, 0.0))
            p = tr(M2, ((a + c) / 2, -2.5, 0.0))
            LIGHTS.append((p.x, p.y, p.z + 2.8, 0.85, 0.9, 1.0, 0.5, 9.0))
        else:
            f.c = col(gr.choice([12, 16, 20]), 0.95)
            quad_m(f, tr(M2, (a, -0.05, 0.0)), tr(M2, (c, -0.05, 0.0)), tr(M2, (c, -0.05, 3.6)), tr(M2, (a, -0.05, 3.6)),
                   a, 0.0, c, 3.6, uv2=(0.0, 0.0))
        # team board over each pair of garages
        if k % 2 == 0:
            t = teams[(k // 2) % len(teams)]
            rect = palette.sign_rect(palette.SIGN_INDEX[t])
            x0, x1, z0, z1 = fit_sign(k * bay + 0.6, (k + 2) * bay - 0.6, 4.25, 0.9, rect)
            sign_face(sg, M2, x0, x1, z0, z1, -0.12, rect, glow=0.7)
    # piers between garages and the band under the terrace (both variants: flat on phones)
    f.c = col(16, 0.6)
    for k in range(n + 1):
        x = k * bay
        wall_box(f, M2, x - 0.35, x + 0.35, -0.25, 0.0, -0.2, 4.9, uv2=(0.0, 0.0),
                 sides=("front", "left", "right") if B.HI else ("front",), top=False)
    wall_box(f, M2, 0.0, W, -0.1, 0.0, 3.75, 4.85, uv2=(0.0, 0.0), sides=("front",), top=False)
    # terrace slab and glass balustrade
    f.c = col(13, 0.7)
    wall_box(f, M2, -0.5, W + 0.5, -1.8, 0.0, 4.85, 5.25, uv2=(0.0, 0.0), sides=("front", "left", "right"), top=True,
             bottom=True)
    # the glazing, set 1.2 m back behind the slab edge (pattern 8 office glass)
    f.c = col(13, 0.85)
    quad_m(f, tr(M2, (0.0, -0.03, 5.25)), tr(M2, (W, -0.03, 5.25)), tr(M2, (W, -0.03, 8.5)), tr(M2, (0.0, -0.03, 8.5)),
           0.0, 0.0, W, 3.25, uv2=(8.0, 11.0))
    # roof canopy, deep, with a light strip on its edge
    f.c = col(12, 0.6)
    wall_box(f, M2, -0.8, W + 0.8, -2.6, 0.0, 8.5, 9.3, uv2=(0.0, 0.0), sides=("front", "left", "right"), top=True,
             bottom=True)
    box(pr, M2, -0.8, W + 0.8, -2.62, -2.58, 8.45, 8.55, "led_strip")
    if B.HI:
        for k in range(int(W / 1.5) + 1):
            x = k * 1.5
            box(pr, M2, x - 0.04, x + 0.04, -0.4, -0.03, 5.25, 8.5, "steel_dark")
        for k in range(int(W / 3.0) + 1):
            x = k * 3.0
            box(pr, M2, x - 0.02, x + 0.02, -1.75, -1.7, 5.25, 6.3, "steel")
        box(pr, M2, -0.5, W + 0.5, -1.78, -1.7, 6.25, 6.33, "steel")
        box(pr, M2, -0.5, W + 0.5, -1.74, -1.72, 5.25, 6.25, "glass")
        # roof plant behind the canopy
        for k in range(6):
            x = 8.0 + k * 19.0
            box(pr, M2, x, x + 4.0, 4.0, 8.0, 9.3, 11.0, "galvanised", "steel_dark")
    for k in range(0, n, 2):
        p = tr(M2, (k * bay + bay, -3.5, 0.0))
        LIGHTS.append((p.x, p.y, p.z + 8.0, 0.85, 0.9, 1.0, 0.6, 12.0))
    f.c = (1.0, 1.0, 0.0, 1.0)
    f.u2 = (0.0, 0.0)
    LANDMARKS["pit_building"] = tuple(tr(M2, (W / 2, 0.0, 5.0)))


def build_city():
    rnd = random.Random(1234)
    landmarks(rnd)
    towers(rnd)
    blocks(rnd)
    n = fill(rnd)
    print("city: %d filler blocks, %d lights from shops and lobbies" % (n, len(LIGHTS)))
