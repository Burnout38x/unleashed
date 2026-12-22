extends RefCounted
## The one input structure a car is driven by (DESIGN.md section 5B): the same
## small dictionary every physics tick from a keyboard, a gamepad, touch, a
## computer driver, a replay or, later, the network. scripts/car.gd takes it
## with apply_input(input) and gives back what it follows with current_input().
##
##   const CarInput := preload("res://games/unleashed/charge/car_input.gd")
##   var input := CarInput.make(1.0, 0.0, 0.3)       # throttle, brake, steer
##   input["boost"] = true
##   car.apply_input(input)
##
## Keys (all optional; a missing key reads as released):
##   throttle  0 to 1          brake  0 to 1          steer  -1 (right) to +1 (left)
##   handbrake bool (the Drift button, held)          boost  bool (held)
##   unleash   bool, a press this tick (the car keeps it until it acts on it)
##   skill     bool, a press this tick (kept until the skill runner takes it)
##   gadget    bool, a press this tick (kept until the gadget slot takes it)
## to_array()/from_array() pack it as 8 numbers for recording and the network.

const KEYS: PackedStringArray = ["throttle", "brake", "steer", "handbrake", "boost", "unleash", "skill", "gadget"]
const AXES: PackedStringArray = ["throttle", "brake", "steer"]


static func make(throttle: float = 0.0, brake: float = 0.0, steer: float = 0.0, handbrake: bool = false,
		boost: bool = false, unleash: bool = false, skill: bool = false, gadget: bool = false) -> Dictionary:
	return {"throttle": throttle, "brake": brake, "steer": steer, "handbrake": handbrake,
			"boost": boost, "unleash": unleash, "skill": skill, "gadget": gadget}


## A complete, clamped copy of any input dictionary (unknown keys dropped).
static func clean(input: Dictionary) -> Dictionary:
	return make(clampf(float(input.get("throttle", 0.0)), 0.0, 1.0), clampf(float(input.get("brake", 0.0)), 0.0, 1.0),
			clampf(float(input.get("steer", 0.0)), -1.0, 1.0), bool(input.get("handbrake", false)),
			bool(input.get("boost", false)), bool(input.get("unleash", false)), bool(input.get("skill", false)),
			bool(input.get("gadget", false)))


static func to_array(input: Dictionary) -> PackedFloat32Array:
	var c := clean(input)
	var out := PackedFloat32Array()
	for k in KEYS:
		out.append(float(c[k]))
	return out


static func from_array(a: PackedFloat32Array) -> Dictionary:
	var d := {}
	for i in mini(a.size(), KEYS.size()):
		var k := KEYS[i]
		d[k] = a[i] if AXES.has(k) else a[i] > 0.5
	return clean(d)
