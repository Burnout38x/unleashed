extends SceneTree
## Touch controls test (S10). Final line:  TOUCH PASS <n> checks   or   TOUCH FAIL <reason>
## Run: godot --headless --path <project> --script res://games/unleashed/tests/touch_test.gd
## (Headless is enough: the layer is laid out and fed touches inside SubViewports.)
## Screenshots (needs a window): add  -- --shots  and the touch layout is saved
## to <project>/build-hands/ on a tall phone, a wide phone and a tablet, each with
## and without Skill and Unleash (last line TOUCH SHOTS <n> files).
##
## Defect guarded here: the old buttons were TouchScreenButtons with a
## RectangleShape2D and shape_centered = false. A rectangle shape is centred on
## the node's origin while the button's texture is drawn from the origin down
## and right, so the hit area covered only the upper left quarter of the drawn
## button. Every button is now tapped at its centre, near all four corners and
## at the middle of every edge, at three screen sizes.
##
## Also: sizes in dp at a tall phone, a wide phone and a tablet (with notch and
## home bar insets), 8 dp gaps or more, everything inside the safe area, Skill
## left of Gadget and hidden by default, Unleash above Boost and only when ready,
## several fingers at once, auto accelerate, disabled buttons, steering filtered
## in time, and every action let go on exit.

const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const Touch := preload("res://games/unleashed/scripts/touch_controls.gd")

## name: [size in dp, px per dp, safe insets in dp (l, t, r, b)]
const SCREENS := {
	"tall_phone": [Vector2(412, 915), 2.625, [0.0, 36.0, 0.0, 24.0]],
	"wide_phone": [Vector2(915, 412), 2.625, [36.0, 0.0, 36.0, 20.0]],
	"tablet": [Vector2(1280, 800), 1.5, [0.0, 24.0, 0.0, 16.0]],
}
const MAIN := ["drift", "boost", "brake", "gadget"]

var checks := 0
var failed := ""
var vp: SubViewport
var t: CanvasLayer


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	InputSetup.ensure_actions()
	if OS.get_cmdline_user_args().has("--shots"):
		await _shots()
		InputSetup.remove_actions()
		quit(0)
		return
	for name: String in SCREENS:
		var spec: Array = SCREENS[name]
		await _screen(name, spec[0], spec[1], spec[2])
		await _screen(name + " no insets", spec[0], spec[1], [0.0, 0.0, 0.0, 0.0])
	await _behaviour()
	InputSetup.remove_actions()
	if failed.is_empty():
		print("TOUCH PASS %d checks" % checks)
		quit(0)
	else:
		print("TOUCH FAIL " + failed)
		quit(1)


func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond and failed.is_empty():
		failed = what


func _make(size_dp: Vector2, per_dp: float, insets: Array, auto: bool = true) -> void:
	vp = SubViewport.new()
	vp.size = Vector2i(roundi(size_dp.x * per_dp), roundi(size_dp.y * per_dp))
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(vp)
	t = Touch.new()
	t.use_settings = false
	t.auto_accel = auto
	t.dp_override = per_dp
	t.insets_override = insets
	t.force_visible = true
	vp.add_child(t)
	await process_frame


func _free() -> void:
	vp.remove_child(t)
	t.free()
	root.remove_child(vp)
	vp.free()
	vp = null
	t = null


func _touch(index: int, pos: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = pos
	e.pressed = pressed
	vp.push_input(e, true)


func _drag(index: int, pos: Vector2, rel: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = index
	e.position = pos
	e.relative = rel
	vp.push_input(e, true)


func _dp_rect(id: String, per_dp: float) -> Rect2:
	var r: Rect2 = t.call("button_rect", id)
	return Rect2(r.position / per_dp, r.size / per_dp)


# --- Layout at each screen -------------------------------------------------------

func _screen(name: String, size_dp: Vector2, per_dp: float, insets: Array) -> void:
	for combo in 8:
		var skill := combo & 1 != 0
		var unleash := combo & 2 != 0
		var auto := combo & 4 == 0
		await _make(size_dp, per_dp, insets, auto)
		t.call("set_skill_visible", skill)
		t.call("set_unleash_ready", unleash)
		var tag := "%s skill %s unleash %s auto %s" % [name, skill, unleash, auto]
		var view := Vector2(vp.size) / per_dp  # the real view after rounding to whole pixels
		var shown: Array = t.call("shown_buttons")
		ok(shown.has("skill") == skill, tag + ": Skill shown only when told")
		ok(shown.has("unleash") == unleash, tag + ": Unleash shown only when ready")
		ok(shown.has("throttle") == (not auto), tag + ": throttle button only without auto accelerate")
		var rects := {}
		for id: String in shown:
			rects[id] = _dp_rect(id, per_dp)
		# Sizes.
		for id: String in rects:
			var r: Rect2 = rects[id]
			ok(minf(r.size.x, r.size.y) >= 48.0 - 0.01, "%s: %s is %.1f dp, under 48" % [tag, id, r.size.x])
		for id: String in MAIN:
			ok((rects[id] as Rect2).size.x >= 64.0 - 0.01, "%s: %s under 64 dp" % [tag, id])
			ok((rects[id] as Rect2).get_center().x > size_dp.x * 0.5, "%s: %s not on the right half" % [tag, id])
		if skill:
			ok(absf((rects["skill"] as Rect2).size.x - 64.0) < 0.01, tag + ": Skill is 64 dp")
			ok((rects["skill"] as Rect2).end.x <= (rects["gadget"] as Rect2).position.x, tag + ": Skill left of Gadget")
			ok(absf((rects["skill"] as Rect2).get_center().y - (rects["gadget"] as Rect2).get_center().y) < 0.5, tag + ": Skill level with Gadget")
		if unleash:
			ok(absf((rects["unleash"] as Rect2).size.x - 72.0) < 0.01, tag + ": Unleash is 72 dp")
			ok((rects["unleash"] as Rect2).end.y <= (rects["boost"] as Rect2).position.y, tag + ": Unleash above Boost")
			ok(absf((rects["unleash"] as Rect2).get_center().x - (rects["boost"] as Rect2).get_center().x) < 0.5, tag + ": Unleash over Boost")
		ok(float(t.call("smallest_button_dp")) >= 48.0 - 0.01, tag + ": smallest_button_dp under 48")
		# Gaps of 8 dp or more between every pair.
		var ids := rects.keys()
		for i in ids.size():
			for j in range(i + 1, ids.size()):
				var a: Rect2 = rects[ids[i]]
				var b: Rect2 = rects[ids[j]]
				var gap := maxf(maxf(b.position.x - a.end.x, a.position.x - b.end.x), maxf(b.position.y - a.end.y, a.position.y - b.end.y))
				ok(gap >= 8.0 - 0.01, "%s: %s and %s only %.1f dp apart" % [tag, ids[i], ids[j], gap])
		# Inside the safe area, and at least 16 dp in from its edges.
		var safe := Rect2(float(insets[0]), float(insets[1]), view.x - float(insets[0]) - float(insets[2]), view.y - float(insets[1]) - float(insets[3]))
		var inner := safe.grow(-16.0 + 0.01)
		for id: String in rects:
			var r: Rect2 = rects[id]
			ok(inner.encloses(r), "%s: %s at %s is not 16 dp inside the safe area %s" % [tag, id, r, safe])
		# The steering zone keeps room for a thumb and stays below the notch and the top band.
		var zone: Rect2 = t.call("steer_zone")
		zone = Rect2(zone.position / per_dp, zone.size / per_dp)
		ok(zone.size.x >= 150.0 and zone.size.y >= 150.0, "%s: steering zone too small %s" % [tag, zone])
		ok(zone.position.y >= float(insets[1]) + 16.0, tag + ": steering zone reaches under the notch")
		if combo == 3 or combo == 7:
			await _hit_areas(tag, per_dp)
		_free()


## Taps every shown button at its centre, near each corner and at each edge's middle.
func _hit_areas(tag: String, per_dp: float) -> void:
	var probes := [Vector2(0.5, 0.5), Vector2(0.1, 0.1), Vector2(0.9, 0.1), Vector2(0.1, 0.9), Vector2(0.9, 0.9),
			Vector2(0.5, 0.04), Vector2(0.5, 0.96), Vector2(0.04, 0.5), Vector2(0.96, 0.5)]
	for id: String in t.call("shown_buttons"):
		var r: Rect2 = t.call("button_rect", id)
		var action: String = Touch.SPECS[id][0]
		for f: Vector2 in probes:
			var p := r.position + f * r.size
			_touch(0, p, true)
			var held: bool = t.call("is_held", id)
			var pressed := Input.is_action_pressed(action)
			_touch(0, p, false)
			ok(held and pressed, "%s: %s does not answer a tap at %s of its square" % [tag, id, f])
			if id != "throttle":
				ok(not Input.is_action_pressed(action), "%s: %s stays pressed after the finger lifts" % [tag, id])
		# Just outside the square (3 dp beyond each corner) is not this button.
		for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
			var p := r.get_center() + corner * (r.size * 0.5 + Vector2(3.0, 3.0) * per_dp)
			_touch(0, p, true)
			ok(not bool(t.call("is_held", id)), "%s: %s answers outside its square" % [tag, id])
			_touch(0, p, false)
	InputSetup.release_driving()


# --- Behaviour -----------------------------------------------------------------------

func _behaviour() -> void:
	var size_dp := Vector2(915, 412)
	var d := 2.625
	await _make(size_dp, d, [36.0, 0.0, 36.0, 20.0], true)

	# Hidden by default.
	ok(not (t.call("shown_buttons") as Array).has("skill"), "Skill hidden by default")
	ok(not (t.call("shown_buttons") as Array).has("unleash"), "Unleash hidden by default")
	var boost: Rect2 = t.call("button_rect", "boost")
	var above_boost := boost.get_center() - Vector2(0.0, (36.0 + 12.0 + 36.0) * d)
	_touch(0, above_boost, true)
	ok(not Input.is_action_pressed(InputSetup.UNLEASH), "no Unleash before Charge is full")
	_touch(0, above_boost, false)

	# Auto accelerate holds the throttle; Brake lets it go.
	t.call("_process", 1.0 / 60.0)
	ok(Input.is_action_pressed(InputSetup.THROTTLE) and is_equal_approx(Input.get_action_strength(InputSetup.THROTTLE), 1.0), "auto accelerate holds full throttle")
	var brake: Rect2 = t.call("button_rect", "brake")
	_touch(3, brake.get_center(), true)
	t.call("_process", 1.0 / 60.0)
	ok(Input.is_action_pressed(InputSetup.BRAKE), "Brake pressed")
	ok(not Input.is_action_pressed(InputSetup.THROTTLE), "throttle let go while braking")
	_touch(3, brake.get_center(), false)
	t.call("_process", 1.0 / 60.0)
	ok(Input.is_action_pressed(InputSetup.THROTTLE), "throttle back after braking")

	# Multi touch: steer with one thumb, hold Drift, tap Boost.
	var zone: Rect2 = t.call("steer_zone")
	var thumb := zone.get_center()
	var drift: Rect2 = t.call("button_rect", "drift")
	_touch(0, thumb, true)
	_drag(0, thumb + Vector2(40.0 * d, 0.0), Vector2(40.0 * d, 0.0))
	_touch(1, drift.get_center(), true)
	for i in 20:
		t.call("_process", 1.0 / 60.0)
	ok(Input.is_action_pressed(InputSetup.HANDBRAKE), "Drift held with a second finger")
	ok(Input.get_action_strength(InputSetup.STEER_RIGHT) > 0.5, "steering right while Drift is held (%.2f)" % Input.get_action_strength(InputSetup.STEER_RIGHT))
	ok(not Input.is_action_pressed(InputSetup.STEER_LEFT), "not steering left at the same time")
	_touch(2, boost.get_center() + Vector2(20.0, -20.0), true)
	ok(Input.is_action_pressed(InputSetup.BOOST), "Boost tapped with a third finger")
	ok(Input.is_action_pressed(InputSetup.HANDBRAKE), "Drift still held during the Boost tap")
	_touch(2, boost.get_center(), false)
	t.call("_process", 1.0 / 60.0)
	ok(not Input.is_action_pressed(InputSetup.BOOST), "Boost let go when its finger lifts")
	ok(Input.is_action_pressed(InputSetup.HANDBRAKE), "Drift still held after Boost lifts")
	ok(Input.get_action_strength(InputSetup.STEER_RIGHT) > 0.5, "still steering after the Boost tap")
	# A second finger landing on the left half does not take over the steering.
	_touch(4, thumb + Vector2(-60.0 * d, 0.0), true)
	t.call("_process", 1.0 / 60.0)
	ok(Input.get_action_strength(InputSetup.STEER_RIGHT) > 0.5, "a stray second thumb does not steal steering")
	_touch(4, thumb, false)
	# Two fingers on one button: it holds until both lift.
	_touch(5, drift.position + drift.size * 0.2, true)
	_touch(1, drift.get_center(), false)
	ok(Input.is_action_pressed(InputSetup.HANDBRAKE), "Drift holds while any finger is on it")
	_touch(5, drift.position, false)
	ok(not Input.is_action_pressed(InputSetup.HANDBRAKE), "Drift lets go when the last finger lifts")
	# Steering returns to centre when the thumb lifts.
	_touch(0, thumb, false)
	for i in 30:
		t.call("_process", 1.0 / 60.0)
	ok(not Input.is_action_pressed(InputSetup.STEER_RIGHT) and not Input.is_action_pressed(InputSetup.STEER_LEFT), "steering centres when the thumb lifts")

	# Steering is filtered in time: 30 and 120 frames a second agree.
	_touch(0, thumb, true)
	_drag(0, thumb - Vector2(30.0 * d, 0.0), Vector2(-30.0 * d, 0.0))
	var at30: Array = []
	for i in 9:
		t.call("step_steering", 1.0 / 30.0)
		at30.append(t.call("steer_value"))
	_touch(0, thumb, false)
	for i in 60:
		t.call("step_steering", 1.0 / 60.0)
	ok(is_zero_approx(float(t.call("steer_value"))), "steering back to zero")
	_touch(0, thumb, true)
	_drag(0, thumb - Vector2(30.0 * d, 0.0), Vector2(-30.0 * d, 0.0))
	var worst := 0.0
	for i in 9:
		for k in 4:
			t.call("step_steering", 1.0 / 120.0)
		worst = maxf(worst, absf(float(t.call("steer_value")) - float(at30[i])))
	ok(worst < 0.0001, "touch steering differs by %f between 30 and 120 fps" % worst)
	ok(float(at30[0]) > 0.0 and float(at30[0]) < float(at30[8]), "steering eases in, not a jump")
	ok(float(at30[8]) > 0.4 and float(at30[8]) <= 1.0, "30 dp left steers about half left (%.2f)" % float(at30[8]))
	_touch(0, thumb, false)
	for i in 30:
		t.call("step_steering", 1.0 / 60.0)

	# Skill: hidden until told, then answers; hiding it lets go.
	t.call("set_skill_visible", true)
	var skill: Rect2 = t.call("button_rect", "skill")
	ok(skill.size.x > 0.0, "Skill shown when told")
	_touch(6, skill.get_center(), true)
	ok(Input.is_action_pressed(InputSetup.SKILL), "Skill pressed")
	t.call("set_skill_cooldown", 0.6)
	t.call("set_skill_visible", false)
	ok(not Input.is_action_pressed(InputSetup.SKILL), "hiding Skill lets go of it")
	_touch(6, skill.get_center(), false)

	# Unleash: appears when ready and answers.
	t.call("set_unleash_ready", true)
	var unleash: Rect2 = t.call("button_rect", "unleash")
	ok(unleash.has_point(above_boost), "Unleash appears above Boost")
	_touch(7, unleash.get_center(), true)
	ok(Input.is_action_pressed(InputSetup.UNLEASH), "Unleash pressed when ready")
	t.call("set_unleash_ready", false)
	ok(not Input.is_action_pressed(InputSetup.UNLEASH), "Unleash let go when Charge is spent")
	_touch(7, unleash.get_center(), false)

	# Disabled buttons do not answer.
	t.call("set_enabled", "gadget", false)
	var gadget: Rect2 = t.call("button_rect", "gadget")
	_touch(8, gadget.get_center(), true)
	ok(not Input.is_action_pressed(InputSetup.GADGET), "a disabled Gadget does not answer")
	_touch(8, gadget.get_center(), false)
	t.call("set_enabled", "gadget", true)
	_touch(8, gadget.get_center(), true)
	ok(Input.is_action_pressed(InputSetup.GADGET), "Gadget answers again when enabled")

	# Taps on the right side that miss every button are not steering.
	_touch(9, Vector2(size_dp.x * d * 0.6, size_dp.y * d * 0.3), true)
	t.call("_process", 1.0 / 60.0)
	ok(not Input.is_action_pressed(InputSetup.STEER_LEFT) and not Input.is_action_pressed(InputSetup.STEER_RIGHT), "the right half does not steer")
	_touch(9, Vector2.ZERO, false)

	# Leaving lets go of everything it held (Gadget is still held, throttle by auto accelerate).
	_touch(0, thumb, true)
	_drag(0, thumb + Vector2(50.0 * d, 0.0), Vector2(50.0 * d, 0.0))
	t.call("_process", 0.1)
	ok(Input.is_action_pressed(InputSetup.STEER_RIGHT), "steering before leaving")
	_free()
	for action: String in [InputSetup.GADGET, InputSetup.THROTTLE, InputSetup.STEER_RIGHT, InputSetup.STEER_LEFT]:
		ok(not Input.is_action_pressed(action), "%s let go on exit" % action)

	# Auto accelerate off: no throttle until the Go button is held.
	await _make(size_dp, d, [0.0, 0.0, 0.0, 0.0], false)
	t.call("_process", 1.0 / 60.0)
	ok(not Input.is_action_pressed(InputSetup.THROTTLE), "no throttle without auto accelerate")
	var go: Rect2 = t.call("button_rect", "throttle")
	_touch(0, go.get_center(), true)
	ok(Input.is_action_pressed(InputSetup.THROTTLE), "Go button drives")
	_touch(0, go.get_center(), false)
	ok(not Input.is_action_pressed(InputSetup.THROTTLE), "Go let go")
	_free()

	# Tilt: touches on the left do not steer.
	await _make(size_dp, d, [0.0, 0.0, 0.0, 0.0], true)
	t.set("tilt", true)
	var c: Vector2 = (t.call("steer_zone") as Rect2).get_center()
	_touch(0, c, true)
	_drag(0, c + Vector2(60.0 * d, 0.0), Vector2(60.0 * d, 0.0))
	t.call("step_steering", 0.2)
	ok(is_zero_approx(float(t.call("steer_value"))), "tilt mode ignores the steering thumb (no accelerometer here reads level)")
	_touch(0, Vector2.ZERO, false)
	_free()


# --- Screenshots (windowed) ------------------------------------------------------------

## name: [size dp, px per dp, insets dp]
const SHOTS := {
	"tall_phone": [Vector2(412, 915), 2.0, [0.0, 36.0, 0.0, 24.0]],
	"wide_phone": [Vector2(915, 412), 2.0, [36.0, 0.0, 36.0, 20.0]],
	"tablet": [Vector2(1280, 800), 1.5, [0.0, 24.0, 0.0, 16.0]],
}


func _shots() -> void:
	var dir := ProjectSettings.globalize_path("res://").path_join("build-hands")
	DirAccess.make_dir_recursive_absolute(dir)
	if not FileAccess.file_exists(dir.path_join(".gdignore")):
		FileAccess.open(dir.path_join(".gdignore"), FileAccess.WRITE).store_string("")
	var n := 0
	for name: String in SHOTS:
		var spec: Array = SHOTS[name]
		for extra in [false, true]:
			var size_dp: Vector2 = spec[0]
			var d: float = spec[1]
			vp = SubViewport.new()
			vp.size = Vector2i(roundi(size_dp.x * d), roundi(size_dp.y * d))
			vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			vp.msaa_2d = Viewport.MSAA_4X
			root.add_child(vp)
			vp.add_child(_backdrop(Vector2(vp.size), spec[2], d))
			t = Touch.new()
			t.use_settings = false
			t.dp_override = d
			t.insets_override = spec[2]
			t.force_visible = true
			vp.add_child(t)
			await process_frame
			if extra:
				t.call("set_skill_visible", true)
				t.call("set_skill_cooldown", 0.35)
				t.call("set_unleash_ready", true)
				t.call("set_enabled", "gadget", false)
				var zone: Rect2 = t.call("steer_zone")
				var thumb := Vector2(zone.position.x + 150.0 * d, zone.end.y - 110.0 * d)
				_touch(0, thumb, true)
				_drag(0, thumb + Vector2(-34.0 * d, 0.0), Vector2(-34.0 * d, 0.0))
				_touch(1, (t.call("button_rect", "drift") as Rect2).get_center(), true)
			for i in 12:
				t.call("_process", 1.0 / 60.0)
				await process_frame
			await RenderingServer.frame_post_draw
			var file := dir.path_join("touch_%s_%s.png" % [name, "skill_unleash" if extra else "plain"])
			vp.get_texture().get_image().save_png(file)
			n += 1
			t.call("release_all")
			_free_shot()
	print("TOUCH SHOTS %d files in %s" % [n, dir])


func _free_shot() -> void:
	root.remove_child(vp)
	vp.free()
	vp = null
	t = null


## A stand in for the race behind the buttons: bright sky, dark road, lane lines,
## and the notch and home bar of the insets drawn in black.
func _backdrop(px: Vector2, insets: Array, d: float) -> Control:
	var c := Control.new()
	c.size = px
	c.draw.connect(func() -> void:
		var horizon := px.y * 0.42
		c.draw_rect(Rect2(0, 0, px.x, horizon), Color(0.62, 0.72, 0.82))
		c.draw_rect(Rect2(0, horizon, px.x, px.y - horizon), Color(0.20, 0.21, 0.23))
		var mid := px.x * 0.5
		c.draw_colored_polygon(PackedVector2Array([Vector2(mid - 30.0 * d, horizon), Vector2(mid + 30.0 * d, horizon),
				Vector2(px.x * 0.98, px.y), Vector2(px.x * 0.02, px.y)]), Color(0.30, 0.31, 0.33))
		for k in 6:
			var y0 := horizon + (px.y - horizon) * (k / 6.0)
			var y1 := y0 + (px.y - horizon) / 14.0
			c.draw_line(Vector2(mid, y0), Vector2(mid, y1), Color(0.93, 0.9, 0.8), (2.0 + k * 1.5) * d)
		c.draw_rect(Rect2(mid - 26.0 * d, px.y * 0.62, 52.0 * d, 30.0 * d), Color(0.85, 0.35, 0.12))
		var l: float = insets[0] * d
		var tp: float = insets[1] * d
		var r: float = insets[2] * d
		var b: float = insets[3] * d
		if tp > 0.0:
			c.draw_rect(Rect2(mid - 60.0 * d, 0, 120.0 * d, tp), Color(0, 0, 0))
		if l > 0.0:
			c.draw_rect(Rect2(0, px.y * 0.5 - 60.0 * d, l, 120.0 * d), Color(0, 0, 0))
		if r > 0.0:
			c.draw_rect(Rect2(px.x - r, 0, r, px.y), Color(0, 0, 0, 0.25))
		if b > 0.0:
			c.draw_rect(Rect2(mid - 70.0 * d, px.y - b * 0.5 - 2.0 * d, 140.0 * d, 4.0 * d), Color(1, 1, 1, 0.8)))
	return c
