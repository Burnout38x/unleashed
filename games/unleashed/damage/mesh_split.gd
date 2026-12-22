extends RefCounted
## Splits a car mesh into the panels that can come off (S7). The car models are
## one body mesh with many surfaces, so the loose parts are cut out of it by
## region: every triangle whose centre lies in a region's box goes to that
## region's mesh, the rest stays. The pieces share the body's vertices exactly,
## so before anything comes off the car looks the same (the same triangles,
## only grouped differently) and the cut edges meet.
##
## Regions are boxes in the mesh node's own space, worked out from the mesh's
## bounds (so they fit any car without relying on its node names):
##   bumper_front, bumper_rear, bonnet, wing, mirror_l, mirror_r
## A hover pod's shroud is a whole surface of a pad node (its paint surface).
## Runs on a worker thread from damage/car_damage.gd; pure data in, meshes out.

## Region boxes as fractions of the body's bounds: [x0, x1, y0, y1, z0, z1]
## (0 = min, 1 = max of the bounds; nose at z = 0 since the nose is -Z).
const REGIONS := {
	"bumper_front": [0.0, 1.0, 0.0, 0.42, 0.0, 0.085],
	"bumper_rear": [0.0, 1.0, 0.0, 0.40, 0.93, 1.0],
	"bonnet": [0.16, 0.84, 0.42, 1.0, 0.07, 0.30],
	"wing": [0.06, 0.94, 0.62, 1.0, 0.86, 1.0],
	"mirror_l": [0.0, 0.10, 0.55, 0.92, 0.30, 0.46],
	"mirror_r": [0.90, 1.0, 0.55, 0.92, 0.30, 0.46],
}
## A region with fewer triangles than this is not a part (nothing there to come off).
const MIN_TRIS := 24


## Region boxes (AABB in mesh space) for a body mesh's bounds.
static func region_boxes(bounds: AABB) -> Dictionary:
	var out := {}
	var lo := bounds.position
	var sz := bounds.size
	for key: String in REGIONS:
		var f: Array = REGIONS[key]
		var a := lo + Vector3(sz.x * f[0], sz.y * f[2], sz.z * f[4])
		var b := lo + Vector3(sz.x * f[1], sz.y * f[3], sz.z * f[5])
		out[key] = AABB(a, b - a)
	return out


## Splits mesh by region boxes. Returns {"rest": ArrayMesh, "<region>": ArrayMesh, ...}
## plus "materials": {region: [Material per surface]}. Regions with too few
## triangles are left in "rest". Surface materials come from `mats` (the
## active material of each source surface). In three steps so the heavy middle
## one can run on a worker thread: fetch (main thread), cut (any thread, pure
## arrays), assemble (main thread).
static func split(mesh: Mesh, boxes: Dictionary, mats: Array, paint: Array = []) -> Dictionary:
	return assemble(cut(fetch(mesh), boxes, paint), mesh, mats)


## The mesh's surfaces as plain arrays (null for a surface that is not triangles).
static func fetch(mesh: Mesh) -> Array:
	var out: Array = []
	for s in mesh.get_surface_count():
		if mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
			out.append(null)
		else:
			out.append(mesh.surface_get_arrays(s))
	return out


## Pure: sorts every triangle into a region and compacts each piece.
## Returns {key: [[surface, compact arrays], ...]} with "rest" for the body.
static func cut(surfaces: Array, boxes: Dictionary, paint: Array = []) -> Dictionary:
	var keys: Array = boxes.keys()
	var boxes_list: Array[AABB] = []
	for k: String in keys:
		boxes_list.append(boxes[k])
	var per: Dictionary = {}
	var rest_idx: Array = []   # [surface, indices, arrays]
	var seams := {}            # region -> {edge key: [pa, pb, na, nb, painted, owners]}
	for k: String in keys:
		seams[k] = {}
	var counts := {}
	for k: String in keys:
		per[k] = []
		counts[k] = 0
	for s in surfaces.size():
		var arrays: Variant = surfaces[s]
		if arrays == null:
			continue
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if idx.is_empty():
			idx.resize(verts.size())
			for i in verts.size():
				idx[i] = i
		var tris := idx.size() / 3
		var assign := PackedInt32Array()
		assign.resize(tris)
		for t in tris:
			var cen := (verts[idx[t * 3]] + verts[idx[t * 3 + 1]] + verts[idx[t * 3 + 2]]) / 3.0
			var hit := -1
			for j in boxes_list.size():
				if boxes_list[j].has_point(cen):
					hit = j
					break
			assign[t] = hit
		_seams(verts, arrays[Mesh.ARRAY_NORMAL], idx, assign, boxes_list, keys, seams, s in paint)
		var keep := _gather(idx, assign, -1)
		for j in keys.size():
			var bk := _gather(idx, assign, j)
			if bk.size() > 0:
				(per[keys[j]] as Array).append([s, bk, arrays])
				counts[keys[j]] = int(counts[keys[j]]) + bk.size() / 3
		rest_idx.append([s, keep, arrays])
	# regions too small go back to the rest
	for k: String in keys:
		if int(counts[k]) < MIN_TRIS:
			for rec: Array in per[k]:
				for r: Array in rest_idx:
					if int(r[0]) == int(rec[0]):
						var merged: PackedInt32Array = r[1]
						merged.append_array(rec[1])
						r[1] = merged
			per.erase(k)
	var out := {"rest": _compact_all(rest_idx)}
	for k: String in per:
		out[k] = _compact_all(per[k])
		var strip := _strip(seams[k])
		if not strip.is_empty():
			out["edge_" + k] = [[-1, strip]]
	return out


## Seam edges of each region: edges of its triangles that a triangle outside it
## shares (by position, to the millimetre, so split vertices and new edge
## cleanups on the body still meet). Only triangles near the region are looked at.
static func _seams(verts: PackedVector3Array, normals: Variant, idx: PackedInt32Array, assign: PackedInt32Array,
		boxes: Array[AABB], keys: Array, seams: Dictionary, painted: bool) -> void:
	var nrm: PackedVector3Array = normals if normals != null else PackedVector3Array()
	var grown: Array[AABB] = []
	var all := AABB()
	for j in boxes.size():
		grown.append(boxes[j].grow(0.12))
		all = grown[j] if j == 0 else all.merge(grown[j])
	var ids := PackedInt32Array([0, 0, 0])
	for t in assign.size():
		ids[0] = idx[t * 3]
		ids[1] = idx[t * 3 + 1]
		ids[2] = idx[t * 3 + 2]
		var cen := (verts[ids[0]] + verts[ids[1]] + verts[ids[2]]) / 3.0
		if not all.has_point(cen):
			continue
		for j in grown.size():
			if not grown[j].has_point(cen):
				continue
			var edges: Dictionary = seams[keys[j]]
			var mine := assign[t] == j
			for e in 3:
				var i0 := ids[e]
				var i1 := ids[(e + 1) % 3]
				var k0 := _pkey(verts[i0])
				var k1 := _pkey(verts[i1])
				if k0 == k1:
					continue
				var key := (k0 * 73856093) ^ (k1 * 19349663) if k0 < k1 else (k1 * 73856093) ^ (k0 * 19349663)
				var rec: Array = edges.get(key, [])
				if rec.is_empty():
					rec = [Vector3.ZERO, Vector3.ZERO, Vector3.UP, Vector3.UP, painted, 0]
					edges[key] = rec
				if mine:
					rec[0] = verts[i0]
					rec[1] = verts[i1]
					if i0 < nrm.size():
						rec[2] = nrm[i0]
						rec[3] = nrm[i1]
					rec[4] = painted
					rec[5] = int(rec[5]) | 1
				else:
					rec[5] = int(rec[5]) | 2


## A position to the millimetre as one integer (cars are under 8 m across).
static func _pkey(p: Vector3) -> int:
	return (int(round(p.x * 1000.0)) + 8192) | ((int(round(p.y * 1000.0)) + 8192) << 14) | ((int(round(p.z * 1000.0)) + 8192) << 28)


## The torn rim: a band from each seam edge into the body, 8 to 22 mm deep
## (varied along the edge so it reads torn), bare steel under paint, dark
## plastic elsewhere (vertex colour rgb, metallic in alpha).
static func _strip(edges: Dictionary) -> Array:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var col := PackedColorArray()
	for key: int in edges:
		var r: Array = edges[key]
		if int(r[5]) != 3:
			continue
		var pa: Vector3 = r[0]
		var pb: Vector3 = r[1]
		var na: Vector3 = (r[2] as Vector3).normalized()
		var nb: Vector3 = (r[3] as Vector3).normalized()
		var ta := 0.008 + 0.014 * fposmod(sin(pa.dot(Vector3(12.9898, 78.233, 37.719))) * 43758.5453, 1.0)
		var tb := 0.008 + 0.014 * fposmod(sin(pb.dot(Vector3(12.9898, 78.233, 37.719))) * 43758.5453, 1.0)
		var ia := pa - na * ta
		var ib := pb - nb * tb
		var fn := (pb - pa).cross(na).normalized()
		var outer := Color(0.42, 0.42, 0.40, 0.3) if bool(r[4]) else Color(0.05, 0.05, 0.055, 0.0)
		var inner := Color(0.58, 0.58, 0.6, 0.95) if bool(r[4]) else Color(0.03, 0.03, 0.035, 0.0)
		for p: Array in [[pa, outer], [pb, outer], [ib, inner], [pa, outer], [ib, inner], [ia, inner]]:
			v.append(p[0])
			n.append(fn)
			col.append(p[1])
	if v.is_empty():
		return []
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = n
	arr[Mesh.ARRAY_COLOR] = col
	return arr


static func _compact_all(recs: Array) -> Array:
	var out: Array = []
	for rec: Array in recs:
		var idx: PackedInt32Array = rec[1]
		if idx.is_empty():
			continue
		var c := _compact(rec[2], idx)
		if not c.is_empty():
			out.append([rec[0], c])
	return out


## Any thread (the meshes are not in use yet): ArrayMeshes from a cut, with the source surfaces' materials and names.
static func assemble(pieces: Dictionary, src: Mesh, mats: Array) -> Dictionary:
	var out := {"materials": {}, "surfaces": {}}
	for k: String in pieces:
		out[k] = _build(pieces[k], mats, out["materials"], k, src)
		var sl: Array = []
		for rec: Array in pieces[k]:
			sl.append(int(rec[0]))
		out["surfaces"][k] = sl
	return out


static func _gather(idx: PackedInt32Array, assign: PackedInt32Array, want: int) -> PackedInt32Array:
	var n := 0
	for t in assign.size():
		if assign[t] == want:
			n += 1
	var out := PackedInt32Array()
	out.resize(n * 3)
	var o := 0
	for t in assign.size():
		if assign[t] == want:
			out[o] = idx[t * 3]
			out[o + 1] = idx[t * 3 + 1]
			out[o + 2] = idx[t * 3 + 2]
			o += 3
	return out


## One surface of a mesh as its own mesh (a hover pod's shroud), and the mesh without it.
static func split_surface(mesh: Mesh, surface: int, mats: Array) -> Dictionary:
	var part: Array = []
	var rest: Array = []
	for s in mesh.get_surface_count():
		if mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var rec := [s, mesh.surface_get_arrays(s)]
		if s == surface:
			part.append(rec)
		else:
			rest.append(rec)
	return assemble({"rest": rest, "part": part}, mesh, mats)


## Builds an ArrayMesh from [surface, arrays] records.
static func _build(recs: Array, mats: Array, mat_out: Dictionary, key: String, src: Mesh) -> ArrayMesh:
	var am := ArrayMesh.new()
	var ml: Array = []
	for rec: Array in recs:
		var s: int = rec[0]
		var arrays: Array = rec[1]
		var clean := []
		clean.resize(Mesh.ARRAY_MAX)
		for a in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2, Mesh.ARRAY_INDEX]:
			clean[a] = arrays[a]
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, clean)
		var si := am.get_surface_count() - 1
		if s < 0:
			ml.append(null)
			continue
		# keep the source surface's material and name: the look loader finds slots by them
		am.surface_set_material(si, src.surface_get_material(s))
		if src is ArrayMesh:
			am.surface_set_name(si, (src as ArrayMesh).surface_get_name(s))
		ml.append(mats[s] if s < mats.size() else null)
	mat_out[key] = ml
	return am


static func _compact(arrays: Array, idx: PackedInt32Array) -> Array:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var n := verts.size()
	if n == 0:
		return []
	if idx.is_empty():
		return arrays.duplicate()
	var remap := PackedInt32Array()
	remap.resize(n)
	remap.fill(-1)
	var order := PackedInt32Array()
	var new_idx := PackedInt32Array()
	new_idx.resize(idx.size())
	for i in idx.size():
		var v := idx[i]
		var m := remap[v]
		if m < 0:
			m = order.size()
			remap[v] = m
			order.append(v)
		new_idx[i] = m
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	for a in Mesh.ARRAY_MAX:
		var src: Variant = arrays[a]
		if src == null or not (a in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]):
			continue
		out[a] = _pick(src, order, n)
	out[Mesh.ARRAY_INDEX] = new_idx
	return out


static func _pick(src: Variant, order: PackedInt32Array, n: int) -> Variant:
	if src is PackedVector3Array:
		var s: PackedVector3Array = src
		var o := PackedVector3Array()
		o.resize(order.size())
		for i in order.size():
			o[i] = s[order[i]]
		return o
	if src is PackedVector2Array:
		var s2: PackedVector2Array = src
		var o2 := PackedVector2Array()
		o2.resize(order.size())
		for i in order.size():
			o2[i] = s2[order[i]]
		return o2
	if src is PackedColorArray:
		var sc: PackedColorArray = src
		var oc := PackedColorArray()
		oc.resize(order.size())
		for i in order.size():
			oc[i] = sc[order[i]]
		return oc
	if src is PackedFloat32Array:
		var sf: PackedFloat32Array = src
		var stride := sf.size() / n
		var of := PackedFloat32Array()
		of.resize(order.size() * stride)
		for i in order.size():
			var b := order[i] * stride
			for k in stride:
				of[i * stride + k] = sf[b + k]
		return of
	if src is PackedInt32Array:
		var si: PackedInt32Array = src
		var stride_i := si.size() / n
		var oi := PackedInt32Array()
		oi.resize(order.size() * stride_i)
		for i in order.size():
			for k in stride_i:
				oi[i * stride_i + k] = si[order[i] * stride_i + k]
		return oi
	if src is PackedByteArray:
		var sb: PackedByteArray = src
		var stride_b := sb.size() / n
		var ob := PackedByteArray()
		ob.resize(order.size() * stride_b)
		for i in order.size():
			for k in stride_b:
				ob[i * stride_b + k] = sb[order[i] * stride_b + k]
		return ob
	return null
