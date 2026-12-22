extends Node3D
## How skills read on screen (DESIGN.md section 4B "On screen" column), drawn
## with plain shapes in white, ember and teal until the effects slice (S7 fx/)
## restyles them. One per car, made by the skill runner as the car's child.
## Every call is cheap and safe headless.

const WHITE := Color(1.0, 1.0, 1.0)
const EMBER := Color(1.0, 0.48, 0.1)
const TEAL := Color(0.1, 0.9, 0.82)
## Seconds the tell glyph shows (the design's 0.2 s), and the afterimage fades.
const TELL_TIME := 0.2
const AFTERIMAGE_TIME := 0.5
const FLARE_TIME := 0.35
const POPUP_TIME := 1.0

var _car: Node3D
var _glyph: MeshInstance3D
var _glyph_left := 0.0
var _shell: MeshInstance3D
var _plates: Array[MeshInstance3D] = []
var _ribbons: Array[MeshInstance3D] = []
var _brake_bars: Array[MeshInstance3D] = []
var _streaks: Array[MeshInstance3D] = []
var _tail: MeshInstance3D
var _tail_left := 0.0
var _flare: MeshInstance3D
var _flare_left := 0.0
var _pads: Array[MeshInstance3D] = []
var _ring: MeshInstance3D
var _scan: MeshInstance3D
var _arc: MeshInstance3D
var _arc_from: Node3D = null
var _popup: Label3D
var _popup_left := 0.0
var _afterimages: Array = []
var _marks := {}
## Names of effects showing now, for tests and screenshots.
var showing := {}


func setup(car: Node3D) -> void:
	_car = car
	name = "SkillFx"
	var hl := 2.1
	_glyph = _mesh(_diamond(), WHITE, Vector3(0.0, 2.0, 0.0))
	_shell = _mesh(_box(Vector3(2.1, 1.3, 4.5)), Color(0.85, 0.95, 1.0, 0.35), Vector3(0.0, 0.1, 0.0))
	for side in [-1.0, 1.0]:
		for z in [-1.3, -0.45, 0.4, 1.25]:
			var plate := _mesh(_hexes(), Color(1, 1, 1, 0.8), Vector3(side * 1.02, 0.2, z))
			plate.rotation_degrees = Vector3(0.0, 0.0, 90.0)
			_plates.append(plate)
		_ribbons.append(_mesh(_box(Vector3(0.18, 0.06, 5.5)), TEAL, Vector3(side * 0.35, -0.1, hl + 2.75)))
		_brake_bars.append(_mesh(_box(Vector3(0.55, 0.07, 0.07)), WHITE, Vector3(side * 0.55, 0.25, hl + 0.05)))
		_streaks.append(_mesh(_box(Vector3(0.05, 0.05, 9.0)), WHITE, Vector3(side * 1.3, 0.5, -1.0)))
	for i in 4:
		var x := -0.8 if i % 2 == 0 else 0.8
		var z := -1.35 if i < 2 else 1.35
		_pads.append(_mesh(_cylinder(0.42, 0.06), WHITE, Vector3(x, -0.45, z)))
	_tail = _mesh(_box(Vector3(1.5, 0.12, 0.08)), EMBER, Vector3(0.0, 0.25, hl + 0.06))
	_flare = _mesh(_sphere(0.6), WHITE, Vector3(0.0, 0.2, hl + 0.4))
	_ring = _mesh(_torus(2.0, 2.3), WHITE, Vector3.ZERO)
	_ring.top_level = true
	_scan = _mesh(_box(Vector3(3.0, 0.12, 1.0)), Color(1, 1, 1, 0.8), Vector3.ZERO)
	_arc = _mesh(_box(Vector3(0.12, 0.12, 1.0)), TEAL, Vector3.ZERO)
	_arc.top_level = true
	_popup = Label3D.new()
	_popup.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_popup.no_depth_test = true
	_popup.font_size = 64
	_popup.outline_size = 12
	_popup.modulate = WHITE
	_popup.position = Vector3(0.0, 2.6, 0.0)
	_popup.visible = false
	add_child(_popup)


## The 0.2 s white glyph over the car before a triggered skill acts.
func tell() -> void:
	_glyph_left = TELL_TIME
	_glyph.visible = true
	showing["tell"] = true


func afterimage(xf: Transform3D) -> void:
	var m := _mesh(_box(Vector3(1.9, 1.0, 4.2)), Color(1, 1, 1, 0.5), Vector3.ZERO)
	m.top_level = true
	m.global_transform = xf
	m.visible = true
	_afterimages.append([m, AFTERIMAGE_TIME])
	showing["afterimage"] = true


func translucent(on: bool) -> void:
	_shell.visible = on
	showing["translucent"] = on


func plates(on: bool) -> void:
	for p in _plates:
		p.visible = on
	showing["plates"] = on


func forked_ribbon(on: bool) -> void:
	for r in _ribbons:
		r.visible = on
	showing["forked_ribbon"] = on


func brake_bars(on: bool) -> void:
	for b in _brake_bars:
		b.visible = on
	showing["brake_bars"] = on


func streaks(on: bool) -> void:
	for s in _streaks:
		s.visible = on
	showing["streaks"] = on


func pads_flare(on: bool) -> void:
	for p in _pads:
		p.visible = on
	showing["pads_flare"] = on


func tail_glow(cells: float) -> void:
	_tail_left = 0.6 + cells
	_tail.visible = true
	showing["tail_glow"] = true


func flare_tail() -> void:
	_flare_left = FLARE_TIME
	_flare.visible = true
	showing["flare"] = true


func ring(on: bool, at: Vector3) -> void:
	_ring.visible = on
	if on:
		_ring.global_position = at + Vector3.UP * 0.05
	showing["ring"] = on


func scan(on: bool, reach: float) -> void:
	_scan.visible = on and reach > 0.1
	if _scan.visible:
		_scan.scale = Vector3(1.0, 1.0, reach)
		_scan.position = Vector3(0.0, -0.2, -2.1 - reach * 0.5)
	showing["scan"] = on


func arc(on: bool, from: Node3D) -> void:
	_arc_from = from if on else null
	_arc.visible = on and from != null and is_instance_valid(from)
	showing["arc"] = on


## The ember outline and countdown pip on a car marked by an Ion Lance.
func mark(target: Node3D, on: bool, left: float) -> void:
	if target == null or not is_instance_valid(target):
		return
	var key := target.get_instance_id()
	if not on:
		if _marks.has(key):
			(_marks[key] as Node).queue_free()
			_marks.erase(key)
		showing["mark"] = not _marks.is_empty()
		return
	if not _marks.has(key):
		var holder := Node3D.new()
		holder.name = "IonMark"
		var outline := MeshInstance3D.new()
		outline.mesh = _box(Vector3(2.4, 1.6, 4.8))
		outline.material_override = _material(Color(EMBER.r, EMBER.g, EMBER.b, 0.6))
		outline.position = Vector3(0.0, 0.6, 0.0)
		holder.add_child(outline)
		var pip := Label3D.new()
		pip.name = "Pip"
		pip.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		pip.no_depth_test = true
		pip.font_size = 200
		pip.outline_size = 24
		pip.modulate = EMBER
		pip.position = Vector3(0.0, 2.8, 0.0)
		holder.add_child(pip)
		target.add_child(holder)
		_marks[key] = holder
	var pip_label := (_marks[key] as Node).get_node("Pip") as Label3D
	pip_label.text = "%d" % ceili(maxf(left, 0.0))
	showing["mark"] = true


func popup(text: String) -> void:
	_popup.text = text
	_popup.visible = true
	_popup_left = POPUP_TIME
	showing["popup"] = true


func _process(delta: float) -> void:
	_tick(delta)


func _tick(delta: float) -> void:
	if _glyph_left > 0.0:
		_glyph_left -= delta
		_glyph.rotate_y(delta * 8.0)
		if _glyph_left <= 0.0:
			_glyph.visible = false
			showing["tell"] = false
	if _flare_left > 0.0:
		_flare_left -= delta
		if _flare_left <= 0.0:
			_flare.visible = false
			showing["flare"] = false
	if _tail_left > 0.0:
		_tail_left -= delta
		if _tail_left <= 0.0:
			_tail.visible = false
			showing["tail_glow"] = false
	if _popup_left > 0.0:
		_popup_left -= delta
		if _popup_left <= 0.0:
			_popup.visible = false
			showing["popup"] = false
	for a: Array in _afterimages.duplicate():
		a[1] -= delta
		if a[1] <= 0.0:
			(a[0] as Node).queue_free()
			_afterimages.erase(a)
	if _arc.visible and _arc_from != null and is_instance_valid(_arc_from) and _car != null:
		var from := _arc_from.global_position + Vector3.UP * 0.8
		var to := _car.global_position + Vector3.UP * 0.8
		var length := from.distance_to(to)
		if length > 0.5:
			_arc.global_transform = Transform3D(Basis.looking_at((to - from).normalized(), Vector3.UP).scaled(Vector3(1, 1, length)), (from + to) * 0.5)


func _mesh(mesh: Mesh, color: Color, pos: Vector3) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = _material(color)
	m.position = pos
	m.visible = false
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)
	return m


func _material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	if color.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.emission_enabled = true
	mat.emission = Color(color.r, color.g, color.b)
	mat.emission_energy_multiplier = 1.5
	return mat


func _box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


func _sphere(r: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	return s


func _cylinder(r: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	return c


func _torus(inner: float, outer: float) -> TorusMesh:
	var t := TorusMesh.new()
	t.inner_radius = inner
	t.outer_radius = outer
	return t


## The tell glyph: a white octahedron (a diamond from every side).
func _diamond() -> SphereMesh:
	var p := SphereMesh.new()
	p.radius = 0.4
	p.height = 0.8
	p.radial_segments = 4
	p.rings = 2
	return p


## Hexagon plates along a flank: thin six-sided prisms in a row.
func _hexes() -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = 0.42
	c.bottom_radius = 0.42
	c.height = 0.04
	c.radial_segments = 6
	return c
