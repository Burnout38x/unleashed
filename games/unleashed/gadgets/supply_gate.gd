extends Node3D
## A Supply Gate (DESIGN.md section 5): an arch across the road with four
## canisters at car height. Driving through a ready canister collects it and
## the canister refills a few seconds later. Two stand on every lap.
##
## The gate only holds canisters and draws itself; what a canister hands out is
## the world's call (gadget_world.gd). All of it is plain meshes in the game's
## colours (gadget_fx.gd). Calm mode (Reduce motion) stops the spin and bob.

const Fx := preload("res://games/unleashed/gadgets/gadget_fx.gd")
const T := preload("res://games/unleashed/style/tokens.gd")

const CHEVRON := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 tint : source_color = vec4(0.1, 0.9, 0.8, 1.0);
uniform float motion = 1.0;
uniform vec2 span = vec2(12.0, 7.0);
void fragment() {
	float v = (UV.y * span.y + abs(UV.x - 0.5) * span.x) / 1.7 - TIME * 0.6 * motion;
	float chev = abs(fract(v) - 0.5);
	float line = smoothstep(0.17, 0.09, chev);
	float edge = smoothstep(0.0, 0.12, UV.x) * smoothstep(1.0, 0.88, UV.x) * smoothstep(0.0, 0.2, UV.y) * smoothstep(1.0, 0.8, UV.y);
	ALBEDO = tint.rgb;
	ALPHA = line * edge * 0.34;
}
"""

signal canister_taken(index: int)

## World pose of the gate (x across the road, -z the way the race runs).
var pose := Transform3D.IDENTITY
var road_width := 16.0
var index := 0
var cfg: Dictionary = {}
## One per canister: {"local": Vector3, "ready": bool, "timer": float, "node": Node3D, "age": float}
var canisters: Array = []

var _clock := 0.0
var _chevron_mat: ShaderMaterial


func setup(p_pose: Transform3D, width: float, p_cfg: Dictionary, p_index: int = 0) -> void:
	pose = p_pose
	road_width = width
	cfg = p_cfg
	index = p_index
	name = "SupplyGate%d" % p_index
	transform = pose
	_build()


func _build() -> void:
	var half := road_width * 0.5
	var steel := _steel()
	# Two pylons just off the road edge and a beam across, with an ember slit along it.
	for side in [-1.0, 1.0]:
		var pylon := Fx.mesh_node(Fx.lathe([Vector2(0.001, 0.0), Vector2(0.62, 0.0), Vector2(0.42, 0.6), Vector2(0.3, 5.4), Vector2(0.001, 5.5)], 6), steel, Vector3(side * (half + 0.55), 0.0, 0.0))
		pylon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(pylon)
		var lamp := Fx.mesh_node(Fx.lathe([Vector2(0.001, 0.0), Vector2(0.24, 0.0), Vector2(0.18, 1.6), Vector2(0.001, 1.6)], 6), Fx.glow(T.TEAL), Vector3(side * (half + 0.55), 1.4, 0.0))
		add_child(lamp)
	var beam_len := road_width + 1.1
	var beam := Fx.mesh_node(Fx.cylinder(0.3, beam_len), steel, Vector3(0.0, 5.45, 0.0))
	beam.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(beam)
	var slit := Fx.mesh_node(Fx.cylinder(0.09, beam_len - 0.6), Fx.glow(T.EMBER), Vector3(0.0, 5.45, 0.3))
	slit.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	add_child(slit)
	# The gate's mark: a hexagon (the gadget icon's shape) over the middle of the road.
	var emblem := Fx.mesh_node(Fx.hex_prism(1.05, 0.16), Fx.glow(T.TEAL), Vector3(0.0, 6.35, 0.0))
	emblem.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	add_child(emblem)
	var core := Fx.mesh_node(Fx.hex_prism(0.62, 0.2), Fx.glow(T.NEAR_BLACK), Vector3(0.0, 6.35, 0.02))
	core.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	add_child(core)
	var pip := Fx.mesh_node(Fx.hex_prism(0.28, 0.24), Fx.glow(T.EMBER), Vector3(0.0, 6.35, 0.05))
	pip.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	add_child(pip)
	if Fx.level() > 0:
		_chevron_mat = ShaderMaterial.new()
		var sh := Shader.new()
		sh.code = CHEVRON
		_chevron_mat.shader = sh
		_chevron_mat.set_shader_parameter("tint", T.TEAL)
		_chevron_mat.set_shader_parameter("motion", Fx.motion())
		_chevron_mat.set_shader_parameter("span", Vector2(road_width * float(cfg.get("spread", 0.56)) + 3.4, 7.0))
		_chevron_mat.render_priority = -2
		var strip := Fx.mesh_node(Fx.plane(1.0), _chevron_mat, Vector3(0.0, 0.05, 0.0))
		(strip.mesh as PlaneMesh).size = Vector2(road_width * float(cfg.get("spread", 0.56)) + 3.4, 7.0)
		strip.rotation_degrees = Vector3(0.0, 180.0, 0.0)
		add_child(strip)
	# The canisters.
	var n := int(cfg.get("canisters", 4))
	var spread := float(cfg.get("spread", 0.56)) * half
	for i in n:
		var x := lerpf(-spread, spread, float(i) / maxf(float(n - 1), 1.0))
		var holder := Node3D.new()
		holder.position = Vector3(x, 1.3, 0.0)
		add_child(holder)
		var shell := Fx.mesh_node(Fx.hex_prism(0.56, 1.25), Fx.holo(T.TEAL, 0.16, true, Vector2(18.0, 6.0)))
		holder.add_child(shell)
		var heart := Fx.mesh_node(Fx.hex_prism(0.3, 0.86), Fx.glow(T.EMBER))
		holder.add_child(heart)
		if Fx.level() > 0:
			var base := Fx.mesh_node(Fx.plane(2.0), Fx.ring(T.TEAL, 0.12, 0.0, 0.18), Vector3(0.0, -1.23, 0.0))
			holder.add_child(base)
		canisters.append({"local": Vector3(x, 1.3, 0.0), "ready": true, "timer": 0.0, "node": holder, "age": 0.0, "phase": float(i) * 1.3})


func _steel() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = T.SURFACE_3
	m.metallic = 0.75
	m.roughness = 0.38
	return m


## World position of canister i.
func canister_world(i: int) -> Vector3:
	return global_transform * (canisters[i]["local"] as Vector3)


## The ready canister nearest to a point within `radius` (horizontal) and a car's height, or -1.
func ready_near(pos: Vector3, radius: float) -> int:
	var best := -1
	var best_d := radius
	for i in canisters.size():
		if not bool(canisters[i]["ready"]):
			continue
		var c := canister_world(i)
		if absf(pos.y - c.y) > 2.6:
			continue
		var d := Vector2(pos.x - c.x, pos.z - c.z).length()
		if d <= best_d:
			best_d = d
			best = i
	return best


## Takes canister i: it vanishes in a shatter ring and refills after the respawn time.
func take(i: int) -> void:
	var c: Dictionary = canisters[i]
	if not bool(c["ready"]):
		return
	c["ready"] = false
	c["timer"] = float(cfg.get("canister_respawn", 8.0))
	var node: Node3D = c["node"]
	node.visible = false
	_pop(canister_world(i))
	canister_taken.emit(i)


func _pop(at: Vector3) -> void:
	var r := Fx.mesh_node(Fx.plane(1.0), Fx.ring(T.TEAL, 0.1, 10.0, 0.0), Vector3.ZERO)
	(r.mesh as PlaneMesh).size = Vector2(5.0, 5.0)
	add_child(r)
	r.global_position = at
	var mat: ShaderMaterial = r.material_override
	if Fx.calm():
		mat.set_shader_parameter("radius", 0.9)
		var tw := r.create_tween()
		tw.tween_method(func(v: float) -> void: mat.set_shader_parameter("fade", v), 1.0, 0.0, 0.35)
		tw.tween_callback(r.queue_free)
	else:
		var tw := r.create_tween().set_parallel(true)
		tw.set_trans(T.EASE_TRANS)
		tw.set_ease(Tween.EASE_OUT)
		tw.tween_method(func(v: float) -> void: mat.set_shader_parameter("radius", v), 0.2, 0.92, 0.38)
		tw.tween_method(func(v: float) -> void: mat.set_shader_parameter("fade", v), 1.0, 0.0, 0.38)
		tw.chain().tween_callback(r.queue_free)
	Fx.burst(self, at, T.TEAL, 14, 6.0, 0.6, 1.4)


func step(delta: float) -> void:
	_clock += delta
	var calm := Fx.calm()
	for c: Dictionary in canisters:
		var node: Node3D = c["node"]
		if not bool(c["ready"]):
			c["timer"] = float(c["timer"]) - delta
			if float(c["timer"]) <= 0.0:
				c["ready"] = true
				c["age"] = 0.0
				node.visible = true
				node.scale = Vector3.ONE
			continue
		c["age"] = float(c["age"]) + delta
		if not calm:
			node.rotation.y = _clock * 0.7 + float(c["phase"])
			node.position.y = (c["local"] as Vector3).y + sin(_clock * 1.8 + float(c["phase"])) * 0.1
			var g := clampf(float(c["age"]) / 0.35, 0.0, 1.0)
			node.scale = Vector3.ONE * (1.0 - pow(1.0 - g, 3.0))


func snapshot() -> Dictionary:
	var out := []
	for c: Dictionary in canisters:
		out.append([bool(c["ready"]), float(c["timer"])])
	return {"canisters": out}


func restore(data: Dictionary) -> void:
	var list: Array = data.get("canisters", [])
	for i in mini(list.size(), canisters.size()):
		var c: Dictionary = canisters[i]
		c["ready"] = bool(list[i][0])
		c["timer"] = float(list[i][1])
		(c["node"] as Node3D).visible = bool(c["ready"])
