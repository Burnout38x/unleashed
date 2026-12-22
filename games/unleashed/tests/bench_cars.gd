extends SceneTree
## Cost per frame of AI cars on the grey track (slice S4), headless (no
## rendering: this measures the CPU side the phone budget calls "physics" and
## "AI and race"). Real time: 60 physics ticks a second, one step a frame.
## For each configuration it races the cars for WARMUP seconds, then samples
## MEASURE seconds and prints one line:
##   BENCH <name> cars=<n> physics_cars=<n> physics_ms=<median> (p99) scripts_ms=<median> ai_ms=<median> engine_ms=<median>
## Medians, because other programs on the machine add spikes to the means.
## physics_ms: Performance TIME_PHYSICS_PROCESS (the whole physics frame:
##   every _physics_process callback plus the physics server step), divided
##   by the physics steps that frame ran (a late frame catches up several).
## scripts_ms: wall time from the first to the last _physics_process callback
##   of the frame (car.gd for every car plus the AI drivers), measured with
##   two marker nodes at the lowest and highest process_physics_priority.
## ai_ms: the AI drivers alone (field.gd's own timer).
## engine_ms: physics_ms minus scripts_ms (collision, rays already counted in scripts).
## Run: godot --headless --path <project> --script res://games/unleashed/tests/bench_cars.gd

const TrackScript := preload("res://games/unleashed/scripts/track.gd")
const Field := preload("res://games/unleashed/ai/field.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const WARMUP := 4.0
const MEASURE := 12.0

var world: Node3D
var track: Node3D
var field: Field
var first_mark: Node
var last_mark: Node
var _t_first := 0
var span_usec := 0
var steps_this_frame := 0


class Mark extends Node:
	var on_step: Callable
	func _physics_process(_delta: float) -> void:
		on_step.call()


func _initialize() -> void:
	Engine.physics_ticks_per_second = 60
	Engine.time_scale = 1.0
	Engine.max_fps = 0
	world = Node3D.new()
	root.add_child(world)
	track = TrackScript.new()
	world.add_child(track)
	field = Field.new()
	world.add_child(field)
	first_mark = Mark.new()
	first_mark.process_physics_priority = -1000
	first_mark.on_step = func() -> void:
		_t_first = Time.get_ticks_usec()
		steps_this_frame += 1
	world.add_child(first_mark)
	last_mark = Mark.new()
	last_mark.process_physics_priority = 1000
	last_mark.on_step = func() -> void: span_usec = Time.get_ticks_usec() - _t_first
	world.add_child(last_mark)
	_run.call_deferred()


func _run() -> void:
	await physics_frame
	# The track builds its centre line in _ready, which runs once the tree starts.
	field.setup(track, null)
	print("BENCH machine %s, %d cores, Godot %s, physics %s" % [OS.get_processor_name(), OS.get_processor_count(),
			Engine.get_version_info()["string"], str(ProjectSettings.get_setting("physics/3d/physics_engine"))])
	await _bench("6_full", 6, -1, false)
	await _bench("12_full", 12, -1, false)
	await _bench("6_phone_3_full_3_rails", 6, 3, true)
	await _bench("12_rails_beyond_150m", 12, -1, true)
	Events.reset()
	quit(0)


func _bench(label: String, count: int, max_physics: int, with_player: bool) -> void:
	var made: Array = []
	var diffs := ["pro", "legend", "rookie"]
	for i in count:
		made.append(field.spawn_driver("b%d" % i, diffs[i % 3], i, world, {"seed": 11 + i}))
	if with_player:
		# The first car stands in for the player: the others go on rails around it.
		field.set_player(made[0].car)
	field.max_full_physics = max_physics
	await physics_frame
	field.set_racing(true)
	if with_player:
		# The stand in waits on the grid, so the field leaves it behind.
		made[0].racing = false
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < WARMUP * 1000.0:
		await physics_frame
	var phys := PackedFloat32Array()
	var script_list := PackedFloat32Array()
	var ai_list := PackedFloat32Array()
	var n := 0
	var physical_sum := 0
	start = Time.get_ticks_msec()
	steps_this_frame = 0
	while Time.get_ticks_msec() - start < MEASURE * 1000.0:
		await physics_frame
		await process_frame
		# A late frame runs several physics steps and the monitor gives their
		# sum: divide by the steps of that frame.
		var steps := steps_this_frame
		steps_this_frame = 0
		var p := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
		if p <= 0.0 or steps <= 0:
			continue
		p /= steps
		phys.append(p)
		script_list.append(span_usec / 1000.0)
		ai_list.append(field.last_step_usec / 1000.0)
		for d in made:
			if not d.on_rails:
				physical_sum += 1
		n += 1
	field.set_racing(false)
	var pm := _median(phys)
	var sm := _median(script_list)
	print("BENCH %s cars=%d physics_cars=%.1f physics_ms=%.3f (p99 %.3f) scripts_ms=%.3f ai_ms=%.3f engine_ms=%.3f frames=%d" % [
			label, count, float(physical_sum) / maxf(n, 1), pm, _pct(phys, 0.99), sm, _median(ai_list), maxf(pm - sm, 0.0), n])
	field.set_player(null)
	field.max_full_physics = -1
	for d in made:
		field.remove_driver(d.id, true)
	await physics_frame
	await physics_frame


static func _pct(values: PackedFloat32Array, q: float) -> float:
	if values.is_empty():
		return 0.0
	var v := values.duplicate()
	v.sort()
	return v[mini(int(v.size() * q), v.size() - 1)]


static func _median(values: PackedFloat32Array) -> float:
	return _pct(values, 0.5)
