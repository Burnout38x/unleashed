extends SceneTree
## Fitting helper for the driver (driver/FITTING.md). Run:
##   Godot --headless --path U --script res://games/unleashed/driver/fit_check.gd -- blade_gt pip
##   ... -- --auto new_car        searches hip, size and recline for a car until it fits,
##                                 and prints the seats.json line to paste
## Also used as a library by tests/driver_test.gd (static functions, no scene tree needed).
##
## check(look_id) -> {"ok": bool, "problems": [..], "clearance": {point: metres}, "see": {view: share}}
##   Pokes: the helmet, neck, chest, shoulders, elbows and hands must keep a margin
##   from every surface of the car body (paint, glass, roof lining, door cards, dash);
##   knees and feet only from the outside skin (paint and glass), since they sit
##   under the dash. The cabin insert (seats, console) is not tested.
##   Enclosed: the helmet must have roof or canopy above it.
##   See: how much of the helmet shows through the glass from the chase camera,
##   the front and the driver's side (1 = clear, 0 = hidden), from the car's own
##   glass material (opacity_facing, opacity_grazing, fresnel_power) and every
##   sheet the sight line crosses.

const CarLook := preload("res://games/unleashed/cars/car_look.gd")
const Driver := preload("res://games/unleashed/driver/driver.gd")

## Margin kept between the figure and the car (m), and the head's turning room.
const MARGIN := 0.012
## A view counts as seeing the driver from this share of light through the glass.
const SEE_MIN := 0.3
const VIEWS := {"chase": Vector3(0.0, 2.05, 6.3), "front": Vector3(0.0, 1.3, -6.0), "side": Vector3(-6.0, 1.3, 0.0)}
const EXTERIOR := ["paint", "glass"]


func _initialize() -> void:
	var args: Array = OS.get_cmdline_user_args()
	var auto := args.has("--auto")
	args.erase("--auto")
	if args.is_empty():
		args = (Driver._read(Driver.SEATS).get("cars", {}) as Dictionary).keys()
	var bad := 0
	for id: String in args:
		if auto:
			var r := auto_fit(id)
			print("%s: %s" % [id, JSON.stringify(r)])
			continue
		var res := check(id)
		print(summary(id, res))
		if not bool(res["ok"]):
			bad += 1
	print("FIT %s %d cars" % ["PASS" if bad == 0 else "FAIL", args.size()])
	quit()


static func summary(id: String, res: Dictionary) -> String:
	var c: Dictionary = res.get("clearance", {})
	var worst := ""
	var wv := 9.0
	for k: String in c:
		if float(c[k]) < wv:
			wv = float(c[k]); worst = k
	var see: Dictionary = res.get("see", {})
	return "%-10s %s  tightest %s %.3f m  see chase %.2f front %.2f side %.2f  %s" % [id, "ok  " if res["ok"] else "POKE",
			worst, wv, float(see.get("chase", 0)), float(see.get("front", 0)), float(see.get("side", 0)),
			"; ".join(res.get("problems", []))]


## Car triangles near the seat, per look id (a fit search reuses them). clear_cache() after a body changes.
static var _cache := {}


static func clear_cache() -> void:
	_cache = {}


## Tests one car with its seats.json entry (or `fit` given).
static func check(id: String, fit: Dictionary = {}, see: bool = true) -> Dictionary:
	var f := fit if not fit.is_empty() else Driver.seat_of(id)
	var out := {"ok": false, "problems": [], "clearance": {}, "see": {}}
	if f.is_empty():
		out["problems"].append("no seats.json entry")
		return out
	if not _cache.has(id):
		CarLook.use_map = false
		var look := CarLook.make(id, "camera", "high")
		_cache[id] = {"tri": _triangles(look, Vector3(_arr(f["hip"]))), "glass": _glass_params(look)}
		look.free()
	var tri: Dictionary = _cache[id]["tri"]
	var pts := points(f)
	var problems: Array = []
	for name: String in pts:
		var p: Array = pts[name]
		var inner := bool(p[2])
		var d := _nearest(p[0], tri["all"] if inner else tri["outer"])
		var clear := d - float(p[1])
		out["clearance"][name] = snappedf(clear, 0.001)
		if clear < MARGIN:
			var what := str(tri["labels"][_last_index / 3]) if inner and _last_index >= 0 else "the outer skin"
			problems.append("%s %s %s by %.0f mm" % [name, "touches" if clear >= 0.0 else "pokes through", what, (MARGIN - clear) * 1000.0])
	var top: Vector3 = pts["helmet"][0]
	if not _hits(top, Vector3.UP, 1.5, tri["all"]):
		problems.append("no roof or canopy over the helmet")
	var glass: Dictionary = _cache[id]["glass"]
	for v: String in (VIEWS if see else {}):
		var eye: Vector3 = VIEWS[v]
		if v == "side":
			eye.z = top.z
		var best := 0.0
		var lifts: Array = [Vector3.ZERO] if v == "chase" else [Vector3(0, -0.3, 0), Vector3.ZERO, Vector3(0, 0.3, 0)]
		if v == "side":
			lifts += [Vector3(0, 0, -1.5), Vector3(0, 0, 1.5)]
		for lift: Vector3 in lifts:
			for off: Vector3 in [Vector3(0, -0.03, 0), Vector3(0, -0.10, 0), Vector3(0, 0.06, 0), Vector3(0, 0, -0.08), Vector3(0, 0, 0.08)]:
				best = maxf(best, _see(eye + lift, top + off, tri, glass))
		out["see"][v] = snappedf(best, 0.01)
	out["glass"] = glass
	out["problems"] = problems
	out["ok"] = problems.is_empty()
	return out


## Sample spheres of the seated figure in look space: name -> [centre, radius, inner].
static func points(f: Dictionary) -> Dictionary:
	var hip := Vector3(_arr(f["hip"]))
	var size := float(f.get("size", 0.92))
	var xf := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(float(f.get("recline", 0.0)))).scaled(Vector3.ONE * size), hip)
	var r := Driver.rig()
	var j: Dictionary = r.get("joints", {})
	var hc := Vector3(_arr(r.get("helmet_centre", [0, 0.68, 0.15])))
	var out := {}
	out["helmet"] = [xf * hc, 0.155 * size, true]
	out["helmet_front"] = [xf * (hc + Vector3(0, -0.02, -0.06)), 0.13 * size, true]
	out["neck"] = [xf * Vector3(_arr(j.get("neck", [0, 0.5, 0.2]))), 0.075 * size, true]
	out["chest"] = [xf * Vector3(_arr(j.get("chest", [0, 0.3, 0.1]))), 0.12 * size, true]
	for s in ["l", "r"]:
		out["shoulder_" + s] = [xf * Vector3(_arr(j.get("upper_arm_" + s, [0, 0.45, 0.2]))), 0.07 * size, true]
		out["elbow_" + s] = [xf * Vector3(_arr(j.get("forearm_" + s, [0, 0.3, 0]))), 0.05 * size, true]
		out["hand_" + s] = [xf * Vector3(_arr(j.get("hand_end_" + s, [0, 0.4, -0.3]))), 0.045 * size, true]
		out["knee_" + s] = [xf * Vector3(_arr(j.get("shin_" + s, [0, 0.16, -0.42]))), 0.06 * size, false]
		out["foot_" + s] = [xf * Vector3(_arr(j.get("toe_" + s, [0, -0.05, -0.9]))), 0.05 * size, false]
	out["wheel"] = [xf * (Vector3(_arr(r.get("wheel_centre", [0, 0.4, -0.33]))) + Vector3(_arr(f.get("wheel", [0, 0, 0]))) + Driver.WHEEL_PULL),
			0.06 * size, false]
	return out


## Searches a fit: the figure as large and upright as it goes, nearest the starting hip.
## Candidates are tried cheapest first: each 0.01 of size costs as much as 1.7 degrees
## of recline or 2 cm of hip movement.
static func auto_fit(id: String) -> Dictionary:
	var start := Driver.seat_of(id)
	var hip0 := Vector3(_arr(start.get("hip", guess_hip(id))))
	var cands: Array = []
	for size in [0.94, 0.92, 0.9, 0.88, 0.86, 0.84, 0.82, 0.8]:
		for rec in [0, 4, 8, 12, 16, 20, 24, 28, 32]:
			for dy in [0.0, -0.02, -0.04, -0.06, 0.02]:
				for dz in [0.0, -0.03, 0.03, -0.06, 0.06]:
					var cost: float = (0.94 - size) * 100.0 + rec * 0.6 + absf(dy) * 50.0 + absf(dz) * 40.0
					cands.append([cost, size, rec, dy, dz])
	cands.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for c: Array in cands:
		var f := {"hip": [snappedf(hip0.x, 0.01), snappedf(hip0.y + c[3], 0.01), snappedf(hip0.z + c[4], 0.01)],
				"size": c[1], "recline": c[2], "wheel": start.get("wheel", [0, 0, 0]), "seat": start.get("seat", false)}
		if bool(check(id, f, false)["ok"]):
			return f
	return {"failed": true, "hint": "no fit found: check the hip point by eye (driver_capture.gd) and try again"}


## A first guess for a new car: the left half of the cabin's seat surfaces.
static func guess_hip(id: String) -> Array:
	CarLook.use_map = false
	var look := CarLook.make(id, "camera", "high")
	var cab := look.find_child("cabin", true, false) as MeshInstance3D
	var hip := [-0.32, 0.45, 0.2]
	if cab != null and cab.mesh != null:
		var xf := _to_look(cab, look)
		var lo := Vector3(9, 9, 9)
		var hi := Vector3(-9, -9, -9)
		for s in cab.mesh.get_surface_count():
			for p: Vector3 in cab.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
				var q := xf * p
				if q.x < -0.1:
					lo = lo.min(q); hi = hi.max(q)
		hip = [snappedf((lo.x + hi.x) * 0.5, 0.01), snappedf(lo.y + 0.2, 0.01), snappedf(lerpf(lo.z, hi.z, 0.6), 0.01)]
	look.free()
	return hip


# --- Geometry -------------------------------------------------------------

static func _triangles(look: Node3D, near: Vector3) -> Dictionary:
	var all := PackedVector3Array()
	var labels := PackedStringArray()
	var outer := PackedVector3Array()
	var glass := PackedVector3Array()
	var box := AABB(near - Vector3(1.4, 1.2, 2.4), Vector3(2.8, 2.6, 4.8))
	var slots := CarLook._slots(CarLook.look_data(str(look.get_meta("car_id"))))
	for mi: MeshInstance3D in _meshes(look):
		var nm := str(mi.name).to_lower()
		if nm == "cabin" or nm.begins_with("wheel") or nm.begins_with("pad"):
			continue
		var xf := _to_look(mi, look)
		for s in mi.mesh.get_surface_count():
			var slot := CarLook._slot_of(mi.mesh, s, slots)
			var a := mi.mesh.surface_get_arrays(s)
			var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			var n := idx.size() if idx.size() > 0 else v.size()
			var is_outer := slot in EXTERIOR
			for t in range(0, n, 3):
				var p0 := xf * v[idx[t] if idx.size() > 0 else t]
				var p1 := xf * v[idx[t + 1] if idx.size() > 0 else t + 1]
				var p2 := xf * v[idx[t + 2] if idx.size() > 0 else t + 2]
				if not (box.has_point(p0) or box.has_point(p1) or box.has_point(p2)):
					continue
				all.append(p0); all.append(p1); all.append(p2)
				labels.append("%s/%s" % [mi.name, slot])
				if is_outer:
					outer.append(p0); outer.append(p1); outer.append(p2)
				if slot == "glass":
					glass.append(p0); glass.append(p1); glass.append(p2)
	return {"all": all, "outer": outer, "glass": glass, "labels": labels}


static func _meshes(n: Node, out: Array = []) -> Array:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		out.append(n)
	for c in n.get_children():
		_meshes(c, out)
	return out


static func _to_look(n: Node3D, top: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = n
	while cur != null and cur != top:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


static var _last_index := -1


static func _nearest(p: Vector3, tri: PackedVector3Array) -> float:
	var best := 99.0
	_last_index = -1
	for t in range(0, tri.size(), 3):
		var a := tri[t]; var b := tri[t + 1]; var c := tri[t + 2]
		# quick reject on the bounding sphere
		var m := (a + b + c) / 3.0
		var rr := maxf(maxf(m.distance_to(a), m.distance_to(b)), m.distance_to(c))
		if m.distance_to(p) - rr > best:
			continue
		var dd := p.distance_to(_closest_on_tri(p, a, b, c))
		if dd < best:
			best = dd
			_last_index = t
	return best


## Closest point on triangle abc to p (Ericson, Real-Time Collision Detection 5.1.5).
static func _closest_on_tri(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	var ab := b - a; var ac := c - a; var ap := p - a
	var d1 := ab.dot(ap); var d2 := ac.dot(ap)
	if d1 <= 0.0 and d2 <= 0.0:
		return a
	var bp := p - b
	var d3 := ab.dot(bp); var d4 := ac.dot(bp)
	if d3 >= 0.0 and d4 <= d3:
		return b
	var vc := d1 * d4 - d3 * d2
	if vc <= 0.0 and d1 >= 0.0 and d3 <= 0.0:
		return a + ab * (d1 / (d1 - d3))
	var cp := p - c
	var d5 := ab.dot(cp); var d6 := ac.dot(cp)
	if d6 >= 0.0 and d5 <= d6:
		return c
	var vb := d5 * d2 - d1 * d6
	if vb <= 0.0 and d2 >= 0.0 and d6 <= 0.0:
		return a + ac * (d2 / (d2 - d6))
	var va := d3 * d6 - d5 * d4
	if va <= 0.0 and (d4 - d3) >= 0.0 and (d5 - d6) >= 0.0:
		return b + (c - b) * ((d4 - d3) / ((d4 - d3) + (d5 - d6)))
	var denom := 1.0 / (va + vb + vc)
	return a + ab * (vb * denom) + ac * (vc * denom)


static func _hits(from: Vector3, dir: Vector3, length: float, tri: PackedVector3Array) -> bool:
	for t in range(0, tri.size(), 3):
		var h: Variant = Geometry3D.ray_intersects_triangle(from, dir, tri[t], tri[t + 1], tri[t + 2])
		if h != null and (h as Vector3).distance_to(from) <= length:
			return true
	return false


## Share of light from the helmet reaching the eye through the glass sheets on the way
## (0 when something opaque is in between).
static func _see(eye: Vector3, target: Vector3, tri: Dictionary, glass: Dictionary) -> float:
	var dir := (target - eye).normalized()
	var length := eye.distance_to(target)
	var g: PackedVector3Array = tri["glass"]
	var share := 1.0
	for t in range(0, g.size(), 3):
		var h: Variant = Geometry3D.segment_intersects_triangle(eye, target, g[t], g[t + 1], g[t + 2])
		if h == null:
			continue
		var n := (g[t + 1] - g[t]).cross(g[t + 2] - g[t]).normalized()
		var ndv := absf(n.dot(dir))
		var f := pow(1.0 - ndv, float(glass.get("fresnel_power", 4.0)))
		var a := lerpf(float(glass.get("opacity_facing", 0.3)), float(glass.get("opacity_grazing", 0.95)), f)
		share *= 1.0 - a
	# opaque skin in the way
	var all: PackedVector3Array = tri["all"]
	for t in range(0, all.size(), 3):
		var h2: Variant = Geometry3D.segment_intersects_triangle(eye, target - dir * 0.02, all[t], all[t + 1], all[t + 2])
		if h2 == null:
			continue
		var is_glass := false
		for u in range(0, g.size(), 3):
			if g[u] == all[t] and g[u + 1] == all[t + 1]:
				is_glass = true
				break
		if not is_glass:
			return 0.0
	return share


static func _glass_params(look: Node3D) -> Dictionary:
	var data := CarLook.look_data(str(look.get_meta("car_id")))
	var file := str(CarLook.slot_files(data).get("glass", "glass.tres"))
	var mat := load(CarLook.MAT_DIR + file) as ShaderMaterial
	var out := {"file": file}
	if mat != null:
		for k in ["opacity_facing", "opacity_grazing", "fresnel_power"]:
			var v: Variant = mat.get_shader_parameter(k)
			if v != null:
				out[k] = float(v)
	return out


static func _arr(a: Variant) -> Vector3:
	return Driver._v(a)
