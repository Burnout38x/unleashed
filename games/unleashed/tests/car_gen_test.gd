extends SceneTree
## Headless test of a generated car made game ready (art_src/cars/generated/tools).
## Final line:  CARGEN PASS <n> checks   or   CARGEN FAIL <reason>
## Run: godot --headless --path <project> --script res://games/unleashed/tests/car_gen_test.gd [-- --car blade_gt]
##      (and again with --rendering-method gl_compatibility for the phone renderer)
## Checks: every level loads and builds through cars/car_look.gd at every role and
## tier; four separate wheels with their pivots on their axles (5 mm); the
## material slots; the removed marks are flat in the maps; the download
## budgets; the dimensions; the car stands on the ground; the hood and flank
## reflect a smooth line (waviness at least the look file's factor below the
## generated surface's).

const CarLook := preload("res://games/unleashed/cars/car_look.gd")

const ROLES := ["camera", "near", "far", "garage"]
const TIERS := ["low", "medium", "high", "ultra", "apex"]
const LOD_TARGETS := [80000, 30000, 15000, 5000]
const TOP_TARGET := 250000
const PHONE_BUDGET := 4 * 1024 * 1024
const DESKTOP_BUDGET := 18 * 1024 * 1024
const TOP_BUDGET := 64 * 1024 * 1024
const TEXTURE_KINDS := ["occlusion", "normal", "rough_metal"]
const SET_SIZES := {"phone": 512, "desktop": 2048, "top": 4096}
const NEED_SLOTS := ["paint", "glass", "tyre", "wheel_cover", "blade_light", "tail_light", "lights_on", "brake",
		"lamp_lens", "gloss_black", "badge_emblem", "badge_wordmark", "badge_model", "badge_cap", "badge_plate"]
const BADGE_SLOTS := ["badge_emblem", "badge_wordmark", "badge_model", "badge_cap", "badge_plate"]
const PRIMITIVES := ["BoxMesh", "CylinderMesh", "SphereMesh", "CapsuleMesh", "PlaneMesh", "PrismMesh", "TorusMesh", "QuadMesh"]
const REAL_MAKERS := ["ferrari", "porsche", "lamborghini", "audi", "bmw", "mercedes", "toyota", "honda", "ford",
		"chevrolet", "nissan", "mazda", "mclaren", "aston", "maserati", "lotus", "bugatti", "jaguar", "lexus", "supra", "cayman"]

var checks := 0
var failed := ""
var car := "blade_gt"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--car" and i + 1 < args.size():
			car = args[i + 1]
	print("  renderer: ", RenderingServer.get_current_rendering_method(), " car: ", car)
	var data := CarLook.look_data(car)
	ok(str(data.get("id", "")) == car, "cars/%s.json missing or unreadable (got %s)" % [car, data.get("id", "")])
	if failed.is_empty():
		_levels(data)
		_roles(data)
		_wheels(data)
		_slots(data)
		_maps(data)
		_shares(data)
		_dimensions(data)
		_names(data)
		_waviness(data)
		_rear_edges(data)
	if failed.is_empty():
		print("CARGEN PASS %d checks" % checks)
	else:
		print("CARGEN FAIL ", failed)
	quit(0 if failed.is_empty() else 1)


func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond and failed.is_empty():
		failed = what
		push_error(what)


func _tris(node: Node) -> int:
	var n := 0
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var mesh := (node as MeshInstance3D).mesh
		for s in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(s)
			var idx: Variant = arr[Mesh.ARRAY_INDEX]
			if idx != null and (idx as PackedInt32Array).size() > 0:
				n += (idx as PackedInt32Array).size() / 3
			else:
				n += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	for c in node.get_children():
		n += _tris(c)
	return n


func _meshes(node: Node, out: Array) -> Array:
	if node is MeshInstance3D:
		out.append(node)
	for c in node.get_children():
		_meshes(c, out)
	return out


## Every level (LOD0 to LOD3 and the 250 k model) loads, near its triangle target, no primitive meshes.
func _levels(data: Dictionary) -> void:
	var lods: Array = data["lods"]
	ok(lods.size() == 4, "four levels of detail")
	for i in lods.size():
		var p := str(lods[i])
		ok(ResourceLoader.exists(p), "missing " + p)
		var scene := load(p) as PackedScene
		ok(scene != null, "cannot load " + p)
		if scene == null:
			continue
		var n := scene.instantiate()
		var t := _tris(n)
		print("  %s: %d triangles (target %d)" % [p.get_file(), t, LOD_TARGETS[i]])
		ok(t <= LOD_TARGETS[i] * 1.05 and t >= LOD_TARGETS[i] * 0.6, "%s has %d triangles, target %d" % [p.get_file(), t, LOD_TARGETS[i]])
		for mi: MeshInstance3D in _meshes(n, []):
			ok(not (mi.mesh.get_class() in PRIMITIVES), "primitive mesh in " + p)
		n.free()
	var top := str((data.get("top_models", {}) as Dictionary).get("race_250k", ""))
	ok(ResourceLoader.exists(top), "missing top model " + top)
	if ResourceLoader.exists(top):
		var n2 := (load(top) as PackedScene).instantiate()
		var t2 := _tris(n2)
		print("  %s: %d triangles (target %d)" % [top.get_file(), t2, TOP_TARGET])
		ok(t2 <= TOP_TARGET * 1.05 and t2 >= TOP_TARGET * 0.7, "top model has %d triangles" % t2)
		n2.free()


## CarLook.make at every role and tier; set_role, set_paint and set_lights work.
func _roles(data: Dictionary) -> void:
	for tier: String in TIERS:
		for role: String in ROLES:
			var look := CarLook.make(car, role, tier)
			var m := look.get_node_or_null(CarLook.MODEL_NAME)
			ok(m != null, "no model for %s %s" % [role, tier])
			ok(str(look.get_meta("car_id", "")) == car, "look carries the wrong id at %s %s" % [role, tier])
			ok(CarLook.wheel_nodes(look).size() == 4, "not four wheels at %s %s" % [role, tier])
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


## Four separate wheels, each pivot on its axle within 5 mm, placed where the look data says, on the ground.
func _wheels(data: Dictionary) -> void:
	var look := CarLook.make(car, "camera", "high")
	root.add_child(look)
	var wheels := CarLook.wheel_nodes(look)
	ok(wheels.size() == 4, "four wheel nodes")
	var s := float(data.get("length_m", 4.2)) / float(data.get("model_length", 4.4))
	var r := CarLook.wheel_radius(look)
	var names := ["wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"]
	var seen := {}
	for i in wheels.size():
		var w: Node3D = wheels[i]
		ok(str(w.name) == names[i], "wheel %d is %s" % [i, w.name])
		ok(not seen.has(w.get_instance_id()), "a wheel node is shared")
		seen[w.get_instance_id()] = true
		# the mesh is centred on the node: the pivot is the axle
		var box := AABB()
		var have := false
		for mi: MeshInstance3D in _meshes(w, []):
			var b := mi.mesh.get_aabb() if mi == w else _rel(mi, w) * mi.mesh.get_aabb()
			box = b if not have else box.merge(b)
			have = true
		var c := box.get_center()
		print("  %s pivot offset from the mesh centre: %.1f %.1f %.1f mm" % [w.name, c.x * 1000, c.y * 1000, c.z * 1000])
		ok(have and absf(c.y) < 0.005 and absf(c.z) < 0.005 and absf(c.x) < 0.005, "%s pivot is %s from its axle" % [w.name, c])
		var gp := _rel(w, look).origin
		# front wheels toward -Z (the nose), left wheels toward -X
		ok((gp.z < 0.0) == (i < 2), "%s is on the wrong axle" % w.name)
		ok((gp.x < 0.0) == (i % 2 == 0), "%s is on the wrong side" % w.name)
		var want: Dictionary = (data.get("model_wheels", {}) as Dictionary).get(names[i], {})
		var ri := float(want.get("radius", r / s)) * s
		ok(absf(gp.y - ri) < 0.012, "%s centre %.3f m up, radius %.3f: not on the ground" % [w.name, gp.y, ri])
		if not want.is_empty():
			var exp := Vector3(-float(want["x"]), float(want["y"]), -float(want["z"])) * s
			ok(gp.distance_to(exp) < 0.005, "%s at %s, look data says %s" % [w.name, gp, exp])
		# spins and steers on its own
		var before := w.transform
		w.rotate_object_local(Vector3.RIGHT, 0.5)
		ok(not w.transform.is_equal_approx(before), "%s does not turn" % w.name)
		w.transform = before
	CarLook.spin_wheels(look, 1.0)
	look.free()


## The transform of node relative to an ancestor (works outside the tree).
func _rel(node: Node, ancestor: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n := node
	while n != null and n != ancestor:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf


func _surface_slot(mesh: Mesh, i: int) -> String:
	var mat := mesh.surface_get_material(i)
	var n := mat.resource_name if mat != null else ""
	if n == "" and mesh is ArrayMesh:
		n = (mesh as ArrayMesh).surface_get_name(i)
	return n.to_lower().get_slice(".", 0)


## The slots: every surface names one of the look's slots; the needed ones are there; badge spots carry UV 0..1.
func _slots(data: Dictionary) -> void:
	var slots: Array = data["slots"]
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
		for need: String in NEED_SLOTS:
			if need == "lamp_lens" and lvl >= 2:
				continue
			if need == "tail_light" and not bool(data.get("has_tail_strip", true)):
				continue    # the lamp covers stop at LOD1; LOD2 and LOD3 show the lamp elements bare
			ok(found.has(need), "LOD%d has no %s surface" % [lvl, need])
		n.free()
	ok(data.has("badges") and (data["badges"] as Dictionary).has("maker"), "look data lists no badges")
	for k: String in data["badges"]:
		var e: Variant = data["badges"][k]
		if e is Dictionary and (e as Dictionary).has("material"):
			ok(ResourceLoader.exists(CarLook.MAT_DIR + str(e["material"])), "badge cell material missing: " + str(e["material"]))
	for slot: String in (data.get("slot_files", {}) as Dictionary):
		ok(ResourceLoader.exists(CarLook.MAT_DIR + str(data["slot_files"][slot])), "material missing for " + slot)


## The maps: the right sizes; where the generated marks were, the normal map is flat and the occlusion even.
func _maps(data: Dictionary) -> void:
	for kind: String in TEXTURE_KINDS:
		for set_name: String in SET_SIZES:
			var p := str((data[kind] as Dictionary)[set_name])
			var t := load(p) as Texture2D
			ok(t != null and t.get_width() == SET_SIZES[set_name] and t.get_height() == SET_SIZES[set_name], "%s %s is not %d square" % [kind, set_name, SET_SIZES[set_name]])
	var zones: Array = data.get("removed_marks", [])
	ok(zones.size() > 0, "look data lists no removed marks")
	var img := (load(str(data["normal"]["top"])) as Texture2D).get_image()
	if img.is_compressed():
		img.decompress()
	var aoi := (load(str(data["occlusion"]["top"])) as Texture2D).get_image()
	if aoi.is_compressed():
		aoi.decompress()
	var worst := 0.0
	for z: Dictionary in zones:
		var uv: Array = z["uv"]
		var tilt_max := 0.0
		var lo := 1.0
		var hi := 0.0
		for yy in 12:
			for xx in 12:
				var u := lerpf(float(uv[0]), float(uv[2]), (xx + 0.5) / 12.0)
				var v := lerpf(float(uv[1]), float(uv[3]), (yy + 0.5) / 12.0)
				var c := img.get_pixel(clampi(int(u * img.get_width()), 0, img.get_width() - 1), clampi(int(v * img.get_height()), 0, img.get_height() - 1))
				var nx := c.r * 2.0 - 1.0
				var ny := c.g * 2.0 - 1.0
				tilt_max = maxf(tilt_max, sqrt(nx * nx + ny * ny))
				var a := aoi.get_pixel(clampi(int(u * aoi.get_width()), 0, aoi.get_width() - 1), clampi(int(v * aoi.get_height()), 0, aoi.get_height() - 1)).r
				lo = minf(lo, a)
				hi = maxf(hi, a)
		worst = maxf(worst, tilt_max)
		print("  removed mark at %s: normal tilt %.3f, occlusion range %.2f" % [z["centre"], tilt_max, hi - lo])
		ok(tilt_max < 0.06, "the normal map still carries a mark at %s (tilt %.2f)" % [z["centre"], tilt_max])
	print("  removed marks: %d, largest tilt %.3f" % [zones.size(), worst])


func _file_size(p: String) -> int:
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return 0
	var n := f.get_length()
	f.close()
	return n


## Download shares, counted as car_look_test.gd counts them.
func _shares(data: Dictionary) -> void:
	var phone := 0
	var desktop := 0
	var top := 0
	var lods: Array = data["lods"]
	for i in lods.size():
		var n := _file_size(str(lods[i]))
		desktop += n
		if i >= 1:
			phone += n
	for p: String in (data.get("top_models", {}) as Dictionary).values():
		top += _file_size(p)
	for kind: String in TEXTURE_KINDS:
		var paths: Dictionary = data[kind]
		phone += _file_size(str(paths["phone"]))
		desktop += _file_size(str(paths["phone"])) + _file_size(str(paths["desktop"]))
		top += _file_size(str(paths["top"]))
	print("  shares: phone %.2f MB, desktop %.2f MB, High Detail pack %.2f MB" % [phone / 1048576.0, desktop / 1048576.0, top / 1048576.0])
	ok(phone > 0 and phone <= PHONE_BUDGET, "phone share %d bytes over %d" % [phone, PHONE_BUDGET])
	ok(desktop > 0 and desktop <= DESKTOP_BUDGET, "desktop share %d bytes over %d" % [desktop, DESKTOP_BUDGET])
	ok(top > 0 and top <= TOP_BUDGET, "High Detail share %d bytes over %d" % [top, TOP_BUDGET])


func _box(node: Node, parent: Transform3D = Transform3D.IDENTITY) -> AABB:
	var xf := parent
	if node is Node3D:
		xf = parent * (node as Node3D).transform
	var out := AABB()
	var have := false
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null and not node.has_meta("not_body"):
		out = xf * (node as MeshInstance3D).mesh.get_aabb()
		have = true
	for c in node.get_children():
		var b := _box(c, xf)
		if b.size != Vector3.ZERO:
			out = b if not have else out.merge(b)
			have = true
	return out


## Dimensions in car space: 4.2 m long, nose to -Z, ground at 0, centred; a real coupe's proportions.
func _dimensions(data: Dictionary) -> void:
	for lvl in [0, 3]:
		var look := CarLook.make(car, "far" if lvl == 3 else "camera", "high")
		var b := _box(look)
		print("  level %d box: %.3f wide, %.3f high, %.3f long, from y %.3f, centre x %.3f z %.3f" % [lvl, b.size.x, b.size.y, b.size.z, b.position.y, b.get_center().x, b.get_center().z])
		ok(absf(b.size.z - 4.2) < 0.06, "length %.3f, not 4.2" % b.size.z)
		ok(b.size.x > 1.75 and b.size.x < 2.2, "width %.3f m (mirrors included)" % b.size.x)
		ok(b.size.y > 1.05 and b.size.y < 1.55, "height %.3f m (a sedan with a roof fin reaches 1.5)" % b.size.y)
		ok(absf(b.position.y) < 0.02, "lowest point %.3f m: the car does not stand on the ground" % b.position.y)
		ok(absf(b.get_center().x) < 0.03 and absf(b.get_center().z) < 0.06, "car not centred")
		look.free()
	var w: Dictionary = data.get("model_wheels", {})
	if w.size() == 4:
		var s := float(data["length_m"]) / float(data["model_length"])
		var wb := (absf(float(w["wheel_fl"]["z"])) + absf(float(w["wheel_rl"]["z"]))) * s
		var tr := absf(float(w["wheel_fl"]["x"]) - float(w["wheel_fr"]["x"])) * s
		print("  wheelbase %.3f m, track %.3f m (car space)" % [wb, tr])
		ok(wb > 2.2 and wb < 2.9, "wheelbase %.3f m" % wb)
		ok(tr > 1.4 and tr < 1.75, "track %.3f m" % tr)


## No real maker names in the look data.
func _names(data: Dictionary) -> void:
	var text := FileAccess.get_file_as_string("res://games/unleashed/cars/%s.json" % car).to_lower()
	for real: String in REAL_MAKERS:
		ok(text.find(real) < 0, "look data names a real maker or model: " + real)


## Reflection waviness of LOD0's hood and left flank, measured here on the shipped
## model as art_src/cars/generated/tools/gen_build.py measures it: the median angle
## between the normal averaged over 3 cm and over 15 cm round each point (Blender
## axes: x left, y to the tail, z up; the model's metres before the scale to 4.2 m).
func _waviness(data: Dictionary) -> void:
	var wav: Dictionary = data.get("waviness", {})
	ok(not wav.is_empty(), "look data has no waviness")
	if wav.is_empty():
		return
	var factor := float(wav.get("factor", 1.8))
	var scene := load(str(data["lods"][0])) as PackedScene
	var root_node := scene.instantiate()
	var body := root_node.find_child("body", true, false) as MeshInstance3D
	ok(body != null, "LOD0 has no body mesh")
	if body == null:
		root_node.free()
		return
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	for s in body.mesh.get_surface_count():
		# the paint only: the panel the reflections run over
		if _surface_slot(body.mesh, s) != "paint":
			continue
		var arr := body.mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		# glTF model space (x, y up, z to the nose) to Blender's car space (x, y to the tail, z up)
		for i in v.size():
			pos.append(Vector3(v[i].x, -v[i].z, v[i].y))
			nrm.append(Vector3(n[i].x, -n[i].z, n[i].y))
		# and each triangle's centre with its interpolated normal (a flat panel has few vertices)
		for k in range(0, idx.size() - 2, 3):
			var c := (v[idx[k]] + v[idx[k + 1]] + v[idx[k + 2]]) / 3.0
			var cn := (n[idx[k]] + n[idx[k + 1]] + n[idx[k + 2]]).normalized()
			pos.append(Vector3(c.x, -c.z, c.y))
			nrm.append(Vector3(cn.x, -cn.z, cn.y))
	root_node.free()
	for key: String in ["hood", "flank"]:
		if not wav.has(key) or wav[key].get("before") == null:
			continue
		var before := float(wav[key]["before"])
		var after := _wave(pos, nrm, wav[key]["region"])
		print("  waviness %s: generated %.2f deg, shipped %.2f deg (%.1f times smoother)" % [key, before, after, before / maxf(after, 0.001)])
		# a panel the generator already made fair (under 2 degrees) must stay under 2 degrees; any other must
		# come out at least factor times smoother
		var limit := before / factor if before >= 2.0 else 2.0
		ok(after >= 0.0 and after <= limit, "%s waviness %.2f deg is over %.2f (generated %.2f deg, factor %.1f)" % [key, after, limit, before, factor])


func _wave(pos: PackedVector3Array, nrm: PackedVector3Array, reg: Dictionary) -> float:
	var lo := Vector3(reg["min"][0], reg["min"][1], reg["min"][2])
	var hi := Vector3(reg["max"][0], reg["max"][1], reg["max"][2])
	var axis := int(reg["normal_axis"])
	var nmin := float(reg["normal_min"])
	var p := PackedVector3Array()
	var n := PackedVector3Array()
	# vertices of the region (a split vertex appears once per surface: keep one of each position)
	var seen := {}
	for i in pos.size():
		var q := pos[i]
		if q.x < lo.x or q.y < lo.y or q.z < lo.z or q.x > hi.x or q.y > hi.y or q.z > hi.z:
			continue
		if nrm[i][axis] <= nmin:
			continue
		var key := Vector3i(roundi(q.x * 2000.0), roundi(q.y * 2000.0), roundi(q.z * 2000.0))
		if seen.has(key):
			continue
		seen[key] = true
		p.append(q)
		n.append(nrm[i].normalized())
	if p.size() < 30:
		return -1.0
	var cell := 0.15
	var grid := {}
	for i in p.size():
		var c := Vector3i(floori(p[i].x / cell), floori(p[i].y / cell), floori(p[i].z / cell))
		var cell_list: PackedInt32Array = grid.get(c, PackedInt32Array())
		cell_list.append(i)
		grid[c] = cell_list
	var step := maxi(1, p.size() / 1500)
	var angles: Array[float] = []
	for i in range(0, p.size(), step):
		var c := Vector3i(floori(p[i].x / cell), floori(p[i].y / cell), floori(p[i].z / cell))
		var a3 := Vector3.ZERO
		var a15 := Vector3.ZERO
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				for dz in range(-1, 2):
					var cc := c + Vector3i(dx, dy, dz)
					if not grid.has(cc):
						continue
					for j: int in grid[cc]:
						var d2 := p[i].distance_squared_to(p[j])
						if d2 <= 0.03 * 0.03:
							a3 += n[j] * exp(-d2 / (2.0 * 0.015 * 0.015))
						if d2 <= 0.15 * 0.15:
							a15 += n[j] * exp(-d2 / (2.0 * 0.075 * 0.075))
		angles.append(rad_to_deg(acos(clampf(a3.normalized().dot(a15.normalized()), -1.0, 1.0))))
	angles.sort()
	return angles[angles.size() / 2]


## The rear the player watches all race: on LOD0, the surfaces facing back toward the
## chase camera (the tail's last 0.7 m, normals pointing back) may show only a little
## torn geometry: open edges (a triangle edge with no neighbour, where the camera
## sees past the skin) and folds (two neighbours turned more than 120 degrees from
## each other, which catch light as bright jagged edges). Lengths in metres, model space.
const REAR_TORN_MAX := 1.5
const REAR_SPECKS_MAX := 40
func _rear_edges(data: Dictionary) -> void:
	var scene := load(str(data["lods"][0])) as PackedScene
	var n0 := scene.instantiate()
	var body := n0.find_child("body", true, false) as MeshInstance3D
	if body == null:
		n0.free()
		ok(false, "LOD0 has no body mesh")
		return
	var aabb := body.mesh.get_aabb()
	var z_cut := aabb.position.z + 1.6    # the tail is model -Z: its last 1.6 m, rear glass and deck included
	var keys := {}
	var tris: Array = []
	for s in body.mesh.get_surface_count():
		var sl := _surface_slot(body.mesh, s)
		if sl.begins_with("badge") or sl in ["glass", "lamp_lens", "tail_lens", "interior", "leather"]:
			continue
		var arr := body.mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: Variant = arr[Mesh.ARRAY_INDEX]
		if idx == null:
			continue
		var ii: PackedInt32Array = idx
		for k in range(0, ii.size() - 2, 3):
			var a := v[ii[k]]
			var b := v[ii[k + 1]]
			var c := v[ii[k + 2]]
			if minf(a.z, minf(b.z, c.z)) > z_cut:
				continue
			var nrm := (b - a).cross(c - a)
			if nrm.length() < 1e-10:
				continue
			nrm = nrm.normalized()
			var ids: Array = []
			for p in [a, b, c]:
				var key := Vector3i(roundi(p.x * 2000.0), roundi(p.y * 2000.0), roundi(p.z * 2000.0))
				if not keys.has(key):
					keys[key] = keys.size()
				ids.append(keys[key])
			tris.append([ids, nrm, a, b, c, sl])
	# every triangle of the body (any part) can hide an edge from the chase camera
	var cam := Vector3(0.0, 2.0 * 4.4 / 4.2, aabb.position.z - 6.5 * 4.4 / 4.2)
	var occ: Array = []
	for s in body.mesh.get_surface_count():
		var sl := _surface_slot(body.mesh, s)
		if sl in ["glass", "lamp_lens", "tail_lens"]:
			continue
		var arr := body.mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: Variant = arr[Mesh.ARRAY_INDEX]
		if idx == null:
			continue
		var ii: PackedInt32Array = idx
		for k in range(0, ii.size() - 2, 3):
			var a := v[ii[k]]
			var b := v[ii[k + 1]]
			var c := v[ii[k + 2]]
			if maxf(a.z, maxf(b.z, c.z)) > z_cut + 0.8:
				continue
			occ.append([a, b, c])
	n0.free()
	var cells := {}
	var cell := 0.02
	for oi in occ.size():
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for p: Vector3 in occ[oi]:
			var q := Vector2((p.x - cam.x) / (p.z - cam.z), (p.y - cam.y) / (p.z - cam.z))
			lo = lo.min(q)
			hi = hi.max(q)
		for cx in range(floori(lo.x / cell), floori(hi.x / cell) + 1):
			for cy in range(floori(lo.y / cell), floori(hi.y / cell) + 1):
				var key := Vector2i(cx, cy)
				var lst: PackedInt32Array = cells.get(key, PackedInt32Array())
				lst.append(oi)
				cells[key] = lst
	var edges := {}
	for ti in tris.size():
		var ids: Array = tris[ti][0]
		for e in 3:
			var i0: int = ids[e]
			var i1: int = ids[(e + 1) % 3]
			var ek := Vector2i(mini(i0, i1), maxi(i0, i1))
			if not edges.has(ek):
				edges[ek] = []
			(edges[ek] as Array).append([ti, e])
	var open_len := 0.0
	var fold_len := 0.0
	var by_slot := {}
	for ek: Vector2i in edges:
		var users: Array = edges[ek]
		var t0: Array = tris[users[0][0]]
		var e0: int = users[0][1]
		var pa: Vector3 = t0[2 + e0]
		var pb: Vector3 = t0[2 + (e0 + 1) % 3]
		var length := pa.distance_to(pb)
		var back := (t0[1] as Vector3).dot(cam - pa) > 0.0
		if back and not _seen(pa.lerp(pb, 0.5), cam, occ, cells, cell):
			continue
		if users.size() == 1:
			if back:
				open_len += length
				by_slot[t0[5]] = float(by_slot.get(t0[5], 0.0)) + length
		elif users.size() == 2:
			var t1: Array = tris[users[1][0]]
			if (back or (t1[1] as Vector3).dot(cam - pa) > 0.0) and (t0[1] as Vector3).dot(t1[1]) < -0.5 \
					and _seen(pa.lerp(pb, 0.5), cam, occ, cells, cell):
				fold_len += length
				by_slot["fold " + str(t0[5])] = float(by_slot.get("fold " + str(t0[5]), 0.0)) + length
				if OS.get_environment("GEN_DEBUG") != "" and length > 0.02:
					print("    fold at ", pa, " ", pb, " ", t0[5], "/", tris[users[1][0]][5])
	# saw teeth: a border between two parts (paint and glass, paint and trim, a lamp) that turns
	# sharply back and forth where the camera sees it, a bright jagged line in the light
	var bdirs := {}
	for ek: Vector2i in edges:
		var users: Array = edges[ek]
		if users.size() != 2:
			continue
		var ta: Array = tris[users[0][0]]
		var tb: Array = tris[users[1][0]]
		if ta[5] == tb[5]:
			continue
		if not ((ta[1] as Vector3).dot(cam - (ta[2] as Vector3)) > 0.0 or (tb[1] as Vector3).dot(cam - (tb[2] as Vector3)) > 0.0):
			continue
		var e0: int = users[0][1]
		var pa: Vector3 = ta[2 + e0]
		var pb: Vector3 = ta[2 + (e0 + 1) % 3]
		if OS.get_environment("GEN_NO_OCC") == "" and not _seen(pa.lerp(pb, 0.5), cam, occ, cells, cell):
			continue
		for k in [ek.x, ek.y]:
			if not bdirs.has(k):
				bdirs[k] = []
		(bdirs[ek.x] as Array).append([pb - pa if ta[0][e0] == ek.x else pa - pb, pa.distance_to(pb)])
		(bdirs[ek.y] as Array).append([pa - pb if ta[0][e0] == ek.x else pb - pa, pa.distance_to(pb)])
	var saw_len := 0.0
	for k: int in bdirs:
		var ds: Array = bdirs[k]
		if ds.size() != 2:
			continue
		# both directions point away from the vertex: a straight border has them opposite
		if (ds[0][0] as Vector3).normalized().dot((ds[1][0] as Vector3).normalized()) > -0.5:
			saw_len += (float(ds[0][1]) + float(ds[1][1])) * 0.5
	# speckle: small islands of one part inside another (a fleck of trim on the paint, a
	# shard of paint in the diffuser), seen from the chase camera
	var parent := PackedInt32Array()
	parent.resize(tris.size())
	for i in tris.size():
		parent[i] = i
	for ek: Vector2i in edges:
		var users: Array = edges[ek]
		if users.size() == 2 and tris[users[0][0]][5] == tris[users[1][0]][5]:
			var ra := _root(parent, users[0][0])
			var rb := _root(parent, users[1][0])
			if ra != rb:
				parent[maxi(ra, rb)] = mini(ra, rb)
	var area := {}
	var rep := {}
	for i in tris.size():
		var r := _root(parent, i)
		var tr: Array = tris[i]
		area[r] = float(area.get(r, 0.0)) + ((tr[3] as Vector3) - (tr[2] as Vector3)).cross((tr[4] as Vector3) - (tr[2] as Vector3)).length() * 0.5
		if not rep.has(r) and (tr[1] as Vector3).dot(cam - (tr[2] as Vector3)) > 0.0:
			rep[r] = i
	var specks := 0
	for r: int in rep:
		if float(area[r]) < 0.004:
			var tr: Array = tris[rep[r]]
			if OS.get_environment("GEN_NO_OCC") != "" or _seen(((tr[2] as Vector3) + (tr[3] as Vector3) + (tr[4] as Vector3)) / 3.0, cam, occ, cells, cell):
				specks += 1
	print("  rear specks (islands under 40 cm2 seen from the chase camera): %d (limit %d)" % [specks, REAR_SPECKS_MAX])
	ok(specks <= REAR_SPECKS_MAX, "the rear shows %d specks of one part inside another" % specks)
	print("  rear torn geometry: open edges %.2f m, folds %.2f m, saw toothed borders %.2f m (limit %.1f m together); open edges by part %s" % [
			open_len, fold_len, saw_len, REAR_TORN_MAX, by_slot])
	ok(open_len + fold_len + saw_len <= REAR_TORN_MAX, "the rear shows %.2f m of open edges, %.2f m of folds and %.2f m of saw toothed borders" % [
			open_len, fold_len, saw_len])



## True when the point can be seen from the camera (no body triangle between them).
func _seen(p: Vector3, cam: Vector3, occ: Array, cells: Dictionary, cell: float) -> bool:
	var start := p + (cam - p).normalized() * 0.004
	var q := Vector2((p.x - cam.x) / (p.z - cam.z), (p.y - cam.y) / (p.z - cam.z))
	var lst: PackedInt32Array = cells.get(Vector2i(floori(q.x / cell), floori(q.y / cell)), PackedInt32Array())
	for oi in lst:
		var tr: Array = occ[oi]
		if Geometry3D.segment_intersects_triangle(start, cam, tr[0], tr[1], tr[2]) != null:
			return false
	return true



func _root(parent: PackedInt32Array, i: int) -> int:
	while parent[i] != i:
		parent[i] = parent[parent[i]]
		i = parent[i]
	return i
