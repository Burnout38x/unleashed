extends "res://games/unleashed/skills/kinds/base.gd"
## Slingshot (Zenith; triggered, Movement; 1 cell, 18 s): usable within 1.5 s
## of leaving a slipstream (or while still in one): +12 km/h at once and +8%
## top speed for 2.5 s (Rank III 3 s); not while boosting. Boost may follow; it
## then sets the top speed itself (the two never multiply).
## Counterplay: deny the draft; the glyph tell lets the car ahead block;
## useless when leading (no slipstream to leave).

var _since_slip := INF
var _left := 0.0
var _scaled := false
var _arc_from: Node3D = null


func _in_slip() -> bool:
	return CarApi.flag(car, "slipstreaming")


## Seconds since the car left a slipstream (0 while in one, INF if never).
func since_slipstream() -> float:
	return _since_slip


func blocked_reason() -> String:
	if CarApi.boosting(car):
		return "boosting"
	if _since_slip > num("window"):
		return "no_draft"
	return ""


func activate() -> void:
	# The tell has passed: the rule still holds (boosting in the tell wastes it).
	if CarApi.boosting(car):
		return
	var fwd: Vector3 = CarApi.flat_axes(car)[0]
	car.linear_velocity += fwd * num("kick_kmh") / 3.6
	_left = num("duration")
	active = true
	_arc_from = _car_ahead(40.0)
	if fx() != null:
		fx().arc(true, _arc_from)


func physics(delta: float) -> void:
	if _in_slip():
		_since_slip = 0.0
	else:
		_since_slip += delta
	if not active:
		return
	_left -= delta
	# Boost sets its own top speed; Slingshot's +8% waits under it.
	_scale(not CarApi.boosting(car) and _left > 0.0)
	if fx() != null:
		fx().arc(_left > 0.0, _arc_from)
	if _left <= 0.0001:
		_end()


func _scale(on: bool) -> void:
	if on == _scaled:
		return
	_scaled = on
	if on:
		CarApi.set_rule(car, "top_speed_mult", num("top_mult"))
	else:
		CarApi.reset_rule(car, "top_speed_mult")


func _end() -> void:
	active = false
	_left = 0.0
	_scale(false)
	if fx() != null:
		fx().arc(false, null)


func detach() -> void:
	if active:
		_end()
	super.detach()


func active_left() -> float:
	return _left if active else 0.0


func _car_ahead(max_m: float) -> Node3D:
	var best: Node3D = null
	var best_d := max_m
	for other: Node3D in others():
		var f := frame_of(other)
		if f.x > 0.0 and f.x < best_d and absf(f.y) < 6.0:
			best_d = f.x
			best = other
	return best


## Good chance: in the window, not boosting, a car ahead to pass, on a straight.
func chance(ctx: Dictionary) -> Dictionary:
	if not blocked_reason().is_empty() or not bool(ctx.get("straight", true)):
		return {"ok": false}
	var ahead := _car_ahead(40.0)
	if ahead == null:
		return {"ok": false}
	# Pull out first: use it once out of the draft (or about to be).
	if _in_slip() and absf(frame_of(ahead).y) < 1.5:
		return {"ok": false}
	return {"ok": true, "target": CarApi.car_id(ahead)}
