// The cheap ground for the race displays (ui/hud/glass.gd): no screen read, a
// soft near black gradient at the style box's tint, a hairline light edge
// when edge_colour has alpha, an optional fade to the right for bare rows.
// Used on the phone renderer and the Low preset, and for the standings rows.
shader_type canvas_item;

uniform vec2 box_size = vec2(100.0, 40.0);
uniform float radius = 8.0;
uniform vec4 edge_colour : source_color = vec4(1.0, 1.0, 1.0, 0.3);
uniform vec4 accent : source_color = vec4(0.0);
uniform float accent_w = 0.0;
// Above 0: the tint fades out from this share of the width to the right edge.
uniform float fade_right = 0.0;

varying vec2 local;

void vertex() {
	local = VERTEX;
}

float box_sdf(vec2 p, vec2 half_size, float r) {
	vec2 q = abs(p) - half_size + vec2(r);
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec4 tint = COLOR;
	vec2 half_size = box_size * 0.5;
	float r = min(radius, min(half_size.x, half_size.y));
	float d = box_sdf(local - half_size, half_size, r);
	float px = max(fwidth(d), 0.0001);
	float cover = clamp(0.5 - d / px, 0.0, 1.0);
	float g = clamp(local.y / box_size.y, 0.0, 1.0);
	// A touch lighter at the top, a touch denser at the bottom.
	float a = tint.a * mix(0.85, 1.12, g);
	if (fade_right > 0.0) {
		a *= 1.0 - smoothstep(fade_right, 1.0, clamp(local.x / box_size.x, 0.0, 1.0));
	}
	vec4 col = vec4(tint.rgb, a);
	float rim = (1.0 - smoothstep(0.0, px * 1.2, -d)) * mix(1.0, 0.35, g);
	float e = edge_colour.a * rim;
	col.rgb = mix(col.rgb, edge_colour.rgb, e / max(col.a + e, 0.001));
	col.a = col.a + e * (1.0 - col.a);
	if (accent_w > 0.0 && local.x < accent_w) {
		col = vec4(accent.rgb, 1.0);
	}
	COLOR = vec4(col.rgb, col.a * cover);
}
