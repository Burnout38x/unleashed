extends "res://games/unleashed/ui/menus/screen.gd"
## The Odyssey screen (slice S19, design section 6A): the next Odyssey Window as an
## event. The Odyssey car turns on the garage's showroom stage (garage/garage_stage.gd)
## with a countdown under it; beside it sit the five trials with their progress and pay,
## and one big button for the next trial. Its states, from calendar/odyssey_view.gd:
##   open          a window is open: trials can be driven, the clock counts to the close
##   encore        days 26 and 27, for a car with 3 trials done
##   waiting       between windows: the clock counts to the opening, progress is kept
##   earned        the car is in the garage
##   encore_short  an Encore is on but this car has fewer than 3 trials
## Not yet cleared District 3 shows everything and starts nothing.
##
## Landscape only. Two sizes of the same layout: wide (a desktop window) and short (a
## phone held sideways, under 480 dp tall). Tap targets are 48 dp or more, every control
## takes the focus (stick, arrow keys, Tab), Q and E or the shoulder buttons switch car,
## and "Reduce motion" turns off the turn, the reveal and the fades.
##
## Starting a trial goes through start_trial(car, trial_id) only. It asks the menu app to
## request "odyssey_trial" with the race config from View.race_config (see WIRING.md).
## Arguments (args): {car: id to show first, just_earned: id, scenario: {...} for tests
## and captures, see odyssey_data.gd}.

signal trial_requested(config: Dictionary)

const T := preload("res://games/unleashed/style/tokens.gd")
const Cal := preload("res://games/unleashed/calendar/calendar.gd")
const View := preload("res://games/unleashed/calendar/odyssey_view.gd")
const Inputs := preload("res://games/unleashed/ui/odyssey/odyssey_data.gd")
const GarageData := preload("res://games/unleashed/garage/garage_data.gd")
const Stage := preload("res://games/unleashed/garage/garage_stage.gd")
const Data := preload("res://games/unleashed/ui/menus/game_data.gd")

## Colour of each state's headline.
const STATE_COLOUR := {"open": T.TEAL, "encore": T.EMBER, "earned": T.TEAL, "waiting": T.WHITE, "encore_short": T.WHITE}
## What the line under the headline says about the time.
const WHEN_PREFIX := {"open": "Closes", "encore": "Ends", "waiting": "Opens", "encore_short": "Opens", "earned": "Next window opens"}
const UNITS := ["days", "hours", "min", "sec"]


## Five (or seven) bars, some filled: trials done, or days of the window gone.
class Segments extends Control:
	var count := 5
	var filled := 0
	var colour := T.EMBER

	func _init() -> void:
		custom_minimum_size = Vector2(0, 10)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_progress(n_filled: int, n_count: int, c: Color) -> void:
		filled = n_filled
		count = n_count
		colour = c
		queue_redraw()

	func _draw() -> void:
		if count <= 0:
			return
		var gap := 4.0
		var w := (size.x - gap * (count - 1)) / count
		if w < 1.0 or size.y < 1.0:
			return
		for i in count:
			var sb := StyleBoxFlat.new()
			sb.bg_color = colour if i < filled else T.SURFACE_3
			sb.set_corner_radius_all(3)
			sb.draw(get_canvas_item(), Rect2(i * (w + gap), 0.0, w, size.y))


## The round number on a trial: ember when it is the next one, teal and ticked when done.
class Badge extends Control:
	var number := 1
	var state := "closed"
	var _label: Label
	var _tick: Control

	func _init(n: int, s: String) -> void:
		number = n
		state = s
		custom_minimum_size = Vector2(40, 40)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_meta("style_badge", true)

	func _ready() -> void:
		if state == "done":
			var centre := CenterContainer.new()
			centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_tick = Look.icon("check", T.ICON, T.NEAR_BLACK)
			centre.add_child(_tick)
			add_child(centre)
		else:
			_label = Look.text(str(number), "title_small", T.NEAR_BLACK if state == "next" else T.WHITE)
			_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(_label)

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5
		if r < 2.0:
			return
		match state:
			"done":
				draw_circle(c, r, T.TEAL)
			"next":
				draw_circle(c, r, T.EMBER)
			_:
				draw_circle(c, r, T.SURFACE_3)
				draw_arc(c, r - 0.5, 0.0, TAU, 40, T.LINE_STRONG, 1.0, true)


var _in: Dictionary = {}
var _view: Dictionary = {}
var _car := ""
var _reduced := false
var _frame: HBoxContainer
var _stage: Control
var _name_label: Label
var _over_label: Label
var _badges: HFlowContainer
var _cover: Control
var _cover_date: Label
var _clock_card: PanelContainer
var _clock_label: Label
var _unit_numbers: Array[Label] = []
var _unit_names: Array[Label] = []
var _day_bars: Segments
var _seal: PanelContainer
var _seal_head: Label
var _seal_line: Label
var _side_scroll: ScrollContainer
var _side: VBoxContainer
var _chips: HBoxContainer
var _chip_buttons := {}
var _status: PanelContainer
var _status_head: Label
var _status_top: HBoxContainer
var _status_card_col: VBoxContainer
var _list_col: VBoxContainer
var _buttons: BoxContainer
var _hint_lock := false
var _built_short := false
var _status_line: Label
var _status_bars: Segments
var _status_when: Label
var _trials: VBoxContainer
var _footer: VBoxContainer
var _hint: Label
var _primary: Button
var _secondary: Button
var _primary_action := ""
var _first: Control
var _shown_stage_car := ""
var _tick_clock := 0.0
var _last_second := -1
var _last_reload := -1


func build() -> void:
	_reduced = _reduce_motion()
	_in = Inputs.gather(args.get("scenario", {}))
	var b := make_page("Odyssey", "")
	_frame = HBoxContainer.new()
	_frame.name = "Frame"
	_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_frame.add_theme_constant_override("separation", Look.GAP)
	b.add_child(_frame)
	if not bool(_in.ok):
		b.add_child(coming_note("The Odyssey calendar could not be read, so there is nothing to show yet."))
		return
	_build_stage()
	_build_side()
	set_process(true)
	_reload(str(args.get("car", "")))
	if str(args.get("just_earned", "")) != "":
		Look.sound(app, "reward")


## The car to show first when the screen opens.
func first_focus() -> Control:
	if _primary != null and _primary.is_visible_in_tree() and not _primary.disabled:
		return _primary
	if _first != null and is_instance_valid(_first):
		return _first
	return back_button


func has_tabs() -> bool:
	return (_view.get("cars", []) as Array).size() > 1


func on_tab(dir: int) -> void:
	var cars: Array = _view.get("cars", [])
	if cars.size() < 2:
		return
	var i := 0
	for k in cars.size():
		if cars[k].id == _car:
			i = k
	_choose(str(cars[posmod(i + dir, cars.size())].id))


## Back from the garage or a race: the car may be earned, the window may have moved on.
func refresh() -> void:
	if _stage != null:
		_reload(_car)


# --- The one door a trial starts through -------------------------------------------------

## Starts one of the car's trials. Returns false when it cannot start (window closed, trial
## done or unknown, District 3 not cleared). Otherwise it emits trial_requested(config) and
## asks the menu app to request "odyssey_trial" with the same config; the lead connects that
## to the race.
func start_trial(car_id: String, trial_id: String) -> bool:
	var cv := _car_view(car_id)
	if cv.is_empty() or not bool(cv.can_start):
		Look.sound(app, "error")
		return false
	var open_trial := false
	for t: Dictionary in cv.trials:
		if t.id == trial_id and not bool(t.done):
			open_trial = true
	if not open_trial:
		Look.sound(app, "error")
		return false
	var config := View.race_config(_in.cfg, _in.st, car_id, trial_id, _in.state)
	if config.is_empty():
		return false
	Look.sound(app, "select")
	trial_requested.emit(config)
	if app != null:
		app.call("request", "odyssey_trial", config)
	return true


# --- Parts --------------------------------------------------------------------------------

func _build_stage() -> void:
	_stage = Stage.new()
	_stage.name = "Stage"
	_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage.size_flags_stretch_ratio = 1.3
	_stage.custom_minimum_size = Vector2(240, 150)
	_frame.add_child(_stage)
	# Under cover: a dark sheet over the car until its window opens.
	_cover = Control.new()
	_cover.name = "Cover"
	_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var sheet := ColorRect.new()
	sheet.color = Color(Look.NIGHT, 0.86)
	sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sheet.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cover.add_child(sheet)
	var cc := CenterContainer.new()
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cover.add_child(cc)
	var cv_col := VBoxContainer.new()
	cv_col.alignment = BoxContainer.ALIGNMENT_CENTER
	cv_col.add_theme_constant_override("separation", Look.GAP_SMALL)
	cc.add_child(cv_col)
	var lock_ic := Look.icon("lock", Look.T.ICON, Look.EMBER)
	lock_ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	cv_col.add_child(lock_ic)
	var under := Look.text("Under cover", "overline", Look.EMBER)
	under.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cv_col.add_child(under)
	_cover_date = Look.text("", "headline")
	_cover_date.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cv_col.add_child(_cover_date)
	_stage.add_child(_cover)
	# Top left: which window, the car's name, its marks.
	var top := VBoxContainer.new()
	top.name = "Title"
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_theme_constant_override("separation", 4)
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	top.offset_left = Look.GAP
	top.offset_top = Look.GAP_SMALL + 4
	_stage.add_child(top)
	_over_label = Look.text("", "overline", Look.EMBER)
	_over_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(_over_label)
	_name_label = Look.text("", "display")
	_name_label.name = "CarName"
	_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(_name_label)
	_badges = HFlowContainer.new()
	_badges.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badges.add_theme_constant_override("h_separation", Look.GAP_SMALL)
	_badges.add_theme_constant_override("v_separation", Look.GAP_SMALL)
	_badges.custom_minimum_size.x = 120
	top.add_child(_badges)
	# Bottom left: the clock, or the seal once the car is earned.
	_clock_card = _overlay_card()
	_clock_card.name = "Clock"
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", Look.GAP_SMALL)
	_clock_card.add_child(col)
	_clock_label = Look.text("", "overline", Look.MUTED)
	col.add_child(_clock_label)
	var units := HBoxContainer.new()
	units.add_theme_constant_override("separation", Look.GAP)
	col.add_child(units)
	for u: String in UNITS:
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", 0)
		cell.custom_minimum_size.x = 56
		var n := Look.text("00", "headline")
		n.name = "Num_" + u
		cell.add_child(n)
		var cap := Look.text(u, "caption", Look.MUTED)
		cap.name = "Unit_" + u
		cell.add_child(cap)
		units.add_child(cell)
		_unit_numbers.append(n)
		_unit_names.append(cap)
	_day_bars = Segments.new()
	_day_bars.name = "DayBars"
	col.add_child(_day_bars)
	_stage.add_child(_clock_card)
	_seal = _overlay_card()
	_seal.name = "Seal"
	var seal_col := VBoxContainer.new()
	seal_col.add_theme_constant_override("separation", Look.GAP_SMALL)
	_seal.add_child(seal_col)
	seal_col.add_child(Look.Style.tag("Earned", Look.TEAL))
	_seal_head = Look.text("", "headline")
	seal_col.add_child(_seal_head)
	_seal_line = Look.text("", "label", Look.MUTED, true)
	_seal_line.custom_minimum_size.x = 220
	seal_col.add_child(_seal_line)
	_stage.add_child(_seal)


func _overlay_card() -> PanelContainer:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", Look.Th.pad(Look.Th.flat(Color(Look.NIGHT, 0.78), Look.T.RADIUS, Look.FAINT, 1), Look.GAP, Look.GAP_SMALL + 4))
	p.anchor_left = 0.0
	p.anchor_right = 0.0
	p.anchor_top = 1.0
	p.anchor_bottom = 1.0
	p.offset_left = Look.GAP
	p.offset_right = Look.GAP + 10
	p.offset_bottom = -Look.GAP
	p.offset_top = -Look.GAP - 10
	p.grow_horizontal = Control.GROW_DIRECTION_END
	p.grow_vertical = Control.GROW_DIRECTION_BEGIN
	return p


func _build_side() -> void:
	var col := VBoxContainer.new()
	col.name = "Side"
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.size_flags_stretch_ratio = 1.0
	col.add_theme_constant_override("separation", Look.GAP_SMALL)
	_frame.add_child(col)
	_side = col
	_side_scroll = ScrollContainer.new()
	_side_scroll.name = "Scroll"
	_side_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_side_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_side_scroll.follow_focus = true
	col.add_child(_side_scroll)
	var room := MarginContainer.new()
	room.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		room.add_theme_constant_override(side, Look.T.FOCUS_GAP + Look.T.FOCUS_WIDTH)
	_side_scroll.add_child(room)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", Look.GAP_SMALL)
	room.add_child(list)
	_chips = HBoxContainer.new()
	_chips.name = "Cars"
	_chips.add_theme_constant_override("separation", Look.GAP_SMALL)
	_list_col = list
	list.add_child(_chips)
	_status = PanelContainer.new()
	_status.name = "Status"
	_status.add_theme_stylebox_override("panel", Look.Th.pad(Look.Th.flat(Color(Look.NIGHT, 0.84), Look.T.RADIUS, Look.FAINT, 1), Look.GAP, Look.GAP_SMALL + 4))
	var sc := VBoxContainer.new()
	sc.add_theme_constant_override("separation", Look.GAP_SMALL)
	_status.add_child(sc)
	_status_top = HBoxContainer.new()
	_status_top.add_theme_constant_override("separation", Look.GAP)
	sc.add_child(_status_top)
	_status_head = Look.text("", "title")
	_status_head.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_status_top.add_child(_status_head)
	_status_line = Look.text("", "body", Look.MUTED, true)
	sc.add_child(_status_line)
	_status_bars = Segments.new()
	_status_bars.name = "Progress"
	_status_bars.custom_minimum_size.y = 12
	_status_bars.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_status_card_col = sc
	sc.add_child(_status_bars)
	_status_when = Look.text("", "caption", Look.MUTED, true)
	sc.add_child(_status_when)
	list.add_child(_status)
	_trials = VBoxContainer.new()
	_trials.name = "Trials"
	_trials.add_theme_constant_override("separation", Look.GAP_SMALL)
	list.add_child(_trials)
	_footer = VBoxContainer.new()
	_footer.name = "Footer"
	_footer.add_theme_constant_override("separation", Look.GAP_SMALL)
	col.add_child(_footer)
	_hint = Look.text("", "caption", Look.MUTED, true)
	_footer.add_child(_hint)
	_buttons = BoxContainer.new()
	_buttons.vertical = true
	_buttons.add_theme_constant_override("separation", Look.GAP_SMALL)
	_footer.add_child(_buttons)
	_primary = Look.button("", Look.TEXT_ITEM, true, "play")
	_primary.name = "Primary"
	_primary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_primary.pressed.connect(_on_primary)
	_buttons.add_child(_primary)
	_secondary = Look.button("", Look.TEXT_BODY, false, "garage")
	_secondary.name = "Secondary"
	_secondary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_secondary.pressed.connect(_on_secondary)
	_buttons.add_child(_secondary)


# --- Filling --------------------------------------------------------------------------------

func _reload(pick: String) -> void:
	var scenario: Dictionary = args.get("scenario", {})
	if not scenario.is_empty():
		scenario = scenario.duplicate()
		scenario.unix = Inputs.now_unix(_in) if _in.has("base_unix") else scenario.get("unix", 0)
		_in = Inputs.gather(scenario)
	else:
		_in = Inputs.gather()
	_view = View.view(_in.cfg, _in.state, _in.st, Inputs.now_unix(_in), Inputs.options(_in))
	_car = pick if not _car_view(pick).is_empty() else str(_view.default_car)
	_fill_chips()
	_fill()
	_apply_density()


func _car_view(id: String) -> Dictionary:
	for c: Dictionary in _view.get("cars", []):
		if c.id == id:
			return c
	return {}


func _choose(id: String) -> void:
	if id == _car:
		return
	Look.sound(app, "select")
	_car = id
	_fill_chips()
	_fill()
	_apply_density()
	if _chip_buttons.has(id) and app != null:
		app.call("focus_later", _chip_buttons[id])


func _fill_chips() -> void:
	var cars: Array = _view.cars
	for c in _chips.get_children():
		_chips.remove_child(c)
		c.queue_free()
	_chip_buttons.clear()
	for cv: Dictionary in cars:
		var label := "%s, earned" % cv.name if cv.granted else "%s, %d of %d" % [cv.name, cv.done_count, cv.total]
		var b := Look.button(label, Look.TEXT_BODY)
		b.name = "Car_" + str(cv.id)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = Look.T.CONTROL_H
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.clip_text = true
		Look.mark_tab(b, cv.id == _car)
		var id: String = cv.id
		b.pressed.connect(func() -> void: _choose(id))
		b.focus_entered.connect(func() -> void: _side_scroll.ensure_control_visible(b))
		_chips.add_child(b)
		_chip_buttons[cv.id] = b
	_chips.visible = cars.size() > 1


func _fill() -> void:
	var cv := _car_view(_car)
	if cv.is_empty():
		return
	var car := GarageData.car(_car)
	var st: String = cv.state
	# The stage.
	_name_label.text = str(cv.name)
	var win_n := int(cv.window_number)
	_over_label.text = "Odyssey" if win_n < 0 or st == "earned" else "Odyssey window %d" % (win_n + 1)
	if st == "encore":
		_over_label.text = "Odyssey encore"
	if str(args.get("just_earned", "")) == _car and st == "earned":
		_over_label.text = "Just earned"
	for c in _badges.get_children():
		_badges.remove_child(c)
		c.queue_free()
	_badges.add_child(Look.Style.level_badge("odyssey"))
	if not car.is_empty():
		_badges.add_child(Look.Style.tag("%s, %s" % [GarageData.type_name(car), str(car.get("archetype", ""))], Look.WHITE))
	if _shown_stage_car != _car:
		_shown_stage_car = _car
		GarageData.request_look(_car, str(_stage.get("tier")))
		_stage.call("show_car", _car, "odyssey", not _reduced and _stage.is_inside_tree())
		_stage.call("set_spin", not _reduced)
	var earned := st == "earned"
	var covered := st == "waiting" or st == "encore_short"
	_cover.visible = covered
	_cover_date.text = "Opens %s" % View.date_text(Cal.day_of(int(cv.countdown_unix)))
	_clock_card.visible = not earned
	_seal.visible = earned
	_seal_head.text = "In your garage" if earned else ""
	_seal_line.text = "Turn it, paint it and drive it any time." if earned else ""
	_clock_label.text = str(cv.countdown_label)
	_update_day_bars(st)
	_update_clock()
	# The status card.
	_status_head.text = str(cv.headline)
	_status_head.add_theme_color_override("font_color", STATE_COLOUR.get(st, Look.WHITE))
	_status_line.text = str(cv.lock_text) if str(cv.lock_text) != "" else str(cv.line)
	_status_bars.set_progress(int(cv.done_count), int(cv.total), Look.TEAL if cv.granted else Look.EMBER)
	var when_prefix: String = WHEN_PREFIX.get(st, "Opens")
	var when_unix := int(cv.countdown_unix)
	_status_when.text = "%s %s" % [when_prefix, View.when_text(when_unix, int(_in.bias_minutes))]
	_status_head.tooltip_text = _status_when.text
	_fill_trials(cv)
	_fill_footer(cv)
	if not _reduced and is_inside_tree():
		_fade_in([_status, _clock_card if not earned else _seal])


func _update_day_bars(st: String) -> void:
	var s: Dictionary = _in.st
	var cfg: Dictionary = _in.cfg
	_day_bars.visible = false
	if st == "open":
		_day_bars.visible = true
		var gone := 1 if bool(s.get("forced", false)) else int(s.get("day_in_cycle", 0)) + 1
		_day_bars.set_progress(clampi(gone, 0, int(cfg.window_days)), int(cfg.window_days), Look.EMBER)
	elif st == "encore":
		_day_bars.visible = true
		var gone2 := int(s.get("day_in_cycle", 0)) - int(cfg.encore_start_day) + 1
		_day_bars.set_progress(clampi(gone2, 0, int(cfg.encore_days)), int(cfg.encore_days), Look.EMBER)


## Writes the clock digits for the time left. Cheap: called once a second.
func _update_clock() -> void:
	var cv := _car_view(_car)
	if cv.is_empty() or _unit_numbers.is_empty():
		return
	var left := View.seconds_left(cv, Inputs.now_unix(_in))
	var p := View.split(left)
	_unit_numbers[0].text = str(p.days)
	_unit_numbers[1].text = "%02d" % p.hours
	_unit_numbers[2].text = "%02d" % p.minutes
	_unit_numbers[3].text = "%02d" % p.seconds
	_unit_names[0].text = "day" if p.days == 1 else "days"
	_clock_card.tooltip_text = View.countdown_words(left)
	_clock_card.accessibility_name = "%s %s" % [cv.countdown_label, View.countdown_words(left)]


func _fill_trials(cv: Dictionary) -> void:
	for c in _trials.get_children():
		_trials.remove_child(c)
		c.queue_free()
	tiles = tiles.filter(func(t: Button) -> bool: return is_instance_valid(t) and not t.is_queued_for_deletion())
	_first = null
	var rows: Array = []
	for t: Dictionary in cv.trials:
		var row := _trial_row(cv, t)
		_trials.add_child(row)
		rows.append(row)
		if _first == null and not bool(t.done):
			_first = row
	if _first == null and not rows.is_empty():
		_first = rows[0]
	if not _reduced and is_inside_tree():
		Look.Style.Motion.stagger(rows)


func _trial_row(cv: Dictionary, t: Dictionary) -> Button:
	var b := Widgets.ContentButton.new()
	b.name = "Trial_%d" % int(t.number)
	b.theme = Look.theme()
	b.theme_type_variation = "ListRow"
	b.focus_mode = Control.FOCUS_ALL
	b.padding = Vector4(Look.GAP, Look.GAP_SMALL, Look.GAP, Look.GAP_SMALL)
	b.custom_minimum_size = Vector2(0, 56 if short else 72)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.set_meta("style_row_title", t.title)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Look.GAP)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var badge := Badge.new(int(t.number), str(t.state))
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(badge)
	var words := VBoxContainer.new()
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 2)
	var title := Look.text(str(t.title), "body_strong", Look.MUTED if bool(t.done) else Look.WHITE, true)
	title.name = "Title"
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.add_child(title)
	var line := str(t.line)
	if bool(t.loaner):
		line += ", %s loaner" % cv.name
	var l := Look.text(line, "label", Look.MUTED, true)
	l.name = "Line"
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.add_child(l)
	var pay_text := "Done" if bool(t.done) else ("Counts toward the repeat run" if int(t.coins) == 0 else "Pays %s coins and %s Embers" % [View.commas(int(t.coins)), View.commas(int(t.embers))])
	var pay := Look.text(pay_text, "caption", Look.TEAL if not bool(t.done) else Look.MUTED, true)
	pay.name = "Pays"
	pay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.add_child(pay)
	row.add_child(words)
	var trail := "check" if bool(t.done) else ("lock" if str(t.state) == "closed" else ("play" if str(t.state) == "next" else "chevron_right"))
	var ic := Look.icon(trail, Look.T.ICON, Look.TEAL if bool(t.done) else (Look.WHITE if str(t.state) != "closed" else Look.MUTED))
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ic)
	b.set_content(row)
	b.accessibility_name = "Trial %d, %s, %s" % [int(t.number), t.title, "done" if bool(t.done) else ("open" if str(t.state) != "closed" else "closed")]
	Look.Style.Motion.add_press_feedback(b)
	var car_id: String = cv.id
	var trial_id: String = t.id
	b.pressed.connect(func() -> void: _on_trial(car_id, trial_id))
	tiles.append(b)
	return b


func _on_trial(car_id: String, trial_id: String) -> void:
	var cv := _car_view(car_id)
	if cv.is_empty():
		return
	for t: Dictionary in cv.trials:
		if t.id != trial_id:
			continue
		if bool(t.done):
			_hint.text = "Trial %d is done." % int(t.number)
		elif not bool(cv.can_start):
			_hint.text = str(cv.lock_text) if str(cv.lock_text) != "" else "Trials are closed. %s %s." % [WHEN_PREFIX.get(cv.state, "Opens"), View.when_text(int(cv.countdown_unix), int(_in.bias_minutes))]
			Look.sound(app, "error")
		else:
			start_trial(car_id, trial_id)
		_hint.visible = true
		return


func _fill_footer(cv: Dictionary) -> void:
	var st: String = cv.state
	_secondary.visible = false
	_hint.visible = true
	if st == "earned" and not bool(cv.can_start):
		_primary_action = "garage"
		_primary.text = "Open the garage"
		_primary.icon = Look.Style.Icons.texture("garage", 96)
		_primary.disabled = false
		_secondary.visible = true
		_secondary.text = "Drive it" if short else "Drive %s" % cv.name
		_secondary.icon = Look.Style.Icons.texture("play", 96)
		_secondary.disabled = false
		_hint.text = str(cv.repeat_text)
	elif bool(cv.can_start):
		_secondary.visible = st == "earned"
		_secondary.text = "Garage" if short else "Open the garage"
		_secondary.icon = Look.Style.Icons.texture("garage", 96)
		_secondary.disabled = false
		var n := 1
		for t: Dictionary in cv.trials:
			if t.id == cv.next_trial:
				n = int(t.number)
		_primary_action = "start"
		_primary.text = "Start trial %d" % n
		_primary.icon = Look.Style.Icons.texture("play", 96)
		_primary.disabled = false
		_hint.text = "Each trial counts toward the run. The fifth pays out." if st == "earned" else str(cv.reward_text)
	else:
		_primary_action = ""
		_primary.disabled = true
		if str(cv.lock_text) != "":
			_primary.text = "Locked"
			_primary.icon = Look.Style.Icons.texture("lock", 96)
			_hint.text = str(cv.lock_text)
		else:
			var day := Cal.day_of(int(cv.countdown_unix))
			_primary.text = "Opens %s" % View.date_text(day)
			_primary.icon = Look.Style.Icons.texture("calendar", 96)
			_hint.text = "Progress is kept. %s" % str(cv.reward_text)
	_hint_lock = str(cv.lock_text) != ""
	_hint.visible = not _hint.text.is_empty() and (not short or _hint_lock)


func _on_primary() -> void:
	var cv := _car_view(_car)
	match _primary_action:
		"start":
			start_trial(_car, str(cv.get("next_trial", "")))
		"garage":
			Look.sound(app, "select")
			app.call("open", "garage")


func _on_secondary() -> void:
	if _secondary.text in ["Open the garage", "Garage"]:
		Look.sound(app, "select")
		app.call("open", "garage")
		return
	if Data.select_car(_car):
		Look.sound(app, "purchase")
		app.call("notice", "Ready to drive", "%s is now the car you drive." % _car.capitalize(), "", Callable(), "")
	else:
		Look.sound(app, "error")


# --- Layout and motion ---------------------------------------------------------------------

func relayout(area: Vector2, narrow: bool) -> void:
	super.relayout(area, narrow)
	_apply_density()


func _apply_density() -> void:
	if _stage == null:
		return
	var small := short or size.x < 1000.0
	_name_label.theme_type_variation = "TextTitle" if short else ("TextHeadline" if small else "TextDisplay")
	_stage.custom_minimum_size = Vector2(260, 130) if short else Vector2(320, 240)
	_seal_line.custom_minimum_size.x = 150 if short else 220
	_side.custom_minimum_size.x = clampf(size.x * 0.44, 340.0, 560.0)
	var num_role := "TextTitle" if short else "TextHeadline"
	for n: Label in _unit_numbers:
		n.theme_type_variation = num_role
	_status_head.theme_type_variation = "TextTitleSmall" if short else "TextTitle"
	_status_line.theme_type_variation = "TextLabel" if short else "TextBody"
	_seal_head.theme_type_variation = "TextTitle" if short else "TextHeadline"
	_primary.custom_minimum_size.y = Look.T.CONTROL_H if short else Look.T.CONTROL_H_LARGE
	_secondary.custom_minimum_size.y = Look.T.CONTROL_H
	for k: String in _chip_buttons:
		(_chip_buttons[k] as Button).custom_minimum_size = Vector2(180 if short else 0, Look.T.CONTROL_H)
	# A short screen: the car chips sit in the header, the status is one row, the hint goes.
	var want_parent: Control = header if short else _list_col
	if _chips.get_parent() != want_parent:
		_chips.reparent(want_parent, false)
		if not short:
			_list_col.move_child(_chips, 0)
		_chips.size_flags_horizontal = Control.SIZE_SHRINK_END if short else Control.SIZE_EXPAND_FILL
	_status_line.visible = not short
	_status_when.visible = not short
	var bars_parent: Control = _status_top if short else _status_card_col
	if _status_bars.get_parent() != bars_parent:
		_status_bars.reparent(bars_parent, false)
		if not short:
			_status_card_col.move_child(_status_bars, 2)
		_status_bars.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_buttons.vertical = not short
	if short != _built_short:
		_built_short = short
		var cv := _car_view(_car)
		if not cv.is_empty():
			_fill_footer(cv)
	_hint.visible = not _hint.text.is_empty() and (not short or _hint_lock)
	for t: Node in _trials.get_children():
		if t is Button:
			(t as Button).custom_minimum_size.y = 56 if short else 72


func _reduce_motion() -> bool:
	return bool(args.get("reduce_motion", Look.Settings.get_value("cam_reduce_motion")))


func _fade_in(nodes: Array) -> void:
	for n: Variant in nodes:
		if n is Control and (n as Control).visible:
			var c := n as Control
			c.modulate.a = 0.0
			Look.Style.Motion.tween(c).tween_property(c, "modulate:a", 1.0, Look.T.SCREEN)


func _process(delta: float) -> void:
	if _stage == null or not is_visible_in_tree():
		return
	_tick_clock += delta
	if _tick_clock < 0.2:
		return
	_tick_clock = 0.0
	var now := Inputs.now_unix(_in)
	if now == _last_second:
		return
	_last_second = now
	var cv := _car_view(_car)
	if cv.is_empty():
		return
	_update_clock()
	# The clock reached its end: the window opened or closed, so everything changes.
	if View.seconds_left(cv, now) <= 0 and _last_reload != now:
		_last_reload = now
		_reload(_car)
