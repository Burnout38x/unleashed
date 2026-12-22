extends RefCounted
## Skill definitions (DESIGN.md section 4B), read from skills.json next to this
## file: id, name, passive or triggered, family, cost in cells, cooldown and
## every number at Rank I and Rank III. Rank II is worked out here: a triggered
## skill's cooldown is cut by 15%; a passive's numbers sit halfway to Rank III.
##
##   const Defs := preload("res://games/unleashed/skills/skill_defs.gd")
##   var d := Defs.shared()
##   d.resolve("phase_step", 3)  -> {"id", "name", "kind", "family", "cost", "cooldown", "distance", ...}
##   d.pair_problem("echo_charge", "ion_lance") -> "" when allowed, else why not
##
## Pure data and maths: no nodes, no autoloads.

const Data := preload("res://games/unleashed/core/data.gd")
const PATH := "res://games/unleashed/skills/skills.json"

## Ids of the ten launch skills, in the design's table order.
const LAUNCH := ["afterglow", "late_apex", "phase_step", "bulwark", "overdrive", "updraft", "echo_charge", "ion_lance", "ghostline", "slingshot"]
## Script of each skill's behaviour.
const KIND_DIR := "res://games/unleashed/skills/kinds/"

static var _shared: RefCounted = null

var ok := false
var error := ""
var doc: Dictionary = {}


static func shared() -> RefCounted:
	if _shared == null:
		_shared = new()
		_shared.load_file(PATH)
	return _shared


func load_file(path: String) -> void:
	var r := Data.load_json(path)
	if not r.ok:
		error = r.error
		return
	doc = r.data
	error = _validate()
	ok = error.is_empty()


func has(id: String) -> bool:
	return (doc.get("skills", {}) as Dictionary).has(id)


func raw(id: String) -> Dictionary:
	return (doc.get("skills", {}) as Dictionary).get(id, {})


func enabled(id: String) -> bool:
	return has(id) and bool(raw(id).get("enabled", false))


func tell_time() -> float:
	return float(doc.get("tell_time", 0.2))


func base_rule(key: String) -> float:
	return float((doc.get("base_rules", {}) as Dictionary).get(key, 0.0))


func difficulty(level: String) -> Dictionary:
	var all: Dictionary = doc.get("difficulty", {})
	return all.get(level, all.get("pro", {}))


func cap(key: String) -> float:
	return float((doc.get("caps", {}) as Dictionary).get(key, 0.0))


## Every number of a skill at a rank (1 to 3), flattened into one dictionary.
func resolve(id: String, rank: int = 1) -> Dictionary:
	var s := raw(id)
	if s.is_empty():
		return {}
	rank = clampi(rank, 1, 3)
	var out := {
		"id": id, "name": s.get("name", id), "kind": s.get("kind", "passive"), "family": s.get("family", ""),
		"cost": float(s.get("cost", 0)), "rank": rank, "enabled": bool(s.get("enabled", false)),
		"immune": (s.get("immune", []) as Array).duplicate(), "clears": (s.get("clears", []) as Array).duplicate(),
	}
	var cd: Array = s.get("cooldown", [0, 0])
	var cd1 := float(cd[0])
	var cut := 1.0 - float(doc.get("rank2_cooldown_cut", 0.15))
	var cd2 := cd1 * cut
	# Rank III gives its own cooldown when it differs from Rank I; otherwise Rank II's cut stays.
	var cd3 := float(cd[1]) if float(cd[1]) != cd1 else cd2
	out["cooldown"] = [cd1, cd2, cd3][rank - 1]
	var triggered: bool = out["kind"] == "triggered"
	for key: String in (s.get("values", {}) as Dictionary):
		var pair: Array = s["values"][key]
		var a := float(pair[0])
		var b := float(pair[1])
		var v := a
		if rank == 3:
			v = b
		elif rank == 2 and not triggered:
			v = (a + b) * 0.5
		out[key] = v
	return out


func kind_script(id: String) -> Script:
	var path := KIND_DIR + id + ".gd"
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Script


## "" when this car may carry these skills together (DESIGN.md section 4B), else why not.
func set_problem(ids: Array) -> String:
	if ids.size() > int((doc.get("pair_rules", {}) as Dictionary).get("max_skills", 2)):
		return "at most two skills on a car"
	for id: String in ids:
		if not has(id):
			return "unknown skill " + id
		if not enabled(id):
			return id + " is held back"
	if ids.size() == 2:
		return pair_problem(ids[0], ids[1])
	return ""


## "" when a and b form an allowed Odyssey pair, else the rule they break.
func pair_problem(a: String, b: String) -> String:
	for banned: Array in (doc.get("pair_rules", {}) as Dictionary).get("banned", []):
		if (banned[0] == a and banned[1] == b) or (banned[0] == b and banned[1] == a):
			return "%s with %s is a banned pair" % [a, b]
	var ra := raw(a)
	var rb := raw(b)
	if ra.get("family") == "charge" and rb.get("family") == "charge":
		return "never two Charge family skills"
	if ra.get("family") == rb.get("family"):
		return "a pair must come from different families"
	var kinds := [ra.get("kind"), rb.get("kind")]
	if not ("passive" in kinds and "triggered" in kinds):
		return "a pair is one passive and one triggered skill (one Skill button)"
	return ""


func _validate() -> String:
	var skills: Dictionary = doc.get("skills", {})
	for id in LAUNCH:
		if not skills.has(id):
			return "skills.json lacks " + id
	for id: String in skills:
		var s: Dictionary = skills[id]
		var problem := Data.check_schema(s, {"name": TYPE_STRING, "kind": TYPE_STRING, "family": TYPE_STRING,
				"enabled": TYPE_BOOL, "cost": TYPE_FLOAT, "cooldown": TYPE_ARRAY, "values": TYPE_DICTIONARY})
		if not problem.is_empty():
			return id + ": " + problem
		if not (s["kind"] in ["passive", "triggered"]):
			return id + ": kind must be passive or triggered"
		if s["kind"] == "triggered" and (float(s["cost"]) != 1.0 or float(s["cooldown"][0]) <= 0.0):
			return id + ": a triggered skill costs 1 cell and has a cooldown"
		if s["kind"] == "passive" and float(s["cost"]) != 0.0:
			return id + ": a passive skill costs nothing"
	return ""
