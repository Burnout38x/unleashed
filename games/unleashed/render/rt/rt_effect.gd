extends CompositorEffect
## The frame side of Ray traced reflections: a CompositorEffect after the
## transparent pass (Forward+ only). Three compute passes per frame:
## trace (half or full resolution), temporal (reprojects and clamps), and an
## edge aware composite at full resolution. rt_reflections.gd owns this and
## feeds it the hierarchy once and the cars every frame.
##
## Everything it creates on the rendering device is listed in _owned and
## freed by release() (on the render thread) or, failing that, when the
## effect is deleted. live_rids() reports what is still held, for tests.

const Shaders := preload("res://games/unleashed/render/rt/rt_shaders.gd")

const MAX_CARS := 32
const INST_FLOATS := 20
const TS_BEGIN := "rt reflections begin"
const TS_TRACE := "rt reflections traced"
const TS_END := "rt reflections end"

## Blend strength of the traced result (1 = physically based fresnel).
var strength := 1.0
## 2 traces half resolution (one ray per 2x2 pixels), 1 full resolution.
var scale := 2
## Distance cap for reflection rays (m).
var max_distance := 250.0
## Shadow ray from each hit toward the sun.
var shadows := true
## Surfaces smoother than rough_lo reflect fully, none above rough_hi.
var rough_lo := 0.22
var rough_hi := 0.55
## Share of the new frame in the temporal blend (lower: smoother, slower).
var temporal_blend := 0.25
## Moves the traced pixel inside each 2x2 block frame to frame.
var jitter := true
## 0 normal; tools only: 1 blend weight, 2 traced colour, 3 smoothness.
var debug_view := 0
## Last measured GPU time of the pass (ms) and of its trace part; -1 unknown.
var gpu_ms := -1.0
var trace_ms := -1.0
var status := "starting"

static var _live := 0

var _mutex := Mutex.new()
var _pending_nodes := PackedFloat32Array()
var _pending_tris := PackedFloat32Array()
var _scene_pending := false
var _inst := PackedFloat32Array()
var _inst_count := 0
var _sun_dir := Vector3(0, 1, 0)
var _sun_col := Color(1, 1, 1)
var _ambient := Color(0.3, 0.3, 0.3)

var _rd: RenderingDevice
var _owned: Array[RID] = []
var _trace_sh := RID()
var _temporal_sh := RID()
var _composite_sh := RID()
var _trace_pl := RID()
var _temporal_pl := RID()
var _composite_pl := RID()
var _nearest := RID()
var _linear := RID()
var _params := RID()
var _nodes_buf := RID()
var _tris_buf := RID()
var _inst_buf := RID()
var _refl := RID()
var _guide: Array[RID] = [RID(), RID()]
var _hist: Array[RID] = [RID(), RID()]
var _tex_size := Vector2i.ZERO
var _tex_scale := 0
var _frame := 0
var _ping := 0
var _released := false
var _ready := false
var _scene_bytes := 0


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	needs_normal_roughness = true
	needs_motion_vectors = true
	access_resolved_color = true
	access_resolved_depth = true
	RenderingServer.call_on_render_thread(_create)


## RIDs this process still holds for Ray traced reflections (all effects).
static func live_rids() -> int:
	return _live


func owned_count() -> int:
	return _owned.size()


func scene_bytes() -> int:
	return _scene_bytes


## The hierarchy (static and every car model), uploaded on the next frame.
func set_scene(nodes: PackedFloat32Array, tris: PackedFloat32Array) -> void:
	_mutex.lock()
	_pending_nodes = nodes
	_pending_tris = tris
	_scene_pending = true
	_mutex.unlock()


## Cars this frame: INST_FLOATS floats each (see rt_shaders.gd, trace_scene).
func set_instances(data: PackedFloat32Array, count: int) -> void:
	_mutex.lock()
	_inst = data
	_inst_count = mini(count, MAX_CARS)
	_mutex.unlock()


func set_light(sun_dir: Vector3, sun_col: Color, ambient: Color) -> void:
	_mutex.lock()
	_sun_dir = sun_dir
	_sun_col = sun_col
	_ambient = ambient
	_mutex.unlock()


## Frees everything on the render thread. The effect does nothing afterwards.
func release() -> void:
	_released = true
	enabled = false
	RenderingServer.call_on_render_thread(_free_all)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd != null and not _owned.is_empty():
		_free_all()


func _own(rid: RID) -> RID:
	if rid.is_valid():
		_owned.append(rid)
		_live += 1
	return rid


func _free(rid: RID) -> void:
	if rid.is_valid() and _owned.has(rid):
		_owned.erase(rid)
		_live -= 1
		_rd.free_rid(rid)


func _free_all() -> void:
	if _rd == null:
		return
	# children before parents: pipelines before shaders, textures and buffers last
	for rid: RID in [_trace_pl, _temporal_pl, _composite_pl]:
		_free(rid)
	for rid: RID in _owned.duplicate():
		_free(rid)
	_trace_pl = RID()
	_temporal_pl = RID()
	_composite_pl = RID()
	_trace_sh = RID()
	_temporal_sh = RID()
	_composite_sh = RID()
	_refl = RID()
	_guide = [RID(), RID()]
	_hist = [RID(), RID()]
	_nodes_buf = RID()
	_tris_buf = RID()
	_inst_buf = RID()
	_params = RID()
	_tex_size = Vector2i.ZERO
	_ready = false
	_scene_bytes = 0
	status = "released"


func _create() -> void:
	_rd = RenderingServer.get_rendering_device()
	if _rd == null or _released:
		status = "no rendering device"
		return
	var r := Shaders.compile(_rd, Shaders.trace_source(), "rt_reflections_trace")
	if not (r[0] as RID).is_valid():
		status = "trace shader: " + String(r[1])
		return
	_trace_sh = _own(r[0])
	r = Shaders.compile(_rd, Shaders.temporal_source(), "rt_reflections_temporal")
	if not (r[0] as RID).is_valid():
		status = "temporal shader: " + String(r[1])
		return
	_temporal_sh = _own(r[0])
	r = Shaders.compile(_rd, Shaders.composite_source(), "rt_reflections_composite")
	if not (r[0] as RID).is_valid():
		status = "composite shader: " + String(r[1])
		return
	_composite_sh = _own(r[0])
	_trace_pl = _own(_rd.compute_pipeline_create(_trace_sh))
	_temporal_pl = _own(_rd.compute_pipeline_create(_temporal_sh))
	_composite_pl = _own(_rd.compute_pipeline_create(_composite_sh))
	var ss := RDSamplerState.new()
	ss.min_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	ss.mag_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	_nearest = _own(_rd.sampler_create(ss))
	var ls := RDSamplerState.new()
	ls.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	ls.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	ls.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	ls.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_linear = _own(_rd.sampler_create(ls))
	_params = _own(_rd.uniform_buffer_create(224))
	var empty := PackedFloat32Array()
	empty.resize(MAX_CARS * INST_FLOATS)
	_inst_buf = _own(_rd.storage_buffer_create(empty.size() * 4, empty.to_byte_array()))
	_ready = true
	status = "waiting for the hierarchy"


func _upload_scene() -> void:
	_mutex.lock()
	var nodes := _pending_nodes
	var tris := _pending_tris
	_pending_nodes = PackedFloat32Array()
	_pending_tris = PackedFloat32Array()
	_scene_pending = false
	_mutex.unlock()
	_free(_nodes_buf)
	_free(_tris_buf)
	var nb := nodes.to_byte_array()
	var tb := tris.to_byte_array()
	_nodes_buf = _own(_rd.storage_buffer_create(nb.size(), nb))
	_tris_buf = _own(_rd.storage_buffer_create(tb.size(), tb))
	_scene_bytes = nb.size() + tb.size()
	status = "tracing"


func _texture(size: Vector2i, fmt: int) -> RID:
	var tf := RDTextureFormat.new()
	tf.format = fmt
	tf.width = size.x
	tf.height = size.y
	tf.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT \
			| RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
	var t := _own(_rd.texture_create(tf, RDTextureView.new()))
	_rd.texture_clear(t, Color(0, 0, 0, 0), 0, 1, 0, 1)
	return t


func _ensure_textures(full: Vector2i) -> Vector2i:
	var out := Vector2i((full.x + scale - 1) / scale, (full.y + scale - 1) / scale)
	if _tex_size == full and _tex_scale == scale and _refl.is_valid():
		return out
	for rid: RID in [_refl, _guide[0], _guide[1], _hist[0], _hist[1]]:
		_free(rid)
	var f := RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	_refl = _texture(out, f)
	_guide = [_texture(out, f), _texture(out, f)]
	_hist = [_texture(out, f), _texture(out, f)]
	_tex_size = full
	_tex_scale = scale
	_frame = 0
	return out


func _read_timestamps() -> void:
	var n := _rd.get_captured_timestamps_count()
	var b := -1
	var t := -1
	var e := -1
	for i in n:
		match _rd.get_captured_timestamp_name(i):
			TS_BEGIN:
				b = i
			TS_TRACE:
				t = i
			TS_END:
				e = i
	if b >= 0 and e > b:
		gpu_ms = (_rd.get_captured_timestamp_gpu_time(e) - _rd.get_captured_timestamp_gpu_time(b)) / 1000000.0
		if t > b:
			trace_ms = (_rd.get_captured_timestamp_gpu_time(t) - _rd.get_captured_timestamp_gpu_time(b)) / 1000000.0


func _render_callback(_type: int, render_data: RenderData) -> void:
	if _released or not _ready:
		return
	if _scene_pending:
		_upload_scene()
	if not _tris_buf.is_valid():
		return
	var rsb := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	var sd := render_data.get_render_scene_data() as RenderSceneDataRD
	if rsb == null or sd == null:
		return
	var full := rsb.get_internal_size()
	if full.x == 0 or full.y == 0:
		return
	_read_timestamps()
	var out := _ensure_textures(full)

	_mutex.lock()
	var inst := _inst
	var inst_count := _inst_count
	var sun_dir := _sun_dir
	var sun_col := _sun_col
	var ambient := _ambient
	_mutex.unlock()
	if inst_count > 0:
		var ib := inst.to_byte_array()
		_rd.buffer_update(_inst_buf, 0, mini(ib.size(), MAX_CARS * INST_FLOATS * 4), ib)

	var jit := Vector2i.ZERO
	if scale > 1 and jitter:
		jit = [Vector2i(0, 0), Vector2i(1, 1), Vector2i(1, 0), Vector2i(0, 1)][_frame % 4]
	var proj: Projection = sd.get_cam_projection()
	var inv := proj.inverse()
	var cam: Transform3D = sd.get_cam_transform()
	var p := PackedFloat32Array()
	for c: Vector4 in [inv.x, inv.y, inv.z, inv.w]:
		p.append_array([c.x, c.y, c.z, c.w])
	p.append_array([cam.basis.x.x, cam.basis.x.y, cam.basis.x.z, 0.0,
		cam.basis.y.x, cam.basis.y.y, cam.basis.y.z, 0.0,
		cam.basis.z.x, cam.basis.z.y, cam.basis.z.z, 0.0,
		cam.origin.x, cam.origin.y, cam.origin.z, 1.0])
	p.append_array([sun_dir.x, sun_dir.y, sun_dir.z, 1.0 if shadows else 0.0])
	p.append_array([sun_col.r, sun_col.g, sun_col.b, max_distance])
	p.append_array([ambient.r, ambient.g, ambient.b, strength])
	p.append_array([full.x, full.y, out.x, out.y])
	p.append_array([jit.x, jit.y, inst_count, scale])
	p.append_array([rough_lo, rough_hi, 1.0 if _frame == 0 else temporal_blend, debug_view])
	var pb := p.to_byte_array()
	_rd.buffer_update(_params, 0, pb.size(), pb)

	var color := rsb.get_color_layer(0)
	var depth := rsb.get_depth_layer(0)
	var nr := rsb.get_texture_slice(&"forward_clustered", &"normal_roughness", 0, 0, 1, 1)
	var vel := rsb.get_velocity_layer(0)
	if not (color.is_valid() and depth.is_valid() and nr.is_valid() and vel.is_valid()):
		status = "a frame buffer was missing"
		return
	var g_cur: RID = _guide[_ping]
	var g_prev: RID = _guide[1 - _ping]
	var h_prev: RID = _hist[1 - _ping]
	var h_cur: RID = _hist[_ping]
	var scene_set := UniformSetCacheRD.get_cache(_trace_sh, 1, [
		_u(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 0, [_nodes_buf]),
		_u(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 1, [_tris_buf]),
		_u(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 2, [_inst_buf])])
	var trace_set := UniformSetCacheRD.get_cache(_trace_sh, 0, [
		_u(RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, 0, [_params]),
		_u(RenderingDevice.UNIFORM_TYPE_IMAGE, 1, [_refl]),
		_u(RenderingDevice.UNIFORM_TYPE_IMAGE, 2, [g_cur]),
		_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 3, [_nearest, depth]),
		_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 4, [_nearest, nr])])
	var temporal_set := UniformSetCacheRD.get_cache(_temporal_sh, 0, [
		_u(RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, 0, [_params]),
		_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 1, [_nearest, _refl]),
		_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 2, [_nearest, g_cur]),
		_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 3, [_linear, h_prev]),
		_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 4, [_nearest, g_prev]),
		_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 5, [_nearest, vel]),
		_u(RenderingDevice.UNIFORM_TYPE_IMAGE, 6, [h_cur])])
	var composite_set := UniformSetCacheRD.get_cache(_composite_sh, 0, [
		_u(RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, 0, [_params]),
		_u(RenderingDevice.UNIFORM_TYPE_IMAGE, 1, [color]),
		_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 2, [_nearest, depth]),
		_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 3, [_nearest, nr]),
		_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 4, [_nearest, h_cur]),
		_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 5, [_nearest, g_cur])])

	_rd.capture_timestamp(TS_BEGIN)
	var cl := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(cl, _trace_pl)
	_rd.compute_list_bind_uniform_set(cl, trace_set, 0)
	_rd.compute_list_bind_uniform_set(cl, scene_set, 1)
	_rd.compute_list_dispatch(cl, (out.x + 7) / 8, (out.y + 7) / 8, 1)
	_rd.compute_list_end()
	_rd.capture_timestamp(TS_TRACE)
	cl = _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(cl, _temporal_pl)
	_rd.compute_list_bind_uniform_set(cl, temporal_set, 0)
	_rd.compute_list_dispatch(cl, (out.x + 7) / 8, (out.y + 7) / 8, 1)
	_rd.compute_list_end()
	cl = _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(cl, _composite_pl)
	_rd.compute_list_bind_uniform_set(cl, composite_set, 0)
	_rd.compute_list_dispatch(cl, (full.x + 7) / 8, (full.y + 7) / 8, 1)
	_rd.compute_list_end()
	_rd.capture_timestamp(TS_END)
	_ping = 1 - _ping
	_frame += 1


func _u(type: int, binding: int, ids: Array) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = type
	u.binding = binding
	for id: RID in ids:
		u.add_id(id)
	return u
