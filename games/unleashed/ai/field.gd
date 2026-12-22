extends Node
## The opponents of one race: owns the drivers, steps them before the cars
## step, works out catch up from the gap to the player, and switches far cars
## to rail mode (no physics) and back.
##
## Race manager use (all by path, no class_name):
##   const Field := preload("res://games/unleashed/ai/field.gd")
##   var field := Field.new()
##   add_child(field)
##   field.setup(track_node, player_car)          # player_car may be null
##   var d := field.spawn_driver("vex", "pro", 1, self, {"style": "rammer", "rival": true})
##   #   (or field.add_driver(car, "vex", "pro", {...}) for a car you made and placed)
##   field.set_racing(true)                       # at the green light; false holds them on the brake
##   field.respawn_driver("vex")                  # your wreck rule, if you run it yourself
##   field.remove_driver("vex")                   # Knockout elimination
## Read each driver's progress, laps_done(), lap_times, on_rails, respawns.
##
## Cheap mode: a driver further than rail_beyond_m (150 m) in a straight line
## from the player leaves physics and is moved along the racing line at its own
## speed profile; it comes back to full physics within physics_within_m (110 m),
## after the end of a tight bend (radius under 50 m) unless within must_physics_m (80 m).
## The two distances differ (hysteresis) and a driver stays in a state for MIN_STATE_S (3 s),
## so a car near the line does not flicker. max_full_physics (phone: 3) keeps only the nearest
## cars on physics: a car already on physics keeps its place unless a car on rails is nearer
## than it by SWAP_MARGIN_M. At the 60 m/s top speed and 40 m/s of closing speed that is 3 s
## before it is within 0 m, and the chase camera shows a car at 120 m about 6 pixels tall
## on a 900 pixel high view. With no player there are no rails.

const Adapter := preload("res://games/unleashed/ai/track_adapter.gd")
const Driver := preload("res://games/unleashed/ai/driver.gd")
const Shortcuts := preload("res://games/unleashed/ai/shortcuts.gd")
const Profile := preload("res://games/unleashed/progress/profile.gd")
const Style := preload("res://games/unleashed/style/style.gd")
const CarScript := preload("res://games/unleashed/scripts/car.gd")
const TUNING_PATH := "res://games/unleashed/ai/tuning.json"
## Gap (s) at which Rookie and Pro catch up reaches its full size (a difficulty row may say catch_up_full_gap_s).
const CATCH_UP_FULL_GAP := 6.0
## Cheap mode hysteresis: a car stays in a state at least this long (s), and under a full
## physics budget a car on rails only displaces one on physics when nearer by this much (m).
const MIN_STATE_S := 3.0
const SWAP_MARGIN_M := 5.0
## Legend slows drivers ahead by more than its threshold, fully 4 s beyond it.
const LEGEND_RAMP := 4.0

var track_node: Node
var track
var player: RigidBody3D = null
var drivers: Array = []
var tuning: Dictionary = {}
var cheap_mode := true
var rail_beyond_m := 150.0
var physics_within_m := 110.0
## Within this a car is on physics even mid bend (m).
var must_physics_m := 80.0
## Most drivers on full physics at once (-1 = no limit).
var max_full_physics := -1
## Seconds of AI script time spent in the last step (for the benchmark).
var last_step_usec := 0

## The track's declared shortcuts (ai/shortcuts.gd); drivers decide each lap whether to take the ones they may.
var shortcuts: RefCounted = null
## A human car drove a shortcut end to end for the first time: its profile key and its name.
signal shortcut_found(key: String, shortcut_name: String)

## Show the "Shortcut found" note on screen (a test turns it off).
var notes_on := true
## The shortcut the player's car is in (-1: none) and how far along it.
var player_cut := -1
var player_cut_u := 0.0

var _player_s := 0.0
var _player_progress := 0.0
var _catch_timer := 0.0
var _rail_clock := 0.0
var _switched := {}
## Every switch between physics and rails so far (either way), for tests and tuning.
var rail_switches := 0
var _seed := 1


func _init() -> void:
	name = "AIField"
	# Drivers must set their car's inputs before the cars step.
	process_physics_priority = -100
	tuning = load_tuning()
	var cheap: Dictionary = tuning.get("cheap_mode", {})
	rail_beyond_m = float(cheap.get("rail_beyond_m", rail_beyond_m))
	physics_within_m = float(cheap.get("physics_within_m", physics_within_m))


static func load_tuning() -> Dictionary:
	var f := FileAccess.open(TUNING_PATH, FileAccess.READ)
	if f == null:
		push_warning("ai: %s missing, using built in values" % TUNING_PATH)
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}


## Call after the track node is ready (its centre line built).
func setup(p_track_node: Node, p_player: RigidBody3D = null) -> void:
	track_node = p_track_node
	track = Adapter.for_track(track_node)
	if track == null:
		push_error("ai: setup() called before the track was built")
		return
	shortcuts = Shortcuts.for_track(track_node)
	if shortcuts.is_empty():
		shortcuts = null
	set_player(p_player)


func set_player(p_player: RigidBody3D) -> void:
	player = p_player
	if player != null:
		_player_s = track.nearest_s(player.global_position, -1.0)
		_player_progress = track.delta_s(0.0, _player_s)
	for d in drivers:
		d.player = player


## Drives a car you already made and placed. options: style, rival, seed,
## mistakes (bool), drift (bool), boost (bool), pace (float, overrides tuning), boost_from (float, overrides tuning).
func add_driver(car: RigidBody3D, id: String, difficulty: String, options: Dictionary = {}) -> Driver:
	var d := Driver.new(car, track, id, difficulty, tuning, int(options.get("seed", _seed)))
	_seed += 1
	d.style = options.get("style", "")
	d.is_rival = options.get("rival", false)
	d.mistakes_on = options.get("mistakes", true)
	d.drift_on = options.get("drift", true)
	d.boost_on = options.get("boost", true)
	if options.has("pace"):
		d.pace_base = float(options["pace"])
	if options.has("boost_from"):
		# A yardstick driver (the reference lap) keeps its own boost habit when a difficulty's changes.
		d.tune = d.tune.duplicate()
		d.tune["boost_from"] = float(options["boost_from"])
	d.player = player
	d.shortcuts = shortcuts
	drivers.append(d)
	return d


## Makes a car (car.gd, or car_script), puts it on grid slot `slot` under
## `parent` and drives it.
func spawn_driver(id: String, difficulty: String, slot: int, parent: Node, options: Dictionary = {},
		car_script: GDScript = CarScript) -> Driver:
	var car: RigidBody3D = car_script.new()
	car.name = "AI_" + id
	car.set("input_enabled", false)
	if "car_id" in car:
		car.set("car_id", id)
	parent.add_child(car)
	var pose: Transform3D = track.spawn(slot)
	pose.origin.y += float(car.call("ride_height")) + 0.05
	car.call("place", pose)
	var d := add_driver(car, id, difficulty, options)
	d.sync_from_car()
	return d


func get_driver(id: String) -> Driver:
	for d in drivers:
		if d.id == id:
			return d
	return null


func remove_driver(id: String, free_car: bool = false) -> void:
	var d := get_driver(id)
	if d == null:
		return
	drivers.erase(d)
	if free_car and is_instance_valid(d.car):
		d.car.queue_free()


func respawn_driver(id: String) -> void:
	var d := get_driver(id)
	if d != null:
		if d.on_rails:
			d.leave_rails()
		d.respawn()


func set_racing(on: bool) -> void:
	for d in drivers:
		d.racing = on


## Catch up for a difficulty and a gap in seconds (+ = the driver is ahead of
## the player). Returns a fraction of pace: + faster, - slower. Section 5:
## Rookie ±6%, Pro ±3%, Legend only slows drivers more than 8 s ahead, by up to 3%.
func catch_up_for(difficulty: String, gap_s: float) -> float:
	var rows: Dictionary = tuning.get("difficulties", {})
	var row: Dictionary = rows.get(difficulty, {})
	var amount := float(row.get("catch_up", 0.0))
	var ahead_only := float(row.get("catch_up_ahead_only_s", -1.0))
	if ahead_only >= 0.0:
		if gap_s <= ahead_only:
			return 0.0
		return -amount * clampf((gap_s - ahead_only) / LEGEND_RAMP, 0.0, 1.0)
	var full := float(row.get("catch_up_full_gap_s", CATCH_UP_FULL_GAP))
	return -amount * clampf(gap_s / maxf(full, 0.5), -1.0, 1.0)


func _physics_process(delta: float) -> void:
	if track == null:
		return
	var t0 := Time.get_ticks_usec()
	var others: Array = []
	for d in drivers:
		if not is_instance_valid(d.car):
			continue
		others.append({"car": d.car, "id": d.id, "s": d.s, "lateral": d.lateral, "speed": float(d.car.get("speed")),
				"is_player": false, "cut": d.cut_index, "cut_u": d.cut_u, "plan": d.planned_cut(), "progress": d.progress})
	if player != null and is_instance_valid(player):
		var prev := _player_s
		_player_s = track.nearest_s(player.global_position, _player_s)
		var player_lateral: float = track.lateral_at(player.global_position, _player_s)
		_locate_player_in_cut(player_lateral)
		if player_cut >= 0:
			# Inside a shortcut its lap distance is the one the shortcut stands for.
			_player_s = fposmod(shortcuts.lap_at(player_cut, player_cut_u), track.length)
			player_lateral = shortcuts.lateral_at(player_cut, player.global_position, player_cut_u)
		_player_progress += track.delta_s(prev, _player_s)
		_track_player_cut()
		others.append({"car": player, "id": "player", "s": _player_s, "lateral": player_lateral,
				"speed": float(player.get("speed")), "is_player": true, "cut": player_cut, "cut_u": player_cut_u,
				"plan": -1, "progress": _player_progress})
	_catch_timer -= delta
	if _catch_timer <= 0.0:
		_catch_timer = 0.5
		_update_catch_up()
	if cheap_mode:
		_update_rails(others)
	for d in drivers:
		d.step(delta, others)
	last_step_usec = Time.get_ticks_usec() - t0


## Is the player's car inside a shortcut (the race rules' test: beyond the barrier line, within the walls)?
func _locate_player_in_cut(lateral: float) -> void:
	if shortcuts == null:
		player_cut = -1
		return
	var past_edge: float = absf(lateral) - track.width_at(_player_s) * 0.5
	var hit: Array = shortcuts.locate(player.global_position, past_edge, player_cut, player_cut_u)
	if hit.is_empty():
		player_cut = -1
	else:
		player_cut = int(hit[0])
		player_cut_u = float(hit[1])


var _pc_k := -1
var _pc_started := false
var _pc_max := 0.0


## The human car through a shortcut end to end (in near its start, out near its end, never out between):
## its found key goes into the profile, once, with a note on screen.
func _track_player_cut() -> void:
	if shortcuts == null:
		return
	if player_cut >= 0:
		if player_cut != _pc_k:
			_pc_k = player_cut
			# The race rules count a car as inside only past the barrier line (the tunnel from 57 m of its 227,
			# the pond from 65 of 131): end to end is seen first in the first half and last in the last quarter.
			_pc_started = player_cut_u < shortcuts.length_of(player_cut) * 0.5
			_pc_max = 0.0
		_pc_max = maxf(_pc_max, player_cut_u)
		return
	if _pc_k >= 0:
		var len: float = shortcuts.length_of(_pc_k)
		if _pc_started and _pc_max >= len * 0.75:
			_mark_found(_pc_k)
		_pc_k = -1
		_pc_started = false


func _mark_found(k: int) -> void:
	var cut: Dictionary = shortcuts.get_cut(k)
	var key := str(cut["key"])
	if key == "":
		return
	var profile: RefCounted = Profile.shared()
	if profile == null:
		return
	var found: Array = (profile.get("data") as Dictionary).get("shortcuts_found", [])
	if found.has(key):
		return
	found.append(key)
	(profile.get("data") as Dictionary)["shortcuts_found"] = found
	profile.call("save")
	shortcut_found.emit(key, str(cut["name"]))
	if notes_on and is_inside_tree():
		_show_note("Shortcut found: %s" % str(cut["name"]))


## A short note over the race (the race display has no general note line): top centre, three seconds.
func _show_note(text: String) -> void:
	var layer := CanvasLayer.new()
	layer.name = "ShortcutNote"
	layer.layer = 30
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	var toast := Style.toast(text)
	toast.name = "Note"
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(toast)
	toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	toast.position.y = 96.0
	add_child(layer)
	get_tree().create_timer(3.0).timeout.connect(func() -> void:
		if is_instance_valid(layer):
			layer.queue_free())


func _update_catch_up() -> void:
	if player == null or not is_instance_valid(player):
		for d in drivers:
			d.catch_up = 0.0
		return
	# Seconds of gap at the reference pace of the track (its length over a lap at ~40 m/s).
	var ref_speed := maxf(float(player.get("speed")), 35.0)
	for d in drivers:
		d.catch_up = catch_up_for(d.difficulty, (d.progress - _player_progress) / ref_speed)


func _update_rails(others: Array) -> void:
	_rail_clock += get_physics_process_delta_time()
	if player == null or not is_instance_valid(player):
		for d in drivers:
			if d.on_rails:
				d.leave_rails()
				_switched[d.id] = _rail_clock
				rail_switches += 1
		return
	var p := player.global_position
	var order: Array = []
	for d in drivers:
		if is_instance_valid(d.car):
			order.append([d.car.global_position.distance_to(p), d])
	order.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var on_physics := 0
	for pair: Array in order:
		if not (pair[1] as Driver).on_rails:
			on_physics += 1
	# 1. Cars on physics go to rails once beyond rail_beyond_m (after their minimum time in the state).
	for pair: Array in order:
		var d: Driver = pair[1]
		if not d.on_rails and float(pair[0]) > rail_beyond_m and _settled(d) and not d.in_cut():
			if _enter(d):
				on_physics -= 1
	# 2. Over the budget (a start with every car on physics): the farthest go to rails.
	if max_full_physics >= 0:
		for k in range(order.size() - 1, -1, -1):
			if on_physics <= max_full_physics:
				break
			var d: Driver = order[k][1]
			if not d.on_rails and _settled(d) and not d.in_cut() and _enter(d):
				on_physics -= 1
	# 3. Cars on rails come back to physics inside physics_within_m (nearest first). Under a full
	# budget a car only takes the place of the farthest car on physics when it is nearer by
	# a clear margin; cars already on physics are otherwise kept.
	for pair: Array in order:
		var dist: float = pair[0]
		var d: Driver = pair[1]
		if not d.on_rails or dist >= physics_within_m or not _settled(d) or d.in_cut():
			continue
		# In a tight bend (radius under 50 m) the switch waits for the bend's
		# end, unless the player is already within must_physics_m.
		if (d.in_tight_bend() and dist > must_physics_m) or d.crowded(others):
			continue
		if max_full_physics >= 0 and on_physics >= max_full_physics:
			var worst: Driver = null
			var worst_dist := -1.0
			for q: Array in order:
				var o: Driver = q[1]
				if not o.on_rails and not o.in_cut() and _can_enter(o) and float(q[0]) > worst_dist:
					worst_dist = float(q[0])
					worst = o
			if worst == null or not _settled(worst) or worst.in_cut() or worst_dist < dist + SWAP_MARGIN_M:
				continue
			if not _enter(worst):
				continue
			on_physics -= 1
		d.leave_rails()
		_switched[d.id] = _rail_clock
		rail_switches += 1
		on_physics += 1


## True once the driver has been in its present state (physics or rails) for MIN_STATE_S.
func _settled(d: Driver) -> bool:
	return _rail_clock - float(_switched.get(d.id, -99.0)) >= MIN_STATE_S


## A car boosting is above its top speed, which the rails never are: it goes on rails once the boost is over.
func _can_enter(d: Driver) -> bool:
	return float(d.car.get("speed")) <= float(d.car.get("top_speed")) * 1.005


func _enter(d: Driver) -> bool:
	if not _can_enter(d):
		return false
	d.enter_rails()
	_switched[d.id] = _rail_clock
	rail_switches += 1
	return true
