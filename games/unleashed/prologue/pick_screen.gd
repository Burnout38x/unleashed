extends Control
## The choice of the borrowed car: the three stand cars (Lumen, Tempest,
## Meridian) in 3D on the showroom stage (garage/garage_stage.gd, used as it
## is), one card each with its level and one line on how it drives, and one
## primary button. Left and right (keys, D-pad, stick) or a tap pick a card;
## accept or the button takes it to the line. Landscape: cards along the bottom.
##
##   var p := PickScreen.new(); p.cars = [{id, line}, ...]; p.reduced = false; add_child(p)
##   p.chosen.connect(func(id: String) -> void: ...)

signal chosen(car_id: String)

const Stage := preload("res://games/unleashed/garage/garage_stage.gd")
const Style := preload("res://games/unleashed/style/style.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const Motion := preload("res://games/unleashed/style/motion.gd")
const UiScale := preload("res://games/unleashed/race/ui_scale.gd")
const Roster := preload("res://games/unleashed/roster/roster.gd")
const Overlay := preload("res://games/unleashed/prologue/overlay.gd")

var cars: Array = []
var reduced := false
var selected := 1
var stage: Control
var cards: Array[Button] = []
var go_button: Button
var _ui: Control
var _heading: Control
var _row: HBoxContainer
var _taken := false
var _stick_ready := true


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_PASS
	var back := ColorRect.new()
	back.color = T.NEAR_BLACK
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	_ui = Control.new()
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.theme = Style.theme()
	add_child(_ui)
	# Heading, then the car on its stage filling the space, then the cards and the button.
	var page := VBoxContainer.new()
	page.name = "Page"
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_theme_constant_override("separation", T.S2)
	_ui.add_child(page)
	var head := Style.stack(T.S1)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(Style.text("Corvo's slot, Lowtide Quarter", "overline", T.EMBER))
	var title := Style.text("Take one to the line", "headline", T.TEXT, true)
	title.name = "Title"
	head.add_child(title)
	_badge_box = Style.row(T.S2)
	head.add_child(Style.gap(T.S1))
	head.add_child(_badge_box)
	_blurb = Style.text("", "body", T.TEXT_2, true)
	_blurb.name = "Blurb"
	head.add_child(_blurb)
	_heading = head
	# The words keep their own column; the car has the rest, so nothing lies over it.
	# Both are placed by hand in _arrange (the stage's picture must not size the page).
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_child(spacer)
	stage = Stage.new()
	stage.name = "Stage"
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.focus_mode = Control.FOCUS_NONE
	_ui.add_child(stage)
	_ui.move_child(stage, 0)
	_ui.add_child(head)
	stage.set_spin(not reduced)
	var bottom := Style.row(T.S4)
	_bottom = bottom
	page.add_child(bottom)
	_row = Style.row(T.S3)
	_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(_row)
	for i in cars.size():
		var c: Dictionary = cars[i]
		var b := Style.card_button()
		b.name = "Car_" + str(c["id"])
		b.padding = Vector4(T.S4, T.S3, T.S4, T.S3)
		var stack: VBoxContainer = b.get_child(0) as VBoxContainer
		var level := _level(str(c["id"]))
		var top := Style.row(T.S2)
		var badge := Style.level_badge(level)
		badge.name = "Badge"
		top.add_child(badge)
		top.add_child(Style.text(_name(str(c["id"])), "title_small"))
		stack.add_child(top)
		# On a short screen the badge gives way to a slit of the level colour under the name.
		var lvl := Style.slit(T.S8, T.level_colour(level))
		lvl.name = "Level"
		stack.add_child(lvl)
		var line := Style.text(str(c["line"]), "caption", T.TEXT_2, true)
		line.name = "Line"
		stack.add_child(line)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.size_flags_stretch_ratio = 1.0
		b.pressed.connect(_on_card.bind(i))
		b.focus_entered.connect(func() -> void: select(i))
		_row.add_child(b)
		cards.append(b)
	go_button = Style.button("Take it to the line", "primary", "forward", true)
	go_button.name = "Go"
	go_button.size_flags_vertical = Control.SIZE_SHRINK_END
	go_button.pressed.connect(take)
	bottom.add_child(go_button)
	_page = page
	get_viewport().size_changed.connect(_arrange)
	_arrange()
	select(selected, false)
	if not reduced:
		Motion.stagger(cards)


func _level(id: String) -> String:
	return str(Roster.shared().call("car", id).get("level", "common"))


func _name(id: String) -> String:
	return str(Roster.shared().call("car", id).get("name", id.capitalize()))


var _page: VBoxContainer
var _bottom: HBoxContainer
var _blurb: Label
var _badge_box: HBoxContainer
## Cards are selectors (name and a level slit); the chosen car's level and line sit under the heading.
var _compact := true


func _arrange() -> void:
	var s := UiScale.scale_for(get_viewport())
	var px := get_viewport().get_visible_rect().size
	# Text at its real size (the same oversampling the race display uses), not scaled after drawing.
	Style.fit_dp(_ui, s)
	Overlay.sharpen_text(s * UiScale.screen_px_per_unit(get_viewport()))
	_ui.size = px / s
	var w := _ui.size.x
	var m := float(T.SAFE_PHONE if w < T.PHONE_WIDTH else T.SAFE_DESKTOP)
	_page.position = Vector2(m, m * 0.6)
	_page.size = _ui.size - Vector2(2.0 * m, 1.2 * m)
	var col := clampf(_page.size.x * 0.36, 180.0, 340.0)
	_heading.custom_minimum_size.x = col
	(_heading.get_node("Title") as Label).custom_minimum_size.x = col
	# A short screen: cards show the name and level; the chosen car's line sits under the heading.
	_compact = true
	var each := (_page.size.x - 240.0 - T.S4 - T.S3 * 2.0) / maxf(1.0, float(cards.size()))
	for b: Button in cards:
		var st := b.get_child(0)
		var l := st.get_node_or_null("Line") as Label
		if l != null:
			l.visible = not _compact
			l.custom_minimum_size.x = maxf(80.0, each - 2.0 * T.S4)
		for n: Node in st.find_children("Badge", "", true, false):
			(n as Control).visible = not _compact
		var lv := st.get_node_or_null("Level") as Control
		if lv != null:
			lv.visible = _compact
		b.padding = Vector4(T.S4, T.S2, T.S4, T.S2)
	# A short screen: the car stands further back, so the heading has dark room beside it.
	var far := 10.5 if _ui.size.y < 300.0 else Stage.DIST_DEFAULT
	stage.set("dist", far)
	stage.set("_target_dist", far)
	_blurb.visible = true
	_blurb.custom_minimum_size.x = col
	_heading.position = Vector2(m, m * 0.6)
	_heading.size = Vector2(col, 0)
	var bottom_h := _bottom.get_combined_minimum_size().y
	var stage_left := m + maxf(col, _heading.get_combined_minimum_size().x) + T.S6
	stage.position = Vector2(stage_left, m * 0.6)
	stage.size = Vector2(maxf(120.0, _ui.size.x - m - stage_left), maxf(120.0, _ui.size.y - m * 0.6 - bottom_h - T.S3 - m * 0.6))


func select(i: int, sound: bool = true) -> void:
	if _taken or cards.is_empty():
		return
	i = clampi(i, 0, cards.size() - 1)
	var changed: bool = i != selected or str(stage.get("car_id")) == ""
	selected = i
	for k in cards.size():
		cards[k].modulate = Color(1, 1, 1, 1.0 if k == i else 0.62)
		cards[k].set_pressed_no_signal(k == i)
	if _blurb != null:
		_blurb.text = str(cars[i]["line"])
		for c: Node in _badge_box.get_children():
			c.queue_free()
		var lv := _level(str(cars[i]["id"]))
		_badge_box.add_child(Style.level_badge(lv))
		_badge_box.add_child(Style.text(_name(str(cars[i]["id"])), "title_small"))
	if changed:
		var id := str(cars[i]["id"])
		stage.call("show_car", id, _level(id), not reduced)
		if sound:
			_ui_sound("move")


func selected_id() -> String:
	return str(cars[selected]["id"]) if not cars.is_empty() else ""


func _on_card(i: int) -> void:
	if i == selected:
		take()
	else:
		select(i)


func take() -> void:
	if _taken:
		return
	_taken = true
	_ui_sound("select")
	chosen.emit(selected_id())


func _ui_sound(n: String) -> void:
	var a := get_tree().get_first_node_in_group("unleashed_audio")
	if a != null and a.has_method("ui"):
		a.call("ui", n)


func _unhandled_input(event: InputEvent) -> void:
	if _taken:
		return
	var dir := 0
	var accept := false
	if event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_LEFT, KEY_A:
				dir = -1
			KEY_RIGHT, KEY_D:
				dir = 1
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				accept = true
	elif event is InputEventJoypadButton and event.pressed:
		match (event as InputEventJoypadButton).button_index:
			JOY_BUTTON_DPAD_LEFT:
				dir = -1
			JOY_BUTTON_DPAD_RIGHT:
				dir = 1
			JOY_BUTTON_A:
				accept = true
	elif event is InputEventJoypadMotion and (event as InputEventJoypadMotion).axis == JOY_AXIS_LEFT_X:
		var v := (event as InputEventJoypadMotion).axis_value
		if absf(v) < 0.3:
			_stick_ready = true
		elif _stick_ready and absf(v) > 0.6:
			_stick_ready = false
			dir = 1 if v > 0.0 else -1
	if dir != 0:
		select(selected + dir)
		get_viewport().set_input_as_handled()
	elif accept:
		take()
		get_viewport().set_input_as_handled()


## Frees the stage's viewport now.
func release() -> void:
	if stage != null and is_instance_valid(stage):
		stage.queue_free()
	stage = null
