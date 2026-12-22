extends Node3D
## Draws one ghost: the car as a see through shape that has no collision, no shadow and no
## effect on anything. It fades out as the player's car comes close (within NEAR_M) so it is never
## in the way of the view of the road. Time is the seconds into the lap; set by ghost_session.gd.

const Data := preload("res://games/unleashed/ghost/ghost_data.gd")
const CarModel := preload("res://games/unleashed/race/car_model.gd")
const NEAR_M := 5.0
const FAR_M := 14.0
const ALPHA_NEAR := 0.0
const ALPHA_FAR := 0.38

var recording: Dictionary = {}
var tint := Color(0.12, 0.88, 0.81)
var label := ""
var _material: StandardMaterial3D
var _alpha := ALPHA_FAR


func _ready() -> void:
	name = "Ghost_" + label.replace(" ", "_")
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_material.albedo_color = Color(tint, ALPHA_FAR)
	var holder := CarModel.build(self, str(recording.get("car", "blade")), 0.0, false, "camera")
	if holder == null:
		var box := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(1.9, 1.0, 4.2)
		box.mesh = mesh
		box.position = Vector3(0, 0.5, 0)
		add_child(box)
		holder = box
	for m: Node in holder.find_children("*", "MeshInstance3D", true, false) + ([holder] if holder is MeshInstance3D else []):
		var mi := m as MeshInstance3D
		mi.material_override = _material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Nothing to collide with: no body, no area, and no collision shapes copied from the car's model.
	for c: Node in find_children("*", "CollisionObject3D", true, false):
		c.queue_free()


func show_at(t: float, player_pos: Variant = null) -> void:
	var pose := Data.pose_at(recording, t)
	global_transform = Transform3D(pose["basis"], pose["pos"])
	var a := ALPHA_FAR
	if player_pos is Vector3:
		var d: float = (pose["pos"] as Vector3).distance_to(player_pos)
		a = lerpf(ALPHA_NEAR, ALPHA_FAR, smoothstep(NEAR_M, FAR_M, d))
	_alpha = a
	if _material != null:
		_material.albedo_color = Color(tint, a)
	visible = a > 0.01


func alpha() -> float:
	return _alpha
