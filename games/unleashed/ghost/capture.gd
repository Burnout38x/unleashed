extends SceneTree
# needs-window
## Captures into build-ghost/ at the project root: a ghost on track in a Time attack race, and the
## Daily Run card (card, and result) at a desktop and a phone landscape shape.
## Run: godot --path <project> --resolution 1280x720 --script res://games/unleashed/ghost/capture.gd

const Race := preload("res://games/unleashed/race/race.gd")
const Manager := preload("res://games/unleashed/race/race_manager.gd")
const Session := preload("res://games/unleashed/ghost/ghost_session.gd")
const Store := preload("res://games/unleashed/ghost/ghost_store.gd")
const Data := preload("res://games/unleashed/ghost/ghost_data.gd")
const Medal := preload("res://games/unleashed/ghost/medal_ghost.gd")
const MenuApp := preload("res://games/unleashed/ui/menus/menu_app.gd")
const Host := preload("res://games/unleashed/ui/versus/screen_host.gd")
const DailyRun := preload("res://games/unleashed/daily/daily_run.gd")
const Cal := preload("res://games/unleashed/calendar/calendar.gd")
const OUT := "res://build-ghost/"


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
	await _cards()
	await _ghost()
	print("CAPTURE DONE")
	quit(0)


func _cards() -> void:
	var layer := CanvasLayer.new()
	root.add_child(layer)
	var app := MenuApp.new()
	layer.add_child(app)
	var day := 20800
	var ev := DailyRun.event(day)
	for shape: Array in [["desktop", Vector2i(1600, 900)], ["phone", Vector2i(915, 412)]]:
		MenuApp.dp_override = 1.0
		DisplayServer.window_set_size(shape[1])
		await _frames(6)
		app.call("_arrange")
		if (app.get("_stack") as Array).is_empty():
			Host.open(app, "versus")
			await _frames(2)
		var profile := {"daily": {"date": "", "done": [], "run_date": ""}, "calendar": Cal.new_state()}
		var unix := Cal.unix_from_date(2026, 12, 15, 16, 48)
		Host.open(app, "daily", {"profile": profile, "unix": unix, "day": day})
		await _frames(8)
		await _shot("daily_card_" + shape[0])
		app.call("back")
		profile["daily"]["run_date"] = ev["date"]
		Host.open(app, "daily", {"profile": profile, "unix": unix, "day": day, "pay": {"paid": true, "coins": 500, "embers": 10}})
		await _frames(8)
		await _shot("daily_result_" + shape[0])
		app.call("back")
	MenuApp.dp_override = 0.0
	layer.queue_free()
	await _frames(2)


func _ghost() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 720))
	await _frames(6)
	Store.memory_only = true
	var cfg := {"mode": "time_attack", "track": "saltline", "difficulty": "pro", "player_car": "blade", "ghost_force": true, "intro": false}
	var race: Node = Race.start(cfg)
	root.add_child(race)
	var m: Node = race.get("manager")
	# A "best" ghost a little under the Silver pace beside the next medal's.
	var track: Object = m.get("track")
	var times: Dictionary = m.call("medal_times")
	var best := Medal.build(track, float(times["unleashed"]) / 3.0, "ghost-saltline-fwd-day", "arc")
	Store.save_if_best(best)
	var sess: Node = Session.attach(race)
	await _frames(3)
	while str(m.get("state")) != Manager.RACING:
		await process_frame
	race.call("take_over", "p1")
	# Shoot when a ghost is 8 to 30 m ahead and on screen.
	var cam: Camera3D = race.get("camera")
	var me: Node3D = (m.get("player") as RefCounted).get("node")
	var taken := false
	for _i in 1800:
		await process_frame
		# Hold the first ghost about 16 m ahead, as if it were this driver's own best a moment ahead.
		if float(me.get("speed")) > 25.0:
			var g0: Node3D = (sess.get("players") as Array)[0]
			var gap := g0.global_position.distance_to(me.global_position)
			sess.set("lead_s", float(sess.get("lead_s")) + (-0.02 if gap > 18.0 else (0.02 if gap < 14.0 else 0.0)))
		for g: Node3D in sess.get("players"):
			var d := g.global_position.distance_to(me.global_position)
			var at := cam.unproject_position(g.global_position)
			if g.visible and float(me.get("speed")) > 25.0 and d > 8.0 and d < 30.0 and not cam.is_position_behind(g.global_position) and at.x > 200 and at.x < 1080 and at.y > 250 and at.y < 650:
				taken = true
		if taken:
			break
	print("ghost in view: %s" % str(taken))
	await _shot("ghost_on_track")
	race.queue_free()
	Store.erase("ghost-saltline-fwd-day")
	await _frames(3)
