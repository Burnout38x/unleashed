extends RefCounted
## Surface lookup for every car, wheels and hover (DESIGN.md section 4C).
##
##   var name := Surfaces.surface_of(hit["collider"])        # "road", "kerb", "gravel", "grass", "water"
##   var n := Surfaces.numbers(name, "hover")                # {grip, drag, bump, wreck}
##   var n := Surfaces.numbers(name, "wheels", true)         # the off-road row (Ridge)
##
## The surface of a collider is its meta "surface" (set by the track import,
## tools/track_import/post_import.gd), else the part of its node name before the
## first "_" ("gravel_yard" -> "gravel"). Anything not in the table reads as road.
## The table is hover/surfaces.json, read once and cached.

const Data := preload("res://games/unleashed/core/data.gd")
const PATH := "res://games/unleashed/hover/surfaces.json"
const DEFAULT := "road"

static var _table: Dictionary = {}
## Collider instance id -> surface name, so a ray hit costs one dictionary read.
static var _cache: Dictionary = {}
static var _walls: Dictionary = {}


static func table() -> Dictionary:
	if _table.is_empty():
		var r := Data.load_json(PATH)
		if r.ok:
			_table = r.data.get("surfaces", {})
		if _table.is_empty():
			push_warning("hover/surfaces.json did not load; every surface reads as road")
			_table = {DEFAULT: {
				"wheels": {"grip": 1.0, "drag": 0.0, "bump": false, "wreck": false},
				"offroad": {"grip": 1.0, "drag": 0.0, "bump": false, "wreck": false},
				"hover": {"grip": 1.0, "drag": 0.0, "bump": false, "wreck": false}}}
	return _table


## The surface name of a collider (an Object from a ray hit, or null).
static func surface_of(collider: Object) -> String:
	if collider == null:
		return DEFAULT
	var id := collider.get_instance_id()
	if _cache.has(id):
		return _cache[id]
	var name := DEFAULT
	if collider.has_meta("surface"):
		name = String(collider.get_meta("surface"))
	elif collider is Node:
		name = String((collider as Node).name).get_slice("_", 0).to_lower()
	if not table().has(name):
		name = DEFAULT
	if _cache.size() > 4096:
		_cache.clear()
	_cache[id] = name
	return name


## The numbers for a surface and a drive type ("wheels" or "hover").
## offroad picks the off-road row for wheeled cars that have it.
static func numbers(surface: String, drive_type: String, offroad: bool = false) -> Dictionary:
	var t := table()
	var row: Dictionary = t.get(surface, t.get(DEFAULT, {}))
	var key := "hover" if drive_type == "hover" else ("offroad" if offroad else "wheels")
	return row.get(key, {"grip": 1.0, "drag": 0.0, "bump": false, "wreck": false})


static func grip(surface: String, drive_type: String, offroad: bool = false) -> float:
	return float(numbers(surface, drive_type, offroad).get("grip", 1.0))


static func drag(surface: String, drive_type: String, offroad: bool = false) -> float:
	return float(numbers(surface, drive_type, offroad).get("drag", 0.0))


## True when touching this surface wrecks a car of this drive type (water on wheels).
static func wrecks(surface: String, drive_type: String) -> bool:
	return bool(numbers(surface, drive_type).get("wreck", false))


## True for a wall (group "unleashed_wall", as the track import and the grey
## track mark them, or surface meta / name "wall"). Hover pads never stand on walls.
static func is_wall(collider: Object) -> bool:
	if collider == null:
		return false
	var id := collider.get_instance_id()
	if _walls.has(id):
		return _walls[id]
	var wall := false
	if collider is Node and (collider as Node).is_in_group("unleashed_wall"):
		wall = true
	elif collider.has_meta("surface"):
		wall = String(collider.get_meta("surface")) == "wall"
	else:
		wall = collider is Node and String((collider as Node).name).to_lower().begins_with("wall")
	if _walls.size() > 4096:
		_walls.clear()
	_walls[id] = wall
	return wall


## Forget cached colliders (a new track was loaded).
static func clear_cache() -> void:
	_cache.clear()
	_walls.clear()
