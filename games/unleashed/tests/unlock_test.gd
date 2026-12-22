extends SceneTree
## Headless unlock test (S16). Final line:  UNLOCK PASS <n> checks   or   UNLOCK FAIL <reason>
## Run: godot --headless --path <project> --script res://games/unleashed/tests/unlock_test.gd
## Drives each unlock condition from a fresh profile to the grant, through the event bus and through the profile.
## Memory only: never touches a real save.

const Roster := preload("res://games/unleashed/roster/roster.gd")
const Tracker := preload("res://games/unleashed/unlocks/unlock_tracker.gd")
const Profile := preload("res://games/unleashed/progress/profile.gd")
const Economy := preload("res://games/unleashed/economy/economy.gd")
const Events := preload("res://games/unleashed/core/events.gd")

var checks := 0
var failed := ""
var granted: Array = []      # [car_id, route] in the order car_granted fired
var mock_calls: Array = []
var mock_works := true
var mock_emits := false


func _initialize() -> void:
	Profile.use_memory_only(true)
	_fresh_profile()
	_rook()
	_wraith()
	_cinder()
	_halo()
	_never_from_money()
	_idempotence_and_order()
	_swapped_granter()
	_standin_limits()
	_persistence()
	_stop()
	Events.reset()
	if failed.is_empty():
		print("UNLOCK PASS %d checks" % checks)
		quit(0)
	else:
		print("UNLOCK FAIL " + failed)
		quit(1)


func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond and failed.is_empty():
		failed = what


## A fresh profile, a fresh bus, a started tracker; records every car_granted.
func make(slot: String = "unlock-test") -> Array:
	Events.reset()
	granted = []
	var p := Profile.new("zz-test-unleashed", slot)
	var t: RefCounted = Tracker.new(p)
	t.autosave = false
	t.start()
	Events.bus().car_granted.connect(func(car_id: String, route: String) -> void: granted.append([car_id, route]))
	return [p, t]


func owned(p: RefCounted) -> Array:
	return p.data["owned_cars"]


func result(event_id: String, mode: String, difficulty: String, place: int) -> void:
	Events.bus().event_result.emit(event_id, mode, difficulty, place, "blade", "common")


func _fresh_profile() -> void:
	var pt := make()
	var p: RefCounted = pt[0]
	var t: RefCounted = pt[1]
	ok(t.roster.ok, "roster did not load: " + t.roster.error)
	ok(owned(p) == ["blade"], "fresh profile owns more than Blade")
	ok(t.check_all().is_empty(), "a fresh profile granted something")
	ok(granted.is_empty() and owned(p) == ["blade"], "fresh profile changed")
	for car_id: String in ["rook", "wraith", "cinder", "halo"]:
		var pr: Dictionary = t.progress(car_id)
		ok(pr["have"] == 0 and not pr["done"], "progress at start for " + car_id)
	ok(t.progress("rook")["short"] == "Knockout wins 0 of 5", "garage text: " + str(t.progress("rook")))
	ok(t.progress("pip").is_empty() and t.progress("meridian").is_empty(), "progress for a car with no unlock")
	# Events that mean nothing.
	result("d1e1", "circuit", "pro", 1)
	Events.bus().wallet_changed.emit(100, 5, "race")
	Events.bus().finished.emit("player", 1, 80.0)
	ok(granted.is_empty() and owned(p) == ["blade"], "an unrelated event granted a car")
	# What the grant path is today (printed for the lead).
	var eco := Economy.new(p)
	var t2: RefCounted = Tracker.new(p, null, eco)
	print("NOTE grant path with an economy object: %s" % ("economy.grant_car" if eco.has_method("grant_car") else "stand in (economy has no grant_car yet)"))
	ok(t2.granter.is_valid(), "no granter")
	t.stop()


# ---------- Rook: 5 Knockout wins at Pro or Legend ----------

func _rook() -> void:
	var pt := make()
	var p: RefCounted = pt[0]
	var t: RefCounted = pt[1]
	for i in 4:
		result("d1e4", "knockout", "pro", 1)
	ok(not owned(p).has("rook") and granted.is_empty(), "Rook granted after 4 wins")
	ok(t.progress("rook")["short"] == "Knockout wins 4 of 5", "progress after 4: " + t.progress("rook")["short"])
	# None of these may count.
	for i in 6:
		result("d1e4", "knockout", "rookie", 1)       # Rookie
	result("d1e4", "knockout", "pro", 2)              # not a win
	result("d1e4", "knockout", "legend", 3)
	result("d1e1", "circuit", "legend", 1)            # not Knockout
	result("d1e5", "time_attack", "pro", 1)
	result("d1e4", "grudge", "pro", 1)
	result("d1e4", "KNOCKOUT", "Pro", 1)              # wrong spelling is not guessed at
	ok(not owned(p).has("rook") and granted.is_empty(), "Rook granted from something that must not count")
	ok(t.progress("rook")["have"] == 4, "an ignored result moved the counter to %d" % t.progress("rook")["have"])
	result("d2e4", "knockout", "legend", 1)           # the fifth, at Legend, in another district
	ok(owned(p).has("rook"), "Rook not granted on the fifth win")
	ok(granted == [["rook", "unlock"]], "car_granted wrong: " + str(granted))
	ok(t.progress("rook")["done"], "progress not done")
	# Met again: still once.
	for i in 3:
		result("d3e4", "knockout", "pro", 1)
	ok((owned(p) as Array).count("rook") == 1 and granted.size() == 1, "Rook granted twice")
	ok(owned(p).size() == 2, "something besides Rook was granted: " + str(owned(p)))


# ---------- Wraith: win the District 4 finale ----------

func _wraith() -> void:
	var pt := make()
	var p: RefCounted = pt[0]
	var t: RefCounted = pt[1]
	result("d4e5", "circuit", "pro", 1)     # another District 4 event
	result("d3e6", "circuit", "pro", 1)     # District 3's finale
	result("d5e6", "circuit", "legend", 1)  # District 5's finale
	result("d4e6", "circuit", "pro", 2)     # lost the finale
	result("d4e6", "circuit", "pro", 8)
	ok(owned(p) == ["blade"] and granted.is_empty(), "Wraith granted from the wrong event or place")
	ok(not t.progress("wraith")["done"] and t.progress("wraith")["have"] == 0, "Wraith progress moved")
	result("d4e6", "circuit", "rookie", 1)  # any difficulty wins the finale
	ok(owned(p).has("wraith") and granted == [["wraith", "unlock"]], "Wraith not granted by the finale win")
	result("d4e6", "circuit", "pro", 1)
	ok((owned(p) as Array).count("wraith") == 1 and granted.size() == 1, "Wraith granted twice")
	# From the saved profile alone: the finale won before the tracker existed.
	Events.reset()
	var p2 := Profile.new("zz-test-unleashed", "unlock-test-w2")
	p2.data["career"]["best_places"]["d4e6"] = 1
	var t2: RefCounted = Tracker.new(p2)
	t2.autosave = false
	ok(t2.check_all() == ["wraith"], "profile with a finale win did not grant Wraith")
	ok(t2.check_all().is_empty(), "second check_all granted again")
	var p3 := Profile.new("zz-test-unleashed", "unlock-test-w3")
	p3.data["career"]["best_places"]["d4e6"] = 3
	p3.data["career"]["best_places"]["d4e5"] = 1
	var t3: RefCounted = Tracker.new(p3)
	t3.autosave = false
	ok(t3.check_all().is_empty() and owned(p3) == ["blade"], "a lost finale granted Wraith")


# ---------- Cinder: mastery 10 with any 3 cars ----------

func _cinder() -> void:
	var pt := make()
	var p: RefCounted = pt[0]
	var t: RefCounted = pt[1]
	var bus := Events.bus()
	bus.mastery_level.emit("blade", 9)
	bus.mastery_level.emit("blade", 10)
	bus.mastery_level.emit("blade", 10)       # the same car again does not count twice
	bus.mastery_level.emit("pip", 8)
	bus.mastery_level.emit("ghost_car", 10)   # not a car of the roster
	ok(t.progress("cinder")["have"] == 1, "mastery count after one car: %d" % t.progress("cinder")["have"])
	bus.mastery_level.emit("pip", 10)
	ok(t.progress("cinder")["have"] == 2 and not owned(p).has("cinder"), "Cinder granted with 2 cars")
	bus.mastery_level.emit("ridge", 10)
	ok(owned(p).has("cinder") and granted == [["cinder", "unlock"]], "Cinder not granted with 3 cars")
	bus.mastery_level.emit("vapor", 10)
	ok((owned(p) as Array).count("cinder") == 1 and granted.size() == 1, "Cinder granted twice")
	# From mastery points in the profile (level 10 = 1200 points).
	Events.reset()
	var p2 := Profile.new("zz-test-unleashed", "unlock-test-c2")
	p2.data["mastery"] = {"blade": 1200, "pip": 5000, "ridge": 1199, "vapor": 1100}
	var t2: RefCounted = Tracker.new(p2)
	t2.autosave = false
	ok(t2.check_all().is_empty() and t2.progress("cinder")["have"] == 2, "points below 1200 counted")
	p2.data["mastery"]["ridge"] = 1200
	ok(t2.check_all() == ["cinder"], "three cars at 1200 points did not grant Cinder")
	# Points and signals together are one set, not a sum.
	Events.reset()
	var p3 := Profile.new("zz-test-unleashed", "unlock-test-c3")
	p3.data["mastery"] = {"blade": 1200, "pip": 1200}
	var t3: RefCounted = Tracker.new(p3)
	t3.autosave = false
	t3.start()
	Events.bus().mastery_level.emit("blade", 10)
	Events.bus().mastery_level.emit("pip", 10)
	ok(not owned(p3).has("cinder") and t3.progress("cinder")["have"] == 2, "same cars counted twice across points and signals")
	Events.bus().mastery_level.emit("arc", 10)
	ok(owned(p3).has("cinder"), "third car by signal after two by points did not grant Cinder")
	t3.stop()
	t.stop()


# ---------- Halo: settle grudges with 5 different drivers ----------

func _halo() -> void:
	var pt := make()
	var p: RefCounted = pt[0]
	var t: RefCounted = pt[1]
	var bus := Events.bus()
	for d: String in ["vex", "vex", "brask", "tallis", "wren", "vex", ""]:
		bus.grudge_settled.emit(d)
	ok(t.progress("halo")["have"] == 4, "settled count %d, expected 4 (a driver counts once, empty is ignored)" % t.progress("halo")["have"])
	ok(not owned(p).has("halo") and granted.is_empty(), "Halo granted with 4 drivers")
	bus.grudge_settled.emit("corvo")
	ok(owned(p).has("halo") and granted == [["halo", "unlock"]], "Halo not granted with 5 drivers")
	bus.grudge_settled.emit("ash")
	bus.grudge_settled.emit("vex")
	ok((owned(p) as Array).count("halo") == 1 and granted.size() == 1, "Halo granted twice")
	# From rival records in the profile.
	Events.reset()
	var p2 := Profile.new("zz-test-unleashed", "unlock-test-h2")
	p2.data["rivals"] = {"vex": {"grudge": 0, "settled": true}, "brask": {"grudge": 60, "settled": false}, "tallis": {"settled": true},
			"wren": {"settled": true}, "corvo": {"settled": 2}, "ash": {"grudge": 10}}
	var t2: RefCounted = Tracker.new(p2)
	t2.autosave = false
	ok(t2.check_all().is_empty() and t2.progress("halo")["have"] == 4, "profile rival records counted wrong")
	p2.data["rivals"]["brask"]["settled"] = true
	ok(t2.check_all() == ["halo"], "five settled rivals in the profile did not grant Halo")
	t.stop()


# ---------- money, shop, store and Rookie never unlock ----------

func _never_from_money() -> void:
	var pt := make()
	var p: RefCounted = pt[0]
	var t: RefCounted = pt[1]
	var eco := Economy.new(p)
	eco.set_autosave(false)
	eco.admin_grant_coins(10000000)
	eco.admin_grant_embers(1000000)
	for id: String in ["pip", "ridge", "bruiser", "vapor", "arc"]:
		eco.purchase("licence", id)
		eco.purchase("car", id)
	for product: Dictionary in eco.store_products():
		eco.store_grant(String(product["id"]))
	Events.bus().wallet_changed.emit(1, 1, "purchase")
	Events.bus().wallet_changed.emit(1, 1, "store_sim")
	for car_id: String in ["rook", "wraith", "cinder", "halo", "meridian", "zenith"]:
		ok(not owned(p).has(car_id), "%s arrived through money or a purchase" % car_id)
	ok(t.check_all().is_empty(), "check_all granted after purchases")
	# Purchases emit car_granted(id, "purchase") by design, but only for bought cars; an unlock only
	# or Odyssey car is never granted by a purchase, and unlock cars only arrive on the unlock route.
	for g: Array in granted:
		var gid: String = g[0]
		var groute: String = t.roster.route_of(gid)
		ok(groute != "unlock" and groute != "odyssey" or g[1] != "purchase", "%s (route %s) was granted by a purchase" % [gid, groute])
		ok(g[1] != "purchase" or groute == "bought", "a purchase granted %s, which is not a bought car" % gid)
		ok(groute != "unlock" or g[1] == "unlock", "unlock car %s arrived with route %s" % [gid, g[1]])
	ok(granted.size() > 0 and granted.all(func(g: Array) -> bool: return g[1] == "purchase"), "the purchases did not emit only purchase grants: " + str(granted))
	ok(t.progress("rook")["have"] == 0 and t.progress("halo")["have"] == 0, "purchases moved a counter")
	t.stop()


# ---------- the whole set, in any order, once each ----------

func _idempotence_and_order() -> void:
	var pt := make()
	var p: RefCounted = pt[0]
	var t: RefCounted = pt[1]
	var bus := Events.bus()
	for d: String in ["a", "b", "c", "d", "e"]:
		bus.grudge_settled.emit(d)
	for car_id: String in ["blade", "pip", "ridge"]:
		bus.mastery_level.emit(car_id, 10)
	result("d4e6", "circuit", "pro", 1)
	for i in 5:
		result("d1e4", "knockout", "legend", 1)
	ok(_same(owned(p), ["blade", "halo", "cinder", "wraith", "rook"]), "owned after all four: " + str(owned(p)))
	ok(granted.size() == 4, "expected 4 grants, got %d" % granted.size())
	for g: Array in granted:
		ok(g[1] == "unlock", "grant route was " + str(g[1]))
	# Replay the whole stream and re-check: nothing changes.
	for d: String in ["a", "b", "c", "d", "e"]:
		bus.grudge_settled.emit(d)
	result("d4e6", "circuit", "pro", 1)
	t.check_all()
	t.check_all()
	ok(granted.size() == 4 and owned(p).size() == 5, "replay granted again")
	ok(not owned(p).has("meridian") and not owned(p).has("zenith") and not owned(p).has("pip"), "a bought or Odyssey car arrived")
	t.stop()


# ---------- a different grant function (the economy's, later) ----------

func mock_grant(car_id: String, route: String) -> Variant:
	mock_calls.append([car_id, route])
	if not mock_works:
		return {"ok": false, "reason": "refused"}
	var p: RefCounted = mock_profile
	(p.data["owned_cars"] as Array).append(car_id)
	if mock_emits:
		Events.bus().car_granted.emit(car_id, route)
	return {"ok": true, "reason": ""}

var mock_profile: RefCounted = null


func _swapped_granter() -> void:
	var pt := make()
	var p: RefCounted = pt[0]
	var t: RefCounted = pt[1]
	mock_profile = p
	mock_calls = []
	mock_works = false
	t.granter = Callable(self, "mock_grant")
	for d: String in ["a", "b", "c", "d", "e"]:
		Events.bus().grudge_settled.emit(d)
	ok(mock_calls.size() >= 1 and mock_calls[0] == ["halo", "unlock"], "swapped granter not called with (halo, unlock): " + str(mock_calls))
	ok(not owned(p).has("halo") and granted.is_empty(), "a refused grant still counted as granted")
	ok(t.progress("halo")["have"] == 5, "the counter was lost when the grant was refused")
	mock_works = true
	var got: Array = t.check_all()
	ok(got == ["halo"] and owned(p).has("halo") and granted == [["halo", "unlock"]], "retry after a refused grant failed: " + str(got))
	ok((owned(p) as Array).count("halo") == 1, "retry owned Halo twice")
	var calls_before := mock_calls.size()
	t.check_all()
	ok(mock_calls.size() == calls_before, "granter called again for an owned car")
	# A granter that emits car_granted itself: the tracker stays quiet when told so.
	var pt2 := make("unlock-test-m2")
	var p2: RefCounted = pt2[0]
	var t2: RefCounted = pt2[1]
	mock_profile = p2
	mock_emits = true
	t2.granter_emits = true
	t2.granter = Callable(self, "mock_grant")
	for d: String in ["a", "b", "c", "d", "e"]:
		Events.bus().grudge_settled.emit(d)
	ok(owned(p2).has("halo") and granted == [["halo", "unlock"]], "granter_emits true: signal count wrong " + str(granted))
	mock_emits = false
	t.stop()
	t2.stop()


func _standin_limits() -> void:
	var pt := make()
	var p: RefCounted = pt[0]
	var t: RefCounted = pt[1]
	ok(not t.standin_grant("pip", "unlock"), "stand in granted a bought car")
	ok(not t.standin_grant("meridian", "odyssey"), "stand in granted an Odyssey car")
	ok(not t.standin_grant("meridian", "unlock"), "stand in granted an Odyssey car as unlock")
	ok(not t.standin_grant("rook", "bought"), "stand in granted Rook as bought")
	ok(not t.standin_grant("nobody", "unlock"), "stand in granted an unknown car")
	ok(owned(p) == ["blade"], "stand in changed the profile when refusing")
	ok(t.standin_grant("rook", "unlock") and owned(p) == ["blade", "rook"], "stand in refused a real unlock")
	ok(t.standin_grant("rook", "unlock") and owned(p) == ["blade", "rook"], "stand in duplicated a car")
	t.stop()


# ---------- counters survive a save and a load ----------

func _persistence() -> void:
	Events.reset()
	var p := Profile.new("zz-test-unleashed", "unlock-test-save")
	var t: RefCounted = Tracker.new(p)
	t.autosave = true
	t.start()
	for i in 3:
		result("d1e4", "knockout", "pro", 1)
	Events.bus().grudge_settled.emit("vex")
	Events.bus().mastery_level.emit("blade", 10)
	t.stop()
	var p2 := Profile.new("zz-test-unleashed", "unlock-test-save")
	ok(p2.load_profile() == "ok", "saved profile did not load")
	var t2: RefCounted = Tracker.new(p2)
	t2.autosave = true
	t2.start()
	ok(t2.progress("rook")["have"] == 3 and t2.progress("halo")["have"] == 1 and t2.progress("cinder")["have"] == 1, "counters lost over save and load")
	result("d1e4", "knockout", "pro", 1)
	result("d1e4", "knockout", "pro", 1)
	ok(p2.data["owned_cars"].has("rook"), "Rook not granted after reload")
	# The grant itself was saved.
	var p3 := Profile.new("zz-test-unleashed", "unlock-test-save")
	p3.load_profile()
	ok(p3.data["owned_cars"].has("rook"), "the grant was not saved")
	t2.stop()


func _stop() -> void:
	var pt := make()
	var p: RefCounted = pt[0]
	var t: RefCounted = pt[1]
	t.stop()
	for i in 6:
		result("d1e4", "knockout", "pro", 1)
	ok(owned(p) == ["blade"] and granted.is_empty(), "a stopped tracker still listened")
	t.start()
	t.start()    # starting twice must not double count
	for i in 5:
		result("d1e4", "knockout", "pro", 1)
	ok(owned(p).has("rook") and granted.size() == 1, "restarted tracker: " + str(granted))
	t.stop()


func _same(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for x: Variant in a:
		if not b.has(x):
			return false
	return true
