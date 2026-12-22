// Corrugated sheds: the Poly Haven corrugated iron (2k), tinted. UV in
// metres; one repeat per 2.2 m, so 930 texels per metre and 62 mm ribs.
// Weathering: rust and dirt run down from fixings in vertical streaks,
// a band of splash dirt at the foot, the sheets vary a little in tone.
shader_type spatial;
render_mode cull_disabled;
#include "res://games/unleashed/tracks/saltline/shaders/common.gdshaderinc"

uniform vec3 tint : source_color = vec3(0.92, 0.9, 0.86);
uniform vec3 rust : source_color = vec3(0.42, 0.26, 0.16);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float metres_per_repeat = 2.2;

void vertex() {
	COMMON_VERTEX
}

void fragment() {
	COMMON_SUN(COLOR.r)
	float fade = detail_fade_at(v_world, CAMERA_POSITION_WORLD);
	vec2 uv = UV / metres_per_repeat;
	vec3 a = texture(albedo_tex, uv).rgb;
	vec3 avg = textureLod(albedo_tex, vec2(0.5), 12.0).rgb;
	vec3 col = tint * mix(vec3(0.62), a / max(avg, vec3(0.02)) * 0.62, fade * 0.8 + 0.2);
	// sheets about 0.9 m wide vary in tone
	float sheet = fract(sin(floor(UV.x / 0.9) * 12.9898 + floor(UV.y / 6.0) * 4.1) * 43758.5);
	col *= mix(0.93, 1.05, sheet);
	vec4 m = texture(macro, vec2(UV.x / 23.0, UV.y / 37.0));
	float run = texture(macro, vec2(UV.x * 0.9, UV.y * 0.02)).b;
	float streak = smoothstep(0.55, 0.85, run) * mix(0.2, 1.0, m.g);
	col = mix(col, rust * mix(0.8, 1.1, m.r), streak * 0.45);
	float foot = 1.0 - smoothstep(0.7, 1.6 + 0.6 * m.a, UV.y);
	col = mix(col, vec3(0.42, 0.38, 0.33), foot * 0.5);
	ALBEDO = col;
	ROUGHNESS = mix(0.5, 0.8, max(streak, foot));
	METALLIC = mix(0.6, 0.2, max(streak, foot));
	NORMAL_MAP = texture(normal_tex, uv).rgb;
	NORMAL_MAP_DEPTH = 1.0;
	AO = mix(1.0, COLOR.g, 0.9);
	AO_LIGHT_AFFECT = 0.0;
}
