extends PanelContainer
## The rating strip, one widget for Story and Career: the car (a small 3D picture, its name, Previous and Next),
## the race's rating, your car's rating, and the verdict in words with a symbol and its colour. Colour never carries
## the verdict alone. It sits beside the Start button so nobody starts a race without seeing it.
##
##   var strip := RatingStrip.new()
##   strip.setup(narrow, short)
##   strip.step_requested.connect(func(dir: int) -> void: ...)     # Previous (-1) and Next (1)
##   strip.fill(view, car_id, car_name, note, level)
## view is story.race_view(...) (or the same keys built from Rating.compare and Rating.next_step):
## {race_rating, car_rating, words, colour, symbol, step: {text}}. The difficulty belongs to the race (the screen's
## own text says "Difficulty X, set by the race.").

signal step_requested(dir: int)

const Style := preload("res://games/unleashed/style/style.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const GarageStage := preload("res://games/unleashed/garage/garage_stage.gd")

var prev: Button
var stage: Control
var race_label: Label
var car_label: Label
var words: Label
var icon: Control
var step_label: Label
var name_label: Label
var note_label: Label


func setup(narrow: bool, short: bool) -> void:
	name = "RatingStrip"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_stylebox_override("panel", _box())
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", T.S3 if short else T.S4)
	# Upright phone: the car on one row, the ratings on the next.
	var row2 := row
	if narrow:
		var two := VBoxContainer.new()
		two.add_theme_constant_override("separation", T.S2)
		add_child(two)
		two.add_child(row)
		row2 = HBoxContainer.new()
		row2.add_theme_constant_override("separation", T.S3)
		two.add_child(row2)
	else:
		add_child(row)
	stage = GarageStage.new()
	stage.name = "CarPicture"
	stage.set("tier", "low")
	stage.custom_minimum_size = Vector2(72, 48) if short else (Vector2(96, 64) if narrow else Vector2(168, 104))
	stage.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.focus_mode = Control.FOCUS_NONE
	row.add_child(stage)
	var pick := VBoxContainer.new()
	pick.add_theme_constant_override("separation", 0)
	pick.alignment = BoxContainer.ALIGNMENT_CENTER
	var arrows := HBoxContainer.new()
	arrows.add_theme_constant_override("separation", T.S1)
	prev = Style.icon_button("chevron_left", "Previous car")
	prev.name = "CarPrev"
	var nxt := Style.icon_button("chevron_right", "Next car")
	nxt.name = "CarNext"
	var car_words := VBoxContainer.new()
	car_words.add_theme_constant_override("separation", 0)
	car_words.alignment = BoxContainer.ALIGNMENT_CENTER
	car_words.custom_minimum_size.x = 68 if short else 112
	name_label = Style.text("", "body_strong")
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.clip_text = true
	note_label = Style.text("", "caption", T.TEXT_2)
	note_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	car_words.add_child(name_label)
	car_words.add_child(note_label)
	arrows.add_child(prev)
	arrows.add_child(car_words)
	arrows.add_child(nxt)
	prev.pressed.connect(func() -> void: step_requested.emit(-1))
	nxt.pressed.connect(func() -> void: step_requested.emit(1))
	pick.add_child(arrows)
	row.add_child(pick)
	var race := VBoxContainer.new()
	race.name = "RaceRating"
	race.add_theme_constant_override("separation", 0)
	race.add_child(Style.text("Race", "overline", T.TEXT_2))
	race_label = Style.text("", "headline")
	race_label.name = "RaceNumber"
	race.add_child(race_label)
	row2.add_child(race)
	var mine := VBoxContainer.new()
	mine.name = "CarRating"
	mine.add_theme_constant_override("separation", 0)
	mine.add_child(Style.text("Your car", "overline", T.TEXT_2))
	car_label = Style.text("", "headline")
	car_label.name = "CarNumber"
	mine.add_child(car_label)
	row2.add_child(mine)
	var verdict := VBoxContainer.new()
	verdict.add_theme_constant_override("separation", 2)
	verdict.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	verdict.custom_minimum_size.x = 140 if (short or narrow) else 200
	verdict.alignment = BoxContainer.ALIGNMENT_CENTER
	var vrow := HBoxContainer.new()
	vrow.name = "Verdict"
	vrow.add_theme_constant_override("separation", T.S2)
	icon = Style.icon("check", T.ICON, T.WHITE)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vrow.add_child(icon)
	words = Style.text("", "body_strong", T.TEXT, true)
	words.name = "Words"
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vrow.add_child(words)
	verdict.add_child(vrow)
	step_label = Style.text("", "caption", T.TEXT_2, true)
	step_label.name = "NextStep"
	verdict.add_child(step_label)
	row2.add_child(verdict)


## Writes the car, the two ratings, the verdict and the next step.
func fill(view: Dictionary, car_id: String, car_name: String, note: String, level: String = "common") -> void:
	name_label.text = car_name
	note_label.text = note
	if view.is_empty():
		return
	var colour: Color = view["colour"]
	race_label.text = str(view["race_rating"])
	car_label.text = str(view["car_rating"])
	car_label.add_theme_color_override("font_color", colour)
	words.text = str(view["words"])
	words.add_theme_color_override("font_color", colour)
	icon.set("icon", str(view["symbol"]))
	var step: Dictionary = view.get("step", {})
	step_label.text = str(step.get("text", ""))
	step_label.visible = not step_label.text.is_empty()
	if stage != null and is_instance_valid(stage) and stage.get("car_id") != car_id:
		stage.call("show_car", car_id, level if not level.is_empty() else "common", false)
		stage.call("set_spin", false)


func _box() -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = Color(T.SURFACE_1, 0.96)
	b.set_corner_radius_all(T.RADIUS)
	b.set_border_width_all(T.BORDER)
	b.border_color = T.LINE_STRONG
	b.content_margin_left = T.S3
	b.content_margin_right = T.S3
	b.content_margin_top = T.S2
	b.content_margin_bottom = T.S2
	return b
