extends "res://games/unleashed/gadgets/kinds/base.gd"
## Cold Patch: a 6 m frost puddle dropped behind the car. A car crossing it has
## 60% less grip for 1.2 s (a hover car 40% less). Counter: cross without
## steering, since grip only matters when a car is turning. Lasts 25 s (est.),
## never hurts the car that laid it for its first 1.5 s (est.). Updraft clears
## it, a ghosted Phase Step passes through it, Unleash is immune.

const T := preload("res://games/unleashed/style/tokens.gd")


class Patch extends "res://games/unleashed/gadgets/kinds/base.gd".Item:
	const Fx := preload("res://games/unleashed/gadgets/gadget_fx.gd")
	const T := preload("res://games/unleashed/style/tokens.gd")
	const CarApi := preload("res://games/unleashed/skills/car_api.gd")
	const GadgetCar := preload("res://games/unleashed/gadgets/gadget_car.gd")
	var k: RefCounted
	var pos := Vector3.ZERO
	var yaw := 0.0
	var radius := 3.0
	var life := 25.0
	var hit_at := {}
	var mat: ShaderMaterial

	func build() -> void:
		mat = Fx.frost(fmod(absf(pos.x * 0.37 + pos.z * 0.61), 6.28))
		node = Node3D.new()
		node.add_child(Fx.mesh_node(Fx.plane(radius * 2.0 * 1.14), mat))
		world.spawn(node)
		node.global_position = pos
		node.rotation.y = yaw
		mat.set_shader_parameter("fade", 0.0)

	func step(delta: float) -> void:
		age += delta
		var left := life - age
		var calm: bool = Fx.calm()
		var grow := 1.0 if calm else clampf(age / 0.25, 0.0, 1.0)
		var vis := minf(age / (0.2 if calm else 0.25), 1.0) * clampf(left / (0.6 if calm else 1.0), 0.0, 1.0)
		mat.set_shader_parameter("fade", vis)
		if not calm:
			node.scale = Vector3.ONE * lerpf(0.6, 1.0, 1.0 - pow(1.0 - grow, 3.0))
		if left <= 0.0:
			end()
			return
		var effect: float = k.num("effect_time")
		for c: Node3D in world.cars():
			var cid := CarApi.car_id(c)
			if cid == owner_id and age < k.num("owner_grace"):
				continue
			var off := c.global_position - pos
			var dy := absf(off.y)
			off.y = 0.0
			if off.length() > radius + CarApi.half_width(c) * 0.5 or dy > 2.2:
				continue
			if world.immune(c, "cold_patch"):
				continue
			var loss: float = k.num("hover_grip_loss") if GadgetCar.drive_type(c) == "hover" else k.num("grip_loss")
			world.add_grip(c, "cold_patch", 1.0 - loss, effect)
			if world.clock - float(hit_at.get(cid, -99.0)) > effect + 0.5:
				world.hit("cold_patch", owner_id, c)
				Fx.burst(world, c.global_position, T.WHITE, 8, 3.5, 0.5, 2.0)
			hit_at[cid] = world.clock

	func snapshot() -> Dictionary:
		var d := super.snapshot()
		d["pos"] = [pos.x, pos.y, pos.z]
		d["yaw"] = yaw
		return d


func use(owner: Node3D) -> bool:
	var axes := CarApi.flat_axes(owner)
	var behind := owner.global_position - (axes[0] as Vector3) * (num("drop_back") + CarApi.half_length(owner))
	behind.y = world.ground_y(behind, owner.global_position.y - GadgetCar.ride_height(owner))
	var p := _make(behind, CarApi.car_id(owner), world.rng.randf() * TAU)
	world.add_item(p)
	p.build()
	Fx.burst(world, behind + Vector3.UP * 0.2, T.WHITE, 12, 3.0, 0.7, 1.5)
	return true


func _make(pos: Vector3, owner_id: String, yaw: float) -> Patch:
	var p := Patch.new()
	p.kind = id
	p.owner_id = owner_id
	p.k = self
	p.world = world
	p.pos = pos + Vector3.UP * 0.05
	p.yaw = yaw
	p.radius = num("width") * 0.5
	p.life = num("lifetime")
	return p


func restore(data: Dictionary) -> Item:
	var a: Array = data.get("pos", [0, 0, 0])
	var p := _make(Vector3(a[0], a[1], a[2]) - Vector3.UP * 0.05, str(data.get("owner", "")), float(data.get("yaw", 0.0)))
	p.age = float(data.get("age", 0.0))
	p.build()
	return p


## Good chance: a rival behind within 30 m and roughly in the lane (Legend drops them at corner entries).
func chance(owner: Node3D, ctx: Dictionary) -> Dictionary:
	var best := ""
	var best_d := 1e9
	for o: Node3D in rivals(owner):
		var f := frame(owner, o)
		if f.x < -3.0 and f.x > -30.0 and absf(f.y) < 6.0 and -f.x < best_d:
			best_d = -f.x
			best = CarApi.car_id(o)
	if best.is_empty():
		return {"ok": false}
	return {"ok": true, "target": best, "at_human": is_human(best, ctx)}
