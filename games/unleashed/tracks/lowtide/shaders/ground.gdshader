// Street level (ground): pavements, squares, lawns, yards, the tram bed.
// UV = map metres (x, y). COLOR: g = grime (low beside the barriers),
// b = kind: 0.15 paving, 0.35 tram bed (setts with grass in the joints and
// the cut where the rails were), 0.45 lawn, 0.55 yard concrete (oil
// stains), 0.65 rail ballast, 0.75 granite setts square; a = street light.
shader_type spatial;
render_mode cull_back;
#define LOWTIDE_HEAD
#include "res://games/unleashed/tracks/lowtide/shaders/common.gdshaderinc"

uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail_scale = 0.5;
uniform sampler2D setts_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D setts_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float setts_scale = 0.5;
uniform sampler2D concrete_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float concrete_scale = 0.476;
uniform sampler2D macro : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 grass : source_color = vec3(0.16, 0.2, 0.11);
uniform vec3 ballast : source_color = vec3(0.24, 0.22, 0.2);

void vertex() {
	COMMON_VERTEX
}

void fragment() {
	float fade = detail_fade_at(v_world, CAMERA_POSITION_WORLD);
	float kind = COLOR.b;
	vec4 m = texture(macro, v_world.xz / 60.0);
	vec4 m2 = texture(macro, v_world.xz / 9.0 + vec2(0.4, 0.2));
	vec3 col;
	vec3 nrm = vec3(0.5, 0.5, 1.0);
	float rough = 0.8;
	if (kind < 0.25) {
		vec2 duv = UV * detail_scale;
		col = texture(detail_albedo, duv).rgb * vec3(0.92, 0.9, 0.88);
		nrm = texture(detail_normal, duv).rgb;
	} else if (kind < 0.4) {
		vec2 suv = UV * setts_scale;
		col = texture(setts_albedo, suv).rgb * vec3(0.8, 0.8, 0.82);
		nrm = texture(setts_normal, suv).rgb;
		// grass in the joints (where the setts texture is darkest)
		float joint = smoothstep(0.22, 0.1, dot(col, vec3(0.333)));
		col = mix(col, grass * 1.2, joint * smoothstep(0.3, 0.7, m2.g));
		rough = 0.75;
	} else if (kind < 0.5) {
		col = grass * mix(0.7, 1.25, m.g) * mix(0.85, 1.1, m2.r);
		rough = 0.95;
	} else if (kind < 0.6) {
		col = texture(concrete_albedo, UV * concrete_scale).rgb * vec3(0.8, 0.79, 0.77);
		float oil = smoothstep(0.72, 0.8, m2.b) * smoothstep(0.5, 0.7, m.r);
		col *= 1.0 - 0.5 * oil;
		rough = mix(0.85, 0.35, oil);
	} else if (kind < 0.7) {
		float g = hash12(floor(UV * 18.0));
		col = ballast * mix(0.6, 1.3, g) * mix(0.8, 1.1, m.r);
		rough = 0.95;
	} else {
		vec2 suv = UV * setts_scale;
		col = texture(setts_albedo, suv).rgb * vec3(0.85, 0.83, 0.8);
		nrm = texture(setts_normal, suv).rgb;
		rough = 0.7;
	}
	col *= mix(1.0, mix(0.55, 0.85, m2.r), 1.0 - COLOR.g);
	col *= mix(0.88, 1.06, m.b);
	// damp patches on the hard surfaces
	float hard = (kind < 0.4 || (kind > 0.5 && kind < 0.6) || kind > 0.7) ? 1.0 : 0.0;
	float damp = smoothstep(0.7, 0.8, m.r) * hard;
	col *= mix(1.0, 0.7, damp);
	ALBEDO = col;
	ROUGHNESS = clamp(mix(rough, 0.2, damp), 0.12, 1.0);
	NORMAL_MAP = mix(vec3(0.5, 0.5, 1.0), nrm, fade);
	EMISSION = ALBEDO * lit_with_head(night_light(v_world, 0.0, COLOR.a, UV.x), v_world);
}
