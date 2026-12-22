// Every non paint, non glass part of the roster cars (S12): satin and gloss
// black, rubber, brushed and machined metal, lenses, seats, stitching.
// The look of each comes from its .tres; the per car detail comes from the mesh:
// vertex colour R is baked ambient occlusion, G is one minus dust.
// Small surface patterns are procedural in object space (no texture, no UV
// needed) and fade out with screen footprint, so they never shimmer.
// Works on Forward+ and gl_compatibility.
// Third detail pass: dark parts keep a readable dark grey on the phone renderer
// (phone_lift), every glossy part shows a horizon reflection where the place
// gives none (car_env.gdshaderinc), and pattern 5 is a cast metal grain.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 albedo : source_color = vec4(0.02, 0.02, 0.022, 1.0);
uniform float roughness : hint_range(0.0, 1.0) = 0.6;
uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform float specular : hint_range(0.0, 1.0) = 0.5;
uniform float clearcoat_amount : hint_range(0.0, 1.0) = 0.0;
uniform float clearcoat_roughness : hint_range(0.0, 1.0) = 0.1;
// Baked occlusion in vertex colour R (1 = open).
uniform float occlusion_strength : hint_range(0.0, 1.0) = 1.0;
// Dust from vertex colour G (1 = clean).
uniform vec4 dust_colour : source_color = vec4(0.40, 0.37, 0.33, 1.0);
uniform float dust_amount : hint_range(0.0, 1.0) = 0.0;
// 0 none, 1 woven fabric, 2 brushed round the wheel axle (machined disc),
// 3 grain (rubber, leather, textured plastic), 4 fine linear brushing.
uniform int pattern = 0;
uniform float pattern_scale = 900.0;
uniform float pattern_strength : hint_range(0.0, 1.0) = 0.3;
uniform float pattern_roughness : hint_range(0.0, 1.0) = 0.1;
uniform float anisotropy_amount : hint_range(-1.0, 1.0) = 0.0;
// Optional detail texture in UV space (tyre sidewall marks): RG tangent normal, B gloss.
uniform bool use_detail = false;
uniform sampler2D detail_map : hint_default_black, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail_strength = 1.0;
uniform float detail_gloss = 0.25;
// Phone renderer: dark albedo is lifted towards a readable dark grey
// (0 none, 1 full: 0.03 shows as about 0.09).
uniform float phone_lift : hint_range(0.0, 1.0) = 1.0;
// Scales the fallback reflection of this finish (0 for cloth and rubber).
uniform float env_amount : hint_range(0.0, 2.0) = 1.0;
// Darker recesses: how much the baked occlusion also darkens reflections.
uniform float recess_darken : hint_range(0.0, 1.0) = 0.6;

#include "res://games/unleashed/materials/car/car_env.gdshaderinc"

varying vec3 object_pos;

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

float pattern_height(vec3 p) {
	if (pattern == 1) {
		vec3 q = p * pattern_scale;
		return 0.5 + 0.25 * sin(q.x + q.y * 0.3) * sin(q.z + q.y * 0.7) + 0.25 * vnoise(q * 0.5);
	} else if (pattern == 2) {
		// rings round the local x axis (the wheel axle)
		float r = length(p.yz);
		return vnoise(vec3(r * pattern_scale, 0.0, 0.0)) * 0.7 + vnoise(p * pattern_scale * 0.05) * 0.3;
	} else if (pattern == 3) {
		return vnoise(p * pattern_scale) * 0.7 + vnoise(p * pattern_scale * 2.7) * 0.3;
	} else if (pattern == 4) {
		return vnoise(vec3(p.x * pattern_scale * 0.02, p.y * pattern_scale, p.z * pattern_scale));
	} else if (pattern == 5) {
		// cast metal: a fine pitted grain with a few larger pores
		return vnoise(p * pattern_scale) * 0.6 + step(0.82, vnoise(p * pattern_scale * 0.31)) * 0.4;
	}
	return 0.5;
}

void vertex() {
	object_pos = VERTEX;
}

void fragment() {
	vec3 base = albedo.rgb;
	float rough = roughness;
	float ao = mix(1.0, COLOR.r, occlusion_strength);
	float dust = clamp(1.0 - COLOR.g, 0.0, 1.0) * dust_amount;
	if (pattern > 0) {
		float footprint = length(fwidth(object_pos * pattern_scale));
		float fade = clamp(1.5 - footprint, 0.0, 1.0);
		float h = pattern_height(object_pos);
		rough = clamp(rough + (h - 0.5) * pattern_roughness * 2.0 * max(fade, 0.35), 0.02, 1.0);
		if (fade > 0.0) {
			float e = 0.35 / pattern_scale;
			vec3 g = vec3(pattern_height(object_pos + vec3(e, 0, 0)) - h,
					pattern_height(object_pos + vec3(0, e, 0)) - h,
					pattern_height(object_pos + vec3(0, 0, e)) - h);
			vec3 gv = (VIEW_MATRIX * (MODEL_MATRIX * vec4(g, 0.0))).xyz;
			gv -= NORMAL * dot(gv, NORMAL);
			NORMAL = normalize(NORMAL - gv * pattern_strength * fade * 3.0);
		}
	}
	if (use_detail) {
		vec3 d = texture(detail_map, UV).rgb;
		vec2 nxy = (d.rg * 2.0 - 1.0) * detail_strength;
		NORMAL_MAP = vec3(nxy * 0.5 + 0.5, 1.0);
		rough = mix(rough, detail_gloss, d.b);
	}
	if (car_is_phone()) {
		base = max(base, pow(max(base, vec3(0.0)), vec3(0.4545)) * 0.45 * phone_lift);
	}
	ALBEDO = mix(base, dust_colour.rgb, dust);
	ROUGHNESS = mix(rough, 0.85, dust * 0.8);
	METALLIC = metallic * (1.0 - dust);
	float envw = car_env_weight() * env_amount;
	if (envw > 0.0) {
		float r2 = ROUGHNESS;
		float gloss = (1.0 - r2) * (1.0 - r2);
		float f0 = mix(0.04 * specular * 2.0, 1.0, METALLIC);
		float fr = car_fresnel(dot(NORMAL, VIEW), f0);
		vec3 tintc = mix(vec3(1.0), ALBEDO / max(max(ALBEDO.r, ALBEDO.g), max(ALBEDO.b, 0.02)), METALLIC);
		vec3 env = car_env(car_env_dir(NORMAL, VIEW, INV_VIEW_MATRIX), r2) * tintc;
		float occ = mix(1.0, ao, recess_darken);
		float coat = clearcoat_amount * car_fresnel(dot(NORMAL, VIEW), 0.04) * (1.0 - clearcoat_roughness);
		EMISSION = phone_out(env * (fr * gloss * mix(1.0, dot(ALBEDO, vec3(0.3, 0.55, 0.15)) * 1.6 + 0.12, METALLIC) + coat) * occ * envw);
	}
	SPECULAR = specular;
	AO = ao;
	AO_LIGHT_AFFECT = 0.25;
	if (clearcoat_amount > 0.0) {
		CLEARCOAT = clearcoat_amount * (1.0 - dust);
		CLEARCOAT_ROUGHNESS = clearcoat_roughness;
	}
	if (anisotropy_amount != 0.0) {
		ANISOTROPY = anisotropy_amount;
	}
}
