extends SceneTree
## Rendering tiers (S14), headless:
##   godot --headless --path <project> --script res://games/unleashed/tests/render_test.gd
## - every tier profile loads, has every section, and its budget numbers are
##   DESIGN.md section 10's (frame time, draw calls, triangles, texture memory)
## - a preset's own values give back its tier file unchanged
## - every gfx_* key and every value it can take reads back from the engine
##   (viewport, environment, sun, camera, the place's near meshes) on both
##   renderers; values a renderer cannot draw read back as what it draws
## - restore() puts back every viewport value and the frame cap
## - Auto resolution: down one step after 3 s over target and not before,
##   never under the floor, 30 offered after 10 s at the floor, up again with
##   room, never above native, held back after a bounce, blind step up
##   without the GPU's time
## - Apex is not offered and its hook exists; the sharpen pass follows scale
## - the photoreal pass: a tier's ambient_tint (phones and High) tints the
##   place's ambient colour, the same however often apply runs, and a tier
##   without one keeps the place's colour; the phone renderer's multiply
##   decals (contact shadow) draw as alpha blended black there
## Last line: RENDER PASS <n> checks, or RENDER FAIL <reasons>.

const RenderProfile := preload("res://games/unleashed/render/render_profile.gd")
const AutoResolution := preload("res://games/unleashed/render/auto_resolution.gd")
const Schema := preload("res://games/unleashed/settings/schema.gd")

const BUDGETS := {
	"low": {"frame_ms": 16.67, "draw_calls": 120, "triangles": 150000, "texture_mb": 150},
	"medium": {"frame_ms": 16.67, "draw_calls": 200, "triangles": 300000, "texture_mb": 250},
	"high": {"frame_ms": 16.67, "draw_calls": 1500, "triangles": 1200000, "texture_mb": 1024},
	"ultra": {"frame_ms": 16.67, "draw_calls": 2500, "triangles": 3000000, "texture_mb": 1536},
}
const SECTIONS := ["viewport", "shadows", "light", "reflections", "ao", "glow", "fog", "grade", "draw",
		"textures", "effects", "budget"]
## what the phone renderer draws for a value it cannot draw (engine
## documentation for this build, and DESIGN.md: no SSAO on phones)
const PHONE_DRAWS := {
	"gfx_aa": {"fxaa": "off", "taa_fsr": "msaa4"},
	"gfx_lighting": {"baked_plus": "baked", "dynamic": "baked"},
	"gfx_reflections": {"screen_space": "probes", "enhanced": "probes"},
	"gfx_motion_blur": {"light": "off"},
	"gfx_textures": {"half": "full"},
}

var checks := 0
var failures: Array[String] = []
var notes: Array[String] = []


func ok(cond: bool, what: String) -> bool:
	checks += 1
	if not cond:
		failures.append(what)
	return cond


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_profiles()
	await _keys("forward_plus")
	await _keys("gl_compatibility")
	await _restore()
	_auto()
	_apex()
	await _sharpen()
	_tint()
	RenderProfile.restore()
	for n in notes:
		print("NOTE " + n)
	if failures.is_empty():
		print("RENDER PASS %d checks" % checks)
		quit(0)
	else:
		print("RENDER FAIL %d of %d checks: %s" % [failures.size(), checks, "; ".join(failures.slice(0, 12))])
		quit(1)


# --- profiles ------------------------------------------------------------

func _profiles() -> void:
	for tier: String in RenderProfile.TIERS:
		var p := RenderProfile.load_tier(tier)
		if not ok(not p.is_empty(), "tier %s does not load" % tier):
			continue
		ok(p.get("tier") == tier, "tier %s names itself %s" % [tier, p.get("tier")])
		for s: String in SECTIONS:
			ok(p.has(s) and p[s] is Dictionary, "tier %s has no %s section" % [tier, s])
		var b: Dictionary = p.get("budget", {})
		for k: String in BUDGETS[tier]:
			ok(b.has(k) and is_equal_approx(float(b[k]), float(BUDGETS[tier][k])),
					"tier %s budget %s is %s, DESIGN.md says %s" % [tier, k, b.get(k), BUDGETS[tier][k]])
		var v: Dictionary = p["viewport"]
		ok(float(v["scale"]) <= 1.0 and float(v["scale_floor"]) >= 0.5 and float(v["scale_floor"]) <= float(v["scale"]),
				"tier %s scale %s floor %s: Auto never above native nor under 50%%" % [tier, v["scale"], v["scale_floor"]])
		# a preset's own values give back the tier file
		var values: Dictionary = Schema.PRESETS[tier].duplicate()
		values["gfx_preset"] = tier
		var renderer: String = p["renderer"]
		var r := RenderProfile.resolve(values, renderer)
		for s: String in ["shadows", "ao", "reflections", "glow", "draw"]:
			for k: String in p[s]:
				ok(str(r[s][k]) == str(p[s][k]) or (s == "shadows" and k == "realtime"),
						"preset %s changed %s.%s from %s to %s" % [tier, s, k, p[s][k], r[s][k]])
		# phones: nothing the phone renderer cannot draw, no SSAO, no real-time sun shadow
		if renderer == "gl_compatibility":
			ok(not r["ao"]["ssao"] and not r["reflections"]["ssr"] and not r["ao"]["sdfgi"] and r["viewport"]["scaling_mode"] == "bilinear",
					"tier %s turns on something the phone renderer cannot draw" % tier)
			ok(not bool(r["shadows"]["realtime"]), "tier %s draws real-time sun shadows on the phone renderer" % tier)
			ok(not bool(r["glow"]["enabled"]) or tier != "low", "Low has glow on")
		ok(String(r["grade"]["tonemap"]) == "agx", "tier %s is not on the shared tone map" % tier)
	ok(RenderProfile.load_tier("apex").is_empty(), "Apex loads, but it is not built yet")


# --- every key reads back -------------------------------------------------

func _scene() -> Dictionary:
	var vp := SubViewport.new()
	vp.size = Vector2i(320, 180)
	get_root().add_child(vp)
	var root := Node3D.new()
	vp.add_child(root)
	var we := WorldEnvironment.new()
	we.environment = Environment.new()
	we.environment.sky = Sky.new()
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	root.add_child(sun)
	var cam := Camera3D.new()
	root.add_child(cam)
	var near := MeshInstance3D.new()
	near.name = "s00_props_near"
	var box := BoxMesh.new()
	box.size = Vector3(200, 8, 100)
	near.mesh = box
	root.add_child(near)
	return {"vp": vp, "we": we, "sun": sun, "cam": cam, "root": root}


func _keys(renderer: String) -> void:
	var sc := _scene()
	await process_frame
	var phone := renderer == "gl_compatibility"
	var caps := {"desktop": not phone, "forward_plus": not phone, "rendering_device": not phone,
			"refresh": 120.0, "touch": phone, "tilt": phone, "phone_haptics": phone, "ram_gb": 8.0}
	var base_tier := "medium" if phone else "high"
	for key: String in RenderProfile.PATCH_KEYS + PackedStringArray(["gfx_resolution", "gfx_fps"]):
		var row := Schema.row(key)
		for id: String in row["ids"]:
			if not Schema.choice_allowed(key, id, caps) and key != "gfx_resolution":
				continue
			if key == "gfx_resolution" and id in ["125", "150", "200"] and phone:
				continue
			var values: Dictionary = Schema.PRESETS[base_tier].duplicate()
			values["gfx_preset"] = base_tier
			values[key] = id
			var p := RenderProfile.resolve(values, renderer)
			# the test runs on one renderer: say which the profile is for
			RenderProfile.apply(p, sc["vp"], sc["we"], sc["sun"], sc["cam"], sc["root"])
			var rb := RenderProfile.readback(sc["vp"], (sc["we"] as WorldEnvironment).environment, sc["sun"], sc["cam"], sc["root"])
			var keys := RenderProfile.read_keys(rb, RenderProfile.motion_blur_on(sc["we"]), renderer)
			var want := id
			if phone:
				want = String(PHONE_DRAWS.get(key, {}).get(id, id))
			if key == "gfx_resolution" and id == "auto":
				want = str(roundi(float(p["viewport"]["scale"]) * 100.0))
			ok(String(keys.get(key, "?")) == want, "%s %s=%s reads back as %s (want %s)" % [renderer, key, id, keys.get(key, "?"), want])
			if key == "gfx_textures" and id == "half" and phone:
				_note("the phone renderer ignores mip bias, so Textures Half draws full textures there; half-size phone textures must come from the import (follow up)")
			if key == "gfx_aa" and id == "fxaa" and phone:
				_note("the settings offer FXAA on phones, but the phone renderer has no FXAA: it draws no anti aliasing")
	# draw distance keeps the backdrop: the camera's far plane stays put
	ok(is_equal_approx((sc["cam"] as Camera3D).far, 12000.0), "draw distance cut the camera's far plane")
	# the sun's shadow level reads back on phones too, with no real-time shadow
	if phone:
		ok(not (sc["sun"] as DirectionalLight3D).shadow_enabled, "phone tier drew a real-time sun shadow")
	(sc["vp"] as Node).queue_free()
	await process_frame


func _note(text: String) -> void:
	if not notes.has(text):
		notes.append(text)


# --- restore ------------------------------------------------------------------

func _restore() -> void:
	RenderProfile.restore()
	var vp := get_root()
	var before := {
		"scaling_3d_mode": vp.scaling_3d_mode, "scaling_3d_scale": vp.scaling_3d_scale,
		"fsr_sharpness": vp.fsr_sharpness, "msaa_3d": vp.msaa_3d, "screen_space_aa": vp.screen_space_aa,
		"use_taa": vp.use_taa, "use_debanding": vp.use_debanding,
		"anisotropic_filtering_level": vp.anisotropic_filtering_level,
		"texture_mipmap_bias": vp.texture_mipmap_bias, "mesh_lod_threshold": vp.mesh_lod_threshold,
	}
	var fps_before := Engine.max_fps
	var values := {"gfx_preset": "ultra", "gfx_resolution": "70", "gfx_fps": "120", "gfx_textures": "half"}
	var p := RenderProfile.resolve(values, "forward_plus")
	RenderProfile.apply(p, vp, null, null)
	await process_frame
	var changed := 0
	for prop: String in before:
		if vp.get(prop) != before[prop]:
			changed += 1
	ok(changed >= 6, "apply changed only %d viewport values" % changed)
	ok(Engine.max_fps == 120, "frame cap not applied")
	ok(RenderProfile.holds_changes(), "apply did not record what it changed")
	RenderProfile.restore()
	await process_frame
	for prop: String in before:
		ok(vp.get(prop) == before[prop], "restore left %s at %s (was %s)" % [prop, vp.get(prop), before[prop]])
	ok(Engine.max_fps == fps_before, "restore left the frame cap at %d" % Engine.max_fps)
	ok(not RenderProfile.holds_changes() and RenderProfile.rs_state.is_empty(), "restore kept state")
	RenderProfile.restore()   # twice is harmless
	ok(Engine.max_fps == fps_before, "a second restore changed the frame cap")


# --- Auto resolution -------------------------------------------------------

func _feed(a: RefCounted, seconds: float, frame_ms: float, gpu_ms: float, dt: float = 1.0 / 60.0) -> int:
	var changes := 0
	var t := 0.0
	while t < seconds - 1e-6:
		if a.feed(frame_ms, dt, gpu_ms):
			changes += 1
		t += dt
	return changes


func _auto() -> void:
	var a := AutoResolution.new(1.0, 0.67, 16.67)
	ok(is_equal_approx(a.scale, 1.0), "Auto does not start at native")
	# over target for 2.9 s: no change; past 3 s: one step down
	ok(_feed(a, 2.9, 22.0, 20.0) == 0 and is_equal_approx(a.scale, 1.0), "Auto stepped down before 3 s")
	ok(_feed(a, 0.2, 22.0, 20.0) == 1 and is_equal_approx(a.scale, 0.9), "Auto did not step down after 3 s (at %.2f)" % a.scale)
	# a spike that clears does not count
	var b := AutoResolution.new(1.0, 0.67, 16.67)
	_feed(b, 2.0, 22.0, 20.0)
	_feed(b, 0.1, 15.0, 12.0)
	ok(_feed(b, 2.0, 22.0, 20.0) == 0, "Auto added up two separate spells")
	# keeps going down, never under the floor; offers 30 after 10 s there
	_feed(a, 60.0, 40.0, 38.0)
	ok(is_equal_approx(a.scale, 0.67), "Auto went to %.2f, floor 0.67" % a.scale)
	ok(a.offer_30, "30 frames not offered after 10 s at the floor")
	var c := AutoResolution.new(1.0, 0.67, 16.67)
	_feed(c, 30.0, 40.0, 38.0)
	ok(c.scale >= 0.67 - 1e-4, "Auto under the floor")
	# room on the GPU: back up, one step at a time, never above native
	var ups := _feed(a, 120.0, 16.6, 8.0)
	ok(is_equal_approx(a.scale, 1.0), "Auto did not climb back to native (at %.2f)" % a.scale)
	ok(ups >= 5, "Auto climbed in %d steps, want one step at a time" % ups)
	_feed(a, 60.0, 16.6, 5.0)
	ok(a.scale <= 1.0 + 1e-4, "Auto went above native")
	# a step up that does not hold is not tried again for a while
	var d := AutoResolution.new(1.0, 0.67, 16.67)
	_feed(d, 3.1, 22.0, 20.0)
	ok(is_equal_approx(d.scale, 0.9), "setup: no first step down")
	var waited := 0.0
	while d.scale < 0.999 and waited < 30.0:
		d.feed(16.6, 1.0 / 60.0, 10.0)
		waited += 1.0 / 60.0
	ok(is_equal_approx(d.scale, 1.0), "setup: no step up with room (at %.2f)" % d.scale)
	_feed(d, 3.1, 22.0, 20.0)
	ok(is_equal_approx(d.scale, 0.9), "bounce: no step down after the failed step up")
	_feed(d, 20.0, 16.6, 10.0)
	ok(is_equal_approx(d.scale, 0.9), "bounce: Auto tried the failed level again within 30 s")
	_feed(d, 20.0, 16.6, 10.0)
	ok(is_equal_approx(d.scale, 1.0), "bounce: Auto never tried again after the hold")
	# no GPU time (a renderer that does not say): a careful step up when steady
	var e := AutoResolution.new(1.0, 0.67, 16.67)
	_feed(e, 3.1, 22.0, 0.0)
	ok(is_equal_approx(e.scale, 0.9), "blind: no step down from frame time alone")
	_feed(e, 11.0, 16.6, 0.0)
	ok(is_equal_approx(e.scale, 0.9), "blind: stepped up too soon")
	_feed(e, 2.0, 16.6, 0.0)
	ok(is_equal_approx(e.scale, 1.0), "blind: never stepped up")
	# a tier that starts under native never climbs above its start
	var f := AutoResolution.new(0.8, 0.6, 16.67)
	_feed(f, 60.0, 16.6, 4.0)
	ok(f.scale <= 0.8 + 1e-4, "Auto climbed above the tier's start (%.2f)" % f.scale)
	ok(f.percent() == roundi(f.scale * 100.0), "percent() for the settings screen is wrong")
	# a 30 fps target: 33.3 ms
	var g := AutoResolution.new(1.0, 0.5, 33.33)
	ok(_feed(g, 5.0, 30.0, 25.0) == 0, "Auto stepped down at 30 ms on a 30 fps target")


func _apex() -> void:
	ok(not RenderProfile.TIERS.has(RenderProfile.APEX_TIER), "Apex is listed as a tier")
	ok(RenderProfile.new().has_method("apex_extensions") or (RenderProfile as Script).get_script_method_list().any(
			func(m: Dictionary) -> bool: return m["name"] == "apex_extensions"), "the Apex hook is missing")
	for tier: String in RenderProfile.TIERS:
		var text := FileAccess.get_file_as_string(RenderProfile.TIERS_DIR + tier + ".json").to_lower()
		ok(not text.contains("ray trac"), "tier %s mentions ray tracing" % tier)


# --- sharpening follows the scale on the phone renderer --------------------

func _sharpen() -> void:
	var sc := _scene()
	await process_frame
	var values := {"gfx_preset": "medium", "gfx_resolution": "70"}
	var p := RenderProfile.resolve(values, "gl_compatibility")
	RenderProfile.apply(p, sc["vp"], null, null)
	await process_frame
	ok(RenderProfile.sharpen_amount(sc["vp"]) > 0.0, "no sharpening at 70% on Medium")
	RenderProfile.set_scale(p, sc["vp"], 1.0)
	ok(RenderProfile.sharpen_amount(sc["vp"]) == 0.0, "sharpening left on at native")
	var hp := RenderProfile.resolve({"gfx_preset": "high", "gfx_resolution": "70"}, "forward_plus")
	RenderProfile.apply(hp, sc["vp"], null, null)
	var vp: Viewport = sc["vp"]
	ok(vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR and vp.fsr_sharpness <= 0.25, "High below native is not FSR with sharpening")
	ok(vp.texture_mipmap_bias < -0.4, "High below native has no negative mip bias (%.2f)" % vp.texture_mipmap_bias)
	RenderProfile.set_scale(hp, vp, 1.0)
	ok(vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_BILINEAR and is_equal_approx(vp.texture_mipmap_bias, 0.0),
			"High at native still upscales or biases")
	RenderProfile.restore()
	(sc["vp"] as Node).queue_free()
	await process_frame


# --- photoreal pass ------------------------------------------------------------

func _tint() -> void:
	var base := Color(0.92, 0.72, 0.54)
	for tier: String in ["low", "medium", "high", "ultra"]:
		var p := RenderProfile.load_tier(tier)
		var tint: Variant = p["light"].get("ambient_tint", null)
		var env := Environment.new()
		env.ambient_light_color = base
		RenderProfile.apply_environment(p, env)
		RenderProfile.apply_environment(p, env)
		var want := base
		if tint is Array:
			want = Color(base.r * float(tint[0]), base.g * float(tint[1]), base.b * float(tint[2]))
		ok(env.ambient_light_color.is_equal_approx(want), "%s: ambient tint applied once (%s, want %s)" % [
				tier, env.ambient_light_color, want])
		if tier in ["low", "medium"]:
			ok(tint is Array and (tint as Array).size() == 3, "%s: the phone tier tints its ambient to match Forward+" % tier)
	var code := FileAccess.get_file_as_string("res://games/unleashed/render/contact_shadow.gdshader")
	ok(code.contains("RENDERER_COMPATIBILITY") and code.contains("blend_mix"),
			"contact shadow: alpha blended black on the phone renderer (its in-pass tonemap breaks multiply)")

