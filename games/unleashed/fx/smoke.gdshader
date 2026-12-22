shader_type spatial;
// Crash smoke, dust and tyre smoke (S7): soft billowing puffs drawn as camera
// facing cards, alpha blended (never multiply: the phone renderer tone maps
// inside the material pass). Lit by the place's own sun and sky (sun_dir,
// sun_colour, ambient_colour, set from the scene by fx/crash_fx.gd): each puff
// is shaded as a soft ball with light wrapping round it and darker where it
// is thick, so it reads as volume without per pixel lights. Puffs turn and
// churn over their life.
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform vec4 shade_colour : source_color = vec4(0.20, 0.20, 0.21, 1.0);
uniform vec4 lit_colour : source_color = vec4(0.72, 0.70, 0.67, 1.0);
uniform float density : hint_range(0.0, 2.0) = 0.7;
uniform float near_fade = 0.8;
uniform vec3 sun_dir = vec3(0.3, 0.8, 0.4);
uniform vec4 sun_colour : source_color = vec4(1.0, 0.95, 0.85, 1.0);
uniform float sun_energy = 1.0;
uniform vec4 ambient_colour : source_color = vec4(0.45, 0.5, 0.58, 1.0);
uniform float lit_by_place = 1.0;

varying float v_seed;
varying float v_life;

float h21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vn(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y);
}

float fbm(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		s += vn(p) * a;
		p = p * 2.03 + 11.7;
		a *= 0.5;
	}
	return s;
}

void vertex() {
	v_seed = INSTANCE_CUSTOM.x;
	v_life = INSTANCE_CUSTOM.y;
	vec3 sc = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	mat4 bb = mat4(INV_VIEW_MATRIX[0] * sc.x, INV_VIEW_MATRIX[1] * sc.y, INV_VIEW_MATRIX[2] * sc.z, MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = VIEW_MATRIX * bb;
}

void fragment() {
	vec2 uv = UV - 0.5;
	float ang = v_seed * 6.28 + v_life * 0.8;
	uv = mat2(vec2(cos(ang), -sin(ang)), vec2(sin(ang), cos(ang))) * uv;
	float r = length(uv) * 2.0;
	float n = fbm(uv * 3.2 + vec2(v_seed * 17.0, v_life * 1.3));
	float edge = 1.0 - smoothstep(0.35, 1.0, r + (n - 0.5) * 0.75);
	float body = edge * (0.55 + 0.9 * n);
	// a soft ball's normal, bumped by the noise, turned into world space
	vec2 sp = (UV - 0.5) * 2.0;
	vec3 nv = normalize(vec3(sp.x + (n - 0.5) * 0.8, -sp.y + (n - 0.5) * 0.8, sqrt(max(0.0, 1.0 - dot(sp, sp))) + 0.25));
	vec3 nw = normalize((INV_VIEW_MATRIX * vec4(nv, 0.0)).xyz);
	float wrap = clamp((dot(nw, normalize(sun_dir)) + 0.6) / 1.6, 0.0, 1.0);
	float thick = mix(1.0, 0.55, smoothstep(0.4, 1.0, body));
	vec3 place = ambient_colour.rgb * 0.9 + sun_colour.rgb * sun_energy * wrap * thick;
	float up = clamp(0.5 - (UV.y - 0.5) * 1.4 + (n - 0.5) * 0.6, 0.0, 1.0);
	vec3 flat_col = mix(shade_colour.rgb, lit_colour.rgb, up);
	vec3 col = mix(flat_col, lit_colour.rgb * place, lit_by_place) * COLOR.rgb;
	float a = clamp(body * density * COLOR.a, 0.0, 1.0);
	a *= clamp((-VERTEX.z - 0.3) / near_fade, 0.0, 1.0);
	ALBEDO = col;
	ALPHA = a;
}
