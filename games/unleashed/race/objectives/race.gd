extends "res://games/unleashed/race/objective.gd"
## Race: finish first. Fails as soon as another car finishes first.


func on_event(k: String, args: Array) -> void:
	if k == "finished" and int(args[1]) == 1:
		if is_me(str(args[0])):
			win("first")
		else:
			fail("%s finished first" % str(args[0]))


func lines() -> Array:
	var c: RefCounted = me()
	return ["WIN THE RACE"] if c == null else ["WIN THE RACE  ·  %s" % _ord(int(c.get("rank")))]


static func _ord(n: int) -> String:
	return "%d%s" % [n, {1: "st", 2: "nd", 3: "rd"}.get(n if n < 4 else 0, "th")]
