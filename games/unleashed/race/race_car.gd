extends RefCounted
## One car in a race (one slot): the small interface the race manager drives
## every car through, plus that car's race bookkeeping (laps, progress, place).
##
## Slots (DESIGN.md sections 5B and 9): id is a human slot "p1" to "p4" or a
## driver id ("vex"). "player" is another name for "p1" (code already written
## uses it). controller says who drives the car now: "human" (a local player on
## `device`), "ai" (a computer driver: ai/field.gd), "rail" (race/rail_car.gd),
## "remote" (a network player, later). A computer driver can take a human slot
## over mid race and hand it back (race_manager.take_over / hand_back).
##
## What a car node must offer to race (duck typed, no class names):
##   - be a Node3D (global_position is read every physics step)
##   - EITHER the race_* methods:
##       race_velocity() -> Vector3
##       race_freeze(on: bool)            hold still (grid, eliminated)
##       race_place(pose: Transform3D, speed: float)   put it there moving forward
##       race_ghost(on: bool)             cannot collide with cars while on
##       race_snapshot() -> Dictionary, race_restore(d)   (optional, save and restore)
##     (race/rail_car.gd does this)
##   - OR be a RigidBody3D with car.gd's place(pose) and its public controls
##     (input_enabled, throttle, brake, steer, handbrake, boosting,
##     unleash_pressed), or apply_input(dict) when the car has it.
##   Optional: ride_height() -> float, add_charge(cells), snapshot() -> Dictionary
##   and restore(dict) (S2's whole car state; used when present), a skill
##   runner child "Skills" (skill_runner(), untouchable(), immune_to(kind)).
##
## Holding a car still (grid, countdown): a physics car stays a live body and
## its own step keeps running; the race takes its controls each step (pedals
## and steering at zero) so nothing builds up and nothing is switched off.
## Pause stops the whole tree (race_manager.pause): the engine stops stepping
## physics, so velocities come back exactly and no force piles up.

const CAR_LAYER_BIT := 2
const GHOST_ALPHA := 0.55
const ZERO_INPUT := {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": false, "boost": false,
		"unleash": false, "skill": false, "gadget": false}

var id := ""
var display_name := ""
var node: Node3D
## True for a human slot (p1 to p4), whoever drives it right now.
var is_player := false
var slot := 0
var controller := "rail"
var device := ""
## Roster car id, its level and drive type, and whether it is the event's loaner.
var car_model := "blade"
var level := ""
var drive_type := "wheels"
var loaner := false
## Event rules applied at the grid: skills on, and the highest skill rank allowed (0 = no cap).
var skills_on := true
var skill_rank_cap := 0
## Mission tags on this car ("target", "hunter", "pod", "boss").
var tags: Array = []
## True while a computer driver stands in for a human (nameplate bot mark).
var bot_mark := false
var takedowns := 0

# --- Race bookkeeping (written by race_manager.gd) ---
## Last distance along the track, and the race distance (0 = start line, lap 1 begins).
var s := 0.0
var d := 0.0
## Race distance at the last moment the car was on the road.
var last_good_d := 0.0
## Marks passed in order since the start (the start line crossing is the first).
var passed := 0
var laps_done := 0
var lap_start := 0.0
var lap_times: Array[float] = []
var best_lap := -1.0
var finished := false
var finish_time := -1.0
var eliminated := false
var out_lap := 0
## Place in the race order (1 = leading).
var rank := 0
## Smoothed speed along the track (m/s, negative = going backwards).
var rate := 0.0
var wrong_way := false
var wrong_way_time := 0.0
var off_road_time := 0.0
## Seconds left before a wrecked car is put back, and where it wrecked.
var respawn_hold := 0.0
var wreck_d := 0.0
var ghost_left := 0.0
var wrecks := 0
var warned := false
var held := false

var _saved_layer := -1
var _saved_mask := -1
var _ghost := false
var _frozen := false

const BOOK_KEYS := ["s", "d", "last_good_d", "passed", "laps_done", "lap_start", "best_lap", "finished", "finish_time",
		"eliminated", "out_lap", "rank", "rate", "wrong_way", "wrong_way_time", "off_road_time", "respawn_hold", "wreck_d",
		"ghost_left", "wrecks", "warned", "held", "controller", "device", "bot_mark", "takedowns", "tags", "loaner",
		"skills_on", "skill_rank_cap"]


func _init(car_id: String, car_name: String, car_node: Node3D, player: bool = false) -> void:
	id = car_id
	display_name = car_name
	node = car_node
	is_player = player
	controller = "human" if player else ("rail" if car_node != null and car_node.has_method("race_freeze") else "ai")
	device = "any" if player else ""


## True when name is this car's id or one of its other names ("player" for p1).
func answers_to(name_: String) -> bool:
	return name_ == id or (name_ == "player" and id == "p1") or (name_ == "p1" and id == "player")


func position() -> Vector3:
	return node.global_position


func velocity() -> Vector3:
	if node.has_method("race_velocity"):
		return node.call("race_velocity")
	if node is RigidBody3D:
		return (node as RigidBody3D).linear_velocity
	return Vector3.ZERO


func ride_height() -> float:
	return float(node.call("ride_height")) + 0.05 if node.has_method("ride_height") else 0.0


func is_physics_car() -> bool:
	return node is RigidBody3D and "input_enabled" in node


## Holds the car on its spot (grid and countdown) without stopping its physics:
## each step the race calls hold_step(), which sets its controls to nothing.
func hold(on: bool) -> void:
	held = on
	if node.has_method("race_freeze"):
		node.call("race_freeze", on)
		return
	if is_physics_car():
		if on:
			hold_step()
		else:
			release_controls()


## The hold, once a step before the car's own step: no pedals, no steering.
func hold_step() -> void:
	if not is_physics_car():
		return
	node.set("input_enabled", false)
	write_input(ZERO_INPUT)


## Gives the car back to whoever drives it after a hold.
func release_controls() -> void:
	if not is_physics_car():
		return
	write_input(ZERO_INPUT)
	# A human on the shared controls ("any" or touch) lets the car read them itself;
	# other devices are written each step by the race's slot inputs; a computer
	# driver turns the car's own input off itself.
	node.set("input_enabled", controller == "human" and device in ["any", "touch", ""])


## One input structure per car per step (DESIGN.md 5B): the car's apply_input
## when it has one, else its public controls.
func write_input(input: Dictionary) -> void:
	if node.has_method("apply_input"):
		node.call("apply_input", input)
		return
	node.set("throttle", float(input.get("throttle", 0.0)))
	node.set("brake", float(input.get("brake", 0.0)))
	node.set("steer", float(input.get("steer", 0.0)))
	node.set("handbrake", bool(input.get("handbrake", false)))
	node.set("boosting", bool(input.get("boost", false)))
	if bool(input.get("unleash", false)):
		node.set("unleash_pressed", true)
	if bool(input.get("skill", false)) and "skill_pressed" in node:
		node.set("skill_pressed", true)


func is_frozen() -> bool:
	return _frozen


## Stops the car for good (Knockout elimination, results, a test sliding it by
## hand): the body is frozen where it is.
func freeze(on: bool, _keep_motion: bool = false) -> void:
	if on == _frozen:
		return
	_frozen = on
	if node.has_method("race_freeze"):
		node.call("race_freeze", on)
		return
	if node is RigidBody3D:
		var body := node as RigidBody3D
		if on and is_physics_car():
			hold_step()
		body.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
		body.freeze = on
		if not on:
			_set_body_velocity(body, Vector3.ZERO, Vector3.ZERO)


## Puts the car at pose moving forward (-Z of the pose) at speed m/s.
func place(pose: Transform3D, speed: float) -> void:
	if node.has_method("race_place"):
		node.call("race_place", pose, speed)
		return
	if node.has_method("place"):
		node.call("place", pose)
	else:
		node.global_transform = pose
	if node is RigidBody3D and speed > 0.0 and not _frozen:
		_set_body_velocity(node as RigidBody3D, -pose.basis.z.normalized() * speed, Vector3.ZERO)


func is_ghost() -> bool:
	return _ghost


func set_ghost(on: bool) -> void:
	if on == _ghost:
		return
	_ghost = on
	if node.has_method("race_ghost"):
		node.call("race_ghost", on)
		return
	if node is CollisionObject3D:
		var body := node as CollisionObject3D
		if on:
			_saved_layer = body.collision_layer
			_saved_mask = body.collision_mask
			body.collision_layer = body.collision_layer & ~CAR_LAYER_BIT
			body.collision_mask = body.collision_mask & ~CAR_LAYER_BIT
		elif _saved_layer >= 0:
			body.collision_layer = _saved_layer
			body.collision_mask = _saved_mask
	set_see_through(node, on)


func add_charge(cells: float) -> bool:
	if node.has_method("add_charge"):
		node.call("add_charge", cells)
		return true
	return false


## The car's skill runner (skills/skill_runner.gd, its child "Skills"), or null.
func skill_runner() -> Node:
	if node == null or not is_instance_valid(node):
		return null
	var r := node.get_node_or_null("Skills")
	return r if r != null and r.has_method("should_use_now") else null


## True while a skill makes this car untouchable (Phase Step's ghost, Updraft
## in the air): it can neither take down nor be taken down, nor be wrecked by a hit.
func untouchable() -> bool:
	var r := skill_runner()
	return r != null and bool(r.call("untouchable"))


## True while a skill makes this car ignore a gadget or skill of this kind.
func immune_to(kind: String) -> bool:
	var r := skill_runner()
	return r != null and bool(r.call("immune_to", kind))


func has_tag(tag: String) -> bool:
	return tags.has(tag)


func add_tag(tag: String) -> void:
	if not tags.has(tag):
		tags.append(tag)
	if node.has_method("set_tag"):
		node.call("set_tag", " ".join(tags).to_upper())


# --- Save and restore (plain dictionaries: numbers, strings, bools, arrays) ------

func snapshot() -> Dictionary:
	var out := {"id": id}
	for k: String in BOOK_KEYS:
		var v: Variant = get(k)
		out[k] = v.duplicate() if v is Array else v
	out["lap_times"] = Array(lap_times)
	out["ghost"] = _ghost
	out["frozen"] = _frozen
	out["node"] = _node_snapshot()
	return out


func restore(data: Dictionary) -> void:
	for k: String in BOOK_KEYS:
		if data.has(k):
			var v: Variant = data[k]
			if get(k) is int:
				v = int(v)
			set(k, v.duplicate() if v is Array else v)
	lap_times.clear()
	for t: Variant in data.get("lap_times", []):
		lap_times.append(float(t))
	set_ghost(bool(data.get("ghost", false)))
	if bool(data.get("frozen", false)) != _frozen:
		freeze(bool(data.get("frozen", false)))
	_node_restore(data.get("node", {}))
	if node.has_method("set_tag"):
		node.call("set_tag", " ".join(tags).to_upper())


func _node_snapshot() -> Dictionary:
	if node.has_method("race_snapshot"):
		return {"kind": "rail", "state": node.call("race_snapshot")}
	var out := {"kind": "body", "xf": xf_to_array(node.global_transform)}
	if node is RigidBody3D:
		var body := node as RigidBody3D
		out["v"] = vec_to_array(body.linear_velocity)
		out["w"] = vec_to_array(body.angular_velocity)
	if node.has_method("snapshot") and node.has_method("restore"):
		out["car"] = node.call("snapshot")
	elif "charge" in node:
		out["charge"] = float(node.get("charge"))
	return out


func _node_restore(n: Dictionary) -> void:
	if n.is_empty():
		return
	if str(n.get("kind", "")) == "rail" and node.has_method("race_restore"):
		node.call("race_restore", n.get("state", {}))
		return
	if n.has("car") and node.has_method("restore"):
		node.call("restore", n["car"])
		return
	var xf := array_to_xf(n.get("xf", []))
	if node.has_method("place"):
		node.call("place", xf)
	else:
		node.global_transform = xf
	if node is RigidBody3D:
		_set_body_velocity(node as RigidBody3D, array_to_vec(n.get("v", [])), array_to_vec(n.get("w", [])))
	if n.has("charge") and "charge" in node:
		node.set("charge", float(n["charge"]))


static func vec_to_array(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


static func array_to_vec(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2])) if a.size() >= 3 else Vector3.ZERO


static func xf_to_array(t: Transform3D) -> Array:
	return [t.basis.x.x, t.basis.x.y, t.basis.x.z, t.basis.y.x, t.basis.y.y, t.basis.y.z,
			t.basis.z.x, t.basis.z.y, t.basis.z.z, t.origin.x, t.origin.y, t.origin.z]


static func array_to_xf(a: Array) -> Transform3D:
	if a.size() < 12:
		return Transform3D.IDENTITY
	var f: Array = []
	for x: Variant in a:
		f.append(float(x))
	return Transform3D(Basis(Vector3(f[0], f[1], f[2]), Vector3(f[3], f[4], f[5]), Vector3(f[6], f[7], f[8])),
			Vector3(f[9], f[10], f[11]))


## Makes every mesh under root half transparent (ghosted) or solid again.
static func set_see_through(root: Node, on: bool) -> void:
	if root is GeometryInstance3D and not root is Label3D:
		(root as GeometryInstance3D).transparency = GHOST_ALPHA if on else 0.0
	for child in root.get_children():
		set_see_through(child, on)


static func _set_body_velocity(body: RigidBody3D, v: Vector3, w: Vector3) -> void:
	body.linear_velocity = v
	body.angular_velocity = w
	PhysicsServer3D.body_set_state(body.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, v)
	PhysicsServer3D.body_set_state(body.get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, w)
