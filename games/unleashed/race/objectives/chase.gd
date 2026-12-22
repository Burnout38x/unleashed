extends "res://games/unleashed/race/objective.gd"
## Chase: take down one target car before the end of the Sprint.
## Params: "target" (car id). Fails when the target finishes.


func on_setup() -> void:
	data["target"] = str(params.get("target", ""))


func on_start() -> void:
	mark(str(data["target"]), "target")


func on_event(k: String, args: Array) -> void:
	var target := str(data["target"])
	if k == "takedown" and str(args[1]) == target and is_me(str(args[0])):
		win("target taken down")
	elif k == "finished" and str(args[0]) == target:
		fail("the target got away")


func progress() -> float:
	if state == "won":
		return 1.0
	var t: RefCounted = car(str(data["target"]))
	var c: RefCounted = me()
	if t == null or c == null:
		return 0.0
	return clampf(1.0 - (float(t.get("d")) - float(c.get("d"))) / 300.0, 0.0, 1.0)


func lines() -> Array:
	var t: RefCounted = car(str(data["target"]))
	var c: RefCounted = me()
	if t == null or c == null:
		return ["TAKE DOWN THE TARGET"]
	var gap := float(t.get("d")) - float(c.get("d"))
	return ["TAKE DOWN %s" % str(t.get("display_name")).to_upper(), "%d m %s" % [absi(roundi(gap)), "ahead" if gap >= 0.0 else "behind"]]
