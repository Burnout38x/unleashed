extends Node3D
## A stand in for a car's state (the fields driver/driver.gd reads from scripts/car.gd),
## for the driver's own test, captures and fitting views. Set the numbers, then call
## advance(delta) each step: the velocity changes by `accel` (car local, x right, z back).

signal impacted(strength: float)

var steer_angle := 0.0
var slide_angle := 0.0
var unleashed := false
var linear_velocity := Vector3.ZERO
var accel := Vector3.ZERO


func advance(delta: float) -> void:
	linear_velocity += global_transform.basis * accel * delta


func hit(strength: float) -> void:
	impacted.emit(strength)
