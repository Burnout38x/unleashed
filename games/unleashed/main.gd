extends Node
## Unleashed's front door: the title, the main menu and every menu screen, and
## the way into a race, the sandbox (the grey test track) and back.
##
## Built in code from scripts loaded by path, so it runs the same on its own and
## inside the launcher (where this project's settings, input map and class
## names are not applied). The launcher owns Escape and the gamepad Start
## button (its pause menu); the game never uses them.
##
## Story: the Story screen (ui/story/story_screen.gd) starts a mission with
## request("race", config) like every other screen; when that race is left
## (its results, or Leave in the pause menu) the menus open the story's
## result page. The Story radio setting is handed to the story at start.
## Smooth motion: the tree's physics interpolation is on while the game runs.
##
## Races: the race slice's way in (race/race.gd: Race.start(config), signal
## dismissed(choice, results)) when it is in the pack, else the sandbox.
## In a race or the sandbox, G or the gamepad Back button opens the settings
## overlay, whose Leave button comes back here. The Pause button (the race
## display's, the free drive display's) and keyboard P in a race open the pause
## menu (race/pause_menu.gd): Resume, Restart, Settings (that same overlay),
## Leave. The scene stays paused while either is open, so sound and rumble
## stop (race/race_feedback.gd), and Resume returns to where it was. That is
## the touch route to the settings and the way out on a phone.
## Leaving the game puts the engine back: settings/graphics_apply.gd's globals,
## the input actions scripts/input_setup.gd added, the sound node (its buses
## go with it), then core/session_state.gd's restore() when that file exists.
##
## Sound: one audio/audio.gd node, made once after the session capture and
## freed on leaving. Menu music plays on the menus; a race starts its own
## music from race_state; the sandbox is quiet. Menus play interface sounds
## through Audio.find(get_tree()).ui(name).

const GAME_ID := "unleashed"
const SANDBOX := "res://games/unleashed/sandbox/sandbox.tscn"
const SESSION_STATE := "res://games/unleashed/core/session_state.gd"
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const MenuInput := preload("res://games/unleashed/ui/menus/menu_input.gd")
const MenuApp := preload("res://games/unleashed/ui/menus/menu_app.gd")
const Settings := preload("res://games/unleashed/settings/settings.gd")
const GraphicsApply := preload("res://games/unleashed/settings/graphics_apply.gd")
const PanelScript := preload("res://games/unleashed/scripts/graphics_panel.gd")
const Data := preload("res://games/unleashed/ui/menus/game_data.gd")
const AUDIO := "res://games/unleashed/audio/audio.gd"
const PauseMenu := preload("res://games/unleashed/race/pause_menu.gd")
const PROLOGUE := "res://games/unleashed/prologue/prologue.gd"
const PrologueProgress := preload("res://games/unleashed/prologue/progress.gd")
const Hooks := preload("res://games/unleashed/race/race_hooks.gd")
const GetReady := preload("res://games/unleashed/ready/get_ready.gd")

signal scene_started(kind: String)
signal scene_left(kind: String)

var menu_layer: CanvasLayer
var menu: Control
## The running scene (sandbox or race), or null in the menus.
var playing: Node = null
## "sandbox" or "race" while one runs, else "".
var playing_kind := ""
## The settings overlay this node adds over a race (the sandbox has its own).
var race_panel: CanvasLayer = null
## The config of the last race started (tests read it).
var last_race_config := {}
var _preparing := false
## The game's sound node (null without audio/audio.gd).
var audio: Node = null
## The pause menu while it is open (hidden, not freed, while its Settings are shown).
var pause_menu: CanvasLayer = null
var _tree_paused_by_menu := false
var _left := false
## True when the race being left ended with its results (not Leave).
var _race_finished := false
## A career race waiting for the rival intro to be accepted (rivals/ui/rival_screen.gd).
var _pending_career := {}


func anyplay_game_id() -> String:
	return GAME_ID


func _enter_tree() -> void:
	var session := _session_state()
	if session != null and session.has_method("capture"):
		session.call("capture", get_tree())


func _ready() -> void:
	tree_exiting.connect(_on_leaving)
	InputSetup.ensure_actions()
	MenuInput.ensure_actions()
	# Cars move smoothly on 90 and 120 Hz screens (session_state.gd puts it back).
	get_tree().physics_interpolation = true
	GraphicsApply.set_scene(null)
	Settings.load_all()
	Settings.sync_story_radio()
	_make_audio()
	Settings.apply()
	menu_layer = CanvasLayer.new()
	menu_layer.name = "Menus"
	menu_layer.layer = 20
	add_child(menu_layer)
	menu = MenuApp.new()
	menu.name = "MenuApp"
	menu_layer.add_child(menu)
	menu.connect("action_requested", _on_menu_request)
	if GetReady.wanted():
		await GetReady.prepare(self, GetReady.CORE, "Getting Unleashed ready")
	menu.call("open", "title")
	if ResourceLoader.exists(PROLOGUE) and not PrologueProgress.new().done():
		start_prologue(false)
	else:
		_music("menu")
	print("%s: menus ready (race slice %s)" % [GAME_ID, "found" if Data.race_available() else "not found, races open the sandbox"])


func _on_menu_request(what: String, data: Dictionary) -> void:
	match what:
		"test_drive":
			start_sandbox()
		"race":
			if str(data.get("event_type", "")) == "grudge":
				data = Hooks.begin_grudge(data)
			start_race(data)
		"odyssey_trial":
			start_race(Hooks.trial_config(data))
		"prologue":
			start_prologue(bool(data.get("replay", true)))
		"career_race":
			_start_career_race(data)
		"rival_intro_done":
			var pending := _pending_career
			_pending_career = {}
			if not pending.is_empty():
				start_race(pending)
		"back_from_root":
			pass


## The opening (first launch, or a replay from Story). It ends in mission 1's race.
func start_prologue(replay: bool) -> void:
	_stop_playing()
	_music("off")
	var p: Node = (load(PROLOGUE) as Script).new()
	p.name = "Prologue"
	p.set("options", {"audio": audio, "replay": replay, "driver_hook": _prologue_driver_hook})
	add_child(p)
	p.connect("finished", _on_prologue_finished)
	p.connect("beat_started", func(_id: String) -> void:
		var r: Variant = p.get("race")
		GraphicsApply.set_scene(r if r is Node and is_instance_valid(r) else p)
		Settings.apply())
	_show_scene(p, "prologue")
	if GetReady.wanted():
		GetReady.cover(p, "Getting Unleashed ready")


## The opening's scenes show drivers too: every car a scene shows gets one when it has none.
func _prologue_driver_hook(_scene_id: String, cars: Dictionary) -> void:
	const Driver := preload("res://games/unleashed/driver/driver.gd")
	for id: Variant in cars:
		var n: Variant = cars[id]
		if not (n is Node):
			continue
		var look: Node = (n as Node).get_node_or_null("Body")
		if look == null:
			look = n
		if look is Node3D and Driver.of(look) == null:
			Driver.attach(null, look as Node3D, str(look.get_meta("car_id", id)), str(id))

func _on_prologue_finished(handover: Dictionary) -> void:
	var cfg: Dictionary = handover.get("config", {})
	if cfg.is_empty():
		back_to_menu()
		return
	start_race(cfg)   # event_type "story": leaving it opens the story's result page as today


## A career race: with a Rival in the district the intro comes first, then the race.
func _start_career_race(config: Dictionary) -> void:
	var prepared := Hooks.prepare_career(config)
	var rival := str(prepared.get("rival", ""))
	if rival.is_empty():
		start_race(prepared)
		return
	_pending_career = prepared
	var d := int(prepared.get("district", 1))
	(load("res://games/unleashed/rivals/rivals.gd") as Script).call("shared").call("announce", d)
	menu.call("open", "rivals", {"page": "intro", "district": d, "car": str(prepared.get("player_car", "blade")),
			"difficulty": str(prepared.get("difficulty", "pro"))})


## Opens the grey track sandbox; its settings overlay has the way back.
func start_sandbox() -> void:
	_stop_playing()
	_music("off")
	var scene := load(SANDBOX) as PackedScene
	var sandbox := scene.instantiate()
	var panel: Variant = null
	add_child(sandbox)
	panel = sandbox.get("graphics")
	if panel != null:
		panel.set("leave_text", "Leave test drive")
		panel.connect("leave_requested", back_to_menu)
		# The overlay keeps working while the pause menu pauses the free drive.
		(panel as Node).process_mode = Node.PROCESS_MODE_ALWAYS
		panel.connect("closed", _on_settings_closed)
	var hud: Variant = sandbox.get("hud")
	if hud != null and (hud as Object).has_signal("pause_pressed"):
		hud.connect("pause_pressed", open_pause_menu)
	_show_scene(sandbox, "sandbox")


## Starts a race through the race slice, or opens the sandbox without it.
func start_race(config: Dictionary) -> void:
	if _preparing:
		return   # a race is already on its way
	last_race_config = config.duplicate(true)
	if not Data.race_available():
		start_sandbox()
		return
	_stop_playing()
	if GetReady.wanted():
		_preparing = true
		await GetReady.prepare(self, PackedStringArray(["tracks/" + str(config.get("track", "lowtide"))]), "Getting the race ready")
		_preparing = false
	# Off before the race is added: its Grid state starts the race music.
	_music("off")
	var race_script := load(Data.RACE) as Script
	var race: Node = race_script.call("start", config)
	add_child(race)
	if race.has_signal("dismissed"):
		race.connect("dismissed", _on_race_dismissed.bind(race))
	if race.has_signal("pause_requested"):
		race.connect("pause_requested", open_pause_menu)
	race_panel = PanelScript.new()
	race_panel.name = "RaceSettings"
	race_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	race_panel.set("scene", race)
	race_panel.set("leave_text", "Leave race")
	add_child(race_panel)
	race_panel.connect("leave_requested", back_to_menu)
	race_panel.connect("closed", _on_race_panel_closed)
	_show_scene(race, "race")
	if GetReady.wanted():
		GetReady.cover(race, "Getting the race ready")


func _show_scene(node: Node, kind: String) -> void:
	playing = node
	playing_kind = kind
	menu_layer.visible = false
	menu.set_process_input(false)
	GraphicsApply.set_scene(node)
	Settings.apply()
	scene_started.emit(kind)


func _on_race_dismissed(choice: String, _results: Dictionary, race: Node) -> void:
	# A Grudge match goes on with its next sprint (Restart counts as Next: the sprint was recorded).
	if choice in ["next", "restart"] and str(last_race_config.get("event_type", "")) == "grudge":
		var again := Hooks.next_sprint(last_race_config)
		if not again.is_empty():
			start_race(again)
			return
	if choice == "restart" and is_instance_valid(race) and race.has_method("restart"):
		race.call("restart")
		GraphicsApply.set_scene(race)
		Settings.apply()
		return
	_race_finished = true
	back_to_menu()


## In a race, G (or the gamepad Back button) opens the settings overlay and pauses.
func _unhandled_input(event: InputEvent) -> void:
	if playing_kind != "race" or race_panel == null:
		return
	if event.is_action_pressed(InputSetup.GRAPHICS):
		race_panel.call("toggle")
		if race_panel.call("is_open"):
			_set_race_paused(true)
		get_viewport().set_input_as_handled()


func _on_race_panel_closed() -> void:
	if pause_menu != null:
		pause_menu.visible = true
		return
	_set_race_paused(false)


## The free drive's settings overlay closed: back to the pause menu if it is open.
func _on_settings_closed() -> void:
	if pause_menu != null:
		pause_menu.visible = true
		_set_free_car_input(false)


func is_pause_menu_open() -> bool:
	return pause_menu != null


## Pauses the race or the free drive and shows the pause menu (once).
func open_pause_menu() -> void:
	if playing == null or not is_instance_valid(playing) or pause_menu != null:
		return
	var panel := _settings_panel()
	if panel != null and bool(panel.call("is_open")):
		return
	if playing_kind == "race":
		_set_race_paused(true)
	if not get_tree().paused:
		# The free drive, or a race not running yet (grid, countdown): pause the tree.
		get_tree().paused = true
		_tree_paused_by_menu = true
	InputSetup.release_driving()
	_set_free_car_input(false)
	pause_menu = PauseMenu.new()
	pause_menu.name = "PauseMenu"
	pause_menu.set("leave_text", "Leave race" if playing_kind == "race" else "Leave test drive")
	pause_menu.set("can_restart", playing.has_method("restart") or playing.has_method("restart_at_grid"))
	add_child(pause_menu)
	pause_menu.connect("chosen", _on_pause_choice)


func _on_pause_choice(what: String) -> void:
	match what:
		"resume":
			_close_pause_menu()
			_resume_scene()
		"restart":
			_close_pause_menu()
			_resume_scene()
			if playing_kind == "race" and playing.has_method("restart"):
				playing.call("restart")
				GraphicsApply.set_scene(playing)
				Settings.apply()
			elif playing.has_method("restart_at_grid"):
				playing.call("restart_at_grid")
		"settings":
			var panel := _settings_panel()
			if panel != null:
				pause_menu.visible = false
				panel.call("open_panel")
		"leave":
			back_to_menu()


func _settings_panel() -> CanvasLayer:
	if playing_kind == "race":
		return race_panel
	if playing != null and is_instance_valid(playing):
		var p: Variant = playing.get("graphics")
		if p is CanvasLayer:
			return p
	return null


func _close_pause_menu() -> void:
	if pause_menu != null:
		remove_child(pause_menu)
		pause_menu.queue_free()
		pause_menu = null


## The free drive's car takes no input while the pause menu or its settings are open.
func _set_free_car_input(on: bool) -> void:
	if playing_kind != "sandbox" or playing == null or not is_instance_valid(playing):
		return
	var car: Variant = playing.get("car")
	if car is Object and "input_enabled" in car:
		(car as Object).set("input_enabled", on)


func _resume_scene() -> void:
	_set_free_car_input(true)
	if playing_kind == "race":
		_set_race_paused(false)
	if _tree_paused_by_menu:
		get_tree().paused = false
	_tree_paused_by_menu = false


func _set_race_paused(on: bool) -> void:
	if playing == null or not is_instance_valid(playing):
		return
	var manager: Variant = playing.get("manager")
	if manager == null or not (manager as Object).has_method("pause"):
		return
	var running: bool = manager.call("is_running") if (manager as Object).has_method("is_running") \
			else String((manager as Object).get("state")) == "Racing"
	if on and running and not bool(playing.get_meta("paused_by_menu", false)):
		manager.call("pause", true)
		playing.set_meta("paused_by_menu", true)
	elif not on and bool(playing.get_meta("paused_by_menu", false)):
		manager.call("pause", false)
		playing.set_meta("paused_by_menu", false)
	if on:
		InputSetup.release_driving()


## Leaves the sandbox or race and shows the main menu.
func back_to_menu() -> void:
	var kind := playing_kind
	# A story race comes back to the story's result page.
	var story_race := kind == "race" and str(last_race_config.get("event_type", "")) == "story"
	_stop_playing()
	menu_layer.visible = true
	menu.set_process_input(true)
	menu.call("back_to", "main")
	if story_race:
		if _race_finished:
			menu.call("open", "story", {"page": "result"})
		else:
			# Left before the end: back to that mission's brief, not an older result.
			menu.call("open", "story", {"page": "brief", "mission": str(last_race_config.get("event_id", ""))})
	if kind == "race" and _race_finished and str(last_race_config.get("event_type", "")) == "daily":
		menu.call("open", "daily", {"pay": Hooks.last.get("daily", {})})
	var trial: Dictionary = last_race_config.get("odyssey", {})
	if kind == "race" and _race_finished and not trial.is_empty() and bool(Hooks.last.get("trial_met", false)):
		var granted := bool((Hooks.last.get("trial", {}) as Dictionary).get("granted_now", false))
		menu.call("open", "odyssey", {"car": str(trial.get("car", "")), "just_earned": str(trial.get("car", "")) if granted else ""})
	_race_finished = false
	_music("menu")
	if kind != "":
		scene_left.emit(kind)


func _stop_playing() -> void:
	InputSetup.release_driving()
	_close_pause_menu()
	if _tree_paused_by_menu and is_inside_tree():
		get_tree().paused = false
	_tree_paused_by_menu = false
	if race_panel != null:
		race_panel.queue_free()
		remove_child(race_panel)
		race_panel = null
	if playing != null and is_instance_valid(playing):
		remove_child(playing)
		playing.queue_free()
	playing = null
	playing_kind = ""
	GraphicsApply.set_scene(null)


## Makes the sound node once (after the session capture in _enter_tree).
func _make_audio() -> void:
	if not ResourceLoader.exists(AUDIO):
		return
	var script := load(AUDIO) as Script
	var found: Node = script.call("find", get_tree()) if script.has_method("find") else null
	if found != null:
		audio = found
		return
	audio = script.new()
	add_child(audio)


func _music(mode: String) -> void:
	if audio != null and is_instance_valid(audio) and audio.has_method("music"):
		audio.call("music", mode)


func _session_state() -> Script:
	if ResourceLoader.exists(SESSION_STATE):
		return load(SESSION_STATE) as Script
	return null


func _on_leaving() -> void:
	if _left:
		return
	_left = true
	InputSetup.release_driving()
	# The sound node has already left the tree with this one (its _exit_tree
	# stopped every sound and removed the buses it made); free it.
	if audio != null and is_instance_valid(audio) and audio.get_parent() == self:
		audio.queue_free()
	audio = null
	InputSetup.remove_actions()
	GraphicsApply.restore_globals()
	var session := _session_state()
	if session != null and session.has_method("restore"):
		session.call("restore")
	Settings.shutdown()
