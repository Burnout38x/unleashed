extends SceneTree
## Headless driving test. Loads the main scene and drives it by feeding the
## game's input actions, then prints one final line:
##   DRIVE PASS <n> checks     (exit 0)
##   DRIVE FAIL <reason>       (exit 1)
## Run: godot --headless --path <project> --script res://games/unleashed/tests/drive_test.gd
##
## The simulation runs faster than real time with the same 1/60 s physics step
## the game uses (more ticks per second, scaled by the same factor). All times
## below are simulated seconds counted in physics steps.

const SANDBOX_SCENE := "res://games/unleashed/sandbox/sandbox.tscn"
const MAIN_SCENE := "res://games/unleashed/main.tscn"
const Autopilot := preload("res://games/unleashed/tests/autopilot.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const ChargeInput := preload("res://games/unleashed/charge/charge_input.gd")
const CarInput := preload("res://games/unleashed/charge/car_input.gd")
const CarScript := preload("res://games/unleashed/scripts/car.gd")
const STEP := 1.0 / 60.0
## Measured on the prototype car before the suspension hook and the input
## structure existed (DRIVE PASS 14 of the first S2 slice). The default
## suspension through the hook must give these within 2%.
const BEFORE_HOOK := {"zero_to_100_kmh_s": 2.5667, "top_speed_ms": 59.846, "lateral_grip_g": 2.1424}
const HOOK_TOLERANCE := 0.02
const SPEED_UP := 4

var game: Node
var car: RigidBody3D
var track: Node3D
var pilot: Autopilot
var checks := 0
var failed := ""
var numbers := {}
var min_clearance := INF
var out_of_bounds := false
var watching := false
var steps := 0


func _initialize() -> void:
	Engine.physics_ticks_per_second = 60 * SPEED_UP
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = 32
	var scene := load(scene_path()) as PackedScene
	if scene == null:
		_finish("main scene did not load")
		return
	game = scene.instantiate()
	root.add_child(game)
	_run.call_deferred()


## The prototype scene: the sandbox once it has moved there, else the main scene.
static func scene_path() -> String:
	return SANDBOX_SCENE if ResourceLoader.exists(SANDBOX_SCENE) else MAIN_SCENE


func _physics_process(_delta: float) -> bool:
	if game != null and car != null and watching:
		var pos := car.global_position
		var clearance := pos.y - float(track.call("surface_height", pos))
		min_clearance = minf(min_clearance, clearance)
		if not track.call("in_bounds", pos):
			out_of_bounds = true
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


func _run() -> void:
	await physics_frame
	car = game.get("car")
	track = game.get("track")
	if car == null or track == null:
		_finish("the main scene did not build a car and a track")
		return
	pilot = Autopilot.new(track, car)
	# Check the delta the game sees is the real 1/60 s step.
	var t0: float = car.get("clock")
	await _ticks(1.0)
	var measured: float = float(car.get("clock")) - t0
	if absf(measured - 1.0) > 0.05:
		_finish("physics step is not 1/60 s (one second measured as %.3f)" % measured)
		return
	await _test_settle()
	if failed.is_empty(): await _test_acceleration_and_braking()
	if failed.is_empty(): await _test_open_ground()
	if failed.is_empty(): _test_same_as_before_hook()
	if failed.is_empty(): await _test_input_sources()
	if failed.is_empty(): await _test_reset()
	if failed.is_empty(): await _test_wall_and_flip()
	if failed.is_empty(): await _test_car_contact()
	if failed.is_empty(): await _test_lap_and_long_drive()
	if failed.is_empty(): await _test_hover_run()
	if failed.is_empty(): await _test_benchmark()
	if failed.is_empty(): await _test_wall_climb()
	_finish(failed)


func _test_settle() -> void:
	watching = true
	game.call("restart_at_grid")
	Autopilot.release_all()
	await _ticks(2.5)
	var ride: float = car.call("ride_height")
	var y := car.global_position.y
	var on_ground: int = car.get("wheels_on_ground")
	_check(on_ground == 4 and absf(y - ride) < 0.15 and car.linear_velocity.length() < 0.3,
			"the car settles on the ground and stays above it",
			"wheels on ground %d, height %.2f m (rest %.2f), speed %.2f" % [on_ground, y, ride, car.linear_velocity.length()])
	numbers["settled_height"] = y


func _test_acceleration_and_braking() -> void:
	# The long straight runs from the end of turn two, 60 m before the line, to the sweeper.
	var start_s: float = float(track.get("length")) - 60.0
	game.call("place_car_at", start_s)
	Autopilot.release_all()
	await _ticks(0.8)
	var t := 0.0
	var t100 := -1.0
	var reached := false
	while t < 12.0:
		pilot.drive_track(STEP)
		Autopilot.press(InputSetup.THROTTLE, 1.0)
		Autopilot.press(InputSetup.BRAKE, 0.0)
		Autopilot.press(InputSetup.BOOST, 0.0)
		await physics_frame
		t += STEP
		var v: float = car.get("forward_speed")
		if t100 < 0.0 and v >= 100.0 / 3.6:
			t100 = t
		if v >= 40.0:
			reached = true
			break
	numbers["zero_to_100_kmh_s"] = t100
	numbers["zero_to_40_ms_s"] = t if reached else -1.0
	if not _check(reached, "full throttle reaches at least 40 m/s within 12 seconds on the straight",
			"%.1f m/s after %.2f s; 0 to 100 km/h in %.2f s" % [float(car.get("forward_speed")), t, t100]):
		return
	# Brake from speed to a stop.
	var from_speed: float = car.get("forward_speed")
	var from_pos := car.global_position
	var bt := 0.0
	var stop_100 := -1.0
	var pos_100 := Vector3.ZERO
	var stopped := false
	while bt < 8.0:
		pilot.drive_track(STEP)
		Autopilot.press(InputSetup.THROTTLE, 0.0)
		Autopilot.press(InputSetup.BRAKE, 1.0)
		await physics_frame
		bt += STEP
		var v: float = car.get("forward_speed")
		if stop_100 < 0.0 and v <= 100.0 / 3.6:
			stop_100 = bt
			pos_100 = car.global_position
		if absf(v) < 0.5:
			stopped = true
			break
	Autopilot.release_all()
	var dist := from_pos.distance_to(car.global_position)
	numbers["stop_from_40_ms_m"] = dist
	numbers["stop_from_100_kmh_m"] = pos_100.distance_to(car.global_position)
	_check(stopped, "braking from speed stops it",
			"from %.1f m/s to %.2f m/s in %.2f s over %.1f m; from 100 km/h in %.1f m" % [
				from_speed, float(car.get("forward_speed")), bt, dist, numbers["stop_from_100_kmh_m"]])


## Open ground beyond the walls: a long run east for top speed, then steering,
## a handbrake slide that fills Charge, and boost spending it.
func _open_start() -> Transform3D:
	var centre: Vector3 = track.get("ground_center")
	var half: float = track.get("ground_half_size")
	var pos := Vector3(centre.x - half + 200.0, float(car.call("ride_height")) + 0.05, centre.z + half - 300.0)
	return Transform3D(Basis.looking_at(Vector3.RIGHT, Vector3.UP), pos)


func _test_open_ground() -> void:
	var east := Vector3.RIGHT
	car.call("place", _open_start())
	car.set("charge", 0.0)
	Autopilot.release_all()
	await _ticks(0.5)
	# Top speed: full throttle for 20 s on the open ground (no boost).
	var top := 0.0
	var t200 := -1.0
	for i in roundi(20.0 / STEP):
		pilot.drive_heading(east, 999.0)
		await physics_frame
		top = maxf(top, float(car.get("forward_speed")))
		if t200 < 0.0 and top >= 200.0 / 3.6:
			t200 = (i + 1) * STEP
	numbers["top_speed_ms"] = top
	numbers["zero_to_200_kmh_s"] = t200
	print("     top speed %.1f m/s (%.0f km/h), 0 to 200 km/h in %.1f s" % [top, top * 3.6, t200])
	# Lateral grip: full lock while the speed creeps up; best sideways acceleration
	# while the tyres still grip (slide under 8 degrees).
	car.call("place", _open_start())
	Autopilot.release_all()
	await _ticks(0.5)
	var best_lat := 0.0
	var best_lat_speed := 0.0
	for i in roundi(4.0 / STEP):
		pilot.drive_heading(east, 12.0)
		await physics_frame
	for i in roundi(14.0 / STEP):
		var want := 12.0 + i * STEP * 2.2
		pilot._pedals(want, float(car.get("speed")))
		pilot.set_steer(1.0)
		await physics_frame
		var v: float = car.get("speed")
		var lat := v * absf(car.angular_velocity.y)
		if absf(float(car.get("slide_angle"))) < 8.0 and lat > best_lat:
			best_lat = lat
			best_lat_speed = v
	numbers["lateral_grip_g"] = best_lat / 9.8
	print("     lateral grip %.2f g at %.1f m/s" % [best_lat / 9.8, best_lat_speed])
	# Steering changes heading.
	car.call("place", _open_start())
	Autopilot.release_all()
	for i in roundi(4.0 / STEP):
		pilot.drive_heading(east, 15.0)
		await physics_frame
	var yaw0 := car.global_transform.basis.get_euler().y
	for i in roundi(1.5 / STEP):
		pilot._pedals(15.0, float(car.get("speed")))
		pilot.set_steer(1.0)
		await physics_frame
	var turned := rad_to_deg(absf(angle_difference(yaw0, car.global_transform.basis.get_euler().y)))
	_check(turned > 30.0, "steering changes its heading", "%.0f degrees in 1.5 s at 15 m/s" % turned)
	if not failed.is_empty():
		return
	# Handbrake turn: slide and Charge fill.
	car.call("place", _open_start())
	car.set("charge", 0.0)
	Autopilot.release_all()
	for i in roundi(6.0 / STEP):
		pilot.drive_heading(east, 30.0)
		await physics_frame
	var entry_speed: float = car.get("speed")
	var max_slide := 0.0
	var slide_sum := 0.0
	var slide_n := 0
	for i in roundi(3.0 / STEP):
		Autopilot.press(InputSetup.HANDBRAKE, 1.0 if i < roundi(0.6 / STEP) else 0.0)
		Autopilot.press(InputSetup.THROTTLE, 0.7)
		Autopilot.press(InputSetup.BRAKE, 0.0)
		# Steer in, then hold the slide with a little opposite lock as the assist expects.
		pilot.set_steer(1.0 if i < roundi(1.2 / STEP) else 0.55)
		await physics_frame
		var slide := absf(float(car.get("slide_angle")))
		max_slide = maxf(max_slide, slide)
		if car.get("drifting"):
			slide_sum += slide
			slide_n += 1
	Autopilot.release_all()
	var filled: float = car.get("charge")
	numbers["drift_max_angle_deg"] = max_slide
	numbers["drift_mean_angle_deg"] = slide_sum / maxf(slide_n, 1)
	numbers["drift_seconds"] = slide_n * STEP
	numbers["charge_after_drift_cells"] = filled
	_check(max_slide > 15.0 and filled > 0.0, "a held handbrake turn produces a slide and fills Charge",
			"entry %.1f m/s, slide up to %.0f deg, mean %.0f deg over %.1f s drifting, Charge %.2f cells" % [
				entry_speed, max_slide, numbers["drift_mean_angle_deg"], numbers["drift_seconds"], filled])
	if not failed.is_empty():
		return
	# Boost raises speed: the same run from 30 m/s with and without boost.
	var gains := []
	for use_boost in [false, true]:
		car.call("place", _open_start())
		if use_boost:
			car.set("charge", maxf(filled, 0.0))
		Autopilot.release_all()
		for i in roundi(6.0 / STEP):
			pilot.drive_heading(east, 30.0)
			Autopilot.press(InputSetup.BOOST, 0.0)
			await physics_frame
		var v0: float = car.get("forward_speed")
		for i in roundi(1.5 / STEP):
			pilot.drive_heading(east, 999.0)
			Autopilot.press(InputSetup.BOOST, 1.0 if use_boost else 0.0)
			await physics_frame
		gains.append(float(car.get("forward_speed")) - v0)
	Autopilot.release_all()
	numbers["boost_extra_speed_ms"] = gains[1] - gains[0]
	_check(gains[1] > gains[0] + 2.0, "spending Charge on boost raises speed",
			"+%.1f m/s in 1.5 s with boost (Charge %.2f cells) against +%.1f m/s without" % [gains[1], filled, gains[0]])


func _test_reset() -> void:
	game.call("restart_at_grid")
	Autopilot.release_all()
	var t := 0.0
	while int(game.get("next_checkpoint")) < 2 and t < 40.0:
		pilot.drive_track(STEP)
		await physics_frame
		t += STEP
	if not _check(int(game.get("last_checkpoint")) == 1, "the car reaches the first checkpoint for the reset check",
			"last checkpoint %d after %.1f s" % [int(game.get("last_checkpoint")), t]):
		return
	for i in roundi(2.0 / STEP):
		pilot.drive_track(STEP)
		await physics_frame
	Autopilot.release_all()
	var away: float = car.global_position.distance_to((game.call("checkpoint_pose", 1) as Transform3D).origin)
	# Press reset the way a player does: an action event.
	var press := InputEventAction.new()
	press.action = InputSetup.RESET
	press.pressed = true
	Input.parse_input_event(press)
	# Parsed events are delivered at the next idle frame, which may come after
	# many physics steps when the machine is busy: wait for frames, not steps.
	await process_frame
	await process_frame
	var release := InputEventAction.new()
	release.action = InputSetup.RESET
	release.pressed = false
	Input.parse_input_event(release)
	await _ticks(0.1)
	var pose: Transform3D = game.call("checkpoint_pose", 1)
	var off := Vector2(car.global_position.x - pose.origin.x, car.global_position.z - pose.origin.z).length()
	var facing := (-car.global_transform.basis.z).dot(-pose.basis.z)
	_check(off < 2.0 and facing > 0.95 and car.linear_velocity.length() < 2.0,
			"the reset returns it to the last checkpoint",
			"%.0f m away before, %.2f m from checkpoint 1 after, facing %.2f, speed %.2f" % [away, off, facing, car.linear_velocity.length()])


## Extra checks of the forgiving side: a wall hit is felt, and a car on its roof rights itself.
func _test_wall_and_flip() -> void:
	var hits := [0.0]
	var on_hit := func(strength: float) -> void: hits[0] = maxf(hits[0], strength)
	car.connect("impacted", on_hit)
	var walls: Array = []
	var my_id := str(car.get("car_id"))
	var on_contact := func(a: String, b: String, strength: float, point: Vector3) -> void:
		if a == my_id and b == "wall":
			walls.append([strength, point, car.global_position])
	Events.bus().contact.connect(on_contact)
	var approach := 0.0
	var pose: Transform3D = track.call("pose_at", 100.0, float(car.call("ride_height")) + 0.05)
	pose.basis = pose.basis.rotated(Vector3.UP, deg_to_rad(50.0))
	car.call("place", pose)
	Autopilot.release_all()
	for i in roundi(3.0 / STEP):
		Autopilot.press(InputSetup.THROTTLE, 1.0)
		await physics_frame
		if walls.is_empty():
			approach = maxf(approach, float(car.get("speed")))
	Autopilot.release_all()
	car.disconnect("impacted", on_hit)
	Events.bus().contact.disconnect(on_contact)
	numbers["wall_impact_ms"] = hits[0]
	_check(hits[0] > 3.0, "driving into a wall is felt as an impact", "strongest hit %.1f m/s" % hits[0])
	var strongest := 0.0
	var near := true
	for w: Array in walls:
		strongest = maxf(strongest, w[0])
		near = near and (w[1] as Vector3).distance_to(w[2]) < 4.0
	numbers["wall_contact_strength_ms"] = strongest
	_check(walls.size() >= 1 and strongest >= 2.0 and strongest <= approach + 1.0 and near,
			"the wall hit sends contact(car, \"wall\", strength, point) with a plausible strength",
			"%d contact events, strongest %.1f m/s at an approach of %.1f m/s, points near the car %s" % [walls.size(), strongest, approach, str(near)])
	if not failed.is_empty():
		return
	# Upside down on the open ground.
	var upside := _open_start()
	upside.basis = upside.basis.rotated(upside.basis.z, PI)
	upside.origin.y = 1.6
	car.call("place", upside)
	var t := 0.0
	while t < 6.0:
		await physics_frame
		t += STEP
		if car.global_transform.basis.y.y > 0.9 and int(car.get("wheels_on_ground")) == 4:
			break
	numbers["self_right_s"] = t
	_check(car.global_transform.basis.y.y > 0.9, "a car on its roof rights itself", "upright after %.1f s" % t)
	if not failed.is_empty():
		return
	# Turned round on the start straight: the wrong way warning shows.
	var back: Transform3D = track.call("pose_at", 150.0, float(car.call("ride_height")) + 0.05)
	back.basis = back.basis.rotated(Vector3.UP, PI)
	car.call("place", back)
	var warned := false
	for i in roundi(3.0 / STEP):
		Autopilot.press(InputSetup.THROTTLE, 0.6)
		await physics_frame
		warned = warned or bool(game.get("wrong_way"))
	Autopilot.release_all()
	_check(warned, "driving against the track shows the wrong way warning")


## The default suspension, now reached through the hook, gives the numbers it gave before the hook.
func _test_same_as_before_hook() -> void:
	var parts: Array[String] = []
	var ok := true
	for key: String in BEFORE_HOOK:
		var before: float = BEFORE_HOOK[key]
		var now: float = numbers.get(key, -1.0)
		var off := absf(now - before) / before
		ok = ok and off <= HOOK_TOLERANCE
		parts.append("%s %.3f against %.3f (%+.2f%%)" % [key, now, before, (now - before) / before * 100.0])
	_check(ok, "0 to 100 km/h, top speed and lateral grip through the suspension hook are within 2% of before the hook", ", ".join(parts))


## The input structure for the source test at time t (s): run up, a handbrake
## drift held at 0.55 steer, a Skill press, then Boost on the straight.
static func _source_input(t: float) -> Dictionary:
	var d := CarInput.make(1.0)
	if t >= 3.0 and t < 3.5:
		d["handbrake"] = true
		d["steer"] = 1.0
	elif t >= 3.5 and t < 5.5:
		d["steer"] = 0.55
	elif t >= 5.5:
		d["boost"] = true
	d["skill"] = absf(t - 4.0) < STEP * 0.5
	return d


## Drives the source test once. kind: "devices" (the game's actions, read by the
## car's DeviceInput), "code" (apply_input from a computer driver) or "replay"
## (the structures recorded from the devices run). Returns [position, velocity,
## Charge, most slide, boosted, skill latched, recorded structures].
func _drive_source(kind: String, replay: Array) -> Array:
	car.call("place", _open_start())
	car.set("charge", 0.0)
	car.set("skill_pressed", false)
	Autopilot.release_all()
	car.set("input_enabled", kind == "devices")
	var device: Node = car.call("device_input")
	var recorded: Array = []
	var slide := 0.0
	var boosted := false
	var t := 0.0
	for i in roundi(7.5 / STEP):
		var d := _source_input(t)
		match kind:
			"devices":
				Autopilot.press(InputSetup.THROTTLE, d["throttle"])
				Autopilot.press(InputSetup.BRAKE, d["brake"])
				pilot.set_steer(d["steer"])
				Autopilot.press(InputSetup.HANDBRAKE, 1.0 if d["handbrake"] else 0.0)
				Autopilot.press(InputSetup.BOOST, 1.0 if d["boost"] else 0.0)
				Autopilot.press(ChargeInput.SKILL, 1.0 if d["skill"] else 0.0)
			"code":
				car.call("apply_input", d)
			"replay":
				car.call("apply_input", replay[i])
		await physics_frame
		t += STEP
		if kind == "devices":
			recorded.append((device.get("last") as Dictionary).duplicate())
		slide = maxf(slide, absf(float(car.get("slide_angle"))))
		boosted = boosted or bool(car.call("is_boosting"))
	Autopilot.release_all()
	var skill: bool = car.get("skill_pressed")
	car.set("skill_pressed", false)
	car.set("input_enabled", true)
	return [car.global_position, car.linear_velocity, float(car.get("charge")), slide, boosted, skill, recorded]


## The car is driven only through its input structure: the devices, a computer
## driver and a replay of the devices' structures drive it the same way.
func _test_input_sources() -> void:
	var dev: Array = await _drive_source("devices", [])
	var code: Array = await _drive_source("code", [])
	var rep: Array = await _drive_source("replay", dev[6])
	var apart := maxf((dev[0] as Vector3).distance_to(code[0]), (dev[0] as Vector3).distance_to(rep[0]))
	var dv := maxf((dev[1] as Vector3).distance_to(code[1]), (dev[1] as Vector3).distance_to(rep[1]))
	var dc := maxf(absf(float(dev[2]) - float(code[2])), absf(float(dev[2]) - float(rep[2])))
	numbers["input_sources_apart_m"] = apart
	_check(dev[3] > 15.0 and dev[4] and dev[5] and code[5] and rep[5],
			"the input structure drifts, boosts and presses Skill from the devices, a code driver and a replay (test setup)",
			"slide up to %.0f / %.0f / %.0f deg, boosted %s / %s / %s, skill %s / %s / %s" % [dev[3], code[3], rep[3],
				str(dev[4]), str(code[4]), str(rep[4]), str(dev[5]), str(code[5]), str(rep[5])])
	_check(apart < 0.05 and dv < 0.05 and dc < 0.01,
			"the car driven through its input structure by the devices, by code and by a replay behaves the same",
			"ends %.3f m apart, velocity within %.3f m/s, Charge %.2f / %.2f / %.2f" % [apart, dv, float(dev[2]), float(code[2]), float(rep[2])])


## Car to car contact goes out on the bus from both cars; a ghosted car is driven through.
func _test_car_contact() -> void:
	var other: RigidBody3D = CarScript.new()
	other.set("car_id", "bump")
	other.set("input_enabled", false)
	game.add_child(other)
	await physics_frame
	var my_id := str(car.get("car_id"))
	var seen: Array = []
	var on_contact := func(a: String, b: String, strength: float, _point: Vector3) -> void:
		if (a == my_id and b == "bump") or (a == "bump" and b == my_id):
			seen.append([a, b, strength])
	Events.bus().contact.connect(on_contact)
	var results := []
	for ghost in [false, true]:
		seen.clear()
		var start := _open_start()
		car.call("place", start)
		var pose := start
		pose.origin += Vector3(40.0, 0.0, 0.0)
		other.call("place", pose)
		if ghost:
			other.call("ghost_for", 8.0)
		Autopilot.release_all()
		var closing := 0.0
		var through := false
		for i in roundi(6.0 / STEP):
			pilot.drive_heading(Vector3.RIGHT, 16.0)
			await physics_frame
			if seen.is_empty():
				closing = maxf(closing, float(car.get("speed")))
			through = through or car.global_position.x > other.global_position.x + 3.0
		Autopilot.release_all()
		results.append([seen.duplicate(), closing, through, bool(other.get("ghosted"))])
	Events.bus().contact.disconnect(on_contact)
	other.queue_free()
	await physics_frame
	var hit: Array = results[0][0]
	var mine := 0.0
	var theirs := 0.0
	for e: Array in hit:
		if e[0] == my_id:
			mine = maxf(mine, e[2])
		else:
			theirs = maxf(theirs, e[2])
	var closing: float = results[0][1]
	numbers["car_contact_strength_ms"] = [mine, theirs]
	_check(mine >= 0.25 * closing and mine <= 1.5 * closing and theirs >= 0.25 * closing and theirs <= 1.5 * closing,
			"ramming a parked car sends contact from both cars with a plausible strength",
			"at %.1f m/s: %s felt %.1f m/s, the parked car %.1f m/s (%d events)" % [closing, my_id, mine, theirs, hit.size()])
	_check(results[1][3] and results[1][0].is_empty() and results[1][2],
			"a ghosted car (ghost_until) has no contact with cars and is driven through",
			"ghosted %s, %d contact events, drove through %s" % [str(results[1][3]), results[1][0].size(), str(results[1][2])])


func _test_lap_and_long_drive() -> void:
	game.call("restart_at_grid")
	Autopilot.release_all()
	var order: Array[int] = []
	var on_cp := func(index: int) -> void: order.append(index)
	game.connect("checkpoint_passed", on_cp)
	var t := 0.0
	var impacts := [0]
	car.connect("impacted", func(_s: float) -> void: impacts[0] += 1)
	var landings := [0, 0.0]
	car.connect("landed", func(strength: float) -> void:
		landings[0] += 1
		landings[1] = maxf(landings[1], strength))
	while int(game.get("laps_done")) < 1 and t < 150.0:
		pilot.drive_track(STEP)
		await physics_frame
		t += STEP
	var lap_time: float = game.get("last_lap")
	numbers["scripted_lap_s"] = lap_time
	var count: int = (track.get("checkpoint_s") as Array).size()
	var expected: Array[int] = []
	for k in count:
		expected.append(k)
	expected.append(0)
	var in_order := order.slice(0, count + 1) == expected
	if not _check(int(game.get("laps_done")) >= 1 and lap_time > 0.0 and in_order and float(game.get("best_lap")) == lap_time,
			"crossing checkpoints in order completes a lap and records a time",
			"lap %.2f s, checkpoints %s, best %.2f s" % [lap_time, str(order), float(game.get("best_lap"))]):
		return
	# Sixty more seconds of scripted driving, with boost on straights; never out of the world.
	out_of_bounds = false
	var top := 0.0
	for i in roundi(60.0 / STEP):
		pilot.drive_track(STEP)
		await physics_frame
		top = maxf(top, float(car.get("speed")))
		if out_of_bounds:
			break
	Autopilot.release_all()
	numbers["laps_in_drive"] = int(game.get("laps_done"))
	numbers["best_lap_s"] = game.get("best_lap")
	numbers["wall_impacts"] = impacts[0]
	numbers["landings"] = landings[0]
	numbers["hardest_landing_ms"] = landings[1]
	_check(not out_of_bounds, "the car never leaves the world bounds during a 60 second scripted drive",
			"laps done %d, best lap %.2f s, top speed %.1f m/s, wall hits %d" % [
				int(game.get("laps_done")), float(game.get("best_lap")), top, impacts[0]])
	_check(min_clearance > 0.1, "the car stays above the ground for the whole test",
			"lowest body height above the surface %.2f m" % min_clearance)


## A hover car (Skiff, from the roster) is the same car script with drive_type
## "hover": it settles at its hover height, reaches its top speed, drifts and fills Charge.
func _test_hover_run() -> void:
	var stats := Autopilot.car_stats("skiff")
	if not _check(not stats.is_empty() and stats.get("drive_type") == "hover", "the roster gives Skiff's stats as a hover car",
			str(stats)):
		return
	var hv: RigidBody3D = CarScript.new()
	hv.call("apply_stats", stats)
	hv.set("car_id", "hover_skiff")
	hv.set("input_enabled", false)
	game.add_child(hv)
	# The sandbox car waits out of the way.
	var park := _open_start()
	park.origin += Vector3(0.0, 0.0, -120.0)
	car.call("place", park)
	Autopilot.release_all()
	var start := _open_start()
	start.origin.y = float(hv.call("ride_height")) + 0.05
	hv.call("place", start)
	await _ticks(2.5)
	var pads: Object = hv.get("pads")
	var gap := float(pads.get("gap")) if pads != null else -1.0
	var on_ground: int = hv.get("wheels_on_ground")
	numbers["hover_rest_gap_m"] = gap
	numbers["hover_pads_script"] = pads != null
	var settled := on_ground == 4 and hv.linear_velocity.length() < 0.3
	if pads != null:
		settled = settled and absf(gap - 0.55) <= 0.05
	else:
		settled = settled and absf(hv.global_position.y - float(hv.call("ride_height"))) < 0.15
	_check(settled, "the hover car settles on its pads at its hover height",
			"pads %s, on the ground %d, pad gap %.3f m (design 0.55), height %.2f m, speed %.2f" % [
				"hover/hover_pads.gd" if pads != null else "built-in", on_ground, gap, hv.global_position.y, hv.linear_velocity.length()])
	var hp := Autopilot.new(track, hv, true)
	var top := 0.0
	var t100 := -1.0
	for i in roundi(20.0 / STEP):
		hp.drive_heading(Vector3.RIGHT, 999.0)
		await physics_frame
		top = maxf(top, float(hv.get("forward_speed")))
		if t100 < 0.0 and top >= 100.0 / 3.6:
			t100 = (i + 1) * STEP
	var want: float = hv.get("top_speed")
	numbers["hover_top_speed_ms"] = top
	numbers["hover_zero_to_100_kmh_s"] = t100
	_check(absf(top - want) / want <= 0.03, "the hover car reaches its top speed within 3%",
			"%.1f m/s against %.1f m/s, 0 to 100 km/h in %.2f s" % [top, want, t100])
	# A handbrake drift on the pads fills Charge.
	hv.call("place", start)
	hv.set("charge", 0.0)
	for i in roundi(5.0 / STEP):
		hp.drive_heading(Vector3.RIGHT, 30.0)
		await physics_frame
	var slide := 0.0
	for i in roundi(3.0 / STEP):
		hp.set_input("handbrake", 1.0 if i < roundi(0.5 / STEP) else 0.0)
		hp.set_input("throttle", 1.0)
		hp.set_input("brake", 0.0)
		hp.set_steer(1.0 if i < roundi(1.0 / STEP) else 0.55)
		await physics_frame
		slide = maxf(slide, absf(float(hv.get("slide_angle"))))
	hp.release()
	numbers["hover_drift_max_deg"] = slide
	_check(slide > 15.0 and float(hv.get("charge")) > 0.0 and str(hv.get("surface")) == "road",
			"the hover car drifts on its pads and fills Charge",
			"slide up to %.0f deg, Charge %.2f cells, surface %s" % [slide, float(hv.get("charge")), str(hv.get("surface"))])
	hv.queue_free()
	await physics_frame


## The benchmark lap (DESIGN.md 4A) drives any car's stats file round a track
## in a world of its own. Saltline Causeway is used once its track.json exists.
func _test_benchmark() -> void:
	var laps := {}
	for id in ["blade", "skiff"]:
		var r: Dictionary = await Autopilot.benchmark_lap(self, id, "grey")
		laps[id] = r
		numbers["benchmark_grey_%s_s" % id] = r["lap_s"]
	var salt: Dictionary = await Autopilot.benchmark_lap(self, "blade", "saltline", {"max_s": 300.0})
	numbers["benchmark_saltline_blade_s"] = salt["lap_s"]
	print("     benchmark on Saltline Causeway: %s" % ("Blade %.2f s, %d impacts" % [salt["lap_s"], salt["impacts"]] if salt["ok"] else "not run: " + str(salt["error"])))
	var b: Dictionary = laps["blade"]
	var h: Dictionary = laps["skiff"]
	_check(b["ok"] and h["ok"] and b["lap_s"] > 25.0 and b["lap_s"] < 80.0 and h["lap_s"] > 25.0 and h["lap_s"] < 80.0,
			"the autopilot drives a clean benchmark lap for a wheeled and a hover car's stats",
			"grey track, no Charge used: Blade %.2f s (top %.1f m/s), Skiff %.2f s (top %.1f m/s)%s" % [
				b["lap_s"], b["top_speed_ms"], h["lap_s"], h["top_speed_ms"],
				"" if b["ok"] and h["ok"] else "; " + str(b["error"]) + " " + str(h["error"])])
	if salt["track_loaded"]:
		_check(salt["ok"] and salt["lap_s"] > 30.0, "the benchmark lap runs on Saltline Causeway now that its track.json exists",
				"Blade %.2f s, top %.1f m/s, %d impacts%s" % [salt["lap_s"], salt["top_speed_ms"], salt["impacts"], "" if salt["ok"] else "; " + str(salt["error"])])


## A car thrown at the wall at 50 m/s and 10 degrees: the most it gets above
## the road. Measured on the grey track's wall as built (solid box segments), then
## again after the test rebuilds the boxes itself (last test: it changes the sandbox).
func _wall_hit(c: RigidBody3D) -> float:
	var pose: Transform3D = track.call("pose_at", 150.0, float(c.call("ride_height")) + 0.05)
	pose.basis = pose.basis.rotated(Vector3.UP, deg_to_rad(10.0))
	c.call("place", pose)
	await physics_frame
	var v := -pose.basis.z * 50.0
	c.linear_velocity = v
	PhysicsServer3D.body_set_state(c.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, v)
	var top := 0.0
	for i in roundi(2.5 / STEP):
		c.call("apply_input", CarInput.make(1.0))
		await physics_frame
		top = maxf(top, c.global_position.y - float(track.call("surface_height", c.global_position)))
	return top - float(c.call("ride_height"))


func _solid_walls() -> void:
	var walls: Node = track.find_child("Walls", true, false)
	for c in walls.get_children():
		if c is CollisionShape3D:
			c.free()
	var pts: PackedVector3Array = track.get("points")
	var n := pts.size()
	for side: float in [1.0, -1.0]:
		for i in n:
			var j := (i + 1) % n
			var t := (pts[j] - pts[i]).normalized()
			var left: Vector3 = Vector3.UP.cross(t) * side
			var shape := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(0.6, 1.7, pts[i].distance_to(pts[j]) + 0.05)
			shape.shape = box
			walls.add_child(shape)
			shape.global_transform = Transform3D(Basis.looking_at(t, Vector3.UP), (pts[i] + pts[j]) * 0.5 + left * 8.7 + Vector3.UP * 0.35)


func _test_wall_climb() -> void:
	car.set("input_enabled", false)
	var hv: RigidBody3D = CarScript.new()
	hv.call("apply_stats", Autopilot.car_stats("skiff"))
	hv.set("input_enabled", false)
	game.add_child(hv)
	hv.call("place", track.call("pose_at", 600.0, 1.5))
	var grey_wheels: float = await _wall_hit(car)
	hv.call("place", track.call("pose_at", 150.0, 1.5))
	car.call("place", track.call("pose_at", 600.0, 1.0))
	var grey_hover: float = await _wall_hit(hv)
	_check(grey_wheels < 0.2, "a wheeled car hitting the practice circuit's own wall at 50 m/s and 10 degrees rises less than 0.2 m",
			"%.2f m above its ride height at most" % grey_wheels)
	_solid_walls()
	hv.call("place", track.call("pose_at", 600.0, 1.5))
	var solid_wheels: float = await _wall_hit(car)
	hv.call("place", track.call("pose_at", 150.0, 1.5))
	car.call("place", track.call("pose_at", 600.0, 1.0))
	var solid_hover: float = await _wall_hit(hv)
	hv.queue_free()
	car.set("input_enabled", true)
	numbers["wall_climb_m"] = {"grey_wall_wheels": grey_wheels, "grey_wall_hover": grey_hover,
			"solid_wall_wheels": solid_wheels, "solid_wall_hover": solid_hover}
	print("     on the practice circuit's wall as built (solid box segments) a car hit at 50 m/s, 10 deg rises %.2f m (wheels), %.2f m (hover) above its ride height" % [grey_wheels, grey_hover])
	print("     on a solid box wall: %.2f m (wheels), %.2f m (hover; pads are hover/hover_pads.gd)" % [solid_wheels, solid_hover])
	_check(grey_hover < 0.3, "a hover car hitting the practice circuit's own wall at 50 m/s and 10 degrees stays within 0.3 m of its ride height",
			"%.2f m above its ride height at most" % grey_hover)
	_check(solid_wheels < 0.3, "a wheeled car hitting a solid wall at 50 m/s and 10 degrees does not climb it (rays take no wall as ground)",
			"%.2f m above its ride height at most" % solid_wheels)
	await physics_frame


func _finish(reason: String) -> void:
	Autopilot.release_all()
	print("NUMBERS %s" % JSON.stringify(numbers))
	if game != null:
		game.free()
	Events.reset()
	if reason.is_empty():
		print("DRIVE PASS %d checks" % checks)
		quit(0)
	else:
		print("DRIVE FAIL %s" % reason)
		quit(1)
