extends RefCounted
## Car rating, upgrades and race ratings (DESIGN.md section 4D). Pure and fast: a list of sixteen
## cars with their upgrades is a few milliseconds. There is no second model: every lap comes from
## balance/balance_model.gd (lap_seconds) through versus/balanced.gd (benchmark_pct, which gives hover
## cars their water lane credit), so a car's rating moves with the same lap the balance tests tune.
##
##   const Rating := preload("res://games/unleashed/rating/rating.gd")
##   Rating.rating("blade", {"engine": 2})            # 194
##   Rating.apply_race(Roster.car_stats(id), id, stages)   # stats for a race (Balanced: unchanged)
##   Rating.compare(car_rating, race_rating)          # {tone, words, colour, diff, symbol}
##   Rating.next_step(...)                            # the one useful sentence under the words
##   Rating.race_for_mission("c1_m1") / race_for_event("d1e1")   # {rating, difficulty}
##   Rating.opponent_stats(car_id, race_rating)       # an opponent car's stats set to the race's rating
## Stages are a Dictionary {engine, tyres, brakes, body: 0..5}; a missing part is stage 0.

const Model := preload("res://games/unleashed/balance/balance_model.gd")
const Balanced := preload("res://games/unleashed/versus/balanced.gd")
const Data := preload("res://games/unleashed/core/data.gd")
const Tokens := preload("res://games/unleashed/style/tokens.gd")
const CONFIG_PATH := "res://games/unleashed/rating/rating.json"
const SCALES_PATH := "res://games/unleashed/rating/scales.json"
const RACES_PATH := "res://games/unleashed/rating/races.json"
const PARTS := ["engine", "tyres", "brakes", "body"]
const MAX_STAGE := 5
## Roster stat key, car script (race) key, unit divisor.
const STAT_KEYS := [["top_kmh", "top_speed", 3.6], ["launch", "launch_acceleration", 1.0],
		["grip", "tyre_grip", 1.0], ["brake", "brake_deceleration", 1.0]]

static var _cfg: Dictionary = {}
static var _races: Dictionary = {}
static var _model: RefCounted = null
static var _scale := {}
static var _baked_cache: Dictionary = {}


static func config() -> Dictionary:
	if _cfg.is_empty():
		var r := Data.load_json(CONFIG_PATH, 65536)
		_cfg = r.data if r.ok else {}
	return _cfg


static func races() -> Dictionary:
	if _races.is_empty():
		var r := Data.load_json(RACES_PATH, 65536)
		_races = r.data if r.ok else {}
	return _races


## The balance model (built once; the cars' laps are cached inside it).
static func model() -> RefCounted:
	if _model == null:
		_model = Model.new()
	return _model


static func reset() -> void:
	_cfg = {}
	_races = {}
	_model = null
	_scale = {}
	_baked_cache = {}


# ---- stages ----

## A clean stages dictionary: every part present, whole numbers 0..5.
static func clean(v: Variant) -> Dictionary:
	var out := {}
	for p: String in PARTS:
		var s := 0
		if typeof(v) == TYPE_DICTIONARY and typeof((v as Dictionary).get(p, 0)) in [TYPE_INT, TYPE_FLOAT]:
			s = clampi(int((v as Dictionary).get(p, 0)), 0, MAX_STAGE)
		out[p] = s
	return out


static func full_stages() -> Dictionary:
	var out := {}
	for p: String in PARTS:
		out[p] = MAX_STAGE
	return out


static func total_stages(stages: Variant) -> int:
	var n := 0
	var c := clean(stages)
	for p: String in PARTS:
		n += int(c[p])
	return n


static func is_full(stages: Variant) -> bool:
	return total_stages(stages) >= PARTS.size() * MAX_STAGE


# ---- stats ----

## Fractions each stat gains for these stages, before the car's scale.
static func _raw_gain(stages: Dictionary) -> Dictionary:
	var shape: Dictionary = config()["shape"]
	var g := {"top_kmh": 0.0, "launch": 0.0, "grip": 0.0, "brake": 0.0}
	for p: String in PARTS:
		var f := float(stages[p]) / float(MAX_STAGE)
		for k: String in (shape[p] as Dictionary):
			g[k] += f * float(shape[p][k])
	return g


static func _stats_scaled(base: Dictionary, stages: Dictionary, k: float) -> Dictionary:
	var g := _raw_gain(stages)
	var out := base.duplicate()
	for key: String in g:
		out[key] = float(base[key]) * (1.0 + k * float(g[key]))
	return out


## The car's upgrade scale: the one number that makes all four parts at stage 5 take exactly
## full_gain (3.5%) off this car's benchmark lap.
static func scale_of(car_id: String) -> float:
	if _scale.has(car_id):
		return _scale[car_id]
	var baked := _baked()
	if baked.has(car_id):
		_scale[car_id] = float(baked[car_id])
		return _scale[car_id]
	var m := model()
	var c: Dictionary = m.roster.car(car_id)
	if c.is_empty():
		return 1.0
	var hover := str(c["drive_type"]) == "hover"
	var base: Dictionary = c["stats"]
	var stock := Balanced.benchmark_pct(m, base, hover)
	var want := stock * (1.0 - float(config()["full_gain"]))
	var full := full_stages()
	var lo := 0.0
	var hi := 8.0
	for _i in 30:
		var mid := (lo + hi) * 0.5
		if Balanced.benchmark_pct(m, _stats_scaled(base, full, mid), hover) > want:
			lo = mid
		else:
			hi = mid
	_scale[car_id] = (lo + hi) * 0.5
	return _scale[car_id]


## The baked scales (rating/scales.json, from rating/bake_scales.gd), or {} when missing or stale
## (the roster or the model data changed): then each scale is solved on first use, about 15 ms a car.
static func _baked() -> Dictionary:
	if _baked_cache.is_empty():
		_baked_cache = {"cars": {}}
		var r := Data.load_json(SCALES_PATH, 65536)
		if r.ok and str(r.data.get("signature", "")) == signature() and float(r.data.get("full_gain", 0.0)) == float(config()["full_gain"]):
			_baked_cache = r.data
	return _baked_cache.get("cars", {})


## What the scales were baked from: the roster, the model's lap data and the upgrade shape.
static func signature() -> String:
	var m := model()
	var parts: Array = [Balanced.signature(m.roster), JSON.stringify(config()["shape"]), FileAccess.get_file_as_string(m.DIR + "balance.json")]
	return str(" ".join(parts).hash())


## The table rating/scales.json holds (every car's scale).
static func bake_scales() -> Dictionary:
	_baked_cache = {"cars": {}}
	_scale = {}
	var cars := {}
	for id: String in model().roster.ids():
		cars[id] = snappedf(scale_of(id), 0.000001)
	return {"format": 1, "signature": signature(), "full_gain": config()["full_gain"], "cars": cars}


## Roster-style stats (top_kmh, launch, grip, brake, mass_kg) with the upgrades on.
static func stats_with(car_id: String, stages: Variant) -> Dictionary:
	var m := model()
	var c: Dictionary = m.roster.car(car_id)
	if c.is_empty():
		return {}
	return _stats_scaled(c["stats"], clean(stages), scale_of(car_id))


## Car script stats (Roster.car_stats names) with the upgrades on, for a race. A Balanced car (its
## stats carry "balanced": true) is returned unchanged: Balanced ignores upgrades.
static func apply_race(race_stats: Dictionary, car_id: String, stages: Variant) -> Dictionary:
	if bool(race_stats.get("balanced", false)):
		return race_stats
	var s := clean(stages)
	if total_stages(s) == 0:
		return race_stats
	var g := _raw_gain(s)
	var k := scale_of(car_id)
	var out := race_stats.duplicate()
	for row: Array in STAT_KEYS:
		if out.has(row[1]):
			out[row[1]] = float(out[row[1]]) * (1.0 + k * float(g[row[0]]))
	# Grip also lifts the grip a car keeps in a drift and off the road.
	for extra: String in ["drift_tyre_grip", "offroad_grip"]:
		if out.has(extra):
			out[extra] = float(out[extra]) * (1.0 + k * float(g["grip"]))
	out["upgraded"] = true
	return out


# ---- rating ----

## The car's benchmark lap as a percentage of the reference car's (hover cars after the lane credit).
static func pct(car_id: String, stages: Variant = {}) -> float:
	var m := model()
	var c: Dictionary = m.roster.car(car_id)
	if c.is_empty():
		return 100.0
	return Balanced.benchmark_pct(m, stats_with(car_id, stages), str(c["drive_type"]) == "hover")


static func rating_of_pct(p: float) -> int:
	var cfg := config()
	return clampi(roundi(100.0 + (float(cfg["pct_zero"]) - p) * float(cfg["per_pct"])), int(cfg["min"]), int(cfg["max"]))


static func pct_of_rating(r: float) -> float:
	var cfg := config()
	return float(cfg["pct_zero"]) - (r - 100.0) / float(cfg["per_pct"])


## One whole number, 100 to 999. Faster car, higher number.
static func rating(car_id: String, stages: Variant = {}) -> int:
	return rating_of_pct(pct(car_id, stages))


## Every roster car: {id, rating, full}: the rating now and fully upgraded.
static func table(stages_by_car: Dictionary = {}) -> Array:
	var out: Array = []
	for id: String in model().roster.ids():
		out.append({"id": id, "rating": rating(id, stages_by_car.get(id, {})), "full": rating(id, full_stages())})
	return out


## What one more stage of a part would do: {before, after} ratings, or {} at stage 5.
static func step_preview(car_id: String, stages: Variant, part: String) -> Dictionary:
	var c := clean(stages)
	if not c.has(part) or int(c[part]) >= MAX_STAGE:
		return {}
	var n := c.duplicate()
	n[part] = int(c[part]) + 1
	return {"before": rating(car_id, c), "after": rating(car_id, n)}


# ---- the race against the car ----

static func colour_of(tone: String) -> Color:
	return Tokens.colour(str((config()["colours"] as Dictionary).get(tone, "white")))


## Your car against the race: {tone ("green", "amber", "red"), words, colour, diff, symbol}.
## At or above is green "Ready"; up to amber_band (40) below is amber; more is red. The symbol
## ("check", "warning") means the answer never depends on colour alone.
static func compare(car_rating: int, race_rating: int) -> Dictionary:
	var cfg := config()
	var diff := car_rating - race_rating
	var tone := "green"
	if diff < 0:
		tone = "amber" if -diff <= int(cfg["amber_band"]) else "red"
	return {"tone": tone, "words": str((cfg["words"] as Dictionary)[tone]), "colour": colour_of(tone), "diff": diff,
			"symbol": "check" if tone == "green" else "warning"}


## The one next step under the words: {kind ("none", "upgrade", "swap"), text, reach, cars}.
## Green: none. Below with stages left: "Upgrade" and the rating the car could reach. Fully upgraded:
## "Fully upgraded: choose a stronger car" and the cars you own that fit (rating at or above the race;
## owned_ratings is {car_id: rating}; cap_rank limits to cars the event allows, with ranks from the roster levels).
static func next_step(car_id: String, stages: Variant, race_rating: int, owned_ratings: Dictionary, cap_ok: Callable = Callable()) -> Dictionary:
	var now := rating(car_id, stages)
	if now >= race_rating:
		return {"kind": "none", "text": "", "reach": now, "cars": []}
	if not is_full(stages):
		var reach := rating(car_id, full_stages())
		return {"kind": "upgrade", "text": "Upgrade: this car could reach %d" % reach, "reach": reach, "cars": []}
	var fit: Array = []
	for id: String in owned_ratings:
		if id == car_id or int(owned_ratings[id]) < race_rating:
			continue
		if cap_ok.is_valid() and not bool(cap_ok.call(id)):
			continue
		fit.append(id)
	fit.sort_custom(func(a: String, b: String) -> bool: return int(owned_ratings[a]) > int(owned_ratings[b]))
	var names: Array = []
	for id: String in fit.slice(0, 3):
		names.append("%s %d" % [id.capitalize(), int(owned_ratings[id])])
	var text := "Fully upgraded: choose a stronger car"
	text += (". Yours that fit: " + ", ".join(names)) if not names.is_empty() else ". None of your cars reach it yet"
	return {"kind": "swap", "text": text, "reach": now, "cars": fit}


# ---- races ----

## {rating, difficulty} for a Story mission id ("c1_m1"), or {}.
static func race_for_mission(id: String) -> Dictionary:
	return (races().get("missions", {}) as Dictionary).get(id, {})


## {rating, difficulty} for a Career event id ("d1e1"), or {}.
static func race_for_event(id: String) -> Dictionary:
	return (races().get("events", {}) as Dictionary).get(id, {})


## Roster-style stats for an opponent car whose benchmark lap equals the race's rating: the car's four
## banded stats move together (keeping their shape) until the lap lands on the rating's pct.
## Opponents are set to the race, never to the player's car.
static func opponent_stats(car_id: String, race_rating: int) -> Dictionary:
	var m := model()
	var c: Dictionary = m.roster.car(car_id)
	if c.is_empty():
		return {}
	var hover := str(c["drive_type"]) == "hover"
	var want := pct_of_rating(float(race_rating))
	var base: Dictionary = c["stats"]
	var lo := 0.6
	var hi := 1.6
	for _i in 26:
		var mid := (lo + hi) * 0.5
		if Balanced.benchmark_pct(m, _scaled(base, mid), hover) > want:
			lo = mid
		else:
			hi = mid
	return _scaled(base, (lo + hi) * 0.5)


static func _scaled(base: Dictionary, f: float) -> Dictionary:
	var out := base.duplicate()
	for row: Array in STAT_KEYS:
		out[row[0]] = float(base[row[0]]) * f
	return out
