extends RefCounted
## GLSL for Ray traced reflections, as compute shader sources (compiled at
## run time with RenderingDevice.shader_compile_spirv_from_source).
##
## TRACE      one reflection ray per traced pixel (half or full resolution):
##            rebuilds the surface from depth and normal_roughness, walks the
##            static hierarchy and every car's own hierarchy, shades the hit
##            (base colour, sun with a shadow ray, ambient, emission) and
##            writes radiance times coverage plus a guide (distance, normal,
##            roughness) for the later passes.
## TEMPORAL   reprojects last frame's result with the engine's motion
##            vectors, clamps it to this frame's 3x3 neighbourhood (no ghost
##            trails) and blends.
## COMPOSITE  full resolution: an edge aware gather of the traced result
##            (depth and normal weights, wider for rougher surfaces) blended
##            into the frame by fresnel and smoothness. Where nothing was
##            traced or the ray missed, the engine's own reflection (probes,
##            screen space, sky) stays.
## PROBE      tests only: traces a list of rays, writes hit distance,
##            triangle and car for each, by hierarchy and by brute force.
## BENCH      the support check: a primary ray into the hierarchy stands in
##            for the depth buffer; where it lands on a smooth surface (a wet
##            road strip, the cars' paint) the same reflection and shadow rays
##            as the real pass follow.
##
## HW_RAY_QUERY: the place for a hardware path (GL_EXT_ray_query against a
## TLAS) is marked in trace_scene(); it is not built (see rt_support.gd).

const STACK_SIZE := 32

const COMMON := """
#define STACK_SIZE 32
#define BIG 1e30
#define FLAG_PAINT 1u
#define FLAG_SMOOTH 2u
#ifdef SHARED_STACK
shared uint s_stack[64 * STACK_SIZE];
#endif

layout(std430, set = 1, binding = 0) restrict readonly buffer Nodes { vec4 nodes[]; };
layout(std430, set = 1, binding = 1) restrict readonly buffer Tris { vec4 tris[]; };
layout(std430, set = 1, binding = 2) restrict readonly buffer Insts { vec4 insts[]; };

// Entry distance of a ray into a box, or BIG.
float box_t(vec3 o, vec3 invd, vec3 bmin, vec3 bmax, float tmax) {
	vec3 t0 = (bmin - o) * invd;
	vec3 t1 = (bmax - o) * invd;
	vec3 lo = min(t0, t1);
	vec3 hi = max(t0, t1);
	float a = max(max(lo.x, lo.y), max(lo.z, 0.0));
	float b = min(min(hi.x, hi.y), min(hi.z, tmax));
	return a <= b ? a : BIG;
}

bool tri_hit(vec3 o, vec3 d, uint i, float tmin, inout float t) {
	vec3 v0 = tris[i * 3u].xyz;
	vec3 e1 = tris[i * 3u + 1u].xyz;
	vec3 e2 = tris[i * 3u + 2u].xyz;
	vec3 pv = cross(d, e2);
	float det = dot(e1, pv);
	if (abs(det) < 1e-12) return false;
	float inv = 1.0 / det;
	vec3 tv = o - v0;
	float u = dot(tv, pv) * inv;
	if (u < 0.0 || u > 1.0) return false;
	vec3 qv = cross(tv, e1);
	float v = dot(d, qv) * inv;
	if (v < 0.0 || u + v > 1.0) return false;
	float tt = dot(e2, qv) * inv;
	if (tt > tmin && tt < t) { t = tt; return true; }
	return false;
}

// Walks one hierarchy from its root. Returns hit triangle + 1, or 0.
// Closest hit, or the first hit found when any_hit is true.
uint traverse(uint root, vec3 o, vec3 d, float tmin, bool any_hit, inout float t) {
	vec3 dd = vec3(abs(d.x) < 1e-12 ? 1e-12 : d.x, abs(d.y) < 1e-12 ? 1e-12 : d.y, abs(d.z) < 1e-12 ? 1e-12 : d.z);
	vec3 invd = 1.0 / dd;
#ifdef SHARED_STACK
	uint sbase = gl_LocalInvocationIndex * uint(STACK_SIZE);
#define STACK_AT(i) s_stack[sbase + uint(i)]
#else
	uint stack[STACK_SIZE];
#define STACK_AT(i) stack[i]
#endif
	int sp = 0;
	uint node = root;
	uint hit = 0u;
	for (int guard = 0; guard < 65536; guard++) {
		uint b = node * 4u;
		vec4 l0 = nodes[b];
		vec4 l1 = nodes[b + 1u];
		vec4 r0 = nodes[b + 2u];
		vec4 r1 = nodes[b + 3u];
		float tl = box_t(o, invd, l0.xyz, l1.xyz, t);
		float tr = box_t(o, invd, r0.xyz, r1.xyz, t);
		bool hl = tl < BIG && l1.w >= 0.0;
		bool hr = tr < BIG && r1.w >= 0.0;
		if (hl && l1.w > 0.0) {
			uint first = uint(l0.w);
			uint last = first + uint(l1.w);
			for (uint i = first; i < last; i++) {
				if (tri_hit(o, d, i, tmin, t)) {
					hit = i + 1u;
					if (any_hit) return hit;
				}
			}
			hl = false;
		}
		if (hr && r1.w > 0.0) {
			uint first = uint(r0.w);
			uint last = first + uint(r1.w);
			for (uint i = first; i < last; i++) {
				if (tri_hit(o, d, i, tmin, t)) {
					hit = i + 1u;
					if (any_hit) return hit;
				}
			}
			hr = false;
		}
		if (hl && hr) {
			bool left_first = tl <= tr;
			node = uint(left_first ? l0.w : r0.w);
			if (sp < STACK_SIZE) {
				STACK_AT(sp) = uint(left_first ? r0.w : l0.w);
				sp++;
			}
		} else if (hl) {
			node = uint(l0.w);
		} else if (hr) {
			node = uint(r0.w);
		} else {
			if (sp == 0) break;
			sp--;
			node = STACK_AT(sp);
		}
	}
	return hit;
}

// Cars: 5 vec4 each. rows 0..2: world to car space (xyz, translation in w);
// 3: world box min, root node in w; 4: world box max, paint colour in w.
struct Hit { float t; uint tri; int inst; };

Hit trace_scene(vec3 o, vec3 d, float tmax, bool any_hit, int inst_count, float static_tmin) {
	Hit h;
	h.t = tmax;
	h.inst = -1;
	h.tri = 0u;
#ifdef HW_RAY_QUERY
	// HARDWARE PATH (not built): rayQueryInitializeEXT against a TLAS holding
	// the track BLAS and one instance per car, then rayQueryProceedEXT; fill
	// h from the committed intersection. See rt_support.gd hardware_path().
#endif
	h.tri = traverse(0u, o, d, static_tmin, any_hit, h.t);
	if (any_hit && h.tri != 0u) return h;
	vec3 dd = vec3(abs(d.x) < 1e-12 ? 1e-12 : d.x, abs(d.y) < 1e-12 ? 1e-12 : d.y, abs(d.z) < 1e-12 ? 1e-12 : d.z);
	vec3 invd = 1.0 / dd;
	for (int k = 0; k < inst_count; k++) {
		uint b = uint(k) * 5u;
		vec4 bmin = insts[b + 3u];
		vec4 bmax = insts[b + 4u];
		if (box_t(o, invd, bmin.xyz, bmax.xyz, h.t) >= BIG) continue;
		vec4 r0 = insts[b];
		vec4 r1 = insts[b + 1u];
		vec4 r2 = insts[b + 2u];
		vec3 lo = vec3(dot(r0.xyz, o) + r0.w, dot(r1.xyz, o) + r1.w, dot(r2.xyz, o) + r2.w);
		vec3 ld = vec3(dot(r0.xyz, d), dot(r1.xyz, d), dot(r2.xyz, d));
		// a ray that starts on this car skips the car's own first 15 cm:
		// its simple traced shape sits a little off the drawn one
		bool inside = all(greaterThanEqual(o, bmin.xyz)) && all(lessThanEqual(o, bmax.xyz));
		float tt = h.t;
		uint hit = traverse(uint(bmin.w), lo, ld, inside ? 0.15 : 1e-3, any_hit, tt);
		if (hit != 0u) {
			h.t = tt;
			h.tri = hit;
			h.inst = k;
			if (any_hit) return h;
		}
	}
	return h;
}

vec3 unpack_colour(float f) {
	uint p = uint(f);
	vec3 c = vec3(float((p >> 16u) & 255u), float((p >> 8u) & 255u), float(p & 255u)) / 255.0;
	return c * c;
}

vec3 hit_normal(Hit h, vec3 d) {
	uint i = h.tri - 1u;
	vec3 n = cross(tris[i * 3u + 1u].xyz, tris[i * 3u + 2u].xyz);
	if (h.inst >= 0) {
		uint b = uint(h.inst) * 5u;
		n = insts[b].xyz * n.x + insts[b + 1u].xyz * n.y + insts[b + 2u].xyz * n.z;
	}
	n = normalize(n);
	return dot(n, d) > 0.0 ? -n : n;
}
"""

const PARAMS := """
layout(set = 0, binding = 0, std140) uniform Params {
	mat4 inv_proj;     // RD convention: (uv * 2 - 1, depth) to view space
	mat4 cam;          // view to world
	vec4 sun_dir;      // toward the sun; w: shadow rays on
	vec4 sun_col;      // linear, times energy; w: distance cap (m)
	vec4 ambient;      // linear; w: strength
	vec4 sizes;        // full w, h, traced w, h
	vec4 frame;        // jitter x, y, car count, scale (1 or 2)
	vec4 rough;        // smooth below x, none above y, temporal blend z, debug view w
} P;

vec3 view_pos(vec2 uv, float depth) {
	vec4 vp = P.inv_proj * vec4(uv * 2.0 - 1.0, depth, 1.0);
	return vp.xyz / vp.w;
}

// normal_roughness: normal in view space; w holds roughness, mirrored above
// 0.5 for objects that move (that bit is the engine's own encoding).
void read_nr(vec4 nr, out vec3 n_world, out float rough, out bool dynamic_obj) {
	rough = nr.w;
	dynamic_obj = rough > 0.5;
	if (dynamic_obj) rough = 1.0 - rough;
	rough /= (127.0 / 255.0);
	n_world = normalize(mat3(P.cam) * normalize(nr.xyz * 2.0 - 1.0));
}

vec2 oct_encode(vec3 n) {
	n /= (abs(n.x) + abs(n.y) + abs(n.z));
	vec2 e = n.z >= 0.0 ? n.xy : (1.0 - abs(n.yx)) * vec2(n.x >= 0.0 ? 1.0 : -1.0, n.y >= 0.0 ? 1.0 : -1.0);
	return e;
}

vec3 oct_decode(vec2 e) {
	vec3 n = vec3(e, 1.0 - abs(e.x) - abs(e.y));
	if (n.z < 0.0) n.xy = (1.0 - abs(n.yx)) * vec2(n.x >= 0.0 ? 1.0 : -1.0, n.y >= 0.0 ? 1.0 : -1.0);
	return normalize(n);
}
"""

const SHADE := """
// Simple shading of a hit: base colour lit by the sun (shadow ray if on) and
// the ambient, plus emission. Returns radiance; w: coverage (fades near the cap).
vec4 shade_ray(vec3 o, vec3 r, float tmax, int inst_count, out bool hit_car) {
	Hit h = trace_scene(o, r, tmax, false, inst_count, 1e-3);
	hit_car = h.inst >= 0;
	if (h.tri == 0u) return vec4(0.0);
	uint i = h.tri - 1u;
	vec3 hp = o + r * h.t;
	vec3 hn = hit_normal(h, r);
	vec4 v0 = tris[i * 3u];
	uint flags = uint(tris[i * 3u + 1u].w);
	float emit = tris[i * 3u + 2u].w;
	vec3 base = unpack_colour(v0.w);
	if ((flags & FLAG_PAINT) != 0u && h.inst >= 0) base = unpack_colour(insts[uint(h.inst) * 5u + 4u].w);
	vec3 L = normalize(P.sun_dir.xyz);
	float ndl = max(dot(hn, L), 0.0);
	float sh = 1.0;
	if (ndl > 0.0 && P.sun_dir.w > 0.5) {
		Hit s = trace_scene(hp + hn * 0.03, L, 600.0, true, inst_count, 1e-3);
		if (s.tri != 0u) sh = 0.0;
	}
	vec3 rad = base * (P.sun_col.rgb * ndl * sh + P.ambient.rgb) + base * emit;
	float cover = 1.0 - smoothstep(tmax * 0.8, tmax, h.t);
	return vec4(rad, cover);
}
"""

const TRACE := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
%s
%s
%s
layout(rgba16f, set = 0, binding = 1) uniform restrict writeonly image2D out_refl;
layout(rgba16f, set = 0, binding = 2) uniform restrict writeonly image2D out_guide;
layout(set = 0, binding = 3) uniform sampler2D depth_tex;
layout(set = 0, binding = 4) uniform sampler2D nr_tex;

void main() {
	ivec2 op = ivec2(gl_GlobalInvocationID.xy);
	ivec2 osize = ivec2(P.sizes.zw);
	if (op.x >= osize.x || op.y >= osize.y) return;
	ivec2 fsize = ivec2(P.sizes.xy);
	int scale = int(P.frame.w);
	ivec2 fp = min(op * scale + ivec2(P.frame.xy), fsize - 1);
	float depth = texelFetch(depth_tex, fp, 0).r;
	if (depth <= 0.0) {
		imageStore(out_refl, op, vec4(0.0));
		imageStore(out_guide, op, vec4(1e6, 0.0, 0.0, 2.0));
		return;
	}
	vec2 uv = (vec2(fp) + 0.5) / vec2(fsize);
	vec3 vp = view_pos(uv, depth);
	vec3 wp = (P.cam * vec4(vp, 1.0)).xyz;
	vec3 n;
	float rough;
	bool dyn;
	read_nr(texelFetch(nr_tex, fp, 0), n, rough, dyn);
	float dist = length(vp);
	if (rough >= P.rough.y) {
		imageStore(out_refl, op, vec4(0.0));
		imageStore(out_guide, op, vec4(dist, oct_encode(n), 2.0));
		return;
	}
	vec3 v = normalize(wp - P.cam[3].xyz);
	vec3 r = reflect(v, n);
	// rays that would go into the surface (normal maps, silhouettes) skim it
	if (dot(r, n) < 0.02) r = normalize(r + n * (0.02 - dot(r, n)));
	vec3 o = wp + n * (0.02 + dist * 0.0005);
	bool hit_car;
	vec4 res = shade_ray(o, r, P.sun_col.w, int(P.frame.z), hit_car);
	imageStore(out_refl, op, vec4(res.rgb * res.a, res.a));
	// distance is stored negative where the reflection shows a car (moves on its own)
	imageStore(out_guide, op, vec4(hit_car ? -dist : dist, oct_encode(n), rough));
}
"""

const TEMPORAL := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
%s
layout(set = 0, binding = 1) uniform sampler2D cur_refl;
layout(set = 0, binding = 2) uniform sampler2D cur_guide;
layout(set = 0, binding = 3) uniform sampler2D prev_refl;
layout(set = 0, binding = 4) uniform sampler2D prev_guide;
layout(set = 0, binding = 5) uniform sampler2D velocity_tex;
layout(rgba16f, set = 0, binding = 6) uniform restrict writeonly image2D out_refl;

void main() {
	ivec2 op = ivec2(gl_GlobalInvocationID.xy);
	ivec2 osize = ivec2(P.sizes.zw);
	if (op.x >= osize.x || op.y >= osize.y) return;
	vec4 g = texelFetch(cur_guide, op, 0);
	vec4 cur = texelFetch(cur_refl, op, 0);
	if (g.w > 1.5) {
		imageStore(out_refl, op, vec4(0.0));
		return;
	}
	vec4 mn = cur;
	vec4 mx = cur;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			ivec2 q = clamp(op + ivec2(x, y), ivec2(0), osize - 1);
			if (texelFetch(cur_guide, q, 0).w > 1.5) continue;
			vec4 s = texelFetch(cur_refl, q, 0);
			mn = min(mn, s);
			mx = max(mx, s);
		}
	}
	int scale = int(P.frame.w);
	ivec2 fsize = ivec2(P.sizes.xy);
	ivec2 fp = min(op * scale + ivec2(scale / 2), fsize - 1);
	vec2 vel = texelFetch(velocity_tex, fp, 0).xy;
	vec2 uv = (vec2(op) + 0.5) / vec2(osize);
	vec2 prev_uv = uv - vel;
	vec4 outv = cur;
	if (all(greaterThanEqual(prev_uv, vec2(0.0))) && all(lessThanEqual(prev_uv, vec2(1.0)))) {
		vec4 pg = textureLod(prev_guide, prev_uv, 0.0);
		float d = abs(g.x);
		bool same_surface = pg.w < 1.5 && abs(abs(pg.x) - d) < 0.3 * d + 0.3;
		if (same_surface) {
			// the motion vectors move the surface, not what it reflects: where a
			// car is reflected now or was a frame ago, history lags behind the
			// car, so it counts for little (no trail); elsewhere it smooths
			bool car_now = g.x < 0.0 || pg.x < 0.0;
			float a = car_now ? max(P.rough.z, 0.75) : P.rough.z;
			vec4 hist = clamp(textureLod(prev_refl, prev_uv, 0.0), mn, mx);
			outv = mix(hist, cur, a);
		}
	}
	imageStore(out_refl, op, outv);
}
"""

const COMPOSITE := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
%s
layout(rgba16f, set = 0, binding = 1) uniform image2D color_image;
layout(set = 0, binding = 2) uniform sampler2D depth_tex;
layout(set = 0, binding = 3) uniform sampler2D nr_tex;
layout(set = 0, binding = 4) uniform sampler2D refl_tex;
layout(set = 0, binding = 5) uniform sampler2D guide_tex;

void main() {
	ivec2 fp = ivec2(gl_GlobalInvocationID.xy);
	ivec2 fsize = ivec2(P.sizes.xy);
	if (fp.x >= fsize.x || fp.y >= fsize.y) return;
	float depth = texelFetch(depth_tex, fp, 0).r;
	if (depth <= 0.0) return;
	vec3 n;
	float rough;
	bool dyn;
	read_nr(texelFetch(nr_tex, fp, 0), n, rough, dyn);
	float smooth_w = 1.0 - smoothstep(P.rough.x, P.rough.y, rough);
	int debug = int(P.rough.w);
	if (debug == 3) { imageStore(color_image, fp, vec4(vec3(smooth_w), 1.0)); return; }
	if (smooth_w <= 0.0) { if (debug > 0) imageStore(color_image, fp, vec4(0.0, 0.0, 0.0, 1.0)); return; }
	vec2 uv = (vec2(fp) + 0.5) / vec2(fsize);
	vec3 vp = view_pos(uv, depth);
	float dist = length(vp);
	vec3 wp = (P.cam * vec4(vp, 1.0)).xyz;
	vec3 v = normalize(wp - P.cam[3].xyz);
	ivec2 osize = ivec2(P.sizes.zw);
	float scale = P.frame.w;
	vec4 R = vec4(0.0);
	if (scale < 1.5) {
		R = texelFetch(refl_tex, fp, 0);
	} else {
		// edge aware gather: a small gaussian over the traced grid, wider on
		// rougher surfaces, each tap weighted by matching distance and normal
		vec2 c = (vec2(fp) + 0.5) / scale - 0.5;
		ivec2 base = ivec2(floor(c));
		float sigma = mix(0.7, 1.6, clamp(rough / max(P.rough.y, 1e-3), 0.0, 1.0));
		float wsum = 0.0;
		for (int y = -1; y <= 2; y++) {
			for (int x = -1; x <= 2; x++) {
				ivec2 q = clamp(base + ivec2(x, y), ivec2(0), osize - 1);
				vec4 g = texelFetch(guide_tex, q, 0);
				if (g.w > 1.5) continue;
				vec2 dlt = vec2(q) - c;
				float w = exp(-dot(dlt, dlt) / (2.0 * sigma * sigma));
				w *= exp(-abs(abs(g.x) - dist) / (0.02 * dist + 0.05));
				w *= pow(max(dot(n, oct_decode(g.yz)), 0.0), 16.0);
				R += texelFetch(refl_tex, q, 0) * w;
				wsum += w;
			}
		}
		R = wsum > 1e-4 ? R / wsum : vec4(0.0);
	}
	float cosv = clamp(dot(-v, n), 0.0, 1.0);
	float F = 0.04 + 0.96 * pow(1.0 - cosv, 5.0);
	float k = clamp(F * smooth_w * P.ambient.w, 0.0, 1.0);
	vec4 col = imageLoad(color_image, fp);
	if (debug == 1) { imageStore(color_image, fp, vec4(vec3(k * R.a), 1.0)); return; }
	if (debug == 2) { imageStore(color_image, fp, vec4(R.a > 0.01 ? R.rgb / R.a : vec3(0.2, 0.0, 0.2), 1.0)); return; }
	col.rgb = col.rgb * (1.0 - k * R.a) + k * R.rgb;
	imageStore(color_image, fp, col);
}
"""

## Tests: rays in, hits out. Each ray: 2 vec4 (origin, tmax) (direction, unused).
## Each result: vec4 (hierarchy t, hierarchy hit tri + 1, car, brute t) and
## vec4 (brute hit tri + 1, brute car, 0, 0). Brute force walks every triangle
## of the static range and every car's range (cars' ranges in insts row 4... w).
const PROBE := """
#version 450
layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;
%s
layout(std430, set = 0, binding = 0) restrict readonly buffer Rays { vec4 rays[]; };
layout(std430, set = 0, binding = 1) restrict writeonly buffer Results { vec4 results[]; };
layout(std430, set = 0, binding = 2) restrict readonly buffer Info { vec4 info[]; }; // x rays, y static tris, z cars; then per car: (first tri, count, 0, 0)

void main() {
	uint i = gl_GlobalInvocationID.x;
	if (i >= uint(info[0].x)) return;
	vec3 o = rays[i * 2u].xyz;
	float tmax = rays[i * 2u].w;
	vec3 d = rays[i * 2u + 1u].xyz;
	int cars = int(info[0].z);
	Hit h = trace_scene(o, d, tmax, false, cars, 1e-3);
	// brute force
	float bt = tmax;
	uint btri = 0u;
	int bcar = -1;
	uint sn = uint(info[0].y);
	for (uint k = 0u; k < sn; k++) {
		if (tri_hit(o, d, k, 1e-3, bt)) { btri = k + 1u; bcar = -1; }
	}
	for (int c = 0; c < cars; c++) {
		uint b = uint(c) * 5u;
		vec4 r0 = insts[b];
		vec4 r1 = insts[b + 1u];
		vec4 r2 = insts[b + 2u];
		vec3 lo = vec3(dot(r0.xyz, o) + r0.w, dot(r1.xyz, o) + r1.w, dot(r2.xyz, o) + r2.w);
		vec3 ld = vec3(dot(r0.xyz, d), dot(r1.xyz, d), dot(r2.xyz, d));
		vec4 rng = info[1 + c];
		bool inside = all(greaterThanEqual(o, insts[b + 3u].xyz)) && all(lessThanEqual(o, insts[b + 4u].xyz));
		for (uint k = uint(rng.x); k < uint(rng.x + rng.y); k++) {
			if (tri_hit(lo, ld, k, inside ? 0.15 : 1e-3, bt)) { btri = k + 1u; bcar = c; }
		}
	}
	results[i * 2u] = vec4(h.tri != 0u ? h.t : -1.0, float(h.tri), float(h.inst), btri != 0u ? bt : -1.0);
	results[i * 2u + 1u] = vec4(float(btri), float(bcar), 0.0, 0.0);
}
"""

const BENCH := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
%s
%s
%s
layout(r32f, set = 0, binding = 1) uniform restrict writeonly image2D out_img;

void main() {
	ivec2 op = ivec2(gl_GlobalInvocationID.xy);
	ivec2 osize = ivec2(P.sizes.zw);
	if (op.x >= osize.x || op.y >= osize.y) return;
	vec2 uv = (vec2(op) + 0.5) / vec2(osize);
	vec3 vp = view_pos(uv, 0.5);
	vec3 d = normalize(mat3(P.cam) * vp);
	vec3 o = P.cam[3].xyz;
	Hit h = trace_scene(o, d, 2000.0, false, int(P.frame.z), 1e-3);
	float res = 0.0;
	// only smooth surfaces (the wet road strip, the cars' paint) reflect, as in a race view
	if (h.tri != 0u && (uint(tris[(h.tri - 1u) * 3u + 1u].w) & (FLAG_PAINT | FLAG_SMOOTH)) != 0u) {
		vec3 n = hit_normal(h, d);
		vec3 wp = o + d * h.t;
		vec3 r = reflect(d, n);
		bool hit_car;
		vec4 s = shade_ray(wp + n * 0.02, r, P.sun_col.w, int(P.frame.z), hit_car);
		res = dot(s.rgb, vec3(0.3)) + s.a;
	}
	imageStore(out_img, op, vec4(res));
}
"""


## Experiments only: extra lines put before the shared code.
static var defines := ""


static func trace_source() -> String:
	return TRACE % [PARAMS, defines + "#define SHARED_STACK\n" + COMMON, SHADE]


static func temporal_source() -> String:
	return TEMPORAL % [PARAMS]


static func composite_source() -> String:
	return COMPOSITE % [PARAMS]


static func probe_source() -> String:
	return PROBE % [COMMON]


static func bench_source() -> String:
	return BENCH % [PARAMS, "#define SHARED_STACK\n" + COMMON, SHADE]


## Compiles one compute shader on a device. Returns [shader RID, error text].
static func compile(rd: RenderingDevice, source: String, label: String) -> Array:
	var src := RDShaderSource.new()
	src.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	src.source_compute = source
	var spirv := rd.shader_compile_spirv_from_source(src)
	if not spirv.compile_error_compute.is_empty():
		return [RID(), spirv.compile_error_compute]
	var sh := rd.shader_create_from_spirv(spirv, label)
	if not sh.is_valid():
		return [RID(), "the device refused the compiled shader"]
	return [sh, ""]
