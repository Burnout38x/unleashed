extends ReflectionProbe
## A reflection probe that rides with the camera car, so its paint and glass
## mirror the place around it (the stands, walls, the low sky and horizon)
## instead of only the sky. Made by place.gd's make_car_probe(tier); the race
## code adds it as a child of the player's car:
##     car.add_child(load("res://games/unleashed/tracks/saltline/place.gd").make_car_probe(tier))
##
## It captures the place only (place.gd puts the place on PLACE_LAYER and the
## driving surface on SURFACE_LAYER), never the cars, so a car does not see
## its own body as a dark blob. It is redrawn when the car has moved
## `refresh_metres` since the last capture (and at least every
## `refresh_frames` frames on Ultra), one capture at a time: between captures
## it is a still probe that costs nothing to draw.

## metres the car may move before the probe is captured again
@export var refresh_metres := 20.0
## Ultra: also every this many frames (0 = only by distance)
@export var refresh_frames := 0
var _last := Vector3(INF, INF, INF)
var _frames := 0
var _hold := 0


func _ready() -> void:
	top_level = true
	update_mode = ReflectionProbe.UPDATE_ONCE
	_follow()


func _process(_delta: float) -> void:
	_follow()
	_frames += 1
	if _hold > 0:
		_hold -= 1
		if _hold == 0:
			update_mode = ReflectionProbe.UPDATE_ONCE
		return
	var moved := global_position.distance_to(_last) >= refresh_metres
	if moved or (refresh_frames > 0 and _frames >= refresh_frames):
		_last = global_position
		_frames = 0
		# one frame on "always" redraws all six faces, then it holds still
		update_mode = ReflectionProbe.UPDATE_ALWAYS
		_hold = 1


func _follow() -> void:
	var p := get_parent() as Node3D
	if p != null:
		global_position = p.global_position + Vector3(0.0, 1.0, 0.0)
