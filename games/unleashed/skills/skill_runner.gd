extends Node
## A car's skills (DESIGN.md section 4B): attaches to one car as its child,
## loads its one or two skills, runs passives every physics step, handles the
## one Skill button, pays Charge through the car's public calls and sends the
## bus signals skill_used, skill_ready and skill_mark.
##
## One button: a car has at most one triggered skill (an Odyssey pair is one
## passive and one triggered skill), so the second skill never needs a press.
##
##   const SkillRunner := preload("res://games/unleashed/skills/skill_runner.gd")
##   var runner := SkillRunner.attach(car, ["echo_charge", "ion_lance"], {"ion_lance": 3}, "on")
##   car.skill_pressed = true  (or runner.press()) -> "ok" or why not ("cooldown", "no_charge", "unleashed", ...)
##   runner.state()                  -> "none", "off", "ready", "cooldown", "no_charge", "tell", "active", "locked"
##   runner.cooldown_fraction()      -> 0 (ready) to 1 (just used), for the closing ring
##   runner.should_use_now("pro", {"humans": ["p1"]})   (computer drivers, once per physics step)
##   runner.immune_to("pulse_ram"), runner.untouchable()  (gadgets and race rules)
##   runner.set_mode("off")          (fairness.gd: "on", "off", "capped")
##
## Skills reach the car only through skills/car_api.gd.

signal pressed_result(result: String)

const Defs := preload("res://games/unleashed/skills/skill_defs.gd")
const CarApi := preload("res://games/unleashed/skills/car_api.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const SkillFx := preload("res://games/unleashed/skills/skill_fx.gd")
const Fairness := preload("res://games/unleashed/skills/fairness.gd")

const BUS_SIGNALS := ["drift_started", "drift_ended", "unleash", "takedown", "contact", "gadget_hit", "slipstream"]

var car: RigidBody3D
var defs: RefCounted
## Skill ids on this car, the rank each was earned at, and the fairness mode.
var skill_ids: Array = []
var earned_ranks := {}
var mode := "on"
## Behaviours by skill id (kinds/<id>.gd), and the one with the button.
var kinds := {}
var trigger_kind: RefCounted = null
var cooldown_left := 0.0
var tell_left := 0.0
## Why the last press did or did not fire.
var last_result := ""
var fx: Node3D
## Seeded per car so computer drivers never use the global random generator.
var rng := RandomNumberGenerator.new()
## Problems found loading skills ("" when fine).
var load_problem := ""

var _bus: Object = null
var _handlers := {}
var _ai_age := 0.0
var _ai_roll := false
var _ai_seen := false


## Makes a runner as the car's child. ids empty: read from the car's `skills`
## field (S2) when it has one.
static func attach(p_car: RigidBody3D, ids: Array = [], ranks: Dictionary = {}, p_mode: String = "on") -> Node:
	var r: Node = (load("res://games/unleashed/skills/skill_runner.gd") as Script).new()
	r.name = "Skills"
	r.setup(p_car, ids, ranks, p_mode)
	p_car.add_child(r)
	return r


func setup(p_car: RigidBody3D, ids: Array = [], ranks: Dictionary = {}, p_mode: String = "on") -> void:
	car = p_car
	defs = Defs.shared()
	if ids.is_empty() and "skills" in car and car.get("skills") is Array:
		ids = car.get("skills")
	skill_ids = ids.duplicate()
	earned_ranks = ranks.duplicate()
	mode = p_mode if p_mode in Fairness.MODES else "on"
	rng.seed = hash(CarApi.car_id(car)) ^ 0x5eed
	load_problem = defs.set_problem(skill_ids) if defs.ok else defs.error
	var missing := CarApi.missing_calls(car)
	if not missing.is_empty():
		push_warning("skills: the car lacks %s; those parts of its skills do nothing" % str(missing))


func _exit_tree() -> void:
	_detach_all()
	if fx != null and is_instance_valid(fx):
		fx.queue_free()
	_disconnect_bus()


func _ready() -> void:
	fx = SkillFx.new()
	fx.setup(car)
	car.add_child.call_deferred(fx)
	_build_kinds()
	if mode != "off":
		_attach_all()


func _build_kinds() -> void:
	kinds.clear()
	trigger_kind = null
	if not load_problem.is_empty():
		push_warning("skills: " + load_problem)
		return
	for id: String in skill_ids:
		var script: Script = defs.kind_script(id)
		if script == null:
			continue
		var k: RefCounted = script.new()
		k.setup(self, car, defs.resolve(id, rank_of(id)))
		kinds[id] = k
		if k.is_triggered():
			trigger_kind = k


## The rank a skill runs at now (fairness may cap it).
func rank_of(id: String) -> int:
	return Fairness.rank_under(mode, int(earned_ranks.get(id, 1)))


func kind(id: String) -> RefCounted:
	return kinds.get(id)


func triggered_id() -> String:
	return trigger_kind.id if trigger_kind != null else ""


func passive_ids() -> Array:
	var out: Array = []
	for id: String in kinds:
		if not kinds[id].is_triggered():
			out.append(id)
	return out


## Switches skills on, off or capped (fairness.gd). Off gives every rule back at once.
func set_mode(p_mode: String) -> void:
	if not (p_mode in Fairness.MODES) or p_mode == mode:
		return
	_detach_all()
	mode = p_mode
	tell_left = 0.0
	for id: String in kinds:
		kinds[id].def = defs.resolve(id, rank_of(id))
	if mode != "off":
		_attach_all()


func set_rank(id: String, rank: int) -> void:
	earned_ranks[id] = rank
	if kinds.has(id):
		var on := mode != "off"
		if on:
			kinds[id].detach()
		kinds[id].def = defs.resolve(id, rank_of(id))
		if on:
			kinds[id].attach()


func _attach_all() -> void:
	for id: String in kinds:
		kinds[id].attach()


func _detach_all() -> void:
	for id: String in kinds:
		kinds[id].detach()


# --- The button ------------------------------------------------------------

## Tries the triggered skill now. Returns "ok" or why not: "off", "no_skill",
## "unleashed", "tell", "cooldown", "no_charge", or the skill's own reason.
func press() -> String:
	var r := _try()
	last_result = r
	pressed_result.emit(r)
	return r


func _try() -> String:
	if mode == "off":
		return "off"
	if trigger_kind == null:
		return "no_skill"
	if CarApi.locked(car):
		return "unleashed"
	if tell_left > 0.0:
		return "tell"
	if cooldown_left > 0.0:
		return "cooldown"
	if CarApi.charge(car) + CarApi.EPS < trigger_kind.num("cost"):
		return "no_charge"
	var reason: String = trigger_kind.blocked_reason()
	if not reason.is_empty():
		return reason
	if not CarApi.spend(car, trigger_kind.num("cost")):
		return "no_charge"
	cooldown_left = trigger_kind.num("cooldown")
	tell_left = defs.tell_time()
	_ai_reset()
	if fx != null:
		fx.tell()
	Events.bus().skill_used.emit(CarApi.car_id(car), trigger_kind.id)
	return "ok"


func state() -> String:
	if trigger_kind == null:
		return "none" if kinds.is_empty() or mode != "off" else "off"
	if mode == "off":
		return "off"
	if tell_left > 0.0:
		return "tell"
	if trigger_kind.active:
		return "active"
	if CarApi.locked(car):
		return "locked"
	if cooldown_left > 0.0:
		return "cooldown"
	if CarApi.charge(car) + CarApi.EPS < trigger_kind.num("cost"):
		return "no_charge"
	if not trigger_kind.blocked_reason().is_empty():
		return "blocked"
	return "ready"


## 0 when ready, 1 just after use: the closing ring.
func cooldown_fraction() -> float:
	if trigger_kind == null or trigger_kind.num("cooldown") <= 0.0:
		return 0.0
	return clampf(cooldown_left / trigger_kind.num("cooldown"), 0.0, 1.0)


func active_left() -> float:
	return trigger_kind.active_left() if trigger_kind != null else 0.0


# --- Every step -------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if car == null:
		return
	_connect_bus()
	# Cooldowns keep running through Unleash and recovery (DESIGN.md section 4).
	if cooldown_left > 0.0:
		cooldown_left = maxf(cooldown_left - delta, 0.0)
		if cooldown_left <= 0.0 and trigger_kind != null:
			Events.bus().skill_ready.emit(CarApi.car_id(car), trigger_kind.id)
	# The Skill action (key Q, the touch button) reaches the car as skill_pressed.
	if CarApi.take_skill_pressed(car):
		press()
	if mode == "off":
		return
	if tell_left > 0.0:
		tell_left -= delta
		if tell_left <= 0.0001:
			tell_left = 0.0
			# Unleash started during the tell: the locked skill does not act (the cell is spent).
			if trigger_kind != null and not CarApi.locked(car):
				trigger_kind.activate()
	for id: String in kinds:
		kinds[id].physics(delta)
	_save_state()


## Cooldown and tell kept in the car's skill_state (saved by its snapshot()).
func _save_state() -> void:
	if not ("skill_state" in car):
		return
	var st: Dictionary = car.get("skill_state")
	st["cooldown_left"] = cooldown_left
	st["tell_left"] = tell_left
	st["mode"] = mode


## Picks up a cooldown and tell from the car's skill_state (a restored snapshot).
func load_state() -> void:
	if not ("skill_state" in car):
		return
	var st: Dictionary = car.get("skill_state")
	cooldown_left = float(st.get("cooldown_left", cooldown_left))
	tell_left = float(st.get("tell_left", tell_left))


# --- Bus ---------------------------------------------------------------------

func _connect_bus() -> void:
	var bus := Events.bus()
	if bus == _bus:
		return
	_disconnect_bus()
	_bus = bus
	for sig: String in BUS_SIGNALS:
		var h := _handler(sig)
		_handlers[sig] = h
		bus.connect(sig, h)


func _handler(sig: String) -> Callable:
	return func(a: Variant = null, b: Variant = null, c: Variant = null, d: Variant = null) -> void:
		if mode == "off":
			return
		var args := [a, b, c, d]
		for id: String in kinds:
			kinds[id].on_event(sig, args)


func _disconnect_bus() -> void:
	if _bus != null and is_instance_valid(_bus):
		for sig: String in _handlers:
			if _bus.is_connected(sig, _handlers[sig]):
				_bus.disconnect(sig, _handlers[sig])
	_handlers.clear()
	_bus = null


# --- Other slices ------------------------------------------------------------

## Gadgets (S6) ask before hitting: true when a skill makes the car ignore this
## kind now ("pulse_ram", "tow_line", "cold_patch", "magnet_mine", "static_net",
## "magnet_mine_stuck", "ion_lance").
func immune_to(gadget_kind: String) -> bool:
	if mode == "off":
		return false
	for id: String in kinds:
		if kinds[id].immune_to(gadget_kind):
			return true
	return false


## Race rules (S3) ask before a takedown either way: true while ghosted by
## Phase Step or in the air on Updraft.
func untouchable() -> bool:
	if mode == "off":
		return false
	for id: String in kinds:
		if kinds[id].untouchable():
			return true
	return false


## For computer drivers (S4): call once per physics step; true means press now.
## Rookie: 50% of chances, 1 s late, never a Contact skill at a human. Pro: 80%,
## 0.4 s. Legend: every good chance, 0.2 s, and holds a non-escape skill when
## the third cell (Unleash) is close. One roll per chance; the rng is per car.
## ctx: see kinds/base.gd chance().
func should_use_now(difficulty: String, ctx: Dictionary = {}) -> bool:
	if trigger_kind == null or state() != "ready":
		_ai_reset()
		return false
	var d: Dictionary = defs.difficulty(difficulty)
	var c: Dictionary = trigger_kind.chance(ctx)
	var ok := bool(c.get("ok", false))
	if ok and trigger_kind.family() == "contact" and bool(c.get("at_player", false)) and not bool(d.get("contact_at_player", true)):
		ok = false
	if ok and bool(d.get("plan_unleash", false)) and not bool(c.get("essential", false)):
		var cells := CarApi.charge(car)
		if cells >= 2.0 and cells < 3.0 - CarApi.EPS:
			ok = false
	if not ok:
		_ai_reset()
		return false
	var step := get_physics_process_delta_time()
	if not _ai_seen:
		_ai_seen = true
		_ai_age = 0.0
		_ai_roll = rng.randf() < float(d.get("chance", 1.0))
	else:
		_ai_age += step
	return _ai_roll and _ai_age >= float(d.get("delay", 0.0)) - 0.0001


func _ai_reset() -> void:
	_ai_seen = false
	_ai_age = 0.0
	_ai_roll = false


## What a computer driver should do with each passive (section 4B), by skill id.
func ai_advice() -> Dictionary:
	var out := {}
	for id: String in kinds:
		out[id] = kinds[id].ai_advice()
	return out


## Real contract calls the car has, and which the adapter stands in for.
func contract_report() -> Dictionary:
	return CarApi.real_calls(car)
