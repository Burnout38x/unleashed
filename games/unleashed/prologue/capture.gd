extends SceneTree
## Captures every beat of the opening at the window's size, in story order,
## and one sheet of them all. Run with a window (one size per run):
##   godot --path <project> --resolution 1600x900 --script res://games/unleashed/prologue/capture.gd -- --out build-prologue/wide
##   ... --resolution 915x412 ... -- --out build-prologue/phone --touch
## Then the two sizes side by side: -- --sheet build-prologue  (reads wide/ and phone/).
## The race frames put the car where each hint is needed and charge it by hand.

const Prologue := preload("res://games/unleashed/prologue/prologue.gd")
const Progress := preload("res://games/unleashed/prologue/progress.gd")
const Style := preload("res://games/unleashed/style/style.gd")
const T := preload("res://games/unleashed/style/tokens.gd")

var out := "build-prologue/wide"
var touch := false
var p: Node
var n := 0
var names: Array = []


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--out")
	if i >= 0 and i + 1 < args.size():
		out = args[i + 1]
	touch = args.has("--touch")
	var sheet := args.find("--sheet")
	if sheet >= 0:
		_sheet.call_deferred(args[sheet + 1])
		return
	_run.call_deferred()


func _abs(path: String) -> String:
	return ProjectSettings.globalize_path("res://").path_join(path)


func _frames(k: int) -> void:
	for j in k:
		await process_frame


func _play(seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		p.call("advance", 1.0 / 30.0)
		t += 1.0 / 30.0
		await process_frame


func _shot(label: String) -> void:
	await _frames(3)
	n += 1
	var img := root.get_texture().get_image()
	var file := "%02d_%s.png" % [n, label]
	img.save_png(_abs(out).path_join(file))
	names.append(file)
	var ov: Node = p.get("overlay") if p != null else null
	print("captured ", file, " line: ", ov.call("line_text") if ov != null else "", " clock ", p.get("clock") if p != null else 0)


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(_abs(out))
	Progress.clear_memory()
	p = Prologue.new()
	p.options = {"memory": true, "manual": true, "device": "touch" if touch else "keys", "reduced": false}
	root.add_child(p)
	await _frames(10)
	# 1 Who you are.
	await _play(2.4)
	await _shot("shift_title")
	await _play(9.0)
	await _shot("shift_corner_blade")
	await _wait("slot")
	await _play(1.6)
	await _shot("slot_door")
	await _play(4.4)
	await _shot("slot_bay")
	await _play(8.0)
	await _shot("slot_stands")
	# 2 The choice.
	await _wait("pick")
	await _play(1.5)
	await _shot("pick_tempest")
	(p.get("pick") as Node).call("select", 2)
	await _play(1.6)
	await _shot("pick_meridian")
	(p.get("pick") as Node).call("take")
	await _frames(20)
	# 3 The grid and the race.
	await _play(2.6)
	await _shot("grid_establish")
	await _play(3.4)
	await _shot("grid_sable")
	await _wait("race")
	var race: Node = p.get("race")
	var m: Node = race.get("manager")
	if touch and race.get("touch") != null:
		(race.get("touch") as Object).call("set_force_visible", true)
	while str(m.get("state")) != "Racing":
		await process_frame
	await _frames(30)
	var coach: Node = p.get("coach")
	var me: Object = m.get("player")
	var car: Node = me.get("node")
	var zones: Array = coach.get("zones")
	for step: String in ["throttle", "brake", "drift", "boost", "unleash"]:
		if step == "brake" or step == "drift":
			var z: Array = zones[0] if step == "brake" else zones[1]
			m.call("place_on_line", "p1", float(z[0]) - 70.0, 40.0)
		if step == "boost":
			m.call("place_on_line", "p1", 1500.0, 50.0)
			me.call("add_charge", 1.5)
		if step == "unleash":
			me.call("add_charge", 3.0)
		# The game's own chase camera, put straight behind the car after the move, then given time to settle.
		var cam: Variant = race.get("camera")
		if cam is Camera3D:
			(cam as Camera3D).current = true
			if (cam as Object).has_method("snap"):
				cam.call("snap")
		await _frames(20)
		coach.set("current", "")
		coach.call("_show", step)
		await _frames(8)
		await _shot("race_" + step)
	coach.call("_hide_current", "done")
	# 4 The line: finish the race in second place for the frame.
	var total := 2.0 * float((m.get("track") as Node3D).get("length"))
	m.call("set_progress", "sable", total + 8.0, 40.0)
	m.call("set_progress", "p1", total + 4.0, 40.0)
	var behind := 0
	for rc: Object in m.get("cars"):
		var cid := str(rc.get("id"))
		if cid != "sable" and cid != "p1":
			behind += 1
			m.call("set_progress", cid, total + 4.0 - 6.0 * behind, 40.0)
	for j in 3000:
		if str(p.get("beat")) == "after":
			break
		await process_frame
	await _play(1.6)
	await _shot("after_orbit")
	await _play(5.8)
	await _shot("after_wide")
	await _wait("stand")
	await _play(3.0)
	await _shot("stand_return")
	await _play(10.6)
	await _shot("stand_vex")
	await _wait("own")
	await _play(2.6)
	await _shot("own_blade")
	await _play(8.6)
	await _shot("own_card")
	print("CAPTURE DONE %d frames in %s" % [n, out])
	quit(0)


func _wait(id: String) -> void:
	var guard := 0
	while str(p.get("beat")) != id and guard < 4000:
		p.call("advance", 1.0 / 30.0)
		guard += 1
		await process_frame


## One sheet: the wide and phone frames side by side, in story order, labelled.
func _sheet(dir: String) -> void:
	var wide: Array = []
	var phone: Array = []
	for f in DirAccess.get_files_at(_abs(dir).path_join("wide")):
		if f.ends_with(".png"):
			wide.append(f)
	wide.sort()
	for f in DirAccess.get_files_at(_abs(dir).path_join("phone")):
		if f.ends_with(".png"):
			phone.append(f)
	phone.sort()
	var cell_w := 800
	var wide_h := 450
	var phone_h := int(round(800.0 * 412.0 / 915.0))
	var row_h := maxi(wide_h, phone_h) + 40
	var rows := maxi(wide.size(), phone.size())
	var vp := SubViewport.new()
	vp.size = Vector2i(cell_w * 2 + 60, rows * row_h + 80)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.transparent_bg = false
	root.add_child(vp)
	var bg := ColorRect.new()
	bg.color = T.NEAR_BLACK
	bg.size = Vector2(vp.size)
	vp.add_child(bg)
	var title := Style.text("The borrowed night: every beat, 1600 x 900 and 915 x 412", "title")
	title.position = Vector2(20, 20)
	vp.add_child(title)
	for r in rows:
		for c in 2:
			var list: Array = wide if c == 0 else phone
			if r >= list.size():
				continue
			var img := Image.load_from_file(_abs(dir).path_join("wide" if c == 0 else "phone").path_join(list[r]))
			if img == null:
				continue
			var tr := TextureRect.new()
			tr.texture = ImageTexture.create_from_image(img)
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
			tr.size = Vector2(cell_w, wide_h if c == 0 else phone_h)
			tr.position = Vector2(20 + c * (cell_w + 20), 70 + r * row_h + 24)
			vp.add_child(tr)
			var lab := Style.text(str(list[r]).get_basename().replace("_", " "), "caption", T.TEXT_2)
			lab.position = Vector2(20 + c * (cell_w + 20), 70 + r * row_h)
			vp.add_child(lab)
	await _frames(6)
	var shot := vp.get_texture().get_image()
	shot.save_png(_abs(dir).path_join("sheet.png"))
	print("SHEET %s rows %d" % [_abs(dir).path_join("sheet.png"), rows])
	quit(0)
