// Haze halos round the lamp heads: one camera facing card per lamp, added to
// the scene. Every corner of a card sits on the lamp (VERTEX) and UV2 holds
// its corner (-1..1) times the halo radius in metres, so the card is spread
// in view space here. COLOR is the lamp's colour; COLOR.a its strength.
// Soft radial falloff, dithered against banding; fades out close to the
// camera so it never fills the screen.
shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform float strength = 0.22;
uniform float near_fade = 6.0;

varying vec2 corner;
varying float dist;

void vertex() {
	vec4 vc = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	corner = sign(UV2);
	vc.xy += UV2;
	dist = -vc.z;
	POSITION = PROJECTION_MATRIX * vc;
}

void fragment() {
	float r = length(corner * (UV - vec2(0.5)) * 2.0);
	r = length((UV - vec2(0.5)) * 2.0);
	// a tight hot core and a faint wide skirt (wet night air), not a disc
	float k = max(1.0 - r, 0.0);
	// gaussian falloffs: a hot core, a soft bloom and the faintest skirt,
	// so the halo melts into the haze with no visible disc edge
	float a = exp(-r * r / 0.004) * 1.4 + exp(-r * r / 0.03) * 0.35 + exp(-r * r / 0.18) * 0.05;
	a *= k > 0.0 ? 1.0 : 0.0;
	float d = fract(sin(dot(FRAGCOORD.xy, vec2(12.9898, 78.233))) * 43758.5453) / 255.0;
	float fade = smoothstep(near_fade * 0.5, near_fade * 2.0, dist);
	ALBEDO = COLOR.rgb * (a * COLOR.a * strength * fade + d * step(0.002, a));
}
