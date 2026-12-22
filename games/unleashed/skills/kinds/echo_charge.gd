extends "res://games/unleashed/skills/kinds/base.gd"
## Echo Charge (Meridian; passive, Charge): when its Unleash ends, 0.5 cell
## returns (Rank III 0.75); each takedown during that Unleash returns 0.25
## more, to at most 1 cell. The car pays it from its rules (unleash_refund,
## unleash_refund_per_takedown, unleash_refund_max) when an Unleash runs out;
## an Unleash cut short by a wreck returns nothing.
## Counterplay: stay away from it during Unleash and deny it takedowns.


func attach() -> void:
	CarApi.set_rule(car, "unleash_refund", num("unleash_refund"))
	CarApi.set_rule(car, "unleash_refund_per_takedown", num("per_takedown"))
	CarApi.set_rule(car, "unleash_refund_max", num("refund_cap"))


func detach() -> void:
	super.detach()
	for key in ["unleash_refund", "unleash_refund_per_takedown", "unleash_refund_max"]:
		CarApi.reset_rule(car, key)


func on_event(name: String, args: Array) -> void:
	if name == "unleash" and args[0] == my_id() and not bool(args[1]) and fx() != null:
		fx().tail_glow(num("unleash_refund"))
