// Lowtide Quarter's night sky: after midnight over a harbour city. A deep
// blue zenith (never black), a warm sodium glow low towards the city (north
// and west) and a cooler blue one over the harbour (south east), a broken
// cloud deck lit from below by the city, and the moon behind it. Dithered so
// the gradient never bands. No stars: the city's light hides them.
shader_type sky;

uniform vec3 zenith : source_color = vec3(0.04, 0.08, 0.21);
uniform vec3 horizon : source_color = vec3(0.12, 0.15, 0.26);
uniform vec3 city_glow : source_color = vec3(0.46, 0.25, 0.1);
uniform vec3 harbour_glow : source_color = vec3(0.1, 0.17, 0.34);
uniform vec3 city_dir = vec3(-0.6, 0.0, -0.8);   // towards the city (map north west)
uniform float glow_strength = 1.0;
uniform float haze_height = 0.18;
uniform float energy = 1.0;
// a broken cloud deck lit from below: warm over the city, cool over the water
uniform float cloud_cover = 0.6;
uniform vec3 cloud_lit : source_color = vec3(0.3, 0.22, 0.18);
uniform vec3 cloud_cool : source_color = vec3(0.12, 0.15, 0.24);
uniform float cloud_speed = 0.0015;
uniform vec3 moon_colour : source_color = vec3(0.85, 0.88, 0.95);
uniform float moon_size = 0.012;

float vhash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(vhash(i), vhash(i + vec2(1.0, 0.0)), f.x), mix(vhash(i + vec2(0.0, 1.0)), vhash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	mat2 R = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	float a = 0.5;
	float v = 0.0;
	for (int k = 0; k < 5; k++) {
		v += a * vnoise(p);
		p = R * p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return v;
}

float dither(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453) - 0.5;
}

void sky() {
	vec3 d = EYEDIR;
	float up = clamp(d.y, -1.0, 1.0);
	float t = pow(clamp(up, 0.0, 1.0), 0.45);
	vec3 col = mix(horizon, zenith, t);
	vec2 h = normalize(d.xz + vec2(1e-5));
	vec2 cd = normalize(city_dir.xz);
	float towards_city = dot(h, cd) * 0.5 + 0.5;
	float low = exp(-max(up, 0.0) / haze_height) * step(-0.25, up);
	col += city_glow * low * mix(0.35, 1.0, towards_city * towards_city) * glow_strength;
	col += harbour_glow * low * (1.0 - towards_city) * glow_strength;
	// a broader, fainter dome of light pollution above the city
	col += city_glow * 0.18 * exp(-max(up, 0.0) / 0.55) * towards_city * glow_strength;
	// the moon, softly haloed, before the clouds cross it
	float cover = 0.0;
	if (LIGHT0_ENABLED) {
		float mc = dot(d, LIGHT0_DIRECTION);
		float ang = acos(clamp(mc, -1.0, 1.0));
		col += moon_colour * (smoothstep(moon_size, moon_size * 0.8, ang) * 3.0 + exp(-ang / 0.06) * 0.12);
	}
	// clouds: a deck projected on a plane, domain warped so it reads as
	// cumulus breaking up, brighter towards the city glow
	if (up > 0.01) {
		vec2 cp = d.xz / (up + 0.08) * 1.4 + vec2(TIME * cloud_speed, 0.0);
		vec2 w = vec2(fbm(cp * 0.5 + 3.1), fbm(cp * 0.5 + 7.7)) - 0.5;
		float c = fbm(cp + w * 1.6);
		cover = smoothstep(1.0 - cloud_cover, 1.0 - cloud_cover + 0.28, c);
		float thick = smoothstep(0.5, 0.85, c);
		float lowness = 0.4 + 0.6 * exp(-up / 0.3);
		vec3 lit = mix(cloud_cool, cloud_lit, towards_city * towards_city) * lowness;
		// thick cores darker (lit only from below), thin edges catch more glow
		vec3 cloud = lit * mix(1.1, 0.7, thick) * glow_strength;
		col = mix(col, cloud + col * 0.25, cover * smoothstep(0.01, 0.1, up));
	}
	// below the horizon: the haze over the water, never a black void
	col = mix(col, horizon * 1.1 + (city_glow * 0.3 + harbour_glow * 0.3), smoothstep(0.0, -0.15, up));
	col *= energy;
	col += vec3(dither(FRAGCOORD.xy) / 255.0);
	COLOR = max(col, vec3(0.0));
}
