extends "res://games/unleashed/race/objective.gd"
## Escort: keep the crew pod ("pod", a rail car at 80% pace) to the finish
## while "hunters" attack it. Fails when the pod is taken down "hits" times
## (default 3); wins when the pod finishes.


func on_setup() -> void:
	data["pod"] = str(params.get("pod", ""))
	data["hunters"] = (params.get("hunters", []) as Array).duplicate()
	data["hits"] = 0
	data["limit"] = int(params.get("hits", 3))


func on_start() -> void:
	mark(str(data["pod"]), "pod")
	for h: String in data["hunters"]:
		mark(h, "hunter")


func on_event(k: String, args: Array) -> void:
	match k:
		"takedown":
			if str(args[1]) == str(data["pod"]):
				data["hits"] = int(data["hits"]) + 1
				if int(data["hits"]) >= int(data["limit"]):
					fail("the pod was taken down %d times" % int(data["hits"]))
		"finished":
			if str(args[0]) == str(data["pod"]):
				win("the pod made it")


func progress() -> float:
	var pod: RefCounted = car(str(data["pod"]))
	if pod == null:
		return 0.0
	return clampf(float(pod.get("d")) / maxf(float(manager.call("race_length")), 1.0), 0.0, 1.0)


func lines() -> Array:
	return ["PROTECT THE POD  ·  hits %d of %d" % [int(data["hits"]), int(data["limit"])]]
