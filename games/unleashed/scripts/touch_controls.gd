extends CanvasLayer
## Phone controls (DESIGN.md section 8, "Phone controls"). Shown only on a touch
## screen (or when forced, for tests and screenshots).
##
##   Left half     steering: put a thumb down anywhere and slide it sideways
##                 (full lock at 64 dp of travel). Or tilt the phone (ctl_tilt).
##   Right corner  Drift (80 dp) in the corner, Boost (72) above it, Unleash (72)
##                 above Boost only when Charge is full; Brake (64) left of Drift,
##                 Gadget (64) above Brake, Skill (64) left of Gadget only on cars
##                 with a triggered skill, with its cooldown ring.
##                 Throttle (72) left of Brake only when auto accelerate is off.
##   Top right     Reset to the last checkpoint (48 dp).
## Every target is 48 dp or more, with 12 dp between targets, inside the safe area.
## Each button answers across its whole drawn circle and the square around it.
## Several fingers at once: each finger is tracked by its own index, so steering,
## holding Drift and tapping Boost all work together.
##
## Steering is filtered in time (input_setup.gd smooth_toward), so it moves the
## same at 30 and 120 frames a second. Touch and tilt steering reach the car as
## the strengths of the steer actions, already shaped by ctl_steer_sens.
## Auto accelerate (ctl_auto_accel) holds the throttle action at full while the
## controls are shown, and lets go while Brake is held.
##
## Told by the race (follow ups in the S10 report):
##   set_skill_visible(bool)       the car has a triggered skill
##   set_skill_cooldown(0..1)      share of the cooldown left (0 is ready)
##   set_unleash_ready(bool)       Charge is full
##   set_enabled(id, bool)         dims a button and stops it answering (e.g. "gadget")

const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const Settings := preload("res://games/unleashed/settings/settings.gd")
const UiScale := preload("res://games/unleashed/race/ui_scale.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const Icons := preload("res://games/unleashed/style/icons.gd")
const Th := preload("res://games/unleashed/style/theme.gd")

## Smallest any target may be (dp) and the main buttons' least size.
const MIN_DP := 48.0
const MAIN_MIN_DP := 64.0
## Space between targets (dp).
const GAP_DP := 12.0
## Steering does not start in this band at the top (the race display's corner).
const TOP_BAND_DP := 120.0

## id: [action, label, icon ("" for none), size dp, accent]
const SPECS := {
	"drift": [InputSetup.HANDBRAKE, "Drift", "", 80.0, "ember"],
	"boost": [InputSetup.BOOST, "Boost", "boost", 72.0, "teal"],
	"brake": [InputSetup.BRAKE, "Brake", "", 64.0, "white"],
	"gadget": [InputSetup.GADGET, "Gadget", "gadget", 64.0, "white"],
	"skill": [InputSetup.SKILL, "Skill", "skill", 64.0, "teal"],
	"unleash": [InputSetup.UNLEASH, "Unleash", "unleash", 72.0, "ember"],
	"throttle": [InputSetup.THROTTLE, "Go", "play", 72.0, "white"],
	"reset": [InputSetup.RESET, "", "restart", 48.0, "white"],
}
const ORDER: PackedStringArray = ["drift", "boost", "brake", "gadget", "skill", "unleash", "throttle", "reset"]

## Set by tests to lay the buttons out on a desktop.
var force_visible := false
## Canvas units per dp; 0 reads the screen (race/ui_scale.gd).
var dp_override := 0.0
## Safe area insets in dp [left, top, right, bottom]; empty reads the device.
var insets_override: Array = []
## Read ctl_auto_accel, ctl_tilt and ctl_steer_sens from the settings. Tests set
## this false and set the three values below.
var use_settings := true
var auto_accel := true
var tilt := false
var sensitivity := 1.0

var _pad: Control
var _rects := {}            # id -> Rect2 in canvas units (the hit square of a shown button)
var _shown := {"skill": false, "unleash": false}
var _enabled := {}
var _held := {}             # id -> number of fingers on it
var _fingers := {}          # touch index -> button id
var _steer_finger := -1
var _steer_origin := Vector2.ZERO
var _steer_offset := 0.0    # dp, right positive
var _steer := 0.0           # filtered steering, positive turns left
var _steer_pressing := false
var _throttle_pressing := false
var _skill_cool := 0.0
var _time := 0.0
var _settings_signal: Signal
var _font: Font


func _ready() -> void:
	layer = 20
	_font = Th.face_font("display", 700, false, 1)
	_pad = Control.new()
	_pad.name = "TouchPad"
	_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pad.draw.connect(_draw_pad)
	add_child(_pad)
	if use_settings:
		_read_settings()
		_settings_signal = Settings.changed()
		_settings_signal.connect(_on_setting_changed)
	visible = force_visible or DisplayServer.is_touchscreen_available()
	get_viewport().size_changed.connect(_arrange)
	_arrange()


func _exit_tree() -> void:
	release_all()
	var vp := get_viewport()
	if vp != null and vp.size_changed.is_connected(_arrange):
		vp.size_changed.disconnect(_arrange)
	if not _settings_signal.is_null() and is_instance_valid(_settings_signal.get_object()) \
			and _settings_signal.is_connected(_on_setting_changed):
		_settings_signal.disconnect(_on_setting_changed)


func set_force_visible(on: bool) -> void:
	force_visible = on
	visible = on or DisplayServer.is_touchscreen_available()
	if not visible:
		release_all()
	_arrange()


## The car has a triggered skill: show the Skill button.
func set_skill_visible(on: bool) -> void:
	_set_shown("skill", on)


## Share of the skill's cooldown left: 1 just used, 0 ready.
func set_skill_cooldown(left: float) -> void:
	_skill_cool = clampf(left, 0.0, 1.0)
	_pad.queue_redraw()


## Charge is full: show the Unleash button above Boost.
func set_unleash_ready(on: bool) -> void:
	_set_shown("unleash", on)


## Dims a button and stops it answering (true again restores it).
func set_enabled(id: String, on: bool) -> void:
	_enabled[id] = on
	if not on:
		_release_button(id)
	_pad.queue_redraw()


func set_auto_accel(on: bool) -> void:
	auto_accel = on
	_arrange()


func is_shown(id: String) -> bool:
	return _rects.has(id)


func is_held(id: String) -> bool:
	return int(_held.get(id, 0)) > 0


## The hit square of a shown button in canvas units (empty when hidden).
func button_rect(id: String) -> Rect2:
	return _rects.get(id, Rect2())


## The ids of the buttons shown now.
func shown_buttons() -> Array:
	return _rects.keys()


## Canvas units per dp on this screen.
func dp() -> float:
	if dp_override > 0.0:
		return dp_override
	return UiScale.px_per_dp(get_viewport())


func smallest_button_dp() -> float:
	var smallest := INF
	for id: String in _rects:
		var r: Rect2 = _rects[id]
		smallest = minf(smallest, minf(r.size.x, r.size.y) / dp())
	return smallest


## The filtered steering now (-1 to 1, positive turns left).
func steer_value() -> float:
	return _steer


## The safe area insets in dp [left, top, right, bottom].
func insets_dp() -> Array:
	if insets_override.size() == 4:
		return insets_override
	if not OS.has_feature("mobile"):
		return [0.0, 0.0, 0.0, 0.0]
	var screen := Vector2(DisplayServer.screen_get_size())
	var safe := Rect2(DisplayServer.get_display_safe_area())
	if screen.x <= 0.0 or safe.size.x <= 0.0:
		return [0.0, 0.0, 0.0, 0.0]
	var per_dp := maxf(float(DisplayServer.screen_get_dpi()) / 160.0, 0.5)
	return [safe.position.x / per_dp, safe.position.y / per_dp,
			(screen.x - safe.end.x) / per_dp, (screen.y - safe.end.y) / per_dp]


## The layout in dp for a view (dp) with safe insets [l, t, r, b] (dp).
## show: {"skill": bool, "unleash": bool, "throttle": bool}. Returns id -> Rect2 (dp).
static func layout_dp(view: Vector2, insets: Array, show: Dictionary) -> Dictionary:
	var m := margins_dp(insets)
	var right := view.x - float(m[2])
	var bottom := view.y - float(m[3])
	var col0 := float(SPECS["drift"][3])                                  # drift, boost, unleash
	var col1 := float(SPECS["brake"][3])                                  # brake, gadget
	var row0 := maxf(float(SPECS["drift"][3]), float(SPECS["throttle"][3]))
	var row1 := maxf(float(SPECS["boost"][3]), float(SPECS["gadget"][3]))
	var row2 := float(SPECS["unleash"][3])
	var x0 := right - col0
	var x1 := x0 - GAP_DP - col1
	var y0 := bottom - row0
	var y1 := y0 - GAP_DP - row1
	var y2 := y1 - GAP_DP - row2
	var out := {}
	out["drift"] = _cell(x0, y0, col0, row0, SPECS["drift"][3])
	out["boost"] = _cell(x0, y1, col0, row1, SPECS["boost"][3])
	out["brake"] = _cell(x1, y0, col1, row0, SPECS["brake"][3])
	out["gadget"] = _cell(x1, y1, col1, row1, SPECS["gadget"][3])
	if show.get("unleash", false):
		out["unleash"] = _cell(x0, y2, col0, row2, SPECS["unleash"][3])
	var col2 := maxf(float(SPECS["skill"][3]), float(SPECS["throttle"][3]))
	var x2 := x1 - GAP_DP - col2
	if show.get("skill", false):
		var s: float = SPECS["skill"][3]
		out["skill"] = _cell(x2 + col2 - s, y1, s, row1, s)
	if show.get("throttle", false):
		var th: float = SPECS["throttle"][3]
		out["throttle"] = _cell(x2 + col2 - th, y0, th, row0, th)
	var r: float = SPECS["reset"][3]
	out["reset"] = Rect2(right - r, float(m[1]), r, r)
	return out


## Margins in dp [l, t, r, b]: the phone safe margin, or the device inset plus 16 dp.
static func margins_dp(insets: Array) -> Array:
	var out := []
	for i in 4:
		var inset := float(insets[i]) if insets.size() == 4 else 0.0
		out.append(maxf(float(T.SAFE_PHONE), inset + float(T.S4)))
	return out


## A square of side s centred across the cell's width and on its height.
static func _cell(x: float, y: float, w: float, h: float, s: float) -> Rect2:
	return Rect2(x + (w - s) * 0.5, y + (h - s) * 0.5, s, s)


## The steering zone in canvas units: the left half below the top band.
func steer_zone() -> Rect2:
	var view := get_viewport().get_visible_rect().size
	var d := dp()
	var m := margins_dp(insets_dp())
	var top := float(m[1]) * d + TOP_BAND_DP * d
	return Rect2(0.0, top, view.x * 0.5, maxf(view.y - top, 0.0))


func _arrange() -> void:
	if _pad == null or not is_inside_tree() or get_viewport() == null:
		return
	var view := get_viewport().get_visible_rect().size
	var d := dp()
	_pad.position = Vector2.ZERO
	_pad.size = view
	var show := {"skill": _shown["skill"], "unleash": _shown["unleash"], "throttle": not auto_accel}
	var dp_rects := layout_dp(view / d, insets_dp(), show)
	var before := _rects.keys()
	_rects.clear()
	for id: String in dp_rects:
		var r: Rect2 = dp_rects[id]
		_rects[id] = Rect2(r.position * d, r.size * d)
	for id: String in before:
		if not _rects.has(id):
			_release_button(id)
	_pad.queue_redraw()


func _set_shown(id: String, on: bool) -> void:
	if bool(_shown.get(id, false)) == on:
		return
	_shown[id] = on
	_arrange()


# --- Input --------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed and not st.canceled:
			if _touch_down(st.index, st.position):
				get_viewport().set_input_as_handled()
		elif _touch_up(st.index):
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if sd.index == _steer_finger:
			_steer_offset = (sd.position.x - _steer_origin.x) / dp()
			_pad.queue_redraw()
			get_viewport().set_input_as_handled()


## A finger went down: a button under it, else steering. True if it was taken.
func _touch_down(index: int, pos: Vector2) -> bool:
	if _fingers.has(index) or index == _steer_finger:
		_touch_up(index)
	var id := button_at(pos)
	if not id.is_empty():
		_fingers[index] = id
		_held[id] = int(_held.get(id, 0)) + 1
		if int(_held[id]) == 1:
			Input.action_press(SPECS[id][0])
			if id == "brake":
				_update_throttle()
		_pad.queue_redraw()
		return true
	if not tilt and _steer_finger < 0 and steer_zone().has_point(pos):
		_steer_finger = index
		_steer_origin = pos
		_steer_offset = 0.0
		_pad.queue_redraw()
		return true
	return false


func _touch_up(index: int) -> bool:
	if index == _steer_finger:
		_steer_finger = -1
		_steer_offset = 0.0
		_pad.queue_redraw()
		return true
	if _fingers.has(index):
		var id: String = _fingers[index]
		_fingers.erase(index)
		_held[id] = maxi(int(_held.get(id, 0)) - 1, 0)
		if int(_held[id]) == 0:
			_held.erase(id)
			Input.action_release(SPECS[id][0])
			if id == "brake":
				_update_throttle()
		_pad.queue_redraw()
		return true
	return false


## The id of the shown, enabled button whose hit square holds pos (canvas units), or "".
func button_at(pos: Vector2) -> String:
	for id: String in _rects:
		if not bool(_enabled.get(id, true)):
			continue
		if (_rects[id] as Rect2).has_point(pos):
			return id
	return ""


func _release_button(id: String) -> void:
	if not _held.has(id):
		return
	_held.erase(id)
	for index: int in _fingers.keys():
		if _fingers[index] == id:
			_fingers.erase(index)
	Input.action_release(SPECS[id][0])
	if id == "brake":
		_update_throttle()


## Lets go of every action these controls hold.
func release_all() -> void:
	for id: String in _held.keys():
		Input.action_release(SPECS[id][0])
	_held.clear()
	_fingers.clear()
	_steer_finger = -1
	_steer_offset = 0.0
	_steer = 0.0
	if _steer_pressing:
		Input.action_release(InputSetup.STEER_LEFT)
		Input.action_release(InputSetup.STEER_RIGHT)
		_steer_pressing = false
	if _throttle_pressing:
		Input.action_release(InputSetup.THROTTLE)
		_throttle_pressing = false


func _update_throttle() -> void:
	var want := visible and auto_accel and not is_held("brake")
	if want and not _throttle_pressing:
		Input.action_press(InputSetup.THROTTLE, 1.0)
		_throttle_pressing = true
	elif not want and _throttle_pressing:
		if not is_held("throttle"):
			Input.action_release(InputSetup.THROTTLE)
		_throttle_pressing = false


# --- Steering -------------------------------------------------------------------

func _process(delta: float) -> void:
	_time += delta
	if not visible:
		return
	step_steering(delta)
	_update_throttle()
	if _shown["unleash"] or _steer_finger >= 0 or tilt:
		_pad.queue_redraw()


## Moves the filtered steering on by delta seconds and presses the steer actions.
func step_steering(delta: float) -> void:
	var target := 0.0
	if tilt:
		var view := get_viewport().get_visible_rect().size
		target = InputSetup.tilt_steer(InputSetup.roll_from_gravity(Input.get_gravity(), view.x >= view.y), sensitivity)
	elif _steer_finger >= 0:
		target = InputSetup.touch_steer(_steer_offset, sensitivity)
	var tau := InputSetup.STEER_SMOOTH if absf(target) > 0.0 else InputSetup.STEER_RELEASE
	_steer = InputSetup.smooth_toward(_steer, target, delta, tau)
	if absf(_steer) < 0.002 and target == 0.0:
		_steer = 0.0
	_apply_steer()


func _apply_steer() -> void:
	if _steer == 0.0:
		if _steer_pressing:
			Input.action_release(InputSetup.STEER_LEFT)
			Input.action_release(InputSetup.STEER_RIGHT)
			_steer_pressing = false
		return
	_steer_pressing = true
	if _steer > 0.0:
		Input.action_press(InputSetup.STEER_LEFT, _steer)
		Input.action_release(InputSetup.STEER_RIGHT)
	else:
		Input.action_press(InputSetup.STEER_RIGHT, -_steer)
		Input.action_release(InputSetup.STEER_LEFT)


# --- Settings -------------------------------------------------------------------

func _read_settings() -> void:
	var a: Variant = Settings.get_value("ctl_auto_accel")
	auto_accel = true if a == null else bool(a)
	var t: Variant = Settings.get_value("ctl_tilt")
	tilt = false if t == null else bool(t)
	sensitivity = InputSetup.sensitivity_from_settings()


func _on_setting_changed(key: String, _value: Variant) -> void:
	if key in ["ctl_auto_accel", "ctl_tilt", "ctl_steer_sens"]:
		_read_settings()
		if tilt:
			_steer_finger = -1
		_arrange()


# --- Drawing --------------------------------------------------------------------

func _accent(name: String) -> Color:
	match name:
		"ember":
			return T.EMBER
		"teal":
			return T.TEAL
	return T.WHITE


func _draw_pad() -> void:
	var d := dp()
	_draw_steer_hint(d)
	for id: String in ORDER:
		if _rects.has(id):
			_draw_button(id, _rects[id], d)


func _draw_button(id: String, rect: Rect2, d: float) -> void:
	var spec: Array = SPECS[id]
	var held := is_held(id)
	var enabled := bool(_enabled.get(id, true))
	var accent := _accent(spec[4])
	var centre := rect.get_center()
	var radius := rect.size.x * 0.5 * (T.PRESS_SCALE if held else 1.0)
	var fill := Color(T.NEAR_BLACK, 0.58)
	# The ring carries the button's colour: ember for Drift, teal for Boost and Skill.
	# Skill's colour is its cooldown ring, so its outer ring stays plain.
	var ring := T.LINE_STRONG if spec[4] == "white" or id == "skill" else Color(accent, 0.75)
	var ink := T.WHITE
	if id == "unleash":
		var glow := 0.5 + 0.5 * sin(_time * TAU * 1.2)
		pad_circle(centre, radius + (4.0 + 4.0 * glow) * d, Color(T.EMBER, 0.18 + 0.16 * glow))
		fill = Color(T.EMBER, 0.92)
		ring = Color(T.WHITE, 0.0)
		ink = T.NEAR_BLACK
	if held:
		fill = Color(accent, 0.92)
		ring = Color(accent, 0.0)
		ink = T.NEAR_BLACK
	if not enabled:
		fill = Color(T.NEAR_BLACK, 0.32)
		ring = T.LINE
		ink = T.TEXT_3
	pad_circle(centre, radius, fill)
	if ring.a > 0.0:
		_pad.draw_arc(centre, radius - 1.0 * d, 0.0, TAU, 64, ring, 2.0 * d, true)
	if id == "skill":
		_draw_cooldown(centre, radius, d)
		if _skill_cool > 0.0 and enabled and not held:
			ink = T.TEXT_3
	var label: String = spec[1]
	var icon: String = spec[2]
	if not icon.is_empty() and not label.is_empty():
		var icon_dp := 26.0 if rect.size.x / d >= 70.0 else 24.0
		_draw_icon(icon, centre + Vector2(0.0, -7.0 * d), icon_dp * d, ink)
		_draw_label(label.to_upper(), centre + Vector2(0.0, 14.0 * d), 12, ink, d)
	elif not icon.is_empty():
		_draw_icon(icon, centre, 24.0 * d, ink)
	else:
		_draw_label(label.to_upper(), centre + Vector2(0.0, 1.0 * d), 17 if rect.size.x / d < 76.0 else 22, ink, d)


func pad_circle(centre: Vector2, radius: float, colour: Color) -> void:
	_pad.draw_circle(centre, radius, colour, true, -1.0, true)


func _draw_cooldown(centre: Vector2, radius: float, d: float) -> void:
	var r := radius - 4.0 * d
	var width := 3.0 * d
	if _skill_cool <= 0.0:
		_pad.draw_arc(centre, r, 0.0, TAU, 64, T.TEAL, width, true)
		return
	_pad.draw_arc(centre, r, 0.0, TAU, 64, T.LINE, width, true)
	var done := 1.0 - _skill_cool
	if done > 0.0:
		_pad.draw_arc(centre, r, -PI * 0.5, -PI * 0.5 + TAU * done, maxi(8, int(64 * done)), Color(T.TEAL, 0.9), width, true)


func _draw_icon(name: String, centre: Vector2, side: float, colour: Color) -> void:
	var tex := Icons.texture(name, clampi(roundi(side), 8, 256))
	_pad.draw_texture_rect(tex, Rect2(centre - Vector2(side, side) * 0.5, Vector2(side, side)), false, colour)


func _draw_label(text: String, centre: Vector2, size_dp: int, colour: Color, d: float) -> void:
	if _font == null:
		return
	var px := maxi(1, roundi(size_dp * d))
	var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var ascent := _font.get_ascent(px)
	var descent := _font.get_descent(px)
	var base := Vector2(centre.x - w * 0.5, centre.y + (ascent - descent) * 0.5)
	_pad.draw_string(_font, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, colour)


func _draw_steer_hint(d: float) -> void:
	var view := _pad.size
	var m := margins_dp(insets_dp())
	if tilt:
		# A level line that leans with the steering.
		var c := Vector2(float(m[0]) * d + 72.0 * d, view.y - float(m[3]) * d - 36.0 * d)
		var dir := Vector2.RIGHT.rotated(-_steer * 0.45)
		_pad.draw_line(c - dir * 48.0 * d, c + dir * 48.0 * d, Color(T.WHITE, 0.55), 3.0 * d, true)
		_draw_label("Tilt".to_upper(), c + Vector2(0.0, 22.0 * d), 12, T.TEXT_2, d)
		return
	if _steer_finger >= 0:
		var o := _steer_origin
		var full := InputSetup.TOUCH_FULL_DP * d
		_pad.draw_line(o - Vector2(full, 0.0), o + Vector2(full, 0.0), Color(T.WHITE, 0.22), 6.0 * d, true)
		_pad.draw_arc(o, 30.0 * d, 0.0, TAU, 48, Color(T.WHITE, 0.30), 2.0 * d, true)
		var knob := o + Vector2(clampf(_steer_offset * d, -full, full), 0.0)
		pad_circle(knob, 22.0 * d, Color(T.WHITE, 0.85))
		var lean := clampf(-_steer, -1.0, 1.0)
		if absf(lean) > 0.02:
			_pad.draw_line(o, o + Vector2(lean * full, 0.0), Color(T.EMBER, 0.9), 6.0 * d, true)
		return
	# Resting hint: where the thumb goes.
	var c := Vector2(float(m[0]) * d + 88.0 * d, view.y - float(m[3]) * d - 40.0 * d)
	_pad.draw_line(c - Vector2(52.0 * d, 0.0), c + Vector2(52.0 * d, 0.0), Color(T.WHITE, 0.16), 4.0 * d, true)
	pad_circle(c, 14.0 * d, Color(T.WHITE, 0.30))
	_draw_icon("chevron_left", c - Vector2(76.0 * d, 0.0), 24.0 * d, Color(T.WHITE, 0.46))
	_draw_icon("chevron_right", c + Vector2(76.0 * d, 0.0), 24.0 * d, Color(T.WHITE, 0.46))
