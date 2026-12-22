extends "res://games/unleashed/skills/kinds/base.gd"
## Overdrive (Tempest; passive, Charge): boost top speed x1.24 instead of x1.2,
## but a cell lasts 1.7 s of boost instead of 2 (Rank III x1.25, 1.8 s).
## Counterplay: it burns cells fast, so it Unleashes less often; cars drafting
## a boosting Tempest fill slipstream 50% faster (rules["boost_draft_fill_mult"],
## read by the drafting car's slipstream).


func attach() -> void:
	CarApi.set_rule(car, "boost_top_mult", num("boost_top_mult"))
	CarApi.set_rule(car, "seconds_per_cell", num("seconds_per_cell"))
	CarApi.set_rule(car, "boost_draft_fill_mult", num("drafter_fill_mult"))


func detach() -> void:
	super.detach()
	for key in ["boost_top_mult", "seconds_per_cell", "boost_draft_fill_mult"]:
		CarApi.reset_rule(car, key)
	if fx() != null:
		fx().forked_ribbon(false)


func physics(_delta: float) -> void:
	if fx() != null:
		fx().forked_ribbon(CarApi.boosting(car))
