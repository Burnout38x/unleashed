extends RefCounted
## Hidden admin bypass, logic only (DESIGN.md section 6). Removable: everything admin lives
## in res://games/unleashed/admin/; the only outside reference is progress/admin_loader.gd.
##
##   var core = AdminCore.new(economy)
##   core.configured() -> bool          a code hash exists (data/admin_code.json)
##   core.unlock(code) -> bool          6 digits; 5 wrong tries lock it for 30 s
##   core.unlocked -> bool              every action below needs this
##   core.grant_coins(n), grant_embers(n), give_item(kind, id), simulate_store(product_id),
##   core.set_district_stars(d, stars), unlock_district(d), reset_rivals(),
##   core.grant_car(id)                  any car, unlock only and Odyssey included, through grant_car
##   core.set_mastery(car, level 0..10), set_skill_rank(car, skill, rank), set_unlock_counter(name, value)
##   core.open_window(car), close_window(), mark_trial(car, trial_id), finish_odyssey(car),
##   core.clock_offset(days), reset_calendar()
##   core.reset_game(confirm1, confirm2, include_settings)
## Each action returns true/false, writes the ledger (source "admin") and sets flags.admin_used
## (the economy admin doors do that). Only a salted SHA-256 of the code is stored; make the
## file with:  godot --headless --path <project> --script res://games/unleashed/admin/set_code.gd -- 123456

const CODE_FILE := "res://games/unleashed/admin/data/admin_code.json"
const Career := preload("res://games/unleashed/progress/career.gd")
const MAX_TRIES := 5
const LOCK_MS := 30000

var economy: RefCounted
var unlocked := false
var _salt := ""
var _hash := ""
var _tries := 0
var _locked_until := 0
var now_ms: Callable = func() -> int: return Time.get_ticks_msec()


func _init(p_economy: RefCounted, code_cfg: Dictionary = {}) -> void:
	economy = p_economy
	var cfg := code_cfg if not code_cfg.is_empty() else _read_file()
	_salt = String(cfg.get("salt", ""))
	_hash = String(cfg.get("hash", ""))


static func _read_file() -> Dictionary:
	if not FileAccess.file_exists(CODE_FILE):
		return {}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(CODE_FILE)) != OK or typeof(json.data) != TYPE_DICTIONARY:
		return {}
	return json.data


static func hash_code(salt: String, code: String) -> String:
	return (salt + ":" + code).sha256_text()


static func valid_code_shape(code: String) -> bool:
	return code.length() == 6 and code.is_valid_int() and not code.begins_with("-") and not code.begins_with("+")


func configured() -> bool:
	return not _hash.is_empty() and not _salt.is_empty()


func locked_out() -> bool:
	return int(now_ms.call()) < _locked_until


func unlock(code: String) -> bool:
	if not configured() or locked_out() or not valid_code_shape(code):
		return false
	if hash_code(_salt, code) == _hash:
		unlocked = true
		_tries = 0
		return true
	_tries += 1
	if _tries >= MAX_TRIES:
		_tries = 0
		_locked_until = int(now_ms.call()) + LOCK_MS
	return false


func lock() -> void:
	unlocked = false


func grant_coins(amount: int) -> bool:
	return unlocked and economy.admin_grant_coins(amount)


func grant_embers(amount: int) -> bool:
	return unlocked and economy.admin_grant_embers(amount)


func give_item(kind: String, id: String) -> bool:
	return unlocked and economy.admin_give_item(kind, id)


func simulate_store(product_id: String) -> bool:
	return unlocked and bool(economy.admin_store_grant(product_id)["ok"])


func grant_car(car_id: String) -> bool:
	return unlocked and bool(economy.admin_grant_car(car_id)["ok"])


## Sets the car's mastery to the start of that level (0 to 10) from the design's points table.
func set_mastery(car_id: String, level: int) -> bool:
	if not unlocked or level < 0 or level > 10:
		return false
	var table: Array = economy.catalog.roster.mastery_points()
	return economy.admin_set_mastery(car_id, 0 if level == 0 else int(table[level - 1]))


func set_skill_rank(car_id: String, skill: String, rank: int) -> bool:
	return unlocked and economy.admin_set_skill_rank(car_id, skill, rank)


func set_unlock_counter(counter: String, value: Variant) -> bool:
	return unlocked and economy.admin_set_unlock_counter(counter, value)


func open_window(car_id: String) -> bool:
	return unlocked and economy.admin_open_window(car_id)


func close_window() -> bool:
	return unlocked and economy.admin_close_window()


func mark_trial(car_id: String, trial_id: String) -> bool:
	return unlocked and economy.admin_mark_trial(car_id, trial_id)


func finish_odyssey(car_id: String) -> bool:
	return unlocked and economy.admin_finish_odyssey(car_id)


func clock_offset(days: int) -> bool:
	return unlocked and economy.admin_clock_offset(days)


func reset_calendar() -> bool:
	return unlocked and economy.admin_reset_calendar()


func set_district_stars(district: int, stars: int) -> bool:
	if not unlocked or district < 1 or district > Career.DISTRICTS:
		return false
	for i in range(1, Career.EVENTS_PER_DISTRICT + 1):
		if not economy.admin_set_stars(Career.event_id(district, i), stars):
			return false
	return true


func unlock_district(district: int) -> bool:
	return unlocked and economy.admin_set_district(district)


func reset_rivals() -> bool:
	if not unlocked:
		return false
	economy.admin_reset_rivals()
	return true


## Two confirmations are required. Clears every Unleashed save slot; settings too only if asked.
func reset_game(confirm1: bool, confirm2: bool, include_settings: bool = false) -> bool:
	if not unlocked or not confirm1 or not confirm2:
		return false
	var ok: bool = economy.admin_reset_game()
	if include_settings and ResourceLoader.exists("res://kit/game_settings.gd"):
		var kit := load("res://kit/game_settings.gd") as Script
		kit.call("clear", "unleashed")
	return ok
