extends Control
## The hidden admin panel, built in code: big buttons (64 px or more) so touch works, normal
## focus navigation so gamepad and keys work, digits and Backspace on a keyboard.
## Use:  var panel = load(path).new(); panel.setup(economy); parent.add_child(panel)
## Emits `closed`. The Close button, gamepad B and Backspace close it, as in the menus. Escape
## does not: it belongs to the launcher's own menu. While a number is being entered, Backspace
## deletes a digit instead.

signal closed

const Core := preload("res://games/unleashed/admin/admin_core.gd")
const Career := preload("res://games/unleashed/progress/career.gd")
const BTN := Vector2(220, 64)

var core: RefCounted
var economy: RefCounted
var _box: VBoxContainer
var _status: Label
var _entry := ""
var _entry_label: Label
var _entry_done: Callable
var _reset_step := 0
var _reset_settings := false


func setup(p_economy: RefCounted, code_cfg: Dictionary = {}) -> void:
	economy = p_economy
	core = Core.new(economy, code_cfg)
	_build()


func _build() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.85)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.offset_left = 40
	scroll.offset_right = -40
	scroll.offset_top = 30
	scroll.offset_bottom = -30
	add_child(scroll)
	_box = VBoxContainer.new()
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.add_theme_constant_override("separation", 12)
	scroll.add_child(_box)
	show_page("code" if not core.unlocked else "main")


func _unhandled_input(event: InputEvent) -> void:
	var b := event as InputEventJoypadButton
	if b != null and b.pressed and b.button_index == JOY_BUTTON_B:
		_close()
		get_viewport().set_input_as_handled()
		return
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo and k.keycode == KEY_BACKSPACE and _entry_label == null:
		_close()
		get_viewport().set_input_as_handled()
		return
	if k != null and k.pressed and not k.echo and _entry_label != null:
		if k.keycode >= KEY_0 and k.keycode <= KEY_9:
			_key(str(k.keycode - KEY_0))
		elif k.keycode >= KEY_KP_0 and k.keycode <= KEY_KP_9:
			_key(str(k.keycode - KEY_KP_0))
		elif k.keycode == KEY_BACKSPACE:
			_key("<")
		elif k.keycode == KEY_ENTER or k.keycode == KEY_KP_ENTER:
			_key("ok")


func _close() -> void:
	core.lock()
	closed.emit()
	queue_free()


# ---- building blocks ----

func _clear() -> void:
	_entry_label = null
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()


func _title(text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 30)
	_box.add_child(l)


func _button(text: String, cb: Callable, parent: Node = null) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = BTN
	b.focus_mode = Control.FOCUS_ALL
	b.pressed.connect(cb)
	(parent if parent != null else _box).add_child(b)
	return b


func _row(columns: int = 3) -> GridContainer:
	var g := GridContainer.new()
	g.columns = columns
	g.add_theme_constant_override("h_separation", 12)
	g.add_theme_constant_override("v_separation", 12)
	_box.add_child(g)
	return g


func _status_line() -> void:
	_status = Label.new()
	_status.text = _wallet_text()
	_box.add_child(_status)


func _wallet_text() -> String:
	return "Coins %d   Embers %d" % [economy.coins(), economy.embers()]


func _say(ok: bool, what: String) -> void:
	if _status != null:
		_status.text = "%s: %s    %s" % [("Done" if ok else "Failed"), what, _wallet_text()]


func _focus_first() -> void:
	for c in _box.find_children("*", "Button", true, false):
		(c as Button).grab_focus()
		return


# ---- pages ----

func show_page(page: String, arg: String = "") -> void:
	_clear()
	_status = null
	match page:
		"code":
			_page_code()
		"main":
			_page_main()
		"coins":
			_page_amount("Grant coins", func(n): _say(core.grant_coins(n), "coins +%d" % n))
		"embers":
			_page_amount("Grant Embers (test only)", func(n): _say(core.grant_embers(n), "Embers +%d" % n))
		"items":
			_page_items(arg)
		"cars":
			_page_cars()
		"mastery":
			_page_mastery()
		"ranks":
			_page_ranks()
		"unlocks":
			_page_unlocks()
		"odyssey":
			_page_odyssey()
		"store":
			_page_store()
		"career":
			_page_career()
		"reset":
			_page_reset()
	call_deferred("_focus_first")


func _page_code() -> void:
	_title("Admin")
	if not core.configured():
		var l := Label.new()
		l.text = "No code set. Run admin/set_code.gd first."
		_box.add_child(l)
		_button("Close", _close)
		return
	_begin_entry("Enter the 6 digit code", 6, func(text: String):
		if core.unlock(text):
			show_page("main")
		else:
			_entry = ""
			_refresh_entry()
			_set_entry_note("Wrong code" if not core.locked_out() else "Locked for 30 s"))


func _page_main() -> void:
	_title("Admin (every action is logged)")
	_status_line()
	var g := _row(3)
	_button("Grant coins", func(): show_page("coins"), g)
	_button("Grant Embers (test)", func(): show_page("embers"), g)
	_button("Grant any car", func(): show_page("cars"), g)
	_button("Set mastery", func(): show_page("mastery"), g)
	_button("Set skill rank", func(): show_page("ranks"), g)
	_button("Unlock counters", func(): show_page("unlocks"), g)
	_button("Odyssey Windows", func(): show_page("odyssey"), g)
	_button("Own a car (as a purchase)", func(): show_page("items", "car"), g)
	_button("Own a licence", func(): show_page("items", "licence"), g)
	_button("Own a tuning slider", func(): show_page("items", "tuning"), g)
	_button("Own a cosmetic", func(): show_page("items", "cosmetic"), g)
	_button("Simulate store purchase", func(): show_page("store"), g)
	_button("Stars and districts", func(): show_page("career"), g)
	_button("Reset Rival grudges", func(): _say(core.reset_rivals(), "grudges reset"), g)
	_button("Reset the game", func(): _reset_step = 0; show_page("reset"), g)
	_button("Close", _close, g)


func _page_amount(title: String, apply: Callable) -> void:
	_title(title)
	_status_line()
	var g := _row(3)
	for n in [1000, 10000, 100000]:
		_button("+%s" % _commas(n), func(): apply.call(n), g)
	_begin_entry("Any amount", 9, func(text: String):
		var n := int(text)
		if n > 0:
			apply.call(n)
		_entry = ""
		_refresh_entry())
	_button("Back", func(): show_page("main"))


func _page_items(kind: String) -> void:
	_title("Own any %s at no cost" % kind)
	_status_line()
	var ids: Array = []
	match kind:
		"car", "licence":
			ids = economy.catalog.priced_ids()
		"cosmetic":
			ids = economy.catalog.prices["cosmetics"].keys()
		"tuning":
			for car in economy.roster().ids():
				for s in economy.catalog.prices["tuning_sliders"]:
					ids.append("%s:%s" % [car, s])
	var g := _row(3)
	for id in ids:
		_button(String(id), func(): _say(core.give_item(kind, id), "%s %s" % [kind, id]), g)
	_button("Back", func(): show_page("main"))


func _page_store() -> void:
	_title("Simulate a store purchase (no payment)")
	_status_line()
	var g := _row(2)
	for p in economy.store_products(true):
		_button(String(p["name"]), func(): _say(core.simulate_store(p["id"]), String(p["id"])), g)
	_button("Back", func(): show_page("main"))


func _page_cars() -> void:
	_title("Grant any car (flagged, no cost)")
	_status_line()
	var g := _row(3)
	for id in economy.roster().ids():
		var route: String = economy.roster().route_of(id)
		_button("%s (%s)" % [String(id).capitalize(), route], func(): _say(core.grant_car(id), "car " + id), g)
	_button("Back", func(): show_page("main"))


func _page_mastery() -> void:
	_title("Set mastery of a car")
	_status_line()
	var g := _row(3)
	for id in economy.roster().ids():
		for lvl in [5, 10]:
			_button("%s mastery %d" % [String(id).capitalize(), lvl], func(): _say(core.set_mastery(id, lvl), "%s mastery %d" % [id, lvl]), g)
	_button("Back", func(): show_page("main"))


func _page_ranks() -> void:
	_title("Set skill rank")
	_status_line()
	var g := _row(3)
	for id in economy.roster().ids():
		for sk in economy.roster().car(id)["skills"]:
			for rank in [2, 3]:
				_button("%s %s rank %d" % [String(id).capitalize(), sk, rank], func(): _say(core.set_skill_rank(id, sk, rank), "%s %s rank %d" % [id, sk, rank]), g)
	_button("Back", func(): show_page("main"))


func _page_unlocks() -> void:
	_title("Unlock counters")
	_status_line()
	var u: Dictionary = economy.profile.data["unlocks"]
	var l := Label.new()
	l.text = "Knockout wins %d   Finale won %s   Mastery 10 cars %d   Settled drivers %d" % [
			int(u["knockout_wins"]), str(u["d4_finale_won"]), (u["mastery10_cars"] as Array).size(), (u["settled_drivers"] as Array).size()]
	_box.add_child(l)
	var g := _row(3)
	for n in [0, 4, 5]:
		_button("Knockout wins = %d" % n, func(): _say(core.set_unlock_counter("knockout_wins", n), "knockout wins %d" % n), g)
	_button("District 4 finale won", func(): _say(core.set_unlock_counter("d4_finale_won", true), "finale won"), g)
	_button("Three cars at mastery 10", func(): _say(core.set_unlock_counter("mastery10_cars", ["blade", "pip", "ridge"]), "3 cars at mastery 10"), g)
	_button("Five settled drivers", func(): _say(core.set_unlock_counter("settled_drivers", ["vex", "sable", "kite", "marrow", "tallis"]), "5 drivers settled"), g)
	_button("Clear sets", func():
		core.set_unlock_counter("mastery10_cars", [])
		_say(core.set_unlock_counter("settled_drivers", []), "sets cleared"), g)
	_button("Back", func(): show_page("main"))


func _page_odyssey() -> void:
	_title("Odyssey Windows and the calendar")
	_status_line()
	var st: Dictionary = economy.calendar_status()
	var l := Label.new()
	l.text = "No calendar in this build" if st.is_empty() else "Now: %s, car %s, %d day(s) left%s" % [
			String(st.get("phase", "")), String(st.get("car", "-")), int(st.get("days_remaining", 0)), " (forced)" if bool(st.get("forced", false)) else ""]
	_box.add_child(l)
	var g := _row(2)
	for car in ["meridian", "zenith"]:
		_button("Open %s window" % car, func(): _say(core.open_window(car), "%s window open" % car), g)
		_button("Finish %s (grant)" % car, func(): _say(core.finish_odyssey(car), "%s finished" % car), g)
		for i in range(1, 6):
			var tid := "%s_%d" % [car, i]
			_button("%s done" % tid, func(): _say(core.mark_trial(car, tid), tid), g)
	_button("Close window", func(): _say(core.close_window(), "window closed"), g)
	for d in [-7, -1, 1, 7, 0]:
		_button("Clock offset %d days" % d, func(): _say(core.clock_offset(d), "clock %d days" % d), g)
	_button("Reset the calendar", func(): _say(core.reset_calendar(), "calendar reset"), g)
	_button("Back", func(): show_page("main"))


func _page_career() -> void:
	_title("Stars and districts")
	_status_line()
	var g := _row(3)
	for d in range(1, Career.DISTRICTS + 1):
		_button("District %d: 3 stars everywhere" % d, func(): _say(core.set_district_stars(d, 3), "district %d stars" % d), g)
	for d in range(2, Career.DISTRICTS + 1):
		_button("Open district %d" % d, func(): _say(core.unlock_district(d), "district %d open" % d), g)
	_button("Back", func(): show_page("main"))


func _page_reset() -> void:
	_title("Reset the game")
	var l := Label.new()
	l.text = "This clears every Unleashed save slot."
	_box.add_child(l)
	var cb := CheckBox.new()
	cb.text = "Also reset Unleashed settings"
	cb.custom_minimum_size = Vector2(0, 56)
	cb.toggled.connect(func(on): _reset_settings = on)
	_box.add_child(cb)
	_button("Back (do nothing)", func(): show_page("main"))
	if _reset_step == 0:
		_button("Reset... (confirmation 1 of 2)", func(): _reset_step = 1; show_page("reset"))
	else:
		_button("Yes, really erase everything (confirmation 2 of 2)", func():
			var ok: bool = core.reset_game(true, true, _reset_settings)
			_reset_step = 0
			show_page("main")
			_say(ok, "game reset"))


# ---- keypad ----

func _begin_entry(prompt: String, max_digits: int, done: Callable) -> void:
	_entry = ""
	_entry_done = done
	var l := Label.new()
	l.text = prompt
	_box.add_child(l)
	_entry_label = Label.new()
	_entry_label.add_theme_font_size_override("font_size", 36)
	_entry_label.set_meta("max", max_digits)
	_box.add_child(_entry_label)
	_refresh_entry()
	var g := _row(3)
	for key in ["1", "2", "3", "4", "5", "6", "7", "8", "9", "<", "0", "ok"]:
		_button(key, func(): _key(key), g)


func _refresh_entry() -> void:
	if _entry_label != null:
		_entry_label.text = _entry if _entry_label.get_meta("max") != 6 else "*".repeat(_entry.length())
		if _entry.is_empty():
			_entry_label.text = "-"


func _set_entry_note(text: String) -> void:
	if _entry_label != null:
		_entry_label.text = text


func _key(key: String) -> void:
	if _entry_label == null:
		return
	var max_digits: int = _entry_label.get_meta("max")
	match key:
		"<":
			_entry = _entry.substr(0, maxi(_entry.length() - 1, 0))
		"ok":
			_entry_done.call(_entry)
			return
		_:
			if _entry.length() < max_digits:
				_entry += key
				if max_digits == 6 and _entry.length() == 6:
					_refresh_entry()
					_entry_done.call(_entry)
					return
	_refresh_entry()


static func _commas(n: int) -> String:
	var s := str(n)
	var out := ""
	for i in s.length():
		if i > 0 and (s.length() - i) % 3 == 0:
			out += ","
		out += s[i]
	return out
