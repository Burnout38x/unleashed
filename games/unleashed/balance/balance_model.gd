extends RefCounted
## The balance model (DESIGN.md sections 4A, 4B, 5, 6, 6A). From the data files alone it works out:
##   cars    a benchmark lap time for every car (point mass over the Saltline centre line, planned
##           as the S2 autopilot plans its benchmark lap), the % against the reference car, the
##           level target, band and dominance problems, and what each car is best at.
##   skills  each skill's lap value (measured on the grey track, plus a Charge cell model) and its
##           value in a race for the defensive ones; Rank III against Rank I; uptime.
##   economy a simulated career for three players (new at Rookie, average at Pro, skilled at Legend
##           with dailies and the calendar), through the game's own Economy functions: coins and
##           Embers by hour, purchases, time to each car and district, dead ends, piles; plus the
##           farming, Underdog, loaner and difficulty rates.
## No class_name. Use:
##   const Model := preload("res://games/unleashed/balance/balance_model.gd")
##   var m = Model.new()              # loads balance.json and the game's data
##   m.car_rows(), m.skill_rows(), m.career("average"), m.rates()
## Data paths can be overridden (tests of old data): Model.new({"roster_dir": ..., "prices": ..., "rewards": ...})

const Roster := preload("res://games/unleashed/roster/roster.gd")
const Catalog := preload("res://games/unleashed/economy/catalog.gd")
const Economy := preload("res://games/unleashed/economy/economy.gd")
const Profile := preload("res://games/unleashed/progress/profile.gd")
const Career := preload("res://games/unleashed/progress/career.gd")

const DIR := "res://games/unleashed/balance/"
const SKILLS_PATH := "res://games/unleashed/skills/skills.json"
const CALENDAR_PATH := "res://games/unleashed/calendar/data/odyssey.json"
const CAPS := ["common", "rare", "epic", "legendary", "odyssey"]
const BUY_ORDER := ["pip", "ridge", "bruiser", "vapor", "skiff", "lumen", "arc", "mantis", "tempest"]
const BOSSES := ["vex", "marrow", "tallis", "corvo", "sable"]
const GRUDGE_DRIVERS := ["wren", "dune", "kite", "brask", "ilse"]

var cfg: Dictionary = {}
var roster: RefCounted
var catalog: RefCounted
var skills_doc: Dictionary = {}
var calendar_doc: Dictionary = {}
var ok := false
var error := ""
var _curv := PackedFloat32Array()
var _seg := 2.0
var _lap_cache := {}
var last_next_item := ""
## Skill values in force when a skill was measured (see skill_gain_pct).
var _ov := {}


func _init(paths: Dictionary = {}) -> void:
	cfg = _read(String(paths.get("balance", DIR + "balance.json")))
	roster = Roster.load_dir(String(paths.get("roster_dir", "res://games/unleashed/roster/")))
	if cfg.is_empty() or roster == null or not roster.ok:
		error = "balance.json or the roster did not load"
		return
	catalog = Catalog.load_all(String(paths.get("prices", "res://games/unleashed/economy/data/prices.json")),
			String(paths.get("rewards", "res://games/unleashed/economy/data/rewards.json")), roster)
	skills_doc = _read(String(paths.get("skills", SKILLS_PATH)))
	calendar_doc = _read(String(paths.get("calendar", CALENDAR_PATH)))
	var track := _read(String(cfg["lap"]["track"]))
	if track.is_empty() or skills_doc.is_empty():
		error = "track.json or skills.json did not load"
		return
	_build_curvature(track)
	ok = true


static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return v if v is Dictionary else {}


# ======================================================================= cars

func _build_curvature(track: Dictionary) -> void:
	var pts: Array = track["centre"]
	var n := pts.size()
	_seg = float(track["length_m"]) / n
	var span := int(cfg["lap"].get("span", 3))
	var raw := PackedFloat32Array()
	raw.resize(n)
	for i in n:
		var a: Array = pts[(i - span + n) % n]
		var b: Array = pts[i]
		var c: Array = pts[(i + span) % n]
		var h1 := atan2(float(b[2]) - float(a[2]), float(b[0]) - float(a[0]))
		var h2 := atan2(float(c[2]) - float(b[2]), float(c[0]) - float(b[0]))
		raw[i] = absf(wrapf(h2 - h1, -PI, PI)) / (span * _seg)
	var sm := int(cfg["lap"].get("smooth", 2))
	_curv.resize(n)
	for i in n:
		var s := 0.0
		for j in range(-sm, sm + 1):
			s += raw[(i + j + n) % n]
		_curv[i] = s / (2 * sm + 1)


## Lap seconds for stats {top_kmh, launch, grip, brake}; brake_hi multiplies braking above 120 km/h.
func lap_seconds(stats: Dictionary, brake_hi: float = 1.0) -> float:
	var key := "%s|%s|%s|%s|%s" % [stats["top_kmh"], stats["launch"], stats["grip"], stats["brake"], brake_hi]
	if _lap_cache.has(key):
		return _lap_cache[key]
	var top := float(stats["top_kmh"]) / 3.6
	var lat := float(cfg["lap"]["lat_per_grip"]) * float(stats["grip"])
	var br := float(cfg["lap"]["brake_plan"]) * float(stats["brake"]) / 18.0
	var acc := float(stats["launch"])
	var n := _curv.size()
	var v := PackedFloat32Array()
	v.resize(n)
	for i in n:
		v[i] = minf(top, sqrt(lat / maxf(_curv[i], 0.000001)))
	for _pass in 2:
		for i in n:
			var j := (i + 1) % n
			var a := acc * (1.0 - pow(v[i] / top, 2.0))
			v[j] = minf(v[j], sqrt(v[i] * v[i] + 2.0 * a * _seg))
		for k in n:
			var i := n - 1 - k
			var j := (i - 1 + n) % n
			var b := br * (brake_hi if v[i] > 120.0 / 3.6 else 1.0)
			v[j] = minf(v[j], sqrt(v[i] * v[i] + 2.0 * b * _seg))
	var t := 0.0
	for i in n:
		t += _seg / maxf(0.5 * (v[i] + v[(i + 1) % n]), 1.0)
	_lap_cache[key] = t
	return t


func car_lap(id: String) -> float:
	return lap_seconds(roster.car(id)["stats"])


## One row per car: id, level, rank, drive, lap_s, pct (of the reference car), target, tol, off_target.
func car_rows() -> Array:
	var ref := car_lap(String(cfg["lap"]["reference_car"]))
	var out: Array = []
	for id: String in roster.ids():
		var c: Dictionary = roster.car(id)
		var lv: Dictionary = roster.level(String(c["level"]))
		var t := car_lap(id)
		var pct := 100.0 * t / ref
		out.append({"id": id, "level": String(c["level"]), "rank": int(lv["rank"]), "drive": String(c["drive_type"]),
				"lap_s": t, "pct": pct, "target": float(lv["lap_pct"]), "tol": float(lv["lap_tol"]),
				"route": String(c["route"]), "stats": c["stats"], "extras": c.get("extras", {}), "skills": c["skills"],
				"band": roster.in_band(id)})
	return out


## The fastest benchmark % (of the reference car) a car of this level can have inside its band.
func band_best_pct(level_id: String, hover: bool) -> float:
	var lv: Dictionary = roster.level(level_id)
	var gs := float(cfg_levels("hover_grip_scale", 0.77)) if hover else 1.0
	var bs := float(cfg_levels("hover_brake_scale", 0.8333)) if hover else 1.0
	var st := {"top_kmh": float(lv["top_kmh"][1]), "launch": float(lv["launch"][1]),
			"grip": floorf(float(lv["grip"][1]) * gs * 100.0) / 100.0, "brake": floorf(float(lv["brake"][1]) * bs * 10.0) / 10.0}
	return 100.0 * lap_seconds(st) / car_lap(String(cfg["lap"]["reference_car"]))


func cfg_levels(key: String, fallback: Variant) -> Variant:
	var doc := _read("res://games/unleashed/roster/levels.json")
	return doc.get(key, fallback)


## Mean benchmark % by level and the steps between levels (wheeled cars only: hover cars trade
## lap time for water lanes and are judged separately).
func level_means() -> Dictionary:
	var sums := {}
	var counts := {}
	for r: Dictionary in car_rows():
		if r["drive"] == "hover":
			continue
		sums[r["level"]] = float(sums.get(r["level"], 0.0)) + float(r["pct"])
		counts[r["level"]] = int(counts.get(r["level"], 0)) + 1
	var out := {}
	for lv: String in CAPS:
		if counts.has(lv):
			out[lv] = float(sums[lv]) / int(counts[lv])
	return out


## Axes a car can be better on: lap pace pieces, contact (mass), and the traits events ask for.
func axes(r: Dictionary) -> Dictionary:
	var s: Dictionary = r["stats"]
	var hover: bool = r["drive"] == "hover"
	var ex: Dictionary = r["extras"]
	return {"top": float(s["top_kmh"]), "launch": float(s["launch"]),
			"grip": float(s["grip"]) / (float(cfg_levels("hover_grip_scale", 0.92)) if hover else 1.0),
			"brake": float(s["brake"]) / (float(cfg_levels("hover_brake_scale", 0.88)) if hover else 1.0),
			"mass": float(s["mass_kg"]), "water": 1.0 if hover else 0.0, "offroad": float(ex.get("offroad_grip", 0.0)),
			"drift": float(ex.get("drift_tyre_grip", 0.0)), "skill": float((r["skills"] as Array).size())}


## Pairs [a, b] inside one level where a is at least as good as b on every axis and better on one.
func dominated_pairs() -> Array:
	var rows := car_rows()
	var out: Array = []
	for a: Dictionary in rows:
		for b: Dictionary in rows:
			if a["id"] == b["id"] or a["level"] != b["level"]:
				continue
			var xa := axes(a)
			var xb := axes(b)
			var all_ge := true
			var one_gt := false
			for k: String in xa:
				if float(xa[k]) < float(xb[k]) - 0.0001:
					all_ge = false
				elif float(xa[k]) > float(xb[k]) + 0.0001:
					one_gt = true
			if all_ge and one_gt:
				out.append([a["id"], b["id"]])
	return out


## What each car is best at inside its level, in words an event asks for (cap, drive rule, mode).
func best_at() -> Dictionary:
	var rows := car_rows()
	var out := {}
	for r: Dictionary in rows:
		var why: Array = []
		var peers: Array = rows.filter(func(x: Dictionary) -> bool: return x["level"] == r["level"])
		var wheels: Array = peers.filter(func(x: Dictionary) -> bool: return x["drive"] == "wheels")
		var hovers: Array = rows.filter(func(x: Dictionary) -> bool: return x["drive"] == "hover" and int(x["rank"]) <= int(r["rank"]))
		if r["drive"] == "wheels" and _min_of(wheels, "pct") == float(r["pct"]):
			why.append("fastest lap at the %s cap" % r["level"])
		if r["drive"] == "hover" and _min_of(hovers, "pct") == float(r["pct"]):
			why.append("best car for Hover only events at the %s cap and the water lanes" % r["level"])
		var ax := axes(r)
		for k: String in ["top", "launch", "brake", "mass"]:
			var best := true
			for p: Dictionary in peers:
				if p["id"] != r["id"] and float(axes(p)[k]) >= float(ax[k]):
					best = false
			if best:
				why.append({"top": "highest top speed (fast layouts, slipstream passes)", "launch": "quickest launch (Knockout restarts, tight Sprints)",
						"brake": "hardest brakes (the wheeled chicane sectors)", "mass": "heaviest (Knockout pack fights, side checks)"}[k])
		if float(ax["offroad"]) > 0.0:
			why.append("off road grip %.2f (gravel and grass lines)" % ax["offroad"])
		if float(ax["drift"]) > 0.0:
			why.append("drift grip %.2f (drift trials, Charge from drifting)" % ax["drift"])
		if (r["skills"] as Array).size() > 0 and why.is_empty():
			why.append("its skill: " + ", ".join(r["skills"]))
		out[r["id"]] = why
	return out


func _min_of(rows: Array, key: String) -> float:
	var m := INF
	for r: Dictionary in rows:
		m = minf(m, float(r[key]))
	return m


# ===================================================================== skills

func _skill(id: String) -> Dictionary:
	return (skills_doc["skills"] as Dictionary).get(id, {})


func _val(id: String, key: String, rank: int) -> float:
	if _ov.has(key):
		return float(_ov[key])
	var v: Array = _skill(id)["values"][key]
	if rank == 1:
		return float(v[0])
	if rank == 3:
		return float(v[1])
	return (float(v[0]) + float(v[1])) * 0.5


## Lap gain % of one skill at a rank: the measured Rank III gain (tests/skill_balance_test.gd), moved by
## what the model says the skill's numbers changed since that measurement (balance.json measured_with)
## and by the rank. A skill never measured is the model alone.
func skill_gain_pct(id: String, rank: int) -> float:
	var sk: Dictionary = cfg["skills"]
	var model := _model_gain(id, rank)
	var meas: Variant = (sk["measured_rank3_pct"] as Dictionary).get(id, null)
	if meas == null:
		return model
	_ov = (sk["measured_with"] as Dictionary).get(id, {})
	var at_measure := _model_gain(id, 3)
	_ov = {}
	return float(meas) + model - at_measure


## The model alone. Charge passives: extra cells a lap x the value of a cell. Speed skills: their
## carried speed against a boost cell's. Skills it has no handle on: 0 (their measured gain stands).
func _model_gain(id: String, rank: int) -> float:
	var sk: Dictionary = cfg["skills"]
	var cell := float(sk["cell_value_pct"])
	var base: Dictionary = skills_doc["base_rules"]
	match id:
		"afterglow":
			return (_val(id, "clean_exit_bonus", rank) - float(base["clean_exit_bonus"])) * float(sk["clean_exits_per_lap"]) * cell
		"echo_charge":
			return (_val(id, "unleash_refund", rank) + 0.25 * 0.5) * float(sk["unleash_per_lap"]) * cell * 0.8
		"ghostline":
			var reach := _val(id, "slipstream_length", rank) / float(base["slipstream_length"])
			var draft := float(sk["draft_s_per_lap"]) * minf(reach, 1.3)
			return (_val(id, "slipstream_fill", rank) * draft - float(base["slipstream_fill"]) * float(sk["draft_s_per_lap"])) * cell * 0.3
		"late_apex":
			var ref := lap_seconds(roster.car("wraith")["stats"])
			var with := lap_seconds(roster.car("wraith")["stats"], _val(id, "brake_mult", rank))
			return 100.0 * (ref - with) / ref + _val(id, "pass_bonus", rank) * cell * 0.5
		"overdrive":
			# Carried speed per cell against a boost cell: (mult - 1) reached within the cell's seconds.
			var od := _boost_reach(_val(id, "boost_top_mult", rank), _val(id, "seconds_per_cell", rank))
			var bc := _boost_reach(float(base["boost_top_mult"]), float(base["seconds_per_cell"]))
			return (od / bc - 1.0) * cell * 2.0
		"slingshot":
			var sl := _sling_reach(_val(id, "kick_kmh", rank), _val(id, "top_mult", rank), _val(id, "duration", rank))
			var bc2 := _boost_reach(float(base["boost_top_mult"]), float(base["seconds_per_cell"]))
			return (sl / bc2 - 1.0) * cell
		_:
			return 0.0


## Speed above top (as a share of top) a boost reaches in its seconds, from top speed (car.gd's boost:
## kick 3 m/s, push 11 m/s2 fading to the boosted top, the engine's hold above 80%).
func _boost_reach(mult: float, seconds: float) -> float:
	var top := 60.0
	var v := top + 3.0
	var target := top * mult
	var t := 0.0
	while t < seconds and v < target:
		var r := clampf(v / target, 0.0, 1.0)
		v += (11.0 * (1.0 - r * r) + 12.0 * minf(1.0, pow(v / top, 2.0))) / 60.0
		v = minf(v, target)
		t += 1.0 / 60.0
	return (v - top) / top


## Slingshot: an instant kick, then the engine alone pulls toward top x mult; the speed is carried.
func _sling_reach(kick_kmh: float, mult: float, seconds: float) -> float:
	var top := 60.0
	var target := top * mult
	var v := minf(top + kick_kmh / 3.6, target)
	var t := 0.0
	while t < seconds and v < target:
		var r := clampf(v / target, 0.0, 1.0)
		v = minf(v + 12.0 * (1.0 - r * r) / 60.0, target)
		t += 1.0 / 60.0
	return (v - top) / top


## Seconds a use saves in a race (defensive and contact skills), net of the boost cell it costs.
func skill_race_value_s(id: String) -> float:
	var rv: Dictionary = cfg["skills"]["race_value"]
	var lap := float(cfg["skills"]["lap_s"])
	var cell_s := float(cfg["skills"]["cell_value_pct"]) / 100.0 * lap
	if not rv.has(id):
		return skill_gain_pct(id, 3) / 100.0 * lap
	return float(rv[id]["saves_s"]) * float(rv[id]["chance"]) - (cell_s if int(_skill(id)["cost"]) > 0 else 0.0)


func skill_rows() -> Array:
	var out: Array = []
	var sk: Dictionary = cfg["skills"]
	var cells := float(sk["cells_per_lap"])
	var lap := float(sk["lap_s"])
	for id: String in skills_doc["skills"]:
		var s: Dictionary = skills_doc["skills"][id]
		if not bool(s.get("enabled", true)):
			continue
		var cd: Array = s["cooldown"]
		var dur := 0.0
		if (s["values"] as Dictionary).has("duration"):
			dur = _val(id, "duration", 3)
		elif (s["values"] as Dictionary).has("ghost_time"):
			dur = _val(id, "ghost_time", 3)
		elif (s["values"] as Dictionary).has("mark_time"):
			dur = _val(id, "mark_time", 3)
		var uptime := 0.0
		if int(s["cost"]) > 0:
			# Uses a lap are capped by cooldown and by cells (it shares them with boost and Unleash).
			var uses := minf(lap / maxf(float(cd[0]), 1.0), cells)
			uptime = uses * dur / lap
		var g1 := skill_gain_pct(id, 1)
		var g3 := skill_gain_pct(id, 3)
		out.append({"id": id, "car": String(s["car"]), "kind": String(s["kind"]), "cost": int(s["cost"]), "cooldown": cd,
				"gain1": g1, "gain3": g3, "measured3": (sk["measured_rank3_pct"] as Dictionary).get(id, null),
				"race_s": skill_race_value_s(id), "uptime": uptime, "counter": String(s.get("counter", "")),
				"rank_ratio": _rank_ratio(id)})
	return out


## Largest Rank III / Rank I ratio among the skill's numbers that change (cooldowns count inverted).
func _rank_ratio(id: String) -> float:
	var s := _skill(id)
	var worst := 1.0
	for k: String in s["values"]:
		var v: Array = s["values"][k]
		if absf(float(v[0])) > 0.0001 and absf(float(v[1]) - float(v[0])) > 0.0001:
			var r := float(v[1]) / float(v[0])
			worst = maxf(worst, maxf(r, 1.0 / r) if k != "seconds_per_cell" else r)
	var cd: Array = s["cooldown"]
	if float(cd[1]) > 0.0 and float(cd[0]) > float(cd[1]):
		worst = maxf(worst, float(cd[0]) / float(cd[1]))
	return worst


func pair_gain_pct(car_id: String, rank: int) -> float:
	var g := 0.0
	for id: String in roster.car(car_id)["skills"]:
		g += skill_gain_pct(id, rank)
	return g


# ==================================================================== economy

const DAY_UNIX := 86400


## A simulated career. kind: "new" | "average" | "skilled". Returns {hours: {h: snapshot}, cars: {id: hour},
## districts: {d: hour}, unlocks: {car: hour}, dead_end_min, gaps, sessions: [..], sources: {..}}.
func career(kind: String, seed_add: int = 0) -> Dictionary:
	Profile.use_memory_only(true)
	var pl: Dictionary = cfg["players"][kind]
	var sim: Dictionary = cfg["sim"]
	var rng := RandomNumberGenerator.new()
	rng.seed = int(sim["seed"]) + seed_add
	var p := Profile.new("zz-balance-model", "balance-" + kind)
	var e: RefCounted = Economy.new(p, catalog)
	e.set_autosave(false)
	var diff := String(pl["difficulty"])
	var earned := {"coins": 0, "embers": 0}
	var sources := {}
	var out := {"hours": {}, "cars": {"blade": 0.0}, "districts": {1: 0.0}, "unlocks": {}, "dead_end_min": 0.0,
			"sessions": [], "sources": sources, "max_coins_idle": 0, "max_embers_idle": 0}
	var story := {}
	var ko_wins := 0
	var trials_done := {}
	var last_buy_min := 0.0
	var max_gap := 0.0
	var events_total := int(sim["hours"]) * int(sim["events_per_hour"])
	var per_session := int(sim["events_per_session"])
	var sess_coins := 0
	var sess_embers := 0
	var day_of_hour := 0
	for n in range(events_total):
		var minute := float(n) * 60.0 / int(sim["events_per_hour"])
		var hour := n / int(sim["events_per_hour"]) + 1
		# A new day: the dailies, and the calendar for a player who runs it.
		var day := (hour - 1) / int(pl.get("hours_per_day", sim["hours_per_day"]))
		if n % int(sim["events_per_hour"]) == 0 and (n == 0 or day != day_of_hour):
			day_of_hour = day
			var date := "day-%d" % day
			if bool(pl["dailies"]):
				for ch in range(int(catalog.rewards["daily_challenge"]["per_day"])):
					_acc(earned, sources, "daily", e.earn_daily_challenge(date, ch))
				_acc(earned, sources, "daily", e.earn_daily_run(date))
			if bool(pl["calendar"]) and _cleared(e, 3, story):
				_trials(e, day, int(pl["trials_per_day"]), trials_done, earned, sources, out, minute)
		var top := _top_district(e)
		var band := 0 if hour <= 2 else (1 if hour <= 7 else 2)
		var pool: Array = pl["pool"][band]
		e.begin_race()
		var takedowns := 0
		var cells := 0
		var place := 1
		var car := "blade"
		var focus := _focus_district(e, story)
		var story_slot := n % int(pl["story_every"]) == int(pl["story_every"]) - 1 and _next_mission(story, top) != ""
		if story_slot:
			var mid := _next_mission(story, top)
			var chapter := int(mid.substr(1, 1))
			car = _best_car(e, chapter)
			var below := _below(e, car, chapter)
			place = clampi(int(pool[rng.randi() % pool.size()]) + _penalty(rng, below), 1, 8)
			if place <= 2 or rng.randf() < float(cfg["sim"]["story_pass"]):
				var boss := mid.ends_with("m8")
				var stars := 1 + (1 if rng.randf() < 0.6 else 0) + (1 if rng.randf() < float(pl["objective"]) else 0)
				_acc(earned, sources, "story", e.earn_story_mission(mid, chapter, stars, diff,
						{"boss": boss, "driver": BOSSES[chapter - 1], "chapter_final": boss and chapter == 5}))
				story[mid] = stars
			takedowns = rng.randi_range(int(pl["takedowns"][0]) - 1, int(pl["takedowns"][1]) - 1)
			for t in range(takedowns):
				_acc(earned, sources, "takedown", e.earn_takedown(false, diff, {"district": chapter, "source": "story"}))
		else:
			var d := focus
			var idx := _next_event(e, d)
			if idx == 0:
				idx = 1 + rng.randi() % 6
			if diff != "rookie" and hour >= 2 and ko_wins < 5 and n % 3 == 0:
				d = focus
				idx = 4   # chasing Rook: win 5 Knockouts at Pro or Legend
			car = _best_car(e, d)
			var ctx := {"district": d, "car": car, "cap": CAPS[d - 1]}
			var below := _below(e, car, d)
			var event_id := Career.event_id(d, idx)
			if idx == 5:
				var have := int(e.profile.data["career"]["medals"].get(event_id, -1))
				var medal: int = mini(have + 1 + (1 if rng.randf() < float(pl["objective"]) else 0), 2)
				_acc(earned, sources, "medal", e.earn_medal(event_id, ["bronze", "silver", "gold"][maxi(medal, 0)]))
				_acc(earned, sources, "star", e.earn_stars(event_id, maxi(medal, 0) + 1))
				cells = 2
			else:
				place = clampi(int(pool[rng.randi() % pool.size()]) + _penalty(rng, below), 1, 8)
				_acc(earned, sources, "place", e.earn_place(place, diff, 8, ctx))
				takedowns = rng.randi_range(int(pl["takedowns"][0]), int(pl["takedowns"][1]))
				for t in range(takedowns):
					_acc(earned, sources, "takedown", e.earn_takedown(rng.randf() < 0.1, diff, ctx))
				var stars := 1 if place <= 4 else 0
				if place == 1:
					stars = 2 + (1 if rng.randf() < float(pl["objective"]) else 0)
				_acc(earned, sources, "star", e.earn_stars(event_id, stars))
				if idx == 4 and place == 1 and diff != "rookie":
					ko_wins += 1
					if ko_wins == 5:
						_grant(e, "rook", minute, out)
				if idx == 6 and place == 1:
					var won: Dictionary = e.profile.data["flags"].get("bm_finales", {})
					won[d] = true
					e.profile.data["flags"]["bm_finales"] = won
					if d == 4:
						_grant(e, "wraith", minute, out)
					var gd: String = GRUDGE_DRIVERS[d - 1]
					if int(e.rival_record(gd)["settled"]) == 0 and rng.randf() < 0.6:
						_acc(earned, sources, "grudge", e.earn_grudge_win(gd))
		cells = rng.randi_range(int(pl["cells"][0]), int(pl["cells"][1])) if cells == 0 else cells
		for c in range(cells):
			_acc(earned, sources, "cell", e.earn_charge_cell())
		e.earn_race_mastery(car, cells, takedowns, place <= 3, 3)
		_check_unlocks(e, minute, out)
		for k in range(2, 6):
			if not out["districts"].has(k) and Career.district_unlocked(e.profile.data, k):
				out["districts"][k] = minute / 60.0
		# End of a session (20 minutes): shop, then measure the next thing's distance.
		if (n + 1) % per_session == 0:
			var c0: int = e.coins()
			var e0: int = e.embers()
			var bought := _shop(e, minute, out)
			var rate_c := float(earned["coins"] - sess_coins) / 20.0
			var rate_e := float(earned["embers"] - sess_embers) / 20.0
			sess_coins = int(earned["coins"])
			sess_embers = int(earned["embers"])
			var end_min := minute + 60.0 / int(sim["events_per_hour"])
			if bought:
				last_buy_min = end_min
			max_gap = maxf(max_gap, end_min - last_buy_min)
			var nxt := _next_thing_minutes(e, rate_c, rate_e)
			var win_key := "dead_end_early_min" if end_min <= 600.0 else "dead_end_late_min"
			out[win_key] = maxf(float(out.get(win_key, 0.0)), nxt)
			if nxt > float(out["dead_end_min"]):
				out["dead_end_min"] = nxt
				out["dead_end_at"] = "%.1f h: %s" % [end_min / 60.0, last_next_item]
			(out["sessions"] as Array).append({"min": end_min, "coins": e.coins(), "embers": e.embers(), "bought": bought, "next_min": nxt})
			out["max_coins_idle"] = maxi(int(out["max_coins_idle"]), e.coins())
			out["max_embers_idle"] = maxi(int(out["max_embers_idle"]), e.embers())
			if c0 < 0 or e0 < 0:
				pass
		if (n + 1) % int(sim["events_per_hour"]) == 0:
			out["hours"][hour] = {"coins": int(earned["coins"]), "embers": int(earned["embers"]), "left_c": e.coins(), "left_e": e.embers(),
					"owned": (e.profile.data["owned_cars"] as Array).duplicate(), "stars": Career.total_stars(e.profile.data),
					"district": _top_district(e), "ko_wins": ko_wins, "settled": _settled(e).size(),
					"mastery10": _mastery10(e).size(), "mastery": _mastery_list(e), "trials": trials_done.size(), "ember_sinks_left": _ember_sinks_left(e)}
	out["max_buy_gap_min"] = max_gap
	return out


func _acc(sum: Dictionary, sources: Dictionary, what: String, r: Dictionary) -> void:
	sum["coins"] = int(sum["coins"]) + int(r.get("coins", 0))
	sum["embers"] = int(sum["embers"]) + int(r.get("embers", 0))
	var s: Dictionary = sources.get(what, {"coins": 0, "embers": 0})
	s["coins"] = int(s["coins"]) + int(r.get("coins", 0))
	s["embers"] = int(s["embers"]) + int(r.get("embers", 0))
	sources[what] = s


func _top_district(e: RefCounted) -> int:
	var d := 1
	for k in range(2, 6):
		if Career.district_unlocked(e.profile.data, k):
			d = k
	return d


func _cleared(e: RefCounted, d: int, _story: Dictionary) -> bool:
	return bool((e.profile.data["flags"].get("bm_finales", {}) as Dictionary).get(d, false))


## The district a player works on: the lowest one not yet cleared (finale won) or under 12 stars;
## the top open district once every lower one is done.
func _focus_district(e: RefCounted, story: Dictionary) -> int:
	var top := _top_district(e)
	for d in range(1, top + 1):
		if not _cleared(e, d, story) or Career.district_stars(e.profile.data, d) < 12:
			return d
	return top


## The next event worth a star in a district: the first with no star, then under 2, then under 3.
func _next_event(e: RefCounted, d: int) -> int:
	for need in [1, 2, 3]:
		for i in range(1, 7):
			if Career.stars(e.profile.data, Career.event_id(d, i)) < need:
				if i == 6 and _cleared(e, d, {}) and need == 1:
					continue
				return i
	return 0


func _next_mission(story: Dictionary, district: int) -> String:
	for ch in range(1, district + 1):
		for m in range(1, 9):
			var id := "c%dm%d" % [ch, m]
			if not story.has(id):
				return id
	return ""


## The best owned car the cap allows: highest level, then the fastest modelled lap.
func _best_car(e: RefCounted, district: int) -> String:
	# A car part way to mastery 10 (5 to 9) is driven on while it is at most one level under the cap:
	# players finish a car's mastery for its skill ranks and for Cinder.
	var top_rank := 0
	for id: String in e.profile.data["owned_cars"]:
		var rk := int(roster.level(roster.level_of(id))["rank"])
		if rk <= district:
			top_rank = maxi(top_rank, rk)
	for id: String in e.profile.data["owned_cars"]:
		var rk2 := int(roster.level(roster.level_of(id))["rank"])
		var ml: int = e.mastery_level(id)
		if rk2 <= district and rk2 >= top_rank - 1 and ml >= 5 and ml < 10:
			return id
	var best := "blade"
	var best_rank := 0
	var best_lap := INF
	for id: String in e.profile.data["owned_cars"]:
		var rank := int(roster.level(roster.level_of(id))["rank"])
		if rank > district:
			continue
		var lap := car_lap(id)
		if rank > best_rank or (rank == best_rank and lap < best_lap):
			best = id
			best_rank = rank
			best_lap = lap
	return best


## Places lost for driving below the cap: each level below costs a place with this chance (a level
## step is at most 2% of lap time, against 6 to 8% for good Charge play, so it is often made up).
func _penalty(rng: RandomNumberGenerator, below: int) -> int:
	var n := 0
	for i in range(below):
		if rng.randf() < float(cfg["sim"]["place_per_level"]):
			n += 1
	return n


func _below(_e: RefCounted, car: String, district: int) -> int:
	return maxi(district - int(roster.level(roster.level_of(car))["rank"]), 0)


func _settled(e: RefCounted) -> Array:
	var out: Array = []
	for d: String in e.profile.data["rivals"]:
		if int(e.profile.data["rivals"][d].get("settled", 0)) > 0:
			out.append(d)
	return out


func _mastery10(e: RefCounted) -> Array:
	var out: Array = []
	for id: String in e.profile.data["owned_cars"]:
		if e.mastery_level(id) >= 10:
			out.append(id)
	return out


func _mastery_list(e: RefCounted) -> String:
	var parts: Array = []
	for id: String in e.profile.data["owned_cars"]:
		parts.append("%s %d" % [id, e.mastery_level(id)])
	return ", ".join(parts)


func _grant(e: RefCounted, car: String, minute: float, out: Dictionary) -> void:
	if e.owns("car", car):
		return
	var r: Dictionary = e.grant_car(car, "unlock" if roster.route_of(car) == "unlock" else "odyssey")
	if bool(r["ok"]):
		out["unlocks"][car] = minute / 60.0
		out["cars"][car] = minute / 60.0


func _check_unlocks(e: RefCounted, minute: float, out: Dictionary) -> void:
	if _mastery10(e).size() >= 3:
		_grant(e, "cinder", minute, out)
	if _settled(e).size() >= 5:
		_grant(e, "halo", minute, out)


## Odyssey trials for a player who runs the calendar: inside a window (or an Encore with 3 done),
## up to n trials a play day; all five grant the car.
func _trials(e: RefCounted, day: int, n: int, done: Dictionary, earned: Dictionary, sources: Dictionary, out: Dictionary, minute: float) -> void:
	var cyc := int(calendar_doc.get("cycle_days", 28))
	var win := int(calendar_doc.get("window_days", 7))
	var cars: Array = calendar_doc.get("cars", ["meridian", "zenith"])
	var in_cycle := day % cyc
	var car := ""
	if in_cycle < win:
		car = String(cars[(day / cyc) % cars.size()])
	elif in_cycle >= int(calendar_doc.get("encore_start_day", 26)):
		for c: String in cars:
			var have := 0
			for k: String in done:
				if k.begins_with(c):
					have += 1
			if have >= int(calendar_doc.get("encore_min_trials", 3)) and have < 5:
				car = c
	if car.is_empty() or e.owns("car", car):
		return
	var t: Dictionary = catalog.rewards["trial"]
	for i in range(1, 6):
		if n <= 0:
			break
		var id := "%s_%d" % [car, i]
		if done.has(id):
			continue
		done[id] = true
		n -= 1
		_acc(earned, sources, "trial", e._paid(int(t["coins"]), int(t["embers"]), "trial", "trial " + id))
	var all := true
	for i in range(1, 6):
		if not done.has("%s_%d" % [car, i]):
			all = false
	if all:
		var before: int = e.embers()
		e.grant_odyssey_car(car)
		_acc(earned, sources, "trial", {"coins": 0, "embers": e.embers() - before})
		out["unlocks"][car] = minute / 60.0
		out["cars"][car] = minute / 60.0


## End of a session: cars in order when both halves are affordable, then Ember sinks (tuning on the
## car driven most, ranks, Forged finishes) keeping the next car's licence in hand, then cosmetics
## with coins beyond the next car's price. Returns true when anything was bought.
func _shop(e: RefCounted, minute: float, out: Dictionary) -> bool:
	var bought := false
	for id: String in BUY_ORDER:
		if e.owns("car", id):
			continue
		var pc := int(e.price("car", id)["coins"])
		var pe := int(e.price("licence", id)["embers"])
		if e.coins() >= pc and e.embers() >= pe:
			e.purchase("licence", id)
			if bool(e.purchase("car", id)["ok"]):
				out["cars"][id] = minute / 60.0
				bought = true
		break
	var next_car := _next_car(e)
	var keep_e := int(e.price("licence", next_car)["embers"]) if not next_car.is_empty() else 0
	var keep_c := int(e.price("car", next_car)["coins"]) if not next_car.is_empty() else 0
	for item: Array in _ember_items(e):
		var cost := int(e.price(item[0], item[1])["embers"])
		if e.why_not(item[0], item[1]).is_empty() and e.embers() - cost >= keep_e:
			if bool(e.purchase(item[0], item[1])["ok"]):
				bought = true
	var ids: Array = []
	for id: String in catalog.prices["cosmetics"]:
		if bool(catalog.prices["cosmetics"][id].get("sold", true)):
			ids.append(id)
	ids.sort_custom(func(a: String, b: String) -> bool: return int(catalog.cosmetic(a)["coins"]) < int(catalog.cosmetic(b)["coins"]))
	for id: String in ids:
		var c := int(catalog.cosmetic(id)["coins"])
		if not e.owns("cosmetic", id) and e.coins() - c >= keep_c and bool(e.purchase("cosmetic", id)["ok"]):
			bought = true
	return bought


func _next_car(e: RefCounted) -> String:
	for id: String in BUY_ORDER:
		if not e.owns("car", id):
			return id
	return ""


## Ember sinks in the order a player takes them: ranks once mastery allows, a tuning slider on each
## owned car (most driven first), then Forged finishes on cars at mastery 3.
func _ember_items(e: RefCounted) -> Array:
	var out: Array = []
	var owned: Array = (e.profile.data["owned_cars"] as Array).duplicate()
	owned.sort_custom(func(a: String, b: String) -> bool: return e.mastery_points(a) > e.mastery_points(b))
	for id: String in owned:
		for sk: String in roster.car(id)["skills"]:
			out.append(["rank", "%s:%s:2" % [id, sk]])
			out.append(["rank", "%s:%s:3" % [id, sk]])
	for id: String in owned:
		for sl: String in catalog.prices["tuning_sliders"]:
			out.append(["tuning", "%s:%s" % [id, sl]])
	for id: String in owned:
		for f: String in catalog.forged_finishes():
			out.append(["forged", "%s:%s" % [id, f]])
	return out


func _ember_sinks_left(e: RefCounted) -> int:
	var total := 0
	for item: Array in _ember_items(e):
		if not e.owns(item[0], item[1]):
			total += int(e.price(item[0], item[1])["embers"])
	for id: String in BUY_ORDER:
		if not e.owns("car", id):
			total += int(e.price("licence", id)["embers"])
	return total


## Minutes until the cheapest thing not owned (and not gated by mastery) is affordable at this rate.
func _next_thing_minutes(e: RefCounted, rate_c: float, rate_e: float) -> float:
	var best := INF
	var items: Array = _ember_items(e)
	for id: String in BUY_ORDER:
		items.append(["car", id])
	for id: String in catalog.prices["cosmetics"]:
		if bool(catalog.prices["cosmetics"][id].get("sold", true)):
			items.append(["cosmetic", id])
	for item: Array in items:
		if e.owns(item[0], item[1]):
			continue
		var reason: String = e.why_not(item[0], item[1])
		if reason.contains("mastery") or reason.contains("Rank") or reason.contains("licence"):
			if item[0] != "car":
				continue
		var pc := int(e.price(item[0], item[1])["coins"])
		var pe := int(e.price(item[0], item[1])["embers"])
		if item[0] == "car":
			pe = int(e.price("licence", item[1])["embers"])
		var mc := maxf(float(pc - e.coins()), 0.0) / maxf(rate_c, 0.01)
		var me := maxf(float(pe - e.embers()), 0.0) / maxf(rate_e, 0.01)
		if maxf(mc, me) < best:
			best = maxf(mc, me)
			last_next_item = "%s %s" % [item[0], item[1]]
	return 0.0 if best == INF else best


## The averaged career of a player over cfg.sim.runs seeds: hour snapshots averaged; the rest from run 0.
func career_avg(kind: String) -> Dictionary:
	var runs := int(cfg["sim"]["runs"])
	var first := career(kind, 0)
	var hours: Dictionary = first["hours"].duplicate(true)
	for r in range(1, runs):
		var c := career(kind, r * 101)
		for h: int in hours:
			hours[h]["coins"] = int(hours[h]["coins"]) + int(c["hours"][h]["coins"])
			hours[h]["embers"] = int(hours[h]["embers"]) + int(c["hours"][h]["embers"])
	for h: int in hours:
		hours[h]["coins"] = int(hours[h]["coins"]) / runs
		hours[h]["embers"] = int(hours[h]["embers"]) / runs
	first["hours_avg"] = hours
	return first


# ====================================================================== rates

## Coins (and Embers) a race for the comparisons the design makes, average player at Pro, placing
## pool of hours 8+ (a settled player), takedowns 2.5 a race, no new stars.
func race_pay(district: int, difficulty: String, levels_below: int, opts: Dictionary = {}) -> Dictionary:
	var pool: Array = cfg["players"]["average"]["pool"][2]
	var rw: Dictionary = catalog.rewards
	var mult := float(rw["difficulty"][difficulty])
	var dm: float = catalog.district_mult(district)
	var loaner := bool(opts.get("loaner", false))
	var src := float(opts.get("source_scale", 1.0))
	var ub := 0.0 if loaner else minf(levels_below * float(rw["underdog"]["per_level"]), float(rw["underdog"]["max"]))
	var lm := float(rw["loaner"]) if loaner else 1.0
	var c := 0.0
	var em := 0.0
	var table: Array = rw["place_coins"]
	var pl := float(cfg["sim"]["place_per_level"])
	for k in range(levels_below + 1):
		# k places lost of levels_below, each with chance place_per_level.
		var pr := float(_choose(levels_below, k)) * pow(pl, k) * pow(1.0 - pl, levels_below - k)
		for p0 in pool:
			var place := clampi(int(p0) + k + int(opts.get("extra_places", 0)), 1, 12)
			var base := float(table[place - 1]) if place <= table.size() else float(rw["place_coins_beyond"])
			c += pr * base * mult / pool.size()
			if place <= int(rw["podium_places"]):
				em += pr * float(rw["podium_embers"]) / pool.size()
	c += 2.5 * float(rw["takedown"]["coins"]) * mult
	em += 2.5 * float(rw["takedown"]["embers"])
	var f: float = dm * lm * src * (1.0 + ub)
	var cells := minf(4.5 * src, float(rw["charge_cell"]["max_per_race"]))
	return {"coins": c * f, "embers": em * f + cells}


static func _choose(n: int, k: int) -> int:
	var r := 1
	for i in range(k):
		r = r * (n - i) / (i + 1)
	return r


## The rates the design's rules ask about: underdog, loaner, farming against the career, difficulty.
func rates(avg_career: Dictionary) -> Dictionary:
	var out := {}
	var on_cap := race_pay(3, "pro", 0)
	out["underdog_1"] = race_pay(3, "pro", 1)["coins"] / on_cap["coins"]
	out["underdog_2"] = race_pay(3, "pro", 2)["coins"] / on_cap["coins"]
	out["loaner"] = race_pay(3, "pro", 1, {"loaner": true})["coins"] / on_cap["coins"]
	out["rookie_race"] = race_pay(3, "rookie", 0, {"extra_places": -1})["coins"] / on_cap["coins"]
	out["legend_race"] = race_pay(3, "legend", 0, {"extra_places": 1})["coins"] / on_cap["coins"]
	var eph := float(cfg["sim"]["events_per_hour"])
	# Farming: the best paying replay (District 5 at Pro with a car at the cap), an hour of it.
	out["farm_career_hour"] = race_pay(5, "pro", 0)["coins"] * eph
	out["farm_versus_hour"] = race_pay(5, "pro", 0, {"source_scale": float(catalog.rewards["versus"]["my_garage"])})["coins"] * eph
	var st: Dictionary = catalog.rewards["story"]
	out["farm_story_hour"] = float(st["win_coins"]) * catalog.district_mult(5) * float(st["replay"]) * eph
	var h: Dictionary = avg_career["hours_avg"]
	out["career_hour_late"] = float(int(h[20]["coins"]) - int(h[15]["coins"])) / 5.0
	out["career_hour_all"] = float(h[20]["coins"]) / 20.0
	return out


## Weeks for a player who plays 3 days a week (Mon, Wed, Fri), n trials a play day, to own both
## Odyssey cars after becoming eligible on a given day of the cycle; the worst start day.
func odyssey_weeks(trials_per_play_day: int = 2) -> float:
	var cyc := int(calendar_doc.get("cycle_days", 28))
	var win := int(calendar_doc.get("window_days", 7))
	var cars: Array = calendar_doc.get("cars", ["meridian", "zenith"])
	var enc0 := int(calendar_doc.get("encore_start_day", 26))
	var enc_n := int(calendar_doc.get("encore_days", 2))
	var enc_min := int(calendar_doc.get("encore_min_trials", 3))
	var worst := 0.0
	for start in range(0, cyc * cars.size()):
		var done := {}
		for c: String in cars:
			done[c] = 0
		var day := start
		while day < start + 400:
			if day % 7 in [0, 2, 4]:
				var dc := day % cyc
				var n := trials_per_play_day
				if dc < win:
					var c: String = cars[(day / cyc) % cars.size()]
					var add: int = mini(n, 5 - int(done[c]))
					done[c] = int(done[c]) + add
				elif dc >= enc0 and dc < enc0 + enc_n:
					for c: String in cars:
						if int(done[c]) >= enc_min and int(done[c]) < 5 and n > 0:
							var add2: int = mini(n, 5 - int(done[c]))
							done[c] = int(done[c]) + add2
							n -= add2
			var all := true
			for c: String in cars:
				if int(done[c]) < 5:
					all = false
			if all:
				break
			day += 1
		worst = maxf(worst, float(day - start + 1) / 7.0)
	return worst
