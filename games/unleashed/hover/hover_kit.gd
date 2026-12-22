extends RefCounted
## Making cars for the hover slice: a hover car or a wheeled car, both on
## scripts/car.gd, which calls hover/hover_pads.gd from its suspension step
## when drive_type is "hover". (A stand in copy of the car was used while S2
## added the hook; it is gone now the hook is in car.gd.)
##
##   var car := HoverKit.make_car("hover")            # Skiff numbers from hover/hover_defaults.json
##   var car := HoverKit.make_car("hover", profile)   # any cars/<id>.json style dictionary of export names
##   var car := HoverKit.make_car("wheels")           # the car as it is (Blade)
##   add_child(car); HoverKit.add_feel(car)           # pad glow, dust ring, thrusters, hull
##   var pads := HoverKit.pads_of(car)                # hover/hover_pads.gd (null on wheels)

const REAL_CAR := "res://games/unleashed/scripts/car.gd"
const HoverPads := preload("res://games/unleashed/hover/hover_pads.gd")
const FEEL := "res://games/unleashed/hover/hover_feel.gd"


## True once car.gd has the hook (a drive_type export, a pads member and a call
## to suspension_step) and parses.
static func real_hook() -> bool:
	var script := load(REAL_CAR) as Script
	if script == null or not script.can_instantiate():
		return false
	var names := {}
	for p in script.get_script_property_list():
		names[p["name"]] = true
	if not (names.has("drive_type") and names.has("pads")):
		return false
	var src := script.source_code
	return src.is_empty() or src.contains("suspension_step")


static func car_script() -> Script:
	if not real_hook():
		push_error("scripts/car.gd has no hover hook (drive_type, pads, suspension_step): hover cars drive as wheeled cars")
	return load(REAL_CAR) as Script


## A car, not yet in the tree. drive_type "hover" applies the hover profile.
static func make_car(drive_type: String = "hover", profile: Dictionary = {}) -> RigidBody3D:
	var car := car_script().new() as RigidBody3D
	if drive_type == "hover":
		HoverPads.apply_profile(car, profile)
		car.set("drive_type", "hover")
	else:
		if not profile.is_empty():
			HoverPads.apply_profile(car, profile)
		car.set("drive_type", "wheels")
	return car


static func pads_of(car: Object) -> HoverPads:
	if car == null or not ("pads" in car):
		return null
	return car.get("pads") as HoverPads


## Adds the hover look (hull, pods, pad glow, dust ring, thrusters) to a car in the tree.
static func add_feel(car: RigidBody3D) -> Node3D:
	if pads_of(car) == null:
		return null
	var feel := (load(FEEL) as Script).new() as Node3D
	feel.name = "HoverFeel"
	feel.set("car", car)
	# A car that carries its own hover model (the look loader tags it) hides the stand-in hull.
	var body := car.get_node_or_null("Body")
	feel.set("use_stand_in_look", body == null or not body.has_meta("car_id"))
	car.add_child(feel)
	return feel
