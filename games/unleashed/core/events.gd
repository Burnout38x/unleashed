extends Object
## The game's event bus: one shared object every part of Unleashed talks through,
## so slices can be built apart and still meet. Car ids are "player" or a driver id.
##
## Use (no autoloads and no class_name: a game pack cannot rely on either):
##   const Events := preload("res://games/unleashed/core/events.gd")
##   Events.bus().lap.connect(_on_lap)
##   Events.bus().lap.emit("player", 2, 41.4)
## Signal names and argument order are a contract between slices (DESIGN.md
## section 9). Add signals at the end; never rename or reorder existing ones.

signal race_state(state: String)
signal lap(car: String, lap_number: int, time: float)
signal position_changed(car: String, place: int)
signal drift_started(car: String)
signal drift_ended(car: String, clean: bool)
signal cell_filled(car: String, cells: int)
signal boost(car: String, on: bool)
signal unleash(car: String, on: bool)
signal near_miss(car: String, other: String)
signal slipstream(car: String, on: bool)
signal contact(a: String, b: String, strength: float, point: Vector3)
signal takedown(attacker: String, victim: String, cause: String)
signal wreck(car: String, point: Vector3, strength: float)
signal respawned(car: String)
signal gadget_picked(car: String, kind: String)
signal gadget_used(car: String, kind: String)
signal gadget_hit(kind: String, from: String, to: String)
signal knockout_warning(car: String)
signal eliminated(car: String)
signal finished(car: String, place: int, time: float)
signal rival_named(driver: String)
signal wallet_changed(coins: int, embers: int, source: String)

## Added by S16 (DESIGN.md section 9, new signals of the levels and roster revision). Ids as in section 9; controller is human, ai or remote.
signal skill_used(car: String, skill: String)
signal skill_ready(car: String, skill: String)
signal skill_mark(attacker: String, victim: String, on: bool)
signal event_result(event_id: String, mode: String, difficulty: String, place: int, car_id: String, cap: String)
signal grudge_settled(driver: String)
signal mastery_level(car_id: String, level: int)
signal car_granted(car_id: String, route: String)
signal trial_completed(car_id: String, trial: int)
signal odyssey_window(car_id: String, open: bool)
signal objective(mission_id: String, state: String, progress: float)
signal mission_result(mission_id: String, stars: int)
signal control_changed(car: String, controller: String)

static var _bus: Object = null


## The one shared bus, made on first use.
static func bus() -> Object:
	if _bus == null:
		_bus = new()
	return _bus


## Frees the bus (and with it every connection). Called when the game exits and by tests.
static func reset() -> void:
	if _bus != null:
		_bus.free()
		_bus = null
