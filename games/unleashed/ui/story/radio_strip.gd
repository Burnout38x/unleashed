extends CanvasLayer
## The story's radio during a race (DESIGN.md 5A): one short line at a time
## beside the speaker's mark, top centre under the pause button. A line
## waits while the player's car is braking hard and is dropped if it waited
## too long. Added to the race by story/story.gd when a story race starts.

const Look := preload("res://games/unleashed/ui/story/story_look.gd")
const Style := preload("res://games/unleashed/style/style.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const Motion := preload("res://games/unleashed/style/motion.gd")
const UiScale := preload("res://games/unleashed/race/ui_scale.gd")

## Seconds a line stays up, and the longest it may wait for the brakes.
const HOLD := 3.5
const MAX_WAIT := 4.0
## Slowing faster than this (m/s each second) counts as hard braking.
const HARD_BRAKE := 9.0
## Widest the line may be, its distance from the top, and the room the mark
## and the card's padding take beside the words (dp).
const WIDTH := 340.0
const TOP := 84.0
const TEXT_INSET := 104.0

var story: RefCounted
var run: RefCounted
var _queue: Array = []
var _box: Control
var _panel: PanelContainer
var _left := 0.0
var _last_speed := -1.0
var _braking := false


func _ready() -> void:
	layer = 6
	process_mode = Node.PROCESS_MODE_ALWAYS
	_box = Control.new()
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.theme = Style.theme()
	add_child(_box)
	if story != null:
		story.connect("radio_line", _on_line)
	get_viewport().size_changed.connect(_arrange)
	_arrange()


func _exit_tree() -> void:
	if story != null and story.is_connected("radio_line", _on_line):
		story.disconnect("radio_line", _on_line)


func _arrange() -> void:
	var vp := get_viewport()
	var s := UiScale.scale_for(vp)
	var size := vp.get_visible_rect().size / s
	_box.scale = Vector2(s, s)
	_box.size = size
	if _panel != null:
		_place_panel(size)


## Top centre, under the pause button, clear of the race display on both sides.
func _place_panel(size_dp: Vector2) -> void:
	var w := _width(size_dp)
	for l: Node in _panel.find_children("*", "Label", true, false):
		if (l as Label).autowrap_mode != TextServer.AUTOWRAP_OFF:
			(l as Label).custom_minimum_size.x = w - TEXT_INSET
	_panel.custom_minimum_size = Vector2(w, 0)
	_panel.reset_size()
	_panel.position = Vector2(roundf((size_dp.x - w) * 0.5), TOP)


func _width(size_dp: Vector2) -> float:
	return minf(WIDTH, maxf(size_dp.x * 0.4, size_dp.x - 2.0 * T.SAFE_PHONE if size_dp.x < 500.0 else 0.0))


func _on_line(speaker: String, speaker_name: String, text: String) -> void:
	_queue.append({"line": [speaker, speaker_name, text], "age": 0.0})


func _process(delta: float) -> void:
	if run != null:
		run.call("poll")
	_watch_brakes(delta)
	if _panel != null:
		# Wrapped words settle their height a frame late: keep the card tight to them.
		_panel.size = Vector2(_panel.size.x, _panel.get_combined_minimum_size().y)
		_left -= delta
		if _left <= 0.0:
			var gone := _panel
			_panel = null
			Motion.leave(gone, T.BASE, true)
		return
	for q: Dictionary in _queue:
		q["age"] = float(q["age"]) + delta
	_queue = _queue.filter(func(q: Dictionary) -> bool: return float(q["age"]) <= MAX_WAIT)
	if _queue.is_empty() or _braking:
		return
	var next: Dictionary = _queue.pop_front()
	show_line(next["line"])


## Puts one line up now (tests and captures call it too).
func show_line(line: Array) -> void:
	if _panel != null:
		_panel.queue_free()
	var c: Array = Look.card(T.S2, true)
	_panel = c[0]
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	(c[1] as Control).add_child(Look.radio_line(line))
	_box.add_child(_panel)
	_place_panel(_box.size)
	_left = HOLD
	Motion.enter(_panel, T.S2, T.SCREEN)


func _watch_brakes(delta: float) -> void:
	_braking = false
	if run == null or delta <= 0.0:
		return
	var manager: Variant = run.get("manager")
	if manager == null or not is_instance_valid(manager):
		return
	var me: Variant = (manager as Object).get("player")
	if me == null:
		return
	var node: Variant = (me as Object).get("node")
	if not node is Node3D or not is_instance_valid(node):
		return
	var v := 0.0
	if node is RigidBody3D:
		v = (node as RigidBody3D).linear_velocity.length()
	else:
		v = float((me as Object).get("rate"))
	if _last_speed >= 0.0:
		_braking = (_last_speed - v) / delta > HARD_BRAKE
	_last_speed = v
