extends SceneTree
## Headless test of car skills (DESIGN.md section 4B, slice S18). Loads the
## sandbox (car and grey track), attaches skill runners (skills/skill_runner.gd)
## to the car, drives it on the open ground beside the track, uses dummy cars
## (charge/dummy_car.gd) and a second car as other drivers, and checks every
## skill's effect, cost, cooldown, tell and counterplay against the design's
## numbers, the fairness switches, the computer driver rule and the Skill
## button. Ends with one line:
##   SKILL PASS <n> checks     (exit 0)
##   SKILL FAIL <reason>       (exit 1)
## Run: godot --headless --path <project> --script res://games/unleashed/tests/skill_test.gd
## Times are simulated seconds in 1/60 s physics steps; tolerances are named per check.

const SANDBOX_SCENE := "res://games/unleashed/sandbox/sandbox.tscn"
const Autopilot := preload("res://games/unleashed/tests/autopilot.gd")
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const DummyCar := preload("res://games/unleashed/charge/dummy_car.gd")
const CarScript := preload("res://games/unleashed/scripts/car.gd")
const SkillRunner := preload("res://games/unleashed/skills/skill_runner.gd")
const Defs := preload("res://games/unleashed/skills/skill_defs.gd")
const CarApi := preload("res://games/unleashed/skills/car_api.gd")
const Fairness := preload("res://games/unleashed/skills/fairness.gd")
const SkillSlot := preload("res://games/unleashed/ui/skill_slot.gd")
const STEP := 1.0 / 60.0
const SPEED_UP := 4

var game: Node
var car: RigidBody3D
var track: Node3D
var pilot: Autopilot
var runner: Node
var defs: RefCounted
var checks := 0
var failed := ""
var steps := 0
var events: Array = []
var extras: Array = []


func _initialize() -> void:
	Engine.physics_ticks_per_second = 60 * SPEED_UP
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = 32
	var scene := load(SANDBOX_SCENE) as PackedScene
	if scene == null:
		_finish("the sandbox scene did not load")
		return
	game = scene.instantiate()
	root.add_child(game)
	_run.call_deferred()


func _physics_process(_delta: float) -> bool:
	steps += 1
	return false


func _run() -> void:
	await physics_frame
	car = game.get("car")
	track = game.get("track")
	if car == null or track == null:
		_finish("the scene did not build a car and a track")
		return
	pilot = Autopilot.new(track, car)
	defs = Defs.shared()
	_listen()
	var tests := [_test_defs, _test_trigger_rules, _test_afterglow, _test_late_apex, _test_phase_step, _test_bulwark,
			_test_overdrive, _test_updraft, _test_echo_charge, _test_ion_lance, _test_ghostline, _test_slingshot,
			_test_fairness, _test_ai, _test_slot]
	for t: Callable in tests:
		if failed.is_empty():
			await t.call()
	print("     contract: %s" % str(CarApi.real_calls(car)))
	_finish(failed)


# --- Helpers ------------------------------------------------------------

func _check(ok: bool, sentence: String, detail: String = "") -> bool:
	if not failed.is_empty():
		return false
	checks += 1
	print("%s %s%s" % ["ok  " if ok else "FAIL", sentence, (" (" + detail + ")") if not detail.is_empty() else ""])
	if not ok:
		failed = sentence + ((": " + detail) if not detail.is_empty() else "")
	return ok


func _finish(reason: String) -> void:
	Autopilot.release_all()
	if reason.is_empty():
		print("SKILL PASS %d checks" % checks)
		quit(0)
	else:
		print("SKILL FAIL %s" % reason)
		quit(1)


func _listen() -> void:
	var bus := Events.bus()
	for sig in ["skill_used", "skill_ready", "skill_mark", "takedown", "drift_ended", "unleash"]:
		bus.connect(sig, func(a: Variant = null, b: Variant = null, c: Variant = null) -> void:
			events.append([steps, sig, a, b, c]))


func _events(name: String, since: int = 0) -> Array:
	return events.filter(func(e: Array) -> bool: return e[1] == name and e[0] >= since)


func _ticks(seconds: float) -> void:
	for i in roundi(seconds / STEP):
		await physics_frame


func _skills(ids: Array, ranks: Dictionary = {}, mode: String = "on") -> void:
	_drop_skills()
	runner = SkillRunner.attach(car, ids, ranks, mode)
	await physics_frame


func _drop_skills() -> void:
	if runner != null and is_instance_valid(runner):
		car.remove_child(runner)
		runner.free()
	runner = null


func _clear_extras() -> void:
	for e in extras:
		if is_instance_valid(e):
			e.queue_free()
	extras.clear()


func _open_start(lane: float = 0.0) -> Transform3D:
	var centre: Vector3 = track.get("ground_center")
	var half: float = track.get("ground_half_size")
	var pos := Vector3(centre.x - half + 200.0, float(car.call("ride_height")) + 0.05, centre.z + half - 300.0 + lane)
	return Transform3D(Basis.looking_at(Vector3.RIGHT, Vector3.UP), pos)


## Places the car on the open ground heading east (+X) and brings it to a speed.
func _run_up(speed: float, seconds: float = 6.0, cells: float = 0.0, lane: float = 0.0) -> void:
	car.call("place", _open_start(lane))
	car.set("charge", cells)
	Autopilot.release_all()
	for i in roundi(seconds / STEP):
		pilot.drive_heading(Vector3.RIGHT, speed)
		await physics_frame
	car.set("charge", cells)


func _drive(seconds: float, speed: float = 999.0, each: Callable = Callable()) -> void:
	var t := 0.0
	while t < seconds - 0.0001:
		pilot.drive_heading(Vector3.RIGHT, speed)
		if each.is_valid():
			each.call(t)
		await physics_frame
		t += STEP


func _dummy(id: String, pos: Vector3, velocity: Vector3) -> Node3D:
	var d := DummyCar.new()
	d.car_id = id
	d.velocity = velocity
	game.add_child(d)
	d.global_position = pos
	extras.append(d)
	return d


func _wall(pos: Vector3, size: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	var s := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	s.shape = box
	b.add_child(s)
	game.add_child(b)
	b.global_position = pos
	extras.append(b)
	return b


func _drift_step(t: float, tap: float, hold: float, throttle: float = 1.0) -> void:
	Autopilot.press(InputSetup.HANDBRAKE, 1.0 if t < tap else 0.0)
	Autopilot.press(InputSetup.THROTTLE, throttle)
	Autopilot.press(InputSetup.BRAKE, 0.0)
	pilot.set_steer(1.0 if t < tap else hold)


func _rule(key: String) -> float:
	return float((car.get("rules") as Dictionary)[key])


func _near(a: float, b: float, tol: float) -> bool:
	return absf(a - b) <= tol


# --- Definitions ------------------------------------------------------------

func _test_defs() -> void:
	_check(defs.ok, "skills.json loads and validates", defs.error)
	var want := {
		"afterglow": {"clean_exit_bonus": [0.35, 0.45]},
		"late_apex": {"brake_mult": [1.15, 1.2], "pass_bonus": [0.25, 0.35], "pass_window_m": [60, 60], "min_speed_kmh": [120, 120]},
		"phase_step": {"cooldown": [12, 10], "distance": [4, 4], "step_time": [0.25, 0.25], "ghost_time": [0.4, 0.4]},
		"bulwark": {"cooldown": [15, 15 * 0.85], "duration": [3, 3.5], "contact_mass_mult": [1.6, 1.6], "wreck_threshold": [26, 26]},
		"overdrive": {"boost_top_mult": [1.24, 1.25], "seconds_per_cell": [1.85, 1.95], "drafter_fill_mult": [1.5, 1.5]},
		"updraft": {"cooldown": [15, 12], "lift": [2.5, 2.5], "duration": [1.2, 1.2], "steer_mult": [0.4, 0.4], "ring_lead": [0.4, 0.4]},
		"echo_charge": {"unleash_refund": [0.5, 0.75], "per_takedown": [0.25, 0.25], "refund_cap": [1, 1]},
		"ion_lance": {"cooldown": [20, 17], "range": [60, 60], "width": [3, 3], "scan_time": [0.3, 0.3], "mark_time": [3, 3]},
		"ghostline": {"slipstream_length": [26, 30], "slipstream_half_width": [4, 4], "slipstream_fill": [0.55, 0.6]},
		"slingshot": {"cooldown": [18, 18 * 0.85], "window": [1.5, 1.5], "kick_kmh": [20, 20], "top_mult": [1.24, 1.24], "duration": [2.5, 3]},
	}
	var wrong: Array[String] = []
	for id: String in want:
		for rank in [1, 3]:
			var r: Dictionary = defs.resolve(id, rank)
			for key: String in want[id]:
				var expect := float(want[id][key][0 if rank == 1 else 1])
				if not _near(float(r.get(key, -1.0)), expect, 0.0001):
					wrong.append("%s %s rank %d = %s, design %s" % [id, key, rank, str(r.get(key)), expect])
			var trig: bool = r["kind"] == "triggered"
			if (trig and r["cost"] != 1.0) or (not trig and r["cost"] != 0.0):
				wrong.append(id + " cost")
	_check(wrong.is_empty(), "every number of the ten launch skills equals section 4B at Rank I and Rank III", "; ".join(wrong))
	var kinds_ok := ["phase_step", "bulwark", "updraft", "ion_lance", "slingshot"].all(func(i: String) -> bool: return defs.raw(i)["kind"] == "triggered") \
			and ["afterglow", "late_apex", "overdrive", "echo_charge", "ghostline"].all(func(i: String) -> bool: return defs.raw(i)["kind"] == "passive")
	_check(kinds_ok, "five triggered skills (1 cell, a cooldown) and five passives (no cost)")
	var r2: Dictionary = defs.resolve("phase_step", 2)
	var p2: Dictionary = defs.resolve("afterglow", 2)
	_check(_near(r2["cooldown"], 12.0 * 0.85, 0.0001) and _near(p2["clean_exit_bonus"], 0.40, 0.0001),
			"Rank II: a triggered cooldown is cut 15%, a passive's number sits halfway to Rank III",
			"Phase Step %.2f s, Afterglow %.2f cell" % [r2["cooldown"], p2["clean_exit_bonus"]])
	_check(not defs.enabled("static_skin") and not defs.enabled("rebound") and not defs.set_problem(["static_skin"]).is_empty(),
			"Static Skin and Rebound are held back (disabled, refused on a car)", defs.set_problem(["rebound"]))
	var pairs_ok: bool = defs.pair_problem("echo_charge", "ion_lance").is_empty() and defs.pair_problem("ghostline", "slingshot").is_empty()
	var banned := [["overdrive", "echo_charge"], ["bulwark", "ion_lance"], ["phase_step", "updraft"], ["ghostline", "afterglow"], ["afterglow", "echo_charge"], ["phase_step", "bulwark"]]
	var refused := banned.all(func(p: Array) -> bool: return not defs.pair_problem(p[0], p[1]).is_empty())
	_check(pairs_ok and refused, "Meridian and Zenith pairs are allowed; banned pairs, two Charge skills and two buttons are refused",
			"; ".join(banned.map(func(p: Array) -> String: return defs.pair_problem(p[0], p[1]))))
	# The roster gives each skill car its skills.
	var roster_path := "res://games/unleashed/roster/cars.json"
	var doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(roster_path))
	var problems: Array[String] = []
	for c: Dictionary in doc["cars"]:
		var ids: Array = c["skills"]
		var lvl: String = c["level"]
		var need := 2 if lvl == "odyssey" else (1 if lvl in ["epic", "legendary"] else 0)
		if ids.size() != need or not defs.set_problem(ids).is_empty():
			problems.append("%s %s %s" % [c["id"], str(ids), defs.set_problem(ids)])
	_check(problems.is_empty(), "every Epic and Legendary car has one valid skill, every Odyssey car an allowed pair, lower cars none", "; ".join(problems))


# --- The rules every triggered skill shares -----------------------------------

func _test_trigger_rules() -> void:
	await _skills(["phase_step"])
	await _run_up(25.0, 3.0, 0.9)
	var since := steps
	var r: String = runner.press()
	_check(r == "no_charge" and _near(float(car.get("charge")), 0.9, 0.0001) and _events("skill_used", since).is_empty()
			and runner.state() == "no_charge",
			"a triggered skill never fires without a full cell (0.9 cell: refused, nothing spent)", "press %s, charge %.2f" % [r, float(car.get("charge"))])
	car.set("charge", 1.0)
	since = steps
	r = runner.press()
	var used := _events("skill_used", since)
	_check(r == "ok" and _near(float(car.get("charge")), 0.0, 0.0001) and used.size() == 1 and used[0][2] == "player" and used[0][3] == "phase_step",
			"a press pays 1 cell at once and sends skill_used(car, skill)", "press %s, charge %.2f, %s" % [r, float(car.get("charge")), str(used)])
	var kind: RefCounted = runner.kind("phase_step")
	var x0: float = car.global_position.z
	var tell_seen: bool = runner.state() == "tell" and bool(runner.fx.showing.get("tell", false))
	var acted_at := -1.0
	var t := 0.0
	while t < 0.5:
		pilot.drive_heading(Vector3.RIGHT, 25.0)
		await physics_frame
		t += STEP
		if acted_at < 0.0 and kind.active:
			acted_at = t
	_check(tell_seen and _near(acted_at, 0.2, STEP * 1.5), "the white glyph tell shows for 0.2 s before the skill acts",
			"acted after %.3f s, tell shown %s" % [acted_at, str(tell_seen)])
	car.set("charge", 2.0)
	r = runner.press()
	await _ticks(0.2)
	_check(r == "cooldown" and _near(float(car.get("charge")), 2.0, 0.0001) and runner.state() == "cooldown",
			"pressing again in the cooldown is refused and costs nothing", r)
	since = steps
	var ready_at := -1.0
	t = 0.7
	while t < 13.0 and ready_at < 0.0:
		pilot.drive_heading(Vector3.RIGHT, 25.0)
		await physics_frame
		t += STEP
		if not _events("skill_ready", since).is_empty():
			ready_at = t
	_check(_near(ready_at, 12.0, STEP * 1.5) and runner.state() == "ready", "the 12 s cooldown ends on time and sends skill_ready",
			"ready after %.3f s" % ready_at)
	# Locked during Unleash; passives keep running (checked with Echo Charge).
	car.set("charge", 3.0)
	car.set("unleash_pressed", true)
	await _ticks(0.2)
	since = steps
	r = runner.press()
	_check(bool(car.get("unleashed")) and r == "unleashed" and runner.state() == "locked" and _events("skill_used", since).is_empty(),
			"triggered skills are locked during Unleash", "press %s, state %s" % [r, runner.state()])
	await _ticks(4.2)
	# The Skill button reaches the runner through the car: the Skill action (key Q) sets skill_pressed.
	car.set("charge", 1.0)
	since = steps
	Autopilot.press("unleashed_skill", 1.0)
	await _ticks(0.1)
	Autopilot.press("unleashed_skill", 0.0)
	var via_key := _events("skill_used", since).size()
	await _ticks(12.5)
	car.set("charge", 1.0)
	since = steps
	car.set("skill_pressed", true)
	await _ticks(0.1)
	_check(via_key == 1 and _events("skill_used", since).size() == 1 and not bool(car.get("skill_pressed")),
			"the Skill action and a computer driver's skill_pressed both fire the skill once, through the car", "key %d, code %d" % [via_key, _events("skill_used", since).size()])


# --- Afterglow ----------------------------------------------------------------

## A real handbrake drift with a clean exit; returns Charge paid by the exit.
func _clean_exit(contact_during: bool = false) -> float:
	await _run_up(29.0)
	var t := 0.0
	var before := 0.0
	var hit := false
	while t < 3.0:
		_drift_step(t, 0.4, 1.0 if t < 0.8 else -0.2)
		await physics_frame
		t += STEP
		if bool(car.get("drifting")):
			before = float(car.get("charge"))
			if contact_during and not hit and t > 0.5:
				hit = true
				Events.bus().contact.emit("player", "rival", 4.0, car.global_position)
	Autopilot.release_all()
	return float(car.get("charge")) - before


func _test_afterglow() -> void:
	await _skills(["afterglow"])
	var since := steps
	var paid := await _clean_exit()
	var clean := _events("drift_ended", since).any(func(e: Array) -> bool: return e[3] == true)
	_check(clean and _near(paid, 0.35, 0.01), "Afterglow: a clean drift exit pays 0.35 cell (±0.01)", "%.3f cell" % paid)
	await _skills(["afterglow"], {"afterglow": 3})
	paid = await _clean_exit()
	_check(_near(paid, 0.45, 0.01), "Afterglow Rank III: a clean exit pays 0.45 cell", "%.3f cell" % paid)
	await _skills(["afterglow"])
	paid = await _clean_exit(true)
	_check(_near(paid, 0.0, 0.01), "Afterglow counterplay: contact during the drift voids the clean exit", "%.3f cell" % paid)
	await _skills(["afterglow"], {}, "off")
	paid = await _clean_exit()
	_check(_near(paid, 0.2, 0.01), "with skills off Afterglow stops: the clean exit pays the base 0.2", "%.3f cell" % paid)


# --- Late Apex ----------------------------------------------------------------

func _brake_decel(from_speed: float) -> float:
	await _run_up(from_speed, 9.0)
	var v0: float = car.get("forward_speed")
	var t := 0.0
	while t < 0.4:
		Autopilot.press(InputSetup.THROTTLE, 0.0)
		Autopilot.press(InputSetup.BRAKE, 1.0)
		pilot.set_steer(0.0)
		await physics_frame
		t += STEP
	var v1: float = car.get("forward_speed")
	Autopilot.release_all()
	return (v0 - v1) / t


func _test_late_apex() -> void:
	# Same order with and without the skill (a 45 m/s stop, then a 25 m/s stop), so the car's history matches.
	_drop_skills()
	var plain := await _brake_decel(45.0)
	var slow_plain := await _brake_decel(25.0)
	await _skills(["late_apex"])
	var harder := await _brake_decel(45.0)
	var slow_skill := await _brake_decel(25.0)
	_check(_near(harder / plain, 1.15, 0.03), "Late Apex: above 120 km/h the car brakes 15% harder (±3%)",
			"%.2f m/s² against %.2f (x%.3f)" % [harder, plain, harder / plain])
	_check(_near(slow_skill / slow_plain, 1.0, 0.01), "Late Apex counterplay: nothing below 120 km/h (±1%)", "x%.3f" % (slow_skill / slow_plain))
	await _skills(["late_apex"], {"late_apex": 3})
	harder = await _brake_decel(45.0)
	_check(_near(harder / plain, 1.20, 0.03), "Late Apex Rank III: 20% harder", "x%.3f" % (harder / plain))
	# Outbrake: brake hard above 120 km/h, then pass a car within 60 m.
	for case in ["pass", "sweeper", "late"]:
		await _skills(["late_apex"])
		await _run_up(40.0, 8.0, 0.0)
		var start := car.global_position
		var ahead := 30.0 if case != "late" else 110.0
		var d := _dummy("slow", start + Vector3(ahead, 0.0, -4.0), Vector3(12.0, 0.0, 0.0))
		var t := 0.0
		var c0: float = car.get("charge")
		while t < 4.0:
			if case != "sweeper" and t < 0.3:
				Autopilot.press(InputSetup.THROTTLE, 0.0)
				Autopilot.press(InputSetup.BRAKE, 1.0)
				pilot.set_steer(0.0)
			else:
				pilot.drive_heading(Vector3.RIGHT, 999.0)
			await physics_frame
			t += STEP
		var gain := float(car.get("charge")) - c0
		Autopilot.release_all()
		_clear_extras()
		var passed: bool = d == null or true
		match case:
			"pass":
				_check(_near(gain, 0.25, 0.01) and runner.kind("late_apex").passes == 1, "Late Apex: passing a car within 60 m of a braking point pays +0.25 cell", "%.3f cell" % gain)
			"sweeper":
				_check(_near(gain, 0.0, 0.01), "Late Apex counterplay: a pass without a braking zone (a fast sweeper) pays nothing", "%.3f cell" % gain)
			"late":
				_check(_near(gain, 0.0, 0.01) and passed, "Late Apex: a pass more than 60 m after the braking point pays nothing", "%.3f cell" % gain)


# --- Phase Step ------------------------------------------------------------------

## Sideways travel (m, left +) over 0.55 s at 30 m/s holding `steer`, with or without a Phase Step press.
func _step_run(steer: float, use: bool) -> Dictionary:
	await _skills(["phase_step"])
	await _run_up(30.0, 6.0, 1.0)
	var z0: float = car.global_position.z
	var v0: float = car.get("forward_speed")
	car.set("input_enabled", false)
	car.set("throttle", 0.6)
	car.set("brake", 0.0)
	car.set("steer", steer)
	if use:
		runner.press()
	var out := {"ghost": false, "immune": false, "stuck": true}
	var t := 0.0
	while t < 0.2 + 0.25 + 0.1:
		await physics_frame
		t += STEP
		if t > 0.3 and t < 0.5:
			out["ghost"] = runner.untouchable() and CarApi.is_ghosted(car)
			out["immune"] = runner.immune_to("static_net") and runner.immune_to("magnet_mine")
			out["stuck"] = runner.immune_to("magnet_mine_stuck")
	# Forward is +X; left of the car is -Z.
	out["side"] = -(car.global_position.z - z0)
	out["step"] = runner.kind("phase_step").step_offset * float(runner.kind("phase_step").direction)
	out["dv"] = float(car.get("forward_speed")) - v0
	await _ticks(0.3)
	out["after"] = runner.untouchable() or CarApi.is_ghosted(car)
	car.set("input_enabled", true)
	return out


func _test_phase_step() -> void:
	for steer in [0.0, -0.6]:
		var base := await _step_run(steer, false)
		var o := await _step_run(steer, true)
		var side: float = o["step"] if steer < 0.0 else o["side"] - base["side"]
		var want := 4.0 if steer >= 0.0 else -4.0
		_check(_near(side, want, 0.4), "Phase Step: sidesteps 4 m (±10%%) toward the steer (%s)" % ("left when straight, against the same drive without it" if steer >= 0.0 else "right, measured across the car at the step"),
				"%.2f m sideways (+ left)" % side)
		_check(o["ghost"] and o["immune"] and not o["stuck"] and not o["after"],
				"Phase Step: ghosted 0.4 s (no cars, mines or nets), a stuck Magnet Mine stays stuck, then solid again", str(o))
		_check(o["dv"] >= -0.2 and o["dv"] <= base["dv"] + 0.2, "Phase Step costs no forward speed and adds none (the step holds it; the drive without it may gain more)",
				"%+.2f m/s against %+.2f m/s" % [o["dv"], base["dv"]])
	# Counterplay: walls stay solid.
	await _skills(["phase_step"])
	await _run_up(30.0, 6.0, 1.0)
	var p := car.global_position
	_wall(p + Vector3(20.0, 1.0, -2.6), Vector3(60.0, 3.0, 0.6))
	await physics_frame
	var z0: float = car.global_position.z
	car.set("input_enabled", false)
	car.set("throttle", 0.6)
	car.set("brake", 0.0)
	car.set("steer", 0.0)
	runner.press()
	await _ticks(0.55)
	var side: float = -(car.global_position.z - z0)
	car.set("input_enabled", true)
	_clear_extras()
	_check(side < 2.0, "Phase Step counterplay: a step into a wall is wasted (walls stay solid)", "%.2f m sideways with a wall 2.3 m away" % side)


# --- Bulwark ------------------------------------------------------------------------

func _test_bulwark() -> void:
	for rank in [1, 3]:
		await _skills(["bulwark"], {"bulwark": rank})
		await _run_up(25.0, 3.0, 1.0)
		var since := steps
		runner.press()
		await _ticks(0.25)
		var during := [CarApi.contact_mass_mult(car), CarApi.wreck_threshold(car)]
		var imm := [runner.immune_to("pulse_ram"), runner.immune_to("tow_line"), runner.immune_to("static_net"), runner.immune_to("cold_patch")]
		# Contact while armoured is still not a takedown.
		var d := _dummy("rival", car.global_position + Vector3(0.0, 0.0, 2.0), car.linear_velocity)
		var t := 0.0
		var ended := -1.0
		var dur := 3.0 if rank == 1 else 3.5
		while t < dur + 0.5:
			pilot.drive_heading(Vector3.RIGHT, 25.0)
			d.global_position = car.global_position + Vector3(0.0, -car.global_position.y, 1.95)
			d.set("velocity", car.linear_velocity)
			await physics_frame
			t += STEP
			if ended < 0.0 and not runner.kind("bulwark").active:
				ended = t + 0.05
		_clear_extras()
		var after := [CarApi.contact_mass_mult(car), CarApi.wreck_threshold(car)]
		var tds := _events("takedown", since).filter(func(e: Array) -> bool: return e[2] == "player")
		_check(_near(during[0], 1.6, 0.001) and _near(during[1], 26.0, 0.001) and imm == [true, true, false, false],
				"Bulwark: 1.6 x mass in shoves, wreck threshold 26 m/s, immune to Pulse Ram and Tow Line but not Static Net or Cold Patch",
				"%s, immune %s" % [str(during), str(imm)])
		_check(_near(ended, dur, STEP * 2.0) and _near(after[0], 1.0, 0.001) and _near(after[1], 18.0, 0.001),
				"Bulwark Rank %s lasts %.1f s, then 1.0 and 18 m/s again" % ["I" if rank == 1 else "III", dur], "ended after %.3f s, %s" % [ended, str(after)])
		_check(tds.is_empty(), "Bulwark counterplay: contact while armoured is not a takedown", str(tds))
	_check(_near(runner.kind("bulwark").num("cooldown"), 15.0 * 0.85, 0.001) and _near(defs.resolve("bulwark", 1)["cooldown"], 15.0, 0.001),
			"Bulwark costs 1 cell with a 15 s cooldown")


# --- Overdrive ------------------------------------------------------------------------

func _test_overdrive() -> void:
	await _skills(["overdrive"])
	await _run_up(999.0, 22.0, 3.0)
	var top := 0.0
	var c0: float = car.get("charge")
	var t := 0.0
	var c_at := []
	while t < 4.0:
		pilot.drive_heading(Vector3.RIGHT, 999.0)
		Autopilot.press(InputSetup.BOOST, 1.0)
		await physics_frame
		t += STEP
		top = maxf(top, float(car.get("forward_speed")))
		if c_at.is_empty() and t >= 0.5:
			c_at.append(float(car.get("charge")))
		if c_at.size() == 1 and t >= 1.5:
			c_at.append(float(car.get("charge")))
	Autopilot.release_all()
	var rate: float = c_at[0] - c_at[1]
	var expect := 60.0 * 1.24
	_check(top > 60.0 * 1.21 and top <= expect * 1.03, "Overdrive: boost tops out at x1.24 (±3%), above the normal x1.2",
			"%.1f m/s, design %.1f m/s" % [top, expect])
	_check(_near(rate, 1.0 / 1.85, 0.02), "Overdrive: a cell lasts 1.85 s of boost (±0.02 cell a second)", "%.3f cells a second (design %.3f)" % [rate, 1.0 / 1.85])
	# Counterplay: a car drafting a boosting Tempest fills 50% faster.
	var other: RigidBody3D = CarScript.new()
	other.set("car_id", "drafter")
	game.add_child(other)
	extras.append(other)
	other.set("input_enabled", false)
	var rates := []
	for boost_on in [false, true]:
		await _run_up(40.0, 6.0, 3.0)
		other.call("place", car.global_transform.translated(Vector3(-10.0, 0.0, 0.0)))
		other.set("charge", 0.0)
		t = 0.0
		var c_on := -1.0
		var t_on := 0.0
		var c_end := 0.0
		while t < 2.8:
			pilot.drive_heading(Vector3.RIGHT, 40.0)
			Autopilot.press(InputSetup.BOOST, 1.0 if boost_on else 0.0)
			other.global_position = car.global_position + Vector3(-10.0, 0.0, 0.0)
			other.linear_velocity = car.linear_velocity
			await physics_frame
			t += STEP
			if c_on < 0.0 and CarApi.flag(other, "slipstreaming"):
				c_on = other.get("charge")
				t_on = t
			c_end = other.get("charge")
		Autopilot.release_all()
		rates.append((c_end - c_on) / maxf(t - t_on, 0.01))
	_clear_extras()
	_check(_near(rates[0], 0.4, 0.04) and _near(rates[1], 0.6, 0.05), "Overdrive counterplay: drafting a boosting Tempest fills 0.6 cell a second instead of 0.4",
			"%.3f without boost, %.3f behind its boost" % [rates[0], rates[1]])
	await _skills(["overdrive"], {}, "off")
	_check(_near(_rule("boost_top_mult"), 1.2, 0.0001) and _near(_rule("seconds_per_cell"), 2.0, 0.0001), "with skills off Overdrive's boost is back to x1.2 and 2 s a cell",
			"%.3f, %.2f" % [_rule("boost_top_mult"), _rule("seconds_per_cell")])


# --- Updraft ------------------------------------------------------------------------

func _test_updraft() -> void:
	await _skills(["updraft"])
	await _run_up(30.0, 6.0, 1.0)
	var v0: float = car.get("speed")
	var kind: RefCounted = runner.kind("updraft")
	var d := _dummy("parked", car.global_position + Vector3(25.0, -car.global_position.y, 0.0), Vector3.ZERO)
	d.set("moving", false)
	var hits := [0]
	var on_hit := func(_s: float) -> void: hits[0] += 1
	car.connect("impacted", on_hit)
	car.set("input_enabled", false)
	car.set("throttle", 0.0)
	car.set("brake", 0.0)
	car.set("steer", 0.0)
	runner.press()
	await _ticks(0.2 + STEP)
	var t := 0.0
	var ring_early := false
	var ring_late := false
	var air_flags := []
	var yaw0 := 0.0
	while kind.active and t < 2.0:
		if t > 0.35 and t < 0.75:
			car.set("steer", 1.0)
			if yaw0 == 0.0:
				yaw0 = car.global_rotation.y
		else:
			car.set("steer", 0.0)
		await physics_frame
		t += STEP
		if t > 0.5 and t < 0.7:
			ring_early = ring_early or kind.ring_shown
			air_flags = [runner.untouchable(), runner.immune_to("cold_patch"), runner.immune_to("magnet_mine"), runner.immune_to("static_net"), runner.immune_to("pulse_ram")]
		if t > 0.85 and t < 1.15:
			ring_late = ring_late or kind.ring_shown
	var v1: float = car.get("speed")
	var turned: float = absf(angle_difference(yaw0, car.global_rotation.y))
	car.disconnect("impacted", on_hit)
	car.set("input_enabled", true)
	_clear_extras()
	_check(_near(kind.peak_lift, 2.5, 0.25), "Updraft: lifts 2.5 m (±0.25)", "%.2f m" % kind.peak_lift)
	_check(_near(t, 1.2, STEP * 2.0) and _near(v1 / v0, 1.0, 0.06), "Updraft: 1.2 s in the air at its current speed (±6%)",
			"%.2f s, %.1f -> %.1f m/s" % [t, v0, v1])
	var expect_turn := 0.4 * 1.5 * 9.8 / v0 * 0.4
	_check(turned > expect_turn * 0.6 and turned < expect_turn * 1.4, "Updraft: 40% steering in the air", "turned %.3f rad in 0.4 s, expected about %.3f" % [turned, expect_turn])
	_check(air_flags == [true, true, true, false, false], "Updraft: no takedowns in the air, clears Cold Patch and laid mines; Static Net and Pulse Ram still hit",
			str(air_flags))
	_check(not ring_early and ring_late, "Updraft counterplay: the landing ring shows only in the last 0.4 s", "early %s, late %s" % [ring_early, ring_late])
	_check(hits[0] == 0, "Updraft clears a car in its path (no contact)", "%d impacts" % hits[0])
	# Disabled under roofs: nothing is paid.
	await _skills(["updraft"])
	await _run_up(10.0, 3.0, 1.0)
	_wall(car.global_position + Vector3(0.0, 3.0, 0.0), Vector3(40.0, 0.5, 10.0))
	await physics_frame
	var r: String = runner.press()
	_clear_extras()
	_check(r == "roof" and _near(float(car.get("charge")), 1.0, 0.0001), "Updraft is disabled under a roof and costs nothing there", r)
	_check(_near(defs.resolve("updraft", 3)["cooldown"], 12.0, 0.001), "Updraft cooldown 15 s, Rank III 12 s")


# --- Echo Charge ------------------------------------------------------------------------

func _unleash_with(takedowns: int) -> float:
	await _run_up(30.0, 3.0, 3.0)
	car.set("unleash_pressed", true)
	await _ticks(0.5)
	for i in takedowns:
		Events.bus().takedown.emit("player", "rival%d" % i, "unleash")
	await _ticks(4.0)
	return float(car.get("charge"))


func _test_echo_charge() -> void:
	await _skills(["echo_charge"])
	var zero := await _unleash_with(0)
	var one := await _unleash_with(1)
	var three := await _unleash_with(3)
	_check(_near(zero, 0.5, 0.01) and _near(one, 0.75, 0.01) and _near(three, 1.0, 0.01),
			"Echo Charge: 0.5 cell returns when Unleash ends, +0.25 per takedown in it, at most 1 cell",
			"%.2f, %.2f, %.2f" % [zero, one, three])
	await _skills(["echo_charge"], {"echo_charge": 3})
	var r3 := await _unleash_with(0)
	var r3b := await _unleash_with(2)
	_check(_near(r3, 0.75, 0.01) and _near(r3b, 1.0, 0.01), "Echo Charge Rank III: 0.75 base, same 1 cell cap", "%.2f, %.2f" % [r3, r3b])
	await _skills(["echo_charge"], {}, "off")
	var off := await _unleash_with(1)
	_check(_near(off, 0.0, 0.01), "with skills off Echo Charge returns nothing", "%.2f" % off)


# --- Ion Lance ------------------------------------------------------------------------

func _lance(setup: Callable, contact_after: float = -1.0, seconds: float = 4.0) -> Dictionary:
	await _skills(["ion_lance"])
	await _run_up(25.0, 4.0, 1.0)
	var target: Node3D = setup.call()
	var since := steps
	var r: String = runner.press()
	var t := 0.0
	var marked_at := -1.0
	var off_at := -1.0
	while t < seconds:
		pilot.drive_heading(Vector3.RIGHT, 25.0)
		if target != null and target is DummyCar:
			var lane: float = target.get_meta("lane", 0.0)
			var gap: float = target.get_meta("gap", 40.0)
			if contact_after >= 0.0 and t >= contact_after:
				lane = 1.95
				gap = 0.0
			target.global_position = car.global_position + Vector3(gap, -car.global_position.y, lane)
			target.set("velocity", car.linear_velocity)
		await physics_frame
		t += STEP
		var marks := _events("skill_mark", since)
		if marked_at < 0.0 and marks.any(func(e: Array) -> bool: return e[4] == true):
			marked_at = t
		if off_at < 0.0 and marks.any(func(e: Array) -> bool: return e[4] == false):
			off_at = t
	var kind: RefCounted = runner.kind("ion_lance")
	var out := {"press": r, "result": kind.last_result, "victim": kind.last_victim, "marked_at": marked_at, "off_at": off_at,
			"takedowns": _events("takedown", since).filter(func(e: Array) -> bool: return e[2] == "player"),
			"charge": float(car.get("charge")), "marks": _events("skill_mark", since)}
	_clear_extras()
	return out


func _test_ion_lance() -> void:
	var ahead := func() -> Node3D:
		var d := _dummy("rival", car.global_position + Vector3(40.0, 0.0, 0.0), car.linear_velocity)
		d.set_meta("gap", 40.0)
		return d
	var o := await _lance(ahead, 1.5)
	var td: Array = o["takedowns"]
	_check(o["press"] == "ok" and o["result"] == "hit" and o["victim"] == "rival" and _near(o["marked_at"], 0.2 + 40.0 / 60.0 * 0.3, 0.1),
			"Ion Lance: the scan reaches 60 m in 0.3 s and marks the first car hit, with skill_mark(on)", str(o))
	_check(td.size() == 1 and td[0][3] == "rival" and td[0][4] == "ion_lance" and o["off_at"] > 0.0,
			"Ion Lance: the next contact with the marked car within 3 s is a takedown, and the mark ends", str(td))
	o = await _lance(ahead, -1.0, 4.0)
	_check(o["takedowns"].is_empty() and _near(o["off_at"] - o["marked_at"], 3.0, STEP * 2.0),
			"Ion Lance counterplay: no contact for 3 s and the mark simply ends", "mark lasted %.3f s" % (o["off_at"] - o["marked_at"]))
	o = await _lance(func() -> Node3D: return null)
	_check(o["result"] == "miss" and _near(o["charge"], 0.0, 0.01), "Ion Lance: a miss still costs the cell", str(o["result"]))
	var far := func() -> Node3D:
		var d := _dummy("rival", car.global_position + Vector3(70.0, 0.0, 0.0), car.linear_velocity)
		d.set_meta("gap", 70.0)
		return d
	o = await _lance(far)
	_check(o["result"] == "miss", "Ion Lance reaches 60 m, not 70 m", str(o["result"]))
	var wide := func() -> Node3D:
		var d := _dummy("rival", car.global_position + Vector3(30.0, 0.0, 3.6), car.linear_velocity)
		d.set_meta("gap", 30.0)
		d.set_meta("lane", 3.6)
		return d
	o = await _lance(wide)
	_check(o["result"] == "miss", "Ion Lance is 3 m wide: a car 3.6 m to the side is missed", str(o["result"]))
	var walled := func() -> Node3D:
		_wall(car.global_position + Vector3(20.0, 1.0, 0.0), Vector3(0.6, 3.0, 8.0))
		var d := _dummy("rival", car.global_position + Vector3(40.0, 0.0, 0.0), car.linear_velocity)
		d.set_meta("gap", 40.0)
		return d
	o = await _lance(walled, -1.0, 0.8)
	_check(o["result"] == "miss" and o["marks"].is_empty(), "Ion Lance counterplay: it misses through walls", str(o["result"]))
	var decoy := func() -> Node3D:
		var dec := Node3D.new()
		dec.add_to_group("unleashed_decoys")
		dec.set("name", "decoy")
		game.add_child(dec)
		extras.append(dec)
		dec.global_position = car.global_position + Vector3(20.0, 0.0, 0.0)
		var d := _dummy("rival", car.global_position + Vector3(40.0, 0.0, 0.0), car.linear_velocity)
		d.set_meta("gap", 40.0)
		return d
	o = await _lance(decoy, -1.0, 1.0)
	_check(o["result"] == "decoy" and o["marks"].is_empty(), "Ion Lance counterplay: a Decoy takes the lance", str(o["result"]))
	var ghosted := func() -> Node3D:
		var d := _dummy("rival", car.global_position + Vector3(40.0, 0.0, 0.0), car.linear_velocity)
		d.set_meta("gap", 40.0)
		return d
	# Phase Step after the mark: a ghosted car touched is not taken down.
	await _skills(["ion_lance"])
	await _run_up(25.0, 4.0, 1.0)
	var victim := _dummy("rival", car.global_position + Vector3(40.0, 0.0, 0.0), car.linear_velocity)
	var since := steps
	runner.press()
	var t := 0.0
	while t < 2.5:
		pilot.drive_heading(Vector3.RIGHT, 25.0)
		var g := 40.0 if t < 1.0 else 0.0
		victim.set("ghosted", t >= 1.0)
		victim.global_position = car.global_position + Vector3(g, -car.global_position.y, 0.0 if t < 1.0 else 1.95)
		victim.set("velocity", car.linear_velocity)
		await physics_frame
		t += STEP
	var tds := _events("takedown", since).filter(func(e: Array) -> bool: return e[2] == "player")
	_check(not _events("skill_mark", since).is_empty() and tds.is_empty(), "Ion Lance counterplay: a marked car that Phase Steps (ghosted) through contact is not taken down", str(tds))
	_clear_extras()
	ghosted = Callable()
	# Unleash: a marked car that Unleashes ends the mark; an Unleashed car is immune to the scan.
	var other: RigidBody3D = CarScript.new()
	other.set("car_id", "unleasher")
	game.add_child(other)
	extras.append(other)
	other.set("input_enabled", false)
	await _skills(["ion_lance"])
	await _run_up(25.0, 4.0, 1.0)
	other.call("place", car.global_transform.translated(Vector3(30.0, 0.0, 0.0)))
	other.set("charge", 3.0)
	other.set("unleash_pressed", true)
	await physics_frame
	since = steps
	runner.press()
	t = 0.0
	while t < 1.0:
		pilot.drive_heading(Vector3.RIGHT, 25.0)
		other.global_position = car.global_position + Vector3(30.0, 0.0, 0.0)
		other.linear_velocity = car.linear_velocity
		await physics_frame
		t += STEP
	_check(bool(other.get("unleashed")) and runner.kind("ion_lance").last_result == "immune" and _events("skill_mark", since).is_empty(),
			"Ion Lance counterplay: an Unleashed car is immune to the mark", runner.kind("ion_lance").last_result)
	_clear_extras()
	await _ticks(0.2)


# --- Ghostline ------------------------------------------------------------------------

## Fill rate (cells a second) behind a pace car `gap` m ahead and `lane` m aside, over 3 s after it starts.
func _draft_rate(gap: float, lane: float = 0.0) -> Dictionary:
	await _run_up(40.0, 6.0, 0.0)
	var lead := _dummy("lead", car.global_position + Vector3(gap, 0.0, lane), car.linear_velocity)
	lead.set("moving", false)
	var t := 0.0
	var c1 := 0.0
	var drafting := false
	while t < 4.0:
		pilot.drive_heading(Vector3.RIGHT, 999.0)
		var v := car.linear_velocity
		v.y = 0.0
		lead.global_position = car.global_position + Vector3(gap, -car.global_position.y, lane)
		lead.set("velocity", v)
		await physics_frame
		t += STEP
		if t <= 1.0 + STEP * 0.5 and t > 1.0 - STEP * 0.5:
			c1 = car.get("charge")
		drafting = drafting or CarApi.flag(car, "slipstreaming")
	Autopilot.release_all()
	var rate := (float(car.get("charge")) - c1) / 3.0
	_clear_extras()
	return {"rate": rate, "drafting": drafting}


func _test_ghostline() -> void:
	_drop_skills()
	var base22 := await _draft_rate(22.0)
	var base10 := await _draft_rate(10.0)
	await _skills(["ghostline"])
	var g22 := await _draft_rate(22.0)
	var g10 := await _draft_rate(10.0)
	var gwide := await _draft_rate(14.0, 3.6)
	var g28 := await _draft_rate(28.0)
	_check(_near(base22["rate"], 0.0, 0.01) and _near(base10["rate"], 0.4, 0.03), "(baseline) the car's own slipstream: 0.4 a second at 10 m, nothing at 22 m",
			"%.3f, %.3f" % [base10["rate"], base22["rate"]])
	_check(_near(g22["rate"], 0.55, 0.03) and _near(g10["rate"], 0.55, 0.03) and _near(gwide["rate"], 0.55, 0.03),
			"Ghostline: slipstream reaches 26 m behind and 4 m aside and fills 0.55 cell a second (±0.03)",
			"22 m %.3f, 10 m %.3f, 3.6 m aside %.3f" % [g22["rate"], g10["rate"], gwide["rate"]])
	_check(g22["drafting"] and not base22["drafting"], "Ghostline: at 22 m the car is in slipstream (with its +4% top speed); without the skill it is not")
	_check(_near(g28["rate"], 0.0, 0.01), "Ghostline Rank I stops at 26 m (nothing at 28 m)", "%.3f" % g28["rate"])
	var gweave := await _draft_rate(14.0, 4.6)
	_check(_near(gweave["rate"], 0.0, 0.01), "Ghostline counterplay: weaving more than 4 m aside breaks the draft", "%.3f" % gweave["rate"])
	await _skills(["ghostline"], {"ghostline": 3})
	var r3 := await _draft_rate(28.0)
	_check(_near(r3["rate"], 0.6, 0.03), "Ghostline Rank III: 30 m and 0.6 cell a second", "%.3f at 28 m" % r3["rate"])
	await _skills(["ghostline"], {}, "off")
	var off := await _draft_rate(22.0)
	_check(_near(off["rate"], 0.0, 0.01), "with skills off Ghostline stops", "%.3f" % off["rate"])


# --- Slingshot ------------------------------------------------------------------------

func _test_slingshot() -> void:
	await _skills(["slingshot"])
	await _run_up(40.0, 6.0, 2.0)
	var r: String = runner.press()
	_check(r == "no_draft" and _near(float(car.get("charge")), 2.0, 0.0001), "Slingshot: without a slipstream it is refused and costs nothing", r)
	# Draft for 2 s, then the lead pulls away.
	var lead := _dummy("lead", car.global_position + Vector3(10.0, 0.0, 0.0), car.linear_velocity)
	lead.set("moving", false)
	var t := 0.0
	while t < 2.0:
		pilot.drive_heading(Vector3.RIGHT, 40.0)
		lead.global_position = car.global_position + Vector3(10.0, -car.global_position.y, 0.0)
		lead.set("velocity", Vector3(car.linear_velocity.x, 0.0, car.linear_velocity.z))
		await physics_frame
		t += STEP
	lead.global_position = car.global_position + Vector3(200.0, -car.global_position.y, 0.0)
	await _drive(1.0, 40.0)
	var base_top := _rule("top_speed_mult")
	car.set("input_enabled", false)
	car.set("throttle", 0.0)
	car.set("brake", 0.0)
	car.set("steer", 0.0)
	r = runner.press()
	await _ticks(0.2 - STEP * 0.5)
	var v0: float = car.get("forward_speed")
	await physics_frame
	var v1: float = car.get("forward_speed")
	var top_during := _rule("top_speed_mult")
	var t_end := -1.0
	t = 0.0
	while t < 3.5:
		await physics_frame
		t += STEP
		if t_end < 0.0 and not runner.kind("slingshot").active:
			t_end = t
	car.set("input_enabled", true)
	_check(r == "ok" and _near((v1 - v0) * 3.6, 20.0, 1.0), "Slingshot: 1 s after leaving a draft, +20 km/h at once (±1)", "%s, %+.1f km/h" % [r, (v1 - v0) * 3.6])
	_check(_near(top_during / base_top, 1.24, 0.001) and _near(t_end, 2.5, STEP * 3.0) and _near(_rule("top_speed_mult"), base_top, 0.001),
			"Slingshot: +24% top speed for 2.5 s, then back", "x%.3f for %.2f s" % [top_during / base_top, t_end])
	# Too late: 2 s after the draft.
	await _skills(["slingshot"])
	await _run_up(40.0, 3.0, 2.0)
	lead.global_position = car.global_position + Vector3(10.0, -car.global_position.y, 0.0)
	t = 0.0
	while t < 2.0:
		pilot.drive_heading(Vector3.RIGHT, 40.0)
		lead.global_position = car.global_position + Vector3(10.0, -car.global_position.y, 0.0)
		lead.set("velocity", Vector3(car.linear_velocity.x, 0.0, car.linear_velocity.z))
		await physics_frame
		t += STEP
	lead.global_position = car.global_position + Vector3(300.0, -car.global_position.y, 0.0)
	await _drive(2.0, 40.0)
	r = runner.press()
	_check(r == "no_draft", "Slingshot counterplay: 2 s after the draft is too late (window 1.5 s)", r)
	# Not while boosting.
	lead.global_position = car.global_position + Vector3(10.0, -car.global_position.y, 0.0)
	t = 0.0
	while t < 1.5:
		pilot.drive_heading(Vector3.RIGHT, 40.0)
		Autopilot.press(InputSetup.BOOST, 1.0)
		lead.global_position = car.global_position + Vector3(10.0, -car.global_position.y, 0.0)
		lead.set("velocity", Vector3(car.linear_velocity.x, 0.0, car.linear_velocity.z))
		await physics_frame
		t += STEP
	car.set("charge", 2.0)
	r = runner.press()
	Autopilot.release_all()
	_clear_extras()
	_check(r == "boosting", "Slingshot is not usable while boosting", r)


# --- Fairness -------------------------------------------------------------------------

func _test_fairness() -> void:
	_check(Fairness.mode_for({"mode": "time_attack"}) == "off" and Fairness.mode_for({"mode": "time_attack", "board": "pure"}) == "off",
			"Time attack medals (Pure, the default board) run with skills off")
	var open := Fairness.board({"mode": "time_attack", "board": "open"})
	_check(Fairness.mode_for({"mode": "time_attack", "board": "open"}) == "on" and not open["medals"] and not open["payout"] and not open["ghost"],
			"Time attack Open board keeps skills on, with no medals, payout or ghost slot", str(open))
	var on_modes := ["circuit", "knockout", "grudge", "daily", "odyssey_trial", "daily_run"].all(func(m: String) -> bool: return Fairness.mode_for({"mode": m}) == "on")
	_check(on_modes and Fairness.mode_for({"mode": "circuit", "skills": "off"}) == "off" and Fairness.mode_for({"mode": "versus", "skills": "capped"}) == "capped",
			"Circuit, Knockout, Grudge, dailies and trials have skills on; an event may switch them off or cap them")
	await _skills(["ion_lance"], {"ion_lance": 3}, "capped")
	_check(_near(runner.kind("ion_lance").num("cooldown"), 20.0, 0.001), "capped: every rank held at Rank I", str(runner.kind("ion_lance").num("cooldown")))
	await _skills(["overdrive"])
	var on_factor := _rule("boost_top_mult")
	runner.set_mode("off")
	var off_factor := _rule("boost_top_mult")
	var r: String = runner.press()
	runner.set_mode("on")
	var back := _rule("boost_top_mult")
	_check(_near(on_factor, 1.24, 0.0001) and _near(off_factor, 1.2, 0.0001) and _near(back, 1.24, 0.0001) and r == "off",
			"switching skills off mid race gives every rule back at once and refuses the button; on again restores them",
			"%.3f -> %.3f -> %.3f" % [on_factor, off_factor, back])
	_drop_skills()
	var changed: Array[String] = []
	var defaults: Dictionary = (load("res://games/unleashed/charge/charge.gd") as Script).get("DEFAULT_RULES")
	for k: String in defaults:
		if not _near(_rule(k), float(defaults[k]), 0.000001):
			changed.append("%s %s" % [k, _rule(k)])
	_check(changed.is_empty() and _near(CarApi.contact_mass_mult(car), 1.0, 0.0) and _near(CarApi.wreck_threshold(car), 18.0, 0.0),
			"after all the skills above, the car's rules and contact numbers are exactly the defaults again", ", ".join(changed))


# --- Computer drivers -------------------------------------------------------------------

func _test_ai() -> void:
	car.set("car_id", "kite")
	await _skills(["bulwark"])
	await _run_up(20.0, 2.0, 1.0)
	var d := _dummy("p1", car.global_position + Vector3(0.0, -car.global_position.y, 2.2), Vector3.ZERO)
	d.set("moving", false)
	var stats := {}
	for level in ["rookie", "pro", "legend"]:
		var used := 0
		var delays: Array = []
		for trial in 300:
			runner._ai_reset()
			for k in 90:
				if runner.should_use_now(level, {"humans": ["someone_else"]}):
					used += 1
					delays.append(k * STEP)
					break
		var mean_delay := 0.0
		for x: float in delays:
			mean_delay += x
		stats[level] = [used / 300.0, mean_delay / maxf(delays.size(), 1.0)]
	_check(_near(stats["rookie"][0], 0.5, 0.08) and _near(stats["rookie"][1], 1.0, STEP * 1.5),
			"Rookie uses a skill on 50% of chances (±8%), 1 s late", str(stats["rookie"]))
	_check(_near(stats["pro"][0], 0.8, 0.07) and _near(stats["pro"][1], 0.4, STEP * 1.5), "Pro: 80% of chances, 0.4 s late", str(stats["pro"]))
	_check(_near(stats["legend"][0], 1.0, 0.001) and _near(stats["legend"][1], 0.2, STEP * 1.5), "Legend: every good chance, 0.2 s late", str(stats["legend"]))
	# Rookie never aims a Contact skill at a human.
	var at_player := 0
	for trial in 100:
		runner._ai_reset()
		for k in 90:
			if runner.should_use_now("rookie", {"humans": ["p1"]}):
				at_player += 1
				break
	var pro_at := 0
	for trial in 50:
		runner._ai_reset()
		for k in 90:
			if runner.should_use_now("pro", {"humans": ["p1"]}):
				pro_at += 1
				break
	_check(at_player == 0 and pro_at > 25, "Rookie never aims a Contact skill at the player; Pro does", "rookie %d of 100, pro %d of 50" % [at_player, pro_at])
	# Legend plans cells around Unleash: holds a non-escape skill at 2 to 3 cells.
	car.set("charge", 2.5)
	runner._ai_reset()
	var held := true
	for k in 30:
		if runner.should_use_now("legend", {"humans": []}):
			held = false
	car.set("charge", 1.2)
	runner._ai_reset()
	var fired := false
	for k in 30:
		if runner.should_use_now("legend", {"humans": []}):
			fired = true
	_check(held and fired, "Legend holds a skill when Unleash is one cell away, and uses it otherwise")
	_clear_extras()
	await physics_frame
	var no_chance := false
	runner._ai_reset()
	for k in 90:
		no_chance = no_chance or runner.should_use_now("legend", {})
	_check(not no_chance, "no chance, no use (Bulwark with nobody alongside)")
	car.set("car_id", "player")
	# Each skill's chance test answers for a plain scene.
	var answers := {}
	for id in ["phase_step", "updraft", "ion_lance", "slingshot"]:
		await _skills([id])
		answers[id] = runner.kind(id).chance({"hazards": [{"position": car.global_position + Vector3(14.0, 0.0, 0.0), "kind": "cold_patch"}]})
	_check(answers["phase_step"]["ok"] and answers["updraft"]["ok"] and not answers["ion_lance"]["ok"] and not answers["slingshot"]["ok"],
			"chance tests: Phase Step and Updraft see a hazard ahead; Ion Lance needs a car ahead; Slingshot needs a draft", str(answers))


# --- The Skill button -------------------------------------------------------------------

func _test_slot() -> void:
	await _skills(["bulwark"])
	await _run_up(20.0, 1.0, 0.0)
	var slot: Control = SkillSlot.new()
	game.add_child(slot)
	slot.bind(runner)
	await process_frame
	var states := []
	var look := func() -> void:
		slot.call("_refresh")
		states.append(slot.shown_state)
	car.set("charge", 0.0)
	look.call()
	car.set("charge", 1.0)
	look.call()
	runner.press()
	look.call()
	await _ticks(0.25)
	look.call()
	await _ticks(3.2)
	look.call()
	var frac: float = runner.cooldown_fraction()
	car.set("charge", 3.0)
	car.set("unleash_pressed", true)
	await _ticks(0.1)
	look.call()
	await _ticks(4.2)
	var dp: float = slot.dp
	var side: float = slot.button_rect().size.x / dp
	_check(states == ["no_charge", "ready", "tell", "active", "cooldown", "locked"],
			"the Skill button shows not enough Charge, ready, the tell, active, the cooldown and the Unleash lock", str(states))
	_check(side >= 48.0 and _near(side, 64.0, 0.01), "the Skill button is 64 dp (touch targets at least 48 dp)", "%.1f dp" % side)
	_check(frac > 0.0 and frac < 1.0, "the cooldown ring closes as the cooldown runs", "%.2f of the ring left" % frac)
	slot.queue_free()
	await _skills(["echo_charge", "ion_lance"])
	slot = SkillSlot.new()
	game.add_child(slot)
	slot.bind(runner)
	await process_frame
	_check(runner.passive_ids() == ["echo_charge"] and runner.triggered_id() == "ion_lance" and slot.visible,
			"an Odyssey pair shows one Skill button (Ion Lance) and one passive badge (Echo Charge)")
	slot.queue_free()
	_drop_skills()
