extends SceneTree
## Headless test of the car's save and restore (DESIGN.md section 5B, slice S2):
## a moving car is saved with snapshot() at three moments (drifting, boosting,
## Unleashed), the state goes through JSON as it would over a network, and is
## restored into a fresh car in a world of its own. The restored car must match
## position, velocity, Charge and timers at once, and both cars, driven by the
## same input structures, must stay close for 5 seconds. Prints one final line:
##   CARSTATE PASS <n> checks     (exit 0)
##   CARSTATE FAIL <reason>       (exit 1)
## Run: godot --headless --path <project> --script res://games/unleashed/tests/car_state_test.gd

const CarScript := preload("res://games/unleashed/scripts/car.gd")
const CarInput := preload("res://games/unleashed/charge/car_input.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const STEP := 1.0 / 60.0
const SPEED_UP := 4
## How far apart the two cars may drift over the 5 seconds (m), and how close at once.
const FOLLOW_TOLERANCE := 0.5
const RESTORE_TOLERANCE := 0.001

var checks := 0
var failed := ""
var numbers := {}
var _views: Array[SubViewport] = []


func _initialize() -> void:
	Engine.physics_ticks_per_second = 60 * SPEED_UP
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = 32
	_run.call_deferred()


func _check(ok: bool, sentence: String, detail: String = "") -> bool:
	if not failed.is_empty():
		return false
	checks += 1
	print("%s %s%s" % ["ok  " if ok else "FAIL", sentence, (" (" + detail + ")") if not detail.is_empty() else ""])
	if not ok:
		failed = sentence + ((": " + detail) if not detail.is_empty() else "")
	return ok


## A flat world of its own: a hidden viewport with its own World3D and a ground box.
func _world() -> SubViewport:
	var view := SubViewport.new()
	view.own_world_3d = true
	view.size = Vector2i(4, 4)
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(view)
	var ground := StaticBody3D.new()
	ground.name = "road_ground"
	ground.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4000.0, 1.0, 4000.0)
	shape.shape = box
	ground.add_child(shape)
	view.add_child(ground)
	ground.position = Vector3(0.0, -0.5, 0.0)
	_views.append(view)
	return view


func _car(view: SubViewport, id: String) -> RigidBody3D:
	var car: RigidBody3D = CarScript.new()
	car.set("car_id", id)
	car.set("input_enabled", false)
	view.add_child(car)
	return car


## The same input structure for every car at scenario time t (seconds).
## Run up, a handbrake drift to the left held at 0.55 steer, then straight with
## Boost held (boost starts once the drift ends), a Skill press, an Unleash press.
static func _input(t: float, unleash_at: float) -> Dictionary:
	var d := CarInput.make()
	d["throttle"] = 1.0
	if t >= 3.0 and t < 3.4:
		d["handbrake"] = true
		d["steer"] = 1.0
	elif t >= 3.4 and t < 6.0:
		d["steer"] = 0.55
	elif t >= 6.0:
		d["boost"] = true
		d["steer"] = 0.1 * sin(t * 2.0)
	if absf(t - 5.0) < STEP * 0.5:
		d["skill"] = true
	if unleash_at > 0.0 and absf(t - unleash_at) < STEP * 0.5:
		d["unleash"] = true
	return d


func _run() -> void:
	await physics_frame
	# [label, seconds before the snapshot, Charge given at the start, Unleash press time]
	var scenarios := [["drifting", 4.6, 1.0, -1.0], ["boosting", 7.0, 1.0, -1.0], ["unleashed", 7.5, 3.0, 6.2]]
	for sc: Array in scenarios:
		if failed.is_empty():
			await _scenario(sc[0], sc[1], sc[2], sc[3])
	_finish(failed)


func _scenario(label: String, snap_at: float, cells: float, unleash_at: float) -> void:
	# Both worlds exist from the start (a world made in the same tick as the restore
	# has not settled its ground yet; a race's world is always older than a respawn).
	var world_a := _world()
	var world_b := _world()
	var a := _car(world_a, "a_" + label)
	await physics_frame
	a.call("place", Transform3D(Basis.looking_at(Vector3.RIGHT, Vector3.UP), Vector3(-1500.0, float(a.call("ride_height")) + 0.05, 0.0)))
	a.set("charge", cells)
	a.call("ghost_for", 30.0)
	a.get("rules")["unleash_refund"] = 0.25
	await physics_frame
	var t := 0.0
	while t < snap_at - STEP * 0.5:
		a.call("apply_input", _input(t, unleash_at))
		await physics_frame
		t += STEP
	# Save, through JSON (as a network or a save file would carry it), into a fresh car.
	var state: Dictionary = a.call("snapshot")
	var text := JSON.stringify(state, "", true, true)
	var parsed: Variant = JSON.parse_string(text)
	# No physics step between the save and the restore: both are made in this tick.
	var b := _car(world_b, "fresh")
	b.call("restore", parsed)
	var detail := "drifting %s, boosting %s, unleashed %s, Charge %.3f, speed %.1f m/s, %d bytes" % [
			str(a.get("drifting")), str(a.call("is_boosting")), str(a.get("unleashed")), float(a.get("charge")),
			float(a.get("speed")), text.length()]
	match label:
		"drifting":
			_check(bool(a.get("drifting")) and float(a.get("speed")) > 15.0, "the car is moving and drifting when saved", detail)
		"boosting":
			_check(bool(a.call("is_boosting")) and not bool(a.get("drifting")), "the car is moving and boosting when saved", detail)
		"unleashed":
			_check(bool(a.get("unleashed")) and float(a.call("unleash_time_left")) > 1.0, "the car is Unleashed when saved", detail)
	if not failed.is_empty():
		return
	var same := _compare(a, b)
	_check(same.is_empty(), "%s: restoring into a fresh car reproduces position, velocity, Charge and timers" % label,
			"all equal" if same.is_empty() else same)
	if not failed.is_empty():
		return
	# Five seconds of the same inputs.
	var worst := 0.0
	var worst_v := 0.0
	var worst_c := 0.0
	var both_events := 0
	for i in roundi(5.0 / STEP):
		var input := _input(t, unleash_at)
		a.call("apply_input", input)
		b.call("apply_input", input)
		await physics_frame
		t += STEP
		worst = maxf(worst, a.global_position.distance_to(b.global_position))
		worst_v = maxf(worst_v, a.linear_velocity.distance_to(b.linear_velocity))
		worst_c = maxf(worst_c, absf(float(a.get("charge")) - float(b.get("charge"))))
		if bool(a.get("drifting")) != bool(b.get("drifting")) or bool(a.call("is_boosting")) != bool(b.call("is_boosting")) \
				or bool(a.get("unleashed")) != bool(b.get("unleashed")):
			both_events += 1
	numbers[label + "_max_apart_m"] = worst
	numbers[label + "_max_speed_diff_ms"] = worst_v
	_check(worst <= FOLLOW_TOLERANCE and worst_c <= 0.05 and both_events <= 3,
			"%s: under the same inputs the two cars stay within %.1f m for 5 s" % [label, FOLLOW_TOLERANCE],
			"at most %.3f m apart, velocity within %.3f m/s, Charge within %.3f, %d steps where drift, boost or Unleash differed; ends at %.1f m/s, Charge %.2f" % [
				worst, worst_v, worst_c, both_events, float(a.get("speed")), float(a.get("charge"))])
	for v in [world_a, world_b]:
		v.queue_free()
	_views.clear()
	await physics_frame


## "" when b matches a, else what differs.
func _compare(a: RigidBody3D, b: RigidBody3D) -> String:
	var out: Array[String] = []
	if a.global_position.distance_to(b.global_position) > RESTORE_TOLERANCE:
		out.append("position %s vs %s" % [a.global_position, b.global_position])
	if a.global_basis.x.distance_to(b.global_basis.x) > RESTORE_TOLERANCE or a.global_basis.z.distance_to(b.global_basis.z) > RESTORE_TOLERANCE:
		out.append("rotation")
	if a.linear_velocity.distance_to(b.linear_velocity) > RESTORE_TOLERANCE:
		out.append("velocity %s vs %s" % [a.linear_velocity, b.linear_velocity])
	if a.angular_velocity.distance_to(b.angular_velocity) > RESTORE_TOLERANCE:
		out.append("spin")
	for key in ["charge", "clock", "ghost_until", "slide_angle", "rear_grip", "steer_angle", "airborne_time"]:
		if absf(float(a.get(key)) - float(b.get(key))) > RESTORE_TOLERANCE:
			out.append("%s %.4f vs %.4f" % [key, float(a.get(key)), float(b.get(key))])
	for key in ["drifting", "unleashed", "ghosted", "boosting", "slipstreaming"]:
		if bool(a.get(key)) != bool(b.get(key)):
			out.append(key)
	if bool(a.call("is_boosting")) != bool(b.call("is_boosting")):
		out.append("is_boosting")
	if absf(float(a.call("unleash_time_left")) - float(b.call("unleash_time_left"))) > RESTORE_TOLERANCE:
		out.append("unleash time left %.3f vs %.3f" % [float(a.call("unleash_time_left")), float(b.call("unleash_time_left"))])
	if absf(float(a.call("path_turn_rate")) - float(b.call("path_turn_rate"))) > RESTORE_TOLERANCE:
		out.append("path turn rate")
	if a.get("rules") != b.get("rules"):
		out.append("rules")
	var sa: Dictionary = a.call("snapshot")
	var sb: Dictionary = b.call("snapshot")
	for part in ["charge", "traffic", "car"]:
		var da: Dictionary = sa[part]
		var db: Dictionary = sb[part]
		for k in da:
			if k == "clock" and part != "car":
				continue
			if not _same(da[k], db.get(k)):
				out.append("%s.%s %s vs %s" % [part, k, JSON.stringify(da[k], "", true, true), JSON.stringify(db.get(k), "", true, true)])
	return ", ".join(out)


## Equal values, numbers to 1e-9 (the JSON round trip may move the last digit).
static func _same(x: Variant, y: Variant) -> bool:
	if (x is float or x is int) and (y is float or y is int):
		return absf(float(x) - float(y)) <= 1e-9 * maxf(1.0, absf(float(x)))
	if x is Array and y is Array:
		if (x as Array).size() != (y as Array).size():
			return false
		for i in (x as Array).size():
			if not _same(x[i], y[i]):
				return false
		return true
	if x is Dictionary and y is Dictionary:
		if (x as Dictionary).size() != (y as Dictionary).size():
			return false
		for k in x:
			if not (y as Dictionary).has(k) or not _same(x[k], y[k]):
				return false
		return true
	return x == y


func _finish(reason: String) -> void:
	print("NUMBERS %s" % JSON.stringify(numbers))
	for v in _views:
		v.free()
	Events.reset()
	if reason.is_empty():
		print("CARSTATE PASS %d checks" % checks)
		quit(0)
	else:
		print("CARSTATE FAIL %s" % reason)
		quit(1)
