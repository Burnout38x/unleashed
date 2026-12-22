extends RefCounted
## Reads the launcher's shared settings and stores this game's own settings.
##
## Uses res://kit/game_settings.gd and res://kit/settings.gd when the launcher
## provides them. Without them (the game run on its own) this game's values are
## kept in a file of the same shape, user://game_settings/unleashed.json (only
## values the kit would accept: bool, number or text), and the shared settings
## use their defaults. If that file cannot be written they are kept in memory
## for the session.

const GAME_ID := "unleashed"
const GAME_SETTINGS_PATH := "res://kit/game_settings.gd"
const SHARED_SETTINGS_PATH := "res://kit/settings.gd"
const SHARED_FALLBACKS := {"vibration": true, "trigger_sensitivity": 0.5, "master_volume": 1.0}
const FALLBACK_FILE := "user://game_settings/unleashed.json"

static var _memory := {}
static var _game_kit: Script = null
static var _shared_kit: Script = null
static var _looked := false
static var _file_loaded := false
static var _file_ok := false


static func _look() -> void:
	if _looked:
		return
	_looked = true
	if ResourceLoader.exists(GAME_SETTINGS_PATH):
		_game_kit = load(GAME_SETTINGS_PATH) as Script
	if ResourceLoader.exists(SHARED_SETTINGS_PATH):
		_shared_kit = load(SHARED_SETTINGS_PATH) as Script


## True when the values are saved (by the launcher's kit, or in this game's own
## file when run alone), false when only kept in memory.
static func persistent() -> bool:
	_look()
	if _game_kit != null:
		return true
	_load_file()
	return _file_ok


## True when the launcher's kit keeps the values.
static func uses_kit() -> bool:
	_look()
	return _game_kit != null


## Tests: use this script as the game settings kit (null: look again for the real one).
static func use_kit(kit: Script) -> void:
	_looked = kit != null
	_game_kit = kit
	if kit == null:
		_shared_kit = null


## Forgets what is kept in memory, so the next read comes from the kit or the file.
static func reload() -> void:
	_memory = {}
	_file_loaded = false
	if _game_kit != null and _game_kit.has_method("reload"):
		_game_kit.call("reload")


static func _load_file() -> void:
	if _file_loaded:
		return
	_file_loaded = true
	_memory = {}
	_file_ok = DirAccess.make_dir_recursive_absolute(FALLBACK_FILE.get_base_dir()) == OK
	if not FileAccess.file_exists(FALLBACK_FILE):
		return
	var file := FileAccess.open(FALLBACK_FILE, FileAccess.READ)
	if file == null:
		return
	var reader := JSON.new()
	if reader.parse(file.get_as_text()) == OK and typeof(reader.data) == TYPE_DICTIONARY:
		_memory = reader.data


static func _save_file() -> bool:
	var tmp := FALLBACK_FILE + ".tmp"
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(_memory, "\t", true, true))
	file.close()
	return DirAccess.rename_absolute(tmp, FALLBACK_FILE) == OK


## This game's own setting, or fallback.
static func get_value(key: String, fallback: Variant) -> Variant:
	_look()
	if _game_kit != null:
		return _game_kit.call("get_value", GAME_ID, key, fallback)
	_load_file()
	return _memory.get(key, fallback)


## Stores one of this game's own settings. True if it was kept.
static func set_value(key: String, value: Variant) -> bool:
	_look()
	if _game_kit != null:
		var ok: bool = _game_kit.call("set_value", GAME_ID, key, value)
		if ok:
			return true
	_load_file()
	_memory[key] = value
	if typeof(value) in [TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING]:
		_file_ok = _save_file()
	return true


## A setting shared with the launcher ("vibration", "trigger_sensitivity", ...).
static func shared(key: String) -> Variant:
	_look()
	if _shared_kit != null:
		var value: Variant = _shared_kit.call("get_value", key)
		if value != null:
			return value
	return SHARED_FALLBACKS.get(key, null)


## False when the launcher's vibration switch is off or this game's rumble is at 0%.
static func vibration_on() -> bool:
	return bool(shared("vibration")) and rumble_scale() > 0.0


## This game's rumble strength, 0.0 to 1.0 (settings key hap_vibration).
static func rumble_scale() -> float:
	return clampf(float(get_value("hap_vibration", 100)) / 100.0, 0.0, 1.0)


## 0.1 (dull) to 1.0 (sharp); 0.5 is a straight line.
static func trigger_sensitivity() -> float:
	return clampf(float(shared("trigger_sensitivity")), 0.1, 1.0)


## The launcher's graphics tier when it has one ("low", "medium", "high"; "ultra" counts as high).
static func shared_tier() -> String:
	_look()
	if _shared_kit != null and _shared_kit.has_method("resolved_graphics_tier"):
		var tier := String(_shared_kit.call("resolved_graphics_tier"))
		return "high" if tier == "ultra" else tier
	return "high" if RenderingServer.get_current_rendering_method() == "forward_plus" else "medium"


## The launcher's automatic 3D resolution scale for this device, or 1.0.
static func auto_scale() -> float:
	_look()
	if _shared_kit != null and _shared_kit.has_method("auto_resolution_scale"):
		return float(_shared_kit.call("auto_resolution_scale",
				DisplayServer.is_touchscreen_available(), DisplayServer.screen_get_size()))
	return 1.0
