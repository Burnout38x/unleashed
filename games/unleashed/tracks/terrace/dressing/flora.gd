extends Node3D
## Terrace Pass's woods and grass tufts, drawn as multimeshes from flora.json
## (written by art_src/tracks/terrace/valley.py):
## - pine woods in masses on the steeper and shaded slopes, lone pines and
##   scrub at their edges: a low pine model near (to 240 m), a crossed
##   silhouette beyond (to 2.6 km); phones draw every twentieth tree, the
##   silhouette only
## - grass tufts along the verges and the wall feet (desktop tiles to 160 m;
##   phones every thirtieth tuft)
## Everything is made here from code: no textures, vertex colours only.

const FLORA_JSON := "res://games/unleashed/tracks/terrace/flora.json"
## Phones draw every PHONE_STRIDE-th tree (measured against the 60,000 limit).
const PHONE_STRIDE := 15

var phone := false


func _ready() -> void:
	if not FileAccess.file_exists(FLORA_JSON):
		return
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FLORA_JSON))
	var trees: Array = d.get("trees", [])
	var tufts: Array = d.get("tufts", [])
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	var mat2 := mat.duplicate() as StandardMaterial3D
	mat2.cull_mode = BaseMaterial3D.CULL_DISABLED
	var Pines: GDScript = load("res://games/unleashed/tracks/shared/flora/flora_pines.gd") if ResourceLoader.exists("res://games/unleashed/tracks/shared/flora/flora_pines.gd") else null
	# flora.json gives each tree its spruce and its scale (valley.py: tall and
	# slender in the masses, worn on the ridges, young at the edges)
	var names := ["tall", "slender", "worn", "young"]
	var rows: Array = []
	for r: Array in trees:
		var kind := names.find(String(r[5])) if r.size() > 5 else 0
		rows.append([r[0], r[1], r[2], r[3], r[4], maxi(kind, 0)])
	if phone:
		# phones: the far level only (4 triangles a tree), every PHONE_STRIDE-th
		# tree, one draw per kind; tufts every thirtieth
		if Pines != null:
			var mat_p: Material = Pines.call("material", true)
			for ti in 3:   # phones: no young spruces (a draw call saved; they are lost at a phone's distance)
				var mine: Array = []
				var k := 0
				for r: Array in rows:
					if int(r[5]) == ti:
						if k % PHONE_STRIDE == 0:
							mine.append(r)
						k += 1
				var tree: String = ["tall", "slender", "worn", "young"][ti]
				_add(Pines.call("mesh", tree, "far"), mine, mat_p, 0.0, 0.0, false)
		else:
			_add(_card(), _every(trees, 20), mat2, 0.0, 0.0, false)
		# (phones: no tufts; their draw call is the workings')
		return
	# desktops: the shared spruces in 50 m tiles with their three levels
	# (near to 60 m, mid to 200 m, far to 2.8 km); tufts in 150 m tiles
	var tuft := _tuft()
	if Pines != null:
		Pines.call("add_wood", self, rows, false, 50.0, true)
	else:
		var pine := _pine()
		var card := _card()
		for tile: Array in _tiles(trees, 300.0):
			_add(pine, tile, mat, 0.0, 420.0, true)
			_add(card, tile, mat2, 380.0, 2800.0, false)
	for tile: Array in _tiles(tufts, 150.0):
		_add(tuft, tile, mat2, 0.0, 160.0, false)


func _tiles(rows: Array, size: float) -> Array:
	var bins := {}
	for r: Array in rows:
		var key := Vector2i(floori(float(r[0]) / size), floori(float(r[2]) / size))
		if not bins.has(key):
			bins[key] = []
		(bins[key] as Array).append(r)
	return bins.values()


func _every(a: Array, n: int) -> Array:
	var out: Array = []
	for k in range(0, a.size(), n):
		out.append(a[k])
	return out


## [x, y, z, yaw, scale] per instance (Godot terms).
func _add(mesh: Mesh, rows: Array, mat: Material, near: float, far: float, shadow: bool) -> void:
	if rows.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = rows.size()
	for k in rows.size():
		var r: Array = rows[k]
		var b := Basis(Vector3.UP, float(r[3])).scaled(Vector3.ONE * float(r[4]))
		mm.set_instance_transform(k, Transform3D(b, Vector3(r[0], r[1], r[2])))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.visibility_range_begin = near
	mi.visibility_range_end = far
	if far > 0.0:
		mi.visibility_range_begin_margin = 20.0 if near > 0.0 else 0.0
		mi.visibility_range_end_margin = 20.0
	mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF if not phone else GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow and not phone else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


## A low pine, 10 m at scale 1: a trunk and three stacked six sided cones, darker inside.
func _pine() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_cone(st, 0.22, 0.0, 2.2, 6, Color(0.27, 0.19, 0.12), Color(0.22, 0.15, 0.1))
	var tiers := [[2.9, 1.6, 5.4], [2.3, 4.0, 7.6], [1.5, 6.2, 10.0]]
	for t: Array in tiers:
		_cone(st, t[0], t[1], t[2], 6, Color(0.1, 0.19, 0.11), Color(0.2, 0.3, 0.16))
	st.generate_normals()
	return st.commit()


func _cone(st: SurfaceTool, r: float, y0: float, y1: float, n: int, base: Color, tip: Color) -> void:
	for k in n:
		var a0 := TAU * k / n
		var a1 := TAU * (k + 1) / n
		var p0 := Vector3(cos(a0) * r, y0, sin(a0) * r)
		var p1 := Vector3(cos(a1) * r, y0, sin(a1) * r)
		st.set_color(base)
		st.add_vertex(p0)
		st.set_color(tip)
		st.add_vertex(Vector3(0.0, y1, 0.0))
		st.set_color(base)
		st.add_vertex(p1)


## The far pine: two crossed triangles in the pine's outline.
func _card() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ax: Vector3 in [Vector3(1, 0, 0), Vector3(0, 0, 1)]:
		st.set_normal(Vector3.UP)
		st.set_color(Color(0.1, 0.18, 0.1))
		st.add_vertex(-ax * 2.8 + Vector3(0, 1.2, 0))
		st.set_color(Color(0.18, 0.27, 0.15))
		st.add_vertex(Vector3(0, 10.0, 0))
		st.set_color(Color(0.1, 0.18, 0.1))
		st.add_vertex(ax * 2.8 + Vector3(0, 1.2, 0))
	return st.commit()


## A tuft: five blades leaning out, 0.45 m at scale 1.
func _tuft() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 5:
		var a := TAU * k / 5.0 + 0.4
		var d := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-d.z, 0, d.x) * 0.05
		st.set_normal(Vector3.UP)
		st.set_color(Color(0.2, 0.27, 0.12))
		st.add_vertex(-side)
		st.set_color(Color(0.46, 0.5, 0.26))
		st.add_vertex(d * 0.18 + Vector3(0, 0.45, 0))
		st.set_color(Color(0.2, 0.27, 0.12))
		st.add_vertex(side)
	return st.commit()
