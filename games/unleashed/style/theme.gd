extends RefCounted
## The game's fonts and its one Theme, built from tokens.gd. A screen sets
## `root.theme = Theme.get_theme()` (Style.adopt(root) does it) and every
## Label, Button, Slider, panel and scroll bar under it is on style, even ones
## made without a builder. Named looks are theme type variations
## (Control.theme_type_variation), listed in VARIATIONS.

const T := preload("res://games/unleashed/style/tokens.gd")
const Icons := preload("res://games/unleashed/style/icons.gd")

const FONT_DIR := "res://games/unleashed/style/fonts/"
const TEXT_FILE := FONT_DIR + "InterVariable.ttf"
const DISPLAY_FILES := {600: FONT_DIR + "BarlowCondensed-SemiBold.ttf", 700: FONT_DIR + "BarlowCondensed-Bold.ttf"}

## Label variations, one per type role (tokens.gd TYPE).
const TEXT_VARIATIONS := {
	"display": "TextDisplay", "headline": "TextHeadline", "title": "TextTitle", "title_small": "TextTitleSmall",
	"body": "TextBody", "body_strong": "TextBodyStrong", "label": "TextLabel",
	"label_strong": "TextLabelStrong", "caption": "TextCaption", "overline": "TextOverline",
}
## Every type variation the style defines; the checker refuses others.
const VARIATIONS := [
	"TextDisplay", "TextHeadline", "TextTitle", "TextTitleSmall", "TextBody", "TextBodyStrong", "TextLabel",
	"TextLabelStrong", "TextCaption", "TextOverline",
	"ButtonPrimary", "ButtonSecondary", "ButtonGhost", "ButtonIcon", "Tab", "ListRow", "CardButton", "Switch",
	"Card", "CardRaised", "Dialog", "Toast", "Pill", "Plate",
]

static var _files := {}
static var _fonts := {}
static var _theme: Theme = null


static func _font_file(path: String) -> FontFile:
	if _files.has(path):
		return _files[path]
	var file: FontFile = null
	if ResourceLoader.exists(path):
		file = load(path) as FontFile
	if file == null and FileAccess.file_exists(path):
		# Not imported yet (first run of a fresh checkout): read the raw file.
		file = FontFile.new()
		if file.load_dynamic_font(path) != OK:
			file = null
	if file != null:
		file.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		file.hinting = TextServer.HINTING_LIGHT
		file.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
		file.generate_mipmaps = true
	_files[path] = file
	return file


## The font for a type role (tokens.gd TYPE). numeric = tabular figures, for
## numbers that change (times, speeds, positions), so they never jitter.
static func role_font(role: String, numeric: bool = false) -> Font:
	var spec: Array = T.TYPE.get(role, T.TYPE["body"])
	return face_font(spec[1], spec[2], numeric, spec[4])


## A face ("display" or "text") at an allowed weight.
static func face_font(face: String, weight: int, numeric: bool = false, tracking: int = 0) -> Font:
	var key := "%s:%d:%s:%d" % [face, weight, numeric, tracking]
	if _fonts.has(key):
		return _fonts[key]
	var v := FontVariation.new()
	if face == "display":
		v.base_font = _font_file(DISPLAY_FILES[700] if weight >= 650 else DISPLAY_FILES[600])
	else:
		v.base_font = _font_file(TEXT_FILE)
		var wght := TextServerManager.get_primary_interface().name_to_tag("wght")
		v.variation_opentype = {wght: clampi(weight, 400, 600)}
	var features := {}
	if numeric:
		features[TextServerManager.get_primary_interface().name_to_tag("tnum")] = 1
	v.opentype_features = features
	v.spacing_glyph = tracking
	v.set_meta("unleashed_style", "%s %d" % [face, weight])
	_fonts[key] = v
	return v


static func is_style_font(font: Font) -> bool:
	if font == null:
		return false
	if font.has_meta("unleashed_style"):
		return true
	return font.resource_path.begins_with(FONT_DIR)


# --- Style boxes ----------------------------------------------------------------

static func flat(fill: Color, radius: int = T.RADIUS, border: Color = Color(0, 0, 0, 0), border_width: int = 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.set_corner_radius_all(radius)
	s.border_color = border
	s.set_border_width_all(border_width)
	s.anti_aliasing = true
	s.anti_aliasing_size = 0.8
	s.corner_detail = 8
	return s


static func pad(s: StyleBox, h: float, v: float) -> StyleBox:
	s.content_margin_left = h
	s.content_margin_right = h
	s.content_margin_top = v
	s.content_margin_bottom = v
	return s


## The focus ring: white, 2 dp, 3 dp outside the control, concentric corners.
static func focus_ring(radius: int = T.RADIUS) -> StyleBoxFlat:
	var s := flat(Color(0, 0, 0, 0), radius + T.FOCUS_GAP if radius < T.RADIUS_PILL else radius, T.WHITE, T.FOCUS_WIDTH)
	s.draw_center = false
	s.set_expand_margin_all(T.FOCUS_GAP)
	return s


## Button looks: state -> [fill, border, ink]. One table per kind, tokens only.
const BUTTON_LOOKS := {
	"ButtonPrimary": {
		"normal": ["ember", "", "near_black"], "hover": ["ember@0.86", "", "near_black"],
		"pressed": ["ember@0.70", "", "near_black"], "disabled": ["surface_2", "", "text_3"],
	},
	"ButtonSecondary": {
		"normal": ["surface_2", "line_strong", "white"], "hover": ["surface_3", "line_strong", "white"],
		"pressed": ["surface_1", "line_strong", "white"], "disabled": ["surface_1", "line", "text_3"],
	},
	"ButtonGhost": {
		"normal": ["", "", "white"], "hover": ["surface_2", "", "white"],
		"pressed": ["surface_3", "", "white"], "disabled": ["", "", "text_3"],
	},
	"ButtonIcon": {
		"normal": ["", "", "white"], "hover": ["surface_2", "", "white"],
		"pressed": ["surface_3", "", "white"], "disabled": ["", "", "text_3"],
	},
	"Tab": {
		"normal": ["", "", "text_2"], "hover": ["", "", "white"],
		"pressed": ["", "ember", "white"], "disabled": ["", "", "text_3"],
	},
	"ListRow": {
		"normal": ["surface_1", "", "white"], "hover": ["surface_2", "", "white"],
		"pressed": ["surface_3", "", "white"], "disabled": ["surface_1", "", "text_3"],
	},
	"CardButton": {
		"normal": ["surface_1", "line", "white"], "hover": ["surface_2", "line_strong", "white"],
		"pressed": ["surface_3", "line_strong", "white"], "disabled": ["surface_1", "line", "text_3"],
	},
	"Switch": {
		"normal": ["", "", "white"], "hover": ["", "", "white"],
		"pressed": ["", "", "white"], "disabled": ["", "", "text_3"],
	},
}


## "ember@0.86" -> the ember token at 86% alpha; "" -> transparent.
static func token(spec: String) -> Color:
	if spec == "":
		return Color(0, 0, 0, 0)
	var parts := spec.split("@")
	var c := T.colour(parts[0])
	if parts.size() > 1:
		c.a = float(parts[1])
	return c


static func button_box(kind: String, state: String) -> StyleBoxFlat:
	var look: Array = BUTTON_LOOKS[kind][state]
	var radius := T.RADIUS_PILL if kind == "ButtonIcon" else T.RADIUS
	var s: StyleBoxFlat
	if kind == "Tab":
		s = flat(Color(0, 0, 0, 0), 0)
		s.border_color = token(look[1]) if look[1] != "" else Color(0, 0, 0, 0)
		s.border_width_bottom = 2 if look[1] != "" else 0
		pad(s, T.S4, T.S3)
		return s
	s = flat(token(look[0]), radius, token(look[1]) if look[1] != "" else Color(0, 0, 0, 0), T.BORDER if look[1] != "" else 0)
	match kind:
		"ButtonIcon":
			pad(s, T.S3, T.S3)
		"ListRow":
			pad(s, T.S4, T.S3)
		"CardButton":
			pad(s, T.S6, T.S6)
		"Switch":
			pad(s, 0, 0)
		_:
			pad(s, T.S6, T.S3)
	return s


static func _button_type(th: Theme, kind: String, role: String) -> void:
	var looks: Dictionary = BUTTON_LOOKS[kind]
	th.set_type_variation(kind, "Button")
	th.set_font("font", kind, role_font(role))
	th.set_font_size("font_size", kind, T.TYPE[role][0])
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		th.set_stylebox(state, kind, button_box(kind, state))
	th.set_stylebox("hover_pressed", kind, button_box(kind, "pressed"))
	th.set_stylebox("focus", kind, focus_ring(T.RADIUS_PILL if kind == "ButtonIcon" else (0 if kind == "Tab" else T.RADIUS)))
	var ink := {"normal": token(looks["normal"][2]), "hover": token(looks["hover"][2]),
		"pressed": token(looks["pressed"][2]), "disabled": token(looks["disabled"][2])}
	for pair: Array in [["font_color", "normal"], ["font_hover_color", "hover"], ["font_pressed_color", "pressed"],
			["font_hover_pressed_color", "pressed"], ["font_focus_color", "normal"], ["font_disabled_color", "disabled"],
			["icon_normal_color", "normal"], ["icon_hover_color", "hover"], ["icon_pressed_color", "pressed"],
			["icon_hover_pressed_color", "pressed"], ["icon_focus_color", "normal"], ["icon_disabled_color", "disabled"]]:
		th.set_color(pair[0], kind, ink[pair[1]])
	th.set_constant("h_separation", kind, T.S2)
	th.set_constant("icon_max_width", kind, T.ICON)
	th.set_constant("outline_size", kind, 0)


static func _label_type(th: Theme, variation: String, role: String) -> void:
	th.set_type_variation(variation, "Label")
	th.set_font("font", variation, role_font(role))
	th.set_font_size("font_size", variation, T.TYPE[role][0])
	th.set_color("font_color", variation, T.TEXT)
	th.set_constant("line_spacing", variation, 4 if T.TYPE[role][1] == "text" else 0)


static func _panel_type(th: Theme, variation: String, base: String, box: StyleBox) -> void:
	th.set_type_variation(variation, base)
	th.set_stylebox("panel", variation, box)


## The one Theme (built once, shared by every screen).
static func get_theme() -> Theme:
	if _theme != null:
		return _theme
	var th := Theme.new()
	th.default_font = role_font("body")
	th.default_font_size = T.TYPE["body"][0]

	# Labels
	th.set_font("font", "Label", role_font("body"))
	th.set_font_size("font_size", "Label", T.TYPE["body"][0])
	th.set_color("font_color", "Label", T.TEXT)
	th.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0))
	th.set_constant("line_spacing", "Label", 4)
	for role: String in TEXT_VARIATIONS:
		_label_type(th, TEXT_VARIATIONS[role], role)
	th.set_font("normal_font", "RichTextLabel", role_font("body"))
	th.set_font("bold_font", "RichTextLabel", role_font("body_strong"))
	th.set_font_size("normal_font_size", "RichTextLabel", T.TYPE["body"][0])
	th.set_font_size("bold_font_size", "RichTextLabel", T.TYPE["body"][0])
	th.set_color("default_color", "RichTextLabel", T.TEXT)

	# Buttons: the plain Button is the secondary look.
	_button_type(th, "ButtonSecondary", "body_strong")
	for item: String in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
		th.set_stylebox(item, "Button", th.get_stylebox(item, "ButtonSecondary"))
	th.set_font("font", "Button", role_font("body_strong"))
	th.set_font_size("font_size", "Button", T.TYPE["body_strong"][0])
	for item: String in th.get_color_list("ButtonSecondary"):
		th.set_color(item, "Button", th.get_color(item, "ButtonSecondary"))
	th.set_constant("h_separation", "Button", T.S3)
	th.set_constant("icon_max_width", "Button", T.ICON)
	_button_type(th, "ButtonPrimary", "body_strong")
	_button_type(th, "ButtonGhost", "body_strong")
	_button_type(th, "ButtonIcon", "body_strong")
	_button_type(th, "Tab", "body_strong")
	_button_type(th, "ListRow", "body")
	_button_type(th, "CardButton", "body")
	_button_type(th, "Switch", "body")
	th.set_stylebox("focus", "Switch", StyleBoxEmpty.new())

	# Panels
	var card := pad(flat(T.SURFACE_1, T.RADIUS, T.LINE, T.BORDER), T.S6, T.S6)
	th.set_stylebox("panel", "PanelContainer", card)
	th.set_stylebox("panel", "Panel", flat(T.SURFACE_1, T.RADIUS, T.LINE, T.BORDER))
	_panel_type(th, "Card", "PanelContainer", card)
	_panel_type(th, "CardRaised", "PanelContainer", pad(flat(T.SURFACE_2, T.RADIUS, T.LINE_STRONG, T.BORDER), T.S6, T.S6))
	_panel_type(th, "Dialog", "PanelContainer", pad(flat(T.SURFACE_1, T.RADIUS, T.LINE_STRONG, T.BORDER), T.S8, T.S8))
	_panel_type(th, "Toast", "PanelContainer", pad(flat(T.SURFACE_2, T.RADIUS, T.LINE_STRONG, T.BORDER), T.S4, T.S3))
	_panel_type(th, "Pill", "PanelContainer", pad(flat(T.WHITE, T.RADIUS_PILL), T.S3, 3))
	_panel_type(th, "Plate", "PanelContainer", pad(flat(T.NEAR_BLACK, T.RADIUS), T.S6, T.S6))

	# Slider: a 4 dp track, ember fill; the knob is drawn by widgets (crisp at any scale).
	var track := pad(flat(T.SURFACE_3, T.RADIUS_PILL), 0, 2)
	var fill := pad(flat(T.EMBER, T.RADIUS_PILL), 0, 2)
	th.set_stylebox("slider", "HSlider", track)
	th.set_stylebox("grabber_area", "HSlider", fill)
	th.set_stylebox("grabber_area_highlight", "HSlider", fill)
	th.set_stylebox("focus", "HSlider", StyleBoxEmpty.new())
	var blank := _blank(T.ICON)
	for item: String in ["grabber", "grabber_highlight", "grabber_disabled", "tick"]:
		th.set_icon(item, "HSlider", blank)
	th.set_constant("center_grabber", "HSlider", 0)

	# Progress bar (stat bars): surface track, white fill.
	th.set_stylebox("background", "ProgressBar", flat(T.SURFACE_3, T.RADIUS_PILL))
	th.set_stylebox("fill", "ProgressBar", flat(T.WHITE, T.RADIUS_PILL))
	th.set_font("font", "ProgressBar", role_font("label", true))
	th.set_font_size("font_size", "ProgressBar", T.TYPE["label"][0])
	th.set_color("font_color", "ProgressBar", T.TEXT)

	# Scroll bars: a thin white thumb, no arrows.
	for bar: String in ["VScrollBar", "HScrollBar"]:
		th.set_stylebox("scroll", bar, pad(flat(Color(0, 0, 0, 0), T.RADIUS_PILL), 2, 2))
		th.set_stylebox("scroll_focus", bar, pad(flat(Color(0, 0, 0, 0), T.RADIUS_PILL), 2, 2))
		var thumb := pad(flat(T.LINE_STRONG, T.RADIUS_PILL), 2, 2)
		th.set_stylebox("grabber", bar, thumb)
		th.set_stylebox("grabber_highlight", bar, pad(flat(T.TEXT_2, T.RADIUS_PILL), 2, 2))
		th.set_stylebox("grabber_pressed", bar, pad(flat(T.WHITE, T.RADIUS_PILL), 2, 2))
		for item: String in ["increment", "increment_highlight", "increment_pressed", "decrement", "decrement_highlight", "decrement_pressed"]:
			th.set_icon(item, bar, _blank(1))
	th.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())
	th.set_stylebox("focus", "ScrollContainer", StyleBoxEmpty.new())

	# Text fields
	var field := pad(flat(T.SURFACE_1, T.RADIUS, T.LINE_STRONG, T.BORDER), T.S4, T.S3)
	th.set_stylebox("normal", "LineEdit", field)
	th.set_stylebox("focus", "LineEdit", focus_ring())
	th.set_stylebox("read_only", "LineEdit", pad(flat(T.SURFACE_1, T.RADIUS, T.LINE, T.BORDER), T.S4, T.S3))
	th.set_font("font", "LineEdit", role_font("body"))
	th.set_font_size("font_size", "LineEdit", T.TYPE["body"][0])
	th.set_color("font_color", "LineEdit", T.TEXT)
	th.set_color("font_placeholder_color", "LineEdit", T.TEXT_3)
	th.set_color("caret_color", "LineEdit", T.EMBER)
	th.set_color("selection_color", "LineEdit", Color(T.TEAL, 0.35))

	# Tooltips and pop-up lists
	th.set_stylebox("panel", "TooltipPanel", pad(flat(T.SURFACE_2, T.RADIUS, T.LINE_STRONG, T.BORDER), T.S3, T.S2))
	th.set_font("font", "TooltipLabel", role_font("label"))
	th.set_font_size("font_size", "TooltipLabel", T.TYPE["label"][0])
	th.set_color("font_color", "TooltipLabel", T.TEXT)
	th.set_stylebox("panel", "PopupMenu", pad(flat(T.SURFACE_2, T.RADIUS, T.LINE_STRONG, T.BORDER), T.S2, T.S2))
	th.set_stylebox("hover", "PopupMenu", flat(T.SURFACE_3, T.RADIUS))
	th.set_font("font", "PopupMenu", role_font("body"))
	th.set_font_size("font_size", "PopupMenu", T.TYPE["body"][0])
	th.set_color("font_color", "PopupMenu", T.TEXT)
	th.set_color("font_hover_color", "PopupMenu", T.TEXT)
	th.set_color("font_disabled_color", "PopupMenu", T.TEXT_3)
	th.set_constant("v_separation", "PopupMenu", T.S3)

	# Containers keep to the grid by default.
	th.set_constant("separation", "VBoxContainer", T.S4)
	th.set_constant("separation", "HBoxContainer", T.S4)
	th.set_constant("h_separation", "GridContainer", T.S4)
	th.set_constant("v_separation", "GridContainer", T.S4)
	th.set_constant("h_separation", "HFlowContainer", T.S4)
	th.set_constant("v_separation", "HFlowContainer", T.S4)
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		th.set_constant(side, "MarginContainer", 0)
	_theme = th
	return th


## A see-through square texture (keeps hit areas without drawing anything).
static func _blank(px: int) -> Texture2D:
	var img := Image.create(maxi(px, 1), maxi(px, 1), false, Image.FORMAT_RGBA8)
	return ImageTexture.create_from_image(img)
