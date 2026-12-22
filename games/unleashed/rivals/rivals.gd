extends RefCounted
## Rivals and grudges (DESIGN.md section 5). Pure rules over the profile's `rivals` records
## ({driver: {grudge 0..100, takedowns_for, takedowns_against, settled}}, progress/profile.gd),
## paying through the economy facade. The ten drivers, styles and signature cars are read from
## story/drivers.json and the chapters' driver lists from story/chapters.json; this folder keeps
## only the numbers and the short lines (rivals/rivals.json).
##
## Make one:  var rv = preload("res://games/unleashed/rivals/rivals.gd").shared()
## (tests: Rivals.new(profile, economy); the economy may be null: nothing is then paid).
##
## READ
##   driver_ids(), driver(id), name_of(id)       the ten drivers (story/drivers.json order)
##   cap_of(district) -> level id                district 1..5: common .. odyssey
##   candidates(district) -> Array               drivers who can be that district's Rival (its chapter's)
##   signature_car(id, level, rule = "any")      the driver's car for a level cap (race/race.gd's rule)
##   grudge(id) -> int                           0..100
##   record(id) -> {grudge, takedowns_for, takedowns_against, settled}
##   record_text(id) -> "Vex 3, you 1"           their takedowns of you, then yours
##   rival_for(district) -> id or ""             highest grudge of 50 or more among the candidates
##   standing(district) -> Array of info         every candidate, hottest first
##   info(id, district = 0) -> Dictionary        what the cards show (name, style, car, record, line ...)
##   offer(district) -> Dictionary               the Grudge match offer ({} when there is no Rival)
##   match_config(district, car, difficulty, seed) -> race config for race/race.gd
## CHANGE
##   race_delta(ev) -> int                       the grudge change one race gives for one driver
##   apply_race(summary) -> {id: {delta, grudge}}  summary {"drivers": {id: ev}} from race_tracker.gd
##       ev: {taken_me_down: n, took_them_down: n, finished_ahead: bool, contact: bool}
##       Every driver in the summary shared the race. The sum is added once, then clamped to 0..100.
##   announce(district) -> id                    emits rival_named for the 5 s intro
##   takedown_pay(driver, district, difficulty, ctx) -> {coins, embers}   double for the Rival
##   settle(driver) -> {first, paint, paid}      reset to 0, paint, count; grudge_settled once per driver
##   begin_match(district) -> GrudgeMatch or null

const Profile := preload("res://games/unleashed/progress/profile.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const GrudgeMatch := preload("res://games/unleashed/rivals/grudge_match.gd")

const RULES_PATH := "res://games/unleashed/rivals/rivals.json"
const DRIVERS_PATH := "res://games/unleashed/story/drivers.json"
const CHAPTERS_PATH := "res://games/unleashed/story/chapters.json"
const RACE_PATH := "res://games/unleashed/race/race.gd"
const LEVELS := ["common", "rare", "epic", "legendary", "odyssey"]

static var _shared: RefCounted = null

var profile: RefCounted
var economy: RefCounted
var rules: Dictionary = {}
var lines: Dictionary = {}
var order: Array = []
var drivers: Dictionary = {}
var chapter_drivers: Dictionary = {}
## Empty when the data files are whole.
var problems: PackedStringArray = []


func _init(p_profile: RefCounted = null, p_economy: RefCounted = null) -> void:
	profile = p_profile if p_profile != null else Profile.shared()
	economy = p_economy
	_load()


static func shared() -> RefCounted:
	if _shared == null:
		var eco: RefCounted = load("res://games/unleashed/economy/economy.gd").shared()
		_shared = load("res://games/unleashed/rivals/rivals.gd").new(Profile.shared(), eco)
	return _shared


static func drop_shared() -> void:
	_shared = null


func _json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		problems.append("%s is missing" % path)
		return {}
	var v: Variant = JSON.parse_string(f.get_as_text())
	if not (v is Dictionary):
		problems.append("%s is not an object" % path)
		return {}
	return v


func _load() -> void:
	problems = []
	rules = _json(RULES_PATH)
	lines = rules.get("lines", {})
	for row: Variant in _json(DRIVERS_PATH).get("drivers", []):
		if row is Dictionary and (row as Dictionary).has("id"):
			var id := str((row as Dictionary)["id"])
			drivers[id] = row
			order.append(id)
	for ch: Variant in _json(CHAPTERS_PATH).get("chapters", []):
		if ch is Dictionary:
			chapter_drivers[int((ch as Dictionary).get("district", 0))] = (ch as Dictionary).get("drivers", [])
	if order.size() != 10:
		problems.append("expected ten drivers, found %d" % order.size())


# ---------- data ----------

func driver_ids() -> Array:
	return order.duplicate()


func driver(id: String) -> Dictionary:
	return drivers.get(id, {})


func name_of(id: String) -> String:
	return str(driver(id).get("name", id.capitalize()))


func cap_of(district: int) -> String:
	return LEVELS[clampi(district, 1, LEVELS.size()) - 1]


## The drivers who can be this district's Rival: the drivers of its story chapter.
func candidates(district: int) -> Array:
	var out: Array = []
	for id: Variant in chapter_drivers.get(clampi(district, 1, 5), []):
		if drivers.has(str(id)):
			out.append(str(id))
	return out


## The driver's car at a level cap, by the race's own rule (race/race.gd signature_car).
func signature_car(id: String, level: String, rule: String = "any") -> String:
	var race: Script = load(RACE_PATH)
	return str(race.call("signature_car", driver(id), level, rule))


# ---------- records ----------

func _num(key: String) -> int:
	return int(rules.get("grudge", {}).get(key, 0))


func record(id: String) -> Dictionary:
	var rec: Variant = (profile.data["rivals"] as Dictionary).get(id, null)
	var out := Profile.new_rival()
	if rec is Dictionary:
		for k: String in out:
			out[k] = int((rec as Dictionary).get(k, out[k]))
	return out


func grudge(id: String) -> int:
	return int(record(id)["grudge"])


## "Vex 3, you 1": how often they took you down, then how often you took them down.
func record_text(id: String) -> String:
	var r := record(id)
	return "%s %d, you %d" % [name_of(id), int(r["takedowns_against"]), int(r["takedowns_for"])]


func _store(id: String) -> Dictionary:
	var all: Dictionary = profile.data["rivals"]
	if not all.has(id) or not (all[id] is Dictionary):
		all[id] = Profile.new_rival()
	return all[id]


func _save() -> void:
	profile.save()


# ---------- grudge arithmetic ----------

## +25 for each time they took you down, +15 for each time you took them down, +5 when they finished
## directly ahead of you, -10 for a race shared without any contact. Not clamped here.
func race_delta(ev: Dictionary) -> int:
	var theirs := maxi(int(ev.get("taken_me_down", 0)), 0)
	var mine := maxi(int(ev.get("took_them_down", 0)), 0)
	var d := theirs * _num("takedown_me") + mine * _num("takedown_them")
	if bool(ev.get("finished_ahead", false)):
		d += _num("finished_ahead")
	var touched := bool(ev.get("contact", false)) or theirs > 0 or mine > 0
	if not touched:
		d += _num("clean_race")
	return d


func clamp_grudge(v: int) -> int:
	return clampi(v, _num("min"), _num("max"))


func apply_race(summary: Dictionary) -> Dictionary:
	var out := {}
	var all: Dictionary = summary.get("drivers", {})
	for id: String in all:
		if not drivers.has(id):
			continue
		var ev: Dictionary = all[id]
		var rec := _store(id)
		var d := race_delta(ev)
		rec["grudge"] = clamp_grudge(int(rec["grudge"]) + d)
		rec["takedowns_for"] = int(rec["takedowns_for"]) + maxi(int(ev.get("took_them_down", 0)), 0)
		rec["takedowns_against"] = int(rec["takedowns_against"]) + maxi(int(ev.get("taken_me_down", 0)), 0)
		out[id] = {"delta": d, "grudge": int(rec["grudge"])}
	_save()
	return out


# ---------- the Rival ----------

## The Rival of a district: the highest grudge of 50 or more among its candidates. A tie goes to the
## driver who took you down more often, then to the driver earlier in the roster.
func rival_for(district: int) -> String:
	var best := ""
	var floor_ := _num("rival_threshold")
	for id: String in candidates(district):
		var g := grudge(id)
		if g < floor_:
			continue
		if best.is_empty() or g > grudge(best) \
				or (g == grudge(best) and int(record(id)["takedowns_against"]) > int(record(best)["takedowns_against"])):
			best = id
	return best


## The driver's own paint colour on the stage (rivals.json colours).
func colour(id: String) -> Color:
	return Color(str((rules.get("colours", {}) as Dictionary).get(id, "#d8321f")))


func is_rival(id: String, district: int) -> bool:
	return not id.is_empty() and rival_for(district) == id


func announce(district: int) -> String:
	var id := rival_for(district)
	if not id.is_empty():
		Events.bus().rival_named.emit(id)
	return id


## Everything a card shows about one driver.
func info(id: String, district: int = 0) -> Dictionary:
	var row := driver(id)
	var rec := record(id)
	var level := cap_of(district) if district > 0 else "common"
	var car := signature_car(id, level)
	var roster: RefCounted = _roster()
	var car_row: Dictionary = roster.call("car", car) if roster != null and car != "" and bool(roster.call("has_car", car)) else {}
	var l: Dictionary = lines.get(id, {})
	return {"id": id, "name": name_of(id), "style": str(row.get("style", "")), "level": level, "car": car,
			"car_name": str(car_row.get("name", car.capitalize())), "grudge": int(rec["grudge"]),
			"theirs": int(rec["takedowns_against"]), "mine": int(rec["takedowns_for"]), "settled": int(rec["settled"]),
			"record": record_text(id), "is_rival": district > 0 and is_rival(id, district),
			"line": str(l.get("intro", "")), "offer_line": str(l.get("offer", "")), "settled_line": str(l.get("settled", ""))}


func standing(district: int) -> Array:
	var rows: Array = []
	for id: String in candidates(district):
		rows.append(info(id, district))
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["grudge"]) > int(b["grudge"]))
	return rows


func _roster() -> RefCounted:
	if economy != null and economy.get("catalog") != null:
		var r: Variant = economy.catalog.get("roster")
		if r != null and bool(r.get("ok")):
			return r
	return null


# ---------- pay ----------

## A takedown of a driver: the Rival of the district pays double (80 coins, 4 Embers, economy's tables).
func takedown_pay(driver_id: String, district: int, difficulty: String = "pro", ctx: Dictionary = {}) -> Dictionary:
	if economy == null:
		return {"coins": 0, "embers": 0}
	var c := ctx.duplicate()
	c["district"] = district
	return economy.earn_takedown(is_rival(driver_id, district), difficulty, c)


func paint_id(id: String) -> String:
	return "rival_paint_" + id


## Settles a grudge (a Grudge match won; story bosses go through the economy's settle_grudge): the
## score drops to 0, the settled count rises, the paint is granted (never sold) and the Grudge match
## prize is paid. grudge_settled is emitted the first time only: settling a driver again pays but does
## not count twice toward Halo.
func settle(id: String) -> Dictionary:
	if not drivers.has(id):
		return {"first": false, "paint": "", "paid": {"coins": 0, "embers": 0}}
	var first := int(record(id)["settled"]) == 0
	var paint := paint_id(id)
	var paid := {"coins": 0, "embers": 0}
	if economy != null and first:
		paid = economy.earn_grudge_win(id, paint)
		_save()
	else:
		var rec := _store(id)
		rec["grudge"] = 0
		rec["settled"] = int(rec["settled"]) + 1
		if economy != null:
			var cfg: Dictionary = economy.catalog.rewards["grudge_win"]
			economy.wallet.apply(int(cfg["coins"]), int(cfg["embers"]), "grudge_win", "grudge win vs " + id)
			paid = {"coins": int(cfg["coins"]), "embers": int(cfg["embers"])}
		_save()
		if first:
			Events.bus().grudge_settled.emit(id)
	return {"first": first, "paint": paint, "paid": paid}


# ---------- the Grudge match ----------

## The offer shown when a Rival exists: best of 3 short sprints, one to one, at the district's cap.
func offer(district: int) -> Dictionary:
	var id := rival_for(district)
	if id.is_empty():
		return {}
	var gm: Dictionary = rules.get("grudge_match", {})
	var i := info(id, district)
	var prize: Dictionary = {"coins": 500, "embers": 15}
	if economy != null:
		prize = (economy.catalog.rewards["grudge_win"] as Dictionary).duplicate()
	return {"driver": id, "name": i["name"], "style": i["style"], "level": i["level"], "car": i["car"],
			"car_name": i["car_name"], "grudge": i["grudge"], "record": i["record"], "line": i["offer_line"],
			"sprints": int(gm.get("sprints", 3)), "wins_needed": int(gm.get("wins_needed", 2)),
			"coins": int(prize["coins"]), "embers": int(prize["embers"]), "paint": paint_id(id),
			"repeat": int(i["settled"]) > 0, "district": district}


func begin_match(district: int) -> RefCounted:
	var o := offer(district)
	if o.is_empty():
		return null
	return GrudgeMatch.new(str(o["driver"]), district, int(o["sprints"]), int(o["wins_needed"]))


## One sprint of the match as a race config (race/race.gd): you and the Rival, a sprint layout, the
## district's cap, the Rival at the top of its band.
func match_config(district: int, player_car: String, difficulty: String = "pro", seed_: int = 1, track: String = "saltline") -> Dictionary:
	var id := rival_for(district)
	var gm: Dictionary = rules.get("grudge_match", {})
	return {"mode": "circuit", "layout": "sprint", "laps": int(gm.get("laps", 1)), "difficulty": difficulty,
			"track": track, "seed": seed_, "level_cap": cap_of(district), "drive_rule": "any", "skills": "on",
			"event_type": "grudge", "event_id": "grudge_%s" % id, "player_car": player_car, "cars": [id],
			"rival": id, "grid": 2, "opponents": "ai", "district": district}
