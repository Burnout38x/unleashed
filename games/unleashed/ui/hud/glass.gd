extends RefCounted
## The race displays' ground and ink (ui/race_hud.gd, scripts/hud.gd,
## ui/charge_meter.gd): translucent glass in place of near black plates.
##
## Desktop renderer, Medium preset and up: frosted glass (glass.gdshader: the
## frame behind blurred through the screen texture's mipmaps, tinted near
## black at the "Display opacity" setting's strength, a soft sheen at the top
## and a hairline light edge). Phone renderer and the Low preset: the same
## shape as a soft gradient scrim with no screen read (scrim.gdshader).
## "Solid" (the setting's third choice) restores near opaque plates.
##
## Legibility does not lean on the glass: every display glyph carries a halo
## (halo(): a tight near black outline and a soft shadow), so white text stays
## readable over a white wall, salt flats or a low sun, and over a night street.
## Colours are tokens only (tokens.gd, HUD_*).

const T := preload("res://games/unleashed/style/tokens.gd")
const Th := preload("res://games/unleashed/style/theme.gd")
const Store := preload("res://games/unleashed/scripts/settings_store.gd")
const SETTINGS := "res://games/unleashed/settings/settings.gd"
const GLASS_SHADER := preload("res://games/unleashed/ui/hud/glass.gdshader")
const SCRIM_SHADER := preload("res://games/unleashed/ui/hud/scrim.gdshader")
const KEY := "hud_opacity"

## Set by tests: "" reads the setting, else "light", "standard" or "solid".
static var force_opacity := ""
## Set by tests: -1 decides from the renderer and preset, 0 no blur, 1 blur.
static var force_blur := -1


static func _settings() -> Script:
	return load(SETTINGS) as Script if ResourceLoader.exists(SETTINGS) else null


## The "Display opacity" choice: "light", "standard" (the default) or "solid".
static func opacity() -> String:
	if not force_opacity.is_empty():
		return force_opacity
	var s := _settings()
	if s != null:
		var v: Variant = s.call("get_value", KEY)
		if v is String and T.HUD_OPACITY.has(v):
			return v
	return "standard"


## The glass tint for the current choice.
static func tint() -> Color:
	return T.HUD_OPACITY[opacity()]


## True where the frosted glass is drawn: the desktop renderer, not on Low.
static func blur_ok() -> bool:
	if force_blur >= 0:
		return force_blur == 1
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		return false
	var s := _settings()
	if s != null and str(s.call("get_value", "gfx_preset")) == "low":
		return false
	return true


## Reduce motion: the launcher's own switch or the game's setting.
static func reduce_motion() -> bool:
	if Store.shared("reduce_motion") == true:
		return true
	var s := _settings()
	return s != null and s.call("get_value", "cam_reduce_motion") == true


## The settings' changed(key, value) signal, or an empty one.
static func changed_signal() -> Signal:
	var s := _settings()
	return s.call("changed") if s != null else Signal()


## A panel of glass. kind: "glass" (a block of the display) or "faint" (a
## ground behind bare text only: a soft gradient that fades out to the right).
static func panel(pad_h: float = T.S3, pad_v: float = T.S2, kind: String = "glass", radius: float = T.RADIUS) -> PanelContainer:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.set_meta("glass_kind", kind)
	p.set_meta("glass_pad", Vector2(pad_h, pad_v))
	p.set_meta("glass_radius", radius)
	p.resized.connect(_fit.bind(p))
	restyle(p)
	return p


## A bar of colour down a panel's left side (calls): width 0 takes it away.
static func set_accent(p: Control, colour: Color, width: float = 4.0) -> void:
	if p.get_meta("accent", Color(0, 0, 0, 0)) == colour and float(p.get_meta("accent_w", 0.0)) == width:
		return
	p.set_meta("accent", colour)
	p.set_meta("accent_w", width)
	restyle(p)


## Builds the panel's style box and material for the current setting and renderer.
static func restyle(p: Control) -> void:
	var kind := str(p.get_meta("glass_kind", "glass"))
	var pad: Vector2 = p.get_meta("glass_pad", Vector2(T.S3, T.S2))
	var radius := float(p.get_meta("glass_radius", T.RADIUS))
	var accent: Color = p.get_meta("accent", Color(0, 0, 0, 0))
	var accent_w := float(p.get_meta("accent_w", 0.0))
	var solid := opacity() == "solid"
	var box: StyleBoxFlat
	if solid:
		box = Th.flat(T.HUD_GLASS_SOLID, int(radius), T.LINE if kind == "glass" else Color(0, 0, 0, 0), T.BORDER if kind == "glass" else 0)
		if accent_w > 0.0:
			box.set_border_width_all(0)
			box.border_color = accent
			box.border_width_left = int(accent_w)
		p.material = null
	else:
		var fill := tint() if kind == "glass" else Color(T.HUD_FAINT, minf(T.HUD_FAINT.a, tint().a + 0.06))
		box = Th.flat(fill, 0)
		box.anti_aliasing = false
		var blur := kind == "glass" and blur_ok()
		var m := ShaderMaterial.new()
		m.shader = GLASS_SHADER if blur else SCRIM_SHADER
		m.set_shader_parameter("radius", radius)
		m.set_shader_parameter("edge_colour", T.HUD_EDGE if kind == "glass" else Color(T.HUD_EDGE, 0.0))
		m.set_shader_parameter("accent", accent)
		m.set_shader_parameter("accent_w", accent_w)
		m.set_shader_parameter("fade_right", 0.6 if kind == "faint" else 0.0)
		if blur:
			m.set_shader_parameter("sheen_colour", T.HUD_SHEEN)
		p.material = m
	Th.pad(box, pad.x + (accent_w if accent_w > 0.0 and not solid else 0.0), pad.y)
	p.add_theme_stylebox_override("panel", box)
	p.set_meta("glass_mode", "%s %s" % [opacity(), "solid" if solid else ("glass" if p.material != null and (p.material as ShaderMaterial).shader == GLASS_SHADER else "scrim")])
	_fit(p)


## How a panel is drawn now: "<choice> glass|scrim|solid" (tests read it).
static func mode_of(p: Control) -> String:
	return str(p.get_meta("glass_mode", ""))


static func _fit(p: Control) -> void:
	if p.material is ShaderMaterial:
		(p.material as ShaderMaterial).set_shader_parameter("box_size", p.size)


## The halo every display glyph carries: a tight outline and a soft shadow.
static func halo(l: Label, strength: float = 1.0) -> void:
	l.add_theme_color_override("font_outline_color", T.HUD_HALO)
	l.add_theme_constant_override("outline_size", maxi(roundi(T.HUD_HALO_DP * strength), 1))
	l.add_theme_color_override("font_shadow_color", T.HUD_SHADOW)
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", T.HUD_SHADOW_DROP)
	l.add_theme_constant_override("shadow_outline_size", maxi(roundi(T.HUD_SHADOW_DP * strength), 1))
	l.set_meta("halo", true)


## halo() on every label under n.
static func halo_tree(n: Node, strength: float = 1.0) -> void:
	for l: Node in n.find_children("*", "Label", true, false):
		halo(l as Label, strength)
	if n is Label:
		halo(n as Label, strength)


## Restyles every glass panel under n (after the setting changed).
static func restyle_tree(n: Node) -> void:
	for c: Node in n.find_children("*", "", true, false):
		if c is Control and c.has_meta("glass_kind"):
			restyle(c as Control)
