extends RefCounted
## What every skill behaviour offers the runner (skills/skill_runner.gd). One
## script per skill in this folder extends it. A skill acts only through
## skills/car_api.gd (the car control contract and the Charge calls).
##
## Life: attach() when the runner starts it (passives change their rules here),
## physics(delta) every physics step while skills are on, on_event() for bus
## signals about any car, detach() gives back everything it changed.
## Triggered skills: blocked_reason() before paying, activate() after the tell.

const CarApi := preload("res://games/unleashed/skills/car_api.gd")
const Events := preload("res://games/unleashed/core/events.gd")

var runner: Node
var car: RigidBody3D
var id := ""
## Every number of this skill at its rank (skill_defs.gd resolve()).
var def: Dictionary = {}
## True while the effect runs (after the tell).
var active := false


func setup(p_runner: Node, p_car: RigidBody3D, p_def: Dictionary) -> void:
	runner = p_runner
	car = p_car
	def = p_def
	id = String(p_def.get("id", ""))


func is_triggered() -> bool:
	return def.get("kind") == "triggered"


func family() -> String:
	return String(def.get("family", ""))


func num(key: String) -> float:
	return float(def.get(key, 0.0))


func my_id() -> String:
	return CarApi.car_id(car)


func attach() -> void:
	pass


func detach() -> void:
	active = false


func physics(_delta: float) -> void:
	pass


## Bus signal about any car: name and its arguments.
func on_event(_name: String, _args: Array) -> void:
	pass


## "" when the skill may be triggered now (beyond cost, cooldown and Unleash), else why not.
func blocked_reason() -> String:
	return ""


## The effect, after the 0.2 s tell.
func activate() -> void:
	pass


## Seconds of effect left (0 when idle), for the Skill button.
func active_left() -> float:
	return 0.0


## For computer drivers: is now a good chance? {"ok": bool, "at_player": bool,
## "essential": bool (an escape: Legend does not hold it for Unleash), "target": id}.
## ctx: "humans" (ids of human cars), "hazards" ([{position, kind}]), "straight" (bool),
## "updraft_gap" (bool).
func chance(_ctx: Dictionary) -> Dictionary:
	return {"ok": false}


## True when this skill makes the car ignore a gadget or skill of this kind now.
func immune_to(_kind: String) -> bool:
	return false


## True while the car can neither take down nor be taken down (ghosted, in the air).
func untouchable() -> bool:
	return false


## Advice for computer drivers of a passive skill (DESIGN.md section 4B).
func ai_advice() -> String:
	return String(runner.defs.raw(id).get("ai", "")) if runner != null else ""


# --- Helpers -------------------------------------------------------------

func fx() -> Node:
	return runner.fx if runner != null else null


func others() -> Array:
	return CarApi.others(car)


func is_human(other_id: String, ctx: Dictionary) -> bool:
	var humans: Array = ctx.get("humans", ["player", "p1", "p2", "p3", "p4"])
	return other_id in humans


## Position of `other` in this car's flat frame: [along (ahead +), side (left +)].
func frame_of(other: Node3D) -> Vector2:
	var axes := CarApi.flat_axes(car)
	var off := other.global_position - car.global_position
	off.y = 0.0
	return Vector2(off.dot(axes[0]), -off.dot(axes[1]))


## Distance to the first wall from `from` toward `dir` (inf when clear within `reach`).
func wall_distance(from: Vector3, dir: Vector3, reach: float) -> float:
	var space := car.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * reach, 1, [car.get_rid()])
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return INF
	return from.distance_to(hit["position"])


func emit_mark(victim: String, on: bool) -> void:
	Events.bus().skill_mark.emit(my_id(), victim, on)
