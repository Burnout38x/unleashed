extends RefCounted
## Sizes for the race display and results: everything is laid out in density
## independent pixels (dp, 160 per inch) and drawn at a scale that is never
## below the screen's real dp size, so text written at 12 dp is never smaller
## than 12 dp on a phone, while a big desktop window still gets big type.

## Height of the design canvas (dp) the layout is drawn for; bigger screens scale up.
const DESIGN_SHORT_SIDE := 400.0


## Canvas units that make one dp on this screen.
static func px_per_dp(viewport: Viewport) -> float:
	var dpi := float(DisplayServer.screen_get_dpi())
	if dpi <= 0.0:
		dpi = 160.0
	var canvas_scale := screen_px_per_unit(viewport)
	if canvas_scale <= 0.0:
		canvas_scale = 1.0
	return (dpi / 160.0) / canvas_scale


## Screen pixels per canvas unit of a viewport: its own stretch, and for a
## split screen view (a SubViewport in a SubViewportContainer) the container's
## scale and the window's stretch above it.
static func screen_px_per_unit(viewport: Viewport) -> float:
	var s := viewport.get_final_transform().get_scale().x
	if viewport is SubViewport and viewport.get_parent() is SubViewportContainer:
		var box := viewport.get_parent() as SubViewportContainer
		var shrink := float(maxi(box.stretch_shrink, 1))
		s *= box.get_global_transform_with_canvas().get_scale().x * shrink
		var outer := box.get_viewport()
		if outer != null and outer != viewport:
			s *= screen_px_per_unit(outer)
	return s


## The scale to draw a dp layout at: at least one dp per dp, more when the window is big.
static func scale_for(viewport: Viewport) -> float:
	var size := viewport.get_visible_rect().size
	var by_window := minf(size.x, size.y) / DESIGN_SHORT_SIDE
	return maxf(px_per_dp(viewport), by_window)


static func label(text: String, size_dp: int, color: Color, outline: bool = true) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size_dp)
	l.add_theme_color_override("font_color", color)
	if outline:
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
		l.add_theme_constant_override("outline_size", maxi(2, size_dp / 8))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func button(text: String, size_dp: int, min_size: Vector2) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size_dp)
	b.custom_minimum_size = min_size
	b.size = min_size
	b.focus_mode = Control.FOCUS_ALL
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.1, 0.11, 0.13, 0.85)
	normal.border_color = Color(1, 1, 1, 0.35)
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(8)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.2, 0.22, 0.26, 0.95)
	var focus := normal.duplicate() as StyleBoxFlat
	focus.border_color = Color(1.0, 0.6, 0.2)
	focus.set_border_width_all(3)
	focus.draw_center = false
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(1.0, 0.55, 0.15, 0.9)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("focus", focus)
	b.add_theme_stylebox_override("pressed", pressed)
	return b


## Smallest font among the Labels and Buttons under root, in dp, at scale (canvas units per layout unit).
static func smallest_text_dp(root: Node, scale: float, per_dp: float) -> float:
	var smallest := INF
	for node in _all(root):
		if (node is Label or node is Button) and not (node as Control).text.is_empty():
			var c := node as Control
			smallest = minf(smallest, c.get_theme_font_size("font_size") * scale / per_dp)
	return smallest


## Smallest Button side under root, in dp.
static func smallest_target_dp(root: Node, scale: float, per_dp: float) -> float:
	var smallest := INF
	for node in _all(root):
		if node is Button:
			var b := node as Button
			var side := minf(maxf(b.size.x, b.custom_minimum_size.x), maxf(b.size.y, b.custom_minimum_size.y))
			smallest = minf(smallest, side * scale / per_dp)
	return smallest


static func format_time(seconds: float) -> String:
	if seconds < 0.0:
		return "--:--.---"
	var m := int(seconds / 60.0)
	var s := seconds - m * 60.0
	return "%d:%06.3f" % [m, s]


static func ordinal(n: int) -> String:
	var suffix := "th"
	if n % 100 < 11 or n % 100 > 13:
		match n % 10:
			1:
				suffix = "st"
			2:
				suffix = "nd"
			3:
				suffix = "rd"
	return "%d%s" % [n, suffix]


static func _all(root: Node) -> Array:
	var out: Array = [root]
	for child in root.get_children():
		out.append_array(_all(child))
	return out
