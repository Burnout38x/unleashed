extends SceneTree
## Benchmark laps for the balance model (DESIGN.md section 4A): the S2 autopilot drives one clean lap
## with no Charge and no skill, using each car's roster stats. One process per few cars: the laps
## are slow on a loaded machine.
## Run: godot --headless --path <project> --script res://games/unleashed/balance/bench_laps.gd -- blade vapor
## Prints one line a car:  LAP <id> <seconds> top <m/s> impacts <n>   (or LAP <id> ERROR <words>)

const Autopilot := preload("res://games/unleashed/tests/autopilot.gd")
const Roster := preload("res://games/unleashed/roster/roster.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Engine.physics_ticks_per_second = 60
	var ids: Array = Array(OS.get_cmdline_user_args())
	var track := "saltline"
	for a in ids.duplicate():
		if String(a).begins_with("track="):
			track = String(a).substr(6)
			ids.erase(a)
	var r: RefCounted = Roster.shared()
	for id in ids:
		var stats: Dictionary = r.car_stats(String(id))
		if stats.is_empty():
			print("LAP %s ERROR unknown car" % id)
			continue
		var res: Dictionary = await Autopilot.benchmark_lap(self, stats, track, {"max_s": 300.0})
		if bool(res["ok"]):
			print("LAP %s %.3f top %.2f impacts %d" % [id, float(res["lap_s"]), float(res["top_speed_ms"]), int(res["impacts"])])
		else:
			print("LAP %s ERROR %s" % [id, String(res["error"])])
	quit(0)
