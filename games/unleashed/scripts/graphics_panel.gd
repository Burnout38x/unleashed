extends CanvasLayer
## The in-game settings overlay: the full Settings screen (graphics first) over
## the running scene, dimmed so the changes show behind it. Opened and closed
## with G or the gamepad Back button (B or Backspace also close it); touch uses
## the GFX button and the Close button. Every change is stored and applied at
## once to this scene's viewport, sun, environment and near detail through the
## render profile (settings/graphics_apply.gd; the camera's far plane is left alone).
##
## Kept from the prototype panel: closed, toggle(), is_open(), open_panel(),
## close_panel(), load_and_apply(), apply(), set_setting(), get_setting(), and
## the sun and environment fields (the scene's own nodes are found either way).
## New: set leave_text before adding it to show a button that emits
## leave_requested (the front door uses it to go back to the menu).

signal closed
signal leave_requested

const Settings := preload("res://games/unleashed/settings/settings.gd")
const GraphicsApply := preload("res://games/unleashed/settings/graphics_apply.gd")
const MenuApp := preload("res://games/unleashed/ui/menus/menu_app.gd")

var sun: DirectionalLight3D
var environment: Environment
## The scene the graphics apply to; empty means this node's parent.
var scene: Node = null
## Text of the leave button ("" hides it).
var leave_text := ""

var app: Control


func _ready() -> void:
	layer = 50
	visible = false
	load_and_apply()


func is_open() -> bool:
	return visible


func open_panel() -> void:
	if visible:
		return
	visible = true
	app = MenuApp.new()
	app.name = "SettingsOverlay"
	app.set("mode", "overlay")
	add_child(app)
	app.connect("action_requested", _on_request)
	var a := {"tab": "graphics", "overlay": true}
	if not leave_text.is_empty():
		a["leave_text"] = leave_text
	app.call("open", "settings", a)


func close_panel() -> void:
	if not visible:
		return
	visible = false
	if app != null:
		app.queue_free()
		remove_child(app)
		app = null
	closed.emit()


func toggle() -> void:
	if visible:
		close_panel()
	else:
		open_panel()


func _on_request(what: String, _data: Dictionary) -> void:
	match what:
		"back_from_root":
			close_panel()
		"leave_scene":
			close_panel()
			leave_requested.emit()


## Registers the scene and puts every setting into effect.
func load_and_apply() -> void:
	GraphicsApply.set_scene(scene if scene != null else get_parent())
	Settings.load_all()
	Settings.apply()


func apply() -> void:
	GraphicsApply.set_scene(scene if scene != null else get_parent())
	Settings.apply()


## Changes one setting by its key (see settings/schema.gd).
func set_setting(key: String, value: Variant) -> void:
	Settings.set_value(key, value)


func get_setting(key: String) -> Variant:
	return Settings.get_value(key)
