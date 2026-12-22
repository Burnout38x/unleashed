"""Writes the look file games/unleashed/cars/<car_id>.json for a generated car
from work/<src_id>/build.json (plain Python 3).

    python3 make_look.py <src_id> <car_id>
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
GEN = os.path.normpath(os.path.join(HERE, ".."))
U = os.path.normpath(os.path.join(GEN, "..", "..", ".."))
CARS = os.path.join(U, "games", "unleashed", "cars")


def main(src, car):
    b = json.load(open(os.path.join(GEN, "work", src, "build.json")))
    prep = json.load(open(os.path.join(GEN, "work", src, "prep.json")))
    hints = {}
    hp = os.path.join(GEN, "hints", src + ".json")
    if os.path.exists(hp):
        hints = json.load(open(hp))
    m = "res://games/unleashed/models/%s/%s_" % (car, car)
    g = b["geometry"]
    w = b["wheels"]
    length = float(hints.get("length_m", 4.4))
    dims = b["dimensions"]
    r = sum(x["r"] for x in w.values()) / 4.0
    maker = hints.get("maker", "kelvane")
    model_cell = hints.get("model_cell", "model_blade")
    d = {
        "format": 1,
        "note": "Look data only for %s: the generated car body (art_src/cars/generated/%s) made game ready by "
                "art_src/cars/generated/tools/make_gen_car.sh: split into parts, cleaned, badges removed, its own wheels, "
                "light bar, cabin and badge spots. A separate look id so the scripted Blade stays for comparison. "
                "Stats live in roster/cars.json. Read by cars/car_look.gd." % (car, src),
        "id": car,
        "generated_from": src,
        "lods": [m + "lod0.glb", m + "lod1.glb", m + "lod2.glb", m + "lod3.glb"],
        "lod_triangles": [b["levels"][k]["tris"] for k in ("0", "1", "2", "3")],
        "top_models": {"race_250k": m + "250k.glb"},
        "top_triangles": {"race_250k": b["levels"]["top"]["tris"]},
        "detail_note": "Detail steps: -2 race_250k, 0..3 the lods (no 150 k or 400 k model: those steps fall back). "
                       "The camera car uses LOD0 from High up and the 250 k model at Apex; the garage car the 250 k model at Apex.",
        "detail": {
            "camera": {"low": 2, "medium": 1, "high": 0, "ultra": 0, "apex": -2},
            "garage": {"low": 1, "medium": 1, "high": 0, "ultra": 0, "apex": -2},
        },
        "occlusion": {"desktop": m + "ao_2048.png", "phone": m + "ao_512.png", "top": m + "ao_4096.png"},
        "normal": {"desktop": m + "normal_2048.png", "phone": m + "normal_512.png", "top": m + "normal_4096.png"},
        "rough_metal": {"desktop": m + "rough_metal_2048.png", "phone": m + "rough_metal_512.png", "top": m + "rough_metal_4096.png"},
        "texture_sets": {"low": "phone", "medium": "phone", "high": "desktop", "ultra": "top", "apex": "top"},
        "default_paint": hints.get("paint_default", prep.get("paint_hex", "#1c3f7a")),
        "paints": ["#1c3f7a", "#dfe3e6", "#2b2f36", "#7d8a91", "#8c1d24", "#c46a1c"],
        "length_m": 4.2,
        "model_length": length,
        "model_dimensions": [round(dims[0], 3), round(dims[2], 3), round(dims[1], 3)],
        "model_wheel_radius": round(r, 4),
        "model_wheels": {k: {"x": round(v["x"], 4), "y": round(v["z"], 4), "z": round(-v["y"], 4), "radius": round(v["r"], 4),
                             "width": round(v["width"], 4)} for k, v in w.items()},
        "model_wheel_note": "Wheel centres in model space (glTF: x left, y up, z to the nose), metres before the loader's scale to 4.2 m.",
        "model_light_mount": [0.0, round(g["bar_z"], 3), round(-g["y_nose"] - 0.05, 3)],
        "lights": {
            "nose": "full width light bar across the nose between the headlamps, recessed in a gloss black channel (blade_light)",
            "tail": "thin full width strip between the tail lamps (tail_light)",
            "head": "headlamp elements (lights_on) and chrome bowls behind a clear lens (lamp_lens)",
            "brake": "tail lamp elements (brake) behind a red lens (tail_lens)",
        },
        "nodes": {"body": "body", "cabin": "cabin", "wheels": ["wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"]},
        "slots": ["paint", "glass", "trim", "blade_light", "tail_light", "wheel_cover", "tyre", "satin", "gloss_black",
                  "metal", "brake_disc", "interior", "leather", "grille", "lens", "lamp_lens", "tail_lens", "lamp_bowl", "reflector",
                  "lights_on", "brake", "reverse", "indicator",
                  "badge_emblem", "badge_wordmark", "badge_model", "badge_cap", "badge_plate"],
        "slot_files": {
            "glass": "glass.tres", "blade_light": "lamp_blade.tres", "tail_light": "lamp_tail.tres", "tyre": "tyre.tres",
            "satin": "satin.tres", "gloss_black": "gloss_black.tres", "metal": "metal.tres", "brake_disc": "brake_disc.tres",
            "interior": "interior.tres", "leather": "leather.tres", "grille": "grille.tres", "lens": "lens.tres", "lamp_lens": "lamp_lens.tres",
            "tail_lens": "tail_lens.tres", "lamp_bowl": "lamp_bowl.tres", "reflector": "reflector.tres",
            "lights_on": "lights_on.tres", "brake": "brake.tres", "reverse": "reverse.tres", "indicator": "indicator.tres",
        },
        "light_states": {
            "note": "Light states (cars/car_look.gd set_lights): the nose bar and tail strip are lamp shader materials ('lit'); the "
                    "head and tail elements are standard materials ('energy' at level 1).",
            "blade_light": {"param": "lit", "off": 0.0, "lights_on": 1.0},
            "tail_light": {"param": "lit", "off": 0.0, "lights_on": 1.0, "brake": 0.9},
            "lights_on": {"energy": 5.0, "off": 0.0, "lights_on": 1.0},
            "brake": {"energy": 2.0, "off": 0.0, "lights_on": 1.0, "brake": 2.5},
            "reverse": {"energy": 5.0, "off": 0.0, "reverse": 1.0},
            "indicator": {"energy": 6.0, "off": 0.0, "indicator_left": 1.0, "indicator_right": 1.0},
        },
        "badges": {
            "note": "Badge spots: each its own material slot whose faces carry UV 0..1 over the spot (u to the viewer's right, v up as "
                    "seen from outside), projected onto the skin and lifted 1.5 mm. Spots are made at their cell's shape (emblem 1:1, "
                    "wordmark, model mark and plate 2:1), so the shared cell materials map without an aspect setting. Every mark the "
                    "generated mesh carried (the tail crests, the fender script, the wheel centres) was flattened and painted over; "
                    "the emblem and wordmark spots sit where the tail crests were. Present on LOD0 to LOD2 and the 250 k model.",
            "emblem": {"slot": "badge_emblem", "mesh": "body", "where": "nose centre above the light bar, and the tail deck where the generated crest was",
                       "cell": "emblem_" + maker, "material": "badge_cells/emblem_%s.tres" % maker, "spot": {"aspect": 1.0, "flip_u": False}},
            "wordmark": {"slot": "badge_wordmark", "mesh": "body", "where": "tail centre where the generated crest was",
                         "cell": "word_" + maker, "material": "badge_cells/word_%s.tres" % maker, "spot": {"aspect": 2.0, "flip_u": False}},
            "model_name": {"slot": "badge_model", "mesh": "body", "where": "tail, right of the wordmark",
                           "cell": model_cell, "material": "badge_cells/%s.tres" % model_cell, "spot": {"aspect": 2.0, "flip_u": False}},
            "wheel_caps": {"slot": "badge_cap", "mesh": "wheel_fl, wheel_fr, wheel_rl, wheel_rr (centre cap, LOD0 to LOD2 and the 250 k model)",
                           "where": "flat disc", "cell": "emblem_" + maker, "material": "badge_cells/emblem_%s.tres" % maker},
            "plate": {"slot": "badge_plate", "mesh": "body", "where": "low on the tail (left blank: no lettering)",
                      "cell": "plate", "material": "badge_cells/plate.tres", "spot": {"aspect": 2.0, "flip_u": False}},
            "atlas": "res://games/unleashed/materials/car/badges.png",
            "atlas_data": "res://games/unleashed/cars/badges.json",
            "cells": {"badge_emblem": "emblem_" + maker, "badge_wordmark": "word_" + maker, "badge_model": model_cell,
                      "badge_cap": "emblem_" + maker, "badge_plate": "plate"},
            "maker": maker,
        },
        "removed_marks": b.get("removed_marks", []),
        "removed_marks_note": "Where the generated mesh carried badge like marks (flattened, painted over): a small UV rect on LOD0's paint per mark; the test checks the maps are flat there. The generated wheel centre marks went with the generated wheels.",
        "pipeline": {
            "source_triangles": 500000,
            "wheels": "replaced: one modelled wheel in the generated spoke design (seven split spokes), real tyre, brake disc and caliper",
            "seconds": round(b.get("seconds", 0.0), 1),
        },
    }
    if not hints.get("tail_strip", True):
        d["has_tail_strip"] = False
        d["lights"]["tail"] = "round tail lamp units rebuilt on the dark lamp panels (brake, lamp_bowl, tail_lens); no strip"
        d["slots"].remove("tail_light")
        d["light_states"].pop("tail_light")
    if b.get("waviness"):
        d["waviness"] = {"note": "Reflection waviness (degrees: the median angle between the normal averaged over 3 cm and over 15 cm, "
                                 "Blender axes, metres before the scale to 4.2 m) of the hood and the left flank: 'before' is the "
                                 "generated surface at LOD0's density, 'after' LOD0 as shipped. tests/car_gen_test.gd measures LOD0 "
                                 "again and wants it at least 'factor' times smoother than before.",
                         "factor": 1.8}
        for k, v in b["waviness"].items():
            d["waviness"][k] = {"before": round(v["before"], 3) if v["before"] is not None else None,
                                "after": round(v["after"], 3) if v["after"] is not None else None, "region": v["region"]}
    # anything else the car's hints carry for its look file (for example "drive_sound")
    for k, v in hints.get("look", {}).items():
        d[k] = v
    # extra slot material files on top of the defaults (for example an accent slot shown in a fixed colour)
    d["slot_files"].update(hints.get("slot_files_extra", {}))
    # the physics body matched to this model (scripts/car.gd reads it): wheel mounts and box, car space
    s = 4.2 / length
    hwb = (abs(w["wheel_fl"]["y"]) + abs(w["wheel_rl"]["y"])) / 2.0 * s
    htw = (abs(w["wheel_fl"]["x"]) + abs(w["wheel_fr"]["x"])) / 2.0 * s
    tyre_w = sum(x["width"] for x in w.values()) / 4.0 * s
    d["physics"] = {"note": "Car space metres (the model scaled to 4.2 m): the wheel mounts on this model's axles and a body box as wide as its tyres' outer faces.",
                    "half_wheelbase": round(hwb, 3), "half_track_width": round(htw, 3),
                    "body_box": [round(min(2.0, 2 * htw + tyre_w), 3), 0.55, 4.2]}
    path = os.path.join(CARS, car + ".json")
    json.dump(d, open(path, "w"), indent=1)
    open(path, "a").write("\n")
    print("wrote", path)
    # the roster car this model is drawn for (other than Blade, whose scripted look stays in blade.json)
    rid = hints.get("roster_id", "")
    if rid and rid != "blade":
        r = dict(d)
        r["id"] = rid
        r["note"] = ("Look data for the roster car %s: its generated look (%s, art_src/cars/generated/%s), made by "
                     "art_src/cars/generated/tools/make_gen_car.sh. Stats live in roster/cars.json. cars/look_map.json lists the mapping." % (rid, car, src))
        r["look_of"] = car
        rp = os.path.join(CARS, rid + ".json")
        json.dump(r, open(rp, "w"), indent=1)
        open(rp, "a").write("\n")
        print("wrote", rp)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
