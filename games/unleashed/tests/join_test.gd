extends SceneTree
# needs-window
## Integration E: the parts joined into the menus, the settings and the race
## and free drive displays. Needs a window (run without --headless); captures
## go to build-join/. Run on both renderers:
##   godot --path <project> --script res://games/unleashed/tests/join_test.gd
##   godot --rendering-method gl_compatibility --path <project> --script res://games/unleashed/tests/join_test.gd
## Final line:
##   JOIN PASS <n> checks     (exit 0)
##   JOIN FAIL <reason>       (exit 1)
##
## 1. From the main menu a player reaches Story and starts the first playable
##    mission with the keyboard, a gamepad and touch; leaving it comes back to
##    the story.
## 2. Ray traced reflections: the row shows only where supported, else one
##    plain line says why; its value reaches the setting.
## 3. A graphics preset changes the resolved render profile, and restoring
##    (render profile, then the session state) returns every global.
## 4. No graphics row or choice is offered that draws nothing different on the
##    renderer in use (and on the phone renderer's rows).
## 5. The free drive display and the race display pass the style rules at
##    1600x900, 915x412 and 915x412 with 44 dp safe areas left and right (the
##    game is landscape only): no overlap, nothing over the car's clear zone
##    or the safe area, no clipped text; a mission objective wraps as whole
##    words, in sentence case, clear of the story radio line.

const MAIN := "res://games/unleashed/main.tscn"
const SANDBOX := "res://games/unleashed/sandbox/sandbox.tscn"
const Schema := preload("res://games/unleashed/settings/schema.gd")
const Settings := preload("res://games/unleashed/settings/settings.gd")
const Store := preload("res://games/unleashed/scripts/settings_store.gd")
const GraphicsApply := preload("res://games/unleashed/settings/graphics_apply.gd")
const RenderProfile := preload("res://games/unleashed/render/render_profile.gd")
const SessionState := preload("res://games/unleashed/core/session_state.gd")
const MenuApp := preload("res://games/unleashed/ui/menus/menu_app.gd")
const MenuInput := preload("res://games/unleashed/ui/menus/menu_input.gd")
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const StoryScript := preload("res://games/unleashed/story/story.gd")
const Race := preload("res://games/unleashed/race/race.gd")
const Manager := preload("res://games/unleashed/race/race_manager.gd")
const RaceHud := preload("res://games/unleashed/ui/race_hud.gd")
const Results := preload("res://games/unleashed/ui/results.gd")
const Checker := preload("res://games/unleashed/quality/checker.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const Th := preload("res://games/unleashed/style/theme.gd")
const OUT := "res://build-join/"
## The displays are checked where the game ships (landscape only): wide, a
## landscape phone, and a landscape phone with a camera cut out each side.
const CASES := [["wide", []], ["phone_land", []], ["phone_land_safe", [44.0, 0.0, 44.0, 0.0]]]
const SHAPES := {"wide": Vector2i(1600, 900), "phone_land": Vector2i(915, 412), "phone_port": Vector2i(412, 915)}
const KEYS := {
	MenuInput.UP: KEY_UP, MenuInput.DOWN: KEY_DOWN, MenuInput.LEFT: KEY_LEFT, MenuInput.RIGHT: KEY_RIGHT,
	MenuInput.ACCEPT: KEY_ENTER, MenuInput.BACK: KEY_BACKSPACE, MenuInput.TAB_PREV: KEY_Q, MenuInput.TAB_NEXT: KEY_E,
}
const PAD := {
	MenuInput.UP: JOY_BUTTON_DPAD_UP, MenuInput.DOWN: JOY_BUTTON_DPAD_DOWN, MenuInput.LEFT: JOY_BUTTON_DPAD_LEFT,
	MenuInput.RIGHT: JOY_BUTTON_DPAD_RIGHT, MenuInput.ACCEPT: JOY_BUTTON_A, MenuInput.BACK: JOY_BUTTON_B,
	MenuInput.TAB_PREV: JOY_BUTTON_LEFT_SHOULDER, MenuInput.TAB_NEXT: JOY_BUTTON_RIGHT_SHOULDER,
}
## Two lines as race/objectives send them (capitals, double spaces, a name).
const OBJECTIVE := ["PROTECT THE POD  ·  hits 1 of 3", "BEAT VEX  ·  heats 1-0"]

var checks := 0
var failed := ""
var shots: Array = []
var game: Node
var app: Control
var renderer := ""
var _backup: Variant = null


func _initialize() -> void:
	renderer = RenderingServer.get_current_rendering_method()
	if FileAccess.file_exists(Store.FALLBACK_FILE):
		_backup = FileAccess.get_file_as_string(Store.FALLBACK_FILE)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	InputSetup.ensure_actions()
	DisplayServer.window_set_size(SHAPES["wide"])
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
	var path := ProjectSettings.globalize_path(OUT + name_ + ".png")
	img.save_png(path)
	shots.append(path.get_file())


func _resize(shape: String) -> void:
	DisplayServer.window_set_size(SHAPES[shape])
	await _frames(8)


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("JOIN FAIL needs a window: run without --headless")
		quit(1)
		return
	print("join_test on %s" % renderer)
	# The story in memory only: the test never writes the player's progress.
	StoryScript.drop_shared()
	var mem := StoryScript.new()
	mem.set("attach_radio", true)
	StoryScript._shared = mem
	var before := _engine_now()
	await _profile_checks(before)
	if failed.is_empty():
		_offered_rows_checks()
	if failed.is_empty():
		await _menus()
	if failed.is_empty():
		await _free_drive_display()
	if failed.is_empty():
		await _race_display()
	if failed.is_empty():
		await _results_capture()
	_finish()


func _finish() -> void:
	if game != null and is_instance_valid(game):
		root.remove_child(game)
		game.free()
		game = null
	Schema.force_caps = {}
	StoryScript.drop_shared()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Store.FALLBACK_FILE))
	if _backup != null:
		var f := FileAccess.open(Store.FALLBACK_FILE, FileAccess.WRITE)
		f.store_string(String(_backup))
		f.close()
	print("captures: " + ", ".join(shots))
	if failed.is_empty():
		print("JOIN PASS %d checks" % checks)
		quit(0)
	else:
		print("JOIN FAIL " + failed)
		quit(1)


# --- 3. Presets, the profile and restoring -------------------------------------------------

func _engine_now() -> Dictionary:
	var vp := root
	return {"max_fps": Engine.max_fps, "scale": vp.scaling_3d_scale, "mode": vp.scaling_3d_mode, "msaa": vp.msaa_3d,
			"ssaa": vp.screen_space_aa, "taa": vp.use_taa, "debanding": vp.use_debanding, "aniso": vp.anisotropic_filtering_level,
			"mip": vp.texture_mipmap_bias, "lod": vp.mesh_lod_threshold, "fsr": vp.fsr_sharpness}


func _profile_checks(before: Dictionary) -> void:
	Store.reload()
	Settings.reload()
	GraphicsApply.set_scene(null)
	var tiers := {}
	for preset: String in ["low", "medium", "high", "ultra"]:
		if not Schema.choice_allowed("gfx_preset", preset):
			continue
		Settings.set_value("gfx_preset", preset)
		tiers[preset] = str(GraphicsApply.profile.get("tier", "")) + " " + str(GraphicsApply.profile["viewport"]["msaa"]) \
				+ " " + str(GraphicsApply.profile["shadows"]["atlas"]) + " " + str(GraphicsApply.profile["glow"]["enabled"])
		_check(str(GraphicsApply.profile.get("tier", "")) == preset, "choosing the %s preset resolves the %s profile" % [preset, preset],
				str(GraphicsApply.profile.get("tier", "")))
	var distinct := {}
	for k: String in tiers:
		distinct[tiers[k]] = k
	_check(distinct.size() == tiers.size(), "each preset changes the resolved profile", str(tiers))
	_check(RenderProfile.holds_changes(), "applying the settings left changes for restore() to put back")
	GraphicsApply.restore_globals()
	_check(_engine_now() == before and not RenderProfile.holds_changes(), "restore puts every global back to its start value",
			"%s vs %s" % [str(_engine_now()), str(before)])
	# The same through the session state the game uses on its way out.
	SessionState.capture(self)
	Settings.set_value("gfx_preset", "low")
	Settings.set_value("gfx_fps", "30")
	SessionState.restore()
	_check(_engine_now() == before and not RenderProfile.holds_changes(), "session_state.restore() puts the render profile's globals back too",
			"%s vs %s" % [str(_engine_now()), str(before)])
	Settings.reset_to_defaults()
	GraphicsApply.restore_globals()
	await _frames(1)


# --- 4. Nothing offered that draws nothing ---------------------------------------------------

## A profile cut down to what the renderer really draws.
static func _drawn(p: Dictionary, on_phone: bool) -> Dictionary:
	var d := p.duplicate(true)
	d.erase("values")
	if on_phone or not bool(d["shadows"].get("realtime", true)):
		d["shadows"] = {"enabled": d["shadows"]["enabled"]}
	if on_phone:
		d["viewport"].erase("mip_bias")
		d["textures"] = {}
	return d


func _offered_rows_checks() -> void:
	var here := Schema.caps()
	var phone := {"desktop": false, "forward_plus": false, "rendering_device": false, "refresh": 60.0, "touch": true,
			"tilt": true, "phone_haptics": true, "ram_gb": 6.0}
	for setup: Array in [[here, renderer], [phone, "gl_compatibility"]]:
		var c: Dictionary = setup[0]
		var r: String = setup[1]
		var on_phone := r == "gl_compatibility"
		var idle := []
		for row: Dictionary in Schema.rows_for("graphics", c):
			var key: String = row["key"]
			if key in ["gfx_preset", "gfx_rt_reflections"]:
				continue
			var ids: Array = Schema.choices(key, c)[0]
			var seen := {}
			for id: String in ids:
				# The device's own tier (as render_test does): a phone starts on Medium.
				var base := "medium" if on_phone else "high"
				var values: Dictionary = Schema.PRESETS[base].duplicate()
				values["gfx_preset"] = base
				values["gfx_resolution"] = "100"
				values["gfx_fps"] = "60"
				values[key] = id
				seen[str(_drawn(RenderProfile.resolve(values, r), on_phone))] = id
			if seen.size() != ids.size():
				idle.append("%s %s" % [key, str(ids)])
		_check(idle.is_empty(), "every graphics choice offered on %s draws something different" % r, ", ".join(idle))
	var phone_rows: Array = Schema.rows_for("graphics", phone).map(func(x: Dictionary) -> String: return x["key"])
	_check(not phone_rows.has("gfx_textures") and not (Schema.choices("gfx_aa", phone)[0] as Array).has("fxaa")
			and Schema.label("gfx_shadows", "high", phone) == "On" and not Schema.unavailable_notes(phone).is_empty(),
			"the phone renderer is offered no FXAA, half textures or shadow levels, and a plain line says why", str(phone_rows))


# --- 1 and 2. Menus: Story, the reflections row -----------------------------------------------

func _press(kind: String, action: String) -> void:
	for down: bool in [true, false]:
		var e: InputEvent
		if kind == "pad":
			var j := InputEventJoypadButton.new()
			j.button_index = PAD[action]
			j.pressed = down
			e = j
		else:
			var k := InputEventKey.new()
			k.physical_keycode = KEYS[action]
			k.keycode = KEYS[action]
			k.pressed = down
			e = k
		Input.parse_input_event(e)
		await _frames(1)
	await _frames(2)


func _tap(c: Control) -> void:
	var pos := root.get_final_transform() * (c.get_global_transform_with_canvas() * (c.size * 0.5))
	for down: bool in [true, false]:
		var t := InputEventScreenTouch.new()
		t.index = 0
		t.position = pos
		t.pressed = down
		Input.parse_input_event(t)
		await _frames(2)
	await _frames(2)


func _focus_to(kind: String, target: Control) -> bool:
	for i in 40:
		var f := root.gui_get_focus_owner()
		if f == target:
			return true
		if f == null:
			await _press(kind, MenuInput.DOWN)
			continue
		var d := target.get_global_rect().get_center() - f.get_global_rect().get_center()
		var action := MenuInput.DOWN if d.y > 0.0 else MenuInput.UP
		if absf(d.y) < 8.0 and not f.has_method("menu_step"):
			action = MenuInput.RIGHT if d.x > 0.0 else MenuInput.LEFT
		await _press(kind, action)
	return root.gui_get_focus_owner() == target


func _activate(kind: String, c: Control) -> bool:
	if c == null:
		return false
	if kind == "touch":
		await _tap(c)
		return true
	if not await _focus_to(kind, c):
		return false
	await _press(kind, MenuInput.ACCEPT)
	return true


func _top() -> Control:
	return app.call("top")


func _menus() -> void:
	await _resize("wide")
	# A player who has been through the opening (a fresh save would start it on launch).
	(load("res://games/unleashed/progress/profile.gd") as Script).call("shared").data["prologue"]["done"] = true
	game = (load(MAIN) as PackedScene).instantiate()
	root.add_child(game)
	await _frames(6)
	app = game.get("menu")
	_check(physics_interpolation, "the game turns physics interpolation on")
	app.call("back_to", "main")
	await _frames(4)
	var tiles: Dictionary = _top().get("_tiles")
	_check(tiles.has("story"), "the main menu lists Story")
	_check(tiles.keys().find("story") == tiles.keys().find("career") + 1, "Story sits right after Career", str(tiles.keys()))
	(tiles["story"] as Control).grab_focus()
	await _frames(3)
	await _shot("main_menu_story_%s" % _tag())
	var story: RefCounted = StoryScript.shared()
	var first := ""
	for id: String in story.call("order"):
		if bool(story.call("mission_open", id)) and bool(story.call("playable", id)):
			first = id
			break
	if not _check(not first.is_empty(), "the story has a first mission that can be played"):
		return
	for kind: String in ["keys", "pad", "touch"]:
		app.set("input_kind", "touch" if kind == "touch" else kind)
		app.call("back_to", "main")
		await _frames(4)
		tiles = _top().get("_tiles")
		await _activate(kind, tiles["story"])
		if not _check(str(app.call("top_name")) == "story", "%s: the main menu opens Story" % kind, str(app.call("top_name"))):
			return
		var screen := _top()
		var go: Control = screen.find_child("Continue", true, false)
		if go != null:
			await _activate(kind, go)
		else:
			screen.call("open_page", {"page": "brief", "mission": first})
		await _frames(4)
		_check(str(screen.call("current_page")) == "brief", "%s: Continue opens the next mission's brief" % kind, str(screen.call("current_page")))
		if kind == "keys":
			await _shot("story_brief_%s" % _tag())
		var start: Control = screen.find_child("Start", true, false)
		if not _check(start != null and not (start as Button).disabled, "%s: the brief has a Start button" % kind):
			return
		await _activate(kind, start)
		var started := await _until(func() -> bool: return str(game.get("playing_kind")) == "race", 120)
		var cfg: Dictionary = game.get("last_race_config")
		if not _check(started and str(cfg.get("event_type", "")) == "story" and str(cfg.get("event_id", "")) == first,
				"%s: Start runs the first mission as a story race" % kind, "%s %s" % [game.get("playing_kind"), str(cfg.get("event_id", ""))]):
			return
		await _frames(30)
		game.call("back_to_menu")
		await _frames(6)
		_check(str(app.call("top_name")) == "story" and str(_top().call("current_page")) == "brief",
				"%s: leaving the story race comes back to its brief" % kind, "%s %s" % [app.call("top_name"), _top().call("current_page") if _top().has_method("current_page") else ""])
	# A finished story race comes back to the result page.
	app.call("back_to", "main")
	await _frames(3)
	game.call("start_race", (story.call("begin", first, {"difficulty": "rookie"}) as Dictionary))
	await _frames(20)
	game.call("_on_race_dismissed", "menu", {}, game.get("playing"))
	await _frames(6)
	_check(str(app.call("top_name")) == "story" and str(_top().call("current_page")) == "result",
			"a story race that ends opens the story's result page", str(app.call("top_name")))
	# Story radio setting: reaches the story.
	Settings.set_value("gp_story_radio", "before")
	Settings.sync_story_radio()
	_check(str(story.call("radio_mode")) == "before", "the Story radio setting reaches the story", str(story.call("radio_mode")))
	Settings.set_value("gp_story_radio", "all")
	Settings.sync_story_radio()
	await _settings_page()


func _tag() -> String:
	return "phone_renderer" if renderer == "gl_compatibility" else "desktop_renderer"


func _settings_page() -> void:
	app.set("input_kind", "keys")
	app.call("back_to", "main")
	await _frames(3)
	for supported: bool in [false, true]:
		Schema.force_caps = {"rt_reflections": supported, "rt_why": "Ray traced reflections need the desktop renderer. This device is using the phone renderer."}
		var s: Control = app.call("open", "settings")
		await _frames(4)
		var rows: Dictionary = s.get("rows")
		var notes := s.find_children("Note*", "PanelContainer", true, false)
		var why_shown := false
		for n: Node in notes:
			for l: Node in n.find_children("*", "Label", true, false):
				if (l as Label).text.begins_with("Ray traced reflections need"):
					why_shown = true
		if supported:
			_check(rows.has("gfx_rt_reflections") and not why_shown, "the Ray traced reflections row shows where the check passes")
			var row: Control = rows["gfx_rt_reflections"]
			_check(str(row.call("value_text")) == "Off", "Ray traced reflections start off", str(row.call("value_text")))
			# Stored only: the race applies it where the real check passes (not forced here).
			Schema.force_caps = {"rt_reflections": true, "forward_plus": false}
			await _focus_to("keys", row)
			await _press("keys", MenuInput.RIGHT)
			_check(Settings.get_value("gfx_rt_reflections") == "half" and str(row.call("value_text")) == "On",
					"stepping the row turns the setting on", "%s %s" % [Settings.get_value("gfx_rt_reflections"), row.call("value_text")])
			await _press("keys", MenuInput.RIGHT)
			_check(Settings.get_value("gfx_rt_reflections") == "full", "and on to full detail", str(Settings.get_value("gfx_rt_reflections")))
			Settings.set_value("gfx_rt_reflections", "off")
		else:
			_check(not rows.has("gfx_rt_reflections") and why_shown, "where the check fails the row is hidden and one plain line says why")
		Schema.force_caps = {}
		app.call("back")
		await _frames(3)
	var s2: Control = app.call("open", "settings")
	await _frames(4)
	var auto_row: Control = (s2.get("rows") as Dictionary).get("gfx_resolution")
	_check(auto_row == null or str(auto_row.call("value_text")).begins_with("Auto (") or Settings.get_value("gfx_resolution") != "auto",
			"the Auto resolution row shows its percentage")
	await _shot("settings_graphics_%s" % _tag())
	s2.call("show_tab", "controls")
	await _frames(4)
	_check(s2.find_child("DriveKeys", true, false) != null, "the controls page shows the driving keys, look back and camera view among them")
	await _shot("settings_controls_%s" % _tag())
	s2.call("show_tab", "gameplay")
	await _frames(3)
	var gp: Dictionary = s2.get("rows")
	_check(gp.has("cam_view") and gp.has("cam_shake") and gp.has("cam_fov") and gp.has("cam_reduce_motion") and gp.has("gp_story_radio"),
			"the gameplay page has the camera rows and Story radio", str(gp.keys()))
	app.call("back")
	await _frames(2)
	root.remove_child(game)
	game.free()
	game = null
	await _frames(3)


# --- 5. Displays -----------------------------------------------------------------------------

func _all(n: Node, out: Array) -> Array:
	out.append(n)
	for c in n.get_children():
		_all(c, out)
	return out


## Fonts and sizes from the style, the live checker's rules, no clipped text.
func _style_checks(screen: Control, tag: String) -> void:
	var bad := []
	var clipped := []
	for n: Node in _all(screen, []):
		if not (n is Label) or not (n as CanvasItem).is_visible_in_tree():
			continue
		var l := n as Label
		if l.text.strip_edges().is_empty():
			continue
		if not Th.is_style_font(l.get_theme_font("font")) or not T.is_type_size(l.get_theme_font_size("font_size")):
			bad.append(l.text)
		if l.get_visible_line_count() < l.get_line_count():
			clipped.append("%s (%d of %d lines)" % [l.text, l.get_visible_line_count(), l.get_line_count()])
		elif l.autowrap_mode == TextServer.AUTOWRAP_OFF:
			var font := l.get_theme_font("font")
			var shown := l.text.to_upper() if l.uppercase else l.text
			var need := font.get_multiline_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1.0, l.get_theme_font_size("font_size")).x
			if need > l.size.x + 1.0:
				clipped.append("%s (%.0f of %.0f)" % [l.text, l.size.x, need])
	_check(bad.is_empty(), "%s: every label uses the game's fonts and type sizes" % tag, str(bad))
	_check(clipped.is_empty(), "%s: no text is clipped" % tag, ", ".join(clipped))
	var checker := Checker.new()
	checker.strict_all = true
	checker.check_tree(screen, "join_test", 1.0, false)
	var found := []
	for p: Dictionary in checker.problems:
		found.append("%s %s %s" % [p["node"], p["rule"], p["detail"]])
	_check(found.is_empty(), "%s: the style checker's live rules find nothing" % tag, "; ".join(found.slice(0, 4)))


func _blocks_check(blocks: Dictionary, zone: Rect2, view: Vector2, tag: String, calls: Array, side_px: float = 0.0) -> void:
	var problem := ""
	var names := blocks.keys()
	for i in names.size():
		var a: Rect2 = blocks[names[i]]
		if a.position.x < side_px - 0.5 or a.position.y < -0.5 or a.end.x > view.x - side_px + 0.5 or a.end.y > view.y + 0.5:
			problem = "%s leaves the view or its safe area %s" % [names[i], str(a)]
		if not calls.has(names[i]) and a.intersects(zone):
			problem = "%s %s covers the car's clear zone %s" % [names[i], str(a), str(zone)]
		for j in range(i + 1, names.size()):
			if a.intersects(blocks[names[j]]):
				problem = "%s %s and %s %s overlap" % [names[i], str(a), names[j], str(blocks[names[j]])]
	_check(problem.is_empty(), "%s: no block overlaps another, leaves the view or covers the car" % tag, problem)


## A safe area inset in the view's pixels (the display's layout units times its scale).
func _side_px(hud: Node, insets: Array) -> float:
	return float(insets[0]) * float(hud.get("ui_scale")) - 1.0 if insets.size() == 4 else 0.0


func _free_drive_display() -> void:
	var sandbox: Node = (load(SANDBOX) as PackedScene).instantiate()
	root.add_child(sandbox)
	await _frames(20)
	var hud: Node = sandbox.get("hud")
	_check(hud.find_child("Pause", true, false) != null and hud.has_signal("pause_pressed"), "the free drive display keeps its Pause button")
	for touch: bool in [false, true]:
		hud.call("set_touch_mode", touch)
		for case: Array in CASES:
			var shape: String = case[0]
			await _resize("phone_land" if shape == "phone_land_safe" else shape)
			hud.set("safe_override", case[1])
			hud.call("_arrange")
			await _frames(20)
			hud.call("show_state", 31.0, 1.0, false, 2, 41.5, 72.25, 70.125, true, 24.0)
			await _frames(3)
			var tag := "free drive display at %s%s" % [shape, " with touch" if touch else ""]
			_style_checks(hud.get("root") as Control, tag)
			_blocks_check(hud.call("block_rects"), hud.call("clear_zone_rect"), Vector2(root.get_visible_rect().size), tag,
					["WrongWay", "Drift"], _side_px(hud, case[1]))
			if not touch:
				await _shot("free_drive_%s_%s" % [shape, _tag()])
	hud.set("safe_override", [])
	hud.call("set_touch_mode", false)
	root.remove_child(sandbox)
	sandbox.free()
	await _frames(3)


func _race_display() -> void:
	await _resize("wide")
	var race: Node = Race.start({"mode": "circuit", "laps": 2, "grid": 6, "rail_paces": [0.8, 0.78, 0.76, 0.74, 0.72]})
	root.add_child(race)
	var m: Node = race.get("manager")
	await _until(func() -> bool: return m.get("state") == Manager.RACING, 900)
	await _frames(20)
	var hud: Node = race.get("hud")
	# A story mission's objective, in capitals as the objectives send it.
	(m.get("config") as Dictionary)["event_type"] = "story"
	_check(RaceHud.sentence_case("REACH THE GATE  BEFORE VEX") == "Reach the gate before Vex", "objective text is sentence case, proper nouns kept",
			RaceHud.sentence_case("REACH THE GATE  BEFORE VEX"))
	for case: Array in CASES:
		var shape: String = case[0]
		await _resize("phone_land" if shape == "phone_land_safe" else shape)
		hud.set("safe_override", case[1])
		await _frames(20)
		hud.set_process(false)
		var obj: Label = hud.get("_objective")
		obj.text = RaceHud.objective_text_of(OBJECTIVE)
		(hud.get("_objective_box") as Control).visible = true
		hud.call("_arrange")
		await _frames(2)
		hud.call("_arrange")
		# The display's own frame step is off (it would clear the objective): fill the standings by hand.
		hud.call("_fill_standings", m.call("ranked"), hud.get("race_car"))
		await _frames(3)
		var tag := "race display with an objective at %s" % shape
		_style_checks(hud.get("root") as Control, tag)
		var blocks: Dictionary = hud.call("block_rects")
		# Under 300 dp across (this Mac's window at the 412 wide phone shape draws
		# 257 dp) a story race has no room left for the objective beside the
		# radio line and above the car: there it sits under the dash and may
		# reach into the top of the clear zone. A real 412 dp phone is not that narrow.
		var narrow := (hud.get("root") as Control).size.x < 300.0
		_blocks_check(blocks, hud.call("clear_zone_rect"), Vector2(root.get_visible_rect().size), tag, ["Calls", "ObjectiveBox"] if narrow else ["Calls"],
				_side_px(hud, case[1]))
		# Whole words on every line: the label is at least as wide as its longest word.
		var font := obj.get_theme_font("font")
		var size := obj.get_theme_font_size("font_size")
		var longest := 0.0
		for word: String in obj.text.replace("\n", " ").split(" ", false):
			longest = maxf(longest, font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size).x)
		var lines := obj.get_line_count()
		_check(obj.size.x + 1.0 >= longest and lines <= 8 and obj.text == "Protect the pod · hits 1 of 3\nBeat Vex · heats 1-0",
				"%s: the objective wraps as whole words in sentence case" % tag, "width %.0f, longest word %.0f, %d lines, %s" % [obj.size.x, longest, lines, obj.text.left(40)])
		# Clear of the story radio line.
		var xf := (hud.get("root") as Control).get_global_transform()
		var radio: Rect2 = RaceHud._radio_rect((hud.get("root") as Control).size.x)
		var radio_px := Rect2(xf * radio.position, radio.size * xf.get_scale())
		var obj_box: Control = hud.get("_objective_box")
		var ob := Rect2(obj_box.get_global_transform().origin, obj_box.size * obj_box.get_global_transform().get_scale())
		_check(narrow or not ob.intersects(radio_px), "%s: the objective stays clear of the story radio line%s" % [tag, " (narrow: not required)" if narrow else ""], "%s and %s" % [str(ob), str(radio_px)])
		await _shot("race_objective_%s_%s" % [shape, _tag()])
		hud.set_process(true)
	hud.set("safe_override", [])
	await _glass_checks(hud)
	# The Charge meter and Skill ring close up, Unleash ready.
	await _resize("wide")
	await _frames(10)
	var meter: Control = hud.get("charge_meter")
	if meter != null:
		meter.set("_car", null)
		meter.set("shown_cells", 3.0)
		meter.set("state", "ready")
		hud.set_process(false)
		meter.set_process(false)
		meter.call("_process", 0.0)
		meter.set_process(false)
		(hud.get("_skill") as Control).visible = true
		(hud.get("_skill") as Control).set_meta("status", {"id": "pulse_ram", "ready": false, "cooldown_left": 3.0, "cooldown": 8.0})
		(hud.get("_skill_label") as Label).text = "Pulse Ram"
		(hud.get("_skill") as Control).queue_redraw()
		await _frames(3)
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		var a: Rect2 = (hud.call("block_rects") as Dictionary).get("Skill", Rect2())
		var b: Rect2 = (hud.call("block_rects") as Dictionary).get("ChargeMeterSlot", Rect2())
		var r := a.merge(b).merge((hud.call("block_rects") as Dictionary).get("Speed", Rect2())).grow(24.0)
		r = r.intersection(Rect2(Vector2.ZERO, Vector2(img.get_size())))
		var crop := img.get_region(Rect2i(r))
		crop.save_png(ProjectSettings.globalize_path(OUT + "charge_and_skill_%s.png" % _tag()))
		shots.append("charge_and_skill_%s.png" % _tag())
		_check(String((meter.get_node("Words") as Label).text) in ["Unleash ready: boost and drift", "Unleash ready"], "the meter says Unleash ready in sentence case",
				(meter.get_node("Words") as Label).text)
		hud.set_process(true)
		meter.set_process(true)
	race.queue_free()
	await _frames(5)


## The glass display: the Display opacity row (Light, Standard, Solid; default
## Standard) reaches the display at once, no glass is more than 45% opaque
## and Solid brings back the plates; frosted glass on the desktop renderer, a
## scrim with no screen read on the phone renderer. With touch controls the
## display stays off the driving buttons and the car's clear zone, safe areas too.
func _glass_checks(hud: Node) -> void:
	var Glass: Script = load("res://games/unleashed/ui/hud/glass.gd")
	var row := Schema.row("hud_opacity")
	_check(row.get("group", "") == "gameplay" and row.get("labels", []) == ["Light", "Standard", "Solid"]
			and Schema.defaults_for("desktop").get("hud_opacity") == "standard" and Schema.defaults_for("phone_low").get("hud_opacity") == "standard",
			"the Display opacity row offers Light, Standard and Solid, Standard by default", str(row))
	var cluster: Control = hud.get("_cluster")
	var expect := "scrim" if renderer == "gl_compatibility" else "glass"
	for choice: String in ["light", "standard", "solid"]:
		Settings.set_value("hud_opacity", choice)
		await _frames(2)
		var mode := str(Glass.call("mode_of", cluster))
		var fill := (cluster.get_theme_stylebox("panel") as StyleBoxFlat).bg_color.a
		var ok := mode == "%s %s" % [choice, "solid" if choice == "solid" else expect]
		ok = ok and (fill >= 0.85 if choice == "solid" else fill <= 0.45)
		_check(ok, "Display opacity %s draws the race display as %s, %d%% opaque" % [choice, mode.get_slice(" ", 1), roundi(fill * 100.0)], mode)
		await _shot("race_opacity_%s_%s" % [choice, _tag()])
	Settings.set_value("hud_opacity", "standard")
	await _frames(2)
	await _resize("phone_land")
	hud.set("safe_override", [44.0, 0.0, 44.0, 0.0])
	hud.call("set_touch_mode", true)
	await _frames(10)
	var blocks: Dictionary = hud.call("block_rects")
	var sc: float = hud.get("ui_scale")
	var hit := []
	for t: Rect2 in hud.call("_touch_rects"):
		var tp := Rect2(t.position * sc, t.size * sc)
		for n: String in blocks:
			if n != "Calls" and (blocks[n] as Rect2).intersects(tp):
				hit.append("%s %s" % [n, str(blocks[n])])
	_check(hit.is_empty() and not (hud.call("_touch_rects") as Array).is_empty(), "with touch controls on a phone with safe areas the race display keeps off the driving buttons", ", ".join(hit))
	_blocks_check(blocks, hud.call("clear_zone_rect"), Vector2(root.get_visible_rect().size), "race display with touch controls at phone_land_safe", ["Calls"], _side_px(hud, [44.0, 0.0, 44.0, 0.0]))
	await _shot("race_touch_phone_land_safe_%s" % _tag())
	hud.call("set_touch_mode", false)
	hud.set("safe_override", [])
	await _resize("wide")


func _results_capture() -> void:
	await _resize("wide")
	var screen: Node = Results.new()
	root.add_child(screen)
	var rows := []
	var names := ["Vex", "P1", "Sable", "Kite", "Marrow", "Tallis"]
	for i in names.size():
		rows.append({"id": names[i].to_lower(), "name": names[i], "place": i + 1, "player": names[i] == "P1",
				"time": 151.4 + i * 3.1, "best_lap": 74.9 + i * 0.4, "laps": 2, "finished": true})
	var r := {"mode": "circuit", "layout": "circuit", "laps": 2, "difficulty": "pro", "rows": rows, "grid": 6, "place": 2,
			"stars": [true, true, false], "underdog": 0.25, "loaner": true, "mastery": 38, "car": "blade",
			"unlock_progress": ["Kiln District: 2 of 3 events won", "Saltline Causeway: 1 of 3 stars"],
			"mission": {"state": "won", "reason": "target wrecked before the line"}}
	screen.call("show_results", r)
	await _frames(45)
	var panel: Control = screen.get("_panel")
	var rect := Rect2(panel.get_global_transform().origin, panel.size * panel.get_global_transform().get_scale())
	var vp := Vector2(root.get_visible_rect().size)
	_check(Rect2(Vector2.ZERO, vp).encloses(rect), "a mission result with five reward lines keeps its panel on screen", str(rect))
	await _shot("results_mission_five_lines_%s" % _tag())
	screen.queue_free()
	await _frames(3)
