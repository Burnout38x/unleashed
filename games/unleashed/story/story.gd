extends RefCounted
## The Ten Seats (DESIGN.md 5A): the story's data, progress and flow.
##
##   const Story := preload("res://games/unleashed/story/story.gd")
##   var story = Story.shared()            # the game's profile and economy
##   var story = Story.new()               # memory only (no profile, no economy): tests, tools
##   story.problems                        empty when every data file is sound
##   story.chapter_ids(), story.chapter(n), story.mission(id), story.missions_of(n)
##   story.stars(id), story.mission_open(id), story.lock_reason(id), story.next_mission()
##   story.seats()                         the ladder: who holds each seat, which you have taken
##   story.playable(id), story.coming_text(id)   a place that is not built yet
##   var config := story.begin(id, {"difficulty": "pro", "car": "blade"})
##   menus.request("race", config)         the race runs; the story hears the result on the bus
##   story.outcome_ready(outcome)          the result: stars, pay, seat, next mission, radio
##   story.handle_result(results)          the same by hand (the race's own results, or a stub)
##
## Data: story/chapters.json (chapters, places, seats), story/missions/<id>.json,
## story/radio/c<n>.json, story/drivers.json (the ten drivers and the crew chief).
## Progress lives in the profile's "story" key (progress/profile.gd, format 3):
## stars (written by economy.earn_story_mission), boss_won, seen, plus
## "series" (a boss series under way) and "radio_mode" ("all", "before", "off").
## Pay goes only through economy.earn_story_mission (section 6); a boss win
## settles the driver's grudge there. Without an economy the stars are kept and
## nothing is paid; without a profile everything lives in memory.

signal radio_line(speaker: String, speaker_name: String, text: String)
signal outcome_ready(outcome: Dictionary)

const Events := preload("res://games/unleashed/core/events.gd")
const PlaceReady := preload("res://games/unleashed/story/place_ready.gd")
const DIR := "res://games/unleashed/story/"
const PROFILE := "res://games/unleashed/progress/profile.gd"
const ECONOMY := "res://games/unleashed/economy/economy.gd"
const CAREER := "res://games/unleashed/progress/career.gd"
const CATALOG := "res://games/unleashed/economy/catalog.gd"
const ROSTER := "res://games/unleashed/roster/roster.gd"
const RATING := "res://games/unleashed/rating/rating.gd"
const RULES := "res://games/unleashed/race/event_rules.gd"
const RACE_OBJECTIVES := "res://games/unleashed/race/objectives/"
const TRACKS := "res://games/unleashed/tracks/"
const RADIO_STRIP := "res://games/unleashed/ui/story/radio_strip.gd"

const TYPES := ["race", "chase", "escape", "takedown_targets", "time_gates", "escort", "drift_trial", "boss"]
const TYPE_NAMES := {"race": "Race", "chase": "Chase", "escape": "Escape", "takedown_targets": "Takedown targets",
		"time_gates": "Time gates", "escort": "Escort", "drift_trial": "Drift trial", "boss": "Boss"}
## The star kinds each mission type may use (star 1 is always "complete").
const STAR_KINDS := {
	"race": ["margin", "no_wrecks"], "chase": ["within", "unleash_takedown"], "escape": ["no_wrecks", "charge"],
	"takedown_targets": ["within_laps", "distinct_causes"], "time_gates": ["time_left"],
	"escort": ["pod_clean", "hunters_down"], "drift_trial": ["cells", "clean_exits"], "boss": ["sweep", "boss_takedown"],
}
const LEVELS := ["common", "rare", "epic", "legendary", "odyssey"]
const DRIVE_RULES := ["any", "wheels", "hover"]
const DIFFICULTIES := ["rookie", "pro", "legend"]
const MOMENTS := ["first_overtake", "takedown", "last_lap", "falling_behind", "wreck"]
const AFTER := ["win", "loss", "heat_won", "heat_lost"]
const RADIO_MODES := ["all", "before", "off"]
## Radio text: at most 12 words (DESIGN.md 5A) and under 90 characters (fits a phone).
const MAX_WORDS := 12
const MAX_CHARS := 90
## During a race at most this many lines (with the two before, six in all).
const MAX_DURING := 4
## A heat or series needs two.
const HEATS_TO_WIN := 2
## Laps layouts: before this many seconds of racing nothing is said about places.
const SETTLE_SECONDS := 4.0
## A standing start costs this much against the clean lap's speed profile (s).
const LAUNCH_SECONDS := 3.0

static var _shared: RefCounted = null

var profile: RefCounted = null
var economy: RefCounted = null
var doc := {}
var missions := {}
var radio := {}
var drivers := {}
var chief := {}
var places := {}
var problems: Array = []
## Memory only: how many districts count as open (the career decides with a profile).
var districts_open := 1
## Memory only: the story key's shape.
var memory := {"stars": {}, "boss_won": [], "seen": [], "series": {}, "radio_mode": "all"}
## Owned cars when there is no profile.
var memory_cars: Array = ["blade"]
## Add the radio strip to the race when a story race starts (off in headless tests).
var attach_radio := true
var run: RefCounted = null
var last_outcome := {}
var last_error := ""

var _tracks := {}
var _catalog: RefCounted = null
var _rules: Script = null
var _roster: RefCounted = null


## The game's story: the shared economy and profile when they are in the pack.
static func shared() -> RefCounted:
	if _shared == null:
		var eco: RefCounted = null
		if ResourceLoader.exists(ECONOMY):
			eco = (load(ECONOMY) as Script).call("shared")
		_shared = load(DIR + "story.gd").new(null, eco)
	return _shared


static func drop_shared() -> void:
	if _shared != null and _shared.get("run") != null:
		_shared.call("disarm")
	_shared = null


func _init(p_profile: RefCounted = null, p_economy: RefCounted = null) -> void:
	economy = p_economy
	profile = p_profile
	if profile == null and economy != null:
		profile = economy.get("profile")
	if ResourceLoader.exists(RULES):
		_rules = load(RULES) as Script
	if ResourceLoader.exists(ROSTER):
		_roster = (load(ROSTER) as Script).call("shared")
	load_all()


# --- Data ----------------------------------------------------------------------------

static func read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		return null
	return _ints(json.data)


## JSON numbers that are whole come back as int (as core/data.gd does).
static func _ints(v: Variant) -> Variant:
	if v is float and is_equal_approx(v, roundf(v)) and absf(v) < 1.0e9:
		return int(v)
	if v is Array:
		var out: Array = []
		for x: Variant in v:
			out.append(_ints(x))
		return out
	if v is Dictionary:
		var out := {}
		for k: Variant in v:
			out[k] = _ints(v[k])
		return out
	return v


## Reads every data file and checks it; problems lists what is wrong.
func load_all() -> Array:
	problems = []
	missions = {}
	radio = {}
	drivers = {}
	var d: Variant = read_json(DIR + "chapters.json")
	doc = d if d is Dictionary else {}
	if doc.is_empty():
		problems.append("chapters.json is missing or not an object")
		return problems
	places = doc.get("places", {})
	var dv: Variant = read_json(DIR + "drivers.json")
	if dv is Dictionary:
		chief = (dv as Dictionary).get("chief", {})
		for row: Dictionary in (dv as Dictionary).get("drivers", []):
			drivers[str(row.get("id", ""))] = row
	else:
		problems.append("drivers.json is missing or not an object")
	for ch: Dictionary in doc.get("chapters", []):
		for id: String in ch.get("missions", []):
			var m: Variant = read_json(DIR + "missions/%s.json" % id)
			if m is Dictionary:
				missions[id] = m
			else:
				problems.append("mission %s: missions/%s.json is missing or not an object" % [id, id])
		var r: Variant = read_json(DIR + str(ch.get("radio", "radio/c%d.json" % int(ch.get("n", 0)))))
		if r is Dictionary:
			radio[int(ch.get("n", 0))] = r
		else:
			problems.append("chapter %d: radio file missing" % int(ch.get("n", 0)))
	problems.append_array(validate())
	return problems


func chapters() -> Array:
	return doc.get("chapters", [])


func chapter_ids() -> Array:
	var out: Array = []
	for ch: Dictionary in chapters():
		out.append(int(ch["n"]))
	return out


func chapter(n: int) -> Dictionary:
	for ch: Dictionary in chapters():
		if int(ch.get("n", 0)) == n:
			return ch
	return {}


func mission(id: String) -> Dictionary:
	return missions.get(id, {})


func missions_of(n: int) -> Array:
	var out: Array = []
	for id: String in chapter(n).get("missions", []):
		if missions.has(id):
			out.append(missions[id])
	return out


## Every mission id in story order (chapter by chapter, as listed).
func order() -> Array:
	var out: Array = []
	for ch: Dictionary in chapters():
		out.append_array(ch.get("missions", []))
	return out


func driver_name(id: String) -> String:
	if id == "chief":
		return str(chief.get("name", "Crew chief"))
	return str(drivers.get(id, {}).get("name", id.capitalize()))


func place_name(place: String) -> String:
	return str(places.get(place, {}).get("name", place.capitalize()))


func type_name(type: String) -> String:
	return TYPE_NAMES.get(type, type.capitalize())


# --- Progress ------------------------------------------------------------------------

## The story key: the profile's own dictionary, or the memory copy.
func state() -> Dictionary:
	var s: Dictionary = memory
	if profile != null:
		var data: Dictionary = profile.get("data")
		if not data.has("story") or not data["story"] is Dictionary:
			data["story"] = {"stars": {}, "boss_won": [], "seen": []}
		s = data["story"]
	for key: String in ["stars", "series"]:
		if not s.has(key) or not s[key] is Dictionary:
			s[key] = {}
	for key: String in ["boss_won", "seen"]:
		if not s.has(key) or not s[key] is Array:
			s[key] = []
	if not RADIO_MODES.has(str(s.get("radio_mode", ""))):
		s["radio_mode"] = "all"
	return s


func _save() -> void:
	if profile != null and profile.has_method("save"):
		profile.call("save")


func stars(id: String) -> int:
	return clampi(int((state()["stars"] as Dictionary).get(id, 0)), 0, 3)


func complete(id: String) -> bool:
	return stars(id) >= 1


func chapter_stars(n: int) -> int:
	var total := 0
	for id: String in chapter(n).get("missions", []):
		total += stars(id)
	return total


func total_stars() -> int:
	var total := 0
	for id: String in order():
		total += stars(id)
	return total


func chapter_done(n: int) -> bool:
	var ids: Array = chapter(n).get("missions", [])
	return not ids.is_empty() and complete(str(ids[ids.size() - 1]))


## Chapter n opens when career district n opens (DESIGN.md 5A).
func chapter_open(n: int) -> bool:
	if chapter(n).is_empty():
		return false
	if profile != null and ResourceLoader.exists(CAREER):
		return bool((load(CAREER) as Script).call("district_unlocked", profile.get("data"), int(chapter(n).get("district", n))))
	return n <= districts_open


func mission_open(id: String) -> bool:
	var m := mission(id)
	if m.is_empty() or not chapter_open(int(m["chapter"])):
		return false
	for r: String in m.get("requires", []):
		if not complete(r):
			return false
	return true


## "" when open, else a short reason the screen shows.
func lock_reason(id: String) -> String:
	var m := mission(id)
	if m.is_empty():
		return "Not part of the story"
	var ch := int(m["chapter"])
	if not chapter_open(ch):
		return "Opens with district %d" % int(chapter(ch).get("district", ch))
	var missing: Array = []
	for r: String in m.get("requires", []):
		if not complete(r):
			missing.append(r)
	if missing.is_empty():
		return ""
	if str(m.get("slot", "")) == "boss":
		return "Finish the five required missions first"
	return "Finish %s first" % str(mission(str(missing[0])).get("title", missing[0]))


## The first open mission not yet done, in story order; else the first open
## mission short of three stars; else "".
func next_mission() -> String:
	for id: String in order():
		if mission_open(id) and not complete(id) and str(mission(id).get("slot", "")) != "optional":
			return id
	for id: String in order():
		if mission_open(id) and not complete(id):
			return id
	for id: String in order():
		if mission_open(id) and stars(id) < 3:
			return id
	return ""


## The ladder: seat 1 to 10, who holds it, whether you have taken it.
func seats() -> Array:
	var out: Array = []
	for row: Dictionary in doc.get("seats", []):
		var mid := str(row.get("taken_by", ""))
		var d := str(row.get("driver", ""))
		out.append({"seat": int(row.get("seat", 0)), "driver": d, "name": driver_name(d), "mission": mid,
				"chapter": int(mission(mid).get("chapter", 0)), "taken": complete(mid)})
	return out


func seats_taken() -> int:
	var n := 0
	for s: Dictionary in seats():
		if bool(s["taken"]):
			n += 1
	return n


func seen(key: String) -> bool:
	return (state()["seen"] as Array).has(key)


func mark_seen(key: String) -> void:
	var list: Array = state()["seen"]
	if not list.has(key):
		list.append(key)
		_save()


func radio_mode() -> String:
	return str(state()["radio_mode"])


## "all" (before and during), "before" (before the race only) or "off" (DESIGN.md 5A).
func set_radio_mode(mode: String) -> void:
	if RADIO_MODES.has(mode):
		state()["radio_mode"] = mode
		_save()


func series(id: String) -> Dictionary:
	var s: Variant = (state()["series"] as Dictionary).get(id, {})
	var d: Dictionary = s if s is Dictionary else {}
	return {"won": int(d.get("won", 0)), "lost": int(d.get("lost", 0)), "boss_down": bool(d.get("boss_down", false))}


# --- Places --------------------------------------------------------------------------

func place_ready(place: String) -> bool:
	var track := str(places.get(place, {}).get("track", place))
	return PlaceReady.in_dir(TRACKS + track)


## The place a mission runs at today: its own, else its stand-in, else "".
func mission_place(id: String) -> String:
	var m := mission(id)
	var p := str(m.get("place", ""))
	if place_ready(p):
		return p
	var f := str(m.get("fallback_place", ""))
	if not f.is_empty() and place_ready(f):
		return f
	return ""


func playable(id: String) -> bool:
	return not mission_place(id).is_empty()


## "Coming with Kiln District" for a mission whose place is not built yet.
func coming_text(id: String) -> String:
	if playable(id):
		return ""
	return "Coming with %s" % place_name(str(mission(id).get("place", "")))


## The place a track id belongs to ("" when none).
func place_of_track(track: String) -> String:
	for p: String in places:
		if str(places[p].get("track", p)) == track and place_ready(p):
			return p
	return ""


func track_doc(place: String) -> Dictionary:
	if _tracks.has(place):
		return _tracks[place]
	var track := str(places.get(place, {}).get("track", place))
	var d: Variant = read_json(TRACKS + track + "/track.json")
	_tracks[place] = d if d is Dictionary else {}
	return _tracks[place]


## [start_s, race_len, length] for a layout on a track (as race_manager.gd lays it out).
static func race_span(tdoc: Dictionary, layout: String, laps: int) -> Array:
	var length := float(tdoc.get("length_m", 0.0))
	if layout != "sprint":
		return [0.0, length * maxi(laps, 1), length]
	var span: Array = []
	var sprints: Array = tdoc.get("sprints", [])
	if not sprints.is_empty():
		span = sprints[0]
	if span.is_empty():
		span = [60.0, length - 10.0]
	var len_ := float(span[1]) - float(span[0])
	if len_ <= 0.0:
		len_ += length
	return [float(span[0]), len_, length]


## Seconds a clean car needs from race distance d0 to d1 (the track's speed profile).
static func reference_time(tdoc: Dictionary, start_s: float, d0: float, d1: float) -> float:
	var length := float(tdoc.get("length_m", 0.0))
	var speeds: Array = tdoc.get("speed_kmh", [])
	if length <= 0.0:
		return 0.0
	var t := 0.0
	var d := d0
	var step := 10.0
	while d < d1:
		var piece := minf(step, d1 - d)
		var v := 40.0
		if not speeds.is_empty():
			var s := fposmod(start_s + d + piece * 0.5, length)
			v = float(speeds[clampi(int(s / length * speeds.size()), 0, speeds.size() - 1)]) / 3.6
		t += piece / maxf(v, 1.0)
		d += piece
	return t


## Numbers that depend on the track: time gates, the chase clock and the
## seconds behind each star. {} when the place is not built.
func track_numbers(id: String, at: String = "") -> Dictionary:
	var m := mission(id)
	var place := at if not at.is_empty() else mission_place(id)
	if place.is_empty():
		return {}
	var tdoc := track_doc(place)
	if tdoc.is_empty():
		return {}
	var span := race_span(tdoc, str(m.get("layout", "laps")), int(m.get("laps", 1)))
	var start_s: float = span[0]
	var race_len: float = span[1]
	var out := {"race_len": race_len, "reference": reference_time(tdoc, start_s, 0.0, race_len) + LAUNCH_SECONDS}
	var p: Dictionary = m.get("params", {})
	if str(m["type"]) == "time_gates":
		var n := maxi(1, int(p.get("gates", 6)))
		var slack := float(p.get("slack", 1.25))
		var gates: Array = []
		var prev := 0.0
		var spare := 0.0
		var start := 0.0
		for i in n:
			var d := (race_len - 20.0) * float(i + 1) / float(n)
			var ref := reference_time(tdoc, start_s, prev, d)
			if i == 0:
				start = snappedf(ref * slack + LAUNCH_SECONDS, 0.1)
			else:
				gates.append([snappedf(prev, 0.1), snappedf(ref * slack, 0.1)])
			spare += ref * (slack - 1.0)
			prev = d
		# Each gate adds the time to the next; the last gate ends it.
		var shaped: Array = []
		for i in n:
			var d := (race_len - 20.0) * float(i + 1) / float(n)
			var bonus := float(gates[i][1]) if i < gates.size() else 0.0
			shaped.append([snappedf(d, 0.1), bonus])
		out["start"] = start
		out["gates"] = shaped
		out["spare"] = spare
	for st: Dictionary in m.get("stars", []):
		match str(st.get("kind", "")):
			"within":
				out["within"] = roundf(float(out["reference"]) * float(st.get("share", 0.8)))
			"time_left":
				if out.has("spare"):
					var key := "time_left_%d" % roundi(float(st.get("share", 0.3)) * 100.0)
					out[key] = maxf(1.0, roundf(float(out["spare"]) * float(st.get("share", 0.3))))
	return out


# --- Cars ----------------------------------------------------------------------------

func owned_cars() -> Array:
	if profile != null:
		return (profile.get("data") as Dictionary).get("owned_cars", ["blade"])
	return memory_cars


func rules_of(id: String) -> Dictionary:
	var m := mission(id)
	return {"level_cap": str(m.get("level_cap", "")), "drive_rule": str(m.get("drive_rule", "any")), "fairness": "capped"}


func car_fits(car_id: String, id: String) -> bool:
	if _rules == null:
		return true
	return bool((_rules.call("check", car_id, rules_of(id)) as Dictionary).get("ok", false))


func _level_of(car_id: String) -> String:
	if _roster != null and bool(_roster.call("has_car", car_id)):
		return str(_roster.call("level_of", car_id))
	return ""


func _drive_of(car_id: String) -> String:
	if _roster != null and bool(_roster.call("has_car", car_id)):
		return "hover" if bool(_roster.call("is_hover", car_id)) else "wheels"
	return "wheels"


func car_name(car_id: String) -> String:
	if _roster != null and bool(_roster.call("has_car", car_id)):
		return str((_roster.call("car", car_id) as Dictionary).get("name", car_id.capitalize()))
	return car_id.capitalize()


## The owned cars that meet a mission's cap and drive rule, highest level first.
func fitting_cars(id: String) -> Array:
	var out: Array = []
	for c: String in owned_cars():
		if car_fits(c, id):
			out.append(c)
	out.sort_custom(func(a: String, b: String) -> bool: return LEVELS.find(_level_of(a)) > LEVELS.find(_level_of(b)))
	return out


## The loaner a mission offers when you own nothing that fits (chapter 5 names its own).
func loaner(id: String) -> String:
	var m := mission(id)
	var given: Dictionary = chapter(int(m.get("chapter", 0))).get("loaners", {})
	var rule := str(m.get("drive_rule", "any"))
	if not given.is_empty():
		return str(given.get("hover" if rule == "hover" else "wheels", ""))
	if _rules != null:
		return str(_rules.call("loaner_for", rules_of(id)))
	return "blade"


## [car, is_loaner]: the wanted car when it fits, else the best owned car that
## fits, else the loaner. Chapter 5 hands out its Odyssey loaner unless you own
## an Odyssey car that fits.
func choose_car(id: String, wanted: String = "") -> Array:
	var m := mission(id)
	var fits := fitting_cars(id)
	if not wanted.is_empty() and fits.has(wanted):
		return [wanted, false]
	if not wanted.is_empty() and wanted == loaner(id):
		return [wanted, true]
	if profile != null:
		var last := str((profile.get("data") as Dictionary).get("last", {}).get("car", ""))
		if fits.has(last):
			return [last, false]
	var ch5 := not (chapter(int(m.get("chapter", 0))).get("loaners", {}) as Dictionary).is_empty()
	if not fits.is_empty() and (not ch5 or _level_of(str(fits[0])) == str(m.get("level_cap", ""))):
		return [fits[0], false]
	return [loaner(id), true]


## A driver's car for an event: their signature car at the level, keeping to the
## drive rule (their nearest level that fits, else any car of the level that fits).
func opponent_car(driver: String, level: String, rule: String) -> String:
	var cars: Dictionary = drivers.get(driver, {}).get("cars", {})
	var i := maxi(LEVELS.find(level), 0)
	var tries: Array = [i]
	for k in range(1, LEVELS.size()):
		tries.append(i - k)
	for k in range(1, LEVELS.size()):
		tries.append(i + k)
	for j: int in tries:
		if j < 0 or j >= LEVELS.size():
			continue
		var c := str(cars.get(LEVELS[j], ""))
		if not c.is_empty() and (rule == "any" or _drive_of(c) == rule):
			return c
	if _roster != null:
		for c: String in _roster.call("cars_at_level", level):
			if rule == "any" or _drive_of(c) == rule:
				return c
	return str(cars.get(level, "blade"))


# --- Race config ---------------------------------------------------------------------

## The race config for a mission (race/race.gd's shape). {} with last_error set
## when the mission cannot run yet. opts: difficulty, car, seed, and for tools
## and tests "place" (run it at another built place).
func build_config(id: String, opts: Dictionary = {}) -> Dictionary:
	last_error = ""
	var m := mission(id)
	if m.is_empty():
		last_error = "no mission " + id
		return {}
	var place := mission_place(id)
	var forced := str(opts.get("place", ""))
	if not forced.is_empty() and place_ready(forced):
		place = forced
	if place.is_empty():
		last_error = coming_text(id)
		return {}
	# The difficulty is the race's own and cannot be chosen (DESIGN.md 4D); opts.difficulty is ignored.
	var fixed := race_of(id)
	var difficulty := str(fixed.get("difficulty", "pro"))
	if not DIFFICULTIES.has(difficulty):
		difficulty = "pro"
	var pick := choose_car(id, str(opts.get("car", "")))
	var cap := str(m["level_cap"])
	var rule := str(m.get("drive_rule", "any"))
	var type := str(m["type"])
	var nums := track_numbers(id, place)
	var obj := {"id": id, "type": type, "layout": str(m["layout"])}
	var p: Dictionary = (m.get("params", {}) as Dictionary).duplicate(true)
	match type:
		"time_gates":
			obj["start"] = float(nums.get("start", 20.0))
			obj["gates"] = nums.get("gates", [])
		"boss":
			obj["boss"] = str(p.get("boss", m.get("driver", "")))
			var sr := series(id)
			obj["series"] = {"won": int(sr["won"]), "lost": int(sr["lost"])}
			obj["moves"] = m.get("boss_moves", [])
			obj["timing"] = str(m.get("boss_timing", "legend"))
		_:
			for k: String in p:
				if k != "slack":
					obj[k] = p[k]
	if m.has("script"):
		obj["script"] = str(m["script"])
	var slots := _slots(m, pick, cap, rule)
	var cfg := {
		"mode": "circuit", "layout": str(m["layout"]), "laps": int(m.get("laps", 1)), "difficulty": difficulty,
		"track": str(places.get(place, {}).get("track", place)), "seed": int(opts.get("seed", _seed(id))),
		"level_cap": cap, "drive_rule": rule, "skills": str(m.get("skills", "on")), "fairness": "capped",
		"event_type": "story", "event_id": id, "opponents": "ai", "grid": slots.size(), "slots": slots,
		"mission": obj, "player_car": pick[0], "player_loaner": pick[1],
		# Opponents are set to the race's rating, never to the player's car (rating/rating.gd opponent_stats).
		"race_rating": int(fixed.get("rating", 0)), "opponent_rating": int(fixed.get("rating", 0)),
		"player_rating": car_rating(str(pick[0]), bool(pick[1])),
	}
	# The mission's own light, only at the mission's own place (a stand in place has other lights).
	if m.has("light") and place == str(m["place"]):
		cfg["light"] = str(m["light"])
	return cfg


## {rating, difficulty} fixed for a mission (rating/races.json), or {}.
func race_of(id: String) -> Dictionary:
	var r: Script = load(RATING) as Script
	return r.call("race_for_mission", id) if r != null else {}


## A car's rating with the upgrades the player has bought (a loaner has none: stage 0).
func car_rating(car_id: String, is_loaner: bool = false) -> int:
	var r: Script = load(RATING) as Script
	if r == null or car_id.is_empty():
		return 0
	if economy != null and not is_loaner and economy.has_method("car_rating"):
		return int(economy.call("car_rating", car_id))
	return int(r.call("rating", car_id, {}))


## What the brief shows before a race: the race's rating, the car's, the verdict in words and
## colour, and the next step. {race_rating, car_rating, difficulty, tone, words, colour, symbol, diff,
## step: {kind, text, reach, cars}}.
func race_view(id: String, car_id: String, is_loaner: bool = false) -> Dictionary:
	var r: Script = load(RATING) as Script
	var fixed := race_of(id)
	if r == null or fixed.is_empty():
		return {}
	var mine := car_rating(car_id, is_loaner)
	var cmp: Dictionary = r.call("compare", mine, int(fixed["rating"]))
	var stages: Dictionary = {}
	var owned: Dictionary = {}
	if economy != null and not is_loaner and economy.has_method("upgrade_stages"):
		stages = economy.call("upgrade_stages", car_id)
	for c: String in fitting_cars(id):
		owned[c] = car_rating(c)
	var step: Dictionary = {"kind": "none", "text": "", "reach": mine, "cars": []}
	if not is_loaner:
		step = r.call("next_step", car_id, stages, int(fixed["rating"]), owned)
	elif str(cmp["tone"]) != "green":
		step = {"kind": "swap", "text": "A loaner has no upgrades. Choose a car of your own", "reach": mine, "cars": owned.keys()}
	cmp["race_rating"] = int(fixed["rating"])
	cmp["car_rating"] = mine
	cmp["difficulty"] = str(fixed["difficulty"])
	cmp["step"] = step
	return cmp


func _seed(id: String) -> int:
	return absi(hash(id)) % 100000 + 1


func _slots(m: Dictionary, pick: Array, cap: String, rule: String) -> Array:
	var type := str(m["type"])
	var me := {"id": "p1", "kind": "human", "device": "any", "car": str(pick[0]), "name": "You", "loaner": bool(pick[1])}
	var key: Array = [str(m.get("driver", ""))]
	var p: Dictionary = m.get("params", {})
	for k: String in ["target", "boss"]:
		if p.has(k):
			key.append(str(p[k]))
	key.append_array(p.get("targets", []))
	var below: String = LEVELS[maxi(LEVELS.find(cap) - 1, 0)]
	var others: Array = []
	var n := 0
	for d: String in m.get("field", []):
		var lvl := cap if key.has(d) or n % 2 == 0 else below
		if not key.has(d):
			n += 1
		var row: Dictionary = drivers.get(d, {})
		others.append({"id": d, "kind": "ai", "car": opponent_car(d, lvl, rule), "name": str(row.get("name", d.capitalize())),
				"style": str(row.get("ai_style", ""))})
	var pod_doc: Dictionary = doc.get("pod", {})
	var pod := {"id": str(p.get("pod", "pod")), "kind": "rail", "car": str(pod_doc.get("car", "ridge")),
			"name": str(pod_doc.get("name", "Crew pod")), "pace": float(pod_doc.get("pace", 0.8))}
	# Grid order: the front of the list starts at the front.
	match type:
		"chase", "boss":
			return others.slice(0, 1) + [me] + others.slice(1)
		"escape":
			return [me] + others
		"escort":
			return [pod, me] + others
		"time_gates", "drift_trial":
			return [me]
	return others + [me]


## Builds the config and listens for its result on the bus.
func begin(id: String, opts: Dictionary = {}) -> Dictionary:
	var cfg := build_config(id, opts)
	if cfg.is_empty():
		return {}
	disarm()
	run = Run.new(self, cfg)
	run.call("arm")
	return cfg


func disarm() -> void:
	if run != null:
		run.call("disarm")
		run = null


# --- Results -------------------------------------------------------------------------

## Takes a story race's results (race_manager.gd's results, or a stub with the
## same keys plus "watch" for the run's own notes) and returns the outcome:
## {mission, state, decided, stars, star_flags, new_stars, first, paid,
##  series, seat, next, radio, reason, chapter}.
func handle_result(results: Dictionary) -> Dictionary:
	var id := str(results.get("event_id", ""))
	var m := mission(id)
	if m.is_empty():
		return {}
	var w: Dictionary = results.get("watch", {})
	if w.is_empty() and run != null and str(run.get("mission_id")) == id:
		w = run.get("data")
	var summary: Dictionary = results.get("mission", {})
	var state_ := str(summary.get("state", ""))
	if state_.is_empty():
		state_ = "won" if int(results.get("place", 0)) == 1 else "failed"
	var type := str(m["type"])
	var out := {"mission": id, "chapter": int(m["chapter"]), "title": str(m["title"]), "reason": str(summary.get("reason", "")),
			"stars": 0, "star_flags": [false, false, false], "new_stars": 0, "first": false,
			"paid": {"coins": 0, "embers": 0}, "seat": 0, "series": {}, "decided": true}
	var sr := {}
	if type == "boss":
		sr = series(id)
		var heat_won := state_ in ["won", "heat_won"]
		if heat_won:
			sr["won"] = int(sr["won"]) + 1
		else:
			sr["lost"] = int(sr["lost"]) + 1
		var boss := str((m.get("params", {}) as Dictionary).get("boss", m.get("driver", "")))
		for t: Dictionary in w.get("takedowns", []):
			if str(t.get("victim", "")) == boss:
				sr["boss_down"] = true
		if int(sr["won"]) >= HEATS_TO_WIN:
			state_ = "won"
		elif int(sr["lost"]) >= HEATS_TO_WIN:
			state_ = "failed"
		else:
			state_ = "heat_won" if heat_won else "heat_lost"
			out["decided"] = false
		var all_series: Dictionary = state()["series"]
		if bool(out["decided"]):
			all_series.erase(id)
		else:
			all_series[id] = sr.duplicate()
		out["series"] = sr.duplicate()
	out["state"] = state_
	var car := str(results.get("car", ""))
	var is_loaner := bool(results.get("loaner", false))
	if economy != null and not car.is_empty() and int(results.get("mastery", 0)) > 0:
		economy.call("add_mastery", car, int(results.get("mastery", 0)), is_loaner)
	if state_ == "won":
		var flags: Array = []
		for st: Dictionary in m.get("stars", []):
			flags.append(star_met(id, st, results, w, sr))
		var n := 0
		for f: bool in flags:
			n += 1 if f else 0
		out["star_flags"] = flags
		out["stars"] = n
		var before := stars(id)
		out["first"] = before < 1
		out["new_stars"] = maxi(n - before, 0)
		out["paid"] = _pay(id, n, str(results.get("difficulty", "pro")), is_loaner)
		if m.has("seat"):
			out["seat"] = int(m["seat"])
	elif state_ == "failed":
		out["stars"] = 0
	if not bool(out["decided"]):
		_save()
	else:
		Events.bus().mission_result.emit(id, int(out["stars"]))
	var after := "win" if state_ == "won" else ("loss" if state_ == "failed" else state_)
	out["radio"] = radio_after(id, after)
	out["next"] = next_mission()
	last_outcome = out
	outcome_ready.emit(out)
	return out


## Pays through the economy (or, without one, keeps the stars), {coins, embers}.
func _pay(id: String, n: int, difficulty: String, is_loaner: bool) -> Dictionary:
	var m := mission(id)
	var rw: Dictionary = m.get("reward", {})
	var boss := bool(rw.get("boss", false))
	if economy != null:
		var r: Dictionary = economy.call("earn_story_mission", id, int(rw.get("district", m["chapter"])), n, difficulty,
				{"loaner": is_loaner, "boss": boss, "driver": str(m.get("driver", "")),
				"chapter_final": bool(rw.get("chapter_final", false))})
		return {"coins": int(r.get("coins", 0)), "embers": int(r.get("embers", 0))}
	var held: Dictionary = state()["stars"]
	held[id] = maxi(n, int(held.get(id, 0)))
	if boss:
		var won: Array = state()["boss_won"]
		if not won.has(id):
			won.append(id)
	_save()
	return {"coins": 0, "embers": 0}


func _takedowns_of(w: Dictionary, victims: Array) -> Array:
	var out: Array = []
	for t: Dictionary in w.get("takedowns", []):
		if victims.has(str(t.get("victim", ""))):
			out.append(t)
	return out


## Did this run earn this star?
func star_met(id: String, st: Dictionary, results: Dictionary, w: Dictionary, sr: Dictionary = {}) -> bool:
	var m := mission(id)
	var p: Dictionary = m.get("params", {})
	var data: Dictionary = (results.get("mission", {}) as Dictionary).get("data", {})
	var nums := track_numbers(id, place_of_track(str(results.get("track", ""))))
	match str(st.get("kind", "")):
		"complete":
			return true
		"margin":
			var mine := float(results.get("time", -1.0))
			var second := -1.0
			for row: Dictionary in results.get("rows", []):
				if int(row.get("place", 0)) == 2:
					second = float(row.get("time", -1.0)) if bool(row.get("finished", true)) else -1.0
			if mine < 0.0:
				return false
			return second < 0.0 or second - mine >= float(st.get("seconds", 1.0)) - 0.0001
		"no_wrecks":
			return int(results.get("wrecks", w.get("wrecks", 0))) == 0
		"within":
			var at := float(w.get("decided_clock", -1.0))
			return at >= 0.0 and at <= float(nums.get("within", 0.0))
		"unleash_takedown":
			for t: Dictionary in _takedowns_of(w, [str(p.get("target", ""))]):
				if bool(t.get("unleash", false)) or str(t.get("cause", "")) == "unleash":
					return true
			return false
		"charge":
			return int(w.get("cells", 0)) >= int(st.get("cells", 3))
		"within_laps":
			return int(w.get("decided_laps", 99)) < int(st.get("laps", 2))
		"distinct_causes":
			var targets: Array = p.get("targets", [])
			var victims := {}
			var causes := {}
			for t: Dictionary in _takedowns_of(w, targets):
				if not victims.has(str(t["victim"])):
					victims[str(t["victim"])] = true
					causes[str(t.get("cause", ""))] = true
			return victims.size() >= int(p.get("count", targets.size())) and causes.size() == victims.size()
		"time_left":
			var key := "time_left_%d" % roundi(float(st.get("share", 0.3)) * 100.0)
			var left := float((data.get("timers", {}) as Dictionary).get("clock", -1.0))
			return nums.has(key) and left >= float(nums[key])
		"pod_clean":
			return int(data.get("hits", 1)) == 0
		"hunters_down":
			return _takedowns_of(w, p.get("hunters", [])).size() >= int(st.get("count", 1))
		"cells":
			return int(data.get("cells", 0)) >= int(st.get("cells", 12))
		"clean_exits":
			return int(data.get("exits", 0)) >= 1 and int(data.get("clean", 0)) >= int(data.get("exits", 0))
		"sweep":
			return int(sr.get("lost", 1)) == 0
		"boss_takedown":
			return bool(sr.get("boss_down", false))
	return false


# --- Rewards -------------------------------------------------------------------------

func catalog() -> RefCounted:
	if economy != null:
		return economy.get("catalog")
	if _catalog == null and ResourceLoader.exists(CATALOG):
		_catalog = (load(CATALOG) as Script).call("load_all")
	return _catalog


## What a first completion pays, read from the economy's tables (rewards.json):
## {coins, embers, star_coins, star_embers, replay, paint, tint}.
func reward_preview(id: String, difficulty: String = "pro", is_loaner: bool = false) -> Dictionary:
	var m := mission(id)
	var c := catalog()
	if m.is_empty() or c == null:
		return {}
	var rewards: Dictionary = c.get("rewards")
	var cfg: Dictionary = rewards.get("story", {})
	var rw: Dictionary = m.get("reward", {})
	var dm := float(c.call("district_mult", int(rw.get("district", m["chapter"]))))
	var dmult := float((rewards.get("difficulty", {}) as Dictionary).get(difficulty, 1.0))
	var lm := float(rewards.get("loaner", 0.8)) if is_loaner else 1.0
	var e := float(cfg.get("win_embers", 0)) * dm * lm
	if bool(rw.get("boss", false)):
		e += float(cfg.get("boss_embers", 0))
	return {"coins": roundi(float(cfg.get("win_coins", 0)) * dm * dmult * lm), "embers": roundi(e),
			"star_coins": int(cfg.get("star_coins", 0)), "star_embers": int(cfg.get("star_embers", 0)),
			"replay": float(cfg.get("replay", 0.5)),
			"paint": bool(rw.get("boss", false)), "tint": bool(rw.get("chapter_final", false))}


# --- Words ---------------------------------------------------------------------------

## One line saying what to do.
func objective_text(id: String) -> String:
	var m := mission(id)
	var p: Dictionary = m.get("params", {})
	match str(m.get("type", "")):
		"race":
			return "Finish first over %d laps." % int(m.get("laps", 3)) if str(m["layout"]) == "laps" else "Finish first."
		"chase":
			return "Take %s down before the end of the Sprint." % driver_name(str(p.get("target", "")))
		"escape":
			if int(p.get("survive", 0)) > 0:
				return "Survive %d seconds with %d hunters on you. Two wrecks fail it." % [int(p["survive"]), (p.get("hunters", []) as Array).size()]
			return "Reach the end ahead of %d hunters. Two wrecks fail it." % (p.get("hunters", []) as Array).size()
		"takedown_targets":
			return "Take down %d marked cars inside %d laps." % [int(p.get("count", 4)), int(p.get("laps", 3))]
		"time_gates":
			return "Reach %d gates before the clock runs out. Each gate adds time." % int(p.get("gates", 6))
		"escort":
			return "Keep the crew pod running to the end. %d takedowns of the pod fail it." % int(p.get("hits", 3))
		"drift_trial":
			return "Fill %d Charge cells from drifting in one lap." % int(p.get("cells", 9))
		"boss":
			return "Win two of three Sprint heats against %s." % driver_name(str(p.get("boss", m.get("driver", ""))))
	return ""


func star_texts(id: String) -> Array:
	var m := mission(id)
	var p: Dictionary = m.get("params", {})
	var nums := track_numbers(id)
	var out: Array = []
	for st: Dictionary in m.get("stars", []):
		var t := ""
		match str(st.get("kind", "")):
			"complete":
				t = {"race": "Win", "chase": "Take the target down", "escape": "Escape", "takedown_targets": "Every mark down",
						"time_gates": "Make every gate", "escort": "The pod finishes", "drift_trial": "Fill %d cells" % int(p.get("cells", 9)),
						"boss": "Win the series"}.get(str(m["type"]), "Finish")
			"margin":
				t = "Win by %s s or more" % _num(float(st.get("seconds", 1.0)))
			"no_wrecks":
				t = "No wrecks"
			"within":
				t = "Take the target down inside %s" % _clock(float(nums["within"])) if nums.has("within") else "Take the target down early"
			"unleash_takedown":
				t = "The takedown comes during Unleash"
			"charge":
				t = "Fill %d Charge cells on the way" % int(st.get("cells", 3))
			"within_laps":
				t = "Every mark down inside %d laps" % int(st.get("laps", 2))
			"distinct_causes":
				t = "Each takedown a different way"
			"time_left":
				var key := "time_left_%d" % roundi(float(st.get("share", 0.3)) * 100.0)
				t = "Finish with %d s on the clock" % int(nums[key]) if nums.has(key) else "Finish with time on the clock"
			"pod_clean":
				t = "The pod is never taken down"
			"hunters_down":
				var c := int(st.get("count", 1))
				t = "Take down %d hunter%s" % [c, "" if c == 1 else "s"]
			"cells":
				t = "Fill %d cells" % int(st.get("cells", 12))
			"clean_exits":
				t = "Every drift exit clean"
			"sweep":
				t = "Win two heats to none"
			"boss_takedown":
				t = "Take the boss down in any heat"
		out.append(t)
	return out


func layout_text(id: String) -> String:
	var m := mission(id)
	if str(m.get("layout", "")) == "sprint":
		return "Sprint"
	var laps := int(m.get("laps", 1))
	return "Circuit, %d lap%s" % [laps, "" if laps == 1 else "s"]


func drive_text(rule: String) -> String:
	return {"wheels": "Wheels only", "hover": "Hover only"}.get(rule, "Any drive")


static func _num(v: float) -> String:
	return str(int(v)) if is_equal_approx(v, roundf(v)) else "%.1f" % v


static func _clock(t: float) -> String:
	return "%d:%02d" % [int(t) / 60, int(t) % 60]


# --- Radio ---------------------------------------------------------------------------

func _radio_of(id: String) -> Dictionary:
	var m := mission(id)
	var r: Dictionary = radio.get(int(m.get("chapter", 0)), {})
	return (r.get("missions", {}) as Dictionary).get(id, {})


func _line(row: Variant) -> Array:
	if row is Array and (row as Array).size() >= 2:
		return [str(row[0]), driver_name(str(row[0])), str(row[1])]
	return []


## [[speaker, name, text], ...] said on the brief before the race.
func radio_before(id: String) -> Array:
	var out: Array = []
	if radio_mode() == "off":
		return out
	for row: Variant in _radio_of(id).get("before", []):
		out.append(_line(row))
	return out


## Lines after the race: "win", "loss", "heat_won", "heat_lost".
func radio_after(id: String, key: String) -> Array:
	var out: Array = []
	if radio_mode() == "off":
		return out
	for row: Variant in _radio_of(id).get(key, []):
		out.append(_line(row))
	return out


## One line for a moment in the race (the mission's own, else the chapter's pool).
func radio_during(id: String, moment: String, index: int = 0) -> Array:
	var own: Array = (_radio_of(id).get("during", {}) as Dictionary).get(moment, [])
	if not own.is_empty():
		return _line(own[index % own.size()])
	var r: Dictionary = radio.get(int(mission(id).get("chapter", 0)), {})
	var pool: Array = (r.get("pools", {}) as Dictionary).get(moment, [])
	if pool.is_empty():
		return []
	return _line(pool[(index + int(mission(id).get("order", 0))) % pool.size()])


## Every line in the story: [where, speaker, text] (tests check them all).
func all_lines() -> Array:
	var out: Array = []
	for n: int in radio:
		var r: Dictionary = radio[n]
		for moment: String in (r.get("pools", {}) as Dictionary):
			for row: Array in r["pools"][moment]:
				out.append(["c%d pool %s" % [n, moment], str(row[0]), str(row[1])])
		for id: String in (r.get("missions", {}) as Dictionary):
			var mr: Dictionary = r["missions"][id]
			for key: String in ["before"] + AFTER:
				for row: Array in mr.get(key, []):
					out.append(["%s %s" % [id, key], str(row[0]), str(row[1])])
			for moment: String in (mr.get("during", {}) as Dictionary):
				for row: Array in mr["during"][moment]:
					out.append(["%s %s" % [id, moment], str(row[0]), str(row[1])])
	return out


static func line_problem(text: String) -> String:
	var words := text.strip_edges().split(" ", false).size()
	if words > MAX_WORDS:
		return "%d words (at most %d)" % [words, MAX_WORDS]
	if text.length() >= MAX_CHARS:
		return "%d characters (under %d)" % [text.length(), MAX_CHARS]
	if text.strip_edges().is_empty():
		return "empty"
	return ""


# --- Checks --------------------------------------------------------------------------

## Every data rule the story relies on; [] when sound.
func validate() -> Array:
	var p: Array = []
	var chs := chapters()
	if chs.size() != 5:
		p.append("the story needs 5 chapters, has %d" % chs.size())
	var seen_ids := {}
	var prev_type := ""
	for ch: Dictionary in chs:
		var n := int(ch.get("n", 0))
		var ids: Array = ch.get("missions", [])
		if ids.size() != 8:
			p.append("chapter %d needs 8 missions, has %d" % [n, ids.size()])
		if not LEVELS.has(str(ch.get("cap", ""))):
			p.append("chapter %d: unknown cap %s" % [n, ch.get("cap", "")])
		for pl: String in ch.get("places", []):
			if not places.has(pl):
				p.append("chapter %d: unknown place %s" % [n, pl])
		var slots := {"required": 0, "optional": 0, "boss": 0}
		for i in ids.size():
			var id := str(ids[i])
			if seen_ids.has(id):
				p.append("mission id %s used twice" % id)
			seen_ids[id] = true
			var m := mission(id)
			if m.is_empty():
				continue
			p.append_array(_check_mission(m, ch))
			var slot := str(m.get("slot", ""))
			slots[slot] = int(slots.get(slot, 0)) + 1
			var type := str(m.get("type", ""))
			if type == prev_type:
				p.append("%s: same type (%s) as the mission before it" % [id, type])
			prev_type = type
			if i == ids.size() - 1 and (type != "boss" or str((m.get("params", {}) as Dictionary).get("boss", "")) != str(ch.get("boss", ""))):
				p.append("chapter %d must end on its boss race against %s" % [n, ch.get("boss", "")])
		if int(slots["required"]) != 5 or int(slots["optional"]) != 2 or int(slots["boss"]) != 1:
			p.append("chapter %d needs 5 required, 2 optional and 1 boss mission: %s" % [n, str(slots)])
	var seat_drivers := {}
	for row: Dictionary in doc.get("seats", []):
		var d := str(row.get("driver", ""))
		if not drivers.has(d):
			p.append("seat %s: unknown driver %s" % [row.get("seat", "?"), d])
		if seat_drivers.has(d):
			p.append("seat: %s holds two seats" % d)
		seat_drivers[d] = true
		var mid := str(row.get("taken_by", ""))
		if mission(mid).is_empty():
			p.append("seat %s: taken by unknown mission %s" % [row.get("seat", "?"), mid])
		elif int(mission(mid).get("seat", 0)) != int(row.get("seat", 0)):
			p.append("seat %s: mission %s does not name it" % [row.get("seat", "?"), mid])
	if seat_drivers.size() != 10:
		p.append("the ladder needs ten seats with ten drivers, has %d" % seat_drivers.size())
	for line: Array in all_lines():
		var why := line_problem(str(line[2]))
		if not why.is_empty():
			p.append("radio %s: \"%s\" is %s" % [line[0], line[2], why])
		if str(line[1]) != "chief" and not drivers.has(str(line[1])):
			p.append("radio %s: unknown speaker %s" % [line[0], line[1]])
	return p


func _check_mission(m: Dictionary, ch: Dictionary) -> Array:
	var p: Array = []
	var id := str(m.get("id", ""))
	for key: String in ["id", "chapter", "title", "brief", "type", "params", "place", "layout", "level_cap", "drive_rule", "stars", "reward", "requires"]:
		if not m.has(key):
			p.append("%s: no %s" % [id, key])
	if not p.is_empty():
		return p
	var type := str(m["type"])
	if not TYPES.has(type):
		p.append("%s: unknown type %s" % [id, type])
	var script := str(m.get("script", RACE_OBJECTIVES + type + ".gd"))
	if not ResourceLoader.exists(script):
		p.append("%s: objective script %s does not exist" % [id, script])
	if int(m["chapter"]) != int(ch.get("n", 0)):
		p.append("%s: chapter %d but listed in chapter %d" % [id, int(m["chapter"]), int(ch.get("n", 0))])
	if str(m["level_cap"]) != str(ch.get("cap", "")):
		p.append("%s: cap %s is not the chapter's %s" % [id, m["level_cap"], ch.get("cap", "")])
	if not DRIVE_RULES.has(str(m["drive_rule"])):
		p.append("%s: unknown drive rule %s" % [id, m["drive_rule"]])
	if not places.has(str(m["place"])):
		p.append("%s: unknown place %s" % [id, m["place"]])
	if not (ch.get("places", []) as Array).has(str(m["place"])):
		p.append("%s: place %s is not one of chapter %d's" % [id, m["place"], int(ch.get("n", 0))])
	if m.has("fallback_place") and not places.has(str(m["fallback_place"])):
		p.append("%s: unknown stand-in place %s" % [id, m["fallback_place"]])
	if not str(m["layout"]) in ["laps", "sprint"]:
		p.append("%s: unknown layout %s" % [id, m["layout"]])
	var brief: Array = m["brief"]
	if brief.is_empty() or brief.size() > 2:
		p.append("%s: the brief needs one or two lines" % id)
	for b: String in brief:
		if b.length() >= MAX_CHARS:
			p.append("%s: brief line over %d characters" % [id, MAX_CHARS])
	var d := str(m.get("driver", ""))
	if not d.is_empty() and not drivers.has(d):
		p.append("%s: unknown driver %s" % [id, d])
	for f: String in m.get("field", []):
		if not drivers.has(f):
			p.append("%s: unknown driver %s in the field" % [id, f])
	var pr: Dictionary = m["params"]
	var refs: Array = []
	for k: String in ["target", "boss"]:
		if pr.has(k):
			refs.append(str(pr[k]))
	refs.append_array(pr.get("targets", []))
	refs.append_array(pr.get("hunters", []))
	for r: String in refs:
		if not drivers.has(r):
			p.append("%s: unknown driver %s" % [id, r])
		elif not (m.get("field", []) as Array).has(r):
			p.append("%s: %s is not in the field" % [id, r])
	match type:
		"chase":
			if not pr.has("target"):
				p.append("%s: a chase needs a target" % id)
		"escape":
			if (pr.get("hunters", []) as Array).size() != 3:
				p.append("%s: an escape needs 3 hunters" % id)
		"takedown_targets":
			if (pr.get("targets", []) as Array).size() != 4 or int(pr.get("laps", 0)) != 3:
				p.append("%s: takedown targets needs 4 marked cars and 3 laps" % id)
		"escort":
			if (pr.get("hunters", []) as Array).is_empty() or str(pr.get("pod", "")).is_empty():
				p.append("%s: an escort needs a pod and hunters" % id)
		"drift_trial":
			if int(pr.get("cells", 0)) != 9 or int(m.get("laps", 0)) != 1:
				p.append("%s: a drift trial is 9 cells in one lap" % id)
		"boss":
			if (m.get("boss_moves", []) as Array).size() != 3:
				p.append("%s: a boss needs one scripted move per heat" % id)
			if not pr.has("boss"):
				p.append("%s: a boss mission names its boss" % id)
	var sts: Array = m["stars"]
	if sts.size() != 3 or str((sts[0] as Dictionary).get("kind", "")) != "complete":
		p.append("%s: three stars, the first for completing it" % id)
	else:
		for i in range(1, 3):
			var k := str((sts[i] as Dictionary).get("kind", ""))
			if not (STAR_KINDS.get(type, []) as Array).has(k):
				p.append("%s: star kind %s does not fit a %s" % [id, k, type])
	var rw: Dictionary = m["reward"]
	for bad: String in ["coins", "embers", "amount"]:
		if rw.has(bad):
			p.append("%s: rewards come from the economy's tables, not the mission file" % id)
	if int(rw.get("district", 0)) != int(ch.get("district", 0)):
		p.append("%s: reward district is not the chapter's" % id)
	if bool(rw.get("boss", false)) != (type == "boss"):
		p.append("%s: boss reward flag does not match the type" % id)
	for r: String in m["requires"]:
		if mission(r).is_empty():
			p.append("%s: requires unknown mission %s" % [id, r])
	for r: String in m.get("unlocks", []):
		if not (mission(r).get("requires", []) as Array).has(id):
			p.append("%s: unlocks %s, which does not require it" % [id, r])
	var rd := _radio_of(id)
	if (rd.get("before", []) as Array).size() < 1:
		p.append("%s: no radio before the race" % id)
	for key: String in ["win", "loss"]:
		if (rd.get(key, []) as Array).is_empty():
			p.append("%s: no radio after a %s" % [id, key])
	if type == "boss":
		for key: String in ["heat_won", "heat_lost"]:
			if (rd.get(key, []) as Array).is_empty():
				p.append("%s: no radio for %s" % [id, key])
	var before_and_during := (rd.get("before", []) as Array).size() + mini((rd.get("during", {}) as Dictionary).size(), MAX_DURING)
	if before_and_during < 2 or (rd.get("before", []) as Array).size() + MAX_DURING > 6:
		p.append("%s: radio needs two to six lines before and during" % id)
	return p


# --- The run: listens to one story race on the bus -----------------------------------

class Run extends RefCounted:
	var story: RefCounted
	var config := {}
	var mission_id := ""
	var manager: Node = null
	## Notes for the stars: takedowns [{victim, cause, unleash, clock, laps}], wrecks,
	## cells, laps, finish {car: [place, time]}, decided_clock, decided_laps, radio [lines].
	var data := {}
	var handled := false
	var _said := {}
	var _during := 0
	var _best := 99
	var _place := 0
	var _conns: Array = []

	func _init(p_story: RefCounted, cfg: Dictionary) -> void:
		story = p_story
		config = cfg
		mission_id = str(cfg.get("event_id", ""))
		reset()

	func reset() -> void:
		data = {"takedowns": [], "wrecks": 0, "cells": 0, "laps": 0, "finish": {}, "decided_clock": -1.0,
				"decided_laps": 99, "unleash": false, "radio": []}
		handled = false
		_said = {}
		_during = 0
		_best = 99
		_place = 0

	func arm() -> void:
		var bus := Events.bus()
		_hook(bus, "race_state", _on_state)
		_hook(bus, "position_changed", _on_position)
		_hook(bus, "takedown", _on_takedown)
		_hook(bus, "wreck", _on_wreck)
		_hook(bus, "unleash", _on_unleash)
		_hook(bus, "cell_filled", _on_cell)
		_hook(bus, "lap", _on_lap)
		_hook(bus, "finished", _on_finished)
		_hook(bus, "objective", _on_objective)
		_hook(bus, "event_result", _on_event_result)

	func _hook(bus: Object, sig: String, c: Callable) -> void:
		if not bus.is_connected(sig, c):
			bus.connect(sig, c)
			_conns.append([bus, sig, c])

	func disarm() -> void:
		for row: Array in _conns:
			var bus: Variant = row[0]  # a freed bus cannot be assigned to a typed Object
			if is_instance_valid(bus) and bus.is_connected(row[1], row[2]):
				bus.disconnect(row[1], row[2])
		_conns = []

	static func is_me(car: String) -> bool:
		return car == "p1" or car == "player"

	func clock() -> float:
		if manager != null and is_instance_valid(manager):
			return float(manager.get("clock"))
		return -1.0

	func _find_manager() -> void:
		var tree := Engine.get_main_loop() as SceneTree
		if tree == null:
			return
		for n: Node in tree.root.find_children("RaceManager", "", true, false):
			var cfg: Variant = n.get("config")
			if cfg is Dictionary and str((cfg as Dictionary).get("event_id", "")) == mission_id:
				if n != manager:
					manager = n
					reset()
					_attach_radio(n.get_parent())
				return

	func _attach_radio(race: Node) -> void:
		if race == null or not bool(story.get("attach_radio")) or not ResourceLoader.exists(RADIO_STRIP):
			return
		if race.get_node_or_null("StoryRadio") != null:
			return
		var strip: Node = (load(RADIO_STRIP) as Script).new()
		strip.name = "StoryRadio"
		strip.set("story", story)
		strip.set("run", self)
		race.add_child(strip)

	func _on_state(s: String) -> void:
		if s in ["Loading", "Grid", "Countdown", "Refused"]:
			_find_manager()

	func _on_position(car: String, place: int) -> void:
		if not is_me(car):
			return
		var settled := clock() >= SETTLE_SECONDS
		if _place > 0 and settled:
			if place < _place:
				say("first_overtake")
			elif place > _place and (place >= _best + 2 or place >= 3):
				say("falling_behind")
		_place = place
		if settled:
			_best = mini(_best, place)

	func _on_takedown(attacker: String, victim: String, cause: String) -> void:
		if not is_me(attacker):
			return
		(data["takedowns"] as Array).append({"victim": victim, "cause": cause, "unleash": bool(data["unleash"]),
				"clock": clock(), "laps": int(data["laps"])})
		say("takedown")

	func _on_wreck(car: String, _point: Vector3, _strength: float) -> void:
		if is_me(car):
			data["wrecks"] = int(data["wrecks"]) + 1
			say("wreck")

	func _on_unleash(car: String, on: bool) -> void:
		if is_me(car):
			data["unleash"] = on

	func _on_cell(car: String, _cells: int) -> void:
		if is_me(car):
			data["cells"] = int(data["cells"]) + 1

	func _on_lap(car: String, n: int, _time: float) -> void:
		if not is_me(car):
			return
		data["laps"] = n
		var laps := int(config.get("laps", 1))
		if str(config.get("layout", "laps")) == "laps" and laps >= 2 and n == laps - 1:
			say("last_lap")

	func _on_finished(car: String, place: int, time: float) -> void:
		(data["finish"] as Dictionary)[car] = [place, time]

	func _on_objective(id: String, state_: String, _progress: float) -> void:
		if id != mission_id:
			return
		data["decided_clock"] = clock()
		data["decided_laps"] = int(data["laps"])
		data["objective"] = state_

	func _on_event_result(event_id: String, _mode: String, difficulty: String, place: int, car_id: String, _cap: String) -> void:
		if event_id != mission_id or handled:
			return
		handled = true
		var results := {}
		if manager != null and is_instance_valid(manager):
			var r: Variant = manager.get("results")
			if r is Dictionary and str((r as Dictionary).get("event_id", "")) == mission_id:
				results = (r as Dictionary).duplicate(true)
		if results.is_empty():
			results = {"event_id": event_id, "place": place, "car": car_id, "difficulty": difficulty}
		results["watch"] = data.duplicate(true)
		story.call("handle_result", results)

	## Called every frame by the radio strip: moments the bus does not announce.
	func poll() -> void:
		if manager == null or not is_instance_valid(manager) or str(manager.get("state")) != "Racing":
			return
		var type := str((config.get("mission", {}) as Dictionary).get("type", ""))
		var laps := int(config.get("laps", 1))
		if str(config.get("layout", "")) == "sprint" or laps <= 1:
			var me: Variant = manager.get("player")
			var total := float(manager.call("race_length"))
			if me != null and total > 0.0 and float((me as Object).get("d")) >= total * 0.75:
				say("last_lap")
		if type == "time_gates":
			var objs: Array = manager.get("objectives")
			if not objs.is_empty():
				var left := float((objs[0] as Object).call("timer_left", "clock"))
				if left >= 0.0 and left < 5.0:
					say("falling_behind")

	## Says the line for a moment once (takedowns twice), within the radio limits.
	func say(moment: String) -> void:
		if story.call("radio_mode") != "all" or _during >= MAX_DURING:
			return
		var times := int(_said.get(moment, 0))
		if times >= (2 if moment == "takedown" else 1):
			return
		var line: Array = story.call("radio_during", mission_id, moment, times)
		if line.is_empty():
			return
		_said[moment] = times + 1
		_during += 1
		(data["radio"] as Array).append(line)
		story.emit_signal("radio_line", line[0], line[1], line[2])
