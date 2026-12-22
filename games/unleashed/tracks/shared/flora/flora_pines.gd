extends RefCounted
## Mountain spruces shared by the tracks: four trees, each with four levels, one material.
## Made by art_src/props/pines/build_pines.py (Blender) and make_res.gd (Godot).
##   const Pines := preload("res://games/unleashed/tracks/shared/flora/flora_pines.gd")
##   Pines.add_wood(self, rows, phone)    # rows: [x, y, z, yaw, scale, tree] (tree 0..3 or a name)
## or build your own MultiMeshes from Pines.mesh(tree, level) and Pines.material(phone).

const DIR := "res://games/unleashed/tracks/shared/flora/"
const TREES := ["tall", "slender", "worn", "young"]
## Height in metres at scale 1 (the shader also varies size by +-12 % per instance).
const HEIGHT := {"tall": 22.0, "slender": 20.0, "worn": 15.5, "young": 4.6}
## Triangles per level (written by make_res.gd; check with tris()).
const TRIS := {
	"tall": {"near": 1596, "mid": 246, "far": 4, "phone": 162},
	"slender": {"near": 1412, "mid": 234, "far": 4, "phone": 162},
	"worn": {"near": 1340, "mid": 230, "far": 4, "phone": 172},
	"young": {"near": 1162, "mid": 134, "far": 4, "phone": 118},
}
## Desktop level ranges in metres from the camera: [begin, end]. Phones: phone to PHONE_END, far after.
const NEAR_END := 60.0
const MID_END := 200.0
const FAR_END := 2800.0
const PHONE_END := 140.0
## No margin: with fading off a margin is a hysteresis band, and a tile that starts inside it
## would show neither level.
const MARGIN := 0.0


static func mesh(tree: String, level: String) -> Mesh:
	return load(DIR + "pine_%s_%s.res" % [tree, level])


static func material(phone: bool) -> Material:
	return load(DIR + ("pines_phone.tres" if phone else "pines.tres"))


static func tris(tree: String, level: String) -> int:
	return mesh(tree, level).get_faces().size() / 3


## Levels for one platform: [[level, begin, end], ...].
static func levels(phone: bool) -> Array:
	if phone:
		return [["phone", 0.0, PHONE_END], ["far", PHONE_END, FAR_END]]
	return [["near", 0.0, NEAR_END], ["mid", NEAR_END, MID_END], ["far", MID_END, FAR_END]]


## Adds the wood under parent: one MultiMeshInstance3D per tree, level and square tile, each with
## its visibility range, so Godot swaps levels by tile. tile: the square size in metres (the near and
## mid levels use it; the far level uses four times it). Returns the nodes made.
## Shadows: only the near level casts by default. A mid tree shadowing itself turns about 15 % darker
## than the near tree at the 60 m swap; pass mid_shadows = true to cast from the mid level too.
static func add_wood(parent: Node3D, rows: Array, phone: bool, tile := 50.0, shadows := true, mid_shadows := false) -> Array:
	var made: Array = []
	var mat := material(phone)
	for ti in TREES.size():
		var tree: String = TREES[ti]
		var mine: Array = []
		for r: Array in rows:
			var t = r[5] if r.size() > 5 else 0
			if (t is String and t == tree) or (not t is String and int(t) == ti):
				mine.append(r)
		if mine.is_empty():
			continue
		for lv: Array in levels(phone):
			var size: float = tile * (4.0 if lv[0] == "far" else 1.0)
			var bins := {}
			for r: Array in mine:
				var key := Vector2i(floori(float(r[0]) / size), floori(float(r[2]) / size))
				if not bins.has(key):
					bins[key] = []
				(bins[key] as Array).append(r)
			var m := mesh(tree, lv[0])
			for part: Array in bins.values():
				made.append(_multimesh(parent, m, mat, part, lv[1], lv[2], shadows and not phone and (lv[0] == "near" or (mid_shadows and lv[0] == "mid")), phone))
	return made


static func _multimesh(parent: Node3D, m: Mesh, mat: Material, rows: Array, near: float, far: float, shadow: bool, phone: bool) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = m
	mm.instance_count = rows.size()
	for k in rows.size():
		var r: Array = rows[k]
		var b := Basis(Vector3.UP, float(r[3])).scaled(Vector3.ONE * float(r[4]))
		mm.set_instance_transform(k, Transform3D(b, Vector3(r[0], r[1], r[2])))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.visibility_range_begin = near
	mi.visibility_range_end = far
	mi.visibility_range_begin_margin = MARGIN if near > 0.0 else 0.0
	mi.visibility_range_end_margin = MARGIN
	mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi
