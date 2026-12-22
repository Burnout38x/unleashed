extends RefCounted
## Where the finished slices meet a live race, in one place. race/race.gd calls attach() each
## time it builds a race (so a restart gets fresh hooks), main.gd calls prepare_career() and
## the grudge helpers; nothing else knows about rivals, versus pay or the catch up handicap.
##
##   attach(race, manager, race_cars, config)
##     catch up      config "catch_up" "light" | "strong": local/catch_up.gd on the race
##     rivals        career races: race/race_tracker watches the bus; at the results the grudge
##                   changes are added once and each takedown of a driver is paid (the district's
##                   Rival double)
##     versus, local the results are paid once by versus/pay.gd
##     grudge        a Grudge match sprint is recorded; the first win of the match settles the grudge
##   Each hook runs once per race build (the results signal is connected one shot).
## The results dictionary gains: "pay" {coins, embers, mastery}, "rivals" {id: {delta, grudge}},
## "grudge_text" (a line for the results screen: Grudge match and Odyssey trial outcomes).
## Later slices (gadgets, crashes, Odyssey, the opening) add their hook here.

const Rivals := preload("res://games/unleashed/rivals/rivals.gd")
const Tracker := preload("res://games/unleashed/rivals/race_tracker.gd")
const Pay := preload("res://games/unleashed/versus/pay.gd")
const CatchUp := preload("res://games/unleashed/local/catch_up.gd")
const CalendarRules := preload("res://games/unleashed/calendar/calendar.gd")
const Story := preload("res://games/unleashed/story/story.gd")
const GhostStore := preload("res://games/unleashed/ghost/ghost_store.gd")
const DailyRun := preload("res://games/unleashed/daily/daily_run.gd")
const Data := preload("res://games/unleashed/ui/menus/game_data.gd")

## The Grudge match in progress (rivals/grudge_match.gd), or null.
static var grudge: RefCounted = null
## What the last settlement did (tests read it): {kind, paid, ...}.
static var last := {}
## How many races were settled since the game started (tests check a race pays once).
static var settled_races := 0


## The race for an Odyssey trial (what ui/odyssey/odyssey_screen.gd asks for with "odyssey_trial"):
## the goal's mode, cap and difficulty on a track variant of the window; the loaner car in the final
## race; a Grudge sprint against the current Rival in the Grudge trial. The trial rides along in
## "odyssey" so the results can be judged.
static func trial_config(trial: Dictionary) -> Dictionary:
	var goal: Dictionary = trial.get("goal", {})
	var mode := str(goal.get("mode", "circuit"))
	var tracks: Array = Data.tracks()
	var track: String = str(tracks[(CalendarRules.variant_index(int(trial.get("window_number", 0)), int(trial.get("trial_index", 1)) - 1, tracks.size()))]) if not tracks.is_empty() else "saltline"
	var car := str(trial.get("loaner", ""))
	var config := {"mode": "circuit", "laps": 3, "difficulty": str(trial.get("difficulty", "pro")), "track": track,
			"seed": int(trial.get("variant_seed", 1)) % 100000 + 1, "player_car": car if not car.is_empty() else Data.selected_car(),
			"player_loaner": not car.is_empty(), "event_type": "odyssey_trial", "event_id": str(trial.get("trial_id", "")),
			"odyssey": trial.duplicate(true), "skills": "on"}
	var cap := str(trial.get("cap", ""))
	if cap in ["common", "rare", "epic", "legendary", "odyssey"]:
		config["level_cap"] = cap
	match mode:
		"knockout":
			config["mode"] = "knockout"
			config.erase("laps")
		"time_attack":
			config["mode"] = "time_attack"
			config["skills"] = "pure"
			config.erase("level_cap")
		"hover_only":
			config["drive_rule"] = "hover"
		"grudge":
			var rv: RefCounted = Rivals.shared()
			for d in range(1, 6):
				if not str(rv.call("rival_for", d)).is_empty():
					var g: Dictionary = rv.call("match_config", d, config["player_car"], config["difficulty"], config["seed"], track)
					for k: String in ["layout", "laps", "cars", "rival", "grid", "opponents", "level_cap"]:
						config[k] = g[k]
					break
	return config


## Whether a finished trial race met its goal: place, max place, takedowns and the medal. The
## goal's "last at the end of lap one" and "slipstream cells" cannot be read from the results.
static func trial_met(goal: Dictionary, results: Dictionary) -> bool:
	var place := int(results.get("place", 0))
	if goal.has("place") and place != int(goal["place"]):
		return false
	if goal.has("max_place") and (place < 1 or place > int(goal["max_place"])):
		return false
	var humans: Array = results.get("humans", [])
	if goal.has("min_takedowns") and (humans.is_empty() or int(humans[0].get("takedowns", 0)) < int(goal["min_takedowns"])):
		return false
	if goal.has("medal"):
		var order := ["bronze", "silver", "gold", "unleashed"]
		if order.find(str(results.get("medal", ""))) < order.find(str(goal["medal"])) or str(results.get("medal", "")).is_empty():
			return false
	return true


## A career race config with its district's Rival, or the same config when there is none.
static func prepare_career(config: Dictionary) -> Dictionary:
	var out := config.duplicate(true)
	var d := int(out.get("district", 0))
	if d > 0:
		var rival := str(Rivals.shared().rival_for(d))
		if not rival.is_empty():
			out["rival"] = rival
	return out


## Begins (or continues) the Grudge match for a "grudge" config; returns the config to race.
static func begin_grudge(config: Dictionary) -> Dictionary:
	var id := str(config.get("rival", ""))
	if grudge == null or str(grudge.get("driver")) != id or bool(grudge.call("over")):
		grudge = Rivals.shared().begin_match(int(config.get("district", 1)))
	return config


static func end_grudge() -> void:
	grudge = null


## The next sprint of the running match as a race config (a new seed), or {} when there is none.
static func next_sprint(config: Dictionary) -> Dictionary:
	if grudge == null or bool(grudge.call("over")):
		return {}
	var out := config.duplicate(true)
	out["seed"] = int(out.get("seed", 1)) + 1
	return out


static func attach(race: Node, manager: Node, race_cars: Array, config: Dictionary) -> void:
	if str(config.get("catch_up", "off")) != "off":
		var cu: Node = CatchUp.new()
		cu.set("manager", manager)
		cu.set("mode", str(config["catch_up"]))
		cu.process_mode = Node.PROCESS_MODE_PAUSABLE
		race.add_child(cu)
	var kind := str(config.get("event_type", ""))
	# "prologue" (the opening's borrowed car) is not in this list on purpose: it earns no coins, Embers or mastery.
	if not kind in ["career", "versus", "local", "grudge", "odyssey_trial", "daily", "story", "quick"]:
		return
	if kind == "daily":
		_roll_daily_ghost(str(config.get("event_id", "")))
	var tracker: RefCounted = null
	if kind == "career":
		tracker = Tracker.new()
		var ids: Array = []
		for rc: Variant in race_cars:
			if str(rc.get("controller")) in ["ai", "rail"]:
				ids.append(str(rc.get("id")))
		tracker.call("arm", ids)
		race.tree_exiting.connect(func() -> void: tracker.call("disarm"))
	if kind == "career":
		Data.economy().call("begin_race")
	manager.connect("results_ready", func(results: Dictionary) -> void: _settle(config, results, tracker, manager),
			Object.CONNECT_ONE_SHOT)


## A Quick race in the player's own car pays like Versus "My garage" (versus/pay.gd: half of the career payout, mastery,
## no stars), but only from three laps up (Knockout always): a one lap race over and over would out-earn the career
## per minute. A borrowed car pays nothing. DESIGN.md 5B.
static func _quick_pays(config: Dictionary) -> bool:
	if str(config.get("event_type", "")) != "quick":
		return true
	if bool(config.get("player_loaner", false)):
		return false
	return str(config.get("mode", "circuit")) == "knockout" or int(config.get("laps", 3)) >= 3


## The Daily Run's ghost is only for its day: when the day changes the saved ghost goes (ghost/WIRING.md).
static func _roll_daily_ghost(event_id: String) -> void:
	var flags: Variant = Data.profile_data().get("flags")
	if not (flags is Dictionary):
		return
	if str((flags as Dictionary).get("daily_ghost", "")) != event_id:
		GhostStore.erase("ghost-daily")
		(flags as Dictionary)["daily_ghost"] = event_id


static func _settle(config: Dictionary, results: Dictionary, tracker: RefCounted, manager: Node) -> void:
	var kind := str(config.get("event_type", ""))
	var eco: RefCounted = Data.economy()
	settled_races += 1
	last = {"kind": kind}
	match kind:
		"versus", "local", "quick":
			var paid: Dictionary = Pay.settle(eco, config, results) if _quick_pays(config) else {"coins": 0, "embers": 0, "mastery": 0}
			_line(results, "Place %d" % int(results.get("place", 0)), paid)
			results["pay"] = paid
			last["paid"] = paid
		"career":
			_settle_career(config, results, tracker, manager)
		"grudge":
			_settle_grudge(config, results)
		"odyssey_trial":
			_settle_trial(config, results)
		"story":
			# The story pays itself: its run hears event_result on the bus (story/story.gd Run). Calling handle_result
			# again here paid every mission twice. This only shows what it paid on the results.
			var out: Variant = Story.shared().get("last_outcome")
			if out is Dictionary and str((out as Dictionary).get("mission", "")) == str(config.get("event_id", "")):
				var sp: Dictionary = (out as Dictionary).get("paid", {})
				_line(results, "Mission", sp)
				results["story_outcome"] = out
				last["paid"] = sp
				last["story"] = out
		"daily":
			var day: Dictionary = DailyRun.settle(eco, config, results)
			_line(results, "Daily Run", day)
			last["paid"] = day
			last["daily"] = day


## One paid line on the results: the reason and what it paid; "pay" keeps the totals.
static func _line(results: Dictionary, reason: String, paid: Dictionary) -> void:
	var c := int(paid.get("coins", 0))
	var e := int(paid.get("embers", 0))
	if c <= 0 and e <= 0:
		return
	var lines: Array = results.get("pay_lines", [])
	lines.append({"reason": reason, "coins": c, "embers": e})
	results["pay_lines"] = lines
	var total: Dictionary = results.get("pay", {})
	results["pay"] = {"coins": int(total.get("coins", 0)) + c, "embers": int(total.get("embers", 0)) + e,
			"mastery": int(total.get("mastery", 0))}


static func _laps_done(results: Dictionary) -> int:
	for r: Dictionary in results.get("rows", []):
		if bool(r.get("player", false)):
			return int(r.get("laps", 0))
	return 0


## A career race pays through the economy as DESIGN.md section 6 says: place (circuit and knockout),
## new stars, the time attack medal, Charge cells, takedowns (the Rival double) and mastery.
static func _settle_career(config: Dictionary, results: Dictionary, tracker: RefCounted, manager: Node) -> void:
	var eco: RefCounted = Data.economy()
	var rv: RefCounted = Rivals.shared()
	var summary: Dictionary = tracker.call("summary")
	tracker.call("disarm")
	var district := int(config.get("district", 0))
	var difficulty := str(config.get("difficulty", "pro"))
	var humans: Array = results.get("humans", [])
	var me: Dictionary = humans[0] if not humans.is_empty() else {}
	var car := str(results.get("car", config.get("player_car", "blade")))
	var loaner := bool(results.get("loaner", false))
	var ctx := {"source": "career", "district": maxi(district, 1), "car": car, "loaner": loaner}
	if district > 0:
		ctx["cap"] = str(rv.call("cap_of", district))
	var mode := str(results.get("mode", "circuit"))
	var place := int(results.get("place", 0))
	var event_id := str(config.get("event_id", ""))
	if mode in ["circuit", "knockout"] and place >= 1:
		_line(results, "%s place" % ["1st", "2nd", "3rd"][place - 1] if place <= 3 else "%dth place" % place,
				eco.call("earn_place", place, difficulty, int(results.get("grid", 8)), ctx))
	var stars := 0
	for got: Variant in results.get("stars", []):
		stars += 1 if bool(got) else 0
	if stars > 0 and not event_id.is_empty():
		_line(results, "New stars", eco.call("earn_stars", event_id, stars))
	if mode == "time_attack" and not str(results.get("medal", "")).is_empty() and not event_id.is_empty():
		_line(results, "%s medal" % str(results["medal"]).capitalize(), eco.call("earn_medal", event_id, str(results["medal"])))
	var cells := int((manager.get("_cells") as Dictionary).get("p1", 0)) if manager.get("_cells") is Dictionary else 0
	var cell_paid := {"coins": 0, "embers": 0}
	for _i in cells:
		var cp: Dictionary = eco.call("earn_charge_cell", ctx)
		cell_paid["embers"] = int(cell_paid["embers"]) + int(cp.get("embers", 0))
	_line(results, "Charge cells", cell_paid)
	# Takedowns: the district's Rival pays double. Paid with the record as it stood before this race.
	var take := {"coins": 0, "embers": 0}
	var took := 0
	for id: String in summary["drivers"]:
		for _i in int(summary["drivers"][id]["took_them_down"]):
			var p: Dictionary = rv.call("takedown_pay", id, district, difficulty, {"source": "career"})
			take["coins"] = int(take["coins"]) + int(p.get("coins", 0))
			take["embers"] = int(take["embers"]) + int(p.get("embers", 0))
			took += 1
	_line(results, "Takedowns", take)
	var changes: Dictionary = rv.call("apply_race", summary)
	results["rivals"] = changes
	var points := int(eco.call("earn_race_mastery", car, cells, int(me.get("takedowns", took)), place >= 1 and place <= 3,
			_laps_done(results), loaner))
	results["mastery"] = points
	var total: Dictionary = results.get("pay", {"coins": 0, "embers": 0})
	total["mastery"] = points
	results["pay"] = total
	last["paid"] = total
	last["changes"] = changes


static func _settle_grudge(config: Dictionary, results: Dictionary) -> void:
	if grudge == null:
		return
	var rv: RefCounted = Rivals.shared()
	var won := int(results.get("place", 0)) == 1
	grudge.call("record_sprint", won)
	var text := "Sprint %d of %d · %s" % [(grudge.get("results") as Array).size(), int(grudge.get("sprints")), str(grudge.call("score_text"))]
	last["won_sprint"] = won
	if bool(grudge.call("won")):
		var s: Dictionary = rv.call("settle", str(grudge.get("driver")))
		results["pay"] = s["paid"]
		last["paid"] = s["paid"]
		last["settled"] = s
		text = "Grudge settled, %s" % str(grudge.call("score_text"))
	elif bool(grudge.call("lost")):
		text = "Grudge match lost, %s" % str(grudge.call("score_text"))
	results["grudge_text"] = text
	last["text"] = text


static func _settle_trial(config: Dictionary, results: Dictionary) -> void:
	var trial: Dictionary = config.get("odyssey", {})
	var met := trial_met(trial.get("goal", {}), results)
	last["trial_met"] = met
	if not met:
		results["grudge_text"] = "Trial not met: %s" % str(trial.get("title", ""))
		return
	var eco: RefCounted = Data.economy()
	var res: Dictionary = eco.call("complete_odyssey_trial", str(trial.get("car", "")), str(trial.get("trial_id", "")))
	last["trial"] = res
	if bool(res.get("ok", false)):
		results["pay"] = res.get("paid", {})
		results["grudge_text"] = "Odyssey car earned" if bool(res.get("granted_now", false)) else "Trial complete: %s" % str(trial.get("title", ""))
	else:
		results["grudge_text"] = "Trial not counted (%s)" % str(res.get("reason", ""))
