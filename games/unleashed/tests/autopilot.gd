extends RefCounted
## A scripted driver for tests and the benchmark lap. Follows a track's centre
## line using only the Track API (length, point_at, tangent_at, nearest_s), so
## it drives the grey track and any track loaded from track.json. Steering is
## pure pursuit; speed comes from the tightest bend within braking distance,
## planned with the car's own grip and brakes. It can also hold a heading on
## the open ground.
##
## Two ways to drive the car:
##   Autopilot.new(track, car)         presses the game's input actions (the
##                                     ones keys, gamepad and touch press); the
##                                     car's DeviceInput turns them into its input
##   Autopilot.new(track, car, true)   direct: builds the car input structure
##                                     (charge/car_input.gd) and calls
##                                     car.apply_input() itself; no global input
##
## The benchmark lap (DESIGN.md section 4A, for the roster slice):
##   var r: Dictionary = await Autopilot.benchmark_lap(tree, "blade")              # car id, or
##   var r: Dictionary = await Autopilot.benchmark_lap(tree, roster.car_stats("arc"), "saltline")
##   r = {ok, error, lap_s, top_speed_ms, impacts, track, track_loaded, car}
## impacts counts hits of 3 m/s or more during the timed lap (0 for a clean lap).
## A clean flying lap with no Charge use and no skill, in a world of its own.

const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const ChargeInput := preload("res://games/unleashed/charge/charge_input.gd")
const CarInput := preload("res://games/unleashed/charge/car_input.gd")
const CarScript := preload("res://games/unleashed/scripts/car.gd")
const TrackLoader := preload("res://games/unleashed/track/track_loader.gd")
const CARS_DIR := "res://games/unleashed/cars/"
const ROSTER_PATH := "res://games/unleashed/roster/roster.gd"
## The planning numbers below are for a car with this grip and brake (Blade).
const REF_GRIP := 1.5
const REF_BRAKE := 18.0
const SAMPLE_STEP := 2.0

## Sideways acceleration the driver plans corners for (m/s²), for a Blade; scaled by the car's grip.
var corner_accel := 13.0
## Braking the driver plans with (m/s²), lower than the car can do; scaled by the car's brakes.
var plan_brake := 13.0
## Use boost on straights when Charge is above this many cells (of 3).
var use_boost_above := 1.05
var allow_boost := true
## True: drive through car.apply_input(); false: press the global input actions.
var direct := false
## Throttle and brake used in the last step, for reporting.
var throttle := 0.0
var brake := 0.0
var steer := 0.0
## Distance along the track at the last step (m).
var s := 0.0

var _track: Object
var _car: RigidBody3D
var _curvature := PackedFloat32Array()
var _step := SAMPLE_STEP
var _hint := -1.0
var _out := CarInput.make()


func _init(track: Object, car: RigidBody3D, p_direct: bool = false) -> void:
	_track = track
	_car = car
	direct = p_direct
	var grip := float(car.get("tyre_grip"))
	if str(car.get("drive_type")) == "hover":
		grip *= float(car.get("hover_grip_scale"))
	corner_accel *= grip / REF_GRIP
	plan_brake *= float(car.get("brake_deceleration")) / REF_BRAKE
	var length: float = track.get("length")
	var n := maxi(int(round(length / SAMPLE_STEP)), 8)
	_step = length / n
	var pts := PackedVector3Array()
	var tans := PackedVector3Array()
	for i in n:
		pts.append(track.call("point_at", i * _step))
		tans.append(track.call("tangent_at", i * _step))
	var raw := PackedFloat32Array()
	raw.resize(n)
	for i in n:
		var a := tans[(i - 2 + n) % n]
		var b := tans[(i + 2) % n]
		var ds := pts[(i - 2 + n) % n].distance_to(pts[i]) + pts[i].distance_to(pts[(i + 2) % n])
		raw[i] = a.angle_to(b) / maxf(ds, 0.01)
	_curvature.resize(n)
	for i in n:
		var m := 0.0
		for k in range(-3, 4):
			m = maxf(m, raw[(i + k + n) % n])
		_curvature[i] = m


## One step of driving along the track.
func drive_track(_delta: float) -> void:
	var pos := _car.global_position
	s = float(_track.call("nearest_s", pos, _hint))
	_hint = s
	var speed: float = _car.get("speed")
	var look := clampf(6.0 + speed * 0.45, 8.0, 30.0)
	var target: Vector3 = _track.call("point_at", s + look)
	_steer_to(target)
	# Speed: the slowest bend ahead within braking reach.
	var want := 999.0
	var reach := speed * speed / (2.0 * plan_brake) + 30.0
	var n: int = _curvature.size()
	var d := 0.0
	var k := int(floor(s / _step)) % n
	while d < reach:
		var kappa := _curvature[k]
		if kappa > 0.0005:
			var corner := sqrt(corner_accel / kappa)
			want = minf(want, sqrt(corner * corner + 2.0 * plan_brake * maxf(d - 6.0, 0.0)))
		k = (k + 1) % n
		d += _step
	_pedals(want, speed)
	var straight := want > speed + 15.0
	_put("boost", 1.0 if allow_boost and straight and float(_car.get("charge")) > use_boost_above else 0.0)
	_put("handbrake", 0.0)


## One step of driving toward a heading on the open ground at a wanted speed.
func drive_heading(direction: Vector3, want_speed: float) -> void:
	var pos := _car.global_position
	_steer_to(pos + direction.normalized() * 30.0)
	_pedals(want_speed, float(_car.get("speed")))


func _steer_to(target: Vector3) -> void:
	var local := _car.global_transform.affine_inverse() * target
	var error := atan2(-local.x, -local.z)
	var speed: float = _car.get("speed")
	var lock_slow: float = _car.get("steer_angle_slow")
	var lock_fast: float = _car.get("steer_angle_fast")
	var fade: float = _car.get("steer_fade_speed")
	var lock := deg_to_rad(lerpf(lock_slow, lock_fast, smoothstep(0.0, fade, speed)))
	var distance := maxf(Vector2(local.x, local.z).length(), 4.0)
	var wheel := atan(2.0 * 2.7 * sin(error) / distance)
	steer = clampf(wheel / lock, -1.0, 1.0)
	set_steer(steer)


func set_steer(value: float) -> void:
	if direct:
		_out["steer"] = clampf(value, -1.0, 1.0)
		_apply()
		return
	_press(InputSetup.STEER_LEFT, maxf(value, 0.0))
	_press(InputSetup.STEER_RIGHT, maxf(-value, 0.0))


func _pedals(want: float, speed: float) -> void:
	if speed > want + 1.5:
		throttle = 0.0
		brake = clampf((speed - want) / 4.0, 0.3, 1.0)
	elif speed < want - 0.5:
		throttle = 1.0
		brake = 0.0
	else:
		throttle = 0.35
		brake = 0.0
	_put("throttle", throttle)
	_put("brake", brake)


## Sets one input (throttle, brake, steer, handbrake, boost, unleash, skill) the
## way this pilot drives: into the input structure, or as the matching action.
func set_input(key: String, value: float) -> void:
	_put(key, value)


## Direct mode: the input structure as it stands (and releases everything when asked).
func release() -> void:
	if direct:
		_out = CarInput.make()
		_apply()
	else:
		release_all()


func _put(key: String, value: float) -> void:
	if direct:
		match key:
			"throttle", "brake", "steer":
				_out[key] = value
			_:
				_out[key] = value > 0.0
		_apply()
		return
	match key:
		"throttle":
			_press(InputSetup.THROTTLE, value)
		"brake":
			_press(InputSetup.BRAKE, value)
		"steer":
			set_steer(value)
		"handbrake":
			_press(InputSetup.HANDBRAKE, value)
		"boost":
			_press(InputSetup.BOOST, value)
		"unleash":
			_press(ChargeInput.UNLEASH, value)
		"skill":
			_press(ChargeInput.SKILL, value)


func _apply() -> void:
	_car.call("apply_input", _out)
	# Presses are for one tick: the car keeps them until it acts.
	_out["unleash"] = false
	_out["skill"] = false
	_out["gadget"] = false


static func _press(action: String, strength: float) -> void:
	if not InputMap.has_action(action):
		return
	if strength > 0.0:
		Input.action_press(action, strength)
	else:
		Input.action_release(action)


static func press(action: String, strength: float = 1.0) -> void:
	_press(action, strength)


static func release_all() -> void:
	InputSetup.release_driving()
	for a in [ChargeInput.UNLEASH, ChargeInput.SKILL]:
		if InputMap.has_action(a):
			Input.action_release(a)


# --- The benchmark lap -------------------------------------------------------

## A car's stats as the car script's export names, from: a Dictionary (used as
## is), a path to a .json file (its "car" or "stats" object, or the whole file),
## or a car id (cars/<id>.json if it exists, else the roster's car_stats(id)).
static func car_stats(car_ref: Variant) -> Dictionary:
	if car_ref is Dictionary:
		return car_ref
	var ref := str(car_ref)
	var path := ref if ref.ends_with(".json") else CARS_DIR + ref + ".json"
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			var d: Dictionary = parsed
			for key in ["car", "stats"]:
				if d.get(key) is Dictionary and (d[key] as Dictionary).has("top_speed"):
					return d[key]
			return d
		return {}
	if ref.ends_with(".json") or not ResourceLoader.exists(ROSTER_PATH):
		return {}
	var roster: Object = (load(ROSTER_PATH) as Script).call("shared")
	return roster.call("car_stats", ref) if roster != null and bool(roster.get("ok")) else {}


## Drives one clean flying lap of a track with a car built from stats: no boost,
## no Unleash, no skill, no other cars. Runs in its own World3D under a hidden
## SubViewport, so it can run beside a game. Simulated time is counted on the
## car's own clock, so it is right at any Engine.time_scale and tick rate the
## caller has set (the game's step is 1/60 s).
## opts: run_up (m before the line to start from rest, default 250), max_s (sim
## seconds before giving up, default 400), car_id ("bench").
static func benchmark_lap(tree: SceneTree, car_ref: Variant, track_id: String = "saltline", opts: Dictionary = {}) -> Dictionary:
	var out := {"ok": false, "error": "", "lap_s": -1.0, "top_speed_ms": 0.0, "impacts": 0, "track": track_id,
			"track_loaded": false, "car": str(car_ref) if not (car_ref is Dictionary) else "stats"}
	var stats := car_stats(car_ref)
	if stats.is_empty():
		out["error"] = "no stats for car %s" % str(car_ref)
		return out
	var track: Node3D = TrackLoader.load_track(track_id)
	if track == null:
		out["error"] = "track %s did not load (no track.json yet?)" % track_id
		return out
	out["track_loaded"] = true
	var view := SubViewport.new()
	view.own_world_3d = true
	view.size = Vector2i(4, 4)
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	tree.root.add_child(view)
	view.add_child(track)
	var car: RigidBody3D = CarScript.new()
	car.call("apply_stats", stats)
	car.set("car_id", str(opts.get("car_id", "bench")))
	car.set("input_enabled", false)
	view.add_child(car)
	var impacts := [0]
	var timing := [false]
	car.connect("impacted", func(strength: float) -> void:
		if timing[0] and strength >= 3.0:
			impacts[0] += 1)
	await tree.physics_frame
	var length: float = track.get("length")
	var run_up := float(opts.get("run_up", 250.0))
	var s0 := fposmod(length - run_up, length)
	var tangent: Vector3 = track.call("tangent_at", s0)
	tangent.y = 0.0
	var pos: Vector3 = track.call("point_at", s0)
	pos.y = float(track.call("surface_height", pos)) + float(car.call("ride_height")) + 0.05
	car.call("place", Transform3D(Basis.looking_at(tangent.normalized(), Vector3.UP), pos))
	var pilot = new(track, car, true)
	pilot.allow_boost = false
	pilot._hint = s0
	var max_s := float(opts.get("max_s", 400.0))
	var clock0: float = car.get("clock")
	var travelled := 0.0
	var prev_s := s0
	var t_start := -1.0
	var top := 0.0
	while true:
		pilot.drive_track(0.0)
		var c0: float = car.get("clock")
		await tree.physics_frame
		var t: float = car.get("clock")
		var now := float(track.call("nearest_s", car.global_position, prev_s))
		var ds := now - prev_s
		if ds < -length * 0.5:
			ds += length
		elif ds > length * 0.5:
			ds -= length
		var before := travelled
		travelled += ds
		prev_s = now
		if t_start >= 0.0:
			top = maxf(top, float(car.get("speed")))
		# Crossing the line (run_up) starts the clock; one lap later stops it.
		if t_start < 0.0 and before < run_up and travelled >= run_up:
			t_start = c0 + (t - c0) * (run_up - before) / maxf(travelled - before, 0.0001)
			timing[0] = true
		elif t_start >= 0.0 and travelled >= run_up + length:
			var t_end := c0 + (t - c0) * (run_up + length - before) / maxf(travelled - before, 0.0001)
			out["lap_s"] = t_end - t_start
			out["ok"] = true
			break
		if t - clock0 > max_s or travelled < -50.0:
			out["error"] = "no lap within %.0f s (travelled %.0f m of %.0f)" % [max_s, travelled, run_up + length]
			break
	out["top_speed_ms"] = top
	out["impacts"] = impacts[0]
	view.queue_free()
	# Let it go before returning, so nothing of it steps again after the caller is done.
	await tree.process_frame
	return out
