extends Button
## One setting on screen: its name and a line of help on the left, the value
## between two arrows on the right. Left and right (keys, D-pad, stick) or the
## arrows (touch, mouse) step it; choosing it (A, Enter, a tap) steps forward.

signal stepped(dir: int)

const Look := preload("res://games/unleashed/ui/menus/look.gd")

var key := ""
var _title: Label
var _help: Label
var _value: Label
var _less: Button
var _more: Button
var _row: BoxContainer
var _stepper: HBoxContainer
## A short screen (a phone held sideways): the row is drawn a step smaller.
var _dense := false


func setup(row_key: String, title: String, help: String) -> void:
	key = row_key
	name = "Row_" + row_key
	theme = Look.theme()
	theme_type_variation = "ListRow"
	focus_mode = Control.FOCUS_ALL
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_row = BoxContainer.new()
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_row.offset_left = Look.GAP
	_row.offset_right = -Look.GAP_SMALL
	_row.add_theme_constant_override("separation", Look.GAP_SMALL)
	add_child(_row)
	var words := VBoxContainer.new()
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_theme_constant_override("separation", 2)
	_row.add_child(words)
	_title = Look.text(title, "body_strong", Look.WHITE, true)
	words.add_child(_title)
	_help = Look.text(help, "label", Look.MUTED, true)
	_help.visible = not help.is_empty()
	words.add_child(_help)
	_stepper = HBoxContainer.new()
	_stepper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stepper.alignment = BoxContainer.ALIGNMENT_END
	_stepper.add_theme_constant_override("separation", Look.GAP_SMALL)
	_row.add_child(_stepper)
	_less = _arrow("chevron_left", "Previous", -1)
	_stepper.add_child(_less)
	_value = Look.Style.number("", "body_strong")
	_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_value.custom_minimum_size = Vector2(152, 0)
	_value.clip_text = true
	_value.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_stepper.add_child(_value)
	_more = _arrow("chevron_right", "Next", 1)
	_stepper.add_child(_more)
	pressed.connect(func() -> void: stepped.emit(1))
	stepped.connect(func(_d: int) -> void: Look.sound(self, "move"))
	Look.Style.Motion.add_press_feedback(self)
	_fit_height()


func _arrow(icon_name: String, label: String, dir: int) -> Button:
	var b := Look.Style.icon_button(icon_name, label)
	b.name = "Less" if dir < 0 else "More"
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.pressed.connect(func() -> void: stepped.emit(dir))
	return b


func set_value_text(text: String) -> void:
	_value.text = text


func value_text() -> String:
	return _value.text


## Narrow screens put the value under the name, across the row.
func set_compact(compact: bool) -> void:
	_row.vertical = compact
	_row.add_theme_constant_override("separation", Look.GAP_SMALL / 2 if compact else Look.GAP_SMALL)
	_row.offset_top = 8.0 if compact else 0.0
	_row.offset_bottom = -8.0 if compact else 0.0
	_value.custom_minimum_size.x = 0.0 if compact else (128.0 if _dense else 152.0)
	_value.size_flags_horizontal = Control.SIZE_EXPAND_FILL if compact else Control.SIZE_FILL
	_fit_height.call_deferred()


## A short screen: the name at 14, the help at 12, 20 dp arrows (their tap areas
## stay 48) and a 56 dp row, so more rows show; off: as designed.
func set_dense(dense: bool) -> void:
	_dense = dense
	_title.theme_type_variation = "TextLabelStrong" if dense else "TextBodyStrong"
	_help.theme_type_variation = "TextCaption" if dense else "TextLabel"
	_value.custom_minimum_size.x = (128.0 if dense else 152.0) if not _row.vertical else 0.0
	for b: Button in [_less, _more]:
		b.add_theme_constant_override("icon_max_width", Look.T.ICON_SMALL if dense else Look.T.ICON)
	_fit_height.call_deferred()


func is_dense() -> bool:
	return _dense


func _fit_height() -> void:
	if _row == null:
		return
	var need := _row.get_combined_minimum_size().y + (32.0 if _row.vertical else (8.0 if _dense else 16.0))
	custom_minimum_size = Vector2(0, maxf(56.0 if _dense else 76.0, need))


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and _row != null:
		_fit_height.call_deferred()


func menu_step(dir: int) -> void:
	stepped.emit(dir)


func menu_accept() -> void:
	stepped.emit(1)
