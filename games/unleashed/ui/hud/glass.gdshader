// Frosted glass for the race displays (ui/hud/glass.gd): the frame behind the
// panel, blurred through the screen texture's mipmaps, tinted near black, a
// soft light sheen at the top and a hairline light edge. Desktop renderer only.
// The panel's style box draws a plain rectangle; the rounded shape, its edge
// and its smooth border are drawn here from the panel's own coordinates.
// Screen reads: docs.godotengine.org/en/stable/tutorials/shaders/screen-reading_shaders.html
// (hint_screen_texture with a mipmap filter; textureLod above 0 blurs; the
// screen is copied once, for the first item that reads it).
shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform vec2 box_size = vec2(100.0, 40.0);
uniform float radius = 8.0;
uniform float blur_lod = 3.5;
uniform vec4 edge_colour : source_color = vec4(1.0, 1.0, 1.0, 0.3);
uniform vec4 sheen_colour : source_color = vec4(1.0, 1.0, 1.0, 0.07);
// A bar down the left side (calls): its colour and width (0 = none).
uniform vec4 accent : source_color = vec4(0.0);
uniform float accent_w = 0.0;
// 1 = a full panel; above 0 and below 1, the tint fades out to the right (bare rows).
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
	// A small cross of taps over the mip level smooths the blur's blocks.
	vec2 step_uv = SCREEN_PIXEL_SIZE * exp2(blur_lod) * 0.75;
	vec3 back = textureLod(screen_tex, SCREEN_UV, blur_lod).rgb * 0.4;
	back += textureLod(screen_tex, SCREEN_UV + vec2(step_uv.x, 0.0), blur_lod).rgb * 0.15;
	back += textureLod(screen_tex, SCREEN_UV - vec2(step_uv.x, 0.0), blur_lod).rgb * 0.15;
	back += textureLod(screen_tex, SCREEN_UV + vec2(0.0, step_uv.y), blur_lod).rgb * 0.15;
	back += textureLod(screen_tex, SCREEN_UV - vec2(0.0, step_uv.y), blur_lod).rgb * 0.15;
	float a = tint.a;
	if (fade_right > 0.0) {
		float t = clamp(local.x / box_size.x, 0.0, 1.0);
		a *= 1.0 - smoothstep(fade_right, 1.0, t);
	}
	vec3 col = mix(back, tint.rgb, a);
	// Soft inner gradient: a little light at the top, none at the bottom.
	float g = 1.0 - clamp(local.y / box_size.y, 0.0, 1.0);
	col = mix(col, sheen_colour.rgb, sheen_colour.a * g * g);
	// Hairline edge, strongest along the top.
	float rim = 1.0 - smoothstep(0.0, px * 1.2, -d);
	float top = mix(0.35, 1.0, g);
	col = mix(col, edge_colour.rgb, edge_colour.a * rim * top);
	if (accent_w > 0.0 && local.x < accent_w) {
		col = accent.rgb;
	}
	// Where the tint fades out, so does the glass (the frame shows through unblurred).
	float shown = fade_right > 0.0 ? clamp(a / max(tint.a, 0.001), 0.0, 1.0) : 1.0;
	COLOR = vec4(col, cover * shown);
}
