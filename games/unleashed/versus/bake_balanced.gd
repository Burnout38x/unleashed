extends SceneTree
## Writes versus/balanced.json from the roster and the balance model.
## Run: godot --headless --path <project> --script res://games/unleashed/versus/bake_balanced.gd
## Prints one line per car and BAKE DONE.

const Model := preload("res://games/unleashed/balance/balance_model.gd")
const Balanced := preload("res://games/unleashed/versus/balanced.gd")


func _initialize() -> void:
	var m: RefCounted = Model.new()
	if not bool(m.get("ok")):
		print("BAKE FAIL the balance model did not load")
		quit(1)
		return
	var doc := Balanced.bake(m)
	for id: String in doc["cars"]:
		var s: Dictionary = doc["cars"][id]
		var hover := str((m.get("roster").call("car", id) as Dictionary)["drive_type"]) == "hover"
		print("%s %s -> %.2f%%" % [id, JSON.stringify(s), Balanced.benchmark_pct(m, s, hover)])
	var f := FileAccess.open(Balanced.PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc, "\t", false) + "\n")
	f.close()
	print("BAKE DONE")
	quit(0)
