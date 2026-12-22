// Saltline: shared lighting for every lit surface of the place.
//
// - turbine shadows: the near turbines' blades and towers are traced
//   analytically against the sun, so their shadows sweep the road on both
//   renderers at no shadow-map cost (place.gd feeds the rotor angles)
// - baked_sun (phones): the sun's visibility baked per vertex in Blender
//   (COLOR.r) replaces real-time world shadows; the car still casts through
//   ATTENUATION
// - ambient occlusion baked per vertex in COLOR.g
// - a small physically based light(): Lambert diffuse and GGX specular

// The phone renderer (Compatibility) shades in display (sRGB) space: a colour
// written in shader code, a source_color uniform or texture all reach it
// unconverted, so a linear constant such as vec3(0.5) shows as 0.5 sRGB
// (linear 0.21) there, too dark, while Forward+ shows it right. Measured: an
// unshaded vec3(0.5) reads 0.737 on Forward+ and 0.502 on Compatibility.
// Shaders that mix colours with linear maths use TO_LIN on what they read
// (constants, uniforms, texture samples) and TO_OUT on ALBEDO, so both
// renderers get the same colour from the same code.
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
#define TO_LIN(c) pow(max(c, vec3(0.0)), vec3(2.2))
#define TO_OUT(c) pow(max(c, vec3(0.0)), vec3(1.0 / 2.2))
#define PHONE_RENDERER 1
#else
#define TO_LIN(c) (c)
#define TO_OUT(c) (c)
#endif

uniform vec3 sun_dir = vec3(0.904, 0.122, -0.403);
uniform vec4 tb_hub[6];
uniform vec4 tb_axis[6];
uniform vec4 tb_blade[6];
uniform int tb_count = 0;
uniform bool baked_sun = false;
// how far fine detail (photo textures, normal maps) reaches before it fades
// to the flat base colour: no fine noise in the distance, no shimmer
uniform float detail_far = 70.0;

varying vec3 v_world;
varying vec3 v_wnormal;
varying float v_sun;

float turbine_vis(vec3 p) {
	float vis = 1.0;
	for (int k = 0; k < 6; k++) {
		if (k >= tb_count) {
			break;
		}
		vec3 H = tb_hub[k].xyz;
		float R = tb_hub[k].w;
		vec3 N = tb_axis[k].xyz;
		float dn = dot(sun_dir, N);
		float t = dot(H - p, N) / (abs(dn) > 0.02 ? dn : 0.02);
		if (t > 0.0) {
			vec3 d = p + sun_dir * t - H;
			float r = length(d);
			if (r < R + 4.0) {
				vec3 b0 = tb_blade[k].xyz;
				vec3 b1 = cross(N, b0);
				float ang = atan(dot(d, b1), dot(d, b0));
				float a = mod(ang + 1.0471976, 2.0943951) - 1.0471976;
				float perp = r * abs(sin(a));
				float hw = mix(1.6, 0.35, clamp(r / R, 0.0, 1.0));
				float pen = 0.12 + t * 0.002;
				float blade = (1.0 - smoothstep(hw - pen, hw + pen, perp)) * step(0.0, cos(a))
						* (1.0 - smoothstep(R - pen, R + pen, r));
				float hub = 1.0 - smoothstep(2.2 - pen, 2.2 + pen, r);
				vis *= 1.0 - 0.85 * max(blade, hub);
			}
		}
		// the tower: a vertical tapered column under the hub
		vec2 sxz = sun_dir.xz;
		float tt = dot(H.xz - p.xz, sxz) / max(dot(sxz, sxz), 1e-4);
		if (tt > 0.0) {
			vec2 c = p.xz + sxz * tt - H.xz;
			float y = p.y + sun_dir.y * tt;
			float base = tb_axis[k].w;
			float rad = mix(2.3, 1.35, clamp((y - base) / max(H.y - base, 1.0), 0.0, 1.0));
			float pen2 = 0.12 + tt * 0.002;
			float inside = (1.0 - smoothstep(rad - pen2, rad + pen2, length(c))) * step(base, y) * step(y, H.y);
			vis *= 1.0 - 0.85 * inside;
		}
	}
	return vis;
}

#define COMMON_VERTEX v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; v_wnormal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
// sun visibility for this fragment; the baked value is COLOR.r
#define COMMON_SUN(baked) v_sun = turbine_vis(v_world) * (baked_sun ? (baked) : 1.0);

float detail_fade_at(vec3 p, vec3 cam) {
	return 1.0 - smoothstep(detail_far * 0.35, detail_far, length(p - cam));
}

void light() {
	vec3 Hh = normalize(VIEW + LIGHT);
	float ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	float ndh = clamp(dot(NORMAL, Hh), 0.0, 1.0);
	float ndv = clamp(dot(NORMAL, VIEW), 0.001, 1.0);
	float vdh = clamp(dot(VIEW, Hh), 0.0, 1.0);
	float a = max(ROUGHNESS * ROUGHNESS, 0.002);
	float a2 = a * a;
	float dd = ndh * ndh * (a2 - 1.0) + 1.0;
	float D = a2 / (PI * dd * dd);
	float k = a * 0.5;
	float Vis = 0.25 / ((ndl * (1.0 - k) + k) * (ndv * (1.0 - k) + k));
	vec3 F0 = mix(vec3(0.08 * SPECULAR_AMOUNT), ALBEDO, METALLIC);
	vec3 F = F0 + (1.0 - F0) * pow(1.0 - vdh, 5.0);
	float att = ATTENUATION * v_sun;
	DIFFUSE_LIGHT += LIGHT_COLOR * att * ndl / PI * (1.0 - METALLIC);
	SPECULAR_LIGHT += LIGHT_COLOR * att * ndl / PI * D * Vis * F;
}
