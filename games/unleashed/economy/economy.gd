extends RefCounted
## Economy facade: earning, spending, grants, store switch, admin doors. DESIGN.md sections 5, 6, 6A.
##
## Make one:  var eco = preload("res://games/unleashed/economy/economy.gd").shared()
## (tests: Economy.new(profile, catalog)). All amounts are int. Every call that changes
## anything saves the profile (autosave) and emits Events.bus().wallet_changed.
## Which cars exist, their level, route and price come from the roster, never from here.
##
## READ
##   coins(), embers()                          balances
##   ledger() -> Array                          last 50 entries, oldest first
##   price(kind, id) -> {coins, embers}         kind: "car" | "licence" | "tuning" | "cosmetic" | "rank" | "forged"
##                                              (tuning id "car:slider"; rank id "car:skill:2"; forged id "car:finish")
##   why_not(kind, id) -> String                "" when buyable now, else a plain reason
##   owns(kind, id) -> bool
##   for_sale() -> Array                        the bought cars (the only cars the shop may list)
##   mastery_points(car), mastery_level(car)    levels from the design's points table (roster)
##   skill_rank(car, skill) -> int              0 when the car lacks the skill, else 1 to 3
##   calendar_status(session = {}) -> Dictionary  what the challenge calendar says now (admin window and
##                                              clock offset included); {} when the calendar is not in the pack
##   store_enabled() -> bool                    the premium switch, false at launch
##   catalog.problems                           empty when data files are consistent
## GRANT (the one door to owning a car)
##   grant_car(car_id, source) -> {ok, new, reason}
##        source "unlock" (the unlock tracker), "odyssey" (trials), "starter", or the two that only this
##        script's own doors may use: "purchase" (purchase()) and "admin" (admin_grant_car()).
##        The source must match the car's route in the roster. Idempotent (a car you own is left alone,
##        nothing logged), writes the ledger, emits Events.bus().car_granted(car_id, source).
##   grant_odyssey_car(car_id) -> bool          the Callable to give calendar.gd (grant for complete_trial)
##   complete_odyssey_trial(car, trial_id, session = {}) -> calendar result + {paid}   trial pay, once ever per trial
## EARN (driving only; each returns {coins, embers} actually paid)
##   begin_race()                               call at the start of each race (resets the cell cap)
##   earn_place(place, difficulty, grid, ctx)   circuit/knockout finishing place, 1 based
##   earn_takedown(rival, difficulty, ctx)      40 coins/2 Embers, Rival 80/4
##   earn_charge_cell(ctx)                      1 Ember, at most 12 a race, no coins
##   earn_stars(event_id, stars)                150 coins + 5 Embers per NEW star only
##   earn_medal(event_id, medal)                time attack, each newly reached tier once
##   earn_daily_challenge(date, index), earn_daily_run(date)
##   earn_grudge_win(rival_id, paint_id = "")   500 + 15, and settles the grudge
##   earn_story_mission(mission, district, stars, difficulty, ctx)   story pay (section 5A)
##   settle_grudge(driver, paint_id = "")       the one grudge settling (Grudge matches and story bosses)
##   add_mastery(car, points, loaner = false), earn_race_mastery(car, cells, takedowns, podium, laps, loaner)
## ctx (optional, every key optional): {district 1..5, car, cap (level ids) or levels_below, loaner,
##   source "career" | "story" | "versus" | "local", showroom, balanced}. Pay = base x district x
##   difficulty x loaner(0.8); Underdog +25% a level below the cap (max +50%, none for a loaner), paid as
##   its own ledger line "underdog". Versus (My garage) pays half; local, Showroom and Balanced pay nothing.
## Difficulty scales COINS only, never Embers (decided in the balance pass, research/balance-pass.md):
##   Embers are the grind only resource that gates every licence, tuning slider and rank, so they
##   measure driving done and pay the same at Rookie, Pro and Legend; a Rookie player is never slowed
##   on the one gate money cannot shorten, and Legend's reward is coins, Rook and the Odyssey trials.
##   District, loaner, Underdog and source multipliers apply to both currencies.
## SPEND (return {ok, reason})
##   purchase(kind, id)                         the one purchase function (shop calls this)
##   set_tuning(car, slider, value)             free once the slider is unlocked; -1..1
##   buy_upgrade(car, part) / purchase("upgrade", "car:part:stage")   next stage of Engine, Tyres, Brakes
##       or Body (DESIGN.md 4D); upgrade_stage(car, part), upgrade_stages(car), car_rating(car),
##       race_stats(car, base_stats, balanced = false) = the stats a race gives the car (upgrades on)
## STORE (simulated, no payment; switched off at launch)
##   store_products(include_hidden = false), store_grant(product_id), set_store_enabled(on)
## ADMIN doors (only the removable admin code calls these; all log source "admin" and set
##   flags.admin_used): admin_grant_coins, admin_grant_embers, admin_give_item, admin_grant_car,
##   admin_set_stars, admin_set_district, admin_reset_rivals, admin_store_grant, admin_reset_game,
##   admin_set_mastery, admin_set_skill_rank, admin_set_unlock_counter, admin_open_window,
##   admin_close_window, admin_mark_trial, admin_finish_odyssey, admin_clock_offset, admin_reset_calendar
##
## Embers rule: no function here adds Embers except the earn_* ones above (through Wallet.apply with
## a driving source) and admin_grant_embers. purchase(), grants and the store only ever lower Embers
## or leave them alone. Unlock only cars, Odyssey cars and skills are never for sale.

const Wallet := preload("res://games/unleashed/economy/wallet.gd")
const Catalog := preload("res://games/unleashed/economy/catalog.gd")
const Store := preload("res://games/unleashed/economy/store.gd")
const Profile := preload("res://games/unleashed/progress/profile.gd")
const Career := preload("res://games/unleashed/progress/career.gd")
const Events := preload("res://games/unleashed/core/events.gd")

const KINDS := ["car", "licence", "tuning", "cosmetic", "rank", "forged", "upgrade"]
const SOURCE_ROUTE := {"purchase": "bought", "unlock": "unlock", "odyssey": "odyssey", "starter": "starter"}
const SECONDS_PER_DAY := 86400
const WINDOW_DAYS_ADMIN := 7
const CAL_HOOKS := ["load_config", "status", "admin_status", "complete_trial", "observe", "now_unix", "car_of_window",
		"admin_finish_car", "admin_reset"]

static var _shared: RefCounted = null

var profile: RefCounted
var catalog: RefCounted
var wallet: RefCounted
var _cells_this_race := 0
var _cell_frac := 0.0
## Set only while purchase() or an admin door calls grant_car, so nobody else can use those sources.
var _door := ""


func _init(p_profile: RefCounted, p_catalog: RefCounted = null) -> void:
	profile = p_profile
	catalog = p_catalog if p_catalog != null else Catalog.load_all()
	wallet = Wallet.new(profile, catalog)


static func shared() -> RefCounted:
	if _shared == null:
		_shared = load("res://games/unleashed/economy/economy.gd").new(Profile.shared())
	return _shared


static func drop_shared() -> void:
	_shared = null


func set_autosave(on: bool) -> void:
	wallet.autosave = on


func coins() -> int:
	return wallet.coins()


func embers() -> int:
	return wallet.embers()


func ledger() -> Array:
	return profile.data["ledger"]


func roster() -> RefCounted:
	return catalog.roster


## The bought cars, in roster order: the only cars the shop may list.
func for_sale() -> Array:
	return catalog.roster.ids_on_route("bought") if catalog.roster != null and catalog.roster.ok else []


# ---------- grants ----------

## The one door to owning a car. See the header. Returns {ok, new, reason}.
func grant_car(car_id: String, source: String) -> Dictionary:
	var src := "purchase" if source == "bought" else source
	var r: RefCounted = catalog.roster
	if r == null or not r.ok or not r.has_car(car_id):
		return {"ok": false, "new": false, "reason": "unknown car"}
	if src != "admin" and not SOURCE_ROUTE.has(src):
		return {"ok": false, "new": false, "reason": "unknown source '%s'" % source}
	if (src == "admin" or src == "purchase") and _door != src:
		return {"ok": false, "new": false, "reason": "'%s' grants only come through their own door" % src}
	var route: String = r.route_of(car_id)
	if src != "admin" and SOURCE_ROUTE[src] != route:
		return {"ok": false, "new": false, "reason": "%s is a %s car and cannot be given by '%s'" % [car_id, route, src]}
	if owns("car", car_id):
		return {"ok": true, "new": false, "reason": "already owned"}
	(profile.data["owned_cars"] as Array).append(car_id)
	if route == "bought" and not (profile.data["licences"] as Array).has(car_id):
		(profile.data["licences"] as Array).append(car_id)
	match src:
		"purchase":
			_save()   # the wallet already logged the payment line
		"unlock":
			wallet.log_only("unlock", "car %s (unlock)" % car_id)
		"odyssey":
			wallet.log_only("trial", "car %s (Odyssey trials)" % car_id)
		"admin":
			wallet.log_only("admin", "grant car %s (%s)" % [car_id, route])
		_:
			wallet.log_only(src, "car " + car_id)
	Events.bus().car_granted.emit(car_id, src)
	return {"ok": true, "new": true, "reason": ""}


## For calendar.gd's complete_trial / retry_grants: Callable(economy, "grant_odyssey_car").
## First time: the car plus 100 Embers (all five trials). A car already owned pays the repeat
## reward instead (5,000 coins, 150 Embers, an Odyssey paint).
func grant_odyssey_car(car_id: String) -> bool:
	if catalog.roster == null or not catalog.roster.ok or catalog.roster.route_of(car_id) != "odyssey":
		return false
	var o: Dictionary = catalog.rewards["odyssey"]
	if owns("car", car_id):
		var cl: Dictionary = profile.data["claims"]["odyssey_repeat"]
		cl[car_id] = int(cl.get(car_id, 0)) + 1
		_grant_earned_cosmetic("odyssey_paint_" + car_id, "odyssey")
		return not _pay(int(o["repeat"]["coins"]), int(o["repeat"]["embers"]), "trial", "all five again: " + car_id).is_empty()
	var res := grant_car(car_id, "odyssey")
	if not res["ok"]:
		return false
	_pay(0, int(o["all_five"]["embers"]), "trial", "all five trials: " + car_id)
	return true


## Records one Odyssey trial through the calendar (its window and Encore rules) and pays it once.
## Returns the calendar's result ({ok, reason, newly_done, granted_now, done_count}) plus {paid}.
func complete_odyssey_trial(car_id: String, trial_id: String, session: Dictionary = {}) -> Dictionary:
	var res := {"ok": false, "reason": "no_calendar", "newly_done": false, "granted_now": false, "done_count": 0,
			"paid": {"coins": 0, "embers": 0}}
	var cal := _cal()
	if cal == null:
		return res
	var cfg := _cfg(cal)
	if cfg.is_empty():
		return res
	var st := calendar_status(session)
	var got: Dictionary = cal.call("complete_trial", profile.data["calendar"], cfg, st, car_id, trial_id, Callable(self, "grant_odyssey_car"))
	for k in got:
		res[k] = got[k]
	var claims: Array = profile.data["claims"]["trials"]
	if bool(res["ok"]) and bool(res["newly_done"]) and not claims.has(trial_id):
		claims.append(trial_id)
		var t: Dictionary = catalog.rewards["trial"]
		res["paid"] = _pay(int(t["coins"]), int(t["embers"]), "trial", "trial " + trial_id)
		var idx := 0
		var list: Array = (cfg.get("trials", {}) as Dictionary).get(car_id, [])
		for i in list.size():
			if String(list[i].get("id", "")) == trial_id:
				idx = i + 1
		Events.bus().trial_completed.emit(car_id, idx)
	_save()
	return res


# ---------- calendar (guarded: the calendar slice is found by path at run time) ----------

func _cal() -> Script:
	if not ResourceLoader.exists(Profile.CALENDAR_PATH):
		return null
	var s := load(Profile.CALENDAR_PATH) as Script
	if s == null:
		return null
	var have := {}
	for m: Dictionary in s.get_script_method_list():
		have[m["name"]] = true
	for h: String in CAL_HOOKS:
		if not have.has(h):
			return null
	return s


func _cfg(cal: Script) -> Dictionary:
	var r: Dictionary = cal.call("load_config")
	return r["config"] if bool(r.get("ok", false)) else {}


func _clock_unix(cal: Script) -> int:
	return int(cal.call("now_unix")) + int(profile.data["flags"].get("clock_offset_days", 0)) * SECONDS_PER_DAY


## What the calendar says now. Applies the clock rules (a clock that went back is held at the last
## seen day), the admin clock offset and an admin opened window. {} when there is no calendar.
func calendar_status(session: Dictionary = {}) -> Dictionary:
	var cal := _cal()
	if cal == null:
		return {}
	var cfg := _cfg(cal)
	if cfg.is_empty():
		return {}
	var state: Dictionary = profile.data["calendar"]
	var seen: Dictionary = cal.call("observe", state, _clock_unix(cal), session)
	if bool(seen.get("clock_jump", false)) or bool(state["flags"].get("clock_jump", false)):
		profile.data["flags"]["clock_jump"] = true
	var win: Variant = profile.data["flags"].get("admin_window")
	if typeof(win) == TYPE_DICTIONARY:
		if int(seen["unix"]) < int(win.get("until", 0)):
			return cal.call("admin_status", cfg, int(seen["unix"]), int(win.get("n", 0)))
		profile.data["flags"].erase("admin_window")
	return cal.call("status", cfg, int(seen["unix"]))


# ---------- earning ----------

func begin_race() -> void:
	_cells_this_race = 0


func _mult(difficulty: String) -> float:
	return float(catalog.rewards["difficulty"].get(difficulty, 1.0))


func _pay(coins_n: int, embers_n: int, source: String, what: String) -> Dictionary:
	coins_n = maxi(coins_n, 0)
	embers_n = maxi(embers_n, 0)
	if coins_n == 0 and embers_n == 0:
		_save()
		return {"coins": 0, "embers": 0}
	if not wallet.apply(coins_n, embers_n, source, what):
		return {}
	return {"coins": coins_n, "embers": embers_n}


## _pay that always returns {coins, embers} (zero when refused).
func _paid(coins_n: int, embers_n: int, source: String, what: String) -> Dictionary:
	var r := _pay(coins_n, embers_n, source, what)
	return r if not r.is_empty() else {"coins": 0, "embers": 0}


## 1 for career and story, 0.5 for Versus "My garage", 0 for local play, Showroom and Balanced.
func source_scale(ctx: Dictionary) -> float:
	var src := String(ctx.get("source", "career"))
	if src == "local" or bool(ctx.get("showroom", false)) or bool(ctx.get("balanced", false)):
		return 0.0
	if src == "versus":
		return float(catalog.rewards["versus"]["my_garage"])
	return 1.0


## The Underdog bonus as a fraction: 0.25 a level below the cap, at most 0.5, none for a loaner.
func underdog_bonus(ctx: Dictionary) -> float:
	if bool(ctx.get("loaner", false)):
		return 0.0
	var below := 0
	if ctx.has("levels_below"):
		below = int(ctx["levels_below"])
	elif ctx.has("car") and ctx.has("cap") and catalog.roster != null and catalog.roster.ok:
		var car_level: Dictionary = catalog.roster.level(catalog.roster.level_of(String(ctx["car"])))
		var cap_level: Dictionary = catalog.roster.level(String(ctx["cap"]))
		if not car_level.is_empty() and not cap_level.is_empty():
			below = int(cap_level["rank"]) - int(car_level["rank"])
	var u: Dictionary = catalog.rewards["underdog"]
	return clampf(maxi(below, 0) * float(u["per_level"]), 0.0, float(u["max"]))


## Pays a race reward after district, loaner and source multipliers, then the Underdog bonus as
## its own ledger line. coins_base and embers_base already include the difficulty multiplier.
func _pay_ctx(coins_base: float, embers_base: float, source: String, what: String, ctx: Dictionary) -> Dictionary:
	var sc := source_scale(ctx)
	if sc <= 0.0:
		return {"coins": 0, "embers": 0}
	var m: float = float(catalog.district_mult(int(ctx.get("district", 1)))) * sc
	if bool(ctx.get("loaner", false)):
		m *= float(catalog.rewards["loaner"])
	var ub := underdog_bonus(ctx)
	var c0 := roundi(coins_base * m)
	var e0 := roundi(embers_base * m)
	var c1 := roundi(coins_base * m * (1.0 + ub))
	var e1 := roundi(embers_base * m * (1.0 + ub))
	var base := _paid(c0, e0, source, what)
	if c1 > c0 or e1 > e0:
		var extra := _paid(c1 - c0, e1 - e0, "underdog", "%s: underdog +%d%%" % [what, int(roundf(ub * 100.0))])
		base["coins"] = int(base["coins"]) + int(extra["coins"])
		base["embers"] = int(base["embers"]) + int(extra["embers"])
	return base


func place_coins(place: int, difficulty: String) -> int:
	if place < 1:
		return 0
	var table: Array = catalog.rewards["place_coins"]
	var base := int(table[place - 1]) if place <= table.size() else int(catalog.rewards["place_coins_beyond"])
	return int(roundf(base * _mult(difficulty)))


func earn_place(place: int, difficulty: String = "pro", _grid: int = 8, ctx: Dictionary = {}) -> Dictionary:
	var podium := place >= 1 and place <= int(catalog.rewards["podium_places"])
	if String(ctx.get("source", "career")) != "local":
		var s: Dictionary = profile.data["stats"]
		s["races"] = int(s["races"]) + 1
		if place == 1:
			s["wins"] = int(s["wins"]) + 1
	var e := int(catalog.rewards["podium_embers"]) if podium else 0
	# Embers come only from a podium; the source says why. Difficulty scales the coins only (header).
	return _pay_ctx(place_coins(place, difficulty), e, "race_podium" if podium else "race",
			"place %d (%s)" % [place, difficulty], ctx)


func earn_takedown(rival: bool = false, difficulty: String = "pro", ctx: Dictionary = {}) -> Dictionary:
	var t: Dictionary = catalog.rewards["takedown"]
	var base := int(t["rival_coins"]) if rival else int(t["coins"])
	var e := int(t["rival_embers"]) if rival else int(t["embers"])
	if String(ctx.get("source", "career")) != "local":
		profile.data["stats"]["takedowns"] = int(profile.data["stats"]["takedowns"]) + 1
	return _pay_ctx(base * _mult(difficulty), e, "takedown", "rival takedown" if rival else "takedown", ctx)


func earn_charge_cell(ctx: Dictionary = {}) -> Dictionary:
	var cfg: Dictionary = catalog.rewards["charge_cell"]
	if _cells_this_race >= int(cfg["max_per_race"]):
		return {"coins": 0, "embers": 0}
	_cells_this_race += 1
	var sc := source_scale(ctx)
	if sc <= 0.0:
		return {"coins": 0, "embers": 0}
	_cell_frac += float(cfg["embers"]) * sc
	var whole := int(_cell_frac)
	_cell_frac -= whole
	if whole <= 0:
		return {"coins": 0, "embers": 0}
	return _paid(0, whole, "charge_cell", "drift cell")


func earn_stars(event_id: String, stars: int) -> Dictionary:
	if not Career.valid_event(event_id):
		return {"coins": 0, "embers": 0}
	var added := Career.set_stars(profile.data, event_id, stars)
	if added <= 0:
		return {"coins": 0, "embers": 0}
	var cfg: Dictionary = catalog.rewards["star"]
	return _paid(added * int(cfg["coins"]), added * int(cfg["embers"]), "star", "%s +%d star" % [event_id, added])


func earn_medal(event_id: String, medal: String) -> Dictionary:
	var order: Array = catalog.rewards["medal_order"]
	var idx := order.find(medal)
	if idx < 0 or not Career.valid_event(event_id):
		return {"coins": 0, "embers": 0}
	var held := int(profile.data["career"]["medals"].get(event_id, -1))
	if idx <= held:
		return {"coins": 0, "embers": 0}
	var c := 0
	var e := 0
	for i in range(held + 1, idx + 1):
		var m: Dictionary = catalog.rewards["medal"][order[i]]
		c += int(m["coins"])
		e += int(m["embers"])
	profile.data["career"]["medals"][event_id] = idx
	return _paid(c, e, "medal", "%s %s medal" % [event_id, medal])


func _daily_roll(date: String) -> Dictionary:
	var d: Dictionary = profile.data["daily"]
	if String(d["date"]) != date:
		d["date"] = date
		d["done"] = []
	return d


func earn_daily_challenge(date: String, index: int) -> Dictionary:
	var cfg: Dictionary = catalog.rewards["daily_challenge"]
	if index < 0 or index >= int(cfg["per_day"]) or date.is_empty():
		return {"coins": 0, "embers": 0}
	var d := _daily_roll(date)
	if (d["done"] as Array).has(index):
		return {"coins": 0, "embers": 0}
	(d["done"] as Array).append(index)
	return _paid(int(cfg["coins"]), int(cfg["embers"]), "daily_challenge", "%s challenge %d" % [date, index])


func earn_daily_run(date: String) -> Dictionary:
	var cfg: Dictionary = catalog.rewards["daily_run"]
	if date.is_empty():
		return {"coins": 0, "embers": 0}
	var d := _daily_roll(date)
	if String(d["run_date"]) == date:
		return {"coins": 0, "embers": 0}
	d["run_date"] = date
	return _paid(int(cfg["coins"]), int(cfg["embers"]), "daily_run", date + " daily run")


## A Grudge match won: 500 coins, 15 Embers, and the grudge is settled.
func earn_grudge_win(rival_id: String, paint_id: String = "") -> Dictionary:
	var cfg: Dictionary = catalog.rewards["grudge_win"]
	settle_grudge(rival_id, paint_id)
	return _paid(int(cfg["coins"]), int(cfg["embers"]), "grudge_win", "grudge win vs " + rival_id)


## The one grudge settling, used by Grudge matches and story boss wins: the driver's grudge drops to 0,
## the settled count of their record rises, their paint (an earned only cosmetic) is granted, and
## grudge_settled is emitted (five different drivers unlock Halo; the tracker counts each driver once).
func settle_grudge(driver: String, paint_id: String = "") -> void:
	if driver.is_empty():
		return
	var rivals: Dictionary = profile.data["rivals"]
	var rec: Dictionary = rivals.get(driver, Profile.new_rival())
	rec["grudge"] = 0
	rec["settled"] = int(rec.get("settled", 0)) + 1
	rivals[driver] = rec
	if not paint_id.is_empty():
		_grant_earned_cosmetic(paint_id, "rival")
	_save()
	Events.bus().grudge_settled.emit(driver)


## One rival's record in the profile's format {grudge, takedowns_for, takedowns_against, settled}.
func rival_record(driver: String) -> Dictionary:
	return (profile.data["rivals"] as Dictionary).get(driver, Profile.new_rival()).duplicate()


## Story mission result (DESIGN.md section 5A). stars 1..3 (0 = failed, pays nothing).
## First completion: 600 x district multiplier x difficulty (and 3 Embers x district, like a Circuit win);
## a replay pays half; every NEW star pays 150 coins and 5 Embers. ctx: {boss, driver, chapter_final,
## loaner}. A boss win pays 20 Embers (half on a replay) and settles that driver's grudge.
func earn_story_mission(mission_id: String, district: int, stars: int, difficulty: String = "pro", ctx: Dictionary = {}) -> Dictionary:
	if mission_id.is_empty() or mission_id.length() > 40 or stars < 1:
		return {"coins": 0, "embers": 0, "new_stars": 0, "first": false}
	var story: Dictionary = profile.data["story"]
	var held: Dictionary = story["stars"]
	if not held.has(mission_id) and held.size() >= 60:
		return {"coins": 0, "embers": 0, "new_stars": 0, "first": false}
	var cfg: Dictionary = catalog.rewards["story"]
	var first := not held.has(mission_id) or int(held[mission_id]) < 1
	var now := clampi(stars, 1, 3)
	var added := maxi(now - int(held.get(mission_id, 0)), 0)
	held[mission_id] = maxi(now, int(held.get(mission_id, 0)))
	var f := 1.0 if first else float(cfg["replay"])
	var dm: float = float(catalog.district_mult(district))
	var lm := float(catalog.rewards["loaner"]) if bool(ctx.get("loaner", false)) else 1.0
	var c: float = float(cfg["win_coins"]) * dm * _mult(difficulty) * f * lm
	var e: float = float(cfg["win_embers"]) * dm * f * lm
	var boss := bool(ctx.get("boss", false))
	if boss:
		e += float(cfg["boss_embers"]) * f
	var coins_n := roundi(c) + added * int(cfg["star_coins"])
	var embers_n := roundi(e) + added * int(cfg["star_embers"])
	var driver := String(ctx.get("driver", ""))
	if boss:
		var won: Array = story["boss_won"]
		if not won.has(mission_id):
			won.append(mission_id)
		settle_grudge(driver, "rival_paint_" + driver if not catalog.cosmetic("rival_paint_" + driver).is_empty() else "")
		if bool(ctx.get("chapter_final", false)):
			_grant_earned_cosmetic("tenth_seat_tint", "story")
	var paid := _paid(coins_n, embers_n, "story", "story %s (%d stars)" % [mission_id, now])
	paid["new_stars"] = added
	paid["first"] = first
	return paid


# ---------- mastery ----------

func mastery_points(car_id: String) -> int:
	return int((profile.data["mastery"] as Dictionary).get(car_id, 0))


func mastery_level(car_id: String) -> int:
	return catalog.roster.mastery_level(mastery_points(car_id)) if catalog.roster != null and catalog.roster.ok else 0


## Mastery for driving an OWNED car. Loaners earn none. Returns the level now.
func add_mastery(car_id: String, points: int, loaner: bool = false) -> int:
	if points <= 0 or loaner or not owns("car", car_id):
		return mastery_level(car_id)
	return _set_mastery_points(car_id, mastery_points(car_id) + points)


## 1 per Charge cell filled, 3 per takedown, 5 for a podium, 2 per lap. Returns the points added.
func earn_race_mastery(car_id: String, cells: int, takedowns: int, podium: bool, laps: int, loaner: bool = false) -> int:
	var t: Dictionary = catalog.rewards["mastery_points"]
	var pts := maxi(cells, 0) * int(t["cell"]) + maxi(takedowns, 0) * int(t["takedown"]) \
			+ (int(t["podium"]) if podium else 0) + maxi(laps, 0) * int(t["lap"])
	if loaner or not owns("car", car_id):
		return 0
	_set_mastery_points(car_id, mastery_points(car_id) + pts)
	return pts


func _set_mastery_points(car_id: String, pts: int) -> int:
	if catalog.roster == null or not catalog.roster.ok or not catalog.roster.has_car(car_id):
		return 0
	var before := mastery_level(car_id)
	(profile.data["mastery"] as Dictionary)[car_id] = clampi(pts, 0, Profile.MAX_AMOUNT)
	var after := mastery_level(car_id)
	for lvl in range(before + 1, after + 1):
		_grant_earned_cosmetic("mastery_%s_%d" % [car_id, lvl], "mastery")
		Events.bus().mastery_level.emit(car_id, lvl)
	_save()
	return after


func _grant_earned_cosmetic(id: String, earned_by: String) -> bool:
	var c: Dictionary = catalog.cosmetic(id)
	if c.is_empty() or bool(c.get("sold", true)) or String(c.get("earned_by", "")) != earned_by:
		return false
	if not (profile.data["cosmetics"] as Array).has(id):
		(profile.data["cosmetics"] as Array).append(id)
		wallet.log_only(earned_by, "earned " + id)
	return true


func skill_rank(car_id: String, skill: String) -> int:
	if not _car_has_skill(car_id, skill):
		return 0
	return int((profile.data["skill_ranks"] as Dictionary).get(car_id, {}).get(skill, 1))


func _car_has_skill(car_id: String, skill: String) -> bool:
	return catalog.roster != null and catalog.roster.ok and catalog.roster.has_car(car_id) \
			and (catalog.roster.car(car_id)["skills"] as Array).has(skill)


# ---------- spending ----------

func price(kind: String, id: String) -> Dictionary:
	match kind:
		"car":
			return {"coins": int(catalog.car(id).get("coins", 0)), "embers": 0}
		"licence":
			return {"coins": 0, "embers": int(catalog.car(id).get("licence_embers", 0))}
		"tuning":
			var parts := id.split(":")
			return {"coins": 0, "embers": catalog.tuning_price(parts[0]) if parts.size() == 2 else 0}
		"cosmetic":
			return {"coins": int(catalog.cosmetic(id).get("coins", 0)), "embers": 0}
		"rank":
			var rp := id.split(":")
			return {"coins": 0, "embers": int(catalog.rank_price(int(rp[2])).get("embers", 0)) if rp.size() == 3 else 0}
		"forged":
			return {"coins": 0, "embers": catalog.forged_price()}
		"upgrade":
			var up := id.split(":")
			var pr: Dictionary = catalog.upgrade_price(up[0], int(up[2])) if up.size() == 3 else {}
			return {"coins": int(pr.get("coins", 0)), "embers": int(pr.get("embers", 0))}
	return {"coins": 0, "embers": 0}


func owns(kind: String, id: String) -> bool:
	match kind:
		"car":
			return (profile.data["owned_cars"] as Array).has(id)
		"licence":
			return (profile.data["licences"] as Array).has(id) or catalog.roster.route_of(id) == "starter"
		"cosmetic":
			return (profile.data["cosmetics"] as Array).has(id)
		"tuning":
			var parts := id.split(":")
			return parts.size() == 2 and bool(profile.data["tuning"].get(parts[0], {}).get(parts[1], {}).get("unlocked", false))
		"rank":
			var rp := id.split(":")
			return rp.size() == 3 and owns("car", rp[0]) and skill_rank(rp[0], rp[1]) >= int(rp[2])
		"forged":
			return (profile.data["forged"] as Array).has(id)
		"upgrade":
			var up := id.split(":")
			return up.size() == 3 and upgrade_stage(up[0], up[1]) >= int(up[2])
	return false


## "" when the item can be bought now, else the reason in plain words.
func why_not(kind: String, id: String) -> String:
	if kind == "skill":
		return "skills come with their car and are never sold"
	if not KINDS.has(kind):
		return "unknown kind"
	var r: RefCounted = catalog.roster
	if r == null or not r.ok:
		return "the roster is not loaded"
	var p := price(kind, id)
	match kind:
		"car", "licence":
			if not r.has_car(id):
				return "unknown car"
			var route: String = r.route_of(id)
			if route != "bought":
				if kind == "car" and owns("car", id):
					return "already yours"
				if route == "starter":
					return "already yours"
				return "not for sale: " + String(r.obtain(id)["text"])
		"cosmetic":
			var c: Dictionary = catalog.cosmetic(id)
			if c.is_empty():
				return "unknown item"
			if not bool(c.get("sold", true)):
				return "not for sale, earned only"
		"tuning":
			var parts := id.split(":")
			if parts.size() != 2 or not r.has_car(parts[0]) \
					or not (catalog.prices["tuning_sliders"] as Array).has(parts[1]):
				return "unknown slider"
			if not owns("car", parts[0]):
				return "you do not own this car"
		"rank":
			var rp := id.split(":")
			var rank := int(rp[2]) if rp.size() == 3 else 0
			if rp.size() != 3 or rank < 2 or rank > 3 or not _car_has_skill(rp[0], rp[1]):
				return "unknown skill rank"
			if not owns("car", rp[0]):
				return "you do not own this car"
			if owns(kind, id):
				return "already yours"
			if skill_rank(rp[0], rp[1]) < rank - 1:
				return "needs Rank %s first" % ("II" if rank == 3 else "I")
			var gate := int(catalog.rank_price(rank).get("mastery", 99))
			if mastery_level(rp[0]) < gate:
				return "needs mastery %d on this car" % gate
		"forged":
			var fp := id.split(":")
			if fp.size() != 2 or not r.has_car(fp[0]) or not catalog.forged_finishes().has(fp[1]):
				return "unknown finish"
			if not owns("car", fp[0]):
				return "you do not own this car"
			if owns(kind, id):
				return "already yours"
			var fg := int((catalog.prices["forged"] as Dictionary).get("mastery", 99))
			if mastery_level(fp[0]) < fg:
				return "needs mastery %d on this car" % fg
		"upgrade":
			var up := id.split(":")
			if up.size() != 3 or not r.has_car(up[0]) or not catalog.upgrade_parts().has(up[1]) or int(up[2]) < 1 or int(up[2]) > 5:
				return "unknown upgrade"
			if not owns("car", up[0]):
				return "you do not own this car"
			if owns(kind, id):
				return "already yours"
			if upgrade_stage(up[0], up[1]) < int(up[2]) - 1:
				return "needs stage %d first" % (int(up[2]) - 1)
	if owns(kind, id):
		return "already yours"
	if kind == "car" and not owns("licence", id):
		return "needs the Ember licence first"
	if wallet.coins() < int(p["coins"]):
		return "not enough coins"
	if wallet.embers() < int(p["embers"]):
		return "not enough Embers"
	return ""


## The one purchase function the shop and garage call. Only ever lowers balances.
func purchase(kind: String, id: String) -> Dictionary:
	var reason := why_not(kind, id)
	if not reason.is_empty():
		return {"ok": false, "reason": reason}
	var p := price(kind, id)
	var dc := -int(p["coins"])
	var de := -int(p["embers"])
	if dc > 0 or de > 0:
		return {"ok": false, "reason": "bad price"}
	if kind == "car":
		if dc != 0 or de != 0:
			if not wallet.apply(dc, de, "purchase", "car " + id):
				return {"ok": false, "reason": wallet.last_error}
		_door = "purchase"
		var g := grant_car(id, "purchase")
		_door = ""
		if not g["ok"]:
			return {"ok": false, "reason": String(g["reason"])}
		return {"ok": true, "reason": ""}
	_add_item(kind, id)
	if dc == 0 and de == 0:
		wallet.log_only("purchase", "%s %s (free)" % [kind, id])
		return {"ok": true, "reason": ""}
	if not wallet.apply(dc, de, "purchase", "%s %s" % [kind, id]):
		_remove_item(kind, id)
		return {"ok": false, "reason": wallet.last_error}
	return {"ok": true, "reason": ""}


func _add_item(kind: String, id: String) -> void:
	match kind:
		"licence":
			(profile.data["licences"] as Array).append(id)
		"cosmetic":
			(profile.data["cosmetics"] as Array).append(id)
		"tuning":
			var parts := id.split(":")
			var t: Dictionary = profile.data["tuning"]
			if not t.has(parts[0]):
				t[parts[0]] = {}
			t[parts[0]][parts[1]] = {"unlocked": true, "value": 0.0}
		"rank":
			var rp := id.split(":")
			var sr: Dictionary = profile.data["skill_ranks"]
			if not sr.has(rp[0]):
				sr[rp[0]] = {}
			sr[rp[0]][rp[1]] = int(rp[2])
		"forged":
			(profile.data["forged"] as Array).append(id)
		"upgrade":
			var up := id.split(":")
			var u: Dictionary = profile.data["upgrades"]
			if not u.has(up[0]):
				u[up[0]] = {}
			u[up[0]][up[1]] = int(up[2])


func _remove_item(kind: String, id: String) -> void:
	match kind:
		"licence":
			(profile.data["licences"] as Array).erase(id)
		"cosmetic":
			(profile.data["cosmetics"] as Array).erase(id)
		"tuning":
			var parts := id.split(":")
			(profile.data["tuning"].get(parts[0], {}) as Dictionary).erase(parts[1])
		"rank":
			var rp := id.split(":")
			(profile.data["skill_ranks"].get(rp[0], {}) as Dictionary)[rp[1]] = int(rp[2]) - 1
		"forged":
			(profile.data["forged"] as Array).erase(id)
		"upgrade":
			var up := id.split(":")
			var u: Dictionary = profile.data["upgrades"]
			if u.has(up[0]):
				u[up[0]][up[1]] = int(up[2]) - 1
				if int(u[up[0]][up[1]]) <= 0:
					(u[up[0]] as Dictionary).erase(up[1])


## The stage (0 to 5) of one upgrade part of a car.
func upgrade_stage(car_id: String, part: String) -> int:
	return clampi(int((profile.data["upgrades"] as Dictionary).get(car_id, {}).get(part, 0)), 0, 5)


## {engine, tyres, brakes, body}: every part's stage, 0 when never bought.
func upgrade_stages(car_id: String) -> Dictionary:
	var out := {}
	for part: String in catalog.upgrade_parts():
		out[part] = upgrade_stage(car_id, part)
	return out


## Buys the next stage of a part (the one purchase function: coins and, from stage 3, Embers).
func buy_upgrade(car_id: String, part: String) -> Dictionary:
	var next := upgrade_stage(car_id, part) + 1
	if next > 5:
		return {"ok": false, "reason": "already yours"}
	var res := purchase("upgrade", "%s:%s:%d" % [car_id, part, next])
	if bool(res["ok"]):
		_save()
	return res


## The rating of a car with its current upgrades (rating/rating.gd, the balance model's lap).
func car_rating(car_id: String) -> int:
	return int(_rating().call("rating", car_id, upgrade_stages(car_id)))


## The stats a race should give this car: its roster stats with the upgrades on. A Balanced race
## passes balanced true and gets the stats back unchanged. base is Roster.car_stats(id) (or the
## event rules' stats for the car).
func race_stats(car_id: String, base: Dictionary, balanced: bool = false) -> Dictionary:
	if balanced or bool(base.get("balanced", false)):
		return base
	return _rating().call("apply_race", base, car_id, upgrade_stages(car_id))


func _rating() -> Script:
	return load("res://games/unleashed/rating/rating.gd") as Script


func set_tuning(car_id: String, slider: String, value: float) -> Dictionary:
	if not owns("tuning", car_id + ":" + slider):
		return {"ok": false, "reason": "slider is locked"}
	profile.data["tuning"][car_id][slider]["value"] = clampf(value, -1.0, 1.0)
	_save()
	return {"ok": true, "reason": ""}


func tuning_value(car_id: String, slider: String) -> float:
	return float(profile.data["tuning"].get(car_id, {}).get(slider, {}).get("value", 0.0))


# ---------- store (simulated; the premium switch is off at launch) ----------

func store_enabled() -> bool:
	return catalog.store_enabled()


## For tests and the owner's build: flips the switch in memory only.
func set_store_enabled(on: bool) -> void:
	(catalog.prices["store"] as Dictionary)["enabled"] = on


## The coin store's shelf. Empty while the store is switched off (the shop shows nothing to buy).
func store_products(include_hidden: bool = false) -> Array:
	if not store_enabled() and not include_hidden:
		return []
	return Store.products(catalog)


func store_grant(product_id: String) -> Dictionary:
	return Store.grant_product(self, product_id, "store_sim", false)


## Used by the store only: gives a sold cosmetic that is part of a product.
func give_cosmetic_from_store(id: String, source: String) -> void:
	if not catalog.cosmetic(id).is_empty() and not owns("cosmetic", id):
		(profile.data["cosmetics"] as Array).append(id)
		wallet.log_only(source, "cosmetic " + id)


# ---------- admin doors ----------

func _admin_mark() -> void:
	profile.data["flags"]["admin_used"] = true


func admin_grant_coins(amount: int) -> bool:
	if amount <= 0:
		return false
	_admin_mark()
	return wallet.apply_admin(amount, 0, "grant coins")


## Test only (design section 6). The one place besides driving that raises Embers.
func admin_grant_embers(amount: int) -> bool:
	if amount <= 0:
		return false
	_admin_mark()
	return wallet.apply_admin(0, amount, "grant Embers")


## Grants any car of the roster, unlock only and Odyssey cars included, through grant_car. Flagged.
func admin_grant_car(car_id: String) -> Dictionary:
	if catalog.roster == null or not catalog.roster.ok or not catalog.roster.has_car(car_id):
		return {"ok": false, "new": false, "reason": "unknown car"}
	_admin_mark()
	_door = "admin"
	var r := grant_car(car_id, "admin")
	_door = ""
	return r


## Owns any item at no cost, skipping prerequisites (a car also gets its licence).
func admin_give_item(kind: String, id: String) -> bool:
	var known := false
	var r: RefCounted = catalog.roster
	match kind:
		"car":
			known = r != null and r.ok and r.has_car(id)
		"licence":
			known = r != null and r.ok and r.route_of(id) == "bought"
		"cosmetic":
			known = not catalog.cosmetic(id).is_empty()
		"tuning":
			var parts := id.split(":")
			known = parts.size() == 2 and r != null and r.ok and r.has_car(parts[0]) \
					and (catalog.prices["tuning_sliders"] as Array).has(parts[1])
	if not known:
		return false
	if kind == "car":
		return bool(admin_grant_car(id)["ok"])
	_admin_mark()
	if not owns(kind, id):
		_add_item(kind, id)
	wallet.log_only("admin", "give %s %s" % [kind, id])
	return true


func admin_set_stars(event_id: String, stars: int) -> bool:
	if not Career.valid_event(event_id):
		return false
	_admin_mark()
	var n := clampi(stars, 0, Career.MAX_STARS)
	profile.data["career"]["stars"][event_id] = n
	wallet.log_only("admin", "set %s stars %d" % [event_id, n])
	return true


func admin_set_district(district: int) -> bool:
	if district < 1 or district > Career.DISTRICTS:
		return false
	_admin_mark()
	profile.data["flags"]["district_override"] = district
	wallet.log_only("admin", "unlock districts up to %d" % district)
	return true


func admin_reset_rivals() -> void:
	_admin_mark()
	profile.data["rivals"] = {}
	wallet.log_only("admin", "reset rival grudges")


## Sets a car's mastery to this many points (any car of the roster, owned or not).
func admin_set_mastery(car_id: String, points: int) -> bool:
	if catalog.roster == null or not catalog.roster.ok or not catalog.roster.has_car(car_id) or points < 0:
		return false
	_admin_mark()
	_set_mastery_points(car_id, points)
	wallet.log_only("admin", "set mastery %s %d" % [car_id, points])
	return true


func admin_set_skill_rank(car_id: String, skill: String, rank: int) -> bool:
	if rank < 1 or rank > 3 or not _car_has_skill(car_id, skill):
		return false
	_admin_mark()
	var sr: Dictionary = profile.data["skill_ranks"]
	if not sr.has(car_id):
		sr[car_id] = {}
	sr[car_id][skill] = rank
	wallet.log_only("admin", "set rank %s %s %d" % [car_id, skill, rank])
	return true


## Sets an unlock counter (profile.data.unlocks): knockout_wins (int), d4_finale_won (bool),
## mastery10_cars and settled_drivers (an Array of ids). The unlock tracker grants on its next check_all.
func admin_set_unlock_counter(counter: String, value: Variant) -> bool:
	var u: Dictionary = profile.data["unlocks"]
	match counter:
		"knockout_wins":
			if typeof(value) != TYPE_INT or int(value) < 0:
				return false
			u[counter] = int(value)
		"d4_finale_won":
			if typeof(value) != TYPE_BOOL:
				return false
			u[counter] = value
		"mastery10_cars", "settled_drivers":
			if typeof(value) != TYPE_ARRAY:
				return false
			var clean := []
			for item in value:
				if typeof(item) == TYPE_STRING and not clean.has(item):
					clean.append(item)
			u[counter] = clean
		_:
			return false
	_admin_mark()
	wallet.log_only("admin", "set unlock %s" % counter)
	return true


## Opens the Odyssey Window of this car now, for 7 days or until admin_close_window.
func admin_open_window(car_id: String) -> bool:
	var cal := _cal()
	if cal == null or catalog.roster == null or catalog.roster.route_of(car_id) != "odyssey":
		return false
	var cfg := _cfg(cal)
	if cfg.is_empty() or not (cfg["cars"] as Array).has(car_id):
		return false
	var now := _clock_unix(cal)
	var base := int(cal.call("status", cfg, now).get("window_number", 0))
	base = maxi(base, 0)
	var n := -1
	for k in range((cfg["cars"] as Array).size()):
		if String(cal.call("car_of_window", cfg, base + k)) == car_id:
			n = base + k
			break
	if n < 0:
		return false
	_admin_mark()
	profile.data["flags"]["admin_window"] = {"n": n, "car": car_id, "until": now + WINDOW_DAYS_ADMIN * SECONDS_PER_DAY}
	wallet.log_only("admin", "open Odyssey Window for %s" % car_id)
	Events.bus().odyssey_window.emit(car_id, true)
	return true


func admin_close_window() -> bool:
	var win: Variant = profile.data["flags"].get("admin_window")
	if typeof(win) != TYPE_DICTIONARY:
		return false
	profile.data["flags"].erase("admin_window")
	_admin_mark()
	wallet.log_only("admin", "close Odyssey Window")
	Events.bus().odyssey_window.emit(String(win.get("car", "")), false)
	return true


## Marks one trial done (through the calendar, as if its window were open). No trial pay. Grants the
## car when it was the last one.
func admin_mark_trial(car_id: String, trial_id: String) -> bool:
	var cal := _cal()
	if cal == null:
		return false
	var cfg := _cfg(cal)
	if cfg.is_empty() or not (cfg["cars"] as Array).has(car_id):
		return false
	_admin_mark()
	var st: Dictionary = _forced_status_for(cal, cfg, car_id)
	var res: Dictionary = cal.call("complete_trial", profile.data["calendar"], cfg, st, car_id, trial_id, Callable(self, "_admin_grant_callable"))
	wallet.log_only("admin", "mark trial %s (%s)" % [trial_id, "ok" if res["ok"] else String(res["reason"])])
	return bool(res["ok"])


## Marks all five trials of a car done and grants the car (flagged, through grant_car).
func admin_finish_odyssey(car_id: String) -> bool:
	var cal := _cal()
	if cal == null:
		return false
	var cfg := _cfg(cal)
	if cfg.is_empty() or not (cfg["cars"] as Array).has(car_id):
		return false
	_admin_mark()
	var ok: bool = bool(cal.call("admin_finish_car", profile.data["calendar"], cfg, car_id, Callable(self, "_admin_grant_callable")))
	wallet.log_only("admin", "finish Odyssey %s (%s)" % [car_id, "granted" if ok else "not granted"])
	return ok


func _admin_grant_callable(car_id: String) -> bool:
	return bool(admin_grant_car(car_id)["ok"])


func _forced_status_for(cal: Script, cfg: Dictionary, car_id: String) -> Dictionary:
	var now := _clock_unix(cal)
	var base := maxi(int(cal.call("status", cfg, now).get("window_number", 0)), 0)
	for k in range((cfg["cars"] as Array).size()):
		if String(cal.call("car_of_window", cfg, base + k)) == car_id:
			return cal.call("admin_status", cfg, now, base + k)
	return cal.call("status", cfg, now)


## Moves the calendar clock by whole days (test aid, -3650..3650).
func admin_clock_offset(days: int) -> bool:
	if _cal() == null or days < -3650 or days > 3650:
		return false
	_admin_mark()
	profile.data["flags"]["clock_offset_days"] = days
	wallet.log_only("admin", "clock offset %d days" % days)
	return true


## Forgets all calendar progress, the admin window and the clock offset.
func admin_reset_calendar() -> bool:
	var cal := _cal()
	if cal == null:
		return false
	_admin_mark()
	cal.call("admin_reset", profile.data["calendar"])
	profile.data["flags"].erase("admin_window")
	profile.data["flags"].erase("clock_offset_days")
	profile.data["claims"]["trials"] = []
	wallet.log_only("admin", "reset calendar")
	return true


func admin_store_grant(product_id: String) -> Dictionary:
	_admin_mark()
	var r: Dictionary = Store.grant_product(self, product_id, "store_sim", true)
	wallet.log_only("admin", "simulated store purchase %s (%s)" % [product_id, "ok" if r["ok"] else r["reason"]])
	return r


## Wipes every Unleashed save slot and starts a new profile that remembers admin use.
func admin_reset_game() -> bool:
	var ok: bool = profile.erase_saves()
	profile.reset_to_fresh()
	_admin_mark()
	wallet.log_only("admin", "reset game")
	return ok


func _save() -> void:
	if wallet.autosave:
		profile.save()
