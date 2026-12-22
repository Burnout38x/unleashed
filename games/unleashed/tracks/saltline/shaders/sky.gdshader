// Golden hour sky: the Poly Haven panorama turned so its sun sits where the
// scene's sun is.
//
// - the panorama is HDR data, already linear: it is read without source_color
// - a soft shoulder compresses the brightest sky (round the sun) before the
//   tone map, so the clouds keep their shape instead of flattening to white
// - near the horizon the sky fades into the place's haze colour, the same
//   colour as the fog on the ground, so distant hills melt into the sky on
//   both renderers
// - the phone renderer (Compatibility) reads a sky shader's COLOR as sRGB
//   encoded, for the background and for the light the sky gives alike (it
//   decodes it before lighting and tone mapping); measured in this engine
//   build: a sky of 0.2 gave 0.031 of ambient light there and 0.2 on
//   Forward+. So there the shader encodes its linear colour first
//   (CURRENT_RENDERER), and both renderers light and show the same sky. The
//   same holds for EMISSION in spatial shaders there (measured: an emission
//   of 0.2 shows as 46 of 255 there and 123 on Forward+)
// - a tiny triangular dither on the visible sky so the gradient never bands
//   (the phone renderer has no debanding pass of its own)
shader_type sky;

uniform sampler2D panorama : filter_linear, repeat_enable;
uniform float u_offset = 0.0;
uniform float energy = 1.0;
uniform vec3 tint = vec3(1.0);
// the light the sky gives (its radiance) is clamped so the sun disc stays out
// of it: the sun light does that job
uniform float radiance_clamp = 6.0;
// above this the visible sky is compressed smoothly towards shoulder_max
uniform float shoulder = 1.6;
uniform float shoulder_max = 4.0;
uniform vec3 haze_colour = vec3(0.93, 0.8, 0.7);
uniform float haze_strength = 0.35;
// how high above the horizon the haze reaches (sine of the angle)
uniform float haze_height = 0.12;
// on by itself on the phone renderer (CURRENT_RENDERER); the uniform can
// force it for tests
uniform bool encode_srgb = false;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

vec3 soft_shoulder(vec3 c) {
	float m = max(c.r, max(c.g, c.b));
	if (m <= shoulder) {
		return c;
	}
	float room = shoulder_max - shoulder;
	float x = m - shoulder;
	float squeezed = shoulder + room * x / (x + room);
	return c * (squeezed / m);
}

vec3 to_srgb(vec3 c) {
	// the exact inverse of the engine's sRGB decode, also above 1.0
	c = max(c, vec3(0.0));
	return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float u = atan(d.x, -d.z) / (2.0 * PI) + 0.5 + u_offset;
	float v = acos(clamp(d.y, -1.0, 1.0)) / PI;
	vec3 c = texture(panorama, vec2(u, v)).rgb * energy * tint;
	// the horizon haze, matched to the fog (below the horizon: all haze)
	float h = 1.0 - smoothstep(0.0, haze_height, d.y);
	vec3 haze = haze_colour * energy * 1.6;
	c = mix(c, haze, haze_strength * h * h);
	if (AT_CUBEMAP_PASS) {
		c = min(c, vec3(radiance_clamp));
	} else {
		c = soft_shoulder(c);
		float n = hash(FRAGCOORD.xy) + hash(FRAGCOORD.yx + 0.37) - 1.0;
		c *= 1.0 + n * 0.008;
	}
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	COLOR = to_srgb(c);
#else
	COLOR = encode_srgb ? to_srgb(c) : c;
#endif
}
