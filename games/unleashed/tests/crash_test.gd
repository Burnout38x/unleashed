extends SceneTree
## Headless crash and damage test (S7). Final line:  CRASH PASS <n> checks   or   CRASH FAIL <reason>
## Run: godot --headless --path <project> --script res://games/unleashed/tests/crash_test.gd
## Checks: the panels are cut from a generated car (gen_wedge) and a hover car
## (skiff) without losing a triangle; a known impact gives known damage on
## both; dents follow the hit point and strength; the damage materials carry
## the dent block; loose parts never go over the tier cap; effects are sized by
## tier and halved for other cars; repair on respawn; the time scale returns
## to 1 after every scene, on skip and on exit; any press skips; the inset's
## rate limits; reduce motion. Second pass: a light hit dents at least 3 cm and
## leaves the other car's paint; lamps carry the dent block through light state
## changes; torn rims and dark insides on lost panels; a hover car taken down
## loses a pod; tyre smoke on wheeled cars; smoke lit by the place's sun, churning
## and hanging. Prints the CPU cost it measures and the effect counts per tier.

const CarScript := preload("res://games/unleashed/scripts/car.gd")
const HoverKit := preload("res://games/unleashed/hover/hover_kit.gd")
const CarDamage := preload("res://games/unleashed/damage/car_damage.gd")
const DamageModel := preload("res://games/unleashed/damage/damage_model.gd")
const DamageShader := preload("res://games/unleashed/damage/damage_shader.gd")
const MeshSplit := preload("res://games/unleashed/damage/mesh_split.gd")
const LoosePool := preload("res://games/unleashed/damage/loose_pool.gd")
const CrashFx := preload("res://games/unleashed/fx/crash_fx.gd")
const Director := preload("res://games/unleashed/crash/crash_director.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const CarLook := preload("res://games/unleashed/cars/car_look.gd")
const TyreSmokeScript := preload("res://games/unleashed/fx/tyre_smoke.gd")

var checks := 0
var failed := ""
var world: Node3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	world = Node3D.new()
	root.add_child(world)
	_ground()
	await _shader_code()
	await _known_damage()
	await _cap()
	_fx_counts()
	await _director()
	Engine.time_scale = 1.0
	LoosePool.clear()
	world.queue_free()
	await process_frame
	if failed.is_empty():
		print("CRASH PASS %d checks" % checks)
		quit(0)
	else:
		print("CRASH FAIL " + failed)
		quit(1)


func ok(cond: bool, what: String) -> bool:
	if cond:
		checks += 1
	elif failed.is_empty():
		failed = what
	return cond


func _ground() -> void:
	var g := StaticBody3D.new()
	g.collision_layer = 1
	var s := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(200, 1, 200)
	s.shape = b
	s.position = Vector3(0, -0.5, 0)
	g.add_child(s)
	world.add_child(g)


func _car(look_id: String, id: String, hover: bool, at: Vector3) -> RigidBody3D:
	var car: RigidBody3D = HoverKit.make_car("hover" if hover else "wheels")
	car.set("look_id", look_id)
	car.set("look_tier", "high")
	car.set("car_id", id)
	car.set("input_enabled", false)
	world.add_child(car)
	car.global_position = at + Vector3(0, 0.6, 0)
	return car


func _damage(car: Node, tier: String = "high") -> Node:
	var d: Node = CarDamage.new()
	d.name = "Damage"
	d.set("tier", tier)
	d.set("cut_async", false)
	car.add_child(d)
	return d


func _tris(m: Mesh) -> int:
	var n := 0
	for s in m.get_surface_count():
		var a := m.surface_get_arrays(s)
		var idx: Variant = a[Mesh.ARRAY_INDEX]
		n += (idx as PackedInt32Array).size() / 3 if idx != null else (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return n


func _shader_code() -> void:
	var paint := load("res://games/unleashed/materials/car/car_paint.gdshader") as Shader
	var glass := load("res://games/unleashed/materials/car/glass.gdshader") as Shader
	var pc := DamageShader.patch_code(paint.code, "paint")
	var gc := DamageShader.patch_code(glass.code, "glass")
	ok(pc.find("dmg_vertex(VERTEX, NORMAL, dmg_l") > 0 and pc.find("dmg_scratches") > 0, "paint shader takes the dent and scuff block")
	ok(gc.find("dmg_crack_amount > 0.001") > 0, "glass shader takes the crack block")
	ok(pc.count("{") == pc.count("}") and gc.count("{") == gc.count("}"), "patched shaders keep their braces balanced")
	ok(DamageShader.patch_code(pc, "paint") == pc, "patching twice changes nothing")
	await process_frame


func _known_damage() -> void:
	var wedge := _car("gen_wedge", "player", false, Vector3(0, 0, 0))
	var skiff := _car("skiff", "skiffy", true, Vector3(8, 0, 0))
	await physics_frame
	await process_frame
	# the panel cut keeps every triangle
	var body := wedge.get_node("Body").find_child("body", true, false) as MeshInstance3D
	ok(body != null, "gen_wedge has a body mesh")
	var before := _tris(body.mesh)
	var t0 := Time.get_ticks_usec()
	var dw := _damage(wedge)
	var split_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var ds := _damage(skiff)
	await process_frame
	var after := _tris(body.mesh)
	for k: String in dw.get("parts"):
		var mi: MeshInstance3D = dw.get("parts")[k]["node"]
		if mi.get_parent() == body:
			after += _tris(mi.mesh)
	ok(after == before, "cutting the panels keeps every triangle (%d vs %d)" % [after, before])
	var wparts: Dictionary = dw.get("parts")
	ok(wparts.has("bumper_front") and wparts.has("bumper_rear") and wparts.has("bonnet"), "gen_wedge panels found: %s" % str(wparts.keys()))
	ok(wparts.has("cover_fl") and wparts.has("cover_rr"), "gen_wedge wheel covers found")
	var sparts: Dictionary = ds.get("parts")
	ok(sparts.has("pod_fl") and sparts.has("pod_rr"), "skiff pod shrouds found: %s" % str(sparts.keys()))
	ok(int(dw.get("patched")) > 0 and int(ds.get("patched")) > 0, "damage materials on both cars (%d, %d)" % [int(dw.get("patched")), int(ds.get("patched"))])
	var paint_patched := false
	for m: ShaderMaterial in dw.call("damage_materials"):
		if m.shader.code.find("dmg_scratches(") > 0 and m.shader.code.find("paint_colour") > 0:
			paint_patched = true
	ok(paint_patched, "the car paint is a damage copy")
	# a light hit: scuff only
	var r1: Dictionary = dw.call("hit_local", Vector3(0.9, 0.55, 0.2), 3.0, Vector3(-1, 0, 0))
	ok(int(r1["stage"]) == 1 and float((r1["dent"] as Dictionary)["depth"]) == 0.0, "a 3 m/s side touch scuffs without a dent")
	ok(int(wedge.get("damage_stage")) == 1, "the car's damage_stage follows")
	# a medium nose hit: known dent depth at the hit
	var r2: Dictionary = dw.call("hit_local", Vector3(0, 0.5, -2.4), 9.0, Vector3(0, 0, 1))
	var expect := DamageModel.DEPTH_START + (9.0 - DamageModel.DENT_FROM) * DamageModel.DEPTH_PER_MS
	ok(absf(float((r2["dent"] as Dictionary)["depth"]) - expect) < 0.0001 and int(r2["stage"]) == 2, "a 9 m/s nose hit dents %.4f m" % expect)
	ok((r2["parts"] as Array).is_empty(), "a 9 m/s hit takes no part off")
	var dpt: Vector3 = (r2["dent"] as Dictionary)["point"]
	ok(dpt.z < -1.9 and absf(dpt.x) < 0.2, "the dent sits at the nose where it was hit (%s)" % str(dpt))
	ok(float((r2["dent"] as Dictionary)["radius"]) < float(DamageModel.RADIUS_MIN + 26.0 * DamageModel.RADIUS_PER_MS), "a lighter hit makes a smaller dent")
	var r4: Dictionary = dw.call("hit_local", Vector3(0.9, 0.55, 1.0), 5.0, Vector3(-1, 0, 0))
	ok(float((r4["dent"] as Dictionary)["depth"]) >= 0.03, "a light 5 m/s hit leaves a dent of at least 3 cm (reads at racing distance)")
	# the light bar and lamps are damage copies too, and stay so when the light states change
	var lamp_copies := 0
	for m: ShaderMaterial in dw.call("damage_materials"):
		if m.shader.code.find("dmg_crush_of") > 0 and m.shader.code.find("EMISSION *= 1.0 - dmg_crush") > 0:
			lamp_copies += 1
	ok(lamp_copies >= 2, "lamps carry the dent block and go out where crushed (%d lamp materials)" % lamp_copies)
	CarLook.set_lights(wedge.get_node("Body"), {"brake": true, "lights_on": true})
	await process_frame
	var plain := 0
	var driver_plain := 0
	for mi: Node in wedge.get_node("Body").find_children("*", "MeshInstance3D", true, false):
		var mesh_i := mi as MeshInstance3D
		if not mesh_i.visible or mesh_i.mesh == null or String(mesh_i.name).begins_with("Edge_"):
			continue
		# The driver (driver/driver.gd, a child of the look) is a separate rig: it does not dent with the body.
		var driver_node: Node = wedge.get_node("Body").get_node_or_null("Driver")
		if driver_node != null and driver_node.is_ancestor_of(mesh_i):
			for si_d in mesh_i.mesh.get_surface_count():
				var mat_d := mesh_i.get_active_material(si_d)
				if not (mat_d is ShaderMaterial and (mat_d as ShaderMaterial).shader.code.find(DamageShader.MARK) >= 0):
					driver_plain += 1
			continue
		for si in mesh_i.mesh.get_surface_count():
			var mat := mesh_i.get_active_material(si)
			if not (mat is ShaderMaterial and (mat as ShaderMaterial).shader.code.find(DamageShader.MARK) >= 0):
				plain += 1
	ok(plain == 0, "after a light state change every surface still has its damage copy (%d plain)" % plain)
	ok(wedge.get_node("Body").get_node_or_null("Driver") == null or driver_plain > 0, "the driver's surfaces are the only ones without a damage copy (it does not dent)")
	# paint transfer from the car that hit it
	var rt: Dictionary = dw.call("hit_world", wedge.global_transform * Vector3(-0.95, 0.5, 1.4), 6.0, Color(0.1, 0.3, 0.9, 0.9))
	ok(((rt["dent"] as Dictionary).get("transfer", Color()) as Color).b > 0.8, "the other car's paint is left in the scrape")
	# a heavy nose hit: the front bumper comes off
	LoosePool.clear()
	var r3: Dictionary = dw.call("hit_local", Vector3(0, 0.5, -2.4), 26.0, Vector3(0, 0, 1))
	ok("bumper_front" in (r3["parts"] as Array) and int(r3["stage"]) == 3, "a 26 m/s nose hit takes the front bumper off: %s" % str(r3["parts"]))
	ok(LoosePool.active() == (r3["parts"] as Array).size(), "each lost part is one pooled body")
	ok(not (wparts["bumper_front"]["node"] as Node).get_parent() == body, "the bumper left the body")
	var edges: Array = wparts["bumper_front"].get("edges", [])
	var edge_tris := 0
	if edges.size() == 2:
		edge_tris = _tris((edges[0] as MeshInstance3D).mesh)
	ok(edges.size() == 2 and (edges[0] as Node3D).visible and (edges[1] as Node3D).visible and edge_tris > 20, "the torn rim shows on the piece and round the hole (%d triangles)" % edge_tris)
	ok((wparts["bumper_front"]["node"] as GeometryInstance3D).material_overlay != null, "the piece shows its dark inside")
	var piece_cost := 0
	for k: String in wparts:
		if wparts[k].has("edges"):
			piece_cost = maxi(piece_cost, _tris(((wparts[k]["edges"] as Array)[0] as MeshInstance3D).mesh))
	print("crash_test: torn rim up to %d triangles per lost part, 2 draw calls (hidden until the part comes off); inner overlay +1 pass of the piece, +1 of the body at High and up" % piece_cost)
	# the same impacts on a fresh model give the same damage
	var m1 := DamageModel.new()
	var m2 := DamageModel.new()
	var panels := {"bumper_front": AABB(Vector3(-1, 0, -2.1), Vector3(2, 0.4, 0.35))}
	for m: DamageModel in [m1, m2]:
		m.hit(Vector3(0.3, 0.4, -2.1), Vector3(0, 0, 1), 12.0, panels)
		m.hit(Vector3(0.2, 0.45, -2.1), Vector3(0, 0, 1), 15.0, panels)
	ok(str(m1.dents) == str(m2.dents) and m1.gone == m2.gone and m1.stage == m2.stage, "known impacts give known damage")
	# hover: a hit at the front left pod takes its shroud
	var rs: Dictionary = ds.call("hit_local", Vector3(-0.85, 0.7, -1.45), 20.0, Vector3(1, 0, 0.3))
	ok("pod_fl" in (rs["parts"] as Array), "a 20 m/s hit at a hover pod takes its shroud: %s" % str(rs["parts"]))
	ok(int(skiff.get("damage_stage")) == 3, "skiff damage_stage 3")
	# a hover car taken down loses a pod even from a glancing hit
	var skiff2 := _car("skiff", "skiff2", true, Vector3(16, 0, 0))
	await physics_frame
	var ds2 := _damage(skiff2)
	await process_frame
	ds2.call("hit_local", Vector3(0.9, 0.7, 0.3), 8.0, Vector3(-1, 0, 0))
	Events.bus().takedown.emit("player", "skiff2", "contact")
	var pods_gone := ((ds2.get("model") as DamageModel).gone as Array).filter(func(g: String) -> bool: return g.begins_with("pod_"))
	ok(pods_gone.size() == 1, "a hover car taken down loses a pod (%s)" % str(pods_gone))
	ok(wedge.get_node_or_null("TyreSmoke") != null and skiff.get_node_or_null("TyreSmoke") == null, "tyre smoke on wheeled cars only")
	skiff2.queue_free()
	# the bus: a contact reaches the car's damage
	var hits0: int = (dw.get("model") as DamageModel).hits
	Events.bus().contact.emit("player", "wall", 7.0, wedge.global_position + wedge.global_transform.basis * Vector3(0.95, 0.5, 1.2))
	ok((dw.get("model") as DamageModel).hits == hits0 + 1, "a contact on the bus damages the car")
	# glass cracks from a hard hit near the windscreen
	dw.call("hit_local", Vector3(0, 0.95, -0.9), 16.0, Vector3(0, -0.3, 1))
	ok(not (dw.get("model") as DamageModel).crack.is_empty(), "a hard hit near the windscreen cracks it")
	# the uniforms follow the car
	await process_frame
	var any: ShaderMaterial = (dw.call("damage_materials") as Array)[0]
	ok(int(any.get_shader_parameter("dmg_dent_count")) == mini((dw.get("model") as DamageModel).dents.size(), DamageShader.MAX_DENTS), "dents reach the graphics card")
	# repair on respawn
	Events.bus().respawned.emit("player")
	await process_frame
	ok(int(wedge.get("damage_stage")) == 0 and (dw.get("model") as DamageModel).dents.is_empty(), "respawn repairs the car")
	var back := 0
	for k: String in wparts:
		var n: Node = wparts[k]["node"]
		if n.get_parent() != null and n.get_parent().get_parent() != null and (n as Node3D).visible and not (n.get_parent() is RigidBody3D):
			back += 1
	ok(back == wparts.size(), "every panel is back on after the repair (%d of %d)" % [back, wparts.size()])
	# a panel whose flying piece is already gone (it frees itself after a few seconds) still comes back,
	# and the repair runs to its end: the damaged top speed is lifted
	LoosePool.clear()
	await process_frame
	var lost: String = wparts.keys()[0]
	var full_speed := float(wedge.get("top_speed"))
	dw.call("_lose", lost, Vector3.RIGHT, 18.0)
	var flying: Variant = (wparts[lost] as Dictionary).get("piece")
	ok(is_instance_valid(flying), "the panel flies off as a piece of its own")
	(flying as Node).free()
	ok(not is_instance_valid(wparts[lost]["node"]), "the lost panel went with its piece")
	dw.set("_top_speed0", full_speed)
	wedge.set("top_speed", full_speed * 0.5)
	Events.bus().respawned.emit("player")
	await process_frame
	var again: Variant = wparts[lost]["node"]
	ok(is_instance_valid(again) and (again as Node3D).visible and (again as Node).get_parent() == wparts[lost]["host"]
			and (again as MeshInstance3D).mesh != null, "a repair long after the hit puts the lost panel back")
	ok(full_speed > 0.0 and is_equal_approx(float(wedge.get("top_speed")), full_speed), "and gives the car its top speed back")
	dw.set("cpu_usec_avg", 0.0)
	for i in 60:
		await process_frame
	print("crash_test: panel cut %.1f ms (gen_wedge LOD0, once per car per detail level), damage frame work at rest %.1f us" % [split_ms, float(dw.get("cpu_usec_avg"))])
	wedge.queue_free()
	skiff.queue_free()
	LoosePool.clear()
	await process_frame
	# the cut on a worker thread: the main thread only fetches the arrays
	CarDamage.clear_cuts()
	var w2 := _car("gen_wedge", "async", false, Vector3(30, 0, 0))
	await physics_frame
	var da: Node = CarDamage.new()
	var t1 := Time.get_ticks_usec()
	w2.add_child(da)
	var main_ms := float(Time.get_ticks_usec() - t1) / 1000.0
	var frames := 0
	while (da.get("parts") as Dictionary).size() < 6 and frames < 600:
		await process_frame
		frames += 1
	ok((da.get("parts") as Dictionary).has("bumper_front"), "the panels arrive from the worker thread (%d frames)" % frames)
	print("crash_test: with the worker thread the main thread spends %.1f ms attaching" % main_ms)
	w2.queue_free()
	await process_frame


func _cap() -> void:
	for tier: String in ["low", "medium", "high"]:
		LoosePool.clear()
		LoosePool.tier = tier
		var cars: Array = []
		for i in 3:
			var c := _car("gen_wedge", "cap%d" % i, false, Vector3(-20 - i * 6, 0, 0))
			if i > 0:
				c.set("look_role", "near")
			cars.append(c)
		await physics_frame
		for c: Node in cars:
			var d := _damage(c, tier)
			d.set("effects", false)
		await process_frame
		for c: Node in cars:
			var d: Node = c.get_node("Damage")
			for p: Vector3 in [Vector3(0, 0.5, -2.4), Vector3(0, 0.5, 2.4), Vector3(0, 1.0, -1.2), Vector3(-1.0, 0.8, -0.6), Vector3(1.0, 0.8, -0.6), Vector3(0, 1.0, 2.2)]:
				d.call("hit_local", p, 30.0)
				d.call("hit_local", p, 30.0)
		var cap := LoosePool.cap(tier)
		ok(LoosePool.peak <= cap and LoosePool.active() <= cap, "%s: loose parts %d (peak %d) within the cap %d" % [tier, LoosePool.active(), LoosePool.peak, cap])
		ok(LoosePool.active(0) <= cap / 2, "%s: other cars hold at most half the cap" % tier)
		for c: Node in cars:
			c.queue_free()
		await process_frame
	LoosePool.clear()
	LoosePool.tier = "high"


func _fx_counts() -> void:
	var low: Dictionary = CrashFx.counts("low", 22.0, true)
	var high: Dictionary = CrashFx.counts("high", 22.0, true)
	var other: Dictionary = CrashFx.counts("high", 22.0, false)
	ok(int(low["sparks"]) == 24 and int(high["sparks"]) == 110, "sparks sized by tier")
	ok(int(other["sparks"]) == 55 and int(other["smoke"]) == 14, "other cars get half the effects")
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.8, 0.6)
	world.add_child(sun)
	sun.rotation_degrees = Vector3(-30, 40, 0)
	CrashFx.forget_place_light()
	var sm: Array = CrashFx.burst(world, Vector3.ZERO, Vector3.UP, Vector3.RIGHT, 22.0, {"tier": "high"})
	var smoke_mat: ShaderMaterial = null
	for e: Node in sm:
		if e is GPUParticles3D and (e as GPUParticles3D).material_override is ShaderMaterial:
			smoke_mat = (e as GPUParticles3D).material_override
	ok(smoke_mat != null and (smoke_mat.get_shader_parameter("sun_colour") as Color).is_equal_approx(Color(1.0, 0.8, 0.6)), "smoke takes the place's sun")
	var turb := false
	for e: Node in sm:
		if e is GPUParticles3D and (e as GPUParticles3D).lifetime > 4.0 and ((e as GPUParticles3D).process_material as ParticleProcessMaterial).turbulence_enabled:
			turb = true
	ok(turb, "heavy crash smoke churns and hangs for over 4 s")
	var line := "crash_test: per tier (sparks/smoke/glass/debris for a 22 m/s hit; tyre smoke particles; loose part cap):"
	for t: String in ["low", "medium", "high", "ultra", "apex"]:
		var cc: Dictionary = CrashFx.counts(t, 22.0, true)
		line += " %s %d/%d/%d/%d, %d, %d;" % [t, cc["sparks"], cc["smoke"], cc["glass"], cc["debris"], int(TyreSmokeScript.COUNTS[t]), LoosePool.cap(t)]
	print(line)
	ok(int(CrashFx.counts("high", 4.0, true)["sparks"]) < int(high["sparks"]), "a light hit makes fewer sparks")
	var made: Array = CrashFx.burst(world, Vector3.ZERO, Vector3.UP, Vector3.RIGHT, 20.0, {"tier": "high", "glass": true})
	ok(made.size() == 5, "a heavy glass hit makes sparks, smoke, debris, glass and a flash (%d)" % made.size())


func _key() -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = KEY_SPACE
	e.pressed = true
	return e


func _director() -> void:
	Engine.time_scale = 1.0
	var left := [INF]
	var d: Node = Director.new({"crash_camera": "full", "reduce_motion": false, "tier": "high",
			"time_left": func() -> float: return left[0]})
	world.add_child(d)
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.make_current()
	await process_frame
	# wreck: slow, then back to 1 when it ends
	Events.bus().wreck.emit("player", Vector3(0, 0, -5), 25.0)
	ok(is_equal_approx(Engine.time_scale, Director.WRECK_SCALE) and str(d.get("scene")) == "wreck", "the wreck slows the world to 0.3")
	ok(root.get_viewport().get_camera_3d() != cam, "the crash camera takes over")
	d.call("advance", 0.75)
	ok(is_equal_approx(Engine.time_scale, Director.WRECK_SCALE), "still slow mid scene")
	d.call("advance", 0.8)
	ok(Engine.time_scale == 1.0 and str(d.get("scene")) == "", "time scale back to 1 after the wreck")
	ok(root.get_viewport().get_camera_3d() == cam, "the race camera is back")
	# another car's wreck plays nothing
	Events.bus().wreck.emit("rival", Vector3.ZERO, 25.0)
	ok(Engine.time_scale == 1.0, "another car's wreck plays no scene")
	# skip by any press
	Events.bus().wreck.emit("player", Vector3(0, 0, -5), 25.0)
	d.call("_input", _key())
	ok(Engine.time_scale == 1.0 and str(d.get("scene")) == "", "a key press skips the wreck, time scale 1")
	Events.bus().wreck.emit("player", Vector3(0, 0, -5), 25.0)
	var jb := InputEventJoypadButton.new()
	jb.button_index = JOY_BUTTON_A
	jb.pressed = true
	d.call("_input", jb)
	ok(Engine.time_scale == 1.0, "a button press skips")
	Events.bus().wreck.emit("player", Vector3(0, 0, -5), 25.0)
	var tp := InputEventScreenTouch.new()
	tp.pressed = true
	d.call("_input", tp)
	ok(Engine.time_scale == 1.0, "a touch skips")
	# photo finish
	Events.bus().finished.emit("player", 1, 92.40)
	ok(Engine.time_scale == 1.0, "a lone finish is no photo finish")
	Events.bus().finished.emit("rival", 2, 92.62)
	ok(is_equal_approx(Engine.time_scale, Director.PHOTO_SCALE) and str(d.get("scene")) == "photo", "a 0.22 s gap is a photo finish")
	d.call("advance", 0.85)
	ok(Engine.time_scale == 1.0, "time scale back to 1 after the photo finish")
	Events.bus().finished.emit("other", 3, 92.95)
	ok(Engine.time_scale == 1.0, "two other cars close together are not the player's photo finish")
	# takedown inset and its limits
	var victim := Node3D.new()
	victim.name = "victim"
	victim.add_to_group("unleashed_cars")
	world.add_child(victim)
	ok(str(d.call("play_takedown", "victim")) == "inset" and bool(d.get("inset_on")), "a takedown opens the inset")
	ok(Engine.time_scale == 1.0, "the inset runs at real speed")
	d.call("_input", _key())
	ok(bool(d.get("inset_on")), "driving input never closes the inset")
	d.call("advance", 1.6)
	ok(not bool(d.get("inset_on")), "the inset closes after 1.5 s")
	ok(str(d.call("play_takedown", "victim")) == "banner", "a second takedown within 8 s shows the banner")
	d.call("advance", 7.0)
	ok(str(d.call("play_takedown", "victim")) == "inset", "after 8 s the inset plays again")
	d.call("advance", 2.0)
	left[0] = 12.0
	d.call("advance", 8.0)
	ok(str(d.call("play_takedown", "victim")) == "deferred", "no inset in the last 15 s")
	left[0] = INF
	d.set("config", {"crash_camera": "full", "reduce_motion": false, "tier": "low", "time_left": func() -> float: return INF})
	d.call("advance", 9.0)
	ok(str(d.call("play_takedown", "victim")) == "banner", "Low tier shows the banner")
	# reduce motion: no slow motion anywhere
	d.set("config", {"crash_camera": "full", "reduce_motion": true, "tier": "high"})
	d.call("advance", 9.0)
	var r: Dictionary = d.call("play_wreck", Vector3.ZERO)
	ok(bool(r["played"]) and str(d.get("scene")) == "cut" and Engine.time_scale == 1.0, "reduce motion: a plain cut, no slow motion")
	d.call("advance", 1.3)
	ok(str(d.get("scene")) == "" and Engine.time_scale == 1.0, "the cut ends by itself")
	ok(str(d.call("play_takedown", "victim")) == "banner", "reduce motion: the takedown is a banner")
	Events.bus().finished.emit("player", 1, 120.0)
	Events.bus().finished.emit("rival", 2, 120.1)
	ok(Engine.time_scale == 1.0, "reduce motion: the photo finish has no slow motion")
	# inset only and off
	d.set("config", {"crash_camera": "inset", "reduce_motion": false, "tier": "high"})
	ok(not bool((d.call("play_wreck", Vector3.ZERO) as Dictionary)["played"]), "Inset only plays no wreck camera")
	await _replay_checks(d)
	# on exit mid scene
	d.set("config", {"crash_camera": "full", "reduce_motion": false, "tier": "high"})
	d.call("play_wreck", Vector3(0, 0, -5))
	ok(Engine.time_scale < 1.0, "a wreck scene is playing before the exit")
	d.queue_free()
	await process_frame
	ok(Engine.time_scale == 1.0, "time scale back to 1 when the director leaves")
	cam.queue_free()


## A stand-in for recorder/recorder.gd: a straight run into the impact point.
class FakeRecorder extends Node:
	var marked := ""
	func mark_impact(id: String) -> void:
		marked = id
	func last_impact() -> Dictionary:
		var frames: Array = []
		for i in 31:
			var t := float(i) / 30.0
			frames.append({"t": t, "transform": Transform3D(Basis.IDENTITY, Vector3(0, 0, 30.0 - t * 30.0)), "steer": 0.0, "speed": 30.0})
		return {"id": marked, "clock": 1.0, "window": {"hz": 30, "t_end": 1.0, "cars": {"player": frames}}}


## A stand-in for a car's Damage node: counts the replay calls.
class FakeDamage extends Node:
	var hidden := 0
	var shown := 0
	func replay_hide() -> void:
		hidden += 1
	func replay_show() -> void:
		shown += 1


func _replay_checks(d: Node) -> void:
	var car := Node3D.new()
	car.name = "player"
	car.add_to_group("unleashed_cars")
	world.add_child(car)
	var body := Node3D.new()
	body.name = "Body"
	body.position = Vector3(0, -0.5, 0)
	car.add_child(body)
	var dmg := FakeDamage.new()
	dmg.name = "Damage"
	car.add_child(dmg)
	var rec := FakeRecorder.new()
	world.add_child(rec)
	var view := Camera3D.new()
	world.add_child(view)
	view.make_current()
	var view_xf := view.global_transform
	d.set("config", {"crash_camera": "full", "reduce_motion": false, "tier": "high", "recorder": rec, "camera": view})
	var r: Dictionary = d.call("play_wreck", Vector3(0, 0, 0))
	ok(bool(r["played"]) and str(d.get("scene")) == "replay" and is_equal_approx(Engine.time_scale, Director.REPLAY_HOLD), "the wreck opens the replay, the live world held")
	ok(rec.marked == "player" and dmg.hidden == 1 and dmg.shown == 0, "the impact is marked and the damage hidden for the replay")
	ok(body.global_position.z > 25.0, "the replay starts a second before the impact (body at z %.1f)" % body.global_position.z)
	var half := Director.REPLAY_BACK / Director.REPLAY_SPEED * 0.5
	d.call("advance", half)
	ok(absf(body.global_position.z - 15.0) < 1.5, "half way through the replay the car is half way in (z %.1f)" % body.global_position.z)
	ok(view.global_position.distance_to(Vector3.ZERO) > 5.0 and view.global_position.distance_to(view_xf.origin) > 0.1, "a trackside camera watches it")
	d.call("advance", half + 0.05)
	ok(str(d.get("scene")) == "hit" and is_equal_approx(Engine.time_scale, Director.WRECK_SCALE), "at the impact frame the hit plays in slow motion")
	ok(dmg.shown == 1 and body.position.is_equal_approx(Vector3(0, -0.5, 0)), "the damage shows and the car is its live self again")
	d.call("advance", Director.HIT_SECONDS + 0.05)
	ok(str(d.get("scene")) == "" and Engine.time_scale == 1.0, "back to the race, time scale 1")
	ok(view.global_transform.is_equal_approx(view_xf), "the race camera is given back (%s)" % str(view.global_position))
	# skip in the middle of the replay
	d.call("play_wreck", Vector3(0, 0, 0))
	d.call("advance", 0.4)
	d.call("_input", _key())
	ok(Engine.time_scale == 1.0 and str(d.get("scene")) == "" and dmg.shown == 2 and body.position.is_equal_approx(Vector3(0, -0.5, 0)), "a press skips the replay: car, damage and time scale restored")
	# leaving mid replay
	d.call("play_wreck", Vector3(0, 0, 0))
	d.call("_end_scene", false)
	ok(Engine.time_scale == 1.0 and dmg.shown == 3, "ending the replay any way restores it")
	# split screen: no replay
	d.set("config", {"crash_camera": "full", "reduce_motion": false, "tier": "high", "recorder": rec, "camera": view, "split": true})
	ok(not bool((d.call("play_wreck", Vector3.ZERO) as Dictionary)["played"]) and Engine.time_scale == 1.0, "no wreck scene in split screen")
	var per := float(d.get("replay_usec")) / maxf(float(d.get("replay_frames")), 1.0)
	print("crash_test: replay driving costs %.1f us a frame (one car)" % per)
	d.set("config", {"crash_camera": "full", "reduce_motion": false, "tier": "high"})
	car.queue_free()
	rec.queue_free()
	view.queue_free()
	await process_frame
