extends SceneTree
## Headless car look test (S12). Final line:  CARLOOK PASS <n> checks   or   CARLOOK FAIL <reason>
## Run: godot --headless --path <project> --script res://games/unleashed/tests/car_look_test.gd
## Checks cars/car_look.gd and Blade's model files: no primitive meshes, triangle
## budgets per level of detail, the role rules of DESIGN.md "Opponent cars",
## set_role and set_paint, wheels, the unknown id fallback, file sizes, slots.

const CarLook := preload("res://games/unleashed/cars/car_look.gd")
const CarModel := preload("res://games/unleashed/race/car_model.gd")

const ROLES := ["camera", "near", "far"]
const TIERS := ["low", "medium", "high", "ultra", "apex"]
const DRIVER_CABIN_GLASS := ["res://games/unleashed/driver/glass_cabin.tres", "res://games/unleashed/driver/glass_cabin_blade.tres",
		"res://games/unleashed/driver/glass_cabin_flat.tres"]
const SLOTS := ["paint", "glass", "trim", "blade_light", "tail_light", "wheel_cover", "rim_light"]
## Download share of one car on a phone (LOD1 to LOD3 and the 512 set) and on desktop (everything).
const PHONE_BUDGET := 4 * 1024 * 1024
const DESKTOP_BUDGET := 18 * 1024 * 1024
## The High Detail pack share of one car (150 k, 250 k and 400 k models and the 4096 set).
const TOP_BUDGET := 64 * 1024 * 1024
const TEXTURE_KINDS := ["occlusion", "normal", "rough_metal"]
const SET_SIZES := {"phone": 512, "desktop": 2048, "top": 4096}
## The roster cars built after Blade on the shared generator (art_src/cars/carkit.py).
## The eight added on 15 December (art_src/cars/EIGHT.md) join as each batch lands.
## Wraith, Zenith and Ridge left on 15 December: they are ready made models now (cars/look_map.json, sf_*),
## checked by car_model_test.gd; their old looks are in art_src/cars/sketchfab/replaced.
const NEW_CARS := ["bruiser", "pip", "skiff"]
## Physics body of every car (scripts/car.gd _build_shapes): 1.9 m wide, 4.2 m long.
const PHYSICS_BOX := Vector3(1.9, 0.55, 4.2)
## Hover pad mounts in car space (scripts/car.gd half_track_width, half_wheelbase).
const PAD_MOUNT := Vector2(0.82, 1.35)
## The hover numbers; the pad face sits at the car origin, ride_height() above the
## ground the look stands on (scripts/car.gd places the look at -ride_height()).
const HOVER_DEFAULTS := "res://games/unleashed/hover/hover_defaults.json"
## Shaders the car materials may use (each written for Forward+ and gl_compatibility).
const SHARED_SHADERS := ["car_paint.gdshader", "car_part.gdshader", "glass.gdshader", "frit.gdshader", "screen.gdshader",
		"lamp.gdshader", "badge.gdshader", "badge_etch.gdshader"]
## Blade's third detail pass: lamp slots, the light states, the badge set.
const LAMP_SLOTS := ["blade_light", "tail_light", "headlamp", "brake_light", "reverse_light", "indicator_left",
		"indicator_right", "lamp_lens", "tail_lens"]
const BADGES_JSON := "res://games/unleashed/cars/badges.json"
const BADGE_ATLAS := "res://games/unleashed/materials/car/badges.png"
const ROSTER_JSON := "res://games/unleashed/roster/cars.json"
## Real car and tyre makers (and famous model names) the invented set must never use.
const REAL_MAKERS := ["ferrari", "porsche", "lamborghini", "audi", "bmw", "mercedes", "benz", "toyota", "honda", "ford",
		"chevrolet", "tesla", "nissan", "mazda", "subaru", "volkswagen", "volvo", "jaguar", "bugatti", "mclaren",
		"aston", "martin", "maserati", "lotus", "koenigsegg", "pagani", "rimac", "hyundai", "kia", "peugeot",
		"renault", "citroen", "fiat", "alfa", "romeo", "lexus", "acura", "cadillac", "dodge", "jeep", "bentley",
		"rolls", "royce", "opel", "skoda", "polestar", "lucid", "rivian", "infiniti", "mitsubishi", "suzuki",
		"zenvo", "mosler", "holden", "lancia", "saab", "dacia", "cupra", "byd", "xpeng", "pirelli", "michelin",
		"bridgestone", "goodyear", "brembo", "corvette", "mustang", "camaro"]
## Shaders that must carry a phone renderer branch (CURRENT_RENDERER, through car_env.gdshaderinc).
const PHONE_AWARE := ["car_paint.gdshader", "car_part.gdshader", "glass.gdshader", "lamp.gdshader", "badge.gdshader", "screen.gdshader"]
const PRIMITIVES := ["BoxMesh", "CylinderMesh", "SphereMesh", "CapsuleMesh", "PlaneMesh", "PrismMesh", "TorusMesh", "QuadMesh"]

var checks := 0
var failed := ""


func _initialize() -> void:
	# Blade's own (scripted) look is what this test checks; the roster map that draws
	# Blade with its generated body (cars/look_map.json) is checked once here, then set aside.
	CarLook.use_map = true
	var mapped := CarLook.make("blade", "far", "high")
	ok(str(mapped.get_meta("car_id", "")) == CarLook.drawn_id("blade", "high") and CarLook.model_path("blade", "far", "high")
			== str(mapped.get_meta("model_path", "")), "the roster map does not draw Blade with the same look in make and model_path")
	mapped.free()
	CarLook.use_map = false
	var data := CarLook.look_data("blade")
	ok(not data.is_empty() and str(data.get("id", "")) == "blade", "cars/blade.json missing or unreadable")
	if failed.is_empty():
		_lod_files(data)
		_roles_and_tiers()
		_set_role_and_paint()
		_wheels()
		_fallback()
		_sizes(data)
		_threaded()
		_race_hook()
		# S12a2: detail pass (top tier models, slots, texture sets, budgets)
		_top_models(data)
		_slot_files(data)
		_texture_sets(data)
		_shares(data)
		_top_roles(data)
		_mesh_data(data)
		# Blade's third detail pass: lamps, light states, glass, badges, race trim
		_lamps(data)
		_light_states(data)
		_third_materials(data)
		_badge_set()
		_blade_marks(data)
	# S12 three more cars: every check Blade passes, for each roster car built here
	_paint_finish()
	for car: String in NEW_CARS:
		if failed.is_empty():
			_roster_car(car)
	if failed.is_empty():
		print("CARLOOK PASS %d checks" % checks)
		quit(0)
	else:
		print("CARLOOK FAIL " + failed)
		quit(1)


func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond and failed.is_empty():
		failed = what


# ---------- the model files ----------

func _lod_files(data: Dictionary) -> void:
	var car := str(data.get("id", "blade"))
	var lods: Array = data["lods"]
	var targets: Array = data["lod_triangles"]
	ok(lods.size() == 4 and targets.size() == 4, "four levels of detail expected")
	var last := 1 << 30
	for i in lods.size():
		var path := str(lods[i])
		ok(ResourceLoader.exists(path), "model missing: " + path)
		var scene := load(path) as PackedScene
		ok(scene != null, "model does not load: " + path)
		if scene == null:
			continue
		var node := scene.instantiate()
		var tris := _triangles(node, false)
		var target := int(targets[i])
		print("  LOD%d %s: %d triangles (target %d)" % [i, path.get_file(), tris, target])
		ok(absf(tris - target) <= target * 0.2, "LOD%d has %d triangles, not within 20%% of %d" % [i, tris, target])
		ok(tris < last, "LOD%d is not smaller than the step before" % i)
		last = tris
		ok(not _has_primitive(node), "LOD%d holds a primitive mesh" % i)
		var names := _surface_names(node)
		for slot: String in SLOTS:
			ok(slot in names, "LOD%d has no material slot %s (has %s)" % [i, slot, str(names)])
		for w: String in data["nodes"]["wheels"]:
			ok(node.find_child(w, true, false) != null, "%s LOD%d has no wheel node %s" % [car, i, w])
		for pn: String in (data["nodes"] as Dictionary).get("pads", []):
			ok(node.find_child(pn, true, false) != null, "%s LOD%d has no pad node %s" % [car, i, pn])
		ok(node.find_child("body", true, false) != null and node.find_child("canopy", true, false) != null,
				"%s LOD%d has no body or canopy node" % [car, i])
		# the same silhouette at every step: bounds within 2 cm of LOD0
		var box := _bounds(node, Transform3D.IDENTITY)
		if i == 0:
			set_meta("lod0_box", box)
		else:
			var b0: AABB = get_meta("lod0_box")
			ok(b0.position.distance_to(box.position) < 0.02 and b0.end.distance_to(box.end) < 0.02,
					"LOD%d bounds differ from LOD0: %s vs %s" % [i, str(box), str(b0)])
		node.free()


# ---------- roles and tiers ----------

func _roles_and_tiers(car: String = "blade") -> void:
	for tier: String in TIERS:
		var tris := {}
		for role: String in ROLES:
			var look := CarLook.make(car, role, tier)
			ok(look != null, "make returned null for %s %s" % [role, tier])
			if look == null:
				continue
			ok(not _has_primitive(look), "%s %s look holds a primitive mesh" % [role, tier])
			ok(_mesh_count(look) >= 6, "%s %s look has too few meshes" % [role, tier])
			ok(str(look.get_meta("car_id", "")) == car, "%s %s: look is not %s" % [role, tier, car])
			ok(str(look.get_meta("model_path", "")) == CarLook.model_path(car, role, tier),
					"%s %s look's model path is not the loader's" % [role, tier])
			_all_overridden(look, "%s %s" % [role, tier])
			tris[role] = _triangles(look, true)
			var paint := look.get_meta("paint_material") as ShaderMaterial
			var flake := float(paint.get_shader_parameter("flake_amount"))
			ok((flake > 0.0) == (role == "camera"), "%s %s: flake must be on only for the camera car" % [role, tier])
			var cabin := look.find_child("cabin", true, false) as Node3D
			if cabin != null:
				ok(cabin.visible == (role == "camera"), "%s %s: cabin shown only on the camera car" % [role, tier])
			if role == "far":
				ok(_no_shadow(look), "far %s: a mesh still casts a shadow" % tier)
				ok(float(paint.get_shader_parameter("texture_lod_bias")) >= 1.0, "far %s: textures not one mip lower" % tier)
			if role == "near":
				ok(_no_shadow(look) == (tier == "low"), "near %s: shadow casting wrong (on at medium and up, blob at low)" % tier)
			var light := look.get_node_or_null(CarLook.LIGHT_NAME)
			ok((light != null) == (role == "camera" and tier in ["high", "ultra", "apex"]),
					"%s %s: one real light only on the camera car at High and above" % [role, tier])
			look.free()
		print("  %s %s: camera %d, near %d, far %d visible triangles" % [car, tier, tris.get("camera", 0), tris.get("near", 0), tris.get("far", 0)])
		ok(tris["near"] < tris["camera"], "%s: near (%d) not fewer triangles than camera (%d)" % [tier, tris["near"], tris["camera"]])
		if tier == "low":
			# Low's camera car is LOD2, so near (one lower) and far (lowest) are both LOD3.
			ok(tris["far"] <= tris["near"], "low: far (%d) more triangles than near (%d)" % [tris["far"], tris["near"]])
		else:
			ok(tris["far"] < tris["near"], "%s: far (%d) not fewer triangles than near (%d)" % [tier, tris["far"], tris["near"]])


func _set_role_and_paint(car: String = "blade") -> void:
	var holder := Node3D.new()
	var look := CarLook.make(car, "camera", "high")
	holder.add_child(look)
	look.transform = Transform3D(Basis(Vector3.UP, 0.7), Vector3(3.0, 0.1, -12.0))
	var red := Color(0.8, 0.05, 0.04)
	CarLook.set_paint(look, red)
	ok(CarLook.paint_of(look).is_equal_approx(red), "set_paint did not change the paint")
	var other := CarLook.make(car, "camera", "high")
	ok(not CarLook.paint_of(other).is_equal_approx(red), "set_paint changed another car's paint")
	other.free()
	var xf := look.transform
	var cam_lod := int(look.get_meta("lod"))
	for role: String in ["near", "far", "camera", "far"]:
		CarLook.set_role(look, role)
		ok(look.get_parent() == holder and look.transform.is_equal_approx(xf), "set_role %s moved the car" % role)
		ok(CarLook.paint_of(look).is_equal_approx(red), "set_role %s lost the paint" % role)
		ok(str(look.get_meta("role")) == role, "set_role %s did not record the role" % role)
		_all_overridden(look, "after set_role " + role)
		ok(look.get_node_or_null(CarLook.MODEL_NAME) != null, "set_role %s left no model" % role)
		ok(look.get_children().filter(func(c: Node) -> bool: return c.name.begins_with(CarLook.MODEL_NAME)).size() == 1,
				"set_role %s left two models" % role)
	ok(int(look.get_meta("lod")) == 3 and cam_lod == 0, "set_role far did not switch to the lowest level")
	ok(_no_shadow(look), "set_role far left shadow casting on")
	CarLook.set_role(look, "camera")
	ok(not _no_shadow(look), "set_role camera did not turn shadows back on")
	holder.free()


func _wheels(car: String = "blade") -> void:
	var look := CarLook.make(car, "camera", "high")
	var wheels := CarLook.wheel_nodes(look)
	ok(wheels.size() == 4, "expected four wheel nodes, got %d" % wheels.size())
	if wheels.size() == 4:
		var model := look.get_node(CarLook.MODEL_NAME) as Node3D
		var p: Array = []
		for w: Node3D in wheels:
			p.append(model.transform * w.position)
		# order: front left, front right, rear left, rear right; nose is -Z, right is +X
		ok(p[0].z < 0.0 and p[1].z < 0.0 and p[2].z > 0.0 and p[3].z > 0.0, "front wheels are not at the nose (-Z)")
		ok(p[0].x < 0.0 and p[1].x > 0.0 and p[2].x < 0.0 and p[3].x > 0.0, "left and right wheels swapped")
		ok(absf(p[0].y - CarLook.wheel_radius(look)) < 0.03, "wheel centre not one radius above the ground")
		var before: Basis = wheels[0].basis
		CarLook.spin_wheels(look, 1.0)
		ok(not wheels[0].basis.is_equal_approx(before), "spin_wheels did not turn the wheels")
	ok(CarLook.wheel_radius(look) > 0.3 and CarLook.wheel_radius(look) < 0.4, "wheel radius out of range")
	look.free()


func _fallback() -> void:
	var look := CarLook.make("no_such_car_42", "near", "medium")
	ok(look != null and str(look.get_meta("car_id", "")) == "blade", "unknown id did not fall back to Blade")
	ok(CarLook.last_warning.contains("no_such_car_42"), "unknown id gave no warning")
	ok(look != null and not _has_primitive(look) and _mesh_count(look) >= 6, "fallback look is not Blade's model")
	if look != null:
		look.free()
	CarLook.last_warning = ""
	var again := CarLook.make("no_such_car_42", "far", "low")
	ok(CarLook.last_warning == "", "unknown id warned twice")
	again.free()


func _sizes(data: Dictionary) -> void:
	var lods: Array = data["lods"]
	var occ: Dictionary = data["occlusion"]
	var phone := 0
	var desktop := 0
	for i in lods.size():
		var n := _file_size(str(lods[i]))
		desktop += n
		if i >= 1:
			phone += n
	phone += _file_size(str(occ["phone"]))
	desktop += _file_size(str(occ["phone"])) + _file_size(str(occ["desktop"]))
	print("  sizes: phone share %.2f MB, desktop share %.2f MB" % [phone / 1048576.0, desktop / 1048576.0])
	ok(phone > 0 and phone <= PHONE_BUDGET, "phone share %d bytes over %d" % [phone, PHONE_BUDGET])
	ok(desktop > 0 and desktop <= DESKTOP_BUDGET, "desktop share %d bytes over %d" % [desktop, DESKTOP_BUDGET])
	var t512 := load(str(occ["phone"])) as Texture2D
	var t2048 := load(str(occ["desktop"])) as Texture2D
	ok(t512 != null and t2048 != null and t512.get_width() == 512 and t2048.get_width() == 2048,
			"texture sets are not 512 and 2048")


func _threaded(car: String = "blade") -> void:
	CarLook.request(car, "near", "high")
	var waited := 0
	while not CarLook.is_ready(car, "near", "high") and waited < 10000:
		OS.delay_msec(20)
		waited += 20
	ok(CarLook.is_ready(car, "near", "high"), "%s: threaded request never finished" % car)
	var look := CarLook.make(car, "near", "high")
	ok(look != null and int(look.get_meta("lod")) == 1, "make after a threaded request failed")
	if look != null:
		look.free()


func _race_hook(car: String = "blade") -> void:
	# race/car_model.gd asks this loader for the path once it exists.
	ok(CarModel.model_path(car) == CarLook.model_path(car), "race/car_model.gd does not get the loader's path for " + car)


# ---------- helpers ----------

func _triangles(node: Node, visible_only: bool) -> int:
	var n := 0
	if visible_only and node is Node3D and not (node as Node3D).visible:
		return 0
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null and not node.has_meta("not_body"):
		var mesh := (node as MeshInstance3D).mesh
		for s in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(s)
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			n += idx.size() / 3 if idx.size() > 0 else (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	for c in node.get_children():
		n += _triangles(c, visible_only)
	return n


func _has_primitive(node: Node) -> bool:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var m := (node as MeshInstance3D).mesh
		if m is PrimitiveMesh or m.get_class() in PRIMITIVES:
			return true
	for c in node.get_children():
		if _has_primitive(c):
			return true
	return false


func _mesh_count(node: Node) -> int:
	var n := 1 if node is MeshInstance3D and not node.has_meta("not_body") else 0
	for c in node.get_children():
		n += _mesh_count(c)
	return n


func _no_shadow(node: Node) -> bool:
	if node is GeometryInstance3D and (node as Node3D).visible \
			and (node as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
		return false
	for c in node.get_children():
		if not _no_shadow(c):
			return false
	return true


func _all_overridden(node: Node, what: String) -> void:
	if node is MeshInstance3D and not node.has_meta("not_body"):
		var mi := node as MeshInstance3D
		for s in mi.mesh.get_surface_count():
			ok(mi.get_surface_override_material(s) != null, what + ": a surface has no shared material")
	for c in node.get_children():
		_all_overridden(c, what)


func _surface_names(node: Node) -> Array:
	var out: Array = []
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var mesh := (node as MeshInstance3D).mesh
		for s in mesh.get_surface_count():
			var m := mesh.surface_get_material(s)
			if m != null and not (m.resource_name in out):
				out.append(m.resource_name)
	for c in node.get_children():
		for n: String in _surface_names(c):
			if not (n in out):
				out.append(n)
	return out


func _bounds(node: Node, parent: Transform3D) -> AABB:
	var xf := parent
	if node is Node3D:
		xf = parent * (node as Node3D).transform
	var out := AABB()
	var have := false
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		out = xf * (node as MeshInstance3D).mesh.get_aabb()
		have = true
	for child in node.get_children():
		var b := _bounds(child, xf)
		if b.size != Vector3.ZERO:
			out = b if not have else out.merge(b)
			have = true
	return out


func _file_size(path: String) -> int:
	var f := FileAccess.open(ProjectSettings.globalize_path(path), FileAccess.READ)
	if f == null:
		return 0
	var n := f.get_length()
	f.close()
	return n


# ---------- S12a2: the detail pass ----------

## The 150 k, 250 k and 400 k models: present, in budget, same silhouette and nodes as LOD0.
func _top_models(data: Dictionary) -> void:
	var tops: Dictionary = data.get("top_models", {})
	var targets: Dictionary = data.get("top_triangles", {})
	ok(tops.size() == 3 and tops.has("race_150k") and tops.has("race_250k") and tops.has("photo_400k"),
			"blade.json top_models must name race_150k, race_250k and photo_400k")
	var lod0 := (load(str(data["lods"][0])) as PackedScene).instantiate()
	var b0 := _bounds(lod0, Transform3D.IDENTITY)
	var lod0_tris := _triangles(lod0, false)
	var lod0_cabin := lod0.find_child("cabin", true, false)
	var lod0_cabin_tris := _triangles(lod0_cabin, false) if lod0_cabin != null else 0
	lod0.free()
	var last := lod0_tris
	for key: String in ["race_150k", "race_250k", "photo_400k"]:
		var path := str(tops.get(key, ""))
		ok(ResourceLoader.exists(path), "top model missing: " + path)
		var scene := load(path) as PackedScene
		ok(scene != null, "top model does not load: " + path)
		if scene == null:
			continue
		var node := scene.instantiate()
		var tris := _triangles(node, false)
		var target := int(targets.get(key, 0))
		print("  %s %s: %d triangles (target %d)" % [key, path.get_file(), tris, target])
		ok(target > 0 and absf(tris - target) <= target * 0.2, "%s has %d triangles, not within 20%% of %d" % [key, tris, target])
		ok(tris > last, "%s is not larger than the step below" % key)
		last = tris
		ok(not _has_primitive(node), "%s holds a primitive mesh" % key)
		var names := _surface_names(node)
		for slot: String in data.get("slots", SLOTS):
			ok(slot in names, "%s has no material slot %s" % [key, slot])
		for w: String in data["nodes"]["wheels"]:
			ok(node.find_child(w, true, false) != null, "%s has no wheel node %s" % [key, w])
		ok(node.find_child("body", true, false) != null and node.find_child("canopy", true, false) != null
				and node.find_child("cabin", true, false) != null, "%s has no body, canopy or cabin node" % key)
		var box := _bounds(node, Transform3D.IDENTITY)
		ok(b0.position.distance_to(box.position) < 0.02 and b0.end.distance_to(box.end) < 0.02,
				"%s bounds differ from LOD0: %s vs %s" % [key, str(box), str(b0)])
		ok(absf(box.size.z - 4.40) < 0.03 and absf(box.size.x - 1.90) < 0.05 and absf(box.size.y - 1.15) < 0.05,
				"%s is not 4.40 x 1.90 x 1.15 m: %s" % [key, str(box.size)])
		if key == "photo_400k":
			var cab := node.find_child("cabin", true, false)
			var cab_tris := _triangles(cab, false) if cab != null else 0
			print("  photo cabin %d triangles, LOD0 cabin %d" % [cab_tris, lod0_cabin_tris])
			ok(cab_tris >= 2 * lod0_cabin_tris, "the photo model's cabin is not a full cabin (%d vs LOD0 %d)" % [cab_tris, lod0_cabin_tris])
		node.free()


## Every slot in blade.json has a shared material that loads, the base seven come
## first, and every surface of every model is one of the listed slots.
func _slot_files(data: Dictionary) -> void:
	var car := str(data.get("id", "blade"))
	var slots: Array = data.get("slots", [])
	ok(slots.size() > SLOTS.size(), "%s.json lists no added slots" % car)
	for i in SLOTS.size():
		ok(i < slots.size() and slots[i] == SLOTS[i], "%s.json slots must start with the base seven in order" % car)
	var files: Dictionary = CarLook.slot_files(data)
	for slot: String in slots:
		var file := str(files.get(slot, CarLook.MAT_FILES.get(slot, "")))
		ok(file != "", "slot %s has no material file" % slot)
		var mat := load(CarLook.MAT_DIR + file) as Material
		ok(mat != null, "slot %s: material %s does not load" % [slot, file])
	var paths: Array = (data["lods"] as Array).duplicate()
	paths.append_array((data.get("top_models", {}) as Dictionary).values())
	for path: String in paths:
		if not ResourceLoader.exists(path):
			continue
		var node := (load(path) as PackedScene).instantiate()
		for n: String in _surface_names(node):
			ok(n in slots, "%s has a surface %s that is not a listed slot" % [path.get_file(), n])
		node.free()
	# the look gives every surface its slot's material, not the trim fallback
	var look := CarLook.make(car, "camera", "high")
	# the loader's files: slot_files plus each badge spot's own atlas cell material
	var wrong := _wrong_overrides(look, CarLook.slot_files(data))
	ok(wrong == "", "camera high: " + wrong)
	look.free()


func _wrong_overrides(node: Node, files: Dictionary) -> String:
	if node is MeshInstance3D and not node.has_meta("not_body"):
		var mi := node as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i)
			var n := src.resource_name if src != null else ""
			var o := mi.get_surface_override_material(i)
			if n == "paint":
				if not (o is ShaderMaterial):
					return "%s surface %d: paint is not the paint shader" % [node.name, i]
				continue
			var want := CarLook.MAT_DIR + str(files.get(n, CarLook.MAT_FILES.get(n, "")))
			# The driver's cabin glass (driver/driver.gd) replaces a canopy's glass on purpose: exactly these files.
			if n == "glass" and o != null and DRIVER_CABIN_GLASS.has(o.resource_path):
				continue
			if o == null or o.resource_path != want:
				return "%s surface %d (%s) has %s, not %s" % [node.name, i, n, o.resource_path if o else "nothing", want]
	for c in node.get_children():
		var r := _wrong_overrides(c, files)
		if r != "":
			return r
	return ""


## Texture sets: occlusion, normal and rough_metal at 512, 2048 and 4096, and the
## loader gives each tier its set.
func _texture_sets(data: Dictionary) -> void:
	var car := str(data.get("id", "blade"))
	for kind: String in TEXTURE_KINDS:
		var paths: Dictionary = data.get(kind, {})
		for set_name: String in SET_SIZES:
			var p := str(paths.get(set_name, ""))
			ok(ResourceLoader.exists(p), "texture missing: %s %s (%s)" % [kind, set_name, p])
			var t := load(p) as Texture2D
			ok(t != null and t.get_width() == SET_SIZES[set_name] and t.get_height() == SET_SIZES[set_name],
					"%s %s is not %d square" % [kind, set_name, SET_SIZES[set_name]])
	var sets := {"low": "phone", "medium": "phone", "high": "desktop", "ultra": "top", "apex": "top"}
	for tier: String in sets:
		var look := CarLook.make(car, "camera", tier)
		var paint := look.get_meta("paint_material") as ShaderMaterial
		for kind: String in TEXTURE_KINDS:
			var param := str(CarLook.TEXTURE_KINDS[kind])
			var tex := paint.get_shader_parameter(param) as Texture2D
			var want := str((data[kind] as Dictionary)[sets[tier]])
			ok(tex != null and tex.resource_path == want, "%s: paint %s is %s, not %s" % [tier, param, tex.resource_path if tex else "none", want])
		look.free()


## Download shares: phone (LOD1 to LOD3 and the 512 set), desktop (LOD0 to LOD3,
## the 512 and 2048 sets) and the High Detail pack (top models and the 4096 set).
func _shares(data: Dictionary) -> void:
	var phone := 0
	var desktop := 0
	var top := 0
	var lods: Array = data["lods"]
	for i in lods.size():
		var n := _file_size(str(lods[i]))
		print("  file %s %.2f MB" % [str(lods[i]).get_file(), n / 1048576.0])
		desktop += n
		if i >= 1:
			phone += n
	for p: String in (data.get("top_models", {}) as Dictionary).values():
		var n := _file_size(p)
		print("  file %s %.2f MB" % [p.get_file(), n / 1048576.0])
		top += n
	for kind: String in TEXTURE_KINDS:
		var paths: Dictionary = data[kind]
		for set_name: String in SET_SIZES:
			var n := _file_size(str(paths[set_name]))
			print("  file %s %.2f MB" % [str(paths[set_name]).get_file(), n / 1048576.0])
			ok(n > 0, "texture file empty: " + str(paths[set_name]))
			match set_name:
				"phone":
					phone += n
					desktop += n
				"desktop":
					desktop += n
				"top":
					top += n
	print("  shares: phone %.2f MB, desktop %.2f MB, High Detail pack %.2f MB" % [phone / 1048576.0, desktop / 1048576.0, top / 1048576.0])
	ok(phone <= PHONE_BUDGET, "phone share %d bytes over %d" % [phone, PHONE_BUDGET])
	ok(desktop <= DESKTOP_BUDGET, "desktop share %d bytes over %d" % [desktop, DESKTOP_BUDGET])
	ok(top <= TOP_BUDGET, "High Detail pack share %d bytes over %d" % [top, TOP_BUDGET])


## Ultra and Apex use the top models; near cars one step lower; far cars LOD3;
## the garage role uses the tier's garage model with the full cabin.
func _top_roles(data: Dictionary) -> void:
	var tops: Dictionary = data["top_models"]
	var lods: Array = data["lods"]
	var want := {
		"camera ultra": tops["race_150k"], "camera apex": tops["race_250k"],
		"near ultra": lods[0], "near apex": tops["race_150k"],
		"far ultra": lods[3], "far apex": lods[3],
		"garage low": lods[1], "garage medium": lods[1], "garage high": tops["race_150k"],
		"garage ultra": tops["race_150k"], "garage apex": tops["photo_400k"],
		"camera high": lods[0], "near high": lods[1], "camera low": lods[2],
	}
	for k: String in want:
		var parts := k.split(" ")
		var got := CarLook.model_path("blade", parts[0], parts[1])
		ok(got == str(want[k]), "%s uses %s, not %s" % [k, got, want[k]])
	var g := CarLook.make("blade", "garage", "apex")
	ok(str(g.get_meta("model_path")) == str(tops["photo_400k"]), "garage apex look is not the photo model")
	var cab := g.find_child("cabin", true, false) as Node3D
	ok(cab != null and cab.visible, "garage apex: cabin not shown")
	ok(float((g.get_meta("paint_material") as ShaderMaterial).get_shader_parameter("flake_amount")) > 0.0, "garage apex: no flake")
	ok(not _no_shadow(g), "garage apex: no shadows")
	print("  garage apex: %d visible triangles" % _triangles(g, true))
	g.free()


## Normal maps need tangents and the parts' materials read baked occlusion from
## vertex colour R: every mesh of every model has both, and UVs.
func _mesh_data(data: Dictionary) -> void:
	var paths: Array = (data["lods"] as Array).duplicate()
	paths.append_array((data.get("top_models", {}) as Dictionary).values())
	for path: String in paths:
		if not ResourceLoader.exists(path):
			continue
		var node := (load(path) as PackedScene).instantiate()
		var missing := _missing_arrays(node)
		ok(missing == "", "%s: %s" % [path.get_file(), missing])
		node.free()


func _missing_arrays(node: Node) -> String:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var mesh := (node as MeshInstance3D).mesh
		for s in mesh.get_surface_count():
			var a := mesh.surface_get_arrays(s)
			if a[Mesh.ARRAY_TANGENT] == null:
				return "%s surface %d has no tangents" % [node.name, s]
			if a[Mesh.ARRAY_COLOR] == null:
				return "%s surface %d has no vertex colour (baked occlusion)" % [node.name, s]
			if a[Mesh.ARRAY_TEX_UV] == null:
				return "%s surface %d has no UVs" % [node.name, s]
	for c in node.get_children():
		var r := _missing_arrays(c)
		if r != "":
			return r
	return ""


# ---------- S12 three more cars: the roster cars on the shared generator ----------

## Every check Blade passes, run for one more roster car, plus its own: the top
## models fall back cleanly when absent, bounds against its look data and the
## physics box, wheel or pad nodes where the car code expects them, its
## materials on both renderers, make() for every role and tier.
func _roster_car(car: String) -> void:
	var data := CarLook.look_data(car)
	ok(str(data.get("id", "")) == car, "cars/%s.json missing or unreadable (got %s)" % [car, str(data.get("id", ""))])
	if failed != "":
		return
	print(" %s:" % car)
	_lod_files(data)
	_roles_and_tiers(car)
	_set_role_and_paint(car)
	if (data["nodes"]["wheels"] as Array).is_empty():
		_pads(car, data)
	else:
		_wheels(car)
	_sizes(data)
	_threaded(car)
	_race_hook(car)
	_slot_files(data)
	_texture_sets(data)
	_shares(data)
	_mesh_data(data)
	_top_fallback(data)
	_bounds_check(data)
	_renderers(data)
	_every_role(car)
	_roster_badges(car, data)
	_roster_lights(car, data)


## Hover pads: four pad nodes, nose to -Z, left to -X, each pad face at the car
## code's mount (half_track_width, half_wheelbase) and at the rest height.
func _pads(car: String, data: Dictionary) -> void:
	var names: Array = (data["nodes"] as Dictionary).get("pads", [])
	ok(names.size() == 4, "%s: a hover car needs four pad nodes, has %d" % [car, names.size()])
	ok(str(data.get("drive_type", "")) == "hover", "%s: hover look without drive_type hover" % car)
	var face := _hover_ride_height()
	print("  %s pad face height expected %.3f m (hover_defaults.json ride height)" % [car, face])
	ok(absf(face - float(data.get("pad_face_height", 0.0))) < 0.03, "%s: pad_face_height %s is not the hover ride height %.3f" % [car, str(data.get("pad_face_height")), face])
	var look := CarLook.make(car, "camera", "high")
	var model := look.get_node(CarLook.MODEL_NAME) as Node3D
	var p: Array = []
	for n: String in names:
		var node := model.find_child(n, true, false) as Node3D
		ok(node != null, "%s: pad node %s missing" % [car, n])
		if node != null:
			p.append(model.transform * node.position)
	if p.size() == 4:
		ok(p[0].z < 0.0 and p[1].z < 0.0 and p[2].z > 0.0 and p[3].z > 0.0, "%s: front pads are not at the nose (-Z)" % car)
		ok(p[0].x < 0.0 and p[1].x > 0.0 and p[2].x < 0.0 and p[3].x > 0.0, "%s: left and right pads swapped" % car)
		for v: Vector3 in p:
			ok(absf(absf(v.x) - PAD_MOUNT.x) < 0.05 and absf(absf(v.z) - PAD_MOUNT.y) < 0.05,
					"%s: pad at %s is not on the car code's mount %s" % [car, str(v), str(PAD_MOUNT)])
			ok(absf(v.y - face) < 0.03, "%s: pad face at %.3f m, not the hover ride height %.3f" % [car, v.y, face])
	ok(CarLook.wheel_nodes(look).is_empty(), "%s: a hover car reports wheel nodes" % car)
	CarLook.spin_wheels(look, 1.0)    # no wheels: must do nothing and not fail
	look.free()


## Top models are optional for these cars: when one is absent the loader falls
## back to LOD0, and a model that is present must be in budget with LOD0's bounds.
func _top_fallback(data: Dictionary) -> void:
	var car := str(data["id"])
	var lods: Array = data["lods"]
	var tops: Dictionary = data.get("top_models", {})
	for key: String in tops:
		var path := str(tops[key])
		if not ResourceLoader.exists(path):
			continue
		var node := (load(path) as PackedScene).instantiate()
		var tris := _triangles(node, false)
		var target := int((data.get("top_triangles", {}) as Dictionary).get(key, 0))
		print("  %s %s: %d triangles (target %d)" % [car, key, tris, target])
		ok(target > 0 and absf(tris - target) <= target * 0.2, "%s %s has %d triangles, not within 20%% of %d" % [car, key, tris, target])
		var lod0 := (load(str(lods[0])) as PackedScene).instantiate()
		var b0 := _bounds(lod0, Transform3D.IDENTITY)
		lod0.free()
		var box := _bounds(node, Transform3D.IDENTITY)
		ok(b0.position.distance_to(box.position) < 0.02 and b0.end.distance_to(box.end) < 0.02, "%s %s bounds differ from LOD0" % [car, key])
		node.free()
	var have150 := ResourceLoader.exists(str(tops.get("race_150k", "")))
	for pair: Array in [["camera", "ultra"], ["camera", "apex"], ["garage", "high"], ["garage", "ultra"], ["garage", "apex"], ["near", "apex"]]:
		var got := CarLook.model_path(car, pair[0], pair[1])
		ok(got != "" and ResourceLoader.exists(got), "%s %s %s: no loadable model (%s)" % [car, pair[0], pair[1], got])
		if not have150:
			ok(got == str(lods[0]), "%s %s %s: without top models expected LOD0, got %s" % [car, pair[0], pair[1], got])
	ok(CarLook.model_path(car, "camera", "high") == str(lods[0]) and CarLook.model_path(car, "near", "high") == str(lods[1])
			and CarLook.model_path(car, "far", "apex") == str(lods[3]) and CarLook.model_path(car, "camera", "low") == str(lods[2]),
			"%s: the lods are not used by tier and role like Blade's" % car)
	var g := CarLook.make(car, "garage", "apex")
	ok(g != null and g.get_node_or_null(CarLook.MODEL_NAME) != null, "%s: garage apex look has no model" % car)
	var cab := g.find_child("cabin", true, false) as Node3D
	ok(cab != null and cab.visible, "%s garage apex: cabin not shown" % car)
	g.free()


## Bounds: LOD0 matches the look data's model_dimensions (width, height, length)
## and model_length; in car space (after the loader's scale) the car is the size
## of the physics body car.gd gives every car (1.9 x 4.2 m) within what a
## different car may differ by, sits on the ground and is centred.
func _bounds_check(data: Dictionary) -> void:
	var car := str(data["id"])
	var node := (load(str(data["lods"][0])) as PackedScene).instantiate()
	var box := _bounds(node, Transform3D.IDENTITY)
	node.free()
	var dims: Array = data.get("model_dimensions", [])
	ok(dims.size() == 3, "%s.json has no model_dimensions" % car)
	if dims.size() == 3:
		var want := Vector3(float(dims[0]), float(dims[1]), float(dims[2]))
		print("  %s LOD0 size %s (look data %s)" % [car, str(box.size), str(want)])
		ok(box.size.distance_to(want) < 0.03, "%s: LOD0 is %s, look data says %s" % [car, str(box.size), str(want)])
	ok(absf(box.size.z - float(data.get("model_length", 0.0))) < 0.15, "%s: model_length %s does not match the model (%.2f)" % [car, str(data.get("model_length")), box.size.z])
	var hover := str(data.get("drive_type", "wheels")) == "hover"
	if hover:
		# a hover car's lowest point is its pad faces, at the ride height
		ok(absf(box.position.y - _hover_ride_height()) < 0.03, "%s: the pads' faces are at %.3f, not the ride height %.3f" % [car, box.position.y, _hover_ride_height()])
	else:
		ok(absf(box.position.y) < 0.02, "%s: the model does not stand on the ground (bottom at %.3f)" % [car, box.position.y])
	ok(absf(box.get_center().x) < 0.01, "%s: the model is not centred left to right" % car)
	var look := CarLook.make(car, "camera", "high")
	var cbox := _bounds(look, Transform3D.IDENTITY)
	look.free()
	print("  %s in car space: %s" % [car, str(cbox.size)])
	ok(cbox.size.z > PHYSICS_BOX.z - 0.75 and cbox.size.z < PHYSICS_BOX.z + 0.5, "%s: %.2f m long in car space, too far from the 4.2 m body" % [car, cbox.size.z])
	ok(cbox.size.x > PHYSICS_BOX.x - 0.3 and cbox.size.x < PHYSICS_BOX.x + 0.45, "%s: %.2f m wide in car space, too far from the 1.9 m body" % [car, cbox.size.x])
	ok(cbox.end.y > 1.0 and cbox.end.y < 1.6, "%s: %.2f m tall in car space" % [car, cbox.end.y])
	ok(absf(cbox.get_center().z) < 0.15, "%s: not centred along the car (centre at z %.2f)" % [car, cbox.get_center().z])


## Materials on both renderers: every slot's material is a StandardMaterial3D or
## uses one of the shared car shaders (each written for Forward+ and
## gl_compatibility); a light slot glows only white, ember or teal.
func _renderers(data: Dictionary) -> void:
	var car := str(data["id"])
	var files: Dictionary = data.get("slot_files", {})
	var allowed := [Color("#f4f2ed"), Color(1, 0.42, 0.102), Color(0.35, 0.9, 1.0)]
	for slot: String in data.get("slots", []):
		var path := CarLook.MAT_DIR + str(files.get(slot, CarLook.MAT_FILES.get(slot, "")))
		var mat := load(path) as Material
		ok(mat != null, "%s slot %s: %s does not load" % [car, slot, path])
		if mat is ShaderMaterial:
			var sh := (mat as ShaderMaterial).shader
			ok(sh != null and sh.resource_path.get_file() in SHARED_SHADERS, "%s slot %s: shader %s is not a shared car shader" % [car, slot, sh.resource_path if sh else "none"])
		else:
			ok(mat is StandardMaterial3D, "%s slot %s: %s is neither a shared shader nor a standard material" % [car, slot, path])
			var sm := mat as StandardMaterial3D
			if sm != null and sm.emission_enabled:
				var near := false
				for c: Color in allowed:
					if Color(sm.emission.r, sm.emission.g, sm.emission.b).is_equal_approx(c) or \
							Vector3(sm.emission.r - c.r, sm.emission.g - c.g, sm.emission.b - c.b).length() < 0.05:
						near = true
				ok(near, "%s slot %s glows %s, not white, ember or teal" % [car, slot, str(sm.emission)])


## make(id, role, tier) for every role, the garage included, and every tier.
func _every_role(car: String) -> void:
	for tier: String in TIERS:
		for role: String in CarLook.ROLES:
			var look := CarLook.make(car, role, tier)
			ok(look != null and look.get_node_or_null(CarLook.MODEL_NAME) != null and str(look.get_meta("car_id", "")) == car,
					"%s: make(%s, %s) gave no model of the car" % [car, role, tier])
			if look != null:
				ok(not _has_primitive(look), "%s %s %s holds a primitive mesh" % [car, role, tier])
				look.free()


## ride_height() of scripts/car.gd for the hover numbers: rest length plus wheel
## radius (0) less the sag under a quarter of the weight.
func _hover_ride_height() -> float:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(HOVER_DEFAULTS))
	var c: Dictionary = (parsed as Dictionary).get("car", {}) if parsed is Dictionary else {}
	ok(not c.is_empty(), "hover/hover_defaults.json unreadable")
	if c.is_empty():
		return 0.55
	return float(c["suspension_rest_length"]) + float(c["wheel_radius"]) - float(c["car_mass"]) * 9.8 * 0.25 / float(c["spring_stiffness"])


# ---------- Blade's third detail pass ----------

## Lamp units: real parts on LOD0 and LOD1 (and the top models), the named
## light materials on every level; LOD2 and LOD3 drop the internals.
func _lamps(data: Dictionary) -> void:
	var paths: Array = (data["lods"] as Array).duplicate()
	for i in paths.size():
		var node := (load(str(paths[i])) as PackedScene).instantiate()
		var names := _surface_names(node)
		var lamps := node.find_child("lamps", true, false)
		if i <= 1:
			for slot: String in LAMP_SLOTS:
				ok(slot in names, "LOD%d has no lamp slot %s" % [i, slot])
			ok(lamps != null, "LOD%d has no lamps node" % i)
			if lamps != null:
				var t := _triangles(lamps, false)
				print("  LOD%d lamps: %d triangles" % [i, t])
				ok(t >= (3000 if i == 0 else 1200), "LOD%d lamp units too plain (%d triangles)" % [i, t])
		else:
			ok(lamps == null, "LOD%d still carries the lamp internals" % i)
			ok("blade_light" in names and "tail_light" in names, "LOD%d lost its light bands" % i)
		node.free()
	for key: String in (data.get("top_models", {}) as Dictionary):
		var p := str(data["top_models"][key])
		if ResourceLoader.exists(p):
			var node := (load(p) as PackedScene).instantiate()
			ok(node.find_child("lamps", true, false) != null, "%s has no lamps node" % p.get_file())
			node.free()


## set_lights: each state changes the emission of its named material, on that car only.
func _light_states(data: Dictionary) -> void:
	var table: Dictionary = data.get("light_states", {})
	for slot: String in ["blade_light", "headlamp", "tail_light", "brake_light", "reverse_light", "indicator_left", "indicator_right", "screen"]:
		ok(table.get(slot, null) is Dictionary, "blade.json light_states has no %s" % slot)
	var look := CarLook.make("blade", "camera", "high")
	var other := CarLook.make("blade", "camera", "high")
	var off := {"lights_on": false, "brake": false, "reverse": false, "indicator_left": false, "indicator_right": false}
	CarLook.set_lights(look, off)
	var own: Dictionary = look.get_meta("light_materials", {})
	for slot: String in ["blade_light", "headlamp", "tail_light", "brake_light", "reverse_light", "indicator_left", "indicator_right"]:
		ok(own.get(slot) is ShaderMaterial, "set_lights gave no own %s material" % slot)
		if own.get(slot) is ShaderMaterial:
			ok(float((own[slot] as ShaderMaterial).get_shader_parameter("lit")) == 0.0, "all off: %s still lit" % slot)
	ok(_uses(look, own.get("headlamp")), "the car's surfaces do not use its own headlamp material")
	var light := look.get_node_or_null(CarLook.LIGHT_NAME) as Node3D
	ok(light == null or not light.visible, "lights off: the real light still shines")
	var want := {"lights_on": ["headlamp", "blade_light", "tail_light"], "brake": ["brake_light"], "reverse": ["reverse_light"],
			"indicator_left": ["indicator_left"], "indicator_right": ["indicator_right"]}
	for state: String in want:
		var st := off.duplicate()
		st[state] = true
		CarLook.set_lights(look, st)
		for slot: String in want[state]:
			if own.get(slot) is ShaderMaterial:
				ok(float((own[slot] as ShaderMaterial).get_shader_parameter("lit")) > 0.5, "%s did not light %s" % [state, slot])
		ok(CarLook.light_state(look)[state] == true, "light_state does not report %s" % state)
	var tail_on := float((own["tail_light"] as ShaderMaterial).get_shader_parameter("lit")) if own.get("tail_light") is ShaderMaterial else 0.0
	CarLook.set_lights(look, {"lights_on": true, "brake": true})
	if own.get("tail_light") is ShaderMaterial:
		ok(float((own["tail_light"] as ShaderMaterial).get_shader_parameter("lit")) > tail_on, "braking does not brighten the tail band (the far cars' brake light)")
	ok(own.get("screen") is ShaderMaterial and float((own["screen"] as ShaderMaterial).get_shader_parameter("power")) > 0.5,
			"lights on: the cabin screens stay off")
	light = look.get_node_or_null(CarLook.LIGHT_NAME) as Node3D
	ok(light != null and light.visible, "lights on: no real light at High")
	# the other car keeps the shared materials
	var shared := load(CarLook.MAT_DIR + "lamp_brake.tres") as ShaderMaterial
	ok(shared != null and float(shared.get_shader_parameter("lit")) == 0.0, "set_lights changed the shared brake material")
	ok(not _uses(other, own.get("brake_light")), "set_lights reached another car")
	# set_role keeps the car's own lamp materials and states
	CarLook.set_role(look, "near")
	ok(_uses(look, own.get("brake_light")), "set_role lost the car's light states")
	CarLook.set_role(look, "far")
	ok(_uses(look, own.get("tail_light")), "far role lost the car's tail light state")
	look.free()
	other.free()


func _uses(node: Node, mat: Variant) -> bool:
	if mat == null:
		return false
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var mi := node as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			if mi.get_surface_override_material(i) == mat:
				return true
	for c in node.get_children():
		if _uses(c, mat):
			return true
	return false


## Glass, lens, lamp and badge materials load, use the shared shaders, and
## every shader the car uses carries its phone renderer branch.
func _third_materials(data: Dictionary) -> void:
	var files := CarLook.slot_files(data)
	for slot: String in ["glass", "lamp_lens", "tail_lens", "headlamp", "badge", "etch", "badge_metal", "badge_inlay", "frame_metal", "glass_edge", "grille", "lamp_bowl"]:
		var mat := load(CarLook.MAT_DIR + str(files.get(slot, ""))) as ShaderMaterial
		ok(mat != null, "slot %s: no shader material" % slot)
		if mat != null:
			ok(mat.shader != null and mat.shader.resource_path.get_file() in SHARED_SHADERS, "slot %s: not a shared car shader" % slot)
	for f: String in PHONE_AWARE:
		var sh := load(CarLook.MAT_DIR + f) as Shader
		ok(sh != null, "%s does not load" % f)
		if sh != null:
			ok(sh.code.contains("car_env.gdshaderinc"), "%s has no phone renderer fallback (car_env)" % f)
	var inc := FileAccess.get_file_as_string(CarLook.MAT_DIR + "car_env.gdshaderinc")
	ok(inc.contains("RENDERER_COMPATIBILITY"), "car_env.gdshaderinc has no phone renderer branch")
	var glass := load(CarLook.MAT_DIR + str(files["glass"])) as ShaderMaterial
	ok(float(glass.get_shader_parameter("roughness")) <= 0.03, "glass is not sharp (roughness above 0.03)")
	ok(float(glass.get_shader_parameter("opacity_facing")) <= 0.35, "glass hides the cabin straight on")
	ok(float(glass.get_shader_parameter("opacity_grazing")) >= 0.85, "glass does not turn to a mirror at grazing angles")


## The invented badge set: atlas, index, every roster car with a maker and a
## model mark, no real maker's name anywhere in it.
func _badge_set() -> void:
	ok(ResourceLoader.exists(BADGE_ATLAS), "badge atlas missing")
	var atlas := load(BADGE_ATLAS) as Texture2D
	ok(atlas != null and atlas.get_width() == 2048 and atlas.get_height() >= 2048, "badge atlas is not 2048 wide")
	var size := _file_size(BADGE_ATLAS)
	print("  badge atlas %.2f MB" % (size / 1048576.0))
	ok(size > 0 and size <= 1536 * 1024, "badge atlas over 1.5 MB")
	ok(FileAccess.file_exists(BADGES_JSON), "cars/badges.json missing")
	var b: Variant = JSON.parse_string(FileAccess.get_file_as_string(BADGES_JSON))
	ok(b is Dictionary, "cars/badges.json unreadable")
	if not (b is Dictionary):
		return
	var cells: Dictionary = b.get("cells", {})
	var makers: Array = b.get("makers", [])
	ok(makers.size() >= 5 and makers.size() <= 8, "about six makers expected, %d listed" % makers.size())
	var maker_ids := []
	var words := []
	for m: Dictionary in makers:
		maker_ids.append(str(m.get("id", "")))
		words.append(str(m.get("name", "")))
		ok(cells.has(str(m.get("emblem", ""))) and cells.has(str(m.get("wordmark", ""))), "maker %s has no emblem or wordmark cell" % m.get("id"))
		ok(str(m.get("depicts", "")).length() > 20, "maker %s: no line on what its emblem depicts" % m.get("id"))
	var roster: Variant = JSON.parse_string(FileAccess.get_file_as_string(ROSTER_JSON))
	var cars: Dictionary = b.get("cars", {})
	var ids := []
	for c: Dictionary in (roster as Dictionary).get("cars", []):
		ids.append(str(c["id"]))
	ok(ids.size() == 16, "roster has %d cars, not 16" % ids.size())
	for id: String in ids:
		var e: Dictionary = cars.get(id, {})
		ok(str(e.get("maker", "")) in maker_ids, "roster car %s has no maker" % id)
		ok(cells.has(str(e.get("model_mark", ""))), "roster car %s has no model mark cell" % id)
		words.append(str(e.get("model_name", "")))
	for t: Dictionary in ((b.get("trim", {}) as Dictionary).get("sponsors", [])):
		words.append(str(t.get("text", "")))
	for w: String in words:
		for part: String in w.to_lower().split(" "):
			for real: String in REAL_MAKERS:
				ok(part != real and not (real.length() >= 4 and part.contains(real)), "badge name %s uses the real maker name %s" % [w, real])
	for cell: String in cells:
		var mat := str((cells[cell] as Dictionary).get("material", ""))
		ok(mat != "" and ResourceLoader.exists(CarLook.MAT_DIR + mat), "cell %s has no material" % cell)


## Blade's own marks: badges on LOD0 and LOD1, the cabin's marks under the
## cabin, the race trim on race roles and off in the garage.
func _blade_marks(data: Dictionary) -> void:
	for i in 2:
		var node := (load(str(data["lods"][i])) as PackedScene).instantiate()
		ok(node.find_child("badges", true, false) != null, "LOD%d has no badges node" % i)
		var names := _surface_names(node)
		for slot: String in (["badge_metal", "badge_inlay", "badge", "etch"] if i == 0 else ["badge"]):
			ok(slot in names, "LOD%d has no %s surface" % [i, slot])
		ok(node.find_child("decals", true, false) != null, "LOD%d has no race trim" % i)
		if i == 0:
			var cab := node.find_child("cabin", true, false)
			ok(cab != null and cab.find_child("cabin_marks", true, false) != null, "LOD0: the cabin's marks are not under the cabin")
		node.free()
	var look := CarLook.make("blade", "camera", "high")
	var dec := look.find_child("decals", true, false) as Node3D
	ok(dec != null and dec.visible, "race car: race trim not shown")
	CarLook.set_decals(look, false)
	ok(dec != null and not dec.visible, "set_decals(false) left the trim on")
	look.free()
	var g := CarLook.make("blade", "garage", "high")
	var gd := g.find_child("decals", true, false) as Node3D
	ok(gd != null and not gd.visible, "garage: race trim shown in the showroom")
	g.free()


## A roster car built on carkit: every badge spot slot shows its own atlas cell.
func _roster_badges(car: String, data: Dictionary) -> void:
	var b: Variant = data.get("badges", {})
	if not (b is Dictionary):
		return
	var files := CarLook.slot_files(data)
	var n := 0
	for k: String in b:
		var e: Variant = b[k]
		if e is Dictionary and (e as Dictionary).has("slot"):
			n += 1
			ok(str((e as Dictionary).get("material", "")).begins_with("badge_cells/"), "%s badge %s has no atlas cell" % [car, k])
			ok(str(files.get(str(e["slot"]), "")) == str(e.get("material", "")), "%s: the loader does not give %s its cell" % [car, e["slot"]])
	ok(n >= 4, "%s: fewer than four badge spots filled" % car)


## A roster car on carkit: one loader function drives its lamps too.
func _roster_lights(car: String, data: Dictionary) -> void:
	if not ("brake" in (data.get("slots", []) as Array)):
		return
	var look := CarLook.make(car, "camera", "high")
	CarLook.set_lights(look, {"lights_on": true, "brake": false})
	var own: Dictionary = look.get_meta("light_materials", {})
	ok(own.get("brake") is StandardMaterial3D, "%s: set_lights gave no own brake material" % car)
	if own.get("brake") is StandardMaterial3D:
		var e0 := (own["brake"] as StandardMaterial3D).emission_energy_multiplier
		CarLook.set_lights(look, {"brake": true})
		ok((own["brake"] as StandardMaterial3D).emission_energy_multiplier > e0, "%s: braking does not brighten the brake lamps" % car)
	look.free()


## A look's own paint finish ("paint_params") reaches its paint, and only its own copy of it.
func _paint_finish() -> void:
	for f in DirAccess.get_files_at("res://games/unleashed/cars"):
		if not f.ends_with(".json"):
			continue
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://games/unleashed/cars/" + f))
		if not data is Dictionary or not (data as Dictionary).has("paint_params"):
			continue
		var finish: Dictionary = data["paint_params"]
		CarLook.use_map = false
		var look := CarLook.make(f.get_basename(), "camera", "high")
		var other := CarLook.make("blade_gt", "camera", "high")
		CarLook.use_map = true
		for key: String in finish:
			ok(key == "flake_amount" or key in CarLook.PAINT_PARAMS, "%s: paint_params has the unknown name %s" % [f, key])
			ok(is_equal_approx(float((look.get_meta("paint_material") as ShaderMaterial).get_shader_parameter(key)), float(finish[key])),
					"%s: the paint does not carry %s" % [f, key])
		ok(not is_equal_approx(float((other.get_meta("paint_material") as ShaderMaterial).get_shader_parameter("flake_amount")), 0.0), "another car lost its flake")
		look.free()
		other.free()
