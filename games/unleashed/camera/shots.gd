extends RefCounted
## The pre race shots as data, built from the track and the grid so they work
## on any track with no hand placement, and checked against the world before
## they play. Used by camera/intro.gd; tests read it directly.
##
##   const Shots := preload("res://games/unleashed/camera/shots.gd")
##   var list: Array = Shots.build(track, cars, player_car, start_pose, start_fov, space, opts)
##   var pose: Dictionary = Shots.pose_at(shot, u, time)      # {transform, fov}
##
## A shot is a Dictionary:
##   name    "establish", "grid" or "settle"
##   dur     seconds
##   eye     PackedVector3Array: points the eye passes through (a smooth curve)
##   look    PackedVector3Array: points it looks at, over the same span
##   fov     Vector2(from, to), vertical degrees
##   ease    "linear", "in", "out", "inout" or "gentle" (rig_math.gd ease_by)
##   drift   handheld drift (degrees of slow wander; 0 = locked off)
##   settle  true on the last shot: its final frame is exactly `end` (the
##           chase camera's starting pose) and its drift fades to nothing
##   end     Transform3D (settle shots), end_fov float
##   kind    how it was made ("trackside", "crane", "override", "orbit", "crane_over", "push", "safe")
##   ok      true when every sample passed the world check
##
## The establishing shot comes from, in order: tracks/<id>/intro.json
## (format below), the trackside camera nearest the grid with a clear view of
## it (track.json "cams" [x, y, z, s]), or a crane move along the racing line.
## A shot whose path touches geometry is replaced by the next way of making
## it, and finally by a safe high shot over the grid.
##
## tracks/<id>/intro.json (optional, read only):
##   {"establish": {"eye": [[x, y, z], ...], "look": [[x, y, z], ...],
##                  "dur": 3.0, "fov": [56, 50], "ease": "gentle"},
##    "grid_side": "left" | "right",      # which side the grid pan runs on
##    "trackside": false}                 # never use a trackside camera here

const RigMath := preload("res://games/unleashed/camera/rig_math.gd")

const WORLD_LAYER := 1
const CAR_LAYER := 2
## Samples checked along each path, and the clearance kept round the eye (m).
const SAMPLES := 40
const CLEARANCE := 0.35
## A view with walls closer than this in much of it is refused (m).
const VIEW_CLEAR := 14.0
## Shot lengths (s): full sequence, the short one (second time in a session), split screen.
const FULL := {"establish": 3.2, "grid": 2.6, "settle": 2.6}
const SHORT_SETTLE := 3.0
const SPLIT_ESTABLISH := 2.0
const PIVOT := 0.6


## Every shot of the sequence, checked. cars: car nodes in grid order or any
## order (Node3D). opts: short, split, track_id, override (Dictionary from
## intro.json), cams (Array, replaces the track's), rival (Node3D).
static func build(track: Node3D, cars: Array, player: Node3D, start_xf: Transform3D, start_fov: float,
		space: PhysicsDirectSpaceState3D, opts: Dictionary = {}) -> Array:
	var info := grid_info(track, cars, player)
	var out: Array = []
	if bool(opts.get("split", false)):
		var e := trim(establish(track, info, space, opts), 0.45)
		if not check(e, space, info):
			e = _safe(info, SPLIT_ESTABLISH, "establish")
		e["dur"] = SPLIT_ESTABLISH
		out.append(e)
		return out
	if bool(opts.get("short", false)):
		var s := settle(info, start_xf, start_fov, space, SHORT_SETTLE, true)
		out.append(s)
		return out
	out.append(establish(track, info, space, opts))
	out.append(grid_pan(track, info, space, opts))
	out.append(settle(info, start_xf, start_fov, space, FULL["settle"], false))
	return out


## Facts about the grid: its front and back, the player's place and side.
static func grid_info(track: Node3D, cars: Array, player: Node3D) -> Dictionary:
	var length := float(track.get("length"))
	var nodes: Array = []
	for c: Variant in cars:
		var n: Variant = c
		if c is Object and not (c is Node3D) and (c as Object).get("node") is Node3D:
			n = (c as Object).get("node")
		if n is Node3D:
			nodes.append(n)
	if player != null and not nodes.has(player):
		nodes.append(player)
	var ps: float = track.call("nearest_s", player.global_position, -1.0) if player != null else 0.0
	var centre := Vector3.ZERO
	var ahead := 0.0
	var behind := 0.0
	var front_s := ps
	for n: Node3D in nodes:
		centre += n.global_position
		var d := wrapf(float(track.call("nearest_s", n.global_position, ps)) - ps, -length * 0.5, length * 0.5)
		if d > ahead:
			ahead = d
			front_s = ps + d
		behind = minf(behind, d)
	centre /= maxf(nodes.size(), 1)
	var lateral := float(track.call("lateral_at", player.global_position, ps)) if player != null else 0.0
	var fwd: Vector3 = track.call("tangent_at", ps)
	fwd.y = 0.0
	return {"length": length, "cars": nodes, "player": player, "player_s": ps, "front_s": front_s,
			"back_s": ps + behind, "centre": centre, "lateral": lateral, "side": 1.0 if lateral >= 0.0 else -1.0,
			"fwd": fwd.normalized(), "ground": _ground_of(player)}


static func _ground_of(car: Node3D) -> float:
	if car == null:
		return 0.0
	var ride := float(car.call("ride_height")) if car.has_method("ride_height") else 0.0
	return car.global_position.y - ride


static func _road(track: Node3D, s: float, lateral: float, up: float, space: PhysicsDirectSpaceState3D) -> Vector3:
	var p: Vector3 = track.call("point_at", s)
	p += (track.call("left_at", s) as Vector3) * lateral
	var y := float(track.call("height_at", s))
	if space != null:
		var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, y + 30.0, p.z), Vector3(p.x, y - 30.0, p.z), WORLD_LAYER)
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			y = float((hit["position"] as Vector3).y)
	return Vector3(p.x, y + up, p.z)


static func _shot(shot_name: String, kind: String, dur: float, eye: Array, look: Array, fov: Vector2, ease: String, drift: float) -> Dictionary:
	return {"name": shot_name, "kind": kind, "dur": dur, "eye": PackedVector3Array(eye), "look": PackedVector3Array(look),
			"fov": fov, "ease": ease, "drift": drift, "settle": false, "ok": true}


# --- Shot 1: the place ---------------------------------------------------------------------

static func establish(track: Node3D, info: Dictionary, space: PhysicsDirectSpaceState3D, opts: Dictionary) -> Dictionary:
	var dur := float(FULL["establish"])
	var candidates: Array = []
	var ov: Dictionary = opts.get("override", {})
	if ov.get("establish") is Dictionary:
		var e: Dictionary = ov["establish"]
		var eye: Array = []
		var look: Array = []
		for p: Array in e.get("eye", []):
			eye.append(Vector3(float(p[0]), float(p[1]), float(p[2])))
		for p: Array in e.get("look", []):
			look.append(Vector3(float(p[0]), float(p[1]), float(p[2])))
		var f: Array = e.get("fov", [54.0, 50.0])
		if eye.size() >= 2 and look.size() >= 1:
			candidates.append(_shot("establish", "override", float(e.get("dur", dur)), eye, look,
					Vector2(float(f[0]), float(f[1])), str(e.get("ease", "gentle")), 0.35))
	for side: float in [info["side"], -float(info["side"])]:
		for lift: float in [1.0, 1.6]:
			candidates.append(_crane(track, info, space, dur, side, lift))
	var cams: Array = opts.get("cams", (track.get("extra") as Dictionary).get("cams", []) if track.get("extra") is Dictionary else [])
	if ov.get("trackside", true) != false:
		var t := _trackside(track, info, cams, space, dur)
		if not t.is_empty():
			candidates.append(t)
	for c: Dictionary in candidates:
		if check(c, space, info):
			return c
	return _safe(info, dur, "establish")


## The trackside camera nearest the grid (by distance along the lap) that
## sees the grid: a slow push in that pans from the road ahead onto the grid.
static func _trackside(track: Node3D, info: Dictionary, cams: Array, space: PhysicsDirectSpaceState3D, dur: float) -> Dictionary:
	var centre: Vector3 = info["centre"]
	var best: Array = []
	var best_d := 1e9
	for c: Variant in cams:
		if not (c is Array) or (c as Array).size() < 4:
			continue
		var pos := Vector3(float(c[0]), float(c[1]), float(c[2]))
		var gap := pos.distance_to(centre)
		if gap < 15.0 or gap > 140.0:
			continue
		if space != null:
			var q := PhysicsRayQueryParameters3D.create(pos, centre + Vector3.UP * 1.0, WORLD_LAYER)
			if not space.intersect_ray(q).is_empty():
				continue
		if gap < best_d:
			best_d = gap
			best = [pos, float(c[3])]
	if best.is_empty():
		return {}
	var pos: Vector3 = best[0]
	var to := (centre - pos)
	var push := to.normalized() * minf(to.length() * 0.18, 14.0)
	var start_look := _road(track, float(info["front_s"]) + 70.0, 0.0, 2.0, space)
	var mid_look := _road(track, float(info["front_s"]) + 25.0, 0.0, 1.2, space)
	return _shot("establish", "trackside", dur, [pos, pos + push * 0.55 + Vector3.UP * 0.3, pos + push],
			[start_look, mid_look, centre + Vector3.UP * 0.8], Vector2(52.0, 44.0), "gentle", 0.3)


## A crane move along the racing line ahead of the grid: high and wide,
## sweeping in and down toward the front of the grid as it turns onto it.
static func _crane(track: Node3D, info: Dictionary, space: PhysicsDirectSpaceState3D, dur: float, side: float, lift: float) -> Dictionary:
	var fs := float(info["front_s"])
	var eye := [
		_road(track, fs + 95.0, side * 19.0, 16.0 * lift, space),
		_road(track, fs + 58.0, side * 14.0, 10.5 * lift, space),
		_road(track, fs + 26.0, side * 9.0, 6.5 * lift, space),
	]
	var centre: Vector3 = info["centre"]
	var look := [_road(track, fs + 5.0, 0.0, 0.0, space), _road(track, fs - 5.0, 0.0, 0.5, space), centre + Vector3.UP * 0.6]
	return _shot("establish", "crane", dur, eye, look, Vector2(56.0, 48.0), "gentle", 0.3)


## Last resort: high over the grid, looking down along it.
static func _safe(info: Dictionary, dur: float, shot_name: String) -> Dictionary:
	var centre: Vector3 = info["centre"]
	var fwd: Vector3 = info["fwd"]
	var a := centre + Vector3.UP * 22.0 + fwd * 18.0
	var b := centre + Vector3.UP * 20.0 + fwd * 14.0
	var s := _shot(shot_name, "safe", dur, [a, b], [centre, centre], Vector2(52.0, 50.0), "gentle", 0.2)
	return s


# --- Shot 2: along the grid -------------------------------------------------------------------

## A low tracking shot down the lane between the two grid columns, cars
## passing on both sides, ending in front of the player's car, looking at it.
static func grid_pan(track: Node3D, info: Dictionary, space: PhysicsDirectSpaceState3D, opts: Dictionary) -> Dictionary:
	var dur := float(FULL["grid"])
	var ps := float(info["player_s"])
	var fs := float(info["front_s"])
	var lat := absf(float(info["lateral"]))
	var sides: Array = [info["side"], -float(info["side"])]
	var ov: Dictionary = opts.get("override", {})
	if str(ov.get("grid_side", "")) == "left":
		sides = [1.0, -1.0]
	elif str(ov.get("grid_side", "")) == "right":
		sides = [-1.0, 1.0]
	var from_s := minf(fs + 2.0, ps + 24.0)
	var to_s := ps + 5.2
	var player: Node3D = info["player"]
	var target := player.global_position + Vector3.UP * 0.1 if player != null else _road(track, ps, 0.0, 0.6, space)
	for side: float in sides:
		for up: float in [0.9, 1.5, 2.6]:
			# Between the columns, drifting toward the player's side at the end.
			var end_lat := side * minf(lat * 0.3, 1.1)
			var eye: Array = []
			var look: Array = []
			for k in 4:
				var u := k / 3.0
				var s := lerpf(from_s, to_s, u)
				eye.append(_road(track, s, lerpf(-end_lat * 0.5, end_lat, u), lerpf(up, up * 0.85, u), space))
				# Always on the player's car, leading a little early on so the cars passing frame it.
				look.append(target + (info["fwd"] as Vector3) * lerpf(4.0, 0.0, u))
			var shot := _shot("grid", "pan", dur, eye, look, Vector2(38.0, 46.0), "inout", 0.45)
			if check(shot, space, info):
				return shot
	for side: float in sides:
		for wide: float in [2.6, 2.0]:
			# Outside the player's column.
			var off := side * (lat + wide)
			var eye: Array = []
			var look: Array = []
			for k in 4:
				var s := lerpf(from_s, to_s, k / 3.0)
				eye.append(_road(track, s, off, 1.0, space))
				look.append(_road(track, s - 7.0 + k * 1.2, side * lat * 0.8, 0.55, space))
			look[3] = target
			var shot := _shot("grid", "pan_side", dur, eye, look, Vector2(46.0, 50.0), "inout", 0.45)
			if check(shot, space, info):
				return shot
	return _safe(info, dur, "grid")


# --- Shot 3: onto the player's car and into the chase pose --------------------------------------

static func settle(info: Dictionary, start_xf: Transform3D, start_fov: float, space: PhysicsDirectSpaceState3D, dur: float, short: bool) -> Dictionary:
	var player: Node3D = info["player"]
	var anchor := Vector3(player.global_position.x, float(info["ground"]) + PIVOT, player.global_position.z) if player != null else start_xf.origin
	var end_eye := start_xf.origin
	var fwd_end := -start_xf.basis.z
	var end_look := end_eye + fwd_end * end_eye.distance_to(anchor)
	var nose: Vector3 = info["fwd"]
	if player != null:
		nose = -player.global_transform.basis.z
		nose.y = 0.0
		nose = nose.normalized()
	var flat_end := end_eye - anchor
	var end_h := flat_end.y
	flat_end.y = 0.0
	var end_r := flat_end.length()
	var end_a := RigMath.yaw_of(flat_end.normalized())
	var nose_a := RigMath.yaw_of(nose)
	var candidates: Array = []
	# Start in front of the car, a little off its nose (degrees from the nose).
	var start_turn := deg_to_rad(75.0 if short else 35.0)
	for side: float in [info["side"], -float(info["side"])]:
		# Orbit from the front quarter round to behind, lowering into the chase pose.
		var a0 := nose_a + side * start_turn
		var eye: Array = []
		var look: Array = []
		var n := 7
		# The short way round from the front quarter to behind passes this side.
		var turn := wrapf(end_a - a0, -PI, PI)
		for k in n:
			var u := float(k) / (n - 1)
			var a := a0 + turn * u
			var r := lerpf(4.6, end_r, u * u)
			var h := lerpf(0.55, end_h, u)
			eye.append(anchor + RigMath.dir_of(a) * r + Vector3.UP * h)
			look.append(anchor.lerp(end_look, u * u))
		eye[n - 1] = end_eye
		look[n - 1] = end_look
		candidates.append(_settle_shot("orbit", dur, eye, look, start_fov, start_xf))
	# Over the roof: from ahead, up over the car, down into the chase pose.
	var over_eye := [anchor + nose * 7.0 + Vector3.UP * 1.6, anchor + nose * 2.0 + Vector3.UP * 4.2,
			anchor - nose * 3.5 + Vector3.UP * 3.6, end_eye]
	var over_look := [anchor, anchor, anchor.lerp(end_look, 0.5), end_look]
	candidates.append(_settle_shot("crane_over", dur, over_eye, over_look, start_fov, start_xf))
	# A push in from high behind.
	var back := end_eye - anchor
	var push_eye := [anchor + back * 2.6 + Vector3.UP * 5.0, anchor + back * 1.6 + Vector3.UP * 1.8, end_eye]
	var push_look := [anchor, anchor.lerp(end_look, 0.5), end_look]
	candidates.append(_settle_shot("push", dur, push_eye, push_look, start_fov, start_xf))
	for c: Dictionary in candidates:
		if check(c, space, info):
			return c
	# Nothing clear: hold the chase pose with a slow push of the field of view only.
	return _settle_shot("safe", dur, [end_eye, end_eye], [end_look, end_look], start_fov, start_xf)


static func _settle_shot(kind: String, dur: float, eye: Array, look: Array, start_fov: float, start_xf: Transform3D) -> Dictionary:
	var s := _shot("settle", kind, dur, eye, look, Vector2(42.0, start_fov), "gentle", 0.3)
	s["settle"] = true
	s["end"] = start_xf
	s["end_fov"] = start_fov
	return s


## The same shot from u onward (its paths resampled), for a shorter version.
static func trim(shot: Dictionary, from_u: float) -> Dictionary:
	var out := shot.duplicate(true)
	var eye := PackedVector3Array()
	var look := PackedVector3Array()
	for k in 5:
		var u := lerpf(from_u, 1.0, k / 4.0)
		eye.append(RigMath.curve_point(shot["eye"], u))
		look.append(RigMath.curve_point(shot["look"], u))
	out["eye"] = eye
	out["look"] = look
	var f: Vector2 = shot["fov"]
	out["fov"] = Vector2(lerpf(f.x, f.y, from_u), f.y)
	out["ease"] = "out"
	return out


# --- Playing and checking --------------------------------------------------------------------

## The pose of a shot at u (0 to 1 of its length) and time (s, for the drift).
static func pose_at(shot: Dictionary, u: float, time: float) -> Dictionary:
	u = clampf(u, 0.0, 1.0)
	var e := RigMath.ease_by(u, str(shot["ease"]))
	var eye := RigMath.curve_point(shot["eye"], e)
	var look := RigMath.curve_point(shot["look"], e)
	var d := look - eye
	var basis := Basis.looking_at(d, Vector3.UP) if d.length() > 0.01 and absf(d.normalized().y) < 0.995 else Basis()
	var fv: Vector2 = shot["fov"]
	var f := lerpf(fv.x, fv.y, e)
	var drift := float(shot["drift"])
	if bool(shot["settle"]):
		drift *= 1.0 - e
	if drift > 0.0:
		var a := deg_to_rad(drift)
		basis = basis * Basis.from_euler(Vector3(RigMath.wobble(time, 11.0) * a * 0.6, RigMath.wobble(time, 12.0) * a, 0.0))
		eye += basis * Vector3(RigMath.wobble(time, 13.0), RigMath.wobble(time, 14.0), 0.0) * 0.04 * drift
	if bool(shot["settle"]):
		var end: Transform3D = shot["end"]
		var w := RigMath.ease_by(clampf((u - 0.55) / 0.45, 0.0, 1.0), "gentle")
		basis = basis.orthonormalized().slerp(end.basis.orthonormalized(), w)
		eye = eye.lerp(end.origin, w)
		if u >= 1.0:
			return {"transform": end, "fov": float(shot["end_fov"])}
	return {"transform": Transform3D(basis.orthonormalized(), eye), "fov": f}


## True when no sample of the shot's eye is inside or under geometry or a car,
## nothing lies between samples, and the world does not hide what it looks at
## for most of the shot. Marks shot["ok"] and shot["why"].
static func check(shot: Dictionary, space: PhysicsDirectSpaceState3D, info: Dictionary = {}) -> bool:
	shot["ok"] = true
	shot["why"] = ""
	if space == null:
		return true
	var sphere := SphereShape3D.new()
	sphere.radius = CLEARANCE
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = sphere
	q.collision_mask = WORLD_LAYER | CAR_LAYER
	var prev := Vector3.INF
	var hidden := 0
	var settle := bool(shot.get("settle", false))
	for i in SAMPLES + 1:
		var u := float(i) / SAMPLES
		var p: Vector3 = pose_at(shot, u, 0.0)["transform"].origin
		if settle and u > 0.97:
			# The chase camera clears its own resting pose (its swept sphere).
			prev = p
			continue
		var why := point_blocked(space, p, q)
		if why.is_empty() and prev != Vector3.INF:
			var ray := PhysicsRayQueryParameters3D.create(prev, p, WORLD_LAYER | CAR_LAYER)
			if not space.intersect_ray(ray).is_empty():
				why = "path crosses geometry"
		if not why.is_empty():
			shot["ok"] = false
			shot["why"] = "%s at %.2f (%s)" % [why, u, p]
			return false
		var look := RigMath.curve_point(shot["look"], RigMath.ease_by(u, str(shot["ease"])))
		var los := PhysicsRayQueryParameters3D.create(p, look, WORLD_LAYER)
		if not space.intersect_ray(los).is_empty():
			hidden += 1
		prev = p
	if not settle:
		for u: float in [0.0, 0.5, 1.0]:
			var walls := walls_in_view(space, pose_at(shot, u, 0.0))
			if walls > 3:
				shot["ok"] = false
				shot["why"] = "a wall fills the view at %.1f (%d of 9 rays)" % [u, walls]
				return false
	if hidden > SAMPLES / 4:
		shot["ok"] = false
		shot["why"] = "the world hides the subject in %d of %d samples" % [hidden, SAMPLES + 1]
		return false
	return true


## How many of 9 rays across the view meet a wall (not the ground) within VIEW_CLEAR metres.
static func walls_in_view(space: PhysicsDirectSpaceState3D, pose: Dictionary) -> int:
	var xf: Transform3D = pose["transform"]
	var tv := tan(deg_to_rad(float(pose["fov"])) * 0.5)
	var count := 0
	for ix in [-0.7, 0.0, 0.7]:
		for iy in [-0.6, 0.0, 0.6]:
			var dir := (xf.basis * Vector3(ix * tv * 16.0 / 9.0, iy * tv, -1.0)).normalized()
			var q := PhysicsRayQueryParameters3D.create(xf.origin, xf.origin + dir * VIEW_CLEAR, WORLD_LAYER)
			var hit := space.intersect_ray(q)
			if not hit.is_empty() and (hit["normal"] as Vector3).y < 0.7:
				count += 1
	return count


## "" when a point is clear; else why not (inside geometry or a car, or under the world).
static func point_blocked(space: PhysicsDirectSpaceState3D, p: Vector3, q: PhysicsShapeQueryParameters3D = null) -> String:
	if q == null:
		var sphere := SphereShape3D.new()
		sphere.radius = CLEARANCE
		q = PhysicsShapeQueryParameters3D.new()
		q.shape = sphere
		q.collision_mask = WORLD_LAYER | CAR_LAYER
	q.transform = Transform3D(Basis(), p)
	if not space.intersect_shape(q, 1).is_empty():
		return "inside geometry"
	# Under the ground (or under a deck): an upward facing surface straight
	# above. Track meshes are one sided, so this is found from above.
	var down := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 400.0, p, WORLD_LAYER)
	down.hit_back_faces = false
	var hit := space.intersect_ray(down)
	if not hit.is_empty() and (hit["normal"] as Vector3).y > 0.3:
		return "under the ground"
	return ""
