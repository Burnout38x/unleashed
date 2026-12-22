extends "res://games/unleashed/ui/menus/screen.gd"
## The title: the wordmark over the backdrop and one way in. Any choose input
## (A, Enter, Space, a tap on Start) opens the main menu. Its back is the
## launcher's own menu (Escape or Start), so it has no Back button.

var _col: VBoxContainer
var _word: Label
var _tag: Label
var _start: Button
var _prompt: Label
var _blade: ColorRect


func build() -> void:
	_col = VBoxContainer.new()
	_col.add_theme_constant_override("separation", Look.GAP_SMALL)
	add_child(_col)
	_col.add_child(Look.text("Racing: street speed, kart chaos", "overline", Look.EMBER))
	_word = Look.text("Unleashed", "display")
	_col.add_child(_word)
	_blade = ColorRect.new()
	_blade.color = Look.TEAL
	_blade.custom_minimum_size = Vector2(96, 4)
	_blade.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_blade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_col.add_child(_blade)
	_tag = Look.text("Charge your drift. Unleash it. Send your rivals into the wall.", "body", Look.MUTED, true)
	_col.add_child(_tag)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, Look.GAP)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_col.add_child(gap)
	_start = Look.button("Start", Look.TEXT_ITEM, true, "play")
	_start.name = "Start"
	_start.custom_minimum_size = Vector2(240, 64)
	_start.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_start.pressed.connect(func() -> void: app.call("open", "main"))
	_col.add_child(_start)
	# Room for the Start button's focus ring, so the line under it is never covered.
	var ring_room := Control.new()
	ring_room.custom_minimum_size = Vector2(0, Look.T.FOCUS_GAP + Look.T.FOCUS_WIDTH)
	ring_room.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_col.add_child(ring_room)
	_prompt = Look.text("", "label", Look.MUTED)
	_col.add_child(_prompt)


func first_focus() -> Control:
	return _start


func on_back() -> void:
	pass


func _process(_delta: float) -> void:
	if _prompt == null or app == null:
		return
	var kind: String = app.get("input_kind")
	_prompt.text = {"pad": "Press A to start", "touch": "Tap to start", "mouse": "Click or press Enter to start"}.get(kind, "Press Enter to start")
	# On touch the Start button says it all; the line only helps keys and gamepads.
	_prompt.visible = kind != "touch"
	var pulse := 0.55 + 0.45 * sin(Time.get_ticks_msec() / 400.0)
	_prompt.modulate.a = pulse


func relayout(area: Vector2, narrow: bool) -> void:
	var left := float(Look.Style.safe_margin(area.x)) + (0.0 if narrow else 32.0)
	var w := area.x - left * 2.0
	_blade.custom_minimum_size.x = 96.0
	_start.custom_minimum_size.x = w if narrow else 260.0
	# A short screen (a phone held sideways): Start 56 tall; the wordmark keeps its size.
	_start.custom_minimum_size.y = 56.0 if is_short(area) else 64.0
	_tag.custom_minimum_size.x = minf(w, 560.0)
	_col.anchor_left = 0.0
	_col.anchor_right = 0.0
	_col.anchor_top = 0.5 if narrow else 0.46
	_col.anchor_bottom = _col.anchor_top
	_col.grow_vertical = Control.GROW_DIRECTION_BOTH
	_col.offset_left = left
	_col.offset_right = left + w
	_col.offset_top = 0.0
	_col.offset_bottom = 0.0
