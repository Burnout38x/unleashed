extends RefCounted
## The Daily Run (DESIGN.md section 5): one event built from the date, the same for everyone with no
## network, driven in a loaner car of the day (Common to Legendary, unlock-only cars too, as a taste).
## Pays once a day through the economy (earn_daily_run(date), 500 coins and 10 Embers). The day comes
## from calendar/calendar.gd observe(): a clock turned back holds at the last day seen, so turning it
## back neither replays the day nor pays twice; a clock turned forward moves on to the new day.
## Nothing here reads a random generator or the clock except now().
##
##   var day := DailyRun.today(profile.data["calendar"], DailyRun.now(), session)   # the observed day number
##   var ev := DailyRun.event(day)            # {day, date, track, laps, difficulty, opponents, car, seed}
##   var cfg := DailyRun.config(ev)           # the Race.start() dictionary
##   var c := DailyRun.card(profile.data, ev, unix)   # for the menu card
##   var paid := DailyRun.settle(economy, cfg, results)

const Cal := preload("res://games/unleashed/calendar/calendar.gd")
const Roster := preload("res://games/unleashed/roster/roster.gd")

const TRACKS := ["saltline", "lowtide"]
const LAPS := [2, 3, 3]
const DIFFICULTIES := ["rookie", "pro", "pro", "legend"]
const OPPONENTS := 5
const LEVELS := ["common", "rare", "epic", "legendary"]
const SALT := 0x5eed


static func now() -> int:
	return Cal.now_unix()


## The observed day number for a calendar state (profile "calendar"); keeps the clock rules.
static func today(calendar_state: Dictionary, unix: int, session: Dictionary = {}) -> int:
	return int(Cal.observe(calendar_state, unix, session)["day"])


static func mix(day: int, salt: int) -> int:
	var x := (day * 2654435761 + salt * 40503 + SALT) & 0xFFFFFFFF
	x = ((x ^ (x >> 15)) * 2246822519) & 0xFFFFFFFF
	x = ((x ^ (x >> 13)) * 3266489917) & 0xFFFFFFFF
	return (x ^ (x >> 16)) & 0xFFFFFFFF


## Every car a daily may lend, in roster order.
static func loaners(roster: RefCounted = null) -> Array:
	var r: RefCounted = roster if roster != null else Roster.shared()
	var out: Array = []
	for id: String in r.call("ids"):
		if str(r.call("level_of", id)) in LEVELS:
			out.append(id)
	return out


static func car_of_day(day: int, roster: RefCounted = null) -> String:
	var pool := loaners(roster)
	if pool.is_empty():
		return "blade"
	# Even days draw from the even places of the roster, odd days from the odd ones: never the same car twice running.
	var half := maxi(pool.size() / 2, 1)
	var i := mini(2 * (mix(day, 1) % half) + (day & 1), pool.size() - 1)
	return str(pool[i])


static func event(day: int, roster: RefCounted = null) -> Dictionary:
	return {"day": day, "date": Cal.day_to_string(day), "track": TRACKS[mix(day, 2) % TRACKS.size()],
			"laps": LAPS[mix(day, 3) % LAPS.size()], "difficulty": DIFFICULTIES[mix(day, 4) % DIFFICULTIES.size()],
			"opponents": OPPONENTS, "car": car_of_day(day, roster), "seed": int(mix(day, 5) % 1000000) + 1}


static func config(ev: Dictionary) -> Dictionary:
	return {"mode": "circuit", "layout": "laps", "laps": ev["laps"], "difficulty": ev["difficulty"], "track": ev["track"],
			"seed": ev["seed"], "player_car": ev["car"], "player_loaner": true, "grid": int(ev["opponents"]) + 1,
			"fairness": "open", "skills": "on", "event_type": "daily", "event_id": "daily-" + str(ev["date"]), "gadgets": true}


const MONTHS := ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]


## "2026-12-13" as "13 December".
static func date_text(date: String) -> String:
	var p := date.split("-")
	if p.size() != 3:
		return date
	return "%d %s" % [int(p[2]), MONTHS[clampi(int(p[1]) - 1, 0, 11)]]


## The days in a row the Daily Run has been driven, as of `day` (a missed day is a quiet fresh start, never a penalty):
## {streak, driven_today, alive (the run reaches yesterday or today), total}.
static func streak_of(profile_data: Dictionary, day: int) -> Dictionary:
	var d: Dictionary = profile_data.get("daily", {})
	var last := int(d.get("streak_day", -10))
	var n := int(d.get("streak", 0))
	var alive := n > 0 and last >= day - 1 and last <= day
	return {"streak": n if alive else 0, "driven_today": last == day and n > 0, "alive": alive, "total": int(d.get("total", 0))}


## Counts a paid day (once per day: settle calls it only on the day's first finish).
static func bump_streak(profile_data: Dictionary, day: int) -> void:
	var d: Dictionary = profile_data["daily"]
	var last := int(d.get("streak_day", -10))
	if last == day:
		return
	d["streak"] = int(d.get("streak", 0)) + 1 if last == day - 1 else 1
	d["streak_day"] = day
	d["total"] = int(d.get("total", 0)) + 1


## What tomorrow's loaner will be called on the card: only its level, the car stays under cover.
static func tomorrow(day: int, roster: RefCounted = null) -> Dictionary:
	var r: RefCounted = roster if roster != null else Roster.shared()
	var id := car_of_day(day + 1, roster)
	return {"level": str(r.call("level_of", id)), "drive": str((r.call("car", id) as Dictionary).get("drive_type", "wheels"))}


static func is_done(profile_data: Dictionary, date: String) -> bool:
	return str((profile_data.get("daily", {}) as Dictionary).get("run_date", "")) == date


## Seconds from unix to the next UTC midnight.
static func resets_in(unix: int) -> int:
	return Cal.SECONDS_PER_DAY - (unix % Cal.SECONDS_PER_DAY)


static func reset_text(unix: int) -> String:
	var s := resets_in(unix)
	var h := s / 3600
	var m := (s % 3600) / 60
	return "%d h %02d min" % [h, m] if h > 0 else "%d min" % maxi(m, 1)


## What the menu card shows.
static func card(profile_data: Dictionary, ev: Dictionary, unix: int, roster: RefCounted = null) -> Dictionary:
	var r: RefCounted = roster if roster != null else Roster.shared()
	var car: Dictionary = r.call("car", str(ev["car"]))
	return {"title": "Daily Run", "date": ev["date"], "track": ev["track"], "laps": ev["laps"], "difficulty": ev["difficulty"],
			"car": str(ev["car"]), "car_name": str(car.get("name", ev["car"])), "level": str(car.get("level", "")),
			"drive": str(car.get("drive_type", "wheels")), "route": str(car.get("route", "")),
			"done": is_done(profile_data, str(ev["date"])), "resets": reset_text(unix),
			"streak": streak_of(profile_data, int(ev["day"])), "tomorrow": tomorrow(int(ev["day"]), roster),
			"date_text": date_text(str(ev["date"])),
			"flag": bool(((profile_data.get("calendar", {}) as Dictionary).get("flags", {}) as Dictionary).get("clock_jump", false))}


## Pays a finished daily race once. Returns {paid, coins, embers, already, finished}.
static func settle(economy: RefCounted, cfg: Dictionary, results: Dictionary) -> Dictionary:
	var out := {"paid": false, "coins": 0, "embers": 0, "already": false, "finished": false}
	if economy == null or str(cfg.get("event_type", "")) != "daily":
		return out
	var date := str(cfg.get("event_id", "")).trim_prefix("daily-")
	var me := {}
	for row: Variant in results.get("rows", []):
		if row is Dictionary and bool((row as Dictionary).get("player", false)):
			me = row
	out["finished"] = not me.is_empty() and bool(me.get("finished", false))
	if not out["finished"]:
		return out
	if is_done((economy.get("profile") as RefCounted).get("data"), date):
		out["already"] = true
		return out
	var r: Dictionary = economy.call("earn_daily_run", date)
	out["coins"] = int(r.get("coins", 0))
	out["embers"] = int(r.get("embers", 0))
	out["paid"] = out["coins"] > 0 or out["embers"] > 0
	bump_streak((economy.get("profile") as RefCounted).get("data"), Cal.parse_date(date))
	return out
