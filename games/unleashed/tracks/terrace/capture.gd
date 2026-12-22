extends SceneTree
## Captures Terrace Pass from fixed chase views into a folder, with a window:
##   godot --resolution 1280x720 --path <project> --script res://games/unleashed/tracks/terrace/capture.gd -- <dir> [high|low] [tag] [set] [light] [plan.png]
## Phones: add --rendering-method gl_compatibility and pass low. Writes
## <dir>/<tag>_<tier>_<view>.png and <dir>/<tag>_<tier>_sheet.png (the plan
## and height profile on top when given, then the views two by two), and
## prints the road's brightness in each chase frame.

const TrackLoader := preload("res://games/unleashed/track/track_loader.gd")
const CarScript := preload("res://games/unleashed/scripts/car.gd")
const Autopilot := preload("res://games/unleashed/tests/autopilot.gd")
## [name, car s, car lateral, true: chase view (6.5 m behind and 2.1 m up the car)]
const LAP := [
	["1_valley_grid", 30.0, 3.4, true],
	["2_mill_climb", 420.0, 0.0, true],
	["3_first_terrace", 640.0, 0.0, true],
	["4_into_hairpin_h2", 1060.0, 0.0, true],
	["5_high_terrace_crest", 1880.0, 0.0, true],
	["6_col_sweep", 2020.0, -1.0, true],
	["7_gallery", 2290.0, 0.0, true],
	["8_riverside", 2700.0, 0.0, true],
]
const STRETCH := LAP
const CORNERS := LAP


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0] if args.size() > 0 else "res://build-terrace"
	var tier: String = args[1] if args.size() > 1 else "high"
	var tag: String = args[2] if args.size() > 2 else "stage"
	var set_name: String = args[3] if args.size() > 3 else "stretch"
	var which: String = args[4] if args.size() > 4 else "dusk"
	DirAccess.make_dir_recursive_absolute(dir)
	var track: Node3D = TrackLoader.load_track("terrace", tier)
	root.add_child(track)
	var scene: Node = null
	for c in track.get_children():
		if c.has_method("make_lighting"):
			scene = c
	var lit := false
	if scene != null:
		var rig: Node3D = (scene.get_script() as Script).call("make_lighting", tier, which)
		if rig != null:
			root.add_child(rig)
			lit = true
		scene.call("set_light", which)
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
	# debugging: TERRACE_HIDE="props,rocks" hides the meshes whose names hold those words
	var hide := OS.get_environment("TERRACE_HIDE")
	if hide != "":
		for w: String in hide.split(","):
			for n: Node in root.find_children("*" + w + "*", "GeometryInstance3D", true, false):
				(n as GeometryInstance3D).visible = false
	var shots: Array[Image] = []
	var views: Array = STRETCH if set_name == "stretch" else (CORNERS if set_name == "corners" else LAP)
	if set_name == "drive":
		# a short drive past a wood: a chase frame every 2 m over 60 m (the
		# spruces' near level swaps in at 60 m)
		views = []
		var s0 := float(args[6]) if args.size() > 6 else 40.0
		for k in 31:
			views.append(["drive_%02d" % k, s0 + k * 2.0, 0.0, true])
	if set_name == "cuts":
		# chase views along the hidden shortcuts' own centre lines
		views = []
		var tj: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://games/unleashed/tracks/terrace/track.json"))
		for sc: Dictionary in tj.get("shortcuts", []):
			var cl: Array = sc["centre"]
			for f: float in [0.08, 0.3, 0.5, 0.7, 0.92]:
				var k := int(f * (cl.size() - 1))
				var a: Array = cl[k]
				var b: Array = cl[mini(k + 3, cl.size() - 1)]
				views.append(["cut_%s_%02d" % [sc["id"], int(f * 100)], Vector3(a[0], a[1], a[2]), Vector3(b[0], b[1], b[2]), "cut"])
			# from above, the middle of the cut
			var m: Array = cl[int(cl.size() * 0.55)]
			views.append(["cut_%s_top" % sc["id"], Vector3(m[0], m[1], m[2]), Vector3.ZERO, "top"])
	for v: Array in views:
		var chase: bool = v[3] is bool
		if v[3] is String and v[3] == "top":
			chase = false
			car.visible = false
			var c0: Vector3 = v[1]
			var eye := c0 + Vector3(0.0, 110.0, 40.0)
			cam.global_transform = Transform3D(Basis.looking_at(c0 - eye, Vector3.UP), eye)
		elif v[3] is String:
			chase = true
			var p: Vector3 = v[1]
			var t: Vector3 = (v[2] as Vector3) - p
			t.y = 0.0
			p.y += float(car.call("ride_height"))
			car.visible = true
			car.call("place", Transform3D(Basis.looking_at(t.normalized(), Vector3.UP), p))
			var eye := p - t.normalized() * 6.5 + Vector3.UP * 2.1
			var look := p + t.normalized() * 14.0 + Vector3.UP * 0.6
			cam.global_transform = Transform3D(Basis.looking_at(look - eye, Vector3.UP), eye)
		elif chase:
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
		elif not (v[3] is String):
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
	var plan: Image = null
	var top := 0
	if args.size() > 5 and FileAccess.file_exists(args[5]):
		plan = Image.load_from_file(args[5])
		plan.convert(Image.FORMAT_RGB8)
		plan.resize(w * cols + 4, int(plan.get_height() * float(w * cols + 4) / plan.get_width()), Image.INTERPOLATE_LANCZOS)
		top = plan.get_height() + 4
	var sheet := Image.create(w * cols + 4, top + rows * (h + 4), false, Image.FORMAT_RGB8)
	sheet.fill(Color(1, 1, 1))
	if plan != null:
		sheet.blit_rect(plan, Rect2i(Vector2i.ZERO, plan.get_size()), Vector2i.ZERO)
	for k in shots.size():
		var im := shots[k]
		im.convert(Image.FORMAT_RGB8)
		im.resize(w, h, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(im, Rect2i(0, 0, w, h), Vector2i((k % cols) * (w + 4), top + (k / cols) * (h + 4)))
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
