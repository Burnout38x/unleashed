// Canopy glass shared by every roster car (S12), reworked in Blade's third
// detail pass so it reads as glass, not tinted plastic:
// - clear with a light neutral tint; where the sheet is seen edge on, a faint
//   green grey (the colour of the glass's own body);
// - a strong Fresnel: looking straight through, the cabin shows; at grazing
//   angles the sheet turns into a mirror of the sky and the scene;
// - roughness near zero, so reflections stay sharp;
// - on the phone renderer (sky reflections only) and in places without probes,
//   a view dependent sky and ground gradient with a horizon line
//   (car_env.gdshaderinc), so glass never renders flat grey or black;
// - optional zones in the canopy's UV layout (use_zones, Blade): the rear glass
//   tinted darker, a shade band at the top of the windscreen, side glass a
//   touch clearer, a faint dust film outside the wiper's sweep.
// Drawn one sided: the canopy is modelled 5 mm thick, inner sheet first, so
// the far side is seen through the near side. No depth write, so the frit and
// cabin (opaque) are never hidden. Works on Forward+ and gl_compatibility.
// Lamp lenses use it too (lamp_lens.tres, tail_lens.tres).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 tint : source_color = vec4(0.020, 0.026, 0.032, 1.0);
// How much of what is behind is hidden looking straight on, and at grazing angles.
uniform float opacity_facing : hint_range(0.0, 1.0) = 0.42;
uniform float opacity_grazing : hint_range(0.0, 1.0) = 0.96;
uniform float fresnel_power = 3.5;
uniform float roughness : hint_range(0.0, 1.0) = 0.02;
// The glass body colour seen edge on (green grey), and how strongly.
uniform vec4 edge_tint : source_color = vec4(0.11, 0.17, 0.14, 1.0);
uniform float edge_strength : hint_range(0.0, 1.0) = 0.5;
// Canopy zones in UV (U across the canopy 0..1, centre 0.5; 1 - V along it, nose 0 .. tail 1).
uniform bool use_zones = false;
uniform float rear_from = 0.66;
uniform float rear_opacity = 0.62;
uniform vec4 rear_tint : source_color = vec4(0.010, 0.012, 0.014, 1.0);
uniform vec2 band_range = vec2(0.17, 0.33);
uniform float band_opacity = 0.72;
uniform vec4 band_tint : source_color = vec4(0.012, 0.030, 0.034, 1.0);
uniform float side_clearer = 0.06;
// Dust film outside the wiper sweep on the windscreen (0 = none).
uniform float dust_amount : hint_range(0.0, 0.3) = 0.0;
uniform vec4 dust_colour : source_color = vec4(0.62, 0.58, 0.52, 1.0);
// Reflection strength of the fallback gradient, per renderer (car_env).
uniform float env_strength : hint_range(0.0, 2.0) = 1.0;
// The phone renderer shows the sheet a little more (its weaker reflections alone would leave it invisible).
uniform float phone_opacity_boost : hint_range(0.0, 0.5) = 0.12;

#include "res://games/unleashed/materials/car/car_env.gdshaderinc"

void fragment() {
	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float f = pow(1.0 - ndv, fresnel_power);
	vec3 col = tint.rgb;
	float a_face = opacity_facing;
	float a_graze = opacity_grazing;
	float rough = roughness;
	float dust = 0.0;
	if (use_zones) {
		float across = abs(UV.x - 0.5) * 2.0;
		float along = 1.0 - UV.y;
		float rear = smoothstep(rear_from - 0.04, rear_from + 0.04, along);
		col = mix(col, rear_tint.rgb, rear);
		a_face = mix(a_face, rear_opacity, rear);
		float band = smoothstep(band_range.x, band_range.y, along) * (1.0 - smoothstep(band_range.y, band_range.y + 0.05, along));
		band *= 1.0 - smoothstep(0.55, 0.8, across);
		col = mix(col, band_tint.rgb, band);
		a_face = mix(a_face, band_opacity, band);
		float side = smoothstep(0.55, 0.75, across) * (1.0 - rear);
		a_face = max(a_face - side_clearer * side, 0.05);
		if (dust_amount > 0.0) {
			// two wipers parked at the base of the windscreen sweep a fan; dust lies outside it
			vec2 p = vec2((UV.x - 0.5) * 1.3, along * 2.8);
			float swept = 0.0;
			for (int k = 0; k < 2; k++) {
				vec2 pivot = vec2(k == 0 ? -0.24 : 0.30, 0.02);
				vec2 d = p - pivot;
				float r = length(d);
				float ang = atan(d.x, d.y);
				swept = max(swept, (1.0 - smoothstep(0.50, 0.56, r)) * smoothstep(-1.45, -1.30, ang) * (1.0 - smoothstep(1.30, 1.45, ang)));
			}
			float screen = 1.0 - smoothstep(0.20, 0.26, along);
			dust = dust_amount * screen * (1.0 - swept) * (0.6 + 0.4 * smoothstep(0.0, 0.1, along));
		}
	}
	// edge on, the glass shows the colour of its own body
	col = mix(col, edge_tint.rgb, edge_strength * f * f);
	ALBEDO = mix(col, dust_colour.rgb, dust);
	METALLIC = 0.0;
	ROUGHNESS = mix(rough, 0.45, dust * 3.0);
	SPECULAR = 0.55;
	ALPHA = clamp(mix(a_face, a_graze, f) + dust * 0.6 + (car_is_phone() ? phone_opacity_boost : 0.0), 0.0, 1.0);
	float envw = car_env_weight() * env_strength;
	if (envw > 0.0) {
		vec3 env = car_env(car_env_dir(NORMAL, VIEW, INV_VIEW_MATRIX), ROUGHNESS);
		// the reflection does not fade with the tint: divide out the alpha the blend applies
		float fr = car_fresnel(ndv, 0.04);
		EMISSION = phone_out(env * fr * envw / max(ALPHA, 0.2));
	}
}
