extends RefCounted
## The unlock engine (DESIGN.md section 6): turns the four unlock only conditions in
## roster/unlocks.json into grants. It reads the profile, listens to the event bus, counts
## feats, and grants each car once. No screens.
##
##   var t = preload("res://games/unleashed/unlocks/unlock_tracker.gd").new(profile)
##   t.start()                 # connect to Events.bus(); t.stop() disconnects
##   t.check_all() -> Array    # re-read the profile (mastery points, finale place, settled
##                             # rivals) and grant whatever is now met; returns car ids granted now
##   t.progress("rook") -> {have, target, text, done}     for the garage ("Knockout wins 3 of 5")
##
## What each condition listens to:
##   Rook    event_result: mode knockout, difficulty pro or legend, place 1   (never Rookie)
##   Wraith  event_result: event "d4e6" (the District 4 finale), place 1
##   Cinder  mastery_level(car, 10) for 3 different cars (also read from profile mastery points)
##   Halo    grudge_settled(driver) for 5 different drivers (a driver counts once)
## A purchase, the store and wallet_changed never count toward anything.
##
## Counters live in profile.data["unlocks"] (profile format 3).
##
## Granting. The economy's grant_car(car_id, source) is the one door to owning a car:
##   * if an economy object with grant_car is passed as `economy`, it is used. It is idempotent,
##     writes the ledger and emits car_granted itself, so granter_emits is set to true;
##   * otherwise the stand in below (adds the car to profile.data.owned_cars) is used.
## Swap at any time:  t.granter = Callable(some_object, "grant_car")   # (car_id, route) -> bool or {ok}
## With the stand in or a custom granter the tracker emits Events.bus().car_granted(car_id,
## "unlock") itself; a granter that emits it already needs t.granter_emits = true.

const Roster := preload("res://games/unleashed/roster/roster.gd")
const Events := preload("res://games/unleashed/core/events.gd")

const MASTERY_TOP := 10

var profile: RefCounted
var roster: RefCounted
var economy: Object = null
var granter: Callable = Callable()
var granter_emits := false
var autosave := true
var started := false
var granted_now: Array = []

var _connected: Array = []


func _init(p_profile: RefCounted, p_roster: RefCounted = null, p_economy: Object = null) -> void:
	profile = p_profile
	roster = p_roster if p_roster != null else Roster.shared()
	economy = p_economy
	if economy != null and economy.has_method("grant_car"):
		granter = Callable(economy, "grant_car")
		granter_emits = true
	else:
		granter = Callable(self, "standin_grant")


# ---------- bus ----------

func start() -> void:
	if started:
		return
	started = true
	var bus := Events.bus()
	_connect(bus, "event_result", _on_event_result)
	_connect(bus, "mastery_level", _on_mastery_level)
	_connect(bus, "grudge_settled", _on_grudge_settled)
	check_all()


func stop() -> void:
	var bus := Events.bus()
	for pair: Array in _connected:
		if bus.is_connected(pair[0], pair[1]):
			bus.disconnect(pair[0], pair[1])
	_connected.clear()
	started = false


func _connect(bus: Object, sig: String, fn: Callable) -> void:
	if bus.has_signal(sig):
		bus.connect(sig, fn)
		_connected.append([sig, fn])


func _on_event_result(event_id: String, mode: String, difficulty: String, place: int, _car_id: String, _cap: String) -> void:
	if not roster.ok or place != 1:
		return
	var st := _state()
	for u: Dictionary in roster.unlock_defs():
		if u["signal"] != "event_result":
			continue
		if u.has("event_id") and u["event_id"] != event_id:
			continue
		if u.has("mode") and u["mode"] != mode:
			continue
		if u.has("difficulties") and not (u["difficulties"] as Array).has(difficulty):
			continue
		if int(u.get("place", 1)) != place:
			continue
		if u["kind"] == "count":
			st[u["counter"]] = int(st.get(u["counter"], 0)) + 1
		elif u["kind"] == "flag":
			st[u["flag"]] = true
	_evaluate_all()


func _on_mastery_level(car_id: String, level: int) -> void:
	if not roster.ok or level < MASTERY_TOP or not roster.has_car(car_id):
		return
	_add_to_set("mastery10_cars", car_id)
	_evaluate_all()


func _on_grudge_settled(driver: String) -> void:
	if not roster.ok or driver.is_empty():
		return
	_add_to_set("settled_drivers", driver)
	_evaluate_all()


# ---------- reading the profile ----------

## Re-reads what the profile already says (mastery points, finale result, settled rivals),
## then grants whatever is met. Safe to call as often as you like.
func check_all() -> Array:
	granted_now = []
	if not roster.ok:
		return granted_now
	var data: Dictionary = profile.data
	# Mastery: points to level with the design's table.
	var top_points: int = (roster.mastery_points() as Array)[MASTERY_TOP - 1]
	for car_id: String in (data.get("mastery", {}) as Dictionary):
		if roster.has_car(car_id) and int(data["mastery"][car_id]) >= top_points:
			_add_to_set("mastery10_cars", car_id)
	# The District 4 finale: a recorded first place.
	for u: Dictionary in roster.unlock_defs():
		if u["kind"] == "flag" and u.has("event_id"):
			var best: int = int(((data.get("career", {}) as Dictionary).get("best_places", {}) as Dictionary).get(u["event_id"], 0))
			if best == int(u.get("place", 1)):
				_state()[u["flag"]] = true
	# Settled rivals: rivals[driver].settled true or a count above 0.
	for driver: String in (data.get("rivals", {}) as Dictionary):
		var rec: Variant = data["rivals"][driver]
		if rec is Dictionary:
			var s: Variant = (rec as Dictionary).get("settled", false)
			if (typeof(s) == TYPE_BOOL and s) or ((typeof(s) == TYPE_INT or typeof(s) == TYPE_FLOAT) and s > 0):
				_add_to_set("settled_drivers", driver)
	_evaluate_all()
	return granted_now


# ---------- evaluating ----------

func have(u: Dictionary) -> int:
	var st := _state()
	match String(u["kind"]):
		"count":
			return int(st.get(u["counter"], 0))
		"flag":
			return 1 if bool(st.get(u["flag"], false)) else 0
		"mastery", "set":
			return (st.get(u["counter"], []) as Array).size()
	return 0


func is_met(u: Dictionary) -> bool:
	return have(u) >= int(u["target"])


## For the garage: how far along an unlock only car is.
func progress(car_id: String) -> Dictionary:
	var u: Dictionary = roster.unlock_for_car(car_id)
	if u.is_empty():
		return {}
	var h := mini(have(u), int(u["target"]))
	return {"have": h, "target": int(u["target"]), "done": owned(car_id) or is_met(u),
			"text": String(u["text"]), "short": "%s %d of %d" % [_short(u), h, int(u["target"])]}


func _short(u: Dictionary) -> String:
	match String(u["id"]):
		"rook_knockout":
			return "Knockout wins"
		"wraith_finale":
			return "District 4 finale"
		"cinder_mastery":
			return "Cars at mastery 10"
		"halo_grudges":
			return "Grudges settled"
	return String(u["id"])


func owned(car_id: String) -> bool:
	return (profile.data["owned_cars"] as Array).has(car_id)


func _evaluate_all() -> void:
	for u: Dictionary in roster.unlock_defs():
		if is_met(u):
			_grant(u)
	if autosave and started:
		profile.save()


## Grants once. A car already owned (by any route) is left alone and nothing is emitted.
func _grant(u: Dictionary) -> void:
	var car_id: String = u["car"]
	if owned(car_id):
		return
	if roster.route_of(car_id) != "unlock":
		return
	var res: Variant = granter.call(car_id, "unlock")
	var good: bool = (typeof(res) == TYPE_BOOL and res) or (res is Dictionary and bool(res.get("ok", false)))
	if not good or not owned(car_id):
		return
	granted_now.append(car_id)
	if not granter_emits:
		var bus := Events.bus()
		if bus.has_signal("car_granted"):
			bus.emit_signal("car_granted", car_id, "unlock")


## Stand in for S8's grant_car(car_id, route). Only the unlock route is accepted here, and a
## car that is not on that route is refused, so it can never hand out a bought or Odyssey car.
func standin_grant(car_id: String, route: String) -> bool:
	if route != "unlock" or roster.route_of(car_id) != "unlock":
		return false
	var owned_list: Array = profile.data["owned_cars"]
	if not owned_list.has(car_id):
		owned_list.append(car_id)
	if autosave:
		profile.save()
	return true


# ---------- state ----------

func _state() -> Dictionary:
	if typeof(profile.data.get("unlocks")) != TYPE_DICTIONARY:
		profile.data["unlocks"] = {}
	return profile.data["unlocks"]


func _add_to_set(key: String, value: String) -> void:
	var st := _state()
	if typeof(st.get(key, null)) != TYPE_ARRAY:
		st[key] = []
	if not (st[key] as Array).has(value):
		(st[key] as Array).append(value)
