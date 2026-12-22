// Harbour, lock and canal water (water). Dark blue-green, with a slow swell
// drawn from the macro noise; smooth enough that screen space reflections
// double the lamps and windows on desktop. On top, for every renderer:
// - the night sky as the ripples see it (the blue dome and the warm city
//   glow low on the horizon), so open water is never a black hole;
// - the far skyline's lights broken into vertical columns by the ripples:
//   a few hundred thin columns of warm and cool light, by bearing round the
//   viewer, strongest towards the city and only where the reflected ray
//   grazes the horizon (desktop halves them: screen space reflections carry
//   the real ones);
// - the street lamps along the quay read from the light map a few metres
//   towards the camera and smeared into long streaks.
shader_type spatial;
render_mode cull_back;
#include "res://games/unleashed/tracks/terrace/shaders/common.gdshaderinc"

uniform sampler2D macro : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 deep : source_color = vec3(0.02, 0.035, 0.045);
uniform float wave_speed = 0.02;
uniform float streak_strength = 0.6;
// swell size: 1 for the harbour; smaller for the park's boating pond
uniform float ripple_scale = 1.0;
uniform float sky_strength = 0.35;
uniform float skyline_strength = 1.0;
uniform vec3 skyline_warm : source_color = vec3(1.0, 0.72, 0.4);
uniform vec3 skyline_cool : source_color = vec3(0.6, 0.78, 1.0);

void vertex() {
	COMMON_VERTEX
}

void fragment() {
	vec2 p = v_world.xz;
	vec2 t = vec2(TIME * wave_speed, TIME * wave_speed * 0.7);
	vec4 a = texture(macro, p / (23.0 * ripple_scale) + t);
	vec4 b = texture(macro, p / (9.0 * ripple_scale) - t * 1.3 + vec2(0.3, 0.1));
	vec4 c = texture(macro, p / (2.3 * ripple_scale) + t * 2.1 + vec2(0.7, 0.2));
	vec2 slope = (vec2(a.r, b.g) - 0.5) * 0.35 + (vec2(a.b, b.r) - 0.5) * 0.15 + (vec2(c.g, c.b) - 0.5) * 0.12;
	vec3 nw = normalize(vec3(slope.x, 1.0, slope.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	ALBEDO = deep;
	ROUGHNESS = 0.06;
	METALLIC = 0.0;
	SPECULAR = 0.5;
	vec3 to_cam = CAMERA_POSITION_WORLD - v_world;
	vec3 V = normalize(-to_cam);
	vec3 R = reflect(V, nw);
	R.y = abs(R.y);
	float fres = mix(0.02, 1.0, pow(1.0 - clamp(dot(normalize(to_cam), nw), 0.0, 1.0), 5.0));
	// the sky as the ripples see it
	vec3 col = night_sky_seen(R) * sky_strength * fres;
	// the skyline's lights: thin columns by bearing, broken by the ripples
	{
		float bearing = atan(R.x, R.z);
		float k = bearing * 140.0;
		float id = floor(k);
		float h = hash12(vec2(id, 3.7));
		float lit = step(0.55, h);
		float across = abs(fract(k) - 0.5) * 2.0;
		float thin = 1.0 - smoothstep(0.2, 0.9, across);
		vec2 hd = normalize(R.xz + vec2(1e-5));
		float tc = dot(hd, normalize(refl_city_dir.xz)) * 0.5 + 0.5;
		float graze = exp(-R.y / 0.05);
		float broken = smoothstep(0.45, 0.75, c.r * 0.6 + b.b * 0.5);
		vec3 tint = mix(skyline_cool, skyline_warm, step(0.35, hash12(vec2(id, 9.1))));
		float s = lit * thin * graze * broken * (0.25 + 0.75 * tc) * (0.4 + 0.6 * hash12(vec2(id, 1.3)));
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
		s *= 0.5;
#endif
		col += tint * s * skyline_strength * 0.35;
	}
	// lamp streaks: the light along the line to the camera, near the edge
	vec2 dir = normalize(to_cam.xz + vec2(1e-4));
	vec3 glow = vec3(0.0);
	for (int k = 1; k <= 3; k++) {
		vec3 q = v_world + vec3(dir.x, 0.0, dir.y) * (float(k) * 3.0) + vec3(slope.x, 0.0, slope.y) * 6.0;
		glow += street_light(q, 0.0);
	}
	float fr3 = pow(1.0 - clamp(dot(normalize(to_cam), vec3(0.0, 1.0, 0.0)), 0.0, 1.0), 3.0);
	col += glow * streak_strength * 0.16 * (0.3 + fr3) * smoothstep(0.35, 0.7, b.b + a.g * 0.4);
	EMISSION = col + night_ambient * 0.5;
}
