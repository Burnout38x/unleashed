extends "res://games/unleashed/ui/menus/screen.gd"
## Play with others: Versus (computer drivers), Local (split screen) and Online,
## which is a "Coming soon" tile with nothing behind it.

const Host := preload("res://games/unleashed/ui/versus/screen_host.gd")
const Budget := preload("res://games/unleashed/local/budget.gd")

var _local: Button
var _versus: Button


func build() -> void:
	var b := make_page("Versus", "Race for fun, no career needed")
	var list := make_list(b, Look.GAP_SMALL)
	_versus = make_tile("Versus race", "Computer drivers, your rules", true, "versus")
	_versus.name = "Tile_versus"
	_versus.pressed.connect(func() -> void: Host.open(app, "versus_setup"))
	list.add_child(_versus)
	var klass := Budget.this_device()
	var local_line := "Two to four on one screen" if klass == Budget.DESKTOP else \
			("Two players on this tablet" if klass == Budget.TABLET else "Needs a tablet or a computer")
	_local = make_tile("Local play", local_line, false, "local")
	_local.name = "Tile_local"
	_local.disabled = klass == Budget.PHONE
	_local.pressed.connect(func() -> void: Host.open(app, "local"))
	list.add_child(_local)
	var online := make_tile("Online", "Coming soon", false, "online")
	online.name = "Tile_online"
	online.disabled = true
	list.add_child(online)


func first_focus() -> Control:
	return _versus


func relayout(area: Vector2, narrow: bool) -> void:
	super.relayout(area, narrow)
	set_column(area, 720.0)
