extends RefCounted
## One place that owns the look of each graphics tier (DESIGN.md sections 7
## and 10, build plan S14).
##
## A tier profile is a plain data file, render/tiers/<tier>.json: viewport
## (resolution scale and its floor, upscaler, anti aliasing, sharpening,
## anisotropy, mip bias, mesh detail), shadows, ambient and reflected light,
## reflections, ambient occlusion, glow, fog, the grade (tone map, exposure,
## contrast, saturation) and draw distance. render/keys.json says what each
## gfx_* settings value changes in a profile.
##
##   const RenderProfile := preload("res://games/unleashed/render/render_profile.gd")
##   var profile := RenderProfile.resolve(values)            # values: the gfx_* settings
##   RenderProfile.apply(profile, viewport, world_env, sun, camera, scene_root)
##   ...
##   RenderProfile.restore()                                 # on the way out of the game
##
## The place (for example tracks/saltline/lighting/) brings the sky, the sun's
## colour and strength, the fog colour and its reflection probes; this file
## sets how well each of those is drawn and the shared grade, so every place
## is exposed the same way on every tier.
##
## Everything engine-wide that apply() changes is recorded the first time and
## put back by restore(): the viewport's 3D scaling, sharpness, anti aliasing,
## debanding, anisotropy, mip bias and mesh detail, Engine.max_fps, and the
## rendering server's shadow atlas, shadow filter quality, roughness limiter
## and ambient occlusion and indirect light quality.
##
## Apex: not built here yet (it waits on spikes/raytrace and the High Detail
## pack). Its hook is apex_extensions() below; load_tier("apex") refuses.

const Schema := preload("res://games/unleashed/settings/schema.gd")
const MotionBlur := preload("res://games/unleashed/settings/motion_blur.gd")
const SHARPEN_SHADER := "res://games/unleashed/render/sharpen.gdshader"

const TIERS_DIR := "res://games/unleashed/render/tiers/"
const KEYS_JSON := "res://games/unleashed/render/keys.json"
const TIERS: PackedStringArray = ["low", "medium", "high", "ultra"]
## the tier this hook will add; nothing in the game offers it yet
const APEX_TIER := "apex"
## the order keys are applied in
const PATCH_KEYS: PackedStringArray = ["gfx_shadows", "gfx_lighting", "gfx_reflections", "gfx_aa",
		"gfx_effects", "gfx_textures", "gfx_draw", "gfx_motion_blur"]
## Auto resolution steps (render/auto_resolution.gd walks these)
const SCALE_STEPS: PackedFloat32Array = [1.0, 0.9, 0.83, 0.77, 0.71, 0.67, 0.6, 0.55, 0.5]

const FILTERS := {
	"hard": RenderingServer.SHADOW_QUALITY_HARD,
	"soft_very_low": RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW,
	"soft_low": RenderingServer.SHADOW_QUALITY_SOFT_LOW,
	"soft_medium": RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM,
	"soft_high": RenderingServer.SHADOW_QUALITY_SOFT_HIGH,
	"soft_ultra": RenderingServer.SHADOW_QUALITY_SOFT_ULTRA,
}
const SHADOW_MODES := {
	"orthogonal": DirectionalLight3D.SHADOW_ORTHOGONAL,
	"parallel_2": DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
	"parallel_4": DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS,
}
const SCALING := {
	"bilinear": Viewport.SCALING_3D_MODE_BILINEAR,
	"fsr": Viewport.SCALING_3D_MODE_FSR,
	"fsr2": Viewport.SCALING_3D_MODE_FSR2,
}
const MSAA := {0: Viewport.MSAA_DISABLED, 2: Viewport.MSAA_2X, 4: Viewport.MSAA_4X, 8: Viewport.MSAA_8X}
const SCREEN_AA := {"off": Viewport.SCREEN_SPACE_AA_DISABLED, "fxaa": Viewport.SCREEN_SPACE_AA_FXAA,
		"smaa": Viewport.SCREEN_SPACE_AA_SMAA}
const ANISO := {0: Viewport.ANISOTROPY_DISABLED, 2: Viewport.ANISOTROPY_2X, 4: Viewport.ANISOTROPY_4X,
		8: Viewport.ANISOTROPY_8X, 16: Viewport.ANISOTROPY_16X}
const TONEMAP := {"linear": Environment.TONE_MAPPER_LINEAR, "reinhard": Environment.TONE_MAPPER_REINHARDT,
		"filmic": Environment.TONE_MAPPER_FILMIC, "aces": Environment.TONE_MAPPER_ACES, "agx": Environment.TONE_MAPPER_AGX}
const RADIANCE := {32: Sky.RADIANCE_SIZE_32, 64: Sky.RADIANCE_SIZE_64, 128: Sky.RADIANCE_SIZE_128,
		256: Sky.RADIANCE_SIZE_256, 512: Sky.RADIANCE_SIZE_512, 1024: Sky.RADIANCE_SIZE_1024}

## project settings read back to restore the rendering server's globals
const PS_ATLAS := "rendering/lights_and_shadows/directional_shadow/size"
const PS_ATLAS_16 := "rendering/lights_and_shadows/directional_shadow/16_bits"
const PS_FILTER := "rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality"
const PS_LIMITER := "rendering/anti_aliasing/screen_space_roughness_limiter/enabled"
const PS_LIMITER_AMOUNT := "rendering/anti_aliasing/screen_space_roughness_limiter/amount"
const PS_LIMITER_LIMIT := "rendering/anti_aliasing/screen_space_roughness_limiter/limit"
const PS_SSAO := "rendering/environment/ssao/"
const PS_SSIL := "rendering/environment/ssil/"

static var _saved := {}
## the last profile applied, and what the engine holds for the RS globals
## (they have no getters: this is what this file last set)
static var last_profile := {}
static var rs_state := {}
static var _sharpen_layers: Array = []


# --- profiles ------------------------------------------------------------

static func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


## A copy of a tier's profile ({} for an unknown tier, and for Apex, which is
## not built yet).
static func load_tier(tier: String) -> Dictionary:
	if tier == APEX_TIER or not TIERS.has(tier):
		return {}
	return _read_json(TIERS_DIR + tier + ".json").duplicate(true)


static func keys_table() -> Dictionary:
	return _read_json(KEYS_JSON)


## The tier a device class starts on.
static func tier_for_device(device: String) -> String:
	return {"phone_low": "low", "phone_high": "medium"}.get(device, "high")


static func current_renderer() -> String:
	return RenderingServer.get_current_rendering_method()


## The profile for these gfx_* values on this renderer (or the one named).
## A preset's own values keep the tier's file exactly as written; a value the
## player changed is patched in from keys.json. Features the renderer cannot
## draw are switched off, so the profile always says what is really on screen.
static func resolve(values: Dictionary, renderer: String = "") -> Dictionary:
	if renderer.is_empty():
		renderer = current_renderer()
	var desktop := renderer != "gl_compatibility"
	var tier := String(values.get("gfx_preset", ""))
	if not TIERS.has(tier):
		# Custom (or nothing): the device's own tier, then the player's values on top
		tier = tier_for_device(Schema.device_class())
	var profile := load_tier(tier)
	var preset: Dictionary = Schema.PRESETS.get(tier, {})
	var table := keys_table()
	for key in PATCH_KEYS:
		if not values.has(key):
			continue
		var v := String(values[key])
		if preset.get(key, "") == v:
			continue
		var rows: Dictionary = table.get(key, {}).get(v, {})
		_patch(profile, rows.get("all", {}))
		_patch(profile, rows.get("desktop" if desktop else "phone", {}))
	# resolution scale: Auto keeps the tier's start and floor; a number fixes it
	var res := String(values.get("gfx_resolution", "auto"))
	profile["viewport"]["auto"] = res == "auto"
	if res != "auto":
		profile["viewport"]["scale"] = float(res) / 100.0
	var fps := String(values.get("gfx_fps", "60"))
	profile["fps"] = 0 if fps == "unlimited" else int(fps)
	profile["budget"]["frame_ms"] = 1000.0 / float(profile["fps"] if int(profile["fps"]) > 0 else 60)
	_fit_renderer(profile, renderer)
	profile["values"] = values.duplicate()
	profile["renderer_used"] = renderer
	return profile


static func _patch(profile: Dictionary, rows: Dictionary) -> void:
	for path: String in rows:
		var parts := path.split(".")
		var section: Dictionary = profile.get(parts[0], {})
		section[parts[1]] = rows[path]
		profile[parts[0]] = section


## Switches off what this renderer cannot draw (engine documentation for this
## build: Compatibility has no FSR, FXAA, SMAA, TAA, SSR, SSIL, SDFGI,
## volumetric fog, debanding or mip bias; SSAO it has, but DESIGN.md section 7
## keeps it off phones).
static func _fit_renderer(p: Dictionary, renderer: String) -> void:
	if renderer == "gl_compatibility":
		var vp: Dictionary = p["viewport"]
		vp["scaling_mode"] = "bilinear"
		vp["fsr_sharpness"] = 0.0
		vp["screen_aa"] = "off"
		vp["taa"] = false
		vp["debanding"] = false
		vp["mip_bias"] = 0.0
		vp["roughness_limiter"] = false
		if int(vp["msaa"]) == 0 and String(p.get("values", {}).get("gfx_aa", "")) == "taa_fsr":
			vp["msaa"] = 4
		p["ao"]["ssao"] = false
		p["ao"]["ssil"] = false
		p["ao"]["sdfgi"] = false
		p["reflections"]["ssr"] = false
		p["fog"]["volumetric"] = false
		p["fog"]["aerial"] = 0.0
		p["effects"]["motion_blur"] = false
		# Real-time sun shadows are off on the phone renderer: in this engine
		# build a shadowed directional light is drawn in its own pass that is
		# added to the base pass after both are sRGB encoded, so every sunlit
		# pixel that also has ambient light comes out far too bright (measured:
		# ambient 0.2 plus sun 0.1 shows as 0.67 instead of 0.30; with the
		# shadow off it is exact). Phones keep the baked sun visibility in the
		# track's phone materials, the analytic turbine shadows, and a soft sun
		# shadow under each car (render/car_shadow.gd). This also saves the
		# whole shadow pass on a budget phone.
		p["shadows"]["realtime"] = false
		# No reflection probes on the phone renderer: with the phone scene's
		# large meshes (it blends two probes per mesh) they turned shaded
		# kerbs, gravel and salt heaps saturated blue. The sky's reflection
		# alone is clean there.
		p["reflections"]["probes"] = false
	if p["viewport"]["scaling_mode"] == "fsr2":
		# FSR 2 is its own temporal anti aliasing: MSAA under it is wasted
		p["viewport"]["msaa"] = 0
		p["viewport"]["scale"] = minf(float(p["viewport"]["scale"]), 1.0)


# --- applying ------------------------------------------------------------

## Puts a profile into effect. Any of the nodes may be null.
static func apply(profile: Dictionary, vp: Viewport, world_env: WorldEnvironment, sun: DirectionalLight3D,
		camera: Camera3D = null, scene_root: Node = null) -> void:
	if profile.is_empty():
		return
	if vp != null:
		_capture(vp)
		apply_viewport(profile, vp)
	_apply_globals(profile)
	if sun != null:
		apply_sun(profile, sun)
	if world_env != null and world_env.environment != null:
		apply_environment(profile, world_env.environment)
		_set_motion_blur(world_env, bool(profile["effects"]["motion_blur"]))
	if camera != null:
		camera.far = float(profile["draw"]["camera_far"])
	if scene_root != null:
		apply_draw_distance(profile, scene_root)
	apex_extensions(profile, vp, world_env, sun)
	last_profile = profile


static func apply_viewport(p: Dictionary, vp: Viewport) -> void:
	var v: Dictionary = p["viewport"]
	vp.msaa_3d = MSAA.get(int(v["msaa"]), Viewport.MSAA_DISABLED)
	vp.screen_space_aa = SCREEN_AA.get(String(v["screen_aa"]), Viewport.SCREEN_SPACE_AA_DISABLED)
	vp.use_taa = bool(v["taa"])
	vp.use_debanding = bool(v["debanding"])
	vp.anisotropic_filtering_level = ANISO.get(int(v["anisotropy"]), Viewport.ANISOTROPY_4X)
	vp.mesh_lod_threshold = float(v["lod_threshold"])
	vp.fsr_sharpness = float(v["fsr_sharpness"])
	set_scale(p, vp, float(v["scale"]))
	Engine.max_fps = int(p.get("fps", 60))


## The 3D resolution scale (Auto calls this each step). Below native the
## upscaler and its sharpening come in, and the mip bias follows the scale so
## textures keep their detail: log2(scale), as upscalers expect.
static func set_scale(p: Dictionary, vp: Viewport, scale: float) -> void:
	var v: Dictionary = p["viewport"]
	scale = clampf(scale, 0.25, 2.0)
	var mode := String(v["scaling_mode"])
	if mode == "fsr" and scale >= 0.999:
		mode = "bilinear"   # FSR 1 at native only adds its cost
	vp.scaling_3d_mode = SCALING.get(mode, Viewport.SCALING_3D_MODE_BILINEAR)
	vp.scaling_3d_scale = scale
	var bias := float(v["mip_bias"])
	if bool(p.get("textures", {}).get("half", false)):
		bias += 1.0
	if mode != "fsr2" and scale < 0.999:
		bias += log(scale) / log(2.0)
	if String(p.get("renderer_used", "")) != "gl_compatibility":
		vp.texture_mipmap_bias = bias
	_set_sharpen(vp, float(v.get("sharpen", 0.0)) if scale < 0.999 else 0.0)


## Rendering server globals: shadow atlas and filter, roughness limiter, the
## quality of ambient occlusion and indirect light.
static func _apply_globals(p: Dictionary) -> void:
	_capture_globals()
	var s: Dictionary = p["shadows"]
	var atlas := int(s["atlas"])
	var filter: int = FILTERS.get(String(s["filter"]), RenderingServer.SHADOW_QUALITY_SOFT_LOW)
	if rs_state.get("atlas", -1) != atlas:
		RenderingServer.directional_shadow_atlas_set_size(atlas, true)
	if rs_state.get("filter", -1) != filter:
		RenderingServer.directional_soft_shadow_filter_set_quality(filter)
	var limiter := bool(p["viewport"]["roughness_limiter"])
	RenderingServer.screen_space_roughness_limiter_set_active(limiter, 0.25, 0.18)
	if bool(p["ao"]["ssao"]):
		RenderingServer.environment_set_ssao_quality(
				RenderingServer.ENV_SSAO_QUALITY_HIGH if p["tier"] == "ultra" else RenderingServer.ENV_SSAO_QUALITY_MEDIUM,
				p["tier"] != "ultra", 0.5, 2, 50.0, 300.0)
	if bool(p["ao"]["ssil"]):
		RenderingServer.environment_set_ssil_quality(RenderingServer.ENV_SSIL_QUALITY_MEDIUM, true, 0.5, 4, 50.0, 300.0)
	rs_state = {"atlas": atlas, "filter": filter, "limiter": limiter}


static func apply_sun(p: Dictionary, sun: DirectionalLight3D) -> void:
	var s: Dictionary = p["shadows"]
	sun.shadow_enabled = bool(s["enabled"]) and bool(s.get("realtime", true))
	# shadow_opacity carries "off" too where no real-time shadow is drawn,
	# so the car shadows (render/car_shadow.gd) and the read back follow it
	sun.shadow_opacity = 1.0 if bool(s["enabled"]) else 0.0
	sun.directional_shadow_mode = SHADOW_MODES.get(String(s["mode"]), DirectionalLight3D.SHADOW_ORTHOGONAL)
	sun.directional_shadow_max_distance = float(s["distance"])
	var splits: Array = s["splits"]
	sun.directional_shadow_split_1 = float(splits[0])
	sun.directional_shadow_split_2 = float(splits[1])
	sun.directional_shadow_split_3 = float(splits[2])
	sun.directional_shadow_blend_splits = bool(s["blend_splits"])
	sun.directional_shadow_fade_start = float(s["fade_start"])
	sun.shadow_blur = float(s["blur"])
	sun.shadow_bias = float(s["bias"])
	sun.shadow_normal_bias = float(s["normal_bias"])
	# a sharp sun disc: the soft (PCSS) path dithers without a temporal resolve
	sun.light_angular_distance = 0.5 if p["viewport"]["scaling_mode"] == "fsr2" else 0.0


static func apply_environment(p: Dictionary, env: Environment) -> void:
	var l: Dictionary = p["light"]
	env.ambient_light_source = {"sky": Environment.AMBIENT_SOURCE_SKY, "color": Environment.AMBIENT_SOURCE_COLOR,
			"off": Environment.AMBIENT_SOURCE_DISABLED}.get(String(l["ambient_source"]), Environment.AMBIENT_SOURCE_SKY)
	env.reflected_light_source = {"sky": Environment.REFLECTION_SOURCE_SKY,
			"off": Environment.REFLECTION_SOURCE_DISABLED}.get(String(l["reflection_source"]), Environment.REFLECTION_SOURCE_SKY)
	# the place sets its ambient strength (meta "place_ambient"); the tier's
	# ambient_scale is the phone renderer's calibration so a shaded grey card
	# matches Forward+ as well as a sunlit one does
	var place_ambient := float(env.get_meta("place_ambient", env.ambient_light_energy))
	env.set_meta("place_ambient", place_ambient)
	env.ambient_light_energy = place_ambient * float(l.get("ambient_scale", 1.0))
	# the phone renderer's ambient comes out warmer than Forward+'s from the
	# same sky (measured on Saltline's road: red over blue 2.0 against 1.06);
	# a tier may tint the place's ambient colour to match ("ambient_tint")
	var place_ambient_color: Color = env.get_meta("place_ambient_color", env.ambient_light_color)
	env.set_meta("place_ambient_color", place_ambient_color)
	var tint: Variant = l.get("ambient_tint", null)
	if tint is Array and (tint as Array).size() == 3:
		env.ambient_light_color = Color(place_ambient_color.r * float(tint[0]), place_ambient_color.g * float(tint[1]),
				place_ambient_color.b * float(tint[2]))
	else:
		env.ambient_light_color = place_ambient_color
	if env.sky != null:
		env.sky.radiance_size = RADIANCE.get(int(l["sky_radiance"]), Sky.RADIANCE_SIZE_128)
		env.sky.process_mode = Sky.PROCESS_MODE_QUALITY if l["sky_process"] == "quality" else Sky.PROCESS_MODE_INCREMENTAL
	var ao: Dictionary = p["ao"]
	env.ssao_enabled = bool(ao["ssao"])
	env.ssil_enabled = bool(ao["ssil"])
	env.sdfgi_enabled = bool(ao["sdfgi"])
	var r: Dictionary = p["reflections"]
	env.ssr_enabled = bool(r["ssr"])
	if env.ssr_enabled:
		env.ssr_max_steps = int(r["ssr_steps"])
	var g: Dictionary = p["glow"]
	env.glow_enabled = bool(g["enabled"])
	# Effects High lets a little more of the bright end glow than Medium
	env.glow_hdr_threshold = float(g.get("threshold", 1.2))
	var f: Dictionary = p["fog"]
	env.fog_enabled = bool(f["enabled"])
	env.fog_aerial_perspective = float(f["aerial"])
	env.volumetric_fog_enabled = bool(f["volumetric"])
	var gr: Dictionary = p["grade"]
	env.tonemap_mode = TONEMAP.get(String(gr["tonemap"]), Environment.TONE_MAPPER_AGX)
	env.tonemap_exposure = float(gr["exposure"]) * float(p.get("place_exposure", 1.0))
	env.tonemap_white = float(gr["white"])
	env.tonemap_agx_white = float(gr["white"])
	env.tonemap_agx_contrast = float(gr["agx_contrast"])
	env.adjustment_enabled = true
	env.adjustment_brightness = float(gr["brightness"])
	env.adjustment_contrast = float(gr["contrast"])
	env.adjustment_saturation = float(gr["saturation"])


## Draw distance: the near detail meshes (the place's *_near meshes: fences,
## signs, small props, road marks) end at the tier's distance, measured from
## their middle so nothing inside the distance is cut. The backdrop
## (mountains, turbines, terrain, sky) is always drawn: the camera's far
## plane stays at draw.camera_far.
static func apply_draw_distance(p: Dictionary, root: Node) -> void:
	var far := float(p["draw"]["far"])
	for gi: Node in root.find_children("*_near", "GeometryInstance3D", true, false):
		var g := gi as GeometryInstance3D
		var aabb := g.get_aabb()
		var half := Vector2(aabb.size.x, aabb.size.z).length() * 0.5
		g.visibility_range_end = far + half
		g.visibility_range_end_margin = 20.0
		g.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED


static func _set_motion_blur(world_env: WorldEnvironment, on: bool) -> void:
	var keep: Array[CompositorEffect] = []
	var mine: CompositorEffect = null
	if world_env.compositor != null:
		for e: CompositorEffect in world_env.compositor.compositor_effects:
			if e != null and e.get_script() == MotionBlur:
				mine = e
			else:
				keep.append(e)
	if on and RenderingServer.get_current_rendering_method() != "gl_compatibility":
		if mine == null:
			mine = MotionBlur.new()
		mine.enabled = true
		keep.append(mine)
		if world_env.compositor == null:
			world_env.compositor = Compositor.new()
	if world_env.compositor != null:
		world_env.compositor.compositor_effects = keep


## Sharpening after a bilinear upscale (the phone renderer has no FSR): a
## contrast adaptive sharpen drawn over the 3D view, under the interface.
static func _set_sharpen(vp: Viewport, amount: float) -> void:
	var layer: CanvasLayer = null
	for l: Variant in _sharpen_layers:
		if is_instance_valid(l) and (l as CanvasLayer).get_viewport() == vp:
			layer = l
	if amount <= 0.0 or vp.scaling_3d_mode != Viewport.SCALING_3D_MODE_BILINEAR:
		if layer != null:
			layer.visible = false
		return
	if layer == null:
		layer = CanvasLayer.new()
		layer.name = "RenderSharpen"
		layer.layer = -100
		var rect := ColorRect.new()
		rect.name = "Sharpen"
		rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var mat := ShaderMaterial.new()
		mat.shader = load(SHARPEN_SHADER)
		rect.material = mat
		layer.add_child(rect)
		vp.add_child.call_deferred(layer)
		_sharpen_layers.append(layer)
	layer.visible = true
	((layer.get_child(0) as ColorRect).material as ShaderMaterial).set_shader_parameter("amount", amount)


## Whether the sharpen pass is on for this viewport, and how strong.
static func sharpen_amount(vp: Viewport) -> float:
	for l: Variant in _sharpen_layers:
		if is_instance_valid(l) and (l as CanvasLayer).get_viewport() == vp and (l as CanvasLayer).visible:
			return float(((l as CanvasLayer).get_child(0) as ColorRect).material.get_shader_parameter("amount"))
	return 0.0


## APEX HOOK. The Apex tier (DESIGN.md section 7) adds to Ultra: SDFGI at its
## highest cascades, 8192 sun shadows at the highest filter, real-time probes
## round the player, full resolution SSR and, only if spikes/raytrace proves
## them on real hardware, traced reflections and shadows. Until S14's Apex step
## (after the spike and S26), this does nothing and no tier calls itself Apex.
static func apex_extensions(_profile: Dictionary, _vp: Viewport, _world_env: WorldEnvironment,
		_sun: DirectionalLight3D) -> void:
	pass


# --- reading back --------------------------------------------------------

## What the engine holds now, in the profile's own terms, read from the
## viewport, environment, sun and camera (and, for the rendering server's
## globals that have no getters, what this file last set).
static func readback(vp: Viewport, env: Environment, sun: DirectionalLight3D, camera: Camera3D = null,
		scene_root: Node = null) -> Dictionary:
	var out := {}
	if vp != null:
		out["viewport.scale"] = snappedf(vp.scaling_3d_scale, 0.001)
		out["viewport.scaling_mode"] = SCALING.find_key(vp.scaling_3d_mode)
		out["viewport.fsr_sharpness"] = snappedf(vp.fsr_sharpness, 0.001)
		out["viewport.msaa"] = MSAA.find_key(vp.msaa_3d)
		out["viewport.screen_aa"] = SCREEN_AA.find_key(vp.screen_space_aa)
		out["viewport.taa"] = vp.use_taa
		out["viewport.debanding"] = vp.use_debanding
		out["viewport.anisotropy"] = ANISO.find_key(vp.anisotropic_filtering_level)
		out["viewport.mip_bias"] = snappedf(vp.texture_mipmap_bias, 0.001)
		out["viewport.lod_threshold"] = snappedf(vp.mesh_lod_threshold, 0.001)
		out["viewport.sharpen"] = sharpen_amount(vp)
		out["fps"] = Engine.max_fps
	if sun != null:
		out["shadows.enabled"] = sun.shadow_opacity > 0.0
		out["shadows.realtime"] = sun.shadow_enabled
		out["shadows.mode"] = SHADOW_MODES.find_key(sun.directional_shadow_mode)
		out["shadows.distance"] = sun.directional_shadow_max_distance
		out["shadows.blend_splits"] = sun.directional_shadow_blend_splits
	out["shadows.atlas"] = rs_state.get("atlas", -1)
	out["shadows.filter"] = FILTERS.find_key(rs_state.get("filter", -1))
	if env != null:
		out["ao.ssao"] = env.ssao_enabled
		out["ao.ssil"] = env.ssil_enabled
		out["ao.sdfgi"] = env.sdfgi_enabled
		out["reflections.ssr"] = env.ssr_enabled
		out["reflections.ssr_steps"] = env.ssr_max_steps if env.ssr_enabled else 0
		out["glow.enabled"] = env.glow_enabled
		out["glow.threshold"] = snappedf(env.glow_hdr_threshold, 0.01)
		out["fog.enabled"] = env.fog_enabled
		out["fog.volumetric"] = env.volumetric_fog_enabled
		out["grade.tonemap"] = TONEMAP.find_key(env.tonemap_mode)
		out["grade.exposure"] = env.tonemap_exposure
		out["light.ambient_source"] = {Environment.AMBIENT_SOURCE_SKY: "sky", Environment.AMBIENT_SOURCE_COLOR: "color",
				Environment.AMBIENT_SOURCE_DISABLED: "off"}.get(env.ambient_light_source, "bg")
		out["effects.motion_blur"] = false
	if camera != null:
		out["draw.camera_far"] = camera.far
	if scene_root != null:
		var near := scene_root.find_children("*_near", "GeometryInstance3D", true, false)
		if not near.is_empty():
			var g := near[0] as GeometryInstance3D
			var aabb := g.get_aabb()
			out["draw.far"] = snappedf(g.visibility_range_end - Vector2(aabb.size.x, aabb.size.z).length() * 0.5, 0.01)
	return out


## The gfx_* value each key shows on screen now, worked out from the engine
## (readback), for the tests and the settings screen.
static func read_keys(rb: Dictionary, has_motion_blur: bool = false, renderer: String = "") -> Dictionary:
	if renderer.is_empty():
		renderer = current_renderer()
	var k := {}
	if rb.has("viewport.msaa"):
		var mode := String(rb["viewport.scaling_mode"])
		if mode == "fsr2":
			k["gfx_aa"] = "taa_fsr"
		elif rb["viewport.screen_aa"] == "fxaa":
			k["gfx_aa"] = "fxaa"
		else:
			k["gfx_aa"] = {0: "off", 2: "msaa2", 4: "msaa4"}.get(int(rb["viewport.msaa"]), "off")
		k["gfx_fps"] = "unlimited" if int(rb["fps"]) == 0 else str(rb["fps"])
		k["gfx_resolution"] = str(roundi(float(rb["viewport.scale"]) * 100.0))
		k["gfx_textures"] = "half" if float(rb["viewport.mip_bias"]) >= 0.999 else "full"
	if rb.has("shadows.enabled"):
		if not bool(rb["shadows.enabled"]):
			k["gfx_shadows"] = "off"
		else:
			k["gfx_shadows"] = {"orthogonal": "low", "parallel_2": "medium", "parallel_4": "high"}.get(rb["shadows.mode"], "")
	if rb.has("ao.ssao"):
		k["gfx_lighting"] = "dynamic" if bool(rb["ao.sdfgi"]) else ("baked_plus" if bool(rb["ao.ssao"]) else "baked")
		if not bool(rb["reflections.ssr"]):
			k["gfx_reflections"] = "probes"
		else:
			k["gfx_reflections"] = "enhanced" if int(rb["reflections.ssr_steps"]) >= 128 else "screen_space"
		k["gfx_effects"] = "low" if not bool(rb["glow.enabled"]) else ("high" if float(rb["glow.threshold"]) < 1.2 else "medium")
		k["gfx_motion_blur"] = "light" if has_motion_blur else "off"
	if rb.has("draw.far"):
		var far := float(rb["draw.far"])
		var names := {250: "near", 400: "far", 900: "very_far"} if renderer == "gl_compatibility" \
				else {250: "near", 900: "far", 1500: "very_far"}
		k["gfx_draw"] = names.get(roundi(far), "")
	return k


## True when the WorldEnvironment carries an enabled motion blur effect.
static func motion_blur_on(world_env: WorldEnvironment) -> bool:
	if world_env == null or world_env.compositor == null:
		return false
	for e: CompositorEffect in world_env.compositor.compositor_effects:
		if e != null and e.get_script() == MotionBlur and e.enabled:
			return true
	return false


# --- restoring -----------------------------------------------------------

static func _capture(vp: Viewport) -> void:
	if _saved.has("viewport"):
		return
	_saved["viewport"] = weakref(vp)
	_saved["vp"] = {
		"scaling_3d_mode": vp.scaling_3d_mode, "scaling_3d_scale": vp.scaling_3d_scale,
		"fsr_sharpness": vp.fsr_sharpness, "msaa_3d": vp.msaa_3d, "screen_space_aa": vp.screen_space_aa,
		"use_taa": vp.use_taa, "use_debanding": vp.use_debanding,
		"anisotropic_filtering_level": vp.anisotropic_filtering_level,
		"texture_mipmap_bias": vp.texture_mipmap_bias, "mesh_lod_threshold": vp.mesh_lod_threshold,
	}
	_saved["max_fps"] = Engine.max_fps


static func _capture_globals() -> void:
	_saved["globals"] = true


## Puts back everything apply() changed. Safe to call twice or with no apply.
static func restore() -> void:
	if _saved.has("viewport"):
		var vp := (_saved["viewport"] as WeakRef).get_ref() as Viewport
		if vp != null and is_instance_valid(vp):
			var vals: Dictionary = _saved["vp"]
			for prop: String in vals:
				vp.set(prop, vals[prop])
		Engine.max_fps = int(_saved["max_fps"])
	if _saved.has("globals"):
		RenderingServer.directional_shadow_atlas_set_size(int(ProjectSettings.get_setting(PS_ATLAS, 4096)),
				bool(ProjectSettings.get_setting(PS_ATLAS_16, true)))
		RenderingServer.directional_soft_shadow_filter_set_quality(
				int(ProjectSettings.get_setting(PS_FILTER, RenderingServer.SHADOW_QUALITY_SOFT_LOW)))
		RenderingServer.screen_space_roughness_limiter_set_active(bool(ProjectSettings.get_setting(PS_LIMITER, true)),
				float(ProjectSettings.get_setting(PS_LIMITER_AMOUNT, 0.25)), float(ProjectSettings.get_setting(PS_LIMITER_LIMIT, 0.18)))
		RenderingServer.environment_set_ssao_quality(int(ProjectSettings.get_setting(PS_SSAO + "quality", 2)),
				bool(ProjectSettings.get_setting(PS_SSAO + "half_size", true)),
				float(ProjectSettings.get_setting(PS_SSAO + "adaptive_target", 0.5)),
				int(ProjectSettings.get_setting(PS_SSAO + "blur_passes", 2)),
				float(ProjectSettings.get_setting(PS_SSAO + "fadeout_from", 50.0)),
				float(ProjectSettings.get_setting(PS_SSAO + "fadeout_to", 300.0)))
		RenderingServer.environment_set_ssil_quality(int(ProjectSettings.get_setting(PS_SSIL + "quality", 2)),
				bool(ProjectSettings.get_setting(PS_SSIL + "half_size", true)),
				float(ProjectSettings.get_setting(PS_SSIL + "adaptive_target", 0.5)),
				int(ProjectSettings.get_setting(PS_SSIL + "blur_passes", 4)),
				float(ProjectSettings.get_setting(PS_SSIL + "fadeout_from", 50.0)),
				float(ProjectSettings.get_setting(PS_SSIL + "fadeout_to", 300.0)))
	for l: Variant in _sharpen_layers:
		if is_instance_valid(l):
			(l as Node).queue_free()
	_sharpen_layers = []
	_saved = {}
	rs_state = {}
	last_profile = {}


## True while apply() has changed something restore() has not put back.
static func holds_changes() -> bool:
	return not _saved.is_empty()


## What restore() would put the viewport back to (for the tests).
static func saved_viewport() -> Dictionary:
	return _saved.get("vp", {}).duplicate()
