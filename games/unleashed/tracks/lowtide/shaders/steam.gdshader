// Lowtide's street steam: soft procedural puffs for the plumes over the
// grates and manholes (dressing/street.gd). No textures: a rounded puff cut
// by drifting value noise. Alpha blended on every renderer (the phone
// renderer tone maps inside the material pass, so multiply would darken a
// rectangle). The plume's colour comes from the nearest street lamps (tint),
// the particle's fade from COLOR.a; faded out close to the camera.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec3 tint : source_color = vec3(0.35, 0.36, 0.38);
uniform float density = 0.5;

varying float seed;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), f.x),
			mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.55;
	for (int k = 0; k < 3; k++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return v;
}

void vertex() {
	seed = fract(float(INSTANCE_ID) * 0.618034 + 0.13);
	// camera facing billboard at the particle, keeping its scale
	float sc = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(sc, 0.0, 0.0, 0.0), vec4(0.0, sc, 0.0, 0.0),
			vec4(0.0, 0.0, sc, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec2 c = UV - 0.5;
	// turn each puff its own way so neighbours do not repeat
	float ang = seed * 6.2832 + TIME * (seed - 0.5) * 0.3;
	c = mat2(vec2(cos(ang), sin(ang)), vec2(-sin(ang), cos(ang))) * c;
	vec2 q = c * 2.4 + vec2(seed * 17.0, seed * 5.0 - TIME * 0.22);
	float n = fbm(q);
	float r = length(c) * 2.0;
	float puff = smoothstep(1.0, 0.1, r + (n - 0.5) * 0.8);
	float a = puff * smoothstep(0.2, 0.7, n + 0.2) * COLOR.a * density;
	// fade near the camera: a plume the car drives through stays a veil
	a *= smoothstep(0.8, 4.0, length(VERTEX));
	ALBEDO = tint * (0.8 + 0.4 * n);
	ALPHA = clamp(a, 0.0, 1.0);
}
