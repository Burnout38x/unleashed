extends SceneTree
# cmp4.gd -- <out.png> <label> <a.glb> [<b.glb> ...]  rows = models, columns = front 3/4, rear 3/4, side, top (car ~700 px)
# plus a last column with the four views at ~120 px car width, scaled back up x3 (nearest) so the pixels show.
func _initialize() -> void: _go()
func _go() -> void:
	var a := OS.get_cmdline_user_args(); await process_frame
	var env := WorldEnvironment.new(); env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR; env.environment.background_color = Color(0.8, 0.82, 0.84)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.environment.ambient_light_color = Color.WHITE
	env.environment.ambient_light_energy = 0.8; root.add_child(env)
	var sun := DirectionalLight3D.new(); root.add_child(sun); sun.rotation_degrees = Vector3(-50, 30, 0)
	var cam := Camera3D.new(); root.add_child(cam); cam.current = true; cam.projection = Camera3D.PROJECTION_ORTHOGONAL; cam.size = 3.6
	var cols := {"paint": Color(0.1, 0.25, 0.75), "tyre": Color(0.03, 0.03, 0.03), "glass": Color(0.05, 0.06, 0.07), "blade_light": Color.WHITE, "lights_on": Color.WHITE, "tail_light": Color(1, 0.4, 0.1), "brake": Color(1, 0.3, 0.1)}
	var W := 900; var H := 640; var n := a.size() - 1
	var sheet := Image.create(W * 4 + 480, H * n, false, Image.FORMAT_RGB8); sheet.fill(Color(1, 1, 1))
	# views: [yaw, camera position]
	var views := [[35.0, Vector3(0, 5, 8)], [215.0, Vector3(0, 5, 8)], [90.0, Vector3(0, 0.6, 9)], [90.0, Vector3(0, 9, 0.01)]]
	for k in range(1, a.size()):
		var d := GLTFDocument.new(); var st := GLTFState.new()
		if d.append_from_file(a[k], st) != OK: print("BAD ", a[k]); continue
		var s := d.generate_scene(st) as Node3D; root.add_child(s)
		for m: Node in s.find_children("*", "MeshInstance3D", true, false):
			var me := (m as MeshInstance3D).mesh
			for i in me.get_surface_count():
				var mm := me.surface_get_material(i); var nm := str(mm.resource_name) if mm else ""
				var sm := StandardMaterial3D.new(); sm.albedo_color = cols.get(nm, Color(0.07, 0.07, 0.08)); sm.roughness = 0.45
				(m as MeshInstance3D).set_surface_override_material(i, sm)
		for v in 4:
			s.rotation_degrees.y = views[v][0]
			cam.look_at_from_position(views[v][1], Vector3(0, 0.5, 0), Vector3.UP if v < 3 else Vector3(0, 0, -1))
			for q in 4: await process_frame
			await RenderingServer.frame_post_draw
			var img := root.get_texture().get_image(); img.convert(Image.FORMAT_RGB8)
			sheet.blit_rect(img, Rect2i(0, 0, W, H), Vector2i(W * v, H * (k - 1))); img.save_png(a[0].get_basename() + "_%d_%d.png" % [k, v])
			var sm2 := img.duplicate() as Image; sm2.resize(W / 6, H / 6, Image.INTERPOLATE_BILINEAR)
			sm2.resize(W / 6 * 3 / 2, H / 6 * 3 / 2, Image.INTERPOLATE_NEAREST)
			sheet.blit_rect(sm2, Rect2i(0, 0, sm2.get_width(), sm2.get_height()), Vector2i(W * 4 + (v % 2) * 240, H * (k - 1) + (v / 2) * 170 + 60))
		s.free()
	sheet.save_png(a[0]); print("CMP4 ok"); quit()
