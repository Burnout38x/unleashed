"""The invented marque set of Unleashed: makers, emblems, model names and the
layout of the badge atlas. Plain Python (no Blender), shared by
make_badges.py (writes the atlas and cars/badges.json) and make_blade.py
(builds Blade's raised emblems and letters and maps its printed marks).

Every maker, emblem and name here is invented for the game. Each emblem was
checked against the well known marques (no shields, prancing or charging
animals, interlocking rings, stars in circles, winged letters, tridents,
roundels, double chevrons, three diamonds, crosses or crowns); see
EMBLEM_NOTES for what each depicts and what it was kept away from.

Emblem shapes are polygons in a unit box (x right, y up, |x| <= 1,
|y| <= 0.5). Each part is (role, points): "metal" parts are raised bright
metal, "inlay" parts sit inside a metal part, a little lower, in enamel or
satin. The atlas draws the union of every part.
"""

MAKERS = [
    {
        "id": "kelvane", "name": "KELVANE",
        "cars": ["blade", "lumen", "meridian"],
        "character": "grand touring coupes built round a light blade; Blade's maker, the brand known for the full width nose blade",
        "inlay": "#0B0D11",
    },
    {
        "id": "stavek", "name": "STAVEK",
        "cars": ["bruiser", "rook", "cinder"],
        "character": "armoured heavy machines: rammers, shuttles and tanks",
        "inlay": "#2A2D33",
    },
    {
        "id": "nimway", "name": "NIMWAY",
        "cars": ["pip", "ridge"],
        "character": "small, light and practical: city two seaters and the all terrain wedge",
        "inlay": "#1FE0CF",
    },
    {
        "id": "tarne", "name": "TARNE",
        "cars": ["vapor", "arc", "wraith", "tempest"],
        "character": "speed and track: long darts, open cockpits, late braking hypercars",
        "inlay": "#FF6B1A",
    },
    {
        "id": "skard", "name": "SKARD",
        "cars": ["skiff", "mantis"],
        "character": "hover cars for the road: the entry hover and the agile pad arm hover",
        "inlay": "#F4F2ED",
    },
    {
        "id": "orrel", "name": "ORREL",
        "cars": ["halo", "zenith"],
        "character": "high hover: the flying ring tail and the drafting fin",
        "inlay": "#1FE0CF",
    },
]

EMBLEM_NOTES = {
    "kelvane": "two stacked bars leaning forward, the upper one long, the lower one short: the nose blade and its reflection on the road. Kept away from stripes in threes and from any wing or arrow shape.",
    "stavek": "a square armour plate with chamfered corners and three rivets across its middle. Kept away from shields, crests and diamonds: plain square, no outline frame round a letter.",
    "nimway": "a short, square backed wedge with a dot riding low ahead of it: a small car and its headlight. Kept away from circles round symbols, from arrows in a ring and from a play triangle (the wedge has a flat back and a sloped roof).",
    "tarne": "a long needle split along its length by one slit, pointing forward: speed. Kept away from tridents and swords: one point, no cross guard.",
    "skard": "a flat bar over three shorter lines that shrink downward: a hull lifting off its pads. Kept away from wings: nothing spreads or curves, all lines are straight and level.",
    "orrel": "two thin fins of unequal height leaning back from a flat hull bar: hover fins over a glass hull. Kept away from sails, flames and letters: straight parallel blades, no triangle.",
}


def _par(x0, x1, y0, y1, lean):
    """A slanted bar from x0 to x1 (bottom edge), y0 to y1, leaning forward by lean."""
    return [(x0, y0), (x1, y0), (x1 + lean, y1), (x0 + lean, y1)]


def _shrink(poly, k):
    """Scales a convex polygon about its centroid (inlay inside a metal part)."""
    cx = sum(p[0] for p in poly) / len(poly)
    cy = sum(p[1] for p in poly) / len(poly)
    return [(cx + (x - cx) * k, cy + (y - cy) * k) for x, y in poly]


def _chamfer_square(h, c):
    return [(-h + c, -h), (h - c, -h), (h, -h + c), (h, h - c), (h - c, h), (-h + c, h), (-h, h - c), (-h, -h + c)]


def _rect(x0, y0, x1, y1):
    return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]


def _round_tri(n=6):
    import math
    # a triangle pointing to +x with rounded corners
    corners = [(0.55, 0.0), (-0.45, 0.42), (-0.45, -0.42)]
    r = 0.10
    pts = []
    for i, (cx, cy) in enumerate(corners):
        px, py = corners[i - 1]
        nx, ny = corners[(i + 1) % 3]
        a0 = math.atan2(cy - py, cx - px) - math.pi / 2
        a1 = math.atan2(ny - cy, nx - cx) - math.pi / 2
        while a1 < a0:
            a1 += 2 * math.pi
        # pull the corner in so the round stays inside the triangle
        mx, my = (px + nx) / 3 + cx / 3, (py + ny) / 3 + cy / 3
        ix, iy = cx + (mx - cx) * 0.22, cy + (my - cy) * 0.22
        for k in range(n):
            a = a0 + (a1 - a0) * k / (n - 1)
            pts.append((ix + r * math.cos(a), iy + r * math.sin(a)))
    return pts


def _circle(cx, cy, r, n=16):
    import math
    return [(cx + r * math.cos(2 * math.pi * k / n), cy + r * math.sin(2 * math.pi * k / n)) for k in range(n)]


def emblem(maker_id):
    """[(role, polygon)] of a maker's emblem in the unit box."""
    if maker_id == "kelvane":
        a = _par(-0.98, 0.70, 0.06, 0.40, 0.22)
        b = _par(-0.52, 0.36, -0.40, -0.12, 0.18)
        return [("metal", a), ("inlay", _shrink(a, 0.72)), ("metal", b), ("inlay", _shrink(b, 0.62))]
    if maker_id == "stavek":
        outer = _chamfer_square(0.48, 0.13)
        parts = [("metal", outer), ("inlay", _chamfer_square(0.38, 0.10))]
        for x in (-0.20, 0.0, 0.20):
            parts.append(("metal", _circle(x, 0.0, 0.055, 12)))
        return parts
    if maker_id == "nimway":
        t = [(-0.66, -0.34), (0.42, -0.34), (0.58, 0.02), (-0.30, 0.34), (-0.66, 0.34)]
        return [("metal", t), ("inlay", _shrink(t, 0.62)), ("metal", _circle(0.82, -0.17, 0.12, 14))]
    if maker_id == "tarne":
        up = [(-0.98, 0.04), (0.98, 0.012), (-0.98, 0.24)]
        dn = [(-0.98, -0.04), (-0.98, -0.24), (0.98, -0.012)]
        return [("metal", up), ("inlay", _shrink(up, 0.55)), ("metal", dn), ("inlay", _shrink(dn, 0.55))]
    if maker_id == "skard":
        parts = [("metal", _rect(-0.90, 0.26, 0.90, 0.44)), ("inlay", _rect(-0.80, 0.31, 0.80, 0.39))]
        for k, w in enumerate((0.70, 0.48, 0.26)):
            y = 0.08 - k * 0.20
            parts.append(("metal", _rect(-w, y - 0.11, w, y)))
        return parts
    if maker_id == "orrel":
        bar = _rect(-0.92, -0.46, 0.92, -0.28)
        f1 = _par(-0.30, -0.16, -0.22, 0.46, 0.34)
        f2 = _par(0.02, 0.16, -0.22, 0.30, 0.26)
        return [("metal", bar), ("inlay", _shrink(bar, 0.80)), ("metal", f1), ("metal", f2)]
    raise KeyError(maker_id)


# Emblems whose inlay is cut out of the small printed mark (so the rivets read).
ATLAS_CUT_INLAY = {"stavek"}


def maker_of(car_id):
    for m in MAKERS:
        if car_id in m["cars"]:
            return m
    return None


ROSTER = ["blade", "pip", "bruiser", "ridge", "vapor", "arc", "skiff", "rook", "lumen", "mantis", "wraith",
          "cinder", "tempest", "halo", "meridian", "zenith"]
# Sponsor style marks for the race trim: the game's own trackside brands
# (tracks/saltline/textures/signs_manifest.json), and the in world tyre maker.
SPONSORS = [("tidecrest", "TIDECREST", "ENERGY"), ("pellum", "PELLUM", "MOTOR OIL"), ("quillon", "QUILLON", "TYRES")]
TYRE_BRAND = ("QUILLON", "ARCLINE  245/35 R19")
PLATE_TEXT = "UNL 0001"          # Blade's plate (cell "plate")
PLATES = {"pip": "UNL 0002", "bruiser": "UNL 0003", "skiff": "UNL 0007"}
RACE_NUMBER = "07"

# --- Atlas -------------------------------------------------------------------
ATLAS_SIZE = 2048       # width
ATLAS_H = 2304          # height: nine rows of cells
CELL = 256
SPREAD = 12.0          # distance field spread in pixels each side of the edge
FONT_BOLD = "BarlowCondensed-Bold.ttf"
FONT_SEMI = "BarlowCondensed-SemiBold.ttf"


def atlas_items():
    """(name, cells wide, cells high, kind, payload) in placement order.
    kind: "emblem" (payload maker id), "text" (payload (lines, font, panel)),
    "etch" (payload maker id: emblem and wordmark side by side)."""
    items = []
    for m in MAKERS:
        items.append(("emblem_" + m["id"], 1, 1, "emblem", m["id"]))
    for m in MAKERS:
        items.append(("word_" + m["id"], 2, 1, "text", ([m["name"]], FONT_BOLD, False, 0.30)))
    names = {"blade": "Blade", "pip": "Pip", "bruiser": "Bruiser", "ridge": "Ridge", "vapor": "Vapor", "arc": "Arc",
             "skiff": "Skiff", "rook": "Rook", "lumen": "Lumen", "mantis": "Mantis", "wraith": "Wraith",
             "cinder": "Cinder", "tempest": "Tempest", "halo": "Halo", "meridian": "Meridian", "zenith": "Zenith"}
    for car in ROSTER:
        items.append(("model_" + car, 2, 1, "text", ([names[car].upper()], FONT_SEMI, False, 0.12)))
    items.append(("plate", 2, 1, "text", ([PLATE_TEXT], FONT_BOLD, True, 0.05)))
    for car, text in PLATES.items():
        items.append(("plate_" + car, 2, 1, "text", ([text], FONT_BOLD, True, 0.05)))
    items.append(("number", 1, 1, "text", ([RACE_NUMBER], FONT_BOLD, True, 0.0)))
    for sid, a, b in SPONSORS:
        items.append(("sponsor_" + sid, 2, 1, "text", ([a, b], FONT_BOLD, True, 0.06)))
    items.append(("etch_kelvane", 2, 1, "etch", "kelvane"))
    items.append(("tyre_brand", 2, 1, "text", ([TYRE_BRAND[0]], FONT_BOLD, False, 0.10)))
    return items


def atlas_layout():
    """name -> (x, y, w, h) in pixels, origin at the image's top left."""
    per_row = ATLAS_SIZE // CELL
    rows = ATLAS_H // CELL
    used = [[False] * per_row for _ in range(rows)]
    out = {}
    for name, cw, ch, kind, payload in atlas_items():
        placed = False
        for cy in range(rows - ch + 1):
            for cx in range(per_row - cw + 1):
                if all(not used[cy + j][cx + i] for j in range(ch) for i in range(cw)):
                    for j in range(ch):
                        for i in range(cw):
                            used[cy + j][cx + i] = True
                    out[name] = (cx * CELL, cy * CELL, cw * CELL, ch * CELL)
                    placed = True
                    break
            if placed:
                break
        if not placed:
            raise RuntimeError("atlas full at " + name)
    return out


def uv_rect_blender(name, inset=0.0):
    """(u0, v0, u1, v1) of an atlas item in Blender UV (origin bottom left)."""
    x, y, w, h = atlas_layout()[name]
    sw, sh = float(ATLAS_SIZE), float(ATLAS_H)
    return ((x + inset) / sw, 1.0 - (y + h - inset) / sh, (x + w - inset) / sw, 1.0 - (y + inset) / sh)


# Real maker names the invented set must never use (the test keeps its own copy).
REAL_MAKERS = ["ferrari", "porsche", "lamborghini", "audi", "bmw", "mercedes", "toyota", "honda", "ford",
               "chevrolet", "tesla", "nissan", "mazda", "subaru", "volkswagen", "volvo", "jaguar", "bugatti",
               "mclaren", "aston", "maserati", "lotus", "koenigsegg", "pagani", "rimac", "hyundai", "kia",
               "peugeot", "renault", "citroen", "fiat", "alfa", "lexus", "acura", "cadillac", "dodge", "jeep",
               "bentley", "rolls", "opel", "skoda", "polestar", "lucid", "rivian", "genesis", "infiniti",
               "mitsubishi", "suzuki", "zenvo", "mosler", "holden", "lancia", "saab", "dacia", "cupra", "byd",
               "nio", "xpeng", "pirelli", "michelin", "bridgestone", "goodyear", "brembo", "corvette"]
