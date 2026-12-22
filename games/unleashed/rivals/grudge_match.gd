extends RefCounted
## One Grudge match: best of three short sprints against one Rival. Pure state; the caller runs the
## sprints (race config from rivals.gd match_config) and reports each with record().

var driver := ""
var district := 1
var sprints := 3
var wins_needed := 2
var results: Array = []


func _init(p_driver: String = "", p_district: int = 1, p_sprints: int = 3, p_wins_needed: int = 2) -> void:
	driver = p_driver
	district = p_district
	sprints = p_sprints
	wins_needed = p_wins_needed


func wins() -> int:
	return results.count(true)


func losses() -> int:
	return results.count(false)


## Won by the player: enough sprints taken. Lost: the Rival has enough. Either ends the match early.
func won() -> bool:
	return wins() >= wins_needed


func lost() -> bool:
	return losses() >= wins_needed


func over() -> bool:
	return won() or lost() or results.size() >= sprints


## The number (1 to 3) of the sprint to run next.
func next_sprint() -> int:
	return results.size() + 1


func record_sprint(player_won: bool) -> void:
	if not over():
		results.append(player_won)


func score_text() -> String:
	return "%d to %d" % [wins(), losses()]
