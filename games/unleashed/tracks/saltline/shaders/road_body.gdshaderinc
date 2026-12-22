// Saltline's layered road (road_asphalt, road_runoff), shared by road.gdshader
// (desktop) and road_low.gdshader (phones, ROAD_LOW: no normal maps, one
// sample per scan, no sealant meanders).
//
// UV: x = metres left of the centre line, y = 1 - metres along the lap (glTF
// flips v; the shader turns it back).
// COLOR: r = baked sun, g = baked ambient occlusion, b = racing line offset
// (0.5 + metres / 20).
//
// Layers, bottom to top:
//   two photoscans (Asphalt Track, Asphalt 02) at 1024 texels per metre,
//     blended by a large scale mask and normalised by their own average, so
//     they only add grain and the far road is their true mean, not a fade;
//   paving runs: 3.6 m wide lanes of slightly different tone with sealed
//     joints between them, and cold joints across every 140 m or so;
//   macro tone variation at 10, 40 and 170 m;
//   the rubbered racing line (tyre lanes, streaks), heavier where the lap
//     map (road_lap.png, from track.json's speed) says cars brake and exit;
//   skid marks in braking zones and tyre scuffs near the edge in corners;
//   repair patches of newer asphalt with saw-cut, sealed edges;
//   crack sealant meanders; oil drops and launch rubber on the grid slots;
//   damp patches near the edge (roughness 0.06 to 0.15: they mirror the sky);
//   dust blown onto the edge, loose stones and a broken outer edge.
// Every procedural line is drawn with its true width averaged over the pixel
// (no moire, no crawling) and the scans are anisotropically filtered.
#include "res://games/unleashed/tracks/saltline/shaders/common.gdshaderinc"

uniform vec3 tone : source_color = vec3(0.37, 0.36, 0.345);
uniform vec3 dust_colour : source_color = vec3(0.66, 0.61, 0.54);
uniform float rubber = 1.0;
uniform float runoff = 0.0;
uniform float wet = 0.0;
uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_albedo_b : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
#ifndef ROAD_LOW
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_normal_b : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
#endif
uniform sampler2D rough_pack : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D lap : hint_default_black, filter_linear, repeat_enable;
uniform float lap_length = 2601.453;
uniform float detail_scale = 0.25;     // 4096 px over 4 m: 1024 texels per metre
uniform float detail_scale_b = 0.25;
uniform vec2 grid_slots[12];

float h11(float p) {
	return fract(sin(p * 127.1 + 31.7) * 43758.5453);
}

float h21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// a line of half width w at distance d: the share of the pixel's footprint
// (aa metres wide) that it covers, so thin lines fade instead of crawling
float cover(float d, float w, float aa) {
	aa = max(aa, 1e-4);
	return clamp((min(d + 0.5 * aa, w) - max(d - 0.5 * aa, -w)) / aa, 0.0, 1.0);
}

float sd_box(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + r;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void vertex() {
	COMMON_VERTEX
}

void fragment() {
	COMMON_SUN(COLOR.r)
	// glTF stores v flipped (v = 1 - Blender's v): the mesh's UV.y is 1 minus
	// the metres along the lap, so turn it back (lap map, grid, skids)
	vec2 uv = vec2(UV.x, 1.0 - UV.y);
	float dist = length(v_world - CAMERA_POSITION_WORLD);
	float aa = max(fwidth(uv.x), fwidth(uv.y)) * 0.75;
	vec4 L = texture(lap, vec2(uv.y / lap_length, 0.25));
	vec4 L2 = texture(lap, vec2(uv.y / lap_length, 0.75));
	float half_w = L.g * 16.0;
	float edge_d = runoff > 0.5 ? 99.0 : half_w - abs(uv.x);   // metres inside the edge line
	float rub = L.r * rubber;
	vec4 m1 = texture(macro, v_world.xz / 173.0);
	vec4 m2 = texture(macro, v_world.xz / 41.0 + vec2(0.31, 0.77));
	vec4 m3 = texture(macro, v_world.xz / 9.7 + vec2(0.63, 0.2));

	// --- paving runs ---------------------------------------------------------
	float lane_x = (uv.x + 9.0) / 3.6;
	float lane = floor(lane_x);
	float seg_len = 140.0;
	float seg_y = uv.y + h11(lane) * 70.0;
	float seg = floor(seg_y / seg_len);
	float lane_h = h21(vec2(lane, seg));

	// --- the two scans --------------------------------------------------------
	float mb = smoothstep(0.56, 0.7, m1.b * 0.7 + m2.r * 0.2 + m3.r * 0.1 + (lane_h - 0.5) * 0.2 + 0.3 * runoff);
	vec2 duv = uv * detail_scale + vec2(lane * 0.37, seg * 0.53);
	vec2 duv_b = vec2(uv.x, uv.y) * detail_scale_b + vec2(0.5 + lane * 0.21, 0.13 + seg * 0.29);
	vec3 avg_a = TO_LIN(textureLod(detail_albedo, vec2(0.5), 14.0).rgb);
	vec3 avg_b = TO_LIN(textureLod(detail_albedo_b, vec2(0.5), 14.0).rgb);
	vec3 tone_l = TO_LIN(tone);
	vec3 dust_l = TO_LIN(dust_colour);
	vec3 sa = texture(detail_albedo, duv).rgb;
#ifndef ROAD_LOW
	vec2 duv2 = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * uv * detail_scale * 0.87 + vec2(0.37, 0.11);
	float a2 = smoothstep(0.4, 0.6, m2.a);
	sa = mix(sa, texture(detail_albedo, duv2).rgb, a2);
#endif
	vec3 ga = TO_LIN(sa) / max(avg_a, vec3(0.01));
	vec3 gb = TO_LIN(texture(detail_albedo_b, duv_b).rgb) / max(avg_b, vec3(0.01));
	vec4 rp = texture(rough_pack, duv_b);
	float ra = texture(rough_pack, duv).r;
	// Asphalt 02 is older, greyer, lighter binder; its cracks are kept
	vec3 col = tone_l * mix(ga, gb * vec3(1.2, 1.2, 1.24), mb);
	// cracks show where the older scan lies, and only where nobody sealed them
	float crack = mix(1.0, rp.b, mb * smoothstep(0.35, 0.6, m2.g));
	col *= mix(0.62, 1.0, crack);
	float rough = mix(ra, rp.g, mb) * 0.55 + 0.4;
	// lane tone and slow drift
	col *= 1.0 + (lane_h - 0.5) * 0.09;
	col *= mix(0.88, 1.1, m1.r) * mix(0.95, 1.05, m2.g) * mix(0.97, 1.03, m3.b);
	col = mix(col, col * vec3(1.04, 1.0, 0.95), smoothstep(0.5, 0.8, m1.a) * 0.6);

	// --- seams: sealed joints along the paving runs and across them ----------
	float jx = abs(fract(lane_x + 0.5) - 0.5) * 3.6 + (m3.g - 0.5) * 0.02;
	float jy = abs(fract(seg_y / seg_len + 0.5) - 0.5) * seg_len + (m3.a - 0.5) * 0.03;
	float seam = cover(jx, 0.022 + 0.012 * m3.r, aa) * step(0.3, h21(vec2(lane, seg + 7.0))) * (1.0 - runoff * 0.5);
	seam = max(seam, cover(jy, 0.03, aa) * step(0.25, h21(vec2(lane, seg))));
	seam *= step(0.6, edge_d) * smoothstep(0.42, 0.55, texture(macro, vec2(lane * 0.173, uv.y / 70.0)).r);

	// --- the rubbered racing line ---------------------------------------------
	float off = (COLOR.b - 0.5) * 20.0;
	float dl = uv.x - off;
	float band = exp(-pow(dl / 2.1, 2.0));
	float tyres = exp(-pow((abs(dl) - 0.82) / 0.42, 2.0));
	float streak = texture(macro, vec2(uv.x * 0.31, uv.y / 260.0)).r;
	float streak2 = texture(macro, vec2(uv.x * 0.9 + 0.3, uv.y / 90.0)).g;
	float rmask = (0.55 * band + 0.45 * tyres * band) * rub * mix(0.5, 1.2, streak) * mix(0.75, 1.1, streak2);
	rmask = clamp(rmask * 1.35, 0.0, 1.0);
	col *= 1.0 - 0.5 * rmask;
	rough -= 0.24 * rmask;
	// off the line: dust and rubber marbles gather, the binder is greyer
	float offline = smoothstep(2.8, 5.5, abs(dl)) * rub;
	col = mix(col, col * 1.1 + dust_l * 0.025, offline * mix(0.3, 0.8, m3.b));
	rough += 0.05 * offline;

	// --- skid marks in braking zones, scuffs near the edge in corners ---------
	float skid = 0.0;
	for (int k = 0; k < 2; k++) {
		float cl = 21.0 + 8.0 * float(k);
		float cy = floor((uv.y + 9.0 * float(k)) / cl);
		float h1 = h21(vec2(cy, 3.1 + float(k)));
		float h2 = h21(vec2(cy, 7.7 + float(k)));
		float h3 = h21(vec2(cy, 1.9 + float(k)));
		float s0 = cy * cl - 9.0 * float(k) + h1 * 6.0;
		float len = 7.0 + 16.0 * h2;
		float t = (uv.y - s0) / len;
		float brake = texture(lap, vec2(s0 / lap_length, 0.25)).b;
		if (t > 0.0 && t < 1.0 && h3 < brake * 0.95 * rubber) {
			float c = off + (h2 - 0.5) * 2.4 + (h1 - 0.5) * 0.9 * t + 0.06 * sin(t * 9.0 + h1 * 6.3);
			float d = min(abs(uv.x - c - 0.81), abs(uv.x - c + 0.81));
			float tw = 0.11 + 0.02 * h1;
			float k_ = smoothstep(0.0, 0.18, t) * (1.0 - smoothstep(0.7, 1.0, t)) * mix(0.55, 1.0, texture(macro, vec2(uv.y / 13.0, c)).r);
			skid = max(skid, cover(d, tw, aa) * k_);
		}
	}
	{
		float cl = 17.0;
		float cy = floor(uv.y / cl);
		float h1 = h21(vec2(cy, 11.3));
		float h2 = h21(vec2(cy, 5.2));
		float s0 = cy * cl + h1 * 6.0;
		float t = (uv.y - s0) / (4.0 + 7.0 * h2);
		float side = h2 > 0.5 ? 1.0 : -1.0;
		if (t > 0.0 && t < 1.0 && h1 < rub * 0.8 && runoff < 0.5) {
			float c = side * (half_w - 0.55 - 0.9 * h1) + side * 0.35 * sin(t * 2.6);
			float d = abs(uv.x - c);
			skid = max(skid, cover(d, 0.12, aa) * sin(t * 3.14159) * 0.8);
		}
	}
	col *= 1.0 - 0.55 * skid;
	rough -= 0.12 * skid;

	// --- repair patches: newer, darker asphalt in a saw-cut rectangle ---------
	float patch_ = 0.0;
	float patch_edge = 0.0;
	{
		float pl = 33.0;
		float py = floor(uv.y / pl);
		float h1 = h21(vec2(py, lane + 0.5));
		if (h1 < 0.11 + 0.12 * runoff) {
			float h2 = h21(vec2(py, lane + 3.3));
			float h3 = h21(vec2(py, lane + 9.1));
			vec2 c = vec2((lane + 0.2 + 0.6 * h2) * 3.6 - 9.0, py * pl + 6.0 + h3 * 20.0);
			vec2 b = vec2(0.6 + 1.1 * h3, 1.2 + 4.0 * h2);
			float sd = sd_box(uv - c, b, 0.12);
			patch_ = 1.0 - smoothstep(-aa, aa, sd);
			patch_edge = cover(abs(sd), 0.025, aa);
		}
	}
	// newer asphalt: a little darker and browner-black, the same grain (the
	// first scan, shifted), less polished; the racing line soon rubbers it in
	vec3 fresh = tone_l * vec3(0.87, 0.86, 0.85) * TO_LIN(texture(detail_albedo, duv + vec2(0.41, 0.23)).rgb) / max(avg_a, vec3(0.01));
	fresh *= 1.0 - 0.35 * rmask;
	col = mix(col, fresh, patch_ * 0.75);
	rough = mix(rough, 0.68 - 0.15 * rmask, patch_);

	// --- crack sealant meanders ------------------------------------------------
	float tar = patch_edge;
#ifndef ROAD_LOW
	{
		vec2 q = uv * vec2(1.0 / 6.3, 1.0 / 23.0) + vec2(0.13, 0.71);
		float f = texture(macro, q).g;
		float fx = texture(macro, q + vec2(0.05 / 6.3, 0.0)).g;
		float fy = texture(macro, q + vec2(0.0, 0.05 / 23.0)).g;
		float gl = max(length(vec2(fx - f, fy - f)) / 0.05, 1e-3);
		float dmet = abs(f - 0.5) / gl;
		float where = smoothstep(0.68, 0.74, m2.b) * step(0.8, edge_d) * (1.0 - runoff);
		tar = max(tar, cover(dmet, 0.018, aa) * where * 0.8);
	}
#endif
	col = mix(col, col * 0.3, tar * 0.85);
	rough = mix(rough, 0.58, tar);
	// the joints: a faint darker line, the sealant flush with the surface
	col *= 1.0 - 0.3 * seam;
	rough -= 0.08 * seam;

	// --- the grid: oil drops under each car and launch rubber ahead of it ------
	float oil = 0.0;
	if (L.a > 0.01 && runoff < 0.5) {
		for (int k = 0; k < 12; k++) {
			vec2 p = uv - grid_slots[k];
			vec2 e = vec2(p.x / 0.6, (p.y + 0.4) / 1.25);
			float n = texture(macro, uv * 0.6 + float(k) * 0.13).r;
			oil = max(oil, 1.0 - smoothstep(0.35, 1.0, length(e) + (n - 0.5) * 0.7));
			// launch marks: from the rear tyres forwards, fading
			float t = (p.y + 1.4) / 11.0;
			if (t > 0.0 && t < 1.0) {
				float d = min(abs(p.x - 0.8), abs(p.x + 0.8));
				skid = max(skid, cover(d, 0.13, aa) * (1.0 - t) * 0.85);
				col *= 1.0 - 0.6 * cover(d, 0.13, aa) * (1.0 - t) * (1.0 - t);
			}
		}
	}
	col = mix(col, col * vec3(0.42, 0.4, 0.37), oil * 0.85);
	rough = mix(rough, 0.42, oil * 0.8);

	// --- damp patches where water lies, at the edges -----------------------------
	float damp = smoothstep(0.6, 0.68, m2.a * 0.6 + m3.g * 0.4) * (1.0 - smoothstep(0.4, 2.6, edge_d)) * step(-0.1, edge_d);
	// and a few seeps across the road where brine wicks up through a crack
	damp = max(damp, smoothstep(0.76, 0.82, m1.g * 0.6 + m3.r * 0.25 + m2.b * 0.15) * 0.8 * (1.0 - runoff) * (1.0 - rmask));
#ifdef ROAD_LOW
	// no screen space reflections on phones: a damp patch mirrors only the
	// bright sky there, so it is kept smaller and rougher
	damp *= 0.5;
#endif
	damp = clamp(max(damp, wet), 0.0, 1.0);
	col *= mix(1.0, 0.62, damp);
	rough = mix(rough, mix(0.06, 0.15, m3.b), damp);

	// --- the edge: blown dust, loose stones and a broken outer margin -----------
	float dusty = (1.0 - smoothstep(-0.1, 1.4, edge_d + (m3.r - 0.5) * 0.8)) * mix(0.12, 0.5, m3.g) * (1.0 - damp);
#ifdef ROAD_LOW
	// the phone renderer's flatter light makes a dust film read as a white band
	dusty *= 0.6;
#endif
	vec2 sc = floor(uv * 9.0);
	float sh = h21(sc);
	vec2 sp = fract(uv * 9.0) - 0.25 - 0.5 * vec2(h21(sc + 3.1), h21(sc + 5.7));
	float stone = (1.0 - smoothstep(0.08, 0.16 + aa * 9.0, length(sp))) * step(0.9, sh) * (1.0 - smoothstep(-0.3, 1.2, edge_d));
	float broken = smoothstep(-0.25, -1.1, edge_d + (m3.r - 0.5) * 0.7 + (m2.b - 0.5) * 0.4);
	vec3 dust = dust_l * mix(vec3(1.0), gb, 0.5);
	col = mix(col, dust, clamp(dusty + broken, 0.0, 1.0));
	col = mix(col, dust_l * mix(0.55, 1.15, h21(sc + 1.3)), stone * 0.9);
	rough = mix(rough, 0.95, clamp(dusty + broken + stone, 0.0, 1.0));

	// --- the paved run off: dust off the kerb, wheel tracks of cars that ran
	// wide, salt drifted against the barrier and its contact shadow ----------
	float contact = 1.0;
	if (runoff > 0.5) {
		float d_kerb = abs(uv.x) - half_w - 1.2;
		float d_wall = (uv.x > 0.0 ? L2.r : L2.g) * 16.0 - d_kerb;
		float from_kerb = 1.0 - smoothstep(0.0, 1.4, d_kerb + (m3.r - 0.5) * 0.9);
		float drift = 1.0 - smoothstep(0.1, 1.3, d_wall + (m3.g - 0.5) * 0.8 + (m2.r - 0.5) * 0.6);
		float runoff_dust = clamp(from_kerb * 0.45 + drift * 0.7, 0.0, 1.0) * (1.0 - damp);
#ifdef ROAD_LOW
		runoff_dust *= 0.6;
#endif
		col = mix(col, dust, runoff_dust);
		rough = mix(rough, 0.95, clamp(from_kerb + drift, 0.0, 1.0));
		// wheel tracks: an arc off the kerb and back, now and then
		float cl = 47.0;
		float cy = floor(uv.y / cl);
		float h1 = h21(vec2(cy, sign(uv.x) + 4.0));
		float t = (uv.y - cy * cl - 8.0 * h1) / (14.0 + 14.0 * h1);
		if (t > 0.0 && t < 1.0 && h1 < 0.45) {
			float c = sin(t * 3.14159) * (0.8 + 2.5 * h1);
			float d = min(abs(d_kerb - c), abs(d_kerb - c - 1.62));
			float w_ = cover(d, 0.12, aa) * sin(t * 3.14159);
			col = mix(col, col * 0.55, w_ * 0.8);
			rough -= 0.1 * w_;
		}
		contact = mix(0.45, 1.0, smoothstep(0.0, 0.45, d_wall));
	}

	ALBEDO = TO_OUT(col);
	ROUGHNESS = clamp(rough, 0.05, 1.0);
	SPECULAR = 0.5;
#ifndef ROAD_LOW
	vec3 na = texture(detail_normal, duv).rgb;
	na = mix(na, texture(detail_normal, duv2).rgb, a2);
	vec3 nb = texture(detail_normal_b, duv_b).rgb;
	vec3 nm = mix(na, nb, mb);
	float flat_ = clamp(tar + oil * 0.6 + damp * 0.7 + skid * 0.4 + patch_ * 0.3, 0.0, 1.0);
	NORMAL_MAP = mix(nm, vec3(0.5, 0.5, 1.0), flat_);
	NORMAL_MAP_DEPTH = mix(1.1, 0.45, smoothstep(30.0, 140.0, dist));
#endif
	AO = mix(1.0, COLOR.g, 0.9) * mix(1.0, 0.7, (1.0 - crack) * mb) * contact;
	AO_LIGHT_AFFECT = 0.0;
}
