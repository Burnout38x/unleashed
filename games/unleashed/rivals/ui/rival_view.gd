extends RefCounted
## The text side of the rivals screens (landscape only), made from the style system and the story's small
## builders. The car on the other side is rival_stage.gd. Each builder takes what rivals.gd info() or
## offer() returns. No faces: the driver is the car and a mark with their initial.

const Style := preload("res://games/unleashed/style/style.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const SL := preload("res://games/unleashed/ui/story/story_look.gd")

const GRUDGE_MAX := 100.0


static func _col(gap: int) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", gap)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return v


## First beat of the intro: who they are and what they say.
static func intro_who(i: Dictionary, short: bool) -> Control:
	var box := _col(T.S2 if short else T.S3)
	box.name = "Who"
	box.add_child(Style.text("Your rival" if bool(i.get("is_rival", true)) else "Driver", "overline", T.EMBER))
	var n := Style.text(str(i["name"]), "headline" if short else "display")
	n.name = "Name"
	box.add_child(n)
	var meta := HBoxContainer.new()
	meta.add_theme_constant_override("separation", T.S3)
	meta.add_child(Style.level_badge(str(i["level"])))
	var s := Style.text("%s, in the %s" % [str(i["style"]), str(i["car_name"])], "body", T.TEXT_2)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	meta.add_child(s)
	box.add_child(meta)
	var quote := Style.text(str(i["line"]), "title_small" if short else "title", T.TEXT, true)
	quote.name = "Line"
	box.add_child(quote)
	return box


## Second beat: the record and the grudge.
static func intro_record(i: Dictionary, short: bool) -> Control:
	var box := _col(T.S2 if short else T.S3)
	box.name = "RecordBox"
	box.add_child(Style.divider())
	var rec := SL.fact("Record", str(i["record"]), "title")
	rec.name = "Record"
	box.add_child(rec)
	box.add_child(grudge_row(i))
	return box


static func grudge_row(i: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", T.S3)
	var lab := Style.text("Grudge", "label", T.TEXT_2)
	row.add_child(lab)
	var bar := Style.stat_bar(float(i["grudge"]) / GRUDGE_MAX)
	bar.name = "GrudgeBar"
	bar.custom_minimum_size = Vector2(T.S16 * 2, 8)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.set("colour", T.EMBER if int(i["grudge"]) >= 50 else T.TEXT_2)
	row.add_child(bar)
	var n := Style.number("%d of 100" % int(i["grudge"]), "label_strong")
	n.name = "GrudgeValue"
	row.add_child(n)
	return row


static func _count(label: String, value: int, colour: Color = T.TEXT) -> VBoxContainer:
	var v := _col(0)
	v.custom_minimum_size = Vector2(T.S20, 0)
	v.add_child(Style.number(str(value), "title", colour))
	v.add_child(Style.text(label, "caption", T.TEXT_2))
	return v


## The history with one rival: their takedowns of you, yours of them, times settled, the grudge, their car.
static func record_row(i: Dictionary) -> Control:
	var made := SL.card(T.S3)
	var card: PanelContainer = made[0]
	var stack: VBoxContainer = made[1]
	card.name = "Record_" + str(i["id"])
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", T.S4)
	top.add_child(SL.portrait(str(i["id"]), str(i["name"]), T.S10))
	var w := _col(0)
	w.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	w.alignment = BoxContainer.ALIGNMENT_CENTER
	w.add_child(Style.text(str(i["name"]), "title"))
	w.add_child(Style.text("%s, in the %s" % [str(i["style"]), str(i["car_name"])], "label", T.TEXT_2))
	top.add_child(w)
	top.add_child(_count("Took you down", int(i["theirs"]), T.EMBER if int(i["theirs"]) > int(i["mine"]) else T.TEXT))
	top.add_child(_count("You took down", int(i["mine"]), T.TEAL if int(i["mine"]) >= int(i["theirs"]) and int(i["mine"]) > 0 else T.TEXT))
	top.add_child(_count("Settled", int(i["settled"])))
	stack.add_child(top)
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", T.S4)
	var g := grudge_row(i)
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(g)
	if bool(i.get("is_rival", false)):
		bottom.add_child(Style.tag("Your rival", T.EMBER))
	elif int(i["settled"]) > 0 and int(i["grudge"]) < 50:
		bottom.add_child(Style.tag("Settled", T.TEAL))
	stack.add_child(bottom)
	return card


## The Grudge match offer: the best of three drawn as three sprints, the prize, the paint, the buttons.
static func offer_text(o: Dictionary, short: bool, on_accept: Callable, on_decline: Callable) -> Control:
	var box := _col(T.S2 if short else T.S4)
	box.name = "OfferBox"
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.add_child(Style.text("Grudge match", "overline", T.EMBER))
	var h := Style.text("Settle it with %s" % str(o["name"]), "headline" if short else "display", T.TEXT, true)
	h.name = "Name"
	box.add_child(h)
	var q := Style.text(str(o["line"]), "title_small" if short else "title", T.TEXT, true)
	q.name = "Line"
	if not short:
		box.add_child(q)
	var best := HBoxContainer.new()
	best.name = "BestOfThree"
	best.add_theme_constant_override("separation", T.S3)
	for k in int(o["sprints"]):
		if short:
			best.add_child(Style.tag("Sprint %d" % (k + 1), T.EMBER if k < int(o["wins_needed"]) else T.WHITE))
			continue
		var c := SL.card(0)
		var cs: VBoxContainer = c[1]
		cs.alignment = BoxContainer.ALIGNMENT_CENTER
		cs.add_child(Style.number(str(k + 1), "title", T.EMBER if k < int(o["wins_needed"]) else T.TEXT))
		cs.add_child(Style.text("Sprint", "caption", T.TEXT_2))
		(c[0] as Control).custom_minimum_size = Vector2(T.S20, 0)
		best.add_child(c[0])
	var rule := Style.text("Best of %d. Win %d to settle the grudge." % [int(o["sprints"]), int(o["wins_needed"])],
			"body", T.TEXT_2, true)
	rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rule.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if short:
		var tags := Style.text("Best of %d, win %d to settle." % [int(o["sprints"]), int(o["wins_needed"])], "label", T.TEXT_2)
		tags.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		best.add_child(tags)
	else:
		best.add_child(rule)
	box.add_child(best)
	var prize := HBoxContainer.new()
	prize.name = "Prize"
	prize.add_theme_constant_override("separation", T.S6)
	var p1 := _col(2)
	p1.add_child(Style.text("Prize", "overline", T.TEXT_2))
	var coins := HBoxContainer.new()
	coins.add_theme_constant_override("separation", T.S4)
	coins.add_child(SL.icon_value("coin", SL.commas(int(o["coins"]))))
	coins.add_child(SL.icon_value("ember", str(int(o["embers"]))))
	p1.add_child(coins)
	prize.add_child(p1)
	prize.add_child(SL.fact("Paint reward", "%s paint" % str(o["name"]) if not bool(o["repeat"]) else "Already yours"))
	prize.add_child(SL.fact("Their car", str(o["car_name"])))
	box.add_child(prize)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", T.S3)
	var go := Style.button("Accept the match", "primary", "play", true)
	go.name = "Accept"
	go.custom_minimum_size.x = 240
	go.pressed.connect(on_accept)
	var no := Style.button("Not now", "ghost")
	no.name = "Decline"
	no.pressed.connect(on_decline)
	buttons.add_child(go)
	buttons.add_child(no)
	box.add_child(buttons)
	return box
