extends Node
## What a race sounds and feels like, fed from the race side: engine sound for
## every car (audio/audio.gd), controller rumble for the local humans
## (haptics/haptics.gd) and the phone buttons that depend on the player's car
## (scripts/touch_controls.gd). Built by race/race.gd as its child "Feedback";
## it reads only the public state of the cars and never changes them.
##
## Sound: every car (physics and rail) is registered with the game's audio node
## (made once at game entry by main.gd; none in a bare race, then sound is
## skipped) and gets set_car_state every physics step after the cars have
## stepped. The listener is the first human's camera (the spectate camera
## while it is in use). Cars are unregistered when the race leaves the tree,
## when the race reaches its results and while the game is paused (every sound
## is stopped then; the race music starts again on resume).
##
## Each car registers with its roster id (its own engine character), and every
## step its ground ("tarmac", "gravel", "wet": the car's surface_sound) and
## wall scrape (0 to 1 while its body slides along a wall, by speed; back to 0
## SCRAPE_HOLD after) are sent when they change.
## Ambience: the place's bed (track.json "ambience"; a placed track without the
## key uses its id, the grey track none) and its emitters (track.json
## "ambience_emitters" [{kind, pos, radius}]; without the key, on a placed
## track: "crowd" at the grandstand node, else beside the start line, and
## "startline" at the grid). clear_ambience() when the race leaves the tree.
##
## Rumble: the race's haptics node gets each human slot's controller and,
## every physics step, the speed ratio of human driven cars only. It stops
## everything itself on pause and on leaving; at the results it is stopped.
##
## Touch: each frame, Skill is shown only when the player's car has a skill
## runner (skills/skill_runner.gd, the car's child "Skills") with a triggered
## skill, with its cooldown ring and dimmed while locked or off; Unleash shows
## when Charge is full and the car is not Unleashed; Gadget is enabled only
## while the player holds one (gadget_picked until gadget_used on the bus), so
## it stays off until gadgets exist.
##
## Read from the car (scripts/car.gd public state): speed, top_speed, throttle,
## drive_type, slide_ratio, airborne and rev_ratio, with fallbacks for cars
## without the newer fields:
##   rev ratio   the car's own rev_ratio (its gearbox model, car.gd gear_step).
##               A car whose step is off (a computer car on rails), a rail
##               stand in and a car without rev_ratio run the same model here
##               on their forward speed and throttle.
##   slide ratio the car's slide_ratio, 0 below SLIDE_MIN_SPEED (fallback:
##               |slide_angle| from SLIDE_MIN_DEG to the car's drift_angle_full).
##   airborne    the car's airborne held for AIR_DEBOUNCE seconds.
##   rail cars   throttle from their acceleration; top speed from the roster.
##
## Looks (DESIGN.md "Opponent cars (owner's rule)"): human cars draw with the
## "camera" role; other physics cars switch between "near" (within NEAR_M of
## the nearest human camera) and "far", checked LOOK_EVERY seconds.
## Tests: sink (a Callable taking one Dictionary per car per step) and fed
## (car id -> steps fed).

const RaceCar := preload("res://games/unleashed/race/race_car.gd")
const Manager := preload("res://games/unleashed/race/race_manager.gd")
const EventRules := preload("res://games/unleashed/race/event_rules.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const AUDIO_PATH := "res://games/unleashed/audio/audio.gd"
const AUDIO_GROUP := "unleashed_audio"
const TrackLoader := preload("res://games/unleashed/track/track_loader.gd")
## Seconds the wall scrape holds after the last touch, and the speed (m/s) of a full scrape.
const SCRAPE_HOLD := 0.15
const SCRAPE_FULL_SPEED := 30.0
const CarScript := preload("res://games/unleashed/scripts/car.gd")

const SLIDE_MIN_DEG := 3.0
const SLIDE_FULL_DEG := 42.0
## Below this speed (m/s) the slide angle is noise.
const SLIDE_MIN_SPEED := 3.0
const AIR_DEBOUNCE := 0.05
const DEFAULT_TOP := 60.0
const NEAR_M := 40.0
const LOOK_EVERY := 0.25

var race: Node
var manager: Node
var haptics: Node
## Test hook: called with {id, rev, gear, throttle, speed, slide, air, hover} per car per step.
var sink: Callable = Callable()
## Car id -> physics steps fed so far.
var fed := {}

## id -> {rc, node, hover, top, last_speed, physics, gearbox (car.gd gear_step state), tops}
var _cars := {}
var _registered := false
var _ended := false
var _gadgets := {}
var _listener: Node3D = null
var _touch_state := {}
var _look_left := 0.0


func _init() -> void:
	name = "Feedback"
	# After the cars (0) have stepped, so their state is this step's.
	process_physics_priority = 100


## Call before adding to the tree: the race (cars, cameras, touch) and its haptics node.
func setup(race_node: Node, race_haptics: Node) -> void:
	race = race_node
	manager = race.get("manager")
	haptics = race_haptics
	for rc: RaceCar in race.get("race_cars"):
		_cars[rc.id] = _record(rc)
	_map_devices()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	var bus := Events.bus()
	bus.gadget_picked.connect(_on_gadget_picked)
	bus.gadget_used.connect(_on_gadget_used)
	if manager != null and manager.has_signal("state_changed"):
		manager.connect("state_changed", _on_state)
	_register_all()


func _exit_tree() -> void:
	var bus := Events.bus()
	if bus.gadget_picked.is_connected(_on_gadget_picked):
		bus.gadget_picked.disconnect(_on_gadget_picked)
		bus.gadget_used.disconnect(_on_gadget_used)
	_silence()
	var a := audio()
	if a != null and a.has_method("clear_ambience"):
		a.call("clear_ambience")


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_PAUSED:
			_silence()
		NOTIFICATION_UNPAUSED:
			if not _ended and is_inside_tree():
				_register_all()
				var a := audio()
				if a != null and manager != null and str(manager.get("state")) != Manager.RESULTS:
					a.call("music", "race")


## The game's sound node, or null (a race started without main.gd).
func audio() -> Node:
	if not is_inside_tree():
		return null
	var n := get_tree().get_first_node_in_group(AUDIO_GROUP)
	if n == null and ResourceLoader.exists(AUDIO_PATH):
		var script := load(AUDIO_PATH) as Script
		if script != null and script.has_method("find"):
			n = script.call("find", get_tree())
	return n


func _record(rc: RaceCar) -> Dictionary:
	var node := rc.node
	var physics := rc.is_physics_car()
	var hover := rc.drive_type == "hover"
	var top := DEFAULT_TOP
	if physics:
		if "drive_type" in node:
			hover = str(node.get("drive_type")) == "hover"
		if "top_speed" in node:
			top = float(node.get("top_speed"))
	else:
		var stats := EventRules.stats_for(rc.car_model, race.get("config") if race != null else {})
		hover = str(stats.get("drive_type", "wheels")) == "hover"
		top = float(stats.get("top_speed", DEFAULT_TOP))
	var count := int(node.get("gear_count")) if physics and "gear_count" in node else 5
	var tops: Array = node.get("gear_tops") if physics and "gear_tops" in node else []
	return {"rc": rc, "node": node, "hover": hover, "top": maxf(top, 1.0), "last_speed": 0.0,
			"physics": physics, "gearbox": CarScript.new_gearbox(), "tops": CarScript.gear_tops_of(count, tops)}


## Each human slot's controller: "pad:n" rumbles pad n, the shared controls
## ("any", "touch") the first pad unless a slot owns it, a keyboard none.
func _map_devices() -> void:
	if haptics == null or not haptics.has_method("set_slot_device"):
		return
	var claimed := {}
	for id: String in _cars:
		var rc: RaceCar = _cars[id]["rc"]
		if rc.is_player and rc.device.begins_with("pad:"):
			claimed[int(rc.device.substr(4))] = id
	for slot: String in ["p1", "p2", "p3", "p4"]:
		var device := -1
		var rec: Dictionary = _cars.get(slot, {})
		if not rec.is_empty():
			var rc: RaceCar = rec["rc"]
			if rc.controller == "human":
				if rc.device.begins_with("pad:"):
					device = int(rc.device.substr(4))
				elif rc.device in ["any", "touch", ""] and not claimed.has(0):
					device = 0
		haptics.call("set_slot_device", slot, device)


func _register_all() -> void:
	var a := audio()
	if a == null or _ended:
		return
	for id: String in _cars:
		var rec: Dictionary = _cars[id]
		if is_instance_valid(rec["node"]):
			a.call("register_car", id, rec["node"], rec["hover"], (rec["rc"] as RaceCar).car_model)
			rec["surface"] = ""
			rec["scrape"] = -1.0
	_registered = true
	_update_listener(a)
	_start_ambience(a)


func _unregister_all() -> void:
	var a := audio()
	if a != null and _registered:
		for id: String in _cars:
			a.call("unregister_car", id)
	_registered = false


## Stops every sound (engines unregistered) and every rumble this race started.
func _silence() -> void:
	_unregister_all()
	var a := audio()
	if a != null and a.has_method("stop_all"):
		a.call("stop_all")
	if haptics != null and is_instance_valid(haptics) and haptics.has_method("stop_all"):
		haptics.call("stop_all")


func _on_state(state: String) -> void:
	if state == Manager.RESULTS and not _ended:
		# The race is over: engines off and nothing rumbling. The race music
		# carries the results screen until the race is left.
		_ended = true
		_unregister_all()
		if haptics != null and haptics.has_method("stop_all"):
			haptics.call("stop_all")


func _on_gadget_picked(car: String, kind: String) -> void:
	_gadgets[car] = kind


func _on_gadget_used(car: String, _kind: String) -> void:
	_gadgets.erase(car)


# --- Every physics step ------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if _ended:
		return
	var a := audio()
	if a != null and not _registered:
		_register_all()
	for id: String in _cars.keys():
		var rec: Dictionary = _cars[id]
		if not is_instance_valid(rec["node"]):
			if a != null:
				a.call("unregister_car", id)
			_cars.erase(id)
			continue
		var st := car_state(rec, delta)
		fed[id] = int(fed.get(id, 0)) + 1
		if a != null:
			a.call("set_car_state", id, st["rev"], st["throttle"], st["speed"], st["slide"], st["air"])
			_feed_ground(a, id, rec, delta)
		var rc: RaceCar = rec["rc"]
		if haptics != null and rc.is_player and rc.controller == "human" and haptics.has_method("set_speed_ratio"):
			haptics.call("set_speed_ratio", id, st["speed"], rec["hover"])
		if sink.is_valid():
			var out := st.duplicate()
			out["id"] = id
			sink.call(out)


## Surface and wall scrape of one car, sent when they change.
func _feed_ground(a: Node, id: String, rec: Dictionary, delta: float) -> void:
	var node: Node = rec["node"]
	var surface := str(node.get("surface_sound")) if "surface_sound" in node else "tarmac"
	if surface != str(rec.get("surface", "")) and a.has_method("set_car_surface"):
		a.call("set_car_surface", id, surface)
		rec["surface"] = surface
	var touching := "wall_touching" in node and bool(node.get("wall_touching"))
	var hold := float(rec.get("scrape_hold", 0.0))
	hold = SCRAPE_HOLD if touching else maxf(hold - delta, 0.0)
	rec["scrape_hold"] = hold
	var amount := 0.0
	if hold > 0.0:
		amount = clampf(absf(float(node.get("speed"))) / SCRAPE_FULL_SPEED, 0.0, 1.0)
	amount = snappedf(amount, 0.05)
	if absf(amount - float(rec.get("scrape", -1.0))) > 0.001 and a.has_method("set_car_scrape"):
		a.call("set_car_scrape", id, amount)
		rec["scrape"] = amount


## The place's ambience bed and emitters (see the header).
func _start_ambience(a: Node) -> void:
	if not a.has_method("ambience") or race == null:
		return
	var track_id := str((race.get("config") as Dictionary).get("track", "grey"))
	if track_id.is_empty() or track_id == "grey":
		return
	var path := track_id if track_id.ends_with(".json") else TrackLoader.TRACKS_DIR + track_id + "/track.json"
	var data: Dictionary = TrackLoader.read_json(path)
	var bed := str(data.get("ambience", track_id.get_file().get_basename() if track_id.ends_with(".json") else track_id))
	a.call("clear_ambience")
	a.call("ambience", bed)
	var track: Node3D = race.get("track")
	if data.has("ambience_emitters"):
		for e: Variant in data["ambience_emitters"]:
			if e is Dictionary:
				var pos: Array = (e as Dictionary).get("pos", [0, 0, 0])
				a.call("add_ambience_emitter", str(e.get("kind", "crowd")),
						Vector3(float(pos[0]), float(pos[1]), float(pos[2])), float(e.get("radius", 60.0)))
		return
	if track == null or not track.has_method("point_at"):
		return
	var start: Vector3 = track.call("point_at", 0.0)
	var stand: Node3D = _named(track, ["grandstand", "stand", "tribune"])
	var crowd_at := stand.global_position if stand != null else \
			start + (track.call("left_at", 0.0) as Vector3) * (float(track.call("width_at", 0.0)) * 0.5 + 12.0)
	a.call("add_ambience_emitter", "crowd", crowd_at, 90.0)
	a.call("add_ambience_emitter", "startline", start, 60.0)


## The first node under root whose name holds one of these words (any case).
static func _named(root: Node, words: Array) -> Node3D:
	for child in root.get_children():
		var n := str(child.name).to_lower()
		if child is Node3D:
			for w: String in words:
				if n.contains(w):
					return child
		var deeper := _named(child, words)
		if deeper != null:
			return deeper
	return null


## This step's sound state of one car: rev, throttle, speed, slide (0 to 1), air.
func car_state(rec: Dictionary, delta: float) -> Dictionary:
	var node: Node = rec["node"]
	var top: float = rec["top"]
	var throttle := 0.0
	var speed := 0.0
	var forward := 0.0
	var slide := 0.0
	var air := false
	if rec["physics"]:
		throttle = clampf(float(node.get("throttle")), 0.0, 1.0)
		speed = absf(float(node.get("speed")))
		forward = absf(float(node.get("forward_speed"))) if "forward_speed" in node else speed
		if "top_speed" in node:
			top = maxf(float(node.get("top_speed")), 1.0)
		# The car's own slide_ratio and airborne (scripts/car.gd public state);
		# the slide is muted at a crawl, where the slip angle is noise, and a
		# hop shorter than AIR_DEBOUNCE does not count as airborne.
		if "slide_ratio" in node:
			slide = clampf(float(node.get("slide_ratio")), 0.0, 1.0) if speed >= SLIDE_MIN_SPEED else 0.0
		else:
			var full := float(node.get("drift_angle_full")) if "drift_angle_full" in node else SLIDE_FULL_DEG
			slide = slide_for(float(node.get("slide_angle")) if "slide_angle" in node else 0.0, speed, full)
		var air_time := float(node.get("airborne_time")) if "airborne_time" in node else AIR_DEBOUNCE
		if "airborne" in node:
			air = bool(node.get("airborne")) and air_time >= AIR_DEBOUNCE
		else:
			var on_ground := int(node.get("wheels_on_ground")) if "wheels_on_ground" in node else 4
			air = on_ground == 0 and air_time >= AIR_DEBOUNCE
	else:
		speed = absf(float(node.get("speed"))) if "speed" in node else 0.0
		if bool(node.get("frozen")) if "frozen" in node else false:
			speed = 0.0
		forward = speed
	if not rec["physics"] or not node.is_physics_processing():
		# Moved, not driven (a rail stand in, a computer car on rails): the
		# throttle is read from how the speed changes.
		var accel := (speed - float(rec["last_speed"])) / maxf(delta, 0.0001)
		throttle = 1.0 if accel > 0.5 else (0.0 if accel < -0.5 else (0.5 if speed > 1.0 else 0.0))
	rec["last_speed"] = speed
	var ratio := clampf(speed / top, 0.0, 1.0)
	var rev := 0.0
	var gb: Dictionary = rec["gearbox"]
	if rec["physics"] and "rev_ratio" in node and node.is_physics_processing():
		# The car's own gearbox (car.gd): its step runs, so its revs are this step's.
		rev = float(node.get("rev_ratio"))
		gb["rev"] = rev
		gb["gear"] = int(node.get("gear")) if "gear" in node else 1
	else:
		CarScript.gear_step(gb, delta, forward / top, throttle, slide > 0.3, air, rec["hover"], rec["tops"])
		rev = float(gb["rev"])
	return {"rev": clampf(rev, 0.0, 1.0), "gear": int(gb["gear"]), "throttle": throttle, "speed": ratio, "slide": slide, "air": air,
			"hover": rec["hover"]}


## Slide ratio (0 gripping, 1 full slide) from the signed slide angle (degrees).
static func slide_for(slide_angle: float, speed: float, full_deg: float = SLIDE_FULL_DEG) -> float:
	if speed < SLIDE_MIN_SPEED:
		return 0.0
	return clampf((absf(slide_angle) - SLIDE_MIN_DEG) / maxf(full_deg - SLIDE_MIN_DEG, 1.0), 0.0, 1.0)


# --- Every frame: listener and phone buttons --------------------------------------------

func _process(delta: float) -> void:
	var a := audio()
	if a != null and _registered:
		_update_listener(a)
	_update_touch()
	_look_left -= delta
	if _look_left <= 0.0:
		_look_left = LOOK_EVERY
		update_looks()


var _looks_held := false


## Holds the near/far detail picks (a scene's own camera is filming; it sets "camera" on the cars it shows).
func hold_looks(on: bool) -> void:
	_looks_held = on


## Opponent physics cars: "near" within NEAR_M of the nearest human camera, else "far".
func update_looks() -> void:
	if _looks_held:
		return
	var eyes: Array = []
	for v: Dictionary in race.get("views"):
		var cam: Node3D = v.get("camera")
		if cam != null and is_instance_valid(cam) and cam.is_inside_tree():
			eyes.append(cam.global_position)
	var spectate: Camera3D = race.get("spectate_camera")
	if spectate != null and is_instance_valid(spectate) and spectate.current:
		eyes.append(spectate.global_position)
	for id: String in _cars:
		var rec: Dictionary = _cars[id]
		var rc: RaceCar = rec["rc"]
		var node: Node3D = rec["node"]
		if not rec["physics"] or rc.is_player or not is_instance_valid(node) or not node.has_method("set_look_role"):
			continue
		var near := false
		for p: Vector3 in eyes:
			if p.distance_to(node.global_position) <= NEAR_M:
				near = true
				break
		var role := "near" if near else "far"
		if str(node.get("look_role")) != role:
			node.call("set_look_role", role)


func _update_listener(a: Node) -> void:
	var cam: Node3D = race.get("camera")
	var spectate: Camera3D = race.get("spectate_camera")
	if spectate != null and is_instance_valid(spectate) and spectate.current:
		cam = spectate
	if cam != _listener and cam != null and is_instance_valid(cam):
		_listener = cam
		a.call("set_listener", cam)


## The player's car's skill runner (skills/skill_runner.gd), or null.
static func skill_runner(car: Node) -> Node:
	if car == null:
		return null
	var r := car.get_node_or_null("Skills")
	if r != null and r.has_method("triggered_id"):
		return r
	return null


func _update_touch() -> void:
	var touch: Node = race.get("touch")
	var car: Node = race.get("car")
	if touch == null or not is_instance_valid(touch) or car == null or not is_instance_valid(car):
		return
	var runner := skill_runner(car)
	var triggered := runner != null and not str(runner.call("triggered_id")).is_empty()
	_touch_set(touch, "set_skill_visible", "skill_visible", triggered)
	if triggered:
		touch.call("set_skill_cooldown", float(runner.call("cooldown_fraction")))
		var st := str(runner.call("state"))
		_touch_set(touch, "set_enabled", "skill", not st in ["off", "locked"])
	var full := "charge" in car and float(car.get("charge")) >= 3.0 - 0.0001
	var unleashed := bool(car.get("unleashed")) if "unleashed" in car else false
	_touch_set(touch, "set_unleash_ready", "unleash_ready", full and not unleashed)
	var id := str(car.get("car_id")) if "car_id" in car else "p1"
	var held := _gadgets.has(id) or (id == "p1" and _gadgets.has("player"))
	var allowed := manager == null or bool(manager.get("gadgets_enabled"))
	_touch_set(touch, "set_enabled", "gadget", held and allowed)


## Calls the touch layer only when a value changes.
func _touch_set(touch: Node, method: String, key: String, on: bool) -> void:
	if _touch_state.has(key) and bool(_touch_state[key]) == on:
		return
	_touch_state[key] = on
	if method == "set_enabled":
		touch.call(method, key, on)
	else:
		touch.call(method, on)
