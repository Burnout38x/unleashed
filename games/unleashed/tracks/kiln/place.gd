extends Node3D
## The Kiln District at runtime. The import script (tools/track_import/
## post_import.gd) puts this on the root of track.glb and track_low.glb, so it
## runs wherever the track scene is instanced (the race's track loader too).
##
## Two lights (lighting/light.json): "dusk", the dry late afternoon (the
## story's default), and "night_rain", the signature. A race calls
## make_lighting(tier) without a light; which one comes from
## current_light(): Engine meta "kiln_light" when set (tools, checks), else
## "dusk". set_light(light) applies a light's shader parameters to the place's
## materials; the scene applies the current one when it enters the tree.
##
## - the portal cranes travel along their rails and their trolleys run
##   across, slowly, out of step (place.json "cranes")
## - the kiln door: when the leader starts lap two (the first "lap" event of
##   the race) the steel door of Number 4 Kiln Hall slides up over 3 s and the
##   open kiln floods the Kiln Door corner with orange (a spot light from the
##   door, the glow panel behind it); at night it is the brightest thing on
##   the lap. open_kiln_door(true) opens it at once (captures, previews)
## - at night: the watched car's headlights are drawn by the driving surfaces
##   (head_beam in shaders/common.gdshaderinc, no real light); on desktop a
##   pool of real lights sits on the street lamps nearest the camera, so the
##   wet road carries their highlights; rain falls round the camera
## - vapour over the kiln tops and the yard vents (dressing/street.gd); the
##   desktop scene adds the instanced crowd (dressing/crowd.gd)

const PLACE_JSON := "res://games/unleashed/tracks/kiln/place.json"
const LIGHTING := "res://games/unleashed/tracks/kiln/lighting/kiln_lighting.gd"
const RenderProfile := preload("res://games/unleashed/render/render_profile.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const CROWD_JSON := "res://games/unleashed/tracks/kiln/crowd.json"
const CROWD_SCRIPT := "res://games/unleashed/tracks/kiln/dressing/crowd.gd"
const STREET_SCRIPT := "res://games/unleashed/tracks/kiln/dressing/street.gd"
const DOOR_TIME := 3.0
const LIVE_DESKTOP := 32
const LIVE_PHONE := 4
const LIVE_EVERY := 0.25
const RAIN_DESKTOP := 2600
const RAIN_PHONE := 700

var place := {}
var light := "dusk"
var clock := 0.0
var live_scale := 1.0
var _cranes: Array = []
var _door: Node3D
var _door_glow: Node3D
var _door_light: SpotLight3D
var _door_fill: OmniLight3D
var _door_t := -1.0
var _door_h := 6.2
var _door_energy := 40.0
var _lamps := PackedVector3Array()
var _lamp_data: Array = []
var _pool: Array[OmniLight3D] = []
var _live_t := 0.0
var _head_mats: Array[ShaderMaterial] = []
var _head_car: Node3D
var _head_scan := 0.0
var _rain: CPUParticles3D


static func read_place() -> Dictionary:
	if not FileAccess.file_exists(PLACE_JSON):
		return {}
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(PLACE_JSON))
	return d if d is Dictionary else {}


## The light a scene or a race without one named gets.
static func current_light() -> String:
	return String(Engine.get_meta("kiln_light", "dusk")) if Engine.has_meta("kiln_light") else "dusk"


func _phone() -> bool:
	return OS.has_feature("mobile") or RenderingServer.get_current_rendering_method() == "gl_compatibility"


func _ready() -> void:
	place = read_place()
	for c: Dictionary in place.get("cranes", []):
		var body := find_child(String(c["name"]), true, false) as Node3D
		var trolley := find_child(String(c.get("trolley", "")), true, false) as Node3D
		if body == null:
			continue
		var a: Array = c["axis"]
		var ta: Array = c.get("trolley_axis", [0, 0, 0])
		_cranes.append({"body": body, "trolley": trolley, "home": body.position,
				"thome": trolley.position if trolley != null else Vector3.ZERO,
				"axis": Vector3(a[0], a[1], a[2]), "taxis": Vector3(ta[0], ta[1], ta[2]),
				"travel": float(c.get("travel", 15.0)), "ttravel": float(c.get("trolley_travel", 4.0)),
				"period": float(c.get("period", 45.0)), "phase": float(c.get("phase", 0.0))})
	for l: Array in place.get("lamps", []):
		_lamps.append(Vector3(l[0], l[1], l[2]))
		_lamp_data.append(l)
	var holder := Node3D.new()
	holder.name = "LiveLamps"
	add_child(holder)
	for k in (LIVE_PHONE if _phone() else LIVE_DESKTOP):
		var o := OmniLight3D.new()
		o.shadow_enabled = false
		o.light_energy = 0.0
		o.omni_attenuation = 1.6
		o.visible = false
		holder.add_child(o)
		_pool.append(o)
	_collect_head_mats(self)
	_setup_door()
	var bus: Object = Events.bus()
	if bus != null and bus.has_signal("lap"):
		bus.connect("lap", _on_lap)
	var street: Node3D = load(STREET_SCRIPT).new()
	street.name = "Street"
	add_child(street)
	if not scene_file_path.ends_with("track_low.glb") and FileAccess.file_exists(CROWD_JSON):
		var crowd: Node3D = load(CROWD_SCRIPT).new()
		crowd.name = "Crowd"
		add_child(crowd)
	set_light(current_light())


func _setup_door() -> void:
	_door = find_child("kiln_door", true, false) as Node3D
	_door_glow = find_child("kiln_door_glow", true, false) as Node3D
	var d: Dictionary = place.get("kiln_door", {})
	if _door_glow != null:
		_door_glow.visible = false
	if d.is_empty():
		return
	_door_h = float(d.get("height", 6.2))
	var pos := Vector3(d["pos"][0], d["pos"][1], d["pos"][2])
	var look := Vector3(d["look"][0], d["look"][1], d["look"][2])
	var col: Array = d.get("colour", [1.0, 0.5, 0.18])
	_door_light = SpotLight3D.new()
	_door_light.name = "KilnDoorLight"
	_door_light.light_color = Color(col[0], col[1], col[2])
	_door_light.light_energy = 0.0
	_door_light.spot_range = 95.0
	_door_light.spot_angle = 52.0
	_door_light.spot_attenuation = 0.9
	_door_light.shadow_enabled = not _phone()
	_door_light.visible = false
	add_child(_door_light)
	_door_light.global_transform = Transform3D(Basis.looking_at(look - pos, Vector3.UP), pos)
	_door_fill = OmniLight3D.new()
	_door_fill.name = "KilnDoorFill"
	_door_fill.light_color = _door_light.light_color
	_door_fill.light_energy = 0.0
	_door_fill.omni_range = 26.0
	_door_fill.visible = false
	add_child(_door_fill)
	_door_fill.global_position = pos.lerp(look, 0.3)


func _on_lap(_car: String, lap_number: int, _time: float) -> void:
	if _door_t < 0.0 and lap_number >= 1:
		open_kiln_door(false)


## Opens the kiln door (instant: fully open now).
func open_kiln_door(instant: bool = false) -> void:
	if _door_t >= 0.0 and not instant:
		return
	_door_t = DOOR_TIME if instant else 0.0
	if _door_glow != null:
		_door_glow.visible = true
	if _door_light != null:
		_door_light.visible = true
		_door_fill.visible = true
	_apply_door()


func is_kiln_door_open() -> bool:
	return _door_t >= DOOR_TIME


func _apply_door() -> void:
	var f := clampf(_door_t / DOOR_TIME, 0.0, 1.0)
	var e := f * f * (3.0 - 2.0 * f)
	if _door != null:
		_door.position.y = _door_h * 0.95 * e
	if _door_light != null:
		# a small flicker: the kiln breathes
		var flick := 1.0 + 0.06 * sin(clock * 7.3) + 0.04 * sin(clock * 12.9)
		_door_light.light_energy = _door_energy * e * flick
		_door_fill.light_energy = _door_energy * 0.08 * e * flick


func _process(delta: float) -> void:
	clock += delta
	for c: Dictionary in _cranes:
		var ph: float = TAU * (clock / float(c["period"]) + float(c["phase"]))
		var along := sin(ph) * float(c["travel"]) * 0.5
		(c["body"] as Node3D).position = (c["home"] as Vector3) + (c["axis"] as Vector3) * along
		var tr: Node3D = c["trolley"]
		if tr != null:
			var across := sin(ph * 1.7 + 1.1) * float(c["ttravel"])
			tr.position = (c["thome"] as Vector3) + (c["axis"] as Vector3) * along + (c["taxis"] as Vector3) * across
	if _door_t >= 0.0:
		_door_t = minf(_door_t + delta, DOOR_TIME)
		_apply_door()
	_place_heads(delta)
	_live_t -= delta
	if _live_t <= 0.0 and not _pool.is_empty():
		_live_t = LIVE_EVERY
		_place_live()
	if _rain != null:
		var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
		if cam != null:
			var f := -cam.global_transform.basis.z
			_rain.global_position = cam.global_position + Vector3(f.x, 0.0, f.z) * 8.0 + Vector3.UP * 10.0


## Puts the pool on the lamps nearest the camera, those ahead first (night only).
func _place_live() -> void:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null or _lamps.is_empty() or light == "dusk":
		for o in _pool:
			o.visible = false
		return
	var eye := cam.global_position
	var fwd := -cam.global_transform.basis.z
	var scored: Array = []
	for i in _lamps.size():
		var d := _lamps[i] - eye
		var dist := d.length()
		if dist > 240.0:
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
		o.omni_range = clampf(reach * 1.2, 8.0, 60.0)
		# a small diffuse share and a strong specular one: the wet road's
		# highlights and streaks come from these
		o.light_energy = 0.35 * foot * live_scale
		o.light_specular = 6.0
		o.visible = true


func _place_heads(delta: float) -> void:
	if _head_mats.is_empty():
		return
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	_head_scan -= delta
	if _head_scan <= 0.0 or not is_instance_valid(_head_car):
		_head_scan = 1.0
		_head_car = _watched_car(cam)
	var on := cam != null and is_instance_valid(_head_car) and light != "dusk"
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


## Rain round the camera: thin streaks, lit by the scene (physical, not a
## screen effect). Fewer on phones.
func _make_rain() -> void:
	if _rain != null:
		return
	_rain = CPUParticles3D.new()
	_rain.name = "Rain"
	var q := QuadMesh.new()
	q.size = Vector2(0.012, 0.55)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.62, 0.64, 0.7, 0.32)
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	q.material = mat
	_rain.mesh = q
	_rain.amount = RAIN_PHONE if _phone() else RAIN_DESKTOP
	_rain.lifetime = 1.1
	_rain.preprocess = 1.1
	_rain.local_coords = false
	_rain.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_rain.emission_box_extents = Vector3(26.0, 1.0, 26.0)
	_rain.direction = Vector3(0.08, -1.0, 0.03)
	_rain.spread = 2.0
	_rain.gravity = Vector3(0.0, -9.8, 0.0)
	_rain.initial_velocity_min = 13.0
	_rain.initial_velocity_max = 16.0
	add_child(_rain)


func set_light(which: String) -> void:
	light = which
	var d: Dictionary = load(LIGHTING).call("light_data", which)
	_door_energy = float(d.get("door_energy", 40.0))
	load(LIGHTING).call("apply_materials", self, which)
	if bool(d.get("rain", false)):
		_make_rain()
	elif _rain != null:
		_rain.queue_free()
		_rain = null
	if has_node("Crowd"):
		get_node("Crowd").call("sync_light")


## The light for a tier ("low", "medium", "high" or "ultra") and a light
## ("dusk" or "night_rain"; empty: current_light()).
static func make_lighting(tier: String, which: String = "") -> Node3D:
	if which.is_empty():
		which = current_light()
	if not RenderProfile.TIERS.has(tier):
		tier = "high"
	var profile: Dictionary = RenderProfile.resolve({"gfx_preset": tier})
	return load(LIGHTING).call("build", profile, which)
