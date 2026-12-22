extends SceneTree
## Captures for the rating slice: the story mission card in green, amber, red and fully upgraded, and the
## garage's Upgrades tab, at 1600x900 and 915x412 (window needed, not headless):
##   godot --path <project> --script res://games/unleashed/rating/capture.gd
## Saves <project>/build-rating/<name>_<size>.png. Last line: RATING CAPTURE PASS <n> checks.

const MenuApp := preload("res://games/unleashed/ui/menus/menu_app.gd")
const Profile := preload("res://games/unleashed/progress/profile.gd")
const Economy := preload("res://games/unleashed/economy/economy.gd")
const StoryScript := preload("res://games/unleashed/story/story.gd")
const Rating := preload("res://games/unleashed/rating/rating.gd")

var checks := 0
var failed := ""
var out_dir := ""


func _initialize() -> void:
	out_dir = ProjectSettings.globalize_path("res://").path_join("build-rating")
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


func _fresh() -> RefCounted:
	Profile.use_memory_only(true)
	StoryScript.drop_shared()
	Profile.drop_shared()
	Economy.drop_shared()
	Profile.shared().reset_to_fresh()
	var e: RefCounted = Economy.shared()
	e.admin_grant_coins(200000)
	e.admin_grant_embers(5000)
	return e


func _buy(e: RefCounted, car: String, stages: Dictionary) -> void:
	for part: String in stages:
		for _i in int(stages[part]):
			e.buy_upgrade(car, part)


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("RATING CAPTURE FAIL needs a window")
		quit(1)
		return
	var game := Node.new()
	root.add_child(game)
	var app: Control = MenuApp.new()
	game.add_child(app)
	var runs := [
		{"tag": "1600x900", "size": Vector2i(1600, 900), "dp": 1.25},
		{"tag": "1280x800", "size": Vector2i(1280, 800), "dp": 1.0},
		{"tag": "915x412", "size": Vector2i(915, 412), "dp": 1.0},
	]
	for run: Dictionary in runs:
		MenuApp.dp_override = float(run["dp"])
		DisplayServer.window_set_size(run["size"])
		app.set("input_kind", "touch" if str(run["tag"]) == "915x412" else "keys")
		await _frames(8)
		app.call("_arrange")
		# Green: a new player's Blade at the first mission.
		var e := _fresh()
		await _brief(app, "c1_m1", "green_ready_%s" % run["tag"], "green")
		# Amber: a little below.
		await _brief(app, "c1_o2", "amber_harder_%s" % run["tag"], "amber")
		# Red: far below.
		await _brief(app, "c1_boss", "red_much_harder_%s" % run["tag"], "red")
		# Fully upgraded and still short: choose a stronger car, with the ones that fit.
		_buy(e, "blade", {"engine": 5, "tyres": 5, "brakes": 5, "body": 5})
		e.admin_grant_car("tempest")
		e.admin_grant_car("lumen")
		await _brief(app, "c4_m5", "fully_upgraded_%s" % run["tag"], "red")
		# The garage Upgrades tab: partly upgraded Blade, then fully upgraded.
		e = _fresh()
		_buy(e, "blade", {"engine": 3, "tyres": 2, "brakes": 1})
		await _garage(app, "upgrades_%s" % run["tag"], str(run["tag"]) == "915x412")
		_buy(e, "blade", {"engine": 2, "tyres": 3, "brakes": 4, "body": 5})
		await _garage(app, "upgrades_full_%s" % run["tag"], str(run["tag"]) == "915x412")
	MenuApp.dp_override = 0.0
	print("RATING CAPTURE FAIL " + failed if failed != "" else "RATING CAPTURE PASS %d checks" % checks)
	quit(1 if failed != "" else 0)


func _brief(app: Control, mission: String, file: String, tone: String) -> void:
	StoryScript.drop_shared()
	app.call("back_to", "main")
	var screen: Control = app.call("open", "story", {"page": "brief", "mission": mission})
	await _frames(10)
	var race_n: Label = screen.find_child("RaceNumber", true, false)
	var car_n: Label = screen.find_child("CarNumber", true, false)
	_check(race_n != null and car_n != null, "%s: the card shows both ratings" % file)
	if car_n != null:
		var want: Color = Rating.colour_of(tone)
		_check(car_n.get_theme_color("font_color") == want, "%s: the car's rating is %s" % [file, tone])
		_check(screen.find_child("Difficulty", true, false) == null, "%s: no difficulty choice" % file)
	# The strip is always on screen, whatever the size: ratings, words and the Start button.
	var win: Rect2 = app.get_viewport().get_visible_rect()
	for n: String in ["RatingStrip", "Start", "RaceNumber", "CarNumber", "Words"]:
		var c: Control = screen.find_child(n, true, false)
		_check(c != null and c.is_visible_in_tree(), "%s: %s is shown" % [file, n])
		if c != null:
			var r: Rect2 = c.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, c.size)
			_check(win.grow(1.0).encloses(r), "%s: %s is inside the window %s in %s" % [file, n, str(r), str(win)])
	# Choosing another car updates the strip at once.
	if tone == "green":
		var before: String = (screen.find_child("CarNumber", true, false) as Label).text
		screen.call("_step_car", mission, 1)
		await _frames(2)
		_check(str(screen.find_child("CarPicture", true, false).get("car_id")) != "", "%s: the strip shows the car in 3D" % file)
		screen.call("_step_car", mission, -1)
		await _frames(2)
		_check((screen.find_child("CarNumber", true, false) as Label).text == before, "%s: stepping the car and back restores the rating" % file)
	await create_timer(0.8).timeout
	await _shot(file + ".png")
	app.call("back_to", "main")


func _garage(app: Control, file: String, phone: bool) -> void:
	app.call("back_to", "main")
	var screen: Control = app.call("open", "garage")
	await _frames(8)
	screen.call("_show", "blade", false)
	if phone:
		screen.call("_set_tab", "upgrades")
	else:
		screen.call("_set_right", "upgrades")
	var stage: Control = screen.get("_stage")
	stage.call("set_spin", false)
	await create_timer(2.4).timeout
	await _shot(file + ".png")
	app.call("back_to", "main")


func _shot(file: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out_dir.path_join(file))
	print("shot ", file)
