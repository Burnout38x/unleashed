extends Node
## The pre race sequence: an establishing shot of the place, a low pan along
## the grid to the player's car, and a move onto the player's car that settles
## exactly into the chase camera's starting pose, so the countdown starts from
## there with no cut and no pop. 6 to 9 s the first time on a track in a
## session, about 3 s after that (the last shot alone), and in split screen a
## 2 s establishing shot only (then every view cuts to its chase camera).
## Any input after 0.5 s skips to the end.
##
##   const Intro := preload("res://games/unleashed/camera/intro.gd")
##   var intro: Node = Intro.play(track, cars, player_car, {"camera": chase_camera})
##   await intro.finished
##
## track: the track node (track_api.gd). cars: car nodes or RaceCars (with
## .node), the whole grid, already placed. player_car: the player's car node.
## options:
##   camera      the chase camera (scripts/chase_camera.gd) the sequence drives
##   cameras     every view's chase camera (split screen; implies split)
##   parent      where the sequence node goes (default: the camera's parent)
##   track_id    for tracks/<id>/intro.json and the once per session rule
##   rival       the Rival's car node (the "callout" hook fires as the pan passes it)
##   short       true: the short version; split true: the split screen version
##   cams        trackside cameras to use instead of the track's ([x, y, z, s] each)
##   manual      true: no _process; call advance(delta) (tests and captures)
##
## Signals for sound and the race display:
##   beat(kind, index)        "shot" as each shot starts (cuts land on it),
##                            "settle" when the camera is at the chase pose
##   shot_changed(index, shot_name)
##   callout(car, label)      the pan passes the Rival: a nameplate hook
##   finished(skipped)        the camera is back with the chase camera
## plan() gives [{name, start, dur}] before it plays, for music cued to the cuts.

signal beat(kind: String, index: int)
signal shot_changed(index: int, shot_name: String)
signal callout(car: Node3D, label: String)
signal finished(skipped: bool)

const Shots := preload("res://games/unleashed/camera/shots.gd")
const TRACKS_DIR := "res://games/unleashed/tracks/"
## Input before this many seconds is ignored; after it any press skips.
const SKIP_AFTER := 0.5

## Tracks already introduced this session (the next time plays the short version).
static var _seen := {}

var track: Node3D
var cars: Array = []
var player: Node3D
var options := {}
var cameras: Array = []
var shots: Array = []
var elapsed := 0.0
var playing := false
var skipped := false
var short := false
var split := false

var _index := -1
var _built := false
var _wait_frames := 2
var _called := false


## Starts the sequence and returns its node (in the tree, playing).
static func play(p_track: Node3D, p_cars: Array, p_player: Node3D, p_options: Dictionary = {}) -> Node:
	var intro: Node = (load("res://games/unleashed/camera/intro.gd") as Script).new()
	intro.name = "Intro"
	intro.call("setup", p_track, p_cars, p_player, p_options)
	var parent: Node = p_options.get("parent", null)
	if parent == null:
		var cams: Array = intro.get("cameras")
		parent = (cams[0] as Node).get_parent() if not cams.is_empty() else p_track.get_parent()
	parent.add_child(intro)
	return intro


## Forgets which tracks were introduced (a new session, and tests).
static func reset_session() -> void:
	_seen.clear()


func setup(p_track: Node3D, p_cars: Array, p_player: Node3D, p_options: Dictionary) -> void:
	track = p_track
	cars = p_cars
	player = p_player
	options = p_options
	cameras = p_options.get("cameras", [])
	if cameras.is_empty() and p_options.get("camera") != null:
		cameras = [p_options["camera"]]
	split = bool(p_options.get("split", cameras.size() > 1))
	var id := track_id()
	short = bool(p_options.get("short", _seen.has(id)))
	_seen[id] = true


func track_id() -> String:
	if options.has("track_id"):
		return str(options["track_id"])
	var v: Variant = track.get("track_id") if track != null else null
	return str(v) if v != null and not str(v).is_empty() else "grey"


func _ready() -> void:
	# Stops with the pause menu even under a race that always processes.
	process_mode = Node.PROCESS_MODE_PAUSABLE
	set_process(not bool(options.get("manual", false)))
	playing = true
	# Hold the first frame of a first plan at once, so the chase view never shows.
	_build(null)
	_hold(0.0)


func _process(delta: float) -> void:
	advance(delta)


## Moves the sequence on by delta seconds (real time).
func advance(delta: float) -> void:
	if not playing:
		return
	if not _built:
		# The world's collision is ready a physics frame after it enters the tree:
		# check the shots then, holding the first frame meanwhile.
		_wait_frames -= 1
		if _wait_frames > 0:
			return
		_build(_space())
		_built = true
		_index = -1
	elapsed += delta
	_hold(elapsed)


## Every shot's name, start and length (s).
func plan() -> Array:
	var out: Array = []
	var t := 0.0
	for s: Dictionary in shots:
		out.append({"name": s["name"], "start": t, "dur": float(s["dur"])})
		t += float(s["dur"])
	return out


func total() -> float:
	var t := 0.0
	for s: Dictionary in shots:
		t += float(s["dur"])
	return t


## Ends it now: the camera goes to the chase pose. Refused before SKIP_AFTER.
func skip() -> bool:
	if not playing or elapsed < SKIP_AFTER:
		return false
	skipped = true
	_finish()
	return true


func _input(event: InputEvent) -> void:
	if not playing:
		return
	var press: bool = (event is InputEventKey and event.pressed and not event.echo) \
			or (event is InputEventJoypadButton and event.pressed) \
			or (event is InputEventMouseButton and event.pressed) \
			or (event is InputEventScreenTouch and event.pressed) \
			or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.6)
	if press and skip():
		get_viewport().set_input_as_handled()


func _space() -> PhysicsDirectSpaceState3D:
	if track == null or not track.is_inside_tree():
		return null
	return track.get_world_3d().direct_space_state


func _build(space: PhysicsDirectSpaceState3D) -> void:
	var cam: Node = cameras[0] if not cameras.is_empty() else null
	var start := {"transform": Transform3D(), "fov": 55.0}
	if cam != null:
		start = cam.call("start_pose")
	var opts := {"short": short, "split": split, "override": _override()}
	if options.has("cams"):
		opts["cams"] = options["cams"]
	shots = Shots.build(track, cars, player, start["transform"], float(start["fov"]), space, opts)


func _override() -> Dictionary:
	var path := TRACKS_DIR + track_id() + "/intro.json"
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


## Puts every camera at the sequence's pose for time t.
func _hold(t: float) -> void:
	if shots.is_empty():
		_finish()
		return
	var start := 0.0
	var i := 0
	while i < shots.size() - 1 and t >= start + float(shots[i]["dur"]):
		start += float(shots[i]["dur"])
		i += 1
	var shot: Dictionary = shots[i]
	var dur := float(shot["dur"])
	if _built and i != _index:
		_index = i
		shot_changed.emit(i, str(shot["name"]))
		beat.emit("shot", i)
	var u := clampf((t - start) / maxf(dur, 0.001), 0.0, 1.0)
	var pose: Dictionary = Shots.pose_at(shot, u, t)
	for c: Node in cameras:
		if is_instance_valid(c):
			c.call("hold_pose", pose["transform"], float(pose["fov"]))
	if _built and not _called and str(shot["name"]) == "grid" and options.get("rival") is Node3D:
		var rival: Node3D = options["rival"]
		var eye: Vector3 = (pose["transform"] as Transform3D).origin
		if eye.distance_to(rival.global_position) < 6.0:
			_called = true
			callout.emit(rival, str(rival.get("car_id")) if rival.get("car_id") != null else rival.name)
	if _built and t >= total():
		_finish()


func _finish() -> void:
	if not playing:
		return
	playing = false
	for c: Node in cameras:
		if is_instance_valid(c):
			# The last frame is the chase camera's own resting pose: no cut, no pop.
			c.call("snap")
			c.call("release_hold")
	beat.emit("settle", shots.size())
	finished.emit(skipped)
	queue_free()
