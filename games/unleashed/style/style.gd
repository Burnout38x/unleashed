extends RefCounted
## Unleashed style: the builders every screen uses, so a screen cannot easily
## go off style. Each returns a ready control themed from tokens.gd.
##
##   const Style := preload("res://games/unleashed/style/style.gd")
##   Style.adopt(self)                                    # theme the screen root
##   box.add_child(Style.text("Saltline Causeway", "title"))
##   box.add_child(Style.button("Race", "primary", "play"))
##
## Roles for text: display, headline, title, body, body_strong, label,
## label_strong, caption, overline (tokens.gd TYPE). Button kinds: primary,
## secondary, ghost. Colours: tokens.gd only.

const T := preload("res://games/unleashed/style/tokens.gd")
const Icons := preload("res://games/unleashed/style/icons.gd")
const Th := preload("res://games/unleashed/style/theme.gd")
const Motion := preload("res://games/unleashed/style/motion.gd")
const Widgets := preload("res://games/unleashed/style/widgets.gd")

const BUTTON_KINDS := {"primary": "ButtonPrimary", "secondary": "ButtonSecondary", "ghost": "ButtonGhost"}


## Theme a screen's root: everything under it takes the style.
static func adopt(root: Control) -> Control:
	root.theme = Th.get_theme()
	return root


## Scale a screen root so one unit is one dp, and tell the viewport to draw
## text at that scale (otherwise fonts are drawn at 1x and stretched soft).
static func fit_dp(root: Control, px_per_dp: float) -> void:
	root.scale = Vector2(px_per_dp, px_per_dp)
	var vp := root.get_viewport()
	if vp != null:
		vp.oversampling_override = px_per_dp if px_per_dp > 1.0 else 0.0


static func theme() -> Theme:
	return Th.get_theme()


## Safe-area margins for a width in dp (24 on phones, 48 on desktop).
static func safe_margin(width_dp: float) -> int:
	return T.SAFE_PHONE if width_dp < T.PHONE_WIDTH else T.SAFE_DESKTOP


static func is_phone(width_dp: float) -> bool:
	return width_dp < T.PHONE_WIDTH


# --- Text ---------------------------------------------------------------------

## A label in a type role. Display roles and the overline are set in capitals
## by the style; write the string in sentence case.
static func text(value: String, role: String = "body", colour: Color = T.TEXT, wrap: bool = false) -> Label:
	var l := Label.new()
	l.theme = Th.get_theme()
	l.text = value
	l.theme_type_variation = Th.TEXT_VARIATIONS.get(role, "TextBody")
	l.uppercase = T.TYPE.get(role, T.TYPE["body"])[3]
	if colour != T.TEXT:
		l.add_theme_color_override("font_color", colour)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## A number that changes (time, speed, place): tabular figures, so it never
## jitters as digits change.
static func number(value: String, role: String = "body_strong", colour: Color = T.TEXT) -> Label:
	var l := text(value, role, colour)
	l.add_theme_font_override("font", Th.role_font(role, true))
	return l


## Text in a role with secondary colour (a supporting line).
static func secondary(value: String, role: String = "label", wrap: bool = true) -> Label:
	return text(value, role, T.TEXT_2, wrap)


# --- Icons --------------------------------------------------------------------

## An icon from the set at dp size, tinted white (or near-black on white).
static func icon(name: String, dp: int = T.ICON, colour: Color = T.WHITE) -> Control:
	assert(Icons.has(name), "icon not in the set: " + name)
	return Widgets.IconView.new(name, dp, colour)


# --- Buttons ------------------------------------------------------------------

## A text button: kind primary (one per screen), secondary or ghost. Optional
## icon from the set on the left. Large = 56 dp tall, else 48 dp.
static func button(label: String, kind: String = "secondary", icon_name: String = "", large: bool = false) -> Button:
	var b := Button.new()
	b.theme = Th.get_theme()
	b.text = label
	b.theme_type_variation = BUTTON_KINDS.get(kind, "ButtonSecondary")
	b.custom_minimum_size = Vector2(T.TAP_MIN * 2, T.CONTROL_H_LARGE if large else T.CONTROL_H)
	b.focus_mode = Control.FOCUS_ALL
	b.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if icon_name != "":
		b.icon = Icons.texture(icon_name, 96)
	Motion.add_press_feedback(b)
	return b


## A round icon-only button, 48 x 48 dp. name is read by screen readers and
## shown as the tooltip.
static func icon_button(icon_name: String, name: String) -> Button:
	var b := Button.new()
	b.theme = Th.get_theme()
	b.theme_type_variation = "ButtonIcon"
	b.tooltip_text = name
	b.accessibility_name = name
	b.custom_minimum_size = Vector2(T.TAP_MIN, T.TAP_MIN)
	b.focus_mode = Control.FOCUS_ALL
	b.icon = Icons.texture(icon_name, 96)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	Motion.add_press_feedback(b)
	return b


# --- Selection controls -------------------------------------------------------

static func toggle(on: bool = false) -> Button:
	var s := Widgets.Switch.new(on)
	s.theme = Th.get_theme()
	return s


## A slider from lo to hi; the knob is drawn sharp at any scale.
static func slider(lo: float, hi: float, step: float, value: float) -> HSlider:
	var s := HSlider.new()
	s.theme = Th.get_theme()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(160, T.TAP_MIN)
	s.focus_mode = Control.FOCUS_ALL
	s.add_child(Widgets.SliderKnob.new())
	return s


## Tabs: a TabRow (signal tab_changed(index)).
static func tabs(names: Array, selected: int = 0) -> HBoxContainer:
	var row := Widgets.TabRow.new()
	row.theme = Th.get_theme()
	for n: String in names:
		row.add_tab(n)
	if selected > 0:
		(row.get_child(selected) as Button).button_pressed = true
	return row


# --- Rows and cards -------------------------------------------------------------

## A list row: optional icon, a title, an optional detail line, an optional
## value on the right and a chevron when it opens something. 56 dp tall
## (64 with a detail line). The whole row is the button.
static func list_row(title: String, detail: String = "", value: String = "", icon_name: String = "", opens: bool = true) -> Button:
	var b := Widgets.ContentButton.new()
	b.theme = Th.get_theme()
	b.theme_type_variation = "ListRow"
	b.focus_mode = Control.FOCUS_ALL
	b.padding = Vector4(T.S4, T.S2, T.S3, T.S2)
	b.custom_minimum_size = Vector2(T.TAP_MIN * 4, 64 if detail != "" else T.CONTROL_H_LARGE)
	b.set_meta("style_row_title", title)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", T.S4)
	if icon_name != "":
		row.add_child(_centred(icon(icon_name)))
	var words := VBoxContainer.new()
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_theme_constant_override("separation", 2)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.add_child(text(title, "body_strong"))
	if detail != "":
		words.add_child(text(detail, "label", T.TEXT_2))
	row.add_child(words)
	if value != "":
		var v := number(value, "body", T.TEXT_2)
		v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(v)
	if opens:
		row.add_child(_centred(icon("chevron_right", T.ICON, T.TEXT_2)))
	b.set_content(row)
	Motion.add_press_feedback(b)
	return b


## A settings row with a switch on the right (the switch takes the focus).
static func toggle_row(title: String, detail: String = "", on: bool = false) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.theme = Th.get_theme()
	row.custom_minimum_size = Vector2(0, 64 if detail != "" else T.CONTROL_H_LARGE)
	row.add_theme_constant_override("separation", T.S4)
	var words := VBoxContainer.new()
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_theme_constant_override("separation", 2)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_child(text(title, "body_strong"))
	if detail != "":
		words.add_child(text(detail, "label", T.TEXT_2, true))
	row.add_child(words)
	var sw := toggle(on)
	sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sw.accessibility_name = title
	row.add_child(sw)
	return row


## A settings row with a slider and its value.
static func slider_row(title: String, lo: float, hi: float, step: float, value: float, unit: String = "%") -> VBoxContainer:
	var box := VBoxContainer.new()
	box.theme = Th.get_theme()
	box.add_theme_constant_override("separation", T.S1)
	var head := HBoxContainer.new()
	var name := text(title, "body_strong")
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name)
	var shown := number("%d%s" % [roundi(value), unit], "body", T.TEXT_2)
	head.add_child(shown)
	box.add_child(head)
	var s := slider(lo, hi, step, value)
	s.accessibility_name = title
	s.value_changed.connect(func(v: float) -> void: shown.text = "%d%s" % [roundi(v), unit])
	box.add_child(s)
	return box


## A card: a panel with a vertical stack inside; add children to card.get_child(0).
static func card(raised: bool = false) -> PanelContainer:
	var c := PanelContainer.new()
	c.theme = Th.get_theme()
	c.theme_type_variation = "CardRaised" if raised else "Card"
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", T.S3)
	c.add_child(stack)
	return c


## A card that is one big button (event and car cards); content goes in
## card.get_child(0), which ignores the mouse so the card takes the press.
static func card_button() -> Button:
	var b := Widgets.ContentButton.new()
	b.theme = Th.get_theme()
	b.theme_type_variation = "CardButton"
	b.focus_mode = Control.FOCUS_ALL
	b.padding = Vector4(T.S6, T.S6, T.S6, T.S6)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", T.S2)
	b.set_content(stack)
	Motion.add_press_feedback(b)
	return b


# --- Badges and small marks -----------------------------------------------------

## A level badge: the level colour as a pill with near-black capitals.
static func level_badge(level: String) -> PanelContainer:
	var p := PanelContainer.new()
	p.theme = Th.get_theme()
	p.theme_type_variation = "Pill"
	var box := Th.pad(Th.flat(T.level_colour(level), T.RADIUS_PILL), T.S3, 3)
	p.add_theme_stylebox_override("panel", box)
	p.add_child(text(T.LEVEL_NAMES.get(level, "Common"), "overline", T.NEAR_BLACK))
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return p


## A tag pill: white, ember or teal ground, near-black capitals.
static func tag(label: String, colour: Color = T.WHITE) -> PanelContainer:
	var p := PanelContainer.new()
	p.theme = Th.get_theme()
	p.theme_type_variation = "Pill"
	p.add_theme_stylebox_override("panel", Th.pad(Th.flat(colour, T.RADIUS_PILL), T.S3, 3))
	p.add_child(text(label, "overline", T.NEAR_BLACK))
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return p


static func pips(n: int, colour: Color = T.WHITE) -> Control:
	return Widgets.Pips.new(n, colour)


static func stat_bar(value: float, band_lo: float = 0.0, band_hi: float = 0.0) -> Control:
	return Widgets.StatBar.new(value, band_lo, band_hi)


## A 1 dp hairline across its container.
static func divider() -> ColorRect:
	var r := ColorRect.new()
	r.color = T.LINE
	r.custom_minimum_size = Vector2(0, 1)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## The graphic accent: a short ember slit (the tail light of every car).
static func slit(width: int = T.S8, colour: Color = T.EMBER) -> ColorRect:
	var r := ColorRect.new()
	r.color = colour
	r.custom_minimum_size = Vector2(width, 3)
	r.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


# --- Dialogs and toasts -----------------------------------------------------------

## A dialog: actions is an Array of [label, kind]; the last is the main one.
## Add it over the screen, call open(); chosen(index) says what was picked.
static func dialog(title: String, body: String, actions: Array) -> Control:
	var d := Widgets.Dialog.new()
	d.theme = Th.get_theme()
	d.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	d.scrim = ColorRect.new()
	d.scrim.color = T.SCRIM
	d.scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	d.add_child(d.scrim)
	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	d.add_child(centre)
	d.panel = dialog_panel(title, body, actions)
	centre.add_child(d.panel)
	var buttons: Array = d.panel.get_meta("style_buttons")
	for i in buttons.size():
		var index := i
		(buttons[i] as Button).pressed.connect(func() -> void: d.chosen.emit(index))
	return d


## The dialog's panel alone (also used to show a dialog inside a page).
static func dialog_panel(title: String, body: String, actions: Array, width: int = 440) -> PanelContainer:
	var p := PanelContainer.new()
	p.theme = Th.get_theme()
	p.theme_type_variation = "Dialog"
	p.custom_minimum_size = Vector2(width, 0)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", T.S4)
	stack.add_child(text(title, "title"))
	stack.add_child(text(body, "body", T.TEXT_2, true))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", T.S3)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, T.S2)
	stack.add_child(spacer)
	var made := []
	for a: Array in actions:
		var b := button(a[0], a[1])
		row.add_child(b)
		made.append(b)
	stack.add_child(row)
	p.add_child(stack)
	p.set_meta("style_buttons", made)
	return p


## A toast: a white icon and one short line, with a 3 dp accent bar on the
## left (teal for done, ember for Charge and warnings). show_in(host) plays it.
static func toast(message: String, icon_name: String = "check", accent: Color = T.TEAL) -> PanelContainer:
	var t := Widgets.Toast.new()
	t.theme = Th.get_theme()
	t.theme_type_variation = "Toast"
	var box: StyleBoxFlat = Th.get_theme().get_stylebox("panel", "Toast").duplicate()
	box.set_border_width_all(0)
	box.border_color = accent
	box.border_width_left = 3
	box.content_margin_left = T.S4 - 3
	t.add_theme_stylebox_override("panel", box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", T.S3)
	row.add_child(_centred(icon(icon_name, T.ICON, T.WHITE)))
	var l := text(message, "body_strong")
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	t.add_child(row)
	return t


# --- Layout helpers --------------------------------------------------------------

## A vertical stack with a gap from the grid.
static func stack(gap: int = T.S4) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", gap)
	return v


static func row(gap: int = T.S4) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", gap)
	return h


## A fixed gap on the grid.
static func gap(dp: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(dp, dp)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func _centred(c: Control) -> Control:
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return c
