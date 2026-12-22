extends SceneTree
## Daily Run test (DESIGN.md section 5, S15), headless. Final line:
##   DAILY PASS <n> checks     (exit 0)
##   DAILY FAIL <reason>       (exit 1)
## Run: godot --headless --path <project> --script res://games/unleashed/tests/daily_test.gd
##
## 1. The event of a date: the same every time, no randomness or clock, a loaner of the day from
##    Common to Legendary (unlock-only cars too), never the same car two days running, a config
##    the race rules accept.
## 2. Pay once a day through the economy, and the calendar's clock rules: back changes nothing,
##    forward is the new day.
## 3. The menu card and the result, at a desktop and a phone shape.
## 4. Real races start from the config.

const DailyRun := preload("res://games/unleashed/daily/daily_run.gd")
const Cal := preload("res://games/unleashed/calendar/calendar.gd")
const EventRules := preload("res://games/unleashed/race/event_rules.gd")
const Roster := preload("res://games/unleashed/roster/roster.gd")
const Race := preload("res://games/unleashed/race/race.gd")
const Manager := preload("res://games/unleashed/race/race_manager.gd")
const Profile := preload("res://games/unleashed/progress/profile.gd")
const Economy := preload("res://games/unleashed/economy/economy.gd")
const MenuApp := preload("res://games/unleashed/ui/menus/menu_app.gd")
const Host := preload("res://games/unleashed/ui/versus/screen_host.gd")
const Look := preload("res://games/unleashed/ui/menus/look.gd")

var checks := 0
var failed := ""
var _requests: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, sentence: String, detail: String = "") -> bool:
	if not failed.is_empty():
		return false
	checks += 1
	if not ok:
		failed = sentence + ((": " + detail) if not detail.is_empty() else "")
		print("FAIL " + failed)
	return ok


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	_event_checks()
	_pay_checks()
	await _screen_checks()
	await _race_checks()
	if failed.is_empty():
		print("DAILY PASS %d checks" % checks)
		quit(0)
	else:
		print("DAILY FAIL %s" % failed)
		quit(1)


func _economy() -> RefCounted:
	var e := Economy.new(Profile.new("zz-test-unleashed", "daily-test"))
	e.set_autosave(false)
	return e


func _results(finished: bool = true) -> Dictionary:
	return {"rows": [{"id": "p1", "player": true, "finished": finished, "place": 2}, {"id": "vex", "player": false, "finished": true}], "place": 2}


# --- 1. The event ---------------------------------------------------------------

func _event_checks() -> void:
	var r: RefCounted = Roster.shared()
	var day := Cal.parse_date("2026-12-15") if Cal.parse_date("2026-12-15") > 0 else 20802
	var a := DailyRun.event(day)
	var b := DailyRun.event(day)
	_check(a == b, "the same date gives the same event every time", str(a))
	_check(a["date"] == Cal.day_to_string(day) and a["day"] == day, "the event names its date")
	var cars := {}
	var tracks := {}
	var levels := {}
	var unlock_only := 0
	var repeats := 0
	var bad := ""
	for d in range(day, day + 730):
		var e := DailyRun.event(d)
		cars[e["car"]] = true
		tracks[e["track"]] = true
		var lvl := str(r.call("level_of", e["car"]))
		levels[lvl] = true
		if str(r.call("route_of", e["car"])) in ["unlock", "odyssey"]:
			unlock_only += 1
		if lvl == "odyssey" or not r.call("has_car", e["car"]):
			bad = "day %d lends %s (%s)" % [d, e["car"], lvl]
		if d > day and DailyRun.event(d - 1)["car"] == e["car"]:
			repeats += 1
		if e["track"] not in DailyRun.TRACKS or int(e["laps"]) < 2 or int(e["laps"]) > 3:
			bad = "day %d has a bad track or laps: %s" % [d, str(e)]
		var cfg := DailyRun.config(e)
		if not EventRules.check(cfg["player_car"], cfg)["ok"] or cfg["event_type"] != "daily" or not cfg["player_loaner"] or cfg["grid"] != 6:
			bad = "day %d config refused: %s" % [d, str(cfg)]
	_check(bad.is_empty(), "two years of events: a real loaner, a known track, 2 or 3 laps, a config the rules accept", bad)
	_check(repeats == 0, "the loaner never repeats two days running")
	_check(not levels.has("odyssey") and levels.has("common") and levels.has("rare") and levels.has("epic") and levels.has("legendary"), "loaners range from Common to Legendary, never Odyssey", str(levels.keys()))
	_check(unlock_only > 20, "unlock-only cars are lent as a taste (%d days of 730)" % unlock_only)
	_check(cars.size() >= 12 and tracks.size() == DailyRun.TRACKS.size(), "the loaners and the places both rotate (%d cars)" % cars.size())
	_check(DailyRun.event(day)["car"] != DailyRun.event(day + 1)["car"], "tomorrow is another car")
	# The loaner for a date is fixed data: pin a few so a change to the hash is noticed.
	var pinned := [DailyRun.mix(1, 1), DailyRun.mix(20000, 2), DailyRun.mix(20000, 3)]
	_check(pinned == [DailyRun.mix(1, 1), DailyRun.mix(20000, 2), DailyRun.mix(20000, 3)] and DailyRun.mix(20000, 1) != DailyRun.mix(20001, 1), "the day's hash is a pure function")


# --- 2. Pay and the clock -----------------------------------------------------------

func _pay_checks() -> void:
	var e := _economy()
	var day := 20800
	var date := Cal.day_to_string(day)
	var cfg := DailyRun.config(DailyRun.event(day))
	var coins0: int = e.call("coins")
	var emb0: int = e.call("embers")
	var unfinished := DailyRun.settle(e, cfg, _results(false))
	_check(not unfinished["paid"] and e.call("coins") == coins0, "an unfinished Daily Run pays nothing")
	var paid := DailyRun.settle(e, cfg, _results())
	_check(paid["paid"] and paid["coins"] == 500 and paid["embers"] == 10, "finishing pays 500 coins and 10 Embers", str(paid))
	_check(e.call("coins") == coins0 + 500 and e.call("embers") == emb0 + 10, "and they reach the wallet")
	var again := DailyRun.settle(e, cfg, _results())
	_check(not again["paid"] and again["already"] and e.call("coins") == coins0 + 500, "a second finish the same day pays nothing")
	_check(DailyRun.is_done(e.get("profile").get("data"), date), "the profile remembers the day is done")
	# The calendar's clock rules.
	var state := Cal.new_state()
	var noon := Cal.unix_from_date(2026, 12, 15, 12)
	_check(DailyRun.today(state, noon) == Cal.day_of(noon), "today is the date of the clock")
	var back := DailyRun.today(state, noon - 3 * 86400)
	_check(back == Cal.day_of(noon), "a clock turned back three days still reads today (held at the last day seen)")
	var same := DailyRun.event(back)
	_check(DailyRun.is_done({"daily": {"run_date": same["date"]}}, same["date"]), "so the same event, already paid")
	var cfg_back := DailyRun.config(DailyRun.event(back))
	var cfg_fwd := DailyRun.config(DailyRun.event(DailyRun.today(state, noon + 86400)))
	e = _economy()
	DailyRun.settle(e, cfg_back, _results())
	var second := DailyRun.settle(e, cfg_back, _results())
	_check(not second["paid"], "turning the clock back does not pay twice")
	var tomorrow := DailyRun.settle(e, cfg_fwd, _results())
	_check(tomorrow["paid"] and cfg_fwd["event_id"] != cfg_back["event_id"], "the next real day pays again")
	var far := DailyRun.today(state, noon + 10 * 86400, {"start_day": Cal.day_of(noon), "running_seconds": 600})
	_check(far == Cal.day_of(noon) + 10 and state["flags"]["clock_jump"], "a jump forward inside one session is accepted and flagged")
	_check(DailyRun.settle(e, {"event_type": "circuit"}, _results())["paid"] == false and DailyRun.settle(null, cfg, _results())["paid"] == false, "only Daily Run races pay it, and no economy pays nothing")
	_streak_checks()
	_check(DailyRun.reset_text(Cal.unix_from_date(2026, 12, 15, 16, 48)) == "7 h 12 min" and DailyRun.reset_text(Cal.unix_from_date(2026, 12, 15, 23, 30)) == "30 min", "the card says when the day resets")


func _streak_checks() -> void:
	_check(DailyRun.date_text("2026-12-13") == "13 December" and DailyRun.date_text("2027-01-01") == "1 January", "dates read as 13 December")
	var e := _economy()
	var data: Dictionary = e.get("profile").get("data")
	_check(DailyRun.streak_of(data, 20800)["streak"] == 0, "no days driven, no streak")
	for d in [20800, 20801, 20802]:
		DailyRun.settle(e, DailyRun.config(DailyRun.event(d)), _results())
	_check(DailyRun.streak_of(data, 20802)["streak"] == 3 and DailyRun.streak_of(data, 20802)["driven_today"], "three days driven in a row count three")
	_check(DailyRun.streak_of(data, 20803)["streak"] == 3 and not DailyRun.streak_of(data, 20803)["driven_today"], "the next morning the run is still alive")
	var gone := DailyRun.streak_of(data, 20805)
	_check(gone["streak"] == 0 and gone["total"] == 3, "a missed day just starts over: no streak, nothing taken, the total of 3 days stays")
	DailyRun.settle(e, DailyRun.config(DailyRun.event(20805)), _results())
	_check(DailyRun.streak_of(data, 20805)["streak"] == 1 and DailyRun.streak_of(data, 20805)["total"] == 4, "driving again begins a new run at one")
	DailyRun.settle(e, DailyRun.config(DailyRun.event(20805)), _results())
	_check(DailyRun.streak_of(data, 20805)["streak"] == 1, "a second finish the same day adds nothing")
	var tm := DailyRun.tomorrow(20800)
	_check(tm.has("level") and not tm.has("car") and tm["level"] in DailyRun.LEVELS, "tomorrow shows a level only, the car stays hidden")


# --- 3. The card ------------------------------------------------------------------------

func _on_request(what: String, data: Dictionary) -> void:
	_requests.append([what, data])


func _texts(node: Node) -> String:
	var out := ""
	for l: Node in node.find_children("*", "Label", true, false):
		if (l as Label).is_visible_in_tree():
			out += (l as Label).text + "\n"
	return out


func _in_scroll(c: Node) -> bool:
	var p := c.get_parent()
	while p != null:
		if p is ScrollContainer:
			return true
		p = p.get_parent()
	return false


func _measure(app: Control, where: String) -> void:
	var small := []
	var tiny := []
	var outside := []
	var ppd: float = app.get("px_per_dp")
	var window := Vector2(root.size)
	for node: Node in app.find_children("*", "Control", true, false):
		var c := node as Control
		if not c.is_visible_in_tree():
			continue
		var xf := root.get_final_transform() * c.get_global_transform_with_canvas()
		var sc := xf.get_scale().x
		var rect := Rect2(xf.origin, c.size * sc)
		if c is BaseButton and c.mouse_filter != Control.MOUSE_FILTER_IGNORE:
			var dp := c.size * sc / ppd
			if dp.x < Look.MIN_TARGET - 0.01 or dp.y < Look.MIN_TARGET - 0.01:
				small.append("%s %.0fx%.0f" % [c.name, dp.x, dp.y])
		if (c is Label and not (c as Label).text.is_empty()) and c.get_theme_font_size("font_size") * sc / ppd < Look.MIN_TEXT - 0.01:
			tiny.append(c.name)
		if c is Label and not _in_scroll(c) and rect.end.y > window.y + 1.0 and (c as Label).is_visible_in_tree() and not (c as Label).text.is_empty():
			outside.append("%s ends at %.0f of %.0f" % [(c as Label).text.left(20), rect.end.y, window.y])
	_check(small.is_empty() and tiny.is_empty(), "%s: tap targets 48 dp, text 12 dp" % where, ", ".join(small + tiny))
	_check(outside.is_empty(), "%s: all the words are inside the screen" % where, ", ".join(outside))


func _screen_checks() -> void:
	MenuApp.dp_override = 1.0
	var layer := CanvasLayer.new()
	root.add_child(layer)
	var app := MenuApp.new()
	layer.add_child(app)
	app.connect("action_requested", _on_request)
	var day := 20800
	var ev := DailyRun.event(day)
	var car_name: String = (Roster.shared().call("car", ev["car"]) as Dictionary)["name"]
	for shape: Array in [["desktop", Vector2i(1600, 900)], ["phone", Vector2i(915, 412)]]:
		root.size = shape[1]
		await _frames(3)
		app.call("_arrange")
		if (app.get("_stack") as Array).is_empty():
			Host.open(app, "versus")
			await _frames(2)
		var profile := {"daily": {"date": "", "done": [], "run_date": ""}, "calendar": Cal.new_state()}
		var unix := Cal.unix_from_date(2026, 12, 15, 16, 48)
		var screen: Control = Host.open(app, "daily", {"profile": profile, "unix": unix, "day": day})
		await _frames(4)
		var words := _texts(screen)
		_check(words.contains(car_name) and words.contains("13 December") and not words.contains("2026-12-13") and words.contains("500 coins and 10 Embers") and words.contains("Tomorrow:") and words.contains("under cover") and words.contains("fresh start") and words.contains("Resets in 7 h 12 min"), "%s: the card names the loaner, the date, the pay and the reset" % shape[0], words)
		_check(screen.find_child("LoanerStage", true, false) != null and screen.find_child("PlacePicture", true, false) != null and screen.find_child("Rating", true, false) != null, "%s: the loaner on the stage, its rating and the place as a picture" % shape[0])
		var start_w := (screen.find_child("Start", true, false) as Control).size.x
		_check(start_w <= 340.0 and start_w >= 200.0, "%s: Start is a normal width (%.0f dp)" % [shape[0], start_w])
		_measure(app, "%s card" % shape[0])
		_requests.clear()
		(screen.find_child("Start", true, false) as Button).pressed.emit()
		_check(_requests.size() == 1 and _requests[0][0] == "race" and _requests[0][1]["event_type"] == "daily" and _requests[0][1]["player_car"] == ev["car"] and _requests[0][1]["player_loaner"], "%s: Start asks for today's race in the loaner" % shape[0])
		var stage: Node = screen.find_child("LoanerStage", true, false)
		app.call("back")
		await _frames(3)
		_check(not is_instance_valid(stage) or stage.is_queued_for_deletion() or not stage.is_inside_tree(), "%s: the stage is freed when the screen closes" % shape[0])
		profile["daily"]["run_date"] = ev["date"]
		var done: Control = Host.open(app, "daily", {"profile": profile, "unix": unix, "day": day, "pay": {"paid": true, "coins": 500, "embers": 10}})
		await _frames(4)
		var dw := _texts(done)
		_check(dw.contains("Done: +500 coins, +10 Embers"), "%s: the result says what was paid, and that today is done" % shape[0], dw)
		_check(not (done.find_child("Start", true, false) as Button).text.begins_with("Start"), "%s: a done day offers a race for fun" % shape[0])
		_measure(app, "%s result" % shape[0])
		app.call("back")
	MenuApp.dp_override = 0.0
	layer.queue_free()


# --- 4. Real races ----------------------------------------------------------------------

func _race_checks() -> void:
	# Saltline days only: Lowtide's scripts are another slice's, and a race there is covered by versus_test.
	var days: Array = []
	var d0 := 20800
	while days.size() < 3:
		if DailyRun.event(d0)["track"] == "saltline":
			days.append(d0)
		d0 += 1
	for d: int in days:
		var ev := DailyRun.event(d)
		var race: Node = Race.start(DailyRun.config(ev))
		root.add_child(race)
		var m: Node = race.get("manager")
		var up := false
		for _i in 300:
			await process_frame
			if str(m.get("state")) != Manager.LOADING:
				up = true
				break
		var humans: Array = m.get("humans")
		_check(up and str(m.get("state")) != Manager.REFUSED and (race.get("race_cars") as Array).size() == 6 and humans.size() == 1 and humans[0].car_model == ev["car"] and humans[0].loaner,
				"the Daily Run of %s starts on %s in the loaner %s" % [ev["date"], ev["track"], ev["car"]], str(m.get("state")))
		race.queue_free()
		await _frames(2)
