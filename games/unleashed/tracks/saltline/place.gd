extends Node3D
## Saltline Causeway at runtime. The import script (tools/track_import/
## post_import.gd) puts this on the root of track.glb and track_low.glb, so it
## runs wherever the track scene is instanced (the race's track loader too).
##
## - spins every wind turbine rotor (turbine_rotor_NN) and feeds the near
##   turbines' hub, axis and blade angle to the place's shaders, which trace
##   their shadows across the road (common.gdshaderinc)
## - make_lighting(tier) builds the golden hour sky, sun, haze and reflection
##   probes for a graphics tier (lighting/saltline_lighting.gd does the work)
##
## Data: place.json next to this script (written by art_src/tracks/saltline/
## build_saltline.py): sun direction, sky alignment, shadow turbines.

const PLACE_JSON := "res://games/unleashed/tracks/saltline/place.json"
const LIGHTING := "res://games/unleashed/tracks/saltline/lighting/saltline_lighting.gd"
const RenderProfile := preload("res://games/unleashed/render/render_profile.gd")
## Rotor speed (rad/s): about 13 turns a minute, a real large turbine's pace.
const ROTOR_SPEED := 1.35
const MAX_SHADOW_TURBINES := 6
## The ground the cars drive on (road, kerbs, paint, run off, gravel, verges,
## terrain) is drawn on this render layer only. The lap's reflection probes
## leave it out of their reflection_mask (lighting/saltline_lighting.gd): at
## a grazing angle a probe captured a few metres up shows the stands and the
## road's own dark shoulder where the road really mirrors the low sky, so the
## road keeps the sky and screen space reflections, and the cars, glass and
## metal get the probes. Cameras, lights and decals see every layer.
const SURFACE_LAYER := 1 << 10
## Every other mesh of the place is also on this layer, so a probe can
## capture the place without the cars (make_car_probe).
const PLACE_LAYER := 1 << 12
const CROWD_JSON := "res://games/unleashed/tracks/saltline/crowd.json"
const CROWD_SCRIPT := "res://games/unleashed/tracks/saltline/dressing/crowd.gd"
const SCATTER_SCRIPT := "res://games/unleashed/tracks/saltline/dressing/scatter.gd"
## Drifting salt dust on every tier and heat shimmer on the desktop ones
## (dressing/air.gd), following whichever camera is current.
const AIR_SCRIPT := "res://games/unleashed/tracks/saltline/dressing/air.gd"
## Desktop: the Service Tunnel's lamps as real lights (the fittings glow everywhere).
const CUT_LIGHTS_SCRIPT := "res://games/unleashed/tracks/saltline/dressing/cut_lights.gd"
const CAR_PROBE := "res://games/unleashed/tracks/saltline/lighting/car_probe.gd"
## The debug lines (line_centre, line_race) stay hidden unless the game is
## started with --debug-lines.
const DEBUG_LINES: PackedStringArray = ["line_centre", "line_race"]
const SURFACE_PARTS: PackedStringArray = ["road", "runoff", "paint", "marks_near", "kerb", "gravel", "verge",
		"terrain_inner", "terrain_far"]

var place := {}
var _rotors: Array[Node3D] = []
var _shadow: Array = []   # [rotor node, phase, base_y, radius]
var _materials: Array[ShaderMaterial] = []
var _hubs := PackedVector4Array()
var _axes := PackedVector4Array()
var _blades := PackedVector4Array()


static func read_place() -> Dictionary:
	if not FileAccess.file_exists(PLACE_JSON):
		return {}
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(PLACE_JSON))
	return d if d is Dictionary else {}


func _ready() -> void:
	place = read_place()
	_find(self)
	var by_name := {}
	for r in _rotors:
		by_name[String(r.name)] = r
	for t: Dictionary in place.get("shadow_turbines", []):
		var rotor: Node3D = by_name.get(String(t.get("rotor", "")))
		if rotor != null and _shadow.size() < MAX_SHADOW_TURBINES:
			_shadow.append([rotor, float(t.get("phase", 0.0)), float(t.get("base_y", 0.0)), float(t.get("radius", 40.0))])
	# stagger the rotors so they do not turn in step
	for k in _rotors.size():
		_rotors[k].rotate_object_local(Vector3(0, 0, 1), k * 0.37)
	_update_shadows()
	# the desktop scene gets the instanced crowd (the phone scene keeps cards)
	if not scene_file_path.ends_with("track_low.glb") and FileAccess.file_exists(CROWD_JSON):
		var crowd: Node3D = load(CROWD_SCRIPT).new()
		crowd.name = "Crowd"
		add_child(crowd)
		var scatter: Node3D = load(SCATTER_SCRIPT).new()
		scatter.name = "Scatter"
		add_child(scatter)
		var cut_lights: Node3D = load(CUT_LIGHTS_SCRIPT).new()
		cut_lights.name = "CutLights"
		add_child(cut_lights)
	var air: Node3D = load(AIR_SCRIPT).new()
	air.name = "Air"
	add_child(air)


func _find(node: Node) -> void:
	if node is Node3D and String(node.name).begins_with("turbine_rotor_"):
		_rotors.append(node)
	if node is MeshInstance3D:
		var part := String(node.name)
		if part.length() > 4 and part[0] == "s" and part.substr(1, 2).is_valid_int():
			part = part.substr(4)
		if SURFACE_PARTS.has(part):
			(node as MeshInstance3D).layers = SURFACE_LAYER
		else:
			(node as MeshInstance3D).layers |= PLACE_LAYER
		if DEBUG_LINES.has(part):
			(node as MeshInstance3D).visible = "--debug-lines" in OS.get_cmdline_user_args() \
					or "--debug-lines" in OS.get_cmdline_args()
		var mesh: Mesh = (node as MeshInstance3D).mesh
		if mesh != null:
			for k in mesh.get_surface_count():
				var m := mesh.surface_get_material(k) as ShaderMaterial
				if m != null and m.shader != null and not _materials.has(m) and _has_param(m, "tb_count"):
					_materials.append(m)
	for c in node.get_children():
		_find(c)


static func _has_param(m: ShaderMaterial, pname: String) -> bool:
	for u: Dictionary in m.shader.get_shader_uniform_list():
		if u.get("name", "") == pname:
			return true
	return false


func _process(delta: float) -> void:
	for r in _rotors:
		r.rotate_object_local(Vector3(0, 0, 1), ROTOR_SPEED * delta)
	_update_shadows()


func _update_shadows() -> void:
	_hubs.resize(MAX_SHADOW_TURBINES)
	_axes.resize(MAX_SHADOW_TURBINES)
	_blades.resize(MAX_SHADOW_TURBINES)
	for k in _shadow.size():
		var rotor: Node3D = _shadow[k][0]
		var phase: float = _shadow[k][1]
		var b := rotor.global_transform.basis
		var hub := rotor.global_position
		var axis := b.z.normalized()
		var blade := (b * Vector3(sin(phase), cos(phase), 0.0)).normalized()
		_hubs[k] = Vector4(hub.x, hub.y, hub.z, _shadow[k][3])
		_axes[k] = Vector4(axis.x, axis.y, axis.z, _shadow[k][2])
		_blades[k] = Vector4(blade.x, blade.y, blade.z, 0.0)
	for m in _materials:
		m.set_shader_parameter("tb_hub", _hubs)
		m.set_shader_parameter("tb_axis", _axes)
		m.set_shader_parameter("tb_blade", _blades)
		m.set_shader_parameter("tb_count", _shadow.size())


## The golden hour for a tier ("low", "medium", "high" or "ultra"; anything
## else is "high"): a node with the WorldEnvironment ("Environment"), the sun
## ("Sun") and the reflection probes ("Probes"). The light itself is
## lighting/light.json, the tier's quality render/tiers/<tier>.json; this only
## asks lighting/saltline_lighting.gd for it, so the race and the preview get
## the same light. The viewport side of a tier (resolution, anti aliasing,
## shadow atlas) is render/render_profile.gd's apply().
static func make_lighting(tier: String) -> Node3D:
	if not RenderProfile.TIERS.has(tier):
		tier = "high"
	var profile: Dictionary = RenderProfile.resolve({"gfx_preset": tier})
	return load(LIGHTING).call("build", profile)


## The reflection probe for the camera car (lighting/car_probe.gd): about
## 40 m across, 256 px on Ultra and 128 on High, box projection off, the sky
## ambient kept, capturing the place but no car. Desktop tiers only: on the
## phone tiers it returns null (the sky's radiance is their reflection).
## The race code adds it under the player's car:
##     var probe: Node = PlaceScript.make_car_probe(tier)
##     if probe != null: car.add_child(probe)
static func make_car_probe(tier: String) -> ReflectionProbe:
	if tier in ["low", "medium"]:
		return null
	var probe: ReflectionProbe = load(CAR_PROBE).new()
	probe.name = "CarProbe"
	probe.size = Vector3(40.0, 16.0, 40.0)
	probe.origin_offset = Vector3.ZERO
	probe.box_projection = false
	probe.interior = false
	probe.enable_shadows = tier == "ultra"
	probe.max_distance = 600.0
	probe.intensity = 1.0
	probe.ambient_mode = ReflectionProbe.AMBIENT_ENVIRONMENT
	probe.blend_distance = 4.0
	probe.mesh_lod_threshold = 8.0
	probe.cull_mask = SURFACE_LAYER | PLACE_LAYER
	probe.reflection_mask = 0xFFFFF & ~SURFACE_LAYER
	probe.set("refresh_metres", 15.0 if tier == "ultra" else 30.0)
	probe.set("refresh_frames", 30 if tier == "ultra" else 0)
	return probe
