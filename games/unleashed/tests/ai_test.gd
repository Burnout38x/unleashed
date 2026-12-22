extends SceneTree
## Headless opponents test (slice S4). Builds the grey track and AI cars on the
## real car physics, then checks:
##   1. pace: a clean reference lap, then Rookie, Pro and Legend solo laps
##      (mistakes on, catch up off) land inside section 5's pace bands;
##   2. race: 12 bots (4 of each difficulty) all finish 10 laps, none without
##      3 m of progress for 5 s or more, none above its car's top speed;
##   3. rail mode: far cars leave physics and come back without a jump in place
##      or speed, and never pass their top speed on rails;
##   4. catch up stays inside the table and never plans above top speed.
## Final line: AI PASS <n> checks  or  AI FAIL <reason>.
## Run: godot --headless --path <project> --script res://games/unleashed/tests/ai_test.gd
##   extra args after `--`: pace (pace phase only), race (race phase only)
##
## Speed: the physics step stays 1/60 s (what the game uses) but the engine
## runs SPEED_UP times more steps per real second (physics_ticks_per_second and
## time_scale raised together, as drive_test.gd does). Headless with no
## rendering it runs as fast as the CPU allows; every time below is simulated
## seconds counted in physics steps.

const TrackScript := preload("res://games/unleashed/scripts/track.gd")
const Field := preload("res://games/unleashed/ai/field.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const Traffic := preload("res://games/unleashed/charge/traffic.gd")
const ChargeScript := preload("res://games/unleashed/charge/charge.gd")
const STEP := 1.0 / 60.0
const SPEED_UP := 40
const TIMED_LAPS := 4
## The reference lap's own boost habit (what Pro's was when the bands were measured), so the yardstick
## stays put when a difficulty's boosting is tuned.
const REFERENCE_BOOST_FROM := 0.35
const RACE_LAPS := 10
const RACE_CARS := 12
## Speed tolerance over a car's top speed (1%): the jump's landing can add a little.
const SPEED_TOLERANCE := 1.01
const WATCHDOG_MS := 540000

var world: Node3D
var track: Node3D
var field: Field
var checks := 0
var failed := ""
var numbers := {}
var watch: Array = []
var speed_fault := ""
var overlaps := 0
var _overlap_pairs := {}
var contact_speeds: Array[float] = []
var contact_kinds := {}
var completed: Array[String] = []
var _last_touch := {}
var pushed_top := 0.0
var _done := false
var worst_contact := 0.0
var worst_contact_info := ""
var boost_starts := 0
var boost_start_fault := ""
var _boost_was := {}


func _initialize() -> void:
	Engine.physics_ticks_per_second = 60 * SPEED_UP
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = 64
	world = Node3D.new()
	world.name = "World"
	root.add_child(world)
	track = TrackScript.new()
	track.name = "Track"
	world.add_child(track)
	field = Field.new()
	world.add_child(field)
	_run.call_deferred()


## Watchdog: a script error inside a phase stops its coroutine without
## returning; this ends the run as a failure instead of hanging.
func _process(_delta: float) -> bool:
	if Time.get_ticks_msec() > WATCHDOG_MS and not _done:
		_finish("watchdog: no result after %d s (a phase stopped on a script error, or ran too slow)" % (WATCHDOG_MS / 1000))
	return false


func _physics_process(_delta: float) -> bool:
	for d in watch:
		if not is_instance_valid(d.car):
			continue
		# The first step of each boost: the allowance must already cover the speed.
		var asked: bool = bool(d.car.get("boosting")) and float(d.car.get("charge")) > 0.0
		if asked and not bool(_boost_was.get(d.id, false)) and not d.on_rails:
			boost_starts += 1
			# No tolerance here: the step a boost begins is exactly where a late allowance shows (a car at top speed gains a little).
			if float(d.car.get("speed")) > d.speed_allowance() and boost_start_fault.is_empty():
				boost_start_fault = "%s at %.2f m/s, allowance %.2f" % [d.id, float(d.car.get("speed")), d.speed_allowance()]
		_boost_was[d.id] = asked
		var v: float = d.car.get("speed")
		var top: float = d.car.get("top_speed")
		var limit: float = d.speed_allowance() * SPEED_TOLERANCE
		# A shove from another car is physics, not the driver: the second after
		# a car to car contact is reported apart, not counted against the driver.
		var touched: bool = d.car.get_colliding_bodies().any(func(b: Node) -> bool: return b is RigidBody3D)
		if touched:
			_last_touch[d.id] = d.race_time
		if v > limit and d.race_time - float(_last_touch.get(d.id, -99.0)) < 1.0:
			pushed_top = maxf(pushed_top, v / float(d.car.get("top_speed")))
			continue
		if v > limit and speed_fault.is_empty():
			speed_fault = "%s at %.2f m/s, limit %.2f (top %.1f, boosted %s, rails %s, airborne %.2f s, touching %d cars)" % [
					d.id, v, limit, top, str(d.over_top_by_boost), str(d.on_rails), float(d.car.get("airborne_time")),
					d.car.get_colliding_bodies().filter(func(b: Node) -> bool: return b is RigidBody3D).size()]
	# Real car to car contacts (the cars report their contacts): each new
	# touching pair is counted once, with its closing speed.
	for d in watch:
		if not is_instance_valid(d.car) or d.on_rails:
			continue
		for body in d.car.get_colliding_bodies():
			if body is RigidBody3D and body != d.car:
				var key := "%d|%d" % [mini(d.car.get_instance_id(), body.get_instance_id()), maxi(d.car.get_instance_id(), body.get_instance_id())]
				if not _overlap_pairs.has(key):
					_overlap_pairs[key] = true
					overlaps += 1
					var rel: Vector3 = (body as RigidBody3D).linear_velocity - d.car.linear_velocity
					rel.y = 0.0
					var closing := rel.length()
					contact_speeds.append(closing)
					var other = null
					for w in watch:
						if w.car == body:
							other = w
					if other != null:
						var along: float = absf(field.track.delta_s(d.s, other.s))
						var kind := "side" if along < 3.0 else "rear"
						var when := "start" if d.race_time < 15.0 else "race"
						var tag := "%s_%s_%s" % [when, kind, "hard" if closing >= 7.0 else "soft"]
						contact_kinds[tag] = int(contact_kinds.get(tag, 0)) + 1
					if closing > worst_contact:
						worst_contact = closing
						worst_contact_info = "%s with %s at %.1f m/s, %.0f s" % [d.id, body.name, closing, d.race_time]
	# Pairs not touching any more are forgotten so a new touch counts again.
	var still := {}
	for d in watch:
		if not is_instance_valid(d.car):
			continue
		for body in d.car.get_colliding_bodies():
			if body is RigidBody3D and body != d.car:
				still["%d|%d" % [mini(d.car.get_instance_id(), body.get_instance_id()), maxi(d.car.get_instance_id(), body.get_instance_id())]] = true
	for key: String in _overlap_pairs.keys():
		if not still.has(key):
			_overlap_pairs.erase(key)
	return false


func _check(ok: bool, sentence: String, detail: String = "") -> bool:
	if not failed.is_empty():
		return false
	checks += 1
	print("%s %s%s" % ["ok  " if ok else "FAIL", sentence, (" (" + detail + ")") if not detail.is_empty() else ""])
	if not ok:
		failed = sentence + ((": " + detail) if not detail.is_empty() else "")
	return ok


func _run() -> void:
	await physics_frame
	# The track builds its centre line in _ready, which runs once the tree starts.
	field.setup(track, null)
	var args := OS.get_cmdline_user_args()
	var only := args[0] if args.size() > 0 else ""
	var t0 := Time.get_ticks_msec()
	# A script error aborts a phase without a failed check: every phase must
	# say it reached its end, or the test fails.
	var phases: Array[String] = ["catch_up"]
	_check_catch_up()
	_check_takedown_untouchable()
	if failed.is_empty() and (only == "" or only == "pace"):
		phases.append("pace")
		await _test_pace()
	if failed.is_empty() and (only == "" or only == "race"):
		phases.append("race")
		await _test_race()
		phases.append("boost_first_step")
		await _test_boost_first_step()
	if failed.is_empty() and (only == "" or only == "rails"):
		phases.append("rails")
		await _test_rails()
		phases.append("rail_entry")
		await _test_rail_entry()
	for phase in phases:
		if failed.is_empty() and not completed.has(phase):
			failed = "phase %s did not complete (script error above)" % phase
	numbers["wall_seconds"] = (Time.get_ticks_msec() - t0) / 1000.0
	_finish(failed)


# --- 1. Pace bands ---------------------------------------------------------------

func _solo(id: String, difficulty: String, options: Dictionary) -> Array:
	var d = field.spawn_driver(id, difficulty, 0, world, options)
	watch = [d]
	speed_fault = ""
	await physics_frame
	field.set_racing(true)
	var steps := 0
	var limit := roundi((TIMED_LAPS + 1) * 90.0 / STEP)
	while d.laps_done() < TIMED_LAPS + 1 and steps < limit:
		await physics_frame
		steps += 1
	field.set_racing(false)
	watch = []
	var laps: Array = d.lap_times.slice(1, TIMED_LAPS + 1)
	var info := {"laps": laps, "mistakes": d.mistakes, "respawns": d.respawns, "stall": d.max_stall, "fault": speed_fault}
	field.remove_driver(id, true)
	await physics_frame
	return [laps, info]


static func _mean(values: Array) -> float:
	if values.is_empty():
		return INF
	var t := 0.0
	for v in values:
		t += float(v)
	return t / values.size()


func _test_pace() -> void:
	var ref: Array = await _solo("reference", "pro", {"pace": 1.0, "mistakes": false, "boost_from": REFERENCE_BOOST_FROM})
	var ref_mean := _mean(ref[0])
	numbers["reference_lap_s"] = snappedf(ref_mean, 0.01)
	print("     reference laps %s" % str(_rounded(ref[0])))
	if not _check(ref[0].size() == TIMED_LAPS and ref[1]["respawns"] == 0 and ref[1]["fault"] == "",
			"the reference driver laps cleanly", "laps %s, respawns %d %s" % [str(_rounded(ref[0])), ref[1]["respawns"], ref[1]["fault"]]):
		return
	for diff: String in ["rookie", "pro", "legend"]:
		var run: Array = await _solo(diff, diff, {"seed": 7})
		var mean := _mean(run[0])
		var pace := ref_mean / mean
		var band: Array = field.tuning["difficulties"][diff]["band"]
		numbers["%s_lap_s" % diff] = snappedf(mean, 0.01)
		numbers["%s_pace" % diff] = snappedf(pace, 0.001)
		print("     %s laps %s, %d mistakes, %d respawns" % [diff, str(_rounded(run[0])), run[1]["mistakes"], run[1]["respawns"]])
		if not _check(run[0].size() == TIMED_LAPS and pace >= float(band[0]) and pace <= float(band[1]),
				"%s pace is inside its band" % diff,
				"%.1f%% of the reference (band %d to %d%%), mean lap %.2f s against %.2f s" % [
					pace * 100.0, roundi(band[0] * 100.0), roundi(band[1] * 100.0), mean, ref_mean]):
			return
		if not _check(run[1]["fault"] == "", "%s never exceeds its car's top speed" % diff, run[1]["fault"]):
			return
	# A Rival drives at the top of its band and never beyond it.
	for diff: String in ["rookie", "pro", "legend"]:
		var rival: Array = await _solo("rival_" + diff, diff, {"seed": 9, "rival": true})
		var rival_pace := ref_mean / _mean(rival[0])
		var band: Array = field.tuning["difficulties"][diff]["band"]
		var plain := float(numbers["%s_pace" % diff])
		numbers["%s_rival_pace" % diff] = snappedf(rival_pace, 0.001)
		if not _check(rival_pace <= float(band[1]) and rival_pace >= plain - 0.003 and rival[1]["fault"] == "",
				"a %s Rival drives at the top of the band, never beyond" % diff,
				"%.1f%% against the plain driver's %.1f%% (band top %d%%) %s" % [rival_pace * 100.0, plain * 100.0,
					roundi(band[1] * 100.0), rival[1]["fault"]]):
			return
	completed.append("pace")


static func _rounded(values: Array) -> Array:
	var out := []
	for v in values:
		out.append(snappedf(float(v), 0.01))
	return out


# --- 2. Twelve bots, ten laps ------------------------------------------------------------

func _test_race() -> void:
	var made: Array = []
	for i in RACE_CARS:
		# Rookies on the front rows, Legends at the back, so the field has to pass.
		var diff: String = ["rookie", "pro", "legend"][i * 3 / RACE_CARS]
		made.append(field.spawn_driver("bot%02d" % i, diff, i, world, {"seed": 100 + i}))
	watch = made
	speed_fault = ""
	overlaps = 0
	contact_speeds.clear()
	worst_contact = 0.0
	await physics_frame
	field.set_racing(true)
	var steps := 0
	var limit := roundi(RACE_LAPS * 90.0 / STEP)
	var all_done := false
	var max_physics_usec := 0.0
	while steps < limit:
		await physics_frame
		steps += 1
		all_done = true
		for d in made:
			if d.laps_done() < RACE_LAPS:
				all_done = false
				break
		if all_done:
			break
	field.set_racing(false)
	watch = []
	var worst_stall := 0.0
	var worst_id := ""
	var respawns := 0
	var mistakes := 0
	var unfinished: Array = []
	for d in made:
		if d.max_stall > worst_stall:
			worst_stall = d.max_stall
			worst_id = d.id
		respawns += d.respawns
		mistakes += d.mistakes
		if d.laps_done() < RACE_LAPS:
			unfinished.append("%s %d laps" % [d.id, d.laps_done()])
	var by_diff := {}
	for d in made:
		var key: String = d.difficulty
		if not by_diff.has(key):
			by_diff[key] = []
		by_diff[key].append_array(d.lap_times.slice(1))
	for key: String in by_diff:
		numbers["race_%s_mean_lap_s" % key] = snappedf(_mean(by_diff[key]), 0.01)
	for d in made:
		for line: String in d.respawn_log.slice(0, 3):
			print("     respawn %s: %s" % [d.id, line])
	numbers["race_sim_s"] = snappedf(steps * STEP, 0.1)
	numbers["race_respawns"] = respawns
	numbers["race_mistakes"] = mistakes
	numbers["race_worst_stall_s"] = snappedf(worst_stall, 0.01)
	numbers["race_contacts"] = overlaps
	numbers["race_pushed_over_top_ratio"] = snappedf(pushed_top, 0.001)
	numbers["race_contact_kinds"] = contact_kinds
	var hard := contact_speeds.filter(func(v: float) -> bool: return v >= 7.0).size()
	numbers["race_contacts_over_7ms"] = hard
	numbers["race_worst_contact"] = worst_contact_info
	_check(unfinished.is_empty(), "%d bots all finish %d laps" % [RACE_CARS, RACE_LAPS],
			"%.0f s simulated; unfinished: %s" % [steps * STEP, str(unfinished)])
	_check(worst_stall < 5.0, "no bot is stuck (without 3 m of progress) for 5 s or more",
			"worst %.2f s (%s), %d respawns, %d mistakes in the race" % [worst_stall, worst_id, respawns, mistakes])
	_check(speed_fault == "", "no bot exceeds its car's top speed in the race", speed_fault)
	_check(boost_starts >= 5 and boost_start_fault == "", "no car exceeds its speed allowance on the first step of a boost",
			"%d boost starts, %s" % [boost_starts, boost_start_fault])
	_check(respawns <= RACE_CARS, "bots rarely need the respawn rule (at most one each per 10 laps on average)",
			"%d respawns" % respawns)
	for d in made:
		field.remove_driver(d.id, true)
	await physics_frame
	completed.append("race")


# --- 3. Rail mode ------------------------------------------------------------------------

func _test_rails() -> void:
	# A stand in for the player: one more driven car, slow (Rookie pace), so the
	# faster field laps it and keeps coming in and out of its 120 m bubble.
	var stand_in = field.spawn_driver("player", "rookie", 0, world, {"seed": 3, "mistakes": false})
	field.remove_driver("player")
	var others: Array = []
	for i in 5:
		others.append(field.spawn_driver("rail%d" % i, "legend", i + 1, world, {"seed": 30 + i}))
	field.set_player(stand_in.car)
	# Owner's rule: a car on rails keeps the real model car.gd loaded, visible.
	var probe = others[0]
	var body_before: Node = probe.car.get_node_or_null("Body")
	probe.enter_rails()
	await physics_frame
	var body_on_rails: Node = probe.car.get_node_or_null("Body")
	var meshes := body_on_rails.find_children("*", "MeshInstance3D", true, false).size() if body_on_rails != null else 0
	var visible := body_on_rails != null and (body_on_rails as Node3D).is_visible_in_tree()
	probe.leave_rails()
	await physics_frame
	var body_after: Node = probe.car.get_node_or_null("Body")
	_check(body_before != null and body_on_rails == body_before and body_after == body_before and visible and meshes > 0,
			"a car on rails keeps its real model in the tree and visible (no swap, no hide)",
			"model node kept %s, visible %s, %d meshes" % [str(body_on_rails == body_before and body_before != null), str(visible), meshes])
	probe.sync_from_car()
	watch = others
	speed_fault = ""
	stand_in.racing = true
	await physics_frame
	field.set_racing(true)
	var entered := 0
	var left := 0
	var worst_jump := 0.0
	var worst_dv := 0.0
	var worst_vy := 0.0
	var watch_vy: Dictionary = {}
	var worst_vy_info := ""
	var was: Dictionary = {}
	var before: Dictionary = {}
	for d in others:
		was[d.id] = d.on_rails
	var steps := 0
	while steps < roundi(150.0 / STEP):
		var snap := {}
		for d in others:
			snap[d.id] = [d.car.global_position, float(d.car.get("speed"))]
		stand_in.step(STEP, [])
		await physics_frame
		steps += 1
		for d in others:
			if d.on_rails != was[d.id]:
				if d.on_rails:
					entered += 1
				else:
					left += 1
					var p: Vector3 = snap[d.id][0]
					worst_jump = maxf(worst_jump, p.distance_to(d.car.global_position) - float(snap[d.id][1]) * STEP)
					worst_dv = maxf(worst_dv, absf(float(d.car.get("speed")) - float(snap[d.id][1])))
					watch_vy[d.id] = 0.5
				was[d.id] = d.on_rails
			if watch_vy.get(d.id, 0.0) > 0.0:
				watch_vy[d.id] -= STEP
				if absf(d.car.linear_velocity.y) > worst_vy:
					worst_vy = absf(d.car.linear_velocity.y)
					worst_vy_info = "%s at s %.0f, %.2f s after leaving, %.1f m/s, airborne %.2f s, on ground %d" % [d.id, d.s,
							0.5 - float(watch_vy[d.id]), float(d.car.get("speed")), float(d.car.get("airborne_time")), int(d.car.get("wheels_on_ground"))]
	field.set_racing(false)
	stand_in.racing = false
	watch = []
	var worst_stall := 0.0
	for d in others:
		worst_stall = maxf(worst_stall, d.max_stall)
	numbers["rails_entered"] = entered
	numbers["rails_left"] = left
	numbers["rails_worst_jump_m"] = snappedf(worst_jump, 0.01)
	numbers["rails_worst_speed_change_ms"] = snappedf(worst_dv, 0.01)
	numbers["rails_worst_vertical_ms"] = snappedf(worst_vy, 0.01)
	_check(entered >= 3 and left >= 3, "far cars go on rails beyond %d m and come back within %d m" % [
			roundi(field.rail_beyond_m), roundi(field.physics_within_m)], "%d on, %d off in 150 s" % [entered, left])
	_check(worst_jump < 0.3 and worst_dv < 1.0 and worst_vy < 1.5, "leaving the rails keeps place, speed and ride height",
			"jump %.2f m, speed change %.2f m/s, vertical speed after %.2f m/s (%s)" % [worst_jump, worst_dv, worst_vy, worst_vy_info])
	_check(speed_fault == "" and worst_stall < 5.0, "cars on and off the rails stay under top speed and never stall",
			"%s worst stall %.2f s" % [speed_fault, worst_stall])
	field.set_player(null)
	for d in others:
		field.remove_driver(d.id, true)
	stand_in.car.queue_free()
	await physics_frame
	completed.append("rails")


## The step a boost begins, at top speed on a straight with a full Charge meter: the speed allowance already
## covers the boost (it is worked out after the controls are decided, not one step later).
func _test_boost_first_step() -> void:
	var d = field.spawn_driver("boost1", "pro", 0, world, {"seed": 3, "mistakes": false, "drift": false})
	await physics_frame
	field.cheap_mode = false
	var line = d.line
	var top: float = d.car.get("top_speed")
	# The start of the straightest 150 m of the lap.
	var at := 0.0
	var best_k := INF
	var s0 := 0.0
	while s0 < field.track.length:
		var k_max := 0.0
		for k in 16:
			k_max = maxf(k_max, line.kappa[line.index(s0 + k * 10.0)])
		if k_max < best_k:
			best_k = k_max
			at = s0
		s0 += 10.0
	var starts := 0
	var worst := ""
	for trial in 4:
		var s_at := at + trial * 20.0
		var tan: Vector3 = line.tangent[line.index(s_at)]
		var pos: Vector3 = field.track.point_off(s_at, line.offset_at(s_at))
		pos.y = field.track.surface_height(pos) + float(d.car.call("ride_height")) + 0.05
		d.car.call("place", Transform3D(Basis.looking_at(tan, Vector3.UP), pos))
		d.car.linear_velocity = tan * top
		d.car.set("charge", 3.0)
		d.sync_from_car()
		d.race_time = 10.0
		field.set_racing(true)
		var was := false
		for i in 90:
			await physics_frame
			var asked: bool = bool(d.car.get("boosting"))
			if asked and not was:
				starts += 1
				var v: float = d.car.get("speed")
				# The allowance is lifted in the very step the boost is asked for (not a step later), and covers the speed.
				if (v > d.speed_allowance() or d.speed_allowance() <= top * 1.001) and worst.is_empty():
					worst = "%.3f m/s against an allowance of %.3f (top %.1f)" % [v, d.speed_allowance(), top]
				break
			was = asked
		field.set_racing(false)
		await physics_frame
	numbers["boost_first_step_starts"] = starts
	_check(starts >= 2 and worst.is_empty(), "the speed allowance is lifted on the first step of a boost, before the car has stepped",
			"%d boost starts on a stretch of curvature %.4f; %s" % [starts, best_k, worst])
	field.cheap_mode = true
	field.remove_driver("boost1", true)
	await physics_frame
	completed.append("boost_first_step")


## Joining the rails and holding the grid on them.
func _test_rail_entry() -> void:
	# A car mid lap, entering the rails: the step it joins moves it one step of its own travel
	# and nothing more (no snap back to where the bookkeeping last had it).
	var d = field.spawn_driver("entry", "pro", 0, world, {"seed": 5, "mistakes": false})
	watch = []
	await physics_frame
	# The field's own rail switching is off here (it takes cars off the rails again while no player is set):
	# the car is put on the rails by hand, from a step where its bookkeeping lags the car by one step.
	field.cheap_mode = false
	field.set_racing(true)
	var worst_extra := 0.0
	var worst_enter_move := 0.0
	for trial in 6:
		for i in 150 + trial * 37:
			await physics_frame
		var before: Vector3 = d.car.global_position
		var speed_before: float = d.car.get("speed")
		d.enter_rails()
		worst_enter_move = maxf(worst_enter_move, before.distance_to(d.car.global_position))
		await physics_frame
		var moved: float = before.distance_to(d.car.global_position)
		worst_extra = maxf(worst_extra, absf(moved - speed_before * STEP))
		d.leave_rails()
		await physics_frame
	numbers["rail_entry_worst_extra_m"] = snappedf(worst_extra, 0.001)
	_check(worst_enter_move < 0.05 and worst_extra < 0.05, "entering the rails moves the car less than 0.05 m beyond one step of its travel",
			"entering moved %.3f m, the first rail step %.3f m more than its speed gives" % [worst_enter_move, worst_extra])
	field.set_racing(false)
	field.remove_driver("entry", true)
	await physics_frame
	# The start hold: a car on the grid on rails does not move sideways (or at all) before the start.
	var grid: Array = []
	for i in 4:
		grid.append(field.spawn_driver("grid%d" % i, "pro", i, world, {"seed": 40 + i}))
	await physics_frame
	for g in grid:
		g.sync_from_car()
		g.enter_rails()
	# Two frames for the freeze to take hold, then the position is the one to keep.
	await physics_frame
	await physics_frame
	var start_pos: Array = []
	var start_lat: Array = []
	for g in grid:
		start_pos.append(g.car.global_position)
		start_lat.append(field.track.lateral_at(g.car.global_position, field.track.nearest_s(g.car.global_position, g.s)))
	var worst_creep := 0.0
	var worst_lat := 0.0
	for i in 120:
		await physics_frame
		for k in grid.size():
			var q: Vector3 = grid[k].car.global_position
			worst_creep = maxf(worst_creep, (start_pos[k] as Vector3).distance_to(q))
			worst_lat = maxf(worst_lat, absf(field.track.lateral_at(q, field.track.nearest_s(q, grid[k].s)) - float(start_lat[k])))
	numbers["grid_rail_creep_m"] = snappedf(worst_creep, 0.001)
	numbers["grid_rail_sideways_m"] = snappedf(worst_lat, 0.001)
	_check(worst_creep < 0.01 and worst_lat < 0.01, "a car on rails on the grid does not move sideways (or at all) before the start",
			"moved %.3f m, sideways %.3f m in 2 s" % [worst_creep, worst_lat])
	for g in grid:
		field.remove_driver(g.id, true)
	field.cheap_mode = true
	await physics_frame
	completed.append("rail_entry")


# --- 4. Catch up ---------------------------------------------------------------------------

func _check_catch_up() -> void:
	var ok := true
	var detail := []
	var expect := {"rookie": [0.06, -0.06], "pro": [0.03, -0.03]}
	for diff: String in expect:
		var far_behind := field.catch_up_for(diff, -30.0)
		var far_ahead := field.catch_up_for(diff, 30.0)
		ok = ok and is_equal_approx(far_behind, expect[diff][0]) and is_equal_approx(far_ahead, expect[diff][1])
		detail.append("%s %+.3f/%+.3f" % [diff, far_behind, far_ahead])
	var l_behind := field.catch_up_for("legend", -30.0)
	var l_7 := field.catch_up_for("legend", 7.9)
	var l_far := field.catch_up_for("legend", 30.0)
	ok = ok and l_behind == 0.0 and l_7 == 0.0 and is_equal_approx(l_far, -0.03)
	detail.append("legend behind %+.3f, 7.9 s ahead %+.3f, 30 s ahead %+.3f" % [l_behind, l_7, l_far])
	_check(ok, "catch up is ±6% Rookie, ±3% Pro, Legend only slows drivers over 8 s ahead by up to 3%", ", ".join(detail))
	# The fastest plan any driver can make (Legend, Rival, most catch up) stays under top speed.
	var worst := ""
	for diff: String in ["rookie", "pro", "legend"]:
		var d = field.spawn_driver("plan_" + diff, diff, 0, world, {"rival": true})
		d.catch_up = 0.06
		var top: float = d.car.get("top_speed")
		if d.highest_target_speed() > top + 0.001:
			worst = "%s plans %.2f m/s over top %.1f" % [diff, d.highest_target_speed(), top]
		field.remove_driver(d.id, true)
	_check(worst == "", "no driver ever plans above its car's top speed", worst)
	completed.append("catch_up")


var _takedowns: Array = []


func _on_takedown(attacker: String, victim: String, cause: String) -> void:
	_takedowns.append([attacker, victim, cause])


## An Unleashed car touching another takes it down, unless a skill makes either car
## untouchable (a stub "Skills" runner stands in for skill_runner.gd).
func _check_takedown_untouchable() -> void:
	var stub := GDScript.new()
	stub.source_code = "extends Node\nvar untouch := false\nfunc untouchable() -> bool:\n\treturn untouch\n"
	stub.reload()
	var results := {}
	Events.bus().takedown.connect(_on_takedown)
	for case: String in ["neither", "victim_untouchable", "attacker_untouchable"]:
		var a := Node3D.new()
		var b := Node3D.new()
		a.name = "td_a"
		b.name = "td_b"
		world.add_child(a)
		world.add_child(b)
		a.add_to_group(Traffic.OTHER_CARS)
		b.add_to_group(Traffic.OTHER_CARS)
		b.global_position = Vector3(0.0, 0.0, 1.0)
		for n: Node3D in [a, b]:
			var runner := Node.new()
			runner.name = "Skills"
			runner.set_script(stub)
			n.add_child(runner)
		(b.get_node("Skills") as Node).set("untouch", case == "victim_untouchable")
		(a.get_node("Skills") as Node).set("untouch", case == "attacker_untouchable")
		var charge: RefCounted = ChargeScript.new("td_a")
		charge.unleashed = true
		var traffic := Traffic.new()
		_takedowns.clear()
		traffic.update(STEP, a, charge, [b])
		results[case] = _takedowns.size()
		# Once the skill ends the same touch takes the car down (the victim was not marked).
		if case != "neither":
			(a.get_node("Skills") as Node).set("untouch", false)
			(b.get_node("Skills") as Node).set("untouch", false)
			traffic.update(STEP, a, charge, [b])
			results[case + "_after"] = _takedowns.size()
		a.free()
		b.free()
	Events.bus().takedown.disconnect(_on_takedown)
	_check(results["neither"] == 1 and results["victim_untouchable"] == 0 and results["attacker_untouchable"] == 0
			and results["victim_untouchable_after"] == 1 and results["attacker_untouchable_after"] == 1,
			"no takedown is counted while either car's skills make it untouchable, and one is once they end", str(results))


func _finish(reason: String) -> void:
	if _done:
		return
	_done = true
	print("NUMBERS %s" % JSON.stringify(numbers))
	Events.reset()
	if reason.is_empty():
		print("AI PASS %d checks" % checks)
		quit(0)
	else:
		print("AI FAIL %s" % reason)
		quit(1)
