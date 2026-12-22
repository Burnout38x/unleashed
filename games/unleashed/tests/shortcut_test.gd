extends SceneTree
## A place's hidden shortcuts (track.json "shortcuts", design in
## art_src/tracks/<place>/SHORTCUTS.md), headless. The place is Lowtide
## Quarter unless named (tools/verify.sh shortcut_test:saltline):
##   godot --headless --path <project> --script res://games/unleashed/tests/shortcut_test.gd [-- [--car] saltline] [quick]
## Each place names its covered shortcut (wheels and hover) and its hover
## only one over water (PLACES below); every check runs for both places.
## - data: every shortcut has its id, name, entry and exit on the lap, its own
##   centre line every 2 m, width, the checkpoints it replaces, who may use it,
##   the hidden flag, the computer drivers' difficulty and take rates, a speed
##   profile per drive type and put back points; the file's other keys stay
## - collision: drivable surface under every point of each shortcut with no
##   step a car can catch on (where it leaves and rejoins the lap too); every
##   wall and roof piece is a convex box; the tunnel's ceiling is camera safe;
##   every put back point stands on the shortcut's own surface
## - hidden: seen from the racing line at chase camera height (2.1 m) in the
##   80 m before each entry (the start of its gap in the barrier; eyes every
##   4 m up to 4 m short of it), the shortcut (its road, walls and portal
##   beyond the lap's paved width and run off) covers under 5% of the frame.
##   Measured by casting a 64 x 36 grid of rays per eye (58 degree vertical
##   field, 16:9) against the visible meshes made colliders for the test; the
##   sign and card meshes (chain link, tree cards, hoardings) are left out, so
##   the measure errs on the side of seeing too much
## - driving: the benchmark autopilot drives each shortcut in each car type it
##   allows (Blade for wheels, Skiff for hover) with no wall hit and no stall,
##   and the time it gains against the lap, gate to gate, lies in its band
## - race rules: progress through a shortcut is continuous and counts each
##   checkpoint and lap once and only once; places stay right while a car is
##   inside (its lap distance is the one its lap_s gives); an undeclared cut
##   is still refused; a car whose drive type a shortcut does not allow is put
##   back; wrong way, the Reset button and a stopped car work inside
## - opponents (ai/field.gd, ai/driver.gd): each lap a computer driver decides once before the entry whether
##   to take a shortcut it may use (drive type, difficulty, a seeded roll under the take rate); over a seeded
##   sample Legend wheels take the tunnel in roughly 60% of laps, Pro in roughly 20%, Rookie never, and a wheeled
##   car never takes the pond; a taker gains time on the lap in both physics and rails, with no wall hit, stall
##   or put back inside; two never go in side by side; a human car driving one end to end writes its found key
##   to the profile once; the race map draws a shortcut only once its key is found
## Last line: SHORTCUTS PASS <n> checks, or SHORTCUTS FAIL <reason>.

## Per place: the covered shortcut and the hover only one, their names, the
## keys its track.json must keep, how many covered sections the lap has of its
## own, how many open water stretches the hover one crosses, and an undeclared
## cut the race must still refuse ([s0, s1, words]).
const PLACES := {
	"lowtide": {"covered": "works_tunnel", "covered_name": "Works Tunnel", "hover": "boating_pond", "hover_name": "Boating Pond",
		"keys": ["hover_lanes", "updraft_gap", "low_roofs", "wheeled_sector", "sprints", "variants_layout"],
		"lap_roofs": 1, "water_spans": 1, "undeclared": [1290.0, 1530.0, "Meridian Avenue to the Waterfront"]},
	"saltline": {"covered": "service_tunnel", "covered_name": "Service Tunnel", "hover": "salt_pans", "hover_name": "Salt Pans",
		"keys": [], "lap_roofs": 0, "water_spans": 4, "undeclared": [2110.0, 2262.0, "across the Brine Hook's infield"]},
	"terrace": {"covered": "old_workings", "covered_name": "Old Workings", "hover": "mill_pond", "hover_name": "Mill Pond",
		"keys": ["hover_lanes", "updraft_gap", "low_roofs", "wheeled_sector", "sprints", "variants_layout", "switchbacks"],
		"lap_roofs": 1, "water_spans": 1, "undeclared": [820.0, 1080.0, "up the bank from the First to the Second Terrace"]},
}
var place := "lowtide"
var P: Dictionary = PLACES["lowtide"]
var DIR := "res://games/unleashed/tracks/lowtide/"
const Autopilot := preload("res://games/unleashed/tests/autopilot.gd")
const TrackLoader := preload("res://games/unleashed/track/track_loader.gd")
const TrackApi := preload("res://games/unleashed/track/track_api.gd")
const CarScript := preload("res://games/unleashed/scripts/car.gd")
const Manager := preload("res://games/unleashed/race/race_manager.gd")
const RaceCar := preload("res://games/unleashed/race/race_car.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const Field := preload("res://games/unleashed/ai/field.gd")
const Profile := preload("res://games/unleashed/progress/profile.gd")
const RaceMap := preload("res://games/unleashed/race/race_map.gd")
const PauseMenu := preload("res://games/unleashed/race/pause_menu.gd")
const STEP := 1.0 / 60.0
const EYE_UP := 2.1
const FRAME_SHARE := 0.05
const CARS := {"wheels": "blade", "hover": "skiff"}

var checks := 0
var failures: Array[String] = []
var data := {}
var cuts: Array = []
var quick := false
var measured := {}


func check(ok: bool, what: String) -> bool:
	checks += 1
	if not ok:
		failures.append(what)
		print("  FAIL ", what)
	else:
		print("  ok   ", what)
	return ok


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	quick = args.has("quick")
	for a: String in args:
		if PLACES.has(a):
			place = a
	P = PLACES[place]
	DIR = "res://games/unleashed/tracks/%s/" % place
	print("shortcuts of %s" % place)
	Engine.physics_ticks_per_second = 480
	Engine.time_scale = 8.0
	Engine.max_physics_steps_per_frame = 64
	_run.call_deferred()


func _finish() -> void:
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60
	if failures.is_empty():
		print("SHORTCUTS PASS %d checks" % checks)
		quit(0)
	else:
		print("SHORTCUTS FAIL %s (%d of %d checks failed)" % [failures[0], failures.size(), checks])
		quit(1)


func _run() -> void:
	data = JSON.parse_string(FileAccess.get_file_as_string(DIR + "track.json"))
	_data_checks()
	if not failures.is_empty():
		_finish()
		return
	_race_checks()
	var packed := load(DIR + "track.glb") as PackedScene
	var scene: Node3D = packed.instantiate()
	root.add_child(scene)
	for _k in 3:
		await physics_frame
	_collision_checks(scene)
	await _hidden_checks(scene)
	scene.queue_free()
	await process_frame
	if not quick:
		await _drive_checks()
	await _ai_checks()
	_finish()


# --- data ------------------------------------------------------------------------

func _data_checks() -> void:
	for key in ["format", "id", "length_m", "centre", "race", "speed_kmh", "checkpoints", "spawns", "gates", "cams",
			"blocked_shortcuts"] + (P["keys"] as Array):
		if not data.has(key):
			check(false, "track.json still has %s" % key)
	var list: Array = data.get("shortcuts", [])
	check(list.size() >= 2, "track.json lists the shortcuts (%d)" % list.size())
	var L := float(data["length_m"])
	var ids := {}
	for sc: Dictionary in list:
		var id := str(sc.get("id", ""))
		ids[id] = true
		var ok := true
		for key in ["id", "name", "entry_s", "exit_s", "centre", "width_m", "replaces_checkpoints", "drive_types", "hidden",
				"time_gain_s", "ai", "speed_kmh", "hover_speed_kmh", "respawns", "length_m"]:
			if not sc.has(key):
				ok = false
				print("    %s lacks %s" % [id, key])
		if not check(ok, "%s: every key is there" % id):
			continue
		var pts := PackedVector3Array()
		for row: Array in sc["centre"]:
			pts.append(Vector3(row[0], row[1], row[2]))
		var steps_ok := true
		for k in pts.size() - 1:
			var dd := Vector2(pts[k + 1].x - pts[k].x, pts[k + 1].z - pts[k].z).length()
			if dd < 1.5 or dd > 2.5:
				steps_ok = false
		check(steps_ok and pts.size() > 20, "%s: its own centre line every 2 m (%d points)" % [id, pts.size()])
		var a := float(sc["entry_s"])
		var b := float(sc["exit_s"])
		var lap := _lap_points()
		check(pts[0].distance_to(lap[int(a / (L / lap.size())) % lap.size()]) < 2.5 and
				pts[pts.size() - 1].distance_to(lap[int(b / (L / lap.size())) % lap.size()]) < 2.5,
				"%s: leaves the lap at s %.0f and rejoins at s %.0f" % [id, a, b])
		var want: Array = []
		for cp: float in data["checkpoints"]:
			if cp > a and cp < b:
				want.append(cp)
		check(want == sc["replaces_checkpoints"], "%s: replaces checkpoints %s" % [id, str(want)])
		var gates_ok := true
		for g: float in data["gates"]:
			if g > a and g < b:
				gates_ok = false
		check(gates_ok, "%s: skips no Supply Gate" % id)
		check(bool(sc["hidden"]) and (sc["drive_types"] as Array).size() >= 1, "%s: hidden, for %s" % [id, str(sc["drive_types"])])
		var ai: Dictionary = sc["ai"]
		var rates: Dictionary = ai.get("take_rate", {})
		check(str(ai.get("min_difficulty", "")) in ["rookie", "pro", "legend"] and float(rates.get("rookie", 1.0)) == 0.0
				and float(rates.get("legend", 0.0)) > float(rates.get("pro", 0.0)),
				"%s: computer drivers take it from %s (%s)" % [id, ai.get("min_difficulty", ""), str(rates)])
		check((sc["speed_kmh"] as Array).size() == pts.size() and (sc["hover_speed_kmh"] as Array).size() == pts.size(),
				"%s: a speed profile per point for each drive type" % id)
		check((sc["respawns"] as Array).size() >= 2, "%s: put back points inside (%d)" % [id, (sc["respawns"] as Array).size()])
		cuts.append({"id": id, "sc": sc, "pts": pts, "half": float(sc["width_m"]) * 0.5})
	check(ids.has(P["covered"]) and ids.has(P["hover"]), "the %s and the %s" % [P["covered_name"], P["hover_name"]])
	var tunnel: Dictionary = _cut(P["covered"])
	if not tunnel.is_empty():
		var sc: Dictionary = tunnel["sc"]
		check((sc["low_roofs"] as Array).size() == 1 and float(sc["ceiling_m"]) >= 5.5,
				"the tunnel lists its covered stretch (no Updraft) and a %.1f m ceiling" % float(sc["ceiling_m"]))
		check("wheels" in sc["drive_types"] and "hover" in sc["drive_types"], "the tunnel is open to wheels and hover")
	var pond: Dictionary = _cut(P["hover"])
	if not pond.is_empty():
		check(pond["sc"]["drive_types"] == ["hover"] and (pond["sc"]["water"] as Array).size() == int(P["water_spans"]),
				"the %s is hover only (it crosses water %d times)" % [P["hover_name"], int(P["water_spans"])])
	check((data.get("low_roofs", []) as Array).size() == int(P["lap_roofs"]), "the lap's own covered sections are unchanged (%d)" % int(P["lap_roofs"]))


func _cut(id: String) -> Dictionary:
	for c: Dictionary in cuts:
		if c["id"] == id:
			return c
	return {}


func _lap_points() -> PackedVector3Array:
	var out := PackedVector3Array()
	for row: Array in data["centre"]:
		out.append(Vector3(row[0], row[1], row[2]))
	return out


## Cut line helpers: point, direction and floor at distance u along it.
func _cut_at(c: Dictionary, u: float) -> Array:
	var pts: PackedVector3Array = c["pts"]
	var run := 0.0
	for k in pts.size() - 1:
		var seg := Vector2(pts[k + 1].x - pts[k].x, pts[k + 1].z - pts[k].z).length()
		if run + seg >= u or k == pts.size() - 2:
			var f := clampf((u - run) / maxf(seg, 0.001), 0.0, 1.0)
			var d := pts[k + 1] - pts[k]
			d.y = 0.0
			return [pts[k].lerp(pts[k + 1], f), d.normalized()]
		run += seg
	return [pts[pts.size() - 1], Vector3.FORWARD]


func _cut_len(c: Dictionary) -> float:
	return float(c["sc"]["length_m"])


# --- collision -----------------------------------------------------------------------

func _ray(space: PhysicsDirectSpaceState3D, p: Vector3, up := 3.0, down := 6.0) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * up, p - Vector3.UP * down)
	q.collision_mask = 1
	return space.intersect_ray(q)


func _collision_checks(scene: Node3D) -> void:
	var space := scene.get_world_3d().direct_space_state
	for c: Dictionary in cuts:
		var id: String = c["id"]
		var sc: Dictionary = c["sc"]
		var pts: PackedVector3Array = c["pts"]
		var half: float = c["half"]
		var want := str(sc["surface"])
		var missing := 0
		var wrong := 0
		var worst_step := 0.0
		var worst_at := ""
		for lat: float in [-(half - 0.4), -half * 0.5, 0.0, half * 0.5, half - 0.4]:
			var prev := INF
			for k in pts.size():
				var a := _cut_at(c, k * 2.0)
				var p: Vector3 = a[0]
				var left := Vector3.UP.cross(a[1] as Vector3).normalized()
				var hit := _ray(space, p + left * lat)
				if hit.is_empty():
					missing += 1
					print("    %s: nothing under u %.0f lateral %.1f (%s)" % [id, k * 2.0, lat, str(p + left * lat)])
					prev = INF
					continue
				var name := String(hit.collider.name)
				if not (name.begins_with("road_") or name.begins_with(want) or name.begins_with("water_")):
					wrong += 1
					print("    %s: u %.0f lateral %.1f lands on %s" % [id, k * 2.0, lat, name])
				var y: float = hit.position.y
				if prev < INF and absf(y - prev) > worst_step:
					worst_step = absf(y - prev)
					worst_at = "u %.0f lateral %.1f" % [k * 2.0, lat]
				prev = y
		check(missing == 0 and wrong == 0, "%s: drivable surface under every point, the shortcut's own or the lap's (%d missing, %d other)" % [id, missing, wrong])
		# a car feels a step, not a slope: 2 m apart the surface never differs by more than a ramp's 25 cm
		check(worst_step <= 0.25, "%s: no step a car can catch on (largest rise in 2 m %.2f m at %s)" % [id, worst_step, worst_at])
		var boxes := 0
		var other := 0
		for body: Node in scene.find_children("wall_sc*", "StaticBody3D", true, false):
			if not String(body.name).contains(id):
				continue
			for ch: Node in body.get_children():
				if ch is CollisionShape3D:
					var sh := (ch as CollisionShape3D).shape
					if sh is ConvexPolygonShape3D and (sh as ConvexPolygonShape3D).points.size() == 8:
						boxes += 1
					else:
						other += 1
		check(boxes > 10 and other == 0, "%s: walls are box pieces (%d boxes, %d other shapes)" % [id, boxes, other])
		var on_own := 0
		for r: Array in sc["respawns"]:
			var hit := _ray(space, Vector3(r[0], r[1], r[2]), 1.0, 3.0)
			if not hit.is_empty() and (String(hit.collider.name).begins_with(want) or String(hit.collider.name).begins_with("water_")):
				on_own += 1
			else:
				print("    %s: put back point %s lands on %s" % [id, str(r), "nothing" if hit.is_empty() else String(hit.collider.name)])
		check(on_own == (sc["respawns"] as Array).size(), "%s: every put back point stands on its surface (%d)" % [id, on_own])
		for span: Array in sc["low_roofs"]:
			var low := INF
			var u := float(span[0]) + 1.0
			while u < float(span[1]) - 1.0:
				var p: Vector3 = _cut_at(c, u)[0]
				var floor_hit := _ray(space, p, 1.0, 3.0)
				var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.5, p + Vector3.UP * 12.0)
				q.collision_mask = 1
				var up := space.intersect_ray(q)
				if not floor_hit.is_empty():
					low = minf(low, (up.position.y if not up.is_empty() else 99.0) - float(floor_hit.position.y))
				u += 4.0
			check(low >= 5.5 and low < 20.0, "%s: roof over the covered stretch, %.2f m clear at its lowest (camera safe)" % [id, low])


# --- hidden from the racing line --------------------------------------------------------

func _hidden_checks(scene: Node3D) -> void:
	var lap := _lap_points()
	var n := lap.size()
	var L := float(data["length_m"])
	var race: Array = data["race"]
	var occluders := StaticBody3D.new()
	occluders.collision_layer = 1 << 9
	occluders.collision_mask = 0
	scene.add_child(occluders)
	var centres: Array[Vector3] = []
	for c: Dictionary in cuts:
		centres.append((c["pts"] as PackedVector3Array)[0])
	var used := 0
	for mi: Node in scene.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null or not m.visible:
			continue
		var nm := String(m.name)
		if nm.begins_with("line_") or nm.contains("halo") or (nm.contains("signs") and not nm.begins_with("sc_")):
			continue
		var box := m.global_transform * m.get_aabb()
		var near := false
		for p: Vector3 in centres:
			if box.grow(260.0).has_point(p):
				near = true
		if not near:
			continue
		var shape := m.mesh.create_trimesh_shape()
		if shape == null:
			continue
		var cs := CollisionShape3D.new()
		cs.shape = shape
		occluders.add_child(cs)
		cs.global_transform = m.global_transform
		used += 1
	for _k in 2:
		await physics_frame
	var space := scene.get_world_3d().direct_space_state
	var vy := deg_to_rad(29.0)
	var hx := atan(tan(vy) * 16.0 / 9.0)
	for c: Dictionary in cuts:
		var sc: Dictionary = c["sc"]
		var cells := _shortcut_cells(c)
		var open_s := float((sc["openings"] as Array)[0][0])
		var worst := 0.0
		var worst_s := 0.0
		var s := open_s - 80.0
		while s <= open_s - 3.9:
			var i := int(fposmod(s, L) / (L / n)) % n
			var j := (i + 15) % n
			var t := (lap[(i + 1) % n] - lap[(i - 1 + n) % n]).normalized()
			var left := Vector3.UP.cross(t).normalized()
			var eye := lap[i] + left * float(race[i]) + Vector3.UP * EYE_UP
			var tl := (lap[(j + 1) % n] - lap[(j - 1 + n) % n]).normalized()
			var look := lap[j] + Vector3.UP.cross(tl).normalized() * float(race[j]) + Vector3.UP * 0.8
			var basis := Basis.looking_at(look - eye, Vector3.UP)
			var hits := 0
			for gy in 36:
				for gx in 64:
					var ax := (float(gx) + 0.5) / 64.0 * 2.0 - 1.0
					var ay := (float(gy) + 0.5) / 36.0 * 2.0 - 1.0
					var dir := basis * Vector3(ax * tan(hx), -ay * tan(vy), -1.0).normalized()
					var q := PhysicsRayQueryParameters3D.create(eye, eye + dir * 400.0)
					q.collision_mask = 1 << 9
					var hit := space.intersect_ray(q)
					if not hit.is_empty() and cells.has(Vector2i(floori(hit.position.x), floori(hit.position.z))):
						hits += 1
			var share := hits / (64.0 * 36.0)
			print("    %s eye s %.0f: %.2f%%" % [c["id"], s, share * 100.0])
			if share > worst:
				worst = share
				worst_s = s
			s += 4.0
		measured["%s_frame_share" % c["id"]] = worst
		check(worst < FRAME_SHARE, "%s: hidden from the racing line, at most %.1f%% of the frame in the 80 m before it (at s %.0f; %d meshes as occluders)" % [
				c["id"], worst * 100.0, worst_s, used])
	occluders.queue_free()


## The 1 m ground cells of the shortcut's own ground, walls and portal: within
## its walls and beyond the lap's paved width plus the gutter and the run off.
func _shortcut_cells(c: Dictionary) -> Dictionary:
	var pts: PackedVector3Array = c["pts"]
	var lap := _lap_points()
	var n := lap.size()
	var L := float(data["length_m"])
	var i0 := int(float(c["sc"]["entry_s"]) / (L / n)) - 60
	var i1 := int(float(c["sc"]["exit_s"]) / (L / n)) + 60
	var reach := float(c["half"]) + 0.5 + 0.7
	var out := {}
	var seen := {}
	for k in range(1, pts.size() - 1):
		for gx in range(floori(pts[k].x - reach), floori(pts[k].x + reach) + 1):
			for gz in range(floori(pts[k].z - reach), floori(pts[k].z + reach) + 1):
				var key := Vector2i(gx, gz)
				if seen.has(key):
					continue
				seen[key] = true
				var p := Vector2(gx + 0.5, gz + 0.5)
				var best := INF
				for kk in range(maxi(0, k - 3), mini(pts.size(), k + 4)):
					best = minf(best, p.distance_to(Vector2(pts[kk].x, pts[kk].z)))
				if best > reach:
					continue
				var bd := INF
				var bi := 0
				for ii in range(i0, i1):
					var q := lap[posmod(ii, n)]
					var d := p.distance_squared_to(Vector2(q.x, q.z))
					if d < bd:
						bd = d
						bi = posmod(ii, n)
				var w: float = float((data["centre"] as Array)[bi][3])
				if sqrt(bd) > w * 0.5 + 1.0 + 0.6:
					out[key] = true
	return out


# --- driving -----------------------------------------------------------------------------

## The lap with the shortcut in place of the stretch it replaces, as a Track
## API loop the autopilot can follow (starting at the start line).
func _stitched(c: Dictionary) -> Node3D:
	var rows: Array = data["centre"]
	var L := float(data["length_m"])
	var n := rows.size()
	var ia := int(round(float(c["sc"]["entry_s"]) / (L / n)))
	var ib := int(round(float(c["sc"]["exit_s"]) / (L / n)))
	var samples: Array = []
	for k in range(0, ia):
		samples.append(rows[k])
	for row: Array in c["sc"]["centre"]:
		samples.append(row)
	for k in range(ib + 1, n):
		samples.append(rows[k])
	var t: Node3D = TrackApi.new()
	t.call("setup_track", samples, {})
	return t


## Drives from 400 m before the shortcut to past its exit and times the run
## between a gate 60 m before the entry and one 80 m after the exit (both on
## the lap), on the lap or through the shortcut.
func _segment(world: SubViewport, track: Node3D, car_id: String, c: Dictionary, through: bool) -> Dictionary:
	var out := {"ok": false, "t": -1.0, "impacts": 0, "stall": 0.0, "off": 0, "worst_off": 0.0, "error": ""}
	var stats := Autopilot.car_stats(car_id)
	var pilot_track: Node3D = _stitched(c) if through else track
	var a := float(c["sc"]["entry_s"])
	var b := float(c["sc"]["exit_s"])
	var g1 := a - 60.0
	var g2 := b + 80.0
	if through:
		g2 = b + 80.0 - (b - a) + float(pilot_track.get("length")) - float(data["length_m"]) + (b - a)
	var car: RigidBody3D = CarScript.new()
	car.call("apply_stats", stats)
	car.set("car_id", car_id)
	car.set("input_enabled", false)
	world.add_child(car)
	var impacts := [0]
	var timing := [false]
	car.connect("impacted", func(strength: float) -> void:
		if timing[0] and strength >= 3.0:
			impacts[0] += 1)
	await physics_frame
	var s0 := a - 400.0
	var tangent: Vector3 = pilot_track.call("tangent_at", s0)
	tangent.y = 0.0
	var pos: Vector3 = pilot_track.call("point_at", s0)
	pos.y += float(car.call("ride_height")) + 0.05
	car.call("place", Transform3D(Basis.looking_at(tangent.normalized(), Vector3.UP), pos))
	var pilot = Autopilot.new(pilot_track, car, true)
	pilot.allow_boost = false
	pilot._hint = s0
	var prev := s0
	var t_start := -1.0
	var clock0: float = car.get("clock")
	while true:
		pilot.drive_track(0.0)
		var c0: float = car.get("clock")
		await physics_frame
		var t: float = car.get("clock")
		var now := float(pilot_track.call("nearest_s", car.global_position, prev))
		var lat := absf(float(pilot_track.call("lateral_at", car.global_position, now)))
		var edge := float(pilot_track.call("width_at", now)) * 0.5 + 1.0
		if t_start >= 0.0:
			if lat > edge:
				out["off"] = int(out["off"]) + 1
				out["worst_off"] = maxf(float(out["worst_off"]), lat - edge)
			if float(car.get("speed")) < 3.0:
				out["stall"] = float(out["stall"]) + (t - c0)
		if t_start < 0.0 and prev < g1 and now >= g1:
			t_start = c0 + (t - c0) * (g1 - prev) / maxf(now - prev, 0.0001)
			timing[0] = true
		elif t_start >= 0.0 and prev < g2 and now >= g2:
			out["t"] = c0 + (t - c0) * (g2 - prev) / maxf(now - prev, 0.0001) - t_start
			out["ok"] = true
			break
		prev = now
		if t - clock0 > 120.0 or float(out["stall"]) > 3.0:
			out["error"] = "no run (at s %.0f, stalled %.1f s)" % [now, float(out["stall"])]
			break
	out["impacts"] = impacts[0]
	car.queue_free()
	if through:
		pilot_track.free()
	await physics_frame
	return out


func _drive_checks() -> void:
	var track: Node3D = TrackLoader.load_track(place, "high")
	var view := SubViewport.new()
	view.own_world_3d = true
	view.size = Vector2i(4, 4)
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(view)
	view.add_child(track)
	await physics_frame
	for c: Dictionary in cuts:
		var band: Array = c["sc"].get("design_gain_s", [1.0, 2.5])
		for kind: String in c["sc"]["drive_types"]:
			var car_id: String = CARS[kind]
			var lapr: Dictionary = await _segment(view, track, car_id, c, false)
			var cutr: Dictionary = await _segment(view, track, car_id, c, true)
			print("  %s %s: lap %s, shortcut %s" % [c["id"], car_id, str(lapr), str(cutr)])
			check(bool(cutr["ok"]) and int(cutr["impacts"]) == 0 and float(cutr["stall"]) < 0.5 and int(cutr["off"]) == 0,
					"%s: the autopilot drives it end to end in %s, no wall hit, no stall, never off it (%d hits, %.1f s stalled, %d off, %s)" % [
					c["id"], car_id, cutr["impacts"], cutr["stall"], cutr["off"], cutr["error"]])
			var gain := float(lapr["t"]) - float(cutr["t"])
			measured["%s_%s" % [c["id"], kind]] = gain
			check(bool(lapr["ok"]) and gain >= float(band[0]) and gain <= float(band[1]),
					"%s: %s gains %.2f s on the lap's own line (designed %.1f to %.1f s)" % [c["id"], car_id, gain, band[0], band[1]])
			var stored: Dictionary = c["sc"]["time_gain_s"]
			if stored.has(kind):
				check(absf(float(stored[kind]) - gain) < 0.35, "%s: track.json's %s gain %.2f s matches the measure" % [c["id"], kind, float(stored[kind])])
	print("  measured: %s" % str(measured))
	view.queue_free()
	await process_frame


# --- race rules --------------------------------------------------------------------------

var _respawns := {}
var _laps := {}


func _race_checks() -> void:
	var bus := Events.bus()
	bus.respawned.connect(func(id: String) -> void: _respawns[id] = int(_respawns.get(id, 0)) + 1)
	bus.lap.connect(func(id: String, _n: int, _t: float) -> void: _laps[id] = int(_laps.get(id, 0)) + 1)
	var track: Node3D = TrackLoader.from_dict(data)
	root.add_child(track)
	var cars: Array = []
	for id: String in ["main", "cut", "x", "h"]:
		var node := Node3D.new()
		node.name = id
		root.add_child(node)
		var rc = RaceCar.new(id, id, node, false)
		if id == "h":
			rc.drive_type = "hover"
		cars.append(rc)
	var m: Node = Manager.new()
	root.add_child(m)
	m.set_physics_process(false)
	m.call("setup", track, cars, {"mode": "circuit", "laps": 9})
	m.call("begin")
	m.call("_go")
	var L := float(data["length_m"])
	var tunnel: Dictionary = _cut(P["covered"])
	var pond: Dictionary = _cut(P["hover"])
	var A := float(tunnel["sc"]["entry_s"])
	var Bx := float(tunnel["sc"]["exit_s"])
	var span := Bx - A
	var clen := _cut_len(tunnel)
	# 1. progress through the tunnel: continuous, the same marks as the lap, places by share
	m.call("set_progress", "main", A - 80.0, 30.0)
	m.call("set_progress", "cut", A - 80.0, 30.0)
	_step(m)
	var cm: RaceCar = m.call("get_car", "main")
	var cc: RaceCar = m.call("get_car", "cut")
	var refused0: int = m.get("refused_shortcuts")
	var back := 0
	var rank_bad := 0
	var rank_tests := 0
	var last_d := cc.d
	var path: Array = _route(tunnel, A - 80.0, Bx + 60.0)
	for k in path.size():
		var p: Vector3 = path[k][0]
		cc.node.global_position = p
		var u := float(path[k][4])
		# the lap car keeps level with the lap distance the shortcut car stands
		# for; inside, 4 m behind it and 4 m ahead of it on alternate steps
		var s_main := A + u if u < 0.0 else Bx + u - clen
		if path[k][2]:
			s_main = _lap_s_at(tunnel, u) + (-4.0 if k % 2 == 0 else 4.0)
			cm.node.global_position = track.call("race_point_at", s_main)
			_step(m)
			rank_tests += 1
			var cut_first: bool = cc.rank < cm.rank
			if cut_first != (k % 2 == 0):
				rank_bad += 1
		else:
			cm.node.global_position = track.call("race_point_at", s_main)
			_step(m)
		if cc.d < last_d - 0.05:
			back += 1
		last_d = cc.d
	check(back == 0 and int(m.get("refused_shortcuts")) == refused0 and int(_respawns.get("cut", 0)) == 0,
			"through the tunnel progress only grows, nothing refused, nobody put back (%d steps back)" % back)
	check(rank_tests > 50 and rank_bad == 0, "places stay right inside the tunnel against a car on the lap 4 m behind and ahead (%d of %d wrong)" % [rank_bad, rank_tests])
	cm.node.global_position = track.call("race_point_at", Bx + 60.0)
	_step(m)
	check(cc.passed == cm.passed and absf(cc.d - cm.d) < 4.0, "after it both cars owe the same mark (passed %d and %d, %.1f m apart)" % [cc.passed, cm.passed, absf(cc.d - cm.d)])
	# 2. a lap through each shortcut counts once and only once
	var laps0 := int(_laps.get("cut", 0))
	var lap_main0 := int(_laps.get("main", 0))
	var d_start := cc.d
	for lapn in 2:
		var s_from := fposmod(cc.s, L)
		var route: Array = _lap_route(s_from, [tunnel] if lapn == 0 else [tunnel])
		for pt: Array in route:
			cc.node.global_position = pt[0]
			_step(m)
	check(int(_laps.get("cut", 0)) - laps0 == 2 and cc.laps_done >= 2 and int(m.get("refused_shortcuts")) == refused0,
			"two laps through the tunnel count two laps (%d), nothing refused" % (int(_laps.get("cut", 0)) - laps0))
	# hover through the pond: one lap, counted once, never put back
	var ch: RaceCar = m.call("get_car", "h")
	m.call("set_progress", "h", fposmod(cc.d, L) - 10.0 + floorf(cc.d / L) * L, 20.0)
	_step(m)
	var h_laps := int(_laps.get("h", 0))
	var h_resp := int(_respawns.get("h", 0))
	for pt: Array in _lap_route(fposmod(ch.s, L), [pond, tunnel]):
		ch.node.global_position = pt[0]
		_step(m)
	check(int(_laps.get("h", 0)) - h_laps == 1 and int(_respawns.get("h", 0)) == h_resp and int(m.get("refused_shortcuts")) == refused0,
			"a hover car's lap through the pond and the tunnel counts once (%d), never put back" % (int(_laps.get("h", 0)) - h_laps))
	# 3. an undeclared cut is still refused (Lowtide: Meridian Avenue across to the Waterfront)
	var und: Array = P["undeclared"]
	var cx: RaceCar = m.call("get_car", "x")
	m.call("set_progress", "x", float(und[0]), 20.0)
	_step(m)
	var r0: int = m.get("refused_shortcuts")
	var d0 := cx.d
	var p0: Vector3 = track.call("race_point_at", float(und[0]))
	var p1: Vector3 = track.call("race_point_at", float(und[1]))
	for k in 60:
		cx.node.global_position = p0.lerp(p1, k / 59.0)
		_step(m)
	check(int(m.get("refused_shortcuts")) > r0 and cx.d < d0 + 60.0, "an undeclared cut (%s) is still refused" % str(und[2]))
	# a wheeled car down the hover only pond is put back
	m.call("set_progress", "x", float(pond["sc"]["entry_s"]) - 40.0, 20.0)
	_step(m)
	var xr := int(_respawns.get("x", 0))
	var dx0 := cx.d
	for pt: Array in _route(pond, float(pond["sc"]["entry_s"]) - 40.0, float(pond["sc"]["exit_s"]) + 30.0):
		cx.node.global_position = pt[0]
		_step(m)
		if int(_respawns.get("x", 0)) > xr:
			break
	var put := cx.node.global_position
	var on_lap: Vector3 = track.call("point_at", track.call("nearest_s", put, -1.0))
	check(int(_respawns.get("x", 0)) > xr and cx.d < dx0 + 90.0 and Vector2(put.x - on_lap.x, put.z - on_lap.z).length() < 9.0,
			"a wheeled car on the hover only %s is put back, on the lap" % P["hover_name"])
	# 4. wrong way, the Reset button and a stopped car inside the tunnel
	m.call("set_progress", "cut", floorf(cc.d / L) * L + A - 20.0 + L, 20.0)
	_step(m)
	var route2: Array = _route(tunnel, A - 20.0, Bx + 10.0)
	var mid := 0
	for k in route2.size():
		if route2[k][2] and float(route2[k][3]) > 0.55:
			mid = k
			break
		cc.node.global_position = route2[k][0]
		_step(m)
	var d_mid := cc.d
	for k in 60:
		_step(m)
	check(not cc.wrong_way and int(_respawns.get("cut", 0)) == 0 and absf(cc.d - d_mid) < 0.5,
			"a car stopped in the tunnel stays where it is: not refused, not put back, not wrong way")
	for k in 70:
		cc.node.global_position = route2[maxi(0, mid - k)][0]
		_step(m)
	check(cc.wrong_way, "driving backwards in the tunnel shows wrong way")
	for k in range(maxi(0, mid - 69), mid + 30):
		cc.node.global_position = route2[k][0]
		_step(m)
	var before := int(_respawns.get("cut", 0))
	var refused1: int = m.get("refused_shortcuts")
	var ok_reset: bool = m.call("request_reset", "cut")
	var pr: Array = _nearest_on(tunnel, cc.node.global_position)
	check(ok_reset and int(_respawns.get("cut", 0)) == before + 1 and float(pr[1]) < float(tunnel["half"]),
			"the Reset button inside the tunnel puts the car back inside it (%.1f m from its centre line, %.0f m along)" % [pr[1], pr[0]])
	var dd := cc.d
	_step(m)
	check(absf(cc.d - dd) < 3.0 and int(m.get("refused_shortcuts")) == refused1, "and it races on from there (%.1f m on, %d refused)" % [
			cc.d - dd, int(m.get("refused_shortcuts")) - refused1])
	m.queue_free()
	track.queue_free()
	for c: RaceCar in cars:
		c.node.queue_free()


func _step(m: Node) -> void:
	m.call("_physics_process", STEP)


## Points 1.2 m apart from lap distance s0 to s1, through the shortcut c:
## [position, share of the whole route, inside the shortcut, share of the shortcut].
func _route(c: Dictionary, s0: float, s1: float) -> Array:
	var track_pts: Array = []
	var a := float(c["sc"]["entry_s"])
	var b := float(c["sc"]["exit_s"])
	var clen := _cut_len(c)
	var total := (a - s0) + clen + (s1 - b)
	var lap_t: Node3D = TrackLoader.from_dict(data)
	var d := 0.0
	while d <= total:
		var p: Vector3
		var inside := false
		var frac := 0.0
		if d < a - s0:
			p = lap_t.call("race_point_at", s0 + d)
		elif d < a - s0 + clen:
			var u := d - (a - s0)
			p = _cut_at(c, u)[0]
			inside = true
			frac = u / clen
		else:
			p = lap_t.call("race_point_at", b + d - (a - s0) - clen)
		track_pts.append([p, d / total, inside, frac, d - (a - s0)])
		d += 1.2
	lap_t.free()
	return track_pts


## One lap from s_from back to s_from, through the given shortcuts.
func _lap_route(s_from: float, through: Array) -> Array:
	var L := float(data["length_m"])
	var out: Array = []
	var lap_t: Node3D = TrackLoader.from_dict(data)
	var s := s_from
	var end := s_from + L + 20.0
	while s < end:
		var taken := false
		for c: Dictionary in through:
			var a := float(c["sc"]["entry_s"])
			var b := float(c["sc"]["exit_s"])
			var aa := a + floorf(s / L) * L
			if s <= aa and s + 1.2 > aa:
				var u := 0.0
				while u < _cut_len(c):
					out.append([_cut_at(c, u)[0]])
					u += 1.2
				s = aa + (b - a)
				taken = true
				break
		if not taken:
			out.append([lap_t.call("race_point_at", fposmod(s, L))])
			s += 1.2
	lap_t.free()
	return out


## The lap distance a point u metres along a shortcut stands for (its lap_s).
func _lap_s_at(c: Dictionary, u: float) -> float:
	var laps: Array = c["sc"]["lap_s"]
	var k := clampi(int(u / 2.0), 0, laps.size() - 2)
	var pts: PackedVector3Array = c["pts"]
	var run := 0.0
	for i in pts.size() - 1:
		var seg := Vector2(pts[i + 1].x - pts[i].x, pts[i + 1].z - pts[i].z).length()
		if run + seg >= u:
			return lerpf(float(laps[i]), float(laps[i + 1]), clampf((u - run) / maxf(seg, 0.001), 0.0, 1.0))
		run += seg
	return float(laps[laps.size() - 1])


func _nearest_on(c: Dictionary, p: Vector3) -> Array:
	var pts: PackedVector3Array = c["pts"]
	var best := INF
	var bk := 0
	for k in pts.size():
		var d := Vector2(p.x - pts[k].x, p.z - pts[k].z).length()
		if d < best:
			best = d
			bk = k
	return [bk * 2.0, best]


# --- opponents ---------------------------------------------------------------------------

## A computer driver in a car of this roster id (wheels: blade, hover: skiff) on grid slot `slot`.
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


## Set every difficulty's take rate of every shortcut (a test of the line, not of the dice).
func _force_take(field: Node, rate: float) -> void:
	for k in field.shortcuts.count():
		var take: Dictionary = field.shortcuts.get_cut(k)["take"]
		for diff in ["rookie", "pro", "legend"]:
			take[diff] = rate if diff != "rookie" else 0.0


## The index of a shortcut in the field's list, by id.
func _field_index(field: Node, id: String) -> int:
	for k in field.shortcuts.count():
		if str(field.shortcuts.get_cut(k)["id"]) == id:
			return k
	return 0


func _clear(field: Node) -> void:
	for d in field.drivers.duplicate():
		field.remove_driver(d.id, true)


func _ai_world() -> Array:
	var track: Node3D = TrackLoader.load_track(place, "high")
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


func _ai_checks() -> void:
	Profile.use_memory_only(true)
	# Steps of 1/60 s, as the game runs them, 16 times faster than real time.
	Engine.physics_ticks_per_second = 60 * 16
	Engine.time_scale = 16.0
	var w := _ai_world()
	var view: SubViewport = w[0]
	var track: Node3D = w[1]
	var field: Node = w[2]
	await physics_frame
	await physics_frame
	check(field.shortcuts != null and field.shortcuts.count() == 2, "the field reads the track's shortcuts (%d)" % (field.shortcuts.count() if field.shortcuts != null else 0))
	if not OS.get_cmdline_user_args().has("physics_only"):
		await _sample_checks(field, view)
	if not quick or OS.get_cmdline_user_args().has("physics_only"):
		await _physics_checks(field, view)
	await _found_checks(field, track)
	_map_checks(track)
	await _pause_checks()
	view.queue_free()
	await process_frame
	Engine.physics_ticks_per_second = 480
	Engine.time_scale = 8.0


## Rails, a seeded sample: who decides, how often they take each shortcut, what they gain.
func _sample_checks(field: Node, _view: Node) -> void:
	var specs := []
	for i in 6:
		specs.append(["lw%d" % i, "legend", "blade", i])
	for i in 4:
		specs.append(["pw%d" % i, "pro", "blade", 6 + i])
	for i in 2:
		specs.append(["rw%d" % i, "rookie", "blade", 10 + i])
	for i in 3:
		specs.append(["lh%d" % i, "legend", "skiff", 12 + i])
	specs.append(["rh0", "rookie", "skiff", 15])
	var ds := []
	for sp: Array in specs:
		var d = _make_driver(field, field.get_parent(), sp[0], sp[1], sp[3], sp[2], 100 + ds.size())
		ds.append(d)
	await physics_frame
	for d in ds:
		d.enter_rails()
	field.call("set_racing", true)
	var laps := 7
	var steps := 0
	while steps < 60 * 90 * (laps + 2):
		await physics_frame
		steps += 1
		var all := true
		for d in ds:
			if d.laps_done() < laps:
				all = false
				break
		if all:
			break
	field.call("set_racing", false)
	var tally := {}
	var took_t := []
	var skip_t := []
	var hover_took := []
	var hover_skip := []
	for d in ds:
		var kind := str(d.car.get("drive_type"))
		for row: Array in d.cut_log:
			var key := "%s %s %s" % [d.difficulty, kind, row[0]]
			var rec: Array = tally.get(key, [0, 0])
			rec[0] += 1
			rec[1] += 1 if row[2] else 0
			tally[key] = rec
		# Lap times against the laps it went through the tunnel (the first lap is the standing start).
		var took := {}
		for row: Array in d.cut_log:
			if row[0] == P["covered"]:
				took[row[1]] = row[2]
		if d.difficulty == "legend":
			for n in range(1, mini(d.lap_times.size(), laps)):
				if not took.has(n):
					continue
				if kind == "wheels":
					(took_t if took[n] else skip_t).append(d.lap_times[n])
				else:
					(hover_took if took[n] else hover_skip).append(d.lap_times[n])
	print("  decisions (decided, taken): %s" % str(tally))
	var lw: Array = tally.get("legend wheels %s" % P["covered"], [0, 0])
	var pw: Array = tally.get("pro wheels %s" % P["covered"], [0, 0])
	var lh: Array = tally.get("legend hover %s" % P["hover"], [0, 0])
	check(lw[0] >= 30 and float(lw[1]) / maxf(lw[0], 1.0) >= 0.45 and float(lw[1]) / maxf(lw[0], 1.0) <= 0.75,
			"Legend wheels take the tunnel in roughly 60%% of laps (%d of %d)" % [lw[1], lw[0]])
	check(pw[0] >= 20 and float(pw[1]) / maxf(pw[0], 1.0) >= 0.05 and float(pw[1]) / maxf(pw[0], 1.0) <= 0.4,
			"Pro wheels take the tunnel in roughly 20%% of laps (%d of %d)" % [pw[1], pw[0]])
	check(lh[0] >= 15 and float(lh[1]) / maxf(lh[0], 1.0) >= 0.3 and float(lh[1]) / maxf(lh[0], 1.0) <= 0.9,
			"Legend hover cars take the %s in roughly 60%% of laps (%d of %d)" % [P["hover_name"], lh[1], lh[0]])
	var rookie_cuts := 0
	var wheels_pond := 0
	for d in ds:
		if d.difficulty == "rookie":
			rookie_cuts += d.cut_log.size() + d.cuts_taken.size()
		if str(d.car.get("drive_type")) == "wheels" and (d.cuts_taken.has(P["hover"]) or d.cut_log.any(func(r: Array) -> bool: return r[0] == P["hover"])):
			wheels_pond += 1
	check(rookie_cuts == 0, "Rookie drivers never take a shortcut, wheels or hover (%d)" % rookie_cuts)
	check(wheels_pond == 0, "a wheeled opponent never decides on, or takes, the %s (%d)" % [P["hover_name"], wheels_pond])
	var gain := _mean(skip_t) - _mean(took_t)
	print("  rails: lap with the tunnel %.2f s (%d laps), without %.2f s (%d laps)" % [_mean(took_t), took_t.size(), _mean(skip_t), skip_t.size()])
	check(took_t.size() >= 10 and skip_t.size() >= 6 and gain > 0.5, "on rails a Legend lap through the tunnel is faster than one without (%.2f s gain)" % gain)
	measured["rails_tunnel_gain_s"] = snappedf(gain, 0.01)
	measured["legend_take"] = [lw[1], lw[0]]
	measured["pro_take"] = [pw[1], pw[0]]
	measured["legend_hover_pond_take"] = [lh[1], lh[0]]
	_clear(field)
	await physics_frame


static func _mean(a: Array) -> float:
	if a.is_empty():
		return 0.0
	var t := 0.0
	for v in a:
		t += float(v)
	return t / a.size()


## Physics: forced takes. A lone Legend car through each shortcut against the same laps without; four wheels and a
## hover car together for the entries, the walls, the stalls and the put backs.
func _physics_checks(field: Node, view: Node) -> void:
	for kind: String in ["wheels", "hover"]:
		var car_id: String = CARS[kind]
		var times := {}
		for rate: float in [0.0, 1.0]:
			_force_take(field, rate)
			var d = _make_driver(field, view, "solo", "legend", 0, car_id, 7)
			print("  solo %s take %.0f started" % [kind, rate])
			await physics_frame
			field.call("set_racing", true)
			var steps := 0
			while d.laps_done() < 4 and steps < 60 * 150 * 4:
				await physics_frame
				steps += 1
				if steps % 1200 == 0:
					print("    %d s: lap %d, s %.0f, speed %.1f, cut %d" % [steps / 60, d.laps_done(), d.s, float(d.car.get("speed")), d.cut_index])
			field.call("set_racing", false)
			times[rate] = _mean(d.lap_times.slice(1, 4))
			if rate == 1.0:
				var want := 3 * (2 if kind == "hover" else 1)
				check(d.respawns == 0 and d.max_stall < 3.0 and int(d.cuts_taken.get(P["covered"], 0)) >= 2 and (kind == "wheels" or int(d.cuts_taken.get(P["hover"], 0)) >= 2),
						"%s Legend driver goes through each shortcut it may take, lap after lap, without a put back or a stall (%s, %d respawns, stall %.1f s, wanted %d)" % [
						kind, str(d.cuts_taken), d.respawns, d.max_stall, want])
				check(d.cut_times.all(func(r: Array) -> bool: return float(r[2]) > float(r[1])), "%s driver: every trip through a shortcut ends on the lap again (%s)" % [kind, str(d.cut_times)])
			_clear(field)
			await physics_frame
		var gain := float(times[0.0]) - float(times[1.0])
		print("  physics %s Legend: lap %.2f s, with the shortcuts %.2f s" % [kind, times[0.0], times[1.0]])
		measured["physics_%s_gain_s" % kind] = snappedf(gain, 0.01)
		check(gain > (0.5 if kind == "wheels" else 1.0), "a %s Legend driver gains %.2f s a lap by its shortcuts" % [kind, gain])
	# Together: the entries and the walls.
	_force_take(field, 1.0)
	var group := []
	for i in 4:
		group.append(_make_driver(field, view, "g%d" % i, "legend", i * 2, "blade", 20 + i))
	group.append(_make_driver(field, view, "gh", "legend", 9, "skiff", 30))
	var hits := [0]
	var walls := {}
	var ti := _field_index(field, P["covered"])
	for d in group:
		var dd = d
		dd.car.connect("impacted", func(strength: float) -> void:
			if dd.in_cut() and strength >= 3.0 and not dd.car.get_colliding_bodies().any(func(b: Node) -> bool: return b is RigidBody3D):
				hits[0] += 1
				walls[dd.id] = int(walls.get(dd.id, 0)) + 1)
	await physics_frame
	field.call("set_racing", true)
	var closest := INF
	var simultaneous := 0
	var steps := 0
	while steps < 60 * 120 * 4:
		await physics_frame
		steps += 1
		for a in group.size():
			for b in range(a + 1, group.size()):
				var da = group[a]
				var db = group[b]
				if da.cut_index == ti and db.cut_index == ti and da.cut_u < 45.0 and db.cut_u < 45.0:
					simultaneous += 1
					closest = minf(closest, absf(da.cut_u - db.cut_u))
		var done := true
		for d in group:
			if d.laps_done() < 3:
				done = false
		if done:
			break
	field.call("set_racing", false)
	var stalls := 0.0
	var puts := 0
	var puts_elsewhere := 0
	var taken := 0
	for d in group:
		stalls = maxf(stalls, d.max_stall)
		for line: String in d.respawn_log:
			print("    put back %s: %s" % [d.id, line])
			if (" in %s" % P["covered"]) in line or (" in %s" % P["hover"]) in line:
				puts += 1
			else:
				puts_elsewhere += 1
		taken += int(d.cuts_taken.get(P["covered"], 0)) + int(d.cuts_taken.get(P["hover"], 0))
	print("  together: %d trips, %d wall hits inside, %d put backs inside and %d on the lap, worst stall %.1f s, %d steps with two in the first 45 m of the tunnel, closest %.1f m" % [taken, hits[0], puts, puts_elsewhere, stalls, simultaneous, closest])
	check(taken >= 8 and hits[0] == 0, "five opponents on physics through the shortcuts: no wall hit inside (%d trips, %d hits %s)" % [taken, hits[0], str(walls)])
	check(puts == 0 and stalls < 3.0, "...and no stall or put back inside (%d put backs inside, worst stall %.1f s)" % [puts, stalls])
	check(simultaneous == 0 or closest >= 8.0, "two opponents never go into the tunnel side by side (closest %.1f m over %d steps)" % [closest, simultaneous])
	_clear(field)
	await physics_frame


## A human car through a shortcut: its found key goes into the profile once.
func _found_checks(field: Node, track: Node3D) -> void:
	var profile: RefCounted = Profile.shared()
	profile.call("reset_to_fresh")
	var stub := GDScript.new()
	stub.source_code = "extends RigidBody3D\nvar speed := 30.0\n"
	stub.reload()
	var me := RigidBody3D.new()
	me.set_script(stub)
	me.freeze = true
	me.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	field.get_parent().add_child(me)
	field.call("set_player", me)
	var found: Array = []
	field.shortcut_found.connect(func(key: String, nm: String) -> void: found.append([key, nm]))
	var k := _field_index(field, P["covered"])
	var cut: Dictionary = field.shortcuts.get_cut(k)
	var len: float = field.shortcuts.length_of(k)
	var route := []
	var s0: float = float(cut["s0"])
	var s := s0 - 40.0
	while s < s0:
		route.append(track.call("point_at", s))
		s += 2.0
	var u := 0.0
	while u < len:
		route.append(field.shortcuts.point_at(k, u))
		u += 2.0
	s = float(cut["s1"])
	while s < float(cut["s1"]) + 40.0:
		route.append(track.call("point_at", s))
		s += 2.0
	# Half way in and out again does not count.
	for pass_i in 2:
		var upto: int = route.size() if pass_i == 1 else 40 + int(len / 2.0 * 0.5)
		for i in upto:
			me.global_position = route[i] + Vector3(0, 0.6, 0)
			field.call("_physics_process", STEP)
		for i in 5:
			me.global_position = track.call("point_at", s0 - 200.0) + Vector3(0, 0.6, 0)
			field.call("_physics_process", STEP)
		if pass_i == 0:
			check(found.is_empty() and (profile.get("data") as Dictionary)["shortcuts_found"].is_empty(), "turning back half way through the %s does not find it" % P["covered_name"])
	check(found.size() == 1 and found[0][1] == P["covered_name"] and (profile.get("data") as Dictionary)["shortcuts_found"] == [cut["key"]],
			"a human car through the %s end to end writes its found key (%s)" % [P["covered_name"], str(found)])
	# Again: written once.
	for i in route.size():
		me.global_position = route[i] + Vector3(0, 0.6, 0)
		field.call("_physics_process", STEP)
	me.global_position = track.call("point_at", s0 - 200.0) + Vector3(0, 0.6, 0)
	field.call("_physics_process", STEP)
	check(found.size() == 1 and (profile.get("data") as Dictionary)["shortcuts_found"].size() == 1, "the key is written once however often it is driven")
	field.call("set_player", null)
	me.queue_free()


## The map hides a shortcut until its found key is in the profile, then draws it.
func _map_checks(track: Node3D) -> void:
	var profile: RefCounted = Profile.shared()
	profile.call("reset_to_fresh")
	var stub := GDScript.new()
	stub.source_code = "extends Node\nvar track\nvar cars := []\n"
	stub.reload()
	var mgr := Node.new()
	mgr.set_script(stub)
	mgr.set("track", track)
	root.add_child(mgr)
	var map := RaceMap.new()
	map.size = Vector2(200, 200)
	root.add_child(map)
	map.call("bind", mgr, {})
	check(map.call("drawn_cut_ids") == [], "the map draws no shortcut before one is found")
	var key_c := "shortcuts_found/%s/%s" % [place, P["covered"]]
	var key_h := "shortcuts_found/%s/%s" % [place, P["hover"]]
	(profile.get("data") as Dictionary)["shortcuts_found"] = [key_c]
	check(map.call("drawn_cut_ids") == [P["covered"]], "...and draws the %s once its key is in the profile, not the %s" % [P["covered_name"], P["hover_name"]])
	(profile.get("data") as Dictionary)["shortcuts_found"] = [key_c, key_h]
	check((map.call("drawn_cut_ids") as Array).size() == 2, "...and both when both are found")
	profile.call("reset_to_fresh")
	map.queue_free()
	mgr.queue_free()


## The pause screen's song line and Next song button (race/pause_menu.gd), against a stand in for the audio node.
func _pause_checks() -> void:
	var stub := GDScript.new()
	stub.source_code = "extends Node\nvar title := 'Harbour Lights'\nvar can_skip := true\nvar skips := 0\nfunc music_track() -> Dictionary:\n\treturn {} if title == '' else {'id': 'x', 'title': title, 'genre': 'Synthwave', 'plays': 'race'}\nfunc music_mode() -> String:\n\treturn 'race'\nfunc music_next() -> bool:\n\tskips += 1\n\tif can_skip:\n\t\ttitle = 'Night Run'\n\treturn can_skip\n"
	stub.reload()
	var audio := Node.new()
	audio.set_script(stub)
	audio.add_to_group("unleashed_audio")
	root.add_child(audio)
	var menu := PauseMenu.new()
	root.add_child(menu)
	await process_frame
	await process_frame
	var line := menu.find_child("NowPlaying", true, false) as Label
	var next := menu.find_child("NextSong", true, false) as Button
	check(line != null and line.text == "Now playing: Harbour Lights \u00b7 Synthwave", "the pause screen says what is playing (%s)" % (line.text if line != null else "no line"))
	check(next != null and next.visible and next.custom_minimum_size.y >= 48.0, "...with a Next song button at least 48 dp tall")
	for id: String in ["resume", "restart", "settings", "leave"]:
		check(menu.buttons.has(id) and (menu.buttons[id] as Button).custom_minimum_size.y >= 48.0, "...and the %s button keeps its 48 dp" % id)
	# A phone held sideways (915 x 412): every button whole inside the view.
	var old_size := root.size
	root.size = Vector2i(915, 412)
	await process_frame
	await process_frame
	var view_rect := root.get_visible_rect()
	var cut_off := 0
	for id: String in menu.buttons:
		var b := menu.buttons[id] as Button
		if b.visible:
			var r := b.get_global_rect()
			var scale_k: float = (menu.get("_root") as Control).scale.x
			var rr := Rect2(r.position * scale_k if false else r.position, r.size)
			if rr.position.y < -0.5 or rr.end.y > view_rect.size.y + 0.5 or rr.position.x < -0.5 or rr.end.x > view_rect.size.x + 0.5:
				cut_off += 1
	check(cut_off == 0, "on a 915 x 412 phone screen every pause button is whole inside the view (%d cut off)" % cut_off)
	root.size = old_size
	next.pressed.emit()
	check(audio.get("skips") == 1 and line.text == "Now playing: Night Run \u00b7 Synthwave" and next.visible, "Next song asks the audio for another song and shows it")
	audio.set("can_skip", false)
	next.pressed.emit()
	check(not next.visible, "Next song is hidden once there is nothing to skip to")
	menu.queue_free()
	audio.set("title", "")
	var quiet := PauseMenu.new()
	root.add_child(quiet)
	await process_frame
	check(quiet.find_child("NowPlaying", true, false) == null and quiet.find_child("NextSong", true, false) == null, "no song playing: no line and no button")
	quiet.queue_free()
	audio.queue_free()
	await process_frame
