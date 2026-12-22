@tool
extends EditorScenePostImport
## Import script for track scenes (tracks/<id>/track.glb and track_low.glb).
## Set as import_script/path in their .import files by setup_imports.gd.
##
## - every mesh surface whose material is named <name> gets
##   tracks/<id>/materials/<name>.tres (phones: materials/low/<name>.tres when
##   it exists), so the scene carries the place's own shaders
## - shadows: on phones (track_low) no world mesh casts (car only, design
##   section 7); on desktop the road, ground, water and paint do not cast
## - parts named *_near are small props: they fade out of view at the tier's
##   draw distance (phones 260 m, desktop 900 m); no dithered fade (no noise)
## - -colonly bodies (made by Godot) get meta "surface" (road, gravel, wall...)
##   and the groups the grey track uses: unleashed_ground / unleashed_wall
## - the root gets the place script tracks/<id>/place.gd when it exists
##   (turbines and their shadows)

const NEAR_RANGE_LOW := 260.0
const NEAR_RANGE_HIGH := 900.0
const NO_SHADOW := ["road", "runoff", "kerb", "gravel", "paint", "marks", "verge", "terrain", "water", "pools",
		"mountains", "turbine", "dykes"]


func _post_import(scene: Node) -> Object:
	var src := get_source_file()
	var dir := src.get_base_dir()
	var low := src.get_file().get_basename().ends_with("_low")
	var count := [0, 0]
	_walk(scene, dir, low, count)
	var place := dir.path_join("place.gd")
	if ResourceLoader.exists(place):
		scene.set_script(load(place))
	scene.set_meta("track_variant", "low" if low else "high")
	print("track import %s: %d meshes, %d materials replaced" % [src, count[0], count[1]])
	return scene


func _walk(node: Node, dir: String, low: bool, count: Array) -> void:
	if node is MeshInstance3D:
		_mesh(node as MeshInstance3D, dir, low, count)
	elif node is StaticBody3D:
		var surface := String(node.name).get_slice("_", 0)
		node.set_meta("surface", surface)
		node.add_to_group("unleashed_wall" if surface == "wall" else "unleashed_ground", true)
		# collide from both sides: a body never slips through a face seen from behind
		for c in node.get_children():
			if c is CollisionShape3D and (c as CollisionShape3D).shape is ConcavePolygonShape3D:
				((c as CollisionShape3D).shape as ConcavePolygonShape3D).backface_collision = true
	for c in node.get_children():
		_walk(c, dir, low, count)


func _mesh(mi: MeshInstance3D, dir: String, low: bool, count: Array) -> void:
	count[0] += 1
	var nm := String(mi.name)
	if nm.begins_with("line_"):
		# the centre and racing line edge loops are data, not scenery
		mi.visible = false
		return
	var mesh := mi.mesh
	if mesh != null:
		for k in mesh.get_surface_count():
			var mat := mesh.surface_get_material(k)
			if mat == null:
				continue
			var mname := mat.resource_name
			var path := dir.path_join("materials/low/%s.tres" % mname) if low else ""
			if path.is_empty() or not ResourceLoader.exists(path):
				path = dir.path_join("materials/%s.tres" % mname)
			if ResourceLoader.exists(path):
				mesh.surface_set_material(k, load(path))
				count[1] += 1
	var cast := not low
	for key: String in NO_SHADOW:
		if nm.contains(key):
			cast = false
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if nm.ends_with("_near"):
		mi.visibility_range_end = NEAR_RANGE_LOW if low else NEAR_RANGE_HIGH
		mi.visibility_range_end_margin = 10.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	mi.gi_mode = GeometryInstance3D.GI_MODE_STATIC
