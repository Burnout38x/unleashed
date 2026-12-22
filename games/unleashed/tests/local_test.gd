extends SceneTree
## Local play test (DESIGN.md 5B, S22), headless. Prints one final line:
##   LOCAL PASS <n> checks     (exit 0)
##   LOCAL FAIL <reason>       (exit 1)
## Run: godot --headless --path <project> --script res://games/unleashed/tests/local_test.gd
## (Frame times and draw calls of the views are measured by versus/capture.gd, which needs a window.)
##
## 1. Budgets: players and split settings by device class, matching what the race builds.
## 2. The join screen's model: four gamepads, two keyboard sets, any mix, refusals,
##    leaving, the host drives the menus.
## 3. The join screen itself, fed real input events.
## 4. The local race config: guests in the host's garage, the rest of the grid computer drivers,
##    Balanced with skills on, one view per human, no overlap between views.
## 5. Real split screen races for 2 (side by side and stacked), 3 and 4 players.

const Budget := preload("res://games/unleashed/local/budget.gd")
const Join := preload("res://games/unleashed/local/join.gd")
const LocalPlay := preload("res://games/unleashed/local/local_play.gd")
const Race := preload("res://games/unleashed/race/race.gd")
const Manager := preload("res://games/unleashed/race/race_manager.gd")
const RaceCar := preload("res://games/unleashed/race/race_car.gd")
const CatchUp := preload("res://games/unleashed/local/catch_up.gd")
const SlotInput := preload("res://games/unleashed/race/slot_input.gd")
const EventRules := preload("res://games/unleashed/race/event_rules.gd")
const MenuApp := preload("res://games/unleashed/ui/menus/menu_app.gd")
const Host := preload("res://games/unleashed/ui/versus/screen_host.gd")

var checks := 0
var failed := ""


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
	_budget_checks()
	_join_checks()
	await _screen_checks()
	_config_checks()
	await _race_checks()
	await _catch_up_checks()
	await _hud_fit_checks()
	if failed.is_empty():
		print("LOCAL PASS %d checks" % checks)
		quit(0)
	else:
		print("LOCAL FAIL %s" % failed)
		quit(1)


# --- 1. Budgets -------------------------------------------------------------

func _budget_checks() -> void:
	_check(Budget.device_class(false, 6.0) == Budget.DESKTOP and Budget.device_class(false, 27.0) == Budget.DESKTOP, "a Mac or PC is a desktop at any size")
	_check(Budget.device_class(true, 6.1) == Budget.PHONE and Budget.device_class(true, 7.9) == Budget.PHONE, "a mobile screen under 8 inches is a phone")
	_check(Budget.device_class(true, 8.0) == Budget.TABLET and Budget.device_class(true, 11.0) == Budget.TABLET, "a mobile screen of 8 inches or more is a tablet")
	_check(Budget.max_players(Budget.PHONE) == 1 and Budget.max_players(Budget.TABLET) == 2 and Budget.max_players(Budget.DESKTOP) == 4, "players: phone 1, tablet 2, desktop 4")
	_check(Budget.for_views(Budget.PHONE, 2).is_empty() and Budget.for_views(Budget.TABLET, 3).is_empty() and Budget.for_views(Budget.DESKTOP, 5).is_empty() and Budget.for_views(Budget.DESKTOP, 1).is_empty(),
			"no split screen on a phone, no third view on a tablet, no fifth view anywhere")
	var tablet := Budget.for_views(Budget.TABLET, 2)
	_check(tablet["tier"] == "low" and tablet["cars"] == 6 and is_equal_approx(float(tablet["auto_resolution_floor"]), 0.45), "tablet, 2 views: Low, 6 cars, Auto resolution floor 45%", str(tablet))
	var two := Budget.for_views(Budget.DESKTOP, 2)
	_check(two["tier"] == "high" and two["cars"] == 8 and two["draw_calls"] == 1000, "desktop, 2 views: High, 8 cars, 1,000 draw calls a view", str(two))
	for n in [3, 4]:
		var b := Budget.for_views(Budget.DESKTOP, n)
		_check(b["tier"] == "medium" and b["cars"] == 8 and b["draw_calls"] == 600 and b["shadow_cascades"] == 1, "desktop, %d views: Medium, 8 cars, 600 draw calls a view, one shadow cascade" % n, str(b))
	if not OS.has_feature("mobile"):
		for n in [2, 3, 4]:
			_check(Race.split_tier(n) == Budget.for_views(Budget.DESKTOP, n)["tier"], "the race builds %d views at the tier the budget names (%s)" % [n, Race.split_tier(n)])
	_check(Race.SPLIT_RAILS_M == Budget.RAILS_BEYOND_M, "opponents beyond 80 m go on rails, as the race has it")


# --- 2. The join model ------------------------------------------------------

func _join_checks() -> void:
	var j: RefCounted = Join.new(4)
	for pad in 4:
		var r: Dictionary = j.press_pad(pad, JOY_BUTTON_A)
		_check(r["ok"] and r["slot"] == "p%d" % (pad + 1), "gamepad %d presses A and takes place p%d" % [pad, pad + 1], str(r))
	_check(j.players.map(func(p: Dictionary) -> String: return p["device"]) == ["pad:0", "pad:1", "pad:2", "pad:3"], "four gamepads, four players, in joining order")
	_check(not j.press_pad(4, JOY_BUTTON_A)["ok"] and j.count() == 4, "a fifth gamepad is refused")
	_check(not j.press_pad(0, JOY_BUTTON_X)["ok"] and j.count() == 4, "a gamepad already in does not join twice")
	_check(j.can_start(), "four players can start")
	var k: RefCounted = Join.new(4)
	_check(k.press_key(KEY_W)["ok"] and k.device_of("p1") == "keys_left", "W joins the left keyboard set")
	_check(not k.press_key(KEY_A)["ok"] and k.count() == 1, "another left key does not join the same set twice")
	_check(k.press_key(KEY_UP)["ok"] and k.device_of("p2") == "keys_right", "an arrow key joins the right keyboard set")
	_check(not k.press_key(KEY_M)["ok"] and not k.press_key(KEY_ENTER)["ok"], "other keys do not join (Enter belongs to the menu)")
	_check(k.press_pad(0, JOY_BUTTON_A)["ok"] and k.press_pad(1, JOY_BUTTON_Y)["ok"], "two gamepads join beside two keyboard sets")
	_check(k.count() == 4 and k.keyboards() == 2 and not k.press_pad(2, JOY_BUTTON_A)["ok"], "two keyboards and two gamepads fill four places, no fifth")
	var m: RefCounted = Join.new(4)
	_check(m.press_key(KEY_SHIFT, KEY_LOCATION_LEFT)["ok"] and m.press_key(KEY_SHIFT, KEY_LOCATION_RIGHT)["ok"], "Left Shift and Right Shift tell the two sets apart")
	var many := Join.new(4)
	many.join("keys_left")
	many.join("keys_right")
	_check(not many.join("keys_left")["ok"], "no third keyboard player")
	var unknown: Dictionary = many.join("wheel:0")
	_check(not unknown["ok"], "an unknown device is refused")
	# Slot input understands every device the join screen hands out.
	var si: Node = SlotInput.new()
	for dev: String in ["keys_left", "keys_right", "pad:0", "pad:3"]:
		var out: Dictionary = si.call("read", dev, "x")
		_check(out.has("throttle") and out.has("steer"), "the slot input reads " + dev)
	si.free()
	# Leaving moves the rest up; the host's device drives the menus.
	var l: RefCounted = Join.new(4)
	l.press_pad(2, JOY_BUTTON_A)
	l.press_key(KEY_W)
	l.press_pad(0, JOY_BUTTON_A)
	_check(l.host_device() == "pad:2" and l.drives_menus("pad:2") and not l.drives_menus("pad:0") and not l.drives_menus("keys_left"), "only the host's device drives the menus")
	l.press_pad(2, JOY_BUTTON_B)
	_check(l.count() == 2 and l.device_of("p1") == "keys_left" and l.host_device() == "keys_left" and l.device_of("p2") == "pad:0", "B steps a player out and the rest move up")
	_check(not l.press_pad(7, JOY_BUTTON_START)["ok"], "the Start button never joins")
	var tablet: RefCounted = Join.new(Budget.max_players(Budget.TABLET))
	tablet.press_pad(0, JOY_BUTTON_A)
	tablet.press_pad(1, JOY_BUTTON_A)
	_check(not tablet.press_pad(2, JOY_BUTTON_A)["ok"] and tablet.count() == 2, "a tablet's join screen takes two players")
	var phone: RefCounted = Join.new(Budget.max_players(Budget.PHONE))
	phone.press_pad(0, JOY_BUTTON_A)
	_check(not phone.can_start() and not phone.press_pad(1, JOY_BUTTON_A)["ok"], "a phone has one player and cannot start local play")


# --- 3. The join screen with real events -------------------------------------

func _pad(device: int, button: int) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.device = device
	e.button_index = button
	e.pressed = true
	return e


func _key(code: int, location: int = 0) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code as Key
	e.location = location as KeyLocation
	e.pressed = true
	return e


func _screen_checks() -> void:
	MenuApp.dp_override = 1.0
	root.size = Vector2i(1280, 720)
	var layer := CanvasLayer.new()
	root.add_child(layer)
	var app := MenuApp.new()
	layer.add_child(app)
	await _frames(3)
	var screen: Control = Host.open(app, "local", {"class": "desktop"})
	await _frames(3)
	var j: RefCounted = screen.get("join")
	_check(j != null and j.max_players == 4, "the local screen opens with room for four")
	var start: Button = screen.find_child("Start", true, false)
	_check(start.disabled, "Start waits for a second player")
	_check(screen.call("handle_event", _pad(0, JOY_BUTTON_A)) and j.count() == 1, "a gamepad's button press joins")
	_check(start.disabled, "one player cannot start")
	_check(screen.call("handle_event", _key(KEY_W)) and j.count() == 2, "a key of the left set joins")
	_check(not start.disabled, "two players can start")
	_check(screen.call("handle_event", _key(KEY_LEFT)) and screen.call("handle_event", _pad(3, JOY_BUTTON_X)) and j.count() == 4, "the right keyboard set and a fourth gamepad join")
	await _frames(2)
	var texts := []
	for i in 4:
		texts.append(((screen.get("_cards") as Array)[i] as Control).find_child("Device", true, false).text)
	_check(texts == ["Gamepad 1", "Keyboard, W A S D", "Keyboard, arrow keys", "Gamepad 4"], "the four cards name their devices", str(texts))
	_check(screen.call("handle_event", _pad(3, JOY_BUTTON_DPAD_DOWN)), "a guest's gamepad is kept away from the menus")
	_check(not screen.call("handle_event", _pad(0, JOY_BUTTON_DPAD_DOWN)), "the host's gamepad still moves the menus")
	_check(screen.call("handle_event", _key(KEY_S)), "a guest's keys are kept away from the menus")
	var cfg: Dictionary = screen.call("config")
	var humans: Array = (cfg["slots"] as Array).filter(func(s: Dictionary) -> bool: return s["kind"] == "human")
	_check(humans.size() == 4 and humans.map(func(s: Dictionary) -> String: return s["device"]) == ["pad:0", "keys_left", "keys_right", "pad:3"],
			"Start would hand the race four humans on the four devices", str(humans))
	var requests := []
	app.connect("action_requested", func(what: String, data: Dictionary) -> void: requests.append([what, data]))
	start.pressed.emit()
	_check(requests.size() == 1 and requests[0][0] == "race" and requests[0][1]["event_type"] == "local", "Start asks for a local race")
	app.call("back")
	MenuApp.dp_override = 0.0
	layer.queue_free()
	await _frames(2)


# --- 4. The local config ----------------------------------------------------

func _players(devices: Array) -> Array:
	var out: Array = []
	for i in devices.size():
		out.append({"slot": "p%d" % (i + 1), "device": devices[i]})
	return out


func _config_checks() -> void:
	var cars := ["blade", "arc", "lumen", "rook"]
	for n in [2, 3, 4]:
		var devices := ["pad:0", "pad:1", "keys_left", "keys_right"].slice(0, n)
		var c := LocalPlay.config(_players(devices), cars, {}, Budget.DESKTOP)
		var slots: Array = c["slots"]
		var humans := slots.filter(func(s: Dictionary) -> bool: return s["kind"] == "human")
		var ai := slots.filter(func(s: Dictionary) -> bool: return s["kind"] == "ai")
		_check(humans.size() == n and ai.size() == 8 - n and slots.size() == 8, "%d players: 8 cars on the grid, %d computer drivers" % [n, 8 - n])
		_check(humans.map(func(s: Dictionary) -> String: return s["car"]) == cars.slice(0, n), "%d players: cars from the host's garage, as chosen" % n)
		_check(c["fairness"] == "balanced" and c["skills"] == "on" and c["event_type"] == "local" and c["gadgets"] == true and c["catch_up"] == "off", "%d players: Balanced, skills on, local race, no catch up by default" % n)
		var ids := slots.map(func(s: Dictionary) -> String: return s["id"])
		_check(ids.size() == ids.duplicate().size() and not ids.has(""), "%d players: every slot has a name of its own" % n, str(ids))
	var two := LocalPlay.config(_players(["pad:0", "keys_left"]), cars, {"split": "stacked", "laps": 5, "catch_up": "strong", "place": "lowtide"}, Budget.DESKTOP)
	_check(two["split"] == "stacked" and two["laps"] == 5 and two["catch_up"] == "strong" and two["track"] == "lowtide", "the split style, laps, catch up and place carry through")
	var tab := LocalPlay.config(_players(["pad:0", "pad:1"]), cars, {}, Budget.TABLET)
	_check((tab["slots"] as Array).size() == 6, "tablet: 6 cars on the grid")
	_check(LocalPlay.config(_players(["pad:0", "pad:1"]), cars, {}, Budget.PHONE).is_empty() and LocalPlay.config(_players(["pad:0", "pad:1", "pad:2"]), cars, {}, Budget.TABLET).is_empty(),
			"no config where the device cannot split")
	var capped := LocalPlay.config(_players(["pad:0", "pad:1"]), ["tempest", "blade"], {"fairness": "capped", "level_cap": "rare"}, Budget.DESKTOP)
	var hs: Array = (capped["slots"] as Array).filter(func(s: Dictionary) -> bool: return s["kind"] == "human")
	_check(hs[0].get("loaner", false) and not hs[1].get("loaner", false) and capped["level_cap"] == "rare", "under a cap a guest's car above it becomes a loaner")
	_check(LocalPlay.default_cars(["blade", "arc", "lumen"], "arc", 3) == ["arc", "blade", "lumen"], "default cars: the host's first, then the garage in order")
	_check(LocalPlay.default_cars(["blade"], "blade", 3) == ["blade", "blade", "blade"], "a one car garage lends the same car to every guest")
	var sprint := LocalPlay.config(_players(["pad:0", "pad:1"]), cars, {"layout": "sprint"}, Budget.DESKTOP)
	_check(not sprint.has("laps") and sprint["layout"] == "sprint", "a point to point local race has no laps")


# --- 5. Real split screen races ---------------------------------------------

func _race_checks() -> void:
	var cars := ["blade", "arc", "lumen", "rook"]
	for spec: Array in [[2, "side"], [2, "stacked"], [3, "side"], [4, "side"]]:
		if not failed.is_empty():
			return
		var n: int = spec[0]
		var devices := ["pad:0", "pad:1", "keys_left", "keys_right"].slice(0, n)
		var cfg := LocalPlay.config(_players(devices), cars, {"split": spec[1], "laps": 1}, Budget.DESKTOP)
		var race: Node = Race.start(cfg)
		root.add_child(race)
		var m: Node = race.get("manager")
		var up := false
		for _i in 300:
			await process_frame
			if str(m.get("state")) != Manager.LOADING:
				up = true
				break
		var views: Array = race.get("views")
		var label := "%d players %s" % [n, spec[1]]
		_check(up and str(m.get("state")) != Manager.REFUSED, "a real split screen race starts: " + label, str(m.get("state")))
		_check(views.size() == n, "%s: one view for each human" % label, "%d views" % views.size())
		var humans: Array = m.get("humans")
		var wired := humans.size() == n
		for i in humans.size():
			wired = wired and (humans[i] as RaceCar).device == devices[i] and (humans[i] as RaceCar).car_model == cars[i]
		_check(wired, "%s: each human drives on their own device in their own car" % label)
		_check((race.get("race_cars") as Array).size() == 8, "%s: 8 cars on the grid" % label)
		var rects := Race.view_rects(n, spec[1], Vector2(1600, 900))
		var overlap := false
		for a in rects.size():
			for b in range(a + 1, rects.size()):
				overlap = overlap or (rects[a] as Rect2).intersects(rects[b])
		_check(not overlap and rects.size() == (2 if n == 2 else 4), "%s: the views do not overlap" % label)
		_check((race.get("race_map") != null) == (n == 3), "%s: the race map fills the fourth quarter with three players only" % label)
		# The race applies no slow motion with more than one human.
		_check(not bool(m.get("slow_motion")) if "slow_motion" in m else true, "%s: no slow motion" % label)
		race.queue_free()
		await _frames(2)


# --- 6. The catch up handicap ---------------------------------------------------

func _catch_up_checks() -> void:
	_check(CatchUp.share("off", 20.0) == 0.0 and CatchUp.share("light", 0.0) == 0.0, "catch up: off and no gap give nothing")
	_check(is_equal_approx(CatchUp.share("light", 3.0), 0.015) and is_equal_approx(CatchUp.share("strong", 99.0), 0.06) and is_equal_approx(CatchUp.share("light", 99.0), 0.03),
			"catch up: Light grows to 3% and Strong to 6%, full at 6 s behind")
	_check(CatchUp.share("strong", -4.0) == 0.0, "catch up: the leader gets nothing")
	var cars := ["blade", "arc"]
	for mode: String in ["off", "light", "strong"]:
		var cfg := LocalPlay.config(_players(["pad:0", "pad:1"]), cars, {"catch_up": mode, "laps": 2}, Budget.DESKTOP)
		var race: Node = Race.start(cfg)
		root.add_child(race)
		var m: Node = race.get("manager")
		for _i in 300:
			await process_frame
			if str(m.get("state")) == Manager.RACING:
				break
		var cu: Node = CatchUp.new()
		cu.set("manager", m)
		cu.set("mode", cfg["catch_up"])
		race.add_child(cu)
		m.call("place_on_line", "p1", 400.0, 0.0)
		m.call("place_on_line", "p2", 250.0, 0.0)
		await _frames(6)
		var lead: RaceCar = m.call("get_car", "p1")
		var back: RaceCar = m.call("get_car", "p2")
		var lead_top := float(lead.node.get("top_speed"))
		var scaled := float(back.node.get("top_speed"))
		var base: float = (cu.get("_base") as Dictionary)["p2"]["top"] if (cu.get("_base") as Dictionary).has("p2") else scaled
		var ratio: float = scaled / base
		var lead_ratio: float = lead_top / ((cu.get("_base") as Dictionary)["p1"]["top"] if (cu.get("_base") as Dictionary).has("p1") else lead_top)
		match mode:
			"off":
				_check((cu.get("_base") as Dictionary).is_empty(), "catch up off: no car is touched")
			"light":
				_check(ratio > 1.02 and ratio <= 1.0301 and is_equal_approx(lead_ratio, 1.0), "catch up Light: the trailing human is up to 3%% faster (%.4f), the leader is not" % ratio)
			"strong":
				_check(ratio > 1.04 and ratio <= 1.0601 and is_equal_approx(lead_ratio, 1.0), "catch up Strong: the trailing human is up to 6%% faster (%.4f), the leader is not" % ratio)
		race.queue_free()
		await _frames(2)


# --- 7. The race display sits whole inside each view ------------------------------

const HUD_MARGIN_PX := 6.0


func _hud_fit_checks() -> void:
	for size: Vector2i in [Vector2i(1600, 900), Vector2i(1280, 800)]:
		for n in [2, 3, 4]:
			if not failed.is_empty():
				return
			root.size = size
			await _frames(3)
			var devices := ["pad:0", "pad:1", "keys_left", "keys_right"].slice(0, n)
			var cfg := LocalPlay.config(_players(devices), ["blade", "arc", "lumen", "rook"], {"laps": 2}, Budget.DESKTOP)
			cfg["intro"] = false
			var race: Node = Race.start(cfg)
			root.add_child(race)
			var m: Node = race.get("manager")
			for _i in 400:
				await process_frame
				if str(m.get("state")) == Manager.RACING:
					break
			for i in n:
				race.call("take_over", "p%d" % (i + 1))
			var bad := ""
			var fastest := 0.0
			var unit_shown := true
			for step in 24:
				await _frames(10)
				for v: Dictionary in race.get("views"):
					var hud: Node = v["hud"]
					var vs := Vector2((v["viewport"] as SubViewport).size)
					var blocks: Dictionary = hud.call("block_rects")
					var inner := Rect2(Vector2.ONE * HUD_MARGIN_PX, vs - Vector2.ONE * HUD_MARGIN_PX * 2.0)
					for name_: String in blocks:
						var r: Rect2 = blocks[name_]
						if not inner.encloses(r):
							bad = "%s %s %s is not inside %s with a %d px margin (step %d)" % [v["id"], name_, str(r), str(vs), int(HUD_MARGIN_PX), step]
					fastest = maxf(fastest, float((hud.get("_speed") as Label).text.to_int()))
					unit_shown = unit_shown and (hud.get("_unit") as Label).visible
				if not bad.is_empty():
					break
			_check(bad.is_empty(), "%d views at %dx%d: every display block sits whole inside its view with a margin (top speed seen %d km/h)" % [n, size.x, size.y, int(fastest)], bad)
			_check(fastest >= 100.0, "%d views at %dx%d: the cars reached three digit speeds, so the widest figure was measured" % [n, size.x, size.y], str(fastest))
			_check(unit_shown, "%d views at %dx%d: the speed unit shows" % [n, size.x, size.y])
			race.queue_free()
			await _frames(2)
	root.size = Vector2i(1280, 720)
