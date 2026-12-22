extends Node3D
## The hover test course, built in code: straight strips that each hold one
## thing to drive over, all heading along -Z (a car placed with no rotation
## faces down the strip). Surfaces are named the way the track import names
## them (meta "surface"), so hover/surfaces.gd reads them like a real track.
##
##   lane("flat")    a 3 km road for rest height, launch, top speed and braking
##   lane("plaza")   a 600 m square of road for drifts and grip
##   lane("bump")    three smooth 0.4 m bumps, 6 m long, at 150 m spacing
##   lane("kerb")    50 kerbs 0.15 m high, set 35 degrees across the strip, every 25 m
##   lane("gravel"), lane("grass"), lane("water")
##                   250 m of road, 600 m of the surface, then road again
##   lane("jump")    a kicker 1.5 m high over 12 m with a sheer drop, then flat road
## Every lane is a Dictionary: {x (centre of the strip), start_z, and the z of its features}.

const WORLD_LAYER := 1
const BUMP_HEIGHT := 0.4
const BUMP_LENGTH := 6.0
const KERB_HEIGHT := 0.15
const KERB_WIDTH := 1.2
const KERB_COUNT := 50
const KERB_ANGLE := 35.0
const JUMP_HEIGHT := 1.5
const JUMP_LENGTH := 12.0
const SURFACE_FROM := -250.0
const SURFACE_TO := -850.0

const COLOURS := {
	"road": Color(0.32, 0.33, 0.35), "kerb": Color(0.85, 0.85, 0.85), "gravel": Color(0.55, 0.5, 0.42),
	"grass": Color(0.28, 0.42, 0.24), "water": Color(0.16, 0.32, 0.45), "ramp": Color(0.4, 0.4, 0.44),
}

var lanes := {}
var _materials := {}


func _ready() -> void:
	_build()


func lane(name: String) -> Dictionary:
	return lanes.get(name, {})


func _build() -> void:
	# Flat: 3 km of road.
	_box("road", "flat_road", Vector3(0.0, 0.0, -1450.0), Vector3(30.0, 1.0, 3000.0))
	lanes["flat"] = {"x": 0.0, "start_z": 0.0}
	# Plaza: a big square of road.
	_box("road", "plaza_road", Vector3(-400.0, 0.0, -300.0), Vector3(600.0, 1.0, 600.0))
	lanes["plaza"] = {"x": -400.0, "start_z": -20.0, "centre": Vector3(-400.0, 0.0, -300.0)}
	# Bumps.
	_box("road", "bump_road", Vector3(160.0, 0.0, -350.0), Vector3(16.0, 1.0, 800.0))
	var bumps := []
	for i in 3:
		var z := -150.0 - 150.0 * i
		_bump(Vector3(160.0, 0.0, z), 16.0)
		bumps.append(z)
	lanes["bump"] = {"x": 160.0, "start_z": 0.0, "bumps": bumps}
	# Kerbs.
	_box("road", "kerb_road", Vector3(220.0, 0.0, -700.0), Vector3(40.0, 1.0, 1500.0))
	var kerbs := []
	for i in KERB_COUNT:
		var z := -100.0 - 25.0 * i
		var angle := KERB_ANGLE if i % 2 == 0 else -KERB_ANGLE
		_kerb(Vector3(220.0, 0.0, z), angle, 30.0, i)
		kerbs.append(z)
	lanes["kerb"] = {"x": 220.0, "start_z": 0.0, "kerbs": kerbs}
	# Surfaces.
	var x := 300.0
	for s in ["gravel", "grass", "water"]:
		_box("road", "%s_runup_road" % s, Vector3(x, 0.0, SURFACE_FROM * 0.5), Vector3(80.0, 1.0, -SURFACE_FROM))
		_box(s, "%s_lane" % s, Vector3(x, 0.0, (SURFACE_FROM + SURFACE_TO) * 0.5), Vector3(80.0, 1.0, SURFACE_FROM - SURFACE_TO))
		_box("road", "%s_after_road" % s, Vector3(x, 0.0, SURFACE_TO - 150.0), Vector3(80.0, 1.0, 300.0))
		lanes[s] = {"x": x, "start_z": 0.0, "from": SURFACE_FROM, "to": SURFACE_TO}
		x += 100.0
	# Jump.
	_box("road", "jump_road", Vector3(620.0, 0.0, -500.0), Vector3(30.0, 1.0, 1000.0))
	_ramp(Vector3(620.0, 0.0, -200.0), 14.0)
	lanes["jump"] = {"x": 620.0, "start_z": 0.0, "ramp_z": -200.0, "lip_z": -200.0 - JUMP_LENGTH}


# --- Pieces -----------------------------------------------------------------

func _body(surface: String, name: String) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = name
	body.collision_layer = WORLD_LAYER
	body.collision_mask = 0
	body.set_meta("surface", surface)
	add_child(body)
	return body


func _material(key: String) -> StandardMaterial3D:
	if not _materials.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = COLOURS.get(key, Color.GRAY)
		m.roughness = 0.15 if key == "water" else 0.9
		m.metallic_specular = 0.8 if key == "water" else 0.3
		_materials[key] = m
	return _materials[key]


## A box whose top face is at the y of centre.
func _box(surface: String, name: String, centre: Vector3, size: Vector3) -> void:
	var body := _body(surface, name)
	body.position = centre - Vector3(0.0, size.y * 0.5, 0.0)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = _material(surface)
	body.add_child(mi)


## A trimesh body from a list of triangles (local points), with a matching mesh.
func _trimesh(surface: String, name: String, at: Vector3, tris: PackedVector3Array, colour_key: String) -> StaticBody3D:
	var body := _body(surface, name)
	body.position = at
	var shape := CollisionShape3D.new()
	var poly := ConcavePolygonShape3D.new()
	poly.set_faces(tris)
	poly.backface_collision = true
	shape.shape = poly
	body.add_child(shape)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in tris:
		st.add_vertex(p)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _material(colour_key)
	body.add_child(mi)
	return body


## A height profile [[z, y], ...] extruded across width w (x from -w/2 to w/2), as triangles.
func _extrude(profile: Array, w: float) -> PackedVector3Array:
	var tris := PackedVector3Array()
	var hx := w * 0.5
	for i in profile.size() - 1:
		var a: Array = profile[i]
		var b: Array = profile[i + 1]
		var p0 := Vector3(-hx, a[1], a[0])
		var p1 := Vector3(hx, a[1], a[0])
		var p2 := Vector3(-hx, b[1], b[0])
		var p3 := Vector3(hx, b[1], b[0])
		tris.append_array([p0, p2, p1, p1, p2, p3])
	return tris


## A smooth cosine bump BUMP_HEIGHT high and BUMP_LENGTH long, centred at at.z.
func _bump(at: Vector3, w: float) -> void:
	var profile := []
	var n := 16
	for i in n + 1:
		var u := float(i) / n
		profile.append([BUMP_LENGTH * 0.5 - u * BUMP_LENGTH, BUMP_HEIGHT * 0.5 * (1.0 - cos(TAU * u))])
	_trimesh("road", "bump_%d" % int(-at.z), at, _extrude(profile, w), "ramp")


## A kerb: a low trapezoid strip, length across the lane, turned by angle (degrees about up).
func _kerb(at: Vector3, angle: float, length: float, index: int) -> void:
	var hw := KERB_WIDTH * 0.5
	var profile := [[hw, 0.0], [hw * 0.4, KERB_HEIGHT], [-hw * 0.4, KERB_HEIGHT], [-hw, 0.0]]
	# Profile runs along z; extrude along x, then turn so the strip lies across the lane at an angle.
	var body := _trimesh("kerb", "kerb_%02d" % index, at, _extrude(profile, length), "kerb")
	body.rotation_degrees = Vector3(0.0, angle, 0.0)


## The kicker: rises JUMP_HEIGHT over JUMP_LENGTH, then a sheer drop.
func _ramp(at: Vector3, w: float) -> void:
	var profile := [[0.0, 0.0], [-JUMP_LENGTH, JUMP_HEIGHT], [-JUMP_LENGTH - 0.01, 0.0]]
	_trimesh("road", "ramp_jump", at, _extrude(profile, w), "ramp")
