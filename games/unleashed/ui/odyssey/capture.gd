extends SceneTree
## Captures the Odyssey screen in its states at a phone and a desktop size, and checks the
## layout while it is on screen. Needs a window (not headless):
##   godot --path <project> --script res://games/unleashed/ui/odyssey/capture.gd
## Saves <project>/build-odyssey/odyssey_<state>_<size>.png. Last line:
##   ODYSSEY CAPTURE PASS <n> checks   or   ODYSSEY CAPTURE FAIL <reason>
## The screen is hosted by hand because menu_app.gd does not list "odyssey" yet (WIRING.md).

const MenuApp := preload("res://games/unleashed/ui/menus/menu_app.gd")
const Cal := preload("res://games/unleashed/calendar/calendar.gd")
const SCREEN := "res://games/unleashed/ui/odyssey/odyssey_screen.gd"
const BANNER := "res://games/unleashed/ui/odyssey/odyssey_banner.gd"

var checks := 0
var failed := ""
var out_dir := ""


func _initialize() -> void:
	out_dir = ProjectSettings.globalize_path("res://").path_join("build-odyssey")
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok and failed == "":
		failed = what
		print("FAIL ", what)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _scenarios() -> Array:
	var done_two := {"cars": {"meridian": {"done": ["meridian_1", "meridian_2"], "granted": false}}}
	var done_three := {"cars": {"meridian": {"done": ["meridian_1", "meridian_2", "meridian_3"], "granted": false}}}
	var all_five := {"cars": {"meridian": {"done": ["meridian_1", "meridian_2", "meridian_3", "meridian_4", "meridian_5"], "granted": true}}}
	return [
		{"name": "open", "args": {"scenario": {"state": done_two, "unix": Cal.unix_from_date(2027, 1, 6, 15, 25), "bias_minutes": -300}}},
		{"name": "closed", "args": {"car": "meridian", "scenario": {"state": done_two, "unix": Cal.unix_from_date(2027, 1, 14, 9, 40), "bias_minutes": 60}}},
		{"name": "earned", "args": {"car": "meridian", "just_earned": "meridian", "scenario": {"state": all_five, "unix": Cal.unix_from_date(2027, 1, 6, 15, 25), "bias_minutes": 0}}},
		{"name": "encore", "args": {"scenario": {"state": done_three, "unix": Cal.unix_from_date(2027, 1, 30, 9, 0), "bias_minutes": 330}}},
		{"name": "locked", "args": {"scenario": {"state": {}, "unix": Cal.unix_from_date(2027, 1, 5, 8, 0), "eligible": false, "bias_minutes": 0}}},
		{"name": "zenith", "args": {"scenario": {"state": {}, "unix": Cal.unix_from_date(2027, 2, 3, 21, 5), "bias_minutes": -480}}},
	]


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("ODYSSEY CAPTURE FAIL needs a window")
		quit(1)
		return
	var game := Node.new()
	root.add_child(game)
	var app: Control = MenuApp.new()
	game.add_child(app)
	var runs := [
		{"tag": "desktop", "size": Vector2i(1600, 900), "dp": 1.25, "only": []},
		{"tag": "phone", "size": Vector2i(915, 412), "dp": 1.0, "only": []},
		{"tag": "phone_small", "size": Vector2i(667, 375), "dp": 1.0, "only": ["open", "earned"]},
	]
	for run: Dictionary in runs:
		MenuApp.dp_override = float(run["dp"])
		DisplayServer.window_set_size(run["size"])
		app.set("input_kind", "touch" if str(run["tag"]).begins_with("phone") else "keys")
		await _frames(8)
		app.call("_arrange")
		for sc: Dictionary in _scenarios():
			if not (run["only"] as Array).is_empty() and not (run["only"] as Array).has(sc["name"]):
				continue
			var screen := await _open(app, sc["args"])
			await create_timer(2.8).timeout
			_layout_checks(screen, app, "%s %s" % [sc["name"], run["tag"]])
			await _shot("odyssey_%s_%s.png" % [sc["name"], run["tag"]])
			_close(app, screen)
			await _frames(2)
	await _banner_shots(app)
	await _reduced_checks(app)
	MenuApp.dp_override = 0.0
	if failed != "":
		print("ODYSSEY CAPTURE FAIL ", failed)
	else:
		print("ODYSSEY CAPTURE PASS %d checks" % checks)
	quit(1 if failed != "" else 0)


func _open(app: Control, args: Dictionary) -> Control:
	var holder: Control = app.get("_holder")
	var stack: Array = app.get("_stack")
	var screen: Control = (load(SCREEN) as Script).new()
	screen.set("app", app)
	screen.set("args", args)
	screen.position = Vector2.ZERO
	screen.size = holder.size
	holder.add_child(screen)
	stack.append(screen)
	screen.call("build")
	screen.call("relayout", holder.size, app.call("narrow"))
	app.call("_focus_screen", screen)
	await _frames(6)
	return screen


func _close(app: Control, screen: Control) -> void:
	(app.get("_stack") as Array).erase(screen)
	(app.get("_holder") as Control).remove_child(screen)
	screen.queue_free()


func _layout_checks(screen: Control, app: Control, tag: String) -> void:
	var scale: float = app.scale.x
	var small: Array[String] = []
	var outside: Array[String] = []
	var area := Rect2(Vector2.ZERO, (app.get("size_dp") as Vector2))
	for node: Node in screen.find_children("*", "BaseButton", true, false):
		var b := node as BaseButton
		if not b.is_visible_in_tree():
			continue
		var dp_h := b.size.y
		if dp_h < 47.5:
			small.append("%s %.0f" % [b.name, dp_h])
	_check(small.is_empty(), "%s: tap targets under 48 dp tall: %s" % [tag, ", ".join(small)])
	var f := app.get_viewport().gui_get_focus_owner()
	_check(f != null and screen.is_ancestor_of(f), "%s: something on the screen has the focus" % tag)
	var side: Control = screen.get("_side")
	var stage: Control = screen.get("_stage")
	_check(side.size.x >= 300.0 and stage.size.x >= 200.0, "%s: both halves have room (%.0f and %.0f dp wide)" % [tag, side.size.x, stage.size.x])
	var prim: Button = screen.get("_primary")
	var prim_rect: Rect2 = prim.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, prim.size)
	var win: Rect2 = app.get_viewport().get_visible_rect()
	_check(win.grow(1.0).encloses(prim_rect), "%s: the main button is inside the window (%s in %s)" % [tag, str(prim_rect), str(win)])
	var sec: Button = screen.get("_secondary")
	if sec.is_visible_in_tree():
		var sec_rect: Rect2 = sec.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, sec.size)
		_check(win.grow(1.0).encloses(sec_rect), "%s: the second button is inside the window" % tag)
	for chip: Node in (screen.get("_chips") as Control).get_children():
		var cr: Rect2 = (chip as Control).get_global_transform_with_canvas() * Rect2(Vector2.ZERO, (chip as Control).size)
		_check(win.grow(1.0).encloses(cr), "%s: car chip %s is inside the window" % [tag, chip.name])
	for node2: Node in screen.find_children("*", "Label", true, false):
		var l := node2 as Label
		if l.is_visible_in_tree() and l.get_theme_font_size("font_size") < 12:
			outside.append(l.name)
	_check(outside.is_empty(), "%s: text under 12 dp" % tag)


func _shot(file: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_png(out_dir.path_join(file))
	print("shot ", file)


## The main menu banner in its tones, stacked on a dark ground at desktop size.
func _banner_shots(app: Control) -> void:
	MenuApp.dp_override = 1.25
	DisplayServer.window_set_size(Vector2i(1600, 900))
	await _frames(8)
	app.call("_arrange")
	var holder: Control = app.get("_holder")
	var panel := VBoxContainer.new()
	panel.position = Vector2(48, 48)
	panel.custom_minimum_size = Vector2(560, 0)
	panel.add_theme_constant_override("separation", 12)
	holder.add_child(panel)
	var scenarios := [
		{"state": {"cars": {"meridian": {"done": ["meridian_1", "meridian_2"], "granted": false}}}, "unix": Cal.unix_from_date(2027, 1, 6, 15, 25)},
		{"state": {"cars": {"meridian": {"done": ["meridian_1", "meridian_2", "meridian_3"], "granted": false}}}, "unix": Cal.unix_from_date(2027, 1, 30, 9, 0)},
		{"state": {}, "unix": Cal.unix_from_date(2027, 3, 31, 9, 40)},
		{"state": {}, "unix": Cal.unix_from_date(2027, 1, 5, 8, 0), "eligible": false},
	]
	var tones: Array[String] = []
	for sc: Dictionary in scenarios:
		var b: Button = (load(BANNER) as Script).new()
		b.set("scenario", sc)
		b.set("app", app)
		panel.add_child(b)
		await _frames(2)
		b.call("refresh")
		tones.append(str((b.get("info") as Dictionary).get("tone", "")))
		_check(b.size.y >= 48.0, "banner is at least 48 dp tall")
	await _frames(4)
	_check(tones == ["open", "encore", "soon", "locked"], "banner tones follow the calendar: %s" % str(tones))
	await _shot("odyssey_banner_desktop.png")
	holder.remove_child(panel)
	panel.queue_free()


## Reduce motion: the car does not turn and nothing fades in.
func _reduced_checks(app: Control) -> void:
	var args := {"reduce_motion": true, "scenario": {"state": {}, "unix": Cal.unix_from_date(2027, 1, 6, 15, 25)}}
	var screen := await _open(app, args)
	await create_timer(0.6).timeout
	var stage: Control = screen.get("_stage")
	_check(not bool(stage.get("spin_on")), "reduced motion: the car does not turn")
	var faded := 0
	for t: Node in (screen.get("_trials") as Control).get_children():
		if (t as Control).modulate.a < 0.99:
			faded += 1
	_check(faded == 0, "reduced motion: trial rows do not fade in")
	_check((screen.get("_status") as Control).modulate.a > 0.99, "reduced motion: status shows at once")
	# A trial starts through one function and asks the menu app for the race.
	var got: Array = []
	app.connect("action_requested", func(what: String, data: Dictionary) -> void: got.append([what, data]))
	_check(not bool(screen.call("start_trial", "zenith", "zenith_1")), "a closed car starts no trial")
	_check(bool(screen.call("start_trial", "meridian", "meridian_2")), "an open car starts a trial")
	_check(got.size() == 1 and got[0][0] == "odyssey_trial" and got[0][1].trial_id == "meridian_2" and got[0][1].trial_index == 2, "start_trial asks the app for odyssey_trial with the race config")
	_close(app, screen)
