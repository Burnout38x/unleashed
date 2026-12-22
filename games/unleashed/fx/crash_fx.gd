extends RefCounted
## Crash effects (S7): sparks, smoke, glass and debris, as one shot particle
## bursts on the graphics card. Sized by the graphics tier and halved for cars
## that are not a camera's car (DESIGN.md section 10, opponent table); every
## burst frees itself when it has played. Particles follow the engine's time
## scale, so they hang in the air during the slow motion of a wreck.
##
##   CrashFx.burst(parent, point, normal, tangent, strength, {tier, camera, paint, glass, hover, dust})
##       -> Array of the emitters made (GPUParticles3D, OmniLight3D for the flash)
##   CrashFx.counts(tier, strength, camera) -> {sparks, smoke, glass, debris}
## Sparks fly along the scrape (tangent) and off the surface (normal); smoke
## and dust roll from the contact and rise; glass only when `glass` is true;
## the impact flash only at High and above.

const COUNTS := {
	"low": {"sparks": 24, "smoke": 8, "glass": 12, "debris": 8},
	"medium": {"sparks": 48, "smoke": 14, "glass": 24, "debris": 14},
	"high": {"sparks": 110, "smoke": 28, "glass": 48, "debris": 26},
	"ultra": {"sparks": 150, "smoke": 36, "glass": 64, "debris": 34},
	"apex": {"sparks": 200, "smoke": 48, "glass": 80, "debris": 44},
}
const SMOKE_SHADER := "res://games/unleashed/fx/smoke.gdshader"

static var _meshes := {}
static var _mats := {}
## Emitters made since the last clear (tests).
static var made := 0


static func counts(tier: String, strength: float, camera: bool) -> Dictionary:
	var base: Dictionary = COUNTS.get(tier, COUNTS["high"])
	var k := clampf(strength / 22.0, 0.25, 1.4) * (1.0 if camera else 0.5)
	var out := {}
	for key: String in base:
		out[key] = maxi(2, int(round(float(base[key]) * k)))
	return out


static func burst(parent: Node, point: Vector3, normal: Vector3, tangent: Vector3, strength: float, opts: Dictionary = {}) -> Array:
	var tier := str(opts.get("tier", "high"))
	var camera := bool(opts.get("camera", true))
	var c := counts(tier, strength, camera)
	var out: Array = []
	var n := normal.normalized() if normal.length() > 0.01 else Vector3.UP
	var t := tangent.normalized() if tangent.length() > 0.01 else n.cross(Vector3.UP).normalized()
	if t.length() < 0.01:
		t = Vector3.RIGHT
	if strength >= 3.0:
		out.append(_sparks(parent, point, n, t, strength, int(c["sparks"])))
	if strength >= 6.0:
		var sm := _smoke(parent, point, n, strength, int(c["smoke"]), bool(opts.get("dust", false)))
		# phones (Low): no turbulence noise per particle
		if tier == "low":
			(sm.process_material as ParticleProcessMaterial).turbulence_enabled = false
		out.append(sm)
	if strength >= 8.0:
		out.append(_debris(parent, point, n, t, strength, int(c["debris"]), opts.get("paint", Color(0.5, 0.5, 0.5)) as Color))
	if bool(opts.get("glass", false)):
		out.append(_glass(parent, point, n, strength, int(c["glass"])))
	if strength >= 8.0 and tier in ["high", "ultra", "apex"] and camera:
		out.append(_flash(parent, point + n * 0.3, strength))
	made += out.size()
	return out


static func _emitter(parent: Node, point: Vector3, n: Vector3, amount: int, life: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "CrashFx"
	p.add_to_group("crash_fx")
	p.amount = maxi(1, amount)
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = 0.92
	p.randomness = 0.6
	p.fixed_fps = 0
	p.interpolate = true
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-8, -3, -8), Vector3(16, 10, 16))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	p.global_position = point
	# local +Y along the surface normal, so "direction" is off the surface
	var up := n
	var side := up.cross(Vector3.FORWARD)
	if side.length() < 0.1:
		side = up.cross(Vector3.RIGHT)
	side = side.normalized()
	p.global_basis = Basis(side, up, side.cross(up).normalized()).orthonormalized()
	p.emitting = true
	p.finished.connect(p.queue_free)
	# fallback in case finished never comes (a paused or hidden emitter)
	var timer := parent.get_tree().create_timer(life * 4.0 + 2.0, true, false, false)
	timer.timeout.connect(p.queue_free)   # dropped by itself when the race ends first
	return p


static func _sparks(parent: Node, point: Vector3, n: Vector3, t: Vector3, strength: float, amount: int) -> GPUParticles3D:
	var p := _emitter(parent, point, n, amount, 0.42)
	var m := ParticleProcessMaterial.new()
	# throw along the scrape and up off the surface
	var local_t := p.global_basis.inverse() * t
	m.direction = (Vector3.UP * 0.55 + local_t).normalized()
	m.spread = 38.0
	m.initial_velocity_min = 5.0 + strength * 0.15
	m.initial_velocity_max = 9.0 + strength * 0.45
	m.gravity = Vector3(0, -9.8, 0)
	m.damping_min = 1.0
	m.damping_max = 3.0
	m.scale_min = 0.6
	m.scale_max = 1.3
	m.particle_flag_align_y = true
	m.color_ramp = _ramp([Color(1.0, 0.9, 0.62, 1.0), Color(1.0, 0.6, 0.18, 1.0), Color(0.85, 0.22, 0.03, 0.7), Color(0.35, 0.05, 0.0, 0.0)],
			[0.0, 0.2, 0.65, 1.0])
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	m.emission_sphere_radius = 0.08
	p.process_material = m
	p.draw_pass_1 = _streak_mesh()
	p.material_override = _spark_material()
	return p


static func _smoke(parent: Node, point: Vector3, n: Vector3, strength: float, amount: int, dust: bool) -> GPUParticles3D:
	# a heavy hit leaves a cloud that hangs: longer life, slow rise, churning
	var p := _emitter(parent, point, n, amount, 2.8 + clampf(strength - 10.0, 0.0, 20.0) * 0.12)
	p.explosiveness = 0.6
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3.UP
	m.spread = 80.0
	m.initial_velocity_min = 0.8
	m.initial_velocity_max = 2.0 + strength * 0.07
	m.gravity = p.global_basis.inverse() * Vector3(0, 0.25, 0)
	m.damping_min = 1.2
	m.damping_max = 2.2
	m.turbulence_enabled = true
	m.turbulence_noise_strength = 1.4
	m.turbulence_noise_scale = 3.5
	m.turbulence_noise_speed_random = 0.4
	m.turbulence_influence_min = 0.06
	m.turbulence_influence_max = 0.16
	m.scale_min = 0.9 + strength * 0.05
	m.scale_max = 1.6 + strength * 0.09
	m.scale_curve = _curve_tex([Vector2(0, 0.35), Vector2(0.3, 0.8), Vector2(1, 1.6)])
	var a := 0.7 if not dust else 0.55
	var col := Color(1, 1, 1) if not dust else Color(1.0, 0.92, 0.8)
	m.color_ramp = _ramp([Color(col, 0.0), Color(col, a), Color(col, a * 0.75), Color(col, a * 0.35), Color(col, 0.0)], [0.0, 0.06, 0.35, 0.7, 1.0])
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	m.emission_sphere_radius = 0.25
	p.process_material = m
	p.draw_pass_1 = _card_mesh()
	p.material_override = _smoke_material(dust, parent)
	p.sorting_offset = 1.0
	p.draw_order = GPUParticles3D.DRAW_ORDER_VIEW_DEPTH
	return p


static func _debris(parent: Node, point: Vector3, n: Vector3, t: Vector3, strength: float, amount: int, paint: Color) -> GPUParticles3D:
	var p := _emitter(parent, point, n, amount, 1.6)
	var m := ParticleProcessMaterial.new()
	m.direction = (Vector3.UP + p.global_basis.inverse() * t * 0.4).normalized()
	m.spread = 55.0
	m.initial_velocity_min = 2.0 + strength * 0.08
	m.initial_velocity_max = 4.0 + strength * 0.22
	m.gravity = Vector3(0, -9.8, 0)
	m.angular_velocity_min = -720.0
	m.angular_velocity_max = 720.0
	m.scale_min = 0.35
	m.scale_max = 0.9
	# paint flakes in the car's own colour and black plastic, never a flat grey
	m.color_initial_ramp = _ramp([paint, paint.darkened(0.25), Color(0.025, 0.025, 0.028), Color(0.04, 0.04, 0.045)], [0.0, 0.55, 0.62, 1.0])
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	m.emission_sphere_radius = 0.15
	p.process_material = m
	p.draw_pass_1 = _chip_mesh()
	p.material_override = _chip_material()
	return p


static func _glass(parent: Node, point: Vector3, n: Vector3, strength: float, amount: int) -> GPUParticles3D:
	var p := _emitter(parent, point, n, amount, 1.3)
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3.UP
	m.spread = 65.0
	m.initial_velocity_min = 1.5 + strength * 0.06
	m.initial_velocity_max = 3.5 + strength * 0.16
	m.gravity = Vector3(0, -9.8, 0)
	m.angular_velocity_min = -900.0
	m.angular_velocity_max = 900.0
	m.scale_min = 0.35
	m.scale_max = 1.0
	m.color_ramp = _ramp([Color(1, 1, 1, 1), Color(1, 1, 1, 1), Color(1, 1, 1, 0)], [0.0, 0.8, 1.0])
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	m.emission_sphere_radius = 0.3
	p.process_material = m
	p.draw_pass_1 = _shard_mesh()
	p.material_override = _glass_material()
	return p


static func _flash(parent: Node, point: Vector3, strength: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.name = "CrashFlash"
	l.add_to_group("crash_fx")
	l.light_color = Color(1.0, 0.68, 0.32)
	l.omni_range = 4.0 + strength * 0.08
	l.light_energy = 2.0 + strength * 0.1
	l.shadow_enabled = false
	parent.add_child(l)
	l.global_position = point
	var tw := l.create_tween()
	tw.tween_property(l, "light_energy", 0.0, 0.22).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_callback(l.queue_free)
	return l


# --- meshes and materials (shared, made once) ----------------------------

## Two crossed thin quads along +Y: a spark streak seen from any side.
static func _streak_mesh() -> Mesh:
	if _meshes.has("streak"):
		return _meshes["streak"]
	var w := 0.0042
	var h := 0.11
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for axis: Vector3 in [Vector3.RIGHT, Vector3.BACK]:
		var a := axis * w
		var v := [-a + Vector3(0, -h, 0), a + Vector3(0, -h, 0), a, -a]
		var uv := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
		for i: int in [0, 1, 2, 0, 2, 3]:
			st.set_uv(uv[i])
			st.add_vertex(v[i])
	var m := st.commit()
	_meshes["streak"] = m
	return m


static func _card_mesh() -> Mesh:
	if _meshes.has("card"):
		return _meshes["card"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var v := [Vector3(-0.5, -0.5, 0), Vector3(0.5, -0.5, 0), Vector3(0.5, 0.5, 0), Vector3(-0.5, 0.5, 0)]
	var uv := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	for i: int in [0, 1, 2, 0, 2, 3]:
		st.set_normal(Vector3.BACK)
		st.set_uv(uv[i])
		st.add_vertex(v[i])
	var m := st.commit()
	_meshes["card"] = m
	return m


## An irregular chip (paint flake, plastic) about 3 cm across, bent along a
## crease so it never shows as a flat cut-out polygon when it tumbles past.
static func _chip_mesh() -> Mesh:
	if _meshes.has("chip"):
		return _meshes["chip"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts := [Vector3(0.0, 0.004, -0.018), Vector3(0.014, -0.003, -0.006), Vector3(0.009, 0.002, 0.014),
			Vector3(-0.003, -0.004, 0.017), Vector3(-0.013, 0.005, 0.006), Vector3(-0.012, -0.002, -0.009)]
	var c := Vector3(0.0, 0.006, 0.0)
	for i in pts.size():
		for v: Vector3 in [c, pts[i], pts[(i + 1) % pts.size()]]:
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
	st.generate_normals()
	var m := st.commit()
	_meshes["chip"] = m
	return m


## A glass shard: a thin sliver triangle.
static func _shard_mesh() -> Mesh:
	if _meshes.has("shard"):
		return _meshes["shard"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for v: Vector3 in [Vector3(0, 0, -0.03), Vector3(0.012, 0, 0.012), Vector3(-0.01, 0.002, 0.016)]:
		st.set_normal(Vector3.UP)
		st.add_vertex(v)
	var m := st.commit()
	_meshes["shard"] = m
	return m


static func _spark_material() -> Material:
	if _mats.has("spark"):
		return _mats["spark"]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(3.2, 2.0, 0.9)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.disable_receive_shadows = true
	_mats["spark"] = m
	return m


static func _smoke_material(dust: bool, parent: Node = null) -> Material:
	var key := "dust" if dust else "smoke"
	if not _mats.has(key):
		var m := ShaderMaterial.new()
		m.shader = load(SMOKE_SHADER) as Shader
		m.set_shader_parameter("density", 0.72)
		m.set_shader_parameter("near_fade", 2.0)
		if dust:
			m.set_shader_parameter("shade_colour", Color(0.30, 0.27, 0.23))
			m.set_shader_parameter("lit_colour", Color(0.62, 0.57, 0.50))
			m.set_shader_parameter("density", 0.7)
		else:
			m.set_shader_parameter("lit_colour", Color(0.5, 0.49, 0.48))
		_mats[key] = m
	if parent != null:
		light_from_place(_mats[key], parent)
	return _mats[key]


## The smoke takes the place's light: the first sun (DirectionalLight3D) and the
## environment's ambient colour. Looked up once per scene, then kept.
static var _light_scene := 0
static var _light := {}

static func light_from_place(m: ShaderMaterial, node: Node) -> void:
	if node == null or not node.is_inside_tree():
		return
	var scene := node.get_tree().current_scene if node.get_tree().current_scene != null else node.get_tree().root
	if scene.get_instance_id() != _light_scene or _light.is_empty():
		_light_scene = scene.get_instance_id()
		_light = {}
		var suns := node.get_tree().root.find_children("*", "DirectionalLight3D", true, false)
		for s: Node in suns:
			var sun := s as DirectionalLight3D
			if sun.visible:
				_light["dir"] = sun.global_transform.basis.z.normalized()
				_light["colour"] = sun.light_color
				_light["energy"] = clampf(sun.light_energy, 0.2, 2.0)
				break
		var envs := node.get_tree().root.find_children("*", "WorldEnvironment", true, false)
		if not envs.is_empty() and (envs[0] as WorldEnvironment).environment != null:
			var env := (envs[0] as WorldEnvironment).environment
			if env.ambient_light_source == Environment.AMBIENT_SOURCE_COLOR:
				_light["ambient"] = env.ambient_light_color * clampf(env.ambient_light_energy, 0.2, 2.0)
			else:
				# sky lit: the sky's top colour stands in for it
				var sky_col := Color(0.45, 0.5, 0.58)
				if env.sky != null and env.sky.sky_material is ProceduralSkyMaterial:
					sky_col = (env.sky.sky_material as ProceduralSkyMaterial).sky_top_color
				elif env.sky != null and env.sky.sky_material is PhysicalSkyMaterial:
					sky_col = Color(0.42, 0.5, 0.62)
				_light["ambient"] = sky_col * clampf(env.ambient_light_sky_contribution, 0.3, 1.0)
	if _light.has("dir"):
		m.set_shader_parameter("sun_dir", _light["dir"])
		m.set_shader_parameter("sun_colour", _light["colour"])
		m.set_shader_parameter("sun_energy", _light["energy"])
	if _light.has("ambient"):
		m.set_shader_parameter("ambient_colour", _light["ambient"])


static func _chip_material() -> Material:
	if _mats.has("chip"):
		return _mats["chip"]
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.metallic = 0.3
	m.roughness = 0.45
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mats["chip"] = m
	return m


static func _glass_material() -> Material:
	if _mats.has("glass"):
		return _mats["glass"]
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color(0.85, 0.92, 0.95, 0.55)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.metallic = 0.0
	m.roughness = 0.04
	m.metallic_specular = 1.0
	m.rim_enabled = true
	m.rim = 0.6
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mats["glass"] = m
	return m


static func _ramp(colours: Array, offsets: Array) -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(offsets)
	g.colors = PackedColorArray(colours)
	var t := GradientTexture1D.new()
	t.gradient = g
	return t


static func _curve_tex(points: Array) -> CurveTexture:
	var c := Curve.new()
	c.max_value = 2.0
	for p: Vector2 in points:
		c.add_point(p)
	var t := CurveTexture.new()
	t.curve = c
	return t


static func clear() -> void:
	made = 0


## Looks the place's light up again on the next burst (a new scene, tests).
static func forget_place_light() -> void:
	_light_scene = 0
	_light = {}
