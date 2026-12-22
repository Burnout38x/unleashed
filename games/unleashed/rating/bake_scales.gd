extends SceneTree
## Bakes rating/scales.json: each car's upgrade scale (what makes all four parts at stage 5 take 3.5% off
## its benchmark lap). Run again after any change to cars.json, levels.json, balance.json or the upgrade
## shape in rating.json; tests/rating_test.gd fails on a stale table.
##   godot --headless --path <project> --script res://games/unleashed/rating/bake_scales.gd

const Rating := preload("res://games/unleashed/rating/rating.gd")


func _init() -> void:
	var doc: Dictionary = Rating.bake_scales()
	var f := FileAccess.open(Rating.SCALES_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc, " "))
	f.close()
	print("baked %d scales" % (doc.cars as Dictionary).size())
	quit()
