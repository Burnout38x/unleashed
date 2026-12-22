extends "res://games/unleashed/gadgets/kinds/base.gd"
## Static Net: fired forward, up to 120 m from the car's centre, along the road (it follows the track's
## bends when it has a track, else straight). The first car it hits loses 35% of
## its speed for 2 s; boosting through it halves that. Counters: swerve out of its
## 3 m width, or boost. A decoy takes the net. A ghosted Phase Step and Unleash
## let it pass; Updraft does not (it still hits a car in the air).

const T := preload("res://games/unleashed/style/tokens.gd")


class Net extends "res://games/unleashed/gadgets/kinds/base.gd".Item:
	const Fx := preload("res://games/unleashed/gadgets/gadget_fx.gd")
	const T := preload("res://games/unleashed/style/tokens.gd")
	const CarApi := preload("res://games/unleashed/skills/car_api.gd")
	const GadgetCar := preload("res://games/unleashed/gadgets/gadget_car.gd")
	var k: RefCounted
	var head := Vector3.ZERO
	var dir := Vector3.FORWARD
	var travelled := 0.0
	## Track distance and lateral offset when following a road (s < 0: straight).
	var s := -1.0
	var lateral := 0.0
	var lift := 0.8
	var trail: MeshInstance3D
	var face: MeshInstance3D
	var face_mat: ShaderMaterial
	var trail_mat: ShaderMaterial
	var origin := Vector3.ZERO
	var done := false
	var fade_left := 0.0

	func build() -> void:
		node = Node3D.new()
		face_mat = Fx.holo(T.TEAL, 0.2, true, Vector2(9.0, 6.0))
		var q := QuadMesh.new()
		q.size = Vector2(k.num("width") * 1.25, 2.1)
		face = Fx.mesh_node(q, face_mat, Vector3(0.0, 0.0, 0.0))
		node.add_child(face)
		trail_mat = Fx.beam(T.TEAL, 12.0)
		trail = Fx.mesh_node(Fx.cylinder(0.07, 1.0), trail_mat)
		node.add_child(trail)
		trail.top_level = true
		world.spawn(node)
		node.global_position = head
		_orient()

	func _orient() -> void:
		node.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP), head)
		var tail := head - dir * minf(travelled, 14.0)
		k.align_y(trail, tail, head)

	func step(delta: float) -> void:
		age += delta
		if done:
			fade_left -= delta
			face_mat.set_shader_parameter("fade", clampf(fade_left / 0.2, 0.0, 1.0))
			trail_mat.set_shader_parameter("fade", clampf(fade_left / 0.2, 0.0, 1.0))
			if fade_left <= 0.0:
				end()
			return
		var step_len: float = minf(k.num("speed") * delta, k.num("range") - travelled)
		var from := head
		var to := _advance(step_len)
		travelled += step_len
		var hit_car := _sweep(from, to)
		head = to
		_orient()
		if hit_car != null:
			_land(hit_car)
		elif travelled >= k.num("range") - 0.001:
			_finish()

	## Moves the head step_len along the road (or straight) and returns the new point.
	func _advance(step_len: float) -> Vector3:
		if s >= 0.0 and world.track != null:
			var length := float(world.track.get("length"))
			s = fposmod(s + step_len, length)
			var p: Vector3 = world.track.call("point_at", s) + (world.track.call("left_at", s) as Vector3) * lateral
			p.y += lift
			var d := p - head
			d.y = 0.0
			if d.length() > 0.001:
				dir = d.normalized()
			return p
		return head + dir * step_len

	## The first car (or decoy) the line from a to b crosses, nearest along it.
	func _sweep(a: Vector3, b: Vector3) -> Node3D:
		var seg := b - a
		seg.y = 0.0
		var len2 := seg.length_squared()
		var best: Node3D = null
		var best_t := 2.0
		var cand: Array = world.cars() + world.decoys()
		for c: Node3D in cand:
			if CarApi.car_id(c) == owner_id:
				continue
			var off := c.global_position - a
			if absf(off.y) > 3.0:
				continue
			off.y = 0.0
			var t := clampf(off.dot(seg) / maxf(len2, 0.0001), 0.0, 1.0)
			var closest := seg * t
			var gap := (off - closest).length()
			if gap > k.num("width") * 0.5 + CarApi.half_width(c) * 0.9:
				continue
			if not c.has_method("pop") and world.immune(c, "static_net"):
				continue
			if t < best_t:
				best_t = t
				best = c
		return best

	func _land(c: Node3D) -> void:
		if c.has_method("pop"):
			c.call("pop")
			Fx.burst(world, c.global_position + Vector3.UP, T.TEAL, 14, 5.0, 0.6, 1.2)
			_finish()
			return
		var boosting := GadgetCar.boosting(c)
		var factor: float = k.num("boost_factor") if boosting else 1.0
		var loss: float = k.num("speed_loss") * factor
		var v := GadgetCar.velocity(c)
		GadgetCar.set_velocity(c, v * (1.0 - loss))
		world.add_speed(c, "static_net", 1.0 - loss, k.num("duration"))
		world.hit("static_net", owner_id, c)
		_wrap(c)
		Fx.burst(world, c.global_position + Vector3.UP, T.TEAL, 16, 6.0, 0.6, 1.2)
		_finish()

	## The net settles over the car for its 2 s (a shell that follows it).
	func _wrap(c: Node3D) -> void:
		var shell_mat := Fx.holo(T.TEAL, 0.12, true, Vector2(30.0, 13.0))
		var shell := Fx.mesh_node(Fx.sphere(1.0), shell_mat, Vector3(0.0, 0.5, 0.0))
		shell.scale = Vector3(1.25, 0.8, 2.45)
		c.add_child(shell)
		var life: float = k.num("duration")
		var tw := shell.create_tween()
		tw.tween_method(func(v: float) -> void: shell_mat.set_shader_parameter("fade", v), 1.0, 1.0, life - 0.35)
		tw.tween_method(func(v: float) -> void: shell_mat.set_shader_parameter("fade", v), 1.0, 0.0, 0.35)
		tw.tween_callback(shell.queue_free)

	func _finish() -> void:
		done = true
		fade_left = 0.2

	func snapshot() -> Dictionary:
		var d := super.snapshot()
		d["head"] = [head.x, head.y, head.z]
		d["dir"] = [dir.x, dir.y, dir.z]
		d["travelled"] = travelled
		d["s"] = s
		d["lateral"] = lateral
		return d


func can_use(_owner: Node3D) -> String:
	return ""


func use(owner: Node3D) -> bool:
	var axes := CarApi.flat_axes(owner)
	var n := Net.new()
	n.kind = id
	n.owner_id = CarApi.car_id(owner)
	n.k = self
	n.world = world
	n.dir = axes[0]
	n.head = owner.global_position + (axes[0] as Vector3) * (CarApi.half_length(owner) + 0.8) + Vector3.UP * n.lift
	n.travelled = CarApi.half_length(owner) + 0.8
	if world.track != null and world.track.has_method("nearest_s"):
		n.s = float(world.track.call("nearest_s", owner.global_position))
		n.lateral = float(world.track.call("lateral_at", owner.global_position, n.s))
		var tangent: Vector3 = world.track.call("tangent_at", n.s)
		# Only follow the road when the car is pointing along it.
		if tangent.dot(axes[0]) < 0.5:
			n.s = -1.0
	world.add_item(n)
	n.build()
	Fx.burst(world, n.head, T.TEAL, 8, 5.0, 0.4, 0.4)
	return true


func restore(data: Dictionary) -> Item:
	var n := Net.new()
	n.kind = id
	n.owner_id = str(data.get("owner", ""))
	n.k = self
	n.world = world
	var h: Array = data.get("head", [0, 0, 0])
	var d: Array = data.get("dir", [0, 0, -1])
	n.head = Vector3(h[0], h[1], h[2])
	n.dir = Vector3(d[0], d[1], d[2])
	n.travelled = float(data.get("travelled", 0.0))
	n.s = float(data.get("s", -1.0))
	n.lateral = float(data.get("lateral", 0.0))
	n.age = float(data.get("age", 0.0))
	n.build()
	return n


## Good chance: a rival ahead in the lane within 70 m.
func chance(owner: Node3D, ctx: Dictionary) -> Dictionary:
	var best := ""
	var best_d := 1e9
	for o: Node3D in world.targets():
		if o == owner:
			continue
		var f := frame(owner, o)
		if f.x > 8.0 and f.x < 70.0 and absf(f.y) < num("width") * 0.5 + 0.8 and f.x < best_d:
			best_d = f.x
			best = CarApi.car_id(o)
	if best.is_empty():
		return {"ok": false}
	return {"ok": true, "target": best, "at_human": is_human(best, ctx)}
