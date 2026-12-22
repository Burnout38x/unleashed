extends SceneTree
# needs-window
## The race screens on the style system (S3): the race display and the results
## screen, at 1600x900, 915x412 and 412x915, in single view and 2 player split.
## Checks: every control draws with one of the two game fonts at a size in the
## type scale; every label that shows a number uses tabular figures; no block of
## either screen overlaps another or leaves the safe area; text contrast against
## its plate (worst case, over bright sky; a haloed label against its halo)
## reaches the system's minimum, and the same measured on the pixels of the
## display drawn over a white field, a black field and the race; the display
## covers under 12% of a 1600x900 view; targets
## are 48 dp or more; one primary button; the checker's live rules find nothing;
## freeing a screen and then resizing the window leaves no dead connection.
## Needs a window (run without --headless). Captures go to build-raceui/.
## Final line:
##   RACEUI PASS <n> checks     (exit 0)
##   RACEUI FAIL <reason>       (exit 1)
## Run: godot --path <project> --script res://games/unleashed/tests/race_ui_test.gd

const Race := preload("res://games/unleashed/race/race.gd")
const Manager := preload("res://games/unleashed/race/race_manager.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const Results := preload("res://games/unleashed/ui/results.gd")
const Checker := preload("res://games/unleashed/quality/checker.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const Th := preload("res://games/unleashed/style/theme.gd")
const OUT_DIR := "res://build-raceui/"
const SHAPES := {"wide": Vector2i(1600, 900), "phone_land": Vector2i(915, 412), "phone_port": Vector2i(412, 915)}
const DEVICES := ["keys_left", "keys_right"]

var checks := 0
var failed := ""
var shots: Array = []


func _initialize() -> void:
	InputSetup.ensure_actions()
	DisplayServer.window_set_size(Vector2i(1600, 900))
	_run.call_deferred()


func _check(ok: bool, sentence: String, detail: String = "") -> bool:
	if not failed.is_empty():
		return false
	checks += 1
	print("%s %s%s" % ["ok  " if ok else "FAIL", sentence, (" (" + detail + ")") if not detail.is_empty() else ""])
	if not ok:
		failed = sentence + ((": " + detail) if not detail.is_empty() else "")
	return ok


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _until(cond: Callable, frames: int) -> bool:
	for i in frames:
		if cond.call():
			return true
		await process_frame
	return cond.call()


func _shot(name_: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var path := ProjectSettings.globalize_path(OUT_DIR + name_ + ".png")
	img.save_png(path)
	shots.append(path)


## A window of 800x360 dp at this screen's real density (a phone held sideways).
func _sideways_px() -> Vector2i:
	var ppd := maxf(float(DisplayServer.screen_get_dpi()) / 160.0, 0.5)
	return Vector2i(roundi(800.0 * ppd), roundi(360.0 * ppd))


func _resize(shape: String) -> void:
	DisplayServer.window_set_size(SHAPES[shape])
	await _frames(8)


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("RACEUI FAIL needs a window: run without --headless")
		quit(1)
		return
	await _frames(3)
	var baseline := _live_connections()
	await _hud_checks()
	if failed.is_empty():
		await _legibility_checks()
	if failed.is_empty():
		await _results_checks()
	if failed.is_empty():
		await _split_checks()
	if failed.is_empty():
		await _free_checks(baseline)
	Events.reset()
	print("captures: " + ", ".join(shots))
	if failed.is_empty():
		print("RACEUI PASS %d checks" % checks)
		quit(0)
	else:
		print("RACEUI FAIL %s" % failed)
		quit(1)


# --- The race display ------------------------------------------------------------------

func _start_race(config: Dictionary) -> Node:
	var race: Node = Race.start(config)
	root.add_child(race)
	var m: Node = race.get("manager")
	await _until(func() -> bool: return m.get("state") == Manager.RACING, 900)
	await _frames(30)
	return race


func _hud_checks() -> void:
	var race := await _start_race({"mode": "circuit", "laps": 2, "grid": 6, "rail_paces": [0.8, 0.78, 0.76, 0.74, 0.72]})
	var hud: Node = race.get("hud")
	var m: Node = race.get("manager")
	m.call("place_on_line", "p1", 60.0, 20.0)
	hud.set("_marked", true)
	for shape: String in SHAPES:
		await _resize(shape)
		await _frames(30)
		var tag := "display at %s" % shape
		_screen_checks(hud.get("root") as Control, tag)
		_blocks_inside(hud, tag)
		var text_dp: float = hud.call("smallest_text_dp")
		var target_dp: float = hud.call("smallest_target_dp")
		_check(text_dp >= 11.99 and target_dp >= 47.99, "%s: text 12 dp or more and buttons 48 dp or more" % tag,
				"text %.1f dp, buttons %.1f dp" % [text_dp, target_dp])
		await _shot("hud_%s" % shape)
		if shape == "wide":
			_check(is_equal_approx((hud.get("_count_ring") as Control).size.x, 104.0),
					"desktop keeps the 104 dp countdown ring", str((hud.get("_count_ring") as Control).size))
	# A phone held sideways at its real dp size (800x360 dp): the ring a step smaller.
	DisplayServer.window_set_size(_sideways_px())
	await _frames(30)
	_check(is_equal_approx((hud.get("_count_ring") as Control).size.x, 88.0),
			"a phone held sideways draws the countdown ring 88 dp", str((hud.get("_count_ring") as Control).size))
	_check(float(hud.call("smallest_target_dp")) >= 47.99 and float(hud.call("smallest_text_dp")) >= 11.99,
			"sideways: text 12 dp or more and buttons 48 dp or more")
	hud.set("_marked", false)
	race.queue_free()
	await _frames(5)


## Every block of the display is inside the safe area and none overlaps another.
func _blocks_inside(hud: Node, tag: String) -> void:
	var blocks: Dictionary = hud.call("block_rects")
	var vp := Vector2(get_root().get_visible_rect().size)
	var margin: float = float(hud.call("_margin")) * float(hud.get("ui_scale"))
	var safe := Rect2(Vector2(margin, margin), vp - Vector2(margin, margin) * 2.0).grow(1.0)
	var problem := ""
	var names := blocks.keys()
	for i in names.size():
		var a: Rect2 = blocks[names[i]]
		if not safe.encloses(a):
			problem = "%s %s leaves the safe area (%s in %s)" % [tag, names[i], str(a), str(safe)]
		for j in range(i + 1, names.size()):
			if a.intersects(blocks[names[j]]):
				problem = "%s: %s %s and %s %s overlap" % [tag, names[i], str(a), names[j], str(blocks[names[j]])]
	_check(problem.is_empty(), "%s: no block overlaps another or leaves the safe area (%s)" % [tag, ", ".join(names)], problem)
	_clear_of_car(hud, blocks, tag)


## The car sits in the middle of the view a third of the way up: no block but
## the short centre calls covers 30% to 70% across and 45% to 90% down.
func _clear_of_car(hud: Node, blocks: Dictionary, tag: String) -> void:
	var zone: Rect2 = hud.call("clear_zone_rect")
	var over := []
	for n: String in blocks:
		if n != "Calls" and (blocks[n] as Rect2).intersects(zone):
			over.append("%s %s" % [n, str(blocks[n])])
	_check(over.is_empty(), "%s: nothing covers the car and the road ahead (%s, dash %s)" % [tag, str(zone), str(hud.get("dash_place"))], ", ".join(over))


# --- Glass: legibility measured on the pixels, and the covered area ----------------------------

## The race display's covered area at 1600x900 before the glass redesign
## (block_rects of the plate design, measured the same way: the blocks that
## stay up in a six car circuit race, no objective).
const COVERED_BEFORE := 0.223
## The most of the view the display may cover now.
const COVERED_MAX := 0.12


## Every label's glyphs against the pixels round them, measured in the frame:
## the display is drawn over a pure white field, a pure black field and the
## race itself, then drawn again with every glyph's ink hidden (outline and
## shadow kept); the pixels that change are the glyphs. Their luminance is
## held against the bright side (80th percentile) of a ring 2 pixels wide
## round them: at least 4.5 to 1 for text and 3 to 1 for figures 30 dp and up.
func _legibility_checks() -> void:
	await _resize("wide")
	var race := await _start_race({"mode": "circuit", "laps": 2, "grid": 6, "rail_paces": [0.8, 0.78, 0.76, 0.74, 0.72]})
	var hud: Node = race.get("hud")
	var m: Node = race.get("manager")
	m.call("place_on_line", "p1", 60.0, 20.0)
	await _frames(20)
	var share: float = hud.call("covered_share")
	_check(share < COVERED_MAX, "the display covers under %d%% of a 1600x900 view (it covered %.1f%%)" % [roundi(COVERED_MAX * 100.0), COVERED_BEFORE * 100.0],
			"%.1f%% now: %s" % [share * 100.0, str((hud.call("block_rects") as Dictionary).values().map(func(r: Rect2) -> String: return "%dx%d" % [r.size.x, r.size.y]))])
	# Everything that can show at once: an objective, the split times, Unleash ready.
	var meter: Control = hud.get("charge_meter")
	hud.call("show_splits", 1.0)
	await _frames(3)
	hud.set_process(false)
	(hud.get("_objective") as Label).text = "Protect the pod · hits 1 of 3\nBeat Vex · heats 1-0"
	(hud.get("_objective_box") as Control).visible = true
	(hud.get("_splits") as Control).modulate.a = 1.0
	if meter != null:
		meter.set_process(false)
		meter.set("_car", null)
		meter.set("shown_cells", 3.0)
		meter.set("state", "ready")
		meter.call("_process", 0.0)
	hud.call("_arrange")
	await _frames(3)
	hud.call("_arrange")
	await _frames(3)
	var layer := CanvasLayer.new()
	layer.layer = 5
	var field := ColorRect.new()
	field.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(field)
	root.add_child(layer)
	var glass_script: Script = load("res://games/unleashed/ui/hud/glass.gd")
	for ground: Array in [["white field", Color(1, 1, 1), "light", "wide"], ["white field", Color(1, 1, 1), "standard", "wide"],
			["black field", Color(0, 0, 0), "standard", "wide"], ["race frame", Color(0, 0, 0, 0), "standard", "wide"],
			["white field", Color(1, 1, 1), "standard", "phone_land"], ["black field", Color(0, 0, 0), "light", "phone_land"]]:
		if Vector2i(DisplayServer.window_get_size()) != SHAPES[ground[3]]:
			DisplayServer.window_set_size(SHAPES[ground[3]])
			await _frames(8)
			hud.call("_arrange")
			await _frames(2)
			hud.call("_arrange")
		field.color = ground[1]
		field.visible = (ground[1] as Color).a > 0.0
		glass_script.set("force_opacity", ground[2])
		glass_script.call("restyle_tree", hud.get("root"))
		await _frames(4)
		var worst: Dictionary = await _glyph_contrast(hud.get("root") as Control)
		var tag := "over a %s (%s glass, %s)" % [ground[0], ground[2], ground[3]]
		await _shot("legibility_%s_%s_%s" % [str(ground[0]).replace(" ", "_"), ground[2], ground[3]])
		_check(worst["fails"].is_empty() and int(worst["count"]) >= 12,
				"the display's text keeps its contrast %s: %d labels, lowest text %.1f:1, lowest figure %.1f:1" % [tag, worst["count"], worst["text"], worst["figure"]],
				", ".join(worst["fails"]))
	glass_script.set("force_opacity", "")
	glass_script.call("restyle_tree", hud.get("root"))
	layer.queue_free()
	if meter != null:
		meter.set_process(true)
	hud.set_process(true)
	race.queue_free()
	await _frames(5)


func _capture() -> Image:
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


## Measures every shown label (see _legibility_checks): {count, text, figure, fails}.
func _glyph_contrast(screen: Control) -> Dictionary:
	var labels: Array = []
	for n: Node in _all(screen, []):
		if n is Label and (n as Label).is_visible_in_tree() and not (n as Label).text.strip_edges().is_empty():
			labels.append(n)
	var a := await _capture()
	var inks := {}
	for l: Label in labels:
		var ink: Color = l.get_theme_color("font_color")
		inks[l] = ink
		l.add_theme_color_override("font_color", Color(ink, 0.0))
	await _frames(2)
	var b := await _capture()
	for l: Label in labels:
		l.add_theme_color_override("font_color", inks[l])
	await _frames(1)
	var out := {"count": 0, "text": INF, "figure": INF, "fails": []}
	var bounds := Rect2i(Vector2i.ZERO, a.get_size())
	for l: Label in labels:
		# Canvas units to the captured image's pixels (the window's own stretch included).
		var xf := root.get_final_transform() * l.get_global_transform_with_canvas()
		var r := Rect2i(Rect2(xf.origin, l.size * xf.get_scale())).intersection(bounds)
		if r.size.x < 2 or r.size.y < 2:
			continue
		var mask := {}
		var lum_a := {}
		var top := 0.0
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				var ca := a.get_pixel(x, y)
				var cb := b.get_pixel(x, y)
				var d := maxf(absf(ca.r - cb.r), maxf(absf(ca.g - cb.g), absf(ca.b - cb.b)))
				if d > 0.15:
					mask[Vector2i(x, y)] = d
					top = maxf(top, d)
		if mask.size() < 6:
			continue
		var core: Array = []
		for p: Vector2i in mask:
			if float(mask[p]) >= top * 0.6:
				core.append(T.luminance(a.get_pixel(p.x, p.y)))
		var ring: Array = []
		var seen := {}
		for p: Vector2i in mask:
			for dy in range(-2, 3):
				for dx in range(-2, 3):
					var q := p + Vector2i(dx, dy)
					if mask.has(q) or seen.has(q) or not bounds.has_point(q):
						continue
					seen[q] = true
					ring.append(T.luminance(a.get_pixel(q.x, q.y)))
		core.sort()
		ring.sort()
		var glyph: float = core[core.size() / 2]
		var light_ink := glyph >= float(ring[ring.size() / 2])
		var round_: float = ring[int((ring.size() - 1) * (0.8 if light_ink else 0.2))]
		var ratio := (maxf(glyph, round_) + 0.05) / (minf(glyph, round_) + 0.05)
		var size := l.get_theme_font_size("font_size")
		var need := 3.0 if size >= 30 else 4.5
		out["count"] = int(out["count"]) + 1
		if size >= 30:
			out["figure"] = minf(float(out["figure"]), ratio)
		else:
			out["text"] = minf(float(out["text"]), ratio)
		if ratio < need:
			(out["fails"] as Array).append("%s %.1f:1" % [l.text.left(24), ratio])
	return out


# --- Shared screen checks ----------------------------------------------------------------

func _all(n: Node, out: Array) -> Array:
	out.append(n)
	for c in n.get_children():
		_all(c, out)
	return out


## Fonts, sizes, tabular numbers, contrast and the live style rules for one screen's root.
func _screen_checks(screen: Control, tag: String) -> void:
	# The Charge meter is checked with the rest (its words sit on its own plate).
	var meter: CanvasItem = null
	var meter_was := false
	var tnum := TextServerManager.get_primary_interface().name_to_tag("tnum")
	var bad_font := []
	var bad_size := []
	var bad_number := []
	var bad_contrast := []
	for n: Node in _all(screen, []):
		if not (n is Label or n is Button) or not (n as CanvasItem).is_visible_in_tree():
			continue
		var c := n as Control
		var text: String = c.get("text")
		if text.strip_edges().is_empty():
			continue
		var font := c.get_theme_font("font")
		var size := c.get_theme_font_size("font_size")
		if not Th.is_style_font(font):
			bad_font.append(text)
		if not T.is_type_size(size):
			bad_size.append("%s %d" % [text, size])
		if n is Label and _has_digit(text) and not n.has_meta("plain_name"):
			var tabular := font is FontVariation and (font as FontVariation).opentype_features.has(tnum)
			if not tabular:
				bad_number.append(text)
		if n is Label:
			var ink: Color = c.get_theme_color("font_color")
			var ground := _with_halo(c, _ground_of(c))
			var need := 3.0 if size >= 30 else 4.5
			var ratio := T.contrast(ink, ground)
			if ratio < need:
				bad_contrast.append("%s %.1f:1" % [text, ratio])
	_check(bad_font.is_empty(), "%s: every control uses one of the two game fonts" % tag, str(bad_font))
	_check(bad_size.is_empty(), "%s: every text size is in the type scale" % tag, str(bad_size))
	_check(bad_number.is_empty(), "%s: every label with a number uses tabular figures" % tag, str(bad_number))
	_check(bad_contrast.is_empty(), "%s: text contrast against its plate reaches the minimum over bright sky" % tag, str(bad_contrast))
	var checker := Checker.new()
	checker.strict_all = true
	checker.check_tree(screen, "race_ui_test", 1.0, false)
	var found := []
	for p: Dictionary in checker.problems:
		found.append("%s %s %s" % [p["node"], p["rule"], p["detail"]])
	if meter != null:
		meter.visible = meter_was
	_check(found.is_empty(), "%s: the style checker's live rules find nothing" % tag, "; ".join(found.slice(0, 4)))


static func _has_digit(s: String) -> bool:
	for i in s.length():
		if s.unicode_at(i) >= 48 and s.unicode_at(i) <= 57:
			return true
	return false


## The ground a label is read on, worst case: a see-through plate is taken over white sky.
func _ground_of(c: Control) -> Color:
	var node: Node = c
	while node != null:
		if node is CanvasItem and (node as CanvasItem).has_meta("plate"):
			return _over_sky(T.SCRIM)
		if node is PanelContainer or node is Panel:
			var box := (node as Control).get_theme_stylebox("panel")
			if box is StyleBoxFlat and (box as StyleBoxFlat).draw_center and (box as StyleBoxFlat).bg_color.a > 0.01:
				return _over_sky((box as StyleBoxFlat).bg_color)
		if node is Button:
			var look := (node as Button).get_theme_stylebox("normal")
			if look is StyleBoxFlat and (look as StyleBoxFlat).bg_color.a > 0.01:
				return _over_sky((look as StyleBoxFlat).bg_color)
		node = node.get_parent()
	return Color.WHITE


## A label drawn with a halo (an opaque enough outline round every glyph) is
## read against that outline where it meets the ground: the outline's colour
## over the ground. The pixel measure (_legibility_checks) proves it on screen.
static func _with_halo(c: Control, ground: Color) -> Color:
	if not c.has_meta("halo") or c.get_theme_constant("outline_size") < 1:
		return ground
	var o: Color = c.get_theme_color("font_outline_color")
	return Color(ground.r + (o.r - ground.r) * o.a, ground.g + (o.g - ground.g) * o.a, ground.b + (o.b - ground.b) * o.a, 1.0)


static func _over_sky(plate: Color) -> Color:
	var a := plate.a
	return Color(plate.r * a + (1.0 - a), plate.g * a + (1.0 - a), plate.b * a + (1.0 - a), 1.0)


# --- The results screen ---------------------------------------------------------------------

func _sample(kind: String) -> Dictionary:
	var rows := []
	var names := ["Vex", "P1", "Sable", "Rook", "Lumen", "Cinder"]
	for i in names.size():
		rows.append({"id": names[i].to_lower(), "name": names[i], "place": i + 1, "player": names[i] == "P1",
				"time": 151.402 + i * 3.1, "best_lap": 74.9 + i * 0.4, "laps": 2, "finished": i < 5,
				"eliminated": i == 5, "out_lap": 1})
	var r := {"mode": "circuit", "layout": "circuit", "laps": 3, "difficulty": "pro", "rows": rows, "grid": 6, "place": 2,
			"time": 154.5, "best_lap": 75.3, "stars": [true, true, false], "underdog": 0.25, "loaner": false, "mastery": 38,
			"car": "blade", "unlock_progress": ["Kiln District: 2 of 3 events won"]}
	match kind:
		"mission":
			r["mission"] = {"state": "won", "reason": "target wrecked before the line"}
			r["loaner"] = true
		"time_attack":
			r["mode"] = "time_attack"
			r["board"] = "pure"
			r["medal"] = "silver"
			r["medal_times"] = {"bronze": 90.0, "silver": 80.0, "gold": 74.0, "unleashed": 70.0}
			r.erase("stars")
		"knockout":
			r["mode"] = "knockout"
			r["place"] = 6
	return r


func _results_checks() -> void:
	var screen: Node = Results.new()
	root.add_child(screen)
	var kinds := ["circuit", "mission", "time_attack", "knockout"]
	for shape: String in SHAPES:
		await _resize(shape)
		for kind: String in kinds:
			screen.call("show_results", _sample(kind))
			await _frames(45)
			var tag := "results (%s) at %s" % [kind, shape]
			_screen_checks(screen.get("root") as Control, tag)
			_results_fit(screen, tag)
			_results_all_drivers(screen, tag)
			if not failed.is_empty():
				await _shot("failed_results_%s_%s" % [kind, shape])
				return
			if kind == "circuit":
				await _shot("results_%s" % shape)
			if kind == "mission" and shape == "wide":
				await _shot("results_mission_wide")
			if kind == "time_attack" and shape == "phone_port":
				await _shot("results_time_attack_phone_port")
			if kind == "circuit" and shape == "wide":
				var tall := true
				for b: Button in (screen.get("buttons") as Dictionary).values():
					tall = tall and b.custom_minimum_size.y == float(T.CONTROL_H_LARGE)
				_check(tall, "desktop results keep 56 dp buttons")
	# A phone held sideways at its real dp size (800x360 dp): 48 dp buttons, the panel inside.
	DisplayServer.window_set_size(_sideways_px())
	screen.call("show_results", _sample("circuit"))
	await _frames(45)
	var low := true
	for b: Button in (screen.get("buttons") as Dictionary).values():
		low = low and b.custom_minimum_size.y == float(T.CONTROL_H)
	_check(low, "a phone held sideways gets 48 dp result buttons")
	_screen_checks(screen.get("root") as Control, "results (circuit) sideways")
	_results_fit(screen, "results (circuit) sideways")
	_results_all_drivers(screen, "results (circuit) sideways")
	screen.queue_free()
	await _frames(3)


## Every driver of the grid has a row and each row is whole inside the scroll area and the panel
## (a row cut off by the scroll or the panel counts as clipped).
func _results_all_drivers(screen: Node, tag: String) -> void:
	var rows := (screen.get("_rows") as Control).get_children()
	var drivers := 0
	var clipped := ""
	var view: Control = screen.get("_scroll")
	var panel: Control = screen.get("_panel")
	var vx := view.get_global_transform()
	var visible_rect := Rect2(vx.origin, view.size * vx.get_scale()).grow(1.5)
	var px := panel.get_global_transform()
	var panel_rect := Rect2(px.origin, panel.size * px.get_scale()).grow(1.5)
	for i in rows.size():
		var r := rows[i] as Control
		var rx := r.get_global_transform()
		var rr := Rect2(rx.origin, r.size * rx.get_scale())
		if i > 0:
			drivers += 1
		if not (visible_rect.encloses(rr) and panel_rect.encloses(rr)):
			clipped += " row %d %s" % [i, str(rr)]
	var want := (_sample("circuit")["rows"] as Array).size()
	_check(drivers == want and clipped.is_empty(), "%s: all %d drivers show, none clipped" % [tag, want],
			"%d rows; clipped:%s; scroll %s" % [drivers, clipped, str(visible_rect)])


func _results_fit(screen: Node, tag: String) -> void:
	var panel: Control = screen.get("_panel")
	var xf := panel.get_global_transform()
	var rect := Rect2(xf.origin, panel.size * xf.get_scale())
	var vp := Vector2(get_root().get_visible_rect().size)
	var sc: float = screen.get("ui_scale")
	var margin := (24.0 if minf(vp.x, vp.y) / sc < 600.0 else 48.0) * sc
	# 1.5 dp of slack: text widths are measured in whole pixels.
	var safe := Rect2(Vector2(margin, margin), vp - Vector2(margin, margin) * 2.0).grow(1.5 * sc)
	var buttons: Dictionary = screen.get("buttons")
	var inside := true
	var primary := 0
	var outside := ""
	for b: Button in buttons.values():
		var bx := b.get_global_transform()
		var br := Rect2(bx.origin, b.size * bx.get_scale())
		if not rect.grow(1.0).encloses(br):
			outside += " %s %s" % [b.name, str(br)]
		inside = inside and rect.grow(1.0).encloses(br)
		if b.theme_type_variation == &"ButtonPrimary":
			primary += 1
	_check(safe.encloses(rect) and inside, "%s: the panel and its buttons are inside the safe area" % tag, "%s in %s; outside:%s; body %s, summary %s, scroll %s, bar %s" % [str(rect), str(safe), outside, str((screen.get("_body") as Control).get_combined_minimum_size()),
			str((screen.get("_summary") as Control).get_combined_minimum_size()), str((screen.get("_scroll") as Control).get_combined_minimum_size()),
			str((screen.get("_bar") as Control).get_combined_minimum_size())])
	var pairs := []
	var names := buttons.keys()
	for i in names.size():
		var a := buttons[names[i]] as Button
		for j in range(i + 1, names.size()):
			var b := buttons[names[j]] as Button
			if Rect2(a.get_global_transform().origin, a.size).intersects(Rect2(b.get_global_transform().origin, b.size)):
				pairs.append("%s %s" % [names[i], names[j]])
	var text_dp: float = screen.call("smallest_text_dp")
	var target_dp: float = screen.call("smallest_target_dp")
	_check(primary == 1 and pairs.is_empty() and text_dp >= 11.99 and target_dp >= 47.99,
			"%s: one primary button, buttons apart, text 12 dp or more, buttons 48 dp or more" % tag,
			"primary %d, touching %s, text %.1f, buttons %.1f" % [primary, str(pairs), text_dp, target_dp])


# --- Split screen -------------------------------------------------------------------------------

func _split_checks() -> void:
	await _resize("wide")
	var slots: Array = []
	for i in 2:
		slots.append({"kind": "human", "device": DEVICES[i], "car": "blade", "name": "P%d" % (i + 1)})
	slots.append({"id": "vex", "kind": "rail", "pace": 0.8})
	slots.append({"id": "sable", "kind": "rail", "pace": 0.75})
	var race := await _start_race({"mode": "circuit", "laps": 2, "split": "side", "slots": slots})
	var m: Node = race.get("manager")
	for i in 2:
		m.call("place_on_line", "p%d" % (i + 1), 30.0 + i * 45.0, 20.0)
	await _frames(40)
	var views: Array = race.get("views")
	for v: Dictionary in views:
		var hud: Node = v["hud"]
		_screen_checks(hud.get("root") as Control, "split display %s" % v["id"])
		var blocks: Dictionary = hud.call("block_rects")
		var vs := Vector2((v["viewport"] as SubViewport).size)
		var names := blocks.keys()
		var clash := ""
		for i in names.size():
			var a: Rect2 = blocks[names[i]]
			if a.position.x < -0.5 or a.position.y < -0.5 or a.end.x > vs.x + 0.5 or a.end.y > vs.y + 0.5:
				clash = "%s leaves its view" % names[i]
			for j in range(i + 1, names.size()):
				if a.intersects(blocks[names[j]]):
					clash = "%s and %s overlap" % [names[i], names[j]]
		_check(clash.is_empty(), "split display %s: no block overlaps another or leaves its view" % v["id"], clash)
		_clear_of_car(hud, blocks, "split display %s" % v["id"])
	_check(views.size() < 2 or (views[0]["hud"] as Node).get("view_colour") != (views[1]["hud"] as Node).get("view_colour"),
			"split screen: the two players' displays take different colours")
	await _shot("hud_split_2")
	race.queue_free()
	await _frames(5)


# --- Freeing ----------------------------------------------------------------------------------------

## Connections of the root window's size_changed whose object is gone.
func _live_connections() -> int:
	var n := 0
	for c: Dictionary in get_root().size_changed.get_connections():
		if is_instance_valid((c["callable"] as Callable).get_object()):
			n += 1
	return n


func _dead_connections() -> int:
	var n := 0
	for c: Dictionary in get_root().size_changed.get_connections():
		if not is_instance_valid((c["callable"] as Callable).get_object()):
			n += 1
	return n


func _free_checks(baseline: int) -> void:
	await _resize("wide")
	var race := await _start_race({"mode": "circuit", "laps": 1, "grid": 3, "rail_paces": [0.8, 0.78]})
	var screen: Node = Results.new()
	root.add_child(screen)
	await _frames(3)
	var during := _live_connections()
	race.free()
	screen.free()
	await _frames(3)
	await _resize("phone_land")
	await _resize("phone_port")
	await _resize("wide")
	_check(during > baseline and _dead_connections() == 0 and _live_connections() == baseline,
			"freeing the display and the results screen leaves no connection behind, and resizing the window is quiet",
			"before %d, with screens %d, after %d, dead %d" % [baseline, during, _live_connections(), _dead_connections()])
