extends RefCounted
## The ONLY place outside res://games/unleashed/admin/ that mentions the admin code, and it
## looks by path: when the admin folder is not in the pack (a release build), everything
## here returns null/false and the game behaves as if the panel never existed.
##
##   Loader.available() -> bool
##   Loader.make_trigger() -> Node or null       add to the Settings scene; connect `triggered`
##                                               to open_panel; call its tap() from the build line
##   Loader.make_panel(economy) -> Control or null   add to the tree to show it

const PANEL_PATH := "res://games/unleashed/admin/admin_panel.gd"
const TRIGGER_PATH := "res://games/unleashed/admin/admin_trigger.gd"

## Tests point this at a missing file to act out a release build without the admin folder.
static var panel_path := PANEL_PATH
static var trigger_path := TRIGGER_PATH


static func available() -> bool:
	return ResourceLoader.exists(panel_path) and ResourceLoader.exists(trigger_path)


static func make_trigger() -> Node:
	if not available():
		return null
	return (load(trigger_path) as Script).new()


static func make_panel(economy: RefCounted) -> Control:
	if not available():
		return null
	var panel: Control = (load(panel_path) as Script).new()
	panel.call("setup", economy)
	return panel
