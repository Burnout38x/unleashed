extends "res://games/unleashed/skills/kinds/base.gd"
## Bulwark (Cinder; triggered, Contact; 1 cell, 15 s): for 3 s (Rank III 3.5 s)
## the car counts as 1.6 times its mass in shoves, its wreck threshold rises
## from 18 to 26 m/s, and Pulse Ram and Tow Line do not touch it.
## Counterplay: back off for 3 s; contact is still not a takedown (only Unleash
## or Ion Lance make one, and this skill never sends one); Static Net and Cold
## Patch still work.

var _left := 0.0
var _saved_mass := 1.0
var _saved_wreck := 18.0


func activate() -> void:
	if not active:
		_saved_mass = CarApi.contact_mass_mult(car)
		_saved_wreck = CarApi.wreck_threshold(car)
	active = true
	_left = num("duration")
	CarApi.set_contact(car, num("contact_mass_mult"), num("wreck_threshold"))
	if fx() != null:
		fx().plates(true)


func physics(delta: float) -> void:
	if not active:
		return
	_left -= delta
	if _left <= 0.0001:
		_end()


func detach() -> void:
	if active:
		_end()
	super.detach()


func _end() -> void:
	active = false
	_left = 0.0
	CarApi.set_contact(car, _saved_mass, _saved_wreck)
	if fx() != null:
		fx().plates(false)


func active_left() -> float:
	return _left if active else 0.0


func immune_to(kind: String) -> bool:
	return active and kind in (def.get("immune", []) as Array)


## Good chance: another car side by side (overlapping along, within 1.5 m beside).
func chance(ctx: Dictionary) -> Dictionary:
	for other: Node3D in others():
		if CarApi.is_ghosted(other):
			continue
		var f := frame_of(other)
		var gap := absf(f.y) - CarApi.half_width(car) - CarApi.half_width(other)
		if absf(f.x) < 4.5 and gap < 1.5:
			var oid := CarApi.car_id(other)
			return {"ok": true, "at_player": is_human(oid, ctx), "target": oid}
	return {"ok": false}
