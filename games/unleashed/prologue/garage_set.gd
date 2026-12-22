extends Node3D
## The garage of the opening: the workshop that keeps the seat holders' cars.
## Built from simple solids, light and fog: a long concrete bay with a wet
## wash floor, three raised stands lit in their car's level colour, the
## player's own Blade parked crooked in the far corner under one work lamp, and
## a roller door open on a night street. No people. "night" or "dawn" light.
##
##   var set := GarageSet.new(); set.tier = "high"; set.light = "night"; add_child(set)
##   set.car("tempest")            the car node (Node3D, nose to -Z) of a stand or "blade" / "vex"
##   set.stand_pose("tempest")     where that car rests on its stand
##   set.set_light("dawn", 2.0)    crossfades the light over seconds
##   set.lamp(on)                  the work lamp over the Blade
##
## Coordinates (metres): floor y = 0, the bay runs along X from -15 to 15, the
## stands stand along the back wall (z = -4.2), the door is the +X end.

const GarageData := preload("res://games/unleashed/garage/garage_data.gd")
const CarLook := preload("res://games/unleashed/cars/car_look.gd")
const T := preload("res://games/unleashed/style/tokens.gd")

const STANDS := {"lumen": Vector3(-8.0, 0.42, -4.4), "tempest": Vector3(-1.0, 0.42, -4.4), "meridian": Vector3(6.0, 0.42, -4.4)}
const LEVEL := {"lumen": "epic", "tempest": "legendary", "meridian": "odyssey", "blade": "common", "bruiser": "common"}
const BLADE_POSE := Vector3(-12.4, 0.0, 3.6)
const BLADE_YAW := 2.35
## Outside the door: the street Vex's car passes along (x), at this z range.
const STREET_X := 21.0
## The set's own world colours and its two lights (night, dawn): prologue/set.json.
const SET_FILE := "res://games/unleashed/prologue/set.json"
static var _set_doc := {}

var tier := ""
var light := "night"
## The stand car the player took (it is away while the race runs).
var away := ""

var env: Environment
var cars := {}
var _strips: Array[Light3D] = []
var _strip_glow: Array[StandardMaterial3D] = []
var _door_light: SpotLight3D
var _door_fill: OmniLight3D
var _door_glow: StandardMaterial3D
var _work_lamp: SpotLight3D
var _lamp_glow: StandardMaterial3D
var _light_t := 1.0
var _light_from := {}
var _light_to := {}
var _light_secs := 0.0


func _ready() -> void:
	if tier.is_empty():
		tier = GarageData.tier()
	_build_env()
	_build_shell()
	_build_stands()
	_build_street()
	_build_cars()
	_apply_light(_light_preset(light))


func rich() -> bool:
	return tier in ["high", "ultra", "apex"]


# --- Build ------------------------------------------------------------------------

func _build_env() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_sky_affect = 0.0
	env.glow_enabled = tier != "low"
	env.glow_intensity = 0.7
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 1.0
	env.ssao_enabled = rich()
	env.ssao_intensity = 1.6
	env.ssr_enabled = rich()
	env.ssr_max_steps = 48
	var we := WorldEnvironment.new()
	we.name = "Environment"
	we.environment = env
	add_child(we)


func _mat(colour: Color, rough: float, metal: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.roughness = rough
	m.metallic = metal
	return m


func _glow(colour: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = colour
	m.emission_enabled = true
	m.emission = colour
	m.emission_energy_multiplier = energy
	return m


func _box(size: Vector3, pos: Vector3, mat: Material, parent: Node3D = null, shadow := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.position = pos
	mi.material_override = mat
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(parent if parent != null else self).add_child(mi)
	return mi


func _build_shell() -> void:
	# The floor: dark sealed concrete, wet and mirror like in the wash bay.
	var floor_mat := _mat(_c("floor"), 0.55)
	var noise := FastNoiseLite.new()
	noise.frequency = 0.03
	var rough := NoiseTexture2D.new()
	rough.noise = noise
	rough.seamless = true
	rough.width = 512
	rough.height = 512
	floor_mat.roughness_texture = rough
	floor_mat.roughness = 0.9
	floor_mat.uv1_scale = Vector3(6, 6, 1)
	floor_mat.metallic_specular = 0.6
	_box(Vector3(64, 0.2, 44), Vector3(10, -0.1, 0), floor_mat)
	# A painted bay line and the wash bay's drain channel.
	var paint := _mat(_c("bay_paint"), 0.7)
	for x in [-11.5, -4.5, 2.5, 9.5]:
		_box(Vector3(0.12, 0.01, 4.6), Vector3(x, 0.005, -4.2), paint, null, false)
	_box(Vector3(26, 0.012, 0.3), Vector3(-1, 0.006, 1.2), _mat(_c("drain"), 0.3, 0.6), null, false)
	# Walls and roof: dark painted block, with pillars that give the long shots depth.
	var wall := _mat(_c("wall"), 0.92)
	_box(Vector3(30.6, 7.0, 0.4), Vector3(0, 3.5, -7.2), wall)
	_box(Vector3(30.6, 7.0, 0.4), Vector3(0, 3.5, 7.2), wall)
	_box(Vector3(0.4, 7.0, 14.8), Vector3(-15.2, 3.5, 0), wall)
	_box(Vector3(30.6, 0.4, 14.8), Vector3(0, 7.2, 0), _mat(_c("roof"), 0.95))
	# The door end: wall either side of an 8 m opening, a roller door rolled up.
	_box(Vector3(0.4, 7.0, 3.4), Vector3(15.2, 3.5, -5.5), wall)
	_box(Vector3(0.4, 7.0, 3.4), Vector3(15.2, 3.5, 5.5), wall)
	_box(Vector3(0.4, 2.2, 8.0), Vector3(15.2, 6.0, 0), wall)
	_box(Vector3(0.9, 0.7, 8.2), Vector3(14.9, 4.7, 0), _mat(_c("door_roll"), 0.5, 0.7))
	var steel := _mat(_c("steel"), 0.45, 0.8)
	for x in [-10.5, -3.5, 3.5, 10.5]:
		_box(Vector3(0.5, 7.0, 0.5), Vector3(x, 3.5, -6.8), steel)
		_box(Vector3(0.5, 7.0, 0.5), Vector3(x, 3.5, 6.8), steel)
	# Tool walls: racks and cabinets with small lit labels.
	var cab := _mat(_c("cabinet"), 0.5, 0.4)
	for i in 5:
		_box(Vector3(1.6, 1.1, 0.7), Vector3(-6.0 + i * 1.7, 0.55, 6.6), cab)
	_box(Vector3(9.0, 0.08, 0.6), Vector3(-2.6, 2.4, 6.7), steel)
	_box(Vector3(2.0, 1.2, 0.05), Vector3(8.5, 2.6, 6.95), _glow(_c("tool_screen"), 0.9))
	# The strip lights: long cold tubes under the roof, a real light over each run.
	for x in [-10.0, -3.0, 4.0, 11.0]:
		var g := _glow(_c("strip"), 4.0)
		_strip_glow.append(g)
		_box(Vector3(5.0, 0.08, 0.16), Vector3(x, 6.6, -3.6), g, null, false)
		_box(Vector3(5.0, 0.08, 0.16), Vector3(x, 6.6, 3.0), g, null, false)
		var s := SpotLight3D.new()
		s.position = Vector3(x, 6.5, -2.2)
		s.rotation = Vector3(deg_to_rad(-80), 0, 0)
		s.spot_range = 11.0
		s.spot_angle = 52.0
		s.spot_attenuation = 0.9
		s.light_color = _c("strip")
		s.light_energy = 2.2
		s.shadow_enabled = rich() and x > -12.0 and x < 6.0
		add_child(s)
		_strips.append(s)
	# The work lamp over the Blade in the corner (warm, the only light there).
	_lamp_glow = _glow(_c("work_lamp"), 5.0)
	_box(Vector3(0.5, 0.18, 0.5), BLADE_POSE + Vector3(0.4, 3.4, 0.0), _lamp_glow, null, false)
	_box(Vector3(0.04, 3.4, 0.04), BLADE_POSE + Vector3(0.4, 5.3, 0.0), steel, null, false)
	_work_lamp = SpotLight3D.new()
	_work_lamp.position = BLADE_POSE + Vector3(0.4, 3.3, 0.0)
	_work_lamp.rotation = Vector3(deg_to_rad(-90), 0, 0)
	_work_lamp.spot_range = 7.0
	_work_lamp.spot_angle = 38.0
	_work_lamp.light_color = _c("work_lamp_light")
	_work_lamp.light_energy = 3.0
	_work_lamp.shadow_enabled = rich()
	add_child(_work_lamp)
	# Reflections for the wet floor and the paint.
	if tier != "low":
		var probe := ReflectionProbe.new()
		probe.size = Vector3(31, 7.4, 15)
		probe.position = Vector3(0, 3.5, 0)
		probe.box_projection = true
		probe.interior = true
		probe.update_mode = ReflectionProbe.UPDATE_ONCE
		add_child(probe)


func _build_stands() -> void:
	for id: String in STANDS:
		var p: Vector3 = STANDS[id]
		var deck := _mat(_c("stand_deck"), 0.35, 0.7)
		_box(Vector3(5.4, p.y, 3.0), Vector3(p.x, p.y * 0.5, p.z), deck)
		var c := _level_colour(str(LEVEL[id]))
		var edge := _glow(c, 2.6)
		_box(Vector3(5.42, 0.05, 0.05), Vector3(p.x, p.y - 0.02, p.z + 1.5), edge, null, false)
		_box(Vector3(5.42, 0.05, 0.05), Vector3(p.x, 0.02, p.z + 1.62), _glow(c, 0.8), null, false)
		var spot := SpotLight3D.new()
		spot.position = Vector3(p.x, 6.2, p.z + 0.6)
		spot.rotation = Vector3(deg_to_rad(-84), 0, 0)
		spot.spot_range = 8.0
		spot.spot_angle = 30.0
		spot.light_color = c.lerp(Color.WHITE, 0.55)
		spot.light_energy = 2.6
		spot.shadow_enabled = rich()
		add_child(spot)
		# A rim light behind the car in its level colour, and a wash up the back wall.
		var rim := OmniLight3D.new()
		rim.position = Vector3(p.x, 1.3, p.z - 2.3)
		rim.omni_range = 5.5
		rim.light_color = c
		rim.light_energy = 1.4
		add_child(rim)
		var wash := SpotLight3D.new()
		wash.position = Vector3(p.x, 0.2, -6.2)
		wash.rotation = Vector3(deg_to_rad(80), 0, 0)
		wash.spot_range = 8.0
		wash.spot_angle = 40.0
		wash.light_color = c.lerp(_c("wall_wash"), 0.6)
		wash.light_energy = 1.6
		add_child(wash)
		# A ramp at the front edge, the way the car rolls on and off.
		var ramp := _box(Vector3(5.0, 0.08, 1.4), Vector3(p.x, p.y * 0.5, p.z + 2.15), deck)
		ramp.rotation.x = -atan2(p.y, 1.4)


func _build_street() -> void:
	# Outside: wet tarmac, a kerb, a far wall of lit windows, sodium lamps.
	# Wet: near mirror tarmac, so lamps and headlights lie on it.
	var road := _mat(_c("road"), 0.07, 0.15)
	road.metallic_specular = 0.9
	_box(Vector3(40, 0.2, 60), Vector3(STREET_X + 6.0, -0.12, 0), road)
	_box(Vector3(0.3, 0.18, 60), Vector3(15.9, 0.0, 0), _mat(_c("kerb"), 0.8))
	var far := _mat(_c("facade"), 0.9)
	_box(Vector3(0.6, 18, 60), Vector3(STREET_X + 9.0, 9, 0), far)
	_build_windows()
	# Floor lines and a shop front at street level.
	for floor_i in 7:
		_box(Vector3(0.2, 0.12, 60), Vector3(STREET_X + 8.6, 1.4 + floor_i * 2.3, 0), _mat(_c("floor_line"), 0.8), null, false)
	# A shop front at street level: a dim lit window behind a frame of three panes.
	_box(Vector3(0.05, 1.6, 7.0), Vector3(STREET_X + 8.68, 1.0, 5.0), _glow(_c("shop_front"), 0.28), null, false)
	var shop_frame: Array = []
	for z in [1.5, 3.83, 6.17, 8.5]:
		shop_frame.append(Transform3D(Basis.from_scale(Vector3(0.25, 1.8, 0.12)), Vector3(STREET_X + 8.55, 1.0, z)))
	shop_frame.append(Transform3D(Basis.from_scale(Vector3(0.3, 0.14, 7.2)), Vector3(STREET_X + 8.55, 1.86, 5.0)))
	shop_frame.append(Transform3D(Basis.from_scale(Vector3(0.4, 0.2, 7.2)), Vector3(STREET_X + 8.5, 0.12, 5.0)))
	_multi(shop_frame, _mat(_c("floor_line"), 0.7))
	_door_glow = _glow(_c("street_lamp"), 6.0)
	for z in [-14.0, 0.0, 14.0]:
		_box(Vector3(0.12, 6.0, 0.12), Vector3(STREET_X + 6.0, 3.0, z), _mat(_c("lamp_post"), 0.6, 0.6), null, false)
		_box(Vector3(1.2, 0.15, 0.4), Vector3(STREET_X + 5.5, 6.0, z), _door_glow, null, false)
	_door_light = SpotLight3D.new()
	_door_light.position = Vector3(STREET_X + 5.0, 6.0, 0)
	_door_light.rotation = Vector3(deg_to_rad(-30), deg_to_rad(90), 0)
	_door_light.spot_range = 30.0
	_door_light.spot_angle = 30.0
	_door_light.shadow_enabled = rich()
	add_child(_door_light)
	# A sodium pool on the wet road right outside the door, where Vex stops.
	var pool := SpotLight3D.new()
	pool.position = Vector3(STREET_X - 1.5, 6.5, -2.5)
	pool.rotation = Vector3(deg_to_rad(-90), 0, 0)
	pool.spot_range = 9.0
	pool.spot_angle = 42.0
	pool.light_color = _c("street_lamp")
	pool.light_energy = 3.0
	add_child(pool)
	_box(Vector3(0.9, 0.12, 0.35), Vector3(STREET_X - 1.5, 6.6, -2.5), _glow(_c("street_lamp"), 6.0), null, false)
	_door_fill = OmniLight3D.new()
	_door_fill.position = Vector3(STREET_X + 1.0, 4.0, 0)
	_door_fill.omni_range = 16.0
	add_child(_door_fill)


## The far facade's windows, with depth: a reveal and a sill standing out of the wall,
## a mullion cross, lit rooms warm or cold with some blinds half down, most glass dark.
## Drawn as a few multimeshes (one per material), so it costs a handful of draw calls.
func _build_windows() -> void:
	var face := STREET_X + 8.7
	var lit := []
	var cold := []
	var dark := []
	var frames := []
	var blinds := []
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for floor_i in 5:
		var y := 2.6 + floor_i * 2.6
		for col in 18:
			var z := -24.0 + col * 2.75
			var r := rng.randf()
			var pane := Transform3D(Basis.from_scale(Vector3(0.02, 1.5, 1.2)), Vector3(face - 0.01, y, z))
			(lit if r < 0.3 else (cold if r < 0.4 else dark)).append(pane)
			# Reveal (top, two sides) 0.22 m deep, a sill a little deeper, a mullion cross.
			frames.append(Transform3D(Basis.from_scale(Vector3(0.22, 0.12, 1.42)), Vector3(face - 0.11, y + 0.81, z)))
			frames.append(Transform3D(Basis.from_scale(Vector3(0.22, 1.62, 0.11)), Vector3(face - 0.11, y, z - 0.655)))
			frames.append(Transform3D(Basis.from_scale(Vector3(0.22, 1.62, 0.11)), Vector3(face - 0.11, y, z + 0.655)))
			frames.append(Transform3D(Basis.from_scale(Vector3(0.32, 0.09, 1.56)), Vector3(face - 0.16, y - 0.8, z)))
			frames.append(Transform3D(Basis.from_scale(Vector3(0.06, 1.5, 0.05)), Vector3(face - 0.05, y, z)))
			frames.append(Transform3D(Basis.from_scale(Vector3(0.06, 0.05, 1.2)), Vector3(face - 0.05, y + 0.2, z)))
			if r < 0.4 and rng.randf() < 0.45:
				var drop := rng.randf_range(0.3, 0.9)
				blinds.append(Transform3D(Basis.from_scale(Vector3(0.03, drop, 1.18)), Vector3(face - 0.04, y + 0.75 - drop * 0.5, z)))
	_multi(lit, _glow(_c("window_warm"), 1.3))
	_multi(cold, _glow(_c("window_cold"), 1.0))
	_multi(dark, _mat(_c("window_dark"), 0.08, 0.4))
	_multi(frames, _mat(_c("floor_line"), 0.75))
	_multi(blinds, _mat(_c("window_dark"), 0.6))


func _multi(xforms: Array, mat: Material) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	box.material = mat
	mm.mesh = box
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


## A car in a scene gets a light edge (a cool rim from above and behind) and real
## headlight beams on the wet ground; for Vex's car at the door.
func light_car(car_root: Node3D) -> void:
	if car_root.get_node_or_null("SceneLights") != null:
		return
	var rig := Node3D.new()
	rig.name = "SceneLights"
	car_root.add_child(rig)
	for side in [-0.7, 0.7]:
		var beam := SpotLight3D.new()
		beam.position = Vector3(side, 0.7, -2.1)
		beam.rotation = Vector3(deg_to_rad(-8), 0, 0)
		beam.spot_range = 22.0
		beam.spot_angle = 26.0
		beam.light_color = _c("headlamp")
		beam.light_energy = 5.0
		beam.shadow_enabled = false
		rig.add_child(beam)
	var rim := SpotLight3D.new()
	rim.position = Vector3(0, 3.4, 3.2)
	rim.rotation = Vector3(deg_to_rad(-40), 0, 0)
	rim.spot_range = 8.0
	rim.spot_angle = 50.0
	rim.light_color = _c("rim")
	rim.light_energy = 6.0
	rig.add_child(rim)
	var edge := OmniLight3D.new()
	edge.position = Vector3(-2.2, 1.6, 0.0)
	edge.omni_range = 4.5
	edge.light_color = _c("rim")
	edge.light_energy = 2.5
	rig.add_child(edge)


func _build_cars() -> void:
	for id: String in STANDS:
		var root := _car_root(id)
		root.position = STANDS[id]
		root.rotation.y = PI
	var blade := _car_root("blade")
	blade.position = BLADE_POSE
	blade.rotation.y = BLADE_YAW
	CarLook.set_lights(car("blade").get_child(0), {"lights_on": false})
	# Vex's Bruiser waits up the street, out of sight, until its scene.
	var vex := _car_root("bruiser", "vex")
	vex.position = Vector3(STREET_X, 0.0, -40.0)
	vex.visible = false


func _car_root(roster_id: String, key: String = "") -> Node3D:
	var root := Node3D.new()
	root.name = "Car_" + (roster_id if key.is_empty() else key)
	var look := GarageData.make_look(roster_id, "garage", tier)
	look.name = "Look"
	root.add_child(look)
	CarLook.set_lights(look, {"lights_on": true})
	add_child(root)
	cars[roster_id if key.is_empty() else key] = root
	return root


static func _doc() -> Dictionary:
	if _set_doc.is_empty():
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(SET_FILE))
		_set_doc = d if d is Dictionary else {"palette": {}, "lights": {}}
	return _set_doc


## A world colour of the set by name (materials and lamps, not interface colour).
static func _c(name_: String) -> Color:
	var v: Array = (_doc()["palette"] as Dictionary).get(name_, [1, 0, 1])
	return Color(float(v[0]), float(v[1]), float(v[2]))


## A light preset with its colours as colours.
static func _light_preset(name_: String) -> Dictionary:
	var lights: Dictionary = _doc()["lights"]
	var raw: Dictionary = lights.get(name_, lights.get("night", {}))
	var out := {}
	for k: String in raw:
		var v: Variant = raw[k]
		out[k] = Color(float(v[0]), float(v[1]), float(v[2])) if v is Array else float(v)
	return out


static func _level_colour(level: String) -> Color:
	match level:
		"epic":
			return T.LEVEL_EPIC
		"legendary":
			return T.LEVEL_LEGENDARY
		"odyssey":
			return T.LEVEL_ODYSSEY
	return T.LEVEL_COMMON


# --- Use --------------------------------------------------------------------------

func car(id: String) -> Node3D:
	return cars.get(id, null)


func look(id: String) -> Node3D:
	var c := car(id)
	return c.get_node_or_null("Look") if c != null else null


func stand_pose(id: String) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, PI), STANDS.get(id, Vector3.ZERO))


## The borrowed car leaves its stand (away = true) or is back on it.
func set_away(id: String, on: bool) -> void:
	away = id if on else ""
	for k: String in STANDS:
		var c := car(k)
		if c != null:
			c.visible = not (on and k == id)
			if k == id and not on:
				c.transform = stand_pose(k)


func lamp(on: bool) -> void:
	_work_lamp.visible = on
	_lamp_glow.emission_energy_multiplier = 5.0 if on else 0.0


func set_light(name_: String, seconds: float = 0.0) -> void:
	light = name_
	if seconds <= 0.0:
		_apply_light(_light_preset(name_))
		return
	_light_from = _current.duplicate()
	_light_to = _light_preset(name_)
	_light_t = 0.0
	_light_secs = seconds


var _current := {}


func _apply_light(l: Dictionary) -> void:
	_current = l.duplicate()
	env.background_color = l["sky"]
	env.ambient_light_color = l["ambient"]
	env.ambient_light_energy = float(l["ambient_energy"])
	env.fog_light_color = l["fog"]
	env.fog_density = float(l["fog_density"])
	env.tonemap_exposure = float(l["exposure"])
	for s: Light3D in _strips:
		s.light_energy = 2.2 * float(l["strip"])
	for g: StandardMaterial3D in _strip_glow:
		g.emission_energy_multiplier = 4.0 * float(l["strip"])
	_door_light.light_color = l["door"]
	_door_light.light_energy = float(l["door_energy"])
	_door_fill.light_color = l["door"]
	_door_fill.light_energy = float(l["door_energy"]) * 0.5
	_door_glow.emission = l["door"]
	_door_glow.albedo_color = l["door"]


func _process(delta: float) -> void:
	if _light_t >= 1.0 or _light_secs <= 0.0:
		return
	_light_t = minf(1.0, _light_t + delta / _light_secs)
	var k := smoothstep(0.0, 1.0, _light_t)
	var mix := {}
	for key: String in _light_to:
		var a: Variant = _light_from.get(key, _light_to[key])
		var b: Variant = _light_to[key]
		mix[key] = (a as Color).lerp(b, k) if b is Color else lerpf(float(a), float(b), k)
	_apply_light(mix)
