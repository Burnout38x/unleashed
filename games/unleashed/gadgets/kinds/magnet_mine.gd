extends "res://games/unleashed/gadgets/kinds/base.gd"
## Magnet Mine: laid behind the car, arms after 1 s, sticks to the next car that
## comes within reach and spins it 2 s later. Counters: steer sharply 3 times to
## shake it off, or touch another car to pass it on. A decoy draws it (the mine
## is spent on the decoy). Updraft clears a laid mine, a ghosted Phase Step
## passes through it (a stuck one stays stuck), Unleash is immune and shakes a
## stuck mine off. The car that laid it is safe for 3 s (est.).

const T := preload("res://games/unleashed/style/tokens.gd")


class Mine extends "res://games/unleashed/gadgets/kinds/base.gd".Item:
	const Fx := preload("res://games/unleashed/gadgets/gadget_fx.gd")
	const T := preload("res://games/unleashed/style/tokens.gd")
	const CarApi := preload("res://games/unleashed/skills/car_api.gd")
	const GadgetCar := preload("res://games/unleashed/gadgets/gadget_car.gd")
	var k: RefCounted
	## "laid", "armed", "stuck"
	var state := "laid"
	var pos := Vector3.ZERO
	var life := 25.0
	var victim: Node3D = null
	var victim_id := ""
	var timer := 0.0
	var shakes := 0
	var _side := 0
	var _passed_from := ""
	var _passed_at := -99.0
	var puck: MeshInstance3D
	var dome_mat: ShaderMaterial
	var field_mat: ShaderMaterial
	var count_mat: ShaderMaterial
	var count_node: MeshInstance3D

	func build() -> void:
		node = Node3D.new()
		var body := StandardMaterial3D.new()
		body.albedo_color = T.SURFACE_3
		body.metallic = 0.8
		body.roughness = 0.35
		puck = Fx.mesh_node(Fx.puck(0.62), body)
		puck.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		node.add_child(puck)
		dome_mat = Fx.glow(T.EMBER)
		var dome := Fx.mesh_node(Fx.lathe([Vector2(0.001, 0.37), Vector2(0.2, 0.37), Vector2(0.27, 0.33), Vector2(0.001, 0.3)], Fx.segs(20)), dome_mat)
		dome.position.y = 0.02
		node.add_child(dome)
		field_mat = Fx.ring(T.EMBER, 0.07, 8.0, 0.0)
		var field := Fx.mesh_node(Fx.plane(k.num("trigger_radius") * 2.0 * 1.1), field_mat, Vector3(0.0, 0.06, 0.0))
		node.add_child(field)
		world.spawn(node)
		node.global_position = pos
		_paint()

	## Lights the mine for its state: blinking while it arms, a steady glow and a field ring once armed.
	func _paint() -> void:
		var calm: bool = Fx.calm()
		match state:
			"laid":
				var blink := 1.0 if calm else (0.35 + 0.65 * absf(sin(age * 14.0)))
				dome_mat.set_shader_parameter("pulse", blink)
				field_mat.set_shader_parameter("fade", 0.0)
			"armed":
				var beat := 1.0 if calm else (0.75 + 0.25 * sin(age * 4.0))
				dome_mat.set_shader_parameter("pulse", beat)
				field_mat.set_shader_parameter("radius", 0.9 if calm else 0.55 + 0.35 * fposmod(age * 0.8, 1.0))
				field_mat.set_shader_parameter("fade", 0.45 if calm else 0.7 * (1.0 - fposmod(age * 0.8, 1.0)))
			"stuck":
				dome_mat.set_shader_parameter("pulse", 1.0 if calm else (0.8 + 0.4 * absf(sin(age * 9.0))))
				field_mat.set_shader_parameter("fade", 0.0)

	func step(delta: float) -> void:
		age += delta
		match state:
			"laid":
				if age >= k.num("arm_time"):
					state = "armed"
					node.scale = Vector3.ONE
			"armed":
				_look_for_car()
			"stuck":
				_stuck(delta)
		if state != "stuck" and age >= life:
			end()
			return
		if not dead:
			_paint()

	func _look_for_car() -> void:
		var reach: float = k.num("trigger_radius")
		# A decoy draws the mine from further off, and takes it.
		for d: Node3D in world.decoys():
			if Vector2(d.global_position.x - pos.x, d.global_position.z - pos.z).length() <= reach * 1.5:
				if d.has_method("pop"):
					d.call("pop")
				Fx.burst(world, d.global_position, T.EMBER, 14, 5.0, 0.6, 1.2)
				end()
				return
		for c: Node3D in world.cars():
			var cid := CarApi.car_id(c)
			if cid == owner_id and age < k.num("owner_grace"):
				continue
			var off := c.global_position - pos
			if absf(off.y) > 2.0:
				continue
			off.y = 0.0
			if off.length() > reach + CarApi.half_width(c) * 0.5:
				continue
			if world.immune(c, "magnet_mine"):
				continue
			_stick(c)
			return

	func _stick(c: Node3D) -> void:
		state = "stuck"
		victim = c
		victim_id = CarApi.car_id(c)
		timer = k.num("spin_delay")
		shakes = 0
		_side = 0
		world.hit("magnet_mine", owner_id, c)
		# The mine rides on the car's roof.
		if node.get_parent() != null:
			node.get_parent().remove_child(node)
		c.add_child(node)
		node.position = Vector3(0.0, 1.02, 0.0)
		node.rotation = Vector3.ZERO
		node.scale = Vector3.ONE * 0.9
		if count_node == null:
			count_mat = Fx.ring(T.EMBER, 0.14, 0.0, 0.0)
			count_node = Fx.mesh_node(Fx.plane(3.4), count_mat, Vector3(0.0, 0.1, 0.0))
			node.add_child(count_node)
		Fx.burst(world, c.global_position + Vector3.UP, T.EMBER, 12, 4.0, 0.5, 1.0)

	func _stuck(delta: float) -> void:
		if victim == null or not is_instance_valid(victim) or not victim.is_inside_tree():
			end()
			return
		# Unleash shakes it off.
		if CarApi.unleashed(victim):
			_burst_off()
			return
		timer -= delta
		count_mat.set_shader_parameter("radius", clampf(timer / k.num("spin_delay"), 0.05, 1.0) * 0.9)
		count_mat.set_shader_parameter("fade", 0.9)
		# Counter one: steer sharply three times (full lock one way, then the other, ...).
		var st := GadgetCar.steer(victim)
		var hard: float = k.num("shake_threshold")
		if absf(st) >= hard and int(signf(st)) != _side:
			_side = int(signf(st))
			shakes += 1
			if shakes >= int(k.num("shake_count")):
				_burst_off()
				return
		# Counter two: touch a car to pass it on.
		for o: Node3D in world.cars():
			if o == victim:
				continue
			var oid := CarApi.car_id(o)
			if oid == _passed_from and world.clock - _passed_at < k.num("pass_on_grace"):
				continue
			if CarApi.touching(victim, o) and not world.immune(o, "magnet_mine"):
				_pass_on(o)
				return
		if timer <= 0.0:
			_spin()

	func _pass_on(o: Node3D) -> void:
		_passed_from = victim_id
		_passed_at = world.clock
		Fx.burst(world, o.global_position + Vector3.UP, T.EMBER, 12, 4.5, 0.5, 1.0)
		var carry := node
		victim.remove_child(carry)
		victim = null
		_stick(o)

	func _spin() -> void:
		var dir := -1.0 if world.rng.randf() < 0.5 else 1.0
		GadgetCar.spin(victim, dir * k.num("spin_rate"))
		world.hit("magnet_mine", owner_id, victim, false)
		Fx.burst(world, victim.global_position + Vector3.UP, T.EMBER, 18, 7.0, 0.7, 1.4)
		end()

	func _burst_off() -> void:
		Fx.burst(world, victim.global_position + Vector3.UP, T.WHITE, 10, 5.0, 0.5, 1.2)
		end()

	func snapshot() -> Dictionary:
		var d := super.snapshot()
		d["pos"] = [pos.x, pos.y, pos.z]
		d["state"] = state
		d["victim"] = victim_id
		d["timer"] = timer
		return d


func use(owner: Node3D) -> bool:
	var axes := CarApi.flat_axes(owner)
	var behind := owner.global_position - (axes[0] as Vector3) * (num("drop_back") + CarApi.half_length(owner))
	behind.y = world.ground_y(behind, owner.global_position.y - GadgetCar.ride_height(owner))
	var m := _make(behind, CarApi.car_id(owner))
	world.add_item(m)
	m.build()
	return true


func _make(pos: Vector3, owner_id: String) -> Mine:
	var m := Mine.new()
	m.kind = id
	m.owner_id = owner_id
	m.k = self
	m.world = world
	m.pos = pos + Vector3.UP * 0.02
	m.life = num("lifetime")
	return m


func restore(data: Dictionary) -> Item:
	var a: Array = data.get("pos", [0, 0, 0])
	var m := _make(Vector3(a[0], a[1], a[2]) - Vector3.UP * 0.02, str(data.get("owner", "")))
	m.age = float(data.get("age", 0.0))
	m.state = "armed" if str(data.get("state", "laid")) != "laid" else "laid"
	m.build()
	return m


## Good chance: a rival close behind (it will drive over the mine).
func chance(owner: Node3D, ctx: Dictionary) -> Dictionary:
	var best := ""
	var best_d := 1e9
	for o: Node3D in rivals(owner):
		var f := frame(owner, o)
		if f.x < -3.0 and f.x > -22.0 and absf(f.y) < 4.5 and -f.x < best_d:
			best_d = -f.x
			best = CarApi.car_id(o)
	if best.is_empty():
		return {"ok": false}
	return {"ok": true, "target": best, "at_human": is_human(best, ctx)}
