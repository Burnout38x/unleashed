// Trackside: one material per sector for everything printed or alpha tested
// beside the road, so it all costs one draw call. The UV's whole part picks
// the kind:
//   u < 1.5   signs: signs.png is a signed distance field of the lettering
//             (Barlow Condensed and Inter, see textures/signs_manifest.json);
//             each cell's ground and lettering colours are uniform arrays
//             (linear) written by write_materials.py from the manifest.
//             Edges stay crisp at any distance.
//   u 2 to 3  cards.png: seated crowd strips and saltbush, samphire and dry
//             scrub plants, alpha tested with alpha to coverage; alpha is
//             kept up as the card shrinks so it never thins out in the mips
//   u >= 3.5  catch fence: chain-link diamonds made here, u - 4 and v in
//             metres; past a few pixels per cell the wires fade to their
//             average cover, so the fence never shimmers
shader_type spatial;
render_mode cull_back;
#include "res://games/unleashed/tracks/saltline/shaders/common.gdshaderinc"

uniform sampler2D atlas : hint_default_white, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 cell_ground[48];
uniform vec3 cell_lettering[48];
uniform sampler2D cards : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D macro : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float sdf_spread = 8.0;
uniform float cells_per_metre = 14.0;
uniform bool crowd_cards = true;
uniform vec3 wire : source_color = vec3(0.52, 0.54, 0.56);

void vertex() {
	COMMON_VERTEX
}

void fragment() {
	COMMON_SUN(COLOR.r)
	vec2 uv = UV;
	float alpha = 1.0;
	float alpha_phone = -1.0;
	float rough = 0.5;
	float metal = 0.0;
	vec3 col;
	if (uv.x < 1.5) {
		vec2 px = clamp(uv, vec2(0.0), vec2(0.99999)) * 2048.0;
		int idx = px.y < 1024.0 ? int(px.y / 128.0) * 2 + int(px.x / 1024.0)
				: 16 + int((px.y - 1024.0) / 256.0) * 8 + int(px.x / 256.0);
		idx = clamp(idx, 0, 47);
		vec3 bg = cell_ground[idx];
		vec3 fg = cell_lettering[idx];
		float sd = (texture(atlas, uv).r - 0.5) * 2.0 * sdf_spread;
		float w = max(fwidth(sd), 1e-3);
		float cov = clamp(sd / w + 0.5, 0.0, 1.0);
		col = mix(bg, fg, cov);
		// printed vinyl weathers a little: sun fade and dust, large scale only
		float m = texture(macro, v_world.xz / 17.0 + v_world.yy / 5.0).g;
		col *= mix(0.86, 0.97, m);
		// a season outdoors: sun bleaching in broad patches, road grime and
		// salt spray along the edges (worst at the foot), rain runs down the
		// face, and the vinyl's stretch wrinkles catching the light
		float ch = px.y < 1024.0 ? 128.0 : 256.0;
		float ly = fract(px.y / ch);
		float edge = max(1.0 - smoothstep(0.0, 0.16, ly), 1.0 - smoothstep(0.0, 0.16, 1.0 - ly));
		vec4 mw = texture(macro, vec2(v_world.x * 0.37 + v_world.z * 0.37, v_world.y * 0.05) + 0.17);
		col = mix(col, col * vec3(0.66, 0.62, 0.57), edge * mix(0.35, 0.85, mw.r));
		col = mix(col, col * 0.82 + vec3(0.06, 0.055, 0.05), smoothstep(0.55, 0.8, mw.g) * 0.35);
		float bleach = smoothstep(0.5, 0.85, texture(macro, v_world.xz / 41.0 + v_world.yy / 13.0).b);
		col = mix(col, mix(col, vec3(dot(col, vec3(0.33))), 0.5) * 1.1, bleach * 0.4);
		rough = mix(0.42, 0.7, edge) + (mw.b - 0.5) * 0.15;
		NORMAL_MAP = vec3(0.5 + (mw.a - 0.5) * 0.18, 0.5 + (mw.b - 0.5) * 0.12, 1.0);
	} else if (uv.x < 3.5) {
		vec2 cuv = uv - vec2(2.0, 0.0);
		vec4 c = texture(cards, cuv);
		float texels = max(length(fwidth(cuv)) * 2048.0, 1e-4);
		alpha = c.a * (1.0 + 0.3 * max(log2(texels), 0.0));
		// the desktop scene draws an instanced crowd instead (dressing/crowd.gd)
		if (!crowd_cards && cuv.y < 0.874) {
			alpha = 0.0;
		}
		col = c.rgb;
		rough = 0.8;
		if (cuv.y > 0.874) {
			// plants: light them as a soft dome, not as a flat card
			NORMAL = normalize(mix(NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz, 0.6));
			rough = 0.9;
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
		alpha_phone = cov * (1.0 - far_);
		col = wire;
		rough = 0.45;
		metal = 0.8;
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = 0.4;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	// the phone renderer has no alpha to coverage, and a 4 x 4 screen
	// pattern read as a dotted veil over every fence: the far chain-link now thins out to nothing, the way a real
	// fence vanishes at a distance, and the near wires and cards are cut at
	// half cover
	alpha_phone = alpha_phone < 0.0 ? alpha : alpha_phone;
	ALPHA = clamp(alpha_phone, 0.0, 1.0) >= 0.5 ? 1.0 : 0.0;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
#else
	ALPHA = alpha;
	ALPHA_SCISSOR_THRESHOLD = 0.25;
	ALPHA_ANTIALIASING_EDGE = 0.3;
#endif
	AO = mix(1.0, COLOR.g, 0.6);
	AO_LIGHT_AFFECT = 0.0;
}
