extends RefCounted
## A track's declared shortcuts (track.json "shortcuts") as the computer drivers use them: each
## cut's centre line with the distance along it, the lap distance each point stands for, a speed
## per point for each drive type, its put back points and who may take it. All lookups are plain
## arrays and a local search, cheap enough to run every physics step for every driver.
##
##   var cuts := Shortcuts.for_track(track_node)      # empty when the track declares none
##   cuts.allowed(k, "wheels", "legend")              # drive type and difficulty may take cut k
##   cuts.project(k, position, hint_u)                # [u, distance to the line, lap distance]
##   cuts.locate(position, past_edge, hint_cut)       # [k, u, distance] for a car inside a cut, else []

const RANK := {"rookie": 0, "pro": 1, "legend": 2}
## A car this far from a cut's centre line (beyond its half width) is no longer in it (m).
const LOST := 4.0

var cuts: Array = []
var length := 0.0

static var _cache := {}


static func for_track(track_node: Node) -> RefCounted:
	var script: GDScript = load("res://games/unleashed/ai/shortcuts.gd")
	var made: RefCounted = script.new()
	var raw: Array = []
	if track_node != null:
		if track_node.has_meta("shortcuts"):
			raw = track_node.get_meta("shortcuts")
		elif "track_id" in track_node:
			var path := "res://games/unleashed/tracks/%s/track.json" % str(track_node.get("track_id"))
			if not _cache.has(path):
				var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
				_cache[path] = (data as Dictionary).get("shortcuts", []) if data is Dictionary else []
			raw = _cache[path]
		made.set("length", float(track_node.get("length")) if "length" in track_node else 0.0)
	made.call("_build", raw)
	return made


func _build(raw: Array) -> void:
	for sc: Dictionary in raw:
		var pts := PackedVector3Array()
		var us := PackedFloat32Array()
		var run := 0.0
		var box := Rect2()
		for row: Array in sc.get("centre", []):
			var p := Vector3(float(row[0]), float(row[1]), float(row[2]))
			if not pts.is_empty():
				run += Vector2(p.x, p.z).distance_to(Vector2(pts[pts.size() - 1].x, pts[pts.size() - 1].z))
			box = Rect2(p.x, p.z, 0, 0) if pts.is_empty() else box.expand(Vector2(p.x, p.z))
			pts.append(p)
			us.append(run)
		var laps := PackedFloat32Array(sc.get("lap_s", []))
		if pts.size() < 3 or laps.size() != pts.size():
			continue
		var ai: Dictionary = sc.get("ai", {})
		var half := float(sc.get("width_m", 8.0)) * 0.5 + 0.5
		var cut := {"id": str(sc.get("id", "")), "name": str(sc.get("name", "")), "pts": pts, "u": us, "lap": laps,
				"len": run, "half": half, "box": box.grow(half + 2.0), "s0": float(sc.get("entry_s", laps[0])),
				"s1": float(sc.get("exit_s", laps[laps.size() - 1])), "types": sc.get("drive_types", ["wheels", "hover"]),
				"min_rank": int(RANK.get(str(ai.get("min_difficulty", "pro")), 1)),
				"take": ai.get("take_rate", {}), "key": str(sc.get("map_found_key", "")),
				"speed": _ms(sc.get("speed_kmh", [])), "hover_speed": _ms(sc.get("hover_speed_kmh", sc.get("speed_kmh", []))),
				"respawns": []}
		var rs: Array = []
		for r: Array in sc.get("respawns", []):
			var rp := Vector3(float(r[0]), float(r[1]), float(r[2]))
			var pr := _project(cut, rp, -1.0)
			rs.append({"pos": rp, "u": pr[0]})
		rs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["u"] < b["u"])
		cut["respawns"] = rs
		cuts.append(cut)


static func _ms(kmh: Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for v in kmh:
		out.append(float(v) / 3.6)
	return out


func is_empty() -> bool:
	return cuts.is_empty()


func count() -> int:
	return cuts.size()


func get_cut(k: int) -> Dictionary:
	return cuts[k]


## May a driver of this drive type and difficulty take cut k at all?
func allowed(k: int, drive_type: String, difficulty: String) -> bool:
	var c: Dictionary = cuts[k]
	return drive_type in (c["types"] as Array) and int(RANK.get(difficulty, 0)) >= int(c["min_rank"])


func take_rate(k: int, difficulty: String) -> float:
	return float((cuts[k]["take"] as Dictionary).get(difficulty, 0.0))


## Nearest point of cut c to pos on its centre line, searched around hint_u (the whole line if the
## hint is negative or the local answer is far): [u, distance, lap distance].
func project(k: int, pos: Vector3, hint_u: float = -1.0) -> Array:
	return _project(cuts[k], pos, hint_u)


static func _project(c: Dictionary, pos: Vector3, hint_u: float) -> Array:
	var pts: PackedVector3Array = c["pts"]
	var us: PackedFloat32Array = c["u"]
	var laps: PackedFloat32Array = c["lap"]
	var lo := 0
	var hi := pts.size() - 2
	if hint_u >= 0.0:
		lo = maxi(_index_at(us, hint_u - 14.0), 0)
		hi = mini(_index_at(us, hint_u + 28.0), pts.size() - 2)
	var best := INF
	var best_u := 0.0
	var best_s := 0.0
	for pass_i in 2:
		for i in range(lo, hi + 1):
			var ab := Vector2(pts[i + 1].x - pts[i].x, pts[i + 1].z - pts[i].z)
			var ap := Vector2(pos.x - pts[i].x, pos.z - pts[i].z)
			var f := clampf(ap.dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
			var d2 := (ap - ab * f).length_squared()
			if d2 < best:
				best = d2
				best_u = lerpf(us[i], us[i + 1], f)
				best_s = lerpf(laps[i], laps[i + 1], f)
		# A local answer that is far from the line (after a put back): look at the whole line.
		if pass_i == 0 and hint_u >= 0.0 and best > 9.0 * 9.0:
			lo = 0
			hi = pts.size() - 2
		else:
			break
	return [best_u, sqrt(best), best_s]


static func _index_at(us: PackedFloat32Array, u: float) -> int:
	var lo := 0
	var hi := us.size() - 1
	while lo < hi:
		var mid := (lo + hi + 1) >> 1
		if us[mid] <= u:
			lo = mid
		else:
			hi = mid - 1
	return lo


func _lerp_at(c: Dictionary, u: float) -> Array:
	var us: PackedFloat32Array = c["u"]
	var i := clampi(_index_at(us, u), 0, us.size() - 2)
	var f := clampf((u - us[i]) / maxf(us[i + 1] - us[i], 0.001), 0.0, 1.0)
	return [i, f]


func point_at(k: int, u: float) -> Vector3:
	var c: Dictionary = cuts[k]
	var a := _lerp_at(c, u)
	var pts: PackedVector3Array = c["pts"]
	return pts[a[0]].lerp(pts[a[0] + 1], a[1])


func tangent_at(k: int, u: float) -> Vector3:
	var c: Dictionary = cuts[k]
	var a := _lerp_at(c, u)
	var pts: PackedVector3Array = c["pts"]
	var t: Vector3 = pts[a[0] + 1] - pts[a[0]]
	t.y = 0.0
	return t.normalized() if t.length() > 0.001 else Vector3.FORWARD


func lap_at(k: int, u: float) -> float:
	var c: Dictionary = cuts[k]
	var a := _lerp_at(c, u)
	var laps: PackedFloat32Array = c["lap"]
	return lerpf(laps[a[0]], laps[a[0] + 1], a[1])


## Planned speed (m/s) of a car of this drive type at u along cut k (benchmark pace, not scaled).
func speed_at(k: int, u: float, drive_type: String) -> float:
	var c: Dictionary = cuts[k]
	var arr: PackedFloat32Array = c["hover_speed"] if drive_type == "hover" else c["speed"]
	if arr.is_empty():
		return 30.0
	var a := _lerp_at(c, u)
	var i := mini(a[0], arr.size() - 2)
	return lerpf(arr[i], arr[i + 1], a[1])


func length_of(k: int) -> float:
	return float(cuts[k]["len"])


## Signed distance of pos from cut k's centre line at u (+ = left of travel).
func lateral_at(k: int, pos: Vector3, u: float) -> float:
	var rel := pos - point_at(k, u)
	rel.y = 0.0
	var t := tangent_at(k, u)
	return rel.dot(Vector3.UP.cross(t).normalized())


## The put back point for a car at u in cut k: the nearest of the cut's points behind it (the first if
## none): [position, direction, u].
func respawn_for(k: int, u: float) -> Array:
	var rs: Array = cuts[k]["respawns"]
	var pick: Dictionary = rs[0]
	for r: Dictionary in rs:
		if float(r["u"]) <= u - 1.0:
			pick = r
	var ru := float(pick["u"])
	return [pick["pos"], tangent_at(k, ru), ru]


## A car inside one of the cuts, by the same rule the race rules use (race_manager.gd _cut_at): beyond
## the barrier line (1.7 m past the road's edge) and within the walls. [k, u, distance to the line]; else [].
func locate(pos: Vector3, past_edge: float, hint_cut: int = -1, hint_u: float = -1.0) -> Array:
	if cuts.is_empty() or past_edge <= 1.7:
		return []
	for k in cuts.size():
		var c: Dictionary = cuts[k]
		if not (c["box"] as Rect2).has_point(Vector2(pos.x, pos.z)):
			continue
		var p := _project(c, pos, hint_u if k == hint_cut else -1.0)
		var u: float = p[0]
		if p[1] > float(c["half"]) + 1.0 or u <= 0.5 or u >= float(c["len"]) - 0.5:
			continue
		return [k, u, p[1]]
	return []
