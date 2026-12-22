extends "res://games/unleashed/ui/menus/screen.gd"
## Local play (DESIGN.md 5B): the join screen, then split screen for two to four.
## Each player presses a button on their device (any gamepad button, or a key of
## the left set W A S D, Q, E, Space, or of the right set: arrows, slash, period,
## Right Ctrl). B on a pad steps out. Guests drive cars from the host's garage.
## While the screen is up only the host's device moves the menu focus.

const Data := preload("res://games/unleashed/ui/menus/game_data.gd")
const StepRow := preload("res://games/unleashed/ui/menus/step_row.gd")
const Join := preload("res://games/unleashed/local/join.gd")
const Budget := preload("res://games/unleashed/local/budget.gd")
const LocalPlay := preload("res://games/unleashed/local/local_play.gd")
const Rules := preload("res://games/unleashed/versus/versus_rules.gd")

const FAIRNESS := ["balanced", "open", "capped"]
const HELP := {
	"place": "Every place you have in the game.",
	"laps": "1 to 10 laps.",
	"fairness": {"balanced": "Every car is scaled to the Epic band, skills kept.", "open": "Every car as it is.",
			"capped": "Cars above the level cap are swapped for a loaner."},
	"catch_up": "Trailing players get the Rookie catch up rule, so nobody is left behind.",
	"difficulty": "How hard the computer drivers race.",
	"skills": "Cars with skills use them.",
}

var join: RefCounted
var klass := ""
var setup := {}
var places: Array = []
var garage: Array = []
## One car id per place, in the order players join.
var cars: Array = []
var _rows := {}
var _cards: Array = []
var _card_row: GridContainer
var _split: BoxContainer
var _left: VBoxContainer
var _start: Button
var _note: Label
var _status: Label


func build() -> void:
	klass = str(args.get("class", Budget.this_device()))
	join = Join.new(Budget.max_players(klass))
	places = Data.tracks()
	var saved: Variant = Data.last("local", {})
	setup = LocalPlay.normalise(saved if saved is Dictionary else {})
	if not str(setup["place"]) in places:
		setup["place"] = places[0]
	for c: Dictionary in Data.cars():
		if Data.owns("car", c["id"]):
			garage.append(c["id"])
	if garage.is_empty():
		garage.append("blade")
	cars = LocalPlay.default_cars(garage, Data.selected_car() if garage.has(Data.selected_car()) else garage[0], Join.MAX_PLAYERS)
	var b := make_page("Local play", "Press a button on your gamepad or keyboard to join")
	# Two columns: the players, the note and Start on the left (Start always on screen),
	# the settings on the right.
	_split = BoxContainer.new()
	_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_split.add_theme_constant_override("separation", Look.GAP)
	b.add_child(_split)
	_left = VBoxContainer.new()
	_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left.size_flags_stretch_ratio = 0.9
	_left.add_theme_constant_override("separation", Look.GAP_SMALL)
	_split.add_child(_left)
	_card_row = GridContainer.new()
	_card_row.columns = 2
	_card_row.add_theme_constant_override("h_separation", Look.GAP_SMALL)
	_card_row.add_theme_constant_override("v_separation", Look.GAP_SMALL)
	_left.add_child(_card_row)
	for i in Join.MAX_PLAYERS:
		var card := _make_card(i)
		_card_row.add_child(card)
		_cards.append(card)
	_status = Look.text("", "label", Look.TEAL, true)
	_status.name = "JoinStatus"
	_left.add_child(_status)
	_note = Look.text("Local races pay nothing and count no feats. The host's car gains mastery.", "label", Look.MUTED, true)
	_left.add_child(_note)
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left.add_child(fill)
	_start = Look.button("Start race", Look.TEXT_ITEM, true, "play")
	_start.name = "Start"
	_start.custom_minimum_size = Vector2(0, 64)
	_start.pressed.connect(_go)
	_left.add_child(_start)
	var list_box := VBoxContainer.new()
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_split.add_child(list_box)
	var list := make_list(list_box, Look.GAP_SMALL)
	for spec: Array in [["place", "Place"], ["laps", "Laps"], ["fairness", "Fairness"], ["catch_up", "Catch up"],
			["difficulty", "Computer drivers"], ["skills", "Skills"], ["split", "Two players"]]:
		var row: Button = StepRow.new()
		row.call("setup", spec[0], spec[1], "")
		var k: String = spec[0]
		row.connect("stepped", func(dir: int) -> void: _step(k, dir))
		list.add_child(row)
		_rows[k] = row
	_refresh()


func first_focus() -> Control:
	return _start if not _start.disabled else back_button


func _make_card(i: int) -> PanelContainer:
	var p := PanelContainer.new()
	p.name = "Player%d" % (i + 1)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.custom_minimum_size = Vector2(0, 72)
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 2)
	p.add_child(col)
	col.add_child(Look.text("Player %d" % (i + 1), "overline", Look.MUTED))
	var device := Look.text("", "body_strong", Look.WHITE)
	device.name = "Device"
	device.clip_text = true
	device.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	col.add_child(device)
	var car := Look.text("", "label", Look.MUTED)
	car.name = "Car"
	car.clip_text = true
	car.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	col.add_child(car)
	return p


func _step(key: String, dir: int) -> void:
	match key:
		"place":
			setup["place"] = places[posmod(places.find(setup["place"]) + dir, places.size())]
		"laps":
			setup["laps"] = clampi(int(setup["laps"]) + dir, Rules.LAPS_MIN, Rules.LAPS_MAX)
		"fairness":
			setup["fairness"] = FAIRNESS[posmod(FAIRNESS.find(setup["fairness"]) + dir, FAIRNESS.size())]
		"catch_up":
			setup["catch_up"] = LocalPlay.CATCH_UP[posmod(LocalPlay.CATCH_UP.find(setup["catch_up"]) + dir, 3)]
		"difficulty":
			setup["difficulty"] = Rules.DIFFICULTIES[posmod(Rules.DIFFICULTIES.find(setup["difficulty"]) + dir, 3)]
		"skills":
			setup["skills"] = not bool(setup["skills"])
		"split":
			setup["split"] = LocalPlay.SPLITS[posmod(LocalPlay.SPLITS.find(setup["split"]) + dir, 2)]
	_refresh()


func _put(key: String, text: String, help: String) -> void:
	var row: Button = _rows[key]
	row.call("set_value_text", text)
	var label: Label = row.get("_help")
	label.text = help
	label.visible = not help.is_empty()


func _refresh() -> void:
	var N := Rules.NAMES
	var LN := LocalPlay.NAMES
	_put("place", N.get(setup["place"], str(setup["place"]).capitalize()), HELP["place"])
	_put("laps", str(setup["laps"]), HELP["laps"])
	_put("fairness", N[setup["fairness"]], HELP["fairness"][setup["fairness"]])
	_put("catch_up", LN[setup["catch_up"]], HELP["catch_up"])
	_put("difficulty", N[setup["difficulty"]], HELP["difficulty"])
	_put("skills", "On" if setup["skills"] else "Off", HELP["skills"])
	_put("split", LN[setup["split"]], "How the two views sit. Three or four players share quarters.")
	(_rows["split"] as Control).visible = join.count() <= 2
	for i in _cards.size():
		var card: PanelContainer = _cards[i]
		var joined: bool = i < int(join.count())
		var on := Look.box(Color(Look.TEAL, 0.10), Look.T.RADIUS, Look.TEAL, 1) if joined else Look.box(Look.PANEL, Look.T.RADIUS, Look.FAINT, 1)
		card.add_theme_stylebox_override("panel", on)
		(card.find_child("Device", true, false) as Label).text = join.label(str(join.players[i]["device"])) if joined \
				else ("Press a button" if i < join.max_players else "Not on this device")
		(card.find_child("Car", true, false) as Label).text = _car_label(cars[i]) if joined else ""
		card.modulate.a = 1.0 if i < join.max_players else 0.4
	var many: int = join.count()
	if many == 0:
		_status.text = "Nobody has joined yet."
	elif many == 1:
		_status.text = "One player in. A second player presses a button to join."
	else:
		_status.text = "%d players in. Start when everyone is ready." % many
	_start.disabled = not join.can_start()
	subtitle_label.text = "%d of %d players" % [many, join.max_players]


func _car_label(id: String) -> String:
	for c: Dictionary in Data.cars():
		if c["id"] == id:
			return "%s · %s" % [c["name"], str(c["level"]).capitalize()]
	return id.capitalize()


## A joining device, from an input event. Returns true when the event was a join or a guest's.
func handle_event(event: InputEvent) -> bool:
	if event is InputEventJoypadButton and (event as InputEventJoypadButton).pressed:
		var e := event as InputEventJoypadButton
		var device := "pad:%d" % e.device
		var known: bool = join.has_device(device)
		var r: Dictionary = join.press_pad(e.device, e.button_index)
		if r["ok"] or r["reason"] == "left" or (known and not join.drives_menus(device)):
			_refresh()
			return true
		return not join.drives_menus(device) and join.count() > 0
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var k := event as InputEventKey
		var set_name: String = Join.key_set(k.physical_keycode, k.location)
		if set_name.is_empty():
			return false
		var known: bool = join.has_device(set_name)
		var r: Dictionary = join.join(set_name)
		if r["ok"]:
			_refresh()
			return true
		# A guest's keys never move the menu; the host's still do.
		return known and not join.drives_menus(set_name)
	return false


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if handle_event(event):
		get_viewport().set_input_as_handled()


func config() -> Dictionary:
	return LocalPlay.config(join.players, cars.slice(0, join.count()), setup, klass)


func _go() -> void:
	if not join.can_start():
		return
	setup["seed"] = int(Time.get_ticks_usec() % 100000) + 1
	Data.remember({"local": setup.duplicate()})
	app.call("request", "race", config())


func relayout(area: Vector2, narrow: bool) -> void:
	super.relayout(area, narrow)
	_split.vertical = narrow
	_start.custom_minimum_size.y = 56 if short else 64
	for card: Control in _cards:
		card.custom_minimum_size.y = 56 if short else 72
	for row: Node in _rows.values():
		row.call("set_compact", narrow)
		row.call("set_dense", short)
	set_column(area, 1100.0)
