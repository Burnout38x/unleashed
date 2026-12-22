extends Node3D
## Tyre smoke from a slide (S7): one emitter across the rear axle of a wheeled
## car, on while the tail slides (the car's slide_ratio) at speed on the
## ground, thicker the harder it slides. The smoke stays in the world, turns
## in the air and takes the place's light (fx/smoke.gdshader). One draw call.
## Particles per tier: COUNTS. Hover cars have no tyres and get none.

const CrashFx := preload("res://games/unleashed/fx/crash_fx.gd")
const SMOKE_SHADER := "res://games/unleashed/fx/smoke.gdshader"
const COUNTS := {"low": 12, "medium": 24, "high": 48, "ultra": 64, "apex": 80}
const SLIDE_FROM := 0.45
const SPEED_FROM := 6.0

@export var tier := "high"
var car: Node3D
var emitter: GPUParticles3D
var on := false

static var _mat: ShaderMaterial


func _ready() -> void:
	name = "TyreSmoke"
	car = get_parent() as Node3D
	var hw := float(car.get("half_track_width")) if car != null and "half_track_width" in car else 0.82
	var hb := float(car.get("half_wheelbase")) if car != null and "half_wheelbase" in car else 1.35
	var ride := float(car.call("ride_height")) if car != null and car.has_method("ride_height") else 0.75
	position = Vector3(0.0, -ride + 0.12, hb)
	emitter = GPUParticles3D.new()
	emitter.name = "Smoke"
	emitter.amount = int(COUNTS.get(tier, 48))
	emitter.lifetime = 2.4
	emitter.local_coords = false
	emitter.emitting = false
	emitter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	emitter.visibility_aabb = AABB(Vector3(-10, -2, -10), Vector3(20, 8, 20))
	emitter.draw_order = GPUParticles3D.DRAW_ORDER_VIEW_DEPTH
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	m.emission_box_extents = Vector3(hw, 0.05, 0.15)
	m.direction = Vector3(0, 1, 0.4)
	m.spread = 50.0
	m.initial_velocity_min = 0.4
	m.initial_velocity_max = 1.4
	m.gravity = Vector3(0, 0.3, 0)
	m.damping_min = 0.8
	m.damping_max = 1.6
	m.turbulence_enabled = tier != "low"
	m.turbulence_noise_strength = 1.2
	m.turbulence_noise_scale = 3.0
	m.turbulence_influence_min = 0.05
	m.turbulence_influence_max = 0.12
	m.scale_min = 0.8
	m.scale_max = 1.4
	var c := Curve.new()
	c.max_value = 4.0
	c.add_point(Vector2(0, 0.5))
	c.add_point(Vector2(0.4, 1.6))
	c.add_point(Vector2(1, 3.2))
	var ct := CurveTexture.new()
	ct.curve = c
	m.scale_curve = ct
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.1, 0.5, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0.55), Color(1, 1, 1, 0.3), Color(1, 1, 1, 0)])
	var gt := GradientTexture1D.new()
	gt.gradient = g
	m.color_ramp = gt
	emitter.process_material = m
	emitter.draw_pass_1 = CrashFx._card_mesh()
	emitter.material_override = _material()
	add_child(emitter)


func _material() -> ShaderMaterial:
	if _mat == null:
		_mat = ShaderMaterial.new()
		_mat.shader = load(SMOKE_SHADER) as Shader
		_mat.set_shader_parameter("shade_colour", Color(0.5, 0.5, 0.52))
		_mat.set_shader_parameter("lit_colour", Color(0.82, 0.82, 0.83))
		_mat.set_shader_parameter("density", 0.6)
	CrashFx.light_from_place(_mat, self)
	return _mat


func _physics_process(_delta: float) -> void:
	if car == null or emitter == null:
		return
	var slide := float(car.get("slide_ratio")) if "slide_ratio" in car else 0.0
	var spd := float(car.get("speed")) if "speed" in car else 0.0
	var ground := int(car.get("wheels_on_ground")) if "wheels_on_ground" in car else 4
	var want := slide > SLIDE_FROM and spd > SPEED_FROM and ground >= 2
	if want:
		emitter.amount_ratio = clampf((slide - SLIDE_FROM) / 0.4, 0.25, 1.0)
	if want != on:
		on = want
		emitter.emitting = want
