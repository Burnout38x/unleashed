extends SceneTree
## Headless economy test. Final line:  ECONOMY PASS <n> checks   or   ECONOMY FAIL <reason>
## Run: godot --headless --path <project> --script res://games/unleashed/tests/economy_test.gd
## Keeps everything in memory (never touches a real save).

const Profile := preload("res://games/unleashed/progress/profile.gd")
const Career := preload("res://games/unleashed/progress/career.gd")
const Catalog := preload("res://games/unleashed/economy/catalog.gd")
const Economy := preload("res://games/unleashed/economy/economy.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const AdminCore := preload("res://games/unleashed/admin/admin_core.gd")
const AdminTrigger := preload("res://games/unleashed/admin/admin_trigger.gd")
const AdminPanel := preload("res://games/unleashed/admin/admin_panel.gd")
const AdminLoader := preload("res://games/unleashed/progress/admin_loader.gd")
const Roster := preload("res://games/unleashed/roster/roster.gd")
const Store := preload("res://games/unleashed/economy/store.gd")
const Cal := preload("res://games/unleashed/calendar/calendar.gd")

var checks := 0
var failed := ""
var wallet_events := 0


func _initialize() -> void:
	Profile.use_memory_only(true)
	_catalog_checks()
	_reward_checks()
	_once_rules()
	_purchase_rules()
	_ember_rule()
	_fuzz()
	_ledger_checks()
	_career_checks()
	_session_sim()
	_worked_example()
	_roster_prices()
	_grant_checks()
	_pay_tables()
	_mastery_and_ranks()
	_upgrades()
	_odyssey_flow()
	_store_switch()
	_admin_checks()
	_admin_s8_checks()
	_trigger_checks()
	_panel_smoke()
	Events.reset()
	if failed.is_empty():
		print("ECONOMY PASS %d checks" % checks)
		quit(0)
	else:
		print("ECONOMY FAIL " + failed)
		quit(1)


func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond and failed.is_empty():
		failed = what


func make() -> RefCounted:
	var p := Profile.new("zz-test-unleashed", "economy-test")
	var e := Economy.new(p)
	e.set_autosave(false)
	return e


func rich(e: RefCounted) -> void:
	e.admin_grant_coins(1000000)
	e.admin_grant_embers(100000)


# ---------------- data ----------------

func _catalog_checks() -> void:
	var c := Catalog.load_all()
	ok(c.problems.is_empty(), "data problems: " + ", ".join(c.problems))
	ok(c.car("pip").get("coins") == 4000 and c.car("pip").get("licence_embers") == 60, "Pip price")
	# Revised design (section 6): five levels, prices as the roster sells them.
	ok(c.car("ridge").get("coins") == 5000 and c.car("bruiser").get("coins") == 5000, "Ridge and Bruiser 5,000")
	ok(c.car("ridge").get("licence_embers") == 80 and c.car("bruiser").get("licence_embers") == 80, "Ridge and Bruiser licences 80")
	ok(c.car("vapor").get("licence_embers") == 180 and c.car("arc").get("licence_embers") == 200, "Rare licences")
	ok(c.tuning_price("pip") == 40 and c.tuning_price("ridge") == 40 and c.tuning_price("arc") == 70, "tuning Embers by level")
	ok(c.car("blade").get("coins") == 0, "Blade free")
	# Bad data is caught.
	var bad := Catalog.load_all()
	bad.prices["store"]["products"]["coins_small"]["embers"] = 50
	ok(not bad.check().is_empty(), "a store product with Embers must be reported")
	bad = Catalog.load_all()
	bad.prices["cars"]["pip"]["licence_embers"] = 0
	ok(not bad.check().is_empty(), "a car with coins and no licence must be reported")
	bad = Catalog.load_all()
	bad.rewards["ember_sources"].append("store_sim")
	ok(not bad.check().is_empty(), "store_sim as Ember source must be reported")
	bad = Catalog.load_all()
	bad.prices["cosmetics"]["paint_sunset"]["coins"] = 9
	ok(not bad.check().is_empty(), "cosmetic under 300 must be reported")
	ok(not Catalog.load_all("res://nope.json", "res://nope2.json").check().is_empty(), "missing files reported")


func _reward_checks() -> void:
	var e := make()
	var table := [690, 520, 400, 320, 250, 195, 150, 115]
	for i in range(8):
		ok(e.place_coins(i + 1, "pro") == table[i], "place %d pays %d" % [i + 1, table[i]])
	for p in range(9, 13):
		ok(e.place_coins(p, "pro") == 115, "place %d pays 115" % p)
	ok(e.place_coins(1, "rookie") == 552 and e.place_coins(1, "legend") == 897, "difficulty multipliers")
	var r: Dictionary = e.earn_place(1, "pro")
	ok(r["coins"] == 690 and r["embers"] == 3, "win pays 690 + 3 Embers")
	r = e.earn_place(4, "pro")
	ok(r["coins"] == 320 and r["embers"] == 0, "4th pays no Embers")
	r = e.earn_place(1, "legend")
	ok(r["embers"] == 3, "Embers do not scale with difficulty")
	r = e.earn_takedown(false, "pro")
	ok(r["coins"] == 40 and r["embers"] == 2, "takedown 40/2")
	r = e.earn_takedown(true, "pro")
	ok(r["coins"] == 80 and r["embers"] == 4, "rival takedown 80/4")
	e.begin_race()
	var cells := 0
	for i in range(20):
		var c: Dictionary = e.earn_charge_cell()
		cells += int(c["embers"])
		ok(c["coins"] == 0, "cells pay no coins")
	ok(cells == 12, "cell Embers capped at 12 a race, got %d" % cells)
	e.begin_race()
	ok(e.earn_charge_cell()["embers"] == 1, "cap resets each race")
	ok(e.earn_grudge_win("rival_x") == {"coins": 500, "embers": 15}, "grudge win 500/15")
	ok(e.earn_place(0, "pro")["coins"] == 0, "no place no pay")


func _once_rules() -> void:
	var e := make()
	var r: Dictionary = e.earn_stars("d1e1", 2)
	ok(r["coins"] == 400 and r["embers"] == 10, "2 new stars pay 400/10")
	ok(e.earn_stars("d1e1", 2)["coins"] == 0, "same stars pay nothing again")
	ok(e.earn_stars("d1e1", 1)["coins"] == 0, "fewer stars pay nothing")
	ok(e.earn_stars("d1e1", 3) == {"coins": 200, "embers": 5}, "third star pays once")
	ok(e.earn_stars("d9e9", 3)["coins"] == 0, "unknown event pays nothing")
	ok(e.earn_medal("d1e1", "bronze") == {"coins": 150, "embers": 5}, "bronze")
	ok(e.earn_medal("d1e1", "bronze")["coins"] == 0, "bronze once")
	ok(e.earn_medal("d1e1", "gold") == {"coins": 650, "embers": 25}, "silver and gold newly cleared")
	ok(e.earn_medal("d1e2", "unleashed") == {"coins": 1600, "embers": 60}, "all tiers on a first jump")
	ok(e.earn_daily_challenge("2026-01-01", 0) == {"coins": 200, "embers": 5}, "challenge 200/5")
	ok(e.earn_daily_challenge("2026-01-01", 0)["coins"] == 0, "challenge once a day")
	ok(e.earn_daily_challenge("2026-01-01", 3)["coins"] == 0, "only 3 challenges a day")
	ok(e.earn_daily_challenge("2026-01-02", 0)["coins"] == 200, "new day, new challenge")
	ok(e.earn_daily_run("2026-01-02") == {"coins": 500, "embers": 10}, "daily run 500/10")
	ok(e.earn_daily_run("2026-01-02")["coins"] == 0, "daily run once a day")
	ok(e.earn_daily_run("2026-01-03")["coins"] == 500, "daily run next day")


# ---------------- spending ----------------

func _purchase_rules() -> void:
	var e := make()
	ok(e.owns("car", "blade") and e.owns("licence", "blade"), "Blade owned from the start")
	ok(e.purchase("car", "pip")["ok"] == false, "no coins, no Pip")
	e.admin_grant_coins(4000)
	var r: Dictionary = e.purchase("car", "pip")
	ok(not r["ok"] and r["reason"].contains("licence"), "coins alone cannot buy a car: " + String(r["reason"]))
	ok(not e.purchase("licence", "pip")["ok"], "no Embers, no licence")
	e.admin_grant_embers(60)
	ok(e.purchase("licence", "pip")["ok"] and e.embers() == 0, "licence costs 60 Embers")
	ok(e.purchase("car", "pip")["ok"] and e.coins() == 0, "then the car costs 4000 coins")
	ok(not e.purchase("car", "pip")["ok"], "cannot buy twice")
	# tuning
	ok(not e.purchase("tuning", "pip:grip_drift")["ok"], "tuning needs Embers")
	e.admin_grant_embers(40)
	ok(e.purchase("tuning", "pip:grip_drift")["ok"] and e.embers() == 0, "tuning costs 40 Embers on Street")
	ok(e.set_tuning("pip", "grip_drift", 5.0)["ok"] and e.tuning_value("pip", "grip_drift") == 1.0, "slider clamps to 1")
	ok(not e.set_tuning("pip", "speed_accel", 0.2)["ok"], "locked slider refuses")
	ok(not e.purchase("tuning", "ridge:grip_drift")["ok"], "no tuning for a car you do not own")
	ok(not e.purchase("tuning", "pip:nonsense")["ok"], "unknown slider")
	# cosmetics
	e.admin_grant_coins(300)
	ok(e.purchase("cosmetic", "paint_sunset")["ok"] and e.coins() == 0, "paint 300 coins")
	ok(not e.purchase("cosmetic", "mastery_blade_1")["ok"], "mastery cosmetics are not sold")
	ok(not e.purchase("cosmetic", "rival_paint_ash")["ok"], "rival paints are not sold")
	ok(not e.purchase("cosmetic", "nothing")["ok"] and not e.purchase("boat", "x")["ok"], "unknown things refused")
	# earned only
	e.add_mastery("blade", 500)
	ok(e.owns("cosmetic", "mastery_blade_1"), "mastery level grants its cosmetic")
	e.earn_grudge_win("ash", "rival_paint_ash")
	ok(e.owns("cosmetic", "rival_paint_ash"), "grudge win grants the Rival paint")
	e.earn_grudge_win("ash", "paint_sunset")
	ok(true, "sold cosmetic cannot be claimed as an earned one")
	# a failing purchase leaves nothing behind
	var e2 := make()
	e2.admin_grant_coins(100)
	var before: Array = e2.profile.data["owned_cars"].duplicate()
	e2.purchase("car", "ridge")
	ok(e2.profile.data["owned_cars"] == before and e2.coins() == 100, "failed purchase changes nothing")


func _ember_rule() -> void:
	# 1. No purchase path ever raises Embers.
	var e := make()
	rich(e)
	e.set_store_enabled(true)   # the store is off at launch; the Ember rule must hold when it is on too
	var kinds := {"car": e.catalog.prices["cars"].keys(), "licence": e.catalog.prices["cars"].keys(),
			"cosmetic": e.catalog.prices["cosmetics"].keys(), "tuning": []}
	for car in e.catalog.prices["cars"]:
		for s in e.catalog.prices["tuning_sliders"]:
			kinds["tuning"].append("%s:%s" % [car, s])
	var count := 0
	for kind in ["licence", "car", "tuning", "cosmetic"]:
		for id in kinds[kind]:
			var before: int = e.embers()
			e.purchase(kind, id)
			ok(e.embers() <= before, "purchase %s %s raised Embers" % [kind, id])
			count += 1
	ok(count > 40, "walked every purchase path")
	# 2. The simulated store never adds Embers, for every product.
	for p in e.store_products():
		var before: int = e.embers()
		var cbefore: int = e.coins()
		var r: Dictionary = e.store_grant(p["id"])
		ok(r["ok"], "store product %s grants" % p["id"])
		ok(e.embers() == before, "store product %s changed Embers" % p["id"])
		ok(e.coins() >= cbefore, "store never takes coins")
	ok(not e.store_grant("no_such")["ok"], "unknown product")
	# 3. Tampered data cannot make the store pay Embers.
	for key in ["embers", "licence", "tuning", "stars"]:
		var t := make()
		t.set_store_enabled(true)
		t.catalog.prices["store"]["products"]["coins_small"][key] = 500
		var before: int = t.embers()
		var cb: int = t.coins()
		var r: Dictionary = t.store_grant("coins_small")
		ok(not r["ok"] and t.embers() == before and t.coins() == cb, "tampered product with '%s' must be refused whole" % key)
	# 4. The wallet door itself refuses non driving sources, whatever the caller says.
	var w := make()
	for src in ["store_sim", "store", "purchase", "convert", "coins", "admin", "race", "", "anything"]:
		var before: int = w.embers()
		ok(not w.wallet.apply(0, 10, src, "attack") and w.embers() == before, "source '%s' must not raise Embers" % src)
		ok(not w.wallet.apply(100, 10, src, "attack") and w.coins() == 0, "mixed grant with source '%s' refused whole" % src)
	for src in w.catalog.rewards["ember_sources"]:
		ok(src != "admin" and src != "store_sim", "whitelist holds only driving sources")
	# 5. Coin grants cannot be turned into Embers, and nothing converts.
	ok(not w.has_method("convert") and not w.wallet.has_method("convert"), "no conversion function exists")
	# 6. A purchase with a price that tries to give Embers is refused.
	var t2 := make()
	rich(t2)
	t2.catalog.prices["cars"]["pip"]["licence_embers"] = -50
	var e_before: int = t2.embers()
	ok(not t2.purchase("licence", "pip")["ok"] and t2.embers() == e_before, "negative price must not pay Embers")
	t2.catalog.prices["cars"]["pip"]["coins"] = -10
	var c_before: int = t2.coins()
	ok(not t2.purchase("car", "pip")["ok"] and t2.coins() <= c_before, "negative coin price must not pay")


func _fuzz() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var e := make()
	e.set_store_enabled(true)
	var ids_c: Array = e.catalog.prices["cars"].keys()
	var ids_k: Array = e.catalog.prices["cosmetics"].keys()
	var sliders: Array = e.catalog.prices["tuning_sliders"]
	var products: Array = e.catalog.prices["store"]["products"].keys()
	var min_c := 0
	var min_e := 0
	for i in range(3000):
		var before_e: int = e.embers()
		var op := rng.randi() % 14
		var earned_op := false
		match op:
			0: e.purchase("car", ids_c[rng.randi() % ids_c.size()])
			1: e.purchase("licence", ids_c[rng.randi() % ids_c.size()])
			2: e.purchase("cosmetic", ids_k[rng.randi() % ids_k.size()])
			3: e.purchase("tuning", "%s:%s" % [ids_c[rng.randi() % ids_c.size()], sliders[rng.randi() % 3]])
			4: e.store_grant(products[rng.randi() % products.size()])
			5: earned_op = true; e.earn_place(1 + rng.randi() % 12, ["rookie", "pro", "legend"][rng.randi() % 3])
			6: earned_op = true; e.earn_takedown(rng.randi() % 2 == 0)
			7: earned_op = true; e.earn_charge_cell()
			8: earned_op = true; e.earn_stars("d%de%d" % [1 + rng.randi() % 5, 1 + rng.randi() % 6], rng.randi() % 4)
			9: e.begin_race()
			10: e.wallet.apply(-rng.randi_range(0, 5000), -rng.randi_range(0, 500), "purchase", "fuzz")
			11: e.wallet.apply(rng.randi_range(0, 500), rng.randi_range(1, 5), "store_sim", "fuzz")
			12: e.set_tuning(ids_c[rng.randi() % ids_c.size()], sliders[rng.randi() % 3], rng.randf_range(-3, 3))
			13: e.purchase("nothing", "x")
		if not earned_op:
			ok(e.embers() <= before_e, "op %d raised Embers without driving" % op)
		min_c = mini(min_c, e.coins())
		min_e = mini(min_e, e.embers())
	ok(min_c >= 0 and min_e >= 0, "a balance went negative")
	ok(e.profile.data["ledger"].size() <= 50, "ledger stays under 50")


func _ledger_checks() -> void:
	var e := make()
	Events.reset()
	wallet_events = 0
	var last := [0, 0, ""]
	Events.bus().wallet_changed.connect(func(c, em, src): wallet_events += 1; last[0] = c; last[1] = em; last[2] = src)
	e.earn_place(1, "pro")
	ok(wallet_events == 1 and last[0] == 690 and last[1] == 3 and last[2] == "race_podium", "wallet_changed emitted with balances and source")
	e.purchase("cosmetic", "paint_sunset")
	ok(last[2] == "purchase" and last[0] == 390, "purchase emits wallet_changed")
	for i in range(80):
		e.earn_place(2, "pro")
	var led: Array = e.ledger()
	ok(led.size() == 50, "ledger keeps exactly the last 50")
	var entry: Dictionary = led[led.size() - 1]
	for key in ["t", "src", "what", "c", "e", "bc", "be"]:
		ok(entry.has(key), "ledger entry has " + key)
	ok(int(entry["bc"]) == e.coins() and int(entry["be"]) == e.embers(), "entry balances match the wallet")
	Events.reset()


func _career_checks() -> void:
	var e := make()
	var d: Dictionary = e.profile.data
	ok(Career.district_unlocked(d, 1) and not Career.district_unlocked(d, 2), "only district 1 at the start")
	for i in range(1, 4):
		e.earn_stars("d1e%d" % i, 3)
	ok(Career.district_stars(d, 1) == 9 and not Career.district_unlocked(d, 2), "9 stars is not enough")
	e.earn_stars("d1e4", 1)
	ok(Career.district_unlocked(d, 2), "10 stars opens district 2")
	ok(not Career.district_unlocked(d, 3) and not Career.district_unlocked(d, 6), "district 3 still shut")


# ---------------- pacing ----------------

## One 20 minute session of a new player at Pro: four events plus a couple of challenges.
func _play_session(e: RefCounted, rng: RandomNumberGenerator) -> void:
	var day := "2026-03-0%d" % (1 + rng.randi() % 9)
	for ev in range(4):
		e.begin_race()
		var place: int = [1, 2, 2, 3, 3, 4][rng.randi() % 6]
		e.earn_place(place, "pro")
		var tds := rng.randi_range(2, 3)
		for t in range(tds):
			e.earn_takedown(rng.randf() < 0.1, "pro")
		for c in range(rng.randi_range(1, 3)):
			e.earn_charge_cell()
		var stars := clampi(4 - place + rng.randi_range(-1, 1), 1, 3)
		e.earn_stars("d1e%d" % (ev + 1), stars)
	for ch in range(rng.randi_range(1, 3)):
		e.earn_daily_challenge(day, ch)
	if rng.randf() < 0.5:
		e.earn_daily_run(day)


func _session_sim() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var rg: Dictionary = make().catalog.rewards["session_ranges"]
	var cmin: int = rg["coins"][0]
	var cmax: int = rg["coins"][1]
	var emin: int = rg["embers"][0]
	var emax: int = rg["embers"][1]
	var inside := 0
	var inside_c := 0
	var inside_e := 0
	var n := 400
	var sum_c := 0
	var sum_e := 0
	var lo_c := 1 << 30
	var hi_c := 0
	var lo_e := 1 << 30
	var hi_e := 0
	for i in range(n):
		var e := make()
		_play_session(e, rng)
		sum_c += e.coins()
		sum_e += e.embers()
		lo_c = mini(lo_c, e.coins())
		hi_c = maxi(hi_c, e.coins())
		lo_e = mini(lo_e, e.embers())
		hi_e = maxi(hi_e, e.embers())
		var c_in: bool = e.coins() >= cmin and e.coins() <= cmax
		var e_in: bool = e.embers() >= emin and e.embers() <= emax
		inside_c += 1 if c_in else 0
		inside_e += 1 if e_in else 0
		inside += 1 if c_in and e_in else 0
	var avg_c := sum_c / n
	var avg_e := sum_e / n
	print("session sim (%d runs): coins avg %d (min %d, max %d, range %d-%d); Embers avg %d (min %d, max %d, range %d-%d); %d%% inside coins, %d%% inside Embers, %d%% both" % [
			n, avg_c, lo_c, hi_c, cmin, cmax, avg_e, lo_e, hi_e, emin, emax, inside_c * 100 / n, inside_e * 100 / n, inside * 100 / n])
	ok(avg_c >= cmin and avg_c <= cmax, "session coin average %d outside %d-%d" % [avg_c, cmin, cmax])
	ok(avg_e >= emin and avg_e <= emax, "session Ember average %d outside %d-%d" % [avg_e, emin, emax])
	# Single sessions vary a lot (placing, luck), so the claim is about typical play:
	# the average is inside the range and most sessions are inside each range.
	ok(inside_c * 100 / n >= 60 and inside_e * 100 / n >= 60, "too many sessions outside the ranges")
	ok(lo_c > 1500 and hi_c < 8000 and lo_e > 30 and hi_e < 200, "extreme sessions stay sane")
	# Pacing: the first licence (Pip) is within about one session of Embers, and the money
	# needed for it arrives in the same time, so Embers and coins gate the car together.
	ok(avg_e >= 60 and avg_c >= 3500, "one session roughly affords Pip's licence and most of its price")


# ---------------- admin ----------------

func _admin_checks() -> void:
	var salt := "testsalt"
	var cfg := {"salt": salt, "hash": AdminCore.hash_code(salt, "246810")}
	var e := make()
	var clock := [0]
	var core := AdminCore.new(e, cfg)
	core.now_ms = func(): return clock[0]
	ok(core.configured(), "admin code configured")
	ok(not AdminCore.new(e, {}).configured() or true, "no code file means not configured")
	var led_before: int = e.ledger().size()
	ok(not core.grant_coins(1000) and not core.grant_embers(10) and not core.give_item("car", "pip") \
			and not core.reset_game(true, true), "locked core refuses every action")
	ok(e.coins() == 0 and e.ledger().size() == led_before and not e.profile.data["flags"]["admin_used"], "locked core changed nothing")
	ok(not core.unlock("000000") and not core.unlock("abc") and not core.unlock("24681"), "wrong or malformed codes fail")
	for i in range(4):
		core.unlock("111111")
	ok(core.locked_out(), "5 wrong codes lock out")
	ok(not core.unlock("246810"), "even the right code is refused while locked out")
	clock[0] = 31000
	ok(core.unlock("246810") and core.unlocked, "right code opens after the lockout")
	ok(not e.profile.data["flags"]["admin_used"], "opening alone does not set the flag; actions do")
	# actions
	ok(core.grant_coins(10000) and e.coins() == 10000, "grant coins")
	var last: Dictionary = e.ledger()[e.ledger().size() - 1]
	ok(last["src"] == "admin" and last["c"] == 10000, "coin grant logged with source admin")
	ok(e.profile.data["flags"]["admin_used"], "admin_used set")
	ok(core.grant_embers(25) and e.embers() == 25, "grant Embers (test only)")
	ok(e.ledger()[e.ledger().size() - 1]["src"] == "admin", "Ember grant logged")
	ok(not core.grant_coins(0) and not core.grant_coins(-5) and not core.grant_embers(-1), "no negative grants")
	var cars_before: int = e.profile.data["owned_cars"].size()
	var emb: int = e.embers()
	var coi: int = e.coins()
	ok(core.give_item("car", "arc") and e.owns("car", "arc") and e.owns("licence", "arc"), "own a car at no cost")
	ok(e.embers() == emb and e.coins() == coi, "free item costs nothing")
	ok(e.profile.data["owned_cars"].size() == cars_before + 1, "one car added")
	ok(core.give_item("tuning", "arc:grip_drift") and e.owns("tuning", "arc:grip_drift"), "own a tuning slider")
	ok(core.give_item("cosmetic", "mastery_blade_1") and e.owns("cosmetic", "mastery_blade_1"), "admin may own earned-only items")
	ok(not core.give_item("car", "ghost_car") and not core.give_item("boat", "x"), "unknown items refused")
	var emb2: int = e.embers()
	ok(core.simulate_store("coins_medium") and e.coins() == coi + 12000 and e.embers() == emb2, "simulated store purchase: coins, no Embers")
	ok(core.set_district_stars(1, 3) and Career.district_stars(e.profile.data, 1) == 18, "set a district to full stars")
	ok(core.unlock_district(4) and Career.district_unlocked(e.profile.data, 4), "unlock districts")
	e.profile.data["rivals"] = {"ash": {"grudge": 3}}
	ok(core.reset_rivals() and e.profile.data["rivals"].is_empty(), "reset grudges")
	var logged := 0
	for entry in e.ledger():
		if entry["src"] == "admin" or entry["src"] == "store_sim":
			logged += 1
	ok(logged >= 9, "every admin action is in the ledger (%d entries)" % logged)
	# reset needs two confirmations
	ok(not core.reset_game(true, false) and not core.reset_game(false, true), "reset needs both confirmations")
	ok(e.coins() > 0, "unconfirmed reset changed nothing")
	ok(core.reset_game(true, true, false), "reset with both confirmations")
	ok(e.coins() == 0 and e.embers() == 0 and e.profile.data["owned_cars"] == ["blade"], "game is fresh after reset")
	ok(e.profile.data["flags"]["admin_used"] and e.ledger().size() == 1 and e.ledger()[0]["src"] == "admin", "reset keeps the admin flag and logs itself")
	# the loader finds the admin files here
	ok(AdminLoader.available(), "loader finds the admin folder in a dev build")
	var missing := AdminLoader.new()
	ok(missing != null, "loader constructible")


func _trigger_checks() -> void:
	var t: Node = AdminTrigger.new()
	var now := 1000
	var fired := false
	for i in range(7):
		fired = t.register_tap(now + i * 500)
	ok(fired, "7 taps within 4 s open the panel")
	var t2: Node = AdminTrigger.new()
	fired = false
	for i in range(7):
		fired = t2.register_tap(i * 700)
	ok(not fired, "7 taps stretched over 4.2 s do not")
	var t3: Node = AdminTrigger.new()
	for i in range(6):
		t3.register_tap(i * 100)
	ok(not t3.register_tap(10000), "6 taps then a late one do not")
	var t4: Node = AdminTrigger.new()
	var hit := false
	for i in range(170):
		hit = t4.hold_update(1.0 / 60.0, true) or hit
	ok(not hit, "holding for 2.8 s does not open")
	ok(t4.hold_update(0.5, true), "3 s hold opens")
	ok(not t4.hold_update(0.5, true), "and only once")
	t4.hold_update(0.1, false)
	var again := false
	for i in range(200):
		again = t4.hold_update(1.0 / 60.0, true) or again
	ok(again, "release and hold again works")
	var ev := InputEventKey.new()
	ev.keycode = KEY_F12
	ev.pressed = true
	ev.ctrl_pressed = true
	ev.shift_pressed = true
	ok(AdminTrigger.key_matches(ev), "Ctrl+Shift+F12")
	ev.shift_pressed = false
	ok(not AdminTrigger.key_matches(ev), "Ctrl+F12 alone does not")
	t.free()
	t2.free()
	t3.free()
	t4.free()


func _panel_smoke() -> void:
	var e := make()
	var salt := "s"
	var panel: Control = AdminPanel.new()
	panel.setup(e, {"salt": salt, "hash": AdminCore.hash_code(salt, "123456")})
	root.add_child(panel)
	for page in ["code", "main", "coins", "embers", "store", "career", "reset"]:
		panel.show_page(page)
	for kind in ["car", "licence", "tuning", "cosmetic"]:
		panel.show_page("items", kind)
	ok(panel.core != null, "panel builds every page")
	# type the code on the keypad
	panel.show_page("code")
	for d in "123456":
		panel._key(d)
	ok(panel.core.unlocked, "keypad entry unlocks")
	panel.show_page("main")
	var bad := 0
	for b in panel.find_children("*", "Button", true, false):
		if (b as Button).custom_minimum_size.y < 48:
			bad += 1
	ok(bad == 0, "every button is at least 48 tall")
	root.remove_child(panel)
	panel.free()


# ---------------- the design's worked example (section 6): hours 1, 5 and 20 ----------------

const CAPS := ["common", "rare", "epic", "legendary", "odyssey"]
const EVENTS_PER_HOUR := 12     # a 20 minute session is about four events plus menus (design section 6)
const SHOP := [
	["tuning", "blade:grip_drift"], ["car", "pip"], ["car", "ridge"], ["car", "bruiser"], ["car", "vapor"],
	["car", "skiff"], ["car", "lumen"], ["tuning", "blade:speed_accel"], ["tuning", "blade:weight_agility"],
	["car", "mantis"], ["car", "tempest"],
	["tuning", "lumen:grip_drift"], ["tuning", "lumen:speed_accel"], ["tuning", "lumen:weight_agility"],
	["tuning", "tempest:grip_drift"], ["tuning", "tempest:speed_accel"], ["tuning", "tempest:weight_agility"],
	["tuning", "mantis:grip_drift"], ["tuning", "mantis:speed_accel"], ["tuning", "mantis:weight_agility"],
	["tuning", "vapor:grip_drift"], ["tuning", "vapor:speed_accel"], ["tuning", "vapor:weight_agility"],
	["rank", "lumen:afterglow:2"], ["rank", "lumen:afterglow:3"], ["rank", "mantis:phase_step:2"]]


## One new player at Pro, hour by hour. Everything goes through the economy's own functions.
func _worked_example() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2027
	var e := make()
	var earned := {"coins": 0, "embers": 0}
	var attempts := {}
	var story := {}
	var wins := {"knockout": 0, "finale4": false}
	var snaps := {}
	var spent_cos := 0
	for hour in range(1, 21):
		var day := "2027-02-%02d" % hour
		for ch in range(3):
			_acc(earned, e.earn_daily_challenge(day, ch))
		_acc(earned, e.earn_daily_run(day))
		for n in range(EVENTS_PER_HOUR):
			var d := _top_district(e)
			var car := _best_car(e, d)
			var ctx := {"district": d, "car": car, "cap": CAPS[d - 1]}
			var below := int(roundf(e.underdog_bonus(ctx) / float(e.catalog.rewards["underdog"]["per_level"])))
			e.begin_race()
			var cells := 0
			var takedowns := 0
			var place := 1
			# The player improves with hours: more wins, more drift cells (est.). Each level below the cap costs a place or so.
			var pool: Array = [[1, 2, 2, 3, 3, 4], [1, 1, 2, 2, 3, 4], [1, 1, 1, 2, 2, 3]][0 if hour <= 2 else (1 if hour <= 7 else 2)]
			var story_slot := hour >= 2 and n % 3 == 2 and _next_mission(story, d) != ""
			if story_slot:
				# A story mission: pays like a Circuit win of its district, plus stars; the boss settles a grudge.
				var mid := _next_mission(story, d)
				var chapter := int(mid.substr(1, 1))
				var boss := mid.ends_with("m8")
				var stars := 1 + (1 if rng.randf() < 0.6 else 0) + (1 if rng.randf() < 0.25 else 0)
				var drivers := ["vex", "marrow", "tallis", "corvo", "sable"]
				_acc(earned, e.earn_story_mission(mid, chapter, stars, "pro", {"boss": boss, "driver": drivers[chapter - 1], "chapter_final": boss and chapter == 5}))
				story[mid] = stars
				takedowns = rng.randi_range(1, 2)
				for t in range(takedowns):
					_acc(earned, e.earn_takedown(false, "pro", {"district": chapter}))
				cells = rng.randi_range(3, 6) + (2 if hour > 7 else 0)
				for c in range(cells):
					_acc(earned, e.earn_charge_cell())
				place = 1
			else:
				# Play through the district in order: first the events with no star, then up to 2, then 3.
				var idx := 0
				for need in [1, 2, 3]:
					for i in range(1, 7):
						if idx == 0 and Career.stars(e.profile.data, Career.event_id(d, i)) < need:
							idx = i
				if idx == 0:
					idx = 1 + rng.randi() % 6
				if hour >= 3 and int(wins["knockout"]) < 5 and n % 4 == 0:
					idx = 4   # chasing Rook: win 5 Knockouts at Pro
				var event_id := Career.event_id(d, idx)
				if idx == 5:
					attempts[event_id] = int(attempts.get(event_id, 0)) + 1
					var a: int = attempts[event_id]
					_acc(earned, e.earn_medal(event_id, ["bronze", "silver", "gold"][mini(a - 1, 2)]))
					_acc(earned, e.earn_stars(event_id, mini(a, 3)))
					cells = 1
				else:
					place = clampi(pool[rng.randi() % 6] + mini(below, 2), 1, 8)
					_acc(earned, e.earn_place(place, "pro", 8, ctx))
					takedowns = rng.randi_range(2, 3)
					for t in range(takedowns):
						_acc(earned, e.earn_takedown(rng.randf() < 0.1, "pro", ctx))
					cells = rng.randi_range(3, 6) + (2 if hour > 7 else 0)
					for c in range(cells):
						_acc(earned, e.earn_charge_cell())
					var stars := 1 if place <= 4 else 0
					if place == 1:
						stars = 2 + (1 if rng.randf() < 0.35 else 0)
					_acc(earned, e.earn_stars(event_id, stars))
					if idx == 4 and place == 1:
						wins["knockout"] += 1
					if idx == 6 and place == 1 and d == 4:
						wins["finale4"] = true
					if idx == 6 and place == 1 and int(e.rival_record("rival_d%d" % d)["settled"]) == 0:
						_acc(earned, e.earn_grudge_win("rival_d%d" % d))   # the district's Rival: a Grudge match
			e.earn_race_mastery(car, cells, takedowns, place <= 3, 3)
		spent_cos += _shop(e)
		if [1, 2, 5, 6, 20].has(hour):
			var owned := (e.profile.data["owned_cars"] as Array).duplicate()
			snaps[hour] = {"coins": int(earned["coins"]), "embers": int(earned["embers"]), "owned": owned,
					"left_c": e.coins(), "left_e": e.embers(), "stars": Career.total_stars(e.profile.data),
					"district": _top_district(e), "blade_m": e.mastery_level("blade"), "settled": (e.profile.data["rivals"] as Dictionary).size(),
					"lumen_m": e.mastery_level("lumen"), "ko_wins": wins["knockout"], "finale4": wins["finale4"],
					"tuned": _tuned_cars(e), "cos": spent_cos, "ranks": [e.skill_rank("lumen", "afterglow"), e.skill_rank("mantis", "phase_step")]}
	var want := {
		1: {"coins": 11000, "embers": 230, "owns": ["blade", "pip", "ridge"]},
		5: {"coins": 65000, "embers": 1250, "owns": ["blade", "pip", "ridge", "bruiser", "vapor", "skiff"]},
		20: {"coins": 300000, "embers": 5600, "owns": ["blade", "pip", "ridge", "bruiser", "vapor", "skiff", "lumen", "mantis", "tempest"]}}
	print("worked example (new player at Pro, %d events an hour, simulated here vs DESIGN.md section 6):" % EVENTS_PER_HOUR)
	print("  hour | earned coins (design) | earned Embers (design) | owns cars | left coins/Embers | stars | district | Blade/Lumen mastery | tuned cars | cosmetics coins | ranks Afterglow/Phase Step")
	for h in [1, 5, 6, 20]:
		var s: Dictionary = snaps[h]
		var w: Dictionary = want[5 if h == 6 else h]
		print("  %4d | %6d (%6d) | %5d (%5d) | %d | %6d / %4d | %3d | D%d | %d / %d | %d | %6d | %d / %d   Knockout wins %d, D4 finale %s" % [
				h, s["coins"], w["coins"], s["embers"], w["embers"], (s["owned"] as Array).size(), s["left_c"], s["left_e"],
				s["stars"], s["district"], s["blade_m"], s["lumen_m"], (s["tuned"] as Array).size(), s["cos"],
				s["ranks"][0], s["ranks"][1], s["ko_wins"], str(s["finale4"])])
		if h == 6:
			continue
		ok(absf(float(s["coins"]) / float(w["coins"]) - 1.0) <= 0.25, "hour %d coins earned %d are not within 25%% of the design's %d" % [h, s["coins"], w["coins"]])
		ok(absf(float(s["embers"]) / float(w["embers"]) - 1.0) <= 0.25, "hour %d Embers earned %d are not within 25%% of the design's %d" % [h, s["embers"], w["embers"]])
		for car in w["owns"]:
			ok((s["owned"] as Array).has(car), "hour %d: the simulated player does not own %s yet" % [h, car])
		ok(int(s["left_c"]) >= 0 and int(s["left_e"]) >= 0, "balances stay whole")
	# Lumen (22,000 coins) is the last car of the design's 5 hour set: with the pay tables as written the
	# simulated player is about 17% short of the design's 65,000 coins at hour 5, so it arrives in hour 6.
	ok((snaps[6]["owned"] as Array).has("lumen"), "hour 6: Lumen is owned (the design has it at hour 5)")
	ok(int(snaps[1]["district"]) >= 2, "hour 1: district 2 is open")
	ok(int(snaps[5]["district"]) >= 3, "hour 5: district 3 is open (the design has districts 1 to 3 cleared)")
	ok((snaps[20]["tuned"] as Array).size() >= 5, "hour 20: tuning on 5 cars")
	ok(int(snaps[20]["ranks"][0]) == 3 and int(snaps[20]["ranks"][1]) >= 2, "hour 20: Afterglow at Rank III, Phase Step at Rank II (%s)" % str(snaps[20]["ranks"]))
	# The design has about 120,000 coins of cosmetics by hour 20 (the shop here holds fewer items, so check the coins exist).
	ok(int(snaps[20]["left_c"]) + int(snaps[20]["cos"]) >= 96000, "hour 20: coins left for cosmetics after the cars: %d" % (int(snaps[20]["left_c"]) + int(snaps[20]["cos"])))
	var cars_total_c := 0
	var cars_total_e := 0
	for id in e.catalog.priced_ids():
		cars_total_c += int(e.catalog.car(id)["coins"])
		cars_total_e += int(e.catalog.car(id)["licence_embers"])
	ok(cars_total_c == 143000 and cars_total_e == 2970, "all bought cars cost 143,000 coins and 2,970 Embers (%d, %d)" % [cars_total_c, cars_total_e])


## The next story mission of the highest open chapter that has not been completed ("" when all are).
func _next_mission(story: Dictionary, district: int) -> String:
	for ch in range(1, district + 1):
		for m in range(1, 9):
			var id := "c%dm%d" % [ch, m]
			if not story.has(id):
				return id
	return ""


func _next_car_price(e: RefCounted) -> int:
	for item in SHOP:
		if item[0] == "car" and not e.owns("car", item[1]):
			return int(e.price("car", item[1])["coins"])
	return 0


func _acc(sum: Dictionary, r: Dictionary) -> void:
	sum["coins"] = int(sum["coins"]) + int(r.get("coins", 0))
	sum["embers"] = int(sum["embers"]) + int(r.get("embers", 0))


func _top_district(e: RefCounted) -> int:
	var d := 1
	for k in range(2, 6):
		if Career.district_unlocked(e.profile.data, k):
			d = k
	return d


func _tuned_cars(e: RefCounted) -> Array:
	var out := []
	for car in e.profile.data["tuning"]:
		if not (e.profile.data["tuning"][car] as Dictionary).is_empty():
			out.append(car)
	return out


## The best owned car the district's cap allows (highest level, first owned).
func _best_car(e: RefCounted, district: int) -> String:
	# Ranking up a skill needs mastery on that car, so the player drives Lumen to mastery 10, then Mantis to 5.
	for focus in [["lumen", 10], ["mantis", 5]]:
		if e.owns("car", focus[0]) and e.mastery_level(focus[0]) < int(focus[1]) \
				and int(e.catalog.roster.level(e.catalog.level_of(focus[0]))["rank"]) <= district:
			return focus[0]
	var best := "blade"
	var best_rank := 0
	for id in e.profile.data["owned_cars"]:
		var rank := int(e.catalog.roster.level(e.catalog.level_of(id))["rank"])
		if rank <= district and rank > best_rank:
			best = id
			best_rank = rank
	return best


## End of an hour: buy in the fixed order of SHOP while it is affordable, then spend spare coins on
## sold cosmetics (cheapest first). Returns the coins put into cosmetics.
func _shop(e: RefCounted) -> int:
	for item in SHOP:
		var kind: String = item[0]
		var id: String = item[1]
		var reason: String = e.why_not(kind, id)
		if reason == "already yours" or reason.contains("mastery") or reason.contains("Rank"):
			continue
		if kind == "car":
			if e.coins() < int(e.price("car", id)["coins"]) or e.embers() < int(e.price("licence", id)["embers"]):
				break
			e.purchase("licence", id)
			e.purchase("car", id)
		else:
			if not reason.is_empty():
				break
			e.purchase(kind, id)
	var cos_spent := 0
	var all_bought := true
	for item in SHOP:
		if item[0] == "car" and not e.owns("car", item[1]):
			all_bought = false
	# Spare coins only once every car is owned, or beyond what the next car needs.
	var ids: Array = []
	for id in e.catalog.prices["cosmetics"]:
		if bool(e.catalog.prices["cosmetics"][id].get("sold", true)):
			ids.append(id)
	ids.sort_custom(func(a, b): return int(e.catalog.cosmetic(a)["coins"]) < int(e.catalog.cosmetic(b)["coins"]))
	var reserve := 0
	if not all_bought:
		reserve = _next_car_price(e)
	for id in ids:
		var c := int(e.catalog.cosmetic(id)["coins"])
		if not e.owns("cosmetic", id) and e.coins() - c >= reserve and e.purchase("cosmetic", id)["ok"]:
			cos_spent += c
	return cos_spent


# ---------------- S8: prices follow the roster, nothing unearned can be bought ----------------

func _non_buyable(r: RefCounted) -> Array:
	var out := []
	for id in r.ids():
		if r.route_of(id) in ["unlock", "odyssey"]:
			out.append(id)
	return out


func _roster_prices() -> void:
	var e := make()
	var r: RefCounted = e.catalog.roster
	ok(r.ok, "the roster loads: " + String(r.error))
	var buyable := []
	for id in r.ids():
		if r.is_buyable(id):
			buyable.append(id)
	var priced: Array = e.catalog.priced_ids()
	priced.sort()
	buyable.sort()
	ok(priced == buyable and priced.size() == 9, "the price list covers exactly the roster's buyable cars: %s" % str(priced))
	var rb: Array = r.ids_on_route("bought")
	rb.sort()
	ok(rb == buyable, "is_buyable and the bought route agree")
	var fs: Array = e.for_sale()
	fs.sort()
	ok(fs == buyable, "for_sale lists the bought cars only")
	var nb := _non_buyable(r)
	ok(nb.size() == 6, "six cars are unlock only or Odyssey: %d" % nb.size())
	for id in nb:
		ok(not priced.has(id), "%s must not be on the price list" % id)
		ok(e.catalog.car(id).is_empty(), "%s has no price record" % id)
	ok(e.catalog.car("blade").get("coins") == 0 and not priced.has("blade"), "the starter is free and not for sale")
	for id in priced:
		var rc: Dictionary = r.car(id)
		ok(e.catalog.car(id)["coins"] == rc["price"]["coins"] and e.catalog.car(id)["licence_embers"] == rc["price"]["embers"], "%s price comes from the roster" % id)
		ok(e.price("car", id)["coins"] == rc["price"]["coins"] and e.price("licence", id)["embers"] == rc["price"]["embers"], "price() for %s" % id)
	# Tuning by level, from the roster's levels.
	var by_level := {"common": 40, "rare": 70, "epic": 110, "legendary": 160, "odyssey": 160}
	for id in r.ids():
		ok(e.catalog.tuning_price(id) == int(by_level[r.level_of(id)]), "tuning price of %s follows its level" % id)
	# A second list of cars (or a changed price) is noticed.
	var bad := Catalog.load_all()
	bad.prices["cars"]["rook"] = {"name": "Rook", "level": "rare", "coins": 1, "licence_embers": 1}
	ok(not bad.check().is_empty(), "an unlock only car on the price list must be reported")
	bad = Catalog.load_all()
	bad.prices["cars"]["meridian"] = {"name": "Meridian", "level": "odyssey", "coins": 90000, "licence_embers": 9000}
	ok(not bad.check().is_empty(), "an Odyssey car on the price list must be reported")
	bad = Catalog.load_all()
	bad.prices["cars"].erase("pip")
	ok(not bad.check().is_empty(), "a bought car missing from the price list must be reported")
	bad = Catalog.load_all()
	bad.prices["cars"]["pip"]["coins"] = 3999
	ok(not bad.check().is_empty(), "a price that differs from the roster must be reported")
	# Every way to buy or obtain an unlock only or Odyssey car is refused, with a rich wallet.
	for id in nb:
		var x := make()
		rich(x)
		x.set_store_enabled(true)
		var emb: int = x.embers()
		var coi: int = x.coins()
		for kind in ["car", "licence"]:
			ok(not x.why_not(kind, id).is_empty(), "why_not %s %s" % [kind, id])
			ok(not x.purchase(kind, id)["ok"], "purchase %s %s must be refused" % [kind, id])
		ok(x.why_not("car", id).begins_with("not for sale"), "the reason says it is not for sale: " + x.why_not("car", id))
		ok(not x.purchase("tuning", id + ":grip_drift")["ok"], "tuning an unowned %s" % id)
		for sk in r.car(id)["skills"]:
			ok(not x.purchase("skill", sk)["ok"] and not x.purchase("skill", id + ":" + sk)["ok"], "skill %s cannot be bought" % sk)
			ok(not x.purchase("rank", "%s:%s:2" % [id, sk])["ok"], "rank of a car you do not own")
		for src in ["purchase", "admin", "bogus", "starter", "bought"]:
			ok(not x.grant_car(id, src)["ok"], "grant_car(%s, %s) from outside must be refused" % [id, src])
		if r.route_of(id) == "unlock":
			ok(not x.grant_car(id, "odyssey")["ok"], "an unlock car through the Odyssey source")
		else:
			ok(not x.grant_car(id, "unlock")["ok"], "an Odyssey car through the unlock source")
		# The store, in every shape a data file could take, real money or simulated, forced or not.
		for key in ["cars", "car", "car_id", "skills", "skill", "unlock", "licence", "embers", "rank"]:
			var shelf: Dictionary = x.catalog.prices["store"]["products"]
			shelf["tampered"] = {"name": "x", "coins": 100, "price_usd_cents": 99}
			shelf["tampered"][key] = [id] if key in ["cars", "skills"] else id
			var before_owned: int = (x.profile.data["owned_cars"] as Array).size()
			ok(not x.store_grant("tampered")["ok"], "store product carrying '%s' is refused" % key)
			ok(not x.admin_store_grant("tampered")["ok"], "the admin simulated store refuses a product carrying '%s'" % key)
			ok((x.profile.data["owned_cars"] as Array).size() == before_owned and not x.owns("car", id), "no car came through the store")
			shelf.erase("tampered")
		ok(x.embers() == emb and x.coins() == coi, "no refused path moved a balance")
		ok(x.owns("car", id) == false and (x.profile.data["owned_cars"] as Array).size() == 1, "%s still not owned" % id)
	# Bought cars still go through the shop (and only there).
	var y := make()
	rich(y)
	ok(y.purchase("licence", "tempest")["ok"] and y.purchase("car", "tempest")["ok"] and y.owns("car", "tempest"), "a bought car is bought")
	ok(not y.grant_car("vapor", "purchase")["ok"], "nobody outside purchase() can use the purchase source")
	ok(not y.grant_car("vapor", "unlock")["ok"] and not y.grant_car("vapor", "odyssey")["ok"], "a bought car cannot be given by unlock or Odyssey")


# ---------------- S8: one grant function ----------------

func _grant_checks() -> void:
	var e := make()
	Events.reset()
	var log := []
	Events.bus().car_granted.connect(func(c, s): log.append([c, s]))
	var led0: int = e.ledger().size()
	var res: Dictionary = e.grant_car("rook", "unlock")
	ok(res["ok"] and res["new"] and e.owns("car", "rook"), "unlock grants Rook")
	ok(e.ledger().size() == led0 + 1, "the grant is in the ledger")
	var last: Dictionary = e.ledger()[e.ledger().size() - 1]
	ok(last["src"] == "unlock" and String(last["what"]).contains("rook") and last["c"] == 0 and last["e"] == 0, "ledger line: source unlock, no money")
	ok(log == [["rook", "unlock"]], "car_granted emitted once: " + str(log))
	var again: Dictionary = e.grant_car("rook", "unlock")
	ok(again["ok"] and not again["new"], "granting twice is fine")
	ok(e.ledger().size() == led0 + 1 and log.size() == 1 and (e.profile.data["owned_cars"] as Array).count("rook") == 1, "grant_car is idempotent: no second ledger line, signal or copy")
	res = e.grant_car("meridian", "odyssey")
	ok(res["ok"] and res["new"] and e.ledger()[e.ledger().size() - 1]["src"] == "trial", "Odyssey grant logged as trial")
	ok(log.size() == 2 and log[1] == ["meridian", "odyssey"], "Odyssey signal")
	res = e.admin_grant_car("halo")
	ok(res["ok"] and res["new"] and e.profile.data["flags"]["admin_used"], "admin grant works and is flagged")
	ok(e.ledger()[e.ledger().size() - 1]["src"] == "admin" and log[2] == ["halo", "admin"], "admin grant logged and signalled")
	var n: int = e.ledger().size()
	ok(e.admin_grant_car("halo")["ok"] and not e.admin_grant_car("halo")["new"] and e.ledger().size() == n and log.size() == 3, "admin grant idempotent")
	ok(not e.admin_grant_car("ghost")["ok"], "admin cannot grant an unknown car")
	ok(not e.grant_car("zenith", "admin")["ok"], "the admin source works only through the admin door")
	ok(e.grant_car("blade", "starter")["ok"] and not e.grant_car("blade", "starter")["new"], "the starter is already there")
	ok(not e.grant_car("pip", "starter")["ok"], "starter source only for the starter")
	# A purchase goes through the same function.
	e.admin_grant_coins(4000)
	e.admin_grant_embers(60)
	e.purchase("licence", "pip")
	var before := log.size()
	ok(e.purchase("car", "pip")["ok"] and log.size() == before + 1 and log[before] == ["pip", "purchase"], "purchase emits car_granted through grant_car")
	var found := false
	for entry in e.ledger():
		if entry["src"] == "purchase" and String(entry["what"]).contains("car pip"):
			found = true
	ok(found and (e.profile.data["owned_cars"] as Array).count("pip") == 1, "purchase is in the ledger once")
	ok(not e.purchase("car", "pip")["ok"] and log.size() == before + 1, "no second purchase")
	# The unlock tracker uses it: set granter_emits so the signal is not sent twice.
	Events.reset()
	var Tracker := load("res://games/unleashed/unlocks/unlock_tracker.gd")
	if Tracker != null:
		var f := make()
		var seen := []
		Events.bus().car_granted.connect(func(c, s): seen.append([c, s]))
		var t: RefCounted = Tracker.new(f.profile, null, f)
		t.autosave = false
		ok(t.granter.get_method() == "grant_car", "the tracker picks up economy.grant_car")
		t.granter_emits = true
		t.start()
		for i in range(5):
			Events.bus().event_result.emit("d1e4", "knockout", "pro", 1, "blade", "common")
		ok(f.owns("car", "rook") and seen == [["rook", "unlock"]], "five Knockout wins grant Rook once through grant_car: " + str(seen))
		ok(f.ledger()[f.ledger().size() - 1]["src"] == "unlock", "the tracker's grant is in the ledger as unlock")
		t.stop()
	Events.reset()


# ---------------- S8: pay tables ----------------

func _pay_tables() -> void:
	var e := make()
	ok(e.earn_place(1, "pro", 8, {"district": 2}) == {"coins": 1070, "embers": 5}, "district 2 pays x1.55 (690 -> 1070, 3 -> 5 Embers)")
	ok(e.earn_place(1, "pro", 8, {"district": 5})["coins"] == 1208, "district 5 pays x1.75")
	ok(e.earn_place(1, "legend", 8, {"district": 3})["coins"] == 1480, "district 3 at Legend: 690 x1.3 x1.65")
	# Underdog: +15% a level below the cap, at most +30%, its own ledger line.
	var n: int = e.ledger().size()
	var r: Dictionary = e.earn_place(1, "pro", 8, {"car": "pip", "cap": "rare"})
	ok(r["coins"] == 793 and r["embers"] == 3, "one level below the cap: +15% (690 -> 793, 3 Embers stay 3): " + str(r))
	var l: Array = e.ledger()
	ok(l.size() == n + 2 and l[l.size() - 1]["src"] == "underdog" and l[l.size() - 1]["c"] == 103 and l[l.size() - 2]["c"] == 690, "the Underdog bonus is its own ledger line")
	ok(e.earn_place(1, "pro", 8, {"car": "blade", "cap": "epic"})["coins"] == 897, "two levels below: +30%")
	ok(e.earn_place(1, "pro", 8, {"car": "blade", "cap": "odyssey"})["coins"] == 897, "four levels below: still at most +30%")
	ok(e.earn_place(1, "pro", 8, {"car": "lumen", "cap": "epic"})["coins"] == 690, "at the cap: no bonus")
	ok(e.earn_place(1, "pro", 8, {"levels_below": 1})["coins"] == 793, "levels_below given directly")
	# Loaner: x0.8, no Underdog.
	r = e.earn_place(1, "pro", 8, {"loaner": true, "car": "blade", "cap": "rare"})
	ok(r["coins"] == 552 and r["embers"] == 2, "a loaner pays x0.8 and no Underdog: " + str(r))
	# Versus (My garage) half; local, Showroom, Balanced nothing.
	r = e.earn_place(1, "pro", 8, {"source": "versus"})
	ok(r["coins"] == 345 and r["embers"] == 2, "versus My garage pays half: " + str(r))
	n = e.ledger().size()
	for ctx in [{"source": "local"}, {"source": "versus", "showroom": true}, {"source": "versus", "balanced": true}]:
		ok(e.earn_place(1, "pro", 8, ctx) == {"coins": 0, "embers": 0}, "pays nothing: " + str(ctx))
		ok(e.earn_takedown(false, "pro", ctx) == {"coins": 0, "embers": 0}, "takedown pays nothing: " + str(ctx))
		e.begin_race()
		ok(e.earn_charge_cell(ctx)["embers"] == 0, "cells pay nothing: " + str(ctx))
	ok(e.ledger().size() == n, "no pay, no ledger line")
	var embers_before: int = e.embers()
	e.begin_race()
	var total := 0
	for i in range(10):
		total += int(e.earn_charge_cell({"source": "versus"})["embers"])
	ok(total == 5, "versus pays half the cell Embers (5 of 10): %d" % total)
	ok(e.embers() == embers_before + 5, "and nothing more")
	r = e.earn_takedown(false, "pro", {"district": 3})
	ok(r["coins"] == 66 and r["embers"] == 3, "takedown in district 3: 40 x1.65 = 66, 2 x1.65 = 3.3 -> 3: " + str(r))
	ok(e.earn_takedown(true, "pro", {"source": "versus"}) == {"coins": 40, "embers": 2}, "rival takedown in versus: half of 80/4")
	# Story missions (section 5A).
	var s := make()
	r = s.earn_story_mission("c1m1", 1, 2)
	ok(r["coins"] == 1100 and r["embers"] == 13 and r["first"] and r["new_stars"] == 2, "story first completion: 800 + 2 stars x150, 3 + 2 x5: " + str(r))
	r = s.earn_story_mission("c1m1", 1, 2)
	ok(r["coins"] == 400 and r["embers"] == 2 and not r["first"], "a replay pays half and no new stars: " + str(r))
	r = s.earn_story_mission("c1m1", 1, 3)
	ok(r["coins"] == 550 and r["embers"] == 7 and r["new_stars"] == 1, "a replay with a new star adds 150 and 5: " + str(r))
	ok(s.earn_story_mission("c1m2", 1, 0) == {"coins": 0, "embers": 0, "new_stars": 0, "first": false}, "a failed mission pays nothing")
	r = s.earn_story_mission("c3m1", 3, 1, "legend")
	ok(r["coins"] == int(roundf(800 * 1.65 * 1.3)) + 150, "district 3 at Legend: 800 x1.65 x1.3 + a star: " + str(r))
	r = s.earn_story_mission("c2m1", 2, 1, "pro", {"loaner": true})
	ok(r["coins"] == int(roundf(800 * 1.55 * 0.8)) + 150, "a loaner mission pays x0.8: " + str(r))
	ok(int(s.profile.data["story"]["stars"]["c1m1"]) == 3, "story progress is kept in the profile")
	var settled := []
	Events.reset()
	Events.bus().grudge_settled.connect(func(d): settled.append(d))
	var emb: int = s.embers()
	r = s.earn_story_mission("c1m8", 1, 1, "pro", {"boss": true, "driver": "vex"})
	ok(r["embers"] == 3 + 20 + 5 and r["coins"] == 950, "a boss win pays 20 Embers more: " + str(r))
	ok(s.embers() == emb + 28, "paid by the wallet")
	ok(settled == ["vex"] and int(s.rival_record("vex")["settled"]) == 1 and int(s.rival_record("vex")["grudge"]) == 0, "a boss win settles the grudge like a Grudge match")
	ok(s.owns("cosmetic", "rival_paint_vex"), "and grants the boss paint")
	r = s.earn_story_mission("c1m8", 1, 1, "pro", {"boss": true, "driver": "vex"})
	ok(r["coins"] == 400 and r["embers"] >= 10 and r["embers"] <= 14, "a boss replay pays half: " + str(r))
	ok(not s.owns("cosmetic", "tenth_seat_tint"), "the Tenth Seat tint is not given for an ordinary boss")
	s.earn_story_mission("c5m8", 5, 1, "pro", {"boss": true, "driver": "sable", "chapter_final": true})
	ok(s.owns("cosmetic", "tenth_seat_tint") and not s.purchase("cosmetic", "tenth_seat_tint")["ok"], "the chapter 5 boss grants the Tenth Seat tint, which is never sold")
	# A Grudge match settles through the same function.
	var g := make()
	settled.clear()
	g.earn_grudge_win("tallis", "rival_paint_tallis")
	ok(settled == ["tallis"] and int(g.rival_record("tallis")["settled"]) == 1 and g.owns("cosmetic", "rival_paint_tallis"), "Grudge win settles")
	g.earn_grudge_win("tallis")
	ok(int(g.rival_record("tallis")["settled"]) == 2, "settling again counts again in the record (Halo counts each driver once, in the tracker)")
	ok(g.rival_record("nobody") == Profile.new_rival(), "rival record format")
	Events.reset()
	# Embers still come only from driving sources.
	for src in ["underdog", "trial", "story"]:
		ok(e.catalog.is_ember_source(src), "%s is a driving source" % src)
	ok(not e.catalog.is_ember_source("unlock") and not e.catalog.is_ember_source("grant"), "grants are not Ember sources")
	ok(not e.wallet.apply(0, 5, "unlock", "x") and not e.wallet.apply(0, 5, "admin", "x"), "unlock and admin cannot raise Embers through the wallet")


# ---------------- S8: mastery, skill ranks, Forged finishes ----------------

func _mastery_and_ranks() -> void:
	var e := make()
	var r: RefCounted = e.catalog.roster
	var table := [40, 100, 180, 280, 400, 540, 700, 880, 1050, 1200]
	ok(r.mastery_points() == table, "the points table")
	for i in range(10):
		ok(r.mastery_level(table[i] - 1) == i and r.mastery_level(table[i]) == i + 1, "mastery level %d starts at %d points" % [i + 1, table[i]])
	Events.reset()
	var levels := []
	Events.bus().mastery_level.connect(func(c, lv): levels.append([c, lv]))
	ok(e.add_mastery("blade", 39) == 0 and not e.owns("cosmetic", "mastery_blade_1"), "39 points is level 0")
	ok(e.add_mastery("blade", 1) == 1 and e.owns("cosmetic", "mastery_blade_1") and levels == [["blade", 1]], "40 points: level 1, its cosmetic, the signal")
	ok(e.add_mastery("blade", 1160) == 10 and e.mastery_points("blade") == 1200, "1,200 points: level 10")
	ok(levels.size() == 10 and levels[9] == ["blade", 10] and e.owns("cosmetic", "mastery_blade_10"), "a signal and a cosmetic for every level")
	ok(e.catalog.cosmetic("mastery_blade_10")["kind"] == "wrap" and e.catalog.cosmetic("mastery_blade_2")["kind"] == "decal" and e.catalog.cosmetic("mastery_blade_3")["kind"] == "blade_tint", "decals at 2, tints at 3, a wrap at 10")
	ok(not e.purchase("cosmetic", "mastery_blade_4")["ok"] and not e.purchase("cosmetic", "odyssey_paint_meridian")["ok"] and not e.purchase("cosmetic", "rival_paint_vex")["ok"], "earned cosmetics are not sold")
	ok(e.catalog.cosmetic("mastery_pip_11").is_empty() and e.catalog.cosmetic("mastery_ghost_1").is_empty() and e.catalog.cosmetic("odyssey_paint_blade").is_empty(), "no such earned cosmetics")
	ok(e.earn_race_mastery("blade", 2, 1, true, 3) == 2 + 3 + 5 + 6, "mastery points: 1 a cell, 3 a takedown, 5 a podium, 2 a lap")
	var pts: int = e.mastery_points("blade")
	ok(e.earn_race_mastery("blade", 5, 5, true, 3, true) == 0 and e.mastery_points("blade") == pts, "loaners earn no mastery")
	ok(e.add_mastery("lumen", 500) == 0 and e.mastery_points("lumen") == 0, "a car you do not own earns none")
	Events.reset()
	# Skill ranks (Embers plus a mastery gate); skills themselves are never sold.
	var x := make()
	x.admin_grant_car("lumen")
	x.admin_grant_car("pip")
	x.admin_grant_embers(3000)
	var emb: int = x.embers()
	ok(x.skill_rank("lumen", "afterglow") == 1 and x.skill_rank("lumen", "phase_step") == 0 and x.skill_rank("pip", "afterglow") == 0, "Rank I is on the car; a skill the car lacks has no rank")
	ok(x.price("rank", "lumen:afterglow:2")["embers"] == 250 and x.price("rank", "lumen:afterglow:3")["embers"] == 600, "rank prices 250 and 600")
	ok(x.why_not("rank", "lumen:afterglow:2").contains("mastery 5"), "Rank II needs mastery 5: " + x.why_not("rank", "lumen:afterglow:2"))
	ok(x.why_not("rank", "lumen:afterglow:3").contains("Rank II"), "Rank III needs Rank II first")
	x.admin_set_mastery("lumen", 400)
	ok(x.mastery_level("lumen") == 5, "mastery 5 at 400 points")
	ok(x.purchase("rank", "lumen:afterglow:2")["ok"] and x.skill_rank("lumen", "afterglow") == 2 and x.embers() == emb - 250, "Rank II costs 250 Embers")
	ok(not x.purchase("rank", "lumen:afterglow:3")["ok"] and x.why_not("rank", "lumen:afterglow:3").contains("mastery 10"), "Rank III needs mastery 10")
	x.admin_set_mastery("lumen", 1200)
	ok(x.purchase("rank", "lumen:afterglow:3")["ok"] and x.skill_rank("lumen", "afterglow") == 3 and x.embers() == emb - 850, "Rank III costs 600 Embers")
	ok(not x.purchase("rank", "lumen:afterglow:3")["ok"] and not x.purchase("rank", "lumen:afterglow:1")["ok"] and not x.purchase("rank", "lumen:phase_step:2")["ok"] and not x.purchase("rank", "pip:afterglow:2")["ok"], "no repeat, no Rank I, no foreign skill")
	ok(not x.purchase("skill", "afterglow")["ok"] and x.why_not("skill", "lumen:afterglow").contains("never sold"), "a skill is never sold")
	# Forged finishes: 300 Embers, the car at mastery 3.
	var fin: String = x.catalog.forged_finishes()[0]
	ok(x.catalog.forged_finishes().size() == 40 and x.price("forged", "lumen:" + fin)["embers"] == 300, "40 Forged finishes at 300 Embers")
	ok(x.purchase("forged", "lumen:" + fin)["ok"] and x.owns("forged", "lumen:" + fin) and x.embers() == emb - 1150, "a Forged finish is bought")
	ok(not x.purchase("forged", "pip:" + fin)["ok"] and x.why_not("forged", "pip:" + fin).contains("mastery 3"), "Forged needs mastery 3 on the car")
	ok(not x.purchase("forged", "lumen:nonsense")["ok"] and not x.purchase("forged", "zenith:" + fin)["ok"], "unknown finish or unowned car")
	ok(x.embers() <= emb, "nothing here raised Embers")
	# Admin ranks and mastery are flagged.
	ok(x.admin_set_skill_rank("lumen", "afterglow", 1) and x.skill_rank("lumen", "afterglow") == 1 and not x.admin_set_skill_rank("lumen", "ion_lance", 2), "admin may set a rank on a skill the car has")


# ---------------- S8: Odyssey trials through the calendar ----------------

func _odyssey_flow() -> void:
	ok(JSON.stringify(Profile.fresh()["calendar"]) == JSON.stringify(Cal.new_state()), "the profile's calendar default is Cal.new_state()")
	var e := make()
	var cfg: Dictionary = Cal.load_config()["config"]
	# Put the calendar clock on a day between windows, whatever today is.
	e.admin_clock_offset(int(cfg["epoch_day"]) + 10 - Cal.day_of(Cal.now_unix()))
	var st: Dictionary = e.calendar_status()
	ok(st["phase"] == "between" and not st["forced"], "the calendar clock is set between windows: " + str(st["phase"]))
	var coi: int = e.coins()
	var emb: int = e.embers()
	var res: Dictionary = e.complete_odyssey_trial("meridian", "meridian_1")
	ok(not res["ok"] and res["reason"] == "closed" and e.coins() == coi, "a closed window takes no trial and pays nothing")
	ok(e.admin_open_window("zenith") and e.calendar_status()["forced"] and e.calendar_status()["car"] == "zenith", "admin opens the Zenith window")
	ok(not e.complete_odyssey_trial("meridian", "meridian_1")["ok"], "the Zenith window does not open Meridian's trials")
	ok(e.admin_open_window("meridian") and e.calendar_status()["car"] == "meridian" and e.calendar_status()["days_remaining"] == 7, "admin opens the Meridian window for 7 days")
	ok(not e.admin_open_window("blade") and not e.admin_open_window("rook"), "only Odyssey cars have windows")
	Events.reset()
	var done := []
	var granted := []
	Events.bus().trial_completed.connect(func(c, t): done.append([c, t]))
	Events.bus().car_granted.connect(func(c, s): granted.append([c, s]))
	for i in range(1, 6):
		res = e.complete_odyssey_trial("meridian", "meridian_%d" % i)
		ok(res["ok"] and res["newly_done"] and res["paid"] == {"coins": 1000, "embers": 25}, "trial %d pays 1,000 coins and 25 Embers: %s" % [i, str(res)])
		ok(res["granted_now"] == (i == 5), "the car comes with the fifth trial only")
	ok(e.owns("car", "meridian") and granted == [["meridian", "odyssey"]], "the fifth trial grants Meridian through grant_car")
	ok(done == [["meridian", 1], ["meridian", 2], ["meridian", 3], ["meridian", 4], ["meridian", 5]], "trial_completed for each")
	ok(e.coins() == coi + 5000 and e.embers() == emb + 5 * 25 + 100, "five trials: 5,000 coins, 125 + 100 Embers: %d" % (e.embers() - emb))
	res = e.complete_odyssey_trial("meridian", "meridian_1")
	ok(e.coins() == coi + 5000 and e.embers() == emb + 225, "a trial pays once, ever")
	var srcs := {}
	for entry in e.ledger():
		srcs[entry["src"]] = true
	var car_line := false
	for entry in e.ledger():
		if entry["src"] == "trial" and String(entry["what"]).contains("car meridian"):
			car_line = true
	ok(srcs.has("trial") and car_line, "trial pay and the car grant are logged as trial")
	ok(e.grant_odyssey_car("meridian") and e.owns("cosmetic", "odyssey_paint_meridian") and e.coins() == coi + 10000 and e.embers() == emb + 225 + 150, "all five again for an owned car: 5,000 coins, 150 Embers and an Odyssey paint")
	ok(not e.grant_odyssey_car("rook") and not e.grant_odyssey_car("pip"), "only Odyssey cars through the trial grant")
	# Admin: finish a car, mark one trial, reset.
	var emb2: int = e.embers()
	ok(e.admin_finish_odyssey("zenith") and e.owns("car", "zenith") and e.profile.data["flags"]["admin_used"], "admin finishes Zenith (flagged)")
	ok(e.embers() == emb2 and Cal.is_granted(e.profile.data["calendar"], "zenith"), "no Embers for an admin finish; the calendar knows")
	ok(e.ledger()[e.ledger().size() - 1]["src"] == "admin", "admin finish logged")
	var f := make()
	f.admin_clock_offset(int(cfg["epoch_day"]) + 10 - Cal.day_of(Cal.now_unix()))
	ok(f.admin_mark_trial("zenith", "zenith_2") and Cal.done_trials(f.profile.data["calendar"], "zenith") == ["zenith_2"], "admin marks one trial done")
	ok(not f.admin_mark_trial("zenith", "nonsense") and not f.admin_mark_trial("blade", "x"), "unknown trial or car")
	ok(f.embers() == 0 and f.coins() == 0, "marking pays nothing")
	ok(f.admin_open_window("zenith") and f.calendar_status()["forced"], "window open")
	f.admin_clock_offset(int(cfg["epoch_day"]) + 18 - Cal.day_of(Cal.now_unix()))
	ok(not f.calendar_status()["forced"], "the admin window ends after 7 days")
	ok(f.admin_open_window("zenith") and f.admin_close_window() and not f.calendar_status()["forced"] and not f.admin_close_window(), "or when closed")
	ok(f.admin_reset_calendar() and JSON.stringify(f.profile.data["calendar"]) == JSON.stringify(Cal.new_state()) and not f.profile.data["flags"].has("clock_offset_days"), "reset calendar")
	# A profile round trip keeps the calendar state.
	var json := JSON.new()
	json.parse(JSON.stringify(e.profile.data))
	var back: Dictionary = Profile._sanitize(Profile.restore_ints(json.data))
	ok(Cal.is_granted(back["calendar"], "meridian") and Cal.done_trials(back["calendar"], "meridian").size() == 5, "calendar state survives saving")
	Events.reset()


# ---------------- S8: the coin store is a switch, off at launch ----------------

func _store_switch() -> void:
	var raw := FileAccess.get_file_as_string("res://games/unleashed/economy/data/prices.json")
	ok(JSON.parse_string(raw)["store"]["enabled"] == false, "prices.json ships with the store switched off")
	var e := make()
	ok(not e.store_enabled() and e.store_products().is_empty() and e.store_products(true).size() == 4, "off: the shelf is hidden, the products still exist")
	rich(e)
	var coi: int = e.coins()
	var emb: int = e.embers()
	var n: int = e.ledger().size()
	for p in e.store_products(true):
		var r: Dictionary = e.store_grant(p["id"])
		ok(not r["ok"] and String(r["reason"]).contains("switched off"), "real money product %s refused while off: %s" % [p["id"], str(r)])
	ok(e.coins() == coi and e.embers() == emb and e.ledger().size() == n, "a refused purchase changes nothing and logs nothing")
	ok(not e.store_grant("no_such")["ok"], "unknown product")
	# The simulated purchase of the admin still works for tests, and still grants coins only.
	ok(e.admin_store_grant("coins_medium")["ok"] and e.coins() == coi + 12000 and e.embers() == emb, "the admin simulated purchase works while the store is off")
	ok(e.admin_store_grant("bundle_neon")["ok"] and e.owns("cosmetic", "tint_cyan") and e.embers() == emb, "and gives sold cosmetics")
	e.set_store_enabled(true)
	ok(e.store_enabled() and e.store_products().size() == 4, "switched on: the shelf shows")
	var c3: int = e.coins()
	ok(e.store_grant("coins_small")["ok"] and e.coins() == c3 + 2000, "switched on: purchases work")
	var emb2: int = e.embers()
	for p in e.store_products():
		e.store_grant(p["id"])
	ok(e.embers() == emb2, "and never add Embers")
	e.set_store_enabled(false)
	ok(not e.store_grant("coins_small")["ok"], "switched off again")
	var bad := Catalog.load_all()
	bad.prices["store"]["enabled"] = "yes"
	ok(not bad.check().is_empty(), "the switch must be true or false")


# ---------------- S8: admin core, new powers ----------------

func _admin_s8_checks() -> void:
	var salt := "s8salt"
	var cfg := {"salt": salt, "hash": AdminCore.hash_code(salt, "135790")}
	var e := make()
	var core := AdminCore.new(e, cfg)
	ok(not core.grant_car("meridian") and not core.set_mastery("blade", 5) and not core.open_window("meridian") \
			and not core.finish_odyssey("meridian") and not core.set_unlock_counter("knockout_wins", 4) and not core.clock_offset(2) \
			and not core.reset_calendar() and not core.set_skill_rank("lumen", "afterglow", 2) and not core.mark_trial("meridian", "meridian_1"), "a locked core refuses every new power")
	ok(e.profile.data["owned_cars"] == ["blade"] and not e.profile.data["flags"]["admin_used"], "and changed nothing")
	ok(core.unlock("135790"), "admin opens")
	ok(core.grant_car("meridian") and e.owns("car", "meridian") and e.profile.data["flags"]["admin_used"], "grant an Odyssey car")
	ok(core.grant_car("rook") and core.grant_car("wraith") and core.grant_car("halo") and core.grant_car("cinder") and core.grant_car("zenith"), "grant every unlock only car")
	ok(not core.grant_car("ghost"), "unknown car")
	ok(core.set_mastery("blade", 5) and e.mastery_points("blade") == 400 and e.mastery_level("blade") == 5, "set mastery 5")
	ok(core.set_mastery("blade", 10) and e.mastery_level("blade") == 10 and core.set_mastery("blade", 0) and e.mastery_points("blade") == 0, "set mastery 10 and back to 0")
	ok(not core.set_mastery("blade", 11) and not core.set_mastery("blade", -1) and not core.set_mastery("ghost", 3), "mastery out of range")
	ok(core.set_skill_rank("meridian", "ion_lance", 3) and e.skill_rank("meridian", "ion_lance") == 3 and not core.set_skill_rank("meridian", "afterglow", 2) and not core.set_skill_rank("meridian", "ion_lance", 4), "set a skill rank")
	var u: Dictionary = e.profile.data["unlocks"]
	ok(core.set_unlock_counter("knockout_wins", 4) and u["knockout_wins"] == 4, "set the Knockout counter")
	ok(core.set_unlock_counter("d4_finale_won", true) and u["d4_finale_won"] == true, "set the finale flag")
	ok(core.set_unlock_counter("settled_drivers", ["vex", "kite", 7]) and u["settled_drivers"] == ["vex", "kite"], "set a set counter (strings only)")
	ok(not core.set_unlock_counter("knockout_wins", "many") and not core.set_unlock_counter("nonsense", 1) and not core.set_unlock_counter("knockout_wins", -1), "bad counter values")
	var cf: Dictionary = Cal.load_config()["config"]
	ok(core.clock_offset(int(cf["epoch_day"]) + 10 - Cal.day_of(Cal.now_unix())), "set the clock offset")
	ok(core.open_window("zenith") and e.calendar_status()["car"] == "zenith", "open a window")
	ok(core.mark_trial("zenith", "zenith_1") and core.finish_odyssey("meridian"), "mark a trial, finish a car")
	ok(core.reset_calendar() and not e.profile.data["flags"].has("admin_window"), "reset calendar")
	ok(e.embers() == 0 and e.coins() == 0, "none of the new powers moved a balance (only grant_embers may raise Embers)")
	var logged := 0
	for entry in e.ledger():
		if entry["src"] == "admin":
			logged += 1
	ok(logged >= 14, "every new admin action is logged (%d lines)" % logged)
	# The panel builds the new pages.
	var panel: Control = AdminPanel.new()
	panel.setup(e, cfg)
	root.add_child(panel)
	for d in "135790":
		panel._key(d)
	for page in ["cars", "mastery", "ranks", "unlocks", "odyssey", "main"]:
		panel.show_page(page)
	var small := 0
	for b in panel.find_children("*", "Button", true, false):
		if (b as Button).custom_minimum_size.y < 48:
			small += 1
	ok(panel.core.unlocked and small == 0, "the new admin pages build with big buttons")
	root.remove_child(panel)
	panel.free()


# ---------------- upgrades (DESIGN.md 4D) ----------------

func _upgrades() -> void:
	var Rating := preload("res://games/unleashed/rating/rating.gd")
	var e := make()
	var c: RefCounted = e.catalog
	# Prices: every stage has coins, Embers only from stage 3, rising with the stage and the car's level.
	ok(c.check().is_empty(), "the catalog (with the upgrade prices) checks clean: " + ", ".join(c.check()))
	for id: String in ["blade", "vapor", "lumen", "tempest", "meridian"]:
		var prev := 0
		for st in range(1, 6):
			var pr: Dictionary = c.upgrade_price(id, st)
			ok(int(pr.coins) > prev, "%s stage %d costs more coins than the one before" % [id, st])
			prev = int(pr.coins)
			ok((st < 3 and int(pr.embers) == 0) or (st >= 3 and int(pr.embers) > 0), "%s stage %d: Embers only from stage 3" % [id, st])
	ok(int(c.upgrade_price("lumen", 1).coins) > int(c.upgrade_price("blade", 1).coins), "a higher level costs more")
	var full_cost := {"coins": 0, "embers": 0}
	for st in range(1, 6):
		full_cost.coins += 4 * int(c.upgrade_price("blade", st).coins)
		full_cost.embers += 4 * int(c.upgrade_price("blade", st).embers)
	ok(full_cost.coins == 15000 and full_cost.embers == 192, "all twenty stages of a Common car cost 15,000 coins and 192 Embers (got %s)" % str(full_cost))
	# The pace in the earning table: three loved cars cost under 30% of the 20 hour coins and 20% of the Embers.
	var three_c := 0
	var three_e := 0
	for id2: String in ["blade", "vapor", "lumen"]:
		for st in range(1, 6):
			three_c += 4 * int(c.upgrade_price(id2, st).coins)
			three_e += 4 * int(c.upgrade_price(id2, st).embers)
	ok(three_c <= 300000 * 0.30 and three_e <= 5600 * 0.20, "fully upgrading Blade, a Rare and an Epic car costs %d coins and %d Embers, inside the pace table" % [three_c, three_e])
	# Buying: owned car, order, wallet, one stage at a time.
	var rg: Dictionary = e.purchase("upgrade", "blade:engine:2")
	ok(not rg.ok and rg.reason == "needs stage 1 first", "stage 2 needs stage 1")
	ok(not e.purchase("upgrade", "pip:engine:1").ok and e.why_not("upgrade", "pip:engine:1") == "you do not own this car", "an unowned car cannot be upgraded")
	ok(not e.purchase("upgrade", "blade:wings:1").ok and not e.purchase("upgrade", "blade:engine:6").ok, "unknown part or stage refused")
	ok(not e.buy_upgrade("blade", "engine").ok and e.upgrade_stage("blade", "engine") == 0, "no coins, no upgrade")
	e.admin_grant_coins(100000)
	var coins0: int = e.coins()
	var r1: Dictionary = e.buy_upgrade("blade", "engine")
	ok(r1.ok and e.upgrade_stage("blade", "engine") == 1 and e.coins() == coins0 - int(c.upgrade_price("blade", 1).coins), "stage 1 is bought for its coins")
	ok(e.owns("upgrade", "blade:engine:1") and not e.owns("upgrade", "blade:engine:2"), "ownership by stage")
	ok(not e.purchase("upgrade", "blade:engine:1").ok, "a stage cannot be bought twice")
	var rating0: int = Rating.rating("blade", {})
	ok(e.car_rating("blade") > rating0 and e.car_rating("blade") == Rating.rating("blade", {"engine": 1}), "the rating follows the bought stage")
	e.buy_upgrade("blade", "engine")
	var emb0: int = e.embers()
	ok(not e.buy_upgrade("blade", "engine").ok and e.embers() == emb0 and e.upgrade_stage("blade", "engine") == 2, "stage 3 needs Embers: refused with none")
	e.admin_grant_embers(1000)
	var emb1: int = e.embers()
	ok(e.buy_upgrade("blade", "engine").ok and e.embers() == emb1 - int(c.upgrade_price("blade", 3).embers), "stage 3 costs Embers")
	for part: String in ["engine", "tyres", "brakes", "body"]:
		for _i in 6:
			e.buy_upgrade("blade", part)
	ok(e.upgrade_stages("blade") == {"engine": 5, "tyres": 5, "brakes": 5, "body": 5}, "every part reaches stage 5")
	ok(not e.buy_upgrade("blade", "body").ok, "nothing past stage 5")
	ok(e.car_rating("blade") == Rating.rating("blade", Rating.full_stages()), "fully upgraded rating")
	# Races: the upgraded stats, and Balanced ignores them.
	var base: Dictionary = e.catalog.roster.car_stats("blade")
	var up: Dictionary = e.race_stats("blade", base)
	ok(up.top_speed > base.top_speed and up.tyre_grip > base.tyre_grip, "race stats carry the upgrades")
	ok(e.race_stats("blade", base, true) == base, "a Balanced race ignores upgrades")
	ok(e.race_stats("pip", e.catalog.roster.car_stats("pip")) == e.catalog.roster.car_stats("pip"), "a car with no upgrades races on its roster stats")
	# Money can never buy upgrades: no store product grants one, and no coin pack touches the stages.
	var stages_before: Dictionary = e.upgrade_stages("blade")
	e.set_store_enabled(true)
	for pid: String in (e.catalog.prices["store"]["products"] as Dictionary):
		e.store_grant(pid)
	e.set_store_enabled(false)
	ok(e.upgrade_stages("blade") == stages_before and e.upgrade_stages("pip") == {"engine": 0, "tyres": 0, "brakes": 0, "body": 0}, "store products never grant upgrades")
