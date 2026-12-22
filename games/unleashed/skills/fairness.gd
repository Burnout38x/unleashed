extends RefCounted
## The fairness switches for skills (DESIGN.md sections 4B and 5): per event,
## skills are "on", "off" or "capped".
##   on      every skill at the rank the player earned.
##   off     no skill at all: triggered skills refuse and passives stop (their
##           rules go back to the defaults). Time attack's Pure board (the
##           default, and the only one with medals, payout and ghosts).
##   capped  skills on but every rank held at Rank I, so earned ranks give no
##           edge (Daily Run loaners, Versus Balanced, online brackets).
## Time attack's Open board keeps skills on, with no medals, payout or ghost slot.
##
##   const Fairness := preload("res://games/unleashed/skills/fairness.gd")
##   runner.set_mode(Fairness.mode_for({"mode": "time_attack"}))   # "off"
##   Fairness.board({"mode": "time_attack", "board": "open"})       # {medals: false, ...}

const MODES := ["on", "off", "capped"]


## Skills mode for an event: {mode, skills ("on", "off", "pure", "capped"), board ("pure", "open")}.
static func mode_for(event: Dictionary) -> String:
	var mode := String(event.get("mode", "circuit"))
	var skills := String(event.get("skills", "on"))
	if mode == "time_attack":
		# Pure is the default board; only Open keeps skills.
		if String(event.get("board", "pure")) != "open":
			return "off"
		return "capped" if skills == "capped" else "on"
	if skills in ["off", "pure"]:
		return "off"
	if skills == "capped":
		return "capped"
	return "on"


## What a run on this board earns: medals, payout, a ghost slot.
static func board(event: Dictionary) -> Dictionary:
	if String(event.get("mode", "")) == "time_attack" and String(event.get("board", "pure")) == "open":
		return {"medals": false, "payout": false, "ghost": false, "skills": true}
	if String(event.get("mode", "")) == "time_attack":
		return {"medals": true, "payout": true, "ghost": true, "skills": false}
	return {"medals": false, "payout": true, "ghost": false, "skills": mode_for(event) != "off"}


## The rank a car's skill runs at under a mode.
static func rank_under(mode: String, earned: int) -> int:
	return 1 if mode == "capped" else clampi(earned, 1, 3)


## Daily Run: everyone drives the loaner of the day, so everyone has the same skill.
static func same_car_for_all(event: Dictionary) -> bool:
	return String(event.get("mode", "")) == "daily_run"
