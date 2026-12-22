// The race driver (driver/driver.gd): one material for the whole figure, its
// steering wheel and the stand in seat, so a driver costs one draw call (two
// with the wheel). The model (art_src/driver/make_driver.py) carries:
//   COLOR.r  region (round(r * 16)): 0 suit, 1 gloves, 2 boots, 3 belts, 4 metal,
//            5 HANS collar, 6 helmet shell, 7 visor, 8 rim, 9 hub, 10 seat,
//            11 balaclava, 12 the rim's top marker
//   COLOR.g  cavity shading (dirt), COLOR.b  a fold mask (elbows, knees, waist)
//   UV, UV2  the rest position in the modelling space (x right, y forward, z up),
//            so seams, panels, folds and helmet paint are drawn per pixel and
//            stay on the body while it moves.
// Works on Forward+ and gl_compatibility (the phone renderer).
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 suit_main : source_color = vec4(0.10, 0.16, 0.42, 1.0);
uniform vec4 suit_accent : source_color = vec4(0.85, 0.86, 0.88, 1.0);
uniform vec4 suit_trim : source_color = vec4(0.05, 0.05, 0.06, 1.0);
uniform vec4 glove_colour : source_color = vec4(0.06, 0.06, 0.07, 1.0);
uniform vec4 belt_colour : source_color = vec4(0.55, 0.06, 0.06, 1.0);
uniform vec4 helmet_a : source_color = vec4(0.10, 0.16, 0.42, 1.0);
uniform vec4 helmet_b : source_color = vec4(0.90, 0.90, 0.92, 1.0);
uniform vec4 helmet_c : source_color = vec4(0.85, 0.12, 0.10, 1.0);
// 0 centre stripe, 1 halves, 2 chevron, 3 crown ring, 4 flames, 5 chequer top,
// 6 twin stripes, 7 star, 8 diagonal split, 9 arrow, 10 bands, 11 dots
uniform int helmet_pattern = 0;
uniform float helmet_metal : hint_range(0.0, 1.0) = 0.0;
uniform vec4 visor_tint : source_color = vec4(0.30, 0.20, 0.55, 1.0);
// Helmet centre in the modelling space (driver_rig.json helmet_centre, as x, y forward, z).
uniform vec3 helmet_centre = vec3(0.0, -0.13, 0.66);
uniform float neck_z = 0.51;
// 1 for the still silhouette level: plain colours, no per pixel detail.
uniform float detail : hint_range(0.0, 1.0) = 1.0;
// The light inside the cabin the renderer misses (driver.gd): sky through the glass by
// day, dash and instruments by night. Strongest on the helmet's edge, so the figure
// reads through the glass without glowing.
uniform float cabin_light : hint_range(0.0, 1.0) = 0.0;

varying vec3 rest;
varying vec4 vcol;

void vertex() {
	rest = vec3(UV.x - 0.5, UV2.x - 0.5, 1.0 - UV.y);
	vcol = COLOR;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

// A thin line where d crosses zero, about `w` metres wide, anti aliased.
float line(float d, float w) {
	float fw = max(fwidth(d), 1e-4);
	return 1.0 - smoothstep(w * 0.5, w * 0.5 + fw, abs(d));
}

float helmet_paint(vec3 p, out float detail_c) {
	// p: helmet local; az 0 at the front, + to the right; el 0 at the centre.
	vec3 q = p - helmet_centre;
	float az = atan(q.x, q.y);
	float el = asin(clamp(q.z / max(length(q), 1e-4), -1.0, 1.0));
	float back = 1.0 - abs(az) / 3.14159;
	float m = 0.0;
	detail_c = 0.0;
	if (helmet_pattern == 0) {
		m = step(abs(q.x), 0.028) * step(-0.02, q.z);
		detail_c = step(abs(abs(q.x) - 0.042), 0.006) * step(-0.02, q.z);
	} else if (helmet_pattern == 1) {
		m = step(0.0, q.x);
		detail_c = step(abs(q.x), 0.01);
	} else if (helmet_pattern == 2) {
		float v = q.z - (0.06 - abs(q.x) * 0.9) + (1.0 - back) * 0.0;
		m = step(abs(v - 0.03), 0.03) * step(0.0, q.y + 0.05);
		detail_c = step(abs(v + 0.02), 0.008) * step(0.0, q.y + 0.05);
	} else if (helmet_pattern == 3) {
		m = step(0.075, q.z);
		detail_c = step(abs(q.z - 0.06), 0.009);
	} else if (helmet_pattern == 4) {
		float tongue = 0.05 * sin(az * 9.0) + 0.02 * sin(az * 23.0);
		m = step(q.z, -0.02 + tongue + 0.03 * back);
		detail_c = step(abs(q.z - (-0.02 + tongue + 0.03 * back)), 0.008);
	} else if (helmet_pattern == 5) {
		vec2 c = floor(vec2(az * 6.0, el * 9.0));
		m = step(0.35, el) * mod(c.x + c.y, 2.0);
		detail_c = step(abs(el - 0.35), 0.03);
	} else if (helmet_pattern == 6) {
		m = (step(abs(q.x - 0.035), 0.012) + step(abs(q.x + 0.035), 0.012)) * step(-0.03, q.z);
		detail_c = step(abs(q.z + 0.06), 0.01);
	} else if (helmet_pattern == 7) {
		vec2 s = vec2(abs(az) - 1.57, el - 0.15) * vec2(1.0, 1.2);
		float a = atan(s.y, s.x);
		float r = length(s);
		float star = 0.16 * (0.55 + 0.45 * cos(a * 5.0));
		m = step(r, star);
		detail_c = step(abs(q.z - 0.0), 0.006);
	} else if (helmet_pattern == 8) {
		m = step(q.z + q.x * 0.9 - q.y * 0.3, 0.0);
		detail_c = step(abs(q.z + q.x * 0.9 - q.y * 0.3 - 0.02), 0.007);
	} else if (helmet_pattern == 9) {
		float v = abs(q.x) * 1.4 + q.y * 0.6 - q.z * 0.1;
		m = step(abs(v - 0.05), 0.025) * step(-0.01, q.z);
		detail_c = step(abs(q.x), 0.006) * step(0.02, q.z);
	} else if (helmet_pattern == 10) {
		m = step(0.5, fract(el * 5.0 + 0.25)) * step(0.0, el);
		detail_c = step(abs(el - 0.75), 0.03);
	} else {
		vec2 c = vec2(az * 7.0, el * 7.0);
		m = step(length(fract(c) - 0.5), 0.28) * step(0.25, el);
		detail_c = step(abs(q.z + 0.05), 0.008);
	}
	// the stripe that frames the visor port
	detail_c = max(detail_c, step(abs(el - 0.37), 0.03) * step(abs(az), 1.35) * step(0.0, q.y));
	return clamp(m, 0.0, 1.0);
}

void fragment() {
	int region = int(floor(vcol.r * 16.0 + 0.25));
	float cavity = mix(1.0, clamp(vcol.g * 1.2, 0.45, 1.0), detail);
	vec3 albedo = suit_main.rgb;
	float rough = 0.78;
	float metal = 0.0;
	float spec = 0.4;
	float bump = 0.0;
	vec3 p = rest;

	if (region == 0) {
		// race suit: main colour, accent shoulder yoke and side panels, dark cuffs,
		// stitched seams at every panel edge, a zip down the chest, fabric grain.
		float yoke_d = p.z - (neck_z - 0.045) + 0.10 * max(abs(p.x) - 0.12, 0.0);
		float side_d = abs(p.x) - 0.125;
		float on_torso = step(abs(p.x), 0.21) * step(0.0, p.z) * step(p.z, neck_z) * step(p.y, 0.12);
		float accent = max(step(0.0, yoke_d) * step(0.05, abs(p.x)) * step(abs(p.x), 0.27), step(0.0, side_d) * on_torso);
		albedo = mix(suit_main.rgb, suit_accent.rgb, accent);
		// leg stripe on the outside of the thighs
		float leg = step(0.05, p.y) * step(p.z, 0.22) * step(abs(abs(p.x) - 0.16), 0.018);
		albedo = mix(albedo, suit_accent.rgb, leg);
		float seam = max(line(yoke_d, 0.004), line(side_d, 0.004) * on_torso);
		seam = max(seam, line(p.x, 0.003) * step(0.06, p.y + 0.2) * on_torso * step(0.0, p.y + 0.02));
		float stitch = step(0.5, fract((p.z + p.y) * 160.0));
		albedo *= 1.0 - seam * mix(0.25, 0.45, stitch) * detail;
		float grain = noise(vec2(p.x + p.y, p.z) * 160.0);
		float aa = clamp(1.0 - fwidth(p.z) * 200.0, 0.0, 1.0);
		albedo *= 1.0 - 0.04 * grain * detail * aa;
		// folds: a creased height field where the fold mask says
		float fold = vcol.b * detail;
		float wave = (p.y * 1.5 + p.z * 4.0) * 38.0 + noise(p.xz * 12.0 + p.yy * 9.0) * 5.0;
		float fold_aa = clamp(1.0 - fwidth(wave) * 0.35, 0.0, 1.0);
		bump = fold * fold_aa * (sin(wave) * 0.5 + 0.5) * 0.004;
		rough = 0.84;
		spec = 0.3;
	} else if (region == 1) {
		albedo = glove_colour.rgb;
		float n = noise(p.xz * 600.0);
		albedo *= 0.95 + 0.06 * n;
		rough = 0.7;
	} else if (region == 2) {
		albedo = suit_trim.rgb * 1.1;
		rough = 0.55;
	} else if (region == 3) {
		// woven harness webbing
		albedo = belt_colour.rgb * (0.88 + 0.12 * step(0.5, fract((p.x * 0.7 + p.z) * 350.0)) * detail);
		rough = 0.6;
		spec = 0.35;
	} else if (region == 4) {
		albedo = vec3(0.62, 0.63, 0.66);
		metal = 0.9;
		rough = 0.28;
	} else if (region == 5) {
		// carbon fibre twill
		vec2 t = vec2(p.x + p.z, p.x - p.z) * 260.0;
		float tw = step(0.5, fract(t.x + floor(t.y) * 0.5));
		albedo = vec3(0.035) + vec3(0.03) * tw * detail;
		rough = 0.32;
		spec = 0.6;
	} else if (region == 6) {
		float dc;
		float m = helmet_paint(p, dc);
		albedo = mix(helmet_a.rgb, helmet_b.rgb, m * detail);
		albedo = mix(albedo, helmet_c.rgb, dc * detail);
		rough = 0.12;
		metal = helmet_metal;
		spec = 0.6;
		cavity = mix(1.0, cavity, 0.5);
	} else if (region == 7) {
		// dark visor: smoked with a mirrored tint toward the edges
		float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		float fr = pow(1.0 - ndv, 2.0);
		albedo = mix(vec3(0.012, 0.012, 0.016), visor_tint.rgb * 0.6, fr);
		metal = 0.7;
		rough = 0.04;
		spec = 0.9;
		cavity = 1.0;
	} else if (region == 8) {
		albedo = vec3(0.035, 0.035, 0.04) * (0.85 + 0.2 * noise(p.xz * 500.0));
		rough = 0.92;
		spec = 0.2;
	} else if (region == 9) {
		albedo = vec3(0.06, 0.06, 0.07);
		metal = 0.6;
		rough = 0.45;
	} else if (region == 10) {
		float centre = step(abs(p.x), 0.11);
		albedo = mix(vec3(0.04, 0.04, 0.045), vec3(0.09, 0.09, 0.1), centre * detail);
		rough = 0.88;
	} else if (region == 11) {
		albedo = suit_trim.rgb;
		rough = 0.9;
	} else {
		albedo = vec3(0.95, 0.75, 0.05);
		rough = 0.6;
	}

	if (bump != 0.0) {
		vec3 dpdx = dFdx(VERTEX);
		vec3 dpdy = dFdy(VERTEX);
		float dhx = dFdx(bump);
		float dhy = dFdy(bump);
		vec3 r1 = cross(dpdy, NORMAL);
		vec3 r2 = cross(NORMAL, dpdx);
		float det = dot(dpdx, r1);
		if (abs(det) > 1e-10) {
			vec3 g = sign(det) * (dhx * r1 + dhy * r2);
			NORMAL = normalize(abs(det) * NORMAL - g * 6.0);
		}
	}
	ALBEDO = albedo * cavity;
	if (cabin_light > 0.0) {
		float ndv2 = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		float rim = pow(1.0 - ndv2, 2.0);
		float shell = (region == 6 || region == 7) ? 1.0 : 0.45;
		EMISSION = (albedo * cavity + vec3(0.04, 0.05, 0.06)) * cabin_light * shell * (0.45 + 1.4 * rim);
	}
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = spec;
	AO = cavity;
}
