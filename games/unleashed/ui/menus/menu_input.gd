extends RefCounted
## The menus' input actions, defined in code (the game's own input map is not
## applied inside the launcher). Escape and the gamepad Start button belong to
## the launcher's pause menu and are never used here.
##
## Keyboard: arrows or WASD move, Enter or Space choose, Backspace goes back,
##   Q and E (or Page Up and Page Down) switch tabs.
## Gamepad: D-pad or left stick move, A chooses, B goes back, shoulders switch tabs.
## Touch and mouse: every control is a button at least 48 dp across.

const UP := "unleashed_menu_up"
const DOWN := "unleashed_menu_down"
const LEFT := "unleashed_menu_left"
const RIGHT := "unleashed_menu_right"
const ACCEPT := "unleashed_menu_accept"
const BACK := "unleashed_menu_back"
const TAB_PREV := "unleashed_menu_tab_prev"
const TAB_NEXT := "unleashed_menu_tab_next"

const ALL: PackedStringArray = [UP, DOWN, LEFT, RIGHT, ACCEPT, BACK, TAB_PREV, TAB_NEXT]


static func ensure_actions() -> void:
	_add(UP, [KEY_UP, KEY_W], [JOY_BUTTON_DPAD_UP], [[JOY_AXIS_LEFT_Y, -1.0]])
	_add(DOWN, [KEY_DOWN, KEY_S], [JOY_BUTTON_DPAD_DOWN], [[JOY_AXIS_LEFT_Y, 1.0]])
	_add(LEFT, [KEY_LEFT, KEY_A], [JOY_BUTTON_DPAD_LEFT], [[JOY_AXIS_LEFT_X, -1.0]])
	_add(RIGHT, [KEY_RIGHT, KEY_D], [JOY_BUTTON_DPAD_RIGHT], [[JOY_AXIS_LEFT_X, 1.0]])
	_add(ACCEPT, [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE], [JOY_BUTTON_A], [])
	_add(BACK, [KEY_BACKSPACE], [JOY_BUTTON_B], [])
	_add(TAB_PREV, [KEY_Q, KEY_PAGEUP], [JOY_BUTTON_LEFT_SHOULDER], [])
	_add(TAB_NEXT, [KEY_E, KEY_PAGEDOWN], [JOY_BUTTON_RIGHT_SHOULDER], [])


static func _add(action: String, keys: Array, buttons: Array, axes: Array) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action, 0.5)
	for key: int in keys:
		var e := InputEventKey.new()
		e.physical_keycode = key
		InputMap.action_add_event(action, e)
	for button: int in buttons:
		var e := InputEventJoypadButton.new()
		e.button_index = button
		e.device = -1
		InputMap.action_add_event(action, e)
	for axis: Array in axes:
		var e := InputEventJoypadMotion.new()
		e.axis = axis[0]
		e.axis_value = axis[1]
		e.device = -1
		InputMap.action_add_event(action, e)
