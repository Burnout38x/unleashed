extends SceneTree
## Headless test of core/: session_state, events, data. Final line:
##   FOUNDATION PASS <n> checks     (exit 0)
##   FOUNDATION FAIL <reason>       (exit 1)
## Run: godot --headless --path <project> --script res://games/unleashed/tests/foundation_test.gd

const SessionState := preload("res://games/unleashed/core/session_state.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const Data := preload("res://games/unleashed/core/data.gd")
const TMP := "user://foundation_test_tmp.json"

var checks := 0
var failure := ""
var _hits: Array = []


func _initialize() -> void:
	_state_tests()
	_events_tests()
	_data_tests()
	if FileAccess.file_exists(TMP):
		DirAccess.remove_absolute(TMP)
	if failure != "":
		print("FOUNDATION FAIL ", failure)
		quit(1)
	else:
		print("FOUNDATION PASS %d checks" % checks)
		quit(0)


func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond and failure == "":
		failure = what


func _state_tests() -> void:
	# restore before any capture is a harmless no-op
	Engine.time_scale = 1.0
	SessionState.restore()
	ok(Engine.time_scale == 1.0, "restore without capture changed state")
	ok(not SessionState.is_captured(), "captured flag set before capture")

	# a pre-existing custom action and bus the game did not add must survive
	InputMap.add_action("foundation_old_action")
	AudioServer.add_bus()
	var old_bus := AudioServer.bus_count - 1
	AudioServer.set_bus_name(old_bus, "FoundationOld")
	AudioServer.set_bus_volume_db(old_bus, -6.0)
	var master_db := AudioServer.get_bus_volume_db(0)
	var count_buses := AudioServer.bus_count
	var count_actions := InputMap.get_actions().size()
	var ticks := Engine.physics_ticks_per_second
	var fps := Engine.max_fps
	var interp := physics_interpolation
	var vp := root
	var mouse := Input.mouse_mode
	var was_paused := paused
	var s_mode := vp.scaling_3d_mode
	var s_scale := vp.scaling_3d_scale
	var s_msaa := vp.msaa_3d
	var s_saa := vp.screen_space_aa
	var s_taa := vp.use_taa

	SessionState.capture(self)
	ok(SessionState.is_captured(), "capture did not set flag")

	# the game changes everything
	Engine.physics_ticks_per_second = 120
	Engine.time_scale = 0.25
	Engine.max_fps = 144
	physics_interpolation = not interp
	InputMap.add_action("unleashed_test_action")
	InputMap.action_add_event("unleashed_test_action", InputEventKey.new())
	AudioServer.add_bus()
	var new_bus := AudioServer.bus_count - 1
	AudioServer.set_bus_name(new_bus, "FoundationNew")
	AudioServer.set_bus_volume_db(0, -20.0)
	AudioServer.set_bus_volume_db(old_bus, -30.0)
	AudioServer.set_bus_mute(old_bus, true)
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
	vp.scaling_3d_scale = 0.5
	vp.msaa_3d = Viewport.MSAA_4X
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	vp.use_taa = true
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if mouse != Input.MOUSE_MODE_HIDDEN else Input.MOUSE_MODE_VISIBLE
	paused = not was_paused
	Events.bus()
	# a second capture mid game must not overwrite the first snapshot
	SessionState.capture(self)

	SessionState.restore()
	ok(Engine.physics_ticks_per_second == ticks, "physics ticks not restored")
	ok(is_equal_approx(Engine.time_scale, 1.0), "time scale not restored")
	ok(Engine.max_fps == fps, "max fps not restored")
	ok(physics_interpolation == interp, "physics interpolation not restored")
	ok(not InputMap.has_action("unleashed_test_action"), "added action not removed")
	ok(InputMap.has_action("foundation_old_action"), "pre-existing action wrongly removed")
	ok(InputMap.get_actions().size() == count_actions, "action count differs")
	ok(AudioServer.bus_count == count_buses, "bus count differs")
	ok(AudioServer.get_bus_index("FoundationNew") == -1, "added bus not removed")
	ok(AudioServer.get_bus_index("FoundationOld") != -1, "pre-existing bus wrongly removed")
	var old_idx := AudioServer.get_bus_index("FoundationOld")
	ok(is_equal_approx(AudioServer.get_bus_volume_db(0), master_db), "master volume not restored")
	ok(is_equal_approx(AudioServer.get_bus_volume_db(old_idx), -6.0), "old bus volume not restored")
	ok(not AudioServer.is_bus_mute(old_idx), "old bus mute not restored")
	ok(vp.scaling_3d_mode == s_mode, "3D scaling mode not restored")
	ok(is_equal_approx(vp.scaling_3d_scale, s_scale), "3D scale not restored")
	ok(vp.msaa_3d == s_msaa, "msaa not restored")
	ok(vp.screen_space_aa == s_saa, "screen space aa not restored")
	ok(vp.use_taa == s_taa, "taa not restored")
	ok(Input.mouse_mode == mouse, "mouse mode not restored")
	ok(paused == was_paused, "paused not restored")
	ok(not SessionState.is_captured(), "flag still set after restore")

	# idempotent: change again, restore again must not touch it (no snapshot held)
	Engine.time_scale = 0.5
	SessionState.restore()
	ok(is_equal_approx(Engine.time_scale, 0.5), "second restore touched the engine")
	Engine.time_scale = 1.0

	# a full second cycle works
	SessionState.capture(self)
	Engine.physics_ticks_per_second = 30
	SessionState.restore()
	ok(Engine.physics_ticks_per_second == ticks, "second cycle not restored")

	# clean up the test's own state
	InputMap.erase_action("foundation_old_action")
	AudioServer.remove_bus(AudioServer.get_bus_index("FoundationOld"))


func _count(a: Variant, b: Variant, _c: Variant) -> void:
	_hits.append([a, b])


func _events_tests() -> void:
	Events.reset()
	var bus := Events.bus()
	ok(bus == Events.bus(), "bus is not a single shared object")
	_hits.clear()
	bus.lap.connect(_count)
	bus.lap.emit("player", 2, 41.5)
	ok(_hits.size() == 1, "lap not delivered")
	ok(_hits.size() == 1 and _hits[0][0] == "player" and _hits[0][1] == 2, "lap arguments wrong")
	var old_id := bus.get_instance_id()
	Events.reset()
	ok(not is_instance_id_valid(old_id), "reset did not free the bus")
	var fresh := Events.bus()
	ok(fresh != null and fresh.get_instance_id() != old_id, "no fresh bus after reset")
	ok(fresh.lap.get_connections().is_empty(), "connections survived reset")
	fresh.lap.emit("player", 3, 1.0)
	ok(_hits.size() == 1, "old connection fired after reset")
	# restore also resets the bus
	SessionState.capture(self)
	var before := Events.bus().get_instance_id()
	SessionState.restore()
	ok(not is_instance_id_valid(before), "restore did not reset the event bus")
	Events.reset()


func _write(text: String) -> void:
	var f := FileAccess.open(TMP, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _data_tests() -> void:
	var r := Data.load_json("user://definitely_missing_file.json")
	ok(not r.ok and r.error.contains("not found"), "missing file not reported")

	_write('{"id": "a", "laps": 3, "grip": 1.0, "ratio": 0.5, "list": [1.0, 2.5, {"n": 4.0}]}')
	r = Data.load_json(TMP)
	ok(r.ok, "valid file refused: %s" % r.error)
	var d: Dictionary = r.data
	ok(typeof(d.laps) == TYPE_INT and d.laps == 3, "whole number not int")
	ok(typeof(d.grip) == TYPE_INT, "1.0 not restored to int")
	ok(typeof(d.ratio) == TYPE_FLOAT and d.ratio == 0.5, "fraction lost")
	ok(typeof(d.list[0]) == TYPE_INT and typeof(d.list[1]) == TYPE_FLOAT, "array numbers wrong")
	ok(typeof(d.list[2].n) == TYPE_INT, "nested number not int")

	r = Data.load_json(TMP, 10)
	ok(not r.ok and r.error.contains("over the limit"), "over size not refused")

	_write('{"a": ')
	r = Data.load_json(TMP)
	ok(not r.ok and r.error.contains("not valid JSON"), "bad JSON not reported")

	_write("[1, 2]")
	r = Data.load_json(TMP)
	ok(not r.ok and r.error.contains("expected Dictionary"), "wrong root type accepted")
	r = Data.load_json(TMP, 1000, TYPE_ARRAY)
	ok(r.ok and r.data[0] == 1 and typeof(r.data[0]) == TYPE_INT, "array root refused")

	var schema := {"id": TYPE_STRING, "laps": TYPE_INT, "grip": TYPE_FLOAT, "note?": TYPE_STRING}
	ok(Data.check_schema({"id": "x", "laps": 3, "grip": 2}, schema) == "", "valid dict refused")
	ok(Data.check_schema({"laps": 3, "grip": 1.5}, schema).contains("Missing required key \"id\""), "missing key not named")
	ok(Data.check_schema({"id": "x", "laps": 3.5, "grip": 1.5}, schema).contains("\"laps\" should be int"), "float for int accepted")
	ok(Data.check_schema({"id": "x", "laps": 3, "grip": 1.5, "note": 4}, schema).contains("\"note\""), "bad optional type accepted")
	ok(Data.check_schema([1], schema).contains("Expected an object"), "non dict accepted")
