extends Node3D
## What makes hovering visible without art: a stand-in Skiff hull (flat
## teardrop under a glass canopy, nose light blade, ember tail slit), four pad
## pods with white rings underneath, a small light under each pad, a pool of
## light and a dust or spray ring on the ground that grow and fade with height,
## and two thrusters whose plumes follow acceleration and steering.
## Everything is driven by the car's hover pads (hover/hover_pads.gd); this node
## only draws. Add it with HoverKit.add_feel(car).
##
## STAND-IN LOOK (leftover for S12): the hull, canopy, light blade, tail slit and
## pod bodies are primitive meshes, allowed only until S12 delivers the four
## hover models (owner's rule: no car in a reachable race is drawn from boxes or
## cylinders). They are all built in _build_stand_in_look(), behind
## use_stand_in_look. When a real hover model is attached to the car, set
##   feel.use_stand_in_look = false      (before add_child; one line)
## and the effects (pad rings, pad lights, light pool, dust ring, plumes) stay.

const HoverPads := preload("res://games/unleashed/hover/hover_pads.gd")

const WHITE := Color(1.0, 1.0, 1.0)
const EMBER := Color(1.0, 0.42, 0.12)
const TEAL := Color(0.35, 0.9, 1.0)
## Pad light energy at full glow, and its reach (m).
const PAD_LIGHT_ENERGY := 2.2
const PAD_LIGHT_RANGE := 2.6

var car: RigidBody3D
var pads: HoverPads
## Draw the primitive stand-in hull and pod bodies, and hide the car's own model.
## S12 turns this off once a real hover model is on the car.
var use_stand_in_look := true

var _pods: Array[Node3D] = []
var _rings: Array[StandardMaterial3D] = []
var _lights: Array[OmniLight3D] = []
var _pool: MeshInstance3D
var _pool_mat: StandardMaterial3D
var _dust: MeshInstance3D
var _dust_mat: StandardMaterial3D
var _plumes: Array[MeshInstance3D] = []
var _plume_mat: StandardMaterial3D
var _nozzles: Array[Vector3] = []


func _ready() -> void:
	if car == null:
		car = get_parent() as RigidBody3D
	pads = car.get("pads") as HoverPads
	_build()
	if use_stand_in_look:
		_build_stand_in_look()


func _mat(colour: Color, metal: float, rough: float, emit: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.metallic = metal
	m.roughness = rough
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = colour
		m.emission_energy_multiplier = emit
	return m


func _mesh(mesh: Mesh, mat: Material, pos: Vector3, scale_by: Vector3 = Vector3.ONE, parent: Node3D = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.scale = scale_by
	parent.add_child(mi)
	return mi


func _build() -> void:
	# The pads, and the hull underside, are at the car origin's height.
	var face := 0.0
	# Pad anchors with rings and lights (effects; the pod bodies are stand-in look).
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.2
	ring_mesh.outer_radius = 0.3
	var tw := float(car.get("half_track_width")) + 0.2
	var wb := float(car.get("half_wheelbase"))
	for p in [Vector3(-tw, 0.0, -wb), Vector3(tw, 0.0, -wb), Vector3(-tw, 0.0, wb), Vector3(tw, 0.0, wb)]:
		var pod := Node3D.new()
		pod.position = Vector3(p.x, face + 0.15, p.z)
		add_child(pod)
		var rm := _mat(WHITE, 0.0, 0.4, 3.0)
		_mesh(ring_mesh, rm, Vector3(0.0, -0.14, 0.0), Vector3(1.0, 0.5, 1.0), pod)
		var light := OmniLight3D.new()
		light.position = Vector3(0.0, -0.3, 0.0)
		light.omni_range = PAD_LIGHT_RANGE
		light.light_color = WHITE
		light.shadow_enabled = false
		pod.add_child(light)
		_pods.append(pod)
		_rings.append(rm)
		_lights.append(light)
	# Ground pool of light (the static Low tier version) and the dust or spray ring.
	var pool_mesh := PlaneMesh.new()
	pool_mesh.size = Vector2(3.4, 5.6)
	_pool_mat = StandardMaterial3D.new()
	_pool_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_pool_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_pool_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_pool_mat.albedo_texture = _radial_texture()
	_pool_mat.albedo_color = Color(1, 1, 1, 0.5)
	_pool = _mesh(pool_mesh, _pool_mat, Vector3.ZERO)
	_pool.top_level = true
	_pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var dust_mesh := TorusMesh.new()
	dust_mesh.inner_radius = 0.82
	dust_mesh.outer_radius = 1.0
	dust_mesh.rings = 48
	_dust_mat = StandardMaterial3D.new()
	_dust_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_dust_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_dust_mat.albedo_color = Color(0.85, 0.82, 0.76, 0.3)
	_dust = _mesh(dust_mesh, _dust_mat, Vector3.ZERO)
	_dust.top_level = true
	_dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Thrusters: two plumes at the tail.
	var cone := CylinderMesh.new()
	cone.top_radius = 0.16
	cone.bottom_radius = 0.0
	cone.height = 1.0
	_plume_mat = _mat(TEAL, 0.0, 0.5, 5.0)
	_plume_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_plume_mat.albedo_color = Color(TEAL, 0.75)
	for x in [-0.45, 0.45]:
		var nozzle := Vector3(x, face + 0.38, 2.2)
		_plumes.append(_mesh(cone, _plume_mat, nozzle))
		_nozzles.append(nozzle)


## STAND-IN LOOK, for S12 to retire: a flat teardrop hull under a glass canopy,
## nose light blade, ember tail slit and four pod bodies, from primitive meshes.
## Hides the car's own (wheeled placeholder) model while it is on.
func _build_stand_in_look() -> void:
	var body := car.get_node_or_null("Body") as Node3D
	if body != null:
		body.visible = false
	var hull := SphereMesh.new()
	hull.radial_segments = 32
	hull.rings = 16
	_mesh(hull, _mat(Color(0.86, 0.88, 0.9), 0.6, 0.28), Vector3(0.0, 0.3, 0.1), Vector3(1.96, 0.5, 4.3))
	_mesh(hull, _mat(Color(0.05, 0.07, 0.09), 0.2, 0.05), Vector3(0.0, 0.52, 0.3), Vector3(1.2, 0.42, 2.0))
	var blade := BoxMesh.new()
	blade.size = Vector3(1.3, 0.05, 0.06)
	_mesh(blade, _mat(WHITE, 0.0, 0.5, 4.0), Vector3(0.0, 0.32, -2.08))
	var slit := BoxMesh.new()
	slit.size = Vector3(1.1, 0.04, 0.05)
	_mesh(slit, _mat(EMBER, 0.0, 0.5, 4.0), Vector3(0.0, 0.36, 2.2))
	var pod_mesh := CylinderMesh.new()
	pod_mesh.top_radius = 0.34
	pod_mesh.bottom_radius = 0.3
	pod_mesh.height = 0.26
	var pod_mat := _mat(Color(0.22, 0.23, 0.25), 0.8, 0.35)
	for pod in _pods:
		_mesh(pod_mesh, pod_mat, Vector3.ZERO, Vector3.ONE, pod)


func _radial_texture() -> Texture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	t.width = 128
	t.height = 128
	return t


func _process(_delta: float) -> void:
	if pads == null or car == null:
		return
	var glow := pads.glow
	var steer_angle := float(car.get("steer_angle"))
	for i in 4:
		var pod := _pods[i]
		# Pads tilt with steering (front yaw, all roll a little with the bank).
		var yaw := deg_to_rad(steer_angle) if i < 2 else 0.0
		pod.rotation = Vector3(deg_to_rad(-pads.pitch * 2.0), yaw, deg_to_rad(pads.bank * 1.5))
		var on := 1.0 if pads.pad_contact[i] else 0.35
		_rings[i].emission_energy_multiplier = 1.0 + 4.0 * glow * on
		_lights[i].light_energy = PAD_LIGHT_ENERGY * glow * on
	var n := pads.ground_normal
	var ground := pads.ground_point
	var b := _basis_on(n)
	var speed_ratio := clampf(float(car.get("speed")) / maxf(float(car.get("top_speed")), 1.0), 0.0, 1.0)
	_pool.visible = glow > 0.02
	_pool.global_transform = Transform3D(b.rotated(n, car.global_rotation.y), ground + n * 0.02)
	_pool_mat.albedo_color = Color(1, 1, 1, 0.55 * glow)
	_dust.visible = glow > 0.02
	var r := pads.ring_radius
	_dust.global_transform = Transform3D(b.scaled(Vector3(r, 0.08, r)), ground + n * 0.04)
	var water := pads.surface == "water"
	var dust_col := Color(0.8, 0.9, 1.0) if water else Color(0.85, 0.8, 0.72)
	_dust_mat.albedo_color = Color(dust_col, clampf(glow * (0.12 + 0.5 * speed_ratio + pads.shear * 0.4), 0.0, 0.7))
	# Plumes point the way the exhaust goes: opposite the push.
	var exhaust := -pads.thrust_dir
	var length := 0.25 + pads.thrust * 1.3
	var dir := exhaust.normalized() if exhaust.length() > 0.01 else Vector3.BACK
	var y_axis := -dir
	var x_axis := y_axis.cross(Vector3.FORWARD if absf(y_axis.dot(Vector3.FORWARD)) < 0.9 else Vector3.UP).normalized()
	var plume_basis := Basis(x_axis, y_axis, x_axis.cross(y_axis).normalized()).scaled(Vector3(1.0, length, 1.0))
	for k in _plumes.size():
		var plume := _plumes[k]
		plume.visible = pads.thrust > 0.05
		# The wide end sits on the nozzle; the plume runs out along the exhaust.
		plume.basis = plume_basis
		plume.position = _nozzles[k] + dir * length * 0.5


static func _basis_on(n: Vector3) -> Basis:
	var x := n.cross(Vector3.FORWARD)
	if x.length() < 0.01:
		x = n.cross(Vector3.RIGHT)
	x = x.normalized()
	return Basis(x, n, x.cross(n)).orthonormalized()
