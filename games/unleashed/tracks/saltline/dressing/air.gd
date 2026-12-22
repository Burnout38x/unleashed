extends Node3D
## The air over Saltline: salt dust drifting on a steady crosswind and, on
## desktop, heat shimmer over the far flat. place.gd adds it as "Air" to both
## the desktop scene (track.glb) and the phone scene (track_low.glb).
##
## - puffs and wisps (shaders/dust.gdshader, moved by dust_move.gdshader):
##   large, very faint, 0 to 4 m up, in a box round the active camera; world
##   space, so they stream past as the car moves, wrapping round the box
## - motes (desktop): fine grains closer in that catch the low sun
## - heat (desktop, shaders/heat.gdshader): a full screen refraction a pixel
##   or two deep, on far rows near the horizon only
##
## Draw calls: desktop 3 (puffs, motes, heat), phone 1 (puffs). Nothing casts
## a shadow, nothing collides, no textures (the noise is in the shaders).
## Nothing shows until a camera has existed for START_DELAY seconds, so the
## lap's reflection probes (captured once at load) never freeze dust into
## the reflections. The nodes are on AIR_LAYER, which every camera sees but
## the car's always updating probe (place.gd make_car_probe) does not.

const PLACE_JSON := "res://games/unleashed/tracks/saltline/place.json"
const LIGHT_JSON := "res://games/unleashed/tracks/saltline/lighting/light.json"
const SELF := "res://games/unleashed/tracks/saltline/dressing/air.gd"
const DUST_SHADER := "res://games/unleashed/tracks/saltline/shaders/dust.gdshader"
const MOVE_SHADER := "res://games/unleashed/tracks/saltline/shaders/dust_move.gdshader"
const HEAT_SHADER := "res://games/unleashed/tracks/saltline/shaders/heat.gdshader"
## Layer 20: seen by every camera (their default mask), left out of the car
## probe's mask (SURFACE_LAYER | PLACE_LAYER), unlike PLACE_LAYER.
const AIR_LAYER := 1 << 19
## The steady crosswind, m/s (about 4.5 m/s, blowing along world +x and a
## little +z, across the sun's line rather than with it); gusts ±30 %.
const WIND := Vector3(4.2, 0.0, 1.6)
const START_DELAY := 0.5
## Salt dust: pale and warm.
const DUST_COLOR := Color(0.96, 0.88, 0.78)
## [amount, lifetime s, box half size m, height lo, hi m, size lo, hi m,
##  alpha, near fade a, b m, far fade a, b m]
const PUFFS_DESKTOP := [200, 11.0, 80.0, 0.4, 4.0, 2.5, 7.5, 0.014, 6.0, 12.0, 55.0, 76.0]
const PUFFS_PHONE := [48, 11.0, 70.0, 0.4, 4.0, 3.5, 8.0, 0.03, 7.0, 13.0, 45.0, 66.0]
const MOTES_DESKTOP := [120, 7.0, 26.0, 0.2, 3.5, 0.03, 0.06, 0.55, 1.5, 3.5, 16.0, 24.0]
## Ground under the camera when nothing is hit below it (camera height, m).
const CAM_HEIGHT := 1.6

var phone := RenderingServer.get_current_rendering_method() == "gl_compatibility"
var _built := false
var _puffs: GPUParticles3D
var _motes: GPUParticles3D
var _heat: MeshInstance3D
var _wait := START_DELAY
var _cam_pos := Vector3.ZERO
var _ground_y := 0.0
var _ground_target := 0.0
var _have_ground := false


## A ready Air node for the given renderer (phone = the Compatibility tier).
static func make(on_phone: bool) -> Node3D:
	var air: Node3D = load(SELF).new()
	air.set("phone", on_phone)
	air.name = "Air"
	return air


static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


func _ready() -> void:
	var place := _read(PLACE_JSON)
	var light := _read(LIGHT_JSON)
	var sd: Array = place.get("sun_dir", [-0.256, 0.156, -0.954])
	var sun_dir := Vector3(float(sd[0]), float(sd[1]), float(sd[2])).normalized()
	var sc: Array = (light.get("sun", {}) as Dictionary).get("color", [1.0, 0.76, 0.52])
	var sun_col := Color(float(sc[0]), float(sc[1]), float(sc[2]))
	_puffs = _particles("Dust", 0, PUFFS_PHONE if phone else PUFFS_DESKTOP, sun_dir, sun_col)
	if not phone:
		_motes = _particles("Motes", 1, MOTES_DESKTOP, sun_dir, sun_col)
		_heat = _heat_card()
	_built = true


func _particles(node_name: String, kind: int, c: Array, sun_dir: Vector3, sun_col: Color) -> GPUParticles3D:
	var move := ShaderMaterial.new()
	move.shader = load(MOVE_SHADER)
	move.set_shader_parameter("wind", WIND)
	move.set_shader_parameter("box", c[2])
	move.set_shader_parameter("h_lo", c[3])
	move.set_shader_parameter("h_hi", c[4])
	move.set_shader_parameter("size_lo", c[5])
	move.set_shader_parameter("size_hi", c[6])
	move.set_shader_parameter("h_bias", 1.6 if kind == 0 else 1.0)
	move.set_shader_parameter("turb", 1.0 if kind == 0 else 1.6)
	var draw := ShaderMaterial.new()
	draw.shader = load(DUST_SHADER)
	draw.set_shader_parameter("kind", kind)
	draw.set_shader_parameter("alpha", c[7])
	draw.set_shader_parameter("dust_col", DUST_COLOR)
	draw.set_shader_parameter("sun_col", sun_col)
	draw.set_shader_parameter("sun_dir", sun_dir)
	draw.set_shader_parameter("near_a", c[8])
	draw.set_shader_parameter("near_b", c[9])
	draw.set_shader_parameter("far_a", c[10])
	draw.set_shader_parameter("far_b", c[11])
	draw.set_shader_parameter("phase_g", 0.6 if kind == 0 else 0.8)
	draw.set_shader_parameter("sun_energy", 0.7 if kind == 0 else 2.0)
	draw.set_shader_parameter("soft_on", not phone)
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	quad.material = draw
	var p := GPUParticles3D.new()
	p.name = node_name
	p.amount = int(c[0])
	p.lifetime = float(c[1])
	p.preprocess = float(c[1])
	p.randomness = 0.3
	p.local_coords = false
	p.fixed_fps = 0
	p.interpolate = false
	p.process_material = move
	p.draw_pass_1 = quad
	p.draw_order = GPUParticles3D.DRAW_ORDER_INDEX if phone else GPUParticles3D.DRAW_ORDER_VIEW_DEPTH
	var r := float(c[2]) + 10.0
	p.visibility_aabb = AABB(Vector3(-r, -20.0, -r), Vector3(2.0 * r, 40.0, 2.0 * r))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	p.layers = AIR_LAYER
	p.emitting = false
	p.visible = false
	add_child(p)
	return p


func _heat_card() -> MeshInstance3D:
	var mat := ShaderMaterial.new()
	mat.shader = load(HEAT_SHADER)
	# first among the see through things, so the dust is drawn over it
	mat.render_priority = Material.RENDER_PRIORITY_MIN
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	var mi := MeshInstance3D.new()
	mi.name = "Heat"
	mi.mesh = quad
	mi.material_override = mat
	mi.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mi.layers = AIR_LAYER
	mi.visible = false
	add_child(mi)
	return mi


func _process(delta: float) -> void:
	if not _built:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	_cam_pos = cam.global_position
	if not _have_ground:
		_ground_target = _cam_pos.y - CAM_HEIGHT
		_ground_y = _ground_target
		_have_ground = true
	_ground_y = lerpf(_ground_y, _ground_target, 1.0 - exp(-2.0 * delta))
	global_position = Vector3(_cam_pos.x, _ground_y, _cam_pos.z)
	var centre := Vector3(_cam_pos.x, _ground_y, _cam_pos.z)
	for p: GPUParticles3D in [_puffs, _motes]:
		if p != null:
			(p.process_material as ShaderMaterial).set_shader_parameter("centre", centre)
	if _wait > 0.0:
		_wait -= delta
		if _wait <= 0.0:
			for n: Node3D in [_puffs, _motes, _heat]:
				if n != null:
					n.visible = true
			for p: GPUParticles3D in [_puffs, _motes]:
				if p != null:
					p.emitting = true
					p.restart()


## The ground under the camera, so the dust follows the flat's height, not
## the camera's bobbing.
func _physics_process(_delta: float) -> void:
	if not _have_ground or not is_inside_tree():
		return
	var space := get_world_3d().direct_space_state
	if space == null:
		return
	var q := PhysicsRayQueryParameters3D.create(_cam_pos, _cam_pos + Vector3(0.0, -60.0, 0.0))
	var hit := space.intersect_ray(q)
	_ground_target = (hit["position"] as Vector3).y if not hit.is_empty() else _cam_pos.y - CAM_HEIGHT
