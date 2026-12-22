extends Node3D
## The Old Workings in the shared rock kit (tracks/shared/rocks/, ROCKS_NOTE.md):
## slate wall panels down both sides of the gallery and ceiling panels over
## it, a mine mouth at each end, and a few boulders and an outcrop on Weir
## Knoll and at the foot of the spoil tip. Placed from place.json
## ("gallery": the floor line under the roof every 2 m; "rock_props").
## Collision is the track's own (unchanged); these are looks only.
##
## Panels are 6 m long. They are set along chords of the gallery's line at a
## 5.4 m pitch, each wall along its own side, and stretched to overlap the next
## by 0.6 m, so no joint opens on the 28 m bend.

const DIR := "res://games/unleashed/tracks/shared/rocks/"
const PITCH := 5.4
## How far a panel runs past its joint at each end, metres.
const LAP := 0.3

var phone := false


func _flush() -> void:
	for mat: Material in _merge.keys():
		var st: SurfaceTool = _merge[mat]
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	_merge.clear()


func setup(place: Dictionary) -> void:
	var g: Dictionary = place.get("gallery", {})
	var pts: Array = g.get("points", [])
	var lvl := "phone" if phone else "near"
	if pts.size() >= 4 and ResourceLoader.exists(DIR + "wall_1_%s.res" % lvl):
		_gallery(pts, float(g.get("step_m", 2.0)), float(g.get("half_width_m", 6.0)), lvl)
	for r: Array in place.get("rock_props", []):
		var path := DIR + "%s_%s.res" % [r[5], lvl]
		if not ResourceLoader.exists(path):
			continue
		if phone:
			var b := Basis(Vector3.UP, float(r[3])).scaled(Vector3.ONE * float(r[4]))
			_put(load(path), Transform3D(b, Vector3(r[0], r[1], r[2])))
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = load(path)
		mi.position = Vector3(r[0], r[1], r[2])
		mi.rotation.y = float(r[3])
		mi.scale = Vector3.ONE * float(r[4])
		if not phone:
			# the far level from 160 m
			var far := DIR + "%s_far.res" % r[5]
			mi.visibility_range_end = 160.0
			if ResourceLoader.exists(far):
				var mf := MeshInstance3D.new()
				mf.mesh = load(far)
				mf.transform = mi.transform
				mf.visibility_range_begin = 160.0
				mf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(mf)
		add_child(mi)
	_flush()


## The point on the floor line at distance d along it (2 m samples).
func _at(pts: Array, step: float, d: float) -> Vector3:
	var f := clampf(d / step, 0.0, pts.size() - 1.0001)
	var i := int(f)
	var a: Array = pts[i]
	var b: Array = pts[mini(i + 1, pts.size() - 1)]
	return Vector3(a[0], a[1], a[2]).lerp(Vector3(b[0], b[1], b[2]), f - i)


## A frame on the chord from p0 to p1: x along it (with its grade), y up, z to the right.
func _frame(p0: Vector3, p1: Vector3) -> Basis:
	var fwd := (p1 - p0).normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	var up := right.cross(fwd).normalized()
	return Basis(fwd, up, right)


## The foot of a side wall at distance d: z metres right of the floor line.
func _side(pts: Array, step: float, d: float, z: float) -> Vector3:
	var length := (pts.size() - 1) * step
	var b := _frame(_at(pts, step, maxf(0.0, d - 1.0)), _at(pts, step, minf(length, d + 1.0)))
	return _at(pts, step, d) + b.z * z


## One wall panel from d to d1 along the wall at z, LAP longer at both ends.
func _span(mesh: Mesh, pts: Array, step: float, d: float, d1: float, z: float, turned: bool) -> void:
	var a := _side(pts, step, d, z)
	var c := _side(pts, step, d1, z)
	var b := _frame(a, c)
	a -= b.x * LAP
	c += b.x * LAP
	var stretch := Vector3(a.distance_to(c) / 6.0, 1.0, 1.0)
	if turned:
		_put(mesh, Transform3D((b * Basis(Vector3.UP, PI)).scaled_local(stretch), c))
	else:
		_put(mesh, Transform3D(b.scaled_local(stretch), a))


func _gallery(pts: Array, step: float, half: float, lvl: String) -> void:
	var length := (pts.size() - 1) * step
	var walls := [load(DIR + "wall_1_%s.res" % lvl), load(DIR + "wall_2_%s.res" % lvl), load(DIR + "wall_3_%s.res" % lvl)]
	var ceiling: Mesh = load(DIR + "ceiling_%s.res" % lvl)
	var d := 0.0
	var k := 0
	while d < length - 0.5:
		var d1 := minf(d + PITCH, length)
		# Each wall is laid along its own line, not the centre's: on the bend the
		# outer wall is longer and the inner one shorter, so every panel is
		# stretched along its length to reach the next one and LAP past it.
		_span(walls[k % 3], pts, step, d, d1, -half, false)
		_span(walls[(k + 1) % 3], pts, step, d, d1, half, true)
		# the ceiling reaches the longer side's joint
		var p0 := _at(pts, step, d)
		var b := _frame(p0, _at(pts, step, d1))
		var reach := maxf(_side(pts, step, d, -half).distance_to(_side(pts, step, d1, -half)),
			_side(pts, step, d, half).distance_to(_side(pts, step, d1, half)))
		var mid := p0.lerp(_at(pts, step, d1), 0.5)
		var ln := reach + 2.0 * LAP
		_put(ceiling, Transform3D(b.scaled_local(Vector3(ln / 6.0, 1.0, 1.07)), mid - b.x * ln * 0.5))
		d += PITCH
		k += 1
	# the mine mouths: the gallery's inside is +x
	var mouth: Mesh = load(DIR + "mouth_%s.res" % lvl)
	var e0 := _at(pts, step, 0.0)
	var e1 := _at(pts, step, minf(6.0, length))
	_put(mouth, Transform3D(_frame(e0, e1), e0), true)
	var x0 := _at(pts, step, length)
	var x1 := _at(pts, step, maxf(0.0, length - 6.0))
	_put(mouth, Transform3D(_frame(x0, x1), x0), true)


## Phones: every piece is gathered into one mesh per material (two or three
## draws for the whole of the workings, instead of one per panel).
var _merge := {}


func _put(mesh: Mesh, xf: Transform3D, is_mouth := false) -> void:
	if phone:
		for si in mesh.get_surface_count():
			var mat: Material = mesh.surface_get_material(si)
			if not _merge.has(mat):
				var st := SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				_merge[mat] = st
			(_merge[mat] as SurfaceTool).append_from(mesh, si, xf)
		return
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.transform = xf
	if is_mouth:
		# the mouth's timber greyer and darker, its stones' beds level
		var src: Material = mesh.surface_get_material(0)
		if src is ShaderMaterial:
			var m := (src as ShaderMaterial).duplicate() as ShaderMaterial
			m.set_shader_parameter("tint", Color(0.66, 0.62, 0.58))
			m.set_shader_parameter("tri_tilt", 0.0)
			m.set_shader_parameter("tri_tint", Vector3(4.2, 4.1, 4.0))
			mi.material_override = m
	add_child(mi)
