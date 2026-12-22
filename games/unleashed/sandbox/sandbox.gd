extends Node3D
## Unleashed sandbox: the driving feel prototype. One car on the grey test track.
##
## Everything is built in code from scripts loaded by path, so the scene runs
## the same on its own and inside the launcher (where this project's settings,
## input map and class names are not applied). The launcher's pause menu owns
## Escape and the gamepad Start button; this game does not use them.

const GAME_ID := "unleashed"
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const Store := preload("res://games/unleashed/scripts/settings_store.gd")
const TrackScript := preload("res://games/unleashed/scripts/track.gd")
const CarScript := preload("res://games/unleashed/scripts/car.gd")
const CameraScript := preload("res://games/unleashed/scripts/chase_camera.gd")
const HudScript := preload("res://games/unleashed/scripts/hud.gd")
const TouchScript := preload("res://games/unleashed/scripts/touch_controls.gd")
const PanelScript := preload("res://games/unleashed/scripts/graphics_panel.gd")

## Where the car starts: this far before the start line (m).
const GRID_BEHIND_LINE := 24.0
## Seconds travelling against the track before the warning shows.
const WRONG_WAY_DELAY := 0.8
## A checkpoint counts when the car passes it within this distance of the centre line (m).
const CHECKPOINT_REACH := 14.0
## Vibration strengths (0 to 1) and lengths (s).
const RUMBLE_IMPACT := 0.9
const RUMBLE_LANDING := 0.6
const RUMBLE_DRIFT := 0.18
const PHONE_IMPACT_MS := 60

signal lap_completed(lap_time: float)
signal checkpoint_passed(index: int)

var track: TrackScript
var car: CarScript
var camera: CameraScript
var hud: HudScript
var touch: TouchScript
var graphics: PanelScript
var sun: DirectionalLight3D
var world_env: WorldEnvironment

## Lap state: lap 0 until the start line is first crossed.
var lap := 0
var lap_time := 0.0
var last_lap := -1.0
var best_lap := -1.0
var laps_done := 0
## The checkpoint the car must reach next (0 = start line), and the last one reached.
var next_checkpoint := 0
var last_checkpoint := 0
var wrong_way := false
var track_index := 0

var _wrong_way_time := 0.0
var _prev_s := -1.0
var _drift_rumble_time := 0.0


func anyplay_game_id() -> String:
	return GAME_ID


func _ready() -> void:
	InputSetup.ensure_actions()
	_build_world()
	track = TrackScript.new()
	track.name = "Track"
	add_child(track)
	car = CarScript.new()
	car.name = "Car"
	add_child(car)
	camera = CameraScript.new()
	camera.name = "ChaseCamera"
	camera.target = car
	add_child(camera)
	camera.current = true
	hud = HudScript.new()
	add_child(hud)
	touch = TouchScript.new()
	add_child(touch)
	touch.visibility_changed.connect(func() -> void: hud.set_touch_mode(touch.visible))
	hud.set_touch_mode(touch.visible)
	graphics = PanelScript.new()
	graphics.sun = sun
	graphics.environment = world_env.environment
	add_child(graphics)
	graphics.closed.connect(_on_panel_closed)
	# The race display steps aside while the settings overlay is open.
	graphics.visibility_changed.connect(func() -> void: hud.visible = not graphics.visible)
	car.impacted.connect(_on_impact)
	car.landed.connect(_on_landed)
	car.boost_started.connect(func() -> void: camera.boost_kick())
	hud.set_hint("W/S or triggers: drive   A/D: steer   Space/A: drift   Shift/X: boost   R/Y: reset   G/Back: graphics")
	restart_at_grid()
	print("%s: running, track %.0f m, %d checkpoints" % [GAME_ID, track.length, track.checkpoint_s.size()])


func _build_world() -> void:
	world_env = WorldEnvironment.new()
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.36, 0.5, 0.7)
	sky_mat.sky_horizon_color = Color(0.72, 0.76, 0.8)
	sky_mat.ground_horizon_color = Color(0.5, 0.52, 0.55)
	sky_mat.ground_bottom_color = Color(0.2, 0.2, 0.22)
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	env.glow_intensity = 0.4
	env.fog_enabled = true
	env.fog_light_color = Color(0.7, 0.74, 0.8)
	env.fog_density = 0.0012
	env.fog_sky_affect = 0.2
	world_env.environment = env
	add_child(world_env)
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-50.0, -35.0, 0.0)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	add_child(sun)


## Puts the car on the grid behind the start line and clears the lap state.
func restart_at_grid() -> void:
	var pose: Transform3D = track.pose_at(track.length - GRID_BEHIND_LINE, car.ride_height() + 0.05)
	car.place(pose)
	car.boost = 0.0
	lap = 0
	lap_time = 0.0
	next_checkpoint = 0
	last_checkpoint = 0
	_prev_s = -1.0
	camera.snap()


## Puts the car standing still on the centre line at distance s, facing along the track.
## Lap timing carries on; the checkpoints passed are kept.
func place_car_at(s: float, lateral: float = 0.0) -> void:
	car.place(track.pose_at(s, car.ride_height() + 0.05, lateral))
	_prev_s = -1.0
	camera.snap()


## Back to the last checkpoint reached, standing still.
func reset_to_checkpoint() -> void:
	var s: float = track.checkpoint_s[last_checkpoint]
	if lap == 0:
		restart_at_grid()
		return
	car.place(track.pose_at(s + 2.0, car.ride_height() + 0.05))
	_prev_s = -1.0
	camera.snap()


func checkpoint_pose(index: int) -> Transform3D:
	return track.pose_at(track.checkpoint_s[index] + 2.0, car.ride_height() + 0.05)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(InputSetup.GRAPHICS):
		graphics.toggle()
		var open: bool = graphics.is_open()
		car.input_enabled = not open
		if open:
			InputSetup.release_driving()
			car.throttle = 0.0
			car.brake = 0.0
			car.steer = 0.0
			car.handbrake = false
			car.boosting = false
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(InputSetup.RESET) and not graphics.is_open():
		reset_to_checkpoint()
		get_viewport().set_input_as_handled()


func _on_panel_closed() -> void:
	car.input_enabled = true


func _physics_process(delta: float) -> void:
	_update_lap(delta)
	_update_drift_rumble(delta)
	if not track.in_bounds(car.global_position):
		reset_to_checkpoint()


func _process(_delta: float) -> void:
	var drift_angle: float = car.slide_angle if car.drifting else 0.0
	hud.show_state(car.speed, car.boost, car.is_boosting(), lap, lap_time if lap > 0 else -1.0,
			last_lap, best_lap, wrong_way, drift_angle)


func _update_lap(delta: float) -> void:
	if lap > 0:
		lap_time += delta
	var pos := car.global_position
	var i: int = track.nearest_index(pos)
	track_index = i
	var lateral := absf(track.lateral_offset(pos, i))
	var s: float = track.distances[i]
	# Wrong way: moving against the track direction for a moment.
	var tangent: Vector3 = track.tangents[i]
	var vel := car.linear_velocity
	vel.y = 0.0
	if vel.length() > 4.0 and vel.normalized().dot(tangent) < -0.3 and lateral < CHECKPOINT_REACH:
		_wrong_way_time += delta
	else:
		_wrong_way_time = 0.0
	wrong_way = _wrong_way_time > WRONG_WAY_DELAY
	if _prev_s < 0.0 or lateral > CHECKPOINT_REACH:
		_prev_s = s if lateral <= CHECKPOINT_REACH else -1.0
		return
	var length: float = track.length
	var moved := s - _prev_s
	if moved < -length * 0.5:
		moved += length
	elif moved > length * 0.5:
		moved -= length
	# Only small forward steps count, so a reset or a teleport never passes a gate.
	if moved > 0.0 and moved < 40.0:
		var gate: float = track.checkpoint_s[next_checkpoint]
		var from_prev := fposmod(gate - _prev_s, length)
		if from_prev > 0.0 and from_prev <= moved:
			_pass_checkpoint(next_checkpoint)
	_prev_s = s


func _pass_checkpoint(index: int) -> void:
	last_checkpoint = index
	var count: int = track.checkpoint_s.size()
	if index == 0:
		if lap > 0:
			last_lap = lap_time
			if best_lap < 0.0 or lap_time < best_lap:
				best_lap = lap_time
			laps_done += 1
			lap_completed.emit(lap_time)
		lap += 1
		lap_time = 0.0
	next_checkpoint = (index + 1) % count
	checkpoint_passed.emit(index)


# --- Feel through the hands -------------------------------------------

func _on_impact(strength: float) -> void:
	camera.shake(strength)
	if not Store.vibration_on():
		return
	var amount := clampf(strength / 12.0, 0.2, 1.0) * RUMBLE_IMPACT
	_rumble(amount * 0.6, amount, 0.25)
	if OS.has_feature("mobile"):
		Input.vibrate_handheld(PHONE_IMPACT_MS, amount)


func _on_landed(strength: float) -> void:
	camera.shake(strength * 0.6)
	if Store.vibration_on() and strength > 2.0:
		var amount := clampf(strength / 10.0, 0.2, 1.0) * RUMBLE_LANDING
		_rumble(amount, amount * 0.8, 0.18)


func _update_drift_rumble(delta: float) -> void:
	_drift_rumble_time -= delta
	if car.drifting and _drift_rumble_time <= 0.0 and Store.vibration_on():
		_drift_rumble_time = 0.1
		_rumble(RUMBLE_DRIFT, 0.0, 0.12)


func _rumble(weak: float, strong: float, seconds: float) -> void:
	for device in Input.get_connected_joypads():
		Input.start_joy_vibration(device, clampf(weak, 0.0, 1.0), clampf(strong, 0.0, 1.0), seconds)
