extends SceneTree
## Captures the Kiln District from fixed views into a folder, with a window:
##   godot --resolution 1280x720 --path <project> --script res://games/unleashed/tracks/kiln/capture.gd -- <dir> [high|low] [tag] [set] [light]
## Phones: add --rendering-method gl_compatibility and pass low.
## set: "stretch" (the Gantry Run to Furnace Lane, s 1150 to 1450: chase
## frames with a Blade in view, the kiln door open) or "lap" (round the lap).
## Writes <dir>/<tag>_<tier>_<view>.png and <dir>/<tag>_<tier>_sheet.png, and
## prints the road's brightness in each chase frame (mean sRGB luma of the
## asphalt just ahead of the car, 0..1).

const TrackLoader := preload("res://games/unleashed/track/track_loader.gd")
const CarScript := preload("res://games/unleashed/scripts/car.gd")
const Autopilot := preload("res://games/unleashed/tests/autopilot.gd")
## [name, car s, car lateral, chase (true: 6.5 m behind and 2.1 m up the car, else eye s, lat, up, look s, lat)]
const STRETCH := [
	["1_gantry_chase", 1180.0, 1.5, true],
	["2_cranes_chase", 1290.0, 2.0, true],
	["3_kiln_door_chase", 1375.0, 3.5, true],
	["4_door_corner_exit", 1430.0, -3.0, true],
	["5_hall_mouth", -1.0, 0.0, [1238.0, -3.0, 2.1, 1275.0, -9.0]],
	["6_kiln_door_open", -1.0, 0.0, "door"],
	["7_furnace_lane", 1470.0, 0.0, true],
	["8_over_the_corner", -1.0, 0.0, [1300.0, 40.0, 45.0, 1420.0, -40.0]],
]
## out of the corners where the Ashcombe stack stands ahead (the landmark)
const CORNERS := [
	["1_into_stack_corner", 200.0, 0.0, true],
	["2_out_of_slag_corner", 3090.0, 0.0, true],
	["3_out_of_dock_corner", 2160.0, 0.0, true],
	["4_into_slag_corner", 2930.0, 0.0, true],
]
const LAP := [
	["1_grid", 20.0, 3.4, true],
	["2_stack_corner", 250.0, 0.0, true],
	["3_saggar_alley", 560.0, 0.0, true],
	["4_gantry_run", 1080.0, 0.0, true],
	["5_kiln_door", 1375.0, 3.5, true],
	["6_loading_pit", 1650.0, 0.0, true],
	["7_crane_chicane", 1800.0, 0.0, true],
	["8_drying_sheds", 2180.0, 0.0, true],
	["9_gravel_yard", 2600.0, 0.0, true],
	["10_slag_corner", 2960.0, 0.0, true],
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0] if args.size() > 0 else "res://build-kiln"
	var tier: String = args[1] if args.size() > 1 else "high"
	var tag: String = args[2] if args.size() > 2 else "stage"
	var set_name: String = args[3] if args.size() > 3 else "stretch"
	var which: String = args[4] if args.size() > 4 else "dusk"
	DirAccess.make_dir_recursive_absolute(dir)
	var track: Node3D = TrackLoader.load_track("kiln", tier)
	root.add_child(track)
	var scene: Node = null
	for c in track.get_children():
		if c.has_method("open_kiln_door"):
			scene = c
	var lit := false
	if scene != null:
		var rig: Node3D = (scene.get_script() as Script).call("make_lighting", tier, which)
		if rig != null:
			root.add_child(rig)
			lit = true
		scene.call("set_light", which)
		scene.call("open_kiln_door", true)
	if not lit:
		_plain_light()
	var car: RigidBody3D = CarScript.new()
	car.call("apply_stats", Autopilot.car_stats("blade"))
	car.set("car_id", "blade")
	car.set("input_enabled", false)
	car.freeze = true
	root.add_child(car)
	var cam := Camera3D.new()
	cam.fov = 66.0
	cam.far = 2500.0
	root.add_child(cam)
	cam.current = true
	for _k in 10:
		await process_frame
	var shots: Array[Image] = []
	var views: Array = STRETCH if set_name == "stretch" else (CORNERS if set_name == "corners" else LAP)
	for v: Array in views:
		var chase: bool = v[3] is bool
		if v[3] is String and scene != null:
			var dd: Dictionary = (scene.get("place") as Dictionary).get("kiln_door", {})
			var dp := Vector3(dd["pos"][0], dd["pos"][1], dd["pos"][2])
			var dl := Vector3(dd["look"][0], dd["look"][1], dd["look"][2])
			var away := (dl - dp).normalized()
			away.y = 0.0
			var eye := dl + Vector3.UP * 2.4 - away.normalized() * 6.0
			car.visible = false
			cam.global_transform = Transform3D(Basis.looking_at(dp - eye, Vector3.UP), eye)
			for _k in 12:
				await process_frame
			await RenderingServer.frame_post_draw
			var im0 := root.get_texture().get_image()
			im0.save_png(dir.path_join("%s_%s_%s.png" % [tag, tier, v[0]]))
			shots.append(im0)
			continue
		if chase:
			var s := float(v[1])
			var p := _at(track, s, float(v[2]), 0.0)
			p.y = float(track.call("surface_height", p)) + float(car.call("ride_height"))
			var t: Vector3 = track.call("tangent_at", s)
			t.y = 0.0
			car.visible = true
			car.call("place", Transform3D(Basis.looking_at(t.normalized(), Vector3.UP), p))
			var eye := p - t.normalized() * 6.5 + Vector3.UP * 2.1
			var look := p + t.normalized() * 14.0 + Vector3.UP * 0.6
			cam.global_transform = Transform3D(Basis.looking_at(look - eye, Vector3.UP), eye)
		else:
			car.visible = false
			var e: Array = v[3]
			var eye := _at(track, float(e[0]), float(e[1]), float(e[2]))
			var look := _at(track, float(e[3]), float(e[4]), 1.0)
			cam.global_transform = Transform3D(Basis.looking_at(look - eye, Vector3.UP), eye)
		for _k in 12:
			await process_frame
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		img.save_png(dir.path_join("%s_%s_%s.png" % [tag, tier, v[0]]))
		if chase:
			print("capture: %s road luma %.3f" % [v[0], _road_luma(img)])
		shots.append(img)
	var w := 640
	var h := 360
	var cols := 2
	var rows := int(ceil(shots.size() / float(cols)))
	var sheet := Image.create(w * cols + 4, rows * (h + 4), false, Image.FORMAT_RGB8)
	sheet.fill(Color(1, 1, 1))
	for k in shots.size():
		var im := shots[k]
		im.convert(Image.FORMAT_RGB8)
		im.resize(w, h, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(im, Rect2i(0, 0, w, h), Vector2i((k % cols) * (w + 4), (k / cols) * (h + 4)))
	sheet.save_png(dir.path_join("%s_%s_sheet.png" % [tag, tier]))
	print("capture: %d views to %s" % [shots.size(), dir])
	quit()


## Mean luma of two patches of road left and right of the car, below the horizon.
func _road_luma(img: Image) -> float:
	var w := img.get_width()
	var h := img.get_height()
	var acc := 0.0
	var n := 0
	for rect: Rect2i in [Rect2i(int(w * 0.06), int(h * 0.80), int(w * 0.14), int(h * 0.12)),
			Rect2i(int(w * 0.80), int(h * 0.80), int(w * 0.14), int(h * 0.12))]:
		for y in range(rect.position.y, rect.end.y, 4):
			for x in range(rect.position.x, rect.end.x, 4):
				var c := img.get_pixel(x, y)
				acc += c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722
				n += 1
	return acc / maxf(n, 1)


func _plain_light() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var mat := ProceduralSkyMaterial.new()
	mat.sky_top_color = Color(0.22, 0.3, 0.48)
	mat.sky_horizon_color = Color(0.95, 0.62, 0.38)
	sky.sky_material = mat
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.environment = e
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-14.0, -120.0, 0.0)
	sun.light_color = Color(1.0, 0.72, 0.5)
	sun.shadow_enabled = true
	root.add_child(sun)


func _at(track: Node3D, s: float, lat: float, up: float) -> Vector3:
	var L: float = track.get("length")
	s = fposmod(s, L)
	var p: Vector3 = track.call("point_at", s)
	var t: Vector3 = track.call("tangent_at", s)
	var left := Vector3.UP.cross(t).normalized()
	return p + left * lat + Vector3.UP * up
