extends Node3D
## Lowtide Quarter preview: loads the place for a graphics tier with its
## light and flies a camera round the lap at driver's eye height, so the
## place can be viewed and measured before the race code is ready.
##
## Keys: Space pause, Up / Down faster or slower, C next trackside camera
## (F back to the fly round), L switch the light (night, blue hour), H hide
## the overlay.
##
## Command line (after --): --tier low|medium|high|ultra, --light night|blue_hour,
## --shots <dir> (saves every named view below as <tier>_<name>.png and
## quits), --only <name,name> (with --shots), --measure (prints draw calls,
## triangles and frame time at every named view, then quits).
## Run the phone tiers on the phone renderer: --rendering-method gl_compatibility

const TRACK_DIR := "res://games/unleashed/tracks/lowtide/"
const RenderProfile := preload("res://games/unleashed/render/render_profile.gd")
const Lighting := preload("res://games/unleashed/tracks/lowtide/lighting/lowtide_lighting.gd")

## Named views on the lap: [name, s, lateral, eye height, look ahead m, look lateral, look up, fov]
const VIEWS := [
	["grid", -60.0, -3.0, 1.2, 80.0, 0.0, 0.0, 70.0],
	["b01_foundry_row", 200.0, 2.0, 1.2, 60.0, 0.0, 1.5, 70.0],
	["b02_cooper_lane", 380.0, 0.0, 1.2, 50.0, 0.0, 1.0, 70.0],
	["b03_market_row", 650.0, -1.0, 1.2, 60.0, 0.0, 1.0, 70.0],
	["b04_glass_chicane", 790.0, 0.0, 1.2, 50.0, 0.0, 3.0, 70.0],
	["b05_lock_bridge", 985.0, 0.0, 1.2, 50.0, 0.0, 1.0, 70.0],
	["b06_meridian", 1130.0, 0.0, 1.2, 80.0, 0.0, 1.0, 70.0],
	["b07_pier_hairpin", 1360.0, 0.0, 1.2, 40.0, 0.0, 1.0, 70.0],
	["b08_waterfront", 1450.0, 2.0, 1.2, 90.0, 0.0, 1.0, 70.0],
	["b09_quay_deck", 2150.0, 0.0, 1.2, 60.0, 0.0, 1.0, 70.0],
	["viaduct_view", 2262.0, 2.0, 1.4, 40.0, 30.0, 0.0, 75.0],
	["b10_park_esses", 2420.0, 0.0, 1.2, 50.0, 0.0, 1.0, 70.0],
	["b11_yard_run", 2640.0, 0.0, 1.2, 50.0, 0.0, 0.0, 70.0],
	["underpass", 2760.0, 0.0, 1.2, 50.0, 0.0, 0.0, 70.0],
	["b12_works_corner", 2935.0, 0.0, 1.2, 40.0, 0.0, 1.0, 70.0],
	["hairpin_exit", 1438.0, -4.0, 1.0, 60.0, 0.0, 0.5, 70.0],
	["chase_grid", -30.0, 2.0, 2.2, 22.0, 2.0, -0.9, 65.0],
	["chase_straight", 150.0, -1.0, 2.2, 24.0, -1.0, -0.8, 65.0],
	["chase_t1", 262.0, -2.0, 2.2, 22.0, 2.0, -0.9, 65.0],
	["chase_cooper", 340.0, 0.0, 2.2, 22.0, 0.0, -0.8, 65.0],
	["chase_t2", 520.0, 1.0, 2.2, 22.0, 3.0, -0.8, 65.0],
	["crop_shopfront", 420.0, -1.5, 2.0, 6.0, 7.0, 2.4, 40.0],
	["crop_sign", 700.0, -2.0, 1.6, 7.0, 8.5, 0.2, 22.0],
	["crop_road", 360.0, 0.0, 1.6, 8.0, 0.0, -1.4, 45.0],
	["crop_lamp", 1680.0, 3.0, 5.0, 20.0, 11.3, 8.6, 22.0],
]

var tier := "high"
var light := "night"
var data := {}
var centre := PackedVector3Array()
var length := 0.0
var cams: Array = []
var place: Node3D
var lighting: Node3D
var camera: Camera3D
var overlay: Label
var fly_s := 0.0
var fly_speed := 40.0
var paused := false
var cam_index := -1
var profile := {}


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var shots_dir := ""
	var only := ""
	var measure := false
	for k in args.size():
		match args[k]:
			"--tier":
				tier = args[k + 1]
			"--light":
				light = args[k + 1]
			"--shots":
				shots_dir = args[k + 1]
			"--only":
				only = args[k + 1]
			"--measure":
				measure = true
	data = JSON.parse_string(FileAccess.get_file_as_string(TRACK_DIR + "track.json"))
	for row: Array in data["centre"]:
		centre.append(Vector3(row[0], row[1], row[2]))
	length = float(data["length_m"])
	cams = data.get("cams", [])
	camera = Camera3D.new()
	camera.fov = 70.0
	camera.near = 0.1
	add_child(camera)
	camera.current = true
	overlay = Label.new()
	overlay.position = Vector2(12, 12)
	var layer := CanvasLayer.new()
	layer.add_child(overlay)
	add_child(layer)
	_load()
	if not shots_dir.is_empty():
		_shots.call_deferred(shots_dir, only)
	elif measure:
		_measure.call_deferred()


func _load() -> void:
	if place != null:
		place.queue_free()
	if lighting != null:
		lighting.queue_free()
	profile = RenderProfile.resolve({"gfx_preset": tier})
	var file := "track_low.glb" if tier in ["low", "medium"] else "track.glb"
	place = (load(TRACK_DIR + file) as PackedScene).instantiate()
	add_child(place)
	if place.has_method("set_light"):
		place.call("set_light", light)
	lighting = Lighting.build(profile, light)
	add_child(lighting)
	RenderProfile.apply(profile, get_viewport(), lighting.get_node("Environment"), lighting.get_node("Sun"), camera, place)


func _index(s: float) -> int:
	var n := centre.size()
	return int(fposmod(s, length) / length * n) % n


func _pos(s: float, lateral: float) -> Vector3:
	var n := centre.size()
	var i := _index(s)
	var t := (centre[(i + 1) % n] - centre[(i - 1 + n) % n]).normalized()
	var left := Vector3.UP.cross(t).normalized()
	return centre[i] + left * lateral


func _view(v: Array) -> void:
	var eye := _pos(float(v[1]), float(v[2])) + Vector3.UP * float(v[3])
	var tgt := _pos(float(v[1]) + float(v[4]), float(v[5])) + Vector3.UP * (float(v[3]) + float(v[6]))
	camera.fov = float(v[7])
	camera.global_transform = Transform3D(Basis.looking_at(tgt - eye, Vector3.UP), eye)


func _process(delta: float) -> void:
	if cam_index >= 0:
		return
	if not paused:
		fly_s = fposmod(fly_s + fly_speed * delta, length)
	_view(["fly", fly_s, 0.0, 1.2, 40.0, 0.0, 0.5, 70.0])
	overlay.text = "Lowtide Quarter  %s  %s  s %.0f  %.0f fps" % [tier, light, fly_s, Engine.get_frames_per_second()]


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed):
		return
	match (event as InputEventKey).keycode:
		KEY_SPACE:
			paused = not paused
		KEY_UP:
			fly_speed *= 1.5
		KEY_DOWN:
			fly_speed /= 1.5
		KEY_H:
			overlay.visible = not overlay.visible
		KEY_F:
			cam_index = -1
		KEY_L:
			light = "blue_hour" if light == "night" else "night"
			_load()
		KEY_C:
			cam_index = (cam_index + 1) % cams.size()
			_cam(cam_index)


func _cam(k: int) -> void:
	var c: Array = cams[k]
	var eye := Vector3(c[0], c[1], c[2])
	var tgt := _pos(float(c[3]), 0.0) + Vector3.UP
	camera.fov = 55.0
	camera.global_transform = Transform3D(Basis.looking_at(tgt - eye, Vector3.UP), eye)


func _settle(frames: int) -> void:
	for _k in frames:
		await get_tree().process_frame


func _all_views() -> Array:
	var out := VIEWS.duplicate()
	for k in [0, 4, 7, 10, 11]:
		if k < cams.size():
			out.append(["cam_%02d" % k, -1.0, k, 0, 0, 0, 0, 55.0])
	return out


func _apply(v: Array) -> void:
	if String(v[0]).begins_with("cam_"):
		_cam(int(v[2]))
	else:
		_view(v)


func _shots(dir: String, only: String) -> void:
	set_process(false)
	DirAccess.make_dir_recursive_absolute(dir)
	var want := only.split(",", false)
	await _settle(90)
	for v: Array in _all_views():
		if not want.is_empty() and not want.has(String(v[0])):
			continue
		_apply(v)
		# the probes and the live lamp pool settle over a few frames: wait
		# long enough that the image is this view, not the last one
		await _settle(45)
		var img := get_viewport().get_texture().get_image()
		var path := dir.path_join("%s_%s_%s.png" % [tier, light, v[0]])
		img.save_png(path)
		print("shot ", path)
	get_tree().quit()


func _measure() -> void:
	set_process(false)
	await _settle(30)
	for v: Array in _all_views():
		_apply(v)
		await _settle(20)
		var t0 := Time.get_ticks_usec()
		await _settle(30)
		var ms := (Time.get_ticks_usec() - t0) / 30000.0
		print("measure %-20s draw calls %5d  primitives %8d  frame %.2f ms" % [v[0],
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME), ms])
	get_tree().quit()
