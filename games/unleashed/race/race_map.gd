extends Control
## A small race map: the track's centre line and a dot per car (humans in
## their view colour, bigger). Used for the free quarter of a 3 player split.

const RaceCar := preload("res://games/unleashed/race/race_car.gd")
const Shortcuts := preload("res://games/unleashed/ai/shortcuts.gd")
const Profile := preload("res://games/unleashed/progress/profile.gd")

var manager: Node
var colours := {}
var _line := PackedVector2Array()
var _lo := Vector2.ZERO
var _hi := Vector2.ONE
var _cuts: RefCounted = null
## Each shortcut's centre line as map points (x, z): [key, id, points].
var _cut_lines: Array = []


func bind(race_manager: Node, human_colours: Dictionary) -> void:
	manager = race_manager
	colours = human_colours
	var centre: Array = (manager.get("track") as Node3D).get("centre")
	_line = PackedVector2Array()
	_lo = Vector2(INF, INF)
	_hi = -_lo
	for row: Array in centre:
		var p := Vector2(float(row[0]), float(row[2]))
		_line.append(p)
		_lo = _lo.min(p)
		_hi = _hi.max(p)
	# The track's hidden shortcuts: kept, but drawn only once the profile holds their found key.
	_cut_lines = []
	_cuts = Shortcuts.for_track(manager.get("track"))
	for k in _cuts.count():
		var cut: Dictionary = _cuts.get_cut(k)
		var pts := PackedVector2Array()
		for q: Vector3 in (cut["pts"] as PackedVector3Array):
			pts.append(Vector2(q.x, q.z))
		_cut_lines.append([str(cut["key"]), str(cut["id"]), pts])


func _process(_delta: float) -> void:
	queue_redraw()


func _map(p: Vector2) -> Vector2:
	var area := size * 0.84
	var span := (_hi - _lo)
	var k := minf(area.x / maxf(span.x, 1.0), area.y / maxf(span.y, 1.0))
	return size * 0.5 + (p - (_lo + _hi) * 0.5) * k


## The shortcuts the profile says were found (by id): the ones the map draws.
func drawn_cut_ids() -> Array:
	var found := _found_keys()
	var out := []
	for row: Array in _cut_lines:
		if str(row[0]) != "" and found.has(row[0]):
			out.append(row[1])
	return out


func _found_keys() -> Array:
	var profile: RefCounted = Profile.shared()
	if profile == null:
		return []
	return (profile.get("data") as Dictionary).get("shortcuts_found", [])


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.05, 0.06, 0.08, 1.0))
	if manager == null or _line.size() < 2:
		return
	var pts := PackedVector2Array()
	for p in _line:
		pts.append(_map(p))
	pts.append(pts[0])
	draw_polyline(pts, Color(1, 1, 1, 0.55), 3.0, true)
	# A found shortcut: thinner than the lap and dashed.
	var found := _found_keys()
	for row: Array in _cut_lines:
		if str(row[0]) == "" or not found.has(row[0]):
			continue
		var cp: PackedVector2Array = row[2]
		# Dashes: five of its points drawn, three left out.
		var i := 0
		while i < cp.size() - 1:
			var dash := PackedVector2Array()
			for j in range(i, mini(i + 5, cp.size())):
				dash.append(_map(cp[j]))
			draw_polyline(dash, Color(1, 1, 1, 0.5), 1.5, true)
			i += 8
	for c: RaceCar in manager.get("cars"):
		if c.eliminated:
			continue
		var p := c.position()
		var at := _map(Vector2(p.x, p.z))
		var human := colours.has(c.id)
		draw_circle(at, 9.0 if human else 5.0, colours.get(c.id, Color(1, 1, 1, 0.8)))
