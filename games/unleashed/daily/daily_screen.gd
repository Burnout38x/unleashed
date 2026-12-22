extends "res://games/unleashed/ui/menus/screen.gd"
## The Daily Run on the menus (landscape): today's loaner in 3D on the garage stage, large, on the left;
## on the right its rating and stats, the place as a picture, what it pays, the days driven in a row and tomorrow's
## car under cover; Start at a normal width. Opened with args {"pay": ...} after a race it also says what was paid.
## Test and capture args: "profile", "unix", "day", "reduce_motion". The stage is freed with the screen.
## A missed day costs nothing: the run simply starts again.

const Data := preload("res://games/unleashed/ui/menus/game_data.gd")
const DailyRun := preload("res://games/unleashed/daily/daily_run.gd")
const RivalStage := preload("res://games/unleashed/rivals/ui/rival_stage.gd")
const Rating := preload("res://games/unleashed/rating/rating.gd")
const Roster := preload("res://games/unleashed/roster/roster.gd")
const Style := preload("res://games/unleashed/style/style.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const Glass := preload("res://games/unleashed/ui/hud/glass.gd")

## Where each stat's bar starts and ends (the roster's own range).
const STATS := [["Top speed", "top_kmh", 200.0, 252.0, "%d km/h"], ["Launch", "launch", 11.0, 14.0, "%.1f"],
		["Grip", "grip", 1.4, 1.7, "%.2f"], ["Braking", "brake", 16.0, 20.0, "%.1f"]]

var card := {}
var event := {}
var stage: Control = null
var _start: Button
var _row: BoxContainer
var _scroll: ScrollContainer
var _about: Control


## A bar from `from` to `to`: the share filled.
class Bar extends Control:
	var share := 0.0
	var colour := Color.WHITE

	func _init() -> void:
		custom_minimum_size = Vector2(0, 8)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.14))
		draw_rect(Rect2(Vector2.ZERO, Vector2(size.x * clampf(share, 0.0, 1.0), size.y)), colour)


## The place as a picture: its centre line, drawn to fit, with the start marked.
class Place extends Control:
	var points := PackedVector2Array()
	var colour := Color.WHITE

	func _init() -> void:
		custom_minimum_size = Vector2(0, 72)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func load_track(id: String) -> void:
		var f := FileAccess.get_file_as_string("res://games/unleashed/tracks/%s/track.json" % id)
		var parsed: Variant = JSON.parse_string(f)
		if not (parsed is Dictionary):
			return
		var centre: Array = (parsed as Dictionary).get("centre", [])
		var step := maxi(centre.size() / 180, 1)
		for i in range(0, centre.size(), step):
			var c: Array = centre[i]
			points.append(Vector2(float(c[0]), float(c[2])))
		queue_redraw()

	func _draw() -> void:
		if points.size() < 3:
			return
		var lo := points[0]
		var hi := points[0]
		for p in points:
			lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
			hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
		var span := hi - lo
		var pad := 6.0
		var k := minf((size.x - pad * 2.0) / maxf(span.x, 1.0), (size.y - pad * 2.0) / maxf(span.y, 1.0))
		var off := (size - span * k) * 0.5
		var out := PackedVector2Array()
		for p in points:
			out.append((p - lo) * k + off)
		out.append(out[0])
		draw_polyline(out, Color(colour, 0.35), 7.0, true)
		draw_polyline(out, colour, 2.5, true)
		draw_circle(out[0], 4.5, Color.WHITE)


func build() -> void:
	make_page("Daily Run", "One race a day, the same for everyone")
	var profile: Dictionary = args.get("profile", Data.profile_data())
	var unix := int(args.get("unix", DailyRun.now()))
	var day := int(args.get("day", DailyRun.today(profile.get("calendar", {}), unix)))
	event = DailyRun.event(day)
	card = DailyRun.card(profile, event, unix)
	var reduced := bool(args.get("reduce_motion", Glass.reduce_motion()))
	_row = BoxContainer.new()
	_row.name = "CardRow"
	_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_row.add_theme_constant_override("separation", T.S6)
	body.add_child(_row)
	var level := str(card["level"])
	stage = RivalStage.new()
	stage.name = "LoanerStage"
	stage.call("setup", str(card["car"]), level, _level_colour(level), reduced)
	stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.size_flags_stretch_ratio = 1.25
	stage.custom_minimum_size = Vector2(0, 160)
	_row.add_child(stage)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.0
	right.add_theme_constant_override("separation", T.S3)
	_row.add_child(right)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(_scroll)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", T.S3)
	_scroll.add_child(col)
	_fill(col, level, args.get("pay", {}))
	_start = Look.button("Race again, for fun" if bool(card["done"]) else "Start the Daily Run", Look.TEXT_ITEM, not bool(card["done"]), "play")
	_start.name = "Start"
	_start.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_start.custom_minimum_size = Vector2(260, 56)
	_start.pressed.connect(func() -> void: app.call("request", "race", DailyRun.config(event)))
	right.add_child(_start)


func _fill(col: VBoxContainer, level: String, pay: Dictionary) -> void:
	var tint := _level_colour(level)
	col.add_child(Look.text("%s · today's loaner" % DailyRun.date_text(str(card["date"])), "overline", Look.MUTED))
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", T.S3)
	var nm := Look.text(str(card["car_name"]), "headline", Look.WHITE)
	nm.name = "CarName"
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(nm)
	var rate := Style.number("%d" % Rating.rating(str(card["car"])), "title", tint)
	rate.name = "Rating"
	var rate_box := VBoxContainer.new()
	var cap := Look.text("Rating", "caption", Look.MUTED)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	rate_box.add_child(cap)
	rate_box.add_child(rate)
	rate_box.add_theme_constant_override("separation", 0)
	rate_box.size_flags_horizontal = Control.SIZE_SHRINK_END
	rate.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	name_row.add_child(rate_box)
	col.add_child(name_row)
	col.add_child(Look.text("%s · %s" % [level.capitalize(), "Hover" if card["drive"] == "hover" else "Wheels"], "label_strong", tint))
	var stats: Dictionary = (Roster.shared().call("car", str(card["car"])) as Dictionary)["stats"]
	for s: Array in STATS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", T.S3)
		var l := Look.text(s[0], "label", Look.MUTED)
		l.custom_minimum_size.x = 84
		row.add_child(l)
		var bar := Bar.new()
		bar.share = (float(stats[s[1]]) - float(s[2])) / (float(s[3]) - float(s[2]))
		bar.colour = tint
		row.add_child(bar)
		var v := Look.text(s[4] % float(stats[s[1]]), "label_strong", Look.WHITE)
		v.custom_minimum_size.x = 78
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(v)
		col.add_child(row)
	_about = Look.text("Yours for this race only. %s" % {"unlock": "Unlock only: a taste of a car you may not own yet.",
			"bought": "From the shop: a taste before you buy.", "starter": "A car you start with."}.get(str(card["route"]), ""), "label", Look.MUTED, true)
	_about.name = "About"
	col.add_child(_about)
	var place := Place.new()
	place.name = "PlacePicture"
	place.colour = Look.EMBER
	place.load_track(str(card["track"]))
	col.add_child(place)
	col.add_child(Look.text("%s · %d laps · %s rivals" % [Data.track_name(str(card["track"])), card["laps"], str(card["difficulty"]).capitalize()], "label_strong", Look.WHITE))
	var pay_text := "Pays once a day: 500 coins and 10 Embers."
	if bool(pay.get("paid", false)):
		pay_text = "Done: +%d coins, +%d Embers." % [pay["coins"], pay["embers"]]
	elif bool(card["done"]):
		pay_text = "Paid today. Resets in %s." % card["resets"]
	elif bool(pay.get("already", false)):
		pay_text = "Already paid today. This one was for fun."
	col.add_child(Look.text(pay_text, "label_strong", Look.TEAL if not bool(card["done"]) else Look.MUTED, true))
	if not bool(card["done"]):
		col.add_child(Look.text("Resets in %s" % card["resets"], "label", Look.MUTED))
	var st: Dictionary = card["streak"]
	var streak_text := "Drive it any day. Every day is a fresh start."
	if bool(st["driven_today"]):
		streak_text = "%d day%s in a row. Back tomorrow if you like." % [st["streak"], "" if int(st["streak"]) == 1 else "s"]
	elif bool(st["alive"]):
		streak_text = "%d day%s in a row so far. Today adds one." % [st["streak"], "" if int(st["streak"]) == 1 else "s"]
	var sr := Look.text(streak_text, "label", Look.WHITE, true)
	sr.name = "Streak"
	col.add_child(sr)
	var tm: Dictionary = card["tomorrow"]
	var tmr := Look.text("Tomorrow: a %s %s car, under cover." % [str(tm["level"]).capitalize(), "hover" if tm["drive"] == "hover" else "wheeled"], "label", Look.MUTED, true)
	tmr.name = "Tomorrow"
	col.add_child(tmr)


func first_focus() -> Control:
	return _start


func _level_colour(level: String) -> Color:
	return {"common": T.LEVEL_COMMON, "rare": T.LEVEL_RARE, "epic": T.LEVEL_EPIC, "legendary": T.LEVEL_LEGENDARY}.get(level, T.WHITE)


func _exit_tree() -> void:
	if stage != null and is_instance_valid(stage):
		stage.call("release")


func relayout(area: Vector2, narrow: bool) -> void:
	super.relayout(area, narrow)
	if _row != null:
		_row.vertical = narrow
	set_column(area, 1280.0)
