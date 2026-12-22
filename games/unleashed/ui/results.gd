extends CanvasLayer
## The results screen, on the game's style system: the player's place (or
## Knockout fate, or Time attack medal), the winner line, stars, the rewards
## counted up with their icons, the full order with times and best laps, and
## three buttons: Restart, Next and Menu. Emits chosen("restart" | "next" |
## "menu") once. Next is the one primary (ember) action.
## Below the title: the mission's outcome (story), the Underdog bonus, the
## loaner rate, the mastery the car gained, unlock progress lines and the Time
## attack board (Pure pays medals; Open keeps a time only).
## Laid out in dp (race/ui_scale.gd): text 12 dp and up, buttons 56 dp tall.
## Wide screens put the summary and the order side by side; narrow ones stack
## them. Works by touch, mouse, keys and gamepad (the buttons take focus).
## Numbers use tabular figures, capitals come from the style, colours are tokens.

signal chosen(choice: String)

const UiScale := preload("res://games/unleashed/race/ui_scale.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const Style := preload("res://games/unleashed/style/style.gd")
const Th := preload("res://games/unleashed/style/theme.gd")
const Icons := preload("res://games/unleashed/style/icons.gd")
const Motion := preload("res://games/unleashed/style/motion.gd")

## Medal ink: bronze is slate, silver is white, gold is the level gold token.
const MEDAL_COLOURS := {"bronze": T.LEVEL_COMMON, "silver": T.WHITE, "gold": T.LEVEL_LEGENDARY, "unleashed": T.TEAL}
const MODE_NAMES := {"circuit": "Circuit", "knockout": "Knockout", "time_attack": "Time attack"}
const WIDE_FROM := 640.0
const SUMMARY_W := 200.0
const COLUMNS := [24.0, 0.0, 64.0, 64.0]

var results := {}
var root: Control
var ui_scale := 1.0
var per_dp := 1.0
var buttons: Dictionary = {}

var _dim: ColorRect
var _centre: CenterContainer
var _panel: PanelContainer
var _frame: VBoxContainer
var _scroll: ScrollContainer
var _body: BoxContainer
var _summary: VBoxContainer
var _subtitle: Label
var _title: Label
var _winner_row: HBoxContainer
var _winner: Label
var _stars: Control
var _extra: VBoxContainer
var _detail: VBoxContainer
var _table: VBoxContainer
var _rows: VBoxContainer
var _bar: HFlowContainer
var _done := false
var _wide := true
var _row_count := 1
var _count_tween: Tween
var _short := false
var _winner_base := ""
var _winner_time := ""
## True once the reward lines were moved down to scroll with the order.
var _extras_scroll := false


func _ready() -> void:
	layer = 30
	visible = false
	root = Control.new()
	root.name = "Results"
	Style.adopt(root)
	add_child(root)
	_dim = ColorRect.new()
	_dim.color = T.SCRIM
	root.add_child(_dim)
	_centre = CenterContainer.new()
	_centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_centre)
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", Th.pad(Th.flat(T.SURFACE_1, T.RADIUS, T.LINE_STRONG, T.BORDER), T.S4, T.S4))
	_centre.add_child(_panel)
	_frame = Style.stack(T.S4)
	_panel.add_child(_frame)
	_body = BoxContainer.new()
	_body.add_theme_constant_override("separation", T.S3)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_frame.add_child(_body)
	_summary = Style.stack(T.S2)
	_body.add_child(_summary)
	_subtitle = Style.number("", "overline", T.TEXT_2)
	_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_summary.add_child(_subtitle)
	_title = Style.text("", "display", T.WHITE)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_summary.add_child(_title)
	_winner_row = Style.row(T.S2)
	_winner_row.name = "Winner"
	_winner_row.add_child(Style.icon("trophy", T.ICON, T.TEXT_2))
	_winner = Style.number("", "body_strong", T.TEXT)
	_winner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_winner.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_winner_row.add_child(_winner)
	_summary.add_child(_winner_row)
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", T.S1)
	flow.add_theme_constant_override("v_separation", T.S2)
	_stars = flow
	_summary.add_child(_stars)
	_extra = Style.stack(T.S1)
	_extra.name = "Rewards"
	_summary.add_child(_extra)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(_scroll)
	_detail = Style.stack(T.S4)
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_detail)
	_table = Style.stack(T.S2)
	_table.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail.add_child(_table)
	_rows = Style.stack(0)
	_table.add_child(_rows)
	_bar = HFlowContainer.new()
	_bar.alignment = FlowContainer.ALIGNMENT_END
	_bar.add_theme_constant_override("h_separation", T.S2)
	_bar.add_theme_constant_override("v_separation", T.S2)
	_frame.add_child(_bar)
	for spec: Array in [["menu", "Menu", "ghost", "home"], ["restart", "Restart", "secondary", "restart"],
			["next", "Next", "primary", "forward"]]:
		var b := Style.button(spec[1], spec[2], spec[3], true)
		b.name = spec[1]
		b.set_meta("icon_name", spec[3])
		var choice: String = spec[0]
		b.pressed.connect(func() -> void: press(choice))
		_bar.add_child(b)
		buttons[choice] = b
	get_viewport().size_changed.connect(_arrange)
	_arrange()


func _exit_tree() -> void:
	var vp := get_viewport()
	if vp != null and vp.size_changed.is_connected(_arrange):
		vp.size_changed.disconnect(_arrange)


func show_results(race_results: Dictionary) -> void:
	results = race_results
	_done = false
	_extras_scroll = false
	var mode := str(results.get("mode", "circuit"))
	var place := int(results.get("place", 0))
	var grid := int(results.get("grid", 1))
	var lap_count := int(results.get("laps", 0))
	var sprint := str(results.get("layout", "")) == "sprint"
	var length := "Sprint" if sprint else "%d %s" % [lap_count, "lap" if lap_count == 1 else "laps"]
	_subtitle.text = "%s · %s · %s" % [MODE_NAMES.get(mode, mode), str(results.get("difficulty", "")).capitalize(), length]
	_clear(_stars)
	_title.add_theme_color_override("font_color", T.WHITE)
	var title := ""
	match mode:
		"time_attack":
			var medal := str(results.get("medal", ""))
			title = ("%s medal" % medal.capitalize()) if not medal.is_empty() else "No medal"
			if not medal.is_empty():
				_title.add_theme_color_override("font_color", MEDAL_COLOURS.get(medal, T.WHITE))
			var times: Dictionary = results.get("medal_times", {})
			for m: String in ["bronze", "silver", "gold", "unleashed"]:
				if times.has(m):
					_stars.add_child(_medal_cell(m, float(times[m]), m == medal))
		"knockout":
			title = "Winner" if place == 1 else ("Knocked out · %s" % UiScale.ordinal(place))
		_:
			title = "%s of %d" % [UiScale.ordinal(place), grid]
			var stars: Array = results.get("stars", [])
			for got: bool in stars:
				var s := Style.icon("star", T.ICON, T.WHITE if got else T.TEXT_3)
				s.set_meta("earned", got)
				_stars.add_child(s)
	var mission: Dictionary = results.get("mission", {})
	if not mission.is_empty():
		var st := str(mission.get("state", ""))
		title = {"won": "Mission complete", "failed": "Mission failed", "heat_won": "Heat won",
				"heat_lost": "Heat lost"}.get(st, "Mission over")
		_title.add_theme_color_override("font_color", T.TEAL if st in ["won", "heat_won"] else T.WHITE)
	_title.text = title
	var role := "display" if title.length() <= 8 else ("headline" if title.length() <= 13 else "title")
	_title.theme_type_variation = Th.TEXT_VARIATIONS[role]
	_title.uppercase = T.TYPE[role][3]
	_title.add_theme_font_override("font", Th.role_font(role, true))
	_stars.visible = _stars.get_child_count() > 0
	_show_winner()
	_fill_rewards()
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	_row_count = (results.get("rows", []) as Array).size() + 1
	_rows.add_child(_row(["", "Driver", "Time", "Best lap"], true, false, false))
	for r: Dictionary in results.get("rows", []):
		var time_text := UiScale.format_time(float(r["time"]))
		if bool(r.get("eliminated", false)):
			time_text = "Out, lap %d" % int(r.get("out_lap", 0))
		elif not bool(r.get("finished", true)):
			time_text = "Retired"
		_rows.add_child(_row([str(r["place"]), str(r["name"]), time_text, UiScale.format_time(float(r["best_lap"]))],
				false, bool(r.get("player", false)), int(r["place"]) == 1))
	visible = true
	_arrange()
	# Text heights are known one frame later; lay out again then.
	_settle(3)
	root.modulate.a = 0.0
	var tw := Motion.tween(root, Tween.EASE_OUT)
	tw.tween_property(root, "modulate:a", 1.0, T.SCREEN)
	(buttons["next"] as Button).grab_focus.call_deferred()


## Lays out again on the next few frames (wrapped text only knows its height after it is drawn).
func _settle(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame
		if not is_inside_tree():
			return
		_arrange()


func _clear(box: Node) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()


## One Time attack medal time: its trophy in the medal ink, its name and time.
func _medal_cell(medal: String, seconds: float, earned: bool) -> Control:
	var cell := Style.stack(0)
	cell.custom_minimum_size = Vector2(56, 0)
	var ink: Color = MEDAL_COLOURS.get(medal, T.WHITE) if earned else T.TEXT_2
	var icon := Style.icon("trophy", T.ICON, T.WHITE if earned else T.TEXT_3)
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	cell.add_child(icon)
	var name := Style.text(medal.capitalize(), "caption", T.TEXT_2 if not earned else ink)
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cell.add_child(name)
	var time := Style.number(UiScale.format_time(seconds), "caption", T.TEXT_2)
	time.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cell.add_child(time)
	return cell


## "Vex won in 2:31.402": who took the win, when it was not you.
func _show_winner() -> void:
	var line := ""
	_winner_time = ""
	for r: Dictionary in results.get("rows", []):
		if int(r.get("place", 0)) == 1:
			var who := "You" if bool(r.get("player", false)) else str(r["name"])
			var time := float(r.get("time", -1.0))
			line = "%s won" % who
			if time >= 0.0 and str(results.get("mode", "")) != "knockout":
				_winner_time = " in %s" % UiScale.format_time(time)
			break
	_winner_base = line
	_apply_winner()


## The winner's time is left off on a short screen, where the line must stay on one row.
func _apply_winner() -> void:
	var narrow := root != null and root.size.x < 360.0
	_winner.text = _winner_base + ("" if _short or narrow else _winner_time)
	_winner_row.visible = not _winner_base.is_empty()


## The lines under the title as rewards: [{icon, title, detail, value, count}].
static func reward_items(r: Dictionary) -> Array:
	var out: Array = []
	var mission: Dictionary = r.get("mission", {})
	if not mission.is_empty():
		var won := str(mission.get("state", "")) in ["won", "heat_won"]
		out.append({"icon": "flag_finish" if won else "warning", "title": _sentence(str(mission.get("reason", ""))),
				"detail": "", "value": "", "count": 0})
	var underdog := float(r.get("underdog", 0.0))
	if underdog > 0.0:
		out.append({"icon": "coin", "title": "Underdog bonus", "detail": "", "value": "+%d%%", "count": roundi(underdog * 100.0)})
	if bool(r.get("loaner", false)):
		out.append({"icon": "warning", "title": "Loaner car", "detail": "Pay x0.8, no mastery", "value": "", "count": 0})
	if int(r.get("mastery", 0)) > 0:
		out.append({"icon": "level", "title": "Mastery", "detail": _sentence(str(r.get("car", ""))),
				"value": "+%d", "count": int(r["mastery"])})
	var lines: Array = r.get("pay_lines", [])
	for ln: Dictionary in lines:
		var parts: Array = []
		if int(ln["coins"]) > 0:
			parts.append("%d coins" % int(ln["coins"]))
		if int(ln["embers"]) > 0:
			parts.append("%d Embers" % int(ln["embers"]))
		out.append({"icon": "coin", "title": str(ln["reason"]), "detail": " · ".join(parts), "value": "", "count": 0})
	var pay: Dictionary = r.get("pay", {})
	if lines.is_empty() and int(pay.get("coins", 0)) > 0:
		out.append({"icon": "coin", "title": "Coins", "detail": "", "value": "+%d", "count": int(pay["coins"])})
	if lines.is_empty() and int(pay.get("embers", 0)) > 0:
		out.append({"icon": "ember", "title": "Embers", "detail": "", "value": "+%d", "count": int(pay["embers"])})
	if not str(r.get("grudge_text", "")).is_empty():
		out.append({"icon": "trophy", "title": str(r["grudge_text"]), "detail": "", "value": "", "count": 0})
	for line: Variant in r.get("unlock_progress", []):
		out.append({"icon": "unlock", "title": str(line), "detail": "", "value": "", "count": 0})
	if str(r.get("mode", "")) == "time_attack":
		out.append({"icon": "trophy", "title": "Pure board: medals" if str(r.get("board", "pure")) == "pure" \
				else "Open board: skills on, time only", "detail": "", "value": "", "count": 0})
	return out


## The lines under the title: mission outcome, Underdog, loaner, mastery, unlocks, board.
static func extra_lines(r: Dictionary) -> Array:
	var out: Array = []
	for item: Dictionary in reward_items(r):
		var line := str(item["title"])
		if not str(item["detail"]).is_empty():
			line += " · " + str(item["detail"])
		if not str(item["value"]).is_empty():
			line += " " + str(item["value"]) % int(item["count"])
		out.append(line)
	return out


static func _sentence(s: String) -> String:
	var t := s.strip_edges().replace("_", " ")
	if t.is_empty():
		return t
	return t.substr(0, 1).to_upper() + t.substr(1).to_lower()


func _fill_rewards() -> void:
	_clear(_extra)
	if _count_tween != null and _count_tween.is_valid():
		_count_tween.kill()
	var counters: Array = []
	for item: Dictionary in reward_items(results):
		var row := Style.row(T.S3)
		var icon := Style.icon(str(item["icon"]), T.ICON, T.WHITE)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(icon)
		var words := Style.stack(0)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var line := str(item["title"])
		if not str(item["detail"]).is_empty():
			line += " · " + str(item["detail"])
		var title := Style.number(line, "label_strong", T.TEXT)
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		words.add_child(title)
		row.add_child(words)
		if not str(item["value"]).is_empty():
			var value := Style.number(str(item["value"]) % 0, "body_strong", T.TEAL)
			value.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(value)
			counters.append([value, str(item["value"]), int(item["count"])])
		_extra.add_child(row)
	_extra.visible = _extra.get_child_count() > 0
	# Counted up in the house curve, ending on the exact figure.
	for c: Array in counters:
		(c[0] as Label).text = str(c[1]) % int(c[2])
	if not counters.is_empty() and is_inside_tree():
		_count_tween = Motion.tween(self, Tween.EASE_OUT)
		_count_tween.tween_method(func(t: float) -> void:
			for c: Array in counters:
				if is_instance_valid(c[0]):
					(c[0] as Label).text = str(c[1]) % roundi(float(c[2]) * t), 0.0, 1.0, 0.6)


## Chooses as if the button had been pressed.
func press(choice: String) -> void:
	if _done or not visible:
		return
	_done = true
	chosen.emit(choice)


func smallest_text_dp() -> float:
	return UiScale.smallest_text_dp(root, ui_scale, per_dp)


func smallest_target_dp() -> float:
	return UiScale.smallest_target_dp(root, ui_scale, per_dp)


func _row(cells: Array, header: bool, mine: bool, winner: bool) -> Control:
	var box := PanelContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.custom_minimum_size = Vector2(0, 28)
	var fill := Th.flat(T.SURFACE_3 if mine else Color(0, 0, 0, 0), 4)
	if mine:
		fill.border_color = T.TEAL
		fill.border_width_left = 3
	fill.content_margin_left = 6
	fill.content_margin_right = 6
	fill.content_margin_top = 0
	fill.content_margin_bottom = 0
	box.add_theme_stylebox_override("panel", fill)
	var row := Style.row(6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(row)
	for i in cells.size():
		var text := str(cells[i])
		var l: Label
		if header:
			l = Style.text(text, "overline", T.TEXT_2)
		elif i == 1:
			l = Style.text(text, "label_strong" if mine else "label", T.TEXT if mine else T.TEXT_2)
			l.set_meta("plain_name", true)
		else:
			l = Style.number(text, "label_strong" if mine else "label", T.TEXT if mine else T.TEXT_2)
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if float(COLUMNS[i]) > 0.0:
			l.custom_minimum_size = Vector2(COLUMNS[i], 0)
		else:
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.clip_text = true
			l.custom_minimum_size = Vector2(56, 0)
		if i == 0 or i >= 2:
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(l)
		if i == 3:
			box.set_meta("best", l)
		if i == 1 and not header:
			if winner and root.size.x >= 360.0:
				var trophy := Style.icon("trophy", 16, T.WHITE)
				trophy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				row.add_child(trophy)
			if mine and root.size.x >= WIDE_FROM:
				row.add_child(Style.tag("You", T.TEAL))
	return box


## Makes the fonts draw at the size they are shown.
func _text_sharpness(px_per_layout_unit: float) -> void:
	var px := maxf(px_per_layout_unit, 1.0)
	for role: String in T.TYPE:
		for numeric: bool in [false, true]:
			var f := Th.role_font(role, numeric)
			if f is FontVariation and (f as FontVariation).base_font is FontFile:
				var file := (f as FontVariation).base_font as FontFile
				if not is_equal_approx(file.oversampling, px):
					file.oversampling = px


func _move_summary_extras(under_title: bool) -> void:
	var holder: Control = _summary if under_title else _detail
	for node: Control in [_stars, _extra]:
		if node.get_parent() != holder:
			node.reparent(holder, false)
	if under_title:
		_summary.move_child(_stars, _summary.get_child_count() - 2)
		_summary.move_child(_extra, _summary.get_child_count() - 1)
	else:
		# The order comes first, whole; the stars and reward lines follow it and scroll.
		_detail.move_child(_table, 0)
		_detail.move_child(_stars, 1)
		_detail.move_child(_extra, _detail.get_child_count() - 1)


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
	var w := pixels.x / ui_scale
	var h := pixels.y / ui_scale
	root.size = Vector2(w, h)
	_dim.position = Vector2.ZERO
	_dim.size = Vector2(w, h)
	var m := 24.0 if minf(w, h) < 600.0 else float(Style.safe_margin(w))
	for r: Control in _rows.get_children():
		if r.has_meta("best"):
			(r.get_meta("best") as Control).visible = w >= 360.0
	_short = h < 340.0
	# A short screen packs the order tighter (18 dp rows hold 12 dp text) so every driver fits.
	var pad_v := T.S2 if _short else T.S4
	var look := _panel.get_theme_stylebox("panel")
	look.content_margin_top = pad_v
	look.content_margin_bottom = pad_v
	_frame.add_theme_constant_override("separation", pad_v)
	_apply_winner()
	# A phone held sideways (under T.SHORT_HEIGHT dp, drawn at its real dp size, not
	# a big window scaled up): 48 dp buttons, so more of the order shows.
	var sideways := h < T.SHORT_HEIGHT and ui_scale <= per_dp * 1.01
	for b: Button in buttons.values():
		b.custom_minimum_size.y = float(T.CONTROL_H if _short or sideways else T.CONTROL_H_LARGE)
	_wide = w >= WIDE_FROM or (h < 340.0 and w >= 520.0)
	_body.vertical = not _wide
	var avail_h := h - 2.0 * m
	var room := avail_h - 2.0 * pad_v - _bar.get_combined_minimum_size().y - pad_v - 2.0
	# Room enough: stars and rewards sit under the title. Short: they scroll with the order.
	var head_h := 0.0
	for node: Control in [_subtitle, _title, _winner_row]:
		if node.visible:
			head_h += node.get_combined_minimum_size().y + T.S2
	var extras_h := 0.0
	for node: Control in [_stars, _extra]:
		if node.visible:
			extras_h += node.get_combined_minimum_size().y + T.S2
	# Many reward lines (a mission with five) go with the order, which scrolls,
	# so the panel never grows past the screen; once moved they stay moved.
	var many := _extra.get_child_count() > 3
	if _extras_scroll or many or head_h + extras_h > (room if _wide else room * 0.6):
		_extras_scroll = _extras_scroll or many
		_move_summary_extras(false)
	else:
		_move_summary_extras(true)
	var summary_w := 216.0 if w >= WIDE_FROM else SUMMARY_W
	_summary.custom_minimum_size.x = summary_w if _wide else 0.0
	_summary.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN if _wide else Control.SIZE_EXPAND_FILL
	_winner.custom_minimum_size.x = (summary_w - 32.0) if _wide else 0.0
	for b: Button in buttons.values():
		b.icon = Icons.texture(str(b.get_meta("icon_name", "")), 96) if _wide and b.has_meta("icon_name") else null
	var pw := minf(640.0, w - 2.0 * m)
	# Buttons: three in a row, or on a narrow screen the primary on top, the two others under it.
	var inner := pw - 2.0 * T.S4
	var stacked := inner < 3.0 * 120.0 + 2.0 * T.S2
	var order := ["next", "restart", "menu"] if stacked else ["menu", "restart", "next"]
	for i in order.size():
		var b: Button = buttons[order[i]]
		_bar.move_child(b, i)
		var width := 120.0
		if stacked:
			width = inner if order[i] == "next" else floorf((inner - T.S2) * 0.5) - 1.0
		b.custom_minimum_size.x = width
	head_h = _summary.get_combined_minimum_size().y
	var detail_h := _detail.get_combined_minimum_size().y
	var scroll_room := room if _wide else room - head_h - T.S6
	# Every driver shows: rows take the height left for the order, from 18 dp (12 dp text) to 28 dp.
	var row_nodes := _rows.get_children()
	if not row_nodes.is_empty():
		var row_h := clampf(floorf(maxf(scroll_room, 64.0) / float(row_nodes.size())), 18.0, 28.0)
		for r: Control in row_nodes:
			r.custom_minimum_size.y = row_h
		detail_h = _detail.get_combined_minimum_size().y
	# The order of drivers is never the part that scrolls away: the area is at least as tall as the table.
	var table_h := _table.get_combined_minimum_size().y
	_scroll.custom_minimum_size.y = clampf(detail_h, minf(table_h, maxf(scroll_room, 64.0)), maxf(scroll_room, 64.0))
	_panel.custom_minimum_size = Vector2(pw, 0)
	# Wrapped lines settle a frame late: if the summary still outgrows the room, the extras move down.
	if _extra.get_parent() == _summary and _summary.get_combined_minimum_size().y > room:
		_extras_scroll = true
		_move_summary_extras(false)
		_scroll.custom_minimum_size.y = clampf(_detail.get_combined_minimum_size().y, 0.0, maxf(scroll_room, 64.0))
	_centre.position = Vector2.ZERO
	_centre.size = Vector2(w, h)
