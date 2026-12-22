extends SceneTree
## Headless save test. Final line:  SAVE PASS <n> checks (<mode>)   or   SAVE FAIL <reason>
## Run (game alone, memory fallback):
##   godot --headless --path <unleashed project> --script res://games/unleashed/tests/save_test.gd
## Run with the launcher's real save service (res://kit/saves.gd present):
##   godot --headless --path <launcher project> --script "<abs path>/games/unleashed/tests/save_test.gd"
## The script finds profile.gd next to itself by file path, so it works in both projects.
## Uses game id "zz-test-unleashed" and cleans up after itself.

const TEST_GAME := "zz-test-unleashed"
const SLOT := "profile-test"

var Profile: Script
var checks := 0
var failed := ""


func _initialize() -> void:
	var here: String = get_script().resource_path.get_base_dir().get_base_dir()
	Profile = load(here.path_join("progress/profile.gd")) as Script
	if Profile == null:
		print("SAVE FAIL cannot load profile.gd from " + here)
		quit(1)
		return
	Profile.set("_looked", false)
	Profile.set("_saves", null)
	var mode := "real save service" if Profile.call("persistent") else "memory fallback"
	_cleanup()
	_missing()
	_round_trip()
	_size()
	_migration()
	_migration_from_format_2()
	_new_sections()
	_upgrades()
	_damaged()
	_sanitised()
	_cleanup()
	if failed.is_empty():
		print("SAVE PASS %d checks (%s)" % [checks, mode])
		quit(0)
	else:
		print("SAVE FAIL " + failed)
		quit(1)


func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond and failed.is_empty():
		failed = what


func make() -> RefCounted:
	return Profile.new(TEST_GAME, SLOT)


func _cleanup() -> void:
	var p := make()
	p.erase_saves()
	if Profile.call("persistent"):
		var saves := load("res://kit/saves.gd") as Script
		saves.call("clear_game", TEST_GAME)
		ok(saves.call("slots", TEST_GAME).is_empty(), "test saves cleaned up")


# a profile with everything filled in
func full_profile(p: RefCounted) -> void:
	var d: Dictionary = p.data
	d["wallet"] = {"coins": 123456, "embers": 789}
	for i in range(50):
		d["ledger"].append({"t": 1700000000 + i, "src": "race_podium", "what": "place 1 (pro)", "c": 600, "e": 3, "bc": 1000 + i, "be": 10 + i})
	d["owned_cars"] = ["blade", "pip", "ridge", "bruiser", "vapor", "arc"]
	d["licences"] = ["pip", "ridge", "bruiser", "vapor", "arc"]
	for i in range(20):
		d["cosmetics"].append("paint_cosmetic_number_%02d" % i)
	for car in d["owned_cars"]:
		d["equipped"][car] = {"paint": "paint_sunset", "wrap": "wrap_flame", "tint": "tint_gold", "horn": "horn_choir", "ribbon": "ribbon_comet"}
		d["tuning"][car] = {}
		for s in ["grip_drift", "speed_accel", "weight_agility"]:
			d["tuning"][car][s] = {"unlocked": true, "value": 0.25}
		d["mastery"][car] = 4000
	for dist in range(1, 6):
		for ev in range(1, 7):
			var id := "d%de%d" % [dist, ev]
			d["career"]["stars"][id] = 3
			d["career"]["best_places"][id] = 1
			d["career"]["medals"][id] = 3
	for track in ["saltline", "kiln", "terrace"]:
		for dir in ["fwd", "rev"]:
			for light in ["day", "night"]:
				for mode in ["circuit", "knockout", "time_attack"]:
					for diff in ["rookie", "pro", "legend"]:
						d["best_times"]["%s-%s-%s-%s-%s" % [track, dir, light, mode, diff]] = 81.234
	for r in ["ash", "vex", "rook", "saint", "kite"]:
		d["rivals"][r] = {"grudge": 3, "takedowns_for": 12, "takedowns_against": 9, "settled": 2}
	for r in ["sable", "dune", "wren", "brask", "ilse"]:
		d["rivals"][r] = {"grudge": 50, "takedowns_for": 12, "takedowns_against": 9, "settled": 1}
	d["daily"] = {"date": "2026-12-14", "done": [0, 1, 2], "run_date": "2026-12-14"}
	d["stats"] = {"races": 4000, "wins": 1200, "takedowns": 9000, "play_seconds": 360000, "distance_m": 99000000}
	d["flags"]["admin_used"] = true
	d["flags"]["clock_jump"] = true
	d["flags"]["clock_offset_days"] = 12
	d["flags"]["admin_window"] = {"n": 3, "car": "meridian", "until": 1800000000}
	d["unlocks"] = {"knockout_wins": 4, "d4_finale_won": true, "mastery10_cars": ["blade", "pip", "ridge"], "settled_drivers": ["vex", "kite", "marrow", "tallis"]}
	d["calendar"] = {"format": 1, "last_seen_day": 20800, "cars": {
			"meridian": {"done": ["meridian_1", "meridian_2", "meridian_3", "meridian_4", "meridian_5"], "granted": true},
			"zenith": {"done": ["zenith_1", "zenith_2"], "granted": false}},
			"flags": {"clock_jump": true, "forced_progress": false}}
	d["skill_ranks"] = {"lumen": {"afterglow": 3}, "mantis": {"phase_step": 2}}
	d["forged"] = ["lumen:brushed_steel", "lumen:copper"]
	d["story"] = {"stars": {}, "boss_won": ["c1m8", "c2m8"], "seen": ["intro", "c1_win"]}
	for ch in range(1, 6):
		for m in range(1, 9):
			d["story"]["stars"]["c%dm%d" % [ch, m]] = 3
	d["claims"] = {"trials": ["meridian_1", "meridian_2", "meridian_3", "meridian_4", "meridian_5", "zenith_1", "zenith_2"], "odyssey_repeat": {"meridian": 1}}
	d["owned_cars"].append_array(["meridian", "rook"])
	d["last"] = {"car": "arc", "mode": "knockout", "difficulty": "legend", "track": "kiln"}


func _missing() -> void:
	var p := make()
	ok(p.load_profile() == "fresh", "nothing saved loads as fresh")
	ok(p.data["wallet"]["coins"] == 0 and p.data["owned_cars"] == ["blade"], "fresh profile has Blade only")
	ok(not p.protecting_old_file, "a missing file needs no protection")
	ok(p.data["format"] == Profile.FORMAT, "fresh format number")


func has_whole_float(v: Variant, path: String, allowed: Array) -> String:
	match typeof(v):
		TYPE_FLOAT:
			var f: float = v
			if f == floorf(f) and not allowed.has(path.get_slice("/", path.get_slice_count("/") - 1)) and not path.contains("best_times") and not path.ends_with("/value"):
				return path
		TYPE_DICTIONARY:
			for k in v:
				var r := has_whole_float(v[k], path + "/" + str(k), allowed)
				if not r.is_empty():
					return r
		TYPE_ARRAY:
			for i in range(v.size()):
				var r := has_whole_float(v[i], path + "/" + str(i), allowed)
				if not r.is_empty():
					return r
	return ""


func _round_trip() -> void:
	var p := make()
	full_profile(p)
	ok(p.save(), "full profile saves: " + p.last_error)
	var q := make()
	var status: String = q.load_profile()
	ok(status == "ok", "reload status ok, got " + status)
	ok(JSON.stringify(q.data, "", true) == JSON.stringify(p.data, "", true), "round trip is exact")
	ok(typeof(q.data["wallet"]["coins"]) == TYPE_INT and q.data["wallet"]["coins"] == 123456, "coins come back as int")
	ok(typeof(q.data["wallet"]["embers"]) == TYPE_INT, "Embers int")
	ok(typeof(q.data["career"]["stars"]["d1e1"]) == TYPE_INT, "stars int")
	ok(typeof(q.data["ledger"][0]["c"]) == TYPE_INT and typeof(q.data["ledger"][0]["t"]) == TYPE_INT, "ledger numbers int")
	ok(typeof(q.data["stats"]["play_seconds"]) == TYPE_INT, "stats int")
	ok(typeof(q.data["daily"]["done"][0]) == TYPE_INT, "ints inside arrays")
	ok(typeof(q.data["best_times"]["kiln-fwd-day-circuit-pro"]) == TYPE_FLOAT, "times are floats")
	ok(typeof(q.data["tuning"]["arc"]["grip_drift"]["value"]) == TYPE_FLOAT, "tuning values are floats")
	var whole := has_whole_float(q.data, "", [])
	ok(whole.is_empty(), "whole number left as float at " + whole)
	# a time that is a whole number stays usable as float
	p.data["best_times"]["x"] = 80.0
	p.save()
	q.load_profile()
	ok(typeof(q.data["best_times"]["x"]) == TYPE_FLOAT and q.data["best_times"]["x"] == 80.0, "whole second time comes back as float")
	# second save keeps the first as backup / replaces cleanly
	p.data["wallet"]["coins"] = 5
	ok(p.save(), "second save")
	q.load_profile()
	ok(q.data["wallet"]["coins"] == 5, "second save wins")


func _size() -> void:
	var p := make()
	full_profile(p)
	var size: int = p.size_bytes()
	print("full profile JSON: %d bytes (limit %d)" % [size, Profile.MAX_BYTES])
	ok(size < Profile.MAX_BYTES / 2, "full profile %d bytes should be well under 64 KB" % size)
	ok(size < 16 * 1024, "full profile under 16 KB, got %d" % size)
	# over the limit is refused and the old save is left alone
	ok(p.save(), "good save before the oversize attempt")
	var junk := []
	for i in range(3000):
		junk.append("padding padding padding %d" % i)
	p.data["cosmetics"] = junk
	ok(p.size_bytes() > Profile.MAX_BYTES, "test profile really is over the limit")
	ok(not p.save() and not p.last_error.is_empty(), "oversize profile refused with a reason")
	var q := make()
	q.load_profile()
	ok(q.data["cosmetics"].size() == 20, "refused save left the old file untouched")


func _migration_from_format_2() -> void:
	# What the economy slice's first version wrote: format 2, the tracker's counters under flags.
	var p := make()
	p.erase_saves()
	var old := {"format": 2, "wallet": {"coins": 31337, "embers": 777},
			"ledger": [{"t": 1700000000, "src": "star", "what": "d1e1 +1 star", "c": 150, "e": 5, "bc": 150, "be": 5}],
			"owned_cars": ["blade", "pip", "ridge", "rook"], "licences": ["pip", "ridge"], "cosmetics": ["paint_sunset", "mastery_blade_1"],
			"equipped": {"blade": {"paint": "paint_sunset"}},
			"tuning": {"blade": {"grip_drift": {"unlocked": true, "value": 0.25}}},
			"mastery": {"blade": 2150, "pip": 90},
			"career": {"stars": {"d1e1": 3, "d1e2": 2, "d2e1": 1}, "best_places": {"d1e1": 1, "d4e6": 1}, "medals": {"d1e5": 1}},
			"best_times": {"saltline-fwd-day-circuit-pro": 81.5},
			"rivals": {"vex": {"grudge": 40, "takedowns_for": 3, "takedowns_against": 5, "settled": true}, "ash": {"grudge": 3}, "junk": 7},
			"daily": {"date": "2026-12-01", "done": [0, 1], "run_date": "2026-12-01"},
			"stats": {"races": 120, "wins": 40, "takedowns": 300, "play_seconds": 7200, "distance_m": 99000},
			"flags": {"admin_used": true, "district_override": 2, "unlocks": {"knockout_wins": 3, "d4_finale_won": true, "mastery10_cars": ["blade"], "settled_drivers": ["vex"]}},
			"last": {"car": "pip", "mode": "knockout", "difficulty": "legend", "track": "kiln"}}
	_write_raw(old)
	var q := make()
	var status: String = q.load_profile()
	ok(status == "migrated", "format 2 reports migrated, got " + status)
	var d: Dictionary = q.data
	ok(d["format"] == 3 and Profile.FORMAT == 3, "format 3 now")
	ok(d["wallet"] == {"coins": 31337, "embers": 777}, "coins and Embers kept")
	ok(d["owned_cars"] == ["blade", "pip", "ridge", "rook"] and d["licences"] == ["pip", "ridge"], "owned cars and licences kept")
	ok(d["career"]["stars"] == {"d1e1": 3, "d1e2": 2, "d2e1": 1} and d["career"]["best_places"]["d4e6"] == 1 and d["career"]["medals"]["d1e5"] == 1, "career progress kept")
	ok(d["mastery"] == {"blade": 2150, "pip": 90} and d["tuning"]["blade"]["grip_drift"]["value"] == 0.25, "mastery points and tuning kept")
	ok(d["cosmetics"] == ["paint_sunset", "mastery_blade_1"] and d["equipped"]["blade"]["paint"] == "paint_sunset", "cosmetics kept")
	ok(d["ledger"].size() == 1 and d["stats"]["races"] == 120 and d["daily"]["done"] == [0, 1] and d["last"]["car"] == "pip", "ledger, stats, daily, last kept")
	ok(d["flags"]["admin_used"] == true and d["flags"]["district_override"] == 2 and d["flags"].has("clock_jump"), "flags kept, clock_jump added")
	ok(d["unlocks"] == {"knockout_wins": 3, "d4_finale_won": true, "mastery10_cars": ["blade"], "settled_drivers": ["vex"]}, "the tracker's counters moved to the top level unlocks key: " + str(d["unlocks"]))
	ok(not d["flags"].has("unlocks"), "and are gone from flags")
	ok(d["rivals"]["vex"] == {"grudge": 40, "takedowns_for": 3, "takedowns_against": 5, "settled": 1}, "a rival's record gets the one format (settled true becomes 1): " + str(d["rivals"]["vex"]))
	ok(d["rivals"]["ash"] == {"grudge": 3, "takedowns_for": 0, "takedowns_against": 0, "settled": 0} and not d["rivals"].has("junk"), "partial records filled, junk dropped")
	ok(JSON.stringify(d["calendar"]) == JSON.stringify({"format": 1, "last_seen_day": 0, "cars": {}, "flags": {"clock_jump": false, "forced_progress": false}}), "an empty calendar added")
	ok(d["skill_ranks"] == {} and d["forged"] == [] and d["story"]["stars"] == {} and d["claims"]["trials"] == [], "new sections start empty")
	ok(q.save(), "migrated profile saves")
	var r := make()
	ok(r.load_profile() == "ok" and JSON.stringify(r.data, "", true) == JSON.stringify(q.data, "", true), "and loads again unchanged")
	# Format 1 goes through both steps.
	_write_raw({"format": 1, "coins": 900, "embers": 12, "cars": ["blade", "pip"], "licences": ["pip"], "stars": {"d1e1": 2}})
	var s := make()
	ok(s.load_profile() == "migrated" and s.data["format"] == 3 and s.data["wallet"]["coins"] == 900 and s.data["owned_cars"] == ["blade", "pip"] \
			and s.data["career"]["stars"]["d1e1"] == 2 and s.data.has("unlocks") and s.data.has("calendar"), "format 1 reaches format 3 with its coins, Embers, cars and stars")


func _new_sections() -> void:
	# Calendar state, unlock counters and the rest survive a save round trip, whole.
	var p := make()
	p.erase_saves()
	full_profile(p)
	ok(p.save(), "profile with every new section saves")
	var q := make()
	ok(q.load_profile() == "ok", "and loads")
	ok(JSON.stringify(q.data["calendar"], "", true) == JSON.stringify(p.data["calendar"], "", true), "calendar state survives: " + JSON.stringify(q.data["calendar"]))
	ok(q.data["calendar"]["last_seen_day"] == 20800 and q.data["calendar"]["cars"]["meridian"]["granted"] == true and q.data["calendar"]["cars"]["zenith"]["done"] == ["zenith_1", "zenith_2"], "trials done, granted and last seen day")
	ok(typeof(q.data["calendar"]["last_seen_day"]) == TYPE_INT, "last_seen_day is an int again")
	ok(JSON.stringify(q.data["unlocks"], "", true) == JSON.stringify(p.data["unlocks"], "", true) and q.data["unlocks"]["knockout_wins"] == 4 and typeof(q.data["unlocks"]["knockout_wins"]) == TYPE_INT, "unlock counters survive")
	ok(q.data["unlocks"]["mastery10_cars"] == ["blade", "pip", "ridge"] and q.data["unlocks"]["settled_drivers"].size() == 4 and q.data["unlocks"]["d4_finale_won"] == true, "the sets and the flag")
	ok(q.data["skill_ranks"]["lumen"]["afterglow"] == 3 and q.data["forged"].size() == 2 and q.data["story"]["boss_won"] == ["c1m8", "c2m8"] and q.data["claims"]["odyssey_repeat"]["meridian"] == 1, "ranks, finishes, story, claims survive")
	ok(q.data["flags"]["clock_jump"] == true and q.data["flags"]["clock_offset_days"] == 12 and q.data["flags"]["admin_window"]["car"] == "meridian", "clock_jump and the admin calendar flags survive")
	ok(q.data["rivals"]["vex"] == p.data["rivals"]["vex"] and q.data["rivals"]["sable"]["settled"] == 1 and typeof(q.data["rivals"]["sable"]["grudge"]) == TYPE_INT, "rival records survive")
	ok(JSON.stringify(q.data, "", true) == JSON.stringify(p.data, "", true), "the whole profile round trips exactly")
	var size: int = p.size_bytes()
	print("full profile with story, calendar and unlocks: %d bytes" % size)
	ok(size < Profile.MAX_BYTES / 2, "still well under 64 KB (%d)" % size)
	# Wrong shapes in the new sections are repaired, not trusted.
	_write_raw({"format": 3, "calendar": {"cars": 5, "last_seen_day": "soon"}, "unlocks": {"knockout_wins": "lots", "mastery10_cars": "blade", "settled_drivers": [1, "vex", "vex"]},
			"skill_ranks": {"lumen": {"afterglow": 9}, "pip": 4}, "story": {"stars": {"c1m1": 7}, "boss_won": 3}, "rivals": {"vex": {"grudge": 500, "settled": -4}}})
	var r := make()
	ok(r.load_profile() == "ok", "odd new sections still load")
	ok(r.data["calendar"]["last_seen_day"] == 0 and r.data["calendar"]["cars"] == {}, "bad calendar repaired")
	ok(r.data["unlocks"]["knockout_wins"] == 0 and r.data["unlocks"]["mastery10_cars"] == [] and r.data["unlocks"]["settled_drivers"] == ["vex"], "bad unlock counters repaired")
	ok(r.data["skill_ranks"] == {"lumen": {"afterglow": 3}} and r.data["story"]["stars"]["c1m1"] == 3 and r.data["story"]["boss_won"] == [], "ranks and story clamped")
	ok(r.data["rivals"]["vex"]["grudge"] == 100 and r.data["rivals"]["vex"]["settled"] == 0, "rival numbers clamped")


func _migration() -> void:
	var p := make()
	p.erase_saves()
	if Profile.call("persistent"):
		(load("res://kit/saves.gd") as Script).call("clear_game", TEST_GAME)
	# Format 1, the draft layout: flat coins/embers, a cars list, a stars map.
	var old := {"format": 1, "coins": 2500, "embers": 41, "cars": ["blade", "pip"], "licences": ["pip"],
			"stars": {"d1e1": 3, "d1e2": 1}, "stats": {"races": 7}}
	_write_raw(old)
	var q := make()
	var status: String = q.load_profile()
	ok(status == "migrated", "format 1 reports migrated, got " + status)
	ok(q.data["format"] == Profile.FORMAT, "format number updated")
	ok(q.data["wallet"]["coins"] == 2500 and q.data["wallet"]["embers"] == 41, "wallet migrated")
	ok(typeof(q.data["wallet"]["coins"]) == TYPE_INT, "migrated numbers are int")
	ok(q.data["owned_cars"] == ["blade", "pip"] and q.data["licences"] == ["pip"], "cars migrated")
	ok(q.data["career"]["stars"]["d1e1"] == 3 and q.data["career"]["stars"]["d1e2"] == 1, "stars migrated")
	ok(not q.data.has("coins") and not q.data.has("cars") and not q.data.has("stars"), "old keys removed")
	ok(q.data["stats"]["races"] == 7 and q.data["stats"].has("wins"), "stats kept, missing keys filled in")
	ok(q.data.has("ledger") and q.data.has("flags") and q.data.has("rivals"), "new sections added")
	ok(q.save(), "migrated profile saves")
	var r := make()
	ok(r.load_profile() == "ok" and r.data["wallet"]["coins"] == 2500, "after saving it loads as current format")
	# Too new a format is not understood: fresh, protected.
	_write_raw({"format": 99, "wallet": {"coins": 1}})
	var n := make()
	ok(n.load_profile() == "damaged" and n.protecting_old_file, "unknown newer format is treated as damaged")
	ok(n.data["wallet"]["coins"] == 0, "and starts fresh")


func _write_raw(d: Dictionary) -> void:
	if Profile.call("persistent"):
		var saves := load("res://kit/saves.gd") as Script
		ok(saves.call("save", TEST_GAME, SLOT, d), "wrote a raw test file")
	else:
		Profile.call("memory_put", TEST_GAME, SLOT, JSON.stringify(d))


func _raw_bytes() -> PackedByteArray:
	if Profile.call("persistent"):
		var path := "user://saves/%s/%s.sav" % [TEST_GAME, SLOT]
		return FileAccess.get_file_as_bytes(path)
	return Profile.call("memory_get", TEST_GAME, SLOT).to_utf8_buffer()


func _damage() -> void:
	if Profile.call("persistent"):
		DirAccess.make_dir_recursive_absolute("user://saves/%s" % TEST_GAME)
		for path in ["user://saves/%s/%s.sav" % [TEST_GAME, SLOT], "user://saves/%s/%s.sav.bak" % [TEST_GAME, SLOT]]:
			var f := FileAccess.open(path, FileAccess.WRITE)
			f.store_string("this is not a save file at all")
			f.close()
	else:
		Profile.call("memory_put", TEST_GAME, SLOT, "{ not json at all")


func _damaged() -> void:
	var p := make()
	p.erase_saves()
	_damage()
	var before := _raw_bytes()
	ok(before.size() > 0, "damaged test file exists")
	var q := make()
	var status: String = q.load_profile()
	ok(status == "damaged", "damaged file reported, got " + status)
	ok(q.data["wallet"]["coins"] == 0 and q.data["owned_cars"] == ["blade"], "damaged file starts a fresh profile")
	ok(q.protecting_old_file, "profile knows the old file is being protected")
	ok(_raw_bytes() == before, "loading did not overwrite the damaged file")
	# Using the profile (earning, reading) without saving still leaves it alone.
	q.data["wallet"]["coins"] = 10
	ok(_raw_bytes() == before, "changing memory does not touch the file")
	ok(q.save(), "first real save works: " + q.last_error)
	ok(_raw_bytes() != before and not q.protecting_old_file, "first save replaces the damaged file")
	var r := make()
	ok(r.load_profile() == "ok" and r.data["wallet"]["coins"] == 10, "and it loads again")


func _sanitised() -> void:
	# Right format, wrong shapes: no crash, defaults put back.
	_write_raw({"format": Profile.FORMAT, "wallet": "lots", "ledger": 5, "owned_cars": {"a": 1}, "career": {"stars": 3},
			"flags": [], "best_times": {"k": "fast"}, "tuning": {"pip": 7}})
	var q := make()
	var status: String = q.load_profile()
	ok(status == "ok", "odd shapes still load, got " + status)
	ok(q.data["wallet"]["coins"] == 0 and typeof(q.data["ledger"]) == TYPE_ARRAY, "bad sections replaced")
	ok(q.data["owned_cars"] == ["blade"], "bad car list replaced")
	ok(typeof(q.data["career"]["stars"]) == TYPE_DICTIONARY, "career repaired")
	ok(q.data["flags"].has("admin_used"), "flags repaired")
	# negative or huge balances are clamped, an over long ledger is trimmed
	var led := []
	for i in range(80):
		led.append({"t": i, "src": "x", "what": "y", "c": 1, "e": 0, "bc": 1, "be": 0})
	_write_raw({"format": Profile.FORMAT, "wallet": {"coins": -50, "embers": 99999999999}, "ledger": led})
	var r := make()
	r.load_profile()
	ok(r.data["wallet"]["coins"] == 0 and r.data["wallet"]["embers"] == Profile.MAX_AMOUNT, "balances clamped")
	ok(r.data["ledger"].size() == 50 and r.data["ledger"][49]["t"] == 79, "ledger trimmed to the newest 50")


# Upgrade stages (DESIGN.md 4D): added to format 3 without a new format number.
func _upgrades() -> void:
	# An old save with no "upgrades" key loads with every car at stage 0.
	_write_raw({"format": 3, "wallet": {"coins": 700, "embers": 5}, "owned_cars": ["blade", "pip"]})
	var o := make()
	ok(o.load_profile() == "ok" and o.data["upgrades"] == {} and o.data["wallet"]["coins"] == 700, "an old save loads with every car at stage 0")
	# A format 1 save migrates and still gets the empty section.
	_write_raw({"format": 1, "coins": 100, "embers": 1, "cars": ["blade"], "licences": [], "stars": {}})
	var m := make()
	ok(m.load_profile() == "migrated" and m.data["upgrades"] == {}, "a migrated save starts at stage 0 too")
	# Stages survive a round trip as whole numbers.
	var p := make()
	p.erase_saves()
	p.data["upgrades"] = {"blade": {"engine": 3, "body": 5}, "pip": {"tyres": 1}}
	ok(p.save(), "a profile with upgrades saves")
	var q := make()
	ok(q.load_profile() == "ok" and q.data["upgrades"] == {"blade": {"engine": 3, "body": 5}, "pip": {"tyres": 1}}, "stages survive a save")
	ok(typeof(q.data["upgrades"]["blade"]["engine"]) == TYPE_INT, "stages are ints again")
	# Wrong shapes are repaired, never trusted.
	_write_raw({"format": 3, "upgrades": {"blade": {"engine": 9, "tyres": -3, "wings": 2, "brakes": "x", "body": 2.0}, "pip": 4, "lumen": {}, "zzz": {"engine": 1}}})
	var r := make()
	ok(r.load_profile() == "ok", "odd upgrades still load")
	ok(r.data["upgrades"]["blade"] == {"engine": 5, "body": 2}, "stages clamped to 0..5, unknown parts and bad values dropped")
	ok(not r.data["upgrades"].has("pip") and not r.data["upgrades"].has("lumen"), "a car with no valid stage is dropped")
	_write_raw({"format": 3, "upgrades": 7})
	var w := make()
	ok(w.load_profile() == "ok" and w.data["upgrades"] == {}, "a damaged upgrades section is replaced by an empty one")
