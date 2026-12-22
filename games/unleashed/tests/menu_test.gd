extends SceneTree
# needs-window
## Menus and settings test (needs a window: it measures sizes and saves
## screenshots). Prints one final line:
##   MENU PASS <n> checks     (exit 0)
##   MENU FAIL <reason>       (exit 1)
## Run: godot --path <project> --script res://games/unleashed/tests/menu_test.gd
##
## 1. Settings rules: defaults per device class match DESIGN.md section 7, the
##    prototype's old keys are read once, every key persists and reads back
##    (through this game's file and through a stand-in launcher kit), nothing is
##    called ray tracing, rows a device cannot do are hidden.
## 2. A walk through every screen and back with keys, gamepad and touch,
##    including the sandbox and a race and their settings overlay.
## 3. Every graphics choice, chosen in the overlay with the keyboard, read back
##    from the running scene's viewport, environment, light and camera.
## 4. Tap targets (48 dp) and text (12 dp) on every screen at 1600x900 and at a
##    412x915 phone shape (one pixel per dp), with screenshots to build/.
## 4b. A phone held sideways (800x360 and 915x412 dp): the density pass (rows,
##    icons, tabs, ellipsis, About's licence line, Now playing and Next song).
## 5. Leaving the game puts the engine back.

const MAIN := "res://games/unleashed/main.tscn"
const Schema := preload("res://games/unleashed/settings/schema.gd")
const Settings := preload("res://games/unleashed/settings/settings.gd")
const Store := preload("res://games/unleashed/scripts/settings_store.gd")
const GraphicsApply := preload("res://games/unleashed/settings/graphics_apply.gd")
const MenuApp := preload("res://games/unleashed/ui/menus/menu_app.gd")
const MenuInput := preload("res://games/unleashed/ui/menus/menu_input.gd")
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const Data := preload("res://games/unleashed/ui/menus/game_data.gd")
const Look := preload("res://games/unleashed/ui/menus/look.gd")
const RenderProfile := preload("res://games/unleashed/render/render_profile.gd")

const KEYS := {
	MenuInput.UP: KEY_UP, MenuInput.DOWN: KEY_DOWN, MenuInput.LEFT: KEY_LEFT, MenuInput.RIGHT: KEY_RIGHT,
	MenuInput.ACCEPT: KEY_ENTER, MenuInput.BACK: KEY_BACKSPACE, MenuInput.TAB_PREV: KEY_Q, MenuInput.TAB_NEXT: KEY_E,
	InputSetup.GRAPHICS: KEY_G,
}
const PAD := {
	MenuInput.UP: JOY_BUTTON_DPAD_UP, MenuInput.DOWN: JOY_BUTTON_DPAD_DOWN, MenuInput.LEFT: JOY_BUTTON_DPAD_LEFT,
	MenuInput.RIGHT: JOY_BUTTON_DPAD_RIGHT, MenuInput.ACCEPT: JOY_BUTTON_A, MenuInput.BACK: JOY_BUTTON_B,
	MenuInput.TAB_PREV: JOY_BUTTON_LEFT_SHOULDER, MenuInput.TAB_NEXT: JOY_BUTTON_RIGHT_SHOULDER,
	InputSetup.GRAPHICS: JOY_BUTTON_BACK,
}

var game: Node
var app: Control
var checks := 0
var failed := ""
var out_dir := ""
var _backup: Variant = null
var _shots: Array[String] = []
## The free drive camera's far plane before any graphics change.
var _far_before := 0.0
var _engine_before := {}


func _initialize() -> void:
	out_dir = ProjectSettings.globalize_path("res://").path_join("build")
	DirAccess.make_dir_recursive_absolute(out_dir)
	if FileAccess.file_exists(Store.FALLBACK_FILE):
		_backup = FileAccess.get_file_as_string(Store.FALLBACK_FILE)
	_run.call_deferred()


func _check(ok: bool, sentence: String, detail: String = "") -> bool:
	if not failed.is_empty():
		return false
	checks += 1
	if not ok:
		failed = sentence + ((": " + detail) if not detail.is_empty() else "")
		print("FAIL ", failed)
	return ok


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _finish() -> void:
	if game != null and is_instance_valid(game):
		game.queue_free()
	_restore_file()
	if failed.is_empty():
		print("screenshots: " + ", ".join(_shots))
		print("MENU PASS %d checks" % checks)
		quit(0)
	else:
		print("MENU FAIL " + failed)
		quit(1)


func _restore_file() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Store.FALLBACK_FILE))
	if _backup != null:
		var f := FileAccess.open(Store.FALLBACK_FILE, FileAccess.WRITE)
		f.store_string(String(_backup))
		f.close()


func _run() -> void:
	_engine_before = {"fps": Engine.max_fps, "msaa": root.msaa_3d, "aniso": root.anisotropic_filtering_level}
	await _settings_rules()
	if not failed.is_empty():
		return _finish()
	DisplayServer.window_set_size(Vector2i(1600, 900))
	await _frames(6)
	# The engine as it was before the game or its settings touched it.
	var fps_before := _engine_before["fps"] as int
	var msaa_before := _engine_before["msaa"] as Viewport.MSAA
	var aniso_before := _engine_before["aniso"] as Viewport.AnisotropicFiltering
	# A player who has been through the opening (a fresh save would start it on launch).
	(load("res://games/unleashed/progress/profile.gd") as Script).call("shared").data["prologue"]["done"] = true
	game = (load(MAIN) as PackedScene).instantiate()
	root.add_child(game)
	await _frames(6)
	app = game.get("menu")
	_check(game.call("anyplay_game_id") == "unleashed", "the entry scene's root answers anyplay_game_id() with unleashed")
	_check(app != null and app.call("top_name") == "title", "the game opens on the title")
	await _launcher_keys_untouched()
	for kind: String in ["keys", "pad", "touch"]:
		if failed.is_empty():
			await _walk(kind)
	if failed.is_empty():
		await _graphics_on_renderer()
	if failed.is_empty():
		await _sizes_and_shots("wide", Vector2i(1600, 900), 0.0)
	if failed.is_empty():
		await _sizes_and_shots("phone", Vector2i(412, 915), 1.0)
	if failed.is_empty():
		await _phone_shots_2x()
	if failed.is_empty():
		await _phone_sideways()
	if failed.is_empty():
		await _home_checks()
	MenuApp.dp_override = 0.0
	if failed.is_empty():
		var session := ResourceLoader.exists("res://games/unleashed/core/session_state.gd")
		root.remove_child(game)
		game.free()
		game = null
		await _frames(2)
		_check(Engine.max_fps == fps_before and root.msaa_3d == msaa_before and root.anisotropic_filtering_level == aniso_before,
				"leaving the game puts the frame cap, anti aliasing and filtering back",
				"max_fps %d (was %d), msaa %d (was %d)" % [Engine.max_fps, fps_before, root.msaa_3d, msaa_before])
		if session:
			_check(not InputMap.has_action(MenuInput.UP) and not InputMap.has_action(InputSetup.GRAPHICS),
					"leaving the game removes its input actions (session_state.restore() ran)")
	_finish()


# --- 1. Settings rules --------------------------------------------------

func _settings_rules() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Store.FALLBACK_FILE))
	Store.reload()
	Settings.reload()
	var desk := {"desktop": true, "forward_plus": true, "rendering_device": true, "refresh": 120.0, "touch": false, "tilt": false, "phone_haptics": false, "ram_gb": 16.0, "rt_reflections": false}
	var phone := {"desktop": false, "forward_plus": false, "rendering_device": false, "refresh": 60.0, "touch": true, "tilt": true, "phone_haptics": true, "ram_gb": 6.0}
	var expect := {
		"phone_low": {"gfx_preset": "low", "gfx_resolution": "auto", "gfx_fps": "60", "gfx_shadows": "low", "gfx_lighting": "baked",
			"gfx_reflections": "probes", "gfx_aa": "msaa4", "gfx_effects": "low", "gfx_textures": "full", "gfx_draw": "near", "gfx_motion_blur": "off"},
		"phone_high": {"gfx_preset": "medium", "gfx_resolution": "auto", "gfx_fps": "60", "gfx_shadows": "medium", "gfx_lighting": "baked",
			"gfx_reflections": "probes", "gfx_aa": "msaa4", "gfx_effects": "medium", "gfx_textures": "full", "gfx_draw": "far", "gfx_motion_blur": "off"},
		"desktop": {"gfx_preset": "high", "gfx_resolution": "auto", "gfx_fps": "120", "gfx_shadows": "high", "gfx_lighting": "baked_plus",
			"gfx_reflections": "screen_space", "gfx_aa": "msaa4", "gfx_effects": "high", "gfx_textures": "full", "gfx_draw": "far", "gfx_motion_blur": "light"},
	}
	for device: String in expect:
		var d := Schema.defaults_for(device, desk if device == "desktop" else phone)
		var wrong := []
		for k: String in expect[device]:
			if d[k] != expect[device][k]:
				wrong.append("%s=%s" % [k, d[k]])
		_check(wrong.is_empty(), "the %s defaults match the design's graphics table" % device, ", ".join(wrong))
		_check(d.size() == Schema.keys().size(), "every key has a %s default" % device)
	var small_phone := phone.duplicate()
	small_phone["ram_gb"] = 3.0
	_check(Schema.defaults_for("phone_low", small_phone)["gfx_textures"] == "half", "a low phone under 4 GB of memory defaults to half textures")
	_check(bool(Schema.defaults_for("phone_low", phone)["ctl_auto_accel"]) and not bool(Schema.defaults_for("desktop", desk)["ctl_auto_accel"]),
			"auto accelerate is on by default on phones only")
	# Hidden, not greyed: rows and choices a phone cannot do are not offered.
	var phone_rows: Array = Schema.rows_for("graphics", phone).map(func(r: Dictionary) -> String: return r["key"])
	_check(not phone_rows.has("gfx_lighting") and not phone_rows.has("gfx_reflections") and not phone_rows.has("gfx_motion_blur"),
			"a phone does not see lighting, reflections or motion blur rows it cannot change", str(phone_rows))
	_check(not (Schema.choices("gfx_preset", phone)[0] as Array).has("ultra") and not (Schema.choices("gfx_aa", phone)[0] as Array).has("taa_fsr")
			and not (Schema.choices("gfx_resolution", phone)[0] as Array).has("150") and not (Schema.choices("gfx_fps", phone)[0] as Array).has("120"),
			"a phone is not offered Ultra, FSR 2, resolution over 100% or rates its display cannot show")
	_check(Schema.rows_for("controls", desk).all(func(r: Dictionary) -> bool: return r["key"] != "ctl_tilt")
			and Schema.rows_for("controls", phone).any(func(r: Dictionary) -> bool: return r["key"] == "ctl_tilt"),
			"tilt to steer is shown on phones only")
	var desk_rows: Array = Schema.rows_for("graphics", desk).map(func(r: Dictionary) -> String: return r["key"])
	_check(desk_rows.size() == 11 and not desk_rows.has("gfx_rt_reflections"), "a desktop that fails the check sees the eleven graphics rows", str(desk_rows))
	var traced := desk.duplicate()
	traced["rt_reflections"] = true
	var traced_rows: Array = Schema.rows_for("graphics", traced).map(func(r: Dictionary) -> String: return r["key"])
	_check(traced_rows.size() == 12 and traced_rows.has("gfx_rt_reflections"), "a desktop that passes the check also sees Ray traced reflections", str(traced_rows))
	var words := ""
	for r: Dictionary in Schema.ROWS:
		if r["key"] == "gfx_rt_reflections":
			continue
		words += " " + String(r["title"]) + " " + String(r["help"]) + " " + " ".join(PackedStringArray(r.get("labels", [])))
	words += " " + Schema.PHONE_RENDERER_NOTE
	_check(not words.to_lower().contains("ray"), "nothing in the settings but its own row is called ray tracing")
	_check(Schema.row("gfx_rt_reflections")["title"] == "Ray traced reflections", "the reflections row has the one allowed name")
	# Choices the phone renderer draws no differently are not offered there.
	_check(not (Schema.choices("gfx_aa", phone)[0] as Array).has("fxaa") and not phone_rows.has("gfx_textures")
			and (Schema.choices("gfx_aa", desk)[0] as Array).has("fxaa"), "FXAA and half textures are offered only where they draw",
			str(Schema.choices("gfx_aa", phone)[0]))
	# The prototype's old keys are read once as fallbacks.
	Store.set_value("graphics_quality", "low")
	Store.set_value("graphics_anti_aliasing", "fxaa")
	Store.set_value("graphics_fps_cap", 30)
	Settings.reload()
	_check(Settings.get_value("gfx_aa") == "fxaa" and Settings.get_value("gfx_shadows") == "low" and Settings.get_value("gfx_fps") == "30"
			and Settings.get_value("gfx_preset") == "custom",
			"the prototype's quality, anti aliasing and frame cap keys become the new gfx keys",
			"%s %s %s %s" % [Settings.get_value("gfx_aa"), Settings.get_value("gfx_shadows"), Settings.get_value("gfx_fps"), Settings.get_value("gfx_preset")])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Store.FALLBACK_FILE))
	Store.reload()
	Settings.reload()
	var here := Schema.defaults_for(Schema.device_class())
	_check(Settings.all() == here, "a first run uses this device's defaults (%s)" % Schema.device_class())
	# Every key persists and reads back from the file.
	var wanted := {}
	for key: String in Schema.keys():
		if key == "gfx_preset":
			continue
		wanted[key] = _other_value(key, Settings.get_value(key))
		Settings.set_value(key, wanted[key])
	wanted["gfx_preset"] = Settings.matching_preset()
	Store.reload()
	Settings.reload()
	var missing := []
	for key: String in wanted:
		if Settings.get_value(key) != wanted[key] or Schema.fit(key, Store.get_value(key, null), {}) != wanted[key]:
			missing.append("%s=%s (stored %s)" % [key, wanted[key], Store.get_value(key, null)])
	_check(missing.is_empty() and wanted.size() == Schema.keys().size(), "all %d settings keys persist in the game's file and read back" % wanted.size(), ", ".join(missing))
	Settings.set_value("gfx_preset", "low")
	Store.reload()
	Settings.reload()
	var preset_ok: bool = Settings.get_value("gfx_preset") == "low"
	for k: String in Schema.PRESET_KEYS:
		preset_ok = preset_ok and Settings.get_value(k) == Schema.fit(k, Schema.PRESETS["low"][k], {})
	_check(preset_ok, "choosing the Low preset sets and keeps every row it covers")
	Settings.set_value("gfx_shadows", "high")
	_check(Settings.get_value("gfx_preset") == "custom", "changing a row by hand makes the preset Custom")
	# Through the launcher's kit when it is present (a stand-in with the kit's calls).
	var kit := GDScript.new()
	kit.source_code = "extends RefCounted\nstatic var data := {}\nstatic func get_value(g: String, k: String, f: Variant = null) -> Variant:\n\treturn data.get(g + \"/\" + k, f)\nstatic func set_value(g: String, k: String, v: Variant) -> bool:\n\tdata[g + \"/\" + k] = v\n\treturn true\n"
	kit.reload()
	Store.use_kit(kit)
	Settings.reload()
	var through := 0
	for key: String in Schema.keys():
		Settings.set_value(key, _other_value(key, Settings.get_value(key)))
	var kit_data: Dictionary = kit.get("data")
	for key: String in Schema.keys():
		if kit_data.has("unleashed/" + key):
			through += 1
	_check(through == Schema.keys().size() and Store.uses_kit(), "with the launcher's kit present every key is stored through it under the game id unleashed",
			"%d of %d" % [through, Schema.keys().size()])
	Store.use_kit(null)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Store.FALLBACK_FILE))
	Store.reload()
	Settings.reload()
	# Setting values here applied them to the window: put the engine back
	# before the game starts, as the launcher would hand it over.
	GraphicsApply.restore_globals()


func _other_value(key: String, value: Variant) -> Variant:
	var r := Schema.row(key)
	match String(r["kind"]):
		"bool":
			return not bool(value)
		"percent":
			return int(r["min"]) if int(value) != int(r["min"]) else int(r["max"])
	var ids: Array = Schema.choices(key)[0]
	for id: String in ids:
		if id != str(value) and id != "custom":
			return id
	return value


# --- Input --------------------------------------------------------------

func _press(kind: String, action: String) -> void:
	if kind == "pad":
		for down: bool in [true, false]:
			var e := InputEventJoypadButton.new()
			e.button_index = PAD[action]
			e.pressed = down
			e.device = 0
			Input.parse_input_event(e)
			await _frames(1)
	else:
		for down: bool in [true, false]:
			var e := InputEventKey.new()
			e.physical_keycode = KEYS[action]
			e.keycode = KEYS[action]
			e.pressed = down
			Input.parse_input_event(e)
			await _frames(1)
	await _frames(2)


func _window_pos(item: CanvasItem, local_center: Vector2) -> Vector2:
	return root.get_final_transform() * (item.get_global_transform_with_canvas() * local_center)


func _tap_at(pos: Vector2) -> void:
	for down: bool in [true, false]:
		var t := InputEventScreenTouch.new()
		t.index = 0
		t.position = pos
		t.pressed = down
		Input.parse_input_event(t)
		await _frames(2)
	await _frames(2)


func _tap(c: Control) -> void:
	await _tap_at(_window_pos(c, c.size * 0.5))


func _focused() -> Control:
	return root.gui_get_focus_owner()


## Moves the focus to target with the arrows / D-pad, as a player would.
func _focus_to(kind: String, target: Control) -> bool:
	var seen := {}
	for i in 40:
		var f := _focused()
		if f == target:
			return true
		if f == null:
			await _press(kind, MenuInput.DOWN)
			continue
		var d := target.get_global_rect().get_center() - f.get_global_rect().get_center()
		var action := MenuInput.DOWN if d.y > 0.0 else MenuInput.UP
		seen[f] = int(seen.get(f, 0)) + 1
		# Down or up first. Level with the target, or going round in circles (the home screen has two columns and
		# the car between them), go sideways.
		if (absf(d.y) < 8.0 or int(seen[f]) >= 2) and not f.has_method("menu_step"):
			action = MenuInput.RIGHT if d.x > 0.0 else MenuInput.LEFT
		await _press(kind, action)
	return _focused() == target


## Chooses a control: a tap for touch, else move the focus there and press A / Enter.
func _activate(kind: String, c: Control) -> bool:
	if c == null:
		return false
	if kind == "touch":
		await _tap(c)
		return true
	if not await _focus_to(kind, c):
		_check(false, "%s can reach %s" % [kind, c.name])
		return false
	await _press(kind, MenuInput.ACCEPT)
	return true


func _back(kind: String, screen: Control) -> void:
	if kind == "touch":
		await _tap(screen.get("back_button"))
	else:
		await _press(kind, MenuInput.BACK)


func _top_name() -> String:
	return String(app.call("top_name"))


# --- 2. The walk --------------------------------------------------------

func _launcher_keys_untouched() -> void:
	app.call("back_to", "title")
	await _frames(3)
	await _press("keys", MenuInput.ACCEPT)
	_check(_top_name() == "main", "Enter on the title opens the main menu")
	for e: InputEvent in [_key_event(KEY_ESCAPE), _pad_event(JOY_BUTTON_START)]:
		for down: bool in [true, false]:
			e.set("pressed", down)
			Input.parse_input_event(e)
			await _frames(2)
	_check(_top_name() == "main" and not bool(app.call("notice_open")), "Escape and the gamepad Start button are left to the launcher (the menus ignore them)")
	for a: String in MenuInput.ALL:
		for ev: InputEvent in InputMap.action_get_events(a):
			var bad := (ev is InputEventKey and (ev as InputEventKey).physical_keycode == KEY_ESCAPE) \
					or (ev is InputEventJoypadButton and (ev as InputEventJoypadButton).button_index == JOY_BUTTON_START)
			if bad:
				_check(false, "no menu action is bound to Escape or Start", a)
	# The stick moves the focus once per push.
	var before := _focused()
	var stick := InputEventJoypadMotion.new()
	stick.axis = JOY_AXIS_LEFT_Y
	for v: float in [0.3, 0.9, 1.0, 0.95, 0.0]:
		stick.axis_value = v
		Input.parse_input_event(stick)
		await _frames(1)
	await _frames(2)
	var after := _focused()
	_check(before != null and after != null and before != after and before.find_valid_focus_neighbor(SIDE_BOTTOM) == after,
			"one push of the left stick moves the focus one step")
	app.call("back_to", "title")
	await _frames(3)


func _key_event(k: Key) -> InputEvent:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.keycode = k
	return e


func _pad_event(b: JoyButton) -> InputEvent:
	var e := InputEventJoypadButton.new()
	e.button_index = b
	return e


func _walk(kind: String) -> void:
	app.call("back_to", "title")
	await _frames(4)
	var title: Control = app.call("top")
	await _activate(kind, title.call("first_focus"))
	if not _check(_top_name() == "main", "%s: the title's Start opens the main menu" % kind, _top_name()):
		return
	for entry: String in ["career", "quick_race", "time_attack", "garage", "shop", "settings"]:
		var menu: Control = app.call("top")
		var tile: Control = (menu.get("_tiles") as Dictionary)[entry]
		await _activate(kind, tile)
		if not _check(_top_name() == entry, "%s: the main menu opens %s" % [kind, entry], _top_name()):
			return
		await _inside(kind, entry)
		if not failed.is_empty():
			return
		await _back(kind, app.call("top"))
		if not _check(_top_name() == "main", "%s: Back from %s returns to the main menu" % [kind, entry], _top_name()):
			return
	# The sandbox and its overlay's way back.
	var tiles: Dictionary = (app.call("top") as Control).get("_tiles")
	await _activate(kind, tiles["test_drive"])
	await _frames(10)
	if not _check(game.get("playing_kind") == "sandbox", "%s: Test drive opens the sandbox" % kind):
		return
	var sandbox: Node = game.get("playing")
	var panel: CanvasLayer = sandbox.get("graphics")
	await _open_overlay(kind, sandbox)
	if not _check(panel.call("is_open"), "%s: the settings overlay opens in the sandbox (G / Back / GFX)" % kind):
		return
	var overlay_screen: Control = (panel.get("app") as Control).call("top")
	_check(overlay_screen.get("tab") == "graphics", "%s: the overlay opens on the graphics settings" % kind)
	_check(not bool(sandbox.get("car").get("input_enabled")), "%s: the car takes no input while the overlay is open" % kind)
	await _overlay_activate(kind, panel, overlay_screen.get("_leave"))
	await _frames(4)
	_check(game.get("playing_kind") == "" and _top_name() == "main", "%s: Leave test drive returns to the main menu" % kind, "%s %s" % [game.get("playing_kind"), _top_name()])
	# A race through the race slice (or the sandbox without it).
	var entry_name := "quick_race" if kind != "pad" else "time_attack"
	tiles = (app.call("top") as Control).get("_tiles")
	await _activate(kind, tiles[entry_name])
	var setup: Control = app.call("top")
	await _activate(kind, setup.get("_start"))
	await _frames(20)
	var expected_kind := "race" if Data.race_available() else "sandbox"
	if not _check(game.get("playing_kind") == expected_kind, "%s: Start in %s opens a %s" % [kind, entry_name, expected_kind], str(game.get("playing_kind"))):
		return
	var cfg: Dictionary = game.get("last_race_config")
	_check(cfg.get("mode") == ("time_attack" if entry_name == "time_attack" else setup.get("choice")["mode"]) and cfg.has("track") and cfg.has("difficulty"),
			"%s: the race gets the mode, track and difficulty chosen" % kind, str(cfg))
	var race_panel: CanvasLayer = game.get("race_panel") if expected_kind == "race" else game.get("playing").get("graphics")
	await _open_overlay(kind, game.get("playing"))
	if not _check(race_panel.call("is_open"), "%s: the settings overlay opens over the race" % kind):
		return
	if expected_kind == "race":
		var manager: Object = game.get("playing").get("manager")
		var state := String(manager.get("state"))
		_check(state != "Racing", "%s: the race is not running behind the overlay" % kind, state)
	var over: Control = (race_panel.get("app") as Control).call("top")
	await _overlay_activate(kind, race_panel, over.get("_leave"))
	await _frames(4)
	_check(game.get("playing_kind") == "" and _top_name() == "main", "%s: Leave race returns to the main menu" % kind)
	# And back to the title.
	await _back(kind, app.call("top"))
	_check(_top_name() == "title", "%s: Back from the main menu returns to the title" % kind)


func _open_overlay(kind: String, scene: Node) -> void:
	if kind == "touch":
		# A touch player's route to the settings overlay: the display's Pause button
		# (the race display's, or the free drive display's) opens the pause menu,
		# whose Settings button opens the overlay. Both tapped with screen touches.
		var hud: Node = scene.get("hud")
		var manager: Variant = scene.get("manager")
		# The race's opening camera sequence hides the display until it ends or
		# is skipped; a player's tap skips it (once it allows a skip).
		var intro: Variant = scene.get("intro") if "intro" in scene else null
		for i in 600:
			if not (is_instance_valid(intro) and intro is Node and bool((intro as Node).get("playing"))):
				break
			if i % 30 == 0:
				await _tap_at(Vector2(root.size) * 0.5)
			await _frames(1)
		if manager != null:
			# The race display shows its Pause button once the race is running.
			for i in 600:
				if bool((manager as Object).call("is_running")):
					break
				await _frames(1)
		var pause: Control = hud.find_child("Pause", true, false) if hud != null else null
		for i in 120:
			if pause == null or pause.is_visible_in_tree():
				break
			await _frames(1)
		if not _check(pause != null and pause.is_visible_in_tree(), "touch: there is no touch route to the settings overlay",
				"no Pause button shown on the display of " + str(scene.name)):
			return
		await _tap(pause)
		var menu: Node = game.get("pause_menu")
		if not _check(menu != null and scene.get_tree().paused, "touch: the Pause button opens the pause menu and pauses",
				"menu %s, paused %s" % [menu != null, scene.get_tree().paused]):
			return
		await _tap((menu.get("buttons") as Dictionary)["settings"])
	else:
		# The race's opening camera sequence (camera/intro.gd) takes the first
		# press to skip itself, as a player's would: skip it, then press G.
		var intro: Variant = scene.get("intro") if "intro" in scene else null
		for i in 600:
			if not (is_instance_valid(intro) and intro is Node and bool((intro as Node).get("playing"))):
				break
			if i % 30 == 0:
				await _press(kind, MenuInput.ACCEPT)
			await _frames(1)
		await _press(kind, InputSetup.GRAPHICS)
	await _frames(3)


func _overlay_activate(kind: String, panel: CanvasLayer, c: Control) -> void:
	if c == null:
		_check(false, "%s: the overlay has a leave button" % kind)
		return
	await _activate(kind, c)


func _inside(kind: String, entry: String) -> void:
	var screen: Control = app.call("top")
	match entry:
		"quick_race":
			var row: Control = (screen.get("_rows") as Dictionary)["mode"]
			var before := String(row.call("value_text"))
			if kind == "touch":
				await _tap(row.find_child("More", true, false))
			else:
				await _focus_to(kind, row)
				await _press(kind, MenuInput.RIGHT)
			_check(String(row.call("value_text")) != before, "%s: the mode row steps" % kind, before)
			if kind == "touch":
				await _tap(row.find_child("Less", true, false))
			else:
				await _press(kind, MenuInput.LEFT)
			_check(String(row.call("value_text")) == before, "%s: the mode row steps back" % kind)
		"settings":
			if kind == "touch":
				await _tap((screen.get("_tab_buttons") as Dictionary)["sound"])
			else:
				await _press(kind, MenuInput.TAB_NEXT)
			_check(screen.get("tab") == "sound", "%s: the settings tabs switch" % kind, str(screen.get("tab")))
			var row: Control = (screen.get("rows") as Dictionary)["snd_music"]
			var was: Variant = Settings.get_value("snd_music")
			if kind == "touch":
				await _tap(row.find_child("Less", true, false))
			else:
				await _focus_to(kind, row)
				await _press(kind, MenuInput.LEFT)
			_check(Settings.get_value("snd_music") == int(was) - 10, "%s: a settings row changes its setting" % kind, str(Settings.get_value("snd_music")))
			Settings.set_value("snd_music", was)
			for t: String in ["controls", "vibration", "gameplay", "about"]:
				if kind == "touch":
					await _tap((screen.get("_tab_buttons") as Dictionary)[t])
				else:
					await _press(kind, MenuInput.TAB_NEXT)
				_check(screen.get("tab") == t, "%s: the %s tab opens" % [kind, t])
			if kind == "touch":
				await _tap((screen.get("_tab_buttons") as Dictionary)["graphics"])
			else:
				await _press(kind, MenuInput.TAB_NEXT)
			_check(screen.get("tab") == "graphics", "%s: the tabs wrap back to graphics" % kind)
		"shop":
			if kind == "touch":
				await _tap((screen.get("_tabs") as Dictionary)["looks"])
			else:
				await _press(kind, MenuInput.TAB_NEXT)
			_check(screen.get("tab") == "looks", "%s: the shop shows looks" % kind)
			if kind == "touch":
				await _tap((screen.get("_tabs") as Dictionary)["cars"])
			else:
				await _press(kind, MenuInput.TAB_PREV)
			_check(screen.get("tab") == "cars", "%s: the shop shows cars" % kind)
		"career":
			var list: Control = screen.get("_list")
			await _activate(kind, list.get_node("District_1"))
			_check(screen.get("district") == 1 and list.get_node_or_null("Event_1") != null, "%s: district 1 lists its events" % kind)
			await _back(kind, screen)
			_check(_top_name() == "career" and screen.get("district") == 0, "%s: Back from the events shows the districts" % kind)
			var locked: Control = list.get_node_or_null("District_2")
			if locked != null and not Data.district_unlocked(2):
				await _activate(kind, locked)
				_check(bool(app.call("notice_open")), "%s: a locked district says how to open it" % kind)
				if kind == "touch":
					await _tap(app.find_child("NoticeOK", true, false))
				else:
					await _press(kind, MenuInput.BACK)
				_check(not bool(app.call("notice_open")) and _top_name() == "career", "%s: the notice closes" % kind)
		"garage":
			var blade: Control = (screen.get("_list") as Control).get_node("Car_blade")
			await _activate(kind, blade)
			_check(Data.selected_car() == "blade" and _top_name() == "garage", "%s: choosing Blade in the garage keeps it as the car" % kind)
		"time_attack":
			_check(screen.get("_start") != null, "%s: time attack has a Start button" % kind)


# --- 3. Graphics on the renderer -----------------------------------------

func _graphics_on_renderer() -> void:
	app.call("back_to", "main")
	await _frames(3)
	game.call("start_sandbox")
	await _frames(10)
	var sandbox: Node = game.get("playing")
	_far_before = _camera(sandbox).far
	await _press("keys", InputSetup.GRAPHICS)
	var panel: CanvasLayer = sandbox.get("graphics")
	var screen: Control = (panel.get("app") as Control).call("top")
	var rows: Dictionary = screen.get("rows")
	for key: String in Schema.keys():
		if Schema.row(key)["group"] == "graphics":
			_check(rows.has(key) == Schema.row_visible(key), "the overlay shows %s exactly when this device can use it" % key)
	for key: String in rows:
		var ids: Array = Schema.choices(key)[0]
		var seen := {}
		await _focus_to("keys", rows[key])
		for i in ids.size():
			await _press("keys", MenuInput.RIGHT)
			await _frames(2)
			var value: String = str(Settings.get_value(key))
			var problem := _renderer_problems(sandbox)
			if not _check(problem.is_empty(), "after choosing %s = %s the renderer shows every graphics setting" % [key, value], problem):
				return
			if key == "gfx_preset" and Schema.PRESETS.has(value):
				var all_set := true
				for k: String in Schema.PRESET_KEYS:
					all_set = all_set and Settings.get_value(k) == Schema.fit(k, Schema.PRESETS[value][k], {})
				_check(all_set, "the %s preset sets its rows" % value)
			if key != "gfx_preset" and value != "auto":
				seen[_readback(key, sandbox)] = value
		if key not in ["gfx_preset"]:
			var real := ids.filter(func(x: String) -> bool: return x != "auto").size()
			_check(seen.size() == real, "each %s choice changes the renderer (%d choices, %d distinct read backs)" % [key, real, seen.size()], str(seen))
	Settings.reset_to_defaults("graphics")
	await _frames(2)
	_check(_renderer_problems(sandbox).is_empty(), "the defaults read back from the renderer")
	panel.call("close_panel")
	game.call("back_to_menu")
	await _frames(2)


func _camera(scene: Node) -> Camera3D:
	return scene.get_viewport().get_camera_3d()


func _env(scene: Node) -> WorldEnvironment:
	return scene.find_children("*", "WorldEnvironment", true, false)[0]


func _sun(scene: Node) -> DirectionalLight3D:
	return scene.find_children("*", "DirectionalLight3D", true, false)[0]


func _blur_on(scene: Node) -> bool:
	var we := _env(scene)
	if we.compositor == null:
		return false
	for e: CompositorEffect in we.compositor.compositor_effects:
		if e != null and e.enabled and e.needs_motion_vectors:
			return true
	return false


func _readback(key: String, scene: Node) -> String:
	var vp := scene.get_viewport()
	var env := _env(scene).environment
	var sun := _sun(scene)
	match key:
		"gfx_resolution":
			return "%.2f" % vp.scaling_3d_scale
		"gfx_fps":
			return str(Engine.max_fps)
		"gfx_shadows":
			return "%s %s %d" % [sun.shadow_enabled, sun.shadow_opacity > 0.0, sun.directional_shadow_mode]
		"gfx_lighting":
			return "%s %s %s" % [env.ssao_enabled, env.sdfgi_enabled, env.ssil_enabled]
		"gfx_reflections":
			return "%s %d" % [env.ssr_enabled, env.ssr_max_steps if env.ssr_enabled else 0]
		"gfx_aa":
			return "%d %d %d" % [vp.msaa_3d, vp.screen_space_aa, vp.scaling_3d_mode]
		"gfx_effects":
			return "%s %.2f %s" % [env.glow_enabled, env.glow_hdr_threshold, vp.use_debanding]
		"gfx_textures":
			return "%.1f" % vp.texture_mipmap_bias
		"gfx_draw":
			return "%.2f" % vp.mesh_lod_threshold
		"gfx_motion_blur":
			return str(_blur_on(scene))
		"gfx_rt_reflections":
			var rt := scene.get_node_or_null("RtReflections")
			return "off" if rt == null else str((rt.get("quality") as Dictionary).get("resolution", ""))
	return ""


## What the renderer shows against the render profile the settings resolve to
## (render/render_profile.gd): the graphics settings go through it now.
func _renderer_problems(scene: Node) -> String:
	var vp := scene.get_viewport()
	var env := _env(scene).environment
	var sun := _sun(scene)
	var cam := _camera(scene)
	var p := RenderProfile.resolve(Settings.all())
	var v: Dictionary = p["viewport"]
	var out := []
	var scale := vp.scaling_3d_scale
	if bool(v["auto"]):
		if scale > float(v["scale"]) + 0.001 or scale < float(v["scale_floor"]) - 0.001:
			out.append("auto scale %.2f outside %.2f..%.2f" % [scale, v["scale_floor"], v["scale"]])
	elif not is_equal_approx(scale, float(v["scale"])):
		out.append("scale %.2f for %s" % [scale, Settings.get_value("gfx_resolution")])
	if Engine.max_fps != int(p["fps"]):
		out.append("max_fps %d for %s" % [Engine.max_fps, p["fps"]])
	if vp.msaa_3d != RenderProfile.MSAA.get(int(v["msaa"])) or vp.screen_space_aa != RenderProfile.SCREEN_AA.get(String(v["screen_aa"])):
		out.append("msaa %d screen aa %d for %s" % [vp.msaa_3d, vp.screen_space_aa, Settings.get_value("gfx_aa")])
	if (vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2) != (String(v["scaling_mode"]) == "fsr2"):
		out.append("scaling mode %d for %s" % [vp.scaling_3d_mode, v["scaling_mode"]])
	var sh: Dictionary = p["shadows"]
	if sun.shadow_enabled != (bool(sh["enabled"]) and bool(sh.get("realtime", true))) or (sun.shadow_opacity > 0.0) != bool(sh["enabled"]) \
			or (bool(sh["enabled"]) and sun.directional_shadow_mode != RenderProfile.SHADOW_MODES[String(sh["mode"])]):
		out.append("sun shadow %s mode %d for %s" % [sun.shadow_enabled, sun.directional_shadow_mode, Settings.get_value("gfx_shadows")])
	var ao: Dictionary = p["ao"]
	if env.ssao_enabled != bool(ao["ssao"]) or env.sdfgi_enabled != bool(ao["sdfgi"]) or env.ssil_enabled != bool(ao["ssil"]):
		out.append("ssao %s sdfgi %s for %s" % [env.ssao_enabled, env.sdfgi_enabled, Settings.get_value("gfx_lighting")])
	var r: Dictionary = p["reflections"]
	if env.ssr_enabled != bool(r["ssr"]) or (env.ssr_enabled and env.ssr_max_steps != int(r["ssr_steps"])):
		out.append("ssr %s steps %d for %s" % [env.ssr_enabled, env.ssr_max_steps, Settings.get_value("gfx_reflections")])
	if env.glow_enabled != bool(p["glow"]["enabled"]) or vp.use_debanding != bool(v["debanding"]):
		out.append("glow %s debanding %s for %s" % [env.glow_enabled, vp.use_debanding, Settings.get_value("gfx_effects")])
	if (vp.texture_mipmap_bias >= 0.999) != (bool(p["textures"]["half"]) and scale >= 0.999) and scale >= 0.999:
		out.append("mip bias %.2f for %s" % [vp.texture_mipmap_bias, Settings.get_value("gfx_textures")])
	if not is_equal_approx(vp.mesh_lod_threshold, float(v["lod_threshold"])):
		out.append("mesh detail %.2f for %s" % [vp.mesh_lod_threshold, Settings.get_value("gfx_draw")])
	if not is_equal_approx(cam.far, _far_before):
		out.append("camera far %.0f (was %.0f): draw distance must not cut the backdrop" % [cam.far, _far_before])
	if _blur_on(scene) != bool(p["effects"]["motion_blur"]):
		out.append("motion blur %s for %s" % [_blur_on(scene), Settings.get_value("gfx_motion_blur")])
	return "; ".join(out)


# --- 4. Sizes and screenshots -------------------------------------------

func _sizes_and_shots(shape: String, window: Vector2i, dp: float) -> void:
	MenuApp.dp_override = dp
	DisplayServer.window_set_size(window)
	# Wide shots show the key hints; the phone shape is used by touch.
	app.set("input_kind", "keys" if shape == "wide" else "touch")
	await _frames(8)
	app.call("_arrange")
	await _frames(2)
	# macOS sizes windows in whole points (2 pixels on a Retina screen), so 915 can come out 916.
	_check(absi(root.size.x - window.x) <= 1 and absi(root.size.y - window.y) <= 1,
			"%s: the window is %dx%d" % [shape, window.x, window.y], str(root.size))
	app.call("back_to", "title")
	await _frames(4)
	await _measure(shape, "title")
	await _shot("menu_%s_title.png" % shape)
	app.call("open", "main")
	await _frames(4)
	await _measure(shape, "main menu")
	await _shot("menu_%s_main.png" % shape)
	for entry: String in ["career", "quick_race", "time_attack", "garage", "shop", "settings"]:
		var s: Control = app.call("open", entry)
		await _frames(4)
		await _measure(shape, entry)
		match entry:
			"quick_race":
				await _shot("menu_%s_quick_race.png" % shape)
			"career":
				s.call("_show_events", 1)
				await _frames(4)
				await _measure(shape, "career events")
			"shop":
				s.call("on_tab", 1)
				await _frames(4)
				await _measure(shape, "shop looks")
			"settings":
				for t: String in ["sound", "controls", "vibration", "gameplay", "about", "graphics"]:
					s.call("show_tab", t)
					await _frames(4)
					await _measure(shape, "settings " + t)
				await _shot("menu_%s_graphics.png" % shape)
				app.call("notice", "Reset graphics?", "Every row here goes back to this device's default.", "Reset", func() -> void: pass)
				await _frames(4)
				await _measure(shape, "question")
				app.call("close_notice")
		app.call("back")
		await _frames(2)
	game.call("start_sandbox")
	await _frames(10)
	var panel: CanvasLayer = game.get("playing").get("graphics")
	panel.call("open_panel")
	await _frames(6)
	await _measure(shape, "settings overlay", panel.get("app"))
	await _shot("menu_%s_overlay.png" % shape)
	panel.call("close_panel")
	game.call("back_to_menu")
	await _frames(4)


## The phone shape again at two pixels per dp (as a real phone draws it), for
## sharper pictures; skipped when the screen is not tall enough.
func _phone_shots_2x() -> void:
	var usable := DisplayServer.screen_get_usable_rect().size
	if usable.y < 1832:
		print("phone shots at 2x skipped: screen %s too small" % str(usable))
		return
	MenuApp.dp_override = 2.0
	DisplayServer.window_set_size(Vector2i(824, 1830))
	app.set("input_kind", "touch")
	await _frames(8)
	app.call("_arrange")
	app.call("back_to", "title")
	await _frames(4)
	await _measure("phone 2x", "title")
	await _shot("menu_phone2x_title.png")
	app.call("open", "main")
	await _frames(4)
	await _shot("menu_phone2x_main.png")
	app.call("open", "quick_race")
	await _frames(4)
	await _measure("phone 2x", "quick race")
	await _shot("menu_phone2x_quick_race.png")
	app.call("back")
	var s: Control = app.call("open", "settings")
	await _frames(4)
	await _measure("phone 2x", "settings")
	await _shot("menu_phone2x_graphics.png")
	app.call("back")
	await _frames(2)


## Every button at least 48 dp both ways, every text at least 12 dp, nothing
## wider than the window.
func _measure(shape: String, where: String, host: Control = null) -> void:
	if host == null:
		host = app
	var ppd: float = host.get("px_per_dp")
	var window := Vector2(root.size)
	var small := []
	var tiny := []
	var outside := []
	var count := 0
	for node: Node in host.find_children("*", "Control", true, false):
		var c := node as Control
		if not c.is_visible_in_tree():
			continue
		var xf := root.get_final_transform() * c.get_global_transform_with_canvas()
		var px_scale := xf.get_scale().x
		var rect := Rect2(xf.origin, c.size * px_scale)
		if c is BaseButton and c.mouse_filter != Control.MOUSE_FILTER_IGNORE:
			count += 1
			var dp_size := c.size * px_scale / ppd
			if dp_size.x < Look.MIN_TARGET - 0.01 or dp_size.y < Look.MIN_TARGET - 0.01:
				small.append("%s %.0fx%.0f" % [c.name, dp_size.x, dp_size.y])
			if rect.position.x < -1.0 or rect.end.x > window.x + 1.0:
				outside.append("%s %.0f..%.0f" % [c.name, rect.position.x, rect.end.x])
		if (c is Label and not (c as Label).text.is_empty()) or (c is Button and not (c as Button).text.is_empty()):
			var fs := c.get_theme_font_size("font_size")
			if fs * px_scale / ppd < Look.MIN_TEXT - 0.01:
				tiny.append("%s %.1f" % [c.name, fs * px_scale / ppd])
	_check(count > 0 and small.is_empty(), "%s %s: all %d tap targets are at least 48 dp" % [shape, where, count], ", ".join(small))
	_check(tiny.is_empty(), "%s %s: no text is under 12 dp" % [shape, where], ", ".join(tiny))
	_check(outside.is_empty(), "%s %s: every button fits across the window" % [shape, where], ", ".join(outside))


# --- 4b. A phone held sideways: the density pass --------------------------------

## At 800x360 and 915x412 dp (phones held sideways, one pixel per dp): every
## screen is short; list rows are 56 dp (48 without a line) with 17 dp names and
## 20 dp icons, step rows 56 dp with 20 dp arrows, all still 48 dp tap targets;
## the main menu shows at least 4 whole rows (it showed 3 before) and the
## settings tabs sit on one line; no label is cut with an ellipsis; the About
## line names the sound licences, and the Sound tab's Now playing card and Next
## song button follow the sound node.
func _phone_sideways() -> void:
	const AudioNode := preload("res://games/unleashed/audio/audio.gd")
	for size: Vector2i in [Vector2i(800, 360), Vector2i(915, 412)]:
		var shape := "sideways %dx%d" % [size.x, size.y]
		MenuApp.dp_override = 1.0
		DisplayServer.window_set_size(size)
		app.set("input_kind", "touch")
		await _frames(8)
		app.call("_arrange")
		app.call("back_to", "title")
		await _frames(4)
		var main: Control = app.call("open", "main")
		await _frames(6)
		_check(bool(main.get("short")), "%s: the main menu lays out short" % shape)
		# The home screen is not a list: every entry (Continue, five race modes, Daily Run, Garage, Shop, Settings, Free drive,
		# the car) is on screen at once, whole, with no scrolling.
		_check(_whole_entries(main) >= 11, "%s: the main menu shows every entry whole at once" % shape, str(_whole_entries(main)))
		_no_ellipsis(shape, "main menu", main)
		for entry: String in ["career", "quick_race", "garage", "shop"]:
			var s: Control = app.call("open", entry)
			await _frames(6)
			_dense_rows(shape, entry, s)
			_no_ellipsis(shape, entry, s)
			await _measure(shape, entry)
			app.call("back")
			await _frames(2)
		var st: Control = app.call("open", "settings")
		await _frames(6)
		var tab_y := []
		for b: Button in (st.get("_tab_buttons") as Dictionary).values():
			if not tab_y.has(b.position.y):
				tab_y.append(b.position.y)
		_check(tab_y.size() == 1, "%s: the six settings tabs sit on one line" % shape, str(tab_y))
		for t: String in ["graphics", "sound", "about"]:
			st.call("show_tab", t, false)
			await _frames(6)
			_dense_rows(shape, "settings " + t, st)
			_no_ellipsis(shape, "settings " + t, st)
			await _measure(shape, "settings " + t)
			if t == "about":
				var shown := ""
				for l: Node in st.find_children("*", "Label", true, false):
					shown += (l as Label).text + "\n"
				var lost := ""
				for g: Dictionary in JSON.parse_string(FileAccess.get_file_as_string("res://games/unleashed/ui/credits.json"))["groups"]:
					for r: Dictionary in g["rows"]:
						if not shown.contains(str(r["text"])) or (r.has("url") and not shown.contains(str(r["url"]))):
							lost = str(r["text"])
				_check(lost.is_empty() and shown.contains("Car models") and shown.contains("YuE"), "%s: About shows every credit: authors, sounds, songs and fonts" % shape, lost)
			if t == "sound":
				var a: Node = AudioNode.find(st.get_tree())
				var track: Dictionary = a.call("music_track") if a != null else {}
				var card := st.find_child("NowPlaying", true, false) as Control
				_check((card != null) == not track.is_empty(), "%s: Now playing shows exactly while a song plays" % shape,
						"card %s, track %s" % [card != null, track])
				if card != null:
					var line := card.find_child("Track", true, false) as Label
					_check(line != null and line.text == "%s · %s" % [track["title"], track["genre"]],
							"%s: Now playing reads title · genre" % shape, line.text if line != null else "no line")
					var mode := str(a.call("music_mode"))
					var can := mode != "off" and AudioNode.songs_for(mode).size() >= 2
					_check((card.find_child("NextSong", true, false) != null) == can,
							"%s: Next song shows only when there is a song to skip to" % shape, "mode %s" % mode)
		app.call("back")
		await _frames(2)
	MenuApp.dp_override = 0.0


## Buttons wholly shown inside the screen's scroll (its list rows).
## Buttons of the home screen that sit wholly inside the window.
## The home screen (ui/home/): Continue names what comes next with its rating verdict, the car opens the garage,
## the wallet shows, the Odyssey banner stays away outside a window, and everything holds still with reduced motion.
func _home_checks() -> void:
	MenuApp.dp_override = 1.0
	DisplayServer.window_set_size(Vector2i(1280, 800))
	app.set("input_kind", "keys")
	await _frames(8)
	app.call("_arrange")
	app.call("back_to", "title")
	await _frames(3)
	var t0 := Time.get_ticks_msec()
	var main: Control = app.call("open", "main")
	await _frames(4)
	_check(Time.get_ticks_msec() - t0 < 1500, "home opens in under 1.5 s", str(Time.get_ticks_msec() - t0))
	var cont: Button = main.find_child("Tile_continue", true, false)
	_check(cont != null and main.call("first_focus") == cont, "Continue is the first thing in focus")
	var step: Dictionary = main.get("_continue_step")
	_check(str(step.get("kind", "")) in ["story", "career"] and not str(step.get("title", "")).is_empty(), "Continue names what comes next", str(step))
	if int(step.get("race_rating", 0)) > 0:
		_check(str(step["tone"]) in ["green", "amber", "red"] and not str(step["words"]).is_empty(), "Continue carries the rating verdict in words")
	_check(main.find_child("Wallet", true, false) != null, "coins and Embers are shown top right")
	var car: Button = main.find_child("Car", true, false)
	_check(car != null and car.size.x >= 48.0 and car.size.y >= 48.0, "the car is one big button")
	car.pressed.emit()
	await _frames(3)
	_check(_top_name() == "garage", "tapping the car opens the garage", _top_name())
	app.call("back")
	await _frames(3)
	_check(_top_name() == "main", "Back from the garage returns home")
	var banner: Control = main.find_child("OdysseyBanner", true, false)
	_check(banner != null, "the Odyssey banner is part of the screen")
	var daily: Button = main.find_child("Tile_daily", true, false)
	_check(daily != null, "the Daily Run card is on the home screen")
	# The car is the star: no button, label or card overlaps the box the car turns inside, at four sizes.
	for sz: Array in [[Vector2i(915, 412), 1.0], [Vector2i(1280, 800), 1.0], [Vector2i(1600, 900), 1.25], [Vector2i(2560, 1080), 1.5]]:
		MenuApp.dp_override = float(sz[1])
		DisplayServer.window_set_size(sz[0])
		await _frames(8)
		app.call("_arrange")
		app.call("back_to", "title")
		await _frames(3)
		var m2: Control = app.call("open", "main")
		await create_timer(0.8).timeout
		var box: Rect2 = root.get_final_transform() * ((m2.get("_stage") as Control).call("car_rect_global") as Rect2)
		var home_stage: Control = m2.get("_stage")
		var shown := (home_stage.call("car_rect") as Rect2).size.x / (float(home_stage.get("_share")) * home_stage.size.x)
		_check(shown > 0.8 and shown < 1.02, "the car fills the middle of the home screen, never a toy", "%.2f of the gap" % shown)
		var win := Rect2(Vector2.ZERO, Vector2(root.size))
		_check(box.size.x > 40.0 and win.grow(2.0).encloses(box), "%dx%d: the car's box is on screen" % [sz[0].x, sz[0].y], str(box))
		var hits: Array = []
		for node: Node in m2.find_children("*", "Control", true, false):
			var c := node as Control
			if not c.is_visible_in_tree() or c.name in ["Car", "HomeStage", "CarInfo", "Home", "Centre", "Left", "Right"] or c.get_parent() == null:
				continue
			if not (c is BaseButton or c is Label or c is PanelContainer) or (c is Label and (c as Label).text.is_empty()):
				continue
			# Anything inside the car's own centre cell (name, level and rating) is meant to sit under it.
			var cp := c.get_parent()
			var in_info := false
			while cp != null and cp != m2:
				if cp.name == "CarInfo" or cp.name == "Car":
					in_info = true
				cp = cp.get_parent()
			if in_info:
				continue
			var r: Rect2 = root.get_final_transform() * c.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, c.size)
			if r.intersects(box.grow(-1.0)):
				hits.append("%s %s" % [c.name, str(r)])
		_check(hits.is_empty(), "%dx%d: no button or label overlaps the car's box" % [sz[0].x, sz[0].y], ", ".join(hits.slice(0, 4)))
		var info: Control = m2.find_child("CarInfo", true, false)
		var ir: Rect2 = root.get_final_transform() * info.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, info.size)
		_check(ir.position.y >= box.position.y + box.size.y * 0.55, "%dx%d: the name and rating sit under the car" % [sz[0].x, sz[0].y])
	app.call("back_to", "title")
	await _frames(2)


func _whole_entries(s: Control) -> int:
	var n := 0
	var win := Rect2(Vector2.ZERO, Vector2(root.size))
	for node: Node in s.find_children("Tile_*", "BaseButton", true, false) + s.find_children("Car", "BaseButton", true, false):
		var c := node as Control
		if c.is_visible_in_tree() and win.grow(1.0).encloses(root.get_final_transform() * c.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, c.size)):
			n += 1
	return n


func _whole_rows(s: Control) -> int:
	var n := 0
	for node: Node in s.find_children("*", "BaseButton", true, false):
		var c := node as Control
		if not c.is_visible_in_tree():
			continue
		var p := c.get_parent()
		while p != null and not p is ScrollContainer:
			p = p.get_parent()
		if p != null and (p as Control).get_global_rect().grow(0.5).encloses(c.get_global_rect()):
			n += 1
	return n


## List rows and step rows drawn short: heights, name roles and icon sizes in band.
func _dense_rows(shape: String, where: String, s: Control) -> void:
	var bad := []
	for b: Button in s.get("tiles"):
		if not is_instance_valid(b) or not b.is_visible_in_tree():
			continue
		var line := b.find_child("Line", true, false) != null
		if b.custom_minimum_size.y != (56.0 if line else 48.0):
			bad.append("%s is %.0f tall" % [b.name, b.custom_minimum_size.y])
		var t := b.find_child("Title", true, false) as Label
		if t != null and t.theme_type_variation != "TextTitleSmall":
			bad.append("%s name is %s" % [b.name, t.theme_type_variation])
		for node: Node in b.find_children("*", "Control", true, false):
			if node.has_meta("style_icon"):
				var dp: float = (node as Control).size.x
				if absf(dp - Look.T.ICON_SMALL) > 0.5:
					bad.append("%s icon %.0f" % [b.name, dp])
	for node: Node in s.find_children("Row_*", "Button", true, false):
		var r := node as Button
		if not r.is_visible_in_tree() or not r.has_method("is_dense"):
			continue
		if not bool(r.call("is_dense")) or r.custom_minimum_size.y > 64.0:
			bad.append("%s step row %.0f tall, dense %s" % [r.name, r.custom_minimum_size.y, r.call("is_dense")])
		for arrow: String in ["Less", "More"]:
			var ab := r.find_child(arrow, true, false) as Button
			if ab != null and (ab.get_theme_constant("icon_max_width") != 20 or ab.size.x < Look.MIN_TARGET - 0.01):
				bad.append("%s %s icon %d, %.0f wide" % [r.name, arrow, ab.get_theme_constant("icon_max_width"), ab.size.x])
	_check(bad.is_empty(), "%s %s: rows are 56 dp (48 without a line), names 17, icons and arrows 20 dp" % [shape, where], ", ".join(bad))


## No visible one line label is cut with an ellipsis.
func _no_ellipsis(shape: String, where: String, s: Control) -> void:
	var cut := []
	for node: Node in s.find_children("*", "Label", true, false):
		var l := node as Label
		if not l.is_visible_in_tree() or l.text.is_empty() or l.text_overrun_behavior == TextServer.OVERRUN_NO_TRIMMING:
			continue
		if l.autowrap_mode != TextServer.AUTOWRAP_OFF:
			continue
		var text := l.text.to_upper() if l.uppercase else l.text
		var need := l.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size("font_size")).x
		if need > l.size.x + 1.0:
			cut.append("\"%s\" %.0f > %.0f" % [l.text.left(24), need, l.size.x])
	_check(cut.is_empty(), "%s %s: no label is cut with an ellipsis" % [shape, where], ", ".join(cut))


func _shot(file: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := out_dir.path_join(file)
	image.save_png(path)
	_shots.append(path)
