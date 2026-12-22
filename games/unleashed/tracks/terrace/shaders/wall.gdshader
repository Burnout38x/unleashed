// Barriers and structures (wall_concrete). UV: x = metres along, y = metres
// up the profile. COLOR.b picks the finish:
//   0.05 bare precast concrete (4 m units with joints)
//   0.15 red and white painted units (corners)
//   0.25 navy and white (pit and grid)
//   0.35 plain structure concrete (deck, retaining walls, arches)
//   0.45 quay and lock stone (blocks)
//   0.55 underpass wall (white lower band, black and yellow stripe, drips)
//   0.65 deck parapet
//   0.95 top and back, unpainted
// COLOR.a = street light weight; 0 under the underpass roof (LED strips).
shader_type spatial;
render_mode cull_back;
#define LOWTIDE_HEAD
#include "res://games/unleashed/tracks/terrace/shaders/common.gdshaderinc"

uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail_scale = 0.476;
uniform sampler2D macro : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 concrete : source_color = vec3(0.4, 0.39, 0.37);
uniform vec3 red : source_color = vec3(0.6, 0.1, 0.08);
uniform vec3 white : source_color = vec3(0.66, 0.65, 0.62);
uniform vec3 navy : source_color = vec3(0.09, 0.12, 0.2);
uniform vec3 stone : source_color = vec3(0.5, 0.46, 0.4);
uniform vec3 yellow : source_color = vec3(0.75, 0.6, 0.08);

void vertex() {
	COMMON_VERTEX
}

void fragment() {
	float fade = detail_fade_at(v_world, CAMERA_POSITION_WORLD);
	float kind = COLOR.b;
	vec2 duv = UV * detail_scale;
	vec3 savg = textureLod(detail_albedo, vec2(0.5), 12.0).rgb;
	vec3 grain = texture(detail_albedo, duv).rgb / max(savg, vec3(0.02));
	vec4 m = texture(macro, v_world.xz / 37.0 + v_world.yy / 11.0);
	vec4 m2 = texture(macro, vec2(UV.x / 5.0, UV.y / 3.0));
	vec3 col = concrete * mix(0.85, 1.08, m.r);
	float u4 = fract(UV.x / 4.0);
	float fwu = max(fwidth(UV.x / 4.0), 1e-4);
	float joint = 1.0 - smoothstep(0.0, 2.0 * fwu + 0.004, min(u4, 1.0 - u4));
	float rough = 0.85;
	if (kind < 0.1) {
		col *= 1.0 - 0.45 * joint;
	} else if (kind < 0.2) {
		float rw = step(0.5, fract(UV.x / 4.0));
		col = mix(red, white, rw) * mix(0.85, 1.0, m.g);
		col *= 1.0 - 0.45 * joint;
		rough = 0.6;
	} else if (kind < 0.3) {
		float rw = step(0.5, fract(UV.x / 4.0));
		col = mix(navy, white, rw) * mix(0.85, 1.0, m.g);
		col *= 1.0 - 0.45 * joint;
		rough = 0.6;
	} else if (kind < 0.4) {
		// cast in place: board marks every 0.3 m up, lift joints every 1.5 m
		float lift = 1.0 - smoothstep(0.0, 0.03, abs(fract(UV.y / 1.5) - 0.5) * 2.0 - 0.96);
		col *= (1.0 - 0.06 * step(0.5, fract(UV.y / 0.3))) * (1.0 - 0.3 * lift);
		col *= mix(0.8, 1.0, m2.r);
	} else if (kind < 0.5) {
		// coursed stone: 0.45 m courses, 0.9 m blocks offset each course
		float course = floor(UV.y / 0.45);
		float bu = fract(UV.x / 0.9 + course * 0.5);
		float bv = fract(UV.y / 0.45);
		float mortar = 1.0 - smoothstep(0.0, 0.04, min(min(bu, 1.0 - bu) * 0.9, min(bv, 1.0 - bv) * 0.45));
		float tone = hash12(vec2(floor(UV.x / 0.9 + course * 0.5), course));
		col = stone * mix(0.8, 1.1, tone) * (1.0 - 0.5 * mortar);
		// tide line: green and dark below the high water mark
		float wet = smoothstep(1.2, 0.6, v_world.y);
		col = mix(col, col * vec3(0.45, 0.5, 0.42), wet);
		rough = mix(0.8, 0.3, wet);
	} else if (kind < 0.6) {
		// underpass: white band to 2.4 m, a black and yellow stripe, grey above
		float band = step(UV.y, 2.4);
		float stripe = step(2.4, UV.y) * step(UV.y, 2.75);
		float chev = step(0.5, fract((UV.x + UV.y) / 0.6));
		col = mix(concrete * 0.75, white * 0.92, band);
		col = mix(col, mix(vec3(0.03), yellow, chev), stripe);
		// drip stains running down from the roof
		float drip = smoothstep(0.55, 0.8, texture(macro, vec2(UV.x / 3.0, UV.y / 40.0)).g) * smoothstep(0.0, 3.0, UV.y);
		col *= 1.0 - 0.35 * drip;
		rough = 0.6;
	} else if (kind < 0.7) {
		col *= 0.95 * (1.0 - 0.35 * joint);
	} else {
		col *= 0.82;
	}
	col *= mix(vec3(1.0), grain, 0.55 * fade);
	// grime: road spray on the lower 0.5 m and dirt along the top
	col *= 1.0 - 0.3 * smoothstep(0.6, 0.0, UV.y) * m.b;
	if (kind < 0.35) {
		// tyre scuffs: black rubber smears at wheel height where cars touched
		float sc = texture(macro, vec2(UV.x / 2.3, 0.37)).r * texture(macro, vec2(UV.x / 0.7, UV.y / 0.3)).g;
		float scuff = smoothstep(0.42, 0.6, sc) * smoothstep(0.05, 0.2, UV.y) * smoothstep(0.75, 0.4, UV.y);
		col = mix(col, vec3(0.03), scuff * 0.75);
		rough = mix(rough, 0.5, scuff);
		// paint chipped back to concrete at the unit corners, rust from the lifting eyes
		float chip = joint * smoothstep(0.55, 0.75, m2.b);
		col = mix(col, concrete * 0.8, chip * step(0.1, kind));
		float rust = smoothstep(0.6, 0.85, texture(macro, vec2(UV.x / 1.1, UV.y / 6.0)).r) * step(0.85, fract(UV.x / 4.0 + 0.06)) * step(0.4, UV.y);
		col = mix(col, col * vec3(0.75, 0.55, 0.4), rust * 0.6);
		// rain streaks down the faces
		float streak = smoothstep(0.55, 0.85, texture(macro, vec2(UV.x * 0.8, UV.y * 0.05)).b);
		col *= 1.0 - 0.2 * streak;
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	NORMAL_MAP = mix(vec3(0.5, 0.5, 1.0), texture(detail_normal, duv).rgb, fade);
	NORMAL_MAP_DEPTH = 0.7;
	EMISSION = ALBEDO * (night_light(v_world, max(UV.y, 0.0), COLOR.a, UV.x) + head_beam(v_world) * 0.6);
}
