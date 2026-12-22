extends Node
## Hidden ways to open the admin panel. Add one to the menu scene and connect `triggered`.
##   tap()                                  call from the Settings > About build line (7 taps in 4 s)
##   gamepad: hold both shoulders and Select (Back) for 3 s
##   keyboard: Ctrl+Shift+F12
## Pure state functions (register_tap, hold_update, key_matches) are tested headless.

signal triggered

const TAPS := 7
const TAP_WINDOW_MS := 4000
const HOLD_SECONDS := 3.0

var _taps: Array[int] = []
var _hold := 0.0
var _fired_hold := false
var enabled := true


## One tap on the build line. True on the 7th within 4 s.
func register_tap(now_ms: int) -> bool:
	_taps.append(now_ms)
	while not _taps.is_empty() and now_ms - _taps[0] > TAP_WINDOW_MS:
		_taps.pop_front()
	if _taps.size() >= TAPS:
		_taps.clear()
		return true
	return false


func tap() -> void:
	if enabled and register_tap(Time.get_ticks_msec()):
		triggered.emit()


## Feed each frame: true on the frame the chord has been held for 3 s (once per hold).
func hold_update(delta: float, chord_down: bool) -> bool:
	if not chord_down:
		_hold = 0.0
		_fired_hold = false
		return false
	_hold += delta
	if _hold >= HOLD_SECONDS and not _fired_hold:
		_fired_hold = true
		return true
	return false


static func key_matches(event: InputEvent) -> bool:
	var k := event as InputEventKey
	return k != null and k.pressed and not k.echo and k.keycode == KEY_F12 and k.ctrl_pressed and k.shift_pressed


static func chord_down() -> bool:
	for pad in Input.get_connected_joypads():
		if Input.is_joy_button_pressed(pad, JOY_BUTTON_LEFT_SHOULDER) \
				and Input.is_joy_button_pressed(pad, JOY_BUTTON_RIGHT_SHOULDER) \
				and Input.is_joy_button_pressed(pad, JOY_BUTTON_BACK):
			return true
	return false


func _process(delta: float) -> void:
	if enabled and hold_update(delta, chord_down()):
		triggered.emit()


func _input(event: InputEvent) -> void:
	if enabled and key_matches(event):
		triggered.emit()
