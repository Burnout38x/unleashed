extends Node
## Live teaching during the borrowed race: one hint at a time, shown when it is
## needed, naming the button of the device in use, gone once it is done.
## Order: drive, steer, brake (before the first corner), drift for Charge (on
## the approach to a corner), boost (once Charge is in, on a straight), then on
## the last lap fill Charge and Unleash. A hint missed at one corner comes back
## at the next. Also the race's radio: a few lines, never started inside a
## braking zone (from the track's own speed profile) or while the car slows hard.
##
##   var coach := Coach.new(); coach.setup(race, overlay, devices, text); add_child(coach)
##   coach.manual = true; coach.step(dt)      (tests)

const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const Settings := preload("res://games/unleashed/settings/settings.gd")

## A corner's braking zone: where the track's reference speed falls by more than this (km/h).
const ZONE_DROP := 25.0
## Hints for a corner show this far before its braking zone (m), and the radio keeps this clear.
const LEAD := 120.0
const RADIO_CLEAR := 40.0
const HARD_BRAKE := 9.0
const RADIO_WAIT := 6.0

const STEPS := ["throttle", "steer", "brake", "drift", "boost", "fill", "unleash"]
## The key or button each hint lights up beside its words (keys and gamepad; touch rings the button itself).
const CHIPS := {
	"throttle": {"keys": "W", "pad": "RT"}, "steer": {"keys": "A D", "pad": "Stick"},
	"brake": {"keys": "S", "pad": "LT"}, "drift": {"keys": "Space", "pad": "A"},
	"boost": {"keys": "Shift", "pad": "X"}, "unleash": {"keys": "Space + Shift", "pad": "A + X"},
}

var race: Node
var overlay: Node
var devices: Node
var text := {}
var manual := false
## step -> "waiting" | "showing" | "done" | "missed"
var state := {}
var shown := []
var zones: Array = []
var length := 0.0
var current := ""
var _progress := {}
var _radio_queue: Array = []
var _said := {}
var _last_speed := -1.0
var _braking := false
var _zone_seen := -1
var _sable_ahead := true
var _charge_was := 0.0


func setup(p_race: Node, p_overlay: Node, p_devices: Node, p_text: Dictionary) -> void:
	race = p_race
	overlay = p_overlay
	devices = p_devices
	text = p_text
	for s: String in STEPS:
		state[s] = "waiting"
		_progress[s] = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	var track_id := str((race.get("config") as Dictionary).get("track", "lowtide"))
	zones = braking_zones("res://games/unleashed/tracks/%s/track.json" % track_id)
	if overlay != null:
		overlay.set("race_hud", race.get("hud"))
		overlay.set("race_touch", race.get("touch"))


## [[s0, s1], ...] where the reference speed falls hard (the braking into each corner).
static func braking_zones(path: String) -> Array:
	var out: Array = []
	if not FileAccess.file_exists(path):
		return out
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not d is Dictionary or not (d as Dictionary).has("speed_kmh"):
		return out
	var sp: Array = d["speed_kmh"]
	var n := sp.size()
	var total := float(d.get("length_m", n * 2.0))
	var st := -1
	for k in n + 1:
		var a := float(sp[k % n])
		var b := float(sp[(k + 1) % n])
		if b < a - 0.4:
			if st < 0:
				st = k
		elif st >= 0:
			if float(sp[st % n]) - a > ZONE_DROP:
				out.append([st * total / n, k * total / n])
			st = -1
	return out


func _manager() -> Node:
	return race.get("manager") if race != null and is_instance_valid(race) else null


func _player() -> Object:
	var m := _manager()
	return m.get("player") if m != null else null


func _car() -> Node:
	var p := _player()
	return p.get("node") if p != null else null


func device() -> String:
	return str(devices.call("current")) if devices != null else "keys"


func chip_for(step: String) -> String:
	return str((CHIPS.get(step, {}) as Dictionary).get(device(), ""))


func hint_for(step: String) -> String:
	var row: Dictionary = (text.get("hints", {}) as Dictionary).get(step, {})
	return str(row.get(device(), row.get("keys", "")))


func _process(delta: float) -> void:
	if not manual:
		step(delta)


func step(delta: float) -> void:
	var m := _manager()
	if m == null or str(m.get("state")) != "Racing":
		if overlay != null and current != "":
			overlay.call("hint", "")
			current = ""
		return
	length = float((m.get("track") as Node3D).get("length"))
	var me := _player()
	var car := _car()
	if me == null or car == null:
		return
	var s := fposmod(float(me.get("d")), length)
	var lap := int(me.get("laps_done"))
	# The last lap (lap 2 of the borrowed race): fill Charge and Unleash.
	var last_lap := lap >= int(m.get("laps")) - 1
	var speed := (me.call("velocity") as Vector3).length()
	_watch_brakes(speed, delta)
	var charge := float(car.get("charge")) if "charge" in car else 0.0
	var next := _next_zone(s)
	var to_zone := float(next[0])
	var in_zone := to_zone <= 0.0
	var touch := device() == "touch"
	# Drive and steer: from the green light.
	if state["throttle"] == "waiting":
		if touch and bool(Settings.get_value("ctl_auto_accel")):
			state["throttle"] = "done"
		else:
			_show("throttle")
	if state["throttle"] == "showing":
		_progress["throttle"] += delta if Input.get_action_strength(InputSetup.THROTTLE) > 0.3 else 0.0
		if _progress["throttle"] >= 1.0:
			_done("throttle")
	if state["throttle"] == "done" and state["steer"] == "waiting":
		_show("steer")
	if state["steer"] == "showing":
		var steer := absf(Input.get_action_strength(InputSetup.STEER_LEFT) - Input.get_action_strength(InputSetup.STEER_RIGHT))
		_progress["steer"] += delta if steer > 0.3 else 0.0
		if _progress["steer"] >= 0.6 or (to_zone < LEAD and to_zone > 0.0):
			_done("steer")
	# Brake: before the first corner (and the next, if missed).
	if state["steer"] == "done" and state["brake"] in ["waiting", "missed"]:
		if to_zone > 0.0 and to_zone < LEAD and speed > 12.0:
			_show("brake")
	if state["brake"] == "showing":
		if Input.get_action_strength(InputSetup.BRAKE) > 0.3:
			_progress["brake"] += delta
		if _progress["brake"] >= 0.15:
			_done("brake")
		elif _left_zone(next, s):
			_miss("brake")
	# Drift: on the approach to a later corner.
	if state["brake"] in ["done", "gave_up"] and state["drift"] in ["waiting", "missed"] and current == "":
		if to_zone > 0.0 and to_zone < LEAD * 1.4:
			_show("drift")
			_charge_was = charge
	if state["drift"] == "showing":
		var drifting := bool(car.get("drifting")) if "drifting" in car else false
		_progress["drift"] += delta if drifting or Input.is_action_pressed(InputSetup.HANDBRAKE) else 0.0
		if _progress["drift"] >= 0.8 or charge >= _charge_was + 0.5:
			_done("drift")
		elif _left_zone(next, s, 60.0):
			_miss("drift")
	# Boost: once Charge is in, away from corners.
	if state["drift"] in ["done", "gave_up"] and state["boost"] == "waiting" and current == "" and charge >= 1.0 and to_zone > LEAD:
		_show("boost")
	if state["boost"] == "showing":
		if car.has_method("is_boosting") and bool(car.call("is_boosting")):
			_done("boost")
		elif charge < 0.5:
			_hide_current("waiting")
	# The last lap: fill Charge, then Unleash.
	if last_lap and state["boost"] == "waiting" and current == "" and charge >= 1.0 and to_zone > LEAD:
		_show("boost")
	if last_lap and current != "boost" and state["drift"] in ["done", "gave_up"]:
		_say_once("lap2")
		var full := charge >= 2.99
		if state["unleash"] in ["waiting", "showing"] and current in ["", "fill", "unleash"]:
			if bool(car.get("unleashed")) if "unleashed" in car else false:
				_done("unleash")
				_say_once("unleashed")
			elif current == "unleash" and charge < 2.5:
				# Charge went on boost instead: back to filling it.
				_hide_current("waiting")
				state["fill"] = "waiting"
			elif full and not in_zone:
				if state["fill"] == "showing":
					_done("fill")
				_show("unleash")
			elif not full and state["fill"] in ["waiting", "showing"] and current in ["", "fill"]:
				_show("fill")
	# Radio: passing Sable.
	var sable: Variant = _manager().call("get_car", "sable")
	if sable != null and _sable_ahead and int(me.get("rank")) < int((sable as Object).get("rank")):
		_sable_ahead = false
		_say_once("passed_sable")
	_radio(delta, s)


func _show(step_id: String) -> void:
	if current != "" and current != step_id:
		return
	state[step_id] = "showing"
	current = step_id
	if not shown.has(step_id):
		shown.append(step_id)
	if overlay != null:
		overlay.call("hint", hint_for(step_id), _ring_for(step_id), chip_for(step_id))


func _ring_for(step_id: String) -> Rect2:
	if device() != "touch":
		return Rect2()
	var touch: Variant = race.get("touch")
	var id := str({"brake": "brake", "drift": "drift", "boost": "boost", "unleash": "unleash"}.get(step_id, ""))
	if touch == null or id.is_empty() or not (touch as Object).has_method("button_rect"):
		return Rect2()
	return touch.call("button_rect", id)


func _done(step_id: String) -> void:
	state[step_id] = "done"
	if current == step_id:
		_hide_current("done")


func _miss(step_id: String) -> void:
	_progress[step_id] = 0.0
	var misses := int(_progress.get(step_id + "_misses", 0)) + 1
	_progress[step_id + "_misses"] = misses
	_hide_current("gave_up" if misses >= 3 else "missed")


func _hide_current(new_state: String) -> void:
	if current != "":
		state[current] = new_state if state[current] == "showing" else state[current]
	current = ""
	if overlay != null:
		overlay.call("hint", "")


## [metres to the next braking zone (<= 0 inside it), its index].
func _next_zone(s: float) -> Array:
	var best := INF
	var idx := -1
	for i in zones.size():
		var z: Array = zones[i]
		if s >= float(z[0]) and s <= float(z[1]):
			return [0.0 - (s - float(z[0])), i]
		var d := fposmod(float(z[0]) - s, length)
		if d < best:
			best = d
			idx = i
	return [best, idx]


func in_braking_zone(s: float, margin: float = 0.0) -> bool:
	for z: Array in zones:
		if s >= float(z[0]) - margin and s <= float(z[1]):
			return true
	return false


## True once the car is past the end of the zone the hint was shown for.
func _left_zone(next: Array, s: float, extra: float = 0.0) -> bool:
	if _zone_seen < 0 and float(next[0]) <= 0.0:
		_zone_seen = int(next[1])
	if _zone_seen >= 0 and float(next[0]) > 0.0 and int(next[1]) != _zone_seen:
		var z: Array = zones[_zone_seen]
		if fposmod(s - float(z[1]), length) > extra:
			_zone_seen = -1
			return true
	return false


func _watch_brakes(speed: float, delta: float) -> void:
	if _last_speed >= 0.0 and delta > 0.0:
		_braking = (_last_speed - speed) / delta > HARD_BRAKE
	_last_speed = speed


func _say_once(key: String) -> void:
	if _said.has(key):
		return
	_said[key] = true
	for line: Array in (text.get("race_radio", {}) as Dictionary).get(key, []):
		_radio_queue.append({"line": line, "age": 0.0})


## Starts a waiting line only clear of braking zones and hard braking; drops it if it waited too long.
func _radio(delta: float, s: float) -> void:
	for q: Dictionary in _radio_queue:
		q["age"] = float(q["age"]) + delta
	_radio_queue = _radio_queue.filter(func(q: Dictionary) -> bool: return float(q["age"]) <= RADIO_WAIT)
	if _radio_queue.is_empty() or _braking or in_braking_zone(s, RADIO_CLEAR):
		return
	if overlay != null and not str(overlay.call("line_text")).is_empty():
		return
	var q: Dictionary = _radio_queue.pop_front()
	var line: Array = q["line"]
	var who: Dictionary = (text.get("speakers", {}) as Dictionary).get(str(line[0]), {})
	if overlay != null:
		overlay.call("say", str(who.get("mark", "driver")), str(who.get("name", line[0])), str(line[1]), "race")
	_said["last_line_s"] = s
