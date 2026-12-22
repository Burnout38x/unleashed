extends Node3D
## A race on one track: world, cars, cameras, touch buttons, race displays,
## results. The way in for the menus, versus, local and story slices:
##
##   const Race := preload("res://games/unleashed/race/race.gd")
##   var race: Node = Race.start({
##       "mode": "circuit",          # "circuit" | "knockout" | "time_attack"
##       "laps": 3,                  # Circuit only (Knockout = cars - 1, Time attack = 3)
##       "layout": "laps",           # or "sprint" (point to point; "sprint": [s0, s1] optional)
##       "difficulty": "pro",        # "rookie" | "pro" | "legend"
##       "track": "grey",            # "grey" or a tracks/<id> id or a track.json path
##       "seed": 1,                  # every random choice of the race
##       # Event rules (race/event_rules.gd): level_cap, drive_rule, skills, skill_rank_cap,
##       # fairness, event_type, event_id, trial
##       "player_car": "blade",      # roster id of p1's car (with no "slots")
##       "cars": ["vex", "sable"],   # opponent driver ids; missing = the drivers in order
##       "rival": "vex",             # the event's Rival (a driver id): at the cap, top of its band
##       "opponents": "ai",          # "ai" (computer drivers, ai/field.gd; the default) or
##                                   # "rail" (stand-ins on the racing line; the default when
##                                   # the test key "rail_paces" is given)
##       "grid": 6,                  # cars incl. the humans; missing = 6 on phones, 12 elsewhere
##       "slots": [                  # optional, replaces player_car / cars / opponents:
##           {"id": "p1", "kind": "human", "device": "keys_left", "car": "blade", "name": "P1"},
##           {"id": "p2", "kind": "human", "device": "pad:0", "car": "skiff"},
##           {"id": "vex", "kind": "ai", "car": "bruiser"},   # computer driver
##           {"id": "sable", "kind": "rail"},                  # stand-in on the racing line
##           {"id": "p3", "kind": "remote"},                   # a network player, later
##       ],
##       "split": "side",            # 2 humans: "side" (default) or "stacked"; 3 and 4: quarters
##       "objective": {"kind": "takedowns", "count": 2},   # optional Circuit star 3
##       "mission": {"id": "c1_m3", "type": "chase", "target": "vex", "layout": "sprint"},
##   })
##   add_child(race)                 # it starts by itself
##   race.dismissed.connect(func(choice: String, results: Dictionary) -> void: ...)
##
## Two to four local humans get one view each (split screen): each view has
## its own chase camera and race display following its own car. One human
## keeps the full screen and the touch buttons.
## A car the event rules refuse stops the race at the grid (state Refused, the
## reason on the display); accept_loaner() runs it again in the loaner.
## dismissed fires once when the results are left: "restart", "next" or "menu".
## Sound, controller rumble and the touch buttons that follow the player's car
## are fed by race_feedback.gd (child "Feedback") with one haptics node
## (`haptics`); the game's sound node is made by main.gd, so a bare race is silent.
## Save and restore: snapshot() and restore(dict) (race_manager.gd).
## Bot takeover: take_over(slot_id) and hand_back(slot_id).
## Test keys: "rail_paces" (pace per rail opponent), "player_slot" (grid slot of
## p1 with no "slots", default last), "phone" (true: the phone field), "tier"
## (the graphics tier the phone field is sized by), "max_full_physics"
## (opponents on physics at once; -1 = no limit), "skill_ranks" ({skill: rank}
## for p1's car in place of the profile's).
##
## The field (no "slots"): each opponent is a driver (story/drivers.json) in
## their signature car for the event, chosen by the event rules: the level cap
## (missing: the level of the player's car) for the first and every second
## opponent and the Rival, one level below for the rest, of the drive rule's
## type (the driver's nearest level that fits, else a car of the level that
## fits), at most MAX_COPIES of one model (then the least used car of that
## level). Every opponent races at the event's difficulty. On a phone only the
## nearest PHONE_PHYSICS opponents (2 on the low tier) run full physics; the
## rest move on rails (ai/field.gd cheap mode, also used everywhere beyond
## 150 m). Opponents draw their roster model at "far" until the feedback node
## finds them near a camera.
##
## Skills (DESIGN.md section 4B): every physics car whose roster car has
## skills gets a skill runner (skills/skill_runner.gd, the car's child
## "Skills"): the human's at the ranks the profile holds for that car (Rank I
## for a loaner; every rank held at the event's cap, Rank I when "capped"),
## the computer drivers' at Rank I. Skills "off" or "pure" attach it switched
## off. Humans press Skill (E, the right shoulder, the touch button); the race
## manager asks each computer driver's runner should_use_now() once a physics
## step and presses for it.
##
## Look (DESIGN.md sections 7, 10): a place with a lighting script (its track
## scene root has make_lighting(tier), e.g. tracks/saltline/place.gd) brings
## its own sky, sun and probes for the graphics tier; the grey practice track
## keeps the plain light built here. Then the player's graphics settings are
## put into effect through settings/graphics_apply.gd (the render profile, Auto
## resolution's driver, ray traced reflections where supported); in split
## screen each view's viewport gets the reduced tier of section 5B (2 views:
## High on desktop, Low on a tablet; 3 or 4: Medium with one shadow cascade)
## and opponents go on rails beyond SPLIT_RAILS_M. Every car gets a contact
## shadow (render/contact_shadow.gd), and on the tiers with no real time sun
## shadow (Low, Medium) a sun shadow patch (render/car_shadow.gd). Config
## "graphics" ({gfx_*: value}) overrides the settings (tests).
##
## Camera: the pre race sequence (camera/intro.gd) holds the grid with the
## display and touch buttons hidden, then the countdown starts from the chase
## pose; config "intro" (default: on with a display, off headless) and
## "slow_motion" (the crash camera's slow motion on the player's wreck, one
## human only; same default). Slow motion is put back on its scene's end, on
## pause, at the results and on leaving. In split screen each view's camera
## takes look back and change view from its own device.

signal dismissed(choice: String, results: Dictionary)
## The Pause button (any view's display) or keyboard P asked for the pause menu.
## When something listens (main.gd: its pause menu) the race leaves the pausing
## to it; with no listener the race pauses and resumes itself.
signal pause_requested

const Events := preload("res://games/unleashed/core/events.gd")
const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const TrackLoader := preload("res://games/unleashed/track/track_loader.gd")
const CarScript := preload("res://games/unleashed/scripts/car.gd")
const CameraScript := preload("res://games/unleashed/scripts/chase_camera.gd")
const TouchScript := preload("res://games/unleashed/scripts/touch_controls.gd")
const RailCar := preload("res://games/unleashed/race/rail_car.gd")
const RaceCar := preload("res://games/unleashed/race/race_car.gd")
const Manager := preload("res://games/unleashed/race/race_manager.gd")
const EventRules := preload("res://games/unleashed/race/event_rules.gd")
const SlotInput := preload("res://games/unleashed/race/slot_input.gd")
const RaceMap := preload("res://games/unleashed/race/race_map.gd")
const RaceHud := preload("res://games/unleashed/ui/race_hud.gd")
const Results := preload("res://games/unleashed/ui/results.gd")
const FIELD := "res://games/unleashed/ai/field.gd"
const Feedback := preload("res://games/unleashed/race/race_feedback.gd")
const HAPTICS := "res://games/unleashed/haptics/haptics.gd"
const SkillRunner := preload("res://games/unleashed/skills/skill_runner.gd")
const Profile := preload("res://games/unleashed/progress/profile.gd")
const Store := preload("res://games/unleashed/scripts/settings_store.gd")
const DRIVERS_PATH := "res://games/unleashed/story/drivers.json"
const Settings := preload("res://games/unleashed/settings/settings.gd")
const GraphicsApply := preload("res://games/unleashed/settings/graphics_apply.gd")
const RenderProfile := preload("res://games/unleashed/render/render_profile.gd")
const ContactShadow := preload("res://games/unleashed/render/contact_shadow.gd")
const CarShadow := preload("res://games/unleashed/render/car_shadow.gd")
const Intro := preload("res://games/unleashed/camera/intro.gd")
const Hooks := preload("res://games/unleashed/race/race_hooks.gd")
const GadgetWorld := preload("res://games/unleashed/gadgets/gadget_world.gd")
const Rating := preload("res://games/unleashed/rating/rating.gd")
const CarLook := preload("res://games/unleashed/cars/car_look.gd")
const GarageData := preload("res://games/unleashed/garage/garage_data.gd")
const GameData := preload("res://games/unleashed/ui/menus/game_data.gd")
const CarDamage := preload("res://games/unleashed/damage/car_damage.gd")
const CrashDirector := preload("res://games/unleashed/crash/crash_director.gd")
## Split screen: opponents beyond this from every human go on rails (m).
const SPLIT_RAILS_M := 80.0
const SPLIT_PHYSICS_M := 70.0

const ROSTER := ["vex", "sable", "kite", "marrow", "tallis", "dune", "wren", "brask", "ilse", "corvo"]
const COLOURS := [Color(0.85, 0.2, 0.2), Color(0.2, 0.45, 0.9), Color(0.95, 0.75, 0.2), Color(0.3, 0.75, 0.4),
		Color(0.7, 0.35, 0.85), Color(0.9, 0.5, 0.2), Color(0.2, 0.8, 0.85), Color(0.55, 0.55, 0.6),
		Color(0.95, 0.95, 0.95), Color(0.15, 0.15, 0.18), Color(0.9, 0.4, 0.6)]
## One colour per human view (ember, teal, white, slate blue).
const HUMAN_COLOURS := [Color(1.0, 0.55, 0.15), Color(0.3, 0.9, 0.85), Color(0.95, 0.95, 0.95), Color(0.55, 0.65, 1.0)]
## The field: at most this many opponents in one model (fewer when the grid is small).
const MAX_COPIES := 3
## Opponents on full physics at once on a phone (the rest on rails), and on its low tier.
const PHONE_PHYSICS := 3
const PHONE_PHYSICS_LOW := 2
## Rail car pace bands (share of the track's speed profile) by difficulty.
const PACE := {"rookie": [0.84, 0.9], "pro": [0.9, 0.96], "legend": [0.96, 1.0]}
## Gap between split views (px).
const VIEW_GAP := 4.0

var config := {}
var track: Node3D
## p1's car, camera and display (the only ones with one human).
var car: RigidBody3D
var camera: Camera3D
## The crash scenes (wreck replay, takedown inset, photo finish): crash/crash_director.gd.
var crash: Node
## The time scale the race found (the director puts it back to 1 when it leaves; tests run faster).
var _scale_before := -1.0
var spectate_camera: Camera3D
var touch: CanvasLayer
var hud: CanvasLayer
var results_screen: CanvasLayer
var manager: Node
var ai_field: Node
var slot_inputs: Node
var race_cars: Array = []
## One entry per human view: {id, car (RaceCar), container, viewport, camera, hud, rect}.
var views: Array = []
var split_layer: CanvasLayer
var race_map: Control
## Controller rumble and phone taps (haptics/haptics.gd; null without it), and
## the node that feeds sound, rumble and the touch buttons (race_feedback.gd).
var haptics: Node
var feedback: Node
## The race's gadgets (gadgets/gadget_world.gd): Supply Gates, held gadgets, what lies on the road.
var gadgets: Node

var _dismissed := false
## The place's light (a lighting script's node) or null on the grey track; the sun used.
var place_light: Node3D
var sun: DirectionalLight3D
var world_env: WorldEnvironment
## The graphics tier the race was built for and the profile applied.
var tier := ""
var profile := {}
## The pre race sequence while it plays (null otherwise).
var intro: Node
var _hidden_ui := {}
var _slow_from := -1.0
var _rt_sig := ""
static var _drivers_cache := {}


## A new race, not yet in the tree: add it as a child to start it.
static func start(race_config: Dictionary) -> Node:
	var race: Node = new()
	race.name = "Race"
	race.set("config", race_config.duplicate(true))
	return race


func _ready() -> void:
	# The race's own buttons and displays keep working while the race pauses
	# the tree; everything in the world is pausable.
	process_mode = Node.PROCESS_MODE_ALWAYS
	InputSetup.ensure_actions()
	_build()


## Runs the same race again from the grid.
func restart() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	race_cars = []
	views = []
	car = null
	camera = null
	spectate_camera = null
	hud = null
	touch = null
	split_layer = null
	race_map = null
	ai_field = null
	haptics = null
	feedback = null
	gadgets = null
	place_light = null
	sun = null
	world_env = null
	intro = null
	crash = null
	_hidden_ui = {}
	_end_slow_motion()
	_dismissed = false
	_build()


## After a refusal: every refused human takes the offered loaner and the race restarts.
func accept_loaner() -> bool:
	var refusals: Array = manager.get("refusals")
	if refusals.is_empty():
		return false
	for r: Dictionary in refusals:
		if str(r["loaner"]).is_empty():
			return false
		var slots: Array = config.get("slots", [])
		var found := false
		for s: Dictionary in slots:
			if str(s.get("id", "")) == str(r["car"]):
				s["car"] = r["loaner"]
				s["loaner"] = true
				found = true
		if not found:
			config["player_car"] = r["loaner"]
			config["player_loaner"] = true
	restart()
	return true


func snapshot() -> Dictionary:
	return manager.call("snapshot")


func restore(data: Dictionary) -> void:
	manager.call("restore", data)


func take_over(slot_id: String) -> bool:
	return manager.call("take_over", slot_id)


func hand_back(slot_id: String) -> bool:
	return manager.call("hand_back", slot_id)


func _pausable(node: Node) -> Node:
	node.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(node)
	return node


func _build() -> void:
	tier = graphics_tier()
	track = TrackLoader.load_track(str(config.get("track", "grey")), str(config.get("tier", tier)))
	if track == null:
		track = TrackLoader.load_track("grey")
	_pausable(track)
	place_light = _place_lighting()
	if place_light != null:
		_pausable(place_light)
		for n: Node in place_light.find_children("*", "WorldEnvironment", true, false):
			world_env = n
			break
		for n: Node in place_light.find_children("*", "DirectionalLight3D", true, false):
			sun = n
			break
	else:
		_build_world()
	if ResourceLoader.exists(FIELD):
		ai_field = (load(FIELD) as Script).new()
		_pausable(ai_field)
		ai_field.call("setup", track, null)
		ai_field.set("max_full_physics", physics_budget())
	var slots := _slots()
	var mode := str(config.get("mode", Manager.CIRCUIT))
	var skills := EventRules.skills_for(config, mode)
	var rail_i := 0
	for i in slots.size():
		var slot: Dictionary = slots[i]
		var rc := _make_car(slot, i, rail_i, skills)
		if rc.controller == "rail":
			rail_i += 1
		rc.slot = i
		race_cars.append(rc)
	manager = Manager.new()
	manager.name = "RaceManager"
	manager.set("ai_field", ai_field)
	_pausable(manager)
	manager.call("setup", track, race_cars, config)
	Hooks.attach(self, manager, race_cars, config)
	gadgets = GadgetWorld.attach(self, track)
	gadgets.process_mode = Node.PROCESS_MODE_PAUSABLE   # attach() already made it a child of the race
	gadgets.set("enabled", bool(manager.get("gadgets_enabled")) and bool(config.get("gadgets", true)))
	gadgets.get("rng").seed = int(config.get("seed", 1)) * 7919 + 17
	var human_ids: Array = []
	for rc: RaceCar in race_cars:
		if rc.is_player:
			human_ids.append(rc.id)
	gadgets.set("humans", human_ids)
	gadgets.set("standings", func() -> Array:
		return manager.call("ranked").map(func(c: RaceCar) -> String: return c.id))
	# Cars recovering from a wreck ignore gadgets for their ghost time.
	gadgets.set("immune_hook", func(car_id: String, _kind: String) -> bool:
		var c: RaceCar = manager.call("get_car", car_id)
		return c != null and c.ghost_left > 0.0)
	manager.set("gadgets", gadgets)
	slot_inputs = SlotInput.new()
	slot_inputs.set("manager", manager)
	_pausable(slot_inputs)
	var local: Array = []
	for rc: RaceCar in race_cars:
		if rc.is_player and rc.controller == "human":
			local.append(rc)
	if ai_field != null and not local.is_empty():
		ai_field.call("set_player", (local[0] as RaceCar).node)
	if local.size() <= 1:
		_build_single_view(local[0] if not local.is_empty() else null)
	else:
		_build_split(local)
	results_screen = Results.new()
	results_screen.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(results_screen)
	results_screen.connect("chosen", _on_results_chosen)
	manager.connect("results_ready", func(r: Dictionary) -> void: results_screen.call("show_results", r))
	if ResourceLoader.exists(HAPTICS):
		haptics = (load(HAPTICS) as Script).new()
		haptics.name = "Haptics"
		add_child(haptics)
	feedback = Feedback.new()
	feedback.call("setup", self, haptics)
	_pausable(feedback)
	# Ghosts and the recorder (Time attack and the Daily Run only; null for every other race).
	(load("res://games/unleashed/ghost/ghost_session.gd") as Script).call("attach", self)
	manager.call("begin")
	for v: Dictionary in views:
		(v["camera"] as Node).call("snap")
	if camera != null:
		camera.call("snap")
	_ground_cars()
	_apply_graphics()
	if bool(config.get("intro", _presenting())):
		_play_intro()
	var bus := Events.bus()
	if not bus.wreck.is_connected(_on_wreck):
		bus.wreck.connect(_on_wreck)
	# Crash scenes: one view only (split screen keeps them off).
	if views.size() <= 1 and crash == null and manager.get("player") != null:
		var cfg := {"player": (manager.get("player") as RaceCar).id, "tier": str(config.get("tier", tier)),
				"camera": camera, "time_left": _crash_time_left, "track": track,
				"recorder": get_node_or_null("Recorder")}
		# Headless tests and the "slow_motion": false key keep the time scale at 1.
		if not bool(config.get("slow_motion", _presenting())):
			cfg["crash_camera"] = "inset"
			# No slow motion at all (the photo finish too) when nothing is presented: headless tests.
			cfg["reduce_motion"] = not _presenting()
		if _scale_before < 0.0:
			_scale_before = Engine.time_scale
		crash = CrashDirector.new(cfg)
		# The director puts the scale back to 1; the race puts back what it found.
		crash.connect("scene_started", _on_crash_scene_started)
		crash.connect("scene_finished", _on_crash_scene_finished)
		add_child(crash)
		if hud != null:
			hud.set("wreck_scene", func() -> bool: return crash != null and str(crash.get("scene")) in ["replay", "hit", "cut", "wreck"])
	if not manager.is_connected("state_changed", _on_state):
		manager.connect("state_changed", _on_state)


# --- Look: light, graphics settings, car shadows --------------------------------

## The graphics values in effect: the player's settings, config "graphics" on top.
func graphics_values() -> Dictionary:
	var values: Dictionary = Settings.all().duplicate()
	var extra: Dictionary = config.get("graphics", {})
	values.merge(extra, true)
	if config.has("tier") and not extra.has("gfx_preset"):
		values["gfx_preset"] = str(config["tier"])
	return values


## The tier name ("low", "medium", "high", "ultra") the settings ask for.
func graphics_tier() -> String:
	var v: Dictionary = graphics_values()
	var t := str(v.get("gfx_preset", ""))
	if RenderProfile.TIERS.has(t):
		return t
	var schema: Script = load("res://games/unleashed/settings/schema.gd")
	return RenderProfile.tier_for_device(str(schema.call("device_class")))


## A reflection probe that rides with the camera car, when the place offers
## one for this tier (tracks/saltline/place.gd make_car_probe; null on phones),
## so paint and glass mirror the place. One per race; moved if the target changes.
func _attach_car_probe(car: Node3D) -> void:
	if car == null or track == null:
		return
	var old := find_child("CarProbe", true, false)
	if old != null:
		if old.get_parent() == car:
			return
		old.get_parent().remove_child(old)
		old.queue_free()
	for child in track.get_children():
		var script: Script = child.get_script() as Script
		if script != null and script.has_method("make_car_probe"):
			var n: Variant = script.call("make_car_probe", tier)
			if n is Node3D:
				(n as Node3D).name = "CarProbe"
				car.add_child(n)
			return


## The place's own light for the tier, or null (the grey track has none).
func _place_lighting() -> Node3D:
	for child in track.get_children():
		var script: Script = child.get_script() as Script
		if script != null and script.has_method("make_lighting"):
			# config "light" picks one of the place's own lights (Kiln: "dusk", "night_rain"); without it the place decides.
			var light := str(config.get("light", ""))
			var two := false
			for method: Dictionary in script.get_script_method_list():
				if str(method["name"]) == "make_lighting":
					two = (method["args"] as Array).size() > 1
			var n: Variant = script.call("make_lighting", tier, light) if two and not light.is_empty() \
					else script.call("make_lighting", tier)
			# The place's own materials, rain and lamps follow the same light (the sky alone is not night rain).
			if two and not light.is_empty() and child.has_method("set_light"):
				child.call("set_light", light)
			if n is Node3D:
				(n as Node3D).name = "PlaceLight"
				return n
	return null


## Puts the player's graphics settings into effect on this race (the profile,
## Auto resolution and ray traced reflections through settings/graphics_apply.gd),
## then the reduced tier on each split screen view.
func _apply_graphics() -> void:
	var values := graphics_values()
	GraphicsApply.set_scene(self)
	GraphicsApply.apply(values)
	profile = GraphicsApply.profile
	if views.size() > 1:
		var reduced := RenderProfile.resolve({"gfx_preset": split_tier(views.size())})
		if views.size() > 2:
			reduced["shadows"]["mode"] = "orthogonal"
			reduced["reflections"]["ssr"] = false
		for v: Dictionary in views:
			RenderProfile.apply_viewport(reduced, v["viewport"] as Viewport)
		if sun != null:
			RenderProfile.apply_sun(reduced, sun)
		profile = reduced
		if ai_field != null:
			ai_field.set("rail_beyond_m", SPLIT_RAILS_M)
			ai_field.set("physics_within_m", SPLIT_PHYSICS_M)
	_rt_sig = ""


## The tier of each view in split screen (DESIGN.md 5B).
static func split_tier(view_count: int) -> String:
	if OS.has_feature("mobile"):
		return "low"
	return "high" if view_count <= 2 else "medium"


## Every car: a contact shadow, and the sun's shadow patch where the tier draws none.
func _ground_cars() -> void:
	var no_sun_shadow := tier in ["low", "medium"]
	for rc: RaceCar in race_cars:
		var node := rc.node
		if node == null:
			continue
		var body: Node3D = node.get_node_or_null("Body")
		var foot := ContactShadow.footprint_of(body if body != null else node)
		foot = Vector3(clampf(foot.x, 1.6, 2.6), foot.y, clampf(foot.z, 3.6, 5.2))
		var drop := rc.ride_height()
		var cs := ContactShadow.attach(node, foot)
		cs.position.y = 0.03 - drop + 0.05
		# A ground patch, not part of the car's body (race/car_model.gd has_primitive).
		cs.set_meta("not_body", true)
		# A crushed car is shorter than the patch drawn for its whole body: the patch shrinks with the damage and
		# grows back on repair (no hard dark rectangle past a crushed nose or stern).
		var dmg: Node = node.get_node_or_null("Damage")
		if dmg != null:
			var refit := func(_r: Variant = null) -> void:
				if is_instance_valid(cs) and is_instance_valid(node):
					var stage := float(node.get("damage_stage")) if "damage_stage" in node else 0.0
					cs.scale = Vector3(1.0 - 0.05 * stage, 1.0, 1.0 - 0.12 * stage)
			dmg.connect("damaged", refit)
			dmg.connect("repaired", refit)
		if no_sun_shadow and sun != null:
			var patch: Node3D = CarShadow.new()
			patch.call("setup", node, sun, Vector3(foot.x, 1.3, foot.z), drop)
			patch.name = "CarSunShadow_" + rc.id
			_pausable(patch)


## Ray traced reflections follow the field: the cars shown now (on or off
## rails, not retired), told again when that changes.
func _update_rt() -> void:
	var rt := get_node_or_null(GraphicsApply.RT_NODE)
	if rt == null:
		return
	var nodes: Array = []
	var sig := ""
	for rc: RaceCar in race_cars:
		if rc.node != null and is_instance_valid(rc.node) and rc.node.visible and not rc.eliminated:
			nodes.append(rc.node)
			var d: Object = ai_field.call("get_driver", rc.id) if ai_field != null else null
			sig += rc.id + ("r" if d != null and bool(d.get("on_rails")) else "p")
	if sig != _rt_sig:
		_rt_sig = sig
		rt.call("set_cars", nodes)


# --- Camera: the pre race sequence, slow motion ----------------------------------

## True with a display (a real game): the sequence and slow motion play by default.
func _presenting() -> bool:
	return DisplayServer.get_name() != "headless"


func _play_intro() -> void:
	var cams: Array = []
	for v: Dictionary in views:
		cams.append(v["camera"])
	if cams.is_empty() and camera != null:
		cams.append(camera)
	if cams.is_empty():
		return
	var me: Node3D = car if car != null else (race_cars[0] as RaceCar).node
	var rival: Node3D = null
	for rc: RaceCar in race_cars:
		if not str(config.get("rival", "")).is_empty() and rc.id == str(config.get("rival")):
			rival = rc.node
	manager.call("set_hold_grid", true)
	_set_ui_hidden(true)
	var opts := {"camera": cams[0], "parent": self, "track_id": str(config.get("track", "grey")), "rival": rival}
	if cams.size() > 1:
		opts["cameras"] = cams
	intro = Intro.play(track, race_cars, me, opts)
	if intro == null:
		_intro_done(true)
		return
	intro.connect("finished", _intro_done)
	var a: Node = feedback.call("audio") if feedback != null else null
	if a != null and a.has_method("intro_beat"):
		intro.connect("beat", func(kind: String, index: int) -> void: a.call("intro_beat", kind, index))


func _intro_done(_skipped: bool) -> void:
	intro = null
	_set_ui_hidden(false)
	if manager != null:
		manager.call("set_hold_grid", false)


## Skips the pre race sequence when it allows (tests, a press).
func skip_intro() -> bool:
	if intro == null or not is_instance_valid(intro):
		return false
	return bool(intro.call("skip"))


## The displays, touch buttons and nameplates off while the sequence plays.
func _set_ui_hidden(on: bool) -> void:
	var layers: Array = []
	for v: Dictionary in views:
		layers.append(v["hud"])
	if hud != null and not layers.has(hud):
		layers.append(hud)
	if touch != null:
		layers.append(touch)
	for layer: Variant in layers:
		if layer == null or not is_instance_valid(layer):
			continue
		var cl := layer as CanvasLayer
		if on:
			_hidden_ui[cl.get_instance_id()] = cl.visible
			cl.visible = false
		elif _hidden_ui.has(cl.get_instance_id()):
			cl.visible = bool(_hidden_ui[cl.get_instance_id()])
	if not on:
		_hidden_ui = {}
	for rc: RaceCar in race_cars:
		if rc.node != null and rc.node.has_method("set_tag_visible"):
			rc.node.call("set_tag_visible", not on)


## The player's wreck (one human): the crash camera, in slow motion when allowed.
func _on_wreck(car_id: String, point: Vector3, _strength: float) -> void:
	if crash != null:
		return
	if manager == null or camera == null or views.size() > 1:
		return
	var me := manager.call("get_car", car_id) as RaceCar
	if me == null or not me.is_player or me.controller != "human":
		return
	var slow := bool(config.get("slow_motion", _presenting())) and bool(manager.call("slow_motion_allowed"))
	var r: Dictionary = camera.call("play_wreck", point, slow)
	if bool(r.get("played", false)) and float(r.get("time_scale", 1.0)) < 1.0 and slow:
		if _slow_from < 0.0:
			_slow_from = Engine.time_scale
		Engine.time_scale = float(r["time_scale"])
		if not camera.is_connected("scene_finished", _on_scene_finished):
			camera.connect("scene_finished", _on_scene_finished, CONNECT_ONE_SHOT)


func _on_scene_finished(_name: String) -> void:
	_end_slow_motion()


## Puts the time scale back from slow motion (scene end, pause, results, leaving).
func _end_slow_motion() -> void:
	if _slow_from >= 0.0:
		Engine.time_scale = _slow_from
		_slow_from = -1.0


## True while the crash camera's slow motion runs.
func slow_motion_on() -> bool:
	return _slow_from >= 0.0 or (crash != null and bool(crash.call("scene_active")))


func _on_state(state: String) -> void:
	if crash != null and (state == Manager.PAUSED or state == Manager.RESULTS):
		crash.call("skip")
		_restore_scale()
	if state == Manager.PAUSED or state == Manager.RESULTS:
		_end_slow_motion()


## Seconds of racing the player has left, roughly (the takedown inset stays quiet in the last 15 s).
func _crash_time_left() -> float:
	var p: RaceCar = manager.get("player")
	if p == null or p.node == null:
		return INF
	var spd := float(p.node.get("speed")) if "speed" in p.node else 30.0
	return maxf(0.0, float(manager.get("race_len")) - p.d) / maxf(spd, 20.0)


## The replay, the hit and the photo finish take the screen: the display fades, a small skip line stays, and
## the photo finish is called in the display's own call style (not the director's plain text).
func _on_crash_scene_started(scene_name: String) -> void:
	if hud == null or not scene_name in ["replay", "hit", "cut", "photo", "wreck"]:
		return
	hud.call("set_scene_hold", true, "Photo finish" if scene_name == "photo" else "")
	var plain: Variant = crash.get("_banner")
	if scene_name == "photo" and plain is Control:
		(plain as Control).visible = false


## A method (not a lambda), so the connection goes with the race when it is freed.
func _on_crash_scene_finished(_scene_name: String, _skipped: bool) -> void:
	_restore_scale()
	if hud != null and is_instance_valid(hud):
		hud.call("set_scene_hold", false)


func _restore_scale() -> void:
	if _scale_before > 0.0 and (crash == null or str(crash.get("scene")) == ""):
		Engine.time_scale = _scale_before


func _exit_tree() -> void:
	_end_slow_motion()
	if _scale_before > 0.0:
		Engine.time_scale = _scale_before
	var bus := Events.bus()
	if bus.wreck.is_connected(_on_wreck):
		bus.wreck.disconnect(_on_wreck)
	if GraphicsApply.scene() == self:
		GraphicsApply.set_scene(null)


## The slot list: config "slots", or the old keys (one human, rail opponents).
func _slots() -> Array:
	if config.has("slots"):
		var out: Array = []
		var humans := 0
		for s: Dictionary in config["slots"]:
			var slot := s.duplicate()
			var kind := str(slot.get("kind", "rail"))
			if kind in ["human", "remote"] and not slot.has("id"):
				humans += 1
				slot["id"] = "p%d" % humans
			elif kind in ["human", "remote"]:
				humans += 1
			out.append(slot)
		return out
	var mode := str(config.get("mode", Manager.CIRCUIT))
	var count := _grid_size(mode)
	var ids: Array = config.get("cars", ROSTER)
	var kind := "ai" if opponents_kind() == "ai" and ResourceLoader.exists(FIELD) else "rail"
	var out: Array = []
	if kind == "ai":
		out = field_slots(count - 1)
	else:
		for i in count - 1:
			var driver := str(ids[i]) if i < ids.size() else "rail_%d" % (i + 1)
			out.append({"id": driver, "kind": kind, "name": driver.capitalize() if i < ids.size() else "Pacer %d" % (i + 1)})
	var me := {"id": "p1", "kind": "human", "device": "any", "car": str(config.get("player_car", "blade")), "name": "You",
			"loaner": bool(config.get("player_loaner", false))}
	out.insert(clampi(int(config.get("player_slot", count - 1)), 0, count - 1), me)
	return out


func _make_car(slot: Dictionary, index: int, rail_index: int, skills: Dictionary) -> RaceCar:
	var kind := str(slot.get("kind", "rail"))
	var id := str(slot.get("id", "car_%d" % index))
	var model := str(slot.get("car", "blade"))
	var label := str(slot.get("name", id.capitalize()))
	var level := ""
	var r := EventRules.roster()
	if r != null and bool(r.call("has_car", model)):
		level = str(r.call("level_of", model))
	if kind == "rail" or (kind == "ai" and ai_field == null):
		var band: Array = PACE.get(str(config.get("difficulty", "pro")), PACE["pro"])
		var paces: Array = config.get("rail_paces", [])
		var opponents := maxi(_count_rails() - 1, 1)
		var pace: float = float(paces[rail_index]) if rail_index < paces.size() else \
				float(slot.get("pace", lerpf(float(band[1]), float(band[0]), float(rail_index) / opponents)))
		var rail: Node3D = RailCar.new()
		rail.name = "Rail_" + id
		_pausable(rail)
		rail.call("setup", track, label, COLOURS[rail_index % COLOURS.size()], pace, [0.0, 1.2, -1.2][rail_index % 3],
				model, EventRules.level_rank(level) if not level.is_empty() else 0)
		var rc := RaceCar.new(id, label, rail)
		rc.controller = "rail"
		rc.car_model = model
		rc.level = level
		return rc
	var node: RigidBody3D = CarScript.new()
	node.name = "Car_" + id
	if drivers().has(id):
		node.set_meta("driver_id", id)      # a story/drivers.json rival: "vex", "sable" ...
	elif kind in ["human", "remote"] and id != "p1":
		node.set_meta("driver_id", "versus_" + id.trim_prefix("p"))
	if "car_id" in node:
		node.set("car_id", id)
	# The body through the shared look loader: the roster id (car_id stays the
	# bus id), the camera's detail for humans, "far" for the rest until the
	# feedback node finds them near a camera.
	if "look_id" in node:
		node.set("look_id", model)
	if "look_role" in node:
		node.set("look_role", "camera" if kind in ["human", "remote"] else "far")
	# Head on hits wreck the car (DESIGN.md section 4: wreck_threshold).
	if "impact_wrecks" in node:
		node.set("impact_wrecks", true)
	var stats := EventRules.stats_for(model, config)
	if kind == "human" and str(slot.get("id", "")) == "p1" and not bool(slot.get("loaner", false)):
		# The player's own car races with its upgrades (Balanced ignores them).
		stats = GameData.economy().call("race_stats", model, stats, str(config.get("fairness", "")) == "balanced")
	elif kind in ["ai", "rail"] and int(config.get("opponent_rating", 0)) > 0:
		# Career and story opponents are set to the race's rating, never to the player's car.
		var o: Dictionary = Rating.opponent_stats(model, int(config["opponent_rating"]))
		stats["top_speed"] = float(o["top_kmh"]) / 3.6
		stats["launch_acceleration"] = float(o["launch"])
		stats["tyre_grip"] = float(o["grip"])
		stats["brake_deceleration"] = float(o["brake"])
	EventRules.apply(node, stats, skills)
	_pausable(node)
	# Dents, loose parts and crash effects; repaired on respawn (bus respawned).
	var damage: Node = CarDamage.new()
	damage.name = "Damage"
	damage.set("tier", str(config.get("tier", tier)))
	damage.set("realistic", bool(config.get("realistic_damage", false)))
	node.add_child(damage)
	var human := kind in ["human", "remote"]
	var rc := RaceCar.new(id, label, node, human)
	rc.car_model = model
	rc.level = level
	rc.drive_type = str(stats.get("drive_type", "wheels"))
	rc.loaner = bool(slot.get("loaner", false))
	rc.skills_on = bool(skills["skills_on"])
	rc.skill_rank_cap = int(skills["rank_cap"])
	if kind == "human":
		rc.controller = "human"
		rc.device = str(slot.get("device", "any"))
	elif kind == "remote":
		rc.controller = "remote"
		rc.device = "remote"
		node.set("input_enabled", false)
	else:
		rc.controller = "ai"
		node.set("input_enabled", false)
		var style := str(slot.get("style", ""))
		if style.is_empty():
			style = str(drivers().get(id, {}).get("ai_style", ""))
		ai_field.call("add_driver", node, id, str(config.get("difficulty", "pro")),
				{"seed": int(config.get("seed", 1)) * 31 + index, "style": style,
				"rival": bool(slot.get("rival", false)) or (not str(config.get("rival", "")).is_empty() and str(config.get("rival")) == id)})
	_attach_skills(rc, skills)
	if kind == "human" and str(slot.get("id", "")) == "p1" and not rc.loaner:
		_wear_player_paint(node, model)
	if car == null and kind == "human":
		car = node
	return rc


## The paint the player equipped in the garage for this car (stock when none). Only p1's
## own car wears it; opponents keep their own paint.
func _wear_player_paint(node: Node, model: String) -> void:
	var colour := GarageData.paint_colour_for(GameData.profile_data(), model)
	var body: Variant = node.get("_model")
	if colour.a > 0.0 and body is Node3D:
		CarLook.set_paint(body as Node3D, colour)


## A skill runner on a physics car whose roster car has skills (see the header).
func _attach_skills(rc: RaceCar, skills: Dictionary) -> void:
	var node := rc.node as RigidBody3D
	if node == null or not ("skills" in node) or (node.get("skills") as Array).is_empty():
		return
	var cap := int(skills.get("rank_cap", 0))
	var mode := "off" if not bool(skills.get("skills_on", true)) else ("capped" if cap == 1 else "on")
	var ranks := {}
	if rc.is_player and not rc.loaner:
		ranks = player_ranks(rc.car_model)
	if cap > 1:
		for k: String in ranks:
			ranks[k] = mini(int(ranks[k]), cap)
	SkillRunner.attach(node, [], ranks, mode)


## The ranks p1 holds for a car's skills ({skill: 1..3}; Rank I is implied):
## config "skill_ranks" when given, else the profile's.
func player_ranks(model: String) -> Dictionary:
	if config.has("skill_ranks"):
		return (config["skill_ranks"] as Dictionary).duplicate()
	var p: RefCounted = Profile.shared()
	if p == null:
		return {}
	var all: Dictionary = (p.get("data") as Dictionary).get("skill_ranks", {})
	var mine: Variant = all.get(model, {})
	return (mine as Dictionary).duplicate() if mine is Dictionary else {}


## "ai" or "rail": config "opponents", else "rail" for a test that fixes rail paces, else "ai".
func opponents_kind() -> String:
	return str(config.get("opponents", "rail" if config.has("rail_paces") else "ai"))


## Opponents on full physics at once: no limit off a phone, PHONE_PHYSICS on
## one (PHONE_PHYSICS_LOW on its low tier); config "max_full_physics" first.
func physics_budget() -> int:
	if config.has("max_full_physics"):
		return int(config["max_full_physics"])
	if not (OS.has_feature("mobile") or bool(config.get("phone", false))):
		return -1
	var tier := str(config.get("tier", ""))
	if tier.is_empty():
		tier = Store.shared_tier()
	return PHONE_PHYSICS_LOW if tier == "low" else PHONE_PHYSICS


## The ten drivers by id (story/drivers.json): name, ai_style, cars by level.
static func drivers() -> Dictionary:
	if not _drivers_cache.is_empty():
		return _drivers_cache
	var f := FileAccess.open(DRIVERS_PATH, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary:
		for row: Variant in (parsed as Dictionary).get("drivers", []):
			if row is Dictionary and (row as Dictionary).has("id"):
				_drivers_cache[str(row["id"])] = row
	return _drivers_cache


## The field's slots for `count` opponents (see the header): the Rival first,
## then config "cars" (driver ids) or the drivers in order, then pacers.
func field_slots(count: int) -> Array:
	var r := EventRules.roster()
	var levels: Array = EventRules.LEVELS
	var cap := str(config.get("level_cap", ""))
	var mine := str(config.get("player_car", "blade"))
	if cap.is_empty():
		cap = str(r.call("level_of", mine)) if r != null and bool(r.call("has_car", mine)) else "common"
	if not levels.has(cap):
		cap = "common"
	var below: String = levels[maxi(levels.find(cap) - 1, 0)]
	var rule := str(config.get("drive_rule", "any"))
	var rival := str(config.get("rival", ""))
	var order: Array = []
	if not rival.is_empty():
		order.append(rival)
	for id: Variant in config.get("cars", ROSTER):
		if str(id) != rival:
			order.append(str(id))
	var copies := clampi(ceili(count / 4.0), 2, MAX_COPIES)
	var used := {}
	var out: Array = []
	var k := 0
	for i in count:
		var id: String = order[i] if i < order.size() else "pacer_%d" % (i + 1)
		var row: Dictionary = drivers().get(id, {})
		var lvl := cap
		if id != rival:
			lvl = cap if k % 2 == 0 else below
			k += 1
		var model := signature_car(row, lvl, rule)
		if int(used.get(model, 0)) >= copies or model.is_empty():
			model = _least_used(lvl, rule, used, model)
		used[model] = int(used.get(model, 0)) + 1
		var label := str(row.get("name", id.capitalize() if i < order.size() else "Pacer %d" % (i + 1)))
		out.append({"id": id, "kind": "ai", "car": model, "name": label, "style": str(row.get("ai_style", "")),
				"rival": id == rival})
	return out


## A driver's car at a level under a drive rule: their car of that level,
## else of their nearest lower level that fits, else "" (the caller then picks
## a car of the level). Never a car above the level.
static func signature_car(row: Dictionary, level: String, rule: String) -> String:
	var cars: Dictionary = row.get("cars", {})
	var levels: Array = EventRules.LEVELS
	for j in range(maxi(levels.find(level), 0), -1, -1):
		var c := str(cars.get(levels[j], ""))
		if not c.is_empty() and _fits(c, rule):
			return c
	return ""


static func _fits(model: String, rule: String) -> bool:
	if rule != "wheels" and rule != "hover":
		return true
	var r := EventRules.roster()
	if r == null or not bool(r.call("has_car", model)):
		return rule == "wheels"
	return str((r.call("car", model) as Dictionary).get("drive_type", "wheels")) == rule


## The least used roster car of a level that fits the rule (else of any lower level, else fallback).
static func _least_used(level: String, rule: String, used: Dictionary, fallback: String) -> String:
	var r := EventRules.roster()
	if r == null:
		return fallback if not fallback.is_empty() else "blade"
	var levels: Array = EventRules.LEVELS
	for j in range(levels.find(level), -1, -1):
		var best := ""
		for c: String in r.call("cars_at_level", levels[j]):
			if _fits(c, rule) and (best.is_empty() or int(used.get(c, 0)) < int(used.get(best, 0))):
				best = c
		if not best.is_empty():
			return best
	return fallback if not fallback.is_empty() else "blade"


func _count_rails() -> int:
	var n := 0
	for s: Dictionary in _slots_raw():
		if str(s.get("kind", "rail")) == "rail" or (str(s.get("kind")) == "ai" and ai_field == null):
			n += 1
	return n


func _slots_raw() -> Array:
	if config.has("slots"):
		return config["slots"]
	var count := _grid_size(str(config.get("mode", Manager.CIRCUIT)))
	var out: Array = []
	for i in count - 1:
		out.append({"kind": "rail"})
	return out


func _grid_size(mode: String) -> int:
	match mode:
		Manager.TIME_ATTACK:
			return 1
		Manager.KNOCKOUT:
			return 6
	if config.has("grid"):
		return clampi(int(config["grid"]), 1, 12)
	return 6 if OS.has_feature("mobile") else 12


# --- Views ---------------------------------------------------------------------

func _build_single_view(me: RaceCar) -> void:
	camera = CameraScript.new()
	camera.name = "ChaseCamera"
	camera.set("target", me.node if me != null else (race_cars[0] as RaceCar).node)
	_attach_car_probe(camera.get("target") as Node3D)
	_pausable(camera)
	camera.current = true
	spectate_camera = Camera3D.new()
	spectate_camera.name = "SpectateCamera"
	spectate_camera.far = 3000.0
	_pausable(spectate_camera)
	touch = TouchScript.new()
	touch.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(touch)
	hud = RaceHud.new()
	hud.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(hud)
	hud.call("bind", manager, me.node if me != null else null, me)
	hud.call("set_touch_mode", touch.visible)
	touch.visibility_changed.connect(func() -> void: hud.call("set_touch_mode", touch.visible))
	hud.connect("pause_pressed", func() -> void: toggle_pause())
	hud.connect("skip_pressed", func() -> void: manager.call("skip_to_results"))
	if me != null:
		views.append({"id": me.id, "car": me, "camera": camera, "hud": hud, "viewport": get_viewport(), "container": null,
				"colour": HUMAN_COLOURS[0]})


## Rects of n views inside size: 2 side by side or stacked, 3 or 4 in quarters.
static func view_rects(n: int, style: String, size: Vector2) -> Array:
	var g := VIEW_GAP * 0.5
	var w := size.x
	var h := size.y
	if n <= 1:
		return [Rect2(Vector2.ZERO, size)]
	if n == 2:
		if style == "stacked":
			return [Rect2(0, 0, w, h * 0.5 - g), Rect2(0, h * 0.5 + g, w, h * 0.5 - g)]
		return [Rect2(0, 0, w * 0.5 - g, h), Rect2(w * 0.5 + g, 0, w * 0.5 - g, h)]
	var qw := w * 0.5 - g
	var qh := h * 0.5 - g
	return [Rect2(0, 0, qw, qh), Rect2(w * 0.5 + g, 0, qw, qh), Rect2(0, h * 0.5 + g, qw, qh), Rect2(w * 0.5 + g, h * 0.5 + g, qw, qh)]


func _build_split(local: Array) -> void:
	split_layer = CanvasLayer.new()
	split_layer.name = "SplitScreen"
	split_layer.layer = -1
	split_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(split_layer)
	var back := ColorRect.new()
	back.name = "Gaps"
	back.color = Color(0.0, 0.0, 0.0)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	split_layer.add_child(back)
	var colours := {}
	for i in local.size():
		var rc: RaceCar = local[i]
		colours[rc.id] = HUMAN_COLOURS[i % HUMAN_COLOURS.size()]
		var box := SubViewportContainer.new()
		box.name = "View_" + rc.id
		box.stretch = true
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		split_layer.add_child(box)
		var vp := SubViewport.new()
		vp.name = "Viewport"
		vp.own_world_3d = false
		vp.audio_listener_enable_3d = i == 0
		vp.handle_input_locally = false
		box.add_child(vp)
		var cam: Camera3D = CameraScript.new()
		cam.name = "ChaseCamera"
		cam.set("target", rc.node)
		cam.process_mode = Node.PROCESS_MODE_PAUSABLE
		vp.add_child(cam)
		cam.current = true
		var view_hud: CanvasLayer = RaceHud.new()
		view_hud.name = "RaceHud"
		view_hud.process_mode = Node.PROCESS_MODE_ALWAYS
		vp.add_child(view_hud)
		view_hud.call("bind", manager, rc.node, rc)
		view_hud.call("set_view_colour", colours[rc.id])
		view_hud.connect("pause_pressed", func() -> void: toggle_pause())
		views.append({"id": rc.id, "car": rc, "container": box, "viewport": vp, "camera": cam, "hud": view_hud,
				"colour": colours[rc.id]})
		if i == 0:
			camera = cam
			hud = view_hud
	if local.size() == 3:
		race_map = RaceMap.new()
		race_map.name = "RaceMap"
		race_map.mouse_filter = Control.MOUSE_FILTER_IGNORE
		split_layer.add_child(race_map)
		race_map.call("bind", manager, colours)
	get_viewport().size_changed.connect(_arrange_split)
	_arrange_split()


func _arrange_split() -> void:
	if split_layer == null:
		return
	var size := get_viewport().get_visible_rect().size
	(split_layer.get_node("Gaps") as Control).size = size
	var rects := view_rects(views.size(), str(config.get("split", "side")), size)
	for i in views.size():
		var box: SubViewportContainer = views[i]["container"]
		var r: Rect2 = rects[i]
		box.position = r.position.floor()
		box.size = r.size.floor()
		(views[i]["viewport"] as SubViewport).size = Vector2i(r.size.floor())
		views[i]["rect"] = Rect2(r.position.floor(), r.size.floor())
	if race_map != null and rects.size() > 3:
		race_map.position = (rects[3] as Rect2).position
		race_map.size = (rects[3] as Rect2).size


func _build_world() -> void:
	var world_env := WorldEnvironment.new()
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.36, 0.5, 0.7)
	sky_mat.sky_horizon_color = Color(0.72, 0.76, 0.8)
	sky_mat.ground_horizon_color = Color(0.5, 0.52, 0.55)
	sky_mat.ground_bottom_color = Color(0.2, 0.2, 0.22)
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.fog_enabled = true
	env.fog_light_color = Color(0.7, 0.74, 0.8)
	env.fog_density = 0.0012
	world_env.environment = env
	_pausable(world_env)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-50.0, -35.0, 0.0)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	_pausable(sun)


func toggle_pause() -> void:
	if not get_signal_connection_list("pause_requested").is_empty():
		pause_requested.emit()
		return
	var paused: bool = manager.get("state") == Manager.PAUSED
	manager.call("pause", not paused)


func _unhandled_input(event: InputEvent) -> void:
	if manager == null:
		return
	if event.is_action_pressed(InputSetup.RESET):
		var slot := _reset_slot(event)
		if not slot.is_empty():
			manager.call("request_reset", slot)
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_P:
		toggle_pause()
		get_viewport().set_input_as_handled()


## Whose car the shared Reset action puts back: a gamepad's own slot is handled
## by race/slot_input.gd (its Y), a keyboard resets the keys_left slot, and the
## shared controls ("any", touch) reset p1.
func _reset_slot(event: InputEvent) -> String:
	var shared := ""
	var keys := ""
	for rc: RaceCar in race_cars:
		if not rc.is_player or rc.controller != "human":
			continue
		if rc.device in ["any", "touch", ""] and shared.is_empty():
			shared = rc.id
		elif rc.device == "keys_left":
			keys = rc.id
	if event is InputEventKey and not keys.is_empty():
		return keys
	return shared


func _process(_delta: float) -> void:
	if manager == null:
		return
	_update_rt()
	var state: String = manager.get("state")
	if split_layer != null:
		_follow_split()
		_split_camera_input()
		return
	if spectate_camera == null:
		return
	var spectating := state == Manager.SPECTATE or state == Manager.ELIMINATED
	if spectating:
		var leader := _leader()
		if leader != null:
			var fwd := -leader.global_transform.basis.z
			var want := leader.global_position - fwd * 9.0 + Vector3.UP * 3.5
			spectate_camera.global_position = spectate_camera.global_position.lerp(want, 0.15) \
					if spectate_camera.current else want
			spectate_camera.look_at(leader.global_position + Vector3.UP * 1.0 + fwd * 4.0, Vector3.UP)
		spectate_camera.current = true
	elif not camera.current:
		camera.current = true


func _leader() -> Node3D:
	for c: RaceCar in manager.call("ranked"):
		if not c.eliminated:
			return c.node
	return null


## Split screen: each view's camera takes look back and change view from its own device.
func _split_camera_input() -> void:
	if slot_inputs == null:
		return
	for v: Dictionary in views:
		var rc: RaceCar = v["car"]
		var cam: Node = v["camera"]
		if rc.device in ["any", "touch", ""] or cam == null:
			continue
		var i: Dictionary = slot_inputs.call("camera_input", rc.device, rc.id)
		cam.set("look_back", bool(i["look_back"]))
		if bool(i["cycle"]):
			cam.call("cycle_view")


## In split screen a knocked out human's view follows the leader.
func _follow_split() -> void:
	for v: Dictionary in views:
		var rc: RaceCar = v["car"]
		var cam: Node = v["camera"]
		var want: Node3D = rc.node
		if rc.eliminated:
			var leader := _leader()
			if leader != null:
				want = leader
		if cam.get("target") != want:
			cam.set("target", want)
			cam.call("snap")


func _on_results_chosen(choice: String) -> void:
	if _dismissed:
		return
	_dismissed = true
	_end_slow_motion()
	for v: Dictionary in views:
		var cam: Node = v["camera"]
		if cam != null and is_instance_valid(cam) and cam.has_method("stop_scene"):
			cam.call("stop_scene")
	dismissed.emit(choice, manager.get("results"))
