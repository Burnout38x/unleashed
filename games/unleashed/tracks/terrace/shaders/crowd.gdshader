// Lowtide's desktop crowd (copied from Saltline's): one instanced figure per
// spectator (dressing/crowd.gd), a
// detailed figure near the camera and a cheap one beyond. The mesh's COLOR.r
// says the part (0 trousers, 0.25 shoes, 0.5 top and arms, 0.75 hair or cap,
// 1 skin); COLOR.g is baked occlusion (detailed figure only); COLOR.b marks
// the tip of a cap's peak, COLOR.a its angle round the head. INSTANCE_CUSTOM
// carries the person: r = top colour, g = skin, b = phase, a = trouser shade;
// hashes of them pick hair, cap, shoes and jeans. They shift their weight and
// turn a little (motion > 0 on High and Ultra), each on their own phase.
// At night they take the street light from the place's light map like every
// other surface (common.gdshaderinc), shaped by their normals: lit from the
// lamps above, darker underneath; the live lamps add their own diffuse and
// specular through the normal lighting, which gives the edges a rim.
shader_type spatial;
render_mode cull_disabled;

#include "res://games/unleashed/tracks/terrace/shaders/common.gdshaderinc"

uniform vec3 tops[12] : source_color;
uniform float motion = 1.0;
uniform float crowd_light = 0.5;
varying float v_part;
varying vec4 v_who;
varying float v_open;
varying float v_h;
varying flat float v_hat;

float has_hat(vec4 who) {
	return step(fract(who.a * 23.1 + who.b * 5.7), 0.22);
}

void vertex() {
	v_part = COLOR.r;
	v_who = INSTANCE_CUSTOM;
	v_open = 1.0 - COLOR.g;
	v_h = VERTEX.y;
	v_hat = has_hat(INSTANCE_CUSTOM);
	// a bare head folds its cap's peak back onto the forehead
	if (COLOR.b > 0.5 && v_hat < 0.5) {
		float a = (COLOR.a - 0.5) * 2.0;
		VERTEX.xz -= vec2(sin(a), cos(a)) * 0.07;
		VERTEX.y += 0.012;
	}
	float ph = INSTANCE_CUSTOM.b * 6.2831853;
	float t = TIME * (0.35 + 0.4 * fract(INSTANCE_CUSTOM.b * 7.13));
	// sway about the hips, a slow turn of the head and shoulders
	float sway = sin(t + ph) * 0.05 * motion;
	float turn = sin(t * 0.61 + ph * 1.7) * 0.12 * motion * smoothstep(0.1, 0.5, VERTEX.y);
	float c = cos(turn), s = sin(turn);
	VERTEX.xz = mat2(vec2(c, -s), vec2(s, c)) * VERTEX.xz;
	VERTEX.x += sway * max(VERTEX.y, 0.0);
	VERTEX.y += abs(sin(t * 1.3 + ph)) * 0.015 * motion;
	COMMON_VERTEX
}

vec3 hair_colour(vec4 who) {
	float h = fract(who.g * 31.7 + who.r * 17.3);
	if (h < 0.12) {
		return vec3(0.36, 0.35, 0.33); // grey
	}
	// darker skin leans to darker hair
	float q = clamp((h - 0.12) / 0.88 - (1.0 - who.g) * 0.35, 0.0, 1.0);
	// black, dark brown, brown, blond
	return q < 0.35 ? vec3(0.018, 0.016, 0.014) : q < 0.62 ? vec3(0.045, 0.03, 0.02)
			: q < 0.86 ? vec3(0.11, 0.065, 0.035) : vec3(0.4, 0.29, 0.15);
}

void fragment() {
	int k = int(v_who.r * 11.99);
	vec3 top = tops[k];
	vec3 skin = mix(vec3(0.25, 0.14, 0.09), vec3(0.75, 0.55, 0.42), v_who.g);
	vec3 legs = mix(vec3(0.05, 0.06, 0.09), vec3(0.42, 0.4, 0.36), v_who.a);
	if (fract(v_who.a * 9.1 + v_who.r * 2.3) < 0.4) {
		legs = mix(vec3(0.05, 0.08, 0.16), vec3(0.2, 0.26, 0.38), fract(v_who.a * 3.7)); // jeans
	}
	float sh = fract(v_who.b * 19.3 + v_who.g * 3.1);
	vec3 shoes = sh < 0.35 ? vec3(0.68, 0.67, 0.64) : sh < 0.7 ? vec3(0.03, 0.03, 0.035) : vec3(0.16, 0.1, 0.06);
	vec3 cap = tops[int(fract(v_who.r * 7.7 + v_who.a * 13.3) * 11.99)];
	vec3 col = skin;
	float rough = 0.8;
	float sheen = 0.0;
	float spec = 0.3;
	if (v_part < 0.125) {
		col = legs; rough = 0.85; sheen = 0.12;
	} else if (v_part < 0.375) {
		col = shoes; rough = 0.6; sheen = 0.05;
	} else if (v_part < 0.625) {
		col = top; rough = 0.82; sheen = 0.18;
	} else if (v_part < 0.875) {
		if (v_hat > 0.5) {
			col = cap; rough = 0.75; sheen = 0.15;
		} else {
			col = hair_colour(v_who); rough = 0.5; sheen = 0.3;
		}
	} else {
		col = skin; rough = 0.48; sheen = 0.0; spec = 0.4;
	}
	// cloth and hair catch a faint sheen at grazing angles
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	// soft fake occlusion: baked creases, and darker toward the feet
	float occ = v_open * mix(0.55, 1.0, smoothstep(-0.45, 0.2, v_h));
	ALBEDO = col * (1.0 + sheen * rim) * mix(1.0, occ, 0.35);
	// street light: the lamps stand above and beside, so tops and fronts
	// catch it, undersides much less; a back face takes the reversed normal
	vec3 n = normalize(v_wnormal) * (FRONT_FACING ? 1.0 : -1.0);
	// (cloth takes less of it than the pale concrete the map was judged on:
	// crowd_light keeps the stands from glowing)
	float shape = 0.2 + 0.6 * clamp(n.y, 0.0, 1.0) + 0.2 * (1.0 - abs(n.y));
	EMISSION = ALBEDO * night_light(v_world, 0.0, 1.0, 0.0) * shape * occ * crowd_light;
	ROUGHNESS = rough;
	SPECULAR = spec;
	AO = occ;
	AO_LIGHT_AFFECT = 0.45;
}
