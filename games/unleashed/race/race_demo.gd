extends Node
## A race on the grey track, to play before the menus are wired:
##   godot --path <project> res://games/unleashed/race/race_demo.tscn
##   ... -- --mode=knockout --difficulty=rookie --laps=2 --grid=6
## Results: Restart runs it again, Next goes to the next mode (Circuit,
## Knockout, Time attack), Menu goes back to Circuit.
## Extra user arguments: --autoplay (a line driver drives the player),
## --shots=<dir> (saves race.png 3 s after the start and results.png, then quits),
## --speed=<n> (time scale while autoplaying).

const Race := preload("res://games/unleashed/race/race.gd")
const LineDriver := preload("res://games/unleashed/race/line_driver.gd")
const MODES := ["circuit", "knockout", "time_attack"]

var config := {"mode": "circuit", "laps": 3, "difficulty": "pro", "track": "grey", "grid": 6}
var race: Node
var driver: RefCounted
var shots_dir := ""
var _race_shot_done := false
var _time := 0.0


func anyplay_game_id() -> String:
	return "unleashed"


func _ready() -> void:
	var autoplay := false
	for arg: String in OS.get_cmdline_user_args():
		var kv := arg.trim_prefix("--").split("=")
		match kv[0]:
			"mode", "difficulty", "track":
				config[kv[0]] = kv[1]
			"laps", "grid":
				config[kv[0]] = int(kv[1])
			"autoplay":
				autoplay = true
			"shots":
				shots_dir = kv[1]
				autoplay = true
			"speed":
				Engine.time_scale = float(kv[1])
	_start()
	if autoplay:
		set_physics_process(true)
	else:
		set_physics_process(false)


func _start() -> void:
	if race != null:
		race.queue_free()
	race = Race.start(config)
	add_child(race)
	race.connect("dismissed", _on_dismissed)
	race.get("manager").connect("results_ready", _on_results)
	driver = LineDriver.new(race.get("track"), race.get("car"))
	_time = 0.0
	_race_shot_done = false


func _physics_process(delta: float) -> void:
	if race == null:
		return
	var state: String = race.get("manager").get("state")
	if state in ["Racing", "Finishing", "Respawn"]:
		driver.call("drive", delta)
		_time += delta
	if not shots_dir.is_empty() and not _race_shot_done and _time > 3.0:
		_race_shot_done = true
		_shot("race.png")


func _on_results(_results: Dictionary) -> void:
	if shots_dir.is_empty():
		return
	await get_tree().create_timer(1.0 * Engine.time_scale).timeout
	await _shot("results.png")
	get_tree().quit(0)


func _shot(file: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(shots_dir)
	image.save_png(shots_dir.path_join(file))
	print("race_demo: saved ", shots_dir.path_join(file))


func _on_dismissed(choice: String, _results: Dictionary) -> void:
	match choice:
		"next":
			config["mode"] = MODES[(MODES.find(config["mode"]) + 1) % MODES.size()]
		"menu":
			config["mode"] = "circuit"
	_start.call_deferred()
