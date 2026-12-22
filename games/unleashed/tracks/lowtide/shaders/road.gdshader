// Asphalt (road_asphalt): the carriageway, gutters and escape asphalt of a
// city street that has been closed for a night race.
// UV: x = metres left of the centre line, y = metres along the lap (s).
// UV2: x = the racing line's offset here (metres, + left), y = braking zone
// weight (0..1: heavy braking and corner entry).
// COLOR: r = road width / 32, g = granite setts weight (Cooper Lane's patch),
// b = paint flags (0.25 edge lines, 0.5 edge lines and a dashed centre line),
// a = street light weight (common.gdshaderinc).
//
// Layers, in order: a photoscanned worn asphalt (4 k over 4 m, about 1,000
// texels a metre) blended by a large mask with a second scan of repaired,
// patched road; saw cut trench and patch repairs; crack sealant "tar
// snakes"; the rubbered racing line and tyre streaks through the braking
// zones; oil drips down the lane centres; gloss painted lines worn by the
// tyres; manholes and drain grates; a dirty, damp gutter; damp patches with
// a roughness floor of 0.06 so lamps streak in them (the coordinator's
// reflections pass reads roughness); and the lamps doubled in the damp road
// from the street light map, for the phone renderer and for where screen
// space reflections have nothing to show.
shader_type spatial;
render_mode cull_back;
#define LOWTIDE_HEAD
#include "res://games/unleashed/tracks/lowtide/shaders/common.gdshaderinc"

uniform vec3 tint : source_color = vec3(0.43, 0.425, 0.42);
uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_rough : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail_scale = 0.2475;      // 4,096 px over 4.04 m
uniform sampler2D scan2_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D scan2_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D scan2_rough : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float scan2_scale = 0.4545;       // 2,048 px over 2.2 m
uniform sampler2D setts_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D setts_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float setts_scale = 0.5;
uniform sampler2D macro : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 paint_colour : source_color = vec3(0.8, 0.79, 0.74);
uniform float wetness = 1.0;
uniform float rubber = 1.0;
uniform float refl_height = 9.0;
uniform float refl_strength = 0.26;
uniform float sky_refl = 1.0;
uniform float line_glow = 0.2;
uniform float road_phone_lift = 0.28;
// the whole road carries a film of water after rain: gloss everywhere, more in the ruts
uniform float sheen = 0.6;

varying vec2 v_line;

void vertex() {
	COMMON_VERTEX
	v_line = UV2;
}

float soft_band(float d, float half_w) {
	float fw = max(fwidth(d), 1e-4);
	return 1.0 - smoothstep(half_w - fw, half_w + fw, d);
}

// distance to the nearest cell edge of a jittered grid (crack network)
float crack_dist(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			vec2 o = vec2(hash12(i + g), hash12(i + g + 19.7));
			float d = length(g + o - f);
			if (d < d1) {
				d2 = d1;
				d1 = d;
			} else if (d < d2) {
				d2 = d;
			}
		}
	}
	return d2 - d1;
}

void fragment() {
	float dist = length(v_world - CAMERA_POSITION_WORLD);
	float fade = 1.0 - smoothstep(25.0, detail_far * 1.6, dist);
	float half_w = COLOR.r * 16.0;
	float ax = abs(UV.x);
	float on_road = step(ax, half_w);
	vec4 m = texture(macro, v_world.xz / 140.0);
	// the smaller macro scales are rotated and warped by the largest one, so
	// their 31 m and 9 m repeats never line up into a visible pattern
	vec2 wq = v_world.xz;
	vec4 m2 = texture(macro, mat2(vec2(0.94, 0.34), vec2(-0.34, 0.94)) * wq / 31.0 + vec2(0.31, 0.77) + (m.rg - 0.5) * 0.9);
	vec4 m3 = texture(macro, mat2(vec2(0.57, 0.82), vec2(-0.82, 0.57)) * wq / 9.0 + vec2(0.71, 0.13) + (m.ba - 0.5) * 2.3);
	// --- two scans, the second by a large mask --------------------------------
	vec2 uv1 = UV * detail_scale;
	vec2 uv1b = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * UV * detail_scale * 0.83 + vec2(0.37, 0.11);
	float rot = smoothstep(0.4, 0.6, texture(macro, v_world.xz / 47.0 + vec2(0.5)).b);
	vec3 a1 = mix(texture(detail_albedo, uv1).rgb, texture(detail_albedo, uv1b).rgb, rot);
	vec3 n1 = mix(texture(detail_normal, uv1).rgb, texture(detail_normal, uv1b).rgb, rot);
	float r1 = mix(texture(detail_rough, uv1).r, texture(detail_rough, uv1b).r, rot);
	vec2 uv2 = UV * scan2_scale + vec2(0.13, 0.57);
	vec3 a2 = texture(scan2_albedo, uv2).rgb;
	float l2 = dot(a2, vec3(0.3, 0.55, 0.15));
	a2 = mix(vec3(l2), a2, 0.25) * 1.25;           // the repairs are greyer than the scan's soil tint
	float mask2 = smoothstep(0.52, 0.72, m.g * 0.7 + m2.r * 0.45);
	vec3 col = mix(a1, a2, mask2 * 0.85) * tint;
	vec3 nrm = mix(n1, texture(scan2_normal, uv2).rgb, mask2 * 0.85);
	float r = mix(r1, texture(scan2_rough, uv2).r, mask2);
	r = mix(0.72, r, 0.8);
	// far away the scans average out to a calm base (no shimmer)
	vec3 avg = textureLod(detail_albedo, vec2(0.5), 12.0).rgb * tint;
	col = mix(avg * mix(0.9, 1.08, m.r), col, max(fade, 0.35));
	// --- repairs: saw cut rectangles and trench strips -------------------------
	vec2 cell = floor(vec2(UV.x / 3.0, UV.y / 7.0));
	float patch_ = step(0.93, hash12(cell + 7.0)) * step(ax, half_w - 0.6);
	float tr_id = floor(UV.y / 40.0);
	float trench = step(0.78, hash12(vec2(tr_id, 3.0)))
			* soft_band(abs(UV.x - (hash12(vec2(tr_id, 9.0)) - 0.5) * half_w), 0.45);
	patch_ = max(patch_, trench * on_road);
	col = mix(col, col * vec3(0.7, 0.71, 0.74), patch_);
	r = mix(r, r - 0.08, patch_);
	// patch edges: a thin bead of sealant
	vec2 pc = fract(vec2(UV.x / 3.0, UV.y / 7.0));
	float pedge = patch_ * (1.0 - smoothstep(0.0, 0.025, min(min(pc.x, 1.0 - pc.x) * 3.0, min(pc.y, 1.0 - pc.y) * 7.0) / 3.0));
	// --- crack sealant (tar snakes) in older stretches -----------------------
	float cd = crack_dist(v_world.xz / 2.6 + vec2(m3.r, m3.g) * 0.8);
	float tar = (1.0 - smoothstep(0.012, 0.035, cd)) * smoothstep(0.55, 0.7, m2.g) * fade;
	tar = max(tar, pedge * 0.8);
	col = mix(col, vec3(0.02, 0.02, 0.019), tar * 0.9);
	r = mix(r, 0.55, tar);
	// --- the racing line, tyre streaks, oil --------------------------------------
	float dl = UV.x - v_line.x;
	float brake = clamp(v_line.y, 0.0, 1.0);
	float line = exp(-pow(dl / 1.6, 2.0)) * rubber * on_road;
	float streak = texture(detail_albedo, vec2(UV.x * 1.7, UV.y * 0.012)).r / max(avg.r / tint.r, 0.02);
	float tyres = 0.0;
	for (int k = -1; k <= 1; k += 2) {
		float wd = abs(dl - float(k) * 0.82);
		tyres += exp(-pow(wd / 0.22, 2.0));
	}
	tyres *= brake * smoothstep(0.35, 0.75, m3.b * 0.6 + streak * 0.4) * on_road;
	col *= 1.0 - 0.38 * line * mix(0.7, 1.0, m.g) - 0.45 * tyres;
	r -= 0.07 * line + 0.05 * tyres;
	float lane_c = exp(-pow(mod(UV.x + 1.9, 3.8) - 1.9, 2.0) / 0.35);
	float oil = smoothstep(0.62, 0.8, m3.r * 0.7 + m2.b * 0.4) * lane_c * (1.0 - line) * on_road;
	col = mix(col, col * vec3(0.55, 0.53, 0.52), oil * 0.8);
	r = mix(r, 0.18, oil * 0.7);
	// --- granite setts (lower grip patch) ----------------------------------------
	float setts = COLOR.g;
	if (setts > 0.01) {
		vec2 suv = UV * setts_scale;
		vec3 sc = texture(setts_albedo, suv).rgb * vec3(0.78, 0.78, 0.8);
		col = mix(col, sc, setts);
		nrm = mix(nrm, texture(setts_normal, suv).rgb, setts);
		r = mix(r, 0.62, setts);
	}
	// --- the gutter: grime, leaf litter, wet ---------------------------------------
	float gutter = smoothstep(half_w - 0.05, half_w + 0.3, ax);
	col = mix(col, col * vec3(0.55, 0.53, 0.5), gutter * (0.6 + 0.4 * m3.r));
	float damp = gutter * smoothstep(0.3, 0.6, m2.r + 0.25);
	damp = max(damp, smoothstep(half_w - 1.6, half_w, ax) * smoothstep(0.45, 0.7, m3.g) * 0.8);
	// puddles in the dips: world space noise at three scales, rotated and
	// warped, gated by a 60 m wet / drier field, so no pattern repeats in view
	vec2 pq = wq + (vec2(m.g, m.b) - 0.5) * 9.0;
	float pud = lt_fbm3(pq / 5.3) * 0.75 + lt_vnoise(pq / 1.1 + 13.0) * 0.25;
	float field = smoothstep(0.25, 0.75, lt_vnoise(wq / 58.0 + 4.1) * 0.7 + m2.b * 0.3);
	damp = max(damp, smoothstep(0.6 - 0.12 * field, 0.72 - 0.1 * field, pud) * mix(0.45, 0.9, field));
	damp = max(damp, smoothstep(0.45, 0.9, m.b * 0.6 + pud * 0.5) * 0.3 * on_road);    // wet sheets
	damp = max(damp, line * 0.35 * smoothstep(0.4, 0.7, m2.g));               // water lying in the worn line
	damp *= wetness;
	// --- painted lines: gloss paint, worn through by tyres ----------------------
	float lines = 0.0;
	if (COLOR.b > 0.1) {
		lines = soft_band(abs(ax - (half_w - 0.35)), 0.075) * on_road;
		if (COLOR.b > 0.4) {
			float dash = step(fract(UV.y / 9.0), 0.3333);
			lines = max(lines, soft_band(ax, 0.06) * dash);
		}
		float wear = smoothstep(0.3, 0.62, m3.b * 0.7 + m2.r * 0.5) + line * 0.6;
		lines *= mix(1.0, 0.3, clamp(wear, 0.0, 1.0)) * (1.0 - 0.7 * setts);
	}
	col = mix(col, paint_colour * mix(0.82, 1.0, m3.r), lines * 0.9);
	r = mix(r, 0.38, lines);
	// wet darkens porous asphalt; paint and iron stay
	col *= mix(1.0, 0.72, damp * (1.0 - lines));
	// --- manholes and drain grates -------------------------------------------------
	float iron = 0.0;
	{
		float cs = floor(UV.y / 25.0);
		float hx = hash12(vec2(cs, 17.0));
		vec2 c = vec2((hx - 0.5) * 2.0 * max(half_w - 1.2, 0.5), (cs + 0.3 + 0.4 * hash12(vec2(cs, 5.0))) * 25.0);
		float rr = length(UV - c);
		float disc = 1.0 - smoothstep(0.33, 0.35, rr);
		float ring = smoothstep(0.27, 0.29, rr) * disc;
		vec2 g = abs(fract((UV - c) * 6.0) - 0.5);
		float grid = step(0.38, max(g.x, g.y));
		iron = disc * step(0.25, hash12(vec2(cs, 41.0)));
		col = mix(col, vec3(0.1, 0.095, 0.09) * (1.0 + 0.7 * max(ring, grid)), iron);
		float gs = floor(UV.y / 15.0);
		float gy = UV.y - (gs + 0.5) * 15.0;
		float grate = step(abs(gy), 0.3) * step(half_w + 0.15, ax) * step(ax, half_w + 0.65);
		float bars = step(0.5, fract(UV.y * 12.0));
		col = mix(col, vec3(0.03) + 0.05 * bars, grate);
		iron = max(iron, grate);
	}
	ALBEDO = col;
	r = mix(r, mix(r, 0.26, sheen), 1.0 - iron);
	r = mix(r, 0.05, damp * (1.0 - iron));
	r = mix(r, 0.35, iron);
	ROUGHNESS = clamp(r, 0.06, 1.0);
	// desktop: the probes and sky add a grey sheen at grazing angles; keep
	// the dry asphalt's share low so only the wet patches mirror strongly
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	SPECULAR = 0.5;
#else
	SPECULAR = mix(0.25, 0.5, damp);
#endif
	float nfade = 1.0 - smoothstep(6.0, 30.0, dist);
	NORMAL_MAP = mix(vec3(0.5, 0.5, 1.0), nrm, nfade * (1.0 - damp * 0.85));
	NORMAL_MAP_DEPTH = 0.7;
	EMISSION = ALBEDO * lit_with_head(night_light(v_world, 0.0, COLOR.a, UV.y), v_world);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	// the phone renderer has no probe or screen space sheen on the asphalt:
	// a flat lift of the road's own colour (not the kerbs or the paint), so
	// the lane between the lamps reads as bright as on desktop
	EMISSION += ALBEDO * road_phone_lift;
#endif
	// road paint is retroreflective (glass beads): the lines catch the
	// headlights and the city's glow and stay readable between the lamps
	EMISSION += paint_colour * lines * line_glow;
	// the lamps, lit shop fronts and the night sky doubled in the wet road
	{
		vec3 Vw = normalize(v_world - CAMERA_POSITION_WORLD);
		// the ripple-free film: a hint of the scan's normal breaks it up
		vec3 Nw = normalize(vec3((nrm.x - 0.5) * 0.12 * (1.0 - damp), 1.0, (nrm.y - 0.5) * 0.12 * (1.0 - damp)));
		vec3 Rw = reflect(Vw, Nw);
		float fres = mix(0.04, 1.0, pow(1.0 - clamp(-Vw.y, 0.0, 1.0), 5.0));
		float gloss = mix(0.35 * sheen, 1.0, damp) * (1.0 - iron);
		if (Rw.y > 0.02 && COLOR.a > 0.5) {
			// heights along the reflected ray: each pool of light smears into
			// a streak towards the viewer, as on wet asphalt (desktop takes
			// more steps, so the streak is continuous, not ghosted copies)
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
			const int STEPS = 3;
#else
			const int STEPS = 6;
#endif
			vec3 Er = vec3(0.0);
			for (int k = 0; k < STEPS; k++) {
				float f = float(k) / float(STEPS - 1);
				float hh = refl_height * (0.45 + 1.1 * f);
				vec3 q = v_world + Rw * min(hh / Rw.y, 400.0);
				Er += street_light(vec3(q.x, v_world.y, q.z), 0.0) * (1.0 - 0.6 * abs(f - 0.4)) / float(STEPS) * 1.6;
			}
			EMISSION += Er * fres * gloss * refl_strength;
		}
		// the sky's warm city glow and blue dome in the film of water: the
		// phone only (no probes, no screen space reflections); desktop's
		// probes and sky reflection already carry it
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		float sky_share = 0.35;
#else
		float sky_share = 0.0;
#endif
		EMISSION += night_sky_seen(Rw) * fres * gloss * sky_share * sky_refl;
	}
}
