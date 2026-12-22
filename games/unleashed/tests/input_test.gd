extends SceneTree
## Headless input and haptics test (S10). Final line:  INPUT PASS <n> checks   or   INPUT FAIL <reason>
## Run: godot --headless --path <project> --script res://games/unleashed/tests/input_test.gd
## Covers: trigger and stick shaping at the edges, touch and tilt steering maths,
## time filtered steering (30 against 120 frames a second), actions registered and
## removed, and every rumble and phone pattern of DESIGN.md section 8 through a
## logging sink (no hardware).

const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const Haptics := preload("res://games/unleashed/haptics/haptics.gd")
const Events := preload("res://games/unleashed/core/events.gd")

const EPS := 0.0001

var checks := 0
var failed := ""
var calls: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_trigger_maths()
	_stick_maths()
	_steer_maths()
	_actions()
	await _haptics()
	Events.reset()
	if failed.is_empty():
		print("INPUT PASS %d checks" % checks)
		quit(0)
	else:
		print("INPUT FAIL " + failed)
		quit(1)


func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond and failed.is_empty():
		failed = what


func near(a: float, b: float, what: String, eps: float = EPS) -> void:
	ok(absf(a - b) <= eps, "%s: got %f, wanted %f" % [what, a, b])


# --- Shaping ----------------------------------------------------------------------

func _trigger_maths() -> void:
	for curve: String in InputSetup.CURVES:
		for dz: float in [0.0, 0.06, 0.2]:
			for travel: float in [0.7, 0.85, 1.0]:
				var tag := "%s dz %.2f travel %.2f" % [curve, dz, travel]
				near(InputSetup.shape_trigger(0.0, dz, curve, travel), 0.0, tag + " at rest")
				near(InputSetup.shape_trigger(dz, dz, curve, travel), 0.0, tag + " at the dead zone edge")
				near(InputSetup.shape_trigger(1.0, dz, curve, travel), 1.0, tag + " at full pull")
				near(InputSetup.shape_trigger(travel, dz, curve, travel), 1.0, tag + " full at the travel point")
				ok(InputSetup.shape_trigger(dz + 0.01, dz, curve, travel) > 0.0, tag + " responds just past the dead zone")
				var last := -1.0
				var mono := true
				for i in 101:
					var v := InputSetup.shape_trigger(i / 100.0, dz, curve, travel)
					if v < last - EPS or v < 0.0 or v > 1.0:
						mono = false
					last = v
				ok(mono, tag + " stays in 0..1 and never decreases")
	# Default dead zone is the prototype's 6%.
	near(InputSetup.TRIGGER_DEADZONE, 0.06, "default trigger dead zone")
	near(InputSetup.shape_trigger(0.05), 0.0, "5% pull inside the default dead zone")
	# Curves at the midpoint of the live range: progressive below linear, sharp above.
	var mid := 0.5 + 0.5 * 0.0
	near(InputSetup.shape_trigger(mid, 0.0, "linear", 1.0), 0.5, "linear midpoint")
	near(InputSetup.shape_trigger(mid, 0.0, "progressive", 1.0), 0.25, "progressive midpoint")
	near(InputSetup.shape_trigger(mid, 0.0, "sharp", 1.0), 0.75, "sharp midpoint")
	# Out of range settings are clamped to the design's limits.
	near(InputSetup.shape_trigger(0.25, 0.5, "linear", 1.0), InputSetup.shape_trigger(0.25, 0.2, "linear", 1.0), "dead zone clamped to 20%")
	near(InputSetup.shape_trigger(0.6, 0.0, "linear", 0.3), InputSetup.shape_trigger(0.6, 0.0, "linear", 0.7), "travel clamped to 70%")
	near(InputSetup.shape_trigger(1.7, 0.0, "sharp", 1.0), 1.0, "raw above 1 is full")
	near(InputSetup.shape_trigger(-0.3, 0.0, "sharp", 1.0), 0.0, "raw below 0 is rest")
	near(InputSetup.shape_trigger(0.5, 0.0, "nonsense", 1.0), 0.5, "unknown curve is linear")


func _stick_maths() -> void:
	for sens: float in [0.5, 1.0, 1.5]:
		near(InputSetup.shape_stick(0.0, 0.12, sens), 0.0, "stick centre at sensitivity %.1f" % sens)
		near(InputSetup.shape_stick(0.12, 0.12, sens), 0.0, "stick dead zone edge at %.1f" % sens)
		near(InputSetup.shape_stick(1.0, 0.12, sens), 1.0, "stick full right at %.1f" % sens)
		near(InputSetup.shape_stick(-1.0, 0.12, sens), -1.0, "stick full left at %.1f" % sens)
		var sym := true
		for i in 21:
			var x := i / 20.0
			if absf(InputSetup.shape_stick(x, 0.12, sens) + InputSetup.shape_stick(-x, 0.12, sens)) > EPS:
				sym = false
		ok(sym, "stick symmetric at %.1f" % sens)
	near(InputSetup.shape_stick(0.56, 0.12, 1.0), 0.5, "linear stick halfway past the dead zone")
	ok(InputSetup.shape_stick(0.4, 0.12, 1.5) > InputSetup.shape_stick(0.4, 0.12, 1.0), "high sensitivity turns more for a small push")
	ok(InputSetup.shape_stick(0.4, 0.12, 0.5) < InputSetup.shape_stick(0.4, 0.12, 1.0), "low sensitivity turns less for a small push")
	near(InputSetup.shape_stick(0.4, 0.12, 9.0), InputSetup.shape_stick(0.4, 0.12, 1.5), "sensitivity clamped to 150%")


func _steer_maths() -> void:
	near(InputSetup.touch_steer(0.0), 0.0, "touch steer at rest")
	near(InputSetup.touch_steer(3.9), 0.0, "touch steer inside the 4 dp dead band")
	near(InputSetup.touch_steer(64.0), -1.0, "thumb 64 dp right is full right lock (negative)")
	near(InputSetup.touch_steer(-64.0), 1.0, "thumb 64 dp left is full left lock")
	near(InputSetup.touch_steer(-500.0), 1.0, "thumb far left stays at full lock")
	near(InputSetup.tilt_steer(0.0), 0.0, "level phone does not steer")
	near(InputSetup.tilt_steer(InputSetup.TILT_FULL_DEG), -1.0, "full tilt right")
	near(InputSetup.tilt_steer(-90.0), 1.0, "tilt past full is full lock")
	near(InputSetup.roll_from_gravity(Vector3.ZERO, true), 0.0, "no accelerometer reads level")
	# Time filtered: two 1/60 s steps land where one 1/30 s step does.
	var a := InputSetup.smooth_toward(0.0, 1.0, 1.0 / 60.0, InputSetup.STEER_SMOOTH)
	a = InputSetup.smooth_toward(a, 1.0, 1.0 / 60.0, InputSetup.STEER_SMOOTH)
	var b := InputSetup.smooth_toward(0.0, 1.0, 1.0 / 30.0, InputSetup.STEER_SMOOTH)
	near(a, b, "filter is the same at 60 and 30 frames a second", 0.000001)
	# Over 0.3 s of a held thumb: 30 fps and 120 fps agree at every 1/30 s mark.
	var s30 := 0.0
	var s120 := 0.0
	var worst := 0.0
	for frame in 9:
		s30 = InputSetup.smooth_toward(s30, -0.8, 1.0 / 30.0, InputSetup.STEER_SMOOTH)
		for k in 4:
			s120 = InputSetup.smooth_toward(s120, -0.8, 1.0 / 120.0, InputSetup.STEER_SMOOTH)
		worst = maxf(worst, absf(s30 - s120))
	ok(worst < 0.00001, "30 and 120 fps steering differ by %f" % worst)
	ok(s30 < -0.79, "steering reaches its target within 0.3 s (got %f)" % s30)
	near(InputSetup.smooth_toward(0.4, 1.0, 0.0, 0.05), 0.4, "no time passed, no change")


func _actions() -> void:
	var before := InputMap.get_actions()
	InputSetup.ensure_actions()
	var added := InputSetup.added_actions()
	for action: String in [InputSetup.THROTTLE, InputSetup.BRAKE, InputSetup.STEER_LEFT, InputSetup.STEER_RIGHT,
			InputSetup.HANDBRAKE, InputSetup.BOOST, InputSetup.GADGET, InputSetup.SKILL, InputSetup.UNLEASH,
			InputSetup.RESET]:
		ok(InputMap.has_action(action), "action registered: " + action)
		ok(added.has(action), "action tracked for removal: " + action)
	ok(_has_button(InputSetup.SKILL, JOY_BUTTON_RIGHT_SHOULDER), "Skill on the right shoulder (DESIGN.md 8)")
	ok(not _has_button(InputSetup.BOOST, JOY_BUTTON_RIGHT_SHOULDER), "right shoulder no longer also boosts")
	# The car's read helpers: keys and touch come through, triggers take the settings.
	Input.action_press(InputSetup.STEER_LEFT, 0.4)
	near(InputSetup.read_steer(), 0.4, "touch steering strength reaches the car unchanged")
	Input.action_release(InputSetup.STEER_LEFT)
	Input.action_press(InputSetup.STEER_RIGHT, 1.0)
	near(InputSetup.read_steer(), -1.0, "a key steers full right")
	Input.action_release(InputSetup.STEER_RIGHT)
	near(InputSetup.read_steer(), 0.0, "nothing pressed, no steering")
	Input.action_press(InputSetup.THROTTLE, 1.0)
	near(InputSetup.read_trigger(InputSetup.THROTTLE), 1.0, "a held key or auto accelerate is full throttle")
	Input.action_release(InputSetup.THROTTLE)
	near(InputSetup.read_trigger(InputSetup.THROTTLE), 0.0, "released throttle reads 0")
	near(InputSetup.read_trigger("not_an_action"), 0.0, "an unknown action reads 0")
	var count := InputMap.get_actions().size()
	InputSetup.ensure_actions()
	ok(InputMap.get_actions().size() == count, "ensure_actions twice adds nothing")
	Input.action_press(InputSetup.THROTTLE, 0.7)
	InputSetup.remove_actions()
	for action: String in added:
		ok(not InputMap.has_action(action), "action removed on exit: " + action)
	InputMap.add_action(InputSetup.THROTTLE)
	ok(not Input.is_action_pressed(InputSetup.THROTTLE), "a held action is released when removed")
	InputMap.erase_action(InputSetup.THROTTLE)
	ok(InputMap.get_actions().size() == before.size(), "input map back to how it was found")
	ok(InputSetup.added_actions().is_empty(), "nothing left tracked")
	# An action someone else registered first is not removed by us.
	InputMap.add_action(InputSetup.SKILL, 0.5)
	InputSetup.ensure_actions()
	InputSetup.remove_actions()
	ok(InputMap.has_action(InputSetup.SKILL), "an action another file owns is left alone")
	InputMap.erase_action(InputSetup.SKILL)


func _has_button(action: String, button: int) -> bool:
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadButton and (e as InputEventJoypadButton).button_index == button:
			return true
	return false


# --- Haptics ----------------------------------------------------------------------

func _make() -> Node:
	Events.reset()
	calls.clear()
	var h: Node = Haptics.new()
	h.use_settings = false
	h.sink = func(c: Dictionary) -> void: calls.append(c)
	h.phone_enabled = true
	h.rumble_scale = 1.0
	h.haptics_mode = "full"
	h.launcher_on = true
	root.add_child(h)
	h.set_process(false)
	return h


func _run_for(h: Node, seconds: float, step: float = 1.0 / 240.0) -> void:
	var n := roundi(seconds / step)
	for i in n:
		h.call("advance", step)


func _pads(name: String = "", device: int = -1) -> Array:
	var out: Array = []
	for c: Dictionary in calls:
		if c["kind"] == "pad" and (name.is_empty() or c["name"] == name) and (device < 0 or int(c["device"]) == device):
			out.append(c)
	return out


func _phones(name: String = "") -> Array:
	var out: Array = []
	for c: Dictionary in calls:
		if c["kind"] == "phone" and (name.is_empty() or c["name"] == name):
			out.append(c)
	return out


func _done(h: Node) -> void:
	root.remove_child(h)
	h.free()


func _haptics() -> void:
	var bus: Object
	var h: Node

	# Boost: one 120 ms punch at 70%.
	h = _make()
	bus = Events.bus()
	bus.boost.emit("player", true)
	_run_for(h, 0.3)
	var p := _pads("boost")
	ok(p.size() == 1, "boost is one call (got %d)" % p.size())
	if p.size() == 1:
		near(p[0]["strong"], 0.7, "boost strength")
		near(p[0]["seconds"], 0.12, "boost length")
	bus.boost.emit("player", false)
	ok(_pads("boost").size() == 1, "boost ending plays nothing")
	_done(h)

	# Skill used: a 90 ms double pulse at 50% (two 30 ms pulses, 30 ms apart).
	h = _make()
	bus = Events.bus()
	bus.skill_used.emit("p1", "afterglow")
	_run_for(h, 0.3)
	p = _pads("skill")
	ok(p.size() == 2, "skill is a double pulse (got %d calls)" % p.size())
	if p.size() == 2:
		near(p[0]["strong"], 0.5, "skill pulse strength")
		near(p[0]["seconds"], 0.03, "skill first pulse length")
		near(p[1]["seconds"], 0.03, "skill second pulse length")
		near(float(p[1]["t"]) - float(p[0]["t"]), 0.06, "skill pulses 30 ms apart", 0.005)
		near(float(p[1]["t"]) + 0.03 - float(p[0]["t"]), 0.09, "skill pattern lasts 90 ms", 0.005)
	var ph := _phones("skill")
	ok(ph.size() == 2, "skill on the phone is two short taps")
	_done(h)

	# At 30 frames a second the double pulse is still two pulses.
	h = _make()
	bus = Events.bus()
	bus.skill_used.emit("p1", "afterglow")
	_run_for(h, 0.3, 1.0 / 30.0)
	ok(_pads("skill").size() == 2, "skill double pulse survives 30 fps (got %d)" % _pads("skill").size())
	_done(h)

	# Ion Lance mark: a 3 s slow pulse at 30% (three 0.5 s pulses, one a second).
	h = _make()
	bus = Events.bus()
	bus.skill_mark.emit("meridian_bot", "player", true)
	_run_for(h, 3.5, 1.0 / 60.0)
	p = _pads("mark")
	ok(p.size() == 3, "mark is three slow pulses (got %d)" % p.size())
	if p.size() == 3:
		near(p[0]["strong"], 0.3, "mark strength")
		near(p[0]["seconds"], 0.5, "mark pulse length")
		near(float(p[2]["t"]) - float(p[0]["t"]), 2.0, "mark pulses one a second", 0.02)
		near(float(p[2]["t"]) + 0.5 - float(p[0]["t"]), 2.5, "mark pattern spans its 3 s window", 0.02)
	# Mark lifted early: the rest is dropped.
	calls.clear()
	bus.skill_mark.emit("meridian_bot", "player", true)
	_run_for(h, 0.1, 1.0 / 60.0)
	bus.skill_mark.emit("meridian_bot", "player", false)
	_run_for(h, 3.0, 1.0 / 60.0)
	ok(_pads("mark").size() == 1, "mark lifted stops the slow pulse (got %d)" % _pads("mark").size())
	# A mark on someone else does nothing.
	calls.clear()
	bus.skill_mark.emit("p1", "rook_bot", true)
	_run_for(h, 1.0, 1.0 / 60.0)
	ok(_pads().is_empty(), "marking a bot rumbles nobody")
	_done(h)

	# Speed rumble: wheels 10 to 25% with road texture; hover 8 to 18%, smooth, no texture.
	h = _make()
	var lo := 1.0
	var hi := 0.0
	var weak_seen := false
	for i in 240:
		var r := i / 239.0
		h.call("set_speed_ratio", "p1", r, false)
		h.call("advance", 1.0 / 60.0)
	for c: Dictionary in _pads("base"):
		lo = minf(lo, float(c["strong"]))
		hi = maxf(hi, float(c["strong"]))
		if float(c["weak"]) > 0.0:
			weak_seen = true
	near(lo, 0.10, "wheel speed rumble starts near 10%", 0.012)
	near(hi, 0.25, "wheel speed rumble tops at 25%", 0.006)
	ok(weak_seen, "wheels carry road texture on the weak motor")
	ok(_pads("base").size() < 240, "speed rumble is not sent every frame (%d calls)" % _pads("base").size())
	_done(h)
	h = _make()
	lo = 1.0
	hi = 0.0
	weak_seen = false
	for i in 240:
		h.call("set_speed_ratio", "p1", i / 239.0, true)
		h.call("advance", 1.0 / 60.0)
	for c: Dictionary in _pads("base"):
		lo = minf(lo, float(c["strong"]))
		hi = maxf(hi, float(c["strong"]))
		if float(c["weak"]) > 0.0:
			weak_seen = true
	near(lo, 0.08, "hover rumble starts near 8%", 0.012)
	near(hi, 0.18, "hover rumble tops at 18%", 0.006)
	ok(not weak_seen, "hover rumble has no road texture")
	# Steady speed on a hover car: no new calls except the hold refresh.
	calls.clear()
	for i in 60:
		h.call("set_speed_ratio", "p1", 0.5, true)
		h.call("advance", 1.0 / 60.0)
	ok(_pads("base").size() <= 3, "steady hover speed is smooth (%d calls a second)" % _pads("base").size())
	for c: Dictionary in _pads("base"):
		near(c["strong"], 0.13, "hover at half speed", 0.006)
	# Stops when the car stops reporting.
	calls.clear()
	_run_for(h, 1.0, 1.0 / 60.0)
	ok(calls.size() > 0 and calls[calls.size() - 1]["kind"] == "pad_stop", "stale speed stops the rumble")
	_done(h)

	# Drift: a 30% buzz on the weak motor while drifting, 60 ms pulse per filled cell.
	h = _make()
	bus = Events.bus()
	bus.drift_started.emit("player")
	_run_for(h, 0.2, 1.0 / 60.0)
	p = _pads("base")
	ok(p.size() >= 1 and absf(float(p[0]["weak"]) - 0.3) < 0.006, "drift buzz at 30% on the weak motor")
	bus.cell_filled.emit("player", 1)
	_run_for(h, 0.2, 1.0 / 60.0)
	p = _pads("cell")
	ok(p.size() == 1 and absf(float(p[0]["seconds"]) - 0.06) < EPS, "a 60 ms pulse per filled cell")
	ok(_phones("cell").size() == 1 and int(_phones("cell")[0]["ms"]) <= 30, "a filled cell is a short phone tap")
	var after_cell := _pads("base")
	ok(after_cell.size() >= 2 and absf(float(after_cell[after_cell.size() - 1]["weak"]) - 0.3) < 0.006, "drift buzz resumes after the cell pulse")
	bus.drift_ended.emit("player", true)
	_run_for(h, 0.1, 1.0 / 60.0)
	ok(calls[calls.size() - 1]["kind"] == "pad_stop", "drift ending stops the buzz")
	_done(h)

	# Unleash: 80% punch, then pulses with the engine until it ends.
	h = _make()
	bus = Events.bus()
	h.call("set_speed_ratio", "p1", 1.0, false)
	bus.unleash.emit("p1", true)
	for i in 60:
		h.call("set_speed_ratio", "p1", 1.0, false)
		h.call("advance", 1.0 / 60.0)
	p = _pads("unleash")
	ok(p.size() == 1 and absf(float(p[0]["strong"]) - 0.8) < EPS, "Unleash opens with an 80% punch")
	var beats := _pads("engine")
	ok(beats.size() >= 8, "Unleash pulses with the engine (%d beats in 1 s at top speed)" % beats.size())
	ok(_phones("unleash").size() == 3, "Unleash on the phone is a heavy three part pattern")
	ok(_phones("unleash").size() == 3 and int(_phones("unleash")[0]["ms"]) >= 60 and float(_phones("unleash")[0]["amp"]) >= 0.9, "Unleash on the phone opens heavy")
	bus.unleash.emit("p1", false)
	calls.clear()
	_run_for(h, 0.5, 1.0 / 60.0)
	ok(_pads("engine").is_empty(), "engine pulses end with Unleash")
	_done(h)

	# Contact: up to 100% for 250 ms by strength.
	h = _make()
	bus = Events.bus()
	bus.contact.emit("player", "wall", 2.0, Vector3.ZERO)
	_run_for(h, 0.3)
	bus.contact.emit("player", "rook", 30.0, Vector3.ZERO)
	_run_for(h, 0.3)
	bus.contact.emit("rook", "player", 30.0, Vector3.ZERO)
	_run_for(h, 0.3)
	p = _pads("contact")
	ok(p.size() == 2, "contact rumbles only the car that felt it (got %d)" % p.size())
	if p.size() == 2:
		near(p[0]["strong"], 0.2, "a light touch is a light rumble")
		near(p[1]["strong"], 1.0, "a hard hit is full strength")
		near(p[1]["seconds"], 0.25, "contact lasts 250 ms")
	_done(h)

	# Wreck: 100% for 400 ms, then silence until the respawn.
	h = _make()
	bus = Events.bus()
	bus.drift_started.emit("player")
	_run_for(h, 0.1)
	bus.wreck.emit("player", Vector3.ZERO, 20.0)
	_run_for(h, 0.05)
	p = _pads("wreck")
	ok(p.size() == 1 and absf(float(p[0]["strong"]) - 1.0) < EPS and absf(float(p[0]["seconds"]) - 0.4) < EPS, "wreck is 100% for 400 ms")
	_run_for(h, 0.3)
	ok(_phones("wreck").size() == 2, "wreck on the phone is a heavy two part pattern")
	calls.clear()
	_run_for(h, 0.5)
	bus.boost.emit("player", true)
	bus.contact.emit("player", "wall", 10.0, Vector3.ZERO)
	h.call("set_speed_ratio", "p1", 0.8, false)
	_run_for(h, 0.5)
	ok(_pads().is_empty(), "silence after a wreck (got %d calls)" % _pads().size())
	bus.respawned.emit("player")
	bus.boost.emit("player", true)
	_run_for(h, 0.2)
	ok(_pads("boost").size() == 1, "rumble comes back after the respawn")
	_done(h)

	# Gadget pickup: a double tick.
	h = _make()
	bus = Events.bus()
	bus.gadget_picked.emit("p1", "spike")
	_run_for(h, 0.3)
	p = _pads("pickup")
	ok(p.size() == 2 and float(p[0]["seconds"]) <= 0.03 and float(p[0]["strong"]) == 0.0, "pickup is a double tick on the weak motor")
	_done(h)

	# Phone only taps: takedown and the Knockout warning; never a constant buzz.
	h = _make()
	bus = Events.bus()
	bus.takedown.emit("player", "rook", "ram")
	bus.takedown.emit("rook", "player", "ram")
	bus.knockout_warning.emit("player")
	_run_for(h, 0.5)
	ok(_phones("takedown").size() == 1, "takedown by you is one phone tap; being taken down is not")
	ok(_phones("knockout").size() == 3, "Knockout warning is three short taps")
	_done(h)
	var longest := 0
	for c: Dictionary in _phones():
		longest = maxi(longest, int(c["ms"]))
	ok(longest <= 150, "no phone call longer than 150 ms (longest %d)" % longest)

	# Other cars and bots never vibrate anything.
	h = _make()
	bus = Events.bus()
	for car: String in ["rook", "ai_3", "wraith"]:
		bus.boost.emit(car, true)
		bus.skill_used.emit(car, "x")
		bus.cell_filled.emit(car, 1)
		bus.wreck.emit(car, Vector3.ZERO, 30.0)
		bus.gadget_picked.emit(car, "spike")
	_run_for(h, 0.5)
	ok(calls.is_empty(), "bot events give no calls (got %d)" % calls.size())
	_done(h)

	# Local players each get their own controller; only the first gets the phone.
	h = _make()
	bus = Events.bus()
	bus.boost.emit("p2", true)
	bus.boost.emit("p4", true)
	bus.skill_used.emit("p3", "x")
	_run_for(h, 0.2)
	ok(_pads("boost", 1).size() == 1, "p2 boost on controller 1")
	ok(_pads("boost", 3).size() == 1, "p4 boost on controller 3")
	ok(_pads("skill", 2).size() == 2, "p3 skill on controller 2")
	ok(_pads("", 0).is_empty(), "nothing on p1's controller")
	ok(_phones().is_empty(), "other players never buzz the phone")
	calls.clear()
	h.call("set_slot_device", "p2", 5)
	bus.boost.emit("p2", true)
	_run_for(h, 0.2)
	ok(_pads("boost", 5).size() == 1, "set_slot_device moves p2's rumble")
	calls.clear()
	bus.control_changed.emit("p2", "ai")
	bus.boost.emit("p2", true)
	_run_for(h, 0.2)
	ok(_pads("boost").is_empty(), "a slot taken over by a bot stops rumbling")
	_done(h)

	# Vibration at 0%: no controller calls at all. Half: half strength.
	h = _make()
	h.rumble_scale = 0.0
	bus = Events.bus()
	bus.boost.emit("player", true)
	bus.skill_used.emit("player", "x")
	bus.drift_started.emit("player")
	h.call("set_speed_ratio", "p1", 0.7, false)
	_run_for(h, 0.5)
	ok(_pads().is_empty(), "vibration 0%% gives no controller calls (got %d)" % _pads().size())
	_done(h)
	h = _make()
	h.rumble_scale = 0.5
	bus = Events.bus()
	bus.boost.emit("player", true)
	_run_for(h, 0.2)
	ok(_pads("boost").size() == 1 and absf(float(_pads("boost")[0]["strong"]) - 0.35) < EPS, "vibration 50% halves the boost punch")
	_done(h)

	# Launcher switch off: nothing anywhere.
	h = _make()
	h.launcher_on = false
	bus = Events.bus()
	bus.boost.emit("player", true)
	bus.wreck.emit("player", Vector3.ZERO, 20.0)
	bus.cell_filled.emit("player", 2)
	_run_for(h, 0.5)
	ok(calls.is_empty(), "the launcher's vibration switch silences everything")
	_done(h)

	# Haptics Light: first part only, half strength, half length. Off: no phone calls.
	h = _make()
	bus = Events.bus()
	bus.wreck.emit("player", Vector3.ZERO, 20.0)
	bus.respawned.emit("player")
	bus.gadget_picked.emit("player", "spike")
	_run_for(h, 0.5)
	var full_wreck := _phones("wreck")
	var full_pick := _phones("pickup")
	_done(h)
	h = _make()
	h.haptics_mode = "light"
	bus = Events.bus()
	bus.wreck.emit("player", Vector3.ZERO, 20.0)
	bus.respawned.emit("player")
	bus.gadget_picked.emit("player", "spike")
	_run_for(h, 0.5)
	var light_wreck := _phones("wreck")
	var light_pick := _phones("pickup")
	ok(light_wreck.size() == 1 and full_wreck.size() == 2, "Light thins the wreck to its first part")
	ok(light_pick.size() == 1 and full_pick.size() == 2, "Light thins the pickup to one tap")
	if light_wreck.size() == 1 and full_wreck.size() >= 1:
		near(light_wreck[0]["amp"], float(full_wreck[0]["amp"]) * 0.5, "Light halves the strength")
		ok(int(light_wreck[0]["ms"]) == roundi(int(full_wreck[0]["ms"]) * 0.5), "Light halves the length")
	ok(_pads("wreck").size() == 1, "Light leaves the controller as it is")
	_done(h)
	h = _make()
	h.haptics_mode = "off"
	bus = Events.bus()
	bus.wreck.emit("player", Vector3.ZERO, 20.0)
	bus.cell_filled.emit("player", 1)
	_run_for(h, 0.5)
	ok(_phones().is_empty(), "haptics Off sends nothing to the phone")
	_done(h)

	# Pause stops everything at once; the exit stops what it started.
	h = _make()
	h.set_process(true)
	bus = Events.bus()
	bus.drift_started.emit("player")
	bus.skill_mark.emit("x", "player", true)
	_run_for(h, 0.2)
	calls.clear()
	paused = true
	await process_frame
	ok(bool(h.call("is_paused")), "the game's pause reaches haptics")
	ok(calls.size() >= 1 and calls[0]["kind"] == "pad_stop", "pause stops the controller at once")
	var n_paused := calls.size()
	h.call("advance", 1.0)
	bus.boost.emit("player", true)
	await process_frame
	ok(calls.size() == n_paused, "nothing plays while paused")
	paused = false
	await process_frame
	ok(not bool(h.call("is_paused")), "unpaused again")
	h.set_process(false)
	bus.drift_started.emit("player")
	_run_for(h, 0.1)
	calls.clear()
	root.remove_child(h)
	ok(calls.size() >= 1 and calls[calls.size() - 1]["kind"] == "pad_stop", "leaving the tree stops the controller")
	var after := calls.size()
	bus.boost.emit("player", true)
	ok(calls.size() == after, "no longer listening after leaving")
	h.free()
	# The real hardware path is reachable without a sink (no controller here: nothing happens).
	var real: Node = Haptics.new()
	real.use_settings = false
	real.call("output", {"kind": "pad", "device": 0, "weak": 0.1, "strong": 0.1, "seconds": 0.05})
	real.call("output", {"kind": "pad_stop", "device": 0})
	ok(true, "hardware path runs headless")
	real.free()
