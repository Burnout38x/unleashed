extends RefCounted
## The only file in ai/ that knows what a track looks like. Every driver talks to
## the track through the Track API names of DESIGN.md section 9:
##   length, point_at(s), tangent_at(s), width_at(s), nearest_s(pos, hint_s),
##   speed_at(s), race_offset_at(s), spawn(i), surface_height(pos), in_bounds(pos),
##   checkpoint_s, gate_s
## If the track node already has that API (S3's track), calls go straight to it.
## Otherwise (the prototype grey track, scripts/track.gd before S3's API) they
## are answered from its centre line samples: no authored racing line (offset
## 0; the AI works out its own line in racing_line.gd) and a speed profile from
## the centre line's curvature.
## When S3 lands, only this file changes (or the grey branch is deleted).
##
## s is the distance along the centre line from the start line (m). Lateral
## offsets are positive to the left of the direction of travel.

const SAMPLE := 2.0
## Reference speed profile: sideways and braking acceleration (m/s²) and top speed (m/s).
const REF_LATERAL := 12.0
const REF_BRAKE := 13.0
const REF_TOP := 60.0
## Grid: two cars a row, rows this far apart, this far either side of the centre (m).
const GRID_ROW := 9.0
const GRID_SIDE := 3.6
const GRID_FIRST_BEHIND := 12.0

var track: Node
## True when the track node has the real Track API.
var native := false
var length := 0.0
var checkpoint_s: Array = []
var gate_s: Array = []

# Grey track data.
var _pts := PackedVector3Array()
var _tans := PackedVector3Array()
var _dist := PackedFloat32Array()
var _width := 16.0
var _offset := PackedFloat32Array()
var _speed := PackedFloat32Array()
var _n := 0

static var _cache := {}


static func for_track(track_node: Node) -> RefCounted:
	var key := track_node.get_instance_id()
	if _cache.has(key):
		var cached: RefCounted = _cache[key]
		if is_instance_valid(cached.get("track")):
			return cached
	var script: GDScript = load("res://games/unleashed/ai/track_adapter.gd")
	var made: RefCounted = script.new(track_node)
	if float(made.get("length")) <= 0.0:
		return null
	_cache[key] = made
	return made


func _init(track_node: Node) -> void:
	track = track_node
	native = track.has_method("point_at") and track.has_method("nearest_s")
	if native:
		length = float(track.get("length"))
		checkpoint_s = Array(track.get("checkpoint_s"))
		var g: Variant = track.get("gate_s")
		gate_s = Array(g) if g != null else []
		return
	_pts = track.get("points")
	_tans = track.get("tangents")
	_dist = track.get("distances")
	_n = _pts.size()
	length = float(track.get("length"))
	if _n < 3 or length <= 0.0:
		length = 0.0
		return
	checkpoint_s = Array(track.get("checkpoint_s"))
	var w: Variant = track.get("ROAD_WIDTH")
	_width = float(w) if w != null else 16.0
	_offset.resize(_n)
	_offset.fill(0.0)
	_build_reference_speed()


# --- Track API -------------------------------------------------------------

func point_at(s: float) -> Vector3:
	if native:
		return track.call("point_at", s)
	var i := _index(s)
	var j := (i + 1) % _n
	var seg := _seg_len(i)
	var f := clampf((fposmod(s, length) - _dist[i]) / seg, 0.0, 1.0) if seg > 0.0 else 0.0
	return _pts[i].lerp(_pts[j], f)


func tangent_at(s: float) -> Vector3:
	if native:
		return track.call("tangent_at", s)
	var i := _index(s)
	var j := (i + 1) % _n
	var seg := _seg_len(i)
	var f := clampf((fposmod(s, length) - _dist[i]) / seg, 0.0, 1.0) if seg > 0.0 else 0.0
	return _tans[i].lerp(_tans[j], f).normalized()


func width_at(s: float) -> float:
	if native:
		return track.call("width_at", s)
	return _width


## Distance along the track of the centre line point nearest to pos. With a
## hint (the last answer for the same car) only nearby samples are searched.
func nearest_s(pos: Vector3, hint_s: float = -1.0) -> float:
	if native:
		return track.call("nearest_s", pos, hint_s)
	var best := 0
	var best_d := INF
	if hint_s >= 0.0:
		var h := _index(hint_s)
		for k in range(-12, 25):
			var i := (h + k + _n) % _n
			var d := _flat_d2(_pts[i], pos)
			if d < best_d:
				best_d = d
				best = i
		# A hint far from the car (after a respawn or a teleport): search everything.
		if best_d > 30.0 * 30.0:
			best_d = INF
	if best_d == INF:
		for i in _n:
			var d := _flat_d2(_pts[i], pos)
			if d < best_d:
				best_d = d
				best = i
	# Project onto the segment before or after the nearest sample.
	var out := _dist[best]
	var nxt := (best + 1) % _n
	var a := _pts[best]
	var seg := _pts[nxt] - a
	seg.y = 0.0
	var rel := pos - a
	rel.y = 0.0
	var t := rel.dot(seg) / maxf(seg.length_squared(), 0.0001)
	if t >= 0.0:
		out += minf(t, 1.0) * _seg_len(best)
	else:
		var prv := (best - 1 + _n) % _n
		var back := _pts[prv] - a
		back.y = 0.0
		var tb := rel.dot(back) / maxf(back.length_squared(), 0.0001)
		out -= clampf(tb, 0.0, 1.0) * _seg_len(prv)
	return fposmod(out, length)


## Reference speed along the racing line (m/s), from its curvature.
func speed_at(s: float) -> float:
	if native:
		return track.call("speed_at", s)
	return _speed[_index(s)]


## Racing line: signed offset from the centre line (m, + = left).
func race_offset_at(s: float) -> float:
	if native:
		return track.call("race_offset_at", s)
	var i := _index(s)
	var j := (i + 1) % _n
	var seg := _seg_len(i)
	var f := clampf((fposmod(s, length) - _dist[i]) / seg, 0.0, 1.0) if seg > 0.0 else 0.0
	return lerpf(_offset[i], _offset[j], f)


## Grid slot i (0 = pole): a pose standing on the road facing along it.
func spawn(i: int) -> Transform3D:
	if native:
		return track.call("spawn", i)
	var row := i / 2
	var side := GRID_SIDE if i % 2 == 0 else -GRID_SIDE
	var s := fposmod(-GRID_FIRST_BEHIND - row * GRID_ROW - (i % 2) * 2.0, length)
	var t := tangent_at(s)
	var pos := point_at(s) + left_of(t) * side
	pos.y = surface_height(pos)
	return Transform3D(Basis.looking_at(t, Vector3.UP), pos)


func surface_height(pos: Vector3) -> float:
	return float(track.call("surface_height", pos))


func in_bounds(pos: Vector3, drive_type: String = "wheels") -> bool:
	return bool(track.call("in_bounds", pos, drive_type))


# --- Helpers built only on the API above --------------------------------------

static func left_of(tangent: Vector3) -> Vector3:
	return Vector3.UP.cross(tangent).normalized()


## Signed sideways distance of pos from the centre line at s (+ = left).
func lateral_at(pos: Vector3, s: float) -> float:
	var rel := pos - point_at(s)
	rel.y = 0.0
	return rel.dot(left_of(tangent_at(s)))


## A world point at s with a sideways offset from the centre line.
func point_off(s: float, lateral: float) -> Vector3:
	return point_at(s) + left_of(tangent_at(s)) * lateral


## Forward distance from a to b along the loop, wrapped into (-length/2, length/2].
func delta_s(a: float, b: float) -> float:
	var d := fposmod(b - a, length)
	return d - length if d > length * 0.5 else d


# --- Grey track internals -----------------------------------------------------------

func _index(s: float) -> int:
	s = fposmod(s, length)
	var i := clampi(int(s / length * _n), 0, _n - 1)
	while i > 0 and _dist[i] > s:
		i -= 1
	while i < _n - 1 and _dist[i + 1] <= s:
		i += 1
	return i


func _seg_len(i: int) -> float:
	return (length if i == _n - 1 else _dist[i + 1]) - _dist[i]


static func _flat_d2(a: Vector3, b: Vector3) -> float:
	return (a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z)


func _build_reference_speed() -> void:
	var line := PackedVector3Array()
	line.resize(_n)
	for i in _n:
		line[i] = _pts[i] + left_of(_tans[i]) * _offset[i]
	var kappa := curvature_of(line)
	_speed.resize(_n)
	for i in _n:
		_speed[i] = minf(REF_TOP, sqrt(REF_LATERAL / maxf(kappa[i], 0.0001)))
	for lap in 2:
		for k in _n:
			var i := _n - 1 - k
			var j := (i + 1) % _n
			var ds := line[i].distance_to(line[j])
			_speed[i] = minf(_speed[i], sqrt(_speed[j] * _speed[j] + 2.0 * REF_BRAKE * ds))


## Curvature (1/m) of a closed loop of points, over a 4 sample span, smoothed
## by taking the largest value within 3 samples (a little early, never late).
static func curvature_of(line: PackedVector3Array) -> PackedFloat32Array:
	var n := line.size()
	var raw := PackedFloat32Array()
	raw.resize(n)
	for i in n:
		var a := line[(i - 2 + n) % n]
		var b := line[i]
		var c := line[(i + 2) % n]
		var t1 := Vector3(b.x - a.x, 0, b.z - a.z)
		var t2 := Vector3(c.x - b.x, 0, c.z - b.z)
		var ds := t1.length() + t2.length()
		raw[i] = t1.angle_to(t2) / maxf(ds * 0.5, 0.01) if ds > 0.01 else 0.0
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var m := 0.0
		for k in range(-3, 4):
			m = maxf(m, raw[(i + k + n) % n])
		out[i] = m
	return out
