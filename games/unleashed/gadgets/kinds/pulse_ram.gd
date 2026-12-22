extends "res://games/unleashed/gadgets/kinds/base.gd"
## Pulse Ram: an 8 m shockwave from the car that shoves every car in it sideways.
## Counter: hold the brake to take half. A hover car takes 15% more (it is
## lighter, DESIGN.md section 4C). Bulwark and Unleash are immune, a ghosted Phase
## Step passes through it, Updraft does not clear it. The shove is a change of
## velocity of 7.5 m/s at the centre falling 40% to the rim (est.), well under
## the wreck threshold: it is the wall or the water that does the damage.

const T := preload("res://games/unleashed/style/tokens.gd")


class Wave extends "res://games/unleashed/gadgets/kinds/base.gd".Item:
	const Fx := preload("res://games/unleashed/gadgets/gadget_fx.gd")
	const T := preload("res://games/unleashed/style/tokens.gd")
	var k: RefCounted
	var pos := Vector3.ZERO
	var radius := 8.0
	var ring_a: MeshInstance3D
	var ring_b: MeshInstance3D
	var mat_a: ShaderMaterial
	var mat_b: ShaderMaterial
	const LIFE := 0.55

	func build() -> void:
		node = Node3D.new()
		mat_a = Fx.ring(T.WHITE, 0.07, 18.0, 0.0)
		mat_b = Fx.ring(T.EMBER, 0.1, 0.0, 0.0)
		ring_a = Fx.mesh_node(Fx.plane(radius * 2.0 * 1.06), mat_a, Vector3(0.0, 0.08, 0.0))
		ring_b = Fx.mesh_node(Fx.plane(radius * 2.0 * 1.06), mat_b, Vector3(0.0, 0.07, 0.0))
		node.add_child(ring_a)
		node.add_child(ring_b)
		world.spawn(node)
		node.global_position = pos
		step(0.0)

	func step(delta: float) -> void:
		age += delta
		var t := clampf(age / LIFE, 0.0, 1.0)
		var calm: bool = Fx.calm()
		var out := 1.0 - pow(1.0 - t, 3.0)
		var fade := (1.0 - t)
		if calm:
			mat_a.set_shader_parameter("radius", 0.92)
			mat_b.set_shader_parameter("radius", 0.92)
			fade = clampf(1.0 - age / 0.45, 0.0, 1.0)
		else:
			mat_a.set_shader_parameter("radius", lerpf(0.1, 0.94, out))
			mat_b.set_shader_parameter("radius", lerpf(0.05, 0.94, clampf(out * 1.15 - 0.12, 0.0, 1.0)))
		mat_a.set_shader_parameter("fade", fade)
		mat_b.set_shader_parameter("fade", fade * 0.85)
		if age >= LIFE:
			end()


func can_use(_owner: Node3D) -> String:
	return ""


func use(owner: Node3D) -> bool:
	var oid := CarApi.car_id(owner)
	var radius := num("radius")
	var axes := CarApi.flat_axes(owner)
	for c: Node3D in rivals(owner):
		var off := c.global_position - owner.global_position
		if absf(off.y) > 3.0:
			continue
		off.y = 0.0
		var dist := off.length()
		if dist > radius:
			continue
		if world.immune(c, "pulse_ram"):
			continue
		var side := off.dot(axes[1])
		var sgn := signf(side)
		if absf(side) < 0.3:
			sgn = -1.0 if world.rng.randf() < 0.5 else 1.0
		var dv := num("shove") * (1.0 - num("falloff") * dist / radius)
		if GadgetCar.brake(c) >= num("brake_threshold"):
			dv *= num("brake_factor")
		if GadgetCar.drive_type(c) == "hover":
			dv *= num("hover_shove") if def.has("hover_shove") else GadgetCar.shove_scale(c)
		GadgetCar.add_velocity(c, (axes[1] as Vector3) * sgn * dv)
		world.hit("pulse_ram", oid, c)
	var w := Wave.new()
	w.kind = id
	w.owner_id = oid
	w.k = self
	w.world = world
	w.radius = radius
	w.pos = owner.global_position - Vector3.UP * (GadgetCar.ride_height(owner) - 0.02)
	world.add_item(w)
	w.build()
	Fx.burst(world, w.pos + Vector3.UP * 0.3, T.WHITE, 24, 7.0, 0.7, 2.0)
	return true


## Good chance: a rival alongside within the wave (side by side, not ahead or behind).
func chance(owner: Node3D, ctx: Dictionary) -> Dictionary:
	for o: Node3D in rivals(owner):
		var f := frame(owner, o)
		if absf(f.x) < 4.5 and absf(f.y) < num("radius") - 2.0 and absf(f.y) > 1.0:
			var oid := CarApi.car_id(o)
			return {"ok": true, "target": oid, "at_human": is_human(oid, ctx)}
	return {"ok": false}
