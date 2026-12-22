extends Node3D
## Lowtide Quarter's street life at runtime: steam rising from the grates and
## manholes listed in steam.json (written by art_src/tracks/lowtide/props.py
## with the rest of the street dressing). Each plume is a small particle
## emitter of soft procedural puffs (shaders/steam.gdshader), tinted by the
## street lamps near it (place.json "lamps"), so it glows warm under sodium
## and cool under LED. Phones get fewer plumes and puffs; both renderers use
## alpha blending.

const STEAM_JSON := "res://games/unleashed/tracks/lowtide/dressing/steam.json"
const PLACE_JSON := "res://games/unleashed/tracks/lowtide/place.json"
const SHADER := preload("res://games/unleashed/tracks/lowtide/shaders/steam.gdshader")

## Puffs per plume and how far plumes draw, desktop and phone.
const PUFFS_DESKTOP := 18
const PUFFS_PHONE := 6
const RANGE_DESKTOP := 150.0
const RANGE_PHONE := 70.0
## Plumes on phones (every other one of the list, the road's first).
const PLUMES_PHONE := 10
## The night's own light on the steam where no lamp reaches.
const AMBIENT := Color(0.12, 0.13, 0.155)

var plumes: Array[CPUParticles3D] = []


func _ready() -> void:
	var phone := RenderingServer.get_current_rendering_method() == "gl_compatibility" or OS.has_feature("mobile")
	var grates := _read(STEAM_JSON).get("grates", []) as Array
	if grates.is_empty():
		return
	var lamps := _read(PLACE_JSON).get("lamps", []) as Array
	if phone:
		var road: Array = grates.filter(func(g: Array) -> bool: return int(g[4]) == 1)
		var pave: Array = grates.filter(func(g: Array) -> bool: return int(g[4]) == 0)
		grates = (road + pave).slice(0, PLUMES_PHONE)
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.18, 0.55, 1.0])
	fade.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 0.55), Color(1, 1, 1, 0)])
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.3))
	grow.add_point(Vector2(1.0, 1.0))
	for g: Array in grates:
		var pos := Vector3(g[0], g[1], g[2])
		var strength := float(g[3])
		var on_road := int(g[4]) == 1
		var p := CPUParticles3D.new()
		p.name = "Steam%02d" % plumes.size()
		p.mesh = quad
		p.amount = PUFFS_PHONE if phone else PUFFS_DESKTOP
		p.lifetime = 4.0 if on_road else 3.4
		p.preprocess = p.lifetime
		p.randomness = 0.6
		p.local_coords = false
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		p.emission_box_extents = Vector3(0.35, 0.02, 0.35) if on_road else Vector3(0.4, 0.02, 0.25)
		p.direction = Vector3.UP
		p.spread = 24.0
		p.initial_velocity_min = 0.3
		p.initial_velocity_max = 0.7
		# warm air rises and the harbour breeze leans it inland a little
		p.gravity = Vector3(0.18, 0.2, -0.1)
		p.damping_min = 0.05
		p.damping_max = 0.15
		p.scale_amount_min = 2.0 * strength
		p.scale_amount_max = 3.4 * strength
		p.scale_amount_curve = grow
		p.color_ramp = fade
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		p.visibility_range_end = RANGE_PHONE if phone else RANGE_DESKTOP
		p.visibility_range_end_margin = 10.0
		p.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		var m := ShaderMaterial.new()
		m.shader = SHADER
		m.set_shader_parameter("tint", _lit(pos, lamps))
		m.set_shader_parameter("density", (0.5 if phone else 0.62) * clampf(strength, 0.5, 1.2))
		p.material_override = m
		p.position = pos
		add_child(p)
		plumes.append(p)
	print("street: %d steam plumes" % plumes.size())


## The colour of steam at pos: the night's ambient plus the lamps that reach
## it, warm or cool as they are, falling off with distance.
static func _lit(pos: Vector3, lamps: Array) -> Color:
	var c := AMBIENT
	for l: Array in lamps:
		var d := Vector3(l[0], l[1], l[2]).distance_to(pos + Vector3.UP * 1.5)
		var reach := float(l[7])
		if d > reach:
			continue
		var k := float(l[6]) * pow(1.0 - d / reach, 2.0) * 1.4
		c += Color(l[3], l[4], l[5]) * k
	return Color(minf(c.r, 0.95), minf(c.g, 0.95), minf(c.b, 0.95))


static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}
