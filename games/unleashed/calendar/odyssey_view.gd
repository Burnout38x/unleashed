extends RefCounted
## What the Odyssey screen and the main menu banner show (slice S19), as plain
## data. Pure: no nodes, no clock. Every function is given the time it should
## use, so the same code answers a test, the admin panel and the real screen.
##
##   const View := preload("res://games/unleashed/calendar/odyssey_view.gd")
##   var v := View.view(cfg, state, status, unix, {"eligible": true, "bias_minutes": 60})
##   v.cars[0].countdown_unix      the instant (UTC unix seconds) the car's clock counts to
##   View.countdown_words(View.seconds_left(v.cars[0], now_unix))
##
## Time zones: every countdown is a difference of two UTC instants, so it is the
## same number of seconds on every device. The device's zone only changes the
## local wall-clock text (when_text), never the countdown.

const Cal := preload("res://games/unleashed/calendar/calendar.gd")

const MONTHS := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
## Index: weekday number with Sunday 0. Day 0 (1970-01-01) was a Thursday.
const WEEKDAYS := ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
const MODE_NAMES := {"circuit": "Circuit", "knockout": "Knockout", "time_attack": "Time attack",
	"grudge": "Grudge match", "hover_only": "Hover only", "odyssey": "Odyssey race"}
const CAP_NAMES := {"epic": "Epic cap", "legendary": "Legendary cap", "pure": "Pure"}
const DIFFICULTY_NAMES := {"pro": "Pro", "legend": "Legend"}
## Used when the economy's rewards are not given (design section 6: 1,000 coins and 25 Embers a trial).
const DEFAULT_REWARDS := {"trial": {"coins": 1000, "embers": 25}, "all_five": {"embers": 100},
	"repeat": {"coins": 5000, "embers": 150}}
## The career district a player must have cleared to take part (section 6A).
const REQUIRED_DISTRICT := 3


# ---- clock and wording ----

## The time the screen should treat as now: the real time plus any admin offset,
## held at the last day the game saw when the device clock went backwards.
static func clock_unix(state: Dictionary, real_unix: int, offset_days: int = 0) -> int:
	var u := real_unix + offset_days * Cal.SECONDS_PER_DAY
	var last: int = state.get("last_seen_day", 0)
	if Cal.day_of(u) < last:
		u = last * Cal.SECONDS_PER_DAY
	return u


static func weekday_name(day: int) -> String:
	return WEEKDAYS[posmod(day + 4, 7)]


## "Mon 4 Jan"
static func date_text(day: int) -> String:
	var c := Cal.civil_from_days(day)
	return "%s %d %s" % [weekday_name(day), c.day, MONTHS[int(c.month) - 1]]


static func _clock_text(unix: int) -> String:
	var s := posmod(unix, Cal.SECONDS_PER_DAY)
	return "%02d:%02d" % [s / 3600, (s % 3600) / 60]


## "Mon 4 Jan, 00:00 UTC"
static func utc_text(unix: int) -> String:
	return "%s, %s UTC" % [date_text(Cal.day_of(unix)), _clock_text(unix)]


## The same instant on a wall clock bias_minutes from UTC: "Sun 3 Jan, 19:00".
static func local_text(unix: int, bias_minutes: int) -> String:
	var l := unix + bias_minutes * 60
	return "%s, %s" % [date_text(Cal.day_of(l)), _clock_text(l)]


## The instant in UTC and, when the device is not on UTC, on the device's clock.
static func when_text(unix: int, bias_minutes: int) -> String:
	if bias_minutes == 0:
		return utc_text(unix)
	return "%s (%s your time)" % [utc_text(unix), local_text(unix, bias_minutes)]


## {days, hours, minutes, seconds} of a span; a negative span is zero.
static func split(seconds: int) -> Dictionary:
	var s := maxi(seconds, 0)
	return {"days": s / 86400, "hours": (s % 86400) / 3600, "minutes": (s % 3600) / 60, "seconds": s % 60}


static func _plural(n: int, one: String, many: String) -> String:
	return "%d %s" % [n, one if n == 1 else many]


## "5 days, 3 hours", "3 hours, 12 minutes", "12 minutes", "less than a minute", "now".
static func countdown_words(seconds: int) -> String:
	if seconds <= 0:
		return "now"
	var p := split(seconds)
	if p.days > 0:
		var out := _plural(p.days, "day", "days")
		if p.hours > 0:
			out += ", " + _plural(p.hours, "hour", "hours")
		return out
	if p.hours > 0:
		var out2 := _plural(p.hours, "hour", "hours")
		if p.minutes > 0:
			out2 += ", " + _plural(p.minutes, "minute", "minutes")
		return out2
	if p.minutes > 0:
		return _plural(p.minutes, "minute", "minutes")
	return "less than a minute"


## Seconds left on a car view's clock at the given time.
static func seconds_left(car_view: Dictionary, unix: int) -> int:
	return maxi(int(car_view.get("countdown_unix", 0)) - unix, 0)


## "1,000"
static func commas(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return ("-" if n < 0 else "") + s + out


## "Circuit, Epic cap, Pro"
static func goal_line(goal: Dictionary) -> String:
	var parts: Array = []
	parts.append(MODE_NAMES.get(goal.get("mode", ""), str(goal.get("mode", "")).capitalize()))
	if goal.has("cap"):
		parts.append(CAP_NAMES.get(goal.cap, str(goal.cap).capitalize()))
	if goal.has("difficulty"):
		parts.append(DIFFICULTY_NAMES.get(goal.difficulty, str(goal.difficulty).capitalize()))
	return ", ".join(parts)


# ---- schedule helpers ----

## The next window of `car` that starts after `day`: {number, start_day}.
static func next_window_for(cfg: Dictionary, car: String, day: int) -> Dictionary:
	var rel := day - int(cfg.epoch_day)
	var n0 := 0 if rel < 0 else rel / int(cfg.cycle_days)
	for n in range(n0, n0 + (cfg.cars as Array).size() + 1):
		if Cal.car_of_window(cfg, n) == car and Cal.window_start_day(cfg, n) > day:
			return {"number": n, "start_day": Cal.window_start_day(cfg, n)}
	return {"number": -1, "start_day": 0}


static func _reward(rewards: Dictionary, key: String, field: String) -> int:
	var d: Variant = rewards.get(key, DEFAULT_REWARDS.get(key, {}))
	return int((d as Dictionary).get(field, (DEFAULT_REWARDS[key] as Dictionary).get(field, 0)))


# ---- the screen's view ----

## Everything the Odyssey screen shows, for each Odyssey car. Arguments:
##   cfg    Cal.load_config().config
##   state  the profile's calendar progress (Cal.normalize)
##   st     a calendar status (Cal.status, or the economy's calendar_status)
##   unix   the time the screen treats as now (see clock_unix)
##   opts   {eligible: bool (default true), bias_minutes: int (device zone), rewards: dict like
##           DEFAULT_REWARDS, owned: Array of car ids the player owns (default: granted ones)}
## Returns {phase, window_number, forced, eligible, default_car, cars: [car view]}.
## A car view: {id, name, state, granted, done_count, total, via, can_start, next_trial,
##   headline, line, countdown_label, countdown_unix, when, window_number, trials: [...],
##   lock_text, reward_text, repeat_text}.
## state is one of "earned", "open", "encore", "encore_short", "waiting".
## A trial: {id, number, title, line, done, state ("done", "next", "ready", "closed"), loaner,
##   final, coins, embers}.
static func view(cfg: Dictionary, state: Dictionary, st: Dictionary, unix: int, opts: Dictionary = {}) -> Dictionary:
	var eligible: bool = opts.get("eligible", true)
	var bias: int = opts.get("bias_minutes", 0)
	var rewards: Dictionary = opts.get("rewards", DEFAULT_REWARDS)
	var day := Cal.day_of(unix)
	var out := {"phase": st.get("phase", "before_start"), "window_number": st.get("window_number", -1),
		"forced": st.get("forced", false), "eligible": eligible, "default_car": "", "cars": []}
	for car: String in cfg.cars:
		out.cars.append(_car_view(cfg, state, st, unix, day, car, eligible, bias, rewards))
	out.default_car = _default_car(out.cars)
	return out


static func _car_view(cfg: Dictionary, state: Dictionary, st: Dictionary, unix: int, day: int,
		car: String, eligible: bool, bias: int, rewards: Dictionary) -> Dictionary:
	var name := car.capitalize()
	var list: Array = cfg.trials[car]
	var granted := Cal.is_granted(state, car)
	var open := Cal.trials_open(state, cfg, st, car)
	# An earned car in its window shows the current repeat run; otherwise all five as done.
	var done := Cal.done_trials(state, car)
	if granted and open.open:
		done = Cal.repeat_trials(state, car)
	var total := list.size()
	var done_count := 0
	for t: Dictionary in list:
		if done.has(t.id):
			done_count += 1
	# A trial pays once ever; a repeat run pays at its end instead.
	var coins := 0 if granted else _reward(rewards, "trial", "coins")
	var embers := 0 if granted else _reward(rewards, "trial", "embers")
	var can_start: bool = open.open and eligible
	var next_id := ""
	var trials: Array = []
	var i := 0
	for t: Dictionary in list:
		i += 1
		var is_done := done.has(t.id)
		var tstate := "done"
		if not is_done:
			if next_id == "":
				next_id = t.id
			if not can_start:
				tstate = "closed"
			elif next_id == t.id:
				tstate = "next"
			else:
				tstate = "ready"
		var goal: Dictionary = t.goal
		trials.append({"id": t.id, "number": i, "title": t.title, "line": goal_line(goal), "done": is_done,
			"state": tstate, "loaner": goal.has("loaner"), "final": i == total, "coins": coins, "embers": embers})
	var nxt := next_window_for(cfg, car, day)
	var next_unix: int = int(nxt.start_day) * Cal.SECONDS_PER_DAY
	var v := {"id": car, "name": name, "granted": granted, "done_count": done_count, "total": total,
		"via": open.via, "can_start": can_start, "next_trial": next_id if can_start else "", "trials": trials,
		"window_number": int(nxt.number), "lock_text": "", "state": "waiting", "headline": "", "line": "",
		"countdown_label": "", "countdown_unix": next_unix, "when": when_text(next_unix, bias),
		"reward_text": "Each trial pays %s coins and %s Embers. All five give you %s." % [commas(coins), commas(embers), name],
		"repeat_text": "Win all five again in a later window for %s coins, %s Embers and an Odyssey paint." % [
			commas(_reward(rewards, "repeat", "coins")), commas(_reward(rewards, "repeat", "embers"))]}
	if not eligible:
		v.lock_text = "Clear District %d in Career to take part." % REQUIRED_DISTRICT
	var left := total - done_count
	if granted:
		v.state = "earned"
		v.headline = "%s is yours" % name
		v.line = "It is in your garage. Its next window opens %s." % date_text(int(nxt.start_day))
		v.countdown_label = "Next window in"
		if open.open:
			v.line = "Run all five again for %s coins, %s Embers and an Odyssey paint. %d of %d done." % [
				commas(_reward(rewards, "repeat", "coins")), commas(_reward(rewards, "repeat", "embers")), done_count, total]
			v.countdown_label = "Window closes in"
			v.countdown_unix = unix + int(st.get("seconds_remaining", 0))
			v.when = when_text(int(v.countdown_unix), bias)
	elif open.open and open.via != "encore":
		v.state = "open"
		v.headline = "Window open"
		if done_count == 0:
			v.line = "Five trials. Win them all to earn %s." % name
		elif left == 1:
			v.line = "%d of %d done. Win the last one to earn %s." % [done_count, total, name]
		else:
			v.line = "%d of %d done. Win the other %d to earn %s." % [done_count, total, left, name]
		v.countdown_label = "Window closes in"
		v.countdown_unix = unix + int(st.get("seconds_remaining", 0))
		v.when = when_text(int(v.countdown_unix), bias)
		v.window_number = int(st.get("window_number", -1))
	elif open.open:
		v.state = "encore"
		v.headline = "Encore"
		v.line = "%d trial%s left to earn %s. Your finished trials are kept." % [left, "" if left == 1 else "s", name]
		v.countdown_label = "Encore ends in"
		v.countdown_unix = unix + int(st.get("seconds_remaining", 0))
		v.when = when_text(int(v.countdown_unix), bias)
		v.window_number = int(st.get("window_number", -1))
	elif st.get("phase", "") == "encore":
		v.state = "encore_short"
		v.headline = "Encore is closed to you"
		v.line = "The Encore needs %d finished trials, you have %d. Your next chance is the next window." % [int(cfg.encore_min_trials), done_count]
		v.countdown_label = "Next window in"
	else:
		v.state = "waiting"
		v.headline = "Next window"
		var opens := date_text(int(nxt.start_day))
		if done_count > 0:
			v.line = "Under cover until %s. Your %d finished trial%s %s kept." % [opens, done_count, "" if done_count == 1 else "s", "is" if done_count == 1 else "are"]
		else:
			v.line = "Under cover until %s. Then five trials, and %s is yours." % [opens, name]
		v.countdown_label = "Window opens in"
	return v


static func _default_car(cars: Array) -> String:
	for want: String in ["open", "encore"]:
		for c: Dictionary in cars:
			if c.state == want:
				return c.id
	var best := ""
	var best_unix := 0
	for c: Dictionary in cars:
		if c.granted:
			continue
		if best == "" or int(c.countdown_unix) < best_unix:
			best = c.id
			best_unix = int(c.countdown_unix)
	if best != "":
		return best
	return cars[0].id if not cars.is_empty() else ""


# ---- the main menu banner ----

## One small line for the main menu: {show, tone ("open", "encore", "soon", "locked"), title, line, car,
## countdown_unix}. Shows only in the last 7 days before a window, during a window the player can use and in an Encore the player can use; otherwise show is false.
static func banner(cfg: Dictionary, state: Dictionary, st: Dictionary, unix: int, opts: Dictionary = {}) -> Dictionary:
	var v := view(cfg, state, st, unix, opts)
	var out := {"show": true, "tone": "soon", "title": "", "line": "", "car": "", "countdown_unix": 0}
	if v.cars.is_empty():
		out.show = false
		return out
	var pick: Dictionary = {}
	for c: Dictionary in v.cars:
		if c.state == "open" and not c.granted:
			pick = c
	if pick.is_empty():
		for c: Dictionary in v.cars:
			if c.state == "encore":
				pick = c
	if pick.is_empty():
		for c: Dictionary in v.cars:
			if c.id == v.default_car:
				pick = c
	var waiting_soon: bool = pick.state != "open" and pick.state != "encore" and pick.state != "earned" \
			and seconds_left(pick, unix) <= 7 * Cal.SECONDS_PER_DAY
	if pick.state != "open" and pick.state != "encore" and not waiting_soon:
		out.show = false
		return out
	out.car = pick.id
	out.countdown_unix = pick.countdown_unix
	var left := seconds_left(pick, unix)
	match pick.state:
		"open":
			out.tone = "open"
			out.title = "%s window is open" % pick.name
			out.line = "%d of %d trials done. Closes in %s." % [pick.done_count, pick.total, countdown_words(left)]
		"encore":
			out.tone = "encore"
			out.title = "Encore: finish %s" % pick.name
			out.line = "%d of %d trials done. Ends in %s." % [pick.done_count, pick.total, countdown_words(left)]
		"earned":
			out.title = "%s is yours" % pick.name
			out.line = "Next Odyssey window opens in %s." % countdown_words(left)
		_:
			out.title = "Next Odyssey: %s" % pick.name
			out.line = "Opens in %s." % countdown_words(left)
	if not v.eligible and pick.state != "earned":
		out.tone = "locked"
		out.line = "Clear District %d in Career to take part." % REQUIRED_DISTRICT
	return out


# ---- starting a trial ----

## The one description of a trial race, handed to whatever starts races:
## {source: "odyssey", car, trial_id, trial_index (1 to 5), title, goal, mode, cap, difficulty,
##  loaner (car id or ""), window_number, variant_seed, encore, repeat (the car is already earned)}. Empty when car or trial is unknown.
static func race_config(cfg: Dictionary, st: Dictionary, car: String, trial_id: String, state: Dictionary = {}) -> Dictionary:
	if not cfg.trials.has(car):
		return {}
	var i := 0
	for t: Dictionary in cfg.trials[car]:
		i += 1
		if t.id == trial_id:
			var goal: Dictionary = (t.goal as Dictionary).duplicate(true)
			var n := int(st.get("window_number", -1))
			return {"source": "odyssey", "car": car, "trial_id": trial_id, "trial_index": i, "title": t.title,
				"goal": goal, "mode": goal.get("mode", ""), "cap": goal.get("cap", ""),
				"difficulty": goal.get("difficulty", ""), "loaner": goal.get("loaner", ""),
				"window_number": n, "variant_seed": Cal.variant_seed(maxi(n, 0)),
				"encore": st.get("phase", "") == "encore", "repeat": Cal.is_granted(state, car)}
	return {}
