extends SceneTree
## Car rating, upgrades and race ratings (DESIGN.md 4D), headless. Final line:
## RATING PASS <n> checks  or  RATING FAIL <reason>.
## Run: godot --headless --path <project> --script res://games/unleashed/tests/rating_test.gd

const Rating := preload("res://games/unleashed/rating/rating.gd")
const Balanced := preload("res://games/unleashed/versus/balanced.gd")
const Roster := preload("res://games/unleashed/roster/roster.gd")

var checks := 0
var failure := ""


func _init() -> void:
	_run()
	print("RATING FAIL " + failure if failure != "" else "RATING PASS %d checks" % checks)
	quit(1 if failure != "" else 0)


func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond and failure == "":
		failure = what


func _run() -> void:
	var m: RefCounted = Rating.model()
	ok(m.ok, "the balance model loads")
	var roster: RefCounted = m.roster
	var ids: Array = roster.ids()
	ok(ids.size() == 16, "sixteen cars")
	ok(Rating._baked().size() == 16, "rating/scales.json is baked and not stale (run rating/bake_scales.gd)")
	_test_ratings(ids)
	_test_full_upgrade(ids, m)
	_test_parts(ids)
	_test_race_stats(roster)
	_test_colours()
	_test_compare()
	_test_races(roster)
	_test_opponents(m)


func _test_ratings(ids: Array) -> void:
	var t0 := Time.get_ticks_usec()
	var rows := Rating.table({})
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	ok(ms < 250.0, "a rating for all sixteen cars, stock and fully upgraded, takes %.0f ms" % ms)
	var by := {}
	for r: Dictionary in rows:
		by[r.id] = r
		ok(r.rating >= 100 and r.rating <= 999, "%s rating in 100..999" % r.id)
		ok(r.full > r.rating, "%s gains rating when fully upgraded" % r.id)
		ok(r.full <= 999, "%s fully upgraded stays under 1000" % r.id)
	ok(by.blade.rating > by.pip.rating, "Blade rates above Pip (faster benchmark lap)")
	ok(by.vapor.rating > by.blade.rating and by.lumen.rating > by.vapor.rating and by.tempest.rating > by.lumen.rating \
			and by.meridian.rating > by.tempest.rating, "rating rises with level")
	ok(by.blade.full > by.vapor.rating, "a fully upgraded Blade beats a stock Rare car")
	ok(absi(by.blade.full - by.lumen.rating) < 60, "a fully upgraded Blade sits close to a stock car two levels up (Epic): %d against %d" % [by.blade.full, by.lumen.rating])
	ok(Rating.rating("blade", {}) == Rating.rating("blade", {"engine": 0, "body": 0}), "missing parts are stage 0")
	ok(Rating.clean({"engine": 9, "tyres": -2, "brakes": "x"}) == {"engine": 5, "tyres": 0, "brakes": 0, "body": 0}, "stages are cleaned")


func _test_full_upgrade(ids: Array, m: RefCounted) -> void:
	var worst := 0.0
	for id: String in ids:
		var stock := Rating.pct(id, {})
		var full := Rating.pct(id, Rating.full_stages())
		var gain := 1.0 - full / stock
		worst = maxf(worst, absf(gain - 0.035))
		ok(absf(gain - 0.035) < 0.0005, "%s: fully upgraded takes %.3f%% off the benchmark lap (want 3.5%%)" % [id, gain * 100.0])
	ok(worst < 0.0005, "every car within 0.05 points of 3.5%")
	# Whole lap seconds too, for a wheeled car (no lane credit in the way).
	var lap0: float = m.lap_seconds(m.roster.car("blade")["stats"])
	var lap1: float = m.lap_seconds(Rating.stats_with("blade", Rating.full_stages()))
	ok(absf(1.0 - lap1 / lap0 - 0.035) < 0.0005, "Blade lap seconds fall 3.5%%: %.3f to %.3f" % [lap0, lap1])


func _test_parts(ids: Array) -> void:
	for id: String in ["blade", "vapor", "zenith"]:
		var prev := Rating.rating(id, {})
		var st := {"engine": 0, "tyres": 0, "brakes": 0, "body": 0}
		for stage in range(1, 6):
			for p: String in Rating.PARTS:
				st[p] = stage
				var r := Rating.rating(id, st)
				ok(r >= prev, "%s: a stage never lowers the rating" % id)
				prev = r
		ok(prev == Rating.rating(id, Rating.full_stages()), "%s: stepping every part to 5 equals full" % id)
		for p: String in Rating.PARTS:
			var one := Rating.rating(id, {p: 5})
			ok(one > Rating.rating(id, {}), "%s: %s alone helps" % [id, p])
		var pv := Rating.step_preview(id, {"engine": 2}, "engine")
		ok(pv.after >= pv.before and pv.before == Rating.rating(id, {"engine": 2}), "%s: step preview" % id)
		ok(Rating.step_preview(id, {"engine": 5}, "engine").is_empty(), "no step past stage 5")


func _test_race_stats(roster: RefCounted) -> void:
	var base: Dictionary = roster.car_stats("blade")
	var same: Dictionary = Rating.apply_race(base, "blade", {})
	ok(same == base, "stage 0 leaves race stats alone")
	var up: Dictionary = Rating.apply_race(base, "blade", Rating.full_stages())
	ok(up.top_speed > base.top_speed and up.launch_acceleration > base.launch_acceleration \
			and up.tyre_grip > base.tyre_grip and up.brake_deceleration > base.brake_deceleration, "full upgrades raise every car stat")
	ok(up.car_mass == base.car_mass, "upgrades leave the mass alone")
	# The race stats and the rating agree: the same four numbers.
	var rs: Dictionary = Rating.stats_with("blade", Rating.full_stages())
	ok(absf(up.top_speed * 3.6 - float(rs.top_kmh)) < 0.01 and absf(up.tyre_grip - float(rs.grip)) < 0.0001, "race stats equal the rating's stats")
	var bal: Dictionary = Balanced.stats_for("blade", base)
	ok(bool(bal.get("balanced", false)), "Balanced marks its stats")
	ok(Rating.apply_race(bal, "blade", Rating.full_stages()) == bal, "Balanced ignores upgrades")


func _hue_gap(a: Color, b: Color) -> float:
	var d := absf(a.h - b.h)
	return minf(d, 1.0 - d) * 360.0


func _test_colours() -> void:
	var T := preload("res://games/unleashed/style/tokens.gd")
	var g: Color = Rating.colour_of("green")
	var a: Color = Rating.colour_of("amber")
	var r: Color = Rating.colour_of("red")
	ok(g == T.RATING_GREEN and a == T.RATING_AMBER and r == T.RATING_RED, "the verdict colours are the rating tokens")
	for c: Color in [g, a, r]:
		ok(T.contrast(c, T.SURFACE_1) >= 4.5 and T.contrast(c, T.SURFACE_2) >= 4.5, "a verdict colour holds contrast on the card")
		ok(_hue_gap(c, T.EMBER) >= 15.0 or c == a and _hue_gap(c, T.EMBER) >= 15.0, "a verdict colour is apart from the brand ember")
		ok(_hue_gap(c, T.TEAL) >= 40.0, "a verdict colour is apart from the brand teal")
	ok(_hue_gap(r, T.EMBER) >= 15.0 and _hue_gap(a, T.EMBER) >= 15.0, "red and amber are apart from ember")
	# Colour blind players: green and red must differ in brightness (at least 1.8 to 1) and amber from red.
	ok(T.luminance(g) / T.luminance(r) >= 1.8 or (T.luminance(g) + 0.05) / (T.luminance(r) + 0.05) >= 1.8, "green and red differ in brightness")
	ok((T.luminance(a) + 0.05) / (T.luminance(r) + 0.05) >= 1.8, "amber and red differ in brightness")
	ok(T.token_of(g) == "rating_green" and T.token_of(a) == "rating_amber" and T.token_of(r) == "rating_red", "the checker knows them as tokens")


func _test_compare() -> void:
	var g: Dictionary = Rating.compare(300, 300)
	ok(g.tone == "green" and g.words == "Ready" and g.diff == 0, "equal is Ready, green")
	ok(Rating.compare(400, 300).tone == "green", "above is green")
	var a: Dictionary = Rating.compare(260, 300)
	ok(a.tone == "amber" and a.words == "Harder in this car", "40 below is amber")
	ok(Rating.compare(259, 300).tone == "red" and Rating.compare(259, 300).words == "Much harder in this car", "41 below is red")
	ok(Rating.compare(100, 900).tone == "red", "far below is red")
	ok(g.symbol == "check" and a.symbol == "warning", "a symbol backs up the colour")
	ok(g.colour != a.colour and a.colour != Rating.compare(100, 900).colour, "three different colours")
	var blade_stock := Rating.rating("blade", {})
	var s: Dictionary = Rating.next_step("blade", {}, blade_stock + 100, {"blade": blade_stock})
	ok(s.kind == "upgrade" and s.text.begins_with("Upgrade") and s.reach == Rating.rating("blade", Rating.full_stages()), "below with stages left: Upgrade and the rating it could reach")
	var full := Rating.full_stages()
	var sw: Dictionary = Rating.next_step("blade", full, 600, {"blade": Rating.rating("blade", full), "lumen": 640, "pip": 200})
	ok(sw.kind == "swap" and sw.text.begins_with("Fully upgraded: choose a stronger car") and sw.cars == ["lumen"], "fully upgraded: choose a stronger car, with the cars that fit")
	ok(Rating.next_step("blade", {}, 100, {}).kind == "none", "green has no next step")
	ok(Rating.next_step("blade", full, 900, {"blade": 500}).text.contains("None of your cars"), "no car fits is said")


func _test_races(roster: RefCounted) -> void:
	var races: Dictionary = Rating.races()
	var missions: Dictionary = races.missions
	var events: Dictionary = races.events
	ok(missions.size() == 40 and events.size() == 30, "40 story missions and 30 career events have a race rating")
	var chapters: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://games/unleashed/story/chapters.json"))
	# Order along the story, the rating rises smoothly.
	var prev := 0
	var biggest := 0
	var caps := {}
	var path_ids: Array = []
	for c: Dictionary in chapters.chapters:
		var rows: Array = []
		for mid: String in c.missions:
			var mj: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://games/unleashed/story/missions/%s.json" % mid))
			rows.append([int(mj.order), mid, str(mj.slot)])
			caps[mid] = str(c.cap)
		rows.sort()
		for r: Array in rows:
			path_ids.append(r)
	for r: Array in path_ids:
		var d: Dictionary = missions[r[1]]
		ok(d.rating >= prev, "%s: story ratings never fall" % r[1])
		biggest = maxi(biggest, int(d.rating) - prev) if prev > 0 else biggest
		prev = int(d.rating)
		ok(["rookie", "pro", "legend"].has(d.difficulty), "%s has a fixed difficulty" % r[1])
	ok(biggest <= 20, "story ratings rise smoothly (largest step %d)" % biggest)
	ok(missions.c1_m1.rating < missions.c5_boss.rating and missions.c5_boss.rating <= 720, "the story runs from easy to the top of the Odyssey cars")
	var ek: Array = events.keys()
	ek.sort()
	var eprev: int = int(events["d1e1"].rating)
	for d in range(1, 6):
		for i in range(1, 7):
			var e: Dictionary = events["d%de%d" % [d, i]]
			ok(e.rating >= eprev and e.rating - eprev <= 25, "d%de%d: career ratings rise smoothly" % [d, i])
			eprev = int(e.rating)
	# A new player with Blade is Ready for the first missions.
	var blade := Rating.rating("blade", {})
	for mid: String in ["c1_m1", "c1_m2", "c1_m3"]:
		ok(Rating.compare(blade, int(missions[mid].rating)).tone == "green", "%s is Ready for a stock Blade (%d against %d)" % [mid, blade, missions[mid].rating])
	ok(Rating.compare(blade, int(missions.c1_boss.rating)).tone != "green", "the first boss is not a free win for a stock Blade")
	# Required missions never need a car that cannot be had by then: the best fully upgraded car on
	# the starter or bought route, at or under the chapter's cap, reaches the recommended rating.
	var level_rank := {}
	for lv: String in ["common", "rare", "epic", "legendary", "odyssey"]:
		level_rank[lv] = int(roster.level(lv)["rank"])
	for r: Array in path_ids:
		var cap := str(caps[r[1]])
		var best := 0
		for id: String in roster.ids():
			var route := str(roster.car(id)["route"])
			var lv := str(roster.car(id)["level"])
			var got: bool = route in ["starter", "bought"] and level_rank[lv] <= level_rank[cap]
			# Chapter 5 gives loaners of both Odyssey cars.
			if cap == "odyssey" and route == "odyssey":
				got = true
			if got:
				best = maxi(best, Rating.rating(id, Rating.full_stages()))
		ok(best >= int(missions[r[1]].rating), "%s needs rating %d and the best car on hand reaches %d" % [r[1], missions[r[1]].rating, best])
	var dcap := ["common", "rare", "epic", "legendary", "odyssey"]
	for d in range(1, 6):
		var best2 := 0
		for id: String in roster.ids():
			var route2 := str(roster.car(id)["route"])
			if route2 in ["starter", "bought"] and level_rank[str(roster.car(id)["level"])] <= level_rank[dcap[d - 1]]:
				best2 = maxi(best2, Rating.rating(id, Rating.full_stages()))
		for i in range(1, 7):
			ok(best2 >= int(events["d%de%d" % [d, i]].rating) or d == 5, "d%de%d is within reach of a bought car" % [d, i])


func _test_opponents(m: RefCounted) -> void:
	for id: String in ["pip", "lumen", "zenith"]:
		for r in [200, 450, 700]:
			var st: Dictionary = Rating.opponent_stats(id, r)
			var hover := str(m.roster.car(id)["drive_type"]) == "hover"
			var got: int = Rating.rating_of_pct(Balanced.benchmark_pct(m, st, hover))
			ok(absi(got - r) <= 1, "%s set to rating %d rates %d" % [id, r, got])
	ok(Rating.opponent_stats("pip", 300) != Rating.opponent_stats("pip", 500), "opponents follow the race's rating")
