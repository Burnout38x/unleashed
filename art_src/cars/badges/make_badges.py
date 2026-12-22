"""Makes the game's invented badge set: one distance field atlas and its index.

Run:  blender -b -P art_src/cars/badges/make_badges.py
Writes
    games/unleashed/materials/car/badges.png   2048 x 2048 RGBA distance field atlas
        R: the mark (0.5 on its edge, 1 inside), G: its backing panel (plates,
        number panel, sponsor plates), B: unused, A: 1
    games/unleashed/cars/badges.json           makers, which cars they build,
        each emblem's description, the atlas cells (pixels and UV) and the trim

Sources: marks.py (the makers, emblem polygons, names, layout); the lettering
is set in the game's own Barlow Condensed (style/fonts), nothing else.
"""
import json
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import numpy as np  # noqa: E402

import badgekit as BK  # noqa: E402
import marks as M  # noqa: E402

U = BK.U
G = os.path.join(U, "games", "unleashed")
OUT_PNG = os.path.join(G, "materials", "car", "badges.png")
OUT_JSON = os.path.join(G, "cars", "badges.json")
SS = 2          # supersampling of the masks
CELL_DIR = os.path.join(G, "materials", "car", "badge_cells")


def write_cell_material(name, uv, file_name=None, spot=None):
    """A material for a car's blank badge spot (UV 0..1 over the spot) showing one atlas cell:
    marks in bright metal on a gloss black base, plates and trim with their light panel."""
    plate = name.startswith("plate") or name.startswith("sponsor") or name == "number"
    if plate:
        params = {"ink_colour": "Color(0.012, 0.012, 0.014, 1)", "panel_on": "1.0", "ink_metallic": "0.0", "ink_roughness": "0.4"}
    else:
        params = {"ink_colour": "Color(0.86, 0.86, 0.87, 1)", "panel_on": "0.0", "ink_metallic": "1.0", "ink_roughness": "0.12"}
    params.update({"cell_rect": "Vector4(%s, %s, %s, %s)" % tuple(uv), "use_vertex_ink": "false", "fill_background": "true",
                   "atlas": 'ExtResource("2")'})
    if spot:
        params["spot_aspect"] = "%.3f" % float(spot.get("aspect", 0.0))
        params["flip_u"] = "true" if spot.get("flip_u") else "false"
    lines = ['[gd_resource type="ShaderMaterial" load_steps=3 format=3]', '',
             '[ext_resource type="Shader" path="res://games/unleashed/materials/car/badge.gdshader" id="1"]',
             '[ext_resource type="Texture2D" path="res://games/unleashed/materials/car/badges.png" id="2"]', '',
             '[resource]', 'resource_name = "badge_%s"' % name, 'shader = ExtResource("1")']
    lines += ["shader_parameter/%s = %s" % kv for kv in params.items()]
    with open(os.path.join(CELL_DIR, (file_name or name) + ".tres"), "w") as f:
        f.write("\n".join(lines) + "\n")
T0 = time.time()


def emblem_tris(maker_id):
    tris = []
    for role, poly in M.emblem(maker_id):
        if role == "metal":
            tris += BK.poly_tris(poly)
    return tris


def fit(tris_list, w, h, margin, align="center"):
    """Maps shapes (list of triangle lists, each placed at x offsets already) into a w x h box."""
    allt = [t for tl in tris_list for t in tl]
    x0, y0, x1, y1 = BK.bounds(allt)
    k = min((w - 2 * margin) / max(1e-6, x1 - x0), (h - 2 * margin) / max(1e-6, y1 - y0))
    cx, cy = 0.5 * (x0 + x1), 0.5 * (y0 + y1)
    return lambda x, y: (w / 2 + (x - cx) * k, h / 2 - (y - cy) * k)


def render_item(name, cw, ch, kind, payload):
    w, h = cw * M.CELL * SS, ch * M.CELL * SS
    margin = (M.SPREAD + 10) * SS
    panel = np.zeros((h, w), bool)
    if kind == "emblem":
        tris = emblem_tris(payload)
        xf = fit([tris], w, h, margin)
        ink = np.zeros((h, w), bool)
        for role, poly in M.emblem(payload):
            m = BK.rasterise(BK.poly_tris(poly), w, h, xf)
            if role == "inlay":
                if payload in M.ATLAS_CUT_INLAY:
                    ink &= ~m
            else:
                ink |= m
    elif kind == "etch":
        e = emblem_tris(payload)
        word = BK.text_tris([m for m in M.MAKERS if m["id"] == payload][0]["name"], M.FONT_BOLD, spacing=1.25)
        # emblem left, wordmark right, the wordmark as tall as the emblem's bars
        ex0, ey0, ex1, ey1 = BK.bounds(e)
        wx0, wy0, wx1, wy1 = BK.bounds(word)
        s = (ey1 - ey0) * 0.62 / max(1e-6, wy1 - wy0)
        off = ex1 + 0.35 - wx0 * s
        word2 = [[(off + x * s, y * s) for x, y in t] for t in word]
        xf = fit([e, word2], w, h, margin)
        ink = BK.rasterise(e + word2, w, h, xf)
    else:
        lines, font_name, has_panel, tracking = payload
        line_tris = [BK.text_tris(t, font_name, spacing=1.0 + tracking) for t in lines]
        # stack the lines (the second smaller), centred
        placed = []
        h0 = BK.bounds(line_tris[0])[3] - BK.bounds(line_tris[0])[1]
        for i, lt in enumerate(line_tris):
            if i == 0:
                placed.append(lt)
                continue
            x0, y0, x1, y1 = BK.bounds(lt)
            sc = 0.46
            dy = -(h0 * 0.5 + h0 * 0.16 + (y1 - y0) * sc * 0.5)
            placed.append([[(x * sc, y * sc + dy) for x, y in t] for t in lt])
        inner = margin + (16 * SS if has_panel else 0)
        xf = fit(placed, w, h, inner)
        ink = BK.rasterise([t for p in placed for t in p], w, h, xf)
        if has_panel:
            # a rounded plate filling the cell inside the margin
            r = 26 * SS
            yy, xx = np.mgrid[0:h, 0:w] + 0.5
            m = margin * 0.6
            qx = np.clip(np.abs(xx - w / 2) - (w / 2 - m - r), 0, None)
            qy = np.clip(np.abs(yy - h / 2) - (h / 2 - m - r), 0, None)
            panel = (qx * qx + qy * qy) <= r * r
    r_ch = BK.sdf(ink, SS, M.SPREAD)
    g_ch = BK.sdf(panel, SS, M.SPREAD) if panel.any() else np.zeros_like(r_ch)
    return r_ch, g_ch


def main():
    layout = M.atlas_layout()
    atlas = np.zeros((M.ATLAS_H, M.ATLAS_SIZE, 4), np.float32)
    atlas[:, :, 3] = 1.0
    for name, cw, ch, kind, payload in M.atlas_items():
        x, y, w, h = layout[name]
        r, g = render_item(name, cw, ch, kind, payload)
        atlas[y:y + h, x:x + w, 0] = r
        atlas[y:y + h, x:x + w, 1] = g
        print("[badges %5.1fs] %s" % (time.time() - T0, name), flush=True)
    BK.save_png(OUT_PNG, atlas)
    print("WROTE", OUT_PNG, os.path.getsize(OUT_PNG))
    sw, sh = float(M.ATLAS_SIZE), float(M.ATLAS_H)
    cells = {}
    os.makedirs(CELL_DIR, exist_ok=True)
    for name, (x, y, w, h) in layout.items():
        uv = [round(x / sw, 6), round(y / sh, 6), round((x + w) / sw, 6), round((y + h) / sh, 6)]
        cells[name] = {"px": [x, y, w, h], "uv": uv, "material": "badge_cells/%s.tres" % name}
        write_cell_material(name, uv)
    # the badge spots of the cars built on carkit: one material per spot that names a
    # "spot" (its shape and which way its U runs) in the car's look data "badges"
    for fn in sorted(os.listdir(os.path.join(G, "cars"))):
        if not fn.endswith(".json") or fn == "badges.json":
            continue
        try:
            look = json.load(open(os.path.join(G, "cars", fn)))
        except ValueError:
            continue
        for key, e in (look.get("badges") or {}).items():
            if isinstance(e, dict) and e.get("cell") in cells and isinstance(e.get("spot"), dict):
                write_cell_material(e["cell"], cells[e["cell"]]["uv"], "%s_%s" % (look.get("id", fn[:-5]), key), e["spot"])
    names = {}
    for item in M.atlas_items():
        if item[0].startswith("model_"):
            names[item[0][6:]] = item[4][0][0]
    cars = {}
    for car in M.ROSTER:
        m = M.maker_of(car)
        cars[car] = {"maker": m["id"], "model_mark": "model_" + car, "model_name": names[car],
                     "emblem": "emblem_" + m["id"], "wordmark": "word_" + m["id"]}
    data = {
        "format": 1,
        "note": "The invented marque set of Unleashed (Blade's third detail pass): six makers, each with an emblem and a wordmark in Barlow Condensed, a model mark for every roster car, and the race trim. Every name and mark is original; checked against the well known marques (see each emblem's 'depicts'). Atlas: R the mark's distance field (0.5 on the edge), G its backing panel. Cells: px [x, y, w, h] from the image's top left, uv [u0, v0, u1, v1] in Godot's UV (top left origin). Built by art_src/cars/badges/make_badges.py from marks.py.",
        "atlas": {"path": "res://games/unleashed/materials/car/badges.png", "size": [M.ATLAS_SIZE, M.ATLAS_H], "cell": M.CELL,
                  "cell_materials": "res://games/unleashed/materials/car/badge_cells/<cell>.tres: one material per cell for a car's badge spot slot (UV 0..1 over the spot), ink and backing set for the kind of mark",
                  "spread_px": M.SPREAD, "channels": {"r": "mark", "g": "panel"},
                  "fonts": ["res://games/unleashed/style/fonts/" + M.FONT_BOLD, "res://games/unleashed/style/fonts/" + M.FONT_SEMI]},
        "makers": [{"id": m["id"], "name": m["name"], "cars": m["cars"], "character": m["character"],
                    "depicts": M.EMBLEM_NOTES[m["id"]], "inlay": m["inlay"],
                    "emblem": "emblem_" + m["id"], "wordmark": "word_" + m["id"]} for m in M.MAKERS],
        "cars": cars,
        "trim": {
            "note": "Race trim (decal layer): a number panel and three sponsor plates using the game's trackside brands; look data says where. Off for the showroom (garage role), on for race cars.",
            "number": {"cell": "number", "text": M.RACE_NUMBER},
            "sponsors": [{"id": sid, "cell": "sponsor_" + sid, "text": "%s %s" % (a, b)} for sid, a, b in M.SPONSORS],
            "plate": {"cell": "plate", "text": M.PLATE_TEXT},
            "tyre": {"cell": "tyre_brand", "text": " ".join(M.TYRE_BRAND)},
        },
        "cells": cells,
    }
    with open(OUT_JSON, "w") as f:
        json.dump(data, f, indent=1)
    print("WROTE", OUT_JSON)


main()
