extends "res://games/unleashed/tracks/lowtide/preview.gd"
## Lowtide Quarter's hidden shortcuts seen from the driver's seat: the same
## place, light and tiers as preview.gd, with views at chase camera height
## (2.2 m) for each shortcut in track.json "shortcuts":
##   <id>_approach_far / _approach_near  on the racing line 60 m and 20 m
##                                       before the gap (should read as scenery)
##   <id>_entry                          the gap when you know where to look
##   <id>_inside, <id>_inside2           in the shortcut
##   <id>_exit                           the way back onto the lap
##   <id>_top_gap / _top_mid / _top_exit straight down, 90 m across
## Run (a window opens, shots are drawn off screen and saved, then it quits):
##   godot --path <project> res://games/unleashed/tracks/lowtide/shortcut_preview.tscn -- --tier high --shots <dir>

const EYE := 2.2


func _all_views() -> Array:
	var out: Array = []
	var race: Array = data["race"]
	for sc: Dictionary in data.get("shortcuts", []):
		var id := str(sc["id"])
		var open_s := float((sc["openings"] as Array)[0][0])
		var pts := PackedVector3Array()
		for row: Array in sc["centre"]:
			pts.append(Vector3(row[0], row[1], row[2]))
		var n := pts.size()
		var low: Array = sc.get("low_roofs", [])
		for v: Array in [["approach_far", open_s - 60.0], ["approach_near", open_s - 20.0]]:
			var s := float(v[1])
			var eye := _race(s) + Vector3.UP * EYE
			var tgt := _race(s + 24.0) + Vector3.UP * 1.2
			out.append([id + "_" + str(v[0]), eye, tgt, 65.0])
		# the gap, from the lap's edge on its side, looking along the shortcut
		var k_gap := _k_at(pts, 0.42 * (float(sc["length_m"]) if low.is_empty() else float(low[0][0])))
		var side := 1.0 if str(sc["side"]) == "left" else -1.0
		var s_eye := open_s - 10.0
		var eye_e := _pos(s_eye, side * 1.5) + Vector3.UP * 1.6
		out.append([id + "_entry", eye_e, pts[k_gap] + Vector3.UP * 1.4, 60.0])
		# straight down over the gap and over the middle (orthographic, 90 m across)
		for v: Array in [["top_gap", _k_at(pts, 0.2 * float(sc["length_m"]))], ["top_mid", _k_at(pts, 0.5 * float(sc["length_m"]))],
				["top_exit", _k_at(pts, 0.85 * float(sc["length_m"]))]]:
			var c := pts[int(v[1])]
			out.append([id + "_" + str(v[0]), c + Vector3(0, 120, 0.01), c, -90.0])
		var u_in := float(low[0][0]) + 25.0 if not low.is_empty() else float(sc["length_m"]) * 0.42
		var u_in2 := float(low[0][1]) - 40.0 if not low.is_empty() else float(sc["length_m"]) * 0.6
		for v: Array in [["inside", u_in], ["inside2", u_in2], ["exit", float(sc["length_m"]) - 34.0]]:
			var k := _k_at(pts, float(v[1]))
			var kt := mini(n - 1, k + 11)
			out.append([id + "_" + str(v[0]), pts[k] + Vector3.UP * EYE, pts[kt] + Vector3.UP * 1.2, 65.0])
	return out


func _k_at(pts: PackedVector3Array, u: float) -> int:
	return clampi(int(round(u / 2.0)), 0, pts.size() - 1)


func _race(s: float) -> Vector3:
	var race: Array = data["race"]
	return _pos(s, float(race[_index(s)]))


## Shots drawn into a 1600 x 900 SubViewport with the main viewport's
## settings and forced draws, so they come out right even when the window
## is covered or on another desktop (the window then draws nothing).
func _shots(dir: String, only: String) -> void:
	set_process(false)
	DirAccess.make_dir_recursive_absolute(dir)
	var vp := get_viewport()
	_sub = SubViewport.new()
	_sub.size = Vector2i(1600, 900)
	_sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	for prop: String in ["msaa_3d", "screen_space_aa", "use_taa", "use_debanding", "anisotropic_filtering_level",
			"mesh_lod_threshold", "scaling_3d_mode", "scaling_3d_scale", "texture_mipmap_bias", "fsr_sharpness"]:
		_sub.set(prop, vp.get(prop))
	add_child(_sub)
	_cam2 = Camera3D.new()
	_cam2.near = 0.1
	_sub.add_child(_cam2)
	_cam2.current = true
	var want := only.split(",", false)
	await _draw_frames(90)
	for v: Array in _all_views():
		if not want.is_empty() and not want.has(String(v[0])):
			continue
		_apply(v)
		await _draw_frames(45)
		var img := _sub.get_texture().get_image()
		var path := dir.path_join("%s_%s_%s.png" % [tier, light, v[0]])
		img.save_png(path)
		print("shot ", path, " renderer ", RenderingServer.get_current_rendering_method())
	get_tree().quit()


var _sub: SubViewport
var _cam2: Camera3D


func _draw_frames(n: int) -> void:
	for _k in n:
		await get_tree().process_frame
		RenderingServer.force_draw(false, 1.0 / 60.0)


func _apply(v: Array) -> void:
	_apply_main(v)
	if _cam2 != null:
		_cam2.projection = camera.projection
		_cam2.size = camera.size
		_cam2.far = camera.far
		_cam2.fov = camera.fov
		_cam2.global_transform = camera.global_transform


func _apply_main(v: Array) -> void:
	if float(v[3]) < 0.0:
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera.size = -float(v[3])
		camera.far = 400.0
	else:
		camera.projection = Camera3D.PROJECTION_PERSPECTIVE
		camera.fov = float(v[3])
	var eye: Vector3 = v[1]
	camera.global_transform = Transform3D(Basis.looking_at((v[2] as Vector3) - eye, Vector3.UP), eye)
