extends RefCounted
## The menus' look, built on the game's style system (style/): fonts, type
## scale, colours, spacing, radius, focus ring, button states and icons all come
## from style/tokens.gd and style/theme.gd. This file only gives the menus short
## names for them, so screens keep one import. Sizes are in density independent
## pixels (dp): the menu root is scaled so one unit is one dp.

const Style := preload("res://games/unleashed/style/style.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const Th := preload("res://games/unleashed/style/theme.gd")
const Widgets := preload("res://games/unleashed/style/widgets.gd")
const Audio := preload("res://games/unleashed/audio/audio.gd")
const Settings := preload("res://games/unleashed/settings/settings.gd")

const NIGHT := T.NEAR_BLACK
const PANEL := T.SURFACE_1
const PANEL_HI := T.SURFACE_2
const EMBER := T.EMBER
const EMBER_SOFT := Color(T.EMBER, 0.22)
const TEAL := T.TEAL
const WHITE := T.WHITE
const MUTED := T.TEXT_2
const FAINT := T.LINE

## Smallest tap target and text (dp), checked by tests/menu_test.gd.
const MIN_TARGET := 48.0
const MIN_TEXT := 12

const TEXT_SMALL := 14
const TEXT_BODY := 17
const TEXT_ITEM := 22
const TEXT_TITLE := 30

## Spacing on the 8 point grid.
const GAP := 16
const GAP_SMALL := 8
const GAP_LARGE := 24


## The one Theme; set on each menu root.
static func theme() -> Theme:
	return Style.theme()


## A label in a type role (display, headline, title, body, body_strong, label,
## label_strong, caption, overline). Capitals are set by the style.
static func text(value: String, role: String = "body", colour: Color = T.TEXT, wrap: bool = false) -> Label:
	return Style.text(value, role, colour, wrap)


## An icon from the set, white.
static func icon(name: String, dp: int = T.ICON, colour: Color = T.WHITE) -> Control:
	return Style.icon(name, dp, colour)


## A panel look for shapes the menus draw themselves (tokens only).
static func box(bg: Color, radius: float = T.RADIUS, border: Color = Color(0, 0, 0, 0), width: int = 0) -> StyleBoxFlat:
	var b := Th.flat(bg, int(radius), border, width)
	Th.pad(b, T.S4, T.S2)
	return b


## A button: the accent one is the screen's primary (ember); the rest are
## secondary. Large sizes (22 and up) are 56 dp tall.
static func button(label: String, size: int = TEXT_BODY, accent: bool = false, icon_name: String = "") -> Button:
	return Style.button(label, "primary" if accent else "secondary", icon_name, size >= TEXT_ITEM)


## A ghost button (Back, Close) with an optional icon.
static func ghost(label: String, icon_name: String = "") -> Button:
	return Style.button(label, "ghost", icon_name)


## Marks a tab button as the chosen one (ember edge) or not.
static func mark_tab(b: Button, on: bool) -> void:
	b.add_theme_stylebox_override("normal", box(EMBER_SOFT if on else PANEL, T.RADIUS, EMBER if on else FAINT, 2 if on else 1))


## Plays an interface sound (move, select, back, error, purchase or reward)
## through the game's sound node, unless Interface sounds is off.
static func sound(node: Node, sound_name: String) -> void:
	if node == null or not node.is_inside_tree():
		return
	if not bool(Settings.get_value("snd_ui_sounds")):
		return
	var a: Node = Audio.find(node.get_tree())
	if a != null and a.has_method("ui"):
		a.call("ui", sound_name)


## Makes the game's fonts draw at the size they are shown. The menu root is
## scaled to dp, so without this the glyphs are drawn small and stretched soft.
static func set_text_scale(px_per_dp: float) -> void:
	for role: String in T.TYPE:
		var f := Th.role_font(role)
		if f is FontVariation and (f as FontVariation).base_font is FontFile:
			((f as FontVariation).base_font as FontFile).oversampling = px_per_dp
