extends Control
## The car behind the home screen: the garage's showroom stage (garage/garage_stage.gd) filling the area, lit in
## the car's level colour, with a slow breathing camera and a reaction when an entry is chosen. Nothing here takes
## input: the home screen puts one big button over the car that opens the garage.
##   var s := HomeStage.new(); s.show_car(id, level, paint_colour, reduced_motion)
##   s.nudge(+1)      # the car turns a little towards an entry on the right (-1 left)
##   s.pick()         # a chosen entry: the camera pushes in and the light sweeps

const Stage := preload("res://games/unleashed/garage/garage_stage.gd")

var stage: Control
var _reduced := false
var _clock := 0.0
var _base_pitch := 0.2
var _tween: Tween
var _framed := false
var _share := 0.4
var _pending := false
var _fitted_for := []
## Metres the car is long on screen, and how far (a fraction of the distance) the camera rises.
const CAR_LENGTH := 4.6
const CAR_HEIGHT := 1.5
const LIFT := -0.05


func _init() -> void:
	name = "HomeStage"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	stage = Stage.new()
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.focus_mode = Control.FOCUS_NONE
	stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(stage)


func show_car(id: String, level: String, paint: Color, reduced: bool) -> void:
	_reduced = reduced
	stage.call("set_spin", not reduced)
	stage.call("show_car", id, level, not reduced and is_inside_tree())
	stage.call("set_paint", paint)
	if not _framed:
		_framed = true
		frame(_share)
	_base_pitch = float(stage.get("pitch"))


func _process(delta: float) -> void:
	# The picture's size settles a few frames after the menu opens (and again after the opening or a race covered
	# it): a fit made for another size would leave the car tiny or cut, so every new size is fitted again.
	if is_visible_in_tree() and stage.viewport != null:
		var now := [stage.size, stage.viewport.size]
		if now != _fitted_for:
			_fitted_for = now
			_pending = true
		if _pending:
			_fit()
	if _reduced or not is_visible_in_tree():
		return
	_clock += delta
	# A slow breath: the camera rises and falls a few degrees over about 16 seconds.
	stage.set("pitch", _base_pitch + sin(_clock * 0.4) * 0.035)


## The car turns a little (dir -1 or +1), eased. Still with reduced motion.
func nudge(dir: int) -> void:
	if _reduced or not is_inside_tree():
		return
	_kill()
	_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(stage, "yaw", float(stage.get("yaw")) + 0.32 * dir, 0.4)


## A chosen entry: push the camera in and sweep the light.
func pick() -> void:
	if _reduced or not is_inside_tree():
		return
	stage.call("zoom_by", 0.85)
	stage.call("_light_sweep")


## Puts the whole car inside the middle of the screen: share is the middle gap's width as a fraction of the screen
## (between the two button groups). The camera backs off until the box the car can turn inside (car_rect) fits that
## gap, and rises a little so the car sits above its name and rating. The fit runs on the next frame, when the
## stage has its size.
func frame(share: float) -> void:
	_share = clampf(share, 0.2, 0.95)
	_pending = true
	var d := CAR_LENGTH / (0.65 * _share * 0.92)
	stage.set("_target_dist", d)
	stage.set("dist", d)
	stage.camera.v_offset = d * LIFT
	_base_pitch = float(stage.get("pitch"))


func _fit() -> void:
	_pending = false
	if stage.size.x < 8.0 or not stage.camera.is_inside_tree():
		_pending = true
		return
	for i in 3:
		var r := car_rect()
		var want := _share * size.x * 0.94
		if r.size.x < 1.0:
			return
		var d: float = float(stage.get("_target_dist")) * clampf(r.size.x / want, 0.5, 2.0)
		stage.set("_target_dist", clampf(d, 4.0, 80.0))
		stage.set("dist", clampf(d, 4.0, 80.0))
		stage.camera.v_offset = clampf(d, 4.0, 80.0) * LIFT
		stage.call("_update_camera")


## The box the car can turn inside, on screen, in this control's coordinates: a circle of the car's half length
## and the car's height, seen by the camera. No button may overlap it.
## Worked out from the stage's own numbers: the engine's camera answers with the place it had at the last drawn
## step, and a fit that measures an old camera backs off again and again until the car is a toy.
func car_rect() -> Rect2:
	var cam: Camera3D = stage.camera
	if cam == null or stage.size.x < 1.0 or stage.size.y < 1.0:
		return Rect2()
	var d := float(stage.get("dist"))
	var pitch := float(stage.get("pitch"))
	var eye := Stage.TARGET + Vector3(0.0, sin(pitch), cos(pitch)) * d
	var basis := Basis.looking_at(Stage.TARGET - eye)
	var view := Transform3D(basis, eye + basis.y * cam.v_offset).affine_inverse()
	var side := stage.size.x if cam.keep_aspect == Camera3D.KEEP_WIDTH else stage.size.y
	var f := side * 0.5 / tan(deg_to_rad(cam.fov) * 0.5)
	var lo := Vector2(1e9, 1e9)
	var hi := Vector2(-1e9, -1e9)
	for h: float in [0.0, CAR_HEIGHT]:
		for k in 24:
			var a := TAU * float(k) / 24.0
			var q := view * Vector3(cos(a) * CAR_LENGTH * 0.5, h, sin(a) * CAR_LENGTH * 0.5)
			var depth := maxf(-q.z, 0.1)
			var at := stage.size * 0.5 + Vector2(q.x, -q.y) * f / depth
			lo = lo.min(at)
			hi = hi.max(at)
	return Rect2(lo, hi - lo)


## The same box in screen coordinates (for tests and for the menu).
func car_rect_global() -> Rect2:
	var r := car_rect()
	return stage.get_global_transform_with_canvas() * r


## Back from another screen: the framing returns to the home view.
func reframe() -> void:
	stage.call("reset_view")
	frame(_share)


func _kill() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
