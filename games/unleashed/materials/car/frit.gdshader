// The black ceramic band printed round the edge of the canopy glass (S12):
// solid at the edge, then a field of dots that shrink to nothing. UV.x runs
// along the edge in metres; 1 - UV.y is the distance from the edge in metres
// (glTF flips V on export).
// Alpha scissor (discard), so it is drawn with the opaque parts on both renderers.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 albedo : source_color = vec4(0.006, 0.006, 0.007, 1.0);
uniform float roughness : hint_range(0.0, 1.0) = 0.35;
uniform float solid_width = 0.030;
uniform float band_width = 0.052;
uniform float dot_pitch = 0.0045;

void fragment() {
	float d = 1.0 - UV.y;
	if (d > solid_width) {
		vec2 cell = vec2(UV.x, d) / dot_pitch;
		float t = clamp((d - solid_width) / max(band_width - solid_width, 1e-4), 0.0, 1.0);
		// dots smaller than about three pixels would alias into a saw edge:
		// draw a clean edge where the dots cover half instead
		if (length(fwidth(cell)) > 0.33) {
			if (t > 0.42) {
				discard;
			}
		} else {
			vec2 c = fract(cell) - 0.5;
			float r = 0.62 * (1.0 - t);
			if (length(c) > r) {
				discard;
			}
		}
	}
	ALBEDO = albedo.rgb;
	ROUGHNESS = roughness;
	SPECULAR = 0.3;
}
