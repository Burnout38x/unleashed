extends Node3D
## A car's sun shadow where no real-time shadow is drawn (the phone tiers):
## a soft patch cast from the car away from the sun, as long as the low sun
## makes it, on the ground under the car. Same shader as the contact shadow
## (contact_shadow.gdshader). It follows its car's position and yaw and the
## sun's direction, hides when the sun's shadows are off (shadow_opacity 0)
## and when the sun draws real shadows itself (desktop).
##
##   var cs := CarShadow.new()
##   cs.setup(car, sun, Vector3(2.0, 1.3, 4.4), ride_height)
##   car.get_parent().add_child(cs)

const SHADER := "res://games/unleashed/render/contact_shadow.gdshader"
## the longest the shadow gets (very low sun)
const MAX_LENGTH := 9.0

var car: Node3D
var sun: DirectionalLight3D
var size := Vector3(2.0, 1.3, 4.4)
var ground_drop := 0.6
var _quad: MeshInstance3D


func setup(p_car: Node3D, p_sun: DirectionalLight3D, p_size: Vector3, p_ground_drop: float) -> void:
	car = p_car
	sun = p_sun
	size = p_size
	ground_drop = p_ground_drop
	name = "CarSunShadow"
	top_level = true
	_quad = MeshInstance3D.new()
	_quad.name = "Patch"
	var q := QuadMesh.new()
	q.orientation = PlaneMesh.FACE_Y
	q.size = Vector2(1, 1)
	_quad.mesh = q
	var mat := ShaderMaterial.new()
	mat.shader = load(SHADER)
	mat.set_shader_parameter("strength", 0.55)
	mat.set_shader_parameter("core", 0.2)
	_quad.material_override = mat
	_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_quad)


func _process(_delta: float) -> void:
	if car == null or not is_instance_valid(car) or sun == null or not is_instance_valid(sun):
		visible = false
		return
	visible = sun.visible and sun.shadow_opacity > 0.0 and not sun.shadow_enabled
	if not visible:
		return
	# towards the sun: the light shines along its -Z
	var to_sun := sun.global_basis.z.normalized()
	var flat := Vector3(to_sun.x, 0.0, to_sun.z)
	if flat.length() < 0.01:
		flat = Vector3(0, 0, 1)
	flat = flat.normalized()
	var elev := maxf(asin(clampf(to_sun.y, -1.0, 1.0)), 0.05)
	var length := minf(size.y / tan(elev), MAX_LENGTH)
	# the car's footprint seen along the shadow's direction
	var fwd := -car.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3(0, 0, -1)
	var across := absf(fwd.cross(Vector3.UP).normalized().dot(flat))
	var width := lerpf(size.x, size.z, 1.0 - across)
	var reach := lerpf(size.z, size.x, 1.0 - across) * 0.5 + length
	var foot := car.global_position - Vector3(0, ground_drop - 0.04, 0)
	global_transform = Transform3D(Basis.looking_at(flat, Vector3.UP), foot - flat * (reach * 0.5 - size.z * 0.2))
	_quad.scale = Vector3(width * 1.1, 1.0, reach)
