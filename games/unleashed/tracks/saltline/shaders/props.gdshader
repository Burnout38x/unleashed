// Props and buildings: one palette atlas (albedo, roughness/metal, emission)
// so a sector's props are one draw call. Detail grain comes from a triplanar
// concrete texture (1024 texels per metre) that fades with distance.
// COLOR.b marks a surface kind (build_saltline.py FLAG_*), drawn here in
// world space on the face's own axes:
//   0.15 sheet cladding: seams every 1 m, laps every 3 m, rain streaks
//   0.30 block wall: 0.4 x 0.2 m courses, mortar joints
//   0.45 roller door: ribs every 0.1 m, a bottom rail
//   0.60 louvres: slats every 0.15 m with dark gaps
//   0.75 glazing: mullions every 1.5 m, transoms every 2.4 m
shader_type spatial;
render_mode cull_back;
#include "res://games/unleashed/tracks/saltline/shaders/common.gdshaderinc"

uniform sampler2D palette_albedo : source_color, filter_nearest_mipmap, repeat_disable;
uniform sampler2D palette_orm : hint_default_white, filter_nearest_mipmap, repeat_disable;
uniform sampler2D palette_emit : source_color, filter_nearest_mipmap, repeat_disable;
uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float detail_strength = 0.35;
uniform float detail_scale = 0.476;    // 2048 px over 2.1 m
uniform float emission_energy = 8.0;
uniform float grime = 0.12;

void vertex() {
	COMMON_VERTEX
}

vec3 triplanar(vec3 p, vec3 n) {
	vec3 w = pow(abs(n), vec3(4.0));
	w /= (w.x + w.y + w.z);
	return texture(detail_albedo, p.zy * detail_scale).rgb * w.x
		+ texture(detail_albedo, p.xz * detail_scale).rgb * w.y
		+ texture(detail_albedo, p.xy * detail_scale).rgb * w.z;
}

// 1 on a line of the given width (metres) every period, anti-aliased
float lines(float x, float period, float width) {
	float d = abs(fract(x / period + 0.5) - 0.5) * period;
	float fw = max(fwidth(x), 1e-4);
	return 1.0 - smoothstep(width * 0.5, width * 0.5 + fw * 1.2, d);
}

float hash(float n) {
	return fract(sin(n * 12.9898) * 43758.5453);
}

void fragment() {
	COMMON_SUN(COLOR.r)
	float fade = detail_fade_at(v_world, CAMERA_POSITION_WORLD);
	vec3 base = texture(palette_albedo, UV).rgb;
	vec3 orm = texture(palette_orm, UV).rgb;
	vec4 em = texture(palette_emit, UV);
	vec3 davg = textureLod(detail_albedo, vec2(0.5), 12.0).rgb;
	vec3 d = triplanar(v_world, v_wnormal) / max(davg, vec3(0.02));
	vec3 col = base * mix(vec3(1.0), d, detail_strength * fade * (1.0 - orm.b));
	float rough = orm.g;
	// the face's own axes: h along the face, y up
	vec3 n = normalize(v_wnormal);
	vec3 t = abs(n.y) < 0.9 ? normalize(cross(vec3(0.0, 1.0, 0.0), n)) : vec3(1.0, 0.0, 0.0);
	float h = dot(v_world, t);
	float y = v_world.y;
	float kind = COLOR.b;
	float vert = 1.0 - smoothstep(0.6, 0.9, abs(n.y));
	vec4 mm = texture(macro, vec2(h / 19.0, y / 41.0));
	if (abs(kind - 0.15) < 0.07) {
		float seam = max(lines(h, 1.0, 0.012), lines(y, 3.0, 0.02)) * vert;
		float tone = mix(0.95, 1.04, hash(floor(h) + floor(y / 3.0) * 17.0));
		float run = texture(detail_albedo, vec2(h * 0.43, y * 0.012)).g / max(davg.g, 0.02);
		float streak = smoothstep(0.9, 1.3, run) * mix(0.3, 1.0, mm.b) * vert;
		col *= tone * (1.0 - 0.45 * seam) * (1.0 - 0.22 * streak);
	} else if (abs(kind - 0.30) < 0.07) {
		float row = floor(y / 0.2);
		float bh = h + mod(row, 2.0) * 0.2;
		float mortar = max(lines(y, 0.2, 0.012), lines(bh, 0.4, 0.012)) * vert;
		float tone = mix(0.93, 1.05, hash(floor(bh / 0.4) * 7.0 + row * 13.0));
		col = mix(col * tone, base * 1.12, mortar * 0.8);
	} else if (abs(kind - 0.45) < 0.07) {
		float rib = 0.5 + 0.5 * sin(y / 0.1 * 6.2831853);
		float fw = fwidth(y / 0.1);
		rib = mix(rib, 0.5, clamp(fw * 1.5, 0.0, 1.0));
		col *= mix(0.72, 1.06, rib);
		NORMAL_MAP = vec3(0.5, mix(0.5, 0.5 + 0.35 * cos(y / 0.1 * 6.2831853), 1.0 - clamp(fw * 1.5, 0.0, 1.0)), 1.0);
	} else if (abs(kind - 0.60) < 0.07) {
		float slat = lines(y, 0.15, 0.05) * vert;
		col *= mix(1.0, 0.3, slat);
	} else if (abs(kind - 0.75) < 0.07) {
		float frame = max(lines(h, 1.5, 0.06), lines(y, 2.4, 0.08)) * vert;
		// the panes: dark, smooth glass that mirrors the sky and the stands
		// (reflection probes and SSR on desktop), each pane a hair off flat
		// so the reflections break from pane to pane, with dust in a band
		// along the bottom of each
		float pane = hash(floor(h / 1.5) * 3.7 + floor(y / 2.4) * 11.0);
		float dusty = 1.0 - smoothstep(0.0, 0.5, fract(y / 2.4) * 2.4);
		vec3 glass = vec3(0.012, 0.014, 0.016) * mix(1.0, 2.6, dusty * 0.5);
		col = mix(glass, vec3(0.08, 0.085, 0.09), frame);
		rough = mix(mix(0.04, 0.12, pane) + 0.25 * dusty, 0.5, frame);
		NORMAL_MAP = vec3(0.5 + (pane - 0.5) * 0.06, 0.5 + (hash(pane * 91.0) - 0.5) * 0.06, 1.0);
	}
	// everything near the ground: road dust and splash, worst at the foot
	float foot = (1.0 - COLOR.g) * vert;
	col *= mix(1.0, 0.72, foot * (1.0 - orm.b * 0.6));
	// streaks under every ledge and from each panel joint, at large scale
	float runs = texture(detail_albedo, vec2(h * 0.29, y * 0.01)).r / max(davg.r, 0.02);
	col *= 1.0 - 0.18 * smoothstep(0.95, 1.35, runs) * mix(0.2, 1.0, mm.a) * vert * (1.0 - step(0.68, kind) * step(kind, 0.82));
	// weathering: dust and grime, broken by the macro texture
	col *= 1.0 - grime * texture(macro, v_world.xz / 13.0 + v_world.yy / 29.0).g * (1.0 - orm.b * 0.5);
	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = orm.b;
	SPECULAR = 0.5;
	EMISSION = em.rgb * em.a * emission_energy;
	AO = mix(1.0, COLOR.g, 0.9);
	AO_LIGHT_AFFECT = 0.0;
}
