extends "res://games/unleashed/race/objectives/drift_trial.gd"
## Story drift trial (DESIGN.md 5A): the race's drift trial ends the race the
## moment the ninth cell fills, which leaves no room for the 12 cell star. This
## one keeps the lap going: "cells" (default 9) must be filled before the lap
## ends, the lap ending decides, and reaching "goal" (default 12) wins at once.
## It also counts drift exits, so the story can award "all exits clean".
## Params as drift_trial.gd plus "goal".


func on_setup() -> void:
	super.on_setup()
	data["goal"] = maxi(int(params.get("goal", 12)), int(data["need"]))
	data["exits"] = 0


func on_event(k: String, args: Array) -> void:
	if args.size() > 0 and not is_me(str(args[0])) and k != "gate" and k != "timer" and k != "race_end":
		return
	match k:
		"drift_started":
			data["drifting"] = true
		"drift_ended":
			data["drifting"] = false
			data["since_drift"] = 0.0
			data["exits"] = int(data["exits"]) + 1
			if bool(args[1]):
				data["clean"] = int(data["clean"]) + 1
		"cell_filled":
			if bool(data["drifting"]) or float(data["since_drift"]) <= AFTER_DRIFT:
				data["cells"] = int(data["cells"]) + 1
				if int(data["cells"]) >= int(data["goal"]):
					win("%d cells from drifting" % int(data["cells"]))
		"lap", "race_end":
			if int(data["cells"]) >= int(data["need"]):
				win("%d cells from drifting" % int(data["cells"]))
			else:
				fail("the lap ended with %d of %d cells" % [int(data["cells"]), int(data["need"])])


func lines() -> Array:
	var cells := int(data["cells"])
	var need := int(data["need"])
	return ["Drift cells %d / %d" %[cells, need if cells < need else int(data["goal"])]]
