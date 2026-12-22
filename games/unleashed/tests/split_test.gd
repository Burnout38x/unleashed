extends SceneTree
# needs-window
## Split screen test (DESIGN.md 5B, S3 item 8): needs a window (run without
## --headless). For 2 players side by side, 2 stacked, 3 (with the race map)
## and 4 in quarters it checks that each view follows the right car (its own
## camera, its car in front of it and on screen, its display bound to that car
## and showing its place), that no view overlaps another, that no block of a
## view's display overlaps another or leaves its view, and that no text is
## under 12 dp. It saves a screenshot of each layout, and one of a rail car on
## the grid beside a physics car, into build/split/ at the project root (outside the shipped folder).
## Final line:
##   SPLIT PASS <n> checks     (exit 0)
##   SPLIT FAIL <reason>       (exit 1)
## Run: godot --path <project> --script res://games/unleashed/tests/split_test.gd

const Race := preload("res://games/unleashed/race/race.gd")
const Manager := preload("res://games/unleashed/race/race_manager.gd")
const RaceCar := preload("res://games/unleashed/race/race_car.gd")
const CarModel := preload("res://games/unleashed/race/car_model.gd")
const UiScale := preload("res://games/unleashed/race/ui_scale.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const OUT_DIR := "res://build/split/"
const DEVICES := ["keys_left", "keys_right", "pad:0", "pad:1"]

var checks := 0
var failed := ""
var shots: Array = []


func _initialize() -> void:
	InputSetup.ensure_actions()
	DisplayServer.window_set_size(Vector2i(1600, 900))
	_run.call_deferred()


func _check(ok: bool, sentence: String, detail: String = "") -> bool:
	if not failed.is_empty():
		return false
	checks += 1
	print("%s %s%s" % ["ok  " if ok else "FAIL", sentence, (" (" + detail + ")") if not detail.is_empty() else ""])
	if not ok:
		failed = sentence + ((": " + detail) if not detail.is_empty() else "")
	return ok


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _until(cond: Callable, frames: int) -> bool:
	for i in frames:
		if cond.call():
			return true
		await process_frame
	return cond.call()


func _shot(name_: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var path := ProjectSettings.globalize_path(OUT_DIR + name_ + ".png")
	img.save_png(path)
	shots.append(path)


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("SPLIT FAIL needs a window: run without --headless")
		quit(1)
		return
	await _frames(3)
	await _rail_beside_physics()
	for layout: Array in [[2, "side"], [2, "stacked"], [3, "quarters"], [4, "quarters"]]:
		if failed.is_empty():
			await _layout(int(layout[0]), str(layout[1]))
	Events.reset()
	print("screenshots: " + ", ".join(shots))
	if failed.is_empty():
		print("SPLIT PASS %d checks" % checks)
		quit(0)
	else:
		print("SPLIT FAIL %s" % failed)
		quit(1)


## One human on the grid with a rail car beside it: the owner's rule shot.
func _rail_beside_physics() -> void:
	var race: Node = Race.start({"mode": "circuit", "laps": 1, "grid": 3, "player_slot": 1, "rail_paces": [0.8, 0.8]})
	root.add_child(race)
	var m: Node = race.get("manager")
	await _until(func() -> bool: return m.get("state") == Manager.GRID, 120)
	var cam: Camera3D = race.get("camera")
	var p1: RaceCar = m.call("get_car", "p1")
	var rail: RaceCar = m.call("get_car", "vex")
	# A low three quarter view of both cars from the front.
	var mid := (p1.position() + rail.position()) * 0.5
	var fwd := -p1.node.global_transform.basis.z
	cam.set_physics_process(false)
	(race.get("hud") as CanvasLayer).visible = false
	cam.global_position = mid + fwd * 9.0 + Vector3.UP * 2.2 + p1.node.global_transform.basis.x * 3.0
	cam.look_at(mid + Vector3.UP * 0.6, Vector3.UP)
	await _frames(10)
	await _shot("rail_beside_physics")
	var prim := CarModel.has_primitive(rail.node) or CarModel.has_primitive(p1.node)
	var rail_body: Node = rail.node.get_node_or_null("Body")
	_check(not prim and rail_body != null and rail_body.has_meta("model_path"),
			"a rail car on the grid shows the real car model beside the physics car, no primitive body",
			str(rail_body.get_meta("model_path")) if rail_body != null else "no body")
	race.queue_free()
	await _frames(3)


func _layout(n: int, style: String) -> void:
	var slots: Array = []
	for i in n:
		slots.append({"kind": "human", "device": DEVICES[i], "car": "blade", "name": "P%d" % (i + 1)})
	slots.append({"id": "vex", "kind": "rail", "pace": 0.8})
	slots.append({"id": "sable", "kind": "rail", "pace": 0.75})
	var race: Node = Race.start({"mode": "circuit", "laps": 2, "split": style, "slots": slots})
	root.add_child(race)
	var m: Node = race.get("manager")
	await _until(func() -> bool: return m.get("state") == Manager.RACING, 600)
	# Spread the humans round the track so each view shows a different place.
	for i in n:
		m.call("place_on_line", "p%d" % (i + 1), 30.0 + i * 45.0, 20.0)
	await _frames(40)
	var views: Array = race.get("views")
	var label := "%d players %s" % [n, style]
	var size := root.get_visible_rect().size
	var follow_ok := views.size() == n
	var detail := []
	for i in views.size():
		var v: Dictionary = views[i]
		var rc: RaceCar = v["car"]
		var vp: SubViewport = v["viewport"]
		var cam: Camera3D = v["camera"]
		var hud: Node = v["hud"]
		var at := cam.unproject_position(rc.position())
		var vs := Vector2(vp.size)
		var on_screen := not cam.is_position_behind(rc.position()) and at.x > vs.x * 0.2 and at.x < vs.x * 0.8 \
				and at.y > vs.y * 0.3 and at.y < vs.y
		# Nothing of the world (walls, ramps, ground) stands between the camera and its car.
		var space := cam.get_world_3d().direct_space_state
		var ray := PhysicsRayQueryParameters3D.create(cam.global_position, rc.position() + Vector3.UP * 0.4, 1)
		ray.exclude = [(rc.node as CollisionObject3D).get_rid()]
		on_screen = on_screen and space.intersect_ray(ray).is_empty()
		var place_text := str((hud.get("_place") as Label).text)
		var bound: bool = hud.get("race_car") == rc and cam.get("target") == rc.node and vp.get_camera_3d() == cam \
				and place_text == UiScale.ordinal(rc.rank)
		follow_ok = follow_ok and on_screen and bound and rc.id == "p%d" % (i + 1)
		detail.append("%s at %s, shows %s" % [rc.id, str(at.round()), place_text])
	_check(follow_ok, "%s: each view follows its own car with its own place" % label, "; ".join(detail))
	var overlap := ""
	for i in views.size():
		var a: Rect2 = views[i]["rect"]
		if a.position.x < 0 or a.position.y < 0 or a.end.x > size.x + 0.5 or a.end.y > size.y + 0.5:
			overlap = "%s leaves the window" % views[i]["id"]
		for j in range(i + 1, views.size()):
			if a.intersects(views[j]["rect"]):
				overlap = "%s and %s" % [views[i]["id"], views[j]["id"]]
	var map: Control = race.get("race_map")
	if n == 3:
		var mr := Rect2(map.position, map.size) if map != null else Rect2()
		for v: Dictionary in views:
			if map == null or mr.intersects(v["rect"]):
				overlap = "race map"
	_check(overlap.is_empty(), "%s: no view overlaps another%s" % [label, " (the race map fills the fourth quarter)" if n == 3 else ""], overlap)
	var smallest := INF
	var clash := ""
	for v: Dictionary in views:
		var hud: Node = v["hud"]
		smallest = minf(smallest, float(hud.call("smallest_text_dp")))
		var blocks: Dictionary = hud.call("block_rects")
		var vs := Vector2((v["viewport"] as SubViewport).size)
		var names := blocks.keys()
		for i in names.size():
			var a: Rect2 = blocks[names[i]]
			if a.position.x < -0.5 or a.position.y < -0.5 or a.end.x > vs.x + 0.5 or a.end.y > vs.y + 0.5:
				clash = "%s %s leaves its view (%s in %s)" % [v["id"], names[i], str(a), str(vs)]
			for j in range(i + 1, names.size()):
				if a.intersects(blocks[names[j]]):
					clash = "%s: %s and %s" % [v["id"], names[i], names[j]]
	_check(clash.is_empty() and smallest >= 12.0, "%s: no display block overlaps another or leaves its view; text at 12 dp or more" % label,
			"%s smallest text %.1f dp" % [clash, smallest])
	await _shot("split_%d_%s" % [n, style])
	race.queue_free()
	await _frames(5)
