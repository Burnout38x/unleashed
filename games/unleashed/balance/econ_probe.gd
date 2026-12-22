extends SceneTree
## Tuning aid for the balance model: runs the simulated careers with reward and price overrides held in
## memory only, so pay tables can be tried without editing the data files.
## Run: godot --headless --path <project> --script res://games/unleashed/balance/econ_probe.gd -- '<json>'
##   json: {"rewards": {"place_coins": [...], ...}, "kinds": ["average"]}  (top level keys of rewards.json)
##   "paths": {"roster_dir": ..., "prices": ..., "rewards": ..., "skills": ...} runs the model on other data files
##   (the balance pass kept the data from before it in art_src/balance/old_data/).

const Model := preload("res://games/unleashed/balance/balance_model.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var o: Variant = JSON.parse_string(args[0]) if args.size() > 0 else {}
	var m: RefCounted = Model.new((o as Dictionary).get("paths", {}) if o is Dictionary else {})
	if o is Dictionary:
		for k: String in (o as Dictionary).get("rewards", {}):
			m.catalog.rewards[k] = o["rewards"][k]
		for k: String in (o as Dictionary).get("sim", {}):
			m.cfg["sim"][k] = o["sim"][k]
	var kinds: Array = (o as Dictionary).get("kinds", ["average"]) if o is Dictionary else ["average"]
	for kind: String in kinds:
		var c: Dictionary = m.career_avg(kind)
		var line := kind
		for h in [1, 2, 5, 10, 20]:
			line += "  h%d %d/%d" % [h, c["hours_avg"][h]["coins"], c["hours_avg"][h]["embers"]]
		print(line)
		print("   cars: %s; districts %s; unlocks %s; dead end %.0f min (%s)" % [str(c["cars"]), str(c["districts"]), str(c["unlocks"]), c["dead_end_min"], c.get("dead_end_at", "")])
	quit(0)
