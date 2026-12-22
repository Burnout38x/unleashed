extends HBoxContainer
## Coins and Embers with their icons, for the top right of every screen: one small control, the same everywhere.
## Put one in a screen's header (screen.gd's `header`), or once in the menu app (see ui/home/WIRING.md):
##   var chip := WalletChip.new()
##   header.add_child(chip)           # call chip.refresh() when the screen is shown again
## It hides itself when the economy slice is missing. Text is the label role, icons from the set, tokens only.

const Look := preload("res://games/unleashed/ui/menus/look.gd")
const Data := preload("res://games/unleashed/ui/menus/game_data.gd")

var _coins: Label
var _embers: Label


func _init() -> void:
	name = "Wallet"
	add_theme_constant_override("separation", Look.GAP)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_coins = _pair("coin")
	_embers = _pair("ember")
	refresh()


func _pair(icon_name: String) -> Label:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Look.GAP_SMALL)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ic := Look.icon(icon_name, Look.T.ICON, Look.WHITE)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ic)
	var l := Look.text("0", "body_strong")
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	add_child(row)
	return l


func refresh() -> void:
	var w := Data.wallet()
	visible = bool(w["live"])
	_coins.text = _commas(int(w["coins"]))
	_embers.text = _commas(int(w["embers"]))
	tooltip_text = "%s coins, %s Embers" % [_coins.text, _embers.text]
	accessibility_name = tooltip_text


static func _commas(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return ("-" if n < 0 else "") + s + out
