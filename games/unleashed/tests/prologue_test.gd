extends SceneTree
## The borrowed night (prologue/): the words, the flow, the teaching, the
## skips, saving and resuming, reduced motion, and a scripted player (bot)
## that plays the opening from first launch to the start of chapter 1,
## mission 1: once winning, once coming last, once skipping.
## Final line:  PROLOGUE PASS <n> checks  |  PROLOGUE FAIL <reason>
## Run: godot --headless --path <project> --script res://games/unleashed/tests/prologue_test.gd
## Time runs SPEED_UP times faster than real time; every time below is game seconds.

const Prologue := preload("res://games/unleashed/prologue/prologue.gd")
const Progress := preload("res://games/unleashed/prologue/progress.gd")
const Coach := preload("res://games/unleashed/prologue/coach.gd")
const Cinema := preload("res://games/unleashed/prologue/cinema.gd")
const Devices := preload("res://games/unleashed/prologue/devices.gd")
const Story := preload("res://games/unleashed/story/story.gd")
const Autopilot := preload("res://games/unleashed/tests/autopilot.gd")
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const Race := preload("res://games/unleashed/race/race.gd")
const Overlay := preload("res://games/unleashed/prologue/overlay.gd")
const SIZES := [Vector2i(915, 412), Vector2i(1280, 800), Vector2i(1600, 900), Vector2i(2560, 1080)]
const SPEED_UP := 6

var checks := 0
var failed := ""


func _initialize() -> void:
	Engine.physics_ticks_per_second = 60 * SPEED_UP
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = 64
	InputSetup.ensure_actions()
	_run.call_deferred()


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
	Autopilot.release_all()
	if failed.is_empty():
		print("PROLOGUE PASS %d checks" % checks)
		quit(0)
	else:
		print("PROLOGUE FAIL %s" % failed)
		quit(1)


func _run() -> void:
	_test_words()
	if failed.is_empty():
		_test_progress()
	if failed.is_empty():
		_test_reduced_motion()
	if failed.is_empty():
		await _test_hint_layout()
	if failed.is_empty():
		await _test_skip_run()
	if failed.is_empty():
		await _test_play("win")
	if failed.is_empty():
		await _test_play("last")
	if failed.is_empty():
		await _test_resume()
	_finish()


# --- The words ----------------------------------------------------------------------

func _test_words() -> void:
	var t := Prologue.load_text()
	_check(not t.is_empty(), "the opening's words load from prologue/script.json")
	var problems := Prologue.text_problems(t)
	_check(problems.is_empty(), "every radio line is at most 12 words and every speaker is known", ", ".join(problems))
	var drivers: Dictionary = Story.read_json("res://games/unleashed/story/drivers.json")
	var ids := []
	var names := []
	for d: Dictionary in drivers["drivers"]:
		ids.append(d["id"])
		names.append(d["name"])
	var chief: Dictionary = drivers["chief"]
	var hale: Dictionary = t["speakers"]["hale"]
	_check(not names.has(hale["name"]) and str(hale["name"]) != str(chief["name"]),
			"the garage's voice is not a seat holder and not Odile, who first meets you after mission 1",
			str(hale["name"]))
	_check(ids.has("sable") and ids.has("vex") and ids.has(t["absent"]), "Sable, Vex and the absent holder are drivers of the story")
	var seen := []
	for b: Dictionary in t["beats"]:
		seen.append(b["id"])
	_check(seen == Prologue.ORDER, "the beats run in story order", str(seen))
	var cars: Array = []
	for c: Dictionary in t["cars"]:
		cars.append(c["id"])
		_check(str(c["line"]).split(" ", false).size() <= 16 and str(c["line"]).ends_with("."), "each car has one short line", str(c["line"]))
	_check(cars == ["lumen", "tempest", "meridian"], "the three cars are Lumen, Tempest and Meridian")
	var story := Story.new()
	var m := story.mission("c1_m1")
	_check(str(m.get("title", "")) == "Uninvited" and str(t["handover"]) == "c1_m1", "the opening hands over to chapter 1, mission 1, Uninvited")
	var own: Dictionary = {}
	for b: Dictionary in t["beats"]:
		if b["id"] == "own":
			own = b
	var words := ""
	for l: Array in own["lines"]:
		words += str(l[2]) + " "
	_check(words.contains("Saltline") and words.contains("Nobody invited you"), "the last scene says why you are at Saltline tomorrow")
	_check(Prologue.band(1) == "first" and Prologue.band(3) == "podium" and Prologue.band(6) == "back",
			"the ending answers the place earned: first, podium or the back")
	for dev: String in ["keys", "pad", "touch"]:
		for step: String in ["steer", "brake", "drift", "boost", "unleash"]:
			var row: Dictionary = t["hints"][step]
			_check(not str(row.get(dev, "")).is_empty(), "the %s hint names the %s controls" % [step, dev])
	var cz: Dictionary = Coach.CHIPS
	_check(str(cz["brake"]["keys"]) == "S" and str(cz["brake"]["pad"]) == "LT" and str(t["hints"]["brake"]["touch"]).contains("brake"),
			"hints name the button of the device in use: the key is lit on keys and gamepad, the button named on touch")


func _test_progress() -> void:
	Progress.clear_memory()
	var p := Progress.new(true)
	_check(not p.done() and p.resume_beat() == "", "a first launch starts at the top")
	p.mark("race", {"car": "tempest"})
	var q := Progress.new(true)
	_check(q.resume_beat() == "grid" and q.car() == "tempest", "closed in the race, it resumes at the grid scene with the same car")
	q.mark("after", {"place": 2})
	_check(Progress.new(true).resume_beat() == "stand", "closed after the race, it resumes at the car going back on its stand")
	q.finish(false)
	var r := Progress.new(true)
	_check(r.done() and (r.data["driven"] as Array).has("tempest"), "finishing saves the flag and the car driven once")
	r.restart()
	_check(Progress.new(true).done() and Progress.new(true).resume_beat() == "", "a replay from Story starts at the top and keeps the flag")
	Progress.clear_memory()


func _test_reduced_motion() -> void:
	var cin: Node = Cinema.new()
	cin.manual = true
	root.add_child(cin)
	var shot := {"dur": 6.0, "eye": [Vector3(0, 1, 10), Vector3(6, 1, 8)], "look": [Vector3.ZERO], "fov": [40.0, 30.0]}
	cin.play([shot], {"reduced": true, "manual": true})
	cin.advance(0.5)
	var a: Transform3D = cin.camera.global_transform
	cin.advance(4.0)
	var b: Transform3D = cin.camera.global_transform
	_check(a.origin.distance_to(b.origin) < 0.001 and absf(cin.camera.fov - 35.0) < 0.01, "with reduced motion a shot holds still")
	cin.play([shot], {"reduced": false, "manual": true})
	cin.advance(0.5)
	a = cin.camera.global_transform
	cin.advance(4.0)
	b = cin.camera.global_transform
	_check(a.origin.distance_to(b.origin) > 1.0, "without it the camera moves slowly through the shot")
	cin.queue_free()


# --- The hint's place -------------------------------------------------------------------

## At every size, on touch (every button shown) and keys: each hint sits clear of the
## player's car on screen, every touch control and every block of the race display.
func _test_hint_layout() -> void:
	var vp := SubViewport.new()
	vp.size = SIZES[0]
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var p := Prologue.new()
	var cfg := {"mode": "circuit", "laps": 2, "track": "lowtide", "player_car": "tempest", "player_loaner": true,
			"cars": ["sable", "vex", "kite", "tallis", "ilse"], "grid": 6, "skills": "off", "intro": false,
			"rail_paces": [0.5, 0.5, 0.5, 0.5, 0.5], "event_type": "prologue"}
	var race: Node = Race.start(cfg)
	vp.add_child(race)
	var overlay: CanvasLayer = Overlay.new()
	vp.add_child(overlay)
	var devices: Node = Devices.new()
	vp.add_child(devices)
	var coach: Node = Coach.new()
	coach.setup(race, overlay, devices, Prologue.load_text())
	coach.set("manual", true)
	race.add_child(coach)
	var m: Node = race.get("manager")
	var t := 0.0
	while str(m.get("state")) != "Racing" and t < 30.0:
		await _secs(0.2)
		t += 0.2
	_check(str(m.get("state")) == "Racing", "the layout race reaches the green light")
	var touch: Object = race.get("touch")
	touch.call("set_force_visible", true)
	var me: Object = m.get("player")
	var car: Node3D = me.get("node")
	var bad: Array = []
	var shown := 0
	for size: Vector2i in SIZES:
		vp.size = size
		await _secs(0.3)
		for dev: String in ["touch", "keys"]:
			devices.set("forced", dev)
			for step: String in ["throttle", "steer", "brake", "drift", "boost", "unleash"]:
				if dev == "touch" and step == "throttle":
					continue  # touch drives itself (auto accelerate): no hint to place
				coach.set("current", "")
				overlay.call("hint", "")
				coach.call("_show", step)
				for f in 4:
					await process_frame
				var h: Rect2 = overlay.call("hint_rect_px")
				if h.size == Vector2.ZERO:
					bad.append("%s %s %s: no hint" % [size, dev, step])
					continue
				shown += 1
				if OS.get_cmdline_user_args().has("--trace") and step == "unleash":
					print("  slot ", size, " ", dev, " hint ", h, " slot ", overlay.call("_hint_slot_px", h.size.x, h.size.y), " hud ", overlay.get("race_hud"), " scale ", overlay.get("dp_scale"))
				if h.position.x < 0.0 or h.end.x > size.x or h.position.y < 0.0:
					bad.append("%s %s %s: off screen" % [size, dev, step])
				var hud: Object = race.get("hud")
				var blocks: Dictionary = hud.call("block_rects")
				for k: String in blocks:
					if h.intersects(blocks[k]):
						bad.append("%s %s %s: over %s %s hint %s" % [size, dev, step, k, blocks[k], h])
				for id: Variant in touch.call("shown_buttons"):
					if h.intersects(touch.call("button_rect", str(id))):
						bad.append("%s %s %s: over the %s button" % [size, dev, step, id])
				var cr := _car_rect(vp.get_camera_3d(), car)
				if cr.size != Vector2.ZERO and h.intersects(cr):
					bad.append("%s %s %s: over the car %s hint %s" % [size, dev, step, cr, h])
	_check(bad.is_empty() and shown == SIZES.size() * 11,
			"at 915x412, 1280x800, 1600x900 and 2560x1080 every hint sits clear of the car, every control and every panel",
			", ".join(bad.slice(0, 6)))
	# The skip hint stands clear of the longest radio line at every size, and goes when the race starts.
	var crossed: Array = []
	for size: Vector2i in SIZES:
		vp.size = size
		await _secs(0.2)
		overlay.call("set_bars", true, true)
		overlay.call("show_hold_words", "Hold any button to skip", 3.0)
		overlay.call("say", "chief", "Hale", "Built for top speed. Brake early, then let it run. The best car on the stands, and nobody has come for it.", "scene")
		for f in 4:
			await process_frame
		var words: Rect2 = overlay.call("hold_rect_px")
		var strip: Rect2 = overlay.call("line_rect_px")
		if words.size == Vector2.ZERO or strip.size == Vector2.ZERO or words.intersects(strip) or not Rect2(Vector2.ZERO, Vector2(size)).encloses(words):
			crossed.append("%s words %s strip %s" % [size, words, strip])
	_check(crossed.is_empty(), "the skip hint never covers the radio line", ", ".join(crossed))
	overlay.call("clear_hold_words")
	_check((overlay.call("hold_rect_px") as Rect2).size == Vector2.ZERO, "the skip hint goes when the race starts")
	vp.queue_free()
	p.free()
	await _secs(0.3)


## The car's box on screen (pixels), from its corners.
func _car_rect(cam: Camera3D, car: Node3D) -> Rect2:
	if cam == null or car == null:
		return Rect2()
	var r := Rect2()
	var first := true
	for x in [-1.0, 1.0]:
		for y in [0.0, 1.4]:
			for z in [-2.3, 2.3]:
				var w := car.global_transform * Vector3(x, y, z)
				if cam.is_position_behind(w):
					continue
				var sp := cam.unproject_position(w)
				r = Rect2(sp, Vector2.ZERO) if first else r.expand(sp)
				first = false
	return r


# --- A whole opening ---------------------------------------------------------------------

func _new_prologue(extra: Dictionary) -> Node:
	Progress.clear_memory()
	var p: Node = Prologue.new()
	var opts := {"memory": true, "device": "keys", "standalone": true, "reduced": false}
	opts.merge(extra, true)
	p.options = opts
	root.add_child(p)
	return p


## Waits t game seconds (frames' own time, so a busy machine only makes it slower, never shorter).
func _secs(t: float) -> void:
	var waited := 0.0
	while waited < t:
		await process_frame
		waited += root.get_process_delta_time()


func _key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = down
	Input.parse_input_event(e)


func _wait_beat(p: Node, id: String, limit: float) -> bool:
	var t := 0.0
	while str(p.get("beat")) != id and t < limit and failed.is_empty():
		await _secs(0.25)
		t += 0.25
		if OS.get_cmdline_user_args().has("--trace") and int(t * 4) % 20 == 0:
			print("  waiting for %s: beat %s clock %.1f" % [id, p.get("beat"), float(p.get("clock"))])
	return str(p.get("beat")) == id


## Waits for the handed over race to reach its grid and returns its config.
func _wait_mission(p: Node, limit: float) -> Dictionary:
	var t := 0.0
	while t < limit:
		var mr: Variant = p.get("mission_race")
		if mr != null and is_instance_valid(mr):
			var m: Variant = (mr as Node).get("manager")
			if m != null and str((m as Node).get("state")) in ["Grid", "Countdown", "Racing"]:
				return (mr as Node).get("config")
		await _secs(0.25)
		t += 0.25
	return {}


func _test_skip_run() -> void:
	var p := _new_prologue({})
	var lines: Array = []
	(p.get("overlay") as Object).connect("said", func(who: String, txt: String, _mode: String) -> void: lines.append([who, txt]))
	await _secs(2.0)
	_check(str(p.get("beat")) == "shift", "a first launch opens on the night shift")
	_key(KEY_K, true)
	await _secs(0.3)
	_check(str(p.get("beat")) == "shift", "a press shorter than half a second does not skip")
	await _secs(0.4)
	_key(KEY_K, false)
	await _secs(0.3)
	_check(str(p.get("beat")) == "slot", "holding any button for half a second skips the scene", str(p.get("beat")))
	(p.get("overlay") as Object).emit_signal("skip_all_pressed")
	await _secs(0.3)
	_check(str(p.get("beat")) == "own", "Skip the prologue goes to the last scene")
	var cfg := await _wait_mission(p, 40.0)
	var said := ""
	for l: Array in lines:
		said += str(l[1]) + "|"
	_check(said.contains("Vex says a borrowed car doesn't count") and said.contains("Nobody invited you"),
			"the last scene still tells why: Vex's dare, your own car, Saltline", said)
	_check(str(cfg.get("event_id", "")) == "c1_m1" and str(cfg.get("player_car", "")) == "blade",
			"skipping still hands over to chapter 1, mission 1 in the Blade", str(cfg.get("event_id", "")))
	var prog: RefCounted = p.get("progress")
	_check(bool(prog.call("done")) and bool(prog.get("data")["skipped"]), "the saved flag is set when skipped")
	p.queue_free()
	await _secs(0.5)


func _test_play(how: String) -> void:
	var paces := [0.62, 0.6, 0.58, 0.56, 0.55] if how == "win" else [1.0, 1.0, 0.98, 0.97, 0.96]
	# Last: one lap is enough to finish behind the whole field (the win run covers both laps and every lesson).
	var p := _new_prologue({"race": {"rail_paces": paces} if how == "win" else {"rail_paces": paces, "laps": 1}})
	var overlay: Object = p.get("overlay")
	var hints: Array = []
	var race_lines: Array = []
	var bad_lines: Array = []
	var lengths := {}
	overlay.connect("hint_changed", func(txt: String) -> void: hints.append(txt))
	overlay.connect("said", func(who: String, txt: String, mode: String) -> void:
		if mode == "race":
			race_lines.append(txt)
			var c: Node = p.get("coach")
			var m: Node = (p.get("race") as Node).get("manager")
			var me: Object = m.get("player")
			var s := fposmod(float(me.get("d")), float((m.get("track") as Node3D).get("length")))
			if c != null and bool(c.call("in_braking_zone", s)):
				bad_lines.append("%s at %.0f m" % [txt, s]))
	p.connect("beat_started", func(id: String) -> void:
		var sc: Variant = p.get("scene")
		if sc != null and is_instance_valid(sc):
			lengths[id] = float((sc as Node).call("length")))
	# Win: watch the scenes play through. Last: hold a button through each scene (the skip players use).
	if how == "last":
		await _hold_through(p, "pick")
	var ok := await _wait_beat(p, "pick", 60.0)
	_check(ok, "%s: the night shift and the empty slot play and lead to the choice" % how)
	await _secs(1.0)
	var pick: Control = p.get("pick")
	_check(pick != null and (pick.get("cards") as Array).size() == 3, "%s: three cars to choose from, in 3D" % how)
	_key(KEY_RIGHT if how == "win" else KEY_LEFT, true)
	_key(KEY_RIGHT if how == "win" else KEY_LEFT, false)
	await _secs(0.3)
	_key(KEY_ENTER, true)
	_key(KEY_ENTER, false)
	var want := "meridian" if how == "win" else "lumen"
	ok = await _wait_beat(p, "race", 30.0)
	_check(ok and str(p.get("car_id")) == want, "%s: the chosen car goes to the grid, then the race starts" % how, str(p.get("car_id")))
	var race: Node = p.get("race")
	var m: Node = race.get("manager")
	var track: Node3D = m.get("track")
	var me: Object = m.get("player")
	_check(str(me.get("car_model")) == want and int(m.get("laps")) == (2 if how == "win" else 1) and str(track.get("track_id")) == "lowtide",
			"%s: two laps of Lowtide in the borrowed car" % how)
	_check(m.call("get_car", "sable") != null and int((m.call("get_car", "sable") as Object).get("slot")) < int(me.get("slot")),
			"%s: Sable starts ahead" % how)
	# The bot drives with the game's own input actions, so the hints see it.
	var bot: RefCounted = Autopilot.new(track, me.get("node"))
	bot.set("allow_boost", false)
	var t := 0.0
	var wait := 14.0 if how == "last" else 0.0
	var dt := 1.0 / 60.0
	var length := float(track.get("length"))
	var jumped := 0
	var best_d := -1e9
	var still := 0.0
	# The limit is race time (the race's own clock), so a slow, busy machine only makes the run longer.
	while str(m.get("state")) != "Results" and float(m.get("clock")) < 600.0 and t < 3000.0 and failed.is_empty():
		var st := str(m.get("state"))
		var cur := str(p.get("coach").get("current")) if p.get("coach") != null else ""
		# The bot keeps the test short: once a lap's lessons are done it is put further on
		# (the marks it skips count, as if driven); the race itself runs and ends as normal.
		var cs: Dictionary = p.get("coach").get("state") if p.get("coach") != null else {}
		if how == "win" and jumped == 0 and str(cs.get("boost", "")) == "done" and cur == "":
			jumped = 1
			m.call("set_progress", "p1", length - 160.0, 40.0)
		elif how == "win" and jumped == 1 and str(cs.get("unleash", "")) == "done":
			jumped = 2
			m.call("set_progress", "p1", 2.0 * length - 200.0, 45.0)

		if st == "Racing":
			var run_t: float = float(m.get("clock"))
			if run_t >= wait:
				bot.call("drive_track", dt)
			else:
				Autopilot.release_all()
			if cur == "steer":
				Autopilot.press(InputSetup.STEER_LEFT, 0.6)
			if cur == "brake":
				Autopilot.press(InputSetup.BRAKE, 1.0)
			Autopilot.press(InputSetup.HANDBRAKE, 1.0 if cur == "drift" else 0.0)
			var car: Node = me.get("node")
			if cur == "boost":
				Autopilot.press(InputSetup.BOOST, 1.0)
			elif cur == "unleash":
				Autopilot.press(InputSetup.BOOST, 1.0)
				Autopilot.press(InputSetup.HANDBRAKE, 1.0)
			elif cur != "drift":
				Autopilot.press(InputSetup.BOOST, 0.0)
			# The bot is no drifter: Charge it a little where the hints need it.
			var drifted := str(p.get("coach").get("state")["drift"]) == "done" if p.get("coach") != null else false
			if cur in ["boost", "fill"] or (cur == "" and drifted and float(car.get("charge")) < (3.0 if int(me.get("laps_done")) >= 1 else 1.2)):
				me.call("add_charge", 0.02)
		await process_frame
		var step := root.get_process_delta_time()
		t += step
		# A bot that has stuck itself on a wall asks for the game's own reset, as a player would.
		if st == "Racing" and float(m.get("clock")) > wait + 2.0:
			if float(me.get("d")) > best_d + 2.0:
				best_d = float(me.get("d"))
				still = 0.0
			else:
				still += step
				if still > 6.0:
					still = 0.0
					m.call("request_reset", "p1")
		if OS.get_cmdline_user_args().has("--trace") and int(t) != int(t - step):
			print("  t %.0f state %s lap %d d %.0f cur %s charge %.2f jumped %d" % [t, st, int(me.get("laps_done")), float(me.get("d")),
					cur, float((me.get("node") as Node).get("charge")), jumped])
	Autopilot.release_all()
	var results: Dictionary = m.get("results")
	var placed := int(results.get("place", 0))
	if how == "win":
		_check(placed == 1, "win: the bot wins the borrowed race (no scripted loss)", "place %d" % placed)
	else:
		_check(placed == 6, "last: the bot comes last and the race still ends normally (no scripted wreck)", "place %d" % placed)
	var coach_state: Dictionary = {} if p.get("coach") == null else p.get("coach").get("state")
	var texts: Dictionary = Prologue.load_text()["hints"]
	var order: Array = []
	for h: String in hints:
		for step: String in ["throttle", "steer", "brake", "drift", "boost", "fill", "unleash"]:
			if h == str(texts[step]["keys"]) and not order.has(step):
				order.append(step)
	if how == "win":
		_check(order.slice(0, 5) == ["throttle", "steer", "brake", "drift", "boost"],
				"win: the hints come one at a time in order: drive, steer, brake, drift, boost", str(order))
		_check(order.has("unleash"), "win: the last lap teaches Unleash", str(order))
		var gaps := 0
		for i in range(1, hints.size()):
			if not str(hints[i]).is_empty() and not str(hints[i - 1]).is_empty():
				gaps += 1
		_check(gaps == 0 and str(hints[hints.size() - 1]).is_empty(), "win: each hint goes away before the next and none is left up",
				str(hints))
		_check(order.has("brake") and str(Coach.CHIPS["brake"]["keys"]) == "S", "win: the brake hint lights the key in use")
	_check(bad_lines.is_empty(), "%s: no radio line starts inside a braking zone" % how, ", ".join(bad_lines))
	_check(not race_lines.is_empty(), "%s: the race radio speaks during the race" % how, str(race_lines))
	ok = await _wait_beat(p, "after", 10.0)
	_check(ok, "%s: after the line, a scene answers the place" % how)
	await _secs(1.5)
	if how == "last":
		await _hold_through(p, "")
	ok = await _wait_beat(p, "stand", 30.0) or str(p.get("beat")) == "own" or p.get("handover") != {}
	_check(ok, "%s: the borrowed car goes back on its stand before dawn" % how)
	var cfg := await _wait_mission(p, 90.0)
	_check(str(cfg.get("event_id", "")) == "c1_m1" and str(cfg.get("event_type", "")) == "story" and str(cfg.get("player_car", "")) == "blade",
			"%s: the return to the Blade hands over straight to chapter 1, mission 1" % how, str(cfg.get("event_id", "")))
	var handover: Dictionary = p.get("handover")
	_check(int(handover.get("place", 0)) == placed and str(handover.get("car", "")) == want and not bool(handover.get("skipped", true)),
			"%s: the hand over carries the place and the car driven once" % how)
	for id: String in lengths:
		_check(float(lengths[id]) >= 5.0 and float(lengths[id]) <= 20.0, "%s: the %s scene is 5 to 20 seconds" % [how, id], "%.1f s" % lengths[id])
	var prog: RefCounted = p.get("progress")
	_check(bool(prog.call("done")) and (prog.get("data")["driven"] as Array).has(want), "%s: the saved flag and the car driven once" % how)
	p.queue_free()
	await _secs(0.5)


## Holds a key through each scene (0.6 s) until the beat is `until` (or the opening has ended).
func _hold_through(p: Node, until: String) -> void:
	var guard := 0
	while str(p.get("beat")) != until and guard < 12 and not (p.get("handover") as Dictionary).size() > 0:
		guard += 1
		if str(p.get("beat")) in ["race", "pick"]:
			return
		_key(KEY_J, true)
		await _secs(0.7)
		_key(KEY_J, false)
		await _secs(0.3)


func _test_resume() -> void:
	Progress.clear_memory()
	var q := Progress.new(true)
	q.mark("stand", {"car": "tempest", "place": 2})
	var p: Node = Prologue.new()
	p.options = {"memory": true, "device": "pad"}
	root.add_child(p)
	await _secs(0.5)
	_check(str(p.get("beat")) == "stand" and str(p.get("car_id")) == "tempest", "a game closed part way resumes at the saved beat safely")
	var d: Node = p.get("devices")
	var c: Node = Coach.new()
	c.setup(null, null, d, Prologue.load_text())
	_check(str(c.call("chip_for", "drift")) == "A", "on a gamepad the drift hint lights the A button")
	d.set("forced", "touch")
	_check(str(c.call("hint_for", "drift")).contains("drift") and str(c.call("chip_for", "drift")).is_empty(), "on touch it names the drift button")
	c.free()
	p.queue_free()
	await _secs(0.3)
