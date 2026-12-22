// Saltline: airborne salt dust, drawn (dressing/air.gd; dust_move.gdshader
// moves it). Each particle is a camera facing card with soft procedural
// noise, no texture:
// - kind 0, puffs and wisps: large, very faint, ragged at the edge, a few
//   stretched sideways into wisps; they turn slowly
// - kind 1, motes: fine grains, all but invisible until they sit between the
//   camera and the low sun, where they catch the light
// Both are lit by a forward scattering phase against the sun, so the dust is
// warmer and brighter looking into the sun (back lit) than away from it.
// Faded near the camera (never a blob on the lens), far away (before the box
// wraps), in and out over each life, and, on desktop, softly where they meet
// the scene (soft particles through the depth texture).
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;

// The phone renderer shades in display space (see common.gdshaderinc)
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
#define TO_LIN(c) pow(max(c, vec3(0.0)), vec3(2.2))
#define TO_OUT(c) pow(max(c, vec3(0.0)), vec3(1.0 / 2.2))
#else
#define TO_LIN(c) (c)
#define TO_OUT(c) (c)
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
#endif

uniform int kind = 0;
uniform float alpha = 0.05;
uniform vec3 dust_col : source_color = vec3(0.96, 0.88, 0.78);
uniform vec3 sun_col : source_color = vec3(1.0, 0.76, 0.52);
uniform vec3 sun_dir = vec3(-0.256, 0.156, -0.954);
uniform float ambient = 1.1;       // light from the sky and the bright salt
uniform float sun_energy = 1.6;    // how hard the sun lights it, at the phase peak
uniform float phase_g = 0.6;       // forward scattering (0 even, 1 all forward)
uniform float near_a = 6.0;        // faded in between these distances (m)
uniform float near_b = 12.0;
uniform float far_a = 55.0;        // and out between these
uniform float far_b = 76.0;
uniform float soft = 1.5;          // soft particle depth (m), desktop
uniform bool soft_on = true;
uniform float min_px = 1.6;        // motes never shrink below this (no sparkle)

varying float v_fade;
varying float v_seed;
varying float v_aspect;

float hash2(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash2(i);
	float b = hash2(i + vec2(1.0, 0.0));
	float c = hash2(i + vec2(0.0, 1.0));
	float d = hash2(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int k = 0; k < 4; k++) {
		s += a * vnoise(p);
		p = p * 2.03 + vec2(17.1, 9.7);
		a *= 0.5;
	}
	return s;
}

void vertex() {
	float size = INSTANCE_CUSTOM.x;
	float age = INSTANCE_CUSTOM.y;
	v_seed = INSTANCE_CUSTOM.w;
	vec3 centre = MODEL_MATRIX[3].xyz;
	vec3 view_c = (VIEW_MATRIX * vec4(centre, 1.0)).xyz;
	float dist = length(view_c);
	float fade = smoothstep(near_a, near_b, dist) * (1.0 - smoothstep(far_a, far_b, dist));
	fade *= smoothstep(0.0, 0.18, age) * (1.0 - smoothstep(0.75, 1.0, age));
	vec2 corner = VERTEX.xy;
	if (kind == 0) {
		// a quarter of the puffs are wisps: long, low streaks along the ground
		v_aspect = v_seed < 0.25 ? 2.0 + 1.5 * fract(v_seed * 13.7) : 1.0 + 0.3 * fract(v_seed * 7.3);
		corner.x *= v_aspect;
		corner.y /= sqrt(v_aspect);
		float ang = (v_seed - 0.5) * 0.5 + (v_seed < 0.25 ? 0.0 : TIME * 0.03 * (v_seed - 0.6));
		corner = mat2(vec2(cos(ang), sin(ang)), vec2(-sin(ang), cos(ang))) * corner;
	} else {
		v_aspect = 1.0;
		// keep fine motes at least a pixel or two wide; thin them to match
		float px = size * VIEWPORT_SIZE.y * PROJECTION_MATRIX[1][1] * 0.5 / max(-view_c.z, 0.05);
		float grow = max(min_px / max(px, 1e-4), 1.0);
		size *= grow;
		fade /= grow * grow;
	}
	v_fade = fade;
	// face the camera
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	vec3 world = centre + (right * corner.x + up * corner.y) * size;
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	if (v_fade <= 0.0005) {
		discard;
	}
	vec2 q = UV * 2.0 - 1.0;
	float r = length(q);
	float dens;
	if (kind == 0) {
		vec2 np = UV * vec2(v_aspect, 1.0) * 2.2 + v_seed * 37.0 + vec2(TIME * 0.04, 0.0);
		float n = fbm(np);
		float body = 1.0 - smoothstep(0.15, 1.0, r + (n - 0.5) * 0.55);
		dens = body * smoothstep(0.3, 0.8, n) * (1.0 - smoothstep(0.55, 0.95, r));
	} else {
		dens = exp(-r * r * 9.0) * (1.0 - smoothstep(0.8, 1.0, r));
	}
	// light: the sky and the salt all round, plus the sun scattered forward
	vec3 view_dir = normalize((INV_VIEW_MATRIX * vec4(VERTEX, 0.0)).xyz);
	float c = dot(view_dir, normalize(sun_dir));
	float g = phase_g;
	float hg = (1.0 - g * g) / pow(max(1.0 + g * g - 2.0 * g * c, 1e-3), 1.5);
	hg /= (1.0 - g * g) / pow(1.0 + g * g + 2.0 * g, 1.5);   // 0..1, 1 dead ahead
	float lit = ambient + sun_energy * hg;
	vec3 col = TO_LIN(dust_col) * mix(vec3(1.0), TO_LIN(sun_col), clamp(hg * 1.5, 0.0, 1.0)) * lit;
	float a = alpha * dens * v_fade;
	if (kind == 1) {
		// motes show mainly when back lit
		a *= 0.2 + 0.8 * hg;
	}
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
	if (soft_on) {
		float d = texture(depth_tex, SCREEN_UV).r;
		vec4 vp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
		float scene = -vp.z / max(vp.w, 1e-6);
		a *= clamp((scene + VERTEX.z) / soft, 0.0, 1.0);
	}
#endif
	ALBEDO = TO_OUT(col);
	ALPHA = clamp(a, 0.0, 1.0);
}
