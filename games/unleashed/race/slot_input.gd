extends Node
## Local players' devices (DESIGN.md 5B, local play): turns each human slot's
## device into one input structure per physics step and writes it to that
## slot's car (RaceCar.write_input: the car's apply_input(dict) when it has
## one, else its public controls). Runs before the cars and the race manager
## (physics priority -90). Defined in code; no InputMap actions are added.
##
## Devices (the same table as scripts/input_setup.gd; DESIGN.md section 8:
## Skill on the gamepad's right shoulder and keyboard E):
##   "any" / "touch"  the car reads the game's own actions itself (one human)
##   "keys_left"      W throttle, S brake, A D steer, Space drift, Left Shift boost,
##                    E skill, Q gadget
##   "keys_right"     arrows, Right Ctrl drift, Right Shift boost, Slash skill,
##                    Period gadget
##   "pad:<n>"        gamepad n: right trigger throttle, left trigger brake (both
##                    through InputSetup.read_trigger, so the player's dead zone,
##                    curve and travel apply), left stick and D-pad steer
##                    (InputSetup.read_steer: the player's sensitivity), A drift,
##                    X boost, right shoulder skill, left shoulder gadget,
##                    Y reset to the last checkpoint (this slot's car)
##   "remote"         nothing local: a network player's inputs arrive later (net/)
## Camera (split screen, camera_input()): look back held and change view once
## per press, from the slot's own device: keys_left C and V, keys_right
## Right Alt and Comma, a pad's right and left stick presses (the chase
## camera reads its global actions only with one human).
## Unleash on every device: Drift and Boost pressed together, once per press.
## A slot a computer driver has taken over is skipped (RaceCar.controller "ai").

const RaceCar := preload("res://games/unleashed/race/race_car.gd")
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")

var manager: Node
## key "<physical keycode>:<location>" -> pressed
var _keys := {}
var _chord := {}
var _reset_held := {}
var _presses := {}


func _init() -> void:
	name = "SlotInputs"
	process_physics_priority = -90


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k := event as InputEventKey
		_keys["%d:%d" % [k.physical_keycode, k.location]] = k.pressed
		_keys["%d:any" % k.physical_keycode] = k.pressed


func key(code: int, location: int = -1) -> bool:
	if location < 0:
		return bool(_keys.get("%d:any" % code, false))
	return bool(_keys.get("%d:%d" % [code, location], false))


func _physics_process(_delta: float) -> void:
	if manager == null:
		return
	for c: RaceCar in manager.get("humans"):
		if c.controller != "human" or c.held or c.eliminated or c.device in ["any", "touch", ""]:
			continue
		c.write_input(read(c.device, c.id))
		if c.device.begins_with("pad:"):
			var reset := Input.is_joy_button_pressed(int(c.device.substr(4)), JOY_BUTTON_Y)
			if reset and not bool(_reset_held.get(c.id, false)) and manager.has_method("request_reset"):
				manager.call("request_reset", c.id)
			_reset_held[c.id] = reset


## The input structure for a device this step.
func read(device: String, slot_id: String = "") -> Dictionary:
	var out: Dictionary = RaceCar.ZERO_INPUT.duplicate()
	if device == "keys_left":
		out["throttle"] = 1.0 if key(KEY_W) else 0.0
		out["brake"] = 1.0 if key(KEY_S) else 0.0
		out["steer"] = (1.0 if key(KEY_A) else 0.0) - (1.0 if key(KEY_D) else 0.0)
		out["handbrake"] = key(KEY_SPACE)
		out["boost"] = key(KEY_SHIFT, KEY_LOCATION_LEFT)
		out["skill"] = key(KEY_E)
		out["gadget"] = key(KEY_Q)
	elif device == "keys_right":
		out["throttle"] = 1.0 if key(KEY_UP) else 0.0
		out["brake"] = 1.0 if key(KEY_DOWN) else 0.0
		out["steer"] = (1.0 if key(KEY_LEFT) else 0.0) - (1.0 if key(KEY_RIGHT) else 0.0)
		out["handbrake"] = key(KEY_CTRL, KEY_LOCATION_RIGHT)
		out["boost"] = key(KEY_SHIFT, KEY_LOCATION_RIGHT)
		out["skill"] = key(KEY_SLASH)
		out["gadget"] = key(KEY_PERIOD)
	elif device.begins_with("pad:"):
		var pad := int(device.substr(4))
		out["throttle"] = InputSetup.read_trigger(InputSetup.THROTTLE, pad)
		out["brake"] = InputSetup.read_trigger(InputSetup.BRAKE, pad)
		out["steer"] = InputSetup.read_steer(pad, false)
		out["handbrake"] = Input.is_joy_button_pressed(pad, JOY_BUTTON_A)
		out["boost"] = Input.is_joy_button_pressed(pad, JOY_BUTTON_X)
		out["skill"] = Input.is_joy_button_pressed(pad, JOY_BUTTON_RIGHT_SHOULDER)
		out["gadget"] = Input.is_joy_button_pressed(pad, JOY_BUTTON_LEFT_SHOULDER)
	# Unleash by Boost and Drift pressed together, once per press; Skill and
	# Gadget are presses too (the car latches them until used).
	var chord: bool = out["boost"] and out["handbrake"]
	if chord and not bool(_chord.get(slot_id, false)):
		out["unleash"] = true
	_chord[slot_id] = chord
	for k: String in ["skill", "gadget"]:
		var held: bool = out[k]
		var key_ := "%s:%s" % [slot_id, k]
		out[k] = held and not bool(_presses.get(key_, false))
		_presses[key_] = held
	return out


## {look_back: held, cycle: pressed this call} for a slot's device (split screen views).
func camera_input(device: String, slot_id: String) -> Dictionary:
	var back := false
	var view := false
	if device == "keys_left":
		back = key(KEY_C)
		view = key(KEY_V)
	elif device == "keys_right":
		back = key(KEY_ALT, KEY_LOCATION_RIGHT)
		view = key(KEY_COMMA)
	elif device.begins_with("pad:"):
		var pad := int(device.substr(4))
		back = Input.is_joy_button_pressed(pad, JOY_BUTTON_RIGHT_STICK)
		view = Input.is_joy_button_pressed(pad, JOY_BUTTON_LEFT_STICK)
	var k := "%s:camera" % slot_id
	var cycle := view and not bool(_presses.get(k, false))
	_presses[k] = view
	return {"look_back": back, "cycle": cycle}
