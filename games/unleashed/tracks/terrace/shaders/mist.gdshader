// Valley mist: soft banks lying low in the valley below the road (morning).
// Drawn on large flat sheets at a few heights (place.gd); unlit by the sun's
// direct light but lit by the sky (a bright, slightly warm grey). The banks
// thin near the camera so the car and the near road stay clear, and drift
// slowly. Alpha blended (no multiply: the phone renderer tone maps inside
// the pass).
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled, fog_disabled;

uniform vec3 colour : source_color = vec3(0.92, 0.92, 0.93);
uniform float opacity = 0.55;
uniform float drift = 0.6;
// 1: a continuous sea (the top sheet), 0: broken banks
uniform float sea = 0.0;
uniform float clear_near = 45.0;
uniform float t = 0.0;
// the sea of mist shows only from above it: it fades as the camera comes down to it
uniform float sheet_h = 26.0;
// the land's height under the sheet (valley.py bakes it): the shore fades by
// how deep the land lies below the sheet, so spurs, tree tops and mast feet
// stand out of it, on both renderers
uniform sampler2D land : hint_default_black, filter_linear, repeat_disable;
uniform vec4 land_area = vec4(-1600.0, -1300.0, 2700.0, 1600.0);
uniform vec2 land_range = vec2(-10.0, 245.0);
uniform float has_land = 0.0;
uniform float seed = 0.0;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
#endif

varying vec3 v_world;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

void fragment() {
	vec2 p = v_world.xz * 0.006 + vec2(t * drift * 0.004, t * drift * 0.0015) + vec2(seed * 3.7, seed * 1.9);
	float n = vnoise(p) * 0.55 + vnoise(p * 2.7 + 3.1) * 0.3 + vnoise(p * 7.0 - 1.7) * 0.15;
	float bank = mix(smoothstep(0.38, 0.75, n), 1.0, sea);
	float dist = length(v_world - CAMERA_POSITION_WORLD);
	// the sea keeps well clear of the road: it lies out in the valley, seen from above
	float cn = mix(clear_near, 170.0, sea);
	float near = smoothstep(cn * 0.4, cn, dist);
	float soft = 1.0;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
	// soft where the sheet meets the hillside (depth fade over 12 m)
	float d = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	vec4 vp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
	float scene_z = -vp.z / vp.w;
	soft = clamp((scene_z + VERTEX.z) / mix(12.0, 40.0, sea), 0.0, 1.0);
#endif
	// the top of the sea: soft billows, brighter on their crowns
	ALBEDO = colour * mix(1.0, 0.86 + 0.26 * n, sea);
	float rise = mix(3.0, 8.0, sea);
	float above = smoothstep(sheet_h + rise, sheet_h + rise * 2.5 + 15.0, CAMERA_POSITION_WORLD.y);
	float shore = 1.0;
	if (has_land > 0.5) {
		vec2 luv = (v_world.xz - land_area.xy) / (land_area.zw - land_area.xy);
		float lh = mix(land_range.x, land_range.y, texture(land, luv).r);
		// a ragged shore: the noise moves the line in and out by several metres
		float depth = sheet_h - lh + 9.0 * (n - 0.5);
		shore = smoothstep(0.0, mix(5.0, 16.0, sea), depth);
	}
	ALPHA = clamp(bank * opacity * near * soft * above * shore, 0.0, 1.0);
}
