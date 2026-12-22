extends SceneTree
## Prints, per car look, where its glass, interior and body are in look space
## (nose -Z, ground y = 0): a starting point for seats.json. Use:
## Godot --headless --path U --script res://games/unleashed/driver/probe_cabin.gd -- blade_gt pip
const CarLook := preload("res://games/unleashed/cars/car_look.gd")

func _initialize() -> void:
	var ids: Array = OS.get_cmdline_user_args()
	if ids.is_empty():
		ids = ["blade_gt", "gen_wedge", "gen_rosso", "gen_coupe", "gen_volt", "bruiser", "pip", "skiff", "blade"]
	CarLook.use_map = false
	for id: String in ids:
		var look := CarLook.make(id, "camera", "high")
		var boxes := {}
		var nodes := []
		_walk(look, look, boxes, nodes)
		print("== ", id, " nodes: ", nodes)
		for k: String in boxes:
			var b: AABB = boxes[k]
			print("  %-14s pos(%.2f %.2f %.2f) end(%.2f %.2f %.2f)" % [k, b.position.x, b.position.y, b.position.z, b.end.x, b.end.y, b.end.z])
		look.free()
	quit()

func _walk(n: Node, root3: Node3D, boxes: Dictionary, nodes: Array) -> void:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		var mi := n as MeshInstance3D
		nodes.append(str(mi.name))
		var xf := _local_xf(mi, root3)
		for s in mi.mesh.get_surface_count():
			var slot := CarLook._slot_of(mi.mesh, s, CarLook._slots(CarLook.look_data(str(root3.get_meta("car_id")))))
			var mat := mi.mesh.surface_get_material(s)
			var raw := mat.resource_name if mat else ""
			var arr := mi.mesh.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var b := AABB()
			var first := true
			for p in v:
				var q := xf * p
				if first:
					b = AABB(q, Vector3.ZERO); first = false
				else:
					b = b.expand(q)
			var key := "%s/%s" % [mi.name, raw if raw != "" else slot]
			if boxes.has(key):
				b = b.merge(boxes[key])
			boxes[key] = b
	for c in n.get_children():
		_walk(c, root3, boxes, nodes)

static func _local_xf(n: Node3D, top: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = n
	while cur != null and cur != top:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf
