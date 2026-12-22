extends RefCounted
## Bounding volume hierarchy for Ray traced reflections, built on the CPU.
##
## Two steps, so the slow one can run on a worker thread:
##   gather(root, base, colours)  main thread: reads the meshes, transforms and
##       materials a loaded scene gives (MeshInstance3D surfaces, triangles
##       only, visible nodes only) into a "soup": three corners per triangle
##       plus a base colour, flags and emission per triangle.
##   build(soup, node_offset, tri_offset)  any thread, touches nothing but the
##       packed arrays it is given: Morton order (native sort), split at the
##       highest differing Morton bit (median split where that would pass the
##       depth limit), boxes bottom up, packed for the compute shader.
##
## Layout the shader walks (rt_shaders.gd, traverse()):
##   nodes: 4 vec4 per inner node, both children's boxes held in the parent:
##          (left.min, left.ref) (left.max, left.count) (right.min, right.ref) (right.max, right.count)
##          count > 0: a leaf, ref = first triangle; count = 0: ref = inner node; count < 0: empty.
##   tris:  3 vec4 per triangle: (v0, colour) (v1 - v0, flags) (v2 - v0, emission)
##          colour = sqrt(linear rgb) packed as one 24 bit integer held in a float.
## Every index is held in a float: exact below 16 777 216, far above any track.

const LEAF := 4
## The shader's stack holds STACK_SIZE entries; the build never goes deeper.
const MAX_DEPTH := 30
const MAX_TRIS := 1 << 20
const MORTON_BITS := 14
const FLAG_PAINT := 1
## benchmark only: a smooth surface that reflects
const FLAG_SMOOTH := 2
const NODE_FLOATS := 16
const BOX_PAD := Vector3(1e-3, 1e-3, 1e-3)
const TRI_FLOATS := 12

static var _spread := PackedInt64Array()


# --- gather (main thread) ---------------------------------------------------

## An empty soup.
static func soup() -> Dictionary:
	return {"v": PackedVector3Array(), "a": PackedFloat32Array(), "skipped": 0}


## Adds every visible MeshInstance3D under root (root included) to the soup,
## with corners in the space of `base` (base * node transform chain). For a
## node inside the tree pass base = Transform3D() and world = true to use the
## global transforms. `exclude` holds nodes whose subtrees are left out.
## colours: material resource_name -> {"rgb": [r, g, b] linear, "emit": e, "paint": bool}.
static func gather(into: Dictionary, root: Node, base: Transform3D, colours: Dictionary,
		world: bool = false, exclude: Array = []) -> void:
	_gather_node(into, root, base, colours, world, exclude, true)


static func _gather_node(into: Dictionary, node: Node, xf: Transform3D, colours: Dictionary,
		world: bool, exclude: Array, is_root: bool) -> void:
	if exclude.has(node):
		return
	var here := xf
	if node is Node3D:
		var n3 := node as Node3D
		if not n3.visible:
			return
		if world:
			here = n3.global_transform
		elif not is_root:
			here = xf * n3.transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		_add_mesh(into, node as MeshInstance3D, here, colours)
	for c in node.get_children():
		_gather_node(into, c, here, colours, world, exclude, false)


static func _add_mesh(into: Dictionary, mi: MeshInstance3D, xf: Transform3D, colours: Dictionary) -> void:
	var mesh := mi.mesh
	var v: PackedVector3Array = into["v"]
	var a: PackedFloat32Array = into["a"]
	for s in mesh.get_surface_count():
		if mesh is ArrayMesh and (mesh as ArrayMesh).surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
			into["skipped"] = int(into["skipped"]) + 1
			continue
		var arrays := mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = xf * (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array)
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if idx.is_empty():
			idx.resize(verts.size() - verts.size() % 3)
			for k in idx.size():
				idx[k] = k
		var look := surface_look(mi.get_active_material(s), colours)
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		var img: Image = look.get("image")
		var per_tri := img != null and uvs.size() == verts.size()
		var tri_count := idx.size() / 3
		var base_v := v.size()
		var base_a := a.size()
		v.resize(base_v + tri_count * 3)
		a.resize(base_a + tri_count * 3)
		var packed := float(pack_colour(look["rgb"]))
		var flags := float(look["flags"])
		var emit := float(look["emit"])
		var tint: Color = look["rgb"]
		var w := img.get_width() if per_tri else 0
		var h := img.get_height() if per_tri else 0
		for t in tri_count:
			var i0 := idx[t * 3]
			var i1 := idx[t * 3 + 1]
			var i2 := idx[t * 3 + 2]
			v[base_v + t * 3] = verts[i0]
			v[base_v + t * 3 + 1] = verts[i1]
			v[base_v + t * 3 + 2] = verts[i2]
			var col := packed
			if per_tri:
				var uv := (uvs[i0] + uvs[i1] + uvs[i2]) / 3.0
				var px := clampi(int(fposmod(uv.x, 1.0) * w), 0, w - 1)
				var py := clampi(int(fposmod(uv.y, 1.0) * h), 0, h - 1)
				col = float(pack_colour(img.get_pixel(px, py).srgb_to_linear() * tint))
			a[base_a + t * 3] = col
			a[base_a + t * 3 + 1] = flags
			a[base_a + t * 3 + 2] = emit
	into["v"] = v
	into["a"] = a


## What a hit on this material looks like: {"rgb": Color (linear), "flags", "emit",
## "image": Image to sample per triangle at its UV, or null}.
## Order: the colour table (by material name), a car paint parameter, a
## StandardMaterial3D's albedo and emission, a shader's first colour parameter
## times its first albedo-like texture (a palette texture is sampled per
## triangle, any other is averaged), else mid grey.
static func surface_look(mat: Material, colours: Dictionary) -> Dictionary:
	var out := {"rgb": Color(0.5, 0.5, 0.5), "flags": 0, "emit": 0.0, "image": null}
	if mat == null:
		return out
	var key := mat.resource_name
	if colours.has(key):
		var e: Dictionary = colours[key]
		var c: Array = e.get("rgb", [0.5, 0.5, 0.5])
		out["rgb"] = Color(c[0], c[1], c[2])
		out["emit"] = float(e.get("emit", 0.0))
		out["flags"] = FLAG_PAINT if bool(e.get("paint", false)) else 0
		return out
	if mat is BaseMaterial3D:
		var bm := mat as BaseMaterial3D
		var c := bm.albedo_color.srgb_to_linear()
		if bm.albedo_texture != null:
			c *= _average(bm.albedo_texture)
		out["rgb"] = Color(c.r, c.g, c.b)
		if bm.emission_enabled:
			out["emit"] = bm.emission_energy_multiplier
			out["rgb"] = bm.emission.srgb_to_linear()
		return out
	if mat is ShaderMaterial and (mat as ShaderMaterial).shader != null:
		var sm := mat as ShaderMaterial
		var colour_param := ""
		var tex_param := ""
		for u: Dictionary in sm.shader.get_shader_uniform_list():
			var uname := String(u.get("name", ""))
			if int(u.get("type", 0)) == TYPE_COLOR and colour_param.is_empty():
				colour_param = uname
			elif int(u.get("type", 0)) == TYPE_OBJECT and tex_param.is_empty() and \
					(uname.contains("albedo") or uname.contains("diff") or uname.contains("palette")):
				tex_param = uname
		if sm.shader.get_shader_uniform_list().any(func(u: Dictionary) -> bool: return u.get("name", "") == "paint_colour"):
			colour_param = "paint_colour"
			out["flags"] = FLAG_PAINT
		var rgb := Color(1, 1, 1)
		if not colour_param.is_empty():
			var c: Variant = _param(sm, colour_param)
			if c is Color:
				rgb = (c as Color).srgb_to_linear()
			elif c is Vector3:
				rgb = Color((c as Vector3).x, (c as Vector3).y, (c as Vector3).z).srgb_to_linear()
		if not tex_param.is_empty():
			var tex := _param(sm, tex_param) as Texture2D
			if tex != null:
				if tex_param.contains("palette"):
					var img := _image(tex)
					if img != null:
						out["image"] = img
				else:
					rgb *= _average(tex)
		if colour_param.is_empty() and tex_param.is_empty():
			rgb = Color(0.5, 0.5, 0.5)
		out["rgb"] = Color(rgb.r, rgb.g, rgb.b)
	return out


static func _param(sm: ShaderMaterial, pname: String) -> Variant:
	var v: Variant = sm.get_shader_parameter(pname)
	if v == null:
		v = RenderingServer.shader_get_parameter_default(sm.shader.get_rid(), pname)
	return v


static func _image(tex: Texture2D) -> Image:
	var img := tex.get_image()
	if img == null:
		return null
	img = img.duplicate() as Image
	if img.is_compressed():
		if img.decompress() != OK:
			return null
	img.clear_mipmaps()
	img.convert(Image.FORMAT_RGBA8)
	return img


## Linear average colour of a texture (sRGB texels).
static func _average(tex: Texture2D) -> Color:
	var img := _image(tex)
	if img == null:
		return Color(1, 1, 1)
	_shrink(img)
	var sum := Color(0, 0, 0, 0)
	for y in img.get_height():
		for x in img.get_width():
			sum += img.get_pixel(x, y).srgb_to_linear()
	var n := float(img.get_width() * img.get_height())
	return Color(sum.r / n, sum.g / n, sum.b / n)


static func _shrink(img: Image) -> void:
	while img.get_width() > 16 or img.get_height() > 16:
		img.resize(maxi(img.get_width() / 2, 1), maxi(img.get_height() / 2, 1), Image.INTERPOLATE_BILINEAR)


## sqrt(linear) per channel, 8 bits each, as one integer below 2^24.
static func pack_colour(c: Color) -> int:
	var r := clampi(int(round(sqrt(maxf(c.r, 0.0)) * 255.0)), 0, 255)
	var g := clampi(int(round(sqrt(maxf(c.g, 0.0)) * 255.0)), 0, 255)
	var b := clampi(int(round(sqrt(maxf(c.b, 0.0)) * 255.0)), 0, 255)
	return (r << 16) | (g << 8) | b


static func unpack_colour(p: int) -> Color:
	var c := Color(((p >> 16) & 255) / 255.0, ((p >> 8) & 255) / 255.0, (p & 255) / 255.0)
	return Color(c.r * c.r, c.g * c.g, c.b * c.b)


# --- build (any thread) -----------------------------------------------------

## Long thin triangles (walls, kerbs, verges hundreds of metres long) make
## boxes that overlap everything. This cuts every triangle whose longest edge
## is over max_edge at that edge's middle, at most max_cuts times, so its
## pieces have tight boxes. The pieces are the same surface. Any thread.
static func split_long(s: Dictionary, max_edge: float, max_cuts: int) -> Dictionary:
	var v: PackedVector3Array = s["v"]
	var a: PackedFloat32Array = s["a"]
	var ov := PackedVector3Array()
	var oa := PackedFloat32Array()
	var stack: Array[Vector3] = []
	var depth := PackedInt32Array()
	var lim2 := max_edge * max_edge
	for i in v.size() / 3:
		var p0 := v[i * 3]
		var p1 := v[i * 3 + 1]
		var p2 := v[i * 3 + 2]
		var c0 := a[i * 3]
		var c1 := a[i * 3 + 1]
		var c2 := a[i * 3 + 2]
		if maxf(p0.distance_squared_to(p1), maxf(p1.distance_squared_to(p2), p2.distance_squared_to(p0))) <= lim2:
			ov.append(p0)
			ov.append(p1)
			ov.append(p2)
			oa.append(c0)
			oa.append(c1)
			oa.append(c2)
			continue
		stack.append_array([p0, p1, p2])
		depth.append(0)
		while not depth.is_empty():
			var d := depth[depth.size() - 1]
			depth.resize(depth.size() - 1)
			var n := stack.size()
			var q2 := stack[n - 1]
			var q1 := stack[n - 2]
			var q0 := stack[n - 3]
			stack.resize(n - 3)
			var e01 := q0.distance_squared_to(q1)
			var e12 := q1.distance_squared_to(q2)
			var e20 := q2.distance_squared_to(q0)
			var m := maxf(e01, maxf(e12, e20))
			if m <= lim2 or d >= max_cuts:
				ov.append(q0)
				ov.append(q1)
				ov.append(q2)
				oa.append(c0)
				oa.append(c1)
				oa.append(c2)
				continue
			if m == e01:
				var h := (q0 + q1) * 0.5
				stack.append_array([q0, h, q2, h, q1, q2])
			elif m == e12:
				var h := (q1 + q2) * 0.5
				stack.append_array([q0, q1, h, q0, h, q2])
			else:
				var h := (q2 + q0) * 0.5
				stack.append_array([q0, q1, h, h, q1, q2])
			depth.append(d + 1)
			depth.append(d + 1)
	return {"v": ov, "a": oa, "skipped": s.get("skipped", 0)}

## Call once on the main thread before the first build (fills a lookup table).
static func prepare() -> void:
	if _spread.size() == 1 << MORTON_BITS:
		return
	var t := PackedInt64Array()
	t.resize(1 << MORTON_BITS)
	for x in t.size():
		var r := 0
		for b in MORTON_BITS:
			if x & (1 << b):
				r |= 1 << (3 * b)
		t[x] = r
	_spread = t


## Builds the hierarchy over a soup. Node and triangle indices written into
## the packed arrays are offset by node_offset and tri_offset, so several
## hierarchies can share one buffer. Returns
## {"nodes": PackedFloat32Array, "tris": PackedFloat32Array, "node_count", "tri_count",
##  "depth", "bounds": AABB, "ms"}.
static func build(s: Dictionary, node_offset: int = 0, tri_offset: int = 0) -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var v: PackedVector3Array = s["v"]
	var attr: PackedFloat32Array = s["a"]
	var n := mini(v.size() / 3, MAX_TRIS)
	var out := {"nodes": PackedFloat32Array(), "tris": PackedFloat32Array(), "node_count": 0,
			"tri_count": n, "depth": 0, "bounds": AABB(), "ms": 0.0, "truncated": v.size() / 3 - n}
	# centroids and their bounds
	var cen := PackedVector3Array()
	cen.resize(n)
	var cmin := Vector3(INF, INF, INF)
	var cmax := -cmin
	for i in n:
		var c := (v[i * 3] + v[i * 3 + 1] + v[i * 3 + 2]) / 3.0
		cen[i] = c
		cmin = cmin.min(c)
		cmax = cmax.max(c)
	# Morton keys: code << 20 | triangle, sorted natively
	var ext := (cmax - cmin).max(Vector3(1e-6, 1e-6, 1e-6))
	var scale := Vector3(float((1 << MORTON_BITS) - 1), float((1 << MORTON_BITS) - 1), float((1 << MORTON_BITS) - 1)) / ext
	var keys := PackedInt64Array()
	keys.resize(n)
	var sp := _spread
	for i in n:
		var q := (cen[i] - cmin) * scale
		var code: int = sp[int(q.x)] | (sp[int(q.y)] << 1) | (sp[int(q.z)] << 2)
		keys[i] = (code << 20) | i
	keys.sort()
	cen = PackedVector3Array()
	# topology: inner nodes only; children are leaves or inner nodes
	var ref := PackedInt32Array()   # 2 per node
	var cnt := PackedInt32Array()   # 2 per node (>0 leaf size, 0 inner, -1 empty)
	var queue := PackedInt32Array() # node, lo, hi, depth
	var max_depth := 0
	_new_node(ref, cnt)
	if n <= LEAF:
		ref[0] = 0
		cnt[0] = n if n > 0 else -1
		ref[1] = 0
		cnt[1] = -1
	else:
		queue.append_array([0, 0, n, 1])
	var head := 0
	while head < queue.size():
		var node := queue[head]
		var lo := queue[head + 1]
		var hi := queue[head + 2]
		var depth := queue[head + 3]
		head += 4
		max_depth = maxi(max_depth, depth)
		var mid := _split(keys, lo, hi, depth)
		for side in 2:
			var a := lo if side == 0 else mid
			var b := mid if side == 0 else hi
			if b - a <= LEAF:
				ref[node * 2 + side] = a
				cnt[node * 2 + side] = b - a
			else:
				var k := _new_node(ref, cnt)
				ref[node * 2 + side] = k
				cnt[node * 2 + side] = 0
				queue.append_array([k, a, b, depth + 1])
	queue = PackedInt32Array()
	var node_count := cnt.size() / 2
	# triangles in sorted order, and their boxes
	var tris := PackedFloat32Array()
	tris.resize(n * TRI_FLOATS)
	var tmin := PackedVector3Array()
	var tmax := PackedVector3Array()
	tmin.resize(n)
	tmax.resize(n)
	for p in n:
		var i := keys[p] & 0xFFFFF
		var a0 := v[i * 3]
		var a1 := v[i * 3 + 1]
		var a2 := v[i * 3 + 2]
		var e1 := a1 - a0
		var e2 := a2 - a0
		var o := p * TRI_FLOATS
		tris[o] = a0.x
		tris[o + 1] = a0.y
		tris[o + 2] = a0.z
		tris[o + 3] = attr[i * 3]
		tris[o + 4] = e1.x
		tris[o + 5] = e1.y
		tris[o + 6] = e1.z
		tris[o + 7] = attr[i * 3 + 1]
		tris[o + 8] = e2.x
		tris[o + 9] = e2.y
		tris[o + 10] = e2.z
		tris[o + 11] = attr[i * 3 + 2]
		tmin[p] = a0.min(a1).min(a2)
		tmax[p] = a0.max(a1).max(a2)
	keys = PackedInt64Array()
	# boxes bottom up: a child node always has a higher index than its parent
	var nodes := PackedFloat32Array()
	nodes.resize(node_count * NODE_FLOATS)
	var nmin := PackedVector3Array()
	var nmax := PackedVector3Array()
	nmin.resize(node_count)
	nmax.resize(node_count)
	for k in range(node_count - 1, -1, -1):
		var bmin_all := Vector3(INF, INF, INF)
		var bmax_all := -bmin_all
		for side in 2:
			var r := ref[k * 2 + side]
			var c := cnt[k * 2 + side]
			var bmin := Vector3(1e30, 1e30, 1e30)
			var bmax := Vector3(-1e30, -1e30, -1e30)
			var stored_ref := 0.0
			if c > 0:
				for p in range(r, r + c):
					bmin = bmin.min(tmin[p])
					bmax = bmax.max(tmax[p])
				# a hair of padding: flat boxes (pools, road) must not lose
				# grazing hits to rounding in the box test
				bmin -= BOX_PAD
				bmax += BOX_PAD
				stored_ref = float(r + tri_offset)
			elif c == 0:
				bmin = nmin[r]
				bmax = nmax[r]
				stored_ref = float(r + node_offset)
			if c >= 0:
				bmin_all = bmin_all.min(bmin)
				bmax_all = bmax_all.max(bmax)
			var o := k * NODE_FLOATS + side * 8
			nodes[o] = bmin.x
			nodes[o + 1] = bmin.y
			nodes[o + 2] = bmin.z
			nodes[o + 3] = stored_ref
			nodes[o + 4] = bmax.x
			nodes[o + 5] = bmax.y
			nodes[o + 6] = bmax.z
			nodes[o + 7] = float(c)
		nmin[k] = bmin_all
		nmax[k] = bmax_all
	out["nodes"] = nodes
	out["tris"] = tris
	out["node_count"] = node_count
	out["depth"] = max_depth
	out["bounds"] = AABB(nmin[0], nmax[0] - nmin[0]) if n > 0 else AABB()
	out["ms"] = (Time.get_ticks_usec() - t0) / 1000.0
	return out


static func _new_node(ref: PackedInt32Array, cnt: PackedInt32Array) -> int:
	var k := cnt.size() / 2
	ref.append(0)
	ref.append(0)
	cnt.append(-1)
	cnt.append(-1)
	return k


## Where to split the sorted range [lo, hi): at the highest Morton bit that
## differs, or the middle when the codes are equal or the bit split would let
## the tree grow past MAX_DEPTH.
static func _split(keys: PackedInt64Array, lo: int, hi: int, depth: int) -> int:
	var median := (lo + hi) >> 1
	var a := keys[lo] >> 20
	var b := keys[hi - 1] >> 20
	if a == b:
		return median
	var diff := a ^ b
	var bit := 0
	for step: int in [32, 16, 8, 4, 2, 1]:
		if (diff >> (bit + step)) != 0:
			bit += step
	# first key in the range with that bit set (all share the bits above it)
	var l := lo
	var r := hi - 1
	while l < r:
		var m := (l + r) >> 1
		if ((keys[m] >> 20) >> bit) & 1:
			r = m
		else:
			l = m + 1
	var mid := l
	var larger := maxi(mid - lo, hi - mid)
	if depth + _levels(larger) > MAX_DEPTH:
		return median
	return mid


## Levels a balanced tree needs below a node of this many triangles.
static func _levels(count: int) -> int:
	var leaves := (count + LEAF - 1) / LEAF
	var lv := 0
	while (1 << lv) < leaves:
		lv += 1
	return lv


## Copies hierarchies built with offsets into one pair of arrays.
static func concat(parts: Array) -> Dictionary:
	var nodes := PackedFloat32Array()
	var tris := PackedFloat32Array()
	for p: Dictionary in parts:
		nodes.append_array(p["nodes"])
		tris.append_array(p["tris"])
	return {"nodes": nodes, "tris": tris}
