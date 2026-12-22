// Lamp emitters of the roster cars (Blade's third detail pass): light guides,
// LED rows, projector lenses, brake, reverse and indicator elements, and the
// inside of their housings.
// One material per lamp (blade_light, headlamp, tail_light, brake_light,
// reverse_light, indicator_left, indicator_right); cars/car_look.gd set_lights()
// gives each car its own copies and sets `lit` from the light states.
// Vertex colour B says which faces are the emitter (1) and how much of its glow
// falls on the housing faces round it (0..0.98), so a lit lamp glows from its
// emitter with a falloff inside its housing; R is baked occlusion.
// Unlit, the emitter shows its own pale diffuser (or tinted) surface and the
// housing its satin black, seen by reflection through the outer lens.
// Works on Forward+ and gl_compatibility (emission encoded for the phone
// renderer, car_env.gdshaderinc).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 emit_colour : source_color = vec4(0.957, 0.949, 0.929, 1.0);
// Emission energy of a lit emitter (above the glow threshold, so the tier's glow blooms it).
uniform float energy = 6.0;
// The state level the loader sets: 0 off, 1 on, above 1 brighter (a tail guide under braking).
uniform float lit : hint_range(0.0, 4.0) = 1.0;
// Indicators: blinks per second while lit (0 = steady).
uniform float blink_hz = 0.0;
// The emitter's own surface when off (a pale diffuser, a tinted LED face).
uniform vec4 off_albedo : source_color = vec4(0.55, 0.55, 0.56, 1.0);
uniform float off_roughness : hint_range(0.0, 1.0) = 0.3;
// The housing round the emitter (faces with vertex colour B below 1).
uniform vec4 housing_albedo : source_color = vec4(0.018, 0.018, 0.02, 1.0);
uniform float housing_roughness : hint_range(0.0, 1.0) = 0.42;
// How much of the emitter's light reaches the housing faces next to it.
uniform float spill = 0.22;
// A light guide is brightest seen straight on and dims towards its sides.
uniform float guide_falloff : hint_range(0.0, 1.0) = 0.45;
// LED pitch along the element (m, UV.y in metres along it; 0 = a smooth guide).
uniform float led_pitch = 0.0;

#include "res://games/unleashed/materials/car/car_env.gdshaderinc"

void fragment() {
	float glow = COLOR.b;
	float emitter = step(0.99, glow);
	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float on = lit;
	if (blink_hz > 0.0) {
		on *= smoothstep(0.45, 0.5, fract(TIME * blink_hz)) * (1.0 - smoothstep(0.95, 1.0, fract(TIME * blink_hz)));
	}
	float core = mix(1.0 - guide_falloff, 1.0, pow(ndv, 0.6));
	float leds = 1.0;
	if (led_pitch > 0.0) {
		float c = abs(fract(UV.y / led_pitch) - 0.5) * 2.0;
		leds = 0.55 + 0.45 * (1.0 - smoothstep(0.25, 0.6, c));
	}
	vec3 e = emit_colour.rgb * energy * on * mix(spill * glow * glow, core * leds, emitter);
	// an unlit emitter shows its own pale face; lit it turns towards its colour
	vec3 off_face = mix(off_albedo.rgb, emit_colour.rgb * 0.8, clamp(on, 0.0, 1.0) * 0.5);
	ALBEDO = mix(housing_albedo.rgb, off_face, emitter);
	ROUGHNESS = mix(housing_roughness, off_roughness, emitter);
	METALLIC = 0.0;
	SPECULAR = 0.5;
	AO = mix(1.0, COLOR.r, 0.8);
	AO_LIGHT_AFFECT = 0.2;
	EMISSION = phone_out(e);
}
