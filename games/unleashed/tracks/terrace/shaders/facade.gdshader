// Buildings (facade): walls, roofs, trim, shopfront glass and shutters.
// UV: x = metres along the facade from the building's left corner (seen
// from outside), y = metres above the building's base.
// UV2: x = window pattern + lit fraction (fractional part), y = seed.
// COLOR: r = tint index / 63 (tints[]), g = ambient occlusion, b = kind:
//   0.05 brick, 0.15 plaster, 0.25 stone, 0.35 concrete, 0.45 metal panel,
//   0.55 glass curtain, 0.65 roof, 0.75 painted trim, 0.85 shopfront glass,
//   0.95 roller shutter; a = street light weight.
// Windows are drawn here, on the flat wall, by pattern (spacing, window
// width x height, storey, ground floor height):
//   1 terrace sash 2.0 / 1.1 x 1.7 / 3.2 / 4.2     5 glass curtain 1.5 / full / 3.6 / 6.0
//   2 civic tall   3.0 / 1.4 x 2.4 / 3.8 / 4.6     6 industrial 3.0 / 2.4 x 2.6 panes / 4.0 / 4.2
//   3 slab ribbon  3.0 / 2.4 x 1.5 / 3.0 / 4.2     7 arched warehouse 3.0 / 1.6 x 2.6 / 3.6 / 4.2
//   4 office       1.5 / 1.3 x 2.6 / 3.6 / 5.0
// Each window has a frame, a reveal shadow (the inset look), a sill and an
// interior mapped room behind the glass, lit or dark by a hash against the
// lit fraction: warm, some cool, a few television flickers, curtains and
// blinds. Lit windows and shop displays are emissive so they read on phones.
shader_type spatial;
render_mode cull_back;
#include "res://games/unleashed/tracks/terrace/shaders/common.gdshaderinc"

uniform sampler2D brick_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D brick_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float brick_scale = 0.5;
uniform sampler2D plaster_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float plaster_scale = 0.5;
uniform sampler2D stone_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float stone_scale = 0.476;
uniform sampler2D concrete_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float concrete_scale = 0.476;
uniform sampler2D macro : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 tints[24];
uniform vec3 warm_light : source_color = vec3(1.0, 0.7, 0.4);
uniform vec3 cool_light : source_color = vec3(0.82, 0.88, 1.0);
uniform vec3 tv_light : source_color = vec3(0.45, 0.55, 1.0);
uniform float window_energy = 1.0;
uniform float shop_energy = 0.45;
uniform vec3 sky_low : source_color = vec3(0.09, 0.07, 0.06);
uniform vec3 sky_high : source_color = vec3(0.01, 0.012, 0.02);

void vertex() {
	COMMON_VERTEX
}

float h3(float a, float b, float c) {
	return hash12(vec2(a * 1.731 + c * 0.113, b * 2.417 + c * 0.071));
}

// colour of an interior seen through glass at (lx, ly) metres from the
// window's bottom centre; returns rgb, with the emitted share in .a terms
// handled by the caller (rooms are only seen lit or very dim)
vec3 room(vec2 p, vec3 d, float rw, float floor_y, float ceil_y, float depth, float hw, bool shop) {
	vec3 o = vec3(p, 0.0);
	float tx = ((d.x > 0.0 ? rw * 0.5 : -rw * 0.5) - o.x) / (abs(d.x) > 1e-4 ? d.x : 1e-4);
	float ty = ((d.y > 0.0 ? ceil_y : floor_y) - o.y) / (abs(d.y) > 1e-4 ? d.y : 1e-4);
	float tz = depth / max(d.z, 1e-4);
	float t = min(min(abs(tx), abs(ty)), tz);
	vec3 h = o + d * t;
	vec3 wallc = mix(vec3(0.75, 0.68, 0.58), vec3(0.6, 0.66, 0.7), step(0.6, hw));
	vec3 c;
	if (t == tz) {
		c = wallc;
		if (shop) {
			// shelves of goods on the back wall
			float shelf = step(0.5, fract(h.y / 0.45));
			c = mix(vec3(0.5, 0.42, 0.32), vec3(0.85, 0.75, 0.6) * (0.6 + 0.4 * hash12(floor(h.xy * vec2(4.0, 2.2)))), shelf);
		} else if (abs(h.x - (hw - 0.5) * rw * 0.5) < 0.35 && h.y > ceil_y * 0.35 && h.y < ceil_y * 0.7) {
			c = vec3(0.3, 0.25, 0.2) + 0.4 * hw;   // a picture or a doorway
		}
	} else if (t == abs(ty)) {
		c = d.y < 0.0 ? vec3(0.32, 0.22, 0.15) : vec3(0.95, 0.92, 0.86);
	} else {
		c = wallc * 0.8;
	}
	// furniture and fittings against the back half: dark low shapes (desks,
	// counters, sofas), a few tall ones (shelving, a standing lamp, a person)
	float fx = floor(h.x / 0.7 + hw * 17.0);
	float fr = hash12(vec2(fx, hw * 31.0));
	float top = shop ? mix(0.9, 1.3, fr) : mix(0.5, 1.0, fr);
	if (fr > 0.88) { top = mix(1.5, 2.0, fract(fr * 7.0)); }
	float furn = step(h.y, floor_y + top) * step(0.35, fract(fr * 3.7)) * step(depth * 0.35, h.z);
	c = mix(c, c * vec3(0.22, 0.2, 0.19), furn);
	// light falls off into the room and to the sides; the ceiling lamp hangs
	// over the middle, so the room is a pool, not a lit board
	float fall = mix(1.0, 0.4, clamp(h.z / depth, 0.0, 1.0));
	float lamp_x = (hw - 0.5) * rw * 0.4;
	float pool = 0.35 + 0.65 * exp(-pow((h.x - lamp_x) / (rw * 0.38), 2.0));
	pool *= mix(0.75, 1.0, smoothstep(floor_y, ceil_y, h.y));
	return c * fall * pool;
}

void fragment() {
	float fade = detail_fade_at(v_world, CAMERA_POSITION_WORLD);
	float kind = COLOR.b;
	int ti = clamp(int(COLOR.r * 63.0 + 0.5), 0, 23);
	vec3 tint = tints[ti];
	vec2 uv = UV;
	vec4 m = texture(macro, v_world.xz / 41.0 + v_world.yy / 29.0);
	vec4 m2 = texture(macro, uv / vec2(7.0, 5.0) + UV2.yy * 0.37);
	vec3 col;
	vec3 nrm = vec3(0.5, 0.5, 1.0);
	float rough = 0.85;
	float metal = 0.0;
	// --- the wall material ------------------------------------------------
	if (kind < 0.1) {
		vec2 t = uv * brick_scale;
		vec3 avg = textureLod(brick_albedo, vec2(0.5), 12.0).rgb;
		vec3 g = texture(brick_albedo, t).rgb / max(avg, vec3(0.02));
		col = tint * mix(vec3(1.0), g, mix(0.45, 0.9, fade));
		nrm = mix(nrm, texture(brick_normal, t).rgb, fade);
	} else if (kind < 0.2) {
		vec3 avg = textureLod(plaster_albedo, vec2(0.5), 12.0).rgb;
		vec3 g = texture(plaster_albedo, uv * plaster_scale).rgb / max(avg, vec3(0.02));
		col = tint * mix(vec3(1.0), g, mix(0.3, 0.7, fade));
		// plaster weathers in large patches
		col *= mix(0.8, 1.05, m2.g);
	} else if (kind < 0.3) {
		vec3 avg = textureLod(stone_albedo, vec2(0.5), 12.0).rgb;
		vec3 g = texture(stone_albedo, uv * stone_scale).rgb / max(avg, vec3(0.02));
		col = tint * mix(vec3(1.0), g, mix(0.4, 0.8, fade));
	} else if (kind < 0.4) {
		vec3 avg = textureLod(concrete_albedo, vec2(0.5), 12.0).rgb;
		vec3 g = texture(concrete_albedo, uv * concrete_scale).rgb / max(avg, vec3(0.02));
		col = tint * mix(vec3(1.0), g, mix(0.4, 0.8, fade));
		// precast panel joints every 3 m
		vec2 pj = abs(fract(uv / vec2(3.0, 3.0)) - 0.5);
		col *= 1.0 - 0.3 * step(0.485, max(pj.x, pj.y));
	} else if (kind < 0.5) {
		float seam = step(0.48, abs(fract(uv.x) - 0.5));
		col = tint * (1.0 - 0.35 * seam) * mix(0.9, 1.05, m2.r);
		rough = 0.45;
		metal = 0.6;
	} else if (kind < 0.6) {
		col = tint * 0.25;
		rough = 0.1;
		metal = 0.3;
	} else if (kind < 0.7) {
		vec3 avg = textureLod(concrete_albedo, vec2(0.5), 12.0).rgb;
		col = tint * mix(vec3(1.0), texture(concrete_albedo, uv * concrete_scale).rgb / max(avg, vec3(0.02)), 0.4 * fade);
		col *= mix(0.8, 1.05, m2.b);
		rough = 0.9;
	} else if (kind < 0.8) {
		col = tint * mix(0.9, 1.04, m2.r);
		rough = 0.6;
	} else if (kind < 0.9) {
		col = vec3(0.04);
		rough = 0.08;
	} else {
		// roller shutter: ribs every 0.1 m, scuffs and dents
		float rib = smoothstep(0.3, 0.5, abs(fract(uv.y / 0.1) - 0.5));
		col = tint * (0.75 + 0.25 * rib) * mix(0.75, 1.05, m2.g);
		rough = 0.5;
		metal = 0.5;
	}
	// --- windows ------------------------------------------------------------
	vec3 emit = vec3(0.0);
	float glass = 0.0;
	int pat = int(floor(UV2.x + 1e-3));
	float litf = fract(UV2.x + 1e-3);
	float seed = UV2.y;
	vec3 V = normalize(v_world - CAMERA_POSITION_WORLD);
	vec3 N = normalize(v_wnormal);
	bool vertical = abs(N.y) < 0.3;
	if (kind > 0.8 && kind < 0.9 && vertical && pat == 8) {
		// office and pit glazing (pattern 8): 1.5 m bays of full height glass
		// with slim mullions and a transom, an open plan room behind lit by
		// cool ceiling strips, desks and screens, people at the glass
		vec3 T = normalize(cross(vec3(0.0, 1.0, 0.0), N));
		vec3 d = vec3(dot(V, T), V.y, -dot(V, N));
		float bay = 1.5;
		float cx = floor(uv.x / bay);
		float lx = uv.x - (cx + 0.5) * bay;
		float ly = uv.y - floor(uv.y / 4.2) * 4.2;
		float hw = h3(floor(cx / 4.0), seed, 8.0);
		vec3 rc = room(vec2(lx, ly), d, bay * 4.0, -0.1, 3.3, 7.0, hw, false);
		// ceiling strips seen through the glass
		float tc = (3.3 - ly) / max(d.y, 1e-3);
		float strip = step(0.0, d.y) * step(abs(fract((tc * max(d.z, 0.0)) / 1.8) - 0.5), 0.07);
		float on = step(0.15, hw);
		vec3 lc = mix(cool_light, warm_light * 1.1, step(0.82, hw));
		float mull = max(step(bay * 0.5 - 0.05, abs(lx)), step(abs(ly - 3.0), 0.04));
		mull = max(mull, step(ly, 0.08) + step(4.1, ly));
		vec3 inner = rc + vec3(1.2) * strip;
		emit = inner * lc * shop_energy * 1.6 * on * (1.0 - mull);
		vec3 rv = reflect(V, N);
		vec3 sky = mix(sky_low, sky_high, clamp(rv.y * 2.0, 0.0, 1.0));
		float fres = 0.15 + 0.85 * pow(1.0 - clamp(dot(-V, N), 0.0, 1.0), 4.0);
		col = mix(inner * 0.04 + sky * fres, vec3(0.07, 0.075, 0.08), mull);
		glass = 1.0 - mull;
		rough = mix(0.35, 0.05, glass);
		metal = 0.4 * mull;
	} else if (kind > 0.8 && kind < 0.9 && vertical) {
		// shopfront glass: a deep lit display, 3 m bays
		vec3 T = normalize(cross(vec3(0.0, 1.0, 0.0), N));
		vec3 d = vec3(dot(V, T), V.y, -dot(V, N));
		float cx = floor(uv.x / 3.0);
		float lx = uv.x - (cx + 0.5) * 3.0;
		float hw = h3(cx, seed, 3.0);
		vec3 rc = room(vec2(lx, uv.y), d, 3.0, -0.2, 3.4, 3.0, hw, true);
		float on = step(0.12, hw);
		vec3 lc = mix(warm_light, cool_light, step(0.75, hw));
		float mull = step(1.42, abs(lx));
		emit = rc * lc * shop_energy * on * (1.0 - mull);
		col = mix(rc * 0.05, vec3(0.05), mull);
		glass = 1.0 - mull;
		rough = 0.06;
	} else if (pat > 0 && pat < 8 && vertical) {
		float sp = 2.0; float ww = 1.1; float wh = 1.7; float st = 3.2; float gf = 4.2;
		if (pat == 2) { sp = 3.0; ww = 1.4; wh = 2.4; st = 3.8; gf = 4.6; }
		else if (pat == 3) { sp = 3.0; ww = 2.4; wh = 1.5; st = 3.0; gf = 4.2; }
		else if (pat == 4) { sp = 1.5; ww = 1.3; wh = 2.6; st = 3.6; gf = 5.0; }
		else if (pat == 5) { sp = 1.5; ww = 1.42; wh = 2.9; st = 3.6; gf = 6.0; }
		else if (pat == 6) { sp = 3.0; ww = 2.4; wh = 2.6; st = 4.0; gf = 4.2; }
		else if (pat == 7) { sp = 3.0; ww = 1.6; wh = 2.6; st = 3.6; gf = 4.2; }
		float sill = (pat == 5) ? 0.35 : max(0.25, (st - wh) * 0.42);
		if (uv.y >= gf) {
			float si = floor((uv.y - gf) / st);
			float ly = uv.y - gf - si * st - sill;
			float cx = floor(uv.x / sp);
			float lx = uv.x - (cx + 0.5) * sp;
			// window rhythm, one per building from floor(seed) (city.py's
			// window_layout() mirrors this in whole numbers for the desktop
			// sills): 0, 5 regular; 1 pairs drawn together; 2 every third
			// bay a blind pier; 3 ribbon glazing (offices, slabs) or wide and
			// narrow alternating; 4 wide and narrow alternating
			float r0 = floor(seed);
			float rm = mod(r0, 6.0);
			float off = 0.0;
			float blank = 0.0;
			if (rm == 1.0) {
				float k = min(sp * 0.2, max(0.0, (sp - ww) * 0.5 - 0.08));
				off = mod(cx, 2.0) < 0.5 ? k : -k;
			} else if (rm == 2.0) {
				blank = step(1.5, mod(cx + r0, 3.0));
			} else if (rm == 3.0 && (pat == 3 || pat == 4 || pat == 5)) {
				ww = sp - 0.1;
			} else if (rm == 3.0 || rm == 4.0) {
				ww = mod(cx, 2.0) < 0.5 ? min(sp - 0.3, ww * 1.45) : ww * 0.75;
			}
			// a few blind (filled in) windows on the old masonry
			if (pat <= 2 || pat >= 6) {
				blank = max(blank, step(mod(cx * 7.0 + si * 3.0 + r0, 17.0), 0.5));
			}
			lx -= off;
			float hw = h3(cx + seed * 13.1, si, seed);
			float hw2 = h3(si + 3.7, cx + seed, 5.0);
			if (pat == 4 || pat == 5 || pat == 3) {
				// offices and slabs light by the floor and the tenancy, not the window
				float ten = floor(cx / (pat == 3 ? 3.0 : 6.0));
				hw = mix(h3(ten + seed * 5.3, si, seed + 1.0), hw, 0.18);
				hw2 = mix(h3(ten + 1.3, si + seed, 6.0), hw2, 0.3);
			}
			float in_x = step(abs(lx), ww * 0.5);
			float in_y = step(0.0, ly) * step(ly, wh);
			float inside = in_x * in_y * (1.0 - blank);
			if (pat == 7 && ly > wh - ww * 0.5) {
				vec2 q = vec2(lx, ly - (wh - ww * 0.5));
				inside = in_y * step(length(q), ww * 0.5) * (1.0 - blank);
			}
			// reveal shadow just outside the opening (light from above and the street)
			float ex = abs(lx) - ww * 0.5;
			float ey = max(-ly, ly - wh);
			float near_edge = (1.0 - inside) * step(max(ex, ey), 0.14) * step(-0.01, max(ex, ey)) * (1.0 - blank);
			col *= 1.0 - 0.45 * near_edge * (ly > wh * 0.5 ? 1.0 : 0.6);
			// a blind window: a shallow recess of the wall itself
			float bl = blank * in_x * in_y;
			col *= 1.0 - 0.22 * bl * (1.0 - smoothstep(0.0, 0.12, min(ww * 0.5 - abs(lx), wh - ly)));
			// sill and lintel bands
			float sillb = (1.0 - inside) * step(abs(lx), ww * 0.5 + 0.1) * step(-0.12, ly) * step(ly, 0.0) * (1.0 - blank);
			col = mix(col, vec3(0.62, 0.6, 0.55) * (0.7 + 0.3 * m2.r), sillb * step(float(pat), 3.5) * step(0.5, fade + 0.6));
			// dirt streaks under the sill
			float streak = (1.0 - inside) * step(abs(lx), ww * 0.45) * step(-1.6, ly) * step(ly, -0.12);
			col *= 1.0 - 0.25 * streak * smoothstep(0.3, 0.7, texture(macro, vec2(uv.x * 1.7, uv.y * 0.05)).g);
			if (inside > 0.5) {
				// the glass sits back in the wall: trace the view ray to the
				// glass plane; where it lands outside the opening we see the
				// reveal (lit sides, a dark head, a pale sill)
				vec3 T0 = normalize(cross(vec3(0.0, 1.0, 0.0), N));
				vec3 d0 = vec3(dot(V, T0), V.y, -dot(V, N));
				float rd = pat == 5 ? 0.04 : (pat == 4 ? 0.12 : (pat == 3 ? 0.1 : 0.2));
				vec2 q = vec2(lx, ly) + d0.xy * (rd / max(d0.z, 0.08));
				float rx = abs(q.x) - ww * 0.5;
				float ry = max(-q.y, q.y - wh);
				if (pat == 7 && q.y > wh - ww * 0.5) {
					ry = max(ry, length(vec2(q.x, q.y - (wh - ww * 0.5))) - ww * 0.5);
				}
				if (max(rx, ry) > 0.0) {
					float sh = q.y > wh ? 0.3 : (q.y < 0.0 ? 0.85 : 0.6);
					col *= sh;
					inside = 0.0;
				}
				lx = q.x;
				ly = q.y;
			}
			if (inside > 0.5) {
				// frame and glazing bars
				float fw = 0.06;
				float fx = ww * 0.5 - abs(lx);
				float fy = min(ly, wh - ly);
				float frame = step(min(fx, fy), fw);
				if (pat == 1) {
					frame = max(frame, step(abs(ly - wh * 0.5), 0.03));
					frame = max(frame, step(abs(lx), 0.02) * step(ly, wh * 0.5));
				} else if (pat == 6) {
					vec2 pane = abs(fract(vec2(lx, ly) / vec2(0.6, 0.65)) - 0.5);
					frame = max(frame, step(0.47, max(pane.x, pane.y)));
				} else if (pat == 3 || pat == 2) {
					frame = max(frame, step(abs(lx), 0.025));
				} else if (pat == 4 || pat == 5) {
					frame = max(frame, step(abs(ly - wh * 0.78), 0.025));
				}
				vec3 T = normalize(cross(vec3(0.0, 1.0, 0.0), N));
				vec3 d = vec3(dot(V, T), V.y, -dot(V, N));
				float rw = max(sp * 0.96, ww * 1.4);
				vec3 rc = room(vec2(lx, ly), d, rw, -sill, st - sill - 0.3, 4.0, hw2, false);
				bool lit = hw < litf;
				vec3 lc = warm_light;
				if (hw2 > 0.88) { lc = cool_light * 0.7; }
				float e = window_energy;
				if (hw2 > 0.94) {
					lc = tv_light;
					e *= 0.55 + 0.45 * sin(TIME * 7.0 + seed * 3.0) * sin(TIME * 2.3 + cx);
				}
				// curtains and blinds
				float h4 = h3(cx, si, seed + 9.0);
				vec2 wq = vec2(lx / ww + 0.5, ly / wh);
				float curtain = 0.0;
				if (h4 < 0.3) {
					float gap = 0.15 + 0.5 * h4 / 0.3;
					curtain = step(abs(wq.x - 0.5), 0.5) * (1.0 - step(abs(wq.x - 0.5), gap * 0.5));
				} else if (h4 < 0.45) {
					curtain = step(1.0 - 0.45, wq.y);
				}
				vec3 cur = mix(vec3(0.85, 0.6, 0.35), vec3(0.7, 0.72, 0.75), step(0.5, hw2));
				vec3 inner = mix(rc, cur * 0.6, curtain);
				// dark glass reflects the night sky and the street glow
				vec3 rv = reflect(V, N);
				vec3 sky = mix(sky_low, sky_high, clamp(rv.y * 2.0, 0.0, 1.0));
				float fres = 0.2 + 0.8 * pow(1.0 - clamp(dot(-V, N), 0.0, 1.0), 4.0);
				if (lit) {
					// no two rooms alike: brightness, warmth and the lamp's fall to the sill
					float hv = h3(cx + 5.3, si * 1.7, seed + 2.0);
					lc = mix(lc, lc * vec3(0.95, 1.0, 1.08), step(0.5, hv) * step(hw2, 0.88));
					e *= mix(0.35, 1.15, hv * hv) * (0.7 + 0.45 * clamp(wq.y, 0.0, 1.0));
					emit = inner * lc * e * (1.0 - frame);
					col = mix(inner * 0.08 + sky * fres, vec3(0.06, 0.06, 0.06), frame);
				} else {
					col = mix(inner * 0.025 + sky * fres, vec3(0.05), frame);
				}
				glass = 1.0 - frame;
				rough = mix(0.5, 0.12, glass);
				metal = 0.0;
			}
		}
	}
	// --- weathering -----------------------------------------------------------
	if (glass < 0.5 && kind < 0.8) {
		// each building its own age: brightness and warmth drift by seed
		float age = fract(sin(UV2.y * 12.9898) * 43758.5453);
		col *= mix(vec3(0.82, 0.8, 0.78), vec3(1.06, 1.03, 1.0), age);
		// rising damp at the foot, its edge wandering 0.4 to 1.4 m up
		float damp_h = mix(0.4, 1.4, texture(macro, vec2(uv.x / 9.0, UV2.y * 0.13)).g);
		col *= mix(vec3(0.5, 0.52, 0.5), vec3(1.0), smoothstep(damp_h - 0.5, damp_h + 0.2, uv.y));
		// rain streaks: long vertical runs, heavier towards the roofline
		float st = texture(macro, vec2(uv.x * 0.9 + UV2.y * 0.31, uv.y * 0.035)).r;
		float st2 = texture(macro, vec2(uv.x * 2.7 + UV2.y * 0.17, uv.y * 0.06 + 0.5)).b;
		float streaks = smoothstep(0.5, 0.85, st * 0.6 + st2 * 0.5);
		col *= 1.0 - 0.28 * streaks * mix(0.5, 1.0, fade);
		// soot and weathering in large patches
		col *= mix(0.84, 1.04, m.r);
		rough = mix(rough, rough * 0.8, streaks * 0.5);
	}
	ALBEDO = col * mix(1.0, COLOR.g, 0.8);
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = mix(0.5, 0.7, glass);
	NORMAL_MAP = mix(nrm, vec3(0.5, 0.5, 1.0), glass);
	NORMAL_MAP_DEPTH = 0.6;
	EMISSION = emit + ALBEDO * night_light(v_world, max(uv.y, 0.0), COLOR.a, uv.x);
	ALBEDO = PHONE_OUT(ALBEDO);
	EMISSION = PHONE_OUT(EMISSION);
}
