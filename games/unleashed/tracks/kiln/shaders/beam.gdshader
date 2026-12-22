// The pier light's beam: two crossed cards along +x from the lamp, added to
// the scene (no depth writes), fading with distance from the lamp and at its
// edges, so the haze seems to catch it. UV: x = metres along / length (0 at
// the lamp), y = 0..1 across. place.gd turns it once every 6 seconds.
shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec3 beam_colour : source_color = vec3(0.85, 0.9, 1.0);
uniform float strength = 0.25;

void fragment() {
	float along = clamp(UV.x, 0.0, 1.0);
	float across = abs(UV.y - 0.5) * 2.0;
	float a = (1.0 - along) * (1.0 - along) * (1.0 - smoothstep(0.0, 1.0, across)) * (1.0 - smoothstep(0.0, 1.0, across)) * smoothstep(0.0, 0.04, along);
	// fade where the card is seen edge on (no hard lines)
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	ALBEDO = beam_colour * strength * a * smoothstep(0.05, 0.4, facing);
}
