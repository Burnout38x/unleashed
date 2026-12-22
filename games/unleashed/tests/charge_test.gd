extends SceneTree
## Headless test of Charge and Unleash (DESIGN.md section 4, slice S2). Loads
## the prototype scene, drives the car by its input actions on the open ground
## beside the grey track, spawns dummy cars (charge/dummy_car.gd) for near
## misses, slipstream and takedowns, and prints one final line:
##   CHARGE PASS <n> checks     (exit 0)
##   CHARGE FAIL <reason>       (exit 1)
## Run: godot --headless --path <project> --script res://games/unleashed/tests/charge_test.gd
## Times are simulated seconds counted in 1/60 s physics steps.

const SANDBOX_SCENE := "res://games/unleashed/sandbox/sandbox.tscn"
const MAIN_SCENE := "res://games/unleashed/main.tscn"
const Autopilot := preload("res://games/unleashed/tests/autopilot.gd")
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const Charge := preload("res://games/unleashed/charge/charge.gd")
const Traffic := preload("res://games/unleashed/charge/traffic.gd")
const ChargeInput := preload("res://games/unleashed/charge/charge_input.gd")
const DummyCar := preload("res://games/unleashed/charge/dummy_car.gd")
const ChargeMeter := preload("res://games/unleashed/ui/charge_meter.gd")
const CarInput := preload("res://games/unleashed/charge/car_input.gd")
const STEP := 1.0 / 60.0
const SPEED_UP := 4

var game: Node
var car: RigidBody3D
var track: Node3D
var pilot: Autopilot
var meter: Control
var checks := 0
var failed := ""
var numbers := {}
var steps := 0
## Every bus signal seen: [step, name, args...].
var events: Array = []


func _initialize() -> void:
	Engine.physics_ticks_per_second = 60 * SPEED_UP
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = 32
	var path := SANDBOX_SCENE if ResourceLoader.exists(SANDBOX_SCENE) else MAIN_SCENE
	var scene := load(path) as PackedScene
	if scene == null:
		_finish("the prototype scene did not load")
		return
	game = scene.instantiate()
	root.add_child(game)
	_run.call_deferred()


func _physics_process(_delta: float) -> bool:
	steps += 1
	return false


func _ticks(seconds: float) -> void:
	for i in roundi(seconds / STEP):
		await physics_frame


func _check(ok: bool, sentence: String, detail: String = "") -> bool:
	if not failed.is_empty():
		return false
	checks += 1
	print("%s %s%s" % ["ok  " if ok else "FAIL", sentence, (" (" + detail + ")") if not detail.is_empty() else ""])
	if not ok:
		failed = sentence + ((": " + detail) if not detail.is_empty() else "")
	return ok


func _listen() -> void:
	var bus := Events.bus()
	for sig in ["drift_started", "drift_ended", "cell_filled", "boost", "unleash", "near_miss", "slipstream", "takedown"]:
		bus.connect(sig, func(a: Variant = null, b: Variant = null, c: Variant = null) -> void:
			events.append([steps, sig, a, b, c]))


func _events(name: String, since: int = 0) -> Array:
	return events.filter(func(e: Array) -> bool: return e[1] == name and e[0] >= since)


func _run() -> void:
	await physics_frame
	car = game.get("car")
	track = game.get("track")
	if car == null or track == null:
		_finish("the scene did not build a car and a track")
		return
	pilot = Autopilot.new(track, car)
	_listen()
	meter = ChargeMeter.new()
	game.add_child(meter)
	meter.call("bind", car)
	var tests := [_test_drift_fill, _test_weave, _test_clean_exit, _test_drift_speed_loss, _test_boost,
			_test_no_boost_in_drift, _test_unleash, _test_near_miss, _test_slipstream, _test_takedowns, _test_meter,
			_test_public_calls, _test_rules_change_play]
	for t: Callable in tests:
		if failed.is_empty():
			await t.call()
	_finish(failed)


# --- Helpers ------------------------------------------------------------

func _open_start(lane: float = 0.0) -> Transform3D:
	var centre: Vector3 = track.get("ground_center")
	var half: float = track.get("ground_half_size")
	var pos := Vector3(centre.x - half + 200.0, float(car.call("ride_height")) + 0.05, centre.z + half - 300.0 + lane)
	return Transform3D(Basis.looking_at(Vector3.RIGHT, Vector3.UP), pos)


## Places the car on the open ground heading east and brings it to a speed.
func _run_up(speed: float, seconds: float = 6.0, cells: float = 0.0, lane: float = 0.0) -> void:
	car.call("place", _open_start(lane))
	car.set("charge", cells)
	Autopilot.release_all()
	for i in roundi(seconds / STEP):
		pilot.drive_heading(Vector3.RIGHT, speed)
		await physics_frame
	car.set("charge", cells)


## A handbrake drift to the left: tap the handbrake with steer in, then hold `hold` steer.
func _drift_step(t: float, tap: float, hold: float, throttle: float = 1.0) -> void:
	Autopilot.press(InputSetup.HANDBRAKE, 1.0 if t < tap else 0.0)
	Autopilot.press(InputSetup.THROTTLE, throttle)
	Autopilot.press(InputSetup.BRAKE, 0.0)
	pilot.set_steer(1.0 if t < tap else hold)


func _dummy(id: String, pos: Vector3, velocity: Vector3) -> Node3D:
	var d := DummyCar.new()
	d.car_id = id
	d.velocity = velocity
	game.add_child(d)
	d.global_position = pos
	return d


# --- Drift fill -----------------------------------------------------------

## A 20 degree drift fills one cell in 2.5 s (±10%).
func _test_drift_fill() -> void:
	await _run_up(30.0)
	var since := steps
	var t := 0.0
	var settled := -1.0
	var started := -1.0
	var angle_sum := 0.0
	var angle_n := 0
	var full_at := -1.0
	while t < 9.0:
		_drift_step(t, 0.35, 0.12, 0.6)
		await physics_frame
		t += STEP
		var a := absf(float(car.get("slide_angle")))
		if settled < 0.0 and t > 1.5 and absf(a - 20.0) < 2.5 and bool(car.get("drifting")):
			settled = t
			car.set("charge", 0.0)
			continue
		if settled >= 0.0 and full_at < 0.0:
			angle_sum += a
			angle_n += 1
			if float(car.get("charge")) >= 1.0 - 0.0001:
				full_at = t
				break
	Autopilot.release_all()
	var mean := angle_sum / maxf(angle_n, 1)
	var took := full_at - settled
	numbers["drift20_one_cell_s"] = took
	numbers["drift20_mean_angle_deg"] = mean
	if not _check(settled >= 0.0 and full_at > 0.0, "a held 20 degree drift fills a cell",
			"settled at %.2f s, full at %.2f s, mean angle %.1f deg" % [settled, full_at, mean]):
		return
	_check(absf(took - 2.5) <= 0.25 and mean >= 15.0 and mean < 25.0, "a 20 degree drift fills 1 cell in 2.5 s ±10%",
			"%.2f s at a mean %.1f deg, path turning %.2f rad/s" % [took, mean, float(car.call("path_turn_rate"))])
	_check(_events("drift_started", since).size() >= 1 and _events("cell_filled", since).size() >= 1,
			"drift_started and cell_filled go out on the event bus",
			"%d drift_started, cell_filled %s" % [_events("drift_started", since).size(), str(_events("cell_filled", since).slice(0, 1))])
	# From a standing start of the drift: the time to the first cell with a fresh meter.
	await _run_up(30.0)
	t = 0.0
	var first := -1.0
	var drift_from := -1.0
	while t < 5.0 and first < 0.0:
		_drift_step(t, 0.35, 0.12, 0.6)
		await physics_frame
		t += STEP
		if drift_from < 0.0 and absf(float(car.get("slide_angle"))) >= Charge.DRIFT_MIN_ANGLE:
			drift_from = t
		if float(car.get("charge")) >= 1.0 - 0.0001:
			first = t
	Autopilot.release_all()
	numbers["first_cell_from_slide_s"] = first - drift_from
	print("     from the slide passing 10 degrees to the first cell: %.2f s (fast entry slide counts at 0.6 a second)" % (first - drift_from))


## Weaving on a straight: drift flicks left and right while the path keeps
## swinging back within ±30 degrees of straight earn nothing. (Bigger swings
## are a chicane, and a chicane drift does earn.)
func _test_weave() -> void:
	var worst := 0.0
	var parts: Array[String] = []
	for swing in [3.0, 6.0]:
		await _run_up(32.0)
		var since := steps
		var start := car.global_position
		var t := 0.0
		var drift_time := 0.0
		var max_turn := 0.0
		var path_lo := 0.0
		var path_hi := 0.0
		# Flick into a drift one way until the path heads `swing` degrees off east, then the other way.
		var dir := 1.0
		var flicked := 0.0
		while t < 10.0:
			var v := car.linear_velocity
			var path := rad_to_deg(atan2(-v.z, v.x))
			if (dir > 0.0 and path > swing) or (dir < 0.0 and path < -swing):
				dir = -dir
				flicked = t
			Autopilot.press(InputSetup.HANDBRAKE, 1.0 if t - flicked < 0.2 else 0.0)
			Autopilot.press(InputSetup.THROTTLE, 0.8)
			pilot.set_steer(dir)
			await physics_frame
			t += STEP
			if bool(car.get("drifting")) and absf(float(car.get("slide_angle"))) >= Charge.DRIFT_MIN_ANGLE \
					and float(car.get("speed")) > Charge.DRIFT_MIN_SPEED:
				drift_time += STEP
			max_turn = maxf(max_turn, float(car.call("path_turn_rate")))
			if t > 0.5:
				path_lo = minf(path_lo, path)
				path_hi = maxf(path_hi, path)
		Autopilot.release_all()
		var c: float = car.get("charge")
		worst = maxf(worst, c)
		parts.append("flip at %.0f deg: %.1f s sliding over 10 deg in %d drifts, path %.0f to %+.0f deg, turn peak %.2f rad/s, Charge %.2f" % [
				swing, drift_time, _events("drift_started", since).size(), path_lo, path_hi, max_turn, c])
		if not _check(drift_time > 3.0 and path_lo > -30.0 and path_hi < 30.0, "the weave slides and stays near straight (test setup)", parts[-1]):
			return
	numbers["weave_charge"] = worst
	_check(worst == 0.0, "weaving on a straight fills 0", "; ".join(parts))


## A drift that ends straight within 0.4 s pays the clean exit bonus.
func _test_clean_exit() -> void:
	await _run_up(29.0)
	var since := steps
	var t := 0.0
	var before := 0.0
	var ended_at := -1
	while t < 3.0:
		_drift_step(t, 0.4, 1.0 if t < 0.8 else -0.2)
		await physics_frame
		t += STEP
		if bool(car.get("drifting")):
			before = float(car.get("charge"))
	Autopilot.release_all()
	var ends := _events("drift_ended", since)
	var after := float(car.get("charge"))
	numbers["clean_exit_bonus"] = after - before
	_check(ends.size() >= 1 and ends[0][3] == true and absf(after - before - Charge.CLEAN_EXIT_BONUS) < 0.01,
			"a clean drift exit pays +0.2 cell and sends drift_ended(clean)",
			"drift_ended %s, Charge %.2f -> %.2f" % [str(ends.slice(0, 1)), before, after])


## A 30 degree drift at full throttle loses at most 3% of its speed a second.
func _test_drift_speed_loss() -> void:
	var worst := 0.0
	var parts: Array[String] = []
	for entry in [25.0, 35.0, 45.0]:
		await _run_up(entry)
		var t := 0.0
		var v0 := -1.0
		var t0 := 0.0
		var a_sum := 0.0
		var n := 0
		while t < 5.0:
			_drift_step(t, 0.3, 0.5, 1.0)
			await physics_frame
			t += STEP
			if t >= 2.0:
				if v0 < 0.0:
					v0 = float(car.get("speed"))
					t0 = t
				a_sum += absf(float(car.get("slide_angle")))
				n += 1
		var v1: float = car.get("speed")
		var still := bool(car.get("drifting"))
		Autopilot.release_all()
		var loss := (v0 - v1) / v0 / (t - t0)
		var mean := a_sum / maxf(n, 1)
		worst = maxf(worst, loss)
		numbers["drift30_loss_per_s_at_%d" % int(entry)] = loss
		parts.append("entry %.0f m/s: %.1f -> %.1f m/s at %.0f deg, %+.1f%%/s%s" % [entry, v0, v1, mean, -loss * 100.0, "" if still else " (drift ended)"])
		if not still or absf(mean - 30.0) > 4.0:
			_check(false, "the 30 degree drift is held for the speed loss check (test setup)", parts[-1])
			return
	_check(worst <= 0.03, "a 30 degree drift at full throttle loses at most 3% speed a second", "; ".join(parts))


# --- Boost ------------------------------------------------------------------

func _test_boost() -> void:
	# Top speed first, then three cells of boost.
	await _run_up(999.0, 22.0, 3.0)
	var since := steps
	var v_before: float = car.get("forward_speed")
	var top := 0.0
	var t := 0.0
	var at_two := -1.0
	var at_one := -1.0
	var on_time := 0.0
	while t < 8.0:
		pilot.drive_heading(Vector3.RIGHT, 999.0)
		Autopilot.press(InputSetup.BOOST, 1.0)
		await physics_frame
		t += STEP
		var c: float = car.get("charge")
		if at_two < 0.0 and c <= 2.0:
			at_two = t
		if at_one < 0.0 and c <= 1.0:
			at_one = t
		if bool(car.call("is_boosting")):
			on_time += STEP
		top = maxf(top, float(car.get("forward_speed")))
	Autopilot.release_all()
	var per_cell := (at_one - at_two)
	var factor: float = car.get("boost_top_factor")
	var top_speed: float = car.get("top_speed")
	numbers["boost_seconds_per_cell"] = per_cell
	numbers["boost_top_ms"] = top
	numbers["boost_top_ratio"] = top / top_speed
	numbers["boost_burn_s_for_3_cells"] = on_time
	_check(absf(per_cell - 2.0) <= 0.06, "boost spends 1 cell per 2 s",
			"one cell in %.2f s; three cells lasted %.2f s" % [per_cell, on_time])
	_check(absf(top / top_speed - 1.2) <= 1.2 * 0.03, "boost tops out at 1.2 times top speed ±3%",
			"%.1f m/s from %.1f m/s = %.3f times %.0f m/s (factor %.2f)" % [top, v_before, top / top_speed, top_speed, factor])
	var on := _events("boost", since)
	_check(on.size() >= 2 and on[0][3] == true and on[-1][3] == false and float(car.get("charge")) == 0.0,
			"boost(on) and boost(off) go out on the bus and an empty meter ends the boost",
			"%d boost events, Charge %.2f" % [on.size(), float(car.get("charge"))])


func _test_no_boost_in_drift() -> void:
	await _run_up(30.0, 6.0, 2.0)
	var since := steps
	var t := 0.0
	var boosted_in_drift := false
	var lowest := 9.0
	var drift_time := 0.0
	while t < 2.5:
		_drift_step(t, 0.4, 0.6, 0.8)
		Autopilot.press(InputSetup.BOOST, 1.0 if t > 0.1 else 0.0)
		await physics_frame
		t += STEP
		if bool(car.get("drifting")):
			drift_time += STEP
			boosted_in_drift = boosted_in_drift or bool(car.call("is_boosting"))
			lowest = minf(lowest, float(car.get("charge")))
	_check(drift_time > 1.5 and not boosted_in_drift and lowest >= 2.0 and _events("boost", since).is_empty(),
			"no boost while drifting",
			"%.1f s drifting with Boost held: boosting %s, lowest Charge %.2f, %d boost events" % [
				drift_time, str(boosted_in_drift), lowest, _events("boost", since).size()])
	# Let the drift go with Boost still held: boost starts once the drift ends.
	t = 0.0
	var started_after := false
	while t < 3.0 and not started_after:
		pilot.drive_heading(Vector3.RIGHT, 999.0)
		Autopilot.press(InputSetup.BOOST, 1.0)
		await physics_frame
		t += STEP
		started_after = bool(car.call("is_boosting")) and not bool(car.get("drifting"))
	Autopilot.release_all()
	print("     boost held through the drift starts %s after it" % ("%.2f s" % t if started_after else "never"))


# --- Unleash ------------------------------------------------------------------

func _chord() -> void:
	Autopilot.press(InputSetup.BOOST, 1.0)
	Autopilot.press(InputSetup.HANDBRAKE, 1.0)
	await physics_frame
	await physics_frame
	Autopilot.press(InputSetup.BOOST, 0.0)
	Autopilot.press(InputSetup.HANDBRAKE, 0.0)


func _test_unleash() -> void:
	# Not with 2.9 cells.
	await _run_up(40.0, 5.0, 2.9)
	var since := steps
	await _chord()
	await _ticks(0.5)
	_check(not bool(car.get("unleashed")) and _events("unleash", since).is_empty(), "Unleash needs all 3 cells",
			"2.9 cells and Boost + Drift: unleashed %s" % str(car.get("unleashed")))
	# With 3 cells: from top speed, Boost and Drift together.
	await _run_up(999.0, 20.0, 3.0)
	since = steps
	var v0: float = car.get("forward_speed")
	await _chord()
	var top := 0.0
	var t := 0.0
	var mid_charge := -1.0
	while t < 6.0:
		pilot.drive_heading(Vector3.RIGHT, 999.0)
		await physics_frame
		t += STEP
		top = maxf(top, float(car.get("forward_speed")))
		if mid_charge < 0.0 and t >= 2.0:
			mid_charge = float(car.get("charge"))
		if t > 1.0 and not bool(car.get("unleashed")):
			break
	var ev := _events("unleash", since)
	var lasted := -1.0
	if ev.size() >= 2:
		lasted = (ev[1][0] - ev[0][0]) * STEP
	numbers["unleash_seconds"] = lasted
	numbers["unleash_top_ms"] = top
	numbers["unleash_top_ratio"] = top / float(car.get("top_speed"))
	if not _check(ev.size() >= 1 and ev[0][3] == true, "Boost and Drift together Unleash a full meter",
			"%d unleash events" % ev.size()):
		return
	_check(ev.size() == 2 and ev[1][3] == false and absf(lasted - 4.0) <= STEP * 1.5, "Unleash lasts 4 s",
			"on to off %.3f s" % lasted)
	_check(float(car.get("charge")) == 0.0 and not bool(car.get("unleashed")) and mid_charge > 0.0 and mid_charge < 3.0,
			"Unleash empties the meter",
			"Charge %.2f halfway, %.2f after" % [mid_charge, float(car.get("charge"))])
	print("     Unleash from %.1f m/s reached %.1f m/s (%.2f times top speed; factor %.2f)" % [
			v0, top, top / float(car.get("top_speed")), float(car.get("unleash_top_factor"))])
	# Boost pressed a moment before Drift still Unleashes, and so does the one-button action.
	await _run_up(40.0, 4.0, 3.0)
	since = steps
	Autopilot.press(InputSetup.BOOST, 1.0)
	await _ticks(0.15)
	Autopilot.press(InputSetup.HANDBRAKE, 1.0)
	await _ticks(0.1)
	Autopilot.release_all()
	var staggered: bool = car.get("unleashed")
	await _ticks(4.2)
	car.set("charge", 3.0)
	Input.action_press(ChargeInput.UNLEASH)
	await _ticks(0.05)
	Input.action_release(ChargeInput.UNLEASH)
	var by_key: bool = car.get("unleashed")
	# Nothing fills during Unleash: a takedown credit adds no cell.
	var c0: float = car.get("charge")
	Events.bus().takedown.emit("player", "someone", "wall")
	var c1: float = car.get("charge")
	await _ticks(4.2)
	_check(staggered and by_key and c1 <= c0, "Boost then Drift 0.15 s later, and the Unleash action, also Unleash; nothing fills meanwhile",
			"staggered %s, action %s, Charge %.2f -> %.2f after a takedown credit" % [str(staggered), str(by_key), c0, c1])


# --- Other cars -----------------------------------------------------------------

## Passes a dummy at `speed` with `gap` metres between the bodies; returns
## [near_miss events, Charge gained in the step of the near miss (slipstream
## fills too while closing in), measured gap at the pass].
func _pass(speed: float, gap: float, id: String) -> Array:
	await _run_up(speed, 6.0)
	var since := steps
	var side := 0.95 + 0.95 + gap
	var pos := car.global_position + Vector3(25.0, 0.0, side)
	pos.y = 0.0
	var d := _dummy(id, pos, Vector3.RIGHT * (speed - 14.0))
	var t := 0.0
	var measured := -1.0
	var prev := 1.0
	var gained := 0.0
	var c_prev: float = car.get("charge")
	while t < 4.0:
		pilot.drive_heading(Vector3.RIGHT, speed)
		var n := _events("near_miss", since).size()
		await physics_frame
		t += STEP
		var c: float = car.get("charge")
		if _events("near_miss", since).size() > n:
			gained += c - c_prev
		c_prev = c
		var along := d.global_position.x - car.global_position.x
		if prev > 0.0 and along <= 0.0:
			measured = absf(d.global_position.z - car.global_position.z) - 1.9
		prev = along
	Autopilot.release_all()
	d.queue_free()
	await physics_frame
	return [_events("near_miss", since), gained, measured]


func _test_near_miss() -> void:
	var close: Array = await _pass(38.0, 0.6, "close")
	var wide: Array = await _pass(38.0, 1.6, "wide")
	var slow: Array = await _pass(30.0, 0.6, "slow")
	numbers["near_miss_gap_m"] = close[2]
	numbers["near_miss_bonus"] = close[1]
	_check(close[0].size() == 1 and close[0][0][2] == "player" and close[0][0][3] == "close" and absf(close[1] - 0.25) < 0.01,
			"passing a car within 1 m above 120 km/h is a near miss worth 0.25 cell",
			"38 m/s, gap %.2f m: %d near_miss, +%.3f cells in that step" % [close[2], close[0].size(), close[1]])
	_check(wide[0].is_empty() and slow[0].is_empty() and wide[1] == 0.0 and slow[1] == 0.0,
			"no near miss with a 1.6 m gap, nor below 120 km/h",
			"gap %.2f m: %d; 30 m/s at gap %.2f m: %d" % [wide[2], wide[0].size(), slow[2], slow[0].size()])


func _test_slipstream() -> void:
	await _run_up(40.0, 6.0)
	var since := steps
	var lead := _dummy("lead", car.global_position + Vector3(10.0, 0.0, 0.0), car.linear_velocity)
	lead.set("moving", false)
	var t := 0.0
	var on_at := -1.0
	var c_on := 0.0
	var c_later := -1.0
	var top := 0.0
	while t < 30.0:
		pilot.drive_heading(Vector3.RIGHT, 999.0)
		# The pace car stays 10 m ahead in the same lane at the car's speed.
		var v := car.linear_velocity
		v.y = 0.0
		lead.global_position = car.global_position + Vector3(10.0, -car.global_position.y, 0.0)
		lead.set("velocity", v)
		await physics_frame
		t += STEP
		if on_at < 0.0 and bool(car.get("slipstreaming")):
			on_at = t
			c_on = car.get("charge")
		if on_at >= 0.0 and c_later < 0.0 and t >= on_at + 2.0:
			c_later = car.get("charge")
		top = maxf(top, float(car.get("forward_speed")))
	Autopilot.release_all()
	lead.queue_free()
	await _ticks(0.5)
	var rate := (c_later - c_on) / 2.0
	numbers["slipstream_on_after_s"] = on_at
	numbers["slipstream_fill_per_s"] = rate
	numbers["slipstream_top_ms"] = top
	var ev := _events("slipstream", since)
	_check(on_at > 0.0 and absf(on_at - 0.8) <= STEP * 1.5 and ev.size() >= 1 and ev[0][3] == true,
			"slipstream starts after 0.8 s within 18 m behind a car and goes out on the bus",
			"on after %.3f s, %d events" % [on_at, ev.size()])
	_check(absf(rate - 0.4) <= 0.04, "slipstream fills 0.4 cell a second", "%.3f cells a second" % rate)
	var expect := float(car.get("top_speed")) * Traffic.SLIPSTREAM_TOP_SPEED
	_check(top > float(car.get("top_speed")) + 1.0 and top <= expect * 1.03, "slipstream raises top speed by about 4%",
			"%.1f m/s in the draft (no draft %.0f m/s, design %.1f m/s)" % [top, float(car.get("top_speed")), expect])
	var off := _events("slipstream", since).filter(func(e: Array) -> bool: return e[3] == false)
	_check(off.size() >= 1, "leaving the draft sends slipstream(off)", "%d off events" % off.size())


func _test_takedowns() -> void:
	# A takedown credited to the car adds a cell.
	await _run_up(20.0, 2.0, 0.5)
	var since := steps
	Events.bus().takedown.emit("player", "rival", "wall")
	var after: float = car.get("charge")
	Events.bus().takedown.emit("rival", "player", "wall")
	_check(absf(after - 1.5) < 0.001 and float(car.get("charge")) == after and _events("cell_filled", since).size() == 1,
			"a takedown credited to the car adds 1 cell (and one against it adds none)", "0.5 -> %.2f cells" % after)
	# Ramming a car without Unleash is no takedown; in Unleash it is.
	for unleash in [false, true]:
		await _run_up(25.0, 4.0, 3.0 if unleash else 0.0)
		since = steps
		var target := _dummy("target_%s" % str(unleash), car.global_position + Vector3(30.0, -car.global_position.y, 0.0), Vector3.ZERO)
		if unleash:
			car.set("unleash_pressed", true)
		var t := 0.0
		var hit := false
		while t < 3.0:
			pilot.drive_heading(Vector3.RIGHT, 999.0)
			await physics_frame
			t += STEP
			hit = hit or car.global_position.x > target.global_position.x - 4.4
		Autopilot.release_all()
		var td := _events("takedown", since).filter(func(e: Array) -> bool: return e[2] == "player")
		if unleash:
			_check(hit and td.size() == 1 and td[0][3] == "target_true" and td[0][4] == "unleash",
					"touching a car while Unleashed takes it down, once", "reached it %s, takedowns %s" % [str(hit), str(td)])
		else:
			_check(hit and td.is_empty(), "touching a car without Unleash is no takedown", "reached it %s, takedowns %d" % [str(hit), td.size()])
		target.queue_free()
		await _ticks(4.2)


func _test_meter() -> void:
	await _run_up(30.0, 2.0, 1.4)
	await process_frame
	var part: float = meter.get("shown_cells")
	car.set("charge", 3.0)
	await process_frame
	var ready: String = meter.get("state")
	Autopilot.press(InputSetup.BOOST, 1.0)
	await _ticks(0.3)
	await process_frame
	var boosting: String = meter.get("state")
	Autopilot.release_all()
	await _ticks(0.1)
	car.set("charge", 3.0)
	car.set("unleash_pressed", true)
	await _ticks(0.2)
	await process_frame
	var unleashing: String = meter.get("state")
	await _ticks(4.2)
	await process_frame
	var after: String = meter.get("state")
	_check(absf(part - 1.4) < 0.01 and ready == "ready" and boosting == "boost" and unleashing == "unleash" and after == "idle",
			"the Charge meter shows part cells, ready, boost and Unleash from the bus",
			"%.2f cells, then %s, %s, %s, %s" % [part, ready, boosting, unleashing, after])


# --- The public Charge calls and the rules table (skills, race rules, gadgets) ---

func _reset_rules() -> void:
	car.set("rules", Charge.DEFAULT_RULES)


## add_charge and spend_charge obey the meter and the rules: never past 3 cells,
## nothing added or paid during Unleash, no overspend; the Unleash refund and
## the takedown bonus come from the rules.
func _test_public_calls() -> void:
	_reset_rules()
	var r: Dictionary = car.get("rules")
	var same := true
	for k in Charge.DEFAULT_RULES:
		same = same and r.has(k) and is_equal_approx(float(r[k]), float(Charge.DEFAULT_RULES[k]))
	_check(same and is_equal_approx(float(r["clean_exit_bonus"]), 0.2) and is_equal_approx(float(r["seconds_per_cell"]), 2.0)
			and is_equal_approx(float(r["boost_top_mult"]), 1.2) and is_equal_approx(float(r["slipstream_length"]), 18.0),
			"the car's rules table holds every Charge number at the design's default", "%d keys" % r.size())
	await _run_up(20.0, 1.0, 0.0)
	var since := steps
	var added: float = car.call("add_charge", 0.5, "spare_cell")
	var capped: float = car.call("add_charge", 5.0, "spare_cell")
	var full: float = car.get("charge")
	var paid: bool = car.call("spend_charge", 1.0)
	var after_pay: float = car.get("charge")
	var over: bool = car.call("spend_charge", 2.5)
	var after_over: float = car.get("charge")
	_check(is_equal_approx(added, 0.5) and is_equal_approx(capped, 2.5) and is_equal_approx(full, 3.0) and paid
			and is_equal_approx(after_pay, 2.0) and not over and is_equal_approx(after_over, 2.0)
			and _events("cell_filled", since).size() == 1 and _events("cell_filled", since)[0][3] == 3,
			"add_charge never passes 3 cells and spend_charge pays only what the car has",
			"+%.2f, +%.2f (asked 5) = %.2f; spend 1 %s -> %.2f; spend 2.5 %s -> %.2f; %d cell_filled (one, at 3 cells)" % [
				added, capped, full, str(paid), after_pay, str(over), after_over, _events("cell_filled", since).size()])
	# Unleash with a rules refund: 0.5, plus 0.25 per takedown made during it, at most 1.
	r["unleash_refund"] = 0.5
	r["unleash_refund_per_takedown"] = 0.25
	r["unleash_refund_max"] = 1.0
	car.set("charge", 3.0)
	car.call("apply_input", CarInput.make(0.0, 0.0, 0.0, false, false, true, true))
	await _ticks(0.1)
	var in_unleash: bool = car.get("unleashed")
	var locked: bool = car.call("skills_locked")
	var skill_cleared := not bool(car.get("skill_pressed"))
	var c0: float = car.get("charge")
	var add_in: float = car.call("add_charge", 1.0, "spare_cell")
	var pay_in: bool = car.call("spend_charge", 0.5)
	Events.bus().takedown.emit("player", "rival_a", "unleash")
	Events.bus().takedown.emit("player", "rival_b", "unleash")
	Events.bus().takedown.emit("player", "rival_c", "unleash")
	var c1: float = car.get("charge")
	await _ticks(4.2)
	var refunded: float = car.get("charge")
	_reset_rules()
	_check(in_unleash and locked and skill_cleared and add_in == 0.0 and not pay_in and c1 <= c0 + 0.0001,
			"during Unleash nothing is added or paid and triggered skills are locked",
			"unleashed %s, skills locked %s, Skill press cleared %s, add %.2f, spend %s, Charge %.2f -> %.2f" % [
				str(in_unleash), str(locked), str(skill_cleared), add_in, str(pay_in), c0, c1])
	_check(absf(refunded - 1.0) < 0.001, "the rules' Unleash refund returns 0.5 + 0.25 a takedown, at most 1 cell",
			"three takedowns during Unleash: %.2f cells after it" % refunded)
	# The takedown bonus is a rule too.
	r["takedown_bonus"] = 0.4
	car.set("charge", 0.0)
	Events.bus().takedown.emit("player", "rival_d", "wall")
	var bonus: float = car.get("charge")
	_reset_rules()
	_check(absf(bonus - 0.4) < 0.001, "a takedown pays the rules' takedown_bonus", "%.2f cells with takedown_bonus 0.4" % bonus)


## Changing the rules changes play at once: a bigger clean exit (Afterglow),
## boost burning faster with a higher top (Overdrive), a longer and richer draft (Ghostline).
func _test_rules_change_play() -> void:
	var r: Dictionary = car.get("rules")
	# Clean exit 0.35.
	r["clean_exit_bonus"] = 0.35
	await _run_up(29.0)
	var t := 0.0
	var before := 0.0
	while t < 3.0:
		_drift_step(t, 0.4, 1.0 if t < 0.8 else -0.2)
		await physics_frame
		t += STEP
		if bool(car.get("drifting")):
			before = float(car.get("charge"))
	Autopilot.release_all()
	var bonus := float(car.get("charge")) - before
	_reset_rules()
	numbers["rules_clean_exit_bonus"] = bonus
	_check(absf(bonus - 0.35) < 0.01, "with clean_exit_bonus 0.35 a clean exit pays 0.35", "+%.3f cells" % bonus)
	# Boost: a cell lasts 1.7 s and the top is 1.24 times top speed.
	r["seconds_per_cell"] = 1.7
	r["boost_top_mult"] = 1.24
	await _run_up(999.0, 22.0, 3.0)
	r["seconds_per_cell"] = 1.7
	r["boost_top_mult"] = 1.24
	var at_two := -1.0
	var at_one := -1.0
	var top := 0.0
	t = 0.0
	while t < 6.0:
		pilot.drive_heading(Vector3.RIGHT, 999.0)
		Autopilot.press(InputSetup.BOOST, 1.0)
		await physics_frame
		t += STEP
		var c: float = car.get("charge")
		if at_two < 0.0 and c <= 2.0:
			at_two = t
		if at_one < 0.0 and c <= 1.0:
			at_one = t
		top = maxf(top, float(car.get("forward_speed")))
	Autopilot.release_all()
	var factor: float = car.get("boost_top_factor")
	_reset_rules()
	var ratio := top / float(car.get("top_speed"))
	numbers["rules_boost_seconds_per_cell"] = at_one - at_two
	numbers["rules_boost_top_ratio"] = ratio
	_check(absf(at_one - at_two - 1.7) <= 0.06 and absf(ratio - 1.24) <= 1.24 * 0.03 and is_equal_approx(factor, 1.24)
			and is_equal_approx(float(car.get("boost_top_factor")), 1.2),
			"with seconds_per_cell 1.7 and boost_top_mult 1.24 a cell lasts 1.7 s and boost tops out at 1.24 times",
			"%.2f s a cell, %.3f times top speed (export followed the rule: %.2f, back to %.2f)" % [
				at_one - at_two, ratio, factor, float(car.get("boost_top_factor"))])
	# Slipstream 26 m behind, 0.55 a second: a car 22 m ahead gives a draft only with the new rules.
	var fills := []
	for wide in [false, true]:
		if wide:
			r["slipstream_length"] = 26.0
			r["slipstream_half_width"] = 4.0
			r["slipstream_fill"] = 0.55
		await _run_up(40.0, 6.0)
		var lead := _dummy("lead22_%s" % str(wide), car.global_position + Vector3(22.0, 0.0, 0.0), car.linear_velocity)
		lead.set("moving", false)
		t = 0.0
		var on_at := -1.0
		var c_on := 0.0
		var c_later := -1.0
		while t < 4.0:
			pilot.drive_heading(Vector3.RIGHT, 40.0)
			var v := car.linear_velocity
			v.y = 0.0
			lead.global_position = car.global_position + Vector3(22.0, -car.global_position.y, 0.0)
			lead.set("velocity", v)
			await physics_frame
			t += STEP
			if on_at < 0.0 and bool(car.get("slipstreaming")):
				on_at = t
				c_on = car.get("charge")
			if on_at >= 0.0 and c_later < 0.0 and t >= on_at + 2.0:
				c_later = car.get("charge")
		Autopilot.release_all()
		lead.queue_free()
		_reset_rules()
		fills.append([on_at, (c_later - c_on) / 2.0 if c_later >= 0.0 else 0.0])
		await _ticks(0.3)
	numbers["rules_slipstream_fill_per_s"] = fills[1][1]
	_check(fills[0][0] < 0.0 and fills[1][0] > 0.0 and absf(fills[1][1] - 0.55) <= 0.05,
			"slipstream_length 26 and slipstream_fill 0.55 draft a car 22 m ahead at 0.55 a second",
			"default rules: %s; new rules: on after %.2f s, %.3f cells a second" % [
				"no draft" if fills[0][0] < 0.0 else "draft", fills[1][0], fills[1][1]])


func _finish(reason: String) -> void:
	Autopilot.release_all()
	print("NUMBERS %s" % JSON.stringify(numbers))
	if game != null:
		game.free()
	Events.reset()
	if reason.is_empty():
		print("CHARGE PASS %d checks" % checks)
		quit(0)
	else:
		print("CHARGE FAIL %s" % reason)
		quit(1)
