extends RefCounted
## Motion (DESIGN.md section 7A): one easing family (cubic, fast out and slow
## in), menu transitions 180 to 280 ms, press feedback within 50 ms, nothing
## pops in without a transition. Every animated interface change goes through
## these helpers so the timings stay in one place.

const T := preload("res://games/unleashed/style/tokens.gd")


## A tween on node in the house curve. ease: Tween.EASE_OUT to enter,
## EASE_IN to leave, EASE_IN_OUT to move.
static func tween(node: Node, curve_ease: Tween.EaseType = Tween.EASE_OUT) -> Tween:
	var tw := node.create_tween()
	tw.set_trans(T.EASE_TRANS)
	tw.set_ease(curve_ease)
	return tw


## Press feedback: the control sinks to 97% the frame it is pressed (well
## inside 50 ms) and springs back on release. The style's pressed state
## changes at the same moment.
static func add_press_feedback(control: Control) -> void:
	if control.has_meta("style_press"):
		return
	control.set_meta("style_press", true)
	var centre := func() -> void: control.pivot_offset = control.size * 0.5
	control.resized.connect(centre)
	centre.call()
	if control is BaseButton:
		var b := control as BaseButton
		b.button_down.connect(func() -> void: _scale_to(control, T.PRESS_SCALE, T.FEEDBACK))
		b.button_up.connect(func() -> void: _scale_to(control, 1.0, T.FAST))


static func _scale_to(control: Control, s: float, seconds: float) -> void:
	if not control.is_inside_tree():
		return
	var tw := tween(control, Tween.EASE_OUT)
	tw.tween_property(control, "scale", Vector2(s, s), seconds)


## Fade and rise a control into place (screens, cards, toasts).
static func enter(control: Control, rise: float = T.S4, seconds: float = T.SCREEN, delay: float = 0.0) -> Tween:
	var target := control.position
	control.modulate.a = 0.0
	control.position = target + Vector2(0, rise)
	var tw := tween(control, Tween.EASE_OUT).set_parallel(true)
	tw.tween_property(control, "modulate:a", 1.0, seconds).set_delay(delay)
	tw.tween_property(control, "position", target, seconds).set_delay(delay)
	return tw


## Fade a control out (and optionally free it after).
static func leave(control: Control, seconds: float = T.FAST, free_after: bool = false) -> Tween:
	var tw := tween(control, Tween.EASE_IN)
	tw.tween_property(control, "modulate:a", 0.0, seconds)
	if free_after:
		tw.tween_callback(control.queue_free)
	return tw


## Staggered entrance for a list of controls (at most 6 steps of 30 ms, so a
## long list still lands inside the 280 ms budget).
static func stagger(controls: Array, seconds: float = T.BASE) -> void:
	var i := 0
	for c: Control in controls:
		var delay := minf(i, 6) * 0.03
		var tw := tween(c, Tween.EASE_OUT)
		c.modulate.a = 0.0
		tw.tween_property(c, "modulate:a", 1.0, seconds).set_delay(delay)
		i += 1


## Sample the house curve at t in 0..1 (for drawing it in the showcase).
static func curve(t: float, curve_ease: Tween.EaseType = Tween.EASE_OUT) -> float:
	return Tween.interpolate_value(0.0, 1.0, t, 1.0, T.EASE_TRANS, curve_ease)
