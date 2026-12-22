extends Node3D
## Desktop rocks and dry scrub round Saltline: the scanned models of
## scatter.glb (art_src/tracks/saltline/build_scatter.py) placed from
## scatter.json (build_saltline.py scatter_plan, a density map), one
## MultiMesh per kind and 250 m cell so the cells beyond their draw distance
## cost nothing. No collision: everything sits beyond the barriers.

const SCATTER_JSON := "res://games/unleashed/tracks/saltline/scatter.json"
const SCATTER_GLB := "res://games/unleashed/tracks/saltline/scatter.glb"
const CELL := 250.0
## [mesh name, scale factor, draw distance m, casts shadow]
const KINDS := [["rock_0", 0.8, 700.0, true], ["rock_1", 1.6, 450.0, true], ["scrub_0", 2.2, 260.0, false]]

var count := 0
var multimeshes := 0


static func load_items() -> Array:
	if not FileAccess.file_exists(SCATTER_JSON):
		return []
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(SCATTER_JSON))
	return (d as Dictionary).get("items", []) if d is Dictionary else []


func _ready() -> void:
	if not ResourceLoader.exists(SCATTER_GLB):
		return
	var src: Node = (load(SCATTER_GLB) as PackedScene).instantiate()
	var meshes := {}
	for mi: Node in src.find_children("*", "MeshInstance3D", true, false):
		meshes[String(mi.name)] = (mi as MeshInstance3D).mesh
	src.free()
	var cells := {}
	for it: Array in load_items():
		var key := Vector3i(int(it[5]), floori(float(it[0]) / CELL), floori(float(it[2]) / CELL))
		if not cells.has(key):
			cells[key] = []
		(cells[key] as Array).append(it)
	for key: Vector3i in cells:
		var kind: Array = KINDS[key.x]
		var mesh: Mesh = meshes.get(kind[0])
		if mesh == null:
			continue
		var list: Array = cells[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = list.size()
		var centre := Vector3.ZERO
		for it: Array in list:
			centre += Vector3(it[0], it[1], it[2])
		centre /= list.size()
		for k in list.size():
			var it: Array = list[k]
			var sc := float(it[4]) * float(kind[1])
			var b := Basis(Vector3.UP, float(it[3])).scaled(Vector3(sc, sc * (0.8 + 0.4 * fposmod(float(it[3]) * 3.7, 1.0)), sc))
			mm.set_instance_transform(k, Transform3D(b, Vector3(it[0], it[1], it[2]) - centre))
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "%s_%d_%d" % [kind[0], key.y, key.z]
		mmi.position = centre
		mmi.multimesh = mm
		mmi.visibility_range_end = float(kind[2])
		mmi.visibility_range_end_margin = 30.0
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if kind[3] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
		count += list.size()
		multimeshes += 1
