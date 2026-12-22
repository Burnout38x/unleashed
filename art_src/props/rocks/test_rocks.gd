extends SceneTree
## Rock kit bench, with a window:
##   Godot --resolution 1280x720 --path <U> [--rendering-method gl_compatibility] --script <this> -- <out> <tag> [phone]
const DIR := "res://games/unleashed/tracks/shared/rocks/"
const OLD := "res://build-terrace/r8_cuts_high_sheet.png"

var out := ""
var tag := ""
var phone := false
var world: Node3D
var cam: Camera3D
var env: Environment


func _initialize() -> void:
	_run.call_deferred()


func _mesh(n: String, lv := "near") -> Mesh:
	var l := "phone" if phone else lv
	return load(DIR + "%s_%s.res" % [n, l])


func _put(m: Mesh, pos: Vector3, yaw := 0.0, s := 1.0) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.transform = Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s), pos)
	world.add_child(mi)


func _box(size: Vector3, pos: Vector3, c: Color, rot := Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 1.0
	mi.material_override = m
	mi.position = pos
	mi.rotation = rot
	world.add_child(mi)


func _run() -> void:
	var a := OS.get_cmdline_user_args()
	out = a[0]
	tag = a[1]
	phone = a.size() > 2 and a[2] == "phone"
	DirAccess.make_dir_recursive_absolute(out)
	world = Node3D.new()
	root.add_child(world)
	env = Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.32, 0.45, 0.66)
	sm.sky_horizon_color = Color(0.7, 0.74, 0.76)
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.45
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 6.0
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 200.0
	sun.light_energy = 1.7
	sun.light_color = Color(1.0, 0.88, 0.72)
	sun.rotation_degrees = Vector3(-32, -70, 0)
	world.add_child(sun)
	# the gallery: 60 m along +x, walls at z = -6 and +6, ceiling at 6 m, mouths at both ends
	var order := [1, 2, 3, 2, 1, 3, 1, 3, 2, 1]
	for k in 10:
		var x0 := k * 6.0
		_put(_mesh("wall_%d" % order[k]), Vector3(x0, 0, -6.0))
		_put(_mesh("wall_%d" % order[(k + 4) % 10]), Vector3(x0 + 6.0, 0, 6.0), PI)
		_put(_mesh("ceiling"), Vector3(x0, 0, 0))
	_put(_mesh("mouth"), Vector3(0, 0, 0))
	_put(_mesh("mouth"), Vector3(60, 0, 0), PI)
	# road, verges, roof slab, hill above
	_box(Vector3(400, 0.2, 12), Vector3(0, -0.1, 0), Color(0.15, 0.15, 0.16))
	_box(Vector3(400, 0.2, 400), Vector3(0, -0.3, 0), Color(0.21, 0.23, 0.14))
	_box(Vector3(60, 0.7, 14.2), Vector3(30, 6.95, 0), Color(0.25, 0.25, 0.25))
	for sd in [1.0, -1.0]:
		_box(Vector3(58, 16, 40), Vector3(30, 6.0, sd * (7.6 + 20.0)), Color(0.22, 0.25, 0.14))
	_box(Vector3(58, 8, 56), Vector3(30, 13.2, 0), Color(0.22, 0.25, 0.14))
	# lamps every 12 m
	for k in 5:
		var l := OmniLight3D.new()
		l.position = Vector3(6.0 + k * 12.0, 4.8, 0)
		l.light_color = Color(1.0, 0.82, 0.58)
		l.light_energy = 3.0
		l.omni_range = 16.0
		l.shadow_enabled = false
		world.add_child(l)
	# a slope outside the entry with boulders and outcrops sitting in it
	var th := deg_to_rad(22.0)
	var nrm := Vector3(0, cos(th), sin(th))
	var sp := Vector3(-40, 15.0 * tan(th), -23.0)
	_box(Vector3(60, 0.4, 34), sp - nrm * 0.2, Color(0.23, 0.25, 0.15), Vector3(th, 0, 0))
	var rocks := [["outcrop_1", Vector3(-48, 0, -14), 0.4, 1.0], ["outcrop_2", Vector3(-28, 0, -24), 2.2, 1.0],
		["boulder_5", Vector3(-38, 0, -12), 1.0, 1.0], ["boulder_4", Vector3(-55, 0, -10), 0.3, 1.0],
		["boulder_3", Vector3(-30, 0, -10.5), 2.0, 1.0], ["boulder_2", Vector3(-44, 0, -9.2), 0.7, 1.0],
		["boulder_1", Vector3(-35, 0, -8.6), 1.4, 1.0], ["boulder_2", Vector3(-22, 0, -9.0), 2.9, 1.0],
		["boulder_1", Vector3(-51, 0, -8.8), 0.2, 1.0]]
	for r: Array in rocks:
		var p: Vector3 = r[1]
		# on the slope plane: height rises with -z beyond the verge at z = -8
		p.y = max(0.0, (-8.0 - p.z) * tan(th))
		_put(_mesh(r[0]), p, r[2], r[3])
	cam = Camera3D.new()
	cam.fov = 62.0
	cam.far = 2000.0
	world.add_child(cam)
	var shots := [
		["gallery_in", Vector3(14, 2.1, 1.8), Vector3(40, 1.6, 0.5)],
		["gallery_wall", Vector3(24, 2.1, 3.0), Vector3(32, 2.5, -6.0)],
		["gallery_exit", Vector3(38, 2.1, -1.8), Vector3(70, 2.0, 0)],
		["mouth_out", Vector3(-26, 2.1, 1.8), Vector3(0, 3.5, 0)],
		["mouth_close", Vector3(-9, 2.1, 3.5), Vector3(0, 4.0, -4.0)],
		["boulders", Vector3(-30, 2.1, 0.0), Vector3(-42, 1.5, -14)],
	]
	var pics: Array = []
	for s: Array in shots:
		cam.transform = Transform3D(Basis(), s[1]).looking_at(s[2], Vector3.UP)
		for k in 5:
			await RenderingServer.frame_post_draw
		var img := root.get_viewport().get_texture().get_image()
		img.save_png(out.path_join("%s_%s.png" % [tag, s[0]]))
		pics.append(img)
	# the old pictures 2 to 4 for comparison
	var old := Image.load_from_file(ProjectSettings.globalize_path(OLD))
	if old:
		for r in [Rect2i(640, 0, 640, 360), Rect2i(0, 364, 640, 360), Rect2i(640, 364, 640, 360)]:
			pics.append(old.get_region(r))
	var w := 640
	var h := 360
	var sheet := Image.create(w * 2, h * ceili(pics.size() / 2.0), false, Image.FORMAT_RGB8)
	for k in pics.size():
		var im: Image = pics[k].duplicate()
		im.convert(Image.FORMAT_RGB8)
		im.resize(w, h, Image.INTERPOLATE_BILINEAR)
		sheet.blit_rect(im, Rect2i(0, 0, w, h), Vector2i((k % 2) * w, (k / 2) * h))
	sheet.save_png(out.path_join("%s_rocks_sheet.png" % tag))
	quit()
