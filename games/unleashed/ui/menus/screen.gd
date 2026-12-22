extends Control
## Base of every menu screen. A screen builds its controls in build(), lays them
## out for the area it is given in relayout(size_dp, narrow), names the control
## to focus first in first_focus(), and goes back with on_back(). Every screen
## has a Back button (and B, Backspace) except the title, whose back is the
## launcher's own menu.

const WalletChip := preload("res://games/unleashed/ui/home/wallet_chip.gd")
const Look := preload("res://games/unleashed/ui/menus/look.gd")
const Widgets := preload("res://games/unleashed/style/widgets.gd")

## The menu_app.gd that shows this screen (set before build()).
var app: Control
## What the screen was opened with.
var args := {}

var page: MarginContainer
var header: HBoxContainer
var back_button: Button
var title_label: Label
var subtitle_label: Label
var body: VBoxContainer
## The page's column (header over body) and the rows make_tile made, so a short
## screen can draw them a step smaller.
var column: VBoxContainer
var tiles: Array[Button] = []
## True on a short screen (a phone held sideways, under T.SHORT_HEIGHT dp tall).
var short := false


## A short screen: under T.SHORT_HEIGHT dp tall (a phone held sideways).
static func is_short(area: Vector2) -> bool:
	return area.y < Look.T.SHORT_HEIGHT


func build() -> void:
	pass


func first_focus() -> Control:
	return back_button


func on_back() -> void:
	app.call("back")


func on_tab(_dir: int) -> void:
	pass


func has_tabs() -> bool:
	return false


func relayout(area: Vector2, narrow: bool) -> void:
	short = is_short(area)
	if page == null:
		return
	# The wallet chip would squeeze a title on an upright phone: it shows from a wider screen.
	var chip := header.get_node_or_null("Wallet") if header != null else null
	if chip != null:
		chip.visible = not narrow
	var side := Look.Style.safe_margin(area.x)
	page.add_theme_constant_override("margin_left", side)
	page.add_theme_constant_override("margin_right", side)
	# A short screen: the header and the rows a step smaller, so the list shows more.
	page.add_theme_constant_override("margin_top", Look.GAP_SMALL if short else (Look.GAP if narrow else Look.GAP_LARGE))
	page.add_theme_constant_override("margin_bottom", Look.GAP_SMALL)
	if not short and not narrow:
		page.add_theme_constant_override("margin_bottom", Look.GAP)
	if column != null:
		column.add_theme_constant_override("separation", Look.GAP_SMALL if short else Look.GAP)
	if body != null:
		body.add_theme_constant_override("separation", Look.GAP_SMALL if short else Look.GAP)
	if back_button != null:
		back_button.custom_minimum_size = Vector2(96, Look.T.TAP_MIN) if short else Vector2(112, 56)
		back_button.add_theme_constant_override("icon_max_width", Look.T.ICON_SMALL if short else Look.T.ICON)
	if title_label != null:
		title_label.theme_type_variation = "TextTitle" if narrow or short else "TextHeadline"
	if subtitle_label != null:
		subtitle_label.visible = not subtitle_label.text.is_empty()
		subtitle_label.theme_type_variation = "TextCaption" if short else "TextLabel"
	for tile: Button in tiles:
		if is_instance_valid(tile):
			dense_tile(tile, short)


## A row from make_tile drawn for a short screen (dense) or as designed: 56 dp
## tall with a line (48 without) and a 17 dp name, 20 dp icons and a 12 dp line;
## or 72 (56), 22, 24 and 14.
static func dense_tile(b: Button, dense: bool) -> void:
	var has_line := b.find_child("Line", true, false) != null
	if dense:
		b.custom_minimum_size.y = 56 if has_line else 48
	else:
		b.custom_minimum_size.y = 72 if has_line else 56
	var t := b.find_child("Title", true, false) as Label
	if t != null:
		t.theme_type_variation = "TextTitleSmall" if dense else "TextTitle"
	var l := b.find_child("Line", true, false) as Label
	if l != null:
		l.theme_type_variation = "TextCaption" if dense else "TextLabel"
	for node: Node in b.find_children("*", "Control", true, false):
		if node.has_meta("style_icon"):
			var dp := Look.T.ICON_SMALL if dense else Look.T.ICON
			(node as Control).custom_minimum_size = Vector2(dp, dp)
			(node as Control).size = Vector2(dp, dp)


## Sets the side margins of the page for a content column no wider than
## max_width dp, centred (never narrower than the safe margin).
func set_column(area: Vector2, max_width: float) -> void:
	var side := maxf(float(Look.Style.safe_margin(area.x)), (area.x - max_width) * 0.5)
	page.add_theme_constant_override("margin_left", int(side))
	page.add_theme_constant_override("margin_right", int(side))


## The name a track is shown by (the first track is the practice circuit).
func track_label(id: String, name: String) -> String:
	return "Practice circuit" if id == "grey" else name


## A page with a header (Back, title, subtitle) and an empty body to fill.
func make_page(title: String, subtitle: String = "", with_back: bool = true) -> VBoxContainer:
	page = MarginContainer.new()
	add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", Look.GAP)
	page.add_child(col)
	column = col
	header = HBoxContainer.new()
	header.add_theme_constant_override("separation", Look.GAP)
	col.add_child(header)
	if with_back:
		back_button = Look.ghost("Back", "back")
		back_button.name = "Back"
		back_button.custom_minimum_size = Vector2(112, 56)
		back_button.pressed.connect(on_back)
		header.add_child(back_button)
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", 0)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.alignment = BoxContainer.ALIGNMENT_CENTER
	header.add_child(titles)
	title_label = Look.text(title, "headline")
	title_label.clip_text = true
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	titles.add_child(title_label)
	subtitle_label = Look.text(subtitle, "label", Look.MUTED, true)
	titles.add_child(subtitle_label)
	# Coins and Embers on every screen but the home screen, which draws its own (ui/home/wallet_chip.gd).
	if not get_script().resource_path.ends_with("main_menu.gd"):
		var chip := WalletChip.new()
		chip.name = "Wallet"
		header.add_child(chip)
		visibility_changed.connect(chip.refresh)
	body = VBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", Look.GAP)
	col.add_child(body)
	return body


## A vertical list that scrolls when it does not fit, and keeps the focus in view.
func make_list(parent: Control, separation: int = Look.GAP_SMALL) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	parent.add_child(scroll)
	# Room for the focus ring, which sits 3 dp outside a control.
	var room := MarginContainer.new()
	room.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		room.add_theme_constant_override(side, Look.T.FOCUS_GAP + Look.T.FOCUS_WIDTH)
	scroll.add_child(room)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", separation)
	room.add_child(list)
	return list


## A tall menu row with a title and a line under it, an optional icon from the
## set on the left and a chevron on the right. accent marks the one the screen
## suggests (an ember slit on its left edge).
func make_tile(title: String, line: String, accent: bool = false, icon_name: String = "") -> Button:
	var b := Widgets.ContentButton.new()
	b.theme = Look.theme()
	b.theme_type_variation = "ListRow"
	b.focus_mode = Control.FOCUS_ALL
	b.padding = Vector4(Look.GAP, Look.GAP_SMALL, Look.GAP_SMALL + 4, Look.GAP_SMALL)
	b.custom_minimum_size = Vector2(0, 72 if not line.is_empty() else 56)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.set_meta("style_row_title", title)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Look.GAP)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if accent:
		var slit := ColorRect.new()
		slit.color = Look.EMBER
		slit.custom_minimum_size = Vector2(3, 0)
		slit.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(slit)
	if not icon_name.is_empty():
		var ic := Look.icon(icon_name)
		ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(ic)
	var stack := VBoxContainer.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.add_theme_constant_override("separation", 2)
	var t := Look.text(title, "title")
	t.name = "Title"
	t.clip_text = true
	t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	stack.add_child(t)
	if not line.is_empty():
		var l := Look.text(line, "label", Look.MUTED)
		l.name = "Line"
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		l.clip_text = true
		stack.add_child(l)
	row.add_child(stack)
	var chev := Look.icon("chevron_right", Look.T.ICON, Look.MUTED)
	chev.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(chev)
	b.set_content(row)
	b.tooltip_text = line
	Look.Style.Motion.add_press_feedback(b)
	tiles.append(b)
	dense_tile(b, short)
	return b


## A small honest line saying a part is still being built.
func coming_note(text: String) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Look.Th.pad(Look.Th.flat(Color(Look.TEAL, 0.08), Look.T.RADIUS, Color(Look.TEAL, 0.5), 1), Look.GAP, Look.GAP_SMALL + 4))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Look.GAP_SMALL + 4)
	var ic := Look.icon("about", Look.T.ICON, Look.WHITE)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ic)
	var l := Look.text(text, "label", Look.WHITE, true)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	p.add_child(row)
	return p
