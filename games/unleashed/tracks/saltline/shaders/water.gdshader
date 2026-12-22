// The lagoon: calm, deep teal, reflective. Two slow wave normal layers that
// flatten with distance (no sparkle noise far away).
shader_type spatial;
render_mode cull_back;
#include "res://games/unleashed/tracks/saltline/shaders/common.gdshaderinc"

uniform vec3 deep : source_color = vec3(0.07, 0.17, 0.2);
uniform vec3 shallow : source_color = vec3(0.2, 0.32, 0.31);
uniform sampler2D waves : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float wave_scale = 26.0;
uniform float wave_far = 220.0;

void vertex() {
	COMMON_VERTEX
}

void fragment() {
	v_sun = 1.0;
	float dist = length(v_world - CAMERA_POSITION_WORLD);
	float fade = 1.0 - smoothstep(wave_far * 0.25, wave_far, dist);
	vec2 uv = v_world.xz / wave_scale;
	vec3 n1 = texture(waves, uv + TIME * vec2(0.006, 0.004)).rgb;
	vec3 n2 = texture(waves, uv * 0.43 - TIME * vec2(0.003, -0.005)).rgb;
	vec3 n = normalize((n1 + n2) - 1.0 + vec3(0.0, 0.0, 0.0));
	NORMAL_MAP = mix(vec3(0.5, 0.5, 1.0), (n1 + n2) * 0.5, 0.55 * fade + 0.08);
	float m = texture(macro, v_world.xz / 700.0).r;
	ALBEDO = mix(deep, shallow, m * 0.6);
	ROUGHNESS = mix(0.05, 0.12, fade);
	SPECULAR = 0.5;
	METALLIC = 0.0;
}
