// Painted lines as geometry with soft edges: UV.x runs 0..1 across the line,
// alpha falls off over a pixel or two at each edge (no hard, crawling edges).
// Wear: the paint sits on the asphalt, so the asphalt's own pores (sampled
// at its 1024 texels per metre) break through it, more where tyres run over
// it and broken up at large scale; tyre grime darkens it.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;
#include "res://games/unleashed/tracks/saltline/shaders/common.gdshaderinc"

uniform vec3 paint : source_color = vec3(0.9, 0.89, 0.86);
uniform sampler2D macro : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail_scale = 0.5;

void vertex() {
	COMMON_VERTEX
	vec4 vp = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	POSITION = PROJECTION_MATRIX * vec4(vp.xyz * 0.998, 1.0);
}

void fragment() {
	COMMON_SUN(COLOR.r)
	float fade = detail_fade_at(v_world, CAMERA_POSITION_WORLD);
	float u = UV.x;
	float w = max(fwidth(u), 1e-4);
	float edge = smoothstep(0.0, w * 1.6 + 0.04, u) * smoothstep(0.0, w * 1.6 + 0.04, 1.0 - u);
	vec4 m = texture(macro, v_world.xz / 11.0);
	vec4 m4 = texture(macro, v_world.xz / 3.3 + 0.17);
	float wear = mix(0.7, 1.0, m.a);
	// pores and chips: dark asphalt grains show through the paint near by
	vec3 a = texture(detail_albedo, v_world.xz * detail_scale).rgb;
	vec3 aavg = textureLod(detail_albedo, vec2(0.5), 12.0).rgb;
	float g = dot(a / max(aavg, vec3(0.02)), vec3(0.333));
	float worn = smoothstep(0.35, 0.75, m.b);
	float pores = smoothstep(0.55 + 0.3 * worn, 0.85 + 0.3 * worn, g);
	float keep = mix(1.0, mix(0.5, 1.0, pores), max(fade, 0.4));
	// thermoplastic paint: brighter and glossier than the asphalt, beaded,
	// with tyre grime in blotches and road dust settled in the pores
	vec3 col = TO_LIN(paint) * mix(0.8, 1.0, m.g) * mix(1.0, 0.82, worn);
	float grime = smoothstep(0.5, 0.85, m4.r) * 0.55 + smoothstep(0.6, 0.9, m.r) * 0.3;
	col = mix(col, col * vec3(0.32, 0.31, 0.3), grime);
	col = mix(col, col * vec3(0.86, 0.82, 0.76), (1.0 - pores) * 0.5);
	ALBEDO = TO_OUT(col);
	ROUGHNESS = mix(0.3, 0.5, max(worn, grime)) + 0.15 * (1.0 - pores);
	SPECULAR = 0.5;
	// a raised edge: about 3 mm of paint, its rim catching the low sun
	float rim = (1.0 - smoothstep(0.0, 0.12, u)) - (1.0 - smoothstep(0.0, 0.12, 1.0 - u));
	NORMAL_MAP = vec3(0.5 - 0.3 * rim * fade, 0.5, 1.0);
	ALPHA = edge * wear * keep;
}
