extends Node3D
## Runs the whole opening on its own, from the first scene to the start of
## chapter 1, mission 1, until main.gd's lines in prologue/WIRING.md are in:
##   godot --path <project> res://games/unleashed/prologue/prologue.tscn
## Sets up what main.gd would (input actions, settings, the sound node) and
## puts it all back on leaving. Command line: -- --replay (from the top).

const Prologue := preload("res://games/unleashed/prologue/prologue.gd")
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const Settings := preload("res://games/unleashed/settings/settings.gd")
const GraphicsApply := preload("res://games/unleashed/settings/graphics_apply.gd")
const AUDIO := "res://games/unleashed/audio/audio.gd"

var prologue: Node
var audio: Node


func _ready() -> void:
	InputSetup.ensure_actions()
	get_tree().physics_interpolation = true
	Settings.load_all()
	if ResourceLoader.exists(AUDIO):
		audio = (load(AUDIO) as Script).new()
		add_child(audio)
	Settings.apply()
	prologue = Prologue.new()
	prologue.name = "Prologue"
	prologue.options = {"audio": audio, "standalone": true, "replay": OS.get_cmdline_user_args().has("--replay")}
	add_child(prologue)


func _exit_tree() -> void:
	InputSetup.release_driving()
	InputSetup.remove_actions()
	GraphicsApply.restore_globals()
	Settings.shutdown()
