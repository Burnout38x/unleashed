// Salt gravel in the traps. UV in metres.
shader_type spatial;
render_mode cull_back;
#include "res://games/unleashed/tracks/saltline/shaders/common.gdshaderinc"

uniform vec3 tint : source_color = vec3(0.6, 0.55, 0.5);
uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float detail_scale = 0.52632;   // 2048 px over its real 1.9 m: 1078 texels per metre

void vertex() {
	COMMON_VERTEX
}

void fragment() {
	COMMON_SUN(COLOR.r)
	float fade = detail_fade_at(v_world, CAMERA_POSITION_WORLD);
	vec2 duv = UV * detail_scale;
	vec3 d = texture(detail_albedo, duv).rgb;
	vec3 davg = textureLod(detail_albedo, vec2(0.5), 12.0).rgb;
	vec3 col = tint * mix(0.9, 1.05, texture(macro, v_world.xz / 60.0).r);
	col *= mix(vec3(1.0), d / max(davg, vec3(0.02)), 0.55 * fade);
	ALBEDO = col;
	ROUGHNESS = 0.92;
	NORMAL_MAP = mix(vec3(0.5, 0.5, 1.0), texture(detail_normal, duv).rgb, fade);
	AO = mix(1.0, COLOR.g, 0.9);
	AO_LIGHT_AFFECT = 0.0;
}
