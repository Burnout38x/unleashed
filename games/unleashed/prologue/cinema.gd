extends Node
## Plays a list of shots on its own camera: slow moves, hard cuts between
## shots, depth of field on the tiers that afford it, a little handheld drift.
## With reduced motion every shot holds still on its middle frame (cuts stay).
##
##   var cin := Cinema.new(); world.add_child(cin)
##   cin.play(shots, {"reduced": false, "tier": "high"})
##   await cin.finished           # or cin.advance(dt) by hand with manual = true
##
## A shot: {"dur": s, "eye": [Vector3, ...], "look": [Vector3, ...], "fov": [from, to],
##          "space": Node3D (optional: the points are in its space, so the camera rides along),
##          "focus": Node3D or Vector3 (optional, the depth of field's subject),
##          "ease": "inout" | "linear" | "out", "drift": degrees of slow wander, "name": String}

signal shot_started(index: int, shot_name: String)
signal finished

var camera: Camera3D
var shots: Array = []
var index := -1
var clock := 0.0
var shot_clock := 0.0
var reduced := false
var tier := "high"
var manual := false
var playing := false
var _attrs: CameraAttributesPractical


func _ready() -> void:
	camera = Camera3D.new()
	camera.name = "CinemaCamera"
	camera.near = 0.08
	camera.far = 900.0
	add_child(camera)
	if tier in ["high", "ultra", "apex"]:
		_attrs = CameraAttributesPractical.new()
		_attrs.dof_blur_amount = 0.06
		camera.attributes = _attrs


func play(list: Array, opts: Dictionary = {}) -> void:
	shots = list
	reduced = bool(opts.get("reduced", reduced))
	manual = bool(opts.get("manual", manual))
	clock = 0.0
	index = -1
	playing = not shots.is_empty()
	camera.current = true
	if playing:
		_cut(0)
	else:
		finished.emit()


func length() -> float:
	var t := 0.0
	for s: Dictionary in shots:
		t += float(s.get("dur", 4.0))
	return t


func stop() -> void:
	playing = false
	camera.current = false


func _process(delta: float) -> void:
	# The race's own step makes its chase camera current every frame; this node runs after it
	# (it sits under the race), so the shot keeps the picture while it plays.
	if playing and not camera.current:
		camera.current = true
	if not manual:
		advance(delta)


func advance(delta: float) -> void:
	if not playing:
		return
	clock += delta
	shot_clock += delta
	var shot: Dictionary = shots[index]
	if shot_clock >= float(shot.get("dur", 4.0)):
		if index + 1 >= shots.size():
			_pose(shot, 1.0)
			playing = false
			finished.emit()
			return
		_cut(index + 1)
		return
	_pose(shot, shot_clock / maxf(0.01, float(shot.get("dur", 4.0))))


func _cut(i: int) -> void:
	index = i
	shot_clock = 0.0
	var shot: Dictionary = shots[i]
	_pose(shot, 0.0)
	shot_started.emit(i, str(shot.get("name", "shot%d" % i)))


## Where the camera is u (0..1) through a shot.
func _pose(shot: Dictionary, u: float) -> void:
	var k := _ease(clampf(u, 0.0, 1.0), str(shot.get("ease", "inout")))
	if reduced:
		k = 0.5
	var eye := _along(shot.get("eye", [Vector3(0, 2, 6)]), k)
	var look := _along(shot.get("look", [Vector3.ZERO]), k)
	var space: Variant = shot.get("space", null)
	if space is Node3D and is_instance_valid(space):
		var x: Transform3D = (space as Node3D).global_transform
		eye = x * eye
		look = x * look
	var track: Variant = shot.get("track", null)
	if track is Node3D and is_instance_valid(track):
		look = (track as Node3D).global_position + (shot.get("track_offset", Vector3(0, 0.6, 0)) as Vector3)
	var drift := 0.0 if reduced else float(shot.get("drift", 0.25))
	if drift > 0.0:
		var t := clock
		look += Vector3(sin(t * 0.53) * 0.6 + sin(t * 1.31) * 0.25, sin(t * 0.71) * 0.4, cos(t * 0.47) * 0.5) \
				* deg_to_rad(drift) * eye.distance_to(look)
	if eye.distance_to(look) < 0.01:
		look = eye + Vector3.FORWARD
	var up := Vector3.UP if absf((look - eye).normalized().dot(Vector3.UP)) < 0.98 else Vector3.BACK
	camera.global_transform = Transform3D(Basis.IDENTITY, eye).looking_at(look, up)
	var fov: Array = shot.get("fov", [50.0, 50.0])
	camera.fov = lerpf(float(fov[0]), float(fov[fov.size() - 1]), k)
	if _attrs != null:
		var focus: Variant = shot.get("focus", shot.get("track", look))
		var fp: Vector3 = (focus as Node3D).global_position if focus is Node3D and is_instance_valid(focus) else (focus if focus is Vector3 else look)
		var d := eye.distance_to(fp)
		_attrs.dof_blur_far_enabled = true
		_attrs.dof_blur_far_distance = d * 1.6 + 1.0
		_attrs.dof_blur_far_transition = d * 2.0 + 4.0
		_attrs.dof_blur_near_enabled = d < 6.0
		_attrs.dof_blur_near_distance = maxf(0.3, d * 0.45)
		_attrs.dof_blur_near_transition = maxf(0.2, d * 0.3)


static func _ease(u: float, kind: String) -> float:
	match kind:
		"linear":
			return u
		"out":
			return 1.0 - pow(1.0 - u, 2.0)
		"in":
			return u * u
	return u * u * (3.0 - 2.0 * u)


## A smooth path through the points (Catmull-Rom), k in 0..1.
static func _along(points: Variant, k: float) -> Vector3:
	var p: Array = points
	if p.size() == 1:
		return p[0]
	var seg := float(p.size() - 1)
	var f := clampf(k, 0.0, 1.0) * seg
	var i := mini(int(floor(f)), p.size() - 2)
	var t := f - float(i)
	var p0: Vector3 = p[maxi(i - 1, 0)]
	var p1: Vector3 = p[i]
	var p2: Vector3 = p[i + 1]
	var p3: Vector3 = p[mini(i + 2, p.size() - 1)]
	return p1.cubic_interpolate(p2, p0, p3, t)
