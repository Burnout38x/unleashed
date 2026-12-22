extends SceneTree
## Headless chase camera test. Final line:  CAMERA PASS <n> checks   or   CAMERA FAIL <reason>
## Run: godot --headless --path <project> --script res://games/unleashed/tests/camera_test.gd
## Checks: the same framing at 30, 60 and 120 frames a second; no clipping in
## a drive along a wall (and past a pillar on the car layer) and through the
## Saltline hairpin; the field of view inside its limits; no shake with reduce
## motion; the car inside a central part of the frame, large enough to read,
## through a full lap of the grey track and of Saltline (with drift angles and
## kicks); hover and wheeled cars framed the same; look back and the views.
## Laps use a scripted car on the racing line (no physics), so they are quick
## and the same every run; the hover test uses the game's real cars at rest.

const CameraScript := preload("res://games/unleashed/scripts/chase_camera.gd")
const RigMath := preload("res://games/unleashed/camera/rig_math.gd")
const TrackLoader := preload("res://games/unleashed/track/track_loader.gd")
const CarScript := preload("res://games/unleashed/scripts/car.gd")
const Autopilot := preload("res://games/unleashed/tests/autopilot.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const Profile := preload("res://games/unleashed/progress/profile.gd")

const ASPECT := 16.0 / 9.0
## The central part of the frame the car's middle must stay in (screen units, -1 to 1).
const FRAME_X := 0.42
const FRAME_Y := [-0.72, 0.05]
## Least share of the screen width the car's body must cover in the far view.
const MIN_WIDTH := 0.12

var checks := 0
var failed := ""


class FakeCar extends Node3D:
	var speed := 0.0
	var top_speed := 60.0
	var forward_speed := 0.0
	var car_id := "fake"
	var vel := Vector3.ZERO
	var slide_ratio := 0.0
	var airborne := false
	var boosting := false
	var unleashed := false
	var surface := "road"
	var drive_type := "wheels"
	var ride := 0.5
	var pads: Object = null

	func race_velocity() -> Vector3:
		return vel

	func ride_height() -> float:
		return ride


func _initialize() -> void:
	Profile.use_memory_only(true)
	_run.call_deferred()


func _run() -> void:
	_frame_rate()
	_reduce_motion()
	_views_and_look_back()
	_scenes()
	await _wall_drive()
	await _hover_framing()
	await _lap("grey", false)
	await _lap("saltline", true)
	Events.reset()
	ok(checks >= 30, "only %d checks ran (a script failed to load?)" % checks)
	if failed.is_empty():
		print("CAMERA PASS %d checks" % checks)
		quit(0)
	else:
		print("CAMERA FAIL " + failed)
		quit(1)


func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond and failed.is_empty():
		failed = what
		push_error(what)


# --- Helpers ---------------------------------------------------------------------

func _camera(car: Node3D, parent: Node = null) -> Camera3D:
	var cam: Camera3D = CameraScript.new()
	cam.set("manual", true)
	cam.set("aspect_override", ASPECT)
	cam.set("reduce_motion", false)
	(parent if parent != null else root).add_child(cam)
	cam.set("reduce_motion", false)
	cam.set("shake_scale", 1.0)
	cam.set("fov_offset", 0.0)
	cam.set("target", car)
	return cam


func _fake(parent: Node = null) -> FakeCar:
	var car := FakeCar.new()
	(parent if parent != null else root).add_child(car)
	return car


func _anchor(car: Node3D) -> Vector3:
	var ride := float(car.call("ride_height")) if car.has_method("ride_height") else 0.0
	return car.global_position + Vector3.UP * (0.6 - ride)


## A scripted path: position, heading and speed at time t, integrated finely
## once, then read at any frame time (frames at 30, 60 and 120 a second land on
## the same table points).
func _path_table(seconds: float) -> Array:
	var fine := 1.0 / 960.0
	var n := int(round(seconds / fine))
	var out: Array = []
	var pos := Vector3.ZERO
	var yaw := 0.0
	for i in n + 1:
		var t := i * fine
		var speed := 18.0 + 22.0 * clampf(t / 3.0, 0.0, 1.0) - 14.0 * clampf((t - 4.0) / 0.8, 0.0, 1.0)
		var yaw_rate := 0.9 * sin(t * 1.3) + (1.2 if t > 3.2 and t < 4.4 else 0.0)
		var slide := 0.35 * sin(t * 0.9)
		var y := 0.6 * sin(t * 0.7)
		out.append([pos + Vector3.UP * (0.5 + y), yaw, speed, slide, yaw_rate])
		yaw += yaw_rate * fine
		pos += Vector3(sin(yaw), 0.0, cos(yaw)) * -speed * fine
	return out


func _put(car: FakeCar, row: Array) -> void:
	var yaw: float = row[1]
	var slide: float = row[3]
	var fwd := Vector3(sin(yaw), 0.0, cos(yaw)) * -1.0
	car.global_transform = Transform3D(Basis(Vector3.UP, yaw + slide), row[0])
	car.vel = fwd * float(row[2])
	car.speed = float(row[2])
	car.forward_speed = float(row[2]) * cos(slide)
	car.slide_ratio = absf(slide) / 0.6


# --- Frame rate independence ---------------------------------------------------------

func _frame_rate() -> void:
	var table := _path_table(6.0)
	var results := {}
	for fps: int in [30, 60, 120]:
		var car := _fake()
		var cam := _camera(car)
		_put(car, table[0])
		cam.call("snap")
		var stride := 960 / fps
		var poses: Array = []
		var i := 0
		while i + stride < table.size():
			i += stride
			_put(car, table[i])
			cam.call("step", 1.0 / fps)
			if i % 32 == 0:
				poses.append([cam.global_transform, cam.fov])
		results[fps] = poses
		cam.free()
		car.free()
	var worst_pos := 0.0
	var worst_ang := 0.0
	var worst_fov := 0.0
	for fps: int in [30, 60]:
		var a: Array = results[fps]
		var b: Array = results[120]
		ok(a.size() == b.size() and a.size() > 100, "frame rate runs differ in length")
		for k in mini(a.size(), b.size()):
			var xa: Transform3D = a[k][0]
			var xb: Transform3D = b[k][0]
			worst_pos = maxf(worst_pos, xa.origin.distance_to(xb.origin))
			worst_ang = maxf(worst_ang, rad_to_deg(xa.basis.get_rotation_quaternion().angle_to(xb.basis.get_rotation_quaternion())))
			worst_fov = maxf(worst_fov, absf(float(a[k][1]) - float(b[k][1])))
	print("frame rate: worst eye gap %.4f m, angle %.3f deg, fov %.3f deg (30 and 60 against 120)" % [worst_pos, worst_ang, worst_fov])
	ok(worst_pos < 0.03, "eye differs between frame rates by %.3f m" % worst_pos)
	ok(worst_ang < 0.3, "aim differs between frame rates by %.3f deg" % worst_ang)
	ok(worst_fov < 0.1, "field of view differs between frame rates by %.3f deg" % worst_fov)


# --- Reduce motion: no shake at all -------------------------------------------------------

func _reduce_motion() -> void:
	var table := _path_table(3.0)
	# [reduce motion, shake strength, impulses]
	var modes := [[true, 1.0, true], [true, 1.0, false], [false, 0.0, true], [false, 0.0, false], [false, 1.0, true]]
	var finals: Array = []
	for m: Array in modes:
		var car := _fake()
		var cam := _camera(car)
		cam.set("reduce_motion", m[0])
		cam.set("shake_scale", m[1])
		_put(car, table[0])
		cam.call("snap")
		var moved := 0.0
		for i in range(16, table.size(), 16):
			_put(car, table[i])
			car.surface = "gravel"
			if m[2] and i % 320 == 0:
				cam.call("shake", 20.0)
			cam.call("step", 1.0 / 60.0)
		finals.append(cam.global_transform)
		cam.free()
		car.free()
	ok((finals[0] as Transform3D).is_equal_approx(finals[1]), "reduce motion still shakes")
	ok((finals[2] as Transform3D).is_equal_approx(finals[3]), "shake strength 0 still shakes")
	ok(not (finals[4] as Transform3D).is_equal_approx(finals[3]), "shake does nothing at full strength")


# --- Views and look back -------------------------------------------------------------------

func _views_and_look_back() -> void:
	var car := _fake()
	car.global_transform = Transform3D(Basis(), Vector3(0.0, 0.5, 0.0))
	var cam := _camera(car)
	var names: PackedStringArray = cam.call("views")
	ok(names.size() >= 3 and names.has("far") and names.has("near") and names.has("bumper"), "views() lacks far, near, bumper")
	ok(cam.call("set_view", "nope") == false, "set_view accepted an unknown view")
	var anchor := _anchor(car)
	var nose := -car.global_transform.basis.z
	var dist := {}
	for v: String in names:
		ok(cam.call("set_view", v) == true, "set_view refused " + v)
		cam.call("snap")
		for i in 10:
			cam.call("step", 1.0 / 60.0)
		dist[v] = (cam.global_position - anchor).dot(-nose)
		var p := RigMath.project(cam.global_transform, cam.fov, ASPECT, anchor)
		if v != "bumper":
			ok(p.z > 0.0 and absf(p.x) < 0.1 and absf(p.y - (-0.333)) < 0.05, "car not framed a third up in view %s (%.2f, %.2f)" % [v, p.x, p.y])
	ok(float(dist["far"]) > float(dist["near"]) + 1.0, "far view is not further back than near")
	ok(float(dist["bumper"]) < -2.0, "bumper view is not ahead of the nose")
	var bump_fwd := -cam.global_transform.basis.z
	ok(bump_fwd.dot(nose) > 0.95, "bumper view does not look ahead")
	cam.call("set_view", "far")
	cam.set("look_back", true)
	cam.call("step", 1.0 / 60.0)
	var eye_lb := cam.global_position
	ok((eye_lb - anchor).dot(nose) > 3.0, "look back eye is not in front of the car")
	ok((-cam.global_transform.basis.z).dot(nose) < -0.8, "look back does not look backward")
	cam.set("look_back", false)
	cam.call("step", 1.0 / 60.0)
	ok((cam.global_position - anchor).dot(nose) < -4.0, "camera did not return behind after look back")
	cam.free()
	car.free()


# --- Wreck and finish scenes -------------------------------------------------------------------

func _scenes() -> void:
	var car := _fake()
	car.car_id = "scene_car"
	car.global_transform = Transform3D(Basis(), Vector3(0.0, 0.5, 0.0))
	var cam := _camera(car)
	cam.call("snap")
	cam.call("step", 1.0 / 60.0)
	var point := Vector3(0.0, 0.2, -1.0)
	var r: Dictionary = cam.call("play_wreck", point, true)
	var mode := str(cam.call("_crash_setting"))
	ok(bool(r["played"]) == (mode != "off"), "play_wreck played with Crash camera %s" % mode)
	if bool(r["played"]):
		ok(absf(float(r["time_scale"]) - (0.3 if mode == "full" else 1.0)) < 0.001 and absf(float(r["seconds"]) - 1.5) < 0.001,
				"play_wreck asked for %s at %s s" % [r["time_scale"], r["seconds"]])
		var flat0 := cam.global_position - point
		flat0.y = 0.0
		var ended := [false]
		cam.connect("scene_finished", func(n: String) -> void: ended[0] = n == "wreck")
		# Game time runs at 0.3 under the slow motion; the orbit counts real seconds.
		Engine.time_scale = 0.3
		var flat1 := Vector3.ZERO
		for i in 89:
			cam.call("step", 0.3 / 60.0)
		flat1 = cam.global_position - point
		flat1.y = 0.0
		Engine.time_scale = 1.0
		var turned := rad_to_deg(absf(flat0.signed_angle_to(flat1, Vector3.UP)))
		ok(absf(turned - 40.0) < 3.0, "wreck camera orbited %.1f degrees in 1.5 real seconds, not 40" % turned)
		cam.call("step", 1.0 / 60.0)
		cam.call("step", 1.0 / 60.0)
		ok(ended[0] and str(cam.get("scene")) == "", "wreck scene did not end by itself")
	var r2: Dictionary = cam.call("play_wreck", point, false)
	ok(not bool(r2["played"]) or absf(float(r2["time_scale"]) - 1.0) < 0.001, "slow motion asked for with more than one human")
	cam.call("stop_scene")
	cam.set("split", true)
	var r3: Dictionary = cam.call("play_wreck", point, true)
	ok(not bool(r3["played"]) or absf(float(r3["time_scale"]) - 1.0) < 0.001, "slow motion asked for in split screen")
	cam.call("stop_scene")
	cam.set("split", false)
	for i in 40:
		cam.call("step", 1.0 / 60.0)
	cam.call("play_finish")
	var a0 := cam.global_position - _anchor(car)
	for i in 240:
		cam.call("step", 1.0 / 60.0)
	var a1 := cam.global_position - _anchor(car)
	a0.y = 0.0
	a1.y = 0.0
	var p := RigMath.project(cam.global_transform, cam.fov, ASPECT, _anchor(car))
	ok(rad_to_deg(absf(a0.signed_angle_to(a1, Vector3.UP))) > 15.0 and p.z > 0.0 and absf(p.x) < 0.3, "finish orbit did not turn round the car")
	cam.call("stop_scene")
	cam.free()
	car.free()


# --- Clipping: a drive along a wall and past a pillar -----------------------------------------

func _box(parent: Node, size: Vector3, pos: Vector3, layer: int) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	parent.add_child(body)
	body.global_position = pos


func _clear_of_world(cam: Camera3D, car: Node3D, label: String) -> bool:
	var space := cam.get_world_3d().direct_space_state
	var sphere := SphereShape3D.new()
	sphere.radius = 0.2
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = sphere
	q.transform = Transform3D(Basis(), cam.global_position)
	q.collision_mask = 1 | 2
	if car is CollisionObject3D:
		q.exclude = [(car as CollisionObject3D).get_rid()]
	var inside := not space.intersect_shape(q, 1).is_empty()
	var from := _anchor(car) + Vector3.UP * 0.55
	var ray := PhysicsRayQueryParameters3D.create(from, cam.global_position, 1 | 2)
	if car is CollisionObject3D:
		ray.exclude = [(car as CollisionObject3D).get_rid()]
	var blocked := not space.intersect_ray(ray).is_empty()
	var near_car := cam.global_position.distance_to(_anchor(car)) < 1.6
	if inside or blocked or near_car:
		print("clip at %s: inside %s, blocked %s, too near %s, eye %s" % [label, inside, blocked, near_car, cam.global_position])
	return not (inside or blocked or near_car)


func _wall_drive() -> void:
	var world := Node3D.new()
	root.add_child(world)
	_box(world, Vector3(400, 1, 400), Vector3(0, -0.5, -100), 1)
	_box(world, Vector3(0.6, 3.0, 260), Vector3(-3.0, 1.5, -80), 1)
	_box(world, Vector3(2.0, 1.4, 4.4), Vector3(-0.5, 0.7, -118), 2)
	var car := _fake(world)
	var cam := _camera(car, world)
	await physics_frame
	await physics_frame
	var pos := Vector3(-1.4, 0.5, 30.0)
	var yaw := 0.0
	var speed := 30.0
	car.global_transform = Transform3D(Basis(Vector3.UP, yaw), pos)
	cam.call("snap")
	var clear := true
	var dt := 1.0 / 60.0
	for i in 600:
		var t := i * dt
		var rate := 0.0
		if t > 4.0 and t < 5.2:
			rate = -1.6
		elif t > 6.0 and t < 7.4:
			rate = 1.8
		yaw += rate * dt
		var fwd := Vector3(sin(yaw), 0.0, cos(yaw)) * -1.0
		pos += fwd * speed * dt
		car.global_transform = Transform3D(Basis(Vector3.UP, yaw + rate * 0.2), pos)
		car.vel = fwd * speed
		car.speed = speed
		car.forward_speed = speed
		cam.call("step", dt)
		if clear and not _clear_of_world(cam, car, "wall drive %.2f s" % t):
			clear = false
	ok(clear, "camera clipped in the wall drive")
	world.free()


# --- Hover and wheeled framed the same ---------------------------------------------------------

func _visual_bounds(node: Node) -> AABB:
	var out := AABB()
	var first := true
	for child in node.find_children("*", "VisualInstance3D", true, false):
		var vi := child as VisualInstance3D
		if not vi.is_visible_in_tree() or vi is Light3D or vi is GPUParticles3D or vi is Decal:
			continue
		var box := vi.global_transform * vi.get_aabb()
		if box.size.length() > 12.0 or box.size.length() < 0.01:
			continue
		out = box if first else out.merge(box)
		first = false
	return out


func _hover_framing() -> void:
	var track: Node3D = TrackLoader.load_track("grey")
	root.add_child(track)
	await physics_frame
	var shots := {}
	for id in ["blade", "skiff"]:
		var stats := Autopilot.car_stats(id)
		ok(not stats.is_empty(), "no stats for " + id)
		var car: RigidBody3D = CarScript.new()
		car.call("apply_stats", stats)
		car.set("input_enabled", false)
		track.add_child(car)
		var pose: Transform3D = track.call("spawn", 0)
		pose.origin.y = float(track.call("surface_height", pose.origin)) + float(car.call("ride_height")) + 0.02
		car.call("place", pose)
		for i in 90:
			await physics_frame
		var cam := _camera(car, track)
		cam.call("snap")
		cam.call("step", 1.0 / 60.0)
		var ground := float(track.call("surface_height", car.global_position))
		var box := _visual_bounds(car)
		var a := RigMath.project(cam.global_transform, cam.fov, ASPECT, box.get_center())
		var top := RigMath.project(cam.global_transform, cam.fov, ASPECT, box.get_center() + Vector3.UP * box.size.y * 0.5)
		var eye_h := cam.global_position.y - ground
		shots[id] = [a, top, eye_h, str(car.get("drive_type")), box, absf(top.y - a.y) / maxf(box.size.y, 0.01)]
		print("%s (%s): body middle on screen (%.3f, %.3f), eye %.2f m above the road, ride %.2f, body %s" % [
				id, car.get("drive_type"), a.x, a.y, eye_h, float(car.call("ride_height")), box.size])
		cam.free()
		car.free()
	ok(str(shots["skiff"][3]) == "hover", "skiff is not a hover car")
	var dy := absf((shots["blade"][0] as Vector3).y - (shots["skiff"][0] as Vector3).y)
	var scale_ratio := float(shots["skiff"][5]) / maxf(float(shots["blade"][5]), 0.0001)
	ok(dy < 0.06, "hover car framed %.3f of the screen away from the wheeled car" % dy)
	ok(absf(scale_ratio - 1.0) < 0.08, "hover car drawn at %.2f times the wheeled car's scale" % scale_ratio)
	track.free()


# --- A lap: framing, size, field of view, clipping ---------------------------------------------------

func _lap(track_id: String, hairpin: bool) -> void:
	var track: Node3D = TrackLoader.load_track(track_id)
	ok(track != null, "track %s did not load" % track_id)
	if track == null:
		return
	root.add_child(track)
	for i in 3:
		await physics_frame
	var space := track.get_world_3d().direct_space_state
	var car := _fake(track)
	car.car_id = "lapper"
	var cam := _camera(car, track)
	var length := float(track.get("length"))
	var dt := 1.0 / 60.0
	var s := 0.0
	var placed := _place_on_line(track, car, space, s, 0.0, 30.0)
	cam.call("snap")
	var worst_x := 0.0
	var worst_y_lo := 0.0
	var worst_y_hi := -1.0
	var least_w := 9.0
	var fov_lo := 999.0
	var fov_hi := 0.0
	var clipped := 0
	var outside := 0
	var frames := 0
	var hairpin_frames := 0
	var hairpin_clear := true
	var drift := 0.0
	var prev_tan: Vector3 = track.call("tangent_at", 0.0)
	var kicks := 0
	while s < length - 5.0:
		var v := float(track.call("speed_at", s)) * 0.95
		v = clampf(v, 12.0, 70.0)
		s += v * dt
		var tan: Vector3 = track.call("tangent_at", s)
		var turn := atan2(prev_tan.cross(tan).y, prev_tan.dot(tan)) / dt
		prev_tan = tan
		# Drift: the nose swings in when the line turns hard.
		var want_drift := clampf(turn * 0.45, -0.55, 0.55) if absf(turn) > 0.25 else 0.0
		drift = lerpf(want_drift, drift, exp(-4.0 * dt))
		placed = _place_on_line(track, car, space, s, drift, v)
		car.boosting = int(s / 400.0) % 3 == 1
		car.unleashed = int(s / 500.0) % 4 == 2
		if frames % 180 == 0:
			cam.call("boost_kick")
			kicks += 1
		if frames % 420 == 0:
			cam.call("unleash_kick")
		cam.call("step", dt)
		frames += 1
		var anchor := _anchor(car)
		var p := RigMath.project(cam.global_transform, cam.fov, ASPECT, anchor)
		var right := car.global_transform.basis.x.normalized()
		var p1 := RigMath.project(cam.global_transform, cam.fov, ASPECT, anchor + right * 0.95)
		var p2 := RigMath.project(cam.global_transform, cam.fov, ASPECT, anchor - right * 0.95)
		var width := absf(p1.x - p2.x) * 0.5
		least_w = minf(least_w, width)
		worst_x = maxf(worst_x, absf(p.x))
		worst_y_lo = minf(worst_y_lo, p.y)
		worst_y_hi = maxf(worst_y_hi, p.y)
		fov_lo = minf(fov_lo, cam.fov)
		fov_hi = maxf(fov_hi, cam.fov)
		if p.z <= 0.0 or absf(p.x) > FRAME_X or p.y < FRAME_Y[0] or p.y > FRAME_Y[1]:
			outside += 1
			if outside <= 3:
				print("%s: car outside the frame at s %.0f: (%.2f, %.2f) depth %.1f" % [track_id, s, p.x, p.y, p.z])
		var clear := _clear_of_world(cam, car, "%s s %.0f" % [track_id, s])
		if not clear:
			clipped += 1
		if hairpin and s > 2040.0 and s < 2260.0:
			hairpin_frames += 1
			hairpin_clear = hairpin_clear and clear and p.z > 0.0 and absf(p.x) < FRAME_X
	print("%s lap: %d frames, car x within ±%.2f, y %.2f to %.2f, least width %.2f of the screen, fov %.1f to %.1f, %d frames outside, %d clipped" % [
			track_id, frames, worst_x, worst_y_lo, worst_y_hi, least_w, fov_lo, fov_hi, outside, clipped])
	ok(placed, "%s: the scripted car found no road" % track_id)
	ok(outside == 0, "%s: car left the central frame in %d frames" % [track_id, outside])
	ok(clipped == 0, "%s: camera clipped in %d frames" % [track_id, clipped])
	ok(least_w >= MIN_WIDTH, "%s: car shrank to %.2f of the screen width" % [track_id, least_w])
	ok(fov_lo >= float(cam.get("fov_min")) - 0.001 and fov_hi <= float(cam.get("fov_max")) + 0.001, "%s: field of view %.1f to %.1f outside its limits" % [track_id, fov_lo, fov_hi])
	ok(fov_hi <= 74.0 and fov_lo >= 45.0, "%s: field of view outside 45 to 74" % track_id)
	ok(fov_hi > fov_lo + 8.0, "%s: field of view does not widen with speed and kicks" % track_id)
	if hairpin:
		ok(hairpin_frames > 60, "Saltline hairpin not driven")
		ok(hairpin_clear, "camera clipped or lost the car in the Saltline hairpin")
	cam.free()
	track.free()


## Puts the scripted car on the racing line at s on the road under it.
func _place_on_line(track: Node3D, car: FakeCar, space: PhysicsDirectSpaceState3D, s: float, drift: float, v: float) -> bool:
	var p: Vector3 = track.call("race_point_at", s)
	var tan: Vector3 = track.call("tangent_at", s)
	tan.y = 0.0
	tan = tan.normalized()
	var ray := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 6.0, p - Vector3.UP * 20.0, 1)
	var hit := space.intersect_ray(ray)
	var y := float(track.call("height_at", s))
	var found := not hit.is_empty()
	if found:
		y = float((hit["position"] as Vector3).y)
	var yaw := atan2(-tan.x, -tan.z)
	car.global_transform = Transform3D(Basis(Vector3.UP, yaw + drift), Vector3(p.x, y + car.ride, p.z))
	car.vel = tan * v
	car.speed = v
	car.forward_speed = v * cos(drift)
	car.slide_ratio = clampf(absf(drift) / 0.5, 0.0, 1.0)
	return found
