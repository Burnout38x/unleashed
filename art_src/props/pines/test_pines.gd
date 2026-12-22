extends SceneTree
## Pine test bench, with a window:
##   Godot --resolution 1280x720 --path <U> [--rendering-method gl_compatibility] --script <this> -- <out> shots <tag> [phone]
##   Godot --resolution 1920x1080 --path <U> [...] --script <this> -- <out> perf <tag> [phone]
var Pines = load(OS.get_environment("PINES_GD") if OS.get_environment("PINES_GD") != "" else "res://games/unleashed/tracks/shared/flora/flora_pines.gd")

var out := ""
var tag := ""
var phone := false
var world: Node3D
var trees: Node3D
var cam: Camera3D
var sun: DirectionalLight3D
var env: Environment
var old_mat: StandardMaterial3D
var old_mesh: Mesh


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var a := OS.get_cmdline_user_args()
	out = a[0]
	var mode: String = a[1]
	tag = a[2]
	phone = a.size() > 3 and a[3] == "phone"
	DirAccess.make_dir_recursive_absolute(out)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	_scene()
	_overrides(a)
	if mode == "drive":
		await _drive()
	elif mode == "wood":
		await _wood_only()
	elif mode == "perf":
		await _perf()
	else:
		await _shots()
	quit()


func _scene() -> void:
	world = Node3D.new()
	root.add_child(world)
	env = Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.32, 0.45, 0.66)
	sm.sky_horizon_color = Color(0.7, 0.74, 0.76)
	sm.ground_horizon_color = Color(0.5, 0.5, 0.46)
	sm.ground_bottom_color = Color(0.2, 0.2, 0.18)
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 6.0
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 250.0
	world.add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(6000, 6000)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.21, 0.23, 0.14)
	gm.roughness = 1.0
	ground.material_override = gm
	world.add_child(ground)
	var road := MeshInstance3D.new()
	var rm := PlaneMesh.new()
	rm.size = Vector2(8, 6000)
	road.mesh = rm
	road.position = Vector3(0, 0.03, 0)
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Color(0.16, 0.16, 0.17)
	rmat.roughness = 0.85
	road.material_override = rmat
	world.add_child(road)
	var line := MeshInstance3D.new()
	var lm := PlaneMesh.new()
	lm.size = Vector2(0.15, 6000)
	line.mesh = lm
	line.position = Vector3(0, 0.04, 0)
	var lmat := StandardMaterial3D.new()
	lmat.albedo_color = Color(0.8, 0.8, 0.75)
	line.material_override = lmat
	world.add_child(line)
	cam = Camera3D.new()
	cam.fov = 62.0
	cam.far = 4000.0
	world.add_child(cam)
	trees = Node3D.new()
	world.add_child(trees)
	old_mat = StandardMaterial3D.new()
	old_mat.vertex_color_use_as_albedo = true
	old_mat.roughness = 1.0
	old_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	old_mesh = _old_pine()


func _light(kind: String) -> void:
	if kind == "mist":
		env.fog_enabled = true
		env.fog_light_color = Color(0.66, 0.7, 0.74)
		env.fog_density = 0.014
		env.fog_sky_affect = 0.9
		sun.light_energy = 0.55
		sun.light_color = Color(0.92, 0.93, 0.95)
		sun.rotation_degrees = Vector3(-38, 150, 0)
		env.ambient_light_energy = 1.0
	else:
		env.fog_enabled = false
		sun.light_energy = 1.7
		sun.light_color = Color(1.0, 0.88, 0.72)
		sun.rotation_degrees = Vector3(-24, 125, 0)
		env.ambient_light_energy = 0.75


func _clear() -> void:
	for c in trees.get_children():
		c.queue_free()
	await process_frame


func _snap(name: String) -> Image:
	for k in 4:
		await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	img.save_png(out.path_join("%s_%s.png" % [tag, name]))
	return img


## A row of trees on an arc at distance d, looking along -z: new trees then the old cone.
func _row(d: float, old: bool) -> void:
	var names := ["tall", "slender", "worn", "young"]
	var sp := maxf(5.0, d * 0.16)
	var step := sp / d
	var rows: Array = []
	for k in 4:
		var ang := (k - 1.5) * step
		var p := Vector3(sin(ang) * d, 0, -cos(ang) * d)
		rows.append([p.x + 1.8, 0.0, p.z, 0.4 + k * 1.3, 1.0, k])
	if old:
		_old_add(rows, 2.0)
	else:
		Pines.add_wood(trees, rows, phone, 50.0)


func _old_add(rows: Array, scale: float) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = old_mesh
	mm.instance_count = rows.size()
	for k in rows.size():
		var r: Array = rows[k]
		mm.set_instance_transform(k, Transform3D(Basis(Vector3.UP, float(r[3])).scaled(Vector3.ONE * float(r[4]) * scale), Vector3(r[0], r[1], r[2])))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = old_mat
	trees.add_child(mi)


func _wood_rows(n: int, xmax: float, z0: float, z1: float, seed: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var rows: Array = []
	while rows.size() < n:
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var x := side * (6.5 + pow(rng.randf(), 1.6) * (xmax - 6.5))
		var z := rng.randf_range(z0, z1)
		var u := rng.randf()
		var t := 0 if u < 0.55 else (1 if u < 0.75 else (2 if u < 0.87 else 3))
		rows.append([x, 0.0, z, rng.randf() * TAU, rng.randf_range(0.8, 1.12), t])
	return rows


func _shots() -> void:
	var dists := [8.0, 25.0, 60.0, 150.0, 400.0]
	for lt in ["sun", "mist"]:
		_light(lt)
		var pics: Array = []
		for d: float in dists:
			var pitch := 24.0 if d < 10.0 else (12.0 if d < 30.0 else (4.0 if d < 100.0 else 1.0))
			cam.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(pitch), 0, 0)), Vector3(1.8, 1.2, 0))
			cam.fov = 62.0
			for old in [false, true]:
				await _clear()
				_row(d, old)
				pics.append(await _snap("%s_d%d_%s" % [lt, int(d), "old" if old else "new"]))
		_sheet(pics, 2, "%s_rows_sheet" % lt)
		# the wood of 300 beside the road
		cam.fov = 62.0
		cam.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(2.0), deg_to_rad(-12.0), 0)), Vector3(1.8, 1.2, 0))
		var rows := _wood_rows(300, 90.0, -420.0, 10.0, 7)
		var wp: Array = []
		await _clear()
		Pines.add_wood(trees, rows, phone, 50.0)
		wp.append(await _snap("%s_wood300_new" % lt))
		cam.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(4.0), deg_to_rad(-70.0), 0)), Vector3(1.8, 1.2, -60))
		wp.append(await _snap("%s_wood300_side_new" % lt))
		await _clear()
		_old_add(rows, 2.0)
		cam.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(2.0), deg_to_rad(-12.0), 0)), Vector3(1.8, 1.2, 0))
		wp.append(await _snap("%s_wood300_old" % lt))
		cam.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(4.0), deg_to_rad(-70.0), 0)), Vector3(1.8, 1.2, -60))
		wp.append(await _snap("%s_wood300_side_old" % lt))
		_sheet(wp, 2, "%s_wood_sheet" % lt)
	# the levels of each tree side by side at 30 m (near, mid, far, phone), sun
	_light("sun")
	await _clear()
	cam.fov = 40.0
	cam.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(14.0), 0, 0)), Vector3(0, 1.2, 0))
	var lv := ["near", "mid", "far", "phone"]
	var names := ["tall", "slender", "worn", "young"]
	var lp: Array = []
	for n: String in names:
		await _clear()
		var hgt: float = float(Pines.HEIGHT[n])
		var dd := hgt * 2.2 + 6.0
		for k in 4:
			var mi := MeshInstance3D.new()
			mi.mesh = Pines.mesh(n, lv[k])
			mi.material_override = Pines.material(lv[k] == "phone")
			mi.position = Vector3((k - 1.5) * hgt * 0.42, 0, -dd)
			trees.add_child(mi)
		cam.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(16.0), 0, 0)), Vector3(0, 1.2, 0))
		lp.append(await _snap("levels_%s" % n))
	_sheet(lp, 2, "levels_sheet")


func _sheet(pics: Array, cols: int, name: String) -> void:
	var w: int = pics[0].get_width() / 2
	var h: int = pics[0].get_height() / 2
	var rows := ceili(float(pics.size()) / cols)
	var sheet := Image.create(w * cols, h * rows, false, Image.FORMAT_RGB8)
	for k in pics.size():
		var im: Image = pics[k].duplicate()
		im.convert(Image.FORMAT_RGB8)
		im.resize(w, h, Image.INTERPOLATE_BILINEAR)
		sheet.blit_rect(im, Rect2i(0, 0, w, h), Vector2i((k % cols) * w, (k / cols) * h))
	sheet.save_png(out.path_join("%s_%s.png" % [tag, name]))


func _measure(frames: int) -> Array:
	var vp := root.get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	for k in 60:
		await process_frame
	var t0 := Time.get_ticks_usec()
	var gpu := 0.0
	var cpu := 0.0
	for k in frames:
		await process_frame
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp)
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0 / frames
	return [ms, gpu / frames, cpu / frames]


func _perf() -> void:
	_light("sun")
	cam.fov = 62.0
	cam.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(2.0), deg_to_rad(-10.0), 0)), Vector3(1.8, 1.2, 0))
	var rows := _wood_rows(2000, 420.0, -1400.0, 250.0, 11)
	var cnt := {"near": 0, "mid": 0, "far": 0}
	for r: Array in rows:
		var dist := Vector2(r[0] - 1.8, r[2]).length()
		cnt["near" if dist < 60.0 else ("mid" if dist < 200.0 else "far")] += 1
	await _clear()
	var nodes: Array = Pines.add_wood(trees, rows, phone, 50.0, not OS.get_cmdline_user_args().has("noshadow"))
	await _snap("perf_view")
	var with_w := await _measure(300)
	trees.visible = false
	var without := await _measure(300)
	trees.visible = true
	var size := root.get_viewport().get_visible_rect().size
	var line := "PERF %s %dx%d phone=%s trees=2000 by distance %s nodes=%d | with wood: frame %.2f ms, gpu %.2f ms, render cpu %.2f ms | without: frame %.2f ms, gpu %.2f ms, render cpu %.2f ms | draws with %d" % [
		tag, size.x, size.y, phone, JSON.stringify(cnt), nodes.size(), with_w[0], with_w[1], with_w[2], without[0], without[1], without[2],
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)]
	print(line)
	var f := FileAccess.open(out.path_join("%s_perf.txt" % tag), FileAccess.WRITE)
	f.store_line(line)
	# primitives in frame, with the wood
	await process_frame
	f.store_line("primitives in frame: %d" % RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))


## The old Terrace pine (flora.gd's _pine): a trunk and three stacked six sided cones.
func _old_pine() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_cone(st, 0.22, 0.0, 2.2, 6, Color(0.27, 0.19, 0.12), Color(0.22, 0.15, 0.1))
	for t: Array in [[2.9, 1.6, 5.4], [2.3, 4.0, 7.6], [1.5, 6.2, 10.0]]:
		_cone(st, t[0], t[1], t[2], 6, Color(0.1, 0.19, 0.11), Color(0.2, 0.3, 0.16))
	st.generate_normals()
	return st.commit()


func _cone(st: SurfaceTool, r: float, y0: float, y1: float, n: int, base: Color, tip: Color) -> void:
	for k in n:
		var a0 := TAU * k / n
		var a1 := TAU * (k + 1) / n
		st.set_color(base)
		st.add_vertex(Vector3(cos(a0) * r, y0, sin(a0) * r))
		st.set_color(tip)
		st.add_vertex(Vector3(0.0, y1, 0.0))
		st.set_color(base)
		st.add_vertex(Vector3(cos(a1) * r, y0, sin(a1) * r))


## key=value args: shader=<abs path> swaps the shader code; any other key sets a shader parameter on
## both pine materials (in memory only).
func _overrides(a: Array) -> void:
	for arg: String in a:
		if not "=" in arg:
			continue
		var kv := arg.split("=")
		for ph in [false, true]:
			var m: ShaderMaterial = Pines.material(ph)
			if kv[0] == "shader":
				var sh := Shader.new()
				sh.code = FileAccess.get_file_as_string(kv[1])
				m.shader = sh
			else:
				m.set_shader_parameter(kv[0], float(kv[1]))


func _wood_only() -> void:
	for lt in ["sun", "mist"]:
		_light(lt)
		var rows := _wood_rows(300, 90.0, -420.0, 10.0, 7)
		var wp: Array = []
		await _clear()
		Pines.add_wood(trees, rows, phone, 50.0)
		cam.fov = 62.0
		cam.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(2.0), deg_to_rad(-12.0), 0)), Vector3(1.8, 1.2, 0))
		wp.append(await _snap("%s_wood300_new" % lt))
		cam.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(4.0), deg_to_rad(-70.0), 0)), Vector3(1.8, 1.2, -60))
		wp.append(await _snap("%s_wood300_side_new" % lt))
		_sheet(wp, 2, "%s_woodonly_sheet" % lt)


## A slow drive toward the four trees: a frame every 2 m from 80 to 40 m and from 220 to 180 m
## (the swaps are at 60 and 200 m: frame 11 of 21 in each strip). The trees stand on an arc at that
## distance; the camera keeps them the same size on screen, so only the level changes.
func _drive() -> void:
	_light("sun")
	for band in [[80.0, 40.0, "near_mid"], [220.0, 180.0, "mid_far"]]:
		var pics: Array = []
		var d: float = band[0]
		while d >= band[1] - 0.01:
			await _clear()
			var rows: Array = []
			for k in 4:
				var ang := (k - 1.5) * 7.0 / d
				rows.append([1.8 + sin(ang) * d, 0.0, -cos(ang) * d, 0.4 + k * 1.3, 1.0, k])
			Pines.add_wood(trees, rows, phone, 50.0, not OS.get_cmdline_user_args().has("noshadow"))
			cam.fov = rad_to_deg(2.0 * atan(15.0 / d))
			cam.transform = Transform3D(Basis(), Vector3(1.8, 1.2, 0)).looking_at(Vector3(1.8, 10.0, -d), Vector3.UP)
			pics.append(await _snap("drive_%s_%03d" % [band[2], int(d)]))
			d -= 2.0
		_sheet_small(pics, 7, "drive_%s_sheet" % band[2])


func _sheet_small(pics: Array, cols: int, name: String) -> void:
	# crop the middle of each frame so the trees stay large
	var cw: int = pics[0].get_width() / 2
	var ch: int = pics[0].get_height()
	var w := cw / 2
	var h := ch / 2
	var rows := ceili(float(pics.size()) / cols)
	var sheet := Image.create(w * cols, h * rows, false, Image.FORMAT_RGB8)
	for k in pics.size():
		var im: Image = pics[k].get_region(Rect2i(pics[k].get_width() / 4, 0, cw, ch))
		im.convert(Image.FORMAT_RGB8)
		im.resize(w, h, Image.INTERPOLATE_BILINEAR)
		sheet.blit_rect(im, Rect2i(0, 0, w, h), Vector2i((k % cols) * w, (k / cols) * h))
	sheet.save_png(out.path_join("%s_%s.png" % [tag, name]))
