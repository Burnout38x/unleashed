extends RefCounted
## Challenge calendar and Odyssey Windows (design section 6A), pure logic.
## All time is UTC. Nothing here reads the clock except now_unix(); every other
## function takes the time it should use, so tests and the admin panel can
## give any date. Functions are static; refer to this script by path.
##
##   const Cal := preload("res://games/unleashed/calendar/calendar.gd")
##   var cfg := Cal.load_config()                      # {ok, config, error}
##   var seen := Cal.observe(state, Cal.now_unix(), session)   # clock rules
##   var st := Cal.status(cfg.config, seen.unix)       # what is open now
##   Cal.complete_trial(state, cfg.config, st, car, trial_id, grant_callable)
##
## Progress state is a plain dictionary kept in profile key "calendar":
##   {"format": 1, "last_seen_day": int, "cars": {car_id: {"done": [trial ids],
##    "granted": bool}}, "flags": {"clock_jump": bool, "forced_progress": bool}}
## Functions that take `state` change it in place.

const Data := preload("res://games/unleashed/core/data.gd")
const CONFIG_PATH := "res://games/unleashed/calendar/data/odyssey.json"
const TRIALS_PATH := "res://games/unleashed/calendar/data/trials.json"
const STATE_FORMAT := 1
const SECONDS_PER_DAY := 86400
## A forward jump this big inside one play session sets flags.clock_jump.
const JUMP_FLAG_DAYS := 3

static var _cached: Dictionary = {}


# ---- date maths (proleptic Gregorian, days since 1970-01-01) ----

static func days_from_civil(y: int, m: int, d: int) -> int:
	var yy := y - (1 if m <= 2 else 0)
	var era := floori(float(yy) / 400.0)
	var yoe := yy - era * 400
	var mp := (m + 9) % 12
	var doy := (153 * mp + 2) / 5 + d - 1
	var doe := yoe * 365 + yoe / 4 - yoe / 100 + doy
	return era * 146097 + doe - 719468


static func civil_from_days(z: int) -> Dictionary:
	var zz := z + 719468
	var era := floori(float(zz) / 146097.0)
	var doe := zz - era * 146097
	var yoe := (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
	var y := yoe + era * 400
	var doy := doe - (365 * yoe + yoe / 4 - yoe / 100)
	var mp := (5 * doy + 2) / 153
	var d := doy - (153 * mp + 2) / 5 + 1
	var m := mp + (3 if mp < 10 else -9)
	if m <= 2:
		y += 1
	return {"year": y, "month": m, "day": d}


static func day_to_string(day: int) -> String:
	var c := civil_from_days(day)
	return "%04d-%02d-%02d" % [c.year, c.month, c.day]


## Day number from "YYYY-MM-DD", or INT64 min when the text is not a date.
static func parse_date(text: String) -> int:
	var parts := text.split("-")
	if parts.size() != 3 or not (parts[0].is_valid_int() and parts[1].is_valid_int() and parts[2].is_valid_int()):
		return -9223372036854775808
	var y := int(parts[0])
	var m := int(parts[1])
	var d := int(parts[2])
	if m < 1 or m > 12 or d < 1 or d > 31:
		return -9223372036854775808
	var day := days_from_civil(y, m, d)
	if day_to_string(day) != text:
		return -9223372036854775808
	return day


static func unix_from_date(y: int, m: int, d: int, hh: int = 0, mm: int = 0, ss: int = 0) -> int:
	return days_from_civil(y, m, d) * SECONDS_PER_DAY + hh * 3600 + mm * 60 + ss


## UTC day number of a unix time (floors, also before 1970).
static func day_of(unix: int) -> int:
	return floori(float(unix) / float(SECONDS_PER_DAY))


## The one thin place that reads the real clock. UTC unix seconds.
static func now_unix() -> int:
	return int(Time.get_unix_time_from_system())


# ---- configuration ----

## Loads and validates odyssey.json and trials.json. Returns {ok, config, error}.
## config: {epoch_day, cycle_days, window_days, encore_start_day, encore_days,
## encore_min_trials, trials_per_car, cars: [ids], trials: {car: [trial dicts]}}.
static func load_config(config_path: String = CONFIG_PATH, trials_path: String = TRIALS_PATH) -> Dictionary:
	var r := Data.load_json(config_path, 16384)
	if not r.ok:
		return _cfg_fail(r.error)
	return build_config(r.data, _load_trials(trials_path))


static func _load_trials(path: String) -> Variant:
	var t := Data.load_json(path, 65536)
	return t.data if t.ok else null


## Same as load_config, from dictionaries already in memory (used by tests).
static func build_config(raw: Dictionary, trials: Variant) -> Dictionary:
	var problem := Data.check_schema(raw, {
		"epoch": TYPE_STRING, "cycle_days": TYPE_INT, "window_days": TYPE_INT,
		"encore_start_day": TYPE_INT, "encore_days": TYPE_INT, "encore_min_trials": TYPE_INT,
		"trials_per_car": TYPE_INT, "cars": TYPE_ARRAY})
	if problem != "":
		return _cfg_fail("odyssey.json: " + problem)
	if typeof(trials) != TYPE_DICTIONARY:
		return _cfg_fail("trials.json could not be read")
	var epoch := parse_date(raw.epoch)
	if epoch == -9223372036854775808:
		return _cfg_fail("odyssey.json: epoch is not a date")
	var cyc: int = raw.cycle_days
	var win: int = raw.window_days
	var es: int = raw.encore_start_day
	var ed: int = raw.encore_days
	var per: int = raw.trials_per_car
	if win < 1 or win >= cyc:
		return _cfg_fail("odyssey.json: window_days must be at least 1 and less than cycle_days")
	if es < win or ed < 1 or es + ed > cyc:
		return _cfg_fail("odyssey.json: the encore must sit after the window and inside the cycle")
	if per < 1 or raw.encore_min_trials < 1 or raw.encore_min_trials > per:
		return _cfg_fail("odyssey.json: trial counts are out of range")
	var cars: Array = raw.cars
	if cars.is_empty():
		return _cfg_fail("odyssey.json: cars is empty")
	var seen := {}
	for c: Variant in cars:
		if typeof(c) != TYPE_STRING or (c as String) == "" or seen.has(c):
			return _cfg_fail("odyssey.json: cars must be unique non-empty strings")
		seen[c] = true
	var out_trials := {}
	var trial_ids := {}
	for c: String in cars:
		if not (trials as Dictionary).has(c) or typeof(trials[c]) != TYPE_ARRAY:
			return _cfg_fail("trials.json: no trial list for car %s" % c)
		var list: Array = trials[c]
		if list.size() != per:
			return _cfg_fail("trials.json: car %s needs %d trials, has %d" % [c, per, list.size()])
		for t: Variant in list:
			var p := Data.check_schema(t, {"id": TYPE_STRING, "title": TYPE_STRING, "goal": TYPE_DICTIONARY})
			if p != "":
				return _cfg_fail("trials.json (%s): %s" % [c, p])
			if (t.id as String) == "" or trial_ids.has(t.id):
				return _cfg_fail("trials.json: trial id %s is empty or repeated" % t.id)
			if (t.goal as Dictionary).is_empty() or typeof(t.goal.get("mode", null)) != TYPE_STRING:
				return _cfg_fail("trials.json: trial %s needs a goal with a mode" % t.id)
			trial_ids[t.id] = true
		out_trials[c] = list.duplicate(true)
	return {"ok": true, "error": "", "config": {
		"epoch_day": epoch, "cycle_days": cyc, "window_days": win,
		"encore_start_day": es, "encore_days": ed, "encore_min_trials": raw.encore_min_trials,
		"trials_per_car": per, "cars": cars.duplicate(), "trials": out_trials}}


static func _cfg_fail(msg: String) -> Dictionary:
	return {"ok": false, "error": msg, "config": {}}


## Config from the shipped files, loaded once. Returns {ok, config, error}.
static func default_config() -> Dictionary:
	if _cached.is_empty() or not _cached.get("ok", false):
		_cached = load_config()
	return _cached


# ---- schedule ----

static func car_of_window(cfg: Dictionary, n: int) -> String:
	var cars: Array = cfg.cars
	return cars[posmod(n, cars.size())]


## First day (number) of window n.
static func window_start_day(cfg: Dictionary, n: int) -> int:
	return int(cfg.epoch_day) + n * int(cfg.cycle_days)


## Deterministic seed for the track variants of window n (the same on every device).
static func variant_seed(n: int) -> int:
	var x := (n + 1) * 2654435761 + 0x9E3779B9
	x = (x ^ (x >> 15)) * 2246822519 & 0x7fffffff
	x = (x ^ (x >> 13)) * 3266489917 & 0x7fffffff
	return (x ^ (x >> 16)) & 0x7fffffff


## Which of `count` track variants trial `trial_index` uses in window n.
static func variant_index(n: int, trial_index: int, count: int) -> int:
	if count <= 1:
		return 0
	return (variant_seed(n) + trial_index * 7919) % count


## What the calendar says at a unix time (UTC). Dictionary keys:
##   forced false, day, date, phase ("before_start", "window", "between", "encore"),
##   cycle (-1 before the first), window_number (-1 when none), day_in_cycle,
##   car (the window's car; "" outside a window), encore_cars (all cars during an
##   Encore, else []), days_remaining (whole days left in a window or Encore,
##   counting today: 7 on its first day, 1 on its last; 0 otherwise),
##   seconds_remaining (to the end of the window or Encore, else 0),
##   next_window {number, car, start_day, date, days_until, seed}.
static func status(cfg: Dictionary, unix: int) -> Dictionary:
	var day := day_of(unix)
	var rel := day - int(cfg.epoch_day)
	var out := {"forced": false, "day": day, "date": day_to_string(day), "phase": "before_start",
		"cycle": -1, "window_number": -1, "day_in_cycle": -1, "car": "", "encore_cars": [],
		"days_remaining": 0, "seconds_remaining": 0}
	var next_n := 0
	if rel >= 0:
		var cyc: int = cfg.cycle_days
		var c := rel / cyc
		var dic := rel % cyc
		out.cycle = c
		out.window_number = c
		out.day_in_cycle = dic
		next_n = c + 1
		var end_day := 0
		if dic < int(cfg.window_days):
			out.phase = "window"
			out.car = car_of_window(cfg, c)
			end_day = window_start_day(cfg, c) + int(cfg.window_days)
		elif dic >= int(cfg.encore_start_day) and dic < int(cfg.encore_start_day) + int(cfg.encore_days):
			out.phase = "encore"
			out.encore_cars = (cfg.cars as Array).duplicate()
			end_day = window_start_day(cfg, c) + int(cfg.encore_start_day) + int(cfg.encore_days)
		else:
			out.phase = "between"
		if end_day > 0:
			out.days_remaining = end_day - day
			out.seconds_remaining = end_day * SECONDS_PER_DAY - unix
	out.next_window = window_info(cfg, next_n, day)
	return out


static func window_info(cfg: Dictionary, n: int, from_day: int) -> Dictionary:
	var sd := window_start_day(cfg, n)
	return {"number": n, "car": car_of_window(cfg, n), "start_day": sd, "date": day_to_string(sd),
		"days_until": sd - from_day, "seed": variant_seed(n)}


## The next `count` windows that start after the given unix time.
static func upcoming_windows(cfg: Dictionary, unix: int, count: int) -> Array:
	var day := day_of(unix)
	var rel := day - int(cfg.epoch_day)
	var first := 0 if rel < 0 else rel / int(cfg.cycle_days) + 1
	var out: Array = []
	for i in count:
		out.append(window_info(cfg, first + i, day))
	return out


## Admin hook: a status as if window n were open now. Flagged forced.
static func forced_status(cfg: Dictionary, n: int, unix: int) -> Dictionary:
	var out := status(cfg, unix)
	var days: int = cfg.window_days
	out.forced = true
	out.phase = "window"
	out.window_number = n
	out.cycle = n
	out.day_in_cycle = 0
	out.car = car_of_window(cfg, n)
	out.encore_cars = []
	out.days_remaining = days
	out.seconds_remaining = days * SECONDS_PER_DAY
	return out


## Admin hook. Real clock by default; override_unix >= 0 pretends it is that
## time; forced_window >= 0 opens that window number whatever the date.
static func admin_status(cfg: Dictionary, override_unix: int = -1, forced_window: int = -1) -> Dictionary:
	var t := now_unix() if override_unix < 0 else override_unix
	if forced_window >= 0:
		return forced_status(cfg, forced_window, t)
	return status(cfg, t)


# ---- progress state ----

static func new_state() -> Dictionary:
	return {"format": STATE_FORMAT, "last_seen_day": 0, "cars": {},
		"flags": {"clock_jump": false, "forced_progress": false}}


## Repairs a loaded dictionary (wrong types, missing keys) without losing finished
## trials. Unknown trial ids are kept: they may belong to a newer game version.
static func normalize(raw: Variant) -> Dictionary:
	var out := new_state()
	if typeof(raw) != TYPE_DICTIONARY:
		return out
	var d: Dictionary = Data.ints_restored(raw)
	if typeof(d.get("last_seen_day", null)) == TYPE_INT:
		out.last_seen_day = d.last_seen_day
	if typeof(d.get("cars", null)) == TYPE_DICTIONARY:
		for car: Variant in d.cars:
			var e: Variant = d.cars[car]
			if typeof(car) != TYPE_STRING or typeof(e) != TYPE_DICTIONARY:
				continue
			var done: Array = []
			if typeof(e.get("done", null)) == TYPE_ARRAY:
				for t: Variant in e.done:
					if typeof(t) == TYPE_STRING and not done.has(t):
						done.append(t)
			var rep: Array = []
			if typeof(e.get("repeat", null)) == TYPE_ARRAY:
				for t2: Variant in e.repeat:
					if typeof(t2) == TYPE_STRING and not rep.has(t2):
						rep.append(t2)
			var entry := {"done": done, "granted": e.get("granted", false) == true}
			if not rep.is_empty():
				entry["repeat"] = rep
			if typeof(e.get("repeats", null)) == TYPE_INT and int(e.repeats) > 0:
				entry["repeats"] = int(e.repeats)
			out.cars[car] = entry
	if typeof(d.get("flags", null)) == TYPE_DICTIONARY:
		out.flags.clock_jump = d.flags.get("clock_jump", false) == true
		out.flags.forced_progress = d.flags.get("forced_progress", false) == true
	return out


static func done_trials(state: Dictionary, car: String) -> Array:
	var e: Variant = (state.get("cars", {}) as Dictionary).get(car, null)
	return (e.done as Array).duplicate() if e != null else []


static func is_granted(state: Dictionary, car: String) -> bool:
	var e: Variant = (state.get("cars", {}) as Dictionary).get(car, null)
	return e != null and e.granted == true


## Clock rules. Call with the real unix time each time the game looks at the
## calendar. session: {"start_day": int, "running_seconds": int} (the day the
## session began and how long it has run), or {} when unknown. Returns
##   {unix, day, clock_back, clock_jump}
## unix is what the rest of the code should use: a clock that went back is held
## at last_seen_day (nothing reopens, nothing is lost); a clock that went
## forward is accepted and last_seen_day moves on.
static func observe(state: Dictionary, unix: int, session: Dictionary = {}) -> Dictionary:
	var day := day_of(unix)
	var last: int = state.get("last_seen_day", 0)
	var back := day < last
	var jump := false
	if back:
		unix = last * SECONDS_PER_DAY
		day = last
	else:
		if session.has("start_day"):
			var played_days := int(session.get("running_seconds", 0)) / SECONDS_PER_DAY
			if day - int(session.start_day) - played_days >= JUMP_FLAG_DAYS:
				jump = true
				state.flags.clock_jump = true
		state.last_seen_day = day
	return {"unix": unix, "day": day, "clock_back": back, "clock_jump": jump}


## Trials finished in the current repeat run of a car already earned (all five again, section 6).
static func repeat_trials(state: Dictionary, car: String) -> Array:
	var e: Variant = (state.get("cars", {}) as Dictionary).get(car, null)
	return (e.get("repeat", []) as Array).duplicate() if e != null else []


## How many times a repeat run of this car has been completed.
static func repeat_count(state: Dictionary, car: String) -> int:
	var e: Variant = (state.get("cars", {}) as Dictionary).get(car, null)
	return int(e.get("repeats", 0)) if e != null else 0


## Can this car's trials be driven under `st` (a status)? Returns {open, via}
## where via is "window", "encore", "forced", "repeat" (car already earned) or "".
static func trials_open(state: Dictionary, cfg: Dictionary, st: Dictionary, car: String) -> Dictionary:
	if not (cfg.cars as Array).has(car):
		return {"open": false, "via": ""}
	if is_granted(state, car):
		# An earned car can be run again in its own window (not the Encore): all five pay the repeat reward.
		if st.phase == "window" and st.car == car:
			return {"open": true, "via": "repeat"}
		return {"open": false, "via": ""}
	if st.phase == "window" and st.car == car:
		return {"open": true, "via": "forced" if st.forced else "window"}
	if st.phase == "encore" and done_trials(state, car).size() >= int(cfg.encore_min_trials):
		return {"open": true, "via": "encore"}
	return {"open": false, "via": ""}


## Records a finished trial. grant: Callable(car_id) -> bool (false = could not
## grant now; it is tried again by retry_grants). Returns
##   {ok, reason, newly_done, granted_now, done_count}
## reason is "" when accepted, else "unknown_car", "unknown_trial", "closed".
## A trial already finished is ok with newly_done false.
static func complete_trial(state: Dictionary, cfg: Dictionary, st: Dictionary, car: String, trial_id: String, grant: Callable) -> Dictionary:
	var res := {"ok": false, "reason": "", "newly_done": false, "granted_now": false, "done_count": 0}
	if not (cfg.cars as Array).has(car):
		res.reason = "unknown_car"
		return res
	var known := false
	for t: Dictionary in cfg.trials[car]:
		if t.id == trial_id:
			known = true
	if not known:
		res.reason = "unknown_trial"
		return res
	var cars: Dictionary = state.cars
	if is_granted(state, car):
		return _complete_repeat(state, cfg, st, car, trial_id, grant, res)
	var already := done_trials(state, car).has(trial_id)
	if not already:
		if not trials_open(state, cfg, st, car).open:
			res.reason = "closed"
			res.done_count = done_trials(state, car).size()
			return res
		if not cars.has(car):
			cars[car] = {"done": [], "granted": false}
		cars[car].done.append(trial_id)
		res.newly_done = true
		if st.forced:
			state.flags.forced_progress = true
	res.ok = true
	res.done_count = done_trials(state, car).size()
	res.granted_now = _try_grant(state, cfg, car, grant)
	return res


## A trial of a car already earned. The run is kept in the car's "repeat" list; when all five
## are in it, grant(car) is called again (the economy pays the repeat reward for an owned car),
## the run is cleared and "repeats" goes up. Result adds repeat_done.
static func _complete_repeat(state: Dictionary, cfg: Dictionary, st: Dictionary, car: String, trial_id: String, grant: Callable, res: Dictionary) -> Dictionary:
	var e: Dictionary = state.cars[car]
	var run: Array = e.get("repeat", [])
	res["repeat_done"] = false
	var full: bool = run.size() >= (cfg.trials[car] as Array).size()
	if not run.has(trial_id) and not full:
		if not trials_open(state, cfg, st, car).open:
			res.reason = "closed"
			res.done_count = run.size()
			return res
		run.append(trial_id)
		res.newly_done = true
		if st.forced:
			state.flags.forced_progress = true
	e["repeat"] = run
	res.ok = true
	res.done_count = run.size()
	if run.size() >= (cfg.trials[car] as Array).size():
		var paid := true
		if grant.is_valid():
			var r: Variant = grant.call(car)
			paid = not (typeof(r) == TYPE_BOOL and r == false)
		if paid:
			e["repeat"] = []
			e.erase("repeat")
			e["repeats"] = int(e.get("repeats", 0)) + 1
			res.repeat_done = true
			res.done_count = (cfg.trials[car] as Array).size()
	return res


## Gives every car whose trials are all done but not yet granted another try
## (for example when the grant failed earlier). Returns the car ids granted now.
static func retry_grants(state: Dictionary, cfg: Dictionary, grant: Callable) -> Array:
	var out: Array = []
	for car: String in cfg.cars:
		if _try_grant(state, cfg, car, grant):
			out.append(car)
	return out


static func _try_grant(state: Dictionary, cfg: Dictionary, car: String, grant: Callable) -> bool:
	if is_granted(state, car) or not state.cars.has(car):
		return false
	for t: Dictionary in cfg.trials[car]:
		if not (state.cars[car].done as Array).has(t.id):
			return false
	if grant.is_valid():
		var r: Variant = grant.call(car)
		if typeof(r) == TYPE_BOOL and r == false:
			return false
	state.cars[car].granted = true
	return true


## Admin: mark a car's trials done and grant it (through `grant`).
static func admin_finish_car(state: Dictionary, cfg: Dictionary, car: String, grant: Callable) -> bool:
	if not (cfg.cars as Array).has(car):
		return false
	if not state.cars.has(car):
		state.cars[car] = {"done": [], "granted": false}
	for t: Dictionary in cfg.trials[car]:
		if not (state.cars[car].done as Array).has(t.id):
			state.cars[car].done.append(t.id)
	state.flags.forced_progress = true
	return _try_grant(state, cfg, car, grant)


## Admin: forget all calendar progress.
static func admin_reset(state: Dictionary) -> void:
	var fresh := new_state()
	state.clear()
	state.merge(fresh)
