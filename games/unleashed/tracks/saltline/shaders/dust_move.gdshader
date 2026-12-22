// Saltline: how the airborne salt dust moves (dressing/air.gd). Every
// particle lives in world space inside a square box round the camera
// (`centre`, its x and z, with the ground's height under the camera as y).
// It drifts with the steady crosswind, gusting and curling a little, and
// wraps to the far side of the box when it leaves, so the box is always full
// and the dust streams past as the car moves. The wrap happens at the box's
// edge, where the draw shader (dust.gdshader) has already faded it out.
//
// CUSTOM: x = size (m), y = age (0..1 of its life), z = height above the
// ground (m), w = a random number of its own.
shader_type particles;
render_mode disable_velocity, disable_force;

uniform vec3 centre = vec3(0.0);
uniform vec3 wind = vec3(4.2, 0.0, 1.6);
uniform float box = 80.0;          // half size of the box (m)
uniform float h_lo = 0.0;          // height above the ground (m)
uniform float h_hi = 4.0;
uniform float h_bias = 1.6;        // > 1 keeps most of it near the ground
uniform float size_lo = 2.5;
uniform float size_hi = 7.0;
uniform float turb = 1.0;          // gust and curl strength

float hash(uint n) {
	n = (n << 13u) ^ n;
	n = n * (n * n * 15731u + 789221u) + 1376312589u;
	return float(n & 0x7fffffffu) / float(0x7fffffff);
}

void start() {
	uint s = NUMBER * 747796405u + RANDOM_SEED * 2891336453u + INDEX * 277803737u;
	float r1 = hash(s);
	float r2 = hash(s + 1u);
	float r3 = hash(s + 2u);
	float r4 = hash(s + 3u);
	float r5 = hash(s + 4u);
	vec2 xz = (vec2(r1, r2) * 2.0 - 1.0) * box;
	float h = mix(h_lo, h_hi, pow(r3, h_bias));
	TRANSFORM = mat4(1.0);
	TRANSFORM[3].xyz = vec3(centre.x + xz.x, centre.y + h, centre.z + xz.y);
	CUSTOM = vec4(mix(size_lo, size_hi, r4 * r4), 0.0, h, r5);
	COLOR = vec4(1.0);
}

void process() {
	CUSTOM.y = clamp(CUSTOM.y + DELTA / max(LIFETIME, 0.01), 0.0, 1.0);
	vec3 p = TRANSFORM[3].xyz;
	float ph = CUSTOM.w * 40.0;
	// gusts sweep across the flat with the wind; each mote curls on its own
	float gust = 0.8 + 0.22 * sin(TIME * 0.31 + dot(p.xz, vec2(0.011, 0.007)))
			+ 0.12 * sin(TIME * 0.93 + dot(p.xz, vec2(-0.023, 0.031)));
	vec3 w = wind * mix(1.0, gust, turb);
	w.x += sin(TIME * 0.7 + ph) * 0.35 * turb;
	w.z += cos(TIME * 0.6 + ph * 1.3) * 0.35 * turb;
	p.xz += w.xz * DELTA;
	CUSTOM.z = clamp(CUSTOM.z + sin(TIME * 0.45 + ph * 0.7) * 0.12 * turb * DELTA, h_lo, h_hi + 0.5);
	vec2 rel = mod(p.xz - centre.xz + box, 2.0 * box) - box;
	p.xz = centre.xz + rel;
	p.y = centre.y + CUSTOM.z;
	TRANSFORM[3].xyz = p;
}
