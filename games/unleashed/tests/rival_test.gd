extends SceneTree
## Headless test of S5, rivals and grudges (DESIGN.md section 5): the grudge arithmetic, the Rival of each
## district, double pay for taking the Rival down, settling (reset to 0, the paint, grudge_settled once per
## driver), the signature car per level cap, the Grudge match, the race tracker, the saved records, and the
## three screens at 1600 x 900, 915 x 412 and 412 x 915 (style rules, 48 dp targets, nothing cut off).
## Final line:
##   RIVAL PASS <n> checks     (exit 0)
##   RIVAL FAIL <reason>       (exit 1)
## Run:
##   godot --headless --path <project> --script res://games/unleashed/tests/rival_test.gd
##   godot --path <project> --script res://games/unleashed/tests/rival_test.gd -- --capture
##     (in a window: also writes the cards to <project>/build-rivals/)

const Rivals := preload("res://games/unleashed/rivals/rivals.gd")
const Tracker := preload("res://games/unleashed/rivals/race_tracker.gd")
const GrudgeMatch := preload("res://games/unleashed/rivals/grudge_match.gd")
const Screen := preload("res://games/unleashed/rivals/ui/rival_screen.gd")
const Race := preload("res://games/unleashed/race/race.gd")
const EventRules := preload("res://games/unleashed/race/event_rules.gd")
const Profile := preload("res://games/unleashed/progress/profile.gd")
const Economy := preload("res://games/unleashed/economy/economy.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const Checker := preload("res://games/unleashed/quality/checker.gd")
const MenuApp := preload("res://games/unleashed/ui/menus/menu_app.gd")
const MenuInput := preload("res://games/unleashed/ui/menus/menu_input.gd")

## DESIGN.md section 5: the signature cars, common to odyssey.
const TABLE := {
	"vex": ["Rammer", "bruiser", "rook", "cinder", "tempest", "meridian"],
	"sable": ["Blocker", "blade", "arc", "wraith", "tempest", "meridian"],
	"kite": ["Slipstreamer", "pip", "vapor", "lumen", "tempest", "zenith"],
	"marrow": ["Gadget user", "pip", "skiff", "mantis", "halo", "zenith"],
	"tallis": ["Drifter", "blade", "arc", "lumen", "tempest", "meridian"],
	"dune": ["Dirt specialist", "ridge", "skiff", "mantis", "halo", "zenith"],
	"wren": ["Dodger", "pip", "skiff", "mantis", "halo", "zenith"],
	"brask": ["Rammer", "bruiser", "rook", "cinder", "tempest", "meridian"],
	"ilse": ["Clean racer", "blade", "arc", "wraith", "tempest", "meridian"],
	"corvo": ["Late braker", "blade", "vapor", "wraith", "tempest", "meridian"],
}
## Landscape only: name -> [size in dp, phone].
const SHAPES := {"phone": [Vector2i(915, 412), true], "laptop": [Vector2i(1280, 800), false], "wide": [Vector2i(1600, 900), false]}
const CAPTURE_DP := {"phone": 2.0, "laptop": 1.0, "wide": 1.0}
const RivalStage := preload("res://games/unleashed/rivals/ui/rival_stage.gd")
const NOUNS := ["Vex", "Sable", "Kite", "Marrow", "Tallis", "Dune", "Wren", "Brask", "Ilse", "Corvo"]

var checks := 0
var failed := ""
var capture := false
var requests: Array = []
var settled_events: Array = []


func _initialize() -> void:
	capture = OS.get_cmdline_user_args().has("--capture")
	Profile.use_memory_only(true)
	InputSetup.ensure_actions()
	MenuInput.ensure_actions()
	_run.call_deferred()


func _check(ok: bool, sentence: String, detail: String = "") -> bool:
	if not failed.is_empty():
		return false
	checks += 1
	print("%s %s%s" % ["ok  " if ok else "FAIL", sentence, (" (" + detail + ")") if not detail.is_empty() else ""])
	if not ok:
		failed = sentence + ((": " + detail) if not detail.is_empty() else "")
	return ok


func _finish() -> void:
	Events.reset()
	if failed.is_empty():
		print("RIVAL PASS %d checks" % checks)
		quit(0)
	else:
		print("RIVAL FAIL %s" % failed)
		quit(1)


func _run() -> void:
	var steps := [_test_data, _test_arithmetic, _test_apply, _test_rival_choice, _test_pay, _test_settle,
			_test_signature, _test_match, _test_tracker, _test_save, _test_screens]
	for f: Callable in steps:
		if failed.is_empty():
			await f.call()
	if capture and failed.is_empty():
		await _capture_all()
	_finish()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


## A fresh in-memory profile, economy and rivals (economy autosave off).
func _make(slot: String = "t") -> Array:
	var p := Profile.new("zz-test-unleashed", "rival-" + slot)
	var e := Economy.new(p)
	e.set_autosave(false)
	return [p, e, Rivals.new(p, e)]


func _heat(rv: RefCounted, id: String, grudge: int, against: int = 0) -> void:
	var rec: Dictionary = (rv.get("profile").data["rivals"] as Dictionary).get(id, Profile.new_rival())
	rec["grudge"] = grudge
	rec["takedowns_against"] = against
	rv.get("profile").data["rivals"][id] = rec


# --- Data ------------------------------------------------------------------------------

func _test_data() -> void:
	var m := _make("data")
	var rv: RefCounted = m[2]
	_check((rv.get("problems") as PackedStringArray).is_empty(), "the rule and driver files load", ", ".join(rv.get("problems")))
	_check((rv.call("driver_ids") as Array).size() == 10, "ten drivers, read from story/drivers.json (no second copy)")
	var bad := []
	for id: String in TABLE:
		var row: Dictionary = rv.call("driver", id)
		var cars: Dictionary = row.get("cars", {})
		var want: Array = TABLE[id]
		if str(row.get("style", "")) != want[0]:
			bad.append(id + " style")
		for k in 5:
			if str(cars.get(Rivals.LEVELS[k], "")) != want[k + 1]:
				bad.append("%s %s" % [id, Rivals.LEVELS[k]])
	_check(bad.is_empty(), "every driver's style and five signature cars match the design table", ", ".join(bad))
	var lines: Dictionary = rv.get("lines")
	var long_lines := []
	for id: String in TABLE:
		var l: Dictionary = lines.get(id, {})
		for k: String in ["intro", "offer", "settled"]:
			var t := str(l.get(k, ""))
			if t.is_empty() or t.length() > 60:
				long_lines.append("%s.%s" % [id, k])
	_check(long_lines.is_empty(), "every driver has an intro, offer and settled line of at most 60 characters", ", ".join(long_lines))
	var g: Dictionary = (rv.get("rules") as Dictionary)["grudge"]
	_check(int(g["takedown_me"]) == 25 and int(g["takedown_them"]) == 15 and int(g["finished_ahead"]) == 5
			and int(g["clean_race"]) == -10 and int(g["rival_threshold"]) == 50 and int(g["max"]) == 100,
			"the grudge numbers are the design's: +25, +15, +5, -10, Rival at 50, cap 100")
	_check(rv.call("candidates", 1) == ["vex", "wren"] and (rv.call("candidates", 5) as Array).size() == 10
			and rv.call("candidates", 4) == ["brask", "corvo", "ilse"], "district candidates are the story chapters' drivers")
	_check(rv.call("cap_of", 1) == "common" and rv.call("cap_of", 5) == "odyssey", "district caps run Common to Odyssey")


# --- Arithmetic --------------------------------------------------------------------------

func _test_arithmetic() -> void:
	var rv: RefCounted = _make("math")[2]
	_check(rv.call("race_delta", {"taken_me_down": 1, "contact": true}) == 25, "they take you down: +25")
	_check(rv.call("race_delta", {"took_them_down": 1}) == 15, "you take them down: +15")
	_check(rv.call("race_delta", {"finished_ahead": true, "contact": true}) == 5, "they finish directly ahead of you: +5")
	_check(rv.call("race_delta", {}) == -10, "a race shared without contact: -10")
	_check(rv.call("race_delta", {"contact": true}) == 0, "contact with no takedown and no place: 0")
	_check(rv.call("race_delta", {"taken_me_down": 2, "took_them_down": 1, "finished_ahead": true}) == 70,
			"2 against, 1 for and ahead adds up: 50 + 15 + 5")
	_check(rv.call("race_delta", {"finished_ahead": true}) == -5, "ahead without contact: +5 - 10")
	_check(rv.call("clamp_grudge", 130) == 100 and rv.call("clamp_grudge", -20) == 0, "the score stays between 0 and 100")


func _test_apply() -> void:
	var m := _make("apply")
	var rv: RefCounted = m[2]
	var r: Dictionary = rv.call("apply_race", {"drivers": {
		"vex": {"taken_me_down": 2, "took_them_down": 0, "contact": true, "finished_ahead": true},
		"wren": {"took_them_down": 1, "contact": true},
		"kite": {}}})
	_check(r["vex"]["grudge"] == 55 and r["wren"]["grudge"] == 15 and r["kite"]["grudge"] == 0,
			"one race: Vex 55, Wren 15, a clean Kite stays at 0 (not below)")
	_check(rv.call("grudge", "vex") == 55 and rv.call("record", "vex")["takedowns_against"] == 2
			and rv.call("record", "wren")["takedowns_for"] == 1, "the records keep each takedown count")
	_check(rv.call("record_text", "vex") == "Vex 2, you 0", "the record reads like the design's \"Vex 3, you 1\"")
	rv.call("apply_race", {"drivers": {"vex": {}, "ghost": {"taken_me_down": 3}}})
	_check(rv.call("grudge", "vex") == 45 and not (m[0].data["rivals"] as Dictionary).has("ghost"),
			"a clean race cools a grudge by 10; an unknown driver is ignored")
	for i in 5:
		rv.call("apply_race", {"drivers": {"brask": {"taken_me_down": 1}}})
	_check(rv.call("grudge", "brask") == 100, "five takedowns by one driver stop at 100")


# --- The Rival ---------------------------------------------------------------------------

func _test_rival_choice() -> void:
	var rv: RefCounted = _make("choice")[2]
	_check(rv.call("rival_for", 1) == "", "no grudge, no Rival")
	_heat(rv, "vex", 49)
	_check(rv.call("rival_for", 1) == "", "49 is not enough")
	_heat(rv, "vex", 50)
	_check(rv.call("rival_for", 1) == "vex", "50 makes a Rival")
	_heat(rv, "wren", 70)
	_check(rv.call("rival_for", 1) == "wren", "the highest score wins")
	_heat(rv, "vex", 70, 3)
	_heat(rv, "wren", 70, 1)
	_check(rv.call("rival_for", 1) == "vex", "a tie goes to who took you down more")
	_heat(rv, "vex", 70, 1)
	_check(rv.call("rival_for", 1) == "vex", "a full tie goes to the earlier driver of the roster")
	_heat(rv, "sable", 95)
	_check(rv.call("rival_for", 1) == "vex" and rv.call("rival_for", 2) == "" and rv.call("rival_for", 5) == "sable",
			"a driver can only be the Rival of the districts they race in: Sable is not in District 1")
	_check(rv.call("is_rival", "sable", 5) and not rv.call("is_rival", "vex", 2), "is_rival follows the district")
	var seen := []
	var cb := func(d: String) -> void: seen.append(d)
	Events.bus().rival_named.connect(cb)
	var named: String = rv.call("announce", 5)
	Events.bus().rival_named.disconnect(cb)
	_check(named == "sable" and seen == ["sable"], "the intro names the Rival on the event bus")
	var st: Array = rv.call("standing", 5)
	_check(st.size() == 10 and st[0]["id"] == "sable", "the standing lists every candidate, hottest first")


# --- Pay ---------------------------------------------------------------------------------

func _test_pay() -> void:
	var m := _make("pay")
	var rv: RefCounted = m[2]
	var eco: RefCounted = m[1]
	_heat(rv, "vex", 60)
	var plain: Dictionary = rv.call("takedown_pay", "wren", 1)
	var double: Dictionary = rv.call("takedown_pay", "vex", 1)
	_check(plain["coins"] == 40 and plain["embers"] == 2, "a takedown of a driver pays 40 coins and 2 Embers")
	_check(double["coins"] == 2 * plain["coins"] and double["embers"] == 2 * plain["embers"],
			"taking the Rival down pays double coins and Embers (80 and 4)")
	var before: int = eco.coins()
	var noeco: RefCounted = Rivals.new(m[0], null)
	_check(noeco.call("takedown_pay", "vex", 1)["coins"] == 0 and eco.coins() == before, "with no economy nothing is paid")
	var o: Dictionary = rv.call("offer", 1)
	_check(o["driver"] == "vex" and o["coins"] == 500 and o["embers"] == 15 and o["sprints"] == 3 and o["wins_needed"] == 2
			and o["level"] == "common" and o["car"] == "bruiser", "the offer: Vex, best of 3, 500 coins and 15 Embers, Bruiser at the Common cap")
	_check((rv.call("offer", 2) as Dictionary).is_empty(), "no Rival in a district, no offer")


# --- Settling ----------------------------------------------------------------------------

func _on_settled(d: String) -> void:
	settled_events.append(d)


func _test_settle() -> void:
	var m := _make("settle")
	var rv: RefCounted = m[2]
	var eco: RefCounted = m[1]
	settled_events = []
	Events.bus().grudge_settled.connect(_on_settled)
	_heat(rv, "vex", 88, 4)
	var c0: int = eco.coins()
	var e0: int = eco.embers()
	var r: Dictionary = rv.call("settle", "vex")
	_check(rv.call("grudge", "vex") == 0 and rv.call("record", "vex")["settled"] == 1 and r["first"], "settling drops the grudge to 0 and counts it")
	_check(eco.coins() - c0 == 500 and eco.embers() - e0 == 15, "the Grudge match pays 500 coins and 15 Embers")
	_check(eco.owns("cosmetic", "rival_paint_vex") and r["paint"] == "rival_paint_vex", "the Rival's paint is won")
	_check(not eco.catalog.cosmetic("rival_paint_vex").get("sold", true), "the paint is never sold")
	_check(settled_events == ["vex"], "grudge_settled is emitted for Vex")
	_heat(rv, "vex", 75)
	var c1: int = eco.coins()
	var r2: Dictionary = rv.call("settle", "vex")
	_check(not r2["first"] and rv.call("record", "vex")["settled"] == 2 and rv.call("grudge", "vex") == 0
			and eco.coins() - c1 == 500, "a settled driver can build a new grudge; settling again pays and counts")
	_check(settled_events == ["vex"], "grudge_settled is still emitted once per driver")
	for id: String in ["sable", "kite", "marrow", "tallis"]:
		rv.call("settle", id)
	_check(settled_events.size() == 5 and settled_events.has("tallis"), "five different drivers give five events (Halo's count)")
	Events.bus().grudge_settled.disconnect(_on_settled)
	var unknown: Dictionary = rv.call("settle", "nobody")
	_check(not unknown["first"] and settled_events.size() == 5, "an unknown driver settles nothing")
	var lone: RefCounted = Rivals.new(Profile.new("zz-test-unleashed", "rival-lone"), null)
	settled_events = []
	Events.bus().grudge_settled.connect(_on_settled)
	_heat(lone, "ilse", 80)
	lone.call("settle", "ilse")
	Events.bus().grudge_settled.disconnect(_on_settled)
	_check(lone.call("grudge", "ilse") == 0 and settled_events == ["ilse"], "without an economy the record still settles and emits")


# --- Signature cars ----------------------------------------------------------------------

func _test_signature() -> void:
	var m := _make("sig")
	var rv: RefCounted = m[2]
	var roster: RefCounted = rv.call("_roster")
	var bad := []
	for id: String in TABLE:
		for k in 5:
			var level: String = Rivals.LEVELS[k]
			var car: String = rv.call("signature_car", id, level)
			if car != TABLE[id][k + 1]:
				bad.append("%s at %s: %s" % [id, level, car])
			elif roster != null and roster.call("level_of", car) != level:
				bad.append("%s's %s is not %s" % [id, car, level])
			elif car != Race.signature_car(rv.call("driver", id), level, "any"):
				bad.append("%s differs from the race's own rule" % id)
	_check(bad.is_empty(), "each driver's car at each cap is the table's, of that level, and the race's own choice", "; ".join(bad.slice(0, 3)))
	var hover_only: String = rv.call("signature_car", "vex", "odyssey", "hover")
	_check(hover_only == "" or roster.call("is_hover", hover_only), "a drive rule is kept (never a wheeled car for hover only)")
	var i: Dictionary = rv.call("info", "marrow", 4)
	_check(i["car"] == "halo" and i["car_name"] == "Halo" and i["level"] == "legendary", "the card shows Marrow in Halo at the Legendary cap")


# --- The Grudge match --------------------------------------------------------------------

func _test_match() -> void:
	var m := _make("match")
	var rv: RefCounted = m[2]
	_check(rv.call("begin_match", 1) == null, "no Rival, no match")
	_heat(rv, "wren", 65)
	var gm: GrudgeMatch = rv.call("begin_match", 1)
	_check(gm != null and gm.driver == "wren" and gm.next_sprint() == 1 and not gm.over(), "a match against Wren starts at sprint 1")
	gm.record_sprint(true)
	_check(not gm.over() and gm.next_sprint() == 2, "one win does not end it")
	gm.record_sprint(true)
	_check(gm.over() and gm.won() and gm.score_text() == "2 to 0", "two wins take the match, the third sprint is not run")
	gm.record_sprint(false)
	_check(gm.results.size() == 2, "a finished match takes no more results")
	var g2: GrudgeMatch = rv.call("begin_match", 1)
	for w: bool in [false, true, false]:
		g2.record_sprint(w)
	_check(g2.over() and g2.lost() and not g2.won(), "1 to 2 loses; the grudge stays")
	var cfg: Dictionary = rv.call("match_config", 1, "blade", "pro", 7)
	var ok := EventRules.check("blade", cfg)
	_check(cfg["event_type"] == "grudge" and cfg["cars"] == ["wren"] and cfg["rival"] == "wren" and cfg["layout"] == "sprint"
			and cfg["grid"] == 2 and cfg["level_cap"] == "common" and bool(ok["ok"]),
			"the sprint config is one to one on a sprint layout at the cap, and the player's car passes the event rules")
	var race_node := Race.new()
	race_node.set("config", cfg)
	var field: Array = race_node.call("field_slots", 1)
	race_node.free()
	_check(field.size() == 1 and field[0]["id"] == "wren" and field[0]["car"] == "pip" and bool(field[0]["rival"]),
			"the race puts Wren, in Pip, on the grid as the Rival")


# --- Tracker -----------------------------------------------------------------------------

func _test_tracker() -> void:
	var bus: Object = Events.bus()
	var t = Tracker.new()
	t.arm(["vex", "wren", "kite"])
	bus.takedown.emit("vex", "p1", "contact")
	bus.takedown.emit("vex", "p1", "wall")
	bus.takedown.emit("p1", "wren", "contact")
	bus.takedown.emit("kite", "wren", "contact")
	bus.takedown.emit("p1", "stranger", "contact")
	bus.contact.emit("kite", "p1", 4.0, Vector3.ZERO)
	bus.finished.emit("vex", 2, 80.0)
	bus.finished.emit("p1", 3, 82.0)
	bus.finished.emit("wren", 5, 90.0)
	bus.finished.emit("kite", 4, 85.0)
	var s: Dictionary = t.summary()
	t.disarm()
	bus.takedown.emit("vex", "p1", "contact")
	var d: Dictionary = s["drivers"]
	_check(d["vex"]["taken_me_down"] == 2 and d["wren"]["took_them_down"] == 1 and d["kite"]["contact"]
			and d["vex"]["finished_ahead"] and not d["kite"]["finished_ahead"] and not d.has("stranger"),
			"the tracker counts takedowns each way, contact and who finished directly ahead")
	_check(t.summary()["drivers"]["vex"]["taken_me_down"] == 2, "a disarmed tracker hears nothing more")
	var rv: RefCounted = _make("tracker")[2]
	var r: Dictionary = rv.call("apply_race", s)
	_check(r["vex"]["delta"] == 55 and r["wren"]["delta"] == 15 and r["kite"]["delta"] == 0,
			"its summary feeds the arithmetic: Vex +55, Wren +15, Kite 0 (touched, behind)")


# --- Saved state -------------------------------------------------------------------------

func _test_save() -> void:
	var m := _make("save")
	var rv: RefCounted = m[2]
	rv.call("apply_race", {"drivers": {"vex": {"taken_me_down": 3, "took_them_down": 1}}})
	rv.call("settle", "dune")
	var again := Profile.new("zz-test-unleashed", "rival-save")
	again.load_profile()
	var back := Rivals.new(again, null)
	_check(back.call("grudge", "vex") == 90 and back.call("record", "vex")["takedowns_for"] == 1
			and back.call("record", "dune")["settled"] == 1 and back.call("record_text", "vex") == "Vex 3, you 1",
			"grudges, records and settled counts survive a save and a load")
	again.data["rivals"]["vex"]["grudge"] = 900
	again.data["rivals"]["wren"] = "junk"
	var fixed: Dictionary = Profile._sanitize(again.data.duplicate(true))
	_check(int(fixed["rivals"]["vex"]["grudge"]) <= 100 and not fixed["rivals"].has("wren"), "a damaged rivals record is repaired on load")


# --- Screens -----------------------------------------------------------------------------

func _heated() -> RefCounted:
	var m := _make("screen")
	var rv: RefCounted = m[2]
	rv.call("apply_race", {"drivers": {"vex": {"taken_me_down": 3, "took_them_down": 1, "finished_ahead": true},
			"wren": {"took_them_down": 1}}})
	_heat(rv, "vex", 72, 3)
	rv.get("profile").data["rivals"]["vex"]["takedowns_for"] = 1
	rv.call("settle", "wren")
	return rv


func _host(size: Vector2i, rv: RefCounted, args: Dictionary, dp: float = 1.0) -> Array:
	var vp := SubViewport.new()
	vp.size = Vector2i(roundi(size.x * dp), roundi(size.y * dp))
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.transparent_bg = false
	root.add_child(vp)
	MenuApp.dp_override = dp
	var app: Control = MenuApp.new()
	vp.add_child(app)
	requests = []
	app.connect("action_requested", func(what: String, data: Dictionary) -> void: requests.append([what, data]))
	await _frames(2)
	var a := args.duplicate()
	a["rivals"] = rv
	if not a.has("reduce_motion"):
		a["reduce_motion"] = false
	var screen: Control = Screen.new()
	screen.set_meta("screen_name", "rivals")
	screen.set("app", app)
	screen.set("args", a)
	var holder: Control = app.get("_holder")
	screen.position = Vector2.ZERO
	screen.size = holder.size
	holder.add_child(screen)
	(app.get("_stack") as Array).append(screen)
	screen.call("build")
	screen.call("relayout", holder.size, bool(app.call("narrow")))
	app.call("_focus_screen", screen)
	await _frames(4)
	return [vp, app, screen]


func _close(h: Array) -> void:
	(h[0] as Node).queue_free()
	MenuApp.dp_override = 0.0
	await _frames(3)


func _checker() -> Checker:
	var c: Checker = Checker.new()
	for n: String in NOUNS:
		(c.get("_nouns") as Array).append(RegEx.create_from_string("(?<![A-Za-z])" + n + "(?![A-Za-z])"))
	c.strict_all = true
	return c


func _fit_problems(root_: Control, size: Vector2) -> Array:
	var out: Array = []
	for n: Node in root_.find_children("*", "Control", true, false):
		var c := n as Control
		if not c.is_visible_in_tree() or c is ScrollContainer:
			continue
		var r := c.get_global_rect()
		if r.size.x > 0.0 and (r.position.x < -1.0 or r.end.x > size.x + 1.0 or r.end.y > size.y + 1.0):
			out.append("%s off screen (%d..%d, bottom %d)" % [c.name, roundi(r.position.x), roundi(r.end.x), roundi(r.end.y)])
		if c is Label:
			var l := c as Label
			if l.autowrap_mode == TextServer.AUTOWRAP_OFF and not l.text.is_empty():
				var font := l.get_theme_font("font")
				var w := font.get_string_size(l.text.to_upper() if l.uppercase else l.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
						l.get_theme_font_size("font_size")).x
				if w > l.size.x + 2.0:
					out.append("\"%s\" cut (%d of %d)" % [l.text, roundi(l.size.x), roundi(w)])
	return out


const PAGES := [["intro", {"page": "intro", "district": 1}], ["record", {"page": "record", "district": 1}],
		["offer", {"page": "offer", "district": 1}], ["offer_none", {"page": "offer", "district": 3}],
		["intro_none", {"page": "intro", "district": 4}]]


func _texts(node: Node) -> Array:
	var out: Array = []
	if node == null:
		return out
	for n: Node in node.find_children("*", "Label", true, false):
		out.append((n as Label).text)
	return out


func _test_screens() -> void:
	var rv := _heated()
	var probs: Array = []
	var fit: Array = []
	for shape: String in SHAPES:
		var size: Vector2i = SHAPES[shape][0]
		var phone: bool = SHAPES[shape][1]
		for pg: Array in PAGES:
			var h := await _host(size, rv, pg[1])
			if pg[0] == "intro":
				h[2].call("skip")
			var c := _checker()
			c.check_tree(h[1], "rivals/ui/rival_screen.gd %s %s" % [shape, pg[0]], 1.0, phone)
			for p: Dictionary in c.strict_problems():
				probs.append("%s %s: %s %s" % [shape, pg[0], p["rule"], p["detail"]])
			for p: String in _fit_problems(h[2], Vector2(size)):
				fit.append("%s %s: %s" % [shape, pg[0], p])
			await _close(h)
	_check(probs.is_empty(), "every rivals page passes the style gate at 915 x 412, 1280 x 800 and 1600 x 900", "; ".join(probs.slice(0, 4)))
	_check(fit.is_empty(), "nothing is cut off or drawn off screen on any rivals page at those sizes", "; ".join(fit.slice(0, 4)))
	await _test_intro(rv)
	await _test_record_offer(rv)
	await _test_stage_freed(rv)


func _alpha(n: Node) -> float:
	return (n as Control).modulate.a


func _test_intro(rv: RefCounted) -> void:
	var h := await _host(SHAPES["laptop"][0], rv, {"page": "intro", "district": 1})
	var s: Control = h[2]
	var who := s.find_child("Who", true, false) as Control
	var rec := s.find_child("RecordBox", true, false) as Control
	var go := s.find_child("Race", true, false) as Button
	_check(s.find_child("RivalStage", true, false) != null and who != null and rec != null and go != null, "the intro has the stage, the name and line, the record and Race")
	_check(_alpha(who) == 0.0 and _alpha(rec) == 0.0 and go.is_visible_in_tree(), "at 0 s only the car shows; Race is reachable at once")
	s.call("advance", 2.0)
	_check(_alpha(who) == 1.0 and _alpha(rec) == 0.0, "at 2 s the name and line are in, the record is not")
	s.call("advance", 1.2)
	_check(_alpha(who) == 1.0 and _alpha(rec) > 0.0 and _alpha(rec) < 1.0, "at 3.2 s the record is fading in")
	s.call("advance", 3.0)
	_check(_alpha(rec) == 1.0 and not s.call("intro_running"), "the intro is over at 5 s")
	await _close(h)
	var h2 := await _host(SHAPES["laptop"][0], rv, {"page": "intro", "district": 1})
	var s2: Control = h2[2]
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_SPACE
	s2._input(key)
	_check(_alpha(s2.find_child("RecordBox", true, false)) == 1.0 and not s2.call("intro_running"), "any input skips the intro to the end")
	await _close(h2)
	var h3 := await _host(SHAPES["laptop"][0], rv, {"page": "intro", "district": 1, "reduce_motion": true})
	var st3: Control = h3[2].find_child("RivalStage", true, false)
	_check(_alpha(h3[2].find_child("RecordBox", true, false)) == 1.0 and not h3[2].call("intro_running"),
			"with reduced motion everything shows at once")
	var before: float = st3.stage.pitch
	st3.advance(3.0)
	_check(st3.stage.pitch == before and not st3.stage.spinning(), "with reduced motion the camera is still and the car does not turn")
	await _close(h3)
	var h4 := await _host(SHAPES["laptop"][0], rv, {"page": "intro", "district": 1})
	var st4: Control = h4[2].find_child("RivalStage", true, false)
	var p0: float = st4.stage.pitch
	var d0: float = st4.stage.get("_target_dist")
	st4.advance(3.0)
	_check(st4.stage.pitch > p0 and st4.stage.get("_target_dist") < d0 and st4.stage.spinning(), "otherwise the camera moves in slowly and the car turns")
	var look = st4.stage.look_of()
	_check(look != null and st4.stage.car_id == "bruiser" and st4.stage.paint.is_equal_approx(rv.call("colour", "vex")),
			"the stage shows Vex's Bruiser in Vex's colour")
	var texts := _texts(h4[2])
	_check(texts.has("Vex") and texts.has("Vex 3, you 1") and texts.has("72 of 100"), "the intro names Vex, the record \"Vex 3, you 1\" and the grudge", ", ".join(texts))
	(h4[2].find_child("Race", true, false) as Button).pressed.emit()
	_check(requests.size() == 1 and requests[0][0] == "rival_intro_done" and requests[0][1]["driver"] == "vex", "Race hands the menus the Rival")
	await _close(h4)


func _test_record_offer(rv: RefCounted) -> void:
	var h := await _host(SHAPES["laptop"][0], rv, {"page": "record", "district": 1})
	var t := _texts(h[2])
	_check(t.has("Vex") and t.has("Wren") and t.has("Took you down") and t.has("You took down") and t.has("Settled") and t.has("3") and t.has("Your rival"),
			"the record page shows, for each driver, takedowns each way, settled count, grudge and car", ", ".join(t))
	(h[2].find_child("OpenOffer", true, false) as Button).pressed.emit()
	await _frames(2)
	_check(str(h[2].call("current_page")) == "offer" and h[2].find_child("RivalStage", true, false) != null, "the record page opens the offer, with the car")
	var o := _texts(h[2])
	_check(h[2].find_child("BestOfThree", true, false).get_child_count() == 4 and o.has("500") and o.has("15") and o.has("Prize")
			and o.has("Vex paint") and o.has("Best of 3. Win 2 to settle the grudge."), "the offer shows three sprints, the prize and the paint", ", ".join(o))
	(h[2].find_child("Accept", true, false) as Button).pressed.emit()
	_check(requests.size() == 1 and requests[0][0] == "race" and requests[0][1]["event_type"] == "grudge" and requests[0][1]["rival"] == "vex",
			"Accept asks for the sprint race against Vex")
	await _close(h)


func _test_stage_freed(rv: RefCounted) -> void:
	var h := await _host(SHAPES["laptop"][0], rv, {"page": "intro", "district": 1})
	var holder: WeakRef = weakref(h[2].find_child("RivalStage", true, false))
	var inner: WeakRef = weakref(h[2].find_child("RivalStage", true, false).stage)
	var vpw: WeakRef = weakref(h[2].find_child("ShowroomView", true, false))
	_check(holder.get_ref() != null and inner.get_ref() != null and vpw.get_ref() != null, "the stage and its viewport exist while the intro shows")
	h[2].set("_page", "record")
	h[2].call("_show")
	await _frames(3)
	_check(holder.get_ref() == null and inner.get_ref() == null and vpw.get_ref() == null, "changing page frees the stage and its viewport")
	await _close(h)
	var h2 := await _host(SHAPES["laptop"][0], rv, {"page": "offer", "district": 1})
	var w2: WeakRef = weakref(h2[2].find_child("RivalStage", true, false))
	var v2: WeakRef = weakref(h2[2].find_child("ShowroomView", true, false))
	await _close(h2)
	await _frames(3)
	_check(w2.get_ref() == null and v2.get_ref() == null, "closing the screen frees the stage and its viewport")
	var stand := []
	var rvs: RefCounted = rv
	for id: String in rvs.call("driver_ids"):
		for lvl: String in Rivals.LEVELS:
			var car: String = rvs.call("signature_car", id, lvl)
			if not RivalStage.has_look(car) and not stand.has(car):
				stand.append(car)
	print("note: signature cars with no look file (the stage shows the stand in): ", ", ".join(stand))


# --- Captures ----------------------------------------------------------------------------

func _capture_all() -> void:
	var out_dir := ProjectSettings.globalize_path("res://").path_join("build-rivals")
	DirAccess.make_dir_recursive_absolute(out_dir)
	if not FileAccess.file_exists(out_dir.path_join(".gdignore")):
		FileAccess.open(out_dir.path_join(".gdignore"), FileAccess.WRITE).close()
	for f in DirAccess.get_files_at(out_dir):
		if f.ends_with(".png"):
			DirAccess.remove_absolute(out_dir.path_join(f))
	var rv := _heated()
	for shape: String in SHAPES:
		for pg: Array in [["intro_car", PAGES[0][1]], ["intro", PAGES[0][1]], ["record", PAGES[1][1]], ["offer", PAGES[2][1]]]:
			var h := await _host(SHAPES[shape][0], rv, pg[1], CAPTURE_DP[shape])
			if pg[0] == "intro_car":
				h[2].call("advance", 0.5)
			elif pg[0] == "intro":
				h[2].call("advance", 5.0)
			await _frames(30)
			await RenderingServer.frame_post_draw
			var path := out_dir.path_join("rivals_%s_%s.png" % [pg[0], shape])
			(h[0] as SubViewport).get_texture().get_image().save_png(path)
			print("saved %s" % path)
			await _close(h)
