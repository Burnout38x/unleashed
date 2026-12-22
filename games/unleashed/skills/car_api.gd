extends RefCounted
## The only door from skills to a car: the car control contract of DESIGN.md
## section 4 as scripts/car.gd offers it (spend_charge, add_charge, rules,
## contact_mass_mult, wreck_threshold, ghost_for / ghosted, skill_pressed,
## skills_locked, skill_state) and nothing private. Other cars (opponents,
## dummies, decoys) are read through the same "other car" interface
## charge/traffic.gd uses.
##
##   const CarApi := preload("res://games/unleashed/skills/car_api.gd")
##   CarApi.spend(car, 1.0)                      -> bool, nothing paid without the cells or in Unleash
##   CarApi.set_rule(car, "boost_top_mult", 1.24) / CarApi.reset_rule(car, "boost_top_mult")
##   CarApi.real_calls(car)                      -> which contract calls the car has

const Traffic := preload("res://games/unleashed/charge/traffic.gd")

const EPS := 0.0001


## Which parts of the contract the car has. A false entry means that part of a
## skill does nothing on this car (the runner warns once).
static func real_calls(car: Object) -> Dictionary:
	return {
		"spend_charge": car.has_method("spend_charge"),
		"add_charge": car.has_method("add_charge"),
		"rules": "rules" in car and car.get("rules") is Dictionary,
		"skill_pressed": "skill_pressed" in car,
		"skills_locked": car.has_method("skills_locked"),
		"contact_mass_mult": "contact_mass_mult" in car,
		"wreck_threshold": "wreck_threshold" in car,
		"ghost_for": car.has_method("ghost_for"),
		"skill_state": "skill_state" in car,
	}


static func missing_calls(car: Object) -> Array:
	var out: Array = []
	var r := real_calls(car)
	for k: String in r:
		if not r[k]:
			out.append(k)
	return out


# --- Charge ---------------------------------------------------------------

static func charge(car: Object) -> float:
	var v: Variant = car.get("charge")
	return float(v) if v != null else 0.0


static func unleashed(car: Object) -> bool:
	return flag(car, "unleashed")


## True while triggered skills are locked (Unleash).
static func locked(car: Object) -> bool:
	if car.has_method("skills_locked"):
		return bool(car.call("skills_locked"))
	return unleashed(car)


static func boosting(car: Object) -> bool:
	if car.has_method("is_boosting"):
		return bool(car.call("is_boosting"))
	return flag(car, "boosting")


## Pays cells: false, and nothing paid, without enough Charge or during Unleash.
static func spend(car: Object, cells: float) -> bool:
	if not car.has_method("spend_charge"):
		return false
	return bool(car.call("spend_charge", cells))


static func add(car: Object, cells: float, source: String) -> float:
	if cells <= 0.0 or not car.has_method("add_charge"):
		return 0.0
	var added: Variant = car.call("add_charge", cells, source)
	return float(added) if added != null else cells


## Takes back up to `cells` (a voided bonus); never below zero. spend_charge
## when the cells are there, else the charge field (which tests and gadgets may set).
static func take(car: Object, cells: float) -> void:
	if cells <= 0.0 or unleashed(car):
		return
	if charge(car) + EPS >= cells and spend(car, cells):
		return
	car.set("charge", maxf(0.0, charge(car) - cells))


# --- Rules ----------------------------------------------------------------

static func has_rule(car: Object, key: String) -> bool:
	var r: Variant = car.get("rules") if "rules" in car else null
	return r is Dictionary and (r as Dictionary).has(key)


static func rule(car: Object, key: String, fallback: float = 0.0) -> float:
	if not has_rule(car, key):
		return fallback
	return float((car.get("rules") as Dictionary)[key])


## Sets one of the car's Charge rules (read by the car every step). The value
## the car had first is kept so reset_rule gives exactly that back.
static func set_rule(car: Object, key: String, value: float) -> bool:
	if not has_rule(car, key):
		return false
	var rules: Dictionary = car.get("rules")
	var stash := "skills_rule_" + key
	if not car.has_meta(stash):
		car.set_meta(stash, rules[key])
	rules[key] = value
	return true


static func reset_rule(car: Object, key: String) -> void:
	var stash := "skills_rule_" + key
	if not car.has_meta(stash) or not has_rule(car, key):
		return
	(car.get("rules") as Dictionary)[key] = car.get_meta(stash)
	car.remove_meta(stash)


# --- Contact --------------------------------------------------------------

static func set_contact(car: Object, mass_mult: float, wreck: float) -> void:
	if "contact_mass_mult" in car:
		car.set("contact_mass_mult", mass_mult)
	if "wreck_threshold" in car:
		car.set("wreck_threshold", wreck)


static func contact_mass_mult(car: Object) -> float:
	var v: Variant = car.get("contact_mass_mult")
	return float(v) if v != null else 1.0


static func wreck_threshold(car: Object) -> float:
	var v: Variant = car.get("wreck_threshold")
	return float(v) if v != null else 18.0


# --- Ghost ----------------------------------------------------------------

## No contact with cars (walls stay solid) for `seconds` from now.
static func ghost(car: Object, seconds: float) -> void:
	if car.has_method("ghost_for"):
		car.call("ghost_for", seconds)


## True while a car cannot collide with cars (respawn ghost, Phase Step, Updraft).
static func is_ghosted(node: Object) -> bool:
	return node != null and flag(node, "ghosted")


# --- Input ----------------------------------------------------------------

## Reads and clears the car's skill_pressed (the car sets it from the Skill
## action through its DeviceInput, or a computer driver through apply_input).
static func take_skill_pressed(car: Object) -> bool:
	if not ("skill_pressed" in car):
		return false
	if bool(car.get("skill_pressed")):
		car.set("skill_pressed", false)
		return true
	return false


# --- Other cars -----------------------------------------------------------

## A boolean field of any car-like node; false when it has none.
static func flag(node: Object, key: String) -> bool:
	var v: Variant = node.get(key)
	return v != null and bool(v)


static func car_id(node: Object) -> String:
	var v: Variant = node.get("car_id")
	return String((node as Node).name) if v == null or str(v).is_empty() else str(v)


static func velocity(node: Object) -> Vector3:
	var v: Variant = node.get("linear_velocity")
	if v is Vector3:
		return v
	v = node.get("velocity")
	return v if v is Vector3 else Vector3.ZERO


static func _num(node: Object, key: String, fallback: float) -> float:
	var v: Variant = node.get(key)
	return float(v) if (v is float or v is int) else fallback


static func half_width(node: Object) -> float:
	return _num(node, "half_width", Traffic.DEFAULT_HALF_WIDTH)


static func half_length(node: Object) -> float:
	return _num(node, "half_length", Traffic.DEFAULT_HALF_LENGTH)


## Every other car in the scene (the Charge "other car" group).
static func others(car: Node) -> Array:
	var out: Array = []
	if car == null or not car.is_inside_tree():
		return out
	for n in car.get_tree().get_nodes_in_group(Traffic.OTHER_CARS):
		if n != car and n is Node3D and (n as Node3D).is_inside_tree():
			out.append(n)
	return out


## Flat forward and right of a node (forward is -Z).
static func flat_axes(node: Node3D) -> Array:
	var fwd := -node.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	return [fwd, Vector3(-fwd.z, 0.0, fwd.x)]


## True when two car boxes touch (the Charge rule: within 0.15 m beyond their boxes).
static func touching(a: Node3D, b: Node3D) -> bool:
	if a is RigidBody3D and (a as RigidBody3D).contact_monitor and b in (a as RigidBody3D).get_colliding_bodies():
		return true
	var axes := flat_axes(a)
	var off := b.global_position - a.global_position
	off.y = 0.0
	var along := absf(off.dot(axes[0]))
	var side := absf(off.dot(axes[1]))
	return side - half_width(a) - half_width(b) < Traffic.CONTACT_MARGIN \
			and along < half_length(a) + half_length(b) + Traffic.CONTACT_MARGIN \
			and absf(b.global_position.y - a.global_position.y) < 2.0
