extends "res://games/unleashed/tests/car_gen_test.gd"
## The generated car test for a ready made car (art_src/cars/sketchfab): every check of
## car_gen_test.gd except the two that measure flaws only a generator makes. In their place:
## reflections: the hood and flank may be at most 1.8 times as wavy as the author drew them
## (a drawn crease is not a flaw; losing the author's surface while simplifying is);
## the rear: panels drawn as separate sheets have open edges by design, so instead no two
## surfaces may lie closer than 2 mm over each other where the chase camera sees them (they flicker);
## the specks rule stays as it is. And the look file must credit the author and the licence.
## Final line: CARGEN PASS <n> checks / CARGEN FAIL <reason>. Run like car_gen_test.gd.
##
## Hover cars (look data drive_type "hover", art_src/cars/sketchfab/tools/sf_hover.py): every check that is not
## about wheels runs unchanged. The wheel checks become pad checks modelled on Skiff's in car_look_test.gd: four
## separate pad nodes, each pivot at the centre of its pad face (5 mm, as a wheel's on its axle), on the car code's
## mounts at the hover ride height, carrying the emitter (hover_glow), the white lip (rim_light) and the badge cap,
## in every level of detail; no wheel nodes at any role or tier; the tyre slot is not asked for; the car's lowest
## point is the pad faces and its roof is as high above the road as a wheeled car's may be.

const FLICKER_MAX_CM2 := 25.0
const HOVER_DEFAULTS := "res://games/unleashed/hover/hover_defaults.json"
const PAD_MOUNT := Vector2(0.82, 1.35)
const PAD_NAMES := ["pad_fl", "pad_fr", "pad_rl", "pad_rr"]
const PAD_SLOTS := ["hover_glow", "rim_light", "badge_cap"]


func _is_hover(data: Dictionary) -> bool:
	return str(data.get("drive_type", "wheels")) == "hover"


func _roles(data: Dictionary) -> void:
	if not _is_hover(data):
		super(data)
		return
	for tier: String in TIERS:
		for role: String in ROLES:
			var look := CarLook.make(car, role, tier)
			var m := look.get_node_or_null(CarLook.MODEL_NAME)
			ok(m != null, "no model for %s %s" % [role, tier])
			ok(str(look.get_meta("car_id", "")) == car, "look carries the wrong id at %s %s" % [role, tier])
			ok(CarLook.wheel_nodes(look).is_empty(), "a hover car reports wheel nodes at %s %s" % [role, tier])
			var n_pads := 0
			for pn: String in PAD_NAMES:
				if m != null and m.find_child(pn, true, false) != null:
					n_pads += 1
			ok(n_pads == 4, "not four pads at %s %s" % [role, tier])
			var cabin := m.find_child("cabin", true, false) if m != null else null
			if cabin != null:
				ok((cabin as Node3D).visible == (role == "camera" or role == "garage"), "cabin shown on a %s car" % role)
			look.free()
	var lk := CarLook.make(car, "camera", "high")
	root.add_child(lk)
	CarLook.set_paint(lk, Color("#8c1d24"))
	ok(CarLook.paint_of(lk).is_equal_approx(Color("#8c1d24")), "set_paint did not take")
	CarLook.set_lights(lk, {"lights_on": true, "brake": true})
	ok(bool(CarLook.light_state(lk).get("brake", false)), "set_lights did not take")
	var own: Dictionary = lk.get_meta("light_materials", {})
	ok(own.has("blade_light") and own.has("brake"), "the light bar and brake lamps are not driven by set_lights")
	ok(lk.get_node_or_null(CarLook.LIGHT_NAME) != null, "no real headlight at High")
	CarLook.set_role(lk, "far")
	ok(int(lk.get_meta("lod", -1)) == 3, "far role is not LOD3")
	lk.free()


func _wheels(data: Dictionary) -> void:
	if not _is_hover(data):
		super(data)
		return
	_pads(data)


## Four pads: separate nodes named as the look data says, each pivot the centre of its pad face, on the mounts
## at the ride height (the tolerances of Skiff's checks in car_look_test.gd), with the emitter, the lip ring and
## the badge cap, in every level of detail and the top model.
func _pads(data: Dictionary) -> void:
	var names: Array = (data.get("nodes", {}) as Dictionary).get("pads", [])
	ok(names == PAD_NAMES, "a hover car needs the pad nodes %s, has %s" % [str(PAD_NAMES), str(names)])
	ok((data.get("nodes", {}) as Dictionary).get("wheels", [1]) == [], "a hover car lists wheel nodes")
	var face := _hover_ride_height()
	ok(absf(face - float(data.get("pad_face_height", 0.0))) < 0.03, "pad_face_height %s is not the hover ride height %.3f" % [str(data.get("pad_face_height")), face])
	var mounts: Array = data.get("pad_mounts", [])
	ok(mounts.size() == 2 and absf(float(mounts[0]) - PAD_MOUNT.x) < 0.001 and absf(float(mounts[1]) - PAD_MOUNT.y) < 0.001, "pad_mounts %s are not the car code's %s" % [str(mounts), str(PAD_MOUNT)])
	var files: Array = (data["lods"] as Array).duplicate()
	files.append_array((data.get("top_models", {}) as Dictionary).values())
	for p: String in files:
		if not ResourceLoader.exists(p):
			continue
		var n := (load(p) as PackedScene).instantiate()
		for pn: String in PAD_NAMES:
			var node := n.find_child(pn, true, false) as Node3D
			ok(node != null, "%s has no pad node %s" % [p.get_file(), pn])
			if node == null:
				continue
			var found := {}
			for mi: MeshInstance3D in _meshes(node, []):
				for i in mi.mesh.get_surface_count():
					found[_surface_slot(mi.mesh, i)] = true
			for need: String in PAD_SLOTS:
				if need == "badge_cap" and p == str(data["lods"][3]):
					continue    # no badges on the far level, as on the body
				ok(found.has(need), "%s %s has no %s surface" % [p.get_file(), pn, need])
		n.free()
	var look := CarLook.make(car, "camera", "high")
	root.add_child(look)
	var seen := {}
	for i in PAD_NAMES.size():
		var pad := look.find_child(PAD_NAMES[i], true, false) as Node3D
		ok(pad != null, "pad node %s missing from the look" % PAD_NAMES[i])
		if pad == null:
			continue
		ok(not seen.has(pad.get_instance_id()), "a pad node is shared")
		seen[pad.get_instance_id()] = true
		# the mesh hangs from the node so the pivot is the centre of the pad face: centred across, its lowest point on the pivot
		var box := AABB()
		var have := false
		for mi: MeshInstance3D in _meshes(pad, []):
			var b := mi.mesh.get_aabb() if mi == pad else _rel(mi, pad) * mi.mesh.get_aabb()
			box = b if not have else box.merge(b)
			have = true
		var c := box.get_center()
		print("  %s pivot from its face centre: %.1f mm across, %.1f mm along, face %.1f mm below" % [pad.name, c.x * 1000, c.z * 1000, box.position.y * 1000])
		ok(have and absf(c.x) < 0.005 and absf(c.z) < 0.005 and absf(box.position.y) < 0.005, "%s pivot is not the centre of its pad face (%s)" % [pad.name, str(box)])
		var gp := _rel(pad, look).origin
		ok((gp.z < 0.0) == (i < 2), "%s is not on its end of the car (front pads to the nose, -Z)" % pad.name)
		ok((gp.x < 0.0) == (i % 2 == 0), "%s is on the wrong side" % pad.name)
		ok(absf(absf(gp.x) - PAD_MOUNT.x) < 0.05 and absf(absf(gp.z) - PAD_MOUNT.y) < 0.05, "%s at %s is not on the car code's mount %s" % [pad.name, str(gp), str(PAD_MOUNT)])
		ok(absf(gp.y - face) < 0.03, "%s face at %.3f m, not the hover ride height %.3f" % [pad.name, gp.y, face])
		# tilts on its own, about its own pivot
		var before := pad.transform
		pad.rotate_object_local(Vector3.RIGHT, 0.2)
		ok(not pad.transform.is_equal_approx(before) and pad.transform.origin.is_equal_approx(before.origin), "%s does not tilt about its pivot" % pad.name)
		pad.transform = before
	ok(CarLook.wheel_nodes(look).is_empty(), "a hover car reports wheel nodes")
	CarLook.spin_wheels(look, 1.0)    # no wheels: must do nothing and not fail
	look.free()


func _slots(data: Dictionary) -> void:
	if not _is_hover(data):
		super(data)
		return
	var slots: Array = data["slots"]
	var need_slots: Array = NEED_SLOTS.duplicate()
	need_slots.erase("tyre")
	need_slots.append("hover_glow")
	for lvl in 3:
		var scene := load(str(data["lods"][lvl])) as PackedScene
		var n := scene.instantiate()
		var found := {}
		for mi: MeshInstance3D in _meshes(n, []):
			for i in mi.mesh.get_surface_count():
				var sl := _surface_slot(mi.mesh, i)
				found[sl] = true
				ok(sl in slots, "LOD%d surface '%s' is not a slot of the look" % [lvl, sl])
				if sl in BADGE_SLOTS:
					var uv: PackedVector2Array = mi.mesh.surface_get_arrays(i)[Mesh.ARRAY_TEX_UV]
					var lo := Vector2(9, 9)
					var hi := Vector2(-9, -9)
					for p in uv:
						lo = lo.min(p)
						hi = hi.max(p)
					ok(lo.distance_to(Vector2.ZERO) < 0.02 and hi.distance_to(Vector2.ONE) < 0.02, "LOD%d %s UV spans %s..%s, not 0..1" % [lvl, sl, lo, hi])
		for need: String in need_slots:
			if need == "lamp_lens" and lvl >= 2:
				continue
			if need == "tail_light" and not bool(data.get("has_tail_strip", true)):
				continue
			ok(found.has(need), "LOD%d has no %s surface" % [lvl, need])
		n.free()
	ok(data.has("badges") and (data["badges"] as Dictionary).has("maker"), "look data lists no badges")
	for k: String in data["badges"]:
		var e: Variant = data["badges"][k]
		if e is Dictionary and (e as Dictionary).has("material"):
			ok(ResourceLoader.exists(CarLook.MAT_DIR + str(e["material"])), "badge cell material missing: " + str(e["material"]))
	for slot: String in (data.get("slot_files", {}) as Dictionary):
		ok(ResourceLoader.exists(CarLook.MAT_DIR + str(data["slot_files"][slot])), "material missing for " + slot)


## Dimensions in car space as for a wheeled car, but floating: the lowest point is the pad faces at the ride
## height, and the roof is no higher above the road than a wheeled car's may be (1.05 to 1.55 m).
func _dimensions(data: Dictionary) -> void:
	if not _is_hover(data):
		super(data)
		return
	var face := _hover_ride_height()
	for lvl in [0, 3]:
		var look := CarLook.make(car, "far" if lvl == 3 else "camera", "high")
		var b := _box(look)
		print("  level %d box: %.3f wide, %.3f high, %.3f long, from y %.3f to %.3f, centre x %.3f z %.3f" % [lvl, b.size.x, b.size.y, b.size.z, b.position.y, b.end.y, b.get_center().x, b.get_center().z])
		ok(absf(b.size.z - 4.2) < 0.06, "length %.3f, not 4.2" % b.size.z)
		ok(b.size.x > 1.75 and b.size.x < 2.2, "width %.3f m (pads included)" % b.size.x)
		ok(b.end.y > 1.05 and b.end.y < 1.55, "roof %.3f m above the road" % b.end.y)
		ok(absf(b.position.y - face) < 0.02, "lowest point %.3f m: the pad faces are not the lowest point at the ride height %.3f" % [b.position.y, face])
		ok(absf(b.get_center().x) < 0.03 and absf(b.get_center().z) < 0.06, "car not centred")
		look.free()


## ride_height() of scripts/car.gd for the hover numbers, as car_look_test.gd works it out.
func _hover_ride_height() -> float:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(HOVER_DEFAULTS))
	var c: Dictionary = (parsed as Dictionary).get("car", {}) if parsed is Dictionary else {}
	ok(not c.is_empty(), "hover/hover_defaults.json unreadable")
	if c.is_empty():
		return 0.55
	return float(c["suspension_rest_length"]) + float(c["wheel_radius"]) - float(c["car_mass"]) * 9.8 * 0.25 / float(c["spring_stiffness"])


func _waviness(data: Dictionary) -> void:
	var src: Dictionary = data.get("source", {})
	ok(str(src.get("author", "")) != "" and str(src.get("licence", "")) != "" and str(src.get("url", "")).begins_with("https://"), "the look data does not credit its author")
	var wav: Dictionary = data.get("waviness", {})
	for key: String in ["hood", "flank"]:
		if not wav.has(key) or wav[key].get("before") == null or wav[key].get("after") == null:
			continue
		var before := float(wav[key]["before"])
		var after := float(wav[key]["after"])
		print("  waviness %s: drawn %.2f deg, shipped %.2f deg" % [key, before, after])
		ok(after <= maxf(2.0, before * 1.8), "%s waviness %.2f deg, drawn %.2f deg" % [key, after, before])


func _rear_edges(data: Dictionary) -> void:
	var n0 := (load(str(data["lods"][0])) as PackedScene).instantiate()
	var body := n0.find_child("body", true, false) as MeshInstance3D
	ok(body != null, "LOD0 has no body mesh")
	if body == null:
		n0.free()
		return
	var faces := PackedVector3Array()
	var cells := {}
	var tris: Array = []
	var zmin := body.mesh.get_aabb().position.z
	for s in body.mesh.get_surface_count():
		var sl := _surface_slot(body.mesh, s)
		if sl.begins_with("badge") or sl in ["glass", "lamp_lens", "tail_lens"]:
			continue
		var arr := body.mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var ii: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		for k in range(0, ii.size() - 2, 3):
			var a := v[ii[k]]
			var b := v[ii[k + 1]]
			var c := v[ii[k + 2]]
			var cr := (c - a).cross(b - a)
			if cr.length() < 1e-9:
				continue
			tris.append([a, b, c, cr.normalized(), cr.length() * 0.5, sl])
			var lo := a.min(b).min(c)
			var hi := a.max(b).max(c)
			for cx in range(floori(lo.x / 0.08), floori(hi.x / 0.08) + 1):
				for cy in range(floori(lo.y / 0.08), floori(hi.y / 0.08) + 1):
					for cz in range(floori(lo.z / 0.08), floori(hi.z / 0.08) + 1):
						var key := Vector3i(cx, cy, cz)
						if not cells.has(key):
							cells[key] = PackedInt32Array()
						(cells[key] as PackedInt32Array).append(tris.size() - 1)
						cells[key] = cells[key]
	n0.free()
	var cam := Vector3(0.0, 2.1, zmin - 6.8)
	var bad := 0.0
	var by := {}
	for i in tris.size():
		var t: Array = tris[i]
		var c: Vector3 = (t[0] + t[1] + t[2]) / 3.0
		if (t[3] as Vector3).dot(cam - c) <= 0.0:
			continue
		var p: Vector3 = c - (t[3] as Vector3) * 0.0020
		var q: Vector3 = c - (t[3] as Vector3) * 0.00005
		for j: int in cells.get(Vector3i(floori(c.x / 0.08), floori(c.y / 0.08), floori(c.z / 0.08)), PackedInt32Array()):
			if j == i or (tris[j][3] as Vector3).dot(t[3]) < 0.5:
				continue
			if Geometry3D.segment_intersects_triangle(q, p, tris[j][0], tris[j][1], tris[j][2]) != null:
				bad += float(t[4]) * 10000.0
				var k2 := "%s over %s" % [t[5], tris[j][5]]
				by[k2] = float(by.get(k2, 0.0)) + float(t[4]) * 10000.0
				break
	print("  surfaces under 2 mm over another, facing the chase camera: %.1f cm2 (limit %.0f) %s" % [bad, FLICKER_MAX_CM2, by])
	ok(bad <= FLICKER_MAX_CM2, "%.1f cm2 of the rear would flicker" % bad)
