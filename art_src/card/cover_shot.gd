extends SceneTree
## The card cover, rendered in the game itself: Saltline with its own lighting (the
## preview scene, tracks/saltline/preview.tscn, at the tier given) and the game's Blade
## (cars/car_look.gd, default paint) moved from the grid to the Saltbowl's exit, then one
## still per view below. Nothing in the game is changed: this only moves the preview's
## parked car and camera.
## Run from the game project (one line, a window is needed):
##   godot --resolution 2880x1620 --path code/games/unleashed
##     --script res://art_src/card/cover_shot.gd -- --tier ultra --out <dir> [--view <name>]
##     [--try "name:s:lateral:forward:left:up:fov:aim_left:aim_up;..."]
## Saves <dir>/cover_<view>.png at the window's size and prints COVER SAVED lines.
## Views: [name, s along the lap (m), lateral (m), camera forward, left, up (m from the
## car), fov, aim left of the car (m, puts the car right of centre), aim up (m)].

const PREVIEW := "res://games/unleashed/tracks/saltline/preview.tscn"
## The card's cover: the Saltbowl's exit at golden hour, Blade facing the camera in front
## three quarter, the low sun glowing between the turbines behind it, the car centred
## (a phone tile shows only the middle 42% of a 16:9 cover) with the road below it
## left calm for the tile's name.
const VIEWS := [
	["cover", 1100.0, 0.0, 6.4, 5.0, 0.9, 40.0, 0.2, 0.9],
]

var _preview: Node3D
var _out := ""
var _only := ""
var _views: Array = VIEWS.duplicate()


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for k in args.size():
		if args[k] == "--out":
			_out = args[k + 1]
		elif args[k] == "--view":
			_only = args[k + 1]
		elif args[k] == "--try":
			# other views to try instead: name:s:lateral:forward:left:up:fov:aim_left:aim_up;...
			_views = []
			for spec in args[k + 1].split(";", false):
				var f := spec.split(":")
				var row: Array = [f[0]]
				for n in range(1, f.size()):
					row.append(float(f[n]))
				_views.append(row)
	if _out.is_empty():
		print("COVER FAIL no --out")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	_preview = (load(PREVIEW) as PackedScene).instantiate()
	root.add_child(_preview)
	_run.call_deferred()


func _settle(frames: int) -> void:
	for k in frames:
		await process_frame
	await RenderingServer.frame_post_draw


func _run() -> void:
	await _settle(10)
	_preview.set("paused", true)
	var overlay: Label = _preview.get("overlay")
	if overlay != null:
		overlay.visible = false
	var parked: Node3D = _preview.get("parked")
	var camera: Camera3D = _preview.get("camera")
	if parked == null or camera == null:
		print("COVER FAIL the preview has no parked car or camera")
		quit(1)
		return
	# No lettering on the cover: the race trim (number panel, sponsor marks) goes off, as in
	# the game's garage look, the same as the card's hero model.
	var car_look: Script = load(_preview.get("CAR_LOOK"))
	for look in parked.get_children():
		if look is Node3D and look.has_meta("car_id"):
			car_look.call("set_decals", look, false)
	for v: Array in _views:
		if not _only.is_empty() and v[0] != _only:
			continue
		var s: float = v[1]
		var p: Vector3 = _preview.call("_pos", s, v[2])
		var ahead: Vector3 = _preview.call("_pos", s + 4.0, v[2])
		var behind: Vector3 = _preview.call("_pos", s - 4.0, v[2])
		var forward := Vector3(ahead.x - behind.x, 0.0, ahead.z - behind.z).normalized()
		var left := Vector3.UP.cross(forward).normalized()
		# car_look's car drives toward its holder's -Z (scripts/car.gd: forward is -basis.z):
		# turn the holder so the car faces along the lap, wheels on the road
		parked.global_transform = Transform3D(Basis(Vector3.UP, atan2(-forward.x, -forward.z)), p)
		# the camera follows the lap too (on a bend a straight offset would leave the road)
		var eye: Vector3 = _preview.call("_pos", s + float(v[3]), float(v[2]) + float(v[4])) + Vector3.UP * float(v[5])
		var look := p + Vector3.UP * float(v[8])
		var to_car := (look - eye).normalized()
		var right := to_car.cross(Vector3.UP).normalized()
		var aim := look - right * float(v[7])
		camera.fov = float(v[6])
		camera.global_transform = Transform3D(Basis.looking_at(aim - eye, Vector3.UP), eye)
		await _settle(60)
		var image := root.get_texture().get_image()
		var path := _out.path_join("cover_%s.png" % v[0])
		image.save_png(path)
		print("COVER SAVED %s %dx%d" % [path, image.get_width(), image.get_height()])
	quit(0)
