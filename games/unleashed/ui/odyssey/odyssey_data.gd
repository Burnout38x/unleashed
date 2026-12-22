extends RefCounted
## Where the Odyssey screen and the main menu banner get their facts: the calendar
## files, the player's progress, the clock and the rewards, gathered into one
## dictionary for calendar/odyssey_view.gd. Each part is found by path at run time,
## so the screens work while the economy or career slices are missing (the
## calendar then runs on the device clock with no progress).
##
##   var inputs := Inputs.gather()                 # {ok, cfg, state, st, unix, eligible, bias_minutes, rewards}
##   var view := View.view(inputs.cfg, inputs.state, inputs.st, inputs.unix, Inputs.options(inputs))
##   var now := Inputs.now_unix(inputs)          # the time to count down against, right now
##
## Tests and the capture script give `scenario` instead of reading the profile:
## {state, unix, eligible, bias_minutes, rewards, forced_window}.

const Cal := preload("res://games/unleashed/calendar/calendar.gd")
const View := preload("res://games/unleashed/calendar/odyssey_view.gd")
const Data := preload("res://games/unleashed/ui/menus/game_data.gd")


static func gather(scenario: Dictionary = {}) -> Dictionary:
	var r := Cal.default_config()
	var out := {"ok": bool(r.ok), "cfg": r.config if r.ok else {}, "state": Cal.new_state(), "st": {}, "unix": Cal.now_unix(),
		"eligible": true, "bias_minutes": zone_bias_minutes(), "rewards": View.DEFAULT_REWARDS,
		"scenario": not scenario.is_empty(), "base_unix": 0, "base_ticks": Time.get_ticks_msec(), "offset_days": 0}
	if not r.ok:
		return out
	var cfg: Dictionary = r.config
	if not scenario.is_empty():
		out.state = Cal.normalize(scenario.get("state", null))
		out.unix = int(scenario.get("unix", Cal.now_unix()))
		out.eligible = bool(scenario.get("eligible", true))
		out.bias_minutes = int(scenario.get("bias_minutes", out.bias_minutes))
		out.rewards = scenario.get("rewards", View.DEFAULT_REWARDS)
		var forced := int(scenario.get("forced_window", -1))
		out.st = Cal.forced_status(cfg, forced, out.unix) if forced >= 0 else Cal.status(cfg, out.unix)
		out.base_unix = out.unix
		return out
	var profile := Data.profile_data()
	out.state = Cal.normalize(profile.get("calendar", null))
	var flags: Dictionary = profile.get("flags", {}) if typeof(profile.get("flags", null)) == TYPE_DICTIONARY else {}
	out.offset_days = int(flags.get("clock_offset_days", 0))
	out.unix = View.clock_unix(out.state, Cal.now_unix(), out.offset_days)
	var eco := Data.economy()
	if eco != null and eco.has_method("calendar_status"):
		out.st = eco.call("calendar_status", {})
		out.rewards = _rewards_of(eco)
	if (out.st as Dictionary).is_empty():
		out.st = Cal.status(cfg, out.unix)
	out.eligible = bool(out.st.get("forced", false)) or cleared_district_three(profile)
	out.base_unix = out.unix
	return out


## The time to count down against now. A scenario's clock starts at its time and runs on;
## the real one follows the device clock, any admin offset, and holds when the clock went back.
static func now_unix(inputs: Dictionary) -> int:
	if bool(inputs.get("scenario", false)):
		return int(inputs.base_unix) + (Time.get_ticks_msec() - int(inputs.base_ticks)) / 1000
	return View.clock_unix(inputs.state, Cal.now_unix(), int(inputs.offset_days))


static func options(inputs: Dictionary) -> Dictionary:
	return {"eligible": inputs.eligible, "bias_minutes": inputs.bias_minutes, "rewards": inputs.rewards}


## The device's offset from UTC in minutes (what it is now; a change of clocks later does not move it).
static func zone_bias_minutes() -> int:
	var z: Dictionary = Time.get_time_zone_from_system()
	return int(z.get("bias", 0))


## The player has won the District 3 finale (or an admin opened District 4).
static func cleared_district_three(profile: Dictionary) -> bool:
	if not Data.career_live():
		return true
	var flags: Dictionary = profile.get("flags", {}) if typeof(profile.get("flags", null)) == TYPE_DICTIONARY else {}
	if int(flags.get("district_override", 0)) >= View.REQUIRED_DISTRICT + 1:
		return true
	return Data.event_stars(View.REQUIRED_DISTRICT, Data.EVENTS_PER_DISTRICT) > 0


static func _rewards_of(eco: RefCounted) -> Dictionary:
	var cat: Variant = eco.get("catalog")
	if cat == null:
		return View.DEFAULT_REWARDS
	var r: Variant = (cat as RefCounted).get("rewards")
	if typeof(r) != TYPE_DICTIONARY or not (r as Dictionary).has("trial") or not (r as Dictionary).has("odyssey"):
		return View.DEFAULT_REWARDS
	var o: Dictionary = r.odyssey
	return {"trial": r.trial, "all_five": o.get("all_five", View.DEFAULT_REWARDS.all_five), "repeat": o.get("repeat", View.DEFAULT_REWARDS.repeat)}
