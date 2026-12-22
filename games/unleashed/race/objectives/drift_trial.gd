extends "res://games/unleashed/race/objective.gd"
## Drift trial: fill "cells" Charge cells (default 9) from drifting in one lap.
## A cell counts when it fills while drifting or within 0.6 s of a drift's end.
## Fails when the lap ends first.

const AFTER_DRIFT := 0.6


func on_setup() -> void:
	data["cells"] = 0
	data["need"] = int(params.get("cells", 9))
	data["drifting"] = false
	data["since_drift"] = 99.0
	data["clean"] = 0


func on_step(delta: float) -> void:
	data["since_drift"] = float(data["since_drift"]) + delta


func on_event(k: String, args: Array) -> void:
	if args.size() > 0 and not is_me(str(args[0])) and k != "gate" and k != "timer" and k != "race_end":
		return
	match k:
		"drift_started":
			data["drifting"] = true
		"drift_ended":
			data["drifting"] = false
			data["since_drift"] = 0.0
			if bool(args[1]):
				data["clean"] = int(data["clean"]) + 1
		"cell_filled":
			if bool(data["drifting"]) or float(data["since_drift"]) <= AFTER_DRIFT:
				data["cells"] = int(data["cells"]) + 1
				if int(data["cells"]) >= int(data["need"]):
					win("%d cells from drifting" % int(data["cells"]))
		"lap":
			fail("the lap ended with %d of %d cells" % [int(data["cells"]), int(data["need"])])


func progress() -> float:
	return float(data["cells"]) / maxf(float(data["need"]), 1.0)


func lines() -> Array:
	return ["DRIFT CELLS %d / %d" % [int(data["cells"]), int(data["need"])]]
