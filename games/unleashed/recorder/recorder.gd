extends Node
## The race recorder (DESIGN.md section 10 and 13, S15): every car's motion at a low rate in a
## small ring, for two users, plus a 10 Hz lap recording for ghosts. Off in headless runs
## unless asked (force). Costs are counted (cost_usec, frames) so tests and perf runs can read them.
##
##   var rec: Node = Recorder.attach(race_node, {"ghost_ids": ["p1"]})   # null when off
##   rec.lap_recorded.connect(func(id, lap_time, samples): ...)          # ghost users
##
## RING (the crash scenes, crash/WIRING.md "a replay needs"): per car the last RING_SECONDS at
## RING_HZ (30): transform, steer and speed. 12 cars is 12 x 45 x 12 floats = 26 KB.
##   window(seconds) -> {hz, t_end, cars: {id: [ {t, transform, steer, speed} oldest to newest ]}}
##   frame_at(id, seconds_back) -> {transform, steer, speed} (0 = newest), interpolated; {} if none
##   mark_impact(id) / last_impact() -> {id, clock, window} : a copy kept for the replay
## Wheel spin is not stored: the replay derives it from speed over the wheel radius.
##
## LAP (ghosts): for each id in ghost_ids, samples at GHOST_HZ in ghost/ghost_data.gd's format from
## the lap's start; on each finished lap lap_recorded(id, lap_time, samples) fires. invalidate(id)
## drops the lap in progress (a reset or wreck: the lap is not a clean one).

signal lap_recorded(id: String, lap_time: float, samples: PackedByteArray)

const GhostData := preload("res://games/unleashed/ghost/ghost_data.gd")
const RING_HZ := 30
const RING_SECONDS := 1.5
const STRIDE := 12
const GHOST_EVERY := 3

var manager: Node
var ghost_ids: Array = []
## Counted cost: microseconds spent in the recorder and the physics frames it saw.
var cost_usec := 0
var frames := 0
var ticks := 0

var _ring_len := int(RING_HZ * RING_SECONDS)
var _slot := {}
var _buf := PackedFloat32Array()
var _head := PackedInt32Array()
var _count := PackedInt32Array()
var _acc := 0.0
var _lap := {}
var _laps_seen := {}
var _impact := {}


## The recorder for a race, or null when off. config: ghost_ids, force (true even headless), seconds.
static func attach(race: Node, config: Dictionary = {}) -> Node:
	if DisplayServer.get_name() == "headless" and not bool(config.get("force", false)):
		return null
	var rec: Node = (load("res://games/unleashed/recorder/recorder.gd") as Script).new()
	rec.set("manager", race.get("manager"))
	rec.set("ghost_ids", config.get("ghost_ids", []))
	if config.has("seconds"):
		rec.set("_ring_len", int(RING_HZ * float(config["seconds"])))
	race.add_child(rec)
	return rec


func _init() -> void:
	name = "Recorder"
	process_physics_priority = 20


func _physics_process(delta: float) -> void:
	if manager == null:
		return
	var t0 := Time.get_ticks_usec()
	frames += 1
	_acc += delta
	var step := 1.0 / RING_HZ
	while _acc >= step:
		_acc -= step
		tick()
	cost_usec += Time.get_ticks_usec() - t0


## One sample of every car (also called by tests).
func tick() -> void:
	ticks += 1
	var cars: Array = manager.get("cars")
	var racing := str(manager.get("state")) == "Racing"
	var now := float(manager.get("clock"))
	for c: Variant in cars:
		var node: Node3D = c.node
		if node == null or not is_instance_valid(node) or not node.is_inside_tree():
			continue
		if not _slot.has(c.id):
			_slot[c.id] = _slot.size()
			_buf.resize(_slot.size() * _ring_len * STRIDE)
			_head.append(0)
			_count.append(0)
		var sl: int = _slot[c.id]
		var tf := node.global_transform
		var q := tf.basis.orthonormalized().get_rotation_quaternion()
		var at: int = (sl * _ring_len + _head[sl]) * STRIDE
		_buf[at] = now
		_buf[at + 1] = tf.origin.x
		_buf[at + 2] = tf.origin.y
		_buf[at + 3] = tf.origin.z
		_buf[at + 4] = q.x
		_buf[at + 5] = q.y
		_buf[at + 6] = q.z
		_buf[at + 7] = q.w
		var steer: Variant = node.get("steer")
		_buf[at + 8] = float(steer) if steer is float else 0.0
		var spd: Variant = node.get("speed")
		_buf[at + 9] = float(spd) if spd is float else 0.0
		_head[sl] = (_head[sl] + 1) % _ring_len
		_count[sl] = mini(_count[sl] + 1, _ring_len)
		if c.id in ghost_ids:
			_lap_step(c, tf, racing)


func _lap_step(c: Variant, tf: Transform3D, racing: bool) -> void:
	var seen := int(_laps_seen.get(c.id, 0))
	if int(c.laps_done) > seen:
		_laps_seen[c.id] = int(c.laps_done)
		var buf: PackedByteArray = _lap.get(c.id, PackedByteArray())
		var times: Array = c.lap_times
		if not times.is_empty() and buf.size() > 0 and bool(_lap.get(str(c.id) + "_ok", true)):
			lap_recorded.emit(c.id, float(times.back()), buf)
		_lap[c.id] = PackedByteArray()
		_lap[str(c.id) + "_ok"] = true
		_lap[str(c.id) + "_n"] = 0
	if not racing or c.finished:
		return
	var n := int(_lap.get(str(c.id) + "_n", 0))
	_lap[str(c.id) + "_n"] = n + 1
	if n % GHOST_EVERY != 0:
		return
	var buf2: PackedByteArray = _lap.get(c.id, PackedByteArray())
	var up := tf.basis.y.normalized()
	var ride := 0.0
	if c.has_method("ride_height"):
		ride = float(c.call("ride_height"))
	GhostData.append(buf2, tf.origin - up * ride, tf.basis)
	_lap[c.id] = buf2


func invalidate(id: String) -> void:
	_lap[str(id) + "_ok"] = false


# --- the ring, for replays ---------------------------------------------------

func _frame(sl: int, back: int) -> Dictionary:
	if back >= _count[sl]:
		return {}
	var idx := posmod(_head[sl] - 1 - back, _ring_len)
	var at := (sl * _ring_len + idx) * STRIDE
	var d := _buf
	return {"t": d[at], "transform": Transform3D(Basis(Quaternion(d[at + 4], d[at + 5], d[at + 6], d[at + 7])), Vector3(d[at + 1], d[at + 2], d[at + 3])),
			"steer": d[at + 8], "speed": d[at + 9]}


func window(seconds: float) -> Dictionary:
	var n := mini(int(ceil(seconds * RING_HZ)) + 1, _ring_len)
	var out := {}
	for id: String in _slot:
		var sl: int = _slot[id]
		var frames_out: Array = []
		for back in range(mini(n, _count[sl]) - 1, -1, -1):
			frames_out.append(_frame(sl, back))
		out[id] = frames_out
	return {"hz": RING_HZ, "t_end": float(manager.get("clock")) if manager != null else 0.0, "cars": out}


func frame_at(id: String, seconds_back: float) -> Dictionary:
	if not _slot.has(id):
		return {}
	var sl: int = _slot[id]
	var f := seconds_back * RING_HZ
	var a := _frame(sl, int(floor(f)))
	if a.is_empty():
		return {}
	var b := _frame(sl, int(floor(f)) + 1)
	if b.is_empty():
		return a
	var k: float = f - floor(f)
	var ta: Transform3D = a["transform"]
	var tb: Transform3D = b["transform"]
	return {"transform": ta.interpolate_with(tb, k), "steer": lerpf(a["steer"], b["steer"], k), "speed": lerpf(a["speed"], b["speed"], k), "t": lerpf(a["t"], b["t"], k)}


func mark_impact(id: String) -> void:
	_impact = {"id": id, "clock": float(manager.get("clock")) if manager != null else 0.0, "window": window(RING_SECONDS)}


func last_impact() -> Dictionary:
	return _impact


func ring_bytes() -> int:
	return _buf.size() * 4
