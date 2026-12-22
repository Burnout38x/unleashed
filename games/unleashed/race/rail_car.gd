extends Node3D
## A stand-in opponent that rides the racing line at a set share of the
## track's speed profile, so modes can be played and tested before the real
## opponents arrive. It has no physics body: nothing collides with it.
## Offers the race_* interface of race/race_car.gd.
##
## Look (owner's rule, DESIGN.md "Opponent cars"): the same model a physics car
## shows (race/car_model.gd), toned down for rails: no physics, no shadow from
## the model (a soft blob under it), the body leans a little from speed and
## curve, wheels spin from the rail speed, no loose parts. With S12's
## cars/car_look.gd the look is CarLook.make(car_id, "far") with its own blob,
## paint and wheel nodes; without it, Blade's single mesh model and a decal blob.
## Boxes are drawn only when the model cannot load (headless tests).

const CarModel := preload("res://games/unleashed/race/car_model.gd")
const LEAN_ROLL_PER_G := 0.035
const LEAN_PITCH_PER_MS2 := 0.004
const LEAN_MAX := 0.06
## Nameplate font (the game's display face) and the distance it fades out at (m).
const TAG_FONT := "res://games/unleashed/style/fonts/BarlowCondensed-SemiBold.ttf"
const TAG_FAR := 90.0

## Share of the track's speed profile this car drives at (1.0 = a clean reference lap).
var pace := 0.9
## Its own lane: metres left (+) or right of the racing line it settles into.
var lane := 0.0
## Distance along the loop and speed (m/s).
var s := 0.0
var speed := 0.0
var frozen := true
var track: Node3D
## Acceleration and braking toward the profile (m/s²).
var accel := 11.0
var decel := 14.0
## How quickly it moves across toward its lane (m/s).
var lane_change := 1.5
## Roster car id (picks the model) and level pips on the nameplate (1 to 5, 0 = none).
var car_model := "blade"
var level_pips := 0
## The model holder (null when drawn from the fallback boxes).
var body: Node3D

var _lateral := 0.0
var _label: Label3D
var _wheels: Array = []
var _look: Node3D
var _wheel_radius := 0.36
var _roll := 0.0
var _pitch := 0.0
var _last_speed := 0.0
var _name := ""


func setup(track_node: Node3D, driver_name: String, colour: Color, car_pace: float, car_lane: float,
		model_id: String = "blade", pips: int = 0) -> void:
	track = track_node
	pace = car_pace
	lane = car_lane
	car_model = model_id
	level_pips = pips
	_name = driver_name
	body = CarModel.build(self, car_model, 0.0, false, "far")
	_look = CarModel.look_of(body)
	if _look != null:
		preload("res://games/unleashed/driver/driver.gd").attach(null, _look, str(_look.get_meta("car_id", car_model)), driver_name.to_lower())
	if _look != null:
		var look: Script = CarModel.shared_look()
		look.call("set_paint", _look, colour)
		_wheels = look.call("wheel_nodes", _look)
		_wheel_radius = float(look.call("wheel_radius", _look))
	elif body != null:
		_find_wheels(body)
		_add_blob()
	else:
		_build_fallback_boxes(colour)
	_label = Label3D.new()
	# The game's display face; a fixed size on screen (it never grows when a
	# camera passes close), and gone beyond TAG_FAR.
	if ResourceLoader.exists(TAG_FONT):
		_label.font = load(TAG_FONT)
	_label.font_size = 48
	_label.fixed_size = true
	_label.pixel_size = 0.0006
	_label.visibility_range_end = TAG_FAR
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.position = Vector3(0, 2.1, 0)
	_label.outline_size = 12
	_label.modulate = colour.lightened(0.35)
	add_child(_label)
	set_tag("")


## Shows or hides the nameplate (hidden while the pre race sequence plays).
func set_tag_visible(on: bool) -> void:
	if _label != null:
		_label.visible = on


## Nameplate: name, level pips (white dots) and a mission tag ("TARGET").
func set_tag(tag: String) -> void:
	if _label == null:
		return
	var pips := " " + "•".repeat(level_pips) if level_pips > 0 else ""
	_label.text = _name + pips + (("\n" + tag) if not tag.is_empty() else "")


func _find_wheels(root: Node) -> void:
	for child in root.get_children():
		if child is Node3D and str(child.name).to_lower().begins_with("wheel"):
			_wheels.append(child)
		_find_wheels(child)


func _add_blob() -> void:
	var tex := GradientTexture2D.new()
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	var g := Gradient.new()
	g.set_color(0, Color(0, 0, 0, 0.7))
	g.set_color(1, Color(0, 0, 0, 0.0))
	tex.gradient = g
	tex.width = 64
	tex.height = 64
	var blob := Decal.new()
	blob.name = "ShadowBlob"
	blob.texture_albedo = tex
	blob.size = Vector3(2.6, 1.5, 5.0)
	blob.position = Vector3(0, 0.3, 0)
	add_child(blob)


## Headless test fallback only: plain boxes when the model cannot load.
func _build_fallback_boxes(colour: Color) -> void:
	var paint := StandardMaterial3D.new()
	paint.albedo_color = colour
	for spec: Array in [[Vector3(1.9, 0.6, 4.2), Vector3(0, 0.55, 0)], [Vector3(1.4, 0.5, 2.0), Vector3(0, 1.05, 0.25)]]:
		var mesh := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = spec[0]
		mesh.mesh = box
		mesh.position = spec[1]
		mesh.material_override = paint
		add_child(mesh)


func ride_height() -> float:
	return 0.0


func race_velocity() -> Vector3:
	if frozen or track == null:
		return Vector3.ZERO
	return track.call("tangent_at", s) * speed


func race_freeze(on: bool) -> void:
	frozen = on


func race_place(pose: Transform3D, v: float) -> void:
	s = track.call("nearest_s", pose.origin, -1.0)
	_lateral = float(track.call("lateral_at", pose.origin, s)) - float(track.call("race_offset_at", s))
	speed = v
	_apply(0.0)


func race_ghost(on: bool) -> void:
	var RaceCar := load("res://games/unleashed/race/race_car.gd")
	RaceCar.set_see_through(self, on)


## Plain state for the race's save and restore.
func race_snapshot() -> Dictionary:
	return {"s": s, "speed": speed, "lateral": _lateral, "frozen": frozen, "pace": pace}


func race_restore(d: Dictionary) -> void:
	s = float(d.get("s", s))
	speed = float(d.get("speed", speed))
	_lateral = float(d.get("lateral", _lateral))
	frozen = bool(d.get("frozen", frozen))
	pace = float(d.get("pace", pace))
	_last_speed = speed
	_apply(0.0)


func _physics_process(delta: float) -> void:
	if frozen or track == null:
		return
	var target: float = float(track.call("speed_at", s)) * pace
	speed = move_toward(speed, target, (accel if speed < target else decel) * delta)
	s = fposmod(s + speed * delta, float(track.get("length")))
	_lateral = move_toward(_lateral, lane, lane_change * delta)
	_apply(delta)


func _apply(delta: float) -> void:
	var t: Vector3 = track.call("tangent_at", s)
	var left := Vector3.UP.cross(t).normalized()
	var room: float = float(track.call("width_at", s)) * 0.5 - 1.2
	var off := clampf(float(track.call("race_offset_at", s)) + _lateral, -room, room)
	var pos: Vector3 = track.call("point_at", s) + left * off
	pos.y = float(track.call("height_at", s))
	var xf := Transform3D(Basis.looking_at(t, Vector3.UP), pos)
	if is_inside_tree():
		global_transform = xf
	else:
		transform = xf
	if delta > 0.0 and body != null:
		_lean(delta, t)


## Toned down suspension: the body rolls out of the curve and pitches with
## acceleration, a few hundredths of a radian, smoothed.
func _lean(delta: float, t: Vector3) -> void:
	var ahead: Vector3 = track.call("tangent_at", s + 4.0)
	var curve := t.cross(ahead).y / 4.0
	var lateral_g := speed * speed * curve / 9.8
	var accel_now := (speed - _last_speed) / delta
	_last_speed = speed
	var k := 1.0 - exp(-6.0 * delta)
	_roll = lerpf(_roll, clampf(-lateral_g * LEAN_ROLL_PER_G, -LEAN_MAX, LEAN_MAX), k)
	_pitch = lerpf(_pitch, clampf(accel_now * LEAN_PITCH_PER_MS2, -LEAN_MAX, LEAN_MAX), k)
	if _look != null:
		body.rotation = Vector3(-_pitch, 0.0, -_roll)
	else:
		body.rotation = Vector3(_pitch, PI, _roll)
	for w: Node3D in _wheels:
		w.rotate_object_local(Vector3.RIGHT, speed * delta / maxf(_wheel_radius, 0.01))
