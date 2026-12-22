extends SceneTree
## Captures the home screen at 915x412, 1280x800, 1600x900 and 2560x1080 and checks it (window needed):
##   godot --path <project> --script res://games/unleashed/ui/home/capture.gd
## Saves <project>/build-home/home_<size>.png. Last line: HOME CAPTURE PASS <n> checks.

const MenuApp := preload("res://games/unleashed/ui/menus/menu_app.gd")
const Profile := preload("res://games/unleashed/progress/profile.gd")
const Economy := preload("res://games/unleashed/economy/economy.gd")
const StoryScript := preload("res://games/unleashed/story/story.gd")

var checks := 0
var failed := ""
var out_dir := ""


func _initialize() -> void:
	out_dir = ProjectSettings.globalize_path("res://").path_join("build-home")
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


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("HOME CAPTURE FAIL needs a window")
		quit(1)
		return
	Profile.use_memory_only(true)
	StoryScript.drop_shared()
	Profile.drop_shared()
	Economy.drop_shared()
	Profile.shared().reset_to_fresh()
	var e: RefCounted = Economy.shared()
	e.admin_grant_coins(12840)
	e.admin_grant_embers(310)
	for part: String in ["engine", "tyres", "brakes"]:
		e.buy_upgrade("blade", part)
	var game := Node.new()
	root.add_child(game)
	var app: Control = MenuApp.new()
	game.add_child(app)
	var runs := [
		{"tag": "915x412", "size": Vector2i(915, 412), "dp": 1.0},
		{"tag": "1280x800", "size": Vector2i(1280, 800), "dp": 1.0},
		{"tag": "1600x900", "size": Vector2i(1600, 900), "dp": 1.25},
		{"tag": "2560x1080", "size": Vector2i(2560, 1080), "dp": 1.5},
	]
	for run: Dictionary in runs:
		MenuApp.dp_override = float(run["dp"])
		DisplayServer.window_set_size(run["size"])
		app.set("input_kind", "touch" if str(run["tag"]) == "915x412" else "keys")
		await _frames(10)
		app.call("_arrange")
		app.call("back_to", "title")
		await _frames(3)
		var t0 := Time.get_ticks_msec()
		var screen: Control = app.call("open", "main")
		await _frames(4)
		var opened := Time.get_ticks_msec() - t0
		_check(opened < 1500, "%s: Home opens in %d ms (under 1.5 s)" % [run["tag"], opened])
		await create_timer(2.6).timeout
		_layout(screen, app, str(run["tag"]))
		await _shot("home_%s.png" % run["tag"])
	MenuApp.dp_override = 0.0
	print("HOME CAPTURE FAIL " + failed if failed != "" else "HOME CAPTURE PASS %d checks" % checks)
	quit(1 if failed != "" else 0)


func _layout(screen: Control, app: Control, tag: String) -> void:
	var win: Rect2 = app.get_viewport().get_visible_rect()
	var small: Array = []
	var out: Array = []
	var scale: float = app.scale.x
	var n := 0
	for node: Node in screen.find_children("*", "BaseButton", true, false):
		var b := node as BaseButton
		if not b.is_visible_in_tree():
			continue
		n += 1
		if b.size.y < 47.5 or (b.size.x < 47.5):
			small.append("%s %.0fx%.0f" % [b.name, b.size.x, b.size.y])
		var r: Rect2 = b.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, b.size)
		if not win.grow(1.0).encloses(r):
			out.append("%s %s" % [b.name, str(r)])
	_check(n >= 10, "%s: all the entries are shown (%d buttons)" % [tag, n])
	_check(small.is_empty(), "%s: every button is 48 dp or more: %s" % [tag, ", ".join(small)])
	_check(out.is_empty(), "%s: every button is on screen: %s" % [tag, ", ".join(out)])
	var f := app.get_viewport().gui_get_focus_owner()
	_check(f != null and screen.is_ancestor_of(f) and f.name == "Tile_continue", "%s: Continue has the focus" % tag)
	var step: Dictionary = screen.get("_continue_step")
	_check(str(step.get("tone", "")) == "green" or str(step.get("kind", "")) != "story", "%s: a new profile is Ready for the first story mission" % tag)


func _shot(file: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out_dir.path_join(file))
	print("shot ", file)
