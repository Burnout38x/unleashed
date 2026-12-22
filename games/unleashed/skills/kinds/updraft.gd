extends "res://games/unleashed/skills/kinds/base.gd"
## Updraft (Halo; triggered, Movement; 1 cell, 15 s, Rank III 12 s): the pads
## surge, lifting the car 2.5 m for 1.2 s at its current speed with 40% of its
## steering. It clears cars, ground gadgets (Cold Patch, laid mines), kerbs and
## the place's one marked Updraft gap.
## Counterplay: Static Net and Pulse Ram still hit it; nothing takes down or is
## taken down in the air; the landing spot shows a white ring 0.4 s early so a
## rival can sit on it; disabled under roofs.

const GRAVITY := 9.8
## Seconds to rise to full height, and to come down at the end.
const RISE := 0.25
const FALL := 0.3
## Sideways grip the 40% steering is a share of (g), when the car has no air steering of its own.
const AIR_STEER_G := 1.5

var _t := 0.0
var _ground_y := 0.0
var _ride := 0.0
## Where the car will land, and whether the white ring shows (the last 0.4 s).
var landing_point := Vector3.ZERO
var ring_shown := false
## Highest the car rose above its ride height in the last Updraft (m), for tests.
var peak_lift := 0.0


func blocked_reason() -> String:
	if under_roof():
		return "roof"
	return ""


func under_roof() -> bool:
	return wall_distance(car.global_position, Vector3.UP, num("roof_check")) < INF


func activate() -> void:
	active = true
	_t = 0.0
	peak_lift = 0.0
	_ride = float(car.call("ride_height")) if car.has_method("ride_height") else 0.5
	_ground_y = _ground_below(car.global_position.y - _ride)
	CarApi.ghost(car, num("duration"))
	if fx() != null:
		fx().pads_flare(true)


func physics(delta: float) -> void:
	if not active:
		return
	_t += delta
	var dur := num("duration")
	var lift := num("lift")
	var h := lift
	if _t < RISE:
		h = lift * smoothstep(0.0, RISE, _t)
	elif _t > dur - FALL:
		h = lift * (1.0 - smoothstep(dur - FALL, dur, _t))
	var want_y := _ground_y + _ride + h
	var v := car.linear_velocity
	# Height held by a stiff follow plus the gravity this step will add (the car pulls air_gravity g in the air).
	var air_g: float = float(car.get("air_gravity")) if "air_gravity" in car else 1.4
	v.y = (want_y - car.global_position.y) * 12.0 + GRAVITY * air_g * delta
	# 40% steering in the air (the car has no air steering of its own):
	# turn the path and the nose together at 40% of a 1.5 g turn.
	var flat := Vector3(v.x, 0.0, v.z)
	var speed := flat.length()
	if speed > 2.0:
		var steer: float = car.get("steer")
		var rate := steer * num("steer_mult") * AIR_STEER_G * GRAVITY / speed
		flat = flat.rotated(Vector3.UP, rate * delta)
		v.x = flat.x
		v.z = flat.z
		var av := car.angular_velocity
		av.y = rate
		car.angular_velocity = av
	car.linear_velocity = v
	peak_lift = maxf(peak_lift, car.global_position.y - (_ground_y + _ride))
	var left := dur - _t
	landing_point = car.global_position + Vector3(v.x, 0.0, v.z) * maxf(left, 0.0)
	landing_point.y = _ground_y
	var show := left <= num("ring_lead") + 0.0001 and left > 0.0
	if show != ring_shown:
		ring_shown = show
		if fx() != null:
			fx().ring(show, landing_point)
	elif show and fx() != null:
		fx().ring(true, landing_point)
	if _t >= dur - 0.0001:
		_end()


func detach() -> void:
	if active:
		_end()
	super.detach()


func _end() -> void:
	active = false
	ring_shown = false
	if fx() != null:
		fx().ring(false, landing_point)
		fx().pads_flare(false)


func _ground_below(fallback: float) -> float:
	var from := car.global_position
	var space := car.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 6.0, 1, [car.get_rid()])
	var hit := space.intersect_ray(q)
	return float(hit["position"].y) if not hit.is_empty() else fallback


func active_left() -> float:
	return maxf(num("duration") - _t, 0.0) if active else 0.0


func untouchable() -> bool:
	return active


## In the air it clears ground gadgets; Static Net and Pulse Ram still hit it.
func immune_to(kind: String) -> bool:
	return active and kind in (def.get("clears", []) as Array)


func chance(ctx: Dictionary) -> Dictionary:
	if under_roof():
		return {"ok": false}
	if bool(ctx.get("updraft_gap", false)):
		return {"ok": true, "essential": true}
	var axes := CarApi.flat_axes(car)
	for h: Dictionary in ctx.get("hazards", []):
		if not (String(h.get("kind", "")) in (def.get("clears", []) as Array)):
			continue
		var off: Vector3 = (h.get("position", Vector3.ZERO) as Vector3) - car.global_position
		var along := off.dot(axes[0])
		var speed: float = car.get("speed")
		# Lift so the hazard passes under the middle of the flight.
		var reach := speed * (tell_and_rise())
		if along > reach and along < reach + speed * 0.6 and absf(off.dot(axes[1])) < 3.0:
			return {"ok": true, "essential": true}
	return {"ok": false}


func tell_and_rise() -> float:
	return runner.defs.tell_time() + RISE
