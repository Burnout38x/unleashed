"""python3 sf_look.py <src> <car_id>: writes the look file with the generated pipeline's writer, then says where the car really comes from."""
import importlib.util, json, os, sys
H = os.path.dirname(os.path.abspath(__file__)); GT = os.path.join(H, "..", "..", "generated", "tools")
sys.path.insert(0, GT); import make_look
src, car = sys.argv[1:3]; make_look.main(src, car)
sp = importlib.util.spec_from_file_location("i", os.path.join(H, "..", "recipes", src + ".py"))
cr = json.load(open(os.path.join(H, "..", "credits.json")))[src]
b = json.load(open(os.path.join(H, "..", "..", "generated", "work", src, "build.json")))
for name in {car, json.load(open(os.path.join(H, "..", "..", "generated", "hints", src + ".json"))).get("roster_id", car)}:
    p = os.path.join(make_look.CARS, name + ".json"); d = json.load(open(p))
    d["note"] = "Look data for %s: a ready made model (see source) made game ready by art_src/cars/sketchfab/tools/sf_make.sh. Stats live in roster/cars.json. Read by cars/car_look.gd." % name
    d.pop("generated_from", None); d["source"] = cr
    d["removed_marks_note"] = "Where logos and plates of the source were left out: the maps are flat there."
    d["badges"]["note"] = "Badge spots: each its own material slot whose faces carry UV 0..1 over the spot, lifted 3 mm off the skin. Every logo and plate of the source was left out; these are the game's own invented marks."
    d["pipeline"] = {"source_triangles": b["source_triangles"], "wheels": "replaced by the game's modelled wheel in the recipe's spoke design", "seconds": round(b["seconds"], 1)}
    d["waviness"]["note"] = "Reflection waviness of the hood and left flank as authored (before) and as shipped (after)."
    json.dump(d, open(p, "w"), indent=1); open(p, "a").write("\n")
