// Contrast adaptive sharpening over the 3D view, for the phone renderer when
// it draws the world below native resolution (it has no FSR). Sharpens soft
// edges after the bilinear upscale and backs off on edges that are already
// hard, so it does not ring or bring out noise. One screen copy and five taps.
shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D screen : hint_screen_texture, filter_linear, repeat_disable;
uniform float amount : hint_range(0.0, 1.0) = 0.35;

void fragment() {
	vec2 px = SCREEN_PIXEL_SIZE;
	vec3 e = texture(screen, SCREEN_UV).rgb;
	vec3 b = texture(screen, SCREEN_UV + vec2(0.0, -px.y)).rgb;
	vec3 d = texture(screen, SCREEN_UV + vec2(-px.x, 0.0)).rgb;
	vec3 f = texture(screen, SCREEN_UV + vec2(px.x, 0.0)).rgb;
	vec3 h = texture(screen, SCREEN_UV + vec2(0.0, px.y)).rgb;
	vec3 mn = min(e, min(min(b, d), min(f, h)));
	vec3 mx = max(e, max(max(b, d), max(f, h)));
	// AMD's CAS weight: less sharpening where local contrast is already high
	vec3 amp = sqrt(clamp(min(mn, 1.0 - mx) / max(mx, vec3(1e-4)), 0.0, 1.0));
	vec3 w = -amp / mix(8.0, 5.0, amount);
	vec3 c = (e + (b + d + f + h) * w) / (1.0 + 4.0 * w);
	COLOR = vec4(clamp(c, 0.0, 1.0), 1.0);
}
