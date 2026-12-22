extends RefCounted
## Saves and loads ghosts, one slot a key ("ghost-<place>-<dir>-<light>", "ghost-daily").
## Files in user://ghosts/, or memory only (tests, or a device that cannot write).
## A slot holds the best lap only; saving a slower lap keeps the old one.

const Data := preload("res://games/unleashed/ghost/ghost_data.gd")
const DIR := "user://ghosts/"

static var memory_only := false
static var _memory := {}


static func slot_key(place: String, direction: String = "fwd", light: String = "day") -> String:
	return "ghost-%s-%s-%s" % [place, direction, light]


static func _path(key: String) -> String:
	return DIR + key.validate_filename() + ".gh"


## Saves rec when it beats the slot's lap. Returns {saved, bytes}.
static func save_if_best(rec: Dictionary) -> Dictionary:
	var held := load_key(str(rec["key"]))
	if not held.is_empty() and float(held["lap_time"]) <= float(rec["lap_time"]):
		return {"saved": false, "bytes": 0}
	var bytes := Data.to_bytes(rec)
	if bytes.size() > Data.MAX_BYTES:
		return {"saved": false, "bytes": bytes.size()}
	if memory_only:
		_memory[rec["key"]] = bytes
	else:
		DirAccess.make_dir_recursive_absolute(DIR)
		var f := FileAccess.open(_path(str(rec["key"])), FileAccess.WRITE)
		if f == null:
			_memory[rec["key"]] = bytes
		else:
			f.store_buffer(bytes)
			f.close()
	return {"saved": true, "bytes": bytes.size()}


static func load_key(key: String) -> Dictionary:
	if _memory.has(key):
		return Data.from_bytes(_memory[key])
	if memory_only or not FileAccess.file_exists(_path(key)):
		return {}
	return Data.from_bytes(FileAccess.get_file_as_bytes(_path(key)))


static func size_of(key: String) -> int:
	if _memory.has(key):
		return (_memory[key] as PackedByteArray).size()
	return FileAccess.get_file_as_bytes(_path(key)).size() if FileAccess.file_exists(_path(key)) else 0


static func erase(key: String) -> void:
	_memory.erase(key)
	if FileAccess.file_exists(_path(key)):
		DirAccess.remove_absolute(_path(key))
