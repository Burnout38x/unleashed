extends RefCounted
## Unleashed design tokens (DESIGN.md section 7A): the only colours, type
## sizes, spaces, radii and motion values an interface may use. Units are
## density independent pixels (dp); a screen scales its root so 1 unit = 1 dp.
##
## Every screen reads these by path:
##   const T := preload("res://games/unleashed/style/tokens.gd")
## Nothing here is a class_name or an autoload (pack contract).

# --- Colour -----------------------------------------------------------------
# Interface colour is white, near-black, ember, teal and the five level
# colours. Surfaces are fixed steps from near-black towards white (still
# "near-black"); text tiers are white at fixed alphas. Nothing else.

const NEAR_BLACK := Color("#0b0d11")
const SURFACE_1 := Color("#14171d")   ## panels, cards, rows
const SURFACE_2 := Color("#1d2129")   ## hover, raised
const SURFACE_3 := Color("#2a2f39")   ## pressed, tracks of sliders and bars
const WHITE := Color("#f4f2ed")
const EMBER := Color("#ff6b1a")       ## drift Charge, primary action, warning
const TEAL := Color("#1fe0cf")        ## boost, ion, success, live state

## Text tiers: white at fixed alphas over near-black surfaces.
const TEXT := WHITE
const TEXT_2 := Color(WHITE, 0.70)    ## secondary lines
const TEXT_3 := Color(WHITE, 0.46)    ## disabled and decorative only
const LINE := Color(WHITE, 0.12)      ## hairlines and panel borders
const LINE_STRONG := Color(WHITE, 0.28)
const SCRIM := Color(NEAR_BLACK, 0.78)

## In race displays (ui/hud/glass.gd): the glass tint for each "Display
## opacity" choice (Light, Standard, Solid), never above 45% but for Solid;
## the faint ground behind bare text (standings); the hairline light edge; the
## halo every display glyph carries (a tight outline and a soft shadow), which
## keeps white text readable over a white wall or a low sun.
const HUD_GLASS_LIGHT := Color(NEAR_BLACK, 0.26)
const HUD_GLASS := Color(NEAR_BLACK, 0.40)
const HUD_GLASS_SOLID := Color(NEAR_BLACK, 0.9)
const HUD_FAINT := Color(NEAR_BLACK, 0.30)
const HUD_EDGE := Color(WHITE, 0.30)
const HUD_SHEEN := Color(WHITE, 0.07)
const HUD_HALO := Color(NEAR_BLACK, 0.85)
const HUD_SHADOW := Color(NEAR_BLACK, 0.42)
## Halo sizes in dp: the outline round each glyph, the shadow's spread and drop.
const HUD_HALO_DP := 5
const HUD_SHADOW_DP := 9
const HUD_SHADOW_DROP := 1
## Display opacity choices, in order.
const HUD_OPACITY := {"light": HUD_GLASS_LIGHT, "standard": HUD_GLASS, "solid": HUD_GLASS_SOLID}

## Rating verdicts (DESIGN.md 4D): your car against the race. Apart from the brand ember and teal (a yellow
## green, a true amber, a cool red) and always with words and a symbol. Green and red differ in brightness
## (about 2 to 1), so a player who cannot tell red from green still sees which is darker.
const RATING_GREEN := Color("#8be04e")
const RATING_AMBER := Color("#ffc233")
const RATING_RED := Color("#ff4455")

## Level colours (DESIGN.md 4A): only on badges, cards and the garage light.
const LEVEL_COMMON := Color("#8c9aae")     ## slate
const LEVEL_RARE := Color("#4a78ff")       ## cobalt
const LEVEL_EPIC := Color("#9d6bff")       ## violet
const LEVEL_LEGENDARY := Color("#f4be4f")  ## gold
const LEVEL_ODYSSEY := WHITE               ## white, shifted through ember and teal
const LEVELS := ["common", "rare", "epic", "legendary", "odyssey"]
const LEVEL_NAMES := {"common": "Common", "rare": "Rare", "epic": "Epic", "legendary": "Legendary", "odyssey": "Odyssey"}

## Every named colour, for the checker and the showcase.
const COLOURS := {
	"near_black": NEAR_BLACK, "surface_1": SURFACE_1, "surface_2": SURFACE_2, "surface_3": SURFACE_3,
	"white": WHITE, "ember": EMBER, "teal": TEAL,
	"level_common": LEVEL_COMMON, "level_rare": LEVEL_RARE, "level_epic": LEVEL_EPIC,
	"level_legendary": LEVEL_LEGENDARY,
	"rating_green": RATING_GREEN, "rating_amber": RATING_AMBER, "rating_red": RATING_RED,
}

## Contrast pairs the system relies on: [ink, ground, use, minimum ratio].
## 4.5 for text, 3.0 for large text, icons and focus rings (WCAG 2.2 AA).
const CONTRAST_PAIRS := [
	["white", "near_black", "text", 4.5],
	["white", "surface_1", "text", 4.5],
	["white", "surface_2", "text", 4.5],
	["white", "surface_3", "text", 4.5],
	["text_2", "near_black", "text", 4.5],
	["text_2", "surface_1", "text", 4.5],
	["text_2", "surface_2", "text", 4.5],
	["ember", "near_black", "text", 4.5],
	["ember", "surface_1", "text", 4.5],
	["teal", "surface_1", "text", 4.5],
	["near_black", "ember", "text", 4.5],
	["near_black", "teal", "text", 4.5],
	["near_black", "white", "text", 4.5],
	["near_black", "level_common", "text", 4.5],
	["near_black", "level_rare", "text", 4.5],
	["near_black", "level_epic", "text", 4.5],
	["near_black", "level_legendary", "text", 4.5],
	["rating_green", "surface_1", "text", 4.5],
	["rating_amber", "surface_1", "text", 4.5],
	["rating_red", "surface_1", "text", 4.5],
	["rating_green", "surface_2", "text", 4.5],
	["rating_amber", "surface_2", "text", 4.5],
	["rating_red", "surface_2", "text", 4.5],
	["level_rare", "surface_1", "graphic", 3.0],
	["level_epic", "surface_1", "graphic", 3.0],
	["line_strong", "surface_1", "graphic", 1.4],
	["white", "surface_2", "focus", 3.0],
	["white", "ember", "focus", 2.0],
	# Pairs that must never carry text (kept here so the showcase and the gate prove why).
	["white", "ember", "avoid", 4.5],
	["white", "teal", "avoid", 4.5],
	["white", "level_rare", "avoid", 4.5],
]

# --- Type -------------------------------------------------------------------
# Two faces (Barlow Condensed for display, Inter for text), six sizes, two
# weights per face. Display roles are set in capitals by the style, never in
# the string itself.

const SIZES := [12, 14, 17, 22, 30, 44]
const DISPLAY_WEIGHTS := [600, 700]
const TEXT_WEIGHTS := [400, 600]

## role: [size, face ("display" or "text"), weight, uppercase, letter spacing dp]
const TYPE := {
	"display": [44, "display", 700, true, 1],
	"headline": [30, "display", 700, true, 1],
	"title": [22, "display", 600, true, 1],
	## A list row's name on a short screen (a phone held sideways): the title face, one step down.
	"title_small": [17, "display", 600, true, 1],
	"body": [17, "text", 400, false, 0],
	"body_strong": [17, "text", 600, false, 0],
	"label": [14, "text", 400, false, 0],
	"label_strong": [14, "text", 600, false, 0],
	"caption": [12, "text", 400, false, 0],
	"overline": [12, "text", 600, true, 2],
}

# --- Space, size and shape ----------------------------------------------------

## The 8 point grid, with 4 for fine adjustment.
const SPACE := [4, 8, 12, 16, 24, 32, 40, 48, 64, 80, 96]
const S1 := 4
const S2 := 8
const S3 := 12
const S4 := 16
const S6 := 24
const S8 := 32
const S10 := 40
const S12 := 48
const S16 := 64
const S20 := 80

## Safe-area margins.
const SAFE_PHONE := 24
const SAFE_DESKTOP := 48
## Under this width (dp) a screen uses its phone layout.
const PHONE_WIDTH := 760
## Under this height (dp) a screen is short (a phone held sideways): rows, headers
## and icons are drawn a step smaller so more of the list shows, tap areas stay 48.
const SHORT_HEIGHT := 480
## Icons on a short screen: drawn smaller, inside the same 48 dp tap areas.
const ICON_SMALL := 20

## One radius for panels, one for pills.
const RADIUS := 8
const RADIUS_PILL := 999
const RADII := [0, RADIUS, RADIUS_PILL]

## Hit targets and control heights.
const TAP_MIN := 48
const CONTROL_H := 48
const CONTROL_H_LARGE := 56
const ICON := 24
const ICON_STROKE := 2
const BORDER := 1
const FOCUS_WIDTH := 2
const FOCUS_GAP := 3

# --- Motion -----------------------------------------------------------------
# One easing family: cubic, fast out and slow in (Tween.TRANS_CUBIC). Enter
# with EASE_OUT, leave with EASE_IN, move with EASE_IN_OUT.

const EASE_TRANS := Tween.TRANS_CUBIC
const FEEDBACK := 0.05    ## press feedback must start within this (s)
const FAST := 0.12        ## hover, press and focus changes
const BASE := 0.20        ## controls changing state
const SCREEN := 0.24      ## screen and dialog transitions
const SLOW := 0.28        ## the longest any menu transition may run
const TOAST_HOLD := 3.0
const PRESS_SCALE := 0.97
const MOTION := {"feedback": FEEDBACK, "fast": FAST, "base": BASE, "screen": SCREEN, "slow": SLOW}


# --- Helpers ------------------------------------------------------------------

## A named colour, including the text tiers.
static func colour(name: String) -> Color:
	match name:
		"text_2":
			return TEXT_2
		"text_3":
			return TEXT_3
		"line":
			return LINE
		"line_strong":
			return LINE_STRONG
	assert(COLOURS.has(name), "colour not in the tokens: " + name)
	return COLOURS.get(name, WHITE)


static func level_colour(level: String) -> Color:
	match level:
		"rare":
			return LEVEL_RARE
		"epic":
			return LEVEL_EPIC
		"legendary":
			return LEVEL_LEGENDARY
		"odyssey":
			return LEVEL_ODYSSEY
	return LEVEL_COMMON


## Relative luminance (WCAG 2.2) of an opaque colour.
static func luminance(c: Color) -> float:
	var ch := [c.r, c.g, c.b]
	for i in 3:
		var v: float = ch[i]
		ch[i] = v / 12.92 if v <= 0.04045 else pow((v + 0.055) / 1.055, 2.4)
	return 0.2126 * ch[0] + 0.7152 * ch[1] + 0.0722 * ch[2]


## Contrast ratio of ink over ground; a see-through ink is blended first.
static func contrast(ink: Color, ground: Color) -> float:
	var solid := Color(ground.r + (ink.r - ground.r) * ink.a, ground.g + (ink.g - ground.g) * ink.a,
		ground.b + (ink.b - ground.b) * ink.a, 1.0)
	var a := luminance(solid)
	var b := luminance(ground)
	return (maxf(a, b) + 0.05) / (minf(a, b) + 0.05)


## The token a colour belongs to (any alpha), or "" when it is not one.
## Fully transparent colours count as tokens (nothing is drawn).
static func token_of(c: Color, tolerance: float = 2.5 / 255.0) -> String:
	if c.a <= 0.001:
		return "transparent"
	for key: String in COLOURS:
		var t: Color = COLOURS[key]
		if absf(t.r - c.r) <= tolerance and absf(t.g - c.g) <= tolerance and absf(t.b - c.b) <= tolerance:
			return key
	return ""


static func is_type_size(size: int) -> bool:
	return SIZES.has(size)
