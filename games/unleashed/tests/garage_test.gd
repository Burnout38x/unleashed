extends SceneTree
## Garage test. Final line:  GARAGE PASS <n> checks   or   GARAGE FAIL <reason>
## Run: godot --headless --path <project> --script res://games/unleashed/tests/garage_test.gd
## Keeps the profile in memory (never touches a real save).
##
## Covers: every roster car shows on every tier; the tiers differ (reflection, samples, shadows);
## choosing a car changes what a quick race spawns; a locked car cannot be driven; a paint purchase
## debits coins once and is still there after a reload; paints apply live; the headlamps switch;
## swapping cars is quick; orbit and zoom stay inside their limits (mouse, wheel, pinch, keys);
## the screen works by keyboard and pad actions and by touch; the phone and desktop layouts keep
## their floors (tap areas 48 dp, text 12 dp, nothing off the window).
## With a window and "-- --shots <dir>" it also writes the capture pictures.

const Profile := preload("res://games/unleashed/progress/profile.gd")
const Economy := preload("res://games/unleashed/economy/economy.gd")
const GarageData := preload("res://games/unleashed/garage/garage_data.gd")
const Stage := preload("res://games/unleashed/garage/garage_stage.gd")
const CarLook := preload("res://games/unleashed/cars/car_look.gd")
const Data := preload("res://games/unleashed/ui/menus/game_data.gd")
const MenuApp := preload("res://games/unleashed/ui/menus/menu_app.gd")
const MenuInput := preload("res://games/unleashed/ui/menus/menu_input.gd")
const Look := preload("res://games/unleashed/ui/menus/look.gd")
const Race := preload("res://games/unleashed/race/race.gd")
const QuickRace := preload("res://games/unleashed/ui/menus/screens/quick_race.gd")
const TIERS := ["low", "medium", "high", "ultra", "apex"]

var checks := 0
var failed := ""
var shots_dir := ""


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--shots" and i + 1 < args.size():
			shots_dir = args[i + 1]
	_run.call_deferred()


func ok(cond: bool, what: String) -> bool:
	checks += 1
	if not cond and failed.is_empty():
		failed = what
		print("FAIL ", what)
	return cond


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _fresh_profile() -> void:
	Profile.use_memory_only(true)
	Profile.drop_shared()
	Economy.drop_shared()
	Profile.shared().reset_to_fresh()


func _run() -> void:
	_fresh_profile()
	_data_checks()
	await _tier_checks()
	await _drive_checks()
	await _paint_checks()
	await _stage_checks()
	await _screen_checks()
	await _upgrade_checks()
	await _layout_checks()
	if not shots_dir.is_empty() and failed.is_empty():
		await _captures()
	_finish()


# --- Rating and the Upgrades tab (DESIGN.md 4D) ----------------------------------------------

func _upgrade_checks() -> void:
	var Rating := preload("res://games/unleashed/rating/rating.gd")
	_fresh_profile()
	var eco: RefCounted = Data.economy()
	ok(GarageData.rating("blade") == Rating.rating("blade", {}) and GarageData.rating_full("blade") > GarageData.rating("blade"), "the garage reads a car's rating and its fully upgraded rating")
	var rows := GarageData.upgrade_rows("blade")
	ok(rows.size() == 4 and rows[0].part == "engine" and rows[0].stage == 0 and rows[0].after > rows[0].before, "four parts, each with the rating before and after its next stage")
	ok(not rows[0].can and str(rows[0].why) == "not enough coins", "with no coins the first stage says why it cannot be bought")
	eco.admin_grant_coins(50000)
	eco.admin_grant_embers(2000)
	var host := await _host(Vector2i(1280, 720))
	var app: Control = host["app"]
	app.call("open", "main")
	var screen: Control = app.call("open", "garage")
	await _frames(5)
	ok(str(screen.get("_rating_big").text) == str(GarageData.rating("blade")), "the rating is shown large on the stage")
	ok(screen.find_child("Right_upgrades", true, false) != null, "the wide layout has an Upgrades tab")
	ok((screen.find_child("DetailsCard", true, false) as Control).size.y > 200.0, "the details panel fills its column")
	screen.call("_set_right", "upgrades")
	await _frames(2)
	ok(screen.find_child("UpgradesCard", true, false).visible and not screen.find_child("DetailsCard", true, false).visible, "the Upgrades tab replaces the details")
	var n0: int = GarageData.rating("blade")
	var buy: Button = screen.find_child("Buy_engine", true, false)
	ok(buy != null and not buy.disabled and buy.text.begins_with("Stage 1:"), "a part's button names the stage and its price")
	ok(screen.find_child("Part_engine", true, false).find_child("Gain", true, false).text == "Rating %d to %d" % [rows[0].before, rows[0].after], "the rating before and after is shown")
	buy.pressed.emit()
	await _frames(3)
	ok(GarageData.stages("blade").engine == 1 and GarageData.rating("blade") > n0, "buying a stage raises the rating")
	ok(str(screen.get("_rating_big").text) == str(GarageData.rating("blade")), "the large rating follows")
	ok(str(screen.find_child("UpgradeRating", true, false).text) == str(GarageData.rating("blade")), "and the one on the tab")
	for part: String in Rating.PARTS:
		for _i in 5:
			GarageData.buy_upgrade("blade", part)
	screen.call("_show", "blade", false)
	await _frames(2)
	ok(GarageData.fully_upgraded("blade") and screen.find_child("Buy_engine", true, false) == null, "at stage 5 there is nothing left to buy")
	var texts: Array = []
	for l: Node in screen.find_child("UpgradesCard", true, false).find_children("*", "Label", true, false):
		texts.append((l as Label).text)
	ok(texts.has("Fully upgraded") and GarageData.rating("blade") == GarageData.rating_full("blade"), "Fully upgraded is said")
	# A car you do not own cannot be upgraded.
	screen.call("_show", "pip", false)
	await _frames(2)
	var pip_buy: Button = screen.find_child("Buy_engine", true, false)
	ok(pip_buy != null and pip_buy.disabled, "an unowned car's upgrades are shown but cannot be bought")
	ok(not GarageData.buy_upgrade("pip", "engine").ok, "and the garage refuses them")
	host["holder"].queue_free()
	await _frames(2)
	MenuApp.dp_override = 0.0


func _finish() -> void:
	Economy.drop_shared()
	Profile.drop_shared()
	if failed.is_empty():
		print("GARAGE PASS %d checks" % checks)
		quit(0)
	else:
		print("GARAGE FAIL " + failed)
		quit(1)


# --- Data -----------------------------------------------------------------------------

func _roster() -> Array:
	return (JSON.parse_string(FileAccess.get_file_as_string(GarageData.ROSTER)) as Dictionary)["cars"]


func _data_checks() -> void:
	var roster := _roster()
	var cars := GarageData.cars()
	ok(cars.size() == roster.size() and cars.size() >= 16, "the garage lists every roster car (%d of %d)" % [cars.size(), roster.size()])
	var seen_locked := false
	var order_ok := true
	for c: Dictionary in cars:
		if not bool(c["owned"]):
			seen_locked = true
		elif seen_locked:
			order_ok = false
	ok(order_ok, "owned cars come before the locked ones")
	ok(bool(cars[0]["owned"]) and str(cars[0]["id"]) == "blade", "Blade, the starter, is first")
	for c: Dictionary in cars:
		var id := str(c["id"])
		var rows := GarageData.stat_rows(c)
		ok(rows.size() == 4, "%s has four stat bars" % id)
		for r: Dictionary in rows:
			ok(float(r["ratio"]) >= 0.0 and float(r["ratio"]) <= 1.0 and float(r["lo"]) <= float(r["hi"]), "%s %s bar and band are in range" % [id, r["key"]])
			ok(str(r["text"]).begins_with(str(int(float(r["value"])))) or str(r["text"]).contains("."), "%s %s shows its value" % [id, r["key"]])
		# Bars follow the roster: a faster car has a longer top speed bar.
		ok(not str(c["level"]).is_empty() and GarageData.type_name(c) in ["Wheels", "Hover"], "%s shows level and type" % id)
		ok(not bool(c["owned"]) == not GarageData.lock_text(c).is_empty(), "%s: a locked car says why, an owned one does not" % id)
		ok(not GarageData.maker_of(id).is_empty(), "%s has a maker badge" % id)
	var fast := {}
	var slow := {}
	for c: Dictionary in cars:
		if c["id"] == "tempest":
			fast = c
		if c["id"] == "blade":
			slow = c
	ok(float(GarageData.stat_rows(fast)[0]["ratio"]) > float(GarageData.stat_rows(slow)[0]["ratio"]), "Tempest's top speed bar is longer than Blade's")
	var hover_rows := GarageData.stat_rows(GarageData.car("skiff"))
	ok(float(hover_rows[2]["hi"]) < float(GarageData.stat_rows(GarageData.car("arc"))[2]["hi"]), "a hover car's grip band is scaled down as levels.json says")
	ok(GarageData.look_id("blade", "high") != "" and GarageData.look_id("nonexistent_car", "high") == "nonexistent_car", "look ids come from the look map at run time")


# --- Every car on every tier -----------------------------------------------------------------

func _tier_checks() -> void:
	var worst := 0
	var reflections := {}
	for tier: String in TIERS:
		var stage: Control = Stage.new()
		stage.set("tier", tier)
		stage.size = Vector2(640, 360)
		root.add_child(stage)
		await _frames(1)
		for c: Dictionary in GarageData.cars():
			var t0 := Time.get_ticks_msec()
			stage.call("show_car", str(c["id"]), str(c["level"]), false)
			worst = maxi(worst, Time.get_ticks_msec() - t0)
			var look: Node3D = stage.call("look_of")
			ok(look != null and look.get_node_or_null(CarLook.MODEL_NAME) != null, "%s shows on %s" % [c["id"], tier])
			if look != null and look.get_node_or_null(CarLook.MODEL_NAME) != null:
				var meshes := look.get_node(CarLook.MODEL_NAME).find_children("*", "MeshInstance3D", true, false)
				ok(not meshes.is_empty(), "%s on %s has a model with meshes" % [c["id"], tier])
		var unit: Node3D = stage.call("current_unit")
		reflections[tier] = unit.find_child("Mirror", true, false) != null
		var vp: SubViewport = stage.get("viewport")
		var sun: DirectionalLight3D = stage.get("key_light")
		ok(sun.shadow_enabled == (tier in ["high", "ultra", "apex"]), "%s: shadows follow the tier" % tier)
		ok(vp.msaa_3d == (Viewport.MSAA_DISABLED if tier == "low" else Viewport.MSAA_2X if tier == "medium" else Viewport.MSAA_4X if tier in ["high", "ultra"] else Viewport.MSAA_8X), "%s: samples follow the tier" % tier)
		stage.queue_free()
		await _frames(2)
	ok(not reflections["low"] and reflections["medium"] and reflections["high"] and reflections["apex"], "the floor reflection is off on Low and on from Medium")
	print("  slowest car swap with no animation: %d ms" % worst)
	ok(worst < 3000, "a car loads in under 3 s (%d ms)" % worst)


# --- Choosing a car, locked cars --------------------------------------------------------------

func _race_player_car(race_config: Dictionary) -> String:
	var race: Node = Race.start(race_config)
	var out := ""
	for s: Dictionary in race.call("_slots"):
		if str(s.get("kind", "")) == "human":
			out = str(s.get("car", ""))
	race.free()
	return out


func _drive_checks() -> void:
	_fresh_profile()
	var qr: Control = QuickRace.new()
	var before := _race_player_car(qr.call("config"))
	ok(before == "blade", "a new profile races Blade (%s)" % before)
	ok(not GarageData.drive("pip"), "a car you do not own cannot be driven")
	ok(Data.selected_car() == "blade", "refusing a car leaves the chosen one")
	ok(not Data.select_car("pip") and Data.selected_car() == "blade" and Data.profile_data()["last"]["car"] == "blade",
			"Data.select_car refuses a car the player does not own and keeps the current one")
	ok(Data.economy().call("admin_grant_car", "rook")["ok"] and Data.select_car("rook") and Data.selected_car() == "rook",
			"a car the admin panel granted is owned, so it can be selected")
	ok(Data.select_car("blade") and Data.selected_car() == "blade", "the starting car can always be selected again")
	_fresh_profile()
	(Data.profile_data()["owned_cars"] as Array).append("pip")
	ok(GarageData.drive("pip") and Data.selected_car() == "pip", "an owned car becomes the chosen one")
	ok(Data.profile_data()["last"]["car"] == "pip", "the profile key last.car holds it")
	var after := _race_player_car(qr.call("config"))
	ok(after == "pip", "a quick race now spawns Pip (%s)" % after)
	for id: String in ["rook", "wraith", "cinder", "halo", "meridian", "zenith", "vapor", "tempest"]:
		ok(not GarageData.drive(id), "%s is locked and cannot be driven" % id)
	ok(_race_player_car(qr.call("config")) == "pip", "a refused car changes nothing in the race")
	qr.free()
	# The screen's own button: Drive is off for a locked car.
	var host := await _host(Vector2i(1280, 720))
	var app: Control = host["app"]
	var screen: Control = app.call("open", "garage")
	await _frames(4)
	screen.call("_show", "rook", false)
	var drive: Button = screen.get("_drive_button")
	ok(drive.disabled and drive.text == "Locked", "Drive is disabled on a car that is only earned")
	screen.call("_on_drive")
	ok(Data.selected_car() == "pip", "pressing Drive on a locked car does nothing")
	screen.call("_show", "tempest", false)
	ok(drive.text == "Open the shop" and not drive.disabled, "a car for sale offers the shop, not Drive")
	screen.call("_show", "blade", false)
	ok(drive.text == "Drive this car" and not drive.disabled, "an owned car offers Drive this car")
	screen.call("_on_drive")
	ok(Data.selected_car() == "blade", "Drive this car sets the chosen car")
	ok(drive.disabled and drive.text == "Driving", "the chosen car says Driving")
	host["holder"].queue_free()
	await _frames(2)


# --- Paints ------------------------------------------------------------------------------------

## The worn paint reaches the player's car in a race; opponents keep their own paint.
func _race_paint_checks() -> void:
	var want := GarageData.colour_of("paint_sunset")
	var race: Node = Race.start({"track": "saltline", "mode": "circuit", "laps": 1, "seed": 3, "slots": [
		{"kind": "human", "device": "any", "car": "blade", "name": "You"},
		{"id": "vex", "kind": "ai", "car": "blade"},
	]})
	root.add_child(race)
	await _frames(3)
	var mine: Node3D = null
	var theirs: Node3D = null
	for rc: Object in race.get("race_cars"):
		var body: Variant = (rc.get("node") as Object).get("_model")
		if body is Node3D:
			if rc.get("id") == "p1":
				mine = body
			else:
				theirs = body
	ok(mine != null and CarLook.paint_of(mine).is_equal_approx(want), "the paint worn in the garage is on the player's car in a race")
	ok(theirs != null and not CarLook.paint_of(theirs).is_equal_approx(want), "an opponent in the same car keeps its own paint")
	race.queue_free()
	await _frames(2)


func _paint_checks() -> void:
	_fresh_profile()
	var eco: RefCounted = Data.economy()
	var data := Data.profile_data()
	data["wallet"]["coins"] = 1000
	var paints := GarageData.paints("blade")
	ok(paints.size() >= 6 and str(paints[0]["id"]) == "" and str(paints[0]["name"]) == "Stock", "the paint row starts with the stock paint and lists the sold ones")
	var sunset := {}
	for p: Dictionary in paints:
		if p["id"] == "paint_sunset":
			sunset = p
		ok((p["colour"] as Color).a > 0.0, "paint %s has a colour" % p["id"])
	ok(not sunset.is_empty() and not bool(sunset["owned"]) and int(sunset["coins"]) == 300, "an unowned paint shows its price")
	ok(not GarageData.equip("blade", "paint_sunset"), "a paint you do not own cannot be worn")
	var coins0: int = eco.call("coins")
	ok(coins0 == 1000, "the test wallet holds 1000 coins")
	var res := GarageData.buy_paint("paint_sunset")
	ok(bool(res["ok"]), "buying Sunset works with enough coins")
	ok(int(eco.call("coins")) == 700, "Sunset costs 300 coins, once (%d)" % int(eco.call("coins")))
	var again := GarageData.buy_paint("paint_sunset")
	ok(not bool(again["ok"]) and int(eco.call("coins")) == 700, "buying it again changes nothing")
	ok(GarageData.equip("blade", "paint_sunset") and GarageData.equipped("blade") == "paint_sunset", "an owned paint is worn at once")
	ok(GarageData.equipped("pip") == "", "another car keeps its stock paint")
	# Not enough coins.
	data["wallet"]["coins"] = 100
	var poor := GarageData.buy_paint("paint_pearl")
	ok(not bool(poor["ok"]) and int(eco.call("coins")) == 100 and not Data.owns("cosmetic", "paint_pearl"), "a paint you cannot afford is refused and costs nothing")
	data["wallet"]["coins"] = 700
	Data.save_profile()
	# Reload: drop everything in memory and read the saved slot again.
	Economy.drop_shared()
	Profile.drop_shared()
	var again_eco: RefCounted = Data.economy()
	ok(again_eco != null and int(again_eco.call("coins")) == 700, "the coins are still 700 after a reload")
	ok(Data.owns("cosmetic", "paint_sunset") and GarageData.equipped("blade") == "paint_sunset", "the paint is owned and worn after a reload")
	var colour := GarageData.paint_colour_for(Data.profile_data(), "blade")
	ok(colour.is_equal_approx(GarageData.colour_of("paint_sunset")) and colour.a > 0.0, "a race can read the worn colour")
	ok(GarageData.paint_colour_for(Data.profile_data(), "pip").a == 0.0, "a car with no paint reads as stock")
	await _race_paint_checks()
	ok(GarageData.equip("blade", "") and GarageData.equipped("blade") == "", "stock can always be worn again")
	# The screen: preview, buy, wear.
	Data.profile_data()["wallet"]["coins"] = 1000
	var host := await _host(Vector2i(1280, 720))
	var app: Control = host["app"]
	var screen: Control = app.call("open", "garage")
	await _frames(4)
	screen.call("_show", "blade", false)
	var stage: Control = screen.get("_stage")
	var look: Node3D = stage.call("look_of")
	var stock := CarLook.paint_of(look)
	screen.call("_pick_paint", "paint_ice")
	ok(CarLook.paint_of(look).is_equal_approx(GarageData.colour_of("paint_ice")), "an unowned paint previews live on the model")
	ok(not Data.owns("cosmetic", "paint_ice") and (screen.get("_buy_button") as Button).visible, "a preview does not buy, and offers Buy")
	screen.call("_on_buy")
	ok(Data.owns("cosmetic", "paint_ice") and int(Data.economy().call("coins")) == 700, "Buy debits 300 coins")
	ok(GarageData.equipped("blade") == "paint_ice", "a bought paint is worn")
	screen.call("_show", "pip", false)
	ok(not CarLook.paint_of(stage.call("look_of")).is_equal_approx(GarageData.colour_of("paint_ice")), "another car does not wear it")
	screen.call("_show", "blade", false)
	ok(CarLook.paint_of(stage.call("look_of")).is_equal_approx(GarageData.colour_of("paint_ice")), "coming back to the car shows its paint")
	screen.call("_pick_paint", "")
	ok(CarLook.paint_of(stage.call("look_of")).is_equal_approx(stock) and GarageData.equipped("blade") == "", "Stock puts the original paint back")
	host["holder"].queue_free()
	await _frames(2)


# --- The stage: lights, swap, orbit, zoom ------------------------------------------------------------

func _stage_checks() -> void:
	var stage: Control = Stage.new()
	stage.set("tier", "high")
	stage.size = Vector2(640, 360)
	root.add_child(stage)
	await _frames(2)
	stage.call("show_car", "blade", "common", false)
	var look: Node3D = stage.call("look_of")
	ok(CarLook.light_state(look).get("lights_on", false) == true, "the headlamps start on")
	stage.call("set_lights", false)
	ok(CarLook.light_state(stage.call("look_of")).get("lights_on", true) == false, "Lights off turns the lamps off")
	var lamp := look.get_node_or_null(CarLook.LIGHT_NAME) as Node3D
	ok(lamp == null or not lamp.visible, "the real headlamp light goes off with them")
	stage.call("set_lights", true)
	ok(CarLook.light_state(stage.call("look_of")).get("lights_on", false) == true and (lamp == null or lamp.visible), "Lights on turns them back on")
	# A new car keeps the switch.
	stage.call("set_lights", false)
	stage.call("show_car", "pip", "common", false)
	ok(CarLook.light_state(stage.call("look_of")).get("lights_on", true) == false, "the lights switch holds for the next car")
	stage.call("set_lights", true)
	# Swap with the transition.
	var t0 := Time.get_ticks_msec()
	stage.call("show_car", "tempest", "legendary", true)
	ok((stage.get("_units") as Array).size() == 2, "during a swap the old and the new car are both there")
	await create_timer(0.8).timeout
	ok((stage.get("_units") as Array).size() == 1 and str(stage.get("car_id")) == "tempest", "a swap is done in under 1 s")
	ok(float((stage.call("current_unit") as Node3D).position.x) == 0.0, "the new car ends on the turntable")
	print("  swap took about %d ms of wall time including loading" % (Time.get_ticks_msec() - t0))
	# Quick changes never leave two cars.
	stage.call("show_car", "blade", "common", true)
	stage.call("show_car", "pip", "common", true)
	stage.call("show_car", "skiff", "rare", true)
	await create_timer(0.8).timeout
	ok((stage.get("_units") as Array).size() == 1 and str(stage.get("car_id")) == "skiff", "fast changes end on the last car with one car on the stage")
	# Idle turn, orbit, limits.
	stage.call("set_spin", true)
	stage.set("hold", 0.0)
	var y0: float = stage.get("yaw")
	await create_timer(0.6).timeout
	ok(absf(angle_difference(float(stage.get("yaw")), y0)) > 0.01, "the car turns on its own")
	stage.call("set_spin", false)
	stage.set("hold", 0.0)
	await _frames(3)
	var y1: float = stage.get("yaw")
	await create_timer(0.3).timeout
	ok(is_equal_approx(float(stage.get("yaw")), y1) or absf(angle_difference(float(stage.get("yaw")), y1)) < 0.05, "Stop turn stops it")
	stage.call("set_spin", true)
	# Mouse drag.
	var p0: float = stage.get("pitch")
	var yaw_before: float = stage.get("yaw")
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	stage.call("_gui_input", press)
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(60, 40)
	stage.call("_gui_input", motion)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	stage.call("_gui_input", release)
	ok(absf(float(stage.get("yaw")) - yaw_before) > 0.3, "dragging turns the car")
	ok(float(stage.get("pitch")) > p0, "dragging down raises the camera")
	for i in 40:
		stage.call("orbit", 0.0, 0.2)
	ok(float(stage.get("pitch")) <= Stage.PITCH_MAX + 0.001, "the camera cannot go over the top")
	for i in 40:
		stage.call("orbit", 0.0, -0.2)
	ok(float(stage.get("pitch")) >= Stage.PITCH_MIN - 0.001, "the camera cannot go under the floor")
	# Zoom: wheel, pinch gesture, two fingers, keys.
	stage.call("reset_view")
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	var d0: float = stage.get("_target_dist")
	stage.call("_gui_input", wheel)
	ok(float(stage.get("_target_dist")) < d0, "the wheel zooms in")
	var mag := InputEventMagnifyGesture.new()
	mag.factor = 2.0
	var d1: float = stage.get("_target_dist")
	stage.call("_gui_input", mag)
	ok(float(stage.get("_target_dist")) < d1, "a pinch out zooms in")
	stage.call("reset_view")
	var t_a := InputEventScreenTouch.new()
	t_a.index = 0
	t_a.pressed = true
	t_a.position = Vector2(100, 100)
	var t_b := InputEventScreenTouch.new()
	t_b.index = 1
	t_b.pressed = true
	t_b.position = Vector2(200, 100)
	stage.call("_gui_input", t_a)
	stage.call("_gui_input", t_b)
	var drag := InputEventScreenDrag.new()
	drag.index = 1
	drag.position = Vector2(400, 100)
	var span0: float = stage.get("_target_dist")
	stage.call("_gui_input", drag)
	ok(float(stage.get("_target_dist")) < span0, "two fingers moving apart zoom in")
	var y2: float = stage.get("yaw")
	var moving := InputEventMouseMotion.new()
	moving.relative = Vector2(80, 0)
	stage.call("_gui_input", moving)
	ok(float(stage.get("yaw")) == y2, "a pinch does not turn the car")
	t_a.pressed = false
	t_b.pressed = false
	stage.call("_gui_input", t_a)
	stage.call("_gui_input", t_b)
	for i in 60:
		stage.call("zoom_by", 0.7)
	ok(float(stage.get("_target_dist")) >= Stage.DIST_MIN - 0.001, "zoom in stops at its limit")
	for i in 60:
		stage.call("zoom_by", 1.4)
	ok(float(stage.get("_target_dist")) <= Stage.DIST_MAX + 0.001, "zoom out stops at its limit")
	var yk: float = stage.get("yaw")
	stage.call("menu_step", 1)
	ok(float(stage.get("yaw")) > yk, "right on the focused stage turns it")
	stage.call("menu_accept")
	ok(not bool(stage.get("spin_on")), "accept stops the turn")
	stage.queue_free()
	await _frames(2)


# --- The screen, driven by actions and touch -----------------------------------------------------

func _host(size: Vector2i) -> Dictionary:
	var holder := SubViewport.new()
	holder.size = size
	holder.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(holder)
	MenuApp.dp_override = 1.0
	var app: Control = MenuApp.new()
	app.set("input_kind", "keys")
	holder.add_child(app)
	await _frames(3)
	return {"holder": holder, "app": app}


func _screen_checks() -> void:
	_fresh_profile()
	for id: String in ["pip", "ridge"]:
		(Data.profile_data()["owned_cars"] as Array).append(id)
	var host := await _host(Vector2i(1280, 720))
	var app: Control = host["app"]
	app.call("open", "main")
	var screen: Control = app.call("open", "garage")
	await _frames(5)
	var stage: Control = screen.get("_stage")
	ok(str(screen.get("_mode")) == "wide", "a 1280 by 720 window uses the wide layout")
	ok(str(stage.get("car_id")) == "blade", "the garage opens on the car you drive")
	var f := root.get_viewport().gui_get_focus_owner()
	var focus: Control = app.get_viewport().gui_get_focus_owner()
	ok(focus != null and focus.name == "Car_blade", "the focus starts on the chosen car")
	app.call("handle_action", MenuInput.DOWN)
	await _frames(3)
	focus = app.get_viewport().gui_get_focus_owner()
	var second := str(GarageData.cars()[1]["id"])
	ok(focus != null and focus.name == "Car_" + second and str(screen.get("_shown")) == second, "down moves to the next car and shows it")
	await create_timer(0.7).timeout
	ok(str(stage.get("car_id")) == second, "the stage has swapped to it")
	app.call("handle_action", MenuInput.ACCEPT)
	await _frames(3)
	focus = app.get_viewport().gui_get_focus_owner()
	ok(focus != null and focus.name == "Drive", "choosing a car moves the focus to Drive")
	app.call("handle_action", MenuInput.ACCEPT)
	await _frames(2)
	ok(Data.selected_car() == second, "accept on Drive sets the car for the next race")
	# Locked car by keys: a long way down the list.
	for i in 12:
		app.call("handle_action", MenuInput.LEFT)
	var rook_tile := screen.get("_list").get_node_or_null("Car_rook") as Button
	ok(rook_tile != null, "the list has a locked car")
	(rook_tile as Button).grab_focus()
	await _frames(3)
	ok(str(screen.get("_shown")) == "rook" and (screen.get("_drive_button") as Button).disabled, "a locked car is shown and cannot be driven")
	var first_locked := false
	var tiles_after_owned := false
	for c in (screen.get("_list") as Control).get_children():
		var is_locked := not bool(GarageData.car(str(c.name).trim_prefix("Car_"))["owned"])
		if is_locked:
			first_locked = true
		elif first_locked:
			tiles_after_owned = true
	ok(first_locked and not tiles_after_owned, "the list shows owned cars first, then locked ones")
	# Touch: a tap on a tile and on a swatch (the press signals touch sends).
	var lights: Button = screen.get("_lights_button")
	lights.button_pressed = false
	await _frames(1)
	ok(CarLook.light_state(stage.call("look_of")).get("lights_on", true) == false, "the Lights button turns the lamps off")
	lights.button_pressed = true
	var zoom_btn := screen.find_child("ZoomIn", true, false) as Button
	var dist0: float = stage.get("_target_dist")
	zoom_btn.pressed.emit()
	ok(float(stage.get("_target_dist")) < dist0, "the zoom button zooms")
	app.call("handle_action", MenuInput.BACK)
	await _frames(3)
	ok(str(app.call("top_name")) != "garage", "Back leaves the garage")
	host["holder"].queue_free()
	await _frames(2)


# --- Layout floors -----------------------------------------------------------------------------------

func _measure(shape: String, where: String, host: Dictionary, expect_mode: String) -> void:
	var app: Control = host["app"]
	var size: Vector2 = Vector2((host["holder"] as SubViewport).size)
	var ppd: float = app.get("px_per_dp")
	var small := []
	var tiny := []
	var outside := []
	var count := 0
	for node: Node in app.find_children("*", "Control", true, false):
		var c := node as Control
		if not c.is_visible_in_tree():
			continue
		var xf := c.get_global_transform_with_canvas()
		var px_scale := xf.get_scale().x
		var rect := Rect2(xf.origin, c.size * px_scale)
		if c is BaseButton and c.mouse_filter != Control.MOUSE_FILTER_IGNORE:
			count += 1
			var dp := c.size * px_scale / ppd
			if dp.x < Look.MIN_TARGET - 0.01 or dp.y < Look.MIN_TARGET - 0.01:
				small.append("%s %.0fx%.0f" % [c.name, dp.x, dp.y])
			if rect.position.x < -1.0 or rect.end.x > size.x + 1.0:
				outside.append("%s %.0f..%.0f" % [c.name, rect.position.x, rect.end.x])
		if (c is Label and not (c as Label).text.is_empty()) or (c is Button and not (c as Button).text.is_empty()):
			var fs := c.get_theme_font_size("font_size")
			if fs * px_scale / ppd < Look.MIN_TEXT - 0.01:
				tiny.append("%s %.1f" % [c.name, fs * px_scale / ppd])
	ok(count > 0 and small.is_empty(), "%s %s: all %d tap targets are at least 48 dp" % [shape, where, count] + (" " + ", ".join(small) if not small.is_empty() else ""))
	ok(tiny.is_empty(), "%s %s: no text under 12 dp %s" % [shape, where, ", ".join(tiny)])
	ok(outside.is_empty(), "%s %s: every button is inside the window %s" % [shape, where, ", ".join(outside)])
	var screen: Control = app.call("top")
	ok(str(screen.get("_mode")) == expect_mode, "%s: the %s layout is used (%s)" % [shape, expect_mode, screen.get("_mode")])
	var stage: Control = screen.get("_stage")
	var s_dp := stage.size * stage.get_global_transform_with_canvas().get_scale().x / ppd
	ok(stage.is_visible_in_tree() and s_dp.x >= 230.0 and s_dp.y >= 150.0, "%s %s: the showroom keeps its floor size (%.0f x %.0f dp)" % [shape, where, s_dp.x, s_dp.y])
	# Rows drawn short and no cut labels (the same rules as menu_test's phone sideways pass).
	if bool(screen.get("short")):
		var bad := []
		for b: Button in screen.get("tiles"):
			if not is_instance_valid(b) or not b.is_visible_in_tree():
				continue
			var line := b.find_child("Line", true, false) != null
			if b.custom_minimum_size.y != (56.0 if line else 48.0):
				bad.append("%s is %.0f tall" % [b.name, b.custom_minimum_size.y])
			var t := b.find_child("Title", true, false) as Label
			if t != null and t.theme_type_variation != "TextTitleSmall":
				bad.append("%s name is %s" % [b.name, t.theme_type_variation])
		ok(bad.is_empty(), "%s %s: rows are 56 dp (48 without a line) with 17 dp names %s" % [shape, where, ", ".join(bad)])
	var cut := []
	for node: Node in screen.find_children("*", "Label", true, false):
		var l := node as Label
		if not l.is_visible_in_tree() or l.text.is_empty() or l.text_overrun_behavior == TextServer.OVERRUN_NO_TRIMMING or l.autowrap_mode != TextServer.AUTOWRAP_OFF:
			continue
		var text := l.text.to_upper() if l.uppercase else l.text
		var need := l.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size("font_size")).x
		if need > l.size.x + 1.0:
			cut.append("\"%s\" %.0f > %.0f" % [l.text.left(24), need, l.size.x])
	ok(cut.is_empty(), "%s %s: no label is cut with an ellipsis %s" % [shape, where, ", ".join(cut)])
	var drive: Control = screen.get("_drive_button")
	ok(drive.is_visible_in_tree() and Rect2(Vector2.ZERO, size).encloses(Rect2(drive.get_global_transform_with_canvas().origin, drive.size * ppd).grow(-1.0)), "%s %s: Drive is on screen" % [shape, where])


func _layout_checks() -> void:
	_fresh_profile()
	var shapes := [
		{"name": "desktop 1280x720", "size": Vector2i(1280, 720), "mode": "wide"},
		{"name": "desktop 1600x900", "size": Vector2i(1600, 900), "mode": "wide"},
		{"name": "phone sideways 800x360", "size": Vector2i(800, 360), "mode": "side"},
		{"name": "phone sideways 915x412", "size": Vector2i(915, 412), "mode": "side"},
		{"name": "phone upright 412x915", "size": Vector2i(412, 915), "mode": "stack"},
	]
	for sh: Dictionary in shapes:
		var host := await _host(sh["size"])
		var app: Control = host["app"]
		app.set("input_kind", "touch")
		app.call("_arrange")
		var screen: Control = app.call("open", "garage")
		await _frames(6)
		if sh["mode"] == "wide":
			await _measure(sh["name"], "garage", host, "wide")
		else:
			for tab: String in ["cars", "details", "paint"]:
				screen.call("_set_tab", tab)
				await _frames(4)
				await _measure(sh["name"], tab, host, str(sh["mode"]))
			ok(bool(screen.call("has_tabs")), "%s: shoulder buttons change the tab" % sh["name"])
			screen.call("_set_tab", "cars")
			screen.call("on_tab", 1)
			ok(str(screen.get("_tab")) == "details", "%s: the next tab is Details" % sh["name"])
		if bool(screen.get("short")):
			var bad := []
			for b: Button in screen.get("tiles"):
				if is_instance_valid(b) and b.is_visible_in_tree() and b.custom_minimum_size.y < 48.0:
					bad.append(b.name)
			ok(bad.is_empty(), "%s: list rows are at least 48 dp tall" % sh["name"])
		host["holder"].queue_free()
		await _frames(2)
	MenuApp.dp_override = 0.0


# --- Captures ---------------------------------------------------------------------------------------------

func _shot(name: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(shots_dir)
	image.save_png(shots_dir.path_join(name))
	print("shot ", name)


func _captures() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_fresh_profile()
	for id: String in ["pip", "skiff", "lumen"]:
		(Data.profile_data()["owned_cars"] as Array).append(id)
	Data.profile_data()["wallet"]["coins"] = 1200
	Data.profile_data()["cosmetics"] = ["paint_ice"]
	var game := Node.new()
	root.add_child(game)
	var app: Control = MenuApp.new()
	game.add_child(app)
	var runs := [
		{"tag": "desktop", "size": Vector2i(1600, 900), "dp": 1.25},
		{"tag": "phone", "size": Vector2i(915, 412), "dp": 1.0},
	]
	for run: Dictionary in runs:
		MenuApp.dp_override = float(run["dp"])
		DisplayServer.window_set_size(run["size"])
		app.set("input_kind", "touch" if run["tag"] == "phone" else "keys")
		await _frames(8)
		app.call("_arrange")
		app.call("back_to", "main")
		var screen: Control = app.call("open", "garage")
		await _frames(6)
		for id: String in ["blade", "tempest", "skiff"]:
			screen.call("_show", id, false)
			var stage: Control = screen.get("_stage")
			stage.call("set_spin", false)
			stage.set("yaw", 2.55)
			stage.set("pitch", 0.2)
			if run["tag"] == "phone":
				screen.call("_set_tab", "details" if id == "tempest" else "cars")
			await create_timer(2.6).timeout
			await _shot("garage_%s_%s.png" % [run["tag"], id])
		# The paint row open: a preview of a price not yet paid.
		screen.call("_show", "lumen", false)
		var stg: Control = screen.get("_stage")
		stg.call("set_spin", false)
		stg.set("yaw", 2.55)
		screen.call("_pick_paint", "paint_sunset")
		if run["tag"] == "phone":
			screen.call("_set_tab", "paint")
		await create_timer(2.6).timeout
		await _shot("garage_%s_paint.png" % run["tag"])
		app.call("back_to", "main")
		await _frames(3)
	MenuApp.dp_override = 0.0
