extends CompositorEffect
## "Light" motion blur (DESIGN.md section 7): blurs the world along each
## pixel's motion, never the cars. Cars are kept sharp twice over: the chase
## camera moves with the player's car, so its motion is near zero, and every
## pixel (and every sample) closer than near_gate metres is left out of the blur.
## Runs on Forward+ and Mobile (it needs the rendering device); the menu hides
## the row on Compatibility.

const SHADER := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(rgba16f, set = 0, binding = 0) uniform restrict readonly image2D src_image;
layout(rgba16f, set = 0, binding = 1) uniform restrict writeonly image2D dst_image;
layout(set = 0, binding = 2) uniform sampler2D velocity_tex;
layout(set = 0, binding = 3) uniform sampler2D depth_tex;
layout(push_constant, std430) uniform Params {
	mat4 inv_projection;
	vec2 size;
	float strength;
	float gate;
	float mode;
	float max_pixels;
	float pad0;
	float pad1;
} p;

float distance_at(ivec2 px) {
	float depth = texelFetch(depth_tex, px, 0).r;
	vec2 uv = (vec2(px) + 0.5) / p.size;
	// Reverse Z (1 near, 0 far) back to the -1..1 range the projection uses.
	vec4 view = p.inv_projection * vec4(uv * 2.0 - 1.0, 1.0 - 2.0 * depth, 1.0);
	return abs(view.z / view.w);
}

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	ivec2 sz = ivec2(p.size);
	if (px.x >= sz.x || px.y >= sz.y) {
		return;
	}
	vec4 base = imageLoad(src_image, px);
	if (p.mode < 0.5) {
		imageStore(dst_image, px, base);
		return;
	}
	float weight = smoothstep(p.gate, p.gate * 2.0, distance_at(px));
	vec2 motion = texelFetch(velocity_tex, px, 0).xy * p.size * p.strength * weight;
	float len = length(motion);
	if (len < 0.75) {
		imageStore(dst_image, px, base);
		return;
	}
	motion *= min(1.0, p.max_pixels / len);
	vec2 step_px = motion / 8.0;
	vec4 sum = base;
	float total = 1.0;
	for (int i = 1; i <= 4; i++) {
		for (int s = -1; s <= 1; s += 2) {
			ivec2 q = clamp(ivec2(vec2(px) + step_px * float(i * s)), ivec2(0), sz - 1);
			float w = smoothstep(p.gate, p.gate * 2.0, distance_at(q));
			sum += imageLoad(src_image, q) * w;
			total += w;
		}
	}
	imageStore(dst_image, px, sum / total);
}
"""

const CONTEXT := &"unleashed_motion_blur"
const TEMP := &"copy"

## Share of a frame's motion that is smeared (0.5 = half a frame's shutter).
@export var strength := 0.5
## Pixels nearer than this (m) are never blurred.
@export var near_gate := 9.0
## Longest smear in pixels.
@export var max_pixels := 24.0

var _rd: RenderingDevice
var _shader := RID()
var _pipeline := RID()
var _sampler := RID()


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	needs_motion_vectors = true
	access_resolved_color = true
	access_resolved_depth = true
	RenderingServer.call_on_render_thread(_make)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd != null:
		if _shader.is_valid():
			_rd.free_rid(_shader)
		if _sampler.is_valid():
			_rd.free_rid(_sampler)


func _make() -> void:
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		return
	var source := RDShaderSource.new()
	source.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	source.source_compute = SHADER
	var spirv := _rd.shader_compile_spirv_from_source(source)
	if not spirv.compile_error_compute.is_empty():
		push_warning("unleashed motion blur did not compile: " + spirv.compile_error_compute)
		return
	_shader = _rd.shader_create_from_spirv(spirv)
	if not _shader.is_valid():
		return
	_pipeline = _rd.compute_pipeline_create(_shader)
	_sampler = _rd.sampler_create(RDSamplerState.new())


func _render_callback(_callback_type: int, render_data: RenderData) -> void:
	if _rd == null or not _pipeline.is_valid():
		return
	var buffers := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	var scene := render_data.get_render_scene_data()
	if buffers == null or scene == null:
		return
	var size := buffers.get_internal_size()
	if size.x == 0 or size.y == 0:
		return
	if not buffers.has_texture(CONTEXT, TEMP):
		buffers.create_texture(CONTEXT, TEMP, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
				RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT,
				RenderingDevice.TEXTURE_SAMPLES_1, size, buffers.get_view_count(), 1, true, false)
	var groups := Vector3i((size.x - 1) / 8 + 1, (size.y - 1) / 8 + 1, 1)
	for view in buffers.get_view_count():
		var color := buffers.get_color_layer(view)
		var depth := buffers.get_depth_layer(view)
		var velocity := buffers.get_velocity_layer(view)
		var temp := buffers.get_texture_slice(CONTEXT, TEMP, view, 0, 1, 1)
		if not (color.is_valid() and depth.is_valid() and velocity.is_valid() and temp.is_valid()):
			continue
		var inv := scene.get_view_projection(view).inverse()
		var copy_set := _set_for(color, temp, velocity, depth)
		var blur_set := _set_for(temp, color, velocity, depth)
		for pass_index in 2:
			var push := PackedFloat32Array()
			for column: Vector4 in [inv.x, inv.y, inv.z, inv.w]:
				push.append_array([column.x, column.y, column.z, column.w])
			push.append_array([float(size.x), float(size.y), strength, near_gate, float(pass_index), max_pixels, 0.0, 0.0])
			var bytes := push.to_byte_array()
			var list := _rd.compute_list_begin()
			_rd.compute_list_bind_compute_pipeline(list, _pipeline)
			_rd.compute_list_bind_uniform_set(list, copy_set if pass_index == 0 else blur_set, 0)
			_rd.compute_list_set_push_constant(list, bytes, bytes.size())
			_rd.compute_list_dispatch(list, groups.x, groups.y, groups.z)
			_rd.compute_list_end()


func _set_for(src: RID, dst: RID, velocity: RID, depth: RID) -> RID:
	var a := RDUniform.new()
	a.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	a.binding = 0
	a.add_id(src)
	var b := RDUniform.new()
	b.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	b.binding = 1
	b.add_id(dst)
	var c := RDUniform.new()
	c.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	c.binding = 2
	c.add_id(_sampler)
	c.add_id(velocity)
	var d := RDUniform.new()
	d.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	d.binding = 3
	d.add_id(_sampler)
	d.add_id(depth)
	return UniformSetCacheRD.get_cache(_shader, 0, [a, b, c, d])
