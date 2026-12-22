extends RefCounted
## Event rules on the race config (DESIGN.md sections 4A, 4B, 5, 5B, 6A),
## checked and applied at the grid by race/race.gd and race/race_manager.gd.
##
## Config keys (all optional):
##   "level_cap":   "common" | "rare" | "epic" | "legendary" | "odyssey"   ("" = none)
##   "drive_rule":  "any" | "wheels" | "hover"
##   "skills":      "on" | "off" | "pure" (off: Time attack's medal board) |
##                  "capped" (on, ranks capped at "skill_rank_cap", default 1)
##   "fairness":    "open" | "capped" (the level cap is enforced) | "balanced"
##                  (every car's stats scaled into the Epic band; skills kept)
##   "event_type":  "career" | "story" | "versus" | "local" | "daily" | "odyssey_trial" | "grudge"
##   "trial":       1..5 for an Odyssey trial; "event_id": any string (for event_result)
## A car above the cap or of the wrong drive type is refused with a reason and
## offered the loaner: one level below the cap, of the right drive type.

const Roster := preload("res://games/unleashed/roster/roster.gd")
const Balanced := preload("res://games/unleashed/versus/balanced.gd")
const LEVELS := ["common", "rare", "epic", "legendary", "odyssey"]
const UNDERDOG_STEP := 0.25
const UNDERDOG_MAX := 0.5
const LOANER_PAY := 0.8
## Banded stats and their key in levels.json.


static func roster() -> RefCounted:
	var r: RefCounted = Roster.shared()
	return r if r != null and bool(r.get("ok")) else null


static func level_rank(level_id: String) -> int:
	return LEVELS.find(level_id) + 1


## {ok, reason, loaner}: may this car start under these rules?
static func check(car_id: String, rules: Dictionary) -> Dictionary:
	var r := roster()
	if r == null or not bool(r.call("has_car", car_id)):
		return {"ok": true, "reason": "", "loaner": ""}
	var car: Dictionary = r.call("car", car_id)
	var name_ := str(car.get("name", car_id))
	var level := str(car.get("level", ""))
	var drive := str(car.get("drive_type", "wheels"))
	var cap := str(rules.get("level_cap", ""))
	var rule := str(rules.get("drive_rule", "any"))
	var fairness := str(rules.get("fairness", "capped"))
	if fairness != "open" and fairness != "balanced" and not cap.is_empty() and level_rank(level) > level_rank(cap):
		return {"ok": false, "loaner": loaner_for(rules),
				"reason": "%s is %s; this event allows %s or below." % [name_, level.capitalize(), cap.capitalize()]}
	if rule in ["wheels", "hover"] and drive != rule:
		return {"ok": false, "loaner": loaner_for(rules),
				"reason": "%s is a %s car; this event is %s only." % [name_, "hover" if drive == "hover" else "wheeled",
				"Hover" if rule == "hover" else "Wheels"]}
	return {"ok": true, "reason": "", "loaner": ""}


## A car one level below the cap of the right drive type ("" when none fits).
static func loaner_for(rules: Dictionary) -> String:
	var r := roster()
	if r == null:
		return ""
	var cap := str(rules.get("level_cap", "odyssey"))
	if cap.is_empty():
		cap = "odyssey"
	var want: String = LEVELS[maxi(level_rank(cap) - 2, 0)]
	var rule := str(rules.get("drive_rule", "any"))
	for lvl: String in [want, cap]:
		for id: String in r.call("cars_at_level", lvl):
			var drive := str((r.call("car", id) as Dictionary).get("drive_type", "wheels"))
			if rule == "any" or rule == drive:
				return id
	return ""


## Share of extra pay for bringing a car below the cap (+25% a level, at most +50%; none for a loaner).
static func underdog(car_id: String, rules: Dictionary, is_loaner: bool) -> float:
	var r := roster()
	var cap := str(rules.get("level_cap", ""))
	if r == null or is_loaner or cap.is_empty() or not bool(r.call("has_car", car_id)):
		return 0.0
	var below := level_rank(cap) - level_rank(str(r.call("level_of", car_id)))
	return clampf(below * UNDERDOG_STEP, 0.0, UNDERDOG_MAX)


## {skills_on, rank_cap}: what the skills setting means for a car.
static func skills_for(rules: Dictionary, mode: String) -> Dictionary:
	var skills := str(rules.get("skills", "pure" if mode == "time_attack" else "on"))
	match skills:
		"off", "pure":
			return {"skills_on": false, "rank_cap": 0, "board": "pure"}
		"capped":
			return {"skills_on": true, "rank_cap": maxi(1, int(rules.get("skill_rank_cap", 1))), "board": "open"}
	return {"skills_on": true, "rank_cap": 0, "board": "open"}


## The stats a car drives with under these rules: the roster's numbers, or
## for Balanced the baked table in versus/balanced.gd (every car within 0.5% of the Epic lap).
static func stats_for(car_id: String, rules: Dictionary) -> Dictionary:
	var r := roster()
	if r == null or not bool(r.call("has_car", car_id)):
		return {}
	var stats: Dictionary = r.call("car_stats", car_id)
	if str(rules.get("fairness", "")) != "balanced":
		return stats
	return Balanced.stats_for(car_id, stats)


## Writes stats onto a car node before it enters the tree (only names it has).
## Skills: the node's skills_enabled / skill_rank_cap when it has them, and
## always the metas "unleashed_skills_enabled" and "unleashed_skill_rank_cap"
## for S18's skill runner.
static func apply(node: Node, stats: Dictionary, skills: Dictionary) -> void:
	for key: String in stats:
		if not key in node:
			continue
		var v: Variant = stats[key]
		var have: Variant = node.get(key)
		if key == "level" and have is int:
			v = maxi(level_rank(str(v)) - 1, 0)
		elif have is Array and v is Array:
			v = (v as Array).duplicate()
		elif have != null and typeof(have) != typeof(v) and not (have is float and v is int):
			continue
		node.set(key, v)
	node.set_meta("unleashed_skills_enabled", bool(skills.get("skills_on", true)))
	node.set_meta("unleashed_skill_rank_cap", int(skills.get("rank_cap", 0)))
	if "skills_enabled" in node:
		node.set("skills_enabled", bool(skills.get("skills_on", true)))
	if "skill_rank_cap" in node:
		node.set("skill_rank_cap", int(skills.get("rank_cap", 0)))
