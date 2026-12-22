extends "res://games/unleashed/tracks/lowtide/shortcut_preview.gd"
## Road brightness round the whole lap: a chase camera (2.2 m up on the
## racing line, looking 26 m ahead) every --step metres (default 40), no car
## and no headlights (the worst case between street lamps). For each view it
## measures the mean brightness (sRGB luma, 0..255) of the road in the middle
## of the screen (x 30..70 %, y 58..90 %) and prints one line; at the end the
## darkest view and a verdict against --floor (default FLOOR).
##   godot --path <project> res://games/unleashed/tracks/lowtide/lighting/road_light_check.tscn -- --tier low --out <dir>
## (--out saves the darkest and the brightest frame; add --rendering-method
## gl_compatibility for the phone renderer.)

## Set from the 2.2 m chase frame judged the darkest still readable (lane,
## edge lines and the next bend clear, no car, no headlights): Cooper Lane at
## s 240 on both renderers, 31.6 (high) and 30.6 (low) after the night fill
## was raised (build-lowtide3/road/*_2_cooper_s0240.png).
const FLOOR := 30.0

var step := 40.0
var floor_luma := FLOOR
var out := ""


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	for k in args.size():
		match args[k]:
			"--step":
				step = float(args[k + 1])
			"--floor":
				floor_luma = float(args[k + 1])
			"--out":
				out = args[k + 1]
	super._ready()
	_scan.call_deferred()


func _all_views() -> Array:
	var v: Array = []
	var s := 0.0
	while s < length:
		var eye := _race(s) + Vector3.UP * EYE
		v.append(["s%04d" % int(s), eye, _race(s + 26.0) + Vector3.UP * 1.0, 65.0])
		s += step
	return v


func _luma(img: Image) -> float:
	var w := img.get_width()
	var h := img.get_height()
	var sum := 0.0
	var n := 0
	for y in range(int(h * 0.58), int(h * 0.9), 6):
		for x in range(int(w * 0.3), int(w * 0.7), 6):
			var c := img.get_pixel(x, y)
			sum += 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
			n += 1
	return sum / maxf(n, 1.0) * 255.0


func _scan() -> void:
	set_process(false)
	var vp := get_viewport()
	_sub = SubViewport.new()
	_sub.size = Vector2i(800, 450)
	_sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	for prop: String in ["msaa_3d", "screen_space_aa", "use_debanding", "anisotropic_filtering_level",
			"mesh_lod_threshold", "scaling_3d_mode", "scaling_3d_scale"]:
		_sub.set(prop, vp.get(prop))
	add_child(_sub)
	_cam2 = Camera3D.new()
	_cam2.near = 0.1
	_sub.add_child(_cam2)
	_cam2.current = true
	await _draw_frames(60)
	var worst := 1e9
	var worst_at := ""
	var best := -1.0
	var sum := 0.0
	var n := 0
	var worst_img: Image
	var best_img: Image
	for v: Array in _all_views():
		_apply(v)
		await _draw_frames(12)
		var img := _sub.get_texture().get_image()
		var l := _luma(img)
		print("ROADLIGHT %s %s luma %.1f" % [tier, v[0], l])
		sum += l
		n += 1
		if l < worst:
			worst = l
			worst_at = String(v[0])
			worst_img = img
		if l > best:
			best = l
			best_img = img
	if not out.is_empty():
		DirAccess.make_dir_recursive_absolute(out)
		worst_img.save_png(out.path_join("%s_darkest_%s.png" % [tier, worst_at]))
		best_img.save_png(out.path_join("%s_brightest.png" % tier))
	var ok := worst >= floor_luma
	print("ROADLIGHT %s %s: darkest %.1f at %s, mean %.1f, brightest %.1f, floor %.1f (%d views, renderer %s)" % [
		tier, "PASS" if ok else "FAIL", worst, worst_at, sum / maxf(n, 1.0), best, floor_luma, n,
		RenderingServer.get_current_rendering_method()])
	get_tree().quit(0 if ok else 1)
