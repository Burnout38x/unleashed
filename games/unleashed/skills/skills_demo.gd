extends Node3D
## Try every car skill by hand on the grey test track (the sandbox scene, with
## a skill runner and the Skill button added).
##   1-0   pick a skill: 1 Afterglow, 2 Late Apex, 3 Phase Step, 4 Bulwark,
##         5 Overdrive, 6 Updraft, 7 Echo Charge, 8 Ion Lance, 9 Ghostline, 0 Slingshot
##   - / = the Odyssey pairs: Meridian (Echo Charge + Ion Lance), Zenith (Ghostline + Slingshot)
##   Q     the Skill button (or tap it, bottom right)
##   C     fill the Charge meter       T   a pace car 14 m ahead on or off (draft, lance target)
##   K     skills off / on (the fairness switch)
## Driving keys as in the sandbox (W/S, A/D, Space drift, Shift boost, E Unleash, R reset).
## Run with "-- --shots" to drive itself, catch each skill on screen and save
## the pictures to build/skills/ in the project folder, then quit.

const SANDBOX := "res://games/unleashed/sandbox/sandbox.tscn"
const SkillRunner := preload("res://games/unleashed/skills/skill_runner.gd")
const SkillSlot := preload("res://games/unleashed/ui/skill_slot.gd")
const Defs := preload("res://games/unleashed/skills/skill_defs.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const DummyCar := preload("res://games/unleashed/charge/dummy_car.gd")
const Autopilot := preload("res://games/unleashed/tests/autopilot.gd")
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")

const SETS := [["afterglow"], ["late_apex"], ["phase_step"], ["bulwark"], ["overdrive"], ["updraft"],
		["echo_charge"], ["ion_lance"], ["ghostline"], ["slingshot"], ["echo_charge", "ion_lance"], ["ghostline", "slingshot"]]
const KEYS := [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9, KEY_0, KEY_MINUS, KEY_EQUAL]
const SHOTS_DIR := "res://build/skills/"

var game: Node
var car: RigidBody3D
var track: Node3D
var runner: Node
var slot: Control
var info: Label
var pace: Node3D
var pace_gap := 14.0
var current := 0
var _shots := false
var _pilot: Autopilot


func _ready() -> void:
	game = (load(SANDBOX) as PackedScene).instantiate()
	add_child(game)
	car = game.get("car")
	track = game.get("track")
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	slot = SkillSlot.new()
	layer.add_child(slot)
	info = Label.new()
	info.add_theme_font_size_override("font_size", 18)
	info.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	info.add_theme_constant_override("outline_size", 6)
	info.position = Vector2(16, 170)
	layer.add_child(info)
	pace = DummyCar.new()
	pace.set("car_id", "pace")
	pace.set("moving", false)
	add_child(pace)
	pace.visible = false
	pace.global_position = Vector3(0, -50, 0)
	_pick(0)
	_shots = "--shots" in OS.get_cmdline_user_args()
	if _shots:
		_take_shots.call_deferred()


func _pick(i: int) -> void:
	current = i
	if runner != null and is_instance_valid(runner):
		car.remove_child(runner)
		runner.free()
	var ranks := {}
	runner = SkillRunner.attach(car, SETS[i], ranks, "on")
	slot.bind(runner)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var k := (event as InputEventKey).physical_keycode
	var idx := KEYS.find(k)
	if idx >= 0:
		_pick(idx)
	elif k == KEY_C:
		car.set("charge", 3.0)
	elif k == KEY_T:
		pace.visible = not pace.visible
		if not pace.visible:
			pace.global_position = Vector3(0, -50, 0)
	elif k == KEY_K:
		runner.set_mode("off" if runner.get("mode") != "off" else "on")


func _process(_delta: float) -> void:
	var vp := get_viewport().get_visible_rect().size
	slot.position = Vector2(vp.x - slot.size.x - 24.0, vp.y - slot.size.y - 200.0)
	var defs: RefCounted = Defs.shared()
	var names := []
	for id: String in SETS[current]:
		names.append("%s (%s)" % [defs.raw(id)["name"], defs.raw(id)["kind"]])
	info.text = "Skills: %s   [%s]   Charge %.2f   cooldown %.1f s\n1-0, -, = pick   Q skill   C fill Charge   T pace car   K skills on/off" % [
			" + ".join(names), runner.state(), float(car.get("charge")), float(runner.get("cooldown_left"))]


func _physics_process(_delta: float) -> void:
	if pace.visible:
		_place_pace(pace_gap, 0.0)


func _place_pace(gap: float, lateral: float) -> void:
	var s := _s_of(car.global_position)
	var pose: Transform3D = track.call("pose_at", fposmod(s + gap, float(track.get("length"))), 0.0, lateral)
	pace.global_transform = pose
	var v := car.linear_velocity
	v.y = 0.0
	pace.set("velocity", v)


func _s_of(pos: Vector3) -> float:
	return float(track.get("distances")[track.call("nearest_index", pos)])


# --- Pictures ----------------------------------------------------------------

func _drive(seconds: float, each: Callable = Callable()) -> void:
	var t := 0.0
	while t < seconds:
		_pilot.drive_track(1.0 / 60.0)
		if each.is_valid():
			each.call(t)
		await get_tree().physics_frame
		t += 1.0 / 60.0


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SHOTS_DIR))
	var path := ProjectSettings.globalize_path(SHOTS_DIR + name + ".png")
	img.save_png(path)
	print("skills demo: saved %s" % path)


func _restart(i: int, from_s: float = 60.0) -> void:
	_pick(i)
	Autopilot.release_all()
	pace.visible = false
	pace.global_position = Vector3(0, -50, 0)
	car.call("place", track.call("pose_at", from_s, float(car.call("ride_height")) + 0.05))
	car.set("charge", 0.0)
	game.get("camera").call("snap")


func _take_shots() -> void:
	_pilot = Autopilot.new(track, car)
	_pilot.allow_boost = false
	var back: float = 0.0
	for sec: Array in track.get("sections"):
		if sec[0] == "long straight":
			back = sec[1]
	# Afterglow: the white flare of a clean exit (the Charge pays it; the bus says so).
	_restart(0, back)
	await _drive(3.0)
	Events.bus().drift_started.emit("player")
	car.call("add_charge", 0.35, "clean_exit")
	Events.bus().drift_ended.emit("player", true)
	await _drive(0.08)
	await _shot("afterglow")
	# Late Apex: twin white brake bars braking from above 120 km/h.
	_restart(1, back)
	await _drive(4.5)
	Autopilot.press(InputSetup.THROTTLE, 0.0)
	Autopilot.press(InputSetup.BRAKE, 1.0)
	for i in 12:
		await get_tree().physics_frame
	await _shot("late_apex")
	Autopilot.release_all()
	# Phase Step: the tell glyph, then the afterimage and the translucent car.
	_restart(2, back)
	await _drive(3.0)
	car.set("charge", 1.0)
	runner.press()
	await _drive(0.1)
	await _shot("tell_glyph")
	await _drive(0.25)
	await _shot("phase_step")
	# Bulwark: hexagon plates on the flanks.
	_restart(3, back)
	await _drive(3.0)
	car.set("charge", 1.0)
	runner.press()
	await _drive(0.6)
	await _shot("bulwark")
	# Overdrive: the forked teal ribbon while boosting.
	_restart(4, back)
	await _drive(2.5)
	car.set("charge", 3.0)
	_pilot.allow_boost = true
	_pilot.use_boost_above = 0.0
	await _drive(1.0)
	await _shot("overdrive")
	_pilot.allow_boost = false
	Autopilot.release_all()
	# Updraft: in the air, pads lit, landing ring on the road.
	_restart(5, back)
	await _drive(3.0)
	car.set("charge", 1.0)
	runner.press()
	await _drive(1.12)
	await _shot("updraft")
	# Echo Charge: the tail glows ember as the cell returns after Unleash.
	_restart(6, back)
	await _drive(2.0)
	car.set("charge", 3.0)
	car.set("unleash_pressed", true)
	await _drive(4.15)
	await _shot("echo_charge")
	# Ion Lance: the scan line, then the ember outline and countdown on the marked car.
	_restart(7, back)
	await _drive(2.5)
	pace.visible = true
	pace_gap = 55.0
	car.set("charge", 1.0)
	runner.press()
	await _drive(0.32)
	await _shot("ion_lance_scan")
	pace_gap = 16.0
	await _drive(0.6)
	await _shot("ion_lance")
	# Ghostline: slipstream streaks from 22 m behind (beyond the usual 18 m).
	_restart(8, back)
	await _drive(2.5)
	pace.visible = true
	pace_gap = 22.0
	await _drive(1.6)
	await _shot("ghostline")
	# Slingshot: the teal arc from the car ahead to Zenith's nose.
	_restart(9, back)
	await _drive(2.5)
	pace.visible = true
	pace_gap = 10.0
	await _drive(1.6)
	pace_gap = 14.0
	car.set("charge", 1.0)
	runner.press()
	await _drive(0.5)
	await _shot("slingshot")
	# The Skill button: an Odyssey pair, ready.
	_restart(10, back)
	car.set("charge", 2.0)
	await _drive(1.0)
	await _shot("skill_button_pair")
	print("skills demo: pictures done")
	get_tree().quit(0)
