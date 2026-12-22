extends "res://games/unleashed/track/track_api.gd"
## The grey box test track, built in code: a closed loop of straights and arcs
## (long straight, fast sweeper, jump straight, hairpin, S bend, back straight),
## walls on both sides, a start line, checkpoint gates, distance markers and a
## grid on every surface so speed can be read.
##
## The centre line is kept as evenly spaced samples. s is the distance along
## the loop from the start line (0) in metres. Flat everywhere (y = 0) except
## the jump ramp, so the ground is one big collision box.

const ROAD_WIDTH := 16.0
const WALL_HEIGHT := 1.2
const WALL_THICKNESS := 0.6
## Collision box height: the wall's 1.2 m plus 0.5 m below the road.
const WALL_COLLISION_HEIGHT := 1.7
const SAMPLE_STEP := 2.0
const GROUND_SIZE := 3000.0
const CHECKPOINT_COUNT := 8
const MARKER_EVERY := 100.0
## Collision layer of everything the car can stand on or hit.
const WORLD_LAYER := 1

## The grey track's Sprint layout (s from, s to).
const SPRINT_FROM := 30.0
const SPRINT_TO := 1030.0

const JUMP_UP_LENGTH := 22.0
const JUMP_TOP_LENGTH := 4.0
const JUMP_DOWN_LENGTH := 14.0
const JUMP_HEIGHT := 1.6

const GRID_SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform vec3 base_color = vec3(0.1);
uniform vec3 line_color = vec3(0.2);
uniform float cell = 4.0;
uniform float line_width = 0.05;
uniform bool road = false;
varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float grid_line(vec2 p, float size, float width) {
	vec2 g = abs(fract(p / size + 0.5) - 0.5) * size;
	float d = min(g.x, g.y);
	float aa = max(fwidth(d), 0.0005) * 1.2;
	return 1.0 - smoothstep(width, width + aa, d);
}

void fragment() {
	vec3 c = base_color;
	c = mix(c, line_color, grid_line(world_pos.xz, cell, line_width) * 0.8);
	c = mix(c, line_color * 1.15, grid_line(world_pos.xz, cell * 5.0, line_width * 2.0));
	if (road) {
		float u = UV.x;
		float aa = max(fwidth(u), 0.0005);
		float edge = 1.0 - smoothstep(0.012, 0.012 + aa, min(u, 1.0 - u));
		float centre = (1.0 - smoothstep(0.004, 0.004 + aa, abs(u - 0.5))) * step(0.5, fract(UV.y / 12.0));
		c = mix(c, vec3(0.75), max(edge, centre));
	}
	ALBEDO = c;
	ROUGHNESS = 0.92;
	SPECULAR = 0.3;
}
"""

## Centre line samples, their unit tangents and their distance along the loop.
var points := PackedVector3Array()
var tangents := PackedVector3Array()
var distances := PackedFloat32Array()
## Named stretches: [name, s_start, s_end].
var sections: Array = []
## Where the jump ramp starts (s).
var jump_s := 0.0
## The open ground beyond the walls, for tests: x/z extent of the ground box.
var ground_half_size := GROUND_SIZE * 0.5
var ground_center := Vector3.ZERO

var _turtle_pos := Vector2.ZERO
var _plan_pts: Array[Vector2] = []
var _plan_s: Array[float] = []
var _turtle_heading := 0.0
var _grid_shader: Shader


func _ready() -> void:
	_grid_shader = Shader.new()
	_grid_shader.code = GRID_SHADER
	_build_centre_line()
	_build_ground()
	_build_road()
	_build_walls()
	_build_jump()
	_build_start_line()
	_build_checkpoints()
	_build_markers()


# --- Centre line -----------------------------------------------------------

## The layout, as a turtle walk on the ground plane. Map coordinates (x, y) where
## y is north; a left turn is a positive angle. The world is (x, 0, -y).
func _build_centre_line() -> void:
	_turtle_pos = Vector2.ZERO
	_turtle_heading = 0.0
	_plan_pts = [Vector2.ZERO]
	_plan_s = [0.0]
	_walk("straight", 200.0, 0.0, "start straight")
	_walk("arc", 100.0, 90.0, "fast sweeper")
	_walk("straight", 150.0, 0.0, "jump straight")
	_walk("arc", 16.0, 180.0, "hairpin")
	_walk("straight", 70.0, 0.0, "hairpin exit")
	_walk("arc", 30.0, -90.0, "right hander")
	_walk("arc", 40.0, -50.0, "S bend")
	_walk("arc", 40.0, 100.0, "S bend")
	_walk("arc", 40.0, -50.0, "S bend")
	# Solve the last pieces so the loop closes on the start line heading east.
	_walk("straight", _turtle_pos.x + 60.0, 0.0, "back straight")
	_walk("arc", 40.0, 90.0, "turn one")
	_walk("straight", _turtle_pos.y - 40.0, 0.0, "link")
	_walk("arc", 40.0, 90.0, "turn two")
	_walk("straight", -_turtle_pos.x, 0.0, "long straight")
	var plan_pts := _plan_pts
	var plan_s := _plan_s
	# The last sample is the start again: drop it, the loop wraps.
	var closing_error: float = plan_pts[-1].length()
	assert(closing_error < 0.5, "track does not close: %f" % closing_error)
	length = plan_s[-1]
	plan_pts.remove_at(plan_pts.size() - 1)
	plan_s.remove_at(plan_s.size() - 1)
	for i in plan_pts.size():
		points.append(Vector3(plan_pts[i].x, 0.0, -plan_pts[i].y))
		distances.append(plan_s[i])
	var n := points.size()
	for i in n:
		var t := (points[(i + 1) % n] - points[(i - 1 + n) % n]).normalized()
		tangents.append(t)
	for k in CHECKPOINT_COUNT:
		checkpoint_s.append(length * k / CHECKPOINT_COUNT)
	for sec: Array in sections:
		if sec[0] == "jump straight":
			jump_s = (sec[1] + sec[2]) * 0.5 - JUMP_UP_LENGTH
	var lo := Vector3(1e9, 0, 1e9)
	var hi := Vector3(-1e9, 0, -1e9)
	for p in points:
		lo = Vector3(minf(lo.x, p.x), 0, minf(lo.z, p.z))
		hi = Vector3(maxf(hi.x, p.x), 0, maxf(hi.z, p.z))
	ground_center = ((lo + hi) * 0.5).snapped(Vector3(10, 1, 10))
	_setup_api()


## Resamples the loop every 2 m and hands it to the Track API, with the
## checkpoints and two Supply Gates (jump straight and back straight).
func _setup_api() -> void:
	track_id = "grey"
	var count := roundi(length / SAMPLE_STEP)
	var samples := []
	for k in count:
		var s := length * k / count
		var i := index_at(s)
		var j := (i + 1) % points.size()
		var seg_end := length if j == 0 else distances[j]
		var f := clampf((s - distances[i]) / maxf(seg_end - distances[i], 0.0001), 0.0, 1.0)
		var p := points[i].lerp(points[j], f)
		samples.append([p.x, p.y, p.z, ROAD_WIDTH])
	var gates := []
	for sec: Array in sections:
		if sec[0] in ["jump straight", "back straight"]:
			gates.append(sec[1] + 30.0)
	var keep_checkpoints := checkpoint_s.duplicate()
	# One Sprint layout (point to point): from the end of the start straight's
	# first 30 m to the back straight, about 1 km.
	setup_track(samples, {"length_m": length, "checkpoints": keep_checkpoints, "gates": gates,
			"sprints": [[SPRINT_FROM, SPRINT_TO]]})


## Road height at distance s along the loop, with the jump ramp.
func height_at(s: float) -> float:
	var along := fposmod(s - jump_s, length)
	if along < JUMP_UP_LENGTH:
		return JUMP_HEIGHT * along / JUMP_UP_LENGTH
	if along < JUMP_UP_LENGTH + JUMP_TOP_LENGTH:
		return JUMP_HEIGHT
	var down := along - JUMP_UP_LENGTH - JUMP_TOP_LENGTH
	if down < JUMP_DOWN_LENGTH:
		return JUMP_HEIGHT * (1.0 - down / JUMP_DOWN_LENGTH)
	return 0.0


func _walk(kind: String, a: float, b: float, label: String) -> void:
	var start: float = _plan_s[-1]
	var made: Array[Vector2] = _straight(a) if kind == "straight" else _arc(a, b)
	for p in made:
		_plan_s.append(_plan_s[-1] + _plan_pts[-1].distance_to(p))
		_plan_pts.append(p)
	sections.append([label, start, _plan_s[-1]])


func _straight(distance: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var dir := Vector2(cos(_turtle_heading), sin(_turtle_heading))
	var steps := maxi(1, ceili(distance / SAMPLE_STEP))
	var start := _turtle_pos
	for i in range(1, steps + 1):
		out.append(start + dir * distance * i / steps)
	_turtle_pos = start + dir * distance
	return out


func _arc(radius: float, degrees: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var turn := deg_to_rad(degrees)
	var side := signf(turn)
	var normal := Vector2(-sin(_turtle_heading), cos(_turtle_heading))
	var centre := _turtle_pos + normal * radius * side
	var steps := maxi(2, ceili(absf(turn) * radius / SAMPLE_STEP))
	var h0 := _turtle_heading
	for i in range(1, steps + 1):
		var h := h0 + turn * i / steps
		out.append(centre - Vector2(-sin(h), cos(h)) * radius * side)
	_turtle_heading = h0 + turn
	_turtle_pos = out[-1]
	return out


# --- Queries ---------------------------------------------------------------

## Index of the centre line sample nearest to a world position (ignores height).
func nearest_index(pos: Vector3) -> int:
	var best := 0
	var best_d := INF
	for i in points.size():
		var d := (points[i].x - pos.x) * (points[i].x - pos.x) + (points[i].z - pos.z) * (points[i].z - pos.z)
		if d < best_d:
			best_d = d
			best = i
	return best


## Signed distance from the centre line at sample i (positive = left of travel).
func lateral_offset(pos: Vector3, i: int) -> float:
	var left := Vector3.UP.cross(tangents[i])
	return (pos - points[i]).dot(left)


## Index of the sample at distance s along the loop.
func index_at(s: float) -> int:
	s = fposmod(s, length)
	var i := int(s / length * points.size())
	i = clampi(i, 0, points.size() - 1)
	while i > 0 and distances[i] > s:
		i -= 1
	while i < points.size() - 1 and distances[i + 1] <= s:
		i += 1
	return i


## A pose on the centre line at distance s, raised by lift, facing along the track.
func pose_at(s: float, lift: float = 0.0, lateral: float = 0.0) -> Transform3D:
	var i := index_at(s)
	var t := tangents[i]
	var pos := points[i] + Vector3.UP.cross(t) * lateral + Vector3.UP * lift
	return Transform3D(Basis.looking_at(t, Vector3.UP), pos)


## Height of the drivable surface under a position (the jump is the only bump).
func surface_height(pos: Vector3) -> float:
	var i := nearest_index(pos)
	var along := fposmod(distances[i] - jump_s, length)
	if absf(lateral_offset(pos, i)) > ROAD_WIDTH * 0.5:
		return 0.0
	if along < JUMP_UP_LENGTH:
		return JUMP_HEIGHT * along / JUMP_UP_LENGTH
	if along < JUMP_UP_LENGTH + JUMP_TOP_LENGTH:
		return JUMP_HEIGHT
	var down := along - JUMP_UP_LENGTH - JUMP_TOP_LENGTH
	if down < JUMP_DOWN_LENGTH:
		return JUMP_HEIGHT * (1.0 - down / JUMP_DOWN_LENGTH)
	return 0.0


## True if pos is on the ground area of the world (the grey track has no hover lanes).
func in_bounds(pos: Vector3, drive_type: String = "wheels") -> bool:
	return absf(pos.x - ground_center.x) < ground_half_size and absf(pos.z - ground_center.z) < ground_half_size \
			and pos.y > -5.0 and pos.y < 80.0 and (drive_type == "hover" or hover_lane_at(pos) < 0)


# --- Building --------------------------------------------------------------

func _grid_material(base: Color, line: Color, cell: float, is_road: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _grid_shader
	# The shader works in linear light: colours are given in sRGB and converted here.
	var b := base.srgb_to_linear()
	var l := line.srgb_to_linear()
	m.set_shader_parameter("base_color", Vector3(b.r, b.g, b.b))
	m.set_shader_parameter("line_color", Vector3(l.r, l.g, l.b))
	m.set_shader_parameter("cell", cell)
	m.set_shader_parameter("road", is_road)
	return m


func _plain_material(color: Color, unshaded: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.85
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


func _static_body(name_: String, group: String) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = name_
	body.collision_layer = WORLD_LAYER
	body.collision_mask = 0
	if not group.is_empty():
		body.add_to_group(group)
	add_child(body)
	return body


func _build_ground() -> void:
	var body := _static_body("Ground", "unleashed_ground")
	body.position = ground_center
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(GROUND_SIZE, 4.0, GROUND_SIZE)
	shape.shape = box
	shape.position = Vector3(0, -2.0, 0)
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(GROUND_SIZE, GROUND_SIZE)
	mesh.mesh = plane
	mesh.material_override = _grid_material(Color(0.2, 0.21, 0.22), Color(0.27, 0.28, 0.3), 10.0, false)
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(mesh)


func _build_road() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := points.size()
	var half := ROAD_WIDTH * 0.5
	for i in n + 1:
		var k := i % n
		var left := Vector3.UP.cross(tangents[k])
		var v := length if i == n else distances[k]
		var a := points[k] + left * half + Vector3.UP * 0.02
		var b := points[k] - left * half + Vector3.UP * 0.02
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(0.0, v))
		st.add_vertex(a)
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(1.0, v))
		st.add_vertex(b)
	for i in n:
		var j := i * 2
		st.add_index(j)
		st.add_index(j + 2)
		st.add_index(j + 1)
		st.add_index(j + 1)
		st.add_index(j + 2)
		st.add_index(j + 3)
	var mesh := MeshInstance3D.new()
	mesh.name = "Road"
	mesh.mesh = st.commit()
	mesh.material_override = _grid_material(Color(0.33, 0.33, 0.35), Color(0.42, 0.42, 0.45), 4.0, true)
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh)


## The wall's look is one mesh; its collision is a solid box per segment (0.6 m
## wide, 1.7 m tall, reaching 0.5 m below the road). An open single sided mesh
## threw cars up the wall; a closed box has no edge to climb.
func _build_walls() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := points.size()
	var body := _static_body("Walls", "unleashed_wall")
	for side: float in [1.0, -1.0]:
		var inner := ROAD_WIDTH * 0.5 + 0.4
		var outer := inner + WALL_THICKNESS
		for i in n:
			var j := (i + 1) % n
			var li: Vector3 = Vector3.UP.cross(tangents[i]) * side
			var lj: Vector3 = Vector3.UP.cross(tangents[j]) * side
			var a0: Vector3 = points[i] + li * inner
			var b0: Vector3 = points[j] + lj * inner
			var a1: Vector3 = points[i] + li * outer
			var b1: Vector3 = points[j] + lj * outer
			var up := Vector3.UP * WALL_HEIGHT
			# inner face, top, outer face
			for quad: Array in [[a0, b0, b0 + up, a0 + up], [a0 + up, b0 + up, b1 + up, a1 + up], [a1 + up, b1 + up, b1, a1]]:
				for v: Vector3 in [quad[0], quad[1], quad[2], quad[0], quad[2], quad[3]]:
					st.add_vertex(v)
			var along: Vector3 = b0 - a0
			var box := BoxShape3D.new()
			box.size = Vector3(WALL_THICKNESS, WALL_COLLISION_HEIGHT, along.length() + 0.05)
			var shape := CollisionShape3D.new()
			shape.shape = box
			body.add_child(shape)
			var middle: Vector3 = (a0 + b0 + a1 + b1) * 0.25
			middle.y = WALL_HEIGHT - WALL_COLLISION_HEIGHT * 0.5
			shape.transform = Transform3D(Basis.looking_at(along.normalized(), Vector3.UP), middle)
	var mesh := MeshInstance3D.new()
	mesh.name = "WallMesh"
	st.generate_normals()
	mesh.mesh = st.commit()
	mesh.material_override = _grid_material(Color(0.55, 0.56, 0.58), Color(0.66, 0.67, 0.7), 2.0, false)
	body.add_child(mesh)


func _build_jump() -> void:
	var t := pose_at(jump_s)
	var half := ROAD_WIDTH * 0.5
	var l0 := 0.0
	var l1 := JUMP_UP_LENGTH
	var l2 := l1 + JUMP_TOP_LENGTH
	var l3 := l2 + JUMP_DOWN_LENGTH
	var h := JUMP_HEIGHT
	# Local frame: -z is forward along the track.
	var profile: Array[Vector2] = [Vector2(l0, 0.0), Vector2(l1, h), Vector2(l2, h), Vector2(l3, 0.0)]
	var verts := PackedVector3Array()
	for p in profile:
		verts.append(Vector3(-half, p.y, -p.x))
		verts.append(Vector3(half, p.y, -p.x))
	var body := _static_body("Jump", "unleashed_ground")
	body.transform = t
	var shape := CollisionShape3D.new()
	var convex := ConvexPolygonShape3D.new()
	convex.points = verts
	shape.shape = convex
	body.add_child(shape)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in profile.size() - 1:
		var a := verts[k * 2]
		var b := verts[k * 2 + 1]
		var c := verts[k * 2 + 2]
		var d := verts[k * 2 + 3]
		for v in [a, c, b, b, c, d]:
			st.set_uv(Vector2(0.5, 0.0))
			st.add_vertex(v + Vector3.UP * 0.03)
	# side faces
	for sx: int in [0, 1]:
		for k in profile.size() - 1:
			var top0 := verts[k * 2 + sx]
			var top1 := verts[k * 2 + 2 + sx]
			var tri := [top0, top1, Vector3(top1.x, 0, top1.z), top0, Vector3(top1.x, 0, top1.z), Vector3(top0.x, 0, top0.z)]
			if sx == 0:
				tri = [tri[0], tri[2], tri[1], tri[3], tri[5], tri[4]]
			for v: Vector3 in tri:
				st.set_uv(Vector2(0.5, 0.0))
				st.add_vertex(v)
	st.generate_normals()
	var mesh := MeshInstance3D.new()
	mesh.mesh = st.commit()
	var mat := _grid_material(Color(0.5, 0.42, 0.3), Color(0.62, 0.52, 0.38), 2.0, false)
	mesh.material_override = mat
	body.add_child(mesh)
	_label(t * Vector3(half + 2.5, 3.0, 8.0), t.basis, "JUMP", Color(1.0, 0.75, 0.3), 160)


func _build_start_line() -> void:
	var t := pose_at(0.0)
	var strip := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(ROAD_WIDTH, 0.02, 1.2)
	strip.mesh = box
	strip.material_override = _plain_material(Color(0.95, 0.95, 0.95))
	strip.transform = t.translated(Vector3.UP * 0.03)
	strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(strip)
	# chequered band: alternating dark squares on the white strip
	for k in int(ROAD_WIDTH / 1.2):
		if k % 2 == 0:
			continue
		var sq := MeshInstance3D.new()
		var sb := BoxMesh.new()
		sb.size = Vector3(1.2, 0.021, 0.6)
		sq.mesh = sb
		sq.material_override = _plain_material(Color(0.08, 0.08, 0.08))
		sq.transform = t.translated_local(Vector3(-ROAD_WIDTH * 0.5 + 0.6 + k * 1.2, 0.035, -0.3))
		sq.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(sq)
	# gantry over the line
	var gantry_mat := _plain_material(Color(0.85, 0.35, 0.2))
	for side in [-1.0, 1.0]:
		var post := MeshInstance3D.new()
		var pb := BoxMesh.new()
		pb.size = Vector3(0.5, 6.0, 0.5)
		post.mesh = pb
		post.material_override = gantry_mat
		post.transform = t.translated_local(Vector3(side * (ROAD_WIDTH * 0.5 + 1.4), 3.0, 0.0))
		add_child(post)
	var beam := MeshInstance3D.new()
	var bb := BoxMesh.new()
	bb.size = Vector3(ROAD_WIDTH + 3.3, 0.9, 0.5)
	beam.mesh = bb
	beam.material_override = gantry_mat
	beam.transform = t.translated_local(Vector3(0, 6.2, 0))
	add_child(beam)
	_label(t * Vector3(0, 6.2, 0.3), t.basis, "START / FINISH", Color.WHITE, 120)


func _build_checkpoints() -> void:
	var mat := _plain_material(Color(0.25, 0.75, 0.95, 0.9))
	for k in range(1, CHECKPOINT_COUNT):
		var t := pose_at(checkpoint_s[k])
		for side in [-1.0, 1.0]:
			var post := MeshInstance3D.new()
			var pb := BoxMesh.new()
			pb.size = Vector3(0.35, 3.5, 0.35)
			post.mesh = pb
			post.material_override = mat
			post.transform = t.translated_local(Vector3(side * (ROAD_WIDTH * 0.5 + 1.4), 1.75 + WALL_HEIGHT * 0.0, 0.0))
			add_child(post)
		var line := MeshInstance3D.new()
		var lb := BoxMesh.new()
		lb.size = Vector3(ROAD_WIDTH, 0.01, 0.35)
		line.mesh = lb
		line.material_override = mat
		line.transform = t.translated(Vector3.UP * 0.03)
		line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(line)
		_label(t * Vector3(ROAD_WIDTH * 0.5 + 1.4, 4.1, 0.0), t.basis, "CP %d" % k, Color(0.5, 0.9, 1.0), 90)


func _build_markers() -> void:
	# Distance from the start every MARKER_EVERY metres, on the right hand wall.
	var s := MARKER_EVERY
	while s < length - 20.0:
		var t := pose_at(s)
		var pos := t * Vector3(ROAD_WIDTH * 0.5 + 0.7, WALL_HEIGHT + 0.9, 0.0)
		_board(pos, t.basis, "%d" % int(s), Color(0.95, 0.95, 0.95), Color(0.15, 0.15, 0.17))
		s += MARKER_EVERY
	# Braking boards before the hairpin and the right hander.
	for sec: Array in sections:
		if sec[0] in ["hairpin", "turn one"]:
			for d: int in [150, 100, 50]:
				var t := pose_at(sec[1] - d)
				var pos := t * Vector3(-(ROAD_WIDTH * 0.5 + 0.7), WALL_HEIGHT + 0.9, 0.0)
				_board(pos, t.basis, "%d" % d, Color(0.1, 0.1, 0.1), Color(0.98, 0.8, 0.2))


func _board(pos: Vector3, basis: Basis, text: String, ink: Color, back: Color) -> void:
	var plate := MeshInstance3D.new()
	var pb := BoxMesh.new()
	pb.size = Vector3(1.6, 1.0, 0.08)
	plate.mesh = pb
	plate.material_override = _plain_material(back)
	plate.transform = Transform3D(basis, pos)
	add_child(plate)
	_label(pos + basis.z * 0.06, basis, text, ink, 64)


func _label(pos: Vector3, basis: Basis, text: String, color: Color, size: int) -> void:
	var label := Label3D.new()
	label.text = text
	label.font_size = size
	label.pixel_size = 0.01
	label.modulate = color
	label.outline_size = 0
	label.double_sided = true
	label.transform = Transform3D(basis, pos)
	add_child(label)
