extends SceneTree
## Headless calendar test (slice S19, pure logic). Final line:
## CALENDAR PASS <n> checks  or  CALENDAR FAIL <reason>.
## Run: godot --headless --path <project> --script res://games/unleashed/tests/calendar_test.gd

const Cal := preload("res://games/unleashed/calendar/calendar.gd")
const Data := preload("res://games/unleashed/core/data.gd")
const View := preload("res://games/unleashed/calendar/odyssey_view.gd")

var checks := 0
var failure := ""
var granted_log: Array = []


func _init() -> void:
	_run()
	if failure != "":
		print("CALENDAR FAIL ", failure)
	else:
		print("CALENDAR PASS %d checks" % checks)
	quit(1 if failure != "" else 0)


func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond and failure == "":
		failure = what


func eq(got: Variant, want: Variant, what: String) -> void:
	checks += 1
	if typeof(got) != typeof(want) or got != want:
		if failure == "":
			failure = "%s (got %s, want %s)" % [what, str(got), str(want)]


func grant(car: String) -> bool:
	granted_log.append(car)
	return true


func ts(y: int, m: int, d: int, hh: int = 0, mm: int = 0, ss: int = 0) -> int:
	return Cal.unix_from_date(y, m, d, hh, mm, ss)


func _run() -> void:
	var loaded := Cal.load_config()
	ok(loaded.ok, "config loads: " + str(loaded.error))
	if not loaded.ok:
		return
	var cfg: Dictionary = loaded.config
	_test_dates(cfg)
	_test_schedule(cfg)
	_test_edges_and_zones(cfg)
	_test_encore(cfg)
	_test_clock(cfg)
	_test_progress(cfg)
	_test_admin(cfg)
	_test_validation()
	_test_view(cfg)
	_test_repeat(cfg)


func _test_dates(cfg: Dictionary) -> void:
	eq(Cal.days_from_civil(1970, 1, 1), 0, "unix epoch day")
	eq(Cal.days_from_civil(2000, 3, 1), 11017, "2000-03-01")
	eq(Cal.days_from_civil(1969, 12, 31), -1, "day before 1970")
	for ds in ["2024-02-29", "2027-12-31", "2028-02-29", "2028-03-01", "2100-02-28", "2100-03-01", "2030-01-01"]:
		eq(Cal.day_to_string(Cal.parse_date(ds)), ds, "round trip " + ds)
	ok(Cal.parse_date("2027-02-29") == -9223372036854775808, "2027 is not a leap year")
	ok(Cal.parse_date("2100-02-29") == -9223372036854775808, "2100 is not a leap year")
	eq(Cal.parse_date("2028-02-29") + 1, Cal.parse_date("2028-03-01"), "leap day then March")
	# every day for 8 years goes forward by exactly one and round-trips
	var d0 := Cal.days_from_civil(2026, 1, 1)
	var bad := ""
	for i in 2922:
		var c := Cal.civil_from_days(d0 + i)
		if Cal.days_from_civil(c.year, c.month, c.day) != d0 + i:
			bad = Cal.day_to_string(d0 + i)
			break
	ok(bad == "", "civil round trip over 8 years " + bad)
	eq(Cal.day_of(-1), -1, "unix -1 is the day before the epoch")
	eq(Cal.parse_date("2027-01-04"), cfg.epoch_day, "epoch is 2027-01-04")
	eq((Cal.days_from_civil(2027, 1, 4) + 4) % 7, 1, "epoch is a Monday (1970-01-01 was a Thursday)") 


func _test_schedule(cfg: Dictionary) -> void:
	var st := Cal.status(cfg, ts(2026, 12, 14, 12))
	eq(st.phase, "before_start", "before the first window")
	eq(st.next_window.date, "2027-01-04", "first window date")
	eq(st.next_window.number, 0, "first window number")
	eq(st.next_window.car, "meridian", "window 0 is Meridian")
	var up := Cal.upcoming_windows(cfg, ts(2026, 12, 14, 12), 3)
	eq([up[0].date, up[1].date, up[2].date], ["2027-01-04", "2027-04-05", "2027-07-05"], "next three windows")
	eq([up[0].car, up[1].car, up[2].car], ["meridian", "zenith", "meridian"], "cars alternate")
	# three years of windows: spacing 91 days, always Monday, cars alternate, each car every 182 days
	var all := Cal.upcoming_windows(cfg, ts(2026, 12, 14), 60)
	var spacing_ok := true
	var alt_ok := true
	var monday_ok := true
	var seeds := {}
	for i in all.size():
		if i > 0:
			if all[i].start_day - all[i - 1].start_day != 91:
				spacing_ok = false
			if all[i].car == all[i - 1].car:
				alt_ok = false
		if (all[i].start_day + 3) % 7 != 0:
			monday_ok = false
		seeds[all[i].seed] = true
	ok(spacing_ok, "windows are 91 days apart")
	ok(alt_ok, "two cars alternate")
	ok(monday_ok, "every window starts on a Monday")
	eq(seeds.size(), all.size(), "window seeds differ")
	eq(Cal.variant_seed(5), Cal.variant_seed(5), "seed is deterministic")
	ok(Cal.variant_seed(0) >= 0, "seed is not negative")
	for i in 3:
		var v := Cal.variant_index(7, i, 4)
		ok(v >= 0 and v < 4, "variant index in range")
	# for each window, the status on its first day, last day and the day after
	var year_ends_ok := true
	for w in all:
		var s0 := Cal.status(cfg, w.start_day * 86400)
		var s6 := Cal.status(cfg, (w.start_day + 6) * 86400 + 86399)
		var s7 := Cal.status(cfg, (w.start_day + 7) * 86400)
		if s0.phase != "window" or s0.window_number != w.number or s0.car != w.car or s0.days_remaining != 7:
			year_ends_ok = false
		if s6.phase != "window" or s6.days_remaining != 1:
			year_ends_ok = false
		if s7.phase != "between":
			year_ends_ok = false
	ok(year_ends_ok, "60 windows (over 4 years, with year ends and leap days) open and close on the right days")
	# a window that spans a year end: find the one containing Dec 31 2028 and the leap day 2028-02-29
	for ds in ["2028-12-31", "2029-01-01", "2028-02-29", "2032-02-29"]:
		var s := Cal.status(cfg, Cal.parse_date(ds) * 86400 + 3600)
		eq(s.date, ds, "status date " + ds)
		var n: int = s.cycle
		eq(Cal.window_start_day(cfg, n) + s.day_in_cycle, Cal.parse_date(ds), "cycle arithmetic " + ds)


func _test_edges_and_zones(cfg: Dictionary) -> void:
	var first := ts(2027, 1, 4, 0, 0, 0)
	var s := Cal.status(cfg, first)
	eq(s.phase, "window", "open at the first second")
	eq(s.days_remaining, 7, "7 days left on the first second")
	eq(s.seconds_remaining, 7 * 86400, "full 7 days of seconds")
	var before := Cal.status(cfg, first - 1)
	eq(before.phase, "before_start", "closed one second before")
	eq(before.next_window.days_until, 1, "1 day until it opens")
	var last := ts(2027, 1, 10, 23, 59, 59)
	s = Cal.status(cfg, last)
	eq(s.phase, "window", "open at the last second")
	eq(s.days_remaining, 1, "1 day left on the last day")
	eq(s.seconds_remaining, 1, "1 second left at the last second")
	s = Cal.status(cfg, last + 1)
	eq(s.phase, "between", "closed one second after")
	eq(s.days_remaining, 0, "nothing remaining when between")
	eq(s.next_window.date, "2027-04-05", "next window after the first")
	eq(s.next_window.days_until, 84, "84 days to the second window")
	# time zones: the maths only sees UTC seconds. 23:30 on Jan 3 in New York (UTC-5)
	# is 04:30 UTC on Jan 4; 23:30 on Jan 10 in Los Angeles (UTC-8) is 07:30 UTC on Jan 11.
	var ny_open := ts(2027, 1, 3, 23, 30) + 5 * 3600
	eq(Cal.status(cfg, ny_open).phase, "window", "New York evening of Jan 3 is already Jan 4 UTC")
	var la_late := ts(2027, 1, 10, 23, 30) + 8 * 3600
	eq(Cal.status(cfg, la_late).phase, "between", "Los Angeles evening of Jan 10 is already Jan 11 UTC")
	var tokyo := ts(2027, 1, 4, 8, 0) - 9 * 3600 # 08:00 Jan 4 in Tokyo = 23:00 Jan 3 UTC
	eq(Cal.status(cfg, tokyo).phase, "before_start", "Tokyo morning of Jan 4 is still Jan 3 UTC")
	# now_unix reads UTC: matches the system's UTC dictionary
	var sys := Time.get_datetime_dict_from_system(true)
	var from_now := Cal.civil_from_days(Cal.day_of(Cal.now_unix()))
	ok(absi(Cal.days_from_civil(sys.year, sys.month, sys.day) - Cal.days_from_civil(from_now.year, from_now.month, from_now.day)) <= 1, "now_unix is UTC")


func _test_encore(cfg: Dictionary) -> void:
	var start: int = cfg.epoch_day
	var expect := {24: "between", 25: "between", 26: "encore", 27: "encore", 28: "between", 90: "between", 91: "window"}
	for k in expect:
		eq(Cal.status(cfg, (start + k) * 86400).phase, expect[k], "cycle day %d" % k)
	var e := Cal.status(cfg, (start + 26) * 86400)
	eq(e.days_remaining, 2, "Encore first day has 2 days left")
	eq(Cal.status(cfg, (start + 27) * 86400 + 86399).seconds_remaining, 1, "Encore last second")
	eq(e.encore_cars, ["meridian", "zenith"], "Encore covers both cars")
	# Encore on every cycle of three years
	var all_ok := true
	for c in 40:
		var a := Cal.status(cfg, (start + c * 91 + 26) * 86400)
		var b := Cal.status(cfg, (start + c * 91 + 27) * 86400)
		if a.phase != "encore" or b.phase != "encore" or a.cycle != c:
			all_ok = false
	ok(all_ok, "Encore days 26 and 27 of each of 40 cycles")
	# trials: 3 done lets the Encore finish the rest; 2 done does not
	var state := Cal.new_state()
	var win0 := Cal.status(cfg, start * 86400)
	for i in 3:
		ok(Cal.complete_trial(state, cfg, win0, "meridian", "meridian_%d" % (i + 1), grant).ok, "trial %d in window" % (i + 1))
	var enc := Cal.status(cfg, (start + 26) * 86400)
	eq(Cal.trials_open(state, cfg, enc, "meridian").via, "encore", "Meridian open in the Encore with 3 done")
	ok(not Cal.trials_open(state, cfg, enc, "zenith").open, "Zenith closed in the Encore with 0 done")
	var between := Cal.status(cfg, (start + 10) * 86400)
	ok(not Cal.trials_open(state, cfg, between, "meridian").open, "closed between window and Encore")
	var r := Cal.complete_trial(state, cfg, between, "meridian", "meridian_4", grant)
	eq(r.reason, "closed", "trial refused when closed")
	var z2 := Cal.new_state()
	for i in 2:
		Cal.complete_trial(z2, cfg, Cal.status(cfg, (start + 91) * 86400), "zenith", "zenith_%d" % (i + 1), grant)
	ok(not Cal.trials_open(z2, cfg, enc, "zenith").open, "2 done is not enough for the Encore")
	# next Meridian window (26 weeks later) needs only the rest, progress kept
	var w2 := Cal.status(cfg, (start + 182) * 86400)
	eq(w2.car, "meridian", "Meridian returns after 26 weeks")
	eq(Cal.done_trials(state, "meridian").size(), 3, "3 trials still done after weeks")
	granted_log.clear()
	Cal.complete_trial(state, cfg, w2, "meridian", "meridian_4", grant)
	r = Cal.complete_trial(state, cfg, w2, "meridian", "meridian_5", grant)
	ok(r.granted_now, "granted on the last trial after the gap")
	eq(granted_log, ["meridian"], "granted once")


func _test_clock(cfg: Dictionary) -> void:
	var state := Cal.new_state()
	var jan5 := ts(2027, 1, 5, 10)
	var o := Cal.observe(state, jan5, {})
	ok(not o.clock_back and not o.clock_jump, "normal start")
	eq(state.last_seen_day, Cal.day_of(jan5), "last_seen_day set")
	# window 1 (Zenith) opens Apr 5. Move the clock to Apr 7, then back to Jan 5.
	o = Cal.observe(state, ts(2027, 4, 7, 9), {})
	eq(Cal.status(cfg, o.unix).car, "zenith", "forward clock opens the Zenith window")
	var seen: int = state.last_seen_day
	o = Cal.observe(state, jan5, {})
	ok(o.clock_back, "backward clock noticed")
	eq(o.day, seen, "backward clock holds today at last_seen_day")
	eq(state.last_seen_day, seen, "last_seen_day never goes back")
	eq(Cal.status(cfg, o.unix).car, "zenith", "backward clock: nothing closes or reopens")
	# backward into a day before any window: still the held day, not Jan 5
	o = Cal.observe(state, ts(2020, 6, 1), {})
	eq(Cal.status(cfg, o.unix).phase, "window", "far past clock changes nothing")
	# a backward clock cannot open an older window to finish trials
	var s2 := Cal.new_state()
	Cal.observe(s2, ts(2027, 4, 20), {})
	var back := Cal.observe(s2, ts(2027, 1, 5), {})
	ok(not Cal.trials_open(s2, cfg, Cal.status(cfg, back.unix), "meridian").open, "backward clock opens no Meridian window")
	var r := Cal.complete_trial(s2, cfg, Cal.status(cfg, back.unix), "meridian", "meridian_1", grant)
	eq(r.reason, "closed", "trial refused on a rewound clock")
	# forward jump of 3+ days inside one session is flagged and accepted
	var s3 := Cal.new_state()
	var session := {"start_day": Cal.day_of(ts(2027, 1, 4)), "running_seconds": 3600}
	o = Cal.observe(s3, ts(2027, 1, 4, 12), session)
	ok(not o.clock_jump, "no jump at start")
	o = Cal.observe(s3, ts(2027, 1, 6, 12), session)
	ok(not o.clock_jump, "2 days is not flagged")
	o = Cal.observe(s3, ts(2027, 1, 8, 12), session)
	ok(o.clock_jump, "4 days forward in a 1 hour session is flagged")
	ok(s3.flags.clock_jump, "flag stored in the state")
	eq(s3.last_seen_day, Cal.day_of(ts(2027, 1, 8)), "forward jump accepted")
	# a long play session over midnights is not a jump
	var s4 := Cal.new_state()
	var long_session := {"start_day": Cal.day_of(ts(2027, 1, 4)), "running_seconds": 5 * 86400}
	o = Cal.observe(s4, ts(2027, 1, 9, 1), long_session)
	ok(not o.clock_jump, "five days of real play time is not a jump")
	# finished trials survive both directions
	var s5 := Cal.new_state()
	Cal.observe(s5, ts(2027, 1, 4), {})
	Cal.complete_trial(s5, cfg, Cal.status(cfg, ts(2027, 1, 4)), "meridian", "meridian_1", grant)
	Cal.observe(s5, ts(2030, 1, 4), {})
	Cal.observe(s5, ts(2027, 1, 4), {})
	eq(Cal.done_trials(s5, "meridian"), ["meridian_1"], "finished trials never lost through clock moves")


func _test_progress(cfg: Dictionary) -> void:
	var state := Cal.new_state()
	var win0 := Cal.status(cfg, ts(2027, 1, 4, 1))
	granted_log.clear()
	var r := Cal.complete_trial(state, cfg, win0, "meridian", "meridian_1", grant)
	ok(r.ok and r.newly_done, "first trial recorded")
	r = Cal.complete_trial(state, cfg, win0, "meridian", "meridian_1", grant)
	ok(r.ok and not r.newly_done, "repeat is accepted but not counted twice")
	eq(r.done_count, 1, "still one done")
	eq(Cal.complete_trial(state, cfg, win0, "zenith", "zenith_1", grant).reason, "closed", "other car closed in a Meridian window")
	eq(Cal.complete_trial(state, cfg, win0, "meridian", "zenith_1", grant).reason, "unknown_trial", "trial of another car refused")
	eq(Cal.complete_trial(state, cfg, win0, "ghost", "x", grant).reason, "unknown_car", "unknown car refused")
	# round trip through JSON text (what the profile does) mid-way
	var text := JSON.stringify(state)
	var back := Cal.normalize(Data.parse_json(text).data)
	eq(back, state, "state survives a save and load round trip")
	eq(Cal.done_trials(back, "meridian"), ["meridian_1"], "progress kept after load")
	Cal.complete_trial(back, cfg, win0, "meridian", "meridian_2", grant)
	Cal.complete_trial(back, cfg, win0, "meridian", "meridian_3", grant)
	Cal.complete_trial(back, cfg, win0, "meridian", "meridian_4", grant)
	eq(granted_log.size(), 0, "no grant with 4 of 5")
	r = Cal.complete_trial(back, cfg, win0, "meridian", "meridian_5", grant)
	ok(r.granted_now, "granted when the fifth is done")
	eq(granted_log, ["meridian"], "grant called once")
	ok(Cal.is_granted(back, "meridian"), "state says granted")
	# repeats and reloads never grant again
	Cal.complete_trial(back, cfg, win0, "meridian", "meridian_5", grant)
	var again := Cal.normalize(Data.parse_json(JSON.stringify(back)).data)
	ok(Cal.retry_grants(again, cfg, grant).is_empty(), "retry after reload grants nothing")
	Cal.complete_trial(again, cfg, win0, "meridian", "meridian_5", grant)
	eq(granted_log, ["meridian"], "five trials grant exactly once")
	eq(Cal.trials_open(again, cfg, win0, "meridian").via, "repeat", "a granted car opens only as a repeat run")
	# grant that fails is retried
	var s2 := Cal.new_state()
	var tries: Array = [0]
	var flaky := func(_car: String) -> bool:
		tries[0] += 1
		return tries[0] > 1
	for i in 5:
		Cal.complete_trial(s2, cfg, win0, "meridian", "meridian_%d" % (i + 1), flaky)
	ok(not Cal.is_granted(s2, "meridian"), "failed grant leaves the car ungranted")
	eq(Cal.retry_grants(s2, cfg, flaky), ["meridian"], "retry grants it")
	ok(Cal.is_granted(s2, "meridian"), "granted after retry")
	# normalize repairs junk
	var junk := Cal.normalize({"last_seen_day": "x", "cars": {"meridian": {"done": ["a", "a", 3]}, "z": 5}, "flags": 7})
	eq(junk.cars.meridian.done, ["a"], "junk trial ids dropped, duplicates merged")
	ok(not junk.cars.has("z"), "junk car dropped")
	eq(Cal.normalize(null), Cal.new_state(), "null becomes a fresh state")
	# the whole number comes back as int after JSON
	eq(typeof(back.last_seen_day), TYPE_INT, "last_seen_day is an int after load")


func _test_admin(cfg: Dictionary) -> void:
	var noon := ts(2026, 12, 14, 12)
	var f := Cal.admin_status(cfg, noon, 1)
	ok(f.forced, "forced window is flagged")
	eq(f.phase, "window", "forced window is open")
	eq(f.car, "zenith", "forced window 1 is Zenith")
	eq(f.days_remaining, 7, "forced window has 7 days")
	ok(not Cal.status(cfg, noon).forced, "normal status is not forced")
	var state := Cal.new_state()
	granted_log.clear()
	var r := Cal.complete_trial(state, cfg, f, "zenith", "zenith_1", grant)
	ok(r.ok, "trial can be done in a forced window")
	ok(state.flags.forced_progress, "forced progress is flagged in the state")
	ok(not Cal.trials_open(state, cfg, f, "meridian").open, "forced Zenith window does not open Meridian")
	var over := Cal.admin_status(cfg, ts(2027, 4, 20), -1)
	ok(not over.forced and over.phase == "between", "override date without forcing")
	eq(Cal.admin_status(cfg, -1, -1).forced, false, "no override reads the real clock")
	ok(Cal.admin_finish_car(state, cfg, "meridian", grant), "admin grants Meridian")
	eq(granted_log, ["meridian"], "admin grant uses the grant function")
	Cal.admin_reset(state)
	eq(state, Cal.new_state(), "admin reset clears progress")


func _test_validation() -> void:
	var raw := {"epoch": "2027-01-04", "cycle_days": 91, "window_days": 7, "encore_start_day": 26,
		"encore_days": 2, "encore_min_trials": 3, "trials_per_car": 5, "cars": ["a", "b"]}
	var t5 := func(prefix: String) -> Array:
		var l: Array = []
		for i in 5:
			l.append({"id": "%s%d" % [prefix, i], "title": "t", "goal": {"mode": "circuit"}})
		return l
	var good := {"a": t5.call("a"), "b": t5.call("b")}
	ok(Cal.build_config(raw, good).ok, "a valid config builds")
	var bad := raw.duplicate()
	bad.epoch = "2027-02-30"
	ok(not Cal.build_config(bad, good).ok, "bad epoch rejected")
	bad = raw.duplicate()
	bad.window_days = 30
	ok(not Cal.build_config(bad, good).ok, "window longer than cycle rejected")
	bad = raw.duplicate()
	bad.encore_start_day = 90
	ok(not Cal.build_config(bad, good).ok, "encore past the cycle rejected")
	bad = raw.duplicate()
	bad.cars = ["a", "a"]
	ok(not Cal.build_config(bad, good).ok, "duplicate cars rejected")
	var short := {"a": t5.call("a"), "b": (t5.call("b") as Array).slice(0, 4)}
	ok(not Cal.build_config(raw, short).ok, "four trials rejected")
	var dup := {"a": t5.call("a"), "b": t5.call("a")}
	ok(not Cal.build_config(raw, dup).ok, "repeated trial ids rejected")
	var nogoal := {"a": t5.call("a"), "b": t5.call("b")}
	nogoal.b[2].goal = {}
	ok(not Cal.build_config(raw, nogoal).ok, "trial without a goal rejected")
	ok(not Cal.build_config(raw, null).ok, "missing trials rejected")
	ok(not Cal.load_config("res://games/unleashed/calendar/data/nope.json").ok, "missing file rejected")


# ---- what the Odyssey screen shows (S19, calendar/odyssey_view.gd) ----

func _test_view(cfg: Dictionary) -> void:
	# Words and dates.
	eq(View.weekday_name(Cal.parse_date("2027-01-04")), "Mon", "4 Jan 2027 is a Monday")
	eq(View.date_text(Cal.parse_date("2027-01-04")), "Mon 4 Jan", "date text")
	eq(View.countdown_words(5 * 86400 + 3 * 3600 + 59), "5 days, 3 hours", "days and hours")
	eq(View.countdown_words(86400), "1 day", "one day, no zero hours")
	eq(View.countdown_words(3600 + 12 * 60), "1 hour, 12 minutes", "hours and minutes")
	eq(View.countdown_words(12 * 60 + 5), "12 minutes", "minutes")
	eq(View.countdown_words(59), "less than a minute", "under a minute")
	eq(View.countdown_words(0), "now", "zero is now")
	eq(View.countdown_words(-40), "now", "negative is now")
	eq(View.commas(5000), "5,000", "commas")
	# The same countdown in every time zone; only the wall clock text moves.
	var start := Cal.unix_from_date(2027, 1, 4)
	var now := Cal.unix_from_date(2026, 12, 30, 13, 25)
	var base := {}
	for bias: int in [-720, -480, -300, 0, 60, 330, 545, 840]:
		var st0 := Cal.status(cfg, now)
		var v0 := View.view(cfg, Cal.new_state(), st0, now, {"bias_minutes": bias})
		var m: Dictionary = (v0.cars as Array)[0]
		ok(not m.is_empty(), "view has cars at bias %d" % bias)
		eq(m.id, "meridian", "next window is Meridian at bias %d" % bias)
		eq(View.seconds_left(m, now), start - now, "countdown is the same seconds at bias %d" % bias)
		eq(View.countdown_words(View.seconds_left(m, now)), "4 days, 10 hours", "countdown words at bias %d" % bias)
		if base.is_empty():
			base = m.duplicate()
		eq(m.countdown_unix, base.countdown_unix, "target instant is the same at bias %d" % bias)
	eq(View.local_text(start, -300), "Sun 3 Jan, 19:00", "midnight UTC is the evening before in UTC-5")
	eq(View.local_text(start, 545), "Mon 4 Jan, 09:05", "UTC+9:05 wall clock")
	eq(View.local_text(start, 840), "Mon 4 Jan, 14:00", "UTC+14 wall clock")
	eq(View.when_text(start, 0), "Mon 4 Jan, 00:00 UTC", "UTC device shows one time")
	eq(View.when_text(start, 60), "Mon 4 Jan, 00:00 UTC (Mon 4 Jan, 01:00 your time)", "local time shown beside UTC")
	# A trial's seconds count down with the clock and stop at zero.
	var cv0: Dictionary = View.view(cfg, Cal.new_state(), Cal.status(cfg, now), now).cars[0]
	eq(View.seconds_left(cv0, start + 10), 0, "a passed instant has no seconds left")
	# A device clock that went back is held at the last day seen.
	var seen := Cal.new_state()
	seen.last_seen_day = Cal.day_of(start) + 3
	eq(View.clock_unix(seen, start, 0), (Cal.day_of(start) + 3) * 86400, "display clock held at last seen day")
	eq(View.clock_unix(Cal.new_state(), start, 2), start + 2 * 86400, "admin offset moves the display clock")
	# States.
	var st_open := Cal.status(cfg, Cal.unix_from_date(2027, 1, 5, 12))
	var fresh := View.view(cfg, Cal.new_state(), st_open, Cal.unix_from_date(2027, 1, 5, 12))
	eq(fresh.default_car, "meridian", "the open window's car comes first")
	var mer: Dictionary = fresh.cars[0]
	var zen: Dictionary = fresh.cars[1]
	eq(mer.state, "open", "Meridian window open")
	eq(zen.state, "waiting", "Zenith waits")
	ok(mer.can_start and not zen.can_start, "only the open car can start a trial")
	eq(mer.next_trial, "meridian_1", "first trial is next")
	eq((mer.trials as Array).size(), 5, "five trials listed")
	eq(mer.trials[0].state, "next", "trial 1 is next")
	eq(mer.trials[1].state, "ready", "trial 2 is ready")
	eq(zen.trials[0].state, "closed", "closed car's trials are closed")
	ok(mer.trials[4].final and mer.trials[4].loaner, "trial 5 is the final loaner race")
	eq(mer.trials[0].coins, 1000, "trial pays 1,000 coins")
	eq(mer.trials[0].embers, 25, "trial pays 25 Embers")
	eq(mer.countdown_label, "Window closes in", "open label")
	eq(View.seconds_left(mer, Cal.unix_from_date(2027, 1, 5, 12)), 5 * 86400 + 12 * 3600, "window closes at the end of day 6")
	eq(zen.window_number, 1, "Zenith's next window is number 1")
	eq(zen.countdown_unix, Cal.unix_from_date(2027, 4, 5), "Zenith opens on 5 Apr 2027")
	# Progress kept, closed state.
	var prog := Cal.new_state()
	prog.cars["meridian"] = {"done": ["meridian_1", "meridian_3"], "granted": false}
	var between_t := Cal.unix_from_date(2027, 1, 20)
	var between := View.view(cfg, prog, Cal.status(cfg, between_t), between_t)
	eq(between.cars[0].state, "waiting", "closed between windows")
	eq(between.cars[0].done_count, 2, "closed state keeps the count")
	eq(between.cars[0].trials[0].state, "done", "finished trial stays done when closed")
	eq(between.cars[0].trials[1].state, "closed", "unfinished trial is closed")
	eq(between.default_car, "zenith", "the soonest unearned car is shown when closed")
	eq(between.cars[0].window_number, 2, "Meridian returns as window 2")
	# Encore: three done may finish, one done may not.
	var enc_t := Cal.unix_from_date(2027, 1, 30, 9)
	var enc_st := Cal.status(cfg, enc_t)
	prog.cars["meridian"].done = ["meridian_1", "meridian_2", "meridian_3"]
	var enc := View.view(cfg, prog, enc_st, enc_t)
	eq(enc.cars[0].state, "encore", "three trials done joins the Encore")
	ok(enc.cars[0].can_start and enc.cars[0].next_trial == "meridian_4", "Encore starts the next trial")
	eq(enc.cars[1].state, "encore_short", "no trials done cannot join the Encore")
	eq(enc.default_car, "meridian", "Encore car comes first")
	eq(View.seconds_left(enc.cars[0], enc_t), 15 * 3600 + 86400, "Encore ends at the end of day 27")
	# Earned.
	prog.cars["meridian"] = {"done": ["meridian_1", "meridian_2", "meridian_3", "meridian_4", "meridian_5"], "granted": true}
	var earned := View.view(cfg, prog, st_open, Cal.unix_from_date(2027, 1, 5, 12))
	eq(earned.cars[0].state, "earned", "granted car shows earned")
	ok(earned.cars[0].can_start and earned.cars[0].next_trial == "meridian_1", "an earned car in its window starts a repeat run")
	eq(earned.cars[0].headline, "Meridian is yours", "earned headline")
	eq(earned.default_car, "zenith", "earned car steps aside for the next one")
	# Not eligible: everything shows, nothing starts.
	var locked := View.view(cfg, Cal.new_state(), st_open, Cal.unix_from_date(2027, 1, 5, 12), {"eligible": false})
	ok(not locked.cars[0].can_start and locked.cars[0].lock_text != "", "not eligible: no start and a reason")
	# Banner.
	var b := View.banner(cfg, Cal.new_state(), st_open, Cal.unix_from_date(2027, 1, 5, 12))
	eq(b.tone, "open", "banner tone while a window is open")
	eq(b.title, "Meridian window is open", "banner title")
	eq(b.line, "0 of 5 trials done. Closes in 5 days, 12 hours.", "banner line")
	var bw := View.banner(cfg, Cal.new_state(), Cal.status(cfg, between_t), between_t)
	ok(not bw.show, "no banner when the next window is more than 7 days away")
	var soon_t := Cal.unix_from_date(2027, 3, 31)
	var bs := View.banner(cfg, Cal.new_state(), Cal.status(cfg, soon_t), soon_t)
	ok(bs.show, "banner in the last 7 days before a window")
	eq(bs.title, "Next Odyssey: Zenith", "banner names the next car")
	eq(bs.line, "Opens in 5 days.", "banner counts the days")
	var eight_t := Cal.unix_from_date(2027, 3, 28)
	ok(not View.banner(cfg, Cal.new_state(), Cal.status(cfg, eight_t), eight_t).show, "no banner 8 days before")
	var encs_t := Cal.unix_from_date(2027, 1, 30, 9)
	ok(not View.banner(cfg, Cal.new_state(), Cal.status(cfg, encs_t), encs_t).show, "no banner in an Encore the player cannot use")
	var bl := View.banner(cfg, Cal.new_state(), st_open, Cal.unix_from_date(2027, 1, 5, 12), {"eligible": false})
	eq(bl.tone, "locked", "banner when not eligible")
	# Race config.
	var rc := View.race_config(cfg, st_open, "zenith", "zenith_5")
	eq(rc.trial_index, 5, "race config trial index")
	eq(rc.loaner, "zenith", "race config loaner")
	eq(rc.mode, "odyssey", "race config mode")
	eq(rc.variant_seed, Cal.variant_seed(0), "race config seed comes from the window")
	ok(View.race_config(cfg, st_open, "zenith", "nope").is_empty(), "unknown trial gives nothing")
	ok(View.race_config(cfg, st_open, "nobody", "zenith_1").is_empty(), "unknown car gives nothing")
	# Two years of days: every day gives exactly one phase per car and a countdown that is never negative.
	var bad := 0
	for d in 730:
		var t := Cal.unix_from_date(2027, 1, 1) + d * 86400 + 7 * 3600
		var vv := View.view(cfg, Cal.new_state(), Cal.status(cfg, t), t)
		var opens := 0
		for c: Dictionary in vv.cars:
			if c.state == "open":
				opens += 1
			if int(c.countdown_unix) < t or c.headline == "" or c.line == "":
				bad += 1
		if opens > 1 or vv.default_car == "":
			bad += 1
	eq(bad, 0, "two years of days give sane views")


# ---- running an earned car again (design section 6: all five again pay the repeat reward) ----

func _test_repeat(cfg: Dictionary) -> void:
	var state := Cal.new_state()
	var start: int = cfg.epoch_day
	var win0 := Cal.status(cfg, start * 86400)
	Cal.admin_finish_car(state, cfg, "meridian", grant)
	ok(Cal.is_granted(state, "meridian"), "earned before the repeat run")
	var between := Cal.status(cfg, (start + 10) * 86400)
	ok(not Cal.trials_open(state, cfg, between, "meridian").open, "an earned car is closed between windows")
	var enc := Cal.status(cfg, (start + 26) * 86400)
	ok(not Cal.trials_open(state, cfg, enc, "meridian").open, "an earned car has no repeat in the Encore")
	eq(Cal.trials_open(state, cfg, win0, "meridian").via, "repeat", "an earned car opens in its own window")
	ok(not Cal.trials_open(state, cfg, win0, "zenith").open, "the other car stays closed")
	granted_log.clear()
	eq(Cal.complete_trial(state, cfg, between, "meridian", "meridian_1", grant).reason, "closed", "repeat refused when closed")
	for i in 4:
		var r := Cal.complete_trial(state, cfg, win0, "meridian", "meridian_%d" % (i + 1), grant)
		ok(r.ok and r.newly_done and not r.repeat_done, "repeat trial %d counted" % (i + 1))
		eq(r.done_count, i + 1, "repeat run count %d" % (i + 1))
	eq(granted_log, [], "no pay before the fifth")
	var again := Cal.complete_trial(state, cfg, win0, "meridian", "meridian_2", grant)
	ok(again.ok and not again.newly_done, "the same trial twice counts once")
	eq(Cal.repeat_trials(state, "meridian").size(), 4, "four in the run")
	var last := Cal.complete_trial(state, cfg, win0, "meridian", "meridian_5", grant)
	ok(last.ok and last.repeat_done, "the fifth completes the run")
	eq(granted_log, ["meridian"], "the grant function is called once for the repeat pay")
	eq(Cal.repeat_count(state, "meridian"), 1, "one repeat counted")
	eq(Cal.repeat_trials(state, "meridian"), [], "run cleared")
	ok(Cal.is_granted(state, "meridian"), "still earned")
	eq(Cal.done_trials(state, "meridian").size(), 5, "first-time progress untouched")
	# a second run pays again
	for i in 5:
		Cal.complete_trial(state, cfg, win0, "meridian", "meridian_%d" % (i + 1), grant)
	eq(granted_log, ["meridian", "meridian"], "a second run pays again")
	eq(Cal.repeat_count(state, "meridian"), 2, "two repeats counted")
	# a failed pay keeps the run so it is tried again
	var fail_state := Cal.new_state()
	Cal.admin_finish_car(fail_state, cfg, "zenith", grant)
	var win1 := Cal.status(cfg, (start + 91) * 86400)
	var deny := func(_c: String) -> bool: return false
	for i in 5:
		Cal.complete_trial(fail_state, cfg, win1, "zenith", "zenith_%d" % (i + 1), deny)
	eq(Cal.repeat_count(fail_state, "zenith"), 0, "no repeat counted when the pay failed")
	eq(Cal.repeat_trials(fail_state, "zenith").size(), 5, "run kept when the pay failed")
	var retry := Cal.complete_trial(fail_state, cfg, win1, "zenith", "zenith_5", grant)
	ok(retry.repeat_done, "the pay is retried on the next call")
	# saved state keeps the run and the count
	var back := Cal.normalize(Cal.normalize(state))
	eq(Cal.repeat_count(back, "meridian"), 2, "repeat count survives normalize")
	var mid := Cal.new_state()
	mid.cars["meridian"] = {"done": ["meridian_1", "meridian_2", "meridian_3", "meridian_4", "meridian_5"], "granted": true, "repeat": ["meridian_1"]}
	eq(Cal.repeat_trials(Cal.normalize(mid), "meridian"), ["meridian_1"], "repeat run survives normalize")
	# the screen's view
	var t := Cal.unix_from_date(2027, 1, 5, 12)
	var v := View.view(cfg, mid, win0, t)
	var m: Dictionary = v.cars[0]
	eq(m.state, "earned", "earned car in its window is still earned")
	ok(m.can_start and m.next_trial == "meridian_2", "earned car in its window can start the next repeat trial")
	eq(m.done_count, 1, "view shows the repeat run's progress")
	eq(m.trials[0].state, "done", "repeat trial done")
	eq(m.trials[0].coins, 0, "a repeat trial pays nothing by itself")
	ok(View.race_config(cfg, win0, "meridian", "meridian_2", mid).repeat, "race config marks a repeat")
	var closed := View.view(cfg, mid, Cal.status(cfg, (start + 10) * 86400), (start + 10) * 86400)
	ok(not closed.cars[0].can_start and closed.cars[0].done_count == 5, "closed earned car shows all five done")
