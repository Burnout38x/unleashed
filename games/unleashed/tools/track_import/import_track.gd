extends SceneTree
## Writes tracks/<id>/track.json (DESIGN.md section 9, format 1) from the
## imported track scene tracks/<id>/track.glb.
##   godot --headless --path <project> --script res://games/unleashed/tools/track_import/import_track.gd -- saltline
##
## Reads from the scene: the edge loop line_centre (and line_race when there),
## the empties spawn_NN, gate_NN, cam_NN, and the -colonly collision named by
## surface. Writes:
##   centre       [[x, y, z, width]] every ~2 m from the start line in the
##                direction of travel; z is the road surface (a ray cast down
##                on road_asphalt); width is measured by ray casts across the
##                road_asphalt surface (edge line to edge line)
##   length_m     the loop length
##   race         per centre sample, metres left (+) of centre to line_race
##   speed_kmh    per centre sample, from the racing line's curvature: lateral
##                grip 17.5 m/s^2, top 216 km/h, braking 12 and acceleration
##                7 m/s^2 (the Track API's own profile constants)
##   checkpoints  s every 100 m (0 = start line)
##   gates        s of each gate_NN (Supply Gates), in lap order
##   spawns       [x, y, z, yaw degrees about +Y, 0 = facing -Z]
##   cams         [x, y, z, s]: a trackside camera and the s it looks at
##   blocked_shortcuts, traffic: empty unless the track adds them
## plus "name", "variants" (scene per tier) and "place" (sun, sky) extras.
## The start line is 8 m (one grid row) ahead of spawn_00.

const TRACKS := "res://games/unleashed/tracks/"
const STEP := 2.0
const LAT_ACCEL := 17.5
const TOP := 60.0
const BRAKE := 12.0
const ACCEL := 7.0

var id := "saltline"
var scene_root: Node3D


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		id = args[0]
	var packed := load(TRACKS + id + "/track.glb") as PackedScene
	if packed == null:
		push_error("import_track: cannot load track.glb for %s" % id)
		quit(1)
		return
	scene_root = packed.instantiate()
	scene_root.set_script(null)
	root.add_child(scene_root)
	_run.call_deferred()


func _run() -> void:
	await physics_frame
	await physics_frame
	var out := build(scene_root)
	if out.is_empty():
		quit(1)
		return
	var path := TRACKS + id + "/track.json"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "", false))
	f.close()
	print("import_track: wrote %s: %.1f m, %d samples, %d spawns, %d gates, %d cams" % [
		path, out["length_m"], out["centre"].size(), out["spawns"].size(), out["gates"].size(), out["cams"].size()])
	quit(0)


func _find(node: Node, prefix: String, out: Array) -> void:
	if String(node.name).begins_with(prefix):
		out.append(node)
	for c in node.get_children():
		_find(c, prefix, out)


func _line_points(name: String) -> PackedVector3Array:
	var found: Array = []
	_find(scene_root, name, found)
	if found.is_empty() or not found[0] is MeshInstance3D:
		return PackedVector3Array()
	var mi: MeshInstance3D = found[0]
	var arrays := mi.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	var xf := mi.global_transform
	# chain the edges into one loop
	var nb := {}
	if idx.is_empty():
		for k in verts.size():
			idx.append(k)
			idx.append((k + 1) % verts.size())
	for k in range(0, idx.size(), 2):
		var a := idx[k]
		var b := idx[k + 1]
		nb[a] = nb.get(a, []) + [b]
		nb[b] = nb.get(b, []) + [a]
	var loop := PackedVector3Array()
	var prev := -1
	var cur := idx[0]
	var seen := {}
	while not seen.has(cur):
		seen[cur] = true
		loop.append(xf * verts[cur])
		var nxt := -1
		for c: int in nb.get(cur, []):
			if c != prev and not seen.has(c):
				nxt = c
				break
		if nxt < 0:
			break
		prev = cur
		cur = nxt
	return loop


func build(scene: Node3D) -> Dictionary:
	var raw := _line_points("line_centre")
	if raw.size() < 10:
		push_error("import_track: no line_centre edge loop")
		return {}
	var spawns: Array = []
	_find(scene, "spawn_", spawns)
	spawns.sort_custom(func(a, b): return String(a.name) < String(b.name))
	if spawns.is_empty():
		push_error("import_track: no spawn empties")
		return {}
	var s0: Node3D = spawns[0]
	var fwd0 := -s0.global_transform.basis.z
	var line_pt := s0.global_position + fwd0 * 8.0
	# start at the raw point nearest the start line, run in the spawn's direction
	var n := raw.size()
	var best := 0
	for k in n:
		if raw[k].distance_squared_to(line_pt) < raw[best].distance_squared_to(line_pt):
			best = k
	var ordered := PackedVector3Array()
	var dir := 1 if (raw[(best + 1) % n] - raw[best]).dot(fwd0) > 0.0 else -1
	for k in n:
		ordered.append(raw[posmod(best + dir * k, n)])
	var total := 0.0
	for k in n:
		total += ordered[k].distance_to(ordered[(k + 1) % n])
	var count := int(round(total / STEP))
	var step := total / count
	var pts := _resample(ordered, total, count)
	var space := scene.get_world_3d().direct_space_state
	var centre: Array = []
	var lefts: Array[Vector3] = []
	var tangents: Array[Vector3] = []
	for i in count:
		var t := (pts[(i + 1) % count] - pts[(i - 1 + count) % count]).normalized()
		tangents.append(t)
		var left := Vector3.UP.cross(t).normalized()
		lefts.append(left)
		var hit := _ray(space, pts[i])
		var y: float = hit.position.y if not hit.is_empty() else pts[i].y
		var wl := _edge(space, pts[i], left)
		var wr := _edge(space, pts[i], -left)
		centre.append([_r(pts[i].x), _r(y), _r(pts[i].z), _r(wl + wr)])
	# racing line offsets
	var race: Array = []
	var race_pts := _line_points("line_race")
	if race_pts.size() > 10:
		var j := 0
		var m := race_pts.size()
		# find the race point nearest the first sample, then walk forward
		for k in m:
			if race_pts[k].distance_squared_to(pts[0]) < race_pts[j].distance_squared_to(pts[0]):
				j = k
		var rdir := 1 if (race_pts[(j + 1) % m] - race_pts[j]).dot(tangents[0]) > 0.0 else -1
		for i in count:
			var bj := j
			for d in range(-6, 12):
				var c := posmod(j + rdir * d, m)
				if race_pts[c].distance_squared_to(pts[i]) < race_pts[bj].distance_squared_to(pts[i]):
					bj = c
			j = bj
			race.append(_r((race_pts[bj] - pts[i]).dot(lefts[i])))
	# speed profile from the racing line's curvature
	var line := PackedVector3Array()
	for i in count:
		line.append(pts[i] + lefts[i] * (float(race[i]) if race.size() == count else 0.0))
	var speed := _speed_profile(line, step)
	var speed_kmh: Array = []
	for v in speed:
		speed_kmh.append(_r(v * 3.6))
	var checkpoints: Array = []
	var cs := 0.0
	while cs < total - 50.0:
		checkpoints.append(_r(cs))
		cs += 100.0
	var gates: Array = []
	var gnodes: Array = []
	_find(scene, "gate_", gnodes)
	gnodes.sort_custom(func(a, b): return String(a.name) < String(b.name))
	for g: Node3D in gnodes:
		gates.append(_r(_nearest_s(pts, g.global_position, step)))
	var spawn_rows: Array = []
	for sp: Node3D in spawns:
		var f := -sp.global_transform.basis.z
		var yaw := rad_to_deg(atan2(-f.x, -f.z))
		var p := sp.global_position
		var hit := _ray(space, p)
		if not hit.is_empty():
			p.y = hit.position.y
		spawn_rows.append([_r(p.x), _r(p.y), _r(p.z), _r(yaw)])
	var cams: Array = []
	var cnodes: Array = []
	_find(scene, "cam_", cnodes)
	cnodes.sort_custom(func(a, b): return String(a.name) < String(b.name))
	for c: Node3D in cnodes:
		var o := c.global_position
		var d := -c.global_transform.basis.z
		var bi := 0
		var bd := INF
		for i in count:
			var v := pts[i] - o
			var along := v.dot(d)
			if along <= 0.0:
				continue
			var dist := (v - d * along).length()
			if dist < bd:
				bd = dist
				bi = i
		cams.append([_r(o.x), _r(o.y), _r(o.z), _r(bi * step)])
	var out := {
		"format": 1, "id": id, "length_m": _r(total), "centre": centre, "race": race,
		"speed_kmh": speed_kmh, "checkpoints": checkpoints, "spawns": spawn_rows, "gates": gates,
		"cams": cams, "blocked_shortcuts": [], "traffic": [],
	}
	var place_path := TRACKS + id + "/place.json"
	if FileAccess.file_exists(place_path):
		var place: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(place_path))
		out["name"] = "Saltline Causeway" if id == "saltline" else id.capitalize()
		out["place"] = {"sun_dir": place.get("sun_dir", []), "sections": place.get("sections", [])}
	var variants := {"high": "track.glb"}
	if ResourceLoader.exists(TRACKS + id + "/track_low.glb"):
		variants["low"] = "track_low.glb"
	out["variants"] = variants
	return out


static func _r(v: float) -> float:
	return snappedf(v, 0.001)


func _resample(p: PackedVector3Array, total: float, count: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	var n := p.size()
	var seg := 0
	var acc := 0.0
	var step := total / count
	for i in count:
		var s := i * step
		while acc + p[seg].distance_to(p[(seg + 1) % n]) < s and seg < n - 1:
			acc += p[seg].distance_to(p[(seg + 1) % n])
			seg += 1
		var ln := p[seg].distance_to(p[(seg + 1) % n])
		out.append(p[seg].lerp(p[(seg + 1) % n], clampf((s - acc) / maxf(ln, 1e-6), 0.0, 1.0)))
	return out


func _ray(space: PhysicsDirectSpaceState3D, p: Vector3, want_prefix := "road_") -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 4.0, p - Vector3.UP * 6.0)
	var hit := space.intersect_ray(q)
	if hit.is_empty() or not String(hit.collider.name).begins_with(want_prefix):
		return {}
	return hit


func _surface(space: PhysicsDirectSpaceState3D, p: Vector3) -> String:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 4.0, p - Vector3.UP * 6.0)
	var hit := space.intersect_ray(q)
	return "" if hit.is_empty() else String(hit.collider.name)


## Distance from the centre to the edge of road_asphalt along dir.
func _edge(space: PhysicsDirectSpaceState3D, p: Vector3, dir: Vector3) -> float:
	var lo := 1.0
	var hi := 12.0
	for _k in 14:
		var mid := (lo + hi) * 0.5
		if _surface(space, p + dir * mid).begins_with("road_asphalt"):
			lo = mid
		else:
			hi = mid
	return lo


func _nearest_s(pts: PackedVector3Array, pos: Vector3, step: float) -> float:
	var bi := 0
	for i in pts.size():
		if pts[i].distance_squared_to(pos) < pts[bi].distance_squared_to(pos):
			bi = i
	return bi * step


func _speed_profile(line: PackedVector3Array, step: float) -> PackedFloat32Array:
	var n := line.size()
	var w := maxi(2, int(round(8.0 / step)))
	var v := PackedFloat32Array()
	v.resize(n)
	for i in n:
		var a := line[posmod(i - w, n)]
		var b := line[i]
		var c := line[(i + w) % n]
		# curvature of the circle through three points, in plan
		var a2 := Vector2(a.x, a.z)
		var b2 := Vector2(b.x, b.z)
		var c2 := Vector2(c.x, c.z)
		var cross := absf((b2 - a2).cross(c2 - a2))
		var k := 2.0 * cross / maxf(a2.distance_to(b2) * b2.distance_to(c2) * c2.distance_to(a2), 1e-6)
		v[i] = minf(TOP, sqrt(LAT_ACCEL / maxf(k, 1e-6)))
	for _pass in 2:
		for i in range(1, n * 2):
			var p := (i - 1) % n
			var q := i % n
			v[q] = minf(v[q], sqrt(v[p] * v[p] + 2.0 * ACCEL * step))
		for i in range(n * 2, 0, -1):
			var p := i % n
			var q := (i - 1) % n
			v[q] = minf(v[q], sqrt(v[p] * v[p] + 2.0 * BRAKE * step))
	return v
