extends Node
## Race rules: the one race authority that owns all race state (DESIGN.md
## sections 5, 5A, 5B and 9). Knows cars only through race/race_car.gd, so rail
## cars, human cars and the opponents slice's cars race alike. Built by
## race/race.gd; tests build it directly.
##
## States (sent on the bus as race_state(state), and as state_changed here):
##   Loading, Refused (a car broke the event rules at the grid: see refusals),
##   Grid, Countdown, Racing, Paused, Respawn (the only human's car is being put
##   back), Eliminated, Spectate (Knockout), Finishing, Results.
## Bus signals sent: race_state, lap, position_changed, knockout_warning,
## eliminated, finished, respawned, objective, event_result, control_changed.
## Listened to: wreck, takedown, cell_filled, drift_started, drift_ended (for
## objectives). Car ids "player" and "p1" name the same car.
##
## Modes: circuit (config laps, default 3), knockout (cars - 1 laps, last car out
## at each leader lap, warned 3 s before), time_attack (solo, 3 laps, 1 Charge
## cell, no gadgets; medals on the Pure board only).
## Layouts: "laps" (default) or "sprint": point to point from s0 to s1 of the
## track (config "sprint": [s0, s1], else the track's first Sprint, else the
## whole of an open track). A Sprint is one "lap" that ends at the end gate.
##
## Laps: progress is the distance driven along the track. A checkpoint counts
## only when crossed in order going forwards, so reversing never adds a lap. A
## forward jump of more than MAX_STEP in one step is a refused shortcut: the
## car is put back where it left the road. Each blocked_shortcuts span adds a
## hidden checkpoint inside it. A declared shortcut (track.json "shortcuts":
## its own centre line, entry_s, exit_s, width_m, drive_types) is the one
## exception: a car inside it is at the lap distance its centre line point
## stands for (its "lap_s": beside the lap its projection, in between its
## share of the span it replaces), so laps, checkpoints, wrong way, put back
## and places work there as on the road; a car whose drive type it does not
## allow is out of bounds in it.
##
## Holding cars on the grid: every car stays live; the race sets held cars'
## controls to nothing each step before they step (this node runs at physics
## priority -50: after the computer drivers at -100, before the cars at 0).
## Pause stops the scene tree (and with it the engine's physics); the race's
## display and buttons keep working (their process mode is Always).
##
## Objectives (race/objective.gd): config "mission" adds one; it may replace
## "finish first", add timers and gates, mark cars and decide win or fail.
## Save and restore: snapshot() -> Dictionary of plain values, restore(dict).
## Bots fill in: take_over(car_id) puts a computer driver on any car mid race,
## hand_back(car_id) returns it to its human.
## Computer drivers' skills: once a physics step while racing, each computer
## driven car with a skill runner (not on rails, not held, not being put back)
## is asked should_use_now(difficulty, {humans, hazards, straight}) and the
## race presses Skill for it. Skill rules: a car a skill makes untouchable
## (RaceCar.untouchable()) is not wrecked by a hit and takes no part in a
## takedown; immune(car_id, kind) answers gadgets. A computer car the race
## moves (recovery, tests) takes its driver along, off the rails first.
## The field's rails (ai/field.gd cheap mode) wait for RAILS_AFTER seconds of
## racing: a car on rails is moved along the line, so on the grid it would
## slide out of its place, and off the line it would cut across the cars
## beside it before the field has spread out.

signal state_changed(state: String)
signal results_ready(results: Dictionary)

const Events := preload("res://games/unleashed/core/events.gd")
const RaceCar := preload("res://games/unleashed/race/race_car.gd")
const EventRules := preload("res://games/unleashed/race/event_rules.gd")
const LineDriver := preload("res://games/unleashed/race/line_driver.gd")
const OBJECTIVES_DIR := "res://games/unleashed/race/objectives/"

const LOADING := "Loading"
const REFUSED := "Refused"
const GRID := "Grid"
const COUNTDOWN := "Countdown"
const RACING := "Racing"
const PAUSED := "Paused"
const RESPAWN := "Respawn"
const ELIMINATED := "Eliminated"
const SPECTATE := "Spectate"
const FINISHING := "Finishing"
const RESULTS := "Results"

const CIRCUIT := "circuit"
const KNOCKOUT := "knockout"
const TIME_ATTACK := "time_attack"
const LAPS := "laps"
const SPRINT := "sprint"

const GRID_SECONDS := 1.0
const COUNTDOWN_SECONDS := 3.0
## Others get this long to finish after the humans have (s).
const FINISH_TIMEOUT := 20.0
## A pause after the last car finishes (or an objective decides) before the results (s).
const FINISH_BEAT := 1.5
## A wrecked car is put back after this long (the crash scene plays meanwhile) (s).
const RESPAWN_HOLD := 1.5
## Put back this far behind where it left the road, at this share of the line's speed.
const RECOVERY_BACK := 30.0
const RECOVERY_SPEED := 0.6
const GHOST_SECONDS := 1.5
## Charge cells given on recovery ("Second Wind").
const SECOND_WIND := 0.5
const KNOCKOUT_WARNING := 3.0
const ELIMINATED_HOLD := 2.0
## Seconds of racing before the field may put far cars on rails.
const RAILS_AFTER := 5.0
## Largest believable move along the track in one physics step (m).
const MAX_STEP := 12.0
## Off the road: further than this beyond the road edge (m), and how long before a car is put back.
const OFF_ROAD_MARGIN := 4.0
const OFF_ROAD_LIMIT := 4.0
const WRONG_WAY_SPEED := 4.0
const WRONG_WAY_DELAY := 0.8
## Mastery points (DESIGN.md section 6): per cell, takedown, podium, lap.
const MASTERY := {"cell": 1, "takedown": 3, "podium": 5, "lap": 2}

var track: Node3D
var cars: Array = []
## The first human slot (p1), or null in a race of computer drivers only.
var player: RaceCar
## Every human slot (p1 to p4) in slot order.
var humans: Array = []
var mode := CIRCUIT
var layout := LAPS
var laps := 3
var difficulty := "pro"
var config := {}
var state := LOADING
## Race clock: seconds since the green light.
var clock := 0.0
var gadgets_enabled := true
var finish_order: Array = []
var eliminated_order: Array = []
var results := {}
## Sprint: where it starts on the track and its length (m).
var start_s := 0.0
var race_len := 0.0
## Every random choice of the race draws from here (config "seed").
var seed_value := 1
var rng := RandomNumberGenerator.new()
## The computer drivers' field (ai/field.gd) when the race has one.
var ai_field: Node
## The race's gadget world (gadgets/gadget_world.gd), set by race.gd.
var gadgets: Node
## Event rules: the cars refused at the grid [{car, model, reason, loaner}].
var refusals: Array = []
var objectives: Array = []
## Counters for tests and the results screen.
var refused_shortcuts := 0
var takedowns_by_player := 0
## Takedowns and wrecks the race set aside because a skill made a car untouchable.
var untouchable_ignored := 0
## True while the pre race sequence (camera/intro.gd) plays: the race stays in
## Grid. set_hold_grid(false) releases it and the Grid second starts again, so
## the countdown starts only after the camera has settled.
var hold_grid := false
## Steps a computer driver's runner said "press now" (car id -> count; tests).
var skill_presses := {}

var _marks: Array[float] = []
var _sprint_marks: Array[float] = []
var _state_time := 0.0
var _finish_timer := -1.0
var _end_timer := -1.0
var _paused_from := ""
var _paused_tree := false
var _ko_done := 0
var _ko_warned := {}
var _ranked: Array = []
var _line_drivers := {}
var _handed := {}
var _cells := {}
## Declared shortcuts, and the one each car is inside (car id -> index).
var _cuts: Array = []
var _in_cut := {}


func _init() -> void:
	process_physics_priority = -50


func setup(track_node: Node3D, race_cars: Array, race_config: Dictionary) -> void:
	track = track_node
	cars = race_cars
	config = race_config
	mode = str(config.get("mode", CIRCUIT))
	difficulty = str(config.get("difficulty", "pro"))
	seed_value = int(config.get("seed", 1))
	rng.seed = seed_value
	humans = []
	player = null
	for c: RaceCar in cars:
		if c.is_player:
			humans.append(c)
	if not humans.is_empty():
		player = humans[0]
	var mission: Dictionary = config.get("mission", {})
	layout = str(config.get("layout", mission.get("layout", LAPS)))
	match mode:
		KNOCKOUT:
			laps = maxi(1, cars.size() - 1)
			layout = LAPS
		TIME_ATTACK:
			laps = 3
		_:
			laps = maxi(1, int(config.get("laps", 3)))
	var length: float = track.get("length")
	if layout == SPRINT:
		laps = 1
		var span: Array = config.get("sprint", mission.get("sprint", []))
		var sprints: Array = track.get("sprints") if "sprints" in track else []
		if span.is_empty() and not sprints.is_empty():
			span = sprints[0]
		if span.is_empty():
			span = [60.0, length - 10.0]
		start_s = float(span[0])
		race_len = float(span[1]) - start_s
		if race_len <= 0.0:
			race_len += length
	else:
		start_s = 0.0
		race_len = length * laps
	gadgets_enabled = mode != TIME_ATTACK and bool(config.get("gadgets", true))
	_cuts = _load_cuts()
	_build_marks(length)
	objectives = []
	if not mission.is_empty():
		var obj := _make_objective(mission)
		if obj != null:
			objectives.append(obj)
	var bus := Events.bus()
	if not bus.wreck.is_connected(_on_wreck):
		bus.wreck.connect(_on_wreck)
		bus.takedown.connect(_on_takedown)
		bus.cell_filled.connect(_on_cell)
		bus.drift_started.connect(_on_drift_started)
		bus.drift_ended.connect(_on_drift_ended)


func _build_marks(length: float) -> void:
	_marks = []
	_sprint_marks = []
	if layout == SPRINT:
		_sprint_marks.append(0.0)
		var inside: Array[float] = []
		for cp: float in track.get("checkpoint_s"):
			var off := fposmod(cp - start_s, length)
			if off > 1.0 and off < race_len - 1.0:
				inside.append(off)
		inside.sort()
		_sprint_marks.append_array(inside)
		_sprint_marks.append(race_len)
		return
	for cp: float in track.get("checkpoint_s"):
		_marks.append(cp)
	for span: Array in track.get("blocked_shortcuts"):
		var a := float(span[0])
		var b := float(span[1])
		if b < a:
			b += length
		_marks.append(fposmod((a + b) * 0.5, length))
	_marks.sort()
	if _marks.is_empty() or _marks[0] > 0.01:
		_marks.insert(0, 0.0)


func _make_objective(mission: Dictionary) -> RefCounted:
	var path := str(mission.get("script", ""))
	if path.is_empty():
		path = OBJECTIVES_DIR + str(mission.get("type", "race")) + ".gd"
	if not ResourceLoader.exists(path):
		push_warning("race: no objective script %s" % path)
		return null
	var script: Script = load(path)
	var obj: RefCounted = script.new()
	obj.call("setup", self, mission)
	return obj


func _exit_tree() -> void:
	if _paused_tree and is_inside_tree():
		get_tree().paused = false
		_paused_tree = false
	var bus := Events.bus()
	if bus.wreck.is_connected(_on_wreck):
		bus.wreck.disconnect(_on_wreck)
		bus.takedown.disconnect(_on_takedown)
		bus.cell_filled.disconnect(_on_cell)
		bus.drift_started.disconnect(_on_drift_started)
		bus.drift_ended.disconnect(_on_drift_ended)


## Checks the event rules at the grid, places every car and runs Grid,
## Countdown, Racing. A car the rules refuse stops the race in Refused.
func begin() -> void:
	_set_state(LOADING)
	clock = 0.0
	refusals = check_grid()
	if not refusals.is_empty():
		_set_state(REFUSED)
		return
	if ai_field != null:
		ai_field.set("cheap_mode", false)
	for i in cars.size():
		var c: RaceCar = cars[i]
		var pose := grid_pose(i)
		pose.origin.y += c.ride_height()
		c.place(pose, 0.0)
		c.s = track.call("nearest_s", c.position(), -1.0)
		c.d = _d_from_s(c.s)
		c.last_good_d = c.d
		c.hold(true)
		_sync_driver(c)
	_rank()
	_set_state(GRID)


## Every human car (and any car with a roster model) against the event rules.
func check_grid() -> Array:
	var out: Array = []
	for c: RaceCar in cars:
		if not c.is_player or c.loaner:
			continue
		var verdict := EventRules.check(c.car_model, config)
		if not bool(verdict["ok"]):
			out.append({"car": c.id, "model": c.car_model, "reason": str(verdict["reason"]), "loaner": str(verdict["loaner"])})
	return out


## Grid place i: the track's own spawns for a loop started at its line, else
## two columns behind the start of the layout.
func grid_pose(i: int) -> Transform3D:
	if layout == LAPS and start_s == 0.0:
		return track.call("spawn", i)
	var row := i / 2
	var col := i % 2
	var s: float = track.call("wrap_s", start_s - 8.0 - row * 8.0 - col * 4.0) if track.has_method("wrap_s") \
			else fposmod(start_s - 8.0 - row * 8.0 - col * 4.0, float(track.get("length")))
	var lateral := (1.0 if col == 0 else -1.0) * minf(3.5, float(track.call("width_at", s)) * 0.25)
	var t: Vector3 = track.call("tangent_at", s)
	var pos: Vector3 = track.call("point_at", s) + (track.call("left_at", s) as Vector3) * lateral
	pos.y = float(track.call("height_at", s))
	return Transform3D(Basis.looking_at(t, Vector3.UP), pos)


## Holds the race in Grid (true) or lets the countdown follow (false).
func set_hold_grid(on: bool) -> void:
	if hold_grid and not on and state == GRID:
		_state_time = 0.0
	hold_grid = on


func countdown_left() -> float:
	if state == GRID:
		return COUNTDOWN_SECONDS
	if state == COUNTDOWN:
		return maxf(COUNTDOWN_SECONDS - _state_time, 0.0)
	return 0.0


func is_running() -> bool:
	return state in [RACING, RESPAWN, ELIMINATED, SPECTATE, FINISHING]


func ranked() -> Array:
	return _ranked


## The car with this id ("player" and "p1" are the same car).
func get_car(car_id: String) -> RaceCar:
	for c: RaceCar in cars:
		if c.answers_to(car_id):
			return c
	return null


## Metres from the start to the finish (all laps, or the Sprint).
func race_length() -> float:
	return race_len


## True while the first human is last and warned of the coming knockout.
func player_warning() -> bool:
	return player != null and warning_for(player)


func warning_for(c: RaceCar) -> bool:
	return c != null and c.warned and not c.eliminated


## Slow motion (wreck scenes, photo finish) only when one human is racing.
func slow_motion_allowed() -> bool:
	var racing := 0
	for c: RaceCar in humans:
		if not c.finished and not c.eliminated:
			racing += 1
	return racing <= 1


func objective_lines(_for_car: RaceCar = null) -> Array:
	var out: Array = []
	for o: RefCounted in objectives:
		out.append_array(o.call("lines"))
	return out


func pause(on: bool) -> void:
	if on and is_running():
		_paused_from = state
		_set_state(PAUSED)
		if is_inside_tree() and not get_tree().paused:
			get_tree().paused = true
			_paused_tree = true
	elif not on and state == PAUSED:
		if _paused_tree and is_inside_tree():
			get_tree().paused = false
		_paused_tree = false
		_set_state(_paused_from)


## A human asked to be put back on the track (Reset button).
func request_reset(car_id: String = "p1") -> bool:
	var c := get_car(car_id)
	if c == null or not is_running() or c.eliminated or c.respawn_hold > 0.0 or c.is_frozen():
		return false
	_recover(c, c.last_good_d - RECOVERY_BACK)
	return true


## Moves a car to distance s along the track on the racing line at speed (tests and tools).
## Its race distance becomes the nearest one to where it was.
func place_on_line(car_id: String, s: float, speed: float) -> void:
	var c := get_car(car_id)
	var length: float = track.get("length")
	var d := c.d + wrapf(s - _s_of(c.d), -length * 0.5, length * 0.5)
	_put(c, d, speed)


## Puts a car at race distance d on the racing line at speed (tests and tools:
## the marks it skips count, as if it had driven there).
func set_progress(car_id: String, d: float, speed: float) -> void:
	var c := get_car(car_id)
	if c != null:
		_put(c, d, speed)


## Knockout spectators may jump to the results: the rest are placed as they run now.
func skip_to_results() -> void:
	if state in [SPECTATE, ELIMINATED, FINISHING]:
		_end_race()


# --- Bots fill in ----------------------------------------------------------------

## A computer driver takes the car over where it is, with its Charge, damage
## and place intact (a dropped or absent human). Returns false when it cannot.
func take_over(car_id: String) -> bool:
	var c := get_car(car_id)
	if c == null or c.controller == "ai" or c.controller == "rail" or not c.is_physics_car():
		return false
	_handed[c.id] = {"controller": c.controller, "device": c.device}
	c.controller = "ai"
	c.bot_mark = c.is_player
	if ai_field != null:
		var d: Object = ai_field.call("add_driver", c.node, c.id, difficulty, {"seed": rng.randi(), "mistakes": false})
		d.set("racing", is_running())
		d.call("sync_from_car")
	else:
		var ld := LineDriver.new(track, c.node as RigidBody3D)
		_line_drivers[c.id] = ld
	c.node.set("input_enabled", false)
	Events.bus().control_changed.emit(c.id, "ai")
	return true


## Gives a taken over car back to the human (or remote player) who had it.
func hand_back(car_id: String) -> bool:
	var c := get_car(car_id)
	if c == null or not _handed.has(c.id):
		return false
	var was: Dictionary = _handed[c.id]
	_handed.erase(c.id)
	if ai_field != null and ai_field.call("get_driver", c.id) != null:
		ai_field.call("remove_driver", c.id)
	if _line_drivers.has(c.id):
		(_line_drivers[c.id] as RefCounted).call("release")
		_line_drivers.erase(c.id)
	c.controller = str(was["controller"])
	c.device = str(was["device"])
	c.bot_mark = false
	if not c.held:
		c.release_controls()
	Events.bus().control_changed.emit(c.id, c.controller)
	return true


## The computer driver of a car (ai/field.gd), or null.
func _driver_of(c: RaceCar) -> Object:
	if ai_field == null or c.controller != "ai":
		return null
	return ai_field.call("get_driver", c.id)


## A driver whose car the race just moved: where it is on the track now, its
## distance kept continuous (catch up and its own laps stay right), its stuck
## clock started over.
func _driver_follow(d: Object) -> void:
	var adapter: Object = d.get("track")
	var car_node: Node3D = d.get("car")
	if adapter == null or car_node == null:
		return
	var prev := float(d.get("s"))
	var now := float(adapter.call("nearest_s", car_node.global_position, -1.0))
	d.set("progress", float(d.get("progress")) + float(adapter.call("delta_s", prev, now)))
	d.set("s", now)
	d.set("lateral", float(adapter.call("lateral_at", car_node.global_position, now)))
	d.set("stall_time", 0.0)
	d.set("_anchor", float(d.get("progress")))


## Computer drivers' gadgets, once a physics step (gadgets/gadget_world.gd): Rookie never aims at a human.
func _opponent_gadgets() -> void:
	if gadgets == null or not gadgets_enabled:
		return
	var human_ids: Array = []
	for h: RaceCar in humans:
		human_ids.append(h.id)
	for c: RaceCar in cars:
		if c.controller != "ai" or c.eliminated or c.finished or c.held or c.respawn_hold > 0.0:
			continue
		if bool(gadgets.call("advice", c.id, str(difficulty), {"humans": human_ids})):
			gadgets.call("use", c.id)


## Computer drivers' Skill presses (see the header), once a physics step.
func _opponent_skills() -> void:
	if ai_field == null:
		return
	var human_ids: Array = []
	for h: RaceCar in humans:
		human_ids.append(h.id)
	for c: RaceCar in cars:
		if c.controller != "ai" or c.eliminated or c.finished or c.held or c.respawn_hold > 0.0:
			continue
		var runner := c.skill_runner()
		if runner == null:
			continue
		var d := _driver_of(c)
		if d == null or bool(d.get("on_rails")) or not bool(d.get("racing")):
			continue
		var ctx := {"humans": human_ids, "hazards": [], "straight": _straight_ahead(d)}
		if bool(runner.call("should_use_now", str(d.get("difficulty")), ctx)):
			c.node.set("skill_pressed", true)
			skill_presses[c.id] = int(skill_presses.get(c.id, 0)) + 1


## True when the driver's racing line has no real bend in the next 60 m.
func _straight_ahead(d: Object) -> bool:
	var line: Object = d.get("line")
	if line == null or not line.has_method("corner_ahead"):
		return true
	var ahead: Array = line.call("corner_ahead", float(d.get("s")), 60.0, 0.012)
	return float(ahead[0]) < 0.0


## Gadgets ask before they hit a car: true when its skills make it ignore this kind now.
func immune(car_id: String, kind: String) -> bool:
	var c := get_car(car_id)
	return c != null and c.immune_to(kind)


func _sync_driver(c: RaceCar) -> void:
	if ai_field != null and c.controller == "ai":
		var d: Object = ai_field.call("get_driver", c.id)
		if d != null:
			d.call("sync_from_car")


# --- Every step --------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if state in [PAUSED, LOADING, REFUSED]:
		return
	for c: RaceCar in cars:
		if c.held:
			c.hold_step()
	_state_time += delta
	match state:
		GRID:
			if _state_time >= GRID_SECONDS and not hold_grid:
				_set_state(COUNTDOWN)
			return
		COUNTDOWN:
			if _state_time >= COUNTDOWN_SECONDS:
				_go()
			return
		RESULTS:
			return
	clock += delta
	if ai_field != null and clock >= RAILS_AFTER and not bool(ai_field.get("cheap_mode")):
		ai_field.set("cheap_mode", true)
	for id: String in _line_drivers:
		(_line_drivers[id] as RefCounted).call("drive", delta)
	_opponent_skills()
	_opponent_gadgets()
	for c: RaceCar in cars:
		if c.eliminated:
			continue
		if c.respawn_hold > 0.0:
			c.respawn_hold -= delta
			if c.respawn_hold <= 0.0:
				c.respawn_hold = 0.0
				_recover(c, c.wreck_d - RECOVERY_BACK)
				if c == player and state == RESPAWN:
					_set_state(RACING)
			continue
		if c.ghost_left > 0.0:
			c.ghost_left -= delta
			if c.ghost_left <= 0.0:
				c.ghost_left = 0.0
				c.set_ghost(false)
		_track(c, delta)
	_rank()
	for o: RefCounted in objectives:
		o.call("step", delta)
	if mode == KNOCKOUT and state != RESULTS:
		_knockout_watch()
	if state == ELIMINATED and _state_time >= ELIMINATED_HOLD:
		_set_state(SPECTATE)
	if _finish_timer >= 0.0:
		_finish_timer += delta
		if _finish_timer >= FINISH_TIMEOUT or (_all_done() and _finish_timer >= FINISH_BEAT):
			_end_race()
	elif _end_timer >= 0.0:
		_end_timer -= delta
		if _end_timer < 0.0:
			_end_race()


func _go() -> void:
	clock = 0.0
	for c: RaceCar in cars:
		c.lap_start = 0.0
		c.hold(false)
	if ai_field != null:
		ai_field.call("set_racing", true)
	if mode == TIME_ATTACK:
		for c: RaceCar in humans:
			c.add_charge(1.0)
	_set_state(RACING)
	for o: RefCounted in objectives:
		o.call("on_start")


func _d_from_s(s: float) -> float:
	var length: float = track.get("length")
	if layout == SPRINT and not bool(track.get("loop") if "loop" in track else true):
		return s - start_s
	return wrapf(s - start_s, -length * 0.5, length * 0.5)


func _s_of(d: float) -> float:
	var s := start_s + d
	return float(track.call("wrap_s", s)) if track.has_method("wrap_s") else fposmod(s, float(track.get("length")))


func _track(c: RaceCar, delta: float) -> void:
	var length: float = track.get("length")
	var pos := c.position()
	var s: float = track.call("nearest_s", pos, c.s)
	var half: float = float(track.call("width_at", s)) * 0.5
	var lateral := absf(float(track.call("lateral_at", pos, s)))
	var cut := _cut_at(c, pos, lateral - half)
	if not cut.is_empty() and bool(cut[3]):
		s = cut[0]
		half = cut[1]
		lateral = cut[2]
	var ds := wrapf(s - c.s, -length * 0.5, length * 0.5)
	var on_road := lateral <= half + OFF_ROAD_MARGIN
	if ds > MAX_STEP:
		# Left the road and came back on further round: refused.
		refused_shortcuts += 1
		_recover(c, c.last_good_d)
		return
	c.s = s
	c.d += ds
	if on_road:
		c.last_good_d = c.d
		c.off_road_time = 0.0
	else:
		c.off_road_time += delta
	c.rate = lerpf(c.rate, ds / maxf(delta, 0.0001), 1.0 - exp(-6.0 * delta))
	if c.rate < -WRONG_WAY_SPEED:
		c.wrong_way_time += delta
	else:
		c.wrong_way_time = 0.0
	c.wrong_way = c.wrong_way_time > WRONG_WAY_DELAY
	while c.d >= _target(c.passed):
		_pass_mark(c)
	var barred := not cut.is_empty() and not bool(cut[3])
	if c.respawn_hold <= 0.0 and (barred or not bool(track.call("in_bounds", pos, c.drive_type)) or c.off_road_time > OFF_ROAD_LIMIT):
		_recover(c, c.last_good_d - RECOVERY_BACK)


## Race distance of the j-th mark (j = 0 is the first start line crossing).
func _target(j: int) -> float:
	if layout == SPRINT:
		return _sprint_marks[j] if j < _sprint_marks.size() else INF
	var count := _marks.size()
	return floorf(float(j) / count) * float(track.get("length")) + _marks[j % count]


func _pass_mark(c: RaceCar) -> void:
	var j := c.passed
	c.passed += 1
	if layout == SPRINT:
		if j == _sprint_marks.size() - 1:
			_complete_lap(c, 1)
		return
	if j == 0 or j % _marks.size() != 0:
		return
	_complete_lap(c, j / _marks.size())


func _complete_lap(c: RaceCar, lap_number: int) -> void:
	var lap_time := clock - c.lap_start
	c.lap_start = clock
	c.laps_done = lap_number
	c.lap_times.append(lap_time)
	if c.best_lap < 0.0 or lap_time < c.best_lap:
		c.best_lap = lap_time
	Events.bus().lap.emit(c.id, lap_number, lap_time)
	_relay("lap", [c.id, lap_number, lap_time])
	if c.finished:
		return
	if mode == KNOCKOUT:
		if lap_number > _ko_done:
			_ko_done = lap_number
			_knockout_eliminate()
	elif lap_number >= laps:
		_finish(c)


## Race distance used for places: never past the next mark it owes.
func _progress(c: RaceCar) -> float:
	return minf(c.d, _target(c.passed))


func _rank() -> void:
	var running: Array = []
	for c: RaceCar in cars:
		if not c.finished and not c.eliminated:
			running.append(c)
	running.sort_custom(func(a: RaceCar, b: RaceCar) -> bool: return _progress(a) > _progress(b))
	var out: Array = finish_order.duplicate()
	out.append_array(running)
	var gone := eliminated_order.duplicate()
	gone.reverse()
	out.append_array(gone)
	_ranked = out
	for i in out.size():
		var c: RaceCar = out[i]
		if c.rank != i + 1:
			c.rank = i + 1
			Events.bus().position_changed.emit(c.id, c.rank)


func _humans_done() -> bool:
	for c: RaceCar in humans:
		if not c.finished and not c.eliminated:
			return false
	return true


func _finish(c: RaceCar) -> void:
	c.finished = true
	c.finish_time = clock
	finish_order.append(c)
	_rank()
	Events.bus().finished.emit(c.id, finish_order.size(), clock)
	_relay("finished", [c.id, finish_order.size(), clock])
	if state == RESULTS:
		return
	if c.is_player and _humans_done() and _finish_timer < 0.0:
		_finish_timer = 0.0
		_set_state(FINISHING)
	elif humans.is_empty() and _all_done():
		_end_timer = FINISH_BEAT


func _all_done() -> bool:
	for c: RaceCar in cars:
		if not c.finished and not c.eliminated:
			return false
	return true


# --- Knockout ------------------------------------------------------------------

func _active() -> Array:
	var out: Array = []
	for c: RaceCar in _ranked:
		if not c.eliminated and not c.finished:
			out.append(c)
	return out


func _knockout_watch() -> void:
	var active := _active()
	if active.size() < 2:
		return
	var leader: RaceCar = active[0]
	var lap_number := leader.laps_done + 1
	if lap_number <= _ko_done:
		return
	var to_line := float(lap_number) * float(track.get("length")) - leader.d
	if to_line > 400.0 or _seconds_to_go(leader, to_line) > KNOCKOUT_WARNING:
		return
	var last: RaceCar = active[-1]
	var warned: Array = _ko_warned.get(lap_number, [])
	if not warned.has(last.id):
		warned.append(last.id)
		_ko_warned[lap_number] = warned
		for c: RaceCar in active:
			c.warned = c == last
		Events.bus().knockout_warning.emit(last.id)


## Seconds a car needs for the next `distance` metres, if it keeps its present
## share of the track's speed profile.
func _seconds_to_go(c: RaceCar, distance: float) -> float:
	var share := clampf(c.rate / maxf(float(track.call("speed_at", c.s)), 1.0), 0.3, 1.5)
	var seconds := 0.0
	var done := 0.0
	var step := 4.0
	while done < distance:
		var piece := minf(step, distance - done)
		seconds += piece / maxf(float(track.call("speed_at", c.s + done + piece * 0.5)) * share, 1.0)
		done += piece
	return seconds


func _knockout_eliminate() -> void:
	_rank()
	var active := _active()
	if active.size() < 2:
		return
	var last: RaceCar = active[-1]
	last.eliminated = true
	last.warned = false
	last.out_lap = _ko_done
	if ai_field != null and last.controller == "ai" and ai_field.call("get_driver", last.id) != null:
		ai_field.call("remove_driver", last.id)
	last.freeze(true)
	last.set_ghost(true)
	if not last.is_player:
		last.node.visible = false
	eliminated_order.append(last)
	for c: RaceCar in cars:
		c.warned = false
	_rank()
	Events.bus().eliminated.emit(last.id)
	_relay("eliminated", [last.id])
	if last.is_player and _humans_done() and humans.size() >= 1:
		_set_state(ELIMINATED)
	active = _active()
	if active.size() == 1:
		var winner: RaceCar = active[0]
		_finish(winner)
		if not winner.is_player:
			_end_timer = FINISH_BEAT


# --- Wrecks, takedowns, objectives ----------------------------------------------

func _on_wreck(car_id: String, point: Vector3, strength: float) -> void:
	var c := get_car(car_id)
	if c == null or not is_running() or c.eliminated or c.respawn_hold > 0.0:
		return
	if c.untouchable():
		untouchable_ignored += 1
		return
	c.wrecks += 1
	c.respawn_hold = RESPAWN_HOLD
	c.wreck_d = c.last_good_d
	if c == player and state == RACING and humans.size() == 1:
		_set_state(RESPAWN)
	_relay("wreck", [c.id, point, strength])


func _on_takedown(attacker: String, victim: String, cause: String) -> void:
	var a := get_car(attacker)
	var v0 := get_car(victim)
	if (a != null and a.untouchable()) or (v0 != null and v0.untouchable()):
		untouchable_ignored += 1
		return
	if a != null:
		a.takedowns += 1
		if a == player:
			takedowns_by_player += 1
	var v := get_car(victim)
	_relay("takedown", [a.id if a != null else attacker, v.id if v != null else victim, cause])


func _on_cell(car_id: String, cells: int) -> void:
	var c := get_car(car_id)
	if c != null and is_running():
		_cells[c.id] = int(_cells.get(c.id, 0)) + 1
		_relay("cell_filled", [c.id, cells])


func _on_drift_started(car_id: String) -> void:
	var c := get_car(car_id)
	_relay("drift_started", [c.id if c != null else car_id])


func _on_drift_ended(car_id: String, clean: bool) -> void:
	var c := get_car(car_id)
	_relay("drift_ended", [c.id if c != null else car_id, clean])


func _relay(kind: String, args: Array) -> void:
	if not is_running() and kind != "race_end":
		return
	for o: RefCounted in objectives:
		if str(o.get("state")) == "running":
			o.call("on_event", kind, args)


## Called by an objective when it decides: tell the bus, end the race after a beat.
func objective_decided(obj: RefCounted) -> void:
	Events.bus().objective.emit(str(obj.get("mission_id")), str(obj.get("state")), float(obj.call("progress")))
	if bool(obj.get("ends_race")) and state != RESULTS and _end_timer < 0.0:
		_end_timer = FINISH_BEAT
		_finish_timer = -1.0


## Puts a car back on the racing line at race distance d: 60% of the line's
## speed, ghosted for 1.5 s, half a Charge cell.
func _recover(c: RaceCar, d: float) -> void:
	d = maxf(d, -40.0) if layout == SPRINT else d
	_put(c, d, RECOVERY_SPEED * float(track.call("speed_at", _s_of(d), c.drive_type)))
	c.set_ghost(true)
	c.ghost_left = GHOST_SECONDS
	c.add_charge(SECOND_WIND)
	Events.bus().respawned.emit(c.id)
	_relay("respawned", [c.id])


func _put(c: RaceCar, d: float, speed: float) -> void:
	var driver := _driver_of(c)
	if driver != null and bool(driver.get("on_rails")):
		driver.call("leave_rails")
	var s := _s_of(d)
	var t: Vector3 = track.call("tangent_at", s)
	var pos: Vector3 = track.call("race_point_at", s)
	pos.y = float(track.call("height_at", s)) + c.ride_height()
	var in_cut := _cut_pose(c, s)
	if not in_cut.is_empty():
		pos = in_cut[0] + Vector3.UP * c.ride_height()
		t = in_cut[1]
	c.place(Transform3D(Basis.looking_at(t, Vector3.UP), pos), speed)
	c.s = s
	c.d = d
	c.last_good_d = d
	c.rate = speed
	c.wrong_way = false
	c.wrong_way_time = 0.0
	c.off_road_time = 0.0
	if driver != null:
		_driver_follow(driver)


# --- Declared shortcuts ----------------------------------------------------------

## The track's shortcuts from its track.json (or the track's "shortcuts" meta).
func _load_cuts() -> Array:
	var raw: Array = []
	if track.has_meta("shortcuts"):
		raw = track.get_meta("shortcuts")
	elif "track_id" in track:
		var path := "res://games/unleashed/tracks/%s/track.json" % str(track.get("track_id"))
		if FileAccess.file_exists(path):
			var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
			if data is Dictionary:
				raw = (data as Dictionary).get("shortcuts", [])
	var out: Array = []
	for sc: Dictionary in raw:
		var pts := PackedVector3Array()
		var us := PackedFloat32Array()
		var laps := PackedFloat32Array(sc.get("lap_s", []))
		var run := 0.0
		var box := Rect2()
		for row: Array in sc.get("centre", []):
			var p := Vector3(float(row[0]), float(row[1]), float(row[2]))
			if not pts.is_empty():
				run += Vector2(p.x, p.z).distance_to(Vector2(pts[pts.size() - 1].x, pts[pts.size() - 1].z))
			box = Rect2(p.x, p.z, 0, 0) if pts.is_empty() else box.expand(Vector2(p.x, p.z))
			pts.append(p)
			us.append(run)
		if pts.size() < 2 or laps.size() != pts.size():
			continue
		var half := float(sc.get("width_m", 8.0)) * 0.5 + 0.5
		out.append({"pts": pts, "u": us, "lap": laps, "len": run, "half": half, "box": box.grow(half + 2.0),
				"s0": float(sc.get("entry_s", 0.0)), "s1": float(sc.get("exit_s", 0.0)),
				"types": sc.get("drive_types", ["wheels", "hover"])})
	return out


## A car beyond the barrier line (1.7 m past the road's edge: gutter and the
## narrowest run off) inside a declared shortcut: [s on the lap, the
## shortcut's half width, the car's distance from its centre line, allowed for
## the car's drive type]; [] anywhere else.
func _cut_at(c: RaceCar, pos: Vector3, past_edge: float) -> Array:
	if _cuts.is_empty() or past_edge <= 1.7:
		_in_cut.erase(c.id)
		return []
	for k in _cuts.size():
		var cut: Dictionary = _cuts[k]
		if not (cut["box"] as Rect2).has_point(Vector2(pos.x, pos.z)):
			continue
		var pts: PackedVector3Array = cut["pts"]
		var us: PackedFloat32Array = cut["u"]
		var laps: PackedFloat32Array = cut["lap"]
		var best := INF
		var best_u := 0.0
		var best_s := 0.0
		for i in pts.size() - 1:
			var ab := Vector2(pts[i + 1].x - pts[i].x, pts[i + 1].z - pts[i].z)
			var ap := Vector2(pos.x - pts[i].x, pos.z - pts[i].z)
			var f := clampf(ap.dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
			var d2 := (ap - ab * f).length_squared()
			if d2 < best:
				best = d2
				best_u = lerpf(us[i], us[i + 1], f)
				best_s = lerpf(laps[i], laps[i + 1], f)
		var half := float(cut["half"])
		var len_u := float(cut["len"])
		if best > (half + 1.0) * (half + 1.0) or best_u <= 0.5 or best_u >= len_u - 0.5:
			continue
		var allowed: bool = c.drive_type in (cut["types"] as Array)
		if allowed:
			_in_cut[c.id] = k
		else:
			_in_cut.erase(c.id)
		return [fposmod(best_s, float(track.get("length"))), half, sqrt(best), allowed]
	_in_cut.erase(c.id)
	return []


## Where a car the race puts back at lap distance s stands when it was inside
## a shortcut and s falls inside the span it replaces: [point, direction]; else [].
func _cut_pose(c: RaceCar, s: float) -> Array:
	var k := int(_in_cut.get(c.id, -1))
	if k < 0:
		return []
	var cut: Dictionary = _cuts[k]
	var laps: PackedFloat32Array = cut["lap"]
	var length: float = track.get("length")
	var x := float(cut["s0"]) + fposmod(s - float(cut["s0"]), length)
	if x <= laps[1] or x >= laps[laps.size() - 2]:
		_in_cut.erase(c.id)
		return []
	var pts: PackedVector3Array = cut["pts"]
	var i := 0
	while i < pts.size() - 2 and laps[i + 1] < x:
		i += 1
	var a := pts[i].lerp(pts[i + 1], clampf((x - laps[i]) / maxf(laps[i + 1] - laps[i], 0.001), 0.0, 1.0))
	var dir := pts[i + 1] - pts[i]
	dir.y = 0.0
	return [a, dir.normalized()]


# --- Save and restore --------------------------------------------------------------

## The whole race state as plain values (numbers, strings, bools, arrays,
## dictionaries with string keys): survives JSON. Each car's own saved state is
## inside its entry (the car's snapshot() when it has one).
func snapshot() -> Dictionary:
	var car_rows: Array = []
	for c: RaceCar in cars:
		car_rows.append(c.snapshot())
	var objs: Array = []
	for o: RefCounted in objectives:
		objs.append(o.call("snapshot"))
	var warned: Array = []
	for k: Variant in _ko_warned:
		warned.append([int(k), (_ko_warned[k] as Array).duplicate()])
	var handed := {}
	for k: String in _handed:
		handed[k] = (_handed[k] as Dictionary).duplicate()
	return {
		"format": 1, "state": state, "state_time": _state_time, "paused_from": _paused_from, "clock": clock,
		"mode": mode, "layout": layout, "laps": laps, "start_s": start_s, "race_len": race_len, "seed": seed_value,
		"rng_state": str(rng.state), "ko_done": _ko_done, "ko_warned": warned, "finish_timer": _finish_timer,
		"end_timer": _end_timer, "finish_order": finish_order.map(func(c: RaceCar) -> String: return c.id),
		"eliminated_order": eliminated_order.map(func(c: RaceCar) -> String: return c.id),
		"refused_shortcuts": refused_shortcuts, "takedowns_by_player": takedowns_by_player, "cells": _cells.duplicate(),
		"handed": handed, "cars": car_rows, "objectives": objs,
	}


## Puts the race back as snapshot() found it (the same cars must be in the race).
func restore(data: Dictionary) -> void:
	_state_time = float(data.get("state_time", 0.0))
	_paused_from = str(data.get("paused_from", ""))
	clock = float(data.get("clock", 0.0))
	laps = int(data.get("laps", laps))
	start_s = float(data.get("start_s", start_s))
	race_len = float(data.get("race_len", race_len))
	seed_value = int(data.get("seed", seed_value))
	rng.seed = seed_value
	rng.state = int(str(data.get("rng_state", str(rng.state))))
	_ko_done = int(data.get("ko_done", 0))
	_ko_warned = {}
	for row: Array in data.get("ko_warned", []):
		_ko_warned[int(row[0])] = (row[1] as Array).duplicate()
	_finish_timer = float(data.get("finish_timer", -1.0))
	_end_timer = float(data.get("end_timer", -1.0))
	refused_shortcuts = int(data.get("refused_shortcuts", 0))
	takedowns_by_player = int(data.get("takedowns_by_player", 0))
	_cells = (data.get("cells", {}) as Dictionary).duplicate()
	for row: Dictionary in data.get("cars", []):
		var c := get_car(str(row.get("id", "")))
		if c == null:
			continue
		var want := str(row.get("controller", c.controller))
		var handed: Dictionary = data.get("handed", {})
		if want == "ai" and c.controller != "ai" and handed.has(c.id):
			take_over(c.id)
			_handed[c.id] = (handed[c.id] as Dictionary).duplicate()
		elif want != "ai" and c.controller == "ai" and _handed.has(c.id):
			hand_back(c.id)
		c.restore(row)
		c.controller = want
		if c.held:
			c.hold_step()
		elif c.controller == "human":
			c.release_controls()
		_sync_driver(c)
	finish_order = []
	for id: String in data.get("finish_order", []):
		finish_order.append(get_car(id))
	eliminated_order = []
	for id: String in data.get("eliminated_order", []):
		eliminated_order.append(get_car(id))
	for i in mini(objectives.size(), (data.get("objectives", []) as Array).size()):
		(objectives[i] as RefCounted).call("restore", data["objectives"][i])
	_rank()
	var next := str(data.get("state", state))
	if next != state:
		_set_state(next)
		_state_time = float(data.get("state_time", 0.0))


# --- End -------------------------------------------------------------------------

func _end_race() -> void:
	if state == RESULTS:
		return
	_relay("race_end", [])
	_finish_timer = -1.0
	_end_timer = -1.0
	_rank()
	for c: RaceCar in _ranked:
		if not c.finished and not c.eliminated:
			c.finished = true
			finish_order.append(c)
			Events.bus().finished.emit(c.id, finish_order.size(), -1.0)
	_rank()
	for c: RaceCar in cars:
		c.freeze(true)
	results = _build_results()
	_set_state(RESULTS)
	if player != null:
		Events.bus().event_result.emit(str(config.get("event_id", "")), mode, difficulty, player.rank, player.car_model,
				str(config.get("level_cap", "")))
	results_ready.emit(results)


func _human_row(c: RaceCar) -> Dictionary:
	var podium := 1 if c.rank <= 3 and c.finish_time >= 0.0 else 0
	var mastery: int = int(_cells.get(c.id, 0)) * MASTERY["cell"] + c.takedowns * MASTERY["takedown"] \
			+ podium * MASTERY["podium"] + c.laps_done * MASTERY["lap"]
	return {"id": c.id, "place": c.rank, "time": c.finish_time, "best_lap": c.best_lap, "wrecks": c.wrecks,
			"takedowns": c.takedowns, "car": c.car_model, "loaner": c.loaner,
			"underdog": EventRules.underdog(c.car_model, config, c.loaner),
			"pay_multiplier": EventRules.LOANER_PAY if c.loaner else 1.0,
			"mastery": 0 if c.loaner else mastery, "bot": c.controller == "ai"}


func _build_results() -> Dictionary:
	var rows := []
	for c: RaceCar in _ranked:
		rows.append({
			"id": c.id, "name": c.display_name, "place": c.rank, "player": c.is_player,
			"time": c.finish_time, "best_lap": c.best_lap, "laps": c.laps_done,
			"finished": c.finish_time >= 0.0, "eliminated": c.eliminated, "out_lap": c.out_lap,
			"controller": c.controller, "bot": c.bot_mark, "car": c.car_model, "tags": c.tags.duplicate(),
		})
	var skills := EventRules.skills_for(config, mode)
	var out := {
		"mode": mode, "layout": layout, "laps": laps, "difficulty": difficulty, "track": str(track.get("track_id")),
		"rows": rows, "grid": cars.size(), "event_id": str(config.get("event_id", "")),
		"event_type": str(config.get("event_type", "")), "cap": str(config.get("level_cap", "")),
		"drive_rule": str(config.get("drive_rule", "any")), "fairness": str(config.get("fairness", "open")),
		"skills": str(config.get("skills", "pure" if mode == TIME_ATTACK else "on")), "board": skills["board"],
		"unlock_progress": (config.get("unlock_progress", []) as Array).duplicate(),
	}
	var hs: Array = []
	for c: RaceCar in humans:
		hs.append(_human_row(c))
	out["humans"] = hs
	if player != null:
		var me: Dictionary = hs[0]
		out["place"] = player.rank
		out["time"] = player.finish_time
		out["best_lap"] = player.best_lap
		out["wrecks"] = player.wrecks
		out["takedowns"] = takedowns_by_player
		out["eliminated"] = player.eliminated
		out["underdog"] = me["underdog"]
		out["loaner"] = me["loaner"]
		out["mastery"] = me["mastery"]
		out["car"] = player.car_model
		if mode == CIRCUIT:
			out["stars"] = _stars()
		if mode == TIME_ATTACK:
			out["medal_times"] = medal_times()
			# Medals only on the Pure board (skills off); the Open board keeps a time only.
			out["medal"] = medal_for(player.finish_time) if skills["board"] == "pure" else ""
	if not objectives.is_empty():
		out["mission"] = (objectives[0] as RefCounted).call("summary")
	return out


## Circuit stars: top half of the grid, the win, the event objective.
func _stars() -> Array:
	var top_half := player.rank <= int(ceil(cars.size() / 2.0))
	var win := player.rank == 1
	var objective := false
	var obj: Dictionary = config.get("objective", {})
	match str(obj.get("kind", "")):
		"takedowns":
			objective = takedowns_by_player >= int(obj.get("count", 1))
		"no_wrecks":
			objective = player.wrecks == 0 and player.finish_time >= 0.0
		"beat_rival":
			var rival := get_car(str(obj.get("rival", "")))
			objective = rival != null and rival.rank > player.rank
	return [top_half, win, objective and top_half]


## Time attack medal times for the whole race (s): from the track, or from its speed profile.
func medal_times() -> Dictionary:
	var given: Dictionary = track.get("medal_times")
	if not given.is_empty():
		return given
	var ref: float = float(track.call("reference_lap_time")) * laps
	return {"unleashed": ref * 1.0, "gold": ref * 1.06, "silver": ref * 1.14, "bronze": ref * 1.25}


func medal_for(time: float) -> String:
	if time < 0.0:
		return ""
	var m := medal_times()
	for name: String in ["unleashed", "gold", "silver", "bronze"]:
		if m.has(name) and time <= float(m[name]):
			return name
	return ""


func _set_state(next: String) -> void:
	state = next
	_state_time = 0.0
	state_changed.emit(next)
	Events.bus().race_state.emit(next)
