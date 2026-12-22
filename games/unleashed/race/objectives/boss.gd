extends "res://games/unleashed/race/objective.gd"
## Boss: best of 3 heats against the chapter boss ("boss": car id). One race is
## one heat: finishing ahead of the boss wins the heat. "series": {"won", "lost"}
## carries the heats so far (the story slice passes the last result's series
## back for the next heat). The series is won at 2 heats won ("won") and lost at
## 2 heats lost ("failed"); a heat that settles nothing ends "heat_won" or
## "heat_lost" so the next heat can be started.

const NEED := 2


func on_setup() -> void:
	var series: Dictionary = params.get("series", {})
	data["boss"] = str(params.get("boss", ""))
	data["won"] = int(series.get("won", 0))
	data["lost"] = int(series.get("lost", 0))
	data["heat"] = ""


func on_start() -> void:
	mark(str(data["boss"]), "boss")


func on_event(k: String, args: Array) -> void:
	if k != "finished" or not str(data["heat"]).is_empty():
		return
	var who := str(args[0])
	if is_me(who):
		_heat(true)
	elif who == str(data["boss"]):
		_heat(false)


func _heat(won: bool) -> void:
	data["heat"] = "won" if won else "lost"
	if won:
		data["won"] = int(data["won"]) + 1
	else:
		data["lost"] = int(data["lost"]) + 1
	var score := "%d-%d" % [int(data["won"]), int(data["lost"])]
	if int(data["won"]) >= NEED:
		win("series won " + score)
	elif int(data["lost"]) >= NEED:
		fail("series lost " + score)
	else:
		_decide("heat_won" if won else "heat_lost", "heat %s, series %s" % [data["heat"], score])


func summary() -> Dictionary:
	var out := super.summary()
	out["series"] = {"won": int(data["won"]), "lost": int(data["lost"])}
	return out


func progress() -> float:
	return float(data["won"]) / float(NEED)


func lines() -> Array:
	var b: RefCounted = car(str(data["boss"]))
	var name_ := str(b.get("display_name")).to_upper() if b != null else "THE BOSS"
	return ["BEAT %s  ·  heats %d-%d" % [name_, int(data["won"]), int(data["lost"])]]
