extends RefCounted
## The roster: 16 cars, five levels, the stat bands and the unlock conditions
## (DESIGN.md sections 4A, 4B, 6). Data in cars.json, levels.json, unlocks.json
## next to this file. Plain logic, no screens, no autoloads, no class_name.
##
##   const Roster := preload("res://games/unleashed/roster/roster.gd")
##   var r = Roster.shared()              # loaded and validated once
##   if not r.ok: push_error(r.error)     # plain words; the data is refused whole
##
## READ
##   r.ids() -> Array                      every car id, in file order
##   r.car(id) -> Dictionary               {} when unknown (a copy: edit freely)
##   r.level_of(id) / r.level(level_id)    level id ("rare") / the level record (band, tuning price)
##   r.car_stats(id) -> Dictionary         THE BENCHMARK HOOK: the car script's export names
##                                         (top_speed in m/s, launch_acceleration, tyre_grip,
##                                         brake_deceleration, car_mass) plus drive_type, level,
##                                         skills, and the extras (drift_tyre_grip, offroad_grip)
##   r.obtain(id) -> Dictionary            {route, buyable, coins, embers, unlock_id, text}
##   r.is_buyable(id) -> bool              true only for route "bought" (Blade, the starter, is owned)
##   r.ids_on_route(route) -> Array        "starter" | "bought" | "unlock" | "odyssey"
##   r.in_band(id) -> String               "" when every stat sits inside the level's band
##   r.lap_target(level_id) -> Dictionary  {pct, tol}: benchmark lap against Common, in percent
##   r.unlock_defs() -> Array              the four conditions (unlocks.json)
##   r.mastery_level(points) -> int        0 to 10, from the design's points table
##
## Loading:  Roster.shared()  |  Roster.load_dir(dir)  |  Roster.from_data(cars_doc, levels_doc, unlocks_doc)
## The last one is for tests that break one rule on purpose.

const Data := preload("res://games/unleashed/core/data.gd")

const DIR := "res://games/unleashed/roster/"
const ROUTES := ["starter", "bought", "unlock", "odyssey"]
const DRIVES := ["wheels", "hover"]
const UNLOCK_KINDS := ["count", "flag", "mastery", "set"]
const EPS := 0.000001

static var _shared: RefCounted = null

var ok := false
var error := "not loaded"
var _cars: Array = []
var _by_id := {}
var _levels := {}
var _level_order: Array = []
var _unlocks: Array = []
var _doc_levels := {}


## The roster of the running game, loaded and checked on first use.
static func shared() -> RefCounted:
	if _shared == null:
		_shared = load_dir(DIR)
	return _shared


static func drop_shared() -> void:
	_shared = null


static func load_dir(dir: String = DIR) -> RefCounted:
	var self_script: Script = load("res://games/unleashed/roster/roster.gd")
	var r: RefCounted = self_script.new()
	var docs: Array = []
	for file in ["cars.json", "levels.json", "unlocks.json"]:
		var res := Data.load_json(dir.path_join(file))
		if not res.ok:
			r.error = res.error
			return r
		docs.append(res.data)
	r._load_docs(docs[0], docs[1], docs[2])
	return r


## Builds from already parsed documents (use Data.ints_restored on JSON you parsed yourself).
static func from_data(cars_doc: Variant, levels_doc: Variant, unlocks_doc: Variant) -> RefCounted:
	var self_script: Script = load("res://games/unleashed/roster/roster.gd")
	var r: RefCounted = self_script.new()
	r._load_docs(cars_doc, levels_doc, unlocks_doc)
	return r


func _load_docs(cars_doc: Variant, levels_doc: Variant, unlocks_doc: Variant) -> void:
	ok = false
	var problem := _build(cars_doc, levels_doc, unlocks_doc)
	if problem.is_empty():
		ok = true
		error = ""
	else:
		error = problem
		_cars = []
		_by_id = {}
		_unlocks = []


# ---------- read ----------

func ids() -> Array:
	var out: Array = []
	for c: Dictionary in _cars:
		out.append(c["id"])
	return out


func car(id: String) -> Dictionary:
	return (_by_id[id] as Dictionary).duplicate(true) if _by_id.has(id) else {}


func has_car(id: String) -> bool:
	return _by_id.has(id)


func level_ids() -> Array:
	return _level_order.duplicate()


func level(level_id: String) -> Dictionary:
	return (_levels[level_id] as Dictionary).duplicate(true) if _levels.has(level_id) else {}


func level_of(id: String) -> String:
	return String(_by_id[id]["level"]) if _by_id.has(id) else ""


func cars_at_level(level_id: String) -> Array:
	var out: Array = []
	for c: Dictionary in _cars:
		if c["level"] == level_id:
			out.append(c["id"])
	return out


func ids_on_route(route: String) -> Array:
	var out: Array = []
	for c: Dictionary in _cars:
		if c["route"] == route:
			out.append(c["id"])
	return out


func route_of(id: String) -> String:
	return String(_by_id[id]["route"]) if _by_id.has(id) else ""


func is_hover(id: String) -> bool:
	return _by_id.has(id) and bool(_by_id[id]["hover"])


func is_buyable(id: String) -> bool:
	return route_of(id) == "bought"


## How a car is obtained. "buyable" is true only for bought cars; the unlock text is what
## the garage shows ("Win 5 Knockout events at Pro or Legend"); Odyssey cars say where.
func obtain(id: String) -> Dictionary:
	if not _by_id.has(id):
		return {"route": "", "buyable": false, "coins": 0, "embers": 0, "unlock_id": "", "text": "unknown car"}
	var c: Dictionary = _by_id[id]
	var route: String = c["route"]
	var price: Variant = c["price"]
	var out := {"route": route, "buyable": route == "bought", "coins": 0, "embers": 0, "unlock_id": "", "text": ""}
	if price is Dictionary:
		out["coins"] = int(price["coins"])
		out["embers"] = int(price["embers"])
	match route:
		"starter":
			out["text"] = "Your starter car"
		"bought":
			out["text"] = "%d coins and a %d Ember licence" % [out["coins"], out["embers"]]
		"unlock":
			out["unlock_id"] = String(c["unlock_id"])
			for u: Dictionary in _unlocks:
				if u["id"] == c["unlock_id"]:
					out["text"] = String(u["text"])
		"odyssey":
			out["text"] = "Finish all five trials of its Odyssey Window"
	return out


## The benchmark hook. Keys equal the car script's export names (scripts/car.gd) so a car can
## apply them directly. Speeds in m/s. {} for an unknown car.
func car_stats(id: String) -> Dictionary:
	if not _by_id.has(id):
		return {}
	var c: Dictionary = _by_id[id]
	var s: Dictionary = c["stats"]
	var out := {
		"top_speed": float(s["top_kmh"]) / 3.6,
		"launch_acceleration": float(s["launch"]),
		"tyre_grip": float(s["grip"]),
		"brake_deceleration": float(s["brake"]),
		"car_mass": float(s["mass_kg"]),
		"drive_type": String(c["drive_type"]),
		"level": String(c["level"]),
		"skills": (c["skills"] as Array).duplicate(),
	}
	if c.has("extras"):
		for k: String in c["extras"]:
			out[k] = c["extras"][k]
	return out


## "" when every stat of the car sits inside its level's band (hover cars: grip and brake
## bands are scaled), else the first problem in words.
func in_band(id: String) -> String:
	if not _by_id.has(id):
		return "unknown car " + id
	return _band_problem(_by_id[id])


func lap_target(level_id: String) -> Dictionary:
	if not _levels.has(level_id):
		return {}
	var l: Dictionary = _levels[level_id]
	return {"pct": float(l["lap_pct"]), "tol": float(l["lap_tol"])}


## The benchmark lap check, given the car's lap time and the reference Common lap time (both
## seconds, from the S2 autopilot on Saltline Causeway). "" when on target, else words.
## The driving side is pending: see tests/roster_test.gd, which calls this with a stand in.
func lap_problem(id: String, lap_seconds: float, reference_seconds: float) -> String:
	if not _by_id.has(id) or reference_seconds <= 0.0 or lap_seconds <= 0.0:
		return "lap check needs a known car and positive times"
	var t := lap_target(level_of(id))
	var pct := lap_seconds / reference_seconds * 100.0
	if absf(pct - float(t["pct"])) > float(t["tol"]) + EPS:
		return "%s lap is %.2f%% of the reference, target %.1f%% +/- %.1f" % [id, pct, float(t["pct"]), float(t["tol"])]
	return ""


func unlock_defs() -> Array:
	return _unlocks.duplicate(true)


func unlock_for_car(id: String) -> Dictionary:
	for u: Dictionary in _unlocks:
		if u["car"] == id:
			return u.duplicate(true)
	return {}


func mastery_points() -> Array:
	return (_doc_levels.get("mastery_points", []) as Array).duplicate()


## Mastery level 0 to 10 for a car's points.
func mastery_level(points: int) -> int:
	var n := 0
	for need: int in _doc_levels.get("mastery_points", []):
		if points >= need:
			n += 1
	return n


func skill_info(skill_id: String) -> Dictionary:
	return ((_doc_levels.get("skill_catalog", {}) as Dictionary).get(skill_id, {}) as Dictionary).duplicate()


# ---------- validation (the loader refuses bad data with a plain message) ----------

func _build(cars_doc: Variant, levels_doc: Variant, unlocks_doc: Variant) -> String:
	var p := _check_levels(levels_doc)
	if not p.is_empty():
		return "levels.json: " + p
	p = _check_unlocks_shape(unlocks_doc)
	if not p.is_empty():
		return "unlocks.json: " + p
	p = Data.check_schema(cars_doc, {"format": TYPE_INT, "cars": TYPE_ARRAY})
	if not p.is_empty():
		return "cars.json: " + p
	var cars: Array = cars_doc["cars"]
	var ids_seen := {}
	var names_seen := {}
	var by_level := {}
	var by_level_route := {}
	var hover_levels := 0
	for i in cars.size():
		var c: Variant = cars[i]
		p = _check_car_shape(c)
		if not p.is_empty():
			return "cars.json, car %d: %s" % [i + 1, p]
		var id: String = c["id"]
		var tag := "car \"%s\"" % id
		if not _valid_id(id):
			return "cars.json, %s: id must be lowercase letters, digits and underscores, starting with a letter" % tag
		if ids_seen.has(id):
			return "cars.json: id \"%s\" is used twice" % id
		ids_seen[id] = true
		var nm := String(c["name"]).strip_edges()
		if nm.is_empty() or names_seen.has(nm.to_lower()):
			return "cars.json, %s: name is empty or used twice" % tag
		names_seen[nm.to_lower()] = true
		var lv: String = c["level"]
		if not _levels.has(lv):
			return "cars.json, %s: unknown level \"%s\"" % [tag, lv]
		if not DRIVES.has(c["drive_type"]):
			return "cars.json, %s: drive_type must be wheels or hover" % tag
		if bool(c["hover"]) != (c["drive_type"] == "hover"):
			return "cars.json, %s: the hover flag must be true exactly for hover cars" % tag
		if c["drive_type"] == "hover":
			hover_levels += 1
			if lv == "common":
				return "cars.json, %s: hover cars start at Rare (section 4C)" % tag
		var route: String = c["route"]
		if not ROUTES.has(route):
			return "cars.json, %s: route \"%s\" is not one of %s" % [tag, route, ", ".join(ROUTES)]
		by_level[lv] = int(by_level.get(lv, 0)) + 1
		if not by_level_route.has(lv):
			by_level_route[lv] = {}
		by_level_route[lv][route] = int(by_level_route[lv].get(route, 0)) + 1
		p = _check_skills(c)
		if not p.is_empty():
			return "cars.json, %s: %s" % [tag, p]
		p = _check_price_and_unlock(c)
		if not p.is_empty():
			return "cars.json, %s: %s" % [tag, p]
		p = _band_problem(c)
		if not p.is_empty():
			return "cars.json, %s: %s" % [tag, p]
	for lv: String in _level_order:
		var want: Dictionary = _levels[lv]
		if int(by_level.get(lv, 0)) != int(want["cars"]):
			return "level %s should hold %d cars but cars.json has %d" % [lv, int(want["cars"]), int(by_level.get(lv, 0))]
		var routes_have: Dictionary = by_level_route.get(lv, {})
		var routes_want: Dictionary = want["routes"]
		for r: String in ROUTES:
			if int(routes_have.get(r, 0)) != int(routes_want.get(r, 0)):
				return "level %s should have %d \"%s\" cars but has %d" % [lv, int(routes_want.get(r, 0)), r, int(routes_have.get(r, 0))]
	# Unlock conditions and unlock only cars match one to one.
	var unlock_ids := {}
	for u: Dictionary in _unlocks:
		unlock_ids[u["id"]] = u
	var claimed := {}
	for c: Dictionary in cars:
		if c["route"] == "unlock":
			var uid := String(c["unlock_id"])
			if not unlock_ids.has(uid):
				return "car \"%s\" names unlock \"%s\" which unlocks.json does not have" % [c["id"], uid]
			if unlock_ids[uid]["car"] != c["id"]:
				return "unlock \"%s\" belongs to car \"%s\", not \"%s\"" % [uid, unlock_ids[uid]["car"], c["id"]]
			claimed[uid] = true
	for uid: String in unlock_ids:
		if not claimed.has(uid):
			return "unlock \"%s\" points at a car that is not on the unlock route" % uid
	_cars = cars.duplicate(true)
	_by_id = {}
	for c: Dictionary in _cars:
		_by_id[c["id"]] = c
	return ""


func _valid_id(id: String) -> bool:
	if id.is_empty() or id.length() > 24:
		return false
	var first := id.unicode_at(0)
	if first < 97 or first > 122:
		return false
	for i in id.length():
		var ch := id.unicode_at(i)
		if not ((ch >= 97 and ch <= 122) or (ch >= 48 and ch <= 57) or ch == 95):
			return false
	return true


func _check_car_shape(c: Variant) -> String:
	var p := Data.check_schema(c, {
		"id": TYPE_STRING, "name": TYPE_STRING, "level": TYPE_STRING, "drive_type": TYPE_STRING,
		"hover": TYPE_BOOL, "archetype": TYPE_STRING, "stats": TYPE_DICTIONARY, "skills": TYPE_ARRAY,
		"route": TYPE_STRING, "look?": TYPE_STRING, "extras?": TYPE_DICTIONARY})
	if not p.is_empty():
		return p
	var d: Dictionary = c
	if not d.has("price") or not (d["price"] == null or d["price"] is Dictionary):
		return "price must be an object or null"
	if not d.has("unlock_id") or not (d["unlock_id"] == null or d["unlock_id"] is String):
		return "unlock_id must be a string or null"
	return Data.check_schema(d["stats"], {
		"top_kmh": TYPE_FLOAT, "launch": TYPE_FLOAT, "grip": TYPE_FLOAT, "brake": TYPE_FLOAT, "mass_kg": TYPE_FLOAT})


func _check_skills(c: Dictionary) -> String:
	var level_rec: Dictionary = _levels[c["level"]]
	var skills: Array = c["skills"]
	if skills.size() != int(level_rec["skills"]):
		return "a %s car has exactly %d skill(s) but this one lists %d" % [level_rec["name"], int(level_rec["skills"]), skills.size()]
	var catalog: Dictionary = _doc_levels["skill_catalog"]
	var seen := {}
	for s: Variant in skills:
		if typeof(s) != TYPE_STRING or not catalog.has(s):
			return "unknown skill \"%s\"" % str(s)
		if seen.has(s):
			return "skill \"%s\" listed twice" % s
		seen[s] = true
	if skills.size() == 2:
		var a: Dictionary = catalog[skills[0]]
		var b: Dictionary = catalog[skills[1]]
		if a["kind"] == b["kind"]:
			return "an Odyssey pair is one passive and one triggered skill"
		if a["family"] == b["family"]:
			return "an Odyssey pair uses two different families"
		if a["family"] == "charge" and b["family"] == "charge":
			return "an Odyssey pair never holds two Charge skills"
		for pair: Array in _doc_levels["banned_pairs"]:
			if (pair[0] == skills[0] and pair[1] == skills[1]) or (pair[0] == skills[1] and pair[1] == skills[0]):
				return "the pair %s and %s is banned" % [skills[0], skills[1]]
	var triggered := 0
	for s: String in skills:
		if catalog[s]["kind"] == "triggered":
			triggered += 1
	if triggered > 1:
		return "a car has at most one triggered skill"
	return ""


func _check_price_and_unlock(c: Dictionary) -> String:
	var route: String = c["route"]
	var price: Variant = c["price"]
	var uid: Variant = c["unlock_id"]
	match route:
		"starter":
			if not (price is Dictionary) or int(price.get("coins", -1)) != 0 or int(price.get("embers", -1)) != 0:
				return "the starter is free: price must be 0 coins and 0 Embers"
			if uid != null:
				return "the starter has no unlock"
		"bought":
			if not (price is Dictionary):
				return "a bought car needs a price"
			var p := Data.check_schema(price, {"coins": TYPE_INT, "embers": TYPE_INT})
			if not p.is_empty():
				return "price: " + p
			if int(price["coins"]) <= 0 or int(price["embers"]) <= 0:
				return "a bought car costs coins and an Ember licence (money never skips the grind)"
			if uid != null:
				return "a bought car has no unlock"
		"unlock":
			if price != null:
				return "an unlock only car has no price"
			if uid == null or String(uid).is_empty():
				return "an unlock only car names its unlock"
		"odyssey":
			if price != null:
				return "an Odyssey car has no price"
			if uid != null:
				return "an Odyssey car has no unlock condition"
	return ""


func _band_problem(c: Dictionary) -> String:
	if not _levels.has(c["level"]):
		return "unknown level"
	var l: Dictionary = _levels[c["level"]]
	var s: Dictionary = c["stats"]
	var hover: bool = c["drive_type"] == "hover"
	var grip_scale := float(_doc_levels["hover_grip_scale"]) if hover else 1.0
	var brake_scale := float(_doc_levels["hover_brake_scale"]) if hover else 1.0
	var checks := [
		["top_kmh", l["top_kmh"], 1.0],
		["launch", l["launch"], 1.0],
		["grip", l["grip"], grip_scale],
		["brake", l["brake"], brake_scale],
	]
	for chk: Array in checks:
		var lo := float(chk[1][0]) * float(chk[2])
		var hi := float(chk[1][1]) * float(chk[2])
		var v := float(s[chk[0]])
		if v < lo - EPS or v > hi + EPS:
			return "%s %s is outside the %s band %s to %s" % [chk[0], str(v), l["name"], str(snappedf(lo, 0.0001)), str(snappedf(hi, 0.0001))]
	var mass: Array = _doc_levels["hover_mass_kg"] if hover else _doc_levels["mass_kg"]
	var m := float(s["mass_kg"])
	if m < float(mass[0]) or m > float(mass[1]):
		return "mass_kg %s is outside %s to %s" % [str(m), str(mass[0]), str(mass[1])]
	return ""


func _range_problem(v: Variant, what: String) -> String:
	if not (v is Array) or (v as Array).size() != 2:
		return "%s must be two numbers [low, high]" % what
	for n: Variant in v:
		if typeof(n) != TYPE_INT and typeof(n) != TYPE_FLOAT:
			return "%s must be two numbers [low, high]" % what
	if float(v[0]) > float(v[1]):
		return "%s has low above high" % what
	return ""


func _check_levels(doc: Variant) -> String:
	var p := Data.check_schema(doc, {
		"format": TYPE_INT, "order": TYPE_ARRAY, "hover_grip_scale": TYPE_FLOAT, "hover_brake_scale": TYPE_FLOAT,
		"mass_kg": TYPE_ARRAY, "hover_mass_kg": TYPE_ARRAY, "levels": TYPE_DICTIONARY, "mastery_points": TYPE_ARRAY,
		"skill_catalog": TYPE_DICTIONARY, "banned_pairs": TYPE_ARRAY})
	if not p.is_empty():
		return p
	var d: Dictionary = doc
	p = _range_problem(d["mass_kg"], "mass_kg")
	if not p.is_empty():
		return p
	p = _range_problem(d["hover_mass_kg"], "hover_mass_kg")
	if not p.is_empty():
		return p
	var order: Array = d["order"]
	if order.is_empty():
		return "order is empty"
	var lv_doc: Dictionary = d["levels"]
	var last_rank := 0
	for id: Variant in order:
		if typeof(id) != TYPE_STRING or not lv_doc.has(id):
			return "order names a level that is not defined: %s" % str(id)
		var l: Variant = lv_doc[id]
		p = Data.check_schema(l, {
			"name": TYPE_STRING, "rank": TYPE_INT, "cars": TYPE_INT, "top_kmh": TYPE_ARRAY, "launch": TYPE_ARRAY,
			"grip": TYPE_ARRAY, "brake": TYPE_ARRAY, "lap_pct": TYPE_FLOAT, "lap_tol": TYPE_FLOAT,
			"skills": TYPE_INT, "tuning_embers": TYPE_INT, "routes": TYPE_DICTIONARY})
		if not p.is_empty():
			return "level %s: %s" % [id, p]
		for band: String in ["top_kmh", "launch", "grip", "brake"]:
			p = _range_problem(l[band], "level %s %s" % [id, band])
			if not p.is_empty():
				return p
		if int(l["rank"]) <= last_rank:
			return "level ranks must rise in order"
		last_rank = int(l["rank"])
		var route_total := 0
		for r: String in l["routes"]:
			if not ROUTES.has(r):
				return "level %s lists an unknown route %s" % [id, r]
			route_total += int(l["routes"][r])
		if route_total != int(l["cars"]):
			return "level %s: its routes add up to %d but it holds %d cars" % [id, route_total, int(l["cars"])]
	for i in range(1, order.size()):
		var a: Dictionary = lv_doc[order[i - 1]]
		var b: Dictionary = lv_doc[order[i]]
		if float(b["top_kmh"][0]) < float(a["top_kmh"][0]) or float(b["lap_pct"]) > float(a["lap_pct"]):
			return "bands must climb from %s to %s" % [order[i - 1], order[i]]
	if (d["mastery_points"] as Array).size() != 10:
		return "mastery_points needs 10 levels"
	var prev := 0
	for n: Variant in d["mastery_points"]:
		if typeof(n) != TYPE_INT or int(n) <= prev:
			return "mastery_points must be rising whole numbers"
		prev = int(n)
	for sid: String in d["skill_catalog"]:
		p = Data.check_schema(d["skill_catalog"][sid], {"kind": TYPE_STRING, "family": TYPE_STRING})
		if not p.is_empty():
			return "skill %s: %s" % [sid, p]
		if not ["passive", "triggered"].has(d["skill_catalog"][sid]["kind"]) \
				or not ["charge", "movement", "contact"].has(d["skill_catalog"][sid]["family"]):
			return "skill %s has an unknown kind or family" % sid
	for pair: Variant in d["banned_pairs"]:
		if not (pair is Array) or (pair as Array).size() != 2:
			return "banned_pairs holds pairs of two skill ids"
	_doc_levels = d.duplicate(true)
	_levels = {}
	for id: String in order:
		_levels[id] = lv_doc[id].duplicate(true)
	_level_order = order.duplicate()
	return ""


func _check_unlocks_shape(doc: Variant) -> String:
	var p := Data.check_schema(doc, {"format": TYPE_INT, "unlocks": TYPE_ARRAY})
	if not p.is_empty():
		return p
	var seen := {}
	for u: Variant in doc["unlocks"]:
		p = Data.check_schema(u, {
			"id": TYPE_STRING, "car": TYPE_STRING, "kind": TYPE_STRING, "target": TYPE_INT,
			"signal": TYPE_STRING, "text": TYPE_STRING, "counter?": TYPE_STRING, "flag?": TYPE_STRING})
		if not p.is_empty():
			return p
		if seen.has(u["id"]):
			return "unlock \"%s\" is listed twice" % u["id"]
		seen[u["id"]] = true
		if not UNLOCK_KINDS.has(u["kind"]):
			return "unlock \"%s\" has an unknown kind" % u["id"]
		if int(u["target"]) < 1:
			return "unlock \"%s\" needs a target of at least 1" % u["id"]
		if u["kind"] != "flag" and not u.has("counter"):
			return "unlock \"%s\" needs a counter name" % u["id"]
		if u["kind"] == "flag" and not u.has("flag"):
			return "unlock \"%s\" needs a flag name" % u["id"]
	_unlocks = (doc["unlocks"] as Array).duplicate(true)
	return ""
