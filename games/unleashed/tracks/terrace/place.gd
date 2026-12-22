extends Node3D
## Terrace Pass at runtime. The import script (tools/track_import/
## post_import.gd) puts this on the root of track.glb and track_low.glb, so it
## runs wherever the track scene is instanced (the race's track loader too).
##
## Two lights (lighting/light.json): "morning_mist", the signature, and
## "late_afternoon". A race calls make_lighting(tier, light) and set_light
## (light); without a light, current_light(): Engine meta "terrace_light"
## when set (tools, checks), else "morning_mist".
##
## - the valley mist: soft banks on a few sheets low in the valley, drifting
##   slowly, thinning round the camera (morning only; shaders/mist.gdshader)
## - moving things from place.json: the wind masts' rotors turn, the
##   gondola's cabins run along their cable (their shadows cross the road)
## - the desktop scene adds the instanced crowd (dressing/crowd.gd); both add
##   the drifting vapour over the river and the mill race (dressing/street.gd)

const PLACE_JSON := "res://games/unleashed/tracks/terrace/place.json"
const LIGHTING := "res://games/unleashed/tracks/terrace/lighting/terrace_lighting.gd"
const RenderProfile := preload("res://games/unleashed/render/render_profile.gd")
const CROWD_JSON := "res://games/unleashed/tracks/terrace/crowd.json"
const CROWD_SCRIPT := "res://games/unleashed/tracks/terrace/dressing/crowd.gd"
const STREET_SCRIPT := "res://games/unleashed/tracks/terrace/dressing/street.gd"
const MIST_SHADER := "res://games/unleashed/tracks/terrace/shaders/mist.gdshader"

var place := {}
var light := "morning_mist"
var clock := 0.0
var _mist: Array[MeshInstance3D] = []
var _mist_mats: Array[ShaderMaterial] = []
var _rotors: Array = []
var _cabins: Array = []


static func read_place() -> Dictionary:
	if not FileAccess.file_exists(PLACE_JSON):
		return {}
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(PLACE_JSON))
	return d if d is Dictionary else {}


static func current_light() -> String:
	return String(Engine.get_meta("terrace_light", "morning_mist")) if Engine.has_meta("terrace_light") else "morning_mist"


func _phone() -> bool:
	return OS.has_feature("mobile") or RenderingServer.get_current_rendering_method() == "gl_compatibility"


func _ready() -> void:
	place = read_place()
	for r: Dictionary in place.get("rotors", []):
		var n := find_child(String(r["name"]), true, false) as Node3D
		if n != null:
			var ax: Array = r["axis"]
			_rotors.append([n, Vector3(ax[0], ax[1], ax[2]).normalized(), float(r.get("rpm", 14.0)), n.transform])
	var g: Dictionary = place.get("gondola", {})
	for c: Dictionary in g.get("cabins", []):
		var n := find_child(String(c["name"]), true, false) as Node3D
		if n != null:
			_cabins.append([n, n.position, float(c.get("phase", 0.0))])
	var street: Node3D = load(STREET_SCRIPT).new()
	street.name = "Street"
	add_child(street)
	# the hung lamps in the old workings light the props and the floor (desktops)
	if not _phone() and not scene_file_path.ends_with("track_low.glb"):
		for lp: Array in place.get("gallery_lamps", []):
			var ol := OmniLight3D.new()
			ol.position = Vector3(lp[0], lp[1], lp[2])
			ol.light_color = Color(1.0, 0.8, 0.55)
			ol.light_energy = 3.6
			ol.omni_range = 13.0
			ol.omni_attenuation = 1.4
			ol.shadow_enabled = false
			add_child(ol)
	# the gondola's cables cast no shadow: at a low sun their sagging lines
	# drew long angular bands over the slopes below
	for n: Node in find_children("*cables*", "GeometryInstance3D", true, false):
		(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var rocks: Node3D = load("res://games/unleashed/tracks/terrace/dressing/rocks.gd").new()
	rocks.name = "Rocks"
	rocks.set("phone", _phone() or scene_file_path.ends_with("track_low.glb"))
	add_child(rocks)
	rocks.call("setup", place)
	var flora: Node3D = load("res://games/unleashed/tracks/terrace/dressing/flora.gd").new()
	flora.name = "Flora"
	flora.set("phone", _phone() or scene_file_path.ends_with("track_low.glb"))
	add_child(flora)
	if not scene_file_path.ends_with("track_low.glb") and FileAccess.file_exists(CROWD_JSON):
		var crowd: Node3D = load(CROWD_SCRIPT).new()
		crowd.name = "Crowd"
		add_child(crowd)
	set_light(current_light())


## The mist sheets: one large sheet per level over the valley floor and the
## lower slopes (place.json "mist_area": [x0, z0, x1, z1] in Godot terms).
func _make_mist(d: Dictionary) -> void:
	for m in _mist:
		m.queue_free()
	_mist.clear()
	_mist_mats.clear()
	var m: Dictionary = d.get("mist", {})
	if m.is_empty():
		return
	var area: Array = place.get("mist_area", [-1600.0, -1300.0, 2700.0, 1600.0])
	var size := Vector2(float(area[2]) - float(area[0]), float(area[3]) - float(area[1]))
	var levels: Array = m.get("levels", [26.0])
	if _phone():
		levels = levels.slice(-2)
	var c: Array = m.get("colour", [0.92, 0.92, 0.93])
	# the top level is the sea: three overlapping sheets a few metres apart,
	# each with its own noise, so its outline breaks up and it has body
	var sheets: Array = []
	for k in levels.size():
		if k == levels.size() - 1:
			# the sea: one wide level sheet filling the valley below the High
			# Terrace, the hills rising out of it (its shore fades by the land's height)
			sheets.append([float(levels[k]), true, 1.0])
		else:
			sheets.append([float(levels[k]), false, float(k) + 5.0])
	var lh: Dictionary = place.get("mist_height", {})
	var land_tex: Texture2D = load(String(lh["texture"])) if lh.has("texture") and ResourceLoader.exists(String(lh["texture"])) else null
	for sh: Array in sheets:
		var mat := ShaderMaterial.new()
		mat.shader = load(MIST_SHADER)
		mat.set_shader_parameter("colour", Color(c[0], c[1], c[2]))
		var top: bool = sh[1]
		mat.set_shader_parameter("opacity", float(m.get("opacity", 0.5)) * (0.95 if top else 0.6))
		mat.set_shader_parameter("sea", 1.0 if top else 0.0)
		mat.set_shader_parameter("seed", float(sh[2]))
		mat.set_shader_parameter("drift", float(m.get("drift", 0.6)))
		mat.set_shader_parameter("sheet_h", float(sh[0]))
		if land_tex != null:
			mat.set_shader_parameter("land", land_tex)
			mat.set_shader_parameter("has_land", 1.0)
			mat.set_shader_parameter("land_area", Vector4(area[0], area[1], area[2], area[3]))
			mat.set_shader_parameter("land_range", Vector2(float(lh.get("lo", -10.0)), float(lh.get("hi", 245.0))))
		var plane := PlaneMesh.new()
		plane.size = size
		var mi := MeshInstance3D.new()
		mi.name = "Mist"
		mi.mesh = plane
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = Vector3((float(area[0]) + float(area[2])) * 0.5, float(sh[0]), (float(area[1]) + float(area[3])) * 0.5)
		add_child(mi)
		_mist.append(mi)
		_mist_mats.append(mat)


func _process(delta: float) -> void:
	clock += delta
	for mm in _mist_mats:
		mm.set_shader_parameter("t", clock)
	for r: Array in _rotors:
		var n: Node3D = r[0]
		var base: Transform3D = r[3]
		n.transform = Transform3D(base.basis.rotated(r[1], clock * float(r[2]) / 60.0 * TAU), base.origin)
	var g: Dictionary = place.get("gondola", {})
	if not _cabins.is_empty():
		var a: Array = g["a"]
		var b: Array = g["b"]
		var pa := Vector3(a[0], a[1], a[2])
		var pb := Vector3(b[0], b[1], b[2])
		var period := float(g.get("period", 70.0))
		for c: Array in _cabins:
			var f := fposmod(clock / period + float(c[2]), 1.0)
			# out on one cable and back on the other: a loop of two runs
			var along := f * 2.0 if f < 0.5 else 2.0 - f * 2.0
			var off := Vector3(0.0, 0.0, 0.0) if f < 0.5 else Vector3(g.get("return", [0.0, 0.0, 6.0])[0], 0.0, g.get("return", [0.0, 0.0, 6.0])[2])
			var p := pa.lerp(pb, along)
			# the cable sags towards the middle of the span
			p.y -= float(g.get("sag", 12.0)) * 4.0 * along * (1.0 - along)
			(c[0] as Node3D).position = p - global_position + off


func set_light(which: String) -> void:
	light = which
	var d: Dictionary = load(LIGHTING).call("light_data", which)
	load(LIGHTING).call("apply_materials", self, which)
	_make_mist(d)
	if has_node("Crowd"):
		get_node("Crowd").call("sync_light")


## The light for a tier ("low", "medium", "high" or "ultra") and a light
## ("morning_mist" or "late_afternoon"; empty: current_light()).
static func make_lighting(tier: String, which: String = "") -> Node3D:
	if which.is_empty():
		which = current_light()
	if not RenderProfile.TIERS.has(tier):
		tier = "high"
	var profile: Dictionary = RenderProfile.resolve({"gfx_preset": tier})
	return load(LIGHTING).call("build", profile, which)
