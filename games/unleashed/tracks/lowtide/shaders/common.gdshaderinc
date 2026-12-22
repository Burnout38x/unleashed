// Lowtide Quarter: shared night lighting for every surface of the place.
//
// The street light is baked from above into lightmap.png (written by
// art_src/tracks/lowtide/make_lightmap.py from every lamp in the scene):
// value = sqrt(E / lm_scale) over the map rectangle lm_rect = (x0, y1, w, h)
// (map metres; Godot z = -y). A surface adds ALBEDO * street_light() as
// emission, weighted by its vertex colour alpha (1 in the open, 0 under the
// underpass roof, which uses tunnel_light instead: LED strips every 4 m).
// Both renderers draw it the same way, at no cost in real lights.

uniform sampler2D lightmap : hint_default_black, filter_linear, repeat_disable;
uniform vec4 lm_rect = vec4(-330.0, 900.0, 1660.0, 1200.0);
uniform float lm_scale = 6.0;
uniform float lm_strength = 1.0;
uniform vec3 night_ambient : source_color = vec3(0.012, 0.014, 0.02);
uniform vec3 tunnel_light : source_color = vec3(0.85, 0.9, 1.0);
uniform float tunnel_strength = 1.4;
uniform float detail_far = 60.0;

// On the phone renderer (Compatibility) the facades came out as if their
// colour were decoded from sRGB twice: a flat emission of 0.25 drawn by
// facade.gdshader read 62 (0.25^2.2) there and 123 on the Mobile renderer,
// so every facade was dark and over saturated. facade.gdshader ends with
// ALBEDO = PHONE_OUT(ALBEDO); EMISSION = PHONE_OUT(EMISSION); which encodes
// them on that renderer only (measured: 122 against 123, and a whole facade
// 66 against 63). The road, ground, kerb, paint, wall, props and signs
// already matched the Mobile renderer, so they do not use it.
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
#define PHONE_OUT(c) pow(max(c, vec3(0.0)), vec3(1.0 / 2.2))
#else
#define PHONE_OUT(c) (c)
#endif

varying vec3 v_world;
varying vec3 v_wnormal;

#define COMMON_VERTEX v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; v_wnormal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);

vec3 street_light(vec3 p, float h) {
	vec2 uv = vec2((p.x - lm_rect.x) / lm_rect.z, (lm_rect.y + p.z) / lm_rect.w);
	vec3 t = texture(lightmap, uv).rgb;
	float inside = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
	return t * t * lm_scale * lm_strength * inside * exp(-max(h - 2.5, 0.0) / 6.0);
}

// light under the underpass roof: cool LED strips every 4 m along the lap (s)
vec3 tunnel_lit(float s) {
	float f = fract(s / 4.0);
	float strip = 0.55 + 0.45 * smoothstep(0.5, 0.0, abs(f - 0.5) * 2.0 - 0.5);
	return tunnel_light * tunnel_strength * strip;
}

// light a surface receives: the light map in the open, the strips in the
// underpass; a = the vertex colour alpha
vec3 night_light(vec3 p, float h, float a, float s) {
	return mix(tunnel_lit(s), street_light(p, h), a) + night_ambient;
}

// The driving surfaces' floor between the lamps: a cool moonlit fill that
// only rises where the street light falls away, so the lane, its edges and
// the next bend read at every tier while the lamp pools keep their contrast.
// Road, kerb, paint and ground use it; lighting/road_light_check.gd keeps it
// honest round the lap.
uniform vec3 gap_fill : source_color = vec3(0.6, 0.66, 0.82);
uniform float gap_fill_strength = 0.55;

// the phone renderer has no screen space or probe sheen on the wet road, so
// its floor between the lamps is lifted more (race_light_check.gd measures it)
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
const float GAP_FILL_RENDERER = 2.6;
#else
const float GAP_FILL_RENDERER = 1.0;
#endif

vec3 with_gap_fill(vec3 lit) {
	float l = dot(lit, vec3(0.2126, 0.7152, 0.0722));
	return lit + gap_fill * gap_fill_strength * GAP_FILL_RENDERER * (1.0 - smoothstep(0.0, 0.6, l));
}

float detail_fade_at(vec3 p, vec3 cam) {
	return 1.0 - smoothstep(detail_far * 0.35, detail_far, length(p - cam));
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// value noise and a rotated fbm in world metres: no grid, no repeat
float lt_vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), f.x),
			mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), f.x), f.y);
}

float lt_fbm3(vec2 p) {
	mat2 R = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	float v = 0.5 * lt_vnoise(p);
	p = R * p * 2.07 + vec2(5.3, 1.7);
	v += 0.3 * lt_vnoise(p);
	p = R * p * 2.11 + vec2(-2.9, 8.1);
	v += 0.2 * lt_vnoise(p);
	return v;
}

// The night sky as a reflection sees it (the same keys as sky.gdshader, set
// from place.json by lighting/lowtide_lighting.gd): a deep blue dome, a warm
// city glow low towards the city and a cool one over the harbour. Used by the
// wet road and the water where the renderer has no reflections to give.
uniform vec3 refl_zenith : source_color = vec3(0.04, 0.08, 0.21);
uniform vec3 refl_horizon : source_color = vec3(0.12, 0.15, 0.26);
uniform vec3 refl_city : source_color = vec3(0.46, 0.25, 0.1);
uniform vec3 refl_harbour : source_color = vec3(0.1, 0.17, 0.34);
uniform vec3 refl_city_dir = vec3(-0.6, 0.0, -0.8);

vec3 night_sky_seen(vec3 R) {
	float up = max(R.y, 0.0);
	vec3 col = mix(refl_horizon, refl_zenith, pow(up, 0.45));
	vec2 h = normalize(R.xz + vec2(1e-5));
	float tc = dot(h, normalize(refl_city_dir.xz)) * 0.5 + 0.5;
	float low = exp(-up / 0.18);
	return col + (refl_city * mix(0.35, 1.0, tc * tc) + refl_harbour * (1.0 - tc)) * low;
}

#ifdef LOWTIDE_HEAD
// The watched car's headlights, drawn into the surfaces rather than cast by
// real lights (the phone renderer's per object light limit would push street
// lamps out, and a real cone on near black wet asphalt lit buildings more
// than the road). place.gd sets head_pos (the nose, at road height) and
// head_dir (the heading, flat) on every material that has them each frame;
// head_on is 0 when no car is watched. The pool starts 3 m ahead, is full
// from 6 m, fades out from 30 to 48 m, and widens with distance like a pair
// of dipped beams, its sides soft.
uniform vec3 head_pos = vec3(0.0, -1000.0, 0.0);
uniform vec3 head_dir = vec3(0.0, 0.0, -1.0);
uniform float head_on = 0.0;
uniform vec3 head_colour : source_color = vec3(1.0, 0.94, 0.84);
uniform float head_strength = 4.0;

vec3 head_beam(vec3 p) {
	if (head_on <= 0.0) {
		return vec3(0.0);
	}
	vec3 d = p - head_pos;
	vec2 f = normalize(head_dir.xz + vec2(1e-5));
	float along = dot(d.xz, f);
	float lat = abs(d.x * f.y - d.z * f.x);
	float reach = smoothstep(3.0, 7.0, along) * (1.0 - smoothstep(30.0, 48.0, along));
	float half_w = 1.6 + along * 0.3;
	float cone = 1.0 - smoothstep(half_w * 0.55, half_w * 1.25, lat);
	float height = 1.0 - smoothstep(0.6, 3.5, d.y);
	float fall = 1.0 / (1.0 + along * 0.045);
	return head_colour * head_strength * head_on * reach * cone * height * fall;
}

// A surface's night light with the gap fill and the headlights: the beam
// counts most where the street light is weakest (under a lamp it hardly
// shows, as on a real lit street), so the lit stretches never turn grey.
vec3 lit_with_head(vec3 lit, vec3 p) {
	float l = dot(lit, vec3(0.2126, 0.7152, 0.0722));
	// the brightest lamp pools are eased down a little, so a run under a
	// lit canopy stays a night road, not a grey one
	vec3 eased = lit / (1.0 + 1.6 * max(l - 0.2, 0.0));
	return with_gap_fill(eased) + head_beam(p) * (1.0 - 0.8 * smoothstep(0.04, 0.45, l));
}
#endif
