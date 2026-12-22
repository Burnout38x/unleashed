extends "res://games/unleashed/skills/kinds/base.gd"
## Ghostline (Zenith; passive, Charge): slipstream reaches 26 m behind and 4 m
## to the side (from 18 and 3) and fills 0.55 cell a second (from 0.4)
## (Rank III 30 m, 0.6), through the car's slipstream rules.
## Counterplay: weave to break the draft; worth nothing while leading.


func attach() -> void:
	CarApi.set_rule(car, "slipstream_length", num("slipstream_length"))
	CarApi.set_rule(car, "slipstream_half_width", num("slipstream_half_width"))
	CarApi.set_rule(car, "slipstream_fill", num("slipstream_fill"))


func detach() -> void:
	super.detach()
	for key in ["slipstream_length", "slipstream_half_width", "slipstream_fill"]:
		CarApi.reset_rule(car, key)
	if fx() != null:
		fx().streaks(false)


func in_slipstream() -> bool:
	return CarApi.flag(car, "slipstreaming")


func physics(_delta: float) -> void:
	if fx() != null:
		fx().streaks(in_slipstream())
