extends RefCounted
## How gadgets look: shaded meshes in the game's own colours (style/tokens.gd:
## white, ember, teal and the near black), built in code, no pictures to ship.
## Ember marks a threat or a cost, teal marks boost, ion and a live state, white
## is neutral, so a driver reads a gadget's job at a glance.
##
## Two switches shape every effect:
##   level()  from the Effects setting (gfx_effects): 0 low, 1 medium, 2 high.
##            Low: no particles, plain rings and fewer segments. Medium: a few
##            particles. High: the full burst and sparkle.
##   calm()   the Reduce motion setting (and the launcher's): nothing spins,
##            bobs, scrolls, flickers or expands; a ring shows at full size and
##            fades, a shimmer holds still. Information stays: the same shapes,
##            the same colours, the same timing of appearing and leaving.
##
## Alpha blended only (the phone renderer darkens a whole rectangle under
## multiply). Nothing here casts a shadow.

const T := preload("res://games/unleashed/style/tokens.gd")
const Glass := preload("res://games/unleashed/ui/hud/glass.gd")
const SETTINGS := "res://games/unleashed/settings/settings.gd"

## Tests and the demo may force a tier (0, 1 or 2) or calm (0 off, 1 on); -1 reads the settings.
static var force_level := -1
static var force_calm := -1

const WHITE := T.WHITE
const EMBER := T.EMBER
const TEAL := T.TEAL
const DARK := T.NEAR_BLACK

const FROST := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 core : source_color = vec4(1.0);
uniform vec4 rim : source_color = vec4(0.1, 0.9, 0.8, 1.0);
uniform float fade = 1.0;
uniform float motion = 1.0;
uniform float seed = 0.0;
float hash(vec2 p) { return fract(sin(dot(p, vec2(41.3, 289.1)) + seed) * 43758.5453); }
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = atan(p.y, p.x);
	float wobble = 0.5 + 0.5 * sin(a * 7.0 + seed * 3.0) * sin(a * 3.0 - seed);
	float edge = 1.0 - 0.09 * wobble;
	float shape = smoothstep(edge, edge - 0.14, r);
	// Cracks run out from the middle and fork once.
	float crack_a = abs(sin(a * 6.0 + sin(r * 7.0 + seed) * 0.5));
	float crack_b = abs(sin(a * 13.0 - sin(r * 11.0) * 0.4 + seed));
	float cracks = (1.0 - smoothstep(0.0, 0.06 + 0.1 * r, crack_a)) * smoothstep(0.08, 0.3, r) * smoothstep(0.95, 0.45, r);
	cracks += (1.0 - smoothstep(0.0, 0.07, crack_b)) * smoothstep(0.4, 0.55, r) * smoothstep(0.95, 0.6, r) * 0.7;
	float ring = smoothstep(0.07, 0.0, abs(r - edge + 0.07));
	float inner = smoothstep(0.05, 0.0, abs(r - 0.5 + 0.04 * wobble)) * 0.5;
	vec2 cell = floor(p * 9.0);
	vec2 fc = fract(p * 9.0) - 0.5;
	float on = step(0.9, hash(cell));
	float blink = 0.55 + 0.45 * sin(TIME * 5.0 * motion + hash(cell + 3.0) * 6.28);
	float spark = on * blink * smoothstep(0.22, 0.0, length(fc - (vec2(hash(cell + 1.0), hash(cell + 2.0)) - 0.5) * 0.4));
	vec3 col = mix(core.rgb, rim.rgb, smoothstep(0.1, 0.95, r));
	col = mix(col, vec3(1.0), clamp(cracks * 0.85 + spark + inner + ring * 0.5, 0.0, 1.0));
	float alpha = shape * (0.42 + 0.2 * (1.0 - r)) + cracks * 0.5 * shape + ring * 0.7 + inner * shape + spark * shape;
	ALBEDO = col;
	ALPHA = clamp(alpha, 0.0, 1.0) * fade;
}
"""

const RING := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 tint : source_color = vec4(1.0);
uniform float radius = 1.0;
uniform float width = 0.1;
uniform float fade = 1.0;
uniform float fill = 0.0;
uniform float spokes = 0.0;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = atan(p.y, p.x);
	float band = smoothstep(width, 0.0, abs(r - radius));
	float inner = smoothstep(radius, 0.0, r) * fill;
	float sp = spokes > 0.5 ? smoothstep(0.55, 1.0, abs(sin(a * spokes))) * smoothstep(radius - 0.35, radius, r) * smoothstep(radius + width * 2.0, radius, r) : 0.0;
	float alpha = clamp(band + inner + sp * 0.6, 0.0, 1.0) * step(r, 1.0);
	ALBEDO = mix(tint.rgb, vec3(1.0), band * 0.4);
	ALPHA = alpha * fade * tint.a;
}
"""

const HOLO := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 tint : source_color = vec4(0.1, 0.9, 0.8, 1.0);
uniform float fade = 1.0;
uniform float motion = 1.0;
uniform float body = 0.12;
uniform float grid = 0.0;
uniform vec2 cells = vec2(10.0, 5.0);
varying vec3 wpos;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
float lattice(vec2 p, float w) {
	float d1 = abs(fract(p.y) - 0.5);
	float d2 = abs(fract(p.x * 0.866 + p.y * 0.5) - 0.5);
	float d3 = abs(fract(p.x * 0.866 - p.y * 0.5) - 0.5);
	return 1.0 - smoothstep(0.0, w, min(d1, min(d2, d3)));
}
void fragment() {
	float fres = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.0);
	float scan = 0.5 + 0.5 * sin(wpos.y * 24.0 - TIME * 5.0 * motion);
	float shimmer = fres * (0.65 + 0.35 * scan);
	float g = grid > 0.5 ? lattice(UV * cells, 0.09) : 0.0;
	ALBEDO = mix(tint.rgb, vec3(1.0), fres * 0.5 + g * 0.55);
	ALPHA = clamp(body + shimmer * 0.8 + g * 0.8, 0.0, 1.0) * fade;
}
"""

const BEAM := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 tint : source_color = vec4(0.1, 0.9, 0.8, 1.0);
uniform float fade = 1.0;
uniform float motion = 1.0;
uniform float length_m = 10.0;
void fragment() {
	float core = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 0.5);
	float dash = step(0.38, fract(UV.y * length_m * 0.45 - TIME * 3.0 * motion));
	float a = (0.35 + 0.65 * dash) * (1.0 - core * 0.45);
	ALBEDO = mix(tint.rgb, vec3(1.0), dash * 0.5) * fade;
	ALPHA = a * fade;
}
"""

const DOT := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 tint : source_color = vec4(1.0);
void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0), vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0), vec4(0.0, 0.0, 0.0, 1.0));
}
void fragment() {
	float d = length(UV * 2.0 - 1.0);
	float a = smoothstep(1.0, 0.0, d);
	ALBEDO = tint.rgb * COLOR.rgb;
	ALPHA = a * a * COLOR.a;
}
"""

const GLOW := """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, shadows_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.42, 0.1, 1.0);
uniform float pulse = 1.0;
uniform float fade = 1.0;
void fragment() {
	float fres = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 1.6);
	ALBEDO = mix(tint.rgb, vec3(1.0), fres * 0.35) * pulse;
	ALPHA = fade;
}
"""

static var _shaders := {}


# --- The two switches ------------------------------------------------------------

## 0 low, 1 medium, 2 high (the Effects setting).
static func level() -> int:
	if force_level >= 0:
		return force_level
	if ResourceLoader.exists(SETTINGS):
		var s: Script = load(SETTINGS)
		var v: Variant = s.call("get_value", "gfx_effects")
		if v is String:
			return {"low": 0, "medium": 1, "high": 2}.get(v, 2)
	return 2


## True when nothing should spin, bob, scroll, flicker or expand.
static func calm() -> bool:
	if force_calm >= 0:
		return force_calm == 1
	return Glass.reduce_motion()


## Shader time multiplier: 0 when calm.
static func motion() -> float:
	return 0.0 if calm() else 1.0


## Segments for a round shape on this tier.
static func segs(full: int = 32) -> int:
	return [full / 3, full / 2, full][level()]


# --- Materials -------------------------------------------------------------------

static func _shader(code: String) -> Shader:
	if not _shaders.has(code):
		var s := Shader.new()
		s.code = code
		_shaders[code] = s
	return _shaders[code]


static func _mat(code: String, params: Dictionary, priority: int = 0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader(code)
	m.render_priority = priority
	for k: String in params:
		m.set_shader_parameter(k, params[k])
	return m


static func frost(seed_value: float = 0.0) -> ShaderMaterial:
	return _mat(FROST, {"core": Color(WHITE, 1.0), "rim": TEAL, "fade": 1.0, "motion": motion(), "seed": seed_value}, -1)


static func ring(tint: Color, width: float = 0.08, spokes: float = 0.0, fill: float = 0.0) -> ShaderMaterial:
	return _mat(RING, {"tint": tint, "radius": 0.9, "width": width, "fade": 1.0, "fill": fill, "spokes": spokes}, 1)


static func holo(tint: Color, body: float = 0.12, grid: bool = false, cells: Vector2 = Vector2(10.0, 5.0)) -> ShaderMaterial:
	return _mat(HOLO, {"tint": tint, "fade": 1.0, "motion": motion(), "body": body, "grid": 1.0 if grid else 0.0, "cells": cells}, 2)


static func beam(tint: Color, length_m: float) -> ShaderMaterial:
	return _mat(BEAM, {"tint": tint, "fade": 1.0, "motion": motion(), "length_m": length_m}, 2)


static func glow(tint: Color) -> ShaderMaterial:
	return _mat(GLOW, {"tint": tint, "pulse": 1.0, "fade": 1.0})


# --- Meshes ------------------------------------------------------------------------

## A flat square facing up, UV 0 to 1: size across (m).
static func plane(size: float) -> PlaneMesh:
	var p := PlaneMesh.new()
	p.size = Vector2(size, size)
	return p


## A shape of revolution about Y from a profile of (radius, height) points.
static func lathe(profile: Array, sides: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in profile.size() - 1:
		var a: Vector2 = profile[i]
		var b: Vector2 = profile[i + 1]
		for k in sides:
			var t0 := TAU * k / sides
			var t1 := TAU * (k + 1) / sides
			var p00 := Vector3(cos(t0) * a.x, a.y, sin(t0) * a.x)
			var p10 := Vector3(cos(t1) * a.x, a.y, sin(t1) * a.x)
			var p01 := Vector3(cos(t0) * b.x, b.y, sin(t0) * b.x)
			var p11 := Vector3(cos(t1) * b.x, b.y, sin(t1) * b.x)
			var u0 := float(k) / sides
			var u1 := float(k + 1) / sides
			var v0 := float(i) / (profile.size() - 1)
			var v1 := float(i + 1) / (profile.size() - 1)
			st.set_uv(Vector2(u0, v0)); st.add_vertex(p00)
			st.set_uv(Vector2(u1, v0)); st.add_vertex(p10)
			st.set_uv(Vector2(u0, v1)); st.add_vertex(p01)
			st.set_uv(Vector2(u1, v0)); st.add_vertex(p10)
			st.set_uv(Vector2(u1, v1)); st.add_vertex(p11)
			st.set_uv(Vector2(u0, v1)); st.add_vertex(p01)
	st.generate_normals()
	return st.commit()


## A six sided canister: a hexagonal prism with a chamfered top and bottom.
static func hex_prism(radius: float, height: float) -> ArrayMesh:
	var h := height * 0.5
	var c := radius * 0.78
	return lathe([Vector2(0.001, -h), Vector2(c, -h), Vector2(radius, -h * 0.78), Vector2(radius, h * 0.78), Vector2(c, h), Vector2(0.001, h)], 6)


## The mine: a low puck with a raised rim and a dome.
static func puck(radius: float) -> ArrayMesh:
	var s := segs(28)
	return lathe([Vector2(0.001, 0.0), Vector2(radius, 0.0), Vector2(radius * 1.02, 0.08), Vector2(radius * 0.92, 0.17),
			Vector2(radius * 0.7, 0.2), Vector2(radius * 0.55, 0.3), Vector2(radius * 0.3, 0.36), Vector2(0.001, 0.38)], s)


## A plain car body for a copy of a car that has no meshes to copy (headless, dummies):
## a low wedge, its side profile pulled across the width with a narrower cabin.
static func wedge_car() -> ArrayMesh:
	var prof: Array = [Vector2(-2.1, 0.22), Vector2(-2.05, 0.62), Vector2(-1.3, 0.78), Vector2(-0.55, 1.18), Vector2(0.55, 1.2),
			Vector2(1.35, 0.8), Vector2(2.1, 0.62), Vector2(2.1, 0.22)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := prof.size()
	var half := 0.95
	for i in n:
		var a: Vector2 = prof[i]
		var b: Vector2 = prof[(i + 1) % n]
		var wa: float = half * (0.72 if a.y > 1.0 else 1.0)
		var wb: float = half * (0.72 if b.y > 1.0 else 1.0)
		var pa_l := Vector3(-wa, a.y, a.x)
		var pa_r := Vector3(wa, a.y, a.x)
		var pb_l := Vector3(-wb, b.y, b.x)
		var pb_r := Vector3(wb, b.y, b.x)
		for v: Vector3 in [pa_l, pb_l, pa_r, pb_l, pb_r, pa_r]:
			st.add_vertex(v)
	var centre := Vector3.ZERO
	for p: Vector2 in prof:
		centre += Vector3(0.0, p.y, p.x)
	centre /= n
	for side in [-1.0, 1.0]:
		for i in n:
			var a: Vector2 = prof[i]
			var b: Vector2 = prof[(i + 1) % n]
			var wa: float = half * (0.72 if a.y > 1.0 else 1.0) * side
			var wb: float = half * (0.72 if b.y > 1.0 else 1.0) * side
			var c := Vector3(half * side, centre.y, centre.z)
			if side < 0.0:
				for v: Vector3 in [c, Vector3(wa, a.y, a.x), Vector3(wb, b.y, b.x)]:
					st.add_vertex(v)
			else:
				for v: Vector3 in [c, Vector3(wb, b.y, b.x), Vector3(wa, a.y, a.x)]:
					st.add_vertex(v)
	st.generate_normals()
	return st.commit()


static func cylinder(radius: float, length: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = length
	c.radial_segments = 6
	c.rings = 1
	c.cap_top = false
	c.cap_bottom = false
	return c


static func sphere(radius: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = radius
	s.height = radius * 2.0
	s.radial_segments = segs(24)
	s.rings = segs(12)
	return s


## A mesh node with a material and no shadow.
static func mesh_node(mesh: Mesh, material: Material, pos: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = material
	m.position = pos
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return m


# --- Particles -----------------------------------------------------------------------

## A one shot burst of soft dots (nothing on Low, half on Medium, none when calm).
static func burst(parent: Node, pos: Vector3, colour: Color, count: int, speed: float, life: float, up: float = 1.0) -> void:
	if level() == 0 or calm() or not parent.is_inside_tree():
		return
	var n := count if level() == 2 else count / 2
	if n <= 0:
		return
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = n
	p.lifetime = life
	p.explosiveness = 0.95
	p.direction = Vector3.UP
	p.spread = 70.0
	p.initial_velocity_min = speed * 0.5
	p.initial_velocity_max = speed
	p.gravity = Vector3(0.0, -speed * up, 0.0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.2
	p.color = Color(1, 1, 1, 1)
	var quad := QuadMesh.new()
	quad.size = Vector2(0.28, 0.28)
	p.mesh = quad
	var m := _mat(DOT, {"tint": colour})
	p.material_override = m
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	p.finished.connect(p.queue_free)
