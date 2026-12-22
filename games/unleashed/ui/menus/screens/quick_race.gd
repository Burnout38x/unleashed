extends "res://games/unleashed/ui/menus/screen.gd"
## Quick race setup: mode, difficulty, track and laps, then Start. Knockout
## always runs one lap per car out (5 laps with 6 cars), so its laps row is a note.

const Data := preload("res://games/unleashed/ui/menus/game_data.gd")
const StepRow := preload("res://games/unleashed/ui/menus/step_row.gd")

const MODES := ["circuit", "knockout"]
const MODE_NAMES := {"circuit": "Circuit", "knockout": "Knockout"}
const MODE_HELP := {
	"circuit": "3 laps by default, gadgets on. Finish in the top half for a star.",
	"knockout": "6 cars. Each time the leader finishes a lap, last place is out.",
}
const DIFFICULTIES := ["rookie", "pro", "legend"]
const DIFFICULTY_NAMES := {"rookie": "Rookie", "pro": "Pro", "legend": "Legend"}
const DIFFICULTY_HELP := {
	"rookie": "Rivals never target you. Steering help and auto brake on.",
	"pro": "Rivals side check you. Steering help on.",
	"legend": "Rivals hunt takedowns. No assists.",
}

var choice := {"mode": "circuit", "difficulty": "pro", "track": "grey", "laps": 3}
var _rows := {}
var _start: Button
var _note: Control


func build() -> void:
	var b := make_page("Quick race", "Set it up, then start")
	choice["mode"] = Data.last("mode", "circuit") if Data.last("mode", "circuit") in MODES else "circuit"
	choice["difficulty"] = Data.last("difficulty", "pro") if Data.last("difficulty", "pro") in DIFFICULTIES else "pro"
	var tracks := Data.tracks()
	choice["track"] = Data.last("track", "grey") if Data.last("track", "grey") in tracks else tracks[0]
	choice["laps"] = clampi(int(Data.last("laps", 3)), 1, 10)
	var list := make_list(b, Look.GAP_SMALL)
	for spec: Array in [["mode", "Mode"], ["difficulty", "Difficulty"], ["track", "Track"], ["laps", "Laps"]]:
		var row: Button = StepRow.new()
		row.call("setup", spec[0], spec[1], "")
		var k: String = spec[0]
		row.connect("stepped", func(dir: int) -> void: _step(k, dir))
		list.add_child(row)
		_rows[k] = row
	if not Data.race_available():
		_note = coming_note("Races with rivals are not ready yet. Start opens a free drive for now.")
		list.add_child(_note)
	_start = Look.button("Start race", Look.TEXT_ITEM, true, "play")
	_start.name = "Start"
	_start.custom_minimum_size = Vector2(0, 64)
	_start.pressed.connect(_go)
	list.add_child(_start)
	_show()


func first_focus() -> Control:
	return _start


func _step(key: String, dir: int) -> void:
	match key:
		"mode":
			choice["mode"] = MODES[posmod(MODES.find(choice["mode"]) + dir, MODES.size())]
		"difficulty":
			choice["difficulty"] = DIFFICULTIES[posmod(DIFFICULTIES.find(choice["difficulty"]) + dir, DIFFICULTIES.size())]
		"track":
			var tracks := Data.tracks()
			choice["track"] = tracks[posmod(tracks.find(choice["track"]) + dir, tracks.size())]
		"laps":
			if choice["mode"] == "circuit":
				choice["laps"] = clampi(int(choice["laps"]) + dir, 1, 10)
	_show()


func _show() -> void:
	(_rows["mode"] as Button).call("set_value_text", MODE_NAMES[choice["mode"]])
	_set_help("mode", MODE_HELP[choice["mode"]])
	(_rows["difficulty"] as Button).call("set_value_text", DIFFICULTY_NAMES[choice["difficulty"]])
	_set_help("difficulty", DIFFICULTY_HELP[choice["difficulty"]])
	(_rows["track"] as Button).call("set_value_text", track_label(choice["track"], Data.track_name(choice["track"])))
	_set_help("track", "%d track%s ready. More places arrive as they are built." % [Data.tracks().size(), "" if Data.tracks().size() == 1 else "s"])
	var knockout: bool = choice["mode"] == "knockout"
	(_rows["laps"] as Button).call("set_value_text", "5" if knockout else str(choice["laps"]))
	_set_help("laps", "Set by the grid: one car out each lap." if knockout else "1 to 10 laps.")


func _set_help(key: String, text: String) -> void:
	var row: Node = _rows[key]
	var help: Label = row.get("_help")
	help.text = text
	help.visible = true


func config() -> Dictionary:
	var c := {
		"mode": choice["mode"],
		"difficulty": choice["difficulty"],
		"track": choice["track"],
		"player_car": Data.selected_car(),
		"event_type": "quick",
	}
	if choice["mode"] == "circuit":
		c["laps"] = choice["laps"]
	return c


func _go() -> void:
	Data.remember({"mode": choice["mode"], "difficulty": choice["difficulty"], "track": choice["track"], "laps": choice["laps"]})
	app.call("request", "race", config())


func relayout(area: Vector2, narrow: bool) -> void:
	super.relayout(area, narrow)
	for row: Node in _rows.values():
		row.call("set_compact", narrow)
		row.call("set_dense", short)
	set_column(area, 960.0)
