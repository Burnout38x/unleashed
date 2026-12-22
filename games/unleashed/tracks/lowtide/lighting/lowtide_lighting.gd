extends RefCounted
## Lowtide Quarter's light for any tier: the night sky, the moon, the haze,
## the grade's place bias and the few real lights (race rigs at the grid and
## the fast corners, desktop tiers only). Everything else is in the scene:
## the street light map, emissive lamp heads, lit windows and signs.
##
##   var light := LowtideLighting.build(profile, "night")   # or "blue_hour"
##   add_child(light)
##   RenderProfile.apply(profile, get_viewport(), light.get_node("Environment"), light.get_node("Sun"), camera, track)
##
## The values live in ../place.json ("lights"); tiers in render/tiers/.

const RenderProfile := preload("res://games/unleashed/render/render_profile.gd")
const PLACE_JSON := "res://games/unleashed/tracks/lowtide/place.json"
const KEEPER := "res://games/unleashed/tracks/lowtide/lighting/light_keeper.gd"
const SKY_SHADER := "res://games/unleashed/tracks/lowtide/shaders/sky.gdshader"
const LIGHTS := ["night", "blue_hour"]
## place.json sky keys and the reflection uniforms (common.gdshaderinc) they set
const REFL_KEYS := {"zenith": "refl_zenith", "horizon": "refl_horizon", "city_glow": "refl_city",
		"harbour_glow": "refl_harbour"}


static func _json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


static func _c(a: Variant, fallback: Color) -> Color:
	return Color(a[0], a[1], a[2]) if a is Array and (a as Array).size() >= 3 else fallback


static func _v3(a: Variant, fallback: Vector3) -> Vector3:
	return Vector3(a[0], a[1], a[2]) if a is Array and (a as Array).size() >= 3 else fallback


static func light_data(which: String = "night") -> Dictionary:
	var place := _json(PLACE_JSON)
	var lights: Dictionary = place.get("lights", {})
	return lights.get(which, lights.get("night", {}))


## A node with "Environment" (WorldEnvironment), "Sun" (the moon, a
## DirectionalLight3D, named Sun so RenderProfile treats it as the key light)
## and "Rigs" (race light SpotLight3Ds, desktop only).
static func build(profile: Dictionary, which: String = "night") -> Node3D:
	var place := _json(PLACE_JSON)
	var d := light_data(which)
	var root := Node3D.new()
	root.name = "LowtideLighting"
	var we := WorldEnvironment.new()
	we.name = "Environment"
	we.environment = make_environment(d)
	root.add_child(we)
	var moon := DirectionalLight3D.new()
	moon.name = "Sun"
	var m: Dictionary = d.get("moon", {})
	moon.light_color = _c(m.get("color", null), Color(0.6, 0.7, 0.9))
	moon.light_energy = float(m.get("energy", 0.12))
	root.add_child(moon)
	var to_moon := _v3(place.get("moon_dir", null), Vector3(0.35, 0.42, 0.84)).normalized()
	moon.basis = Basis.looking_at(-to_moon, Vector3.UP)
	profile["place_exposure"] = float(d.get("exposure", 1.0))
	RenderProfile.apply_environment(profile, we.environment)
	RenderProfile.apply_sun(profile, moon)
	var keeper: Node = load(KEEPER).new()
	keeper.name = "Keeper"
	keeper.set("env", we.environment)
	keeper.set("place_exposure", float(profile["place_exposure"]))
	keeper.set("which", which)
	keeper.set("_last", we.environment.tonemap_exposure)
	root.add_child(keeper)
	if not bool(m.get("shadows", true)):
		moon.shadow_enabled = false
	var renderer := String(profile.get("renderer", ""))
	# the renderer actually running counts, not only the tier's: a phone at
	# High resolves a Forward+ profile, and the race rigs' spot lights then
	# took the live lamps' places under the phone renderer's per object limit
	var phone := renderer == "gl_compatibility" or String(profile.get("tier", "")) in ["low", "medium"] \
			or RenderingServer.get_current_rendering_method() == "gl_compatibility"
	if not phone:
		var rigs := Node3D.new()
		rigs.name = "Rigs"
		for r: Dictionary in place.get("real_lights", []):
			var sl := SpotLight3D.new()
			sl.name = String(r.get("name", "rig"))
			sl.position = _v3(r.get("at", null), Vector3.ZERO)
			var aim := _v3(r.get("aim", null), Vector3.ZERO)
			sl.basis = Basis.looking_at(aim - sl.position, Vector3.UP)
			sl.light_color = _c(r.get("color", null), Color.WHITE)
			sl.light_energy = float(r.get("energy", 4.0))
			sl.spot_range = float(r.get("range", 100.0))
			sl.spot_angle = float(r.get("angle", 40.0))
			sl.spot_attenuation = 0.6
			sl.shadow_enabled = false
			rigs.add_child(sl)
		root.add_child(rigs)
		root.add_child(make_probes(place))
	return root


## Reflection probes along the lap (desktop tiers): every 70 m round the
## start straight and the first corners, every 160 m elsewhere; drawn once
## when the place loads. They hold the lit windows, signs and lamp heads for
## the wet road and the glass where screen space reflections have nothing.
static func make_probes(place: Dictionary) -> Node3D:
	var holder := Node3D.new()
	holder.name = "Probes"
	var track: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://games/unleashed/tracks/lowtide/track.json"))
	if not (track is Dictionary):
		return holder
	var centre: Array = track["centre"]
	var n := centre.size()
	var L := float(track["length_m"])
	var s := -160.0
	var k := 0
	while s < L - 160.0:
		var i := int(fposmod(s, L) / L * n) % n
		var row: Array = centre[i]
		var probe := ReflectionProbe.new()
		probe.name = "probe_%02d" % k
		probe.position = Vector3(row[0], float(row[1]) + 6.0, row[2])
		var dense := s < 640.0
		probe.size = Vector3(90.0 if dense else 190.0, 40.0, 90.0 if dense else 190.0)
		probe.origin_offset = Vector3(0.0, -4.5, 0.0)
		probe.update_mode = ReflectionProbe.UPDATE_ONCE
		probe.box_projection = dense
		probe.max_distance = 400.0
		probe.intensity = 1.0
		probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
		probe.blend_distance = 12.0
		probe.enable_shadows = false
		holder.add_child(probe)
		s += 70.0 if dense else 160.0
		k += 1
	return holder


static func make_environment(d: Dictionary) -> Environment:
	var s: Dictionary = d.get("sky", {})
	var mat := ShaderMaterial.new()
	mat.shader = load(SKY_SHADER)
	for key: String in ["zenith", "horizon", "city_glow", "harbour_glow", "cloud_lit", "cloud_cool"]:
		if s.has(key):
			mat.set_shader_parameter(key, _c(s[key], Color.BLACK))
	if s.has("cloud_cover"):
		mat.set_shader_parameter("cloud_cover", float(s["cloud_cover"]))
	mat.set_shader_parameter("glow_strength", float(s.get("glow_strength", 1.0)))
	mat.set_shader_parameter("energy", float(s.get("energy", 1.0)))
	var sky := Sky.new()
	sky.sky_material = mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	var a: Dictionary = d.get("ambient", {})
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_color = _c(a.get("color", null), Color(0.15, 0.15, 0.17))
	env.ambient_light_energy = float(a.get("energy", 0.35))
	env.ambient_light_sky_contribution = float(a.get("sky_contribution", 0.4))
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	var f: Dictionary = d.get("fog", {})
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = _c(f.get("color", null), Color(0.3, 0.26, 0.22))
	env.fog_density = float(f.get("density", 0.0015))
	env.fog_height = float(f.get("height", 3.5))
	env.fog_height_density = float(f.get("height_density", 0.0))
	env.fog_sun_scatter = float(f.get("sun_scatter", 0.0))
	env.fog_sky_affect = 0.3
	env.volumetric_fog_density = 0.01
	env.volumetric_fog_albedo = env.fog_light_color
	env.volumetric_fog_length = 120.0
	var g: Dictionary = d.get("glow", {})
	env.glow_intensity = float(g.get("intensity", 0.5))
	env.glow_strength = float(g.get("strength", 1.0))
	env.glow_bloom = float(g.get("bloom", 0.0))
	env.glow_hdr_threshold = float(g.get("threshold", 1.0))
	env.glow_hdr_luminance_cap = float(g.get("cap", 6.0))
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.ssr_fade_in = 0.15
	env.ssr_fade_out = 2.0
	env.ssr_depth_tolerance = 0.3
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.2
	env.sdfgi_use_occlusion = true
	env.sdfgi_cascades = 6
	return env


## Street light strength and window brightness for a light, set on the
## place's materials (the light map is the same; blue hour dims it).
static func apply_materials(scene_root: Node, which: String) -> void:
	scene_root.set_meta("light_applied", true)
	var d := light_data(which)
	var sky: Dictionary = d.get("sky", {})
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
			if not m.has_meta("lm_base"):
				var base: Variant = m.get_shader_parameter("lm_strength")
				m.set_meta("lm_base", float(base) if base != null else 1.0)
			m.set_shader_parameter("lm_strength", float(m.get_meta("lm_base")) * float(d.get("street_light", 1.0)))
			if m.resource_name == "facade":
				m.set_shader_parameter("window_energy", float(d.get("window_energy", 1.7)))
			# the wet road and the water reflect the same sky the light shows
			if m.resource_name in ["road_asphalt", "water", "water_pond"]:
				for refl: String in REFL_KEYS:
					if sky.has(refl):
						m.set_shader_parameter(REFL_KEYS[refl], _c(sky[refl], Color.BLACK))
