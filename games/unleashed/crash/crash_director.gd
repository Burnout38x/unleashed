extends Node
## Crash scenes (S7, DESIGN.md section 8): the wreck replay, the takedown
## inset and the photo finish. One per race (race.gd adds it; crash/WIRING.md).
##
##   Wreck (the player's car): the world runs at WRECK_SCALE for WRECK_SECONDS
##     of real time while a crash camera orbits ORBIT_DEG around the impact,
##     drifting in; it plays during the reset, so it costs no race time.
##   Takedown by the player: a picture in picture inset (INSET_SHARE of the
##     screen width, INSET_SECONDS, real speed, a second camera on the wrecked
##     car) while the player keeps full control. At most one every
##     INSET_EVERY seconds, none in the last INSET_QUIET seconds of the race
##     (kept in deferred_takedowns for the results replay). Medium tier and
##     up; Low, and the rate limit, show a short "Takedown" banner instead.
##   Photo finish: the player and another car cross within PHOTO_GAP: the
##     world runs at PHOTO_SCALE for PHOTO_SECONDS after the line.
## The wreck, with the race recorder (recorder/recorder.gd: config "recorder",
## else the parent's "Recorder" node): the second before the impact replayed
## from a trackside camera at half speed while the live world is held, the
## damage hidden until the impact frame, then the hit at WRECK_SCALE, then
## back to the race. Without a recorder: the orbit above. Reduce motion: a
## plain cut to the trackside camera at real speed. None in split screen
## (config "split"). Scales multiply the race's own time scale and it is put
## back exactly (scene_active() is true meanwhile).
## Any press (key, button, touch, click, a stick pushed past half) skips the
## wreck and the photo finish; the inset never takes control, so it is not
## skipped by driving. The time scale goes back to 1 when a scene ends, when
## it is skipped, on pause (scenes end) and when this node leaves the tree.
## Reduce motion (the launcher's switch or the game's setting): no slow
## motion and no moving camera; the takedown shows the banner and the photo
## finish shows its words only. Setting gp_crash_camera: "full", "inset"
## (inset only: no wreck camera, no slow motion) or "off" (banners only).
##
## Config (all optional): player ("player"), tier, crash_camera, reduce_motion,
## time_left (Callable -> seconds left in the race, or INF), find_car (Callable
## id -> Node3D), camera (the view's Camera3D: a chase camera with
## play_wreck/stop_scene, scripts/chase_camera.gd, flies the wreck orbit itself;
## any other camera gets a crash camera beside it in its viewport).
## The bus drives it: wreck, takedown, finished.

const Events := preload("res://games/unleashed/core/events.gd")
const Store := preload("res://games/unleashed/scripts/settings_store.gd")
const SETTINGS := "res://games/unleashed/settings/settings.gd"
const GLASS := "res://games/unleashed/ui/hud/glass.gd"
const CARS_GROUP := "unleashed_cars"

const WRECK_SCALE := 0.3
const WRECK_SECONDS := 1.5
const ORBIT_DEG := 40.0
const INSET_SHARE := 0.30
const INSET_SECONDS := 1.5
const INSET_EVERY := 8.0
const INSET_QUIET := 15.0
const PHOTO_GAP := 0.3
const PHOTO_SCALE := 0.25
const PHOTO_SECONDS := 0.8
const BANNER_SECONDS := 1.5
## The replay (needs the race recorder, recorder/recorder.gd): the last
## REPLAY_BACK seconds before the impact at REPLAY_SPEED from a trackside camera
## while the live world is held at REPLAY_HOLD, then the hit itself at
## WRECK_SCALE for HIT_SECONDS of real time, then back to the race.
const REPLAY_BACK := 1.0
const REPLAY_SPEED := 0.5
const REPLAY_HOLD := 0.02
const HIT_SECONDS := 1.3
## Reduce motion: a plain cut to the trackside camera at real speed.
const CUT_SECONDS := 1.2
## Cars further than this from the impact are not replayed.
const REPLAY_RADIUS := 90.0
const TRACKSIDE := 8.0

signal scene_started(name: String)
signal scene_finished(name: String, skipped: bool)

var config := {}
var scene := ""
var inset_on := false
var deferred_takedowns: Array = []
var stats := {"wreck": 0, "photo": 0, "inset": 0, "banner": 0, "skipped": 0, "replay": 0, "cut": 0}
## CPU spent driving replays (microseconds, summed) and frames driven (measure).
var replay_usec := 0
var replay_frames := 0
var _base_scale := 1.0
var _replay: Array = []        # [{body: Node3D, local: Transform3D, frames: Array, damage: Node}]
var _replay_len := 0.0
var _fx_hidden: Array = []
var _held_cam: Camera3D        # a view camera held still and driven by the replay
var _held_state := {}
var _track_pos := Vector3.ZERO
var _player_body: Node3D

var _t := 0.0                  # real seconds into the scene
var _len := 0.0
var _inset_t := 0.0
var _clock := 0.0              # real seconds since ready
var _last_inset := -1000.0
var _last_tick := 0
var _cam: Camera3D
var _prev_cam: Camera3D
var _rig: Node                 # the chase camera flying the orbit, when there is one
var _point := Vector3.ZERO
var _a0 := 0.0
var _turn := 1.0
var _radius := 6.5
var _height := 2.0
var _finishes: Array = []      # [[car, time]]
var _layer: CanvasLayer
var _inset_root: Control
var _inset_vp: SubViewport
var _inset_cam: Camera3D
var _victim: Node3D
var _banner: Label
var _banner_t := 0.0


func _init(cfg: Dictionary = {}) -> void:
	config = cfg
	name = "CrashDirector"
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	_last_tick = Time.get_ticks_usec()
	var bus := Events.bus()
	bus.wreck.connect(_on_wreck)
	bus.takedown.connect(_on_takedown)
	bus.finished.connect(_on_finished)
	_layer = CanvasLayer.new()
	_layer.name = "CrashLayer"
	_layer.layer = 40
	add_child(_layer)


func _exit_tree() -> void:
	_end_scene(false, true)
	_close_inset()
	if _cam != null and is_instance_valid(_cam) and _cam.get_parent() != self:
		_cam.queue_free()
	var bus := Events.bus()
	for pair: Array in [[bus.wreck, _on_wreck], [bus.takedown, _on_takedown], [bus.finished, _on_finished]]:
		if (pair[0] as Signal).is_connected(pair[1]):
			(pair[0] as Signal).disconnect(pair[1])


func player_id() -> String:
	return str(config.get("player", "player"))


func tier() -> String:
	return str(config.get("tier", Store.shared_tier()))


func crash_mode() -> String:
	if config.has("crash_camera"):
		return str(config["crash_camera"])
	if ResourceLoader.exists(SETTINGS):
		var v: Variant = (load(SETTINGS) as Script).call("get_value", "gp_crash_camera")
		if v != null and str(v) in ["full", "inset", "off"]:
			return str(v)
	return "full"


func reduce_motion() -> bool:
	if config.has("reduce_motion"):
		return bool(config["reduce_motion"])
	if ResourceLoader.exists(GLASS):
		return bool((load(GLASS) as Script).call("reduce_motion"))
	return false


## The viewport the race is seen in (the view camera's, else this node's).
func _view_port() -> Viewport:
	var view: Variant = config.get("camera", null)
	if view is Node and is_instance_valid(view) and (view as Node).is_inside_tree():
		return (view as Node).get_viewport()
	return get_viewport()


func _time_left() -> float:
	var f: Variant = config.get("time_left", null)
	if f is Callable and (f as Callable).is_valid():
		return float((f as Callable).call())
	return INF


func _find_car(id: String) -> Node3D:
	var f: Variant = config.get("find_car", null)
	if f is Callable and (f as Callable).is_valid():
		return (f as Callable).call(id) as Node3D
	if not is_inside_tree():
		return null
	for n: Node in get_tree().get_nodes_in_group(CARS_GROUP):
		var cid: Variant = n.get("car_id")
		if (cid != null and str(cid) == id) or String(n.name) == id:
			return n as Node3D
	return null


# --- bus -----------------------------------------------------------------

func _on_wreck(car: String, point: Vector3, _strength: float) -> void:
	if car == player_id():
		play_wreck(point)


func _on_takedown(attacker: String, victim: String, _cause: String) -> void:
	if attacker == player_id():
		play_takedown(victim)


func _on_finished(car: String, _place: int, time: float) -> void:
	for f: Array in _finishes:
		var other := str(f[0])
		if (other == player_id() or car == player_id()) and other != car and absf(float(f[1]) - time) < PHOTO_GAP:
			_finishes.append([car, time])
			play_photo_finish()
			return
	_finishes.append([car, time])


# --- scenes --------------------------------------------------------------

## The wreck replay at a world point. Returns {played, time_scale, seconds}.
func play_wreck(point: Vector3) -> Dictionary:
	if crash_mode() != "full" or bool(config.get("split", false)) or not is_inside_tree():
		return {"played": false, "time_scale": 1.0, "seconds": 0.0}
	if scene in ["wreck", "replay", "cut"] and _t < 0.2:
		return {"played": true, "time_scale": Engine.time_scale, "seconds": _len - _t}
	_end_scene(false, true)
	_point = point
	if reduce_motion():
		_place_trackside(point, _approach(point))
		_start("cut", CUT_SECONDS, 1.0)
		return {"played": true, "time_scale": 1.0, "seconds": CUT_SECONDS}
	if _start_replay(point):
		return {"played": true, "time_scale": REPLAY_HOLD, "seconds": _replay_len / REPLAY_SPEED + HIT_SECONDS}
	var view: Variant = config.get("camera", null)
	if view is Node and is_instance_valid(view) and (view as Node).has_method("play_wreck"):
		_rig = view
		_rig.call("play_wreck", point, true)
		_start("wreck", WRECK_SECONDS, WRECK_SCALE)
		return {"played": true, "time_scale": WRECK_SCALE, "seconds": WRECK_SECONDS}
	_prev_cam = (view as Camera3D) if view is Camera3D else _view_port().get_camera_3d()
	var from := _prev_cam.global_position if _prev_cam != null else point + Vector3(0, 2, 6)
	var flat := from - point
	flat.y = 0.0
	if flat.length() < 0.5:
		flat = Vector3(0, 0, 6)
	_radius = clampf(flat.length(), 5.0, 8.5)
	_height = clampf(from.y - point.y, 1.2, 3.2)
	_a0 = atan2(flat.x, flat.z)
	_turn = 1.0 if int(point.x * 10.0) % 2 == 0 else -1.0
	if _cam == null:
		_cam = Camera3D.new()
		_cam.name = "CrashCam"
		if _prev_cam != null and _prev_cam.get_parent() != null:
			_prev_cam.get_parent().add_child(_cam)
		else:
			add_child(_cam)
	if _prev_cam != null:
		_cam.fov = _prev_cam.fov
		_cam.near = _prev_cam.near
		_cam.far = _prev_cam.far
		_cam.environment = _prev_cam.environment
		_cam.attributes = _prev_cam.attributes
	_place_orbit(0.0)
	_cam.make_current()
	_start("wreck", WRECK_SECONDS, WRECK_SCALE)
	return {"played": true, "time_scale": WRECK_SCALE, "seconds": WRECK_SECONDS}


func play_photo_finish() -> bool:
	if not is_inside_tree():
		return false
	_show_banner("Photo finish")
	if reduce_motion() or crash_mode() == "off":
		return false
	_end_scene(false, true)
	_start("photo", PHOTO_SECONDS, PHOTO_SCALE)
	return true


## The takedown inset on a victim car; returns "inset", "banner" or "deferred".
func play_takedown(victim_id: String) -> String:
	if _time_left() < INSET_QUIET:
		deferred_takedowns.append(victim_id)
		return "deferred"
	var victim := _find_car(victim_id)
	var low := tier() == "low"
	if low or reduce_motion() or crash_mode() == "off" or inset_on or _clock - _last_inset < INSET_EVERY or victim == null:
		_show_banner("Takedown")
		return "banner"
	_last_inset = _clock
	_open_inset(victim)
	return "inset"


## True while a wreck, replay, cut or photo finish scene plays (race.gd's slow_motion_on reads it).
func scene_active() -> bool:
	return not scene.is_empty()


func _start(n: String, seconds: float, scale: float) -> void:
	# scales are taken from the time scale the race runs at (1 in the game; tests speed it up)
	if scene.is_empty():
		_base_scale = Engine.time_scale
	scene = n
	_t = 0.0
	_len = seconds
	Engine.time_scale = _base_scale * scale
	stats[n] = int(stats.get(n, 0)) + 1
	scene_started.emit(n)


## Skips the scene now playing (any press).
func skip() -> void:
	if scene.is_empty():
		return
	stats["skipped"] = int(stats["skipped"]) + 1
	_end_scene(true)


func _end_scene(skipped: bool, quiet: bool = false) -> void:
	if scene.is_empty():
		return
	var was := scene
	scene = ""
	Engine.time_scale = _base_scale
	_finish_replay()
	_release_camera()
	if was == "wreck" and _rig != null:
		if is_instance_valid(_rig) and _rig.has_method("stop_scene"):
			_rig.call("stop_scene")
		_rig = null
	elif was in ["wreck", "replay", "hit", "cut"] and _cam != null:
		if _prev_cam != null and is_instance_valid(_prev_cam) and _prev_cam.is_inside_tree():
			_prev_cam.make_current()
		else:
			_cam.clear_current(true)
		_prev_cam = null
	if not quiet or skipped:
		scene_finished.emit(was, skipped)
	else:
		scene_finished.emit(was, false)


func _input(event: InputEvent) -> void:
	if scene.is_empty():
		return
	var press := false
	if event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton or event is InputEventScreenTouch:
		press = event.is_pressed() and not event.is_echo()
	elif event is InputEventJoypadMotion:
		press = absf((event as InputEventJoypadMotion).axis_value) > 0.5
	if press:
		skip()


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var real := clampf(float(now - _last_tick) / 1000000.0, 0.0, 0.1)
	_last_tick = now
	advance(real)


## Moves the scenes on by real seconds (the frame's real time; tests call it).
func advance(real: float) -> void:
	_clock += real
	if not scene.is_empty():
		if get_tree() != null and get_tree().paused:
			_end_scene(false)
		else:
			_t += real
			if scene == "replay":
				_drive_replay()
			elif scene in ["hit", "cut"]:
				_aim_trackside()
			elif scene == "wreck":
				_place_orbit(clampf(_t / _len, 0.0, 1.0))
			if scene == "replay" and _t >= _len:
				_replay_to_hit()
			elif _t >= _len:
				_end_scene(false)
	if inset_on:
		_inset_t += real
		_follow_victim()
		if _inset_root != null:
			var fade := clampf(minf(_inset_t, INSET_SECONDS - _inset_t) / 0.15, 0.0, 1.0)
			_inset_root.modulate.a = fade
		if _inset_t >= INSET_SECONDS:
			_close_inset()
	if _banner != null:
		_banner_t += real
		_banner.modulate.a = clampf(minf(_banner_t, BANNER_SECONDS - _banner_t) / 0.2, 0.0, 1.0)
		if _banner_t >= BANNER_SECONDS:
			_banner.queue_free()
			_banner = null


## The crash camera at a share of its orbit: ORBIT_DEG round the impact,
## easing in and out, moving in a little and down toward the car.
func _place_orbit(k: float) -> void:
	if _cam == null:
		return
	var e := k * k * (3.0 - 2.0 * k)
	var a := _a0 + deg_to_rad(ORBIT_DEG) * e * _turn
	var r := lerpf(_radius, _radius * 0.82, e)
	var h := lerpf(_height, _height * 0.75, e)
	var pos := _point + Vector3(sin(a) * r, h, cos(a) * r)
	_cam.global_position = pos
	_cam.look_at(_point + Vector3(0, 0.45, 0), Vector3.UP)


# --- the replay -------------------------------------------------------------

func _recorder() -> Node:
	var r: Variant = config.get("recorder", null)
	if r is Node and is_instance_valid(r):
		return r
	var p := get_parent()
	if p != null:
		var n := p.get_node_or_null("Recorder")
		if n != null and n.has_method("mark_impact"):
			return n
	return null


## Starts the replay from the recorder's ring; false when there is too little recorded.
func _start_replay(point: Vector3) -> bool:
	var rec := _recorder()
	if rec == null:
		return false
	rec.call("mark_impact", player_id())
	var imp: Dictionary = rec.call("last_impact")
	var cars: Dictionary = (imp.get("window", {}) as Dictionary).get("cars", {})
	var hz := float((imp.get("window", {}) as Dictionary).get("hz", 30))
	var mine: Array = cars.get(player_id(), [])
	if mine.size() < 6:
		return false
	_replay = []
	for id: String in cars:
		var node := _find_car(id)
		var frames: Array = cars[id]
		if node == null or frames.size() < 2:
			continue
		if (frames.back()["transform"] as Transform3D).origin.distance_to(point) > REPLAY_RADIUS:
			continue
		var body := node.get_node_or_null("Body") as Node3D
		if body == null:
			continue
		var dmg := node.get_node_or_null("Damage")
		if dmg != null and dmg.has_method("replay_hide"):
			dmg.call("replay_hide")
		_replay.append({"body": body, "local": body.transform, "frames": frames, "hz": hz, "damage": dmg})
		if id == player_id():
			_player_body = body
	_replay_len = minf(REPLAY_BACK, float(mine.size() - 1) / hz)
	# the impact's sparks, smoke and pieces wait for the impact frame
	_fx_hidden = []
	for n: Node in get_tree().get_nodes_in_group("crash_fx"):
		if n is Node3D and (n as Node3D).visible:
			(n as Node3D).visible = false
			_fx_hidden.append(n)
	var start: Transform3D = _frame_back(mine, hz, _replay_len)["transform"]
	_place_trackside(point, (point - start.origin))
	_start("replay", _replay_len / REPLAY_SPEED, REPLAY_HOLD)
	_drive_replay()
	return true


## A recorded frame seconds_back before the newest (interpolated).
static func _frame_back(frames: Array, hz: float, seconds_back: float) -> Dictionary:
	var f := clampf(seconds_back * hz, 0.0, float(frames.size() - 1))
	var i := int(floor(f))
	var a: Dictionary = frames[frames.size() - 1 - i]
	var b: Dictionary = frames[maxi(frames.size() - 2 - i, 0)]
	var k := f - float(i)
	return {"transform": (a["transform"] as Transform3D).interpolate_with(b["transform"], k), "speed": lerpf(float(a.get("speed", 0.0)), float(b.get("speed", 0.0)), k)}


func _drive_replay() -> void:
	var t0 := Time.get_ticks_usec()
	var back := maxf(0.0, _replay_len - _t * REPLAY_SPEED)
	for r: Dictionary in _replay:
		var body := r["body"] as Node3D
		if not is_instance_valid(body):
			continue
		var f := _frame_back(r["frames"], float(r["hz"]), back)
		body.global_transform = (f["transform"] as Transform3D) * (r["local"] as Transform3D)
	_aim_trackside()
	replay_usec += Time.get_ticks_usec() - t0
	replay_frames += 1


## The impact frame: the cars go back to their bodies, the damage and the effects appear, the hit plays slowly.
func _replay_to_hit() -> void:
	_finish_replay()
	scene = "hit"
	_t = 0.0
	_len = HIT_SECONDS
	Engine.time_scale = _base_scale * WRECK_SCALE


func _finish_replay() -> void:
	for r: Dictionary in _replay:
		var body := r["body"] as Node3D
		if is_instance_valid(body):
			body.transform = r["local"]
		var dmg: Variant = r["damage"]
		if dmg != null and is_instance_valid(dmg) and (dmg as Node).has_method("replay_show"):
			(dmg as Node).call("replay_show")
	_replay = []
	for n: Variant in _fx_hidden:
		if is_instance_valid(n):
			(n as Node3D).visible = true
	_fx_hidden = []


## Which way the player was going into the impact (world, flat).
func _approach(point: Vector3) -> Vector3:
	var car := _find_car(player_id())
	if car != null:
		var f := -car.global_transform.basis.z
		f.y = 0.0
		if f.length() > 0.1:
			return f
	return Vector3.FORWARD


## The trackside camera: beside the approach, a little behind the impact, at
## head height, on the side of the road (toward the centre line when the track
## is known), panning to follow the car.
func _place_trackside(point: Vector3, approach: Vector3) -> void:
	var cam := _take_camera()
	if cam == null:
		return
	var d := Vector3(approach.x, 0.0, approach.z)
	d = d.normalized() if d.length() > 0.1 else Vector3.FORWARD
	var side := d.cross(Vector3.UP).normalized()
	var track: Variant = config.get("track", null)
	if track is Node and is_instance_valid(track) and (track as Node).has_method("nearest_s"):
		var sn := float((track as Node).call("nearest_s", point, -1.0))
		var centre: Vector3 = (track as Node).call("point_at", sn)
		var to_c := centre - point
		to_c.y = 0.0
		if to_c.length() > 0.5 and to_c.dot(side) < 0.0:
			side = -side
	elif int(point.z * 7.0) % 2 == 0:
		side = -side
	_track_pos = point + side * TRACKSIDE - d * 3.0 + Vector3.UP * 1.5
	cam.global_position = _track_pos
	_aim_trackside()


func _aim_trackside() -> void:
	var cam := _held_cam if _held_cam != null else _cam
	if cam == null or not is_instance_valid(cam):
		return
	var target := _point
	if _player_body != null and is_instance_valid(_player_body):
		target = _player_body.global_position
	elif _find_car(player_id()) != null:
		target = _find_car(player_id()).global_position
	cam.global_position = _track_pos
	if cam.global_position.distance_to(target + Vector3.UP * 0.5) > 0.3:
		cam.look_at(target + Vector3.UP * 0.5, Vector3.UP)


## The camera the scene drives: the view's own camera held still (the race
## keeps making it current), or a crash camera made current beside it.
func _take_camera() -> Camera3D:
	if _held_cam != null:
		return _held_cam
	var view: Variant = config.get("camera", null)
	if view is Camera3D and is_instance_valid(view):
		_held_cam = view
		_held_state = {"xf": _held_cam.global_transform, "fov": _held_cam.fov,
				"p": _held_cam.is_processing(), "pp": _held_cam.is_physics_processing()}
		_held_cam.set_process(false)
		_held_cam.set_physics_process(false)
		_held_cam.fov = 38.0
		return _held_cam
	_prev_cam = _view_port().get_camera_3d()
	if _cam == null:
		_cam = Camera3D.new()
		_cam.name = "CrashCam"
		if _prev_cam != null and _prev_cam.get_parent() != null:
			_prev_cam.get_parent().add_child(_cam)
		else:
			add_child(_cam)
	if _prev_cam != null and _prev_cam != _cam:
		_cam.environment = _prev_cam.environment
		_cam.attributes = _prev_cam.attributes
		_cam.far = _prev_cam.far
	_cam.fov = 38.0
	_cam.make_current()
	return _cam


func _release_camera() -> void:
	if _held_cam != null:
		if is_instance_valid(_held_cam):
			_held_cam.fov = float(_held_state.get("fov", 70.0))
			_held_cam.global_transform = _held_state.get("xf", _held_cam.global_transform)
			_held_cam.set_process(bool(_held_state.get("p", true)))
			_held_cam.set_physics_process(bool(_held_state.get("pp", true)))
			if _held_cam.has_method("snap"):
				_held_cam.call("snap")
		_held_cam = null
	_player_body = null


# --- the inset and the banner ------------------------------------------------

func _open_inset(victim: Node3D) -> void:
	_victim = victim
	inset_on = true
	_inset_t = 0.0
	stats["inset"] = int(stats["inset"]) + 1
	var vs := get_viewport().get_visible_rect().size
	var w := vs.x * INSET_SHARE
	var h := w * 9.0 / 16.0
	_inset_root = Control.new()
	_inset_root.name = "TakedownInset"
	_inset_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_inset_root.position = Vector2(vs.x - w - vs.x * 0.025, vs.y * 0.04)
	_inset_root.size = Vector2(w, h)
	_layer.add_child(_inset_root)
	var frame := Panel.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 1)
	sb.border_color = Color(1, 1, 1, 0.9)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_expand_margin_all(2)
	frame.add_theme_stylebox_override("panel", sb)
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	_inset_root.add_child(frame)
	var box := SubViewportContainer.new()
	box.stretch = true
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	_inset_root.add_child(box)
	_inset_vp = SubViewport.new()
	_inset_vp.world_3d = _view_port().world_3d
	_inset_vp.size = Vector2i(int(w), int(h))
	_inset_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_inset_vp.msaa_3d = Viewport.MSAA_DISABLED
	box.add_child(_inset_vp)
	_inset_cam = Camera3D.new()
	_inset_cam.fov = 42.0
	var main_cam := _view_port().get_camera_3d()
	if main_cam != null:
		_inset_cam.environment = main_cam.environment
		_inset_cam.attributes = main_cam.attributes
	_inset_vp.add_child(_inset_cam)
	_inset_cam.current = true
	var tag := Label.new()
	tag.text = "Takedown"
	tag.position = Vector2(12, 8)
	tag.add_theme_font_size_override("font_size", int(clampf(h * 0.11, 14, 28)))
	tag.add_theme_color_override("font_color", Color(1, 1, 1))
	tag.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	tag.add_theme_constant_override("shadow_offset_y", 2)
	_inset_root.add_child(tag)
	_follow_victim()


## The inset camera: low beside the wrecked car, turning slowly round it.
func _follow_victim() -> void:
	if _inset_cam == null or _victim == null or not is_instance_valid(_victim):
		return
	var c := _victim.global_position
	var fwd := -_victim.global_transform.basis.z
	fwd.y = 0.0
	if fwd.length() < 0.1:
		fwd = Vector3.FORWARD
	fwd = fwd.normalized()
	var side := fwd.cross(Vector3.UP).normalized()
	var k := clampf(_inset_t / INSET_SECONDS, 0.0, 1.0)
	var dir := (side * cos(0.6 - k * 0.5) + fwd * sin(0.6 - k * 0.5)).normalized()
	_inset_cam.global_position = c + dir * 6.0 + Vector3.UP * 1.3
	_inset_cam.look_at(c + Vector3.UP * 0.5, Vector3.UP)


func _close_inset() -> void:
	inset_on = false
	_victim = null
	if _inset_root != null and is_instance_valid(_inset_root):
		_inset_root.queue_free()
	_inset_root = null
	_inset_vp = null
	_inset_cam = null


func _show_banner(text: String) -> void:
	stats["banner"] = int(stats["banner"]) + 1
	if _layer == null:
		return
	if _banner != null:
		_banner.queue_free()
	_banner = Label.new()
	_banner.name = "CrashBanner"
	_banner.text = text
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var vs := get_viewport().get_visible_rect().size
	_banner.position = Vector2(0, vs.y * 0.2)
	_banner.size = Vector2(vs.x, 60)
	_banner.add_theme_font_size_override("font_size", int(clampf(vs.y * 0.05, 20, 48)))
	_banner.add_theme_color_override("font_color", Color(1, 1, 1))
	_banner.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.75))
	_banner.add_theme_constant_override("shadow_offset_y", 3)
	_banner.modulate.a = 0.0
	_banner_t = 0.0
	_layer.add_child(_banner)
