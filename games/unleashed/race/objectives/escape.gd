extends "res://games/unleashed/race/objective.gd"
## Escape: reach the end of the Sprint ahead of the hunters, or survive
## "survive" seconds (0 = no timer). Params: "hunters" (car ids), "survive",
## "wrecks" (wrecks allowed before failing, default 2: the second fails).


func on_setup() -> void:
	data["hunters"] = (params.get("hunters", []) as Array).duplicate()
	data["wrecks"] = 0
	data["limit"] = int(params.get("wrecks", 2))


func on_start() -> void:
	for h: String in data["hunters"]:
		mark(h, "hunter")
	if float(params.get("survive", 0.0)) > 0.0:
		add_timer("survive", float(params["survive"]))


func on_event(k: String, args: Array) -> void:
	match k:
		"wreck":
			if is_me(str(args[0])):
				data["wrecks"] = int(data["wrecks"]) + 1
				if int(data["wrecks"]) >= int(data["limit"]):
					fail("wrecked %d times" % int(data["wrecks"]))
		"finished":
			if (data["hunters"] as Array).has(str(args[0])):
				fail("a hunter passed you at the line")
			elif is_me(str(args[0])):
				win("escaped")
		"timer":
			if str(args[0]) == "survive":
				win("survived")


func lines() -> Array:
	var out := ["ESCAPE  ·  wrecks %d of %d" % [int(data["wrecks"]), int(data["limit"]) - 1]]
	if timer_left("survive") >= 0.0:
		out.append("SURVIVE %s" % format_seconds(timer_left("survive")))
	return out
