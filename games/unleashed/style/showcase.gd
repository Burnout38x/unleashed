extends Control
## The style reference: every token, icon and control of the game's design
## language on one page, built only from style.gd's builders. It lays itself
## out for wide screens and for phones. Open showcase.tscn, or capture it with
##   godot --path <project> --script res://games/unleashed/quality/capture.gd -- --set=showcase

const T := preload("res://games/unleashed/style/tokens.gd")
const Style := preload("res://games/unleashed/style/style.gd")
const Th := preload("res://games/unleashed/style/theme.gd")
const Icons := preload("res://games/unleashed/style/icons.gd")
const Motion := preload("res://games/unleashed/style/motion.gd")

## Pixels per dp; capture tools set it before the node enters the tree.
var dp := 0.0
## True when the page is captured whole (no scrolling).
var whole_page := false

var page: VBoxContainer
var _scroll: ScrollContainer
var _phone := false
var _built_for := -1.0


func _ready() -> void:
	Style.adopt(self)
	set_meta("style_reference", true)
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	get_viewport().size_changed.connect(_fit)
	_fit()


## Scales the page so one unit is one dp and rebuilds when the shape changes.
func _fit() -> void:
	var px := get_viewport().get_visible_rect().size
	var s := dp
	if s <= 0.0:
		s = clampf(minf(px.x / 1440.0, px.y / 810.0), 1.0, 3.0) if px.x > px.y else clampf(px.x / 390.0, 1.0, 4.0)
	Style.fit_dp(self, s)
	position = Vector2.ZERO
	size = px / s
	var phone := size.x < T.PHONE_WIDTH
	if phone != _phone or absf(_built_for - size.x) > 1.0:
		_phone = phone
		_built_for = size.x
		_build()


## The page's full height in dp at its current width (capture tools use it).
func content_height() -> float:
	return page.get_combined_minimum_size().y + _margin() * 2


## Scrolls the page to y (dp), for screen-by-screen captures.
func scroll_to(y: float) -> void:
	_scroll.scroll_vertical = roundi(y)


func _margin() -> int:
	return Style.safe_margin(size.x)


func _build() -> void:
	for c in get_children():
		c.queue_free()
	var ground := ColorRect.new()
	ground.color = T.NEAR_BLACK
	ground.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(ground)
	_scroll = ScrollContainer.new()
	_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	if whole_page:
		_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	add_child(_scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, _margin())
	_scroll.add_child(margin)
	page = Style.stack(T.S16 if not _phone else T.S12)
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_child(page)
	_header()
	_colour()
	_type()
	_space()
	_icons()
	_controls()
	_cards()
	_feedback()
	_motion()
	_footer()


func _width() -> float:
	return size.x - _margin() * 2


# --- Page parts -------------------------------------------------------------------

func _header() -> void:
	var head := Style.stack(T.S4)
	head.add_child(Style.slit(T.S12))
	var brand: BoxContainer = Style.row(T.S4) if not _phone else Style.stack(T.S3)
	brand.add_child(Style.text("Unleashed", "display"))
	var tag := Style.tag("Design language", T.TEAL)
	brand.add_child(tag)
	head.add_child(brand)
	var lead := Style.text("One design language for every screen: colour, type, space, icons, controls and motion. Everything on this page is built from the tokens and builders the game itself uses.", "body", T.TEXT_2, true)
	lead.custom_minimum_size.x = minf(_width(), 720)
	lead.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	head.add_child(lead)
	var facts := HFlowContainer.new()
	facts.add_theme_constant_override("h_separation", T.S6)
	facts.add_theme_constant_override("v_separation", T.S2)
	for f: String in ["Two typefaces", "Six sizes", "8 point grid", "%d icons" % Icons.names().size(), "One easing curve"]:
		var item := Style.row(T.S2)
		item.add_child(_dot(T.EMBER))
		item.add_child(Style.text(f, "label_strong", T.TEXT_2))
		facts.add_child(item)
	head.add_child(facts)
	page.add_child(head)


func _dot(colour: Color) -> Control:
	var c := Panel.new()
	c.add_theme_stylebox_override("panel", Th.flat(colour, T.RADIUS_PILL))
	c.custom_minimum_size = Vector2(6, 6)
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## A numbered section: overline, headline and one line of intent.
func _section(number: String, name: String, title: String, intent: String) -> VBoxContainer:
	var s := Style.stack(T.S6)
	var head := Style.stack(T.S2)
	var over := Style.row(T.S3)
	over.add_child(Style.text(number, "overline", T.EMBER))
	var over_name := Style.text(name, "overline", T.TEXT_2, true)
	over_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	over.add_child(over_name)
	head.add_child(over)
	head.add_child(Style.text(title, "headline", T.TEXT, true))
	var line := Style.text(intent, "body", T.TEXT_2, true)
	line.custom_minimum_size.x = minf(_width(), 680)
	line.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	head.add_child(line)
	s.add_child(head)
	page.add_child(Style.divider())
	page.add_child(s)
	return s


func _grid(columns: int, gap: int = T.S4) -> GridContainer:
	var g := GridContainer.new()
	g.columns = maxi(1, columns)
	g.add_theme_constant_override("h_separation", gap)
	g.add_theme_constant_override("v_separation", gap)
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.child_entered_tree.connect(func(c: Node) -> void:
		if c is Control and c.get_parent() == g:
			(c as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL)
	return g


func _cols(min_width: float, most: int) -> int:
	return clampi(int((_width() + T.S4) / (min_width + T.S4)), 1, most)


func _sub(text: String) -> Label:
	return Style.text(text, "title")


# --- Colour --------------------------------------------------------------------------

func _colour() -> void:
	var s := _section("01", "Colour", "Light on near-black",
		"World colour comes from light and materials. The interface uses white, near-black, ember and teal, plus the five level colours on badges and cards. Nothing else.")
	var core := _grid(_cols(150, 7), T.S3)
	for item: Array in [
			["Near-black", T.NEAR_BLACK, "Ground"], ["Surface 1", T.SURFACE_1, "Panels, rows"],
			["Surface 2", T.SURFACE_2, "Raised, hover"], ["Surface 3", T.SURFACE_3, "Pressed, tracks"],
			["White", T.WHITE, "Text, icons, focus"], ["Ember", T.EMBER, "Charge, main action"],
			["Teal", T.TEAL, "Boost, live, success"]]:
		core.add_child(_swatch(item[0], item[1], item[2]))
	s.add_child(core)
	var tiers := _grid(_cols(150, 4), T.S3)
	for item: Array in [["Text", T.TEXT, "100%"], ["Text secondary", T.TEXT_2, "70%"],
			["Text disabled", T.TEXT_3, "46%"], ["Line", T.LINE_STRONG, "28% and 12%"]]:
		tiers.add_child(_tier(item[0], item[1], item[2]))
	s.add_child(tiers)
	s.add_child(_sub("Levels"))
	var levels := _grid(_cols(220, 5), T.S3)
	for lv: String in T.LEVELS:
		levels.add_child(_level_swatch(lv))
	s.add_child(levels)
	s.add_child(_sub("Contrast pairs"))
	var pairs := _grid(_cols(264, 5), T.S3)
	for pair: Array in T.CONTRAST_PAIRS:
		if pair[2] == "text" or pair[2] == "avoid":
			pairs.add_child(_pair(pair))
	s.add_child(pairs)


func _swatch(name: String, colour: Color, use: String) -> Control:
	var card := Style.card()
	card.add_theme_stylebox_override("panel", Th.pad(Th.flat(T.SURFACE_1, T.RADIUS, T.LINE, 1), 0, 0))
	var stack: VBoxContainer = card.get_child(0)
	stack.add_theme_constant_override("separation", 0)
	var chip := Panel.new()
	var box := Th.flat(colour, T.RADIUS)
	box.corner_radius_bottom_left = 0
	box.corner_radius_bottom_right = 0
	if colour.get_luminance() < 0.1:
		box.border_color = T.LINE_STRONG
		box.set_border_width_all(1)
	chip.add_theme_stylebox_override("panel", box)
	chip.custom_minimum_size = Vector2(0, 72)
	stack.add_child(chip)
	var words := Style.stack(2)
	var m := MarginContainer.new()
	for side: String in ["margin_left", "margin_right"]:
		m.add_theme_constant_override(side, T.S3)
	m.add_theme_constant_override("margin_top", T.S3)
	m.add_theme_constant_override("margin_bottom", T.S3)
	words.add_child(Style.text(name, "label_strong"))
	words.add_child(Style.number("#" + colour.to_html(false).to_upper(), "caption", T.TEXT_2))
	words.add_child(Style.text(use, "caption", T.TEXT_2, true))
	m.add_child(words)
	stack.add_child(m)
	return card


func _tier(name: String, colour: Color, alpha: String) -> Control:
	var card := Style.card()
	card.add_theme_stylebox_override("panel", Th.pad(Th.flat(T.SURFACE_1, T.RADIUS, T.LINE, 1), T.S4, T.S3))
	var stack: VBoxContainer = card.get_child(0)
	stack.add_theme_constant_override("separation", 2)
	if name == "Line":
		var r := Style.row(T.S2)
		var a := ColorRect.new()
		a.color = T.LINE_STRONG
		a.custom_minimum_size = Vector2(40, 2)
		a.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var b := ColorRect.new()
		b.color = T.LINE
		b.custom_minimum_size = Vector2(40, 2)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		r.add_child(a)
		r.add_child(b)
		r.custom_minimum_size.y = 24
		stack.add_child(r)
	else:
		stack.add_child(Style.text("Ready to race", "body_strong", colour))
	stack.add_child(Style.text(name, "caption", T.TEXT_2))
	stack.add_child(Style.number("White at " + alpha, "caption", T.TEXT_2))
	return card


func _level_swatch(level: String) -> Control:
	var card := Style.card()
	card.add_theme_stylebox_override("panel", Th.pad(Th.flat(T.SURFACE_1, T.RADIUS, T.LINE, 1), T.S4, T.S4))
	var stack: VBoxContainer = card.get_child(0)
	stack.add_theme_constant_override("separation", T.S3)
	var top := Style.row(T.S3)
	top.add_child(Style.level_badge(level))
	var filler := Control.new()
	filler.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(filler)
	top.add_child(Style.pips(T.LEVELS.find(level) + 1))
	stack.add_child(top)
	var bar := Panel.new()
	if level == "odyssey":
		bar.add_theme_stylebox_override("panel", Th.flat(T.WHITE, T.RADIUS_PILL))
		var shift := Style.row(0)
		shift.custom_minimum_size = Vector2(0, 4)
		for c: Color in [T.EMBER, T.WHITE, T.TEAL]:
			var seg := ColorRect.new()
			seg.color = c
			seg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			shift.add_child(seg)
		stack.add_child(shift)
	else:
		bar.add_theme_stylebox_override("panel", Th.flat(T.level_colour(level), T.RADIUS_PILL))
		bar.custom_minimum_size = Vector2(0, 4)
		stack.add_child(bar)
	var hex := "#" + T.level_colour(level).to_html(false).to_upper()
	stack.add_child(Style.number(hex + (", shifts to ember and teal" if level == "odyssey" else ""), "caption", T.TEXT_2))
	return card


func _pair(pair: Array) -> Control:
	var ink := T.colour(pair[0])
	var ground := T.colour(pair[1])
	var ratio := T.contrast(ink, ground)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", Th.pad(Th.flat(ground, T.RADIUS, T.LINE, 1), T.S4, T.S3))
	var r := Style.row(T.S3)
	var sample := Style.text("Aa", "title", ink)
	sample.uppercase = false
	r.add_child(sample)
	var words := Style.stack(0)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_child(Style.number("%.1f : 1" % ratio, "label_strong", ink))
	words.add_child(Style.text(_pair_name(pair), "caption", ink))
	r.add_child(words)
	var verdict := "AA" if ratio >= pair[3] else "Never"
	r.add_child(Style.text(verdict, "label_strong", ink))
	card.add_child(r)
	return card


const COLOUR_NAMES := {
	"white": "white", "near_black": "near-black", "surface_1": "surface 1", "surface_2": "surface 2",
	"surface_3": "surface 3", "ember": "ember", "teal": "teal", "text_2": "secondary text",
	"level_common": "slate", "level_rare": "cobalt", "level_epic": "violet", "level_legendary": "gold",
}


func _pair_name(pair: Array) -> String:
	var ink: String = COLOUR_NAMES.get(pair[0], pair[0])
	return "%s on %s" % [ink.left(1).to_upper() + ink.substr(1), COLOUR_NAMES.get(pair[1], pair[1])]


# --- Type ------------------------------------------------------------------------------

const ROLE_NAMES := {
	"display": "Display", "headline": "Headline", "title": "Title", "body": "Body", "body_strong": "Body strong",
	"label": "Label", "label_strong": "Label strong", "caption": "Caption", "overline": "Overline",
}

const SAMPLES := {
	"display": "Unleash the field",
	"headline": "Saltline Causeway",
	"title": "Circuit, golden hour",
	"body": "Drift through the hairpin to fill a Charge cell, then spend it on the straight.",
	"body_strong": "Three laps against five rivals",
	"label": "Best lap on this layout",
	"label_strong": "Kiln District, night rain",
	"caption": "Updated after every race",
	"overline": "Career, event four",
}


func _type() -> void:
	var s := _section("02", "Type", "Two faces, six sizes",
		"Barlow Condensed sets titles in capitals; Inter sets everything you read. Sizes 12, 14, 17, 22, 30 and 44, two weights each. Numbers that change use tabular figures.")
	var list := Style.stack(0)
	for role: String in ["display", "headline", "title", "body", "body_strong", "label", "label_strong", "caption", "overline"]:
		var spec: Array = T.TYPE[role]
		var row: Container = Style.row(T.S6) if not _phone else Style.stack(T.S2)
		var meta := Style.stack(2)
		meta.custom_minimum_size.x = 260 if not _phone else 0
		meta.add_child(Style.text(ROLE_NAMES[role], "label_strong"))
		var face: String = "Barlow Condensed" if spec[1] == "display" else "Inter"
		var weight: String = {400: "Regular", 600: "Semibold", 700: "Bold"}[spec[2]]
		meta.add_child(Style.text("%s %s, %d%s" % [face, weight, spec[0], ", capitals" if spec[3] else ""], "caption", T.TEXT_2))
		row.add_child(meta)
		var sample := Style.text(SAMPLES[role], role, T.TEXT, true)
		sample.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(sample)
		var cell := MarginContainer.new()
		cell.add_theme_constant_override("margin_top", T.S4)
		cell.add_theme_constant_override("margin_bottom", T.S4)
		cell.add_child(row)
		list.add_child(cell)
		list.add_child(Style.divider())
	s.add_child(list)
	s.add_child(_sub("Tabular figures"))
	var nums := _grid(2 if not _phone else 1, T.S3)
	for pair: Array in [["Lap times stay put", ["1:21.408", "1:19.877", "1:20.115"]], ["Speed and place", ["216 km/h", "P2 of 6", "Lap 3 of 3"]]]:
		var c := Style.card()
		var st: VBoxContainer = c.get_child(0)
		st.add_child(Style.text(pair[0], "overline", T.TEXT_2))
		for v: String in pair[1]:
			st.add_child(Style.number(v, "headline"))
		nums.add_child(c)
	s.add_child(nums)


# --- Space ------------------------------------------------------------------------------

func _space() -> void:
	var s := _section("03", "Space and shape", "An 8 point grid",
		"Everything sits on 8, with 4 for fine adjustment. Safe margins are 24 on phones and 48 on desktop. One radius for panels, one for pills. Every target is at least 48 square.")
	var cols := _grid(2 if not _phone else 1, T.S6)
	var bars := Style.card()
	var bs: VBoxContainer = bars.get_child(0)
	bs.add_child(Style.text("Spacing", "overline", T.TEXT_2))
	bs.add_child(Style.text("Solid steps are the 8 point grid; outlined steps are for fine adjustment.", "label", T.TEXT_2, true))
	for v: int in T.SPACE:
		var r := Style.row(T.S4)
		var n := Style.number(str(v), "label", T.TEXT_2)
		n.custom_minimum_size.x = 32
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		r.add_child(n)
		var b := Panel.new()
		b.add_theme_stylebox_override("panel", Th.flat(T.EMBER, 2) if v % 8 == 0 else Th.flat(Color(0, 0, 0, 0), 2, T.EMBER, 1))
		b.custom_minimum_size = Vector2(v * (5 if not _phone else 2.5), 12)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		r.add_child(b)
		bs.add_child(r)
	cols.add_child(bars)
	var right := Style.stack(T.S6)
	var shapes := Style.card()
	var ss: VBoxContainer = shapes.get_child(0)
	ss.add_child(Style.text("Radius", "overline", T.TEXT_2))
	var sr := Style.row(T.S6)
	var shape_w := 120 if not _phone else 88
	for item: Array in [["Panel 8", T.RADIUS, Vector2(shape_w, 72)], ["Pill 999", T.RADIUS_PILL, Vector2(shape_w, 40)], ["Hit 48", T.RADIUS, Vector2(48, 48)]]:
		var st := Style.stack(T.S2)
		var p := Panel.new()
		var fill := T.SURFACE_3
		var box := Th.flat(fill, item[1], T.LINE_STRONG, 1)
		if item[0] == "Hit 48":
			box = Th.flat(Color(0, 0, 0, 0), T.RADIUS, T.EMBER, 1)
		p.add_theme_stylebox_override("panel", box)
		p.custom_minimum_size = item[2]
		st.add_child(p)
		st.add_child(Style.text(item[0], "caption", T.TEXT_2))
		sr.add_child(st)
	ss.add_child(sr)
	right.add_child(shapes)
	var safe := Style.card()
	var sf: VBoxContainer = safe.get_child(0)
	sf.add_child(Style.text("Safe area", "overline", T.TEXT_2))
	var frames := Style.row(T.S6)
	frames.add_child(_frame("Phone 24", Vector2(96, 196), 12))
	frames.add_child(_frame("Desktop 48", Vector2(256, 144) if not _phone else Vector2(160, 90), 16 if not _phone else 10))
	sf.add_child(frames)
	right.add_child(safe)
	cols.add_child(right)
	s.add_child(cols)


func _frame(name: String, sz: Vector2, inset: int) -> Control:
	var st := Style.stack(T.S2)
	var outer := Panel.new()
	outer.add_theme_stylebox_override("panel", Th.flat(T.NEAR_BLACK, T.RADIUS, T.LINE_STRONG, 1))
	outer.custom_minimum_size = sz
	var inner := Panel.new()
	inner.add_theme_stylebox_override("panel", Th.flat(Color(T.TEAL, 0.10), 2, Color(T.TEAL, 0.70), 1))
	inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	inner.offset_left = inset
	inner.offset_top = inset
	inner.offset_right = -inset
	inner.offset_bottom = -inset
	outer.add_child(inner)
	st.add_child(outer)
	st.add_child(Style.text(name, "caption", T.TEXT_2))
	return st


# --- Icons ---------------------------------------------------------------------------------

func _icons() -> void:
	var s := _section("04", "Icons", "Drawn for the game",
		"One set on a 24 point grid: 2 point strokes, square ends, mitred corners. White on dark or dark on white, never colour on colour, never emoji or font glyphs.")
	var groups := {"navigation": "Navigation", "menu": "Menus", "race": "Race", "car": "Car and power", "settings": "Settings", "status": "Status and economy"}
	var cell_w := 104.0 if not _phone else floorf((_width() - T.S2 * 3) / 4.0)
	var all := Style.stack(T.S6)
	for g: String in groups:
		var st := Style.stack(T.S3)
		st.add_child(Style.text(groups[g], "overline", T.TEXT_2))
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", T.S2)
		flow.add_theme_constant_override("v_separation", T.S2)
		for n: String in Icons.names():
			if Icons.group_of(n) == g:
				flow.add_child(_icon_cell(n, cell_w))
		st.add_child(flow)
		all.add_child(st)
	s.add_child(all)
	var scales := _grid(2 if not _phone else 1, T.S4)
	var big := Style.card()
	var bs: VBoxContainer = big.get_child(0)
	bs.add_child(Style.text("At 48, on dark", "overline", T.TEXT_2))
	var br := HFlowContainer.new()
	br.add_theme_constant_override("h_separation", T.S6)
	br.add_theme_constant_override("v_separation", T.S4)
	for n: String in ["garage", "boost", "charge", "skill", "hover", "trophy"]:
		br.add_child(Style.icon(n, 48))
	bs.add_child(br)
	scales.add_child(big)
	var light := PanelContainer.new()
	light.add_theme_stylebox_override("panel", Th.pad(Th.flat(T.WHITE, T.RADIUS), T.S6, T.S6))
	var ls := Style.stack(T.S3)
	ls.add_child(Style.text("At 24, dark on white", "overline", T.NEAR_BLACK))
	var lr := HFlowContainer.new()
	lr.add_theme_constant_override("h_separation", T.S6)
	lr.add_theme_constant_override("v_separation", T.S4)
	for n: String in ["back", "home", "career", "story", "versus", "local", "online", "shop", "settings", "lock"]:
		lr.add_child(Style.icon(n, 24, T.NEAR_BLACK))
	ls.add_child(lr)
	light.add_child(ls)
	scales.add_child(light)
	s.add_child(scales)


func _icon_cell(n: String, w: float) -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Th.pad(Th.flat(T.SURFACE_1, T.RADIUS), T.S1 if _phone else T.S2, T.S4))
	p.custom_minimum_size = Vector2(w, 88)
	var st := Style.stack(T.S3)
	st.alignment = BoxContainer.ALIGNMENT_CENTER
	var ic := Style.icon(n)
	ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	st.add_child(ic)
	var l := Style.text(n.replace("_", " "), "caption", T.TEXT_2)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	st.add_child(l)
	p.add_child(st)
	return p


# --- Controls ---------------------------------------------------------------------------------

func _controls() -> void:
	var s := _section("05", "Controls", "Every state, every input",
		"Hover for the mouse, a white ring for keys and pads, a press that answers inside 50 ms for touch. Disabled controls fade back but keep their shape.")
	s.add_child(_sub("Buttons"))
	var states := ["normal", "hover", "pressed", "focus", "disabled"]
	var state_names := {"normal": "Default", "hover": "Hover", "pressed": "Pressed", "focus": "Focus", "disabled": "Disabled"}
	var matrix := Style.stack(T.S4)
	for kind: Array in [["ButtonPrimary", "Primary", "Race"], ["ButtonSecondary", "Secondary", "Garage"], ["ButtonGhost", "Ghost", "Skip"], ["ButtonIcon", "Icon", ""]]:
		var line: Container = Style.row(T.S6) if not _phone else Style.stack(T.S3)
		var name := Style.text(kind[1], "label_strong", T.TEXT_2)
		name.custom_minimum_size.x = 120 if not _phone else 0
		name.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(name)
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", T.S4)
		flow.add_theme_constant_override("v_separation", T.S4)
		flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for st: String in states:
			flow.add_child(_specimen(kind[0], st, kind[2], state_names[st]))
		line.add_child(flow)
		matrix.add_child(line)
	s.add_child(matrix)
	s.add_child(_sub("Live"))
	var live := HFlowContainer.new()
	live.add_theme_constant_override("h_separation", T.S3)
	live.add_theme_constant_override("v_separation", T.S3)
	live.add_child(Style.button("Race", "primary", "play", true))
	live.add_child(Style.button("Garage", "secondary", "garage", true))
	live.add_child(Style.button("Skip scene", "ghost", "forward", true))
	live.add_child(Style.icon_button("back", "Back"))
	live.add_child(Style.icon_button("settings", "Settings"))
	live.add_child(Style.icon_button("close", "Close"))
	s.add_child(live)
	var cols := _grid(2 if not _phone else 1, T.S6)
	var settings := Style.card()
	var st2: VBoxContainer = settings.get_child(0)
	st2.add_theme_constant_override("separation", T.S2)
	st2.add_child(Style.tabs(["Graphics", "Controls", "Haptics", "Sound"] if not _phone else ["Controls", "Haptics", "Sound"], 1))
	st2.add_child(Style.divider())
	st2.add_child(Style.toggle_row("Vibration", "Short taps for a filled cell and a takedown", true))
	st2.add_child(Style.toggle_row("Tilt steering", "Steer by tilting the phone", false))
	var off := Style.toggle_row("Trigger resistance", "Needs a controller that supports it", false)
	(off.get_child(1) as Button).disabled = true
	(off.get_child(0).get_child(0) as Label).add_theme_color_override("font_color", T.TEXT_3)
	st2.add_child(off)
	st2.add_child(Style.slider_row("Music volume", 0, 100, 1, 70))
	st2.add_child(Style.slider_row("Trigger dead zone", 0, 20, 1, 6))
	cols.add_child(settings)
	var rows := Style.stack(T.S1)
	rows.add_child(Style.list_row("Career", "Kiln District, event 4 of 6", "", "career"))
	rows.add_child(Style.list_row("Garage", "", "16 cars", "garage"))
	rows.add_child(Style.list_row("Display resolution", "", "2560 × 1440", "display"))
	var locked := Style.list_row("Odyssey", "Window opens in 9 days", "", "lock")
	locked.disabled = true
	rows.add_child(locked)
	rows.add_child(Style.list_row("Online", "Race friends and strangers", "", "online"))
	var rows_wrap := Style.stack(T.S3)
	rows_wrap.add_child(Style.text("List rows", "overline", T.TEXT_2))
	rows_wrap.add_child(rows)
	cols.add_child(rows_wrap)
	s.add_child(cols)


## A static copy of a control in one state, drawn from the theme's own boxes.
func _specimen(kind: String, state: String, label: String, state_name: String) -> Control:
	var look: Array = Th.BUTTON_LOOKS[kind]["normal" if state == "focus" else state]
	var box: StyleBoxFlat = Th.button_box(kind, "normal" if state == "focus" else state)
	var ink := Th.token(look[2])
	var w := 48.0 if kind == "ButtonIcon" else 136.0
	var holder := Style.stack(T.S2)
	var frame := Control.new()
	frame.custom_minimum_size = Vector2(w, 48)
	var plate := Panel.new()
	plate.add_theme_stylebox_override("panel", box)
	plate.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.add_child(plate)
	var content: Control
	if kind == "ButtonIcon":
		content = CenterContainer.new()
		content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		content.add_child(Style.icon("settings", T.ICON, ink))
	else:
		var l := Style.text(label, "body_strong", ink)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		content = l
	frame.add_child(content)
	if state == "focus":
		var ring := Panel.new()
		ring.add_theme_stylebox_override("panel", Th.focus_ring(T.RADIUS_PILL if kind == "ButtonIcon" else T.RADIUS))
		ring.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		frame.add_child(ring)
	if state == "pressed":
		frame.pivot_offset = frame.custom_minimum_size * 0.5
		frame.scale = Vector2(T.PRESS_SCALE, T.PRESS_SCALE)
	holder.add_child(frame)
	holder.add_child(Style.text(state_name, "caption", T.TEXT_2))
	return holder


# --- Cards ------------------------------------------------------------------------------------

func _cards() -> void:
	var s := _section("06", "Cards and badges", "Information you can act on",
		"Cards carry one decision each. Level colours appear here and in the garage only, always as a badge with near-black capitals.")
	var g := _grid(_cols(300, 3), T.S4)
	g.add_child(_event_card())
	g.add_child(_car_card("Blade", "common", 1, [["Top speed", "216 km/h", 0.62, 0.0, 0.0], ["Launch", "12.0 m/s²", 0.55, 0.0, 0.0], ["Grip", "1.50", 0.58, 0.0, 0.0]], ""))
	g.add_child(_car_card("Wraith", "epic", 3, [["Top speed", "234 km/h", 0.81, 0.0, 0.0], ["Launch", "12.6 m/s²", 0.74, 0.0, 0.0], ["Grip", "1.56", 0.72, 0.0, 0.0]], "Finish the Kiln District career: 3 of 5"))
	s.add_child(g)


func _event_card() -> Control:
	var c := Style.card_button()
	c.custom_minimum_size = Vector2(0, 236)
	var st: VBoxContainer = c.get_child(0)
	var top := Style.row(T.S3)
	var over := Style.text("Career, event 4", "overline", T.TEXT_2)
	over.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(over)
	top.add_child(Style.level_badge("rare"))
	st.add_child(top)
	st.add_child(Style.text("Saltline Causeway", "headline"))
	st.add_child(Style.text("Circuit forward, golden hour, 3 laps", "label", T.TEXT_2))
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	st.add_child(fill)
	st.add_child(Style.divider())
	var bottom := Style.row(T.S6)
	for item: Array in [["coin", "1,200"], ["ember", "15"], ["star", "2 of 3"]]:
		var r := Style.row(T.S2)
		r.add_child(Style.icon(item[0], 20, T.TEXT_2))
		r.add_child(Style.number(item[1], "body_strong"))
		bottom.add_child(r)
	st.add_child(bottom)
	return c


func _car_card(name: String, level: String, pips: int, stats: Array, lock_text: String) -> Control:
	var c := Style.card_button()
	c.custom_minimum_size = Vector2(0, 236)
	var st: VBoxContainer = c.get_child(0)
	var top := Style.row(T.S3)
	top.add_child(Style.level_badge(level))
	var space := Control.new()
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(space)
	top.add_child(Style.icon("wheel", 20, T.TEXT_2))
	if lock_text != "":
		top.add_child(Style.icon("lock", 20, T.WHITE))
	st.add_child(top)
	var name_row := Style.row(T.S4)
	name_row.add_child(Style.text(name, "headline"))
	var p := Style.pips(pips)
	name_row.add_child(p)
	st.add_child(name_row)
	for stat: Array in stats:
		var r := Style.row(T.S3)
		var l := Style.text(stat[0], "label", T.TEXT_2)
		l.custom_minimum_size.x = 84
		r.add_child(l)
		var bar := Style.stat_bar(stat[2], 0.5, 0.7)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		r.add_child(bar)
		var v := Style.number(stat[1], "label")
		v.custom_minimum_size.x = 76
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		r.add_child(v)
		st.add_child(r)
	if lock_text != "":
		st.add_child(Style.text(lock_text, "label_strong", T.EMBER, true))
	return c


# --- Feedback ------------------------------------------------------------------------------

func _feedback() -> void:
	var s := _section("07", "Dialogs, toasts and race information", "Calm over chaos",
		"A dialog asks one question with the safe answer on the left. A toast confirms and leaves on its own. Race information is flat light: ember for Charge, teal for boost, white for the rest.")
	var g := _grid(2 if not _phone else 1, T.S6)
	var stage := PanelContainer.new()
	var inset := T.S6 if not _phone else T.S2
	stage.add_theme_stylebox_override("panel", Th.pad(Th.flat(T.SCRIM, T.RADIUS, T.LINE, 1), inset, T.S8))
	var centre := CenterContainer.new()
	var dw := 440 if not _phone else int(_width() - inset * 2 - 2)
	centre.add_child(Style.dialog_panel("Leave the race?", "You will lose your place, and this race will not count towards the event.", [["Stay", "secondary"], ["Leave race", "primary"]], dw))
	stage.add_child(centre)
	g.add_child(stage)
	var right := Style.stack(T.S4)
	var toasts := Style.stack(T.S3)
	toasts.add_child(Style.text("Toasts", "overline", T.TEXT_2))
	for t: Array in [["Settings saved", "check", T.TEAL], ["Charge full: Unleash is ready", "charge", T.EMBER], ["Controller connected", "gamepad", T.LINE_STRONG]]:
		var toast := Style.toast(t[0], t[1], t[2])
		toast.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		toasts.add_child(toast)
	right.add_child(toasts)
	right.add_child(_hud_sample())
	g.add_child(right)
	s.add_child(g)


func _hud_sample() -> Control:
	var plate := PanelContainer.new()
	plate.theme_type_variation = "Plate"
	plate.add_theme_stylebox_override("panel", Th.pad(Th.flat(T.NEAR_BLACK, T.RADIUS, T.LINE_STRONG, 1), T.S6, T.S6))
	var st := Style.stack(T.S4)
	var top := Style.row(T.S6)
	var place := Style.stack(0)
	place.add_child(Style.text("Position", "overline", T.TEXT_2))
	var pr := Style.row(T.S1)
	pr.add_child(Style.number("2", "display"))
	var of := Style.number("/6", "title", T.TEXT_2)
	of.size_flags_vertical = Control.SIZE_SHRINK_END
	pr.add_child(of)
	place.add_child(pr)
	top.add_child(place)
	var lap := Style.stack(0)
	lap.add_child(Style.text("Lap 3 of 3", "overline", T.TEXT_2))
	lap.add_child(Style.number("1:21.408", "headline"))
	lap.add_child(Style.number("−0.312", "label_strong", T.TEAL))
	top.add_child(lap)
	st.add_child(top)
	var charge := Style.row(T.S2)
	var lbl := Style.text("Charge", "overline", T.EMBER)
	lbl.custom_minimum_size.x = 72
	charge.add_child(lbl)
	for i in 3:
		var cell := Panel.new()
		cell.add_theme_stylebox_override("panel", Th.flat(T.EMBER if i < 2 else Color(T.EMBER, 0.0), 2, T.EMBER, 0 if i < 2 else 2))
		cell.custom_minimum_size = Vector2(56, 10)
		cell.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		charge.add_child(cell)
	st.add_child(charge)
	var boost := Style.row(T.S2)
	var bl := Style.text("Boost", "overline", T.TEAL)
	bl.custom_minimum_size.x = 72
	boost.add_child(bl)
	var ribbon := Panel.new()
	ribbon.add_theme_stylebox_override("panel", Th.flat(T.TEAL, 2))
	ribbon.custom_minimum_size = Vector2(120, 4)
	ribbon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	boost.add_child(ribbon)
	st.add_child(boost)
	plate.add_child(st)
	return plate


# --- Motion ----------------------------------------------------------------------------

func _motion() -> void:
	var s := _section("08", "Motion", "Fast out, slow in",
		"One cubic curve for everything. A press answers inside 50 ms; menu changes take 180 to 280 ms; nothing appears without a transition.")
	var g := _grid(2 if not _phone else 1, T.S6)
	var plot := Style.card()
	var ps: VBoxContainer = plot.get_child(0)
	ps.add_child(Style.text("Curve", "overline", T.TEXT_2))
	var graph := _CurvePlot.new()
	graph.custom_minimum_size = Vector2(0, 180)
	ps.add_child(graph)
	var legend := Style.row(T.S6)
	for item: Array in [["Enter", T.EMBER], ["Move", T.TEAL], ["Leave", T.TEXT_2]]:
		var r := Style.row(T.S2)
		var sw := ColorRect.new()
		sw.color = item[1]
		sw.custom_minimum_size = Vector2(16, 3)
		sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		r.add_child(sw)
		r.add_child(Style.text(item[0], "label", T.TEXT_2))
		legend.add_child(r)
	ps.add_child(legend)
	g.add_child(plot)
	var times := Style.stack(0)
	for item: Array in [["Press feedback", T.FEEDBACK, "Starts within this, on every input"], ["Fast", T.FAST, "Hover, focus and release"], ["Base", T.BASE, "Switches, tabs and values"], ["Screen", T.SCREEN, "Screens and dialogs"], ["Longest", T.SLOW, "The ceiling for any menu change"]]:
		var r := Style.row(T.S4)
		r.custom_minimum_size.y = T.CONTROL_H
		var n := Style.number("%d ms" % roundi(item[1] * 1000.0), "body_strong", T.WHITE)
		n.custom_minimum_size.x = 96
		n.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		r.add_child(n)
		var w := Style.stack(0)
		w.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		w.add_child(Style.text(item[0], "body_strong"))
		w.add_child(Style.text(item[2], "label", T.TEXT_2))
		r.add_child(w)
		times.add_child(r)
		times.add_child(Style.divider())
	g.add_child(times)
	s.add_child(g)


class _CurvePlot extends Control:
	const T := preload("res://games/unleashed/style/tokens.gd")
	const Motion := preload("res://games/unleashed/style/motion.gd")

	func _draw() -> void:
		var r := Rect2(Vector2(8, 8), size - Vector2(16, 16))
		draw_rect(r, T.LINE, false, 1.0)
		for i in range(1, 4):
			var x := r.position.x + r.size.x * i / 4.0
			draw_line(Vector2(x, r.position.y), Vector2(x, r.end.y), Color(T.WHITE, 0.06), 1.0)
		for pair: Array in [[Tween.EASE_IN, T.TEXT_2], [Tween.EASE_IN_OUT, T.TEAL], [Tween.EASE_OUT, T.EMBER]]:
			var pts := PackedVector2Array()
			for i in 65:
				var t := i / 64.0
				var y := Motion.curve(t, pair[0])
				pts.append(Vector2(r.position.x + r.size.x * t, r.end.y - r.size.y * y))
			draw_polyline(pts, pair[1], 2.0 if pair[0] == Tween.EASE_OUT else 1.5, true)


func _footer() -> void:
	page.add_child(Style.divider())
	var f := Style.stack(T.S2)
	f.add_child(Style.text("Type: Inter and Barlow Condensed, both under the SIL Open Font Licence 1.1. Icons drawn for Unleashed.", "caption", T.TEXT_2, true))
	f.add_child(Style.text("Source: games/unleashed/style. Checked by tests/style_check.gd.", "caption", T.TEXT_2, true))
	page.add_child(f)
