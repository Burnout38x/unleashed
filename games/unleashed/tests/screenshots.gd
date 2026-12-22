extends SceneTree
## Runs the sandbox scene (the car on the grey track; main.tscn is the menus now) in a window with a scripted drive and saves screenshots
## to <project>/build/: the start grid, a jump, mid drift, the graphics panel
## open and the touch buttons laid out.
## Run (not headless): godot --path <project> --script res://games/unleashed/tests/screenshots.gd

const SANDBOX_SCENE := "res://games/unleashed/sandbox/sandbox.tscn"
const Autopilot := preload("res://games/unleashed/tests/autopilot.gd")
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const STEP := 1.0 / 60.0

var game: Node
var car: RigidBody3D
var track: Node3D
var pilot: Autopilot
var out_dir := ""


func _initialize() -> void:
	out_dir = ProjectSettings.globalize_path("res://").path_join("build")
	DirAccess.make_dir_recursive_absolute(out_dir)
	game = (load(SANDBOX_SCENE) as PackedScene).instantiate()
	root.add_child(game)
	_run.call_deferred()


func _ticks(seconds: float) -> void:
	for i in roundi(seconds / STEP):
		await physics_frame


func _shot(file: String) -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := out_dir.path_join(file)
	image.save_png(path)
	print("saved %s (%dx%d)" % [path, image.get_width(), image.get_height()])


func _section_start(name: String) -> float:
	for sec: Array in track.get("sections"):
		if sec[0] == name:
			return sec[1]
	return 0.0


func _drive_until_s(target_s: float, timeout: float) -> void:
	var t := 0.0
	var length: float = track.get("length")
	while t < timeout:
		pilot.drive_track(STEP)
		await physics_frame
		t += STEP
		var i: int = track.call("nearest_index", car.global_position)
		var s: float = track.get("distances")[i]
		if absf(fposmod(s - target_s + length * 0.5, length) - length * 0.5) < 3.0:
			return


func _run() -> void:
	await physics_frame
	car = game.get("car")
	track = game.get("track")
	pilot = Autopilot.new(track, car)
	pilot.allow_boost = false
	game.call("restart_at_grid")
	await _ticks(1.5)
	await _shot("01_start_grid.png")
	# Lap out to the sweeper, then a handbrake drift through it.
	await _drive_until_s(_section_start("fast sweeper") - 10.0, 30.0)
	for i in roundi(1.3 / STEP):
		Autopilot.press(InputSetup.HANDBRAKE, 1.0 if i < 20 else 0.0)
		Autopilot.press(InputSetup.THROTTLE, 0.8)
		Autopilot.press(InputSetup.BRAKE, 0.0)
		pilot.set_steer(1.0)
		await physics_frame
	print("drift: slide %.0f deg at %.1f m/s, drifting %s" % [float(car.get("slide_angle")), float(car.get("speed")), str(car.get("drifting"))])
	await _shot("02_mid_drift.png")
	Autopilot.release_all()
	# On to the jump: a shot while airborne.
	var jump_s: float = track.get("jump_s")
	await _drive_until_s(jump_s + 18.0, 30.0)
	var t := 0.0
	while t < 2.0 and int(car.get("wheels_on_ground")) > 0:
		pilot.drive_track(STEP)
		await physics_frame
		t += STEP
	await _ticks(0.15)
	print("jump: height %.2f m, speed %.1f m/s" % [car.global_position.y, float(car.get("speed"))])
	await _shot("03_jump.png")
	# Into the hairpin.
	await _drive_until_s(_section_start("hairpin") + 14.0, 30.0)
	await _shot("04_hairpin.png")
	Autopilot.release_all()
	await _ticks(0.5)
	# The graphics panel, opened the way a player does.
	var press := InputEventAction.new()
	press.action = InputSetup.GRAPHICS
	press.pressed = true
	Input.parse_input_event(press)
	await _ticks(0.3)
	var down := InputEventAction.new()
	down.action = InputSetup.PANEL_DOWN
	down.pressed = true
	Input.parse_input_event(down)
	await _ticks(0.3)
	await _shot("05_graphics_panel.png")
	var close := InputEventAction.new()
	close.action = InputSetup.GRAPHICS
	close.pressed = true
	Input.parse_input_event(close)
	await _ticks(0.3)
	# Touch buttons, forced on to check their layout on this screen.
	(game.get("touch") as Object).call("set_force_visible", true)
	await _ticks(0.3)
	print("touch: smallest button %.0f dp" % float((game.get("touch") as Object).call("smallest_button_dp")))
	await _shot("06_touch_controls.png")
	quit(0)
