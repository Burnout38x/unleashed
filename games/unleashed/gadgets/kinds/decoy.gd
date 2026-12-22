extends "res://games/unleashed/gadgets/kinds/base.gd"
## Decoy: a copy of your car for 4 s that draws mines, nets, Ion Lances and
## rivals. It starts beside the car (toward the middle of the road), drives at the
## car's speed along the road, slowing 8% a second (est.), and has no body: cars
## pass through it. A mine, a net or an Ion Lance that reaches it is spent on it
## and it pops. Counter: it shimmers and casts no shadow. It joins the
## "unleashed_decoys" group that skills/kinds/ion_lance.gd already scans, and
## the world's decoys() list for computer drivers.

const T := preload("res://games/unleashed/style/tokens.gd")
const GROUP := "unleashed_decoys"


## The copy: a Node3D with the little a skill or a computer driver reads from a car.
class DecoyNode extends Node3D:
	var car_id := "decoy"
	var half_width := 0.95
	var half_length := 2.1
	var ghosted := false
	var velocity := Vector3.ZERO
	var popped := false
	var owner_id := ""
	var item: RefCounted = null
	var overlay: ShaderMaterial = null

	func _ready() -> void:
		add_to_group("unleashed_decoys")

	## A mine, net or lance spent on it: it goes at once.
	func pop() -> void:
		if popped:
			return
		popped = true
		remove_from_group("unleashed_decoys")
		if item != null:
			item.call("popped_now")


class Copy extends "res://games/unleashed/gadgets/kinds/base.gd".Item:
	const Fx := preload("res://games/unleashed/gadgets/gadget_fx.gd")
	const T := preload("res://games/unleashed/style/tokens.gd")
	const CarApi := preload("res://games/unleashed/skills/car_api.gd")
	const GadgetCar := preload("res://games/unleashed/gadgets/gadget_car.gd")
	var k: RefCounted
	var decoy: Node3D
	var life := 4.0
	var fade_t := 0.4
	var s := -1.0
	var lateral := 0.0
	var speed := 0.0
	var heading := Vector3.FORWARD
	var pop_left := -1.0
	var meshes: Array = []
	var overlay: ShaderMaterial

	func build(source: Node3D) -> void:
		var d: Node3D = k.make_node()
		decoy = d
		node = d
		d.set("owner_id", owner_id)
		d.set("car_id", owner_id + "_decoy")
		d.set("half_width", CarApi.half_width(source))
		d.set("half_length", CarApi.half_length(source))
		d.set("item", self)
		overlay = Fx.holo(T.TEAL, 0.0, false)
		overlay.set_shader_parameter("body", 0.05)
		world.spawn(d)
		d.global_transform = Transform3D(Basis.looking_at(heading, Vector3.UP), d.global_position)
		_copy_look(source)
		world.register_decoy(d)

	func _copy_look(source: Node3D) -> void:
		var inv := source.global_transform.affine_inverse()
		var found := 0
		var body := source.get_node_or_null("Body")
		var root: Node = body if body != null else source
		for m: Node in root.find_children("*", "MeshInstance3D", true, false):
			var mi := m as MeshInstance3D
			if mi.mesh == null or not mi.is_visible_in_tree() or mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
				continue
			var c := MeshInstance3D.new()
			c.mesh = mi.mesh
			for si in mi.mesh.get_surface_count():
				c.set_surface_override_material(si, mi.get_active_material(si))
			c.transform = inv * mi.global_transform
			c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			c.material_overlay = overlay
			node.add_child(c)
			meshes.append(c)
			found += 1
		if found == 0:
			var c := Fx.mesh_node(Fx.wedge_car(), overlay)
			var paint := StandardMaterial3D.new()
			paint.albedo_color = T.SURFACE_3
			paint.metallic = 0.6
			paint.roughness = 0.4
			c.material_override = paint
			c.material_overlay = overlay
			node.add_child(c)
			meshes.append(c)

	func popped_now() -> void:
		if pop_left < 0.0:
			pop_left = 0.25
			Fx.burst(world, node.global_position + Vector3.UP, T.TEAL, 16, 6.0, 0.6, 1.2)

	func _fade(v: float) -> void:
		overlay.set_shader_parameter("fade", v)
		for c: MeshInstance3D in meshes:
			c.transparency = 1.0 - v

	func step(delta: float) -> void:
		age += delta
		if pop_left >= 0.0:
			pop_left -= delta
			_fade(clampf(pop_left / 0.25, 0.0, 1.0))
			if pop_left <= 0.0:
				end()
			return
		if age >= life + fade_t:
			end()
			return
		_fade(1.0 if age < life else clampf(1.0 - (age - life) / fade_t, 0.0, 1.0))
		if age >= life and node.is_in_group("unleashed_decoys"):
			node.remove_from_group("unleashed_decoys")
		speed *= 1.0 - 0.08 * delta
		var to: Vector3
		if s >= 0.0 and world.track != null:
			var length := float(world.track.get("length"))
			s = fposmod(s + speed * delta, length)
			var y_now := node.global_position.y
			to = world.track.call("point_at", s) + (world.track.call("left_at", s) as Vector3) * lateral
			heading = world.track.call("tangent_at", s)
			to.y = y_now
		else:
			to = node.global_position + heading * speed * delta
		node.global_transform = Transform3D(Basis.looking_at(heading, Vector3.UP), to)
		node.set("velocity", heading * speed)

	func snapshot() -> Dictionary:
		var d := super.snapshot()
		var p := node.global_position
		d["pos"] = [p.x, p.y, p.z]
		d["heading"] = [heading.x, heading.y, heading.z]
		d["speed"] = speed
		d["s"] = s
		d["lateral"] = lateral
		return d


func make_node() -> Node3D:
	return DecoyNode.new()


func use(owner: Node3D) -> bool:
	var axes := CarApi.flat_axes(owner)
	var c := Copy.new()
	c.kind = id
	c.owner_id = CarApi.car_id(owner)
	c.k = self
	c.world = world
	c.life = num("duration")
	c.fade_t = num("fade")
	c.heading = axes[0]
	var v := GadgetCar.velocity(owner)
	v.y = 0.0
	c.speed = v.length()
	var pos := owner.global_position
	var side := num("side")
	if world.track != null and world.track.has_method("nearest_s"):
		c.s = float(world.track.call("nearest_s", pos))
		var lat := float(world.track.call("lateral_at", pos, c.s))
		var tangent: Vector3 = world.track.call("tangent_at", c.s)
		if tangent.dot(axes[0]) < 0.5:
			c.s = -1.0
		else:
			# Beside the car, toward the middle of the road.
			c.lateral = lat - signf(lat if absf(lat) > 0.3 else 1.0) * side
			var wide := float(world.track.call("width_at", c.s)) * 0.5 - 1.6
			c.lateral = clampf(c.lateral, -wide, wide)
			c.heading = tangent
	if c.s < 0.0:
		pos += (axes[1] as Vector3) * side
	world.add_item(c)
	c.build(owner)
	c.node.global_position = pos
	if c.s >= 0.0:
		var p: Vector3 = world.track.call("point_at", c.s) + (world.track.call("left_at", c.s) as Vector3) * c.lateral
		p.y = pos.y
		c.node.global_position = p
	c.node.global_transform = Transform3D(Basis.looking_at(c.heading, Vector3.UP), c.node.global_position)
	var ring := Fx.mesh_node(Fx.plane(6.0), Fx.ring(T.TEAL, 0.1, 12.0, 0.0), Vector3.ZERO)
	world.spawn(ring)
	ring.global_position = c.node.global_position - Vector3.UP * (GadgetCar.ride_height(owner) - 0.05)
	var mat: ShaderMaterial = ring.material_override
	var tw := ring.create_tween().set_parallel(true)
	var dur := 0.4 if not Fx.calm() else 0.3
	tw.tween_method(func(v2: float) -> void: mat.set_shader_parameter("radius", v2 if not Fx.calm() else 0.9), 0.2, 0.92, dur)
	tw.tween_method(func(v2: float) -> void: mat.set_shader_parameter("fade", v2), 1.0, 0.0, dur)
	tw.chain().tween_callback(ring.queue_free)
	Fx.burst(world, c.node.global_position, T.TEAL, 14, 5.0, 0.6, 1.3)
	return true


func restore(data: Dictionary) -> Item:
	return null


## Good chance: a rival close behind that could use a net or a mine, or an Ion Lance mark on me.
func chance(owner: Node3D, ctx: Dictionary) -> Dictionary:
	if world.marked(CarApi.car_id(owner)):
		return {"ok": true, "target": "", "at_human": false}
	for o: Node3D in rivals(owner):
		var f := frame(owner, o)
		if f.x < -4.0 and f.x > -25.0 and absf(f.y) < 3.0:
			var oid := CarApi.car_id(o)
			return {"ok": true, "target": oid, "at_human": is_human(oid, ctx)}
	return {"ok": false}
