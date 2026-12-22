## lods.gd -- <out.png> <car> [<car>...]: each car's LOD0 to LOD3 side by side, blue paint
extends SceneTree
func _initialize() -> void: _go()
func _go() -> void:
	var a := OS.get_cmdline_user_args(); await process_frame
	var env := WorldEnvironment.new(); env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR; env.environment.background_color = Color(0.75, 0.78, 0.8)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.environment.ambient_light_color = Color.WHITE
	env.environment.ambient_light_energy = 0.7; root.add_child(env)
	var sun := DirectionalLight3D.new(); root.add_child(sun); sun.rotation_degrees = Vector3(-50, 30, 0)
	var cam := Camera3D.new(); root.add_child(cam); cam.current = true
	var mat := StandardMaterial3D.new(); mat.albedo_color = Color(0.1, 0.25, 0.7); mat.roughness = 0.45
	for c in range(1, a.size()):
		for l in 4:
			var s := (load("res://games/unleashed/models/%s/%s_lod%d.glb" % [a[c], a[c], l]) as PackedScene).instantiate() as Node3D
			root.add_child(s); s.position = Vector3(l * 3.4, 0, (c - 1) * 5.5); s.rotation_degrees.y = 180 + 25
			for m: Node in s.find_children("*", "MeshInstance3D", true, false):
				for i in (m as MeshInstance3D).mesh.get_surface_count():
					if (m as MeshInstance3D).mesh.surface_get_name(i) == "paint" or str((m as MeshInstance3D).mesh.surface_get_material(i).resource_name) == "paint":
						(m as MeshInstance3D).set_surface_override_material(i, mat)
	var n := a.size() - 1
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL; cam.size = 5.2 * n
	cam.look_at_from_position(Vector3(5.1, 12, (n - 1) * 2.75 + 14), Vector3(5.1, 0.5, (n - 1) * 2.75))
	for i in 20: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(a[0]); print("LODS ok"); quit()
