extends Node
## Runs Auto resolution in a scene: add it as a child of the race (or the
## preview) after the profile is applied, with
##   var d := AutoDriver.new(); d.setup(profile, get_viewport()); add_child(d)
## It feeds render/auto_resolution.gd the wall clock frame time and the GPU's
## own time for the viewport, and applies each new scale through
## render_profile.gd (scale, upscaler, mip bias and sharpening together).
## current_percent() is what the settings screen shows next to "Auto".

const AutoResolution := preload("res://games/unleashed/render/auto_resolution.gd")
const RenderProfile := preload("res://games/unleashed/render/render_profile.gd")

## the scale Auto holds now, for the settings screen (100 when Auto is off)
static var shown_percent := 100

var auto: RefCounted
var profile := {}
var _vp: Viewport
var _skip := 30


static func current_percent() -> int:
	return shown_percent


func setup(p: Dictionary, vp: Viewport) -> void:
	profile = p
	_vp = vp
	var v: Dictionary = p["viewport"]
	auto = AutoResolution.new(float(v["scale"]), float(v["scale_floor"]), float(p["budget"]["frame_ms"]))
	shown_percent = auto.percent()
	name = "AutoResolution"
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	if _vp != null:
		RenderingServer.viewport_set_measure_render_time(_vp.get_viewport_rid(), true)


func _exit_tree() -> void:
	if _vp != null and is_instance_valid(_vp):
		RenderingServer.viewport_set_measure_render_time(_vp.get_viewport_rid(), false)


func _process(delta: float) -> void:
	if auto == null or _vp == null or not bool(profile["viewport"].get("auto", true)):
		return
	# the first frames after loading are not the game's real pace
	if _skip > 0:
		_skip -= 1
		return
	var gpu := RenderingServer.viewport_get_measured_render_time_gpu(_vp.get_viewport_rid())
	if auto.feed(delta * 1000.0, delta, gpu):
		RenderProfile.set_scale(profile, _vp, auto.scale)
	shown_percent = auto.percent()
