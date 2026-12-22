extends Control
## The rival's signature car on the showroom stage (garage/garage_stage.gd, used as it is): large, on a
## dark lit floor, in the rival's own colour, with a slow camera move. Still when reduced motion is on.
## It frees its stage with itself; release() frees it early (the page changed).
##   var s = RivalStage.new(); s.setup(car_id, level, Color, reduced); parent.add_child(s)
##   s.advance(dt)   moves the camera (the screen calls it each frame)

const Stage := preload("res://games/unleashed/garage/garage_stage.gd")

## Camera start and end: a distance, a pitch, a yaw.
const DIST_FROM := 10.6
const DIST_TO := 8.4
const PITCH_FROM := 0.1
const PITCH_TO := 0.24
const YAW_START := 2.2
const MOVE_SECONDS := 6.0

var stage: Control
var car_id := ""
var reduced := false
var clock := 0.0
var _colour := Color(0, 0, 0, 0)
var _level := "common"


func setup(p_car: String, p_level: String, colour: Color, p_reduced: bool) -> void:
	car_id = p_car
	_level = p_level
	_colour = colour
	reduced = p_reduced


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage = Stage.new()
	stage.name = "Stage"
	stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(stage)
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.focus_mode = Control.FOCUS_NONE
	stage.yaw = YAW_START
	stage.pitch = PITCH_FROM if not reduced else PITCH_TO
	stage.dist = DIST_FROM if not reduced else DIST_TO
	stage.set("_target_dist", stage.dist)
	stage.set_spin(not reduced)
	stage.set_paint(_colour)
	stage.show_car(car_id, _level, false)
	stage.set_paint(_colour)


## True when the car has its own look file (cars/<id>.json); false means the stage shows the stand in.
static func has_look(car: String) -> bool:
	return FileAccess.file_exists("res://games/unleashed/cars/%s.json" % car)


func advance(dt: float) -> void:
	if reduced or stage == null or not is_instance_valid(stage):
		return
	clock += dt
	var k := smoothstep(0.0, 1.0, clampf(clock / MOVE_SECONDS, 0.0, 1.0))
	stage.pitch = lerpf(PITCH_FROM, PITCH_TO, k)
	stage.set("_target_dist", lerpf(DIST_FROM, DIST_TO, k))


func _process(delta: float) -> void:
	advance(delta)


## Frees the stage and its viewport now.
func release() -> void:
	set_process(false)
	if stage != null and is_instance_valid(stage):
		remove_child(stage)
		stage.queue_free()
	stage = null
