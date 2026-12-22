extends SceneTree
# needs-window
## Ray traced reflections test (render/rt). Final line:  RT PASS <n> checks   or   RT FAIL <reason>
## Run with a window on Forward+: godot --path <project> --script res://games/unleashed/tests/rt_test.gd
## It starts itself again twice as a child process: once on the phone renderer
## (child=phone) and once to enable, disable and quit (child=leak), whose exit
## output must report no leaked RIDs.
## Checks: hierarchy against brute force on random rays (Saltline and cars);
## a moving car's hits follow its transform; support on the phone renderer;
## enable then disable leaves nothing behind; the pass timed on Saltline at
## 1080p with 12 cars (recorded); a mirror scene shows an object that is off
## screen, and a car's reflection there follows the car.

const RtReflections := preload("res://games/unleashed/render/rt/rt_reflections.gd")
const Bvh := preload("res://games/unleashed/render/rt/rt_bvh.gd")
const Shaders := preload("res://games/unleashed/render/rt/rt_shaders.gd")
const Support := preload("res://games/unleashed/render/rt/rt_support.gd")
const Effect := preload("res://games/unleashed/render/rt/rt_effect.gd")
const CarLook := preload("res://games/unleashed/cars/car_look.gd")
const PlaceScript := preload("res://games/unleashed/tracks/saltline/place.gd")
const TRACK := "res://games/unleashed/tracks/saltline/track.glb"
const TRACK_JSON := "res://games/unleashed/tracks/saltline/track.json"
const RAYS := 3000

var checks := 0
var failed := ""
var child := ""


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("child="):
			child = a.substr(6)
	_run.call_deferred()


func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond and failed.is_empty():
		failed = what
	if not cond:
		print("  failed: " + what)


func frames(n: int) -> void:
	for k in n:
		await process_frame
	await RenderingServer.frame_post_draw


func _run() -> void:
	root.always_on_top = true
	if child == "phone":
		print("RT CHILD renderer=%s supported=%s why=%s" % [RenderingServer.get_current_rendering_method(),
				RtReflections.is_supported(), RtReflections.why_not()])
		quit(0)
		return
	if child == "leak":
		# macOS stops drawing a window that is covered: keep this one on top
		root.always_on_top = true
		root.size = Vector2i(320, 180)
		await _leak_child()
		return
	if RenderingServer.get_current_rendering_method() != "forward_plus" or RenderingServer.get_rendering_device() == null:
		print("RT FAIL needs a window on Forward+ (run without --headless)")
		quit(1)
		return
	var sup := RtReflections.support()
	print("support on this device: %s" % sup["status"])
	print("benchmark %.2f ms, budget %.1f ms, hardware ray query %s" % [sup["bench_ms"], sup["budget_ms"], sup["hardware_ray_query"]])
	ok(float(sup["bench_ms"]) > 0.0, "the support benchmark did not run on Forward+")
	ok(String(RtReflections.PLAYER_NAME) == "Ray traced reflections", "the player facing name changed")
	await _hierarchy()
	if failed.is_empty():
		await _mirror()
	if failed.is_empty():
		await _enable_disable()
	if failed.is_empty():
		_phone()
		_leak()
	if failed.is_empty():
		await _saltline_time()
	if failed.is_empty():
		print("RT PASS %d checks" % checks)
		quit(0)
	else:
		print("RT FAIL " + failed)
		quit(1)


# --- 1. hierarchy against brute force; moving car ------------------------------

func _probe(rd: RenderingDevice, shader: RID, pipeline: RID, nodes: RID, tris: RID, insts_data: PackedFloat32Array,
		rays: PackedFloat32Array, info: PackedFloat32Array) -> PackedFloat32Array:
	var owned: Array[RID] = []
	var ib := insts_data.to_byte_array()
	if ib.is_empty():
		ib.resize(80)
	var insts := rd.storage_buffer_create(ib.size(), ib)
	var rb := rays.to_byte_array()
	var ray_buf := rd.storage_buffer_create(rb.size(), rb)
	var res_buf := rd.storage_buffer_create(rays.size() * 4)
	var inf := info.to_byte_array()
	var info_buf := rd.storage_buffer_create(inf.size(), inf)
	var set0 := rd.uniform_set_create([_u(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 0, ray_buf),
			_u(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 1, res_buf),
			_u(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 2, info_buf)], shader, 0)
	var set1 := rd.uniform_set_create([_u(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 0, nodes),
			_u(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 1, tris),
			_u(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 2, insts)], shader, 1)
	owned = [set0, set1, insts, ray_buf, res_buf, info_buf]
	var n := rays.size() / 8
	var cl := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(cl, pipeline)
	rd.compute_list_bind_uniform_set(cl, set0, 0)
	rd.compute_list_bind_uniform_set(cl, set1, 1)
	rd.compute_list_dispatch(cl, (n + 63) / 64, 1, 1)
	rd.compute_list_end()
	rd.submit()
	rd.sync()
	var out := rd.buffer_get_data(res_buf).to_float32_array()
	for rid in owned:
		rd.free_rid(rid)
	return out


func _u(type: int, binding: int, rid: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = type
	u.binding = binding
	u.add_id(rid)
	return u


func _hierarchy() -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	var track := (load(TRACK) as PackedScene).instantiate() as Node3D
	holder.add_child(track)
	await process_frame
	Bvh.prepare()
	var colours := {}
	var s := Bvh.soup()
	Bvh.gather(s, track, Transform3D(), colours, true)
	var t0 := Time.get_ticks_msec()
	var built := Bvh.build(s)
	print("hierarchy: %d triangles, %d nodes, depth %d, built in %d ms" % [built["tri_count"], built["node_count"], built["depth"], Time.get_ticks_msec() - t0])
	ok(int(built["tri_count"]) > 100000, "Saltline gave too few triangles")
	ok(int(built["depth"]) <= Bvh.MAX_DEPTH and Bvh.MAX_DEPTH < Shaders.STACK_SIZE, "the hierarchy is deeper than the shader's stack")
	# a car model (lowest level of detail), as the game builds it
	var car := CarLook.make("blade", "near", "high")
	holder.add_child(car)
	var rt := RtReflections.new()
	var car_soup: Dictionary = rt._car_soup(car)
	rt.free()
	var car_built := Bvh.build(car_soup, int(built["node_count"]), int(built["tri_count"]))
	ok(int(car_built["tri_count"]) > 1000, "the car model gave too few triangles")
	var both := Bvh.concat([built, car_built])
	var rd := RenderingServer.create_local_rendering_device()
	var r := Shaders.compile(rd, Shaders.probe_source(), "rt_test_probe")
	ok((r[0] as RID).is_valid(), "probe shader: " + String(r[1]))
	if not (r[0] as RID).is_valid():
		rd.free()
		holder.queue_free()
		return
	var shader: RID = r[0]
	var pipeline := rd.compute_pipeline_create(shader)
	var nb := (both["nodes"] as PackedFloat32Array).to_byte_array()
	var tb := (both["tris"] as PackedFloat32Array).to_byte_array()
	var nodes := rd.storage_buffer_create(nb.size(), nb)
	var tris := rd.storage_buffer_create(tb.size(), tb)
	var root_node := int(built["node_count"])
	var bounds: AABB = car_built["bounds"]
	var static_tris := int(built["tri_count"])
	var car_tris := int(car_built["tri_count"])
	# three cars on the track at random poses
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261214
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TRACK_JSON))
	var centre: Array = data["centre"]
	var car_xf: Array[Transform3D] = []
	var insts := PackedFloat32Array()
	for k in 3:
		var c: Array = centre[rng.randi_range(0, centre.size() - 1)]
		var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(c[0], c[1] + 0.05, c[2]))
		car_xf.append(xf)
		insts.append_array(Support.instance_row(xf, bounds, root_node, Color(1, 0, 0)))
	var info := PackedFloat32Array([RAYS, static_tris, 3, 0])
	for k in 3:
		info.append_array([static_tris, car_tris, 0, 0])
	# random rays: half from just above random triangles in random directions,
	# half aimed at the cars from up to 25 m away
	var v: PackedVector3Array = s["v"]
	var rays := PackedFloat32Array()
	for i in RAYS:
		var o: Vector3
		var d: Vector3
		if i % 2 == 0:
			var t := rng.randi_range(0, v.size() / 3 - 1)
			o = (v[t * 3] + v[t * 3 + 1] + v[t * 3 + 2]) / 3.0 + Vector3(0, rng.randf_range(0.2, 4.0), 0)
			d = Vector3(rng.randfn(), rng.randfn() * 0.4, rng.randfn()).normalized()
		else:
			var xf := car_xf[i % 3]
			o = xf.origin + Vector3(rng.randf_range(-25, 25), rng.randf_range(0.2, 6.0), rng.randf_range(-25, 25))
			d = (xf.origin + Vector3(rng.randf_range(-2, 2), rng.randf_range(0.0, 1.2), rng.randf_range(-2, 2)) - o).normalized()
		rays.append_array([o.x, o.y, o.z, 400.0, d.x, d.y, d.z, 0.0])
	t0 = Time.get_ticks_msec()
	var res := _probe(rd, shader, pipeline, nodes, tris, insts, rays, info)
	var hits := 0
	var car_hits := 0
	var bad := 0
	for i in RAYS:
		var bt := res[i * 8]
		var ft := res[i * 8 + 3]
		if bt >= 0.0:
			hits += 1
		if int(res[i * 8 + 2]) >= 0:
			car_hits += 1
		var same := (bt < 0.0 and ft < 0.0) or (bt >= 0.0 and ft >= 0.0 and absf(bt - ft) <= 1e-4 * ft + 1e-3)
		if not same:
			bad += 1
			if bad <= 3:
				print("  ray %d: hierarchy t=%.5f car=%d, brute force t=%.5f car=%d" % [i, bt, int(res[i * 8 + 2]), ft, int(res[i * 8 + 5])])
	print("random rays: %d, hits %d (cars %d), disagreements with brute force %d (%d ms on the GPU)" % [RAYS, hits, car_hits, bad, Time.get_ticks_msec() - t0])
	ok(bad == 0, "%d of %d rays disagree with brute force" % [bad, RAYS])
	ok(hits > RAYS / 4 and car_hits > RAYS / 10, "too few rays hit anything (%d, cars %d): the test rays are wrong" % [hits, car_hits])
	# a moving car: an empty track and one car; the same ray, the car moved
	# 5 m further along it, then turned
	var empty := Bvh.build(Bvh.soup())
	var lone_car := Bvh.build(car_soup, int(empty["node_count"]), 0)
	var lone := Bvh.concat([empty, lone_car])
	var lnb := (lone["nodes"] as PackedFloat32Array).to_byte_array()
	var ltb := (lone["tris"] as PackedFloat32Array).to_byte_array()
	var lnodes := rd.storage_buffer_create(lnb.size(), lnb)
	var ltris := rd.storage_buffer_create(ltb.size(), ltb)
	var xf0 := Transform3D(Basis(Vector3.UP, 0.7), Vector3(12, 0, -5))
	var o0 := xf0.origin + Vector3(-20, 0.6, 0)
	var d0 := Vector3(1, 0, 0)
	var one_ray := PackedFloat32Array([o0.x, o0.y, o0.z, 400.0, d0.x, d0.y, d0.z, 0.0])
	var info1 := PackedFloat32Array([1, 0, 1, 0, 0, car_tris, 0, 0])
	var t_at := []
	for step in 3:
		var xf := xf0
		if step == 1:
			xf = Transform3D(xf0.basis, xf0.origin + Vector3(5, 0, 0))
		elif step == 2:
			xf = Transform3D(Basis(Vector3.UP, PI * 0.5), xf0.origin)
		var row := Support.instance_row(xf, lone_car["bounds"], int(empty["node_count"]), Color(1, 0, 0))
		var res1 := _probe(rd, shader, pipeline, lnodes, ltris, row, one_ray, info1)
		t_at.append([res1[0], int(res1[2]), res1[3]])
	print("moving car: hit at %.3f m, moved 5 m along the ray: %.3f m, turned a quarter: %.3f m (brute force %.3f, %.3f, %.3f)" % [
			t_at[0][0], t_at[1][0], t_at[2][0], t_at[0][2], t_at[1][2], t_at[2][2]])
	ok(t_at[0][1] == 0 and t_at[1][1] == 0 and t_at[2][1] == 0, "the moving car was not hit")
	ok(absf((t_at[1][0] - t_at[0][0]) - 5.0) < 0.01, "moving the car 5 m moved its hit by %.3f m" % (t_at[1][0] - t_at[0][0]))
	ok(absf(t_at[2][0] - t_at[0][0]) > 0.3, "turning the car did not change where the ray meets it")
	ok(absf(t_at[2][0] - t_at[2][2]) < 1e-3 and absf(t_at[0][0] - t_at[0][2]) < 1e-3, "the moving car's hit disagrees with brute force")
	rd.free_rid(lnodes)
	rd.free_rid(ltris)
	# local device: free everything, then the device
	for rid: RID in [pipeline, nodes, tris, shader]:
		rd.free_rid(rid)
	rd.free()
	holder.queue_free()
	await process_frame


# --- 2. mirror scene: an object off screen, and a moving car -------------------

func _mirror_scene() -> Dictionary:
	var sv := SubViewport.new()
	sv.size = Vector2i(1280, 720)
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(sv)
	var world := Node3D.new()
	sv.add_child(world)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.25, 0.25, 0.25)
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.ssr_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 20, 0)
	sun.light_energy = 1.0
	world.add_child(sun)
	# a black mirror floor
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(200, 200)
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.01, 0.01, 0.01)
	fm.roughness = 0.0
	var floor := MeshInstance3D.new()
	floor.mesh = floor_mesh
	floor.material_override = fm
	world.add_child(floor)
	# a red wall high up ahead: above the top of the picture
	var box := BoxMesh.new()
	box.size = Vector3(20, 6, 2)
	var bm := StandardMaterial3D.new()
	bm.albedo_color = Color(1, 0, 0)
	bm.emission_enabled = true
	bm.emission = Color(1, 0, 0)
	bm.emission_energy_multiplier = 2.0
	var wall := MeshInstance3D.new()
	wall.mesh = box
	wall.material_override = bm
	wall.position = Vector3(0, 8, -40)
	world.add_child(wall)
	var cam := Camera3D.new()
	cam.fov = 50.0
	cam.position = Vector3(0, 1, 0)
	cam.rotation_degrees = Vector3(-25, 0, 0)
	world.add_child(cam)
	cam.current = true
	return {"sv": sv, "world": world, "cam": cam, "wall": wall, "we": we, "env": env}


func _redness(img: Image, at: Vector2, r: int = 3) -> float:
	var sum := 0.0
	var n := 0
	for y in range(int(at.y) - r, int(at.y) + r + 1):
		for x in range(int(at.x) - r, int(at.x) + r + 1):
			if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
				continue
			var c := img.get_pixel(x, y)
			sum += c.r - maxf(c.g, c.b)
			n += 1
	return sum / maxf(n, 1)


## The reddest pixel near a point (the car is seen from below in the mirror:
## a thin red band of flank above a dark underside).
func _reddest(img: Image, at: Vector2, rx: int = 60, ry: int = 25) -> float:
	var best := -1.0
	for y in range(int(at.y) - ry, int(at.y) + ry + 1):
		for x in range(int(at.x) - rx, int(at.x) + rx + 1):
			if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
				continue
			var c := img.get_pixel(x, y)
			best = maxf(best, c.r - maxf(c.g, c.b))
	return best


func _mirror() -> void:
	var m := _mirror_scene()
	var sv: SubViewport = m["sv"]
	var cam: Camera3D = m["cam"]
	var wall: MeshInstance3D = m["wall"]
	var world: Node3D = m["world"]
	await frames(5)
	# the wall is off screen
	var corners := 0
	var aabb := wall.global_transform * wall.get_aabb()
	for k in 8:
		if cam.is_position_in_frustum(aabb.get_endpoint(k)):
			corners += 1
	ok(corners == 0, "the mirror test's wall is on screen")
	# where its reflection should be: the wall's centre mirrored under the floor
	var mirrored := Vector3(wall.global_position.x, -wall.global_position.y, wall.global_position.z)
	var px := cam.unproject_position(mirrored)
	ok(px.x > 0 and px.y > 0 and px.x < sv.size.x and px.y < sv.size.y, "the reflection point is outside the picture")
	await frames(10)
	var off := sv.get_texture().get_image()
	var rt := RtReflections.new()
	world.add_child(rt)
	var car := CarLook.make("blade", "near", "high")
	CarLook.set_paint(car, Color(1, 0, 0))
	# the car: up off screen too, to the right of the wall
	var car_a := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(16, 7, -30))
	car.transform = car_a
	world.add_child(car)
	var enabled := rt.enable(cam, world, [car], true)
	ok(enabled, "enable refused on the mirror scene: " + String(rt.status))
	if not enabled:
		sv.queue_free()
		return
	var t0 := Time.get_ticks_msec()
	while not rt.is_ready() and Time.get_ticks_msec() - t0 < 60000:
		await process_frame
	ok(rt.is_ready(), "the mirror scene's hierarchy was not ready in 60 s")
	ok(int(rt.stats.get("moved_meshes", -1)) == 0, "a still mesh was taken for a moving one")
	await frames(30)
	var on := sv.get_texture().get_image()
	var red_off := _redness(off, px)
	var red_on := _redness(on, px)
	print("mirror: reflection of an off screen wall at pixel %s: red %.3f with the pass off (screen space reflections on), %.3f with it on" % [px, red_off, red_on])
	ok(red_off < 0.03, "the off screen wall already shows without the pass (%.3f)" % red_off)
	ok(red_on > 0.12, "Ray traced reflections did not show the off screen wall (red %.3f)" % red_on)
	# the car: its centre's mirror image, before and after a move
	var cpos := func(xf: Transform3D) -> Vector2:
		var c := xf * Vector3(0, 0.6, 0)
		return cam.unproject_position(Vector3(c.x, -c.y, c.z))
	var pa: Vector2 = cpos.call(car_a)
	var car_b := Transform3D(car_a.basis, car_a.origin + Vector3(-28, 0, 0))
	var pb: Vector2 = cpos.call(car_b)
	var a_before := _reddest(on, pa)
	var b_before := _reddest(on, pb)
	car.transform = car_b
	await frames(30)
	var moved := sv.get_texture().get_image()
	var a_after := _reddest(moved, pa)
	var b_after := _reddest(moved, pb)
	print("mirror: car reflection at %s red %.3f -> %.3f after the move; at %s red %.3f -> %.3f" % [pa, a_before, a_after, pb, b_before, b_after])
	ok(a_before > 0.3 and b_before < 0.03, "the car's reflection was not where its transform puts it")
	ok(a_after < 0.03 and b_after > 0.3, "the car's reflection did not follow the car")
	moved.save_png(ProjectSettings.globalize_path("res://").path_join("build-rt/test_mirror_car_moved.png"))
	on.save_png(ProjectSettings.globalize_path("res://").path_join("build-rt/test_mirror_on.png"))
	off.save_png(ProjectSettings.globalize_path("res://").path_join("build-rt/test_mirror_off.png"))
	rt.disable()
	rt.queue_free()
	sv.queue_free()
	await frames(3)


# --- 3. enable then disable ---------------------------------------------------

func _enable_disable() -> void:
	var m := _mirror_scene()
	var sv: SubViewport = m["sv"]
	var world: Node3D = m["world"]
	var we: WorldEnvironment = m["we"]
	await frames(3)
	var rd := RenderingServer.get_rendering_device()
	var before_rids := Effect.live_rids()
	var before_buf := rd.get_memory_usage(RenderingDevice.MEMORY_BUFFERS)
	var before_tex := rd.get_memory_usage(RenderingDevice.MEMORY_TEXTURES)
	var rt := RtReflections.new()
	world.add_child(rt)
	rt.enable(m["cam"], world, [], true)
	var t0 := Time.get_ticks_msec()
	while not rt.is_ready() and Time.get_ticks_msec() - t0 < 60000:
		await process_frame
	await frames(10)
	var during_rids := Effect.live_rids()
	var during_buf := rd.get_memory_usage(RenderingDevice.MEMORY_BUFFERS)
	ok(we.compositor != null and we.compositor.compositor_effects.size() == 1, "enable did not add one effect")
	rt.disable()
	await frames(5)
	var after_rids := Effect.live_rids()
	var after_buf := rd.get_memory_usage(RenderingDevice.MEMORY_BUFFERS)
	var after_tex := rd.get_memory_usage(RenderingDevice.MEMORY_TEXTURES)
	print("enable then disable: RIDs held %d -> %d -> %d; buffer memory %d -> %d -> %d bytes; texture memory %d -> %d bytes" % [
			before_rids, during_rids, after_rids, before_buf, during_buf, after_buf, before_tex, after_tex])
	ok(during_rids > 0, "nothing was created while enabled")
	ok(after_rids == 0, "%d RIDs still held after disable" % after_rids)
	ok(after_buf <= before_buf, "buffer memory not returned after disable")
	ok(we.compositor == null, "the compositor made for the effect was left behind")
	# freeing the node while enabled cleans up too
	var rt2 := RtReflections.new()
	world.add_child(rt2)
	rt2.enable(m["cam"], world, [], true)
	await frames(5)
	rt2.queue_free()
	await frames(5)
	ok(Effect.live_rids() == 0, "freeing an enabled node left %d RIDs" % Effect.live_rids())
	rt.queue_free()
	sv.queue_free()
	await frames(3)


## A child process on the phone renderer must not offer the option.
func _phone() -> void:
	var out: Array = []
	var project := ProjectSettings.globalize_path("res://").trim_suffix("/")
	OS.execute(OS.get_executable_path(), ["--path", project, "--rendering-method", "gl_compatibility",
			"--script", "res://games/unleashed/tests/rt_test.gd", "--", "child=phone"], out, true)
	var text := String(out[0]) if out.size() > 0 else ""
	var line := ""
	for l in text.split("\n"):
		if l.begins_with("RT CHILD"):
			line = l
	print("phone renderer: " + line)
	ok(line.contains("renderer=gl_compatibility"), "the child did not run on the phone renderer")
	ok(line.contains("supported=false"), "offered on the phone renderer")
	ok(line.contains("phone renderer"), "why_not() does not say why in plain words on the phone renderer")


## A child process enables, draws, disables and quits; the engine reports
## leaked RIDs at exit, and there must be none.
func _leak() -> void:
	var out: Array = []
	var project := ProjectSettings.globalize_path("res://").trim_suffix("/")
	var code := OS.execute(OS.get_executable_path(), ["--path", project, "--script",
			"res://games/unleashed/tests/rt_test.gd", "--", "child=leak"], out, true)
	var text := String(out[0]) if out.size() > 0 else ""
	var leaks: PackedStringArray = []
	var done := false
	for l in text.split("\n"):
		if l.contains("leaked") or l.contains("Leaked"):
			leaks.append(l.strip_edges())
		if l.begins_with("RT CHILD leak done"):
			done = true
			print(l)
	print("exit after enable and disable: %d leak lines" % leaks.size())
	for l in leaks.slice(0, 5):
		print("  " + l)
	ok(done and code == 0, "the leak child did not finish")
	ok(leaks.is_empty(), "the engine reported leaks at exit: " + (leaks[0] if not leaks.is_empty() else ""))


func _leak_child() -> void:
	var m := _mirror_scene()
	var world: Node3D = m["world"]
	var car := CarLook.make("blade", "near", "high")
	world.add_child(car)
	await frames(3)
	var rt := RtReflections.new()
	world.add_child(rt)
	rt.enable(m["cam"], world, [car], true)
	var t0 := Time.get_ticks_msec()
	while not rt.is_ready() and Time.get_ticks_msec() - t0 < 60000:
		await process_frame
	await frames(20)
	var held := Effect.live_rids()
	rt.disable()
	await frames(5)
	print("RT CHILD leak done: ready %s, RIDs while on %d, after disable %d" % [rt.stats.get("state", ""), held, Effect.live_rids()])
	rt.free()
	(m["sv"] as Node).queue_free()
	car.queue_free()
	await frames(3)
	quit(0)


# --- 4. Saltline at 1080p with 12 cars ----------------------------------------

func _saltline_time() -> void:
	var sv := SubViewport.new()
	sv.size = Vector2i(1920, 1080)
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	sv.msaa_3d = Viewport.MSAA_4X
	root.add_child(sv)
	var world := Node3D.new()
	sv.add_child(world)
	var track := (load(TRACK) as PackedScene).instantiate() as Node3D
	world.add_child(track)
	world.add_child(PlaceScript.make_lighting("high"))
	var cam := Camera3D.new()
	cam.far = 12000.0
	world.add_child(cam)
	cam.current = true
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TRACK_JSON))
	var centre: Array = data["centre"]
	var cars: Array = []
	var start := 830
	for k in 12:
		var car := CarLook.make("blade", "camera" if k == 0 else "near", "high")
		var c: Array = centre[(start - k * 6 + centre.size()) % centre.size()]
		var c2: Array = centre[(start - k * 6 + 1 + centre.size()) % centre.size()]
		var p := Vector3(c[0], c[1], c[2])
		var fwd := (Vector3(c2[0], c2[1], c2[2]) - p).normalized()
		var side := Vector3.UP.cross(fwd).normalized() * (-2.0 if k % 2 == 0 else 2.5)
		car.transform = Transform3D(Basis.looking_at(fwd, Vector3.UP), p + side + Vector3(0, 0.02, 0))
		world.add_child(car)
		cars.append(car)
	var c0 := cars[0] as Node3D
	var f0 := -c0.transform.basis.z
	var eye := c0.position - f0 * 6.5 + Vector3(0, 1.7, 0)
	cam.transform = Transform3D(Basis.looking_at(c0.position + f0 * 8.0 + Vector3(0, 0.8, 0) - eye, Vector3.UP), eye)
	await frames(5)
	var rt := RtReflections.new()
	world.add_child(rt)
	var t0 := Time.get_ticks_msec()
	rt.enable(cam, track, cars, true)
	while not rt.is_ready() and Time.get_ticks_msec() - t0 < 120000:
		await process_frame
	ok(rt.is_ready(), "Saltline's hierarchy was not ready in 120 s")
	var st: Dictionary = rt.stats
	print("Saltline: %d triangles (%d moving meshes left out), gathered in %.0f ms on the main thread, built in %.0f ms on a worker; %d nodes; car model %d triangles; GPU memory for the hierarchy %.1f MB" % [
			st.get("triangles", 0), st.get("moved_meshes", 0), st.get("gather_ms", 0.0), st.get("build_ms", 0.0), st.get("nodes", 0),
			st.get("car_triangles", 0), float(st.get("gpu_bytes", 0)) / 1048576.0])
	await frames(30)
	var g: Array[float] = []
	var t: Array[float] = []
	for k in 120:
		await process_frame
		if rt.pass_ms() > 0.0:
			g.append(rt.pass_ms())
			t.append(rt.trace_ms())
	g.sort()
	t.sort()
	ok(g.size() > 60, "the pass time was not measured")
	if g.size() > 0:
		print("RT TIME Saltline 1080p, 12 cars, half resolution rays, chase view: pass %.2f ms median (%.2f to %.2f), trace %.2f ms median; the Mac is shared with other builders" % [
				g[g.size() / 2], g[0], g[g.size() - 1], t[t.size() / 2]])
	ok(st.get("car_models", 0) == 1, "12 cars of one model should share one car hierarchy")
	rt.disable()
	rt.queue_free()
	sv.queue_free()
	await frames(3)
