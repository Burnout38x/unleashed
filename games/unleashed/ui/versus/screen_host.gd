extends RefCounted
## Opens a screen from ui/versus/ on a menu host (ui/menus/menu_app.gd) the way
## MenuApp.open() opens a registered one. It works before the lead adds the screens to
## MenuApp.SCREENS (versus/WIRING.md), and the screens use it for their own navigation,
## so the same code runs registered or not.

const PATHS := {
	"versus": "res://games/unleashed/ui/versus/versus_hub.gd",
	"versus_setup": "res://games/unleashed/ui/versus/versus_screen.gd",
	"local": "res://games/unleashed/ui/versus/local_screen.gd",
	"daily": "res://games/unleashed/daily/daily_screen.gd",
}


static func open(app: Control, screen_name: String, args: Dictionary = {}) -> Control:
	var registered: Dictionary = app.get_script().get_script_constant_map().get("SCREENS", {})
	if registered.has(screen_name):
		return app.call("open", screen_name, args)
	var holder: Control = app.get("_holder")
	var stack: Array = app.get("_stack")
	var current: Control = app.call("top")
	if current != null:
		var f := app.get_viewport().gui_get_focus_owner()
		current.set_meta("last_focus", f if f != null and current.is_ancestor_of(f) else false)
		current.visible = false
	var screen: Control = (load(PATHS[screen_name]) as Script).new()
	screen.set_meta("screen_name", screen_name)
	screen.set("app", app)
	screen.set("args", args)
	screen.position = Vector2.ZERO
	screen.size = holder.size
	holder.add_child(screen)
	stack.append(screen)
	screen.call("build")
	screen.call("relayout", holder.size, app.call("narrow"))
	app.call("_focus_screen", screen)
	app.call("_update_hints")
	app.emit_signal("screen_changed", screen_name)
	return screen
