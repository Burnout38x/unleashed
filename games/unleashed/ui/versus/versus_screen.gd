extends "res://games/unleashed/ui/menus/screen.gd"
## Versus setup (DESIGN.md 5B): place, layout, laps, opponents, difficulty, fairness,
## level cap, skills, gadgets and cars on one screen with sensible defaults, ready to
## race in two taps (open it, press Start). A short line says what the race pays.

const Data := preload("res://games/unleashed/ui/menus/game_data.gd")
const StepRow := preload("res://games/unleashed/ui/menus/step_row.gd")
const Rules := preload("res://games/unleashed/versus/versus_rules.gd")
const Budget := preload("res://games/unleashed/local/budget.gd")
const Pay := preload("res://games/unleashed/versus/pay.gd")

const HELP := {
	"place": "Every place you have in the game.",
	"layout": "Laps loop the circuit. Point to point runs it once from start to finish.",
	"opponents": "Computer drivers on the grid.",
	"difficulty": "Rookie rivals never target you. Legend rivals hunt takedowns.",
	"skills": "Cars with skills use them, you and the computer drivers.",
	"gadgets": "Pick-ups on the road and the gadget button.",
}
const FAIRNESS_HELP := {
	"open": "Every car as it is.",
	"capped": "Cars above the level cap are swapped for a loaner.",
	"balanced": "Every car is scaled to the Epic band, skills kept. Pays nothing.",
}

var setup := {}
var klass := "desktop"
var places: Array = []
var _rows := {}
var _start: Button
var _pay: Label
var _summary: Label
var _side: PanelContainer
var _side_col: VBoxContainer
var _split: HBoxContainer
var _list_box: VBoxContainer


func build() -> void:
	var b := make_page("Versus race", "Set it up, then start")
	places = Data.tracks()
	klass = str(args.get("class", Budget.this_device()))
	var saved: Variant = Data.last("versus", {})
	if saved is Dictionary and not (saved as Dictionary).is_empty():
		setup = Rules.normalise(saved, places)
	else:
		setup = Rules.normalise(Rules.defaults(OS.has_feature("mobile"), Data.selected_car()), places)
	setup["device_class"] = klass
	setup = Rules.normalise(setup, places)
	if setup["car"].is_empty() or not _car_ids().has(setup["car"]):
		setup["car"] = Data.selected_car() if _car_ids().has(Data.selected_car()) else str(_car_ids()[0])
	_split = HBoxContainer.new()
	_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_split.add_theme_constant_override("separation", Look.T.S10)
	b.add_child(_split)
	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", Look.GAP_SMALL)
	_split.add_child(_list_box)
	var list := make_list(_list_box, Look.GAP_SMALL)
	for spec: Array in [["place", "Place"], ["layout", "Layout"], ["laps", "Laps"], ["opponents", "Opponents"],
			["difficulty", "Difficulty"], ["fairness", "Fairness"], ["level_cap", "Level cap"],
			["skills", "Skills"], ["gadgets", "Gadgets"], ["cars", "Cars"], ["car", "Your car"]]:
		var row: Button = StepRow.new()
		row.call("setup", spec[0], spec[1], "")
		var k: String = spec[0]
		row.connect("stepped", func(dir: int) -> void: _step(k, dir))
		list.add_child(row)
		_rows[k] = row
	if not Data.race_available():
		list.add_child(coming_note("Races with rivals are not ready yet. Start opens a free drive for now."))
	_pay = Look.text("", "label", Look.TEAL, true)
	_pay.name = "PayNote"
	_list_box.add_child(_pay)
	_start = Look.button("Start race", Look.TEXT_ITEM, true, "play")
	_start.name = "Start"
	_start.custom_minimum_size = Vector2(0, 64)
	_start.pressed.connect(_go)
	_list_box.add_child(_start)
	_side = PanelContainer.new()
	_side.add_theme_stylebox_override("panel", Look.Th.pad(Look.Th.flat(Look.PANEL, Look.T.RADIUS, Look.FAINT, 1), Look.GAP, Look.GAP))
	_side.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_side.custom_minimum_size.x = 300
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", Look.GAP_SMALL)
	_side.add_child(col)
	col.add_child(Look.text("Your race", "overline", Look.MUTED))
	_summary = Look.text("", "body", Look.WHITE, true)
	col.add_child(_summary)
	_side_col = col
	_split.add_child(_side)
	_show()


func first_focus() -> Control:
	return _start


func _car_ids() -> Array:
	var out: Array = []
	for c: Dictionary in Data.cars():
		if setup.get("cars", "garage") == "showroom" or Data.owns("car", c["id"]):
			out.append(c["id"])
	if out.is_empty():
		out.append("blade")
	return out


func _step(key: String, dir: int) -> void:
	match key:
		"place":
			setup["place"] = places[posmod(places.find(setup["place"]) + dir, places.size())]
		"layout":
			setup["layout"] = Rules.LAYOUTS[posmod(Rules.LAYOUTS.find(setup["layout"]) + dir, Rules.LAYOUTS.size())]
		"laps":
			if setup["layout"] == "laps":
				setup["laps"] = clampi(int(setup["laps"]) + dir, Rules.LAPS_MIN, Rules.LAPS_MAX)
		"opponents":
			setup["opponents"] = clampi(int(setup["opponents"]) + dir, Rules.OPPONENTS_MIN, Rules.opponents_max(klass))
		"difficulty":
			setup["difficulty"] = Rules.DIFFICULTIES[posmod(Rules.DIFFICULTIES.find(setup["difficulty"]) + dir, 3)]
		"fairness":
			setup["fairness"] = Rules.FAIRNESS[posmod(Rules.FAIRNESS.find(setup["fairness"]) + dir, 3)]
		"level_cap":
			if Rules.cap_applies(setup):
				setup["level_cap"] = Rules.CAPS[posmod(Rules.CAPS.find(setup["level_cap"]) + dir, Rules.CAPS.size())]
		"skills":
			setup["skills"] = not bool(setup["skills"])
		"gadgets":
			setup["gadgets"] = not bool(setup["gadgets"])
		"cars":
			setup["cars"] = Rules.CARS_FROM[posmod(Rules.CARS_FROM.find(setup["cars"]) + dir, 2)]
			var ids := _car_ids()
			if not ids.has(setup["car"]):
				setup["car"] = Data.selected_car() if ids.has(Data.selected_car()) else ids[0]
		"car":
			var ids := _car_ids()
			setup["car"] = ids[posmod(ids.find(setup["car"]) + dir, ids.size())]
	_show()


func _car_name(id: String) -> String:
	for c: Dictionary in Data.cars():
		if c["id"] == id:
			return "%s · %s" % [c["name"], str(c["level"]).capitalize()]
	return id.capitalize()


func _value(key: String, text: String, help: String) -> void:
	var row: Button = _rows[key]
	row.call("set_value_text", text)
	var label: Label = row.get("_help")
	label.text = help
	label.visible = not help.is_empty()


func _show() -> void:
	var N := Rules.NAMES
	_value("place", N.get(setup["place"], str(setup["place"]).capitalize()), HELP["place"])
	_value("layout", N[setup["layout"]], HELP["layout"])
	var sprint: bool = setup["layout"] == "sprint"
	_value("laps", "One run" if sprint else str(setup["laps"]), "Point to point has no laps." if sprint else "1 to 10 laps.")
	_value("opponents", str(setup["opponents"]), "%s 1 to %d on this device." % [HELP["opponents"], Rules.opponents_max(klass)])
	_value("difficulty", N[setup["difficulty"]], HELP["difficulty"])
	_value("fairness", N[setup["fairness"]], FAIRNESS_HELP[setup["fairness"]])
	var capped := Rules.cap_applies(setup)
	_value("level_cap", N[setup["level_cap"]] if capped else "Not used", "Cars above it drive a loaner." if capped else "Set Fairness to Level cap to use it.")
	_value("skills", "On" if setup["skills"] else "Off", HELP["skills"])
	_value("gadgets", "On" if setup["gadgets"] else "Off", HELP["gadgets"])
	_value("cars", N[setup["cars"]], "Your owned cars, as in career." if setup["cars"] == "garage" else "Any car, locked ones too. Pays nothing.")
	var pick := Rules.resolve_car(setup)
	_value("car", _car_name(pick["car"]) + (" (loaner)" if pick["loaner"] else ""), "")
	var cfg := Rules.to_config(setup)
	var rule := Pay.rule(cfg)
	var pay_text: String = {"half": "Pays half of the career payout, with mastery and feats.",
			"none": "Pays nothing: Showroom and Balanced races are for fun."}[rule]
	_pay.text = pay_text
	_summary.text = "%s\n%s · %d cars\n%s%s" % [N.get(setup["place"], str(setup["place"]).capitalize()),
			"Point to point" if sprint else "%d lap%s" % [setup["laps"], "" if int(setup["laps"]) == 1 else "s"],
			int(setup["opponents"]) + 1, N[setup["difficulty"]], "\n" + pay_text]


## The race config for the present choices.
func config() -> Dictionary:
	return Rules.to_config(setup)


func _go() -> void:
	setup["seed"] = int(Time.get_ticks_usec() % 100000) + 1
	Data.remember({"versus": setup.duplicate()})
	app.call("request", "race", config())


func relayout(area: Vector2, narrow: bool) -> void:
	super.relayout(area, narrow)
	for row: Node in _rows.values():
		row.call("set_compact", narrow)
		row.call("set_dense", short)
	_side.visible = not narrow
	_pay.visible = narrow
	# Wide: Start sits under the summary in the right column, always on screen beside the scrolling rows.
	var home: Control = _list_box if narrow else _side_col
	if _start.get_parent() != home:
		_start.get_parent().remove_child(_start)
		home.add_child(_start)
	_start.custom_minimum_size.y = 56 if short else 64
	_side.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	set_column(area, 1100.0 if not narrow else 960.0)
