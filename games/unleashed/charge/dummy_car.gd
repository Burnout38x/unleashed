extends AnimatableBody3D
## A stand-in "other car" for Charge tests and the Charge demo: a box the size
## of a Blade that moves at a set velocity (or wherever code puts it). It has
## the minimal other car interface traffic.gd reads: a position, `velocity`
## and `car_id`. Real opponents (ai/) replace it.

const Traffic := preload("res://games/unleashed/charge/traffic.gd")
## Physics layer of cars (the same as scripts/car.gd's CAR_LAYER).
const CAR_LAYER := 2
const SIZE := Vector3(1.9, 1.1, 4.2)

@export var car_id := "dummy"
## Velocity it moves at each step (m/s). Kept in sync if code moves it.
@export var velocity := Vector3.ZERO
## False to hold it still (code may still place it).
var moving := true
var half_width := SIZE.x * 0.5
var half_length := SIZE.z * 0.5
var ghosted := false


func _ready() -> void:
	collision_layer = CAR_LAYER
	collision_mask = 0
	sync_to_physics = false
	add_to_group(Traffic.OTHER_CARS)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = SIZE
	shape.shape = box
	shape.position = Vector3(0.0, SIZE.y * 0.5 + 0.15, 0.0)
	add_child(shape)
	var mesh := MeshInstance3D.new()
	var cube := BoxMesh.new()
	cube.size = SIZE
	mesh.mesh = cube
	mesh.position = shape.position
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.3, 0.25)
	mesh.material_override = mat
	add_child(mesh)


func _physics_process(delta: float) -> void:
	if moving and velocity.length() > 0.0:
		global_position += velocity * delta
		var flat := Vector3(velocity.x, 0.0, velocity.z)
		if flat.length() > 0.5:
			global_basis = Basis.looking_at(flat.normalized(), Vector3.UP)
