extends Control
## The Gadget slot of the race display (DESIGN.md sections 5 and 8): a 64 dp
## round slot that shows the one gadget a car holds, what it is called and how
## to use it. Touch taps the slot, a gamepad uses its left shoulder and the
## keyboard Q (the hint shows the key the player's input actually has).
##
## States: "empty" (a quiet outline), "ready" (the gadget's glyph, a white ring),
## "blocked" (held but not usable yet, such as a Tow Line with nobody in range:
## dimmed), "off" (gadgets are off in this event: the slot hides).
## A new gadget pops in with a ring flash (calm mode, the Reduce motion setting:
## the ring flash only, nothing scales or pulses). Drawn with plain shapes in
## token colours and the game's text face; targets are never under 48 dp.
##
##   var slot := preload("res://games/unleashed/ui/gadget_slot.gd").new()
##   hud.add_child(slot); slot.bind(gadget_world, "p1"); slot.position = ...
##   slot.interactive = false     where the touch Gadget button is already on screen

const UiScale := preload("res://games/unleashed/race/ui_scale.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const Style := preload("res://games/unleashed/style/style.gd")
const Motion := preload("res://games/unleashed/style/motion.gd")
const Fx := preload("res://games/unleashed/gadgets/gadget_fx.gd")
const Defs := preload("res://games/unleashed/gadgets/gadget_defs.gd")
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")

const BUTTON_DP := 64.0
const MIN_DP := 48.0
const HINT_DP := 18.0
const WHITE := T.WHITE
const EMBER := T.EMBER
const TEAL := T.TEAL
const DARK := Color(T.NEAR_BLACK, 0.55)
## Ring colour by what the gadget is for: defence white, attack ember, catch up teal.
const ROLE := {"defence": T.WHITE, "attack": T.EMBER, "catch_up": T.TEAL}
const JOY_NAMES := {JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB", JOY_BUTTON_A: "A", JOY_BUTTON_B: "B",
		JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y"}

## What the slot shows now: "empty", "ready", "blocked", "off".
var shown_state := "empty"
var shown_kind := ""
var interactive := true
## "keyboard", "gamepad" or "touch": picks the hint (follows the last input used).
var input_kind := "keyboard"
var dp := 1.0
## Text of the key hint now shown ("" on touch).
var hint_text := ""

var _world: Node = null
var _car_id := ""
var _defs: RefCounted
var _label: Label
var _pop := 0.0
var _flash := 0.0
var _used_flash := 0.0
var _pulse := 0.0
var _last_kind := ""


## Shows what `car_id` holds in this gadget world.
func bind(world: Node, car_id: String) -> void:
	if _world != null and is_instance_valid(_world) and _world.is_connected("held_changed", _on_held):
		_world.disconnect("held_changed", _on_held)
	_world = world
	_car_id = car_id
	_defs = Defs.shared()
	if _world != null:
		_world.connect("held_changed", _on_held)
	_refresh()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP if interactive else Control.MOUSE_FILTER_IGNORE
	_label = Style.number("", "caption", T.WHITE)
	_label.add_theme_color_override("font_outline_color", Color(T.NEAR_BLACK, 0.8))
	_label.add_theme_constant_override("outline_size", 4)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_label)
	_layout()


func _exit_tree() -> void:
	if _world != null and is_instance_valid(_world) and _world.is_connected("held_changed", _on_held):
		_world.disconnect("held_changed", _on_held)


func button_dp() -> float:
	return maxf(BUTTON_DP, MIN_DP)


## The touch target in canvas units.
func button_rect() -> Rect2:
	var d := button_dp() * dp
	return Rect2(Vector2.ZERO, Vector2(d, d))


func _layout() -> void:
	if is_inside_tree():
		dp = UiScale.px_per_dp(get_viewport())
	var d := button_dp() * dp
	custom_minimum_size = Vector2(d, d + 18.0 * dp)
	size = custom_minimum_size
	if _label != null:
		_label.position = Vector2(0.0, d + 1.0 * dp)
		_label.scale = Vector2(dp, dp)
		_label.size = Vector2(d / dp, 16.0)


func _on_held(car_id: String, kind: String) -> void:
	if car_id != _car_id and not (car_id in ["player", "p1"] and _car_id in ["player", "p1"]):
		return
	if not kind.is_empty():
		_flash = 1.0
		_pop = 1.0 if not Fx.calm() else 0.0
	elif not _last_kind.is_empty():
		_used_flash = 1.0
	_last_kind = kind


func _input(event: InputEvent) -> void:
	if event is InputEventKey or event is InputEventMouseButton:
		input_kind = "keyboard"
	elif event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.5):
		input_kind = "gamepad"
	elif event is InputEventScreenTouch:
		input_kind = "touch"


func _process(delta: float) -> void:
	_pulse += delta
	_pop = maxf(_pop - delta / 0.24, 0.0)
	_flash = maxf(_flash - delta / 0.6, 0.0)
	_used_flash = maxf(_used_flash - delta / 0.4, 0.0)
	_layout()
	_refresh()
	queue_redraw()


func _refresh() -> void:
	if _world == null or not is_instance_valid(_world):
		shown_state = "empty"
		shown_kind = ""
		return
	if not bool(_world.get("enabled")):
		shown_state = "off"
		shown_kind = ""
		visible = false
		return
	visible = true
	shown_kind = str(_world.call("holds", _car_id))
	if shown_kind.is_empty():
		shown_state = "empty"
	else:
		shown_state = "blocked" if not str(_world.call("blocked_reason", _car_id)).is_empty() else "ready"
	if _label != null:
		_label.text = _defs.name_of(shown_kind) if not shown_kind.is_empty() else ""
	hint_text = _hint()


## The key or button that uses a gadget on the input the player is on ("" on touch).
func _hint() -> String:
	if input_kind == "touch":
		return ""
	for ev: InputEvent in InputMap.action_get_events(InputSetup.GADGET) if InputMap.has_action(InputSetup.GADGET) else []:
		if input_kind == "keyboard" and ev is InputEventKey:
			var k := ev as InputEventKey
			var code := k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
			# The label on the player's own layout (a headless display has no layout to ask).
			var label := code if DisplayServer.get_name() == "headless" else DisplayServer.keyboard_get_keycode_from_physical(code)
			return OS.get_keycode_string(label).to_upper()
		if input_kind == "gamepad" and ev is InputEventJoypadButton:
			return str(JOY_NAMES.get((ev as InputEventJoypadButton).button_index, "LB"))
	return OS.get_keycode_string(KEY_Q) if input_kind == "keyboard" else str(JOY_NAMES[JOY_BUTTON_LEFT_SHOULDER])


func _gui_input(event: InputEvent) -> void:
	if _world == null or not interactive:
		return
	var press := (event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed) \
			or (event is InputEventMouseButton and (event as InputEventMouseButton).pressed)
	if press and button_rect().has_point(event.position):
		_world.call("use", _car_id)
		accept_event()


# --- Drawing -------------------------------------------------------------------------

func _draw() -> void:
	if _world == null or shown_state == "off":
		return
	var d := button_dp() * dp
	var scale_up := 1.0 + 0.1 * sin(_pop * PI) if _pop > 0.0 else 1.0
	var r := d * 0.5 * scale_up
	var c := Vector2(d, d) * 0.5
	var role := str(_defs.raw(shown_kind).get("role", "defence")) if not shown_kind.is_empty() else ""
	var accent: Color = ROLE.get(role, WHITE)
	var held := shown_state in ["ready", "blocked"]
	draw_circle(c, r, Color(T.SURFACE_1, 0.78) if shown_state == "ready" else DARK)
	if held:
		var live := shown_state == "ready"
		draw_arc(c, r - 2.0 * dp, 0.0, TAU, 48, accent if live else Color(accent, 0.3), 3.0 * dp, true)
		_glyph(shown_kind, c, r * 0.5, WHITE if live else Color(WHITE, 0.4))
		if live and not Fx.calm():
			var breathe := 0.5 + 0.5 * sin(_pulse * 3.5)
			draw_arc(c, r + 2.0 * dp, 0.0, TAU, 48, Color(accent, 0.28 * breathe), 2.0 * dp, true)
	else:
		draw_arc(c, r - 2.0 * dp, 0.0, TAU, 48, Color(WHITE, 0.2), 2.0 * dp, true)
		# The empty slot: the gadget mark (a hexagon) drawn faintly.
		_hexagon(c, r * 0.36, Color(WHITE, 0.22), 2.0 * dp)
	if _flash > 0.0:
		draw_arc(c, r + (1.0 - _flash) * 9.0 * dp, 0.0, TAU, 48, Color(accent if accent != WHITE else TEAL, 0.9 * _flash), 3.0 * dp, true)
	if _used_flash > 0.0:
		draw_arc(c, r - 2.0 * dp, 0.0, TAU, 48, Color(WHITE, 0.8 * _used_flash), 3.0 * dp, true)
	# The key hint: a small pill at the top left.
	if not hint_text.is_empty() and held:
		var w := (HINT_DP + 4.0 * maxi(hint_text.length() - 1, 0)) * dp
		var box := Rect2(Vector2(-2.0 * dp, -2.0 * dp), Vector2(w, HINT_DP * dp))
		draw_rect(box, Color(T.NEAR_BLACK, 0.85), true)
		draw_rect(box, Color(WHITE, 0.4), false, 1.0 * dp)
		var font := get_theme_default_font()
		var fs := int(12.0 * dp)
		var tw := font.get_string_size(hint_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(font, box.position + Vector2((w - tw) * 0.5, HINT_DP * dp * 0.5 + fs * 0.35), hint_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, WHITE)


func _hexagon(c: Vector2, r: float, col: Color, width: float) -> void:
	var pts := PackedVector2Array()
	for i in 7:
		var a := TAU * i / 6.0 + PI / 6.0
		pts.append(c + Vector2(cos(a), sin(a)) * r)
	draw_polyline(pts, col, width, true)


## One drawn glyph per gadget, on a 2 unit grid scaled to radius g.
func _glyph(kind: String, c: Vector2, g: float, col: Color) -> void:
	var w := 2.2 * dp
	match kind:
		"cold_patch":
			# A frost flake: three crossing strokes with end ticks.
			for i in 3:
				var a := PI / 3.0 * i + PI / 2.0
				var v := Vector2(cos(a), sin(a)) * g
				draw_line(c - v, c + v, col, w, true)
				for e in [-1.0, 1.0]:
					var tip: Vector2 = c + v * e
					var side := Vector2(-v.y, v.x).normalized() * g * 0.22
					draw_line(tip - v.normalized() * g * 0.28 + side, tip, col, w * 0.8, true)
					draw_line(tip - v.normalized() * g * 0.28 - side, tip, col, w * 0.8, true)
		"magnet_mine":
			# A mine: a ring, a core and eight spikes.
			draw_arc(c, g * 0.62, 0.0, TAU, 28, col, w, true)
			draw_circle(c, g * 0.24, col)
			for i in 8:
				var a := TAU * i / 8.0
				var dir := Vector2(cos(a), sin(a))
				draw_line(c + dir * g * 0.74, c + dir * g * 1.02, col, w, true)
		"static_net":
			# A net: a diamond lattice.
			for i in range(-2, 3):
				var o := float(i) * g * 0.5
				draw_line(c + Vector2(o - g * 0.5, -g), c + Vector2(o + g * 0.5, g), col, w * 0.85, true)
				draw_line(c + Vector2(o + g * 0.5, -g), c + Vector2(o - g * 0.5, g), col, w * 0.85, true)
		"pulse_ram":
			# A shock: three arcs spreading from a point.
			draw_circle(c + Vector2(-g * 0.55, 0.0), g * 0.2, col)
			for i in 3:
				draw_arc(c + Vector2(-g * 0.55, 0.0), g * (0.55 + 0.42 * i), -0.9, 0.9, 14, col, w, true)
		"tow_line":
			# A hook and its line: a ring on a line with an arrow.
			draw_arc(c + Vector2(g * 0.5, 0.0), g * 0.42, 0.0, TAU, 20, col, w, true)
			draw_line(c + Vector2(-g, 0.0), c + Vector2(g * 0.08, 0.0), col, w, true)
			draw_polyline(PackedVector2Array([c + Vector2(-g * 0.4, -g * 0.34), c + Vector2(-g * 0.05, 0.0), c + Vector2(-g * 0.4, g * 0.34)]), col, w, true)
		"decoy":
			# Two cars from above: the real one solid, its copy dashed behind and beside.
			var body := Rect2(c + Vector2(-g * 0.55, -g * 0.8) + Vector2(g * 0.35, 0.0), Vector2(g * 0.8, g * 1.5))
			draw_rect(body, col, false, w)
			draw_line(body.position + Vector2(0.0, g * 0.4), body.position + Vector2(body.size.x, g * 0.4), col, w * 0.8, true)
			var ghost := Rect2(c + Vector2(-g * 0.95, -g * 0.6), Vector2(g * 0.8, g * 1.5))
			var dash := g * 0.3
			for side_i in 4:
				var y0 := ghost.position.y + dash * 2.0 * side_i
				draw_line(Vector2(ghost.position.x, y0), Vector2(ghost.position.x, minf(y0 + dash, ghost.end.y)), Color(col, 0.7), w * 0.9, true)
				draw_line(Vector2(ghost.end.x, y0), Vector2(ghost.end.x, minf(y0 + dash, ghost.end.y)), Color(col, 0.7), w * 0.9, true)
		"spare_cell":
			# A Charge cell with a plus.
			var cell := Rect2(c + Vector2(-g * 0.85, -g * 0.5), Vector2(g * 1.55, g))
			draw_rect(cell, col, false, w)
			draw_line(c + Vector2(g * 0.8, -g * 0.2), c + Vector2(g * 0.8, g * 0.2), col, w * 1.3, true)
			draw_line(c + Vector2(-g * 0.45, 0.0), c + Vector2(g * 0.25, 0.0), col, w, true)
			draw_line(c + Vector2(-g * 0.1, -g * 0.3), c + Vector2(-g * 0.1, g * 0.3), col, w, true)
		_:
			_hexagon(c, g * 0.8, col, w)
