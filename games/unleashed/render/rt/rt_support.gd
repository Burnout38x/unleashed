extends RefCounted
## Whether this device may offer Ray traced reflections, and in plain words
## why not. Offered only when all of these hold:
##   1. the desktop renderer (Forward+) with a rendering device: never the
##      phone renderer (Compatibility), never the Mobile renderer (it has no
##      normal and roughness buffer for the pass to read)
##   2. compute shaders compile and run: the real trace shader is compiled on
##      a separate local device and dispatched
##   3. a short benchmark of the pass stays inside BUDGET_MS (see below)
## The answer is worked out once per run and kept in user://rt_support.cfg for
## the same graphics card, driver, engine and benchmark, so later runs only
## read it. check(true) measures again.
##
## The budget. DESIGN.md's tier table puts the floor at 60 frames a second:
## 16.7 ms a frame. The pass is an extra on top of a tier that already aims to
## fill that frame, so it may take a small slice: 2.5 ms at 1080p with half
## resolution rays (the default quality), about 15 % of the frame. The
## benchmark is a wet road race view: one primary ray per pixel stands in for
## the depth buffer (BENCH_TRIS triangles, 12 cars, 960 x 540), and where it
## lands on the wet strip or a car the pass's own reflection and shadow rays
## follow. Measured on this Mac (Apple M4 Pro, busy with other work; fastest
## of ten samples each): the benchmark 2.2 to 2.3 ms, of which the primary
## rays 1.1 ms, and the whole pass in such a view 1.8 ms (reflection and
## shadow rays 1.2 ms plus 0.6 ms for the temporal and composite passes at
## 1080p). So the pass costs about 0.78 of the benchmark, and a 2.5 ms pass
## allowance is a benchmark of 2.5 / 0.78 = 3.2 ms: BUDGET_MS.
## A device that misses is measured again next launch (a busy moment should
## not hide the option for good); a pass is kept.
##
## Hardware ray query (Vulkan with VK_KHR_ray_query): reported in the status,
## not used. hardware_path() is the named place for it; until it is built
## every device uses the software tracer, and only has_feature() is called:
## creating a ray query shader on a device without it crashes the engine.

const Shaders := preload("res://games/unleashed/render/rt/rt_shaders.gd")
const Bvh := preload("res://games/unleashed/render/rt/rt_bvh.gd")

const BUDGET_MS := 3.2
const BENCH_SIZE := Vector2i(960, 540)
const BENCH_VERSION := 2
const CACHE := "user://rt_support.cfg"

static var _result := {}


## {"ok": bool, "why": String (empty when ok), "status": String, "bench_ms": float,
##  "budget_ms": float, "hardware_ray_query": bool, "device": String, "cached": bool}
static func check(force: bool = false) -> Dictionary:
	if not _result.is_empty() and not force:
		return _result
	var r := {"ok": false, "why": "", "status": "", "bench_ms": -1.0, "budget_ms": BUDGET_MS,
			"hardware_ray_query": false, "device": RenderingServer.get_video_adapter_name(), "cached": false}
	_result = r
	var method := RenderingServer.get_current_rendering_method()
	if method == "gl_compatibility":
		r["why"] = "Ray traced reflections need the desktop renderer. This device is using the phone renderer."
		r["status"] = r["why"]
		return r
	if method != "forward_plus":
		r["why"] = "Ray traced reflections need the desktop renderer. This device is using the Mobile renderer."
		r["status"] = r["why"]
		return r
	var rd := RenderingServer.get_rendering_device()
	if rd == null:
		r["why"] = "Ray traced reflections need compute shaders, and this graphics driver gives no access to them."
		r["status"] = r["why"]
		return r
	r["hardware_ray_query"] = rd.has_feature(RenderingDevice.SUPPORTS_RAY_QUERY)
	var key := "%s|%s|%s|%d" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_api_version(),
			Engine.get_version_info().get("hash", ""), BENCH_VERSION]
	var cfg := ConfigFile.new()
	if not force and cfg.load(CACHE) == OK and cfg.get_value("rt", "key", "") == key:
		r["bench_ms"] = float(cfg.get_value("rt", "bench_ms", -1.0))
		r["cached"] = true
	else:
		var b := benchmark()
		if not String(b["error"]).is_empty():
			r["why"] = "Ray traced reflections need compute shaders, and they did not run on this graphics card (%s)." % b["error"]
			r["status"] = r["why"]
			return r
		r["bench_ms"] = float(b["ms"])
		if float(r["bench_ms"]) <= BUDGET_MS:
			cfg.set_value("rt", "key", key)
			cfg.set_value("rt", "bench_ms", r["bench_ms"])
			cfg.save(CACHE)
	if float(r["bench_ms"]) > BUDGET_MS:
		r["why"] = "This graphics card is not fast enough for Ray traced reflections: the test took %.1f ms of a %.1f ms allowance." % [r["bench_ms"], BUDGET_MS]
	r["ok"] = String(r["why"]).is_empty()
	r["status"] = ("Ray traced reflections available (test %.2f ms of %.1f ms, software tracing)" % [r["bench_ms"], BUDGET_MS]) if r["ok"] else String(r["why"])
	if r["hardware_ray_query"]:
		r["status"] += ". This graphics card can also trace rays in hardware; the game does not use that yet."
	return r


## The named place for the hardware path (GL_EXT_ray_query in the trace
## shader against a TLAS of the track BLAS and one instance per car, built
## with RenderingDevice.blas_create / tlas_create). Not built: always false.
## spikes/raytrace/rt_pass.gd holds an untested sketch to start from.
static func hardware_path(_rd: RenderingDevice) -> bool:
	return false


## Runs the benchmark on a local rendering device. {"ms": float, "error": String}
static func benchmark() -> Dictionary:
	var out := {"ms": -1.0, "error": ""}
	var rd := RenderingServer.create_local_rendering_device()
	if rd == null:
		out["error"] = "no local rendering device"
		return out
	var owned: Array[RID] = []
	var res := Shaders.compile(rd, Shaders.bench_source(), "rt_reflections_bench")
	if not (res[0] as RID).is_valid():
		out["error"] = String(res[1]).left(120)
		rd.free()
		return out
	var shader: RID = res[0]
	owned.append(shader)
	var pipeline := rd.compute_pipeline_create(shader)
	owned.append(pipeline)
	var scene := bench_scene()
	var nodes_b: PackedByteArray = (scene["nodes"] as PackedFloat32Array).to_byte_array()
	var tris_b: PackedByteArray = (scene["tris"] as PackedFloat32Array).to_byte_array()
	var inst_b: PackedByteArray = (scene["insts"] as PackedFloat32Array).to_byte_array()
	var nodes := rd.storage_buffer_create(nodes_b.size(), nodes_b)
	var tris := rd.storage_buffer_create(tris_b.size(), tris_b)
	var insts := rd.storage_buffer_create(inst_b.size(), inst_b)
	owned.append_array([nodes, tris, insts])
	var params := rd.uniform_buffer_create(224, bench_params(int(scene["cars"])))
	owned.append(params)
	var tf := RDTextureFormat.new()
	tf.format = RenderingDevice.DATA_FORMAT_R32_SFLOAT
	tf.width = BENCH_SIZE.x
	tf.height = BENCH_SIZE.y
	tf.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	var img := rd.texture_create(tf, RDTextureView.new())
	owned.append(img)
	var set0 := rd.uniform_set_create([_u(RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, 0, params),
			_u(RenderingDevice.UNIFORM_TYPE_IMAGE, 1, img)], shader, 0)
	var set1 := rd.uniform_set_create([_u(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 0, nodes),
			_u(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 1, tris),
			_u(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 2, insts)], shader, 1)
	# freed in this order: sets and pipeline before the shader they come from
	owned = [set0, set1, pipeline, nodes, tris, insts, params, img, shader]
	# warm up (the GPU raises its clock under load), then time 1 and 7
	# dispatches per submit; the difference is 6 passes without submit costs
	_run(rd, pipeline, set0, set1, 6)
	var samples: Array[float] = []
	for k in 10:
		var a := _run(rd, pipeline, set0, set1, 1)
		var b := _run(rd, pipeline, set0, set1, 7)
		samples.append(maxf(b - a, 0.0) / 6.0)
	samples.sort()
	# the fastest sample: other work on the GPU only ever adds time
	out["ms"] = samples[0]
	out["samples"] = samples
	var check_px := rd.texture_get_data(img, 0)
	if check_px.is_empty():
		out["error"] = "no result came back"
	for rid in owned:
		if rid.is_valid():
			rd.free_rid(rid)
	rd.free()
	return out


static func _run(rd: RenderingDevice, pipeline: RID, set0: RID, set1: RID, count: int) -> float:
	var t0 := Time.get_ticks_usec()
	var cl := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(cl, pipeline)
	rd.compute_list_bind_uniform_set(cl, set0, 0)
	rd.compute_list_bind_uniform_set(cl, set1, 1)
	for i in count:
		rd.compute_list_dispatch(cl, (BENCH_SIZE.x + 7) / 8, (BENCH_SIZE.y + 7) / 8, 1)
		rd.compute_list_add_barrier(cl)
	rd.compute_list_end()
	rd.submit()
	rd.sync()
	return (Time.get_ticks_usec() - t0) / 1000.0


static func _u(type: int, binding: int, rid: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = type
	u.binding = binding
	u.add_id(rid)
	return u


## Number of triangles in the benchmark place (ground, walls, boxes).
const BENCH_TRIS := 60000


## A synthetic place: rolling ground, a wall along a road, boxes either side,
## and 12 rounded cars, so rays meet a mix of near and far geometry as on a
## track. Deterministic.
static func bench_scene() -> Dictionary:
	Bvh.prepare()
	var s := Bvh.soup()
	var v: PackedVector3Array = s["v"]
	var a: PackedFloat32Array = s["a"]
	var grey := float(Bvh.pack_colour(Color(0.3, 0.3, 0.3)))
	var n := 150
	var size := 600.0
	for z in n:
		for x in n:
			var p := [Vector2(x, z), Vector2(x + 1, z), Vector2(x + 1, z + 1), Vector2(x, z + 1)]
			var q: Array[Vector3] = []
			for c: Vector2 in p:
				var wx: float = c.x / n * size - size * 0.5
				var wz: float = -c.y / n * size + 20.0
				q.append(Vector3(wx, (sin(wx * 0.05) * cos(wz * 0.04)) * 1.5 * clampf(absf(wx) / 30.0, 0.0, 1.0), wz))
			v.append_array([q[0], q[1], q[2], q[0], q[2], q[3]])
			var wet := float(Bvh.FLAG_SMOOTH) if absf(q[0].x + 2.5) < 7.0 else 0.0
			a.append_array([grey, wet, 0, grey, wet, 0])
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var box := BoxMesh.new()
	var arr := box.get_mesh_arrays()
	var bv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var bi: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	while v.size() / 3 < BENCH_TRIS:
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var pos := Vector3(side * rng.randf_range(9.0, 60.0), 0.0, rng.randf_range(-260.0, 15.0))
		var sz := Vector3(rng.randf_range(1.0, 8.0), rng.randf_range(1.0, 14.0), rng.randf_range(1.0, 8.0))
		var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(sz), pos + Vector3(0, sz.y * 0.5, 0))
		var col := float(Bvh.pack_colour(Color(rng.randf(), rng.randf(), rng.randf())))
		for k in bi.size():
			v.append(xf * bv[bi[k]])
		for k in bi.size() / 3:
			a.append_array([col, 0, 0])
	var s_static := {"v": v, "a": a}
	var built := Bvh.build(s_static)
	# one car model: a rounded body of about 2 k triangles
	var car := Bvh.soup()
	var sph := SphereMesh.new()
	sph.radial_segments = 48
	sph.rings = 24
	var sa := sph.get_mesh_arrays()
	var sv: PackedVector3Array = sa[Mesh.ARRAY_VERTEX]
	var si: PackedInt32Array = sa[Mesh.ARRAY_INDEX]
	var shape := Transform3D(Basis().scaled(Vector3(1.9, 1.2, 4.3)), Vector3(0, 0.7, 0))
	for k in si.size():
		(car["v"] as PackedVector3Array).append(shape * sv[si[k]])
	for k in si.size() / 3:
		(car["a"] as PackedFloat32Array).append_array([0.0, float(Bvh.FLAG_PAINT), 0.0])
	var car_built := Bvh.build(car, int(built["node_count"]), int(built["tri_count"]))
	var both := Bvh.concat([built, car_built])
	var insts := PackedFloat32Array()
	var bounds: AABB = car_built["bounds"]
	for k in 12:
		var xf := Transform3D(Basis(Vector3.UP, 0.1 * k), Vector3(-3.0 + 6.0 * (k % 2), 0.0, -8.0 - 9.0 * (k / 2)))
		insts.append_array(instance_row(xf, bounds, int(built["node_count"]), Color(0.6, 0.1, 0.1)))
	return {"nodes": both["nodes"], "tris": both["tris"], "insts": insts, "cars": 12}


## One car's row for the shader: world to car rows, world box (root in w),
## paint (packed in w). 20 floats.
static func instance_row(xf: Transform3D, local_bounds: AABB, root: int, paint: Color) -> PackedFloat32Array:
	var inv := xf.affine_inverse()
	var b := inv.basis
	var row := PackedFloat32Array([
		b.x.x, b.y.x, b.z.x, inv.origin.x,
		b.x.y, b.y.y, b.z.y, inv.origin.y,
		b.x.z, b.y.z, b.z.z, inv.origin.z])
	var wb := xf * local_bounds
	wb = wb.grow(0.05)
	row.append_array([wb.position.x, wb.position.y, wb.position.z, float(root)])
	var e := wb.end
	row.append_array([e.x, e.y, e.z, float(Bvh.pack_colour(paint))])
	return row


static func bench_params(cars: int) -> PackedByteArray:
	var proj := Projection.create_perspective(62.0, 16.0 / 9.0, 0.1, 4000.0, false)
	# RD convention as the frame gives it: Y flipped, depth 0..1 reversed
	var fix := Projection.create_depth_correction(true)
	var rd_proj := fix * proj
	var inv := rd_proj.inverse()
	var cam := Transform3D(Basis.looking_at(Vector3(0.3, -0.08, -1.0), Vector3.UP), Vector3(0.0, 1.4, 6.0))
	var p := PackedFloat32Array()
	for c: Vector4 in [inv.x, inv.y, inv.z, inv.w]:
		p.append_array([c.x, c.y, c.z, c.w])
	p.append_array([cam.basis.x.x, cam.basis.x.y, cam.basis.x.z, 0.0,
		cam.basis.y.x, cam.basis.y.y, cam.basis.y.z, 0.0,
		cam.basis.z.x, cam.basis.z.y, cam.basis.z.z, 0.0,
		cam.origin.x, cam.origin.y, cam.origin.z, 1.0])
	var sun := Vector3(-0.256, 0.156, -0.954).normalized()
	p.append_array([sun.x, sun.y, sun.z, 1.0])
	p.append_array([5.0, 4.0, 3.0, 250.0])
	p.append_array([0.3, 0.3, 0.35, 1.0])
	p.append_array([BENCH_SIZE.x * 2, BENCH_SIZE.y * 2, BENCH_SIZE.x, BENCH_SIZE.y])
	p.append_array([0.0, 0.0, cars, 2.0])
	p.append_array([0.22, 0.55, 0.25, 0.0])
	return p.to_byte_array()
