extends SceneTree
## Headless balance test of car skills (DESIGN.md sections 4A and 4B, slice
## S18): one skill is worth at most 1.5% of lap time with best use, an allowed
## Odyssey pair at most 2.5%.
##
## Method. The grey test track (scripts/track.gd) driven by the existing
## scripted driver (tests/autopilot.gd), in each skill car's roster stats
## (Halo and Zenith as hover cars). Each case runs twice from the same fresh
## world: skills switched off, then on at Rank III (the strongest numbers). The
## gain is the mean of two flying laps (laps 2 and 3), off against on.
## The autopilot cannot drift or draft on its own, so every lap the same race
## events are laid on both runs at the same places, as the real car rules pay
## them: a drift with a clean exit after the hairpin, the right hander and the
## S bends (Charge added as the drift would, clean exit from the car's own
## rule, drift_started/drift_ended on the bus); a pace car that pulls away down
## each long straight (a real slipstream through charge/traffic.gd, in reach at
## 8 m and out of it at 36 m); a slower car to pass under braking before the
## hairpin.
## Spending ("used sensibly"), the same with and without the skill; every
## policy Unleashes on the next straight when the meter is full, and one
## takedown is laid a second into each Unleash:
##   boost     passives: boost at full throttle whenever Charge is above 0.05 cell
##   reserve   triggered: keep one cell for the skill; boost above 1.05
##   unleash   Echo Charge: never boost, save every cell for Unleash
## Triggered skills are pressed at their best moment each lap: Slingshot as the
## pace car's draft ends, Ion Lance at the pace car (then a touch: takedown),
## Phase Step, Bulwark and Updraft on the back straight (solo they only cost a
## cell: an escape, a defence and a hop over traps; the grey track has no trap
## and no Updraft gap, and Updraft over its jump lands too fast for the hairpin). Late Apex brakes later
## by its own share (the driver's planned braking x1.2).
## Prints the table and ends with one line:
##   BALANCE PASS <n> checks     (exit 0)
##   BALANCE FAIL <reason>       (exit 1)
## Run: godot --headless --path <project> --script res://games/unleashed/tests/skill_balance_test.gd

const Autopilot := preload("res://games/unleashed/tests/autopilot.gd")
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const TrackScript := preload("res://games/unleashed/scripts/track.gd")
const CarScript := preload("res://games/unleashed/scripts/car.gd")
const DummyCar := preload("res://games/unleashed/charge/dummy_car.gd")
const SkillRunner := preload("res://games/unleashed/skills/skill_runner.gd")
const Defs := preload("res://games/unleashed/skills/skill_defs.gd")
const Roster := preload("res://games/unleashed/roster/roster.gd")
const STEP := 1.0 / 60.0
const SPEED_UP := 16
const LAPS := 6
const RANK := 3
const DRIFTS := {"hairpin": 0.6, "right hander": 0.2, "S bend": 0.2}
const PACE_STRAIGHTS := ["start straight", "back straight", "long straight"]
const PACE_GAP_FROM := 8.0
const PACE_GAP_TO := 36.0
const STRAIGHTS := ["start straight", "jump straight", "hairpin exit", "back straight", "long straight", "link"]

const CASES := [
	{"name": "Afterglow", "car": "lumen", "skills": ["afterglow"], "policy": "boost"},
	{"name": "Late Apex", "car": "wraith", "skills": ["late_apex"], "policy": "boost"},
	{"name": "Phase Step", "car": "mantis", "skills": ["phase_step"], "policy": "reserve", "press": "back"},
	{"name": "Bulwark", "car": "cinder", "skills": ["bulwark"], "policy": "reserve", "press": "back"},
	{"name": "Overdrive", "car": "tempest", "skills": ["overdrive"], "policy": "boost"},
	{"name": "Updraft", "car": "halo", "skills": ["updraft"], "policy": "reserve", "press": "back"},
	{"name": "Echo Charge", "car": "meridian", "skills": ["echo_charge"], "policy": "unleash"},
	{"name": "Ion Lance", "car": "meridian", "skills": ["ion_lance"], "policy": "reserve", "press": "lance"},
	{"name": "Ghostline", "car": "zenith", "skills": ["ghostline"], "policy": "boost"},
	{"name": "Slingshot", "car": "zenith", "skills": ["slingshot"], "policy": "reserve", "press": "sling"},
	{"name": "Meridian pair", "car": "meridian", "skills": ["echo_charge", "ion_lance"], "policy": "unleash", "press": "lance", "pair": true},
	{"name": "Zenith pair", "car": "zenith", "skills": ["ghostline", "slingshot"], "policy": "reserve", "press": "sling", "pair": true},
]

var checks := 0
var failed := ""
var defs: RefCounted
var roster: RefCounted
var rows: Array = []
var world: Node3D
var track: Node3D
var car: RigidBody3D
var runner: Node
var pilot: Autopilot
var late_brake := 1.0


func _initialize() -> void:
	Engine.physics_ticks_per_second = 60 * SPEED_UP
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = 64
	InputSetup.ensure_actions()
	_run.call_deferred()


func _run() -> void:
	defs = Defs.shared()
	roster = Roster.shared()
	if not defs.ok or not roster.ok:
		_finish("data did not load: %s %s" % [defs.error, roster.error])
		return
	var only := OS.get_environment("BALANCE_ONLY")
	for c: Dictionary in CASES:
		if not only.is_empty() and not (c["name"] as String).to_lower().contains(only.to_lower()):
			continue
		var off := await _drive(c, "off")
		var on := await _drive(c, "on")
		if off["laps"].size() < LAPS or on["laps"].size() < LAPS:
			_finish("%s did not finish %d laps (off %s, on %s)" % [c["name"], LAPS, str(off["laps"]), str(on["laps"])])
			return
		var t_off := _flying(off["laps"])
		var t_on := _flying(on["laps"])
		var gain := (t_off - t_on) / t_off * 100.0
		var limit: float = defs.cap("pair_pct") if c.get("pair", false) else defs.cap("single_pct")
		rows.append([c["name"], c["car"], t_off, t_on, gain, limit, on["uses"], off["walls"], on["walls"]])
		print("     %-14s %-9s off %.3f s  on %.3f s  gain %+.2f%%  (limit %.1f%%)  uses %d  wall hits %d/%d" % [
				c["name"], c["car"], t_off, t_on, gain, limit, on["uses"], off["walls"], on["walls"]])
	_print_table()
	for r: Array in rows:
		_check(r[4] <= r[5], "%s gains at most %.1f%% of lap time at Rank III" % [r[0], r[5]], "%+.2f%% (%.3f s to %.3f s)" % [r[4], r[2], r[3]])
	_finish(failed)


func _flying(laps: Array) -> float:
	var sum := 0.0
	for i in range(1, LAPS):
		sum += float(laps[i])
	return sum / float(LAPS - 1)


func _print_table() -> void:
	print("")
	print("     | Skill          | Car       | Flying lap off | on (Rank III) | Gain    | Limit |")
	print("     |----------------|-----------|----------------|---------------|---------|-------|")
	for r: Array in rows:
		print("     | %-14s | %-9s | %12.3f s | %11.3f s | %+6.2f%% | %4.1f%% |" % [r[0], r[1], r[2], r[3], r[4], r[5]])
	print("")


func _check(ok: bool, sentence: String, detail: String = "") -> bool:
	if not failed.is_empty():
		return false
	checks += 1
	print("%s %s%s" % ["ok  " if ok else "FAIL", sentence, (" (" + detail + ")") if not detail.is_empty() else ""])
	if not ok:
		failed = sentence + ((": " + detail) if not detail.is_empty() else "")
	return ok


func _finish(reason: String) -> void:
	Autopilot.release_all()
	if reason.is_empty():
		print("BALANCE PASS %d checks" % checks)
		quit(0)
	else:
		print("BALANCE FAIL %s" % reason)
		quit(1)


# --- One run ------------------------------------------------------------------

func _build(c: Dictionary, mode: String) -> void:
	if world != null:
		root.remove_child(world)
		world.free()
	Autopilot.release_all()
	Events.reset()
	world = Node3D.new()
	world.name = "BalanceWorld"
	root.add_child(world)
	track = TrackScript.new()
	world.add_child(track)
	car = CarScript.new()
	car.set("car_id", "player")
	var stats: Dictionary = roster.car_stats(c["car"])
	stats.erase("skills")
	car.call("apply_stats", stats)
	world.add_child(car)
	var ranks := {}
	for id: String in c["skills"]:
		ranks[id] = RANK
	runner = SkillRunner.attach(car, c["skills"], ranks, mode)
	pilot = Autopilot.new(track, car)
	var length: float = track.get("length")
	car.call("place", track.call("pose_at", length - 24.0, float(car.call("ride_height")) + 0.05))
	car.set("charge", 1.0)
	match String(c["policy"]):
		"boost":
			pilot.use_boost_above = 0.05
		"reserve":
			pilot.use_boost_above = 1.05
		"unleash":
			pilot.use_boost_above = 99.0
	late_brake = 1.0
	if "late_apex" in c["skills"] and mode == "on":
		# The driver uses the harder brakes: above 120 km/h plans braking later by the skill's own share.
		late_brake = float(defs.resolve("late_apex", RANK)["brake_mult"])


func _section(s: float) -> String:
	for sec: Array in track.get("sections"):
		if s >= float(sec[1]) and s < float(sec[2]):
			return sec[0]
	return ""


func _section_range(name: String) -> Array:
	var out: Array = []
	for sec: Array in track.get("sections"):
		if sec[0] == name:
			out.append([float(sec[1]), float(sec[2])])
	return out


func _drive(c: Dictionary, mode: String) -> Dictionary:
	_build(c, mode)
	await physics_frame
	await physics_frame
	var length: float = track.get("length")
	var laps: Array = []
	var lap_start := -1.0
	var clock := 0.0
	var prev_s := length - 24.0
	var uses := [0]
	var walls := [0]
	car.connect("impacted", func(_s: float) -> void: walls[0] += 1)
	Events.bus().skill_used.connect(func(_a: String, _b: String) -> void: uses[0] += 1)
	# Places of the scripted events.
	var drift_exits: Array = []
	for name: String in DRIFTS:
		var r := _section_range(name)
		drift_exits.append([r[-1][1], DRIFTS[name]])
	var pace_ranges: Array = []
	for name: String in PACE_STRAIGHTS:
		pace_ranges.append_array(_section_range(name))
	var hairpin: float = _section_range("hairpin")[0][0]
	var back: float = _section_range("back straight")[0][0]
	var jump_s: float = track.get("jump_s")
	var pacer := DummyCar.new()
	pacer.car_id = "pace"
	pacer.moving = false
	world.add_child(pacer)
	pacer.global_position = Vector3(0, -50, 0)
	var slow := DummyCar.new()
	slow.car_id = "slow"
	slow.moving = false
	world.add_child(slow)
	slow.global_position = Vector3(10, -50, 0)
	var slow_s := -1.0
	var done_in_lap := {}
	var lap_n := 0
	var in_unleash := -1.0
	var draft_left_at := -100.0
	var pace_on := false
	var lance_touch := -1.0
	var boost_time := 0.0
	var full_time := 0.0
	var draft_time := 0.0
	var drift_count := [0]
	Events.bus().drift_ended.connect(func(_a: String, _b: bool) -> void: drift_count[0] += 1)
	while laps.size() < LAPS and clock < 400.0:
		var pos := car.global_position
		var s: float = track.get("distances")[track.call("nearest_index", pos)]
		# Lap line: s wraps from near the end to near 0.
		if prev_s > length - 60.0 and s < 60.0:
			if lap_start >= 0.0:
				laps.append(clock - lap_start)
			lap_start = clock
			lap_n += 1
			done_in_lap.clear()
		prev_s = s
		var sec := _section(s)
		var on_straight := sec in STRAIGHTS
		if lap_n >= 1:
			# Drifts with clean exits, as the car's Charge pays them.
			for k in drift_exits.size():
				var at: float = drift_exits[k][0]
				if not done_in_lap.has("d%d" % k) and s >= at and s < at + 40.0:
					done_in_lap["d%d" % k] = true
					_drift_exit(float(drift_exits[k][1]))
			# The pace car pulling away down the long straights.
			var pace_now := false
			for r: Array in pace_ranges:
				if s >= r[0] and s < r[1] - 20.0:
					var f: float = (s - r[0]) / maxf(r[1] - 20.0 - r[0], 1.0)
					var gap: float = lerpf(PACE_GAP_FROM, PACE_GAP_TO, f)
					if lance_touch >= 0.0 and clock - lance_touch < STEP * 2.5:
						_put(pacer, s, 0.0, 1.95)
					else:
						_put(pacer, s + gap, 0.0, 0.0)
					pace_now = true
					# Ion Lance at the pace car once a lap, then a touch two seconds later.
					if c.get("press", "") == "lance" and mode == "on" and not done_in_lap.has("lance") and gap > 15.0 and gap < 40.0:
						done_in_lap["lance"] = true
						runner.press()
					if c.get("press", "") == "lance" and not done_in_lap.has("touch") and done_in_lap.has("lance_mark_seen") and clock - float(done_in_lap["lance_mark_seen"]) > 0.6:
						done_in_lap["touch"] = true
						lance_touch = clock
			if c.get("press", "") == "lance" and not done_in_lap.has("lance_mark_seen") and done_in_lap.has("lance"):
				var k_ion: RefCounted = runner.kind("ion_lance")
				if k_ion != null and not String(k_ion.call("marked")).is_empty():
					done_in_lap["lance_mark_seen"] = clock
			if c.get("press", "") == "lance" and mode == "off" and not done_in_lap.has("lance"):
				for r: Array in pace_ranges:
					if s >= r[0] + 0.45 * (r[1] - r[0]) and s < r[1] - 20.0:
						done_in_lap["lance"] = true
						done_in_lap["lance_mark_seen"] = clock + 0.4
			if not pace_now and pace_on:
				pacer.global_position = Vector3(0, -50, 0)
				pacer.velocity = Vector3.ZERO
				draft_left_at = clock
			pace_on = pace_now
			# Slingshot as the draft ends (and no boost in that moment, on both runs).
			if c.get("press", "") == "sling":
				var sling_window: bool = pace_now and not car.get("slipstreaming") and float(done_in_lap.get("was_drafting", 0.0)) > 0.0
				if bool(car.get("slipstreaming")):
					done_in_lap["was_drafting"] = 1.0
				pilot.allow_boost = not (pace_now and bool(car.get("slipstreaming")))
				if sling_window and not done_in_lap.has("sling"):
					done_in_lap["sling"] = true
					if mode == "on":
						Autopilot.press(InputSetup.BOOST, 0.0)
						runner.press()
			# A slower car to pass under braking before the hairpin.
			if not done_in_lap.has("slow") and s >= hairpin - 210.0 and s < hairpin - 200.0:
				done_in_lap["slow"] = true
				slow_s = hairpin - 115.0
			if slow_s >= 0.0:
				slow_s += 14.0 * STEP
				_put(slow, slow_s, 14.0, 5.0)
				if slow_s > hairpin - 45.0:
					slow_s = -1.0
					slow.global_position = Vector3(10, -50, 0)
			# Phase Step and Bulwark on the back straight; Updraft at the jump.
			var p: String = c.get("press", "")
			if mode == "on" and not done_in_lap.has("press"):
				if (p == "back" and s >= back + 40.0 and s < back + 60.0) or (p == "jump" and s >= jump_s - 12.0 and s < jump_s):
					done_in_lap["press"] = true
					runner.press()
			# Unleash on a straight when full; one takedown a second in.
			if on_straight and float(car.get("charge")) >= 2.999 and not bool(car.get("unleashed")):
				car.set("unleash_pressed", true)
				in_unleash = clock
			if in_unleash >= 0.0 and bool(car.get("unleashed")) and clock - in_unleash > 1.0 and not done_in_lap.has("td%.0f" % in_unleash):
				done_in_lap["td%.0f" % in_unleash] = true
				Events.bus().takedown.emit("player", "rival", "unleash")
		# (Not on the jump straight: the car is in the air there, so no brakes brake later.)
		pilot.plan_brake = 13.0 * (late_brake if float(car.get("speed")) > 120.0 / 3.6 and sec != "jump straight" else 1.0)
		pilot.drive_track(STEP)
		# Boost whenever the driver is on full throttle with Charge above the policy's reserve.
		var want_boost: bool = pilot.allow_boost and pilot.throttle >= 0.99 and pilot.brake <= 0.0 \
				and float(car.get("charge")) > pilot.use_boost_above
		Autopilot.press(InputSetup.BOOST, 1.0 if want_boost else 0.0)
		if OS.get_environment("BALANCE_DEBUG") == "2" and fmod(clock, 0.25) < STEP and clock > 10.0 and clock < 15.0:
			print("     TRACE %s %.1f s=%.0f %s speed %.1f thr %.2f brk %.2f" % [mode, clock, s, sec, float(car.get("speed")), pilot.throttle, pilot.brake])
		await physics_frame
		clock += STEP
		if lap_n >= 2:
			boost_time += STEP if bool(car.call("is_boosting")) else 0.0
			full_time += STEP if float(car.get("charge")) >= 2.999 else 0.0
			draft_time += STEP if bool(car.get("slipstreaming")) else 0.0
	Autopilot.release_all()
	if OS.get_environment("BALANCE_DEBUG") == "1":
		print("     DEBUG %s %s: boost %.1f s, full meter %.1f s, draft %.1f s over the flying laps; drift exits %d" % [c["name"], mode, boost_time, full_time, draft_time, drift_count[0]])
	return {"laps": laps, "uses": uses[0], "walls": walls[0]}


## The pace car or slow car at distance s along the track, moving with the track.
func _put(d: Node3D, s: float, speed: float, lateral: float) -> void:
	var length: float = track.get("length")
	var pose: Transform3D = track.call("pose_at", fposmod(s, length), 0.0, lateral)
	d.global_transform = pose
	var v := car.linear_velocity if speed <= 0.0 else (-pose.basis.z * speed)
	v.y = 0.0
	d.set("velocity", v)


## A drift through the bend just passed, with a clean exit: the Charge the
## drift would fill, the clean exit bonus from the car's own rule, and the bus
## signals a real drift sends.
func _drift_exit(fill: float) -> void:
	var bus := Events.bus()
	bus.drift_started.emit("player")
	car.call("add_charge", fill, "drift")
	var bonus := float((car.get("rules") as Dictionary)["clean_exit_bonus"])
	car.call("add_charge", bonus, "clean_exit")
	bus.drift_ended.emit("player", true)
