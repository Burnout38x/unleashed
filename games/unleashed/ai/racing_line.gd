extends RefCounted
## The racing line sampled every ~2 m of track distance, built only from the
## Track API (through track_adapter.gd), shared by every driver on that track.
## Gives the line's curvature, and speed profiles for a given cornering grip,
## braking and top speed.

const Adapter := preload("res://games/unleashed/ai/track_adapter.gd")
const STEP := 2.0
## Below this curvature (1/m) a stretch counts as straight (radius over 400 m).
const STRAIGHT_KAPPA := 0.0025
## The line keeps the car centre this far inside the road edge (m).
const EDGE_MARGIN := 2.4

var track
var n := 0
var length := 0.0
var step := STEP
var pos := PackedVector3Array()
var tangent := PackedVector3Array()
var offset := PackedFloat32Array()
var kappa := PackedFloat32Array()
## +1 where the line turns left, -1 right, 0 straight.
var turn := PackedFloat32Array()
## Length of the line from sample j to j + 1 (m): differs from step off centre.
var seg := PackedFloat32Array()

static var _cache := {}


static func for_track(adapter: RefCounted) -> RefCounted:
	var key := adapter.get_instance_id()
	if _cache.has(key):
		return _cache[key]
	var script: GDScript = load("res://games/unleashed/ai/racing_line.gd")
	var made: RefCounted = script.new(adapter)
	_cache[key] = made
	return made


func _init(adapter: RefCounted) -> void:
	track = adapter
	length = float(adapter.get("length"))
	n = maxi(8, roundi(length / STEP))
	step = length / n
	pos.resize(n)
	offset.resize(n)
	var centre := PackedVector3Array()
	var lefts := PackedVector3Array()
	var limit := PackedFloat32Array()
	centre.resize(n)
	lefts.resize(n)
	limit.resize(n)
	for j in n:
		var s := j * step
		centre[j] = adapter.call("point_at", s)
		lefts[j] = Adapter.left_of(adapter.call("tangent_at", s))
		limit[j] = maxf(float(adapter.call("width_at", s)) * 0.5 - EDGE_MARGIN, 0.0)
		offset[j] = clampf(float(adapter.call("race_offset_at", s)), -limit[j], limit[j])
	_relax(centre, lefts, limit)
	for j in n:
		pos[j] = centre[j] + lefts[j] * offset[j]
	kappa = Adapter.curvature_of(pos)
	tangent.resize(n)
	turn.resize(n)
	seg.resize(n)
	for j in n:
		var a := pos[(j - 1 + n) % n]
		var b := pos[(j + 1) % n]
		var t := Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
		tangent[j] = t
		seg[j] = pos[j].distance_to(pos[(j + 1) % n])
	for j in n:
		var t1 := tangent[(j - 2 + n) % n]
		var t2 := tangent[(j + 2) % n]
		var side := t1.cross(t2).y
		turn[j] = 0.0 if kappa[j] < STRAIGHT_KAPPA else signf(side)


## The AI's own line: starting from the track's racing line, the line is bent
## as little as possible (gradient steps on the sum of squared second
## differences, sideways only, held inside the road): outside, apex, outside.
## Long spans first for the overall shape, then short ones. Works the same on
## any track from the API. Runs once per track (about 0.5 s).
func _relax(centre: PackedVector3Array, lefts: PackedVector3Array, limit: PackedFloat32Array) -> void:
	var p := PackedVector3Array()
	p.resize(n)
	var d := PackedVector3Array()
	d.resize(n)
	for span: int in [12, 6, 3, 1]:
		for it in 160:
			for i in n:
				p[i] = centre[i] + lefts[i] * offset[i]
			for i in n:
				d[i] = p[(i - span + n) % n] + p[(i + span) % n] - p[i] * 2.0
			for i in n:
				var g := d[(i - span + n) % n] + d[(i + span) % n] - d[i] * 2.0
				offset[i] = clampf(offset[i] - g.dot(lefts[i]) * 0.06, -limit[i], limit[i])


## Offset of the AI line from the centre at s (m, + = left), interpolated.
func offset_at(s: float) -> float:
	var f := fposmod(s, length) / step
	var j := int(f) % n
	return lerpf(offset[j], offset[(j + 1) % n], f - floorf(f))


func index(s: float) -> int:
	return int(fposmod(s, length) / step) % n


## Target speed at every sample: corners at sqrt(lateral / curvature), capped at
## vmax, with braking room before each corner at the given deceleration.
func profile(lateral: float, brake: float, vmax: float) -> PackedFloat32Array:
	var v := PackedFloat32Array()
	v.resize(n)
	for j in n:
		v[j] = minf(vmax, sqrt(lateral / maxf(kappa[j], 0.00005)))
	for lap in 2:
		for k in n:
			var j := n - 1 - k
			var nxt := v[(j + 1) % n]
			v[j] = minf(v[j], sqrt(nxt * nxt + 2.0 * brake * seg[j]))
	return v


## The next corner within `within` metres ahead of s: [distance, turn sign,
## largest curvature, distance to its end]; distance -1 when none.
func corner_ahead(s: float, within: float, min_kappa: float = 0.01) -> Array:
	var j := index(s)
	var d := 0.0
	var found := -1.0
	var sign := 0.0
	var peak := 0.0
	while d < within + 200.0:
		var k := kappa[j]
		if found < 0.0:
			if d > within:
				break
			if k >= min_kappa:
				found = d
				sign = turn[j]
				peak = k
		else:
			if k < min_kappa * 0.5:
				return [found, sign, peak, d]
			peak = maxf(peak, k)
		j = (j + 1) % n
		d += step
	if found < 0.0:
		return [-1.0, 0.0, 0.0, 0.0]
	return [found, sign, peak, d]
