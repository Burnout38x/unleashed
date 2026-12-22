extends "res://games/unleashed/ui/menus/screen.gd"
## The home screen: your car large in 3D behind everything, lit in its level colour (ui/home/), one clear
## action (Continue: the next story mission or career event with its rating verdict), and the rest grouped:
##   left   Continue, then Race (Career, Story, Quick race, Versus, Time attack)
##   right  the Odyssey banner (only near and during a window), the Daily Run card, Garage and Shop,
##          and Settings and Free drive kept small
##   top    Back, the title, coins and Embers
## Tapping the car opens the garage. Every entry is one tap, 48 dp or more, and the gamepad or keyboard
## moves through them in reading order. Entries arrive in a quick stagger and the car turns towards the
## entry in focus; both stay still with "Reduce motion". On a narrow screen the groups stack in one scroll.

const Data := preload("res://games/unleashed/ui/menus/game_data.gd")
const OdysseyBanner := preload("res://games/unleashed/ui/odyssey/odyssey_banner.gd")
const HomeData := preload("res://games/unleashed/ui/home/home_data.gd")
const HomeStage := preload("res://games/unleashed/ui/home/home_stage.gd")
const Rating := preload("res://games/unleashed/rating/rating.gd")
const ScreenHost := preload("res://games/unleashed/ui/versus/screen_host.gd")

## id, title, icon, what it does (the tooltip)
const ENTRIES := {
	"career": ["Career", "career", "Five districts, six events each. Win stars to open the next district."],
	"story": ["Story", "story", "The Ten Seats, five chapters. Take the seats one holder at a time."],
	"quick_race": ["Quick race", "play", "Pick the mode, the difficulty, the track and the laps, then race."],
	"versus": ["Versus", "versus", "Computer drivers and split screen. Online is marked as coming soon."],
	"time_attack": ["Time attack", "timer", "Solo laps against the clock. Chase the bronze, silver and gold medals."],
	"garage": ["Garage", "garage", "Your cars: turn them, paint them, upgrade them and pick the one you drive."],
	"shop": ["Shop", "shop", "Cars, licences and looks."],
	"settings": ["Settings", "settings", "Graphics, sound, controls."],
	"test_drive": ["Free drive", "wheel", "Roam the practice circuit, no rules."],
}

var _tiles := {}
var _stage: Control
var _car_button: Button
var _row: HBoxContainer
var _left: VBoxContainer
var _right: VBoxContainer
var _centre: Control
var _scroll_list: VBoxContainer
var _built_narrow := false
var _continue: Button
var _continue_title: Label
var _continue_line: Label
var _continue_rating: Label
var _continue_words: Label
var _continue_step := {}
var _daily: Button
var _daily_title: Label
var _daily_line: Label
var _wallet: Control
var _car_name: Label
var _car_rating: Label
var _car_tags: HBoxContainer
var _info_car := {}
var _odyssey: Button
var _reduced := false
var _nudge := 1


func build() -> void:
	_reduced = bool(Look.Settings.get_value("cam_reduce_motion"))
	var b := make_page("Unleashed", "")
	# The car fills the screen behind the page.
	_stage = HomeStage.new()
	add_child(_stage)
	move_child(_stage, 0)
	_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for c: Control in [page, column, b]:
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wallet = WalletChip.new()
	header.add_child(_wallet)
	_row = HBoxContainer.new()
	_row.name = "Home"
	_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.add_theme_constant_override("separation", Look.GAP)
	b.add_child(_row)
	_left = _column("Left")
	_right = _column("Right")
	_centre = Control.new()
	_centre.name = "Centre"
	_centre.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.add_child(_left)
	_row.add_child(_centre)
	_row.add_child(_right)
	_build_centre()
	_build_left()
	_build_right()
	refresh()
	_wire_focus()
	_stagger()


## Reading order for the arrows, the stick and Tab: Continue, then the Race entries (Career, Story, Quick race,
## Versus, Time attack), the car, then the Daily Run, Garage and Shop, Settings and Free drive.
func _wire_focus() -> void:
	var t := _tiles
	var edges := {
		"continue": {"bottom": "career", "right": "car", "top": "back"},
		"career": {"top": "continue", "bottom": "quick_race", "right": "story"},
		"story": {"top": "continue", "bottom": "versus", "left": "career", "right": "car"},
		"quick_race": {"top": "career", "bottom": "time_attack", "right": "versus"},
		"versus": {"top": "story", "bottom": "time_attack", "left": "quick_race", "right": "car"},
		"time_attack": {"top": "quick_race", "right": "car"},
		"daily": {"left": "car", "bottom": "garage"},
		"garage": {"top": "daily", "bottom": "settings", "right": "shop", "left": "car"},
		"shop": {"top": "daily", "bottom": "test_drive", "left": "garage"},
		"settings": {"top": "garage", "right": "test_drive", "left": "car"},
		"test_drive": {"top": "shop", "left": "settings"},
	}
	var sides := {"top": SIDE_TOP, "bottom": SIDE_BOTTOM, "left": SIDE_LEFT, "right": SIDE_RIGHT}
	var nodes: Dictionary = t.duplicate()
	nodes["car"] = _car_button
	nodes["back"] = back_button
	for id: String in edges:
		var from: Control = nodes[id]
		for side: String in edges[id]:
			var to: Control = nodes[edges[id][side]]
			if to.is_visible_in_tree() or not is_inside_tree():
				match sides[side]:
					SIDE_TOP: from.focus_neighbor_top = from.get_path_to(to)
					SIDE_BOTTOM: from.focus_neighbor_bottom = from.get_path_to(to)
					SIDE_LEFT: from.focus_neighbor_left = from.get_path_to(to)
					SIDE_RIGHT: from.focus_neighbor_right = from.get_path_to(to)
	# The car: left is the Race group, right the Daily Run, up is Back.
	_car_button.focus_neighbor_left = _car_button.get_path_to(_tiles["story"])
	_car_button.focus_neighbor_right = _car_button.get_path_to(_tiles["daily"])
	_car_button.focus_neighbor_top = _car_button.get_path_to(back_button)
	_car_button.focus_neighbor_bottom = _car_button.get_path_to(_tiles["time_attack"])


func _column(n: String) -> VBoxContainer:
	var c := VBoxContainer.new()
	c.name = n
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c.alignment = BoxContainer.ALIGNMENT_CENTER
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_theme_constant_override("separation", Look.GAP_SMALL)
	return c


func first_focus() -> Control:
	return _continue if _continue != null else _tiles["quick_race"]


## Back from another screen: the car, the rating, Continue, the daily card and the wallet may all have changed.
func refresh() -> void:
	if _stage == null:
		return
	_wallet.call("refresh")
	if _odyssey != null:
		_odyssey.refresh()
	var car := HomeData.car()
	if car["id"] != _info_car.get("id", "") or car["paint"] != _info_car.get("paint", null):
		_stage.call("show_car", car["id"], car["level"], car["paint"], _reduced)
	elif not _reduced:
		_stage.call("reframe")
	_info_car = car
	_car_name.text = str(car["name"])
	_car_rating.text = str(car["rating"])
	for ch in _car_tags.get_children():
		_car_tags.remove_child(ch)
		ch.queue_free()
	_car_tags.add_child(Look.Style.level_badge(str(car["level"])))
	_car_tags.add_child(Look.Style.tag(str(car["paint_name"]), Look.WHITE))
	_car_button.accessibility_name = "%s, rating %d. Open the garage" % [car["name"], int(car["rating"])]
	_fill_continue()
	_fill_daily()


# --- Parts ------------------------------------------------------------------------------

func _build_centre() -> void:
	# One big button over the car: tap it to open the garage.
	_car_button = Button.new()
	_car_button.name = "Car"
	_car_button.flat = true
	_car_button.focus_mode = Control.FOCUS_ALL
	_car_button.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_car_button.tooltip_text = "Open the garage"
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		_car_button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	_car_button.add_theme_stylebox_override("focus", Look.Th.flat(Color(0, 0, 0, 0), Look.T.RADIUS, Look.T.WHITE, Look.T.FOCUS_WIDTH))
	_car_button.pressed.connect(func() -> void: _choose("garage"))
	_car_button.focus_entered.connect(func() -> void: _stage.call("nudge", -1))
	_centre.add_child(_car_button)
	# Its name, level and rating, low in the middle.
	var info := HBoxContainer.new()
	info.name = "CarInfo"
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_theme_constant_override("separation", Look.GAP)
	info.anchor_left = 0.0
	info.anchor_right = 1.0
	info.anchor_top = 1.0
	info.anchor_bottom = 1.0
	info.offset_top = -72
	info.offset_bottom = 0
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	var words := VBoxContainer.new()
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.add_theme_constant_override("separation", 2)
	_car_name = Look.text("", "headline")
	_car_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.add_child(_car_name)
	_car_tags = HBoxContainer.new()
	_car_tags.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_car_tags.add_theme_constant_override("separation", Look.GAP_SMALL)
	words.add_child(_car_tags)
	info.add_child(words)
	var rate := VBoxContainer.new()
	rate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rate.add_theme_constant_override("separation", 0)
	var cap := Look.text("Rating", "overline", Look.MUTED)
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rate.add_child(cap)
	_car_rating = Look.text("", "display")
	_car_rating.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rate.add_child(_car_rating)
	info.add_child(rate)
	_centre.add_child(info)


func _build_left() -> void:
	_continue = _card_button("Continue", 72)
	_continue.name = "Tile_continue"
	_tiles["continue"] = _continue
	var content := HBoxContainer.new()
	content.add_theme_constant_override("separation", Look.GAP)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var slit := ColorRect.new()
	slit.color = Look.EMBER
	slit.custom_minimum_size = Vector2(4, 0)
	slit.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(slit)
	var words := VBoxContainer.new()
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.add_theme_constant_override("separation", 0)
	var cap := Look.text("Continue", "overline", Look.EMBER)
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.add_child(cap)
	_continue_title = Look.text("", "title_small")
	_continue_title.clip_text = true
	_continue_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_continue_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.add_child(_continue_title)
	_continue_line = Look.text("", "caption", Look.MUTED)
	_continue_line.clip_text = true
	_continue_line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_continue_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.add_child(_continue_line)
	content.add_child(words)
	var verdict := VBoxContainer.new()
	verdict.alignment = BoxContainer.ALIGNMENT_CENTER
	verdict.mouse_filter = Control.MOUSE_FILTER_IGNORE
	verdict.add_theme_constant_override("separation", 0)
	_continue_rating = Look.text("", "body_strong")
	_continue_rating.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_continue_rating.mouse_filter = Control.MOUSE_FILTER_IGNORE
	verdict.add_child(_continue_rating)
	_continue_words = Look.text("", "caption", Look.MUTED)
	_continue_words.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_continue_words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	verdict.add_child(_continue_words)
	content.add_child(verdict)
	(_continue as Widgets.ContentButton).set_content(content)
	_continue.pressed.connect(_on_continue)
	_continue.focus_entered.connect(func() -> void: _react(0))
	_left.add_child(_continue)
	_left.add_child(_group_label("Race"))
	_left.add_child(_pair("career", "story"))
	_left.add_child(_pair("quick_race", "versus"))
	_left.add_child(_pair("time_attack", ""))


func _build_right() -> void:
	_odyssey = OdysseyBanner.new()
	_odyssey.app = app
	_right.add_child(_odyssey)
	_daily = _card_button("Daily Run", 64)
	_daily.name = "Tile_daily"
	_tiles["daily"] = _daily
	var dc := HBoxContainer.new()
	dc.add_theme_constant_override("separation", Look.GAP)
	dc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ic := Look.icon("calendar", Look.T.ICON, Look.WHITE)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dc.add_child(ic)
	var words := VBoxContainer.new()
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.add_theme_constant_override("separation", 0)
	_daily_title = Look.text("Daily Run", "title_small")
	_daily_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.add_child(_daily_title)
	_daily_line = Look.text("", "caption", Look.MUTED)
	_daily_line.clip_text = true
	_daily_line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_daily_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.add_child(_daily_line)
	dc.add_child(words)
	(_daily as Widgets.ContentButton).set_content(dc)
	_daily.tooltip_text = "One race a day in a loaner car of the day. The same for everyone, it pays once a day."
	_daily.pressed.connect(func() -> void: _open_daily())
	_daily.focus_entered.connect(func() -> void: _react(1))
	_right.add_child(_daily)
	_right.add_child(_group_label("Your cars"))
	_right.add_child(_pair("garage", "shop", 56))
	_right.add_child(_pair("settings", "test_drive", 48))


## A big tappable card: a button that holds its own content, with the press feedback.
func _card_button(title: String, height: int) -> Button:
	var b := Widgets.ContentButton.new()
	b.theme = Look.theme()
	b.theme_type_variation = "CardButton"
	b.focus_mode = Control.FOCUS_ALL
	b.padding = Vector4(Look.GAP, Look.GAP_SMALL, Look.GAP, Look.GAP_SMALL)
	b.custom_minimum_size = Vector2(0, height)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.set_meta("style_row_title", title)
	Look.Style.Motion.add_press_feedback(b)
	return b


func _group_label(text: String) -> Label:
	var l := Look.text(text, "overline", Look.MUTED)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Two entries side by side (the second may be "": the first then takes the whole row).
func _pair(a: String, b: String, height: int = 48) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Look.GAP_SMALL)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_entry(a, height))
	if b != "":
		row.add_child(_entry(b, height))
	return row


func _entry(id: String, height: int) -> Button:
	var e: Array = ENTRIES[id]
	var t := _card_button(str(e[0]), height)
	t.name = "Tile_" + id
	t.theme_type_variation = "ListRow"
	t.padding = Vector4(Look.GAP_SMALL + 4, 4, Look.GAP_SMALL, 4)
	t.tooltip_text = str(e[2])
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Look.GAP_SMALL + 2)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ic := Look.icon(str(e[1]), Look.T.ICON, Look.WHITE)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ic)
	var l := Look.text(str(e[0]), "label_strong")
	l.name = "Title"
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(l)
	t.set_content(row)
	t.accessibility_name = str(e[0])
	_tiles[id] = t
	t.pressed.connect(func() -> void: _choose(id))
	var side := 1 if id in ["story", "versus", "shop", "test_drive"] else -1
	t.focus_entered.connect(func() -> void: _react(side))
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return t


# --- Filling and actions ----------------------------------------------------------------

func _fill_continue() -> void:
	_continue_step = HomeData.next_step()
	_continue_title.text = str(_continue_step["title"])
	_continue_line.text = str(_continue_step["line"])
	var has := int(_continue_step["race_rating"]) > 0
	_continue_rating.visible = has
	_continue_words.visible = has
	if has:
		var colour: Color = _continue_step["colour"]
		_continue_rating.text = {"green": "Ready", "amber": "Harder", "red": "Much harder"}.get(str(_continue_step["tone"]), str(_continue_step["words"]))
		_continue_rating.add_theme_color_override("font_color", colour)
		_continue_words.text = "Car %d · Race %d" % [int(_continue_step["car_rating"]), int(_continue_step["race_rating"])]
	_continue.tooltip_text = "%s. %s" % [_continue_title.text, ("Your car %d, the race %d: %s" % [int(_continue_step["car_rating"]), int(_continue_step["race_rating"]), _continue_step["words"]]) if has else _continue_line.text]
	_continue.accessibility_name = "Continue. " + _continue.tooltip_text


func _fill_daily() -> void:
	var card := HomeData.daily()
	_daily.visible = not card.is_empty()
	if card.is_empty():
		return
	_daily_line.text = ("Done today. Back in %s" % str(card["resets"])) if bool(card["done"]) else "Today: %s, %d laps" % [str(card["car_name"]), int(card["laps"])]


func _on_continue() -> void:
	_react(0)
	var kind := str(_continue_step.get("kind", "career"))
	if kind == "story" and not str(_continue_step.get("id", "")).is_empty():
		app.call("open", "story", {"page": "brief", "mission": str(_continue_step["id"])})
	else:
		app.call("open", "career")


func _open_daily() -> void:
	_react(1)
	ScreenHost.open(app, "daily")


func _choose(id: String) -> void:
	_react(1, true)
	if id == "test_drive":
		app.call("request", "test_drive")
	else:
		app.call("open", id)


## The car answers the entry in focus (turns a little) and a chosen entry (pushes in, light sweeps).
func _react(dir: int, chosen: bool = false) -> void:
	if _stage == null:
		return
	if chosen:
		_stage.call("pick")
	elif dir != 0:
		_stage.call("nudge", dir)


## Entries arrive in a quick staggered fade; nothing moves with "Reduce motion".
func _stagger() -> void:
	if _reduced or not is_inside_tree():
		return
	var order: Array = []
	for id: String in ["continue", "career", "story", "quick_race", "versus", "time_attack", "daily", "garage", "shop", "settings", "test_drive"]:
		if _tiles.has(id):
			order.append((_tiles[id] as Control).get_parent() if id not in ["continue", "daily"] else _tiles[id])
	Look.Style.Motion.stagger(order)


# --- Layout -----------------------------------------------------------------------------

func relayout(area: Vector2, narrow: bool) -> void:
	super.relayout(area, narrow)
	if _row == null:
		return
	var side_w := clampf(area.x * 0.27, 262.0, 340.0)
	var gap_w := area.x - 2.0 * float(Look.Style.safe_margin(area.x)) - 2.0 * side_w - 2.0 * Look.GAP
	_stage.call("frame", 1.0 if narrow else gap_w / area.x)
	_left.custom_minimum_size.x = side_w
	_right.custom_minimum_size.x = side_w
	_left.size_flags_horizontal = Control.SIZE_FILL
	_right.size_flags_horizontal = Control.SIZE_FILL
	if narrow != _built_narrow:
		_arrange(narrow)
	_continue.custom_minimum_size.y = 64 if short else 80
	_daily.custom_minimum_size.y = 56 if short else 64
	_car_name.theme_type_variation = "TextTitle" if short or narrow else "TextHeadline"
	_car_rating.theme_type_variation = "TextHeadline" if short or narrow else "TextDisplay"
	if _odyssey != null:
		_odyssey.set_dense(short)
	var info := _centre.get_node("CarInfo") as Control
	info.offset_top = -56 if short else -72


## Wide: left column, car, right column. Narrow: the two columns stack in one scroll over the car.
func _arrange(narrow: bool) -> void:
	_built_narrow = narrow
	if narrow:
		if _scroll_list == null:
			var scroll := ScrollContainer.new()
			scroll.name = "NarrowScroll"
			scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
			scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
			scroll.follow_focus = true
			var room := MarginContainer.new()
			room.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			for s: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
				room.add_theme_constant_override(s, Look.T.FOCUS_GAP + Look.T.FOCUS_WIDTH)
			scroll.add_child(room)
			_scroll_list = VBoxContainer.new()
			_scroll_list.add_theme_constant_override("separation", Look.GAP)
			_scroll_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			room.add_child(_scroll_list)
			_row.get_parent().add_child(scroll)
		for c: Control in [_left, _right]:
			_row.remove_child(c)
			_scroll_list.add_child(c)
			c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			c.custom_minimum_size.x = 0
			c.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		_row.visible = false
		_scroll_list.get_parent().get_parent().visible = true
	else:
		if _scroll_list != null:
			for c: Control in [_left, _right]:
				_scroll_list.remove_child(c)
				c.size_flags_vertical = Control.SIZE_EXPAND_FILL
			_row.add_child(_left)
			_row.move_child(_left, 0)
			_row.add_child(_right)
			_scroll_list.get_parent().get_parent().visible = false
		_row.visible = true
