extends SceneTree
## Headless test of the S3 follow up (DESIGN.md section 11, S3 list): event
## rules at the grid (level cap, drive rule, skills off and capped, Balanced,
## loaner, Underdog), every objective type won and failed in a scripted run,
## a Sprint that ends at its end gate, slots and a computer driver taking a
## human slot over mid race, save and restore of the race mid lap, the grid
## hold and the pause without switching any car's step off, and the new Track
## API answers (surface_at, in_bounds and speed_at by drive type, hover lanes,
## an open Sprint track.json).
## Final line:
##   RULES PASS <n> checks     (exit 0)
##   RULES FAIL <reason>       (exit 1)
## Run: godot --headless --path <project> --script res://games/unleashed/tests/race_rules_test.gd

const Race := preload("res://games/unleashed/race/race.gd")
const Manager := preload("res://games/unleashed/race/race_manager.gd")
const RaceCar := preload("res://games/unleashed/race/race_car.gd")
const EventRules := preload("res://games/unleashed/race/event_rules.gd")
const LineDriver := preload("res://games/unleashed/race/line_driver.gd")
const TrackLoader := preload("res://games/unleashed/track/track_loader.gd")
const GreyTrack := preload("res://games/unleashed/scripts/track.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const STEP := 1.0 / 60.0
const SPEED_UP := 8

var checks := 0
var failed := ""
var now := 0.0
var log: Array = []


func _initialize() -> void:
	Engine.physics_ticks_per_second = 60 * SPEED_UP
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = 64
	InputSetup.ensure_actions()
	_listen()
	_run.call_deferred()


func _listen() -> void:
	var bus := Events.bus()
	bus.race_state.connect(func(s: String) -> void: log.append(["race_state", now, s]))
	bus.lap.connect(func(c: String, n: int, t: float) -> void: log.append(["lap", now, c, n, t]))
	bus.finished.connect(func(c: String, p: int, t: float) -> void: log.append(["finished", now, c, p, t]))
	bus.objective.connect(func(id: String, s: String, p: float) -> void: log.append(["objective", now, id, s, p]))
	bus.control_changed.connect(func(c: String, who: String) -> void: log.append(["control_changed", now, c, who]))
	bus.event_result.connect(func(e: String, m: String, d: String, p: int, car: String, cap: String) -> void:
		log.append(["event_result", now, e, m, d, p, car, cap]))


func _physics_process(_delta: float) -> bool:
	now += STEP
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
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60
	paused = false
	Events.reset()
	if failed.is_empty():
		print("RULES PASS %d checks" % checks)
		quit(0)
	else:
		print("RULES FAIL %s" % failed)
		quit(1)


func _events(kind: String) -> Array:
	return log.filter(func(e: Array) -> bool: return e[0] == kind)


func _ticks(seconds: float) -> void:
	for i in roundi(seconds / STEP):
		await physics_frame


func _until(cond: Callable, timeout: float) -> bool:
	var t := 0.0
	while not cond.call():
		if t > timeout:
			return false
		await physics_frame
		t += STEP
	return true


func _new_race(config: Dictionary) -> Node:
	log.clear()
	var race: Node = Race.start(config)
	root.add_child(race)
	await physics_frame
	return race


func _end(race: Node) -> void:
	paused = false
	race.queue_free()
	await physics_frame
	await physics_frame


func _go(race: Node) -> bool:
	var m: Node = race.get("manager")
	return await _until(func() -> bool: return m.get("state") == Manager.RACING, 10.0)


func _run() -> void:
	var steps := [_test_track_api, _test_rules, _test_objectives, _test_sprint, _test_slots_and_takeover,
			_test_save_restore, _test_hold_and_pause]
	for f: Callable in steps:
		if failed.is_empty():
			await f.call()
	_finish()


# --- Track API additions -------------------------------------------------------------

func _test_track_api() -> void:
	var grey: Node3D = TrackLoader.load_track("grey")
	root.add_child(grey)
	await physics_frame
	var length: float = grey.get("length")
	var p: Vector3 = grey.call("point_at", 50.0)
	var left: Vector3 = grey.call("left_at", 50.0)
	var road := str(grey.call("surface_at", p + Vector3.UP * 0.3))
	var kerb := str(grey.call("surface_at", p + left * 8.5))
	var grass := str(grey.call("surface_at", p + left * 30.0))
	var hairpin := 0.0
	for sec: Array in grey.get("sections"):
		if sec[0] == "hairpin":
			hairpin = (sec[1] + sec[2]) * 0.5
	var wheels: float = grey.call("speed_at", hairpin)
	var hover: float = grey.call("speed_at", hairpin, "hover")
	var sprints: Array = grey.get("sprints")
	_check(road == "road_" and kerb == "kerb_" and grass == "grass_" and hover < wheels * 0.95 and hover > wheels * 0.8
			and sprints.size() == 1 and float(sprints[0][1]) - float(sprints[0][0]) > 900.0,
			"surface_at reads road, kerb and grass; the hover speed profile is slower in the hairpin; the grey track has a Sprint",
			"%s %s %s, hairpin %.1f wheels %.1f hover" % [road, kerb, grass, wheels, hover])
	# A json track with a hover lane and an open Sprint track.
	var data: Dictionary = grey.call("to_dict")
	data["hover_lanes"] = [[100.0, 180.0, "left", "water_"]]
	var laned: Node3D = TrackLoader.from_dict(data)
	root.add_child(laned)
	var in_lane: Vector3 = (laned.call("point_at", 140.0) as Vector3) + (laned.call("left_at", 140.0) as Vector3) * 12.0
	var lane_ok: bool = str(laned.call("surface_at", in_lane)) == "water_" and not bool(laned.call("in_bounds", in_lane, "wheels")) \
			and bool(laned.call("in_bounds", in_lane, "hover"))
	var centre: Array = data["centre"]
	var open_data := {"id": "open", "loop": false, "centre": centre.slice(0, 300)}
	var open: Node3D = TrackLoader.from_dict(open_data)
	root.add_child(open)
	var end := Vector3(float(centre[299][0]), float(centre[299][1]), float(centre[299][2]))
	var start := Vector3(float(centre[0][0]), float(centre[0][1]), float(centre[0][2]))
	var open_len: float = open.get("length")
	var s_end: float = open.call("nearest_s", end + Vector3(0, 0, 0), -1.0)
	var s_start: float = open.call("nearest_s", start, -1.0)
	_check(lane_ok and not bool(open.get("loop")) and absf(open_len - 598.0) < 3.0 and absf(s_end - open_len) < 0.5 and s_start < 0.5
			and absf(float(open.call("wrap_s", open_len + 50.0)) - open_len) < 0.001,
			"a hover lane is water and in bounds for hover cars only; an open track.json does not wrap",
			"open length %.1f, end at s %.1f, start at %.1f" % [open_len, s_end, s_start])
	for n: Node in [grey, laned, open]:
		n.queue_free()
	await physics_frame


# --- Event rules ------------------------------------------------------------------------

func _test_rules() -> void:
	var race := await _new_race({"mode": "circuit", "laps": 1, "grid": 2, "level_cap": "common", "player_car": "vapor",
			"rail_paces": [0.5]})
	var m: Node = race.get("manager")
	var refusals: Array = m.get("refusals")
	var reason := str(refusals[0]["reason"]) if refusals.size() == 1 else ""
	var loaner := str(refusals[0]["loaner"]) if refusals.size() == 1 else ""
	await _ticks(1.5)
	var hud: Node = race.get("hud")
	var banner := str((hud.get("_banner") as Label).text)
	_check(m.get("state") == Manager.REFUSED and "Rare" in reason and "Common" in reason and banner.contains(reason)
			and not loaner.is_empty() and EventRules.roster().call("level_of", loaner) == "common",
			"a car over the level cap is refused at the grid with a reason on the display and a loaner offered",
			"'%s', loaner %s" % [reason, loaner])
	var accepted: bool = race.call("accept_loaner")
	m = race.get("manager")
	await physics_frame
	var p1: RaceCar = m.call("get_car", "player")
	_check(accepted and m.get("state") == Manager.GRID and p1.car_model == loaner and p1.loaner,
			"accepting the loaner starts the race in it, marked as a loaner", "%s in %s" % [p1.id, p1.car_model])
	await _end(race)
	# Drive rule.
	race = await _new_race({"mode": "circuit", "grid": 2, "drive_rule": "hover", "player_car": "blade", "rail_paces": [0.5]})
	m = race.get("manager")
	refusals = m.get("refusals")
	var hover_loaner := str(refusals[0]["loaner"]) if refusals.size() == 1 else ""
	_check(m.get("state") == Manager.REFUSED and str(refusals[0]["reason"]).contains("Hover only")
			and EventRules.roster().call("is_hover", hover_loaner),
			"a wheeled car in a Hover only event is refused and offered a hover loaner",
			"%s, loaner %s" % [str(refusals[0]["reason"]) if refusals.size() > 0 else "-", hover_loaner])
	await _end(race)
	# Skills off and capped.
	race = await _new_race({"mode": "circuit", "grid": 2, "skills": "off", "player_car": "lumen", "rail_paces": [0.5]})
	m = race.get("manager")
	p1 = m.call("get_car", "p1")
	var off_ok: bool = not p1.skills_on and p1.node.get_meta("unleashed_skills_enabled") == false
	await _end(race)
	race = await _new_race({"mode": "circuit", "grid": 2, "skills": "capped", "skill_rank_cap": 1, "player_car": "lumen",
			"rail_paces": [0.5]})
	m = race.get("manager")
	p1 = m.call("get_car", "p1")
	var capped_ok: bool = p1.skills_on and p1.skill_rank_cap == 1 and int(p1.node.get_meta("unleashed_skill_rank_cap")) == 1 \
			and p1.node.get_meta("unleashed_skills_enabled") == true
	var lumen_top := float(EventRules.roster().call("car_stats", "lumen")["top_speed"])
	var applied_top := float(p1.node.get("top_speed"))
	_check(off_ok and capped_ok and absf(applied_top - lumen_top) < 0.01 and p1.level == "epic",
			"skills off and skills capped at Rank I are applied to the car; its roster stats are applied",
			"top %.2f m/s" % applied_top)
	await _end(race)
	# Time attack: Pure board by default (medals), Open board with skills on (no medal).
	var pure := EventRules.skills_for({}, "time_attack")
	var open := EventRules.skills_for({"skills": "on"}, "time_attack")
	# Balanced: a Legendary car's stats inside the Epic band; Underdog arithmetic.
	var bal := EventRules.stats_for("tempest", {"fairness": "balanced"})
	var epic: Dictionary = EventRules.roster().call("level", "epic")
	var top_kmh := float(bal.get("top_speed", 0.0)) * 3.6
	var in_band := top_kmh >= float(epic["top_kmh"][0]) - 0.01 and top_kmh <= float(epic["top_kmh"][1]) + 0.01 \
			and float(bal["tyre_grip"]) >= float(epic["grip"][0]) - 0.001 and float(bal["tyre_grip"]) <= float(epic["grip"][1]) + 0.001
	var u1 := EventRules.underdog("blade", {"level_cap": "rare"}, false)
	var u3 := EventRules.underdog("blade", {"level_cap": "legendary"}, false)
	var u0 := EventRules.underdog("blade", {"level_cap": "rare"}, true)
	_check(str(pure["board"]) == "pure" and not bool(pure["skills_on"]) and str(open["board"]) == "open" and in_band
			and is_equal_approx(u1, 0.25) and is_equal_approx(u3, 0.5) and u0 == 0.0,
			"Time attack is Pure by default; Balanced puts a Legendary car in the Epic band; Underdog +25% a level, at most +50%, none for a loaner",
			"Tempest balanced %.1f km/h grip %.3f" % [top_kmh, float(bal.get("tyre_grip", 0.0))])


# --- Objectives --------------------------------------------------------------------------

## A Sprint race with a mission: p1 and three stand-ins (vex, sable, kite).
func _mission_race(mission: Dictionary) -> Node:
	var m2 := mission.duplicate()
	m2["layout"] = "sprint"
	var race := await _new_race({"mode": "circuit", "grid": 4, "player_slot": 3, "rail_paces": [0.6, 0.6, 0.6],
			"mission": m2})
	await _go(race)
	return race


func _mission_outcome(race: Node, want: String, sentence: String) -> void:
	var m: Node = race.get("manager")
	var done := await _until(func() -> bool: return m.get("state") == Manager.RESULTS, 30.0)
	var res: Dictionary = m.get("results")
	var mission: Dictionary = res.get("mission", {})
	var bus_says := _events("objective").filter(func(e: Array) -> bool: return e[3] == want)
	var hud: Node = race.get("hud")
	_check(done and str(mission.get("state", "")) == want and bus_says.size() == 1,
			sentence, "%s: %s" % [str(mission.get("state", "-")), str(mission.get("reason", "-"))])
	await _end(race)


func _test_objectives() -> void:
	var bus := Events.bus()
	var length := 0.0
	# Race.
	var race := await _mission_race({"id": "t_race", "type": "race"})
	var m: Node = race.get("manager")
	var lines: Array = m.call("objective_lines")
	await _ticks(0.3)
	var hud_text := str((race.get("hud").get("_objective") as Label).text)
	_check(not lines.is_empty() and hud_text.to_upper().contains("WIN THE RACE"), "an objective's progress lines show on the display", hud_text)
	length = float(m.call("race_length"))
	m.call("set_progress", "p1", length - 3.0, 30.0)
	await _mission_outcome(race, "won", "race: finishing first wins")
	race = await _mission_race({"id": "t_race", "type": "race"})
	race.get("manager").call("set_progress", "vex", length - 3.0, 30.0)
	await _mission_outcome(race, "failed", "race: another car finishing first fails")
	# Chase.
	race = await _mission_race({"id": "t_chase", "type": "chase", "target": "vex"})
	m = race.get("manager")
	var tagged: bool = (m.call("get_car", "vex") as RaceCar).has_tag("target")
	bus.takedown.emit("p1", "vex", "contact")
	_check(tagged, "chase: the target car is marked")
	await _mission_outcome(race, "won", "chase: taking the target down wins")
	race = await _mission_race({"id": "t_chase", "type": "chase", "target": "vex"})
	race.get("manager").call("set_progress", "vex", length - 3.0, 30.0)
	await _mission_outcome(race, "failed", "chase: the target reaching the end of the Sprint fails")
	# Escape.
	race = await _mission_race({"id": "t_escape", "type": "escape", "hunters": ["vex", "sable", "kite"]})
	race.get("manager").call("set_progress", "p1", length - 3.0, 30.0)
	await _mission_outcome(race, "won", "escape: reaching the end ahead of the hunters wins")
	race = await _mission_race({"id": "t_escape", "type": "escape", "hunters": ["vex", "sable", "kite"]})
	bus.wreck.emit("p1", Vector3.ZERO, 30.0)
	await _ticks(2.0)
	bus.wreck.emit("player", Vector3.ZERO, 30.0)
	await _mission_outcome(race, "failed", "escape: wrecked twice fails")
	race = await _mission_race({"id": "t_escape2", "type": "escape", "hunters": ["vex"], "survive": 2.0})
	await _mission_outcome(race, "won", "escape: surviving the clock wins")
	# Takedown targets.
	race = await _mission_race({"id": "t_td", "type": "takedown_targets", "targets": ["vex", "sable"], "laps": 1})
	bus.takedown.emit("p1", "vex", "contact")
	bus.takedown.emit("p1", "vex", "contact")
	await _ticks(0.2)
	var half: Array = race.get("manager").call("objective_lines")
	bus.takedown.emit("p1", "sable", "unleash")
	_check(str(half[0]).contains("1 / 2"), "takedown targets: the same car twice counts once", str(half))
	await _mission_outcome(race, "won", "takedown targets: every marked car down wins")
	race = await _mission_race({"id": "t_td", "type": "takedown_targets", "targets": ["vex", "sable"], "laps": 1})
	bus.takedown.emit("p1", "vex", "contact")
	race.get("manager").call("set_progress", "p1", length - 3.0, 30.0)
	await _mission_outcome(race, "failed", "takedown targets: running out of laps fails")
	# Time gates.
	race = await _mission_race({"id": "t_gates", "type": "time_gates", "start": 3.0, "gates": [[100.0, 4.0], [200.0, 4.0]]})
	m = race.get("manager")
	m.call("set_progress", "p1", 101.0, 20.0)
	await _ticks(0.3)
	var clock_lines: Array = m.call("objective_lines")
	m.call("set_progress", "p1", 201.0, 20.0)
	_check(str(clock_lines[1]).contains("0:06"), "time gates: a gate adds its time to the clock", str(clock_lines))
	await _mission_outcome(race, "won", "time gates: making every gate wins")
	race = await _mission_race({"id": "t_gates", "type": "time_gates", "start": 2.0, "gates": [[400.0, 4.0]]})
	await _mission_outcome(race, "failed", "time gates: the clock reaching zero fails")
	# Escort.
	race = await _mission_race({"id": "t_escort", "type": "escort", "pod": "sable", "hunters": ["vex"]})
	race.get("manager").call("set_progress", "sable", length - 3.0, 25.0)
	await _mission_outcome(race, "won", "escort: the pod reaching the end wins")
	race = await _mission_race({"id": "t_escort", "type": "escort", "pod": "sable", "hunters": ["vex"]})
	for i in 3:
		bus.takedown.emit("vex", "sable", "contact")
	await _mission_outcome(race, "failed", "escort: the pod taken down 3 times fails")
	# Drift trial.
	race = await _mission_race({"id": "t_drift", "type": "drift_trial", "cells": 9})
	bus.drift_started.emit("p1")
	for i in 9:
		bus.cell_filled.emit("p1", (i % 3) + 1)
	await _mission_outcome(race, "won", "drift trial: 9 cells from drifting wins")
	race = await _mission_race({"id": "t_drift", "type": "drift_trial", "cells": 9})
	bus.cell_filled.emit("p1", 1)
	race.get("manager").call("set_progress", "p1", length - 3.0, 30.0)
	await _mission_outcome(race, "failed", "drift trial: the lap ending first fails (cells outside a drift do not count)")
	# Boss.
	race = await _mission_race({"id": "t_boss", "type": "boss", "boss": "vex", "series": {"won": 1, "lost": 0}})
	race.get("manager").call("set_progress", "p1", length - 3.0, 30.0)
	await _mission_outcome(race, "won", "boss: winning the second heat wins the series")
	race = await _mission_race({"id": "t_boss", "type": "boss", "boss": "vex", "series": {"won": 0, "lost": 1}})
	race.get("manager").call("set_progress", "vex", length - 3.0, 30.0)
	await _mission_outcome(race, "failed", "boss: losing a second heat loses the series")
	race = await _mission_race({"id": "t_boss", "type": "boss", "boss": "vex"})
	race.get("manager").call("set_progress", "p1", length - 3.0, 30.0)
	var m3: Node = race.get("manager")
	await _until(func() -> bool: return m3.get("state") == Manager.RESULTS, 30.0)
	var series: Dictionary = (m3.get("results") as Dictionary).get("mission", {}).get("series", {})
	_check(int(series.get("won", 0)) == 1 and str((m3.get("results") as Dictionary)["mission"]["state"]) == "heat_won",
			"boss: a first heat won ends the heat with the series score for the next heat", str(series))
	await _end(race)
	# A story script by path: the base alone (no type), deciding from data.
	var custom := FileAccess.open("user://custom_objective.gd", FileAccess.WRITE)
	custom.store_string("extends \"res://games/unleashed/race/objective.gd\"\nfunc on_start() -> void:\n\tadd_timer(\"t\", 0.5)\nfunc on_event(k: String, _a: Array) -> void:\n\tif k == \"timer\":\n\t\twin(\"custom rule\")\n")
	custom.close()
	race = await _mission_race({"id": "t_custom", "script": "user://custom_objective.gd"})
	await _mission_outcome(race, "won", "a mission's own small script plugs into the same hook")


# --- Sprint ------------------------------------------------------------------------

func _test_sprint() -> void:
	var race := await _new_race({"mode": "circuit", "layout": "sprint", "grid": 3, "player_slot": 2, "rail_paces": [1.0, 0.95]})
	var m: Node = race.get("manager")
	var track: Node3D = m.get("track")
	var length: float = track.get("length")
	var sprint: Array = (track.get("sprints") as Array)[0]
	var vex: RaceCar = m.call("get_car", "vex")
	var grid_ok := vex.d < 0.0 and vex.d > -30.0
	await _go(race)
	var at_finish := [Vector3.INF]
	var watch := func(c: String, _p: int, _t: float) -> void:
		if c == "vex":
			at_finish[0] = vex.position()
	Events.bus().finished.connect(watch)
	var done := await _until(func() -> bool: return vex.finished, 60.0)
	Events.bus().finished.disconnect(watch)
	var end_point: Vector3 = track.call("point_at", float(sprint[1]))
	var gap := (at_finish[0] as Vector3).distance_to(end_point)
	var laps := log.filter(func(e: Array) -> bool: return e[0] == "lap" and e[2] == "vex")
	m.call("set_progress", "p1", float(m.call("race_length")) - 2.0, 30.0)
	await _until(func() -> bool: return m.get("state") == Manager.RESULTS, 30.0)
	var res: Dictionary = m.get("results")
	_check(grid_ok and done and gap < 15.0 and laps.size() == 1 and int(m.get("laps")) == 1 and str(res.get("layout")) == "sprint"
			and absf(float(m.call("race_length")) - (float(sprint[1]) - float(sprint[0]))) < 0.01 and length > float(m.call("race_length")),
			"a Sprint starts behind its start gate and each car finishes at its end gate, without a lap of the loop",
			"vex finished %.1f m from the end gate, %d lap events" % [gap, laps.size()])
	await _end(race)


# --- Slots and bot takeover ----------------------------------------------------------------

func _test_slots_and_takeover() -> void:
	var race := await _new_race({"mode": "circuit", "laps": 2, "seed": 7, "slots": [
		{"kind": "human", "device": "any", "car": "blade"},
		{"id": "vex", "kind": "rail", "pace": 0.7},
		{"kind": "remote", "car": "pip"},
	]})
	var m: Node = race.get("manager")
	var p1: RaceCar = m.call("get_car", "player")
	var p2: RaceCar = m.call("get_car", "p2")
	_check(p1 != null and p1.id == "p1" and p2 != null and p2.controller == "remote" and str(p1.node.get("car_id")) == "p1"
			and (m.get("humans") as Array).size() == 2,
			"slots: p1 (also named player) and a remote p2 are human slots with their own car ids")
	# The left keyboard set reads into one input structure.
	var si: Node = race.get("slot_inputs")
	var w := InputEventKey.new()
	w.physical_keycode = KEY_W
	w.pressed = true
	si.call("_input", w)
	var read: Dictionary = si.call("read", "keys_left", "x")
	w.pressed = false
	si.call("_input", w)
	_check(float(read["throttle"]) == 1.0 and float(read["steer"]) == 0.0, "the left keyboard set gives throttle from W")
	await _go(race)
	m.call("place_on_line", "p1", 80.0, 30.0)
	await physics_frame
	var d0 := p1.d
	var t0 := now
	var ok: bool = race.call("take_over", "p1")
	await _ticks(1.0)
	var speed := (p1.node as RigidBody3D).linear_velocity.length()
	var moved := p1.d - d0
	var said := _events("control_changed").filter(func(e: Array) -> bool: return e[2] == "p1" and e[3] == "ai")
	_check(ok and p1.controller == "ai" and p1.bot_mark and speed > 25.0 and moved > 25.0 and said.size() == 1
			and not bool(p1.node.get("input_enabled")),
			"a computer driver takes over a human slot mid race and the car keeps racing within a second",
			"%.1f m/s, %.1f m in %.2f s, by %s" % [speed, moved, now - t0, "ai/field.gd" if m.get("ai_field") != null else "line driver"])
	var d1 := p1.d
	await _ticks(4.0)
	_check(p1.d - d1 > 80.0 and not p1.finished, "the bot keeps racing it on", "%.1f m in 4 s" % (p1.d - d1))
	var back: bool = race.call("hand_back", "p1")
	var said2 := _events("control_changed").filter(func(e: Array) -> bool: return e[2] == "p1" and e[3] == "human")
	_check(back and p1.controller == "human" and not p1.bot_mark and bool(p1.node.get("input_enabled")) and said2.size() == 1,
			"the human takes the car back")
	await _end(race)


# --- Save and restore -----------------------------------------------------------------------

func _test_save_restore() -> void:
	var race := await _new_race({"mode": "circuit", "laps": 3, "grid": 4, "seed": 3, "rail_paces": [0.97, 0.93, 0.88],
			"mission": {"id": "t_save", "type": "takedown_targets", "targets": ["vex", "sable"], "laps": 3}})
	var m: Node = race.get("manager")
	var car: RigidBody3D = race.get("car")
	var driver := LineDriver.new(race.get("track"), car)
	driver.pace = 0.92
	await _go(race)
	Events.bus().takedown.emit("p1", "vex", "contact")
	await _until(func() -> bool:
		driver.drive(STEP)
		return float(m.get("clock")) >= 38.0, 60.0)
	var snap: Dictionary = race.call("snapshot")
	var text := JSON.stringify(snap)
	var plain: Variant = JSON.parse_string(text)
	var saved_clock: float = m.get("clock")
	var first := await _record(m, driver, 6.0)
	race.call("restore", plain)
	var p1: RaceCar = m.call("get_car", "p1")
	var back_ok := absf(float(m.get("clock")) - saved_clock) < 0.0001
	var second := await _record(m, driver, 6.0)
	var worst := 0.0
	for id: String in first["d"]:
		worst = maxf(worst, absf(float(first["d"][id]) - float(second["d"][id])))
	var lap_diff := 0.0
	for id: String in first["laps"]:
		var a: Array = first["laps"][id]
		var b: Array = second["laps"][id]
		if a.size() != b.size():
			lap_diff = 99.0
		for i in mini(a.size(), b.size()):
			lap_diff = maxf(lap_diff, absf(float(a[i]) - float(b[i])))
	var mission: Array = m.call("objective_lines")
	_check(plain is Dictionary and back_ok and first["order"] == second["order"] and worst < 2.0 and lap_diff < 0.1
			and absf(float(first["clock"]) - float(second["clock"])) < 0.001 and str(mission[0]).contains("1 / 2")
			and (first["laps"]["vex"] as Array).size() == 1,
			"a race saved mid lap (as plain JSON) and restored continues with the same order and times",
			"order %s, worst distance %.2f m, lap times within %.3f s, %d bytes" % [str(second["order"]), worst, lap_diff, text.length()])
	driver.release()
	await _end(race)


func _record(m: Node, driver: RefCounted, seconds: float) -> Dictionary:
	var laps_before := {}
	for c: RaceCar in m.get("cars"):
		laps_before[c.id] = c.lap_times.size()
	for i in roundi(seconds / STEP):
		driver.call("drive", STEP)
		await physics_frame
	var out := {"order": [], "d": {}, "laps": {}, "clock": m.get("clock")}
	for c: RaceCar in m.call("ranked"):
		out["order"].append(c.id)
		out["d"][c.id] = c.d
		out["laps"][c.id] = c.lap_times.slice(int(laps_before[c.id]))
	return out


# --- Hold and pause ---------------------------------------------------------------------------

func _test_hold_and_pause() -> void:
	var race := await _new_race({"mode": "circuit", "laps": 2, "grid": 2, "rail_paces": [0.6]})
	var m: Node = race.get("manager")
	var car: RigidBody3D = race.get("car")
	await _until(func() -> bool: return m.get("state") == Manager.COUNTDOWN, 5.0)
	var live := car.is_physics_processing() and not car.freeze
	# Someone presses the throttle on the grid: the hold keeps it still.
	Input.action_press(InputSetup.THROTTLE)
	var held_at := car.global_position
	await _ticks(1.5)
	var crept := car.global_position.distance_to(held_at)
	await _go(race)
	await _ticks(0.5)
	var off_line := car.linear_velocity.length()
	Input.action_release(InputSetup.THROTTLE)
	_check(live and crept < 0.05 and off_line > 2.0 and off_line < 12.0,
			"on the grid the car stays a live body (its step runs, not frozen), holds still with the throttle pressed and leaves normally at the green",
			"moved %.3f m on the grid, %.1f m/s 0.5 s after the green" % [crept, off_line])
	m.call("place_on_line", "p1", 200.0, 40.0)
	await _ticks(0.3)
	var v_before := car.linear_velocity
	m.call("pause", true)
	var tree_paused := paused
	await _ticks(1.0)
	m.call("pause", false)
	await physics_frame
	var v_after := car.linear_velocity
	_check(tree_paused and car.is_physics_processing() and (v_after - v_before).length() < 1.0,
			"pause stops the tree (and the engine's physics) and the car carries on at the same speed",
			"%.1f then %.1f m/s" % [v_before.length(), v_after.length()])
	await _end(race)
