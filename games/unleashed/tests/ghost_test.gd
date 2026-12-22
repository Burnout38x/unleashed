extends SceneTree
## Ghost and recorder test (DESIGN.md sections 5, 10, S15), headless. Final line:
##   GHOST PASS <n> checks     (exit 0)
##   GHOST FAIL <reason>       (exit 1)
## Run: godot --headless --path <project> --script res://games/unleashed/tests/ghost_test.gd
##
## 1. The recording format: 12 bytes a sample, quantisation error, interpolation, damaged bytes refused.
## 2. Save and load: a round trip through memory and through a file; the best lap kept; sizes under
##    16 KB (the slot limit) and 20 KB (the slice limit) for the longest lap on every track.
## 3. Medal ghosts: the next medal, a lap that takes exactly the medal's time on the racing line.
## 4. The recorder: off in headless unless asked, the ring and its replay interface, lap
##    recordings, and its cost a frame with 12 cars (printed).
## 5. A real Time attack race: ghosts appear, see through, no collision, fade near the player,
##    and a finished lap is saved and becomes the next race's best ghost.

const Data := preload("res://games/unleashed/ghost/ghost_data.gd")
const Store := preload("res://games/unleashed/ghost/ghost_store.gd")
const Medal := preload("res://games/unleashed/ghost/medal_ghost.gd")
const Player := preload("res://games/unleashed/ghost/ghost_player.gd")
const Session := preload("res://games/unleashed/ghost/ghost_session.gd")
const Recorder := preload("res://games/unleashed/recorder/recorder.gd")
const RaceCar := preload("res://games/unleashed/race/race_car.gd")
const Race := preload("res://games/unleashed/race/race.gd")
const Manager := preload("res://games/unleashed/race/race_manager.gd")
const TrackLoader := preload("res://games/unleashed/track/track_loader.gd")

var checks := 0
var failed := ""


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, sentence: String, detail: String = "") -> bool:
	if not failed.is_empty():
		return false
	checks += 1
	if not ok:
		failed = sentence + ((": " + detail) if not detail.is_empty() else "")
		print("FAIL " + failed)
	return ok


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	Store.memory_only = true
	_format_checks()
	_store_checks()
	_medal_checks()
	await _recorder_checks()
	await _race_checks()
	Store.memory_only = false
	if failed.is_empty():
		print("GHOST PASS %d checks" % checks)
		quit(0)
	else:
		print("GHOST FAIL %s" % failed)
		quit(1)


# A lap round a 400 m circle in `seconds`, 10 samples a second.
func _circle_lap(seconds: float) -> PackedByteArray:
	var buf := PackedByteArray()
	var n := int(seconds * 10.0) + 1
	for i in n:
		var a := TAU * float(i) / float(n - 1)
		var pos := Vector3(400.0 * cos(a), 2.0 + 0.5 * sin(a * 3.0), 400.0 * sin(a))
		Data.append(buf, pos, Basis(Vector3.UP, -a - PI * 0.5) * Basis(Vector3.RIGHT, 0.05))
	return buf


# --- 1. Format ----------------------------------------------------------------

func _format_checks() -> void:
	var samples := _circle_lap(90.0)
	_check(samples.size() == 901 * 12, "a sample is 12 bytes: 90 s at 10 Hz is %d bytes" % samples.size())
	var rec := Data.make("ghost-test", "blade", 90.0, samples)
	var worst := 0.0
	var worst_yaw := 0.0
	for i in 901:
		var a := TAU * float(i) / 900.0
		var want := Vector3(400.0 * cos(a), 2.0 + 0.5 * sin(a * 3.0), 400.0 * sin(a))
		var got: Dictionary = Data.sample(samples, i)
		worst = maxf(worst, (got["pos"] as Vector3).distance_to(want))
		var wy := wrapf(-a - PI * 0.5 - 0.0, -PI, PI)
		worst_yaw = maxf(worst_yaw, absf(angle_difference(float(got["yaw"]), wy)))
	_check(worst < 0.2, "position error under 0.2 m after quantising (worst %.3f m)" % worst)
	_check(worst_yaw < 0.003, "heading error under 0.003 rad (worst %.5f)" % worst_yaw)
	var mid: Dictionary = Data.pose_at(rec, 45.05)
	var a1: Dictionary = Data.sample(samples, 450)
	var a2: Dictionary = Data.sample(samples, 451)
	_check((mid["pos"] as Vector3).distance_to((a1["pos"] as Vector3).lerp(a2["pos"], 0.5)) < 0.01, "poses between two samples are interpolated")
	_check(Data.pose_at(rec, 999.0)["done"] and not Data.pose_at(rec, 10.0)["done"], "past the end the ghost holds its last pose and says done")
	var bytes := Data.to_bytes(rec)
	var back := Data.from_bytes(bytes)
	_check(not back.is_empty() and back["samples"] == samples and is_equal_approx(float(back["lap_time"]), 90.0) and back["car"] == "blade" and back["key"] == "ghost-test", "bytes round trip to the same recording")
	_check(bytes.size() < Data.MAX_BYTES, "a 90 s lap is %d bytes in a file, under 16 KB" % bytes.size())
	var damaged := bytes.duplicate()
	damaged[20] = (damaged[20] + 77) % 256
	_check(Data.from_bytes(damaged).is_empty() and Data.from_bytes(PackedByteArray([1, 2, 3])).is_empty() and Data.from_bytes(bytes.slice(0, 40)).is_empty(), "damaged or short bytes are refused, not half loaded")


# --- 2. The store ---------------------------------------------------------------

func _store_checks() -> void:
	var key := Store.slot_key("saltline", "fwd", "day")
	_check(key == "ghost-saltline-fwd-day", "slot keys read ghost-<place>-<dir>-<light>")
	var slow := Data.make(key, "blade", 70.0, _circle_lap(70.0))
	var fast := Data.make(key, "blade", 62.5, _circle_lap(62.5))
	_check(Store.load_key(key).is_empty(), "no ghost before a lap is saved")
	_check(Store.save_if_best(slow)["saved"] and Store.save_if_best(fast)["saved"], "a first lap and a faster one are saved")
	_check(not Store.save_if_best(slow)["saved"], "a slower lap does not replace the best")
	var got := Store.load_key(key)
	_check(is_equal_approx(float(got["lap_time"]), 62.5) and got["samples"] == fast["samples"], "the best lap loads back as it was saved")
	# A real file round trip, in the longest case: 120 s on every track.
	Store.memory_only = false
	var long := Data.make("ghost-test-file", "blade", 120.0, _circle_lap(120.0))
	var r := Store.save_if_best(long)
	var on_disk := Store.size_of("ghost-test-file")
	var loaded := Store.load_key("ghost-test-file")
	_check(bool(r["saved"]) and on_disk == int(r["bytes"]) and on_disk > 0, "a ghost file is written (%d bytes)" % on_disk)
	_check(not loaded.is_empty() and loaded["samples"] == long["samples"], "and loads back after the round trip through a file")
	_check(on_disk < Data.MAX_BYTES and on_disk < Data.MAGIC_LIMIT, "a 120 s ghost file is %d bytes: under 16 KB and under the slice's 20 KB" % on_disk)
	Store.erase("ghost-test-file")
	_check(Store.load_key("ghost-test-file").is_empty(), "an erased ghost is gone")
	Store.memory_only = true
	_check(Data.to_bytes(Data.make("k", "blade", 1.0, _circle_lap(120.0))).size() < Data.MAX_BYTES, "even uncompressible 120 s laps would fit the 16 KB slot after zstd")


# --- 3. Medal ghosts ------------------------------------------------------------

func _medal_checks() -> void:
	var times := {"bronze": 150.0, "silver": 140.0, "gold": 130.0, "unleashed": 120.0}
	_check(Medal.next_medal(0.0, times) == "bronze", "with no time yet the next medal is Bronze")
	_check(Medal.next_medal(145.0, times) == "silver" and Medal.next_medal(135.0, times) == "gold" and Medal.next_medal(125.0, times) == "unleashed", "the next medal is the first not yet held")
	_check(Medal.next_medal(119.0, times) == "" and Medal.next_medal(150.0, times) == "silver", "a time exactly on a medal holds it, and past Unleashed there is no next")
	for place: String in ["saltline", "lowtide", "grey"]:
		var track: Node3D = TrackLoader.load_track(place)
		root.add_child(track)
		var ref: float = track.call("reference_lap_time")
		for pct: float in [1.0, 1.25]:
			var lap: float = ref * pct
			var rec := Medal.build(track, lap, "ghost-" + place + "-med", "blade")
			var dur := Data.duration(rec)
			_check(dur >= lap - 0.01 and dur < lap + 0.25, "%s medal ghost at %.0f%%: lasts %.2f s for a %.2f s lap" % [place, pct * 100.0, dur, lap])
			var worst := 0.0
			for i in range(0, int(rec["count"]), 7):
				var p: Vector3 = Data.sample(rec["samples"], i)["pos"]
				var s: float = track.call("nearest_s", p, -1.0)
				var on: Vector3 = track.call("race_point_at", s)
				worst = maxf(worst, Vector2(p.x - on.x, p.z - on.z).length())
			_check(worst < 1.5, "%s medal ghost stays on the racing line (worst %.2f m off)" % [place, worst])
			if pct == 1.25:
				_check(Data.to_bytes(rec).size() < Data.MAX_BYTES, "%s: its file is %d bytes, under 16 KB" % [place, Data.to_bytes(rec).size()])
		track.queue_free()


# --- 4. The recorder ------------------------------------------------------------

class FakeManager extends Node:
	var cars: Array = []
	var state := "Racing"
	var clock := 0.0


func _recorder_checks() -> void:
	var race := Node.new()
	root.add_child(race)
	_check(Recorder.attach(race, {}) == null, "the recorder is off in a headless run unless asked")
	var mgr := FakeManager.new()
	race.add_child(mgr)
	race.set_meta("x", 1)
	var holder := Node3D.new()
	race.add_child(holder)
	var cars: Array = []
	for i in 12:
		var n := Node3D.new()
		holder.add_child(n)
		var c: RaceCar = RaceCar.new("c%d" % i, "C%d" % i, n, i == 0)
		cars.append(c)
	mgr.cars = cars
	var rec: Node = (load("res://games/unleashed/recorder/recorder.gd") as Script).new()
	rec.set("manager", mgr)
	rec.set("ghost_ids", ["c0"])
	race.add_child(rec)
	var laps: Array = []
	rec.connect("lap_recorded", func(id: String, t: float, s: PackedByteArray) -> void: laps.append([id, t, s]))
	# 12 cars move for 5 s at 60 Hz; c0 finishes a 2 s lap at 2 s and another at 4 s.
	var t := 0.0
	var dt := 1.0 / 60.0
	var c0: RaceCar = cars[0]
	for f in 300:
		t += dt
		mgr.clock = t
		for i in cars.size():
			((cars[i] as RaceCar).node as Node3D).global_position = Vector3(t * 20.0, 0.5, float(i) * 4.0)
		if f == 119 or f == 239:
			c0.laps_done += 1
			c0.lap_times.append(2.0)
		rec.call("_physics_process", dt)
	_check(rec.get("frames") == 300 and rec.get("ticks") == 150, "30 Hz from 60 Hz frames: 300 frames, %d samples" % int(rec.get("ticks")))
	var w: Dictionary = rec.call("window", 1.0)
	var c3: Array = w["cars"]["c3"]
	_check(w["hz"] == 30 and c3.size() == 31 and (w["cars"] as Dictionary).size() == 12, "window(1.0): 12 cars, %d frames each at 30 Hz" % c3.size())
	_check(float(c3[-1]["t"]) > float(c3[0]["t"]) and absf(float(c3[-1]["t"]) - float(c3[0]["t"]) - 1.0) < 0.05, "frames run oldest to newest over one second")
	var newest: Dictionary = rec.call("frame_at", "c3", 0.0)
	var back: Dictionary = rec.call("frame_at", "c3", 0.5)
	var dx := (newest["transform"] as Transform3D).origin.x - (back["transform"] as Transform3D).origin.x
	_check(absf(dx - 10.0) < 0.5, "frame_at reaches back in time: 0.5 s earlier the car was %.2f m behind (20 m/s: 10 m)" % dx)
	var half: Dictionary = rec.call("frame_at", "c3", 0.5 + 1.0 / 60.0)
	_check((half["transform"] as Transform3D).origin.x < (back["transform"] as Transform3D).origin.x, "and between two samples it interpolates")
	_check(rec.call("frame_at", "c3", 5.0).is_empty() and rec.call("frame_at", "nobody", 0.0).is_empty(), "asking beyond the ring or for an unknown car gives nothing")
	rec.call("mark_impact", "c3")
	var imp: Dictionary = rec.call("last_impact")
	_check(imp["id"] == "c3" and (imp["window"]["cars"]["c3"] as Array).size() > 40, "mark_impact keeps a copy of the last 1.5 s for the replay")
	_check(rec.call("ring_bytes") <= 12 * 45 * 12 * 4, "the ring of 12 cars is %d bytes (a quarter of a megabyte is the limit set by the crash notes: 28 KB)" % int(rec.call("ring_bytes")))
	_check(laps.size() == 2 and laps[0][0] == "c0" and is_equal_approx(float(laps[0][1]), 2.0), "two finished laps give two lap recordings")
	var n0: int = (laps[0][2] as PackedByteArray).size() / 12
	_check(absi(n0 - 20) <= 2, "a 2 s lap is about 20 samples at 10 Hz (%d)" % n0)
	var first: Dictionary = Data.sample(laps[0][2], 0)
	var ground_y: float = (first["pos"] as Vector3).y
	_check(absf(ground_y - 0.5) < 0.06, "samples are of the ground point under the car")
	# Cost: time the sampling itself with 12 cars.
	var calls := 3000
	var t0 := Time.get_ticks_usec()
	for i in calls:
		rec.call("tick")
	var per_tick := float(Time.get_ticks_usec() - t0) / calls
	var counted := float(rec.get("cost_usec")) / float(rec.get("frames"))
	print("recorder cost: %.1f us a sample of 12 cars, %.1f us a frame averaged at 60 Hz (counted in the run: %.1f us a frame)" % [per_tick, per_tick * 0.5, counted])
	_check(per_tick * 0.5 < 100.0, "the recorder costs under 100 us a frame with 12 cars (%.1f us)" % (per_tick * 0.5))
	race.queue_free()
	await _frames(2)


# --- 5. A real race -------------------------------------------------------------

func _race_checks() -> void:
	Store.memory_only = true
	Store.erase("ghost-saltline-fwd-day")
	var cfg := {"mode": "time_attack", "track": "saltline", "difficulty": "pro", "player_car": "blade", "ghost_force": true, "intro": false}
	var race: Node = Race.start(cfg)
	root.add_child(race)
	var sess: Node = Session.attach(race)
	var m: Node = race.get("manager")
	await _frames(5)
	_check(sess != null and sess.get("recorder") != null, "a Time attack race gets a ghost session and a recorder")
	_check(sess.get("best").is_empty() and sess.get("medal") == "bronze" and (sess.get("players") as Array).size() == 1, "no best yet: one ghost, the Bronze medal's")
	for _i in 400:
		await process_frame
		if str(m.get("state")) == Manager.RACING:
			break
	await _frames(60)
	var g: Node3D = (sess.get("players") as Array)[0]
	_check(g.visible and g.find_children("*", "CollisionObject3D", true, false).is_empty() and g.find_children("*", "CollisionShape3D", true, false).is_empty(), "the ghost shows and has no collision at all")
	var seen := false
	for mi: Node in g.find_children("*", "MeshInstance3D", true, false):
		var mat: Material = (mi as MeshInstance3D).material_override
		seen = mat is StandardMaterial3D and (mat as StandardMaterial3D).transparency == BaseMaterial3D.TRANSPARENCY_ALPHA and (mat as StandardMaterial3D).albedo_color.a < 0.5 \
				and (mi as MeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_check(seen, "it is drawn see through, with no shadow")
	_check(not g.is_in_group("cars") and not g.is_in_group("race_cars"), "it joins no car group")
	var far_pos := Vector3(1000, 0, 1000)
	g.call("show_at", 20.0, far_pos)
	var far_alpha: float = g.call("alpha")
	g.call("show_at", 20.0, g.global_position + Vector3(1, 0, 0))
	_check(far_alpha > 0.3 and float(g.call("alpha")) < 0.05, "it fades out as the player's car comes within a few metres (%.2f far, %.2f near)" % [far_alpha, float(g.call("alpha"))])
	# A finished lap saves, and the next race shows it as the best ghost.
	sess.call("_on_lap", "p1", 66.0, _circle_lap(66.0))
	_check(Store.load_key("ghost-saltline-fwd-day")["lap_time"] == 66.0 and (sess.get("saved") as Array).size() == 1, "a clean lap on the Pure board is saved")
	race.queue_free()
	await _frames(3)
	var race2: Node = Race.start(cfg)
	root.add_child(race2)
	var sess2: Node = Session.attach(race2)
	await _frames(5)
	_check(not sess2.get("best").is_empty() and (sess2.get("players") as Array).size() == 2, "the next race shows two ghosts: your best and the next medal's")
	var open_cfg := cfg.duplicate()
	open_cfg["skills"] = "on"
	race2.queue_free()
	await _frames(3)
	var race3: Node = Race.start(open_cfg)
	root.add_child(race3)
	var sess3: Node = Session.attach(race3)
	await _frames(3)
	sess3.call("_on_lap", "p1", 50.0, _circle_lap(50.0))
	_check((sess3.get("saved") as Array).is_empty() and Store.load_key("ghost-saltline-fwd-day")["lap_time"] == 66.0, "the Open board has no ghost slot: a skills-on lap saves nothing")
	race3.queue_free()
	await _frames(2)
	_check(Session.attach(Race.start({"mode": "circuit"})) == null if false else not Session.wanted({"mode": "circuit"}), "ordinary races get no ghosts")
	Store.erase("ghost-saltline-fwd-day")
