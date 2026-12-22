extends "res://games/unleashed/race/objective.gd"
## Takedown targets: take down "count" marked cars (default all of "targets")
## within "laps" laps (default 3) or "seconds" (0 = no clock).


func on_setup() -> void:
	data["targets"] = (params.get("targets", []) as Array).duplicate()
	data["count"] = int(params.get("count", (data["targets"] as Array).size()))
	data["laps"] = int(params.get("laps", 3))
	data["down"] = []


func on_start() -> void:
	for t: String in data["targets"]:
		mark(t, "target")
	if float(params.get("seconds", 0.0)) > 0.0:
		add_timer("clock", float(params["seconds"]))


func on_event(k: String, args: Array) -> void:
	match k:
		"takedown":
			var victim := str(args[1])
			var down: Array = data["down"]
			if is_me(str(args[0])) and (data["targets"] as Array).has(victim) and not down.has(victim):
				down.append(victim)
				if down.size() >= int(data["count"]):
					win("all targets down")
		"lap":
			if is_me(str(args[0])) and int(args[1]) >= int(data["laps"]):
				fail("out of laps")
		"timer":
			fail("time ran out")
		"race_end":
			fail("the race ended")


func progress() -> float:
	return float((data["down"] as Array).size()) / maxf(float(data["count"]), 1.0)


func lines() -> Array:
	var out := ["TARGETS DOWN %d / %d" % [(data["down"] as Array).size(), int(data["count"])]]
	if timer_left("clock") >= 0.0:
		out.append("TIME %s" % format_seconds(timer_left("clock")))
	return out
