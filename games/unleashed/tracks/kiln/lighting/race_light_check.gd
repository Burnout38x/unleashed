extends SceneTree
## The Kiln District's road as the player sees it: a real race on the Kiln District (the player
## in Blade, three rivals on the racing line, the test autopilot driving),
## and the race's own chase camera with the car and the HUD in place. At 12
## places round the first lap (one every PLACE_EVERY metres of the player's
## progress) it measures the mean brightness (sRGB luma, 0..255) of the road
## between the car's roof line and the horizon (x 25..75 %, y 46..56 % of
## the screen), saves the frame and prints one line; at the end the darkest
## place and a verdict against --floor (default FLOOR). Needs a window:
##   godot --path <U> --resolution 1600x900 [--rendering-method gl_compatibility] \
##       --script res://games/unleashed/tracks/kiln/lighting/race_light_check.gd -- --tier high --out <dir>
## --light dusk|night_rain picks the place's light (Engine meta kiln_light).
## The same measure as tracks/lowtide/lighting/race_light_check.gd, run on Kiln;
## floor 55 (the lead's bar for this place).
## Last line: RACELIGHT <tier> PASS|FAIL darkest <l> at <s> ...

const Race := preload("res://games/unleashed/race/race.gd")
const Autopilot := preload("res://games/unleashed/tests/autopilot.gd")
## The floor, from the race chase frames judged readable at a glance on a
## phone (the lane, its edges, the kerbs and the next bend clear under and
## ahead of the car). Never lowered to fit a result.
const FLOOR := 55.0
const PLACES := 12
const PLACE_EVERY := 250.0
const START_AT := 60.0

var tier := "high"
var out := ""
var floor_luma := FLOOR
var race_node: Node
var pilot: RefCounted
var clock := 0.0
var travelled := 0.0
var _last_pos := Vector3.INF
var next_at := START_AT
var taken := 0
var results: Array = []


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		match args[i]:
			"--tier": tier = args[i + 1]
			"--out": out = args[i + 1]
			"--floor": floor_luma = float(args[i + 1])
			"--light": Engine.set_meta("kiln_light", args[i + 1])
	if not out.is_empty():
		DirAccess.make_dir_recursive_absolute(out)
	var slots: Array = [{"id": "p1", "kind": "human", "device": "any", "car": "blade", "name": "You"},
			{"id": "rail_1", "kind": "rail", "car": "bruiser", "name": "Bruiser"},
			{"id": "rail_2", "kind": "rail", "car": "pip", "name": "Pip"},
			{"id": "rail_3", "kind": "rail", "car": "skiff", "name": "Skiff"}]
	race_node = Race.start({"track": "kiln", "slots": slots, "laps": 2, "difficulty": "pro", "seed": 3, "tier": tier})
	root.add_child(race_node)


func _physics_process(delta: float) -> bool:
	var player: Node3D = race_node.get("car") if race_node != null else null
	if pilot == null and player != null and race_node.get("track") != null:
		pilot = Autopilot.new(race_node.get("track"), player)
	if pilot == null:
		return false
	var m: Node = race_node.get("manager")
	if m != null and str(m.get("state")) == "Racing":
		pilot.call("drive_track", delta)
		clock += delta
		if _last_pos != Vector3.INF:
			travelled += player.global_position.distance_to(_last_pos)
		_last_pos = player.global_position
	return false


func _process(_delta: float) -> bool:
	if pilot == null:
		return false
	if travelled >= next_at and taken < PLACES:
		next_at += PLACE_EVERY
		taken += 1
		var img := root.get_viewport().get_texture().get_image()
		var l := luma(img)
		var name := "%s_race_%02d_m%04d" % [tier, taken, int(travelled)]
		results.append([l, name])
		print("RACELIGHT %s %s luma %.1f" % [tier, name, l])
		if not out.is_empty():
			img.save_png(out.path_join(name + ".png"))
	if taken >= PLACES or clock > 240.0:
		var worst := 1e9
		var at := ""
		var sum := 0.0
		for r: Array in results:
			sum += float(r[0])
			if float(r[0]) < worst:
				worst = float(r[0])
				at = String(r[1])
		var ok := results.size() >= PLACES and worst >= floor_luma
		print("RACELIGHT %s %s darkest %.1f at %s, mean %.1f, floor %.1f (%d places, renderer %s)" % [
				tier, "PASS" if ok else "FAIL", worst, at, sum / maxf(results.size(), 1.0), floor_luma, results.size(),
				RenderingServer.get_current_rendering_method()])
		quit(0 if ok else 1)
		return true
	return false


## Mean sRGB luma of the road band between the car's roof and the horizon.
static func luma(img: Image) -> float:
	var w := img.get_width()
	var h := img.get_height()
	var sum := 0.0
	var n := 0
	for y in range(int(h * 0.46), int(h * 0.56), 3):
		for x in range(int(w * 0.25), int(w * 0.75), 4):
			var c := img.get_pixel(x, y)
			sum += 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
			n += 1
	return sum / maxf(n, 1.0) * 255.0
