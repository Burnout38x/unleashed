// Distant ranges. COLOR.b = layer (0 near hills, 0.5 middle range, 1 high
// range). Form comes from the ridged geometry with smooth normals; here:
// bare rock on the steep faces, pale sediment and scree on the gentle ones,
// strata in bands, gullies down the slopes, and each layer a little bluer
// and paler than the one in front (aerial perspective in the material, so
// the layers read apart even before the fog), fading at the foot into a
// soft horizon haze.
// The engine fog is off here: at 4 to 11 km it washed the ranges to one flat
// pale silhouette. The air between is drawn by this shader instead, lighter
// (about a third of the light at 4 km, a little over half at 10 km), warm
// and bright towards the sun and cooler away from it, so the ridges keep
// their lit and shadowed faces and the three layers stand apart.
shader_type spatial;
render_mode cull_disabled, fog_disabled;
#include "res://games/unleashed/tracks/saltline/shaders/common.gdshaderinc"

uniform vec3 rock : source_color = vec3(0.27, 0.21, 0.19);
uniform vec3 sediment : source_color = vec3(0.55, 0.45, 0.37);
uniform vec3 far_tint : source_color = vec3(0.6, 0.6, 0.68);
uniform vec3 haze : source_color = vec3(0.72, 0.68, 0.7);
uniform vec3 air_sun : source_color = vec3(0.95, 0.8, 0.66);
uniform vec3 air_away : source_color = vec3(0.7, 0.72, 0.8);
uniform float air_energy = 1.0;
uniform float air_max = 0.72;
uniform float air_scale = 5000.0;
uniform sampler2D macro : hint_default_white, filter_linear_mipmap, repeat_enable;

void vertex() {
	COMMON_VERTEX
}

void fragment() {
	v_sun = 1.0;
	float layer = COLOR.b;
	vec3 n = normalize(v_wnormal);
	float steep = smoothstep(0.2, 0.55, 1.0 - n.y);
	vec4 m = texture(macro, v_world.xz / 1800.0);
	vec4 m2 = texture(macro, v_world.xz / 420.0 + 0.3);
	vec4 m3 = texture(macro, v_world.xz / 130.0 + 0.61);
	float strata = 0.5 + 0.5 * sin(v_world.y / 38.0 + m.r * 6.0);
	float strata2 = 0.5 + 0.5 * sin(v_world.y / 9.0 + m2.g * 4.0);
	// gullies: dark runs straight down the slope, branching at the top
	vec2 down = normalize(n.xz + vec2(1e-4));
	vec2 across = vec2(-down.y, down.x);
	float g1 = texture(macro, vec2(dot(v_world.xz, across) / 70.0, v_world.y / 600.0)).b;
	float g2 = texture(macro, vec2(dot(v_world.xz, across) / 23.0 + 0.4, v_world.y / 200.0)).r;
	float gully = (smoothstep(0.58, 0.78, g1) * 0.7 + smoothstep(0.62, 0.8, g2) * 0.4) * steep;
	// scree fans: paler, below the steep faces
	float scree = smoothstep(0.35, 0.15, steep) * smoothstep(0.45, 0.7, m2.b);
	vec3 rk = TO_LIN(rock) * mix(0.75, 1.15, strata) * mix(0.9, 1.06, strata2);
	vec3 sd = TO_LIN(sediment) * mix(0.85, 1.1, m2.g) * mix(0.92, 1.05, m3.r);
	vec3 col = mix(sd, rk, steep);
	col = mix(col, TO_LIN(sediment) * 1.12, scree * 0.6);
	col *= 1.0 - 0.45 * gully;
	// sparse dark scrub on the gentle slopes
	col *= 1.0 - 0.25 * smoothstep(0.6, 0.8, m3.g) * (1.0 - steep);
	col *= mix(0.82, 1.06, m.a);
	col = mix(col, TO_LIN(far_tint), layer * 0.25);
	float foot = 1.0 - smoothstep(0.0, 90.0 + 160.0 * layer, v_world.y);
	col = mix(col, TO_LIN(haze), foot * (0.1 + 0.15 * layer));
	// aerial perspective: light scattered into the view by the air in front
	vec3 to_cam = v_world - CAMERA_POSITION_WORLD;
	float dist = length(to_cam);
	float air = air_max * (1.0 - exp(-dist / air_scale));
#ifdef PHONE_RENDERER
	air = min(air + 0.24, 0.9);   // the phone's display space mix reads darker
	col = mix(col, vec3(dot(col, vec3(0.3, 0.55, 0.15))), 0.45);   // and more saturated
#endif
	float sunward = pow(clamp(dot(normalize(to_cam), normalize(sun_dir)) * 0.5 + 0.5, 0.0, 1.0), 3.0);
	vec3 air_col = mix(TO_LIN(air_away), TO_LIN(air_sun), sunward);
	ALBEDO = TO_OUT(col * (1.0 - air));
	EMISSION = air_col * air * air_energy;
	ROUGHNESS = 0.95;
	SPECULAR = 0.2;
	// broken relief: the ridges' facets catch the low sun
	NORMAL_MAP = vec3(0.5 + (g2 - 0.5) * 0.8 * steep, 0.5 + (m3.b - 0.5) * 0.6, 1.0);
}
