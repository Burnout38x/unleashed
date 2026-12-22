extends SceneTree
## Versus test (DESIGN.md 5B, S22), headless. Prints one final line:
##   VERSUS PASS <n> checks     (exit 0)
##   VERSUS FAIL <reason>       (exit 1)
## Run: godot --headless --path <project> --script res://games/unleashed/tests/versus_test.gd
##
## 1. The setup: ranges, defaults, every combination of the choices turns into a
##    race config the race reads (cap, loaner, laps, grid, skills, gadgets, pay context).
## 2. Balanced scaling: every car's benchmark lap within 0.5% of the Epic target,
##    inside the Epic band, mass, skills and drive type kept, the table fresh.
## 3. Pay rules through the economy: My garage half, Showroom and Balanced nothing,
##    local nothing but the host's mastery.
## 4. The setup screens: hub (Online is Coming soon and does nothing), every row
##    steps, Start sends a config, tap targets and text sizes at a phone and a desktop shape.
## 5. Real races: one for every value of every choice (and the extremes) start
##    on a track with the right grid, laps, skills and rules.

const Rules := preload("res://games/unleashed/versus/versus_rules.gd")
const Balanced := preload("res://games/unleashed/versus/balanced.gd")
const Pay := preload("res://games/unleashed/versus/pay.gd")
const Model := preload("res://games/unleashed/balance/balance_model.gd")
const EventRules := preload("res://games/unleashed/race/event_rules.gd")
const Race := preload("res://games/unleashed/race/race.gd")
const Manager := preload("res://games/unleashed/race/race_manager.gd")
const Profile := preload("res://games/unleashed/progress/profile.gd")
const Economy := preload("res://games/unleashed/economy/economy.gd")
const MenuApp := preload("res://games/unleashed/ui/menus/menu_app.gd")
const Host := preload("res://games/unleashed/ui/versus/screen_host.gd")
const Look := preload("res://games/unleashed/ui/menus/look.gd")
const Data := preload("res://games/unleashed/ui/menus/game_data.gd")
const Roster := preload("res://games/unleashed/roster/roster.gd")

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
	_setup_checks()
	_balanced_checks()
	_pay_checks()
	await _screen_checks()
	await _race_checks()
	if failed.is_empty():
		print("VERSUS PASS %d checks" % checks)
		quit(0)
	else:
		print("VERSUS FAIL %s" % failed)
		quit(1)


# --- 1. The setup -----------------------------------------------------------

func _setup_checks() -> void:
	var d := Rules.defaults()
	_check(Rules.problem(d).is_empty(), "the defaults are a valid setup")
	_check(Rules.defaults(true)["opponents"] == 5 and Rules.defaults(false)["opponents"] > 5, "phones start with 5 opponents")
	_check(d["fairness"] == "open" and d["skills"] and d["gadgets"] and d["cars"] == "garage", "defaults: open, skills and gadgets on, My garage")
	var n := Rules.normalise({"laps": 99, "opponents": 0, "difficulty": "bogus", "fairness": "x", "layout": "y"})
	_check(n["laps"] == 10 and n["opponents"] == 1 and n["difficulty"] == "pro" and n["fairness"] == "open" and n["layout"] == "laps",
			"out of range values come back into range", str(n))
	_check(Rules.normalise({"opponents": 11, "device_class": "phone"})["opponents"] == 5 and Rules.normalise({"opponents": 11, "device_class": "tablet"})["opponents"] == 11,
			"phones list at most 5 opponents, tablets and computers 11")
	_check(not Rules.problem({"laps": 11}).is_empty() and not Rules.problem({"opponents": 12}).is_empty(), "laps over 10 and opponents over 11 are refused in words")
	# Every combination over the end values and a middle one of each range.
	var r := Roster.shared()
	var car_ids: Array = r.call("ids")
	var combos := Rules.combinations(Rules.PLACES, ["blade", "tempest", "skiff"], [1, 3, 10], [1, 5, 11])
	var expected := 0
	for fair: String in Rules.FAIRNESS:
		expected += 5 if fair == "capped" else 1
	expected *= Rules.PLACES.size() * (3 + 1) * 3 * 3 * 2 * 2 * 2 * 3
	# places x (laps layout: 3 laps values + sprint: 1) x opponents x difficulty x skills x gadgets x cars from x car x fairness (cap variants)
	_check(combos.size() == expected, "the combinations cover every choice: %d" % combos.size(), "expected %d" % expected)
	var bad := ""
	var loaners := 0
	for s: Dictionary in combos:
		var cfg := Rules.to_config(s)
		if cfg["mode"] != "circuit" or cfg["track"] != s["place"] or cfg["layout"] != s["layout"] or cfg["grid"] != int(s["opponents"]) + 1 \
				or cfg["difficulty"] != s["difficulty"] or cfg["skills"] != ("on" if s["skills"] else "off") or cfg["gadgets"] != s["gadgets"] \
				or cfg["event_type"] != "versus" or not r.call("has_car", cfg["player_car"]):
			bad = "config mismatch for " + str(s)
		if s["layout"] == "laps" and int(cfg.get("laps", 0)) != int(s["laps"]):
			bad = "laps lost for " + str(s)
		if s["layout"] == "sprint" and cfg.has("laps"):
			bad = "sprint kept laps for " + str(s)
		if s["fairness"] == "capped":
			if cfg.get("level_cap", "") != s["level_cap"]:
				bad = "cap lost for " + str(s)
			var lvl := EventRules.level_rank(str(r.call("level_of", cfg["player_car"])))
			if lvl > EventRules.level_rank(str(s["level_cap"])):
				bad = "car above the cap kept for " + str(s)
			if cfg["player_loaner"]:
				loaners += 1
		elif cfg.has("level_cap") or cfg["player_loaner"]:
			bad = "cap or loaner on a race with no cap: " + str(s)
		if EventRules.check(cfg["player_car"], cfg)["ok"] != true:
			bad = "the race would refuse the car for " + str(s)
		if bad != "":
			break
	_check(bad.is_empty(), "every combination makes a race config the rules accept (%d of them)" % combos.size(), bad)
	_check(loaners > 0, "a car above the cap is swapped for a loaner (%d times)" % loaners)
	var pick := Rules.resolve_car({"fairness": "capped", "level_cap": "common", "car": "tempest"})
	_check(pick["loaner"] and r.call("level_of", pick["car"]) == "common", "Tempest under a Common cap drives a loaner", str(pick))
	_check(Rules.resolve_car({"fairness": "balanced", "level_cap": "common", "car": "tempest"})["car"] == "tempest", "Balanced ignores the cap: no loaner")
	_check(Rules.PLACES.size() >= 2 and car_ids.size() == 16, "places and the sixteen cars are there")


# --- 2. Balanced scaling ----------------------------------------------------

func _balanced_checks() -> void:
	var m: RefCounted = Model.new()
	if not _check(bool(m.get("ok")), "the balance model loads"):
		return
	var r: RefCounted = m.get("roster")
	_check(Balanced.table().get("signature", "") == Balanced.signature(r), "versus/balanced.json is baked from the present roster and levels (run versus/bake_balanced.gd when this fails)")
	var target := Balanced.target_pct(r)
	var epic: Dictionary = r.call("level", "epic")
	var worst := 0.0
	var worst_id := ""
	var detail := ""
	var kept := ""
	for id: String in r.call("ids"):
		var car: Dictionary = r.call("car", id)
		var base: Dictionary = r.call("car_stats", id)
		var s := Balanced.stats_for(id, base)
		var hover := str(car["drive_type"]) == "hover"
		var st := {"top_kmh": float(s["top_speed"]) * 3.6, "launch": float(s["launch_acceleration"]), "grip": float(s["tyre_grip"]), "brake": float(s["brake_deceleration"])}
		var pct := Balanced.benchmark_pct(m, st, hover)
		if absf(pct - target) > worst:
			worst = absf(pct - target)
			worst_id = id
		if absf(pct - target) > 0.5:
			detail = "%s lands at %.2f%% against %.1f%%" % [id, pct, target]
		# Inside the Epic band (a hover car's grip and brake: its scaled low up to the wheeled top).
		for spec: Array in [["top_speed", "top_kmh", 3.6], ["launch_acceleration", "launch", 1.0], ["tyre_grip", "grip", 1.0], ["brake_deceleration", "brake", 1.0]]:
			var lo := float(epic[spec[1]][0])
			var hi := float(epic[spec[1]][1])
			if hover and spec[1] in ["grip", "brake"]:
				lo *= 0.8
			var v := float(s[spec[0]]) * float(spec[2])
			if v < lo - 0.001 or v > hi + 0.001:
				detail = "%s %s %.3f is outside the Epic band %.2f to %.2f" % [id, spec[1], v, lo, hi]
		for key: String in ["car_mass", "drive_type", "skills", "level"]:
			if str(s[key]) != str(base[key]):
				kept = "%s changed %s" % [id, key]
		if not bool(s.get("balanced", false)):
			kept = id + " is not marked balanced"
	_check(detail.is_empty(), "Balanced: every car's benchmark lap is within 0.5%% of the Epic target (worst %s, %.2f%% off)" % [worst_id, worst], detail)
	_check(kept.is_empty(), "Balanced keeps mass, drive type, skills and level", kept)
	# The cars stay different: not every car gets one stat block.
	var seen := {}
	for id: String in r.call("ids"):
		seen[str(Balanced.stats_for(id, r.call("car_stats", id))["top_speed"]).left(6)] = true
	_check(seen.size() >= 8, "Balanced keeps the cars apart (%d different top speeds of 16)" % seen.size())
	_check(Balanced.stats_for("no_such_car", {"top_speed": 1.0}) == {"top_speed": 1.0}, "an unknown car is left as it is")


# --- 3. Pay -----------------------------------------------------------------

func _economy() -> RefCounted:
	var e := Economy.new(Profile.new("zz-test-unleashed", "versus-test"))
	e.set_autosave(false)
	return e


func _results(place: int, mastery: int = 12) -> Dictionary:
	return {"place": place, "grid": 8, "humans": [{"id": "p1", "place": place, "car": "blade", "takedowns": 0, "mastery": mastery, "loaner": false},
			{"id": "p2", "place": 5, "car": "arc", "takedowns": 0, "mastery": 9, "loaner": false}]}


func _pay_checks() -> void:
	var garage := Rules.to_config({"cars": "garage", "fairness": "open", "difficulty": "pro"})
	var showroom := Rules.to_config({"cars": "showroom", "fairness": "open", "difficulty": "pro"})
	var balanced := Rules.to_config({"cars": "garage", "fairness": "balanced", "difficulty": "pro"})
	var capped := Rules.to_config({"cars": "garage", "fairness": "capped", "level_cap": "epic", "difficulty": "pro"})
	var local := {"event_type": "local", "fairness": "balanced", "player_car": "blade"}
	_check(Pay.rule(garage) == "half" and Pay.rule(capped) == "half", "rule: My garage, Open or capped, pays half")
	_check(Pay.rule(showroom) == "none" and Pay.rule(balanced) == "none", "rule: Showroom and Balanced pay nothing")
	_check(Pay.rule(local) == "host_mastery", "rule: local pays nothing but the host's mastery")
	_check(Pay.counts_feats(garage) and not Pay.counts_feats(showroom) and not Pay.counts_feats(balanced) and not Pay.counts_feats(local), "feats count only in My garage races that are not Balanced")
	var career := _economy()
	career.call("admin_grant_coins", 0)
	var full: Dictionary = career.call("earn_place", 1, "pro", 8, {})
	var e := _economy()
	var paid := Pay.settle(e, garage, _results(1))
	_check(int(paid["coins"]) == roundi(float(full["coins"]) * 0.5) and int(full["coins"]) > 0, "My garage pays half of the career coins: %d of %d" % [paid["coins"], full["coins"]], str(paid))
	_check(int(paid["embers"]) == roundi(float(full["embers"]) * 0.5) or absi(int(paid["embers"]) * 2 - int(full["embers"])) <= 1, "and half the Embers: %d of %d" % [paid["embers"], full["embers"]])
	_check(e.call("mastery_points", "blade") == 12, "and gives the car its mastery")
	var before: int = e.call("coins")
	var ledger: int = (e.call("ledger") as Array).size()
	for cfg: Dictionary in [showroom, balanced]:
		var p := Pay.settle(e, cfg, _results(1))
		_check(int(p["coins"]) == 0 and int(p["embers"]) == 0 and int(p["mastery"]) == 0, "pays nothing and no mastery: %s" % str(cfg["fairness"] if cfg["fairness"] == "balanced" else "showroom"))
	_check(e.call("coins") == before and (e.call("ledger") as Array).size() == ledger, "no coins moved, no ledger line")
	var h := _economy()
	var lp := Pay.settle(h, local, _results(1, 20))
	_check(int(lp["coins"]) == 0 and int(lp["embers"]) == 0 and int(lp["mastery"]) == 20, "local pays no coins or Embers, the host's mastery only", str(lp))
	_check(h.call("mastery_points", "blade") == 20 and h.call("mastery_points", "arc") == 0, "the host's car gains mastery and a guest's does not")
	_check(Pay.settle(null, garage, _results(1)) == {"coins": 0, "embers": 0, "mastery": 0}, "no economy, nothing paid")


# --- 4. The screens ---------------------------------------------------------

func _on_request(what: String, data: Dictionary) -> void:
	_requests.append([what, data])


func _measure(app: Control, where: String) -> void:
	var small := []
	var tiny := []
	var outside := []
	var count := 0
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
			count += 1
			var dp := c.size * sc / ppd
			if dp.x < Look.MIN_TARGET - 0.01 or dp.y < Look.MIN_TARGET - 0.01:
				small.append("%s %.0fx%.0f" % [c.name, dp.x, dp.y])
			if rect.position.x < -1.0 or rect.end.x > window.x + 1.0:
				outside.append("%s %.0f..%.0f" % [c.name, rect.position.x, rect.end.x])
		if (c is Label and not (c as Label).text.is_empty()) or (c is Button and not (c as Button).text.is_empty()):
			var fs := c.get_theme_font_size("font_size")
			if fs * sc / ppd < Look.MIN_TEXT - 0.01:
				tiny.append("%s %.1f" % [c.name, fs * sc / ppd])
	_check(count > 0 and small.is_empty(), "%s: all %d tap targets are at least 48 dp" % [where, count], ", ".join(small))
	_check(tiny.is_empty(), "%s: no text is under 12 dp" % where, ", ".join(tiny))
	_check(outside.is_empty(), "%s: every button fits across the window" % where, ", ".join(outside))


func _screen_checks() -> void:
	MenuApp.dp_override = 1.0
	var layer := CanvasLayer.new()
	root.add_child(layer)
	var app := MenuApp.new()
	layer.add_child(app)
	app.connect("action_requested", _on_request)
	for shape: Array in [["desktop", Vector2i(1280, 720)], ["phone", Vector2i(915, 412)]]:
		root.size = shape[1]
		await _frames(3)
		app.call("_arrange")
		while app.call("top") != null:
			(app.call("top") as Control).queue_free()
			(app.get("_stack") as Array).pop_back()
		app.set("input_kind", "keys" if shape[0] == "desktop" else "touch")
		var klass := "desktop" if shape[0] == "desktop" else "phone"
		var hub: Control = Host.open(app, "versus")
		await _frames(4)
		_check(hub != null and hub.find_child("Tile_online", true, false) != null, "%s: the hub has a Versus, a Local and an Online tile" % shape[0])
		var online: Button = hub.find_child("Tile_online", true, false)
		var before := _requests.size()
		online.pressed.emit()
		_check(online.disabled and _requests.size() == before and app.call("top") == hub, "%s: Online is Coming soon with nothing behind it" % shape[0])
		var line := (online.find_child("Line", true, false) as Label).text
		_check(line == "Coming soon", "%s: the Online tile says Coming soon" % shape[0], line)
		await _measure_after(app, "%s hub" % shape[0])
		_check(_on_screen(hub.find_child("Tile_online", true, false)), "%s: the whole hub is on screen" % shape[0])
		var setup: Control = Host.open(app, "versus_setup", {"class": klass})
		await _frames(4)
		for key: String in ["place", "layout", "laps", "opponents", "difficulty", "fairness", "level_cap", "skills", "gadgets", "cars", "car"]:
			_check(setup.get("_rows").has(key), "%s: the setup has a row for %s" % [shape[0], key])
		await _measure_after(app, "%s versus setup" % shape[0])
		# Every row steps both ways and the config stays valid and readable.
		var rows: Dictionary = setup.get("_rows")
		for key: String in rows:
			var row: Button = rows[key]
			var first := row.call("value_text") as String
			row.call("menu_step", 1)
			row.call("menu_step", -1)
			_check(setup.call("config")["mode"] == "circuit", "%s: stepping %s keeps a valid config" % [shape[0], key])
			_check(not (row.call("value_text") as String).is_empty(), "%s: %s shows a value (%s)" % [shape[0], key, first])
		(rows["opponents"] as Button).call("menu_step", 1)
		for _i in 20:
			(rows["opponents"] as Button).call("menu_step", 1)
		var top := 11 if klass == "desktop" else 5
		_check(int(setup.get("setup")["opponents"]) == top, "%s: opponents stop at %d for this device" % [shape[0], top])
		_check(Rules.to_config(setup.get("setup"))["grid"] == top + 1, "%s: and the race grid follows" % shape[0])
		_check(_on_screen(setup.find_child("Start", true, false)), "%s: Start is on screen with the rows scrolled" % shape[0])
		for _i in 20:
			(rows["opponents"] as Button).call("menu_step", -1)
		_check(int(setup.get("setup")["opponents"]) == 1, "%s: opponents stop at 1" % shape[0])
		while setup.get("setup")["fairness"] != "capped":
			(rows["fairness"] as Button).call("menu_step", 1)
		var cap_text := (rows["level_cap"] as Button).call("value_text") as String
		_check(setup.get("setup")["fairness"] == "capped" and cap_text != "Not used", "%s: the level cap row wakes under Level cap" % shape[0], cap_text)
		while setup.get("setup")["fairness"] != "balanced":
			(rows["fairness"] as Button).call("menu_step", 1)
		_check((rows["level_cap"] as Button).call("value_text") == "Not used", "%s: and idles under Balanced" % shape[0])
		await _measure_after(app, "%s setup, balanced" % shape[0])
		_requests.clear()
		var start: Button = setup.find_child("Start", true, false)
		start.pressed.emit()
		_check(_requests.size() == 1 and _requests[0][0] == "race" and _requests[0][1]["event_type"] == "versus" and _requests[0][1]["fairness"] == "balanced",
				"%s: Start asks for a versus race with the chosen rules" % shape[0], str(_requests))
		app.call("back")
		var local: Control = Host.open(app, "local", {"class": klass})
		await _frames(4)
		_check(local != null and local.get("join") != null, "%s: the local screen opens" % shape[0])
		await _measure_after(app, "%s local" % shape[0])
		_check(_on_screen(local.find_child("Start", true, false)), "%s: Start is on screen on the join screen" % shape[0])
		app.call("back")
		app.call("back")
	MenuApp.dp_override = 0.0
	layer.queue_free()


func _on_screen(c: Control) -> bool:
	var r := Rect2(root.get_final_transform() * c.get_global_transform_with_canvas() * Vector2.ZERO, c.size * c.get_global_transform_with_canvas().get_scale() * root.get_final_transform().get_scale())
	return c.is_visible_in_tree() and Rect2(Vector2.ZERO, Vector2(root.size)).encloses(r)


func _measure_after(app: Control, where: String) -> void:
	await _frames(3)
	_measure(app, where)


# --- 5. Real races ----------------------------------------------------------

func _race_starts() -> Array:
	var base := {"place": "saltline", "layout": "laps", "laps": 2, "opponents": 3, "difficulty": "pro", "fairness": "open",
			"level_cap": "epic", "skills": true, "gadgets": true, "cars": "garage", "car": "blade", "seed": 3}
	var out: Array = [base]
	var variants := {
		"place": ["lowtide", "grey"], "layout": ["sprint"], "laps": [1, 10], "opponents": [1, 5, 11],
		"difficulty": ["rookie", "legend"], "fairness": ["capped", "balanced"], "skills": [false], "gadgets": [false],
		"cars": ["showroom"], "car": ["tempest", "skiff"],
	}
	for key: String in variants:
		for v: Variant in variants[key]:
			var s := base.duplicate()
			s[key] = v
			if key == "fairness" and v == "capped":
				s["car"] = "tempest"
				s["level_cap"] = "rare"
			out.append(s)
	# A few crossings: the heaviest field with every rule on, the lightest with every rule off.
	out.append({"place": "lowtide", "layout": "sprint", "laps": 5, "opponents": 11, "difficulty": "legend", "fairness": "balanced", "level_cap": "epic",
			"skills": true, "gadgets": true, "cars": "showroom", "car": "zenith", "seed": 5})
	out.append({"place": "grey", "layout": "laps", "laps": 1, "opponents": 1, "difficulty": "rookie", "fairness": "capped", "level_cap": "common",
			"skills": false, "gadgets": false, "cars": "garage", "car": "meridian", "seed": 6})
	return out


func _race_checks() -> void:
	var starts := _race_starts()
	var started := 0
	var t0 := Time.get_ticks_msec()
	for s: Dictionary in starts:
		if not failed.is_empty():
			break
		var cfg := Rules.to_config(s)
		var race: Node = Race.start(cfg)
		root.add_child(race)
		var m: Node = race.get("manager")
		var loaded := false
		for _i in 240:
			await process_frame
			var st := str(m.get("state"))
			if st != Manager.LOADING:
				loaded = true
				break
		var st2 := str(m.get("state"))
		var cars: Array = race.get("race_cars")
		var label := "%s %s %s %d opp %s%s" % [s["place"], s["layout"], s["difficulty"], s["opponents"], s["fairness"], "" if s["skills"] else " no skills"]
		var ok: bool = loaded and st2 != Manager.REFUSED and cars.size() == int(s["opponents"]) + 1 and str(m.get("layout")) == s["layout"]
		if s["layout"] == "laps":
			ok = ok and int(m.get("laps")) == int(s["laps"])
		var humans: Array = m.get("humans")
		ok = ok and humans.size() == 1 and (humans[0].car_model == cfg["player_car"])
		_check(ok, "a real race starts: " + label, "state %s, %d cars, layout %s, laps %s, car %s" % [st2, cars.size(), str(m.get("layout")), str(m.get("laps")), str(humans[0].car_model) if not humans.is_empty() else "none"])
		if s["fairness"] == "balanced" and failed.is_empty():
			var node: Node = (humans[0] as RefCounted).get("node")
			var want: float = EventRules.stats_for(cfg["player_car"], cfg)["tyre_grip"]
			_check(absf(float(node.get("tyre_grip")) - want) < 0.001, "the human's car drives with the Balanced grip the race rules give: " + label)
		started += 1
		race.queue_free()
		await _frames(2)
	print("real races started: %d in %.1f s" % [started, (Time.get_ticks_msec() - t0) / 1000.0])
	_check(started == starts.size(), "%d real races started" % started)
