extends "res://games/unleashed/skills/kinds/base.gd"
## Afterglow (Lumen; passive, Charge): a clean drift exit pays 0.35 cell instead
## of 0.2 (Rank III 0.45), through the car's rules["clean_exit_bonus"].
## Counterplay: any contact or gadget hit during the drift (or its 0.4 s exit)
## voids the clean exit: the bonus the car just paid is taken back.

var _in_drift := false
var _void := false
## Bonus kept from the last clean exit (cells), for tests and the display.
var last_paid := 0.0


func attach() -> void:
	CarApi.set_rule(car, "clean_exit_bonus", num("clean_exit_bonus"))
	if not car.is_connected("impacted", _on_impacted):
		car.impacted.connect(_on_impacted)


func detach() -> void:
	super.detach()
	CarApi.reset_rule(car, "clean_exit_bonus")
	if car.is_connected("impacted", _on_impacted):
		car.impacted.disconnect(_on_impacted)
	_in_drift = false


func on_event(name: String, args: Array) -> void:
	var me := my_id()
	match name:
		"drift_started":
			if args[0] == me:
				_in_drift = true
				_void = false
		"contact":
			if _in_drift and (args[0] == me or args[1] == me):
				_void = true
		"gadget_hit":
			if _in_drift and args[2] == me:
				_void = true
		"drift_ended":
			if args[0] != me:
				return
			if bool(args[1]):
				if _void:
					CarApi.take(car, num("clean_exit_bonus"))
					last_paid = 0.0
				else:
					last_paid = num("clean_exit_bonus")
					if fx() != null:
						fx().flare_tail()
			_in_drift = false
			_void = false


func _on_impacted(_strength: float) -> void:
	if _in_drift:
		_void = true
