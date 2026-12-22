extends RefCounted
## Small builders the story screens share, made from the style system only
## (style/style.gd, tokens.gd, theme.gd): the driver mark beside a radio line,
## a row of three stars, a radio line, a labelled fact and a section heading.
## No faces anywhere (DESIGN.md 5A): a driver is shown by a mark with their
## initial, ember for the seat holders and teal for the crew chief.

const Style := preload("res://games/unleashed/style/style.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const Th := preload("res://games/unleashed/style/theme.gd")


## A square mark with the speaker's initial: teal ground for the crew chief,
## surface with an ember edge for a driver.
static func portrait(speaker: String, speaker_name: String, side: int = T.S10) -> PanelContainer:
	var p := PanelContainer.new()
	p.theme = Th.get_theme()
	var chief := speaker == "chief"
	var box := Th.flat(T.TEAL if chief else T.SURFACE_2, T.RADIUS, T.LINE if chief else T.EMBER, 0 if chief else T.FOCUS_WIDTH)
	p.add_theme_stylebox_override("panel", box)
	p.custom_minimum_size = Vector2(side, side)
	p.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var initial := Style.text(speaker_name.substr(0, 1), "title", T.NEAR_BLACK if chief else T.WHITE)
	initial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	initial.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	p.add_child(initial)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


## One radio line: the mark, the speaker's name above the words.
static func radio_line(line: Array, wrap: bool = true) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", T.S3)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(portrait(str(line[0]), str(line[1])))
	var words := VBoxContainer.new()
	words.add_theme_constant_override("separation", 2)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var who := Style.text(str(line[1]), "overline", T.TEAL if str(line[0]) == "chief" else T.EMBER)
	words.add_child(who)
	words.add_child(Style.text(str(line[2]), "body", T.TEXT, wrap))
	row.add_child(words)
	return row


## Three stars: an earned star is a near-black star on an ember disc, a star
## still to earn is a faint outline (icons stay white on dark, dark on colour).
static func stars(earned: int, side: int = T.ICON) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", T.S1)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in 3:
		row.add_child(star(i < earned, side))
	return row


static func star(earned: bool, side: int = T.ICON) -> Control:
	if not earned:
		var s := Style.icon("star", side, T.TEXT_3)
		s.mouse_filter = Control.MOUSE_FILTER_IGNORE
		s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		return s
	var disc := PanelContainer.new()
	disc.theme = Th.get_theme()
	disc.add_theme_stylebox_override("panel", Th.flat(T.EMBER, T.RADIUS_PILL))
	disc.custom_minimum_size = Vector2(side, side)
	disc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	disc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var inner := Style.icon("star", maxi(12, roundi(side * 0.66)), T.NEAR_BLACK)
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	inner.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	disc.add_child(inner)
	return disc


## A label above a value (overline, then body).
static func fact(label: String, value: String, value_role: String = "body_strong") -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(Style.text(label, "overline", T.TEXT_2))
	var v := Style.text(value, value_role, T.TEXT, true)
	box.add_child(v)
	return box


## An icon with a value beside it (coins, Embers, place).
static func icon_value(icon_name: String, value: String, colour: Color = T.WHITE) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", T.S2)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ic := Style.icon(icon_name, T.ICON, colour)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ic)
	var v := Style.number(value, "body_strong")
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(v)
	return row


## A section heading: an ember slit over an overline.
static func heading(text: String) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", T.S2)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(Style.slit(T.S6))
	box.add_child(Style.text(text, "overline", T.TEXT_2))
	return box


## A card whose stack has the given gap; returns [card, stack].
static func card(gap: int = T.S3, raised: bool = false) -> Array:
	var c := Style.card(raised)
	var stack: VBoxContainer = c.get_child(0)
	stack.add_theme_constant_override("separation", gap)
	return [c, stack]


static func commas(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out
