extends RefCounted
## Price list and reward tables. DESIGN.md sections 4A, 6.
##
## There is NO second list of cars here. Which cars exist, their level, route and the coin
## and Ember price of the bought ones come from the roster (res://games/unleashed/roster/,
## cars.json and levels.json). The catalog copies the roster's bought cars into
## prices["cars"] (so tests can tamper with the copy and check() notices) and reads the
## per level tuning price from the roster's levels. Everything else is in
## res://games/unleashed/economy/data/prices.json and rewards.json.
##
##   var c = Catalog.load_all()      -> instance; c.problems is empty when everything is consistent
##   c.prices, c.rewards             the parsed data (whole numbers are int); prices["cars"] = bought cars only
##   c.roster                        the roster the prices were taken from
##   c.car(id)                       {name, level, route, coins, licence_embers} for the starter and the
##                                   bought cars; {} for unlock only and Odyssey cars (they have no price)
##   c.priced_ids() -> Array         exactly the roster's bought cars
##   c.cosmetic(id), c.product(id)   Dictionary or {} when unknown. Mastery, Rival and Odyssey
##                                   cosmetics are generated from the ids (never sold)
##   c.tuning_price(car_id)          Embers per slider, by the car's level (-1 when unknown)
##   c.rank_price(rank) / c.forged_price()   Embers
##   c.check() -> PackedStringArray  re-runs the checks (tests change data and call this)

const DIR := "res://games/unleashed/economy/data/"
const Profile := preload("res://games/unleashed/progress/profile.gd")
const Roster := preload("res://games/unleashed/roster/roster.gd")
const PRODUCT_KEYS := ["name", "coins", "cosmetics", "price_usd_cents"]
const DIFFICULTIES := ["rookie", "pro", "legend"]
const EARNED_BY := ["mastery", "rival", "odyssey", "story"]
## Never an Ember source, whatever the data file says.
const NEVER_EMBER_SOURCES := ["store_sim", "store", "purchase", "convert", "coins", "admin", "unlock", "grant", "local"]

var prices: Dictionary = {}
var rewards: Dictionary = {}
var roster: RefCounted = null
var problems := PackedStringArray()


static func load_all(prices_path: String = DIR + "prices.json", rewards_path: String = DIR + "rewards.json", p_roster: RefCounted = null) -> RefCounted:
	var c: RefCounted = load("res://games/unleashed/economy/catalog.gd").new()
	c.roster = p_roster if p_roster != null else Roster.shared()
	c.prices = _read(prices_path)
	c.rewards = _read(rewards_path)
	if not c.prices.is_empty():
		c.prices["cars"] = _bought_from_roster(c.roster)
	c.problems = c.check()
	return c


static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or typeof(json.data) != TYPE_DICTIONARY:
		return {}
	return Profile.restore_ints(json.data) as Dictionary


static func _bought_from_roster(r: RefCounted) -> Dictionary:
	var out := {}
	if r == null or not r.ok:
		return out
	for id: String in r.ids_on_route("bought"):
		var c: Dictionary = r.car(id)
		var price: Variant = c.get("price")
		if price is Dictionary:
			out[id] = {"name": c["name"], "level": c["level"], "coins": int(price["coins"]), "licence_embers": int(price["embers"])}
	return out


## Cars that have a price: exactly the roster's bought cars.
func priced_ids() -> Array:
	return (prices.get("cars", {}) as Dictionary).keys()


func car(id: String) -> Dictionary:
	var priced: Dictionary = prices.get("cars", {})
	if priced.has(id):
		return priced[id]
	if roster != null and roster.ok and roster.route_of(id) == "starter":
		return {"name": roster.car(id)["name"], "level": roster.level_of(id), "route": "starter", "coins": 0, "licence_embers": 0}
	return {}


## Level id of any roster car ("" when unknown).
func level_of(id: String) -> String:
	return roster.level_of(id) if roster != null and roster.ok else ""


func cosmetic(id: String) -> Dictionary:
	var c: Dictionary = (prices.get("cosmetics", {}) as Dictionary).get(id, {})
	if not c.is_empty():
		return c
	return _generated_cosmetic(id)


## Earned only cosmetics that exist for every car or driver: mastery_<car>_<1..10>,
## rival_paint_<driver>, odyssey_paint_<car>. Never sold, never priced.
func _generated_cosmetic(id: String) -> Dictionary:
	if roster == null or not roster.ok:
		return {}
	if id.begins_with("mastery_"):
		var rest := id.trim_prefix("mastery_")
		var cut := rest.rfind("_")
		if cut > 0:
			var car_id := rest.substr(0, cut)
			var lvl := rest.substr(cut + 1)
			if roster.has_car(car_id) and lvl.is_valid_int() and int(lvl) >= 1 and int(lvl) <= 10:
				var kinds: Dictionary = prices.get("mastery_cosmetics", {})
				return {"kind": String(kinds.get(lvl, "paint")), "name": "%s mastery %s" % [roster.car(car_id)["name"], lvl], "sold": false, "earned_by": "mastery"}
	elif id.begins_with("rival_paint_"):
		var d := id.trim_prefix("rival_paint_")
		if (prices.get("rival_drivers", []) as Array).has(d):
			return {"kind": "paint", "name": "Rival paint: " + d.capitalize(), "sold": false, "earned_by": "rival"}
	elif id.begins_with("odyssey_paint_"):
		var c := id.trim_prefix("odyssey_paint_")
		if roster.has_car(c) and roster.route_of(c) == "odyssey":
			return {"kind": "paint", "name": "Odyssey paint: " + c.capitalize(), "sold": false, "earned_by": "odyssey"}
	return {}


func product(id: String) -> Dictionary:
	return (prices.get("store", {}).get("products", {}) as Dictionary).get(id, {})


func store_enabled() -> bool:
	return bool((prices.get("store", {}) as Dictionary).get("enabled", false))


## Embers per tuning slider, from the car's level (Common 40 ... Odyssey 160).
func tuning_price(car_id: String) -> int:
	if roster == null or not roster.ok or not roster.has_car(car_id):
		return -1
	return int(roster.level(roster.level_of(car_id)).get("tuning_embers", -1))


## The price of one upgrade stage (1 to 5) of a car, by the car's level: {coins, embers}, or {} when unknown.
func upgrade_price(car_id: String, stage: int) -> Dictionary:
	var u: Dictionary = prices.get("upgrades", {})
	if u.is_empty() or roster == null or not roster.ok or not roster.has_car(car_id) or stage < 1 or stage > 5:
		return {}
	var lvl: String = roster.level_of(car_id)
	var cm: Array = u.get("coins_mult", [])
	var em: Array = u.get("embers_mult", [])
	var cb := float((u.get("coins_base", {}) as Dictionary).get(lvl, -1))
	var eb := float((u.get("embers_base", {}) as Dictionary).get(lvl, -1))
	if cb < 0.0 or eb < 0.0 or cm.size() != 5 or em.size() != 5:
		return {}
	return {"coins": int(roundf(cb * float(cm[stage - 1]) / 5.0)) * 5, "embers": int(roundf(eb * float(em[stage - 1])))}


func upgrade_parts() -> Array:
	return (prices.get("upgrades", {}) as Dictionary).get("parts", [])


func rank_price(rank: int) -> Dictionary:
	return (prices.get("skill_ranks", {}) as Dictionary).get(str(rank), {})


func forged_price() -> int:
	return int((prices.get("forged", {}) as Dictionary).get("embers", -1))


func forged_finishes() -> Array:
	return (prices.get("forged", {}) as Dictionary).get("finishes", [])


func district_mult(district: int) -> float:
	var t: Array = rewards.get("district_mult", [1.0])
	return float(t[clampi(district, 1, t.size()) - 1])


func is_ember_source(source: String) -> bool:
	return (rewards.get("ember_sources", []) as Array).has(source)


func check() -> PackedStringArray:
	var p := PackedStringArray()
	if prices.is_empty():
		p.append("prices.json missing or not a JSON object")
		return p
	if rewards.is_empty():
		p.append("rewards.json missing or not a JSON object")
		return p
	if roster == null or not roster.ok:
		p.append("the roster is not loaded: " + (String(roster.error) if roster != null else "none"))
		return p
	# One list of cars: the price list is exactly the roster's bought cars, at the roster's prices.
	var cars: Dictionary = prices.get("cars", {})
	var bought: Array = roster.ids_on_route("bought")
	for id in cars:
		if not bought.has(id):
			p.append("price list holds %s, which the roster does not sell" % id)
	for id in bought:
		var rc: Dictionary = roster.car(id)
		if not cars.has(id):
			p.append("price list is missing the bought car %s" % id)
			continue
		var c: Dictionary = cars[id]
		if typeof(c.get("coins")) != TYPE_INT or int(c["coins"]) < 0:
			p.append("car %s coins must be a whole number, 0 or more" % id)
		if typeof(c.get("licence_embers")) != TYPE_INT or int(c["licence_embers"]) < 0:
			p.append("car %s licence_embers must be a whole number, 0 or more" % id)
		if int(c.get("coins", 0)) > 0 and int(c.get("licence_embers", 0)) <= 0:
			p.append("car %s costs coins but has no Ember licence (money must never skip the grind)" % id)
		if c.get("level") != rc["level"] or int(c.get("coins", -1)) != int(rc["price"]["coins"]) \
				or int(c.get("licence_embers", -1)) != int(rc["price"]["embers"]):
			p.append("car %s differs from the roster's level or price" % id)
	for id in roster.ids():
		if roster.route_of(id) in ["unlock", "odyssey"] and cars.has(id):
			p.append("%s is %s only and must not have a price" % [id, roster.route_of(id)])
	for lvl in roster.level_ids():
		if int(roster.level(lvl).get("tuning_embers", 0)) <= 0:
			p.append("level %s needs a positive tuning_embers" % lvl)
	var up: Dictionary = prices.get("upgrades", {})
	if up.is_empty():
		p.append("prices.json has no upgrades section")
	else:
		for lvl in roster.level_ids():
			for st in range(1, 6):
				var cost: Dictionary = {}
				for id2 in roster.ids():
					if roster.level_of(id2) == lvl:
						cost = upgrade_price(id2, st)
						break
				if cost.is_empty() or int(cost["coins"]) <= 0:
					p.append("level %s stage %d has no upgrade price" % [lvl, st])
				elif st >= 3 and int(cost["embers"]) <= 0:
					p.append("level %s stage %d needs Embers (from stage 3)" % [lvl, st])
				elif st < 3 and int(cost["embers"]) != 0:
					p.append("level %s stage %d must not cost Embers (only from stage 3)" % [lvl, st])
	for r in ["2", "3"]:
		var rp: Dictionary = rank_price(int(r))
		if int(rp.get("embers", 0)) <= 0 or int(rp.get("mastery", 0)) <= 0:
			p.append("skill rank %s needs embers and a mastery gate" % r)
	if forged_price() <= 0 or forged_finishes().size() != 40:
		p.append("forged needs a price and 40 finishes")
	var cos: Dictionary = prices.get("cosmetics", {})
	for id in cos:
		var e: Dictionary = cos[id]
		var sold := bool(e.get("sold", true))
		if sold:
			var c := int(e.get("coins", -1))
			if c < 300 or c > 5000:
				p.append("cosmetic %s must cost 300 to 5000 coins" % id)
			if e.has("embers"):
				p.append("cosmetic %s must not use Embers" % id)
		else:
			if e.has("coins") or e.has("embers"):
				p.append("cosmetic %s is not sold, so it has no price" % id)
			if not EARNED_BY.has(String(e.get("earned_by", ""))):
				p.append("cosmetic %s is not sold and must say earned_by" % id)
	var products: Dictionary = prices.get("store", {}).get("products", {})
	for id in products:
		var pr: Dictionary = products[id]
		for key in pr:
			if not PRODUCT_KEYS.has(key):
				p.append("store product %s has the forbidden key '%s' (stores grant coins and cosmetics only)" % [id, key])
		if int(pr.get("coins", 0)) <= 0 and not pr.has("cosmetics"):
			p.append("store product %s grants nothing" % id)
		for cid in pr.get("cosmetics", []):
			if not cos.has(cid) or not bool(cos[cid].get("sold", true)):
				p.append("store product %s lists %s, which is not a sold cosmetic" % [id, cid])
	if typeof((prices.get("store", {}) as Dictionary).get("enabled", false)) != TYPE_BOOL:
		p.append("store.enabled must be true or false")
	var places: Array = rewards.get("place_coins", [])
	if places.size() != 8:
		p.append("place_coins needs 8 entries")
	for i in range(1, places.size()):
		if int(places[i]) > int(places[i - 1]) or int(places[i]) <= 0:
			p.append("place_coins must be positive and not rise")
	var diff: Dictionary = rewards.get("difficulty", {})
	for d in DIFFICULTIES:
		if float(diff.get(d, 0.0)) <= 0.0:
			p.append("difficulty %s needs a multiplier" % d)
	for key in ["takedown", "charge_cell", "star", "daily_challenge", "daily_run", "grudge_win", "medal",
			"district_mult", "underdog", "loaner", "trial", "odyssey", "story", "versus", "mastery_points"]:
		if not rewards.has(key):
			p.append("rewards missing %s" % key)
	if (rewards.get("district_mult", []) as Array).size() != 5:
		p.append("district_mult needs 5 entries")
	for m in rewards.get("medal_order", []):
		if not (rewards.get("medal", {}) as Dictionary).has(m):
			p.append("medal %s has no reward" % m)
	if (rewards.get("ember_sources", []) as Array).is_empty():
		p.append("ember_sources is empty")
	for s in NEVER_EMBER_SOURCES:
		if (rewards.get("ember_sources", []) as Array).has(s):
			p.append("'%s' must never be an Ember source" % s)
	return p
