// Terrace Pass's land (ground): made from code, no photographs.
// UV = map metres (x, y). COLOR: g = grime by the road (low beside the
// barriers), b = kind: 0.15 verge, 0.35 terraces (turf on the treads, dry
// stone on the risers), 0.45 meadow, 0.55 river gravel and bare earth,
// 0.65 slate rock (the cuttings and cliffs: strata), 0.75 scree;
// a = light map weight (village lamps; 0 at day).
//
// What the eye reads at chase height: the slate's beds (dark seams every
// 0.5 to 1.2 m, tilted a few degrees, broken by joints), the dry stone's
// courses of irregular stones without mortar, moss on their tops, turf that
// changes tone in patches. Fine detail fades with distance (detail_far), so
// nothing shimmers or grains far away; phones draw fewer octaves.
shader_type spatial;
render_mode cull_back;

uniform sampler2D macro : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 turf : source_color = vec3(0.30, 0.40, 0.19);
uniform vec3 turf_dry : source_color = vec3(0.46, 0.47, 0.25);
uniform vec3 moss_c : source_color = vec3(0.24, 0.33, 0.15);
uniform vec3 slate_c : source_color = vec3(0.30, 0.32, 0.34);
uniform vec3 slate_light : source_color = vec3(0.46, 0.47, 0.47);
uniform vec3 stone_c : source_color = vec3(0.52, 0.50, 0.45);
uniform vec3 earth_c : source_color = vec3(0.36, 0.29, 0.21);
uniform vec3 gravel_c : source_color = vec3(0.50, 0.48, 0.44);
uniform float detail_far = 90.0;
uniform float wet = 0.0;          // morning dew: a little gloss on the turf

varying vec3 v_world;
varying vec3 v_wn;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p, int oct) {
	float a = 0.5;
	float s = 0.0;
	for (int k = 0; k < 4; k++) {
		if (k >= oct) {
			break;
		}
		s += a * vnoise(p);
		p = p * 2.03 + vec2(17.1, 9.7);
		a *= 0.5;
	}
	return s;
}

void fragment() {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	int oct = 2;
#else
	int oct = 4;
#endif
	float kind = COLOR.b;
	float dist = length(v_world - CAMERA_POSITION_WORLD);
	float near = 1.0 - smoothstep(detail_far * 0.4, detail_far, dist);
	vec4 m = texture(macro, v_world.xz / 90.0);
	float slope = 1.0 - clamp(v_wn.y, 0.0, 1.0);          // 0 flat, 1 vertical
	vec2 xz = v_world.xz;
	float big = fbm(xz * 0.018, 2);
	float fine = fbm(xz * 0.9, oct) * near + 0.5 * (1.0 - near);
	// turf: patches of greener and drier grass, dark tussocks close up
	vec3 grass = mix(turf, turf_dry, smoothstep(0.35, 0.75, big + 0.25 * (m.r - 0.5)));
	grass *= 0.82 + 0.3 * fine;
	grass = mix(grass, moss_c, smoothstep(0.62, 0.8, fbm(xz * 0.12, 2)) * 0.6);
	// grass up close (2 to 30 m): blades combed one way by the wind, clumps
	// and dark roots between them, fading out by 60 m so nothing shimmers
	float close = 1.0 - smoothstep(30.0, 60.0, dist);
	float blade = vnoise(vec2(dot(xz, vec2(0.8, 0.6)) * 11.0, dot(xz, vec2(-0.6, 0.8)) * 2.4));
	float clump = vnoise(xz * 1.7 + 4.0);
	grass *= mix(1.0, (0.74 + 0.36 * blade) * (0.86 + 0.24 * clump), close);
	grass = mix(grass, turf_dry * 1.08, close * smoothstep(0.72, 0.9, blade * clump) * 0.5);
	// slate: beds tilted a few degrees, seams, joints, lighter weathered faces
	float bedh = v_world.y + 0.06 * v_world.x + 0.04 * v_world.z + 1.3 * fbm(xz * 0.04, 2);
	float bed = fract(bedh / mix(0.55, 1.2, hash(vec2(floor(bedh / 0.8), 3.0))));
	float seam = 1.0 - smoothstep(0.0, 0.06, bed) * smoothstep(1.0, 0.94, bed);
	float joint = smoothstep(0.96, 0.99, vnoise(vec2((v_world.x + v_world.z) * 0.7, floor(bedh / 0.8) * 3.1)));
	vec3 slate = mix(slate_c, slate_light, 0.35 * big + 0.35 * fine);
	slate *= 1.0 - 0.45 * max(seam, joint) * near;
	// benches every 4 to 7 m: a lighter weathered face over a dark undercut,
	// with turf on each ledge; these carry the strata at a distance
	float bh = (bedh + 2.5 * floor(vnoise(xz * 0.03) * 3.0)) / (3.5 + 4.0 * vnoise(vec2(floor(bedh / 6.0), 11.0)));
	float bench = fract(bh);
	float band_id = floor(bh);
	slate *= mix(0.88, 1.06, smoothstep(0.0, 0.55, bench)) * (0.95 + 0.1 * hash(vec2(band_id, 5.0)));
	// the gallery's rock (COLOR.b 0.92) is out of the weather: no turf, no moss
	float dry_rock = 1.0 - smoothstep(0.015, 0.03, abs(kind - 0.92));
	slate = mix(slate, turf * 0.8, smoothstep(0.9, 0.97, bench) * 0.8 * (1.0 - dry_rock));
	// rain streaks down the faces
	float streak = vnoise(vec2((v_world.x + v_world.z) * 0.35, v_world.y * 0.02));
	slate *= 0.9 + 0.18 * streak;
	slate = mix(slate, slate * vec3(1.3, 1.02, 0.76), dry_rock * (0.55 + 0.45 * vnoise(xz * 0.4 + v_world.y)));
	// blocky joints break the beds into slabs
	float slab = hash(vec2(floor((v_world.x + v_world.z) / (2.0 + 3.0 * hash(vec2(band_id, 2.0)))), band_id));
	slate *= 0.88 + 0.24 * slab;
	// a few diagonal joints cutting across the beds (open, dark, a stain below)
	float dj = fract((v_world.x * 0.8 - v_world.z * 0.6 + v_world.y * 1.1) / 9.0 + 0.3 * vnoise(xz * 0.05));
	float djoint = (1.0 - smoothstep(0.0, 0.012, abs(dj - 0.5))) * step(0.55, hash(vec2(floor((v_world.x * 0.8 - v_world.z * 0.6 + v_world.y * 1.1) / 9.0), 4.0)));
	slate *= 1.0 - 0.6 * djoint * near;
	// beds of uneven thickness: some thick and pale, some thin and dark
	slate *= 0.8 + 0.35 * hash(vec2(floor(bedh / 0.8), 9.0));
	slate = mix(slate, moss_c * 0.9, (smoothstep(0.7, 0.9, fbm(xz * 0.3 + v_world.y * 0.2, 2)) * 0.35) * (1.0 - dry_rock));
	// dry stone: courses of irregular stones, dark gaps, moss on the treads' edges
	float course = 0.32;
	float row = floor(v_world.y / course);
	float along = (v_world.x * 0.7 + v_world.z * 0.7) / (0.45 + 0.25 * hash(vec2(row, 1.0))) + hash(vec2(row, 7.0)) * 3.0;
	vec2 cell = vec2(floor(along), row);
	vec2 inside = vec2(fract(along), fract(v_world.y / course));
	float gap = 1.0 - smoothstep(0.0, 0.1, min(min(inside.x, 1.0 - inside.x), min(inside.y, 1.0 - inside.y)) * 2.0);
	vec3 stones = stone_c * (0.7 + 0.5 * hash(cell)) * mix(vec3(1.0), vec3(0.95, 0.97, 1.03), hash(cell + 3.0));
	stones = mix(stones, stones * 0.35, gap * near);
	// scree and gravel, earth
	vec3 scree = gravel_c * (0.7 + 0.5 * fbm(xz * 2.3, oct)) * (0.85 + 0.25 * big);
	vec3 earth = earth_c * (0.8 + 0.35 * fine);
	// The surface is chosen per pixel, not per triangle: rock, scree, earth
	// and grass from the interpolated (smooth) normal's slope and the height,
	// with noise on every threshold and a soft blend over a metre or three.
	// The vertex kind decides only the verge and the terraces (soft too).
	float nA = fbm(xz * 0.045, 2) - 0.5;
	float nB = fbm(xz * 0.21 + 7.3, 2) - 0.5;
	float sl = slope + 0.16 * nA + 0.13 * nB;
	// COLOR.b 0.92: rock whatever its tilt (the gallery's walls and portal faces)
	float w_rock = max(smoothstep(0.38, 0.58, sl), 1.0 - smoothstep(0.015, 0.03, abs(kind - 0.92)));
	float w_scree = smoothstep(0.22, 0.44, sl + 0.14 * nB) * (1.0 - w_rock) * smoothstep(-0.1, 0.15, nA + 0.1);
	// bare earth only on the low flats by the river, not on every low bank
	float w_earth = (1.0 - smoothstep(1.5, 5.0, v_world.y + 4.0 * nA)) * (1.0 - w_rock) * (1.0 - smoothstep(0.1, 0.22, slope));
	// the road's cuttings (COLOR.g low near the road): layered earth with
	// stones in it and a ragged grass lip, where the bank is steep
	// the road's cuttings: bare earth showing through the grass in soft,
	// broken patches (no bands, nothing that follows a triangle's edge: the
	// nearness to the road only scales them, smoothly)
	float by_road = clamp(1.0 - COLOR.g * 2.2, 0.0, 1.0);
	float patch_b = smoothstep(0.38, 0.68, fbm(xz * 0.07 + vec2(v_world.y * 0.04, 3.0), 2) + 0.25 * (vnoise(xz * 0.4) - 0.5));
	// (no slope threshold here: on a coarse mesh a slope edge follows the triangles)
	float w_bank = by_road * patch_b * 0.75;
	vec3 bank = earth_c * (0.85 + 0.3 * vnoise(xz * 0.9 + v_world.y * 0.3));
	bank = mix(bank, gravel_c * 0.9, smoothstep(0.55, 0.7, vnoise(xz * 2.2 + v_world.y * 1.3)) * 0.6);
	bank = mix(bank, stone_c * (0.7 + 0.5 * hash(floor(xz * 2.0))), step(0.82, vnoise(xz * 3.1 - v_world.y * 2.0)));
	float w_ter = smoothstep(0.26, 0.31, kind) * (1.0 - smoothstep(0.39, 0.44, kind));
	float w_verge = 1.0 - smoothstep(0.2, 0.28, kind);
	// sheep tracks: thin worn paths along the contours of the gentle
	// meadows, broken here and there, a bare line about half a metre wide
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	float reach_a = 30.0;
	float reach_b = 70.0;
#else
	float reach_a = 60.0;
	float reach_b = 160.0;
#endif
	float ch = (v_world.y + 2.5 * nA) / 6.5;
	float dh = abs(fract(ch) - 0.5) * 6.5;
	float tw = 0.5 * max(slope, 0.04);
	float track = (1.0 - smoothstep(tw * 0.5, tw, dh)) * smoothstep(0.08, 0.14, slope) * (1.0 - smoothstep(0.28, 0.36, slope))
			* step(0.45, vnoise(xz * 0.025 + 9.0)) * smoothstep(0.5, 0.9, COLOR.g) * (1.0 - smoothstep(reach_a, reach_b, dist));
	// (the sheep tracks are left out: from the road they read as stripes)
	vec3 natural = grass;
	natural = mix(natural, mix(earth, scree, 0.5 + 0.5 * nB), w_earth);
	natural = mix(natural, scree, w_scree);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	// phones: far rock faces as weathered, grown over slate (no bed stripes
	// that read as windows at a phone's resolution)
	vec3 slate_far = mix(slate_c * 1.1, mix(grass, moss_c, 0.4) * 1.05, 0.7) * (0.92 + 0.16 * big);
	slate = mix(slate, slate_far, smoothstep(25.0, 70.0, dist) * (1.0 - dry_rock));
#endif
	natural = mix(natural, slate, w_rock);
	// the lip: grass hangs over the top of the bank, ragged
	float lip = smoothstep(0.2, 0.26, sl + 0.08 * (vnoise(xz * 0.9) - 0.5));
	natural = mix(natural, bank, w_bank);
	// terraces: turf or crop rows on the treads, dry stone on the risers
	vec3 tread = grass;
	if (COLOR.a > 0.5 && w_ter > 0.01) {
		float a = COLOR.r * 3.14159;
		float across = dot(xz, vec2(-sin(a), cos(a)));
		float r = fract(across / 1.7);
		float bush = smoothstep(0.18, 0.32, r) * smoothstep(0.82, 0.68, r);
		bush *= 0.75 + 0.25 * vnoise(vec2(dot(xz, vec2(cos(a), sin(a))) * 1.3, across));
		// the rows fade into an even tread colour with distance: no hatching far off
		float rows_near = 1.0 - smoothstep(reach_a, reach_b, dist);
		tread = mix(grass * 0.92, mix(earth * 0.9, moss_c * 1.15, bush), rows_near);
	}
	// the risers: a darker, rougher turf (desktops build the dry stone walls
	// as geometry); painted stone here drew thin angular bands on coarse cells
	vec3 terr = mix(tread, grass * 0.72, smoothstep(0.3, 0.6, slope + 0.1 * nB));
	vec3 col = mix(natural, terr, w_ter);
	col = mix(col, mix(scree, grass, smoothstep(0.3, 0.9, COLOR.g)), w_verge);
	// within 80 m of the eye: patches of clover green, dry grass and moss
	// a few metres across, small stones in the grass
	float close80 = 1.0 - smoothstep(50.0, 80.0, dist);
	float patchy = vnoise(xz * 0.22 + 2.0);
	vec3 tint = mix(vec3(0.9, 1.02, 0.86), vec3(1.12, 1.04, 0.82), smoothstep(0.3, 0.7, patchy));
	float grassy = (1.0 - w_rock) * (1.0 - w_scree) * (1.0 - w_bank);
	col *= mix(vec3(1.0), tint, close80 * grassy * 0.8);
	float pebble = step(0.86, vnoise(xz * 3.3)) * close80 * grassy;
	col = mix(col, stone_c * (0.75 + 0.4 * hash(floor(xz * 3.3))), pebble * 0.7);
	// at the wall's foot (the first 2 to 3 m from the barrier): stones and
	// rank grass gathered against it
	float foot = (1.0 - smoothstep(0.03, 0.08, COLOR.g)) * (1.0 - w_verge);
	vec3 footc = mix(moss_c * 0.85, stone_c * (0.7 + 0.4 * hash(floor(xz * 2.0))), step(0.55, vnoise(xz * 1.9)));
	col = mix(col, footc, foot * 0.75);
	// far hills: broad shading over the slopes (big hollows darker, spurs
	// lighter) so no wide cell reads as one flat tone
	float broad = fbm(xz * 0.0035 + 1.7, 2) - 0.5;
	float far_f = smoothstep(120.0, 400.0, dist);
	col *= 1.0 + far_f * (0.34 * broad - 0.14 * slope);
	float rough = mix(0.95, 0.8, w_rock);
	ALBEDO = col * mix(0.9, 1.06, m.g);
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
	// the ground's own relief within 80 m: small humps, ruts and tussocks
	// tip the normal (desktops)
	if (close80 > 0.01) {
		float h0 = fbm(xz * 0.7, 3);
		float hx = fbm((xz + vec2(0.15, 0.0)) * 0.7, 3);
		float hz = fbm((xz + vec2(0.0, 0.15)) * 0.7, 3);
		vec3 bump = vec3(-(hx - h0), 0.0, -(hz - h0)) * 3.2 * close80 * (0.5 + 0.5 * grassy);
		NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(bump, 0.0)).xyz);
	}
#endif
	ROUGHNESS = clamp(rough - wet * 0.35 * (1.0 - slope), 0.3, 1.0);
	SPECULAR = 0.35;
}
