extends SceneTree
const F := preload("res://games/unleashed/driver/fit_check.gd")
const L := preload("res://games/unleashed/cars/car_look.gd")
func _initialize() -> void:
	var look: Node3D = L.make("sf_zenith", "camera", "high")
	for m: MeshInstance3D in look.find_children("*", "MeshInstance3D", true, false):
		for s in m.mesh.get_surface_count():
			var nm: String = m.mesh.surface_get_name(s)
			if nm.contains("glass") or String(m.name) == "cabin":
				var b := AABB(); var first := true
				for v: Vector3 in m.mesh.surface_get_arrays(s)[0]:
					if first: b = AABB(v, Vector3.ZERO); first = false
					else: b = b.expand(v)
				print(m.name, " ", nm, " ", b.position, " to ", b.end)
	var best := []
	for size: float in [0.86, 0.8, 0.76]:
		for rec in [24, 32, 40]:
			for y: float in [0.82, 0.86, 0.9, 0.94]:
				for z: float in [-0.5, -0.4, -0.3, -0.2, -0.1, 0.0, 0.1, 0.2]:
					var r: Dictionary = F.check("sf_zenith", {"hip": [0.0, y, z], "size": size, "recline": rec, "wheel": [0, 0, 0], "seat": false}, false)
					best.append([(r["problems"] as Array).size(), size, rec, y, z, ", ".join(r["problems"])])
	best.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] > b[1]))
	for i in 14: print(str(best[i]).left(300))
	quit()
