extends "res://games/unleashed/ui/menus/screen.gd"
## Career: five districts of six events, up to three stars each; a district
## opens at 10 stars from the one before (progress/career.gd keeps the rules).
## Choosing a district lists its events. Until the career data lands each event
## is a stand-in race on a ready track, and the screen says so.

const Data := preload("res://games/unleashed/ui/menus/game_data.gd")
const RatingStrip := preload("res://games/unleashed/rating/rating_strip.gd")
const Style := preload("res://games/unleashed/style/style.gd")
const Rating := preload("res://games/unleashed/rating/rating.gd")
const RivalsScript := preload("res://games/unleashed/rivals/rivals.gd")

## Stand-in events: mode for each of the six slots.
const STAND_IN := ["circuit", "circuit", "knockout", "circuit", "time_attack", "circuit"]

var district := 0
var _list: VBoxContainer
var _first: Control


func build() -> void:
	var b := make_page("Career", "")
	_list = make_list(b, Look.GAP_SMALL)
	_show_districts()


func first_focus() -> Control:
	return _first if _first != null else back_button


func on_back() -> void:
	if _event_strip != null and is_instance_valid(_event_strip) and district > 0:
		_event_strip = null
		_show_events(district)
		return
	if district > 0:
		var was := district
		district = 0
		_show_districts()
		var tile: Control = _list.get_node_or_null("District_%d" % was)
		if tile != null:
			tile.grab_focus()
		return
	super.on_back()


func refresh() -> void:
	if district > 0:
		_show_events(district)
	else:
		_show_districts()


func _clear() -> void:
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	_first = null


func _show_districts() -> void:
	_clear()
	title_label.text = "Career"
	var total := 0
	for d in range(1, Data.DISTRICTS + 1):
		total += Data.district_stars(d)
	subtitle_label.text = "%d of %d stars" % [total, Data.DISTRICTS * Data.EVENTS_PER_DISTRICT * 3]
	for d in range(1, Data.DISTRICTS + 1):
		var open := Data.district_unlocked(d)
		var stars := Data.district_stars(d)
		var line := "%d of 18 stars" % stars if open else "Opens at %d stars in district %d" % [Data.UNLOCK_STARS, d - 1]
		var tile := make_tile("District %d%s" % [d, "" if open else " · locked"], line, false, "career" if open else "lock")
		tile.name = "District_%d" % d
		var dd := d
		tile.pressed.connect(func() -> void:
			if Data.district_unlocked(dd):
				_show_events(dd)
			else:
				app.call("notice", "District %d is locked" % dd,
						"Win %d stars in district %d to open it." % [Data.UNLOCK_STARS, dd - 1], "", Callable(), "error"))
		_list.add_child(tile)
		if _first == null:
			_first = tile
	# Odyssey lives here, quietly: the main menu shows only a banner near and during a window.
	var odyssey := make_tile("Odyssey", "Five trials, one car, every four weeks", false, "level")
	odyssey.name = "Tile_odyssey"
	odyssey.pressed.connect(func() -> void: app.call("open", "odyssey"))
	_list.add_child(odyssey)
	if not Data.career_live():
		_list.add_child(coming_note("Career progress will be kept once it is ready."))
	if is_inside_tree() and _first != null:
		app.call("focus_later", _first)


func _show_events(d: int) -> void:
	district = d
	_clear()
	title_label.text = "District %d" % d
	subtitle_label.text = "%d of 18 stars · Back for all districts" % Data.district_stars(d)
	_list.add_child(coming_note("These events are placeholders for now: each runs a race on a ready track. Stars are not awarded yet."))
	_add_rival_rows(d)
	for i in range(1, Data.EVENTS_PER_DISTRICT + 1):
		var mode: String = STAND_IN[i - 1]
		var stars := Data.event_stars(d, i)
		var event_id := Data.event_id(d, i)
		# The difficulty is fixed by the race, with its rating and how your car compares (words and symbol, not colour alone).
		var race: Dictionary = Rating.race_for_event(event_id)
		var difficulty := str(race.get("difficulty", ["rookie", "pro", "pro", "legend", "legend"][d - 1]))
		var rating_line := ""
		if not race.is_empty() and Data.economy() != null:
			var v: Dictionary = Rating.compare(int(Data.economy().call("car_rating", Data.selected_car())), int(race["rating"]))
			rating_line = " · %s %d, your car %d: %s" % [difficulty.capitalize(), int(race["rating"]), int(Data.economy().call("car_rating", Data.selected_car())), str(v["words"])]
		var tile := make_tile("Event %d · %s" % [i, {"circuit": "Circuit", "knockout": "Knockout", "time_attack": "Time attack"}[mode]],
				"%d of 3 stars%s" % [stars, rating_line], false, "star")
		tile.name = "Event_%d" % i
		var config := {"mode": mode, "difficulty": difficulty,
				"track": Data.tracks()[(i - 1) % Data.tracks().size()], "player_car": Data.selected_car(),
				"event_id": event_id, "event_type": "career", "district": d}
		if not race.is_empty():
			config["race_rating"] = int(race["rating"])
			config["opponent_rating"] = int(race["rating"])
		if mode == "circuit":
			config["laps"] = 3
		var shown_title := "Event %d · %s" % [i, {"circuit": "Circuit", "knockout": "Knockout", "time_attack": "Time attack"}[mode]]
		tile.pressed.connect(func() -> void: _show_event(d, shown_title, config))
		_list.add_child(tile)
		if _first == null:
			_first = tile
	if is_inside_tree() and _first != null:
		app.call("focus_later", _first)


var _event_car := ""
var _event_strip: RatingStrip


## An event before its race: the shared rating strip (the car with Previous and Next, the race's rating, your car's
## and the verdict in words) and the fixed difficulty, with Start beside it. Back returns to the events.
func _show_event(d: int, title: String, config: Dictionary) -> void:
	_clear()
	_event_car = Data.selected_car()
	title_label.text = title
	subtitle_label.text = "Difficulty %s, set by the race." % str(config["difficulty"]).capitalize()
	var bar := BoxContainer.new()
	bar.name = "ActionBar"
	bar.vertical = app.call("narrow")
	bar.add_theme_constant_override("separation", Look.GAP)
	_list.add_child(bar)
	_event_strip = RatingStrip.new()
	_event_strip.setup(bool(app.call("narrow")), short)
	_event_strip.step_requested.connect(func(dir: int) -> void: _step_event_car(config, dir))
	bar.add_child(_event_strip)
	var start := Style.button("Start", "primary", "play", true)
	start.name = "Start"
	start.custom_minimum_size = Vector2(132 if short else 200, 56)
	start.pressed.connect(func() -> void:
		var go := config.duplicate(true)
		go["player_car"] = _event_car
		app.call("request", "career_race", go))
	bar.add_child(start)
	_fill_event(config)
	if is_inside_tree():
		app.call("focus_later", start)
	_first = start


func _owned_cars() -> Array:
	var out: Array = []
	for c: Dictionary in Data.cars():
		if Data.owns("car", c["id"]):
			out.append(c["id"])
	return out


func _step_event_car(config: Dictionary, dir: int) -> void:
	var cars := _owned_cars()
	if cars.is_empty():
		return
	_event_car = str(cars[posmod(cars.find(_event_car) + dir, cars.size())])
	_fill_event(config)


func _fill_event(config: Dictionary) -> void:
	var eco: RefCounted = Data.economy()
	var view := {}
	if eco != null and config.has("race_rating"):
		var race_rating := int(config["race_rating"])
		var mine := int(eco.call("car_rating", _event_car))
		view = Rating.compare(mine, race_rating)
		var owned := {}
		for c: String in _owned_cars():
			owned[c] = int(eco.call("car_rating", c))
		view["race_rating"] = race_rating
		view["car_rating"] = mine
		view["step"] = Rating.next_step(_event_car, eco.call("upgrade_stages", _event_car), race_rating, owned)
	var car_name := _event_car.capitalize()
	for c: Dictionary in Data.cars():
		if c["id"] == _event_car:
			car_name = str(c.get("name", car_name))
	_event_strip.fill(view, _event_car, car_name, "Your car")


## Rivals (the record with each driver of the district) and, when a driver holds a grudge of 50 or
## more, the Grudge match offer.
func _add_rival_rows(d: int) -> void:
	var rv: RefCounted = RivalsScript.shared()
	var ctx := {"district": d, "car": Data.selected_car(), "difficulty": ["rookie", "pro", "pro", "legend", "legend"][d - 1]}
	var rows := [["Rivals", "Who you race and how it stands", "record", "rival"]]
	if not (rv.call("offer", d) as Dictionary).is_empty():
		rows.append(["Grudge match", "Best of three sprints against your rival", "offer", "rival_offer"])
	for r: Array in rows:
		var tile := make_tile(r[0], r[1], false, "versus")
		tile.name = "Tile_" + str(r[3])
		var page: String = r[2]
		tile.pressed.connect(func() -> void:
			var args := ctx.duplicate()
			args["page"] = page
			app.call("open", "rivals", args))
		_list.add_child(tile)


func relayout(area: Vector2, narrow: bool) -> void:
	super.relayout(area, narrow)
	set_column(area, 960.0)
