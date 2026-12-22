extends "res://games/unleashed/ui/menus/screen.gd"
## Time attack setup: the track, then Start. Solo, 3 laps, no gadgets, one
## Charge cell to start; medals Bronze, Silver, Gold and Unleashed.

const Data := preload("res://games/unleashed/ui/menus/game_data.gd")
const StepRow := preload("res://games/unleashed/ui/menus/step_row.gd")

var track := "grey"
var _row: Button
var _start: Button


func build() -> void:
	var b := make_page("Time attack", "Solo · 3 laps · no gadgets")
	var tracks := Data.tracks()
	track = Data.last("track", "grey") if Data.last("track", "grey") in tracks else tracks[0]
	var list := make_list(b, Look.GAP_SMALL)
	_row = StepRow.new()
	_row.call("setup", "track", "Track", "Race your best ghost and the next medal's ghost.")
	_row.connect("stepped", func(dir: int) -> void:
		var all := Data.tracks()
		track = all[posmod(all.find(track) + dir, all.size())]
		_show())
	list.add_child(_row)
	var medals := HBoxContainer.new()
	medals.add_theme_constant_override("separation", Look.GAP_SMALL)
	for m: Array in [["Bronze", Look.T.LEVEL_COMMON], ["Silver", Look.T.WHITE], ["Gold", Look.T.LEVEL_LEGENDARY], ["Unleashed", Look.EMBER]]:
		var chip := PanelContainer.new()
		chip.add_theme_stylebox_override("panel", Look.Th.pad(Look.Th.flat(Color(m[1], 0.15), Look.T.RADIUS, m[1], 1), Look.GAP_SMALL + 4, Look.GAP_SMALL))
		chip.add_child(Look.text(m[0], "label_strong", m[1]))
		medals.add_child(chip)
	list.add_child(medals)
	list.add_child(coming_note("Race your best ghost and the next medal's ghost."
			if Data.race_available() else "Timed races are not ready yet. Start opens a free drive for now."))
	_start = Look.button("Start", Look.TEXT_ITEM, true, "play")
	_start.name = "Start"
	_start.custom_minimum_size = Vector2(0, 64)
	_start.pressed.connect(func() -> void:
		Data.remember({"track": track})
		app.call("request", "race", {"mode": "time_attack", "track": track, "difficulty": "pro", "player_car": Data.selected_car()}))
	list.add_child(_start)
	_show()


func first_focus() -> Control:
	return _start


func _show() -> void:
	_row.call("set_value_text", track_label(track, Data.track_name(track)))


func relayout(area: Vector2, narrow: bool) -> void:
	super.relayout(area, narrow)
	_row.call("set_compact", narrow)
	_row.call("set_dense", short)
	set_column(area, 960.0)
