extends RefCounted
## What one car notices about the other cars: near misses, slipstream and, while
## Unleashed, contact that takes a car down.
##
## The "other car" interface (anything in the OTHER_CARS group counts):
##   global_position (Node3D), a velocity as `linear_velocity` or `velocity`
##   (Vector3, m/s), and an id as `car_id` (String; the node name if missing).
## Optional: `half_width`, `half_length` (m; a Blade's size if missing) and
## `ghosted` (true while it cannot collide, e.g. after a respawn).
## The player's car and every opponent built on scripts/car.gd join the group.
## Only cars in the same World3D count (a benchmark or a split screen test
## world never sees cars of another world).
## The numbers below are defaults: each step reads the car's Charge rules
## (charge.gd DEFAULT_RULES: near_miss_*, slipstream_*, boost_draft_fill_mult).

const Events := preload("res://games/unleashed/core/events.gd")

const OTHER_CARS := "unleashed_cars"
## Size assumed for a car that does not say (m): a Blade's body box.
const DEFAULT_HALF_WIDTH := 0.95
const DEFAULT_HALF_LENGTH := 2.1
## Near miss: passing a car with at most this side gap (m) above this speed
## (m/s, 120 km/h) pays this many cells; once per car per cooldown (s), and
## not if the two touched within the last NEAR_MISS_CONTACT_GRACE seconds.
const NEAR_MISS_GAP := 1.0
const NEAR_MISS_MIN_SPEED := 120.0 / 3.6
const NEAR_MISS_BONUS := 0.25
const NEAR_MISS_COOLDOWN := 2.0
const NEAR_MISS_CONTACT_GRACE := 1.0
## Slipstream: up to this far behind a car (m, centre to centre) and this far
## to its side (m), for this long (s), at least this fast (m/s, est.).
const SLIPSTREAM_LENGTH := 18.0
const SLIPSTREAM_HALF_WIDTH := 3.0
const SLIPSTREAM_DELAY := 0.8
const SLIPSTREAM_MIN_SPEED := 20.0
## Slipstream stays on through a gap this short (s) so a wobble does not cut it.
const SLIPSTREAM_GRACE := 0.2
## While in slipstream: cells a second, and the top speed multiplier (est.).
const SLIPSTREAM_FILL := 0.4
const SLIPSTREAM_TOP_SPEED := 1.04
## Bodies closer than this (m) beyond their boxes count as touching, for cars
## without a physical body (rail mode) as well as those with one.
const CONTACT_MARGIN := 0.15

var slipstreaming := false
## Seconds spent in the slipstream zone without a break.
var slip_time := 0.0
## The id of the car being drafted ("" when none).
var slip_target := ""
## The node being drafted (null when none).
var _slip_node: Node3D = null

var _clock := 0.0
var _slip_gap := 0.0
## id -> {"along": float, "near_miss_at": float, "contact_at": float}
var _seen := {}
var _victims := {}


## One step. me: the car; charge: its charge.gd; touching: bodies its own
## physics touched this step.
func update(delta: float, me: Node3D, charge: RefCounted, touching: Array) -> void:
	_clock += delta
	var my_id: String = charge.car_id
	var xf := me.global_transform
	var my_pos := xf.origin
	var fwd := -xf.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	var my_vel := _velocity(me)
	var my_speed := Vector2(my_vel.x, my_vel.z).length()
	var my_hw := _num(me, "half_width", DEFAULT_HALF_WIDTH)
	var my_hl := _num(me, "half_length", DEFAULT_HALF_LENGTH)
	if not charge.unleashed:
		_victims.clear()
	var in_zone := false
	var zone_id := ""
	var zone_node: Node3D = null
	if not me.is_inside_tree():
		return
	var world := me.get_world_3d()
	var nm_gap: float = charge.rule("near_miss_gap")
	var nm_speed: float = charge.rule("near_miss_min_speed")
	var slip_len: float = charge.rule("slipstream_length")
	var slip_hw: float = charge.rule("slipstream_half_width")
	for node in me.get_tree().get_nodes_in_group(OTHER_CARS):
		if node == me or not (node is Node3D) or not (node as Node3D).is_inside_tree():
			continue
		var other := node as Node3D
		if other.get_world_3d() != world:
			continue
		if bool(_prop(other, "ghosted", false)) or bool(_prop(me, "ghosted", false)):
			continue
		var id := _id(other)
		var rec: Dictionary = _seen.get(id, {"along": NAN, "near_miss_at": -100.0, "contact_at": -100.0})
		var offset := other.global_position - my_pos
		offset.y = 0.0
		var along := offset.dot(fwd)
		var side := absf(offset.dot(right))
		var o_hw := _num(other, "half_width", DEFAULT_HALF_WIDTH)
		var o_hl := _num(other, "half_length", DEFAULT_HALF_LENGTH)
		var gap := side - my_hw - o_hw
		var touched := touching.has(other) or (gap < CONTACT_MARGIN and absf(along) < my_hl + o_hl + CONTACT_MARGIN \
				and absf(other.global_position.y - my_pos.y) < 2.0)
		if touched:
			rec["contact_at"] = _clock
			if charge.unleashed and not _victims.has(id) and not _untouchable(me) and not _untouchable(other):
				_victims[id] = true
				Events.bus().takedown.emit(my_id, id, "unleash")
		# Near miss: the other car goes from ahead of the nose to behind it, close at the side.
		var prev: float = rec["along"]
		if not is_nan(prev) and prev > 0.0 and along <= 0.0 and prev - along < 20.0:
			if my_speed > nm_speed and gap >= 0.0 and gap <= nm_gap \
					and _clock - float(rec["near_miss_at"]) >= NEAR_MISS_COOLDOWN \
					and _clock - float(rec["contact_at"]) > NEAR_MISS_CONTACT_GRACE:
				rec["near_miss_at"] = _clock
				charge.add(charge.rule("near_miss_bonus"), "near_miss")
				Events.bus().near_miss.emit(my_id, id)
		rec["along"] = along
		_seen[id] = rec
		# Slipstream: behind the other car along its direction of travel.
		var o_vel := _velocity(other)
		var o_dir := Vector3(o_vel.x, 0.0, o_vel.z)
		if o_dir.length() < 1.0:
			o_dir = -other.global_transform.basis.z
			o_dir.y = 0.0
		if o_dir.length() < 0.01:
			continue
		o_dir = o_dir.normalized()
		# offset points from this car to the other: positive along its travel means we are behind it.
		var behind := offset.dot(o_dir)
		var beside := (offset - o_dir * behind).length()
		var with_it := my_vel.dot(o_dir)
		if behind > 0.0 and behind <= slip_len and beside <= slip_hw and with_it >= SLIPSTREAM_MIN_SPEED:
			in_zone = true
			zone_id = id
			zone_node = other
	_update_slipstream(delta, in_zone, zone_id, zone_node, charge)


## True while the car's "Skills" runner says a skill makes it untouchable
## (Phase Step's ghost, Updraft): no takedown is counted against or by it.
static func _untouchable(car: Node) -> bool:
	var runner := car.get_node_or_null("Skills")
	return runner != null and runner.has_method("untouchable") and bool(runner.call("untouchable"))


## Leaves slipstream and forgets what was seen (after a reset or respawn).
func reset(charge: RefCounted) -> void:
	_seen.clear()
	slip_time = 0.0
	_slip_gap = 0.0
	if slipstreaming:
		slipstreaming = false
		slip_target = ""
		Events.bus().slipstream.emit(charge.car_id, false)
	_slip_node = null


## Top speed multiplier this step (the rules' slipstream_top_mult in a draft).
func top_speed_scale(charge: RefCounted = null) -> float:
	if not slipstreaming:
		return 1.0
	return charge.rule("slipstream_top_mult") if charge != null else SLIPSTREAM_TOP_SPEED


func _update_slipstream(delta: float, in_zone: bool, zone_id: String, zone_node: Node3D, charge: RefCounted) -> void:
	if in_zone:
		slip_time += delta
		_slip_gap = 0.0
		_slip_node = zone_node
		if not slipstreaming and slip_time >= charge.rule("slipstream_delay") - 0.0001:
			slipstreaming = true
			slip_target = zone_id
			Events.bus().slipstream.emit(charge.car_id, true)
	else:
		_slip_gap += delta
		if _slip_gap > SLIPSTREAM_GRACE or not slipstreaming:
			slip_time = 0.0
			if slipstreaming:
				slipstreaming = false
				slip_target = ""
				_slip_node = null
				Events.bus().slipstream.emit(charge.car_id, false)
	if slipstreaming:
		charge.add(charge.rule("slipstream_fill") * delta * _draft_mult(), "slipstream")


## Drafting a car that is boosting: its rules may make the draft richer (Overdrive).
func _draft_mult() -> float:
	if _slip_node == null or not is_instance_valid(_slip_node):
		return 1.0
	if not (_slip_node.has_method("is_boosting") and bool(_slip_node.call("is_boosting"))):
		return 1.0
	var r: Variant = _slip_node.get("rules")
	if r is Dictionary:
		return float((r as Dictionary).get("boost_draft_fill_mult", 1.0))
	return 1.0


## What this car remembers about the others, as plain JSON-safe values.
func to_dict() -> Dictionary:
	var seen := {}
	for id in _seen:
		var rec: Dictionary = _seen[id]
		var along: float = rec["along"]
		seen[id] = {"along": null if is_nan(along) else along, "near_miss_at": rec["near_miss_at"], "contact_at": rec["contact_at"]}
	return {"slipstreaming": slipstreaming, "slip_time": slip_time, "slip_target": slip_target,
			"slip_gap": _slip_gap, "clock": _clock, "seen": seen, "victims": _victims.keys()}


## Puts back what to_dict() saved (no events). The drafted node is found again by id.
func from_dict(d: Dictionary, me: Node = null) -> void:
	slipstreaming = bool(d.get("slipstreaming", false))
	slip_time = float(d.get("slip_time", 0.0))
	slip_target = str(d.get("slip_target", ""))
	_slip_gap = float(d.get("slip_gap", 0.0))
	_clock = float(d.get("clock", 0.0))
	_seen.clear()
	var seen: Dictionary = d.get("seen", {})
	for id in seen:
		var rec: Dictionary = seen[id]
		var along: Variant = rec.get("along", null)
		_seen[str(id)] = {"along": NAN if along == null else float(along),
				"near_miss_at": float(rec.get("near_miss_at", -100.0)), "contact_at": float(rec.get("contact_at", -100.0))}
	_victims.clear()
	for id in d.get("victims", []):
		_victims[str(id)] = true
	_slip_node = null
	if me != null and me.is_inside_tree() and not slip_target.is_empty():
		for n in me.get_tree().get_nodes_in_group(OTHER_CARS):
			if n != me and n is Node3D and _id(n) == slip_target:
				_slip_node = n


static func _prop(node: Object, key: String, fallback: Variant) -> Variant:
	var v: Variant = node.get(key)
	return fallback if v == null else v


static func _num(node: Object, key: String, fallback: float) -> float:
	var v: Variant = node.get(key)
	return float(v) if (v is float or v is int) else fallback


static func _id(node: Node) -> String:
	var v: Variant = node.get("car_id")
	return String(node.name) if v == null or str(v).is_empty() else str(v)


static func _velocity(node: Object) -> Vector3:
	var v: Variant = node.get("linear_velocity")
	if v is Vector3:
		return v
	v = node.get("velocity")
	return v if v is Vector3 else Vector3.ZERO
