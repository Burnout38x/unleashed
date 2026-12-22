extends SceneTree
## Headless test of S21, the story The Ten Seats (DESIGN.md 5A):
## the data (every mission, chapter, seat and radio line), every mission's race
## config checked against the race system (event rules, the objective scripts,
## then a real race on Saltline for each mission that must reach the green
## light), every reference, the unlock chain from a new profile to the finale,
## no two neighbouring missions of one type, line lengths, rewards only from
## the economy's tables, chapter one played mission by mission with stubbed
## results and again in live races with scripted outcomes, progress through a
## save and a load, and the screens at 1600 x 900, 915 x 412 and 412 x 915
## (style rules, 48 dp targets, nothing off screen, keyboard and touch).
## Final line:
##   STORY PASS <n> checks     (exit 0)
##   STORY FAIL <reason>       (exit 1)
## Run:
##   godot --headless --path <project> --script res://games/unleashed/tests/story_test.gd
##   godot --path <project> --script res://games/unleashed/tests/story_test.gd -- --capture
##     (in a window: also writes the screens to <project>/build-story/)

const Rating := preload("res://games/unleashed/rating/rating.gd")
const StoryScript := preload("res://games/unleashed/story/story.gd")
const Race := preload("res://games/unleashed/race/race.gd")
const Manager := preload("res://games/unleashed/race/race_manager.gd")
const EventRules := preload("res://games/unleashed/race/event_rules.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const Profile := preload("res://games/unleashed/progress/profile.gd")
const Economy := preload("res://games/unleashed/economy/economy.gd")
const Catalog := preload("res://games/unleashed/economy/catalog.gd")
const Career := preload("res://games/unleashed/progress/career.gd")
const Roster := preload("res://games/unleashed/roster/roster.gd")
const Checker := preload("res://games/unleashed/quality/checker.gd")
const MenuApp := preload("res://games/unleashed/ui/menus/menu_app.gd")
const MenuInput := preload("res://games/unleashed/ui/menus/menu_input.gd")
const Screen := preload("res://games/unleashed/ui/story/story_screen.gd")
const RadioStrip := preload("res://games/unleashed/ui/story/radio_strip.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const STEP := 1.0 / 60.0
const SPEED_UP := 8
## Screen shapes in dp: name -> [size, phone].
const SHAPES := {"wide": [Vector2i(1600, 900), false], "phone_land": [Vector2i(915, 412), true],
		"phone_port": [Vector2i(412, 915), true]}
## Capture scale (pixels per dp) for each shape.
const CAPTURE_DP := {"wide": 1.0, "phone_land": 2.0, "phone_port": 2.0}
## Names the story writes that keep their capitals (the lead adds them to quality/allow.json).
const NOUNS := ["Vex", "Sable", "Kite", "Marrow", "Tallis", "Dune", "Wren", "Brask", "Ilse", "Corvo", "Odile",
		"Saltbowl", "Brine Hook", "The Tenth", "Pulse Ram", "Magnet Mine", "Static Net", "Cold Patch", "Spare Cell", "Decoy"]

var checks := 0
var failed := ""
var capture := false
var out_dir := ""
var requests: Array = []


func _initialize() -> void:
	capture = OS.get_cmdline_user_args().has("--capture")
	Profile.use_memory_only(true)
	InputSetup.ensure_actions()
	MenuInput.ensure_actions()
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
	paused = false
	StoryScript.drop_shared()
	Events.reset()
	if failed.is_empty():
		print("STORY PASS %d checks" % checks)
		quit(0)
	else:
		print("STORY FAIL %s" % failed)
		quit(1)


func _run() -> void:
	var steps := [_test_data, _test_unfinished_place, _test_ratings, _test_references, _test_configs, _test_lines, _test_rewards, _test_unlock_chain,
			_test_chapter_one_stubbed, _test_boss_and_failure, _test_save_load, _test_screens, _test_radio_strip,
			_test_races_accept, _test_chapter_one_live]
	for f: Callable in steps:
		if failed.is_empty():
			await f.call()
	if capture and failed.is_empty():
		await _capture_all()
	_finish()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _until(cond: Callable, timeout: float) -> bool:
	var t := 0.0
	while not cond.call():
		if t > timeout:
			return false
		await physics_frame
		t += STEP
	return true


## A memory profile and economy of its own.
func _fresh() -> Array:
	var p: RefCounted = Profile.new("unleashed_story_test", "profile")
	p.call("reset_to_fresh")
	var e: RefCounted = Economy.new(p, Catalog.load_all())
	var s: RefCounted = StoryScript.new(p, e)
	s.set("attach_radio", false)
	return [p, e, s]


# --- Data ----------------------------------------------------------------------------

func _test_data() -> void:
	var s: RefCounted = StoryScript.new()
	var problems: Array = s.get("problems")
	_check(problems.is_empty(), "the story data loads and validates", "; ".join(problems.slice(0, 5)))
	var ids: Array = s.call("order")
	var unique := {}
	for id: String in ids:
		unique[id] = true
	_check(ids.size() == 40 and unique.size() == 40, "40 missions with unique ids", "%d ids, %d unique" % [ids.size(), unique.size()])
	_check((s.call("chapter_ids") as Array) == [1, 2, 3, 4, 5], "five chapters in order")
	var caps := ["common", "rare", "epic", "legendary", "odyssey"]
	var bosses := ["vex", "marrow", "tallis", "corvo", "sable"]
	var right := true
	for n in range(1, 6):
		var ch: Dictionary = s.call("chapter", n)
		var last: Dictionary = s.call("mission", str((ch["missions"] as Array).back()))
		right = right and str(ch["cap"]) == caps[n - 1] and str(ch["boss"]) == bosses[n - 1] and str(last["type"]) == "boss" \
				and str(last["params"]["boss"]) == bosses[n - 1]
		var req := 0
		var opt := 0
		for m: Dictionary in s.call("missions_of", n):
			req += 1 if str(m["slot"]) == "required" else 0
			opt += 1 if str(m["slot"]) == "optional" else 0
			right = right and str(m["level_cap"]) == caps[n - 1]
		right = right and req == 5 and opt == 2
	_check(right, "each chapter: the design's cap, 5 required, 2 optional, ends on its boss (Vex, Marrow, Tallis, Corvo, Sable)")
	var seats: Array = s.call("seats")
	var holders := {}
	for row: Dictionary in seats:
		holders[str(row["driver"])] = int(row["seat"])
	_check(seats.size() == 10 and holders.size() == 10 and holders.get("sable", 0) == 10,
			"the ladder: ten seats, ten holders, Sable holds the tenth")
	var seq: Array = []
	for id: String in ids:
		seq.append(str(s.call("mission", id)["type"]))
	var repeats: Array = []
	for i in range(1, seq.size()):
		if seq[i] == seq[i - 1]:
			repeats.append(ids[i])
	_check(repeats.is_empty(), "no two neighbouring missions share a type (across chapter ends too)", str(repeats))
	var types := {}
	for t: String in seq:
		types[t] = int(types.get(t, 0)) + 1
	_check(types.size() == 8 and int(types["boss"]) == 5, "all eight mission types are used", str(types))
	# Difficulty builds: race margins, escape Charge goals and escort hunters never fall chapter to chapter.
	var builds := true
	var last_margin := 0.0
	var last_slack := 9.0
	for id: String in ids:
		var m: Dictionary = s.call("mission", id)
		for st: Dictionary in m["stars"]:
			if str(st["kind"]) == "margin":
				builds = builds and float(st["seconds"]) >= last_margin
				last_margin = float(st["seconds"])
		if str(m["type"]) == "time_gates":
			builds = builds and float(m["params"]["slack"]) <= last_slack
			last_slack = float(m["params"]["slack"])
	_check(builds, "difficulty builds: race margins grow and the time gate clock tightens chapter by chapter")


# --- Ratings (DESIGN.md 4D) -----------------------------------------------------------

func _test_unfinished_place() -> void:
	var PlaceReady := preload("res://games/unleashed/story/place_ready.gd")
	var dir := "user://story_test_place"
	DirAccess.make_dir_recursive_absolute(dir)
	var write := func(doc: Dictionary) -> void:
		var f := FileAccess.open(dir + "/track.json", FileAccess.WRITE)
		f.store_string(JSON.stringify(doc))
		f.close()
	write.call({"length_m": 100})
	_check(PlaceReady.in_dir(dir), "a finished place (no flag) counts as ready")
	write.call({"length_m": 100, "unfinished": true})
	_check(not PlaceReady.in_dir(dir), "a place flagged unfinished is not ready")
	write.call({"length_m": 100, "unfinished": false})
	_check(PlaceReady.in_dir(dir), "unfinished false is ready")
	DirAccess.remove_absolute(dir + "/track.json")
	_check(not PlaceReady.in_dir(dir), "no track.json is not ready")
	DirAccess.remove_absolute(dir)
	_check(not PlaceReady.track("made_up_place"), "a made up place is not ready")


func _test_ratings() -> void:
	var f := _fresh()
	var e: RefCounted = f[1]
	var s: RefCounted = f[2]
	var ids: Array = (s.get("missions") as Dictionary).keys()
	var missing: Array = []
	for id: String in ids:
		if (s.call("race_of", id) as Dictionary).is_empty():
			missing.append(id)
	_check(missing.is_empty() and ids.size() == 40, "every story mission has a fixed rating and difficulty", str(missing))
	# The choice is gone: whatever difficulty is asked for, the race's own is used.
	var a: Dictionary = s.call("build_config", "c1_m1", {"place": "saltline", "difficulty": "legend"})
	var b: Dictionary = s.call("build_config", "c1_m1", {"place": "saltline"})
	_check(a.difficulty == b.difficulty and a.difficulty == "rookie", "an asked for difficulty is ignored: c1_m1 is Rookie")
	_check(s.call("build_config", "c5_m5", {"place": "saltline", "difficulty": "rookie"}).difficulty == "legend", "chapter 5 is Legend whatever is asked")
	_check(int(a.race_rating) == int(Rating.race_for_mission("c1_m1").rating) and int(a.opponent_rating) == int(a.race_rating), "opponents are set to the race's rating")
	_check(int(a.player_rating) == Rating.rating("blade", {}), "the config carries the player car's rating")
	# Opponents follow the race, not the player's car: upgrading never changes the race.
	e.admin_grant_coins(500000)
	e.admin_grant_embers(5000)
	for part: String in Rating.PARTS:
		for _i in 5:
			e.buy_upgrade("blade", part)
	var c: Dictionary = s.call("build_config", "c1_m1", {"place": "saltline"})
	_check(int(c.race_rating) == int(a.race_rating) and int(c.player_rating) > int(a.player_rating), "upgrading raises the car's rating and leaves the race alone")
	# The verdicts for a new player with Blade.
	var g: RefCounted = _fresh()[2]
	var first: Dictionary = g.call("race_view", "c1_m1", "blade")
	_check(first.tone == "green" and first.words == "Ready" and first.step.kind == "none", "a new player with Blade is Ready for the first mission")
	for id: String in ["c1_m2", "c1_m3"]:
		_check(g.call("race_view", id, "blade").tone == "green", "%s is Ready for Blade" % id)
	var boss: Dictionary = g.call("race_view", "c1_boss", "blade")
	_check(boss.tone != "green" and boss.step.kind == "upgrade" and str(boss.step.text).begins_with("Upgrade") and boss.step.reach > boss.car_rating, "a harder race says Upgrade and the rating Blade could reach")
	var hard: Dictionary = g.call("race_view", "c3_boss", "blade")
	_check(hard.tone == "red" and hard.words == "Much harder in this car", "a far harder race is red")
	var maxed: Dictionary = s.call("race_view", "c3_boss", "blade")
	_check(maxed.step.kind in ["swap", "none"] and (maxed.tone == "green" or str(maxed.step.text).begins_with("Fully upgraded: choose a stronger car")), "fully upgraded and still below: choose a stronger car")
	_check(g.call("race_view", "c5_m1", "meridian", true).step.text.begins_with("A loaner") or g.call("race_view", "c5_m1", "meridian", true).tone == "green", "a loaner has no upgrades to suggest")


func _test_references() -> void:
	var s: RefCounted = StoryScript.new()
	var roster: RefCounted = Roster.shared()
	var bad: Array = []
	var drivers: Dictionary = s.get("drivers")
	for d: String in drivers:
		for lvl: String in (drivers[d]["cars"] as Dictionary):
			if not bool(roster.call("has_car", str(drivers[d]["cars"][lvl]))):
				bad.append("%s %s car %s" % [d, lvl, drivers[d]["cars"][lvl]])
	var paints: Array = Catalog.load_all().prices.get("rival_drivers", [])
	for d: String in drivers:
		if not paints.has(d):
			bad.append("no rival paint for " + d)
	_check(bad.is_empty() and drivers.size() == 10, "every driver's car exists in the roster and every driver has a rival paint", str(bad))
	var coming: Array = []
	bad = []
	for id: String in s.call("order"):
		var m: Dictionary = s.call("mission", id)
		var script := str(m.get("script", "res://games/unleashed/race/objectives/%s.gd" % m["type"]))
		if not ResourceLoader.exists(script):
			bad.append(id + " objective")
		if not (s.get("places") as Dictionary).has(str(m["place"])):
			bad.append(id + " place")
		if bool(s.call("playable", id)):
			if not FileAccess.file_exists("res://games/unleashed/tracks/%s/track.json" % s.call("mission_place", id)):
				bad.append(id + " playable without a track")
		elif str(s.call("coming_text", id)).is_empty():
			bad.append(id + " neither playable nor marked as coming")
		else:
			coming.append(id)
	_check(bad.is_empty(), "every objective, place and driver reference exists or the mission is marked as coming", str(bad))
	var ch1_ok := true
	for id: String in s.call("chapter", 1)["missions"]:
		ch1_ok = ch1_ok and str(s.call("mission_place", id)) == str(s.call("mission", id)["place"])
	_check(ch1_ok, "chapter one is fully playable, every mission at its own place")
	_check(bool(s.call("playable", "c2_m1")) and str(s.call("mission_place", "c2_m1")) == "kiln", "Kiln District's missions run in Kiln District")
	var night: Dictionary = s.call("build_config", "c1_o2", {})
	_check(str(night.get("track", "")) == "kiln" and str(night.get("light", "")) == "night_rain", "Kiln after dark races at night in the rain", str(night.get("light", "")))
	_check(not (s.call("build_config", "c1_o2", {"place": "saltline"}) as Dictionary).has("light"), "a stand in place keeps its own light")
	var later := ""
	for id: String in coming:
		if later.is_empty() and str(s.call("coming_text", id)) != "Coming with %s" % s.call("place_name", str(s.call("mission", id)["place"])):
			later = id
	_check(not coming.is_empty() and later.is_empty(), "a mission at a place not built says which place it waits for", later)
	print("     coming later: %d missions" % coming.size())


## Every mission's config, at its own place or (not built yet) on Saltline,
## meets the race system's real shape: event rules accept the car, every car
## exists, the objective script loads and sets up with the mission's params.
func _test_configs() -> void:
	var s: RefCounted = StoryScript.new()
	var roster: RefCounted = Roster.shared()
	var bad: Array = []
	var stub := StubManager.new()
	for id: String in s.call("order"):
		var m: Dictionary = s.call("mission", id)
		var cfg: Dictionary = s.call("build_config", id, {} if bool(s.call("playable", id)) else {"place": "saltline"})
		if cfg.is_empty():
			bad.append(id + " no config: " + str(s.get("last_error")))
			continue
		for key: String in ["mode", "layout", "laps", "difficulty", "track", "seed", "level_cap", "drive_rule", "skills",
				"fairness", "event_type", "event_id", "slots", "mission"]:
			if not cfg.has(key):
				bad.append("%s lacks %s" % [id, key])
		if cfg.get("event_type") != "story" or cfg.get("event_id") != id or cfg.get("mode") != "circuit":
			bad.append(id + " event fields")
		var me: Dictionary = {}
		var ids := {}
		for slot: Dictionary in cfg["slots"]:
			ids[str(slot["id"])] = true
			if str(slot.get("kind", "")) == "human":
				me = slot
			elif not bool(roster.call("has_car", str(slot.get("car", "")))):
				bad.append("%s slot %s car %s" % [id, slot["id"], slot.get("car", "")])
			elif str(slot.get("kind", "")) == "ai" and str(m["drive_rule"]) != "any":
				var drive := "hover" if bool(roster.call("is_hover", str(slot["car"]))) else "wheels"
				if drive != str(m["drive_rule"]):
					bad.append("%s %s drives %s in a %s only event" % [id, slot["id"], slot["car"], m["drive_rule"]])
		if ids.size() != (cfg["slots"] as Array).size():
			bad.append(id + " slot ids repeat")
		var verdict: Dictionary = EventRules.check(str(me.get("car", "")), cfg)
		if not bool(verdict["ok"]) and not bool(me.get("loaner", false)):
			bad.append("%s: the rules refuse %s (%s)" % [id, me.get("car", ""), verdict["reason"]])
		var mission: Dictionary = cfg["mission"]
		for r: String in [str(mission.get("target", "")), str(mission.get("boss", "")), str(mission.get("pod", ""))] + \
				(mission.get("hunters", []) as Array) + (mission.get("targets", []) as Array):
			if not r.is_empty() and not ids.has(r):
				bad.append("%s names %s, who is not on the grid" % [id, r])
		var path := str(mission.get("script", "res://games/unleashed/race/objectives/%s.gd" % mission["type"]))
		var obj: RefCounted = (load(path) as Script).new()
		obj.call("setup", stub, mission)
		obj.call("on_start")
		if str(obj.get("state")) != "running" or str(obj.get("kind")) != str(m["type"]):
			bad.append(id + " objective did not set up")
		if str(m["type"]) == "time_gates" and ((mission.get("gates", []) as Array).size() != int(m["params"]["gates"]) or float(mission.get("start", 0)) <= 0.0):
			bad.append(id + " gates")
	_check(bad.is_empty(), "all 40 configs meet the race's shape: rules, cars, grid names, objective scripts", "; ".join(bad.slice(0, 6)))


class StubManager extends Node:
	var player: RefCounted = null

	func get_car(_id: String) -> RefCounted:
		return null

	func objective_decided(_o: RefCounted) -> void:
		pass

	func race_length() -> float:
		return 2000.0


func _test_lines() -> void:
	var s: RefCounted = StoryScript.new()
	var lines: Array = s.call("all_lines")
	var bad: Array = []
	var speakers := {}
	for row: Array in lines:
		var t := str(row[2])
		if t.split(" ", false).size() > 12 or t.length() >= 90:
			bad.append(t)
		speakers[str(row[1])] = int(speakers.get(str(row[1]), 0)) + 1
	_check(lines.size() >= 300 and bad.is_empty(), "every radio line is at most 12 words and under 90 characters", "%d lines; %s" % [lines.size(), str(bad.slice(0, 3))])
	_check(speakers.size() == 11, "the crew chief and all ten drivers speak", str(speakers))
	var briefs := true
	for id: String in s.call("order"):
		var m: Dictionary = s.call("mission", id)
		for b: String in m["brief"]:
			briefs = briefs and b.length() < 90
		for t: String in s.call("star_texts", id):
			briefs = briefs and t.length() < 90 and not t.is_empty()
		var r: Dictionary = (s.get("radio") as Dictionary)[int(m["chapter"])]["missions"][id]
		var n := (r["before"] as Array).size() + mini((r.get("during", {}) as Dictionary).size(), 4)
		briefs = briefs and n >= 2 and n <= 6
	_check(briefs, "briefs and star lines fit a phone line; two to six radio lines before and during each mission")
	# No placeholder or debug words, no real brands: the gate's own word list.
	var c: Checker = Checker.new()
	for n: String in NOUNS:
		(c.get("_nouns") as Array).append(RegEx.create_from_string("(?<![A-Za-z])" + n + "(?![A-Za-z])"))
	c.strict_all = true
	for row: Array in lines:
		c.check_text("res://games/unleashed/story/radio", str(row[0]), str(row[2]))
	for id: String in s.call("order"):
		var m: Dictionary = s.call("mission", id)
		for t: String in [str(m["title"])] + (m["brief"] as Array) + (s.call("star_texts", id) as Array) + [str(s.call("objective_text", id))]:
			c.check_text("res://games/unleashed/story/missions", id, t)
	var probs: Array = c.strict_problems()
	_check(probs.is_empty(), "every story text passes the gate's text rules (sentence case, no placeholder words, no glyphs)",
			str(probs.slice(0, 3)))


func _test_rewards() -> void:
	var bad: Array = []
	var dir := DirAccess.open("res://games/unleashed/story/missions/")
	for f: String in dir.get_files():
		if not f.ends_with(".json"):
			continue
		var text := FileAccess.get_file_as_string("res://games/unleashed/story/missions/" + f)
		if text.contains("\"coins\"") or text.contains("\"embers\""):
			bad.append(f)
	_check(bad.is_empty(), "no mission file carries an amount: pay comes from the economy's tables", str(bad))
	var cat: RefCounted = Catalog.load_all()
	var cfg: Dictionary = cat.rewards["story"]
	for case: Array in [["c1_m1", 1, "pro", false], ["c2_boss", 3, "legend", false], ["c3_o1", 2, "rookie", true], ["c5_boss", 3, "pro", true]]:
		var f := _fresh()
		var e: RefCounted = f[1]
		var s: RefCounted = f[2]
		var id: String = case[0]
		var preview: Dictionary = s.call("reward_preview", id, case[2], case[3])
		var m: Dictionary = s.call("mission", id)
		var paid: Dictionary = e.call("earn_story_mission", id, int(m["chapter"]), int(case[1]), case[2],
				{"loaner": case[3], "boss": str(m["type"]) == "boss", "driver": str(m["driver"]), "chapter_final": bool(m["reward"]["chapter_final"])})
		var want_c := int(preview["coins"]) + int(case[1]) * int(cfg["star_coins"])
		var want_e := int(preview["embers"]) + int(case[1]) * int(cfg["star_embers"])
		_check(int(paid["coins"]) == want_c and int(paid["embers"]) == want_e,
				"the brief's reward for %s (%d stars, %s%s) is what the economy pays" % [id, case[1], case[2], ", loaner" if case[3] else ""],
				"paid %s, shown %d / %d" % [str(paid), want_c, want_e])
	var f2 := _fresh()
	var s2: RefCounted = f2[2]
	var p0: Dictionary = s2.call("reward_preview", "c1_m1", "pro", false)
	_check(int(p0["coins"]) == int(cfg["win_coins"]) and int(p0["embers"]) == int(cfg["win_embers"]),
			"chapter one pays the story first win from the data (800 coins after the balance pass) and 3 Embers", str(p0))


## A new profile, the career opening each district as a player would, and the
## story played by its own next_mission() until the finale is won.
func _test_unlock_chain() -> void:
	var f := _fresh()
	var p: RefCounted = f[0]
	var e: RefCounted = f[1]
	var s: RefCounted = f[2]
	_check(str(s.call("next_mission")) == "c1_m1" and bool(s.call("mission_open", "c1_m1")) and not bool(s.call("mission_open", "c1_m2"))
			and not bool(s.call("chapter_open", 2)), "a new profile starts at Uninvited with chapter two closed")
	_check(bool(s.call("mission_open", "c1_m1")) and str(s.call("lock_reason", "c2_m1")) == "Opens with district 2",
			"a closed chapter says which district opens it", str(s.call("lock_reason", "c2_m1")))
	var played: Array = []
	var settled := {}
	Events.bus().grudge_settled.connect(func(d: String) -> void: settled[d] = int(settled.get(d, 0)) + 1)
	var guard := 0
	while guard < 80:
		guard += 1
		var id := str(s.call("next_mission"))
		if id.is_empty() or (played.has(id) and int(s.call("stars", id)) >= 3):
			var opened := false
			for n in range(2, 6):
				if not bool(s.call("chapter_open", n)) and bool(s.call("chapter_done", n - 1)):
					for i in range(1, 5):
						Career.set_stars(p.data, Career.event_id(n - 1, i), 3)
					opened = true
					break
			if not opened:
				break
			continue
		if not bool(s.call("mission_open", id)):
			break
		var o: Dictionary = s.call("handle_result", _stub(s, id, true))
		if str(s.call("mission", id)["type"]) == "boss" and not bool(o.get("decided", true)):
			o = s.call("handle_result", _stub(s, id, true))
		played.append(id)
	var all_done := true
	for id: String in s.call("order"):
		all_done = all_done and int(s.call("stars", id)) == 3
	_check(all_done and played.size() == 40 and bool(s.call("chapter_done", 5)),
			"the unlock chain reaches and wins the finale from a new profile, all 40 missions at 3 stars", "%d played" % played.size())
	_check(int(s.call("seats_taken")) == 10, "all ten seats are taken by the end")
	_check(bool(e.call("owns", "cosmetic", "tenth_seat_tint")) and bool(e.call("owns", "cosmetic", "rival_paint_sable")),
			"the finale grants the tenth seat tint and Sable's paint")
	var once := true
	for d: String in ["vex", "marrow", "tallis", "corvo", "sable"]:
		once = once and int(settled.get(d, 0)) == 1
	_check(once and settled.size() == 5, "each boss win settles that driver's grudge once", str(settled))
	_check(int(e.call("coins")) > 30000 and int(e.call("embers")) > 500, "the story pays through the economy",
			"%d coins, %d Embers" % [int(e.call("coins")), int(e.call("embers"))])


## A stub of race results that wins (or loses) a mission with every star.
func _stub(s: RefCounted, id: String, win: bool) -> Dictionary:
	var m: Dictionary = s.call("mission", id)
	var p: Dictionary = m["params"]
	var w := {"takedowns": [], "wrecks": 0, "cells": 20, "laps": 1, "decided_clock": 1.0, "decided_laps": 0}
	var data := {}
	var causes := ["contact", "unleash", "ion_lance", "pulse_ram"]
	match str(m["type"]):
		"chase":
			w["takedowns"] = [{"victim": str(p["target"]), "cause": "unleash", "unleash": true}]
		"takedown_targets":
			var i := 0
			for t: String in p["targets"]:
				(w["takedowns"] as Array).append({"victim": t, "cause": causes[i], "unleash": false})
				i += 1
		"escort":
			data["hits"] = 0
			for h: String in p["hunters"]:
				(w["takedowns"] as Array).append({"victim": h, "cause": "contact", "unleash": false})
		"time_gates":
			data["timers"] = {"clock": 999.0}
		"drift_trial":
			data = {"cells": 12, "exits": 3, "clean": 3}
		"boss":
			w["takedowns"] = [{"victim": str(p["boss"]), "cause": "contact", "unleash": false}]
	var state := "won" if win else "failed"
	if str(m["type"]) == "boss":
		state = "heat_won" if win else "heat_lost"
	return {"event_id": id, "difficulty": "pro", "car": "blade", "loaner": false, "mastery": 12, "place": 1 if win else 4,
			"time": 100.0, "wrecks": 0, "track": "saltline",
			"rows": [{"place": 1, "time": 100.0, "finished": true}, {"place": 2, "time": 110.0, "finished": true}],
			"mission": {"state": state, "reason": "", "data": data}, "watch": w}


func _test_chapter_one_stubbed() -> void:
	var f := _fresh()
	var e: RefCounted = f[1]
	var s: RefCounted = f[2]
	var ids: Array = s.call("chapter", 1)["missions"]
	var ok := true
	var detail := ""
	for id: String in ids:
		var cfg: Dictionary = s.call("build_config", id, {})
		if cfg.is_empty() or str(cfg["track"]) != str(s.call("mission", id)["place"]) or not bool(s.call("mission_open", id)):
			ok = false
			detail = id + " not open or not at its own place"
			break
		var coins := int(e.call("coins"))
		var o: Dictionary = s.call("handle_result", _stub(s, id, true))
		if str(s.call("mission", id)["type"]) == "boss":
			if bool(o["decided"]) or str(o["state"]) != "heat_won":
				ok = false
				detail = "boss heat one"
				break
			o = s.call("handle_result", _stub(s, id, true))
		if str(o.get("state", "")) != "won" or int(o["stars"]) != 3 or int(e.call("coins")) <= coins:
			ok = false
			detail = "%s: %s" % [id, str(o)]
			break
		print("     %s %s: 3 stars, +%d coins, next %s" % [id, str(s.call("mission", id)["title"]), int(e.call("coins")) - coins, o["next"]])
	_check(ok, "chapter one plays mission by mission, each at its own place, with stubbed results, 3 stars each, paid each time", detail)
	_check(int(s.call("seats_taken")) == 2 and str(s.call("next_mission")) == "", "after chapter one two seats are taken and chapter two waits for district 2")


func _test_boss_and_failure() -> void:
	var f := _fresh()
	var e: RefCounted = f[1]
	var s: RefCounted = f[2]
	var o: Dictionary = s.call("handle_result", _stub(s, "c1_m1", false))
	_check(str(o["state"]) == "failed" and int(o["stars"]) == 0 and int(e.call("coins")) == 0 and not bool(s.call("complete", "c1_m1")),
			"a failed mission pays nothing and opens nothing")
	_check(not (o["radio"] as Array).is_empty() and str((o["radio"] as Array)[0][0]) == "vex", "a failed mission has its own radio line")
	for id: String in ["c1_m1", "c1_m2", "c1_m3", "c1_m4", "c1_m5"]:
		s.call("handle_result", _stub(s, id, true))
	var lost: Dictionary = s.call("handle_result", _stub(s, "c1_boss", false))
	var cfg: Dictionary = s.call("build_config", "c1_boss", {})
	_check(str(lost["state"]) == "heat_lost" and int((cfg["mission"]["series"] as Dictionary)["lost"]) == 1,
			"a boss heat lost carries the series into the next heat's config")
	var won: Dictionary = s.call("handle_result", _stub(s, "c1_boss", true))
	var last: Dictionary = s.call("handle_result", _stub(s, "c1_boss", true))
	_check(str(won["state"]) == "heat_won" and str(last["state"]) == "won" and int(last["stars"]) == 2 and not bool(last["star_flags"][1]),
			"a boss series won 2 to 1 earns two stars (no sweep)", str(last.get("star_flags")))
	_check(int(last["seat"]) == 2 and (s.call("series", "c1_boss") as Dictionary)["won"] == 0, "the boss win takes seat 2 and clears the series")
	# Replays pay half.
	var before := int(e.call("coins"))
	s.call("handle_result", _stub(s, "c1_m1", true))
	var replay := int(e.call("coins")) - before
	_check(replay == 400, "a replay pays half (400 coins at Pro in chapter one, half of the 800 first win set by the balance pass)", str(replay))


func _test_save_load() -> void:
	var f := _fresh()
	var p: RefCounted = f[0]
	var s: RefCounted = f[2]
	for id: String in ["c1_m1", "c1_m2"]:
		s.call("handle_result", _stub(s, id, true))
	s.call("handle_result", _stub(s, "c1_boss", true))
	s.call("set_radio_mode", "before")
	s.call("mark_seen", "chapter_1")
	_check(bool(p.call("save")), "the profile saves with story progress")
	var p2: RefCounted = Profile.new("unleashed_story_test", "profile")
	var status := str(p2.call("load_profile"))
	var e2: RefCounted = Economy.new(p2, Catalog.load_all())
	var s2: RefCounted = StoryScript.new(p2, e2)
	var sr: Dictionary = s2.call("series", "c1_boss")
	_check(status == "ok" and int(s2.call("stars", "c1_m1")) == 3 and int(s2.call("stars", "c1_m2")) == 3 and int(sr["won"]) == 1
			and bool(sr["boss_down"]) and str(s2.call("radio_mode")) == "before" and bool(s2.call("seen", "chapter_1"))
			and str(s2.call("next_mission")) == "c1_m3",
			"progress survives a save and a load: stars, a boss series under way, radio setting, seen flags, next mission", status)
	_check((s2.call("radio_before", "c1_m3") as Array).size() == 2 and str(s2.call("radio_during", "c1_m3", "last_lap")) != "",
			"radio before the race still shows with the setting at before only")
	var s3: RefCounted = StoryScript.new()
	s3.call("handle_result", _stub(s3, "c1_m1", true))
	_check(int(s3.call("stars", "c1_m1")) == 3 and str(s3.call("next_mission")) == "c1_m2", "with no profile or economy the story runs in memory")


# --- Screens -------------------------------------------------------------------------

## A story screen inside the real menu host at a size in dp.
func _host(size: Vector2i, story: RefCounted, args: Dictionary, dp: float = 1.0) -> Array:
	var vp := SubViewport.new()
	vp.size = Vector2i(roundi(size.x * dp), roundi(size.y * dp))
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.transparent_bg = false
	root.add_child(vp)
	MenuApp.dp_override = dp
	var app: Control = MenuApp.new()
	vp.add_child(app)
	requests = []
	app.connect("action_requested", func(what: String, data: Dictionary) -> void: requests.append([what, data]))
	await _frames(2)
	var a := args.duplicate()
	a["story"] = story
	var screen: Control = Screen.new()
	screen.set_meta("screen_name", "story")
	screen.set("app", app)
	screen.set("args", a)
	var holder: Control = app.get("_holder")
	screen.position = Vector2.ZERO
	screen.size = holder.size
	holder.add_child(screen)
	(app.get("_stack") as Array).append(screen)
	screen.call("build")
	screen.call("relayout", holder.size, bool(app.call("narrow")))
	app.call("_focus_screen", screen)
	await _frames(4)
	return [vp, app, screen]


func _close(h: Array) -> void:
	(h[0] as Node).queue_free()
	MenuApp.dp_override = 0.0
	await _frames(2)


func _checker() -> Checker:
	var c: Checker = Checker.new()
	for n: String in NOUNS:
		(c.get("_nouns") as Array).append(RegEx.create_from_string("(?<![A-Za-z])" + n + "(?![A-Za-z])"))
	c.strict_all = true
	return c


## Labels that are cut off, and anything drawn past the screen's edge.
func _fit_problems(root_: Control, size: Vector2) -> Array:
	var out: Array = []
	for n: Node in root_.find_children("*", "Control", true, false):
		var c := n as Control
		if not c.is_visible_in_tree() or c is ScrollContainer:
			continue
		var r := c.get_global_rect()
		if r.size.x > 0.0 and (r.position.x < -1.0 or r.end.x > size.x + 1.0):
			out.append("%s off screen (%d..%d)" % [c.name, roundi(r.position.x), roundi(r.end.x)])
		if c is Button and c.get_child_count() > 0 and c.get_child(0) is Container and "padding" in c:
			var pad: Vector4 = c.get("padding")
			var need := (c.get_child(0) as Control).get_combined_minimum_size().y + pad.y + pad.w
			if c.size.y + 1.0 < need:
				out.append("%s is %d tall, its content needs %d" % [c.name, roundi(c.size.y), roundi(need)])
		if c is Label:
			var l := c as Label
			if l.autowrap_mode == TextServer.AUTOWRAP_OFF and not l.text.is_empty():
				var font := l.get_theme_font("font")
				var w := font.get_string_size(l.text.to_upper() if l.uppercase else l.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
						l.get_theme_font_size("font_size")).x
				if w > l.size.x + 2.0:
					out.append("\"%s\" cut (%d of %d)" % [l.text, roundi(l.size.x), roundi(w)])
	return out


func _pages_story() -> RefCounted:
	var f := _fresh()
	var s: RefCounted = f[2]
	for id: String in ["c1_m1", "c1_m2", "c1_m3"]:
		s.call("handle_result", _stub(s, id, true))
	s.call("handle_result", _stub(s, "c1_o1", true))
	return s


const PAGES := [["ladder", {}], ["chapter", {"page": "chapter", "chapter": 1}], ["chapter_locked", {"page": "chapter", "chapter": 2}],
		["brief", {"page": "brief", "mission": "c1_m4"}], ["brief_boss", {"page": "brief", "mission": "c1_boss"}],
		["brief_coming", {"page": "brief", "mission": "c2_m1"}], ["result", {"page": "result"}]]


func _test_screens() -> void:
	var s := _pages_story()
	s.call("handle_result", _stub(s, "c1_m4", true))
	var all_probs: Array = []
	var fit: Array = []
	for shape: String in SHAPES:
		var size: Vector2i = SHAPES[shape][0]
		var phone: bool = SHAPES[shape][1]
		for pg: Array in PAGES:
			var h := await _host(size, s, pg[1])
			var c := _checker()
			c.check_tree(h[1], "ui/story/story_screen.gd %s %s" % [shape, pg[0]], 1.0, phone)
			for p: Dictionary in c.strict_problems():
				all_probs.append("%s %s: %s %s" % [shape, pg[0], p["rule"], p["detail"]])
			for p: String in _fit_problems(h[2], Vector2(size)):
				fit.append("%s %s: %s" % [shape, pg[0], p])
			await _close(h)
	_check(all_probs.is_empty(), "every story page passes the style gate at 1600 x 900, 915 x 412 and 412 x 915 (tokens, type scale, sentence case, 48 dp targets)",
			"; ".join(all_probs.slice(0, 4)))
	_check(fit.is_empty(), "nothing is cut off or drawn off screen on any page at any size", "; ".join(fit.slice(0, 4)))
	# Keyboard: Continue, Start, Back through the pages, then out.
	var s2: RefCounted = _fresh()[2]
	var h2 := await _host(SHAPES["wide"][0], s2, {})
	var app: Control = h2[1]
	var screen: Control = h2[2]
	var focus := app.get_viewport().gui_get_focus_owner()
	_check(focus != null and focus.name == "Continue", "the ladder focuses Continue first", str(focus.name if focus else "none"))
	app.call("handle_action", MenuInput.ACCEPT)
	await _frames(3)
	_check(str(screen.call("current_page")) == "brief" and app.get_viewport().gui_get_focus_owner().name == "Start",
			"Enter on Continue opens the brief with Start focused")
	app.call("handle_action", MenuInput.ACCEPT)
	await _frames(2)
	var asked: Array = requests.filter(func(r: Array) -> bool: return r[0] == "race")
	_check(asked.size() == 1 and str((asked[0][1] as Dictionary).get("event_id", "")) == "c1_m1" and str((asked[0][1] as Dictionary)["track"]) == "saltline",
			"Start asks the menus for the race with the mission's config")
	s2.call("disarm")
	app.call("handle_action", MenuInput.BACK)
	await _frames(2)
	var on_chapter := str(screen.call("current_page")) == "chapter"
	app.call("handle_action", MenuInput.BACK)
	await _frames(2)
	var on_ladder := str(screen.call("current_page")) == "ladder"
	app.call("handle_action", MenuInput.BACK)
	await _frames(2)
	var left := requests.filter(func(r: Array) -> bool: return r[0] == "back_from_root").size() == 1
	_check(on_chapter and on_ladder and left, "Back steps brief, chapter, ladder, then leaves the screen")
	await _close(h2)
	# Touch and mouse: pressing a chapter card and a mission row opens them.
	var h3 := await _host(SHAPES["phone_port"][0], s, {})
	var scr: Control = h3[2]
	var card: Button = scr.find_child("Chapter1", true, false)
	card.pressed.emit()
	await _frames(2)
	var row: Button = scr.find_child("Mission_c1_m5", true, false)
	var row_ok := row != null and str(scr.call("current_page")) == "chapter"
	if row != null:
		row.pressed.emit()
	await _frames(2)
	_check(row_ok and str(scr.call("current_page")) == "brief", "a tap on a chapter card and on a mission row opens them")
	# The difficulty is the race's own (DESIGN.md 4D): no choice, the race rating beside the car's rating.
	_check(scr.find_child("Difficulty", true, false) == null, "the brief has no difficulty choice")
	var race_n: Label = scr.find_child("RaceNumber", true, false)
	var car_n: Label = scr.find_child("CarNumber", true, false)
	var words: Label = scr.find_child("Words", true, false)
	_check(race_n != null and car_n != null and words != null and race_n.text == str(Rating.race_for_mission("c1_m5").rating),
			"the brief shows the race rating beside the car rating")
	_check(str(scr.get("_difficulty")) == str(Rating.race_for_mission("c1_m5").difficulty), "the difficulty shown is the race's")
	_check(words.text in ["Ready", "Harder in this car", "Much harder in this car"] and scr.find_child("Verdict", true, false).get_child_count() == 2,
			"the verdict has words and a symbol, not colour alone")
	_check(words.get_theme_color("font_color") == car_n.get_theme_color("font_color"), "the words and the car's number share the verdict's colour")
	await _close(h3)


func _test_radio_strip() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(412, 915)
	root.add_child(vp)
	var strip: CanvasLayer = RadioStrip.new()
	vp.add_child(strip)
	await _frames(2)
	strip.call("show_line", ["chief", "Odile", "Six gates. Beat the clock and the car gets my parts."])
	await _frames(3)
	var panel: Control = strip.get("_panel")
	var r := panel.get_global_rect()
	var s := panel.get_global_transform().get_scale().x
	_check(panel != null and r.end.x <= 412.0 + 1.0 and r.position.x >= 0.0, "the race radio fits a 412 dp wide phone",
			"%d..%d at %.2f" % [roundi(r.position.x), roundi(r.end.x), s])
	var c := _checker()
	c.check_tree(strip, "ui/story/radio_strip.gd", 1.0, false)
	_check(c.strict_problems().is_empty(), "the race radio passes the style gate", str(c.strict_problems().slice(0, 2)))
	vp.queue_free()
	await _frames(2)


# --- Live races ------------------------------------------------------------------------

func _speed(on: bool) -> void:
	Engine.physics_ticks_per_second = 60 * SPEED_UP if on else 60
	Engine.time_scale = SPEED_UP if on else 1.0
	Engine.max_physics_steps_per_frame = 64 if on else 8


func _race(cfg: Dictionary) -> Node:
	var race: Node = Race.start(cfg)
	root.add_child(race)
	await physics_frame
	return race


func _end(race: Node) -> void:
	paused = false
	race.queue_free()
	await physics_frame
	await physics_frame


## Every mission's config starts a real race: Saltline for the places not built yet.
func _test_races_accept() -> void:
	_speed(true)
	var s: RefCounted = StoryScript.new()
	s.set("attach_radio", false)
	var bad: Array = []
	for id: String in s.call("order"):
		var cfg: Dictionary = s.call("build_config", id, {} if bool(s.call("playable", id)) else {"place": "saltline"})
		var race := await _race(cfg)
		var m: Node = race.get("manager")
		var going := await _until(func() -> bool: return m.get("state") in [Manager.RACING, Manager.REFUSED], 15.0)
		var objs: Array = m.get("objectives")
		if not going or str(m.get("state")) != Manager.RACING:
			bad.append("%s: %s %s" % [id, m.get("state"), str(m.get("refusals"))])
		elif objs.size() != 1 or str((objs[0] as RefCounted).get("kind")) != str(s.call("mission", id)["type"]):
			bad.append(id + " objective")
		elif (m.get("cars") as Array).size() != (cfg["slots"] as Array).size():
			bad.append(id + " grid")
		elif (str(cfg.get("light", "")) == "night_rain") != (race.find_child("Rain", true, false) != null):
			bad.append(id + " rain: the place did not follow the mission's light")
		await _end(race)
	_speed(false)
	_check(bad.is_empty(), "the race accepts all 40 missions and reaches the green light with the mission's objective", "; ".join(bad.slice(0, 4)))


## Chapter one in live races: the story begins each mission, the race runs it,
## scripted events decide it, and the story hears the result on the bus.
func _test_chapter_one_live() -> void:
	_speed(true)
	var f := _fresh()
	var e: RefCounted = f[1]
	var s: RefCounted = f[2]
	s.set("attach_radio", true)
	var said: Array = []
	s.connect("radio_line", func(who: String, _n: String, text: String) -> void: said.append([who, text]))
	var results := {}
	for id: String in s.call("chapter", 1)["missions"]:
		var heats := 2 if str(s.call("mission", id)["type"]) == "boss" else 1
		for h in heats:
			var cfg: Dictionary = s.call("begin", id, {"difficulty": "pro"})
			var race := await _race(cfg)
			var m: Node = race.get("manager")
			await _until(func() -> bool: return m.get("state") == Manager.RACING, 15.0)
			await _script_win(id, m, s)
			var heard := func() -> bool: return str((s.get("last_outcome") as Dictionary).get("mission", "")) == id and m.get("state") == Manager.RESULTS
			var done := await _until(heard, 30.0)
			var o: Dictionary = s.get("last_outcome")
			results[id] = [done, str(o.get("state", "")), int(o.get("stars", 0)), race.get_node_or_null("StoryRadio") != null]
			await _end(race)
	s.call("disarm")
	_speed(false)
	var bad: Array = []
	for id: String in results:
		var r: Array = results[id]
		if not bool(r[0]) or r[1] != "won" or int(r[2]) != 3 or not bool(r[3]):
			bad.append("%s %s" % [id, str(r)])
	_check(bad.is_empty() and results.size() == 8, "chapter one in live races on Saltline: each mission won with 3 stars, heard on the bus",
			"; ".join(bad))
	_check(int(s.call("seats_taken")) == 2 and int(e.call("coins")) > 8000, "the live chapter paid and took seats one and two",
			"%d coins" % int(e.call("coins")))
	var moments := said.size()
	_check(moments >= 6, "the race radio spoke during the live races", "%d lines" % moments)
	# A live failure: the chase target reaching the end.
	_speed(true)
	var f2 := _fresh()
	var s2: RefCounted = f2[2]
	var cfg2: Dictionary = s2.call("begin", "c1_m1", {})
	var race2 := await _race(cfg2)
	var m2: Node = race2.get("manager")
	await _until(func() -> bool: return m2.get("state") == Manager.RACING, 15.0)
	m2.call("set_progress", "vex", float(m2.call("race_length")) - 3.0, 30.0)
	await _until(func() -> bool: return not (s2.get("last_outcome") as Dictionary).is_empty(), 30.0)
	var o2: Dictionary = s2.get("last_outcome")
	_check(str(o2.get("state", "")) == "failed" and int(f2[1].call("coins")) == 0, "a live chase lost when Vex reaches the end gate pays nothing")
	s2.call("disarm")
	await _end(race2)
	_speed(false)


## Drives one live mission to a three star win with events and the test hooks.
func _script_win(id: String, m: Node, s: RefCounted) -> void:
	var bus := Events.bus()
	var mission: Dictionary = s.call("mission", id)
	var p: Dictionary = mission["params"]
	var length := float(m.call("race_length"))
	await physics_frame
	match str(mission["type"]):
		"chase":
			bus.unleash.emit("p1", true)
			bus.takedown.emit("p1", str(p["target"]), "unleash")
		"escape":
			for i in 4:
				bus.cell_filled.emit("p1", i % 3 + 1)
			m.call("set_progress", "p1", length - 3.0, 30.0)
		"time_gates":
			var gates: Array = (m.get("objectives")[0] as RefCounted).get("data")["gates"]
			m.call("set_progress", "p1", float((gates.back() as Dictionary)["d"]) + 1.0, 30.0)
		"drift_trial":
			bus.drift_started.emit("p1")
			for i in 6:
				bus.cell_filled.emit("p1", i % 3 + 1)
			bus.drift_ended.emit("p1", true)
			bus.drift_started.emit("p1")
			for i in 6:
				bus.cell_filled.emit("p1", i % 3 + 1)
		"race":
			bus.position_changed.emit("p1", 2)
			m.call("set_progress", "p1", length - 3.0, 30.0)
		"takedown_targets":
			var causes := ["contact", "unleash", "ion_lance", "pulse_ram"]
			for i in (p["targets"] as Array).size():
				bus.takedown.emit("p1", str(p["targets"][i]), causes[i])
		"boss":
			bus.takedown.emit("p1", str(p["boss"]), "contact")
			m.call("set_progress", "p1", length - 3.0, 30.0)


# --- Captures --------------------------------------------------------------------------

func _capture_all() -> void:
	out_dir = ProjectSettings.globalize_path("res://").path_join("build-story")
	DirAccess.make_dir_recursive_absolute(out_dir)
	if not FileAccess.file_exists(out_dir.path_join(".gdignore")):
		FileAccess.open(out_dir.path_join(".gdignore"), FileAccess.WRITE).close()
	var s := _pages_story()
	s.call("handle_result", _stub(s, "c1_m4", true))
	for shape: String in SHAPES:
		for pg: Array in PAGES:
			var h := await _host(SHAPES[shape][0], s, pg[1], CAPTURE_DP[shape])
			await _frames(20)
			await RenderingServer.frame_post_draw
			var img := (h[0] as SubViewport).get_texture().get_image()
			var path := out_dir.path_join("story_%s_%s.png" % [pg[0], shape])
			img.save_png(path)
			print("saved %s" % path)
			await _close(h)
	# The race radio over a live race on Saltline.
	var f := _fresh()
	var s2: RefCounted = f[2]
	s2.set("attach_radio", true)
	var cfg: Dictionary = s2.call("begin", "c1_m1", {})
	var race := await _race(cfg)
	var m: Node = race.get("manager")
	await _until(func() -> bool: return m.get("state") == Manager.RACING, 20.0)
	await create_timer(1.5).timeout
	s2.emit_signal("radio_line", "vex", "Vex", "Fine. Pass me. See where it gets you.")
	await create_timer(0.8).timeout
	await RenderingServer.frame_post_draw
	var shot := root.get_texture().get_image()
	shot.save_png(out_dir.path_join("story_race_radio_window.png"))
	print("saved %s" % out_dir.path_join("story_race_radio_window.png"))
	s2.call("disarm")
	await _end(race)
