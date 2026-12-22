extends SceneTree
## Terrace Pass as the player sees it: a real race started through
## Race.start(config) (the player in Blade on the test autopilot, three
## rivals on the racing line), the race's own chase camera, HUD and light.
## At eight places round the first lap it saves the frame, then writes one
## sheet: the plan and height profile (a PNG from plot_layout.py) on top,
## the eight frames two by two below. Needs a window:
##   godot --path <U> --resolution 1280x720 --script res://games/unleashed/tracks/terrace/race_capture.gd -- --tier high --out <dir> [--plan <png>] [--tag <name>] [--light morning_mist|late_afternoon]
## Phones: add --rendering-method gl_compatibility and pass --tier low.

const Race := preload("res://games/unleashed/race/race.gd")
const Autopilot := preload("res://games/unleashed/tests/autopilot.gd")
## where to take each frame: [name, metres of the player's progress]
const AT := [["1_valley_grid", 40.0], ["2_mill_esses", 420.0], ["3_first_terrace", 790.0],
		["4_into_hairpin_2", 1110.0], ["5_high_terrace", 1560.0], ["6_col_crest", 1900.0],
		["7_ridge_gallery", 2260.0], ["8_riverside_crest", 3120.0]]
## the ninth frame: from the High Terrace, a camera at the car looking out and down over the valley
const LOOKOUT_AT := 1640.0

var tier := "high"
var out := ""
var plan := ""
var tag := "race"
var light := ""
var race_node: Node
var pilot: RefCounted
var clock := 0.0
var travelled := 0.0
var _last_pos := Vector3.INF
var taken := 0
var shots: Array[Image] = []
var _look_state := 0
var _look_vp: SubViewport
var _look_wait := 0
var _lookout: Image


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		match args[i]:
			"--tier": tier = args[i + 1]
			"--out": out = args[i + 1]
			"--plan": plan = args[i + 1]
			"--tag": tag = args[i + 1]
			"--light": light = args[i + 1]
	DirAccess.make_dir_recursive_absolute(out)
	var slots: Array = [{"id": "p1", "kind": "human", "device": "any", "car": "blade", "name": "You"},
			{"id": "rail_1", "kind": "rail", "car": "bruiser", "name": "Bruiser"},
			{"id": "rail_2", "kind": "rail", "car": "pip", "name": "Pip"},
			{"id": "rail_3", "kind": "rail", "car": "skiff", "name": "Skiff"}]
	var config := {"track": "terrace", "slots": slots, "laps": 2, "difficulty": "pro", "seed": 3, "tier": tier}
	if not light.is_empty():
		config["light"] = light
	print("RACECAPTURE renderer %s, tier %s, light %s" % [RenderingServer.get_current_rendering_method(), tier, light])
	race_node = Race.start(config)
	root.add_child(race_node)


func _physics_process(delta: float) -> bool:
	var player: Node3D = race_node.get("car") if race_node != null else null
	if pilot == null and player != null and race_node.get("track") != null:
		pilot = Autopilot.new(race_node.get("track"), player)
	if pilot == null:
		return false
	var m: Node = race_node.get("manager")
	if m != null and str(m.get("state")) == "Racing":
		pilot.call("drive_track", delta)
		clock += delta
		if _last_pos != Vector3.INF:
			travelled += player.global_position.distance_to(_last_pos)
		_last_pos = player.global_position
	return false


func _process(_delta: float) -> bool:
	if pilot == null:
		return false
	if taken < AT.size() and travelled >= float(AT[taken][1]):
		var img := root.get_viewport().get_texture().get_image()
		img.save_png(out.path_join("%s_%s_%s.png" % [tag, tier, AT[taken][0]]))
		shots.append(img)
		print("RACECAPTURE %s %s at %.0f m" % [tier, AT[taken][0], travelled])
		taken += 1
	if _look_state == 0 and travelled >= LOOKOUT_AT:
		# a second view of the same world: the race's camera keeps the screen
		var player: Node3D = race_node.get("car")
		_look_vp = SubViewport.new()
		_look_vp.size = root.get_viewport().get_visible_rect().size
		_look_vp.world_3d = root.get_viewport().world_3d
		_look_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(_look_vp)
		var cam := Camera3D.new()
		cam.fov = 70.0
		cam.far = 4000.0
		_look_vp.add_child(cam)
		var fwd := -player.global_transform.basis.z
		fwd.y = 0.0
		fwd = fwd.normalized()
		var right := fwd.cross(Vector3.UP).normalized()
		var eye := player.global_position + Vector3.UP * 4.5 + fwd * 9.0
		var look := eye + (right * 0.85 + fwd * 0.5).normalized() * 100.0 + Vector3.DOWN * 22.0
		cam.global_transform = Transform3D(Basis.looking_at(look - eye, Vector3.UP), eye)
		cam.current = true
		# the place's environment, so the view has the same light
		var we := root.find_children("*", "WorldEnvironment", true, false)
		if not we.is_empty():
			cam.environment = (we[0] as WorldEnvironment).environment
		_look_state = 1
		_look_wait = 6
	elif _look_state == 1:
		_look_wait -= 1
		if _look_wait <= 0:
			var img := _look_vp.get_texture().get_image()
			img.save_png(out.path_join("%s_%s_9_lookout.png" % [tag, tier]))
			print("RACECAPTURE %s 9_lookout at %.0f m" % [tier, travelled])
			_lookout = img
			_look_vp.queue_free()
			_look_state = 2
	if taken >= AT.size() or clock > 260.0:
		_sheet()
		quit(0)
		return true
	return false


func _sheet() -> void:
	var w := 640
	var h := 360
	var top := 0
	var p: Image = null
	if plan != "" and FileAccess.file_exists(plan):
		p = Image.load_from_file(plan)
		p.convert(Image.FORMAT_RGB8)
		p.resize(w * 2 + 4, int(p.get_height() * float(w * 2 + 4) / p.get_width()), Image.INTERPOLATE_LANCZOS)
		top = p.get_height() + 4
	if _lookout != null:
		shots.append(_lookout)
	var rows := int(ceil(shots.size() / 2.0))
	var sheet := Image.create(w * 2 + 4, top + rows * (h + 4), false, Image.FORMAT_RGB8)
	sheet.fill(Color(1, 1, 1))
	if p != null:
		sheet.blit_rect(p, Rect2i(Vector2i.ZERO, p.get_size()), Vector2i.ZERO)
	for k in shots.size():
		var im := shots[k]
		im.convert(Image.FORMAT_RGB8)
		im.resize(w, h, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(im, Rect2i(0, 0, w, h), Vector2i((k % 2) * (w + 4), top + (k / 2) * (h + 4)))
	sheet.save_png(out.path_join("%s_%s_sheet.png" % [tag, tier]))
	print("RACECAPTURE sheet %d frames" % shots.size())
