extends RefCounted
## The local (split screen) race config (DESIGN.md 5B): the people who joined, their
## cars from the host's garage, computer drivers filling the rest of the grid, the
## fairness default Balanced with skills on, and the device's split budget.
##
##   const LocalPlay := preload("res://games/unleashed/local/local_play.gd")
##   var cfg := LocalPlay.config(join.players, ["blade", "arc"], setup, Budget.this_device())
##   Race.start(cfg)        # or app.request("race", cfg)
##
## setup keys (all optional): place, layout, laps, difficulty (the computer drivers'), fairness
## ("balanced" default | "open" | "capped"), level_cap, skills, gadgets, catch_up ("off" |
## "light" | "strong"), split ("side" | "stacked", two players), seed.
## Local races pay nothing and count no feats; the host's car gains mastery (versus/pay.gd).

const Race := preload("res://games/unleashed/race/race.gd")
const Budget := preload("res://games/unleashed/local/budget.gd")
const EventRules := preload("res://games/unleashed/race/event_rules.gd")
const Rules := preload("res://games/unleashed/versus/versus_rules.gd")

const CATCH_UP := ["off", "light", "strong"]
const SPLITS := ["side", "stacked"]
const NAMES := {"off": "Off", "light": "Light", "strong": "Strong", "side": "Side by side", "stacked": "Stacked"}


static func defaults() -> Dictionary:
	return {"place": "saltline", "layout": "laps", "laps": 3, "difficulty": "pro", "fairness": "balanced",
			"level_cap": "epic", "skills": true, "gadgets": true, "catch_up": "off", "split": "side", "seed": 1}


static func normalise(setup: Dictionary) -> Dictionary:
	var d := defaults()
	var out := d.duplicate()
	for k: String in d:
		if setup.has(k):
			out[k] = setup[k]
	var v := Rules.normalise({"place": out["place"], "layout": out["layout"], "laps": out["laps"], "difficulty": out["difficulty"],
			"fairness": out["fairness"], "level_cap": out["level_cap"]}, [str(out["place"])])
	for k: String in ["place", "layout", "laps", "difficulty", "fairness", "level_cap"]:
		out[k] = v[k]
	out["skills"] = bool(out["skills"])
	out["gadgets"] = bool(out["gadgets"])
	out["catch_up"] = out["catch_up"] if out["catch_up"] in CATCH_UP else "off"
	out["split"] = out["split"] if out["split"] in SPLITS else "side"
	out["seed"] = int(out["seed"])
	return out


## Cars for n players from the host's garage: the host's own first, then the others in
## order, none twice while the garage has enough.
static func default_cars(garage: Array, host_car: String, n: int) -> Array:
	var out: Array = [host_car]
	for id: Variant in garage:
		if out.size() >= n:
			break
		if str(id) not in out:
			out.append(str(id))
	while out.size() < n:
		out.append(host_car)
	return out


## players: Join.players ([{slot, device}]); cars: one roster id each, in order.
## Empty when the device cannot split that many views.
static func config(players: Array, cars: Array, setup: Dictionary, klass: String) -> Dictionary:
	var humans := players.size()
	var budget := Budget.for_views(klass, humans)
	if budget.is_empty():
		return {}
	var s := normalise(setup)
	var host_car := str(cars[0]) if not cars.is_empty() else "blade"
	var field_n := maxi(int(budget["cars"]) - humans, 0)
	var rules := {"player_car": host_car, "fairness": s["fairness"], "drive_rule": "any"}
	# Computer drivers race in Epic cars when the field is Balanced, else at the host's level or the cap.
	if s["fairness"] == "balanced" or s["fairness"] == "capped":
		rules["level_cap"] = "epic" if s["fairness"] == "balanced" else s["level_cap"]
	var field: Array = []
	if field_n > 0:
		var tmp: Node = Race.start(rules)
		field = tmp.call("field_slots", field_n)
		tmp.free()
	var slots: Array = field.duplicate(true)
	for i in humans:
		var p: Dictionary = players[i]
		var car := str(cars[i]) if i < cars.size() else host_car
		var slot := {"id": str(p["slot"]), "kind": "human", "device": str(p["device"]), "car": car, "name": "P%d" % (i + 1)}
		if s["fairness"] == "capped":
			var verdict := EventRules.check(car, {"level_cap": s["level_cap"], "fairness": "capped", "drive_rule": "any"})
			if not bool(verdict["ok"]) and not str(verdict["loaner"]).is_empty():
				slot["car"] = str(verdict["loaner"])
				slot["loaner"] = true
		slots.append(slot)
	var c := {
		"mode": "circuit", "layout": s["layout"], "laps": s["laps"], "difficulty": s["difficulty"], "track": s["place"],
		"seed": s["seed"], "slots": slots, "fairness": s["fairness"], "skills": "on" if s["skills"] else "off",
		"gadgets": s["gadgets"], "catch_up": s["catch_up"], "event_type": "local", "event_id": "local",
		"split": s["split"], "host_car": host_car,
	}
	if s["fairness"] == "capped":
		c["level_cap"] = s["level_cap"]
	if s["layout"] == "sprint":
		c.erase("laps")
	return c
