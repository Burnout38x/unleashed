// Kerbs (road_kerb): bolted race kerbs. UV: x = fraction across (0 at the
// road edge, 1 at the gutter side), y = metres along the lap.
// Red and white blocks 1 m long, concrete grain, tyre rubber and grime.
shader_type spatial;
render_mode cull_back;
#define LOWTIDE_HEAD
#include "res://games/unleashed/tracks/lowtide/shaders/common.gdshaderinc"

uniform vec3 red : source_color = vec3(0.5, 0.1, 0.075);
uniform vec3 white : source_color = vec3(0.6, 0.59, 0.56);
uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail_scale = 0.476;
uniform sampler2D macro : hint_default_white, filter_linear_mipmap, repeat_enable;

void vertex() {
	COMMON_VERTEX
}

void fragment() {
	float fade = detail_fade_at(v_world, CAMERA_POSITION_WORLD);
	float k = fract(UV.y / 2.0);
	float fw = max(fwidth(UV.y / 2.0), 1e-4);
	float w = smoothstep(0.5 - fw, 0.5 + fw, k) - smoothstep(1.0 - fw, 1.0, k);
	vec3 col = mix(red, white, w);
	vec2 duv = vec2(UV.x * 1.0, UV.y) * detail_scale;
	vec3 savg = textureLod(detail_albedo, vec2(0.5), 12.0).rgb;
	col *= mix(vec3(1.0), texture(detail_albedo, duv).rgb / max(savg, vec3(0.02)), 0.5 * fade);
	vec4 m = texture(macro, v_world.xz / 17.0);
	// rubber on the inner edge where cars ride it, grime on the outer
	col *= 1.0 - 0.45 * smoothstep(0.55, 0.0, UV.x) * m.g;
	col *= 1.0 - 0.3 * smoothstep(0.6, 1.0, UV.x) * m.r;
	// a joint between blocks
	float joint = 1.0 - smoothstep(0.0, 0.02, min(k, 1.0 - k) * 2.0 - 0.005);
	col *= 1.0 - 0.4 * joint;
	// paint worn to the concrete in patches, black streaks of tyre slide across
	vec4 m2 = texture(macro, v_world.xz / 3.1 + vec2(0.37, 0.61));
	col = mix(col, col * vec3(0.62, 0.62, 0.62) + vec3(0.06), smoothstep(0.55, 0.85, m2.b) * 0.5);
	float slide = smoothstep(0.5, 0.8, m2.g) * smoothstep(0.9, 0.1, UV.x);
	col = mix(col, vec3(0.05), slide * 0.4);
	// wet: paint holds water in a thin film
	float wet = smoothstep(0.35, 0.7, m.b + 0.2);
	col *= mix(1.0, 0.82, wet);
	ALBEDO = col;
	ROUGHNESS = mix(0.5, 0.14, wet);
	NORMAL_MAP = mix(vec3(0.5, 0.5, 1.0), texture(detail_normal, duv).rgb, fade);
	EMISSION = ALBEDO * lit_with_head(night_light(v_world, 0.0, COLOR.a, UV.y), v_world);
}
