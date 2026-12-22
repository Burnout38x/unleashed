extends RefCounted
## The opening's saved state: whether it is done, and where to pick it up if
## the game was closed part way. Kept in the profile's "prologue" section when
## the profile has one (prologue/WIRING.md adds it to the save defaults), else
## in its own small file. A beat is written when it starts, so a closed game
## resumes at the start of that beat; the race itself never resumes half run
## (it starts again from its grid scene).
##
##   var p := Progress.new()        # Progress.new(true) keeps everything in memory (tests)
##   p.done(), p.beat(), p.car(), p.place(), p.mark(beat, extra), p.finish(skipped), p.reset()

const PROFILE := "res://games/unleashed/progress/profile.gd"
const FILE := "user://unleashed_prologue.json"

const FRESH := {"done": false, "beat": "", "car": "", "place": 0, "wrecks": 0, "skipped": false, "driven": []}

## Beats a closed game resumes at (the race resumes at its grid scene).
const RESUME := {"shift": "shift", "slot": "slot", "pick": "pick", "grid": "grid", "race": "grid", "after": "stand",
		"stand": "stand", "own": "own"}

static var _memory_store := {}

var memory := false
var data := {}


func _init(in_memory: bool = false) -> void:
	memory = in_memory
	data = _read()


## True for a borrowed car the player drove in the opening (the garage shows it as "Driven once").
static func driven_once(car_id: String) -> bool:
	var p: RefCounted = (load("res://games/unleashed/prologue/progress.gd") as Script).new()
	return (p.get("data").get("driven", []) as Array).has(car_id)


static func clear_memory() -> void:
	_memory_store = {}


func done() -> bool:
	return bool(data.get("done", false))


func beat() -> String:
	return str(data.get("beat", ""))


## Where a new start begins: "" means the first scene.
func resume_beat() -> String:
	return str(RESUME.get(beat(), ""))


func car() -> String:
	return str(data.get("car", ""))


func place() -> int:
	return int(data.get("place", 0))


func mark(beat_id: String, extra: Dictionary = {}) -> void:
	data["beat"] = beat_id
	data.merge(extra, true)
	_write()


func finish(skipped: bool) -> void:
	data["done"] = true
	data["beat"] = ""
	data["skipped"] = skipped
	if not car().is_empty() and not (data["driven"] as Array).has(car()):
		(data["driven"] as Array).append(car())
	_write()


## A replay from Story starts from the top and keeps "done".
func restart() -> void:
	var was := done()
	var driven: Array = data.get("driven", [])
	data = FRESH.duplicate(true)
	data["done"] = was
	data["driven"] = driven
	_write()


func reset() -> void:
	data = FRESH.duplicate(true)
	_write()


func _profile() -> RefCounted:
	if memory or not ResourceLoader.exists(PROFILE):
		return null
	var script := load(PROFILE) as Script
	if not (script.call("fresh") as Dictionary).has("prologue"):
		return null
	return script.call("shared")


func _read() -> Dictionary:
	var out := FRESH.duplicate(true)
	var got: Variant = null
	if memory:
		got = _memory_store.duplicate(true)
	else:
		var prof := _profile()
		if prof != null:
			got = (prof.get("data") as Dictionary).get("prologue", {})
		elif FileAccess.file_exists(FILE):
			got = JSON.parse_string(FileAccess.get_file_as_string(FILE))
	if got is Dictionary:
		for k: String in FRESH:
			if (got as Dictionary).has(k):
				out[k] = got[k]
	out["place"] = int(out["place"])
	out["wrecks"] = int(out["wrecks"])
	return out


func _write() -> void:
	if memory:
		_memory_store = data.duplicate(true)
		return
	var prof := _profile()
	if prof != null:
		(prof.get("data") as Dictionary)["prologue"] = data.duplicate(true)
		prof.call("save")
		return
	var f := FileAccess.open(FILE, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data))
		f.close()
