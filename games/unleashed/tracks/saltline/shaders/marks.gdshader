// The road's history as multiply decals (road_decals.png): rubber, launch
// smudges, sealed cracks, saw-cut repairs, oil drops and dust. Unshaded and
// multiplied over the lit road, so the asphalt grain underneath (1024
// texels per metre) shows through and nothing is ever lighter than the road.
// COLOR.b = strength. UV:
//   u < 1     an atlas rect
//   u >= 1    tyre rubber: u = 1 + strip + across, v = metres / 2.4, tiled
//             along the strip
// The decal is drawn a hair towards the camera along its own view ray (same
// pixels, no depth fight at any distance, on either renderer).
shader_type spatial;
// The phone renderer tonemaps inside the material pass, so a multiply decal
// of 1.0 (no change) reaches the blend as about 0.8 and every decal's whole
// footprint darkens the road (measured: a decal drawn at zero strength still
// showed its rectangle). There the decal is drawn as black blended by alpha
// instead: road * (1 - a), the same as multiplying by a grey of 1 - a.
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
render_mode blend_mix, unshaded, depth_draw_never, cull_back, fog_disabled, shadows_disabled;
#else
render_mode blend_mul, unshaded, depth_draw_never, cull_back, fog_disabled, shadows_disabled;
#endif

uniform sampler2D decals : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float decal_far = 220.0;
varying vec3 v_world;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec4 vp = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	POSITION = PROJECTION_MATRIX * vec4(vp.xyz * 0.997, 1.0);
}

void fragment() {
	vec3 m;
	if (UV.x >= 1.0) {
		float k = floor(UV.x - 1.0);
		vec2 raw = vec2((k * 128.0 + 3.0 + fract(UV.x) * 122.0) / 2048.0, fract(UV.y) * 0.5);
		vec2 g = vec2(UV.x * 122.0 / 2048.0, UV.y * 0.5);
		m = textureGrad(decals, raw, dFdx(g), dFdy(g)).rgb;
	} else {
		m = texture(decals, UV).rgb;
	}
	float dist = length(v_world - CAMERA_POSITION_WORLD);
	float fade = 1.0 - smoothstep(decal_far * 0.55, decal_far, dist);
	// the road shader now draws its own rubber, skids, repairs and sealant
	// (road_body.gdshaderinc): these older decals stay as a lighter layer of
	// history, broken up so no stamp repeats
	// per atlas kind (palette.DECALS): saw-cut repairs are gone (the road
	// draws its own), long sealed joints and cross cracks are faint, oil,
	// stains, launch smudges and tyre ribbons stay
	float keep = 0.6;
	if (UV.x < 1.0) {
		bool right = UV.x >= 0.5;
		if (right && UV.y <= 0.5) {
			keep = 0.0;                       // patch
		} else if (right) {
			keep = 0.2;                       // crack_long, seam
		} else if (UV.y < 0.25) {
			keep = 0.55;                      // oil
		} else if (UV.y < 0.5) {
			keep = 0.35;                      // crack_cross
		} else {
			keep = UV.x < 0.25 ? 0.6 : 0.5;   // tyre cells, stain, launch
		}
	}
	float h = fract(sin(dot(floor(v_world.xz / 3.0), vec2(127.1, 311.7))) * 43758.5453);
	float k = clamp(COLOR.b, 0.0, 1.0) * fade * keep * mix(0.6, 1.0, h);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	// m is display space here: its darkening in linear terms
	float lm = pow(dot(m, vec3(0.3, 0.5, 0.2)), 2.2);
	ALBEDO = vec3(0.0);
	// the blend runs on display values: the linear factor 1 - k (1 - lm)
	// is its 1 / 2.2 power there
	ALPHA = 1.0 - pow(1.0 - k * (1.0 - lm), 1.0 / 2.2);
#else
	ALBEDO = mix(vec3(1.0), m, k);
#endif
}
