// Cabin displays (S12): a dim interface drawn in code (a speed arc, a charge
// bar, a few thin rules), no text. UV covers the screen face 0..1.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 ink : source_color = vec4(0.86, 0.92, 0.94, 1.0);
uniform vec4 accent : source_color = vec4(0.16, 0.78, 0.74, 1.0);
uniform float glow = 0.9;
// Third detail pass: 0 the screen is off (black glass, reflections only), 1 on.
// cars/car_look.gd set_lights() turns it on with lights_on (look data "light_states").
uniform float power : hint_range(0.0, 1.0) = 1.0;

#include "res://games/unleashed/materials/car/car_env.gdshaderinc"

void fragment() {
	vec2 p = UV;
	float aspect = 2.4;
	vec2 q = vec2((p.x - 0.32) * aspect, p.y - 0.5);
	float r = length(q);
	float ang = atan(q.y, q.x);
	float arc = smoothstep(0.012, 0.0, abs(r - 0.34)) * step(-2.4, ang) * step(ang, 2.4);
	float fill = smoothstep(0.03, 0.0, abs(r - 0.34)) * step(-2.4, ang) * step(ang, 0.4) * 0.6;
	float ticks = smoothstep(0.004, 0.0, abs(fract((ang + 2.4) / 0.4) - 0.5) * 0.4 - 0.19) * step(abs(r - 0.29), 0.025) * step(-2.4, ang) * step(ang, 2.4);
	float bar = step(0.66, p.x) * step(p.x, 0.66 + 0.26 * 0.7) * step(abs(p.y - 0.28), 0.03);
	float bar_frame = (step(0.655, p.x) * step(p.x, 0.925) * step(abs(p.y - 0.28), 0.04)) - step(0.66, p.x) * step(p.x, 0.92) * step(abs(p.y - 0.28), 0.035);
	float rules = step(0.66, p.x) * step(p.x, 0.92) * (step(abs(p.y - 0.55), 0.004) + step(abs(p.y - 0.68), 0.004) * 0.6 + step(abs(p.y - 0.78), 0.004) * 0.4);
	// on: a route strip with the car's dot and a row of status marks along the bottom
	float route = smoothstep(0.006, 0.0, abs(p.y - (0.16 + 0.05 * sin(p.x * 9.0)))) * step(0.08, p.x) * step(p.x, 0.55);
	float dotc = smoothstep(0.018, 0.012, length(vec2((p.x - 0.30) * aspect, p.y - (0.16 + 0.05 * sin(0.30 * 9.0)))));
	float marks = step(0.66, p.x) * step(p.x, 0.92) * step(abs(p.y - 0.12), 0.018) * step(0.5, fract((p.x - 0.66) * 30.0));
	float vign = smoothstep(0.0, 0.06, p.x) * smoothstep(1.0, 0.94, p.x) * smoothstep(0.0, 0.08, p.y) * smoothstep(1.0, 0.92, p.y);
	vec3 col = vec3(0.004, 0.006, 0.008) + ink.rgb * (arc + ticks * 0.6 + rules * 0.5 + max(bar_frame, 0.0) * 0.5 + route * 0.4 + marks * 0.5) + accent.rgb * (fill + bar + dotc);
	col *= vign;
	ALBEDO = vec3(0.004);
	ROUGHNESS = 0.06;
	SPECULAR = 0.5;
	EMISSION = phone_out(col * glow * power);
}
