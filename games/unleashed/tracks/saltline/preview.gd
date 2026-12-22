extends Node3D
## Saltline preview: loads the place with its lighting and flies a camera
## round the lap on the racing line, so the place can be judged before the
## race code is ready.
##
## Keys: T next graphics tier this renderer draws (Low and Medium on the phone
## renderer, High and Ultra on Forward+: the place, lighting and every viewport
## setting come from render/render_profile.gd); C next trackside camera (cam_NN), F back to the fly
## round; Space pause; Up / Down fly faster or slower; D drop the game's car
## on the grid and drive it (W/S, A/D, Space drift: the game's own controls),
## D again to fly; H hide the overlay.
##
## Command line (after --): --tier low|medium|high|ultra, --shots <dir> (saves
## the five lap views and the hero shot, then quits), --measure (prints draw
## calls, triangles and frame times at three camera points and the five views,
## then quits), --cost (the GPU cost of each effect at the busiest view, then
## quits), --car (start in the car), --auto (Auto resolution on; off for shots).
## Run the phone tiers on the phone renderer: --rendering-method gl_compatibility

const TRACK_DIR := "res://games/unleashed/tracks/saltline/"
const RenderProfile := preload("res://games/unleashed/render/render_profile.gd")
const SaltlineLighting := preload("res://games/unleashed/tracks/saltline/lighting/saltline_lighting.gd")
const ContactShadow := preload("res://games/unleashed/render/contact_shadow.gd")
const CarShadow := preload("res://games/unleashed/render/car_shadow.gd")
const AutoDriver := preload("res://games/unleashed/render/auto_resolution_driver.gd")
const CAR_LOOK := "res://games/unleashed/cars/car_look.gd"
const CAR_SCRIPT := "res://games/unleashed/scripts/car.gd"
const CHASE_SCRIPT := "res://games/unleashed/scripts/chase_camera.gd"
const INPUT_SCRIPT := "res://games/unleashed/scripts/input_setup.gd"

## Five places round the lap for screenshots: [s, lateral, height, look ahead m, look lateral]
const SHOTS := [
	["grid", -40.0, 1.5, 1.35, 60.0, 0.0],
	["causeway", 700.0, -2.0, 1.4, 70.0, 1.0],
	["saltbowl", 1100.0, 3.5, 1.3, 55.0, -4.0],
	["crest", 1480.0, 0.5, 1.3, 70.0, 0.0],
	["hairpin", 2125.0, 2.0, 1.6, 30.0, -6.0],
]
## The hero shot: from the edge of the pink brine pools, low over the mirror
## water, across the lagoon to the causeway, turbines and the low sun.
const HERO_EYE := Vector3(228.0, 1.9, -112.0)
const HERO_TARGET := Vector3(318.0, 7.0, -352.0)

var tier := "high"
var data := {}
var centre := PackedVector3Array()
var race := PackedFloat32Array()
var length := 0.0
var step := 2.0
var cams: Array = []

var place: Node3D
var lighting: Node3D
var camera: Camera3D
var overlay: Label
var fly_s := 0.0
var fly_speed := 45.0
var paused := false
var cam_index := -1
var car: Node3D
var chase: Camera3D
var debug_light := false
var views_dir := ""
var profile := {}
var auto_on := false
var auto_driver: Node
var show_car := true
var parked: Node3D
## "ambient,sun,exposure" overrides for tuning the light
var tune := ""


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var shots_dir := ""
	var measure := false
	var want_car := false
	for k in args.size():
		match args[k]:
			"--tier":
				tier = args[k + 1]
			"--shots":
				shots_dir = args[k + 1]
			"--measure":
				measure = true
			"--car":
				want_car = true
			"--views":
				views_dir = args[k + 1]
			"--tune":
				tune = args[k + 1]
			"--debug-light":
				debug_light = true
			"--auto":
				auto_on = true
			"--no-car":
				show_car = false
			"--no-car-shadows":
				_no_car_shadows = true
			"--set":
				# path=value overrides of the tier profile, for tuning: --set viewport.anisotropy=4
				_sets.append(args[k + 1])
			"--cost":
				_cost_mode = true
			"--spots":
				spots_dir = args[k + 1]
	data = JSON.parse_string(FileAccess.get_file_as_string(TRACK_DIR + "track.json"))
	for row: Array in data["centre"]:
		centre.append(Vector3(row[0], row[1], row[2]))
	for v in data.get("race", []):
		race.append(float(v))
	length = float(data["length_m"])
	step = length / centre.size()
	cams = data.get("cams", [])
	camera = Camera3D.new()
	camera.fov = 62.0
	camera.near = 0.1
	camera.far = 12000.0
	add_child(camera)
	camera.current = true
	overlay = Label.new()
	overlay.position = Vector2(16, 12)
	overlay.add_theme_font_size_override("font_size", 18)
	var layer := CanvasLayer.new()
	layer.add_child(overlay)
	add_child(layer)
	if not _tiers().has(tier):
		tier = _tiers()[0]
	_load_tier(tier)
	if want_car:
		_toggle_car.call_deferred()
	if not shots_dir.is_empty():
		overlay.visible = false
		_shots.call_deferred(shots_dir)
	elif not spots_dir.is_empty():
		overlay.visible = false
		_spots.call_deferred(spots_dir)
	elif not views_dir.is_empty():
		overlay.visible = false
		_views.call_deferred(views_dir)
	elif measure:
		overlay.visible = false
		_measure.call_deferred()
	elif _cost_mode:
		overlay.visible = false
		_cost.call_deferred()


var _cost_mode := false
var spots_dir := ""
var _sets: Array = []
var _no_car_shadows := false


## The tiers this renderer draws.
func _tiers() -> PackedStringArray:
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		return PackedStringArray(["low", "medium"])
	return PackedStringArray(["high", "ultra"])


func _load_tier(t: String) -> void:
	tier = t
	if place != null:
		place.queue_free()
	if lighting != null:
		lighting.queue_free()
	if parked != null:
		parked.queue_free()
		parked = null
	if auto_driver != null:
		auto_driver.queue_free()
		auto_driver = null
	# the phone tiers draw the phone variant of the place
	var file := "track_low.glb" if tier in ["low", "medium"] else "track.glb"
	place = (load(TRACK_DIR + file) as PackedScene).instantiate()
	add_child(place)
	profile = RenderProfile.resolve({"gfx_preset": tier, "gfx_resolution": "auto" if auto_on else str(roundi(
			float(RenderProfile.load_tier(tier)["viewport"]["scale"]) * 100.0))})
	for kv: String in _sets:
		var path := kv.get_slice("=", 0).split(".")
		var val: Variant = str_to_var(kv.get_slice("=", 1))
		(profile[path[0]] as Dictionary)[path[1]] = val if val != null else kv.get_slice("=", 1)
	lighting = SaltlineLighting.build(profile)
	add_child(lighting)
	var we: WorldEnvironment = lighting.get_node("Environment")
	var sun: DirectionalLight3D = lighting.get_node("Sun")
	if not tune.is_empty():
		var parts := tune.split(",")
		we.environment.ambient_light_energy = float(parts[0])
		sun.light_energy = float(parts[1])
		profile["place_exposure"] = float(parts[2]) / float(profile["grade"]["exposure"])
	if debug_light:
		we.environment.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
		we.environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		we.environment.fog_enabled = false
	RenderProfile.apply(profile, get_viewport(), we, sun, camera, place)
	if debug_light:
		we.environment.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	if show_car:
		_park_car(sun)
		if _no_car_shadows and parked != null:
			_car_shadows.call_deferred(false)
	if auto_on:
		auto_driver = AutoDriver.new()
		auto_driver.setup(profile, get_viewport())
		add_child(auto_driver)


## The game's car parked on the grid (the first spawn), so the views show
## paint reflections, the contact shadow and, on phones, the car's sun shadow.
func _park_car(sun: DirectionalLight3D) -> void:
	if not ResourceLoader.exists(CAR_LOOK):
		return
	var look: Node3D = load(CAR_LOOK).call("make", "blade", "camera", tier)
	if look == null:
		return
	parked = Node3D.new()
	parked.name = "ParkedCar"
	add_child(parked)
	var sp: Array = data["spawns"][0]
	parked.global_transform = Transform3D(Basis(Vector3.UP, deg_to_rad(float(sp[3]))), Vector3(sp[0], sp[1], sp[2]))
	parked.add_child(look)
	_ground_car(parked, look, sun, 0.0)
	_add_car_probe(parked)


func _ground_car(holder: Node3D, look: Node3D, sun: DirectionalLight3D, drop: float) -> void:
	var size := ContactShadow.footprint_of(look)
	ContactShadow.attach(holder, Vector3(size.x, 0.0, size.z), 0.55, 0.03 - drop)
	var cs := CarShadow.new()
	cs.setup(holder, sun, Vector3(size.x, size.y, size.z), drop)
	holder.add_child(cs)


## The camera car's reflection probe, as the race adds it (place.gd).
func _add_car_probe(holder: Node3D) -> void:
	var probe: Node = load(TRACK_DIR + "place.gd").call("make_car_probe", tier)
	if probe != null:
		holder.add_child(probe)


func _exit_tree() -> void:
	RenderProfile.restore()


# --- the fly round ---------------------------------------------------------

func _index(s: float) -> int:
	return posmod(int(round(s / step)), centre.size())


func _pos(s: float, lateral: float) -> Vector3:
	var i := _index(s)
	var j := (i + 1) % centre.size()
	var f := fposmod(s / step, 1.0)
	var p := centre[i].lerp(centre[j], f)
	var t := (centre[j] - centre[(i - 1 + centre.size()) % centre.size()]).normalized()
	var left := Vector3.UP.cross(t).normalized()
	return p + left * lateral


func _race(s: float) -> float:
	return race[_index(s)] if race.size() == centre.size() else 0.0


func _view(s: float, lateral: float, height: float, ahead: float, look_lat: float) -> void:
	var p := _pos(s, lateral) + Vector3.UP * height
	var target := _pos(s + ahead, look_lat) + Vector3.UP * (height * 0.6)
	camera.global_transform = Transform3D(Basis.looking_at(target - p, Vector3.UP), p)


func _process(delta: float) -> void:
	if car != null:
		_overlay()
		return
	if cam_index >= 0:
		var c: Array = cams[cam_index]
		var p := Vector3(c[0], c[1], c[2])
		var target := _pos(float(c[3]), 0.0) + Vector3.UP
		camera.global_transform = Transform3D(Basis.looking_at(target - p, Vector3.UP), p)
	elif not paused:
		fly_s = fposmod(fly_s + fly_speed * delta, length)
		var lat := _race(fly_s)
		var p := _pos(fly_s, lat) + Vector3.UP * 2.4
		var target := _pos(fly_s + 30.0, _race(fly_s + 30.0)) + Vector3.UP * 1.2
		var want := Transform3D(Basis.looking_at(target - p, Vector3.UP), p)
		camera.global_transform = camera.global_transform.interpolate_with(want, clampf(delta * 6.0, 0.0, 1.0))
	_overlay()


func _overlay() -> void:
	if not overlay.visible:
		return
	overlay.text = "Saltline Causeway   %s   %d fps   %d%% scale   %d draw calls   %.0fk triangles\n[T] next tier  [C] cameras  [F] fly  [D] car  [Space] pause  [H] hide" % [
		String(profile.get("title", tier)), Engine.get_frames_per_second(), roundi(get_viewport().scaling_3d_scale * 100.0),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0]


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match (event as InputEventKey).keycode:
		KEY_T:
			var list := _tiers()
			_load_tier(list[(list.find(tier) + 1) % list.size()])
		KEY_C:
			if car == null and not cams.is_empty():
				cam_index = (cam_index + 1) % cams.size()
		KEY_F:
			cam_index = -1
		KEY_SPACE:
			if car == null:
				paused = not paused
		KEY_UP:
			fly_speed = minf(fly_speed * 1.4, 160.0)
		KEY_DOWN:
			fly_speed = maxf(fly_speed / 1.4, 5.0)
		KEY_D:
			_toggle_car()
		KEY_H:
			overlay.visible = not overlay.visible


# --- the game's car, if it is there -----------------------------------------

func _toggle_car() -> void:
	if car != null:
		car.queue_free()
		chase.queue_free()
		car = null
		camera.current = true
		return
	if not ResourceLoader.exists(CAR_SCRIPT) or not ResourceLoader.exists(CHASE_SCRIPT):
		overlay.text = "The game's car script is not here."
		return
	if ResourceLoader.exists(INPUT_SCRIPT):
		load(INPUT_SCRIPT).call("ensure_actions")
	car = load(CAR_SCRIPT).new()
	car.name = "Car"
	add_child(car)
	var sp: Array = data["spawns"][0]
	var pose := Transform3D(Basis(Vector3.UP, deg_to_rad(float(sp[3]))), Vector3(sp[0], sp[1], sp[2]))
	var lift: float = car.call("ride_height") if car.has_method("ride_height") else 0.6
	pose.origin.y += lift + 0.05
	if car.has_method("place"):
		car.call("place", pose)
	else:
		car.global_transform = pose
	chase = load(CHASE_SCRIPT).new()
	chase.set("target", car)
	add_child(chase)
	chase.current = true
	chase.far = camera.far
	_ground_car(car, car, lighting.get_node("Sun"), lift)
	_add_car_probe(car)


# --- screenshots and measurements --------------------------------------------

func _settle(frames: int) -> void:
	for k in frames:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw


func _shots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	paused = true
	await _settle(30)
	var list: Array = SHOTS.duplicate()
	list.append(["hero"])
	for k in list.size():
		var sh: Array = list[k]
		_shot_view(sh)
		await _settle(25)
		var img := get_viewport().get_texture().get_image()
		var name := "%s_%d_%s.png" % [tier, k + 1, sh[0]] if sh[0] != "hero" else "%s_hero.png" % tier
		img.save_png(dir.path_join(name))
		print("saved %s  draw calls %d  triangles %d" % [dir.path_join(name),
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
	get_tree().quit(0)


## Six places at chase camera height (about 1.9 m up, as the game's chase
## camera sits), for judging the surfaces the player stares at:
## [name, s, lateral, height, look ahead m, look lateral]
const SPOTS := [
	["grid", -52.0, 1.0, 1.9, 45.0, 0.0],
	["straight", 520.0, 0.5, 1.9, 70.0, 0.5],
	["corner_saltbowl", 1050.0, 2.0, 1.9, 45.0, -3.0],
	["corner_hook", 2140.0, 1.5, 1.9, 35.0, -4.0],
	["pits", -10.0, 4.5, 1.9, 40.0, 9.0],
	["far_side", 1700.0, 0.0, 1.9, 60.0, 0.0],
]


## --spots <dir>: the six chase height spots, then quits.
func _spots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	paused = true
	camera.fov = 62.0
	await _settle(40)
	for k in SPOTS.size():
		var sh: Array = SPOTS[k]
		_view(sh[1], sh[2], sh[3], sh[4], sh[5])
		await _settle(30)
		var name := "%s_%d_%s.png" % [tier, k + 1, sh[0]]
		get_viewport().get_texture().get_image().save_png(dir.path_join(name))
		print("saved %s" % dir.path_join(name))
	# the parked car at the head of the grid from the chase camera's place,
	# a little to the side so the paint shows the sky and the horizon
	if parked != null:
		var o := parked.global_position
		var fwd := -parked.global_transform.basis.z
		var eye := o - fwd * 5.6 + parked.global_transform.basis.x * 1.4 + Vector3.UP * 1.75
		camera.global_transform = Transform3D(Basis.looking_at(o + fwd * 3.0 + Vector3.UP * 0.4 - eye, Vector3.UP), eye)
		await _settle(40)
		var cname := "%s_7_car_grid.png" % tier
		get_viewport().get_texture().get_image().save_png(dir.path_join(cname))
		print("saved %s" % dir.path_join(cname))
		# the same car mid corner on the racing line at the Saltbowl, seen
		# from the chase camera (6 m back, 1.9 m up, looking past the car)
		var cs := 1040.0
		var pos := _pos(cs, _race(cs))
		var ahead := _pos(cs + 4.0, _race(cs + 4.0))
		var dirv := (ahead - pos).normalized()
		parked.global_transform = Transform3D(Basis.looking_at(dirv, Vector3.UP), pos)
		await _settle(5)
		var back := _pos(cs - 6.5, _race(cs - 6.5)) + Vector3.UP * 1.9
		camera.global_transform = Transform3D(Basis.looking_at(pos + dirv * 12.0 + Vector3.UP * 0.6 - back, Vector3.UP), back)
		await _settle(40)
		cname = "%s_8_car_corner.png" % tier
		get_viewport().get_texture().get_image().save_png(dir.path_join(cname))
		print("saved %s" % dir.path_join(cname))
	get_tree().quit(0)


## Free views for checking the place from above: [name, eye, target] in Godot axes.
const VIEWS := [
	["aerial_infield", Vector3(-60, 140, 120), Vector3(300, 0, -80)],
	["aerial_causeway", Vector3(200, 60, -560), Vector3(400, 0, -340)],
	["aerial_works", Vector3(-420, 90, 80), Vector3(-150, 0, 160)],
	["aerial_island", Vector3(1000, 120, -300), Vector3(650, 0, -200)],
	["aerial_grid", Vector3(60, 70, -20), Vector3(0, 0, -110)],
]


func _views(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	paused = true
	await _settle(30)
	for v: Array in VIEWS:
		camera.global_transform = Transform3D(Basis.looking_at(v[2] - v[1], Vector3.UP), v[1])
		await _settle(25)
		get_viewport().get_texture().get_image().save_png(dir.path_join("%s_%s.png" % [tier, v[0]]))
	get_tree().quit(0)


## GPU and CPU time of the 3D view, averaged over frames (ms).
func _timed(frames: int) -> Dictionary:
	var rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	await _settle(10)
	var gpu := 0.0
	var cpu := 0.0
	var wall := 0.0
	for k in frames:
		var t0 := Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		wall += (Time.get_ticks_usec() - t0) / 1000.0
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(rid)
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(rid)
	# the phone renderer gives no GPU time: use the wall clock (run with
	# --disable-vsync so it is not held to the display's rate)
	if gpu <= 0.0:
		gpu = wall
	return {"gpu": gpu / frames, "cpu": cpu / frames, "wall": wall / frames,
			"calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			"tris": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)}


func _shot_view(sh: Array) -> void:
	if sh[0] == "hero":
		camera.fov = 55.0
		camera.global_transform = Transform3D(Basis.looking_at(HERO_TARGET - HERO_EYE, Vector3.UP), HERO_EYE)
	else:
		camera.fov = 62.0
		_view(sh[1], sh[2], sh[3], sh[4], sh[5])


func _measure() -> void:
	paused = true
	await _settle(30)
	for k: int in [0, 3, 6]:
		if k >= cams.size():
			continue
		cam_index = k
		await _settle(20)
		var calls := Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		var tris := Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		var vmem := Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0
		print("MEASURE %s cam_%02d: draw calls %d, triangles %d, texture memory %.1f MB" % [tier, k, calls, tris, vmem])
	cam_index = -1
	var list: Array = SHOTS.duplicate()
	list.append(["hero"])
	var worst := ""
	var worst_ms := 0.0
	for sh: Array in list:
		_shot_view(sh)
		var m: Dictionary = await _timed(90)
		print("MEASURE %s view %s: gpu %.2f ms, cpu %.2f ms, frame %.2f ms, draw calls %d, triangles %d" % [
				tier, sh[0], m["gpu"], m["cpu"], m["wall"], m["calls"], m["tris"]])
		if float(m["gpu"]) > worst_ms:
			worst_ms = m["gpu"]
			worst = sh[0]
	print("MEASURE %s busiest view %s: gpu %.2f ms at %dx%d, scale %d%%" % [tier, worst, worst_ms,
			get_viewport().get_visible_rect().size.x, get_viewport().get_visible_rect().size.y,
			roundi(get_viewport().scaling_3d_scale * 100.0)])
	get_tree().quit(0)


## The GPU cost of each effect this tier turns on, at the busiest view: the
## view's time with everything on, less its time with that one effect off.
func _cost() -> void:
	paused = true
	await _settle(30)
	var list: Array = SHOTS.duplicate()
	list.append(["hero"])
	var worst: Array = list[0]
	var worst_ms := 0.0
	for sh: Array in list:
		_shot_view(sh)
		var m: Dictionary = await _timed(40)
		if float(m["gpu"]) > worst_ms:
			worst_ms = m["gpu"]
			worst = sh
	_shot_view(worst)
	var env: Environment = (lighting.get_node("Environment") as WorldEnvironment).environment
	var sun: DirectionalLight3D = lighting.get_node("Sun")
	var vp := get_viewport()
	var base: Dictionary = await _timed(120)
	print("COST %s view %s: all on gpu %.2f ms" % [tier, worst[0], base["gpu"]])
	var probes := lighting.get_node_or_null("Probes") as Node3D
	var toggles := {
		"ssao": [func(): env.ssao_enabled = false, func(): env.ssao_enabled = true, env.ssao_enabled],
		"ssil": [func(): env.ssil_enabled = false, func(): env.ssil_enabled = true, env.ssil_enabled],
		"sdfgi": [func(): env.sdfgi_enabled = false, func(): env.sdfgi_enabled = true, env.sdfgi_enabled],
		"ssr": [func(): env.ssr_enabled = false, func(): env.ssr_enabled = true, env.ssr_enabled],
		"volumetric fog": [func(): env.volumetric_fog_enabled = false, func(): env.volumetric_fog_enabled = true, env.volumetric_fog_enabled],
		"glow": [func(): env.glow_enabled = false, func(): env.glow_enabled = true, env.glow_enabled],
		"fog": [func(): env.fog_enabled = false, func(): env.fog_enabled = true, env.fog_enabled],
		"sun shadows": [func(): sun.shadow_enabled = false, func(): sun.shadow_enabled = true, sun.shadow_enabled],
		"reflection probes": [func(): probes.visible = false, func(): probes.visible = true, probes != null],
		"msaa": [func(): vp.msaa_3d = Viewport.MSAA_DISABLED, func(): vp.msaa_3d = RenderProfile.MSAA[int(profile["viewport"]["msaa"])], int(profile["viewport"]["msaa"]) > 0],
		"smaa": [func(): vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED, func(): vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA, vp.screen_space_aa == Viewport.SCREEN_SPACE_AA_SMAA],
		"fsr2": [func(): vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR, func(): vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2, vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2],
		"debanding": [func(): vp.use_debanding = false, func(): vp.use_debanding = true, vp.use_debanding],
		"anisotropic 16x": [func(): vp.anisotropic_filtering_level = Viewport.ANISOTROPY_4X, func(): vp.anisotropic_filtering_level = Viewport.ANISOTROPY_16X, vp.anisotropic_filtering_level == Viewport.ANISOTROPY_16X],
		"car shadows": [func(): _car_shadows(false), func(): _car_shadows(true), parked != null],
	}
	for name: String in toggles:
		var row: Array = toggles[name]
		if not bool(row[2]):
			continue
		(row[0] as Callable).call()
		var off: Dictionary = await _timed(120)
		(row[1] as Callable).call()
		var on: Dictionary = await _timed(120)
		print("COST %s %s: %.2f ms (on %.2f, off %.2f)" % [tier, name, float(on["gpu"]) - float(off["gpu"]), on["gpu"], off["gpu"]])
	get_tree().quit(0)


func _car_shadows(on: bool) -> void:
	for n: Node in parked.find_children("*", "", true, false):
		if n.name in ["ContactShadow", "CarSunShadow"]:
			(n as Node3D).visible = on
			n.set_process(on)
