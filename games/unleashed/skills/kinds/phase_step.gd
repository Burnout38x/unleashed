extends "res://games/unleashed/skills/kinds/base.gd"
## Phase Step (Mantis; triggered, Movement; 1 cell, 12 s, Rank III 10 s):
## sidesteps 4 m in 0.25 s toward the steer (left when straight) and is ghosted
## for 0.4 s: no contact with cars or gadgets; walls stay solid.
## Counterplay: while ghosted it can neither take down nor be taken down, so it
## only escapes; a step into a wall is wasted; a Magnet Mine already stuck stays.

var _step_left := 0.0
var _ghost_left := 0.0
var _side := Vector3.ZERO
var _base_lateral := 0.0
var _restore := false
var _fwd := Vector3.FORWARD
var _base_forward := 0.0
var _yaw_rate := 0.0
## Where the last step started (the afterimage), and which way it went (+1 left, -1 right).
var start_position := Vector3.ZERO
var direction := 0
## Sideways distance the last step covered beyond the car's own drift (m, toward `direction`).
var step_offset := 0.0


func activate() -> void:
	var steer: float = car.get("steer")
	direction = -1 if steer < -0.1 else 1
	var axes := CarApi.flat_axes(car)
	# Steer +1 is left; the car's right is axes[1].
	_side = -axes[1] * float(direction)
	start_position = car.global_position
	_base_lateral = car.linear_velocity.dot(_side)
	_fwd = axes[0]
	_base_forward = car.linear_velocity.dot(_fwd)
	_yaw_rate = car.angular_velocity.y
	_step_left = num("step_time")
	_ghost_left = num("ghost_time")
	active = true
	CarApi.ghost(car, num("ghost_time"))
	if fx() != null:
		fx().afterimage(car.global_transform)
		fx().translucent(true)


func physics(delta: float) -> void:
	if not active:
		return
	if _step_left > 0.0001:
		# A pure sidestep: hold the sideways speed that covers 4 m in 0.25 s, and the
		# forward speed and turn rate the car had (the tyres would otherwise turn
		# the sideways shove into yaw and forward push).
		var speed := num("distance") / num("step_time")
		var v := car.linear_velocity
		v += _side * (_base_lateral + speed - v.dot(_side))
		v += _fwd * (_base_forward - v.dot(_fwd))
		car.linear_velocity = v
		var av := car.angular_velocity
		av.y = _yaw_rate
		car.angular_velocity = av
		_step_left -= delta
		_restore = _step_left <= 0.0001
	elif _restore:
		# The step is over: give back the sideways speed it had before.
		_restore = false
		step_offset = (car.global_position - start_position).dot(_side) - _base_lateral * num("step_time")
		_step_left = 0.0
		var v := car.linear_velocity
		car.linear_velocity = v + _side * (_base_lateral - v.dot(_side))
	_ghost_left -= delta
	if _ghost_left <= 0.0001 and _step_left <= 0.0001 and not _restore:
		active = false
		if fx() != null:
			fx().translucent(false)


func detach() -> void:
	super.detach()
	_step_left = 0.0
	_ghost_left = 0.0
	if fx() != null:
		fx().translucent(false)


func active_left() -> float:
	return maxf(_ghost_left, _step_left) if active else 0.0


func untouchable() -> bool:
	return active and _ghost_left > 0.0


## Ghosted: mines, nets and other cars pass through; a stuck Magnet Mine stays stuck.
func immune_to(kind: String) -> bool:
	return untouchable() and kind != "magnet_mine_stuck"


func chance(ctx: Dictionary) -> Dictionary:
	var threat := false
	for other: Node3D in others():
		if CarApi.is_ghosted(other):
			continue
		var f := frame_of(other)
		var rel := CarApi.velocity(other) - car.linear_velocity
		var to_me := -Vector2(f.x, f.y).normalized()
		var axes := CarApi.flat_axes(car)
		var closing := Vector2(rel.dot(axes[0]), -rel.dot(axes[1])).dot(to_me)
		# A rammer closing fast from the side or behind within 8 m.
		if Vector2(f.x, f.y).length() < 8.0 and closing > 4.0 and f.x < 3.0:
			threat = true
	for h: Dictionary in ctx.get("hazards", []):
		var p: Vector3 = h.get("position", Vector3.ZERO)
		var axes := CarApi.flat_axes(car)
		var off := p - car.global_position
		var along := off.dot(axes[0])
		if along > 0.0 and along < 25.0 and absf(off.dot(axes[1])) < 2.5:
			threat = true
	if not threat:
		return {"ok": false}
	# Do not step into a wall.
	var steer: float = car.get("steer")
	var side: Vector3 = -CarApi.flat_axes(car)[1] * (-1.0 if steer < -0.1 else 1.0)
	if wall_distance(car.global_position, side, num("distance") + 1.0) < INF:
		return {"ok": false}
	return {"ok": true, "essential": true}
