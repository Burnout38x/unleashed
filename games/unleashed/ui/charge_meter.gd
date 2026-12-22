extends Control
## The Charge meter: three slim segments of light under the speed, no plate
## (DESIGN.md sections 7 and 7A: Charge glows ember, boost burns teal, Unleash
## is white). Self contained: listens to the event bus for one car's id, and
## when bound to that car with bind(car) also shows part-filled segments.
##
## Segments fill smoothly; when the third fills they pulse once and keep a soft
## ember glow while Unleash is ready. Words show under the segments only when
## they say something (Unleash ready, Unleashed, Boost); the idle meter is the
## segments alone. Reduce motion: no pulse and no shimmer, the glow holds still.
##
## Sized by its owner in layout units (the race display's dp): set_width(w)
## lays the segments across that width; the height follows. Colours are tokens
## only; the words are the game's text face with tabular figures and the
## display halo (ui/hud/glass.gd), in sentence case, never under 12 dp.
##
## Read by tests: shown_cells, state ("idle", "boost", "ready", "unleash"),
## flash (seconds left of the segment-filled flash), shown_fill (the drawn fill).

const Events := preload("res://games/unleashed/core/events.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const Th := preload("res://games/unleashed/style/theme.gd")
const Style := preload("res://games/unleashed/style/style.gd")
const Glass := preload("res://games/unleashed/ui/hud/glass.gd")

const CELLS := 3
## Width limits (layout units) and the segment row's height.
const MIN_WIDTH := 96.0
const MAX_WIDTH := 200.0
const CELL_H := 6.0
const CELL_GAP := 4.0
## Room kept round the segments for the glow.
const PAD := 3.0
## Height of the words line under the segments.
const WORDS_H := 16.0
## Seconds a newly filled segment flashes white.
const FLASH_TIME := 0.35
## The ready pulse: one swell, this long.
const PULSE_TIME := 0.6
## How fast the drawn fill catches up with the real one (per second).
const FILL_RATE := 4.0
## Words under the meter.
const READY_TEXT := "Unleash ready: boost and drift"
## The same, when the meter is narrow.
const READY_SHORT := "Unleash ready"
const UNLEASH_TEXT := "Unleashed"
const IDLE_TEXT := ""

## Which car this meter shows.
@export var car_id := "player"
var shown_cells := 0.0
var shown_fill := 0.0
var state := "idle"
var flash := 0.0

var _car: Node = null
var _bus: Object = null
var _time := 0.0
var _pulse := 0.0
var _was_ready := false
var _label: Label
var _width := 160.0
var _words := true
var _calm := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label = Style.number(IDLE_TEXT, "caption", T.TEXT_2)
	_label.name = "Words"
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.clip_text = true
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	Glass.halo(_label)
	add_child(_label)
	set_width(_width)
	_calm = Glass.reduce_motion()
	_listen()


## The height the meter takes (with or without its words line).
static func height_for(words: bool = true) -> float:
	return PAD * 2.0 + CELL_H + (WORDS_H if words else 0.0)


## The smallest views keep the segments alone (their glow still says ready).
func set_words(on: bool) -> void:
	_words = on
	if _label != null:
		_label.visible = on
	set_width(_width)


## Lays the meter out across w layout units (kept between MIN_WIDTH and MAX_WIDTH).
func set_width(w: float) -> void:
	_width = clampf(w, MIN_WIDTH, MAX_WIDTH)
	custom_minimum_size = Vector2(_width, height_for(_words))
	size = custom_minimum_size
	if _label != null:
		_label.position = Vector2(0.0, PAD * 2.0 + CELL_H - 1.0)
		_label.size = Vector2(_width, WORDS_H)
	queue_redraw()


## Shows this car's part-filled segments every frame (any node with `charge`).
func bind(car: Node) -> void:
	_car = car
	var id: Variant = car.get("car_id")
	if id != null:
		car_id = str(id)


func _process(delta: float) -> void:
	_listen()
	_time += delta
	flash = maxf(0.0, flash - delta)
	_pulse = maxf(0.0, _pulse - delta)
	if _car != null and is_instance_valid(_car):
		shown_cells = float(_car.get("charge"))
	if state != "unleash" and state != "boost":
		state = "ready" if shown_cells >= CELLS - 0.001 else "idle"
	# Smooth fill: the drawn level eases towards the real one (instant with reduce motion).
	shown_fill = shown_cells if _calm or delta <= 0.0 else move_toward(shown_fill, shown_cells, maxf(absf(shown_cells - shown_fill), 0.25) * FILL_RATE * delta)
	var ready := state == "ready"
	if ready and not _was_ready and not _calm:
		_pulse = PULSE_TIME
	_was_ready = ready
	var words := IDLE_TEXT
	var ink := T.TEXT_2
	match state:
		"ready":
			words = READY_TEXT if _width >= 190.0 else READY_SHORT
			ink = T.WHITE
		"unleash":
			words = UNLEASH_TEXT
			ink = T.WHITE
		"boost":
			words = "Boost"
			ink = T.TEAL
	if _label.text != words:
		_label.text = words
	_label.add_theme_color_override("font_color", ink)
	queue_redraw()


func _draw() -> void:
	var cell_w := (_width - CELL_GAP * (CELLS - 1)) / CELLS
	var glow_on := state == "ready" or state == "unleash"
	for i in CELLS:
		var rect := Rect2(Vector2(i * (cell_w + CELL_GAP), PAD), Vector2(cell_w, CELL_H))
		# The empty track: dark glass with a hairline edge, readable on white and on black.
		draw_style_box(Th.flat(Color(T.NEAR_BLACK, 0.55), 3, Color(T.WHITE, 0.22), 1), rect)
		var part := clampf(shown_fill - i, 0.0, 1.0)
		if part > 0.0:
			var col := _fill_colour(i, part)
			if glow_on:
				# A soft glow: the pulse swells it once, then it holds.
				var swell := 1.0 + 1.5 * (_pulse / PULSE_TIME)
				for k in 3:
					var spread := (k + 1) * 1.0 * swell
					draw_style_box(Th.flat(Color(col, 0.16 - k * 0.045), 5), rect.grow(spread))
			var fill := Rect2(rect.position, Vector2(maxf(rect.size.x * part, 3.0), rect.size.y))
			draw_style_box(Th.flat(col, 3), fill)


func _fill_colour(i: int, part: float) -> Color:
	match state:
		"unleash":
			return T.WHITE if _calm else Color(T.WHITE, 0.8 + 0.2 * sin(_time * 12.0))
		"boost":
			return T.TEAL
		"ready":
			return T.EMBER
	if flash > 0.0 and i == floori(shown_cells + 0.0001) - 1:
		return Color(T.WHITE, 0.6 + 0.4 * flash / FLASH_TIME)
	return T.EMBER if part >= 1.0 else Color(T.EMBER, 0.6)


func _listen() -> void:
	var bus := Events.bus()
	if bus == _bus:
		return
	_bus = bus
	bus.cell_filled.connect(_on_cell_filled)
	bus.boost.connect(_on_boost)
	bus.unleash.connect(_on_unleash)


func _on_cell_filled(car: String, cells: int) -> void:
	if car != car_id:
		return
	flash = FLASH_TIME
	if _car == null:
		shown_cells = maxf(shown_cells, float(cells))


func _on_boost(car: String, on: bool) -> void:
	if car != car_id:
		return
	if on:
		state = "boost"
	elif state == "boost":
		state = "idle"


func _on_unleash(car: String, on: bool) -> void:
	if car != car_id:
		return
	state = "unleash" if on else "idle"
	if not on and _car == null:
		shown_cells = 0.0
