shader_type sky;
// The studio the cars are reflected in: a dark room with soft boxes. One long
// strip overhead, a tall strip each side, a low strip behind in the level colour.
// What a car's paint shows is only these shapes, so they are laid out like a
// real photo studio: long, soft edged, a different size on each side.
uniform vec3 rig_colour : source_color = vec3(0.55, 0.6, 0.7);
uniform float box_energy = 5.0;

float rect(vec2 p, vec2 half_size, float soft) {
	vec2 d = abs(p) - half_size;
	float outside = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
	return 1.0 - smoothstep(-soft, soft, outside);
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float up = clamp(d.y, -1.0, 1.0);
	vec3 col = mix(vec3(0.018, 0.02, 0.026), vec3(0.04, 0.045, 0.055), smoothstep(-0.2, 0.7, up));
	float az = atan(d.x, -d.z);
	// Overhead strip along the car.
	float top = rect(vec2(d.x, d.z + 0.1), vec2(0.22, 0.62), 0.12) * smoothstep(0.35, 0.6, up);
	col += vec3(1.0, 0.98, 0.95) * top * box_energy;
	// Tall strips on the left and right (azimuth about 80 degrees, in the front half).
	float left = rect(vec2(az + 1.35, up - 0.38), vec2(0.2, 0.3), 0.1);
	float right = rect(vec2(az - 1.2, up - 0.28), vec2(0.14, 0.34), 0.1);
	col += vec3(0.92, 0.96, 1.0) * left * box_energy * 0.8;
	col += vec3(1.0, 0.94, 0.88) * right * box_energy * 0.6;
	// A low long strip behind the car in the level colour, and a pale one in front.
	float back = rect(vec2(abs(abs(az) - 3.14159) , up - 0.12), vec2(0.9, 0.06), 0.05);
	col += rig_colour * back * box_energy * 0.9;
	float front = rect(vec2(az, up - 0.1), vec2(0.7, 0.05), 0.05);
	col += vec3(0.9, 0.95, 1.0) * front * box_energy * 0.35;
	COLOR = col;
}
