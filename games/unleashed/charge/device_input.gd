extends Node
## One player's device reader: turns input actions into the car input
## structure (charge/car_input.gd) and hands it to its car with apply_input()
## once a physics tick, before the car's own step. The car never reads the
## global input itself.
##
## scripts/car.gd makes one of these as its child "DeviceInput" and it feeds
## the car while the car's input_enabled is true. Split screen gives each
## player's car its own action names (the local play slice registers them, one
## set per keyboard half or per gamepad device):
##   car.device_input().actions = {"throttle": "p2_throttle", "brake": "p2_brake", ...}
## Missing keys keep the defaults below; an action not in the InputMap reads as released.
##
## The shared actions (single player: the defaults) are read through
## scripts/input_setup.gd with the player's settings: read_trigger(THROTTLE),
## read_trigger(BRAKE) (dead zone, curve, travel) and read_steer(0) (the first
## pad's stick with its dead zone and sensitivity; keys, D-pad, touch and tilt
## as pressed). Other action names (a split screen player's) are read as they
## are, with the shared trigger curve. Every action is looked up by name each
## step, so a car that enters the tree before InputSetup.ensure_actions()
## drives as soon as the actions exist.

const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const ChargeInput := preload("res://games/unleashed/charge/charge_input.gd")
const CarInput := preload("res://games/unleashed/charge/car_input.gd")
const Store := preload("res://games/unleashed/scripts/settings_store.gd")

## The action for each input: throttle, brake, steer_left, steer_right, handbrake, boost, unleash, skill, gadget.
const DEFAULT_ACTIONS := {
	"throttle": InputSetup.THROTTLE, "brake": InputSetup.BRAKE,
	"steer_left": InputSetup.STEER_LEFT, "steer_right": InputSetup.STEER_RIGHT,
	"handbrake": InputSetup.HANDBRAKE, "boost": InputSetup.BOOST,
	"unleash": ChargeInput.UNLEASH, "skill": ChargeInput.SKILL, "gadget": "unleashed_gadget",
}

## The car fed (the parent when not set).
var car: Node = null
var actions: Dictionary = DEFAULT_ACTIONS.duplicate()
## Apply the shared trigger sensitivity curve to throttle and brake read from
## actions other than the shared ones (the shared ones use the player's settings).
var use_trigger_curve := true
## The last structure handed to the car.
var last := CarInput.make()

var _chord_held := false
var _unleash_held := false
var _skill_held := false
var _gadget_held := false


func _ready() -> void:
	# Runs before the car's own physics step (lower priority values go first).
	process_physics_priority = -10
	if car == null:
		car = get_parent()


func _physics_process(_delta: float) -> void:
	if car == null or not bool(car.get("input_enabled")):
		_chord_held = false
		_unleash_held = false
		_skill_held = false
		_gadget_held = false
		return
	last = read()
	car.call("apply_input", last)


## Reads the devices now: one input structure, presses as edges.
func read() -> Dictionary:
	var d := CarInput.make()
	if _shared("throttle"):
		d["throttle"] = InputSetup.read_trigger(InputSetup.THROTTLE)
	else:
		d["throttle"] = pow(_strength("throttle"), _curve())
	if _shared("brake"):
		d["brake"] = InputSetup.read_trigger(InputSetup.BRAKE)
	else:
		d["brake"] = pow(_strength("brake"), _curve())
	if _shared("steer_left") and _shared("steer_right"):
		d["steer"] = InputSetup.read_steer(0)
	else:
		d["steer"] = _strength("steer_left") - _strength("steer_right")
	d["handbrake"] = _pressed("handbrake")
	d["boost"] = _pressed("boost")
	# Unleash: Boost and Drift pressed together, or the Unleash action.
	var chord: bool = d["handbrake"] and d["boost"]
	var key := _pressed("unleash")
	d["unleash"] = (chord and not _chord_held) or (key and not _unleash_held)
	_chord_held = chord
	_unleash_held = key
	var skill := _pressed("skill")
	d["skill"] = skill and not _skill_held
	_skill_held = skill
	var gadget := _pressed("gadget")
	d["gadget"] = gadget and not _gadget_held
	_gadget_held = gadget
	return d


## True when this input reads the shared action (the single player's).
func _shared(key: String) -> bool:
	return _action(key) == str(DEFAULT_ACTIONS[key])


func _curve() -> float:
	return pow(2.0, 1.0 - 2.0 * Store.trigger_sensitivity()) if use_trigger_curve else 1.0


func _action(key: String) -> String:
	return str(actions.get(key, DEFAULT_ACTIONS.get(key, "")))


func _strength(key: String) -> float:
	var a := _action(key)
	return Input.get_action_strength(a) if InputMap.has_action(a) else 0.0


func _pressed(key: String) -> bool:
	var a := _action(key)
	return InputMap.has_action(a) and Input.is_action_pressed(a)
