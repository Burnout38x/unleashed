extends RefCounted
## What a versus or local race pays (DESIGN.md 5B), through economy/economy.gd.
##   Versus, My garage, not Balanced: half of the career payout, mastery and feats; no stars.
##   Versus, Showroom or Balanced: nothing (no mastery, no feats).
##   Local: nothing and no feats, but the host's car gains mastery.
## The economy does the money (source_scale); this file says which context a race
## has and which extras are paid, so the menus and the lead call one function.

const Rules := preload("res://games/unleashed/versus/versus_rules.gd")


## The economy's ctx for a race config made by Rules.to_config (or by local/local_play.gd).
static func context(config: Dictionary) -> Dictionary:
	var local := str(config.get("event_type", "versus")) == "local"
	var ctx := {"source": "local" if local else "versus",
			"showroom": bool(config.get("showroom", false)),
			"balanced": str(config.get("fairness", "open")) == "balanced",
			"loaner": bool(config.get("player_loaner", false)),
			"car": str(config.get("player_car", "blade"))}
	if config.has("level_cap"):
		ctx["cap"] = str(config["level_cap"])
	return ctx


## "half" | "none" | "host_mastery": the rule a race falls under.
static func rule(config: Dictionary) -> String:
	if str(config.get("event_type", "versus")) == "local":
		return "host_mastery"
	var ctx := context(config)
	return "none" if bool(ctx["showroom"]) or bool(ctx["balanced"]) else "half"


## Whether feats and unlock progress count (versus My garage with no Balanced only).
static func counts_feats(config: Dictionary) -> bool:
	return rule(config) == "half"


## Pays a finished race. results: the race manager's results. Returns {coins, embers, mastery}.
static func settle(economy: RefCounted, config: Dictionary, results: Dictionary) -> Dictionary:
	var paid := {"coins": 0, "embers": 0, "mastery": 0}
	if economy == null:
		return paid
	var ctx := context(config)
	var rule_id := rule(config)
	var humans: Array = results.get("humans", [])
	var me: Dictionary = humans[0] if not humans.is_empty() else {}
	var place := int(results.get("place", me.get("place", 0)))
	var difficulty := str(config.get("difficulty", "pro"))
	if rule_id == "half" and place >= 1:
		var r: Dictionary = economy.call("earn_place", place, difficulty, int(results.get("grid", 8)), ctx)
		paid["coins"] = int(r.get("coins", 0))
		paid["embers"] = int(r.get("embers", 0))
		for _i in int(me.get("takedowns", 0)):
			var t: Dictionary = economy.call("earn_takedown", false, difficulty, ctx)
			paid["coins"] = int(paid["coins"]) + int(t.get("coins", 0))
			paid["embers"] = int(paid["embers"]) + int(t.get("embers", 0))
	if rule_id in ["half", "host_mastery"] and not me.is_empty() and int(me.get("mastery", 0)) > 0:
		var car := str(me.get("car", ctx["car"]))
		economy.call("add_mastery", car, int(me["mastery"]), bool(me.get("loaner", false)))
		paid["mastery"] = int(me["mastery"])
	return paid
