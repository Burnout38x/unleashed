extends CompositorEffect
## Ray traced reflections pass (spike). Hooks into the frame as a CompositorEffect at
## POST_TRANSPARENT, reads the engine's depth and normal/roughness buffers, traces one
## reflection ray per glossy pixel against the scene's triangles plus one shadow ray from
## the hit point toward the sun, shades the hit with the hit object's material constants,
## and blends the result into the colour buffer.
##
## Two backends share one compute shader:
##  "hw": hardware ray query (GL_EXT_ray_query) against a TLAS of per-mesh BLASes built
##        with RenderingDevice.blas_create/tlas_create. Only created when
##        has_feature(SUPPORTS_RAY_QUERY) is true. UNTESTED: no such device was available
##        (Metal and MoltenVK report false; creating the shader on Metal crashes the engine).
##  "sw": software tracing in the same compute shader: per-instance AABB test, then
##        brute force Moller-Trumbore over that instance's world space triangles.
##        Runs on any device (verified on Apple M4 Pro, Metal).

var backend := "sw"
var strength := 1.0
var repeat := 1 # benchmark only: dispatch the trace this many times per frame to time it at full GPU clock
var debug_view := 0 # 0 normal, 1 world position, 2 world normal, 3 traced weight only
var status := "not started"

var _rd: RenderingDevice
var _shader: RID
var _pipeline: RID
var _sampler: RID
var _tri_buf: RID
var _tri_buf_size := 0
var _inst_buf: RID
var _inst_buf_size := 0
var _param_buf: RID

var _mutex := Mutex.new()
var _tris := PackedByteArray()
var _insts := PackedByteArray()
var _tri_count := 0
var _inst_count := 0
var _sun_dir := Vector3(0, 1, 0) # direction toward the sun
var _sun_col := Color(1, 1, 1)
var _ambient := Color(0.2, 0.2, 0.25)

# Hardware path state (untested).
var _hw_meshes: Array = [] # [{vertices: PackedVector3Array, indices: PackedInt32Array}]
var _hw_mesh_of_instance := PackedInt32Array()
var _hw_transforms: Array[Transform3D] = []
var _hw_blas: Array[RID] = []
var _hw_buffers: Array[RID] = []
var _tlas: RID

const SHADER_TEMPLATE := """
#version 450
%s
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(rgba16f, set = 0, binding = 0) uniform image2D color_image;
layout(set = 0, binding = 1) uniform sampler2D depth_tex;
layout(set = 0, binding = 2) uniform sampler2D nr_tex;
layout(std430, set = 0, binding = 3) readonly buffer Tris { vec4 tri[]; };   // 3 vec4 per triangle: v0, e1, e2 (world space)
layout(std430, set = 0, binding = 4) readonly buffer Insts { vec4 inst[]; }; // 4 vec4 per instance: aabb_min+tri_start, aabb_max+tri_count, albedo+metallic, emission+roughness
layout(std430, set = 0, binding = 5) readonly buffer Params {
	mat4 inv_proj;
	mat4 cam;
	vec4 sun_dir;
	vec4 sun_col;
	vec4 ambient;
	vec4 counts; // tri_count, inst_count, strength, debug
} P;
#ifdef HW_RAY_QUERY
layout(set = 0, binding = 6) uniform accelerationStructureEXT tlas;
#endif

bool hit_tri(vec3 o, vec3 d, uint i, inout float t) {
	vec3 v0 = tri[i * 3u].xyz;
	vec3 e1 = tri[i * 3u + 1u].xyz;
	vec3 e2 = tri[i * 3u + 2u].xyz;
	vec3 pv = cross(d, e2);
	float det = dot(e1, pv);
	if (abs(det) < 1e-9) return false;
	float inv = 1.0 / det;
	vec3 tv = o - v0;
	float u = dot(tv, pv) * inv;
	if (u < 0.0 || u > 1.0) return false;
	vec3 qv = cross(tv, e1);
	float v = dot(d, qv) * inv;
	if (v < 0.0 || u + v > 1.0) return false;
	float tt = dot(e2, qv) * inv;
	if (tt > 1e-4 && tt < t) { t = tt; return true; }
	return false;
}

bool hit_aabb(vec3 o, vec3 invd, vec3 bmin, vec3 bmax, float tmax) {
	vec3 t0 = (bmin - o) * invd;
	vec3 t1 = (bmax - o) * invd;
	vec3 lo = min(t0, t1);
	vec3 hi = max(t0, t1);
	float a = max(max(lo.x, lo.y), lo.z);
	float b = min(min(hi.x, hi.y), hi.z);
	return b >= max(a, 0.0) && a < tmax;
}

// Returns the hit instance index or -1. t: hit distance, tri_i: global triangle index.
int trace(vec3 o, vec3 d, float tmax, bool any_hit, out float t, out uint tri_i) {
	t = tmax;
	tri_i = 0u;
	int hit = -1;
#ifdef HW_RAY_QUERY
	rayQueryEXT q;
	uint flags = gl_RayFlagsOpaqueEXT | (any_hit ? gl_RayFlagsTerminateOnFirstHitEXT : 0u);
	rayQueryInitializeEXT(q, tlas, flags, 0xFF, o, 1e-3, d, tmax);
	while (rayQueryProceedEXT(q)) {}
	if (rayQueryGetIntersectionTypeEXT(q, true) == gl_RayQueryCommittedIntersectionTriangleEXT) {
		t = rayQueryGetIntersectionTEXT(q, true);
		hit = rayQueryGetIntersectionInstanceCustomIndexEXT(q, true);
		tri_i = uint(inst[hit * 4].w) + uint(rayQueryGetIntersectionPrimitiveIndexEXT(q, true));
	}
#else
	vec3 dd = mix(d, vec3(1e-8), lessThan(abs(d), vec3(1e-8)));
	vec3 invd = 1.0 / dd;
	int n = int(P.counts.y);
	for (int k = 0; k < n; k++) {
		vec4 a = inst[k * 4];
		vec4 b = inst[k * 4 + 1];
		if (!hit_aabb(o, invd, a.xyz, b.xyz, t)) continue;
		uint s = uint(a.w);
		uint c = uint(b.w);
		for (uint i = s; i < s + c; i++) {
			if (hit_tri(o, d, i, t)) {
				hit = k;
				tri_i = i;
				if (any_hit) return hit;
			}
		}
	}
#endif
	return hit;
}

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(color_image);
	if (px.x >= size.x || px.y >= size.y) return;
	int debug = int(P.counts.w);
	vec2 uv = (vec2(px) + 0.5) / vec2(size);
	float depth = texelFetch(depth_tex, px, 0).r;
	if (depth <= 0.0) return; // sky (reverse Z)
	// get_cam_projection() is already in RD convention (Y flipped, reverse Z, 0..1 depth).
	vec4 vp = P.inv_proj * vec4(uv * 2.0 - 1.0, depth, 1.0);
	vp /= vp.w;
	vec3 wp = (P.cam * vec4(vp.xyz, 1.0)).xyz;
	vec4 nr = texelFetch(nr_tex, px, 0);
	float rough = nr.w;
	if (rough > 0.5) rough = 1.0 - rough;
	rough /= (127.0 / 255.0);
	vec3 n = normalize(mat3(P.cam) * normalize(nr.xyz * 2.0 - 1.0));
	vec3 cam_pos = P.cam[3].xyz;
	vec3 v = normalize(wp - cam_pos);
	if (debug == 1) { float chk = mod(floor(wp.x) + floor(wp.z), 2.0); imageStore(color_image, px, abs(wp.y) < 0.03 ? vec4(0.0, 4.0 * chk, 0.0, 1.0) : vec4(4.0 * fract(wp.y), 0.0, 4.0 * chk, 1.0)); return; }
	if (debug == 4) { imageStore(color_image, px, vec4(depth * 20.0, clamp(-vp.z / 20.0, 0.0, 4.0), clamp(vp.z, 0.0, 4.0), 1.0)); return; }
	if (debug == 2) { imageStore(color_image, px, vec4(n * 0.5 + 0.5, 1.0)); return; }
	if (rough > 0.6) return;
	vec3 r = reflect(v, n);
	vec3 o = wp + n * 0.02;
	float t;
	uint ti;
	int h = trace(o, r, 300.0, false, t, ti);
	if (h < 0) return; // miss: keep the engine's sky reflection
	vec3 hp = o + r * t;
	vec3 hn = normalize(cross(tri[ti * 3u + 1u].xyz, tri[ti * 3u + 2u].xyz));
	if (dot(hn, r) > 0.0) hn = -hn;
	vec4 alb = inst[h * 4 + 2];
	vec4 emi = inst[h * 4 + 3];
	vec3 L = normalize(P.sun_dir.xyz);
	float ndl = max(dot(hn, L), 0.0);
	float sh = 1.0;
	if (ndl > 0.0) {
		float t2;
		uint t2i;
		if (trace(hp + hn * 0.02, L, 500.0, true, t2, t2i) >= 0) sh = 0.0;
	}
	vec3 rad = alb.rgb * (1.0 - alb.a * 0.5) * (P.sun_col.rgb * ndl * sh + P.ambient.rgb) + emi.rgb;
	float cosv = clamp(dot(-v, n), 0.0, 1.0);
	float F = 0.04 + 0.96 * pow(1.0 - cosv, 5.0);
	float fade = pow(1.0 - rough / 0.6, 2.0);
	float w = clamp(F * fade * P.counts.z, 0.0, 1.0);
	if (debug == 3) { imageStore(color_image, px, vec4(vec3(w), 1.0)); return; }
	vec4 c = imageLoad(color_image, px);
	c.rgb = c.rgb * (1.0 - w) + rad * w;
	imageStore(color_image, px, c);
}
"""

func _init(p_backend := "sw") -> void:
	backend = p_backend
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	needs_normal_roughness = true
	_rd = RenderingServer.get_rendering_device()
	RenderingServer.call_on_render_thread(_create_pipeline)

func _create_pipeline() -> void:
	if backend == "hw":
		# Guard: on Metal, creating any shader that uses ray tracing types crashes the
		# engine (drivers/metal/rendering_shader_container_metal.cpp:568 "Unreachable").
		if not _rd.has_feature(RenderingDevice.SUPPORTS_RAY_QUERY):
			status = "hw: has_feature(SUPPORTS_RAY_QUERY) is false on '%s'; pass disabled" % _rd.get_device_name()
			enabled = false
			return
	var src := RDShaderSource.new()
	var header := "#extension GL_EXT_ray_query : require\n#define HW_RAY_QUERY\n" if backend == "hw" else ""
	src.source_compute = SHADER_TEMPLATE % header
	var spirv := _rd.shader_compile_spirv_from_source(src)
	if spirv.compile_error_compute != "":
		status = "compile error: " + spirv.compile_error_compute
		enabled = false
		return
	_shader = _rd.shader_create_from_spirv(spirv, "rt_reflections_" + backend)
	if not _shader.is_valid():
		status = "shader_create_from_spirv failed"
		enabled = false
		return
	_pipeline = _rd.compute_pipeline_create(_shader)
	var ss := RDSamplerState.new()
	ss.min_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	ss.mag_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	_sampler = _rd.sampler_create(ss)
	_param_buf = _rd.storage_buffer_create(16 * 4 * 2 + 16 * 4)
	status = "%s: pipeline ready on '%s'" % [backend, _rd.get_device_name()]

## Called from the main thread every frame with world space triangles and per-instance data.
func set_scene(tris: PackedByteArray, tri_count: int, insts: PackedByteArray, inst_count: int,
		sun_dir: Vector3, sun_col: Color, ambient: Color, transforms: Array[Transform3D]) -> void:
	_mutex.lock()
	_tris = tris
	_tri_count = tri_count
	_insts = insts
	_inst_count = inst_count
	_sun_dir = sun_dir
	_sun_col = sun_col
	_ambient = ambient
	_hw_transforms = transforms
	_mutex.unlock()

## Hardware path only: object space meshes, uploaded once, one BLAS each.
func set_hw_meshes(meshes: Array, mesh_of_instance: PackedInt32Array) -> void:
	_mutex.lock()
	_hw_meshes = meshes
	_hw_mesh_of_instance = mesh_of_instance
	_mutex.unlock()

func _ensure_buffer(buf: RID, cur_size: int, data: PackedByteArray) -> Array:
	var need := maxi(data.size(), 16)
	if not buf.is_valid() or need > cur_size:
		if buf.is_valid():
			_rd.free_rid(buf)
		buf = _rd.storage_buffer_create(need * 2)
		cur_size = need * 2
	if data.size() > 0:
		_rd.buffer_update(buf, 0, data.size(), data)
	return [buf, cur_size]

func _hw_build() -> void:
	# UNTESTED. Builds one BLAS per mesh once, then rebuilds the TLAS every frame so
	# moving rigid objects (car body, wheels) follow their transforms.
	if _hw_blas.is_empty():
		var bits := RenderingDevice.BUFFER_CREATION_DEVICE_ADDRESS_BIT | RenderingDevice.BUFFER_CREATION_ACCELERATION_STRUCTURE_BUILD_INPUT_READ_ONLY_BIT
		for m in _hw_meshes:
			var vb_data: PackedByteArray = (m.vertices as PackedVector3Array).to_byte_array()
			var ib_data: PackedByteArray = (m.indices as PackedInt32Array).to_byte_array()
			var vb := _rd.vertex_buffer_create(vb_data.size(), vb_data, bits)
			var ib := _rd.index_buffer_create((m.indices as PackedInt32Array).size(), RenderingDevice.INDEX_BUFFER_FORMAT_UINT32, ib_data, false, bits)
			_hw_buffers.append(vb)
			_hw_buffers.append(ib)
			var g := RDAccelerationStructureGeometry.new()
			g.vertex_buffer = vb
			g.vertex_format = RenderingDevice.DATA_FORMAT_R32G32B32_SFLOAT
			g.vertex_stride = 12
			g.vertex_count = (m.vertices as PackedVector3Array).size()
			g.index_buffer = ib
			g.index_count = (m.indices as PackedInt32Array).size()
			g.flags = RenderingDevice.ACCELERATION_STRUCTURE_GEOMETRY_OPAQUE_BIT
			var blas := _rd.blas_create([g], RenderingDevice.ACCELERATION_STRUCTURE_PREFER_FAST_TRACE_BIT)
			_rd.blas_build(blas)
			_hw_blas.append(blas)
		_tlas = _rd.tlas_create(maxi(_hw_mesh_of_instance.size(), 1), RenderingDevice.ACCELERATION_STRUCTURE_PREFER_FAST_TRACE_BIT | RenderingDevice.ACCELERATION_STRUCTURE_ALLOW_UPDATE_BIT)
	var instances: Array[RDAccelerationStructureInstance] = []
	for i in _hw_mesh_of_instance.size():
		var inst := RDAccelerationStructureInstance.new()
		inst.blas = _hw_blas[_hw_mesh_of_instance[i]]
		inst.transform = _hw_transforms[i] if i < _hw_transforms.size() else Transform3D()
		inst.id = i # gl_InstanceCustomIndexEXT -> index into the instance/material buffer
		inst.mask = 0xFF
		instances.append(inst)
	_rd.tlas_build(_tlas, instances)

func _render_callback(_type: int, render_data: RenderData) -> void:
	if not _pipeline.is_valid():
		return
	var rsb := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	var scene_data := render_data.get_render_scene_data() as RenderSceneDataRD
	if rsb == null or scene_data == null:
		return
	var size := rsb.get_internal_size()
	if size.x == 0 or size.y == 0:
		return

	_mutex.lock()
	var r := _ensure_buffer(_tri_buf, _tri_buf_size, _tris)
	_tri_buf = r[0]; _tri_buf_size = r[1]
	r = _ensure_buffer(_inst_buf, _inst_buf_size, _insts)
	_inst_buf = r[0]; _inst_buf_size = r[1]
	var counts := Vector4(_tri_count, _inst_count, strength, debug_view)
	var sun_dir := _sun_dir
	var sun_col := _sun_col
	var ambient := _ambient
	if backend == "hw":
		_hw_build()
	_mutex.unlock()

	var proj: Projection = scene_data.get_cam_projection()
	var inv := proj.inverse()
	var cam: Transform3D = scene_data.get_cam_transform()
	var p := PackedFloat32Array()
	for c in [inv.x, inv.y, inv.z, inv.w]:
		p.append_array([c.x, c.y, c.z, c.w])
	p.append_array([cam.basis.x.x, cam.basis.x.y, cam.basis.x.z, 0.0,
		cam.basis.y.x, cam.basis.y.y, cam.basis.y.z, 0.0,
		cam.basis.z.x, cam.basis.z.y, cam.basis.z.z, 0.0,
		cam.origin.x, cam.origin.y, cam.origin.z, 1.0])
	p.append_array([sun_dir.x, sun_dir.y, sun_dir.z, 0.0])
	p.append_array([sun_col.r, sun_col.g, sun_col.b, 0.0])
	p.append_array([ambient.r, ambient.g, ambient.b, 0.0])
	p.append_array([counts.x, counts.y, counts.z, counts.w])
	var pb := p.to_byte_array()
	_rd.buffer_update(_param_buf, 0, pb.size(), pb)

	var gx := ceili(size.x / 8.0)
	var gy := ceili(size.y / 8.0)
	for view in rsb.get_view_count():
		var color := rsb.get_color_layer(view)
		var depth := rsb.get_depth_layer(view)
		var nr := rsb.get_texture_slice("forward_clustered", "normal_roughness", view, 0, 1, 1)
		var uniforms: Array[RDUniform] = []
		uniforms.append(_u(RenderingDevice.UNIFORM_TYPE_IMAGE, 0, [color]))
		uniforms.append(_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 1, [_sampler, depth]))
		uniforms.append(_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 2, [_sampler, nr]))
		uniforms.append(_u(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 3, [_tri_buf]))
		uniforms.append(_u(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 4, [_inst_buf]))
		uniforms.append(_u(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 5, [_param_buf]))
		if backend == "hw":
			uniforms.append(_u(RenderingDevice.UNIFORM_TYPE_ACCELERATION_STRUCTURE, 6, [_tlas]))
		var set_rid := UniformSetCacheRD.get_cache(_shader, 0, uniforms)
		var cl := _rd.compute_list_begin()
		_rd.compute_list_bind_compute_pipeline(cl, _pipeline)
		_rd.compute_list_bind_uniform_set(cl, set_rid, 0)
		for _i in repeat:
			_rd.compute_list_dispatch(cl, gx, gy, 1)
			_rd.compute_list_add_barrier(cl)
		_rd.compute_list_end()

func _u(type: int, binding: int, ids: Array) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = type
	u.binding = binding
	for id in ids:
		u.add_id(id)
	return u

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd:
		for rid in [_pipeline, _shader, _sampler, _tri_buf, _inst_buf, _param_buf, _tlas]:
			if rid.is_valid():
				_rd.free_rid(rid)
		for rid in _hw_blas + _hw_buffers:
			if rid.is_valid():
				_rd.free_rid(rid)
