#!/usr/bin/env python3
"""Puts an accepted ready made car (art_src/cars/sketchfab) into the game in one step.

python3 tools/adopt_car.py <roster id> '<seat entry as JSON>' '<why line for look_map.json>'
Writes: cars/look_map.json, driver/seats.json, roster_id in the recipe and its hints, cars/<id>.json (through
sf_look.py), FITTED in tests/driver_test.gd, ui/credits.json. A hand made look is kept in art_src/cars/sketchfab/replaced.
Then run: tools/verify.sh credits_test car_model_test:sf_<id> driver_test car_look_test race_test garage_test
"""
import json, os, re, shutil, subprocess, sys
U = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
G, SF = os.path.join(U, "games/unleashed"), os.path.join(U, "art_src/cars/sketchfab")
cid, seat, why = sys.argv[1], json.loads(sys.argv[2]), sys.argv[3]
look, src = "sf_" + cid, cid + "_sf"
old, keep = f"{G}/cars/{cid}.json", f"{SF}/replaced/{cid}_hand_look.json"
if os.path.exists(old) and not os.path.exists(keep) and "source" not in json.load(open(old)): shutil.copy(old, keep)
p = f"{G}/cars/look_map.json"; d = json.load(open(p))
d["looks"][cid] = {"look": look, "tiers": ["low", "medium", "high", "ultra", "apex"], "why": why}
open(p, "w").write(json.dumps(d, indent=1, ensure_ascii=False) + "\n")
p = f"{G}/driver/seats.json"; t = open(p).read(); line = f'"{look}": {json.dumps(seat)}'
t = re.sub(rf'"{look}": \{{.*?\}}', lambda m: line, t) if f'"{look}"' in t else re.sub(r'\}\n \}\n\}\s*$', lambda m: "},\n  " + line + "\n }\n}\n", t)
assert json.loads(t)["cars"][look] == seat; open(p, "w").write(t)
p = f"{SF}/recipes/{src}.py"; t = open(p).read()
if "roster_id" not in t: open(p, "w").write(t.replace("HINTS = {", f'HINTS = {{"roster_id": "{cid}", ', 1))
p = f"{U}/art_src/cars/generated/hints/{src}.json"; d = json.load(open(p)); d["roster_id"] = cid; json.dump(d, open(p, "w"), indent=1)
subprocess.run([sys.executable, f"{SF}/tools/sf_look.py", src, look], check=True)
assert json.load(open(old))["source"]["author"]
p = f"{G}/tests/driver_test.gd"; t = open(p).read()
if f'"{look}"' not in t: open(p, "w").write(re.sub(r'(const FITTED := \[[^\]]*)\]', rf'\1, "{look}"]', t, count=1))
subprocess.run([sys.executable, f"{U}/tools/make_credits.py"], check=True)
