extends RefCounted
## Unleashed icon set (DESIGN.md section 7A): drawn for the game on a 24 point
## grid with 2 point strokes, square ends and mitred corners. White on dark or
## dark on white only (tint the white texture). No icon packs, no emoji, no
## font glyphs standing in for icons.
##
## Each icon is SVG markup inside a 24 x 24 box, rasterised by the engine at
## the exact pixel size asked for, so it stays sharp at every scale:
##   const Icons := preload("res://games/unleashed/style/icons.gd")
##   var tex := Icons.texture("back", 48)        # 48 px, white
## Screens normally use Style.icon("back") or a builder's icon argument.

const GRID := 24
const STROKE := 2.0
## Live area inside the 24 grid: shapes stay within 2..22.
const LIVE_MIN := 2.0
const LIVE_MAX := 22.0

## A dot is a 2 x 2 filled square, the same weight as a stroke end.

## name: [group, SVG markup on the 24 grid]
const SET := {
	# Navigation
	"back": ["navigation", '<path d="M19.5 12H5M11 5.5L4.5 12L11 18.5"/>'],
	"forward": ["navigation", '<path d="M4.5 12H19M13 5.5L19.5 12L13 18.5"/>'],
	"chevron_left": ["navigation", '<path d="M15 5L8 12L15 19"/>'],
	"chevron_right": ["navigation", '<path d="M9 5L16 12L9 19"/>'],
	"chevron_up": ["navigation", '<path d="M5 15L12 8L19 15"/>'],
	"chevron_down": ["navigation", '<path d="M5 9L12 16L19 9"/>'],
	"close": ["navigation", '<path d="M6 6L18 18M18 6L6 18"/>'],
	"menu": ["navigation", '<path d="M4 6.5H20M4 12H20M4 17.5H20"/>'],
	"home": ["navigation", '<path d="M3.5 10.5L12 4L20.5 10.5"/><path d="M6 9V20H18V9"/><path d="M10 20V14.5H14V20"/>'],
	"exit": ["navigation", '<path d="M13 4H5V20H13"/><path d="M9.5 12H20M16 8L20 12L16 16"/>'],
	# Menu map
	"career": ["menu", '<path d="M5.5 21V3.5"/><path d="M5.5 4.5H18L15 9L18 13.5H5.5"/>'],
	"story": ["menu", '<path d="M12 6.5C10 5 7 4.5 3.5 5V19C7 18.5 10 19 12 20.5C14 19 17 18.5 20.5 19V5C17 4.5 14 5 12 6.5Z"/><path d="M12 6.5V20"/>'],
	"versus": ["menu", '<path d="M3.5 8H17.5M14 4.5L17.5 8L14 11.5"/><path d="M20.5 16H6.5M10 12.5L6.5 16L10 19.5"/>'],
	"local": ["menu", '<circle cx="9" cy="8" r="3.5"/><path d="M3 20C3 16.5 5.7 14 9 14C12.3 14 15 16.5 15 20"/><path d="M15.5 4.8C16.9 5.4 17.8 6.6 17.8 8C17.8 9.4 16.9 10.6 15.5 11.2"/><path d="M17.5 14.3C19.6 15.2 21 17.3 21 20"/>'],
	"online": ["menu", '<circle cx="12" cy="12" r="9"/><path d="M3 12H21"/><path d="M12 3C14.5 5.5 15.8 8.6 15.8 12C15.8 15.4 14.5 18.5 12 21C9.5 18.5 8.2 15.4 8.2 12C8.2 8.6 9.5 5.5 12 3Z"/>'],
	"odyssey": ["menu", '<path d="M12 2.5L14.4 9.6L21.5 12L14.4 14.4L12 21.5L9.6 14.4L2.5 12L9.6 9.6Z"/>'],
	"garage": ["menu", '<path d="M2.5 16.5H21.5V12.5L18.5 11L15 6.5H8.5L5 11L2.5 12Z"/><circle cx="7" cy="16.5" r="2.5"/><circle cx="17" cy="16.5" r="2.5"/>'],
	"shop": ["menu", '<path d="M5 8H19L18 21H6Z"/><path d="M9 8V6.5C9 4.8 10.3 3.5 12 3.5C13.7 3.5 15 4.8 15 6.5V8"/>'],
	"settings": ["menu", '<path d="M3.5 7H12.5M17.5 7H20.5M3.5 17H6.5M11.5 17H20.5"/><circle cx="15" cy="7" r="2.5"/><circle cx="9" cy="17" r="2.5"/>'],
	"about": ["menu", '<circle cx="12" cy="12" r="9"/><path d="M12 11V17"/>' + '<rect x="11" y="6.5" width="2" height="2" fill="#ffffff" stroke="none"/>'],
	"calendar": ["menu", '<path d="M3.5 5.5H20.5V20.5H3.5Z"/><path d="M3.5 10H20.5"/><path d="M8 3V7M16 3V7"/>'],
	"profile": ["menu", '<circle cx="12" cy="8" r="4"/><path d="M4 21C4 16.6 7.6 13.5 12 13.5C16.4 13.5 20 16.6 20 21"/>'],
	# Race
	"play": ["race", '<path d="M7 4.5V19.5L19 12Z"/>'],
	"pause": ["race", '<path d="M8 5V19M16 5V19"/>'],
	"restart": ["race", '<path d="M19 12C19 15.9 15.9 19 12 19C8.1 19 5 15.9 5 12C5 8.1 8.1 5 12 5C14 5 15.7 5.8 17 7"/><path d="M17.5 3V7.5H13"/>'],
	"timer": ["race", '<circle cx="12" cy="13.5" r="7.5"/><path d="M12 13.5V9.5M10 3H14M12 3V6"/><path d="M18.5 7L20 5.5"/>'],
	"lap": ["race", '<path d="M7.5 6.5H16.5C19.5 6.5 22 9 22 12C22 15 19.5 17.5 16.5 17.5H7.5C4.5 17.5 2 15 2 12C2 9 4.5 6.5 7.5 6.5Z"/><path d="M12 3.5V9.5"/>'],
	"position": ["race", '<path d="M2.5 20.5H21.5"/><path d="M4 20.5V14H9V20.5"/><path d="M9 20.5V8.5H15V20.5"/><path d="M15 20.5V12H20V20.5"/>'],
	"trophy": ["race", '<path d="M7 3.5H17V9C17 11.8 14.8 14 12 14C9.2 14 7 11.8 7 9Z"/><path d="M7 5.5H3.5V7C3.5 9 5 10.6 7 10.8M17 5.5H20.5V7C20.5 9 19 10.6 17 10.8"/><path d="M12 14V18M8 20.5H16"/>'],
	"target": ["race", '<circle cx="12" cy="12" r="7.5"/><path d="M12 2V6.5M12 17.5V22M2 12H6.5M17.5 12H22"/>'],
	"flag_finish": ["race", '<path d="M5.5 21V3.5"/><path d="M5.5 4H19.5V14H5.5"/><path d="M5.5 9H19.5M10 4V14M15 4V14"/>'],
	"star": ["race", '<path d="M12 3L14.7 8.6L20.8 9.4L16.4 13.6L17.4 19.7L12 16.8L6.6 19.7L7.6 13.6L3.2 9.4L9.3 8.6Z"/>'],
	# Car and power
	"wheel": ["car", '<circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="3"/><path d="M12 3V9M12 15V21M3 12H9M15 12H21"/>'],
	"hover": ["car", '<path d="M2.5 14H21.5V11.5L18.5 10L15 5.5H8.5L5 10L2.5 11Z"/><path d="M4 17.5H10M14 17.5H20"/><path d="M5.5 20.5H8.5M15.5 20.5H18.5"/>'],
	"boost": ["car", '<path d="M4.5 5L11.5 12L4.5 19M12.5 5L19.5 12L12.5 19"/>'],
	"charge": ["car", '<path d="M2.5 7.5H19.5V16.5H2.5Z"/><path d="M21.5 10.5V13.5"/><path d="M8.2 7.5V16.5M13.8 7.5V16.5"/>'],
	"skill": ["car", '<path d="M13.5 2.5L5 13.5H11L10 21.5L19 10H13Z"/>'],
	"unleash": ["car", '<path d="M12 2.5V7M12 17V21.5M2.5 12H7M17 12H21.5"/><path d="M5.3 5.3L8.5 8.5M15.5 15.5L18.7 18.7M18.7 5.3L15.5 8.5M8.5 15.5L5.3 18.7"/>'],
	"gadget": ["car", '<path d="M12 2.8L20 7.4V16.6L12 21.2L4 16.6V7.4Z"/><path d="M12 8.5V15.5M8.5 12H15.5"/>'],
	"tune": ["car", '<path d="M6 3.5V20.5M12 3.5V20.5M18 3.5V20.5"/><path d="M3.5 15H8.5M9.5 8H14.5M15.5 13H20.5"/>'],
	"level": ["car", '<path d="M4 15L12 8L20 15"/><path d="M4 20L12 13L20 20"/><path d="M8 7L12 3.5L16 7"/>'],
	# Settings
	"display": ["settings", '<path d="M3 4.5H21V16.5H3Z"/><path d="M8 20.5H16M12 16.5V20.5"/>'],
	"sound": ["settings", '<path d="M3.5 9H7.5L12.5 5V19L7.5 15H3.5Z"/><path d="M16 9C16.9 9.8 17.4 10.9 17.4 12C17.4 13.1 16.9 14.2 16 15"/><path d="M18.5 6.5C20 7.9 20.9 9.9 20.9 12C20.9 14.1 20 16.1 18.5 17.5"/>'],
	"mute": ["settings", '<path d="M3.5 9H7.5L12.5 5V19L7.5 15H3.5Z"/><path d="M16 9.5L21 14.5M21 9.5L16 14.5"/>'],
	"vibration": ["settings", '<path d="M8 3.5H16V20.5H8Z"/><path d="M4.5 8V16M19.5 8V16"/>'],
	"gamepad": ["settings", '<path d="M7.5 7H16.5C19.3 7 21.5 9.2 21.5 12V15.5C21.5 16.9 20.4 18 19 18C18.2 18 17.5 17.6 17 17L15.5 15H8.5L7 17C6.5 17.6 5.8 18 5 18C3.6 18 2.5 16.9 2.5 15.5V12C2.5 9.2 4.7 7 7.5 7Z"/><path d="M7.5 10V14M5.5 12H9.5"/>' + '<rect x="14" y="9.5" width="2" height="2" fill="#ffffff" stroke="none"/><rect x="16.5" y="12" width="2" height="2" fill="#ffffff" stroke="none"/>'],
	"keyboard": ["settings", '<path d="M2.5 6H21.5V18H2.5Z"/><path d="M7 14.5H17"/>' + '<rect x="5.5" y="9" width="2" height="2" fill="#ffffff" stroke="none"/><rect x="9.5" y="9" width="2" height="2" fill="#ffffff" stroke="none"/><rect x="13.5" y="9" width="2" height="2" fill="#ffffff" stroke="none"/><rect x="17" y="9" width="2" height="2" fill="#ffffff" stroke="none"/>'],
	"touch": ["settings", '<circle cx="12" cy="13" r="3"/><path d="M5 13C5 9.1 8.1 6 12 6C15.9 6 19 9.1 19 13"/><path d="M2 13C2 7.5 6.5 3 12 3C17.5 3 22 7.5 22 13"/>'],
	"accessibility": ["settings", '<circle cx="12" cy="4.8" r="1.8"/><path d="M4.5 8.5L12 10L19.5 8.5"/><path d="M12 10V14.5"/><path d="M8.5 21L12 14.5L15.5 21"/>'],
	"packs": ["settings", '<path d="M3.5 7.5L12 3L20.5 7.5V16.5L12 21L3.5 16.5Z"/><path d="M3.5 7.5L12 12L20.5 7.5M12 12V21"/>'],
	"download": ["settings", '<path d="M12 3.5V15M6.5 9.5L12 15L17.5 9.5"/><path d="M4 20.5H20"/>'],
	"sun": ["settings", '<circle cx="12" cy="12" r="4"/><path d="M12 2V4.5M12 19.5V22M2 12H4.5M19.5 12H22M4.9 4.9L6.6 6.6M17.4 17.4L19.1 19.1M19.1 4.9L17.4 6.6M6.6 17.4L4.9 19.1"/>'],
	"moon": ["settings", '<path d="M20 14.5C18.9 18.3 15.4 21 11.5 21C6.8 21 3 17.2 3 12.5C3 8.6 5.7 5.1 9.5 4C9.2 4.9 9 5.9 9 7C9 11.4 12.6 15 17 15C18.1 15 19.1 14.8 20 14.5Z"/>'],
	# Economy and status
	"coin": ["status", '<circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="4.5"/>'],
	"ember": ["status", '<path d="M12 21C8.1 21 5.5 18.4 5.5 14.8C5.5 10.8 9.1 8.8 10 4.5C12 6.1 13 7.9 13 9.8C14 9.2 14.8 8.2 15.2 7C17.2 9 18.5 11.4 18.5 14.6C18.5 18.3 15.9 21 12 21Z"/>'],
	"lock": ["status", '<path d="M5 11H19V21H5Z"/><path d="M8 11V8C8 5.8 9.8 4 12 4C14.2 4 16 5.8 16 8V11"/>'],
	"unlock": ["status", '<path d="M5 11H19V21H5Z"/><path d="M8 11V8C8 5.8 9.8 4 12 4C13.6 4 15 4.9 15.6 6.3"/>'],
	"check": ["status", '<path d="M4.5 12.5L9.5 17.5L19.5 7"/>'],
	"plus": ["status", '<path d="M12 5V19M5 12H19"/>'],
	"minus": ["status", '<path d="M5 12H19"/>'],
	"warning": ["status", '<path d="M12 3.5L21.5 20H2.5Z"/><path d="M12 9.5V14"/>' + '<rect x="11" y="16" width="2" height="2" fill="#ffffff" stroke="none"/>'],
	"search": ["status", '<circle cx="10.5" cy="10.5" r="6.5"/><path d="M15.5 15.5L20.5 20.5"/>'],
	"camera": ["status", '<path d="M3 7.5H7L9 4.5H15L17 7.5H21V19.5H3Z"/><circle cx="12" cy="13" r="3.5"/>'],
}

static var _cache := {}


static func names() -> Array:
	return SET.keys()


static func has(name: String) -> bool:
	return SET.has(name)


static func group_of(name: String) -> String:
	return SET[name][0] if SET.has(name) else ""


## The full SVG document of an icon, white strokes on transparent.
static func svg(name: String) -> String:
	var body: String = SET[name][1] if SET.has(name) else SET["warning"][1]
	return ('<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" '
		+ 'stroke="#ffffff" stroke-width="2" stroke-linecap="square" stroke-linejoin="miter" stroke-miterlimit="4">'
		+ body + '</svg>')


## A white texture of the icon, pixels wide and high (mipmapped, so it stays
## smooth if drawn a little smaller). Tint with modulate or an icon colour.
static func texture(name: String, pixels: int = 96) -> Texture2D:
	pixels = clampi(pixels, 8, 512)
	var key := "%s@%d" % [name, pixels]
	if _cache.has(key):
		return _cache[key]
	var image := Image.new()
	var err := image.load_svg_from_string(svg(name), float(pixels) / GRID)
	if err != OK or image.is_empty():
		image = Image.create(pixels, pixels, false, Image.FORMAT_RGBA8)
	image.generate_mipmaps()
	var tex := ImageTexture.create_from_image(image)
	tex.set_meta("style_icon", name)
	_cache[key] = tex
	return tex
