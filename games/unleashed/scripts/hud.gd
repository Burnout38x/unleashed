extends CanvasLayer
## The free drive display, on the game's style system and laid out like the
## race display (ui/race_hud.gd): lap and times on glass top left, speed as
## a large figure with gear and a thin rev bar, the boost meter as one slim
## bar under it, bottom right (top band with touch controls), short calls
## (drift angle, wrong way) in the centre band. Glass, not plates
## (ui/hud/glass.gd: frosted on the desktop renderer, a soft scrim on the phone
## renderer and Low, plates on the Solid "Display opacity"); every glyph
## carries the display halo; tokens only, the two game fonts, tabular
## figures, sentence case. Drawn in dp at race/ui_scale.gd's scale, so no text
## is under 12 dp. The car's clear zone (30% to 70% across, 45% to 90% down)
## is never covered except by the short calls.
## Key hints: device aware key caps (keyboard or gamepad, whichever was used
## last) under the lap block for the first seconds of a drive, never on touch.
## A Pause button (style system, 48 dp, top right inside the safe area, left of
## the touch Reset button) emits pause_pressed: main.gd opens the pause menu.

signal pause_pressed

const Style := preload("res://games/unleashed/style/style.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const Th := preload("res://games/unleashed/style/theme.gd")
const UiScale := preload("res://games/unleashed/race/ui_scale.gd")
const TouchControls := preload("res://games/unleashed/scripts/touch_controls.gd")
const Glass := preload("res://games/unleashed/ui/hud/glass.gd")
## dp from the right edge's margin to the Pause button: the touch Reset button
## (48 dp) and its 12 dp gap sit there.
const PAUSE_RIGHT_DP := 60.0
const PLATE := T.HUD_GLASS_SOLID
## The fewest screen pixels a glyph's outline may take (as the race display).
const HALO_MIN_PX := 9.0
const CLEAR_ZONE := Rect2(0.30, 0.45, 0.40, 0.45)
const BOOST_W := 136.0
## Seconds the key hints stay up at the start of a drive.
const HINT_SECONDS := 10.0
const KEY_HINTS := [[["W", "S"], "drive"], [["Space"], "drift"], [["Shift"], "boost"], [["G"], "settings"]]
const PAD_HINTS := [[["RT", "LT"], "drive"], [["A"], "drift"], [["X"], "boost"], [["View"], "settings"]]

## The display's root (scaled to dp); tests read it.
var root: Control
var ui_scale := 1.0
## The Pause button.
var pause_button: Button

var _speed: Label
var _unit: Label
var _speed_box: PanelContainer
var _boost_box: PanelContainer
var _boost_bar: Control
var _boost_label: Label
var _gear: Label
var _revs: Control
var _rev := 0.0
var _halo_strength := 0.0
## The car the speed, gear and revs are read from (optional: bind_car()).
var car: Node
var _boost := 0.0
var _boosting := false
var _lap: Label
var _times: Label
var _last: Label
var _best: Label
var _cluster: PanelContainer
var _overline: Label
var _grid: GridContainer
var _wrong_way: Label
var _wrong_box: PanelContainer
var _drift: Label
var _drift_box: PanelContainer
var _hints: PanelContainer
var _hint_rows: VBoxContainer
var _hint_text := ""
var _hint_left := HINT_SECONDS
var _pad_hints := false
var _touch_mode := false
var _arranged_px := Vector2.ZERO
## Safe area insets [left, top, right, bottom] in layout units for tests (a
## camera cut out); empty reads the device's own safe area on a phone.
var safe_override: Array = []
var _ml := 24.0
var _mr := 24.0


func _ready() -> void:
	layer = 10
	root = Control.new()
	root.name = "FreeDriveHud"
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	Style.adopt(root)
	add_child(root)
	_build_cluster()
	_build_dash()
	_build_calls()
	_build_hints()
	pause_button = Style.icon_button("pause", "Pause")
	pause_button.name = "Pause"
	pause_button.focus_mode = Control.FOCUS_NONE
	pause_button.pressed.connect(func() -> void: pause_pressed.emit())
	add_child(pause_button)
	_style_pause()
	get_viewport().size_changed.connect(_arrange)
	var changed := Glass.changed_signal()
	if not changed.is_null() and not changed.is_connected(_on_setting):
		changed.connect(_on_setting)
	_arrange()


## Reads gear and revs from this car (car.gd: gear, rev_ratio) when it has them.
func bind_car(node: Node) -> void:
	car = node


func _style_pause() -> void:
	var solid := Glass.opacity() == "solid"
	var fill := PLATE if solid else Color(T.NEAR_BLACK, minf(Glass.tint().a + 0.09, 0.45))
	pause_button.add_theme_stylebox_override("normal", Th.flat(fill, T.RADIUS_PILL, T.LINE if solid else T.HUD_EDGE, T.BORDER))


func _on_setting(key: String, _value: Variant) -> void:
	if key == Glass.KEY or key == "gfx_preset":
		Glass.restyle_tree(root)
		_style_pause()


func _exit_tree() -> void:
	var changed := Glass.changed_signal()
	if not changed.is_null() and changed.is_connected(_on_setting):
		changed.disconnect(_on_setting)
	var vp := get_viewport()
	if vp != null and vp.size_changed.is_connected(_arrange):
		vp.size_changed.disconnect(_arrange)


func _plate(pad_h: int = T.S3, pad_v: int = T.S2) -> PanelContainer:
	var p := Glass.panel(pad_h, pad_v)
	root.add_child(p)
	return p


func _row(gap: int = T.S2) -> HBoxContainer:
	var h := Style.row(gap)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return h


func _build_cluster() -> void:
	_cluster = _plate()
	_cluster.name = "Cluster"
	var col := Style.stack(T.S1)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cluster.add_child(col)
	_overline = Style.text("Free drive", "overline", T.WHITE)
	col.add_child(_overline)
	_lap = Style.number("Out lap", "title")
	_lap.name = "Lap"
	col.add_child(_lap)
	_times = Style.number(_fmt(-1.0), "body_strong")
	_times.name = "Times"
	col.add_child(_times)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.add_theme_constant_override("h_separation", T.S3)
	grid.add_theme_constant_override("v_separation", 0)
	grid.add_child(Style.text("Last lap", "label", T.WHITE))
	_last = Style.number(_fmt(-1.0), "label_strong")
	_last.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	grid.add_child(_last)
	grid.add_child(Style.text("Best lap", "label", T.WHITE))
	_best = Style.number(_fmt(-1.0), "label_strong")
	_best.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	grid.add_child(_best)
	col.add_child(grid)
	_grid = grid


func _build_dash() -> void:
	_speed_box = _plate(T.S2, 2)
	_speed_box.name = "Speed"
	var v := Style.stack(0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speed_box.add_child(v)
	var h := _row()
	v.add_child(h)
	_speed = Style.number("0", "display", T.WHITE)
	_speed.custom_minimum_size = Vector2(66, 0)
	_speed.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(_speed)
	var side := Style.stack(0)
	side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	side.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(side)
	_unit = Style.text("km/h", "caption", T.TEXT_2)
	side.add_child(_unit)
	_gear = Style.number("", "caption", T.WHITE)
	_gear.name = "Gear"
	_gear.custom_minimum_size = Vector2(40, 0)
	side.add_child(_gear)
	_revs = Control.new()
	_revs.name = "Revs"
	_revs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_revs.custom_minimum_size = Vector2(0, 5)
	_revs.draw.connect(_draw_revs)
	v.add_child(_revs)
	# The boost meter: one slim bar, no box of its own.
	_boost_box = PanelContainer.new()
	_boost_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boost_box.add_theme_stylebox_override("panel", Th.flat(Color(0, 0, 0, 0), 0))
	root.add_child(_boost_box)
	_boost_box.name = "Boost"
	var col := Style.stack(T.S1)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boost_box.add_child(col)
	_boost_bar = Control.new()
	_boost_bar.name = "BoostBar"
	_boost_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boost_bar.custom_minimum_size = Vector2(BOOST_W, 8.0)
	_boost_bar.draw.connect(_draw_boost)
	col.add_child(_boost_bar)
	_boost_label = Style.text("Boost", "caption", T.TEXT_2)
	_boost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	col.add_child(_boost_label)


func _call(icon_name: String, role: String, accent: Color) -> Array:
	var p := Glass.panel(T.S3, T.S2)
	Glass.set_accent(p, accent, 4.0)
	var h := _row(T.S3)
	p.add_child(h)
	var icon := Style.icon(icon_name, T.ICON, T.WHITE)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(icon)
	var l := Style.number("", role)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(l)
	p.visible = false
	root.add_child(p)
	return [p, l]


func _build_calls() -> void:
	var w := _call("warning", "headline", T.EMBER)
	_wrong_box = w[0]
	_wrong_box.name = "WrongWay"
	_wrong_way = w[1]
	_wrong_way.text = "Wrong way"
	var d := _call("charge", "title", T.EMBER)
	_drift_box = d[0]
	_drift_box.name = "Drift"
	_drift = d[1]


func _build_hints() -> void:
	_hints = _plate(T.S3, T.S2)
	_hints.name = "Hints"
	_hint_rows = Style.stack(T.S1)
	_hint_rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hints.add_child(_hint_rows)
	_fill_hints()


## Key caps for the device used last (keyboard or gamepad), like the menus' hints.
func _fill_hints() -> void:
	for c in _hint_rows.get_children():
		_hint_rows.remove_child(c)
		c.queue_free()
	for spec: Array in (PAD_HINTS if _pad_hints else KEY_HINTS):
		var row := _row(T.S1)
		for k: String in spec[0]:
			var cap := PanelContainer.new()
			cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cap.add_theme_stylebox_override("panel", Th.pad(Th.flat(Color(T.NEAR_BLACK, 0.45), T.RADIUS, T.HUD_EDGE, 1), T.S2, 2))
			cap.add_child(Style.text(k, "caption", T.WHITE))
			row.add_child(cap)
		var what := Style.text(str(spec[1]), "caption", T.WHITE)
		what.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(what)
		_hint_rows.add_child(row)
	Glass.halo_tree(_hint_rows, maxf(_halo_strength, 1.0))


func set_touch_mode(on: bool) -> void:
	_touch_mode = on
	_arrange()


## The old one line hint (kept for callers): the display shows device aware
## key caps instead, for the first seconds of a drive.
func set_hint(text: String) -> void:
	_hint_text = text


func _input(event: InputEvent) -> void:
	var pad := event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.5)
	var keys := event is InputEventKey
	if (pad and not _pad_hints) or (keys and _pad_hints):
		_pad_hints = pad
		_fill_hints()
		_arrange.call_deferred()


func _process(delta: float) -> void:
	_hint_left = maxf(_hint_left - delta, 0.0)
	var show := _hint_left > 0.0 and not _touch_mode
	if _hints.visible != show:
		_hints.visible = show
	if show and _hint_left < 0.5:
		_hints.modulate.a = _hint_left / 0.5
	var px := get_viewport().get_visible_rect().size
	if px != _arranged_px:
		_arrange()


## speed in m/s, boost 0..1, lap number (0 before the first start), times in seconds (<0 = none).
func show_state(speed: float, boost: float, boosting: bool, lap: int, current: float, last: float, best: float,
		wrong_way: bool, drift_angle: float) -> void:
	_speed.text = "%d" % roundi(speed * 3.6)
	if car == null and get_parent() != null and get_parent().get("car") is Node:
		car = get_parent().get("car")
	var rev: Variant = car.get("rev_ratio") if car != null and is_instance_valid(car) else null
	var gear: Variant = car.get("gear") if car != null and is_instance_valid(car) else null
	_rev = float(rev) if rev is float else 0.0
	_gear.text = ("Gear %d" % int(gear)) if gear is int and int(gear) > 0 else ""
	_revs.queue_redraw()
	_boost = clampf(boost, 0.0, 1.0)
	_boosting = boosting
	_boost_label.text = "Boosting" if boosting else ("Boost ready" if _boost >= 0.999 else "Boost")
	_boost_label.add_theme_color_override("font_color", T.TEAL if boosting or _boost >= 0.999 else T.TEXT_2)
	_boost_bar.queue_redraw()
	# Before the first crossing of the line: the out lap (timing starts there).
	var lap_text := "Lap %d" % lap if lap > 0 else "Out lap"
	if _lap.text != lap_text:
		_lap.text = lap_text
		_arrange.call_deferred()
	_times.text = _fmt(current)
	_last.text = _fmt(last)
	_best.text = _fmt(best)
	_wrong_box.visible = wrong_way
	_wrong_box.modulate.a = 1.0 if int(Time.get_ticks_msec() / 350) % 2 == 0 else 0.55
	var angle := roundi(absf(drift_angle))
	_drift_box.visible = angle > 0
	if angle > 0:
		_drift.text = "Drift %d°" % angle
	_place_calls()


func _draw_boost() -> void:
	var r := Rect2(Vector2(0.0, 1.0), Vector2(_boost_bar.size.x, 6.0))
	_boost_bar.draw_style_box(Th.flat(Color(T.NEAR_BLACK, 0.55), 3, Color(T.WHITE, 0.22), 1), r)
	if _boost > 0.0:
		var ink := T.TEAL if _boosting or _boost >= 0.999 else Color(T.TEAL, 0.6)
		_boost_bar.draw_style_box(Th.flat(ink, 3), Rect2(r.position, Vector2(maxf(r.size.x * _boost, 3.0), r.size.y)))


## The rev bar: a hairline track, white revs, ember near the limiter.
func _draw_revs() -> void:
	var r := Rect2(Vector2(0.0, 1.0), Vector2(_revs.size.x, 3.0))
	_revs.draw_rect(r, Color(T.NEAR_BLACK, 0.5))
	if _rev > 0.0:
		var share := clampf(_rev, 0.0, 1.0)
		_revs.draw_rect(Rect2(r.position, Vector2(r.size.x * share, r.size.y)), T.EMBER if share > 0.9 else Color(T.WHITE, 0.85))


## Switches the speed figure's type role (size and face) in place.
func _set_role(l: Label, role: String) -> void:
	if str(l.get_meta("role", "")) == role:
		return
	l.set_meta("role", role)
	l.theme_type_variation = Th.TEXT_VARIATIONS[role]
	l.uppercase = T.TYPE[role][3]
	l.add_theme_font_override("font", Th.role_font(role, true))
	_speed.custom_minimum_size.x = 66.0 if role == "display" else 0.0


static func _fmt(seconds: float) -> String:
	return UiScale.format_time(seconds)


func _margin(w: float, h: float) -> float:
	return 24.0 if minf(w, h) < 600.0 else float(Style.safe_margin(w))


func _arrange() -> void:
	if root == null or not is_inside_tree() or get_viewport() == null:
		return
	var vp := get_viewport()
	var pixels := vp.get_visible_rect().size
	if pixels.x <= 0.0 or pixels.y <= 0.0:
		return
	_arranged_px = pixels
	ui_scale = UiScale.scale_for(vp)
	root.scale = Vector2(ui_scale, ui_scale)
	var w := pixels.x / ui_scale
	var h := pixels.y / ui_scale
	root.size = Vector2(w, h)
	var px_unit := ui_scale * UiScale.screen_px_per_unit(vp)
	var strength := maxf(1.0, HALO_MIN_PX / (T.HUD_HALO_DP * maxf(px_unit, 0.01)))
	if not is_equal_approx(strength, _halo_strength):
		_halo_strength = strength
		Glass.halo_tree(root, strength)
	var m := _margin(w, h)
	var ins := _insets_units()
	_ml = maxf(m, float(ins[0]))
	_mr = maxf(m, float(ins[2]))
	var zone := Rect2(w * CLEAR_ZONE.position.x, h * CLEAR_ZONE.position.y, w * CLEAR_ZONE.size.x, h * CLEAR_ZONE.size.y)
	_place_pause(pixels, w, m)
	var pause_rect := Rect2(pause_button.position / ui_scale, pause_button.size * pause_button.scale / ui_scale)
	# The lap block gives up its extra lines where it would reach the car's zone.
	_overline.visible = true
	_grid.visible = true
	_cluster.reset_size()
	for part: Control in [_grid, _overline]:
		var r := Rect2(Vector2(_ml, m), _cluster.get_combined_minimum_size())
		if r.intersects(zone) or r.grow(T.S1).intersects(pause_rect):
			part.visible = false
			_cluster.reset_size()
	_cluster.reset_size()
	_cluster.size = _cluster.get_combined_minimum_size()
	_cluster.position = Vector2(_ml, m)
	var cluster := Rect2(_cluster.position, _cluster.size)
	if _touch_mode and cluster.grow(T.S1).intersects(pause_rect):
		# A narrow touch view: the Pause button goes under the touch Reset button.
		var d := UiScale.px_per_dp(vp)
		var top_dp := maxf(float(T.SAFE_PHONE), _safe_insets_dp()[1] + float(T.S4))
		pause_button.position = Vector2((w - _mr - T.TAP_MIN) * ui_scale, (top_dp + 48.0 + 12.0) * d)
		pause_rect = Rect2(pause_button.position / ui_scale, pause_button.size * pause_button.scale / ui_scale)
	_unit.visible = h >= 330.0 and w >= 420.0
	_set_role(_speed, "display" if _unit.visible else "headline")
	_speed_box.reset_size()
	var sp := _speed_box.size
	var touch: Array = []
	if _touch_mode:
		var d := UiScale.px_per_dp(vp)
		var tins: Array = ins.map(func(v: Variant) -> float: return float(v) * ui_scale / d)
		for r: Rect2 in TouchControls.layout_dp(pixels / d, tins, {"skill": true, "unleash": true, "throttle": true}).values():
			touch.append(Rect2(r.position * d / ui_scale, r.size * d / ui_scale).grow(T.S1))
	var avoid: Array = [zone, cluster, pause_rect] + touch
	# The dash: speed over the boost meter, or side by side in a tall narrow
	# view; the meter narrows where only the band beside the car is free.
	var chosen: Array = []
	var bs := Vector2.ZERO
	var forms: Array = []
	for bw: float in [maxf(sp.x, 120.0), 120.0]:
		_boost_bar.custom_minimum_size.x = bw
		_boost_box.reset_size()
		bs = _boost_box.size
		forms = [["stack", Vector2(maxf(sp.x, bs.x), sp.y + T.S2 + bs.y)], ["row", Vector2(sp.x + T.S2 + bs.x, maxf(sp.y, bs.y))]]
		chosen = _place_dash(forms, w, h, m, cluster, pause_rect, avoid)
		if not chosen.is_empty():
			break
	if chosen.is_empty():
		chosen = ["stack", Vector2(w - _mr - (forms[0][1] as Vector2).x, h - m - (forms[0][1] as Vector2).y), forms[0][1]]

	var origin: Vector2 = chosen[1]
	var dsize: Vector2 = chosen[2]
	if chosen[0] == "stack":
		_speed_box.position = Vector2(origin.x + dsize.x - sp.x, origin.y)
		_boost_box.position = Vector2(origin.x + dsize.x - bs.x, origin.y + sp.y + T.S2)
	else:
		_speed_box.position = Vector2(origin.x, origin.y + (dsize.y - sp.y) * 0.5)
		_boost_box.position = Vector2(origin.x + sp.x + T.S2, origin.y + (dsize.y - bs.y) * 0.5)
	var dash := Rect2(origin, dsize)
	# Key hints under the lap block when they fit there.
	_hints.reset_size()
	var hint_pos := Vector2(_ml, cluster.end.y + T.S2)
	var hint_rect := Rect2(hint_pos, _hints.size)
	_hints.position = hint_pos
	if not _fits(hint_rect, w, h, m, [zone, dash, pause_rect] + touch):
		_hint_left = 0.0
		_hints.visible = false
	_place_calls()


func _place_dash(forms: Array, w: float, h: float, m: float, cluster: Rect2, pause_rect: Rect2, avoid: Array) -> Array:
	for f: Array in forms:
		var size: Vector2 = f[1]
		var places: Array = []
		if not _touch_mode:
			places.append(Vector2(w - _mr - size.x, h - m - size.y))
		places.append(Vector2(w - _mr - size.x, pause_rect.end.y + T.S2))
		places.append(Vector2(cluster.end.x + T.S3, m))
		places.append(Vector2(_ml, cluster.end.y + T.S2))
		for p: Vector2 in places:
			if _fits(Rect2(p, size), w, h, m, avoid):
				return [f[0], p, size]
	return []


## Calls in the centre band: wrong way under the top blocks, the drift angle under it.
func _place_calls() -> void:
	if root == null:
		return
	var w := root.size.x
	var m := _margin(w, root.size.y)
	var top := maxf(_cluster.position.y, m)
	var blocks: Array = [Rect2(_cluster.position, _cluster.size), Rect2(_speed_box.position, _speed_box.size),
			Rect2(_boost_box.position, _boost_box.size)]
	if _hints.visible:
		blocks.append(Rect2(_hints.position, _hints.size))
	blocks.append(Rect2(pause_button.position / ui_scale, pause_button.size * pause_button.scale / ui_scale))
	for box: PanelContainer in [_wrong_box, _drift_box]:
		if not box.visible:
			continue
		box.reset_size()
		var x := (w - box.size.x) * 0.5
		for i in 4:
			var moved := false
			for b: Rect2 in blocks:
				if Rect2(Vector2(x, top), box.size).grow(T.S1).intersects(b):
					top = b.end.y + T.S2
					moved = true
			if not moved:
				break
		box.position = Vector2(x, top)
		blocks.append(Rect2(box.position, box.size))
		top = box.position.y + box.size.y + T.S2


func _fits(r: Rect2, w: float, h: float, m: float, avoid: Array) -> bool:
	if r.position.x < _ml - 0.5 or r.position.y < m - 0.5 or r.end.x > w - _mr + 0.5 or r.end.y > h - m + 0.5:
		return false
	for a: Rect2 in avoid:
		if a.size.x > 0.0 and r.intersects(a):
			return false
	return true


## Rects (in this view's pixels) of the visible blocks, for overlap checks.
func block_rects() -> Dictionary:
	var out := {}
	for c: Control in [_cluster, _speed_box, _boost_box, _hints, _wrong_box, _drift_box]:
		if c.visible:
			var xf := c.get_global_transform()
			out[str(c.name)] = Rect2(xf.origin, c.size * xf.get_scale())
	out["Pause"] = Rect2(pause_button.position, pause_button.size * pause_button.scale)
	return out


## The car's clear zone in this view's pixels.
func clear_zone_rect() -> Rect2:
	var px := get_viewport().get_visible_rect().size
	return Rect2(px * CLEAR_ZONE.position, px * CLEAR_ZONE.size)


## The Pause button, 48 dp at the display's scale, top right inside the
## margin; with touch controls, left of the touch Reset button (48 dp and a
## 12 dp gap at the touch controls' own scale).
func _place_pause(pixels: Vector2, w: float, m: float) -> void:
	if pause_button == null:
		return
	var inset := _safe_insets_dp()
	var right_px := (w - _mr) * ui_scale
	if _touch_mode:
		# Left of the touch Reset button (48 dp and a 12 dp gap at its own scale).
		var d := UiScale.px_per_dp(get_viewport())
		right_px -= PAUSE_RIGHT_DP * d
	var top := maxf(m, inset[1] + float(T.S4))
	pause_button.scale = Vector2(ui_scale, ui_scale)
	pause_button.size = Vector2(T.TAP_MIN, T.TAP_MIN)
	pause_button.position = Vector2(right_px - T.TAP_MIN * ui_scale, top * ui_scale)


## Safe area insets [l, t, r, b] in layout units.
func _insets_units() -> Array:
	if safe_override.size() == 4:
		return safe_override
	var d := UiScale.px_per_dp(get_viewport())
	return (_safe_insets_dp() as Array).map(func(v: Variant) -> float: return float(v) * d / maxf(ui_scale, 0.01))


## Device safe area insets in dp [left, top, right, bottom] (zero off phones).
func _safe_insets_dp() -> Array:
	if not OS.has_feature("mobile"):
		return [0.0, 0.0, 0.0, 0.0]
	var screen := Vector2(DisplayServer.screen_get_size())
	var safe := Rect2(DisplayServer.get_display_safe_area())
	if screen.x <= 0.0 or safe.size.x <= 0.0:
		return [0.0, 0.0, 0.0, 0.0]
	var per_dp := maxf(float(DisplayServer.screen_get_dpi()) / 160.0, 0.5)
	return [safe.position.x / per_dp, safe.position.y / per_dp, (screen.x - safe.end.x) / per_dp, (screen.y - safe.end.y) / per_dp]
