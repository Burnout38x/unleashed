## closeups.gd -- <car id>: five close pictures in flat bright light (marks, badges, plate, wheel centre)
extends SceneTree
const L := preload("res://games/unleashed/cars/car_look.gd")
func _initialize() -> void: _go()
func _go() -> void:
	var a := OS.get_cmdline_user_args()
	var car := a[0]; var out := a[1]
	await process_frame
	var look: Node3D = L.make(car, "garage", "high"); root.add_child(look)
	var env := WorldEnvironment.new(); env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR; env.environment.background_color = Color(0.75, 0.78, 0.8)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.environment.ambient_light_color = Color.WHITE
	env.environment.ambient_light_energy = 2.5; root.add_child(env)
	var sun := DirectionalLight3D.new(); root.add_child(sun); sun.light_energy = 3.0
	var cam := Camera3D.new(); root.add_child(cam); cam.current = true; cam.near = 0.02
	var views := {"nose": [Vector3(0, 0.55, -3.1), Vector3(0, 0.45, -2.0), 45.0], "tail": [Vector3(0, 0.75, 3.1), Vector3(0, 0.6, 2.0), 45.0],
		"flank": [Vector3(-2.6, 0.7, -0.6), Vector3(-0.9, 0.5, -0.6), 55.0], "cabin": [Vector3(0.0, 1.45, -0.75), Vector3(-0.35, 0.65, 0.0), 60.0],
		"hub": [Vector3(-1.55, 0.36, -1.25), Vector3(-0.8, 0.34, -1.2), 45.0]}
	for v: String in views:
		cam.fov = views[v][2]; cam.look_at_from_position(views[v][0], views[v][1])
		sun.look_at_from_position(views[v][0] + Vector3(0.6, 1.2, 0), views[v][1])
		for i in 12: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s/%s_close_%s.png" % [out, car, v])
	print("CLOSEUPS ", car); quit()
