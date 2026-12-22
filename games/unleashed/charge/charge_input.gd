extends RefCounted
## The Unleash and Skill input actions, defined in code (a game pack's input
## map is not applied in the launcher), with the settled bindings of
## scripts/input_setup.gd (DESIGN.md section 8), so whichever adds them first
## binds them the same way:
##   SKILL    the Skill button: key E and the gamepad's right shoulder (the
##            touch Skill button presses it too).
##   UNLEASH  no key or button of its own: Drift and Boost pressed together
##            Unleash (charge/device_input.gd); the action exists so the touch
##            Unleash button and code can press it.
## Gadget is Q and the left shoulder (input_setup.gd). Added while any car is
## in the tree, removed when the last one leaves, so the launcher's input map
## is left as it was found.

const UNLEASH := "unleashed_unleash"
const SKILL := "unleashed_skill"
## Keys and gamepad buttons that press Unleash (none) and Skill.
const UNLEASH_KEYS: Array[int] = []
const SKILL_KEYS: Array[int] = [KEY_E]
const UNLEASH_BUTTONS: Array[int] = []
const SKILL_BUTTONS: Array[int] = [JOY_BUTTON_RIGHT_SHOULDER]

static var _users := 0
static var _added: Array[String] = []


static func acquire() -> void:
	_users += 1
	_add(UNLEASH, UNLEASH_KEYS, UNLEASH_BUTTONS)
	_add(SKILL, SKILL_KEYS, SKILL_BUTTONS)


static func release() -> void:
	_users = maxi(_users - 1, 0)
	if _users > 0:
		return
	for action in _added:
		if InputMap.has_action(action):
			Input.action_release(action)
			InputMap.erase_action(action)
	_added.clear()


static func _add(action: String, keys: Array[int], buttons: Array[int]) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action, 0.5)
	for key in keys:
		var event := InputEventKey.new()
		event.physical_keycode = key
		InputMap.action_add_event(action, event)
	for button in buttons:
		var pad := InputEventJoypadButton.new()
		pad.button_index = button
		pad.device = -1
		InputMap.action_add_event(action, pad)
	_added.append(action)
