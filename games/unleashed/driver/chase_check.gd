extends SceneTree
## Does the driver read at a glance from the chase camera? (needs a window)
##   Godot --path U --resolution 960x540 --script res://games/unleashed/driver/chase_check.gd [-- tag]
## Starts a real race (race/race.gd) on Saltline (day) and Lowtide (night) with each
## fitted look as the player's car, waits behind the grid in the game's own chase
## camera, renders the frame with and without the driver, and measures how much the
## driver changes what is seen there: the mean brightness change over a disc on the
## head and shoulders (centred 60 % of the way from the helmet to the neck), divided by the brightness there without the driver (rear glass, roof,
## seat behind it). Pass: at least MIN_CONTRAST, and at night the helmet's own
## brightness above MIN_LUMA (so it is not a black hole).
## Final line:  CHASE PASS <n> views   or   CHASE FAIL <car@place: numbers> ...
## Saves build-driver/chase_<tag>_<place>_<look>.png and a crop sheet chase_<tag>_sheet.png.
## The scripted Blade look (cars/blade.json) is not drawn in a race (look_map draws
## blade_gt), so it is checked on blade_gt's behalf.

const Race := preload("res://games/unleashed/race/race.gd")
const Driver := preload("res://games/unleashed/driver/driver.gd")
const OUT := "res://build-driver/"
## roster id raced -> the look it draws
const CARS := {"blade": "blade_gt", "tempest": "gen_wedge", "lumen": "gen_rosso", "arc": "gen_coupe",
		"meridian": "gen_volt", "bruiser": "bruiser", "pip": "pip", "skiff": "skiff"}
const PLACES := ["saltline", "lowtide"]
const MIN_CONTRAST := 0.35
const MIN_LUMA := 0.06

var tag := "check"
var results: Array = []
var crops: Array = []


func _initialize() -> void:
	var a: Array = OS.get_cmdline_user_args()
	if not a.is_empty():
		tag = str(a[0])
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var only: Array = OS.get_cmdline_user_args().slice(1)
	for place: String in PLACES:
		for roster: String in CARS:
			if not only.is_empty() and not (roster in only) and not (CARS[roster] in only):
				continue
			await _view(place, roster)
	var bad: Array = []
	for r: Dictionary in results:
		print("%-9s %-9s stands out %.2f helmet %.3f without %.3f radius %.0f px %s" % [r["place"], r["look"], r["contrast"],
				r["helmet"], r["around"], r["radius"], "ok" if r["ok"] else "LOW"])
		if not r["ok"]:
			bad.append("%s@%s %.2f" % [r["look"], r["place"], r["contrast"]])
	_sheet()
	print("CHASE PASS %d views" % results.size() if bad.is_empty() else "CHASE FAIL " + ", ".join(bad))
	quit()


func _view(place: String, roster: String) -> void:
	var race: Node = Race.start({"mode": "circuit", "laps": 1, "track": place, "player_car": roster, "difficulty": "pro",
			"seed": 3, "tier": "high", "intro": false})
	root.add_child(race)
	for i in 200:
		await process_frame
	# the race display (count down ring, speed) off, so only the scene is measured
	for n: Node in root.find_children("*", "CanvasLayer", true, false):
		(n as CanvasLayer).visible = false
	for i in 3:
		await process_frame
	var cam: Camera3D = null
	for c: Node in root.find_children("*", "Camera3D", true, false):
		if (c as Camera3D).current and c.get_viewport() != root:
			cam = c as Camera3D
	if cam == null:
		cam = root.get_viewport().get_camera_3d()
	var drv: Node3D = null
	var mgr: Object = race.get("manager")
	var me: Object = mgr.call("get_car", "p1") if mgr != null else null
	var node: Node = me.get("node") if me != null else null
	if node != null and node.get_node_or_null("Body") != null:
		drv = Driver.of(node.get_node("Body"))
	if cam == null or drv == null:
		results.append({"place": place, "look": CARS[roster], "contrast": 0.0, "helmet": 0.0, "around": 0.0, "radius": 0.0, "ok": false})
		race.queue_free()
		await process_frame
		return
	await RenderingServer.frame_post_draw
	var img := cam.get_viewport().get_texture().get_image()
	# the head and shoulders together: on the low mid engine cars the roof line hides the
	# helmet itself from the chase camera's height, and the shoulders carry the read
	var head: Vector3 = drv.global_transform * Driver._v(Driver.rig()["helmet_centre"])
	var neck: Vector3 = drv.global_transform * Driver._v(Driver.rig()["joints"]["neck"])
	var hc := head.lerp(neck, 0.6)
	# unproject works in the viewport's own size; the image may be the window's
	var k := Vector2(img.get_size()) / cam.get_viewport().get_visible_rect().size
	var px := cam.unproject_position(hc) * k
	var edge := cam.unproject_position(hc + cam.global_transform.basis.x * 0.15 * drv.scale.x) * k
	var r := maxf(px.distance_to(edge), 3.0)
	# the same frame without the driver: what the eye would see in that spot otherwise
	drv.visible = false
	for i in 2:
		await process_frame
	await RenderingServer.frame_post_draw
	var bare := cam.get_viewport().get_texture().get_image()
	drv.visible = true
	var h := _mean(img, px, 0.0, r * 1.1)
	var around := _mean(bare, px, 0.0, r * 1.1)
	var contrast := _diff(img, bare, px, r * 1.1) / maxf(around, 0.05)
	var ok := contrast >= MIN_CONTRAST and (place != "lowtide" or h >= MIN_LUMA)
	results.append({"place": place, "look": CARS[roster], "contrast": contrast, "helmet": h, "around": around, "radius": r, "ok": ok})
	img.save_png(ProjectSettings.globalize_path("%schase_%s_%s_%s.png" % [OUT, tag, place, CARS[roster]]))
	var side := int(r * 5.0)
	var crop := img.get_region(Rect2i(clampi(int(px.x) - side, 0, img.get_width() - 2 * side), clampi(int(px.y) - side, 0, img.get_height() - 2 * side), 2 * side, 2 * side))
	crop.resize(240, 240)
	crops.append(crop)
	race.queue_free()
	for i in 3:
		await process_frame


## Mean brightness change per pixel between two frames over a disc.
func _diff(a: Image, b: Image, c: Vector2, r: float) -> float:
	var sum := 0.0
	var n := 0
	for y in range(int(c.y - r), int(c.y + r) + 1):
		for x in range(int(c.x - r), int(c.x + r) + 1):
			if x < 0 or y < 0 or x >= a.get_width() or y >= a.get_height() or Vector2(x, y).distance_to(c) > r:
				continue
			sum += absf(a.get_pixel(x, y).get_luminance() - b.get_pixel(x, y).get_luminance())
			n += 1
	return sum / maxf(n, 1)


func _mean(img: Image, c: Vector2, r0: float, r1: float) -> float:
	var sum := 0.0
	var n := 0
	for y in range(int(c.y - r1), int(c.y + r1) + 1):
		for x in range(int(c.x - r1), int(c.x + r1) + 1):
			if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
				continue
			var d := Vector2(x, y).distance_to(c)
			if d < r0 or d > r1:
				continue
			sum += img.get_pixel(x, y).get_luminance()
			n += 1
	return sum / maxf(n, 1)


func _sheet() -> void:
	if crops.is_empty():
		return
	var cols := 8
	var rows := int(ceil(crops.size() / float(cols)))
	var sheet := Image.create(240 * cols, 240 * rows, false, Image.FORMAT_RGBA8)
	for i in crops.size():
		var c: Image = crops[i]
		c.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(c, Rect2i(0, 0, 240, 240), Vector2i((i % cols) * 240, (i / cols) * 240))
	sheet.save_png(ProjectSettings.globalize_path("%schase_%s_sheet.png" % [OUT, tag]))
