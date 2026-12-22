extends "res://games/unleashed/ui/menus/screen.gd"
## Settings: Graphics, Sound, Controls, Vibration, Gameplay and About. Every
## row is stored the moment it changes and put into effect at once (graphics on
## the running scene). Rows and choices this device cannot do are not shown.
##
## args: {"tab": "graphics", "overlay": true, "leave_text": "Leave test drive"}
## In an overlay (over the sandbox or a race) Back reads Close, and an extra
## button asks the owner to leave the scene (request "leave_scene").

const Schema := preload("res://games/unleashed/settings/schema.gd")
const Settings := preload("res://games/unleashed/settings/settings.gd")
const GraphicsApply := preload("res://games/unleashed/settings/graphics_apply.gd")
const Store := preload("res://games/unleashed/scripts/settings_store.gd")
const StepRow := preload("res://games/unleashed/ui/menus/step_row.gd")
const Data := preload("res://games/unleashed/ui/menus/game_data.gd")

const CREDITS := "res://games/unleashed/ui/credits.json"
const TABS := ["graphics", "sound", "controls", "vibration", "gameplay", "about"]
const TAB_ICONS := {"graphics": "display", "sound": "sound", "controls": "gamepad", "vibration": "vibration", "gameplay": "tune", "about": "about"}

var tab := "graphics"
var rows := {}
var _tab_buttons := {}
var _list: VBoxContainer
var _first: Control
var _leave: Button
var _trigger: Node = null
var _admin_layer: CanvasLayer = null
var _narrow := false


func build() -> void:
	var overlay := bool(args.get("overlay", false))
	var b := make_page("Settings", "")
	if overlay:
		back_button.text = "Close"
		back_button.icon = Look.Style.Icons.texture("close", 96)
		if args.has("leave_text"):
			_leave = Look.button(String(args["leave_text"]), Look.TEXT_BODY, false, "exit")
			_leave.name = "Leave"
			_leave.custom_minimum_size = Vector2(0, 56)
			_leave.pressed.connect(func() -> void: app.call("request", "leave_scene"))
			header.add_child(_leave)
	var bar := HFlowContainer.new()
	bar.add_theme_constant_override("h_separation", Look.GAP_SMALL / 2)
	bar.add_theme_constant_override("v_separation", 0)
	b.add_child(bar)
	var group := ButtonGroup.new()
	for t: String in TABS:
		var button := Button.new()
		button.theme = Look.theme()
		button.theme_type_variation = "Tab"
		button.text = Schema.GROUP_TITLES.get(t, "About")
		button.icon = Look.Style.Icons.texture(TAB_ICONS[t], 96)
		button.toggle_mode = true
		button.button_group = group
		button.focus_mode = Control.FOCUS_ALL
		button.name = "Tab_" + t
		button.custom_minimum_size = Vector2(96, 52)
		button.pressed.connect(func() -> void: show_tab(t))
		bar.add_child(button)
		_tab_buttons[t] = button
	_list = make_list(b, Look.GAP_SMALL)
	var loader := Data.admin_loader()
	if loader != null and bool(loader.call("available")):
		_trigger = loader.call("make_trigger")
		if _trigger != null:
			add_child(_trigger)
			_trigger.connect("triggered", _open_admin)
	Settings.changed().connect(_on_changed)
	show_tab(String(args.get("tab", "graphics")), false)


func _exit_tree() -> void:
	if Settings.changed().is_connected(_on_changed):
		Settings.changed().disconnect(_on_changed)


func has_tabs() -> bool:
	return true


func first_focus() -> Control:
	return _first if _first != null else back_button


func on_tab(dir: int) -> void:
	show_tab(TABS[posmod(TABS.find(tab) + dir, TABS.size())])


func show_tab(t: String, focus: bool = true) -> void:
	tab = t
	_set_title()
	subtitle_label.text = "Changes are kept as you make them." if Store.persistent() else "Changes last until the game closes."
	for k: String in _tab_buttons:
		(_tab_buttons[k] as Button).set_pressed_no_signal(k == t)
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	rows = {}
	_first = null
	if t == "about":
		_build_about()
	else:
		if t == "vibration" and not Store.vibration_on() and not bool(Store.shared("vibration")):
			_list.add_child(coming_note("Vibration is off in the launcher's settings, so nothing here will rumble."))
		for r: Dictionary in Schema.rows_for(t):
			var row: Button = StepRow.new()
			row.call("setup", r["key"], r["title"], Schema.help_for(r["key"]))
			row.call("set_compact", _narrow)
			row.call("set_dense", short)
			var key: String = r["key"]
			row.connect("stepped", func(dir: int) -> void: step(key, dir))
			_list.add_child(row)
			rows[key] = row
			if _first == null:
				_first = row
		_add_notes(t)
		var reset := Look.button("Reset %s to defaults" % Schema.GROUP_TITLES[t].to_lower(), Look.TEXT_BODY, false, "restart")
		reset.name = "Reset"
		reset.pressed.connect(func() -> void:
			app.call("notice", "Reset %s?" % Schema.GROUP_TITLES[t].to_lower(), "Every row here goes back to this device's default.",
					"Reset", func() -> void:
						Settings.reset_to_defaults(t)
						_show_values()))
		_list.add_child(reset)
		_show_values()
	if focus and _first != null:
		app.call("focus_later", _first)


## Plain lines under the rows: what this renderer leaves out and why, why Ray
## traced reflections are not offered here, and the driving keys on Controls.
func _add_notes(t: String) -> void:
	var lines: Array = []
	if t == "graphics":
		lines.append_array(Schema.unavailable_notes())
		var why := Schema.rt_why_not(Schema.caps())
		if not why.is_empty():
			lines.append(why)
	elif t == "controls":
		_add_keys()
	elif t == "sound":
		_add_now_playing()
	for line: String in lines:
		var note := coming_note(line)
		note.name = "Note%d" % _list.get_child_count()
		_list.add_child(note)


## The song playing (title · genre, in secondary text) and a Next song button,
## shown only while a song plays; Next song is hidden when there is nothing to
## skip to (the menus have one song).
func _add_now_playing() -> void:
	var a: Node = Look.Audio.find(get_tree())
	if a == null or not a.has_method("music_track"):
		return
	var track: Dictionary = a.call("music_track")
	if track.is_empty():
		return
	var card := PanelContainer.new()
	card.name = "NowPlaying"
	card.add_theme_stylebox_override("panel", Look.Th.pad(Look.Th.flat(Look.PANEL, Look.T.RADIUS, Look.FAINT, 1), Look.GAP, Look.GAP_SMALL))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Look.GAP)
	card.add_child(row)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_theme_constant_override("separation", 2)
	words.add_child(Look.text("Now playing", "overline", Look.MUTED))
	var line := Look.text("%s · %s" % [track["title"], track["genre"]], "label", Look.MUTED, true)
	line.name = "Track"
	words.add_child(line)
	row.add_child(words)
	var mode: String = str(a.call("music_mode")) if a.has_method("music_mode") else "off"
	var can_skip: bool = mode != "off" and a.has_method("music_next") and Look.Audio.songs_for(mode).size() >= 2
	if can_skip:
		var next := Look.button("Next song", Look.TEXT_BODY)
		next.name = "NextSong"
		next.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		next.pressed.connect(func() -> void:
			if bool(a.call("music_next")):
				var now: Dictionary = a.call("music_track")
				if not now.is_empty():
					line.text = "%s · %s" % [now["title"], now["genre"]]
			else:
				next.disabled = true)
		row.add_child(next)
	_list.add_child(card)


## The driving keys and buttons, drawn as key caps like the menus' hints.
const DRIVE_KEYS := [
	[["W", "S"], ["RT", "LT"], "drive and brake"],
	[["A", "D"], ["Left stick"], "steer"],
	[["Space"], ["A"], "drift"],
	[["Shift"], ["X"], "boost"],
	[["Q"], ["LB"], "gadget"],
	[["E"], ["RB"], "skill"],
	[["C"], ["R3"], "look back"],
	[["V"], ["L3"], "camera view"],
	[["R"], ["Y"], "reset to the track"],
	[["G"], ["View"], "settings while driving"],
]


func _add_keys() -> void:
	var card := PanelContainer.new()
	card.name = "DriveKeys"
	card.add_theme_stylebox_override("panel", Look.Th.pad(Look.Th.flat(Look.PANEL, Look.T.RADIUS, Look.FAINT, 1), Look.GAP, Look.GAP_SMALL + 4))
	var grid := GridContainer.new()
	grid.columns = 2 if _narrow else 3
	grid.add_theme_constant_override("h_separation", Look.GAP)
	grid.add_theme_constant_override("v_separation", Look.GAP_SMALL)
	var head := VBoxContainer.new()
	head.add_theme_constant_override("separation", Look.GAP_SMALL)
	head.add_child(Look.text("Keyboard and gamepad", "overline", Look.MUTED))
	head.add_child(grid)
	card.add_child(head)
	for row: Array in DRIVE_KEYS:
		var keys := HBoxContainer.new()
		keys.add_theme_constant_override("separation", Look.GAP_SMALL / 2)
		for k: String in row[0]:
			keys.add_child(app.call("_key_cap", k, true))
		if not _narrow:
			grid.add_child(keys)
		var pad := HBoxContainer.new()
		pad.add_theme_constant_override("separation", Look.GAP_SMALL / 2)
		if _narrow:
			pad = keys
			pad.add_child(Look.text("or", "caption", Look.MUTED))
		for b: String in row[1]:
			pad.add_child(app.call("_key_cap", b, true))
		grid.add_child(pad)
		var what := Look.text(str(row[2]), "label", Look.WHITE)
		what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(what)
	_list.add_child(card)


func _set_title() -> void:
	var group: String = Schema.GROUP_TITLES.get(tab, "About")
	title_label.text = group if _narrow else ("Settings" if tab == "about" else "Settings · " + group)


func _build_about() -> void:
	var build_line := Look.button("Unleashed", Look.TEXT_BODY)
	build_line.name = "BuildLine"
	build_line.alignment = HORIZONTAL_ALIGNMENT_LEFT
	build_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	build_line.pressed.connect(func() -> void:
		if _trigger != null:
			_trigger.call("tap"))
	_list.add_child(build_line)
	_first = build_line
	var lines := [
		"Graphics, sound, controls and vibration are this game's own and stored with it%s." % (" by the launcher" if Store.uses_kit() else ""),
		"Escape or the gamepad's menu button opens the launcher's menu at any time.",
		"Device class: %s · renderer: %s" % [Schema.device_class().replace("_", " "), RenderingServer.get_current_rendering_method().replace("_", " ")],
	]
	for line: String in lines:
		_list.add_child(Look.text(line, "body", Look.MUTED, true))
	_build_credits()


## Everyone whose work is in the game and what their licence asks for (ui/credits.json, written by
## tools/make_credits.py). Each line takes focus, so a gamepad or the arrow keys can scroll the list.
func _build_credits() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(CREDITS))
	if not data is Dictionary:
		return
	_list.add_child(Look.text("Credits", "title", Look.WHITE))
	for group: Dictionary in (data as Dictionary).get("groups", []):
		if (group["rows"] as Array).is_empty():
			continue
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", Look.box(Color(0.055, 0.07, 0.09, 0.94)))
		var column := VBoxContainer.new()
		column.add_theme_constant_override("separation", Look.GAP_SMALL)
		card.add_child(column)
		_list.add_child(card)
		column.add_child(Look.text(str(group["title"]), "body_strong", Look.WHITE))
		for row: Dictionary in group["rows"]:
			var line := Look.text(str(row["text"]) + ("\n" + str(row["url"]) if row.has("url") else ""), "caption", Look.MUTED, true)
			line.name = "Credit"
			line.focus_mode = Control.FOCUS_ALL
			line.add_theme_stylebox_override("focus", Look.box(Color(1, 1, 1, 0.08)))
			column.add_child(line)


## Steps a row: choices wrap round, numbers stop at their ends, switches flip.
func step(key: String, dir: int) -> void:
	var r := Schema.row(key)
	var value: Variant = Settings.get_value(key)
	match String(r["kind"]):
		"bool":
			value = not bool(value)
		"percent":
			value = clampi(int(value) + dir * int(r["step"]), int(r["min"]), int(r["max"]))
		_:
			var ids: Array = Schema.choices(key)[0]
			value = ids[posmod(ids.find(str(Schema.shown_value(key, value))) + dir, ids.size())]
	Settings.set_value(key, value)
	if key == "gp_story_radio":
		Settings.sync_story_radio()
	_show_values()


func _on_changed(_key: String, _value: Variant) -> void:
	_show_values()


## The Auto row follows the live scale while Auto resolution runs.
func _process(_delta: float) -> void:
	if rows.has("gfx_resolution") and Settings.get_value("gfx_resolution") == "auto" and Engine.get_process_frames() % 30 == 0:
		(rows["gfx_resolution"] as Button).call("set_value_text", "Auto (%d%%)" % GraphicsApply.auto_percent())


func _show_values() -> void:
	for key: String in rows:
		var value: Variant = Settings.get_value(key)
		var text := Schema.label(key, value)
		if key == "gfx_resolution" and value == "auto":
			text = "Auto (%d%%)" % GraphicsApply.auto_percent()
		(rows[key] as Button).call("set_value_text", text)


func _open_admin() -> void:
	if _admin_layer != null:
		return
	var loader := Data.admin_loader()
	var eco := Data.economy()
	if loader == null or eco == null:
		return
	var panel: Control = loader.call("make_panel", eco)
	if panel == null:
		return
	_admin_layer = CanvasLayer.new()
	_admin_layer.layer = 95
	add_child(_admin_layer)
	_admin_layer.add_child(panel)
	app.set("suspended", true)
	panel.connect("closed", func() -> void:
		app.set("suspended", false)
		if _admin_layer != null:
			_admin_layer.queue_free()
			_admin_layer = null
		app.call("_focus_screen", self))


func relayout(area: Vector2, narrow: bool) -> void:
	super.relayout(area, narrow)
	_narrow = narrow
	_set_title()
	subtitle_label.visible = not (narrow and _leave != null)
	if _leave != null:
		_leave.icon = null if narrow else Look.Style.Icons.texture("exit", 96)
		_leave.custom_minimum_size.y = Look.T.TAP_MIN if short else 56
	for k: String in _tab_buttons:
		(_tab_buttons[k] as Button).icon = null if narrow else Look.Style.Icons.texture(TAB_ICONS[k], 96)
	for row: Node in rows.values():
		row.call("set_compact", narrow)
		row.call("set_dense", short)
	# A short screen keeps the six tabs on one line: 14 dp words, 20 dp icons, 48 dp tall.
	for k: String in _tab_buttons:
		var tb := _tab_buttons[k] as Button
		tb.custom_minimum_size = Vector2(88, Look.T.TAP_MIN) if short else Vector2(96, 52)
		for state: String in ["normal", "hover", "pressed", "disabled", "hover_pressed", "focus"]:
			tb.remove_theme_stylebox_override(state)
		if short:
			tb.add_theme_font_size_override("font_size", 14)
			tb.add_theme_constant_override("icon_max_width", Look.T.ICON_SMALL)
			tb.add_theme_constant_override("h_separation", Look.T.S2)
			for state: String in ["normal", "hover", "pressed", "disabled", "hover_pressed"]:
				var look := tb.get_theme_stylebox(state).duplicate() as StyleBox
				look.content_margin_left = Look.T.S3
				look.content_margin_right = Look.T.S3
				tb.add_theme_stylebox_override(state, look)
		else:
			tb.remove_theme_font_size_override("font_size")
			tb.remove_theme_constant_override("icon_max_width")
			tb.remove_theme_constant_override("h_separation")
	set_column(area, 1040.0)
	if _leave != null:
		_leave.text = "Leave" if narrow else String(args.get("leave_text", "Leave"))
