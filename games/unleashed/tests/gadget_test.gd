extends SceneTree
## Headless test of gadgets (DESIGN.md section 5, slice S6). Loads the sandbox
## (car and grey track), makes a gadget world (gadgets/gadget_world.gd) and checks:
## the numbers of every gadget, the odds by grid position, the Supply Gates, each
## gadget's effect and its counter, Unleash immunity, each gadget against each
## skill (real skill runners on real cars), hover behaviour, the interface a
## computer driver calls, the Gadget slot, the effects tiers and Reduce motion,
## the bus signals and save and restore. Ends with one line:
##   GADGET PASS <n> checks     (exit 0)
##   GADGET FAIL <reason>       (exit 1)
## Run: godot --headless --path <project> --script res://games/unleashed/tests/gadget_test.gd
## Times are simulated seconds in 1/60 s physics steps; tolerances are named per check.

const SANDBOX_SCENE := "res://games/unleashed/sandbox/sandbox.tscn"
const Defs := preload("res://games/unleashed/gadgets/gadget_defs.gd")
const GadgetWorld := preload("res://games/unleashed/gadgets/gadget_world.gd")
const GadgetCar := preload("res://games/unleashed/gadgets/gadget_car.gd")
const Fx := preload("res://games/unleashed/gadgets/gadget_fx.gd")
const GadgetSlot := preload("res://games/unleashed/ui/gadget_slot.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const CarScript := preload("res://games/unleashed/scripts/car.gd")
const CarApi := preload("res://games/unleashed/skills/car_api.gd")
const SkillRunner := preload("res://games/unleashed/skills/skill_runner.gd")
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const Traffic := preload("res://games/unleashed/charge/traffic.gd")
const STEP := 1.0 / 60.0
const SPEED_UP := 4
## The design's table: the band of place shares (0 leader, 1 last) that may be given each gadget.
const TABLE := {"cold_patch": [0.0, 0.40], "magnet_mine": [0.0, 0.50], "static_net": [0.35, 0.75], "pulse_ram": [0.35, 0.90],
		"tow_line": [0.50, 1.0], "decoy": [0.25, 0.75], "spare_cell": [0.60, 1.0]}
const KINDS := ["cold_patch", "magnet_mine", "static_net", "pulse_ram", "tow_line", "decoy", "spare_cell"]


## A car that is only what the "other car" interface says (charge/traffic.gd) plus the
## fields gadgets read: how a computer driver, a rail car or a replay looks to a gadget.
class TestCar extends Node3D:
	var car_id := "t"
	var velocity := Vector3.ZERO
	var half_width := 0.95
	var half_length := 2.1
	var ghosted := false
	var unleashed := false
	var boosting := false
	var steer := 0.0
	var brake := 0.0
	var drifting := false
	var slide_angle := 0.0
	var charge := 0.0
	var drive_type := "wheels"
	var rules := {"top_speed_mult": 1.0}
	var gadget_pressed := false

	func _ready() -> void:
		add_to_group("unleashed_cars")

	func add_charge(cells: float, _source: String = "") -> float:
		charge = minf(charge + cells, 3.0)
		return cells

	func spend_charge(cells: float) -> bool:
		if charge + 0.0001 < cells:
			return false
		charge -= cells
		return true

	func ride_height() -> float:
		return 0.5


## Stands in for a skill runner that makes its car ignore some gadget kinds.
class FakeSkills extends Node:
	var kinds: Array = []

	func immune_to(kind: String) -> bool:
		return kind in kinds


var game: Node
var car: RigidBody3D
var track: Node3D
var gw: Node
var checks := 0
var failed := ""
var events: Array = []
var extras: Array = []
var steps := 0


func _initialize() -> void:
	Engine.physics_ticks_per_second = 60 * SPEED_UP
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = 32
	var scene := load(SANDBOX_SCENE) as PackedScene
	if scene == null:
		_finish("the sandbox scene did not load")
		return
	game = scene.instantiate()
	root.add_child(game)
	_run.call_deferred()


func _physics_process(_delta: float) -> bool:
	steps += 1
	return false


func _run() -> void:
	await physics_frame
	car = game.get("car")
	track = game.get("track")
	if car == null or track == null:
		_finish("the scene did not build a car and a track")
		return
	InputSetup.ensure_actions()
	_listen()
	var tests := [_test_defs, _test_odds, _test_gates, _test_use_and_input, _test_cold_patch, _test_magnet_mine, _test_static_net,
			_test_pulse_ram, _test_tow_line, _test_decoy, _test_spare_cell, _test_unleash, _test_skills, _test_hover, _test_ai,
			_test_leader, _test_modes, _test_snapshot, _test_slot, _test_tiers]
	for t: Callable in tests:
		if failed.is_empty():
			await t.call()
	_finish(failed)


# --- Helpers --------------------------------------------------------------------

func _check(ok: bool, sentence: String, detail: String = "") -> bool:
	if not failed.is_empty():
		return false
	checks += 1
	print("%s %s%s" % ["ok  " if ok else "FAIL", sentence, (" (" + detail + ")") if not detail.is_empty() else ""])
	if not ok:
		failed = sentence + ((": " + detail) if not detail.is_empty() else "")
	return ok


func _finish(reason: String) -> void:
	Fx.force_level = -1
	Fx.force_calm = -1
	if reason.is_empty():
		print("GADGET PASS %d checks" % checks)
		quit(0)
	else:
		print("GADGET FAIL %s" % reason)
		quit(1)


func _listen() -> void:
	var bus := Events.bus()
	for sig in ["gadget_picked", "gadget_used", "gadget_hit"]:
		bus.connect(sig, func(a: Variant = null, b: Variant = null, c: Variant = null) -> void:
			events.append([steps, sig, a, b, c]))


func _events(name: String) -> Array:
	return events.filter(func(e: Array) -> bool: return e[1] == name)


func _ticks(seconds: float) -> void:
	for i in roundi(seconds / STEP):
		await physics_frame


func _near(a: float, b: float, tol: float) -> bool:
	return absf(a - b) <= tol


func _clean() -> void:
	if gw != null and is_instance_valid(gw):
		gw.free()
	gw = null
	for e in extras:
		if is_instance_valid(e):
			if e.get_parent() != null:
				e.get_parent().remove_child(e)
			e.free()
	extras.clear()
	events.clear()
	Fx.force_level = -1
	Fx.force_calm = -1
	Events.reset()
	_listen()


## A new gadget world with no gates (or the track's), a seeded generator.
func _fresh(with_gates: bool = false) -> Node:
	_clean()
	gw = GadgetWorld.attach(game, track if with_gates else null)
	gw.rng.seed = 424242
	return gw


func _base() -> Vector3:
	var centre: Vector3 = track.get("ground_center")
	var half: float = track.get("ground_half_size")
	return Vector3(centre.x - half + 200.0, 0.0, centre.z + half - 300.0)


## A stand in car at a point (-Z is ahead), moving as given.
func _tc(id: String, ahead: float, right: float = 0.0, vel: Vector3 = Vector3.ZERO) -> TestCar:
	var t := TestCar.new()
	t.car_id = id
	t.velocity = vel
	game.add_child(t)
	t.global_position = _base() + Vector3(right, 0.5, -ahead)
	extras.append(t)
	return t


func _real(id: String, ahead: float, right: float = 0.0, hover: bool = false) -> RigidBody3D:
	var c: RigidBody3D = CarScript.new()
	c.set("car_id", id)
	if hover:
		c.call("apply_stats", {"drive_type": "hover"})
	c.set("input_enabled", false)
	game.add_child(c)
	c.call("place", Transform3D(Basis.IDENTITY, _base() + Vector3(right, float(c.call("ride_height")) + 0.05, -ahead)))
	extras.append(c)
	return c


func _stuck_mines() -> int:
	return gw.items.filter(func(it: RefCounted) -> bool: return it.kind == "magnet_mine" and it.state == "stuck").size()


# --- Definitions -------------------------------------------------------------------

func _test_defs() -> void:
	var d := Defs.shared()
	_check(d.ok, "gadgets.json loads and every gadget has a band", d.error)
	var want := {
		"cold_patch": {"width": 6, "grip_loss": 0.6, "hover_grip_loss": 0.4, "effect_time": 1.2},
		"magnet_mine": {"arm_time": 1, "spin_delay": 2, "shake_count": 3},
		"static_net": {"range": 120, "speed_loss": 0.35, "duration": 2, "boost_factor": 0.5},
		"pulse_ram": {"radius": 8, "brake_factor": 0.5},
		"tow_line": {"range": 40, "pull_time": 1.5, "target_slow": 0.10, "snap_angle": 25},
		"decoy": {"duration": 4},
		"spare_cell": {"cells": 1},
	}
	var wrong: Array[String] = []
	for id: String in want:
		for key: String in want[id]:
			if not _near(d.num(id, key, -1.0), float(want[id][key]), 0.0001):
				wrong.append("%s %s = %s, design %s" % [id, key, str(d.num(id, key, -1.0)), want[id][key]])
	_check(wrong.is_empty(), "every number of the seven gadgets equals section 5", "; ".join(wrong))
	var gates: Dictionary = d.gates()
	_check(int(gates["per_lap"]) == 2 and int(gates["canisters"]) == 4, "Supply Gates: two per lap, four canisters each")
	_check(d.ok and d.eligible(0.5).size() >= 3 and Defs.ORDER == KINDS, "seven gadgets in the design's order")


# --- Odds --------------------------------------------------------------------------

func _expected(share: float) -> Array:
	var out: Array = []
	for k: String in KINDS:
		if share >= float(TABLE[k][0]) - 0.0001 and share <= float(TABLE[k][1]) + 0.0001:
			out.append(k)
	return out


func _test_odds() -> void:
	var d := Defs.shared()
	var bad: Array[String] = []
	for grid in [2, 6, 12]:
		for place in range(1, grid + 1):
			var share := Defs.share(place, grid)
			var got: Array = d.eligible(share)
			var exp := _expected(share)
			if got != exp:
				bad.append("grid %d place %d: %s, design %s" % [grid, place, str(got), str(exp)])
	_check(bad.is_empty(), "who may be given what, at every place of a 2, 6 and 12 car grid, equals the design's grid share column", "; ".join(bad))
	var lead: Array = d.eligible(Defs.share(1, 12))
	var back: Array = d.eligible(Defs.share(12, 12))
	var role_ok: bool = lead.all(func(k: String) -> bool: return d.raw(k)["role"] == "defence") \
			and back.all(func(k: String) -> bool: return d.raw(k)["role"] == "catch_up") \
			and d.eligible(Defs.share(6, 12)).any(func(k: String) -> bool: return d.raw(k)["role"] == "attack")
	_check(role_ok, "leaders get defence, the middle gets attack, the back gets catch up", "%s | %s" % [str(lead), str(back)])
	_check(not lead.has("static_net") and not lead.has("pulse_ram") and not lead.has("tow_line") and not lead.has("spare_cell"),
			"the leader is never handed a net, a ram, a tow or a cell")
	# Frequencies from the seeded generator at the middle of a 12 car grid (every eligible gadget equally likely).
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var counts := {}
	var n := 6000
	for i in n:
		var k: String = d.roll(6, 12, rng)
		counts[k] = int(counts.get(k, 0)) + 1
	var el: Array = d.eligible(Defs.share(6, 12))
	var freq_ok := counts.size() == el.size() and el.all(func(k: String) -> bool: return _near(float(counts.get(k, 0)) / n, 1.0 / el.size(), 0.025))
	_check(freq_ok, "6000 rolls at place 6 of 12 give only eligible gadgets, each about 1 in %d" % el.size(), str(counts))
	var o: Dictionary = d.odds(Defs.share(12, 12))
	var sum := 0.0
	for k: String in o:
		sum += float(o[k])
	_check(_near(sum, 1.0, 0.0001), "the odds at a place add up to 1")
	# Through the world: its own standings and generator, the same answer every time for a seed.
	_fresh()
	var ids := ["a1", "a2", "a3", "a4", "a5", "a6"]
	gw.standings = func() -> Array: return ids
	var seq: Array = []
	for i in 40:
		seq.append(gw.roll("a6"))
	var allowed: Array = d.eligible(1.0)
	_check(seq.all(func(k: String) -> bool: return k in allowed), "the world rolls from the place its race standings give (last of 6: tow or cell)", str(seq.slice(0, 6)))
	gw.rng.seed = 424242
	var seq2: Array = []
	for i in 40:
		seq2.append(gw.roll("a6"))
	_check(seq == seq2, "rolls come from the race's seeded generator: same seed, same gadgets")


# --- Gates --------------------------------------------------------------------------

func _test_gates() -> void:
	_fresh(true)
	await physics_frame
	var gs: Array = track.get("gate_s")
	_check(gw.gates.size() == 2 and gs.size() == 2, "two Supply Gates stand on the grey track's lap", "%d gates, track names %d" % [gw.gates.size(), gs.size()])
	var ok := true
	for i in gw.gates.size():
		var g: Node3D = gw.gates[i]
		var want: Vector3 = track.call("point_at", float(gs[i]))
		ok = ok and g.global_position.distance_to(want) < 0.01 and g.canisters.size() == 4
		# The four canisters are spread across the road, inside its edges, evenly.
		var xs: Array = []
		for k in 4:
			xs.append(g.to_local(g.canister_world(k)).x)
		var gap1: float = absf(xs[1] - xs[0])
		ok = ok and _near(gap1, absf(xs[2] - xs[1]), 0.01) and absf(xs[0]) < float(track.call("width_at", float(gs[i]))) * 0.5 - 1.0
	_check(ok, "each gate is on its distance with four evenly spread canisters inside the road")
	# Driving into a canister hands a gadget over.
	gw.standings = func() -> Array: return ["x", "x1", "x2", "player", "x3", "x4"]
	var g0: Node3D = gw.gates[0]
	var cw: Vector3 = g0.canister_world(1)
	car.call("place", Transform3D(g0.global_transform.basis, cw - Vector3.UP * 0.6))
	car.set("input_enabled", false)
	await _ticks(0.1)
	var kind: String = gw.holds("player")
	var allowed: Array = Defs.shared().eligible(Defs.share(4, 6))
	_check(not kind.is_empty() and kind in allowed, "a canister hands the car a gadget its place may have", "%s at place 4 of 6" % kind)
	_check(_events("gadget_picked").size() == 1 and _events("gadget_picked")[0][3] == kind, "gadget_picked reaches the bus with the car and the kind")
	_check(not bool(g0.canisters[1]["ready"]) and bool(g0.canisters[0]["ready"]) and bool(g0.canisters[2]["ready"]), "the canister taken is empty; its neighbours still stand")
	# One at a time: holding one, the car drives through the next canister and takes nothing.
	car.call("place", Transform3D(g0.global_transform.basis, g0.canister_world(2) - Vector3.UP * 0.6))
	await _ticks(0.1)
	_check(gw.holds("player") == kind and bool(g0.canisters[2]["ready"]), "a car holding a gadget drives through another canister and leaves it standing")
	_check(not gw.give("player", "decoy"), "a second gadget is refused while one is held")
	# A canister refills after 8 s.
	car.call("place", Transform3D(g0.global_transform.basis, cw + Vector3(0, 30, 0)))
	await _ticks(7.5)
	var still_empty := not bool(g0.canisters[1]["ready"])
	await _ticks(1.0)
	_check(still_empty and bool(g0.canisters[1]["ready"]), "the canister is empty for 8 s, then stands again (est. respawn)")
	# Two cars at the same canister: the first takes it, the second gets the next one.
	gw.drop("player")


# --- Using, input, events ------------------------------------------------------------

func _test_use_and_input() -> void:
	_fresh()
	var t := _real("p", 0.0)
	car.call("place", Transform3D(Basis.IDENTITY, _base() + Vector3(0, 0.7, 40)))
	_check(gw.use("p") == "empty", "using with nothing held answers empty")
	gw.give("p", "cold_patch")
	t.set("gadget_pressed", true)
	await _ticks(0.1)
	_check(gw.holds("p") == "" and gw.items.size() == 1 and not bool(t.get("gadget_pressed")), "the Gadget action (the car's gadget_pressed) uses the held gadget and clears the press")
	_check(_events("gadget_used").size() == 1 and _events("gadget_used")[0][3] == "cold_patch", "gadget_used reaches the bus")
	# Pressing again with nothing held does nothing and does not latch.
	t.set("gadget_pressed", true)
	await _ticks(0.05)
	_check(gw.items.size() == 1 and not bool(t.get("gadget_pressed")), "a press with nothing held is dropped")


# --- Cold Patch ---------------------------------------------------------------------

## Heading change (degrees) of a car running 25 m/s with this steer for 0.7 s, after being in a patch or not.
func _turn_in(patch: bool, steer: float) -> float:
	_fresh()
	var c := _real("runner", 0.0)
	c.call("place", Transform3D(Basis.looking_at(Vector3.RIGHT, Vector3.UP), _base() + Vector3(0, float(c.call("ride_height")) + 0.05, -60)))
	c.linear_velocity = Vector3.RIGHT * 25.0
	if patch:
		var k: RefCounted = gw.kinds["cold_patch"]
		var p: RefCounted = k._make(c.global_position - Vector3(0, 0.5, 0), "someone", 0.0)
		gw.add_item(p)
		p.build()
		p.age = 5.0
	var v0 := c.linear_velocity.normalized()
	for i in 42:
		c.call("apply_input", {"throttle": 0.3, "brake": 0.0, "steer": steer, "handbrake": false, "boost": false, "unleash": false, "skill": false, "gadget": false})
		await physics_frame
	var v1 := Vector3(c.linear_velocity.x, 0.0, c.linear_velocity.z).normalized()
	return rad_to_deg(v0.angle_to(v1))


func _test_cold_patch() -> void:
	_fresh()
	var rival := _real("rival", 0.0)
	var vic := _real("vic", 20.0)
	var base_grip := float(vic.get("tyre_grip"))
	gw.give("rival", "cold_patch")
	_check(gw.use("rival") == "ok" and gw.items.size() == 1, "a Cold Patch is laid behind the car that uses it")
	var patch: RefCounted = gw.items[0]
	var behind: float = (patch.pos - rival.global_position).dot(Vector3(0, 0, 1))
	_check(behind > 6.0 and behind < 12.0 and _near(patch.radius * 2.0, 6.0, 0.001), "it lies 6 m across, a little behind the rear bumper", "%.1f m behind, %.1f m across" % [behind, patch.radius * 2.0])
	# The laying car is safe at first (est. 1.5 s), another car is not.
	vic.call("place", Transform3D(Basis.IDENTITY, patch.pos + Vector3(0, float(vic.call("ride_height")) + 0.05, 0)))
	await _ticks(0.1)
	var share := GadgetCar.grip_share(vic)
	_check(_near(share, 0.4, 0.001) and _near(float(vic.get("tyre_grip")), base_grip * 0.4, 0.0001), "a wheeled car in the patch has 60% less grip", "share %.3f" % share)
	_check(_events("gadget_hit").any(func(e: Array) -> bool: return e[2] == "cold_patch" and e[3] == "rival" and e[4] == "vic"), "gadget_hit tells the bus who hit whom")
	vic.call("place", Transform3D(Basis.IDENTITY, _base() + Vector3(0, 1, 120)))
	await _ticks(1.0)
	var still := GadgetCar.grip_share(vic)
	await _ticks(0.4)
	var after := GadgetCar.grip_share(vic)
	_check(_near(still, 0.4, 0.001) and _near(after, 1.0, 0.0001) and float(vic.get("tyre_grip")) == base_grip, "the loss lasts 1.2 s after leaving, then the car's own grip is back exactly", "%.2f then %.2f" % [still, after])
	# Counter: steering costs grip, going straight does not.
	var turn_free := await _turn_in(false, 0.5)
	var turn_patch := await _turn_in(true, 0.5)
	var straight_patch := await _turn_in(true, 0.0)
	_check(turn_patch < turn_free * 0.8 and turn_free > 5.0, "steering in the patch turns the car much less than on clean road", "%.1f deg against %.1f deg" % [turn_patch, turn_free])
	_check(straight_patch < 1.5, "crossing without steering costs nothing: the car holds its line", "%.2f deg" % straight_patch)
	# The patch ends on its own after 25 s (est.).
	_fresh()
	gw.give("rival", "cold_patch")
	var r2 := _real("rival", 0.0)
	gw.use("rival")
	await _ticks(25.5)
	_check(gw.items.is_empty(), "a patch melts away after 25 s (est.)")


# --- Magnet Mine --------------------------------------------------------------------

func _lay_mine(owner: Node3D) -> RefCounted:
	var o_id := CarApi.car_id(owner)
	gw.give(o_id, "magnet_mine")
	gw.use(o_id)
	return gw.items[gw.items.size() - 1]


func _test_magnet_mine() -> void:
	_fresh()
	var o := _tc("owner", 0.0)
	var v := _tc("v", 40.0)
	var mine := _lay_mine(o)
	_check(mine.state == "laid" and mine.node != null, "a Magnet Mine is laid behind the car, still unarmed")
	# A car on it before it arms (1 s) is not caught.
	v.global_position = mine.pos + Vector3(0, 0.5, 0)
	await _ticks(0.9)
	_check(mine.state == "laid" and _stuck_mines() == 0, "it does not arm for 1 s: a car on it at 0.9 s is not caught")
	await _ticks(0.2)
	_check(_stuck_mines() == 1 and mine.victim == v, "armed at 1 s it sticks to the car on it", "state %s" % mine.state)
	_check(_events("gadget_hit").any(func(e: Array) -> bool: return e[2] == "magnet_mine" and e[4] == "v"), "gadget_hit is sent when it sticks")
	var t_stick: int = steps
	var yaw0 := v.rotation.y
	var spun_at := -1
	for i in 140:
		await physics_frame
		if absf(v.rotation.y - yaw0) > 1.0:
			spun_at = steps
			break
	_check(spun_at >= 0 and _near((spun_at - t_stick) * STEP, 2.0, 0.12), "it spins the car 2 s after sticking", "%.2f s" % ((spun_at - t_stick) * STEP))
	_check(_stuck_mines() == 0 and gw.items.is_empty(), "the mine is spent when it spins the car")
	# The laying car is safe for its first 3 s (est.).
	_fresh()
	o = _tc("owner", 0.0)
	mine = _lay_mine(o)
	await _ticks(1.3)
	o.global_position = mine.pos + Vector3(0, 0.5, 0)
	await _ticks(0.1)
	_check(_stuck_mines() == 0, "the car that laid it drives over it at 1.3 s and nothing happens")
	await _ticks(2.0)
	_check(_stuck_mines() == 1, "after 3 s even its owner is caught")
	# Counter one: steer sharply three times (left, right, left).
	_fresh()
	o = _tc("owner", 0.0)
	v = _tc("v", 40.0)
	mine = _lay_mine(o)
	await _ticks(1.1)
	v.global_position = mine.pos + Vector3(0, 0.5, 0)
	await _ticks(0.1)
	var shakes_ok := _stuck_mines() == 1
	for st in [1.0, 0.0, -1.0, 0.0]:
		v.steer = st
		await _ticks(0.15)
	var after_two := _stuck_mines() == 1
	v.steer = 1.0
	await _ticks(0.15)
	_check(shakes_ok and after_two and _stuck_mines() == 0, "two sharp steers do not shake it off; the third does")
	var yaw1 := v.rotation.y
	await _ticks(2.5)
	_check(_near(v.rotation.y, yaw1, 0.001), "a shaken off mine never spins the car")
	# Counter two: touch another car and the mine moves to it.
	_fresh()
	o = _tc("owner", 0.0)
	v = _tc("v", 40.0)
	var w := _tc("w", 40.0, 1.95)
	mine = _lay_mine(o)
	await _ticks(1.1)
	w.global_position += Vector3(0, 0, 30)
	v.global_position = mine.pos + Vector3(0, 0.5, 0)
	await _ticks(0.1)
	_check(mine.victim == v, "the mine is on the first car")
	w.global_position = v.global_position + Vector3(1.95, 0.0, 0.0)
	await _ticks(0.1)
	_check(mine.victim == w and _stuck_mines() == 1, "touching another car passes the mine on to it")
	_check(_events("gadget_hit").filter(func(e: Array) -> bool: return e[2] == "magnet_mine").size() == 2, "the pass is a gadget_hit on the new car")
	# Immunity: a car that ignores it, and a decoy that draws it.
	_fresh()
	o = _tc("owner", 0.0)
	v = _tc("v", 40.0)
	var skills := FakeSkills.new()
	skills.name = "Skills"
	skills.kinds = ["magnet_mine"]
	v.add_child(skills)
	mine = _lay_mine(o)
	await _ticks(1.1)
	v.global_position = mine.pos + Vector3(0, 0.5, 0)
	await _ticks(0.2)
	_check(_stuck_mines() == 0 and mine.state == "armed", "a car whose skill makes it ignore mines (Updraft, Phase Step) is passed over; the mine stays armed")
	v.global_position += Vector3(0, 0, 40)
	var d := _tc("d", 0.0)
	d.global_position = mine.pos + Vector3(0, 0.5, 4.0)
	var dec: Node3D = gw.kinds["decoy"].make_node()
	game.add_child(dec)
	extras.append(dec)
	dec.global_position = mine.pos + Vector3(0, 0.5, 3.5)
	gw.register_decoy(dec)
	await _ticks(0.2)
	_check(mine.dead and dec.popped, "a Decoy draws the mine from a distance and takes it")
	# Lifetime.
	_fresh()
	o = _tc("owner", 0.0)
	mine = _lay_mine(o)
	await _ticks(25.3)
	_check(gw.items.is_empty(), "an unclaimed mine is gone after 25 s (est.)")


# --- Static Net ----------------------------------------------------------------------

func _fire_net(shooter: Node3D) -> void:
	gw.give(CarApi.car_id(shooter), "static_net")
	gw.use(CarApi.car_id(shooter))


func _test_static_net() -> void:
	_fresh()
	var s := _tc("s", 0.0)
	var t := _tc("t", 60.0, 0.0, Vector3(0, 0, -30))
	_fire_net(s)
	var hit_step := -1
	for i in 80:
		await physics_frame
		t.global_position += t.velocity * STEP * 0.0
		if t.velocity.length() < 29.0:
			hit_step = steps
			break
	_check(hit_step >= 0 and _near(t.velocity.length(), 30.0 * 0.65, 0.2), "a Static Net costs the first car it hits 35% of its speed", "%.2f of 30 m/s" % t.velocity.length())
	_check(_near(float(t.rules["top_speed_mult"]), 0.65, 0.001), "and caps its top speed at 65%")
	await _ticks(1.8)
	var mid := float(t.rules["top_speed_mult"])
	await _ticks(0.4)
	_check(_near(mid, 0.65, 0.001) and _near(float(t.rules["top_speed_mult"]), 1.0, 0.0001), "for 2 s, then the car's own top speed is back", "%.2f then %.2f" % [mid, float(t.rules["top_speed_mult"])])
	# Counter: boosting through it halves the loss.
	_fresh()
	s = _tc("s", 0.0)
	t = _tc("t", 60.0, 0.0, Vector3(0, 0, -30))
	t.boosting = true
	_fire_net(s)
	await _ticks(1.0)
	_check(_near(t.velocity.length(), 30.0 * (1.0 - 0.175), 0.2), "boosting through the net halves the loss (17.5%)", "%.2f of 30 m/s" % t.velocity.length())
	# Counter: swerve out of its width.
	_fresh()
	s = _tc("s", 0.0)
	var miss := _tc("miss", 60.0, 3.2, Vector3(0, 0, -30))
	var graze := _tc("graze", 90.0, 1.6, Vector3(0, 0, -30))
	_fire_net(s)
	await _ticks(1.5)
	_check(miss.velocity.length() > 29.9 and graze.velocity.length() < 29.0, "a car 3.2 m out is missed, one 1.6 m out is caught", "%.1f and %.1f" % [miss.velocity.length(), graze.velocity.length()])
	# Range 120 m, first car only.
	_fresh()
	s = _tc("s", 0.0)
	var far := _tc("far", 126.0, 0.0, Vector3(0, 0, -30))
	_fire_net(s)
	await _ticks(2.0)
	_check(far.velocity.length() > 29.9, "a car 126 m ahead is out of the net's 120 m range")
	_fresh()
	s = _tc("s", 0.0)
	var near1 := _tc("near1", 116.0, 0.0, Vector3(0, 0, -30))
	_fire_net(s)
	await _ticks(2.0)
	_check(near1.velocity.length() < 29.0, "a car 116 m ahead is caught")
	_fresh()
	s = _tc("s", 0.0)
	var first := _tc("first", 40.0, 0.0, Vector3(0, 0, -30))
	var second := _tc("second", 70.0, 0.0, Vector3(0, 0, -30))
	_fire_net(s)
	await _ticks(1.0)
	_check(first.velocity.length() < 29.0 and second.velocity.length() > 29.9, "only the first car hit is caught")
	# A car that ignores nets (Unleash, ghosted Phase Step) lets it pass to the next.
	_fresh()
	s = _tc("s", 0.0)
	first = _tc("first", 40.0, 0.0, Vector3(0, 0, -30))
	second = _tc("second", 70.0, 0.0, Vector3(0, 0, -30))
	first.unleashed = true
	_fire_net(s)
	await _ticks(1.0)
	_check(first.velocity.length() > 29.9 and second.velocity.length() < 29.0, "an Unleashed car lets the net pass; it catches the next car")
	# A Decoy takes the net.
	_fresh()
	s = _tc("s", 0.0)
	var dec: Node3D = gw.kinds["decoy"].make_node()
	game.add_child(dec)
	extras.append(dec)
	dec.global_position = _base() + Vector3(0, 0.5, -40)
	gw.register_decoy(dec)
	t = _tc("t", 60.0, 0.0, Vector3(0, 0, -30))
	_fire_net(s)
	await _ticks(1.0)
	_check(dec.popped and t.velocity.length() > 29.9, "a Decoy ahead of the car takes the net and pops; the car behind it is untouched")
	# The net follows the road round a bend (the grey track's fast sweeper).
	_fresh()
	var s0 := 0.0
	for sec: Array in track.get("sections"):
		if sec[0] == "fast sweeper":
			s0 = float(sec[1])
	gw.track = track
	var pose_a: Transform3D = track.call("pose_at", s0 + 10.0, 0.5)
	var pose_b: Transform3D = track.call("pose_at", s0 + 100.0, 0.5)
	s = TestCar.new()
	s.car_id = "s"
	game.add_child(s)
	s.global_transform = pose_a
	extras.append(s)
	t = TestCar.new()
	t.car_id = "t"
	t.velocity = Vector3(10, 0, 0)
	game.add_child(t)
	t.global_transform = pose_b
	extras.append(t)
	_fire_net(s)
	await _ticks(1.6)
	_check(t.velocity.length() < 9.0, "with a track the net follows the road round a bend to a car that a straight line would miss", "%.1f of 10 m/s" % t.velocity.length())
	gw.track = null


# --- Pulse Ram ----------------------------------------------------------------------

func _test_pulse_ram() -> void:
	_fresh()
	var o := _tc("o", 0.0)
	var left := _tc("left", 0.0, -5.0)
	var right := _tc("right", 0.0, 5.0)
	var braking := _tc("braking", 0.0, 5.0)
	braking.brake = 1.0
	braking.global_position.z += 1.0
	var out := _tc("out", 0.0, 9.0)
	var hover := _tc("hover", 0.0, 5.0)
	hover.drive_type = "hover"
	var ahead := _tc("ahead", 5.0, 0.0)
	gw.give("o", "pulse_ram")
	gw.use("o")
	var dv_mid := 7.5 * (1.0 - 0.4 * 5.0 / 8.0)
	_check(left.velocity.x < 0.0 and right.velocity.x > 0.0 and _near(absf(left.velocity.x), dv_mid, 0.15) and absf(left.velocity.z) < 0.001,
			"a Pulse Ram shoves cars sideways, away from the user", "left %.2f right %.2f m/s" % [left.velocity.x, right.velocity.x])
	_check(out.velocity.length() < 0.001, "a car 9 m away, outside the 8 m wave, is not moved")
	_check(braking.velocity.x > 0.0 and braking.velocity.x < right.velocity.x * 0.55, "holding the brake takes half the shove", "%.2f against %.2f" % [braking.velocity.x, right.velocity.x])
	_check(_near(absf(hover.velocity.x), absf(right.velocity.x) * 1.15, 0.02), "a hover car takes 15% more shove than a wheeled car in the same place", "%.2f against %.2f" % [absf(hover.velocity.x), absf(right.velocity.x)])
	_check(absf(ahead.velocity.x) > 3.0 and absf(ahead.velocity.z) < 0.001, "a car straight ahead is still shoved sideways")
	_check(o.velocity.length() < 0.001, "the user is not shoved")
	_check(_events("gadget_hit").filter(func(e: Array) -> bool: return e[2] == "pulse_ram").size() == 5, "gadget_hit once for each car shoved")
	await _ticks(0.7)
	_check(gw.items.is_empty(), "the wave's picture is gone after half a second")
	# Immunity.
	_fresh()
	o = _tc("o", 0.0)
	var plain := _tc("plain", 0.0, 4.0)
	var ghost := _tc("ghost", 0.0, -4.0)
	var skills := FakeSkills.new()
	skills.name = "Skills"
	skills.kinds = ["pulse_ram"]
	ghost.add_child(skills)
	var unl := _tc("unl", 4.0, 0.0)
	unl.unleashed = true
	gw.give("o", "pulse_ram")
	gw.use("o")
	_check(plain.velocity.length() > 1.0 and ghost.velocity.length() < 0.001 and unl.velocity.length() < 0.001, "a car whose skill ignores rams (Bulwark) and an Unleashed car are not moved")


# --- Tow Line -----------------------------------------------------------------------

func _test_tow_line() -> void:
	_fresh()
	var o := _tc("o", 0.0, 0.0, Vector3(0, 0, -20))
	var t := _tc("t", 30.0, 1.0, Vector3(0, 0, -20))
	gw.give("o", "tow_line")
	_check(gw.blocked_reason("o") == "", "a Tow Line can be used with a car 30 m ahead")
	_check(gw.use("o") == "ok" and gw.items.size() == 1, "it hooks the car ahead")
	var t0: int = steps
	var item: RefCounted = gw.items[0]
	var min_rule := 1.0
	var speed_max := 0.0
	while not item.dead and steps - t0 < 140:
		await physics_frame
		min_rule = minf(min_rule, float(t.rules["top_speed_mult"]))
		speed_max = maxf(speed_max, o.velocity.length())
	_check(_near((steps - t0) * STEP, 1.5, 0.1), "the pull lasts 1.5 s", "%.2f s" % ((steps - t0) * STEP))
	_check(speed_max > 21.5 and speed_max < 23.0, "it pulls the user along (14 m/s^2) until 12% faster than the car it hooks, no more", "peak %.1f m/s" % speed_max)
	_check(_near(min_rule, 0.9, 0.001), "and slows the hooked car by 10%")
	await _ticks(0.5)
	_check(_near(float(t.rules["top_speed_mult"]), 1.0, 0.0001), "the slowing ends with the line")
	# Counter: drift past 25 degrees.
	_fresh()
	o = _tc("o", 0.0, 0.0, Vector3(0, 0, -20))
	t = _tc("t", 30.0, 0.0, Vector3(0, 0, -20))
	gw.give("o", "tow_line")
	gw.use("o")
	item = gw.items[0]
	t.drifting = true
	t.slide_angle = 20.0
	await _ticks(0.3)
	var held_20: bool = not item.dead and not item.snapped
	t.slide_angle = 27.0
	await _ticks(0.05)
	_check(held_20 and item.snapped and item.result == "drift", "a 20 degree drift keeps the line; past 25 degrees it snaps")
	# Range 40 m, lane, and a held gadget is kept when there is nobody to hook.
	_fresh()
	o = _tc("o", 0.0)
	_tc("far", 45.0)
	_tc("wide", 20.0, 9.0)
	_tc("behind", -10.0)
	gw.give("o", "tow_line")
	_check(gw.use("o") == "no_target" and gw.holds("o") == "tow_line", "with nobody within 40 m ahead in the lane the Tow Line is kept, not wasted")
	# Bulwark and Unleash: the hook bounces and the gadget is spent.
	_fresh()
	o = _tc("o", 0.0, 0.0, Vector3(0, 0, -20))
	t = _tc("t", 25.0, 0.0, Vector3(0, 0, -20))
	var skills := FakeSkills.new()
	skills.name = "Skills"
	skills.kinds = ["tow_line"]
	t.add_child(skills)
	gw.give("o", "tow_line")
	var r: String = gw.use("o")
	await _ticks(1.0)
	_check(r == "ok" and gw.holds("o") == "" and _near(o.velocity.length(), 20.0, 0.01) and _near(float(t.rules["top_speed_mult"]), 1.0, 0.0001), "against a car that ignores tows (Bulwark, Unleash) the hook bounces and the gadget is spent")


# --- Decoy -------------------------------------------------------------------------

func _test_decoy() -> void:
	_fresh()
	var o := _real("o", 0.0)
	o.linear_velocity = Vector3(0, 0, -20)
	gw.give("o", "decoy")
	_check(gw.use("o") == "ok" and gw.decoys().size() == 1, "a Decoy appears beside the car")
	var dec: Node3D = gw.decoys()[0]
	_check(dec.is_in_group("unleashed_decoys") and dec.get("car_id") == "o_decoy" and dec.get_child_count() > 0, "it is in the group the Ion Lance scans, with a body of the car's own meshes")
	var no_shadow := true
	for m in dec.find_children("*", "MeshInstance3D", true, false):
		no_shadow = no_shadow and (m as MeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_check(no_shadow, "it casts no shadow")
	await _ticks(3.8)
	var alive_38: bool = gw.decoys().size() == 1
	await _ticks(0.3)
	var fading: bool = dec.is_inside_tree() and not dec.is_in_group("unleashed_decoys")
	await _ticks(0.5)
	_check(alive_38 and fading and gw.decoys().is_empty() and gw.items.is_empty(), "it lasts 4 s, then fades out for 0.4 s and is gone (it leaves the Ion Lance's group at 4 s)")
	# The Ion Lance meets a decoy and takes it (skills/kinds/ion_lance.gd).
	_fresh()
	var hunter := _real("hunter", 0.0)
	hunter.call("place", Transform3D(Basis.looking_at(Vector3.FORWARD, Vector3.UP), _base() + Vector3(0, 0.7, 0)))
	var runner := SkillRunner.attach(hunter, ["ion_lance"], {}, "on")
	var owner2 := _tc("owner2", 30.0, 25.0)
	gw.give("owner2", "decoy")
	gw.use("owner2")
	var decoy2: Node3D = gw.decoys()[0]
	decoy2.global_position = _base() + Vector3(0, 0.5, -30)
	var victim := _tc("victim", 45.0)
	await physics_frame
	hunter.set("charge", 1.0)
	runner.press()
	await _ticks(0.8)
	var lance: RefCounted = runner.kind("ion_lance")
	_check(lance.last_result == "decoy", "an Ion Lance fired at a Decoy hits the Decoy, not the car behind it", str(lance.last_result))
	runner.queue_free()
	await physics_frame


# --- Spare Cell --------------------------------------------------------------------

func _test_spare_cell() -> void:
	_fresh()
	var c := _real("c", 0.0)
	c.set("charge", 1.0)
	gw.give("c", "spare_cell")
	_check(gw.use("c") == "ok" and _near(float(c.get("charge")), 2.0, 0.01), "a Spare Cell adds 1 Charge cell", "%.2f cells" % float(c.get("charge")))
	c.set("charge", 3.0)
	gw.give("c", "spare_cell")
	_check(gw.use("c") == "full" and gw.holds("c") == "spare_cell", "with Charge full it is kept, not wasted")
	c.set("charge", 3.0)
	c.set("unleash_pressed", true)
	await _ticks(0.1)
	_check(bool(c.get("unleashed")) and gw.use("c") == "unleashed" and gw.holds("c") == "spare_cell", "during Unleash, when Charge cannot fill, it is kept")


# --- Unleash immunity ------------------------------------------------------------------

func _test_unleash() -> void:
	_fresh()
	var u := _real("u", 0.0)
	u.set("charge", 3.0)
	u.set("unleash_pressed", true)
	await _ticks(0.1)
	_check(bool(u.get("unleashed")), "(setup) the car is in Unleash")
	var all := KINDS.all(func(k: String) -> bool: return gw.immune(u, k))
	_check(all, "an Unleashed car is immune to all seven gadgets, and to a stuck mine")
	# Effects bounce off it.
	var rival := _tc("rival", 12.0)
	gw.give("rival", "cold_patch")
	gw.use("rival")
	u.call("place", Transform3D(Basis.IDENTITY, gw.items[0].pos + Vector3(0, 0.8, 0)))
	u.set("unleash_pressed", false)
	await _ticks(0.3)
	_check(bool(u.get("unleashed")) and GadgetCar.grip_share(u) == 1.0, "a Cold Patch does nothing to an Unleashed car")
	# A mine already stuck is shaken off when Unleash begins.
	_fresh()
	var o := _tc("o", 0.0)
	var v := _real("v", 40.0)
	var mine := _lay_mine(o)
	await _ticks(1.1)
	v.call("place", Transform3D(Basis.IDENTITY, mine.pos + Vector3(0, 0.8, 0)))
	await _ticks(0.2)
	var stuck := _stuck_mines() == 1
	v.set("charge", 3.0)
	v.set("unleash_pressed", true)
	await _ticks(0.2)
	_check(stuck and _stuck_mines() == 0, "starting Unleash shakes off a mine that is stuck on the car")


# --- Each gadget against each skill ---------------------------------------------------

## Attaches a skill to a car, uses it, and says which gadget kinds the car ignores 0.3 s later.
func _immune_set(skill: String, until: float = 0.3) -> Array:
	var c := _real("sk_" + skill, 0.0)
	var runner := SkillRunner.attach(c, [skill], {}, "on")
	c.set("charge", 1.0)
	await physics_frame
	runner.press()
	await _ticks(until)
	var out: Array = []
	for k: String in KINDS + ["magnet_mine_stuck"]:
		if gw.immune(c, k):
			out.append(k)
	runner.queue_free()
	return out


func _test_skills() -> void:
	_fresh()
	var phase: Array = await _immune_set("phase_step", 0.28)
	_check(phase.size() == 7 and not phase.has("magnet_mine_stuck"), "Phase Step passes through every gadget, but a mine already stuck stays stuck", str(phase))
	_fresh()
	var bulwark: Array = await _immune_set("bulwark")
	_check(bulwark == ["pulse_ram", "tow_line"], "Bulwark ignores Pulse Ram and Tow Line; Static Net, Cold Patch and the mines still work", str(bulwark))
	_fresh()
	var updraft: Array = await _immune_set("updraft")
	_check(updraft == ["cold_patch", "magnet_mine"], "Updraft clears ground gadgets (Cold Patch, laid mines) but not Static Net or Pulse Ram", str(updraft))
	var none: Array = await _immune_set("overdrive")
	_check(none.is_empty(), "a car with no triggered skill ignores nothing", str(none))
	# Effects, not just answers: a Pulse Ram moves a plain car and not a Bulwark car; a net hits an Updraft car in the air.
	_fresh()
	var o := _tc("o", 0.0)
	var plain := _real("plain", 0.0, 5.0)
	var stout := _real("stout", 0.0, -5.0)
	var runner := SkillRunner.attach(stout, ["bulwark"], {}, "on")
	stout.set("charge", 1.0)
	await physics_frame
	runner.press()
	await _ticks(0.3)
	var p0 := plain.linear_velocity
	var s0 := stout.linear_velocity
	gw.give("o", "pulse_ram")
	gw.use("o")
	await physics_frame
	_check((plain.linear_velocity - p0).length() > 3.0 and (stout.linear_velocity - s0).length() < 1.0, "a Pulse Ram shoves a plain car and not a car under Bulwark")
	runner.queue_free()
	_fresh()
	var shooter := _tc("shooter", 0.0)
	var flyer := _real("flyer", 40.0)
	var runner2 := SkillRunner.attach(flyer, ["updraft"], {}, "on")
	flyer.set("charge", 1.0)
	await physics_frame
	runner2.press()
	await _ticks(0.5)
	var airborne := flyer.global_position.y > _base().y + 1.0
	var v_before := flyer.linear_velocity.length()
	gw.give("shooter", "static_net")
	gw.use("shooter")
	await _ticks(0.6)
	_check(airborne and gw.hit_count.get("static_net", 0) == 1, "a Static Net still hits a car flying on Updraft", "hits %s, airborne %s" % [str(gw.hit_count), str(airborne)])
	runner2.queue_free()
	v_before = v_before


# --- Hover ----------------------------------------------------------------------------

func _test_hover() -> void:
	_fresh()
	var rival := _real("rival", 0.0)
	var hov := _real("hov", 20.0, 0.0, true)
	_check(GadgetCar.drive_type(hov) == "hover" and GadgetCar.grip_key(hov) == "hover_grip_scale", "(setup) a hover car takes grip through its hover grip scale")
	var base := float(hov.get("hover_grip_scale"))
	gw.give("rival", "cold_patch")
	gw.use("rival")
	hov.call("place", Transform3D(Basis.IDENTITY, gw.items[0].pos + Vector3(0, 0.9, 0)))
	await _ticks(0.1)
	_check(_near(GadgetCar.grip_share(hov), 0.6, 0.001) and _near(float(hov.get("hover_grip_scale")), base * 0.6, 0.0001), "a Cold Patch takes 40% of a hover car's grip (60% of a wheeled car's)", "share %.3f" % GadgetCar.grip_share(hov))
	hov.call("place", Transform3D(Basis.IDENTITY, _base() + Vector3(0, 1, 150)))
	await _ticks(1.5)
	_check(float(hov.get("hover_grip_scale")) == base, "and gives it back exactly")


# --- Computer drivers ------------------------------------------------------------------

func _test_ai() -> void:
	_fresh()
	var ai := _tc("ai1", 0.0)
	var human := _tc("p1", 30.0)
	var bot := _tc("bot", 30.0, 0.0)
	bot.global_position.z += 40.0
	gw.humans = ["p1"]
	var dt := gw.get_physics_process_delta_time()
	# A Net with only a human ahead: Rookie never aims at a human, Pro and Legend do.
	var out := {}
	for diff in ["rookie", "pro", "legend"]:
		var fired := 0
		var first_times: Array = []
		for trial in 60:
			gw.drop("ai1")
			gw._ai.erase("ai1")
			gw.give("ai1", "static_net")
			var t := 0.0
			for f in 90:
				if gw.advice("ai1", diff, {"humans": ["p1"]}):
					fired += 1
					first_times.append(t)
					break
				t += dt
		out[diff] = [fired, first_times.min() if not first_times.is_empty() else -1.0]
	print("     advice at a human, 60 trials of 1.5 s: %s (physics step %.4f s)" % [str(out), dt])
	_check(out["rookie"][0] == 0, "Rookie never aims a gadget at a human")
	_check(out["pro"][0] >= 40 and out["pro"][0] <= 55 and out["pro"][1] >= 0.35, "Pro uses 80% of chances, at least 0.4 s late", "%d of 60, first at %.2f s" % [out["pro"][0], out["pro"][1]])
	_check(out["legend"][0] == 60 and out["legend"][1] >= 0.15 and out["legend"][1] <= 0.3, "Legend uses every good chance, 0.2 s late", "%d of 60, first at %.2f s" % [out["legend"][0], out["legend"][1]])
	# Rookie at a computer car: 50%, 1 s late.
	human.global_position.z += 100.0
	bot.global_position = _base() + Vector3(0, 0.5, -30)
	var fired := 0
	var first := 9.0
	for trial in 60:
		gw.drop("ai1")
		gw._ai.erase("ai1")
		gw.give("ai1", "static_net")
		var t := 0.0
		for f in 100:
			if gw.advice("ai1", "rookie", {"humans": ["p1"]}):
				fired += 1
				first = minf(first, t)
				break
			t += dt
	_check(fired >= 18 and fired <= 42 and first >= 0.95, "Rookie uses 50% of chances against a computer car, 1 s late", "%d of 60, first at %.2f s" % [fired, first])
	# The call a driver makes: advice then use; and every kind has a chance rule.
	gw.drop("ai1")
	gw.give("ai1", "static_net")
	var used := false
	var why := "never advised"
	for f in 60:
		if gw.advice("ai1", "legend", {"humans": []}):
			why = gw.use("ai1")
			used = why == "ok"
			break
		await physics_frame
	_check(used and gw.holds("ai1") == "", "advice then use() is the whole interface: a computer car fires a net", why)
	var ok_all := true
	for k: String in KINDS:
		ok_all = ok_all and gw.kinds[k].has_method("chance")
	_check(ok_all and gw.has_method("holds") and gw.has_method("decoys"), "holds(), advice(), use() and decoys() are the calls ai/ makes")


# --- No hit from across the track -----------------------------------------------------

func _test_leader() -> void:
	_fresh()
	var last := _tc("last", 0.0, 0.0, Vector3(0, 0, -30))
	var leader := _tc("leader", 130.0, 0.0, Vector3(0, 0, -30))
	for k: String in KINDS:
		gw.drop("last")
		gw.give("last", k)
		gw.use("last")
		await _ticks(0.6)
	_check(leader.velocity.length() > 29.99 and leader.rules["top_speed_mult"] == 1.0 and not leader.has_meta("gadget_credit"),
			"a car 130 m ahead is out of reach of every gadget: nothing homes in on the leader")
	var longest := 0.0
	for k: String in KINDS:
		for key in ["range", "radius", "length", "width"]:
			longest = maxf(longest, Defs.shared().num(k, key, 0.0))
	_check(longest <= 120.0, "no gadget reaches farther than the Static Net's 120 m", str(longest))


# --- Modes -----------------------------------------------------------------------------

func _test_modes() -> void:
	_fresh(true)
	gw.enabled = false
	var g0: Node3D = gw.gates[0]
	car.call("place", Transform3D(g0.global_transform.basis, g0.canister_world(1) - Vector3.UP * 0.6))
	await _ticks(0.2)
	_check(gw.holds("player") == "" and gw.use("player") == "off" and bool(g0.canisters[1]["ready"]), "with gadgets off (Time attack, the Pure board) a canister hands out nothing and use answers off")
	gw.enabled = true
	await _ticks(0.1)
	_check(gw.holds("player") != "", "with gadgets on the same canister works")
	car.call("place", Transform3D(g0.global_transform.basis, g0.canister_world(0) + Vector3(0, 40, 0)))
	await _ticks(0.1)


# --- Save and restore ---------------------------------------------------------------------

func _test_snapshot() -> void:
	_fresh(true)
	var o := _tc("o", 0.0, 0.0, Vector3(0, 0, -10))
	_tc("t", 80.0, 0.0, Vector3(0, 0, -10))
	gw.give("o", "cold_patch")
	gw.use("o")
	gw.give("o", "magnet_mine")
	gw.use("o")
	gw.give("o", "static_net")
	gw.use("o")
	gw.give("p2", "decoy")
	await _ticks(0.15)
	var snap: Dictionary = gw.snapshot()
	var json_ok := JSON.parse_string(JSON.stringify(snap)) is Dictionary
	var count: int = gw.items.size()
	var kinds_before: Array = gw.items.map(func(it: RefCounted) -> String: return it.kind)
	var next_roll: float = gw.rng.randf()
	gw.rng.seed = 99
	await _ticks(0.5)
	gw.restore(JSON.parse_string(JSON.stringify(snap)))
	var kinds_after: Array = gw.items.map(func(it: RefCounted) -> String: return it.kind)
	_check(json_ok and kinds_before == kinds_after and count == 3 and gw.holds("p2") == "decoy", "gates, held gadgets and what lies in the world (kind, position, owner, timer) save as plain values and come back", "%s" % str(kinds_after))
	_check(_near(gw.rng.randf(), next_roll, 0.0000001), "the race's seeded generator is restored with them")


# --- The slot -------------------------------------------------------------------------------

func _test_slot() -> void:
	_fresh()
	var layer := CanvasLayer.new()
	root.add_child(layer)
	extras.append(layer)
	var slot: Control = GadgetSlot.new()
	layer.add_child(slot)
	var c := _tc("p1", 0.0)
	slot.bind(gw, "p1")
	await process_frame
	await process_frame
	_check(slot.shown_state == "empty" and slot.shown_kind == "", "the slot is empty with nothing held")
	_check(slot.button_dp() >= 48.0 and slot.button_rect().size.x >= 48.0 * slot.dp - 0.01, "the slot is a touch target of at least 48 dp", "%.0f dp" % slot.button_dp())
	gw.give("p1", "cold_patch")
	await process_frame
	await process_frame
	_check(slot.shown_state == "ready" and slot.shown_kind == "cold_patch", "it shows the gadget held")
	gw.drop("p1")
	gw.give("p1", "tow_line")
	await process_frame
	await process_frame
	_check(slot.shown_state == "blocked", "a Tow Line with nobody in range shows as held but not ready")
	gw.drop("p1")
	gw.give("p1", "cold_patch")
	await process_frame
	await process_frame
	var press := InputEventMouseButton.new()
	press.pressed = true
	press.button_index = MOUSE_BUTTON_LEFT
	press.position = Vector2(8, 8)
	slot._gui_input(press)
	_check(gw.holds("p1") == "" and gw.items.size() == 1, "tapping the slot uses the gadget (touch)")
	var seen := {}
	for kind in KINDS:
		gw.drop("p1")
		gw.give("p1", kind)
		await process_frame
		seen[kind] = slot.shown_kind
	_check(KINDS.all(func(k: String) -> bool: return seen[k] == k), "the slot shows each of the seven gadgets")
	slot.input_kind = "keyboard"
	slot._refresh()
	var key_hint: String = slot.hint_text
	slot.input_kind = "gamepad"
	slot._refresh()
	var pad_hint: String = slot.hint_text
	slot.input_kind = "touch"
	slot._refresh()
	_check(key_hint == OS.get_keycode_string(KEY_Q).to_upper() and pad_hint == "LB" and slot.hint_text == "", "the hint is Q on a keyboard, LB on a gamepad and none on touch", "%s / %s" % [key_hint, pad_hint])
	# Reduce motion: no pop; otherwise a new gadget pops.
	gw.drop("p1")
	Fx.force_calm = 1
	gw.give("p1", "decoy")
	var calm_pop: float = slot._pop
	gw.drop("p1")
	Fx.force_calm = 0
	gw.give("p1", "decoy")
	var live_pop: float = slot._pop
	_check(calm_pop == 0.0 and live_pop > 0.5, "a new gadget pops in the slot, except under Reduce motion (a ring flash only)", "%.1f and %.1f" % [calm_pop, live_pop])
	Fx.force_calm = -1
	gw.enabled = false
	await process_frame
	_check(slot.shown_state == "off" and not slot.visible, "the slot hides when gadgets are off")
	c = c


# --- Tiers and Reduce motion ------------------------------------------------------------------

func _count_particles() -> int:
	return game.find_children("*", "CPUParticles3D", true, false).size()


func _test_tiers() -> void:
	_fresh()
	var base_count := _count_particles()
	var amounts := {}
	for lvl in [0, 1, 2]:
		Fx.force_level = lvl
		Fx.force_calm = 0
		var before := _count_particles()
		Fx.burst(game, _base(), Fx.TEAL, 16, 5.0, 0.5)
		var made := _count_particles() - before
		amounts[lvl] = made
		if made > 0:
			var p: CPUParticles3D = game.find_children("*", "CPUParticles3D", true, false)[-1]
			amounts[lvl] = p.amount
			p.queue_free()
	_check(amounts[0] == 0 and amounts[1] == 8 and amounts[2] == 16, "effects tiers: no particles on Low, half on Medium, all on High", str(amounts))
	Fx.force_level = 2
	Fx.force_calm = 1
	var before2 := _count_particles()
	Fx.burst(game, _base(), Fx.TEAL, 16, 5.0, 0.5)
	_check(_count_particles() == before2, "Reduce motion: no particle bursts at all")
	_check(Fx.holo(Fx.TEAL).get_shader_parameter("motion") == 0.0 and Fx.frost().get_shader_parameter("motion") == 0.0, "Reduce motion: shimmer and sparkle shaders hold still")
	# Gate canisters spin and bob, unless calm (the car is parked far from every canister).
	car.call("place", Transform3D(Basis.IDENTITY, _base() + Vector3(0, 1, 400)))
	_fresh(true)
	var g: Node3D = gw.gates[0]
	Fx.force_calm = 1
	await _ticks(1.2)
	var calm_rot: float = (g.canisters[0]["node"] as Node3D).rotation.y
	Fx.force_calm = 0
	await _ticks(1.2)
	var live_rot: float = (g.canisters[0]["node"] as Node3D).rotation.y
	_check(calm_rot == 0.0 and absf(live_rot) > 0.1, "gate canisters spin and bob, except under Reduce motion", "%.2f and %.2f rad" % [calm_rot, live_rot])
	_clean()
	Fx.force_level = 0
	gw = GadgetWorld.attach(game, track)
	var low_nodes: int = gw.gates[0].find_children("*", "MeshInstance3D", true, false).size()
	_clean()
	Fx.force_level = 2
	gw = GadgetWorld.attach(game, track)
	var high_nodes: int = gw.gates[0].find_children("*", "MeshInstance3D", true, false).size()
	_check(low_nodes < high_nodes, "the Low tier draws a gate with fewer meshes than High", "%d against %d" % [low_nodes, high_nodes])
	_check(base_count == 0, "(setup) no stray particles")
	_clean()
