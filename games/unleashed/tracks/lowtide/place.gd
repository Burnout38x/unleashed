extends Node3D
## Lowtide Quarter at runtime. The import script (tools/track_import/
## post_import.gd) puts this on the root of track.glb and track_low.glb, so it
## runs wherever the track scene is instanced (the race's track loader too).
##
## - make_lighting(tier, light) builds the night (or the blue hour) for a
##   graphics tier (lighting/lowtide_lighting.gd does the work)
## - turns the pier light's beam (pier_beam) once every 6 seconds
## - live lamps: on Forward+ (desktop) a pool of real OmniLights follows the
##   camera and sits on the nearest street lamps, so the wet road and glass
##   carry their highlights and streaks; their diffuse share is small (the
##   street light map already lights the place). The phone renderer gets 4.
## - set_light(light) sets the street light strength and window brightness
##   on the place's materials for that light
## - the desktop scene adds the instanced crowd (dressing/crowd.gd, seats
##   from crowd.json); the phone scene keeps its crowd cards
##
## Data: place.json next to this script.

const PLACE_JSON := "res://games/unleashed/tracks/lowtide/place.json"
const LIGHTING := "res://games/unleashed/tracks/lowtide/lighting/lowtide_lighting.gd"
const RenderProfile := preload("res://games/unleashed/render/render_profile.gd")
const CROWD_JSON := "res://games/unleashed/tracks/lowtide/crowd.json"
const CROWD_SCRIPT := "res://games/unleashed/tracks/lowtide/dressing/crowd.gd"
const STREET_SCRIPT := "res://games/unleashed/tracks/lowtide/dressing/street.gd"

## The pier light turns once every 6 seconds (design: block 7).
const BEAM_TURN := TAU / 6.0

var place := {}
var light := "night"
var _beam: Node3D
## Live lamps: how many on desktop and phones, how often they are re-placed (s).
const LIVE_DESKTOP := 40
const LIVE_PHONE := 4
const LIVE_EVERY := 0.25
var _lamps := PackedVector3Array()
var _lamp_data: Array = []
var _pool: Array[OmniLight3D] = []
var _live_t := 0.0
var live_scale := 1.0
## The watched car's headlights, drawn by the driving surfaces themselves
## (head_beam in shaders/common.gdshaderinc): each frame the car the camera
## watches (the player's when the race names one "p1" or "player") gives its
## nose and heading to every place material that has head_pos. No real light:
## on the phone renderer a real one pushed street lamps out of the per object
## light limit, and on dark wet asphalt a real cone lit the buildings more
## than the road.
var _head_mats: Array[ShaderMaterial] = []
var _head_car: Node3D
var _head_scan := 0.0


const PHONE_SCENE := "res://games/unleashed/tracks/lowtide/track_low.glb"


func _swap_to_phone_scene() -> bool:
	var phone := RenderingServer.get_current_rendering_method() == "gl_compatibility" or OS.has_feature("mobile")
	var holder := get_parent()
	if not phone or scene_file_path.ends_with("track_low.glb") or holder == null or not holder.has_meta("scene_path"):
		return false
	var low := load(PHONE_SCENE) as PackedScene
	if low == null:
		return false
	holder.set_meta("scene_path", PHONE_SCENE)
	var inst := low.instantiate()
	visible = false
	# deferred: the parent may still be busy bringing its children in
	(func() -> void:
		holder.remove_child(self)
		holder.add_child(inst)
		queue_free()).call_deferred()
	print("lowtide: phone renderer, loaded the phone scene in place of the desktop one")
	return true


static func read_place() -> Dictionary:
	if not FileAccess.file_exists(PLACE_JSON):
		return {}
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(PLACE_JSON))
	return d if d is Dictionary else {}


func _ready() -> void:
	# A phone at tier High (or any tier the loader maps to the desktop scene)
	# would get track.glb: half a million triangles and materials tuned for
	# Forward+. When the track loader brought this desktop scene in on the
	# phone renderer, put the phone scene in its place before anything uses
	# it. (The shared fix is track/track_loader.gd scene_file(): pick "low"
	# whenever is_phone(), whatever the tier.)
	if _swap_to_phone_scene():
		return
	place = read_place()
	_beam = find_child("pier_beam", true, false) as Node3D
	for l: Array in place.get("lamps", []):
		_lamps.append(Vector3(l[0], l[1], l[2]))
		_lamp_data.append(l)
	var phone := RenderingServer.get_current_rendering_method() == "gl_compatibility" or OS.has_feature("mobile")
	var n := LIVE_PHONE if phone else LIVE_DESKTOP
	var holder := Node3D.new()
	holder.name = "LiveLamps"
	add_child(holder)
	for k in n:
		var o := OmniLight3D.new()
		o.shadow_enabled = false
		o.light_energy = 0.0
		o.light_specular = 1.0
		o.omni_attenuation = 1.6
		o.visible = false
		holder.add_child(o)
		_pool.append(o)
	_collect_head_mats(self)
	# the desktop scene gets the instanced crowd (the phone scene keeps cards)
	if not scene_file_path.ends_with("track_low.glb") and FileAccess.file_exists(CROWD_JSON):
		var crowd: Node3D = load(CROWD_SCRIPT).new()
		crowd.name = "Crowd"
		add_child(crowd)
	# steam over the grates (dressing/street.gd, steam.json) is left out: its
	# plumes read as white blobs on the racing line, not yet finished


func _process(delta: float) -> void:
	if _beam != null:
		_beam.rotate_y(BEAM_TURN * delta)
	_place_heads(delta)
	_live_t -= delta
	if _live_t <= 0.0 and not _pool.is_empty():
		_live_t = LIVE_EVERY
		_place_live()


## Puts the pool on the lamps nearest the camera, those ahead first.
func _place_live() -> void:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null or _lamps.is_empty():
		return
	var eye := cam.global_position
	var fwd := -cam.global_transform.basis.z
	var scored: Array = []
	for i in _lamps.size():
		var d := _lamps[i] - eye
		var dist := d.length()
		if dist > 260.0:
			continue
		var ahead := d.dot(fwd) / maxf(dist, 0.01)
		scored.append([dist * (1.6 - 0.6 * clampf(ahead, -1.0, 1.0)), i])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for k in _pool.size():
		var o := _pool[k]
		if k >= scored.size():
			o.visible = false
			continue
		var l: Array = _lamp_data[scored[k][1]]
		o.position = _lamps[scored[k][1]] - global_position
		o.light_color = Color(l[3], l[4], l[5])
		var foot := float(l[6])
		var reach := float(l[7])
		o.omni_range = clampf(reach * 1.2, 8.0, 70.0)
		# a small diffuse share and a strong specular one: the road's
		# highlights and the streaks on wet patches come from these
		o.light_energy = 0.35 * foot * live_scale
		o.light_specular = 6.0
		o.visible = true


## Finds the watched car now and then (the player's, else the car nearest
## in front of the camera) and gives its nose and heading to the surfaces.
func _place_heads(delta: float) -> void:
	if _head_mats.is_empty():
		return
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	_head_scan -= delta
	if _head_scan <= 0.0 or not is_instance_valid(_head_car):
		_head_scan = 1.0
		_head_car = _watched_car(cam)
	var on := cam != null and is_instance_valid(_head_car) and light == "night"
	var pos := Vector3(0.0, -1000.0, 0.0)
	var fwd := Vector3(0.0, 0.0, -1.0)
	if on:
		var xf := _head_car.global_transform
		fwd = -xf.basis.z
		fwd.y = 0.0
		fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3(0.0, 0.0, -1.0)
		pos = xf.origin + fwd * 2.0
	for m in _head_mats:
		m.set_shader_parameter("head_pos", pos)
		m.set_shader_parameter("head_dir", fwd)
		m.set_shader_parameter("head_on", 1.0 if on else 0.0)


func _collect_head_mats(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var mesh := mi.mesh
		var mats: Array = [mi.material_override]
		if mesh != null:
			for k in mesh.get_surface_count():
				mats.append(mi.get_surface_override_material(k))
				mats.append(mesh.surface_get_material(k))
		for mm: Variant in mats:
			var m := mm as ShaderMaterial
			if m != null and m.shader != null and not _head_mats.has(m) and _has_param(m, "head_pos"):
				_head_mats.append(m)
	for c in node.get_children():
		_collect_head_mats(c)


static func _has_param(m: ShaderMaterial, pname: String) -> bool:
	for u: Dictionary in m.shader.get_shader_uniform_list():
		if u.get("name", "") == pname:
			return true
	return false


func _watched_car(cam: Camera3D) -> Node3D:
	if cam == null:
		return null
	var best: Node3D = null
	var best_d := 40.0
	for n: Node in get_tree().root.find_children("*", "RigidBody3D", true, false):
		var sc := n.get_script() as Script
		if sc == null or not sc.resource_path.ends_with("scripts/car.gd"):
			continue
		var c := n as Node3D
		if String(c.get("car_id")) in ["player", "p1"]:
			return c
		var d := c.global_position - cam.global_position
		var ahead := d.dot(-cam.global_transform.basis.z)
		if ahead > 0.0 and d.length() < best_d:
			best_d = d.length()
			best = c
	return best


func set_light(which: String) -> void:
	light = which
	load(LIGHTING).call("apply_materials", self, which)
	if has_node("Crowd"):
		get_node("Crowd").call("sync_light")


## The light for a tier ("low", "medium", "high" or "ultra") and a light
## ("night", the signature, or "blue_hour", the alternate): a node with the
## WorldEnvironment ("Environment"), the moon ("Sun") and on desktop the race
## rigs ("Rigs").
static func make_lighting(tier: String, which: String = "night") -> Node3D:
	if not RenderProfile.TIERS.has(tier):
		tier = "high"
	var profile: Dictionary = RenderProfile.resolve({"gfx_preset": tier})
	return load(LIGHTING).call("build", profile, which)
