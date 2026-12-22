extends Control
## The on screen Skill button (DESIGN.md sections 4B and 8): a 64 dp round
## button for the car's one triggered skill, with a white ring when ready, a
## closing ring through the cooldown, dimmed without enough Charge, lit while
## the effect runs, and grey while Unleash locks it. Passive skills show as
## small badges beside it (not buttons). Drawn with plain shapes in token
## colours, its name in the game's text face. Touch presses the runner
## directly. Used by the skills demo and skill_test; the race display draws
## its own Skill ring (ui/race_hud.gd) and the touch controls their own button.
##
##   var slot := preload("res://games/unleashed/ui/skill_slot.gd").new()
##   hud.add_child(slot); slot.bind(runner); slot.position = ...
## Sizes are in dp (race/ui_scale.gd); never below 48 dp.

const UiScale := preload("res://games/unleashed/race/ui_scale.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const Style := preload("res://games/unleashed/style/style.gd")

## Button diameter (dp) and the smallest any touch target may be.
const BUTTON_DP := 64.0
const MIN_DP := 48.0
const BADGE_DP := 22.0
const WHITE := T.WHITE
const EMBER := T.EMBER
const TEAL := T.TEAL
const DARK := Color(T.NEAR_BLACK, 0.55)

## What the button shows now: "none", "off", "ready", "cooldown", "no_charge", "tell", "active", "locked", "blocked".
var shown_state := "none"
## Canvas units per dp (set from the viewport; tests may set it).
var dp := 1.0

var _runner: Node = null
var _pulse := 0.0
var _label: Label


func bind(runner: Node) -> void:
	_runner = runner
	_refresh()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	# The game's text face at the 12 dp caption size, on the button's dark ground.
	_label = Style.number("", "caption", T.WHITE)
	_label.add_theme_color_override("font_outline_color", Color(T.NEAR_BLACK, 0.8))
	_label.add_theme_constant_override("outline_size", 4)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_label)
	_layout()


## Diameter of the button in dp (at least 48).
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
	custom_minimum_size = Vector2(d + (BADGE_DP + 6.0) * 2.0 * dp, d + 18.0 * dp)
	size = custom_minimum_size
	if _label != null:
		_label.position = Vector2(0.0, d + 1.0 * dp)
		_label.scale = Vector2(dp, dp)
		_label.size = Vector2(d / dp, 16.0)


func _process(delta: float) -> void:
	_pulse += delta
	_layout()
	_refresh()
	queue_redraw()


func _refresh() -> void:
	if _runner == null or not is_instance_valid(_runner):
		shown_state = "none"
		visible = false
		return
	shown_state = _runner.state()
	# Shown only on cars with a triggered skill or at least one passive.
	visible = not _runner.get("kinds").is_empty()
	if _label != null:
		var tid: String = _runner.triggered_id()
		_label.text = String(_runner.defs.raw(tid).get("name", "")) if not tid.is_empty() else ""


func _gui_input(event: InputEvent) -> void:
	if _runner == null:
		return
	var press := (event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed) \
			or (event is InputEventMouseButton and (event as InputEventMouseButton).pressed)
	if press and button_rect().has_point(event.position) and not _runner.triggered_id().is_empty():
		_runner.press()
		accept_event()


func _draw() -> void:
	if _runner == null:
		return
	var d := button_dp() * dp
	var c := Vector2(d, d) * 0.5
	var r := d * 0.5
	var has_button: bool = not _runner.triggered_id().is_empty()
	if has_button:
		var fill := DARK
		var ring := Color(T.WHITE, 0.25)
		var ring_frac := 1.0
		var glyph := WHITE
		match shown_state:
			"ready":
				ring = WHITE
				fill = Color(T.SURFACE_1, 0.75)
			"cooldown":
				ring = WHITE
				ring_frac = 1.0 - float(_runner.cooldown_fraction())
				glyph = Color(T.WHITE, 0.45)
			"no_charge", "blocked":
				ring = Color(T.WHITE, 0.25)
				glyph = Color(T.WHITE, 0.3)
			"tell", "active":
				fill = Color(T.WHITE, 0.85)
				ring = TEAL
				glyph = T.NEAR_BLACK
			"locked", "off":
				fill = Color(T.SURFACE_3, 0.5)
				glyph = Color(T.WHITE, 0.2)
		draw_circle(c, r, fill)
		draw_arc(c, r - 2.0 * dp, -PI * 0.5, -PI * 0.5 + TAU * ring_frac, 48, ring, 3.0 * dp, true)
		# The skill glyph: a diamond.
		var g := r * 0.38
		draw_colored_polygon(PackedVector2Array([c + Vector2(0, -g), c + Vector2(g, 0), c + Vector2(0, g), c + Vector2(-g, 0)]), glyph)
		if shown_state == "ready":
			var pulse := 0.5 + 0.5 * sin(_pulse * 4.0)
			draw_arc(c, r + 2.0 * dp, 0.0, TAU, 48, Color(T.WHITE, 0.25 * pulse), 2.0 * dp, true)
		if shown_state == "no_charge":
			# One empty cell under the glyph: it needs a full cell.
			draw_rect(Rect2(c + Vector2(-g, g * 1.4), Vector2(g * 2.0, 4.0 * dp)), Color(EMBER, 0.6), false, 1.5 * dp)
		if shown_state == "locked":
			draw_line(c + Vector2(-r * 0.5, r * 0.5), c + Vector2(r * 0.5, -r * 0.5), Color(T.WHITE, 0.5), 2.0 * dp)
	# Passive badges: small ember dots (not buttons).
	var i := 0
	for id: String in _runner.passive_ids():
		var bc := Vector2(d + (BADGE_DP * 0.5 + 6.0) * dp + i * (BADGE_DP + 4.0) * dp, BADGE_DP * 0.5 * dp)
		var on: bool = shown_state != "off" and _runner.get("mode") != "off"
		draw_circle(bc, BADGE_DP * 0.5 * dp, Color(EMBER, 0.9) if on else Color(T.SURFACE_3, 0.6))
		draw_arc(bc, BADGE_DP * 0.5 * dp, 0.0, TAU, 24, WHITE if on else Color(T.WHITE, 0.3), 1.5 * dp, true)
		i += 1
