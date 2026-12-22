extends Node
## One in-engine scene of the opening: its shots (cinema.gd), the cars that
## move in it, its light and sound cues. Cars, places, light, camera and sound
## only: no people. Each scene is 5 to 20 seconds.
##
##   var run := SceneRun.new()
##   run.setup("shift", {"set": garage_set, "car": "tempest", "reduced": false, "tier": "high", "audio": audio})
##   parent.add_child(run)          # plays by itself; run.manual = true and advance(dt) for tests
##   await run.finished
##
## Scenes: shift, slot, stand, own (the garage set), grid and after (the race's
## world: ctx "race" is race/race.gd, ctx "place" the player's place).

signal finished
signal shot_started(index: int, shot_name: String)

const Cinema := preload("res://games/unleashed/prologue/cinema.gd")
const CarLook := preload("res://games/unleashed/cars/car_look.gd")
const GarageSet := preload("res://games/unleashed/prologue/garage_set.gd")

var id := ""
var ctx := {}
var cinema: Node
var clock := 0.0
var manual := false
var shots: Array = []
## {node, look, t0, dur, from: Transform3D, to: Transform3D, ease, sound}
var moves: Array = []
## [t, Callable], fired once each.
var cues: Array = []
var _done := false
var _engines := {}


func setup(scene_id: String, context: Dictionary) -> void:
	id = scene_id
	ctx = context
	manual = bool(context.get("manual", false))


func _ready() -> void:
	cinema = Cinema.new()
	cinema.tier = str(ctx.get("tier", "high"))
	cinema.manual = true
	add_child(cinema)
	match id:
		"shift":
			_shift()
		"slot":
			_slot()
		"stand":
			_stand()
		"own":
			_own()
		"grid":
			_grid()
		"after":
			_after()
	# The place for the visible driver (prologue/WIRING.md): called once with this scene's id
	# and its cars, before the first shot.
	var hook: Variant = ctx.get("driver_hook", null)
	if hook is Callable and (hook as Callable).is_valid():
		(hook as Callable).call(id, _scene_cars())
	cinema.shot_started.connect(func(i: int, n: String) -> void: shot_started.emit(i, n))
	cinema.finished.connect(_on_cinema_done)
	cinema.play(shots, {"reduced": bool(ctx.get("reduced", false)), "manual": true})


func length() -> float:
	return cinema.length() if cinema != null else 0.0


func camera() -> Camera3D:
	return cinema.camera if cinema != null else null


func _process(delta: float) -> void:
	if not manual:
		advance(delta)


func advance(delta: float) -> void:
	if _done:
		return
	clock += delta
	for c: Array in cues:
		if c.size() == 2 and clock >= float(c[0]):
			c.append(true)
			(c[1] as Callable).call()
	for m: Dictionary in moves:
		_move(m)
	_full_detail()
	cinema.advance(delta)


## The cars of this scene by id (the garage's, or the race's), for the driver hook.
func _scene_cars() -> Dictionary:
	var race: Node = ctx.get("race", null)
	if race != null and id in ["grid", "after"]:
		var out := {}
		var m: Node = race.get("manager")
		for rc: Object in m.get("cars"):
			out[str(rc.get("id"))] = rc.get("node")
		return out
	var g := _garage()
	return (g.get("cars") as Dictionary) if g != null else {}


## In the race's world, cars near this scene's camera draw their full model. The race's
## feedback node picks detail by its own cameras every quarter second; while a shot plays
## its next pick is held off and the cars it would lower are put back to "camera"
## (prologue/WIRING.md has the one line that makes this a clean call).
func _full_detail() -> void:
	var race: Node = ctx.get("race", null)
	if race == null or not is_instance_valid(race) or not id in ["grid", "after"] or cinema == null:
		return
	var fb: Node = race.get_node_or_null("Feedback")
	if fb != null:
		if fb.has_method("hold_looks"):
			fb.call("hold_looks", true)
		else:
			fb.set("_look_left", 1.0)
	var eye: Vector3 = (cinema.get("camera") as Camera3D).global_position
	for node: Variant in _scene_cars().values():
		if node is Node3D and is_instance_valid(node) and (node as Node).has_method("set_look_role") \
				and eye.distance_to((node as Node3D).global_position) < 70.0 and str((node as Node).get("look_role")) != "camera":
			(node as Node).call("set_look_role", "camera")


## Ends the scene now (a skip): every car goes to where the scene leaves it.
func finish_now() -> void:
	if _done:
		return
	for c: Array in cues:
		if c.size() == 2:
			c.append(true)
			(c[1] as Callable).call()
	clock = 1e6
	for m: Dictionary in moves:
		_move(m)
	_on_cinema_done()


func _on_cinema_done() -> void:
	if _done:
		return
	_done = true
	var race: Node = ctx.get("race", null)
	if race != null and is_instance_valid(race):
		var fb: Node = race.get_node_or_null("Feedback")
		if fb != null and fb.has_method("hold_looks"):
			fb.call("hold_looks", false)
	cinema.stop()
	_silence()
	finished.emit()


func _exit_tree() -> void:
	_silence()


# --- Moves and sound ---------------------------------------------------------------

func _add_move(node: Node3D, t0: float, dur: float, from: Transform3D, to: Transform3D, ease: String = "inout", sound: String = "") -> void:
	moves.append({"node": node, "look": node.get_node_or_null("Look"), "t0": t0, "dur": dur, "from": from, "to": to,
			"ease": ease, "sound": sound, "last": from.origin})


func _move(m: Dictionary) -> void:
	var node: Node3D = m["node"]
	if not is_instance_valid(node):
		return
	var u := clampf((clock - float(m["t0"])) / maxf(0.01, float(m["dur"])), 0.0, 1.0)
	if clock < float(m["t0"]):
		return
	var k := Cinema._ease(u, str(m["ease"]))
	var a: Transform3D = m["from"]
	var b: Transform3D = m["to"]
	var x := a.interpolate_with(b, k)
	node.global_transform = x
	var step := x.origin.distance_to(m["last"])
	var back := (x.origin - (m["last"] as Vector3)).dot(-x.basis.z) < 0.0
	m["last"] = x.origin
	if m["look"] != null:
		CarLook.spin_wheels(m["look"], -step if back else step)
	var snd := str(m["sound"])
	if not snd.is_empty():
		var speed := step / maxf(get_process_delta_time(), 0.001)
		_engine(snd, node, clampf(speed / 30.0, 0.0, 1.0), u < 1.0)


func _engine(key: String, node: Node3D, speed_ratio: float, on: bool) -> void:
	var audio: Variant = ctx.get("audio", null)
	if audio == null or not is_instance_valid(audio) or not (audio as Object).has_method("register_car"):
		return
	if not _engines.has(key):
		audio.call("register_car", "prologue_" + key, node, false, key.get_slice(":", 0))
		_engines[key] = true
	var rev := 0.18 + speed_ratio * 0.55 if on else 0.12
	audio.call("set_car_state", "prologue_" + key, rev, 0.4 if on else 0.0, speed_ratio, 0.0, false)


func _silence() -> void:
	var audio: Variant = ctx.get("audio", null)
	for key: String in _engines:
		if audio != null and is_instance_valid(audio):
			audio.call("unregister_car", "prologue_" + key)
	_engines.clear()


func _sound(t: float, name_: String, at: Variant = null) -> void:
	cues.append([t, func() -> void:
		var audio: Variant = ctx.get("audio", null)
		if audio != null and is_instance_valid(audio) and (audio as Object).has_method("play"):
			audio.call("play", name_, at)])


func _cue(t: float, f: Callable) -> void:
	cues.append([t, f])


# --- The garage scenes ------------------------------------------------------------

func _garage() -> Node3D:
	return ctx.get("set", null)


func _shot(name_: String, dur: float, eye: Array, look: Array, fov: Array, extra: Dictionary = {}) -> Dictionary:
	var s := {"name": name_, "dur": dur, "eye": eye, "look": look, "fov": fov, "ease": "inout", "drift": 0.25}
	s.merge(extra, true)
	return s


## Who you are: the bay at night, the stand cars, your Blade in the corner.
func _shift() -> void:
	var g := _garage()
	g.call("set_light", "night")
	g.call("lamp", true)
	var tempest: Vector3 = GarageSet.STANDS["tempest"]
	var blade: Vector3 = GarageSet.BLADE_POSE
	shots = [
		_shot("floor", 6.0, [Vector3(13.0, 0.35, 3.2), Vector3(5.5, 0.5, 2.0)],
				[Vector3(5.0, 0.8, -4.4), tempest + Vector3(0, 0.6, 0)], [36.0, 32.0], {"focus": g.call("car", "tempest")}),
		_shot("flank", 4.5, [Vector3(-3.8, 0.85, -1.8), Vector3(1.4, 0.8, -1.9)],
				[tempest + Vector3(-1.4, 0.55, 1.2), tempest + Vector3(0.6, 0.55, 1.2)], [28.0, 28.0], {"ease": "linear"}),
		_shot("corner", 5.0, [Vector3(-3.0, 1.7, -0.2), Vector3(-5.2, 1.45, 0.6)],
				[blade + Vector3(0, 0.5, 0), blade + Vector3(0, 0.55, 0)], [30.0, 24.0], {"focus": g.call("car", "blade")}),
	]
	_ambience("pit")


## Why you drive: the grid calls, the door, the three stand cars.
func _slot() -> void:
	var g := _garage()
	g.call("set_light", "night")
	var lumen: Vector3 = GarageSet.STANDS["lumen"]
	shots = [
		_shot("door", 5.0, [Vector3(1.6, 0.95, -2.2), Vector3(4.2, 0.9, -1.7)], [Vector3(24.0, 2.6, 1.0), Vector3(24.0, 2.4, 1.4)],
				[40.0, 36.0], {"focus": Vector3(20.0, 1.0, 0.0)}),
		_shot("bay", 4.6, [Vector3(14.0, 3.3, 4.6), Vector3(12.8, 3.0, 3.6)], [Vector3(-1.0, 0.8, -4.4), Vector3(-2.0, 0.8, -4.4)],
				[46.0, 42.0]),
		_shot("blade_light", 4.0, [Vector3(-9.2, 0.75, -1.0), Vector3(-7.0, 0.72, -1.1)],
				[lumen + Vector3(-0.4, 0.3, 2.1), lumen + Vector3(0.4, 0.3, 2.1)], [30.0, 30.0], {"ease": "linear"}),
		_shot("stands", 4.0, [Vector3(-1.0, 6.2, 1.2), Vector3(-1.0, 5.8, 0.2)], [Vector3(-1.0, 0.0, -3.6), Vector3(-1.0, 0.0, -3.9)],
				[56.0, 50.0], {"drift": 0.1}),
	]
	_sound(0.3, "chime_1")
	_ambience("pit")


## Before dawn: the borrowed car backs onto its stand, the lights go down, Vex passes the door.
func _stand() -> void:
	var g := _garage()
	var car_id := str(ctx.get("car", "tempest"))
	g.call("set_away", car_id, false)
	g.call("set_light", "night")
	var node: Node3D = g.call("car", car_id)
	var rest: Transform3D = g.call("stand_pose", car_id)
	var out := Transform3D(rest.basis, rest.origin + Vector3(0, -0.42, 7.5))
	node.global_transform = out
	_add_move(node, 0.0, 5.2, out, rest, "out", car_id)
	_cue(5.4, func() -> void: CarLook.set_lights(node.get_node("Look"), {"lights_on": false}))
	_cue(6.2, func() -> void: g.call("set_light", "dawn", 3.0))
	var vex: Node3D = g.call("car", "vex")
	var sx := GarageSet.STREET_X
	var face := Basis(Vector3.UP, PI)
	var a := Transform3D(face, Vector3(sx, 0, -34))
	var b := Transform3D(face, Vector3(sx, 0, -1.0))
	var c := Transform3D(face, Vector3(sx, 0, 40))
	_cue(9.6, func() -> void:
		vex.visible = true
		CarLook.set_lights(vex.get_node("Look"), {"lights_on": true})
		g.call("light_car", vex))
	_add_move(vex, 9.6, 3.4, a, b, "out", "bruiser:vex")
	_cue(12.9, func() -> void: CarLook.set_lights(vex.get_node("Look"), {"brake": true}))
	_cue(15.4, func() -> void: CarLook.set_lights(vex.get_node("Look"), {"brake": false}))
	_add_move(vex, 15.6, 2.6, b, c, "in", "bruiser:vex")
	var p := rest.origin
	shots = [
		_shot("return", 6.0, [p + Vector3(3.2, 0.7, 6.4), p + Vector3(2.4, 0.9, 4.6)], [p + Vector3(0, 0.6, 4.0), p + Vector3(0, 0.7, 0.6)],
				[34.0, 30.0], {"focus": node}),
		_shot("dim", 4.0, [Vector3(13.5, 3.0, -4.8), Vector3(13.0, 2.9, -4.2)], [Vector3(-2.0, 0.7, -2.0), Vector3(-2.0, 0.7, -2.2)],
				[44.0, 42.0], {"drift": 0.12}),
		_shot("door_vex", 8.6, [Vector3(9.0, 0.6, 2.4), Vector3(9.6, 0.62, 2.0)], [Vector3(21.0, 0.9, -1.0), Vector3(21.0, 0.9, 0.0)],
				[34.0, 32.0], {"focus": vex}),
	]
	_sound(12.9, "tyre_squeal_light", Vector3(sx, 0, -1))
	_ambience("city")


## Your own car: the Blade under the work lamp wakes up and rolls out of the door.
func _own() -> void:
	var g := _garage()
	g.call("set_light", "dawn")
	g.call("lamp", true)
	var blade: Node3D = g.call("car", "blade")
	var start: Transform3D = Transform3D(Basis(Vector3.UP, GarageSet.BLADE_YAW), GarageSet.BLADE_POSE)
	blade.global_transform = start
	var mid := Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(0.0, 0, 1.8))
	var door := Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(19.0, 0, 0.8))
	# lead: seconds added at the front (a skipped opening hears one more line first).
	var lead := float(ctx.get("lead", 0.0))
	CarLook.set_lights(blade.get_node("Look"), {"lights_on": false})
	_cue(lead + 3.6, func() -> void: CarLook.set_lights(blade.get_node("Look"), {"lights_on": true}))
	_sound(lead + 3.6, "skill_ready")
	_add_move(blade, lead + 6.0, 3.6, start, mid, "in", "blade")
	_add_move(blade, lead + 9.6, 3.6, mid, door, "linear", "blade")
	var p := GarageSet.BLADE_POSE
	shots = [
		_shot("blade", 6.0 + lead, [p + Vector3(4.2, 1.15, -2.4), p + Vector3(3.0, 0.95, -1.4)], [p + Vector3(0, 0.55, 0), p + Vector3(0, 0.5, 0)],
				[30.0, 25.0], {"focus": blade}),
		_shot("out", 7.2, [Vector3(21.0, 1.1, -3.4), Vector3(21.6, 1.2, -3.8)], [Vector3(0, 0.6, 1.8)], [34.0, 42.0],
				{"track": blade, "drift": 0.15}),
	]
	_ambience("city")


func _ambience(bed: String) -> void:
	var audio: Variant = ctx.get("audio", null)
	if audio != null and is_instance_valid(audio) and (audio as Object).has_method("ambience"):
		audio.call("ambience", bed)


# --- The race's world ---------------------------------------------------------------

func _race_car(car_id: String) -> Node3D:
	var race: Node = ctx.get("race", null)
	if race == null:
		return null
	var m: Node = race.get("manager")
	var rc: Variant = m.call("get_car", car_id) if m != null else null
	return (rc as Object).get("node") if rc != null else null


## The grid at Lowtide: the place from above, Sable on pole, then your car at the back.
func _grid() -> void:
	var me := _race_car("p1")
	var sable := _race_car("sable")
	if me == null or sable == null:
		shots = []
		return
	var P := me.global_position
	var S := sable.global_position
	var dir := (S - P)
	dir.y = 0.0
	dir = dir.normalized() if dir.length() > 0.1 else -me.global_transform.basis.z
	var side := dir.cross(Vector3.UP).normalized()
	var mid := (P + S) * 0.5
	var up := Vector3.UP
	shots = [
		_shot("establish", 4.0, [S + dir * 34.0 + side * 16.0 + up * 15.0, S + dir * 24.0 + side * 11.0 + up * 10.0],
				[mid + up * 1.0, mid + dir * 4.0 + up * 1.0], [48.0, 42.0], {"drift": 0.15}),
		_shot("pole", 3.6, [S + dir * 9.0 + side * 3.6 + up * 0.8, S + dir * 7.4 + side * 2.6 + up * 0.75],
				[S + up * 0.6, S + up * 0.6], [30.0, 26.0], {"focus": sable}),
		_shot("back", 3.0, [P - dir * 8.0 + side * 1.6 + up * 1.1, P - dir * 6.0 + side * 0.4 + up * 1.5],
				[P + dir * 18.0 + up * 0.9, P + dir * 22.0 + up * 1.0], [44.0, 50.0], {"focus": me}),
	]


## After the line: the car stopped under the street lights, the place around it.
func _after() -> void:
	var me := _race_car("p1")
	if me == null:
		shots = []
		return
	shots = [
		_shot("orbit", 6.0, [Vector3(-4.6, 0.9, -5.6), Vector3(-6.0, 1.1, -1.6)], [Vector3(0, 0.6, 0)], [34.0, 32.0],
				{"space": me, "focus": me}),
		_shot("wide", 6.4, [Vector3(11.0, 11.0, 18.0), Vector3(13.0, 13.5, 22.0)], [Vector3(0, 0.0, -8.0)], [42.0, 40.0],
				{"space": me, "drift": 0.1}),
	]
