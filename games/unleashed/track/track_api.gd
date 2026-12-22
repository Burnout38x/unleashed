extends Node3D
## The Track API (DESIGN.md section 9). Every track, the grey test track
## (scripts/track.gd extends this file) and tracks loaded from track.json
## (track/track_loader.gd), answers these, and nothing else in the game should
## need more:
##
##   length                    loop length (m)
##   point_at(s)               centre line point at distance s from the start line
##   tangent_at(s)             unit direction of travel at s
##   width_at(s)               road width at s (m)
##   nearest_s(pos, hint_s)    distance along the loop nearest a position; pass the
##                             last answer as hint_s (or -1 for a full search)
##   speed_at(s, drive_type)   speed profile (m/s): what a clean lap carries at s;
##                             drive_type "wheels" (default) or "hover" (its own profile)
##   race_offset_at(s)         racing line, metres left (+) or right (-) of centre
##   spawn(i)                  grid pose i (0 = pole) on the road surface, facing
##                             along the track; lift a car by its ride height.
##                             track.json spawns are [x, y, z, yaw]: yaw in degrees
##                             about +Y, 0 = facing -Z (Godot forward)
##   surface_height(pos)       height of the drivable surface under a position
##   surface_at(pos)           "road_", "kerb_", "grass_", "gravel_" or "water_": a collider
##                             named with a surface prefix under pos wins, then hover lanes,
##                             then road (inside the width), kerb (1 m beyond), grass
##   in_bounds(pos, drive_type) false once a car has left the world; a wheeled car inside a
##                             hover lane is out of bounds too
##   checkpoint_s              distances of the checkpoints; [0] is the start line (0.0)
##   gate_s                    distances of the Supply Gates
##   hover_lanes               [[s0, s1, side, surface]]: side +1 left / -1 right of the road
##                             (or "left" / "right"); in bounds for hover cars only
##   updraft_gap               [s0, s1] or [] (Halo's Updraft gap)
##   sprints                   Sprint layouts on this track: [[s0, s1], ...] point to point
##   loop                      false for an open (point to point) track.json ("loop": false)
##
## Extras: centre (the samples [[x, y, z, width]], about every 2 m, the same
## shape as track.json's "centre"), left_at(s), lateral_at(pos, s),
## race_point_at(s), height_at(s), blocked_shortcuts, reference_lap_time(),
## to_dict() (a track.json dictionary).
##
## s always wraps on a loop: any real number is accepted and taken modulo length.
## On an open track s is clamped to 0..length.

const CENTRE_STEP := 2.0
## Speed profile from curvature when a track gives none: sideways grip used,
## the fastest the profile goes, and the braking and acceleration between.
const PROFILE_LATERAL_ACCEL := 17.5
const PROFILE_TOP_SPEED := 60.0
const PROFILE_BRAKE := 12.0
const PROFILE_ACCEL := 7.0
## Racing line from curvature: how far from the edge it stays (m), and the
## window the curvature is averaged over (m).
const LINE_EDGE_MARGIN := 2.2
const LINE_WINDOW := 24.0
## nearest_s with a hint searches this far either side of it first (m).
const NEAREST_WINDOW := 40.0
const NEAREST_ROAD_MARGIN := 6.0
## Hover profile from section 4C: grip × 0.77, brakes 15 against 18 m/s².
const HOVER_GRIP_SCALE := 0.77
const HOVER_BRAKE_SCALE := 0.8333
const HOVER_LANE_WIDTH := 10.0
const KERB_WIDTH := 1.0
const SURFACES := ["road_", "kerb_", "grass_", "gravel_", "water_"]

## Length of the loop in metres.
var length := 0.0
## Distance along the loop of each checkpoint; checkpoint 0 is the start line (s = 0).
var checkpoint_s: Array[float] = []
## Distance along the loop of each Supply Gate.
var gate_s: Array[float] = []
## Spans [[s0, s1], ...] a car may not skip.
var blocked_shortcuts: Array = []
## Centre samples [[x, y, z, width], ...] about every 2 m, in order from the start line.
var centre: Array = []
## Track id ("grey" for the test track).
var track_id := ""
## Optional medal times for Time attack (seconds for the whole race), by medal name.
var medal_times := {}
## False for an open, point to point track.
var loop := true
var hover_lanes: Array = []
var updraft_gap: Array = []
var sprints: Array = []
## Other track.json keys kept as given (cams, traffic, low_roofs, ...).
var extra := {}

var _cp := PackedVector3Array()
var _cs := PackedFloat64Array()
var _cw := PackedFloat32Array()
var _ct := PackedVector3Array()
var _speed := PackedFloat32Array()
var _hover_speed := PackedFloat32Array()
var _offset := PackedFloat32Array()
var _spawns: Array[Transform3D] = []
var _lo := Vector3.ZERO
var _hi := Vector3.ZERO


## Builds the API from centre samples [[x, y, z, width]] and the optional keys of
## a track.json: length_m, race, speed_kmh, checkpoints, spawns, gates,
## blocked_shortcuts, medals.
func setup_track(samples: Array, opts: Dictionary = {}) -> void:
	_cp = PackedVector3Array()
	_cs = PackedFloat64Array()
	_cw = PackedFloat32Array()
	loop = bool(opts.get("loop", str(opts.get("layout", "")) != "sprint"))
	for row: Array in samples:
		_cp.append(Vector3(float(row[0]), float(row[1]), float(row[2])))
		_cw.append(float(row[3]) if row.size() > 3 else 12.0)
	# A closed loop may repeat the first sample at the end: drop it.
	if loop and _cp.size() > 2 and _cp[0].distance_to(_cp[_cp.size() - 1]) < 0.5:
		_cp.remove_at(_cp.size() - 1)
		_cw.remove_at(_cw.size() - 1)
	var n := _cp.size()
	assert(n >= 3, "a track needs at least 3 centre samples")
	var run := 0.0
	for i in n:
		_cs.append(run)
		if loop or i < n - 1:
			run += _cp[i].distance_to(_cp[(i + 1) % n])
	var want := float(opts.get("length_m", 0.0))
	if want > 0.0 and absf(want - run) > 0.001:
		for i in n:
			_cs[i] = _cs[i] * want / run
		run = want
	length = run
	centre = []
	for i in n:
		centre.append([_cp[i].x, _cp[i].y, _cp[i].z, _cw[i]])
	_ct = PackedVector3Array()
	for i in n:
		var a := _cp[(i - 1 + n) % n] if (loop or i > 0) else _cp[i]
		var b := _cp[(i + 1) % n] if (loop or i < n - 1) else _cp[i]
		_ct.append((b - a).normalized())
	_lo = Vector3(INF, INF, INF)
	_hi = -_lo
	for p in _cp:
		_lo = _lo.min(p)
		_hi = _hi.max(p)
	_speed = _build_speed(opts.get("speed_kmh", []), PROFILE_LATERAL_ACCEL, PROFILE_BRAKE)
	_hover_speed = _build_speed(opts.get("hover_speed_kmh", []), PROFILE_LATERAL_ACCEL * HOVER_GRIP_SCALE,
			PROFILE_BRAKE * HOVER_BRAKE_SCALE)
	_build_offsets(opts.get("race", []))
	checkpoint_s = _distances(opts.get("checkpoints", []))
	if checkpoint_s.is_empty():
		for k in 8:
			checkpoint_s.append(length * k / 8.0)
	if checkpoint_s[0] > 0.01:
		checkpoint_s.insert(0, 0.0)
	gate_s = _distances(opts.get("gates", []))
	blocked_shortcuts = []
	for span: Array in opts.get("blocked_shortcuts", []):
		blocked_shortcuts.append([fposmod(float(span[0]), length), fposmod(float(span[1]), length)])
	_spawns = []
	for row: Array in opts.get("spawns", []):
		var pos := Vector3(float(row[0]), float(row[1]), float(row[2]))
		var yaw := deg_to_rad(float(row[3])) if row.size() > 3 else 0.0
		_spawns.append(Transform3D(Basis(Vector3.UP, yaw), pos))
	medal_times = opts.get("medals", {}).duplicate()
	hover_lanes = []
	for lane: Array in opts.get("hover_lanes", []):
		var side: Variant = lane[2] if lane.size() > 2 else 1.0
		var sign := 1.0
		if side is String:
			sign = -1.0 if str(side) == "right" else 1.0
		else:
			sign = signf(float(side)) if float(side) != 0.0 else 1.0
		hover_lanes.append([float(lane[0]), float(lane[1]), sign, str(lane[3]) if lane.size() > 3 else "water_"])
	updraft_gap = (opts.get("updraft_gap", []) as Array).duplicate()
	sprints = []
	for span: Array in opts.get("sprints", []):
		sprints.append([float(span[0]), float(span[1])])
	extra = {}
	for key: String in ["cams", "traffic", "low_roofs", "hover_race", "line_hover", "place", "variants", "name"]:
		if opts.has(key):
			extra[key] = opts[key]


# --- The API ---------------------------------------------------------------

func point_at(s: float) -> Vector3:
	var i := _index(s)
	var f := _frac(s, i)
	return _cp[i].lerp(_cp[_next(i)], f)


func tangent_at(s: float) -> Vector3:
	var i := _index(s)
	var f := _frac(s, i)
	return _ct[i].lerp(_ct[_next(i)], f).normalized()


func width_at(s: float) -> float:
	var i := _index(s)
	return lerpf(_cw[i], _cw[_next(i)], _frac(s, i))


func speed_at(s: float, drive_type: String = "wheels") -> float:
	var i := _index(s)
	var prof := _hover_speed if drive_type == "hover" else _speed
	return lerpf(prof[i], prof[_next(i)], _frac(s, i))


func race_offset_at(s: float) -> float:
	var i := _index(s)
	return lerpf(_offset[i], _offset[_next(i)], _frac(s, i))


## Distance along the loop nearest pos. With a hint (the previous answer) only
## the stretch around it is searched, unless pos is well off the road there.
func nearest_s(pos: Vector3, hint_s: float = -1.0) -> float:
	var n := _cp.size()
	if hint_s >= 0.0:
		var centre_i := _index(hint_s)
		var reach := int(ceil(NEAREST_WINDOW / CENTRE_STEP)) + 1
		var lo := centre_i - reach
		var hi := centre_i + reach
		if not loop:
			lo = maxi(lo, 0)
			hi = mini(hi, n - 2)
		var best := _best_segment(pos, lo, hi)
		var s_local: float = best[0]
		if sqrt(best[1]) <= width_at(s_local) * 0.5 + NEAREST_ROAD_MARGIN:
			return s_local
	var best_all := _best_segment(pos, 0, n - 1 if loop else n - 2)
	return best_all[0]


func spawn(i: int) -> Transform3D:
	if i >= 0 and i < _spawns.size():
		return _spawns[i]
	return _grid_pose(i)


## Height of the road under pos: the centre line's height at the nearest point.
func surface_height(pos: Vector3) -> float:
	return height_at(nearest_s(pos))


func in_bounds(pos: Vector3, drive_type: String = "wheels") -> bool:
	var margin := 200.0
	var inside := pos.x > _lo.x - margin and pos.x < _hi.x + margin and pos.z > _lo.z - margin and pos.z < _hi.z + margin \
			and pos.y > _lo.y - 10.0 and pos.y < _hi.y + 80.0
	return inside and (drive_type == "hover" or hover_lane_at(pos) < 0)


func surface_at(pos: Vector3) -> String:
	var named := _collider_surface(pos)
	if not named.is_empty():
		return named
	var lane := hover_lane_at(pos)
	if lane >= 0:
		return str(hover_lanes[lane][3])
	var s := nearest_s(pos)
	var lat := absf(lateral_at(pos, s))
	var half := width_at(s) * 0.5
	if lat <= half:
		return "road_"
	if lat <= half + KERB_WIDTH:
		return "kerb_"
	return "grass_"


## Index of the hover lane under pos, or -1.
func hover_lane_at(pos: Vector3) -> int:
	if hover_lanes.is_empty():
		return -1
	var s := nearest_s(pos)
	var lat := lateral_at(pos, s)
	var half := width_at(s) * 0.5
	for i in hover_lanes.size():
		var lane: Array = hover_lanes[i]
		if not _s_in_span(s, float(lane[0]), float(lane[1])):
			continue
		var side := float(lane[2])
		var out := lat * side - half
		if out > 0.0 and out <= HOVER_LANE_WIDTH:
			return i
	return -1


## True when s lies inside the span s0..s1 (wrapping on a loop).
func _s_in_span(s: float, s0: float, s1: float) -> bool:
	if not loop or s1 >= s0:
		return s >= s0 and s <= s1
	return s >= s0 or s <= s1


## A collider under pos whose name starts with a surface prefix (track.glb's
## -colonly meshes are named by their material): that surface, else "".
func _collider_surface(pos: Vector3) -> String:
	if not is_inside_tree():
		return ""
	var space := get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 2.0, pos + Vector3.DOWN * 4.0, 1))
	if hit.is_empty() or hit.get("collider") == null:
		return ""
	var node: Node = hit["collider"]
	for name_: String in [str(node.name), str(node.get_meta("surface", ""))]:
		for prefix: String in SURFACES:
			if name_.to_lower().begins_with(prefix):
				return prefix
	return ""


# --- Extras ----------------------------------------------------------------

## Unit vector to the left of travel at s (flat).
func left_at(s: float) -> Vector3:
	return Vector3.UP.cross(tangent_at(s)).normalized()


## Signed distance of pos from the centre line at s (+ = left of travel).
func lateral_at(pos: Vector3, s: float) -> float:
	var d := pos - point_at(s)
	d.y = 0.0
	return d.dot(left_at(s))


## The racing line's point at s.
func race_point_at(s: float) -> Vector3:
	return point_at(s) + left_at(s) * race_offset_at(s)


## Height of the road at distance s (the grey track adds its jump here).
func height_at(s: float) -> float:
	return point_at(s).y


## Seconds for one lap at the speed profile (an open track: start to end).
func reference_lap_time(drive_type: String = "wheels") -> float:
	return reference_time(0.0, length, drive_type)


## Seconds from s0 to s1 (forwards) at the speed profile.
func reference_time(s0: float, s1: float, drive_type: String = "wheels") -> float:
	var t := 0.0
	var d := 0.0
	var span := s1 - s0
	while d < span:
		var piece := minf(2.0, span - d)
		t += piece / maxf(speed_at(s0 + d + piece * 0.5, drive_type), 1.0)
		d += piece
	return t


## The track as a track.json dictionary (format 1).
func to_dict() -> Dictionary:
	var speed_kmh := []
	var hover_kmh := []
	var race := []
	for i in _cp.size():
		speed_kmh.append(snappedf(_speed[i] * 3.6, 0.1))
		hover_kmh.append(snappedf(_hover_speed[i] * 3.6, 0.1))
		race.append(snappedf(_offset[i], 0.01))
	var spawns := []
	for k in maxi(_spawns.size(), 12):
		var t := spawn(k)
		spawns.append([t.origin.x, t.origin.y, t.origin.z, rad_to_deg(_yaw_of(t))])
	var out := {
		"format": 1, "id": track_id, "loop": loop, "hover_speed_kmh": hover_kmh, "hover_lanes": hover_lanes.duplicate(true),
		"updraft_gap": updraft_gap.duplicate(), "sprints": sprints.duplicate(true), "length_m": length, "centre": centre.duplicate(true), "race": race,
		"speed_kmh": speed_kmh, "checkpoints": checkpoint_s.duplicate(), "spawns": spawns,
		"gates": gate_s.duplicate(), "cams": [], "blocked_shortcuts": blocked_shortcuts.duplicate(true),
		"traffic": [], "medals": medal_times.duplicate(),
	}
	for key: String in extra:
		out[key] = extra[key]
	return out


# --- Internals -------------------------------------------------------------

## Yaw (radians) of a pose such that Basis(UP, yaw) faces the same way.
static func _yaw_of(t: Transform3D) -> float:
	var f := -t.basis.z
	return atan2(-f.x, -f.z)


## s on this track: wrapped on a loop, clamped on an open track.
func wrap_s(s: float) -> float:
	return fposmod(s, length) if loop else clampf(s, 0.0, length)


func _next(i: int) -> int:
	return (i + 1) % _cs.size() if loop else mini(i + 1, _cs.size() - 1)


func _index(s: float) -> int:
	var n := _cs.size()
	s = wrap_s(s)
	var i := clampi(int(s / length * n), 0, n - 1)
	while i > 0 and _cs[i] > s:
		i -= 1
	while i < n - 1 and _cs[i + 1] <= s:
		i += 1
	return i


func _seg_len(i: int) -> float:
	var n := _cs.size()
	if i == n - 1:
		return (length - _cs[i]) if loop else 0.0
	return _cs[i + 1] - _cs[i]


func _frac(s: float, i: int) -> float:
	var seg := _seg_len(i)
	if seg <= 0.0:
		return 0.0
	return clampf((wrap_s(s) - _cs[i]) / seg, 0.0, 1.0)


## [s, squared distance] of the point nearest pos on segments from index a to b (wrapping).
func _best_segment(pos: Vector3, a: int, b: int) -> Array:
	var n := _cp.size()
	var best_s := 0.0
	var best_d := INF
	for k in range(a, b + 1):
		var i := posmod(k, n)
		var p0 := _cp[i]
		var p1 := _cp[_next(i)]
		var seg := p1 - p0
		var len2 := seg.length_squared()
		var t := 0.0
		if len2 > 0.0:
			t = clampf((pos - p0).dot(seg) / len2, 0.0, 1.0)
		var d2 := pos.distance_squared_to(p0 + seg * t)
		if d2 < best_d:
			best_d = d2
			best_s = _cs[i] + t * _seg_len(i)
	return [wrap_s(best_s), best_d]


func _distances(list: Array) -> Array[float]:
	var out: Array[float] = []
	for item: Variant in list:
		if item is Array:
			var a: Array = item
			out.append(nearest_s(Vector3(float(a[0]), float(a[1]), float(a[2]))))
		else:
			out.append(fposmod(float(item), length))
	out.sort()
	return out


## Signed curvature at each sample (1/m, + = turning left), averaged over a window.
func _curvature(window: float) -> PackedFloat32Array:
	var n := _cp.size()
	var half := maxi(1, int(round(window * 0.5 / CENTRE_STEP)))
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var a := _ct[(i - half + n) % n]
		var b := _ct[(i + half) % n]
		var dist := 0.0
		for k in range(-half, half):
			dist += _seg_len((i + k + n) % n)
		var angle := atan2(a.cross(b).y, a.dot(b))
		out[i] = angle / maxf(dist, 0.001)
	return out


func _build_speed(given: Array, lateral: float, brake: float) -> PackedFloat32Array:
	var n := _cp.size()
	var sp := PackedFloat32Array()
	sp.resize(n)
	if given.size() == n:
		for i in n:
			sp[i] = float(given[i]) / 3.6
		return sp
	var k := _curvature(6.0)
	for i in n:
		var c := absf(k[i])
		sp[i] = PROFILE_TOP_SPEED if c < 0.0001 else minf(PROFILE_TOP_SPEED, sqrt(lateral / c))
	# Braking into bends (backwards) and accelerating out (forwards), twice round the loop.
	for pass_i in 2:
		for step in n:
			var i := n - 1 - step
			var j := (i + 1) % n
			if not loop and j == 0:
				continue
			sp[i] = minf(sp[i], sqrt(sp[j] * sp[j] + 2.0 * brake * _seg_len(i)))
	for pass_i in 2:
		for i in n:
			var j := (i + 1) % n
			if not loop and j == 0:
				continue
			sp[j] = minf(sp[j], sqrt(sp[i] * sp[i] + 2.0 * PROFILE_ACCEL * _seg_len(i)))
	return sp


func _build_offsets(given: Array) -> void:
	var n := _cp.size()
	_offset = PackedFloat32Array()
	_offset.resize(n)
	if given.size() == n and not (given[0] is Array):
		for i in n:
			_offset[i] = float(given[i])
		return
	if given.size() > 0 and given[0] is Array:
		# A line of points: each centre sample takes the offset of the nearest line point.
		var pts := PackedVector3Array()
		for row: Array in given:
			pts.append(Vector3(float(row[0]), float(row[1]), float(row[2])))
		for i in n:
			var best := pts[0]
			for p in pts:
				if p.distance_squared_to(_cp[i]) < best.distance_squared_to(_cp[i]):
					best = p
			_offset[i] = (best - _cp[i]).dot(Vector3.UP.cross(_ct[i]).normalized())
		return
	# From curvature: inside at the apex, centre on the straights.
	var k := _curvature(LINE_WINDOW)
	for i in n:
		var room := maxf(_cw[i] * 0.5 - LINE_EDGE_MARGIN, 0.0)
		_offset[i] = clampf(k[i] * 120.0, -1.0, 1.0) * room


## Grid behind the start line: two columns, rows 8 m apart, the right column 4 m back.
func _grid_pose(i: int) -> Transform3D:
	var row := i / 2
	var col := i % 2
	var s := length - 8.0 - row * 8.0 - col * 4.0
	var side := 1.0 if col == 0 else -1.0
	var lateral := side * minf(3.5, width_at(s) * 0.25)
	var t := tangent_at(s)
	var pos := point_at(s) + left_at(s) * lateral
	pos.y = height_at(s)
	return Transform3D(Basis.looking_at(t, Vector3.UP), pos)
