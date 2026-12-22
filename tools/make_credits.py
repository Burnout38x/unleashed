#!/usr/bin/env python3
"""Writes games/unleashed/ui/credits.json, what the game shows under Settings, About, Credits.

Run it whenever CREDITS.md, a sound's licence or a ready made car changes: python3 tools/make_credits.py
Sources: CREDITS.md (recorded sounds, songs), art_src/cars/sketchfab/credits.json (cars; only the ones
cars/look_map.json really draws), and the font licences. tests/credits_test.gd fails when the file is stale.
"""
import json, os, re
U = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
G = os.path.join(U, "games", "unleashed")
md = open(os.path.join(U, "CREDITS.md"), encoding="utf-8").read()
cars = json.load(open(os.path.join(U, "art_src", "cars", "sketchfab", "credits.json")))
drawn = {v["look"] for v in json.load(open(os.path.join(G, "cars", "look_map.json")))["looks"].values()}
names = {c["id"]: c["name"] for c in json.load(open(os.path.join(G, "roster", "cars.json")))["cars"]}
out = {"groups": []}
rows = [{"text": "%s: \"%s\" by %s. %s. Changed for this game." % (names[k[:-3]], v["title"], v["author"], v["licence"]), "url": v["url"], "look": "sf_" + k[:-3]}
        for k, v in cars.items() if isinstance(v, dict) and "sf_" + k[:-3] in drawn]
out["groups"].append({"title": "Car models", "rows": rows})
seen = {}
for title, who, url, lic, lurl in re.findall(r'"([^"|]+)" by ([^(|]+?) \((https://freesound\.org/[^)]+)\), licensed under (CC BY [0-9.]+): (https://creativecommons\.org/\S+?/)(?=[\s;|.])', md):
    seen.setdefault(url, {"text": "\"%s\" by %s. %s (%s). Cut, levelled and looped for this game." % (title, who, lic, lurl), "url": url})
out["groups"].append({"title": "Recorded sounds", "rows": sorted(seen.values(), key=lambda r: r["text"].lower())})
songs = []
for l in md.splitlines():
    m = re.match(r'\| Song "([^"]+)" \(([^,)]+)', l)
    if m:
        lic = re.search(r"YuE weights are CC BY NC \(non commercial\)\. Personal use needs the creator's permission\. Which licence governs is unverified\.", l)
        songs.append({"text": "\"%s\" (%s). Made with YuE from original lyrics. %s" % (m[1], m[2], lic[0] if lic else "")})
out["groups"].append({"title": "Songs", "rows": songs})
out["groups"].append({"title": "Typefaces", "rows": [
    {"text": "Inter by The Inter Project Authors. SIL Open Font Licence 1.1.", "url": "https://github.com/rsms/inter"},
    {"text": "Barlow Condensed by The Barlow Project Authors. SIL Open Font Licence 1.1.", "url": "https://github.com/jpt/barlow"}]})
out["groups"].append({"title": "Engine", "rows": [{"text": "Made with Godot Engine by its contributors. MIT licence.", "url": "https://godotengine.org/license"}]})
p = os.path.join(G, "ui", "credits.json")
open(p, "w", encoding="utf-8").write(json.dumps(out, indent=1, ensure_ascii=False) + "\n")
print("credits:", {g["title"]: len(g["rows"]) for g in out["groups"]})
