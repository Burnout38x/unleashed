extends Node
## One car's damage (S7, DESIGN.md section 8): dents that follow the impact
## point and strength, scuffs, cracked glass, loose parts from the capped pool,
## sparks, smoke, glass and debris, the light flicker after a nose hit, a mild
## handling pull, and a full repair on respawn. Wheeled and hover bodies.
##
## Use: add as the car's child "Damage" (any scripts/car.gd car, after its
## _ready). It finds the look (the car's "Body" node, cars/car_look.gd), cuts
## the loose panels out of the body mesh (damage/mesh_split.gd: regions from the
## mesh's bounds, so no exact node names are needed; the body is the node
## "body" or else the biggest mesh), swaps the car's materials for per car
## damage copies (damage/damage_shader.gd) and listens to the bus:
##   contact(a, b, strength, point)  a hit on this car (a == car_id)
##   respawned(car)                  repair
## or call hit_world(point, strength, other_velocity) / hit_local(point, strength, dir) directly.
## The car's damage_stage is kept up to date (1 scuffs, 2 dents, 3 parts off).
## A level of detail swap (CarLook.set_role) rebuilds the model: the damage is
## put back on the new model by itself.
##
## Costs: dents are drawn by the graphics card (no mesh rebuild); the CPU sets
## few uniforms only when the car is hit; per frame it only watches for a level of
## detail swap, the paint and the light flicker (cpu_usec_avg, measured).

const DamageModel := preload("res://games/unleashed/damage/damage_model.gd")
const MeshSplit := preload("res://games/unleashed/damage/mesh_split.gd")
const DamageShader := preload("res://games/unleashed/damage/damage_shader.gd")
const LoosePool := preload("res://games/unleashed/damage/loose_pool.gd")
const CrashFx := preload("res://games/unleashed/fx/crash_fx.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const CarLook := preload("res://games/unleashed/cars/car_look.gd")
const Store := preload("res://games/unleashed/scripts/settings_store.gd")
const TyreSmoke := preload("res://games/unleashed/fx/tyre_smoke.gd")
const EDGE_SHADER := "res://games/unleashed/damage/edge.gdshader"
const INNER_SHADER := "res://games/unleashed/damage/inner.gdshader"
## Paint left on a car that scrapes a wall (concrete and tyre rubber).
const WALL_TRANSFER := Color(0.33, 0.32, 0.30, 0.8)
## Tiers that darken the inside of the body once a panel is off (one more pass of the body).
const INNER_TIERS := ["high", "ultra", "apex"]

## Physics layer of loose parts: they hit the world (layer 1) but never cars.
const PIECE_LAYER := 1 << 15
const WORLD_MASK := 1
const PIECE_LIFE := 8.0
const FLICKER_TIME := 2.4

signal damaged(result: Dictionary)
signal part_lost(part: String, piece: Node3D)
signal repaired

## "" = the settings tier.
@export var tier := ""
@export var listen_bus := true
## "Realistic damage" (off by default): damage costs up to 10% top speed.
@export var realistic := false
## Cut the panels on a worker thread (false: at once, as the tests do).
@export var cut_async := true
## Mild pull toward the damaged side (multiplies the model's pull).
@export var pull_scale := 1.0
## Effects on (tests may turn them off).
@export var effects := true

var model := DamageModel.new()
var car: Node3D
var look: Node3D
var body_mesh: MeshInstance3D
## name -> {node: MeshInstance3D, box: AABB car space, centre: Vector3 car space, host: Node3D}
var parts := {}
var pods := {}
var glass_boxes: Array = []
var body_box := AABB()
var drive_type := "wheels"
## microseconds of CPU in this node's frame work, averaged (measure)
var cpu_usec_avg := 0.0
var patched := 0

var _mats: Array = []           # the car's damage materials
var _paint_col := Color(-1, -1, -1)
var _model_id := 0
var _flicker := 0.0
var _flick_state := true
var _top_speed0 := -1.0
var _paint_sync := 0.0
var _lamp_copies := {}         # source lamp material id -> its damage copy
var _light_state: Variant = null
var _last_hit := Vector3.ZERO
var _edge_mat: ShaderMaterial
var _inner_mat: ShaderMaterial
var tyre_smoke: Node3D
var _replay_hidden := false
var _replay_clones: Array = []
var _replay_shown: Array = []
var _replay_overlay: Material
## Cut meshes by source mesh: the same model is cut once for every car that uses it.
static var _cuts := {}
var _task := -1
var _task_key := 0
var _task_src: Mesh
var _task_out := {}


func _ready() -> void:
	car = get_parent() as Node3D
	if tier.is_empty():
		tier = Store.shared_tier()
	LoosePool.tier = tier
	if car != null and "drive_type" in car:
		drive_type = str(car.get("drive_type"))
	if car != null and not car.is_node_ready():
		await car.ready   # added before the car built its look
	attach()
	if listen_bus:
		var bus := Events.bus()
		bus.contact.connect(_on_contact)
		bus.respawned.connect(_on_respawned)
		bus.takedown.connect(_on_takedown)
	if car != null and drive_type != "hover" and effects:
		tyre_smoke = TyreSmoke.new()
		tyre_smoke.set("tier", tier)
		car.add_child.call_deferred(tyre_smoke)


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	var bus := Events.bus()
	if bus.contact.is_connected(_on_contact):
		bus.contact.disconnect(_on_contact)
	if bus.respawned.is_connected(_on_respawned):
		bus.respawned.disconnect(_on_respawned)
	if bus.takedown.is_connected(_on_takedown):
		bus.takedown.disconnect(_on_takedown)


## Forgets every cut mesh (tests; a new session starts empty anyway).
static func clear_cuts() -> void:
	_cuts.clear()


func car_id() -> String:
	return str(car.get("car_id")) if car != null and "car_id" in car else str(car.name) if car != null else ""


func is_camera_car() -> bool:
	return car == null or not ("look_role" in car) or str(car.get("look_role")) == "camera"


# --- attach: find the look, cut the panels, swap the materials ------------

func attach() -> void:
	parts.clear()
	pods.clear()
	glass_boxes.clear()
	_mats = []
	look = null
	body_mesh = null
	if car == null:
		return
	look = car.get_node_or_null("Body") as Node3D
	if look == null:
		return
	var root := look.get_node_or_null(CarLook.MODEL_NAME) as Node3D
	if root == null:
		root = look
	_model_id = root.get_instance_id()
	var meshes := _meshes(root)
	if meshes.is_empty():
		return
	body_mesh = _find_body(meshes)
	body_box = _box_in_look(body_mesh)
	# a far car shows its damage but sheds no parts (DESIGN.md section 10)
	if not ("look_role" in car) or str(car.get("look_role")) != "far":
		_cut_body()
		_cut_surfaces(root)
	_glass(meshes)
	_patch_all(root)
	for g: String in model.gone:
		if parts.has(g):
			(parts[g]["node"] as Node3D).visible = false
	_apply_model()


func _meshes(n: Node) -> Array:
	var out: Array = []
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		out.append(n)
	for c in n.get_children():
		out.append_array(_meshes(c))
	return out


func _find_body(meshes: Array) -> MeshInstance3D:
	for m: MeshInstance3D in meshes:
		if String(m.name).to_lower() == "body":
			return m
	var best: MeshInstance3D = meshes[0]
	var best_v := -1.0
	for m: MeshInstance3D in meshes:
		var v := m.mesh.get_aabb().get_volume()
		if v > best_v:
			best_v = v
			best = m
	return best


## A mesh node's transform in the look's space (car space: nose -Z, ground y 0).
func _in_look(n: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var p: Node = n
	while p != null and p != look:
		if p is Node3D:
			xf = (p as Node3D).transform * xf
		p = p.get_parent()
	return xf


func _box_in_look(m: MeshInstance3D) -> AABB:
	return _in_look(m) * m.mesh.get_aabb()


func _active_mats(m: MeshInstance3D) -> Array:
	var out: Array = []
	for s in m.mesh.get_surface_count():
		out.append(m.get_active_material(s))
	return out


func _cut_body() -> void:
	if body_mesh == null:
		return
	var src := body_mesh.mesh
	var xf := _in_look(body_mesh)
	# regions are laid out in car space (nose -Z), then taken into the mesh's own space
	var look_boxes := MeshSplit.region_boxes(xf * src.get_aabb())
	var boxes := {}
	for k: String in look_boxes:
		boxes[k] = xf.affine_inverse() * (look_boxes[k] as AABB)
	var key := src.get_rid().get_id()
	var res: Dictionary = _cuts.get(key, {})
	if res.is_empty():
		if cut_async and _task < 0:
			# the heavy part on a worker thread; the panels appear when it is done
			var fetched := MeshSplit.fetch(src)
			var paint := _paint_surfaces(body_mesh)
			_task_key = key
			_task_src = src
			_task = WorkerThreadPool.add_task(func() -> void: _task_out = MeshSplit.assemble(MeshSplit.cut(fetched, boxes, paint), src, []), false, "car damage cut")
			return
		if _task >= 0:
			return
		res = MeshSplit.split(src, boxes, [], _paint_surfaces(body_mesh))
		_cuts[key] = res
	var mats := _active_mats(body_mesh)
	_set_mesh(body_mesh, res["rest"], _pick_mats(mats, res["surfaces"]["rest"]))
	for k: String in boxes:
		if not res.has(k):
			continue
		var mi := MeshInstance3D.new()
		mi.name = "Loose_" + k
		mi.cast_shadow = body_mesh.cast_shadow
		mi.layers = body_mesh.layers
		body_mesh.add_child(mi)
		_set_mesh(mi, res[k], _pick_mats(mats, res["surfaces"][k]))
		parts[k] = {"node": mi, "box": look_boxes[k], "centre": (look_boxes[k] as AABB).get_center(), "host": body_mesh}
		# the torn rim, on the piece and round the hole; drawn only once the part is off
		if res.has("edge_" + k):
			for holder: Node3D in [mi, body_mesh]:
				var e := MeshInstance3D.new()
				e.name = "Edge_" + k
				e.mesh = res["edge_" + k]
				if (e.mesh as ArrayMesh).surface_get_material(0) == null:
					(e.mesh as ArrayMesh).surface_set_material(0, _edge())
				e.material_override = _edge()
				e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				e.visible = false
				holder.add_child(e)
			parts[k]["edges"] = [mi.get_node("Edge_" + k), body_mesh.get_node("Edge_" + k)]


func _pick_mats(mats: Array, surfaces: Array) -> Array:
	var out: Array = []
	for s: int in surfaces:
		out.append(mats[s] if s >= 0 and s < mats.size() else null)
	return out


func _paint_surfaces(mi: MeshInstance3D) -> Array:
	var out: Array = []
	for s in mi.mesh.get_surface_count():
		var m := mi.get_active_material(s)
		if m != null and DamageShader.kind_of(m) == "paint":
			out.append(s)
	return out


## The torn rim's material (with the dent block, so it moves with the panel).
func _edge() -> ShaderMaterial:
	if _edge_mat == null:
		var src := ShaderMaterial.new()
		src.shader = load(EDGE_SHADER) as Shader
		_edge_mat = DamageShader.damage_material(src, "part")
		if _edge_mat == null:
			_edge_mat = src
	return _edge_mat


## The dark inside of a panel (back faces), drawn over a loose piece and, at
## High and up, over the body once a panel is off.
func _inner() -> ShaderMaterial:
	if _inner_mat == null:
		var src := ShaderMaterial.new()
		src.shader = load(INNER_SHADER) as Shader
		_inner_mat = DamageShader.damage_material(src, "part")
		if _inner_mat == null:
			_inner_mat = src
	return _inner_mat


## False while this car's panels are still being cut on the worker thread. A race asks
## this behind its cover screen, so no car changes its body during the race.
func settled() -> bool:
	if _task >= 0:
		_collect_cut()
	return _task < 0


## Collects a finished cut from the worker thread and puts the panels on.
func _collect_cut() -> void:
	if _task < 0 or not WorkerThreadPool.is_task_completed(_task):
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	if _task_src != null and not _task_out.is_empty():
		_cuts[_task_key] = _task_out
	_task_out = {}
	_task_src = null
	attach()


func _set_mesh(mi: MeshInstance3D, mesh: ArrayMesh, mats: Array) -> void:
	mi.mesh = mesh
	for i in mesh.get_surface_count():
		mi.set_surface_override_material(i, mats[i] if i < mats.size() else null)


## Hover pod shrouds (pad nodes) and wheel covers (wheel nodes): one surface each.
func _cut_surfaces(root: Node3D) -> void:
	var hosts: Array = []
	if drive_type == "hover":
		for n: Node in _meshes(root):
			var nm := String(n.name).to_lower()
			if nm.begins_with("pad") or nm.begins_with("pod"):
				hosts.append(["pod_" + nm.trim_prefix("pad_").trim_prefix("pod_"), n])
	else:
		var wheels := CarLook.wheel_nodes(look)
		if wheels.is_empty():
			for n: Node in _meshes(root):
				if String(n.name).to_lower().begins_with("wheel"):
					wheels.append(n)
		for w: Node in wheels:
			if w is MeshInstance3D:
				hosts.append(["cover_" + String(w.name).to_lower().trim_prefix("wheel_"), w])
	for h: Array in hosts:
		var mi := h[1] as MeshInstance3D
		var surf := _part_surface(mi)
		if surf < 0:
			continue
		var res := MeshSplit.split_surface(mi.mesh, surf, _active_mats(mi))
		var mats: Dictionary = res["materials"]
		_set_mesh(mi, res["rest"], mats["rest"])
		var piece := MeshInstance3D.new()
		piece.name = "Loose_" + str(h[0])
		piece.cast_shadow = mi.cast_shadow
		mi.add_child(piece)
		_set_mesh(piece, res["part"], mats["part"])
		var c := _in_look(mi) * mi.mesh.get_aabb().get_center()
		pods[str(h[0])] = c
		parts[str(h[0])] = {"node": piece, "box": _in_look(mi) * (res["part"] as ArrayMesh).get_aabb(), "centre": c, "host": mi}


## The surface that comes off: the pod's painted shroud, or the wheel cover.
func _part_surface(mi: MeshInstance3D) -> int:
	var fallback := -1
	for s in mi.mesh.get_surface_count():
		var m := mi.get_active_material(s)
		var path := m.resource_path.get_file() if m != null else ""
		if drive_type == "hover" and m is ShaderMaterial and DamageShader.kind_of(m) == "paint":
			return s
		if drive_type != "hover" and path.begins_with("wheel_cover"):
			return s
		if fallback < 0:
			fallback = s
	return fallback if drive_type == "hover" else -1


func _glass(meshes: Array) -> void:
	for m: MeshInstance3D in meshes:
		for s in m.mesh.get_surface_count():
			var mat := m.get_active_material(s)
			if mat != null and DamageShader.kind_of(mat) in ["glass", "glass_std"]:
				glass_boxes.append(_box_in_look(m) if m != body_mesh else _glass_guess())
				break


## The body mesh holds the glass too: the windscreen and side glass sit in the
## upper middle of the body's bounds.
func _glass_guess() -> AABB:
	var b := body_box
	return AABB(b.position + Vector3(b.size.x * 0.12, b.size.y * 0.55, b.size.z * 0.28), Vector3(b.size.x * 0.76, b.size.y * 0.45, b.size.z * 0.42))


## Every surface's material swapped for the car's own damage copy (one copy per
## source material). Lamps too: when the look loader puts its own lamp copies
## back (light states), _relamp() swaps them again and copies their state.
func _patch_all(root: Node3D) -> void:
	var copies := {}
	var mats: Array = []
	patched = 0
	_lamp_copies = {}
	for m: MeshInstance3D in _meshes(root):
		for s in m.mesh.get_surface_count():
			var src := m.get_active_material(s)
			if src == null or (src is ShaderMaterial and (src as ShaderMaterial).shader != null and (src as ShaderMaterial).shader.code.find(DamageShader.MARK) >= 0):
				continue
			var key := src.get_instance_id()
			if not copies.has(key):
				var dm := DamageShader.damage_material(src, DamageShader.kind_of(src))
				copies[key] = dm
				if dm != null:
					mats.append(dm)
			var d: ShaderMaterial = copies[key]
			if d != null:
				m.set_surface_override_material(s, d)
				patched += 1
		_set_rows(m)
	_lamp_copies = copies
	for extra: ShaderMaterial in [_edge(), _inner()]:
		if not mats.has(extra):
			mats.append(extra)
	_mats = mats
	_paint_col = Color(-1, -1, -1)
	_light_state = look.get_meta("light_state", {}).duplicate() if look != null else null


## The look loader changed a light state: it put its own lamp materials back.
## Swap in damage copies again, with the source's current state copied over.
func _relamp() -> void:
	var root := look.get_node_or_null(CarLook.MODEL_NAME) as Node3D if look != null else null
	if root == null:
		return
	var fresh: Array = []
	for m: MeshInstance3D in _meshes(root):
		for s in m.mesh.get_surface_count():
			var src := m.get_surface_override_material(s)
			if src == null or _mats.has(src):
				continue
			var key := src.get_instance_id()
			var copy: ShaderMaterial = _lamp_copies.get(key, null)
			if copy == null and not _lamp_copies.has(key):
				copy = DamageShader.damage_material(src, DamageShader.kind_of(src))
				_lamp_copies[key] = copy
				if copy != null:
					fresh.append(copy)
			if copy == null:
				continue
			if src is BaseMaterial3D:
				DamageShader.sync_standard(copy, src as BaseMaterial3D)
			elif src is ShaderMaterial and (src as ShaderMaterial).shader != null:
				for u: Dictionary in (src as ShaderMaterial).shader.get_shader_uniform_list():
					var n := str(u["name"])
					copy.set_shader_parameter(n, (src as ShaderMaterial).get_shader_parameter(n))
			m.set_surface_override_material(s, copy)
			if not fresh.has(copy):
				fresh.append(copy)
	if not fresh.is_empty():
		for c: ShaderMaterial in fresh:
			if not _mats.has(c):
				_mats.append(c)
		_push(fresh)


## The node's model to car space rows, once (instance uniforms dmg_x0..2).
func _set_rows(m: GeometryInstance3D) -> void:
	var xf := _in_look(m)
	var b := xf.basis
	m.set_instance_shader_parameter("dmg_x0", Vector4(b.x.x, b.y.x, b.z.x, xf.origin.x))
	m.set_instance_shader_parameter("dmg_x1", Vector4(b.x.y, b.y.y, b.z.y, xf.origin.y))
	m.set_instance_shader_parameter("dmg_x2", Vector4(b.x.z, b.y.z, b.z.z, xf.origin.z))


# --- hits ----------------------------------------------------------------

func _on_contact(a: String, b: String, strength: float, point: Vector3) -> void:
	if a != car_id() or car == null:
		return
	hit_world(point, strength, _transfer_from(b))


## The colour another car or a wall leaves in a scrape (alpha: how much).
func _transfer_from(other: String) -> Color:
	if other == "wall" or other.is_empty():
		return WALL_TRANSFER
	if not is_inside_tree():
		return Color(0, 0, 0, 0)
	for n: Node in get_tree().get_nodes_in_group("unleashed_cars"):
		var cid: Variant = n.get("car_id")
		if (cid != null and str(cid) == other) or String(n.name) == other:
			var body := n.get_node_or_null("Body") as Node3D
			if body != null and body.has_meta("paint_material"):
				return Color(CarLook.paint_of(body), 0.9)
	return Color(0.2, 0.2, 0.2, 0.6)


## A hover car taken down loses the pod nearest its last hit, if none came off yet.
func _on_takedown(_attacker: String, victim: String, _cause: String) -> void:
	if victim != car_id() or drive_type != "hover" or pods.is_empty():
		return
	for k: String in pods:
		if k in model.gone:
			return
	var best := ""
	for k: String in pods:
		if best.is_empty() or (pods[k] as Vector3).distance_to(_last_hit) < (pods[best] as Vector3).distance_to(_last_hit):
			best = k
	model.gone.append(best)
	model.stage = 3
	if "damage_stage" in car:
		car.set("damage_stage", 3)
	var out := (look.global_transform.basis * ((pods[best] as Vector3) - body_box.get_center())).normalized()
	_lose(best, out, 18.0)


func _on_respawned(c: String) -> void:
	if c == car_id():
		repair()


## A hit at a world point. The push goes from the point toward the car's middle.
func hit_world(point: Vector3, strength: float, transfer: Color = Color(0, 0, 0, 0)) -> Dictionary:
	if look == null:
		return {}
	var inv := look.global_transform.affine_inverse()
	var lp := inv * point
	var centre := body_box.get_center()
	var dir := centre - lp
	dir.y *= 0.25
	return hit_local(lp, strength, dir, transfer)


## A hit in car space (nose -Z, ground y 0); dir is the push into the body.
func hit_local(point: Vector3, strength: float, dir: Vector3 = Vector3.ZERO, transfer: Color = Color(0, 0, 0, 0)) -> Dictionary:
	if look == null:
		return {}
	var p := _onto_body(point)
	var d := dir
	if d.length() < 0.01:
		d = body_box.get_center() - p
		d.y *= 0.25
	d = d.normalized()
	var panels := {}
	for k: String in parts:
		if not k.begins_with("pod_") and not k.begins_with("cover_"):
			panels[k] = parts[k]["box"]
	var pod_pts := {}
	for k: String in pods:
		pod_pts[k] = pods[k]
	var r := model.hit(p, d, strength, panels, pod_pts, glass_boxes, transfer)
	_last_hit = p
	r["point"] = p
	_apply_model()
	if car != null and "damage_stage" in car:
		car.set("damage_stage", model.stage)
	if bool(r.get("nose", false)) and strength >= DamageModel.DENT_FROM:
		_flicker = FLICKER_TIME
	if drive_type == "hover" and strength >= DamageModel.DENT_FROM:
		for k: String in pods:
			if (pods[k] as Vector3).distance_to(p) < 1.0:
				_flicker = maxf(_flicker, FLICKER_TIME * 0.7)
	var world_p := look.global_transform * p
	var world_n := (look.global_transform.basis * -d).normalized()
	if effects and is_inside_tree():
		var vel := Vector3.ZERO
		if car is RigidBody3D:
			vel = (car as RigidBody3D).linear_velocity
		var tangent := vel - world_n * vel.dot(world_n)
		if tangent.length() < 0.5:
			tangent = world_n.cross(Vector3.UP)
		CrashFx.burst(_fx_parent(), world_p, world_n, tangent, strength, {"tier": tier, "camera": is_camera_car(),
				"paint": CarLook.paint_of(look), "glass": bool(r.get("crack", false)), "dust": drive_type == "hover"})
	for part: String in r["parts"]:
		_lose(part, world_n, strength)
	damaged.emit(r)
	return r


## A point moved onto the body's bounds (contacts land on the physics box,
## which is not the drawn surface), kept off the roof and the underside.
func _onto_body(p: Vector3) -> Vector3:
	var b := body_box
	if b.size == Vector3.ZERO:
		return p
	var lo := b.position
	var hi := b.end
	var q := Vector3(clampf(p.x, lo.x, hi.x), clampf(p.y, lo.y + b.size.y * 0.22, lo.y + b.size.y * 0.8), clampf(p.z, lo.z, hi.z))
	if b.has_point(p):
		# inside: out to the nearest side face (not top or bottom)
		var dx := minf(q.x - lo.x, hi.x - q.x)
		var dz := minf(q.z - lo.z, hi.z - q.z)
		if dx < dz:
			q.x = lo.x if q.x - lo.x < hi.x - q.x else hi.x
		else:
			q.z = lo.z if q.z - lo.z < hi.z - q.z else hi.z
	return q


func _fx_parent() -> Node:
	if car != null and car.get_parent() != null:
		return car.get_parent()
	return get_tree().current_scene if get_tree().current_scene != null else get_tree().root


## A panel or pod shroud comes off: it becomes a body of its own from the pool.
func _lose(part: String, out_dir: Vector3, strength: float) -> void:
	if not parts.has(part):
		return
	var rec: Dictionary = parts[part]
	if not is_instance_valid(rec["node"]):
		return
	var mi := rec["node"] as MeshInstance3D
	if not LoosePool.reserve(is_camera_car()):
		mi.visible = false
		return
	var xf := mi.global_transform
	var piece := RigidBody3D.new()
	piece.name = "Loose_" + part
	piece.collision_layer = PIECE_LAYER
	piece.collision_mask = WORLD_MASK
	var aabb := mi.mesh.get_aabb()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(maxf(aabb.size.x, 0.08), maxf(aabb.size.y, 0.06), maxf(aabb.size.z, 0.08))
	shape.shape = box
	shape.position = aabb.get_center()
	piece.add_child(shape)
	piece.mass = clampf(aabb.get_volume() * 40.0, 3.0, 25.0)
	piece.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	piece.center_of_mass = aabb.get_center()
	var pm := PhysicsMaterial.new()
	pm.friction = 0.7
	pm.bounce = 0.25
	piece.physics_material_override = pm
	_fx_parent().add_child(piece)
	piece.global_transform = xf
	# The piece frees itself (and this node) after PIECE_LIFE; repair() builds the part again from this.
	var mats: Array = []
	for si in mi.mesh.get_surface_count():
		mats.append(mi.get_surface_override_material(si))
	rec["spare"] = {"mesh": mi.mesh, "mats": mats, "cast": mi.cast_shadow, "layers": mi.layers}
	mi.get_parent().remove_child(mi)
	piece.add_child(mi)
	mi.transform = Transform3D.IDENTITY
	# the piece keeps its car space rows (instance uniforms), so its dents fly with it
	mi.material_overlay = _inner()
	for e: Variant in rec.get("edges", []):
		if is_instance_valid(e):
			(e as Node3D).visible = true
	var host := rec["host"] as GeometryInstance3D
	if host != null and host == body_mesh and is_camera_car() and tier in INNER_TIERS:
		host.material_overlay = _inner()
	# throw: the car's speed, out from the hit, up and spinning (no randomness: known hit, known throw)
	var v := Vector3.ZERO
	if car is RigidBody3D:
		v = (car as RigidBody3D).linear_velocity * 0.8
	var k := clampf(strength / 20.0, 0.4, 1.6)
	var seed_v := float(hash(part) % 1000) / 1000.0
	piece.linear_velocity = v + out_dir * (2.5 + 3.0 * k) + Vector3.UP * (2.0 + 2.5 * k)
	piece.angular_velocity = Vector3(seed_v - 0.5, 0.7 - seed_v, seed_v * 0.6) * (8.0 * k)
	LoosePool.add(piece, is_camera_car())
	rec["piece"] = piece
	var tw := piece.create_tween()
	tw.tween_interval(PIECE_LIFE)
	tw.tween_property(piece, "scale", Vector3.ONE * 0.01, 0.6)
	tw.tween_callback(piece.queue_free)
	if effects:
		CrashFx.burst(_fx_parent(), xf * aabb.get_center(), out_dir, Vector3.UP, strength * 0.6,
				{"tier": tier, "camera": is_camera_car(), "paint": CarLook.paint_of(look)})
	part_lost.emit(part, piece)


## The replay of the second before a wreck (crash/crash_director.gd): the car
## shows as it was before the hit (no dents, no crack, lost parts back on, no
## rims or dark insides, flying pieces hidden) until replay_show() at the
## impact frame. Nothing about the damage itself changes.
func replay_hide() -> void:
	if _replay_hidden:
		return
	_replay_hidden = true
	for m: ShaderMaterial in _mats:
		m.set_shader_parameter("dmg_dent_count", 0)
		m.set_shader_parameter("dmg_crack_amount", 0.0)
	for k: String in parts:
		var rec: Dictionary = parts[k]
		# The model may have been rebuilt or freed since the part came off (a restart, a detail swap): skip it then.
		if not is_instance_valid(rec["node"]) or not is_instance_valid(rec["host"]):
			continue
		var mi := rec["node"] as MeshInstance3D
		var host := rec["host"] as Node3D
		for e: Variant in rec.get("edges", []):
			if is_instance_valid(e) and (e as Node3D).visible:
				(e as Node3D).visible = false
				_replay_shown.append(e)
		if mi == null or not is_instance_valid(mi) or host == null or not is_instance_valid(host):
			continue
		if mi.get_parent() == host and mi.visible:
			continue
		var piece: Variant = rec.get("piece", null)
		if piece != null and is_instance_valid(piece) and (piece as Node3D).visible:
			(piece as Node3D).visible = false
			_replay_shown.append(piece)
		# the part as it sat on the car
		var clone := MeshInstance3D.new()
		clone.name = "Replay_" + k
		clone.mesh = mi.mesh
		host.add_child(clone)
		for si in mi.mesh.get_surface_count():
			clone.set_surface_override_material(si, mi.get_surface_override_material(si))
		_set_rows(clone)
		_replay_clones.append(clone)
	if body_mesh != null and is_instance_valid(body_mesh) and body_mesh.material_overlay != null:
		_replay_overlay = body_mesh.material_overlay
		body_mesh.material_overlay = null


func replay_show() -> void:
	if not _replay_hidden:
		return
	_replay_hidden = false
	for c: Variant in _replay_clones:
		if is_instance_valid(c):
			(c as Node).queue_free()
	_replay_clones = []
	for n: Variant in _replay_shown:
		if is_instance_valid(n):
			(n as Node3D).visible = true
	_replay_shown = []
	if _replay_overlay != null and body_mesh != null and is_instance_valid(body_mesh):
		body_mesh.material_overlay = _replay_overlay
	_replay_overlay = null
	_apply_model()


## Puts the car back as new (respawn): dents, cracks and parts.
func repair() -> void:
	model.reset()
	if car != null and "damage_stage" in car:
		car.set("damage_stage", 0)
	_flicker = 0.0
	if look != null:
		CarLook.set_lights(look, {"lights_on": true})
	# put lost parts back: a fresh copy of each lost panel's mesh on its host
	for k: String in parts:
		var rec: Dictionary = parts[k]
		if not is_instance_valid(rec["host"]):
			continue   # the look was rebuilt; attach() makes whole parts for the new one
		var host := rec["host"] as Node3D
		for e: Variant in rec.get("edges", []):
			if is_instance_valid(e) and (e as Node).get_parent() == host:
				(e as Node3D).visible = false
		# The lost part may be gone already: its flying piece frees itself after PIECE_LIFE.
		var mi: MeshInstance3D = rec["node"] if is_instance_valid(rec["node"]) else null
		if mi != null and mi.get_parent() == host:
			mi.visible = true
			continue
		var spare: Dictionary = rec.get("spare", {})
		if spare.is_empty():
			continue
		var fresh := MeshInstance3D.new()
		fresh.name = "Loose_" + k
		fresh.mesh = spare["mesh"]
		fresh.cast_shadow = (host as GeometryInstance3D).cast_shadow if host is GeometryInstance3D else int(spare["cast"])
		fresh.layers = int(spare["layers"])
		host.add_child(fresh)
		for s in (spare["mats"] as Array).size():
			fresh.set_surface_override_material(s, spare["mats"][s])
		rec["node"] = fresh
	var root := look.get_node_or_null(CarLook.MODEL_NAME) as Node3D if look != null else null
	if root != null:
		for m: MeshInstance3D in _meshes(root):
			_set_rows(m)
	if body_mesh != null and is_instance_valid(body_mesh) and body_mesh.material_overlay != null:
		body_mesh.material_overlay = null
	if _top_speed0 > 0.0 and car != null:
		car.set("top_speed", _top_speed0)
	_apply_model()
	repaired.emit()


# --- every frame -------------------------------------------------------

func _process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	if look != null and is_instance_valid(look):
		var root := look.get_node_or_null(CarLook.MODEL_NAME)
		if root != null and root.get_instance_id() != _model_id:
			attach()   # the look rebuilt its model (level of detail swap)
	if _task >= 0:
		_collect_cut()
	if look != null and is_instance_valid(look):
		var ls: Variant = look.get_meta("light_state", {})
		if ls != _light_state:
			_light_state = (ls as Dictionary).duplicate()
			_relamp()
	_paint_sync -= delta
	if _paint_sync <= 0.0:
		_paint_sync = 0.5
		_sync_paint()
	if _flicker > 0.0:
		_flicker -= delta
		var on := _flicker <= 0.0 or fmod(_flicker * 4.3, 1.0) > (0.35 if _flicker > 1.0 else 0.18)
		if on != _flick_state and look != null:
			_flick_state = on
			CarLook.set_lights(look, {"lights_on": on})
	var dt := float(Time.get_ticks_usec() - t0)
	cpu_usec_avg = lerpf(cpu_usec_avg, dt, 0.05) if cpu_usec_avg > 0.0 else dt


func _physics_process(delta: float) -> void:
	if not (car is RigidBody3D) or model.stage < 2:
		return
	var rb := car as RigidBody3D
	var spd := float(car.get("speed")) if "speed" in car else rb.linear_velocity.length()
	var on_ground := int(car.get("wheels_on_ground")) if "wheels_on_ground" in car else 4
	if on_ground > 0 and spd > 5.0:
		rb.angular_velocity += rb.global_transform.basis.y * (-model.pull() * pull_scale * spd * delta * 0.5)
	if realistic:
		if _top_speed0 < 0.0 and "top_speed" in car:
			_top_speed0 = float(car.get("top_speed"))
		if _top_speed0 > 0.0:
			car.set("top_speed", _top_speed0 * model.top_speed_factor(true))


func _sync_paint() -> void:
	if look == null or not look.has_meta("paint_material"):
		return
	var col := CarLook.paint_of(look)
	if col == _paint_col:
		return
	_paint_col = col
	# the inside of a panel is painted too, in a duller coat of the same colour
	if _inner_mat != null:
		_inner_mat.set_shader_parameter("primer", Color(col.r * 0.5, col.g * 0.5, col.b * 0.5))
	for m: ShaderMaterial in _mats:
		if m.shader != null and m.shader.code.find("paint_colour") >= 0:
			m.set_shader_parameter("paint_colour", col)


## Sends the dents and the crack (car space) to every damage material: only
## when the damage changes, never per frame.
func _apply_model() -> void:
	if _replay_hidden:
		return   # replay_show() sends it at the impact frame
	# every damage material on the model now, plus the car's list (pieces in flight)
	var all: Array = _mats.duplicate()
	var root := look.get_node_or_null(CarLook.MODEL_NAME) as Node3D if look != null and is_instance_valid(look) else null
	if root != null:
		for m: MeshInstance3D in _meshes(root):
			for si in m.mesh.get_surface_count():
				var mat := m.get_surface_override_material(si)
				if mat is ShaderMaterial and not all.has(mat) and (mat as ShaderMaterial).shader != null \
						and (mat as ShaderMaterial).shader.code.find(DamageShader.MARK) >= 0:
					all.append(mat)
	_push(all)


func _push(mats: Array) -> void:
	var a := PackedVector4Array()
	var b := PackedVector4Array()
	var c := PackedVector4Array()
	a.resize(DamageShader.MAX_DENTS)
	b.resize(DamageShader.MAX_DENTS)
	c.resize(DamageShader.MAX_DENTS)
	var n := mini(model.dents.size(), DamageShader.MAX_DENTS)
	for j in n:
		var d: Dictionary = model.dents[j]
		var p: Vector3 = d["point"]
		var dir: Vector3 = (d["dir"] as Vector3).normalized()
		var t: Color = d.get("transfer", Color(0, 0, 0, 0))
		a[j] = Vector4(p.x, p.y, p.z, float(d["radius"]))
		b[j] = Vector4(dir.x, dir.y, dir.z, float(d["depth"]))
		c[j] = Vector4(t.r, t.g, t.b, t.a)
	var crack := Vector4(0, -1000, 0, 0)
	var amount := 0.0
	if not model.crack.is_empty():
		var cp: Vector3 = model.crack["point"]
		crack = Vector4(cp.x, cp.y, cp.z, float(model.crack["radius"]))
		amount = float(model.crack["amount"])
	for m: ShaderMaterial in mats:
		m.set_shader_parameter("dmg_dent_a", a)
		m.set_shader_parameter("dmg_dent_b", b)
		m.set_shader_parameter("dmg_dent_c", c)
		m.set_shader_parameter("dmg_dent_count", n)
		m.set_shader_parameter("dmg_crack", crack)
		m.set_shader_parameter("dmg_crack_amount", amount)


## The world positions and depths of the dents now (tests).
func dents_world() -> Array:
	var out: Array = []
	if look == null:
		return out
	for d: Dictionary in model.dents:
		out.append({"point": look.global_transform * (d["point"] as Vector3), "depth": d["depth"], "radius": d["radius"]})
	return out


func damage_materials() -> Array:
	return _mats.duplicate()
