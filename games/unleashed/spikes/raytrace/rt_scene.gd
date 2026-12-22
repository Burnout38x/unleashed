extends Node
## Ray tracing spike scene and benchmark. Builds a wet road, a car sized glossy object
## and a few boxes inside a fixed size SubViewport, optionally adds the ray traced
## reflections pass (rt_pass.gd) and/or the engine's best non ray traced settings,
## measures GPU and CPU time with RenderingServer.viewport_get_measured_render_time_*,
## saves a screenshot and quits.
##
## Usage (user args after "--"):
##   res=1080|2160   look=base|high   rt=off|sw|hw   debug=0..3   out=<png name>
##   frames=<n samples>   warmup=<n>
## Example:
##   Godot --path <project> res://games/unleashed/spikes/raytrace/rt_scene.tscn -- res=1080 look=high rt=sw

const RTPass := preload("res://games/unleashed/spikes/raytrace/rt_pass.gd")
const OUT_DIR := "res://games/unleashed/spikes/raytrace/shots/"

var cfg := {"res": "1080", "look": "base", "rt": "off", "debug": "0", "out": "", "frames": "240", "warmup": "180", "repeat": "1", "drop": ""}
var sv: SubViewport
var cam: Camera3D
var car: Node3D
var sun: DirectionalLight3D
var env: Environment
var effect: RTPass
var traced: Array[MeshInstance3D] = []
var mesh_cache := {} # Mesh -> [PackedVector3Array vertices, PackedInt32Array indices]
var frame := 0
var gpu_ms: Array[float] = []
var cpu_ms: Array[float] = []
var wall_ms: Array[float] = []
var last_tick := 0
var drawn_at_start := 0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() == 2:
			cfg[kv[0]] = kv[1]
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	get_window().size = Vector2i(960, 540)
	# macOS stops drawing occluded windows; keep the window on top so every frame renders.
	get_window().always_on_top = true
	get_window().position = Vector2i(40, 40)
	get_window().grab_focus()
	var size := Vector2i(1920, 1080) if cfg.res == "1080" else Vector2i(3840, 2160)
	sv = SubViewport.new()
	sv.size = size
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(sv)
	var tr := TextureRect.new()
	tr.texture = sv.get_texture()
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(tr)
	_build_world()
	RenderingServer.viewport_set_measure_render_time(sv.get_viewport_rid(), true)
	if cfg.rt != "off":
		effect = RTPass.new(cfg.rt)
		effect.debug_view = int(cfg.debug)
		effect.repeat = int(cfg.repeat)
		var comp := Compositor.new()
		comp.compositor_effects = [effect]
		cam.compositor = comp
		if cfg.rt == "hw":
			_send_hw_meshes()
	print("RT_SCENE start cfg=", cfg, " device=", RenderingServer.get_video_adapter_name(), " api=", RenderingServer.get_video_adapter_api_version())

func _mat(color: Color, rough: float, metal := 0.0, clearcoat := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	if clearcoat > 0.0:
		m.clearcoat_enabled = true
		m.clearcoat = clearcoat
		m.clearcoat_roughness = 0.05
	return m

func _add_mesh(parent: Node, mesh: Mesh, mat: Material, pos: Vector3, rot_deg := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	traced.append(mi)
	return mi

func _box(sz: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = sz
	return b

func _build_world() -> void:
	var world := Node3D.new()
	sv.add_child(world)
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var psky := ProceduralSkyMaterial.new()
	sky.sky_material = psky
	env.sky = sky
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-32, 35, 0)
	sun.shadow_enabled = true
	sun.light_energy = 1.2
	world.add_child(sun)

	# Wet road: dark, very smooth dielectric.
	var plane := PlaneMesh.new()
	plane.size = Vector2(80, 80)
	_add_mesh(world, plane, _mat(Color(0.05, 0.05, 0.055), 0.06), Vector3.ZERO)
	# Lane markings (rough white strips) so the reflection has something to show.
	for i in 6:
		_add_mesh(world, _box(Vector3(0.25, 0.01, 3.0)), _mat(Color(0.9, 0.9, 0.85), 0.7), Vector3(-3.0, 0.005, -18 + i * 6.0))

	# Car sized glossy object: body, cabin, four wheels. Paint with clear coat.
	car = Node3D.new()
	car.position = Vector3(0, 0, 0)
	world.add_child(car)
	var paint := _mat(Color(0.6, 0.02, 0.02), 0.12, 0.3, 1.0)
	_add_mesh(car, _box(Vector3(1.9, 0.75, 4.5)), paint, Vector3(0, 0.65, 0))
	_add_mesh(car, _box(Vector3(1.6, 0.55, 2.3)), _mat(Color(0.05, 0.06, 0.08), 0.05, 0.0), Vector3(0, 1.3, -0.2))
	var wheel := CylinderMesh.new()
	wheel.top_radius = 0.36
	wheel.bottom_radius = 0.36
	wheel.height = 0.28
	wheel.radial_segments = 20
	wheel.rings = 1
	var tyre := _mat(Color(0.03, 0.03, 0.03), 0.8)
	for x in [-0.95, 0.95]:
		for z in [-1.45, 1.45]:
			_add_mesh(car, wheel, tyre, Vector3(x, 0.36, z), Vector3(0, 0, 90))

	# A few boxes and pillars, some behind and beside the camera (off screen for SSR).
	var cols := [Color(0.9, 0.6, 0.1), Color(0.1, 0.4, 0.9), Color(0.2, 0.8, 0.3), Color(0.85, 0.85, 0.85), Color(0.9, 0.2, 0.6)]
	var spots := [Vector3(-5, 1, -6), Vector3(5, 1.5, -9), Vector3(-6, 2.5, 4), Vector3(4, 1, 10), Vector3(8, 3, -2)]
	var sizes := [Vector3(2, 2, 2), Vector3(2, 3, 2), Vector3(1.5, 5, 1.5), Vector3(3, 2, 3), Vector3(1, 6, 1)]
	for i in spots.size():
		_add_mesh(world, _box(sizes[i]), _mat(cols[i], 0.5), spots[i])

	cam = Camera3D.new()
	cam.position = Vector3(3.2, 1.4, 7.5)
	cam.fov = 60
	world.add_child(cam)
	cam.look_at(Vector3(-0.5, 0.6, -2), Vector3.UP)

	if cfg.look == "high":
		_apply_high()

func _apply_high() -> void:
	# The engine's best non ray traced path for this scene.
	env.sdfgi_enabled = true
	env.sdfgi_use_occlusion = true
	env.sdfgi_cascades = 4
	env.ssr_enabled = true
	env.ssr_max_steps = 128
	env.ssr_fade_in = 0.15
	env.ssr_fade_out = 2.0
	env.ssr_depth_tolerance = 0.2
	env.ssao_enabled = true
	env.ssil_enabled = true
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.01
	env.glow_enabled = true
	sun.light_angular_distance = 0.5 # soft (PCSS) sun shadows
	sun.shadow_blur = 1.0
	sun.shadow_contact_shadows_allow = true
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_ULTRA)
	RenderingServer.directional_shadow_atlas_set_size(8192, true)
	RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_HIGH, false, 0.5, 2, 50, 300)
	RenderingServer.environment_set_ssil_quality(RenderingServer.ENV_SSIL_QUALITY_HIGH, false, 0.5, 4, 50, 300)
	# Benchmark only: drop=<a,b> switches single features off again to price each one.
	var drop: PackedStringArray = String(cfg.drop).split(",", false)
	if "sdfgi" in drop: env.sdfgi_enabled = false
	if "ssr" in drop: env.ssr_enabled = false
	if "ssao" in drop: env.ssao_enabled = false
	if "ssil" in drop: env.ssil_enabled = false
	if "fog" in drop: env.volumetric_fog_enabled = false
	if "soft" in drop:
		sun.light_angular_distance = 0.0
		RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)
	if "probe" in drop: return
	var probe := ReflectionProbe.new()
	probe.size = Vector3(40, 16, 40)
	probe.position = Vector3(0, 2, 0)
	probe.box_projection = true
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	sv.get_child(0).add_child(probe)

func _mesh_data(mesh: Mesh) -> Array:
	if mesh_cache.has(mesh):
		return mesh_cache[mesh]
	var arr := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	if idx.is_empty():
		idx.resize(verts.size())
		for i in verts.size():
			idx[i] = i
	mesh_cache[mesh] = [verts, idx]
	return mesh_cache[mesh]

func _send_hw_meshes() -> void:
	var meshes: Array = []
	var mesh_index := {}
	var mesh_of_instance := PackedInt32Array()
	for mi in traced:
		if not mesh_index.has(mi.mesh):
			var d := _mesh_data(mi.mesh)
			mesh_index[mi.mesh] = meshes.size()
			meshes.append({"vertices": d[0], "indices": d[1]})
		mesh_of_instance.append(mesh_index[mi.mesh])
	effect.set_hw_meshes(meshes, mesh_of_instance)

func _push_geometry() -> void:
	# World space triangles + per instance AABB and material constants, every frame
	# (this is how moving rigid objects stay correct in the software path).
	var tris := PackedFloat32Array()
	var insts := PackedFloat32Array()
	var transforms: Array[Transform3D] = []
	var tri_total := 0
	for mi in traced:
		var xf := mi.global_transform
		transforms.append(xf)
		var d := _mesh_data(mi.mesh)
		var verts: PackedVector3Array = d[0]
		var idx: PackedInt32Array = d[1]
		var start := tri_total
		var bmin := Vector3(INF, INF, INF)
		var bmax := -bmin
		var wv := PackedVector3Array()
		wv.resize(verts.size())
		for i in verts.size():
			wv[i] = xf * verts[i]
			bmin = bmin.min(wv[i])
			bmax = bmax.max(wv[i])
		for t in range(0, idx.size(), 3):
			var a := wv[idx[t]]
			var b := wv[idx[t + 1]]
			var c := wv[idx[t + 2]]
			var e1 := b - a
			var e2 := c - a
			tris.append_array([a.x, a.y, a.z, 0.0, e1.x, e1.y, e1.z, 0.0, e2.x, e2.y, e2.z, 0.0])
			tri_total += 1
		var m := mi.material_override as StandardMaterial3D
		var pad := Vector3(0.01, 0.01, 0.01)
		bmin -= pad
		bmax += pad
		insts.append_array([bmin.x, bmin.y, bmin.z, float(start), bmax.x, bmax.y, bmax.z, float(tri_total - start)])
		insts.append_array([m.albedo_color.r, m.albedo_color.g, m.albedo_color.b, m.metallic])
		var em := m.emission if m.emission_enabled else Color(0, 0, 0)
		insts.append_array([em.r, em.g, em.b, m.roughness])
	var to_sun := sun.global_transform.basis.z.normalized()
	var sc := sun.light_color * sun.light_energy
	var amb := Color(0.25, 0.3, 0.38) # approximate sky ambient for hit shading
	effect.set_scene(tris.to_byte_array(), tri_total, insts.to_byte_array(), traced.size(), to_sun, sc, amb, transforms)

func _process(_delta: float) -> void:
	frame += 1
	# Deterministic motion (frame based) so "on" and "off" screenshots match.
	car.rotation.y = deg_to_rad(20.0 + 10.0 * sin(frame * 0.01))
	if effect:
		_push_geometry()
	var now := Time.get_ticks_usec()
	var warm := int(cfg.warmup)
	if frame == warm:
		drawn_at_start = Engine.get_frames_drawn()
	if frame > warm:
		gpu_ms.append(RenderingServer.viewport_get_measured_render_time_gpu(sv.get_viewport_rid()))
		cpu_ms.append(RenderingServer.viewport_get_measured_render_time_cpu(sv.get_viewport_rid()))
		wall_ms.append((now - last_tick) / 1000.0)
	last_tick = now
	if frame == warm + int(cfg.frames):
		_finish()

func _median(a: Array[float]) -> float:
	var s := a.duplicate()
	s.sort()
	return s[s.size() / 2]

func _finish() -> void:
	var status: String = effect.status if effect else "no pass"
	var tri_count := 0
	for mi in traced:
		tri_count += _mesh_data(mi.mesh)[1].size() / 3
	print("RT_RESULT res=%s look=%s drop=%s rt=%s repeat=%s gpu_ms_median=%.2f gpu_ms_mean=%.2f cpu_ms_median=%.2f wall_ms_median=%.2f samples=%d frames_drawn=%d triangles=%d status=%s" % [
		cfg.res, cfg.look, cfg.drop, cfg.rt, cfg.repeat, _median(gpu_ms), _mean(gpu_ms), _median(cpu_ms), _median(wall_ms), gpu_ms.size(), Engine.get_frames_drawn() - drawn_at_start, tri_count, status])
	var name: String = cfg.out if cfg.out != "" else "%s_%s_%s.png" % [cfg.res, cfg.look, cfg.rt]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var img := sv.get_texture().get_image()
	img.save_png(OUT_DIR + name)
	print("RT_SHOT ", OUT_DIR + name)
	get_tree().quit()

func _mean(a: Array[float]) -> float:
	var t := 0.0
	for x in a:
		t += x
	return t / maxf(a.size(), 1)
