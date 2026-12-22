extends RefCounted
## The only door from gadgets to a car. It uses the car control contract of
## DESIGN.md section 4 (velocity, mass, charge, rules, steer, brake, boosting,
## drifting, slide_angle, drive_type, ghosted, unleashed) and the "other car"
## interface of charge/traffic.gd, so scripts/car.gd cars, computer drivers,
## dummy cars and rail stand ins all take gadgets the same way. Anything a
## car lacks is skipped, never faked.
##
## Grip has no contract field yet, so a grip change is made on the car's own
## exported numbers (tyre_grip on wheels, hover_grip_scale on hover pads) and
## given back exactly: the first value is kept on the car as meta.
## Top speed goes through the car's rules (top_speed_mult) the same way the
## skills do, through skills/car_api.gd.

const CarApi := preload("res://games/unleashed/skills/car_api.gd")

const TOP_RULE := "top_speed_mult"
const GRIP_META := "gadgets_base_grip"


static func id_of(node: Object) -> String:
	return CarApi.car_id(node)


static func is_rigid(node: Object) -> bool:
	return node is RigidBody3D


static func drive_type(node: Object) -> String:
	var v: Variant = node.get("drive_type")
	return str(v) if v != null else "wheels"


static func velocity(node: Object) -> Vector3:
	return CarApi.velocity(node)


static func set_velocity(node: Object, v: Vector3) -> void:
	if node is RigidBody3D:
		(node as RigidBody3D).linear_velocity = v
	elif "velocity" in node:
		node.set("velocity", v)


static func mass(node: Object) -> float:
	return (node as RigidBody3D).mass if node is RigidBody3D else 1000.0


## Changes the car's velocity by dv (m/s), at once.
static func add_velocity(node: Object, dv: Vector3) -> void:
	set_velocity(node, velocity(node) + dv)


## Spins the car about its up axis (rad/s, + = left). A rigid car gets the spin
## as angular velocity and the physics does the rest; a car with no body just
## turns by a quarter second of it.
static func spin(node: Object, rate: float) -> void:
	if node is RigidBody3D:
		var b := node as RigidBody3D
		b.angular_velocity = Vector3(b.angular_velocity.x, rate, b.angular_velocity.z)
	elif node is Node3D:
		(node as Node3D).rotate_y(rate * 0.25)


## Height of the car's origin above the road when it rests (m).
static func ride_height(node: Object) -> float:
	return float(node.call("ride_height")) if node.has_method("ride_height") else 0.6


static func num(node: Object, key: String, fallback: float = 0.0) -> float:
	var v: Variant = node.get(key)
	return float(v) if (v is float or v is int) else fallback


static func flag(node: Object, key: String) -> bool:
	return CarApi.flag(node, key)


static func steer(node: Object) -> float:
	return num(node, "steer")


static func brake(node: Object) -> float:
	return num(node, "brake")


static func boosting(node: Object) -> bool:
	return CarApi.boosting(node)


static func drifting(node: Object) -> bool:
	return CarApi.flag(node, "drifting")


## A drift past this many degrees of slide, either way.
static func slide_degrees(node: Object) -> float:
	return absf(num(node, "slide_angle"))


static func shove_scale(node: Object) -> float:
	return num(node, "shove_scale", 1.15) if drive_type(node) == "hover" else 1.0


# --- Grip ----------------------------------------------------------------------

## The export that carries grip on this car, or "" when it has none.
static func grip_key(node: Object) -> String:
	var key := "hover_grip_scale" if drive_type(node) == "hover" else "tyre_grip"
	return key if key in node else ""


## Sets the car's grip to this share of what it normally is (1 = back to normal).
static func set_grip(node: Object, share: float) -> bool:
	var key := grip_key(node)
	if key.is_empty():
		return false
	if not node.has_meta(GRIP_META):
		if share >= 0.9999:
			return true
		node.set_meta(GRIP_META, {"key": key, "value": float(node.get(key))})
	var kept: Dictionary = node.get_meta(GRIP_META)
	node.set(str(kept["key"]), float(kept["value"]) * share)
	if share >= 0.9999:
		node.remove_meta(GRIP_META)
	return true


static func grip_share(node: Object) -> float:
	var key := grip_key(node)
	if key.is_empty() or not node.has_meta(GRIP_META):
		return 1.0
	var kept: Dictionary = node.get_meta(GRIP_META)
	return float(node.get(key)) / maxf(float(kept["value"]), 0.0001)


# --- Top speed -------------------------------------------------------------------

## Sets the car's top speed to this share of normal (1 = back to normal), as a
## rule the skills may also read. Nothing happens on a car with no rules.
static func set_top(node: Object, share: float) -> bool:
	if not CarApi.has_rule(node, TOP_RULE):
		return false
	if share >= 0.9999:
		CarApi.reset_rule(node, TOP_RULE)
	else:
		CarApi.set_rule(node, TOP_RULE, share)
	return true


static func top_share(node: Object) -> float:
	return CarApi.rule(node, TOP_RULE, 1.0)
