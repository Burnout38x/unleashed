extends SceneTree
## Ray tracing capability probe. Run:
## Godot --path <project> --script res://games/unleashed/spikes/raytrace/rt_probe.gd
## Prints the driver, the device and every RenderingDevice feature flag, then makes the
## smallest ray tracing calls (BLAS, TLAS, ray tracing pipeline, ray query compute shader)
## on both the main device and a local device, and prints what each returns.
## On Metal, shader creation with ray tracing types crashes the engine; add
## "-- skip_rt_shader skip_rq_shader" to step past those two calls.

const RAYGEN := """
#version 460
#extension GL_EXT_ray_tracing : require
layout(set = 0, binding = 0) uniform accelerationStructureEXT tlas;
layout(set = 0, binding = 1, rgba8) uniform writeonly image2D out_img;
layout(location = 0) rayPayloadEXT vec3 payload;
void main() {
	vec2 uv = (vec2(gl_LaunchIDEXT.xy) + 0.5) / vec2(gl_LaunchSizeEXT.xy);
	traceRayEXT(tlas, gl_RayFlagsOpaqueEXT, 0xFF, 0, 0, 0, vec3(uv * 2.0 - 1.0, -2.0), 0.001, vec3(0, 0, 1), 100.0, 0);
	imageStore(out_img, ivec2(gl_LaunchIDEXT.xy), vec4(payload, 1.0));
}
"""
const MISS := """
#version 460
#extension GL_EXT_ray_tracing : require
layout(location = 0) rayPayloadInEXT vec3 payload;
void main() { payload = vec3(0.0); }
"""
const CHIT := """
#version 460
#extension GL_EXT_ray_tracing : require
layout(location = 0) rayPayloadInEXT vec3 payload;
void main() { payload = vec3(1.0, 0.0, 0.0); }
"""
const RAY_QUERY_COMPUTE := """
#version 460
#extension GL_EXT_ray_query : require
layout(local_size_x = 8, local_size_y = 8) in;
layout(set = 0, binding = 0) uniform accelerationStructureEXT tlas;
layout(set = 0, binding = 1, rgba8) uniform writeonly image2D out_img;
void main() {
	vec2 uv = (vec2(gl_GlobalInvocationID.xy) + 0.5) / 64.0;
	rayQueryEXT q;
	rayQueryInitializeEXT(q, tlas, gl_RayFlagsOpaqueEXT, 0xFF, vec3(uv * 2.0 - 1.0, -2.0), 0.001, vec3(0, 0, 1), 100.0);
	while (rayQueryProceedEXT(q)) {}
	bool hit = rayQueryGetIntersectionTypeEXT(q, true) != gl_RayQueryCommittedIntersectionNoneEXT;
	imageStore(out_img, ivec2(gl_GlobalInvocationID.xy), hit ? vec4(1, 0, 0, 1) : vec4(0, 0, 0, 1));
}
"""

func _initialize() -> void:
	print("PROBE engine=", Engine.get_version_info().string)
	print("PROBE driver=", ProjectSettings.get_setting("rendering/rendering_device/driver"), " os=", OS.get_name(), " ", OS.get_version())
	print("PROBE video_adapter=", RenderingServer.get_video_adapter_name(), " | ", RenderingServer.get_video_adapter_vendor(), " | api ", RenderingServer.get_video_adapter_api_version())
	var main_rd := RenderingServer.get_rendering_device()
	print("PROBE main_rd=", main_rd)
	if main_rd:
		_probe(main_rd, "main")
	var local_rd := RenderingServer.create_local_rendering_device()
	print("PROBE local_rd=", local_rd)
	if local_rd:
		_probe(local_rd, "local")
		local_rd.free()
	quit()

func _probe(rd: RenderingDevice, tag: String) -> void:
	print("PROBE[%s] device=%s vendor=%s" % [tag, rd.get_device_name(), rd.get_device_vendor_name()])
	for f in ["SUPPORTS_METALFX_SPATIAL", "SUPPORTS_METALFX_TEMPORAL", "SUPPORTS_BUFFER_DEVICE_ADDRESS",
			"SUPPORTS_IMAGE_ATOMIC_32_BIT", "SUPPORTS_RAY_QUERY", "SUPPORTS_RAYTRACING_PIPELINE",
			"SUPPORTS_HDR_OUTPUT", "SUPPORTS_RASTERIZATION_RATE_MAP"]:
		var v: int = ClassDB.class_get_integer_constant("RenderingDevice", f)
		print("PROBE[%s] has_feature(%s=%d) = %s" % [tag, f, v, rd.has_feature(v)])

	# Geometry: one triangle, as acceleration structure build input.
	var verts := PackedVector3Array([Vector3(-1, -1, 0), Vector3(1, -1, 0), Vector3(0, 1, 0)])
	var idx := PackedInt32Array([0, 1, 2])
	var as_bits := RenderingDevice.BUFFER_CREATION_DEVICE_ADDRESS_BIT | RenderingDevice.BUFFER_CREATION_ACCELERATION_STRUCTURE_BUILD_INPUT_READ_ONLY_BIT
	var vb := rd.vertex_buffer_create(verts.to_byte_array().size(), verts.to_byte_array(), as_bits)
	var ib := rd.index_buffer_create(3, RenderingDevice.INDEX_BUFFER_FORMAT_UINT32, idx.to_byte_array(), false, as_bits)
	print("PROBE[%s] vertex_buffer valid=%s index_buffer valid=%s" % [tag, vb.is_valid(), ib.is_valid()])

	var geo := RDAccelerationStructureGeometry.new()
	geo.vertex_buffer = vb
	geo.vertex_format = RenderingDevice.DATA_FORMAT_R32G32B32_SFLOAT
	geo.vertex_stride = 12
	geo.vertex_count = 3
	geo.index_buffer = ib
	geo.index_count = 3
	geo.flags = RenderingDevice.ACCELERATION_STRUCTURE_GEOMETRY_OPAQUE_BIT
	var blas := rd.blas_create([geo], RenderingDevice.ACCELERATION_STRUCTURE_PREFER_FAST_TRACE_BIT)
	print("PROBE[%s] blas_create -> valid=%s" % [tag, blas.is_valid()])
	if blas.is_valid():
		print("PROBE[%s] blas_build -> %s" % [tag, error_string(rd.blas_build(blas))])
	var tlas := rd.tlas_create(1, RenderingDevice.ACCELERATION_STRUCTURE_PREFER_FAST_TRACE_BIT)
	print("PROBE[%s] tlas_create -> valid=%s" % [tag, tlas.is_valid()])
	if tlas.is_valid() and blas.is_valid():
		var inst := RDAccelerationStructureInstance.new()
		inst.blas = blas
		print("PROBE[%s] tlas_build -> %s" % [tag, error_string(rd.tlas_build(tlas, [inst]))])

	# Ray tracing pipeline.
	var src := RDShaderSource.new()
	src.source_raygen = RAYGEN
	src.source_miss = MISS
	src.source_closest_hit = CHIT
	var spirv := rd.shader_compile_spirv_from_source(src)
	for st in ["raygen", "miss", "closest_hit"]:
		var err: String = spirv.get("compile_error_" + st)
		print("PROBE[%s] compile %s: bytes=%d err=%s" % [tag, st, (spirv.get("bytecode_" + st) as PackedByteArray).size(), err.strip_edges().left(300)])
	if "skip_rt_shader" in OS.get_cmdline_user_args():
		print("PROBE[%s] skipping shader_create_from_spirv(raygen+miss+chit) (crashes on Metal, see first run)" % tag)
		_probe_ray_query(rd, tag)
		return
	var shader := rd.shader_create_from_spirv(spirv, "rt_probe")
	print("PROBE[%s] shader_create_from_spirv(raygen+miss+chit) -> valid=%s" % [tag, shader.is_valid()])
	if shader.is_valid():
		var rg := RDPipelineShader.new(); rg.shader = shader
		var ms := RDPipelineShader.new(); ms.shader = shader
		var hg := RDHitGroup.new(); var ch := RDPipelineShader.new(); ch.shader = shader; hg.closest_hit_shader = ch
		var pipe := rd.raytracing_pipeline_create([rg], [ms], [hg], 1)
		print("PROBE[%s] raytracing_pipeline_create -> valid=%s" % [tag, pipe.is_valid()])

	_probe_ray_query(rd, tag)

func _probe_ray_query(rd: RenderingDevice, tag: String) -> void:
	# Ray query from a compute shader.
	var csrc := RDShaderSource.new()
	csrc.source_compute = RAY_QUERY_COMPUTE
	var cspirv := rd.shader_compile_spirv_from_source(csrc)
	print("PROBE[%s] compile ray_query compute: bytes=%d err=%s" % [tag, cspirv.bytecode_compute.size(), cspirv.compile_error_compute.strip_edges().left(300)])
	if "skip_rq_shader" in OS.get_cmdline_user_args():
		print("PROBE[%s] skipping shader_create_from_spirv(ray query compute)" % tag)
		return
	var cshader := rd.shader_create_from_spirv(cspirv, "rq_probe")
	print("PROBE[%s] shader_create_from_spirv(ray query compute) -> valid=%s" % [tag, cshader.is_valid()])
	if cshader.is_valid():
		var cp := rd.compute_pipeline_create(cshader)
		print("PROBE[%s] compute_pipeline_create(ray query) -> valid=%s" % [tag, cp.is_valid()])
