extends CanvasLayer
## Everything the opening draws over the picture, in the game's own style:
## cinema bars, the title and chapter cards, the radio line (in the lower bar
## during scenes, top centre during the race), the driving hint (with a ring
## round the touch button it names), the fade, the hold to skip ring and the
## "Skip the prologue" button. Laid out in dp (race/ui_scale.gd).

signal skip_all_pressed
## Every radio line put up (tests and captures listen).
signal said(speaker_name: String, text: String, mode: String)
## The driving hint changed ("" when it went away).
signal hint_changed(text: String)

const Style := preload("res://games/unleashed/style/style.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const Th := preload("res://games/unleashed/style/theme.gd")
const Motion := preload("res://games/unleashed/style/motion.gd")
const Look := preload("res://games/unleashed/ui/story/story_look.gd")
const UiScale := preload("res://games/unleashed/race/ui_scale.gd")

## Cinema bars make the picture this wide for its height, at most.
const ASPECT := 2.2
## Seconds a radio line stays, a hint fades.
const LINE_HOLD := 3.6
const RACE_TOP := 84.0
const LINE_WIDTH := 460.0
## The height a one line radio strip takes at the bottom where there is no cinema bar to hold it.
const LINE_ROOM := 48.0

var root: Control
var reduced := false
var dp_scale := 1.0
var bars_on := false
var _bar_top: ColorRect
var _bar_bottom: ColorRect
var _bar_k := 0.0
var _fade: ColorRect
var _fade_to := 0.0
var _fade_speed := 2.0
var _card: Control
var _line: Control
var _line_left := 0.0
var _line_mode := "scene"
var _hint: Control
var _hint_text := ""
var _ring_rect := Rect2()
var _ring: Control
var _hold: Control
var _hold_k := 0.0
var _hold_label: Label
var _hold_label_left := 0.0
var skip_button: Button
var _clock := 0.0


func _ready() -> void:
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS
	root = Control.new()
	root.name = "Overlay"
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = Style.theme()
	add_child(root)
	_bar_top = _rect(T.NEAR_BLACK)
	_bar_bottom = _rect(T.NEAR_BLACK)
	_ring = Control.new()
	_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ring.draw.connect(_draw_ring)
	root.add_child(_ring)
	_hold = Control.new()
	_hold.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hold.custom_minimum_size = Vector2(T.S10, T.S10)
	_hold.size = Vector2(T.S10, T.S10)
	_hold.draw.connect(_draw_hold)
	root.add_child(_hold)
	_hold_label = Style.text("", "caption", T.TEXT_2)
	root.add_child(_hold_label)
	skip_button = Style.button("Skip the prologue", "ghost")
	skip_button.name = "SkipAll"
	skip_button.pressed.connect(func() -> void: skip_all_pressed.emit())
	skip_button.visible = false
	root.add_child(skip_button)
	_fade = _rect(Color(T.NEAR_BLACK, 1.0))
	_fade.color.a = 0.0
	get_viewport().size_changed.connect(_arrange)
	_arrange()


func _rect(c: Color) -> ColorRect:
	var r := ColorRect.new()
	r.color = c
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(r)
	return r


func size_dp() -> Vector2:
	return root.size


func _arrange() -> void:
	var vp := get_viewport()
	dp_scale = UiScale.scale_for(vp)
	var px := vp.get_visible_rect().size
	# Text is drawn at its real size, not scaled after drawing: the same font
	# oversampling the race display uses (ui/race_hud.gd _text_sharpness).
	Style.fit_dp(root, dp_scale)
	sharpen_text(dp_scale * UiScale.screen_px_per_unit(vp))
	root.size = px / dp_scale
	_fade.size = root.size
	_place_bars()
	var w := root.size.x
	var m := float(T.SAFE_PHONE if w < T.PHONE_WIDTH else T.SAFE_DESKTOP)
	skip_button.reset_size()
	skip_button.position = Vector2(w - m - skip_button.size.x, m * 0.5)
	# Over the lower bar, never in it: the radio line is written there and the two would cross.
	var lower := maxf(maxf(bar_height(), LINE_ROOM) + T.S2, m * 0.5)
	_hold.position = Vector2(w - m - T.S10, root.size.y - lower - T.S10)
	_hold_label.reset_size()
	_hold_label.position = Vector2(_hold.position.x - T.S2 - _hold_label.size.x, _hold.position.y + (T.S10 - _hold_label.size.y) * 0.5)
	_place_line()
	_place_hint()
	if _card != null:
		_card.reset_size()
		_card.position = (root.size - _card.size) * 0.5
	_ring.size = root.size


## Draws every type role's font at px screen pixels per layout unit, so scaled text stays sharp.
static func sharpen_text(px_per_unit: float) -> void:
	var px := maxf(px_per_unit, 1.0)
	for role: String in T.TYPE:
		for numeric: bool in [false, true]:
			var f := Th.role_font(role, numeric)
			if f is FontVariation and (f as FontVariation).base_font is FontFile:
				var file := (f as FontVariation).base_font as FontFile
				if not is_equal_approx(file.oversampling, px):
					file.oversampling = px


## The height of one cinema bar at full (dp).
func bar_height() -> float:
	var s := root.size
	var picture_h := s.x / ASPECT
	return maxf(0.0, (s.y - picture_h) * 0.5)


func _place_bars() -> void:
	var h := bar_height() * _bar_k
	_bar_top.position = Vector2.ZERO
	_bar_top.size = Vector2(root.size.x, h)
	_bar_bottom.position = Vector2(0, root.size.y - h)
	_bar_bottom.size = Vector2(root.size.x, h)


func set_bars(on: bool, instant: bool = false) -> void:
	bars_on = on
	if instant or reduced:
		_bar_k = 1.0 if on else 0.0
		_place_bars()


func set_skip_all(on: bool) -> void:
	skip_button.visible = on
	_arrange()


## Fades to black (to = 1) or from it (to = 0) over seconds.
func fade(to: float, seconds: float = 0.6) -> void:
	_fade_to = to
	_fade_speed = 1.0 / maxf(0.01, seconds)
	if seconds <= 0.0:
		_fade.color.a = to


func faded() -> float:
	return _fade.color.a


# --- Cards ------------------------------------------------------------------------

## A centred card: a small line over a large one ("Chapter 1" over "Uninvited").
func show_card(over: String, main: String) -> void:
	clear_card()
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", T.S2)
	if not over.is_empty():
		var o := Style.text(over, "overline", T.EMBER)
		o.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(o)
	var big := Style.text(main, "display" if root.size.x >= T.PHONE_WIDTH else "headline", T.WHITE)
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(big)
	var slit := Style.slit(T.S8, T.EMBER)
	slit.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(slit)
	_card = box
	root.add_child(box)
	move_child_below_fade(box)
	_arrange()
	if not reduced:
		Motion.enter(box, T.S2, 0.6)


func clear_card() -> void:
	if _card != null and is_instance_valid(_card):
		_card.queue_free()
	_card = null


func move_child_below_fade(c: Control) -> void:
	root.move_child(c, _fade.get_index())


# --- Radio ------------------------------------------------------------------------

## Puts one line up as a slim strip: mode "scene" (in the lower cinema bar,
## clear of the picture's subject) or "race" (high in the centre, under the hint).
func say(mark: String, speaker_name: String, text: String, mode: String = "scene") -> void:
	clear_line()
	_line_mode = mode
	var panel := _subtitle(mark, speaker_name, text)
	_line = panel
	root.add_child(panel)
	move_child_below_fade(panel)
	_line_left = LINE_HOLD
	_place_line()
	said.emit(speaker_name, text, mode)
	if not reduced:
		Motion.enter(panel, 0.0, T.SCREEN)


## Kept for callers: every screen now uses the strip.
func compact() -> bool:
	return root.size.y < 300.0


func _subtitle(mark: String, speaker_name: String, text: String) -> PanelContainer:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", Th.pad(Th.flat(T.HUD_GLASS_SOLID, T.RADIUS), T.S3, T.S1 + 2))
	var row := Style.row(T.S3)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var who := Style.text(speaker_name, "overline", T.TEAL if mark == "chief" else T.EMBER)
	who.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(who)
	var words := Style.text(text, "label", T.TEXT, false)
	words.name = "Words"
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(words)
	p.add_child(row)
	return p


func clear_line() -> void:
	if _line != null and is_instance_valid(_line):
		_line.queue_free()
	_line = null


func line_text() -> String:
	if _line == null or not is_instance_valid(_line):
		return ""
	var labels := _line.find_children("*", "Label", true, false)
	return (labels[labels.size() - 1] as Label).text if not labels.is_empty() else ""


func _line_width() -> float:
	return minf(620.0, root.size.x - 2.0 * T.SAFE_PHONE)


## Sizes a strip to its words: one line when it fits the width, else wrapped to it.
func _fit_strip(panel: Control, max_w: float) -> void:
	var words := panel.find_child("Words", true, false) as Label
	if words != null:
		words.autowrap_mode = TextServer.AUTOWRAP_OFF
		words.custom_minimum_size.x = 0.0
		var natural := panel.get_combined_minimum_size().x
		var own := words.get_minimum_size().x
		if natural > max_w:
			words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			words.custom_minimum_size.x = maxf(80.0, max_w - (natural - own))
	var w := minf(panel.get_combined_minimum_size().x, max_w)
	panel.custom_minimum_size = Vector2(0, 0)
	panel.size = Vector2(w, panel.get_combined_minimum_size().y)


func _place_line() -> void:
	if _line == null or not is_instance_valid(_line):
		return
	_fit_strip(_line, _line_width())
	_line.position.x = roundf((root.size.x - _line.size.x) * 0.5)
	_place_line_y()


func _place_line_y() -> void:
	if _line_mode == "race":
		# Under the hint's place, so the two never cover each other.
		var top := (_hint_slot_px().end.y / dp_scale) + T.S1 if _hint_slot_px().size.y > 0.0 else RACE_TOP
		_line.position.y = roundf(top)
		return
	var bar := bar_height() * _bar_k
	if bar >= _line.size.y + T.S1:
		_line.position.y = roundf(root.size.y - bar * 0.5 - _line.size.y * 0.5)
	else:
		_line.position.y = root.size.y - T.S2 - _line.size.y


func line_rect_px() -> Rect2:
	if _line == null or not is_instance_valid(_line):
		return Rect2()
	return Rect2(_line.position * dp_scale, _line.size * dp_scale)


# --- Hints ------------------------------------------------------------------------

## The race display and touch buttons the hint keeps clear of (race/race.gd's hud and touch).
var race_hud: Node
var race_touch: Node


## The driving hint as one slim line high in the centre, under the pause button
## (empty text hides it). chip: the key or button it names, lit in teal (keys and
## gamepad). ring: a touch button's rect in screen pixels, ringed and pulsing.
func hint(text: String, ring: Rect2 = Rect2(), chip: String = "") -> void:
	if text == _hint_text and _hint != null:
		_ring_rect = ring
		_ring.queue_redraw()
		return
	_hint_text = text
	_ring_rect = ring
	_ring.queue_redraw()
	hint_changed.emit(text)
	if _hint != null and is_instance_valid(_hint):
		# A new hint takes the place at once; only going away fades.
		if reduced or not text.is_empty():
			_hint.queue_free()
		else:
			Motion.leave(_hint, T.BASE, true)
	_hint = null
	if text.is_empty():
		return
	var p := PanelContainer.new()
	p.name = "Hint"
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", Th.pad(Th.flat(T.HUD_GLASS_SOLID, T.RADIUS, Color(T.TEAL, 0.6), 1), T.S3, T.S1 + 2))
	var row := Style.row(T.S2)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not chip.is_empty():
		var tag := Style.tag(chip, T.TEAL)
		tag.name = "Chip"
		row.add_child(tag)
	var words := Style.text(text, "label_strong", T.WHITE, false)
	words.name = "Words"
	row.add_child(words)
	p.add_child(row)
	_hint = p
	root.add_child(p)
	move_child_below_fade(p)
	_place_hint()
	if not reduced:
		Motion.enter(p, 0.0, T.SCREEN)


func hint_text() -> String:
	return _hint_text


func hint_rect_px() -> Rect2:
	if _hint == null or not is_instance_valid(_hint):
		return Rect2()
	return Rect2(_hint.position * dp_scale, _hint.size * dp_scale)


## Where the hint may sit (screen pixels): the first band under the pause button,
## going down, that is wide enough for need_w between the race display's blocks
## and the touch buttons, and stays in the top part of the view, above the car.
func _hint_slot_px(need_w: float = 0.0, need_h: float = 0.0) -> Rect2:
	var px := root.size * dp_scale
	var gap := T.S2 * dp_scale
	var top := (T.SAFE_PHONE if root.size.x < T.PHONE_WIDTH else T.SAFE_DESKTOP) * dp_scale
	var blocks: Dictionary = {}
	if race_hud != null and is_instance_valid(race_hud) and race_hud.has_method("block_rects"):
		blocks = race_hud.call("block_rects")
	if blocks.has("Pause"):
		top = (blocks["Pause"] as Rect2).end.y + gap
	var h := maxf(need_h, 34.0 * dp_scale)
	var avoid: Array = []
	for k: String in blocks:
		if k != "Pause":
			avoid.append(blocks[k])
	if race_touch != null and is_instance_valid(race_touch) and race_touch.has_method("shown_buttons") \
			and bool((race_touch as CanvasLayer).visible):
		for id: Variant in race_touch.call("shown_buttons"):
			avoid.append(race_touch.call("button_rect", str(id)))
	# The car sits in the lower half under the chase camera: the hint stays above 40% of the height.
	var lowest := px.y * 0.40 - h
	var best := Rect2()
	var y := top
	while y <= maxf(lowest, top):
		var left := gap * 2.0
		var right := px.x - gap * 2.0
		for r: Rect2 in avoid:
			if r.size == Vector2.ZERO or not (r.position.y < y + h + gap and r.end.y > y - gap):
				continue
			if r.get_center().x < px.x * 0.5:
				left = maxf(left, r.end.x + gap)
			else:
				right = minf(right, r.position.x - gap)
		var half := minf(px.x * 0.5 - left, right - px.x * 0.5)
		if half * 2.0 >= need_w:
			return Rect2(px.x * 0.5 - half, y, half * 2.0, h)
		# Not room in the very centre: the middle of the free gap at this height, if it is wide enough.
		var free := Rect2(left, y, right - left, h)
		if free.size.x >= need_w:
			return free
		if free.size.x > best.size.x:
			best = free
		y += 4.0 * dp_scale
	return best


func _place_hint() -> void:
	if _hint == null or not is_instance_valid(_hint):
		return
	var words := _hint.find_child("Words", true, false) as Label
	if words != null:
		words.theme_type_variation = Th.TEXT_VARIATIONS.get("label_strong", "TextLabelStrong")
	_fit_strip(_hint, 4000.0)
	var slot := _hint_slot_px(_hint.size.x * dp_scale, _hint.size.y * dp_scale)
	var max_w := slot.size.x / dp_scale
	if _hint.size.x > max_w + 0.5 and words != null:
		# Still too wide for any gap (a long hint on a phone): the smaller type, then a second line.
		words.theme_type_variation = Th.TEXT_VARIATIONS.get("caption", "TextCaption")
		_fit_strip(_hint, max_w)
	_hint.position = Vector2(roundf(slot.get_center().x / dp_scale - _hint.size.x * 0.5), roundf(slot.position.y / dp_scale))


func _draw_ring() -> void:
	if _ring_rect.size == Vector2.ZERO:
		return
	var r := Rect2(_ring_rect.position / dp_scale, _ring_rect.size / dp_scale)
	var pulse := 0.0 if reduced else 0.5 + 0.5 * sin(_clock * 5.0)
	var radius := maxf(r.size.x, r.size.y) * 0.5 + 6.0 + pulse * 4.0
	_ring.draw_arc(r.get_center(), radius, 0.0, TAU, 48, Color(T.TEAL, 0.9), 3.0, true)


# --- Hold to skip --------------------------------------------------------------------

## The hold ring's fill (0..1); shows the hint words for a few seconds at a scene's start.
func set_hold(k: float) -> void:
	_hold_k = k
	_hold.queue_redraw()


func show_hold_words(text: String, seconds: float = 3.0) -> void:
	_hold_label.text = text
	_hold_label_left = seconds
	_arrange()


func clear_hold_words() -> void:
	_hold_label_left = 0.0
	_hold_label.text = ""
	_hold.queue_redraw()


## Where the words and the ring stand, on screen (tests).
func hold_rect_px() -> Rect2:
	if _hold_label.text.is_empty():
		return Rect2()
	var r := Rect2(_hold_label.position, _hold_label.size).merge(Rect2(_hold.position, _hold.size))
	return Rect2(r.position * dp_scale, r.size * dp_scale)


func _draw_hold() -> void:
	var c := _hold.size * 0.5
	var r := _hold.size.x * 0.5 - 3.0
	if _hold_k <= 0.0 and _hold_label_left <= 0.0:
		return
	_hold.draw_arc(c, r, 0.0, TAU, 40, Color(T.WHITE, 0.18), 3.0, true)
	if _hold_k > 0.0:
		_hold.draw_arc(c, r, -PI * 0.5, -PI * 0.5 + TAU * _hold_k, 40, T.EMBER, 3.0, true)


## True: time moves only through tick(dt) (the opening's manual mode: tests and captures).
var manual := false


func _process(delta: float) -> void:
	if not manual:
		tick(delta)


func tick(delta: float) -> void:
	_clock += delta
	var target := 1.0 if bars_on else 0.0
	if not is_equal_approx(_bar_k, target):
		_bar_k = move_toward(_bar_k, target, delta * 1.6)
		_place_bars()
		_place_line()
	if not is_equal_approx(_fade.color.a, _fade_to):
		_fade.color.a = move_toward(_fade.color.a, _fade_to, delta * _fade_speed)
	if _hint != null and is_instance_valid(_hint):
		_place_hint()
	if _line != null and is_instance_valid(_line):
		_place_line()
		_line_left -= delta
		if _line_left <= 0.0:
			var gone := _line
			_line = null
			if reduced:
				gone.queue_free()
			else:
				Motion.leave(gone, T.BASE, true)
	if _hold_label_left > 0.0:
		_hold_label_left -= delta
		_hold_label.modulate.a = clampf(_hold_label_left, 0.0, 1.0)
		_hold.queue_redraw()
	if _ring_rect.size != Vector2.ZERO and not reduced:
		_ring.queue_redraw()
