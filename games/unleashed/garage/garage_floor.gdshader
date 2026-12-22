shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled;
// The showroom floor, one plane: a dark wet surface that lets the mirrored car
// under it show through (more near the car, less far away), a turntable disc
// with fine ticks that turn with the car, a rim in the level colour and a pool
// of that colour on the floor. Alpha blended black darkens it; it never multiplies.
uniform vec3 floor_colour : source_color = vec3(0.012, 0.014, 0.019);
uniform vec3 rim_colour : source_color = vec3(0.55, 0.6, 0.7);
uniform float disc_radius = 3.1;
uniform float yaw = 0.0;
uniform float reflection = 0.3;
uniform float rim_energy = 1.0;
uniform float shadow_amount = 0.5;

varying vec3 local;

void vertex() {
	local = VERTEX;
}

void fragment() {
	vec2 p = local.xz;
	float r = length(p);
	float inside = 1.0 - smoothstep(disc_radius - 0.02, disc_radius + 0.02, r);
	// How much of the mirrored car shows: more near the car, none far away.
	float show = reflection * (1.0 - smoothstep(1.5, 9.0, r)) * mix(0.55, 1.0, inside);
	// The surface the reflection is seen through.
	vec3 base = floor_colour * mix(1.0, 1.7, inside);
	float cy = cos(yaw);
	float sy = sin(yaw);
	vec2 q = vec2(p.x * cy - p.y * sy, p.x * sy + p.y * cy);
	float ang = atan(q.x, q.y);
	float tick_cell = 6.2831853 / 120.0;
	float tick = smoothstep(0.30, 0.0, abs(fract(ang / tick_cell + 0.5) - 0.5) * 2.0 - 0.7);
	float tick_band = smoothstep(disc_radius - 0.34, disc_radius - 0.3, r) * (1.0 - smoothstep(disc_radius - 0.12, disc_radius - 0.1, r));
	vec3 col = base + vec3(0.05, 0.055, 0.065) * tick * tick_band * inside;
	// Rim: a thin bright ring and a soft glow outside it.
	float ring = exp(-pow((r - disc_radius) / 0.035, 2.0));
	float glow = exp(-pow((r - disc_radius) / 0.55, 2.0)) * 0.22;
	col += rim_colour * (ring * 1.6 + glow) * rim_energy;
	// The pool of coloured light under the ceiling rig.
	float pool = exp(-r * r / 22.0) * 0.07;
	col += rim_colour * pool * rim_energy;
	// Contact shadow, an ellipse along the car (the car is 4.2 m long).
	vec2 s = vec2(q.x / 1.15, q.y / 2.5);
	float sh = exp(-dot(s, s) * 1.6);
	col *= 1.0 - sh * shadow_amount;
	float alpha = clamp(1.0 - show * (1.0 - sh * 0.6), 0.0, 1.0);
	alpha = max(alpha, ring * 0.9 + glow);
	// Far out the floor fades into the dark room.
	alpha *= 1.0 - smoothstep(10.0, 19.0, r);
	ALBEDO = col;
	ALPHA = alpha;
}
