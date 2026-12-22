extends RefCounted
## Auto resolution (DESIGN.md section 7): when the frame time stays over the
## target for 3 s, the 3D scale drops one step, never under the tier's floor;
## when there has been room for a while it climbs one step again, never above
## native (or the scale the tier starts at). If the floor still misses for
## 10 s, offer_30 turns true so the game can offer (never force) 30 frames.
##
## Pure logic, fed frame times, so tests can drive it:
##   var auto := AutoResolution.new(1.0, 0.67, 16.67)
##   if auto.feed(frame_ms, delta, gpu_ms): RenderProfile.set_scale(profile, vp, auto.scale)
## The driver node (auto_resolution_driver.gd) feeds it from the engine.

const STEPS: PackedFloat32Array = [1.0, 0.9, 0.83, 0.77, 0.71, 0.67, 0.6, 0.55, 0.5]
## seconds over target before stepping down
const DOWN_AFTER := 3.0
## seconds with room before stepping up
const UP_AFTER := 6.0
## a frame counts as over target above this share of it (vsync jitter)
const OVER := 1.06
## there is room when the measured GPU time is under this share of the target
const ROOM := 0.72
## seconds after a step down before a step up may be tried
const SETTLE := 8.0
## seconds without the GPU's own time before a step up is tried blind
const BLIND_UP_AFTER := 12.0
## if a step up is followed by a step down this soon, that level is held back
const BOUNCE := 5.0
const HOLD := 30.0
## seconds at the floor still over target before offering 30 frames
const OFFER_30_AFTER := 10.0

var scale := 1.0
var ceiling := 1.0
var floor_scale := 0.5
var target_ms := 16.67
var offer_30 := false
## seconds of the current spell over target, with room, at the floor missing
var over_time := 0.0
var room_time := 0.0
var floor_time := 0.0
var since_change := 1000.0
var _last_up_at := -1000.0
var _clock := 0.0
var _hold_until := -1.0
var _held_scale := 2.0


func _init(start: float = 1.0, floor_value: float = 0.5, target: float = 16.67) -> void:
	ceiling = minf(start, 1.0)
	floor_scale = clampf(floor_value, STEPS[STEPS.size() - 1], ceiling)
	scale = _snap(ceiling)
	target_ms = target


func _snap(s: float) -> float:
	for v in STEPS:
		if v <= s + 0.001:
			return v
	return STEPS[STEPS.size() - 1]


func _below(s: float) -> float:
	for v in STEPS:
		if v < s - 0.001:
			return maxf(v, floor_scale)
	return floor_scale


func _above(s: float) -> float:
	var up := s
	for v in STEPS:
		if v > s + 0.001:
			up = v
	return minf(up, ceiling)


## One frame: how long it took (ms, wall clock), the seconds it covered and,
## when known, the GPU's own time for it (ms; 0 when the renderer does not
## say). Returns true when the scale changed.
func feed(frame_ms: float, delta: float, gpu_ms: float = 0.0) -> bool:
	_clock += delta
	since_change += delta
	var cost := maxf(frame_ms, gpu_ms)
	if cost > target_ms * OVER:
		over_time += delta
		room_time = 0.0
	else:
		over_time = 0.0
		var room := gpu_ms > 0.0 and gpu_ms < target_ms * ROOM
		room_time = room_time + delta if room else 0.0
		if gpu_ms <= 0.0:
			room_time = 0.0
	# at the floor and still missing: offer 30 after 10 s
	if scale <= floor_scale + 0.001 and over_time > 0.0:
		floor_time += delta
		if floor_time >= OFFER_30_AFTER:
			offer_30 = true
	else:
		floor_time = 0.0
	if over_time >= DOWN_AFTER and scale > floor_scale + 0.001:
		var was := scale
		scale = _below(scale)
		over_time = 0.0
		since_change = 0.0
		if _clock - _last_up_at < BOUNCE:
			# the step up did not hold: keep away from that level for a while
			_held_scale = was
			_hold_until = _clock + HOLD
		return true
	if scale < ceiling - 0.001 and since_change >= SETTLE:
		var want := _above(scale)
		var held := _clock < _hold_until and want >= _held_scale - 0.001
		var blind := gpu_ms <= 0.0 and over_time == 0.0 and since_change >= BLIND_UP_AFTER
		if not held and (room_time >= UP_AFTER or blind):
			scale = want
			room_time = 0.0
			since_change = 0.0
			_last_up_at = _clock
			return true
	return false


## The scale as a whole percent, for the settings screen ("Auto (77%)").
func percent() -> int:
	return roundi(scale * 100.0)
