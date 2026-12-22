extends Control
## The menus' backdrop: a road at the edge of the day (night sky, a low ember
## sun on the horizon, lane lines running to it) with the graphic layer over it,
## two flat sharp ribbons of light, ember for Charge and teal for boost.

const Look := preload("res://games/unleashed/ui/menus/look.gd")

var _t := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 0.0 or h <= 0.0:
		return
	var horizon := h * 0.58
	# Sky: night above, a warm band at the horizon.
	var sky := PackedColorArray([Look.NIGHT, Look.NIGHT, Look.NIGHT.lerp(Look.EMBER, 0.10), Look.NIGHT.lerp(Look.EMBER, 0.22)])
	draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, horizon), Vector2(0, horizon)]),
			PackedColorArray([sky[0], sky[1], sky[3], sky[2]]))
	# The low sun, a soft disc on the horizon.
	var sun := Vector2(w * 0.72, horizon)
	for i in 6:
		draw_circle(sun, h * (0.05 + 0.05 * i), Color(Look.EMBER, 0.10 - 0.014 * i))
	# Road: dark ground with lane lines running to the vanishing point.
	draw_polygon(PackedVector2Array([Vector2(0, horizon), Vector2(w, horizon), Vector2(w, h), Vector2(0, h)]),
			PackedColorArray([Look.PANEL, Look.PANEL, Look.NIGHT, Look.NIGHT]))
	var vanish := Vector2(w * 0.62, horizon)
	for k in [-3.0, -1.0, 1.0, 3.0]:
		draw_line(vanish, Vector2(vanish.x + k * w * 0.35, h), Color(Look.WHITE, 0.05), 2.0, true)
	# Moving dashes on the centre line.
	var phase := fmod(_t * 0.6, 1.0)
	for i in 8:
		var a := pow((float(i) + phase) / 8.0, 2.0)
		var b := pow((float(i) + phase + 0.45) / 8.0, 2.0)
		draw_line(vanish.lerp(Vector2(vanish.x, h), a), vanish.lerp(Vector2(vanish.x, h), b), Color(Look.WHITE, 0.10), 1.0 + 6.0 * a, true)
	# The graphic layer: two flat ribbons sweeping in from the left.
	_ribbon(h * 0.70, h * 0.10, Look.EMBER, 0.0)
	_ribbon(h * 0.77, h * 0.05, Look.TEAL, 1.7)


func _ribbon(y: float, lift: float, color: Color, offset: float) -> void:
	var w := size.x
	var pts := PackedVector2Array()
	var thick := maxf(3.0, size.y * 0.007)
	var steps := 24
	for i in steps + 1:
		var x := w * float(i) / steps
		var wave := sin(float(i) * 0.35 + _t * 0.5 + offset) * lift * 0.25
		pts.append(Vector2(x, y - lift * (float(i) / steps) + wave))
	var top := PackedVector2Array()
	var bottom := PackedVector2Array()
	for i in pts.size():
		var taper := thick * (0.3 + 0.7 * float(i) / pts.size())
		top.append(pts[i] - Vector2(0, taper))
		bottom.append(pts[i] + Vector2(0, taper))
	bottom.reverse()
	top.append_array(bottom)
	draw_colored_polygon(top, Color(color, 0.85))
	draw_polyline(pts, Color(color, 0.18), thick * 5.0, true)
