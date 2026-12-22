extends SceneTree
## Crash captures and the graphics card cost of dents (S7). Needs a window:
##   godot --resolution 1280x720 --path <project> --script res://games/unleashed/crash/crash_capture.gd -- --out <folder>
## A real race on Saltline at High (the player in Tempest, drawn as gen_wedge)
## with a parked Skiff (hover) on the road. Every hit is real physics: the
## cars' own contacts reach the damage through the bus.
##   light_hit.png      a 7 m/s nudge into the Skiff: scuffs, a shallow dent, sparks
##   wreck_replay.png   a 32 m/s hit: mid wreck replay (slow motion, orbit camera)
##   takedown_inset.png a 20 m/s side hit on the Skiff and the takedown inset
## Then it measures the frame's graphics card time with six dents and with none.

const Race := preload("res://games/unleashed/race/race.gd")
const Manager := preload("res://games/unleashed/race/race_manager.gd")
const HoverKit := preload("res://games/unleashed/hover/hover_kit.gd")
const CarDamage := preload("res://games/unleashed/damage/car_damage.gd")
const Director := preload("res://games/unleashed/crash/crash_director.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const DamageShader := preload("res://games/unleashed/damage/damage_shader.gd")
const Recorder := preload("res://games/unleashed/recorder/recorder.gd")
const RaceCar := preload("res://games/unleashed/race/race_car.gd")

var out_dir := ""
var race: Node
var m: Node
var track: Node3D
var me: RigidBody3D
var skiff: RigidBody3D
var dmg_me: Node
var dmg_skiff: Node
var director: Node
var report: Array = []
var base_s := 0.0
var cam: Camera3D
var rec: Node


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--out")
	out_dir = args[i + 1] if i >= 0 and i + 1 < args.size() else ProjectSettings.globalize_path("res://build-crash")
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _frames(n: int) -> void:
	for k in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(out_dir.path_join(name))
	report.append("saved " + name)


func _run() -> void:
	race = Race.start({"mode": "circuit", "laps": 3, "track": "saltline", "intro": false, "slow_motion": false, "tier": "high",
			"slots": [{"id": "player", "kind": "human", "device": "keys_left", "car": "tempest", "name": "You"}]})
	root.add_child(race)
	m = race.get("manager")
	var t0 := Time.get_ticks_msec()
	while str(m.get("state")) != Manager.RACING and Time.get_ticks_msec() - t0 < 90000:
		await process_frame
	track = m.get("track")
	me = (m.get("player")).node as RigidBody3D
	# the race rules stay out of the staged crashes (no shortcut resets, no recovery)
	m.set_process(false)
	m.set_physics_process(false)
	cam = race.get("camera") as Camera3D
	base_s = float((m.get("player")).s) + 40.0
	me.set("input_enabled", false)
	skiff = HoverKit.make_car("hover")
	skiff.set("look_id", "skiff")
	skiff.set("look_tier", "high")
	skiff.set("car_id", "skiffy")
	skiff.set("input_enabled", false)
	track.get_parent().add_child(skiff)
	await _frames(5)
	if OS.get_cmdline_user_args().has("--compare"):
		await _compare_shot("attach_before.png")
	dmg_me = CarDamage.new()
	dmg_me.set("cut_async", false)
	dmg_me.set("tier", "high")
	me.add_child(dmg_me)
	dmg_skiff = CarDamage.new()
	dmg_skiff.set("cut_async", false)
	dmg_skiff.set("tier", "high")
	skiff.add_child(dmg_skiff)
	# the race recorder (windowed runs attach it), with the Skiff on its list
	rec = race.get_node_or_null("Recorder")
	if rec == null:
		rec = Recorder.attach(race, {"force": true})
	(m.get("cars") as Array).append(RaceCar.new("skiffy", "Skiff", skiff))
	var cfg := {"player": str(me.get("car_id")), "crash_camera": "full", "reduce_motion": false, "tier": "high", "camera": cam,
			"recorder": rec, "track": track}
	# the race's own director when race.gd has it wired (crash/WIRING.md), else one of our own
	director = race.get("crash") if "crash" in race else null
	if director != null and is_instance_valid(director):
		director.set("config", cfg)
	else:
		director = Director.new(cfg)
		race.add_child(director)
	await _frames(10)
	if OS.get_cmdline_user_args().has("--compare"):
		await _compare_shot("attach_after.png")
		await _frames(30)
		dmg_me.call("hit_local", Vector3(0, 0.4, -2.3), 14.0, Vector3(0, 0, 1))
		await _frames(5)
		for mi: Node in me.get_node("Body").find_children("*", "MeshInstance3D", true, false):
			var mm := mi as MeshInstance3D
			for si in mm.mesh.get_surface_count():
				var mat := mm.get_active_material(si)
				var tag := "PATCHED" if mat is ShaderMaterial and (mat as ShaderMaterial).shader.code.find("S7 damage") >= 0 else "PLAIN"
				if mat is ShaderMaterial:
					tag += " n=" + str((mat as ShaderMaterial).get_shader_parameter("dmg_dent_count")) + " inmats=" + str((dmg_me.get("_mats") as Array).has(mat))
				print("SURF ", mm.name, " ", si, " ", tag, " ", mat.resource_name if mat else "null", " ", mm.mesh.surface_get_name(si) if mm.mesh is ArrayMesh else "")
		quit(0)
		return
	await _light_hit()
	await _wreck()
	await _takedown()
	await _photo_finish()
	await _gpu_cost()
	for l: String in report:
		print("crash_capture: ", l)
	print("CRASHCAP DONE")
	quit(0)


## The car's place and heading, level (a camera framed on it never rolls with it).
func _level(n: Node3D) -> Transform3D:
	var f := -n.global_transform.basis.z
	f.y = 0.0
	return Transform3D(Basis(Vector3.UP, atan2(-f.x, -f.z)), n.global_position)


func _compare_shot(name: String) -> void:
	cam.set_process(false)
	cam.set_physics_process(false)
	var xf := me.global_transform
	cam.global_position = xf * Vector3(2.4, 1.6, 1.2)
	cam.look_at(xf * Vector3(0.0, 0.8, -0.6), Vector3.UP)
	await _frames(3)
	await _shot(name)
	cam.set_process(true)
	cam.set_physics_process(true)


func _pose(s: float, lateral: float = 0.0) -> Transform3D:
	var t: Vector3 = track.call("tangent_at", s)
	t.y = 0.0
	t = t.normalized()
	var left := Vector3.UP.cross(t).normalized()
	var p: Vector3 = track.call("point_at", s) + left * lateral
	p.y = float(track.call("surface_height", p)) + 0.75
	var z := -t
	var x := Vector3.UP.cross(z).normalized()
	return Transform3D(Basis(x, Vector3.UP, z), p)


## Drives the player into the parked Skiff at a speed; returns when they touched.
func _ram(s: float, gap: float, speed: float, lateral_me: float, lateral_skiff: float, skiff_turn: float = 0.0, yaw: float = 0.0) -> void:
	Events.bus().respawned.emit(str(me.get("car_id")))
	Events.bus().respawned.emit("skiffy")
	var p0 := _pose(s, lateral_me)
	me.call("place", p0)
	# the Skiff straight ahead of the player (the road may bend), lateral_skiff to the right
	var fwd := -p0.basis.z
	var right := p0.basis.x
	var at := p0.origin + fwd * gap + right * lateral_skiff
	at.y = float(track.call("surface_height", at)) + 0.75
	var p1 := Transform3D(p0.basis * Basis(Vector3.UP, skiff_turn), at)
	skiff.call("place", p1)
	await _frames(20)
	# yaw: the car arrives sliding (its nose turned off its line of travel)
	me.call("place", Transform3D(p0.basis * Basis(Vector3.UP, yaw), p0.origin))
	var hits0: int = (dmg_me.get("model")).hits
	report.append("ram at s %.0f: me %s skiff %s gap %.1f m" % [s, str(me.global_position.snapped(Vector3.ONE * 0.1)),
			str(skiff.global_position.snapped(Vector3.ONE * 0.1)), me.global_position.distance_to(skiff.global_position)])
	var t := 0
	while (dmg_me.get("model")).hits == hits0 and t < 400:
		me.linear_velocity = -p0.basis.z * speed
		if yaw != 0.0:
			me.angular_velocity = Vector3.ZERO
		me.call("apply_input", {"throttle": 0.0})
		await physics_frame
		t += 1


## A side swipe at 13 m/s: the right front corner scrapes the Skiff's flank.
func _light_hit() -> void:
	await _ram(base_s, 9.0, 13.0, 0.0, 1.45)
	for k in 8:
		me.linear_velocity = -me.global_transform.basis.z * 9.0
		await physics_frame
	await _frames(6)
	cam.set_process(false)
	cam.set_physics_process(false)
	var xf := _level(me)
	var fov0 := cam.fov
	# framed on the dent itself, along its outward side: first at racing distance
	# (8 m), then close (3 m)
	var mdl0: Object = dmg_me.get("model")
	var dw: Dictionary = mdl0.dents[mdl0.dents.size() - 1]
	var look_n := me.get_node("Body") as Node3D
	var dp: Vector3 = look_n.global_transform * (dw["point"] as Vector3)
	var out: Vector3 = -(look_n.global_transform.basis * (dw["dir"] as Vector3))
	out.y = 0.0
	out = out.normalized()
	var back := -(-xf.basis.z)
	cam.global_position = dp + out * 6.5 + back * 4.0 + Vector3.UP * 2.0
	cam.look_at(dp, Vector3.UP)
	await _frames(2)
	await _shot("light_hit_race.png")
	cam.fov = 40.0
	cam.global_position = dp + out * 2.6 + back * 0.8 + Vector3.UP * 0.55
	cam.look_at(dp, Vector3.UP)
	await _frames(2)
	await _shot("light_hit.png")
	var mdl: Object = dmg_me.get("model")
	report.append("light hit: stage %d, dents %s, paint transfer %s" % [mdl.stage, str(mdl.dents.map(func(d: Dictionary) -> String: return "%.3f m" % float(d["depth"]))),
			str(mdl.dents.map(func(d: Dictionary) -> String: return str(d.get("transfer", Color(0, 0, 0, 0)))))])
	cam.fov = fov0
	cam.set_process(true)
	cam.set_physics_process(true)


func _wreck() -> void:
	me.set("impact_wrecks", true)
	var started := [false]
	director.connect("scene_started", func(_n: String) -> void: started[0] = true, CONNECT_ONE_SHOT)
	# arriving sideways, smoking its tyres
	await _ram(base_s + 120.0, 40.0, 32.0, 0.0, 0.0, 0.0, 0.45)
	var t := 0
	while not started[0] and t < 60:
		await process_frame
		t += 1
	# six frames over the replay and the hit, in real seconds from the start;
	# the graphics card time of every frame of the scene is summed
	var vp := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var marks := [0.1, 0.7, 1.3, 1.85, 2.25, 2.9]
	var shots: Array[Image] = []
	var gpu := 0.0
	var gpu_n := 0
	var t0 := Time.get_ticks_msec()
	var scenes := {}
	while shots.size() < marks.size() and Time.get_ticks_msec() - t0 < 6000:
		await process_frame
		scenes[str(director.get("scene"))] = true
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		gpu_n += 1
		if float(Time.get_ticks_msec() - t0) / 1000.0 >= marks[shots.size()]:
			await RenderingServer.frame_post_draw
			var img := root.get_texture().get_image()
			shots.append(img)
			if shots.size() == 3:
				img.save_png(out_dir.path_join("wreck_replay.png"))
			if shots.size() == 6:
				img.save_png(out_dir.path_join("wreck_hit.png"))
	_strip(shots, "replay_strip.png")
	report.append("replay: scenes %s, %d frames, graphics card %.2f ms a frame in the scene, director CPU %.1f us a replayed frame, recorder %.1f us a physics frame, ring %d bytes" % [
			str(scenes.keys()), gpu_n, gpu / maxf(gpu_n, 1), float(director.get("replay_usec")) / maxf(float(director.get("replay_frames")), 1.0),
			float(rec.get("cost_usec")) / maxf(float(rec.get("frames")), 1.0) if rec != null else 0.0, int(rec.call("ring_bytes")) if rec != null else 0])
	var mdl: Object = dmg_me.get("model")
	report.append("wreck: scene started %s, time scale %.2f, stage %d, parts off %s, skiff parts off %s" % [str(started[0]),
			Engine.time_scale, mdl.stage, str(mdl.gone), str((dmg_skiff.get("model")).gone)])
	while str(director.get("scene")) != "":
		await process_frame
	report.append("after the wreck the time scale is %.2f" % Engine.time_scale)
	pass
	me.set("impact_wrecks", false)


## Six frames side by side, three over three, at half size.
func _strip(shots: Array[Image], name: String) -> void:
	if shots.is_empty():
		return
	var w := shots[0].get_width() / 2
	var h := shots[0].get_height() / 2
	var out := Image.create(w * 3, h * 2, false, Image.FORMAT_RGBA8)
	for i in shots.size():
		var im := shots[i].duplicate() as Image
		im.convert(Image.FORMAT_RGBA8)
		im.resize(w, h, Image.INTERPOLATE_BILINEAR)
		out.blit_rect(im, Rect2i(0, 0, w, h), Vector2i((i % 3) * w, (i / 3) * h))
	out.save_png(out_dir.path_join(name))
	report.append("saved " + name)


## Side by side across the line, 0.12 s apart: the photo finish.
func _photo_finish() -> void:
	Events.bus().respawned.emit(str(me.get("car_id")))
	Events.bus().respawned.emit("skiffy")
	var p0 := _pose(base_s + 330.0, 0.0)
	var right := p0.basis.x
	var fwd := -p0.basis.z
	me.call("place", Transform3D(p0.basis, p0.origin - right * 1.7))
	var sp := p0.origin + right * 1.7 + fwd * 1.2
	sp.y = float(track.call("surface_height", sp)) + 0.75
	skiff.call("place", Transform3D(p0.basis, sp))
	await _frames(10)
	var t0 := Time.get_ticks_msec()
	var sent := 0
	while Time.get_ticks_msec() - t0 < 1500:
		me.linear_velocity = fwd * 38.0
		skiff.linear_velocity = fwd * 38.0
		me.call("apply_input", {"throttle": 1.0})
		var el := Time.get_ticks_msec() - t0
		if sent == 0 and el > 400:
			Events.bus().finished.emit("skiffy", 1, 100.00)
			Events.bus().finished.emit(str(me.get("car_id")), 2, 100.12)
			sent = 1
		if sent == 1 and el > 750:
			await _shot("photo_finish.png")
			report.append("photo finish: scene %s, time scale %.2f" % [str(director.get("scene")), Engine.time_scale])
			sent = 2
		await physics_frame
	while str(director.get("scene")) != "":
		await process_frame
	report.append("after the photo finish the time scale is %.2f" % Engine.time_scale)


func _takedown() -> void:
	# the Skiff side on across the road, the player into its flank
	await _ram(base_s + 240.0, 14.0, 26.0, 0.0, 1.35, PI * 0.5)
	Events.bus().takedown.emit(str(me.get("car_id")), "skiffy", "contact")
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 600:
		me.call("apply_input", {"throttle": 0.4})
		await process_frame
	await _shot("takedown_inset.png")
	# the torn front where the bumper came off, the dust still hanging, from the front quarter
	# (if the flank hit took nothing off the player's car, the same hit path is called
	# directly with a 26 m/s nose hit, the strength of the wreck above)
	if ((dmg_me.get("model")).gone as Array).is_empty():
		dmg_me.call("hit_local", Vector3(0, 0.5, -2.4), 26.0, Vector3(0, 0, 1), Color(0.88, 0.89, 0.9, 0.9))
	var t1 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t1 < 2500:
		me.call("apply_input", {"brake": 1.0})
		await process_frame
	cam.set_process(false)
	cam.set_physics_process(false)
	var xf := _level(me)
	var nose := xf * Vector3(0.0, 0.45, -2.0)
	cam.global_position = xf * Vector3(-2.2, 1.15, -5.6)
	cam.look_at(nose, Vector3.UP)
	await _frames(2)
	await _shot("torn_edge.png")
	report.append("torn edge: my parts off %s" % str((dmg_me.get("model")).gone))
	cam.set_process(true)
	cam.set_physics_process(true)
	report.append("takedown: inset %s, skiff stage %d, parts off %s" % [str(director.get("inset_on")),
			(dmg_skiff.get("model")).stage, str((dmg_skiff.get("model")).gone)])
	await _frames(120)


## The frame's graphics card time with the player's car filling the view:
## six deep dents against none (same camera, same frame content otherwise).
func _gpu_cost() -> void:
	Events.bus().respawned.emit(str(me.get("car_id")))
	me.call("place", _pose(base_s + 360.0, 0.0))
	skiff.call("place", _pose(base_s + 400.0, 0.0))
	await _frames(30)
	cam.set_process(false)
	cam.set_physics_process(false)
	cam.global_position = me.global_transform * Vector3(-3.0, 1.4, -3.5)
	cam.look_at(me.global_position, Vector3.UP)
	var vp := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var none := await _measure(vp)
	await _shot("dents_none.png")
	for p: Vector3 in [Vector3(0, 0.5, -2.2), Vector3(0.9, 0.6, -1.0), Vector3(-0.9, 0.6, -1.0), Vector3(0.9, 0.6, 1.0), Vector3(-0.9, 0.6, 1.0), Vector3(0, 0.6, 2.1)]:
		var mdl: Object = dmg_me.get("model")
		mdl.call("_add_dent", p, (Vector3(0, 0.6, 0) - p).normalized(), 0.6, 0.12)
	dmg_me.call("_apply_model")
	var six := await _measure(vp)
	await _shot("dents_six.png")
	report.append("graphics card frame time: no dents %.3f ms, six dents %.3f ms (difference %.3f ms; desktop, 1280x720, the car filling a third of the view)" % [none, six, six - none])
	report.append("damage CPU per frame at rest: %.1f us" % float(dmg_me.get("cpu_usec_avg")))


func _measure(vp: RID) -> float:
	await _frames(20)
	var total := 0.0
	var n := 0
	for k in 90:
		await process_frame
		total += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		n += 1
	return total / maxf(n, 1)
