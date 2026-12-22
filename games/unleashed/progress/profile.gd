extends RefCounted
## The player's saved profile (DESIGN.md section 9, "profile" slot).
##
## Self contained on purpose (no preloads of other game files), so tests can load it
## by file path inside the launcher project too.
##
## API (menus and other slices):
##   var p = preload("res://games/unleashed/progress/profile.gd").shared()   # loaded once
##   p.data                       the profile Dictionary (layout in fresh())
##   p.save() -> bool             writes the slot (refuses over 64 KB); false + p.last_error
##   p.load_profile() -> String   "ok", "migrated", "fresh" (nothing saved) or "damaged"
##   p.persistent() -> bool       true when the launcher's save service is in use
##   p.reset_to_fresh()           new empty profile in memory (does not touch disk)
##   p.erase_saves() -> bool      removes every Unleashed save slot (admin reset)
##   p.size_bytes() -> int        JSON size of the profile
##
## Storage: res://kit/saves.gd, game id "unleashed", slot "profile", when the launcher
## provides it. Run alone, a JSON copy is kept in memory (so ints/floats behave the same).
## JSON turns whole numbers into floats: load converts them back to int (times and
## tuning values are floats again afterwards).
## A damaged, missing or too new file starts a fresh profile WITHOUT writing: the old file
## stays untouched until the first save(). Format 1 (the draft layout: top level coins,
## embers, cars list, stars map) is migrated to format 2; format 2 (the economy slice's first
## layout) is migrated to format 3 (DESIGN.md section 9): the calendar state, the unlock
## counters (moved out of flags.unlocks), skill ranks, Forged finishes, story progress and
## once only claims are added, and the rivals records get one shape.
##
## Format 3 top level keys, beyond format 2:
##   unlocks     unlock counters of the unlock tracker: {knockout_wins:int, d4_finale_won:bool,
##               mastery10_cars:[car], settled_drivers:[driver]}
##   calendar    the challenge calendar state, default = calendar.gd new_state()
##   skill_ranks {car: {skill: 1..3}}  (rank I is implied)
##   forged      ["car:finish"] Forged finishes bought
##   upgrades    {car: {engine, tyres, brakes, body: 0..5}} upgrade stages bought (DESIGN.md 4D). Added without
##               a format change: a save without the key loads with every car at stage 0.
##   story       {stars:{mission: 1..3}, boss_won:[mission], seen:[scene]}
##   claims      once only payouts: {trials:["meridian_1"], odyssey_repeat:{car: n}}
##   rivals      {driver: {grudge 0..100, takedowns_for, takedowns_against, settled (times settled)}}
##   shortcuts_found  ["shortcuts_found/<track>/<shortcut>"]: hidden shortcuts a human car has driven end to end
##               (set by ai/field.gd; the race map draws a found shortcut)
##   flags       gains clock_jump (also kept in calendar.flags), clock_offset_days, admin_window

const FORMAT := 3
## The four upgrade parts (DESIGN.md 4D); rating/rating.gd has the same list.
const UPGRADE_PARTS := ["engine", "tyres", "brakes", "body"]
const CALENDAR_PATH := "res://games/unleashed/calendar/calendar.gd"
const MAX_BYTES := 64 * 1024
const GAME_ID := "unleashed"
const SLOT := "profile"
const SAVES_PATH := "res://kit/saves.gd"
const LEDGER_MAX := 50
const MAX_AMOUNT := 999999999

## Memory fallback: "game/slot" -> JSON text.
static var _memory := {}
static var _shared: RefCounted = null
static var _saves: Script = null
static var _looked := false

var game_id := GAME_ID
var slot := SLOT
var data: Dictionary = {}
var last_error := ""
var status := "fresh"
## Set when load_profile found a damaged or too new file: nothing was written yet.
var protecting_old_file := false


func _init(p_game_id: String = GAME_ID, p_slot: String = SLOT) -> void:
	game_id = p_game_id
	slot = p_slot
	data = fresh()


## The shared profile of the running game, loaded on first use.
static func shared() -> RefCounted:
	if _shared == null:
		_shared = load("res://games/unleashed/progress/profile.gd").new()
		_shared.load_profile()
	return _shared


static func drop_shared() -> void:
	_shared = null


static func _look() -> void:
	if _looked:
		return
	_looked = true
	if ResourceLoader.exists(SAVES_PATH):
		_saves = load(SAVES_PATH) as Script


## Forget the kit lookup (tests that switch between kit and memory).
static func use_memory_only(on: bool) -> void:
	_looked = true
	if on:
		_saves = null
	else:
		_looked = false
		_look()


static func persistent() -> bool:
	_look()
	return _saves != null


## One rival's record (the format the rivals slice reads and writes).
static func new_rival() -> Dictionary:
	return {"grudge": 0, "takedowns_for": 0, "takedowns_against": 0, "settled": 0}


## A new, empty profile.
static func fresh() -> Dictionary:
	return {
		"format": FORMAT,
		"wallet": {"coins": 0, "embers": 0},
		"ledger": [],
		"owned_cars": ["blade"],
		"licences": [],
		"cosmetics": [],
		"equipped": {},
		"tuning": {},
		"mastery": {},
		"career": {"stars": {}, "best_places": {}, "medals": {}},
		"best_times": {},
		"rivals": {},
		"unlocks": {"knockout_wins": 0, "d4_finale_won": false, "mastery10_cars": [], "settled_drivers": []},
		"calendar": {"format": 1, "last_seen_day": 0, "cars": {}, "flags": {"clock_jump": false, "forced_progress": false}},
		"skill_ranks": {},
		"forged": [],
		"upgrades": {},
		"story": {"stars": {}, "boss_won": [], "seen": []},
		"prologue": {"done": false, "beat": "", "car": "", "place": 0, "wrecks": 0, "skipped": false, "driven": []},
		"claims": {"trials": [], "odyssey_repeat": {}},
		"daily": {"date": "", "done": [], "run_date": ""},
		"stats": {"races": 0, "wins": 0, "takedowns": 0, "play_seconds": 0, "distance_m": 0},
		"flags": {"admin_used": false, "clock_jump": false},
		"shortcuts_found": [],
		"last": {"car": "blade", "mode": "circuit", "difficulty": "pro", "track": ""},
	}


func reset_to_fresh() -> void:
	data = fresh()
	status = "fresh"
	protecting_old_file = false


# ---- load ----

func load_profile() -> String:
	last_error = ""
	protecting_old_file = false
	var raw := _read_raw()
	if raw.is_empty():
		data = fresh()
		if _missing:
			status = "fresh"
		else:
			status = "damaged"
			protecting_old_file = true
		return status
	var d := restore_ints(raw) as Dictionary
	var fmt := int(d.get("format", 0))
	if fmt < 1 or fmt > FORMAT:
		data = fresh()
		last_error = "profile format %d is not known" % fmt
		status = "damaged"
		protecting_old_file = true
		return status
	var migrated := false
	while fmt < FORMAT:
		d = _migrate_step(d, fmt)
		fmt += 1
		migrated = true
	data = _sanitize(d)
	status = "migrated" if migrated else "ok"
	return status


var _missing := false


func _read_raw() -> Dictionary:
	_missing = false
	_look()
	if _saves != null:
		var d: Dictionary = _saves.call("load_slot", game_id, slot)
		if d.is_empty():
			var err := String(_saves.get("last_error"))
			_missing = err.begins_with("nothing saved")
			last_error = err
		return d
	var key := game_id + "/" + slot
	if not _memory.has(key):
		_missing = true
		return {}
	var json := JSON.new()
	if json.parse(String(_memory[key])) != OK or typeof(json.data) != TYPE_DICTIONARY:
		last_error = "damaged memory copy"
		return {}
	var parsed: Variant = json.data
	if typeof(parsed) != TYPE_DICTIONARY:
		last_error = "damaged memory copy"
		return {}
	return parsed


## Whole numbers (floats after JSON) back to int, everywhere.
static func restore_ints(v: Variant) -> Variant:
	match typeof(v):
		TYPE_FLOAT:
			var f: float = v
			if is_finite(f) and f == floorf(f) and absf(f) < 9.0e15:
				return int(f)
			return f
		TYPE_DICTIONARY:
			var out := {}
			for k in v:
				out[k] = restore_ints(v[k])
			return out
		TYPE_ARRAY:
			var arr := []
			for item in v:
				arr.append(restore_ints(item))
			return arr
	return v


## Format 1 (draft): {format:1, coins, embers, cars:[...], licences:[...], stars:{event:n}}.
func _migrate_step(d: Dictionary, from_format: int) -> Dictionary:
	if from_format == 1:
		var out := d.duplicate(true)
		out["format"] = 2
		out["wallet"] = {"coins": maxi(int(out.get("coins", 0)), 0), "embers": maxi(int(out.get("embers", 0)), 0)}
		out.erase("coins")
		out.erase("embers")
		if out.has("cars"):
			out["owned_cars"] = out["cars"]
			out.erase("cars")
		if out.has("stars"):
			var career := {"stars": out["stars"], "best_places": {}, "medals": {}}
			out["career"] = career
			out.erase("stars")
		return out
	if from_format == 2:
		var out2 := d.duplicate(true)
		out2["format"] = 3
		var flags: Variant = out2.get("flags")
		if typeof(flags) == TYPE_DICTIONARY:
			var moved: Variant = (flags as Dictionary).get("unlocks")
			if typeof(moved) == TYPE_DICTIONARY and typeof(out2.get("unlocks")) != TYPE_DICTIONARY:
				out2["unlocks"] = moved
			(flags as Dictionary).erase("unlocks")
		return out2
	return d


## Keep what is valid, replace what has the wrong shape with the default. Never crashes.
static func _sanitize(d: Dictionary) -> Dictionary:
	var base := fresh()
	var out := {}
	for key in base:
		var want: Variant = base[key]
		var have: Variant = d.get(key, null)
		if have != null and typeof(have) == typeof(want):
			out[key] = _merge_shape(have, want)
		else:
			out[key] = want
	out["format"] = FORMAT
	_sanitize_v3(out)
	# A save from before the opening existed that has played is not sent through it (a fresh one is).
	if not d.has("prologue"):
		var played := int((out["stats"] as Dictionary).get("races", 0)) > 0 or not (out["story"]["stars"] as Dictionary).is_empty() \
				or not (out["career"]["stars"] as Dictionary).is_empty()
		if played:
			out["prologue"]["done"] = true
	var w: Dictionary = out["wallet"]
	w["coins"] = clampi(int(w.get("coins", 0)), 0, MAX_AMOUNT)
	w["embers"] = clampi(int(w.get("embers", 0)), 0, MAX_AMOUNT)
	var ledger: Array = out["ledger"]
	while ledger.size() > LEDGER_MAX:
		ledger.pop_front()
	if not (out["owned_cars"] as Array).has("blade"):
		(out["owned_cars"] as Array).push_front("blade")
	for k in (out["best_times"] as Dictionary):
		out["best_times"][k] = float(out["best_times"][k])
	for car in (out["tuning"] as Dictionary):
		if typeof(out["tuning"][car]) != TYPE_DICTIONARY:
			out["tuning"][car] = {}
			continue
		for sl in (out["tuning"][car] as Dictionary):
			var e: Variant = out["tuning"][car][sl]
			if typeof(e) == TYPE_DICTIONARY:
				e["value"] = float(e.get("value", 0.0))
	return out


## Shapes of the format 3 sections. Counts are whole numbers, lists hold strings.
static func _sanitize_v3(out: Dictionary) -> void:
	if ResourceLoader.exists(CALENDAR_PATH):
		out["calendar"] = (load(CALENDAR_PATH) as Script).call("normalize", out["calendar"])
	if bool((out["calendar"] as Dictionary).get("flags", {}).get("clock_jump", false)):
		out["flags"]["clock_jump"] = true
	var rivals: Dictionary = out["rivals"]
	for driver in rivals.keys():
		var rec: Variant = rivals[driver]
		if typeof(rec) != TYPE_DICTIONARY:
			rivals.erase(driver)
			continue
		var fixed := new_rival()
		for k in fixed:
			var v: Variant = (rec as Dictionary).get(k, 0)
			fixed[k] = int(v) if typeof(v) in [TYPE_INT, TYPE_FLOAT] else (1 if v == true else 0)
		fixed["grudge"] = clampi(int(fixed["grudge"]), 0, 100)
		for k in ["takedowns_for", "takedowns_against", "settled"]:
			fixed[k] = maxi(int(fixed[k]), 0)
		rivals[driver] = fixed
	var ranks: Dictionary = out["skill_ranks"]
	for car in ranks.keys():
		if typeof(ranks[car]) != TYPE_DICTIONARY:
			ranks.erase(car)
			continue
		for sk in (ranks[car] as Dictionary).keys():
			ranks[car][sk] = clampi(int(ranks[car][sk]) if typeof(ranks[car][sk]) in [TYPE_INT, TYPE_FLOAT] else 1, 1, 3)
	out["forged"] = _strings(out["forged"])
	var up: Variant = out.get("upgrades", {})
	var clean_up := {}
	if typeof(up) == TYPE_DICTIONARY:
		for car in (up as Dictionary).keys():
			if typeof(car) != TYPE_STRING or typeof(up[car]) != TYPE_DICTIONARY:
				continue
			var parts := {}
			for part in UPGRADE_PARTS:
				var v: Variant = (up[car] as Dictionary).get(part, 0)
				var n := clampi(int(v), 0, 5) if typeof(v) in [TYPE_INT, TYPE_FLOAT] else 0
				if n > 0:
					parts[part] = n
			if not parts.is_empty():
				clean_up[car] = parts
	out["upgrades"] = clean_up
	out["shortcuts_found"] = _strings(out["shortcuts_found"])
	var story: Dictionary = out["story"]
	story["boss_won"] = _strings(story["boss_won"])
	story["seen"] = _strings(story["seen"])
	for m in (story["stars"] as Dictionary).keys():
		var st: Variant = story["stars"][m]
		story["stars"][m] = clampi(int(st), 0, 3) if typeof(st) in [TYPE_INT, TYPE_FLOAT] else 0
	out["prologue"]["driven"] = _strings(out["prologue"]["driven"])
	out["claims"]["trials"] = _strings(out["claims"]["trials"])
	var u: Dictionary = out["unlocks"]
	u["mastery10_cars"] = _strings(u["mastery10_cars"])
	u["settled_drivers"] = _strings(u["settled_drivers"])
	u["knockout_wins"] = maxi(int(u["knockout_wins"]), 0) if typeof(u["knockout_wins"]) in [TYPE_INT, TYPE_FLOAT] else 0


static func _strings(v: Variant) -> Array:
	var out := []
	if typeof(v) == TYPE_ARRAY:
		for item in v:
			if typeof(item) == TYPE_STRING and not out.has(item):
				out.append(item)
	return out


## For dictionaries: default keys missing from the loaded one are added.
static func _merge_shape(have: Variant, want: Variant) -> Variant:
	if typeof(want) == TYPE_DICTIONARY and not (want as Dictionary).is_empty():
		var out: Dictionary = (have as Dictionary).duplicate(true)
		for k in want:
			if not out.has(k) or typeof(out[k]) != typeof(want[k]):
				out[k] = want[k]
		return out
	return have


# ---- save ----

func size_bytes() -> int:
	return JSON.stringify(data).to_utf8_buffer().size()


func save() -> bool:
	last_error = ""
	if size_bytes() > MAX_BYTES:
		last_error = "profile is %d bytes, over the %d byte limit" % [size_bytes(), MAX_BYTES]
		return false
	_look()
	var ok := false
	if _saves != null:
		ok = bool(_saves.call("save", game_id, slot, data))
		if not ok:
			last_error = String(_saves.get("last_error"))
	else:
		_memory[game_id + "/" + slot] = JSON.stringify(data)
		ok = true
	if ok:
		protecting_old_file = false
		status = "ok"
	return ok


## Removes every Unleashed save slot (and the memory copy). Used by the admin reset.
func erase_saves() -> bool:
	_look()
	var prefix := game_id + "/"
	for key in _memory.keys():
		if String(key).begins_with(prefix):
			_memory.erase(key)
	if _saves != null:
		return bool(_saves.call("clear_game", game_id))
	return true


## Test helper: writes raw text as the memory copy of this slot (a damaged file).
static func memory_put(p_game_id: String, p_slot: String, text: String) -> void:
	_memory[p_game_id + "/" + p_slot] = text


static func memory_get(p_game_id: String, p_slot: String) -> String:
	return String(_memory.get(p_game_id + "/" + p_slot, ""))
