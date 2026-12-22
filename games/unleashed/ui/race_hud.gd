extends CanvasLayer
## The race display of one human's view, on the game's style system.
##
## Read at a glance, in this order: position (the hero figure, top left), with
## the field size, lap and race time beside it in one compact block; the
## standings under it as four slim rows on a faint gradient (no box of their
## own); then the dash at the bottom right: speed as a large figure with gear
## and a thin rev bar, the Charge meter as three slim segments under it, and
## the Skill ring. This lap and best lap show only when they change: they fade
## in for three seconds at each sector and lap, then out.
## The chase camera puts the car in the middle of the view a third of the way
## up, so the clear zone (CLEAR_ZONE: 30% to 70% across, 45% to 90% down) is
## never covered except by short lived calls: the countdown ring, wrong way,
## knockout and Ion Lance mark warnings, finish and pause banners. With touch
## controls (they own the bottom right) the dash moves to the top band.
## Mission objectives sit top right, wrapped as words in sentence case, clear
## of the story radio strip (ui/story/radio_strip.gd, top centre).
## The blocks are glass, not plates (ui/hud/glass.gd): frosted and tinted at
## the "Display opacity" setting (Light, Standard, Solid) on the desktop
## renderer, a soft scrim on the phone renderer and Low, near opaque plates on
## Solid. Every glyph carries a tight halo, so the text holds its contrast over
## a white wall and a night street alike. Colours are tokens only (white text,
## ember for Charge and warnings, teal for live and success); numbers that
## change use tabular figures; text is Inter and Barlow Condensed from the
## scale; capitals come from the style, the strings here are in sentence case.
## Motion (style/motion.gd timings): figures tick when they change, a new
## position slides in and flashes the accent once, the blocks ease in when the
## intro ends; with reduce motion the figures just change.
##
## One per viewport: put it inside a SubViewport for split screen; it lays out
## for that viewport alone and follows its own car (bind(manager, node, race_car)).
## Laid out in dp and drawn at race/ui_scale.gd's scale, so no text is under
## 12 dp and every button is at least 48 dp. A small view (under 330 dp tall or
## 420 dp wide) gets the compact layout: fewer standings rows, a smaller
## countdown, no speed unit, the pause button only in the first view.
## On a touch screen the driving buttons own the bottom corners and the top
## right: the objective steps left of the Reset button there.
##
## Skill state: read from the car's skill_status() -> {id, ready, cooldown_left,
## cooldown} when it has one (S18), else from the bus (skill_used / skill_ready).

signal pause_pressed
signal skip_pressed

const Events := preload("res://games/unleashed/core/events.gd")
const UiScale := preload("res://games/unleashed/race/ui_scale.gd")
const RaceCar := preload("res://games/unleashed/race/race_car.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const Style := preload("res://games/unleashed/style/style.gd")
const Th := preload("res://games/unleashed/style/theme.gd")
const Icons := preload("res://games/unleashed/style/icons.gd")
const CHARGE_METER := "res://games/unleashed/ui/charge_meter.gd"
const TouchControls := preload("res://games/unleashed/scripts/touch_controls.gd")
const Glass := preload("res://games/unleashed/ui/hud/glass.gd")
const Motion := preload("res://games/unleashed/style/motion.gd")
## Place kept for the Charge meter when it is missing (layout units); the
## meter itself is as wide as the display allows (charge_meter.gd set_width).
const CHARGE_SLOT_SIZE := Vector2(160.0, 28.0)
## The Solid choice's plates (the glass tint otherwise: Glass.tint()).
const PLATE := T.HUD_GLASS_SOLID
## Seconds this lap and best lap stay up after a sector or a lap.
const SPLIT_HOLD := 3.0
## Sectors a lap is cut into for the split times.
const SECTORS := 3
## The Skill ring's box (layout units).
const SKILL_SIZE := Vector2(64.0, 64.0)
## The fewest screen pixels a glyph's outline may take (see _halo_for).
const HALO_MIN_PX := 9.0
## Share of the view kept for the car and the road ahead.
const CLEAR_ZONE := Rect2(0.30, 0.45, 0.40, 0.45)
## Where ui/story/radio_strip.gd draws its line (same units): kept clear.
const RADIO_TOP := 84.0
const RADIO_WIDTH := 340.0
const RADIO_HEIGHT := 96.0
## The objective's widest and narrowest width.
const OBJECTIVE_MAX := 280.0
const OBJECTIVE_MIN := 132.0
## Proper nouns that keep their capitals in sentence case.
const ALLOW_JSON := "res://games/unleashed/quality/allow.json"
## Tokens a view may take as its colour, and which view holds each.
const VIEW_TOKENS := [T.EMBER, T.TEAL, T.WHITE, T.LEVEL_RARE, T.LEVEL_EPIC, T.LEVEL_LEGENDARY]
static var _tokens_held := {}
static var _nouns: Array = []
const STANDINGS_ROWS := 4
const COMPACT_H := 330.0
const COMPACT_W := 420.0
const ROW_H := 17.0
const ROWS_W := 120.0
const FADE := 0.18
const LEVEL_ORDER := ["common", "rare", "epic", "legendary", "odyssey"]

## Set by the race when it has crash scenes: true while the wreck scene plays. "Wrecked" shows only then,
## and only for the player (never for an opponent's wreck).
var wreck_scene := Callable()
## A crash scene (wreck replay, hit, photo finish) fades the display out: only the centre call (in the display's
## own call style, `scene_call` when it has words) and a small skip line stay. set_scene_hold() turns it on and off.
var scene_call := ""
var _hold := false
var _hold_a := 1.0
var _hold_tick := 0
var _skip_hint: Label

var manager: Node
var car: Node3D
var race_car: RaceCar
var root: Control
var charge_slot: Control
var charge_meter: Control
var ui_scale := 1.0
var per_dp := 1.0
var compact := false
var view_colour := T.EMBER
var show_pause := true

var _place: Label
var _of: Label
var _lap: Label
var _times: Label
var _lap_time: Label
var _best: Label
var _left: VBoxContainer
var _cluster: PanelContainer
var _stats: GridContainer
var _splits: PanelContainer
var _split_name: Label
var _gear: Label
var _revs: Control
var _rev := 0.0
var _sector := -1
var _laps_seen := -1
var _split_t := -1.0
var _splits_ok := false
var _cur_prev := -1.0
var _entered := false
var _calm := false
var _halo_strength := 1.0
var _place_was := ""
var _lap_was := ""
var _standings_box: PanelContainer
var _standings_list: VBoxContainer
var _rows: Array[Dictionary] = []
var _objective_box: PanelContainer
var _objective: Label
var _calls: VBoxContainer
var _wrong_way: Label
var _wrong_way_box: PanelContainer
var _warning: Label
var _warning_box: PanelContainer
var _mark: Label
var _mark_box: PanelContainer
var _banner: Label
var _banner_box: PanelContainer
var _banner_icon: Control
var _count_ring: Control
var _countdown: Label
var _speed: Label
var _unit: Label
var _speed_box: PanelContainer
const GadgetSlot := preload("res://games/unleashed/ui/gadget_slot.gd")
var _gadget_slot: Control
var _skill: Control
var _skill_icon: Control
var _skill_label: Label
var _pause: Button
var _skip: Button
var _slot_hint: Label
var _touch_mode := false
var _last_count := -1
var _go_time := 0.0
var _marked := false
var _skill_id := ""
var _skill_cool := 0.0
var _skill_total := 0.0
var _blink := 0.0
var _ring_share := 1.0
var _ring_go := false
var _calls_key := ""
var _rows_cap := STANDINGS_ROWS
var _pips_on := true
var _arranged_w := 0.0
var _arranged_h := 0.0
var _arranged_px := Vector2.ZERO
## Safe area insets [left, top, right, bottom] in layout units for tests (a
## camera cut out); empty reads the device's own safe area on a phone.
var safe_override: Array = []
var _ml := 24.0
var _mr := 24.0
var _objective_w := OBJECTIVE_MAX
var _objective_top := 0.0
var _right_edge := 0.0
## Where the dash (speed, Charge, Skill) went: "bottom_right", "above_touch", "top_right", "top_left".
var dash_place := ""


func _ready() -> void:
	layer = 10
	root = Control.new()
	root.name = "RaceHud"
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	Style.adopt(root)
	add_child(root)
	_build_left_column()
	_build_objective()
	_build_calls()
	_build_countdown()
	_build_bottom()
	_pause = Style.icon_button("pause", "Pause")
	_pause.name = "Pause"
	_pause.focus_mode = Control.FOCUS_NONE
	_pause.pressed.connect(func() -> void: pause_pressed.emit())
	root.add_child(_pause)
	_build_charge_slot()
	_style_pause()
	Glass.halo_tree(root)
	_calm = Glass.reduce_motion()
	get_viewport().size_changed.connect(_arrange)
	var changed := Glass.changed_signal()
	if not changed.is_null() and not changed.is_connected(_on_setting):
		changed.connect(_on_setting)
	var bus := Events.bus()
	bus.skill_mark.connect(_on_skill_mark)
	bus.skill_used.connect(_on_skill_used)
	bus.skill_ready.connect(_on_skill_ready)
	_arrange()


func _release_token() -> void:
	_tokens_held.erase(get_instance_id())
	for id: int in _tokens_held.keys():
		if not is_instance_id_valid(id):
			_tokens_held.erase(id)


func _exit_tree() -> void:
	_release_token()
	var changed := Glass.changed_signal()
	if not changed.is_null() and changed.is_connected(_on_setting):
		changed.disconnect(_on_setting)
	var vp := get_viewport()
	if vp != null and vp.size_changed.is_connected(_arrange):
		vp.size_changed.disconnect(_arrange)
	var bus := Events.bus()
	if bus.skill_mark.is_connected(_on_skill_mark):
		bus.skill_mark.disconnect(_on_skill_mark)
		bus.skill_used.disconnect(_on_skill_used)
		bus.skill_ready.disconnect(_on_skill_ready)


# --- Building --------------------------------------------------------------------

## A block of glass: the ground every block of text sits on (ui/hud/glass.gd).
func _plate(pad_h: int = T.S3, pad_v: int = T.S2) -> PanelContainer:
	return Glass.panel(pad_h, pad_v)


func _row_box(gap: int = T.S2) -> HBoxContainer:
	var h := Style.row(gap)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return h


func _stack_box(gap: int = T.S1) -> VBoxContainer:
	var v := Style.stack(gap)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return v


## The pause button: a pill of glass (no screen read: an icon reads on its own tint).
func _style_pause() -> void:
	var solid := Glass.opacity() == "solid"
	var fill := PLATE if solid else Color(T.NEAR_BLACK, minf(Glass.tint().a + 0.09, 0.45))
	_pause.add_theme_stylebox_override("normal", Th.flat(fill, T.RADIUS_PILL, T.LINE if solid else T.HUD_EDGE, T.BORDER))


func _on_setting(key: String, _value: Variant) -> void:
	if key == Glass.KEY or key == "gfx_preset":
		Glass.restyle_tree(root)
		_style_pause()
		_count_ring.queue_redraw()
	if key == "cam_reduce_motion":
		_calm = Glass.reduce_motion()


func _build_left_column() -> void:
	_left = _stack_box(T.S1)
	_left.name = "Left"
	root.add_child(_left)
	# Place, field size, lap and race time: one compact block, the place its hero.
	_cluster = Glass.panel(10, 2)
	_cluster.name = "Cluster"
	_cluster.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_left.add_child(_cluster)
	var head := _row_box(T.S3)
	_cluster.add_child(head)
	_place = Style.number("-", "display", T.WHITE)
	_place.name = "Place"
	_place.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_place)
	var col := _stack_box(0)
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(col)
	_of = Style.number("", "label", T.WHITE)
	col.add_child(_of)
	_lap = Style.number("", "label_strong")
	_lap.name = "Lap"
	col.add_child(_lap)
	_times = Style.number("", "label_strong")
	_times.name = "Times"
	col.add_child(_times)
	# This lap and best lap: shown for a few seconds at each sector and lap.
	_splits = Glass.panel(T.S3, T.S1)
	_splits.name = "Splits"
	_splits.visible = false
	_splits.modulate.a = 0.0
	root.add_child(_splits)
	_stats = GridContainer.new()
	_stats.columns = 2
	_stats.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stats.add_theme_constant_override("h_separation", T.S3)
	_stats.add_theme_constant_override("v_separation", 0)
	_splits.add_child(_stats)
	_split_name = Style.text("This lap", "label", T.TEXT_2)
	_stats.add_child(_split_name)
	_lap_time = Style.number("", "label_strong")
	_lap_time.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_stats.add_child(_lap_time)
	_stats.add_child(Style.text("Best lap", "label", T.TEXT_2))
	_best = Style.number("", "label_strong")
	_best.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_stats.add_child(_best)
	# Standings: slim rows on a faint gradient behind the text only.
	_standings_box = Glass.panel(T.S1, 2, "faint", 4.0)
	_standings_box.name = "Standings"
	_standings_box.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_left.add_child(_standings_box)
	_standings_list = _stack_box(0)
	_standings_box.add_child(_standings_list)
	for i in STANDINGS_ROWS:
		_rows.append(_make_row())


func _icon_cell(icon_name: String, colour: Color) -> Control:
	var c := Style.icon(icon_name, T.ICON, colour)
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return c


## One standings row: rank, a level mark, name, mark tags, status.
func _make_row() -> Dictionary:
	var box := PanelContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.custom_minimum_size = Vector2(0, ROW_H)
	box.add_theme_stylebox_override("panel", _row_style(false))
	var h := _row_box(6)
	box.add_child(h)
	var rank := Style.number("", "label", T.WHITE)
	rank.custom_minimum_size = Vector2(14, 0)
	rank.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	rank.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(rank)
	# The car's level as a slim bar of its colour (in place of the five pips).
	var pips := ColorRect.new()
	pips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pips.custom_minimum_size = Vector2(3, 12)
	pips.color = T.LEVEL_COMMON
	pips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(pips)
	var name := Style.text("", "label", T.TEXT)
	name.custom_minimum_size = Vector2(56, 0)
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name.clip_text = true
	name.set_meta("plain_name", true)
	h.add_child(name)
	var extra := _row_box(T.S1)
	extra.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(extra)
	_standings_list.add_child(box)
	return {"box": box, "rank": rank, "name": name, "pips": pips, "extra": extra, "sig": "?"}


func _row_style(mine: bool) -> StyleBoxFlat:
	var s := Th.flat(Color(T.WHITE, 0.10) if mine else Color(0, 0, 0, 0), 3)
	if mine:
		s.border_color = view_colour
		s.border_width_left = 2
	s.content_margin_left = 4
	s.content_margin_right = 4
	s.content_margin_top = 0
	s.content_margin_bottom = 0
	return s


func _build_objective() -> void:
	_objective_box = Glass.panel(T.S3, T.S1)
	_objective_box.name = "ObjectiveBox"
	_objective_box.visible = false
	root.add_child(_objective_box)
	_objective = Style.number("", "label_strong", T.TEAL)
	_objective.name = "Objective"
	_objective.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	# Whole words only: a word longer than the line is never split into letters.
	_objective.autowrap_mode = TextServer.AUTOWRAP_WORD
	_objective_box.add_child(_objective)


## A call: glass with an accent bar on the left, icon, one line.
func _call_plate(icon_name: String, text: String, role: String, accent: Color) -> Array:
	var p := Glass.panel(T.S3, T.S2)
	Glass.set_accent(p, accent, 4.0)
	p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var h := _row_box(T.S3)
	p.add_child(h)
	var icon := Style.icon(icon_name, T.ICON, T.WHITE)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(icon)
	var l := Style.number(text, role)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(l)
	p.visible = false
	p.modulate.a = 0.0
	return [p, l, icon]


func _build_calls() -> void:
	_calls = _stack_box(T.S2)
	_calls.name = "Calls"
	root.add_child(_calls)
	var w := _call_plate("warning", "Wrong way", "headline", T.EMBER)
	_wrong_way_box = w[0]
	_wrong_way = w[1]
	var k := _call_plate("warning", "Last place goes out", "title", T.EMBER)
	_warning_box = k[0]
	_warning = k[1]
	var m := _call_plate("target", "Marked: Ion Lance", "title", T.EMBER)
	_mark_box = m[0]
	_mark = m[1]
	var b := _call_plate("flag_finish", "", "headline", T.TEAL)
	_banner_box = b[0]
	_banner = b[1]
	_banner_icon = b[2]
	# A centre banner is two lines at most.
	_banner.max_lines_visible = 2
	_skip = Style.button("Results", "secondary", "flag_finish")
	_skip.name = "Skip"
	_skip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_skip.pressed.connect(func() -> void: skip_pressed.emit())
	_skip.visible = false
	_skip_hint = Style.secondary("Press any button to skip", "caption")
	_skip_hint.name = "SkipHint"
	_skip_hint.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_skip_hint.visible = false
	for c: Control in [_wrong_way_box, _warning_box, _mark_box, _banner_box, _skip, _skip_hint]:
		_calls.add_child(c)


func _build_countdown() -> void:
	_count_ring = Control.new()
	_count_ring.name = "CountRing"
	_count_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_count_ring.draw.connect(_draw_ring)
	_count_ring.visible = false
	root.add_child(_count_ring)
	_countdown = Style.number("", "display", T.WHITE)
	_countdown.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_countdown.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_countdown.set_meta("plate", true)
	_count_ring.add_child(_countdown)


func _build_bottom() -> void:
	# Speed: a large figure, the unit and gear beside it, a thin rev bar under.
	_speed_box = Glass.panel(T.S2, 2)
	_speed_box.name = "Speed"
	root.add_child(_speed_box)
	var v := _stack_box(0)
	_speed_box.add_child(v)
	var h := _row_box(T.S2)
	v.add_child(h)
	_speed = Style.number("0", "display", T.WHITE)
	_speed.custom_minimum_size = Vector2(66, 0)
	_speed.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(_speed)
	var side := _stack_box(0)
	side.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(side)
	_unit = Style.text("km/h", "caption", T.WHITE)
	side.add_child(_unit)
	_gear = Style.number("", "caption", T.WHITE)
	_gear.name = "Gear"
	# Room for "Gear 8" from the start, so the block never grows under the layout.
	_gear.custom_minimum_size = Vector2(40, 0)
	side.add_child(_gear)
	_revs = Control.new()
	_revs.name = "Revs"
	_revs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_revs.custom_minimum_size = Vector2(0, 5)
	_revs.draw.connect(_draw_revs)
	v.add_child(_revs)
	_skill = Control.new()
	_skill.name = "Skill"
	_skill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_skill.draw.connect(_draw_skill)
	_skill.visible = false
	root.add_child(_skill)
	_gadget_slot = GadgetSlot.new()
	_gadget_slot.name = "GadgetSlot"
	root.add_child(_gadget_slot)
	_skill_icon = Style.icon("skill", T.ICON, T.WHITE)
	_skill.add_child(_skill_icon)
	_skill_label = Style.text("", "caption", T.TEXT_2)
	_skill_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_skill_label.set_meta("plate", true)
	_skill.add_child(_skill_label)


## The rev bar: a hairline track, white revs, ember near the limiter.
func _draw_revs() -> void:
	var r := Rect2(Vector2(0.0, 1.0), Vector2(_revs.size.x, 3.0))
	_revs.draw_rect(r, Color(T.NEAR_BLACK, 0.5))
	if _rev > 0.0:
		var share := clampf(_rev, 0.0, 1.0)
		_revs.draw_rect(Rect2(r.position, Vector2(r.size.x * share, r.size.y)), T.EMBER if share > 0.9 else Color(T.WHITE, 0.85))


## The place kept for the Charge meter: the meter itself (three slim segments).
func _build_charge_slot() -> void:
	charge_slot = Panel.new()
	charge_slot.name = "ChargeMeterSlot"
	charge_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := Th.flat(Color(0, 0, 0, 0), T.RADIUS, T.LINE, 1)
	charge_slot.add_theme_stylebox_override("panel", box)
	root.add_child(charge_slot)
	if ResourceLoader.exists(CHARGE_METER):
		var script := load(CHARGE_METER) as Script
		if script != null:
			charge_meter = script.new() as Control
	if charge_meter != null:
		charge_meter.name = "ChargeMeter"
		# The meter's words carry the display halo (race_ui_test reads their contrast).
		charge_meter.set_meta("plate", true)
		charge_slot.add_child(charge_meter)
		box.border_color = Color(0, 0, 0, 0)
	else:
		_slot_hint = Style.text("Charge", "overline", T.TEXT_3)
		_slot_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_slot_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		charge_slot.add_child(_slot_hint)


# --- Public API -------------------------------------------------------------------

## Follows one car: its node, and its race entry (found from the node when not given).
func bind(race_manager: Node, car_node: Node3D, entry: RaceCar = null) -> void:
	manager = race_manager
	car = car_node
	race_car = entry
	if race_car == null and manager != null:
		for c: RaceCar in manager.get("cars"):
			if c.node == car_node:
				race_car = c
	if race_car == null and manager != null:
		race_car = manager.get("player")
	if charge_meter != null and charge_meter.has_method("bind") and car != null:
		charge_meter.call("bind", car)
	var gw: Node = race_manager.get("gadgets") if race_manager != null else null
	if gw != null and race_car != null:
		_gadget_slot.call("bind", gw, race_car.id)
		_gadget_slot.set("interactive", false)   # the touch Gadget button is the control; this slot only shows


func set_touch_mode(on: bool) -> void:
	_touch_mode = on
	_arrange()


## A player's colour in split screen, taken as the nearest token (the display
## draws in tokens only): used for the place and the marked row in the standings.
## Two views never share a token: one another view holds is passed over.
func set_view_colour(colour: Color) -> void:
	_release_token()
	var held: Array = []
	for id: int in _tokens_held:
		if is_instance_id_valid(id) and id != get_instance_id():
			held.append(_tokens_held[id])
	var best := T.WHITE
	var best_d := INF
	for token: Color in VIEW_TOKENS:
		if held.has(token):
			continue
		var d := Vector3(colour.r - token.r, colour.g - token.g, colour.b - token.b).length_squared()
		if d < best_d:
			best_d = d
			best = token
	view_colour = best
	_tokens_held[get_instance_id()] = best
	_place.add_theme_color_override("font_color", best)
	for row: Dictionary in _rows:
		row["sig"] = "?"


func smallest_text_dp() -> float:
	return UiScale.smallest_text_dp(root, ui_scale, per_dp)


func smallest_target_dp() -> float:
	return UiScale.smallest_target_dp(root, ui_scale, per_dp)


## Rects (in this view's pixels) of the visible blocks, for overlap checks.
func block_rects() -> Dictionary:
	var out := {}
	for c: Control in [_cluster, _standings_box, _splits, _objective_box, charge_slot, _speed_box, _pause, _skill, _gadget_slot, _calls]:
		# An empty gadget slot is only a faint ring: it does not count as a block until a gadget is held.
		if c == _gadget_slot and str(_gadget_slot.get("shown_state")) == "empty":
			continue
		if _is_shown(c):
			out[str(c.name)] = _rect_of(c)
	return out


## Share of this view the display covers: the blocks that stay up (the calls
## and the split times come and go and are left out unless `with_passing`).
func covered_share(with_passing: bool = false) -> float:
	var px := get_viewport().get_visible_rect().size
	var sum := 0.0
	var blocks := block_rects()
	for k: String in blocks:
		if not with_passing and k in ["Calls", "Splits"]:
			continue
		var r: Rect2 = blocks[k]
		sum += r.size.x * r.size.y
	return sum / maxf(px.x * px.y, 1.0)


func _is_shown(c: Control) -> bool:
	if c == null or not c.visible:
		return false
	if c == _calls:
		return _calls_have_content()
	if c == _standings_box:
		return _rows_cap >= 2
	return true


func _calls_have_content() -> bool:
	for c: Control in _calls.get_children():
		if c.visible:
			return true
	return false


func _rect_of(c: Control) -> Rect2:
	var xf := c.get_global_transform()
	return Rect2(xf.origin, c.size * xf.get_scale())


# --- Events ------------------------------------------------------------------------

func _on_skill_mark(_attacker: String, victim: String, on: bool) -> void:
	if race_car != null and race_car.answers_to(victim):
		_marked = on


func _on_skill_used(car_id: String, skill: String) -> void:
	if race_car != null and race_car.answers_to(car_id):
		_skill_id = skill
		_skill_cool = maxf(_skill_cool, 1.0)
		_skill_total = maxf(_skill_total, 1.0)


func _on_skill_ready(car_id: String, skill: String) -> void:
	if race_car != null and race_car.answers_to(car_id):
		_skill_id = skill
		_skill_cool = 0.0


# --- Per frame ----------------------------------------------------------------------

func _process(delta: float) -> void:
	if manager == null:
		return
	_blink += delta
	var state: String = manager.get("state")
	var me := race_car
	var cars: Array = manager.call("ranked")
	var mode: String = manager.get("mode")
	var laps: int = manager.get("laps")
	# A split screen view can change size without a signal reaching here.
	var px := get_viewport().get_visible_rect().size
	if cars.size() != _last_count or px != _arranged_px:
		_last_count = cars.size()
		_arrange()
	_enter_blocks()
	if me != null:
		var place_text := UiScale.ordinal(maxi(me.rank, 1)) if mode != "time_attack" else "Time"
		if _place.text != place_text:
			var up := _place_was != "" and me.rank < int(_place_was) if _place_was.is_valid_int() else false
			_place.text = place_text
			if _place_was != "":
				_tick_place(up)
			_place_was = str(me.rank)
		_of.text = "of %d" % cars.size() if mode != "time_attack" else ""
		var lap_now := mini(me.laps_done + 1, laps)
		var lap_text := ("Lap %d/%d" % [lap_now, laps]) if str(manager.get("layout")) != "sprint" else \
				"%d m to go" % maxi(roundi(float(manager.call("race_length")) - me.d), 0)
		if _lap.text != lap_text:
			_lap.text = lap_text
			if _lap_was != "" and str(manager.get("layout")) != "sprint":
				_tick(_lap)
			_lap_was = lap_text
		var current: float = manager.get("clock") - me.lap_start
		if state in ["Grid", "Countdown", "Loading", "Refused"]:
			current = -1.0
		var race_clock := float(manager.get("clock")) if current >= 0.0 else -1.0
		_times.text = UiScale.format_time(race_clock)
		_update_splits(me, current, laps, delta)
	_fill_standings(cars, me)
	var objective_lines: Array = manager.call("objective_lines", me)
	var objective_text := objective_text_of(objective_lines)
	if _objective.text != objective_text:
		_objective.text = objective_text
		_fit_objective()
	_objective_box.visible = not objective_lines.is_empty()
	if _objective_box.visible and _objective_box.size.y > _objective_box.get_combined_minimum_size().y + 0.5:
		_tighten_objective()
	_update_countdown(state, delta)
	# Warnings for this view's car.
	var flash := int(_blink / 0.3) % 2 == 0
	var wrong_on: bool = me != null and me.wrong_way and manager.call("is_running") and not me.finished
	var warning_on: bool = me != null and bool(manager.call("warning_for", me))
	_fade_call(_wrong_way_box, wrong_on, flash, delta)
	_fade_call(_warning_box, warning_on, flash, delta)
	_fade_call(_mark_box, _marked and not warning_on, flash, delta)
	# Banners.
	_set_banner(state, me, cars, mode)
	_fade_call(_banner_box, not _banner.text.is_empty(), true, delta)
	_skip.visible = state == "Spectate"
	_pause.visible = show_pause and state in ["Racing", "Respawn", "Paused", "Finishing", "Spectate"]
	var wanted := "play" if state == "Paused" else "pause"
	if str(_pause.get_meta("icon_name", "")) != wanted:
		_pause.set_meta("icon_name", wanted)
		_pause.icon = Icons.texture(wanted, 96)
	var spd := 0.0
	if car is RigidBody3D:
		var v := (car as RigidBody3D).linear_velocity
		spd = Vector2(v.x, v.z).length()
	elif car != null and car.has_method("race_velocity"):
		spd = (car.call("race_velocity") as Vector3).length()
	var speed_text := "%d" % roundi(spd * 3.6)
	if _speed.text != speed_text:
		_speed.text = speed_text
		_hold_speed_width()
	var rev: Variant = car.get("rev_ratio") if car != null else null
	var gear: Variant = car.get("gear") if car != null else null
	_rev = float(rev) if rev is float else 0.0
	var gear_text := ("Gear %d" % int(gear)) if gear is int and int(gear) > 0 else ""
	if _gear.text != gear_text:
		_gear.text = gear_text
	if _speed_box.get_combined_minimum_size().x > _speed_box.size.x + 0.5:
		_arrange()
	_revs.queue_redraw()
	_update_skill(delta)
	_update_hold()
	_place_calls()


## The blocks ease in once, when the pre race intro hands over (at once with reduce motion).
func _enter_blocks() -> void:
	var blocks: Array = [_left, _speed_box, charge_slot, _pause, _objective_box]
	if _entered:
		return
	if bool(manager.get("hold_grid")) or str(manager.get("state")) == "Loading":
		for c: Control in blocks:
			c.modulate.a = 0.0
		return
	_entered = true
	if _calm:
		for c: Control in blocks:
			c.modulate.a = 1.0
	else:
		Motion.stagger(blocks, T.SCREEN)


## A figure that changed ticks: a short swell from its left edge.
func _tick(l: Label) -> void:
	if _calm or not l.is_inside_tree():
		return
	l.pivot_offset = Vector2(0.0, l.size.y * 0.5)
	var tw := Motion.tween(l, Tween.EASE_OUT)
	tw.tween_property(l, "scale", Vector2.ONE, T.BASE).from(Vector2(1.08, 1.08))


## A new position slides in (up when gained, down when lost) and flashes the
## accent once; with reduce motion it only flashes.
func _tick_place(gained: bool) -> void:
	if not _place.is_inside_tree():
		return
	var accent := T.TEAL if gained else T.EMBER
	# The flash holds the accent token, then returns (no blend: tokens only).
	_place.add_theme_color_override("font_color", accent)
	var flash := Motion.tween(_place, Tween.EASE_IN_OUT)
	flash.tween_interval(T.SLOW * 2.0)
	flash.tween_callback(func() -> void: _place.add_theme_color_override("font_color", view_colour if _tokens_held.has(get_instance_id()) else T.WHITE))
	if _calm:
		return
	var slide := Motion.tween(_place, Tween.EASE_OUT)
	slide.tween_property(_place, "position:y", 0.0, T.BASE).from(10.0 if gained else -10.0)


## This lap and best lap: shown for SPLIT_HOLD seconds when a sector or a lap
## is crossed (the time at the crossing; after a lap, that lap's time).
func _update_splits(me: RaceCar, current: float, laps: int, delta: float) -> void:
	var length := float(manager.call("race_length"))
	var sprint := str(manager.get("layout")) == "sprint"
	var lap_len := length if sprint else length / maxf(float(laps), 1.0)
	var sector := -1
	if lap_len > 1.0 and current >= 0.0:
		sector = clampi(int(fposmod(me.d, lap_len) / lap_len * SECTORS), 0, SECTORS - 1)
	if me.laps_done != _laps_seen:
		if _laps_seen >= 0 and _cur_prev > 0.0:
			_split_name.text = "Last lap"
			_lap_time.text = UiScale.format_time(_cur_prev)
			_best.text = UiScale.format_time(me.best_lap)
			_split_t = 0.0
		_laps_seen = me.laps_done
		_sector = sector
	elif sector != _sector:
		if _sector >= 0 and sector > _sector and current > 0.0 and not me.finished:
			_split_name.text = "This lap"
			_lap_time.text = UiScale.format_time(current)
			_best.text = UiScale.format_time(me.best_lap)
			_split_t = 0.0
		_sector = sector
	_cur_prev = current
	var a := 0.0
	if _split_t >= 0.0:
		_split_t += delta
		a = clampf(minf(_split_t / T.BASE, (SPLIT_HOLD - _split_t) / T.SLOW + 1.0), 0.0, 1.0)
		if _split_t > SPLIT_HOLD + T.SLOW:
			_split_t = -1.0
	_splits.modulate.a = a
	var show := a > 0.0 and _splits_ok
	if _splits.visible != show:
		_splits.visible = show
		if show:
			_arrange.call_deferred()


## Shows the split block now (tests and captures).
func show_splits(seconds_in: float = 1.0) -> void:
	if _lap_time.text.is_empty() and race_car != null and manager != null:
		_lap_time.text = UiScale.format_time(float(manager.get("clock")) - race_car.lap_start)
		_best.text = UiScale.format_time(race_car.best_lap)
	_split_t = seconds_in


## A call fades in and out in 180 ms; a warning pulses while it holds.
## Fades the display for a crash scene and back; `call_text` shows in the centre call while it lasts.
func set_scene_hold(on: bool, call_text: String = "") -> void:
	_hold = on
	scene_call = call_text if on else ""
	if _skip_hint != null:
		_skip_hint.visible = on


## Real time, not the slowed game clock, so the fade takes the same on screen during slow motion.
func _update_hold() -> void:
	var now := Time.get_ticks_usec()
	var real := clampf(float(now - _hold_tick) / 1000000.0, 0.0, 0.1) if _hold_tick > 0 else 0.0
	_hold_tick = now
	var target := 0.0 if _hold else 1.0
	if is_equal_approx(_hold_a, target):
		return
	_hold_a = move_toward(_hold_a, target, real * 5.0)
	for c: Control in [_cluster, _standings_box, _splits, _objective_box, charge_slot, _speed_box, _pause, _skill, _gadget_slot]:
		if c != null:
			c.modulate.a = _hold_a


func _fade_call(box: Control, on: bool, bright: bool, delta: float) -> void:
	var target := (1.0 if bright else 0.5) if on else 0.0
	var a := move_toward(box.modulate.a, target, delta / FADE)
	box.modulate.a = a
	var show := on or a > 0.01
	if show and not box.visible:
		box.set_meta("stale", true)
	box.visible = show


func _update_countdown(state: String, delta: float) -> void:
	var left: float = manager.call("countdown_left")
	var role := "display"
	if state == "Countdown" or state == "Grid":
		_countdown.text = "%d" % ceili(left) if state == "Countdown" else "Ready"
		role = "display" if state == "Countdown" else "title"
		_ring_share = clampf(left - floorf(left), 0.0, 1.0) if state == "Countdown" else 1.0
		_ring_go = false
		_countdown.add_theme_color_override("font_color", T.WHITE)
		_go_time = 0.8
	elif _go_time > 0.0 and state == "Racing":
		_go_time -= delta
		_countdown.text = "Go"
		_ring_share = 1.0
		_ring_go = true
		_countdown.add_theme_color_override("font_color", T.TEAL)
	else:
		_go_time = 0.0
		_countdown.text = ""
	_set_role(_countdown, role, true)
	var shown := not _countdown.text.is_empty()
	if _count_ring.visible != shown:
		_count_ring.visible = shown
	if shown:
		_count_ring.queue_redraw()


func _draw_ring() -> void:
	var c := _count_ring.size * 0.5
	var r := minf(_count_ring.size.x, _count_ring.size.y) * 0.5 - 2.0
	_count_ring.draw_circle(c, r, PLATE if Glass.opacity() == "solid" else Color(T.NEAR_BLACK, 0.45))
	_count_ring.draw_arc(c, r - 2.0, 0.0, TAU, 64, T.LINE_STRONG, 4.0, true)
	if _ring_share > 0.0:
		var col := T.TEAL if _ring_go else T.WHITE
		_count_ring.draw_arc(c, r - 2.0, -PI * 0.5, -PI * 0.5 + TAU * _ring_share, 64, col, 4.0, true)


## Switches a label to another type role (size, face, capitals) without rebuilding it.
func _set_role(l: Label, role: String, numeric: bool) -> void:
	if str(l.get_meta("role", "")) == role:
		return
	l.set_meta("role", role)
	l.theme_type_variation = Th.TEXT_VARIATIONS[role]
	l.uppercase = T.TYPE[role][3]
	if numeric:
		l.add_theme_font_override("font", Th.role_font(role, true))
	else:
		l.remove_theme_font_override("font")


func _set_banner(state: String, me: RaceCar, cars: Array, mode: String) -> void:
	var text := ""
	var icon := "flag_finish"
	var accent := T.TEAL
	match state:
		"Refused":
			var lines: Array = []
			for r: Dictionary in manager.get("refusals"):
				lines.append(str(r["reason"]))
				if not str(r["loaner"]).is_empty():
					lines.append("Loaner offered: %s" % str(r["loaner"]).capitalize())
			text = "\n".join(lines)
			icon = "warning"
			accent = T.EMBER
		"Paused":
			text = "Paused"
			icon = "pause"
			accent = T.WHITE
		_:
			if me != null:
				if me.eliminated:
					if state in ["Spectate", "Finishing", "Racing"] and not cars.is_empty():
						text = "Spectating %s" % (cars[0] as RaceCar).display_name
						icon = "camera"
					else:
						text = "Eliminated"
						icon = "warning"
						accent = T.EMBER
				elif me.finished and state != "Results":
					text = "Finished %s" % UiScale.ordinal(me.rank) if mode != "time_attack" else "Finished"
				elif me.respawn_hold > 0.0 and me.is_player and (not wreck_scene.is_valid() or bool(wreck_scene.call())):
					text = "Wrecked"
					icon = "warning"
					accent = T.EMBER
				elif me.bot_mark:
					text = "Bot driving"
					icon = "gamepad"
	if not scene_call.is_empty():
		text = scene_call
		icon = "flag_finish"
		accent = T.TEAL
	if _banner.text != text:
		_banner.text = text
	var long := state == "Refused"
	_set_role(_banner, "body" if long else "headline", true)
	if str(_banner_icon.get("icon")) != icon:
		_banner_icon.set("icon", icon)
	Glass.set_accent(_banner_box, accent, 4.0)
	# Every call keeps to the room between the left column and its mirror on the
	# right (icon, bar and padding take 72 dp), so it sits in the centre band.
	var side := _margin() + _left.get_combined_minimum_size().x + T.S2
	var max_w := maxf(root.size.x - 2.0 * side - 72.0, 96.0)
	for l: Label in [_banner, _wrong_way, _warning, _mark]:
		var lw := _text_width(l, max_w)
		if not is_equal_approx(l.custom_minimum_size.x, lw) or not is_equal_approx(l.size.x, lw):
			l.custom_minimum_size.x = lw
			# A wrapped label measures its height at its current width: set it.
			l.size = Vector2(lw, 0.0)


## The width a label needs for its text (the widest line), at most max_w.
func _text_width(l: Label, max_w: float) -> float:
	var font := l.get_theme_font("font")
	var size := l.get_theme_font_size("font_size")
	var text := l.text.to_upper() if l.uppercase else l.text
	if font == null or text.is_empty():
		return 0.0
	var wide := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size).x
	return minf(ceilf(wide) + 2.0, max_w)


func _update_skill(delta: float) -> void:
	var status := {}
	if car != null and car.has_method("skill_status"):
		status = car.call("skill_status")
	elif not _skill_id.is_empty():
		_skill_cool = maxf(_skill_cool - delta, 0.0)
		status = {"id": _skill_id, "ready": _skill_cool <= 0.0, "cooldown_left": _skill_cool, "cooldown": _skill_total}
	var skills_on := race_car == null or race_car.skills_on
	_skill.visible = not _touch_mode and skills_on and not status.is_empty() and not str(status.get("id", "")).is_empty()
	if _skill.visible:
		_skill.set_meta("status", status)
		var words := str(status.get("id", "")).replace("_", " ")
		_skill_label.text = words.substr(0, 1).to_upper() + words.substr(1).to_lower()
		_skill_icon.set("colour", T.WHITE if bool(status.get("ready", false)) else T.TEXT_3)
		_skill.queue_redraw()


## The Skill state: a white ring when ready; a closing ring while cooling down.
func _draw_skill() -> void:
	var status: Dictionary = _skill.get_meta("status", {})
	var c := Vector2(_skill.size.x * 0.5, 23.0)
	var r := 22.0
	_skill.draw_circle(c, r, PLATE if Glass.opacity() == "solid" else Color(T.NEAR_BLACK, 0.45))
	if bool(status.get("ready", false)):
		_skill.draw_arc(c, r - 2.0, 0.0, TAU, 48, T.WHITE, 3.0, true)
	else:
		var total := maxf(float(status.get("cooldown", 1.0)), 0.001)
		var share := 1.0 - clampf(float(status.get("cooldown_left", 0.0)) / total, 0.0, 1.0)
		_skill.draw_arc(c, r - 2.0, 0.0, TAU, 48, T.LINE_STRONG, 3.0, true)
		_skill.draw_arc(c, r - 2.0, -PI * 0.5, -PI * 0.5 + TAU * share, 48, T.TEXT_2, 3.0, true)


func _fill_standings(cars: Array, me: RaceCar) -> void:
	var rows_wanted := _rows_cap
	var rows: Array = []
	if rows_wanted < 2:
		_standings_box.visible = false
		return
	if cars.size() <= rows_wanted:
		rows = cars
	else:
		# The leader, then the rows around this view's car.
		var mine := maxi(cars.find(me), 0)
		var start := clampi(mine - (rows_wanted - 1) / 2, 1, cars.size() - (rows_wanted - 1))
		rows = [cars[0]]
		rows.append_array(cars.slice(start, start + rows_wanted - 1))
	var shown := cars.size() >= 2 and rows_wanted >= 2
	var moved := _standings_box.visible != shown
	_standings_box.visible = shown
	for i in STANDINGS_ROWS:
		var row: Dictionary = _rows[i]
		var box: Control = row["box"]
		var on := not (i >= rows.size() or cars.size() < 2 or i >= rows_wanted)
		moved = moved or box.visible != on
		box.visible = on
		if not on:
			row["sig"] = "?"
			continue
		var c: RaceCar = rows[i]
		var mine_row := c == me
		var sig := "%d|%s|%s|%s|%s|%s|%s|%s|%s" % [c.rank, c.display_name, c.level, str(c.tags), c.bot_mark, c.eliminated,
				c.finished, c.warned, "%s%s" % [mine_row, _pips_on]]
		if sig == str(row["sig"]):
			continue
		row["sig"] = sig
		(box as PanelContainer).add_theme_stylebox_override("panel", _row_style(mine_row))
		var rank: Label = row["rank"]
		var name: Label = row["name"]
		rank.text = str(c.rank)
		name.text = c.display_name
		# White ink throughout (a translucent ink loses its edge over a bright
		# frame): your row stands out by weight and its highlight instead.
		var ink := T.WHITE
		if c.warned and not c.eliminated:
			ink = T.EMBER
		name.add_theme_color_override("font_color", ink)
		rank.add_theme_color_override("font_color", ink)
		_set_role(name, "label_strong" if mine_row else "label", false)
		var pips: Control = row["pips"]
		var level_index := LEVEL_ORDER.find(c.level)
		pips.visible = level_index >= 0 and _pips_on
		if pips.visible:
			(pips as ColorRect).color = T.level_colour(c.level)
		var extra: HBoxContainer = row["extra"]
		for old in extra.get_children():
			extra.remove_child(old)
			old.queue_free()
		for tag: String in c.tags:
			extra.add_child(Style.tag(tag.capitalize(), T.EMBER if tag in ["target", "boss"] else T.WHITE))
		if c.bot_mark:
			extra.add_child(Style.tag("Bot", T.TEAL))
		if c.eliminated:
			var out := Style.text("Out", "caption", T.WHITE)
			Glass.halo(out, _halo_strength)
			extra.add_child(out)
		elif c.finished:
			extra.add_child(Style.icon("flag_finish", 16, T.TEAL))
		elif c.warned:
			extra.add_child(Style.icon("warning", 16, T.EMBER))
	if moved:
		_standings_list.notification(Container.NOTIFICATION_SORT_CHILDREN)
		_stack_left()


# --- Layout --------------------------------------------------------------------------

func _margin() -> float:
	var w := root.size.x
	var h := root.size.y
	return 24.0 if minf(w, h) < 600.0 else float(Style.safe_margin(w))


## The halo keeps at least HALO_MIN_PX screen pixels of outline: on a low
## density screen (few pixels per dp) it grows, so small text keeps its edge.
func _halo_for(px_per_layout_unit: float) -> void:
	var strength := maxf(1.0, HALO_MIN_PX / (T.HUD_HALO_DP * maxf(px_per_layout_unit, 0.01)))
	if not is_equal_approx(strength, _halo_strength):
		_halo_strength = strength
		Glass.halo_tree(root, strength)


## Makes the fonts draw at the size they are shown (the root is scaled, so
## without this glyphs are drawn small and stretched soft).
func _text_sharpness(px_per_layout_unit: float) -> void:
	var px := maxf(px_per_layout_unit, 1.0)
	for role: String in T.TYPE:
		for numeric: bool in [false, true]:
			var f := Th.role_font(role, numeric)
			if f is FontVariation and (f as FontVariation).base_font is FontFile:
				var file := (f as FontVariation).base_font as FontFile
				if not is_equal_approx(file.oversampling, px):
					file.oversampling = px


func _place_calls() -> void:
	var m := _margin()
	var w := root.size.x
	# Sizes measured while a call was hidden go stale: measure the shown ones again.
	for c: Control in _calls.get_children():
		if c.visible and c.size.y > c.get_combined_minimum_size().y + 0.5 or (c.visible and c.has_meta("stale")):
			c.remove_meta("stale")
			for l: Node in c.find_children("*", "Label", true, false):
				(l as Label).size = Vector2((l as Label).size.x, 0.0)
				(l as Label).update_minimum_size()
			c.update_minimum_size()
			c.reset_size()
	_calls.update_minimum_size()
	var cs := _calls.get_combined_minimum_size()
	if _calls.size != cs:
		_calls.size = cs
	var x := (w - cs.x) * 0.5
	var top := m + float(T.TAP_MIN) + T.S2
	# Under the pause button, then down past anything it would cover.
	var blocks: Array = [Rect2(_left.position, _left.get_combined_minimum_size())]
	if _splits.visible:
		blocks.append(Rect2(_splits.position, _splits.size))
	if _objective_box.visible:
		blocks.append(Rect2(_objective_box.position, _objective_box.size))
	for c: Control in [_speed_box, charge_slot, _skill, _gadget_slot]:
		if c.visible:
			blocks.append(Rect2(c.position, c.size))
	for i in 4:
		var moved := false
		for b: Rect2 in blocks:
			if Rect2(Vector2(x, top), cs).grow(T.S1).intersects(b):
				top = b.end.y + T.S2
				moved = true
		if not moved:
			break
	# Calls stay in the upper band: above 40% of the view where they fit.
	var h := root.size.y
	var capped := minf(top, maxf(h * 0.4 - cs.y, m + float(T.TAP_MIN) + T.S2))
	var clash := false
	for b: Rect2 in blocks:
		clash = clash or Rect2(Vector2(x, capped), cs).grow(T.S1).intersects(b)
	if not clash:
		top = capped
	_calls.position = Vector2(x, clampf(top, m, maxf(h - m - cs.y, m)))
	# The countdown ring never overlaps a call: it moves down below them.
	if _count_ring.visible and _calls_have_content():
		var ring_y := h * 0.47 - _count_ring.size.y * 0.5
		_count_ring.position.y = maxf(ring_y, _calls.position.y + cs.y + T.S2)
	elif _count_ring.visible:
		_count_ring.position.y = h * 0.47 - _count_ring.size.y * 0.5


## The left column (the place block, then the standings) shows as much as
## fits above `limit` (the dash's top where the dash sits under the column,
## else the bottom margin): four standings rows, then fewer, then none.
func _fit_left(h: float, m: float, limit_for: Callable) -> void:
	var cars_now := maxi(_last_count, 0)
	var block := _cluster.get_combined_minimum_size()
	# Four rows at most in a race: the leader, the cars either side of yours, and yours.
	var options: Array = [4, 3, 2, 0]
	for i in options.size():
		var rows: int = mini(int(options[i]), cars_now) if cars_now > 0 else int(options[i])
		var rows_h := (4.0 + rows * ROW_H) if rows >= 2 else 0.0
		var col_w := maxf(block.x, ROWS_W if rows >= 2 else 0.0)
		var col_h := block.y + ((T.S1 + rows_h) if rows >= 2 else 0.0)
		var limit: float = limit_for.call(_ml + col_w)
		# The column never runs into the clear zone either.
		var zone := _clear_zone(root.size.x, h)
		if _ml + col_w > zone.position.x:
			limit = minf(limit, zone.position.y - T.S2)
		if m + col_h <= minf(limit, h - m) or i == options.size() - 1:
			_rows_cap = rows if rows >= 2 else 0
			_pips_on = true
			_standings_box.custom_minimum_size = Vector2(ROWS_W if rows >= 2 else 0.0, 0)
			_standings_box.visible = _rows_cap >= 2 and cars_now >= 2
			return


## The left column laid out now (the place block, the standings under it), as
## its container would at the frame's end: the blocks are read in place.
func _stack_left() -> void:
	var block := _cluster.get_combined_minimum_size()
	_cluster.position = Vector2.ZERO
	_cluster.size = block
	if _standings_box.visible:
		_standings_box.reset_size()
		_standings_box.position = Vector2(0.0, block.y + T.S1)
	_left.reset_size()


## True when r is inside the margins and touches none of the rects in avoid.
func _fits(r: Rect2, w: float, h: float, m: float, avoid: Array) -> bool:
	if r.position.x < _ml - 0.5 or r.position.y < m - 0.5 or r.end.x > w - _mr + 0.5 or r.end.y > h - m + 0.5:
		return false
	for a: Rect2 in avoid:
		if a.size.x > 0.0 and r.intersects(a):
			return false
	return true


## The device's safe area insets [l, t, r, b] in layout units (zero off phones).
func _insets_units() -> Array:
	if safe_override.size() == 4:
		return safe_override
	if not OS.has_feature("mobile"):
		return [0.0, 0.0, 0.0, 0.0]
	var screen := Vector2(DisplayServer.screen_get_size())
	var safe := Rect2(DisplayServer.get_display_safe_area())
	var px := get_viewport().get_visible_rect().size
	if screen.x <= 0.0 or safe.size.x <= 0.0 or px.x <= 0.0:
		return [0.0, 0.0, 0.0, 0.0]
	# Screen pixels to layout units.
	var k := px.x / screen.x / maxf(ui_scale, 0.01)
	return [safe.position.x * k, safe.position.y * k, (screen.x - safe.end.x) * k, (screen.y - safe.end.y) * k]


## The clear zone in layout units for a view of w x h.
static func _clear_zone(w: float, h: float) -> Rect2:
	return Rect2(w * CLEAR_ZONE.position.x, h * CLEAR_ZONE.position.y, w * CLEAR_ZONE.size.x, h * CLEAR_ZONE.size.y)


## True in a story race (its radio strip draws at the top centre).
func _story_race() -> bool:
	if manager == null or not is_instance_valid(manager):
		return false
	var cfg: Variant = manager.get("config")
	return cfg is Dictionary and str((cfg as Dictionary).get("event_type", "")) == "story"


## Where the story radio strip draws (ui/story/radio_strip.gd's own sums).
static func _radio_rect(w: float) -> Rect2:
	var rw := minf(RADIO_WIDTH, maxf(w * 0.4, w - 2.0 * T.SAFE_PHONE if w < 500.0 else 0.0))
	return Rect2(roundf((w - rw) * 0.5), RADIO_TOP, rw, RADIO_HEIGHT)


## The touch buttons in layout units (all of them, as if the car had a skill and Unleash).
func _touch_rects() -> Array:
	var out: Array = []
	if not _touch_mode:
		return out
	var vp := get_viewport()
	var d := maxf(per_dp, 0.01)
	var view_dp := vp.get_visible_rect().size / d
	var ins: Array = _insets_units().map(func(v: Variant) -> float: return float(v) * ui_scale / d)
	var rects: Dictionary = TouchControls.layout_dp(view_dp, ins, {"skill": true, "unleash": true, "throttle": true})
	for r: Rect2 in rects.values():
		out.append(Rect2(r.position * d / ui_scale, r.size * d / ui_scale))
	return out


## Objective lines as the display shows them: sentence case whatever case they
## arrive in, the allowed proper nouns (quality/allow.json) keeping their capitals.
static func objective_text_of(lines: Array) -> String:
	var out: Array = []
	for line: Variant in lines:
		out.append(sentence_case(str(line)))
	return "\n".join(out)


static func sentence_case(text: String) -> String:
	var t := text.strip_edges()
	while t.contains("  "):
		t = t.replace("  ", " ")
	if t.is_empty():
		return t
	t = t.to_lower()
	for noun: String in _proper_nouns():
		var re := RegEx.create_from_string("(?i)\\b" + _escape(noun) + "\\b")
		t = re.sub(t, noun, true)
	return t.substr(0, 1).to_upper() + t.substr(1)


static func _escape(s: String) -> String:
	var out := ""
	for ch in s:
		out += ("\\" + ch) if ".^$*+?()[]{}|\\".contains(ch) else ch
	return out


static func _proper_nouns() -> Array:
	if _nouns.is_empty():
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(ALLOW_JSON)) if FileAccess.file_exists(ALLOW_JSON) else null
		var list: Array = (d as Dictionary).get("proper_nouns", []) if d is Dictionary else []
		# Longest first, so "Saltline Causeway" wins over "Saltline".
		list = list.duplicate()
		list.sort_custom(func(a: Variant, b: Variant) -> bool: return str(a).length() > str(b).length())
		_nouns = list if not list.is_empty() else ["Unleashed"]
	return _nouns


## The objective plate's size from its label, measured now.
func _objective_box_size() -> Vector2:
	var sb := _objective_box.get_theme_stylebox("panel")
	var pad := sb.get_minimum_size() if sb != null else Vector2.ZERO
	var lm := _objective.get_minimum_size()
	return Vector2(maxf(_objective.custom_minimum_size.x, lm.x), lm.y) + pad


## Wrapped lines settle a frame late: keep the plate tight to them.
func _tighten_objective() -> void:
	if _objective_box == null or not is_instance_valid(_objective_box):
		return
	_objective_box.size = Vector2(_objective_box.size.x, 0.0)
	_objective_box.size = _objective_box.get_combined_minimum_size()
	_objective_box.position = Vector2(_right_edge - _objective_box.size.x, _objective_top)


## Fits the objective to its text: as wide as its longest line, never wider
## than the room top right, wrapped between words.
func _fit_objective() -> void:
	if _objective == null or root == null:
		return
	var widest := _text_width(_objective, _objective_w)
	# Never narrower than the longest word, so nothing breaks inside a word.
	var word_w := 0.0
	for word: String in _objective.text.replace("\n", " ").split(" ", false):
		var font := _objective.get_theme_font("font")
		if font != null:
			word_w = maxf(word_w, font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1.0, _objective.get_theme_font_size("font_size")).x + 2.0)
	_objective.custom_minimum_size.x = clampf(maxf(widest, minf(word_w, _objective_w)), 0.0, _objective_w)
	# A wrapped label measures its height at its current width: give it the
	# new width first, so the plate fits the lines it really has.
	_objective.size = Vector2(_objective.custom_minimum_size.x, 0.0)
	# Measured now (a container's own minimum size updates a frame late).
	_objective_box.size = _objective_box_size()
	_tighten_objective.call_deferred()
	_objective_box.position = Vector2(_right_edge - _objective_box.size.x, _objective_top)


## The speed figure keeps the width of three digits, so the dash never grows past
## the edge it was laid out against when the speed passes 99 or 199.
func _hold_speed_width() -> void:
	var font := _speed.get_theme_font("font")
	var fs := _speed.get_theme_font_size("font_size")
	if font == null:
		return
	var three := font.get_string_size("888", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	if three > _speed.custom_minimum_size.x:
		_speed.custom_minimum_size.x = ceilf(three)


func _arrange() -> void:
	if root == null or not is_inside_tree():
		return
	var vp := get_viewport()
	if vp == null:
		return
	var pixels := vp.get_visible_rect().size
	if pixels.x <= 0.0 or pixels.y <= 0.0:
		return
	per_dp = UiScale.px_per_dp(vp)
	ui_scale = UiScale.scale_for(vp)
	root.scale = Vector2(ui_scale, ui_scale)
	_text_sharpness(ui_scale * UiScale.screen_px_per_unit(vp))
	_halo_for(ui_scale * UiScale.screen_px_per_unit(vp))
	var w := pixels.x / ui_scale
	var h := pixels.y / ui_scale
	root.size = Vector2(w, h)
	compact = h < COMPACT_H or w < COMPACT_W
	var m := _margin()
	var bar := float(T.TAP_MIN)
	var zone := _clear_zone(w, h)
	# The story radio line shows only in story races (one player, full view).
	var radio := _radio_rect(w) if _story_race() else Rect2()
	var touch := _touch_rects()
	# Left and right margins also keep clear of a camera cut out (safe area).
	var ins := _insets_units()
	_ml = maxf(m, float(ins[0]))
	_mr = maxf(m, float(ins[2]))
	var ml := _ml
	_right_edge = w - _mr - (bar + T.S3 if _touch_mode else 0.0)
	# Top centre: pause (top right when the column leaves no room).
	var pause_x := w * 0.5 - bar * 0.5
	var pause_right := ml + 156.0 + T.S2 > pause_x
	if pause_right:
		pause_x = _right_edge - bar
	_pause.position = Vector2(pause_x, m)
	var pause_rect := Rect2(_pause.position, Vector2(bar, bar)) if show_pause else Rect2()
	# Top right: the objective, clear of the radio line (top centre) and the pause button.
	var top_y := m + (bar + T.S2 if pause_right else 0.0)
	var left_bound := maxf((radio.end.x + T.S3) if radio.size.x > 0.0 else 0.0, w * 0.5)
	# The label's width: the room less the plate's padding and edge.
	var plate_pad := 2.0 * T.S3 + 2.0 * T.BORDER
	# Where it may go, best first: beside the radio line, then under it (a
	# tall narrow view); the first that keeps off the car and the radio wins.
	var beside := _right_edge - left_bound - plate_pad
	var under := _right_edge - (ml + 156.0 + T.S3) - plate_pad
	var spots: Array = []
	# Where the radio line spans the whole view it cannot be kept clear of the
	# place block anyway: the dash then does not try to avoid it.
	var radio_for_dash := radio if radio.size.x < w - 2.0 * m - 1.0 else Rect2()
	if beside >= OBJECTIVE_MIN:
		spots.append([beside, top_y])
	spots.append([under, maxf(top_y, radio.end.y + T.S2)])
	if beside >= 72.0:
		spots.append([beside, top_y])
	# Under the radio line, right of the car: where beside it the lines would wrap.
	if radio.size.x > 0.0:
		spots.insert(1, [_right_edge - zone.end.x - T.S2 - plate_pad, maxf(top_y, radio.end.y + T.S2)])
	var objective_placed := false
	var lines_wanted := _objective.text.count("\n") + 1
	# First a spot where every line stays one line, then any spot that is clear.
	for pass_ in 2:
		for spot: Array in spots:
			if float(spot[0]) < 72.0:
				continue
			_objective_w = minf(OBJECTIVE_MAX, float(spot[0]))
			_objective_top = float(spot[1])
			_fit_objective()
			var r := Rect2(_objective_box.position, _objective_box_size())
			var tidy := pass_ == 1 or _objective.get_line_count() <= lines_wanted
			if _objective.text.is_empty() or (tidy and r.end.y <= h - m and not r.intersects(zone) and not (radio.size.x > 0.0 and r.intersects(radio))):
				objective_placed = true
				break
		if objective_placed:
			break
	var obj_rect := Rect2(_objective_box.position, _objective_box_size())
	if _objective.text.is_empty() or not objective_placed:
		# Nowhere clear (a very narrow view): the dash goes first, the objective under it.
		obj_rect = Rect2()
	_unit.visible = true
	# A small view takes the speed, the place and the lap lines a size down,
	# so the place block and the dash fit beside the car.
	_set_role(_speed, "headline" if compact else "display", true)
	_set_role(_place, "headline" if compact else "display", true)
	for l: Label in [_lap, _times]:
		_set_role(l, "label_strong", true)
	_speed.custom_minimum_size.x = 0.0 if compact else 66.0
	_hold_speed_width()
	_speed_box.reset_size()
	var sp := _speed_box.size
	# The place block at its smallest (no lap time grid): the dash may sit under it.
	var place_min := _cluster.get_combined_minimum_size()
	var left_min := Rect2(ml, m, place_min.x, place_min.y)
	var avoid: Array = [zone, left_min]
	if obj_rect.size.y > 0.0:
		avoid.append(obj_rect)
	if show_pause:
		avoid.append(pause_rect)
	for t: Rect2 in touch:
		avoid.append(t.grow(T.S1))
	# The dash (speed over the Charge meter): the meter as wide as the display
	# allows, narrower when only the band beside the clear zone is free.
	# [width, words under the cells]: the last, for the smallest views, keeps the cells alone.
	# The meter runs under the speed figure, as wide as it.
	var widths: Array = [[maxf(sp.x, 120.0), true], [120.0, true], [96.0, false]]
	var chosen: Array = []
	var slot := CHARGE_SLOT_SIZE
	var dash_w := 0.0
	var dash_h := 0.0
	var form := "stack"
	var gap := float(T.S2)
	for wv: Array in widths:
		var meter_w: float = wv[0]
		gap = float(T.S2) if bool(wv[1]) else float(T.S1)
		if charge_meter != null:
			charge_meter.call("set_words", bool(wv[1]))
			charge_meter.call("set_width", minf(meter_w, w - 2.0 * m))
			slot = charge_meter.size
		# Speed over the meter, or (a tall narrow view) speed beside it.
		for f: String in ["stack", "row"]:
			form = f
			dash_w = maxf(slot.x, sp.x) if f == "stack" else sp.x + gap + slot.x
			dash_h = (sp.y + gap + slot.y) if f == "stack" else maxf(sp.y, slot.y)
			var places: Array = []
			if not _touch_mode:
				places.append(["bottom_right", Vector2(_right_edge - dash_w, h - m - dash_h)])
			else:
				var top_touch := h - m
				for r: Rect2 in touch:
					if r.end.x > w * 0.5:
						top_touch = minf(top_touch, r.position.y)
				places.append(["above_touch", Vector2(w - _mr - dash_w, top_touch - T.S3 - dash_h)])
			places.append(["top_right", Vector2(_right_edge - dash_w, (obj_rect.end.y + T.S2) if obj_rect.size.y > 0.0 else top_y)])
			places.append(["top_right", Vector2(_right_edge - dash_w, maxf(obj_rect.end.y, radio.end.y) + T.S2)])
			places.append(["top_left", Vector2(left_min.end.x + T.S3, m)])
			# A tall narrow view: under the place block (the standings give way).
			places.append(["under_place", Vector2(ml, left_min.end.y + T.S2)])
			places.append(["under_place", Vector2(ml, maxf(left_min.end.y, obj_rect.end.y) + T.S2)])
			if not _touch_mode:
				places.append(["bottom_left", Vector2(ml, h - m - dash_h)])
			for pl: Array in places:
				var r := Rect2(pl[1], Vector2(dash_w, dash_h))
				if _fits(r, w, h, m, avoid) and not (radio_for_dash.size.x > 0.0 and r.intersects(radio_for_dash)):
					chosen = pl
					break
			if not chosen.is_empty():
				break
		if not chosen.is_empty():
			break
	if chosen.is_empty():
		form = "stack"
		gap = T.S2
		if charge_meter != null:
			charge_meter.call("set_words", true)
			slot = charge_meter.size
		dash_w = maxf(slot.x, sp.x)
		dash_h = sp.y + T.S2 + slot.y
		chosen = ["bottom_right" if not _touch_mode else "above_touch", Vector2(_right_edge - dash_w, h - m - dash_h)]
	dash_place = str(chosen[0])
	var origin: Vector2 = chosen[1]
	if form == "stack":
		_speed_box.position = Vector2(origin.x + dash_w - sp.x, origin.y)
		charge_slot.position = Vector2(origin.x + dash_w - slot.x, origin.y + sp.y + gap)
	else:
		_speed_box.position = Vector2(origin.x, origin.y + (dash_h - sp.y) * 0.5)
		charge_slot.position = Vector2(origin.x + sp.x + gap, origin.y + (dash_h - slot.y) * 0.5)
	charge_slot.scale = Vector2.ONE
	charge_slot.size = slot
	if charge_meter != null:
		charge_meter.position = Vector2.ZERO
	if _slot_hint != null:
		_slot_hint.position = Vector2.ZERO
		_slot_hint.size = slot
	var dash := Rect2(origin, Vector2(dash_w, dash_h))
	if not objective_placed and not _objective.text.is_empty():
		_objective_w = minf(OBJECTIVE_MAX, _right_edge - ml - plate_pad)
		var below := left_min.end.y
		if dash.position.x < m + left_min.size.x and dash.position.y < h * 0.5:
			below = maxf(below, dash.end.y)
		_objective_top = below + T.S2
		_fit_objective()
		obj_rect = Rect2(_objective_box.position, _objective_box_size())
	# The Skill ring (not with touch controls: the Skill button has its own ring):
	# above the dash, beside it, or in the bottom left corner.
	_skill.size = SKILL_SIZE
	var sk := SKILL_SIZE
	var skill_places: Array = [Vector2(dash.position.x - sk.x - T.S2, dash.end.y - sk.y),
			Vector2(dash.end.x - sk.x, dash.position.y - sk.y - T.S2), Vector2(ml, h - m - sk.y),
			Vector2(dash.end.x - sk.x, dash.end.y + T.S2)]
	_skill.position = skill_places[0]
	for sp_pos: Vector2 in skill_places:
		var r := Rect2(sp_pos, _skill.size)
		if _fits(r, w, h, m, avoid + [dash, obj_rect]) and not (radio_for_dash.size.x > 0.0 and r.intersects(radio_for_dash)):
			_skill.position = sp_pos
			break
	var skill_rect := Rect2(_skill.position, _skill.size) if not _touch_mode else Rect2()
	# The gadget slot draws in screen dp; this layout is in dp already, so undo its own scale and give it
	# a place of its own: beside the Skill ring, above it, or in a corner; never over another block.
	_gadget_slot.call("_layout")
	var bd := float(_gadget_slot.call("button_dp"))
	var gs := Vector2(bd, bd + 18.0)
	_gadget_slot.scale = Vector2(gs.x / maxf(_gadget_slot.size.x, 1.0), gs.y / maxf(_gadget_slot.size.y, 1.0))
	var gadget_avoid: Array = avoid + [dash, obj_rect, skill_rect]
	var gadget_places: Array = [Vector2(_skill.position.x - gs.x - T.S2, _skill.position.y),
			Vector2(_skill.position.x, _skill.position.y - gs.y - T.S2),
			Vector2(_skill.position.x - gs.x - T.S2, _skill.position.y - gs.y - T.S2),
			Vector2(dash.end.x - gs.x, dash.position.y - gs.y - T.S2),
			Vector2(dash.end.x + T.S2, dash.end.y - gs.y), Vector2(dash.position.x - gs.x - T.S2, dash.end.y - gs.y),
			Vector2(w - _mr - gs.x, h - m - gs.y), Vector2(_ml, h - m - gs.y),
			Vector2(w - _mr - gs.x, h * 0.5 - gs.y * 0.5), Vector2(_ml, h * 0.5 - gs.y * 0.5)]
	_gadget_slot.position = gadget_places[0]
	for gp: Vector2 in gadget_places:
		if _fits(Rect2(gp, gs), w, h, m, gadget_avoid):
			_gadget_slot.position = gp
			break
	var gadget_rect := Rect2(_gadget_slot.position, gs) if _gadget_slot.visible else Rect2()
	_skill_icon.position = Vector2(_skill.size.x * 0.5 - 12.0, 11.0)
	_skill_label.position = Vector2(0.0, 47.0)
	_skill_label.size = Vector2(sk.x, 17.0)
	# Top left: the cluster (place, lap, times) and the standings under it.
	_fit_left(h, m, func(right_x: float) -> float:
		var lim := h - m
		for b: Rect2 in [dash, skill_rect, obj_rect, gadget_rect]:
			if b.size.x <= 0.0 or b.position.x >= right_x + T.S2:
				continue
			# The block is beside or under the column: the column stops above it,
			# or, beside it at the top, keeps to the place block alone.
			lim = minf(lim, b.position.y - T.S2 if b.position.y > left_min.end.y else left_min.end.y + 1.0)
		for t: Rect2 in touch:
			if t.position.x < right_x + T.S2:
				lim = minf(lim, t.position.y - T.S2)
		return lim)
	_left.position = Vector2(ml, m)
	_stack_left()
	# This lap and best lap: beside the place block, else under the column.
	_splits.reset_size()
	var ss := _splits.get_combined_minimum_size()
	var col_rect := Rect2(_left.position, _left.get_combined_minimum_size())
	var split_avoid: Array = avoid + [dash, skill_rect, obj_rect, col_rect]
	_splits_ok = false
	for pos: Vector2 in [Vector2(ml + place_min.x + T.S2, m), Vector2(ml, col_rect.end.y + T.S1)]:
		var sr := Rect2(pos, ss)
		if _fits(sr, w, h, m, split_avoid) and not (radio.size.x > 0.0 and sr.intersects(radio)):
			_splits.position = pos
			_splits.size = ss
			_splits_ok = true
			break
	if not _splits_ok:
		_splits.visible = false
	# Centre: the countdown ring.
	# A phone held sideways (under T.SHORT_HEIGHT dp at its real dp size, not a big
	# window scaled up): the ring a step smaller, so it covers less of the road
	# ahead; its figure keeps its size.
	var sideways := h < T.SHORT_HEIGHT and ui_scale <= per_dp * 1.01
	var ring := 80.0 if compact else (88.0 if sideways else 104.0)
	_count_ring.size = Vector2(ring, ring)
	_count_ring.position = Vector2((w - ring) * 0.5, h * 0.47 - ring * 0.5)
	_arranged_w = w
	_arranged_h = h
	_arranged_px = pixels
	_place_calls()


## The dash and every block outside the short centre calls, for the clear zone check.
func clear_zone_rect() -> Rect2:
	var xf := root.get_global_transform()
	var z := _clear_zone(root.size.x, root.size.y)
	return Rect2(xf * z.position, z.size * xf.get_scale())
