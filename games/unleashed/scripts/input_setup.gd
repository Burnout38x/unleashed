extends RefCounted
## Every input action the game uses, defined in code: when the game runs inside
## the launcher its own project input map is not applied. Also the pure maths
## that shapes triggers, sticks, touch steering and tilt (DESIGN.md section 8,
## "Settings" and "Phone controls").
##
## Escape and the gamepad Start button belong to the launcher's pause menu and
## are not used here.
##
## Keyboard: W / Up throttle, S / Down brake and reverse, A D / Left Right steer,
##   Space drift (handbrake), Shift boost, E skill, Q gadget (DESIGN.md section 8
##   "Phone controls": keyboard Skill is E; section 5B puts Q and E in the left
##   key set), R reset to the last checkpoint, G graphics panel.
## Gamepad: right trigger throttle, left trigger brake (both analog), left stick
##   steer (and the D-pad), A drift, X boost, right shoulder skill, left shoulder
##   gadget, Y reset, Back / Select graphics panel.
## Unleash: Drift and Boost pressed together on every keyboard and gamepad (the
##   design's way; the car reads the chord). The Unleash action has no key or
##   button of its own: the touch Unleash button presses it.
## Touch: touch_controls.gd presses these same actions.
## race/slot_input.gd follows the same table for split screen devices.
##
## Skill and Unleash share their names with charge/charge_input.gd. Whichever
## file registers an action first owns it; each removes only what it added.
##
## Reading a trigger with the player's settings (the car's device reader):
##   var raw := Input.get_action_raw_strength(InputSetup.THROTTLE)
##   var throttle := InputSetup.trigger_from_settings(raw)
## Reading the stick:
##   var raw := Input.get_axis(InputSetup.STEER_RIGHT, InputSetup.STEER_LEFT)  # or raw strengths
##   var steer := InputSetup.stick_from_settings(raw)

const Settings := preload("res://games/unleashed/settings/settings.gd")

const THROTTLE := "unleashed_throttle"
const BRAKE := "unleashed_brake"
const STEER_LEFT := "unleashed_steer_left"
const STEER_RIGHT := "unleashed_steer_right"
const HANDBRAKE := "unleashed_handbrake"
const BOOST := "unleashed_boost"
const RESET := "unleashed_reset"
const GRAPHICS := "unleashed_graphics"
const GADGET := "unleashed_gadget"
## Same names as charge/charge_input.gd (UNLEASH, SKILL).
const UNLEASH := "unleashed_unleash"
const SKILL := "unleashed_skill"
const PANEL_UP := "unleashed_panel_up"
const PANEL_DOWN := "unleashed_panel_down"
const PANEL_LEFT := "unleashed_panel_left"
const PANEL_RIGHT := "unleashed_panel_right"
const PANEL_BACK := "unleashed_panel_back"

## Analog triggers and sticks below this are read as zero by the InputMap.
## The player's own trigger dead zone is applied by shape_trigger() on the raw strength.
const STICK_DEADZONE := 0.12
const TRIGGER_DEADZONE := 0.06

## The gamepad axis of each trigger action (read_trigger with a device).
const PAD_TRIGGERS := {THROTTLE: JOY_AXIS_TRIGGER_RIGHT, BRAKE: JOY_AXIS_TRIGGER_LEFT}

const DRIVING: PackedStringArray = [THROTTLE, BRAKE, STEER_LEFT, STEER_RIGHT, HANDBRAKE, BOOST, RESET, GADGET, UNLEASH, SKILL]

## Trigger curves (settings key ctl_trigger_curve).
const CURVES: PackedStringArray = ["linear", "progressive", "sharp"]
## Limits of the settings (DESIGN.md section 8).
const TRIGGER_DZ_MAX := 0.20
const TRAVEL_MIN := 0.70
const SENS_MIN := 0.5
const SENS_MAX := 1.5

## Touch steering: the finger's sideways travel (dp) that gives full lock, and
## the travel ignored around where the thumb landed.
const TOUCH_FULL_DP := 64.0
const TOUCH_DEAD_DP := 4.0
## Tilt steering: degrees of roll for full lock, and the dead zone around level.
const TILT_FULL_DEG := 28.0
const TILT_DEAD_DEG := 2.5
## Steering smoothing time constant (seconds): the filter runs in time, so 30
## and 120 frames a second give the same response.
const STEER_SMOOTH := 0.05
## Returning to centre when the thumb lifts is quicker.
const STEER_RELEASE := 0.035

## Actions this file added (removed again by remove_actions()).
static var _added: Array[String] = []


## Adds every action once. Safe to call again: an action that exists is left alone.
static func ensure_actions() -> void:
	_add(THROTTLE, TRIGGER_DEADZONE, [KEY_W, KEY_UP], [], [[JOY_AXIS_TRIGGER_RIGHT, 1.0]])
	_add(BRAKE, TRIGGER_DEADZONE, [KEY_S, KEY_DOWN], [], [[JOY_AXIS_TRIGGER_LEFT, 1.0]])
	_add(STEER_LEFT, STICK_DEADZONE, [KEY_A, KEY_LEFT], [JOY_BUTTON_DPAD_LEFT], [[JOY_AXIS_LEFT_X, -1.0]])
	_add(STEER_RIGHT, STICK_DEADZONE, [KEY_D, KEY_RIGHT], [JOY_BUTTON_DPAD_RIGHT], [[JOY_AXIS_LEFT_X, 1.0]])
	_add(HANDBRAKE, 0.5, [KEY_SPACE], [JOY_BUTTON_A], [])
	_add(BOOST, 0.5, [KEY_SHIFT], [JOY_BUTTON_X], [])
	_add(GADGET, 0.5, [KEY_Q], [JOY_BUTTON_LEFT_SHOULDER], [])
	_add(SKILL, 0.5, [KEY_E], [JOY_BUTTON_RIGHT_SHOULDER], [])
	_add(UNLEASH, 0.5, [], [], [])
	_add(RESET, 0.5, [KEY_R], [JOY_BUTTON_Y], [])
	_add(GRAPHICS, 0.5, [KEY_G], [JOY_BUTTON_BACK], [])
	_add(PANEL_UP, 0.5, [KEY_UP, KEY_W], [JOY_BUTTON_DPAD_UP], [[JOY_AXIS_LEFT_Y, -1.0]])
	_add(PANEL_DOWN, 0.5, [KEY_DOWN, KEY_S], [JOY_BUTTON_DPAD_DOWN], [[JOY_AXIS_LEFT_Y, 1.0]])
	_add(PANEL_LEFT, 0.5, [KEY_LEFT, KEY_A], [JOY_BUTTON_DPAD_LEFT], [[JOY_AXIS_LEFT_X, -1.0]])
	_add(PANEL_RIGHT, 0.5, [KEY_RIGHT, KEY_D, KEY_ENTER], [JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_A], [[JOY_AXIS_LEFT_X, 1.0]])
	_add(PANEL_BACK, 0.5, [KEY_BACKSPACE], [JOY_BUTTON_B], [])


## Removes every action ensure_actions() added (call when the game exits;
## core/session_state.gd also removes them as a backstop).
static func remove_actions() -> void:
	for action in _added:
		if InputMap.has_action(action):
			Input.action_release(action)
			InputMap.erase_action(action)
	_added.clear()


## The actions this file added and has not removed.
static func added_actions() -> Array[String]:
	return _added.duplicate()


## Releases every driving action (used when a panel takes the input, and by tests).
static func release_driving() -> void:
	for action in DRIVING:
		if InputMap.has_action(action):
			Input.action_release(action)


static func _add(action: String, deadzone: float, keys: Array, buttons: Array, axes: Array) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action, deadzone)
	_added.append(action)
	for key: int in keys:
		var event := InputEventKey.new()
		event.physical_keycode = key
		InputMap.action_add_event(action, event)
	for button: int in buttons:
		var event := InputEventJoypadButton.new()
		event.button_index = button
		event.device = -1
		InputMap.action_add_event(action, event)
	for axis: Array in axes:
		var event := InputEventJoypadMotion.new()
		event.axis = axis[0]
		event.axis_value = axis[1]
		event.device = -1
		InputMap.action_add_event(action, event)


# --- Shaping (pure functions) ---------------------------------------------------

## A trigger's output (0 to 1) from its raw travel (0 to 1).
##   dead_zone  0 to 0.2: travel ignored at the start of the pull
##   curve      "linear"; "progressive" (fine control early: t squared);
##              "sharp" (quick early response: 1 - (1 - t) squared)
##   travel     0.7 to 1.0: the travel that already gives full power
## Always 0 at rest, 1 at full travel, never decreasing in between.
static func shape_trigger(raw: float, dead_zone: float = TRIGGER_DEADZONE, curve: String = "linear", travel: float = 1.0) -> float:
	var dz := clampf(dead_zone, 0.0, TRIGGER_DZ_MAX)
	var full := clampf(travel, TRAVEL_MIN, 1.0)
	var x := clampf(raw, 0.0, 1.0)
	if x <= dz:
		return 0.0
	var t := clampf((x - dz) / (full - dz), 0.0, 1.0)
	return apply_curve(t, curve)


## The curve alone, on 0 to 1.
static func apply_curve(t: float, curve: String) -> float:
	t = clampf(t, 0.0, 1.0)
	match curve:
		"progressive":
			return t * t
		"sharp":
			return 1.0 - (1.0 - t) * (1.0 - t)
	return t


## A stick's steering (-1 to 1) from its raw value (-1 to 1): the dead zone is
## cut out and the rest stretched back to full range, then sensitivity bends it.
## sensitivity 0.5 to 1.5: 1 is straight; above 1 a small push turns more
## (exponent 1 / sensitivity), below 1 less. Full lock stays at full push.
static func shape_stick(raw: float, dead_zone: float = STICK_DEADZONE, sensitivity: float = 1.0) -> float:
	var dz := clampf(dead_zone, 0.0, 0.9)
	var x := clampf(raw, -1.0, 1.0)
	var mag := absf(x)
	if mag <= dz:
		return 0.0
	var t := clampf((mag - dz) / (1.0 - dz), 0.0, 1.0)
	var s := clampf(sensitivity, SENS_MIN, SENS_MAX)
	return signf(x) * pow(t, 1.0 / s)


## Touch steering from the thumb's sideways travel (dp, right is positive) to
## steering (-1 to 1, the car's convention: positive turns left).
static func touch_steer(offset_dp: float, sensitivity: float = 1.0) -> float:
	var raw := clampf(offset_dp / TOUCH_FULL_DP, -1.0, 1.0)
	return -shape_stick(raw, TOUCH_DEAD_DP / TOUCH_FULL_DP, sensitivity)


## Tilt steering from the phone's roll in degrees (right side down is positive)
## to steering (-1 to 1, positive turns left).
static func tilt_steer(roll_deg: float, sensitivity: float = 1.0) -> float:
	var raw := clampf(roll_deg / TILT_FULL_DEG, -1.0, 1.0)
	return -shape_stick(raw, TILT_DEAD_DEG / TILT_FULL_DEG, sensitivity)


## The phone's roll (degrees) from the accelerometer's gravity vector, for the
## screen held in landscape (the long side level) or portrait.
## Unverified on a real phone: the sign may need flipping per orientation.
static func roll_from_gravity(gravity: Vector3, landscape: bool) -> float:
	if gravity.length() < 0.001:
		return 0.0
	var g := gravity.normalized()
	if landscape:
		return rad_to_deg(atan2(g.y, -g.x)) if absf(g.x) > 0.0001 or absf(g.y) > 0.0001 else 0.0
	return rad_to_deg(asin(clampf(g.x, -1.0, 1.0)))


## Moves current towards target over delta seconds with time constant tau.
## Exact in time: two steps of 1/60 s land where one step of 1/30 s does.
static func smooth_toward(current: float, target: float, delta: float, tau: float) -> float:
	if tau <= 0.0 or delta <= 0.0:
		return target if delta > 0.0 else current
	return target + (current - target) * exp(-delta / tau)


# --- With the player's settings -------------------------------------------------

## A trigger action (THROTTLE or BRAKE) read with the player's dead zone, curve
## and travel. Keys and touch buttons give full travel, so they read 1.
## device >= 0 reads only that gamepad's trigger (a split screen slot), so one
## player's pad never drives another's car.
static func read_trigger(action: String, device: int = -1) -> float:
	if device >= 0:
		if not PAD_TRIGGERS.has(action):
			return 0.0
		return trigger_from_settings(Input.get_joy_axis(device, PAD_TRIGGERS[action]))
	if not InputMap.has_action(action):
		return 0.0
	return trigger_from_settings(Input.get_action_raw_strength(action))


## Steering for the car (-1 to 1, positive turns left) from every device:
## the gamepad's left stick shaped with ctl_steer_sens; keys, the D-pad and the
## touch or tilt steering as pressed (touch arrives already shaped). When both
## move at once the larger wins.
## with_actions false: only that gamepad's stick and D-pad (a split screen slot),
## nothing from the shared actions, so touch and tilt are never read (or shaped) here.
static func read_steer(device: int = 0, with_actions: bool = true) -> float:
	if not with_actions:
		if device < 0:
			return 0.0
		var pad_stick := stick_from_settings(-Input.get_joy_axis(device, JOY_AXIS_LEFT_X))
		var dpad := (1.0 if Input.is_joy_button_pressed(device, JOY_BUTTON_DPAD_LEFT) else 0.0) \
				- (1.0 if Input.is_joy_button_pressed(device, JOY_BUTTON_DPAD_RIGHT) else 0.0)
		return dpad if absf(dpad) >= absf(pad_stick) else pad_stick
	if not InputMap.has_action(STEER_LEFT) or not InputMap.has_action(STEER_RIGHT):
		return 0.0
	var pressed := Input.get_action_raw_strength(STEER_LEFT) - Input.get_action_raw_strength(STEER_RIGHT)
	var axis := -Input.get_joy_axis(device, JOY_AXIS_LEFT_X) if device >= 0 else 0.0
	var stick := stick_from_settings(axis)
	if absf(pressed - axis) < 0.01:
		return stick
	return pressed if absf(pressed) >= absf(stick) else stick


## shape_trigger() with ctl_trigger_dz, ctl_trigger_curve and ctl_trigger_travel.
static func trigger_from_settings(raw: float) -> float:
	return shape_trigger(raw, float(_setting("ctl_trigger_dz", 6)) / 100.0,
			str(_setting("ctl_trigger_curve", "linear")), float(_setting("ctl_trigger_travel", 100)) / 100.0)


## shape_stick() with ctl_steer_sens.
static func stick_from_settings(raw: float) -> float:
	return shape_stick(raw, STICK_DEADZONE, sensitivity_from_settings())


## ctl_steer_sens as a factor (0.5 to 1.5).
static func sensitivity_from_settings() -> float:
	return clampf(float(_setting("ctl_steer_sens", 100)) / 100.0, SENS_MIN, SENS_MAX)


static func _setting(key: String, fallback: Variant) -> Variant:
	var v: Variant = Settings.get_value(key)
	return fallback if v == null else v
