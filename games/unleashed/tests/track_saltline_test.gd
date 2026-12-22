extends SceneTree
## Saltline Causeway checks (headless):
##   godot --headless --path <project> --script res://games/unleashed/tests/track_saltline_test.gd
## - track.json is valid against the format (DESIGN.md section 9)
## - the centre line is closed and its length matches length_m within 1%
## - 12 spawns on the road, facing forwards, behind the start line
## - gates in lap order; widths 12 to 16 m
## - every centre point has collision under it on a road_ surface
## - walls stop a body pushed off the road at 20 places
## - triangles: the phone variant within 150 k on screen (worst case inside its
##   draw distance), the desktop variant within 1.2 M (section 10)
## - budgets per tier from the cameras round the lap and the trackside
##   cameras, frustum culled: phone 120 draw calls, 150 k triangles and 150 MB
##   of textures; desktop 1500 draw calls, 1.2 M triangles, 1 GB of textures
## - texel density: every tiling map at 1024 texels per metre within 25 %,
##   and a sample of road and barrier triangles mapped in true metres
## - signs: every word set in one of the game's two fonts, never stretched
##   (manifest), and no sign face in either scene stretches its lettering
## - credits: CREDITS.md names every Saltline file and Poly Haven source
## - the photoreal pass: the layered road and ground materials (desktop and
##   phone sets) carry every texture their shaders read and the files exist;
##   the road scans are 4096 px; the lap map is one texel per 2 m in two rows;
##   the twelve grid slots lie on the road; the phone road uses its own lighter
##   shader; the driving surface sits on its own render layer and the debug
##   lines are hidden; the camera car probe exists on desktop only
## - the collision and the racing line data are byte for byte what they were
##   before the photoreal pass (SHA-256 of track.json's line data and of both
##   scenes' collision faces)
## - beside the road: the desktop scene builds an instanced crowd (one
##   MultiMesh per cell, every seat in crowd.json drawn) and the scanned rock
##   and scrub scatter (scatter.glb meshes, scatter.json); the phone scene
##   builds neither and keeps its crowd cards; no new node has collision
## Last line: SALTLINE PASS <n> checks, or SALTLINE FAIL <reason>.

const DIR := "res://games/unleashed/tracks/saltline/"
const PHONE_TRIS := 150000
const DESKTOP_TRIS := 1200000
const PHONE_DRAW := 260.0
## SHA-256 recorded before the photoreal pass (2026-12-15): track.json's
## centre, race, speed_kmh, spawns, gates and checkpoints, and the collision
## faces of track.glb and track_low.glb (same physics in both)
const LINE_SHA := "8a419d1f05a63559db31cfdeed041bea090d7786b4c4b06d824c60bb9b499d4d"
## Changed 2026-12-15 for the hidden shortcuts (art_src/tracks/saltline/SHORTCUTS.md): the barrier is open at their four gaps; their own collision is convex pieces, not hashed here.
const COLLISION_SHA := "5d11cbc37cc96eb314976122f6b93ce879ea4c9f94605935b1aa2984e52fd73a"

var checks := 0
var failures: Array[String] = []
var data := {}
var pts := PackedVector3Array()
var widths := PackedFloat32Array()
var length := 0.0


func check(ok: bool, what: String) -> bool:
	checks += 1
	if not ok:
		failures.append(what)
		print("  FAIL ", what)
	return ok


func _initialize() -> void:
	_run.call_deferred()


func _finish() -> void:
	if failures.is_empty():
		print("SALTLINE PASS %d checks" % checks)
		quit(0)
	else:
		print("SALTLINE FAIL %s (%d of %d checks failed)" % [failures[0], failures.size(), checks])
		quit(1)


func _num(v: Variant) -> bool:
	return v is float or v is int


func _run() -> void:
	# --- format --------------------------------------------------------------
	var text := FileAccess.get_file_as_string(DIR + "track.json")
	var parsed: Variant = JSON.parse_string(text)
	if not check(parsed is Dictionary, "track.json parses as an object"):
		_finish()
		return
	data = parsed
	for key: String in ["format", "id", "length_m", "centre", "race", "speed_kmh", "checkpoints", "spawns", "gates",
			"cams", "blocked_shortcuts", "traffic"]:
		check(data.has(key), "track.json has %s" % key)
	if not failures.is_empty():
		_finish()
		return
	check(int(data["format"]) == 1, "format is 1")
	check(data["id"] == "saltline", "id is saltline")
	length = float(data["length_m"])
	check(length >= 2400.0 and length <= 3000.0, "length 2.4 to 3 km (%.0f m)" % length)
	var centre: Array = data["centre"]
	var rows_ok := true
	for row: Variant in centre:
		if not (row is Array and row.size() == 4 and _num(row[0]) and _num(row[1]) and _num(row[2]) and _num(row[3])):
			rows_ok = false
			break
		pts.append(Vector3(row[0], row[1], row[2]))
		widths.append(float(row[3]))
	check(rows_ok and centre.size() > 100, "centre is [[x, y, z, width]]")
	var n := pts.size()
	check(data["race"].size() == n and data["speed_kmh"].size() == n, "race and speed_kmh have one value per centre sample")
	var speeds_ok := true
	for v: Variant in data["speed_kmh"]:
		if not _num(v) or float(v) < 20.0 or float(v) > 230.0:
			speeds_ok = false
	check(speeds_ok, "speeds between 20 and 230 km/h")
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
		check(ok and data[key].size() > 0, "%s are distances in lap order" % key)
	check(float(data["checkpoints"][0]) == 0.0, "checkpoint 0 is the start line")
	var cams_ok := true
	for c: Variant in data["cams"]:
		if not (c is Array and c.size() == 4):
			cams_ok = false
	check(cams_ok and data["cams"].size() >= 3, "cams are [x, y, z, s]")
	check(data["blocked_shortcuts"] is Array and data["traffic"] is Array, "blocked_shortcuts and traffic are lists")
	# --- closed loop and length ----------------------------------------------
	var total := 0.0
	var max_step := 0.0
	for i in n:
		var d := pts[i].distance_to(pts[(i + 1) % n])
		total += d
		max_step = maxf(max_step, d)
	check(pts[n - 1].distance_to(pts[0]) < 3.0, "centre line closes (gap %.2f m)" % pts[n - 1].distance_to(pts[0]))
	check(max_step < 2.6, "samples about every 2 m (largest %.2f)" % max_step)
	check(absf(total - length) / length < 0.01, "length matches length_m within 1%% (%.1f vs %.1f)" % [total, length])
	var wmin := 1e9
	var wmax := 0.0
	for w in widths:
		wmin = minf(wmin, w)
		wmax = maxf(wmax, w)
	check(wmin >= 11.95 and wmax <= 16.05, "widths 12 to 16 m (%.2f to %.2f)" % [wmin, wmax])
	# --- the scene: collision -------------------------------------------------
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
	# --- spawns --------------------------------------------------------------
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
		var s := i * total / n
		if s > length - 140.0:
			behind += 1
	check(on_road == 12, "spawns on the asphalt (%d of 12)" % on_road)
	check(facing == 12, "spawns face along the lap (%d of 12)" % facing)
	check(behind == 12, "spawns are on the grid behind the start line (%d of 12)" % behind)
	# --- walls: 20 bodies pushed off the road ---------------------------------
	var bodies: Array = []
	for k in 20:
		var i := int(n * (k + 0.37) / 20.0) % n
		var t := (pts[(i + 1) % n] - pts[(i - 1 + n) % n]).normalized()
		var left := Vector3.UP.cross(t).normalized()
		var side := 1.0 if k % 2 == 0 else -1.0
		var body := RigidBody3D.new()
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(1.8, 1.0, 4.0)
		shape.shape = box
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
	# --- triangles -----------------------------------------------------------
	var desk := _triangles(DIR + "track.glb", INF)
	check(desk[0] <= DESKTOP_TRIS, "desktop variant within %d triangles (%d in all)" % [DESKTOP_TRIS, desk[0]])
	var phone := _triangles(DIR + "track_low.glb", PHONE_DRAW)
	check(phone[1] <= PHONE_TRIS, "phone variant within %d triangles in view (worst %d, %d in all)" % [PHONE_TRIS, phone[1], phone[0]])
	print("  triangles: desktop %d in all; phone %d in all, worst %d within %.0f m" % [desk[0], phone[0], phone[1], PHONE_DRAW])
	_art_checks()
	_real_checks()
	_dressing_checks()
	_finish()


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


## [triangles in all, the most triangles a camera on the lap can have in range]
## A mesh counts when its box is within its visibility range (or the draw
## meshes without a range always count) of the camera; frustum culling is not counted, so
## this is a worst case.
func _triangles(path: String, draw: float) -> Array:
	var scene: Node3D = (load(path) as PackedScene).instantiate()
	var list: Array = []
	var stack: Array[Node] = [scene]
	var xf := {}
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		for c in node.get_children():
			stack.append(c)
		if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
			var mi := node as MeshInstance3D
			var tris := 0
			for k in mi.mesh.get_surface_count():
				if mi.mesh.surface_get_primitive_type(k) != Mesh.PRIMITIVE_TRIANGLES:
					continue
				var arr := mi.mesh.surface_get_arrays(k)
				var idx: Variant = arr[Mesh.ARRAY_INDEX]
				tris += (idx.size() if idx != null else arr[Mesh.ARRAY_VERTEX].size()) / 3
			var t := _global(mi)
			var aabb := t * mi.get_aabb()
			var reach := mi.visibility_range_end if mi.visibility_range_end > 0.0 else INF
			list.append([tris, aabb, reach])
	var total := 0
	for e: Array in list:
		total += e[0]
	var worst := 0
	for i in range(0, pts.size(), 10):
		var cam := pts[i] + Vector3.UP * 1.5
		var sum := 0
		for e: Array in list:
			var aabb: AABB = e[1]
			var nearest := cam.clamp(aabb.position, aabb.end)
			if is_inf(e[2]) or nearest.distance_to(cam) <= e[2]:
				sum += e[0]
		worst = maxi(worst, sum)
	scene.free()
	return [total, worst]


static func _global(node: Node3D) -> Transform3D:
	var t := node.transform
	var p := node.get_parent()
	while p is Node3D:
		t = (p as Node3D).transform * t
		p = p.get_parent()
	return t


# --- art pass checks (S13b) ------------------------------------------------------------

const FONTS := ["res://games/unleashed/style/fonts/BarlowCondensed-Bold.ttf",
		"res://games/unleashed/style/fonts/BarlowCondensed-SemiBold.ttf",
		"res://games/unleashed/style/fonts/InterVariable.ttf"]
## [material, texture parameter, scale parameter]: UV in metres times scale
const TEXEL_MAPS := [["road_asphalt", "detail_albedo", "detail_scale"], ["road_runoff", "detail_albedo", "detail_scale"],
		["road_paint", "detail_albedo", "detail_scale"], ["road_kerb", "detail_albedo", "detail_scale"],
		["wall_concrete", "detail_albedo", "detail_scale"], ["props", "detail_albedo", "detail_scale"],
		["gravel_trap", "detail_albedo", "detail_scale"]]


func _art_checks() -> void:
	# budgets per tier
	for t: Array in [["phone", "track_low.glb", 120, 150000, 150.0, true], ["desktop", "track.glb", 1500, 1200000, 1024.0, false]]:
		var b := _view_budget(DIR + String(t[1]), bool(t[5]))
		check(b[0] <= int(t[2]), "%s: at most %d draw calls in view (worst %d)" % [t[0], t[2], b[0]])
		check(b[1] <= int(t[3]), "%s: at most %d triangles in view (worst %d)" % [t[0], t[3], b[1]])
		var mb := _texture_mb(DIR + String(t[1]))
		check(mb <= float(t[4]), "%s: textures within %.0f MB (%.1f MB)" % [t[0], t[4], mb])
		print("  %s budget: worst view %d draw calls, %d triangles; textures %.1f MB" % [t[0], b[0], b[1], mb])
	# texel density: every tiling map
	for m: Array in TEXEL_MAPS:
		var mat := load(DIR + "materials/%s.tres" % m[0]) as ShaderMaterial
		var tex := mat.get_shader_parameter(m[1]) as Texture2D if mat != null else null
		var sc: Variant = mat.get_shader_parameter(m[2]) if mat != null else null
		var px := 0.0
		if tex != null and sc != null:
			px = float(tex.get_width()) * float(sc)
		check(px >= 768.0 and px <= 1280.0, "%s: %d texels per metre (1024 within 25%%)" % [m[0], int(px)])
	var corr := load(DIR + "materials/props_corrugated.tres") as ShaderMaterial
	var ctex := corr.get_shader_parameter("albedo_tex") as Texture2D
	var cpx := float(ctex.get_width()) / float(corr.get_shader_parameter("metres_per_repeat"))
	check(cpx >= 768.0 and cpx <= 1280.0, "props_corrugated: %d texels per metre (1024 within 25%%)" % int(cpx))
	# texel density sample on the geometry: road and barrier UVs are true metres
	var scene: Node3D = (load(DIR + "track.glb") as PackedScene).instantiate()
	for nm: String in ["s00_road", "s03_road", "s00_wall", "s05_wall"]:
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
	# credits
	var credits := FileAccess.get_file_as_string("res://CREDITS.md")
	var missing: Array[String] = []
	for f in DirAccess.get_files_at(DIR + "textures"):
		if f.ends_with(".import"):
			continue
		if not credits.contains(f) and not credits.contains("games/unleashed/tracks/saltline/"):
			missing.append(f)
	for f in DirAccess.get_files_at("res://art_src/tracks/saltline/polyhaven"):
		if not credits.contains(f) and not credits.contains(f.get_slice("_2k", 0).get_slice("_1k", 0).rstrip("_diffnorglrough_")):
			missing.append(f)
	for f: String in ["cards.png", "road_decals.png", "signs_manifest.json", "track.glb", "track_low.glb",
			"corrugated_iron_02_diff_2k.jpg", "concrete_slab_wall_02_diff_2k.jpg", "bicolour_gravel_diff_2k.jpg"]:
		if not credits.contains(f):
			missing.append(f)
	check(missing.is_empty(), "CREDITS.md names every Saltline file and source (missing: %s)" % ", ".join(missing))


## [worst draw calls, worst triangles] seen from cameras every 40 m round the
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
		var p := pts[i] + Vector3.UP * 1.5
		eyes.append([p, pts[(i + 15) % n] + Vector3.UP * 1.0])
	for c: Array in data["cams"]:
		var cp := Vector3(c[0], c[1], c[2])
		eyes.append([cp, pts[int(float(c[3]) / (length / n)) % n] + Vector3.UP])
	var worst := [0, 0]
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
		worst[0] = maxi(worst[0], calls)
		worst[1] = maxi(worst[1], tri)
	sc.free()
	return worst


## Video memory of every texture the scene's materials use, plus the place's
## sky, as the importer stores them (block compressed 4 or 8 bits a texel,
## lossless at full size), with mipmaps.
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
	seen[DIR + "textures/sky.hdr"] = true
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


## Median UV distance per metre along the triangles' edges.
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


## [sign faces, stretched faces]: on a sign face the lettering's texels must
## be as wide as they are tall (atlas texels are square): world metres per
## UV unit along u and along v agree within 6 %.
func _sign_stretch(path: String) -> Array:
	var sc: Node3D = (load(path) as PackedScene).instantiate()
	var faces := 0
	var bad := 0
	for node: Node in sc.find_children("*signs_near*", "MeshInstance3D", true, false):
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


# --- photoreal pass checks ------------------------------------------------------

## [material, low?, texture parameters that must be set]
const REAL_MATS := [
	["road_asphalt", false, ["detail_albedo", "detail_albedo_b", "detail_normal", "detail_normal_b", "rough_pack", "macro", "lap"]],
	["road_runoff", false, ["detail_albedo", "detail_albedo_b", "detail_normal", "detail_normal_b", "rough_pack", "macro", "lap"]],
	["road_asphalt", true, ["detail_albedo", "detail_albedo_b", "rough_pack", "macro", "lap"]],
	["road_runoff", true, ["detail_albedo", "detail_albedo_b", "rough_pack", "macro", "lap"]],
	["ground_salt", false, ["macro", "crust", "rock_albedo", "scan_albedo", "scan_normal"]],
	["ground_salt", true, ["macro", "crust", "rock_albedo", "scan_albedo"]],
]


func _real_checks() -> void:
	# every material of both sets: each texture it sets loads from an existing file
	for sub: String in ["materials/", "materials/low/"]:
		var bad: Array[String] = []
		for f in DirAccess.get_files_at(DIR + sub):
			if not f.ends_with(".tres"):
				continue
			var mat := load(DIR + sub + f) as ShaderMaterial
			if mat == null or mat.shader == null:
				bad.append(f)
				continue
			for u: Dictionary in mat.shader.get_shader_uniform_list():
				var v: Variant = mat.get_shader_parameter(u["name"])
				if v is Texture2D and not ResourceLoader.exists((v as Texture2D).resource_path):
					bad.append("%s %s" % [f, u["name"]])
		check(bad.is_empty(), "%s: every material and texture loads (bad: %s)" % [sub, ", ".join(bad)])
	for m: Array in REAL_MATS:
		var path := DIR + ("materials/low/" if m[1] else "materials/") + "%s.tres" % m[0]
		var mat := load(path) as ShaderMaterial
		var missing: Array[String] = []
		var names := {}
		if mat != null and mat.shader != null:
			for u: Dictionary in mat.shader.get_shader_uniform_list():
				names[u["name"]] = true
		for t: String in m[2]:
			if mat == null or not names.has(t) or not (mat.get_shader_parameter(t) is Texture2D):
				missing.append(t)
		check(missing.is_empty(), "%s: the layered material has %s (missing: %s)" % [path.get_file(), ", ".join(m[2]), ", ".join(missing)])
	var low_road := load(DIR + "materials/low/road_asphalt.tres") as ShaderMaterial
	check(low_road != null and low_road.shader.resource_path.ends_with("road_low.gdshader"),
			"phones draw the road with road_low.gdshader")
	var road := load(DIR + "materials/road_asphalt.tres") as ShaderMaterial
	for t: String in ["detail_albedo", "detail_albedo_b", "detail_normal", "detail_normal_b", "rough_pack"]:
		var tex := road.get_shader_parameter(t) as Texture2D
		check(tex != null and tex.get_width() == 4096, "road %s is a 4096 px scan (%d)" % [t, tex.get_width() if tex != null else 0])
	for t: String in ["detail_albedo", "detail_albedo_b", "rough_pack"]:
		var tex := low_road.get_shader_parameter(t) as Texture2D
		check(tex != null and tex.get_width() <= 1024, "phone road %s is at most 1024 px" % t)
	# the lap map and the grid slots
	var lap := road.get_shader_parameter("lap") as Texture2D
	var n := (data["centre"] as Array).size()
	check(lap != null and absi(lap.get_width() - n) <= 2 and lap.get_height() == 2,
			"road_lap.png is one texel per 2 m of the lap in two rows (%s)" % (str(lap.get_size()) if lap != null else "none"))
	var slots: PackedVector2Array = road.get_shader_parameter("grid_slots")
	var on_road := 0
	for sl in slots:
		if absf(sl.x) <= 7.0 and sl.y >= 0.0 and sl.y < length:
			on_road += 1
	check(slots.size() == 12 and on_road == 12, "the twelve grid slots lie on the road (%d of %d)" % [on_road, slots.size()])
	# render layers: the driving surface on its own, the debug lines hidden
	var scene: Node3D = (load(DIR + "track.glb") as PackedScene).instantiate()
	get_root().add_child(scene)
	var surf := 0
	var wrong := 0
	for mi: Node in scene.find_children("*", "MeshInstance3D", true, false):
		var nm := String(mi.name)
		if nm.ends_with("_road") or nm.ends_with("_kerb") or nm.ends_with("_runoff"):
			surf += 1
			if (mi as MeshInstance3D).layers != (1 << 10):
				wrong += 1
	check(surf > 20 and wrong == 0, "the driving surface is on its own render layer (%d meshes, %d not)" % [surf, wrong])
	var lines_shown := 0
	for nm: String in ["line_centre", "line_race"]:
		var ln := scene.find_child(nm, true, false) as Node3D
		if ln != null and ln.visible:
			lines_shown += 1
	check(lines_shown == 0, "the debug racing lines are hidden without --debug-lines")
	scene.queue_free()
	var place_script: Script = load(DIR + "place.gd")
	for t: String in ["low", "medium", "high", "ultra"]:
		var probe: Variant = place_script.call("make_car_probe", t)
		var want := t in ["high", "ultra"]
		check((probe != null) == want and (probe == null or not (probe as ReflectionProbe).box_projection),
				"camera car probe on %s: %s" % [t, "yes, box projection off" if want else "none"])
		if probe is Node:
			(probe as Node).free()
	# collision and racing line: unchanged by the photoreal pass
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	for k: String in ["centre", "race", "speed_kmh", "spawns", "gates", "checkpoints"]:
		ctx.update(JSON.stringify(data[k]).to_utf8_buffer())
	var line_sha := ctx.finish().hex_encode()
	check(line_sha == LINE_SHA, "the racing line data are byte identical to before the photoreal pass (%s)" % line_sha.left(12))
	for f: String in ["track.glb", "track_low.glb"]:
		var sc: Node = (load(DIR + f) as PackedScene).instantiate()
		var c2 := HashingContext.new()
		c2.start(HashingContext.HASH_SHA256)
		var shapes := sc.find_children("*", "CollisionShape3D", true, false)
		shapes.sort_custom(func(a: Node, b: Node) -> bool: return String(a.get_path()) < String(b.get_path()))
		for cs: Node in shapes:
			var sh := (cs as CollisionShape3D).shape
			if sh is ConcavePolygonShape3D:
				c2.update(String(cs.get_parent().name).to_utf8_buffer())
				c2.update((sh as ConcavePolygonShape3D).get_faces().to_byte_array())
		var sha := c2.finish().hex_encode()
		check(sha == COLLISION_SHA, "%s: collision byte identical to before the photoreal pass (%s)" % [f, sha.left(12)])
		sc.free()


# --- beside the road ------------------------------------------------------------

func _dressing_checks() -> void:
	var seats: Array = load(DIR + "dressing/crowd.gd").call("load_seats")
	var items: Array = load(DIR + "dressing/scatter.gd").call("load_items")
	check(seats.size() > 1500, "crowd.json lists the spectators (%d)" % seats.size())
	check(items.size() > 500, "scatter.json lists the rocks and scrub (%d)" % items.size())
	var glb := load(DIR + "scatter.glb") as PackedScene
	if check(glb != null, "scatter.glb loads"):
		var sc := glb.instantiate()
		var names := {}
		var tex_ok := true
		for mi: Node in sc.find_children("*", "MeshInstance3D", true, false):
			names[String(mi.name)] = (mi as MeshInstance3D).mesh.get_faces().size() / 3
			var m := (mi as MeshInstance3D).mesh.surface_get_material(0) as BaseMaterial3D
			tex_ok = tex_ok and m != null and m.albedo_texture != null and m.normal_texture != null
		check(names.has("rock_0") and names.has("rock_1") and names.has("scrub_0"),
				"scatter.glb has rock_0, rock_1 and scrub_0 (%s)" % str(names))
		var heavy := 0
		for n: String in names:
			if int(names[n]) > 2000:
				heavy += 1
		check(heavy == 0, "every scatter model is within 2000 triangles (%s)" % str(names))
		check(tex_ok, "every scatter model has its scanned colour and normal textures")
		check(sc.find_children("*", "CollisionObject3D", true, false).is_empty(), "scatter.glb has no collision")
		sc.free()
	for f: String in ["track.glb", "track_low.glb"]:
		var scene: Node3D = (load(DIR + f) as PackedScene).instantiate()
		get_root().add_child(scene)
		var crowd := scene.get_node_or_null("Crowd")
		var scatter := scene.get_node_or_null("Scatter")
		if f == "track.glb":
			var drawn := 0
			var mmis := 0
			if crowd != null:
				for c: Node in crowd.get_children():
					if c is MultiMeshInstance3D:
						mmis += 1
						drawn += (c as MultiMeshInstance3D).multimesh.instance_count
			check(mmis >= 2 and drawn == seats.size(),
					"desktop crowd is instanced: %d MultiMeshes draw %d of %d seats" % [mmis, drawn, seats.size()])
			var placed := 0
			if scatter != null:
				for c: Node in scatter.get_children():
					if c is MultiMeshInstance3D:
						placed += (c as MultiMeshInstance3D).multimesh.instance_count
			check(placed == items.size(), "desktop scatter is instanced (%d of %d)" % [placed, items.size()])
			for n: Node in [crowd, scatter]:
				check(n != null and n.find_children("*", "CollisionObject3D", true, false).is_empty(),
						"%s: no collision" % (n.name if n != null else "dressing"))
			var signs := load(DIR + "materials/signs.tres") as ShaderMaterial
			check(signs.get_shader_parameter("crowd_cards") == false, "desktop crowd cards are off (the figures replace them)")
		else:
			check(crowd == null and scatter == null, "the phone scene keeps its cards and builds no crowd or scatter")
			var lsigns := load(DIR + "materials/low/signs.tres") as ShaderMaterial
			check(lsigns.get_shader_parameter("crowd_cards") == true, "phone crowd cards are on")
		scene.queue_free()

