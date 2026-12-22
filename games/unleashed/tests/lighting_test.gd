extends SceneTree
## Lighting and exposure across tiers and renderers (S14). Needs a window (no
## --headless); runs itself a second time on the other renderer:
##   godot --path <project> --resolution 1280x720 --script res://games/unleashed/tests/lighting_test.gd
## Checks, for every tier on each renderer (Low and Medium on the phone
## renderer, High and Ultra on Forward+):
## - the grey card scene (render/calibration.gd) under Saltline's sun and sky:
##   the sunlit grey card's brightness on Low (phone renderer) within 5% of
##   High (Forward+), Medium within 5% of High too; the same for the grey card
##   with the sun blocked (a second calibration point, for the shade)
## - the white card does not clip (brightest channel under 250 of 255)
## - shade never crushes: the grey card with the sun blocked stays at or above
##   SHADE_FLOOR (the fin's shade on Forward+; with the sun's light removed on
##   the phone renderer, where shade comes from the baked sun visibility)
## - the five standard Saltline views and the hero view: pure white (all
##   channels 254 or more) covers at most WHITE_MAX of the picture, and the
##   mean brightness sits inside MEAN_BAND
## - the photoreal pass: at the six chase height spots (preview SPOTS) the
##   road renders on every tier and renderer (its shaders compiled: not black,
##   not magenta), neutral asphalt (red over blue 0.8 to 1.4), each phone tier
##   within ROAD_MATCH of High at the same spot; Saltline's lighting carries
##   reflection probes on the desktop tiers that leave the driving surface out
##   of their reflection mask, and none on the phone tiers; the camera car
##   probe (place.gd make_car_probe) exists on desktop only
## - beside the road: at the six spots, with the crowd, scatter and props,
##   the frame's draw calls and primitives stay within the tier's budget
##   (render/tiers/<tier>.json, DESIGN.md section 10)
## Last line: LIGHTING PASS <n> checks, or LIGHTING FAIL <reasons>.

const RenderProfile := preload("res://games/unleashed/render/render_profile.gd")
const SaltlineLighting := preload("res://games/unleashed/tracks/saltline/lighting/saltline_lighting.gd")
const Calibration := preload("res://games/unleashed/render/calibration.gd")
const PREVIEW := "res://games/unleashed/tracks/saltline/preview.tscn"

## grey card brightness may differ by this much between tiers and renderers
const MATCH := 0.05
const WHITE_CLIP := 250.0
## the shaded 18% grey card, 0..255 on screen
const SHADE_FLOOR := 50.0
## share of the picture allowed at pure white
const WHITE_MAX := 0.005
const MEAN_BAND := Vector2(70.0, 175.0)
## the road at a chase height spot: a phone tier's brightness within this of High's
const ROAD_MATCH := 0.2
const SURFACE_LAYER := 1 << 10

var checks := 0
var failures: Array[String] = []
var renderer := ""


func ok(cond: bool, what: String) -> bool:
	checks += 1
	if not cond:
		failures.append(what)
	return cond


func _initialize() -> void:
	_run.call_deferred()


func _tiers() -> Array:
	return ["low", "medium"] if renderer == "gl_compatibility" else ["high", "ultra"]


func _run() -> void:
	renderer = RenderingServer.get_current_rendering_method()
	var child := OS.get_cmdline_user_args().has("--child")
	if DisplayServer.get_name() == "headless":
		print("LIGHTING FAIL needs a window: run without --headless")
		quit(1)
		return
	var mine := {}
	for tier: String in _tiers():
		mine[tier] = await _cards(tier)
	var views := await _views()
	for key: String in views:
		if key.ends_with("_roads"):
			mine[key.get_slice("_", 0)]["roads"] = views[key]
		elif key.ends_with("_probes"):
			mine[key.get_slice("_", 0)]["probes"] = views[key]
		else:
			mine[key]["views"] = views[key]
	if child:
		print("LIGHTCHILD " + JSON.stringify({"renderer": renderer, "tiers": mine}))
		quit(0)
		return
	var other := _other()
	var all := mine.duplicate()
	for tier: String in other:
		all[tier] = other[tier]
	_judge(all)
	for tier: String in ["low", "medium", "high", "ultra"]:
		if all.has(tier):
			var t: Dictionary = all[tier]
			print("CARD %s (%s): grey %.1f  white %.1f (brightest %.0f)  shade %.1f  sun blocked %.1f" % [tier, t["renderer"],
					t["grey"], t["white"], t["white_max"], t["shade"], t["ambient_grey"]])
			for r: Dictionary in t.get("roads", []):
				print("ROAD %s %s: %.0f %.0f %.0f, %d draw calls, %d primitives" % [tier, r["name"], r["r"], r["g"], r["b"],
						r.get("calls", -1), r.get("prims", -1)])
			for v: Dictionary in t.get("views", []):
				print("VIEW %s %s: mean %.1f  pure white %.3f%%" % [tier, v["name"], v["mean"], float(v["white"]) * 100.0])
	if failures.is_empty():
		print("LIGHTING PASS %d checks" % checks)
		quit(0)
	else:
		print("LIGHTING FAIL %d of %d checks: %s" % [failures.size(), checks, "; ".join(failures.slice(0, 12))])
		quit(1)


## The same test on the other renderer, in a second process.
func _other() -> Dictionary:
	var method := "forward_plus" if renderer == "gl_compatibility" else "gl_compatibility"
	var out: Array = []
	var size := get_root().get_visible_rect().size
	var args := ["--path", ProjectSettings.globalize_path("res://"), "--rendering-method", method,
			"--resolution", "%dx%d" % [size.x, size.y], "--script", "res://games/unleashed/tests/lighting_test.gd", "--", "--child"]
	OS.execute(OS.get_executable_path(), args, out, true)
	for line: String in "\n".join(out).split("\n"):
		if line.begins_with("LIGHTCHILD "):
			var d: Variant = JSON.parse_string(line.substr(11))
			if d is Dictionary:
				return (d as Dictionary)["tiers"]
	ok(false, "the %s run gave no results" % method)
	return {}


func _settle(frames: int) -> void:
	for k in frames:
		await process_frame
	await RenderingServer.frame_post_draw


## The grey card scene for one tier, as the race would light it.
func _cards(tier: String) -> Dictionary:
	var root := Node3D.new()
	get_root().add_child(root)
	var p := RenderProfile.resolve({"gfx_preset": tier, "gfx_resolution": "100"})
	var lit := SaltlineLighting.build(p)
	root.add_child(lit)
	var cal := Calibration.build(root, SaltlineLighting.sun_dir())
	(cal["camera"] as Camera3D).current = true
	var we: WorldEnvironment = lit.get_node("Environment")
	var sun: DirectionalLight3D = lit.get_node("Sun")
	RenderProfile.apply(p, get_root(), we, sun, cal["camera"])
	await _settle(40)
	var m := Calibration.measure(get_root().get_texture().get_image(), cal)
	# the sun blocked: what a shaded surface gets from the sky alone
	sun.visible = false
	await _settle(20)
	m["ambient_grey"] = Calibration.measure(get_root().get_texture().get_image(), cal)["grey"]
	m["renderer"] = renderer
	RenderProfile.restore()
	root.queue_free()
	await _settle(2)
	return m


## The five views and the hero, through the preview's own cameras.
func _views() -> Dictionary:
	Engine.time_scale = 0.0
	var preview: Node = (load(PREVIEW) as PackedScene).instantiate()
	get_root().add_child(preview)
	await _settle(5)
	(preview.get("overlay") as Label).visible = false
	preview.set("paused", true)
	var out := {}
	var shots: Array = (preview.get_script() as Script).get_script_constant_map()["SHOTS"].duplicate()
	shots.append(["hero"])
	for tier: String in _tiers():
		preview.call("_load_tier", tier)
		await _settle(40)
		var list: Array = []
		for sh: Array in shots:
			preview.call("_shot_view", sh)
			await _settle(20)
			var img := get_root().get_texture().get_image()
			list.append(_stats(img, String(sh[0])))
		out[tier] = list
		# the road at the six chase height spots (time stands still in this
		# test, so the turbines' shadows fall the same on every tier)
		var roads: Array = []
		for sp: Array in (preview.get_script() as Script).get_script_constant_map()["SPOTS"]:
			preview.call("_view", sp[1], sp[2], sp[3], sp[4], sp[5])
			await _settle(20)
			roads.append(_road(get_root().get_texture().get_image(), String(sp[0])))
			roads[-1]["calls"] = Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
			roads[-1]["prims"] = Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		out[tier + "_roads"] = roads
		# probes in the place's lighting, and the camera car probe
		var lit: Node = preview.get("lighting")
		var probes := lit.get_node_or_null("Probes")
		var n_probes := 0
		var masked := true
		if probes != null:
			for pr: Node in probes.get_children():
				if pr is ReflectionProbe:
					n_probes += 1
					masked = masked and ((pr as ReflectionProbe).reflection_mask & SURFACE_LAYER) == 0
		var cp: Variant = load("res://games/unleashed/tracks/saltline/place.gd").call("make_car_probe", tier)
		out[tier + "_probes"] = {"count": n_probes, "masked": masked, "car_probe": cp != null}
		if cp is Node:
			(cp as Node).free()
	preview.queue_free()
	await _settle(2)
	Engine.time_scale = 1.0
	RenderProfile.restore()
	return out


func _stats(img: Image, name: String) -> Dictionary:
	var w := img.get_width()
	var h := img.get_height()
	var sum := 0.0
	var white := 0
	var n := 0
	for y in range(0, h, 2):
		for x in range(0, w, 2):
			var c := img.get_pixel(x, y)
			sum += 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
			if c.r >= 0.996 and c.g >= 0.996 and c.b >= 0.996:
				white += 1
			n += 1
	return {"name": name, "mean": sum / n * 255.0, "white": float(white) / n}


## Mean colour of the road in front of the chase camera (the lower middle of
## the picture), 0..255.
func _road(img: Image, name: String) -> Dictionary:
	var w := img.get_width()
	var h := img.get_height()
	var acc := Vector3.ZERO
	var n := 0
	for y in range(int(h * 0.72), int(h * 0.94), 3):
		for x in range(int(w * 0.31), int(w * 0.69), 3):
			var c := img.get_pixel(x, y)
			acc += Vector3(c.r, c.g, c.b)
			n += 1
	acc = acc / maxf(n, 1) * 255.0
	return {"name": name, "r": acc.x, "g": acc.y, "b": acc.z}


func _judge(all: Dictionary) -> void:
	for tier: String in ["low", "medium", "high", "ultra"]:
		ok(all.has(tier), "no results for %s" % tier)
	if not (all.has("low") and all.has("high")):
		return
	var high := float(all["high"]["grey"])
	for tier: String in ["low", "medium", "ultra"]:
		if all.has(tier):
			var g := float(all[tier]["grey"])
			ok(absf(g - high) / high <= MATCH, "grey card on %s is %.1f, High %.1f: %.1f%% apart (at most 5%%)" % [
					tier, g, high, absf(g - high) / high * 100.0])
	# two points: the shaded grey card matches too (Ultra's SDFGI changes the
	# sky light by design, so it is left out of this one)
	var high_shade := float(all["high"]["ambient_grey"])
	for tier: String in ["low", "medium"]:
		if all.has(tier):
			var a := float(all[tier]["ambient_grey"])
			ok(absf(a - high_shade) / high_shade <= MATCH, "shaded grey card on %s is %.1f, High %.1f: %.1f%% apart" % [
					tier, a, high_shade, absf(a - high_shade) / high_shade * 100.0])
	for tier: String in all:
		var t: Dictionary = all[tier]
		ok(float(t["white_max"]) < WHITE_CLIP, "the white card clips on %s (%.0f)" % [tier, t["white_max"]])
		ok(float(t["white"]) > float(t["grey"]) * 1.35, "white and grey cards too close on %s" % tier)
		ok(float(t["ambient_grey"]) >= SHADE_FLOOR, "shade crushes on %s: grey card with the sun blocked %.1f (floor %.0f)" % [
				tier, t["ambient_grey"], SHADE_FLOOR])
		if t["renderer"] == "forward_plus":
			ok(float(t["shade"]) >= SHADE_FLOOR, "the fin's shade crushes on %s: %.1f" % [tier, t["shade"]])
		for v: Dictionary in t.get("views", []):
			ok(float(v["white"]) <= WHITE_MAX, "%s %s: %.2f%% of the picture is pure white (at most %.1f%%)" % [
					tier, v["name"], float(v["white"]) * 100.0, WHITE_MAX * 100.0])
			ok(float(v["mean"]) >= MEAN_BAND.x and float(v["mean"]) <= MEAN_BAND.y,
					"%s %s: mean brightness %.1f outside %.0f to %.0f" % [tier, v["name"], v["mean"], MEAN_BAND.x, MEAN_BAND.y])
		ok(t.get("views", []).size() == 6, "%s has %d views, want 6" % [tier, t.get("views", []).size()])
		# the photoreal pass: the road, the probes
		var roads: Array = t.get("roads", [])
		ok(roads.size() == 6, "%s has %d road spots, want 6" % [tier, roads.size()])
		for k in roads.size():
			var r: Dictionary = roads[k]
			var lum := (float(r["r"]) + float(r["g"]) + float(r["b"])) / 3.0
			var magenta := float(r["r"]) > float(r["g"]) * 1.6 and float(r["b"]) > float(r["g"]) * 1.6
			ok(lum > 20.0 and lum < 200.0 and not magenta, "%s %s: the road does not render (mean %.0f %.0f %.0f)" % [
					tier, r["name"], r["r"], r["g"], r["b"]])
			var rb := float(r["r"]) / maxf(float(r["b"]), 1.0)
			ok(rb >= 0.8 and rb <= 1.4, "%s %s: the road is not neutral asphalt (red over blue %.2f)" % [tier, r["name"], rb])
			if tier in ["low", "medium"] and all.has("high") and (all["high"].get("roads", []) as Array).size() == 6:
				var hr: Dictionary = all["high"]["roads"][k]
				var hl := (float(hr["r"]) + float(hr["g"]) + float(hr["b"])) / 3.0
				ok(absf(lum - hl) / hl <= ROAD_MATCH, "%s %s: road %.0f against High %.0f (at most %.0f%% apart)" % [
						tier, r["name"], lum, hl, ROAD_MATCH * 100.0])
		var budget: Dictionary = RenderProfile.load_tier(tier)["budget"]
		for r: Dictionary in roads:
			ok(float(r.get("calls", 1e9)) <= float(budget["draw_calls"]) and float(r.get("prims", 1e9)) <= float(budget["triangles"]),
					"%s %s: %d draw calls, %d primitives (budget %d, %d)" % [tier, r["name"], r.get("calls", -1),
					r.get("prims", -1), budget["draw_calls"], budget["triangles"]])
		var pr: Dictionary = t.get("probes", {})
		if tier in ["high", "ultra"]:
			ok(int(pr.get("count", 0)) >= 10, "%s: %d reflection probes along the lap, want 10 or more" % [tier, pr.get("count", 0)])
			ok(bool(pr.get("masked", false)), "%s: a lap probe reflects on the driving surface" % tier)
			ok(bool(pr.get("car_probe", false)), "%s: no camera car probe" % tier)
		else:
			ok(int(pr.get("count", -1)) == 0 and not bool(pr.get("car_probe", true)), "%s: probes on a phone tier" % tier)
