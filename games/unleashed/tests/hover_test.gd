extends SceneTree
## Headless test of hover cars (DESIGN.md section 4C, slice S17). Builds the
## hover test course (hover/test_course.gd), drives a hover car (Skiff numbers)
## and a wheeled car (Blade, car.gd as it is) by code, and prints one final line:
##   HOVER PASS <n> checks     (exit 0)
##   HOVER FAIL <reason>       (exit 1)
## Run: godot --headless --path <project> --script res://games/unleashed/tests/hover_test.gd
## Times are simulated seconds counted in 1/60 s physics steps.
## Add  -- --cost-only  to run only the physics step cost check (a quick re-measure
## when the machine was busy); the full run is the acceptance test.

const HoverKit := preload("res://games/unleashed/hover/hover_kit.gd")
const HoverPads := preload("res://games/unleashed/hover/hover_pads.gd")
const Surfaces := preload("res://games/unleashed/hover/surfaces.gd")
const Course := preload("res://games/unleashed/hover/test_course.gd")
const Charge := preload("res://games/unleashed/charge/charge.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const STEP := 1.0 / 60.0
const SPEED_UP := 4
const G := 9.8

## Design numbers (section 4C, Skiff) and the tolerances the checks allow.
const RIDE_HEIGHT := 0.55
const RIDE_TOL := 0.05
const HOVER_TOP := 218.0 / 3.6
const HOVER_LAUNCH := 12.0
const HOVER_BRAKE := 15.0
const HOVER_GRIP := 1.15
const WHEEL_GRIP := 1.5

var world: Node3D
var course: Course
var car: RigidBody3D
var checks := 0
var failed := ""
var numbers := {}
var steps := 0
var events: Array = []


func _initialize() -> void:
	Engine.physics_ticks_per_second = 60 * SPEED_UP
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = 32
	InputSetup.ensure_actions()
	world = Node3D.new()
	root.add_child(world)
	course = Course.new()
	world.add_child(course)
	var bus := Events.bus()
	bus.wreck.connect(func(id: String, _p: Vector3, _s: float) -> void: events.append([steps, "wreck", id]))
	bus.cell_filled.connect(func(id: String, c: int) -> void: events.append([steps, "cell_filled", id, c]))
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


func _events(name: String, since: int = 0) -> Array:
	return events.filter(func(e: Array) -> bool: return e[1] == name and e[0] >= since)


# --- Cars -------------------------------------------------------------------

## A fresh car of a drive type, standing on a lane at z (facing -Z), driven by code.
func _spawn(drive_type: String, lane: String, z: float = 0.0, lateral: float = 0.0, id: String = "") -> RigidBody3D:
	if car != null and is_instance_valid(car):
		car.free()
	car = HoverKit.make_car(drive_type)
	car.set("car_id", id if not id.is_empty() else drive_type)
	car.input_enabled = false
	world.add_child(car)
	_place(car, lane, z, lateral)
	return car


func _place(c: RigidBody3D, lane: String, z: float, lateral: float = 0.0, yaw_deg: float = 0.0) -> void:
	var l := course.lane(lane)
	var x: float = l["x"] + lateral
	var start: float = l["start_z"] + z
	if lane == "plaza":
		var centre: Vector3 = l["centre"]
		x = centre.x + lateral
		start = centre.z + 250.0 + z
	var pos := Vector3(x, float(c.call("ride_height")) + 0.05, start)
	c.call("place", Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), pos))


func _drive(c: RigidBody3D, throttle: float, brake: float = 0.0, steer: float = 0.0, handbrake: bool = false) -> void:
	c.set("throttle", throttle)
	c.set("brake", brake)
	c.set("steer", steer)
	c.set("handbrake", handbrake)
	c.set("boosting", false)


## Holds a speed along the car's lane with gentle steering back to the line x.
func _cruise(c: RigidBody3D, want: float, line_x: float) -> void:
	var v: float = c.get("forward_speed")
	var throttle := clampf((want - v) * 0.6 + 0.3, 0.0, 1.0)
	var brake := clampf((v - want - 2.0) * 0.3, 0.0, 1.0)
	var fwd := -c.global_transform.basis.z
	var heading_err := atan2(-fwd.x, -fwd.z)
	var off := c.global_position.x - line_x
	# Steer +1 is left (toward -X when heading -Z): turned left wants steer right; right of the line wants left.
	var steer := clampf(-heading_err * 2.5 + off * 0.08, -1.0, 1.0)
	_drive(c, throttle, brake, steer)


## Gets a car to a speed on its lane and holds it for a moment.
func _run_up(c: RigidBody3D, want: float, line_x: float, max_s: float = 12.0) -> void:
	var t := 0.0
	while t < max_s:
		_cruise(c, want, line_x)
		await physics_frame
		t += STEP
		if absf(float(c.get("forward_speed")) - want) < 0.5 and t > 1.0:
			break


func _gap(c: RigidBody3D, ground_y: float = 0.0) -> float:
	# Pad height on flat ground, measured from the body itself: the pads are at the origin's height.
	return c.global_position.y - ground_y


# --- Tests ------------------------------------------------------------------

func _run() -> void:
	await physics_frame
	print("car script: %s" % ("scripts/car.gd with the hover hook" if HoverKit.real_hook() else "scripts/car.gd WITHOUT the hover hook"))
	numbers["real_hook"] = HoverKit.real_hook()
	if OS.get_cmdline_user_args().has("--cost-only"):
		await _test_step_cost()
		_finish(failed)
		return
	if not _check(HoverKit.real_hook(), "scripts/car.gd carries the hover hook (drive_type, pads, suspension_step)"):
		_finish(failed)
		return
	await _test_rest()
	if failed.is_empty(): await _test_bumps()
	if failed.is_empty(): await _test_launch_and_top_speed()
	if failed.is_empty(): await _test_braking()
	if failed.is_empty(): await _test_lateral_grip()
	if failed.is_empty(): await _test_surfaces()
	if failed.is_empty(): await _test_drift()
	if failed.is_empty(): await _test_kerbs()
	if failed.is_empty(): await _test_jump()
	if failed.is_empty(): await _test_shove()
	if failed.is_empty(): await _test_wall_climb()
	if failed.is_empty(): await _test_wall_segments()
	if failed.is_empty(): await _test_step_cost()
	_finish(failed)


func _test_rest() -> void:
	_spawn("hover", "flat", -20.0)
	await _ticks(3.0)
	var pads := HoverKit.pads_of(car)
	var gap := _gap(car)
	numbers["rest_gap_m"] = gap
	_check(pads != null and int(car.get("wheels_on_ground")) == 4 and absf(gap - RIDE_HEIGHT) <= RIDE_TOL and car.linear_velocity.length() < 0.05,
			"a hover car at rest floats with its pads 0.55 m ±0.05 above the road",
			"pad face %.3f m, %d pads in reach, drift %.3f m/s" % [gap, int(car.get("wheels_on_ground")), car.linear_velocity.length()])


## A 0.4 m bump never lifts all four pads, never touches the hull, and the
## ride height is back in its band within a second.
func _test_bumps() -> void:
	var parts: Array[String] = []
	var ok := true
	var bumps: Array = course.lane("bump")["bumps"]
	var x: float = course.lane("bump")["x"]
	for k in 3:
		var want: float = [10.0, 25.0, 45.0][k]
		var bump_z: float = bumps[k]
		_spawn("hover", "bump", bump_z + 120.0 + want * 1.5)
		var pads := HoverKit.pads_of(car)
		var touched := [0]
		var on_hit := func(_s: float) -> void: touched[0] += 1
		car.connect("impacted", on_hit)
		await _run_up(car, want, x, 8.0)
		var min_pads := 4
		var lo := INF
		var hi := -INF
		var settled_after := -1.0
		var t := 0.0
		var past := -1.0
		var body_contact := false
		while t < 30.0:
			_cruise(car, want, x)
			await physics_frame
			t += STEP
			var z := car.global_position.z
			if z < bump_z + 6.0 and past < 0.0:
				min_pads = mini(min_pads, int(car.get("wheels_on_ground")))
				lo = minf(lo, pads.gap)
				hi = maxf(hi, pads.gap)
				for b in car.get_colliding_bodies():
					if String(b.name).begins_with("bump"):
						body_contact = true
			if z < bump_z - 6.0 and past < 0.0:
				past = t
			if past >= 0.0:
				if absf(_gap(car) - RIDE_HEIGHT) > RIDE_TOL or absf(rad_to_deg(car.global_transform.basis.y.angle_to(Vector3.UP))) > 2.0:
					settled_after = -1.0
				elif settled_after < 0.0:
					settled_after = t - past
				if t - past > 2.0:
					break
		var settle := settled_after if settled_after >= 0.0 else 99.0
		numbers["bump_%d_min_pads" % int(want)] = min_pads
		numbers["bump_%d_gap_range_m" % int(want)] = [lo, hi]
		numbers["bump_%d_settle_s" % int(want)] = settle
		parts.append("%.0f m/s: fewest pads in reach %d, pad face %.2f to %.2f m, hull touched %s, back in band after %.2f s" % [
				want, min_pads, lo, hi, str(body_contact or touched[0] > 0), settle])
		ok = ok and min_pads >= 1 and not body_contact and touched[0] == 0 and settle <= 1.0
	_check(ok, "a 0.4 m bump at 10, 25 and 45 m/s never lifts all four pads or touches the hull, and the ride height is back within ±0.05 m within 1 s", "; ".join(parts))
	# The wheeled car over the same bump at 25 m/s, for comparison.
	_spawn("wheels", "bump", bumps[1] + 160.0)
	await _run_up(car, 25.0, x, 8.0)
	var air := 0.0
	var t2 := 0.0
	while car.global_position.z > bumps[1] - 30.0 and t2 < 10.0:
		_cruise(car, 25.0, x)
		await physics_frame
		t2 += STEP
		if int(car.get("wheels_on_ground")) == 0:
			air += STEP
	numbers["bump_25_wheels_airborne_s"] = air
	print("     wheeled car over the same bump at 25 m/s: %.2f s with no wheel on the ground" % air)


## Full throttle from rest on the flat: launch and top speed inside the hover numbers.
func _test_launch_and_top_speed() -> void:
	var res := {}
	for drive in ["hover", "wheels"]:
		_spawn(drive, "flat", -10.0)
		await _ticks(1.0)
		var x: float = course.lane("flat")["x"]
		var t := 0.0
		var v1 := -1.0
		var t100 := -1.0
		var pitch := 0.0
		while t < 34.0:
			_cruise(car, 999.0, x)
			await physics_frame
			t += STEP
			var v: float = car.get("forward_speed")
			if v1 < 0.0 and t >= 1.0:
				v1 = v
			if t100 < 0.0 and v >= 100.0 / 3.6:
				t100 = t
			if t < 4.0:
				pitch = maxf(pitch, absf(rad_to_deg(asin(clampf((-car.global_transform.basis.z).y, -1.0, 1.0)))))
		res[drive] = {"pitch_deg": pitch, "launch": v1 / 1.0, "zero_100_s": t100, "top_kmh": float(car.get("forward_speed")) * 3.6,
				"top": float(car.get("top_speed"))}
	numbers["launch"] = res
	var h: Dictionary = res["hover"]
	var w: Dictionary = res["wheels"]
	_check(absf(float(h["launch"]) - HOVER_LAUNCH) <= 0.6, "hover launch is 12 m/s² ±0.6 (Skiff)",
			"hover %.2f m/s² (0 to 100 km/h %.2f s), wheels %.2f m/s² (%.2f s)" % [h["launch"], h["zero_100_s"], w["launch"], w["zero_100_s"]])
	_check(float(h["top_kmh"]) >= 218.0 * 0.97 and float(h["top_kmh"]) <= 218.0 * 1.01,
			"hover top speed after 34 s is within 3% of 218 km/h (Skiff)",
			"hover %.1f km/h, wheels %.1f km/h of %.0f" % [h["top_kmh"], w["top_kmh"], float(w["top"]) * 3.6])
	_check(float(h["pitch_deg"]) < 0.5, "no pitch under full throttle on a hover car (drive at the centre of mass): under 0.5 degrees",
			"hover %.2f deg, wheels %.2f deg in the first 4 s" % [h["pitch_deg"], w["pitch_deg"]])


## Air brakes: 15 m/s² against the wheeled 18.
func _test_braking() -> void:
	var res := {}
	for drive in ["hover", "wheels"]:
		_spawn(drive, "flat", -10.0)
		var x: float = course.lane("flat")["x"]
		await _run_up(car, 200.0 / 3.6, x, 20.0)
		var v0: float = car.get("forward_speed")
		var z0 := car.global_position.z
		var t := 0.0
		var max_pitch := 0.0
		while float(car.get("forward_speed")) > 0.5 and t < 8.0:
			_drive(car, 0.0, 1.0, 0.0)
			await physics_frame
			t += STEP
			var fwd := -car.global_transform.basis.z
			max_pitch = maxf(max_pitch, rad_to_deg(asin(clampf(fwd.y, -1.0, 1.0))))
		var d := z0 - car.global_position.z
		res[drive] = {"from_kmh": v0 * 3.6, "distance_m": d, "decel": v0 * v0 / (2.0 * d), "nose_up_deg": max_pitch}
	numbers["braking"] = res
	var h: Dictionary = res["hover"]
	var w: Dictionary = res["wheels"]
	_check(absf(float(h["decel"]) - HOVER_BRAKE) <= 1.0 and float(h["distance_m"]) > float(w["distance_m"]),
			"hover brakes at 15 m/s² ±1 and stops later than the wheeled car from 200 km/h",
			"hover %.1f m/s², %.1f m (nose up %.1f deg); wheels %.1f m/s², %.1f m; %.1f m longer" % [
				h["decel"], h["distance_m"], h["nose_up_deg"], w["decel"], w["distance_m"], float(h["distance_m"]) - float(w["distance_m"])])


## The sideways grip limit: a car standing still is given a 6 m/s sideways
## slide; how hard its grip stops it (g), from the change of its ground velocity
## over 0.15 s (no drive, no coast drag and no downforce at a standstill).
func _grip_limit(drive: String, lane: String) -> float:
	var l := course.lane(lane)
	var z := -20.0
	if l.has("from"):
		z = (float(l["from"]) + float(l["to"])) * 0.5
	_spawn(drive, lane, z if lane != "plaza" else 0.0)
	_drive(car, 0.0)
	await _ticks(1.5)
	var right := car.global_transform.basis.x
	car.linear_velocity += right * 6.0
	await physics_frame
	var v0 := car.linear_velocity
	v0.y = 0.0
	await _ticks(0.15)
	var v1 := car.linear_velocity
	v1.y = 0.0
	return (v0 - v1).length() / 0.15 / G


func _test_lateral_grip() -> void:
	var hover := await _grip_limit("hover", "plaza")
	var wheels := await _grip_limit("wheels", "plaza")
	numbers["grip_limit_g"] = {"hover": hover, "wheels": wheels, "ratio": hover / wheels}
	var h_expect := HOVER_GRIP
	var w_expect := WHEEL_GRIP
	_check(absf(hover - h_expect) <= 0.1 and absf(hover / wheels - 0.77) <= 0.06,
			"hover lateral grip is 1.15 g (±0.1) and 0.77 × the wheeled car's (±0.06)",
			"hover %.2f g (expect %.2f), wheels %.2f g (expect %.2f), ratio %.2f" % [hover, h_expect, wheels, w_expect, hover / wheels])


## Coasting deceleration at 30 m/s on a lane's surface (or the road before it).
func _coast_decel(drive: String, lane: String, on_surface: bool) -> Dictionary:
	var l := course.lane(lane)
	var from: float = l["from"]
	var start := from + 140.0 if on_surface else -10.0
	_spawn(drive, lane, start)
	var x := car.global_position.x
	await _run_up(car, 30.0, x, 6.0)
	if on_surface:
		while car.global_position.z > from - 25.0:
			_cruise(car, 30.0, x)
			await physics_frame
	var since := steps
	var v0: float = car.get("forward_speed")
	var t := 0.0
	while t < 2.0:
		_drive(car, 0.0, 0.0, 0.0)
		await physics_frame
		t += STEP
	var v1: float = car.get("forward_speed")
	return {"decel": (v0 - v1) / t, "surface": String(car.get("surface")), "wrecks": _events("wreck", since).size()}


func _test_surfaces() -> void:
	var res := {}
	var ok := true
	var parts: Array[String] = []
	for drive in ["hover", "wheels"]:
		var road: Dictionary = await _coast_decel(drive, "gravel", false)
		res["%s_road" % drive] = road
		for lane in ["gravel", "grass", "water"]:
			var r: Dictionary = await _coast_decel(drive, lane, true)
			var extra: float = float(r["decel"]) - float(road["decel"])
			var want := Surfaces.drag(lane, drive)
			r["extra_drag"] = extra
			r["design_drag"] = want
			res["%s_%s" % [drive, lane]] = r
			if lane == "water" and drive == "wheels":
				ok = ok and int(r["wrecks"]) >= 1
				parts.append("wheels on water: %d wreck" % int(r["wrecks"]))
				continue
			ok = ok and absf(extra - want) <= 0.2 and r["surface"] == lane and int(r["wrecks"]) == 0
			parts.append("%s on %s: +%.2f m/s² drag (design %.1f)" % [drive, lane, extra, want])
	numbers["surface_drag"] = res
	_check(ok, "coasting drag on gravel, grass and water matches the surface table for hover and wheels; water keeps a hover car's speed and wrecks a wheeled car",
			"; ".join(parts))
	# Grip on each surface against the road, hover and wheels.
	var g := {}
	parts.clear()
	ok = true
	for drive in ["hover", "wheels"]:
		var base: float = await _grip_limit(drive, "plaza")
		for lane in ["gravel", "grass", "water"]:
			if drive == "wheels" and lane == "water":
				continue
			# The surface drag also slows the slide (it acts against the whole ground velocity): take it out.
			var lim: float = await _grip_limit(drive, lane) - Surfaces.drag(lane, drive) / G
			var ratio := lim / base
			g["%s_%s" % [drive, lane]] = ratio
			var want := Surfaces.grip(lane, drive)
			ok = ok and absf(ratio - want) <= 0.05
			parts.append("%s %s ×%.2f (design ×%.2f)" % [drive, lane, ratio, want])
	numbers["surface_grip"] = g
	_check(ok, "sideways grip on gravel, grass and water (less the surface drag) is the surface table's multiple of road grip (±0.05)", "; ".join(parts))


## One drift on the plaza: tap the drift button with steer in, then hold `hold`.
## Returns the drift's numbers, and checks the Charge it earned against the fill rules.
func _drift(drive: String, entry: float, hold: float, seconds: float = 6.0, throttle: float = 0.8) -> Dictionary:
	_spawn(drive, "plaza", 0.0, 120.0)
	await _run_up(car, entry, car.global_position.x, 6.0)
	car.set("charge", 0.0)
	var t := 0.0
	var angle_sum := 0.0
	var n := 0
	var expected := 0.0
	var c0 := 0.0
	var held := 0.0
	var v_start := -1.0
	var v_end := 0.0
	var dropped := false
	while t < seconds:
		var tap := t < 0.35
		_drive(car, throttle, 0.0, 1.0 if tap else hold, tap)
		await physics_frame
		t += STEP
		var drifting: bool = car.get("drifting")
		var a := absf(float(car.get("slide_angle")))
		var v: float = car.get("speed")
		if t >= 2.0:
			if v_start < 0.0:
				v_start = v
				# Empty the meter so the 3 cell cap never cuts the count short.
				car.set("charge", 0.0)
				c0 = 0.0
			if not drifting:
				dropped = true
			angle_sum += a
			n += 1
			held += STEP
			v_end = v
			# The fill rule, from section 4: 0.4 a second from 10 degrees, 0.6 from 30, above 14 m/s, path turning.
			if drifting and v > Charge.DRIFT_MIN_SPEED and a >= Charge.DRIFT_MIN_ANGLE and float(car.call("path_turn_rate")) >= Charge.DRIFT_MIN_TURN \
					and int(car.get("wheels_on_ground")) > 0:
				expected += (Charge.DRIFT_FILL_HIGH if a >= Charge.DRIFT_HIGH_ANGLE else Charge.DRIFT_FILL) * STEP
	_drive(car, 0.0)
	var mean := angle_sum / maxf(n, 1)
	var gained := float(car.get("charge")) - c0
	return {"mean_angle": mean, "held_s": held, "dropped": dropped, "charge": gained, "expected": expected,
			"loss_per_s": (v_start - v_end) / v_start / maxf(held, 0.01), "v_start": v_start}


func _test_drift() -> void:
	var res := {}
	for drive in ["hover", "wheels"]:
		res["%s_light" % drive] = await _drift(drive, 28.0, 0.35)
		res["%s_full" % drive] = await _drift(drive, 28.0, 1.0)
	numbers["drift"] = res
	var hl: Dictionary = res["hover_light"]
	var hf: Dictionary = res["hover_full"]
	var wl: Dictionary = res["wheels_light"]
	var wf: Dictionary = res["wheels_full"]
	_check(not hl["dropped"] and not hf["dropped"] and float(hl["mean_angle"]) >= 15.0,
			"a hover drift holds its angle for 4 s at light and full steer",
			"light %.1f deg, full %.1f deg (wheels %.1f, %.1f)" % [hl["mean_angle"], hf["mean_angle"], wl["mean_angle"], wf["mean_angle"]])
	_check(absf(float(hf["mean_angle"]) - 48.0) <= 5.0 and float(hf["mean_angle"]) > float(wf["mean_angle"]) + 2.0,
			"at full steer a hover car holds the design's bigger angle: 48 degrees ±5, more than the wheeled car",
			"hover %.1f deg, wheels %.1f deg" % [hf["mean_angle"], wf["mean_angle"]])
	var worst := 0.0
	var parts: Array[String] = []
	for key in res:
		var r: Dictionary = res[key]
		var err := absf(float(r["charge"]) - float(r["expected"])) / maxf(float(r["expected"]), 0.01)
		worst = maxf(worst, err)
		parts.append("%s %.3f of %.3f cells" % [key, r["charge"], r["expected"]])
	_check(worst <= 0.03 and float(hl["charge"]) > 1.0, "drift Charge follows the same fill rules on hover and wheels (within 3%) and a held hover drift fills over a cell in 4 s",
			"; ".join(parts))
	_check(float(hl["loss_per_s"]) <= float(wl["loss_per_s"]) + 0.002,
			"a hover drift loses no more speed than a wheeled one at the same steer",
			"hover %.2f%%/s at %.0f deg, wheels %.2f%%/s at %.0f deg" % [float(hl["loss_per_s"]) * 100.0, hl["mean_angle"], float(wl["loss_per_s"]) * 100.0, wl["mean_angle"]])
	# Entry: the drift button starts a hover drift from 10 m/s; a wheeled car needs 12.
	var entered := {}
	for drive in ["hover", "wheels"]:
		_spawn(drive, "plaza", 0.0, -120.0)
		await _run_up(car, 10.5, car.global_position.x, 6.0)
		var got := false
		for i in 20:
			_drive(car, 0.5, 0.0, 1.0, true)
			await physics_frame
			got = got or bool(car.get("drifting"))
		entered[drive] = got
	numbers["drift_entry_10_5"] = entered
	_check(entered["hover"] and not entered["wheels"], "the drift button starts a hover drift at 10.5 m/s, where a wheeled car cannot (9 against 12 m/s)",
			str(entered))


## 50 kerbs crossed at an angle, weaving, at 35 m/s: never rolls past 20 degrees, never flips.
func _test_kerbs() -> void:
	var res := {}
	for drive in ["hover", "wheels"]:
		_spawn(drive, "kerb", -20.0)
		var x: float = course.lane("kerb")["x"]
		var kerbs: Array = course.lane("kerb")["kerbs"]
		await _run_up(car, 35.0, x, 8.0)
		var t := 0.0
		var crossed := 0
		var worst := 0.0
		var min_up := 1.0
		var next := 0
		while next < kerbs.size() and t < 60.0:
			var weave := sin(t * TAU * 0.4) * 3.0
			_cruise(car, 35.0, x + weave)
			await physics_frame
			t += STEP
			var up := car.global_transform.basis.y
			worst = maxf(worst, rad_to_deg(up.angle_to(Vector3.UP)))
			min_up = minf(min_up, up.y)
			if car.global_position.z < float(kerbs[next]) - 4.0:
				crossed += 1
				next += 1
		res[drive] = {"crossed": crossed, "max_tilt_deg": worst, "min_up_y": min_up, "speed": float(car.get("speed"))}
	numbers["kerbs"] = res
	var h: Dictionary = res["hover"]
	_check(int(h["crossed"]) == 50 and float(h["max_tilt_deg"]) < 20.0 and float(h["min_up_y"]) > 0.9,
			"a hover car crosses 50 angled kerbs at 35 m/s without rolling past 20 degrees or flipping",
			"hover %d crossed, worst tilt %.1f deg; wheels %d crossed, worst tilt %.1f deg" % [
				h["crossed"], h["max_tilt_deg"], res["wheels"]["crossed"], res["wheels"]["max_tilt_deg"]])


## Off the kicker at 35 m/s: lands level (under 5 degrees) and does not bounce.
func _test_jump() -> void:
	var res := {}
	for drive in ["hover", "wheels"]:
		var l := course.lane("jump")
		_spawn(drive, "jump", float(l["ramp_z"]) + 200.0)
		var x: float = l["x"]
		await _run_up(car, 35.0, x, 8.0)
		var t := 0.0
		var air := 0.0
		var landed_tilt := -1.0
		var bounce := 0.0
		var phase := 0
		var after := 0.0
		while t < 12.0:
			_cruise(car, 35.0, x)
			await physics_frame
			t += STEP
			var on := int(car.get("wheels_on_ground"))
			if phase == 0 and car.global_position.z < float(l["lip_z"]) and on == 0:
				phase = 1
			if phase == 1:
				if on >= 2:
					landed_tilt = rad_to_deg(car.global_transform.basis.y.angle_to(Vector3.UP))
					phase = 2
				else:
					air += STEP
			elif phase == 2:
				after += STEP
				if on == 0:
					bounce += STEP
				if after > 1.5:
					break
		res[drive] = {"airtime_s": air, "landing_tilt_deg": landed_tilt, "bounce_air_s": bounce}
	numbers["jump"] = res
	var h: Dictionary = res["hover"]
	var w: Dictionary = res["wheels"]
	_check(float(h["landing_tilt_deg"]) >= 0.0 and float(h["landing_tilt_deg"]) < 5.0 and float(h["bounce_air_s"]) < 0.05,
			"off a 1.5 m kicker at 35 m/s a hover car lands level (under 5 degrees) and does not bounce",
			"hover air %.2f s, landing tilt %.1f deg, bounce %.2f s; wheels air %.2f s, tilt %.1f deg, bounce %.2f s" % [
				h["airtime_s"], h["landing_tilt_deg"], h["bounce_air_s"], w["airtime_s"], w["landing_tilt_deg"], w["bounce_air_s"]])
	_check(float(h["airtime_s"]) > float(w["airtime_s"]) * 1.1, "a hover car stays in the air longer on the same jump (air gravity 1.1 against 1.4)",
			"hover %.2f s, wheels %.2f s, ×%.2f" % [h["airtime_s"], w["airtime_s"], float(h["airtime_s"]) / maxf(float(w["airtime_s"]), 0.01)])


## A side check: a 1,200 kg block slides into a standing car at 10 m/s.
## Returns the sideways speed the car picks up (m/s).
func _side_hit(drive: String, shove: float = -1.0) -> float:
	_spawn(drive, "plaza", 0.0, 60.0)
	if shove >= 0.0:
		HoverKit.pads_of(car).shove_scale = shove
	await _ticks(1.5)
	var ram := RigidBody3D.new()
	ram.mass = 1200.0
	ram.gravity_scale = 0.0
	ram.axis_lock_linear_y = true
	ram.axis_lock_angular_x = true
	ram.axis_lock_angular_y = true
	ram.axis_lock_angular_z = true
	ram.collision_layer = 2
	ram.collision_mask = 2
	ram.continuous_cd = true
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.9, 0.5, 4.2)
	shape.shape = box
	ram.add_child(shape)
	var mat := PhysicsMaterial.new()
	mat.friction = 0.25
	mat.bounce = 0.05
	ram.physics_material_override = mat
	world.add_child(ram)
	var hull_y := car.global_position.y - float(car.call("ride_height")) + 0.62
	var pads := HoverKit.pads_of(car)
	if pads != null:
		hull_y += pads.hull_lift()
	ram.global_position = Vector3(car.global_position.x - 6.0, hull_y, car.global_position.z)
	ram.linear_velocity = Vector3(10.0, 0.0, 0.0)
	var peak := 0.0
	for i in 60:
		await physics_frame
		peak = maxf(peak, car.linear_velocity.x)
	ram.free()
	return peak


func _test_shove() -> void:
	var with := await _side_hit("hover")
	var without := await _side_hit("hover", 1.0)
	var wheels := await _side_hit("wheels")
	numbers["shove"] = {"hover": with, "hover_without_rule": without, "wheels": wheels, "rule_ratio": with / maxf(without, 0.01)}
	_check(absf(with / maxf(without, 0.01) - 1.15) <= 0.05 and with > wheels,
			"a hover car takes 1.15× the shove from a side check (±0.05) and is pushed further than a wheeled car",
			"hover %.2f m/s, same car without the rule %.2f m/s (×%.2f), wheeled %.2f m/s" % [with, without, with / maxf(without, 0.01), wheels])


## A hover car thrown at a solid box wall at 50 m/s and 10 degrees: the pads
## must not take the wall's face for ground, so the car rises little.
func _test_wall_climb() -> void:
	_spawn("hover", "plaza", 0.0, 0.0)
	await _ticks(1.5)
	var start := car.global_position
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.6, 1.7, 360.0)
	shape.shape = box
	wall.add_child(shape)
	world.add_child(wall)
	wall.global_position = Vector3(start.x - 12.0, 0.35, start.z - 175.0)
	var pose := Transform3D(Basis(Vector3.UP, deg_to_rad(10.0)), start)
	car.call("place", pose)
	await physics_frame
	var v := -pose.basis.z * 50.0
	car.linear_velocity = v
	PhysicsServer3D.body_set_state(car.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, v)
	var top := 0.0
	for i in roundi(2.5 / STEP):
		_drive(car, 1.0)
		await physics_frame
		top = maxf(top, car.global_position.y - float(car.call("ride_height")))
	wall.free()
	numbers["wall_rise_m"] = top
	_check(top < 0.3, "a hover car hitting a solid box wall at 50 m/s and 10 degrees rises under 0.3 m",
			"%.2f m above its ride height at most" % top)


## A wall like the practice circuit's: one static body in the wall group, one
## 0.6 m by 1.7 m box per 2 m of wall (a little overlap), reaching 0.5 m below
## the road. Runs along -Z, its inner face `gap` m to the car's left.
func _segmented_wall(x: float, z_from: float, z_to: float) -> StaticBody3D:
	var wall := StaticBody3D.new()
	wall.name = "Walls"
	wall.collision_layer = 1
	wall.collision_mask = 0
	wall.add_to_group("unleashed_wall")
	world.add_child(wall)
	var z := z_from
	while z > z_to:
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.6, 1.7, 2.05)
		shape.shape = box
		shape.position = Vector3(x, 0.35, z - 1.0)
		wall.add_child(shape)
		z -= 2.0
	return wall


## How far above its ride height a hover car gets after hitting a wall at the
## given speed and angle (degrees off the wall), and its worst height error
## either way. segmented: the circuit's 2 m boxes; otherwise one long box.
func _wall_hit(speed: float, deg: float, segmented: bool) -> Vector2:
	_spawn("hover", "plaza", 0.0, 0.0)
	await _ticks(1.5)
	var start := car.global_position
	var wall: StaticBody3D
	var wx := start.x - 8.0
	if segmented:
		wall = _segmented_wall(wx, start.z + 5.0, start.z - 400.0)
	else:
		wall = StaticBody3D.new()
		wall.collision_layer = 1
		wall.collision_mask = 0
		wall.add_to_group("unleashed_wall")
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.6, 1.7, 405.0)
		shape.shape = box
		wall.add_child(shape)
		world.add_child(wall)
		wall.global_position = Vector3(wx, 0.35, start.z - 197.5)
	var pose := Transform3D(Basis(Vector3.UP, deg_to_rad(deg)), start)
	car.call("place", pose)
	await physics_frame
	var v := -pose.basis.z * speed
	car.linear_velocity = v
	PhysicsServer3D.body_set_state(car.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, v)
	var top := 0.0
	var low := 0.0
	for i in roundi(2.5 / STEP):
		_drive(car, 1.0)
		await physics_frame
		var rise := car.global_position.y - float(car.call("ride_height"))
		top = maxf(top, rise)
		low = minf(low, rise)
	wall.free()
	return Vector2(top, low)


## The wheeled car's rule: hit a wall and slide along it, within 0.3 m of ride
## height, on the circuit's segmented wall and on one solid wall.
func _test_wall_segments() -> void:
	var worst := 0.0
	var parts: Array[String] = []
	for segmented in [true, false]:
		for speed in [30.0, 50.0, 70.0]:
			for deg in [10.0, 25.0]:
				var r: Vector2 = await _wall_hit(speed, deg, segmented)
				var err := maxf(r.x, -r.y)
				worst = maxf(worst, err)
				numbers["wall_%s_%d_%d_m" % ["seg" if segmented else "solid", int(speed), int(deg)]] = err
				parts.append("%s %.0f m/s %.0f deg: %.2f" % ["seg" if segmented else "solid", speed, deg, err])
	numbers["wall_segments_worst_m"] = worst
	_check(worst < 0.3, "a hover car hitting a segmented or a solid wall at 30, 50 and 70 m/s and 10 and 25 degrees stays within 0.3 m of its ride height",
			"worst %.2f m; %s" % [worst, "; ".join(parts)])


## Physics step cost: 24 hover cars against 24 wheeled cars on the plaza.
func _step_cost(drive: String) -> float:
	if car != null and is_instance_valid(car):
		car.free()
	var cars: Array = []
	for i in 24:
		var c := HoverKit.make_car(drive)
		c.set("car_id", "%s%d" % [drive, i])
		c.input_enabled = false
		world.add_child(c)
		_place(c, "plaza", -float(i / 6) * 12.0, -60.0 + float(i % 6) * 8.0)
		cars.append(c)
	await _ticks(0.5)
	var total := 0
	var frames := 0
	var t0 := Time.get_ticks_usec()
	for i in 240:
		for c in cars:
			_drive(c, 0.6, 0.0, 0.2)
		await physics_frame
		frames += 1
	total = Time.get_ticks_usec() - t0
	for c in cars:
		c.free()
	return float(total) / frames


func _test_step_cost() -> void:
	# 1. The suspension branch itself, side by side in the same frames: the pads'
	# suspension_step against car.gd's _wheel_step, for a hover and a wheeled car
	# standing on the plaza. Batches alternate, and each side keeps its fastest
	# batch, so other programs on the machine (which only ever add time) drop out.
	var h := HoverKit.make_car("hover")
	var w := HoverKit.make_car("wheels")
	for c in [h, w]:
		c.input_enabled = false
		world.add_child(c)
	_place(h, "plaza", 0.0, -20.0)
	_place(w, "plaza", 0.0, 20.0)
	await _ticks(1.5)
	var pads := HoverKit.pads_of(h)
	var best_h := INF
	var best_w := INF
	var reps := 50
	for batch in 40:
		var t0 := Time.get_ticks_usec()
		for r in reps:
			pads.suspension_step(h, STEP, 0.0, 0.0)
		var t1 := Time.get_ticks_usec()
		var xf := w.global_transform
		for r in reps:
			w.call("_wheel_step", STEP, xf, xf.basis.y, -xf.basis.z, w.linear_velocity, 0.0, 0.0)
		var t2 := Time.get_ticks_usec()
		best_h = minf(best_h, float(t1 - t0) / reps)
		best_w = minf(best_w, float(t2 - t1) / reps)
	h.free()
	w.free()
	# 2. Whole physics frames with 24 cars of each kind, for the record (noisy on a busy machine).
	var hover := INF
	var wheels := INF
	for round in 3:
		wheels = minf(wheels, await _step_cost("wheels"))
		hover = minf(hover, await _step_cost("hover"))
	numbers["step_cost"] = {"suspension_us_hover": best_h, "suspension_us_wheels": best_w, "suspension_ratio": best_h / best_w,
			"frame_us_24_hover": hover, "frame_us_24_wheels": wheels, "frame_ratio": hover / wheels}
	_check(best_h <= best_w * 1.05, "the hover suspension step costs within 5% of the wheeled one (same four rays)",
			"pads %.1f us, wheels %.1f us a car a step (×%.3f); whole frames with 24 cars: hover %.0f us, wheels %.0f us (×%.2f)" % [
				best_h, best_w, best_h / best_w, hover, wheels, hover / wheels])

func _finish(reason: String) -> void:
	print("NUMBERS %s" % JSON.stringify(numbers))
	if car != null and is_instance_valid(car):
		car.free()
	if world != null:
		world.free()
	Events.reset()
	if reason.is_empty():
		print("HOVER PASS %d checks" % checks)
		quit(0)
	else:
		print("HOVER FAIL %s" % reason)
		quit(1)
