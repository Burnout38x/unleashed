extends "res://games/unleashed/ui/menus/screen.gd"
## Story: The Ten Seats (DESIGN.md 5A). One menu screen with its own pages:
##   ladder   the ten seats (who holds each, which you have taken) and the five chapters
##   chapter  a chapter's eight missions with their stars
##   brief    one mission: brief, radio, objective, place, cap, stars, rewards, car, Start
##   result   what the last story race earned: stars, pay, seat, radio, what next
## Back (B, Backspace, the Back button) steps back through the pages, then
## leaves the screen. Start asks the menus for a race: app.request("race", config).
## Opened with args {"page": "result"} after a story race, {"page": "brief",
## "mission": id} or {"page": "chapter", "chapter": n}; "story" may pass a
## story/story.gd instance (tests), else the shared one.

const StoryScript := preload("res://games/unleashed/story/story.gd")
const SL := preload("res://games/unleashed/ui/story/story_look.gd")
const Style := preload("res://games/unleashed/style/style.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const RatingStrip := preload("res://games/unleashed/rating/rating_strip.gd")
const Motion := preload("res://games/unleashed/style/motion.gd")

## Widest content column (dp).
const COLUMN := 1180.0
## Width of the side column on wide screens (dp).
const SIDE := 380.0

var story: RefCounted
var _pages: Array = []
var _strip: RatingStrip
var _holder: VBoxContainer
var _first: Control
var _narrow := false
var _built_narrow := false
var _built_short := false
var _area := Vector2(1280, 720)
## Brief choices.
var _difficulty := "pro"
var _car := ""
var _rewards: VBoxContainer
## Set by tests: what the last Start asked for.
var last_request := {}


func build() -> void:
	story = args.get("story", null)
	if story == null:
		story = StoryScript.shared()
	make_page("The Ten Seats", "")
	_holder = VBoxContainer.new()
	_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_holder.add_theme_constant_override("separation", T.S4)
	body.add_child(_holder)
	_pages = [{"page": "ladder"}]
	var start := str(args.get("page", "ladder"))
	var run: Variant = story.get("run")
	if run != null:
		var cfg: Dictionary = run.get("config")
		_difficulty = str(cfg.get("difficulty", _difficulty))
		_car = "" if bool(cfg.get("player_loaner", false)) else str(cfg.get("player_car", ""))
	match start:
		"result":
			var o: Dictionary = story.get("last_outcome")
			if not o.is_empty():
				_pages.append({"page": "chapter", "chapter": int(o.get("chapter", 1))})
			_pages.append({"page": "result"})
		"brief":
			var id := str(args.get("mission", story.call("next_mission")))
			_pages.append({"page": "chapter", "chapter": int(story.call("mission", id).get("chapter", 1))})
			_pages.append({"page": "brief", "mission": id})
		"chapter":
			_pages.append({"page": "chapter", "chapter": int(args.get("chapter", 1))})
	_show(false)


func first_focus() -> Control:
	return _first if _first != null and is_instance_valid(_first) else back_button


func on_back() -> void:
	if _pages.size() > 1:
		_pages.pop_back()
		_show(true)
	else:
		app.call("back")


func refresh() -> void:
	_show(false)


func relayout(area: Vector2, narrow: bool) -> void:
	super.relayout(area, narrow)
	_area = area
	_narrow = narrow
	if not narrow:
		set_column(area, COLUMN)
	if (narrow != _built_narrow or _short_area() != _built_short) and _holder != null:
		_show(false)


## Opens a page on top (Back returns).
func open_page(page: Dictionary) -> void:
	_pages.append(page)
	_show(true)


func current_page() -> String:
	return str((_pages.back() as Dictionary).get("page", "ladder"))


func _show(focus: bool) -> void:
	_built_narrow = _narrow
	_built_short = _short_area()
	for c in _holder.get_children():
		_holder.remove_child(c)
		c.queue_free()
	_first = null
	_rewards = null
	var page: Dictionary = _pages.back()
	match str(page["page"]):
		"chapter":
			_page_chapter(int(page.get("chapter", 1)))
		"brief":
			_page_brief(str(page.get("mission", "")))
		"result":
			_page_result()
		_:
			_page_ladder()
	subtitle_label.visible = not subtitle_label.text.is_empty()
	Motion.enter(_holder, T.S2, T.SCREEN)
	if focus and _first != null:
		var f := _first
		(func() -> void:
			if is_instance_valid(f) and f.is_visible_in_tree():
				f.grab_focus()).call_deferred()


# --- Ladder --------------------------------------------------------------------------

func _page_ladder() -> void:
	title_label.text = "The Ten Seats"
	subtitle_label.text = "%d of 10 seats · %d of %d stars" % [int(story.call("seats_taken")), int(story.call("total_stars")),
			(story.call("order") as Array).size() * 3]
	var chapters_box: VBoxContainer
	var ladder_box: VBoxContainer
	if _narrow:
		var list := make_list(_holder, T.S3)
		chapters_box = list
		ladder_box = list
	else:
		var split := HBoxContainer.new()
		split.size_flags_vertical = Control.SIZE_EXPAND_FILL
		split.add_theme_constant_override("separation", T.S8)
		_holder.add_child(split)
		var left := VBoxContainer.new()
		left.custom_minimum_size = Vector2(SIDE, 0)
		left.size_flags_vertical = Control.SIZE_EXPAND_FILL
		split.add_child(left)
		ladder_box = make_list(left, T.S1)
		var right := VBoxContainer.new()
		right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		right.size_flags_vertical = Control.SIZE_EXPAND_FILL
		split.add_child(right)
		chapters_box = make_list(right, T.S3)
	var next := str(story.call("next_mission"))
	if not next.is_empty():
		var m: Dictionary = story.call("mission", next)
		var go := Style.button("Continue: %s" % str(m.get("title", "")), "primary", "play", true)
		go.name = "Continue"
		go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		go.pressed.connect(func() -> void:
			_pages.append({"page": "chapter", "chapter": int(m.get("chapter", 1))})
			open_page({"page": "brief", "mission": next}))
		chapters_box.add_child(go)
		_first = go
	for n: int in story.call("chapter_ids"):
		var card := _chapter_card(n)
		chapters_box.add_child(card)
		if _first == null:
			_first = card
	var again := Style.list_row("The borrowed night", "Replay the opening", "", "play", true)
	again.name = "Prologue"
	again.pressed.connect(func() -> void: app.call("request", "prologue", {"replay": true}))
	chapters_box.add_child(again)
	ladder_box.add_child(SL.heading("The ladder"))
	var rows: Array = (story.call("seats") as Array).duplicate()
	rows.reverse()
	for s: Dictionary in rows:
		ladder_box.add_child(_seat_row(s))


func _seat_row(s: Dictionary) -> Button:
	var taken := bool(s["taken"])
	var b := Style.list_row("", "", "", "", false)
	b.name = "Seat%d" % int(s["seat"])
	b.custom_minimum_size = Vector2(0, T.TAP_MIN + T.S1)
	var row: HBoxContainer = b.get_child(0)
	for c in row.get_children():
		row.remove_child(c)
		c.queue_free()
	var num := Style.number(str(int(s["seat"])), "title", T.EMBER if taken else T.TEXT_2)
	num.custom_minimum_size = Vector2(T.S8, 0)
	num.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	num.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(num)
	var words := VBoxContainer.new()
	words.add_theme_constant_override("separation", 0)
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.add_child(Style.text("You" if taken else str(s["name"]), "body_strong"))
	var line := ("Taken from %s" % str(s["name"])) if taken else ("Chapter %d" % int(s["chapter"]))
	words.add_child(Style.text(line, "caption", T.TEXT_2))
	row.add_child(words)
	if taken:
		row.add_child(Style.tag("Yours", T.TEAL))
	else:
		var lock := Style.icon("lock", T.ICON, T.TEXT_3)
		lock.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(lock)
	b.set_meta("style_row_title", "Seat %d" % int(s["seat"]))
	b.accessibility_name = "Seat %d, %s" % [int(s["seat"]), line if taken else str(s["name"])]
	var ch := int(s["chapter"])
	b.pressed.connect(func() -> void: open_page({"page": "chapter", "chapter": ch}))
	_fit_button(b)
	return b


func _chapter_card(n: int) -> Button:
	var ch: Dictionary = story.call("chapter", n)
	var open := bool(story.call("chapter_open", n))
	var b := Style.card_button()
	b.name = "Chapter%d" % n
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.padding = Vector4(T.S4, T.S4, T.S4, T.S4)
	var stack: VBoxContainer = b.get_child(0)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", T.S3)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var over := Style.text("Chapter %d" % n, "overline", T.EMBER if open else T.TEXT_2)
	over.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	over.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(over)
	top.add_child(SL.icon_value("star", "%d / %d" % [int(story.call("chapter_stars", n)), (ch.get("missions", []) as Array).size() * 3],
			T.WHITE if int(story.call("chapter_stars", n)) > 0 else T.TEXT_2))
	stack.add_child(top)
	stack.add_child(Style.text(str(ch.get("title", "")), "title", T.TEXT if open else T.TEXT_2))
	var facts := HBoxContainer.new()
	facts.add_theme_constant_override("separation", T.S3)
	facts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	facts.add_child(Style.level_badge(str(ch.get("cap", "common"))))
	var names: Array = []
	for p: String in ch.get("places", []):
		names.append(story.call("place_name", p))
	var where := Style.text(", ".join(names), "label", T.TEXT_2)
	where.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	where.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	facts.add_child(where)
	stack.add_child(facts)
	var status := ""
	var colour := T.TEXT_2
	if not open:
		status = "Opens with district %d" % int(ch.get("district", n))
	elif bool(story.call("chapter_done", n)):
		status = "Boss beaten: %s" % str(story.call("driver_name", str(ch.get("boss", ""))))
		colour = T.TEAL
	else:
		var nid := _chapter_next(n)
		if not nid.is_empty():
			status = "Next: %s" % str(story.call("mission", nid).get("title", ""))
			colour = T.EMBER
	if not status.is_empty():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", T.S2)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if not open:
			row.add_child(Style.icon("lock", T.ICON, T.TEXT_2))
		row.add_child(Style.text(status, "label_strong", colour))
		stack.add_child(row)
	b.set_meta("style_row_title", str(ch.get("title", "")))
	b.pressed.connect(func() -> void: open_page({"page": "chapter", "chapter": n}))
	stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stack.offset_left = b.padding.x
	stack.offset_top = b.padding.y
	stack.offset_right = -b.padding.z
	stack.offset_bottom = -b.padding.w
	_fit_button(b)
	return b


# --- Chapter -------------------------------------------------------------------------

func _page_chapter(n: int) -> void:
	var ch: Dictionary = story.call("chapter", n)
	story.call("mark_seen", "chapter_%d" % n)
	title_label.text = str(ch.get("title", ""))
	subtitle_label.text = "Chapter %d · %s cap · %d of %d stars" % [n, T.LEVEL_NAMES.get(str(ch.get("cap", "")), ""),
			int(story.call("chapter_stars", n)), (ch.get("missions", []) as Array).size() * 3]
	var list := make_list(_holder, T.S2)
	var intro := Style.text(str(ch.get("intro", "")), "body", T.TEXT_2, true)
	list.add_child(intro)
	if not bool(story.call("chapter_open", n)):
		list.add_child(coming_note("This chapter opens when career district %d opens." % int(ch.get("district", n))))
	var next := _chapter_next(n)
	var req := 0
	for id: String in ch.get("missions", []):
		var m: Dictionary = story.call("mission", id)
		if str(m.get("slot", "")) == "required":
			req += 1
		var row := _mission_row(m, req, id == next)
		list.add_child(row)
		if _first == null or (id == next):
			_first = row


func _mission_row(m: Dictionary, req: int, is_next: bool) -> Button:
	var id := str(m["id"])
	var open := bool(story.call("mission_open", id))
	var playable := bool(story.call("playable", id))
	var slot := str(m.get("slot", ""))
	var b := Style.list_row("", "", "", "", true)
	b.name = "Mission_" + id
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 72)
	var row: HBoxContainer = b.get_child(0)
	var chev: Control = row.get_child(row.get_child_count() - 1)
	for c in row.get_children():
		if c != chev:
			row.remove_child(c)
			c.queue_free()
	if is_next:
		row.add_child(Style.slit(3, T.EMBER))
		(row.get_child(row.get_child_count() - 1) as Control).custom_minimum_size = Vector2(3, 0)
	var mark: Control
	if slot == "boss":
		mark = Style.icon("trophy", T.ICON, T.WHITE if open else T.TEXT_3)
	elif slot == "optional":
		mark = Style.icon("plus", T.ICON, T.WHITE if open else T.TEXT_3)
	else:
		var num := Style.number(str(req), "title", T.WHITE if open else T.TEXT_3)
		num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		mark = num
	mark.custom_minimum_size = Vector2(T.S8, T.S8)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(mark)
	var words := VBoxContainer.new()
	words.add_theme_constant_override("separation", 2)
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", T.S2)
	title_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t := Style.text(str(m.get("title", "")), "body_strong", T.TEXT if open else T.TEXT_2)
	title_row.add_child(t)
	if slot == "optional":
		title_row.add_child(Style.tag("Optional", T.WHITE))
	elif slot == "boss":
		title_row.add_child(Style.tag("Boss", T.EMBER))
	words.add_child(title_row)
	var detail := "%s · %s" % [str(story.call("type_name", str(m["type"]))), str(story.call("place_name", str(m.get("place", ""))))]
	var line := Style.text(detail, "label", T.TEXT_2, _narrow)
	if not _narrow:
		line.clip_text = true
		line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	words.add_child(line)
	var state := ""
	if not open:
		state = str(story.call("lock_reason", id))
	elif not playable:
		state = str(story.call("coming_text", id))
	if not state.is_empty():
		var s := Style.text(state, "caption", T.TEAL if open else T.TEXT_2, _narrow)
		if not _narrow:
			s.clip_text = true
			s.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		words.add_child(s)
	row.add_child(words)
	var right: Control = null
	if not open:
		right = Style.icon("lock", T.ICON, T.TEXT_3)
	elif _narrow:
		words.add_child(SL.stars(int(story.call("stars", id)), 20))
	else:
		right = SL.stars(int(story.call("stars", id)), T.ICON)
	if right != null:
		right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(right)
	row.move_child(chev, row.get_child_count() - 1)
	b.set_meta("style_row_title", str(m.get("title", "")))
	b.accessibility_name = "%s, %s" % [str(m.get("title", "")), detail]
	b.pressed.connect(func() -> void: open_page({"page": "brief", "mission": id}))
	_fit_button(b)
	return b


# --- Brief ---------------------------------------------------------------------------

func _page_brief(id: String) -> void:
	var m: Dictionary = story.call("mission", id)
	var n := int(m.get("chapter", 1))
	var slot := str(m.get("slot", ""))
	title_label.text = str(m.get("title", ""))
	var which := "Boss race" if slot == "boss" else ("Optional" if slot == "optional" else "Mission %d" % _required_index(id))
	subtitle_label.text = "Chapter %d · Boss race" % n if slot == "boss" else \
			"Chapter %d · %s · %s" % [n, which, str(story.call("type_name", str(m["type"])))]
	var main := VBoxContainer.new()
	main.add_theme_constant_override("separation", T.S4)
	var side := VBoxContainer.new()
	side.add_theme_constant_override("separation", T.S4)
	if _narrow:
		var list := make_list(_holder, T.S4)
		list.add_child(main)
		list.add_child(side)
		main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		var list := make_list(_holder, T.S4)
		var split := HBoxContainer.new()
		split.add_theme_constant_override("separation", T.S6)
		list.add_child(split)
		main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		split.add_child(main)
		side.custom_minimum_size = Vector2(SIDE, 0)
		split.add_child(side)
	# The brief and the radio.
	for line: String in m.get("brief", []):
		main.add_child(Style.text(line, "body", T.TEXT, true))
	var radio: Array = story.call("radio_before", id)
	if not radio.is_empty():
		var rc: Array = SL.card(T.S4)
		rc[1].add_child(SL.heading("Radio"))
		var shown: Array = []
		for line: Array in radio:
			var row := SL.radio_line(line)
			rc[1].add_child(row)
			shown.append(row)
		main.add_child(rc[0])
		Motion.stagger(shown)
	var oc: Array = SL.card(T.S3)
	oc[1].add_child(SL.heading("Objective"))
	var orow := HBoxContainer.new()
	orow.add_theme_constant_override("separation", T.S3)
	var oi := Style.icon("target", T.ICON, T.WHITE)
	oi.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	orow.add_child(oi)
	var ot := Style.text(str(story.call("objective_text", id)), "body_strong", T.TEXT, true)
	ot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	orow.add_child(ot)
	oc[1].add_child(orow)
	if str(m["type"]) == "boss":
		var sr: Dictionary = story.call("series", id)
		if int(sr["won"]) + int(sr["lost"]) > 0:
			oc[1].add_child(Style.text("Series so far: %d to %d" % [int(sr["won"]), int(sr["lost"])], "label_strong", T.TEAL))
		var moves: Array = m.get("boss_moves", [])
		for i in moves.size():
			oc[1].add_child(Style.text("Heat %d. %s." % [i + 1, str(moves[i])], "label", T.TEXT_2, true))
	main.add_child(oc[0])
	var sc: Array = SL.card(T.S3)
	sc[1].add_child(SL.heading("Stars"))
	var texts: Array = story.call("star_texts", id)
	var held := int(story.call("stars", id))
	for i in texts.size():
		var srow := HBoxContainer.new()
		srow.add_theme_constant_override("separation", T.S3)
		srow.add_child(SL.star(i < held))
		var st := Style.text(str(texts[i]), "body", T.TEXT, true)
		st.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		srow.add_child(st)
		sc[1].add_child(srow)
	main.add_child(sc[0])
	# The facts, rewards and choices.
	var dc: Array = SL.card(T.S4)
	dc[1].add_child(SL.heading("Where and how"))
	var place := str(m.get("place", ""))
	var here := str(story.call("mission_place", id))
	var where := str(story.call("place_name", place))
	if not here.is_empty() and here != place:
		where = "%s, run at %s until it opens" % [where, str(story.call("place_name", here))]
	dc[1].add_child(SL.fact("Place", "%s · %s" % [where, str(story.call("layout_text", id))]))
	var rules := HBoxContainer.new()
	rules.add_theme_constant_override("separation", T.S3)
	rules.add_child(Style.level_badge(str(m.get("level_cap", "common"))))
	var rt := Style.text("%s · skills on" % str(story.call("drive_text", str(m.get("drive_rule", "any")))), "label", T.TEXT_2)
	rt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rules.add_child(rt)
	var rules_box := VBoxContainer.new()
	rules_box.add_theme_constant_override("separation", T.S1)
	rules_box.add_child(Style.text("Level cap", "overline", T.TEXT_2))
	rules_box.add_child(rules)
	dc[1].add_child(rules_box)
	var d := str(m.get("driver", ""))
	if not d.is_empty():
		dc[1].add_child(SL.fact("Seat holder" if m.has("seat") else "Driver", str(story.call("driver_name", d))))
	side.add_child(dc[0])
	var wc: Array = SL.card(T.S3)
	wc[1].add_child(SL.heading("Rewards"))
	_rewards = VBoxContainer.new()
	_rewards.add_theme_constant_override("separation", T.S2)
	wc[1].add_child(_rewards)
	side.add_child(wc[0])
	# The action bar stays in view: the rating strip (car, race rating, your car's rating, the verdict)
	# beside Start, so a player never starts a race without seeing it.
	var open := bool(story.call("mission_open", id))
	var playable := bool(story.call("playable", id))
	var start := Style.button("Start", "primary", "play", true)
	start.name = "Start"
	start.custom_minimum_size = Vector2(132 if _short_area() else 200, T.CONTROL_H if _short_area() else T.CONTROL_H_LARGE)
	var bar := BoxContainer.new()
	bar.name = "ActionBar"
	bar.vertical = _narrow
	bar.add_theme_constant_override("separation", T.S3 if _short_area() else T.S4)
	_holder.add_child(bar)
	bar.add_child(_build_strip(id))
	if not open or not playable:
		var why: Array = []
		if not open:
			why.append(str(story.call("lock_reason", id)) + ".")
		if not playable:
			why.append(str(story.call("coming_text", id)) + ".")
		var note := coming_note(" ".join(why))
		note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_holder.add_child(note)
		_holder.move_child(note, bar.get_index())
		start.disabled = true
		start.focus_mode = Control.FOCUS_NONE
		_first = _strip.prev
	else:
		start.pressed.connect(func() -> void: _start(id))
		_first = start
	if _narrow:
		start.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	start.size_flags_vertical = Control.SIZE_SHRINK_END
	bar.add_child(start)
	_show_car(id)


func _short_area() -> bool:
	return _area.y < T.SHORT_HEIGHT


## The rating strip is the shared widget (rating/rating_strip.gd), the same one Career uses.
func _build_strip(id: String) -> Control:
	_strip = RatingStrip.new()
	_strip.setup(_narrow, _short_area())
	_strip.step_requested.connect(func(dir: int) -> void: _step_car(id, dir))
	return _strip


## The chapter's next mission: required ones first, as the story suggests them.
func _chapter_next(n: int) -> String:
	var ids: Array = story.call("chapter", n).get("missions", [])
	for pass_ in 2:
		for id: String in ids:
			var optional := str(story.call("mission", id).get("slot", "")) == "optional"
			if bool(story.call("mission_open", id)) and not bool(story.call("complete", id)) and (pass_ == 1 or not optional):
				return id
	return ""


## The style's content buttons do not grow with their content on their own:
## keep the button at least as tall as what is inside it.
static func _fit_button(b: Button) -> void:
	var content: Control = b.get_child(0)
	var pad: Vector4 = b.get("padding")
	var fit := func() -> void:
		if is_instance_valid(b) and is_instance_valid(content):
			b.custom_minimum_size.y = maxf(float(T.TAP_MIN), content.get_combined_minimum_size().y + pad.y + pad.w)
	content.minimum_size_changed.connect(fit)
	content.resized.connect(fit)
	fit.call()


func _required_index(id: String) -> int:
	var m: Dictionary = story.call("mission", id)
	var i := 0
	for other: String in story.call("chapter", int(m.get("chapter", 1))).get("missions", []):
		if str(story.call("mission", other).get("slot", "")) == "required":
			i += 1
		if other == id:
			return i
	return i


func _choice(id: String) -> Array:
	return story.call("choose_car", id, _car)


func _show_car(id: String) -> void:
	var pick := _choice(id)
	var car := str(pick[0])
	_fill_rating(id)
	_fill_rewards(id)


func _step_car(id: String, dir: int) -> void:
	var cars: Array = (story.call("fitting_cars", id) as Array).duplicate()
	var loaner := str(story.call("loaner", id))
	if not loaner.is_empty() and not cars.has(loaner):
		cars.append(loaner)
	if cars.is_empty():
		return
	var now := str(_choice(id)[0])
	var i := cars.find(now)
	_car = str(cars[posmod(i + dir, cars.size())])
	_show_car(id)


## Fills the strip: the car, the race's rating, the car's, the verdict (words, symbol, colour) and the next step.
func _fill_rating(id: String) -> void:
	if _strip == null or not is_instance_valid(_strip):
		return
	var pick := _choice(id)
	var v: Dictionary = story.call("race_view", id, str(pick[0]), bool(pick[1]))
	if not v.is_empty():
		_difficulty = str(v["difficulty"])
	var car := str(pick[0])
	var lv := str(story.call("_level_of", car))
	_strip.fill(v, car, str(story.call("car_name", car)), "Loaner, pays 80%" if bool(pick[1]) else "Your car", lv)


func _fill_rewards(id: String) -> void:
	if _rewards == null or not is_instance_valid(_rewards):
		return
	for c in _rewards.get_children():
		_rewards.remove_child(c)
		c.queue_free()
	var pick := _choice(id)
	var r: Dictionary = story.call("reward_preview", id, _difficulty, bool(pick[1]))
	if r.is_empty():
		return
	var done := bool(story.call("complete", id))
	var pay := HBoxContainer.new()
	pay.add_theme_constant_override("separation", T.S6)
	var share := float(r["replay"]) if done else 1.0
	pay.add_child(SL.icon_value("coin", SL.commas(roundi(int(r["coins"]) * share))))
	pay.add_child(SL.icon_value("ember", SL.commas(roundi(int(r["embers"]) * share))))
	_rewards.add_child(pay)
	var lines: Array = []
	lines.append("Replays pay half." if done else "First completion.")
	lines.append("Each new star adds %d coins and %d Embers." % [int(r["star_coins"]), int(r["star_embers"])])
	if bool(r["paint"]):
		var m: Dictionary = story.call("mission", id)
		lines.append("Winning settles the grudge with %s and earns their paint." % str(story.call("driver_name", str(m.get("driver", "")))))
	if bool(r["tint"]):
		lines.append("The tenth seat light blade tint, never sold.")
	for l: String in lines:
		_rewards.add_child(Style.text(l, "label", T.TEXT_2, true))


func _start(id: String) -> void:
	var pick := _choice(id)
	var cfg: Dictionary = story.call("begin", id, {"car": str(pick[0])})
	if cfg.is_empty():
		app.call("notice", "Not yet", str(story.get("last_error")))
		return
	last_request = cfg
	app.call("request", "race", cfg)


# --- Result --------------------------------------------------------------------------

func _page_result() -> void:
	var o: Dictionary = story.get("last_outcome")
	if o.is_empty():
		title_label.text = "Result"
		subtitle_label.text = ""
		var list0 := make_list(_holder)
		list0.add_child(Style.text("No story race has finished yet.", "body", T.TEXT_2, true))
		return
	var id := str(o["mission"])
	var m: Dictionary = story.call("mission", id)
	var state := str(o.get("state", ""))
	title_label.text = {"won": "Mission complete", "failed": "Mission failed", "heat_won": "Heat won", "heat_lost": "Heat lost"}.get(state, "Result")
	subtitle_label.text = "%s · Chapter %d" % [str(m.get("title", "")), int(m.get("chapter", 1))]
	var main := VBoxContainer.new()
	main.add_theme_constant_override("separation", T.S4)
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var side := VBoxContainer.new()
	side.add_theme_constant_override("separation", T.S4)
	var list := make_list(_holder, T.S4)
	if _narrow:
		list.add_child(main)
		list.add_child(side)
		side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		var split := HBoxContainer.new()
		split.add_theme_constant_override("separation", T.S6)
		list.add_child(split)
		split.add_child(main)
		side.custom_minimum_size = Vector2(SIDE, 0)
		split.add_child(side)
	var decided := bool(o.get("decided", true))
	var sc: Array = SL.card(T.S4, state == "won")
	if decided:
		sc[1].add_child(SL.heading("Stars"))
		sc[1].add_child(SL.stars(int(o.get("stars", 0)), T.S12))
		var texts: Array = story.call("star_texts", id)
		var flags: Array = o.get("star_flags", [])
		for i in texts.size():
			var got := i < flags.size() and bool(flags[i])
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", T.S3)
			row.add_child(Style.icon("check" if got else "minus", T.ICON, T.WHITE if got else T.TEXT_3))
			var t := Style.text(str(texts[i]), "body", T.TEXT if got else T.TEXT_2, true)
			t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(t)
			sc[1].add_child(row)
		if state == "failed" and not str(o.get("reason", "")).is_empty():
			sc[1].add_child(Style.text(_sentence(str(o["reason"])), "label", T.TEXT_2, true))
	else:
		var sr: Dictionary = o.get("series", {})
		sc[1].add_child(SL.heading("Series"))
		sc[1].add_child(Style.number("%d to %d" % [int(sr.get("won", 0)), int(sr.get("lost", 0))], "headline"))
		sc[1].add_child(Style.text("First to two heats takes the seat.", "label", T.TEXT_2, true))
	main.add_child(sc[0])
	var radio: Array = o.get("radio", [])
	if not radio.is_empty():
		var rc: Array = SL.card(T.S4)
		rc[1].add_child(SL.heading("Radio"))
		var shown: Array = []
		for line: Array in radio:
			var row := SL.radio_line(line)
			rc[1].add_child(row)
			shown.append(row)
		main.add_child(rc[0])
		Motion.stagger(shown)
	var seat := int(o.get("seat", 0))
	if seat > 0:
		var seat_card: Array = SL.card(T.S2, true)
		seat_card[1].add_child(Style.slit(T.S8))
		seat_card[1].add_child(Style.text("Seat %d is yours" % seat, "headline"))
		var holder := ""
		for s: Dictionary in story.call("seats"):
			if int(s["seat"]) == seat:
				holder = str(s["name"])
		seat_card[1].add_child(Style.text("Taken from %s. %d of 10 seats." % [holder, int(story.call("seats_taken"))], "body", T.TEXT_2, true))
		side.add_child(seat_card[0])
	var pc: Array = SL.card(T.S3)
	pc[1].add_child(SL.heading("Earned"))
	var paid: Dictionary = o.get("paid", {})
	var pay := HBoxContainer.new()
	pay.add_theme_constant_override("separation", T.S6)
	pay.add_child(SL.icon_value("coin", "+" + SL.commas(int(paid.get("coins", 0)))))
	pay.add_child(SL.icon_value("ember", "+" + SL.commas(int(paid.get("embers", 0)))))
	pc[1].add_child(pay)
	if int(o.get("new_stars", 0)) > 0:
		pc[1].add_child(Style.text("%d new star%s." % [int(o["new_stars"]), "" if int(o["new_stars"]) == 1 else "s"], "label", T.TEXT_2))
	elif state == "won" and not bool(o.get("first", false)):
		pc[1].add_child(Style.text("A replay pays half.", "label", T.TEXT_2))
	elif state != "won":
		pc[1].add_child(Style.text("Nothing is paid until the mission is won.", "label", T.TEXT_2, true))
	side.add_child(pc[0])
	# Actions: in a row, or stacked with the main one first on a phone.
	var bar: BoxContainer = VBoxContainer.new() if _narrow else HBoxContainer.new()
	bar.add_theme_constant_override("separation", T.S2 if _narrow else T.S3)
	bar.alignment = BoxContainer.ALIGNMENT_END
	_holder.add_child(bar)
	var next := str(o.get("next", ""))
	var main_label := "Try again"
	var main_act := func() -> void: _again(id)
	if not decided:
		main_label = "Next heat"
	elif state == "won" and not next.is_empty() and next != id:
		main_label = "Next: %s" % str(story.call("mission", next).get("title", ""))
		main_act = func() -> void:
			_pages.pop_back()
			var nm: Dictionary = story.call("mission", next)
			if not _pages.is_empty() and int((_pages.back() as Dictionary).get("chapter", 0)) != int(nm.get("chapter", 0)):
				_pages.pop_back()
				_pages.append({"page": "chapter", "chapter": int(nm.get("chapter", 1))})
			open_page({"page": "brief", "mission": next})
	elif state == "won":
		main_label = "Chapter"
		main_act = func() -> void: on_back()
	var chapter := Style.button("Chapter", "secondary", "", true)
	chapter.name = "ToChapter"
	chapter.pressed.connect(on_back)
	var again := Style.button("Replay" if state == "won" else "Try again", "secondary", "restart", true)
	again.name = "Again"
	again.pressed.connect(func() -> void: _again(id))
	var go := Style.button(main_label, "primary", "play" if main_label != "Chapter" else "", true)
	go.name = "Go"
	go.pressed.connect(main_act)
	if _narrow:
		for b: Button in [chapter, again, go]:
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.custom_minimum_size.x = 0
	var buttons: Array = []
	if main_label != "Chapter":
		buttons.append(chapter)
	if main_label != "Try again" and main_label != "Next heat":
		buttons.append(again)
	buttons.append(go)
	if _narrow:
		buttons.reverse()
	for b: Button in buttons:
		bar.add_child(b)
	for b: Button in [chapter, again]:
		if not buttons.has(b):
			b.queue_free()
	_first = go


func _again(id: String) -> void:
	_start(id)


static func _sentence(s: String) -> String:
	if s.is_empty():
		return s
	return s.substr(0, 1).to_upper() + s.substr(1) + ("" if s.ends_with(".") else ".")
