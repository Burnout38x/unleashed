extends SceneTree
## Integration test of sound, rumble, touch buttons and input in the race and at
## game entry (headless). Final line:
##   WIRING PASS <n> checks     (exit 0)
##   WIRING FAIL <reason>       (exit 1)
## Run: godot --headless --path <project> --script res://games/unleashed/tests/wiring_test.gd
##
## 1. Game entry (main.tscn): one sound node, its buses while the game runs,
##    menu music on the menus, race music in a race, everything gone on leaving
##    (buses, the sound node, every action scripts/input_setup.gd added).
## 2. Bindings: the actions and race/slot_input.gd follow DESIGN.md section 8
##    (Skill on the right shoulder and E, Gadget on the left shoulder and Q,
##    Unleash by Drift and Boost together), and a split screen pad reads only its
##    own triggers and stick, shaped by the player's settings.
## 3. A short race on the grey track and on Saltline (a logging haptics sink and
##    the real sound node): every car registered and fed each physics step with
##    ratios inside 0 to 1; a Charge cell plays a chime and rumbles for the
##    player only; Skill, Unleash and Gadget follow the car; opponent looks;
##    nothing sounds or rumbles while paused, after the race ends or once it is left.

const MAIN := "res://games/unleashed/main.tscn"
const Race := preload("res://games/unleashed/race/race.gd")
const Manager := preload("res://games/unleashed/race/race_manager.gd")
const RaceCar := preload("res://games/unleashed/race/race_car.gd")
const SlotInput := preload("res://games/unleashed/race/slot_input.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const Audio := preload("res://games/unleashed/audio/audio.gd")
const SkillRunner := preload("res://games/unleashed/skills/skill_runner.gd")
const Profile := preload("res://games/unleashed/progress/profile.gd")
const CarScript := preload("res://games/unleashed/scripts/car.gd")
const ChargeInput := preload("res://games/unleashed/charge/charge_input.gd")
const Economy := preload("res://games/unleashed/economy/economy.gd")
const Rivals := preload("res://games/unleashed/rivals/rivals.gd")
const Hooks := preload("res://games/unleashed/race/race_hooks.gd")
const Data := preload("res://games/unleashed/ui/menus/game_data.gd")
const BUSES := ["Music", "Effects", "Engine", "Interface"]
const STEP := 1.0 / 60.0

var checks := 0
var failed := ""
var hap_log: Array = []
var states: Array = []


func _initialize() -> void:
	Profile.use_memory_only(true)
	_run.call_deferred()


func _check(ok: bool, sentence: String, detail: String = "") -> bool:
	if not failed.is_empty():
		return false
	checks += 1
	print("%s %s%s" % ["ok  " if ok else "FAIL", sentence, (" (" + detail + ")") if not detail.is_empty() else ""])
	if not ok:
		failed = sentence + ((": " + detail) if not detail.is_empty() else "")
	return ok


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _until(cond: Callable, seconds: float) -> bool:
	var t := 0.0
	while not cond.call():
		if t > seconds:
			return false
		await physics_frame
		t += STEP
	return true


func _buses_present() -> int:
	var n := 0
	for b: String in BUSES:
		if AudioServer.get_bus_index(b) >= 0:
			n += 1
	return n


func _run() -> void:
	for f: Callable in [_entry, _drivers, _opening, _quick_pay, _modes, _career_pay, _story_pay, _daily, _gadget_flags, _crash, _car_before_actions, _bindings, _race.bind("grey"), _race.bind("saltline")]:
		if failed.is_empty():
			await f.call()
	_finish()


func _finish() -> void:
	paused = false
	Input.action_release(InputSetup.THROTTLE)
	InputSetup.remove_actions()
	Events.reset()
	if failed.is_empty():
		print("WIRING PASS %d checks" % checks)
		quit(0)
	else:
		print("WIRING FAIL %s" % failed)
		quit(1)


# --- 1b. The finished slices on the real path: menus, races, results, pay ----------------------

func _press(c: Control) -> void:
	c.emit_signal("pressed")
	await _frames(3)


func _top(game: Node) -> Control:
	return (game.get("menu") as Control).call("top")


func _tile(game: Node, id: String) -> Button:
	return (_top(game).get("_tiles") as Dictionary)[id]


func _fresh_game(opening_done: bool = true) -> Node:
	Profile.drop_shared()
	Economy.drop_shared()
	Rivals.drop_shared()
	(load("res://games/unleashed/story/story.gd") as Script).call("drop_shared")
	Profile.shared().reset_to_fresh()
	Profile.shared().data["prologue"]["done"] = opening_done
	Hooks.end_grudge()
	var game: Node = (load(MAIN) as PackedScene).instantiate()
	root.add_child(game)
	await _frames(3)
	(game.get("menu") as Control).call("open", "main")
	await _frames(3)
	return game


## Ends the running race now with p1 first or last; returns its results.
func _end_with(game: Node, p1_first: bool) -> Dictionary:
	var m: Node = (game.get("playing") as Node).get("manager")
	await _frames(2)
	m.call("place_on_line", "p1", 600.0 if p1_first else 2.0, 20.0)
	await _frames(1)
	m.call("_end_race")
	await _frames(3)
	return m.get("results")


func _leave(game: Node) -> void:
	game.call("back_to_menu")
	await _frames(3)
	(game.get("menu") as Control).call("back_to", "main")
	await _frames(2)


func _modes() -> void:
	var game := await _fresh_game()
	var eco: RefCounted = Data.economy()
	var rv: RefCounted = Rivals.shared()
	var main_ids: Array = (_top(game).get("_tiles") as Dictionary).keys()
	_check(main_ids.has("versus") and main_ids.size() <= 12, "the main menu has one Versus entry and stays short", str(main_ids))
	_check(not main_ids.has("odyssey"), "Odyssey has no tile on the main menu")
	for trial_id: String in ["meridian_1", "meridian_2", "meridian_3", "meridian_4", "meridian_5", "zenith_4"]:
		var goals := {"meridian_1": "circuit", "meridian_2": "knockout", "meridian_3": "time_attack", "meridian_4": "grudge",
				"meridian_5": "odyssey", "zenith_4": "hover_only"}
		var cfg: Dictionary = Hooks.trial_config({"car": trial_id.split("_")[0], "trial_id": trial_id, "trial_index": int(trial_id.split("_")[1]),
				"goal": {"mode": goals[trial_id], "place": 1}, "mode": goals[trial_id], "cap": "epic", "difficulty": "pro",
				"loaner": "meridian" if trial_id == "meridian_5" else "", "window_number": 3, "variant_seed": 77})
		var probe: Node = Race.start(cfg)
		root.add_child(probe)
		await _frames(2)
		_check(cfg["event_type"] == "odyssey_trial" and probe.get("manager") != null, "the Odyssey trial %s makes a real race" % trial_id)
		root.remove_child(probe)
		probe.free()
		await _frames(1)
	_check(Hooks.trial_met({"place": 1, "min_takedowns": 3}, {"place": 1, "humans": [{"takedowns": 3}]}) \
			and not Hooks.trial_met({"place": 1, "min_takedowns": 3}, {"place": 1, "humans": [{"takedowns": 2}]}) \
			and not Hooks.trial_met({"medal": "gold"}, {"medal": "silver"}) and Hooks.trial_met({"max_place": 3}, {"place": 3}),
			"a trial is met only when its place, takedowns or medal are")
	# 1. A career race with a rival: the intro, the race, the grudge and the pay at the results.
	var rival: String = rv.call("candidates", 1)[0]
	rv.call("_store", rival)["grudge"] = 60
	await _press(_tile(game, "career"))
	_check(_top(game).find_child("Tile_odyssey", true, false) != null, "Odyssey is reached from inside Career")
	await _press((_top(game).get("_list") as Control).get_node("District_1"))
	_check(_top(game).find_child("Tile_rival", true, false) != null, "the career district lists Rivals")
	var rival_tile: Control = _top(game).find_child("Tile_rival", true, false)
	_check(_top(game).find_child("Tile_odyssey", true, false) == null, "the Odyssey entry is not inside the district")
	await _press(_top(game).find_child("Event_1", true, false))
	_check(_top(game).find_child("RatingStrip", true, false) != null and _top(game).find_child("Start", true, false) != null,
			"a career event shows the rating strip and Start before the race")
	await _press(_top(game).find_child("Start", true, false))
	var intro: Control = _top(game)
	_check(str((game.get("menu") as Control).call("top_name")) == "rivals" and intro.call("current_page") == "intro",
			"a career race with a Rival opens the rival intro first", str((game.get("menu") as Control).call("top_name")))
	_check(str((game.get("_pending_career") as Dictionary).get("rival", "")) == rival, "the intro names the district's Rival")
	var coins0: int = eco.call("coins")
	var races0 := Hooks.settled_races
	await _press(intro.find_child("Race", true, false))
	_check(game.get("playing_kind") == "race" and str((game.get("last_race_config") as Dictionary).get("rival", "")) == rival,
			"accepting the intro starts the career race against that Rival")
	Events.bus().takedown.emit("p1", rival, "test")
	var res := await _end_with(game, true)
	var pay: Dictionary = res.get("pay", {})
	_check(int(pay.get("coins", 0)) > 40 and int(eco.call("coins")) == coins0 + int(pay["coins"]),
			"the career results pay the Rival takedown once", "%s, coins %d to %d" % [str(pay), coins0, int(eco.call("coins"))])
	_check(Hooks.settled_races == races0 + 1 and (res.get("rivals", {}) as Dictionary).has(rival), "the grudge was tracked through the race and applied once")
	_check(int((rv.call("record", rival) as Dictionary)["takedowns_for"]) == 1, "your takedown is on the Rival's record")
	await _frames(30)
	_check(int(eco.call("coins")) == coins0 + int(pay["coins"]), "waiting on the results pays nothing more")
	await _leave(game)
	# 2. A Grudge match, offered from the career screen and won 2 to 0.
	var g_from: int = int(rv.call("grudge", rival))
	await _press(_tile(game, "career"))
	await _press((_top(game).get("_list") as Control).get_node("District_1"))
	var offer_tile: Control = _top(game).find_child("Tile_rival_offer", true, false)
	_check(offer_tile != null and g_from >= 50, "a Grudge match is offered while the grudge is 50 or more", str(g_from))
	await _press(offer_tile)
	await _press(_top(game).find_child("Accept", true, false))
	_check(game.get("playing_kind") == "race" and Hooks.grudge != null and (game.get("last_race_config") as Dictionary).get("event_type") == "grudge",
			"Accept starts the first sprint of the match")
	var coins1: int = eco.call("coins")
	var embers1: int = eco.call("embers")
	res = await _end_with(game, true)
	_check(Hooks.grudge.call("wins") == 1 and not bool(Hooks.grudge.call("over")) and int(eco.call("coins")) == coins1,
			"the first sprint is recorded and pays nothing yet", str(res.get("grudge_text", "")))
	game.call("_on_race_dismissed", "next", res, game.get("playing"))
	await _frames(3)
	_check(game.get("playing_kind") == "race" and (game.get("last_race_config") as Dictionary)["seed"] != 1, "Next runs the second sprint")
	res = await _end_with(game, true)
	var settled: Dictionary = Hooks.last.get("settled", {})
	_check(bool(settled.get("first", false)) and int(eco.call("coins")) == coins1 + 500 and int(eco.call("embers")) == embers1 + 15,
			"winning the match pays 500 coins and 15 Embers once", "%d coins, %d Embers" % [int(eco.call("coins")) - coins1, int(eco.call("embers")) - embers1])
	_check(int(rv.call("grudge", rival)) == 0 and Data.owns("cosmetic", "rival_paint_" + rival), "the grudge is settled and the Rival's paint is yours")
	await _frames(30)
	_check(int(eco.call("coins")) == coins1 + 500, "the settled match does not pay twice")
	await _leave(game)
	# 3. Versus from the main menu: set up, race, paid once.
	await _press(_tile(game, "versus"))
	_check(str((game.get("menu") as Control).call("top_name")) == "versus", "the main menu's Versus opens the hub")
	await _press(_top(game).find_child("Tile_versus", true, false))
	_check(str((game.get("menu") as Control).call("top_name")) == "versus_setup", "the hub opens the versus setup")
	var coins2: int = eco.call("coins")
	races0 = Hooks.settled_races
	await _press(_top(game).find_child("Start", true, false))
	_check(game.get("playing_kind") == "race" and (game.get("last_race_config") as Dictionary).get("event_type") == "versus", "Start runs a versus race")
	res = await _end_with(game, true)
	pay = res.get("pay", {})
	_check(int(pay.get("coins", 0)) > 0 and int(eco.call("coins")) == coins2 + int(pay["coins"]) and Hooks.settled_races == races0 + 1,
			"the versus race pays half the career payout, once", "%s, coins %d to %d" % [str(pay), coins2, int(eco.call("coins"))])
	await _frames(30)
	_check(int(eco.call("coins")) == coins2 + int(pay["coins"]), "the versus results pay nothing more while they wait")
	await _leave(game)
	# 4. A two player race from the main menu: no coins, host mastery once.
	await _press(_tile(game, "versus"))
	await _press(_top(game).find_child("Tile_local", true, false))
	_check(str((game.get("menu") as Control).call("top_name")) == "local", "the hub opens local play")
	var local: Control = _top(game)
	local.get("join").call("join", "keys_left")
	local.get("join").call("join", "keys_right")
	local.get("join").call("join", "pad:1")
	var pad_ev := InputEventJoypadButton.new()
	pad_ev.device = 1
	pad_ev.button_index = JOY_BUTTON_DPAD_DOWN
	pad_ev.pressed = true
	var host_key := InputEventKey.new()
	host_key.physical_keycode = KEY_S
	host_key.pressed = true
	_check(bool((game.get("menu") as Control).call("_guest_input", pad_ev)) and not bool((game.get("menu") as Control).call("_guest_input", host_key)),
			"a guest's gamepad is ignored by the menus while the host's keys still drive them")
	local.get("join").call("leave", "pad:1")
	local.call("_refresh")
	var coins3: int = eco.call("coins")
	var host_car: String = str(local.call("config")["host_car"])
	var mastery0: int = eco.call("mastery_points", host_car)
	races0 = Hooks.settled_races
	await _press(local.find_child("Start", true, false))
	_check(game.get("playing_kind") == "race" and (game.get("last_race_config") as Dictionary).get("event_type") == "local"
			and ((game.get("playing") as Node).get("views") as Array).size() == 2, "Start runs a two player split screen race")
	res = await _end_with(game, true)
	pay = res.get("pay", {})
	_check(int(eco.call("coins")) == coins3 and Hooks.settled_races == races0 + 1
			and int(eco.call("mastery_points", host_car)) == mastery0 + int(pay.get("mastery", 0)),
			"the local race pays no coins and the host's mastery once", str(pay))
	await _frames(30)
	_check(int(eco.call("mastery_points", host_car)) == mastery0 + int(pay.get("mastery", 0)), "the local results pay nothing more while they wait")
	if game.get("playing_kind") != "":
		game.call("back_to_menu")
	await _frames(2)
	root.remove_child(game)
	game.free()
	await _frames(2)
	Hooks.end_grudge()


# --- 1c. Crash scenes in a real race ---------------------------------------------------------

# --- One driver in each car ---------------------------------------------------------------------

const DriverScript := preload("res://games/unleashed/driver/driver.gd")


## Every car with a seat has exactly one driver, sitting in it (not floating): returns "" or what is wrong.
func _driver_problems(race: Node) -> String:
	var bad := ""
	for rc: RaceCar in race.get("race_cars"):
		var node: Node3D = rc.node
		if node == null:
			continue
		var want := 1 if not DriverScript.seat_of(str(rc.car_model)).is_empty() else 0
		var found: Array = node.find_children("Driver", "Node3D", true, false)
		if found.size() != want:
			bad += " %s has %d drivers (want %d)" % [rc.id, found.size(), want]
		for d: Node3D in found:
			if d.global_position.distance_to(node.global_position) > 3.0:
				bad += " %s's driver floats %.1f m away" % [rc.id, d.global_position.distance_to(node.global_position)]
	return bad


func _drivers() -> void:
	var cfg := {"track": "saltline", "mode": "circuit", "laps": 1, "seed": 4, "slow_motion": false, "slots": [
		{"kind": "human", "device": "any", "car": "blade", "name": "You"},
		{"id": "vex", "kind": "ai", "car": "bruiser"},
		{"id": "sable", "kind": "rail", "car": "pip"},
	]}
	var race: Node = Race.start(cfg)
	root.add_child(race)
	await _frames(4)
	_check(_driver_problems(race).is_empty(), "every car has exactly one driver in it at the start", _driver_problems(race))
	var me: Node3D = race.get("car")
	Events.bus().wreck.emit("p1", me.global_position, 25.0)
	await _frames(3)
	_check(_driver_problems(race).is_empty(), "one driver per car after a wreck", _driver_problems(race))
	Events.bus().respawned.emit("p1")
	await _frames(3)
	_check(_driver_problems(race).is_empty(), "one driver per car after the respawn", _driver_problems(race))
	for role: String in ["far", "near", "camera", "far", "camera"]:
		for rc: RaceCar in race.get("race_cars"):
			if rc.node != null and rc.node.has_method("set_look_role"):
				rc.node.call("set_look_role", role)
		await _frames(3)
		_check(_driver_problems(race).is_empty(), "one driver per car after a detail swap to %s" % role, _driver_problems(race))
	race.call("restart")
	await _frames(4)
	_check(_driver_problems(race).is_empty(), "one driver per car after a restart", _driver_problems(race))
	root.remove_child(race)
	race.free()
	await _frames(2)
	# Race start does not stall: building a race with the drivers against without them, runs interleaved so load
	# hits both alike, compared as a ratio of the medians.
	var with_us := []
	var without_us := []
	for round_i in 5:
		for with_drivers: bool in [true, false]:
			for car_name: String in ["blade", "bruiser", "pip"]:
				var seat: Dictionary = DriverScript.seat_of(car_name)   # the live entry: switch the driver off and on
				seat["driver"] = with_drivers
			var t0 := Time.get_ticks_usec()
			var r: Node = Race.start(cfg)
			root.add_child(r)
			await _frames(2)
			(with_us if with_drivers else without_us).append(Time.get_ticks_usec() - t0)
			root.remove_child(r)
			r.free()
			await _frames(2)
	for car_name2: String in ["blade", "bruiser", "pip"]:
		(DriverScript.seat_of(car_name2) as Dictionary)["driver"] = true
	with_us.sort()
	without_us.sort()
	var ratio := float(with_us[2]) / maxf(float(without_us[2]), 1.0)
	_check(ratio < 1.5, "building a race with the drivers costs under 1.5 times building it without", "median %d ms with, %d ms without (x%.2f)" % [int(with_us[2]) / 1000, int(without_us[2]) / 1000, ratio])


# --- The opening on a fresh save -------------------------------------------------------------

func _snapshot() -> Dictionary:
	var d: Dictionary = Data.profile_data()
	return {"coins": int(d["wallet"]["coins"]), "embers": int(d["wallet"]["embers"]), "mastery": str(d["mastery"]),
			"cars": str(d["owned_cars"]), "stats_races": int(d["stats"]["races"])}


## Steps the opening to its end as a player can: each scene runs to its end, the stand car is picked, the race is run
## to the line. Returns true when the game has handed over to a race.
func _play_opening(game: Node) -> bool:
	for i in 900:
		if game.get("playing_kind") == "race":
			return true
		var p: Node = game.get("playing")
		if p == null:
			await _frames(2)
			continue
		match str(p.get("beat")):
			"pick":
				if p.get("pick") != null:
					p.call("_on_chosen", str(((p.get("text") as Dictionary).get("cars", [{"id": "blade"}]) as Array)[0].get("id", "blade")))
			"race":
				var r: Node = p.get("race")
				var m: Node = r.get("manager") if r != null else null
				if m != null and str(m.get("state")) == "Racing":
					m.call("set_progress", "p1", float(m.call("race_length")) - 3.0, 30.0)
					await _until(func() -> bool: return str(m.get("state")) in ["Finishing", "Results"], 20.0)
					if str(m.get("state")) != "Results":
						m.call("_end_race")
			_:
				p.call("skip_scene")
		await _frames(4)
	return game.get("playing_kind") == "race"


func _launch_again() -> Node:
	var game: Node = (load(MAIN) as PackedScene).instantiate()
	root.add_child(game)
	return game


func _opening() -> void:
	# An old save keeps everything and is not sent through the opening; a fresh one is.
	var old := {"wallet": {"coins": 500, "embers": 7}, "stats": {"races": 4}, "owned_cars": ["blade", "pip"], "cosmetics": ["paint_sunset"]}
	var loaded: Dictionary = Profile._sanitize(old)
	_check(bool(loaded["prologue"]["done"]) and int(loaded["wallet"]["coins"]) == 500 and (loaded["owned_cars"] as Array).has("pip")
			and (loaded["cosmetics"] as Array).has("paint_sunset"), "an old save that has played loads with the opening done and loses nothing")
	_check(not bool(Profile._sanitize({"wallet": {"coins": 0, "embers": 0}})["prologue"]["done"]), "an old save that never played still gets the opening")
	var game := await _fresh_game(false)
	var before := _snapshot()
	_check(game.get("playing_kind") == "prologue", "a first launch from a fresh save starts the opening")
	_check(await _play_opening(game), "finishing the opening lands in mission 1's race")
	_check(str((game.get("last_race_config") as Dictionary).get("event_id", "")) == "c1_m1" and bool(Data.profile_data()["prologue"]["done"])
			and not bool(Data.profile_data()["prologue"]["skipped"]), "the handover is mission 1 and the opening is saved as done, not skipped")
	_check(_snapshot() == before, "the opening changed no wallet, mastery or garage", str(_snapshot()))
	game.call("back_to_menu")
	await _frames(3)
	root.remove_child(game)
	game.free()
	await _frames(3)
	game = _launch_again()
	await _frames(4)
	_check(game.get("playing_kind") == "" and str((game.get("menu") as Control).call("top_name")) == "title", "a second launch goes to the title")
	# The Story row replays it, and it stays done.
	(game.get("menu") as Control).call("open", "main")
	await _frames(3)
	await _press(_tile(game, "story"))
	var row: Control = _top(game).find_child("Prologue", true, false)
	_check(row != null, "the Story screen has a row that replays the opening")
	if row != null:
		await _press(row)
		_check(game.get("playing_kind") == "prologue" and bool(Data.profile_data()["prologue"]["done"]), "the row replays the opening and keeps it done")
		game.get("playing").call("skip_all")
		await _frames(4)
	root.remove_child(game)
	game.free()
	await _frames(3)
	# Skipping lands in mission 1.
	game = await _fresh_game(false)
	await _frames(2)
	game.get("playing").call("skip_all")
	_check(await _play_opening(game) and str((game.get("last_race_config") as Dictionary).get("event_id", "")) == "c1_m1"
			and bool(Data.profile_data()["prologue"]["skipped"]), "skipping the opening lands in mission 1 and is saved as skipped")
	root.remove_child(game)
	game.free()
	await _frames(3)
	# Closing the game half way: the player is kept and the next start is not a trap.
	game = await _fresh_game(false)
	for i in 400:
		if str(game.get("playing").get("beat")) == "pick":
			break
		game.get("playing").call("skip_scene")
		await _frames(4)
	var half_beat := str(game.get("playing").get("beat"))
	var kept := _snapshot()
	root.remove_child(game)
	game.free()
	await _frames(3)
	game = _launch_again()
	await _frames(4)
	_check(half_beat == "pick" and game.get("playing_kind") == "prologue" and not bool(Data.profile_data()["prologue"]["done"]) and _snapshot() == kept,
			"closing the game half way keeps the save and the next start resumes the opening", half_beat)
	game.get("playing").call("skip_all")
	_check(await _play_opening(game), "and from there the opening can still be finished or skipped")
	root.remove_child(game)
	game.free()
	await _frames(3)


## Quick race: half of the career payout from 3 laps up, once, listed on the results; a one lap race pays nothing, so
## repeating the easiest Quick race never out-earns the career per minute.
func _quick_pay() -> void:
	var game := await _fresh_game()
	var eco: RefCounted = Data.economy()
	var paid_by_laps := {}
	for laps: int in [3, 1]:
		await _press(_tile(game, "quick_race"))
		var setup := _top(game)
		(setup.get("choice") as Dictionary)["laps"] = laps
		(setup.get("choice") as Dictionary)["difficulty"] = "rookie"
		var coins0: int = eco.call("coins")
		await _press(setup.find_child("Start", true, false))
		_check(game.get("playing_kind") == "race" and (game.get("last_race_config") as Dictionary).get("event_type") == "quick", "Quick race (%d laps) starts" % laps)
		var m: Node = (game.get("playing") as Node).get("manager")
		await _until(func() -> bool: return str(m.get("state")) == "Racing", 20.0)
		m.call("set_progress", "p1", float(m.call("race_length")) - 3.0, 30.0)
		await _until(func() -> bool: return str(m.get("state")) in ["Finishing", "Results"], 20.0)
		if str(m.get("state")) != "Results":
			m.call("_end_race")
		await _frames(3)
		var res: Dictionary = m.get("results")
		var got := int((res.get("pay", {}) as Dictionary).get("coins", 0))
		_check(int(eco.call("coins")) == coins0 + got, "the %d lap Quick race moves the wallet by exactly what it lists" % laps, "%d to %d, listed %d" % [coins0, int(eco.call("coins")), got])
		await _frames(30)
		_check(int(eco.call("coins")) == coins0 + got, "the %d lap Quick race pays nothing more while the results wait" % laps)
		paid_by_laps[laps] = got
		if laps == 3:
			_check(got > 0 and not (res.get("pay_lines", []) as Array).is_empty(), "a 3 lap Quick race in your own car pays and lists it", str(res.get("pay_lines", [])))
		await _leave(game)
	_check(int(paid_by_laps[1]) == 0, "a one lap Quick race pays nothing")
	# Per minute: the best Quick race (3 laps, Rookie, half pay) against replaying career event 1 (same laps, Pro, district pay).
	var quick: float = 0.5 * float(eco.call("place_coins", 1, "rookie"))
	var career: float = float(eco.call("place_coins", 1, "pro")) * float(eco.get("catalog").call("district_mult", 1))
	_check(quick < career, "repeating the easiest Quick race earns less per minute than a career event", "%.0f vs %.0f coins for the same three laps" % [quick, career])
	root.remove_child(game)
	game.free()
	await _frames(2)


## One real career race of each mode from the menu to its results: the wallet moves by exactly what the
## results list, once, and the player can spend it in the garage.
func _career_pay() -> void:
	var game := await _fresh_game()
	var eco: RefCounted = Data.economy()
	var total_coins := 0
	for spec: Array in [["Event_1", "circuit"], ["Event_3", "knockout"], ["Event_5", "time_attack"]]:
		await _press(_tile(game, "career"))
		await _press((_top(game).get("_list") as Control).get_node("District_1"))
		await _press(_top(game).find_child(spec[0], true, false))
		await _press(_top(game).find_child("Start", true, false))
		_check(game.get("playing_kind") == "race" and (game.get("last_race_config") as Dictionary).get("mode") == spec[1],
				"the career %s event starts a %s race" % [spec[1], spec[1]])
		var coins0: int = eco.call("coins")
		var embers0: int = eco.call("embers")
		var m: Node = (game.get("playing") as Node).get("manager")
		var res: Dictionary
		if spec[1] == "knockout":
			res = await _end_with(game, true)
		else:
			await _frames(2)
			m.call("set_progress", "p1", float(m.call("race_length")) - 3.0, 30.0)
			await _until(func() -> bool: return str(m.get("state")) in ["Finishing", "Results"], 20.0)
			if str(m.get("state")) != "Results":
				m.call("_end_race")
				await _frames(3)
			res = m.get("results")
		var pay: Dictionary = res.get("pay", {})
		var lines: Array = res.get("pay_lines", [])
		_check(not lines.is_empty() and int(pay.get("coins", 0)) > 0, "the %s results list what was paid and why" % spec[1], str(lines))
		_check(int(eco.call("coins")) == coins0 + int(pay["coins"]) and int(eco.call("embers")) == embers0 + int(pay.get("embers", 0)),
				"the %s wallet moves by exactly the listed amounts" % spec[1], "coins %d to %d, listed %d" % [coins0, int(eco.call("coins")), int(pay["coins"])])
		total_coins += int(pay["coins"])
		await _frames(30)
		_check(int(eco.call("coins")) == coins0 + int(pay["coins"]), "waiting on the %s results pays nothing more" % spec[1])
		await _leave(game)
	_check(int(eco.call("coins")) == total_coins and total_coins >= 300, "three career races paid %d coins in all" % total_coins)
	const GarageData := preload("res://games/unleashed/garage/garage_data.gd")
	var before: int = eco.call("coins")
	var bought: Dictionary = GarageData.buy_paint("paint_sunset")
	_check(bool(bought["ok"]) and Data.owns("cosmetic", "paint_sunset") and int(eco.call("coins")) == before - 300,
			"the player can spend career coins in the garage (a 300 coin paint)", str(bought))
	root.remove_child(game)
	game.free()
	await _frames(2)


## The gadget world is in every race, and off in Time attack and when the config says so.
## The Daily Run pays once a day: the first finished race pays, the second the same day pays nothing.
## A story mission (a chase: take down Vex) pays through story.gd in a real race: a lost one nothing, a won one
## its reward, a replay half, each exactly what the results list and once.
func _story_pay() -> void:
	var game := await _fresh_game()
	var eco: RefCounted = Data.economy()
	var story: RefCounted = (load("res://games/unleashed/story/story.gd") as Script).call("shared")
	var paid := []
	for spec: Array in [["lost", false], ["won", true], ["replay", true]]:
		var cfg: Dictionary = story.call("begin", "c1_m1")
		_check(not cfg.is_empty() and cfg.get("event_type") == "story", "the story builds the %s race config" % spec[0], str(cfg.keys()))
		if cfg.is_empty():
			return
		game.call("start_race", cfg)
		await _frames(3)
		var coins0: int = eco.call("coins")
		var sm: Node = (game.get("playing") as Node).get("manager")
		await _until(func() -> bool: return str(sm.get("state")) == "Racing", 20.0)
		if spec[1]:
			Events.bus().takedown.emit("p1", "vex", "contact")
		else:
			sm.call("_relay", "finished", ["vex", 1, 60.0])
		var res: Dictionary = await _end_with(game, true)
		var out: Dictionary = res.get("story_outcome", {})
		var pay: Dictionary = res.get("pay", {})
		var got := int(pay.get("coins", 0))
		_check(str(out.get("state", "")) == ("won" if spec[1] else "failed"), "the %s mission is judged %s" % [spec[0], "won" if spec[1] else "lost"], str(out.get("state", "")))
		_check(int(eco.call("coins")) == coins0 + got, "the %s story race moves the wallet by exactly what it lists" % spec[0], "%d to %d, listed %d" % [coins0, int(eco.call("coins")), got])
		await _frames(30)
		_check(int(eco.call("coins")) == coins0 + got, "the %s story results pay nothing more while they wait" % spec[0])
		paid.append(got)
		game.call("back_to_menu")
		await _frames(3)
	_check(int(paid[0]) == 0 and int(paid[1]) > 0 and int(paid[2]) > 0 and int(paid[2]) < int(paid[1]),
			"a lost mission pays nothing, a won one its reward, a replay less", str(paid))
	root.remove_child(game)
	game.free()
	await _frames(2)


func _daily() -> void:
	var game := await _fresh_game()
	var eco: RefCounted = Data.economy()
	var paid_first := 0
	for round_i in 2:
		(game.get("menu") as Control).call("open", "daily")
		await _frames(3)
		await _press(_top(game).find_child("Start", true, false))
		_check(game.get("playing_kind") == "race" and (game.get("last_race_config") as Dictionary).get("event_type") == "daily",
				"the Daily Run starts a daily race (%d)" % (round_i + 1))
		var coins0: int = eco.call("coins")
		var m: Node = (game.get("playing") as Node).get("manager")
		await _frames(2)
		m.call("set_progress", "p1", float(m.call("race_length")) - 3.0, 30.0)
		await _until(func() -> bool: return str(m.get("state")) in ["Finishing", "Results"], 20.0)
		if str(m.get("state")) != "Results":
			m.call("_end_race")
			await _frames(3)
		var gained: int = int(eco.call("coins")) - coins0
		if round_i == 0:
			paid_first = gained
			_check(gained > 0, "the first Daily Run of the day pays", str(gained))
		else:
			_check(gained == 0, "a second Daily Run the same day pays nothing", str(gained))
		await _leave(game)
	root.remove_child(game)
	game.free()
	await _frames(2)


func _gadget_flags() -> void:
	var want := {"circuit": true, "time_attack": false, "off": false}
	for k: String in want:
		var cfg := {"track": "saltline", "mode": "circuit" if k != "time_attack" else "time_attack", "laps": 1, "seed": 9, "slots": [
			{"kind": "human", "device": "any", "car": "blade", "name": "You"}, {"id": "vex", "kind": "ai", "car": "bruiser"}]}
		if k == "off":
			cfg["gadgets"] = false
		var probe: Node = Race.start(cfg)
		root.add_child(probe)
		await _frames(2)
		var world: Node = probe.get("gadgets")
		_check(world != null and bool(world.get("enabled")) == bool(want[k]), "gadgets are %s in the %s race" % ["on" if want[k] else "off", k])
		root.remove_child(probe)
		probe.free()
		await _frames(1)


func _crash() -> void:
	var race: Node = Race.start({"track": "saltline", "mode": "circuit", "laps": 1, "seed": 6, "slow_motion": true, "slots": [
		{"kind": "human", "device": "any", "car": "blade", "name": "You"},
		{"id": "vex", "kind": "ai", "car": "bruiser"},
	]})
	root.add_child(race)
	await _frames(3)
	var director: Node = race.get("crash")
	var car: Node3D = race.get("car")
	var dmg: Node = car.get_node_or_null("Damage")
	_check(director != null and dmg != null, "a real race has the crash director and the player's car has its damage node")
	if director == null or dmg == null:
		return
	var model: RefCounted = dmg.get("model")
	var hits0: int = model.get("hits")
	Events.bus().contact.emit("p1", "wall", 8.0, car.global_position + car.global_transform.basis * Vector3(0.95, 0.5, 1.2))
	await _frames(1)
	_check(int(model.get("hits")) == hits0 + 1, "a hit on the bus dents the player's car")
	Events.bus().wreck.emit("vex", Vector3.ZERO, 25.0)
	_check(Engine.time_scale == 1.0 and str(director.get("scene")) == "", "an opponent's wreck plays no scene")
	Events.bus().wreck.emit("p1", car.global_position, 25.0)
	_check(bool(director.call("scene_active")) and Engine.time_scale < 1.0, "the player's wreck plays its scene in slow motion")
	_check(bool((race.get("hud") as Object).get("_hold")), "the display fades out for the wreck replay")
	director.call("advance", 2.0)
	_check(not bool((race.get("hud") as Object).get("_hold")), "and comes back when the scene ends")
	_check(Engine.time_scale == 1.0 and str(director.get("scene")) == "", "the scene ends and the time scale is back to 1")
	Events.bus().respawned.emit("p1")
	await _frames(2)
	_check(int(car.get("damage_stage")) == 0 and (model.get("dents") as Array).is_empty(), "the car is repaired on respawn")
	root.remove_child(race)
	race.free()
	await _frames(2)
	_check(Engine.time_scale == 1.0, "leaving the race leaves the time scale at 1")
	# Split screen keeps crash scenes off.
	var split: Node = Race.start({"track": "saltline", "mode": "circuit", "laps": 1, "seed": 6, "split": "side", "slots": [
		{"kind": "human", "device": "keys_left", "car": "blade", "name": "P1"},
		{"kind": "human", "device": "keys_right", "car": "blade", "name": "P2"},
		{"id": "vex", "kind": "ai", "car": "bruiser"},
	]})
	root.add_child(split)
	await _frames(3)
	_check(split.get("crash") == null, "split screen keeps the crash scenes off")
	root.remove_child(split)
	split.free()
	await _frames(2)


# --- 1. Game entry -----------------------------------------------------------------------

func _entry() -> void:
	Profile.shared().data["prologue"]["done"] = true   # the entry checks are about the menus, not the opening
	var buses_before := AudioServer.bus_count
	var actions_before := InputMap.get_actions()
	var game: Node = (load(MAIN) as PackedScene).instantiate()
	root.add_child(game)
	await _frames(4)
	var audio_nodes := get_nodes_in_group(Audio.GROUP)
	_check(audio_nodes.size() == 1 and Audio.find(self) == game.get("audio"), "the game makes exactly one sound node",
			"%d found" % audio_nodes.size())
	_check(_buses_present() == 4, "its buses Music, Effects, Engine and Interface exist in the game")
	var audio: Node = Audio.find(self)
	_check(audio.call("music_mode") == "menu", "menu music plays on the menus", str(audio.call("music_mode")))
	game.call("start_race", {"mode": "circuit", "laps": 1, "grid": 3, "track": "grey", "seed": 4})
	await _frames(3)
	var race: Node = game.get("playing")
	_check(race != null and game.get("playing_kind") == "race", "a race starts from the game entry")
	_check(get_nodes_in_group(Audio.GROUP).size() == 1, "still one sound node in a race")
	_check(audio.call("music_mode") == "race", "the race starts its own music", str(audio.call("music_mode")))
	_check((audio.call("nearest_cars") as Array).size() == 3, "the race registers its cars with the game's sound node",
			str(audio.call("nearest_cars")))
	await _touch_pause_settings_leave(game, race, audio)
	if game.get("playing_kind") != "":
		game.call("back_to_menu")
	await _frames(3)
	_check((audio.call("engines_audible") as Array).is_empty() and (audio.call("nearest_cars") as Array).is_empty(),
			"leaving the race unregisters every engine")
	_check(audio.call("music_mode") == "menu", "back on the menus, menu music again")
	root.remove_child(game)
	game.free()
	await _frames(2)
	_check(get_nodes_in_group(Audio.GROUP).is_empty(), "leaving the game frees the sound node")
	_check(_buses_present() == 0 and AudioServer.bus_count == buses_before, "its buses are gone after leaving",
			"%d buses (was %d)" % [AudioServer.bus_count, buses_before])
	var left := []
	for a: String in [InputSetup.THROTTLE, InputSetup.SKILL, InputSetup.GADGET, InputSetup.UNLEASH, InputSetup.RESET,
			InputSetup.GRAPHICS, InputSetup.PANEL_BACK]:
		if InputMap.has_action(a):
			left.append(a)
	_check(left.is_empty() and InputSetup.added_actions().is_empty(), "the actions input_setup.gd added are gone after leaving",
			str(left))
	_check(InputMap.get_actions().size() == actions_before.size(), "the input map is as it was found")


func _tap_at(pos: Vector2) -> void:
	for down: bool in [true, false]:
		var t := InputEventScreenTouch.new()
		t.index = 0
		t.position = pos
		t.pressed = down
		Input.parse_input_event(t)
		Input.flush_buffered_events()
		await process_frame
		await process_frame


func _tap(c: Control) -> void:
	await _tap_at(root.get_final_transform() * (c.get_global_transform_with_canvas() * (c.size * 0.5)))


## Touch only: the race display's Pause button opens the pause menu (race
## paused, sound and rumble stopped), Settings opens the overlay, its Back
## closes it to the pause menu, Leave race returns to the menus.
func _touch_pause_settings_leave(game: Node, race: Node, audio: Node) -> void:
	var m: Node = race.get("manager")
	await _until(func() -> bool: return bool(m.call("is_running")), 10.0)
	var pause: Control = (race.get("hud") as Node).find_child("Pause", true, false)
	await _until(func() -> bool: return pause != null and pause.is_visible_in_tree(), 3.0)
	await process_frame
	if not _check(pause != null and pause.is_visible_in_tree(), "touch: the race display shows its Pause button"):
		return
	await _tap(pause)
	var menu: Node = game.get("pause_menu")
	if not _check(menu != null and paused and m.get("state") == Manager.PAUSED,
			"touch: tapping Pause opens the pause menu and pauses the race", str(m.get("state"))):
		return
	var buttons: Dictionary = menu.get("buttons")
	_check(buttons.has("resume") and buttons.has("restart") and buttons.has("settings") and buttons.has("leave"),
			"touch: the pause menu offers Resume, Restart, Settings and Leave race")
	await _frames(2)
	_check(not bool(audio.call("anything_playing")) and (audio.call("nearest_cars") as Array).is_empty(),
			"touch: nothing sounds while the pause menu is open")
	var panel: Node = game.get("race_panel")
	var sb: Control = buttons["settings"]
	await _tap(buttons["settings"])
	_check(bool(panel.call("is_open")) and not (menu as CanvasLayer).visible and paused,
			"touch: Settings opens the settings overlay over the paused race")
	var back: Control = null
	for i in 20:
		var app: Variant = panel.get("app")
		var screen: Variant = (app as Control).call("top") if app != null else null
		back = (screen as Control).get("back_button") if screen != null else null
		if back != null and back.is_visible_in_tree():
			break
		await process_frame
	if not _check(back != null, "touch: the settings overlay has its Close button"):
		return
	await _tap(back)
	_check(not bool(panel.call("is_open")) and (menu as CanvasLayer).visible and paused and m.get("state") == Manager.PAUSED,
			"touch: tapping Close returns to the pause menu, still paused")
	await _tap(buttons["resume"])
	await _frames(3)
	_check(game.get("pause_menu") == null and not paused and m.call("is_running"),
			"touch: Resume returns to the race where it was", str(m.get("state")))
	await _tap(pause)
	menu = game.get("pause_menu")
	if not _check(menu != null, "touch: Pause again opens the menu"):
		return
	await _tap((menu.get("buttons") as Dictionary)["leave"])
	await _frames(3)
	_check(game.get("playing_kind") == "" and not paused and game.get("pause_menu") == null,
			"touch: Leave race returns to the menus with nothing paused")


# --- 2. Bindings ---------------------------------------------------------------------------

## A car that enters the tree before InputSetup.ensure_actions(): its Skill is
## already on E and the right shoulder (no Unleash key), and once the actions
## exist it reads them through the player's settings (single player).
func _car_before_actions() -> void:
	var car: RigidBody3D = CarScript.new()
	car.freeze = true
	root.add_child(car)
	await _frames(1)
	var skill_ok := _keys(ChargeInput.SKILL) == [KEY_E] and _buttons(ChargeInput.SKILL) == [JOY_BUTTON_RIGHT_SHOULDER] \
			and _keys(ChargeInput.UNLEASH).is_empty() and _buttons(ChargeInput.UNLEASH).is_empty()
	var before: Dictionary = (car.call("device_input") as Node).call("read")
	InputSetup.ensure_actions()
	Input.action_press(InputSetup.THROTTLE, 0.5)
	Input.action_press(InputSetup.STEER_LEFT, 1.0)
	var after: Dictionary = (car.call("device_input") as Node).call("read")
	Input.action_release(InputSetup.THROTTLE)
	Input.action_release(InputSetup.STEER_LEFT)
	var want := InputSetup.trigger_from_settings(0.5)
	_check(skill_ok and float(before["throttle"]) == 0.0 and absf(float(after["throttle"]) - want) < 0.001
			and absf(float(after["steer"]) - 1.0) < 0.001,
			"a car added before the actions exist: Skill on E and the right shoulder, no Unleash key, then it drives through the player's trigger settings",
			"skill %s, throttle %.3f (want %.3f), steer %.2f" % [str(skill_ok), float(after["throttle"]), want, float(after["steer"])])
	root.remove_child(car)
	car.free()
	InputSetup.remove_actions()
	await _frames(1)

func _keys(action: String) -> Array:
	var out := []
	for e in InputMap.action_get_events(action):
		if e is InputEventKey:
			out.append((e as InputEventKey).physical_keycode)
	return out


func _buttons(action: String) -> Array:
	var out := []
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadButton:
			out.append((e as InputEventJoypadButton).button_index)
	return out


func _bindings() -> void:
	InputSetup.ensure_actions()
	_check(_keys(InputSetup.SKILL) == [KEY_E] and _buttons(InputSetup.SKILL) == [JOY_BUTTON_RIGHT_SHOULDER],
			"Skill: keyboard E and the right shoulder (DESIGN.md section 8)")
	_check(_keys(InputSetup.GADGET) == [KEY_Q] and _buttons(InputSetup.GADGET) == [JOY_BUTTON_LEFT_SHOULDER],
			"Gadget: keyboard Q and the left shoulder")
	_check(_keys(InputSetup.UNLEASH).is_empty() and _buttons(InputSetup.UNLEASH).is_empty(),
			"Unleash has no key of its own: Drift and Boost together, or the touch button")
	_check(_keys(InputSetup.HANDBRAKE) == [KEY_SPACE] and _buttons(InputSetup.HANDBRAKE) == [JOY_BUTTON_A]
			and _keys(InputSetup.BOOST) == [KEY_SHIFT] and _buttons(InputSetup.BOOST) == [JOY_BUTTON_X],
			"Drift Space and A, Boost Shift and X")
	var si: Node = SlotInput.new()
	root.add_child(si)
	var press := func(code: int, on: bool, loc: int = KEY_LOCATION_UNSPECIFIED) -> void:
		var k := InputEventKey.new()
		k.physical_keycode = code
		k.location = loc
		k.pressed = on
		si.call("_input", k)
	press.call(KEY_E, true)
	var r1: Dictionary = si.call("read", "keys_left", "a")
	var r1b: Dictionary = si.call("read", "keys_left", "a")
	press.call(KEY_E, false)
	press.call(KEY_Q, true)
	var r2: Dictionary = si.call("read", "keys_left", "a")
	press.call(KEY_Q, false)
	_check(r1["skill"] and not r1["gadget"] and not r1b["skill"] and r2["gadget"] and not r2["skill"],
			"split screen left keys: E is Skill (once per press), Q is Gadget")
	press.call(KEY_SPACE, true)
	press.call(KEY_SHIFT, true, KEY_LOCATION_LEFT)
	var r3: Dictionary = si.call("read", "keys_left", "a")
	var r3b: Dictionary = si.call("read", "keys_left", "a")
	press.call(KEY_SPACE, false)
	press.call(KEY_SHIFT, false, KEY_LOCATION_LEFT)
	_check(r3["unleash"] and not r3b["unleash"], "Drift and Boost together Unleash once per press")
	# A pad slot: its own buttons, triggers and stick only, with the player's settings.
	var joy := func(button: int, on: bool) -> void:
		var e := InputEventJoypadButton.new()
		e.device = 1
		e.button_index = button
		e.pressed = on
		Input.parse_input_event(e)
		Input.flush_buffered_events()
	var axis := func(ax: int, v: float) -> void:
		var e := InputEventJoypadMotion.new()
		e.device = 1
		e.axis = ax
		e.axis_value = v
		Input.parse_input_event(e)
		Input.flush_buffered_events()
	joy.call(JOY_BUTTON_RIGHT_SHOULDER, true)
	axis.call(JOY_AXIS_TRIGGER_RIGHT, 0.5)
	axis.call(JOY_AXIS_LEFT_X, -0.5)
	var p1: Dictionary = si.call("read", "pad:1", "b")
	var p0: Dictionary = si.call("read", "pad:0", "c")
	joy.call(JOY_BUTTON_RIGHT_SHOULDER, false)
	joy.call(JOY_BUTTON_LEFT_SHOULDER, true)
	var p1g: Dictionary = si.call("read", "pad:1", "b")
	joy.call(JOY_BUTTON_LEFT_SHOULDER, false)
	axis.call(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	axis.call(JOY_AXIS_LEFT_X, 0.0)
	_check(p1["skill"] and not p1["gadget"] and p1g["gadget"], "a pad slot: right shoulder Skill, left shoulder Gadget")
	var want_t := InputSetup.trigger_from_settings(0.5)
	var want_s := InputSetup.stick_from_settings(0.5)
	_check(absf(float(p1["throttle"]) - want_t) < 0.001 and absf(float(p1["steer"]) - want_s) < 0.001,
			"a pad slot's trigger and stick go through the player's dead zone, curve and sensitivity",
			"throttle %.3f want %.3f, steer %.3f want %.3f" % [p1["throttle"], want_t, p1["steer"], want_s])
	_check(float(p0["throttle"]) == 0.0 and float(p0["steer"]) == 0.0, "another pad's slot reads none of it")
	root.remove_child(si)
	si.free()


# --- 3. A race -----------------------------------------------------------------------------

func _race(track: String) -> void:
	var audio: Node = Audio.new()
	root.add_child(audio)
	hap_log.clear()
	states.clear()
	var race: Node = Race.start({"track": track, "mode": "circuit", "laps": 1, "seed": 5, "slots": [
		{"kind": "human", "device": "any", "car": "blade", "name": "You"},
		{"id": "vex", "kind": "ai", "car": "bruiser"},
		{"id": "sable", "kind": "rail", "car": "pip"},
		{"id": "kite", "kind": "rail", "car": "vapor"},
	]})
	root.add_child(race)
	var hap: Node = race.get("haptics")
	var fb: Node = race.get("feedback")
	_check(hap != null and fb != null, "[%s] the race has one haptics node and its feedback" % track)
	if hap == null or fb == null:
		return
	hap.set("use_settings", false)
	hap.set("rumble_scale", 1.0)
	hap.set("launcher_on", true)
	hap.set("phone_enabled", false)
	hap.set("sink", func(c: Dictionary) -> void: hap_log.append(c))
	fb.set("sink", func(s: Dictionary) -> void: states.append(s))
	var m: Node = race.get("manager")
	var cars: Array = race.get("race_cars")
	var ids := []
	for rc: RaceCar in cars:
		ids.append(rc.id)
	await _frames(2)
	var near: Array = audio.call("nearest_cars")
	near.sort()
	ids.sort()
	_check(near == ids, "[%s] every car (physics and rail) is registered with the sound" % track, str(near))
	var chars_ok := true
	var char_info := []
	for rc: RaceCar in cars:
		var hover := str(rc.node.get("drive_type")) == "hover" if "drive_type" in rc.node else false
		var want := "hover" if hover else str(Audio.character_for(rc.car_model))
		var got := str(audio.call("car_character", rc.id))
		char_info.append("%s %s %s" % [rc.id, rc.car_model, got])
		chars_ok = chars_ok and got == want
	_check(chars_ok, "[%s] each car is registered with its roster id (its own engine character)" % track, ", ".join(char_info))
	var bed := str(audio.call("ambience_bed"))
	var emitters: Array = audio.call("ambience_emitters")
	if track == "grey":
		_check(bed.is_empty() and emitters.is_empty(), "[grey] the practice track has no ambience")
	else:
		_check(not bed.is_empty() and emitters.size() >= 2, "[%s] the place's ambience bed and its emitters play" % track,
				"bed %s, %d emitters" % [bed, emitters.size()])
	var fed0: Dictionary = (fb.get("fed") as Dictionary).duplicate()
	states.clear()
	await _frames(30)
	var fed1: Dictionary = fb.get("fed")
	var steps_ok := true
	for id: String in ids:
		if int(fed1.get(id, 0)) - int(fed0.get(id, 0)) != 30:
			steps_ok = false
	_check(steps_ok, "[%s] every car is fed its state every physics step" % track, str(fed1))
	var cam: Node3D = race.get("camera")
	_check(cam != null and (audio.call("listener_position") as Vector3).distance_to(cam.global_position) < 0.01,
			"[%s] the listener is the player's camera" % track)
	var vex: RaceCar = m.call("get_car", "vex")
	var physics_opponent := vex != null and vex.is_physics_car()
	# Looks: bodies from the shared loader, opponents near or far.
	var car: RigidBody3D = race.get("car")
	var looks_ok := true
	for rc: RaceCar in cars:
		if not rc.is_physics_car() or str(rc.node.get("drive_type")) == "hover":
			continue
		var body := rc.node.get_node_or_null("Body")
		if body == null or body.get_node_or_null("Model") == null or _has_primitive(body):
			looks_ok = false
		if str(rc.node.get("look_id")) != rc.car_model:
			looks_ok = false
	_check(looks_ok and str(car.get("look_role")) == "camera" and str(car.get("car_id")) == "p1",
			"[%s] every physics car's body comes from the look loader with its roster id; the player's is the camera's" % track)
	if physics_opponent:
		await _frames(20)
		_check(str(vex.node.get("look_role")) == "near", "[%s] an opponent on the grid beside the player is near" % track,
				str(vex.node.get("look_role")))
	await _until(func() -> bool: return m.get("state") == Manager.RACING, 8.0)
	_check(m.get("state") == Manager.RACING, "[%s] the race starts" % track)
	Input.action_press(InputSetup.THROTTLE, 1.0)
	states.clear()
	hap_log.clear()
	await _frames(90)
	var bad := states.filter(func(s: Dictionary) -> bool:
		for k: String in ["rev", "throttle", "speed", "slide"]:
			if float(s[k]) < 0.0 or float(s[k]) > 1.0:
				return true
		return false)
	var mine := states.filter(func(s: Dictionary) -> bool: return s["id"] == "p1")
	var last_p1: Dictionary = mine.back() if not mine.is_empty() else {}
	_check(bad.is_empty() and not states.is_empty(), "[%s] every ratio fed is inside 0 to 1" % track,
			"%d of %d out of range" % [bad.size(), states.size()])
	_check(not last_p1.is_empty() and float(last_p1["speed"]) > 0.05 and float(last_p1["rev"]) > 0.05
			and float(last_p1["throttle"]) > 0.9,
			"[%s] the player's car feeds speed, revs and throttle as it drives" % track, str(last_p1))
	# Ground and wall scrape: the fed surface follows each car's own, and a wall slide scrapes, then rests.
	var recs: Dictionary = audio.get("_cars")
	var surf_ok := true
	for rc: RaceCar in cars:
		var want_s := str(rc.node.get("surface_sound")) if "surface_sound" in rc.node else "tarmac"
		surf_ok = surf_ok and str((recs.get(rc.id, {}) as Dictionary).get("surface", "")) == want_s
	var scrape_on := 0.0
	for i in 12:
		car.set("wall_touching", true)
		await physics_frame
		scrape_on = maxf(scrape_on, float((recs.get("p1", {}) as Dictionary).get("scrape", 0.0)))
	await _frames(20)
	var scrape_off := float((recs.get("p1", {}) as Dictionary).get("scrape", 1.0))
	_check(surf_ok and scrape_on > 0.1 and scrape_off == 0.0,
			"[%s] each car's ground is fed to the sound, and a wall slide scrapes and comes back to rest" % track,
			"surfaces %s, scrape %.2f then %.2f" % [str(surf_ok), scrape_on, scrape_off])
	var base := hap_log.filter(func(c: Dictionary) -> bool: return c["kind"] == "pad" and c["name"] == "base")
	_check(not base.is_empty() and base.all(func(c: Dictionary) -> bool: return int(c["device"]) == 0),
			"[%s] the speed rumble reaches the player's controller only" % track, "%d calls" % base.size())
	# Stopped and settled (no wreck or respawn under way) before the buttons.
	Input.action_release(InputSetup.THROTTLE)
	Input.action_press(InputSetup.BRAKE, 1.0)
	var me: RaceCar = m.call("get_car", "p1")
	await _until(func() -> bool: return car.get("speed") < 1.0 and me.respawn_hold <= 0.0 and me.ghost_left <= 0.0, 8.0)
	Input.action_release(InputSetup.BRAKE)
	# Phone buttons follow the car.
	var touch: Node = race.get("touch")
	var enabled: Dictionary = touch.get("_enabled")
	_check(not touch.call("is_shown", "skill") and not touch.call("is_shown", "unleash") and not bool(enabled.get("gadget", true)),
			"[%s] no Skill on a car without a triggered skill, no Unleash without Charge, Gadget off with none held" % track)
	car.set("charge", 3.0)
	await _frames(2)
	# The phone buttons follow the car once a rendered frame (race_feedback.gd _process), and on a busy Mac two
	# physics ticks can pass before one: wait for the drawing frame, as a player's screen does.
	await process_frame
	await process_frame
	_check(touch.call("is_shown", "unleash"), "[%s] Unleash shows when Charge is full" % track)
	car.set("charge", 0.0)
	await _frames(2)
	_check(not touch.call("is_shown", "unleash"), "[%s] and goes when it is not" % track,
			"charge %.2f, unleashed %s, state %s" % [car.get("charge"), car.get("unleashed"), m.get("state")])
	Events.bus().gadget_picked.emit("p1", "spare_cell")
	await _frames(2)
	var g_on := bool((touch.get("_enabled") as Dictionary).get("gadget", false))
	Events.bus().gadget_used.emit("p1", "spare_cell")
	await _frames(2)
	var g_off := not bool((touch.get("_enabled") as Dictionary).get("gadget", true))
	_check(g_on and g_off, "[%s] Gadget is enabled only while one is held" % track)
	var runner: Node = SkillRunner.attach(car, ["phase_step"], {}, "on")
	await _frames(2)
	_check(touch.call("is_shown", "skill"), "[%s] Skill shows on a car with a triggered skill" % track)
	car.set("charge", 1.0)
	var res := str(runner.call("press"))
	await _frames(2)
	var ring := float(touch.get("_skill_cool"))
	var want := float(runner.call("cooldown_fraction"))
	_check(res == "ok" and ring > 0.5 and absf(ring - want) < 0.05, "[%s] its cooldown ring follows the skill" % track,
			"press %s, ring %.2f, runner %.2f" % [res, ring, want])
	car.set("charge", 0.0)
	# A filled cell: a chime and a rumble for the player, nothing for an opponent.
	hap_log.clear()
	var chimes_before := _chimes(audio)
	car.call("add_charge", 1.0)
	await _frames(3)
	var chimes_after := _chimes(audio)
	var cell_calls := hap_log.filter(func(c: Dictionary) -> bool: return c["kind"] == "pad" and c["name"] == "cell")
	_check(chimes_after > chimes_before, "[%s] the player's filled cell plays a chime" % track)
	_check(cell_calls.size() == 1 and int(cell_calls[0]["device"]) == 0, "[%s] and pulses the player's controller once" % track,
			str(cell_calls))
	if physics_opponent:
		hap_log.clear()
		var before2 := _chimes(audio)
		vex.node.call("add_charge", 1.0)
		await _frames(3)
		var cell2 := hap_log.filter(func(c: Dictionary) -> bool: return c["kind"] == "pad" and c["name"] == "cell")
		_check(_chimes(audio) <= before2 and cell2.is_empty(), "[%s] an opponent's filled cell neither chimes nor rumbles" % track)
		# Held still far above the track, well beyond 40 m of the player's camera
		# (out of the race, so the race does not put it back on the road).
		vex.eliminated = true
		var field: Node = race.get("ai_field")
		if field != null and field.has_method("remove_driver"):
			field.call("remove_driver", "vex")
		vex.freeze(true)
		(vex.node as Node3D).global_position = car.global_position + Vector3(0.0, 300.0, 0.0)
		await _frames(30)
		_check(str(vex.node.get("look_role")) == "far", "[%s] an opponent beyond 40 m has the far look" % track,
				"%.0f m away" % (vex.node as Node3D).global_position.distance_to(car.global_position))
	# Pause: nothing sounds, nothing rumbles.
	m.call("pause", true)
	await process_frame
	hap_log.clear()
	await _frames(10)
	var during := hap_log.filter(func(c: Dictionary) -> bool: return c["kind"] == "pad")
	_check(paused and not bool(audio.call("anything_playing")) and during.is_empty() and bool(hap.call("is_paused")),
			"[%s] while paused nothing plays and nothing rumbles" % track,
			"playing %s, %d rumble calls" % [audio.call("anything_playing"), during.size()])
	m.call("pause", false)
	await _frames(5)
	_check((audio.call("nearest_cars") as Array).size() == ids.size() and audio.call("music_mode") == "race",
			"[%s] on resume the engines and the race music come back" % track)
	# The end: every car over the line.
	Input.action_release(InputSetup.THROTTLE)
	for rc: RaceCar in cars:
		m.call("set_progress", rc.id, float(m.call("race_length")) + 2.0, 20.0)
	await _until(func() -> bool: return m.get("state") == Manager.RESULTS, 30.0)
	await _frames(45)
	hap_log.clear()
	await _frames(30)
	var after := hap_log.filter(func(c: Dictionary) -> bool: return c["kind"] == "pad")
	_check(m.get("state") == Manager.RESULTS and (audio.call("engines_audible") as Array).is_empty()
			and (audio.call("nearest_cars") as Array).is_empty() and after.is_empty(),
			"[%s] after the race ends no engine sounds and nothing rumbles" % track, "%d rumble calls" % after.size())
	race.queue_free()
	await _frames(3)
	_check(not bool(audio.call("anything_playing")) and (audio.call("nearest_cars") as Array).is_empty(),
			"[%s] once the race is left nothing is playing" % track)
	_check(str(audio.call("ambience_bed")).is_empty() and (audio.call("ambience_emitters") as Array).is_empty(),
			"[%s] and no ambience bed or emitter is left" % track)
	root.remove_child(audio)
	audio.free()
	await _frames(1)
	_check(_buses_present() == 0, "[%s] the sound node's buses go with it" % track)


func _chimes(audio: Node) -> int:
	return (audio.call("playing_names") as Array).filter(func(n: String) -> bool: return n.begins_with("chime_")).size()


func _has_primitive(node: Node) -> bool:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh is PrimitiveMesh:
		return true
	for c in node.get_children():
		if _has_primitive(c):
			return true
	return false
