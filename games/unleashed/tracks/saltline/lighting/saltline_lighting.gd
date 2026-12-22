extends RefCounted
## Saltline Causeway's golden hour for any tier: the sky, the sun, the haze,
## the grade's place bias and the reflection probes along the lap.
##
##   var profile := RenderProfile.resolve(values)          # or RenderProfile.load_tier("high")
##   var light := SaltlineLighting.build(profile)          # Node3D: Environment, Sun, Probes
##   add_child(light)
##   RenderProfile.apply(profile, get_viewport(), light.get_node("Environment"), light.get_node("Sun"), camera, track)
##
## What the light is lives in light.json next to this script; how well each
## tier draws it lives in render/tiers/. place.gd's make_lighting(tier) calls
## this, so older callers get the same light.
##
## Lightmaps: not baked yet (the track's models are being re-exported). When
## they are, the bake goes in this folder and build() adds the LightmapGI;
## see bake_plan() for the settings.

const RenderProfile := preload("res://games/unleashed/render/render_profile.gd")
const LIGHT_JSON := "res://games/unleashed/tracks/saltline/lighting/light.json"
const PLACE_JSON := "res://games/unleashed/tracks/saltline/place.json"
const SKY_SHADER := "res://games/unleashed/tracks/saltline/shaders/sky.gdshader"
const SKY_TEXTURE := "res://games/unleashed/tracks/saltline/textures/sky.hdr"


static func _json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


static func light_data() -> Dictionary:
	return _json(LIGHT_JSON)


static func _v3(a: Variant, fallback: Vector3) -> Vector3:
	return Vector3(a[0], a[1], a[2]) if a is Array and (a as Array).size() == 3 else fallback


static func _c(a: Variant, fallback: Color) -> Color:
	return Color(a[0], a[1], a[2]) if a is Array and (a as Array).size() == 3 else fallback


## The direction towards the sun, from place.json.
static func sun_dir() -> Vector3:
	return _v3(_json(PLACE_JSON).get("sun_dir", null), Vector3(0.9, 0.12, -0.4)).normalized()


## Builds the light for a resolved profile (RenderProfile.resolve or load_tier).
## The tier's switches are applied to the environment and sun here too, so the
## node is complete even before RenderProfile.apply() sets the viewport.
static func build(profile: Dictionary) -> Node3D:
	var place := _json(PLACE_JSON)
	var data := light_data()
	var root := Node3D.new()
	root.name = "SaltlineLighting"
	var to_sun := sun_dir()
	var env := make_environment(data, place, to_sun)
	var we := WorldEnvironment.new()
	we.name = "Environment"
	we.environment = env
	root.add_child(we)
	var sun := make_sun(data, to_sun)
	root.add_child(sun)
	sun.basis = Basis.looking_at(-to_sun, Vector3.UP)
	profile["place_exposure"] = float(data.get("exposure", 1.0))
	RenderProfile.apply_environment(profile, env)
	RenderProfile.apply_sun(profile, sun)
	if bool(profile.get("reflections", {}).get("probes", true)):
		root.add_child(make_probes(data, profile))
	if bool(profile.get("ao", {}).get("sdfgi", false)):
		root.add_child(make_bounce(data))
	return root


static func make_environment(data: Dictionary, place: Dictionary, to_sun: Vector3) -> Environment:
	var sky_d: Dictionary = data.get("sky", {})
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = load(SKY_SHADER)
	sky_mat.set_shader_parameter("panorama", load(SKY_TEXTURE))
	var u_sun: float = float(place.get("sky_sun_u", 0.6047))
	var u_dir := atan2(to_sun.x, -to_sun.z) / TAU + 0.5
	sky_mat.set_shader_parameter("u_offset", u_sun - u_dir)
	sky_mat.set_shader_parameter("energy", float(sky_d.get("energy", 0.6)))
	sky_mat.set_shader_parameter("tint", _v3(sky_d.get("tint", null), Vector3.ONE))
	sky_mat.set_shader_parameter("radiance_clamp", float(sky_d.get("radiance_clamp", 6.0)))
	sky_mat.set_shader_parameter("shoulder", float(sky_d.get("shoulder", 1.6)))
	sky_mat.set_shader_parameter("shoulder_max", float(sky_d.get("shoulder_max", 4.0)))
	sky_mat.set_shader_parameter("haze_colour", _v3(sky_d.get("horizon_haze", null), Vector3(0.93, 0.8, 0.7)))
	sky_mat.set_shader_parameter("haze_strength", float(sky_d.get("haze_strength", 0.35)))
	sky_mat.set_shader_parameter("haze_height", float(sky_d.get("haze_height", 0.12)))
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	var amb: Dictionary = data.get("ambient", {})
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = float(amb.get("sky_contribution", 1.0))
	env.ambient_light_energy = float(amb.get("energy", 1.0))
	env.ambient_light_color = _c(amb.get("color", null), Color(0.75, 0.8, 0.9))
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	var f: Dictionary = data.get("fog", {})
	env.fog_mode = Environment.FOG_MODE_DEPTH if String(f.get("mode", "exponential")) == "depth" else Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = _c(f.get("color", null), Color(0.86, 0.74, 0.64))
	env.fog_light_energy = float(f.get("energy", 1.0))
	env.fog_sun_scatter = float(f.get("sun_scatter", 0.25))
	env.fog_density = float(f.get("density", 0.00035))
	env.fog_sky_affect = float(f.get("sky_affect", 0.0))
	env.fog_height = float(f.get("height", 4.0))
	env.fog_height_density = float(f.get("height_density", 0.0))
	env.fog_depth_begin = float(f.get("depth_begin", 400.0))
	env.fog_depth_end = float(f.get("depth_end", 4500.0))
	env.fog_depth_curve = float(f.get("depth_curve", 1.4))
	env.volumetric_fog_density = float(f.get("volumetric_density", 0.0015))
	env.volumetric_fog_albedo = env.fog_light_color
	env.volumetric_fog_length = 200.0
	env.volumetric_fog_sky_affect = 0.0
	var g: Dictionary = data.get("glow", {})
	env.glow_intensity = float(g.get("intensity", 0.35))
	env.glow_strength = float(g.get("strength", 1.0))
	env.glow_bloom = float(g.get("bloom", 0.0))
	env.glow_hdr_threshold = float(g.get("threshold", 1.2))
	env.glow_hdr_luminance_cap = float(g.get("cap", 4.0))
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
	# more of the sunlit salt, walls and stands bounced into the shade: under a
	# clear evening sky shaded asphalt is blue, but the warm ground around it
	# keeps it from going cold (measured at the hairpin, in the building's shade)
	env.sdfgi_bounce_feedback = float(data.get("gi", {}).get("bounce_feedback", 0.9))
	env.sdfgi_energy = float(data.get("gi", {}).get("energy", 1.25))
	return env


static func make_sun(data: Dictionary, _to_sun: Vector3) -> DirectionalLight3D:
	var s: Dictionary = data.get("sun", {})
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = _c(s.get("color", null), Color(1.0, 0.8, 0.6))
	sun.light_energy = float(s.get("energy", 3.2))
	sun.light_indirect_energy = float(s.get("indirect", 1.0))
	sun.shadow_enabled = true
	return sun


## The warm bounce on the tiers with SDFGI. Below Ultra the sky light carries
## a warm share standing in for the low sun bounced off the salt flats (the
## ambient colour in light.json); SDFGI replaces the ambient with the sky
## alone and its cascades do not reach the flats, so its shade came out a
## cold blue (the hairpin's shaded road measured red over blue 0.64 on Ultra
## against 0.98 on High). This adds that share back: a shadowless light from
## straight overhead in the ambient's colour, diffuse only (no highlight).
static func make_bounce(data: Dictionary) -> DirectionalLight3D:
	var b: Dictionary = data.get("bounce", {})
	var amb: Dictionary = data.get("ambient", {})
	var l := DirectionalLight3D.new()
	l.name = "Bounce"
	l.light_color = _c(b.get("color", amb.get("color", null)), Color(0.92, 0.72, 0.54))
	l.light_energy = float(b.get("energy", 0.3))
	l.light_specular = 0.0
	l.light_indirect_energy = 0.0
	l.shadow_enabled = false
	l.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	l.basis = Basis.looking_at(Vector3.DOWN, Vector3.FORWARD)
	return l


## Reflection probes (light.json "probes"), drawn once when the place loads,
## on the desktop tiers. In use: the brine pools probe, which mirrors the
## causeway and turbines in the pools. The per sector probes along the lap
## are placed but off ("use": false): at road height their captures made the
## shaded road duller and darker than the sky and screen space reflections do
## (compare build-light captures); re-enable after the lightmap bake. The phone tiers have none (render/render_profile.gd): on the
## phone renderer, with the phone scene's large sector meshes, probes turned
## shaded kerbs, gravel and salt heaps saturated blue; the sky's own
## reflection is clean there and costs nothing at load.
static func make_probes(data: Dictionary, profile: Dictionary) -> Node3D:
	var holder := Node3D.new()
	holder.name = "Probes"
	var r: Dictionary = profile.get("reflections", {})
	var every := maxi(1, int(r.get("probe_every", 1)))
	var res := int(r.get("probe_resolution", 256))
	var k := 0
	for p: Dictionary in data.get("probes", []):
		if not bool(p.get("use", true)):
			continue
		var is_sector := String(p.get("every", "")).begins_with("s")
		if is_sector:
			k += 1
			if (k - 1) % every != 0:
				continue
		var probe := ReflectionProbe.new()
		probe.name = String(p.get("name", "probe"))
		probe.position = _v3(p.get("at", null), Vector3.ZERO)
		probe.size = _v3(p.get("extents", null), Vector3(100, 30, 100)) * 2.0
		probe.update_mode = ReflectionProbe.UPDATE_ONCE
		# box projection: the reflection is placed on the sector's box, so
		# the road and the car bodies see the walls and stands where they are
		probe.box_projection = bool(p.get("box", false))
		# the driving surface keeps the sky and SSR (place.gd SURFACE_LAYER)
		probe.reflection_mask = 0xFFFFF & ~(1 << 10)
		probe.interior = false
		probe.enable_shadows = res >= 256
		probe.max_distance = float(p.get("max_distance", 4000.0))
		probe.intensity = float(data.get("reflections", {}).get("energy", 1.0))
		# the sky stays the ambient light inside the probe (DISABLED would remove it)
		probe.ambient_mode = ReflectionProbe.AMBIENT_ENVIRONMENT
		probe.blend_distance = 20.0
		probe.mesh_lod_threshold = 4.0
		holder.add_child(probe)
	return holder


## The lightmap bake, for when the track's models are final (follow up):
## LightmapGI over track.glb with these settings, the result saved in this
## folder and added by build() on every tier. The phone renderer can draw
## lightmaps but cannot bake them: bake on a desktop.
static func bake_plan() -> Dictionary:
	return {
		"quality": "high", "bounces": 3, "texel_scale": 1.0, "max_texture_size": 8192,
		"use_denoiser": true, "directional": false, "environment": "scene sky",
		"sun": "static bake mode, shadow kept real time for cars", "output": "tracks/saltline/lighting/saltline.lmbake",
	}
