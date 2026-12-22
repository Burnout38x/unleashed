extends SceneTree
## Captures of the camera in a real race, to look at (not a test). Needs a
## window (not --headless):
##   godot --path <project> --resolution 1280x720 --script res://games/unleashed/camera/camera_capture.gd -- --out <dir> [--what intro|chase|split|all] [--track saltline]
## intro: every sixth frame of the whole pre race sequence (contact sheets of
##        24 frames, intro_sheet_N.png) and each shot's first frame at full size.
## chase: the chase camera at rest, at top speed, mid drift, on boost, in the
##        hairpin and over the crest (chase_<name>.png), driven by the test autopilot.
## split: two humans in split screen after their 2 s establishing shot (split.png).
## The race is held at the grid while the sequence plays, as the race will
## hold it (see the integration notes in camera/intro.gd's report).

const Race := preload("res://games/unleashed/race/race.gd")
const Intro := preload("res://games/unleashed/camera/intro.gd")
const Autopilot := preload("res://games/unleashed/tests/autopilot.gd")
const Events := preload("res://games/unleashed/core/events.gd")

const THUMB := Vector2i(320, 180)
const COLS := 6
const ROWS := 4

var out_dir := ""
var what := "all"
var track_id := "saltline"
var race: Node


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for k in args.size():
		match args[k]:
			"--out":
				out_dir = args[k + 1]
			"--what":
				what = args[k + 1]
			"--track":
				track_id = args[k + 1]
	if out_dir.is_empty():
		out_dir = ProjectSettings.globalize_path("res://").path_join("build-camera")
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _run() -> void:
	if what in ["intro", "chase", "all"]:
		await _single()
	if what in ["split", "all"]:
		await _split()
	print("camera_capture: done, files in ", out_dir)
	quit(0)


func _make_race(config: Dictionary) -> void:
	race = Race.start(config)
	root.add_child(race)
	for i in 4:
		await process_frame
	var manager: Node = race.get("manager")
	manager.set_physics_process(false)


func _cars() -> Array:
	var out: Array = []
	for rc: Object in race.get("race_cars"):
		out.append(rc.get("node"))
	return out


func _single() -> void:
	await _make_race({"mode": "circuit", "laps": 3, "track": track_id, "grid": 8, "opponents": "rail", "difficulty": "pro"})
	var cam: Camera3D = race.get("camera")
	var car: Node3D = race.get("car")
	var hud: CanvasItem = null
	var hud_layer: Variant = race.get("hud")
	if hud_layer is CanvasLayer:
		(hud_layer as CanvasLayer).visible = false
	var touch: Variant = race.get("touch")
	if touch is CanvasLayer:
		(touch as CanvasLayer).visible = false
	var intro: Node = Intro.play(race.get("track"), _cars(), car, {"camera": cam, "manual": true, "track_id": track_id})
	var thumbs: Array = []
	var frame := 0
	var shot_firsts := {}
	var plan_printed := false
	while is_instance_valid(intro) and bool(intro.get("playing")):
		intro.call("advance", 1.0 / 60.0)
		await process_frame
		if not is_instance_valid(intro):
			break
		if not plan_printed and bool(intro.get("_built")):
			plan_printed = true
			var kinds: Array = []
			for s: Dictionary in intro.get("shots"):
				kinds.append("%s (%s, %.1f s)" % [s["name"], s["kind"], s["dur"]])
			print("intro: ", ", ".join(kinds))
		if what == "chase":
			continue
		var idx := int(intro.get("_index"))
		var need_full := idx >= 0 and not shot_firsts.has(idx)
		if frame % 6 == 0 or need_full:
			await RenderingServer.frame_post_draw
			var img := root.get_texture().get_image()
			if need_full:
				shot_firsts[idx] = true
				img.save_png(out_dir.path_join("intro_shot%d_start.png" % idx))
			if frame % 6 == 0:
				img.resize(THUMB.x, THUMB.y, Image.INTERPOLATE_BILINEAR)
				thumbs.append(img)
		frame += 1
	await process_frame
	await _save("chase_rest.png")
	if what != "chase":
		_sheets(thumbs, "intro_sheet")
	if what == "intro":
		race.queue_free()
		await process_frame
		return
	if hud_layer is CanvasLayer:
		(hud_layer as CanvasLayer).visible = true
	var manager: Node = race.get("manager")
	manager.set_physics_process(true)
	var t := 0.0
	while str(manager.get("state")) != "Racing" and t < 8.0:
		await physics_frame
		t += 1.0 / 60.0
	manager.set_physics_process(false)
	car.set("input_enabled", false)
	var track: Node3D = race.get("track")
	var pilot = Autopilot.new(track, car, true)
	pilot.allow_boost = false
	await _drive_to(pilot, car, cam, track, 300.0, 560.0, "chase_top_speed.png", {})
	await _drive_to(pilot, car, cam, track, 540.0, 760.0, "chase_boost.png", {"boost_at": 660.0})
	await _drive_to(pilot, car, cam, track, 1640.0, 1752.0, "chase_crest.png", {})
	await _drive_to(pilot, car, cam, track, 2080.0, 2196.0, "chase_hairpin.png", {})
	await _drive_to(pilot, car, cam, track, 2080.0, 2190.0, "chase_drift.png", {"drift_at": 2168.0})
	race.queue_free()
	await process_frame


## Puts the car at s0 at the line's speed, drives to s1 and saves a frame there.
func _drive_to(pilot: RefCounted, car: Node3D, cam: Camera3D, track: Node3D, s0: float, s1: float, file: String, opts: Dictionary) -> void:
	var tan: Vector3 = track.call("tangent_at", s0)
	var flat := Vector3(tan.x, 0.0, tan.z).normalized()
	var p: Vector3 = track.call("race_point_at", s0)
	var space := track.get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 20.0, p - Vector3.UP * 20.0, 1))
	if not hit.is_empty():
		p.y = float((hit["position"] as Vector3).y)
	p.y += float(car.call("ride_height")) + 0.05
	car.call("place", Transform3D(Basis.looking_at(flat, Vector3.UP), p))
	var v := float(track.call("speed_at", s0)) * 0.9
	(car as RigidBody3D).linear_velocity = flat * v
	pilot.set("_hint", s0)
	cam.call("snap")
	var steps := 0
	var s := s0
	var boosted := false
	var drift_t := -1.0
	while steps < 60 * 20:
		pilot.call("drive_track", 1.0 / 60.0)
		if opts.has("drift_at") and s >= float(opts["drift_at"]):
			if drift_t < 0.0:
				drift_t = 0.0
			drift_t += 1.0 / 60.0
			pilot.call("set_input", "handbrake", 1.0 if drift_t < 0.35 else 0.0)
			pilot.call("set_input", "throttle", 1.0)
			pilot.call("set_input", "brake", 0.0)
		if opts.has("boost_at") and not boosted and s >= float(opts["boost_at"]):
			boosted = true
			Events.bus().boost.emit(str(car.get("car_id")), true)
		await physics_frame
		steps += 1
		s = float(track.call("nearest_s", car.global_position, s))
		if boosted:
			drift_t = drift_t + 1.0 / 60.0 if drift_t > 0.0 else 1.0 / 60.0
			if drift_t > 0.3:
				break
		if (s >= s1 and not opts.has("boost_at")) or (drift_t > 0.55 and opts.has("drift_at")):
			break
	await process_frame
	await _save(file)
	print("%s: s %.0f, %.0f km/h, fov %.1f, slide %.2f" % [file, s, float(car.get("speed")) * 3.6, cam.fov, float(car.get("slide_ratio"))])
	if opts.has("boost_at"):
		Events.bus().boost.emit(str(car.get("car_id")), false)


func _split() -> void:
	await _make_race({"mode": "circuit", "laps": 3, "track": track_id, "opponents": "rail", "difficulty": "pro",
		"slots": [
			{"id": "vex", "kind": "rail"}, {"id": "sable", "kind": "rail"}, {"id": "kite", "kind": "rail"},
			{"id": "marrow", "kind": "rail"},
			{"id": "p1", "kind": "human", "device": "keys_left", "car": "blade", "name": "P1"},
			{"id": "p2", "kind": "human", "device": "pad:0", "car": "skiff", "name": "P2"},
		]})
	var cams: Array = []
	for v: Dictionary in race.get("views"):
		cams.append(v["camera"])
	var me: Object = (race.get("views") as Array)[0]["car"]
	var intro: Node = Intro.play(race.get("track"), _cars(), me.get("node"), {"cameras": cams, "manual": true,
			"track_id": track_id, "parent": race})
	var n := 0
	while is_instance_valid(intro) and bool(intro.get("playing")):
		intro.call("advance", 1.0 / 60.0)
		await process_frame
		n += 1
		if n == 60:
			await _save("split_establish.png")
	await process_frame
	await _save("split_settled.png")
	var manager: Node = race.get("manager")
	manager.set_physics_process(true)
	var pilots: Array = []
	var track: Node3D = race.get("track")
	for v: Dictionary in race.get("views"):
		var node: Node3D = (v["car"] as Object).get("node")
		node.set("input_enabled", false)
		pilots.append(Autopilot.new(track, node, true))
	var t := 0.0
	while t < 9.0:
		if str(manager.get("state")) in ["Racing", "Finishing"]:
			for p: RefCounted in pilots:
				p.call("drive_track", 1.0 / 60.0)
		await physics_frame
		t += 1.0 / 60.0
	await _save("split.png")
	race.queue_free()
	await process_frame


func _save(file: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(out_dir.path_join(file))


func _sheets(thumbs: Array, base: String) -> void:
	var per := COLS * ROWS
	var sheet_i := 0
	for start in range(0, thumbs.size(), per):
		var sheet := Image.create(COLS * THUMB.x, ROWS * THUMB.y, false, Image.FORMAT_RGB8)
		sheet.fill(Color(0.05, 0.05, 0.05))
		for k in mini(per, thumbs.size() - start):
			var img: Image = thumbs[start + k]
			img.convert(Image.FORMAT_RGB8)
			sheet.blit_rect(img, Rect2i(Vector2i.ZERO, THUMB), Vector2i((k % COLS) * THUMB.x, (k / COLS) * THUMB.y))
		sheet.save_png(out_dir.path_join("%s_%d.png" % [base, sheet_i]))
		sheet_i += 1
