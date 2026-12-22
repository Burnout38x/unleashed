extends RefCounted
## Watches the event bus during one race and builds the summary rivals.gd apply_race() takes.
##   var t = RaceTracker.new()
##   t.arm(["vex", "wren", ...])        at the green light (the drivers on the grid)
##   ...                                takedown, contact and finished signals are counted
##   var s = t.summary(); t.disarm()    at the end
##   rivals.apply_race(s)
## The human is "p1" (also "player"). Contact counts only between you and a driver.

const Events := preload("res://games/unleashed/core/events.gd")
const PLAYER := ["p1", "player"]

var drivers: Dictionary = {}
var places: Dictionary = {}
var _bus: Object = null


func arm(driver_ids: Array, bus: Object = null) -> void:
	disarm()
	drivers = {}
	places = {}
	for id: Variant in driver_ids:
		if not PLAYER.has(str(id)):
			drivers[str(id)] = {"taken_me_down": 0, "took_them_down": 0, "contact": false}
	_bus = bus if bus != null else Events.bus()
	_bus.takedown.connect(_on_takedown)
	_bus.contact.connect(_on_contact)
	_bus.finished.connect(_on_finished)


func disarm() -> void:
	if _bus != null and is_instance_valid(_bus):
		for pair: Array in [[_bus.takedown, _on_takedown], [_bus.contact, _on_contact], [_bus.finished, _on_finished]]:
			if (pair[0] as Signal).is_connected(pair[1]):
				(pair[0] as Signal).disconnect(pair[1])
	_bus = null


func _on_takedown(attacker: String, victim: String, _cause: String) -> void:
	if PLAYER.has(victim) and drivers.has(attacker):
		drivers[attacker]["taken_me_down"] += 1
		drivers[attacker]["contact"] = true
	elif PLAYER.has(attacker) and drivers.has(victim):
		drivers[victim]["took_them_down"] += 1
		drivers[victim]["contact"] = true


func _on_contact(a: String, b: String, _strength: float, _point: Vector3) -> void:
	if PLAYER.has(a) and drivers.has(b):
		drivers[b]["contact"] = true
	elif PLAYER.has(b) and drivers.has(a):
		drivers[a]["contact"] = true


func _on_finished(car: String, place: int, _time: float) -> void:
	places["p1" if PLAYER.has(car) else car] = place


func summary() -> Dictionary:
	var mine := int(places.get("p1", 0))
	var out := {}
	for id: String in drivers:
		var ev: Dictionary = (drivers[id] as Dictionary).duplicate()
		ev["finished_ahead"] = mine > 1 and int(places.get(id, 0)) == mine - 1
		out[id] = ev
	return {"drivers": out}
