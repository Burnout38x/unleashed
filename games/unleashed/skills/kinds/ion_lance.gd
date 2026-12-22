extends "res://games/unleashed/skills/kinds/base.gd"
## Ion Lance (Meridian; triggered, Contact; 1 cell, 20 s, Rank III 17 s): a
## white line scans 60 m ahead, 3 m wide, in 0.3 s; the first car hit is marked
## for 3 s; Meridian's next contact with that car in those 3 s is a takedown.
## Counterplay: the marked car gets an ember outline and a warning tone (the
## skill_mark signal): brake, swerve, Phase Step (ghosted contact does not
## count), drop a Decoy (it takes the lance) or Unleash (immune; Unleash also
## ends a mark). The scan stops at walls. A miss still costs the cell.

## Decoys (gadgets/, S6) join this group to take the lance.
const DECOYS := "unleashed_decoys"

var _scanning := false
var _scan_t := 0.0
var _victim: Node3D = null
var _mark_left := 0.0
## Result of the last scan: "" (none yet), "hit", "decoy", "immune", "miss"; and the victim's id.
var last_result := ""
var last_victim := ""
## How far the line reached this step (m), for the display.
var scan_reach := 0.0


func activate() -> void:
	_scanning = true
	_scan_t = 0.0
	scan_reach = 0.0
	last_result = ""
	last_victim = ""
	active = true


func physics(delta: float) -> void:
	if _scanning:
		_scan(delta)
	if _victim != null:
		_hold_mark(delta)
	active = _scanning or _victim != null


func _scan(delta: float) -> void:
	_scan_t += delta
	var range_m := num("range")
	var reach := range_m * clampf(_scan_t / num("scan_time"), 0.0, 1.0)
	var axes := CarApi.flat_axes(car)
	var nose: Vector3 = car.global_position + axes[0] * CarApi.half_length(car)
	var wall := wall_distance(nose + Vector3.UP * 0.3, axes[0], reach)
	reach = minf(reach, wall)
	scan_reach = reach
	if fx() != null:
		fx().scan(true, reach)
	var best: Node3D = null
	var best_along := INF
	var candidates: Array = others()
	for d in car.get_tree().get_nodes_in_group(DECOYS):
		if d is Node3D and d != car:
			candidates.append(d)
	for other: Node3D in candidates:
		if CarApi.is_ghosted(other):
			continue
		var f := frame_of(other)
		var along := f.x - CarApi.half_length(car)
		if along < -CarApi.half_length(other) or along > reach:
			continue
		if absf(f.y) - CarApi.half_width(other) > num("width") * 0.5:
			continue
		if along < best_along:
			best_along = along
			best = other
	if best != null:
		_scanning = false
		if fx() != null:
			fx().scan(false, 0.0)
		last_victim = CarApi.car_id(best)
		if best.is_in_group(DECOYS):
			last_result = "decoy"
		elif CarApi.unleashed(best):
			last_result = "immune"
		else:
			last_result = "hit"
			_victim = best
			_mark_left = num("mark_time")
			emit_mark(last_victim, true)
			if fx() != null:
				fx().mark(best, true, _mark_left)
		return
	if _scan_t >= num("scan_time") - 0.0001:
		_scanning = false
		last_result = "miss"
		if fx() != null:
			fx().scan(false, 0.0)


func _hold_mark(delta: float) -> void:
	if not is_instance_valid(_victim):
		_victim = null
		return
	_mark_left -= delta
	if fx() != null:
		fx().mark(_victim, true, _mark_left)
	# Unleash beats every mark.
	if CarApi.unleashed(_victim) or _mark_left <= 0.0001:
		_end_mark()
		return
	if CarApi.touching(car, _victim) and not CarApi.is_ghosted(_victim) and not CarApi.is_ghosted(car) \
			and not _runner_untouchable(_victim) and not runner.untouchable():
		var vid := CarApi.car_id(_victim)
		_end_mark()
		Events.bus().takedown.emit(my_id(), vid, "ion_lance")


func _runner_untouchable(node: Node) -> bool:
	for child in node.get_children():
		if child.has_method("untouchable") and child != runner:
			return bool(child.call("untouchable"))
	return false


func _end_mark() -> void:
	if _victim != null and is_instance_valid(_victim):
		emit_mark(CarApi.car_id(_victim), false)
		if fx() != null:
			fx().mark(_victim, false, 0.0)
	_victim = null
	_mark_left = 0.0


func detach() -> void:
	_scanning = false
	_end_mark()
	if fx() != null:
		fx().scan(false, 0.0)
	super.detach()


func marked() -> String:
	return CarApi.car_id(_victim) if _victim != null and is_instance_valid(_victim) else ""


func mark_left() -> float:
	return _mark_left if _victim != null else 0.0


func active_left() -> float:
	return mark_left()


## Good chance: a car in the corridor within range, in clear sight, not Unleashed.
func chance(ctx: Dictionary) -> Dictionary:
	var axes := CarApi.flat_axes(car)
	var nose: Vector3 = car.global_position + axes[0] * CarApi.half_length(car)
	var wall := wall_distance(nose + Vector3.UP * 0.3, axes[0], num("range"))
	var best := ""
	var best_along := INF
	for other: Node3D in others():
		if CarApi.is_ghosted(other) or CarApi.unleashed(other):
			continue
		var f := frame_of(other)
		var along := f.x - CarApi.half_length(car)
		if along < 2.0 or along > minf(num("range") * 0.8, wall):
			continue
		if absf(f.y) - CarApi.half_width(other) > num("width") * 0.5 - 0.3:
			continue
		if along < best_along:
			best_along = along
			best = CarApi.car_id(other)
	if best.is_empty():
		return {"ok": false}
	return {"ok": true, "at_player": is_human(best, ctx), "target": best}
