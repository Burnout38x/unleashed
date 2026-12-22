extends "res://games/unleashed/ui/menus/screen.gd"
## The Garage: a showroom with the chosen car on a turntable, the car list
## (yours first, then the ones still to earn), the car's maker, level, drive type
## and stat bars, a row of paints, a headlamp switch and "Drive this car".
## The 3D stage is garage/garage_stage.gd, what it shows and changes is
## garage/garage_data.gd. Three layouts: wide (list, stage, details), side (a
## phone held sideways or a small window: stage with tabs Cars, Details, Paint)
## and stack (a phone held upright: stage over the tabs). Shoulder buttons or Q
## and E change the tab in the two compact layouts.

const PrologueProgress := preload("res://games/unleashed/prologue/progress.gd")
const Data := preload("res://games/unleashed/ui/menus/game_data.gd")
const GarageData := preload("res://games/unleashed/garage/garage_data.gd")
const Rating := preload("res://games/unleashed/rating/rating.gd")
const Stage := preload("res://games/unleashed/garage/garage_stage.gd")
const EMBLEM_SHADER := "res://games/unleashed/garage/garage_emblem.gdshader"
const TABS := ["cars", "details", "upgrades", "paint"]
const TAB_NAMES := {"cars": "Cars", "details": "Details", "upgrades": "Upgrades", "paint": "Paint"}

var _list: VBoxContainer
var _first: Control
var _stage: Control
var _frame: Control
var _mode := ""
var _tab := "cars"
var _cars: Array = []
var _shown := ""
var _pick := ""
var _compact := false

var _list_panel: VBoxContainer
var _info_scroll: ScrollContainer
var _info_card: PanelContainer
var _paint_card: PanelContainer
var _up_card: PanelContainer
var _up_box: VBoxContainer
var _up_buttons := {}
var _right_col: VBoxContainer
var _right_tabs: HBoxContainer
var _right := "details"
var _rating_big: Label
var _rating_note: Label
var _info: VBoxContainer
var _paint_panel: VBoxContainer
var _stage_col: VBoxContainer
var _tab_row: HBoxContainer
var _tab_buttons := {}
var _side_col: VBoxContainer
var _actions: HBoxContainer
var _lights_button: Button
var _spin_button: Button
var _drive_button: Button
var _name_label: Label
var _badge_row: HBoxContainer
var _lock_pill: Control
var _overlay: VBoxContainer
var _state_label: Label
var _about_label: Label
var _maker_row: HBoxContainer
var _maker_mark: ColorRect
var _maker_label: Label
var _lock_card: PanelContainer
var _lock_label: Label
var _bars := {}
var _bar_values := {}
var _mass_label: Label
var _skills_label: Label
var _paint_caption: Label
var _paint_flow: HFlowContainer
var _buy_button: Button
var _wallet_label: Label
var _bar_tween: Tween


func build() -> void:
	var b := make_page("Garage", "")
	_cars = GarageData.cars()
	_frame = Control.new()
	_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(_frame)
	_build_stage()
	_build_list()
	_build_info()
	_build_paint()
	_build_upgrades()
	_build_tabs()
	_mode = ""
	_arrange("wide")
	var driving := Data.selected_car()
	_show(driving if not GarageData.car(driving).is_empty() else (str(_cars[0]["id"]) if not _cars.is_empty() else "blade"), false)


## Back from the shop: the cars and the wallet may have changed.
func refresh() -> void:
	if _stage == null:
		return
	_cars = GarageData.cars()
	_fill_list()
	var keep := _shown
	_shown = ""
	_show(keep, false)


func first_focus() -> Control:
	return _first if _first != null else back_button


func has_tabs() -> bool:
	return _compact


func on_tab(dir: int) -> void:
	if not _compact:
		return
	_set_tab(TABS[posmod(TABS.find(_tab) + dir, TABS.size())])


# --- Parts ------------------------------------------------------------------------

func _build_stage() -> void:
	_stage = Stage.new()
	_stage.name = "Stage"
	_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage.custom_minimum_size = Vector2(240, 150)
	_overlay = VBoxContainer.new()
	_overlay.name = "Overlay"
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_theme_constant_override("separation", 4)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_overlay.offset_left = Look.GAP
	_overlay.offset_top = Look.GAP_SMALL + 4
	_stage.add_child(_overlay)
	_name_label = Look.text("", "headline")
	_name_label.name = "CarName"
	_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(_name_label)
	_badge_row = HBoxContainer.new()
	_badge_row.name = "Badges"
	_badge_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge_row.add_theme_constant_override("separation", Look.GAP_SMALL)
	_overlay.add_child(_badge_row)
	var rating_col := VBoxContainer.new()
	rating_col.name = "RatingBlock"
	rating_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rating_col.add_theme_constant_override("separation", 0)
	var rating_cap := Look.text("Rating", "overline", Look.MUTED)
	rating_cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rating_col.add_child(rating_cap)
	_rating_big = Look.text("", "display")
	_rating_big.name = "Rating"
	_rating_big.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rating_col.add_child(_rating_big)
	_rating_note = Look.text("", "caption", Look.MUTED)
	_rating_note.name = "RatingNote"
	_rating_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rating_col.add_child(_rating_note)
	_overlay.add_child(rating_col)
	# Actions under the stage.
	_actions = HBoxContainer.new()
	_actions.name = "Actions"
	_actions.add_theme_constant_override("separation", Look.GAP_SMALL)
	_lights_button = Look.button("Lights", Look.TEXT_BODY, false, "sun")
	_lights_button.name = "Lights"
	_lights_button.toggle_mode = true
	_lights_button.button_pressed = true
	_lights_button.toggled.connect(_on_lights)
	Look.mark_tab(_lights_button, true)
	_actions.add_child(_lights_button)
	var tools := HBoxContainer.new()
	tools.name = "Tools"
	tools.add_theme_constant_override("separation", Look.GAP_SMALL)
	tools.anchor_left = 1.0
	tools.anchor_right = 1.0
	tools.anchor_top = 1.0
	tools.anchor_bottom = 1.0
	tools.offset_left = -(3 * Look.T.TAP_MIN + 2 * Look.GAP_SMALL + Look.GAP_SMALL)
	tools.offset_right = -Look.GAP_SMALL
	tools.offset_top = -(Look.T.TAP_MIN + Look.GAP_SMALL)
	tools.offset_bottom = -Look.GAP_SMALL
	tools.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tools.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_stage.add_child(tools)
	_spin_button = Look.Style.icon_button("pause", "Stop the turn")
	_spin_button.name = "Spin"
	_spin_button.pressed.connect(_on_spin)
	tools.add_child(_spin_button)
	var zoom_out := Look.Style.icon_button("minus", "Zoom out")
	zoom_out.name = "ZoomOut"
	zoom_out.pressed.connect(func() -> void: _stage.call("zoom_by", 1.18))
	tools.add_child(zoom_out)
	var zoom_in := Look.Style.icon_button("plus", "Zoom in")
	zoom_in.name = "ZoomIn"
	zoom_in.pressed.connect(func() -> void: _stage.call("zoom_by", 0.85))
	tools.add_child(zoom_in)
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_actions.add_child(fill)
	_drive_button = Look.button("Drive this car", Look.TEXT_BODY, true, "check")
	_drive_button.name = "Drive"
	_drive_button.pressed.connect(_on_drive)
	_actions.add_child(_drive_button)


func _build_list() -> void:
	_list_panel = VBoxContainer.new()
	_list_panel.name = "CarList"
	_list_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list = make_list(_list_panel, Look.GAP_SMALL)
	_fill_list()


func _fill_list() -> void:
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	tiles = tiles.filter(func(t: Button) -> bool: return is_instance_valid(t) and not t.is_queued_for_deletion() and t.get_parent() != null)
	_first = null
	var driving := Data.selected_car()
	for car: Dictionary in _cars:
		var id: String = car["id"]
		var state := GarageData.state_of(car)
		if not bool(car["owned"]) and PrologueProgress.driven_once(id):
			state = "Driven once"
		var tile := make_tile(str(car["name"]), "%s · %s" % [String(car["level"]).capitalize(), state],
				id == driving and bool(car["owned"]), "lock" if not bool(car["owned"]) else "wheel" if str(car["drive_type"]) == "wheels" else "hover")
		tile.name = "Car_" + id
		tile.pressed.connect(func() -> void: _choose(id))
		tile.focus_entered.connect(func() -> void: _show(id))
		if not bool(car["owned"]):
			tile.modulate = Color(1, 1, 1, 0.72)
		_list.add_child(tile)
		if _first == null or id == driving:
			_first = tile


func _build_info() -> void:
	_info_scroll = ScrollContainer.new()
	_info_scroll.name = "Details"
	_info_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_info_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_info_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var room := MarginContainer.new()
	room.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		room.add_theme_constant_override(side, Look.T.FOCUS_GAP + Look.T.FOCUS_WIDTH)
	_info_scroll.add_child(room)
	_info = VBoxContainer.new()
	_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_info.add_theme_constant_override("separation", Look.GAP_SMALL + 4)
	room.add_child(_info)
	_state_label = Look.text("", "label_strong", Look.TEAL)
	_state_label.name = "State"
	_info.add_child(_state_label)
	_about_label = Look.text("", "body", Look.MUTED, true)
	_about_label.name = "About"
	_info.add_child(_about_label)
	_maker_row = HBoxContainer.new()
	_maker_row.name = "Maker"
	_maker_row.add_theme_constant_override("separation", Look.GAP_SMALL + 4)
	_maker_mark = ColorRect.new()
	_maker_mark.custom_minimum_size = Vector2(32, 32)
	_maker_mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_maker_mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_maker_row.add_child(_maker_mark)
	_maker_label = Look.text("", "label_strong", Look.WHITE)
	_maker_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_maker_row.add_child(_maker_label)
	_info.add_child(_maker_row)
	_lock_card = PanelContainer.new()
	_lock_card.name = "LockCard"
	_lock_card.add_theme_stylebox_override("panel", Look.Th.pad(Look.Th.flat(Color(Look.EMBER, 0.1), Look.T.RADIUS, Color(Look.EMBER, 0.6), 1), Look.GAP, Look.GAP_SMALL + 4))
	var lock_row := HBoxContainer.new()
	lock_row.add_theme_constant_override("separation", Look.GAP_SMALL + 4)
	var lock_icon := Look.icon("lock", Look.T.ICON, Look.WHITE)
	lock_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lock_row.add_child(lock_icon)
	_lock_label = Look.text("", "label", Look.WHITE, true)
	_lock_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lock_row.add_child(_lock_label)
	_lock_card.add_child(lock_row)
	_info.add_child(_lock_card)
	_info.add_child(Look.Style.slit(Look.T.S10))
	for s: Dictionary in GarageData.STATS:
		var key := str(s["key"])
		var box := VBoxContainer.new()
		box.name = "Stat_" + key
		box.add_theme_constant_override("separation", 2)
		var line := HBoxContainer.new()
		var n := Look.text(str(s["name"]), "label", Look.MUTED)
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(n)
		var v := Look.text("", "label_strong", Look.WHITE)
		v.name = "Value"
		line.add_child(v)
		box.add_child(line)
		var bar := Look.Style.stat_bar(0.0, 0.0, 0.0)
		bar.custom_minimum_size = Vector2(120, 12)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(bar)
		_bars[key] = {"bar": bar, "value": v}
		_info.add_child(box)
	var legend := Look.text("The bar shows where the car sits among all cars. The pale part is its level's range.", "caption", Look.MUTED, true)
	legend.name = "Legend"
	_info.add_child(legend)
	_mass_label = Look.text("", "label", Look.MUTED, true)
	_info.add_child(_mass_label)
	_skills_label = Look.text("", "label", Look.MUTED, true)
	_info.add_child(_skills_label)
	_info_card = _card(_info_scroll)
	_info_card.name = "DetailsCard"


func _build_paint() -> void:
	_paint_panel = VBoxContainer.new()
	_paint_panel.name = "Paint"
	_paint_panel.add_theme_constant_override("separation", Look.GAP_SMALL)
	var top := HBoxContainer.new()
	top.custom_minimum_size.y = Look.T.CONTROL_H
	top.add_theme_constant_override("separation", Look.GAP_SMALL)
	_paint_caption = Look.text("Paint", "label_strong", Look.WHITE)
	_paint_caption.name = "PaintCaption"
	_paint_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_paint_caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_paint_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	top.add_child(_paint_caption)
	_wallet_label = Look.text("", "label", Look.MUTED)
	_wallet_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(_wallet_label)
	_buy_button = Look.button("Buy", Look.TEXT_BODY, true, "coin")
	_buy_button.name = "Buy"
	_buy_button.pressed.connect(_on_buy)
	top.add_child(_buy_button)
	_paint_panel.add_child(top)
	var hold := MarginContainer.new()
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		hold.add_theme_constant_override(side, Look.T.FOCUS_GAP + Look.T.FOCUS_WIDTH)
	_paint_flow = HFlowContainer.new()
	_paint_flow.name = "Swatches"
	_paint_flow.add_theme_constant_override("h_separation", Look.GAP_SMALL)
	_paint_flow.add_theme_constant_override("v_separation", Look.GAP_SMALL)
	_paint_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hold.add_child(_paint_flow)
	hold.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_paint_panel.add_child(hold)
	_paint_card = _card(_paint_panel)
	_paint_card.name = "PaintCard"


## A dark card behind a panel, so text stays readable over the menu's moving lines.
func _card(child: Control) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Look.Th.pad(Look.Th.flat(Color(Look.NIGHT, 0.84), Look.T.RADIUS, Look.FAINT, 1), Look.GAP_SMALL + 4, Look.GAP_SMALL + 4))
	child.size_flags_vertical = Control.SIZE_EXPAND_FILL
	p.add_child(child)
	return p


func _build_upgrades() -> void:
	var scroll := ScrollContainer.new()
	scroll.name = "UpgradeScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.follow_focus = true
	var room := MarginContainer.new()
	room.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		room.add_theme_constant_override(side, Look.T.FOCUS_GAP + Look.T.FOCUS_WIDTH)
	scroll.add_child(room)
	_up_box = VBoxContainer.new()
	_up_box.name = "Upgrades"
	_up_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_up_box.add_theme_constant_override("separation", Look.GAP_SMALL + 4)
	room.add_child(_up_box)
	_up_card = _card(scroll)
	_up_card.name = "UpgradesCard"


## The Upgrades tab: the rating large, then one block per part with what the next stage changes, its price
## and the rating before and after, or "Fully upgraded".
func _fill_upgrades(car: Dictionary) -> void:
	for c in _up_box.get_children():
		_up_box.remove_child(c)
		c.queue_free()
	_up_buttons.clear()
	var id := str(car["id"])
	var owned := bool(car["owned"])
	var now := GarageData.rating(id)
	var full := GarageData.rating_full(id)
	var done := GarageData.fully_upgraded(id)
	var head := HBoxContainer.new()
	head.name = "RatingHead"
	head.add_theme_constant_override("separation", Look.GAP)
	var big := VBoxContainer.new()
	big.add_theme_constant_override("separation", 0)
	big.add_child(Look.text("Rating", "overline", Look.MUTED))
	var big_n := Look.text(str(now), "display")
	big_n.name = "UpgradeRating"
	big.add_child(big_n)
	head.add_child(big)
	var side := VBoxContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.alignment = BoxContainer.ALIGNMENT_END
	if done:
		side.add_child(Look.Style.tag("Fully upgraded", Look.TEAL))
	else:
		side.add_child(Look.text("Fully upgraded: %d" % full, "label_strong", Look.WHITE, true))
	side.add_child(Look.text("Upgrades make a car faster. Tuning only trades one strength for another.", "caption", Look.MUTED, true))
	head.add_child(side)
	_up_box.add_child(head)
	if not owned:
		_up_box.add_child(Look.text("Own this car to upgrade it.", "label", Look.MUTED, true))
	for row: Dictionary in GarageData.upgrade_rows(id):
		_up_box.add_child(_part_block(id, row, owned))
	_up_box.add_child(Look.text("Each part has five stages. Stages 3 to 5 also cost Embers.", "caption", Look.MUTED, true))


func _part_block(id: String, row: Dictionary, owned: bool) -> Control:
	var part := str(row["part"])
	var box := PanelContainer.new()
	box.name = "Part_" + part
	box.add_theme_stylebox_override("panel", Look.Th.pad(Look.Th.flat(Look.PANEL, Look.T.RADIUS, Look.FAINT, 1), Look.GAP_SMALL + 4, Look.GAP_SMALL + 4))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", Look.GAP_SMALL)
	box.add_child(col)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", Look.GAP_SMALL)
	var title := Look.text(str(row["name"]), "title_small")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	top.add_child(Look.text("Stage %d of %d" % [int(row["stage"]), int(row["max"])], "label_strong", Look.MUTED))
	col.add_child(top)
	col.add_child(Look.Style.pips(int(row["stage"]), Look.WHITE))
	col.add_child(Look.text(str(row["effect"]), "label", Look.MUTED, true))
	if bool(row["done"]):
		col.add_child(Look.text("Fully upgraded", "label_strong", Look.TEAL))
		return box
	var gain := Look.text("Rating %d to %d" % [int(row["before"]), int(row["after"])], "label_strong", Look.WHITE)
	gain.name = "Gain"
	col.add_child(gain)
	var price := "%s coins" % GarageData.commas(int(row["coins"]))
	if int(row["embers"]) > 0:
		price += " and %s Embers" % GarageData.commas(int(row["embers"]))
	var b := Look.button("Stage %d: %s" % [int(row["stage"]) + 1, price], Look.TEXT_BODY, bool(row["can"]), "coin")
	b.name = "Buy_" + part
	b.custom_minimum_size.y = Look.T.CONTROL_H
	b.disabled = not (bool(row["can"]) and owned)
	b.accessibility_name = "Upgrade %s to stage %d" % [str(row["name"]), int(row["stage"]) + 1]
	var pid := part
	b.pressed.connect(func() -> void: _on_upgrade(id, pid))
	col.add_child(b)
	_up_buttons[part] = b
	if owned and not bool(row["can"]):
		col.add_child(Look.text(str(row["why"]).capitalize() + ".", "caption", Look.MUTED, true))
	return box


func _on_upgrade(id: String, part: String) -> void:
	var res := GarageData.buy_upgrade(id, part)
	if not bool(res["ok"]):
		Look.sound(app, "error")
		app.call("notice", "Not bought", "%s." % String(res["reason"]).capitalize(), "", Callable(), "error")
		return
	Look.sound(app, "purchase")
	_cars = GarageData.cars()
	_fill_list()
	var car := GarageData.car(id)
	_fill_overlay(car)
	_fill_upgrades(car)
	_refresh_paints()
	if _up_buttons.has(part):
		app.call("focus_later", _up_buttons[part])
	elif _up_buttons.size() > 0:
		app.call("focus_later", _up_buttons.values()[0])


func _build_tabs() -> void:
	_tab_row = HBoxContainer.new()
	_tab_row.name = "Tabs"
	_tab_row.add_theme_constant_override("separation", Look.GAP_SMALL)
	for t: String in TABS:
		var b := Look.button(TAB_NAMES[t], Look.TEXT_BODY)
		b.add_theme_font_size_override("font_size", Look.TEXT_SMALL)
		b.custom_minimum_size = Vector2(0, Look.T.CONTROL_H)
		b.name = "Tab_" + t
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var id: String = t
		b.pressed.connect(func() -> void: _set_tab(id))
		_tab_row.add_child(b)
		_tab_buttons[t] = b
	_right_tabs = HBoxContainer.new()
	_right_tabs.name = "RightTabs"
	_right_tabs.add_theme_constant_override("separation", Look.GAP_SMALL)
	for rt: String in ["details", "upgrades"]:
		var rb := Look.button(TAB_NAMES[rt], Look.TEXT_BODY)
		rb.name = "Right_" + rt
		rb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var rid: String = rt
		rb.pressed.connect(func() -> void: _set_right(rid))
		_right_tabs.add_child(rb)


# --- Layout -----------------------------------------------------------------------

func _detach(n: Node) -> void:
	if n != null and n.get_parent() != null:
		n.get_parent().remove_child(n)


func _arrange(mode: String) -> void:
	if mode == _mode:
		return
	_mode = mode
	_compact = mode != "wide"
	for n: Node in [_stage, _actions, _list_panel, _info_card, _paint_card, _up_card, _tab_row, _right_tabs]:
		_detach(n)
	for c in _frame.get_children():
		_frame.remove_child(c)
		c.queue_free()
	_stage_col = null
	_side_col = null
	var root: BoxContainer
	if mode == "stack":
		root = VBoxContainer.new()
	else:
		root = HBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", Look.GAP if mode != "side" else Look.GAP_SMALL + 4)
	_frame.add_child(root)
	_stage_col = VBoxContainer.new()
	_stage_col.add_theme_constant_override("separation", Look.GAP_SMALL)
	_stage_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage_col.add_child(_stage)
	_stage_col.add_child(_actions)
	if mode == "wide":
		_list_panel.custom_minimum_size.x = 290
		_list_panel.size_flags_horizontal = Control.SIZE_FILL
		_info_card.custom_minimum_size.x = 330
		_info_card.size_flags_horizontal = Control.SIZE_FILL
		_stage_col.add_child(_paint_card)
		_right_col = VBoxContainer.new()
		_right_col.name = "RightColumn"
		_right_col.add_theme_constant_override("separation", Look.GAP_SMALL)
		_right_col.custom_minimum_size.x = 330
		_right_col.size_flags_horizontal = Control.SIZE_FILL
		_up_card.custom_minimum_size.x = 0
		_up_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_up_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_info_card.custom_minimum_size.x = 0
		_info_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_info_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_right_col.add_child(_right_tabs)
		_right_col.add_child(_info_card)
		_right_col.add_child(_up_card)
		root.add_child(_list_panel)
		root.add_child(_stage_col)
		root.add_child(_right_col)
		for n: Control in [_list_panel, _paint_card]:
			n.visible = true
		_set_right(_right)
	else:
		_side_col = VBoxContainer.new()
		_side_col.add_theme_constant_override("separation", Look.GAP_SMALL)
		_side_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_side_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_side_col.add_child(_tab_row)
		for n: Control in [_list_panel, _info_card, _paint_card, _up_card]:
			n.custom_minimum_size.x = 0
			n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			n.size_flags_vertical = Control.SIZE_EXPAND_FILL
			_side_col.add_child(n)
		if mode == "side":
			_stage_col.size_flags_stretch_ratio = 1.5
			_side_col.size_flags_stretch_ratio = 1.0
			_side_col.custom_minimum_size.x = 300
			root.add_child(_stage_col)
			root.add_child(_side_col)
		else:
			_stage_col.size_flags_stretch_ratio = 1.0
			_side_col.size_flags_stretch_ratio = 1.1
			root.add_child(_stage_col)
			root.add_child(_side_col)
		_set_tab(_tab)


## A tab button with narrower sides, so four tabs fit a phone held upright.
func _mark_tight(b: Button, on: bool) -> void:
	Look.mark_tab(b, on)
	for state: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		var sb := b.get_theme_stylebox(state) as StyleBoxFlat
		if sb != null:
			sb = sb.duplicate() as StyleBoxFlat
			sb.content_margin_left = 6.0
			sb.content_margin_right = 6.0
			b.add_theme_stylebox_override(state, sb)


## Wide layout: the right column shows Details or Upgrades.
func _set_right(t: String) -> void:
	_right = t
	if _compact:
		return
	_info_card.visible = t == "details"
	_up_card.visible = t == "upgrades"
	if _right_tabs != null:
		for k: String in ["details", "upgrades"]:
			var b := _right_tabs.get_node_or_null("Right_" + k) as Button
			if b != null:
				Look.mark_tab(b, k == t)


func _set_tab(t: String) -> void:
	_tab = t
	if not _compact:
		return
	_list_panel.visible = t == "cars"
	_info_card.visible = t == "details"
	_paint_card.visible = t == "paint"
	_up_card.visible = t == "upgrades"
	for k: String in _tab_buttons:
		_mark_tight(_tab_buttons[k], k == t)


func relayout(area: Vector2, narrow: bool) -> void:
	super.relayout(area, narrow)
	var side := Look.Style.safe_margin(area.x)
	page.add_theme_constant_override("margin_left", side)
	page.add_theme_constant_override("margin_right", side)
	var mode := "stack" if narrow else ("wide" if area.x >= 1000.0 and area.y >= 520.0 else "side")
	if _frame != null:
		_arrange(mode)
	var small := short or narrow
	if _name_label != null:
		_name_label.theme_type_variation = "TextTitle" if small else "TextHeadline"
		_rating_big.theme_type_variation = "TextHeadline" if small else "TextDisplay"
		_rating_note.visible = false
	if _stage != null:
		_stage.custom_minimum_size = Vector2(200, 130) if small else Vector2(320, 240)
		if mode == "stack":
			_stage.custom_minimum_size.y = clampf(area.y * 0.34, 200.0, 340.0)
			_stage.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	if _actions != null:
		_drive_button.custom_minimum_size.y = Look.T.CONTROL_H
	if _paint_flow != null:
		_refresh_paints()


# --- Showing a car ------------------------------------------------------------------

func _choose(id: String) -> void:
	_show(id, true)
	if _drive_button != null and not _drive_button.disabled:
		app.call("focus_later", _drive_button)


func _show(id: String, animate: bool = true) -> void:
	var car := GarageData.car(id)
	if car.is_empty():
		return
	var changed := id != _shown
	_shown = id
	if changed:
		_pick = ""
		GarageData.request_look(id, str(_stage.get("tier")))
	_stage.call("show_car", id, str(car["level"]), animate and _stage.is_inside_tree())
	_stage.call("set_paint", _worn_colour(id))
	_fill_overlay(car)
	_fill_info(car, changed)
	_fill_upgrades(car)
	_refresh_paints()
	_refresh_actions(car)


func _worn_colour(id: String) -> Color:
	var worn := GarageData.equipped(id)
	return GarageData.colour_of(worn) if not worn.is_empty() and Data.owns("cosmetic", worn) else Color(0, 0, 0, 0)


func _fill_overlay(car: Dictionary) -> void:
	_name_label.text = str(car["name"])
	var rating_now := GarageData.rating(str(car["id"]))
	_rating_big.text = str(rating_now)
	_rating_note.text = "Fully upgraded" if GarageData.fully_upgraded(str(car["id"])) else "Fully upgraded: %d" % GarageData.rating_full(str(car["id"]))
	for c in _badge_row.get_children():
		_badge_row.remove_child(c)
		c.queue_free()
	_badge_row.add_child(Look.Style.level_badge(str(car["level"])))
	_badge_row.add_child(Look.Style.tag(GarageData.type_name(car), Look.WHITE))
	if not bool(car["owned"]):
		_badge_row.add_child(Look.Style.tag("Locked", Look.EMBER))


func _fill_info(car: Dictionary, animate: bool) -> void:
	var id := str(car["id"])
	_state_label.text = GarageData.state_of(car)
	_state_label.add_theme_color_override("font_color", Look.TEAL if bool(car["owned"]) else Look.EMBER)
	_about_label.text = str(car["archetype"])
	var maker := GarageData.maker_of(id)
	_maker_row.visible = not maker.is_empty()
	if not maker.is_empty():
		_maker_label.text = str(maker["name"])
		_set_emblem(maker)
	_lock_card.visible = not bool(car["owned"])
	_lock_label.text = GarageData.lock_text(car)
	var rows := GarageData.stat_rows(car)
	if _bar_tween != null and _bar_tween.is_valid():
		_bar_tween.kill()
	_bar_tween = create_tween().set_parallel(true) if animate and is_inside_tree() else null
	for r: Dictionary in rows:
		var key: String = r["key"]
		var bar: Control = _bars[key]["bar"]
		(_bars[key]["value"] as Label).text = str(r["text"])
		bar.set("band_lo", float(r["lo"]))
		bar.set("band_hi", float(r["hi"]))
		bar.set("colour", Look.T.level_colour(str(car["level"])) if str(car["level"]) != "odyssey" else Look.WHITE)
		if _bar_tween != null:
			_bar_tween.tween_method(func(v: float) -> void:
				bar.set("value", v)
				bar.queue_redraw(), float(bar.get("value")), float(r["ratio"]), 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		else:
			bar.set("value", float(r["ratio"]))
			bar.queue_redraw()
		_bar_values[key] = float(r["ratio"])
	_mass_label.text = "Weight %s kg" % GarageData.commas(int(car.get("stats", {}).get("mass_kg", 0)))
	var skills := GarageData.skill_names(car)
	_skills_label.text = ("Skills: " + ", ".join(skills)) if not skills.is_empty() else "No skills at this level."


func _set_emblem(maker: Dictionary) -> void:
	var atlas_path := str(maker.get("atlas", ""))
	if not ResourceLoader.exists(EMBLEM_SHADER) or not ResourceLoader.exists(atlas_path):
		_maker_mark.visible = false
		return
	var tex := load(atlas_path) as Texture2D
	if tex == null:
		_maker_mark.visible = false
		return
	_maker_mark.visible = true
	var mat := ShaderMaterial.new()
	mat.shader = load(EMBLEM_SHADER) as Shader
	mat.set_shader_parameter("atlas", tex)
	mat.set_shader_parameter("uv_rect", maker["uv"])
	_maker_mark.material = mat
	_maker_mark.color = Look.WHITE


func _refresh_actions(car: Dictionary) -> void:
	var owned: bool = car["owned"]
	var driving := Data.selected_car() == str(car["id"]) and owned
	if driving:
		_drive_button.text = "Driving"
		_drive_button.icon = Look.Style.Icons.texture("check", 96)
		_drive_button.disabled = true
	elif owned:
		_drive_button.text = "Drive this car"
		_drive_button.icon = Look.Style.Icons.texture("play", 96)
		_drive_button.disabled = false
	elif str(car["route"]) == "bought":
		_drive_button.text = "Open the shop"
		_drive_button.icon = Look.Style.Icons.texture("shop", 96)
		_drive_button.disabled = false
	else:
		_drive_button.text = "Locked"
		_drive_button.icon = Look.Style.Icons.texture("lock", 96)
		_drive_button.disabled = true
	subtitle_label.text = "Driving %s" % Data.selected_car().capitalize()
	subtitle_label.visible = true


func _on_drive() -> void:
	var car := GarageData.car(_shown)
	if car.is_empty():
		return
	if bool(car["owned"]):
		if GarageData.drive(_shown):
			Look.sound(app, "select")
			_cars = GarageData.cars()
			_fill_list()
			_show(_shown, false)
			app.call("focus_later", _drive_button if not _drive_button.disabled else back_button)
	elif str(car["route"]) == "bought":
		app.call("open", "shop")


func _on_lights(on: bool) -> void:
	_stage.call("set_lights", on)
	Look.mark_tab(_lights_button, on)


func _on_spin() -> void:
	var on: bool = not bool(_stage.get("spin_on"))
	_stage.call("set_spin", on)
	_spin_button.icon = Look.Style.Icons.texture("pause" if on else "play", 96)
	_spin_button.tooltip_text = "Stop the turn" if on else "Turn the car"


# --- Paint ----------------------------------------------------------------------------

func _refresh_paints() -> void:
	if _paint_flow == null or _shown.is_empty():
		return
	for c in _paint_flow.get_children():
		_paint_flow.remove_child(c)
		c.queue_free()
	var worn := GarageData.equipped(_shown)
	var car := GarageData.car(_shown)
	var sel := _pick if not _pick.is_empty() else worn
	var picked: Dictionary = {}
	for p: Dictionary in GarageData.paints(_shown):
		var b := _swatch(p, str(p["id"]) == sel)
		_paint_flow.add_child(b)
		if str(p["id"]) == sel:
			picked = p
	var w := Data.wallet()
	_wallet_label.text = ("%s coins" % GarageData.commas(int(w["coins"]))) if bool(w["live"]) else ""
	_wallet_label.visible = not _wallet_label.text.is_empty()
	_buy_button.visible = false
	if picked.is_empty():
		_paint_caption.text = "Paint"
		return
	var cname := str(picked["name"])
	if bool(picked["owned"]):
		_paint_caption.text = ("%s%s" % [cname, " (worn)" if str(picked["id"]) == worn else ""]) if bool(car.get("owned", false)) else "%s. Own the car to wear it." % cname
	else:
		var price := int(picked["coins"])
		var why := Data.why_not("cosmetic", str(picked["id"]))
		_paint_caption.text = cname
		_buy_button.visible = true
		_buy_button.text = "Buy for %s" % GarageData.commas(price)
		_buy_button.disabled = not why.is_empty()
		if why == "not enough coins":
			_paint_caption.text += ", %s more coins" % GarageData.commas(price - int(w["coins"]))


func _swatch(p: Dictionary, selected: bool) -> Button:
	var colour: Color = p["colour"]
	var b := Button.new()
	b.name = "Paint_" + (str(p["id"]) if not str(p["id"]).is_empty() else "stock")
	b.theme = Look.theme()
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size = Vector2(56 if bool(p["owned"]) else 72, 56)
	b.tooltip_text = "%s%s" % [p["name"], "" if bool(p["owned"]) else ", %s coins" % GarageData.commas(int(p["coins"]))]
	b.accessibility_name = str(p["name"])
	var ring := Look.WHITE if selected else Look.T.LINE_STRONG
	var width := 3 if selected else 1
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var c := colour if state != "hover" else colour.lightened(0.12)
		b.add_theme_stylebox_override(state, Look.Th.flat(c, Look.T.RADIUS, ring, width))
	if not bool(p["owned"]):
		b.text = GarageData.commas(int(p["coins"]))
		var dark := Look.T.luminance(colour) > 0.35
		var ink := Look.NIGHT if dark else Look.WHITE
		for k: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			b.add_theme_color_override(k, ink)
	elif selected:
		b.icon = Look.Style.Icons.texture("check", 96)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.add_theme_constant_override("icon_max_width", Look.T.ICON)
		var dark2 := Look.T.luminance(colour) > 0.35
		for k2: String in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
			b.add_theme_color_override(k2, Look.NIGHT if dark2 else Look.WHITE)
	var id := str(p["id"])
	b.pressed.connect(func() -> void: _pick_paint(id))
	Look.Style.Motion.add_press_feedback(b)
	return b


func _pick_paint(id: String) -> void:
	var owned_car := bool(GarageData.car(_shown).get("owned", false))
	var is_owned := id.is_empty() or Data.owns("cosmetic", id)
	if is_owned and owned_car:
		GarageData.equip(_shown, id)
		_pick = ""
		Look.sound(app, "select")
	else:
		_pick = id
	_stage.call("set_paint", GarageData.colour_of(id) if not id.is_empty() else Color(0, 0, 0, 0))
	_refresh_paints()
	var focus_name := "Paint_" + (id if not id.is_empty() else "stock")
	if _paint_flow.has_node(focus_name):
		app.call("focus_later", _paint_flow.get_node(focus_name))


func _on_buy() -> void:
	if _pick.is_empty():
		return
	var res := GarageData.buy_paint(_pick)
	if not bool(res["ok"]):
		Look.sound(app, "error")
		app.call("notice", "Not bought", "%s." % String(res["reason"]).capitalize(), "", Callable(), "error")
		return
	Look.sound(app, "purchase")
	var id := _pick
	_pick = ""
	if bool(GarageData.car(_shown).get("owned", false)):
		GarageData.equip(_shown, id)
	_stage.call("set_paint", GarageData.colour_of(id))
	_refresh_paints()
	var focus_name := "Paint_" + id
	if _paint_flow.has_node(focus_name):
		app.call("focus_later", _paint_flow.get_node(focus_name))
