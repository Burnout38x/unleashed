extends SceneTree
## Tuning aid (not a pass or fail test): runs handbrake drifts on the open
## ground and prints the slide angle, speed, Charge and the path turn rate over time.
## Run: godot --headless --path <project> --script res://games/unleashed/tests/tune_drift.gd -- [name=value ...]
## Each name=value overrides one of the car's exported numbers for this run.

const SANDBOX_SCENE := "res://games/unleashed/sandbox/sandbox.tscn"
const MAIN_SCENE := "res://games/unleashed/main.tscn"
const Autopilot := preload("res://games/unleashed/tests/autopilot.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const STEP := 1.0 / 60.0

var game: Node
var car: RigidBody3D
var pilot: Autopilot


func _initialize() -> void:
	Engine.physics_ticks_per_second = 240
	Engine.time_scale = 4
	Engine.max_physics_steps_per_frame = 32
	game = (load(SANDBOX_SCENE if ResourceLoader.exists(SANDBOX_SCENE) else MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(game)
	_run.call_deferred()


func _ticks(seconds: float) -> void:
	for i in roundi(seconds / STEP):
		await physics_frame


func _run() -> void:
	await physics_frame
	car = game.get("car")
	for arg in OS.get_cmdline_user_args():
		var parts := arg.split("=")
		if parts.size() == 2:
			car.set(parts[0], float(parts[1]))
			print("set %s = %s" % [parts[0], parts[1]])
	pilot = Autopilot.new(game.get("track"), car)
	var track: Node3D = game.get("track")
	var centre: Vector3 = track.get("ground_center")
	var half: float = track.get("ground_half_size")
	# Style: [label, entry speed, handbrake seconds, steer in, steer hold, throttle]
	for style: Array in [["handbrake tap, hold steer", 30.0, 0.5, 1.0, 0.6, 0.8], ["held handbrake", 30.0, 2.5, 1.0, 1.0, 0.7],
			["lift off, full steer", 35.0, 0.0, 1.0, 1.0, 0.0], ["handbrake tap, then countersteer", 28.0, 0.4, 1.0, -0.2, 1.0]]:
		car.call("place", Transform3D(Basis.looking_at(Vector3.RIGHT, Vector3.UP),
				Vector3(centre.x - half + 200.0, 0.75, centre.z + half - 300.0)))
		car.set("charge", 0.0)
		Autopilot.release_all()
		for i in roundi(6.0 / STEP):
			pilot.drive_heading(Vector3.RIGHT, style[1])
			await physics_frame
		print("--- %s: entry %.1f m/s" % [style[0], float(car.get("speed"))])
		var line := ""
		var held := 0.0
		for i in roundi(4.0 / STEP):
			var t := i * STEP
			Autopilot.press(InputSetup.HANDBRAKE, 1.0 if t < style[2] else 0.0)
			Autopilot.press(InputSetup.THROTTLE, style[5] if t > 0.05 or style[5] > 0.0 else 0.0)
			Autopilot.press(InputSetup.BRAKE, 0.0)
			pilot.set_steer(style[3] if t < 0.8 else style[4])
			await physics_frame
			if car.get("drifting"):
				held += STEP
			if i % 15 == 0:
				line += "t%.2f a%.0f v%.0f yaw%.1f g%.2f turn%.2f c%.2f | " % [t, float(car.get("slide_angle")), float(car.get("speed")),
						car.angular_velocity.y, float(car.get("rear_grip")), float(car.call("path_turn_rate")), float(car.get("charge"))]
		print(line)
		print("    drifting %.2f s, Charge %.2f cells, exit speed %.1f" % [held, float(car.get("charge")), float(car.get("speed"))])
	game.free()
	Events.reset()
	quit(0)
