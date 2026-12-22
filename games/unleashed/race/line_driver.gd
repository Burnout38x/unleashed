extends RefCounted
## Drives a car.gd car round any track through the Track API and the car's
## public controls (throttle, brake, steer with input_enabled = false): pure
## pursuit of the racing line at a share of the speed profile. Used by the race
## demo's autoplay and by race_test.gd; not an opponent.

var track: Node3D
var car: RigidBody3D
## Share of the speed profile to aim for.
var pace := 0.95
var _s := -1.0


func _init(track_node: Node3D, car_node: RigidBody3D) -> void:
	track = track_node
	car = car_node


func release() -> void:
	car.set("input_enabled", true)
	car.set("throttle", 0.0)
	car.set("brake", 0.0)
	car.set("steer", 0.0)


func drive(_delta: float) -> void:
	car.set("input_enabled", false)
	car.set("handbrake", false)
	car.set("boosting", false)
	var pos := car.global_position
	_s = track.call("nearest_s", pos, _s)
	var v := car.linear_velocity
	var speed := Vector2(v.x, v.z).length()
	var look := clampf(8.0 + speed * 0.4, 10.0, 28.0)
	var target: Vector3 = track.call("race_point_at", _s + look)
	var fwd := -car.global_transform.basis.z
	fwd.y = 0.0
	var to := target - pos
	to.y = 0.0
	var angle := fwd.normalized().signed_angle_to(to.normalized(), Vector3.UP)
	car.set("steer", clampf(angle * 2.5, -1.0, 1.0))
	var want := 999.0
	var d := 0.0
	while d < 120.0:
		var reach_speed := float(track.call("speed_at", _s + d)) * pace
		# Speed allowed now so that braking at 12 m/s² meets the speed d metres on.
		want = minf(want, sqrt(reach_speed * reach_speed + 2.0 * 12.0 * d))
		d += 6.0
	if speed < want - 1.0:
		car.set("throttle", 1.0)
		car.set("brake", 0.0)
	elif speed > want + 2.0:
		car.set("throttle", 0.0)
		car.set("brake", clampf((speed - want) / 8.0, 0.2, 1.0))
	else:
		car.set("throttle", 0.4)
		car.set("brake", 0.0)
