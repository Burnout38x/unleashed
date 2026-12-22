extends RefCounted
## The quality gate's mechanical checks (DESIGN.md section 7A). Static checks
## read scripts, scenes, import settings and CREDITS.md; runtime checks walk a
## live node tree. Each problem is recorded with its file, node, rule and the
## slice that owns the file. tests/style_check.gd drives it.
##
## Rules:
##   font.face        a font that is not one of the two style faces (or faux bold)
##   font.size        a font size outside the type scale 12 14 17 22 30 44
##   colour.token     an interface colour that is not a token (any alpha allowed)
##   text.placeholder placeholder, debug or "coming soon" text outside its one allowed place
##   text.spacing     shown text with leading or trailing spaces
##   text.case        Title Case or ALL CAPS written into a string (sentence case; capitals come from the style)
##   text.glyph       emoji or a symbol character standing in for an icon
##   tap.size         a control under 48 x 48 dp in a phone layout
##   image.stretch    a picture drawn off its aspect ratio
##   icon.set         an icon texture that is not from style/icons.gd
##   tex.mipmaps      a texture on a 3D material without mipmaps or anisotropic filtering
##   credits.missing  an asset file with no line in CREDITS.md
##   i18n.key         a translation key with no entry (only when the game uses translations)
##   style.variation  a theme type variation the style does not define
##   control.unstyled a control drawn with the engine's default look, or a type the style does not cover

const T := preload("res://games/unleashed/style/tokens.gd")
const Th := preload("res://games/unleashed/style/theme.gd")
const Icons := preload("res://games/unleashed/style/icons.gd")

const GAME := "res://games/unleashed/"
const CREDITS := "res://CREDITS.md"
const ALLOW := "res://games/unleashed/quality/allow.json"

## Not shipped, or tools of the gate itself: no shipped-string checks.
const SKIP_DIRS := ["tests/", "tools/", "quality/", "art_src/", ".godot/"]
const ASSET_EXT := ["png", "jpg", "jpeg", "webp", "exr", "hdr", "tga", "bmp", "svg", "glb", "gltf", "fbx",
	"obj", "blend", "ogg", "wav", "mp3", "ttf", "otf", "woff", "woff2"]
const CONTROL_BASES := ["Control", "Label", "Button", "BaseButton", "Panel", "PanelContainer", "Container",
	"VBoxContainer", "HBoxContainer", "BoxContainer", "MarginContainer", "CenterContainer", "GridContainer",
	"TextureRect", "ColorRect", "RichTextLabel", "CanvasLayer", "ScrollContainer", "Range", "HSlider", "VSlider",
	"ProgressBar", "LineEdit", "TabBar", "NinePatchRect", "AspectRatioContainer", "FlowContainer",
	"HFlowContainer", "VFlowContainer", "TextureButton", "TextureProgressBar", "SubViewportContainer"]
## Types the style does not draw; screens use the style's builders instead.
const UNCOVERED := ["Tree", "ItemList", "OptionButton", "CheckBox", "CheckButton", "SpinBox", "TabContainer",
	"TabBar", "MenuButton", "ColorPicker", "ColorPickerButton", "TextEdit", "CodeEdit", "GraphEdit", "LinkButton"]
const ACRONYMS := ["AA", "AI", "API", "CPU", "DP", "FPS", "FSR", "FXAA", "GPU", "HDR", "HUD", "ID", "LOD", "LUFS",
	"MSAA", "OK", "PC", "RAM", "RT", "SDFGI", "SFX", "SIL", "SSAO", "SSIL", "SSR", "TAA", "UI", "USB", "VFX", "VRAM",
	"KM", "MS", "FHD", "QHD", "UHD", "OFL", "RGB", "XP", "VS", "GB", "MB", "KB", "LT", "RT", "LB", "RB", "ESC", "B", "A", "X", "Y"]
const PLACEHOLDER := "(?i)\\b(lorem|ipsum|lipsum|todo|fixme|tbd|wip|placeholder|dummy|debug|asdf|qwerty|test|testing|tester|sample text|hello world|coming soon|not implemented|untitled|temp text|xxx+|foo)\\b"
const OWNERS := [
	["ui/menus/", "S9"], ["settings/", "S9"], ["sandbox/", "S9"], ["main.gd", "S9"], ["main.tscn", "S9"],
	["scripts/graphics_panel.gd", "S9"], ["scripts/settings_store.gd", "S9"],
	["race/", "S3"], ["track/", "S3"], ["scripts/track.gd", "S3"], ["scripts/hud.gd", "S3"],
	["ui/race_hud.gd", "S3"], ["ui/results.gd", "S3"],
	["charge/", "S2"], ["ui/charge_meter.gd", "S2"], ["scripts/car.gd", "S2"],
	["ai/", "S4"], ["economy/", "S8"], ["progress/", "S8"], ["admin/", "S8"],
	["scripts/input_setup.gd", "S10"], ["scripts/touch_controls.gd", "S10"], ["haptics/", "S10"],
	["tracks/", "S13"], ["models/", "S12"], ["cars/", "S12"], ["render/", "S14"], ["spikes/raytrace/", "S14"],
	["core/", "S0"], ["scripts/chase_camera.gd", "S17"], ["hover/", "S17"], ["skills/", "S18"],
	["ui/skill_button.gd", "S18"], ["ui/skill_slot.gd", "S18"], ["garage/", "S20"], ["ui/garage/", "S20"], ["story/", "S21"],
	["ui/story/", "S21"], ["versus/", "S22"], ["local/", "S22"], ["ui/versus/", "S22"], ["calendar/", "S19"],
	["ui/odyssey/", "S19"], ["roster/", "S16"], ["unlocks/", "S16"], ["packs/", "S26"], ["style/", "S24"],
	["quality/", "S24"], ["audio/", "S11"], ["damage/", "S7"], ["crash/", "S7"], ["fx/", "S7"],
	["gadgets/", "S6"], ["rivals/", "S5"], ["net/", "S23"], ["scenes/", "S25"], ["ghost/", "S15"], ["daily/", "S15"],
]

var problems: Array = []
var checks := 0
## Paths (under res://) held to strict; everything else is reported only.
var strict_prefixes: Array = ["res://games/unleashed/style/"]
var strict_all := false

var _allow := {}
var _placeholder := RegEx.create_from_string(PLACEHOLDER)
var _word := RegEx.create_from_string("[A-Za-z][A-Za-z']*")
var _seen_textures := {}
var _credits_text := ""
var _nouns: Array = []


func _init() -> void:
	if FileAccess.file_exists(ALLOW):
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(ALLOW))
		if data is Dictionary:
			_allow = data
	var names: Array = _allow.get("proper_nouns", [])
	names.sort_custom(func(a: String, b: String) -> bool: return a.length() > b.length())
	for noun: String in names:
		var esc := ""
		for ch in noun:
			esc += ("\\" + ch) if "\\^$.|?*+()[]{}".contains(ch) else ch
		_nouns.append(RegEx.create_from_string("(?<![A-Za-z])" + esc + "(?![A-Za-z])"))


# --- Bookkeeping ---------------------------------------------------------------

static func owner_of(path: String) -> String:
	var rel := path.trim_prefix(GAME)
	for pair: Array in OWNERS:
		if rel.begins_with(pair[0]) or rel == pair[0]:
			return pair[1]
	return "lead"


func is_strict(path: String) -> bool:
	if strict_all:
		return true
	for p: String in strict_prefixes:
		if path.begins_with(p):
			return true
	return false


func fail(file: String, node: String, rule: String, detail: String) -> void:
	checks += 1
	problems.append({"file": file, "node": node, "rule": rule, "detail": detail,
		"owner": owner_of(file), "strict": is_strict(file)})


func pass_check() -> void:
	checks += 1


func strict_problems() -> Array:
	return problems.filter(func(p: Dictionary) -> bool: return p["strict"])


func report_problems() -> Array:
	return problems.filter(func(p: Dictionary) -> bool: return not p["strict"])


# --- Files ---------------------------------------------------------------------------

## Every file under a folder (res:// path), skipping the folders in skip.
static func files_under(dir: String, skip: Array = []) -> Array:
	var out := []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		out.append(dir.path_join(f))
	for sub in d.get_directories():
		var rel := dir.path_join(sub).trim_prefix(GAME) + "/"
		var skipped := false
		for s: String in skip:
			if rel.begins_with(s):
				skipped = true
		if not skipped and not sub.begins_with("."):
			out.append_array(files_under(dir.path_join(sub), skip))
	return out


static func shipped(path: String) -> bool:
	var rel := path.trim_prefix(GAME)
	for s: String in SKIP_DIRS:
		if rel.begins_with(s):
			return false
	return true


# --- Static: scripts ---------------------------------------------------------------------

## [line, text, context] for every string literal outside comments; context is
## the code on that line before the string.
static func string_literals(source: String) -> Array:
	var out := []
	var line := 1
	var i := 0
	var n := source.length()
	var line_start := 0
	while i < n:
		var ch := source[i]
		if ch == "\n":
			line += 1
			line_start = i + 1
			i += 1
			continue
		if ch == "#":
			while i < n and source[i] != "\n":
				i += 1
			continue
		if ch == "\"" or ch == "'":
			var triple := source.substr(i, 3) == ch + ch + ch
			var quote := ch + ch + ch if triple else ch
			var start := i + quote.length()
			var j := start
			var text := ""
			while j < n:
				if source[j] == "\\" and j + 1 < n:
					var nx := source[j + 1]
					text += {"n": "\n", "t": "\t", "\"": "\"", "'": "'", "\\": "\\"}.get(nx, nx)
					j += 2
					continue
				if source.substr(j, quote.length()) == quote:
					break
				if source[j] == "\n" and not triple:
					break
				text += source[j]
				j += 1
			var context := source.substr(line_start, i - line_start)
			var end := j + quote.length()
			var after := source.substr(end, 40).strip_edges(true, false)
			out.append([line, text, context, after])
			for k in range(i, mini(end, n)):
				if source[k] == "\n":
					line += 1
					line_start = k + 1
			i = end
			continue
		i += 1
	return out


## True when a string is probably shown to the player (not a path, key or id).
static func is_display_string(s: String, context: String) -> bool:
	var stripped := s.strip_edges()
	if stripped.length() < 2:
		return false
	if s.begins_with("res://") or s.begins_with("user://") or s.begins_with("uid://") or s.contains("://"):
		return false
	for skip: String in ["print(", "print_debug(", "printerr(", "push_error(", "push_warning(", "assert(", "print_rich(",
			"has_method(", "call(", "connect(", "get_node", "find_child", "load(", "preload(", "has_meta(", "set_meta(",
			"get_meta(", "is_action", "InputMap", "add_theme_", "get_theme_", "begins_with(", "ends_with(", "match ",
			"ClassDB", "Engine.", "OS.", "ProjectSettings", "set(", "get(", "emit_signal(", "RegEx", "JSON", "Time.",
			"name_to_tag(", "groups", "add_to_group(", "is_in_group(", "tween_property(", "get_cmdline", "format("]:
		if context.contains(skip):
			return false
	if not RegEx.create_from_string("[A-Za-z]").search(s):
		return false
	if s.contains("#version") or (s.contains("{") and s.contains(";")):
		return false  # shader or code source
	if not stripped.contains(" ") and (stripped == stripped.to_lower() or stripped.contains("_") or stripped.contains("/") or stripped.contains(".")):
		return false
	if stripped.begins_with("%") and not stripped.contains(" "):
		return false
	return true


static func is_interface_script(path: String, source: String) -> bool:
	var rel := path.trim_prefix(GAME)
	if rel.begins_with("ui/") or rel.begins_with("style/") or rel == "main.gd":
		return true
	var name := rel.get_file()
	for key: String in ["hud", "menu", "panel", "results", "overlay", "touch_controls", "screen", "garage", "title"]:
		if name.contains(key):
			return true
	var m := RegEx.create_from_string("(?m)^extends\\s+([A-Za-z0-9_]+)").search(source)
	return m != null and CONTROL_BASES.has(m.get_string(1))


func check_script(path: String) -> void:
	var source := FileAccess.get_file_as_string(path)
	var ui := is_interface_script(path, source)
	var lines := source.split("\n")
	# Fonts: no fallback, system or outside fonts, no faux bold.
	for idx in lines.size():
		var code := _code_part(lines[idx])
		var where := "line %d" % (idx + 1)
		for bad: String in ["ThemeDB.fallback_font", "SystemFont.new", "variation_embolden", "get_default_theme().default_font"]:
			if code.contains(bad):
				fail(path, where, "font.face", "uses %s; use Style.text() or Theme fonts from style/fonts" % bad)
		var fl := RegEx.create_from_string("load\\(\\s*\"([^\"]+\\.(ttf|otf|woff2?|fnt))\"").search(code)
		if fl != null:
			if fl.get_string(1).begins_with(Th.FONT_DIR):
				pass_check()
			else:
				fail(path, where, "font.face", "loads %s; only the fonts in style/fonts" % fl.get_string(1))
		if not ui:
			continue
		# Font sizes set in code.
		for m in RegEx.create_from_string("add_theme_font_size_override\\(\\s*\"[^\"]+\"\\s*,\\s*(\\d+)").search_all(code):
			_size_rule(path, where, int(m.get_string(1)))
		var cm := RegEx.create_from_string("^\\s*const\\s+([A-Z0-9_]*(TEXT|FONT)[A-Z0-9_]*)\\s*:?=\\s*(\\d+)\\s*$").search(code)
		if cm != null and not cm.get_string(1).contains("MIN") and not cm.get_string(1).contains("MAX"):
			_size_rule(path, where + " " + cm.get_string(1), int(cm.get_string(3)))
		# Colours written in code.
		for m in RegEx.create_from_string("Color\\(\\s*\"(#?[0-9a-fA-F]{6,8})\"\\s*\\)").search_all(code):
			_colour_rule(path, where, Color(m.get_string(1)), m.get_string(0))
		for m in RegEx.create_from_string("Color\\(\\s*([0-9.]+)\\s*,\\s*([0-9.]+)\\s*,\\s*([0-9.]+)\\s*(,\\s*([0-9.]+)\\s*)?\\)").search_all(code):
			var a := float(m.get_string(5)) if m.get_string(5) != "" else 1.0
			_colour_rule(path, where, Color(float(m.get_string(1)), float(m.get_string(2)), float(m.get_string(3)), a), m.get_string(0))
		for m in RegEx.create_from_string("Color\\.([A-Z_]+)").search_all(code):
			var named := m.get_string(1)
			if named in ["WHITE", "TRANSPARENT"]:
				pass_check()
			else:
				fail(path, where, "colour.token", "Color.%s is not a token; use tokens.gd" % named)
	# Strings shown to the player.
	if shipped(path):
		for lit: Array in string_literals(source):
			if is_display_string(lit[1], lit[2]):
				var before: String = lit[2].strip_edges(false, true)
				var joined_before := before.ends_with("+") or before.ends_with("%") or before.ends_with("(")
				check_text(path, "line %d" % lit[0], lit[1], "+" if joined_before and lit[1].begins_with(" ") and not lit[1].ends_with(" ") else lit[3])
	if ui:
		_check_icon_loads(path, source)
	_check_translations(path, source)


static func _code_part(line: String) -> String:
	var in_str := ""
	for i in line.length():
		var c := line[i]
		if in_str != "":
			if c == in_str and (i == 0 or line[i - 1] != "\\"):
				in_str = ""
		elif c == "\"" or c == "'":
			in_str = c
		elif c == "#":
			return line.substr(0, i)
	return line


func _size_rule(path: String, where: String, size: int) -> void:
	if T.is_type_size(size):
		pass_check()
	else:
		fail(path, where, "font.size", "font size %d is not in the type scale %s" % [size, str(T.SIZES)])


func _colour_rule(path: String, where: String, c: Color, written: String) -> void:
	if c.a <= 0.001 or (is_equal_approx(c.r, 1.0) and is_equal_approx(c.g, 1.0) and is_equal_approx(c.b, 1.0)):
		pass_check()  # transparent, or a neutral white modulate
		return
	if T.token_of(c) != "":
		pass_check()
	else:
		fail(path, where, "colour.token", "%s is not a colour token; use tokens.gd" % written)


## Text rules for one shown string. after = code right after the literal (to
## tell "Lap " + n from a stray space).
func check_text(path: String, where: String, text: String, after: String = "") -> void:
	var lower := text.to_lower()
	# Placeholder and debug text.
	var m := _placeholder.search(text)
	if m != null:
		var word := m.get_string(1).to_lower()
		var allowed := false
		var phrases: Dictionary = _allow.get("phrases", {})
		for phrase: String in phrases:
			if lower.contains(phrase.to_lower()) and phrase.to_lower().contains(word):
				var places: Array = phrases[phrase]
				allowed = places.is_empty() or places.has(path)
		if allowed:
			pass_check()
		else:
			fail(path, where, "text.placeholder", "\"%s\" contains \"%s\"" % [_short(text), m.get_string(1)])
	else:
		pass_check()
	# Leading and trailing spaces (a join with + or % is fine).
	var joined := after.begins_with("+") or after.begins_with("%") or after.begins_with("]") or after.begins_with(",")
	if not joined and text != text.strip_edges() and not text.ends_with("\n"):
		fail(path, where, "text.spacing", "\"%s\" has leading or trailing spaces" % _short(text))
	else:
		pass_check()
	# Case.
	var why := case_problem(text)
	if why != "":
		fail(path, where, "text.case", "\"%s\": %s" % [_short(text), why])
	else:
		pass_check()
	# Glyphs standing in for icons.
	var g := glyph_in(text)
	if g != "":
		fail(path, where, "text.glyph", "\"%s\" uses the character %s (U+%04X); use an icon from the set" % [_short(text), g, g.unicode_at(0)])
	else:
		pass_check()


static func _short(s: String) -> String:
	s = s.replace("\n", " ")
	return s if s.length() <= 60 else s.substr(0, 57) + "..."


## "" when the string is in sentence case, else why not.
func case_problem(text: String) -> String:
	var t := text
	for re: RegEx in _nouns:
		t = re.sub(t, "", true)
	var words := []
	for m in _word.search_all(t):
		words.append(m.get_string(0))
	if words.is_empty():
		return ""
	# All capitals written into the string.
	var has_lower := RegEx.create_from_string("[a-z]").search(t) != null
	if not has_lower:
		for w: String in words:
			if w.length() >= 3 and not ACRONYMS.has(w) and not RegEx.create_from_string("^[0-9A-F]+$").search(w):
				return "written in capitals; write sentence case and let the style set capitals"
		return ""
	# Title Case: a capitalised word that does not start a sentence.
	# Sentences, list items (·, |, dashes) and hint groups (two spaces) each start with a capital.
	var sentences := RegEx.create_from_string("(^|[.!?:]\\s+|\\n|\\s*[·|—–]\\s*|\\s{2,})").sub(t, "|", true).split("|", false)
	var bad := 0
	for sentence: String in sentences:
		var ws := []
		for m in _word.search_all(sentence):
			ws.append(m.get_string(0))
		for k in range(1, ws.size()):
			var w: String = ws[k]
			if w.length() >= 3 and w[0] == w[0].to_upper() and w[0] != w[0].to_lower() and w.substr(1) == w.substr(1).to_lower() and not ACRONYMS.has(w):
				bad += 1
	if bad >= 1 and words.size() >= 2:
		return "Title Case; write sentence case (or add the proper noun to quality/allow.json)"
	return ""


## The first emoji or symbol character in s, or "".
static func glyph_in(s: String) -> String:
	for i in s.length():
		var c := s.unicode_at(i)
		if (c >= 0x2190 and c <= 0x21FF) or (c >= 0x2300 and c <= 0x23FF) or (c >= 0x2460 and c <= 0x24FF) \
				or (c >= 0x2500 and c <= 0x27BF) or (c >= 0x2900 and c <= 0x297F) or (c >= 0x2B00 and c <= 0x2BFF) \
				or (c >= 0x1F000 and c <= 0x1FAFF) or c == 0xFE0F or (c >= 0xE000 and c <= 0xF8FF):
			return s[i]
	return ""


func _check_icon_loads(path: String, source: String) -> void:
	for m in RegEx.create_from_string("load\\(\\s*\"([^\"]+\\.(svg|png|webp))\"").search_all(source):
		var p := m.get_string(1)
		if p.contains("/icons/") or p.contains("icon"):
			if p.begins_with(GAME + "style/"):
				pass_check()
			else:
				fail(path, "load", "icon.set", "loads the icon %s; use Style.icon() from the set" % p)


func _check_translations(path: String, source: String) -> void:
	var keys := RegEx.create_from_string("\\btr\\(\\s*\"([^\"]+)\"").search_all(source)
	if keys.is_empty():
		return
	var tables: PackedStringArray = ProjectSettings.get_setting("internationalization/locale/translations", PackedStringArray())
	for m in keys:
		var key := m.get_string(1)
		if tables.is_empty():
			if key == key.to_upper() and key.contains("_"):
				fail(path, "tr", "i18n.key", "translation key %s but the game has no translation tables" % key)
			else:
				pass_check()
			continue
		var found := false
		for t: String in tables:
			var res := load(t)
			if res is Translation and (res as Translation).get_message(key) != StringName(""):
				found = true
		if found:
			pass_check()
		else:
			fail(path, "tr", "i18n.key", "no translation for %s" % key)


# --- Static: tokens -------------------------------------------------------------------------

## Every contrast pair in tokens.gd meets its minimum; "avoid" pairs must fail it.
func check_contrast() -> void:
	var file := "res://games/unleashed/style/tokens.gd"
	for pair: Array in T.CONTRAST_PAIRS:
		var ratio := T.contrast(T.colour(pair[0]), T.colour(pair[1]))
		var ok: bool = ratio < pair[3] if pair[2] == "avoid" else ratio >= pair[3]
		if ok:
			pass_check()
		else:
			fail(file, "CONTRAST_PAIRS", "colour.token", "%s on %s is %.2f:1 for %s (needs %s %.1f)" % [pair[0], pair[1], ratio, pair[2], "under" if pair[2] == "avoid" else "at least", pair[3]])


# --- Static: scenes -------------------------------------------------------------------------

func check_scene_file(path: String) -> void:
	var text := FileAccess.get_file_as_string(path)
	var node := "(root)"
	for raw in text.split("\n"):
		var line := raw.strip_edges()
		var nm := RegEx.create_from_string("^\\[node name=\"([^\"]+)\"").search(line)
		if nm != null:
			node = nm.get_string(1)
			continue
		var fs := RegEx.create_from_string("^theme_override_font_sizes/[a-z_]+ = (\\d+)").search(line)
		if fs != null:
			_size_rule(path, node, int(fs.get_string(1)))
		var fc := RegEx.create_from_string("^(theme_override_colors/[a-z_]+|color|self_modulate|bg_color|border_color) = Color\\(([^)]+)\\)").search(line)
		if fc != null and _scene_is_interface(text):
			var parts := fc.get_string(2).split(",")
			if parts.size() >= 3:
				var c := Color(float(parts[0]), float(parts[1]), float(parts[2]), float(parts[3]) if parts.size() > 3 else 1.0)
				_colour_rule(path, node, c, "Color(%s)" % fc.get_string(2))
		var tx := RegEx.create_from_string("^(text|tooltip_text|placeholder_text) = \"(.*)\"$").search(line)
		if tx != null and shipped(path):
			check_text(path, node, tx.get_string(2).c_unescape())
		var tv := RegEx.create_from_string("^theme_type_variation = &?\"([^\"]+)\"").search(line)
		if tv != null:
			_variation_rule(path, node, tv.get_string(1))
	for m in RegEx.create_from_string("path=\"([^\"]+\\.(ttf|otf|woff2?|fnt))\"").search_all(text):
		if m.get_string(1).begins_with(Th.FONT_DIR):
			pass_check()
		else:
			fail(path, "ext_resource", "font.face", "uses the font %s" % m.get_string(1))


static func _scene_is_interface(text: String) -> bool:
	for t: String in ["type=\"Label\"", "type=\"Button\"", "type=\"Panel", "type=\"Control\"", "type=\"CanvasLayer\""]:
		if text.contains(t):
			return true
	return false


func _variation_rule(path: String, node: String, v: String) -> void:
	if v == "" or Th.VARIATIONS.has(v):
		pass_check()
	else:
		fail(path, node, "style.variation", "theme type variation %s is not one of the style's" % v)


# --- Static: textures and credits -------------------------------------------------------------

## A texture file imported for 3D must have mipmaps.
func check_texture_import(path: String) -> void:
	var rel := path.trim_prefix(GAME)
	if rel.begins_with("style/") or rel.begins_with("ui/") or rel.begins_with("card/"):
		return
	var cfg := ConfigFile.new()
	if cfg.load(path + ".import") != OK:
		return
	if cfg.get_value("remap", "importer", "") != "texture":
		return
	if bool(cfg.get_value("params", "mipmaps/generate", false)):
		pass_check()
	else:
		fail(path, "import", "tex.mipmaps", "imported without mipmaps (set mipmaps/generate in the import settings)")


func check_credits(path: String) -> void:
	if _credits_text == "":
		_credits_text = FileAccess.get_file_as_string(CREDITS)
	var rel := path.trim_prefix("res://")
	var game_rel := path.trim_prefix(GAME)
	if _credits_text.contains(rel) or _credits_text.contains(game_rel):
		pass_check()
		return
	var dir := game_rel.get_base_dir()
	while dir != "" and dir != ".":
		if _credits_text.contains(dir + "/") or _credits_text.contains("games/unleashed/" + dir + "/"):
			pass_check()
			return
		dir = dir.get_base_dir()
	if _credits_text.contains(path.get_file()):
		pass_check()
		return
	fail(path, "file", "credits.missing", "no line in CREDITS.md names this file or its folder")


# --- Runtime: interface trees -------------------------------------------------------------------

## Walks a live tree. px_per_dp converts screen size to dp; phone turns on the
## 48 dp target rule.
func check_tree(root: Node, file: String, px_per_dp: float = 1.0, phone: bool = false) -> void:
	_walk(root, file, root, px_per_dp, phone)


func _walk(n: Node, file: String, root: Node, px_per_dp: float, phone: bool) -> void:
	if n is CanvasItem and not (n as CanvasItem).is_visible_in_tree():
		return
	if n is Control:
		_check_control(n as Control, file, node_label(root, n), px_per_dp, phone)
	for c in n.get_children(true):
		_walk(c, file, root, px_per_dp, phone)


func _check_control(c: Control, file: String, where: String, px_per_dp: float, phone: bool) -> void:
	var cls := c.get_class()
	if UNCOVERED.has(cls):
		fail(file, where, "control.unstyled", "%s is not drawn by the style; use the style's builders" % cls)
	if c.theme_type_variation != StringName(""):
		_variation_rule(file, where, c.theme_type_variation)
	var shown := ""
	if c is Label:
		shown = (c as Label).text
	elif c is Button:
		shown = (c as Button).text
	elif c is LineEdit:
		shown = (c as LineEdit).placeholder_text
	elif c is RichTextLabel:
		shown = (c as RichTextLabel).get_parsed_text()
	if c is Label or c is Button or c is LineEdit or c is RichTextLabel:
		if shown.strip_edges() != "" or c is Label:
			var font_item := "normal_font" if c is RichTextLabel else "font"
			var size_item := "normal_font_size" if c is RichTextLabel else "font_size"
			var font := c.get_theme_font(font_item)
			if Th.is_style_font(font):
				pass_check()
			else:
				fail(file, where, "font.face", "draws with %s, not a style font" % _font_name(font))
			_size_rule(file, where, c.get_theme_font_size(size_item))
			var colour_item := "default_color" if c is RichTextLabel else "font_color"
			_colour_rule(file, where, c.get_theme_color(colour_item), "font colour")
		if shown.strip_edges() != "":
			check_text(file, where, shown)
	if c is Button:
		var b := c as Button
		if b.icon != null:
			if b.icon.has_meta("style_icon"):
				pass_check()
			else:
				fail(file, where, "icon.set", "button icon %s is not from the set" % b.icon.resource_path)
		for item: String in ["normal", "hover", "pressed", "disabled", "focus"]:
			_stylebox_rule(c, file, where, item)
	elif c is PanelContainer or c is Panel:
		_stylebox_rule(c, file, where, "panel")
	elif c is HSlider or c is VSlider:
		_stylebox_rule(c, file, where, "slider")
	elif c is ProgressBar:
		_stylebox_rule(c, file, where, "background")
		_stylebox_rule(c, file, where, "fill")
	if c is ColorRect:
		_colour_rule(file, where, (c as ColorRect).color, "ColorRect colour")
	if c.has_meta("style_icon") and "colour" in c:
		_icon_colour_rule(file, where, c.get("colour"))
	if c is Button and (c as Button).icon != null:
		_icon_colour_rule(file, where, c.get_theme_color("icon_normal_color"))
	if c is TextureRect:
		_texture_rect_rule(c as TextureRect, file, where, px_per_dp)
	if phone and (c is BaseButton or c is Range and not c is ScrollBar or c is LineEdit) and c.mouse_filter != Control.MOUSE_FILTER_IGNORE:
		var dp := c.get_global_rect().size / maxf(px_per_dp, 0.01)
		if dp.x >= T.TAP_MIN - 0.5 and dp.y >= T.TAP_MIN - 0.5:
			pass_check()
		else:
			fail(file, where, "tap.size", "%s is %d x %d dp; targets must be at least 48 x 48" % [cls, roundi(dp.x), roundi(dp.y)])


## A readable name for a node: its last path parts and what it shows.
static func node_label(root: Node, n: Node) -> String:
	var parts := str(root.get_path_to(n)).split("/")
	var tail := "/".join(parts.slice(maxi(0, parts.size() - 2)))
	var shown := ""
	if n is Label:
		shown = (n as Label).text
	elif n is Button:
		shown = (n as Button).text
		if shown == "" and n.has_meta("style_row_title"):
			shown = str(n.get_meta("style_row_title"))
	if shown != "":
		tail += " \"%s\"" % _short(shown)
	return tail


## Icons are white on dark or near-black on white, nothing else.
func _icon_colour_rule(file: String, where: String, colour: Color) -> void:
	var t := T.token_of(colour)
	if t in ["white", "near_black", "transparent"]:
		pass_check()
	else:
		fail(file, where, "icon.set", "icon tinted %s; icons are white on dark or near-black on white" % (t if t != "" else "#" + colour.to_html()))


static func _font_name(font: Font) -> String:
	if font == null:
		return "no font"
	if font.resource_path != "":
		return font.resource_path.get_file()
	if font == ThemeDB.fallback_font:
		return "the engine's default font"
	return font.get_font_name() if font.get_font_name() != "" else font.get_class()


func _stylebox_rule(c: Control, file: String, where: String, item: String) -> void:
	if not c.has_theme_stylebox(item):
		return
	var box := c.get_theme_stylebox(item)
	var default_theme := ThemeDB.get_default_theme()
	var cls := c.get_class()
	if default_theme.has_stylebox(item, cls) and box == default_theme.get_stylebox(item, cls) and not box is StyleBoxEmpty:
		fail(file, where, "control.unstyled", "%s '%s' is the engine's default look" % [cls, item])
		return
	if box is StyleBoxFlat:
		var f := box as StyleBoxFlat
		if f.draw_center:
			_colour_rule(file, where, f.bg_color, "%s %s fill" % [cls, item])
		if f.border_width_left + f.border_width_top + f.border_width_right + f.border_width_bottom > 0:
			_colour_rule(file, where, f.border_color, "%s %s border" % [cls, item])
	else:
		pass_check()


func _texture_rect_rule(r: TextureRect, file: String, where: String, px_per_dp: float) -> void:
	var tex := r.texture
	if tex == null or tex is GradientTexture2D or tex is GradientTexture1D or tex is ViewportTexture:
		return
	var ts := tex.get_size()
	var rs := r.size
	if ts.x <= 0 or ts.y <= 0 or rs.x <= 0 or rs.y <= 0:
		return
	if r.stretch_mode == TextureRect.STRETCH_SCALE:
		var ratio := (ts.x / ts.y) / (rs.x / rs.y)
		if absf(ratio - 1.0) > 0.02:
			fail(file, where, "image.stretch", "a %dx%d picture drawn into %dx%d (aspect off by %d%%)" % [ts.x, ts.y, rs.x, rs.y, roundi(absf(ratio - 1.0) * 100)])
		else:
			pass_check()
	# Small square pictures in the interface are icons: they must come from the set.
	var dp := rs / maxf(px_per_dp, 0.01)
	if dp.x <= 64 and dp.y <= 64 and absf(ts.x - ts.y) < 1.0 and ts.x <= 256:
		if tex.has_meta("style_icon") or tex.resource_path.begins_with(GAME + "style/"):
			pass_check()
		else:
			fail(file, where, "icon.set", "picture %s looks like an icon but is not from the set" % tex.resource_path)


# --- Runtime: 3D materials ------------------------------------------------------------------------

func check_materials(root: Node, file: String) -> void:
	for m in root.find_children("*", "GeometryInstance3D", true, false):
		var g := m as GeometryInstance3D
		var mats := []
		if g.material_override != null:
			mats.append(g.material_override)
		if g is MeshInstance3D:
			var mi := g as MeshInstance3D
			if mi.mesh != null:
				for s in mi.mesh.get_surface_count():
					var mat := mi.get_active_material(s)
					if mat != null:
						mats.append(mat)
		for mat: Material in mats:
			_material_rule(mat, file, str(root.get_path_to(g)))


func _material_rule(mat: Material, file: String, where: String) -> void:
	if mat is BaseMaterial3D:
		var bm := mat as BaseMaterial3D
		var any := false
		for p in BaseMaterial3D.TEXTURE_MAX:
			var tex := bm.get_texture(p)
			if tex != null:
				any = true
				_texture_mip_rule(tex, file, where)
		if any:
			var f := bm.texture_filter
			if f in [BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC, BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS_ANISOTROPIC, BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS]:
				pass_check()
			else:
				fail(file, where, "tex.mipmaps", "material %s filters without mipmaps (filter %d)" % [mat.resource_path.get_file(), f])
	elif mat is ShaderMaterial:
		var sm := mat as ShaderMaterial
		if sm.shader == null:
			return
		for u: Dictionary in sm.shader.get_shader_uniform_list():
			var v: Variant = sm.get_shader_parameter(u["name"])
			if v is Texture2D:
				_texture_mip_rule(v, file, where)
	if mat != null and mat.next_pass != null:
		_material_rule(mat.next_pass, file, where)


func _texture_mip_rule(tex: Texture2D, file: String, where: String) -> void:
	if tex is ViewportTexture or tex is NoiseTexture2D or tex is GradientTexture2D:
		return
	var key := tex.resource_path if tex.resource_path != "" else str(tex.get_rid().get_id())
	if _seen_textures.has(key):
		return
	_seen_textures[key] = true
	var img := tex.get_image()
	if img == null:
		return
	if img.has_mipmaps():
		pass_check()
	else:
		fail(file, where, "tex.mipmaps", "texture %s (%dx%d) on a 3D material has no mipmaps" % [key.get_file() if tex.resource_path != "" else "embedded", img.get_width(), img.get_height()])


# --- Output -----------------------------------------------------------------------------------------

static func line_of(p: Dictionary) -> String:
	return "%s | %s | %s | %s" % [p["file"].trim_prefix(GAME), p["node"], p["rule"], p["detail"]]
