extends SceneTree
## Headless roster test (S16). Final line:  ROSTER PASS <n> checks   or   ROSTER FAIL <reason>
## Run: godot --headless --path <project> --script res://games/unleashed/tests/roster_test.gd
## Checks the data rules of DESIGN.md sections 4A, 4B and 6, then breaks one rule at a time to see the loader refuse it.
## The per car benchmark lap is PENDING (needs the S2 autopilot for any car file): it prints a PENDING line, not a pass.

const Roster := preload("res://games/unleashed/roster/roster.gd")
const Data := preload("res://games/unleashed/core/data.gd")
const Profile := preload("res://games/unleashed/progress/profile.gd")
const Economy := preload("res://games/unleashed/economy/economy.gd")
const Events := preload("res://games/unleashed/core/events.gd")

const DIR := "res://games/unleashed/roster/"
const EXPECTED_IDS := ["blade", "pip", "bruiser", "ridge", "vapor", "arc", "skiff", "rook", "lumen", "mantis",
		"wraith", "cinder", "tempest", "halo", "meridian", "zenith"]
const HOVER := ["skiff", "mantis", "halo", "zenith"]
const BOUGHT := ["pip", "bruiser", "ridge", "vapor", "arc", "skiff", "lumen", "mantis", "tempest"]
const UNLOCK := ["rook", "wraith", "cinder", "halo"]
const ODYSSEY := ["meridian", "zenith"]
const PRICES := {"pip": [4000, 60], "bruiser": [5000, 80], "ridge": [5000, 80], "vapor": [10000, 180], "arc": [11000, 200],
		"skiff": [12000, 220], "lumen": [22000, 450], "mantis": [24000, 500], "tempest": [50000, 1200]}
const SKILLS := {"lumen": ["afterglow"], "mantis": ["phase_step"], "wraith": ["late_apex"], "cinder": ["bulwark"],
		"tempest": ["overdrive"], "halo": ["updraft"], "meridian": ["echo_charge", "ion_lance"], "zenith": ["ghostline", "slingshot"]}
const LEVELS := {"common": ["blade", "pip", "bruiser", "ridge"], "rare": ["vapor", "arc", "skiff", "rook"],
		"epic": ["lumen", "mantis", "wraith", "cinder"], "legendary": ["tempest", "halo"], "odyssey": ["meridian", "zenith"]}

var checks := 0
var failed := ""


func _initialize() -> void:
	Profile.use_memory_only(true)
	var cars_doc := _read("cars.json")
	var levels_doc := _read("levels.json")
	var unlocks_doc := _read("unlocks.json")
	var r: RefCounted = Roster.load_dir(DIR)
	ok(r.ok, "shipped roster refused: " + r.error)
	if r.ok:
		_ids_and_levels(r)
		_routes(r)
		_bands(r, cars_doc, levels_doc)
		_skills(r)
		_hover(r)
		_prices_and_buying(r)
		_hook(r)
		_lap_hook(r)
	_refusals(cars_doc, levels_doc, unlocks_doc)
	_economy_differences(r)
	Events.reset()
	if failed.is_empty():
		print("ROSTER PASS %d checks" % checks)
		quit(0)
	else:
		print("ROSTER FAIL " + failed)
		quit(1)


func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond and failed.is_empty():
		failed = what


func _read(file: String) -> Dictionary:
	var res := Data.load_json(DIR + file)
	if not res.ok:
		failed = res.error
		return {}
	return res.data


# ---------- ids and levels ----------

func _ids_and_levels(r: RefCounted) -> void:
	var ids: Array = r.ids()
	ok(ids == EXPECTED_IDS, "car ids or their order changed: %s" % str(ids))
	var seen := {}
	for id: String in ids:
		ok(not seen.has(id), "id used twice: " + id)
		seen[id] = true
		ok(not r.car(id).is_empty() and r.car(id)["id"] == id, "car lookup failed: " + id)
	ok(r.car("nobody").is_empty(), "unknown id returned a car")
	ok(r.level_ids() == ["common", "rare", "epic", "legendary", "odyssey"], "level order wrong")
	for lv: String in LEVELS:
		ok(r.cars_at_level(lv) == LEVELS[lv], "wrong cars at %s: %s" % [lv, str(r.cars_at_level(lv))])
		ok(int(r.level(lv)["cars"]) == (LEVELS[lv] as Array).size(), "level %s car count" % lv)
	var tuning := [40, 70, 110, 160, 160]
	var pct := [100.0, 98.0, 96.0, 94.5, 93.5]
	var i := 0
	for lv: String in r.level_ids():
		ok(int(r.level(lv)["tuning_embers"]) == tuning[i], "tuning price at " + lv)
		ok(is_equal_approx(float(r.lap_target(lv)["pct"]), pct[i]), "lap target at " + lv)
		ok(int(r.level(lv)["rank"]) == i + 1, "rank at " + lv)
		i += 1
	var points: Array = r.mastery_points()
	ok(points == [40, 100, 180, 280, 400, 540, 700, 880, 1050, 1200], "mastery points table")
	ok(r.mastery_level(39) == 0 and r.mastery_level(40) == 1 and r.mastery_level(1199) == 9 and r.mastery_level(1200) == 10, "mastery level maths")


# ---------- routes: every car in exactly one ----------

func _routes(r: RefCounted) -> void:
	var count := {}
	for route: String in Roster.ROUTES:
		for id: String in r.ids_on_route(route):
			count[id] = int(count.get(id, 0)) + 1
	for id: String in r.ids():
		ok(int(count.get(id, 0)) == 1, "%s is on %d routes, not exactly one" % [id, int(count.get(id, 0))])
		ok(Roster.ROUTES.has(r.route_of(id)), "%s has an unknown route" % id)
	ok(r.ids_on_route("starter") == ["blade"], "starter should be Blade only")
	ok(_same_set(r.ids_on_route("bought"), BOUGHT), "bought route: " + str(r.ids_on_route("bought")))
	ok(_same_set(r.ids_on_route("unlock"), UNLOCK), "unlock route: " + str(r.ids_on_route("unlock")))
	ok(_same_set(r.ids_on_route("odyssey"), ODYSSEY), "odyssey route: " + str(r.ids_on_route("odyssey")))
	# Each unlock only car has exactly one condition, and each condition one car.
	var defs: Array = r.unlock_defs()
	ok(defs.size() == 4, "four unlock conditions expected")
	for car_id: String in UNLOCK:
		var u: Dictionary = r.unlock_for_car(car_id)
		ok(not u.is_empty() and u["id"] == r.car(car_id)["unlock_id"], "unlock for " + car_id)
		ok(String(r.obtain(car_id)["text"]) == String(u["text"]), "garage text for " + car_id)
	var conds := {"rook": ["knockout_wins", 5], "cinder": ["mastery10_cars", 3], "halo": ["settled_drivers", 5]}
	for car_id: String in conds:
		var u: Dictionary = r.unlock_for_car(car_id)
		ok(u["counter"] == conds[car_id][0] and int(u["target"]) == conds[car_id][1], "condition numbers for " + car_id)
	ok(r.unlock_for_car("rook")["difficulties"] == ["pro", "legend"], "Rook must not accept Rookie")
	ok(r.unlock_for_car("wraith")["event_id"] == "d4e6", "Wraith is the District 4 finale")


# ---------- stat bands (recomputed here, independent of the loader) ----------

func _bands(r: RefCounted, cars_doc: Dictionary, levels_doc: Dictionary) -> void:
	var gs: float = float(levels_doc["hover_grip_scale"])
	var bs: float = float(levels_doc["hover_brake_scale"])
	ok(is_equal_approx(gs, 0.92) and is_equal_approx(bs, 0.88), "hover grip and brake scales are 0.92 and 0.88 (raised by the balance pass)")
	for c: Dictionary in cars_doc["cars"]:
		var l: Dictionary = levels_doc["levels"][c["level"]]
		var s: Dictionary = c["stats"]
		var hover: bool = c["drive_type"] == "hover"
		_in(float(s["top_kmh"]), l["top_kmh"], 1.0, c["id"] + " top speed")
		_in(float(s["launch"]), l["launch"], 1.0, c["id"] + " launch")
		_in(float(s["grip"]), l["grip"], gs if hover else 1.0, c["id"] + " grip")
		_in(float(s["brake"]), l["brake"], bs if hover else 1.0, c["id"] + " brake")
		var mlo := 950.0 if hover else 1000.0
		var mhi := 1000.0 if hover else 1700.0
		ok(float(s["mass_kg"]) >= mlo and float(s["mass_kg"]) <= mhi, c["id"] + " mass")
		ok(r.in_band(c["id"]) == "", "%s: %s" % [c["id"], r.in_band(c["id"])])
	# The design table's starting values (section 4A), moved inside each band by the balance pass so each
	# wheeled car's benchmark lands on its level target (research/balance-pass.md, tests/balance_test.gd).
	var design := {"blade": [216, 12.0, 1.50, 1200], "pip": [212, 12.0, 1.50, 1050], "bruiser": [214, 11.8, 1.50, 1600],
			"ridge": [215, 11.6, 1.50, 1350], "vapor": [226, 11.8, 1.55, 1150], "arc": [221, 12.5, 1.55, 1100],
			"skiff": [224, 12.5, 1.42, 950], "rook": [223, 12.0, 1.55, 1550], "lumen": [231, 12.5, 1.60, 1150],
			"mantis": [234, 13.0, 1.47, 980], "wraith": [236, 12.6, 1.59, 1150], "cinder": [235, 12.0, 1.60, 1700],
			"tempest": [246, 13.2, 1.62, 1200], "halo": [244, 13.5, 1.51, 1000], "meridian": [250, 13.6, 1.64, 1250],
			"zenith": [248, 14.0, 1.54, 1000]}
	for id: String in design:
		var st: Dictionary = r.car(id)["stats"]
		var d: Array = design[id]
		ok(float(st["top_kmh"]) == float(d[0]) and float(st["launch"]) == float(d[1]) and float(st["grip"]) == float(d[2]) and float(st["mass_kg"]) == float(d[3]), "design table values for " + id)
	ok(is_equal_approx(float(r.car("lumen")["extras"]["drift_tyre_grip"]), 0.24), "Lumen drift grip 0.24")
	ok(is_equal_approx(float(r.car("ridge")["extras"]["offroad_grip"]), 0.85), "Ridge off-road grip 0.85")
	ok(float(r.car("wraith")["stats"]["brake"]) == 18.0, "Wraith base brake 18 (Late Apex makes 20.7)")


func _in(v: float, band: Array, scale: float, what: String) -> void:
	var lo := float(band[0]) * scale - 0.000001
	var hi := float(band[1]) * scale + 0.000001
	ok(v >= lo and v <= hi, "%s %s outside %s to %s" % [what, str(v), str(lo), str(hi)])


# ---------- skills ----------

func _skills(r: RefCounted) -> void:
	var want := {"common": 0, "rare": 0, "epic": 1, "legendary": 1, "odyssey": 2}
	for id: String in r.ids():
		var c: Dictionary = r.car(id)
		ok((c["skills"] as Array).size() == want[c["level"]], "%s has %d skills at %s" % [id, (c["skills"] as Array).size(), c["level"]])
		ok(c["skills"] == SKILLS.get(id, []), "skills of " + id)
	for id: String in ODYSSEY:
		var a: Dictionary = r.skill_info(r.car(id)["skills"][0])
		var b: Dictionary = r.skill_info(r.car(id)["skills"][1])
		ok(a["kind"] != b["kind"], id + " pair needs one passive and one triggered")
		ok(a["family"] != b["family"], id + " pair needs two families")
		ok(not (a["family"] == "charge" and b["family"] == "charge"), id + " pair holds two Charge skills")


func _hover(r: RefCounted) -> void:
	for id: String in r.ids():
		var c: Dictionary = r.car(id)
		ok(bool(c["hover"]) == HOVER.has(id), "hover flag of " + id)
		ok((c["drive_type"] == "hover") == HOVER.has(id), "drive_type of " + id)
		ok(r.is_hover(id) == HOVER.has(id), "is_hover of " + id)
	ok(r.ids().size() - HOVER.size() == 12, "twelve wheeled cars")
	var levels_with_hover := {}
	for id: String in HOVER:
		levels_with_hover[r.level_of(id)] = true
	ok(levels_with_hover.size() == 4 and not levels_with_hover.has("common"), "one hover car at each level from Rare up")


# ---------- prices and buying ----------

func _prices_and_buying(r: RefCounted) -> void:
	var coins := 0
	var embers := 0
	for id: String in BOUGHT:
		var p: Dictionary = r.obtain(id)
		ok(p["buyable"] and p["route"] == "bought", id + " should be buyable")
		ok(int(p["coins"]) == PRICES[id][0] and int(p["embers"]) == PRICES[id][1], "price of " + id)
		ok(int(p["embers"]) > 0, id + " must keep an Ember licence")
		coins += int(p["coins"])
		embers += int(p["embers"])
	ok(coins == 143000 and embers == 2970, "all bought cars total 143000 coins and 2970 Embers, got %d and %d" % [coins, embers])
	ok(r.obtain("blade")["route"] == "starter" and not r.obtain("blade")["buyable"], "Blade is the free starter")
	ok(r.car("blade")["price"]["coins"] == 0, "starter price")
	for id: String in UNLOCK + ODYSSEY:
		ok(r.car(id)["price"] == null, id + " must have no price")
		var p: Dictionary = r.obtain(id)
		ok(not p["buyable"] and int(p["coins"]) == 0 and int(p["embers"]) == 0, id + " is not for sale")
		ok(not r.is_buyable(id), id + " is_buyable")
	ok(_same_set(_buyable(r), BOUGHT), "buyable set is exactly the bought cars")
	# Through every economy path: shop, licence, store, with plenty of money.
	var profile := Profile.new("zz-test-unleashed", "roster-test")
	var eco := Economy.new(profile)
	eco.set_autosave(false)
	eco.admin_grant_coins(10000000)
	eco.admin_grant_embers(1000000)
	var owned_before: Array = (profile.data["owned_cars"] as Array).duplicate()
	for id: String in UNLOCK + ODYSSEY:
		ok(not eco.purchase("car", id).ok, "economy sold " + id)
		ok(not eco.purchase("licence", id).ok, "economy sold a licence for " + id)
		ok(not eco.why_not("car", id).is_empty(), "economy says " + id + " is buyable")
		ok(int(eco.price("car", id)["coins"]) == 0 and int(eco.price("car", id)["embers"]) == 0, "economy has a price for " + id)
	for product: Dictionary in eco.store_products():
		var pid := String(product["id"]) if product.has("id") else ""
		if pid.is_empty():
			continue
		eco.store_grant(pid)
	for id: String in UNLOCK + ODYSSEY:
		ok(not (profile.data["owned_cars"] as Array).has(id), "store or shop granted " + id)
	ok((profile.data["owned_cars"] as Array) == owned_before, "owned cars changed through a non car path")
	# The economy's own price file must not give a unlock or Odyssey car a price.
	var prices := Data.load_json("res://games/unleashed/economy/data/prices.json")
	ok(prices.ok, "prices.json unreadable")
	if prices.ok:
		var cars: Dictionary = prices.data.get("cars", {})
		for id: String in UNLOCK + ODYSSEY:
			if cars.has(id):
				ok(int(cars[id].get("coins", 0)) == 0 and int(cars[id].get("licence_embers", 0)) == 0,
						"prices.json gives %s a price" % id)
		for product: Dictionary in (prices.data.get("store", {}).get("products", {}) as Dictionary).values():
			ok(not product.has("cars"), "a store product grants cars")


func _buyable(r: RefCounted) -> Array:
	var out: Array = []
	for id: String in r.ids():
		if r.is_buyable(id) and r.obtain(id)["buyable"]:
			out.append(id)
	return out


# ---------- the benchmark hook ----------

func _hook(r: RefCounted) -> void:
	var s: Dictionary = r.car_stats("blade")
	ok(is_equal_approx(float(s["top_speed"]), 216.0 / 3.6), "top_speed is km/h over 3.6")
	ok(s["launch_acceleration"] == 12.0 and s["tyre_grip"] == 1.5 and s["brake_deceleration"] == 17.5 and s["car_mass"] == 1200.0, "hook values for Blade")
	ok(s["drive_type"] == "wheels" and s["level"] == "common" and s["skills"] == [], "hook labels for Blade")
	ok(r.car_stats("lumen")["drift_tyre_grip"] == 0.24, "extras reach the hook")
	ok(r.car_stats("zenith")["drive_type"] == "hover" and (r.car_stats("zenith")["skills"] as Array).size() == 2, "hook for Zenith")
	ok(r.car_stats("nobody").is_empty(), "hook for an unknown car")
	# The hook keys are real exports of the car script.
	var car_src := FileAccess.get_file_as_string("res://games/unleashed/scripts/car.gd")
	for key: String in ["top_speed", "launch_acceleration", "tyre_grip", "brake_deceleration", "car_mass"]:
		ok(car_src.contains("var %s " % key) or car_src.contains("var %s:" % key), "car.gd has no export " + key)


## The per car lap time check is PENDING: it needs the S2 autopilot driving any car file (S2 follow-up 4)
## and the hover cars need S17. Here the check function itself is tested with a stand in lap model, so the
## day a lap runner exists it only has to supply `lap_seconds`. Nothing below counts as a lap pass.
func _lap_hook(r: RefCounted) -> void:
	var reference := 80.0
	for id: String in r.ids():
		var target: float = float(r.lap_target(r.level_of(id))["pct"])
		ok(r.lap_problem(id, reference * target / 100.0, reference) == "", "lap check rejected an exact lap for " + id)
		ok(r.lap_problem(id, reference * (target + 0.6) / 100.0, reference) != "", "lap check accepted a lap 0.6% over for " + id)
	ok(r.lap_problem("blade", 0.0, 80.0) != "", "lap check accepted a zero lap")
	var runner := "res://games/unleashed/tests/benchmark_lap.gd"
	if FileAccess.file_exists(runner):
		print("LAP runner present but not wired in this test yet: %s" % runner)
	print("LAP PENDING %d cars: benchmark laps need the autopilot for any car file (S2) and hover maths (S17); not passed" % r.ids().size())


# ---------- refusals: break one rule at a time ----------

func _refusals(cars_doc: Dictionary, levels_doc: Dictionary, unlocks_doc: Dictionary) -> void:
	_expect_refused("Odyssey car with a price", func(c, _l, _u): _car(c, "zenith")["price"] = {"coins": 1000, "embers": 10}, "no price")
	_expect_refused("unlock only car with a price", func(c, _l, _u): _car(c, "rook")["price"] = {"coins": 9000, "embers": 100}, "no price")
	_expect_refused("bought car without a licence", func(c, _l, _u): _car(c, "pip")["price"] = {"coins": 4000, "embers": 0}, "licence")
	_expect_refused("bought car without a price", func(c, _l, _u): _car(c, "arc")["price"] = null, "price")
	_expect_refused("Odyssey car marked bought", func(c, _l, _u): _car(c, "meridian")["route"] = "bought", "price")
	_expect_refused("unknown route", func(c, _l, _u): _car(c, "pip")["route"] = "gift", "route")
	_expect_refused("route not a string", func(c, _l, _u): _car(c, "pip")["route"] = ["bought", "unlock"], "route")
	_expect_refused("duplicate id", func(c, _l, _u): _car(c, "pip")["id"] = "blade", "twice")
	_expect_refused("duplicate name", func(c, _l, _u): _car(c, "pip")["name"] = "Blade", "name")
	_expect_refused("bad id characters", func(c, _l, _u): _car(c, "pip")["id"] = "Pip Car", "id must be")
	_expect_refused("top speed over the band", func(c, _l, _u): _car(c, "pip")["stats"]["top_kmh"] = 217, "top_kmh")
	_expect_refused("grip under the band", func(c, _l, _u): _car(c, "vapor")["stats"]["grip"] = 1.40, "grip")
	_expect_refused("launch over the band", func(c, _l, _u): _car(c, "tempest")["stats"]["launch"] = 13.6, "launch")
	_expect_refused("brake under the band", func(c, _l, _u): _car(c, "lumen")["stats"]["brake"] = 17.0, "brake")
	_expect_refused("hover car with wheeled grip", func(c, _l, _u): _car(c, "skiff")["stats"]["grip"] = 1.45, "grip")
	_expect_refused("mass out of range", func(c, _l, _u): _car(c, "cinder")["stats"]["mass_kg"] = 1900, "mass")
	_expect_refused("Epic car with no skill", func(c, _l, _u): _car(c, "lumen")["skills"] = [], "skill")
	_expect_refused("Epic car with two skills", func(c, _l, _u): _car(c, "lumen")["skills"] = ["afterglow", "bulwark"], "skill")
	_expect_refused("Legendary car with no skill", func(c, _l, _u): _car(c, "tempest")["skills"] = [], "skill")
	_expect_refused("Odyssey car with one skill", func(c, _l, _u): _car(c, "meridian")["skills"] = ["echo_charge"], "skill")
	_expect_refused("Rare car with a skill", func(c, _l, _u): _car(c, "vapor")["skills"] = ["overdrive"], "skill")
	_expect_refused("Common car with a skill", func(c, _l, _u): _car(c, "pip")["skills"] = ["afterglow"], "skill")
	_expect_refused("unknown skill", func(c, _l, _u): _car(c, "lumen")["skills"] = ["warp"], "unknown skill")
	_expect_refused("Odyssey pair of two passives", func(c, _l, _u): _car(c, "meridian")["skills"] = ["echo_charge", "ghostline"], "pair")
	_expect_refused("Odyssey pair of two triggered", func(c, _l, _u): _car(c, "zenith")["skills"] = ["ion_lance", "slingshot"], "pair")
	_expect_refused("banned Odyssey pair", func(_c, l, _u): l["banned_pairs"].append(["echo_charge", "ion_lance"]), "banned")
	_expect_refused("hover flag off on a hover car", func(c, _l, _u): _car(c, "halo")["hover"] = false, "hover flag")
	_expect_refused("hover flag on a wheeled car", func(c, _l, _u): _car(c, "blade")["hover"] = true, "hover flag")
	_expect_refused("unknown drive type", func(c, _l, _u): _car(c, "blade")["drive_type"] = "tracks", "drive_type")
	_expect_refused("hover car at Common", Callable(self, "_m_hover_common"), "hover")
	_expect_refused("unknown level", func(c, _l, _u): _car(c, "pip")["level"] = "mythic", "level")
	_expect_refused("a car dropped", func(c, _l, _u): c["cars"].pop_back(), "level")
	_expect_refused("two starters", Callable(self, "_m_two_starters"), "starter")
	_expect_refused("unlock car without its unlock", func(c, _l, _u): _car(c, "wraith")["unlock_id"] = null, "unlock")
	_expect_refused("unlock car naming a missing unlock", func(c, _l, _u): _car(c, "wraith")["unlock_id"] = "nope", "nope")
	_expect_refused("two cars sharing one unlock", func(c, _l, _u): _car(c, "cinder")["unlock_id"] = "wraith_finale", "unlock")
	_expect_refused("bought car with an unlock", func(c, _l, _u): _car(c, "pip")["unlock_id"] = "rook_knockout", "unlock")
	_expect_refused("Odyssey car with an unlock", func(c, _l, _u): _car(c, "zenith")["unlock_id"] = "halo_grudges", "unlock")
	_expect_refused("unlock for a bought car", func(_c, _l, u): u["unlocks"][0]["car"] = "pip", "unlock")
	_expect_refused("unlock with no target", func(_c, _l, u): u["unlocks"][0]["target"] = 0, "target")
	_expect_refused("unknown unlock kind", func(_c, _l, u): u["unlocks"][1]["kind"] = "luck", "kind")
	_expect_refused("missing key", func(c, _l, _u): _car(c, "pip").erase("archetype"), "archetype")
	_expect_refused("stat of the wrong type", func(c, _l, _u): _car(c, "pip")["stats"]["launch"] = "fast", "launch")
	_expect_refused("level band reversed", func(_c, l, _u): l["levels"]["rare"]["top_kmh"] = [226, 212], "low above high")
	_expect_refused("level routes do not add up", func(_c, l, _u): l["levels"]["epic"]["routes"]["bought"] = 3, "routes")
	_expect_refused("mastery table too short", func(_c, l, _u): l["mastery_points"].pop_back(), "mastery")
	# Bad files by name.
	var gone: RefCounted = Roster.load_dir("res://games/unleashed/roster/no_such_folder/")
	ok(not gone.ok and gone.error.contains("not found"), "missing folder not refused in words: " + gone.error)
	var junk: RefCounted = Roster.from_data([1, 2], levels_doc, unlocks_doc)
	ok(not junk.ok and not junk.error.is_empty(), "array instead of cars file accepted")
	# A refused roster hands out nothing.
	ok(junk.ids().is_empty() and junk.car("blade").is_empty() and not junk.is_buyable("pip"), "refused roster still serves data")
	# Sanity: the unbroken copies pass through from_data.
	var good: RefCounted = Roster.from_data(cars_doc.duplicate(true), levels_doc.duplicate(true), unlocks_doc.duplicate(true))
	ok(good.ok, "unbroken data refused through from_data: " + good.error)
	# The test itself reads the shipped files: the loader must hand back what the file says.
	ok(good.ids().size() == (cars_doc["cars"] as Array).size(), "loader dropped cars")


func _m_hover_common(c: Dictionary, _l: Dictionary, _u: Dictionary) -> void:
	_car(c, "pip")["drive_type"] = "hover"
	_car(c, "pip")["hover"] = true


func _m_two_starters(c: Dictionary, _l: Dictionary, _u: Dictionary) -> void:
	_car(c, "pip")["route"] = "starter"
	_car(c, "pip")["price"] = {"coins": 0, "embers": 0}


func _car(doc: Dictionary, id: String) -> Dictionary:
	for c: Dictionary in doc["cars"]:
		if c["id"] == id:
			return c
	push_error("test bug: no car " + id)
	return {}


func _expect_refused(label: String, mutate: Callable, word: String) -> void:
	var c: Dictionary = _read("cars.json")
	var l: Dictionary = _read("levels.json")
	var u: Dictionary = _read("unlocks.json")
	mutate.call(c, l, u)
	var r: RefCounted = Roster.from_data(c, l, u)
	ok(not r.ok, "loader accepted: " + label)
	ok(r.error.to_lower().contains(word.to_lower()), "refusal for '%s' did not say '%s': %s" % [label, word, r.error])


# ---------- notes for the economy follow up (printed, never a failure) ----------

func _economy_differences(r: RefCounted) -> void:
	if r == null or not r.ok:
		return
	var prices := Data.load_json("res://games/unleashed/economy/data/prices.json")
	if not prices.ok:
		return
	var cars: Dictionary = prices.data.get("cars", {})
	var notes: Array = []
	for id: String in r.ids():
		var want: Dictionary = r.obtain(id)
		if not cars.has(id):
			notes.append("%s missing from prices.json (%s)" % [id, want["route"]])
		elif r.is_buyable(id) and (int(cars[id]["coins"]) != int(want["coins"]) or int(cars[id]["licence_embers"]) != int(want["embers"])):
			notes.append("%s prices.json %d/%d, design %d/%d" % [id, int(cars[id]["coins"]), int(cars[id]["licence_embers"]), int(want["coins"]), int(want["embers"])])
	print("NOTE economy differences: " + "; ".join(notes))


func _same_set(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for x: Variant in a:
		if not b.has(x):
			return false
	return true
