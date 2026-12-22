// Everything printed or alpha tested (signs): one material per sector.
// The UV's whole part picks the kind:
//   u < 1.5   signs.png: a signed distance field of the lettering (Barlow
//             Condensed and Inter only, see textures/signs_manifest.json);
//             each cell's ground and lettering colours are uniform arrays
//             written by write_materials.py from the manifest (index as
//             palette.cell_of_pixel: 32 wide cells, then 16 tiles)
//   u 2 to 3  cards.png: crowd strips and foliage, alpha tested with alpha
//             to coverage (a fixed 4 x 4 pattern on the phone renderer)
//   u >= 3.5  debris fence: chain link drawn here, u - 4 and v in metres
// COLOR: r = glow (backlit or neon sign: its colours emit), g = 1 for plain
// cards (0.5 = foliage, lit as a soft dome), a = street light weight.
shader_type spatial;
render_mode cull_back;
#include "res://games/unleashed/tracks/lowtide/shaders/common.gdshaderinc"

uniform sampler2D atlas : hint_default_white, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 cell_ground[48];
uniform vec3 cell_lettering[48];
uniform sampler2D cards : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D macro : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float sdf_spread = 8.0;
uniform float glow_energy = 2.4;
uniform float cells_per_metre = 14.0;
uniform vec3 wire : source_color = vec3(0.45, 0.47, 0.5);

void vertex() {
	COMMON_VERTEX
}

void fragment() {
	vec2 uv = UV;
	float alpha = 1.0;
	float rough = 0.55;
	float metal = 0.0;
	vec3 col;
	vec3 emit = vec3(0.0);
	if (uv.x < 1.5) {
		vec2 px = clamp(uv, vec2(0.0), vec2(0.99999)) * 2048.0;
		int idx = px.y < 1536.0 ? int(px.y / 96.0) * 2 + int(px.x / 1024.0)
				: 32 + int((px.y - 1536.0) / 256.0) * 8 + int(px.x / 256.0);
		idx = clamp(idx, 0, 47);
		vec3 bg = cell_ground[idx];
		vec3 fg = cell_lettering[idx];
		float sd = (texture(atlas, uv).r - 0.5) * 2.0 * sdf_spread;
		float w = max(fwidth(sd), 1e-3);
		float cov = clamp(sd / w + 0.5, 0.0, 1.0);
		col = mix(bg, fg, cov);
		float m = texture(macro, v_world.xz / 17.0 + v_world.yy / 5.0).g;
		col *= mix(0.86, 0.98, m);
		// a backlit sign: the lettering glows strongly, the ground a little
		emit = mix(bg * 0.25, fg, cov) * COLOR.r * glow_energy;
	} else if (uv.x < 3.5) {
		vec2 cuv = uv - vec2(2.0, 0.0);
		vec4 c = texture(cards, cuv);
		float texels = max(length(fwidth(cuv)) * 2048.0, 1e-4);
		alpha = c.a * (1.0 + 0.3 * max(log2(texels), 0.0));
		col = c.rgb;
		rough = 0.85;
		if (COLOR.g < 0.75) {
			NORMAL = normalize(mix(NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz, 0.6));
			rough = 0.9;
		} else {
			// crowds: no two people lit alike, clothes duller than the print
			float lum = dot(col, vec3(0.3, 0.55, 0.15));
			col = mix(vec3(lum), col, 0.7);
			col *= mix(0.5, 1.0, texture(macro, v_world.xz / 2.3 + v_world.yy / 1.7).r);
		}
	} else {
		vec2 p = vec2(uv.x - 4.0, uv.y) * cells_per_metre;
		vec2 q = vec2(p.x + p.y, p.x - p.y) * 0.5;
		vec2 f = abs(fract(q) - 0.5);
		float d = 0.5 - max(f.x, f.y);
		float fw = max(fwidth(q.x) + fwidth(q.y), 1e-4);
		float cov = 1.0 - smoothstep(0.09 - fw, 0.09 + fw, d);
		float far_ = smoothstep(0.08, 0.3, fw);
		alpha = mix(cov, 0.3, far_);
		col = wire;
		rough = 0.45;
		metal = 0.8;
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = 0.4;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	// no screen dither here: as the catch fence thins with distance a 4 x 4
	// pattern drew a dotted band over the building feet. A plain cut: the
	// wire is drawn while its cover is over half, then simply stops.
	ALPHA = clamp(alpha, 0.0, 1.0) >= 0.5 ? 1.0 : 0.0;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
#else
	ALPHA = alpha;
	ALPHA_SCISSOR_THRESHOLD = 0.25;
	ALPHA_ANTIALIASING_EDGE = 0.3;
#endif
	// lit boards on the phone renderer: their own light came out dark and
	// over saturated there (see PHONE_OUT in common.gdshaderinc)
	EMISSION = PHONE_OUT(emit) + ALBEDO * night_light(v_world, max(v_world.y - 3.0, 0.0), COLOR.a, 0.0);
}
