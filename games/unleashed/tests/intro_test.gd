extends SceneTree
## Headless pre race sequence test. Final line:  INTRO PASS <n> checks   or   INTRO FAIL <reason>
## Run: godot --headless --path <project> --script res://games/unleashed/tests/intro_test.gd
## On the grey track and on Saltline, with a full grid of the game's cars:
## the full sequence lasts 6 to 9 s and has three shots; every shot's path is
## clear of geometry and cars (checked here sample by sample, apart from the
## sequence's own check); nothing jumps within a shot; the last frame is the
## chase camera's first pose; a beat fires per shot and at the settle; input
## before 0.5 s does not skip and after it does; it works with no trackside
## cameras; the second time on a track plays the short version (about 3 s);
## split screen plays a 2 s establishing shot only.

const CameraScript := preload("res://games/unleashed/scripts/chase_camera.gd")
const Intro := preload("res://games/unleashed/camera/intro.gd")
const Shots := preload("res://games/unleashed/camera/shots.gd")
const RigMath := preload("res://games/unleashed/camera/rig_math.gd")
const TrackLoader := preload("res://games/unleashed/track/track_loader.gd")
const CarScript := preload("res://games/unleashed/scripts/car.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const Profile := preload("res://games/unleashed/progress/profile.gd")

const GRID := 8
const DT := 1.0 / 60.0

var checks := 0
var failed := ""
var beats: Array = []
var done := []


func _initialize() -> void:
	Profile.use_memory_only(true)
	_run.call_deferred()


func _run() -> void:
	for id in ["grey", "saltline"]:
		await _track(id)
	Events.reset()
	ok(checks >= 40, "only %d checks ran (a script failed to load?)" % checks)
	if failed.is_empty():
		print("INTRO PASS %d checks" % checks)
		quit(0)
	else:
		print("INTRO FAIL " + failed)
		quit(1)


func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond and failed.is_empty():
		failed = what
		push_error(what)


func _track(id: String) -> void:
	var track: Node3D = TrackLoader.load_track(id)
	root.add_child(track)
	await physics_frame
	var cars: Array = []
	for i in GRID:
		var car: RigidBody3D = CarScript.new()
		car.set("input_enabled", false)
		car.set("car_id", "p1" if i == GRID - 1 else "c%d" % i)
		track.add_child(car)
		var pose: Transform3D = track.call("spawn", i)
		pose.origin.y += float(car.call("ride_height"))
		car.call("place", pose)
		car.freeze = true
		cars.append(car)
	var player: RigidBody3D = cars[GRID - 1]
	var cam: Camera3D = CameraScript.new()
	cam.set("manual", true)
	cam.set("aspect_override", 16.0 / 9.0)
	track.add_child(cam)
	cam.set("target", player)
	cam.call("snap")
	for i in 3:
		await physics_frame
	var space := track.get_world_3d().direct_space_state
	# The world check itself: under the road, inside a car, and clear air.
	var road := _road_point(track, space, 40.0)
	ok(not Shots.point_blocked(space, road - Vector3.UP * 3.0).is_empty(), "%s: a point 3 m under the road passed the check" % id)
	ok(not Shots.point_blocked(space, (cars[0] as Node3D).global_position).is_empty(), "%s: a point inside a car passed the check" % id)
	ok(Shots.point_blocked(space, road + Vector3.UP * 4.0).is_empty(), "%s: clear air 4 m over the road failed the check: %s" % [id, Shots.point_blocked(space, road + Vector3.UP * 4.0)])

	# Full sequence.
	Intro.reset_session()
	var intro := _start(track, cars, player, cam, id, {})
	ok(not bool(intro.get("short")), "%s: first time played the short version" % id)
	var shots: Array = intro.get("shots")
	ok(shots.size() == 3, "%s: full sequence has %d shots, not 3" % [id, shots.size()])
	var total := float(intro.call("total"))
	ok(total >= 6.0 and total <= 9.0, "%s: full sequence lasts %.1f s (6 to 9)" % [id, total])
	var kinds: Array = []
	for s: Dictionary in shots:
		kinds.append("%s:%s%s" % [s["name"], s["kind"], "" if bool(s["ok"]) else " (" + str(s["why"]) + ")"])
		ok(bool(s["ok"]), "%s: shot %s failed its own world check: %s" % [id, s["name"], s.get("why", "")])
		_check_path(id, s, space)
	print("%s: %.1f s, shots %s" % [id, total, ", ".join(kinds)])
	var start: Dictionary = {"transform": Transform3D(), "fov": 0.0}
	var last := _run_to_end(id, intro, cam)
	start = cam.call("start_pose")
	ok(done.size() == 1 and done[0] == false, "%s: finished did not fire once, unskipped" % id)
	ok(beats.count("shot") == 3 and beats.back() == "settle", "%s: beats %s" % [id, beats])
	var final_held: Transform3D = last[0]
	var settle_gap := final_held.origin.distance_to((start["transform"] as Transform3D).origin)
	var settle_ang := rad_to_deg(final_held.basis.get_rotation_quaternion().angle_to((start["transform"] as Transform3D).basis.get_rotation_quaternion()))
	ok(settle_gap < 0.001 and settle_ang < 0.05, "%s: last frame %.4f m, %.3f deg from the chase camera's first pose" % [id, settle_gap, settle_ang])
	ok(absf(float(last[1]) - float(start["fov"])) < 0.01, "%s: last frame's field of view %.2f, chase starts at %.2f" % [id, last[1], start["fov"]])
	cam.call("step", DT)
	var first_chase := cam.global_transform
	ok(first_chase.origin.distance_to(final_held.origin) < 0.001
			and rad_to_deg(first_chase.basis.get_rotation_quaternion().angle_to(final_held.basis.get_rotation_quaternion())) < 0.05,
			"%s: the chase camera popped after the settle" % id)
	ok(str(cam.get("scene")) == "", "%s: the camera is still held after the sequence" % id)

	# Second time this session: the short version.
	intro = _start(track, cars, player, cam, id, {})
	ok(bool(intro.get("short")), "%s: second time did not play the short version" % id)
	total = float(intro.call("total"))
	ok(total >= 2.5 and total <= 3.5, "%s: short version lasts %.1f s (about 3)" % [id, total])
	ok((intro.get("shots") as Array).size() == 1 and str((intro.get("shots") as Array)[0]["name"]) == "settle", "%s: short version is not the settle shot" % id)
	for s: Dictionary in intro.get("shots"):
		_check_path(id + " short", s, space)
	last = _run_to_end(id + " short", intro, cam)
	start = cam.call("start_pose")
	ok((last[0] as Transform3D).origin.distance_to((start["transform"] as Transform3D).origin) < 0.001, "%s: short version does not settle on the chase pose" % id)

	# Skip: not before 0.5 s, then any input.
	Intro.reset_session()
	intro = _start(track, cars, player, cam, id, {})
	_advance(intro, 0.3)
	ok(intro.call("skip") == false and bool(intro.get("playing")), "%s: skipped before 0.5 s" % id)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_SPACE
	key.pressed = true
	root.push_input(key)
	ok(bool(intro.get("playing")), "%s: a key at 0.3 s skipped it" % id)
	_advance(intro, 0.35)
	root.push_input(key)
	ok(not bool(intro.get("playing")) and done.size() == 1 and done[0] == true, "%s: a key after 0.5 s did not skip" % id)
	start = cam.call("start_pose")
	ok(cam.global_transform.origin.distance_to((start["transform"] as Transform3D).origin) < 0.001, "%s: after a skip the camera is not at the chase pose" % id)
	await process_frame

	# No trackside cameras.
	Intro.reset_session()
	intro = _start(track, cars, player, cam, id, {"cams": []})
	shots = intro.get("shots")
	ok(shots.size() == 3 and str(shots[0]["kind"]) != "trackside", "%s: with no trackside cameras the establishing shot is %s" % [id, shots[0]["kind"]])
	for s: Dictionary in shots:
		ok(bool(s["ok"]), "%s: with no trackside cameras shot %s failed: %s" % [id, s["name"], s.get("why", "")])
		_check_path(id + " no cams", s, space)
	print("%s with no trackside cameras: establishing shot %s" % [id, shots[0]["kind"]])
	_run_to_end(id + " no cams", intro, cam)

	# Split screen: a quick establishing shot, then every view's chase camera.
	var cam2: Camera3D = CameraScript.new()
	cam2.set("manual", true)
	cam2.set("aspect_override", 8.0 / 9.0)
	track.add_child(cam2)
	cam2.set("target", cars[GRID - 2])
	cam2.call("snap")
	Intro.reset_session()
	intro = _start(track, cars, player, cam, id, {"cameras": [cam, cam2]})
	total = float(intro.call("total"))
	ok(bool(intro.get("split")) and total <= 2.2 and total >= 1.5, "%s: split screen sequence lasts %.1f s" % [id, total])
	_run_to_end(id + " split", intro, cam)
	ok(str(cam2.get("scene")) == "" and str(cam.get("scene")) == "", "%s: split views still held" % id)
	await process_frame
	track.free()


func _start(track: Node3D, cars: Array, player: Node3D, cam: Camera3D, id: String, extra: Dictionary) -> Node:
	beats = []
	done.clear()
	var opts := {"camera": cam, "manual": true, "track_id": id}
	opts.merge(extra, true)
	var intro: Node = Intro.play(track, cars, player, opts)
	intro.connect("beat", func(kind: String, _i: int) -> void: beats.append(kind))
	intro.connect("finished", func(was_skipped: bool) -> void: done.append(was_skipped))
	# Two frames for the world check before time starts.
	intro.call("advance", DT)
	intro.call("advance", DT)
	return intro


func _advance(intro: Node, seconds: float) -> void:
	var n := int(round(seconds / DT))
	for i in n:
		if not bool(intro.get("playing")):
			return
		intro.call("advance", DT)


## Plays to the end; returns [last held transform, its fov]. Checks no jump inside a shot.
func _run_to_end(label: String, intro: Node, cam: Camera3D) -> Array:
	var prev := cam.global_transform
	var prev_index := -1
	var worst := 0.0
	var last := [cam.global_transform, cam.fov]
	var guard := 0
	var shot_index := [0]
	intro.connect("shot_changed", func(i: int, _n: String) -> void: shot_index[0] = i)
	while bool(intro.get("playing")) and guard < 60 * 20:
		guard += 1
		intro.call("advance", DT)
		if not bool(intro.get("playing")):
			break
		var xf := cam.global_transform
		if shot_index[0] == prev_index:
			worst = maxf(worst, xf.origin.distance_to(prev.origin))
		prev_index = shot_index[0]
		prev = xf
		last = [xf, cam.fov]
	ok(guard < 60 * 20, "%s: the sequence never ended" % label)
	ok(worst < 1.2, "%s: the camera jumped %.2f m in one frame inside a shot" % [label, worst])
	return last


## Every 1/80 of each shot's path, independently of the sequence's own check.
func _check_path(label: String, shot: Dictionary, space: PhysicsDirectSpaceState3D) -> void:
	var bad := ""
	for i in 81:
		var u := i / 80.0
		var p: Vector3 = (Shots.pose_at(shot, u, u * float(shot["dur"]))["transform"] as Transform3D).origin
		var why := Shots.point_blocked(space, p)
		if bool(shot["settle"]) and u > 0.97:
			# The chase camera's own pose: clear of geometry by its swept sphere (smaller probe).
			var sphere := SphereShape3D.new()
			sphere.radius = 0.2
			var q := PhysicsShapeQueryParameters3D.new()
			q.shape = sphere
			q.collision_mask = 1 | 2
			why = Shots.point_blocked(space, p, q)
		if not why.is_empty():
			bad = "%s at %.2f %s" % [why, u, p]
			break
	ok(bad.is_empty(), "%s: shot %s (%s) path: %s" % [label, shot["name"], shot["kind"], bad])


func _road_point(track: Node3D, space: PhysicsDirectSpaceState3D, s: float) -> Vector3:
	var p: Vector3 = track.call("point_at", s)
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 30.0, p - Vector3.UP * 30.0, 1))
	return hit["position"] if not hit.is_empty() else p
