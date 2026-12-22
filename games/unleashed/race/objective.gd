extends RefCounted
## The objective hook (DESIGN.md 5A and section 11, S3 item 6). A mission
## replaces or adds to "finish first" with one small script that extends this
## file. The story slice supplies only data and, when a mission needs
## something new, a small script; the race does the rest.
##
## A mission in the race config:
##   "mission": {"id": "c1_m3", "type": "chase", "target": "vex", "layout": "sprint"}
##   "mission": {"id": "x", "script": "res://games/unleashed/story/objectives/my_rule.gd", ...}
## "type" picks race/objectives/<type>.gd: race, chase, escape, takedown_targets,
## time_gates, escort, drift_trial, boss. Every other key is a parameter the
## script reads from `params`. "layout": "sprint" runs on a Sprint layout.
##
## What a script may do (all through this base):
##   on_start()                      the green light
##   on_step(delta)                  every racing step
##   on_event(kind, args)            race events: "takedown" [attacker, victim, cause],
##                                   "wreck" [car], "lap" [car, n, time], "finished" [car, place, time],
##                                   "cell_filled" [car, cells], "drift_started" [car],
##                                   "drift_ended" [car, clean], "respawned" [car],
##                                   "eliminated" [car], "gate" [index], "timer" [name], "race_end" []
##   mark(car_id, tag)               tag a car ("target", "hunter", "pod", "boss"): shown on the display
##   add_timer(name, seconds), timer_left(name), add_time(name, seconds)
##   add_gate(race_distance, bonus_seconds)   a gate the objective's car must pass
##   win(reason) / fail(reason)      decide; the race ends (ends_race) and the results carry it
##   lines() -> Array                progress lines for the race display (each human's view)
## State the script keeps goes in `data` (plain values), so the race's
## snapshot() saves it and restore() brings it back.

var manager: Node
var params := {}
var kind := ""
var mission_id := ""
## "running", "won" or "failed".
var state := "running"
var reason := ""
## Plain values only: saved with the race.
var data := {}
## True: the place no longer decides the result, this objective does.
var replaces_finish := true
## True: deciding ends the race.
var ends_race := true


func setup(race_manager: Node, mission: Dictionary) -> void:
	manager = race_manager
	params = mission.duplicate(true)
	kind = str(mission.get("type", kind))
	mission_id = str(mission.get("id", kind))
	data["timers"] = {}
	data["gates"] = []
	on_setup()


# --- What a script overrides ------------------------------------------------------

func on_setup() -> void:
	pass


func on_start() -> void:
	pass


func on_step(_delta: float) -> void:
	pass


func on_event(_kind: String, _args: Array) -> void:
	pass


func lines() -> Array:
	return []


## 0 to 1, sent on the bus with objective(mission_id, state, progress).
func progress() -> float:
	return 1.0 if state == "won" else 0.0


## The results' summary of this objective.
func summary() -> Dictionary:
	return {"id": mission_id, "type": kind, "state": state, "reason": reason, "progress": progress(),
			"lines": lines(), "data": data.duplicate(true)}


# --- Helpers ------------------------------------------------------------------------

## The car this objective is about: params "car", else the first human slot.
func me() -> RefCounted:
	var id := str(params.get("car", ""))
	if not id.is_empty():
		return manager.call("get_car", id)
	return manager.get("player")


func car(id: String) -> RefCounted:
	return manager.call("get_car", id)


func is_me(id: String) -> bool:
	var c: RefCounted = me()
	return c != null and bool(c.call("answers_to", id))


func mark(car_id: String, tag: String) -> void:
	var c: RefCounted = car(car_id)
	if c != null:
		c.call("add_tag", tag)


func add_timer(name_: String, seconds: float) -> void:
	(data["timers"] as Dictionary)[name_] = seconds


func add_time(name_: String, seconds: float) -> void:
	var timers: Dictionary = data["timers"]
	if timers.has(name_):
		timers[name_] = float(timers[name_]) + seconds


func timer_left(name_: String) -> float:
	return float((data["timers"] as Dictionary).get(name_, -1.0))


func add_gate(race_distance: float, bonus: float = 0.0) -> void:
	(data["gates"] as Array).append({"d": race_distance, "bonus": bonus, "passed": false})


func win(why: String = "") -> void:
	_decide("won", why)


func fail(why: String = "") -> void:
	_decide("failed", why)


func is_running() -> bool:
	return state == "running"


func _decide(next: String, why: String) -> void:
	if state != "running":
		return
	state = next
	reason = why
	manager.call("objective_decided", self)


# --- Called by the race manager --------------------------------------------------

func step(delta: float) -> void:
	if state != "running":
		return
	var timers: Dictionary = data["timers"]
	for name_: String in timers.keys():
		var left := float(timers[name_])
		if left <= 0.0:
			continue
		left -= delta
		timers[name_] = maxf(left, 0.0)
		if left <= 0.0:
			on_event("timer", [name_])
	var c: RefCounted = me()
	if c != null:
		var gates: Array = data["gates"]
		for i in gates.size():
			var g: Dictionary = gates[i]
			if not bool(g["passed"]) and float(c.get("d")) >= float(g["d"]):
				g["passed"] = true
				on_event("gate", [i])
	if state == "running":
		on_step(delta)


func snapshot() -> Dictionary:
	return {"kind": kind, "id": mission_id, "state": state, "reason": reason, "data": data.duplicate(true)}


func restore(d: Dictionary) -> void:
	state = str(d.get("state", state))
	reason = str(d.get("reason", reason))
	data = (d.get("data", data) as Dictionary).duplicate(true)


static func format_seconds(t: float) -> String:
	return "%d:%04.1f" % [int(t / 60.0), fmod(maxf(t, 0.0), 60.0)]
