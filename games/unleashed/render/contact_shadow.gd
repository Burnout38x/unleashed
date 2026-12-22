extends RefCounted
## Contact shadows under cars and props, the cheap way: a soft dark patch on
## the ground (contact_shadow.gdshader), one draw call each. Ambient occlusion
## (SSAO) adds the fine contact on desktop; on phones this is all there is,
## so every tier keeps it under cars (profile ao.contact_blobs).
##
##   ContactShadow.attach(car, Vector3(2.0, 0.0, 4.4), 0.6)   # footprint in metres
##
## The patch rides with the car's yaw, sits just above the ground at the
## car's feet, and is a child named "ContactShadow" so it is easy to find.

const SHADER := "res://games/unleashed/render/contact_shadow.gdshader"


static func attach(owner: Node3D, footprint: Vector3, strength: float = 0.6, lift: float = 0.03) -> MeshInstance3D:
	var old := owner.get_node_or_null("ContactShadow")
	if old != null:
		old.free()
	var m := MeshInstance3D.new()
	m.name = "ContactShadow"
	var q := QuadMesh.new()
	# a little bigger than the body so the falloff reaches past its edges
	q.size = Vector2(footprint.x * 1.25, footprint.z * 1.18)
	q.orientation = PlaneMesh.FACE_Y
	m.mesh = q
	var mat := ShaderMaterial.new()
	mat.shader = load(SHADER)
	mat.set_shader_parameter("strength", strength)
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.position = Vector3(0, lift, 0)
	owner.add_child(m)
	return m


## Footprint of a node's meshes (x width, z length), for attach().
static func footprint_of(node: Node3D) -> Vector3:
	var box := AABB()
	var first := true
	for mi: Node in node.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.name == "ContactShadow" or m.mesh == null:
			continue
		var b := (node.global_transform.affine_inverse() * m.global_transform) * m.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box.size if not first else Vector3(2.0, 1.2, 4.4)
