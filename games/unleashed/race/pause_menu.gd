extends CanvasLayer
## The pause menu over a race or the free drive: Resume, Restart, Settings
## (the in game settings overlay: graphics, sound, controls and the rest) and
## Leave. main.gd opens it from the race display's Pause button, keyboard P
## and the free drive display's Pause button; the scene stays paused while it
## is open. Built with the style system; every button is 48 dp tall or more and
## answers touch, mouse, keyboard and gamepad (focus moves with the arrows or
## D-pad, Enter or A chooses).
##
##   var menu := PauseMenu.new()
##   menu.leave_text = "Leave race"
##   menu.chosen.connect(func(what: String) -> void: ...)   # resume, restart, settings, leave
##   add_child(menu)

signal chosen(what: String)

const Style := preload("res://games/unleashed/style/style.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const UiScale := preload("res://games/unleashed/race/ui_scale.gd")

## Text of the Leave button.
var leave_text := "Leave"
## Show Restart (false hides it).
var can_restart := true
## The panel fits inside this many dp of the view's short side.
const FIT_DP := 360.0

## id -> Button (resume, restart, settings, leave).
var buttons := {}

var _panel: PanelContainer
var _root: Control
var _scrim: ColorRect


func _ready() -> void:
	layer = 45
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.name = "PauseRoot"
	Style.adopt(_root)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_scrim = ColorRect.new()
	_scrim.color = T.SCRIM
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_scrim)
	var centre := CenterContainer.new()
	centre.name = "Centre"
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scrim.add_child(centre)
	var panel := PanelContainer.new()
	panel.theme = Style.theme()
	panel.theme_type_variation = "Dialog"
	panel.custom_minimum_size = Vector2(320, 0)
	_panel = panel
	centre.add_child(panel)
	var stack := Style.stack(T.S3)
	panel.add_child(stack)
	stack.add_child(Style.text("Paused", "title"))
	_add_now_playing(stack)
	stack.add_child(Style.gap(T.S2))
	var specs := [["resume", "Resume", "primary", "play"], ["restart", "Restart", "secondary", "restart"],
			["settings", "Settings", "secondary", "settings"], ["leave", leave_text, "secondary", "exit"]]
	for s: Array in specs:
		if s[0] == "restart" and not can_restart:
			continue
		var b := Style.button(s[1], s[2], s[3], true)
		b.name = String(s[1]).replace(" ", "")
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var id: String = s[0]
		b.pressed.connect(func() -> void: chosen.emit(id))
		stack.add_child(b)
		buttons[id] = b
	get_viewport().size_changed.connect(_arrange)
	visibility_changed.connect(_on_visibility)
	_arrange()
	# Once the rows have their real size, fit again to the panel's true height.
	_arrange.call_deferred()
	_focus.call_deferred()


## "Now playing: <title> · <genre>" (secondary text) and a Next song button, from the game's audio node.
## Nothing when no song plays; the button is hidden once the audio says there is nothing to skip to.
func _add_now_playing(stack: Control) -> void:
	var a: Node = get_tree().get_first_node_in_group("unleashed_audio") if is_inside_tree() else null
	if a == null or not a.has_method("music_track"):
		return
	var song: Dictionary = a.call("music_track")
	if song.is_empty():
		return
	# One line, cut with an ellipsis when long: a wrapping label has no width yet when the menu is first laid out.
	var line := Style.secondary("Now playing: %s \u00b7 %s" % [song.get("title", ""), song.get("genre", "")], "label", false)
	line.name = "NowPlaying"
	line.autowrap_mode = TextServer.AUTOWRAP_OFF
	line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line.custom_minimum_size.x = 280.0
	stack.add_child(line)
	if not a.has_method("music_next"):
		return
	var off: bool = a.has_method("music_mode") and str(a.call("music_mode")) == "off"
	var next := Style.button("Next song", "ghost", "", true)
	next.name = "NextSong"
	next.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	next.visible = not off
	next.pressed.connect(func() -> void:
		if bool(a.call("music_next")):
			var now: Dictionary = a.call("music_track")
			if not now.is_empty():
				line.text = "Now playing: %s \u00b7 %s" % [now.get("title", ""), now.get("genre", "")]
		else:
			next.visible = false)
	stack.add_child(next)
	buttons["next_song"] = next


func _exit_tree() -> void:
	var vp := get_viewport()
	if vp != null and vp.size_changed.is_connected(_arrange):
		vp.size_changed.disconnect(_arrange)


func _on_visibility() -> void:
	if visible:
		_arrange()
		_focus.call_deferred()


func _focus() -> void:
	var b: Button = buttons.get("resume")
	if b != null and b.is_visible_in_tree():
		b.grab_focus()


## Lays the menu out in dp: the scrim fills the view, the panel sits centred.
func _arrange() -> void:
	if _root == null or not is_inside_tree():
		return
	var view := get_viewport().get_visible_rect().size
	# Real dp (bigger on a big window), but never so big the panel leaves the view.
	var d := clampf(UiScale.scale_for(get_viewport()), 0.5, maxf(minf(view.x, view.y) / FIT_DP, 0.5))
	# The whole panel stays on screen: never so big that its real height (plus a margin) passes the view.
	if _panel != null:
		var need := _panel.get_combined_minimum_size()
		d = minf(d, minf(view.y / maxf(need.y + 24.0, 1.0), view.x / maxf(need.x + 24.0, 1.0)))
		d = maxf(d, 0.3)
	_root.scale = Vector2(d, d)
	_root.size = view / d
	_scrim.position = Vector2.ZERO
	_scrim.size = view / d
	var centre: Control = _scrim.get_node("Centre")
	centre.position = Vector2.ZERO
	centre.size = view / d


## B, Backspace or the panel back action resume, as the design's Back does everywhere.
func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if (event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).physical_keycode == KEY_BACKSPACE) \
			or (event is InputEventJoypadButton and event.pressed and (event as InputEventJoypadButton).button_index == JOY_BUTTON_B):
		get_viewport().set_input_as_handled()
		chosen.emit("resume")
