// Layered car paint shared by every roster car (S12).
// Base colour (a parameter, so paints change it), a darker tone low on the body,
// a clear coat with sharp reflections and a faint orange peel, a metallic flake
// layer that only exists at near detail, and per car maps in the body's UV
// layout: occlusion, a normal map (panel gaps and fine lines) and rough_metal
// (R roughness added, G metal taken away, B dust).
// Works on Forward+ and gl_compatibility: no screen textures, no instance
// uniforms, flake and orange peel are procedural (no texture), every map is optional.
// Third detail pass: a true metallic paint. The base layer carries the colour
// and a flop (brighter and cleaner facing you, deeper and darker at grazing
// angles); the flakes are tiny tilted mirrors that sparkle in the sun and
// shimmer as the view moves, finer and fainter with distance; the clear coat
// is a separate sharp, near mirror lobe over the softer flake layer. Where the
// place gives no reflections (the phone renderer, a place without probes) the
// clear coat shows car_env's sky, ground and horizon line instead.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 paint_colour : source_color = vec4(0.86, 0.87, 0.89, 1.0);
uniform float metallic : hint_range(0.0, 1.0) = 0.35;
uniform float roughness : hint_range(0.0, 1.0) = 0.32;
uniform float clearcoat_amount : hint_range(0.0, 1.0) = 1.0;
uniform float clearcoat_roughness : hint_range(0.0, 1.0) = 0.06;
// 0 turns the flake layer off (near and far roles); the loader sets it.
uniform float flake_amount : hint_range(0.0, 1.0) = 1.0;
// Flake cells per metre; flakes fade out with distance so they never shimmer.
uniform float flake_density = 350.0;
uniform float flake_fade_distance = 6.0;
// Baked ambient occlusion of the body (white = open). Optional.
uniform sampler2D occlusion_map : hint_default_white, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float occlusion_strength : hint_range(0.0, 1.0) = 1.0;
// Body normal map (panel gaps, tow covers). Optional.
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float normal_strength = 1.0;
// R roughness added, G metal taken away, B dust. Optional (black = none).
uniform sampler2D rough_metal_map : hint_default_black, filter_linear_mipmap_anisotropic, repeat_disable;
// Orange peel of the clear coat: wave cells per metre and strength (0 = off).
uniform float orange_peel = 0.35;
uniform float orange_peel_scale = 420.0;
// The lower body is a shade darker (model space height in metres).
uniform float lower_tone = 0.28;
uniform float lower_tone_top = 0.40;
uniform float lower_tone_bottom = 0.16;
uniform vec4 dust_colour : source_color = vec4(0.42, 0.38, 0.33, 1.0);
uniform float dust_amount : hint_range(0.0, 1.0) = 0.12;
// Mip bias for the far role (one mip lower).
uniform float texture_lod_bias = 0.0;
// Flop: how much brighter the colour is facing you and darker at grazing angles.
uniform float flop_amount : hint_range(0.0, 1.0) = 0.45;
// Flake sparkle: how far a flake's mirror is tilted and how bright it glints.
uniform float flake_tilt = 0.20;
uniform float flake_sparkle = 1.0;
// Phone renderer: keeps the paint's colour in shade (fill from the sky colour).
uniform float phone_shade_fill : hint_range(0.0, 1.0) = 0.35;

#include "res://games/unleashed/materials/car/car_env.gdshaderinc"

varying vec3 object_pos;

vec3 hash33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(hash13(i), hash13(i + vec3(1, 0, 0)), f.x), mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), f.x), f.y);
	float b = mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), f.x), mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), f.x), f.y);
	return mix(a, b, f.z);
}

void vertex() {
	object_pos = VERTEX;
}

void fragment() {
	vec3 base = paint_colour.rgb;
	float ao = mix(1.0, texture(occlusion_map, UV, texture_lod_bias).r, occlusion_strength);
	vec3 rm = texture(rough_metal_map, UV, texture_lod_bias).rgb;
	float rough = clamp(roughness + rm.r, 0.0, 1.0);
	float metal = metallic * (1.0 - rm.g);
	// darker lower body (object_pos.y is height in model space)
	float low = 1.0 - smoothstep(lower_tone_bottom, lower_tone_top, object_pos.y);
	base *= 1.0 - lower_tone * low;
	float dust = rm.b * dust_amount;
	// orange peel: a soft wave in the clear coat, only where a cell covers a few pixels
	float peel_fp = length(fwidth(object_pos * orange_peel_scale));
	float peel_fade = orange_peel * clamp(1.4 - peel_fp * 0.9, 0.0, 1.0);
	if (peel_fade > 0.001) {
		vec3 q = object_pos * orange_peel_scale;
		float h = vnoise(q);
		float e = 0.5;
		vec3 g = vec3(vnoise(q + vec3(e, 0, 0)) - h, vnoise(q + vec3(0, e, 0)) - h, vnoise(q + vec3(0, 0, e)) - h);
		vec3 gv = (VIEW_MATRIX * (MODEL_MATRIX * vec4(g, 0.0))).xyz;
		gv -= NORMAL * dot(gv, NORMAL);
		NORMAL = normalize(NORMAL - gv * peel_fade * 0.06);
	}
	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	// flop: facing, the pigment reads brighter and cleaner; at grazing, deeper
	float flop = mix(1.0 - flop_amount * 0.55, 1.0 + flop_amount * 0.35, pow(ndv, 0.7));
	vec3 deep = base * base * 1.6;
	base = mix(deep, base, smoothstep(0.0, 0.55, ndv)) * flop;
	vec3 sparkle = vec3(0.0);
	if (flake_amount > 0.001) {
		// Flakes show only while a flake cell covers more than about a pixel
		// (garage, photo, the camera car close up); further away they would
		// only alias into noise, so they fade out by screen footprint.
		vec3 cell_pos = object_pos * flake_density;
		float footprint = length(fwidth(cell_pos));
		float fade = flake_amount * clamp(1.4 - footprint * 2.2, 0.0, 1.0)
				* clamp(1.0 - length(VERTEX) / flake_fade_distance, 0.0, 1.0);
		if (fade > 0.0) {
			vec3 h = hash33(floor(cell_pos));
			float flake = step(0.55, h.x);
			// each flake a tiny mirror tilted its own way: it flashes when the
			// view and the light line up with it, so the sparkle moves with both
			vec3 tilt = normalize((h.yzx - 0.5) + vec3(0.0, 0.0, 0.0001)) * flake_tilt;
			vec3 fn = normalize(NORMAL + (VIEW_MATRIX * vec4(tilt, 0.0)).xyz * flake * fade);
			NORMAL = normalize(mix(NORMAL, fn, 0.14));
			metal = mix(metal, 0.9, flake * fade * 0.5);
			rough = mix(rough, 0.16, flake * fade * 0.5);
			// a sun independent glint so the sparkle shows in shade too: the
			// flake mirrors the bright sky when it faces the eye
			// only the rarest, best aligned flakes, and fewer of them as they get smaller on screen
			float rare = step(0.86, h.z);
			float glint = pow(clamp(dot(fn, VIEW), 0.0, 1.0), 220.0) * flake * rare * fade * fade * flake_sparkle;
			sparkle = (paint_colour.rgb * 0.4 + 0.6) * glint * 0.12;
		}
	}
	NORMAL_MAP = texture(normal_map, UV, texture_lod_bias).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
	ALBEDO = mix(base, dust_colour.rgb, dust);
	METALLIC = metal * (1.0 - dust);
	ROUGHNESS = mix(rough, 0.8, dust);
	SPECULAR = 0.5;
	AO = ao;
	AO_LIGHT_AFFECT = 0.35;
	CLEARCOAT = clearcoat_amount * (1.0 - dust * 0.9);
	CLEARCOAT_ROUGHNESS = clearcoat_roughness + dust * 0.4;
	vec3 em = sparkle;
	float envw = car_env_weight();
	if (envw > 0.0) {
		// the clear coat's mirror of sky, ground and horizon
		float fr = car_fresnel(ndv, 0.04);
		vec3 env = car_env(car_env_dir(NORMAL, VIEW, INV_VIEW_MATRIX), clearcoat_roughness);
		em += env * fr * clearcoat_amount * (1.0 - dust) * mix(1.0, ao, 0.7) * envw * 0.9;
		if (car_is_phone()) {
			// keeps the paint's colour in shade (the phone renderer's ambient is weak)
			em += base * env_sky_top.rgb * phone_shade_fill * 0.12 * ao;
		}
	}
	EMISSION = phone_out(em);
}
