extends SceneTree
## Headless race rules test (slice S3). Builds races through the menus' way in
## (race/race.gd Race.start) on the grey track and checks the acceptance list:
## bot laps count; reversing never adds a lap; shortcut refused; Knockout
## removes last place at each leader lap; finish timeout 20 s; recovery 30 m
## back, ghosted 1.5 s; wreck plus reset at most 3.5 s; plus the Track API, the
## json loader, the state order, Time attack, pause, and the display sizes.
## Owner's rule (DESIGN.md "Opponent cars"): in a race scene no car body is a
## primitive mesh, and every car shows the model from the shared loader.
## Final line:
##   RACE PASS <n> checks     (exit 0)
##   RACE FAIL <reason>       (exit 1)
## Run: godot --headless --path <project> --script res://games/unleashed/tests/race_test.gd
##
## Runs faster than real time with the game's own 1/60 s physics step; every
## time below is simulated seconds.

const Race := preload("res://games/unleashed/race/race.gd")
const Manager := preload("res://games/unleashed/race/race_manager.gd")
const RaceCar := preload("res://games/unleashed/race/race_car.gd")
const LineDriver := preload("res://games/unleashed/race/line_driver.gd")
const CarModel := preload("res://games/unleashed/race/car_model.gd")
const TrackLoader := preload("res://games/unleashed/track/track_loader.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const RenderProfile := preload("res://games/unleashed/render/render_profile.gd")
const GraphicsApply := preload("res://games/unleashed/settings/graphics_apply.gd")
const Roster := preload("res://games/unleashed/roster/roster.gd")
const STEP := 1.0 / 60.0
const SPEED_UP := 8

var checks := 0
var failed := ""
var now := 0.0
var log: Array = []
var states: Array = []


func _initialize() -> void:
	Engine.physics_ticks_per_second = 60 * SPEED_UP
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = 64
	InputSetup.ensure_actions()
	var bus := Events.bus()
	bus.race_state.connect(func(s: String) -> void: states.append(s); log.append(["race_state", now, s]))
	bus.lap.connect(func(c: String, n: int, t: float) -> void: log.append(["lap", now, c, n, t]))
	bus.position_changed.connect(func(c: String, p: int) -> void: log.append(["position_changed", now, c, p]))
	bus.knockout_warning.connect(func(c: String) -> void: log.append(["knockout_warning", now, c]))
	bus.eliminated.connect(func(c: String) -> void: log.append(["eliminated", now, c]))
	bus.finished.connect(func(c: String, p: int, t: float) -> void: log.append(["finished", now, c, p, t]))
	bus.respawned.connect(func(c: String) -> void: log.append(["respawned", now, c]))
	_run.call_deferred()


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
	Events.reset()
	if failed.is_empty():
		print("RACE PASS %d checks" % checks)
		quit(0)
	else:
		print("RACE FAIL %s" % failed)
		quit(1)


func _events(kind: String, car: String = "") -> Array:
	var out: Array = []
	for e: Array in log:
		# "player" is another name for the first human slot "p1".
		if e[0] == kind and (car.is_empty() or (e.size() > 2 and (e[2] == car or (car == "player" and e[2] == "p1")))):
			out.append(e)
	return out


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
	states.clear()
	var race: Node = Race.start(config)
	root.add_child(race)
	await physics_frame
	return race


func _end(race: Node) -> void:
	race.queue_free()
	await physics_frame
	await physics_frame


func _go(race: Node) -> bool:
	var m: Node = race.get("manager")
	return await _until(func() -> bool: return m.get("state") == Manager.RACING, 10.0)


## Moves the frozen player car along the centre line from race distance a to b, step metres a tick.
func _slide_player(m: Node, a: float, b: float, step: float) -> void:
	var player: RaceCar = m.get("player")
	var track: Node3D = m.get("track")
	var length: float = track.get("length")
	player.freeze(true)
	var d := a
	var dir := signf(b - a)
	while (b - d) * dir > 0.0:
		d = d + step * dir
		if (b - d) * dir < 0.0:
			d = b
		var s := fposmod(d, length)
		var t: Vector3 = track.call("tangent_at", s)
		var pos: Vector3 = track.call("point_at", s) + Vector3.UP * player.ride_height()
		# Always facing along the track: only the direction of travel changes.
		player.place(Transform3D(Basis.looking_at(t, Vector3.UP), pos), 0.0)
		await physics_frame


func _run() -> void:
	await _test_track_api()
	if failed.is_empty():
		await _test_circuit()
	if failed.is_empty():
		await _test_reverse_and_shortcut()
	if failed.is_empty():
		await _test_recovery()
	if failed.is_empty():
		await _test_finish_timeout()
	if failed.is_empty():
		await _test_knockout()
	if failed.is_empty():
		await _test_time_attack()
	if failed.is_empty():
		await _test_saltline()
	if failed.is_empty():
		await _test_field()
	if failed.is_empty():
		await _test_intro_and_slow_motion()
	if failed.is_empty():
		await _test_tiers()
	_finish()


# --- Track API ------------------------------------------------------------------

func _test_track_api() -> void:
	var track: Node3D = TrackLoader.load_track("grey")
	root.add_child(track)
	await physics_frame
	var length: float = track.get("length")
	var walked: PackedFloat32Array = track.get("distances")
	var centre: Array = track.get("centre")
	var biggest := 0.0
	var smallest := INF
	for i in centre.size():
		var a: Array = centre[i]
		var b: Array = centre[(i + 1) % centre.size()]
		var gap := Vector3(a[0], a[1], a[2]).distance_to(Vector3(b[0], b[1], b[2]))
		biggest = maxf(biggest, gap)
		smallest = minf(smallest, gap)
	_check(length > 1000.0 and walked.size() > 100 and absf(centre.size() * 2.0 - length) <= 2.0 and smallest > 1.9
			and biggest < 2.05 and (centre[0] as Array).size() == 4,
			"the grey track keeps its length and exposes its centre every 2 m as [x, y, z, width]",
			"length %.1f m, %d samples, spacing %.3f to %.3f m" % [length, centre.size(), smallest, biggest])
	var worst := 0.0
	var worst_hint := 0.0
	var unit := true
	for k in 200:
		var s := length * k / 200.0 + 0.37
		var p: Vector3 = track.call("point_at", s)
		var off: Vector3 = track.call("left_at", s) * (5.0 if k % 2 == 0 else -5.0)
		var back: float = track.call("nearest_s", p + off, -1.0)
		var back_hint: float = track.call("nearest_s", p + off, fposmod(s - 3.0, length))
		worst = maxf(worst, absf(wrapf(back - s, -length * 0.5, length * 0.5)))
		worst_hint = maxf(worst_hint, absf(wrapf(back_hint - s, -length * 0.5, length * 0.5)))
		unit = unit and absf((track.call("tangent_at", s) as Vector3).length() - 1.0) < 0.001
	_check(worst < 0.3 and worst_hint < 0.3 and unit and absf(float(track.call("width_at", 50.0)) - 16.0) < 0.01,
			"nearest_s finds point_at's s again, with and without a hint; tangents are unit; width is 16 m",
			"worst %.3f m, with hint %.3f m" % [worst, worst_hint])
	var hairpin := 0.0
	var straight := 0.0
	var wide := 0.0
	for sec: Array in track.get("sections"):
		if sec[0] == "hairpin":
			hairpin = (sec[1] + sec[2]) * 0.5
		if sec[0] == "start straight":
			straight = (sec[1] + sec[2]) * 0.5
	for k in 400:
		wide = maxf(wide, absf(float(track.call("race_offset_at", length * k / 400.0))))
	var v_hair: float = track.call("speed_at", hairpin)
	var v_str: float = track.call("speed_at", straight)
	_check(v_hair < 22.0 and v_str > 50.0 and wide > 2.0 and wide < 8.0,
			"the speed profile is slow in the hairpin and fast on the straight; the racing line stays on the road",
			"%.1f and %.1f m/s, line up to %.1f m from centre" % [v_hair, v_str, wide])
	var spawn_ok := true
	var spread := INF
	for i in 12:
		var t: Transform3D = track.call("spawn", i)
		var s: float = track.call("nearest_s", t.origin, -1.0)
		var lat: float = track.call("lateral_at", t.origin, s)
		spawn_ok = spawn_ok and s > length - 70.0 and absf(lat) < 6.0 and (-t.basis.z).dot(track.call("tangent_at", s)) > 0.99
		for j in i:
			spread = minf(spread, t.origin.distance_to((track.call("spawn", j) as Transform3D).origin))
	_check(spawn_ok and spread > 3.0, "spawn(0..11) are twelve grid places behind the line, on the road, facing along it",
			"closest two %.1f m apart" % spread)
	var jump_s: float = track.get("jump_s")
	var top: Vector3 = track.call("point_at", jump_s + 24.0)
	_check(absf(float(track.call("surface_height", top)) - 1.6) < 0.01 and bool(track.call("in_bounds", top))
			and not bool(track.call("in_bounds", Vector3(5000, 0, 0))) and (track.get("gate_s") as Array).size() == 2
			and (track.get("checkpoint_s") as Array)[0] == 0.0,
			"surface_height has the jump, in_bounds, two Supply Gates and checkpoint 0 on the start line")
	# track.json round trip through the loader.
	DirAccess.make_dir_recursive_absolute("user://race_test")
	var path := "user://race_test/track.json"
	var saved: int = TrackLoader.save_json(track, path)
	var loaded: Node3D = TrackLoader.load_track(path)
	var same := saved == OK and loaded != null
	var drift := 0.0
	if same:
		root.add_child(loaded)
		same = absf(float(loaded.get("length")) - length) < 0.01
		var cps_a: Array = loaded.get("checkpoint_s")
		var cps_b: Array = track.get("checkpoint_s")
		same = same and cps_a.size() == cps_b.size()
		for i in mini(cps_a.size(), cps_b.size()):
			drift = maxf(drift, absf(float(cps_a[i]) - float(cps_b[i])))
		for k in 50:
			var s := length * k / 50.0 + 1.1
			drift = maxf(drift, (loaded.call("point_at", s) as Vector3).distance_to(track.call("point_at", s)))
			drift = maxf(drift, absf(float(loaded.call("speed_at", s)) - float(track.call("speed_at", s))) * 0.1)
			drift = maxf(drift, absf(float(loaded.call("race_offset_at", s)) - float(track.call("race_offset_at", s))))
		for i in 12:
			drift = maxf(drift, (loaded.call("spawn", i) as Transform3D).origin.distance_to((track.call("spawn", i) as Transform3D).origin))
			drift = maxf(drift, ((loaded.call("spawn", i) as Transform3D).basis.z - (track.call("spawn", i) as Transform3D).basis.z).length())
		loaded.queue_free()
	_check(same and drift < 0.05, "a track.json written from the grey track loads back with the same API answers",
			"largest difference %.4f" % drift)
	track.queue_free()
	await physics_frame


# --- Circuit: states, bot laps, places, display, results -----------------------------

func _test_circuit() -> void:
	var race := await _new_race({"mode": "circuit", "laps": 1, "grid": 4, "difficulty": "pro", "rail_paces": [0.95, 0.9, 0.85]})
	var m: Node = race.get("manager")
	var car: RigidBody3D = race.get("car")
	await _until(func() -> bool: return m.get("state") == Manager.COUNTDOWN, 5.0)
	var t_count := now
	var held := car.global_position
	await _go(race)
	var countdown := now - t_count
	var moved := car.global_position.distance_to(held)
	_check(states.slice(0, 4) == [Manager.LOADING, Manager.GRID, Manager.COUNTDOWN, Manager.RACING]
			and absf(countdown - 3.0) < 0.05 and moved < 0.05,
			"a race runs Loading, Grid, Countdown (3 s), Racing and holds the cars still on the grid",
			"%s, countdown %.2f s, player moved %.3f m" % [str(states.slice(0, 4)), countdown, moved])
	var prim := []
	var model_ok := true
	for c: RaceCar in m.get("cars"):
		if CarModel.has_primitive(c.node):
			prim.append(c.id)
		var body := c.node.get_node_or_null("Body")
		model_ok = model_ok and body != null and (body.get_child_count() > 0)
		if c.controller == "rail":
			# Rail cars come from the shared loader (race/car_model.gd, S12's car_look.gd when present).
			var from := [CarModel.FALLBACK_MODEL]
			for role: String in ["camera", "near", "far"]:
				from.append(CarModel.model_path(c.car_model, role))
			model_ok = model_ok and body != null and from.has(str(body.get_meta("model_path", "")))
	_check(prim.is_empty() and model_ok, "no car in the race scene is drawn from primitive meshes; every car shows the shared model",
			"primitive bodies: %s" % str(prim))
	var hud: Node = race.get("hud")
	await _ticks(0.5)
	var text_dp: float = hud.call("smallest_text_dp")
	var target_dp: float = hud.call("smallest_target_dp")
	_check(text_dp >= 12.0 and target_dp >= 48.0 and hud.get("charge_slot") != null,
			"the race display has no text under 12 dp, buttons of 48 dp or more and the Charge meter's place",
			"text %.1f dp, buttons %.1f dp, meter %s" % [text_dp, target_dp, "added" if hud.get("charge_meter") != null else "slot only"])
	var driver := LineDriver.new(race.get("track"), car)
	driver.pace = 0.9
	var done := await _until(func() -> bool:
		driver.drive(STEP)
		return m.get("state") == Manager.RESULTS, 120.0)
	driver.release()
	var bots_ok := true
	var bot_detail := []
	for c: RaceCar in m.get("cars"):
		if c.is_player:
			continue
		var laps := _events("lap", c.id)
		var fin := _events("finished", c.id)
		bots_ok = bots_ok and laps.size() == 1 and int(laps[0][3]) == 1 and float(laps[0][4]) > 20.0 and fin.size() == 1
		bot_detail.append("%s %s" % [c.id, ("%.1f s" % float(laps[0][4])) if laps.size() > 0 else "no lap"])
	_check(done and bots_ok, "bot laps count: every rail car completes its lap with a time and finishes",
			", ".join(bot_detail))
	var res: Dictionary = m.get("results")
	var places := []
	for r: Dictionary in res.get("rows", []):
		places.append(int(r["place"]))
	var player_fin := _events("finished", "player")
	_check(places == [1, 2, 3, 4] and player_fin.size() == 1 and _events("position_changed").size() >= 4
			and states.has(Manager.FINISHING) and states[-1] == Manager.RESULTS and int(res.get("place", 0)) == int(player_fin[0][3])
			and (res.get("stars", []) as Array).size() == 3,
			"the player finishes, places are 1 to 4, Finishing then Results, with stars",
			"player %s in %.1f s, %d position changes" % [str(res.get("place")), float(res.get("time", -1.0)), _events("position_changed").size()])
	var screen: Node = race.get("results_screen")
	var r_text: float = screen.call("smallest_text_dp")
	var r_target: float = screen.call("smallest_target_dp")
	var choice := [""]
	race.connect("dismissed", func(c: String, _r: Dictionary) -> void: choice[0] = c)
	(screen.get("buttons")["next"] as Button).pressed.emit()
	_check(bool(screen.get("visible")) and r_text >= 12.0 and r_target >= 48.0 and choice[0] == "next",
			"the results screen shows, keeps text at 12 dp and buttons at 48 dp or more, and Next dismisses it",
			"text %.1f dp, buttons %.1f dp, chose '%s'" % [r_text, r_target, choice[0]])
	await _end(race)


# --- Reversing and shortcuts ----------------------------------------------------------

func _test_reverse_and_shortcut() -> void:
	var race := await _new_race({"mode": "circuit", "laps": 3, "grid": 2, "rail_paces": [0.5]})
	var m: Node = race.get("manager")
	await _go(race)
	var player: RaceCar = m.get("player")
	var length: float = (m.get("track") as Node3D).get("length")
	var start_d := player.d
	await _slide_player(m, start_d, 30.0, 1.0)
	var after_line := player.passed
	var warned := [false]
	var watch := func() -> void: warned[0] = warned[0] or player.wrong_way
	physics_frame.connect(watch)
	await _slide_player(m, 30.0, -150.0, 1.0)
	await _slide_player(m, -150.0, 30.0, 1.0)
	_check(after_line == 1 and player.laps_done == 0 and warned[0] and _events("lap", "player").is_empty(),
			"backing over the line and crossing it again adds no lap, and shows the wrong way warning",
			"marks passed %d, laps %d" % [player.passed, player.laps_done])
	await _slide_player(m, 30.0, 30.0 - length, 1.0)
	physics_frame.disconnect(watch)
	await _slide_player(m, 30.0 - length, 60.0, 1.0)
	_check(player.laps_done == 0 and _events("lap", "player").is_empty() and player.passed == 1,
			"a whole lap driven backwards then forwards to the line again never adds a lap",
			"laps %d, marks passed %d" % [player.laps_done, player.passed])
	await _slide_player(m, 60.0, length + 60.0, 1.0)
	_check(player.laps_done == 1 and _events("lap", "player").size() == 1,
			"one honest lap forwards after that counts as lap 1", "laps %d" % player.laps_done)
	# Shortcut: jump 300 m on in one step.
	var before := player.passed
	var refused_before: int = m.get("refused_shortcuts")
	await _slide_player(m, length + 60.0, length + 140.0, 1.0)
	var good_d := player.d
	var track: Node3D = m.get("track")
	var far := length + 440.0
	var t: Vector3 = track.call("tangent_at", far)
	player.place(Transform3D(Basis.looking_at(t, Vector3.UP), (track.call("point_at", far) as Vector3) + Vector3.UP * player.ride_height()), 0.0)
	await _ticks(0.1)
	var back: float = track.call("nearest_s", player.position(), -1.0)
	var off := absf(wrapf(back - fposmod(good_d, length), -length * 0.5, length * 0.5))
	_check(int(m.get("refused_shortcuts")) == refused_before + 1 and player.passed == before and off < 3.0
			and _events("respawned", "player").size() >= 1,
			"a 300 m shortcut is refused: no checkpoint counts and the car is put back where it left the line",
			"marks %d -> %d, put back %.1f m from where it left" % [before, player.passed, off])
	await _end(race)


# --- Wreck and recovery -------------------------------------------------------------------

func _test_recovery() -> void:
	var race := await _new_race({"mode": "circuit", "laps": 3, "grid": 2, "rail_paces": [0.6]})
	var m: Node = race.get("manager")
	var car: RigidBody3D = race.get("car")
	var track: Node3D = m.get("track")
	var length: float = track.get("length")
	await _go(race)
	var player: RaceCar = m.get("player")
	m.call("place_on_line", "player", 60.0, float(track.call("speed_at", 60.0)) * 0.8)
	var driver := LineDriver.new(track, car)
	for i in roundi(1.5 / STEP):
		driver.drive(STEP)
		await physics_frame
	# Pause holds everything and gives the speed back.
	var speed_before := car.linear_velocity.length()
	var clock_before: float = m.get("clock")
	var rail: RaceCar = (m.get("cars") as Array)[0]
	var rail_pos := rail.position()
	m.call("pause", true)
	await _ticks(1.0)
	var held: bool = absf(float(m.get("clock")) - clock_before) < 0.001 and rail.position().distance_to(rail_pos) < 0.001 \
			and m.get("state") == Manager.PAUSED
	m.call("pause", false)
	await physics_frame
	_check(held and m.get("state") == Manager.RACING and absf(car.linear_velocity.length() - speed_before) < 1.0,
			"pause stops the clock and the cars, and resuming gives the car its speed back",
			"speed %.1f then %.1f m/s" % [speed_before, car.linear_velocity.length()])
	var wreck_d := player.d
	var wreck_t := now
	driver.release()
	log.clear()
	Events.bus().wreck.emit("player", car.global_position, 25.0)
	await physics_frame
	var in_respawn: bool = m.get("state") == Manager.RESPAWN
	await _until(func() -> bool: return not _events("respawned", "player").is_empty(), 3.0)
	var hold := now - wreck_t
	var s_after: float = track.call("nearest_s", car.global_position, -1.0)
	var back := wrapf(fposmod(wreck_d, length) - s_after, -length * 0.5, length * 0.5)
	var line_speed: float = track.call("speed_at", s_after)
	var speed := car.linear_velocity.length()
	var lateral: float = float(track.call("lateral_at", car.global_position, s_after)) - float(track.call("race_offset_at", s_after))
	_check(in_respawn and absf(hold - 1.5) < 0.05 and absf(back - 30.0) < 2.5 and absf(speed / line_speed - 0.6) < 0.08
			and absf(lateral) < 1.0 and m.get("state") == Manager.RACING,
			"a wreck puts the car 30 m back on the racing line at 60% of its speed after the 1.5 s crash hold",
			"held %.2f s, %.1f m back, %.1f of %.1f m/s, %.2f m off the line" % [hold, back, speed, line_speed, lateral])
	var t_ghost := now
	var ghost_mid := [true]
	var ghost_flags := func() -> void:
		if now - t_ghost < 1.4:
			ghost_mid[0] = ghost_mid[0] and (car.collision_layer & 2) == 0 and player.is_ghost()
	physics_frame.connect(ghost_flags)
	var back_at := [-1.0]
	await _until(func() -> bool:
		driver.drive(STEP)
		if back_at[0] < 0.0 and player.d >= wreck_d:
			back_at[0] = now
		return now - t_ghost > 1.6 and back_at[0] > 0.0, 8.0)
	physics_frame.disconnect(ghost_flags)
	_check(ghost_mid[0] and (car.collision_layer & 2) != 0 and not player.is_ghost(),
			"the car is ghosted (no car collisions) for 1.5 s after it is put back, then solid again")
	var cost: float = back_at[0] - wreck_t
	_check(back_at[0] > 0.0 and cost <= 3.5, "wreck plus reset costs at most 3.5 s (back where it wrecked)",
			"%.2f s" % cost)
	# Manual reset: straight away, 30 m back.
	log.clear()
	var furthest := [player.d]
	var t_press := now
	var press := InputEventAction.new()
	press.action = InputSetup.RESET
	press.pressed = true
	Input.parse_input_event(press)
	await _until(func() -> bool:
		if _events("respawned", "player").is_empty():
			furthest[0] = maxf(furthest[0], player.d)
			return false
		return true, 1.0)
	var lag := now - t_press
	var release := InputEventAction.new()
	release.action = InputSetup.RESET
	release.pressed = false
	Input.parse_input_event(release)
	await physics_frame
	var moved_back: float = furthest[0] - player.d
	_check(_events("respawned", "player").size() == 1 and absf(moved_back - 30.0) < 3.0 and player.is_ghost() and lag < 0.2,
			"the Reset button puts the car back 30 m at once, ghosted", "%.1f m back, %.2f s after the press" % [moved_back, lag])
	driver.release()
	await _end(race)


# --- Finish timeout ---------------------------------------------------------------------

func _test_finish_timeout() -> void:
	var race := await _new_race({"mode": "circuit", "laps": 1, "grid": 3, "rail_paces": [1.0, 0.0]})
	var m: Node = race.get("manager")
	var length: float = (m.get("track") as Node3D).get("length")
	await _go(race)
	var player: RaceCar = m.get("player")
	await _slide_player(m, player.d, length + 10.0, 1.2)
	var fin := _events("finished", "player")
	var t_fin: float = fin[0][1] if fin.size() > 0 else -1.0
	await _until(func() -> bool: return m.get("state") == Manager.RESULTS, 30.0)
	var wait := now - t_fin
	var res: Dictionary = m.get("results")
	var rows: Array = res.get("rows", [])
	var stalled: Dictionary = rows[-1] if rows.size() == 3 else {}
	var stalled_fin := _events("finished", str(stalled.get("id", "?")))
	_check(t_fin > 0.0 and absf(wait - 20.0) < 0.1 and int(res.get("place", 0)) == 1 and not bool(stalled.get("finished", true))
			and stalled_fin.size() == 1 and float(stalled_fin[0][4]) < 0.0 and _events("finished", str((rows[1] as Dictionary)["id"])).size() == 1,
			"after the player finishes the others get 20 s, then the rest are placed by distance and the results show",
			"results %.2f s after the player's finish; %s placed %d without a time" % [wait, str(stalled.get("id")), int(stalled.get("place", 0))])
	await _end(race)


# --- Knockout -------------------------------------------------------------------------

func _test_knockout() -> void:
	var paces := [0.98, 0.94, 0.9, 0.86, 0.82]
	var race := await _new_race({"mode": "knockout", "difficulty": "pro", "rail_paces": paces, "player_slot": 0})
	var m: Node = race.get("manager")
	_check((m.get("cars") as Array).size() == 6 and int(m.get("laps")) == 5,
			"Knockout runs 6 cars over 5 laps", "%d cars, %d laps" % [(m.get("cars") as Array).size(), int(m.get("laps"))])
	await _go(race)
	(m.get("player") as RaceCar).freeze(true)
	var saw_eliminated := [false]
	var watch := func() -> void: saw_eliminated[0] = saw_eliminated[0] or m.get("state") == Manager.ELIMINATED
	physics_frame.connect(watch)
	var done := await _until(func() -> bool: return m.get("state") == Manager.RESULTS, 260.0)
	physics_frame.disconnect(watch)
	var cars: Array = m.get("cars")
	var want_order := ["p1", cars[5].id, cars[4].id, cars[3].id, cars[2].id]
	var outs := _events("eliminated")
	var got_order := []
	var timing_ok := true
	var details := []
	for k in outs.size():
		var e: Array = outs[k]
		got_order.append(e[2])
		# Same step as the leader's lap k + 1.
		var leader_lap := false
		for l: Array in _events("lap"):
			if int(l[3]) == k + 1 and absf(float(l[1]) - float(e[1])) < 0.001:
				leader_lap = true
		var warn := -1.0
		for w: Array in _events("knockout_warning", e[2]):
			if float(w[1]) <= float(e[1]):
				warn = float(e[1]) - float(w[1])
		timing_ok = timing_ok and leader_lap and warn > 2.5 and warn < 3.5
		details.append("%s out at %.1f s, warned %.2f s before" % [e[2], float(e[1]), warn])
	var res: Dictionary = m.get("results")
	var rows: Array = res.get("rows", [])
	_check(done and got_order == want_order and timing_ok, "Knockout removes last place at each leader lap, warned about 3 s before",
			"; ".join(details))
	_check(rows.size() == 6 and (rows[0] as Dictionary)["id"] == cars[1].id and int(res.get("place", 0)) == 6
			and saw_eliminated[0] and states.has(Manager.SPECTATE) and _events("finished", cars[1].id).size() == 1,
			"the last car left wins; the player, out first, is placed 6th after Eliminated and Spectate",
			"winner %s, player %s" % [str((rows[0] as Dictionary).get("id")) if rows.size() > 0 else "-", str(res.get("place"))])
	await _end(race)


# --- Time attack ------------------------------------------------------------------------

func _test_time_attack() -> void:
	var race := await _new_race({"mode": "time_attack", "laps": 7})
	var m: Node = race.get("manager")
	var car: RigidBody3D = race.get("car")
	await _go(race)
	var charge_ok := true
	var charge_text := "car has no charge value"
	if "charge" in car:
		charge_ok = float(car.get("charge")) >= 0.99
		charge_text = "charge %.2f cells" % float(car.get("charge"))
	_check((m.get("cars") as Array).size() == 1 and int(m.get("laps")) == 3 and not bool(m.get("gadgets_enabled")) and charge_ok,
			"Time attack is solo, 3 laps, no gadgets, and starts with 1 Charge cell", charge_text)
	var player: RaceCar = m.get("player")
	var length: float = (m.get("track") as Node3D).get("length")
	await _slide_player(m, player.d, length * 3.0 + 10.0, 1.0)
	await _until(func() -> bool: return m.get("state") == Manager.RESULTS, 5.0)
	var res: Dictionary = m.get("results")
	var laps := _events("lap", "player")
	_check(m.get("state") == Manager.RESULTS and laps.size() == 3 and str(res.get("medal", "")) == "unleashed"
			and (res.get("medal_times", {}) as Dictionary).size() == 4 and float(res.get("best_lap", -1.0)) > 0.0,
			"Time attack ends after 3 laps with a medal against the track's medal times",
			"%.2f s, %s" % [float(res.get("time", -1.0)), str(res.get("medal_times", {}))])
	await _end(race)


# --- Saltline (the first real track) -------------------------------------------------------

func _test_saltline() -> void:
	var race := await _new_race({"mode": "circuit", "laps": 1, "grid": 3, "track": "saltline", "rail_paces": [1.0, 0.95]})
	var m: Node = race.get("manager")
	var track: Node3D = m.get("track")
	var spawns := 0
	for i in 12:
		var t: Transform3D = track.call("spawn", i)
		var s: float = track.call("nearest_s", t.origin, -1.0)
		if absf(float(track.call("lateral_at", t.origin, s))) < 8.0:
			spawns += 1
	await _go(race)
	var vex: RaceCar = m.call("get_car", "vex")
	var done := await _until(func() -> bool: return not _events("lap", "vex").is_empty(), 150.0)
	var laps := _events("lap", "vex")
	_check(str(track.get("track_id")) == "saltline" and track.get_child_count() > 0 and spawns == 12
			and (track.get("gate_s") as Array).size() == 4 and done and int(laps[0][3]) == 1 and float(laps[0][4]) > 30.0,
			"a Circuit race on Saltline (12 grid places, 4 gates, its scene) counts a lap",
			"%s, lap %s" % [str(track.get_meta("scene_path", "no scene")), ("%.1f s" % float(laps[0][4])) if laps.size() > 0 else "none"])
	await _end(race)


# --- The field, skills, the pre race sequence, slow motion, tiers ------------------

## A race with no slot list: computer drivers in roster cars chosen by the event
## rules, a spread of models, the Rival at the cap; the phone field's physics
## budget; skill runners by the event's skills rule.
func _test_field() -> void:
	var race := await _new_race({"mode": "circuit", "laps": 1, "grid": 12, "player_car": "arc", "level_cap": "rare",
			"rival": "vex", "seed": 2})
	var m: Node = race.get("manager")
	var r: RefCounted = Roster.shared()
	var ai := 0
	var counts := {}
	var levels_ok := true
	var rival_ok := false
	for c: RaceCar in m.get("cars"):
		if c.is_player:
			continue
		if c.controller == "ai" and c.is_physics_car():
			ai += 1
		counts[c.car_model] = int(counts.get(c.car_model, 0)) + 1
		var lvl := str(r.call("level_of", c.car_model)) if bool(r.call("has_car", c.car_model)) else "none"
		levels_ok = levels_ok and lvl in ["rare", "common"]
		if c.id == "vex":
			var d: Object = (race.get("ai_field") as Node).call("get_driver", "vex")
			rival_ok = lvl == "rare" and d != null and bool(d.get("is_rival"))
	var most := 0
	for k: String in counts:
		most = maxi(most, int(counts[k]))
	_check(ai == 11 and levels_ok and counts.size() >= 4 and most <= 3 and rival_ok,
			"with no slot list the field is 11 computer drivers in Rare and Common roster cars, at most 3 of a model, the Rival at the cap",
			"%d drivers, models %s, rival %s" % [ai, str(counts), str(rival_ok)])
	await _end(race)
	var budgets := []
	for t: String in ["low", "medium"]:
		race = await _new_race({"mode": "circuit", "laps": 1, "grid": 6, "phone": true, "tier": t, "seed": 2})
		budgets.append(int((race.get("ai_field") as Node).get("max_full_physics")))
		await _end(race)
	race = await _new_race({"mode": "circuit", "laps": 1, "grid": 3, "seed": 2})
	budgets.append(int((race.get("ai_field") as Node).get("max_full_physics")))
	var kind := str(((race.get("manager") as Node).get("cars") as Array)[0].controller)
	await _end(race)
	_check(budgets == [2, 3, -1] and kind == "ai",
			"opponents are computer drivers by default; a phone keeps 2 (Low) or 3 on physics, the rest on rails; elsewhere no limit",
			"%s, first car %s" % [str(budgets), kind])
	# Skills: the player's at the profile's ranks (here the test key), held at Rank I when capped, off when off.
	var modes := []
	for cfg: Dictionary in [{"skills": "on", "skill_ranks": {"phase_step": 3}}, {"skills": "capped", "skill_ranks": {"phase_step": 3}},
			{"skills": "off"}]:
		var c2 := {"mode": "circuit", "laps": 1, "grid": 3, "player_car": "mantis", "level_cap": "epic", "seed": 2}
		c2.merge(cfg, true)
		race = await _new_race(c2)
		var me: Node = race.get("car")
		var runner: Node = me.get_node_or_null("Skills")
		var opp := 0
		for c: RaceCar in (race.get("manager") as Node).get("cars"):
			if not c.is_player and c.skill_runner() != null:
				opp += 1
		modes.append([str(runner.get("mode")) if runner != null else "none",
				int(runner.call("rank_of", "phase_step")) if runner != null else 0, opp])
		await _end(race)
	_check(modes[0][0] == "on" and modes[0][1] == 3 and modes[1][0] == "capped" and modes[1][1] == 1 and modes[2][0] == "off"
			and int(modes[0][2]) >= 1,
			"skill runners: the player's at its own rank, Rank I when capped, switched off when off; opponents with skills get theirs",
			str(modes))


## The pre race sequence holds the grid (no countdown, display hidden) until it
## ends or is skipped; the crash camera's slow motion is always put back.
func _test_intro_and_slow_motion() -> void:
	var race := await _new_race({"mode": "circuit", "laps": 1, "grid": 3, "seed": 4, "intro": true})
	var m: Node = race.get("manager")
	var hud: CanvasLayer = race.get("hud")
	await _ticks(2.5)
	var held: bool = m.get("state") == Manager.GRID and race.get("intro") != null and not hud.visible
	_check(held, "the countdown does not start while the pre race sequence holds the grid (display hidden)",
			"state %s, sequence %s, display %s" % [m.get("state"), str(race.get("intro") != null), str(hud.visible)])
	var t0 := now
	var skipped: bool = race.call("skip_intro")
	await _ticks(0.2)
	var started := await _until(func() -> bool: return m.get("state") == Manager.COUNTDOWN, 4.0)
	_check(skipped and started and race.get("intro") == null and hud.visible and now - t0 >= 0.95,
			"skipping the sequence releases the grid: the display returns and the countdown follows a grid second later",
			"skip %s, countdown %s after %.2f s, display %s" % [str(skipped), str(started), now - t0, str(hud.visible)])
	await _end(race)
	var base := Engine.time_scale
	race = await _new_race({"mode": "circuit", "laps": 1, "grid": 2, "seed": 4, "rail_paces": [0.5], "slow_motion": true})
	m = race.get("manager")
	await _go(race)
	var car: Node3D = race.get("car")
	Events.bus().wreck.emit("p1", car.global_position, 25.0)
	await process_frame
	var slowed: bool = race.call("slow_motion_on")
	var slow_scale := Engine.time_scale
	m.call("pause", true)
	await process_frame
	var after_pause := Engine.time_scale
	m.call("pause", false)
	await _ticks(2.0)
	Events.bus().wreck.emit("p1", car.global_position, 25.0)
	await process_frame
	var ended := await _until(func() -> bool: return not bool(race.call("slow_motion_on")), 40.0)
	var after_scene := Engine.time_scale
	await _ticks(2.0)
	Events.bus().wreck.emit("p1", car.global_position, 25.0)
	await process_frame
	var slowed_again: bool = race.call("slow_motion_on")
	await _end(race)
	var after_leave := Engine.time_scale
	_check(slowed and slow_scale < base - 0.01 and absf(after_pause - base) < 0.001 and ended and absf(after_scene - base) < 0.001
			and slowed_again and absf(after_leave - base) < 0.001,
			"the player's wreck plays in slow motion, and the time scale is back after the scene, on pause and on leaving",
			"slow %.2f (%s), after pause %.2f, after scene %.2f (%s), again %s, after leaving %.2f, base %.2f" % [slow_scale,
			str(slowed), after_pause, after_scene, str(ended), str(slowed_again), after_leave, base])


## Saltline at each tier: the place's light (a WorldEnvironment and sun), a
## contact shadow under every car, the sun shadow patch on the phone tiers only,
## and nothing of the race left once it is freed.
func _test_tiers() -> void:
	var rows := []
	var ok := true
	for t: String in ["low", "medium", "high"]:
		var race := await _new_race({"mode": "circuit", "laps": 1, "grid": 3, "track": "saltline", "seed": 4, "tier": t,
				"graphics": {"gfx_preset": t}})
		var envs := race.find_children("*", "WorldEnvironment", true, false).size()
		var cars: Array = (race.get("manager") as Node).get("cars")
		var contact := 0
		for c: RaceCar in cars:
			if c.node.get_node_or_null("ContactShadow") != null:
				contact += 1
		var patches := race.find_children("CarSunShadow_*", "", true, false).size()
		var p: Dictionary = race.get("profile")
		var want_patches := cars.size() if t in ["low", "medium"] else 0
		var lit := race.get("place_light") != null and race.get("sun") != null
		var row_ok := envs >= 1 and lit and contact == cars.size() and patches == want_patches and str(p.get("tier", t)) == t
		ok = ok and row_ok
		rows.append("%s: %d env, light %s, %d/%d contact, %d sun patches, profile %s" % [t, envs, str(lit), contact, cars.size(),
				patches, str(p.get("tier", "?"))])
		var id := race.get_instance_id()
		await _end(race)
		ok = ok and not is_instance_id_valid(id) and GraphicsApply.scene() == null \
				and root.find_children("AutoResolution", "", true, false).is_empty() \
				and root.find_children("RtReflections", "", true, false).is_empty() \
				and root.find_children("CarSunShadow_*", "", true, false).is_empty()
	_check(ok, "Saltline at Low, Medium and High: the place's light, a contact shadow under every car, sun shadow patches on the phone tiers, nothing left after the race",
			"; ".join(rows))
