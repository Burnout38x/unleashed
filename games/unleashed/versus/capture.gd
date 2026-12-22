extends SceneTree
# needs-window
## Captures of the versus setup (phone and desktop shapes), the join screen and a two player
## split screen race into build-versus/ at the project root, and one measurement of split
## screen frame time and draw calls for 2 and 4 views. Needs a window and a quiet Mac.
## Run: godot --path <project> --script res://games/unleashed/versus/capture.gd
## Prints "frame 2 views: ..." lines, then CAPTURE DONE (or CAPTURE FAIL <why>).

const MenuApp := preload("res://games/unleashed/ui/menus/menu_app.gd")
const Host := preload("res://games/unleashed/ui/versus/screen_host.gd")
const Race := preload("res://games/unleashed/race/race.gd")
const Manager := preload("res://games/unleashed/race/race_manager.gd")
const LocalPlay := preload("res://games/unleashed/local/local_play.gd")
const Budget := preload("res://games/unleashed/local/budget.gd")
const Rules := preload("res://games/unleashed/versus/versus_rules.gd")
const OUT := "res://build-versus/"
const MEASURE_FRAMES := 300


func _initialize() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name_: String) -> void:
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var path := ProjectSettings.globalize_path(OUT + name_ + ".png")
	root.get_texture().get_image().save_png(path)
	print("saved " + path)


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("CAPTURE FAIL needs a window")
		quit(1)
		return
	await _menus()
	await _race(2, "side")
	await _race(4, "side")
	print("CAPTURE DONE")
	quit(0)


func _menus() -> void:
	var layer := CanvasLayer.new()
	root.add_child(layer)
	var app := MenuApp.new()
	layer.add_child(app)
	for shape: Array in [["desktop", Vector2i(1600, 900), 0.0, "keys"], ["phone", Vector2i(915, 412), 1.0, "touch"]]:
		MenuApp.dp_override = shape[2]
		DisplayServer.window_set_size(shape[1])
		app.set("input_kind", shape[3])
		await _frames(8)
		app.call("_arrange")
		var hub: Control = Host.open(app, "versus")
		await _frames(6)
		await _shot("versus_hub_" + shape[0])
		var setup: Control = Host.open(app, "versus_setup", {"class": "phone" if shape[0] == "phone" else "desktop"})
		await _frames(8)
		await _shot("versus_setup_" + shape[0])
		var local: Control = Host.open(app, "local", {"class": "tablet" if shape[0] == "phone" else "desktop"})
		await _frames(4)
		var j: RefCounted = local.get("join")
		j.press_pad(0, JOY_BUTTON_A)
		j.press_key(KEY_UP)
		local.call("_refresh")
		await _frames(6)
		await _shot("local_join_" + shape[0])
		app.call("back")
		app.call("back")
		app.call("back")
		for s in [hub, setup, local]:
			if is_instance_valid(s):
				s.queue_free()
		(app.get("_stack") as Array).clear()
	MenuApp.dp_override = 0.0
	layer.queue_free()
	await _frames(2)


func _race(n: int, style: String) -> void:
	DisplayServer.window_set_size(Vector2i(1600, 900))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	await _frames(10)
	var players := []
	var devices := ["pad:0", "pad:1", "keys_left", "keys_right"]
	for i in n:
		players.append({"slot": "p%d" % (i + 1), "device": devices[i]})
	var cfg := LocalPlay.config(players, ["blade", "arc", "lumen", "rook"], {"split": style, "laps": 3}, Budget.DESKTOP)
	cfg["intro"] = false
	var race: Node = Race.start(cfg)
	root.add_child(race)
	var m: Node = race.get("manager")
	var waited := 0
	while str(m.get("state")) != Manager.RACING and waited < 900:
		await process_frame
		waited += 1
	# Computer drivers take the wheels so the cars spread out and the whole field is in use.
	for i in n:
		race.call("take_over", "p%d" % (i + 1))
	var views: Array = race.get("views")
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	for v: Dictionary in views:
		RenderingServer.viewport_set_measure_render_time((v["viewport"] as Viewport).get_viewport_rid(), true)
	await _frames(240)
	var times := PackedFloat64Array()
	var last := Time.get_ticks_usec()
	for i in MEASURE_FRAMES:
		await process_frame
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
	times.sort()
	var sum := 0.0
	for t in times:
		sum += t
	var calls := []
	for v: Dictionary in views:
		var rid := (v["viewport"] as Viewport).get_viewport_rid()
		calls.append(RenderingServer.viewport_get_render_info(rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME))
	print("frame %d views: mean %.2f ms, median %.2f ms, p95 %.2f ms, worst %.2f ms over %d frames; draw calls a view %s; window %s; %s %s" % [
			n, sum / times.size(), times[times.size() / 2], times[int(times.size() * 0.95)], times[times.size() - 1], times.size(),
			str(calls), str(root.size), RenderingServer.get_video_adapter_name(), str(Engine.get_frames_per_second())])
	var cpu_ms := 0.0
	var gpu_ms := 0.0
	for v: Dictionary in views:
		var rid := (v["viewport"] as Viewport).get_viewport_rid()
		cpu_ms += RenderingServer.viewport_get_measured_render_time_cpu(rid)
		gpu_ms += RenderingServer.viewport_get_measured_render_time_gpu(rid)
	print("  breakdown %d views: process %.2f ms, physics %.2f ms, render cpu of the views %.2f ms, gpu of the views %.2f ms, load %s" % [
			n, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			cpu_ms, gpu_ms, OS.get_environment("LOAD")])
	# The shot is of a normal race: the computer drivers hand the wheels back first.
	for i in n:
		race.call("hand_back", "p%d" % (i + 1))
	await _frames(30)
	await _shot("local_race_%d_players" % n)
	race.queue_free()
	await _frames(10)
