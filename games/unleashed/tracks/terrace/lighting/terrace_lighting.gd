extends RefCounted
## Terrace Pass's light for any tier: the morning mist (the signature: a low
## warm sun breaking through, mist lying in the valley below the road, clear
## round the car, the far ridges fading in layers) and the clear late
## afternoon. A node with "Environment" (WorldEnvironment) and "Sun"
## (DirectionalLight3D), built from light.json; apply_materials() sets the
## per light shader parameters on the place's materials.
##
##   var light := TerraceLighting.build(profile, "morning_mist")
##   add_child(light)

const RenderProfile := preload("res://games/unleashed/render/render_profile.gd")
const LIGHT_JSON := "res://games/unleashed/tracks/terrace/lighting/light.json"
const SKY_SHADER := "res://games/unleashed/tracks/terrace/shaders/sky_panorama.gdshader"
## the sky panorama shader (Saltline's, as Kiln uses it)
const NIGHT_SKY_SHADER := "res://games/unleashed/tracks/terrace/shaders/sky.gdshader"
const KEEPER := "res://games/unleashed/tracks/terrace/lighting/light_keeper.gd"
const LIGHTS := ["morning_mist", "late_afternoon"]


static func _json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


static func _c(a: Variant, fallback: Color) -> Color:
	return Color(a[0], a[1], a[2]) if a is Array and (a as Array).size() >= 3 else fallback


static func _v3(a: Variant, fallback: Vector3) -> Vector3:
	return Vector3(a[0], a[1], a[2]) if a is Array and (a as Array).size() >= 3 else fallback


static func light_data(which: String = "morning_mist") -> Dictionary:
	var all := _json(LIGHT_JSON)
	return all.get(which, all.get("morning_mist", {}))


static func sun_dir(which: String = "morning_mist") -> Vector3:
	return _v3(light_data(which).get("sun", {}).get("dir", null), Vector3(-0.66, 0.29, 0.69)).normalized()


static func build(profile: Dictionary, which: String = "morning_mist") -> Node3D:
	var d := light_data(which)
	var root := Node3D.new()
	root.name = "TerraceLighting"
	var to_sun := sun_dir(which)
	var env := make_environment(d, to_sun)
	var we := WorldEnvironment.new()
	we.name = "Environment"
	we.environment = env
	root.add_child(we)
	var s: Dictionary = d.get("sun", {})
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = _c(s.get("color", null), Color(1.0, 0.75, 0.5))
	sun.light_energy = float(s.get("energy", 3.2))
	sun.light_indirect_energy = float(s.get("indirect", 1.0))
	sun.shadow_enabled = true
	root.add_child(sun)
	sun.basis = Basis.looking_at(-to_sun, Vector3.UP)
	if not bool(s.get("shadows", true)):
		sun.shadow_enabled = false
	# the phone renderer takes more of the sky's blue into the shade: there the
	# shade gets less sky and a warmer fill, so stone and shadow match the desktop
	var ph: Dictionary = d.get("phone", {})
	if not ph.is_empty() and (RenderingServer.get_current_rendering_method() == "gl_compatibility" or OS.has_feature("mobile")):
		env.ambient_light_sky_contribution = float(ph.get("sky_contribution", env.ambient_light_sky_contribution))
		env.ambient_light_color = _c(ph.get("ambient_color", null), env.ambient_light_color)
		env.ambient_light_energy = float(ph.get("ambient_energy", env.ambient_light_energy))
	profile["place_exposure"] = float(d.get("exposure", 1.0))
	RenderProfile.apply_environment(profile, env)
	RenderProfile.apply_sun(profile, sun)
	if not bool(s.get("shadows", true)):
		sun.shadow_enabled = false
	var keeper: Node = load(KEEPER).new()
	keeper.name = "Keeper"
	keeper.set("env", env)
	keeper.set("place_exposure", float(profile["place_exposure"]))
	keeper.set("which", which)
	keeper.set("_last", env.tonemap_exposure)
	root.add_child(keeper)
	return root


static func make_environment(d: Dictionary, to_sun: Vector3) -> Environment:
	var sky_d: Dictionary = d.get("sky", {})
	var sky_mat := ShaderMaterial.new()
	if String(sky_d.get("shader", "panorama")) == "night":
		sky_mat.shader = load(NIGHT_SKY_SHADER)
		for key: String in ["zenith", "horizon", "city_glow", "harbour_glow", "cloud_lit", "cloud_cool"]:
			if sky_d.has(key):
				sky_mat.set_shader_parameter(key, _c(sky_d[key], Color.BLACK))
		sky_mat.set_shader_parameter("cloud_cover", float(sky_d.get("cloud_cover", 0.6)))
		sky_mat.set_shader_parameter("glow_strength", float(sky_d.get("glow_strength", 1.0)))
		sky_mat.set_shader_parameter("energy", float(sky_d.get("energy", 1.0)))
		sky_mat.set_shader_parameter("moon_size", float(sky_d.get("moon_size", 0.0)))
	else:
		sky_mat.shader = load(SKY_SHADER)
		sky_mat.set_shader_parameter("panorama", load(String(sky_d.get("panorama", "res://games/unleashed/tracks/terrace/textures/sky_morning.hdr"))))
		var u_sun := float(sky_d.get("sun_u", 0.6))
		var u_dir := atan2(to_sun.x, -to_sun.z) / TAU + 0.5
		sky_mat.set_shader_parameter("u_offset", u_sun - u_dir)
		sky_mat.set_shader_parameter("energy", float(sky_d.get("energy", 0.6)))
		sky_mat.set_shader_parameter("tint", _v3(sky_d.get("tint", null), Vector3.ONE))
		sky_mat.set_shader_parameter("radiance_clamp", float(sky_d.get("radiance_clamp", 6.0)))
		sky_mat.set_shader_parameter("haze_colour", _v3(sky_d.get("horizon_haze", null), Vector3(0.93, 0.8, 0.7)))
		sky_mat.set_shader_parameter("haze_strength", float(sky_d.get("haze_strength", 0.3)))
		sky_mat.set_shader_parameter("haze_height", float(sky_d.get("haze_height", 0.12)))
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	var amb: Dictionary = d.get("ambient", {})
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = float(amb.get("sky_contribution", 1.0))
	env.ambient_light_energy = float(amb.get("energy", 1.0))
	env.ambient_light_color = _c(amb.get("color", null), Color(0.8, 0.72, 0.62))
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	var f: Dictionary = d.get("fog", {})
	# depth fog: nothing over the car and the near road, the veil grows
	# from depth_begin and is warmest toward the sun (sun_scatter)
	env.fog_mode = Environment.FOG_MODE_DEPTH if String(f.get("mode", "depth")) == "depth" else Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = _c(f.get("color", null), Color(0.9, 0.75, 0.6))
	env.fog_light_energy = float(f.get("energy", 1.0))
	env.fog_sun_scatter = float(f.get("sun_scatter", 0.4))
	env.fog_density = float(f.get("density", 0.001))
	env.fog_sky_affect = float(f.get("sky_affect", 0.0))
	env.fog_height = float(f.get("height", 6.0))
	env.fog_height_density = float(f.get("height_density", 0.0))
	env.fog_depth_begin = float(f.get("depth_begin", 60.0))
	env.fog_depth_end = float(f.get("depth_end", 1500.0))
	env.fog_depth_curve = float(f.get("depth_curve", 1.5))
	env.volumetric_fog_density = float(f.get("volumetric_density", 0.003))
	env.volumetric_fog_albedo = env.fog_light_color
	env.volumetric_fog_length = 200.0
	env.volumetric_fog_sky_affect = 0.0
	var g: Dictionary = d.get("glow", {})
	env.glow_intensity = float(g.get("intensity", 0.4))
	env.glow_strength = float(g.get("strength", 1.0))
	env.glow_bloom = float(g.get("bloom", 0.0))
	env.glow_hdr_threshold = float(g.get("threshold", 1.1))
	env.glow_hdr_luminance_cap = float(g.get("cap", 6.0))
	env.glow_mix = float(g.get("mix", 0.05))
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.ssao_radius = 1.4
	env.ssao_intensity = 1.6
	env.ssao_power = 1.4
	env.ssao_detail = 0.5
	env.ssao_light_affect = 0.0
	env.ssil_radius = 6.0
	env.ssil_intensity = 0.8
	env.ssr_fade_in = 0.15
	env.ssr_fade_out = 2.0
	env.ssr_depth_tolerance = 0.3
	env.sdfgi_use_occlusion = true
	env.sdfgi_min_cell_size = 0.4
	env.sdfgi_cascades = 4
	return env


## Per light shader parameters on every place material ("*" for all, then by
## material name), kept as given in light.json.
static func apply_materials(scene_root: Node, which: String) -> void:
	scene_root.set_meta("light_applied", true)
	var d := light_data(which)
	var mats: Dictionary = d.get("materials", {})
	var street := float(d.get("street_light", 1.0))
	var common: Dictionary = mats.get("*", {})
	var seen := {}
	for mi: Node in scene_root.find_children("*", "MeshInstance3D", true, false):
		var mesh := (mi as MeshInstance3D).mesh
		if mesh == null:
			continue
		for k in mesh.get_surface_count():
			var m := mesh.surface_get_material(k) as ShaderMaterial
			if m == null or seen.has(m):
				continue
			seen[m] = true
			# the light map's strength: the material's own (calibrated per renderer
			# by write_materials.py) times this light's street light
			if not m.has_meta("lm_base"):
				var base: Variant = m.get_shader_parameter("lm_strength")
				m.set_meta("lm_base", float(base) if base != null else 1.0)
			var own: Dictionary = mats.get(m.resource_name, {})
			m.set_shader_parameter("lm_strength", float(m.get_meta("lm_base")) * street * float(own.get("street_scale", 1.0)))
			for src: Dictionary in [common, own]:
				for key: String in src:
					if key == "street_scale":
						continue
					var v: Variant = src[key]
					if v is Array and (v as Array).size() == 3:
						m.set_shader_parameter(key, Color(v[0], v[1], v[2]))
					else:
						m.set_shader_parameter(key, v)
