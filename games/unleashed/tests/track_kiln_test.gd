extends SceneTree
## Kiln District checks (headless):
##   godot --headless --path <project> --script res://games/unleashed/tests/track_kiln_test.gd [-- quick]
## - track.json: the interface (format, id, keys, spawns, gates, cams, the
##   hover lane in the gravel yard, the Updraft gap over the loading pit, the
##   covered stretches, the wheeled sector, the Sprint layout, ambience)
## - the centre line closes and its length matches the design (3,198.5 m)
##   within 0.5 %; widths 11 to 16 m; the alley is 11 m between its walls; the
##   lap has its tight 90 degree corners
## - no two stretches of road closer than 40 m except where the lap runs on
## - every centre point has road_ collision under it; the barriers are convex
##   pieces; 20 bodies pushed at the walls stay inside; the covered stretches
##   have a roof (no Updraft)
## - a wheeled car (Blade) and a hover car (Skiff) driven by the benchmark
##   autopilot each complete a flying lap without leaving the road and
##   without a hard wall hit
## - the hidden shortcut (the Kiln Hall): listed with its centre line; the
##   barrier is closed everywhere except at its gaps; drivable surface under
##   every point and a roof over its covered part; a Legend opponent takes it
##   lap after lap without a stall or a put back and gains time by it
## - opponents: a field of six computer drivers (five wheeled, one hover) on
##   full physics laps cleanly: every one finishes, none is put back, none
##   stalls 3 s
## - art (not with quick): budgets per tier from eyes round the lap and the
##   trackside cameras (phone 80 draw calls and 60 k triangles, desktop 1,500
##   and 1.2 M), textures 150 MB and 1 GB, texel density of the tiling maps,
##   signs in the game's fonts and never stretched, no primitive placeholder
##   mesh, every Poly Haven file credited
## Last line: KILN PASS <n> checks, or KILN FAIL <reason>.

const DIR := "res://games/unleashed/tracks/kiln/"
const Autopilot := preload("res://games/unleashed/tests/autopilot.gd")
const TrackLoader := preload("res://games/unleashed/track/track_loader.gd")
const CarScript := preload("res://games/unleashed/scripts/car.gd")
const Field := preload("res://games/unleashed/ai/field.gd")
const Profile := preload("res://games/unleashed/progress/profile.gd")
const DESIGN_LENGTH := 3198.46
const PHONE_DRAW_CALLS := 80
const PHONE_TRIS := 60000
const DESKTOP_DRAW_CALLS := 1500
const DESKTOP_TRIS := 1200000

var checks := 0
var failures: Array[String] = []
var data := {}
var pts := PackedVector3Array()
var widths := PackedFloat32Array()
var length := 0.0
var quick := false


func check(ok: bool, what: String) -> bool:
	checks += 1
	if not ok:
		failures.append(what)
		print("  FAIL ", what)
	else:
		print("  ok   ", what)
	return ok


func _initialize() -> void:
	quick = OS.get_cmdline_user_args().has("quick")
	_run.call_deferred()


func _finish() -> void:
	if failures.is_empty():
		print("KILN PASS %d checks" % checks)
		quit(0)
	else:
		print("KILN FAIL %s (%d of %d checks failed)" % [failures[0], failures.size(), checks])
		quit(1)


func _num(v: Variant) -> bool:
	return v is float or v is int


func _run() -> void:
	# --- the interface ---------------------------------------------------------
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIR + "track.json"))
	if not check(parsed is Dictionary, "track.json parses as an object"):
		_finish()
		return
	data = parsed
	for key: String in ["format", "id", "length_m", "centre", "race", "speed_kmh", "checkpoints", "spawns", "gates",
			"cams", "blocked_shortcuts", "traffic", "hover_lanes", "updraft_gap", "low_roofs", "sprints", "variants",
			"variants_layout", "name"]:
		check(data.has(key), "track.json has %s" % key)
	if not failures.is_empty():
		_finish()
		return
	check(int(data["format"]) == 1 and data["id"] == "kiln", "format 1, id kiln")
	check(String(data["name"]) == "Kiln District", "named Kiln District")
	check(not data.has("unfinished"), "not flagged unfinished: the place is offered")
	length = float(data["length_m"])
	check(absf(length - DESIGN_LENGTH) / DESIGN_LENGTH < 0.005,
			"length matches the design's 3,198.5 m within 0.5%% (%.1f m)" % length)
	var rows_ok := true
	for row: Variant in data["centre"]:
		if not (row is Array and row.size() == 4 and _num(row[0]) and _num(row[1]) and _num(row[2]) and _num(row[3])):
			rows_ok = false
			break
		pts.append(Vector3(row[0], row[1], row[2]))
		widths.append(float(row[3]))
	var n := pts.size()
	check(rows_ok and n > 1000, "centre is [[x, y, z, width]] (%d samples)" % n)
	check(data["race"].size() == n and data["speed_kmh"].size() == n, "race and speed_kmh have one value per sample")
	var race_ok := true
	for i in n:
		if absf(float(data["race"][i])) > widths[i] * 0.5:
			race_ok = false
	check(race_ok, "racing line stays on the road")
	for key: String in ["checkpoints", "gates"]:
		var ok := true
		var prev := -1.0
		for v: Variant in data[key]:
			if not _num(v) or float(v) <= prev or float(v) >= length:
				ok = false
			prev = float(v)
		check(ok, "%s are distances in lap order" % key)
	check(float(data["checkpoints"][0]) == 0.0, "checkpoint 0 is the start line")
	var want_gates := [406.3, 1152.0, 2034.8, 2341.3, 2934.9]
	var gates_ok: bool = data["gates"].size() == want_gates.size()
	for k in mini(want_gates.size(), data["gates"].size()):
		if absf(float(data["gates"][k]) - want_gates[k]) > 6.0:
			gates_ok = false
	check(gates_ok, "5 Supply Gates at the design's s 406, 1152, 2035, 2341, 2935 within 6 m (%s)" % str(data["gates"]))
	check(data["cams"].size() == 13, "13 trackside cameras (%d)" % data["cams"].size())
	var cams_ok := true
	for c: Variant in data["cams"]:
		if not (c is Array and c.size() == 4):
			cams_ok = false
	check(cams_ok, "cams are [x, y, z, s]")
	var hl: Array = data["hover_lanes"]
	check(hl.size() == 1 and absf(float(hl[0][0]) - 2524.9) < 1.0 and absf(float(hl[0][1]) - 2879.3) < 1.0
			and String(hl[0][2]) == "right" and String(hl[0][3]) == "gravel_",
			"hover lane: the gravel yard beside the Dock Road, s 2525 to 2879 on the right, behind its separator")
	check(data["updraft_gap"].size() == 2 and absf(float(data["updraft_gap"][0]) - 1683.3) < 1.0
			and absf(float(data["updraft_gap"][1]) - float(data["updraft_gap"][0]) - 12.0) < 0.5,
			"Updraft gap over the loading pit, s 1683 to 1695")
	var roofs: Array = data["low_roofs"]
	check(roofs.size() == 2 and absf(float(roofs[0][0]) - 613.1) < 1.0 and absf(float(roofs[1][0]) - 2191.7) < 1.0,
			"covered: the conveyor bridge over Saggar Alley and the drying sheds (%s)" % str(roofs))
	var ws: Array = data.get("wheeled_sector", [])
	check(ws.size() == 2 and absf(float(ws[0]) - 1803.9) < 1.0 and absf(float(ws[1]) - 1976.3) < 1.0,
			"wheeled sector: the Crane Chicane, s 1804 to 1976")
	var gap0 := float(data["updraft_gap"][0])
	var gap_covered := false
	for r: Array in roofs:
		if gap0 >= float(r[0]) - 12.0 and gap0 <= float(r[1]) + 12.0:
			gap_covered = true
	check(not gap_covered, "the Updraft gap lies in the open, away from the covered stretches")
	var sprint: Dictionary = data["variants_layout"].get("sprint", {})
	var sl := float(sprint.get("length_m", 0.0))
	check(sl >= 1800.0 and sl <= 2500.0 and absf(sl - 2375.7) < 1.0 and (sprint.get("spawns", []) as Array).size() == 12
			and (sprint.get("gates", []) as Array).size() == 3,
			"Sprint variant: %.0f m point to point (1,800 to 2,500) with its own 12 place grid and 3 gates" % sl)
	check(String(data["variants"].get("low", "")) == "track_low.glb", "variants: track.glb and track_low.glb")
	check(String(data.get("ambience", "")) == "city" and (data.get("ambience_emitters", []) as Array).size() >= 5,
			"ambience with its emitters")
	# --- the line --------------------------------------------------------------
	var total := 0.0
	var max_step := 0.0
	for i in n:
		var d := pts[i].distance_to(pts[(i + 1) % n])
		total += d
		max_step = maxf(max_step, d)
	check(pts[n - 1].distance_to(pts[0]) < 3.0, "centre line closes (gap %.2f m)" % pts[n - 1].distance_to(pts[0]))
	check(max_step < 2.6, "samples about every 2 m (largest %.2f)" % max_step)
	check(absf(total - DESIGN_LENGTH) / DESIGN_LENGTH < 0.005, "lofted line within 0.5%% of the design (%.1f m)" % total)
	check(pts[0].distance_to(Vector3(0, 4.2, -150)) < 1.5, "the first sample is the start line at (0, 4.2, -150)")
	var wmin := 1e9
	var wmax := 0.0
	for w in widths:
		wmin = minf(wmin, w)
		wmax = maxf(wmax, w)
	check(wmin >= 10.9 and wmax <= 16.1, "widths 11 to 16 m (%.2f to %.2f)" % [wmin, wmax])
	var alley_w := 99.0
	for i in n:
		var s_i := i * total / n
		if s_i > 560.0 and s_i < 705.0:
			alley_w = minf(alley_w, widths[i])
	check(alley_w < 11.2, "Saggar Alley is 11 m wide (%.2f)" % alley_w)
	_corner_check(total)
	_overlap_check()
	var em_bad := 0
	var kinds := {}
	for e: Dictionary in data.get("ambience_emitters", []):
		var p := Vector3(e["pos"][0], e["pos"][1], e["pos"][2])
		kinds[String(e["kind"])] = true
		if pts[_nearest(p)].distance_to(p) > 60.0 or float(e.get("radius", 0.0)) <= 0.0:
			em_bad += 1
	check(em_bad == 0 and kinds.size() == 4, "ambience emitters: crowd, start line, machinery and gulls, each within 60 m of the line (%d off)" % em_bad)
	# --- the scene: collision ---------------------------------------------------
	var packed := load(DIR + "track.glb") as PackedScene
	if not check(packed != null, "track.glb loads"):
		_finish()
		return
	var scene: Node3D = packed.instantiate()
	root.add_child(scene)
	for _k in 3:
		await physics_frame
	var space := scene.get_world_3d().direct_space_state
	var missing := 0
	for i in n:
		var hit := _ray(space, pts[i])
		if hit.is_empty() or not String(hit.collider.name).begins_with("road_"):
			missing += 1
	check(missing == 0, "every centre point has road_ collision under it (%d missing)" % missing)
	var walls := 0
	var concave_walls := 0
	for body: Node in scene.find_children("wall_*", "StaticBody3D", true, false):
		for c: Node in body.get_children():
			if c is CollisionShape3D:
				if (c as CollisionShape3D).shape is ConvexPolygonShape3D:
					walls += 1
				elif (c as CollisionShape3D).shape is ConcavePolygonShape3D:
					concave_walls += 1
	check(walls > 200 and concave_walls == 0, "barriers are convex pieces (%d convex, %d concave)" % [walls, concave_walls])
	_shortcut_checks(space, n, total)
	var roof_missing := 0
	var roof_points := 0
	for i in range(0, n, 3):
		var s_i := i * total / n
		for r: Array in data["low_roofs"]:
			if s_i > float(r[0]) + 2.0 and s_i < float(r[1]) - 2.0:
				roof_points += 1
				var q := PhysicsRayQueryParameters3D.create(pts[i] + Vector3.UP * 1.0, pts[i] + Vector3.UP * 12.0)
				q.collision_mask = 1
				if space.intersect_ray(q).is_empty():
					roof_missing += 1
	check(roof_points > 50 and roof_missing == 0, "a roof over every covered point of the lap (%d of %d without)" % [roof_missing, roof_points])
	var spawns: Array = data["spawns"]
	check(spawns.size() == 12, "12 spawns")
	var on_road := 0
	var facing := 0
	var behind := 0
	for sp: Array in spawns:
		var p := Vector3(sp[0], sp[1], sp[2])
		var hit := _ray(space, p)
		if not hit.is_empty() and String(hit.collider.name).begins_with("road_asphalt") and absf(hit.position.y - p.y) < 0.3:
			on_road += 1
		var fwd := Basis(Vector3.UP, deg_to_rad(float(sp[3]))) * Vector3.FORWARD
		var i := _nearest(p)
		var t := (pts[(i + 1) % n] - pts[(i - 1 + n) % n]).normalized()
		if fwd.dot(t) > 0.97:
			facing += 1
		if i * total / n > length - 110.0:
			behind += 1
	check(on_road == 12, "spawns on the asphalt (%d of 12)" % on_road)
	check(facing == 12, "spawns face along the lap (%d of 12)" % facing)
	check(behind == 12, "spawns on the grid in the 100 m behind the start line (%d of 12)" % behind)
	var bodies: Array = []
	for k in 20:
		var i := int(n * (k + 0.37) / 20.0) % n
		var t := (pts[(i + 1) % n] - pts[(i - 1 + n) % n]).normalized()
		var left := Vector3.UP.cross(t).normalized()
		var side := 1.0 if k % 2 == 0 else -1.0
		var body := RigidBody3D.new()
		var shape := CollisionShape3D.new()
		var bx := BoxShape3D.new()
		bx.size = Vector3(1.8, 1.0, 4.0)
		shape.shape = bx
		body.add_child(shape)
		body.mass = 1300.0
		body.continuous_cd = true
		body.collision_layer = 2
		body.collision_mask = 1
		scene.add_child(body)
		var start := pts[i] + left * side * (widths[i] * 0.5 - 2.0)
		var ground := _ray(space, start)
		if not ground.is_empty():
			start.y = ground.position.y
		body.global_transform = Transform3D(Basis.looking_at(t, Vector3.UP), start + Vector3.UP * 0.9)
		body.linear_velocity = left * side * 30.0 + t * 15.0
		bodies.append([body, i, side])
	for _k in 150:
		await physics_frame
	var kept := 0
	for b: Array in bodies:
		var body: RigidBody3D = b[0]
		var hit := _ray(space, body.global_position)
		var surf := "" if hit.is_empty() else String(hit.collider.name)
		if surf.begins_with("road_") or surf.begins_with("gravel_"):
			kept += 1
		else:
			print("  body at sample %d (side %d) ended on '%s' at %s" % [b[1], b[2], surf, body.global_position])
	check(kept == 20, "walls keep a pushed body inside at 20 places (%d of 20)" % kept)
	scene.queue_free()
	await process_frame
	# --- laps -------------------------------------------------------------------
	for car: String in ["blade", "skiff"]:
		var r: Dictionary = await _lap(car)
		print("  lap %s: %s" % [car, str(r)])
		check(bool(r["ok"]), "%s completes a flying lap with the benchmark autopilot (%s)" % [car, r.get("error", "")])
		check(int(r["off_road"]) == 0, "%s never leaves the road (%d samples off, worst %.1f m past the edge at s %.0f)" % [
				car, r["off_road"], r["worst_off"], r["worst_s"]])
		check(int(r["impacts"]) == 0 and int(r["stuck"]) == 0, "%s: no wall hit or seam catch (%d hits, %d stalls)" % [
				car, r["impacts"], r["stuck"]])
	await _opponent_checks()
	if quick:
		_finish()
		return
	_art_checks()
	_finish()


## The shortcuts are listed with their own centre lines inside the lap's span,
## and a sideways ray at wheel height from every other centre point meets a
## barrier on both sides except where a shortcut leaves or rejoins the lap.
func _shortcut_checks(space: PhysicsDirectSpaceState3D, n: int, total: float) -> void:
	var list: Array = data.get("shortcuts", [])
	var ok: bool = list.size() == 1 and String((list[0] as Dictionary).get("id", "")) == "kiln_hall" \
			and (list[0] as Dictionary).get("drive_types", []) == ["wheels", "hover"] and bool((list[0] as Dictionary).get("hidden", false))
	var gaps: Array = []
	for sc: Dictionary in list:
		ok = ok and (sc.get("centre", []) as Array).size() > 20 and float(sc.get("entry_s", -1.0)) >= 0.0 \
				and float(sc.get("exit_s", 0.0)) > float(sc.get("entry_s", 0.0)) and float(sc.get("exit_s", 0.0)) < length
		var side := 1.0 if str(sc.get("side", "")) == "left" else -1.0
		for span: Array in sc.get("openings", []):
			gaps.append([side, float(span[0]) - 3.0, float(span[1]) + 3.0])
	check(ok, "track.json lists the hidden Kiln Hall shortcut (wheels and hover) with its own centre line (%d)" % list.size())
	# under its whole length: drivable surface, no step; over its covered part: a roof at the ceiling
	for sc: Dictionary in list:
		var cl: Array = sc["centre"]
		var bad := 0
		var step_bad := 0.0
		var roofless := 0
		var covered := 0
		var roof: Array = (sc.get("low_roofs", []) as Array)[0] if not (sc.get("low_roofs", []) as Array).is_empty() else []
		var prev_y := NAN
		var u := 0.0
		for k in cl.size():
			var p := Vector3(cl[k][0], cl[k][1], cl[k][2])
			if k > 0:
				u += p.distance_to(Vector3(cl[k - 1][0], cl[k - 1][1], cl[k - 1][2]))
			var hit := _ray(space, p)
			if hit.is_empty() or not (String(hit.collider.name).begins_with("road_") or String(hit.collider.name).begins_with("gravel_")):
				bad += 1
			else:
				if not is_nan(prev_y):
					step_bad = maxf(step_bad, absf(hit.position.y - prev_y))
				prev_y = hit.position.y
			if not roof.is_empty() and u > float(roof[0]) + 1.0 and u < float(roof[1]) - 1.0:
				covered += 1
				var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 1.0, p + Vector3.UP * 12.0)
				q.collision_mask = 1
				var up := space.intersect_ray(q)
				if up.is_empty() or up.position.y - p.y < float(sc.get("ceiling_m", 5.0)) - 0.3:
					roofless += 1
		check(bad == 0 and step_bad < 0.12, "%s: drivable surface under all %d points, no step (%d missing, largest step %.2f m)" % [sc["id"], cl.size(), bad, step_bad])
		check(covered > 30 and roofless == 0, "%s: a roof at its ceiling over the %d covered points (%d without)" % [sc["id"], covered, roofless])
	var open := 0
	var where := ""
	for i in range(0, n, 2):
		var t := (pts[(i + 1) % n] - pts[(i - 1 + n) % n]).normalized()
		var left := Vector3.UP.cross(t).normalized()
		var s := i * total / n
		for side: float in [1.0, -1.0]:
			var from := pts[i] + Vector3.UP * 0.6
			var q := PhysicsRayQueryParameters3D.create(from, from + left * side * 24.0)
			q.collision_mask = 1
			var hit := space.intersect_ray(q)
			if not hit.is_empty() and String(hit.collider.name).begins_with("wall_"):
				continue
			var declared := false
			for g: Array in gaps:
				if float(g[0]) == side and s >= float(g[1]) and s <= float(g[2]):
					declared = true
			if not declared:
				open += 1
				where = "s %.0f %s" % [s, "left" if side > 0 else "right"]
	check(open == 0, "the barrier is closed except at the shortcuts' gaps (%d open points%s)" % [open, "" if open == 0 else ", first at " + where])


## Every pair of samples more than 150 m apart along the lap is at least 40 m
## apart in plan (the alley and the Yard Gate are the nearest, about 114 m).
func _overlap_check() -> void:
	var n := pts.size()
	var step := length / n
	var worst := 1e9
	var worst_pair := Vector2i.ZERO
	for i in range(0, n, 2):
		for j in range(i + 1, n, 2):
			var along := absf(j - i) * step
			along = minf(along, length - along)
			if along < 150.0:
				continue
			var d := Vector2(pts[i].x - pts[j].x, pts[i].z - pts[j].z).length()
			if d < worst:
				worst = d
				worst_pair = Vector2i(i, j)
	check(worst >= 40.0, "no unintended road overlap: nearest unrelated stretches %.1f m apart (s %.0f and %.0f)" % [
			worst, worst_pair.x * step, worst_pair.y * step])


## The lap's character: at least six tight corners that turn 80 degrees or more
## within 50 m (the right angles of the district; the chicane is not counted).
func _corner_check(total: float) -> void:
	var n := pts.size()
	var step := total / n
	var w := int(round(50.0 / step))
	var corners := 0
	var i := 0
	while i < n:
		var a := pts[(i + 1) % n] - pts[i]
		var b := pts[(i + w + 1) % n] - pts[(i + w) % n]
		var turn := rad_to_deg(absf(Vector2(a.x, a.z).angle_to(Vector2(b.x, b.z))))
		if turn >= 80.0:
			corners += 1
			i += w + int(round(30.0 / step))
		else:
			i += 1
	check(corners >= 6, "at least six tight right angle corners (%d)" % corners)


func _ray(space: PhysicsDirectSpaceState3D, p: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 3.0, p - Vector3.UP * 6.0)
	q.collision_mask = 1
	return space.intersect_ray(q)


func _nearest(p: Vector3) -> int:
	var best := 0
	for i in pts.size():
		if pts[i].distance_squared_to(p) < pts[best].distance_squared_to(p):
			best = i
	return best


## A flying lap like Autopilot.benchmark_lap, watching the car every tick:
## off_road counts ticks with the car's centre past the road edge plus the
## gutter (1 m); stuck counts seconds below 3 m/s after the start.
func _lap(car_id: String) -> Dictionary:
	var out := {"ok": false, "error": "", "lap_s": -1.0, "impacts": 0, "off_road": 0, "worst_off": 0.0, "worst_s": 0.0,
			"stuck": 0, "top_kmh": 0.0}
	var stats := Autopilot.car_stats(car_id)
	if stats.is_empty():
		out["error"] = "no stats for %s" % car_id
		return out
	var track: Node3D = TrackLoader.load_track("kiln", "high")
	if track == null:
		out["error"] = "track did not load"
		return out
	var view := SubViewport.new()
	view.own_world_3d = true
	view.size = Vector2i(4, 4)
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(view)
	view.add_child(track)
	var car: RigidBody3D = CarScript.new()
	car.call("apply_stats", stats)
	car.set("car_id", car_id)
	car.set("input_enabled", false)
	view.add_child(car)
	var impacts := [0]
	var timing := [false]
	car.connect("impacted", func(strength: float) -> void:
		if timing[0] and strength >= 3.0:
			impacts[0] += 1)
	await physics_frame
	var L: float = track.get("length")
	var run_up := 250.0
	var s0 := fposmod(L - run_up, L)
	var tangent: Vector3 = track.call("tangent_at", s0)
	tangent.y = 0.0
	var pos: Vector3 = track.call("point_at", s0)
	pos.y = float(track.call("surface_height", pos)) + float(car.call("ride_height")) + 0.05
	car.call("place", Transform3D(Basis.looking_at(tangent.normalized(), Vector3.UP), pos))
	var pilot = Autopilot.new(track, car, true)
	pilot.allow_boost = false
	pilot._hint = s0
	var clock0: float = car.get("clock")
	var travelled := 0.0
	var prev_s := s0
	var t_start := -1.0
	var slow := 0.0
	while true:
		pilot.drive_track(0.0)
		var c0: float = car.get("clock")
		await physics_frame
		var t: float = car.get("clock")
		var now := float(track.call("nearest_s", car.global_position, prev_s))
		var ds := now - prev_s
		if ds < -L * 0.5:
			ds += L
		elif ds > L * 0.5:
			ds -= L
		var before := travelled
		travelled += ds
		prev_s = now
		var lat := absf(float(track.call("lateral_at", car.global_position, now)))
		var edge := float(track.call("width_at", now)) * 0.5 + 1.0
		if t_start >= 0.0:
			out["top_kmh"] = maxf(float(out["top_kmh"]), float(car.get("speed")) * 3.6)
			if lat > edge:
				out["off_road"] = int(out["off_road"]) + 1
				if lat - edge > float(out["worst_off"]):
					out["worst_off"] = lat - edge
					out["worst_s"] = now
			if float(car.get("speed")) < 3.0:
				slow += t - c0
		if t_start < 0.0 and before < run_up and travelled >= run_up:
			t_start = c0 + (t - c0) * (run_up - before) / maxf(travelled - before, 0.0001)
			timing[0] = true
		elif t_start >= 0.0 and travelled >= run_up + L:
			var t_end := c0 + (t - c0) * (run_up + L - before) / maxf(travelled - before, 0.0001)
			out["lap_s"] = snappedf(t_end - t_start, 0.01)
			out["ok"] = true
			break
		if t - clock0 > 400.0 or travelled < -50.0 or slow > 4.0:
			out["error"] = "no lap (travelled %.0f m of %.0f, stalled %.1f s)" % [travelled, run_up + L, slow]
			break
	out["impacts"] = impacts[0]
	out["stuck"] = int(slow)
	view.queue_free()
	await process_frame
	return out


# --- opponents ----------------------------------------------------------------

func _ai_world() -> Array:
	var track: Node3D = TrackLoader.load_track("kiln", "high")
	var view := SubViewport.new()
	view.own_world_3d = true
	view.size = Vector2i(4, 4)
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(view)
	view.add_child(track)
	var field: Node = Field.new()
	view.add_child(field)
	field.call("setup", track, null)
	field.set("cheap_mode", false)
	field.set("notes_on", false)
	return [view, track, field]


func _make_driver(field: Node, world: Node, id: String, difficulty: String, slot: int, car_id: String, seed_value: int) -> Object:
	var car: RigidBody3D = CarScript.new()
	car.call("apply_stats", Autopilot.car_stats(car_id))
	car.set("car_id", id)
	car.set("input_enabled", false)
	world.add_child(car)
	var pose: Transform3D = field.track.spawn(slot)
	pose.origin.y += float(car.call("ride_height")) + 0.05
	car.call("place", pose)
	var d = field.add_driver(car, id, difficulty, {"seed": seed_value, "mistakes": false})
	d.sync_from_car()
	return d


func _set_take(field: Node, rate: float) -> void:
	if field.shortcuts == null:
		return
	for k in field.shortcuts.count():
		var take: Dictionary = field.shortcuts.get_cut(k)["take"]
		for diff in ["rookie", "pro", "legend"]:
			take[diff] = rate if diff != "rookie" else 0.0


func _clear(field: Node) -> void:
	for d in field.drivers.duplicate():
		field.remove_driver(d.id, true)


static func _mean(a: Array) -> float:
	if a.is_empty():
		return 0.0
	var t := 0.0
	for v: Variant in a:
		t += float(v)
	return t / a.size()


## A field of six from the grid on full physics: five wheeled cars and a hover
## car at Pro and Legend, two laps each, never through the shortcut; then a
## Legend driver alone, with and without the Kiln Hall, in each drive type.
func _opponent_checks() -> void:
	Profile.use_memory_only(true)
	Engine.physics_ticks_per_second = 60 * 16
	Engine.time_scale = 16.0
	var w := _ai_world()
	var view: SubViewport = w[0]
	var field: Node = w[2]
	await physics_frame
	await physics_frame
	check(field.shortcuts != null and field.shortcuts.count() == 1, "the field reads the Kiln Hall shortcut (%d)" % (
			field.shortcuts.count() if field.shortcuts != null else 0))
	_set_take(field, 0.0)
	var group := []
	var specs := [["o0", "legend", "blade"], ["o1", "pro", "blade"], ["o2", "legend", "blade"], ["o3", "pro", "blade"],
			["o4", "legend", "blade"], ["o5", "legend", "skiff"]]
	for k in specs.size():
		group.append(_make_driver(field, view, specs[k][0], specs[k][1], k, specs[k][2], 40 + k))
	await physics_frame
	field.call("set_racing", true)
	var steps := 0
	while steps < 60 * 150 * 2:
		await physics_frame
		steps += 1
		var done := true
		for d in group:
			if d.laps_done() < 2:
				done = false
		if done:
			break
	field.call("set_racing", false)
	var finished := 0
	var puts := 0
	var stall := 0.0
	var laps: Array = []
	for d in group:
		if d.laps_done() >= 2:
			finished += 1
		puts += d.respawns
		stall = maxf(stall, d.max_stall)
		for line: String in d.respawn_log:
			print("    put back %s: %s" % [d.id, line])
		laps.append("%s %s" % [d.id, str(d.lap_times)])
	print("  field: %s" % ", ".join(laps))
	check(finished == 6, "six opponents on physics all finish two laps (%d of 6)" % finished)
	check(puts == 0 and stall < 3.0, "...with no put back and no stall (%d put backs, worst stall %.1f s)" % [puts, stall])
	_clear(field)
	await physics_frame
	for kind: String in ["wheels", "hover"]:
		var car_id := "blade" if kind == "wheels" else "skiff"
		var times := {}
		for rate: float in [0.0, 1.0]:
			_set_take(field, rate)
			var d = _make_driver(field, view, "solo", "legend", 0, car_id, 7)
			await physics_frame
			field.call("set_racing", true)
			var n_steps := 0
			while d.laps_done() < 4 and n_steps < 60 * 150 * 4:
				await physics_frame
				n_steps += 1
			field.call("set_racing", false)
			for line: String in d.respawn_log:
				print("    put back solo %s: %s" % [kind, line])
			times[rate] = _mean(d.lap_times.slice(1, 4))
			if rate == 1.0:
				check(d.respawns == 0 and d.max_stall < 3.0 and int(d.cuts_taken.get("kiln_hall", 0)) >= 2,
						"%s Legend driver takes the Kiln Hall lap after lap without a put back or a stall (%s, %d respawns, stall %.1f s)" % [
						kind, str(d.cuts_taken), d.respawns, d.max_stall])
			_clear(field)
			await physics_frame
		var gain := float(times[0.0]) - float(times[1.0])
		print("  %s Legend: lap %.2f s, through the Kiln Hall %.2f s, gain %.2f s" % [kind, times[0.0], times[1.0], gain])
		check(gain > 0.8 and gain < 3.0, "a %s Legend driver gains %.2f s a lap through the Kiln Hall (0.8 to 3.0)" % [kind, gain])
	view.queue_free()
	await process_frame
	Engine.physics_ticks_per_second = 60
	Engine.time_scale = 1.0


# --- art checks -----------------------------------------------------------------

const FONTS := ["res://games/unleashed/style/fonts/BarlowCondensed-Bold.ttf",
		"res://games/unleashed/style/fonts/BarlowCondensed-SemiBold.ttf",
		"res://games/unleashed/style/fonts/InterVariable.ttf"]
## [material, texture parameter, scale parameter]: UV in metres times scale
const TEXEL_MAPS := [["road_asphalt", "detail_albedo", "detail_scale"], ["road_kerb", "detail_albedo", "detail_scale"],
		["wall_concrete", "detail_albedo", "detail_scale"], ["ground", "detail_albedo", "detail_scale"],
		["ground", "setts_albedo", "setts_scale"], ["facade", "brick_albedo", "brick_scale"],
		["facade", "plaster_albedo", "plaster_scale"], ["facade", "stone_albedo", "stone_scale"],
		["facade", "concrete_albedo", "concrete_scale"], ["road_asphalt", "setts_albedo", "setts_scale"]]


func _art_checks() -> void:
	for t: Array in [["phone", "track_low.glb", PHONE_DRAW_CALLS, PHONE_TRIS, 150.0, true],
			["desktop", "track.glb", DESKTOP_DRAW_CALLS, DESKTOP_TRIS, 1024.0, false]]:
		var b := _view_budget(DIR + String(t[1]), bool(t[5]))
		check(b[0] <= int(t[2]), "%s: at most %d draw calls in view (worst %d at %s)" % [t[0], t[2], b[0], b[2]])
		check(b[1] <= int(t[3]), "%s: at most %d triangles in view (worst %d at %s)" % [t[0], t[3], b[1], b[3]])
		var mb := _texture_mb(DIR + String(t[1]))
		check(mb <= float(t[4]), "%s: textures within %.0f MB (%.1f MB)" % [t[0], t[4], mb])
		print("  %s budget: worst view %d draw calls, %d triangles; textures %.1f MB" % [t[0], b[0], b[1], mb])
	for m: Array in TEXEL_MAPS:
		var mat := load(DIR + "materials/%s.tres" % m[0]) as ShaderMaterial
		var tex := mat.get_shader_parameter(m[1]) as Texture2D if mat != null else null
		var sc: Variant = mat.get_shader_parameter(m[2]) if mat != null else null
		var px := 0.0
		if tex != null and sc != null:
			px = float(tex.get_width()) * float(sc)
		check(px >= 768.0 and px <= 1280.0, "%s.%s: %d texels per metre (1024 within 25%%)" % [m[0], m[1], int(px)])
	var scene: Node3D = (load(DIR + "track.glb") as PackedScene).instantiate()
	for nm: String in ["s00_road", "s05_road", "s00_wall", "s07_wall"]:
		var mi := scene.find_child(nm, true, false) as MeshInstance3D
		if not check(mi != null, "%s is in the scene" % nm):
			continue
		var r := _uv_metres(mi.mesh)
		check(absf(r - 1.0) < 0.05, "%s is mapped in true metres (median %.3f UV per metre)" % [nm, r])
	scene.free()
	# signs: fonts and proportions
	var man: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIR + "textures/signs_manifest.json"))
	if check(man is Dictionary and (man as Dictionary).has("words"), "signs_manifest.json lists the words"):
		var bad := 0
		for w: Dictionary in man["words"]:
			if not FONTS.has(String(w["font"])) or not FileAccess.file_exists(String(w["font"])) \
					or absf(float(w["scale_x"]) - float(w["scale_y"])) > 1e-4:
				bad += 1
				print("  word '%s' in %s" % [w["text"], w["font"]])
		check(bad == 0 and (man["words"] as Array).size() >= 40,
				"every sign word is set in Barlow Condensed or Inter, unstretched (%d words)" % (man["words"] as Array).size())
	for f: String in ["track.glb", "track_low.glb"]:
		var st := _sign_stretch(DIR + f)
		check(st[1] == 0 and st[0] > 100, "%s: no sign face stretches its lettering (%d faces, %d stretched)" % [f, st[0], st[1]])
		var prim := _primitive_meshes(DIR + f)
		check(prim.is_empty(), "%s: no primitive placeholder mesh (%s)" % [f, ", ".join(prim)])
	# credits
	var credits := FileAccess.get_file_as_string("res://CREDITS.md")
	var missing: Array[String] = []
	for f in DirAccess.get_files_at("res://art_src/tracks/kiln/polyhaven"):
		if not credits.contains(f):
			missing.append(f)
	for f: String in ["signs.png", "signs_manifest.json", "track.glb", "track_low.glb"]:
		if not credits.contains(f):
			missing.append(f)
	check(missing.is_empty() and credits.contains("games/unleashed/tracks/kiln/"),
			"CREDITS.md names every Kiln file and Poly Haven source (missing: %s)" % ", ".join(missing))


## Mesh nodes that are engine primitives (BoxMesh, SphereMesh and the like)
## rather than built geometry.
func _primitive_meshes(path: String) -> Array[String]:
	var sc: Node3D = (load(path) as PackedScene).instantiate()
	var out: Array[String] = []
	for node: Node in sc.find_children("*", "MeshInstance3D", true, false):
		var m := (node as MeshInstance3D).mesh
		if m is PrimitiveMesh:
			out.append(String(node.name))
	sc.free()
	return out


static func _global(node: Node3D) -> Transform3D:
	var t := node.transform
	var p := node.get_parent()
	while p is Node3D:
		t = (p as Node3D).transform * t
		p = p.get_parent()
	return t


## [worst draw calls, worst triangles, where] seen from eyes every 40 m round the
## lap (1.5 m up, looking 30 m ahead) and from the trackside cameras: frustum
## culled at 62 degrees, 16:9, visibility ranges honoured. Desktop adds one
## shadow pass for casting meshes within 300 m.
func _view_budget(path: String, phone: bool) -> Array:
	var sc: Node3D = (load(path) as PackedScene).instantiate()
	var list: Array = []
	var stack: Array[Node] = [sc]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		for c in node.get_children():
			stack.append(c)
		if node is MeshInstance3D and (node as MeshInstance3D).mesh != null and (node as MeshInstance3D).visible:
			var mi := node as MeshInstance3D
			var tris := 0
			for k in mi.mesh.get_surface_count():
				var arr := mi.mesh.surface_get_arrays(k)
				var idx: Variant = arr[Mesh.ARRAY_INDEX]
				tris += (idx.size() if idx != null else arr[Mesh.ARRAY_VERTEX].size()) / 3
			var reach := mi.visibility_range_end if mi.visibility_range_end > 0.0 else INF
			list.append([_global(mi) * mi.get_aabb(), mi.mesh.get_surface_count(), tris, reach,
					mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF])
	var eyes: Array = []
	var n := pts.size()
	for i in range(0, n, 20):
		eyes.append([pts[i] + Vector3.UP * 1.5, pts[(i + 15) % n] + Vector3.UP * 1.0, "s %.0f" % (i * length / n)])
	for c: Array in data["cams"]:
		var cp := Vector3(c[0], c[1], c[2])
		eyes.append([cp, pts[int(float(c[3]) / (length / n)) % n] + Vector3.UP, "cam s %.0f" % float(c[3])])
	var worst := [0, 0, "", ""]
	var vy := deg_to_rad(31.0)
	var hx := atan(tan(vy) * 16.0 / 9.0)
	for e: Array in eyes:
		var eye: Vector3 = e[0]
		var xf := Transform3D(Basis.looking_at((e[1] as Vector3) - eye, Vector3.UP), eye)
		var f := -xf.basis.z
		var r := xf.basis.x
		var u := xf.basis.y
		var planes: Array[Plane] = []
		for n0: Vector3 in [r * cos(hx) - f * sin(hx), -r * cos(hx) - f * sin(hx), u * cos(vy) - f * sin(vy),
				-u * cos(vy) - f * sin(vy), -f]:
			planes.append(Plane(n0, n0.dot(eye)))
		var calls := 0
		var tri := 0
		for m: Array in list:
			var box: AABB = m[0]
			var near_d := eye.distance_to(eye.clamp(box.position, box.end))
			if near_d > float(m[3]):
				continue
			var inside := true
			for pl: Plane in planes:
				if pl.is_point_over(box.get_support(-pl.normal)):
					inside = false
					break
			if inside:
				calls += int(m[1])
				tri += int(m[2])
				if not phone and m[4] and near_d < 300.0:
					calls += int(m[1])
		if calls > worst[0]:
			worst[0] = calls
			worst[2] = e[2]
		if tri > worst[1]:
			worst[1] = tri
			worst[3] = e[2]
	sc.free()
	return worst


func _texture_mb(path: String) -> float:
	var sc: Node3D = (load(path) as PackedScene).instantiate()
	var seen := {}
	var stack: Array[Node] = [sc]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		for c in node.get_children():
			stack.append(c)
		if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
			var mesh := (node as MeshInstance3D).mesh
			for k in mesh.get_surface_count():
				var mat := mesh.surface_get_material(k) as ShaderMaterial
				if mat == null or mat.shader == null:
					continue
				for u: Dictionary in mat.shader.get_shader_uniform_list():
					var v: Variant = mat.get_shader_parameter(u["name"])
					if v is Texture2D and (v as Texture2D).resource_path != "":
						seen[(v as Texture2D).resource_path] = true
	sc.free()
	var total := 0.0
	for p: String in seen:
		total += _texture_bytes(p)
	return total / 1048576.0


func _texture_bytes(p: String) -> float:
	var cfg := ConfigFile.new()
	cfg.load(p + ".import")
	var img := Image.load_from_file(ProjectSettings.globalize_path(p))
	if img == null or img.is_empty():
		return 0.0
	var px := float(img.get_width() * img.get_height())
	var bpp := 4.0
	if p.ends_with(".hdr") or p.ends_with(".exr"):
		bpp = 8.0
	elif int(cfg.get_value("params", "compress/mode", 0)) == 2:
		var normal := int(cfg.get_value("params", "compress/normal_map", 0)) == 1
		bpp = 1.0 if (normal or img.detect_alpha() != Image.ALPHA_NONE) else 0.5
	elif img.get_format() == Image.FORMAT_L8:
		bpp = 1.0
	var mips := 4.0 / 3.0 if bool(cfg.get_value("params", "mipmaps/generate", false)) else 1.0
	return px * bpp * mips


func _uv_metres(mesh: Mesh) -> float:
	var arr := mesh.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var r: Array[float] = []
	for t in range(0, mini(idx.size(), 3000), 3):
		for e in 3:
			var a := idx[t + e]
			var b := idx[t + (e + 1) % 3]
			var d := v[a].distance_to(v[b])
			if d > 0.2:
				r.append(uv[a].distance_to(uv[b]) / d)
	r.sort()
	return r[r.size() / 2] if not r.is_empty() else 0.0


func _sign_stretch(path: String) -> Array:
	var sc: Node3D = (load(path) as PackedScene).instantiate()
	var faces := 0
	var bad := 0
	for node: Node in sc.find_children("*signs*", "MeshInstance3D", true, false):
		var mesh := (node as MeshInstance3D).mesh
		var arr := mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		for t in range(0, idx.size(), 3):
			var a := idx[t]; var b := idx[t + 1]; var c := idx[t + 2]
			if maxf(uv[a].x, maxf(uv[b].x, uv[c].x)) >= 1.5:
				continue
			var e1 := v[b] - v[a]; var e2 := v[c] - v[a]
			var d1 := uv[b] - uv[a]; var d2 := uv[c] - uv[a]
			var det := d1.x * d2.y - d2.x * d1.y
			if absf(det) < 1e-9:
				continue
			var tu := (e1 * d2.y - e2 * d1.y) / det
			var tv := (e2 * d1.x - e1 * d2.x) / det
			faces += 1
			var ratio := tu.length() / maxf(tv.length(), 1e-6)
			if ratio < 0.94 or ratio > 1.06:
				bad += 1
	sc.free()
	return [faces, bad]
