extends "res://games/unleashed/race/objective.gd"
## Time gates: reach each gate before the clock runs out; each gate adds time.
## Params: "start" (seconds on the clock), "gates": [[race distance m, bonus s], ...].
## Passing the last gate wins; the clock reaching 0 fails.


func on_setup() -> void:
	for g: Array in params.get("gates", []):
		add_gate(float(g[0]), float(g[1]) if g.size() > 1 else 0.0)


func on_start() -> void:
	add_timer("clock", float(params.get("start", 20.0)))


func on_event(k: String, args: Array) -> void:
	match k:
		"gate":
			var gates: Array = data["gates"]
			add_time("clock", float((gates[int(args[0])] as Dictionary)["bonus"]))
			if int(args[0]) == gates.size() - 1:
				win("every gate made")
		"timer":
			fail("the clock ran out")


func _passed() -> int:
	var n := 0
	for g: Dictionary in data["gates"]:
		if bool(g["passed"]):
			n += 1
	return n


func progress() -> float:
	return float(_passed()) / maxf(float((data["gates"] as Array).size()), 1.0)


func lines() -> Array:
	return ["GATE %d / %d" % [mini(_passed() + 1, (data["gates"] as Array).size()), (data["gates"] as Array).size()],
			"CLOCK %s" % format_seconds(timer_left("clock"))]
