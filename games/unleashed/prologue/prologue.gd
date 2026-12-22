extends Node
## The borrowed night (DESIGN.md 5A, "Prologue"): the game's opening, first
## launch only, about four minutes. Each beat causes the next:
##   shift   who you are: the night shift at the garage that keeps the seat holders' cars
##   slot    why you drive: Corvo has not shown, an empty slot costs him his seat
##   pick    the choice of three stand cars, in 3D
##   grid    the grid at Lowtide at night, Sable on pole, your car at the back
##   race    two laps against the seat holders, taught live (coach.gd)
##   after   the line: what the place you earned means
##   stand   the car back on its stand before dawn; Vex passes the door
##   own     your own Blade in the corner; Vex at Saltline tomorrow; nobody invited you
## then it hands over to chapter 1, mission 1 ("Uninvited") with `finished`.
##
##   var p := Prologue.new()
##   p.options = {"audio": audio_node, "replay": false}
##   add_child(p)            # starts by itself (or at the saved beat)
##   p.finished.connect(func(handover: Dictionary) -> void: ...)   # {mission, config, place, car, skipped}
##
## Options: audio (the game's sound node), replay (from Story: from the top),
## reduced (reduce motion; default the cam_reduce_motion setting), device
## (pin "keys", "pad" or "touch"), memory (true: the saved state stays in
## memory), manual (true: nothing moves until advance(dt); tests and captures),
## standalone (true: start mission 1's race here when done; prologue.tscn).
## Skips: hold any button 0.5 s in a scene ends that scene; "Skip the
## prologue" goes to the last scene, so the story still makes sense.

signal finished(handover: Dictionary)
signal beat_started(beat_id: String)

const Race := preload("res://games/unleashed/race/race.gd")
const Story := preload("res://games/unleashed/story/story.gd")
const Settings := preload("res://games/unleashed/settings/settings.gd")
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const GarageData := preload("res://games/unleashed/garage/garage_data.gd")
const GarageSet := preload("res://games/unleashed/prologue/garage_set.gd")
const SceneRun := preload("res://games/unleashed/prologue/scene_run.gd")
const Overlay := preload("res://games/unleashed/prologue/overlay.gd")
const Devices := preload("res://games/unleashed/prologue/devices.gd")
const Progress := preload("res://games/unleashed/prologue/progress.gd")
const PickScreen := preload("res://games/unleashed/prologue/pick_screen.gd")
const Coach := preload("res://games/unleashed/prologue/coach.gd")
const GetReady := preload("res://games/unleashed/ready/get_ready.gd")
const SCRIPT := "res://games/unleashed/prologue/script.json"

const ORDER := ["shift", "slot", "pick", "grid", "race", "after", "stand", "own"]
## Hold this long (s) on any button to skip a scene.
const HOLD_SKIP := 0.5
const MAX_WORDS := 12
## A skipped opening's last scene starts this much earlier, for its one extra line (s).
const SKIP_LEAD := 3.0

var options := {}
var text := {}
var beat := ""
var car_id := ""
var place := 0
var wrecks := 0
var skipped_all := false
var progress: RefCounted
var overlay: CanvasLayer
var devices: Node
var garage: Node3D
var scene: Node
var pick: Control
var pick_layer: CanvasLayer
var race: Node
var coach: Node
var mission_race: Node
var tier := "high"
var reduced := false
var manual := false
var clock := 0.0
var handover := {}
var _lines: Array = []
var _hold := 0.0
var _holding := {}
var _ended := false
var _card_at := -1.0
var _fading_out := false
## The story that armed mission 1 (kept while the opening lives); a memory one is disarmed on leaving.
var story: RefCounted
var _own_story := false


func _ready() -> void:
	text = load_text()
	manual = bool(options.get("manual", false))
	reduced = bool(options.get("reduced", Settings.get_value("cam_reduce_motion")))
	tier = GarageData.tier()
	progress = Progress.new(bool(options.get("memory", false)))
	if bool(options.get("replay", false)):
		progress.call("restart")
	devices = Devices.new()
	devices.forced = str(options.get("device", ""))
	add_child(devices)
	overlay = Overlay.new()
	overlay.reduced = reduced
	overlay.manual = manual
	add_child(overlay)
	overlay.skip_all_pressed.connect(skip_all)
	car_id = str(progress.call("car"))
	place = int(progress.call("place"))
	var from := str(progress.call("resume_beat"))
	if from.is_empty() or not ORDER.has(from):
		from = "shift"
	if from in ["grid", "stand", "own"] and car_id.is_empty():
		from = "pick" if from == "grid" else from
	_music("off")
	go(from)


static func load_text() -> Dictionary:
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(SCRIPT))
	return d if d is Dictionary else {}


## Problems in the words: every radio line at most 12 words, every speaker known.
static func text_problems(t: Dictionary) -> Array:
	var out: Array = []
	var speakers: Dictionary = t.get("speakers", {})
	var lines: Array = []
	for b: Dictionary in t.get("beats", []):
		lines.append_array(b.get("lines", []))
		for band: String in (b.get("bands", {}) as Dictionary):
			lines.append_array(b["bands"][band])
		if b.has("scraped"):
			lines.append(b["scraped"])
	for key: String in (t.get("race_radio", {}) as Dictionary):
		for l: Array in t["race_radio"][key]:
			lines.append([0.0] + l)
	for l: Array in lines:
		var words := str(l[2]).split(" ", false).size()
		if words > MAX_WORDS:
			out.append("over %d words: %s" % [MAX_WORDS, l[2]])
		if not speakers.has(str(l[1])):
			out.append("unknown speaker %s" % l[1])
	return out


func beat_def(id: String) -> Dictionary:
	for b: Dictionary in text.get("beats", []):
		if str(b["id"]) == id:
			return b
	return {}


# --- Flow ------------------------------------------------------------------------

## Starts a beat (and saves it, so a closed game picks up here).
func go(id: String) -> void:
	if _ended:
		return
	_end_beat()
	beat = id
	clock = 0.0
	_hold = 0.0
	_lines = []
	_card_at = -1.0
	_fading_out = false
	overlay.call("clear_line")
	overlay.call("hint", "")
	overlay.call("clear_card")
	progress.call("mark", id, {"car": car_id, "place": place, "wrecks": wrecks})
	# Each beat comes up out of black: a dip between places and times of night.
	overlay.call("fade", 1.0, 0.0)
	overlay.call("fade", 0.0, 0.3 if reduced else 0.9)
	var def := beat_def(id)
	match id:
		"shift", "slot", "stand", "own":
			_free_race()
			_ensure_garage()
			if id == "stand" or id == "own":
				garage.call("set_away", car_id, false)
			_play_scene(id, def)
			if id == "shift" and not skipped_all:
				overlay.call("show_card", "", str(text.get("title", "")))
				_card_at = 3.2
		"pick":
			_free_garage()
			_free_race()
			_open_pick()
		"grid":
			_close_pick()
			_free_garage()
			_start_race()
		"after":
			_play_scene("after", def)
	overlay.call("set_skip_all", id in ["shift", "slot", "pick", "grid", "after", "stand"])
	if id in ["shift", "slot", "grid", "after", "stand", "own"]:
		overlay.call("set_bars", true, id == "shift")
		overlay.call("show_hold_words", str((text.get("skip", {}) as Dictionary).get("hold", "")), 3.0)
	else:
		overlay.call("set_bars", false, true)
	beat_started.emit(id)


func _next() -> void:
	var i := ORDER.find(beat)
	if beat == "own" or i < 0:
		_finish()
		return
	go(ORDER[i + 1])


func _play_scene(id: String, def: Dictionary) -> void:
	scene = SceneRun.new()
	scene.name = "Scene_" + id
	var lead := SKIP_LEAD if skipped_all and id == "own" else 0.0
	scene.setup(id, {"set": garage, "car": car_id if not car_id.is_empty() else "tempest", "reduced": reduced, "tier": tier,
			"audio": options.get("audio", null), "race": race, "place": place, "manual": true, "lead": lead,
			"driver_hook": options.get("driver_hook", null)})
	var parent: Node = race if id in ["grid", "after"] and race != null else (garage if garage != null else self)
	parent.add_child(scene)
	scene.finished.connect(_on_scene_done.bind(scene))
	var lines: Array = def.get("lines", [])
	if id == "after":
		lines = (def.get("bands", {}) as Dictionary).get(band(place), [])
		if wrecks > 0 and def.has("scraped"):
			lines = lines + [def["scraped"]]
	for l: Array in lines:
		if l.size() > 3 and str(l[3]) == "skip_only" and not skipped_all:
			continue
		if l.size() > 3 and str(l[3]) == "skip_only":
			_lines.append([float(l[0]), l[1], l[2]])
			continue
		_lines.append([float(l[0]) + lead, l[1], l[2]])
	if id == "own":
		# The chapter card lands on the last shot.
		_card_at = maxf(0.0, float(scene.call("length")) - 3.4)


static func band(p: int) -> String:
	if p == 1:
		return "first"
	if p >= 2 and p <= 3:
		return "podium"
	return "back"


func _on_scene_done(run: Node) -> void:
	if run != scene:
		return
	if beat == "grid":
		_go_racing()
		return
	_next()


func _end_beat() -> void:
	if scene != null and is_instance_valid(scene):
		scene.queue_free()
	scene = null


# --- Garage ----------------------------------------------------------------------

func _ensure_garage() -> void:
	if garage != null and is_instance_valid(garage):
		return
	garage = GarageSet.new()
	garage.name = "Garage"
	garage.tier = tier
	add_child(garage)


func _free_garage() -> void:
	if garage != null and is_instance_valid(garage):
		_end_beat()
		remove_child(garage)
		garage.queue_free()
	garage = null


# --- The pick --------------------------------------------------------------------

func _open_pick() -> void:
	pick_layer = CanvasLayer.new()
	pick_layer.layer = 10
	add_child(pick_layer)
	pick = PickScreen.new()
	pick.cars = text.get("cars", [])
	pick.reduced = reduced
	pick_layer.add_child(pick)
	pick.chosen.connect(_on_chosen)


func _on_chosen(id: String) -> void:
	car_id = id
	progress.call("mark", "pick", {"car": car_id})
	go("grid")


func _close_pick() -> void:
	if pick_layer != null and is_instance_valid(pick_layer):
		pick_layer.queue_free()
	pick_layer = null
	pick = null


# --- The race --------------------------------------------------------------------

func race_config() -> Dictionary:
	var cfg := {
		"mode": "circuit", "laps": 2, "layout": "laps", "difficulty": "rookie", "track": "lowtide", "seed": 7,
		"player_car": car_id, "player_loaner": true, "cars": text.get("field", []), "rival": "sable", "grid": 6,
		"event_type": "prologue", "event_id": "prologue", "skills": "off", "intro": false,
		"slow_motion": false,
	}
	var extra: Dictionary = options.get("race", {})
	cfg.merge(extra, true)
	return cfg


func _start_race() -> void:
	_free_race()
	race = Race.start(race_config())
	add_child(race)
	var m: Node = race.get("manager")
	if m != null:
		m.call("set_hold_grid", true)
		m.connect("results_ready", _on_results)
	race.call("_set_ui_hidden", true)
	_play_scene("grid", beat_def("grid"))
	if GetReady.wanted():
		GetReady.cover(race, "Getting the race ready")


## The grid scene is over: the race's own camera, displays and countdown.
func _go_racing() -> void:
	_end_beat()
	overlay.call("set_bars", false, true)
	overlay.call("set_skip_all", false)
	overlay.call("clear_line")
	overlay.call("clear_hold_words")
	beat = "race"
	progress.call("mark", "race", {"car": car_id})
	beat_started.emit("race")
	if race == null:
		return
	var cam: Variant = race.get("camera")
	if cam is Camera3D:
		(cam as Camera3D).current = true
	race.call("_set_ui_hidden", false)
	var m: Node = race.get("manager")
	if m != null:
		m.call("set_hold_grid", false)
	coach = Coach.new()
	coach.name = "Coach"
	coach.setup(race, overlay, devices, text)
	coach.manual = manual
	race.add_child(coach)


func _on_results(results: Dictionary) -> void:
	place = int(results.get("place", 6))
	wrecks = int(results.get("wrecks", 0))
	if coach != null and is_instance_valid(coach):
		coach.queue_free()
	coach = null
	overlay.call("hint", "")
	# The race's own results page is not shown: the scene answers the place instead.
	var rs: Variant = race.get("results_screen")
	if rs is CanvasLayer:
		(rs as CanvasLayer).visible = false
		(func() -> void:
			if is_instance_valid(rs):
				(rs as CanvasLayer).visible = false).call_deferred()
	race.call("_set_ui_hidden", true)
	InputSetup.release_driving()
	go("after")


func _free_race() -> void:
	if coach != null and is_instance_valid(coach):
		coach.queue_free()
	coach = null
	if race != null and is_instance_valid(race):
		_end_beat()
		remove_child(race)
		race.queue_free()
	race = null


# --- Skips -----------------------------------------------------------------------

## Ends the scene now (hold any button 0.5 s).
func skip_scene() -> void:
	if beat in ["race", "pick"] or scene == null or not is_instance_valid(scene):
		return
	scene.call("finish_now")


## "Skip the prologue": straight to the last scene, which still tells the story.
func skip_all() -> void:
	if beat == "own" or _ended:
		return
	skipped_all = true
	_close_pick()
	go("own")


func _finish() -> void:
	if _ended:
		return
	_ended = true
	_end_beat()
	overlay.call("clear_line")
	overlay.call("set_skip_all", false)
	progress.call("finish", skipped_all)
	story = options.get("story", null)
	if story == null:
		_own_story = bool(options.get("memory", false))
		story = Story.new() if _own_story else Story.shared()
	var cfg: Dictionary = story.call("begin", str(text.get("handover", "c1_m1")), {"difficulty": str(options.get("difficulty", "rookie")),
			"car": str(text.get("own_car", "blade"))})
	handover = {"mission": str(text.get("handover", "c1_m1")), "config": cfg, "place": place, "car": car_id, "skipped": skipped_all}
	_free_race()
	_free_garage()
	finished.emit(handover)
	if bool(options.get("standalone", false)) and not cfg.is_empty():
		overlay.call("set_bars", false, true)
		overlay.call("fade", 0.0, 0.4)
		mission_race = Race.start(cfg)
		add_child(mission_race)


# --- Time and input ----------------------------------------------------------------

func _process(delta: float) -> void:
	if not manual:
		advance(delta)


func advance(delta: float) -> void:
	clock += delta
	if manual:
		overlay.call("tick", delta)
	if scene != null and is_instance_valid(scene):
		scene.call("advance", delta)
	if scene != null and is_instance_valid(scene):
		if beat in ["shift", "slot", "after", "stand", "own"] and clock > float(scene.call("length")) - 0.6 and not _fading_out:
			_fading_out = true
			overlay.call("fade", 1.0, 0.25 if reduced else 0.6)
	if coach != null and is_instance_valid(coach) and manual:
		coach.call("step", delta)
	for l: Array in _lines:
		if l.size() == 3 and clock >= float(l[0]):
			l.append(true)
			var who: Dictionary = (text.get("speakers", {}) as Dictionary).get(str(l[1]), {})
			overlay.call("say", str(who.get("mark", "driver")), str(who.get("name", l[1])), str(l[2]), "scene")
	if _card_at >= 0.0 and clock >= _card_at:
		_card_at = -1.0
		if beat == "shift":
			overlay.call("clear_card")
		else:
			var card: Array = beat_def(beat).get("card", [])
			if card.size() == 2:
				overlay.call("show_card", str(card[0]), str(card[1]))
	_step_hold(delta)


## Any button held 0.5 s skips the scene; the ring fills while it is held.
func _step_hold(delta: float) -> void:
	var can := beat in ["shift", "slot", "grid", "after", "stand", "own"]
	if can and not _holding.is_empty():
		_hold += delta
		if _hold >= HOLD_SKIP:
			_hold = 0.0
			_holding.clear()
			skip_scene()
	else:
		_hold = 0.0
	overlay.call("set_hold", clampf(_hold / HOLD_SKIP, 0.0, 1.0) if can else 0.0)


func _input(event: InputEvent) -> void:
	var key := ""
	var down := false
	if event is InputEventKey and not event.echo:
		key = "k%d" % (event as InputEventKey).physical_keycode
		down = event.pressed
	elif event is InputEventJoypadButton:
		key = "j%d" % (event as InputEventJoypadButton).button_index
		down = event.pressed
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if overlay != null and overlay.skip_button.visible and overlay.skip_button.get_global_rect().has_point(mb.position):
			return
		key = "m%d" % mb.button_index
		down = mb.pressed
	elif event is InputEventScreenTouch:
		key = "t%d" % (event as InputEventScreenTouch).index
		down = event.pressed
	if key.is_empty():
		return
	if down:
		_holding[key] = true
	else:
		_holding.erase(key)


func _music(mode: String) -> void:
	var a: Variant = options.get("audio", null)
	if a != null and is_instance_valid(a) and (a as Object).has_method("music"):
		a.call("music", mode)


func _exit_tree() -> void:
	InputSetup.release_driving()
	if _own_story and story != null:
		story.call("disarm")
