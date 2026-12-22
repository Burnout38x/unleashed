extends Camera3D
## Chase camera: follows the car with critically damped springs (heading,
## distance, height, framing, roll, field of view), so it lags into corners,
## drops back under acceleration and closes up under braking, looks into
## corners, rolls a little into drifts and lifts or dips over crests. The car is
## framed on purpose: about a third of the way up the screen, near the middle,
## large enough to read, with the road ahead in view.
##
## It moves on the display frame (_process) and reads the car where it is
## drawn (the interpolated transform when the tree's physics interpolation is
## on), so 90 and 120 Hz screens do not judder. Every spring is exact for
## straight line motion over a step, so 30, 60 and 120 frames a second frame
## the car the same (tests/camera_test.gd). Its own physics interpolation is off.
##
## Height comes from the ground under the car (origin minus ride_height(),
## plus a hover hull's lift), so hover and wheeled cars frame the same.
## A swept sphere from above the car to the eye keeps it out of walls,
## barriers, the road and other cars; it never comes closer than the car's own
## body and rises over the roof when there is no room behind.
##
## Public (the race, sandbox, hover demo and preview use these):
##   target                      the car (RigidBody3D car, or a rail car with race_velocity())
##   snap()                      straight to the resting pose, no smoothing
##   shake(impact_speed)         a sharp shake (m/s of impact)
##   boost_kick() / unleash_kick()  field of view kick, eased back
##   set_view(name) -> bool, views() -> PackedStringArray, cycle_view(), view
##   look_back                   true while the look back button is held (also read
##                               from the action unleashed_look_back when not split)
##   split                       true in a split screen view (found by itself): no
##                               continuous shake, impulses capped small
##   reduce_motion, shake_scale  no shake, roll or kicks with reduce motion; shake
##                               strength 0 to 1 (settings keys, see _read_settings)
##   play_wreck(point, slow_allowed) -> {played, time_scale, seconds}: the crash camera
##   play_finish()               a slow orbit while the results arrive
##   stop_scene()                back to the chase view (eased)
##   hold_pose(xf, fov) / release_hold()   the pre race sequence drives the camera
##   start_pose() -> {transform, fov}      the pose snap() gives (the sequence ends on it)
##   step(delta)                 one update (tests call it with manual = true)
## Signals: scene_finished(name) when the wreck or finish scene ends; view_changed(name).
## Turns its own impulses on from the event bus (boost, unleash, contact, wreck,
## finished, respawned for its car id) and the car's landed and impacted signals.

signal scene_finished(scene_name: String)
signal view_changed(view_name: String)

const Events := preload("res://games/unleashed/core/events.gd")
const RigMath := preload("res://games/unleashed/camera/rig_math.gd")
const Store := preload("res://games/unleashed/scripts/settings_store.gd")
const SETTINGS := "res://games/unleashed/settings/settings.gd"

const LOOK_BACK_ACTION := "unleashed_look_back"
const CAMERA_ACTION := "unleashed_camera"
const WORLD_LAYER := 1
const CAR_LAYER := 2

## Distance behind the car (m) and eye height above the car's middle (m) in the far chase view.
@export var follow_distance := 6.3
@export var follow_height := 1.5
## Heading spring stiffness (1/s): higher follows turns more tightly.
@export var follow_smoothing := 6.5
## Framing spring stiffness (1/s): how quickly the look into a corner settles.
@export var aim_smoothing := 4.0
## Look into corners: screen shift of the car per rad/s of turning (share of half the screen).
@export var corner_look := 0.16
## How much the camera follows the direction of travel instead of the nose (0 to 1).
@export var follow_travel := 0.45
## Vertical field of view at rest and at top speed (degrees).
@export var fov_at_rest := 54.0
@export var fov_at_top_speed := 64.0
## Speed for the widest field of view when the car has no top_speed (m/s).
@export var fov_top_speed := 60.0
## Extra field of view when a boost starts (degrees), and how quickly it fades (per second).
@export var boost_fov_kick := 6.0
@export var boost_kick_fade := 1.1
## Extra field of view when Unleash starts (degrees).
@export var unleash_fov_kick := 8.0
## Field of view limits whatever adds up (degrees).
@export var fov_min := 45.0
@export var fov_max := 74.0
## Shake: trauma per m/s of impact, how far a full shake moves (m) and how fast trauma fades (per second).
@export var shake_per_impact := 0.06
@export var shake_distance := 0.12
@export var shake_fade := 1.8
## Most rotation of a full shake (degrees), and the continuous road shake at top speed (degrees).
@export var shake_angle := 1.8
@export var road_shake := 0.12
## Where the car sits on screen: -1 bottom to 1 top (-0.333: a third of the way up).
@export var framing_y := -0.333
## Roll into drifts at full slide (degrees).
@export var drift_roll := 3.0
## Radius of the swept sphere that keeps the eye out of geometry (m).
@export var probe_radius := 0.3

## The views: distance behind, height above the car's middle, field of view
## at rest and at top speed, and whether the car is framed (the bumper view looks ahead).
const VIEWS := {
	"far": {"distance": -1.0, "height": -1.0, "fov": [54.0, 64.0], "framed": true},
	"near": {"distance": 4.6, "height": 1.0, "fov": [57.0, 67.0], "framed": true},
	"bumper": {"distance": 0.0, "height": 0.0, "fov": [64.0, 72.0], "framed": false},
}
const VIEW_ORDER: PackedStringArray = ["far", "near", "bumper"]
## Height of the car's middle above the ground (m): the point framed.
const PIVOT := 0.6
## Closest the eye comes to the car's middle (m); nearer than this it rises over the roof.
const MIN_EYE_DISTANCE := 2.6
## Share of a field of view change made up by moving the eye in or out (0 to 1).
const DOLLY := 0.6
## Wreck scene: orbit (degrees) over this many real seconds, at this world speed.
const WRECK_ORBIT := 40.0
const WRECK_SECONDS := 1.5
const WRECK_SLOW := 0.3
## Finish orbit speed (degrees per second) and radius (m).
const FINISH_RATE := 12.0
const FINISH_RADIUS := 7.5
## Split screen views: the most trauma a shake may reach.
const SPLIT_TRAUMA_CAP := 0.2

## The car followed: a RigidBody3D car, or any Node3D (a rail car: velocity from race_velocity()).
var target: Node3D:
	set = _set_target
var view := "far"
var look_back := false
## Found by itself in _ready (a camera inside a SubViewport); set it before adding to force it.
var split := false
var reduce_motion := false
var shake_scale := 1.0
## Extra degrees on every field of view (the field of view setting).
var fov_offset := 0.0
## Tests: step only when step() is called, and use this width over height (0 = the viewport's).
var manual := false
var aspect_override := 0.0
## The scene playing: "" (chase), "hold", "wreck" or "finish".
var scene := ""

var _time := 0.0
var _yaw := 0.0
var _yaw_v := 0.0
var _yaw_goal := 0.0
var _speed_s := 0.0
var _speed_v := 0.0
var _speed_goal := 0.0
var _dist := 6.3
var _dist_v := 0.0
var _dist_goal := 6.3
var _eye_y := 0.0
var _eye_y_v := 0.0
var _eye_y_goal := 0.0
var _sx := 0.0
var _sx_v := 0.0
var _sx_goal := 0.0
var _roll := 0.0
var _roll_v := 0.0
var _roll_goal := 0.0
var _fov_s := 55.0
var _fov_v := 0.0
var _fov_goal := 55.0
var _high := 0.0
var _high_v := 0.0
var _high_goal := 0.0
var _arm := -1.0
var _kick_boost := 0.0
var _kick_unleash := 0.0
var _kick_s := 0.0
var _kick_v := 0.0
var _kick_goal := 0.0
var _trauma := 0.0
var _impulse_at := -1.0
var _impulse_amount := 0.0
var _was_look_back := false
var _chase_xf := Transform3D()
var _chase_fov := 55.0
var _hold_xf := Transform3D()
var _hold_fov := 55.0
var _scene_t := 0.0
var _wreck_point := Vector3.ZERO
var _wreck_r := 7.0
var _wreck_h := 2.0
var _wreck_a0 := 0.0
var _wreck_turn := 1.0
var _wreck_from := Transform3D()
var _finish_a := 0.0
var _finish_r := 6.3
var _finish_h := 1.5
var _finish_from := Transform3D()
var _exit_from := Transform3D()
var _exit_fov := 55.0
var _exit_left := 0.0
var _exit_total := 0.5
var _probe: SphereShape3D
var _connected_car: Object = null
var _bus: Object = null

static var _actions_added: Array[String] = []
static var _users := 0


func _ready() -> void:
	near = 0.1
	far = maxf(far, 3000.0)
	fov = fov_at_rest
	process_priority = 100
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_probe = SphereShape3D.new()
	_probe.radius = probe_radius
	if not split:
		var vp := get_viewport()
		split = vp != null and vp != get_tree().root and vp is SubViewport
	_read_settings()
	var s: Script = load(SETTINGS) if ResourceLoader.exists(SETTINGS) else null
	if s != null:
		var sig: Variant = s.call("changed")
		if sig is Signal and not (sig as Signal).is_connected(_on_setting):
			(sig as Signal).connect(_on_setting)
	if target != null:
		snap()


func _enter_tree() -> void:
	_users += 1
	_add_actions()
	_bus = Events.bus()
	_bus.connect("boost", _on_boost)
	_bus.connect("unleash", _on_unleash)
	_bus.connect("contact", _on_contact)
	_bus.connect("wreck", _on_wreck)
	_bus.connect("finished", _on_finished)
	_bus.connect("respawned", _on_respawned)


func _exit_tree() -> void:
	_users -= 1
	if is_instance_valid(_bus):
		for pair: Array in [["boost", _on_boost], ["unleash", _on_unleash], ["contact", _on_contact],
				["wreck", _on_wreck], ["finished", _on_finished], ["respawned", _on_respawned]]:
			if _bus.is_connected(pair[0], pair[1]):
				_bus.disconnect(pair[0], pair[1])
	_bus = null
	if _users <= 0:
		_remove_actions()


# --- Public ------------------------------------------------------------------

## Puts the camera straight behind the car with no smoothing.
func snap() -> void:
	if target == null:
		return
	var st := _read_target()
	var nose: Vector3 = st["nose"]
	_yaw = RigMath.yaw_of(nose)
	_yaw_goal = _yaw
	_yaw_v = 0.0
	_speed_s = st["speed"]
	_speed_goal = _speed_s
	_speed_v = 0.0
	var p := _view_numbers(st)
	_dist = p.x
	_dist_goal = p.x
	_dist_v = 0.0
	var anchor: Vector3 = st["anchor"]
	_eye_y = anchor.y + p.y
	_eye_y_goal = _eye_y
	_eye_y_v = 0.0
	_sx = 0.0
	_sx_goal = 0.0
	_sx_v = 0.0
	_roll = 0.0
	_roll_goal = 0.0
	_roll_v = 0.0
	_fov_s = _fov_target(st, false)
	_fov_goal = _fov_s
	_fov_v = 0.0
	_high = 0.0
	_high_goal = 0.0
	_high_v = 0.0
	_arm = -1.0
	_kick_boost = 0.0
	_kick_unleash = 0.0
	_kick_s = 0.0
	_kick_v = 0.0
	_kick_goal = 0.0
	_trauma = 0.0
	_exit_left = 0.0
	_compose(st, 0.0)
	_apply_out()


## The pose snap() gives for the car where it stands: {transform, fov}.
func start_pose() -> Dictionary:
	snap()
	return {"transform": _chase_xf, "fov": _chase_fov}


func shake(impact_speed: float) -> void:
	_impulse(impact_speed * shake_per_impact)


func boost_kick() -> void:
	_kick_boost = 1.0


func unleash_kick() -> void:
	_kick_unleash = 1.0


func views() -> PackedStringArray:
	return VIEW_ORDER


func set_view(view_name: String) -> bool:
	if not VIEWS.has(view_name):
		return false
	if view_name != view:
		view = view_name
		_arm = -1.0
		if target != null:
			var st := _read_target()
			var p := _view_numbers(st)
			_dist = p.x
			_dist_goal = p.x
			_eye_y = (st["anchor"] as Vector3).y + p.y
			_eye_y_goal = _eye_y
		view_changed.emit(view)
	return true


func cycle_view() -> String:
	var i := VIEW_ORDER.find(view)
	set_view(VIEW_ORDER[(i + 1) % VIEW_ORDER.size()])
	return view


## The pre race sequence moves the camera itself until release_hold().
func hold_pose(xf: Transform3D, field_of_view: float) -> void:
	scene = "hold"
	_hold_xf = xf
	_hold_fov = field_of_view
	global_transform = xf
	fov = field_of_view


## Back to the chase view. ease_seconds 0: at once (the sequence ends exactly on start_pose()).
func release_hold(ease_seconds: float = 0.0) -> void:
	if scene != "hold":
		return
	scene = ""
	if ease_seconds > 0.0:
		_begin_exit(_hold_xf, _hold_fov, ease_seconds)
	else:
		_apply_out()


## The crash camera for this camera's car: the camera orbits WRECK_ORBIT degrees
## round the impact over WRECK_SECONDS real seconds. It does not change the
## world's speed: the result says what the race should set
## ({played, time_scale, seconds}). With the Crash camera setting "off" nothing
## plays; "inset" or slow_allowed false orbits at real speed (time_scale 1).
## Any input ends it early (scene_finished("wreck")).
func play_wreck(point: Vector3, slow_allowed: bool = true) -> Dictionary:
	var mode := _crash_setting()
	if mode == "off" or target == null:
		return {"played": false, "time_scale": 1.0, "seconds": 0.0}
	var slow := WRECK_SLOW if mode == "full" and slow_allowed and not split else 1.0
	if scene == "wreck" and _scene_t < 0.2:
		return {"played": true, "time_scale": slow, "seconds": WRECK_SECONDS - _scene_t}
	_wreck_point = point
	var flat := global_position - point
	flat.y = 0.0
	if flat.length() < 0.5:
		flat = -RigMath.dir_of(_yaw)
	_wreck_r = clampf(flat.length(), 5.5, 10.0)
	_wreck_h = clampf(global_position.y - point.y, 1.4, 4.0)
	_wreck_a0 = RigMath.yaw_of(flat.normalized())
	_wreck_turn = 1.0 if _sx >= 0.0 else -1.0
	_wreck_from = global_transform
	scene = "wreck"
	_scene_t = 0.0
	return {"played": true, "time_scale": slow, "seconds": WRECK_SECONDS}


## A slow orbit round the car while the results arrive (until stop_scene()).
func play_finish() -> void:
	if target == null or scene == "hold":
		return
	var anchor: Vector3 = _read_target()["anchor"]
	var flat := global_position - anchor
	flat.y = 0.0
	_finish_a = RigMath.yaw_of(flat.normalized()) if flat.length() > 0.5 else _yaw + PI
	_finish_r = maxf(flat.length(), 3.0)
	_finish_h = global_position.y - anchor.y
	_finish_from = global_transform
	scene = "finish"
	_scene_t = 0.0


func stop_scene() -> void:
	if scene in ["wreck", "finish"]:
		var was := scene
		scene = ""
		_begin_exit(global_transform, fov, 0.5)
		scene_finished.emit(was)


static func turn_toward(from: Vector3, to: Vector3, weight: float) -> Vector3:
	## Turns a flat direction toward another by a share of the angle between
	## them, about the vertical (a yaw angle; no cross product axis to degenerate).
	var a := atan2(from.x, from.z)
	var b := atan2(to.x, to.z)
	var yaw := lerp_angle(a, b, clampf(weight, 0.0, 1.0))
	return Vector3(sin(yaw), 0.0, cos(yaw))


# --- Every frame ---------------------------------------------------------------

func _process(delta: float) -> void:
	if manual or target == null or not is_instance_valid(target):
		return
	if not split and InputMap.has_action(CAMERA_ACTION) and Input.is_action_just_pressed(CAMERA_ACTION):
		cycle_view()
	step(delta)


func _input(event: InputEvent) -> void:
	if scene != "wreck" or _scene_t < 0.15:
		return
	if (event is InputEventKey and event.pressed and not event.echo) or (event is InputEventJoypadButton and event.pressed) \
			or (event is InputEventMouseButton and event.pressed) or (event is InputEventScreenTouch and event.pressed):
		stop_scene()


## One update of delta seconds (game time; scenes run on real time).
func step(delta: float) -> void:
	if target == null or not is_instance_valid(target):
		return
	delta = maxf(delta, 0.0)
	var real := delta / maxf(Engine.time_scale, 0.01)
	_time += delta
	var st := _read_target()
	_compose(st, delta)
	match scene:
		"wreck":
			_scene_t += real
			if _scene_t >= WRECK_SECONDS:
				stop_scene()
		"finish":
			_scene_t += real
	if _exit_left > 0.0:
		_exit_left = maxf(_exit_left - real, 0.0)
	_apply_out()


# --- Reading the car ---------------------------------------------------------------

func _read_target() -> Dictionary:
	var t := target
	var xf := t.global_transform
	if is_inside_tree() and get_tree().physics_interpolation and t.is_physics_interpolated_and_enabled():
		xf = t.get_global_transform_interpolated()
	var vel := Vector3.ZERO
	if t is RigidBody3D:
		vel = (t as RigidBody3D).linear_velocity
	elif t.has_method("race_velocity"):
		vel = t.call("race_velocity")
	var flat := Vector3(vel.x, 0.0, vel.z)
	var nose := -xf.basis.z
	nose.y = 0.0
	nose = nose.normalized() if nose.length() > 0.05 else RigMath.dir_of(_yaw)
	var ride := float(t.call("ride_height")) if t.has_method("ride_height") else 0.0
	var lift := 0.0
	var pads: Variant = t.get("pads")
	if pads is Object and pads != null and (pads as Object).has_method("hull_lift"):
		lift = float((pads as Object).call("hull_lift"))
	var top := _num(t, "top_speed", fov_top_speed)
	var fwd_speed := _num(t, "forward_speed", flat.dot(nose))
	var up_y := xf.basis.y.normalized().y
	return {
		"xf": xf, "vel": vel, "speed": flat.length(), "flat": flat, "nose": nose,
		"anchor": xf.origin + Vector3.UP * (PIVOT - ride + lift),
		"top": maxf(top, 10.0), "forward_speed": fwd_speed,
		"slide": clampf(_num(t, "slide_ratio", 0.0), 0.0, 1.0),
		"airborne": bool(t.get("airborne")) if t.get("airborne") != null else false,
		"boosting": bool(t.get("boosting")) if t.get("boosting") != null else false,
		"unleashed": bool(t.get("unleashed")) if t.get("unleashed") != null else false,
		"surface": str(t.get("surface")) if t.get("surface") != null else "road",
		"hover": str(t.get("drive_type")) == "hover",
		"upright": up_y > 0.35,
		"half_length": _num(t, "half_length", 2.1),
	}


static func _num(o: Object, key: String, fallback: float) -> float:
	var v: Variant = o.get(key)
	return float(v) if v is float or v is int else fallback


## Distance behind and height above the car's middle for the view and speed.
func _view_numbers(st: Dictionary) -> Vector2:
	var v: Dictionary = VIEWS.get(view, VIEWS["far"])
	var d := float(v["distance"])
	var h := float(v["height"])
	if d < 0.0:
		d = follow_distance
	if h < 0.0:
		h = follow_height
	var frac := clampf(float(st["speed"]) / float(st["top"]), 0.0, 1.0)
	# At speed the eye comes a little lower and closer while the field of view
	# widens: the car keeps its size and the world rushes past.
	return Vector2(d - 0.35 * frac, h - 0.12 * frac)


func _fov_target(st: Dictionary, with_kicks: bool) -> float:
	var v: Dictionary = VIEWS.get(view, VIEWS["far"])
	var lo := fov_at_rest if view == "far" else float(v["fov"][0])
	var hi := fov_at_top_speed if view == "far" else float(v["fov"][1])
	var frac := clampf(float(st["speed"]) / float(st["top"]), 0.0, 1.2)
	var f := lerpf(lo, hi, pow(minf(frac, 1.0), 1.4)) + maxf(frac - 1.0, 0.0) * 10.0
	if with_kicks and not reduce_motion:
		f += 2.5 if bool(st["boosting"]) else 0.0
		f += 4.0 if bool(st["unleashed"]) else 0.0
	return f + fov_offset


# --- The chase pose ---------------------------------------------------------------

func _compose(st: Dictionary, delta: float) -> void:
	var nose: Vector3 = st["nose"]
	var flat: Vector3 = st["flat"]
	var speed: float = st["speed"]
	var anchor: Vector3 = st["anchor"]
	# Heading: the nose, swung toward the direction of travel when moving
	# forward; in the air or tumbling the travel alone; reversing keeps the nose.
	var want := nose
	if not bool(st["upright"]) or bool(st["airborne"]):
		if speed > 3.0:
			want = flat.normalized()
		elif not bool(st["upright"]):
			want = RigMath.dir_of(_yaw)
	elif speed > 4.0 and flat.dot(nose) > 0.0:
		var w := follow_travel * clampf((speed - 4.0) / 8.0, 0.0, 1.0)
		want = turn_toward(nose, flat.normalized(), w)
	var goal := RigMath.unwrap_near(RigMath.yaw_of(want), _yaw_goal)
	var r := RigMath.spring(_yaw, _yaw_v, _yaw_goal, goal, follow_smoothing, delta)
	_yaw = r.x
	_yaw_v = r.y
	_yaw_goal = goal
	if absf(_yaw) > 100.0:
		var k := snappedf(_yaw, TAU)
		_yaw -= k
		_yaw_goal -= k
	# Speed and its rate (the acceleration felt).
	r = RigMath.spring(_speed_s, _speed_v, _speed_goal, speed, 3.0, delta)
	_speed_s = r.x
	_speed_v = r.y
	_speed_goal = speed
	var p := _view_numbers(st)
	var accel := clampf(_speed_v, -25.0, 15.0)
	var dist_goal := p.x + clampf(accel * 0.04, -0.45, 0.55)
	r = RigMath.spring(_dist, _dist_v, _dist_goal, dist_goal, 4.0, delta)
	_dist = r.x
	_dist_v = r.y
	_dist_goal = dist_goal
	# Height lags a little over crests and jumps, never more than 0.7 m.
	var y_goal := anchor.y + p.y
	r = RigMath.spring(_eye_y, _eye_y_v, _eye_y_goal, y_goal, 7.0, delta)
	_eye_y = clampf(r.x, y_goal - 0.7, y_goal + 0.7)
	_eye_y_v = r.y
	_eye_y_goal = y_goal
	# Look into corners: the car moves toward the outside of the turn on screen.
	var sx_goal := clampf(_yaw_v * corner_look, -0.2, 0.2)
	r = RigMath.spring(_sx, _sx_v, _sx_goal, sx_goal, aim_smoothing, delta)
	_sx = r.x
	_sx_v = r.y
	_sx_goal = sx_goal
	var roll_goal := 0.0
	if not reduce_motion:
		roll_goal = deg_to_rad(drift_roll) * float(st["slide"]) * clampf(_yaw_v * 2.0, -1.0, 1.0)
	r = RigMath.spring(_roll, _roll_v, _roll_goal, roll_goal, 5.0, delta)
	_roll = r.x
	_roll_v = r.y
	_roll_goal = roll_goal
	# Field of view: speed, then the kicks on top.
	var fg := _fov_target(st, true)
	r = RigMath.spring(_fov_s, _fov_v, _fov_goal, fg, 3.0, delta)
	_fov_s = r.x
	_fov_v = r.y
	_fov_goal = fg
	_kick_boost = maxf(0.0, _kick_boost - boost_kick_fade * delta)
	_kick_unleash = maxf(0.0, _kick_unleash - boost_kick_fade * 0.8 * delta)
	var kick_goal := 0.0
	if not reduce_motion:
		kick_goal = boost_fov_kick * _smooth01(_kick_boost) + unleash_fov_kick * _smooth01(_kick_unleash)
	# The kick rises over about a tenth of a second rather than in one frame.
	r = RigMath.spring(_kick_s, _kick_v, kick_goal, kick_goal, 18.0, delta)
	_kick_s = r.x
	_kick_v = r.y
	_kick_goal = kick_goal
	var out_fov := clampf(_fov_s + _kick_s, fov_min, fov_max)
	_trauma = maxf(0.0, _trauma - shake_fade * delta)
	# Where the eye wants to be.
	# Wider field of view brings the eye in (part of a dolly zoom): the car
	# keeps a readable size while the world stretches past.
	var rest_fov := fov_at_rest if view == "far" else float((VIEWS.get(view, VIEWS["far"]) as Dictionary)["fov"][0])
	var zoom := tan(deg_to_rad(rest_fov + fov_offset) * 0.5) / tan(deg_to_rad(out_fov) * 0.5)
	var back := RigMath.dir_of(_yaw)
	var eye := anchor - back * _dist * lerpf(1.0, zoom, DOLLY)
	eye.y = _eye_y
	var view_def: Dictionary = VIEWS.get(view, VIEWS["far"])
	var lb := look_back or (not split and InputMap.has_action(LOOK_BACK_ACTION) and Input.is_action_pressed(LOOK_BACK_ACTION))
	if lb != _was_look_back:
		_arm = -1.0
		_was_look_back = lb
	var basis: Basis
	if lb:
		eye = anchor + nose * 5.4 + Vector3.UP * 1.15
		eye = _clear_eye(anchor, eye, -nose, delta)
		basis = RigMath.frame_basis(eye, anchor, Vector2(0.0, framing_y), out_fov, _aspect())
	elif not bool(view_def["framed"]):
		var xf: Transform3D = st["xf"]
		var front := -xf.basis.z.normalized()
		eye = anchor + nose * (float(st["half_length"]) + 0.35) + Vector3.UP * 0.12
		basis = Basis.looking_at(front, Vector3.UP) if absf(front.y) < 0.95 else Basis.looking_at(nose, Vector3.UP)
		eye = _clear_eye(anchor, eye, nose, delta)
	else:
		eye = _clear_eye(anchor, eye, back, delta)
		basis = RigMath.frame_basis(eye, anchor, Vector2(_sx, framing_y), out_fov, _aspect(), _roll)
	# Shake: impulses (trauma squared) and the road at speed, as small turns.
	var amount := _shake_amount(st)
	if amount > 0.0:
		var a := deg_to_rad(shake_angle) * amount
		basis = basis * Basis.from_euler(Vector3(RigMath.jitter(_time, 1.0) * a, RigMath.jitter(_time, 2.0) * a,
				RigMath.jitter(_time, 3.0) * a * 0.6))
		eye += basis * Vector3(RigMath.jitter(_time, 4.0), RigMath.jitter(_time, 5.0), 0.0) * shake_distance * amount
	_chase_xf = Transform3D(basis, eye)
	_chase_fov = out_fov


func _shake_amount(st: Dictionary) -> float:
	if reduce_motion or shake_scale <= 0.0:
		return 0.0
	var t := minf(_trauma, SPLIT_TRAUMA_CAP) if split else _trauma
	var amount := t * t
	if not split:
		var frac := clampf(float(st["speed"]) / float(st["top"]), 0.0, 1.2)
		var surface_mult := {"road": 1.0, "kerb": 2.2, "gravel": 3.0, "grass": 2.5, "dirt": 2.5, "sand": 2.5, "water": 1.5}
		var m := float(surface_mult.get(str(st["surface"]), 1.5))
		if bool(st["hover"]):
			m = 0.5
		if bool(st["airborne"]):
			m = 0.0
		amount += road_shake / maxf(shake_angle, 0.01) * frac * frac * m
	return minf(amount, 1.0) * clampf(shake_scale, 0.0, 1.0)


static func _smooth01(k: float) -> float:
	k = clampf(k, 0.0, 1.0)
	return k * k * (3.0 - 2.0 * k)


## The eye pulled in along the arm from above the car so nothing lies between;
## pulled in at once, let out gently. Too close, it rises over the roof.
func _clear_eye(anchor: Vector3, eye: Vector3, back: Vector3, delta: float) -> Vector3:
	var space := _space()
	var origin := anchor + Vector3.UP * 0.55
	_step_high(delta)
	if _high > 0.001:
		var over := anchor + Vector3.UP * 2.6 - back * 1.6
		eye = eye.lerp(over, _high)
	if space == null:
		return eye
	var arm := eye - origin
	var full := arm.length()
	if full < 0.01:
		return eye
	var allowed := full * _sweep(space, origin, eye)
	if _arm < 0.0 or allowed < _arm:
		_arm = allowed
	else:
		_arm = lerpf(allowed, _arm, exp(-3.0 * delta))
	_arm = minf(_arm, full)
	var out := origin + arm / full * _arm
	var too_close := _arm < MIN_EYE_DISTANCE and allowed < full - 0.05
	_high_goal = 1.0 if too_close else 0.0
	# Keep the eye above the road under it.
	var q := PhysicsRayQueryParameters3D.create(out + Vector3.UP * 1.5, out - Vector3.UP * 2.0, WORLD_LAYER)
	q.exclude = _exclude()
	var hit := space.intersect_ray(q)
	if not hit.is_empty() and out.y < float((hit["position"] as Vector3).y) + probe_radius + 0.05:
		out.y = float((hit["position"] as Vector3).y) + probe_radius + 0.05
	return out


func _step_high(delta: float) -> void:
	var r := RigMath.spring(_high, _high_v, _high_goal, _high_goal, 6.0, delta)
	_high = clampf(r.x, 0.0, 1.0)
	_high_v = r.y


## Share of the way from a to b a sphere moves before touching the world or another car.
func _sweep(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3) -> float:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _probe
	q.transform = Transform3D(Basis(), a)
	q.motion = b - a
	q.collision_mask = WORLD_LAYER | CAR_LAYER
	q.exclude = _exclude()
	var res := space.cast_motion(q)
	if res.size() < 2:
		return 1.0
	return clampf(float(res[0]), 0.0, 1.0)


func _exclude() -> Array[RID]:
	var out: Array[RID] = []
	if target is CollisionObject3D:
		out.append((target as CollisionObject3D).get_rid())
	return out


func _space() -> PhysicsDirectSpaceState3D:
	if not is_inside_tree():
		return null
	var w := get_world_3d()
	return w.direct_space_state if w != null else null


func _aspect() -> float:
	if aspect_override > 0.0:
		return aspect_override
	var vp := get_viewport()
	if vp != null:
		var r := vp.get_visible_rect().size
		if r.y > 1.0:
			return r.x / r.y
	return 16.0 / 9.0


# --- Output: chase, scenes, easing out of a scene ------------------------------------------

func _apply_out() -> void:
	var xf := _chase_xf
	var f := _chase_fov
	match scene:
		"hold":
			xf = _hold_xf
			f = _hold_fov
		"wreck":
			var t := clampf(_scene_t / WRECK_SECONDS, 0.0, 1.0)
			var a := _wreck_a0 + deg_to_rad(WRECK_ORBIT) * _wreck_turn * RigMath.ease_by(t, "inout")
			var eye := _wreck_point + RigMath.dir_of(a) * _wreck_r + Vector3.UP * _wreck_h
			var look := _wreck_point + Vector3.UP * 0.6
			var b := Basis.looking_at(look - eye, Vector3.UP)
			var into := RigMath.ease_by(clampf(_scene_t / 0.3, 0.0, 1.0), "out")
			xf = Transform3D(_wreck_from.basis.slerp(b, into), _wreck_from.origin.lerp(eye, into))
		"finish":
			var anchor: Vector3 = _read_target()["anchor"]
			var into := RigMath.ease_by(clampf(_scene_t / 1.2, 0.0, 1.0), "inout")
			var a := _finish_a + deg_to_rad(FINISH_RATE) * _scene_t * into
			var r := lerpf(_finish_r, FINISH_RADIUS, into)
			var h := lerpf(_finish_h, 1.4, into)
			var eye := anchor + RigMath.dir_of(a) * r + Vector3.UP * h
			var space := _space()
			if space != null:
				eye = anchor + Vector3.UP * 0.55 + (eye - anchor - Vector3.UP * 0.55) * _sweep(space, anchor + Vector3.UP * 0.55, eye)
			var b := RigMath.frame_basis(eye, anchor, Vector2(0.0, -0.2), _chase_fov, _aspect())
			xf = Transform3D(_finish_from.basis.slerp(b, into), _finish_from.origin.lerp(eye, into))
	if _exit_left > 0.0 and scene == "":
		var w := RigMath.ease_by(1.0 - _exit_left / _exit_total, "inout")
		xf = Transform3D(_exit_from.basis.slerp(xf.basis, w).orthonormalized(), _exit_from.origin.lerp(xf.origin, w))
		f = lerpf(_exit_fov, f, w)
	global_transform = xf
	fov = f


func _begin_exit(from: Transform3D, from_fov: float, seconds: float) -> void:
	_exit_from = from
	_exit_fov = from_fov
	_exit_total = seconds
	_exit_left = seconds


func _crash_setting() -> String:
	if ResourceLoader.exists(SETTINGS):
		var v: Variant = (load(SETTINGS) as Script).call("get_value", "gp_crash_camera")
		if v != null:
			return str(v)
	return "full"


# --- Impulses and settings ------------------------------------------------------------------

## A sharp shake. Two impulses within 0.06 s (the car's own signal and the bus
## for one hit) count once, the bigger.
func _impulse(trauma: float) -> void:
	if trauma <= 0.0:
		return
	if _impulse_at >= 0.0 and _time - _impulse_at < 0.06:
		if trauma <= _impulse_amount:
			return
		_trauma -= _impulse_amount
	_impulse_at = _time
	_impulse_amount = trauma
	_trauma = clampf(_trauma + trauma, 0.0, 1.0)


func _target_id() -> String:
	if target == null or not is_instance_valid(target):
		return ""
	var v: Variant = target.get("car_id")
	return str(v) if v != null else ""


func _mine(car: String) -> bool:
	var id := _target_id()
	return not id.is_empty() and car == id


func _on_boost(car: String, on: bool) -> void:
	if on and _mine(car):
		boost_kick()


func _on_unleash(car: String, on: bool) -> void:
	if on and _mine(car):
		unleash_kick()


func _on_contact(a: String, b: String, strength: float, _point: Vector3) -> void:
	if _mine(a) or _mine(b):
		shake(strength * 0.7)


func _on_wreck(car: String, point: Vector3, strength: float) -> void:
	if not _mine(car):
		return
	shake(maxf(strength, 8.0))
	if scene != "wreck":
		play_wreck(point, false)


func _on_finished(car: String, _place: int, _time_s: float) -> void:
	if _mine(car):
		play_finish()


func _on_respawned(car: String) -> void:
	if _mine(car):
		if scene == "wreck":
			scene = ""
			scene_finished.emit("wreck")
		snap()


func _on_landed(strength: float) -> void:
	shake(strength * 0.5)


func _on_impacted(strength: float) -> void:
	shake(strength)


func _set_target(value: Node3D) -> void:
	if is_instance_valid(_connected_car):
		for pair: Array in [["landed", _on_landed], ["impacted", _on_impacted], ["boost_started", boost_kick]]:
			if _connected_car.has_signal(pair[0]) and _connected_car.is_connected(pair[0], pair[1]):
				_connected_car.disconnect(pair[0], pair[1])
	_connected_car = null
	target = value
	if value != null:
		for pair: Array in [["landed", _on_landed], ["impacted", _on_impacted], ["boost_started", boost_kick]]:
			if value.has_signal(pair[0]) and not value.is_connected(pair[0], pair[1]):
				value.connect(pair[0], pair[1])
		_connected_car = value
		if scene == "finish":
			scene = ""


## Settings, when the settings slice adds them: cam_shake (percent, 0 to 100),
## cam_fov (degrees added, -5 to +10), cam_view (far, near or bumper),
## cam_reduce_motion; and the launcher's reduce_motion.
func _read_settings() -> void:
	var rm: Variant = Store.shared("reduce_motion")
	reduce_motion = rm == true
	if ResourceLoader.exists(SETTINGS):
		var s := load(SETTINGS) as Script
		var v: Variant = s.call("get_value", "cam_shake")
		if v is int or v is float:
			shake_scale = clampf(float(v) / 100.0, 0.0, 1.0)
		var f: Variant = s.call("get_value", "cam_fov")
		if f is int or f is float:
			fov_offset = clampf(float(f), -5.0, 10.0)
		var r2: Variant = s.call("get_value", "cam_reduce_motion")
		if r2 == true:
			reduce_motion = true
		var cv: Variant = s.call("get_value", "cam_view")
		if cv is String and VIEWS.has(cv) and not split:
			set_view(cv)


func _on_setting(key: String, _value: Variant) -> void:
	if key in ["cam_shake", "cam_fov", "cam_reduce_motion", "cam_view"]:
		_read_settings()


## Look back (C, right stick press) and next view (V, left stick press), added
## at run time when missing and removed when the last chase camera leaves.
static func _add_actions() -> void:
	for spec: Array in [[LOOK_BACK_ACTION, KEY_C, JOY_BUTTON_RIGHT_STICK], [CAMERA_ACTION, KEY_V, JOY_BUTTON_LEFT_STICK]]:
		var action: String = spec[0]
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action, 0.5)
		var k := InputEventKey.new()
		k.physical_keycode = spec[1]
		InputMap.action_add_event(action, k)
		var b := InputEventJoypadButton.new()
		b.button_index = spec[2]
		InputMap.action_add_event(action, b)
		_actions_added.append(action)


static func _remove_actions() -> void:
	for action in _actions_added:
		if InputMap.has_action(action):
			InputMap.erase_action(action)
	_actions_added.clear()
