extends Node3D
## The gadgets of a race (DESIGN.md section 5, slice S6): Supply Gates, what
## each car holds, the seven gadgets and the things they leave on the road.
##
## One per race, a child of the race's world. It finds cars through the Charge
## "other car" group (every car.gd car, computer driver and dummy is in it), reads
## each car's `gadget_pressed` (the Gadget action, latched by the car until
## used) and acts through gadget_car.gd only. Gadgets are distance tests and
## swept lines, never rigid bodies. Everything random draws from `rng`.
##
##   const GadgetWorld := preload("res://games/unleashed/gadgets/gadget_world.gd")
##   var gw := GadgetWorld.attach(race_world, track)          # gates at track.gate_s
##   gw.standings = func() -> Array: return ordered_ids       # leader first
##   gw.humans = ["p1"]; gw.rng.seed = race_seed
##   gw.holds("p1")                  -> "" or the gadget id
##   gw.use("p1")                    -> "ok" or why not ("empty", "no_target", "full", "off", ...)
##
## For computer drivers (ai/), once a physics step:
##   if gw.advice(car_id, difficulty, {"humans": human_ids}): gw.use(car_id)
##   gw.holds(car_id), gw.decoys()   (decoys draw rivals: aim at them like cars)
## The bus gets gadget_picked, gadget_used and gadget_hit (core/events.gd).
## Time attack and the Pure board run with `enabled = false`.

const Defs := preload("res://games/unleashed/gadgets/gadget_defs.gd")
const SupplyGate := preload("res://games/unleashed/gadgets/supply_gate.gd")
const GadgetCar := preload("res://games/unleashed/gadgets/gadget_car.gd")
const Fx := preload("res://games/unleashed/gadgets/gadget_fx.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const CarApi := preload("res://games/unleashed/skills/car_api.gd")
const Traffic := preload("res://games/unleashed/charge/traffic.gd")
const KIND_DIR := "res://games/unleashed/gadgets/kinds/"
const KIND_FILES := {"cold_patch": "cold_patch.gd", "magnet_mine": "magnet_mine.gd", "static_net": "static_net.gd",
		"pulse_ram": "pulse_ram.gd", "tow_line": "tow_line.gd", "decoy": "decoy.gd", "spare_cell": "spare_cell.gd"}

signal held_changed(car_id: String, kind: String)

var defs: RefCounted
var track: Object = null
var rng := RandomNumberGenerator.new()
## () -> Array of car ids, leader first. Without it the world orders cars by distance run.
var standings := Callable()
## (car_id, kind) -> bool: true when the race says this car ignores that gadget now (a respawn ghost).
var immune_hook := Callable()
## Ids of human cars (computer drivers on Rookie never aim a gadget at them).
var humans: Array = []
## False for Time attack and the Pure board: nothing is handed out or used.
var enabled := true
var held := {}
var kinds := {}
var gates: Array = []
var items: Array = []
var clock := 0.0
## What the last use() answered, and counts for tests and the results.
var last_result := ""
var used_count := {}
var hit_count := {}
var picked_count := {}

var _cars: Array = []
var _cars_frame := -1
var _decoys: Array = []
var _mods := {}
var _prog := {}
var _last_s := {}
var _ai := {}
var _marked := {}
var _bus: Object = null


## Makes the world as a child of `parent`, with a gate at each of the track's gate distances
## (or two by default spacing when the track names none).
static func attach(parent: Node, p_track: Object = null, gate_s: Array = []) -> Node:
	var w: Node = (load("res://games/unleashed/gadgets/gadget_world.gd") as Script).new()
	w.name = "Gadgets"
	w.track = p_track
	parent.add_child(w)
	var list := gate_s
	if list.is_empty() and p_track != null:
		list = p_track.get("gate_s") if p_track.get("gate_s") != null else []
		if list.is_empty():
			var len := float(p_track.get("length"))
			for f in (w.defs.gates().get("fallback_fractions", [0.3, 0.72]) as Array):
				list.append(len * float(f))
	if gate_s.is_empty() and p_track != null:
		list = pick_gates(list, int(w.defs.gates().get("per_lap", 2)), float(p_track.get("length")))
	w.place_gates(list)
	return w


## Two gates to the lap (DESIGN.md section 5): when a track names more sites, the `count`
## that are spread most evenly round the lap (the largest smallest gap).
static func pick_gates(sites: Array, count: int, length: float) -> Array:
	if sites.size() <= count or count < 1:
		return sites
	var sorted := sites.duplicate()
	sorted.sort()
	var best: Array = []
	var best_gap := -1.0
	# Count of 2 is the design's; larger counts pick evenly by index.
	if count == 2:
		for i in sorted.size():
			for j in range(i + 1, sorted.size()):
				var a := float(sorted[i])
				var b := float(sorted[j])
				var gap := minf(b - a, length - (b - a))
				if gap > best_gap:
					best_gap = gap
					best = [a, b]
		return best
	for k in count:
		best.append(sorted[int(float(k) * sorted.size() / count)])
	return best


func _init() -> void:
	defs = Defs.shared()
	for id: String in Defs.ORDER:
		var script: Script = load(KIND_DIR + KIND_FILES[id])
		var k: RefCounted = script.new()
		k.setup(self, id, defs.raw(id))
		kinds[id] = k
	rng.seed = 0x6ad9e7


func _ready() -> void:
	add_to_group("unleashed_gadgets")
	_connect_bus()


func _exit_tree() -> void:
	_disconnect_bus()
	for iid: int in _mods.keys():
		_release_mods(_mods[iid])
	_mods.clear()


# --- Gates -------------------------------------------------------------------------

func place_gates(distances: Array) -> void:
	for g: Node in gates:
		g.queue_free()
	gates.clear()
	if track == null:
		return
	var i := 0
	for s: Variant in distances:
		var d := float(s)
		var pos: Vector3 = track.call("point_at", d)
		var fwd: Vector3 = track.call("tangent_at", d)
		var width := float(track.call("width_at", d))
		add_gate(Transform3D(Basis.looking_at(fwd, Vector3.UP), pos), width)
		i += 1


## A gate at a pose (-z the way the race runs) across a road this wide.
func add_gate(pose: Transform3D, width: float) -> Node3D:
	var g: Node3D = SupplyGate.new()
	add_child(g)
	g.setup(pose, width, defs.gates(), gates.size())
	gates.append(g)
	return g


# --- Cars --------------------------------------------------------------------------

## Every car in this world (not decoys), refreshed once a physics frame.
func cars() -> Array:
	var frame := Engine.get_physics_frames()
	if frame == _cars_frame:
		return _cars
	_cars_frame = frame
	_cars = []
	if not is_inside_tree():
		return _cars
	var mine := get_world_3d()
	for n: Node in get_tree().get_nodes_in_group(Traffic.OTHER_CARS):
		if n is Node3D and (n as Node3D).is_inside_tree() and (n as Node3D).get_world_3d() == mine:
			_cars.append(n)
	return _cars


func car_node(car_id: String) -> Node3D:
	for c: Node3D in cars():
		var cid := CarApi.car_id(c)
		if cid == car_id or (car_id == "player" and cid == "p1") or (car_id == "p1" and cid == "player"):
			return c
	return null


## Decoys in the world (they draw mines, nets, Ion Lances and rivals).
func decoys() -> Array:
	_decoys = _decoys.filter(func(d: Variant) -> bool: return is_instance_valid(d) and (d as Node3D).is_inside_tree())
	return _decoys


func register_decoy(d: Node3D) -> void:
	_decoys.append(d)


## Cars and decoys, for gadgets that hit what they meet.
func targets() -> Array:
	return cars() + decoys()


# --- Standings and odds -----------------------------------------------------------------

## [place, grid] of a car (1 = leading).
func place_of(car_id: String) -> Vector2i:
	var order: Array = standings.call() if standings.is_valid() else _order_by_distance()
	var n := order.size()
	var idx := order.find(car_id)
	if idx < 0 and car_id == "player":
		idx = order.find("p1")
	if idx < 0 and car_id == "p1":
		idx = order.find("player")
	if idx < 0:
		return Vector2i(maxi((n + 1) / 2, 1), maxi(n, 1))
	return Vector2i(idx + 1, n)


func _order_by_distance() -> Array:
	var ids: Array = []
	for c: Node3D in cars():
		ids.append(CarApi.car_id(c))
	ids.sort_custom(func(a: String, b: String) -> bool: return float(_prog.get(a, 0.0)) > float(_prog.get(b, 0.0)))
	return ids


func _track_progress() -> void:
	if track == null or not track.has_method("nearest_s"):
		return
	var length := float(track.get("length"))
	for c: Node3D in cars():
		var cid := CarApi.car_id(c)
		var s := float(track.call("nearest_s", c.global_position, float(_last_s.get(cid, -1.0))))
		if _last_s.has(cid):
			var d := s - float(_last_s[cid])
			if d < -length * 0.5:
				d += length
			elif d > length * 0.5:
				d -= length
			_prog[cid] = float(_prog.get(cid, 0.0)) + d
		else:
			_prog[cid] = s
		_last_s[cid] = s


## The gadget a car at this place would be handed (one roll from the race's own generator).
func roll(car_id: String) -> String:
	var p := place_of(car_id)
	return defs.roll(p.x, p.y, rng)


# --- Holding and using ------------------------------------------------------------------

func holds(car_id: String) -> String:
	return str(held.get(_key(car_id), ""))


func _key(car_id: String) -> String:
	return "p1" if car_id == "player" else car_id


## Hands a car a gadget (the roll when none is named). False when it already holds one.
func give(car_id: String, kind: String = "") -> bool:
	var k := _key(car_id)
	if held.has(k) or not defs.has(kind if not kind.is_empty() else "cold_patch"):
		return false
	if kind.is_empty():
		kind = roll(car_id)
	held[k] = kind
	_ai.erase(car_id)
	picked_count[kind] = int(picked_count.get(kind, 0)) + 1
	Events.bus().gadget_picked.emit(car_id, kind)
	held_changed.emit(car_id, kind)
	return true


func drop(car_id: String) -> void:
	_ai.erase(car_id)
	if held.erase(_key(car_id)):
		held_changed.emit(car_id, "")


## Uses the held gadget. "ok", or why not: "off", "empty", "no_car", "no_target", "full", "unleashed", ...
func use(car_id: String) -> String:
	last_result = _use(car_id)
	return last_result


func _use(car_id: String) -> String:
	if not enabled:
		return "off"
	var kind := holds(car_id)
	if kind.is_empty():
		return "empty"
	var car := car_node(car_id)
	if car == null:
		return "no_car"
	var k: RefCounted = kinds[kind]
	var why: String = k.can_use(car)
	if not why.is_empty():
		return why
	if not k.use(car):
		return "failed"
	held.erase(_key(car_id))
	_ai.erase(car_id)
	used_count[kind] = int(used_count.get(kind, 0)) + 1
	Events.bus().gadget_used.emit(car_id, kind)
	held_changed.emit(car_id, "")
	return "ok"


## Why the held gadget cannot be used right now ("" when it can or nothing is held), for the slot.
func blocked_reason(car_id: String) -> String:
	var kind := holds(car_id)
	var car := car_node(car_id)
	if kind.is_empty() or car == null:
		return ""
	return str(kinds[kind].can_use(car))


## For computer drivers: call once per physics step; true means call use(car_id) now.
## Rookie uses a gadget on 50% of chances, 1 s late, and never aims one at a human;
## Pro 80%, 0.4 s; Legend every good chance, 0.2 s (DESIGN.md section 5).
func advice(car_id: String, difficulty: String, ctx: Dictionary = {}) -> bool:
	var kind := holds(car_id)
	var car := car_node(car_id)
	var st: Dictionary = _ai.get(car_id, {})
	if kind.is_empty() or car == null or not enabled or not str(kinds[kind].can_use(car)).is_empty():
		_ai.erase(car_id)
		return false
	var c: Dictionary = kinds[kind].chance(car, _ctx_with_humans(ctx))
	var d: Dictionary = defs.ai(difficulty)
	var ok := bool(c.get("ok", false))
	if ok and bool(c.get("at_human", false)) and not bool(d.get("at_human", true)):
		ok = false
	if not ok:
		_ai.erase(car_id)
		return false
	if st.is_empty():
		st = {"age": 0.0, "roll": rng.randf() < float(d.get("chance", 1.0))}
	else:
		st["age"] = float(st["age"]) + get_physics_process_delta_time()
	_ai[car_id] = st
	return bool(st["roll"]) and float(st["age"]) >= float(d.get("delay", 0.0)) - 0.0001


func _ctx_with_humans(ctx: Dictionary) -> Dictionary:
	if ctx.has("humans"):
		return ctx
	var out := ctx.duplicate()
	out["humans"] = humans
	return out


# --- Immunity and hits ----------------------------------------------------------------

## True when this car ignores a gadget of this kind now: Unleash beats every
## gadget; a skill may (Phase Step, Updraft, Bulwark, DESIGN.md section 4B); the
## race may (a respawn ghost, through immune_hook).
func immune(node: Object, kind: String) -> bool:
	if node == null:
		return true
	if CarApi.unleashed(node):
		return true
	if node is Node:
		var runner := (node as Node).get_node_or_null("Skills")
		if runner != null and runner.has_method("immune_to") and bool(runner.call("immune_to", kind)):
			return true
	return immune_hook.is_valid() and bool(immune_hook.call(CarApi.car_id(node), kind))


## A gadget landed: tells the bus and keeps who caused it (the player gets the credit for
## a takedown a gadget caused, DESIGN.md section 4).
func hit(kind: String, from_id: String, victim: Node3D, announce: bool = true) -> void:
	victim.set_meta("gadget_credit", {"from": from_id, "kind": kind, "at": clock})
	if announce:
		hit_count[kind] = int(hit_count.get(kind, 0)) + 1
		Events.bus().gadget_hit.emit(kind, from_id, CarApi.car_id(victim))


## Who last hit this car with a gadget within `window` seconds ("" none).
func credit_for(victim: Node, window: float = 2.0) -> String:
	if victim != null and victim.has_meta("gadget_credit"):
		var c: Dictionary = victim.get_meta("gadget_credit")
		if clock - float(c["at"]) <= window:
			return str(c["from"])
	return ""


# --- Effects on cars (grip and top speed, given back exactly) -------------------------------

## For `seconds`, the car's grip is this share of normal (the smallest share held wins).
func add_grip(node: Node3D, source: String, share: float, seconds: float) -> void:
	_mod(node)["grip"][source] = [share, clock + seconds]


## For `seconds`, the car's top speed is this share of normal.
func add_speed(node: Node3D, source: String, share: float, seconds: float) -> void:
	_mod(node)["speed"][source] = [share, clock + seconds]


func clear_mods(node: Node3D, source: String = "") -> void:
	var m: Dictionary = _mods.get(node.get_instance_id(), {})
	for key in ["grip", "speed"]:
		if m.has(key):
			if source.is_empty():
				(m[key] as Dictionary).clear()
			else:
				(m[key] as Dictionary).erase(source)


func _mod(node: Node3D) -> Dictionary:
	var iid := node.get_instance_id()
	if not _mods.has(iid):
		_mods[iid] = {"node": node, "grip": {}, "speed": {}}
	return _mods[iid]


func has_mod(node: Node3D, source: String) -> bool:
	var m: Dictionary = _mods.get(node.get_instance_id(), {})
	for key in ["grip", "speed"]:
		if m.has(key) and (m[key] as Dictionary).has(source):
			return true
	return false


func _mods_step() -> void:
	for iid: int in _mods.keys():
		var m: Dictionary = _mods[iid]
		var node: Object = m["node"]
		if not is_instance_valid(node):
			_mods.erase(iid)
			continue
		var grip := 1.0
		var speed := 1.0
		for src: String in (m["grip"] as Dictionary).keys():
			var e: Array = m["grip"][src]
			if clock >= float(e[1]) or immune(node, "mods"):
				(m["grip"] as Dictionary).erase(src)
			else:
				grip = minf(grip, float(e[0]))
		for src: String in (m["speed"] as Dictionary).keys():
			var e: Array = m["speed"][src]
			if clock >= float(e[1]) or immune(node, "mods"):
				(m["speed"] as Dictionary).erase(src)
			else:
				speed = minf(speed, float(e[0]))
		GadgetCar.set_grip(node, grip)
		GadgetCar.set_top(node, speed)
		if (m["grip"] as Dictionary).is_empty() and (m["speed"] as Dictionary).is_empty():
			_mods.erase(iid)


func _release_mods(m: Dictionary) -> void:
	var node: Object = m["node"]
	if is_instance_valid(node):
		GadgetCar.set_grip(node, 1.0)
		GadgetCar.set_top(node, 1.0)


# --- The world's ground -------------------------------------------------------------------

## The road height under a point (a ray down against the world), else `fallback`.
func ground_y(pos: Vector3, fallback: float) -> float:
	if not is_inside_tree():
		return fallback
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 1.5, pos + Vector3.DOWN * 4.0, 1)
	var hit_info := space.intersect_ray(q)
	return float(hit_info["position"].y) if not hit_info.is_empty() else fallback


## Adds a visual to the world (freed with its item).
func spawn(n: Node3D) -> Node3D:
	add_child(n)
	return n


## Adds an item the world will step.
func add_item(item: RefCounted) -> void:
	item.world = self
	items.append(item)


# --- Every step ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	clock += delta
	_track_progress()
	_presses()
	for g: Node in gates:
		g.step(delta)
	if enabled:
		_pickups()
	var live: Array = []
	for it: RefCounted in items:
		if not bool(it.dead):
			it.step(delta)
		if bool(it.dead):
			if it.node != null and is_instance_valid(it.node):
				it.node.queue_free()
		else:
			live.append(it)
	items = live
	_mods_step()


## The Gadget action: the car latches a press in gadget_pressed; the slot takes it.
func _presses() -> void:
	for c: Node3D in cars():
		if "gadget_pressed" in c and bool(c.get("gadget_pressed")):
			c.set("gadget_pressed", false)
			use(CarApi.car_id(c))


func _pickups() -> void:
	var radius := float(defs.gates().get("pickup_radius", 2.4))
	for c: Node3D in cars():
		var cid := CarApi.car_id(c)
		if held.has(_key(cid)):
			continue
		var reach := radius + CarApi.half_width(c) * 0.5
		for g: Node3D in gates:
			var i: int = g.ready_near(c.global_position, reach)
			if i >= 0:
				g.take(i)
				give(cid)
				break


# --- Bus ------------------------------------------------------------------------------------

func _connect_bus() -> void:
	_bus = Events.bus()
	if not _bus.skill_mark.is_connected(_on_mark):
		_bus.skill_mark.connect(_on_mark)


func _disconnect_bus() -> void:
	if _bus != null and is_instance_valid(_bus) and _bus.skill_mark.is_connected(_on_mark):
		_bus.skill_mark.disconnect(_on_mark)
	_bus = null


func _on_mark(_attacker: String, victim: String, on: bool) -> void:
	if on:
		_marked[victim] = true
	else:
		_marked.erase(victim)


## True while an Ion Lance mark is on this car (a Decoy takes the lance).
func marked(car_id: String) -> bool:
	return _marked.has(car_id)


# --- Save and restore ---------------------------------------------------------------------------

func snapshot() -> Dictionary:
	var its: Array = []
	for it: RefCounted in items:
		its.append(it.snapshot())
	var gs: Array = []
	for g: Node in gates:
		gs.append(g.snapshot())
	return {"clock": clock, "held": held.duplicate(), "items": its, "gates": gs, "rng_seed": str(rng.seed), "rng_state": str(rng.state)}


func restore(data: Dictionary) -> void:
	for it: RefCounted in items:
		if it.node != null and is_instance_valid(it.node):
			it.node.queue_free()
	items.clear()
	clock = float(data.get("clock", 0.0))
	held = (data.get("held", {}) as Dictionary).duplicate()
	# Kept as text: a 64 bit state does not survive a trip through JSON numbers.
	rng.seed = str(data.get("rng_seed", str(rng.seed))).to_int()
	rng.state = str(data.get("rng_state", str(rng.state))).to_int()
	var gs: Array = data.get("gates", [])
	for i in mini(gs.size(), gates.size()):
		gates[i].restore(gs[i])
	for d: Dictionary in data.get("items", []):
		var k: RefCounted = kinds.get(str(d.get("kind", "")))
		if k != null:
			var it: RefCounted = k.restore(d)
			if it != null:
				add_item(it)
