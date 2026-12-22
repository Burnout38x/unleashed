extends Node3D
## Try every gadget by hand on the grey test track (the sandbox scene with a
## gadget world, its two Supply Gates, the Gadget slot and two rival cars).
##   1-7   hand yourself a gadget: Cold patch, Magnet mine, Static net, Pulse ram, Tow line, Decoy, Spare cell
##   Q     use it (the Gadget action), or click the slot
##   C     fill Charge        T   rivals on or off (two cars ahead for nets, tows and rams)
##   M     reduced motion on or off      L   effects tier: low, medium, high
## Driving keys as in the sandbox (W/S, A/D, Space drift, Shift boost, R reset).
## Run with "-- --shots" to set each effect up by itself, photograph it and
## save the pictures to build-gadgets/ in the project folder, then quit.

const SANDBOX := "res://games/unleashed/sandbox/sandbox.tscn"
const GadgetWorld := preload("res://games/unleashed/gadgets/gadget_world.gd")
const GadgetSlot := preload("res://games/unleashed/ui/gadget_slot.gd")
const Defs := preload("res://games/unleashed/gadgets/gadget_defs.gd")
const Fx := preload("res://games/unleashed/gadgets/gadget_fx.gd")
const CarScript := preload("res://games/unleashed/scripts/car.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const Autopilot := preload("res://games/unleashed/tests/autopilot.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const KEYS := [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7]
const SHOTS_DIR := "res://build-gadgets/"

var game: Node
var car: RigidBody3D
var track: Node3D
var gw: Node
var slot: Control
var info: Label
var rivals: Array = []
var shots_cam: Camera3D
var _shots := false
var _pilot: Autopilot
var _level := 2


func _ready() -> void:
	game = (load(SANDBOX) as PackedScene).instantiate()
	add_child(game)
	car = game.get("car")
	track = game.get("track")
	gw = GadgetWorld.attach(game, track)
	gw.humans = ["player"]
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	slot = GadgetSlot.new()
	layer.add_child(slot)
	slot.bind(gw, "player")
	info = Label.new()
	info.add_theme_font_size_override("font_size", 18)
	info.add_theme_color_override("font_outline_color", Color(T.NEAR_BLACK, 0.9))
	info.add_theme_constant_override("outline_size", 6)
	info.position = Vector2(16, 170)
	layer.add_child(info)
	for i in 2:
		var r: RigidBody3D = CarScript.new()
		r.set("car_id", "rival%d" % (i + 1))
		r.set("input_enabled", false)
		game.add_child(r)
		r.global_position = Vector3(0, -50, 0)
		rivals.append(r)
	_shots = "--shots" in OS.get_cmdline_user_args()
	if _shots:
		# Pictures show the effect, not the sandbox's own display.
		game.get("hud").set("visible", false)
		info.visible = false
		_take_shots.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var k := (event as InputEventKey).physical_keycode
	var idx := KEYS.find(k)
	if idx >= 0:
		gw.drop("player")
		gw.give("player", Defs.ORDER[idx])
	elif k == KEY_C:
		car.set("charge", 3.0)
	elif k == KEY_T:
		_rivals_ahead(not (rivals[0] as Node3D).global_position.y > -10.0)
	elif k == KEY_M:
		Fx.force_calm = 0 if Fx.calm() else 1
	elif k == KEY_L:
		_level = (_level + 1) % 3
		Fx.force_level = _level


func _s_of(pos: Vector3) -> float:
	return float(track.call("nearest_s", pos))


func _rivals_ahead(on: bool) -> void:
	var s := _s_of(car.global_position)
	for i in rivals.size():
		var r: RigidBody3D = rivals[i]
		if on:
			var pose: Transform3D = track.call("pose_at", fposmod(s + 18.0 + 14.0 * i, float(track.get("length"))), float(r.call("ride_height")) + 0.05, (i - 0.5) * 3.0)
			r.call("place", pose)
		else:
			r.call("place", Transform3D(Basis.IDENTITY, Vector3(0, -50, 0)))
			r.linear_velocity = Vector3.ZERO


func _process(_delta: float) -> void:
	var vp := get_viewport().get_visible_rect().size
	slot.position = Vector2(vp.x - slot.size.x - 36.0, vp.y * 0.42)
	var held: String = gw.holds("player")
	info.text = "Gadget: %s [%s]   Charge %.2f   effects tier %d   calm %s\n1-7 hand yourself one   Q use   C fill Charge   T rivals   M reduce motion   L tier" % [
			Defs.shared().name_of(held) if held != "" else "none", slot.shown_state, float(car.get("charge")), Fx.level(), str(Fx.calm())]


# --- Pictures ------------------------------------------------------------------

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, true).timeout


func _shot(name: String, crop: Rect2 = Rect2(), zoom: int = 1) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if crop.size != Vector2.ZERO:
		var k := float(img.get_width()) / get_viewport().get_visible_rect().size.x
		img = img.get_region(Rect2i(Rect2(crop.position * k, crop.size * k)))
		if zoom > 1:
			img.resize(img.get_width() * zoom, img.get_height() * zoom, Image.INTERPOLATE_NEAREST)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SHOTS_DIR))
	var path := ProjectSettings.globalize_path(SHOTS_DIR + name + ".png")
	img.save_png(path)
	print("gadgets demo: saved %s" % path)


## A photographer's camera: looks at `at` from `from` (both world points).
func _cam(from: Vector3, at: Vector3, fov: float = 55.0) -> void:
	if shots_cam == null:
		shots_cam = Camera3D.new()
		add_child(shots_cam)
	shots_cam.fov = fov
	shots_cam.global_position = from
	shots_cam.look_at(at, Vector3.UP)
	shots_cam.make_current()


## Puts a car on the road at distance s, lateral m off the centre, at rest.
func _park(c: RigidBody3D, s: float, lateral: float = 0.0) -> void:
	var pose: Transform3D = track.call("pose_at", s, float(c.call("ride_height")) + 0.05, lateral)
	c.call("place", pose)
	c.linear_velocity = Vector3.ZERO


func _clear() -> void:
	gw.held.clear()
	for it: RefCounted in gw.items:
		it.end()
	for r: RigidBody3D in rivals:
		r.call("place", Transform3D(Basis.IDENTITY, Vector3(0, -50, 0)))
		r.linear_velocity = Vector3.ZERO
		r.set("charge", 0.0)
	car.set("charge", 0.0)
	car.linear_velocity = Vector3.ZERO
	Autopilot.release_all()


func _scene(setup_s: float) -> Vector3:
	_clear()
	_park(car, setup_s)
	car.set("input_enabled", false)
	return car.global_position


## The scene is the long straight, 60 m in, level and open.
func _straight_start() -> float:
	var s0 := 100.0
	for sec: Array in track.get("sections"):
		if sec[0] == "back straight":
			s0 = float(sec[1])
	return s0 + 90.0


func _take_shots() -> void:
	await _wait(0.6)
	car.set("input_enabled", false)
	var base := _straight_start()
	var up := Vector3.UP
	# --- The gate: from the road, and the moment a canister is taken. ---
	var g0: float = (track.get("gate_s") as Array)[0]
	_clear()
	_park(car, g0 - 16.0, -1.0)
	var gp: Vector3 = track.call("point_at", g0)
	var tan: Vector3 = track.call("tangent_at", g0)
	await _wait(0.9)
	_cam(gp - tan * 19.0 + up * 3.2 + (track.call("left_at", g0) as Vector3) * -3.0, gp + up * 2.6 + tan * 4.0, 60.0)
	await _wait(0.2)
	await _shot("gate")
	_cam(gp - tan * 11.0 + up * 2.4 + (track.call("left_at", g0) as Vector3) * -9.0, gp + up * 2.4, 62.0)
	await _wait(0.1)
	await _shot("gate_closeup")
	# The pickup: park on a canister.
	var c0: Vector3 = gw.gates[0].canister_world(1)
	car.call("place", Transform3D(Basis.looking_at(tan, up), c0 - up * 0.45))
	car.linear_velocity = tan * 20.0
	_cam(c0 - tan * 9.0 + up * 2.6 + (track.call("left_at", g0) as Vector3) * 4.0, c0, 60.0)
	await _wait(0.22)
	await _shot("gate_pickup")
	# --- The slot: each state, cropped and enlarged. ---
	_clear()
	_park(car, base)
	game.get("camera").call("snap")
	await _wait(0.5)
	var vp := get_viewport().get_visible_rect().size
	var crop := Rect2(slot.position - Vector2(30, 30), slot.size + Vector2(60, 60))
	print("gadgets demo: slot at %s size %s in %s" % [str(slot.position), str(slot.size), str(vp)])
	await _shot("slot_empty", crop, 4)
	gw.give("player", "static_net")
	await _wait(0.1)
	await _shot("slot_new", crop, 4)
	await _wait(0.8)
	await _shot("slot_ready", crop, 4)
	await _shot("slot_in_race")
	gw.drop("player")
	gw.give("player", "tow_line")
	await _wait(0.4)
	await _shot("slot_blocked", crop, 4)
	for kind in Defs.ORDER:
		gw.drop("player")
		gw.give("player", kind)
		await _wait(0.5)
		await _shot("slot_" + kind, crop, 4)
	vp = vp
	car.set("input_enabled", false)
	# --- The effects. ---
	var left: Vector3 = track.call("left_at", base)
	var fwd: Vector3 = track.call("tangent_at", base)
	var mid: Vector3 = track.call("point_at", base)
	await _effect_cold_patch(base)
	await _effect_mine(base)
	await _effect_net(base)
	await _wait(2.3)
	await _effect_ram(base)
	await _effect_tow(base)
	await _effect_decoy(base)
	await _effect_cell(base)
	# The same wave on the lowest effects tier with Reduce motion on.
	Fx.force_level = 0
	Fx.force_calm = 1
	await _effect_ram(base, "pulse_ram_low_calm")
	await _effect_cold_patch(base, "cold_patch_low_calm")
	Fx.force_level = -1
	Fx.force_calm = -1
	left = left
	fwd = fwd
	mid = mid
	print("gadgets demo: pictures done")
	get_tree().quit(0)


func _side_cam(centre: Vector3, fwd: Vector3, left: Vector3, dist: float = 14.0, high: float = 5.0, fov: float = 52.0) -> void:
	_cam(centre - fwd * dist * 0.55 + left * -dist * 0.85 + Vector3.UP * high, centre + Vector3.UP * 0.4, fov)


func _vectors(s: float) -> Array:
	return [track.call("point_at", s), track.call("tangent_at", s), track.call("left_at", s)]


func _effect_cold_patch(base: float, name: String = "cold_patch") -> void:
	_scene(base)
	var v := _vectors(base)
	_park(rivals[0], base + 24.0)
	gw.give("rival1", "cold_patch")
	await _wait(0.2)
	gw.use("rival1")
	await _wait(0.5)
	var patch_at: Vector3 = (v[0] as Vector3) + (v[1] as Vector3) * 24.0 - (v[1] as Vector3) * 9.0
	_side_cam(patch_at, v[1], v[2], 15.0, 5.5)
	await _wait(0.3)
	await _shot(name)
	# A car crossing it, steering: the frost burst.
	_park(rivals[1], base + 8.0)
	rivals[1].linear_velocity = (v[1] as Vector3) * 22.0
	await _wait(0.25)
	await _shot(name + "_crossing")


func _effect_mine(base: float) -> void:
	_scene(base)
	var v := _vectors(base)
	_park(rivals[0], base + 24.0)
	gw.give("rival1", "magnet_mine")
	await _wait(0.2)
	gw.use("rival1")
	var at: Vector3 = (v[0] as Vector3) + (v[1] as Vector3) * 24.0 - (v[1] as Vector3) * 9.0
	_side_cam(at, v[1], v[2], 12.0, 4.5)
	await _wait(0.5)
	await _shot("magnet_mine_laid")
	await _wait(0.8)
	await _shot("magnet_mine_armed")
	# A car rolls onto it: the mine rides on the roof with a countdown ring.
	var mine_at: Vector3 = (gw.items[-1] as RefCounted).get("pos")
	rivals[1].call("place", Transform3D(Basis.looking_at(v[1], Vector3.UP), mine_at + Vector3.UP * (float(rivals[1].call("ride_height")) + 0.05)))
	rivals[1].linear_velocity = Vector3.ZERO
	_side_cam(mine_at + Vector3.UP * 0.8, v[1], v[2], 7.0, 2.6, 48.0)
	await _wait(0.7)
	await _shot("magnet_mine_stuck")


func _effect_net(base: float) -> void:
	_scene(base)
	var v := _vectors(base)
	_park(car, base)
	_park(rivals[0], base + 50.0)
	gw.give("player", "static_net")
	_cam((v[0] as Vector3) - (v[1] as Vector3) * 6.0 + (v[2] as Vector3) * -4.0 + Vector3.UP * 2.6, (v[0] as Vector3) + (v[1] as Vector3) * 28.0 + Vector3.UP * 0.6, 58.0)
	await _wait(0.2)
	gw.use("player")
	await _wait(0.11)
	await _shot("static_net_flight")
	await _wait(0.4)
	_side_cam((v[0] as Vector3) + (v[1] as Vector3) * 50.0, v[1], v[2], 13.0, 4.0)
	await _wait(0.3)
	await _shot("static_net_hit")


func _effect_ram(base: float, name: String = "pulse_ram") -> void:
	_scene(base)
	var v := _vectors(base + 12.0)
	_park(car, base + 12.0)
	_park(rivals[0], base + 10.0, -4.5)
	_park(rivals[1], base + 14.0, 4.5)
	gw.give("player", "pulse_ram")
	_cam((v[0] as Vector3) - (v[1] as Vector3) * 13.0 + Vector3.UP * 9.0, (v[0] as Vector3) + Vector3.UP * 0.5, 62.0)
	await _wait(0.3)
	gw.use("player")
	await _wait(0.24)
	await _shot(name)


func _effect_tow(base: float) -> void:
	_scene(base)
	var v := _vectors(base)
	_park(car, base)
	_park(rivals[0], base + 26.0, 1.0)
	car.linear_velocity = (v[1] as Vector3) * 18.0
	rivals[0].linear_velocity = (v[1] as Vector3) * 18.0
	gw.give("player", "tow_line")
	await _wait(0.1)
	gw.use("player")
	await _wait(0.35)
	var mid: Vector3 = (car.global_position + (rivals[0] as Node3D).global_position) * 0.5
	_side_cam(mid, v[1], v[2], 20.0, 5.0, 50.0)
	await _wait(0.05)
	await _shot("tow_line")


func _effect_decoy(base: float) -> void:
	_scene(base)
	var v := _vectors(base)
	_park(car, base)
	car.linear_velocity = (v[1] as Vector3) * 16.0
	gw.give("player", "decoy")
	await _wait(0.1)
	gw.use("player")
	await _wait(0.5)
	var at: Vector3 = car.global_position + (v[1] as Vector3) * 2.0
	_cam(at - (v[1] as Vector3) * 7.5 + (v[2] as Vector3) * -4.5 + Vector3.UP * 2.3, at + (v[1] as Vector3) * 3.0, 55.0)
	await _wait(0.05)
	await _shot("decoy")


func _effect_cell(base: float) -> void:
	_scene(base)
	var v := _vectors(base)
	_park(car, base)
	car.set("charge", 1.0)
	gw.give("player", "spare_cell")
	_side_cam(car.global_position, v[1], v[2], 10.0, 3.2, 50.0)
	await _wait(0.1)
	gw.use("player")
	await _wait(0.3)
	await _shot("spare_cell")
