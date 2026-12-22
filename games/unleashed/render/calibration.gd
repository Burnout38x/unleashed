extends RefCounted
## The grey card scene: a neutral grey card (18% reflectance), a white card
## (90%) and a second grey card in the shade of a fin, on a neutral ground,
## under whatever sun and sky the caller adds. Used by tests/lighting_test.gd
## and the captures to prove that every tier and both renderers show the same
## exposure (DESIGN.md section 7: "within 5% on a grey card scene").
##
##   var cal := Calibration.build(parent, sun_dir)   # sun_dir points at the sun
##   ... render a few frames with parent's camera = cal["camera"] ...
##   var m := Calibration.measure(image, cal)       # {"grey": 0..255, "white": ..., "shade": ..., "white_max": ...}

## sRGB albedo of an 18% and a 90% card (linear 0.18 and 0.90)
const GREY_SRGB := 0.4613
const WHITE_SRGB := 0.9539
const GROUND_SRGB := 0.5
## the camera stands this many degrees round from the sun's bearing
const CAMERA_TURN := 40.0
const FAR_AWAY := Vector3(6000.0, 0.0, 6000.0)


static func _card(parent: Node3D, name: String, albedo: float, at: Vector3, facing: Vector3) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.name = name
	var q := QuadMesh.new()
	q.size = Vector2(1.2, 1.2)
	m.mesh = q
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(albedo, albedo, albedo)
	mat.roughness = 1.0
	mat.metallic = 0.0
	mat.metallic_specular = 0.5
	m.material_override = mat
	parent.add_child(m)
	m.global_position = at
	# a QuadMesh faces +Z: turn +Z to the facing direction
	m.global_basis = Basis.looking_at(-facing, Vector3.UP)
	return m


## Builds the cards, the fin, the ground and a camera under parent.
## sun_dir points from the scene towards the sun.
static func build(parent: Node3D, sun_dir: Vector3) -> Dictionary:
	var root := Node3D.new()
	root.name = "GreyCards"
	parent.add_child(root)
	# away from any place's reflection probes: the cards see only sun and sky
	root.position = FAR_AWAY
	var flat := Vector3(sun_dir.x, 0.0, sun_dir.z).normalized()
	var cam_dir := flat.rotated(Vector3.UP, deg_to_rad(CAMERA_TURN))
	var side := Vector3.UP.cross(cam_dir).normalized()
	# sun_side: the lateral way towards the sun as the camera sees it
	var sun_side := side if flat.dot(side) > 0.0 else -side
	# ground
	var g := MeshInstance3D.new()
	g.name = "Ground"
	var pm := PlaneMesh.new()
	pm.size = Vector2(400, 400)
	g.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(GROUND_SRGB, GROUND_SRGB, GROUND_SRGB)
	gm.roughness = 1.0
	g.material_override = gm
	root.add_child(g)
	g.global_position = FAR_AWAY
	var base := FAR_AWAY + Vector3(0, 1.0, 0)
	# left to right away from the sun: white, grey, shaded grey. The shaded
	# card has a fin on its sun side reaching towards the camera, edge on to
	# it, so the low sun never reaches the card while the camera sees it
	# whole; the fin's long shadow falls away from the other two cards.
	var white := _card(root, "White", WHITE_SRGB, base + sun_side * 1.6, cam_dir)
	var grey := _card(root, "Grey", GREY_SRGB, base, cam_dir)
	var shade_at := base - sun_side * 1.6
	var shade := _card(root, "Shade", GREY_SRGB, shade_at, cam_dir)
	var fin := MeshInstance3D.new()
	fin.name = "Fin"
	var bm := BoxMesh.new()
	bm.size = Vector3(0.04, 2.4, 1.9)
	fin.mesh = bm
	fin.material_override = gm
	root.add_child(fin)
	fin.global_basis = Basis.looking_at(-cam_dir, Vector3.UP)
	fin.global_position = Vector3(shade_at.x, 1.2, shade_at.z) + sun_side * 0.66 + cam_dir * 0.97
	var cam := Camera3D.new()
	cam.name = "CardCamera"
	cam.fov = 40.0
	cam.near = 0.05
	cam.far = 6000.0
	root.add_child(cam)
	var eye := base + cam_dir * 12.0 + Vector3.UP * 0.4
	cam.global_transform = Transform3D(Basis.looking_at(base - eye, Vector3.UP), eye)
	return {"root": root, "camera": cam, "grey": grey, "white": white, "shade": shade}


## Mean display value (0..255, Rec. 709 weights on the shown sRGB values) of a
## square patch at a card's centre, plus the brightest channel seen on the
## white card.
static func measure(img: Image, cal: Dictionary) -> Dictionary:
	var cam: Camera3D = cal["camera"]
	var vp_size := Vector2(cam.get_viewport().get_visible_rect().size)
	var sx := float(img.get_width()) / vp_size.x
	var sy := float(img.get_height()) / vp_size.y
	var out := {}
	for key: String in ["grey", "white", "shade"]:
		var node: Node3D = cal[key]
		var p := cam.unproject_position(node.global_position) * Vector2(sx, sy)
		var r := int(7 * sx * vp_size.y / 540.0)
		var sum := 0.0
		var n := 0
		var top := 0.0
		for y in range(int(p.y) - r, int(p.y) + r):
			for x in range(int(p.x) - r, int(p.x) + r):
				var c := img.get_pixel(clampi(x, 0, img.get_width() - 1), clampi(y, 0, img.get_height() - 1))
				sum += 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
				top = maxf(top, maxf(c.r, maxf(c.g, c.b)))
				n += 1
		out[key] = sum / maxf(n, 1) * 255.0
		if key == "white":
			out["white_max"] = top * 255.0
	return out
