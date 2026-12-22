extends "res://games/unleashed/gadgets/kinds/base.gd"
## Spare Cell: +1 Charge cell, at once. No counter. Held back (not spent) when
## Charge is already full or the car is Unleashed, since Charge cannot fill then.

const T := preload("res://games/unleashed/style/tokens.gd")


class Pulse extends "res://games/unleashed/gadgets/kinds/base.gd".Item:
	const Fx := preload("res://games/unleashed/gadgets/gadget_fx.gd")
	const T := preload("res://games/unleashed/style/tokens.gd")
	const LIFE := 0.8
	var target: Node3D
	var mat: ShaderMaterial
	var hex: MeshInstance3D
	var hex_mat: ShaderMaterial

	func build() -> void:
		node = Node3D.new()
		mat = Fx.ring(T.EMBER, 0.1, 0.0, 0.12)
		node.add_child(Fx.mesh_node(Fx.plane(5.4), mat, Vector3(0.0, 0.1, 0.0)))
		hex_mat = Fx.glow(T.EMBER)
		hex = Fx.mesh_node(Fx.hex_prism(0.34, 0.18), hex_mat, Vector3(0.0, 0.6, 0.0))
		hex.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		node.add_child(hex)
		world.spawn(node)
		step(0.0)

	func step(delta: float) -> void:
		age += delta
		if target == null or not is_instance_valid(target):
			end()
			return
		var t := clampf(age / LIFE, 0.0, 1.0)
		var calm: bool = Fx.calm()
		node.global_position = target.global_position - Vector3.UP * 0.35
		mat.set_shader_parameter("radius", 0.92 if calm else lerpf(0.2, 0.92, 1.0 - pow(1.0 - minf(t * 1.6, 1.0), 3.0)))
		mat.set_shader_parameter("fade", 1.0 - t)
		hex.position.y = 0.6 if calm else 0.6 + 1.5 * t
		hex_mat.set_shader_parameter("fade", 1.0 - t)
		if age >= LIFE:
			end()


func can_use(owner: Node3D) -> String:
	if CarApi.unleashed(owner):
		return "unleashed"
	if CarApi.charge(owner) >= 3.0 - CarApi.EPS:
		return "full"
	return ""


func use(owner: Node3D) -> bool:
	var added := CarApi.add(owner, num("cells", 1.0), "gadget")
	if added <= 0.0:
		return false
	var p := Pulse.new()
	p.kind = id
	p.owner_id = CarApi.car_id(owner)
	p.world = world
	p.target = owner
	world.add_item(p)
	p.build()
	Fx.burst(world, owner.global_position, T.EMBER, 16, 4.0, 0.9, -0.4)
	return true


## Good chance: there is room for the cell.
func chance(owner: Node3D, _ctx: Dictionary) -> Dictionary:
	return {"ok": CarApi.charge(owner) <= 2.0 + CarApi.EPS and not CarApi.unleashed(owner)}
