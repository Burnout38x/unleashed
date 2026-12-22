shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// The wall behind the car: black with a wide soft glow of the level colour at car height.
uniform vec3 glow_colour : source_color = vec3(0.55, 0.6, 0.7);
uniform float glow = 0.2;
varying vec2 local;
void vertex() {
	local = VERTEX.xy;
}
void fragment() {
	vec2 p = vec2(local.x / 16.0, (local.y - 1.0) / 6.5);
	float g = exp(-dot(p, p) * 2.2);
	ALBEDO = glow_colour * g * glow;
	ALPHA = clamp(g * 0.9 + 0.0, 0.0, 1.0);
}
