extends SceneTree
## Captures of the driver for review, written to U/build-driver/ (needs a window):
##   Godot --path U --resolution 1280x720 --script res://games/unleashed/driver/driver_capture.gd [-- car_id [shot ...]]
## Shots: chase, chase_close, front, side, bend_left, braking, garage, helmets, fit_<id> (one per car).
## The car stand in (driver/demo_car.gd) gives the driver a car state; the garage shot
## uses the real showroom (garage/garage_stage.gd) with the one line WIRING.md asks for.

const CarLook := preload("res://games/unleashed/cars/car_look.gd")
const Driver := preload("res://games/unleashed/driver/driver.gd")
const DemoCar := preload("res://games/unleashed/driver/demo_car.gd")
const Stage := preload("res://games/unleashed/garage/garage_stage.gd")
const OUT := "res://build-driver/"
const ALL := ["chase", "chase_close", "front", "side", "bend_left", "braking", "garage", "helmets"]

var world: Node3D
var cam: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var args: Array = OS.get_cmdline_user_args()
	var car_id := "blade_gt"
	if not args.is_empty() and not (str(args[0]) in ALL) and not str(args[0]).begins_with("fit"):
		car_id = str(args.pop_front())
	var shots: Array = args if not args.is_empty() else ALL
	CarLook.use_map = false
	for s: String in shots:
		if s == "garage":
			await _garage(car_id)
		elif s == "helmets":
			await _helmets()
		elif s == "fits":
			for id: String in (Driver._read(Driver.SEATS).get("cars", {}) as Dictionary).keys():
				await _shot(id, "fit")
		elif s.begins_with("fit_"):
			await _shot(s.substr(4), "fit")
		else:
			await _shot(car_id, s)
	print("DRIVERCAPTURE done ", shots)
	quit()


func _studio() -> void:
	if world != null:
		world.queue_free()
		await process_frame
	world = Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.32, 0.47, 0.72)
	sm.sky_horizon_color = Color(0.72, 0.76, 0.8)
	sm.ground_horizon_color = Color(0.5, 0.5, 0.5)
	sm.ground_bottom_color = Color(0.22, 0.22, 0.22)
	sky.sky_material = sm
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.ssao_enabled = true
	env.environment = e
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, -35, 0)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	world.add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(60, 60)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.2, 0.2, 0.21)
	gm.roughness = 0.9
	ground.material_override = gm
	world.add_child(ground)
	cam = Camera3D.new()
	cam.fov = 50
	world.add_child(cam)
	cam.make_current()


func _shot(car_id: String, kind: String) -> void:
	await _studio()
	var car := DemoCar.new()
	world.add_child(car)
	var look := CarLook.make(car_id, "camera", "high")
	car.add_child(look)
	var d := Driver.attach(car, look, car_id)
	if d == null:
		push_warning("no driver for " + car_id)
		return
	d.force_animate = true
	var accel := Vector3.ZERO
	var steer := 0.0
	match kind:
		"bend_left":
			steer = 12.0
			accel = Vector3(-11.0, 0, 0)
		"braking":
			accel = Vector3(0, 0, 12.0)
	car.steer_angle = steer
	car.accel = accel
	var dt := 1.0 / 60.0
	for i in 90:
		car.advance(dt)
		d.step(dt)
	d.set_process(false)
	var head: Vector3 = d.joint_points()["helmet_centre"]
	match kind:
		"chase":
			_aim(Vector3(0, 2.05, 6.3), Vector3(0, 0.75, -1.2), 54)
		"chase_close":
			_aim(Vector3(-0.9, 1.75, 3.4), head + Vector3(0, -0.15, -0.3), 40)
		"front":
			_aim(Vector3(0.6, 1.25, -5.2), Vector3(-0.15, 0.85, 0), 40)
		"xray", "fit":
			var body := look.find_child("body", true, false)
			if body is Node3D:
				(body as Node3D).visible = false
			_aim(Vector3(-3.2, 1.1, head.z + 0.1), Vector3(0, 0.75, head.z - 0.2), 40)
		"side":
			_aim(Vector3(-4.6, 1.15, head.z + 0.2), Vector3(0, 0.8, head.z), 40)
		"bend_left":
			_aim(Vector3(-2.4, 1.45, -3.4), head + Vector3(0.1, -0.25, -0.2), 38)
		"braking":
			_aim(Vector3(-3.2, 1.2, head.z - 1.6), head + Vector3(0, -0.2, -0.2), 38)
	await _save(kind if kind != "fit" else "fit_" + car_id)


func _aim(eye: Vector3, at: Vector3, fov: float) -> void:
	cam.fov = fov
	cam.look_at_from_position(eye, at, Vector3.UP)


func _save(name: String) -> void:
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(OUT + name + ".png"))
	print("saved ", name)


func _garage(car_id: String) -> void:
	if world != null:
		world.queue_free()
		world = null
		await process_frame
	var stage: Control = Stage.new()
	stage.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(stage)
	await process_frame
	stage.call("show_car", car_id, "common", false)
	stage.call("set_spin", false)
	await process_frame
	var look: Node3D = stage.call("look_of")
	# the one line garage/garage_stage.gd needs (driver/WIRING.md)
	var d := Driver.attach(null, look, str(look.get_meta("car_id", car_id)))
	if d != null:
		d.force_animate = true
	stage.call("orbit", -0.5, 0.05)
	stage.call("zoom_by", 0.7)
	for i in 30:
		await process_frame
	await _save("garage")
	stage.queue_free()
	await process_frame


func _helmets() -> void:
	var designs := Driver.helmet_designs()
	var ids: Array = designs.keys()
	var cols := 5
	var tile := 300
	var sheet := Image.create(tile * cols, tile * int(ceil(ids.size() / float(cols))), false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0.1, 0.1, 0.11))
	var n := 0
	for id: String in ids:
		await _studio()
		var dummy := Node3D.new()
		dummy.set_meta("car_id", "blade_gt")
		world.add_child(dummy)
		var d := Driver.attach(null, dummy, "blade_gt", id)
		if d == null:
			continue
		d.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(-35.0)), Vector3(0, 0.6, 0))
		var hc: Vector3 = d.transform * Driver._v(Driver.rig()["helmet_centre"])
		var label := Label3D.new()
		label.text = str(designs[id].get("name", id))
		label.font_size = 48
		label.pixel_size = 0.0009
		label.outline_size = 12
		label.position = hc + Vector3(0, -0.15, -0.24)
		label.rotation.y = PI
		world.add_child(label)
		_aim(hc + Vector3(0.12, 0.06, -0.95), hc + Vector3(0, -0.04, 0), 30)
		for i in 4:
			await process_frame
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		var sz := img.get_size()
		var side := mini(sz.x, sz.y)
		var crop := img.get_region(Rect2i((sz.x - side) / 2, 0, side, side))
		crop.resize(tile, tile, Image.INTERPOLATE_LANCZOS)
		crop.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(crop, Rect2i(0, 0, tile, tile), Vector2i((n % cols) * tile, (n / cols) * tile))
		n += 1
	sheet.save_png(ProjectSettings.globalize_path(OUT + "helmets.png"))
	print("saved helmets")
