extends Node3D
## Lowtide's desktop crowd: one figure per spectator from crowd.json (written
## by art_src/tracks/lowtide/build_lowtide.py from props.py: the grandstand
## seats and the people standing behind the fences), drawn as MultiMeshes in
## small cells, a cheap figure from NEAR_END out and a detailed one (about 750
## triangles) within it, swapped with a dithered fade. The figures take the
## place's street light from the same baked light map as every other surface
## (see shaders/crowd.gdshader); the phone variant keeps its crowd cards.
## place.gd adds this on the desktop scene only. Copied from Saltline's crowd.

const CROWD_JSON := "res://games/unleashed/tracks/lowtide/crowd.json"
const SHADER := "res://games/unleashed/tracks/lowtide/shaders/crowd.gdshader"
## shirt and jacket colours seen in a real stand: mostly muted, a few bright
const TOPS := [Color(0.16, 0.17, 0.2), Color(0.88, 0.88, 0.85), Color(0.25, 0.33, 0.55), Color(0.65, 0.16, 0.13),
		Color(0.78, 0.78, 0.74), Color(0.8, 0.68, 0.35), Color(0.15, 0.45, 0.42), Color(0.95, 0.52, 0.2),
		Color(0.55, 0.55, 0.6), Color(0.72, 0.66, 0.58), Color(0.92, 0.92, 0.9), Color(0.9, 0.28, 0.3)]
## how far a figure is drawn (metres); beyond it the stand reads by its seats
const DRAW_FAR := 450.0
## size of a crowd cell (metres): small enough to swap detail at NEAR_END
const CELL := 10.0
## within this distance of a cell (metres) its spectators are the detailed
## figures; beyond it, the cheap ones. LOD_MARGIN is the dithered cross-fade.
## Lowtide's fence crowds stand a few metres from the road, so the detailed
## figures stop at 22 m (worst grid view about 0.26 M near triangles).
const NEAR_END := 22.0
const LOD_MARGIN := 2.0
## the place material whose light map settings the figures share
const PROPS_MAT := "res://games/unleashed/tracks/lowtide/materials/props.tres"
const LIGHT_PARAMS := ["lightmap", "lm_rect", "lm_scale", "lm_strength", "night_ambient"]
var _mat: ShaderMaterial

## cheap (far) figures and their MultiMeshes, the direct children of this
## node; the detailed figures live under the child "Near"
var count := 0
var multimeshes := 0
var near_multimeshes := 0


static func load_seats() -> Array:
	if not FileAccess.file_exists(CROWD_JSON):
		return []
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(CROWD_JSON))
	return (d as Dictionary).get("seats", []) if d is Dictionary else []


func _ready() -> void:
	var seats := load_seats()
	var mat := ShaderMaterial.new()
	mat.shader = load(SHADER)
	var tops := PackedVector3Array()
	for c: Color in TOPS:
		tops.append(Vector3(c.r, c.g, c.b))
	mat.set_shader_parameter("tops", tops)
	_mat = mat
	sync_light()
	# each seat's person (turn, scale, colours, phase) is drawn in seat order,
	# so both levels of detail show the same person whatever the cells are
	var rnd := RandomNumberGenerator.new()
	rnd.seed = 7
	var xforms: Array[Basis] = []
	var whos: Array[Color] = []
	for st: Array in seats:
		var sc := rnd.randf_range(0.92, 1.08)
		xforms.append(Basis(Vector3.UP, float(st[3]) + rnd.randf_range(-0.25, 0.25)).scaled(Vector3(sc, sc, sc)))
		whos.append(Color(rnd.randf(), rnd.randf(), rnd.randf(), rnd.randf()))
	# visibility ranges are judged per MultiMesh (its box), so the seats go
	# into small cells: each cell swaps between its detailed and cheap figures
	# by its own distance
	var cells := {}
	for i in seats.size():
		var st: Array = seats[i]
		var key := Vector3i(int(st[4]), floori(float(st[0]) / CELL), floori(float(st[2]) / CELL))
		if not cells.has(key):
			cells[key] = []
		(cells[key] as Array).append(i)
	var far_meshes := [figure(false), figure(true)]
	var near_meshes := [figure_near(false), figure_near(true)]
	var near_root := Node3D.new()
	near_root.name = "Near"
	add_child(near_root)
	for key: Vector3i in cells:
		var list: Array = cells[key]
		var centre := Vector3.ZERO
		for i: int in list:
			var st: Array = seats[i]
			centre += Vector3(st[0], st[1], st[2])
		centre /= list.size()
		var label := "%s_%d_%d" % ["Standing" if key.x == 1 else "Seated", key.y, key.z]
		for near: bool in [false, true]:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = true
			mm.mesh = (near_meshes if near else far_meshes)[key.x]
			mm.instance_count = list.size()
			for k in list.size():
				var i: int = list[k]
				var st: Array = seats[i]
				mm.set_instance_transform(k, Transform3D(xforms[i], Vector3(st[0], st[1], st[2]) - centre))
				mm.set_instance_custom_data(k, whos[i])
			var mi := MultiMeshInstance3D.new()
			mi.name = label
			mi.position = centre
			mi.multimesh = mm
			mi.material_override = mat
			# the stands are roofed and the street lamps cast no shadows: the
			# figures cast none either
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			if near:
				mi.visibility_range_end = NEAR_END
				mi.visibility_range_end_margin = LOD_MARGIN
				near_root.add_child(mi)
				near_multimeshes += 1
			else:
				mi.visibility_range_begin = NEAR_END
				mi.visibility_range_begin_margin = LOD_MARGIN
				mi.visibility_range_end = DRAW_FAR
				add_child(mi)
				count += mm.instance_count
				multimeshes += 1


## Copies the street light (light map and its strength for the current
## light) from the place's props material; place.gd calls it again from
## set_light.
func sync_light() -> void:
	if _mat == null or not ResourceLoader.exists(PROPS_MAT):
		return
	var src := load(PROPS_MAT) as ShaderMaterial
	if src == null:
		return
	for k: String in LIGHT_PARAMS:
		var v: Variant = src.get_shader_parameter(k)
		if v != null:
			_mat.set_shader_parameter(k, v)


## A spectator facing +Z, the seat's top at the origin. COLOR.r: 0 legs,
## 0.5 top and arms, 0.75 hair (the head's crown), 1 face.
static func figure(standing: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lift := 0.42 if standing else 0.0
	if standing:
		_box(st, Vector3(-0.17, -0.42, -0.08), Vector3(-0.03, lift, 0.08), 0.0)
		_box(st, Vector3(0.03, -0.42, -0.08), Vector3(0.17, lift, 0.08), 0.0)
	else:
		_box(st, Vector3(-0.18, 0.0, 0.0), Vector3(0.18, 0.14, 0.44), 0.0)        # thighs
		_box(st, Vector3(-0.17, -0.42, 0.36), Vector3(0.17, 0.0, 0.48), 0.0)      # shins
	_taper(st, lift, lift + 0.58, Vector2(0.16, 0.1), Vector2(0.21, 0.12), 0.5)     # torso: waist to shoulders
	_box(st, Vector3(-0.27, lift + 0.18, -0.07), Vector3(-0.2, lift + 0.56, 0.07), 0.5)   # arms
	_box(st, Vector3(0.2, lift + 0.18, -0.07), Vector3(0.27, lift + 0.56, 0.07), 0.5)
	_head(st, Vector3(0.0, lift + 0.6, -0.005), 0.095, 0.22)
	return st.commit()


## A tapered block from y0 (half widths w0) to y1 (half widths w1), its
## sides only: shoulders broader than the waist.
static func _taper(st: SurfaceTool, y0: float, y1: float, w0: Vector2, w1: Vector2, part: float) -> void:
	var lo := [Vector3(-w0.x, y0, -w0.y), Vector3(w0.x, y0, -w0.y), Vector3(w0.x, y0, w0.y), Vector3(-w0.x, y0, w0.y)]
	var hi := [Vector3(-w1.x, y1, -w1.y), Vector3(w1.x, y1, -w1.y), Vector3(w1.x, y1, w1.y), Vector3(-w1.x, y1, w1.y)]
	var normals := [Vector3.FORWARD, Vector3.RIGHT, Vector3.BACK, Vector3.LEFT]
	st.set_color(Color(part, 0, 0))
	for k in 4:
		var k2 := (k + 1) % 4
		st.set_normal(normals[k])
		for v: Vector3 in [lo[k], lo[k2], hi[k2], lo[k], hi[k2], hi[k]]:
			st.add_vertex(v)
	st.set_normal(Vector3.UP)
	for v: Vector3 in [hi[0], hi[1], hi[2], hi[0], hi[2], hi[3]]:
		st.add_vertex(v)


## A head: an eight sided prism with a domed top.
static func _head(st: SurfaceTool, base: Vector3, r: float, h: float) -> void:
	st.set_color(Color(1.0, 0, 0))
	var top := base + Vector3(0, h, 0)
	for k in 8:
		var a0 := TAU * k / 8.0
		var a1 := TAU * (k + 1) / 8.0
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var p0 := base + d0 * r * 0.85
		var p1 := base + d1 * r * 0.85
		var q0 := base + d0 * r + Vector3(0, h * 0.65, 0)
		var q1 := base + d1 * r + Vector3(0, h * 0.65, 0)
		st.set_color(Color(1.0, 0, 0))
		st.set_normal(((d0 + d1) * 0.5).normalized())
		for v: Vector3 in [p0, p1, q1, p0, q1, q0]:
			st.add_vertex(v)
		st.set_normal((((d0 + d1) * 0.5).normalized() + Vector3.UP).normalized())
		st.set_color(Color(0.75, 0, 0))
		for v: Vector3 in [q0, q1, top]:
			st.add_vertex(v)


static func _box(st: SurfaceTool, a: Vector3, b: Vector3, part: float) -> void:
	var c := [Vector3(a.x, a.y, a.z), Vector3(b.x, a.y, a.z), Vector3(b.x, b.y, a.z), Vector3(a.x, b.y, a.z),
			Vector3(a.x, a.y, b.z), Vector3(b.x, a.y, b.z), Vector3(b.x, b.y, b.z), Vector3(a.x, b.y, b.z)]
	# faces with their outward normals (no underside: never seen); the
	# material draws both sides, so winding does not matter
	var faces := [[[0, 3, 2, 1], Vector3.BACK * -1.0], [[4, 5, 6, 7], Vector3.BACK], [[0, 4, 7, 3], Vector3.LEFT],
			[[1, 2, 6, 5], Vector3.RIGHT], [[3, 7, 6, 2], Vector3.UP]]
	st.set_color(Color(part, 0, 0))
	for f: Array in faces:
		st.set_normal(f[1])
		var q: Array = f[0]
		for idx: int in [q[0], q[1], q[2], q[0], q[2], q[3]]:
			st.add_vertex(c[idx])


## The detailed spectator for the near cells (about 750 triangles), the same
## proportions as figure() so the swap at NEAR_END is not seen: tapered limb
## tubes with elbows and knees, a lathed torso with chest, shoulders and
## hips, a neck, an ellipsoid head with brow, nose, chin and eye shadows, a
## hair cap, hands and shoes, all with smooth normals. COLOR.r is the part
## (0 trousers, 0.25 shoes, 0.5 top, 0.75 hair or cap, 1 skin), COLOR.g a
## baked occlusion (0 open, 1 shut), COLOR.b marks the cap's brim tip (the
## shader folds it away on a bare head) and COLOR.a its angle around the head.
static func figure_near(standing: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lift := 0.42 if standing else 0.0
	var id := Transform3D.IDENTITY
	# a seated spectator leans a little forward over their knees
	var pivot := Vector3(0, 0.05, 0)
	var lean := id if standing else Transform3D(Basis.IDENTITY, pivot) \
			* Transform3D(Basis(Vector3.RIGHT, 0.12), Vector3.ZERO) * Transform3D(Basis.IDENTITY, -pivot)
	# torso: hips in trousers, a belt line, then the top up to the shoulders
	var L := lift
	_lathe(st, lean, [
		[L + 0.0, 0.13, 0.09, 0.0, 0.0, 0.3, 0.0],
		[L + 0.1, 0.165, 0.11, 0.0, 0.0, 0.0, 0.1],
		[L + 0.15, 0.16, 0.105, 0.0, 0.0, 0.0, 0.1],
		[L + 0.15, 0.16, 0.105, 0.0, 0.5, 0.05, 0.1],
		[L + 0.25, 0.15, 0.1, 0.005, 0.5, 0.0, 0.15],
		[L + 0.37, 0.165, 0.115, 0.012, 0.5, 0.0, 0.4],
		[L + 0.46, 0.185, 0.112, 0.008, 0.5, 0.0, 0.35],
		[L + 0.53, 0.195, 0.1, 0.0, 0.5, 0.0, 0.1],
		[L + 0.585, 0.135, 0.075, -0.005, 0.5, 0.15, 0.0],
		[L + 0.615, 0.06, 0.05, -0.005, 0.5, 0.35, 0.0],
	], 10)
	# neck, head and hair
	_tube(st, lean, [Vector3(0, L + 0.55, -0.012), Vector3(0, L + 0.665, -0.004)],
			[0.046, 0.04], 6, [1.0, 1.0], [0.55, 0.35], Vector3.ZERO)
	var hc := Vector3(0, L + 0.71, 0.0)
	var hr := Vector3(0.078, 0.108, 0.092)
	_head_near(st, lean, hc, hr)
	_hair(st, lean, hc, hr)
	_brim(st, lean, hc, hr)
	# arms (short sleeves to above the elbow) and hands
	for sx: float in [-1.0, 1.0]:
		var sh := Vector3(0.188 * sx, L + 0.515, -0.005)
		var arm: Array
		var hand: Array
		if standing:
			arm = [sh, Vector3(0.212 * sx, L + 0.4, -0.012), Vector3(0.226 * sx, L + 0.33, -0.014),
					Vector3(0.226 * sx, L + 0.33, -0.014), Vector3(0.232 * sx, L + 0.265, -0.012),
					Vector3(0.236 * sx, L + 0.06, 0.018)]
			hand = [Vector3(0.236 * sx, L + 0.06, 0.018), Vector3(0.236 * sx, L + 0.0, 0.022),
					Vector3(0.234 * sx, L - 0.075, 0.024)]
		else:
			var s2: Vector3 = lean * sh
			var el := Vector3(0.222 * sx, 0.27, 0.11)
			var mid := s2.lerp(el, 0.45) + Vector3(0.012 * sx, 0, 0)
			var sl := s2.lerp(el, 0.72)
			arm = [s2, mid, sl, sl, el, Vector3(0.15 * sx, 0.192, 0.36)]
			hand = [Vector3(0.15 * sx, 0.192, 0.36), Vector3(0.138 * sx, 0.186, 0.42),
					Vector3(0.128 * sx, 0.178, 0.5)]
		# the sleeve's end is a doubled point: the colour changes there
		_tube(st, id, arm, [0.056, 0.05, 0.047, 0.04, 0.038, 0.028], 6,
				[0.5, 0.5, 0.5, 1.0, 1.0, 1.0], [0.45, 0.25, 0.1, 0.05, 0.0, 0.0], Vector3(-sx, 0, 0))
		# palms face the thighs when standing and lie on them when seated
		_tube(st, id, hand, [0.03, 0.036, 0.0], 6, [1.0, 1.0, 1.0], [0.1, 0.05, 0.1], Vector3.ZERO,
				Vector2(0.6, 1.0) if standing else Vector2(1.0, 0.6))
		# legs: thigh, knee, calf, ankle, then the shoe
		var lx := 0.088 * sx
		var leg: Array
		var foot_z := 0.0
		if standing:
			leg = [Vector3(lx, L + 0.06, 0.0), Vector3(lx, L - 0.12, 0.004), Vector3(lx * 1.04, L - 0.4, 0.016),
					Vector3(lx * 1.06, L - 0.62, -0.008),
					Vector3(lx * 1.06, -0.36, -0.01)]
			foot_z = -0.01
		else:
			leg = [Vector3(lx, 0.085, 0.02), Vector3(lx, 0.09, 0.22), Vector3(lx * 1.04, 0.085, 0.4),
					Vector3(lx * 1.06, 0.045, 0.462), Vector3(lx * 1.08, -0.07, 0.474),
					Vector3(lx * 1.08, -0.36, 0.46)]
			foot_z = 0.46
		var leg_r: Array = [0.08, 0.072, 0.052, 0.053, 0.036] if standing \
				else [0.08, 0.072, 0.054, 0.052, 0.054, 0.036]
		var leg_p: Array = []
		var leg_ao: Array = []
		for k in leg.size():
			leg_p.append(0.0)
			leg_ao.append(0.35 if k == 0 else 0.15)
		_tube(st, id, leg, leg_r, 8, leg_p, leg_ao, Vector3(-sx, 0, 0) if standing else Vector3(0, -1, 0))
		var fx := lx * 1.07
		_tube(st, id, [Vector3(fx, -0.385, foot_z - 0.085), Vector3(fx, -0.38, foot_z - 0.05),
				Vector3(fx, -0.383, foot_z + 0.05), Vector3(fx * 1.02, -0.39, foot_z + 0.13),
				Vector3(fx * 1.02, -0.395, foot_z + 0.175)],
				[0.012, 0.045, 0.05, 0.043, 0.008], 6, [0.25, 0.25, 0.25, 0.25, 0.25],
				[0.2, 0.15, 0.15, 0.15, 0.2], Vector3(0, -1, 0), Vector2(1.15, 0.72))
	return st.commit()


## One triangle, its corners [position, normal, colour] mapped by xf, wound
## so its front faces along its normals (Godot's front faces are clockwise);
## slivers of no area are dropped.
static func _tri(st: SurfaceTool, xf: Transform3D, a: Array, b: Array, c: Array) -> void:
	var pa: Vector3 = xf * (a[0] as Vector3)
	var pb: Vector3 = xf * (b[0] as Vector3)
	var pc: Vector3 = xf * (c[0] as Vector3)
	var fn := (pb - pa).cross(pc - pa)
	if fn.length_squared() < 1e-12:
		return
	var na: Vector3 = (xf.basis * (a[1] as Vector3)).normalized()
	var nb: Vector3 = (xf.basis * (b[1] as Vector3)).normalized()
	var nc: Vector3 = (xf.basis * (c[1] as Vector3)).normalized()
	var order := [[pa, na, a[2]], [pb, nb, b[2]], [pc, nc, c[2]]]
	if fn.dot(na + nb + nc) > 0.0:
		order = [order[0], order[2], order[1]]
	for v: Array in order:
		st.set_color(v[2])
		st.set_normal(v[1])
		st.add_vertex(v[0])


## Joins two rings of equal size (closed loops) with quads.
static func _bridge(st: SurfaceTool, xf: Transform3D, r0: Array, r1: Array) -> void:
	var n := r0.size()
	for k in n:
		var k2 := (k + 1) % n
		_tri(st, xf, r0[k], r0[k2], r1[k2])
		_tri(st, xf, r0[k], r1[k2], r1[k])


## Closes a ring with a fan to one point.
static func _fan(st: SurfaceTool, xf: Transform3D, ring: Array, tip: Array) -> void:
	var n := ring.size()
	for k in n:
		_tri(st, xf, ring[k], ring[(k + 1) % n], tip)


## A tapered tube through pts with a ring of `sides` per point (radius
## radii[i], part parts[i], occlusion ao[i], strongest on the side facing
## `inner` when that is not zero). The rings follow the path without
## twisting; flat scales the ring's two axes (for hands and shoes). A point
## given twice makes a hard colour edge there.
static func _tube(st: SurfaceTool, xf: Transform3D, pts: Array, radii: Array, sides: int, parts: Array,
		ao: Array, inner: Vector3, flat := Vector2.ONE) -> void:
	var n := pts.size()
	var u := Vector3.ZERO
	var prev: Array = []
	for i in n:
		var p: Vector3 = pts[i]
		if i > 0 and p == pts[i - 1]:
			# a doubled point: the same ring again in the next part's colour
			var again: Array = []
			for e: Array in prev:
				again.append([e[0], e[1], Color(parts[i], ao[i], 0.0)])
			prev = again
			continue
		var pa: Vector3 = pts[maxi(i - 1, 0)]
		var pb: Vector3 = pts[mini(i + 1, n - 1)]
		var d := (pb - pa).normalized()
		if d.length_squared() < 0.5:
			d = ((pts[mini(i + 2, n - 1)] as Vector3) - (pts[maxi(i - 2, 0)] as Vector3)).normalized()
		if i == 0:
			u = d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.BACK).normalized()
		else:
			u = (u - d * u.dot(d)).normalized()
		var v := d.cross(u)
		var span := maxf(pa.distance_to(pb), 0.001)
		var slope := (float(radii[mini(i + 1, n - 1)]) - float(radii[maxi(i - 1, 0)])) / span
		var r: float = radii[i]
		var ring: Array = []
		for s in sides:
			var a := TAU * s / sides
			var ca := cos(a)
			var sa := sin(a)
			var pos := p + u * ca * r * flat.x + v * sa * r * flat.y
			var nrm := (u * ca * flat.y + v * sa * flat.x).normalized()
			nrm = (nrm - d * slope).normalized()
			var occ: float = ao[i]
			if inner != Vector3.ZERO:
				occ *= 0.3 + 0.7 * maxf(nrm.dot(inner), 0.0)
			ring.append([pos, nrm, Color(parts[i], occ, 0.0)])
		if i > 0:
			_bridge(st, xf, prev, ring)
		prev = ring


## A lathed body: rings [y, half width x, half depth z, z offset, part,
## occlusion all round, occlusion at the sides (under the arms)], bottom and
## top closed. Two rings at one height make a hard colour edge.
static func _lathe(st: SurfaceTool, xf: Transform3D, rings: Array, sides: int) -> void:
	var pos: Array = []
	for rg: Array in rings:
		var ring: Array = []
		for s in sides:
			var a := TAU * s / sides
			ring.append(Vector3(sin(a) * float(rg[1]), rg[0], cos(a) * float(rg[2]) + float(rg[3])))
		pos.append(ring)
	var prev: Array = []
	var n := rings.size()
	for i in n:
		var rg: Array = rings[i]
		var lo := maxi(i - 1, 0)
		var hi := mini(i + 1, n - 1)
		var ring: Array = []
		for s in sides:
			var a := TAU * s / sides
			var nh := Vector3(sin(a) / float(rg[1]), 0, cos(a) / float(rg[2])).normalized()
			var dp: Vector3 = (pos[hi][s] as Vector3) - (pos[lo][s] as Vector3)
			var ny := 0.0
			if dp.y > 0.001:
				ny = -dp.dot(nh) / dp.y
			var nrm := (nh + Vector3.UP * ny).normalized()
			var occ: float = float(rg[5]) + float(rg[6]) * pow(absf(sin(a)), 3.0)
			ring.append([pos[i][s], nrm, Color(rg[4], occ, 0.0)])
		if i == 0:
			_fan(st, xf, ring, [Vector3(0, float(rg[0]) - 0.012, 0), Vector3.DOWN, Color(rg[4], 0.4, 0.0)])
		else:
			_bridge(st, xf, prev, ring)
		if i == n - 1:
			_fan(st, xf, ring, [Vector3(0, float(rg[0]) + 0.006, float(rg[3])), Vector3.UP,
					Color(rg[4], 0.3, 0.0)])
		prev = ring


## The head's surface point at polar angle th (0 at the crown) and azimuth a
## (0 facing +Z): an ellipsoid narrowing at the jaw. Returns [point, normal].
static func _head_point(c: Vector3, r: Vector3, th: float, a: float, grow: float) -> Array:
	var jaw := 1.0 if th < 1.7 else lerpf(1.0, 0.8, clampf((th - 1.7) / 1.1, 0.0, 1.0))
	var e := Vector3(r.x * jaw, r.y, r.z) * grow
	var dir := Vector3(sin(a) * sin(th), cos(th), cos(a) * sin(th))
	return [c + dir * e, Vector3(dir.x / e.x, dir.y / e.y, dir.z / e.z).normalized()]


const HEAD_TH := [0.44, 0.87, 1.31, 1.66, 2.0, 2.44, 2.8]


static func _head_near(st: SurfaceTool, xf: Transform3D, c: Vector3, r: Vector3) -> void:
	var prev: Array = []
	for j in HEAD_TH.size():
		var ring: Array = []
		for k in 10:
			var hp := _head_point(c, r, HEAD_TH[j], TAU * k / 10.0, 1.0)
			var p: Vector3 = hp[0]
			var occ := 0.0
			if k == 0:
				p.z += [0.0, 0.0, 0.006, 0.02, 0.004, 0.008, 0.0][j]
				occ = [0.0, 0.0, 0.0, 0.0, 0.3, 0.1, 0.35][j]
			elif k == 1 or k == 9:
				occ = [0.0, 0.0, 0.3, 0.55, 0.1, 0.15, 0.4][j]
			else:
				occ = [0.0, 0.0, 0.0, 0.0, 0.05, 0.25, 0.45][j]
			ring.append([p, hp[1], Color(1.0, occ, 0.0)])
		if j == 0:
			_fan(st, xf, ring, [c + Vector3(0, r.y, 0), Vector3.UP, Color(1.0, 0.0, 0.0)])
		else:
			_bridge(st, xf, prev, ring)
		prev = ring
	_fan(st, xf, prev, [c + Vector3(0, -r.y * 0.97, 0.012), Vector3.DOWN, Color(1.0, 0.55, 0.0)])


## Where the hair ends at azimuth a: high at the forehead, over the ears at
## the sides, low at the nape.
static func _hairline(a: float) -> float:
	return lerpf(1.0, 1.95, (1.0 - cos(a)) * 0.5)


static func _hair(st: SurfaceTool, xf: Transform3D, c: Vector3, r: Vector3) -> void:
	var prev: Array = []
	for t: float in [0.3, 0.6, 0.85, 1.0]:
		var ring: Array = []
		for k in 10:
			var a := TAU * k / 10.0
			var hp := _head_point(c, r, t * _hairline(a), a, 1.012 + 0.07 * (1.0 - t * t * t))
			ring.append([hp[0], hp[1], Color(0.75, 0.2 if t == 1.0 else 0.0, 0.0)])
		if prev.is_empty():
			_fan(st, xf, ring, [c + Vector3(0, r.y * 1.08, 0), Vector3.UP, Color(0.75, 0.0, 0.0)])
		else:
			_bridge(st, xf, prev, ring)
		prev = ring


## A cap's peak over the forehead. Its tip corners carry COLOR.b = 1 and
## their angle in COLOR.a; on a bare head the shader pulls them back 0.07 m
## to the root, so the peak shrinks to nothing.
static func _brim(st: SurfaceTool, xf: Transform3D, c: Vector3, r: Vector3) -> void:
	var root: Array = []
	var tip: Array = []
	for a: float in [-1.0, -0.5, 0.0, 0.5, 1.0]:
		var hp := _head_point(c, r, _hairline(a) * 0.9, a, 1.07)
		var p: Vector3 = xf * (hp[0] as Vector3)
		var up := Vector3(0, 1, 0.25).normalized()
		root.append([p, up, Color(0.75, 0.1, 0.0, 0.5 + a * 0.5)])
		tip.append([p + Vector3(sin(a), 0, cos(a)) * 0.07 + Vector3(0, -0.012, 0), up,
				Color(0.75, 0.0, 1.0, 0.5 + a * 0.5)])
	for k in 4:
		_tri(st, Transform3D.IDENTITY, root[k], root[k + 1], tip[k + 1])
		_tri(st, Transform3D.IDENTITY, root[k], tip[k + 1], tip[k])
