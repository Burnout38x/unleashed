extends RefCounted
## Balanced scaling (DESIGN.md 5B, S22): every car's four banded stats moved
## into the Epic band, keeping each car's shape (where each stat sits inside its
## own level's band), then trimmed together along the band until the benchmark
## lap (balance/balance_model.gd, the Saltline lap every level is tuned by) lands
## on the Epic target. Mass, skills, drive type and the hover extras are kept.
## Hover cars are judged with the water lane credit, as the balance model judges them.
##
## The numbers are baked into versus/balanced.json by versus/bake_balanced.gd
## (run it again after any change to cars.json or levels.json; tests/versus_test.gd
## fails on a stale table). Reading is a lookup: no model runs in a race.
##
##   Balanced.stats_for(car_id, base_stats) -> base_stats with the four banded
##       stats replaced (car_stats key names and units) and "balanced": true.

const Roster := preload("res://games/unleashed/roster/roster.gd")
const PATH := "res://games/unleashed/versus/balanced.json"
const LEVELS_PATH := "res://games/unleashed/roster/levels.json"
## Banded stat: car_stats key, cars.json key, levels.json band key, unit divisor.
const STATS := [
	["top_speed", "top_kmh", "top_kmh", 3.6],
	["launch_acceleration", "launch", "launch", 1.0],
	["tyre_grip", "grip", "grip", 1.0],
	["brake_deceleration", "brake", "brake", 1.0],
]
const TARGET_LEVEL := "epic"
static var _table: Dictionary = {}


static func table() -> Dictionary:
	if _table.is_empty():
		var f := FileAccess.open(PATH, FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				_table = parsed
	return _table


static func reset() -> void:
	_table = {}


## base: Roster.car_stats(id) (or EventRules.stats_for(id, {}))
static func stats_for(car_id: String, base: Dictionary) -> Dictionary:
	var row: Variant = (table().get("cars", {}) as Dictionary).get(car_id)
	if not (row is Dictionary):
		return base
	var out := base.duplicate()
	for s: Array in STATS:
		if (row as Dictionary).has(s[1]):
			out[s[0]] = float((row as Dictionary)[s[1]]) / float(s[3])
	out["balanced"] = true
	return out


## A signature of the data the table was baked from.
static func signature(roster: RefCounted) -> String:
	var parts: Array = []
	for id: String in roster.call("ids"):
		var c: Dictionary = roster.call("car", id)
		parts.append("%s:%s:%s" % [id, c["level"], JSON.stringify(c["stats"])])
	parts.append(FileAccess.get_file_as_string(LEVELS_PATH))
	return str(" ".join(parts).hash())


## Where each banded stat of a car sits inside its own level's band, 0..1, and the
## Epic band's low and high for it (a hover car's grip and brake: low scaled, high the wheeled top).
static func positions(roster: RefCounted, id: String, hover_scales: Dictionary) -> Dictionary:
	var car: Dictionary = roster.call("car", id)
	var own: Dictionary = roster.call("level", str(car["level"]))
	var epic: Dictionary = roster.call("level", TARGET_LEVEL)
	var hover := str(car["drive_type"]) == "hover"
	var out := {}
	for s: Array in STATS:
		var key: String = s[2]
		var scale := 1.0
		if hover and key == "grip":
			scale = float(hover_scales["grip"])
		elif hover and key == "brake":
			scale = float(hover_scales["brake"])
		var lo := float(own[key][0]) * scale
		var hi := float(own[key][1]) * scale
		var t := clampf((float((car["stats"] as Dictionary)[s[1]]) - lo) / maxf(hi - lo, 0.0001), 0.0, 1.0)
		# A hover car's grip and brake may rise to the wheeled Epic top: the benchmark lap
		# has no water lanes, so inside the hover band alone no hover car could reach the target.
		out[s[1]] = {"t": t, "lo": float(epic[key][0]) * scale, "hi": float(epic[key][1])}
	return out


static func stats_at(pos: Dictionary, shift: float) -> Dictionary:
	var out := {}
	for k: String in pos:
		var p: Dictionary = pos[k]
		var v := lerpf(float(p["lo"]), float(p["hi"]), clampf(float(p["t"]) + shift, 0.0, 1.0))
		out[k] = snappedf(v, {"top_kmh": 0.1, "launch": 0.01, "grip": 0.001, "brake": 0.01}[k])
	return out


## Benchmark lap of a stat set as a percentage of the reference car's lap, hover cars after the water lane credit.
static func benchmark_pct(model: RefCounted, stats: Dictionary, hover: bool) -> float:
	var ref: float = model.call("car_lap", str(model.get("cfg")["lap"]["reference_car"]))
	var lap: float = model.call("lap_seconds", stats)
	if hover:
		lap -= float(model.get("cfg")["lap"]["hover_lane_s"])
	return 100.0 * lap / ref


static func target_pct(roster: RefCounted) -> float:
	return float((roster.call("lap_target", TARGET_LEVEL) as Dictionary)["pct"])


## The whole table, from the roster and the model (about a second).
static func bake(model: RefCounted) -> Dictionary:
	var roster: RefCounted = model.get("roster")
	var doc := FileAccess.get_file_as_string(LEVELS_PATH)
	var levels: Dictionary = JSON.parse_string(doc)
	var scales := {"grip": float(levels.get("hover_grip_scale", 0.92)), "brake": float(levels.get("hover_brake_scale", 0.88))}
	var target := target_pct(roster)
	var cars := {}
	for id: String in roster.call("ids"):
		var hover := str((roster.call("car", id) as Dictionary)["drive_type"]) == "hover"
		var pos := positions(roster, id, scales)
		var lo := -1.0
		var hi := 1.0
		for _i in 22:
			var mid := (lo + hi) * 0.5
			# More shift is a faster lap, so a lap over the target needs more.
			if benchmark_pct(model, stats_at(pos, mid), hover) > target:
				lo = mid
			else:
				hi = mid
		var s := stats_at(pos, (lo + hi) * 0.5)
		cars[id] = s
	return {"format": 1, "target_level": TARGET_LEVEL, "target_pct": target, "signature": signature(roster), "cars": cars}
