// Salt flats, embankments, dykes and salt heaps (ground_salt). World-space
// mapping. Base colour is smooth: warm salt white in the pans, dry ochre
// earth in broad patches and on higher ground, grey mud and wet sheen at the
// water line, rock on steep banks by the lagoon. COLOR.b = 1 marks pure salt
// (heaps, dykes). The salt crust ridges are a normal detail map that fades
// with distance.
shader_type spatial;
render_mode cull_back;
#include "res://games/unleashed/tracks/saltline/shaders/common.gdshaderinc"

uniform vec3 salt : source_color = vec3(0.8, 0.77, 0.74);
uniform vec3 salt_pink : source_color = vec3(0.84, 0.72, 0.7);
uniform vec3 earth : source_color = vec3(0.6, 0.53, 0.45);
uniform vec3 mud : source_color = vec3(0.42, 0.39, 0.37);
uniform vec3 rock : source_color = vec3(0.4, 0.37, 0.34);
uniform sampler2D macro : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D crust : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
// the photoscanned crust (Mud Cracked Dry Riverbed 002) at 4 m a tile: its
// cracks and plates become the salt crust's, its colour the dry earth's
uniform sampler2D scan_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D scan_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float scan_metres = 4.0;

void vertex() {
	COMMON_VERTEX
}

void fragment() {
	COMMON_SUN(COLOR.r)
	float fade = detail_fade_at(v_world, CAMERA_POSITION_WORLD);
	float dist = length(v_world - CAMERA_POSITION_WORLD);
	vec4 m = texture(macro, v_world.xz / 1400.0);
	vec4 m1 = texture(macro, v_world.xz / 420.0 + 0.21);
	vec4 m2 = texture(macro, v_world.xz / 90.0 + 0.37);
	vec4 m3 = texture(macro, v_world.xz / 17.0 + 0.71);
	float y = v_world.y;
	// where the ground is salt: low flats, broken by patches of dry earth
	float pure = COLOR.b;
	float saltiness = clamp(smoothstep(0.72, 0.55, m.r * 0.7 + m1.g * 0.3) * (1.0 - smoothstep(2.0, 6.0, y)) + pure, 0.0, 1.0);
	// the scan, two samples turned against each other so no 4 m tile repeats
	vec2 su = v_world.xz / scan_metres;
	vec2 su2 = mat2(vec2(0.8, -0.6), vec2(0.6, 0.8)) * v_world.xz / (scan_metres * 1.37) + 0.5;
	float sb = smoothstep(0.4, 0.6, m2.a);
	vec3 savg = TO_LIN(textureLod(scan_albedo, vec2(0.5), 14.0).rgb);
	vec3 sc = mix(TO_LIN(texture(scan_albedo, su).rgb), TO_LIN(texture(scan_albedo, su2).rgb), sb) / max(savg, vec3(0.01));
	float sl = dot(sc, vec3(0.3, 0.5, 0.2));
	vec3 s = mix(TO_LIN(salt), TO_LIN(salt_pink), smoothstep(0.4, 0.85, m1.b) * 0.9);
	vec3 e = TO_LIN(earth) * mix(0.85, 1.1, m1.a) * mix(vec3(1.0), sc, 0.8);
	// salt: the crust's plates a little whiter, its cracks grey with dust
	s *= mix(1.0, clamp(mix(0.75, 1.12, smoothstep(0.55, 1.1, sl)), 0.6, 1.15), 0.85);
	vec3 col = mix(e, s, saltiness);
	col *= mix(0.88, 1.06, m2.r) * mix(0.96, 1.04, m3.g);
	float wetness = (1.0 - smoothstep(0.1, 0.7, y)) * (1.0 - pure);
	float steep = smoothstep(0.25, 0.55, 1.0 - v_wnormal.y) * (1.0 - smoothstep(1.5, 4.0, y)) * (1.0 - pure);
	vec3 rk = TO_LIN(rock) * mix(vec3(1.0), TO_LIN(texture(rock_albedo, v_world.xz / 3.0 + v_world.yy / 3.0).rgb)
			/ max(TO_LIN(textureLod(rock_albedo, vec2(0.5), 12.0).rgb), vec3(0.02)), 0.75);
	col = mix(col, TO_LIN(mud) * mix(0.85, 1.1, m2.b) * mix(vec3(1.0), sc, 0.5), wetness);
	// the fine popcorn crust close by
	vec4 crf = texture(crust, v_world.xz / 1.3 + 0.41);
	col *= mix(1.0, mix(0.97, 1.03, crf.a * fade), saltiness);
	// crystals at the waterline: a white crust band just above the wet mud
	float band = smoothstep(0.08, 0.2, y) * (1.0 - smoothstep(0.3, 0.5 + 0.25 * m2.g, y)) * (1.0 - pure);
	col = mix(col, TO_LIN(vec3(0.93, 0.91, 0.88)) * mix(0.92, 1.03, crf.a), band * 0.85);
	// service tracks across the flats: pairs of compacted, greyer wheel ruts
	vec2 tq = v_world.xz / vec2(310.0, 190.0);
	float tf = texture(macro, tq).g;
	float tgx = texture(macro, tq + vec2(0.5 / 310.0, 0.0)).g - tf;
	float tgy = texture(macro, tq + vec2(0.0, 0.5 / 190.0)).g - tf;
	float tgl = max(length(vec2(tgx, tgy)) / 0.5, 1e-5);
	float td = (tf - 0.5) / tgl;
	float taa = max(fwidth(td), 1e-3);
	float ruts = 0.0;
	for (int k = 0; k < 2; k++) {
		float dd = abs(td - (float(k) - 0.5) * 1.7);
		ruts = max(ruts, clamp((min(dd + 0.5 * taa, 0.22) - max(dd - 0.5 * taa, -0.22)) / taa, 0.0, 1.0));
	}
	ruts *= smoothstep(0.45, 0.6, m1.r) * saltiness * (1.0 - steep) * (1.0 - wetness) * (1.0 - pure);
	col = mix(col, col * vec3(0.78, 0.77, 0.76), ruts * 0.8);
	col = mix(col, rk, steep);
	ALBEDO = TO_OUT(col);
	ROUGHNESS = mix(mix(mix(0.92, 0.82, saltiness), 0.3, wetness * (1.0 - steep)), 0.6, band) - 0.1 * ruts;
	SPECULAR = 0.45;
	vec3 sn = mix(texture(scan_normal, su).rgb, texture(scan_normal, su2).rgb, sb);
	vec3 cn = mix(sn, crf.rgb, 0.3 * fade);
	float nf = mix(1.0, 0.35, smoothstep(25.0, 160.0, dist));
	NORMAL_MAP = mix(vec3(0.5, 0.5, 1.0), cn, nf * max((1.0 - steep) * (1.0 - wetness * 0.7) * (1.0 - ruts * 0.6), band * 0.6));
	NORMAL_MAP_DEPTH = mix(0.9, 0.6, saltiness);
	AO = mix(1.0, COLOR.g, 0.85) * mix(0.8, 1.0, smoothstep(0.35, 0.8, sl));
	AO_LIGHT_AFFECT = 0.0;
}
