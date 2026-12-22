extends SceneTree
## The driver in a real car (scripts/car.gd) on the sandbox test track, wired with
## the single line WIRING.md asks car.gd to carry, until that line lands:
##   Godot --path U --resolution 1280x720 --script res://games/unleashed/driver/driver_demo.gd [-- --shots]
## Without --shots it drives laps on its own (throttle, a steady left bend now and then)
## for you to watch. With --shots it saves build-driver/chase_game.png (straight) and
## build-driver/bend_left_game.png (a hard left bend), seen from the game's own chase camera.

const Driver := preload("res://games/unleashed/driver/driver.gd")
const SANDBOX := "res://games/unleashed/sandbox/sandbox.tscn"
const OUT := "res://build-driver/"

var game: Node
var car: RigidBody3D
var t := 0.0
var shots := false
var phase := 0


func _initialize() -> void:
	shots = OS.get_cmdline_user_args().has("--shots")
	game = (load(SANDBOX) as PackedScene).instantiate()
	root.add_child(game)
	_attach.call_deferred()


func _attach() -> void:
	car = game.get("car")
	# the line for scripts/car.gd _build_model(), applied from outside here
	var look := car.get_node_or_null("Body") as Node3D
	var d := Driver.attach(car, look, str(car.get("_drawn_look")))
	print("driver attached: ", d != null, " look ", car.get("_drawn_look"))
	car.set("input_enabled", false)


func _process(delta: float) -> bool:
	if car == null:
		return false
	t += delta
	car.set("throttle", 1.0 if t < 6.0 or fmod(t, 10.0) < 6.0 else 0.6)
	car.set("brake", 0.0)
	var steer := 0.0
	if t > 4.0:
		steer = 0.75 if fmod(t, 10.0) > 6.0 else 0.0
	car.set("steer", steer)
	if shots:
		if phase == 0 and t > 3.5:
			phase = 1
			_save("chase_game")
		elif phase == 1 and t > 7.6:
			phase = 2
			_save("bend_left_game")
		elif phase == 2 and t > 8.5:
			return true
	return false


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT + name + ".png"))
	print("saved ", name)
