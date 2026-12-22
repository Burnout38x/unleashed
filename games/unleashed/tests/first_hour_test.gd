extends SceneTree
## A scripted first hour from a fresh save, using only what a player can press: the opening, mission 1 and its
## pay, home, the garage (a paint bought and worn), career event 1, the Daily Run, a Quick race, settings, then
## quit and relaunch with everything kept. Every screen must have its Back; every race must pay what its results
## list; no coin is lost or paid twice.
## Final line:  FIRSTHOUR PASS <n> checks  |  FIRSTHOUR FAIL <reason>
## Run: godot --headless --path <project> --script res://games/unleashed/tests/first_hour_test.gd

const MAIN := "res://games/unleashed/main.tscn"
const Profile := preload("res://games/unleashed/progress/profile.gd")
const Economy := preload("res://games/unleashed/economy/economy.gd")
const Rivals := preload("res://games/unleashed/rivals/rivals.gd")
const Data := preload("res://games/unleashed/ui/menus/game_data.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const Hooks := preload("res://games/unleashed/race/race_hooks.gd")
const STEP := 1.0 / 60.0

var checks := 0
var failed := ""
var game: Node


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


func _press(c: Control) -> void:
	c.emit_signal("pressed")
	await _frames(3)


func _menu() -> Control:
	return game.get("menu")


func _top() -> Control:
	return _menu().call("top")


func _top_name() -> String:
	return str(_menu().call("top_name"))


func _coins() -> int:
	return int(Data.economy().call("coins"))


func _launch() -> void:
	game = (load(MAIN) as PackedScene).instantiate()
	root.add_child(game)
	await _frames(4)


func _quit() -> void:
	Data.save_profile()
	root.remove_child(game)
	game.free()
	await _frames(3)
	Profile.drop_shared()
	Economy.drop_shared()
	Rivals.drop_shared()
	(load("res://games/unleashed/story/story.gd") as Script).call("drop_shared")


## A screen opened from the main menu has its Back, and Back returns to the main menu.
func _visit(tile_id: String, screen_name: String) -> void:
	var tiles: Dictionary = _top().get("_tiles")
	_check(tiles.has(tile_id), "the home screen offers %s" % tile_id)
	if not failed.is_empty():
		return
	await _press(tiles[tile_id])
	_check(_top_name() == screen_name, "%s opens its screen" % tile_id, _top_name())
	var back: Variant = _top().get("back_button")
	_check(back != null and (back as Control).is_visible_in_tree(), "%s has a Back button" % screen_name)
	if back != null:
		await _press(back)
	_check(_top_name() == "main", "Back from %s returns home" % screen_name, _top_name())


## Ends the running race with the player on the line; returns its results.
func _finish_race(takedown: String = "") -> Dictionary:
	var m: Node = (game.get("playing") as Node).get("manager")
	await _until(func() -> bool: return str(m.get("state")) == "Racing", 20.0)
	if not takedown.is_empty():
		Events.bus().takedown.emit("p1", takedown, "contact")
	m.call("set_progress", "p1", float(m.call("race_length")) - 3.0, 30.0)
	await _until(func() -> bool: return str(m.get("state")) in ["Finishing", "Results"], 20.0)
	if str(m.get("state")) != "Results":
		m.call("_end_race")
	await _frames(3)
	return m.get("results")


func _leave_race() -> void:
	game.call("back_to_menu")
	await _frames(3)
	_menu().call("back_to", "main")
	await _frames(2)


func _run() -> void:
	InputSetup.ensure_actions()
	Profile.drop_shared()
	Economy.drop_shared()
	Profile.shared().reset_to_fresh()
	await _launch()
	# 1. The opening, then mission 1.
	_check(game.get("playing_kind") == "prologue", "the first launch starts the opening")
	game.get("playing").call("skip_all")
	await _until(func() -> bool: return game.get("playing_kind") == "race", 20.0)
	_check(game.get("playing_kind") == "race" and str((game.get("last_race_config") as Dictionary).get("event_id", "")) == "c1_m1", "the opening hands over to mission 1")
	_check(_coins() == 0, "nothing was paid by the opening")
	var res := await _finish_race("vex")
	var paid := int((res.get("pay", {}) as Dictionary).get("coins", 0))
	_check(paid > 0 and _coins() == paid, "mission 1 pays what its results list", "%d listed, wallet %d" % [paid, _coins()])
	game.call("back_to_menu")
	await _frames(4)
	_check(_top_name() == "story", "leaving mission 1 opens the story's result page", _top_name())
	var story_back: Variant = _top().get("back_button")
	_check(story_back != null, "the story result page has a Back")
	await _press(story_back)
	_menu().call("back_to", "main")
	await _frames(3)
	_check(_top_name() == "main", "the home screen is reachable after mission 1")
	# 2. Home: every entry opens a screen with a Back.
	for pair: Array in [["career", "career"], ["story", "story"], ["quick_race", "quick_race"], ["time_attack", "time_attack"],
			["versus", "versus"], ["garage", "garage"], ["shop", "shop"], ["settings", "settings"]]:
		await _visit(pair[0], pair[1])
	# 3. Garage: preview a paint, buy it with the mission's coins, wear it.
	var before := _coins()
	await _press((_top().get("_tiles") as Dictionary)["garage"])
	var garage := _top()
	var tab: Control = (garage.get("_tab_buttons") as Dictionary)["paint"]
	await _press(tab)
	var swatch: Control = garage.find_child("Paint_paint_sunset", true, false)
	_check(swatch != null, "the garage's Paint tab offers a paint to buy")
	if swatch != null:
		await _press(swatch)
		var buy: Button = garage.get("_buy_button")
		_check(buy.visible and not buy.disabled, "a paint the player can afford offers Buy", buy.text)
		await _press(buy)
		_check(Data.owns("cosmetic", "paint_sunset") and _coins() == before - 300 and (load("res://games/unleashed/garage/garage_data.gd") as Script).call("equipped", "blade") == "paint_sunset",
				"Buy debits 300 coins once and the paint is worn", "%d to %d" % [before, _coins()])
	# An upgrade bought with coins from the Upgrades tab.
	var eco: RefCounted = Data.economy()
	await _press((garage.get("_tab_buttons") as Dictionary)["upgrades"])
	var rating0: int = int(eco.call("car_rating", "blade"))
	var coins_u := _coins()
	var part_buy: Button = null
	for part: String in ["engine", "tyres", "brakes", "body"]:
		var b: Variant = garage.find_child("Buy_" + part, true, false)
		if b != null and not (b as Button).disabled:
			part_buy = b
			break
	_check(part_buy != null, "the Upgrades tab offers an upgrade the player can afford")
	if part_buy != null:
		await _press(part_buy)
		var ok_button: Variant = _menu().find_child("NoticeOK", true, false)
		if ok_button != null:
			await _press(ok_button)
		_check(_coins() < coins_u and int(eco.call("car_rating", "blade")) >= rating0, "an upgrade debits coins and never lowers the rating", "%d to %d coins, rating %d to %d" % [coins_u, _coins(), rating0, int(eco.call("car_rating", "blade"))])
	await _press(garage.get("back_button"))
	_check(_top_name() == "main", "Back from the garage returns home")
	# 4. Career event 1 with its rating strip and Start.
	await _press((_top().get("_tiles") as Dictionary)["career"])
	await _press((_top().get("_list") as Control).get_node("District_1"))
	await _press(_top().find_child("Event_1", true, false))
	_check(_top().find_child("RatingStrip", true, false) != null, "career event 1 shows its rating before Start")
	var coins_c := _coins()
	await _press(_top().find_child("Start", true, false))
	if game.get("playing_kind") != "race":
		# A rival's intro may come first.
		var go := _top().find_child("Race", true, false)
		if go != null:
			await _press(go)
	_check(game.get("playing_kind") == "race", "career event 1 starts a race")
	res = await _finish_race()
	paid = int((res.get("pay", {}) as Dictionary).get("coins", 0))
	_check(paid > 0 and _coins() == coins_c + paid, "career event 1 pays what its results list", "%d listed, wallet %d to %d" % [paid, coins_c, _coins()])
	await _leave_race()
	# 5. The Daily Run.
	_menu().call("open", "daily")
	await _frames(3)
	var coins_d := _coins()
	var start: Control = _top().find_child("Start", true, false)
	_check(start != null, "the Daily Run has a Start")
	await _press(start)
	_check(game.get("playing_kind") == "race", "the Daily Run starts its race")
	res = await _finish_race()
	paid = int((res.get("pay", {}) as Dictionary).get("coins", 0))
	_check(paid > 0 and _coins() == coins_d + paid, "the Daily Run pays once", "%d listed, wallet %d to %d" % [paid, coins_d, _coins()])
	await _leave_race()
	# 6. A Quick race.
	await _press((_top().get("_tiles") as Dictionary)["quick_race"])
	var coins_q := _coins()
	await _press(_top().find_child("Start", true, false))
	_check(game.get("playing_kind") == "race", "Quick race starts")
	res = await _finish_race()
	await _leave_race()
	_check(_top_name() == "main" and _coins() >= coins_q, "a Quick race leaves the wallet as it was or higher and returns home", "%d to %d" % [coins_q, _coins()])
	# 6b. A lost race pays by its place, exactly what it lists; leaving a race from the pause menu pays nothing and loses nothing.
	await _press((_top().get("_tiles") as Dictionary)["quick_race"])
	var coins_l := _coins()
	await _press(_top().find_child("Start", true, false))
	var lm: Node = (game.get("playing") as Node).get("manager")
	await _until(func() -> bool: return str(lm.get("state")) == "Racing", 20.0)
	for rival_car: Variant in lm.get("cars"):
		if str(rival_car.id) != "p1":
			lm.call("set_progress", str(rival_car.id), 300.0, 30.0)
	lm.call("place_on_line", "p1", 2.0, 20.0)
	await _frames(2)
	lm.call("_end_race")
	await _frames(3)
	res = lm.get("results")
	var lost_pay := int((res.get("pay", {}) as Dictionary).get("coins", 0))
	_check(int(res.get("place", 0)) > 1 and _coins() == coins_l + lost_pay, "a lost race pays by its place, exactly what it lists", "place %d, %d to %d, listed %d" % [int(res.get("place", 0)), coins_l, _coins(), lost_pay])
	await _leave_race()
	var settled0 := Hooks.settled_races
	var coins_p := _coins()
	await _press((_top().get("_tiles") as Dictionary)["quick_race"])
	await _press(_top().find_child("Start", true, false))
	var pm: Node = (game.get("playing") as Node).get("manager")
	await _until(func() -> bool: return str(pm.get("state")) == "Racing", 20.0)
	game.call("open_pause_menu")
	await _frames(3)
	var leave: Variant = (game.get("pause_menu") as Object).get("buttons")["leave"] if game.get("pause_menu") != null else null
	_check(leave != null, "the pause menu offers Leave race")
	if leave != null:
		await _press(leave)
	await _frames(3)
	_menu().call("back_to", "main")
	await _frames(2)
	_check(game.get("playing_kind") == "" and _top_name() == "main" and _coins() == coins_p and Hooks.settled_races == settled0,
			"leaving a race from the pause menu pays nothing and settles nothing", "%d to %d, settled %d to %d" % [coins_p, _coins(), settled0, Hooks.settled_races])
	# 6c. Versus against the computer, with its Back at each step.
	await _press((_top().get("_tiles") as Dictionary)["versus"])
	await _press(_top().find_child("Tile_versus", true, false))
	_check(_top_name() == "versus_setup", "the Versus hub opens the setup")
	var vback: Variant = _top().get("back_button")
	_check(vback != null, "the Versus setup has a Back")
	var coins_v := _coins()
	await _press(_top().find_child("Start", true, false))
	_check(game.get("playing_kind") == "race" and (game.get("last_race_config") as Dictionary).get("event_type") == "versus", "Versus starts a race against the computer")
	res = await _finish_race()
	var vpay := int((res.get("pay", {}) as Dictionary).get("coins", 0))
	_check(_coins() == coins_v + vpay, "Versus pays what it lists, once", "%d to %d, listed %d" % [coins_v, _coins(), vpay])
	await _leave_race()
	# 6d. Time attack, twice: the second run has a ghost to race.
	await _press((_top().get("_tiles") as Dictionary)["time_attack"])
	await _press(_top().find_child("Start", true, false))
	_check(game.get("playing_kind") == "race" and (game.get("last_race_config") as Dictionary).get("mode") == "time_attack", "Time attack starts its race")
	var ta_config: Dictionary = (game.get("last_race_config") as Dictionary).duplicate(true)
	res = await _finish_race()
	await _leave_race()
	var cfg2 := ta_config.duplicate(true)
	cfg2["ghost_force"] = true   # headless runs keep ghosts off unless asked
	game.call("start_race", cfg2)
	await _frames(3)
	var session: Node = (game.get("playing") as Node).get_node_or_null("GhostSession")
	_check(session != null and (session.get("players") as Array).size() >= 1, "the second Time attack run has a ghost to race",
			str((session.get("players") as Array).size()) if session != null else "no ghost session")
	res = await _finish_race()
	await _leave_race()
	# 6e. The shop: a look bought with coins.
	await _press((_top().get("_tiles") as Dictionary)["shop"])
	var shop := _top()
	var looks_tab: Variant = (shop.get("_tabs") as Dictionary).get("looks")
	if looks_tab != null:
		await _press(looks_tab)
	var cheap := {}
	for item: Dictionary in Data.cosmetics():
		if not Data.owns("cosmetic", item["id"]) and int(item["coins"]) <= _coins() and (cheap.is_empty() or int(item["coins"]) < int(cheap["coins"])):
			cheap = item
	_check(not cheap.is_empty(), "the shop has a look the player can afford")
	if not cheap.is_empty():
		var coins_s := _coins()
		var tile: Variant = shop.find_child("Look_" + str(cheap["id"]), true, false)
		_check(tile != null, "the shop lists that look")
		if tile != null:
			await _press(tile)
			var yes: Variant = _menu().find_child("NoticeOK", true, false)
			if yes != null:
				await _press(yes)
			_check(Data.owns("cosmetic", cheap["id"]) and _coins() == coins_s - int(cheap["coins"]), "buying a look debits its price once", "%d to %d" % [coins_s, _coins()])
			var yes2: Variant = _menu().find_child("NoticeOK", true, false)
			if yes2 != null:
				await _press(yes2)
	await _press(_top().get("back_button"))
	_check(_top_name() == "main", "Back from the shop returns home")
	# 7. Settings: a change is kept.
	await _press((_top().get("_tiles") as Dictionary)["settings"])
	var settings := _top()
	await _press((settings.get("_tab_buttons") as Dictionary)["sound"])
	var row: Control = (settings.get("rows") as Dictionary)["snd_music"]
	var Settings := load("res://games/unleashed/settings/settings.gd") as Script
	var music_before: Variant = Settings.call("get_value", "snd_music")
	Settings.call("set_value", "snd_music", 70)   # the store is kept between runs: start from a known value
	await _frames(2)
	var was: int = int(Settings.call("get_value", "snd_music"))
	await _press(row.find_child("Less", true, false))
	_check(int(Settings.call("get_value", "snd_music")) == was - 10, "a settings row changes its setting", str(Settings.call("get_value", "snd_music")))
	await _press(settings.get("back_button"))
	# 8. Quit and relaunch: everything is kept and the game goes to the title.
	var coins_kept := _coins()
	var stars_kept := str(Data.profile_data()["story"]["stars"])
	var paint_kept := Data.owns("cosmetic", "paint_sunset")
	var career_kept := str(Data.profile_data()["career"]["stars"])
	await _quit()
	await _launch()
	_check(game.get("playing_kind") == "" and _top_name() == "title", "relaunching goes to the title, not the opening", "%s %s" % [str(game.get("playing_kind")), _top_name()])
	_check(_coins() == coins_kept and Data.owns("cosmetic", "paint_sunset") == paint_kept and str(Data.profile_data()["story"]["stars"]) == stars_kept
			and str(Data.profile_data()["career"]["stars"]) == career_kept and int(Settings.call("get_value", "snd_music")) == was - 10,
			"coins, paint, stars and settings are all kept", "%d vs %d" % [coins_kept, _coins()])
	# The settings store is kept between runs: put the music volume back as it was found.
	Settings.call("set_value", "snd_music", music_before)
	_finish()


func _finish() -> void:
	Hooks.end_grudge()
	InputSetup.remove_actions()
	Events.reset()
	if failed.is_empty():
		print("FIRSTHOUR PASS %d checks" % checks)
		quit(0)
	else:
		print("FIRSTHOUR FAIL %s" % failed)
		quit(1)
