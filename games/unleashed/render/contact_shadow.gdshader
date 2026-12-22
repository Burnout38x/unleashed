// The cheap contact shadow: a soft dark patch on the ground under a car or a
// prop, multiplied over what is there. Stands in for ambient occlusion where
// the renderer has none (phones) and grounds cars on every tier. No texture,
// a smooth falloff with no hard rim, so it neither shimmers nor bands.
shader_type spatial;
// The phone renderer tonemaps inside the material pass, so a multiply of 1.0
// reaches the blend as about 0.8 and the whole quad would darken: there the
// patch is black blended by alpha (the same darkening, in display values).
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
#else
render_mode unshaded, blend_mul, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
#endif

uniform float strength : hint_range(0.0, 1.0) = 0.6;
// the inner part of the patch that stays fully dark (0..1 of its half size)
uniform float core = 0.35;

void fragment() {
	// UV 0..1 across the quad: a rounded rectangle falloff
	vec2 q = abs(UV * 2.0 - 1.0);
	q = max(q - core, 0.0) / (1.0 - core);
	float d = length(q);
	float a = 1.0 - smoothstep(0.0, 1.0, d);
	a *= a;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	ALBEDO = vec3(0.0);
	ALPHA = 1.0 - pow(1.0 - strength * a, 1.0 / 2.2);
#else
	ALBEDO = vec3(1.0 - strength * a);
#endif
}
