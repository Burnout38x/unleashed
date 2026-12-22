// Brine pools: salt-works brine, coloured by the algae that live in it, in
// a pan lined with salt crystals. UV = metres to the nearest pond edge along
// each axis; COLOR.b = the pond's tint (deep rose to coral to pale pink).
// From the edge in: a rim of white crystal crust at the waterline (broken,
// with crystal facets in its normal), then pale shallows where the crystal
// floor shows through, deepening to the pond's full colour in the middle.
// Very smooth water, so the sky does the reflections.
shader_type spatial;
render_mode cull_back;
#include "res://games/unleashed/tracks/saltline/shaders/common.gdshaderinc"

uniform vec3 rose : source_color = vec3(0.7, 0.22, 0.36);
uniform vec3 coral : source_color = vec3(0.82, 0.38, 0.34);
uniform vec3 pale : source_color = vec3(0.88, 0.58, 0.6);
uniform vec3 crystal : source_color = vec3(0.93, 0.91, 0.89);
uniform sampler2D waves : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D crust : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro : hint_default_white, filter_linear_mipmap, repeat_enable;

void vertex() {
	COMMON_VERTEX
}

void fragment() {
	COMMON_SUN(1.0)
	float t = COLOR.b;
	vec3 c = t < 0.5 ? mix(rose, coral, t * 2.0) : mix(coral, pale, (t - 0.5) * 2.0);
	float dist = length(v_world - CAMERA_POSITION_WORLD);
	float fade = 1.0 - smoothstep(25.0, 110.0, dist);
	vec4 m = texture(macro, v_world.xz / 37.0);
	float e = min(UV.x, 1.0 - UV.y);                 // metres from the bank (glTF flips v)
	vec4 cr = texture(crust, v_world.xz / 1.7);      // crystal floor and facets
	vec4 cr2 = texture(crust, v_world.xz / 6.0 + 0.3);
	// the crystal rim: irregular, 0.3 to 1.5 m wide
	float rim_w = 0.3 + 1.2 * m.r + 0.4 * cr2.a;
	float rim = 1.0 - smoothstep(rim_w - 0.08, rim_w + 0.08, e);
	// depth: shallow at the bank, full colour 6 to 10 m in
	float depth = smoothstep(rim_w, rim_w + 6.0 + 4.0 * m.g, e);
	vec3 shallow = mix(crystal, pale * 1.05, 0.55) * mix(0.92, 1.04, cr.a);
	vec3 deep = c * mix(0.62, 0.78, m.b);
	vec3 water = mix(shallow, deep, depth);
	// the crystal floor shows through the shallows
	water = mix(water, crystal * 0.95, cr.a * (1.0 - depth) * 0.35);
	vec3 col = mix(water, crystal * mix(0.9, 1.02, cr.a), rim);
	ALBEDO = col * 0.85;
	ROUGHNESS = mix(0.04, 0.55, rim);
	SPECULAR = 0.45;
	vec3 wn = texture(waves, v_world.xz / 9.0 + TIME * 0.004).rgb;
	NORMAL_MAP = mix(mix(vec3(0.5, 0.5, 1.0), wn, 0.08 * fade), cr.rgb, rim * (0.15 + 0.25 * fade));
}
