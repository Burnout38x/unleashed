extends "res://games/unleashed/skills/kinds/base.gd"
## Late Apex (Wraith; passive, Movement): above 120 km/h the car brakes 15%
## harder (18 to 20.7 m/s² on a Blade; Rank III 20%); passing a car within 60 m
## of a braking point pays +0.25 cell (Rank III +0.35), once per car per zone.
## A braking point is where a press of half brake or more starts above 120 km/h.
## Counterplay: cover the inside into braking zones; nothing on fast sweepers
## (no heavy braking there, so no harder brakes and no zone).

var _fast := false
var _zone_open := false
var _zone_travelled := 0.0
var _braking := false
var _paid_in_zone := {}
var _along := {}
## Outbrake passes paid so far, for tests and the display.
var passes := 0


func detach() -> void:
	super.detach()
	CarApi.reset_rule(car, "brake_mult")
	_fast = false
	if fx() != null:
		fx().brake_bars(false)


func physics(delta: float) -> void:
	var speed: float = car.get("speed")
	var fast := speed > num("min_speed_kmh") / 3.6
	if fast != _fast:
		_fast = fast
		if fast:
			CarApi.set_rule(car, "brake_mult", num("brake_mult"))
		else:
			CarApi.reset_rule(car, "brake_mult")
	var brake: float = car.get("brake")
	var heavy := brake >= num("braking_point_brake")
	if heavy and fast and not _braking:
		# A new braking point: the pass window opens here.
		_zone_open = true
		_zone_travelled = 0.0
		_paid_in_zone.clear()
	_braking = heavy
	if fx() != null:
		fx().brake_bars(heavy and fast)
	if _zone_open:
		_zone_travelled += speed * delta
		if _zone_travelled > num("pass_window_m"):
			_zone_open = false
	for other: Node3D in others():
		var oid := CarApi.car_id(other)
		var f := frame_of(other)
		var prev: float = _along.get(oid, NAN)
		_along[oid] = f.x
		if is_nan(prev) or not _zone_open or _paid_in_zone.has(oid):
			continue
		# Passed: it went from ahead of the nose to behind it, close alongside.
		if prev > 0.0 and f.x <= 0.0 and prev - f.x < 20.0 and absf(f.y) < 8.0:
			_paid_in_zone[oid] = true
			passes += 1
			CarApi.add(car, num("pass_bonus"), "outbrake")
			if fx() != null:
				fx().popup("+Outbrake")


func zone_open() -> bool:
	return _zone_open
