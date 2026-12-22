extends RefCounted
## Controls the engine does not draw the way the style needs, drawn from
## vector shapes so they stay sharp at every scale. Made through style.gd's
## builders; refer to them by path, e.g. Widgets.Switch.

const T := preload("res://games/unleashed/style/tokens.gd")
const Icons := preload("res://games/unleashed/style/icons.gd")
const Th := preload("res://games/unleashed/style/theme.gd")
const Motion := preload("res://games/unleashed/style/motion.gd")


## An icon from the set, drawn at the exact pixel size it covers on screen.
class IconView extends Control:
	var icon := "about":
		set(v):
			icon = v
			queue_redraw()
	var colour := T.WHITE:
		set(v):
			colour = v
			queue_redraw()

	func _init(icon_name: String = "about", dp: int = T.ICON, tint: Color = T.WHITE) -> void:
		icon = icon_name
		colour = tint
		custom_minimum_size = Vector2(dp, dp)
		size = Vector2(dp, dp)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_meta("style_icon", icon_name)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_TRANSFORM_CHANGED or what == NOTIFICATION_RESIZED:
			queue_redraw()

	func _ready() -> void:
		set_notify_transform(true)

	func _draw() -> void:
		var side := minf(size.x, size.y)
		var s := get_global_transform_with_canvas().get_scale()
		var px := maxi(8, roundi(side * maxf(absf(s.x), 0.01)))
		var rect := Rect2((size - Vector2(side, side)) * 0.5, Vector2(side, side))
		draw_texture_rect(Icons.texture(icon, px), rect, false, colour)


## A button whose content is a child container (list rows, card buttons):
## it is as big as its content plus padding, so containers lay it out right.
## Button works out its own minimum size in the engine and never asks a
## script, so the content's size is kept in custom_minimum_size instead: the
## size a caller sets stays the floor, and the button grows taller when its
## content needs more (a wrapped line, a larger text size); never wider.
class ContentButton extends Button:
	var padding := Vector4(16, 12, 16, 12)  ## left, top, right, bottom
	var _floor := Vector2.ZERO
	var _applied := Vector2(-1, -1)
	var _fit_queued := false

	func set_content(c: Control) -> void:
		c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		c.offset_left = padding.x
		c.offset_top = padding.y
		c.offset_right = -padding.z
		c.offset_bottom = -padding.w
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(c)
		c.minimum_size_changed.connect(_queue_fit)
		c.resized.connect(_queue_fit)
		fit_content()

	func content() -> Control:
		return get_child(0) as Control if get_child_count() > 0 else null

	## The size the content needs, padding included.
	func content_size() -> Vector2:
		var c := content()
		if c == null:
			return Vector2.ZERO
		return c.get_combined_minimum_size() + Vector2(padding.x + padding.z, padding.y + padding.w)

	## Grows the button to its content (never below the size the caller set).
	func fit_content() -> void:
		_fit_queued = false
		if custom_minimum_size != _applied:
			_floor = custom_minimum_size
		# Only the height grows: the width is the container's to give, so a row
		# never runs past its column (its words wrap or trim instead).
		var need := content_size()
		var want := Vector2(_floor.x, maxf(_floor.y, need.y))
		_applied = want
		if custom_minimum_size != want:
			custom_minimum_size = want

	func _queue_fit() -> void:
		if not _fit_queued:
			_fit_queued = true
			fit_content.call_deferred()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_THEME_CHANGED or what == NOTIFICATION_ENTER_TREE:
			_queue_fit()


## A switch: a pill track with a knob; teal when on. Toggle-mode Button so
## touch, mouse, keys and pads all work; 56 x 48 dp hit area.
class Switch extends Button:
	var _t := 0.0

	func _init(on: bool = false) -> void:
		toggle_mode = true
		button_pressed = on
		_t = 1.0 if on else 0.0
		theme_type_variation = "Switch"
		custom_minimum_size = Vector2(56, T.TAP_MIN)
		focus_mode = Control.FOCUS_ALL
		toggled.connect(_on_toggled)
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)
		focus_entered.connect(queue_redraw)
		focus_exited.connect(queue_redraw)

	func _on_toggled(on: bool) -> void:
		var tw := Motion.tween(self, Tween.EASE_IN_OUT)
		tw.tween_method(func(v: float) -> void:
			_t = v
			queue_redraw(), _t, 1.0 if on else 0.0, T.BASE)

	func _draw() -> void:
		var track := Rect2(Vector2((size.x - 52) * 0.5, (size.y - 32) * 0.5), Vector2(52, 32))
		var off_fill := T.SURFACE_3
		var on_fill := T.TEAL
		var fill := off_fill.lerp(on_fill, _t)
		if _t > 0.0 and _t < 1.0:
			fill = on_fill if _t > 0.5 else off_fill
		var hovered := is_hovered() and not disabled
		var border := T.LINE_STRONG if _t < 0.5 else Color(0, 0, 0, 0)
		if hovered and _t < 0.5:
			border = T.TEXT_2
		var k := 0.46 if disabled else 1.0
		fill.a *= k
		border.a *= k
		draw_style_box(Th.flat(fill, T.RADIUS_PILL, border, T.BORDER if border.a > 0.0 else 0), track)
		var d := 24.0
		var x := lerpf(track.position.x + 4, track.end.x - 4 - d, _t)
		var knob := Rect2(Vector2(x, track.position.y + 4), Vector2(d, d))
		var knob_fill := T.NEAR_BLACK if _t >= 0.5 else T.WHITE
		knob_fill.a *= k
		draw_style_box(Th.flat(knob_fill, T.RADIUS_PILL), knob)
		if has_focus():
			draw_style_box(Th.focus_ring(T.RADIUS_PILL), track)


## The knob of a style slider: drawn by the slider's child so it is vector
## sharp; follows the value and shows the focus ring.
class SliderKnob extends Control:
	var _hover := false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_preset(Control.PRESET_FULL_RECT)
		var s := get_parent() as Range
		s.value_changed.connect(func(_v: float) -> void: queue_redraw())
		s.focus_entered.connect(queue_redraw)
		s.focus_exited.connect(queue_redraw)
		s.mouse_entered.connect(func() -> void:
			_hover = true
			queue_redraw())
		s.mouse_exited.connect(func() -> void:
			_hover = false
			queue_redraw())
		s.resized.connect(queue_redraw)

	func _draw() -> void:
		var s := get_parent() as HSlider
		var g := float(T.ICON)
		var ratio := 0.0 if s.max_value <= s.min_value else (s.value - s.min_value) / (s.max_value - s.min_value)
		var cx := g * 0.5 + (s.size.x - g) * clampf(ratio, 0.0, 1.0)
		var d := 24.0 if _hover else 20.0
		var knob := Rect2(Vector2(cx - d * 0.5, s.size.y * 0.5 - d * 0.5), Vector2(d, d))
		var k := 1.0 if s.editable else 0.46
		draw_style_box(Th.flat(Color(T.WHITE, k), T.RADIUS_PILL, Color(T.NEAR_BLACK, k), 2), knob)
		if s.has_focus():
			draw_style_box(Th.focus_ring(T.RADIUS_PILL), knob)


## A stat bar (garage): value 0..1 in white, the level band behind it.
class StatBar extends Control:
	var value := 0.5
	var band_lo := 0.0
	var band_hi := 0.0
	var colour := T.WHITE

	func _init(v: float = 0.5, lo: float = 0.0, hi: float = 0.0) -> void:
		value = v
		band_lo = lo
		band_hi = hi
		custom_minimum_size = Vector2(160, 8)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var h := 6.0
		var y := (size.y - h) * 0.5
		draw_style_box(Th.flat(T.SURFACE_3, T.RADIUS_PILL), Rect2(0, y, size.x, h))
		if band_hi > band_lo:
			draw_style_box(Th.flat(T.LINE_STRONG, T.RADIUS_PILL), Rect2(size.x * band_lo, y, size.x * (band_hi - band_lo), h))
		draw_style_box(Th.flat(colour, T.RADIUS_PILL), Rect2(0, y, maxf(h, size.x * clampf(value, 0.0, 1.0)), h))


## Level pips: 1 to 5 filled dots out of 5.
class Pips extends Control:
	var filled := 1
	var colour := T.WHITE

	func _init(n: int = 1, tint: Color = T.WHITE) -> void:
		filled = n
		colour = tint
		custom_minimum_size = Vector2(5 * 6 + 4 * 4, 8)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		for i in 5:
			var r := Rect2(i * 10.0, (size.y - 6.0) * 0.5, 6.0, 6.0)
			if i < filled:
				draw_style_box(Th.flat(colour, T.RADIUS_PILL), r)
			else:
				draw_style_box(Th.flat(Color(0, 0, 0, 0), T.RADIUS_PILL, T.LINE_STRONG, 1), r)


## A row of tabs: toggle buttons in one group, an ember underline on the
## chosen one. Left and right (or the pad's shoulder buttons via the screen)
## move between them.
class TabRow extends HBoxContainer:
	signal tab_changed(index: int)
	var group := ButtonGroup.new()

	func _init() -> void:
		add_theme_constant_override("separation", T.S1)

	func add_tab(text: String) -> Button:
		var b := Button.new()
		b.text = text
		b.toggle_mode = true
		b.button_group = group
		b.theme_type_variation = "Tab"
		b.custom_minimum_size = Vector2(T.TAP_MIN, T.TAP_MIN)
		b.focus_mode = Control.FOCUS_ALL
		var index := get_child_count()
		b.pressed.connect(func() -> void: tab_changed.emit(index))
		add_child(b)
		if index == 0:
			b.button_pressed = true
		return b

	func select(index: int) -> void:
		if index >= 0 and index < get_child_count():
			(get_child(index) as Button).button_pressed = true
			tab_changed.emit(index)

	func selected() -> int:
		for i in get_child_count():
			if (get_child(i) as Button).button_pressed:
				return i
		return -1


## A dialog: scrim over the screen and a centred panel. open() animates in,
## close() out; chosen(index) reports the action picked.
class Dialog extends Control:
	signal chosen(index: int)
	var panel: PanelContainer
	var scrim: ColorRect

	func open() -> void:
		visible = true
		var tw := Motion.tween(self, Tween.EASE_OUT).set_parallel(true)
		scrim.modulate.a = 0.0
		panel.modulate.a = 0.0
		panel.pivot_offset = panel.size * 0.5
		panel.scale = Vector2(0.96, 0.96)
		tw.tween_property(scrim, "modulate:a", 1.0, T.SCREEN)
		tw.tween_property(panel, "modulate:a", 1.0, T.SCREEN)
		tw.tween_property(panel, "scale", Vector2.ONE, T.SCREEN)

	func close(free_after: bool = true) -> void:
		var tw := Motion.tween(self, Tween.EASE_IN)
		tw.tween_property(self, "modulate:a", 0.0, T.BASE)
		if free_after:
			tw.tween_callback(queue_free)
		else:
			tw.tween_callback(func() -> void:
				visible = false
				modulate.a = 1.0)


## A toast: a short message that slides in at the top, holds 3 s, leaves.
class Toast extends PanelContainer:
	func show_in(host: Control, top: float = T.SAFE_PHONE) -> void:
		host.add_child(self)
		await get_tree().process_frame
		position = Vector2((host.size.x - size.x) * 0.5, top)
		Motion.enter(self, -T.S4, T.SCREEN)
		await get_tree().create_timer(T.SCREEN + T.TOAST_HOLD).timeout
		if is_inside_tree():
			Motion.leave(self, T.FAST, true)

