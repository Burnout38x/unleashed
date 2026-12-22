extends RefCounted
## The one loader for how a car looks (S12, DESIGN.md "Opponent cars (owner's
## rule, 2026-12-14)"). Every car in a race, the player's, a bot's, a second
## human's and a far car on rails, gets its visible model here. No class_name:
##
##   const CarLook := preload("res://games/unleashed/cars/car_look.gd")
##
## Contract
##   CarLook.make(car_id, role, tier) -> Node3D
##       role "camera" | "near" | "far" | "garage", tier "low" | "medium" | "high" | "ultra" | "apex".
##       Returns a root Node3D in car space: nose to -Z, origin on the ground at
##       the centre, scaled to the look's length (4.2 m, the physics body).
##       camera: the tier's level of detail, full paint (flake), cabin, one real
##               light at High and above.
##       near:   one level lower, no flake, no cabin; casts shadows at Medium and
##               above, a soft blob at Low.
##       far:    the lowest level, no flake, no cabin, textures one mip lower,
##               no shadow casting, a soft blob.
##       garage: the garage and photo model of the tier (look data "detail"),
##               otherwise as camera.
##       Detail steps: 0..3 are the four lods; -1, -2, -3 the top tier models
##       (look data "top_models": 150 k and 250 k race models, 400 k photo model),
##       used when their file is installed, else LOD0. Texture sets (occlusion,
##       normal, rough_metal) per tier from look data "texture_sets".
##       An unknown car_id shows Blade and pushes one warning (never a box).
##   CarLook.set_role(look, role)      swaps level of detail and options in place:
##                                     same root, same transform, same paint.
##   CarLook.set_paint(look, colour)   that car's paint only.
##   CarLook.wheel_nodes(look) -> Array[Node3D]   front left, front right, rear
##       left, rear right. Each spins about its local X: a positive angle rolls
##       forward, so  wheel.rotate_object_local(Vector3.RIGHT, metres / CarLook.wheel_radius(look)).
##       spin_wheels(look, metres) does that for all four.
##   CarLook.model_path(car_id, role, tier) -> String   the model file a role uses
##       (race/car_model.gd asks this).
##   CarLook.set_lights(look, {"lights_on": bool, "brake": bool, "reverse": bool,
##       "indicator_left": bool, "indicator_right": bool})   that car's lamps only
##       (keys left out keep their state). Look data "light_states" says which
##       lamp material each state drives; the first call gives the car its own
##       copies of those materials. lights_on also switches the real light.
##       CarLook.light_state(look) -> Dictionary   the states last set.
##   CarLook.set_decals(look, on)      the race trim (number panel, sponsor marks):
##       look data node "decals"; on by default for race roles, off for "garage".
##
## Loading without a stall: call CarLook.request(car_id, role, tier) early (race
## setup, countdown, loading screen). It starts ResourceLoader.load_threaded_request
## for that model and the shared materials. CarLook.is_ready(...) turns true when
## the model is in memory; make() then takes the threaded result and never
## blocks. make() without a request still works, it just loads on the spot.

const LOOK_DIR := "res://games/unleashed/cars/"
const MAT_DIR := "res://games/unleashed/materials/car/"
const FALLBACK_ID := "blade"
const ROLES := ["camera", "near", "far", "garage"]
const TIERS := ["low", "medium", "high", "ultra", "apex"]
## Level of detail the camera's car uses per tier (0 = 80 k triangles ... 3 = 5 k),
## for a car whose look data has no "detail" table. With one (Blade), Ultra and
## Apex use the 150 k and 250 k top tier models when installed.
const TIER_LOD := {"low": 2, "medium": 1, "high": 0, "ultra": 0, "apex": 0}
const SLOTS := ["paint", "glass", "trim", "blade_light", "tail_light", "wheel_cover", "rim_light"]
const MAT_FILES := {
	"paint": "car_paint.tres", "glass": "glass.tres", "trim": "trim.tres", "blade_light": "blade_light.tres",
	"tail_light": "tail_light.tres", "wheel_cover": "wheel_cover.tres", "rim_light": "rim_light.tres",
}
## Top tier models by detail step (look data "top_models").
const TOP_KEYS := {-1: "race_150k", -2: "race_250k", -3: "photo_400k"}
## Per car texture maps the paint takes, by look data key and shader parameter.
const TEXTURE_KINDS := {"occlusion": "occlusion_map", "normal": "normal_map", "rough_metal": "rough_metal_map"}
const MODEL_NAME := "Model"
const BLOB_NAME := "ShadowBlob"
const LIGHT_NAME := "BladeLight"
## A car's own finish (look data "paint_params"), for example matt armour. The colour stays the player's choice.
const PAINT_PARAMS := ["metallic", "roughness", "clearcoat_amount", "clearcoat_roughness", "orange_peel"]
const LIGHT_STATES := ["lights_on", "brake", "reverse", "indicator_left", "indicator_right"]
## Light states for a car whose look data has no "light_states": the lamp slots
## of the cars built on art_src/cars/carkit.py (standard materials: "energy" is
## the emission at level 1) and the cabin screens.
const DEFAULT_LIGHT_STATES := {
	"lights_on": {"energy": 5.0, "off": 0.0, "lights_on": 1.0},
	"brake": {"energy": 2.0, "off": 0.0, "lights_on": 1.0, "brake": 2.5},
	"reverse": {"energy": 5.0, "off": 0.0, "reverse": 1.0},
	"indicator": {"energy": 6.0, "off": 0.0, "indicator_left": 1.0, "indicator_right": 1.0},
	"screen": {"param": "power", "off": 0.0, "lights_on": 1.0},
}

static var _data := {}
static var _materials := {}
static var _warned := {}
static var _blob_mesh: ArrayMesh
static var _blob_material: StandardMaterial3D
## The last warning this loader pushed (tests read it).
static var last_warning := ""
## Roster cars drawn by a generated look (cars/look_map.json: roster id -> look id
## and the tiers it is used at). make(), model_path(), request() and is_ready()
## draw the mapped look when its files are present, so a car looks the same
## however it is driven (physics, rails, garage). Tests of a roster car's own
## look set use_map false.
const LOOK_MAP := "res://games/unleashed/cars/look_map.json"
static var use_map := true
static var _map: Variant = null


# --- Public -------------------------------------------------------------

## The look a roster id is drawn with at a tier (see LOOK_MAP); the id itself when unmapped.
static func drawn_id(car_id: String, tier: String = "high") -> String:
	if not use_map:
		return car_id
	if _map == null:
		_map = {}
		if FileAccess.file_exists(LOOK_MAP):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(LOOK_MAP))
			if parsed is Dictionary:
				_map = (parsed as Dictionary).get("looks", {})
	var row: Variant = (_map as Dictionary).get(car_id.to_lower(), null)
	if not (row is Dictionary) or not (tier in ((row as Dictionary).get("tiers", []) as Array)):
		return car_id
	var gen := str(row.get("look", ""))
	if gen.is_empty() or not FileAccess.file_exists(LOOK_DIR + gen + ".json"):
		return car_id
	for p: Variant in look_data(gen).get("lods", []):
		if not ResourceLoader.exists(str(p)):
			return car_id
	return gen


static func make(car_id: String, role: String = "camera", tier: String = "high") -> Node3D:
	car_id = drawn_id(car_id, tier if tier in TIERS else "high")
	var data := look_data(car_id)
	role = role if role in ROLES else "camera"
	tier = tier if tier in TIERS else "high"
	var root := Node3D.new()
	root.name = "CarLook"
	root.set_meta("car_id", str(data["id"]))
	root.set_meta("tier", tier)
	var paint := (_material("paint") as ShaderMaterial).duplicate() as ShaderMaterial
	paint.set_shader_parameter("paint_colour", Color(str(data.get("default_paint", "#1c3f7a"))))
	var tex := _occlusion(data, tier)
	if tex != null:
		paint.set_shader_parameter("occlusion_map", tex)
	_apply_textures(paint, data, tier)
	var finish: Dictionary = data.get("paint_params", {})
	for key: String in PAINT_PARAMS:
		if finish.has(key):
			paint.set_shader_parameter(key, clampf(float(finish[key]), 0.0, 1.0))
	root.set_meta("paint_material", paint)
	_build(root, data, role)
	return root


static func set_role(look: Node3D, role: String) -> void:
	if look == null or not look.has_meta("car_id") or not (role in ROLES):
		return
	if str(look.get_meta("role", "")) == role:
		return
	_build(look, look_data(str(look.get_meta("car_id"))), role)


static func set_paint(look: Node3D, colour: Color) -> void:
	if look == null or not look.has_meta("paint_material"):
		return
	(look.get_meta("paint_material") as ShaderMaterial).set_shader_parameter("paint_colour", colour)


static func paint_of(look: Node3D) -> Color:
	if look == null or not look.has_meta("paint_material"):
		return Color.BLACK
	return (look.get_meta("paint_material") as ShaderMaterial).get_shader_parameter("paint_colour")


static func wheel_nodes(look: Node3D) -> Array:
	var out: Array = []
	if look == null or not look.has_meta("car_id"):
		return out
	var model := look.get_node_or_null(MODEL_NAME)
	if model == null:
		return out
	for wheel_name: String in look_data(str(look.get_meta("car_id")))["nodes"]["wheels"]:
		var n := model.find_child(wheel_name, true, false)
		if n is Node3D:
			out.append(n)
	return out


## Wheel radius in car space (m).
static func wheel_radius(look: Node3D) -> float:
	return float(look.get_meta("wheel_radius", 0.34)) if look != null else 0.34


## Rolls all four wheels by the distance the car moved forward (m).
static func spin_wheels(look: Node3D, metres: float) -> void:
	var angle := metres / maxf(wheel_radius(look), 0.01)
	for w: Node3D in wheel_nodes(look):
		w.rotate_object_local(Vector3.RIGHT, angle)


## Sets that car's light states (see the contract above).
static func set_lights(look: Node3D, states: Dictionary) -> void:
	if look == null or not look.has_meta("car_id"):
		return
	var data := look_data(str(look.get_meta("car_id")))
	var cur: Dictionary = (look.get_meta("light_state", {}) as Dictionary).duplicate()
	for k: String in LIGHT_STATES:
		if states.has(k):
			cur[k] = bool(states[k])
	look.set_meta("light_state", cur)
	var table: Dictionary = data.get("light_states", DEFAULT_LIGHT_STATES)
	var files := slot_files(data)
	var slots := _slots(data)
	var own: Dictionary = look.get_meta("light_materials", {})
	for slot: String in table:
		if not (table[slot] is Dictionary) or not (slot in slots):
			continue
		var row: Dictionary = table[slot]
		if not own.has(slot):
			var src := _material(slot, str(files.get(slot, "")))
			if not (src is ShaderMaterial or src is StandardMaterial3D):
				continue
			own[slot] = src.duplicate()
		var level := float(row.get("off", 0.0))
		for k: String in LIGHT_STATES:
			if bool(cur.get(k, false)):
				level += float(row.get(k, 0.0))
		level = clampf(level, 0.0, 4.0)
		if own[slot] is ShaderMaterial:
			(own[slot] as ShaderMaterial).set_shader_parameter(str(row.get("param", "lit")), level)
		else:
			(own[slot] as StandardMaterial3D).emission_energy_multiplier = float(row.get("energy", 5.0)) * level
	look.set_meta("light_materials", own)
	var m := look.get_node_or_null(MODEL_NAME)
	if m != null:
		_apply_own(m, own, _slots(data))
	var light := look.get_node_or_null(LIGHT_NAME) as Node3D
	if light != null:
		light.visible = bool(cur.get("lights_on", true))


static func light_state(look: Node3D) -> Dictionary:
	return look.get_meta("light_state", {}) if look != null else {}


## Shows or hides that car's race trim (look data node "decals").
static func set_decals(look: Node3D, on: bool) -> void:
	if look == null or not look.has_meta("car_id"):
		return
	look.set_meta("decals", on)
	_decals(look, look_data(str(look.get_meta("car_id"))))


static func model_path(car_id: String, role: String = "camera", tier: String = "high") -> String:
	var data := look_data(drawn_id(car_id, tier))
	return detail_path(data, detail_index(data, role, tier))


## The detail step a role uses at a tier: 0..3 the lods, -1..-3 the top tier
## models (look data "detail"; falls back to LOD0 when a top model is not installed).
static func detail_index(data: Dictionary, role: String, tier: String) -> int:
	var count := (data["lods"] as Array).size()
	var table: Dictionary = data.get("detail", {})
	var base := int((table.get("camera", {}) as Dictionary).get(tier, TIER_LOD.get(tier, 0)))
	var idx := base
	match role:
		"near":
			idx = base + 1
		"far":
			idx = count - 1
		"garage":
			idx = int((table.get("garage", {}) as Dictionary).get(tier, base))
	idx = clampi(idx, -3, count - 1)
	while idx < 0 and not ResourceLoader.exists(detail_path(data, idx)):
		idx += 1
	return idx


static func detail_path(data: Dictionary, idx: int) -> String:
	if idx >= 0:
		var lods: Array = data["lods"]
		return str(lods[mini(idx, lods.size() - 1)])
	return str((data.get("top_models", {}) as Dictionary).get(TOP_KEYS.get(idx, ""), ""))


static func lod_index(role: String, tier: String, count: int = 4) -> int:
	var base := int(TIER_LOD.get(tier, 0))
	match role:
		"near":
			return mini(base + 1, count - 1)
		"far":
			return count - 1
	return mini(base, count - 1)


static func request(car_id: String, role: String = "camera", tier: String = "high") -> void:
	var paths: Array = [model_path(car_id, role, tier)]
	var data := look_data(drawn_id(car_id, tier))
	for slot: String in _slots(data):
		paths.append(_material_path(slot, data))
	for kind: String in TEXTURE_KINDS:
		var tex := _texture_path(data, kind, tier)
		if tex != "" and not (tex in paths):
			paths.append(tex)
	for p: String in paths:
		if ResourceLoader.load_threaded_get_status(p) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE \
				and not ResourceLoader.has_cached(p):
			ResourceLoader.load_threaded_request(p)


static func is_ready(car_id: String, role: String = "camera", tier: String = "high") -> bool:
	var p := model_path(car_id, role, tier)
	return ResourceLoader.has_cached(p) or ResourceLoader.load_threaded_get_status(p) == ResourceLoader.THREAD_LOAD_LOADED


## Look data from cars/<id>.json; an unknown id gives Blade's, with one warning.
static func look_data(car_id: String) -> Dictionary:
	var id := car_id.to_lower()
	if _data.has(id):
		return _data[id]
	var d := _read(LOOK_DIR + id + ".json")
	if d.is_empty():
		if not _warned.has(id):
			_warned[id] = true
			last_warning = "car_look: no look for car id '%s', showing %s" % [car_id, FALLBACK_ID]
			push_warning(last_warning)
		d = _read(LOOK_DIR + FALLBACK_ID + ".json") if id != FALLBACK_ID else {}
		if d.is_empty():
			push_error("car_look: the fallback look %s.json is missing" % FALLBACK_ID)
			return {"id": FALLBACK_ID, "lods": [""], "nodes": {"wheels": []}}
	_data[id] = d
	return d


# --- Building -----------------------------------------------------------

static func _build(root: Node3D, data: Dictionary, role: String) -> void:
	var tier := str(root.get_meta("tier", "high"))
	var lod := detail_index(data, role, tier)
	var path := detail_path(data, lod)
	var old := root.get_node_or_null(MODEL_NAME)
	if old == null or int(root.get_meta("lod", -99)) != lod:
		var scene := _scene(path)
		var model: Node3D = scene.instantiate() as Node3D if scene != null else null
		if model != null:
			var s := float(data.get("length_m", 4.2)) / float(data.get("model_length", 4.4))
			model.name = MODEL_NAME
			model.transform = Transform3D(Basis(Vector3.UP, PI).scaled(Vector3(s, s, s)), Vector3.ZERO)
			if old != null:
				root.remove_child(old)
				old.queue_free()
			root.add_child(model)
			root.set_meta("lod", lod)
			root.set_meta("model_path", path)
			root.set_meta("wheel_radius", float(data.get("model_wheel_radius", 0.36)) * s)
	var m := root.get_node_or_null(MODEL_NAME) as Node3D
	root.set_meta("role", role)
	if m == null:
		return
	var paint := root.get_meta("paint_material") as ShaderMaterial
	var far := role == "far"
	var full := role == "camera" or role == "garage"
	var flake := clampf(float((data.get("paint_params", {}) as Dictionary).get("flake_amount", 1.0)), 0.0, 1.0)
	paint.set_shader_parameter("flake_amount", flake if full else 0.0)
	paint.set_shader_parameter("texture_lod_bias", 1.0 if far else 0.0)
	var cast := not far and not (role == "near" and tier == "low")
	_apply(m, paint, cast, _slots(data), slot_files(data))
	_apply_own(m, look_own(root), _slots(data))
	_decals(root, data)
	var cabin := m.find_child(str(data["nodes"].get("cabin", "cabin")), true, false)
	if cabin is Node3D:
		(cabin as Node3D).visible = full
	_blob(root, not cast)
	_light(root, data, full and tier in ["high", "ultra", "apex"])


static func _apply(node: Node, paint: Material, cast: bool, slots: Array = SLOTS, files: Dictionary = {}) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mi.mesh != null:
			for i in mi.mesh.get_surface_count():
				var slot := _slot_of(mi.mesh, i, slots)
				mi.set_surface_override_material(i, paint if slot == "paint" else _material(slot, str(files.get(slot, ""))))
	for c in node.get_children():
		_apply(c, paint, cast, slots, files)


## A car's own copies of its lamp materials (set_lights), over the shared ones.
static func _apply_own(node: Node, own: Dictionary, slots: Array) -> void:
	if own.is_empty():
		return
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var mi := node as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var slot := _slot_of(mi.mesh, i, slots)
			if own.has(slot):
				mi.set_surface_override_material(i, own[slot])
	for c in node.get_children():
		_apply_own(c, own, slots)


static func look_own(root: Node3D) -> Dictionary:
	return root.get_meta("light_materials", {})


static func _decals(root: Node3D, data: Dictionary) -> void:
	var m := root.get_node_or_null(MODEL_NAME)
	var name := str((data.get("nodes", {}) as Dictionary).get("decals", ""))
	if m == null or name == "":
		return
	var n := m.find_child(name, true, false) as Node3D
	if n != null:
		n.visible = bool(root.get_meta("decals", str(root.get_meta("role", "camera")) != "garage"))


static func _slot_of(mesh: Mesh, surface: int, slots: Array = SLOTS) -> String:
	var mat := mesh.surface_get_material(surface)
	var n := mat.resource_name if mat != null else ""
	if n == "" and mesh is ArrayMesh:
		n = (mesh as ArrayMesh).surface_get_name(surface)
	n = n.to_lower()
	for slot: String in slots:
		if n == slot or n.begins_with(slot + "."):
			return slot
	return "trim"


static func _material(slot: String, file: String = "") -> Material:
	var path: String = MAT_DIR + (file if file != "" else str(MAT_FILES.get(slot, "trim.tres")))
	if not _materials.has(path):
		var res: Resource = null
		if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_LOADED:
			res = ResourceLoader.load_threaded_get(path)
		else:
			res = load(path)
		_materials[path] = res
	return _materials[path]


## The material slots of a car (look data "slots", else the base seven).
static func _slots(data: Dictionary) -> Array:
	var s: Array = data.get("slots", [])
	return s if not s.is_empty() else SLOTS


## A car's material file per slot: look data "slot_files", with each badge spot
## (look data "badges" entries that name a "slot" and a "material", e.g.
## badge_cells/emblem_stavek.tres) showing its own atlas cell.
static func slot_files(data: Dictionary) -> Dictionary:
	var files: Dictionary = (data.get("slot_files", {}) as Dictionary).duplicate()
	var badges: Variant = data.get("badges", {})
	if badges is Dictionary:
		for k: String in badges:
			var e: Variant = badges[k]
			if e is Dictionary and (e as Dictionary).has("slot") and (e as Dictionary).has("material"):
				files[str(e["slot"])] = str(e["material"])
	return files


static func _material_path(slot: String, data: Dictionary) -> String:
	var files := slot_files(data)
	return MAT_DIR + str(files.get(slot, MAT_FILES.get(slot, "trim.tres")))


static func _scene(path: String) -> PackedScene:
	if path == "":
		return null
	var status := ResourceLoader.load_threaded_get_status(path)
	if status == ResourceLoader.THREAD_LOAD_LOADED or status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return ResourceLoader.load_threaded_get(path) as PackedScene
	if not ResourceLoader.exists(path):
		push_error("car_look: model missing " + path)
		return null
	return load(path) as PackedScene


static func _occlusion_path(data: Dictionary, tier: String) -> String:
	return _texture_path(data, "occlusion", tier)


static func _occlusion(data: Dictionary, tier: String) -> Texture2D:
	return _texture(_occlusion_path(data, tier))


## The texture set a tier uses: "phone" (512), "desktop" (2048) or "top" (4096).
static func texture_set(data: Dictionary, tier: String) -> String:
	var sets: Dictionary = data.get("texture_sets", {})
	return str(sets.get(tier, "phone" if tier in ["low", "medium"] else "desktop"))


## A per car map of the tier's set; the desktop (or phone) set when the top set is not installed.
static func _texture_path(data: Dictionary, kind: String, tier: String) -> String:
	var paths: Dictionary = data.get(kind, {})
	var p := str(paths.get(texture_set(data, tier), ""))
	if p != "" and ResourceLoader.exists(p):
		return p
	return str(paths.get("phone" if tier in ["low", "medium"] else "desktop", ""))


static func _texture(p: String) -> Texture2D:
	if p == "" or not ResourceLoader.exists(p):
		return null
	if ResourceLoader.load_threaded_get_status(p) == ResourceLoader.THREAD_LOAD_LOADED:
		return ResourceLoader.load_threaded_get(p) as Texture2D
	return load(p) as Texture2D


## Normal and rough_metal maps of the tier's set onto a car's paint (occlusion is set by make()).
static func _apply_textures(paint: ShaderMaterial, data: Dictionary, tier: String) -> void:
	for kind: String in TEXTURE_KINDS:
		if kind == "occlusion":
			continue
		var tex := _texture(_texture_path(data, kind, tier))
		if tex != null:
			paint.set_shader_parameter(TEXTURE_KINDS[kind], tex)


## A soft dark ellipse on the ground under the car (built from arrays, not a
## primitive mesh; tagged not_body so race checks skip it).
static func _blob(root: Node3D, on: bool) -> void:
	var blob := root.get_node_or_null(BLOB_NAME) as MeshInstance3D
	if not on:
		if blob != null:
			blob.visible = false
		return
	if blob == null:
		if _blob_mesh == null:
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-1.15, 0.02, -2.45), Vector3(1.15, 0.02, -2.45),
					Vector3(1.15, 0.02, 2.45), Vector3(-1.15, 0.02, 2.45)])
			arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
			arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
			arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 2, 1, 0, 3, 2])
			_blob_mesh = ArrayMesh.new()
			_blob_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			var g := Gradient.new()
			g.set_color(0, Color(0, 0, 0, 0.62))
			g.set_color(1, Color(0, 0, 0, 0.0))
			var t := GradientTexture2D.new()
			t.gradient = g
			t.fill = GradientTexture2D.FILL_RADIAL
			t.fill_from = Vector2(0.5, 0.5)
			t.fill_to = Vector2(0.5, 0.0)
			t.width = 64
			t.height = 64
			_blob_material = StandardMaterial3D.new()
			_blob_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_blob_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			_blob_material.albedo_texture = t
			_blob_material.albedo_color = Color.WHITE
		blob = MeshInstance3D.new()
		blob.name = BLOB_NAME
		blob.mesh = _blob_mesh
		blob.material_override = _blob_material
		blob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		blob.set_meta("not_body", true)
		root.add_child(blob)
	blob.visible = true


static func _light(root: Node3D, data: Dictionary, on: bool) -> void:
	var light := root.get_node_or_null(LIGHT_NAME) as SpotLight3D
	if not on:
		if light != null:
			light.queue_free()
			root.remove_child(light)
		return
	if light != null:
		return
	var mount: Array = data.get("model_light_mount", [0.0, 0.52, 2.16])
	var s := float(data.get("length_m", 4.2)) / float(data.get("model_length", 4.4))
	light = SpotLight3D.new()
	light.name = LIGHT_NAME
	# model +Z is the nose; the look turns it to -Z
	light.position = Vector3(-float(mount[0]) * s, float(mount[1]) * s, -float(mount[2]) * s - 0.05)
	light.rotation = Vector3(deg_to_rad(-6.0), 0.0, 0.0)
	light.light_color = Color("#f4f2ed")
	light.light_energy = 6.0
	light.spot_range = 45.0
	light.spot_angle = 32.0
	light.spot_attenuation = 0.8
	light.shadow_enabled = false
	light.visible = bool((root.get_meta("light_state", {}) as Dictionary).get("lights_on", true))
	root.add_child(light)


static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}
