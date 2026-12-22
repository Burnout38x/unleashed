extends RefCounted
## Charge: the three cell meter every car carries (DESIGN.md section 4).
##
## Filled by drifting through a bend, a clean drift exit, slipstream, near
## misses and takedowns; spent by boost (half a cell a second, never while
## drifting); a full meter can be spent at once on Unleash (four seconds,
## faster, any contact with a car is a takedown, nothing fills meanwhile).
##
## The car (scripts/car.gd) owns one of these and feeds it each physics step;
## it applies the forces. Every change worth hearing about goes out on the
## event bus with the car's id. Numbers marked (est.) are estimates from the
## design, not measured feel.

const Events := preload("res://games/unleashed/core/events.gd")

## Cells in a full meter.
const CELLS := 3.0
## Drift fill, cells a second, from DRIFT_MIN_ANGLE and from DRIFT_HIGH_ANGLE up (degrees).
const DRIFT_FILL := 0.4
const DRIFT_FILL_HIGH := 0.6
const DRIFT_MIN_ANGLE := 10.0
const DRIFT_HIGH_ANGLE := 30.0
## Drifting fills only above this speed (m/s, 50 km/h).
const DRIFT_MIN_SPEED := 14.0
## Drifting fills only while the path turns at least this fast (rad/s, est.),
## so a weave on a straight (which turns one way, then back) earns nothing.
## The turn is read from a smoothed "road heading": the direction of travel
## passed twice through a lag of ROAD_HEADING_LAG seconds, which follows a
## bend held for a second or more but not a swing that comes back.
const DRIFT_MIN_TURN := 0.15
const ROAD_HEADING_LAG := 1.0
## Fill earned before the turn shows is held for up to this many seconds of
## drifting and paid once it does (lost if the drift ends first).
const DRIFT_HOLD_TIME := 2.0
## Clean exit: slide under this angle (degrees) within this many seconds of a
## drift that earned Charge ending pays a bonus (cells).
const CLEAN_EXIT_ANGLE := 5.0
const CLEAN_EXIT_WINDOW := 0.4
const CLEAN_EXIT_BONUS := 0.2
## A takedown credited to this car (cells).
const TAKEDOWN_BONUS := 1.0
## Boost spends this many cells a second.
const BOOST_SPEND := 0.5
## Unleash length (s).
const UNLEASH_TIME := 4.0
## Boost and Drift count as pressed together when the second press comes
## within this many seconds of a boost that began on a full meter.
const UNLEASH_CHORD_WINDOW := 0.25

## The Charge rules table: every number a skill, race rule or gadget may change
## for one car (DESIGN.md sections 4 and 4B). Each car's Charge holds its own
## copy in `rules` (the car's `rules` is the same dictionary) and reads it every
## step, so a change acts at once. Defaults equal the design's table.
const DEFAULT_RULES := {
	# Drift fill (cells a second) from drift_min_angle, and from drift_high_angle up (degrees),
	# above drift_min_speed (m/s) while the path turns at least drift_min_turn (rad/s).
	"drift_fill": DRIFT_FILL,
	"drift_fill_high": DRIFT_FILL_HIGH,
	"drift_min_angle": DRIFT_MIN_ANGLE,
	"drift_high_angle": DRIFT_HIGH_ANGLE,
	"drift_min_speed": DRIFT_MIN_SPEED,
	"drift_min_turn": DRIFT_MIN_TURN,
	# Clean exit: slide under clean_exit_angle within clean_exit_window s of a drift that earned.
	"clean_exit_bonus": CLEAN_EXIT_BONUS,
	"clean_exit_angle": CLEAN_EXIT_ANGLE,
	"clean_exit_window": CLEAN_EXIT_WINDOW,
	# Near miss (charge/traffic.gd): side gap (m), lowest speed (m/s), cells.
	"near_miss_bonus": 0.25,
	"near_miss_gap": 1.0,
	"near_miss_min_speed": 120.0 / 3.6,
	# Slipstream (charge/traffic.gd): zone behind a car (m), time to start (s),
	# cells a second, top speed multiplier while in it.
	"slipstream_length": 18.0,
	"slipstream_half_width": 3.0,
	"slipstream_delay": 0.8,
	"slipstream_fill": 0.4,
	"slipstream_top_mult": 1.04,
	# Fill multiplier other cars get while drafting this car as it boosts (Overdrive: 1.5).
	"boost_draft_fill_mult": 1.0,
	"takedown_bonus": TAKEDOWN_BONUS,
	# Boost: seconds one cell lasts, top speed multiplier.
	"seconds_per_cell": 1.0 / BOOST_SPEND,
	"boost_top_mult": 1.2,
	# Unleash: length (s), top speed multiplier.
	"unleash_time": UNLEASH_TIME,
	"unleash_top_mult": 1.3,
	# Cells returned when an Unleash ends on its own, plus this per takedown made
	# during it, at most unleash_refund_max in all (Echo Charge: 0.5, 0.25, 1.0).
	"unleash_refund": 0.0,
	"unleash_refund_per_takedown": 0.0,
	"unleash_refund_max": 1.0,
	# Multipliers on the car's own numbers (Late Apex brakes, Slingshot top speed).
	"brake_mult": 1.0,
	"steer_mult": 1.0,
	"top_speed_mult": 1.0,
}

## The id used on the event bus: "player" or a driver id.
var car_id := "player"
## This car's rules (DEFAULT_RULES keys). Change values, never remove keys.
var rules: Dictionary = DEFAULT_RULES.duplicate()
## Charge in cells, 0 to CELLS.
var cells := 0.0
var boosting := false
var unleashed := false
## Seconds of Unleash left.
var unleash_left := 0.0
## How fast the smoothed road heading is turning (rad/s, never negative).
var path_turn_rate := 0.0
## Charge banked by the current (or last) drift, in cells.
var drift_banked := 0.0

var _clock := 0.0
var _drifting := false
var _pending := 0.0
var _exit_timer := -1.0
var _road1 := 0.0
var _road2 := 0.0
var _unwrapped := 0.0
var _last_heading := NAN
var _boost_full_at := -100.0
var _unleash_takedowns := 0
var _bus: Object = null


func _init(id: String = "player") -> void:
	car_id = id


## One number of the rules table (the default if a key went missing).
func rule(key: String) -> float:
	return float(rules.get(key, DEFAULT_RULES.get(key, 0.0)))


## Adds Charge from any source (drift, clean_exit, slipstream, near_miss,
## takedown, unleash_refund, or a gadget's "spare_cell"). Nothing fills during
## Unleash; the meter never passes CELLS. Returns the cells actually added.
func add(amount: float, _source: String = "") -> float:
	if unleashed or amount <= 0.0:
		return 0.0
	var before := whole_cells()
	var was := cells
	cells = minf(CELLS, cells + amount)
	var after := whole_cells()
	if after > before:
		Events.bus().cell_filled.emit(car_id, after)
	return cells - was


## Pays cells at once (a triggered skill, a gadget). False, and nothing paid,
## during Unleash or without that much Charge.
func spend(amount: float) -> bool:
	if unleashed or amount < 0.0 or cells + 0.0001 < amount:
		return false
	cells = maxf(0.0, cells - amount)
	return true


## Sets the meter directly (tests, recovery, a new race). No events.
func set_cells(value: float) -> void:
	cells = clampf(value, 0.0, CELLS)


func whole_cells() -> int:
	return floori(cells + 0.0001)


func is_full() -> bool:
	return cells >= CELLS - 0.0001


## Drift fill and drift events. heading: direction of travel (radians about up).
func update_drift(delta: float, drifting: bool, slide_angle: float, speed: float, heading: float, grounded: bool) -> void:
	_listen()
	_clock += delta
	_track_heading(heading, delta)
	var slide := absf(slide_angle)
	if drifting and not _drifting:
		if _exit_timer >= 0.0:
			_end_exit(false)
		_pending = 0.0
		drift_banked = 0.0
		Events.bus().drift_started.emit(car_id)
	elif _drifting and not drifting:
		_pending = 0.0
		if drift_banked > 0.0:
			_exit_timer = 0.0
		else:
			Events.bus().drift_ended.emit(car_id, false)
	_drifting = drifting
	if _exit_timer >= 0.0:
		if slide < rule("clean_exit_angle"):
			add(rule("clean_exit_bonus"), "clean_exit")
			_end_exit(true)
		else:
			_exit_timer += delta
			if _exit_timer > rule("clean_exit_window"):
				_end_exit(false)
	if not drifting or unleashed or not grounded or speed <= rule("drift_min_speed") or slide < rule("drift_min_angle"):
		return
	var high := rule("drift_fill_high")
	var amount := (high if slide >= rule("drift_high_angle") else rule("drift_fill")) * delta
	if path_turn_rate >= rule("drift_min_turn"):
		# The path is turning: bank this step and what waited for the turn to show.
		var bank := _pending + amount
		_pending = 0.0
		drift_banked += bank
		add(bank, "drift")
	else:
		# Not turning yet (or a weave): hold it, at most one window's worth.
		_pending = minf(_pending + amount, high * DRIFT_HOLD_TIME)


## Boost: returns true while boost is burning. Never while drifting or Unleashed.
func update_boost(delta: float, want: bool, drifting: bool) -> bool:
	var can := want and not drifting and not unleashed and cells > 0.0
	if can and not boosting:
		boosting = true
		if is_full():
			_boost_full_at = _clock
		Events.bus().boost.emit(car_id, true)
	elif not can and boosting:
		boosting = false
		Events.bus().boost.emit(car_id, false)
	if boosting:
		cells = maxf(0.0, cells - delta / maxf(rule("seconds_per_cell"), 0.01))
	return boosting


## True when an Unleash press now would start one: a full meter, or a boost
## that began on a full meter a moment ago (Boost pressed a little before Drift).
func can_unleash() -> bool:
	if unleashed:
		return false
	return is_full() or (boosting and _clock - _boost_full_at <= UNLEASH_CHORD_WINDOW)


func start_unleash() -> bool:
	if not can_unleash():
		return false
	if boosting:
		boosting = false
		Events.bus().boost.emit(car_id, false)
	cells = CELLS
	unleashed = true
	unleash_left = rule("unleash_time")
	_unleash_takedowns = 0
	Events.bus().unleash.emit(car_id, true)
	return true


## Drains the meter over the Unleash and ends it; then pays the rules' refund.
func update_unleash(delta: float) -> void:
	if not unleashed:
		return
	unleash_left -= delta
	if unleash_left <= 0.0005:
		unleash_left = 0.0
		unleashed = false
		cells = 0.0
		Events.bus().unleash.emit(car_id, false)
		var refund := minf(rule("unleash_refund") + rule("unleash_refund_per_takedown") * _unleash_takedowns, rule("unleash_refund_max"))
		_unleash_takedowns = 0
		if refund > 0.0:
			add(refund, "unleash_refund")
	else:
		cells = CELLS * unleash_left / maxf(rule("unleash_time"), 0.01)


## The car was placed somewhere new: forget the drift and the path history.
func reset_motion() -> void:
	if _drifting:
		Events.bus().drift_ended.emit(car_id, false)
	elif _exit_timer >= 0.0:
		_end_exit(false)
	_drifting = false
	_pending = 0.0
	_exit_timer = -1.0
	_last_heading = NAN
	path_turn_rate = 0.0


## Ends an Unleash at once (a wreck, a reset). The meter is left empty.
func cancel_unleash() -> void:
	if unleashed:
		unleashed = false
		unleash_left = 0.0
		cells = 0.0
		Events.bus().unleash.emit(car_id, false)


func _end_exit(clean: bool) -> void:
	_exit_timer = -1.0
	Events.bus().drift_ended.emit(car_id, clean)


func _track_heading(heading: float, delta: float) -> void:
	if is_nan(_last_heading):
		_unwrapped = heading
		_road1 = heading
		_road2 = heading
	else:
		_unwrapped += angle_difference(_last_heading, heading)
	_last_heading = heading
	if delta <= 0.0:
		path_turn_rate = 0.0
		return
	var k := minf(delta / ROAD_HEADING_LAG, 1.0)
	_road1 += (_unwrapped - _road1) * k
	var before := _road2
	_road2 += (_road1 - _road2) * k
	path_turn_rate = absf(_road2 - before) / delta


## Takedowns credited to this car add a cell. Reconnects if the bus was remade.
func _listen() -> void:
	var bus := Events.bus()
	if bus == _bus:
		return
	_bus = bus
	bus.takedown.connect(_on_takedown)


func _on_takedown(attacker: String, victim: String, _cause: String) -> void:
	if attacker == car_id and victim != car_id:
		if unleashed:
			_unleash_takedowns += 1
		add(rule("takedown_bonus"), "takedown")


# --- Save and restore (respawns, replays, split screen, online) -------------

## Everything this meter remembers, as plain JSON-safe values.
func to_dict() -> Dictionary:
	return {
		"cells": cells, "boosting": boosting, "unleashed": unleashed, "unleash_left": unleash_left,
		"path_turn_rate": path_turn_rate, "drift_banked": drift_banked, "clock": _clock,
		"drifting": _drifting, "pending": _pending, "exit_timer": _exit_timer,
		"road1": _road1, "road2": _road2, "unwrapped": _unwrapped,
		"last_heading": null if is_nan(_last_heading) else _last_heading,
		"boost_full_at": _boost_full_at, "unleash_takedowns": _unleash_takedowns,
		"rules": rules.duplicate(true),
	}


## Puts back what to_dict() saved. Sends no events. The rules dictionary is
## updated in place so the car's `rules` stays the same object.
func from_dict(d: Dictionary) -> void:
	cells = float(d.get("cells", cells))
	boosting = bool(d.get("boosting", false))
	unleashed = bool(d.get("unleashed", false))
	unleash_left = float(d.get("unleash_left", 0.0))
	path_turn_rate = float(d.get("path_turn_rate", 0.0))
	drift_banked = float(d.get("drift_banked", 0.0))
	_clock = float(d.get("clock", 0.0))
	_drifting = bool(d.get("drifting", false))
	_pending = float(d.get("pending", 0.0))
	_exit_timer = float(d.get("exit_timer", -1.0))
	_road1 = float(d.get("road1", 0.0))
	_road2 = float(d.get("road2", 0.0))
	_unwrapped = float(d.get("unwrapped", 0.0))
	var lh: Variant = d.get("last_heading", null)
	_last_heading = NAN if lh == null else float(lh)
	_boost_full_at = float(d.get("boost_full_at", -100.0))
	_unleash_takedowns = int(d.get("unleash_takedowns", 0))
	var r: Variant = d.get("rules", null)
	if r is Dictionary:
		for k in r:
			rules[k] = r[k]
