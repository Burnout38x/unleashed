// Painted markings (road_paint): the start line, grid boxes, crossings and
// stop lines, a few millimetres above the road. COLOR.r: 0 = fresh white
// (race paint), 0.5 = an old street marking worn patchy by traffic.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;
#define LOWTIDE_HEAD
#include "res://games/unleashed/tracks/terrace/shaders/common.gdshaderinc"

uniform vec3 paint_colour : source_color = vec3(0.8, 0.79, 0.75);
uniform sampler2D macro : hint_default_white, filter_linear_mipmap, repeat_enable;

void vertex() {
	COMMON_VERTEX
}

void fragment() {
	vec4 m = texture(macro, v_world.xz / 6.0);
	vec4 m2 = texture(macro, v_world.xz / 1.7 + vec2(0.3, 0.6));
	float worn = COLOR.r;
	float a = 0.95 - worn * smoothstep(0.35, 0.75, m.r * 0.6 + m2.g * 0.6);
	// soft edges on the quad's border
	vec2 e = min(UV, 1.0 - UV);
	vec2 fw = max(fwidth(UV), vec2(1e-4));
	a *= smoothstep(0.0, 1.5 * fw.x, e.x) * smoothstep(0.0, 1.5 * fw.y, e.y);
	ALBEDO = paint_colour * mix(0.85, 1.0, m2.b);
	ALPHA = clamp(a, 0.0, 1.0);
	ROUGHNESS = 0.7;
	EMISSION = ALBEDO * lit_with_head(night_light(v_world, 0.0, COLOR.a, 0.0), v_world) * 1.15;
}
