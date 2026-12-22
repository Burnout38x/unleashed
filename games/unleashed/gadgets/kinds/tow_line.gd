extends "res://games/unleashed/gadgets/kinds/base.gd"
## Tow Line: hooks the nearest car up to 40 m ahead (inside a lane 12 m wide,
## est.). For 1.5 s it pulls the user toward that car and slows that car 10%.
## Counter: drift past 25 degrees and the line snaps. The pull adds 14 m/s^2
## (est.) and stops once the user is 12% faster than the target (est.), so a tow
## closes a gap but never launches. Bulwark and Unleash are immune: the hook
## bounces off and the gadget is spent. A decoy does not draw it. Holding it with
## nobody in range keeps it.

const T := preload("res://games/unleashed/style/tokens.gd")


class Line extends "res://games/unleashed/gadgets/kinds/base.gd".Item:
	const Fx := preload("res://games/unleashed/gadgets/gadget_fx.gd")
	const T := preload("res://games/unleashed/style/tokens.gd")
	const CarApi := preload("res://games/unleashed/skills/car_api.gd")
	const GadgetCar := preload("res://games/unleashed/gadgets/gadget_car.gd")
	var k: RefCounted
	var user: Node3D
	var target: Node3D
	var target_id := ""
	var left := 1.5
	var snapped := false
	var bounced := false
	var beam: MeshInstance3D
	var beam_mat: ShaderMaterial
	var hook: MeshInstance3D
	var hook_mat: ShaderMaterial
	var fade := 1.0
	var result := ""

	func build() -> void:
		node = Node3D.new()
		beam_mat = Fx.beam(T.TEAL, 20.0)
		beam = Fx.mesh_node(Fx.cylinder(0.09, 1.0), beam_mat)
		node.add_child(beam)
		beam.top_level = true
		hook_mat = Fx.ring(T.TEAL, 0.12, 0.0, 0.0)
		hook = Fx.mesh_node(Fx.plane(3.6), hook_mat, Vector3(0.0, 0.1, 0.0))
		hook.top_level = true
		node.add_child(hook)
		world.spawn(node)
		_place()

	func _ends() -> Array:
		return [user.global_position + Vector3.UP * 0.5, target.global_position + Vector3.UP * 0.5]

	func _place() -> void:
		var e := _ends()
		k.align_y(beam, e[0], e[1])
		hook.global_position = target.global_position - Vector3.UP * (GadgetCar.ride_height(target) - 0.1)
		hook_mat.set_shader_parameter("radius", 0.9 if Fx.calm() else 0.62 + 0.28 * absf(sin(age * 6.0)))

	func step(delta: float) -> void:
		age += delta
		if snapped or bounced:
			fade -= delta / 0.25
			beam_mat.set_shader_parameter("fade", clampf(fade, 0.0, 1.0))
			hook_mat.set_shader_parameter("fade", clampf(fade, 0.0, 1.0))
			if fade <= 0.0 or not _alive():
				end()
			else:
				_place()
			return
		if not _alive():
			end()
			return
		left -= delta
		var to := target.global_position - user.global_position
		var dist := to.length()
		# Counters and limits: a drift past 25 degrees, too far, or the target made immune.
		if GadgetCar.drifting(target) and GadgetCar.slide_degrees(target) >= k.num("snap_angle"):
			_snap("drift")
			return
		if dist > k.num("snap_range") or CarApi.unleashed(target) or world.immune(target, "tow_line"):
			_snap("range")
			return
		var dir := to / maxf(dist, 0.001)
		var uv := GadgetCar.velocity(user)
		var tv := GadgetCar.velocity(target)
		var cap: float = tv.length() * k.num("speed_over_target")
		if uv.length() < cap or uv.dot(dir) < tv.dot(dir):
			GadgetCar.add_velocity(user, dir * k.num("pull_accel") * delta)
		world.add_speed(target, "tow_line", 1.0 - k.num("target_slow"), 0.25)
		beam_mat.set_shader_parameter("length_m", dist)
		_place()
		if left <= 0.0:
			result = "done"
			end()

	func _alive() -> bool:
		return user != null and is_instance_valid(user) and target != null and is_instance_valid(target) and user.is_inside_tree() and target.is_inside_tree()

	func _snap(why: String) -> void:
		snapped = true
		result = why
		fade = 1.0
		Fx.burst(world, target.global_position + Vector3.UP, T.WHITE, 10, 5.0, 0.5, 1.5)
		world.clear_mods(target, "tow_line")

	func snapshot() -> Dictionary:
		var d := super.snapshot()
		d["target"] = target_id
		d["left"] = left
		return d


func can_use(owner: Node3D) -> String:
	return "" if _find(owner) != null else "no_target"


## The nearest car ahead within range and the lane.
func _find(owner: Node3D) -> Node3D:
	var best: Node3D = null
	var best_x := num("range") + 1.0
	for o: Node3D in rivals(owner):
		var f := frame(owner, o)
		if f.x > 2.0 and f.x <= num("range") and absf(f.y) <= num("half_width") and f.x < best_x:
			best_x = f.x
			best = o
	return best


func use(owner: Node3D) -> bool:
	var target := _find(owner)
	if target == null:
		return false
	var line := Line.new()
	line.kind = id
	line.owner_id = CarApi.car_id(owner)
	line.k = self
	line.world = world
	line.user = owner
	line.target = target
	line.target_id = CarApi.car_id(target)
	line.left = num("pull_time")
	world.add_item(line)
	line.build()
	if world.immune(target, "tow_line"):
		# The hook bounces off a Bulwark or an Unleashed car; the gadget is spent.
		line.bounced = true
		line.result = "bounced"
		Fx.burst(world, target.global_position + Vector3.UP, T.WHITE, 8, 4.0, 0.4, 1.5)
	else:
		world.hit("tow_line", line.owner_id, target)
	return true


func restore(_data: Dictionary) -> Item:
	return null


## Good chance: a rival ahead in range.
func chance(owner: Node3D, ctx: Dictionary) -> Dictionary:
	var t := _find(owner)
	if t == null:
		return {"ok": false}
	var tid := CarApi.car_id(t)
	return {"ok": true, "target": tid, "at_human": is_human(tid, ctx)}
