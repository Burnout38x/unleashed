extends Button
## The Odyssey banner for the main menu (slice S19): one row that says what the Odyssey
## calendar is doing, so a player sees the countdown on Home. It is a button that opens the
## Odyssey screen. Put it above the list in ui/menus/screens/main_menu.gd:
##
##   const OdysseyBanner := preload("res://games/unleashed/ui/odyssey/odyssey_banner.gd")
##   var banner := OdysseyBanner.new()
##   banner.app = app
##   list_box.add_child(banner)            # and call banner.refresh() from the screen's refresh()
##
## Tones: "open" a window is open (teal edge), "encore" (ember edge), "soon" the next window's
## countdown, "locked" District 3 not cleared yet. Large target (72 dp, 56 on a short screen),
## takes the focus like a menu row, no motion beyond the press feedback.

const T := preload("res://games/unleashed/style/tokens.gd")
const Look := preload("res://games/unleashed/ui/menus/look.gd")
const Inputs := preload("res://games/unleashed/ui/odyssey/odyssey_data.gd")
const View := preload("res://games/unleashed/calendar/odyssey_view.gd")

## The menu app (menu_app.gd); the banner opens "odyssey" on it.
var app: Control
## What the banner shows now: View.banner's answer.
var info: Dictionary = {}
## Tests and captures: a scenario for odyssey_data.gd instead of the player's profile.
var scenario: Dictionary = {}

var _slit: ColorRect
var _icon: Control
var _title: Label
var _line: Label
var _timer: Timer
var _dense := false


func _init() -> void:
	name = "OdysseyBanner"
	theme = Look.theme()
	theme_type_variation = "ListRow"
	focus_mode = Control.FOCUS_ALL
	custom_minimum_size = Vector2(0, 72)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clip_contents = true
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Look.GAP)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = Look.GAP
	row.offset_right = -Look.GAP_SMALL - 4
	row.offset_top = Look.GAP_SMALL
	row.offset_bottom = -Look.GAP_SMALL
	add_child(row)
	_slit = ColorRect.new()
	_slit.custom_minimum_size = Vector2(3, 0)
	_slit.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_slit)
	_icon = Look.icon("odyssey", T.ICON, T.WHITE)
	_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_icon)
	var words := VBoxContainer.new()
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 2)
	row.add_child(words)
	_title = Look.text("", "title")
	_title.clip_text = true
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	words.add_child(_title)
	_line = Look.text("", "label", T.TEXT_2)
	_line.clip_text = true
	_line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	words.add_child(_line)
	var chev := Look.icon("chevron_right", T.ICON, T.TEXT_2)
	chev.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(chev)
	Look.Style.Motion.add_press_feedback(self)
	pressed.connect(_on_pressed)


func _ready() -> void:
	_timer = Timer.new()
	_timer.wait_time = 5.0
	_timer.one_shot = false
	_timer.timeout.connect(refresh)
	add_child(_timer)
	_timer.start()
	refresh()


## Reads the calendar again and rewrites the two lines. Safe to call at any time.
func refresh() -> void:
	var inputs := Inputs.gather(scenario)
	if not bool(inputs.ok):
		visible = false
		return
	info = View.banner(inputs.cfg, inputs.state, inputs.st, Inputs.now_unix(inputs), Inputs.options(inputs))
	visible = bool(info.show)
	_apply()


## Draws it a step smaller on a short screen (a phone held sideways); the tap area stays 48 dp.
func set_dense(dense: bool) -> void:
	_dense = dense
	custom_minimum_size.y = 56 if dense else 72
	_title.theme_type_variation = "TextTitleSmall" if dense else "TextTitle"
	_line.theme_type_variation = "TextCaption" if dense else "TextLabel"


func _apply() -> void:
	var tone: String = info.get("tone", "soon")
	_title.text = str(info.get("title", ""))
	_line.text = str(info.get("line", ""))
	_slit.color = T.TEAL if tone == "open" else (T.EMBER if tone == "encore" else T.LINE_STRONG)
	tooltip_text = "%s. %s" % [_title.text, _line.text]
	accessibility_name = tooltip_text


func _on_pressed() -> void:
	if app != null:
		Look.sound(app, "select")
		app.call("open", "odyssey")
