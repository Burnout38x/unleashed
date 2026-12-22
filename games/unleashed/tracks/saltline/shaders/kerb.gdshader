// Kerbs: red and white blocks, 1.5 m each, edges anti-aliased with fwidth.
// UV: x = 0..1 across the kerb, y = metres along the lap. The geometry has
// the real profile (a rounded lip rising 5 cm). Wear: tyre rubber scuffed on
// the inner half in streaks along the lap, paint chipped to the concrete
// where the grain is deepest, dust in the outer edge, darker joints between
// blocks.
shader_type spatial;
render_mode cull_back;
#include "res://games/unleashed/tracks/saltline/shaders/common.gdshaderinc"

uniform vec3 red : source_color = vec3(0.72, 0.1, 0.08);
uniform vec3 white : source_color = vec3(0.86, 0.85, 0.82);
uniform vec3 concrete : source_color = vec3(0.5, 0.48, 0.45);
uniform float block = 1.5;
uniform sampler2D macro : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail_scale = 0.476;

void vertex() {
	COMMON_VERTEX
}

void fragment() {
	COMMON_SUN(COLOR.r)
	float fade = detail_fade_at(v_world, CAMERA_POSITION_WORLD);
	float aa = max(fwidth(UV.y), 1e-4);
	float p = fract(UV.y / (2.0 * block));
	float w = max(fwidth(UV.y / (2.0 * block)), 1e-4) * 1.5;
	float s = smoothstep(0.5 - w, 0.5 + w, p) - smoothstep(1.0 - w, 1.0 + w, p) + (1.0 - smoothstep(-w, w, p));
	s = clamp(s, 0.0, 1.0);
	float blk = floor(UV.y / block);
	float bh = fract(sin(blk * 91.7 + 3.1) * 43758.5453);
	// each block repainted at a different time: a little different shade
	vec3 col = mix(TO_LIN(white) * mix(0.9, 1.02, bh), TO_LIN(red) * mix(0.82, 1.06, bh), s);
	vec4 m = texture(macro, v_world.xz / 23.0);
	vec4 m2 = texture(macro, vec2(UV.x * 0.7, UV.y / 5.3));
	// concrete grain at 1024 texels per metre, and chips where it is deepest
	vec2 duv = v_world.xz * detail_scale;
	vec3 d = TO_LIN(texture(detail_albedo, duv).rgb) / max(TO_LIN(textureLod(detail_albedo, vec2(0.5), 12.0).rgb), vec3(0.02));
	float g = dot(d, vec3(0.333));
	float chips = 1.0 - smoothstep(0.5, 0.72, g + 0.45 * m.r - 0.1 * m2.g);
	chips = max(chips, (1.0 - smoothstep(0.03, 0.09, abs(fract(UV.y / block + 0.5) - 0.5) * block)) * step(0.45, m2.r));
	col = mix(col, TO_LIN(concrete) * d, chips * 0.85);
	col *= mix(vec3(1.0), d, 0.3);
	// joints between the 1.5 m blocks
	float j = abs(fract(UV.y / block + 0.5) - 0.5) * block;
	col *= mix(0.45, 1.0, smoothstep(0.006, 0.012 + aa, j));
	// tyre rubber: black streaks along the lap on the inner half, heavier
	// where cars ride over the lip, and a grey film of rubber dust
	float streak = texture(macro, vec2(UV.x * 1.7, UV.y / 9.0)).b;
	float streak2 = texture(macro, vec2(UV.x * 3.1 + 0.4, UV.y / 3.7)).r;
	float rub = smoothstep(0.42, 0.72, streak * 0.7 + streak2 * 0.3) * (1.0 - smoothstep(0.45, 0.85, UV.x)) * mix(0.55, 1.0, m.g);
	col *= 1.0 - 0.75 * rub;
	col = mix(col, vec3(0.05, 0.048, 0.046), 0.25 * (1.0 - smoothstep(0.0, 0.5, UV.x)) * m.b);
	// dirt in the gutter where kerb meets road, and dust drifted on the outer edge
	float gutter = 1.0 - smoothstep(0.0, 0.07 + aa, UV.x);
	col = mix(col, vec3(0.06, 0.055, 0.05), gutter * 0.7);
	float outer = smoothstep(0.72, 1.0, UV.x + (m2.a - 0.5) * 0.2);
	col = mix(col, TO_LIN(vec3(0.66, 0.61, 0.54)) * mix(vec3(1.0), d, 0.4), outer * 0.6);
	col *= mix(0.86, 1.0, m.b);
	ALBEDO = TO_OUT(col);
	ROUGHNESS = clamp(mix(mix(0.38, 0.55, m.g), 0.85, max(chips, outer)) - 0.12 * rub + 0.2 * gutter, 0.2, 1.0);
	SPECULAR = 0.5;
	NORMAL_MAP = mix(vec3(0.5, 0.5, 1.0), texture(detail_normal, duv).rgb, mix(0.25, 0.8, max(chips, outer)) * fade);
	AO = mix(1.0, COLOR.g, 0.9) * mix(1.0, 0.6, gutter);
	AO_LIGHT_AFFECT = 0.0;
}
