// Saltline: heat shimmer over the hot salt (dressing/air.gd), desktop only.
// A full screen card drawn first among the see through things: it re-reads
// the opaque picture a pixel or two off, wobbling with slow rising noise,
// only where the scene is far (past `near_m`) and the row sits near the
// horizon. Near cars, the HUD (drawn later, in 2D) and the sky above the
// horizon are left alone; a far pixel never borrows a near one.
// The noise is fixed to the view direction (azimuth, elevation), not the
// screen, so it stays put as the camera turns and only rises.
shader_type spatial;
render_mode unshaded, blend_mix, depth_test_disabled, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, skip_vertex_transform;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform float amp_px = 1.6;        // largest shift at 1080 rows (pixels)
uniform float near_m = 60.0;       // nothing nearer than this moves
uniform float full_m = 220.0;      // full strength from here out
uniform float el_lo = -0.075;      // rows from this elevation (rad, below the horizon)
uniform float el_full = -0.03;
uniform float el_hi = 0.012;       // to just above the horizon
uniform float rise = 0.012;        // how fast the pattern climbs (rad/s)

float hash2(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), f.x),
			mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0, 1.0)), f.x), f.y);
}

float lin_depth(vec2 uv, mat4 inv_proj) {
	float d = texture(depth_tex, uv).r;
	vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, d, 1.0);
	return v.w <= 1e-7 ? 1e7 : -v.z / v.w;
}

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec4 vv = INV_PROJECTION_MATRIX * vec4(uv * 2.0 - 1.0, 1.0, 1.0);
	vec3 dir = normalize(mat3(INV_VIEW_MATRIX) * (vv.xyz / vv.w));
	float el = asin(clamp(dir.y, -1.0, 1.0));
	float m = smoothstep(el_lo, el_full, el) * (1.0 - smoothstep(0.0, el_hi, el));
	float dist = lin_depth(uv, INV_PROJECTION_MATRIX);
	m *= smoothstep(near_m, full_m, dist);
	if (m <= 0.001) {
		discard;
	}
	// the shimmer is fine and tall: many cells across, few up
	float az = atan(dir.x, dir.z);
	vec2 p = vec2(az * 260.0, (el - TIME * rise) * 900.0);
	float t = TIME * 0.6;
	float nx = vnoise(p + vec2(0.0, t)) + 0.5 * vnoise(p * 2.1 + vec2(t * 1.7, 3.1)) - 0.75;
	float ny = vnoise(p * 0.8 + vec2(7.3, t * 1.2)) - 0.5;
	// stronger closer to the horizon, where the light crosses most hot air
	float k = m * mix(0.5, 1.0, smoothstep(el_lo, 0.0, el));
	vec2 off = vec2(nx, ny * 0.6) * amp_px * k * (VIEWPORT_SIZE.y / 1080.0) / VIEWPORT_SIZE;
	vec2 uv2 = uv + off;
	// never pull a near thing (a car, a post) into the far picture
	if (lin_depth(uv2, INV_PROJECTION_MATRIX) < near_m) {
		uv2 = uv;
	}
	ALBEDO = textureLod(screen_tex, uv2, 0.0).rgb;
	ALPHA = clamp(m * 1.5, 0.0, 1.0);
}
