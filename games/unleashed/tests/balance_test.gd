extends SceneTree
## Game balance test (DESIGN.md sections 4A, 4B, 5, 6, 6A), from the data files alone, through the
## balance model (balance/balance_model.gd, numbers in balance/balance.json). Prints the model's
## tables and ends with one line:
##   GAMEBALANCE PASS <n> checks   (exit 0)
##   GAMEBALANCE FAIL <reason>     (exit 1)
## (Not BALANCE: tests/skill_balance_test.gd prints that, for the driven skill laps.)
## Run: godot --headless --path <project> --script res://games/unleashed/tests/balance_test.gd
## Runs in a few seconds; nothing is driven and no save is touched.

const Model := preload("res://games/unleashed/balance/balance_model.gd")

var checks := 0
var failed := ""
var fails := 0
var m: RefCounted


func _initialize() -> void:
	m = Model.new()
	ok(m.ok, "the balance model loads: " + String(m.error))
	if m.ok:
		_cars()
		_skills()
		var avg: Dictionary = _economy()
		_rates(avg)
		_unlocks_and_calendar(avg)
	if failed.is_empty():
		print("GAMEBALANCE PASS %d checks" % checks)
		quit(0)
	else:
		print("GAMEBALANCE FAIL %d of %d checks, first: %s" % [fails, checks, failed])
		quit(1)


func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond:
		fails += 1
		print("  FAIL " + what)
		if failed.is_empty():
			failed = what


# ------------------------------------------------------------------- cars

func _cars() -> void:
	var lap: Dictionary = m.cfg["lap"]
	print("cars (benchmark lap on Saltline, model; %% of %s):" % lap["reference_car"])
	var best: Dictionary = m.best_at()
	var hover_rows: Array = []
	for r: Dictionary in m.car_rows():
		print("  %-9s %-9s %-6s %6.2f s %6.2f%%  target %5.1f±%.1f  %s" % [r["id"], r["level"], r["drive"], r["lap_s"], r["pct"],
				r["target"], r["tol"], "; ".join(best[r["id"]])])
		ok(String(r["band"]).is_empty(), "%s is outside its level band: %s" % [r["id"], r["band"]])
		ok(not (best[r["id"]] as Array).is_empty(), "%s is best at nothing an event asks for" % r["id"])
		if r["drive"] == "wheels":
			ok(absf(float(r["pct"]) - float(r["target"])) <= float(r["tol"]) + 0.0001,
					"%s benchmark %.2f%% is off its level target %.1f%% ±%.1f" % [r["id"], r["pct"], r["target"], r["tol"]])
		else:
			# A hover car trades grip and braking (the hover band scales of levels.json) for water lanes only
			# it can use (at most 0.8 s a lap). Lead decision 2026-12-14: with its lane it is within 1.5% of
			# its level's wheeled mean, without it within 3%; and it never beats every wheeled car of its level.
			hover_rows.append(r)
	# The model agrees with driven benchmark laps.
	var after: Dictionary = lap["measured"]["after"]
	for id: String in after:
		var model_s: float = m.car_lap(id)
		var err := 100.0 * absf(model_s - float(after[id])) / float(after[id])
		print("  measured %-9s %.2f s, model %.2f s (%.2f%%)" % [id, after[id], model_s, err])
		ok(err <= float(lap["max_model_error_pct"]), "the lap model is %.2f%% off the driven lap of %s" % [err, id])
	# Levels: steps and the whole ladder.
	var means: Dictionary = m.level_means()
	var lane_pct := 100.0 * float(lap["hover_lane_s"]) / float(m.car_lap(String(lap["reference_car"])))
	var lv_doc: Dictionary = Model._read("res://games/unleashed/roster/levels.json")
	ok(float(lv_doc["hover_grip_scale"]) < 0.95 and float(lv_doc["hover_brake_scale"]) < 1.0, "hover grip scale %.2f is not clearly below wheels" % float(lv_doc["hover_grip_scale"]))
	for r: Dictionary in hover_rows:
		var mean := float(means[r["level"]])
		var with_lane := float(r["pct"]) - lane_pct - mean
		var without := float(r["pct"]) - mean
		var fastest := INF
		for w: Dictionary in m.car_rows():
			if w["level"] == r["level"] and w["drive"] == "wheels":
				fastest = minf(fastest, float(w["pct"]))
		print("  hover %-7s %.2f%%: %+.2f%% on the %s wheeled mean with its water lane, %+.2f%% without" % [r["id"], r["pct"], with_lane, r["level"], without])
		ok(with_lane <= float(lap["hover_max_with_lane_pct"]) + 0.0001, "hover %s is %+.2f%% off its level with its lane (at most %.1f%%)" % [r["id"], with_lane, lap["hover_max_with_lane_pct"]])
		ok(without <= float(lap["hover_max_without_lane_pct"]) + 0.0001, "hover %s is %+.2f%% off its level without a lane (at most %.1f%%)" % [r["id"], without, lap["hover_max_without_lane_pct"]])
		ok(float(r["pct"]) > fastest, "hover %s %.2f%% beats every wheeled car of its level" % [r["id"], r["pct"]])
	var prev := -1.0
	for lv: String in Model.CAPS:
		if not means.has(lv):
			continue
		print("  level %-9s mean %.2f%%%s" % [lv, means[lv], "" if prev < 0.0 else "  step %.2f%%" % (prev - float(means[lv]))])
		if prev >= 0.0:
			ok(prev - float(means[lv]) <= float(lap["max_step_pct"]) + 0.0001, "the step to %s is %.2f%% of lap time (at most %.1f%%)" % [lv, prev - float(means[lv]), lap["max_step_pct"]])
			ok(prev - float(means[lv]) > 0.0, "%s is not faster than the level below" % lv)
		prev = float(means[lv])
	var pair := 0.0
	for id: String in m.roster.ids():
		if (m.roster.car(id)["skills"] as Array).size() == 2:
			pair = maxf(pair, m.pair_gain_pct(id, 3))
	var ladder := float(means["common"]) - float(means["odyssey"]) + pair
	print("  ladder Common to Odyssey with its pair: %.2f%% (at most %.1f%%)" % [ladder, lap["max_ladder_pct"]])
	ok(ladder <= float(lap["max_ladder_pct"]), "the ladder spans %.2f%% of lap time" % ladder)
	var dom: Array = m.dominated_pairs()
	ok(dom.is_empty(), "inside one level a car beats another on every axis: %s" % str(dom))
	# Unlock only and Odyssey cars: desirable (best at something), never required (every event can
	# be met by a bought car or a loaner of the right drive type).
	for lv: String in Model.CAPS:
		for drive: String in ["wheels", "hover"]:
			var buyable := false
			for id: String in m.roster.ids():
				var c: Dictionary = m.roster.car(id)
				if String(c["drive_type"]) == drive and int(m.roster.level(String(c["level"]))["rank"]) <= Model.CAPS.find(lv) + 1 \
						and String(c["route"]) in ["bought", "starter"]:
					buyable = true
			if lv == "common" and drive == "hover":
				continue
			ok(buyable, "a %s event at the %s cap needs a car nobody can buy" % [drive, lv])


# ----------------------------------------------------------------- skills

func _skills() -> void:
	var sk: Dictionary = m.skills_doc
	var caps: Dictionary = sk["caps"]
	var cfgs: Dictionary = m.cfg["skills"]
	print("skills (lap gain %%, model Rank I / Rank III, measured Rank III; race value s a use; uptime):")
	for r: Dictionary in m.skill_rows():
		print("  %-12s %-9s %-9s I %+.2f  III %+.2f  measured %s  race %+.2f s  uptime %.0f%%  III/I %.2f" % [r["id"], r["car"], r["kind"],
				r["gain1"], r["gain3"], "n/a" if r["measured3"] == null else "%+.2f" % float(r["measured3"]), r["race_s"],
				100.0 * float(r["uptime"]), r["rank_ratio"]])
		ok(float(r["gain3"]) <= float(caps["single_pct"]) + 0.0001, "%s gains %.2f%% at Rank III (cap %.1f%%)" % [r["id"], r["gain3"], caps["single_pct"]])
		if r["measured3"] != null and not (cfgs["measured_with"] as Dictionary).has(r["id"]):
			ok(float(r["measured3"]) <= float(caps["single_pct"]) + 0.0001, "%s measured %.2f%% (cap %.1f%%)" % [r["id"], r["measured3"], caps["single_pct"]])
		ok(not String(r["counter"]).is_empty(), "%s has no counter" % r["id"])
		ok(float(r["uptime"]) <= float(cfgs["max_uptime"]), "%s is on %.0f%% of a lap: nearly always on" % [r["id"], 100.0 * float(r["uptime"])])
		ok(float(r["rank_ratio"]) <= float(cfgs["max_rank3_over_rank1"]) + 0.0001, "%s Rank III is %.2f times Rank I" % [r["id"], r["rank_ratio"]])
		ok(float(r["gain3"]) - float(r["gain1"]) <= 0.5 + 0.0001, "%s Rank III adds %.2f%% of lap time over Rank I" % [r["id"], float(r["gain3"]) - float(r["gain1"])])
		# Worth carrying: a lap gain, or a race value above what its Charge cell would buy as boost.
		ok(float(r["gain3"]) > 0.0 or float(r["race_s"]) > 0.0, "%s is worth nothing: %+.2f%% a lap, %+.2f s a use in a race" % [r["id"], r["gain3"], r["race_s"]])
		if r["kind"] == "triggered":
			ok(int(r["cost"]) >= 1 and float((r["cooldown"] as Array)[0]) >= 8.0, "%s is free or nearly always ready" % r["id"])
	for id: String in m.roster.ids():
		if (m.roster.car(id)["skills"] as Array).size() == 2:
			var g: float = m.pair_gain_pct(id, 3)
			var key := "pair_" + id
			var meas: Variant = (cfgs["measured_rank3_pct"] as Dictionary).get(key, null)
			print("  pair %-9s model %+.2f%%  measured %s" % [id, g, "n/a" if meas == null else "%+.2f" % float(meas)])
			ok(g <= float(caps["pair_pct"]) + 0.0001, "%s pair gains %.2f%% (cap %.1f%%)" % [id, g, caps["pair_pct"]])
			if meas != null:
				ok(float(meas) <= float(caps["pair_pct"]), "%s pair measured %.2f%%" % [id, meas])


# ---------------------------------------------------------------- economy

func _economy() -> Dictionary:
	var tg: Dictionary = m.cfg["targets"]
	var tol := float(tg["tolerance"])
	var careers := {}
	for kind: String in ["new", "average", "skilled"]:
		careers[kind] = m.career_avg(kind)
	print("economy (simulated careers, %d events an hour; coins / Embers EARNED by the end of the hour):" % int(m.cfg["sim"]["events_per_hour"]))
	print("  hour | new at Rookie      | average at Pro (design)              | skilled at Legend")
	for h in [1, 2, 5, 10, 15, 20]:
		var a: Dictionary = careers["average"]["hours_avg"][h]
		var want: Dictionary = (tg["average"] as Dictionary).get(str(h), {})
		print("  %4d | %7d / %5d | %7d / %5d (%s) | %7d / %5d" % [h, careers["new"]["hours_avg"][h]["coins"], careers["new"]["hours_avg"][h]["embers"],
				a["coins"], a["embers"], "%d / %d" % [want["coins"], want["embers"]] if not want.is_empty() else "-",
				careers["skilled"]["hours_avg"][h]["coins"], careers["skilled"]["hours_avg"][h]["embers"]])
	for kind: String in ["new", "average", "skilled"]:
		var c: Dictionary = careers[kind]
		var cars: Array = []
		for id: String in c["cars"]:
			cars.append("%s %.1f" % [id, c["cars"][id]])
		var dist: Array = []
		for d: int in c["districts"]:
			dist.append("D%d %.1f" % [d, c["districts"][d]])
		var h20: Dictionary = c["hours"][20]
		print("  %s: cars by hour: %s" % [kind, ", ".join(cars)])
		print("  %s: districts open by hour: %s; stars %d; settled %d; mastery 10 cars %d; trials %d" % [kind, ", ".join(dist), h20["stars"], h20["settled"], h20["mastery10"], h20["trials"]])
		print("  %s: hour 20 left %d coins, %d Embers; most held %d coins, %d Embers; Ember sinks left %d; longest wait for the next thing %.0f min (%s); longest gap between purchases %.0f min; Knockout wins %d" % [
				kind, h20["left_c"], h20["left_e"], c["max_coins_idle"], c["max_embers_idle"], h20["ember_sinks_left"], c["dead_end_min"], c.get("dead_end_at", ""), c["max_buy_gap_min"], h20["ko_wins"]])
		print("  %s: mastery at hour 20: %s" % [kind, h20["mastery"]])
		var src: Array = []
		for s: String in c["sources"]:
			src.append("%s %d/%d" % [s, c["sources"][s]["coins"], c["sources"][s]["embers"]])
		print("  %s: earned by source (run 0, coins/Embers): %s" % [kind, ", ".join(src)])
		# No dead end: in the first 10 hours (the garage being built) the next thing is never more than
		# about 20 minutes away; later, when only Ember sinks priced 250 to 600 remain, at most an hour.
		print("  %s: longest wait for the next thing: hours 1 to 10 %.0f min, hours 11 to 20 %.0f min" % [kind, c.get("dead_end_early_min", 0.0), c.get("dead_end_late_min", 0.0)])
		ok(float(c.get("dead_end_early_min", 0.0)) <= float(tg["dead_end_minutes"]) + 0.01, "%s player waits %.0f minutes for the next thing to buy in hours 1 to 10" % [kind, c.get("dead_end_early_min", 0.0)])
		ok(float(c.get("dead_end_late_min", 0.0)) <= float(tg["dead_end_late_minutes"]) + 0.01, "%s player waits %.0f minutes for the next thing to buy in hours 11 to 20" % [kind, c.get("dead_end_late_min", 0.0)])
		ok(int(h20["ember_sinks_left"]) > int(h20["left_e"]), "%s player has nothing left to spend Embers on by hour 20" % kind)
	# The three hour targets of the design, within the tolerance, for the average player.
	var avg: Dictionary = careers["average"]
	for hs: String in tg["average"]:
		var h := int(hs)
		var got: Dictionary = avg["hours_avg"][h]
		var want: Dictionary = tg["average"][hs]
		for cur: String in ["coins", "embers"]:
			var ratio := float(got[cur]) / float(want[cur])
			ok(absf(ratio - 1.0) <= tol + 0.0001, "hour %d %s earned %d are %+.1f%% off the design's %d (within %.0f%%)" % [h, cur, got[cur], (ratio - 1.0) * 100.0, want[cur], tol * 100.0])
		for car: String in tg["owns"][hs]:
			ok((avg["hours"][h]["owned"] as Array).has(car), "hour %d: the average player does not own %s yet" % [h, car])
	# Difficulty: Rookie is not punished, Legend is worth it.
	var r20 := float(careers["new"]["hours_avg"][20]["coins"]) / float(avg["hours_avg"][20]["coins"])
	var l20 := float(careers["skilled"]["hours_avg"][20]["coins"]) / float(avg["hours_avg"][20]["coins"])
	print("  hour 20 coins against the average player: new at Rookie %.2f, skilled at Legend %.2f" % [r20, l20])
	ok(r20 >= float(tg["rookie_min_of_pro"]), "a new player at Rookie earns only %.2f of the average player's coins" % r20)
	ok(l20 >= float(tg["legend_min_over_pro"]), "a skilled player at Legend earns only %.2f of the average player's coins" % l20)
	# The 20 minute session of the design (District 1, a new player at Pro): first four sessions of the average player.
	var s0: Dictionary = careers["average"]["hours"][1]
	print("  average player's first hour per 20 minutes: %d coins, %d Embers (design session %s coins, %s Embers)" % [
			int(s0["coins"]) / 3, int(s0["embers"]) / 3, str(tg["session_coins"]), str(tg["session_embers"])])
	ok(int(s0["coins"]) / 3 >= int(tg["session_coins"][0]) and int(s0["coins"]) / 3 <= int(tg["session_coins"][1]), "a first hour session earns %d coins" % (int(s0["coins"]) / 3))
	ok(int(s0["embers"]) / 3 >= int(tg["session_embers"][0]) and int(s0["embers"]) / 3 <= int(tg["session_embers"][1]), "a first hour session earns %d Embers" % (int(s0["embers"]) / 3))
	# Embers stay unbuyable: no store product, no non driving source.
	var cat: RefCounted = m.catalog
	for pid: String in cat.prices["store"]["products"]:
		var pr: Dictionary = cat.prices["store"]["products"][pid]
		ok(not pr.has("embers") and not pr.has("licence"), "store product %s sells Embers or a licence" % pid)
	for src2: String in ["store_sim", "admin", "purchase"]:
		ok(not cat.is_ember_source(src2), "%s is an Ember source" % src2)
	return avg


func _rates(avg: Dictionary) -> void:
	var tg: Dictionary = m.cfg["targets"]
	var r: Dictionary = m.rates(avg)
	print("rates (one race, District 3, settled average player, against a car at the cap):")
	print("  underdog one level below %.2f, two below %.2f; loaner %.2f; Rookie %.2f; Legend %.2f" % [r["underdog_1"], r["underdog_2"], r["loaner"], r["rookie_race"], r["legend_race"]])
	print("  farming an hour in District 5: career replays %d, Versus %d, story replays %d; the career pays %d an hour over hours 15 to 20 (%d over 20 hours)" % [
			r["farm_career_hour"], r["farm_versus_hour"], r["farm_story_hour"], r["career_hour_late"], r["career_hour_all"]])
	for k: String in ["underdog_1", "underdog_2"]:
		ok(float(r[k]) >= float(tg["underdog_min"]), "%s pays %.2f of a car at the cap: lower cars are not worth driving" % [k, r[k]])
		ok(float(r[k]) <= float(tg["underdog_max"]), "%s pays %.2f of a car at the cap: the lower car is the best income" % [k, r[k]])
	ok(float(r["loaner"]) >= float(tg["loaner_min"]) and float(r["loaner"]) < float(r["underdog_1"]), "a loaner pays %.2f: below an owned car, above nothing" % r["loaner"])
	ok(float(r["farm_versus_hour"]) <= float(r["career_hour_late"]) * float(tg["farm_max_of_career"]), "Versus farming pays %d an hour, above the career's %d" % [r["farm_versus_hour"], r["career_hour_late"]])
	ok(float(r["farm_story_hour"]) <= float(r["career_hour_late"]) * float(tg["farm_max_of_career"]), "story replays pay %d an hour, above the career's %d" % [r["farm_story_hour"], r["career_hour_late"]])
	ok(float(r["farm_career_hour"]) <= float(r["career_hour_late"]) * 1.15, "replaying the best event pays %d an hour, well above playing on (%d)" % [r["farm_career_hour"], r["career_hour_late"]])
	ok(float(r["rookie_race"]) >= float(tg["rookie_min_of_pro"]) and float(r["legend_race"]) >= 1.0, "difficulty pay: Rookie %.2f, Legend %.2f of Pro" % [r["rookie_race"], r["legend_race"]])
	# The design's rule on Embers and difficulty, decided in the balance pass: Embers do not scale.
	var rw: Dictionary = m.catalog.rewards
	ok(not rw.has("difficulty_embers"), "rewards.json scales Embers by difficulty")


func _unlocks_and_calendar(avg: Dictionary) -> void:
	var tg: Dictionary = m.cfg["targets"]
	print("unlocks (average player, hour): %s; skilled: %s" % [str(avg["unlocks"]), str(m.career("skilled")["unlocks"])])
	for car: String in tg["unlock_hours"]:
		var limit := float(tg["unlock_hours"][car])
		if car == "halo":
			continue   # the design has 3 of 5 grudges settled at hour 20: reported only
		ok((avg["unlocks"] as Dictionary).has(car) and float(avg["unlocks"][car]) <= limit,
				"%s is not unlocked by hour %.0f for the average player (%s)" % [car, limit, str(avg["unlocks"].get(car, "never"))])
	var weeks: float = m.odyssey_weeks(2)
	print("  Odyssey: a 3 day a week player with 2 trials a play day owns both cars within %.1f weeks of becoming eligible (worst start day)" % weeks)
	ok(weeks <= float(tg["odyssey_weeks_3_days"]), "both Odyssey cars take %.1f weeks at 3 days a week" % weeks)
