// Precast concrete barriers (wall_concrete). UV: x = metres along the lap,
// y = metres along the profile (up the face, over the top, down the back).
// COLOR.b = paint scheme (zone + 0.5) / 8: 0 bare and limewashed units,
// 1 pit wall navy and white, 2 corner red and white, 3 unpainted top.
// Every 4 m unit has a sealed joint with chamfered edges; the paint is worn
// to the concrete where its grain is deepest; rain streaks run down from
// the top, road dirt splashes the foot, and tyres have left black smears in
// the corners. Concrete grain and normal at 1024 texels per metre.
shader_type spatial;
render_mode cull_back;
#include "res://games/unleashed/tracks/saltline/shaders/common.gdshaderinc"

uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float detail_scale = 0.476;     // 2048 px over 2.1 m
uniform float unit = 4.0;
uniform vec3 bare : source_color = vec3(0.6, 0.58, 0.55);
uniform vec3 limewash : source_color = vec3(0.82, 0.8, 0.76);
uniform vec3 navy : source_color = vec3(0.12, 0.16, 0.24);
uniform vec3 white : source_color = vec3(0.86, 0.85, 0.82);
uniform vec3 red : source_color = vec3(0.66, 0.12, 0.09);
uniform vec3 dirt : source_color = vec3(0.42, 0.37, 0.31);

void vertex() {
	COMMON_VERTEX
}

void fragment() {
	// glTF flips v: the mesh's UV.y is 1 minus the metres up the profile
	float vy = 1.0 - UV.y;
	COMMON_SUN(COLOR.r)
	float fade = detail_fade_at(v_world, CAMERA_POSITION_WORLD);
	float aa = max(fwidth(UV.x), 1e-4);
	int zone = int(COLOR.b * 8.0);
	float panel = floor(UV.x / unit);
	float ph = fract(sin(panel * 78.233 + float(zone) * 3.1) * 43758.5453);
	bool odd = mod(panel, 2.0) > 0.5;
	vec3 pa = zone == 1 ? (odd ? navy : white) : zone == 2 ? (odd ? red : white) : (odd ? bare : limewash);
	bool painted = zone == 1 || zone == 2 || (zone == 0 && !odd);
	if (zone == 3) {
		pa = bare;
		painted = false;
	}
	pa = TO_LIN(pa);
	vec2 duv = vec2(UV.x, vy) * detail_scale + vec2(panel * 0.37, 0.0);
	vec3 davg = TO_LIN(textureLod(detail_albedo, vec2(0.5), 12.0).rgb);
	// the scan's fine grain only: divided by its own local average (a blurred
	// mip), so its large pale stains do not print as blotches on every unit
	vec3 d = TO_LIN(texture(detail_albedo, duv).rgb) / max(TO_LIN(textureLod(detail_albedo, duv, 6.0).rgb), vec3(0.02));
	float g = dot(d, vec3(0.333));
	vec4 m = texture(macro, vec2(UV.x / 31.0, vy / 9.0 + COLOR.b));
	vec4 mf = texture(macro, vec2(UV.x / 5.3, vy / 2.1) + ph);
	// each unit was cast on its own day: its own tone
	vec3 concrete = TO_LIN(bare) * mix(vec3(1.0), d, 0.45) * mix(0.9, 1.06, m.r) * mix(0.9, 1.08, ph);
	vec3 col = concrete;
	float rough = 0.9;
	float ju = UV.x - (panel + 0.5) * unit;           // -2..2 within the unit
	float dj = unit * 0.5 - abs(ju);                  // metres to the joint
	if (painted) {
		// chipped paint: where the grain is deepest, along the unit's ends and
		// on the arris at the top of the face (hit by wheels and wheel loaders)
		// flakes, not blotches: the grain decides, a fine noise breaks it up and
		// the large scale only says where the paint is older
		vec4 mc = texture(macro, vec2(UV.x, vy) * vec2(1.7, 2.3) + ph);
		float chips = (1.0 - smoothstep(0.52, 0.66, g + 0.3 * (mc.g - 0.5) + 0.12 * (mf.g - 0.5) + 0.06)) * 0.85;
		chips = max(chips, (1.0 - smoothstep(0.02, 0.08, dj + (mf.r - 0.5) * 0.06)) * step(0.5, mf.g));
		vec3 paint = pa * mix(vec3(1.0), d, 0.2) * mix(0.88, 1.04, ph);
		col = mix(paint, concrete, chips);
		rough = mix(0.55, 0.9, chips);
	}
	// rain streaks from the top of the face down, in vertical runs, and a few
	// rust runs from the lifting anchors at each unit's third points
	float face_h = clamp(vy / 1.1, 0.0, 1.0);
	float runs = TO_LIN(texture(detail_albedo, vec2(UV.x * 0.41 + panel * 0.13, vy * 0.015)).rgb).g / max(davg.g, 0.02);
	float streaks = smoothstep(0.8, 1.2, runs) * smoothstep(0.1, 0.85, face_h) * mix(0.35, 1.0, m.b);
	col *= 1.0 - 0.32 * streaks;
	float anchor = min(abs(ju - unit / 6.0), abs(ju + unit / 6.0));
	float rust = (1.0 - smoothstep(0.015, 0.05 + 0.04 * (1.0 - face_h), anchor + (mf.g - 0.5) * 0.03)) * smoothstep(0.35, 0.95, face_h) * step(0.55, ph);
	col = mix(col, col * vec3(0.62, 0.36, 0.2), rust * 0.7);
	// salt bloom: white efflorescence wicking up from the salty ground
	float bloom = (1.0 - smoothstep(0.1, 0.3 + 0.08 * mf.r, vy)) * smoothstep(0.5, 0.75, m.a) * smoothstep(0.3, 0.6, mf.b);
	col = mix(col, TO_LIN(vec3(0.8, 0.78, 0.74)) * mix(0.9, 1.05, g), bloom * 0.35);
	// road dirt at the foot
	float foot = (1.0 - smoothstep(0.0, 0.3 + 0.2 * m.a, vy));
	col = mix(col, TO_LIN(dirt) * mix(vec3(1.0), d, 0.4), foot * 0.6 * (1.0 - bloom));
	// tyre smears at hub height, heaviest in the corners
	float smear = smoothstep(0.58, 0.8, texture(macro, vec2(UV.x / 6.0, vy * 0.9)).b)
			* smoothstep(0.12, 0.22, vy) * (1.0 - smoothstep(0.5, 0.72, vy + (mf.r - 0.5) * 0.1)) * (zone == 2 ? 1.0 : 0.0);
	col *= 1.0 - 0.8 * smear;
	// the joint between units: a dark sealed gap with chamfered edges
	float gap = 1.0 - smoothstep(0.008, 0.012 + aa, dj);
	float chamfer = 1.0 - smoothstep(0.012, 0.03 + aa, dj);
	col *= mix(1.0, 0.22, gap) * mix(1.0, 0.8, chamfer - gap);
	ALBEDO = TO_OUT(col);
	ROUGHNESS = rough - 0.2 * smear;
	SPECULAR = 0.45;
	vec3 nm = mix(vec3(0.5, 0.5, 1.0), texture(detail_normal, duv).rgb, mix(0.5, 0.9, fade));
	nm.x += sign(ju) * 0.35 * (chamfer - gap);
	NORMAL_MAP = nm;
	// the scan's relief is a cast wall's (big formwork bumps): at the low sun
	// full strength lit them as pale blotches on every unit, so it is shallow
	NORMAL_MAP_DEPTH = 0.35;
	// contact: the ground's shadow at the foot of the barrier
	AO = mix(1.0, COLOR.g, 0.9) * mix(1.0, 0.6, gap) * mix(0.55, 1.0, smoothstep(-0.12, 0.25, vy));
	AO_LIGHT_AFFECT = 0.0;
}
