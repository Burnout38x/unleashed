extends Node
## Controller rumble and phone haptics (DESIGN.md section 8, "Through the hands").
## Listens to the event bus and plays the patterns for the local humans' cars:
## "player" or "p1" on the first controller (and the phone), "p2" to "p4" each on
## their own controller (set_slot_device() changes which). Other cars never vibrate.
##
## Use (one per race, a child of the race scene):
##   var haptics := preload("res://games/unleashed/haptics/haptics.gd").new()
##   add_child(haptics)
##   haptics.set_speed_ratio("p1", speed / top_speed, is_hover)   # by the car, every physics step
##
## Controller patterns (strengths 0 to 1, before the player's rumble setting):
##   speed      strong motor rising 0.10 to 0.25 with speed, plus a road texture
##              on the weak motor (0.7 or 1.0 times half the strong value, changing
##              ten times a second); hover cars 0.08 to 0.18 on the strong motor only
##   drift      weak motor 0.30 while drifting; a 60 ms pulse at 0.5 per filled cell
##   boost      120 ms at 0.7 on both motors
##   skill      two 30 ms pulses at 0.5, 30 ms apart (90 ms in all)
##   mark       Ion Lance mark: three 0.5 s pulses at 0.3, one a second (3 s)
##   Unleash    150 ms at 0.8, then a 40 ms pulse at 0.45 every engine beat
##              (0.18 s at rest down to 0.09 s at top speed) until it ends
##   contact    250 ms, 0.2 at 2 m/s up to 1.0 at 18 m/s and over
##   wreck      400 ms at 1.0, then silence until the car respawns (3 s at most)
##   pickup     two 25 ms ticks at 0.4 on the weak motor, 40 ms apart
## Phone taps (first human only; Input.vibrate_handheld): a filled cell, a gadget
## pickup, a skill used, a takedown and the Knockout warning are short taps;
## a wreck and Unleash are heavier patterns of two or three parts. Never a
## constant buzz: every phone call is 150 ms or less.
##
## Settings: hap_vibration (0 to 100%) scales every controller strength; at 0
## nothing is sent to a controller. hap_haptics: "off" sends nothing to the
## phone, "light" plays only the first part of each pattern at half strength
## and half length (10 ms at least), "full" plays it all. The launcher's
## vibration switch (scripts/settings_store.gd shared "vibration") off silences both.
##
## Every vibration goes through output(call). Tests set sink to a Callable that
## takes the call Dictionary and logs it instead of touching hardware:
##   {"kind": "pad", "t": s, "device": n, "weak": 0..1, "strong": 0..1, "seconds": s, "name": pattern}
##   {"kind": "pad_stop", "t": s, "device": n}
##   {"kind": "phone", "t": s, "ms": n, "amp": 0..1, "name": pattern}
## Everything it started stops when it leaves the tree and when the game pauses.

const Events := preload("res://games/unleashed/core/events.gd")
const Settings := preload("res://games/unleashed/settings/settings.gd")
const Store := preload("res://games/unleashed/scripts/settings_store.gd")

const SLOTS: PackedStringArray = ["p1", "p2", "p3", "p4"]
## Seconds a continuous rumble call lasts before it is sent again (so a frozen
## game can never leave a controller buzzing).
const HOLD := 0.5
## A speed reading older than this counts as stopped.
const SPEED_STALE := 0.5
## Change below this is not sent again.
const SEND_STEP := 0.01
const CONTACT_MIN := 2.0
const CONTACT_FULL := 18.0
const WRECK_SILENCE := 3.0

## Replaces the hardware: a Callable taking one call Dictionary. Empty: real hardware.
var sink: Callable = Callable()
## Read hap_vibration, hap_haptics and the launcher switch from the settings.
## Tests set this false and set the three values below.
var use_settings := true
var rumble_scale := 1.0
var haptics_mode := "full"
var launcher_on := true
## Phone taps are sent only on a phone (tests may switch this on).
var phone_enabled := OS.has_feature("mobile")
## Controller device of each human slot (-1: none).
var slot_devices := {"p1": 0, "p2": 1, "p3": 2, "p4": 3}

var _clock := 0.0
var _bus: Object = null
var _settings_signal: Signal
## slot -> [ratio, is_hover, time]
var _speed := {}
## slot -> true while drifting
var _drifting := {}
## slot -> next engine beat time while Unleash is on
var _unleash := {}
## slot -> [silence from, silence until]
var _silence := {}
## slot -> true when a bot or remote drives it
var _not_human := {}
## device -> Array of pulses {at, weak, strong, seconds, name}
var _pulses := {}
## device -> time the last pulse call ends
var _pulse_until := {}
## device -> [weak, strong, until] last continuous call (strengths after scaling)
var _sent := {}
## Pending phone taps {at, ms, amp, name}
var _phone := []
var _paused := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	refresh_settings()
	_connect_bus()
	if use_settings:
		_settings_signal = Settings.changed()
		_settings_signal.connect(_on_setting_changed)


func _exit_tree() -> void:
	stop_all()
	_disconnect_bus()
	if not _settings_signal.is_null() and is_instance_valid(_settings_signal.get_object()) \
			and _settings_signal.is_connected(_on_setting_changed):
		_settings_signal.disconnect(_on_setting_changed)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_PAUSED:
			set_paused(true)
		NOTIFICATION_UNPAUSED:
			set_paused(false)


func _process(delta: float) -> void:
	advance(delta)


# --- Public ---------------------------------------------------------------------

## The car's speed for the speed rumble: ratio 0 (stopped) to 1 (top speed).
## Call every physics step; a reading older than half a second counts as stopped.
func set_speed_ratio(slot: String, ratio: float, is_hover: bool) -> void:
	var s := slot_of(slot)
	if s.is_empty():
		return
	_speed[s] = [clampf(ratio, 0.0, 1.0), is_hover, _clock]


## Which controller a human slot rumbles (-1 for none).
func set_slot_device(slot: String, device: int) -> void:
	var s := slot_of(slot)
	if s.is_empty():
		return
	var old: int = slot_devices.get(s, -1)
	if old >= 0 and old != device:
		_stop_device(old)
	slot_devices[s] = device


## "p1" for "player" or "p1", the slot for "p2" to "p4", "" for any other car.
static func slot_of(car: String) -> String:
	if car == "player":
		return "p1"
	return car if SLOTS.has(car) else ""


## Moves the clock on by delta seconds and sends what is due.
func advance(delta: float) -> void:
	if _paused:
		return
	_clock += maxf(delta, 0.0)
	_beat_unleash()
	_fire_phone()
	var devices := {}
	for s: String in SLOTS:
		var d: int = slot_devices.get(s, -1)
		if d >= 0:
			devices[d] = s
	for d: int in _pulses.keys():
		devices[d] = devices.get(d, "")
	for d: int in devices:
		_fire_pulses(d, String(devices[d]))
		_mix(d, String(devices[d]))


## Stops every controller this node rumbled and drops what is pending.
func stop_all() -> void:
	var devices := {}
	for d: int in _sent.keys():
		devices[d] = true
	for d: int in _pulse_until.keys():
		if float(_pulse_until[d]) > _clock:
			devices[d] = true
	for d: int in devices:
		_stop_device(d)
	_pulses.clear()
	_pulse_until.clear()
	_phone.clear()


## Pauses (stops everything at once) or resumes.
func set_paused(on: bool) -> void:
	if on == _paused:
		return
	if on:
		stop_all()
		_drifting.clear()
	_paused = on
	if not on:
		refresh_settings()


func is_paused() -> bool:
	return _paused


## Reads hap_vibration, hap_haptics and the launcher's vibration switch.
func refresh_settings() -> void:
	if not use_settings:
		return
	var v: Variant = Settings.get_value("hap_vibration")
	rumble_scale = clampf(float(v if v != null else 100) / 100.0, 0.0, 1.0)
	var h: Variant = Settings.get_value("hap_haptics")
	haptics_mode = str(h) if h != null else "full"
	launcher_on = bool(Store.shared("vibration"))


## Every vibration passes here: to the sink when one is set, else to the hardware.
func output(call: Dictionary) -> void:
	if sink.is_valid():
		sink.call(call)
		return
	match String(call["kind"]):
		"pad":
			var d := int(call["device"])
			if Input.get_connected_joypads().has(d):
				Input.start_joy_vibration(d, float(call["weak"]), float(call["strong"]), float(call["seconds"]))
		"pad_stop":
			Input.stop_joy_vibration(int(call["device"]))
		"phone":
			Input.vibrate_handheld(int(call["ms"]), float(call["amp"]))


## The clock (seconds since this node started, paused time not counted).
func clock() -> float:
	return _clock


# --- Bus ------------------------------------------------------------------------

func _connect_bus() -> void:
	_bus = Events.bus()
	var pairs := [
		["drift_started", _on_drift_started], ["drift_ended", _on_drift_ended],
		["cell_filled", _on_cell_filled], ["boost", _on_boost], ["unleash", _on_unleash],
		["contact", _on_contact], ["wreck", _on_wreck], ["respawned", _on_respawned],
		["gadget_picked", _on_gadget_picked], ["skill_used", _on_skill_used],
		["skill_mark", _on_skill_mark], ["takedown", _on_takedown],
		["knockout_warning", _on_knockout_warning], ["control_changed", _on_control_changed],
	]
	for p: Array in pairs:
		var sig: Signal = Signal(_bus, StringName(p[0]))
		if not sig.is_connected(p[1]):
			sig.connect(p[1])


func _disconnect_bus() -> void:
	if _bus == null or not is_instance_valid(_bus):
		_bus = null
		return
	for c: Dictionary in get_incoming_connections():
		var sig: Signal = c["signal"]
		if sig.get_object() == _bus:
			sig.disconnect(c["callable"])
	_bus = null


func _on_setting_changed(key: String, _value: Variant) -> void:
	if key.begins_with("hap_"):
		refresh_settings()


## The slot of a local human's car, or "" (bots, remote players, other cars).
func _human(car: String) -> String:
	var s := slot_of(car)
	if s.is_empty() or _not_human.get(s, false):
		return ""
	return s


func _on_drift_started(car: String) -> void:
	var s := _human(car)
	if not s.is_empty():
		_drifting[s] = true


func _on_drift_ended(car: String, _clean: bool) -> void:
	var s := _human(car)
	if not s.is_empty():
		_drifting.erase(s)


func _on_cell_filled(car: String, _cells: int) -> void:
	var s := _human(car)
	if s.is_empty():
		return
	_pulse(s, 0.0, 0.5, 0.5, 0.06, "cell")
	_tap(s, [[0.0, 15, 0.45]], "cell")


func _on_boost(car: String, on: bool) -> void:
	var s := _human(car)
	if s.is_empty() or not on:
		return
	_pulse(s, 0.0, 0.7, 0.7, 0.12, "boost")


func _on_unleash(car: String, on: bool) -> void:
	var s := _human(car)
	if s.is_empty():
		return
	if on:
		_pulse(s, 0.0, 0.8, 0.8, 0.15, "unleash")
		_unleash[s] = _clock + 0.15 + _engine_beat(s)
		_tap(s, [[0.0, 90, 1.0], [0.16, 40, 0.7], [0.30, 40, 0.7]], "unleash")
	else:
		_unleash.erase(s)


func _on_contact(a: String, _b: String, strength: float, _point: Vector3) -> void:
	var s := _human(a)
	if s.is_empty():
		return
	var k := clampf((strength - CONTACT_MIN) / (CONTACT_FULL - CONTACT_MIN), 0.0, 1.0)
	var v := lerpf(0.2, 1.0, k)
	_pulse(s, 0.0, v, v, 0.25, "contact")


func _on_wreck(car: String, _point: Vector3, _strength: float) -> void:
	var s := _human(car)
	if s.is_empty():
		return
	var d: int = slot_devices.get(s, -1)
	if d >= 0:
		_pulses.erase(d)
	_drifting.erase(s)
	_unleash.erase(s)
	_silence[s] = [_clock + 0.4, _clock + 0.4 + WRECK_SILENCE]
	_pulse(s, 0.0, 1.0, 1.0, 0.4, "wreck", true)
	_tap(s, [[0.0, 120, 1.0], [0.20, 70, 0.6]], "wreck")


func _on_respawned(car: String) -> void:
	var s := _human(car)
	if not s.is_empty():
		_silence.erase(s)


func _on_gadget_picked(car: String, _kind: String) -> void:
	var s := _human(car)
	if s.is_empty():
		return
	_pulse(s, 0.0, 0.4, 0.0, 0.025, "pickup")
	_pulse(s, 0.065, 0.4, 0.0, 0.025, "pickup")
	_tap(s, [[0.0, 15, 0.55], [0.09, 15, 0.55]], "pickup")


func _on_skill_used(car: String, _skill: String) -> void:
	var s := _human(car)
	if s.is_empty():
		return
	_pulse(s, 0.0, 0.5, 0.5, 0.03, "skill")
	_pulse(s, 0.06, 0.5, 0.5, 0.03, "skill")
	_tap(s, [[0.0, 20, 0.6], [0.07, 20, 0.6]], "skill")


func _on_skill_mark(_attacker: String, victim: String, on: bool) -> void:
	var s := _human(victim)
	if s.is_empty():
		return
	var d: int = slot_devices.get(s, -1)
	if on:
		for i in 3:
			_pulse(s, float(i), 0.3, 0.3, 0.5, "mark")
	elif d >= 0 and _pulses.has(d):
		var keep: Array = []
		for p: Dictionary in _pulses[d]:
			if p["name"] != "mark":
				keep.append(p)
		_pulses[d] = keep


func _on_takedown(attacker: String, _victim: String, _cause: String) -> void:
	var s := _human(attacker)
	if not s.is_empty():
		_tap(s, [[0.0, 30, 0.8]], "takedown")


func _on_knockout_warning(car: String) -> void:
	var s := _human(car)
	if not s.is_empty():
		_tap(s, [[0.0, 20, 0.7], [0.15, 20, 0.7], [0.30, 20, 0.7]], "knockout")


func _on_control_changed(car: String, controller: String) -> void:
	var s := slot_of(car)
	if s.is_empty():
		return
	_not_human[s] = controller != "human"
	if controller != "human":
		_drifting.erase(s)
		_unleash.erase(s)
		_speed.erase(s)
		var d: int = slot_devices.get(s, -1)
		if d >= 0:
			_pulses.erase(d)
			_stop_device(d)


# --- Controller ------------------------------------------------------------------

## Queues a one-off pulse for the slot's controller, after seconds from now.
func _pulse(slot: String, after: float, weak: float, strong: float, seconds: float, pattern: String, ignore_silence: bool = false) -> void:
	var d: int = slot_devices.get(slot, -1)
	if d < 0 or _paused:
		return
	var at := _clock + after
	if not ignore_silence and _silent(slot, at):
		return
	if not _pulses.has(d):
		_pulses[d] = []
	(_pulses[d] as Array).append({"at": at, "weak": weak, "strong": strong, "seconds": seconds, "name": pattern})


func _silent(slot: String, at: float) -> bool:
	if not _silence.has(slot):
		return false
	var w: Array = _silence[slot]
	return at >= float(w[0]) and at < float(w[1])


func _engine_beat(slot: String) -> float:
	var ratio := _speed_ratio(slot)
	return lerpf(0.18, 0.09, ratio)


func _speed_ratio(slot: String) -> float:
	if not _speed.has(slot):
		return 0.0
	var rec: Array = _speed[slot]
	if _clock - float(rec[2]) > SPEED_STALE:
		return 0.0
	return float(rec[0])


func _beat_unleash() -> void:
	for s: String in _unleash.keys():
		var next: float = _unleash[s]
		if _clock >= next:
			_pulse(s, next - _clock, 0.45, 0.45, 0.04, "engine")
			_unleash[s] = maxf(next + _engine_beat(s), _clock)


## Sends the pulses due on this device. Pulses due in the same frame are one call.
func _fire_pulses(d: int, slot: String) -> void:
	if not _pulses.has(d):
		return
	var due: Array = []
	var later: Array = []
	for p: Dictionary in _pulses[d]:
		if float(p["at"]) <= _clock + 0.0001:
			due.append(p)
		else:
			later.append(p)
	_pulses[d] = later
	if later.is_empty():
		_pulses.erase(d)
	if due.is_empty():
		return
	# A pulse plays its whole length from the frame it is due in (a late frame
	# never shortens it); pulses due in one frame are one call at their strongest.
	var weak := 0.0
	var strong := 0.0
	var seconds := 0.0
	var pattern := ""
	for p: Dictionary in due:
		weak = maxf(weak, float(p["weak"]))
		strong = maxf(strong, float(p["strong"]))
		if float(p["seconds"]) >= seconds:
			seconds = float(p["seconds"])
			pattern = String(p["name"])
	var base := _base(slot)
	weak = maxf(weak, base.x) * _scale()
	strong = maxf(strong, base.y) * _scale()
	if weak <= 0.0 and strong <= 0.0:
		return
	output({"kind": "pad", "t": _clock, "device": d, "weak": weak, "strong": strong, "seconds": seconds, "name": pattern})
	_pulse_until[d] = _clock + seconds
	_sent.erase(d)


## The continuous rumble (speed and drift) of a slot now, before scaling: x weak, y strong.
func _base(slot: String) -> Vector2:
	if slot.is_empty() or _not_human.get(slot, false) or _silent(slot, _clock):
		return Vector2.ZERO
	var out := Vector2.ZERO
	var ratio := _speed_ratio(slot)
	if ratio > 0.02:
		var hover: bool = (_speed[slot] as Array)[1]
		if hover:
			out.y = lerpf(0.08, 0.18, ratio)
		else:
			out.y = lerpf(0.10, 0.25, ratio)
			var grain := 1.0 if (int(floor(_clock * 10.0)) * 7919 % 5) < 3 else 0.7
			out.x = out.y * 0.5 * grain
	if _drifting.get(slot, false):
		out.x = maxf(out.x, 0.30)
	return out


func _scale() -> float:
	if not launcher_on:
		return 0.0
	return clampf(rumble_scale, 0.0, 1.0)


## Sends the continuous rumble when it changed or its hold is running out.
func _mix(d: int, slot: String) -> void:
	if float(_pulse_until.get(d, -1.0)) > _clock + 0.0001:
		return
	_pulse_until.erase(d)
	var base := _base(slot) * _scale()
	var weak := snappedf(base.x, 0.005)
	var strong := snappedf(base.y, 0.005)
	var last: Array = _sent.get(d, [0.0, 0.0, -1.0])
	var nothing := weak <= 0.0 and strong <= 0.0
	if nothing:
		if _sent.has(d):
			_stop_device(d)
		return
	var changed := absf(weak - float(last[0])) >= SEND_STEP or absf(strong - float(last[1])) >= SEND_STEP
	if changed or not _sent.has(d) or _clock >= float(last[2]) - 0.1:
		output({"kind": "pad", "t": _clock, "device": d, "weak": weak, "strong": strong, "seconds": HOLD, "name": "base"})
		_sent[d] = [weak, strong, _clock + HOLD]


func _stop_device(d: int) -> void:
	output({"kind": "pad_stop", "t": _clock, "device": d})
	_sent.erase(d)
	_pulse_until.erase(d)


# --- Phone ------------------------------------------------------------------------

## Queues phone taps for the first human: parts are [after seconds, ms, amplitude].
func _tap(slot: String, parts: Array, pattern: String) -> void:
	if slot != "p1" or _paused or not phone_enabled or not launcher_on or haptics_mode == "off":
		return
	if _silent(slot, _clock) and pattern != "wreck":
		return
	var light := haptics_mode == "light"
	for i in parts.size():
		if light and i > 0:
			break
		var part: Array = parts[i]
		var ms := mini(int(part[1]), 150)
		var amp := float(part[2])
		if light:
			ms = maxi(10, roundi(ms * 0.5))
			amp *= 0.5
		_phone.append({"at": _clock + float(part[0]), "ms": ms, "amp": amp, "name": pattern})


func _fire_phone() -> void:
	if _phone.is_empty():
		return
	var later: Array = []
	for p: Dictionary in _phone:
		if float(p["at"]) <= _clock + 0.0001:
			output({"kind": "phone", "t": _clock, "ms": p["ms"], "amp": p["amp"], "name": p["name"]})
		else:
			later.append(p)
	_phone = later
