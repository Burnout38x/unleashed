extends SceneTree
## Headless test of real races with computer opponents (race/race.gd with its
## default field: ai/field.gd drivers in roster cars chosen by the event rules,
## skills on). A scripted player (a computer driver on p1's car, mistakes off,
## no catch up, no aggression) laps at PLAYER_PACE of a clean lap, measured
## first in a solo race. Then seeded races on the grey track and Saltline at
## each difficulty, a phone field race run twice (mixed physics and rails,
## and the same seed must give the same result), and two races at the Odyssey
## cap where most opponents carry skills. Checks:
##   the player's place moves with difficulty (top three at Rookie, mid field at Pro (the mean place of
##   three seeded races is 3rd or 4th), 5th or 6th at Legend), the player starting fourth of six; no car moves before
##   the green light; no car goes 5 s without 3 m of progress; every car finishes; no car passes its top
##   speed off boost (a car to car shove's next second, a run down a slope and an active Slingshot are set apart,
##   as in ai_test.gd); a car leaving the rails keeps its place (within RAIL_JUMP of one step of its own travel) and
##   speed; a car joining them within sight of the player never jumps more than one step of travel (ai/driver.gd
##   takes the car's real position and blends it onto the line: reported as rail_on_jump); a phone field over
##   2 laps switches fewer than MAX_SWITCHES times between physics and rails and keeps the opponent nearest the
##   player on physics; opponents use skills, never while locked, never faster than the cooldown allows; the
##   same seed gives the same result.
## Reported (NUMBERS): the race table (player pace against place per
## difficulty), touches per lap, wrecks and respawns per race, skill uses.
## Final line: RACEAI PASS <n> checks  or  RACEAI FAIL <reason>.
## Run: godot --headless --path <project> --script res://games/unleashed/tests/race_ai_test.gd
##   extra args after `--`: table (the table races only), skills, phone, switching (the 2 lap phone count only), lowtide;
##   capture (needs a window, no --headless): a Saltline race start with the
##   full field and a frame mid race with opponents near and far, saved to
##   build-raced/ in the project folder (start.png, mid_race.png).
## Every time below is simulated seconds counted in physics steps of 1/60 s.

const Race := preload("res://games/unleashed/race/race.gd")
const Manager := preload("res://games/unleashed/race/race_manager.gd")
const RaceCar := preload("res://games/unleashed/race/race_car.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const Profile := preload("res://games/unleashed/progress/profile.gd")
const Traffic := preload("res://games/unleashed/charge/traffic.gd")
const STEP := 1.0 / 60.0
const SPEED_UP := 16
const WATCHDOG_MS := 1500000
## The scripted player's pace knob (1.0 = the clean reference lap).
const PLAYER_PACE := 0.95
const PLAYER_BOOST_FROM := 0.35
## Where the scripted player starts (grid slot 0 = pole): fourth of six. A 95% player starting last cannot reach
## mid field at Pro while Pro stays inside its pace band (97 to 100% of a clean lap): see the report.
const PLAYER_SLOT := 3
const LAPS := 3
const GRID := 6
const SEED := 11
## The seeds of the Pro table races (mid field is the mean place over these).
const PRO_SEEDS := [11, 12, 13]
## The table's event: a Rare cap, so the field is Rare cars and Common cars (DESIGN.md section 5).
const PLAYER_CAR := "arc"
const CAP := "rare"
const SPEED_TOLERANCE := 1.01
## A car on rails may move this much more than its own speed in the step it switches (m), and change speed this much (m/s).
const RAIL_JUMP := 0.3
const RAIL_DV := 1.0
const STUCK_S := 5.0
## Horizontal drift allowed on the grid before the green light (m).
const GRID_CREEP := 0.3
## A switch onto the rails within this of the player's car can be seen (m);
## beyond it the car is a few pixels tall and the step is only reported.
const NEAR_EYE_M := 120.0
## The phone field's switching target: fewer switches than this over 2 laps, and the opponent nearest
## the player (within NEAR_BUDGET_M) on physics for all but NEAR_RAIL_SHARE of the time it is that near
## (the budget holds only two opponents, so a third car nearly as close can wait on rails).
const PHONE_LAPS := 2
const MAX_SWITCHES := 25
const NEAR_BUDGET_M := 100.0
const NEAR_RAIL_SHARE := 0.15
const MISPLACED_SHARE := 0.05
## ai/field.gd's SWAP_MARGIN_M: a car on rails takes the place of one on physics only when nearer by this much.
const SWAP_MARGIN_M := 5.0
const SWAP_SLACK_M := 20.0

var checks := 0
var failed := ""
var numbers := {}
var _done := false
## The scripted player's pace knob per track (calibrated to PLAYER_PACE of the clean lap).
var knobs := {}

# Per race sampling state.
var race: Node
var holder: SubViewport
var m: Node
var field: Node
var _prev := {}
var _grid_pos := {}
var _creep := 0.0
var _creep_info := ""
var _progress_at := {}
var _worst_stall := 0.0
var _stall_info := ""
var _speed_fault := ""
var _pushed := 0.0
var _last_touch := {}
var _rail_on := 0
var _rail_off := 0
## Worst |distance moved - speed × step| and speed change in the step a car
## leaves the rails (back to physics) and in the step it joins them.
var _rail_jump := 0.0
var _rail_dv := 0.0
var _rail_info := ""
var _rail_on_jump := 0.0
var _rail_on_dv := 0.0
var _rail_on_info := ""
var _rail_on_far := 0.0
var _touches := {}
var _walls := 0
var _skill_uses: Array = []
var _skill_locked := 0
var _sampling := false
var _clock := 0.0
var only_diff := ""
var only_track := ""
var table_seed := SEED
## The player's grid slot in the table races (argument 6 overrides it for a sweep; -1 = the race's own default, last).
var player_slot := PLAYER_SLOT
## Phone budget sampling: steps the opponent nearest the player was within NEAR_BUDGET_M, and on rails then.
var _near_steps := 0
var _near_on_rails := 0
var _rank_clashes := 0
var _over_steps := 0
var _near_misplaced := 0
var _physics_max := 0
var _budget_seen := 0
var _probe_near := false


func _initialize() -> void:
	var speed := 1 if OS.get_cmdline_user_args().has("capture") else SPEED_UP
	Engine.physics_ticks_per_second = 60 * speed
	Engine.time_scale = speed
	Engine.max_physics_steps_per_frame = 64
	Profile.use_memory_only(true)
	var bus := Events.bus()
	bus.contact.connect(_on_contact)
	bus.skill_used.connect(_on_skill_used)
	_run.call_deferred()


func _process(_delta: float) -> bool:
	if Time.get_ticks_msec() > WATCHDOG_MS and not _done:
		_check(false, "watchdog: no result after %d s" % (WATCHDOG_MS / 1000))
		_finish()
	return false


func _check(ok: bool, sentence: String, detail: String = "") -> bool:
	if not failed.is_empty():
		return false
	checks += 1
	print("%s %s%s" % ["ok  " if ok else "FAIL", sentence, (" (" + detail + ")") if not detail.is_empty() else ""])
	if not ok:
		failed = sentence + ((": " + detail) if not detail.is_empty() else "")
	return ok


func _finish() -> void:
	if _done:
		return
	_done = true
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60
	print("NUMBERS " + JSON.stringify(numbers))
	if failed.is_empty():
		print("RACEAI PASS %d checks" % checks)
		quit(0)
	else:
		print("RACEAI FAIL %s" % failed)
		quit(1)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var only := str(args[0]) if not args.is_empty() else ""
	## `table pro grey 12` (difficulty, track, seed) runs the table for one difficulty and one track only (a tuning sweep); the full run does all.
	only_diff = str(args[1]) if args.size() > 1 else ""
	only_track = str(args[2]) if args.size() > 2 else ""
	table_seed = int(args[3]) if args.size() > 3 else SEED
	## A fifth argument `fast` skips the solo calibration and uses the knobs and clean laps it found (a sweep only).
	var fast := args.size() > 4 and str(args[4]) == "fast"
	player_slot = int(args[5]) if args.size() > 5 else PLAYER_SLOT
	var refs := {}
	if only == "capture":
		await _capture()
		_finish()
		return
	if only.is_empty() or only == "table":
		for track: String in ["grey", "saltline"]:
			if not only_track.is_empty() and track != only_track:
				continue
			if fast:
				refs[track] = {"grey": 35.73, "saltline": 58.5}[track]
				knobs[track] = {"grey": 0.9382, "saltline": 0.9295}[track]
			else:
				refs[track] = await _reference(track)
		await _table(refs)
	if failed.is_empty() and (only.is_empty() or only == "phone"):
		await _phone_twice()
	if failed.is_empty() and (only.is_empty() or only == "phone" or only == "switching"):
		await _phone_switching()
	if failed.is_empty() and (only.is_empty() or only == "lowtide"):
		await _lowtide()
	if failed.is_empty() and (only.is_empty() or only == "skills"):
		await _skills()
	_finish()


# --- One race ---------------------------------------------------------------------------

## Builds a race, puts the scripted player on p1, runs it to the results and
## returns what it measured.
func _race(config: Dictionary, player_pace: float) -> Dictionary:
	_reset_sampling()
	# Built between frames, never inside a physics step (a node added during a
	# step can join that step), so every race starts the same way.
	await process_frame
	# Each race in a world of its own, as a race in a new game process: Godot's
	# physics keeps broadphase state from bodies already freed, so a second race
	# in the same world can differ in the last digits once cars touch.
	holder = SubViewport.new()
	holder.own_world_3d = true
	holder.size = Vector2i(320, 180)
	root.add_child(holder)
	race = Race.start(config)
	holder.add_child(race)
	await physics_frame
	m = race.get("manager")
	field = race.get("ai_field")
	var out := {"ok": false}
	if m == null or field == null or m.get("state") == Manager.REFUSED:
		out["error"] = "no race (state %s)" % (str(m.get("state")) if m != null else "none")
		await _end()
		return out
	m.call("take_over", "p1")
	var me: Object = field.call("get_driver", "p1")
	# The scripted player: one fixed pace in every race, no catch up (Legend's
	# rule only slows a car more than 8 s ahead of itself: never), no aggression.
	me.set("pace_base", player_pace)
	var tuning: Dictionary = field.get("tuning")
	var row: Dictionary = (tuning.get("difficulties", {}) as Dictionary).get("pro", {}).duplicate()
	row["aggression"] = "none"
	# Its own fixed boost habit, so a tuning change to Pro's boosting never moves the yardstick.
	row["boost_from"] = PLAYER_BOOST_FROM
	me.set("tune", row)
	me.set("difficulty", "legend")
	me.set("mistakes_on", false)
	for rc: RaceCar in m.get("cars"):
		_grid_pos[rc.id] = rc.position()
	_sampling = true
	var started := false
	var counting := false
	var steps := 0
	var limit := roundi((60.0 + 120.0 * int(config.get("laps", LAPS)) * (2.2 if str(config.get("track")) == "saltline" else 1.4)) / STEP)
	while m.get("state") != Manager.RESULTS and steps < limit:
		await physics_frame
		steps += 1
		if not counting and m.get("state") == Manager.COUNTDOWN:
			# Settled on the grid: from here to the green light nothing may move.
			counting = true
			for rc: RaceCar in m.get("cars"):
				_grid_pos[rc.id] = rc.position()
		if not started and bool(m.call("is_running")):
			started = true
	_sampling = false
	var cars: Array = m.get("cars")
	var places := []
	var finished_all := true
	var wrecks := 0
	var respawns := 0
	var models := {}
	var laps_by_car := {}
	for rc: RaceCar in m.call("ranked"):
		places.append([rc.id, rc.car_model, rc.finished, snappedf(rc.finish_time, 0.0001)])
		var lt := []
		for x: float in rc.lap_times:
			lt.append(snappedf(x, 0.1))
		laps_by_car[rc.id] = lt
	for rc: RaceCar in cars:
		if not rc.finished:
			finished_all = false
		wrecks += rc.wrecks
		models[rc.car_model] = int(models.get(rc.car_model, 0)) + 1
		var d: Object = field.call("get_driver", rc.id)
		if d != null:
			respawns += int(d.get("respawns"))
	var cut_trips := 0
	var cut_respawns := 0
	for rc: RaceCar in cars:
		var dd: Object = field.call("get_driver", rc.id)
		if dd != null and rc.id != "p1":
			for k: String in (dd.get("cuts_taken") as Dictionary):
				cut_trips += int((dd.get("cuts_taken") as Dictionary)[k])
			for line: String in (dd.get("respawn_log") as Array):
				if " in works_tunnel" in line or " in boating_pond" in line:
					cut_respawns += 1
	var p1: RaceCar = m.call("get_car", "p1")
	var best := -1.0
	for t: float in p1.lap_times:
		best = t if best < 0.0 or t < best else best
	var pairs := 0
	for k: String in _touches:
		pairs += int(_touches[k])
	out = {"ok": m.get("state") == Manager.RESULTS, "place": p1.rank, "player_laps": Array(p1.lap_times),
			"player_best": best, "places": places, "finished_all": finished_all, "wrecks": wrecks, "respawns": respawns,
			"touches": pairs, "touches_per_lap": snappedf(float(pairs) / maxf(float(m.get("laps")), 1.0), 0.01),
			"wall_hits": _walls, "creep": _creep, "creep_info": _creep_info, "stall": _worst_stall, "stall_info": _stall_info,
			"speed_fault": _speed_fault, "pushed_over_top": snappedf(_pushed, 0.001),
			"rails_on": _rail_on, "rails_off": _rail_off, "rail_jump": snappedf(_rail_jump, 0.001),
			"rail_dv": snappedf(_rail_dv, 0.001), "rail_info": _rail_info, "rail_on_jump": snappedf(_rail_on_jump, 0.001),
			"rail_on_dv": snappedf(_rail_on_dv, 0.001), "rail_on_info": _rail_on_info, "rail_on_far_jump": snappedf(_rail_on_far, 0.001), "models": models,
			"skill_uses": _skill_uses.duplicate(), "skill_locked": _skill_locked,
			"laps_by_car": laps_by_car, "presses": (m.get("skill_presses") as Dictionary).duplicate(), "clock": snappedf(float(m.get("clock")), 0.01),
			"untouchable_ignored": int(m.get("untouchable_ignored")), "cut_trips": cut_trips, "cut_respawns": cut_respawns,
			"rank_clashes": _rank_clashes}
	await _end()
	return out


func _end() -> void:
	if holder != null and is_instance_valid(holder):
		holder.queue_free()
	holder = null
	race = null
	m = null
	field = null
	await physics_frame
	await physics_frame


func _reset_sampling() -> void:
	_prev = {}
	_grid_pos = {}
	_creep = 0.0
	_creep_info = ""
	_progress_at = {}
	_worst_stall = 0.0
	_stall_info = ""
	_speed_fault = ""
	_pushed = 0.0
	_last_touch = {}
	_rail_on = 0
	_rail_off = 0
	_rail_jump = 0.0
	_rail_dv = 0.0
	_rail_info = ""
	_rail_on_jump = 0.0
	_rail_on_dv = 0.0
	_rail_on_info = ""
	_rail_on_far = 0.0
	_touches = {}
	_walls = 0
	_skill_uses = []
	_skill_locked = 0
	_clock = 0.0
	_near_steps = 0
	_near_on_rails = 0
	_near_misplaced = 0
	_physics_max = 0
	_rank_clashes = 0
	_over_steps = 0


func _physics_process(_delta: float) -> bool:
	if not _sampling or m == null or not is_instance_valid(m):
		return false
	_clock += STEP
	var state: String = m.get("state")
	var running := bool(m.call("is_running"))
	if running:
		# Places stay a clean 1..n whatever shortcut a car is in: no two cars share one.
		var seen := {}
		for rc3: RaceCar in m.get("cars"):
			if rc3.finished or rc3.eliminated:
				continue
			if seen.has(rc3.rank):
				_rank_clashes += 1
			seen[rc3.rank] = true
	if _probe_near and running and field != null:
		var me_car: RaceCar = m.call("get_car", "p1")
		var best := INF
		var best_rails := false
		var far_physics := -1.0
		_budget_seen = int(field.get("max_full_physics"))
		var physics_count := 0
		for rc2: RaceCar in m.get("cars"):
			if rc2.finished or not is_instance_valid(rc2.node):
				continue
			var d2: Object = field.call("get_driver", rc2.id)
			var on_rails2 := d2 != null and bool(d2.get("on_rails"))
			physics_count += 0 if on_rails2 else 1
			if rc2.id == "p1":
				continue
			var dd := (rc2.node as Node3D).global_position.distance_to((me_car.node as Node3D).global_position)
			if dd < best:
				best = dd
				best_rails = on_rails2
			if not on_rails2:
				far_physics = maxf(far_physics, dd)
		# (A wreck's put back by the race rules takes a car off the rails for a moment: counted, and allowed a few steps.)
		if _clock > 10.0 and _budget_seen > 0 and physics_count > _budget_seen:
			_over_steps += 1
		_physics_max = maxi(_physics_max, physics_count) if _clock > 10.0 else _physics_max
		if best < NEAR_BUDGET_M:
			_near_steps += 1
			_near_on_rails += 1 if best_rails else 0
			# On rails with a car on physics farther by more than the swap margin (and slack): a swap that should have happened.
			_near_misplaced += 1 if best_rails and far_physics > best + SWAP_MARGIN_M + SWAP_SLACK_M else 0
	for rc: RaceCar in m.get("cars"):
		var node: Node3D = rc.node
		if not is_instance_valid(node):
			continue
		var pos := node.global_position
		# Before the green light: nobody moves.
		if state == Manager.COUNTDOWN or state == Manager.GRID:
			var g: Vector3 = _grid_pos.get(rc.id, pos)
			var creep := Vector2(pos.x - g.x, pos.z - g.z).length()
			if state == Manager.COUNTDOWN and creep > _creep:
				_creep = creep
				_creep_info = "%s %.2f m in %s" % [rc.id, creep, state]
		if not running or rc.finished or rc.eliminated:
			_progress_at.erase(rc.id)
			_prev[rc.id] = null
			continue
		# Stuck: 3 m of race distance at least every STUCK_S (the race's own put back counts as moving on).
		var rec: Array = _progress_at.get(rc.id, [rc.d, _clock])
		if rc.d > float(rec[0]) + 3.0 or rc.respawn_hold > 0.0:
			rec = [rc.d, _clock]
		_progress_at[rc.id] = rec
		var stall := _clock - float(rec[1])
		if stall > _worst_stall:
			_worst_stall = stall
			_stall_info = "%s at d %.0f" % [rc.id, rc.d]
		var d: Object = field.call("get_driver", rc.id) if field != null else null
		var speed := float(node.get("speed"))
		var on_rails := d != null and bool(d.get("on_rails"))
		# Over top speed off boost (and off what the car itself gives every driver).
		if d != null and rc.is_physics_car():
			var body := node as RigidBody3D
			var touched: bool = not on_rails and body.get_colliding_bodies().any(func(b: Node) -> bool: return b is RigidBody3D)
			if touched:
				_last_touch[rc.id] = _clock
			var limit := float(d.call("speed_allowance")) * SPEED_TOLERANCE
			# Boosting now (the driver's own record catches up a step later): boost's top speed is allowed.
			if bool(node.call("is_boosting")) or bool(node.get("unleashed")):
				limit = maxf(limit, float(node.get("top_speed")) * maxf(float(node.get("boost_top_factor")),
						float(node.get("unleash_top_factor"))) * SPEED_TOLERANCE)
			var runner := rc.skill_runner()
			if runner != null and str(runner.call("triggered_id")) == "slingshot" and float(runner.call("active_left")) > 0.0:
				limit *= 1.08
				limit += 12.0 / 3.6
			if speed > limit:
				# A shove from another car, or gravity down a slope, is physics, not the driver.
				if _clock - float(_last_touch.get(rc.id, -99.0)) < 1.0 or body.linear_velocity.y < -0.05:
					_pushed = maxf(_pushed, speed / float(node.get("top_speed")))
				elif _speed_fault.is_empty():
					_speed_fault = "%s (%s) %.2f m/s, limit %.2f, top %.1f, rails %s, airborne %.2f s, vertical %.2f m/s, boosting %s" % [
							rc.id, rc.car_model, speed, limit, float(node.get("top_speed")), str(on_rails),
							float(node.get("airborne_time")), body.linear_velocity.y, str(node.call("is_boosting"))]
		# Rails: the step a car switches, its place and speed carry on.
		var was: Variant = _prev.get(rc.id)
		if was != null and d != null:
			var w: Array = was
			# (The step a wreck's put back lands is a put back, not a switch: the race moved the car.)
			if bool(w[2]) != on_rails and rc.respawn_hold <= 0.0 and not bool(w[3]):
				if on_rails:
					_rail_on += 1
				else:
					_rail_off += 1
				var jump := absf((w[0] as Vector3).distance_to(pos) - float(w[1]) * STEP)
				var dv := absf(speed - float(w[1]))
				var info := "%s at %.1f m/s moved %.2f m (one step of its speed is %.2f m), speed to %.2f m/s" % [rc.id,
						float(w[1]), (w[0] as Vector3).distance_to(pos), float(w[1]) * STEP, speed]
				var p1: RaceCar = m.call("get_car", "p1")
				var seen := p1 != null and (p1.node as Node3D).global_position.distance_to(pos) <= NEAR_EYE_M
				if on_rails and not seen:
					_rail_on_far = maxf(_rail_on_far, jump)
				elif on_rails:
					if jump > _rail_on_jump or dv > _rail_on_dv:
						_rail_on_info = info
					_rail_on_jump = maxf(_rail_on_jump, jump)
					_rail_on_dv = maxf(_rail_on_dv, dv)
				else:
					if jump > _rail_jump or dv > _rail_dv:
						_rail_info = info
					_rail_jump = maxf(_rail_jump, jump)
					_rail_dv = maxf(_rail_dv, dv)
		_prev[rc.id] = [pos, speed, on_rails, rc.respawn_hold > 0.0] if d != null else null
	return false


func _on_contact(a: String, b: String, _strength: float, _point: Vector3) -> void:
	if not _sampling or m == null or not bool(m.call("is_running")):
		return
	if b == "wall":
		_walls += 1
		return
	# One touch per pair of cars per half second, whichever car reports it.
	var pair := [a, b]
	pair.sort()
	var key := "%s|%s|%d" % [pair[0], pair[1], floori(_clock / 0.5)]
	if not _touches.has(key):
		_touches[key] = 1


func _on_skill_used(car_id: String, skill: String) -> void:
	if not _sampling or m == null:
		return
	var rc: RaceCar = m.call("get_car", car_id)
	var locked := rc != null and rc.node.has_method("skills_locked") and bool(rc.node.call("skills_locked"))
	if locked:
		_skill_locked += 1
	_skill_uses.append([car_id, skill, snappedf(float(m.get("clock")), 0.01), rc.controller if rc != null else "?"])


# --- Phases -----------------------------------------------------------------------------

## A clean lap of the player's car at pace 1.0, alone (its second, flying lap).
func _reference(track: String) -> float:
	var r := await _race({"mode": "circuit", "laps": 2, "grid": 1, "track": track, "seed": SEED, "player_car": PLAYER_CAR,
			"level_cap": CAP}, 1.0)
	var laps: Array = r.get("player_laps", [])
	var ref := float(laps[1]) if laps.size() >= 2 else -1.0
	numbers["clean_lap_%s_s" % track] = snappedf(ref, 0.01)
	_check(r["ok"] and ref > 20.0, "[%s] the player's car laps cleanly alone at pace 1.0" % track, "%.2f s" % ref)
	# The pace knob scales corner speed (grip by its square), so the knob that
	# gives PLAYER_PACE of the lap time differs per track: found by a few solo laps.
	var knob := PLAYER_PACE
	var pct := 0.0
	var mine := -1.0
	# A secant step on the pace share (lap time answers the knob a little unevenly, so the answer is
	# bracketed and bisected when a step overshoots).
	var lo := 0.8
	var hi := 1.1
	var tried := knob
	for attempt in 8:
		tried = knob
		var r2 := await _race({"mode": "circuit", "laps": 2, "grid": 1, "track": track, "seed": SEED, "player_car": PLAYER_CAR,
				"level_cap": CAP}, knob)
		var laps2: Array = r2.get("player_laps", [])
		mine = float(laps2[1]) if laps2.size() >= 2 else -1.0
		pct = ref / maxf(mine, 0.001)
		print("     calibration %s: knob %.4f gives lap %.2f s, %.1f%%" % [track, knob, mine, pct * 100.0])
		if absf(pct - PLAYER_PACE) < 0.005:
			break
		# A lap with a wreck in it (3 s or more slower than the aim) says nothing about the knob: try again a little off.
		if pct < PLAYER_PACE - 0.03:
			knob = knob * 1.002
			continue
		# Too quick (pct above the aim) means the knob is too high.
		if pct > PLAYER_PACE:
			hi = minf(hi, knob)
		else:
			lo = maxf(lo, knob)
		var next := knob * sqrt(PLAYER_PACE / maxf(pct, 0.5))
		knob = next if (next > lo and next < hi) else (lo + hi) * 0.5
	knob = tried
	knobs[track] = knob
	numbers["scripted_player_%s" % track] = {"knob": snappedf(knob, 0.0001), "pct": snappedf(pct * 100.0, 0.1)}
	_check(absf(pct - PLAYER_PACE) < 0.01, "[%s] alone, the scripted player laps at %.0f%% of the clean lap" % [track, PLAYER_PACE * 100.0],
			"%.2f s, %.1f%%, pace knob %.3f" % [mine, pct * 100.0, knob])
	return ref


func _common_checks(tag: String, r: Dictionary) -> void:
	_check(r["ok"], "%s the race reaches its results" % tag, str(r.get("error", "")))
	_check(float(r["creep"]) < GRID_CREEP, "%s no car moves before the green light" % tag, str(r["creep_info"]))
	_check(float(r["stall"]) < STUCK_S, "%s no car goes %.0f s without 3 m of progress" % [tag, STUCK_S],
			"worst %.2f s, %s" % [r["stall"], r["stall_info"]])
	_check(bool(r["finished_all"]), "%s every car finishes" % tag, str(r["places"]))
	_check(str(r["speed_fault"]).is_empty(), "%s no car passes its top speed off boost" % tag, str(r["speed_fault"]))
	_check(float(r["rail_jump"]) < RAIL_JUMP and float(r["rail_dv"]) < RAIL_DV,
			"%s cars coming off the rails keep their place and speed" % tag,
			"%d off, worst %s" % [r["rails_off"], r["rail_info"]])
	# Joining the rails: the same limit as leaving them (the car is taken from where it really is and
	# blends onto the line, so there is no hitch left to allow for) and no speed step.
	_check(float(r["rail_on_jump"]) < RAIL_JUMP and float(r["rail_on_dv"]) < RAIL_DV,
			"%s cars joining the rails within %.0f m of the player never jump" % [tag, NEAR_EYE_M],
			"%d on, worst near %.3f m and %.2f m/s %s; worst beyond %.2f m" % [r["rails_on"], r["rail_on_jump"], r["rail_on_dv"], r["rail_on_info"], r["rail_on_far_jump"]])
	_check(int(r["skill_locked"]) == 0, "%s no skill is used while locked" % tag)


func _table(refs: Dictionary) -> void:
	var table := {}
	for track: String in ["grey", "saltline"]:
		if not only_track.is_empty() and track != only_track:
			continue
		var row := {}
		for diff: String in ["rookie", "pro", "legend"]:
			if not only_diff.is_empty() and diff != only_diff:
				continue
			# Rookie and Legend: one race. Pro: PRO_SEEDS races, because a six car race finishes within a few
			# seconds and one seed can swing the player by two places; mid field is judged on the mean place.
			var seeds: Array = PRO_SEEDS if diff == "pro" and only_diff.is_empty() else [table_seed]
			var places: Array = []
			for sd: int in seeds:
				var cfg := {"mode": "circuit", "laps": LAPS, "grid": GRID, "track": track, "difficulty": diff,
						"seed": sd, "player_car": PLAYER_CAR, "level_cap": CAP, "player_slot": player_slot}
				var r := await _race(cfg, float(knobs.get(track, PLAYER_PACE)))
				var tag := "[%s %s%s]" % [track, diff, (" seed %d" % sd) if seeds.size() > 1 else ""]
				var pace := float(refs.get(track, -1.0)) / maxf(float(r.get("player_best", -1.0)), 0.001)
				print("     %s place %d of %d, player best lap %.2f s (%.1f%% of the clean lap), %d touches (%.2f a lap), %d wall hits, %d wrecks, %d respawns, rails %d on %d off, models %s" % [
						tag, int(r.get("place", 0)), GRID, float(r.get("player_best", -1.0)), pace * 100.0, int(r.get("touches", 0)),
						float(r.get("touches_per_lap", 0.0)), int(r.get("wall_hits", 0)), int(r.get("wrecks", 0)),
						int(r.get("respawns", 0)), int(r.get("rails_on", 0)), int(r.get("rails_off", 0)), str(r.get("models", {}))])
				print("       order %s" % str(r.get("places", [])))
				print("       laps %s" % str(r.get("laps_by_car", {})))
				places.append(int(r.get("place", 0)))
				if not row.has(diff):
					row[diff] = {"place": r.get("place", 0), "player_pct_of_clean": snappedf(pace * 100.0, 0.1),
							"touches": r.get("touches", 0), "touches_per_lap": r.get("touches_per_lap", 0.0),
							"wall_hits": r.get("wall_hits", 0), "wrecks": r.get("wrecks", 0), "respawns": r.get("respawns", 0),
							"rails_on": r.get("rails_on", 0), "rails_off": r.get("rails_off", 0), "order": r.get("places", []),
							"onto_rails_far_worst_m": r.get("rail_on_far_jump", 0.0), "onto_rails_near_worst_m": r.get("rail_on_jump", 0.0),
							"pushed_over_top": r.get("pushed_over_top", 0.0)}
				if not r["ok"] and r.has("error"):
					_check(false, "%s the race runs" % tag, str(r["error"]))
					return
				_common_checks(tag, r)
			var total := 0
			for pl: int in places:
				total += pl
			row[diff]["places"] = places
			row[diff]["mean_place"] = snappedf(float(total) / maxf(float(places.size()), 1.0), 0.01)
		table[track] = row
		if not only_diff.is_empty():
			continue
		var rk := float(row["rookie"]["mean_place"])
		var pr := float(row["pro"]["mean_place"])
		var lg := float(row["legend"]["mean_place"])
		print("     [%s] player place at Rookie %.1f, Pro %.2f (races %s), Legend %.1f" % [track, rk, pr, str(row["pro"]["places"]), lg])
		# The brief's targets for a player at 95% of a clean lap: top three at Rookie, mid field at Pro
		# (3rd or 4th of six: the mean place of the Pro races rounds to 3 or 4), lower at Legend (5th or 6th).
		_check(rk <= 3.0, "[%s] at Rookie the player finishes in the top three" % track, "place %.1f" % rk)
		_check(pr >= 2.5 and pr < 4.5, "[%s] at Pro the player finishes mid field (3rd or 4th of %d, mean of %d races)" % [track, GRID, PRO_SEEDS.size()],
				"places %s, mean %.2f" % [str(row["pro"]["places"]), pr])
		_check(lg >= GRID - 1, "[%s] at Legend the player finishes 5th or 6th of %d" % [track, GRID], "place %.1f" % lg)
		_check(rk < lg and rk <= pr and pr <= lg, "[%s] the player's place falls as the difficulty rises" % track,
				"Rookie %.1f, Pro %.2f, Legend %.1f" % [rk, pr, lg])
	numbers["table"] = table


## The phone field (3 on physics, the rest on rails) on the grey track, twice with one seed.
func _phone_twice() -> void:
	var cfg := {"mode": "circuit", "laps": LAPS, "grid": GRID, "track": "grey", "difficulty": "pro", "seed": 23,
			"player_car": PLAYER_CAR, "level_cap": CAP, "phone": true, "tier": "medium"}
	var a := await _race(cfg, PLAYER_PACE)
	_common_checks("[phone 1]", a)
	_check(int(a["rails_on"]) >= 1 and int(a["rails_off"]) >= 1, "[phone] opponents beyond the physics budget run on rails and come back",
			"%d on, %d off" % [a["rails_on"], a["rails_off"]])
	var b := await _race(cfg, PLAYER_PACE)
	_common_checks("[phone 2]", b)
	numbers["phone"] = {"place": a["place"], "rails_on": a["rails_on"], "rails_off": a["rails_off"],
			"off_rails_worst_m": a["rail_jump"], "off_rails_dv_ms": a["rail_dv"], "onto_rails_worst_m": a["rail_on_jump"],
			"onto_rails_dv_ms": a["rail_on_dv"], "onto_rails_info": a["rail_on_info"], "off_rails_info": a["rail_info"],
			"touches": a["touches"], "wrecks": a["wrecks"],
			"order_1": a["places"], "order_2": b["places"]}
	_check(str(a["places"]) == str(b["places"]) and a["wrecks"] == b["wrecks"] and a["touches"] == b["touches"],
			"the same seed gives the same race twice (order, finish times, wrecks, touches)",
			"%s / %s" % [str(a["places"]), str(b["places"])])


## The phone budget (3 cars on physics) over 2 laps: no flicker between physics and rails, and the
## opponent nearest the player stays on physics.
func _phone_switching() -> void:
	# Pro (a bunched field) and Legend (a field that pulls away and laps the player): the hardest case for flicker.
	for diff: String in ["pro", "legend"]:
		await _phone_switching_one(diff)


func _phone_switching_one(diff: String) -> void:
	_probe_near = true
	var r := await _race({"mode": "circuit", "laps": PHONE_LAPS, "grid": GRID, "track": "grey", "difficulty": diff, "seed": 23,
			"player_car": PLAYER_CAR, "level_cap": CAP, "phone": true, "tier": "medium"}, PLAYER_PACE)
	_probe_near = false
	var tag := "[phone %s %d laps]" % [diff, PHONE_LAPS]
	var switches := int(r["rails_on"]) + int(r["rails_off"])
	var share := float(_near_on_rails) / maxf(float(_near_steps), 1.0)
	var misplaced := float(_near_misplaced) / maxf(float(_near_steps), 1.0)
	numbers["phone_switching_" + diff] = {"laps": PHONE_LAPS, "on": r["rails_on"], "off": r["rails_off"], "near_steps": _near_steps,
			"near_on_rails_steps": _near_on_rails, "near_misplaced_steps": _near_misplaced, "most_on_physics": _physics_max}
	print("     %s %d switches onto rails, %d off; nearest opponent within %.0f m for %d steps, on rails for %d (%.1f%%), of which a farther car held physics for %d (%.1f%%); most cars on physics %d" % [
			tag, int(r["rails_on"]), int(r["rails_off"]), NEAR_BUDGET_M, _near_steps, _near_on_rails, share * 100.0,
			_near_misplaced, misplaced * 100.0, _physics_max])
	_check(r["ok"], "%s the race reaches its results" % tag, str(r.get("error", "")))
	_check(switches < MAX_SWITCHES, "%s fewer than %d switches between physics and rails" % [tag, MAX_SWITCHES],
			"%d on, %d off" % [r["rails_on"], r["rails_off"]])
	_check(_near_steps > 600 and share <= NEAR_RAIL_SHARE, "%s the opponent nearest the player is on physics for all but %.0f%% of the time" % [tag, NEAR_RAIL_SHARE * 100.0],
			"on rails %.1f%% of %d steps within %.0f m" % [share * 100.0, _near_steps, NEAR_BUDGET_M])
	_check(misplaced <= MISPLACED_SHARE, "%s no car farther by more than the swap margin keeps a physics place for over %.0f%% of the time" % [tag, MISPLACED_SHARE * 100.0],
			"%.1f%% of the steps" % (misplaced * 100.0))
	_check(_budget_seen > 0 and _physics_max <= _budget_seen, "%s never more cars on physics than the budget (the scripted player's own included)" % tag,
			"most at once %d, budget %d" % [_physics_max, _budget_seen])


## Lowtide Quarter with its hidden shortcuts, the phone field (3 on physics, the rest on rails), Legend opponents:
## they use the shortcuts, in both modes, without a put back inside, the budget holds and the places stay clean.
func _lowtide() -> void:
	_probe_near = true
	var r := await _race({"mode": "circuit", "laps": 3, "grid": GRID, "track": "lowtide", "difficulty": "legend", "seed": 19,
			"player_car": PLAYER_CAR, "level_cap": CAP, "phone": true, "tier": "medium", "player_slot": PLAYER_SLOT}, PLAYER_PACE)
	_probe_near = false
	var tag := "[lowtide phone legend]"
	print("     %s place %d of %d, %d trips through shortcuts by opponents, %d put backs inside, %d rank clashes, most on physics %d (budget %d), rails %d on %d off, order %s" % [
			tag, int(r.get("place", 0)), GRID, int(r.get("cut_trips", 0)), int(r.get("cut_respawns", 0)), int(r.get("rank_clashes", 0)),
			_physics_max, _budget_seen, int(r.get("rails_on", 0)), int(r.get("rails_off", 0)), str(r.get("places", []))])
	numbers["lowtide"] = {"trips": r.get("cut_trips", 0), "rank_clashes": r.get("rank_clashes", 0), "most_on_physics": _physics_max,
			"order": r.get("places", [])}
	_common_checks(tag, r)
	_check(int(r["cut_trips"]) >= 3, "%s Legend opponents drive the hidden shortcuts (%d trips in 3 laps, rails and physics)" % [tag, int(r["cut_trips"])])
	_check(int(r["cut_respawns"]) == 0, "%s no opponent is put back inside a shortcut" % tag, str(r["cut_respawns"]))
	_check(int(r["rank_clashes"]) == 0, "%s places stay a clean one to n while cars are inside shortcuts" % tag, "%d clashes" % int(r["rank_clashes"]))
	_check(_budget_seen > 0 and _over_steps <= 30, "%s the physics budget holds with cars in shortcuts (over it for %d steps, most at once %d, budget %d)" % [tag, _over_steps, _physics_max, _budget_seen])


## Opponents with skills (Odyssey cap: Meridian, Zenith, Tempest, Halo), Rookie and Legend.
func _skills() -> void:
	var out := {}
	for diff: String in ["rookie", "legend"]:
		var r := await _race({"mode": "circuit", "laps": 3, "grid": GRID, "track": "grey", "difficulty": diff, "seed": SEED,
				"player_car": "meridian", "level_cap": "odyssey", "rival": "vex"}, 1.0)
		var tag := "[skills %s]" % diff
		_common_checks(tag, r)
		var minutes := float(r["clock"]) / 60.0
		var per_car := {}
		var too_fast := ""
		var last := {}
		for u: Array in r["skill_uses"]:
			if str(u[3]) != "ai" or str(u[0]) == "p1":
				continue
			per_car[u[0]] = int(per_car.get(u[0], 0)) + 1
			var cool := _cooldown_of(str(u[1]))
			if last.has(u[0]) and float(u[2]) - float(last[u[0]]) < cool - 0.05 and too_fast.is_empty():
				too_fast = "%s used %s %.1f s after the last (cooldown %.0f s)" % [u[0], u[1], float(u[2]) - float(last[u[0]]), cool]
			last[u[0]] = u[2]
		var total := 0
		for k: String in per_car:
			total += int(per_car[k])
		var with_trigger := 0
		var models := {}
		for row: Array in r["places"]:
			models[row[0]] = row[1]
		for id: String in models:
			if id != "p1" and str(models[id]) in ["meridian", "zenith", "halo", "mantis", "cinder"]:
				with_trigger += 1
		print("     %s %d skill uses by %d opponents with a triggered skill in %.1f min (%s), presses %s, untouchable set aside %d, models %s" % [
				tag, total, with_trigger, minutes, str(per_car), str(r["presses"]), int(r["untouchable_ignored"]), str(models)])
		out[diff] = {"uses": total, "per_car": per_car, "minutes": snappedf(minutes, 0.01), "with_triggered_skill": with_trigger,
				"uses_per_car_minute": snappedf(float(total) / maxf(with_trigger * minutes, 0.01), 0.01), "models": models,
				"touches": r["touches"], "wrecks": r["wrecks"], "place": r["place"]}
		_check(too_fast.is_empty(), "%s no opponent uses a skill faster than its cooldown" % tag, too_fast)
		_check(with_trigger == 0 or total >= 1, "%s opponents with a triggered skill use it in the race" % tag,
				"%d uses, %d cars" % [total, with_trigger])
	numbers["skills"] = out


func _cooldown_of(skill: String) -> float:
	var defs: RefCounted = (load("res://games/unleashed/skills/skill_defs.gd") as Script).call("shared")
	var d: Dictionary = defs.call("resolve", skill, 1)
	return float(d.get("cooldown", 0.0))


# --- Pictures (capture) -------------------------------------------------------------------

const SHOTS_DIR := "res://build-raced/"


func _capture() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SHOTS_DIR))
	var ignore := FileAccess.open(ProjectSettings.globalize_path(SHOTS_DIR + ".gdignore"), FileAccess.WRITE)
	if ignore != null:
		ignore.close()
	var r: Node = Race.start({"mode": "circuit", "laps": 2, "grid": 12, "track": "saltline", "difficulty": "pro",
			"seed": SEED, "player_car": PLAYER_CAR, "level_cap": CAP, "intro": false, "slow_motion": false})
	root.add_child(r)
	await physics_frame
	var mgr: Node = r.get("manager")
	mgr.call("take_over", "p1")
	await _until_state(mgr, Manager.COUNTDOWN, 10.0)
	for i in 30:
		await process_frame
	await _shot("start")
	await _until_state(mgr, Manager.RACING, 10.0)
	var fld: Node = r.get("ai_field")
	var me: Node3D = r.get("car")
	var best := -1.0
	var t := 0.0
	# Mid race: the first moment after 25 s with a car within 30 m and one beyond 120 m.
	while t < 90.0:
		await physics_frame
		t += STEP
		if t < 25.0 or int(t * 60.0) % 15 != 0:
			continue
		var near := 0
		var far := 0
		for d: Object in fld.get("drivers"):
			var dist := (d.get("car") as Node3D).global_position.distance_to(me.global_position)
			if d.get("id") == "p1":
				continue
			near += 1 if dist < 30.0 else 0
			far += 1 if dist > 120.0 else 0
		if near >= 1 and far >= 1:
			best = t
			break
	for i in 10:
		await process_frame
	await _shot("mid_race")
	print("     capture: mid race shot at %.1f s of racing" % best)
	r.queue_free()
	await process_frame


func _until_state(mgr: Node, st: String, seconds: float) -> void:
	var t := 0.0
	while mgr.get("state") != st and t < seconds:
		await physics_frame
		t += STEP


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var path := ProjectSettings.globalize_path(SHOTS_DIR + shot_name + ".png")
	img.save_png(path)
	print("     capture: saved %s" % path)
	_check(img.get_width() > 0, "capture %s saved" % shot_name)
