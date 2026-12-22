extends "res://games/unleashed/ui/menus/screen.gd"
## Rivals screen (DESIGN.md section 5), landscape only, one menu screen with three pages. Opened with args:
##   {"page": "intro",  "district": n}   the timed 5 s intro: the rival's car on the stage first, then the
##                                       name and line, then the record. Any input skips to the end; the
##                                       Race button is there from the first frame.
##   {"page": "record", "district": n}   the history with each driver of the district
##   {"page": "offer",  "district": n}   the Grudge match offer: Accept or Not now
## "rivals" may pass a rivals/rivals.gd instance (tests), else the shared one; "car" and "difficulty" go into
## the race config; "reduce_motion" overrides the setting (the camera and the fades are then still).
## Requests to the menus (app.request): "rival_intro_done" {driver, district}; "race" {config}.
## The stage is freed when the page changes and when the screen closes.

const RivalsScript := preload("res://games/unleashed/rivals/rivals.gd")
const View := preload("res://games/unleashed/rivals/ui/rival_view.gd")
const RivalStage := preload("res://games/unleashed/rivals/ui/rival_stage.gd")
const Glass := preload("res://games/unleashed/ui/hud/glass.gd")
const Style := preload("res://games/unleashed/style/style.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const SL := preload("res://games/unleashed/ui/story/story_look.gd")

const COLUMN := 1280.0

var rivals: RefCounted
var district := 1
var reduced := false
## Seconds into the intro; INTRO_END when it is over or skipped.
var elapsed := 0.0
var stage: Control = null
var _page := "intro"
var _first: Control
var _short := false
var _beat_b: Control
var _beat_c: Control
var _beats := {"name_at": 1.4, "record_at": 3.0, "fade": 0.5, "end": 5.0}
var _area := Vector2(1280, 720)
## Set by tests: what the last button asked the menus for.
var last_request := {}


func build() -> void:
	rivals = args.get("rivals", null)
	if rivals == null:
		rivals = RivalsScript.shared()
	district = clampi(int(args.get("district", 1)), 1, 5)
	_page = str(args.get("page", "intro"))
	reduced = bool(args.get("reduce_motion", Glass.reduce_motion()))
	var b: Dictionary = rivals.rules.get("intro_beats", {})
	for k: String in b:
		_beats[k] = float(b[k])
	_beats["end"] = float(rivals.rules.get("intro_seconds", 5))
	make_page("District %d" % district, "")
	_show()


func first_focus() -> Control:
	return _first if _first != null and is_instance_valid(_first) else back_button


func relayout(area: Vector2, narrow: bool) -> void:
	super.relayout(area, narrow)
	_area = area
	if not short:
		set_column(area, COLUMN)
	if short != _short and body != null:
		_show()


func current_page() -> String:
	return _page


func intro_running() -> bool:
	return _page == "intro" and elapsed < float(_beats["end"]) and not reduced


func _clear() -> void:
	if stage != null and is_instance_valid(stage):
		stage.call("release")
		stage.get_parent().remove_child(stage)
		stage.queue_free()
	stage = null
	for c in body.get_children():
		body.remove_child(c)
		c.queue_free()
	_first = null
	_beat_b = null
	_beat_c = null


func _show() -> void:
	_short = short
	_clear()
	match _page:
		"record":
			_page_record()
		"offer":
			_page_offer()
		_:
			_page_intro()
	subtitle_label.visible = false


func _exit_tree() -> void:
	if stage != null and is_instance_valid(stage):
		stage.call("release")


func _ask(what: String, data: Dictionary) -> void:
	last_request = {"what": what, "data": data}
	app.call("request", what, data)


## Stage on the left (the larger part), the text column on the right.
func _split(id: String) -> VBoxContainer:
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", T.S6)
	body.add_child(row)
	var i: Dictionary = rivals.info(id, district)
	stage = RivalStage.new()
	stage.name = "RivalStage"
	stage.call("setup", str(i["car"]), str(i["level"]), rivals.colour(id), reduced)
	stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.size_flags_stretch_ratio = 1.3
	stage.custom_minimum_size = Vector2(0, 160)
	row.add_child(stage)
	var card := Style.card(true)
	card.name = "TextCard"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var col: VBoxContainer = card.get_child(0)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", T.S3 if _short else T.S4)
	row.add_child(card)
	return col


func _page_intro() -> void:
	var id: String = rivals.rival_for(district)
	if id.is_empty():
		_empty("No rival yet", "Race the drivers of this district. The one who holds the biggest grudge becomes your rival.")
		return
	elapsed = 0.0 if not reduced else float(_beats["end"])
	var i: Dictionary = rivals.info(id, district)
	var col := _split(id)
	_beat_b = View.intro_who(i, _short)
	_beat_c = View.intro_record(i, _short)
	col.add_child(_beat_b)
	col.add_child(_beat_c)
	var go := Style.button("Race %s" % rivals.name_of(id), "primary", "play", true)
	go.name = "Race"
	go.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	go.custom_minimum_size.x = 240
	go.pressed.connect(func() -> void: _ask("rival_intro_done", {"driver": id, "district": district}))
	col.add_child(go)
	_first = go
	_apply_beats()


## Moves the intro on by dt seconds (called every frame; tests call it directly).
func advance(dt: float) -> void:
	if _page != "intro" or _beat_b == null:
		return
	elapsed = minf(elapsed + dt, float(_beats["end"]))
	_apply_beats()


## Any input: everything shows now. The camera keeps its slow move.
func skip() -> void:
	if intro_running():
		elapsed = float(_beats["end"])
		_apply_beats()


func _apply_beats() -> void:
	if _beat_b == null:
		return
	var f := float(_beats["fade"])
	_beat_b.modulate.a = 1.0 if reduced else clampf((elapsed - float(_beats["name_at"])) / f, 0.0, 1.0)
	_beat_c.modulate.a = 1.0 if reduced else clampf((elapsed - float(_beats["record_at"])) / f, 0.0, 1.0)


func _process(delta: float) -> void:
	advance(delta)


func _input(event: InputEvent) -> void:
	if not intro_running() or not is_visible_in_tree():
		return
	var hit := false
	if event is InputEventKey:
		hit = (event as InputEventKey).pressed and not (event as InputEventKey).echo
	elif event is InputEventMouseButton:
		hit = (event as InputEventMouseButton).pressed
	elif event is InputEventScreenTouch:
		hit = (event as InputEventScreenTouch).pressed
	elif event is InputEventJoypadButton:
		hit = (event as InputEventJoypadButton).pressed
	if hit:
		skip()


func _page_record() -> void:
	var list := make_list(body, T.S3)
	var rows: Array = rivals.standing(district)
	if rows.is_empty():
		_empty("No drivers here", "")
		return
	for i: Dictionary in rows:
		list.add_child(View.record_row(i))
	list.add_child(Style.text("Each time a driver takes you down their grudge grows by 25; each time you take them down, by 15. "
			+ "At 50 or more the driver is your rival.", "label", T.TEXT_2, true))
	var o: Dictionary = rivals.offer(district)
	if not o.is_empty():
		var b := Style.button("Grudge match with %s" % str(o["name"]), "primary", "flag_finish", true)
		b.name = "OpenOffer"
		b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		b.pressed.connect(func() -> void:
			_page = "offer"
			_show())
		body.add_child(b)
		_first = b


func _page_offer() -> void:
	var o: Dictionary = rivals.offer(district)
	if o.is_empty():
		_empty("No grudge to settle", "A grudge match opens when a driver of this district holds a grudge of 50 or more.")
		return
	var col := _split(str(o["driver"]))
	var box := View.offer_text(o, _short, func() -> void:
		_ask("race", rivals.match_config(district, str(args.get("car", "blade")), str(args.get("difficulty", "pro")),
				int(args.get("seed", 1)))), func() -> void: on_back())
	col.add_child(box)
	_first = box.find_child("Accept", true, false) as Control


func _empty(title: String, line: String) -> void:
	var made := SL.card(T.S3)
	var stack: VBoxContainer = made[1]
	stack.add_child(Style.text(title, "title"))
	if not line.is_empty():
		stack.add_child(Style.text(line, "body", T.TEXT_2, true))
	body.add_child(made[0])
