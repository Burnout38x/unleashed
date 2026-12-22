extends "res://games/unleashed/tracks/saltline/preview.gd"
## Saltline's hidden shortcuts seen from the driver's seat: the same place,
## light and tiers as preview.gd, with views at chase camera height (2.2 m)
## for each shortcut in track.json "shortcuts":
##   <id>_approach_far / _approach_near  on the racing line 60 m and 20 m
##                                       before the gap (should read as scenery)
##   <id>_entry                          the gap when you know where to look
##   <id>_inside, <id>_inside2           in the shortcut
##   <id>_exit                           the way back onto the lap
##   <id>_top                            straight down over its middle
## Run (a window opens, shots are saved, then it quits):
##   godot --path <project> res://games/unleashed/tracks/saltline/shortcut_preview.tscn -- --tier high --cuts <dir>

const EYE := 2.2
var cuts_dir := ""


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	for k in args.size():
		if args[k] == "--cuts" and k + 1 < args.size():
			cuts_dir = args[k + 1]
	super._ready()
	if not cuts_dir.is_empty():
		overlay.visible = false
		paused = true
		_cuts.call_deferred(cuts_dir)


func _cut_views() -> Array:
	var out: Array = []
	for sc: Dictionary in data.get("shortcuts", []):
		var id := str(sc["id"])
		var open_s := float((sc["openings"] as Array)[0][0])
		var pts := PackedVector3Array()
		for row: Array in sc["centre"]:
			pts.append(Vector3(row[0], row[1], row[2]))
		var n := pts.size()
		var L := float(sc["length_m"])
		var low: Array = sc.get("low_roofs", [])
		var water: Array = sc.get("water", [])
		for v: Array in [["approach_far", open_s - 60.0], ["approach_near", open_s - 20.0]]:
			var s := float(v[1])
			var eye := _pos(s, _race(s)) + Vector3.UP * EYE
			var tgt := _pos(s + 26.0, _race(s + 26.0)) + Vector3.UP * 1.2
			out.append([id + "_" + str(v[0]), eye, tgt, 65.0])
		var side := 1.0 if str(sc["side"]) == "left" else -1.0
		var s_eye := open_s - 12.0
		var w := float((data["centre"] as Array)[int(s_eye / step) % centre.size()][3])
		var eye_e := _pos(s_eye, side * (w * 0.5 - 1.0)) + Vector3.UP * 1.7
		var u_gap := 60.0 if low.is_empty() else float(low[0][0]) - 10.0
		out.append([id + "_entry", eye_e, pts[_k(pts, u_gap)] + Vector3.UP * 1.0, 60.0])
		var u_in := (float(low[0][0]) + 14.0) if not low.is_empty() else (float(water[0][0]) + 8.0 if not water.is_empty() else L * 0.4)
		var u_in2 := (float(low[0][0]) - 26.0) if not low.is_empty() else (float(water[1][0]) - 14.0 if water.size() > 1 else L * 0.6)
		for v: Array in [["inside", u_in], ["inside2", u_in2], ["exit", L - 40.0]]:
			var k := _k(pts, float(v[1]))
			var kt := mini(n - 1, k + 12)
			out.append([id + "_" + str(v[0]), pts[k] + Vector3.UP * EYE, pts[kt] + Vector3.UP * 1.3, 65.0])
		var c := pts[n / 2]
		out.append([id + "_top", c + Vector3(0, 220, 0.01), c, -1.0])
	return out


func _k(pts: PackedVector3Array, u: float) -> int:
	return clampi(int(round(u / 2.0)), 0, pts.size() - 1)


func _cuts(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	await _settle(40)
	for v: Array in _cut_views():
		if float(v[3]) < 0.0:
			camera.projection = Camera3D.PROJECTION_ORTHOGONAL
			camera.size = 260.0
		else:
			camera.projection = Camera3D.PROJECTION_PERSPECTIVE
			camera.fov = float(v[3])
		var eye: Vector3 = v[1]
		camera.global_transform = Transform3D(Basis.looking_at((v[2] as Vector3) - eye, Vector3.UP), eye)
		await _settle(30)
		var path := dir.path_join("%s_%s.png" % [tier, v[0]])
		get_viewport().get_texture().get_image().save_png(path)
		print("saved ", path)
	get_tree().quit(0)
