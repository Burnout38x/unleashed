extends Node3D
## Hover demo: a hover car (Skiff numbers) and a wheeled car (Blade) side by
## side on the grey test track, so the difference can be driven and seen.
## Drive with the game's usual keys and pads; Tab swaps which car you drive
## (the camera follows), R puts both back on the grid.
##
## Screenshots: run windowed with  -- --shots  and it drives the hover car by
## itself, saves hover_rest.png, hover_speed.png and hover_drift.png to the
## project's build/hover/ folder and quits.

const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const TrackScript := preload("res://games/unleashed/scripts/track.gd")
const CameraScript := preload("res://games/unleashed/scripts/chase_camera.gd")
const HoverKit := preload("res://games/unleashed/hover/hover_kit.gd")
const SHOT_DIR := "res://build/hover"

var track: Node3D
var hover: RigidBody3D
var wheels: RigidBody3D
var camera: Camera3D
var label: Label
var driving: RigidBody3D


func anyplay_game_id() -> String:
	return "unleashed"


func _ready() -> void:
	InputSetup.ensure_actions()
	_build_world()
	track = TrackScript.new()
	track.name = "Track"
	add_child(track)
	hover = HoverKit.make_car("hover")
	hover.name = "HoverCar"
	hover.set("car_id", "p1")
	add_child(hover)
	HoverKit.add_feel(hover)
	wheels = HoverKit.make_car("wheels")
	wheels.name = "WheeledCar"
	wheels.set("car_id", "p2")
	add_child(wheels)
	camera = CameraScript.new()
	add_child(camera)
	camera.current = true
	var layer := CanvasLayer.new()
	add_child(layer)
	label = Label.new()
	label.position = Vector2(20, 16)
	label.add_theme_font_size_override("font_size", 20)
	layer.add_child(label)
	_drive(hover)
	reset_cars()
	if OS.get_cmdline_user_args().has("--shots"):
		_shots.call_deferred()


func _build_world() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.3, 0.42, 0.62)
	sky_mat.sky_horizon_color = Color(0.68, 0.72, 0.78)
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	env.glow_intensity = 0.5
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35.0, -35.0, 0.0)
	sun.light_energy = 0.9
	sun.shadow_enabled = true
	add_child(sun)


func reset_cars() -> void:
	var s: float = float(track.get("length")) - 24.0
	hover.call("place", track.call("pose_at", s, float(hover.call("ride_height")) + 0.05, 3.0))
	wheels.call("place", track.call("pose_at", s, float(wheels.call("ride_height")) + 0.05, -3.0))
	camera.call("snap")


func _drive(car: RigidBody3D) -> void:
	driving = car
	for c in [hover, wheels]:
		c.input_enabled = c == car
		if c != car:
			c.set("throttle", 0.0)
			c.set("steer", 0.0)
			c.set("handbrake", false)
			c.set("brake", 0.3)
	camera.set("target", car)
	camera.call("snap")


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_TAB:
			_drive(wheels if driving == hover else hover)
		elif event.keycode == KEY_R:
			reset_cars()


func _process(_delta: float) -> void:
	var pads = HoverKit.pads_of(hover)
	var f: Dictionary = pads.feel_state() if pads != null else {}
	label.text = "Driving: %s   (Tab: swap car, R: reset)\n%s  %.0f km/h  slide %.0f deg%s\nhover pads %.2f m  glow %.2f  hum %.2f  turbine %.2f  shear %.2f  surface %s" % [
		"HOVER (Skiff)" if driving == hover else "WHEELS (Blade)", "", float(driving.get("speed")) * 3.6,
		absf(float(driving.get("slide_angle"))), "  DRIFT" if driving.get("drifting") else "",
		f.get("gap", 0.0), f.get("glow", 0.0), f.get("hum_pitch", 0.0), f.get("turbine_pitch", 0.0), f.get("shear", 0.0), f.get("surface", "")]


# --- Screenshots -------------------------------------------------------------

func _shots() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SHOT_DIR))
	hover.input_enabled = false
	wheels.input_enabled = false
	label.visible = false
	reset_cars()
	await _wait(2.0)
	# At rest: a low three-quarter view so the gap under the pads shows.
	var still := Camera3D.new()
	add_child(still)
	var xf := hover.global_transform
	still.global_position = xf.origin + xf.basis.x * 4.2 + xf.basis.z * -4.6 + Vector3.UP * 0.9
	still.look_at(xf.origin + Vector3.UP * 0.2 + xf.basis.x * -1.0, Vector3.UP)
	still.fov = 55.0
	still.current = true
	await _wait(0.3)
	await _save("hover_rest.png")
	camera.current = true
	still.queue_free()
	# At speed down the long straight.
	_drive(hover)
	hover.input_enabled = false
	var t := 0.0
	while t < 5.0:
		_steer_along(hover, -5.0)
		hover.set("throttle", 1.0)
		await get_tree().physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
	await _save("hover_speed.png")
	# Mid drift: a handbrake flick to the left at speed, held.
	t = 0.0
	while t < 0.9:
		hover.set("throttle", 0.8)
		hover.set("handbrake", t < 0.3)
		hover.set("steer", 1.0 if t < 0.3 else 0.45)
		await get_tree().physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
	await _save("hover_drift.png")
	print("hover demo: drift angle %.1f deg at %.0f km/h; shots in %s" % [
		absf(float(hover.get("slide_angle"))), float(hover.get("speed")) * 3.6, ProjectSettings.globalize_path(SHOT_DIR)])
	get_tree().quit()


func _steer_along(car: RigidBody3D, lateral: float) -> void:
	var i: int = track.call("nearest_index", car.global_position)
	var s: float = track.get("distances")[i]
	var target: Vector3 = (track.call("pose_at", s + 25.0, 0.0, lateral) as Transform3D).origin
	var to := target - car.global_position
	var fwd := -car.global_transform.basis.z
	var ang := fwd.signed_angle_to(Vector3(to.x, 0.0, to.z), Vector3.UP)
	car.set("steer", clampf(ang * 3.0, -1.0, 1.0))


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(SHOT_DIR.path_join(name)))
