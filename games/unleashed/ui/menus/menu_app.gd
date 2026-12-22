extends Control
## The menu host: a stack of screens, scaled so one unit is one density
## independent pixel (dp), driven by touch, mouse, keyboard and gamepad.
##
## Owners put it in a CanvasLayer, connect action_requested, then call
## open(screen_name). Screens ask for things the menus cannot do themselves
## (start a race, open the sandbox, close an overlay) through request().
##
## Input: menu_input.gd's actions move the focus, choose, go back and switch
## tabs; Escape and the gamepad Start button are left to the launcher.

signal action_requested(what: String, data: Dictionary)
signal screen_changed(screen_name: String)

const Look := preload("res://games/unleashed/ui/menus/look.gd")
const MenuInput := preload("res://games/unleashed/ui/menus/menu_input.gd")
const Background := preload("res://games/unleashed/ui/menus/background.gd")

const SCREENS := {
	"title": "res://games/unleashed/ui/menus/screens/title_screen.gd",
	"main": "res://games/unleashed/ui/menus/screens/main_menu.gd",
	"career": "res://games/unleashed/ui/menus/screens/career.gd",
	"quick_race": "res://games/unleashed/ui/menus/screens/quick_race.gd",
	"time_attack": "res://games/unleashed/ui/menus/screens/time_attack.gd",
	"garage": "res://games/unleashed/ui/menus/screens/garage.gd",
	"shop": "res://games/unleashed/ui/menus/screens/shop.gd",
	"settings": "res://games/unleashed/ui/menus/screens/settings_screen.gd",
	"story": "res://games/unleashed/ui/story/story_screen.gd",
	"odyssey": "res://games/unleashed/ui/odyssey/odyssey_screen.gd",
	"daily": "res://games/unleashed/daily/daily_screen.gd",
	"rivals": "res://games/unleashed/rivals/ui/rival_screen.gd",
	"versus": "res://games/unleashed/ui/versus/versus_hub.gd",
	"versus_setup": "res://games/unleashed/ui/versus/versus_screen.gd",
	"local": "res://games/unleashed/ui/versus/local_screen.gd",
}
## Width (dp) under which screens use their one-column layout.
const NARROW := 760.0
const HINT_HEIGHT := 40.0

## Tests: force the pixels per dp (0 = work it out from the device and window).
static var dp_override := 0.0

## "menu" (full screen, own background) or "overlay" (over a running scene, dimmed).
var mode := "menu"
## Extra data for screens (for example the overlay's leave button text).
var context := {}
## "keys", "pad", "mouse" or "touch": the last kind of input used.
var input_kind := "keys"
## True while something else (the admin panel) takes the input.
var suspended := false
## Pixels per dp in use.
var px_per_dp := 1.0
## The layout area in dp.
var size_dp := Vector2(1280, 720)

var _stack: Array = []
var _holder: Control
var _background: Control
var _dim: ColorRect
var _hints: HBoxContainer
var _hints_key := ""
var _notice: Control = null
var _notice_return: Control = null
var _axis_held := {}
## True while back_to() unwinds the stack (no sound for each step).
var _quiet := false


func _ready() -> void:
	MenuInput.ensure_actions()
	theme = Look.theme()
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if mode == "overlay":
		_dim = ColorRect.new()
		_dim.color = Color(Look.NIGHT, 0.86)
		_dim.mouse_filter = Control.MOUSE_FILTER_STOP
		add_child(_dim)
	else:
		_background = Background.new()
		add_child(_background)
	_holder = Control.new()
	_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_holder)
	_hints = HBoxContainer.new()
	_hints.alignment = BoxContainer.ALIGNMENT_END
	_hints.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hints.add_theme_constant_override("separation", Look.GAP_LARGE)
	add_child(_hints)
	get_viewport().size_changed.connect(_arrange)
	visibility_changed.connect(_arrange)
	if DisplayServer.is_touchscreen_available() and not OS.has_feature("pc"):
		input_kind = "touch"
	_arrange()


## Pixels per dp for this window: fits the design area, and on a phone never
## smaller than the screen's own dp size.
func compute_px_per_dp(pixels: Vector2) -> float:
	if dp_override > 0.0:
		return dp_override
	var tall := pixels.y > pixels.x
	var fit := minf(pixels.x / 412.0, pixels.y / 780.0) if tall else minf(pixels.x / 1280.0, pixels.y / 720.0)
	if OS.has_feature("mobile"):
		var real := DisplayServer.screen_get_scale()
		if OS.has_feature("android"):
			real = DisplayServer.screen_get_dpi() / 160.0
		fit = maxf(fit, real)
	return clampf(fit, 0.5, 6.0)


## Window pixels and canvas units of the viewport this menu draws in.
func _pixels_and_units() -> Array:
	var vp := get_viewport()
	var units := vp.get_visible_rect().size
	var pixels := units
	if vp is Window:
		pixels = Vector2((vp as Window).size)
	elif vp is SubViewport:
		pixels = Vector2((vp as SubViewport).size)
	return [pixels, units]


func _arrange() -> void:
	if not is_inside_tree():
		return
	var pu := _pixels_and_units()
	var pixels: Vector2 = pu[0]
	var units: Vector2 = pu[1]
	if pixels.x <= 0.0 or pixels.y <= 0.0 or units.x <= 0.0:
		return
	var px_per_unit := pixels.x / units.x
	px_per_dp = compute_px_per_dp(pixels)
	var f := px_per_dp / px_per_unit
	scale = Vector2(f, f)
	# Draw text at the size it is shown, so it stays sharp.
	Look.set_text_scale(px_per_dp)
	position = Vector2.ZERO
	size_dp = units / f
	size = size_dp
	for c: Control in [_background, _dim]:
		if c != null:
			c.position = Vector2.ZERO
			c.size = size_dp
	var show_hints := input_kind != "touch"
	var hint_h := HINT_HEIGHT if show_hints else 0.0
	_holder.position = Vector2.ZERO
	_holder.size = Vector2(size_dp.x, size_dp.y - hint_h)
	_hints.visible = show_hints
	var margin := float(Look.Style.safe_margin(size_dp.x))
	_hints.position = Vector2(margin, size_dp.y - HINT_HEIGHT)
	_hints.size = Vector2(size_dp.x - margin * 2.0, HINT_HEIGHT - 8.0)
	for s: Control in _stack:
		s.position = Vector2.ZERO
		s.size = _holder.size
		if s.has_method("relayout"):
			s.call("relayout", _holder.size, narrow())
	if _notice != null:
		_layout_notice()
	_update_hints()


func narrow() -> bool:
	return size_dp.x < NARROW


# --- Screens ------------------------------------------------------------

func top() -> Control:
	return _stack.back() if not _stack.is_empty() else null


func top_name() -> String:
	var t := top()
	return String(t.get_meta("screen_name", "")) if t != null else ""


## Opens a screen on top of the current one.
func open(screen_name: String, args: Dictionary = {}) -> Control:
	var path: String = SCREENS.get(screen_name, "")
	if path.is_empty():
		push_warning("unleashed menus: no screen " + screen_name)
		return null
	var current := top()
	if current != null:
		var f := get_viewport().gui_get_focus_owner()
		current.set_meta("last_focus", f if f != null and current.is_ancestor_of(f) else false)
		current.visible = false
	var screen: Control = (load(path) as Script).new()
	screen.set_meta("screen_name", screen_name)
	screen.set("app", self)
	screen.set("args", args)
	screen.position = Vector2.ZERO
	screen.size = _holder.size
	_holder.add_child(screen)
	_stack.append(screen)
	if current != null and not _quiet:
		Look.sound(self, "select")
	screen.call("build")
	if screen.has_method("relayout"):
		screen.call("relayout", _holder.size, narrow())
	_focus_screen(screen)
	_update_hints()
	screen_changed.emit(screen_name)
	return screen


## Closes the top screen and shows the one below. The first screen is kept
## (its own back goes to the owner through request("back_from_root")).
func back() -> void:
	if _stack.size() <= 1:
		request("back_from_root")
		return
	if not _quiet:
		Look.sound(self, "back")
	var leaving: Control = _stack.pop_back()
	leaving.queue_free()
	_holder.remove_child(leaving)
	var shown := top()
	shown.visible = true
	if shown.has_method("refresh"):
		shown.call("refresh")
	if shown.has_method("relayout"):
		shown.call("relayout", _holder.size, narrow())
	_focus_screen(shown)
	_update_hints()
	screen_changed.emit(top_name())


## Closes every screen down to (and showing) the named one, or opens it fresh.
func back_to(screen_name: String) -> void:
	_quiet = true
	while _stack.size() > 1 and top_name() != screen_name:
		back()
	if top_name() != screen_name:
		clear()
		open(screen_name)
	_quiet = false


func clear() -> void:
	for s: Control in _stack:
		s.queue_free()
	_stack.clear()


func request(what: String, data: Dictionary = {}) -> void:
	if what in ["race", "test_drive"]:
		Look.sound(self, "select")
	action_requested.emit(what, data)


func _focus_screen(screen: Control) -> void:
	var last: Variant = screen.get_meta("last_focus", false)
	if last is Control and is_instance_valid(last) and (last as Control).is_visible_in_tree():
		focus_later(last)
		return
	var first: Control = screen.call("first_focus")
	if first != null:
		focus_later(first)


## Gives c the focus at the end of this frame, if it is still shown then.
static func focus_later(c: Control) -> void:
	_grab_if_shown.call_deferred(c)


static func _grab_if_shown(c: Variant) -> void:
	if c is Control and is_instance_valid(c) and (c as Control).is_visible_in_tree():
		(c as Control).grab_focus()


# --- Notice -------------------------------------------------------------

## A small message with one OK button (used for "coming in the next build"),
## or, given action_text and action, a question with that button and Cancel.
## sound: the interface sound it opens with ("error" for a refusal, "purchase").
func notice(title: String, text: String, action_text: String = "", action: Callable = Callable(), sound: String = "") -> void:
	close_notice()
	if not sound.is_empty():
		Look.sound(self, sound)
	_notice_return = get_viewport().gui_get_focus_owner()
	var cover := ColorRect.new()
	cover.color = Look.T.SCRIM
	cover.mouse_filter = Control.MOUSE_FILTER_STOP
	var actions := [["OK", "primary"]] if action_text.is_empty() else [["Cancel", "secondary"], [action_text, "primary"]]
	var panel := Look.Style.dialog_panel(title, text, actions)
	panel.name = "Panel"
	var made: Array = panel.get_meta("style_buttons")
	var ok: Button = made[made.size() - 1]
	ok.name = "NoticeOK"
	ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ok.pressed.connect(func() -> void:
		close_notice()
		if action.is_valid():
			action.call())
	if made.size() > 1:
		var cancel: Button = made[0]
		cancel.name = "NoticeCancel"
		cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cancel.pressed.connect(close_notice)
	var center := CenterContainer.new()
	center.name = "Center"
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.add_child(panel)
	cover.add_child(center)
	add_child(cover)
	_notice = cover
	_layout_notice()
	focus_later(ok)


func notice_open() -> bool:
	return _notice != null


func close_notice() -> void:
	if _notice == null:
		return
	_notice.queue_free()
	remove_child(_notice)
	_notice = null
	if _notice_return != null and is_instance_valid(_notice_return) and _notice_return.is_visible_in_tree():
		_notice_return.grab_focus()
	elif top() != null:
		_focus_screen(top())
	_notice_return = null


func _layout_notice() -> void:
	_notice.position = Vector2.ZERO
	_notice.size = size_dp
	var panel: Control = _notice.get_node("Center/Panel")
	var w := minf(480.0, size_dp.x - 32.0)
	for l: Node in panel.find_children("*", "Label", true, false):
		(l as Label).custom_minimum_size.x = w - 2.0 * Look.T.S8
	panel.custom_minimum_size = Vector2(w, 0)


# --- Input --------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or _stack.is_empty() or suspended:
		return
	if _guest_input(event):
		get_viewport().set_input_as_handled()
		return
	_note_kind(event)
	var action := _action_of(event)
	if action.is_empty():
		# The release of a menu key is ours too, so the engine's own ui_accept
		# never presses whatever has the focus when the key comes up.
		if not (event is InputEventJoypadMotion):
			for a: String in MenuInput.ALL:
				if event.is_action_released(a):
					get_viewport().set_input_as_handled()
					return
		return
	get_viewport().set_input_as_handled()
	handle_action(action)


## Local play: while players have joined, only the host's device drives the menus (versus/WIRING.md 7).
## A guest's gamepad (or key set) is consumed here and moves nothing.
func _guest_input(event: InputEvent) -> bool:
	var screen := top()
	var join: Variant = screen.get("join") if screen != null else null
	if join == null or not (join as Object).has_method("drives_menus") or (join.get("players") as Array).is_empty():
		return false
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		return not bool(join.call("drives_menus", "pad:%d" % event.device))
	if event is InputEventKey:
		var set_name: String = (load("res://games/unleashed/local/join.gd") as Script).call("key_set", (event as InputEventKey).physical_keycode, (event as InputEventKey).location)
		return not set_name.is_empty() and bool(join.call("has_device", set_name)) and not bool(join.call("drives_menus", set_name))
	return false


## Does what a menu action does. Public so tests and owners can drive it.
func handle_action(action: String) -> void:
	if _notice != null:
		var held := get_viewport().gui_get_focus_owner()
		if action == MenuInput.BACK:
			Look.sound(self, "back")
			close_notice()
		elif action == MenuInput.ACCEPT and held is BaseButton and _notice.is_ancestor_of(held):
			(held as BaseButton).pressed.emit()
		elif action in [MenuInput.LEFT, MenuInput.RIGHT] and held != null and _notice.is_ancestor_of(held):
			var other := held.find_valid_focus_neighbor(SIDE_LEFT if action == MenuInput.LEFT else SIDE_RIGHT)
			if other != null and _notice.is_ancestor_of(other):
				other.grab_focus()
		return
	var screen := top()
	var focused := get_viewport().gui_get_focus_owner()
	if focused != null and not screen.is_ancestor_of(focused):
		focused = null
	match action:
		MenuInput.BACK:
			screen.call("on_back")
		MenuInput.TAB_PREV, MenuInput.TAB_NEXT:
			if bool(screen.call("has_tabs")):
				Look.sound(self, "move")
			screen.call("on_tab", -1 if action == MenuInput.TAB_PREV else 1)
		MenuInput.ACCEPT:
			if focused == null:
				_focus_screen(screen)
			elif focused.has_method("menu_accept"):
				focused.call("menu_accept")
			elif focused is BaseButton and not (focused as BaseButton).disabled:
				(focused as BaseButton).pressed.emit()
			elif focused is BaseButton:
				Look.sound(self, "error")
		_:
			if focused == null:
				var first: Control = screen.call("first_focus")
				if first != null:
					first.grab_focus()
				return
			if action in [MenuInput.LEFT, MenuInput.RIGHT] and focused.has_method("menu_step"):
				focused.call("menu_step", -1 if action == MenuInput.LEFT else 1)
				return
			var side: int = {MenuInput.UP: SIDE_TOP, MenuInput.DOWN: SIDE_BOTTOM,
					MenuInput.LEFT: SIDE_LEFT, MenuInput.RIGHT: SIDE_RIGHT}[action]
			var next := focused.find_valid_focus_neighbor(side as Side)
			if next == null and action in [MenuInput.UP, MenuInput.DOWN]:
				next = focused.find_next_valid_focus() if action == MenuInput.DOWN else focused.find_prev_valid_focus()
			if next != null and screen.is_ancestor_of(next):
				next.grab_focus()
				Look.sound(self, "move")


func _action_of(event: InputEvent) -> String:
	if event is InputEventJoypadMotion:
		for a: String in [MenuInput.UP, MenuInput.DOWN, MenuInput.LEFT, MenuInput.RIGHT]:
			if not event.is_action(a):
				continue
			var pressed := event.is_action_pressed(a)
			var was: bool = _axis_held.get(a, false)
			_axis_held[a] = pressed
			if pressed and not was:
				return a
		return ""
	for a: String in MenuInput.ALL:
		if event.is_action_pressed(a, true):
			return a
	return ""


func _note_kind(event: InputEvent) -> void:
	var kind := input_kind
	if event is InputEventKey:
		kind = "keys"
	elif event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.5):
		kind = "pad"
	elif event is InputEventScreenTouch:
		kind = "touch"
	elif event is InputEventMouseButton:
		kind = "mouse"
	if kind != input_kind:
		input_kind = kind
		_arrange()


func _update_hints() -> void:
	if _hints == null:
		return
	var tabs := top() != null and top().has_method("has_tabs") and bool(top().call("has_tabs"))
	var pad := input_kind == "pad"
	var tight := narrow()
	var key := "%s:%s:%s" % [pad, tabs, tight]
	if key == _hints_key:
		return
	_hints_key = key
	for c in _hints.get_children():
		_hints.remove_child(c)
		c.queue_free()
	var groups: Array = []
	if pad:
		groups = [[["A"], "choose"], [["B"], "back"]]
		if tabs:
			groups.append([["LB", "RB"], "tabs"])
		if not tight:
			groups.append([["D-pad"], "move"])
	else:
		groups = [[["Enter"], "choose"], [["Backspace"], "back"]]
		if tabs:
			groups.append([["Q", "E"], "tabs"])
		if not tight:
			groups.append([["Arrows"], "move"])
	_hints.add_theme_constant_override("separation", Look.GAP if tight else Look.GAP_LARGE)
	if not tight:
		var device := Look.icon("gamepad" if pad else "keyboard", Look.T.ICON, Look.MUTED)
		device.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_hints.add_child(device)
	for g: Array in groups:
		var item := HBoxContainer.new()
		item.add_theme_constant_override("separation", Look.GAP_SMALL)
		item.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for k: String in g[0]:
			item.add_child(_key_cap(k, tight))
		var word := Look.text(g[1], "label", Look.MUTED)
		word.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		item.add_child(word)
		_hints.add_child(item)


## One key or button name drawn as a small cap.
func _key_cap(label: String, tight: bool = false) -> Control:
	var cap := PanelContainer.new()
	cap.add_theme_stylebox_override("panel", Look.Th.pad(Look.Th.flat(Look.T.SURFACE_3, Look.T.RADIUS, Look.T.LINE_STRONG, 1), Look.GAP_SMALL, 3))
	cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cap.add_child(Look.text(label, "caption" if tight else "overline"))
	return cap
