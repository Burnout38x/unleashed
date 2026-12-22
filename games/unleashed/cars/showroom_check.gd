extends SceneTree
## Screenshot rig for car looks (S12). Needs a real window (not --headless).
##   godot --path <U> --resolution 1600x900 [--rendering-method gl_compatibility] \
##       --script res://games/unleashed/cars/showroom_check.gd -- [--car blade] [--tag fwd] [--out <dir>] [--tier high]
##       [--role camera|garage] [--shots front34,side,...]
## Writes <out>/<car>_<tag>_<shot>.png for: front34, side, rear34, roles_in_use (camera,
## near and far at 5, 25 and 80 m), roles_5m (all three at 5 m), night, low_front (low
## from the nose), wheel (front left wheel close up), cabin (down through the canopy),
## rear_low (diffuser). The single car shots use --role.
## Added for the roster cars (S12 three more cars): --car <id> picks the car (any
## id with a cars/<id>.json); "wheel" aims at the car's own front left wheel or
## pad node, "pad" is the same shot from lower down, under a hover car's pod;
## "cabin" follows the car's height; "lineup" puts the --lineup cars (default
## blade,bruiser,pip,skiff) side by side, noses to the camera; "far100" and
## "far100_side" show the same line up from 100 m for the silhouette.
## Default out: <U>/build-cars. The sky is card/sky.hdr, the ground a neutral grey.
## Added for Blade's third detail pass: --lights <list> sets the light states of
## every single car shot (comma list of lights_on, brake, reverse, indicator_left,
## indicator_right, or "off"); --decals on|off shows the race trim (default off,
## the showroom look); close ups: head (headlight), head_unlit, tail (lights on),
## tail_brake (braking), tail_states (brake, reverse, left indicator),
## glass_straight, glass_grazing, glass_inside, badge_nose, badge_tail,
## badge_wheel, badge_glass, paint_sun, paint_shade, caliper, night_lights;
## place_chase and place_front put the car on Saltline's grid in the place's own
## light (the tier from --tier, the place model of the renderer) at chase camera
## distance and front three quarter.
## Added for the generated cars: shot "race_chase" runs a short race on
## --race-track (saltline or lowtide) with the player in --car driven by the
## test autopilot and the --lineup cars on the racing line, and captures the
## race's own chase camera mid corner (the car turning, after the start).
## Added for the generated car trial: --with <car id> puts a second car beside
## the first on the grid in place_chase and place_front (the first 1.6 m to the
## left, the second 1.6 m to the right, same camera), to compare two looks.

const CarLook := preload("res://games/unleashed/cars/car_look.gd")
const RenderProfile := preload("res://games/unleashed/render/render_profile.gd")
const SALTLINE_LIGHTING := "res://games/unleashed/tracks/saltline/lighting/saltline_lighting.gd"
const SALTLINE_DIR := "res://games/unleashed/tracks/saltline/"
## The states the close ups set (DESIGN: lit and unlit both shown).
const SHOT_LIGHTS := {
	"head_unlit": "off", "tail": "lights_on", "tail_brake": "lights_on,brake",
	"tail_states": "lights_on,brake,reverse,indicator_left", "night_lights": "lights_on",
	"head": "lights_on", "night_head": "lights_on", "night_tail": "lights_on,brake",
}

var out_dir := ""
var car := "blade"
var tag := "fwd"
var tier := "high"
## The role of the single car shots: "camera", or "garage" for the garage and photo model.
var role := "camera"
var shots := ["front34", "side", "rear34", "roles_in_use", "roles_5m", "night", "low_front", "wheel", "cabin", "rear_low"]
var lineup := ["blade", "bruiser", "pip", "skiff"]
var real_field := false
var world: Node3D
var cam: Camera3D
var env: WorldEnvironment
var sun: DirectionalLight3D
var shot_i := 0
var frame := 0
var sky_tex: Texture2D
## Light states for the single car shots (empty: the shared materials' defaults).
var lights := ""
var decals := "off"
var place_profile := {}
## A second car beside the first in the place shots (empty: none).
var with_car := ""
## The race shot: track id, the race, the autopilot driving the player, seconds racing.
var race_track := "saltline"
var race_node: Node
var pilot: RefCounted
var race_clock := 0.0
## --race-finish: run the race (one lap) to its results instead of a capture, and
## report what the player's car did (no window needed: run it --headless --fixed-fps 60).
var race_finish := false
var race_seen := {"brake_lit": false, "steer_max": 0.0, "spin": false, "errors": 0}
const Race := preload("res://games/unleashed/race/race.gd")
const Autopilot := preload("res://games/unleashed/tests/autopilot.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		match args[i]:
			"--out": out_dir = args[i + 1]
			"--car": car = args[i + 1]
			"--tag": tag = args[i + 1]
			"--tier": tier = args[i + 1]
			"--role": role = args[i + 1]
			"--shots": shots = Array(args[i + 1].split(","))
			"--lineup": lineup = Array(args[i + 1].split(","))
			"--field": real_field = args[i + 1] == "ai"   # race_chase with real computer drivers (they switch near and far detail; the rail stand-ins always show the far model)
			"--lights": lights = args[i + 1]
			"--decals": decals = args[i + 1]
			"--with": with_car = args[i + 1]
			"--race-track": race_track = args[i + 1]
			"--race-finish": race_finish = true
	if out_dir == "":
		out_dir = ProjectSettings.globalize_path("res://build-cars")
	DirAccess.make_dir_recursive_absolute(out_dir)
	var img := Image.load_from_file(ProjectSettings.globalize_path("res://card/sky.hdr"))
	if img != null:
		sky_tex = ImageTexture.create_from_image(img)
	_setup(shots[0])


func _physics_process(delta: float) -> bool:
	if pilot != null and race_node != null and is_instance_valid(race_node):
		var m: Node = race_node.get("manager")
		if m != null and str(m.get("state")) == "Racing":
			pilot.call("drive_track", delta)
			race_clock += delta
	return false


func _process(_delta: float) -> bool:
	if race_node != null:
		return _race_frame()
	frame += 1
	if frame == 45:
		var image := root.get_viewport().get_texture().get_image()
		var path := "%s/%s_%s_%s.png" % [out_dir, car, tag, shots[shot_i]]
		image.save_png(path)
		print("SHOT ", path)
		shot_i += 1
		frame = 0
		if shot_i >= shots.size():
			print("SHOWROOM DONE %d" % shots.size())
			if not place_profile.is_empty():
				RenderProfile.restore()
			quit(0)
			return true
		_setup(shots[shot_i])
	return false


func _setup(shot: String) -> void:
	if world != null:
		world.queue_free()
	world = Node3D.new()
	root.add_child(world)
	if shot.begins_with("place_"):
		_place(shot)
		return
	if shot == "race_chase":
		_race_setup()
		return
	var night := shot.begins_with("night")
	env = WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var pano := PanoramaSkyMaterial.new()
	pano.panorama = sky_tex
	pano.energy_multiplier = 0.02 if night else 1.0
	sky.sky_material = pano
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_AGX if "TONE_MAPPER_AGX" in Environment else Environment.TONE_MAPPER_ACES
	e.tonemap_exposure = 1.0
	e.glow_enabled = true
	e.glow_intensity = 0.6 if night else 0.25
	e.glow_hdr_threshold = 1.2
	e.ssao_enabled = true
	# High tier and up draw screen space reflections: the showroom does too, so
	# the paint mirrors the floor (third detail pass)
	e.ssr_enabled = true
	e.ssr_max_steps = 96
	e.ssao_radius = 0.6
	e.ssao_intensity = 1.4
	env.environment = e
	world.add_child(env)
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, -35, 0)
	sun.light_energy = 0.0 if night else 1.6
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 120.0
	world.add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(400, 400)
	ground.mesh = plane
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.34, 0.34, 0.35) if not night else Color(0.2, 0.2, 0.21)
	gm.roughness = 0.86
	ground.material_override = gm
	world.add_child(ground)
	cam = Camera3D.new()
	cam.fov = 40.0
	world.add_child(cam)
	match shot:
		"front34":
			_car(role, Vector3.ZERO)
			_look(Vector3(-4.6, 1.45, -5.4), Vector3(0, 0.45, 0))
		"side":
			_car(role, Vector3.ZERO)
			_look(Vector3(-8.2, 0.85, 0), Vector3(0, 0.5, 0))
		"rear34":
			_car(role, Vector3.ZERO)
			_look(Vector3(4.4, 1.5, 5.6), Vector3(0, 0.45, 0))
		"night", "night_lights":
			_car(role, Vector3.ZERO)
			if shot == "night_lights":
				CarLook.set_lights(world.get_child(world.get_child_count() - 1) as Node3D, _states("lights_on"))
			var street := OmniLight3D.new()
			street.position = Vector3(6, 7, 4)
			street.light_energy = 2.0
			street.omni_range = 16.0
			street.light_color = Color(1.0, 0.85, 0.7)
			world.add_child(street)
			_look(Vector3(-5.0, 1.3, -6.2), Vector3(0, 0.45, -1.0))
		"roles_in_use":
			cam.fov = 50.0
			_car("camera", Vector3(0, 0, 0))
			_car("near", Vector3(2.8, 0, -20))
			_car("far", Vector3(-4.5, 0, -75))
			_look(Vector3(-1.5, 1.4, 5.0), Vector3(-0.6, 0.6, -10))
		"roles_5m":
			_car("camera", Vector3(-2.4, 0, 0))
			_car("near", Vector3(0, 0, 0))
			_car("far", Vector3(2.4, 0, 0))
			# side by side, nose to camera, 5 m to the middle car
			for c in world.get_children():
				if c.name.begins_with("CarLook"):
					(c as Node3D).rotation_degrees.y = 180.0 - 25.0
			_look(Vector3(0, 1.3, 5.0), Vector3(0, 0.55, 0))
		"low_front":
			# a low shot from the nose's left: splitter, air slot, underbody
			cam.fov = 38.0
			_car(role, Vector3.ZERO)
			_look(Vector3(-1.9, 0.22, -5.2), Vector3(0, 0.32, -0.6))
		"wheel", "pad":
			# the front left wheel (or hover pad) close up, aimed at the car's own node
			cam.fov = 30.0
			var wl := _car(role, Vector3.ZERO)
			var c := _front_left(wl)
			if shot == "pad":
				_look(c + Vector3(-1.7, -0.35, -1.25), c + Vector3(0.0, 0.02, 0.0))
			else:
				_look(c + Vector3(-1.57, 0.29, -1.13), c)
		"cabin":
			# down into the cabin through the canopy, from the left and above
			cam.fov = 46.0
			var cl := _car(role, Vector3.ZERO)
			var top := _box(cl).end.y
			_look(Vector3(-1.2, top + 0.30, -0.62), Vector3(0.12, top - 0.57, 0.12))
		"lineup", "far100", "far100_side":
			cam.fov = 40.0 if shot == "lineup" else 6.0
			var gap := 2.9 if shot != "far100_side" else 5.2
			for k in lineup.size():
				var x := (k - (lineup.size() - 1) * 0.5) * gap
				var lk := CarLook.make(str(lineup[k]), role if shot == "lineup" else "far", tier)
				lk.position = Vector3(x, 0, 0)
				lk.rotation_degrees.y = 180.0 - 20.0 if shot != "far100_side" else 90.0
				world.add_child(lk)
				lk.name = "CarLook_" + str(lineup[k])
			if shot == "lineup":
				_look(Vector3(0, 2.4, 10.5), Vector3(0, 0.5, 0))
			else:
				_look(Vector3(0, 1.6, 100.0), Vector3(0, 0.6, 0))
		"rear_low":
			# low behind the tail: diffuser and strakes
			cam.fov = 40.0
			_car(role, Vector3.ZERO)
			_look(Vector3(1.6, 0.3, 5.0), Vector3(0, 0.33, 0.8))
		_:
			_close_up(shot)


## Close ups of Blade's details (car space: nose to -Z, left to -X, metres).
func _close_up(shot: String) -> void:
	cam.near = 0.02
	var lk := _car(role, Vector3.ZERO)
	var s := SHOT_LIGHTS.get(shot, lights) as String
	if s != "":
		CarLook.set_lights(lk, _states(s))
		# hold the indicators steady for the still (they blink in the game)
		var own: Dictionary = lk.get_meta("light_materials", {})
		for k: String in own:
			if own[k] is ShaderMaterial:
				(own[k] as ShaderMaterial).set_shader_parameter("blink_hz", 0.0)
	match shot:
		"head", "head_unlit":
			cam.fov = 30.0
			_look(Vector3(-1.25, 0.78, -3.35), Vector3(-0.42, 0.5, -2.02))
		"tail", "tail_brake", "tail_states":
			cam.fov = 32.0
			_look(Vector3(1.3, 0.95, 3.45), Vector3(0.3, 0.68, 2.02))
		"glass_straight":
			cam.fov = 30.0
			_look(Vector3(0.0, 2.05, -4.9), Vector3(0.0, 0.86, -0.55))
		"glass_grazing":
			cam.fov = 34.0
			_look(Vector3(-2.7, 1.02, 2.4), Vector3(-0.45, 0.92, -0.35))
		"glass_inside":
			cam.fov = 70.0
			_look(Vector3(-0.27, 0.90, 0.42), Vector3(-0.15, 0.86, -3.0))
		"night_head":
			cam.fov = 34.0
			_look(Vector3(-1.6, 0.9, -4.2), Vector3(-0.3, 0.5, -1.9))
		"night_tail":
			cam.fov = 34.0
			_look(Vector3(1.6, 1.0, 4.4), Vector3(0.3, 0.65, 1.9))
		"badge_nose":
			cam.fov = 18.0
			_look(Vector3(-0.55, 0.95, -3.4), Vector3(0.0, 0.6, -2.08))
		"badge_tail":
			cam.fov = 22.0
			_look(Vector3(0.55, 1.05, 3.6), Vector3(0.0, 0.62, 2.08))
		"badge_wheel":
			cam.fov = 14.0
			var c := _front_left(lk)
			_look(c + Vector3(-1.5, 0.12, -0.25), c + Vector3(-0.1, 0.0, 0.0))
		"badge_glass":
			cam.fov = 16.0
			_look(Vector3(-1.6, 1.25, -2.0), Vector3(-0.42, 0.74, -0.92))
		"hood_exit":
			cam.fov = 26.0
			_look(Vector3(-0.9, 1.75, -3.1), Vector3(0.0, 0.74, -1.66))
		"tail_exit":
			cam.fov = 24.0
			_look(Vector3(0.9, 0.62, 3.5), Vector3(0.45, 0.48, 2.1))
		"interior":
			cam.fov = 50.0
			_look(Vector3(0.55, 1.35, 0.9), Vector3(-0.2, 0.55, -0.35))
		"tyre_side":
			cam.fov = 30.0
			var c3 := _front_left(lk)
			_look(c3 + Vector3(-1.45, 0.0, 0.0), c3)
		"caliper":
			cam.fov = 22.0
			var c2 := _front_left(lk)
			_look(c2 + Vector3(-1.35, -0.05, 0.55), c2 + Vector3(0.0, 0.05, 0.08))
		"paint_sun":
			cam.fov = 30.0
			_look(Vector3(2.9, 1.0, -2.6), Vector3(0.6, 0.55, -0.9))
		"paint_shade":
			cam.fov = 30.0
			_look(Vector3(-2.9, 1.0, -2.6), Vector3(-0.6, 0.55, -0.9))
		_:
			_look(Vector3(-4.6, 1.45, -5.4), Vector3(0, 0.45, 0))


func _race_setup() -> void:
	var slots: Array = [{"id": "p1", "kind": "human", "device": "any", "car": car, "name": "You"}]
	var k := 0
	for other: String in lineup:
		if other == car:
			continue
		k += 1
		slots.append({"id": "rail_%d" % k, "kind": "ai" if real_field else "rail", "car": other, "name": other.capitalize()})
	race_node = Race.start({"track": race_track, "slots": slots, "laps": 1 if race_finish else 2, "difficulty": "pro", "seed": 3, "tier": tier})
	world.add_child(race_node)
	race_clock = 0.0
	frame = 0


## Drives the race and saves the chase camera's frame once the player's car is turning hard after the start.
func _race_frame() -> bool:
	frame += 1
	var player: RigidBody3D = race_node.get("car")
	if pilot == null and player != null and race_node.get("track") != null:
		pilot = Autopilot.new(race_node.get("track"), player)
	if race_finish:
		return _race_finish_frame(player)
	var turning := player != null and absf(float(player.get("steer_angle"))) > 2.5 and float(player.get("speed")) > 14.0
	if (race_clock > 10.0 and turning) or race_clock > 60.0 or frame > 60 * 120:
		var image := root.get_viewport().get_texture().get_image()
		var path := "%s/%s_%s_%s_%s.png" % [out_dir, car, tag, shots[shot_i], race_track]
		image.save_png(path)
		print("SHOT ", path, " steer %.1f speed %.1f racing %.1f s" % [float(player.get("steer_angle")) if player else 0.0,
				float(player.get("speed")) if player else 0.0, race_clock])
		print("SHOWROOM DONE 1")
		quit(0)
		return true
	return false


## The race to its results: watches the player's car for lit brake lamps, steered
## front wheels and rolling wheels on the way, and prints one line at the end.
func _race_finish_frame(player: RigidBody3D) -> bool:
	var m: Node = race_node.get("manager")
	var state := str(m.get("state")) if m != null else "none"
	if player != null:
		var body := player.get_node_or_null("Body") as Node3D
		if body != null and body.has_meta("car_id"):
			var lamps: Dictionary = CarLook.light_state(body)
			if bool(lamps.get("brake", false)):
				race_seen["brake_lit"] = true
			var wheels := CarLook.wheel_nodes(body)
			if wheels.size() == 4:
				var fl := wheels[0] as Node3D
				var ax := fl.basis.x
				var yaw := absf(rad_to_deg(atan2(-ax.z, ax.x)))
				race_seen["steer_max"] = maxf(float(race_seen["steer_max"]), yaw)
				var rr := wheels[3] as Node3D
				if not rr.basis.is_equal_approx(Basis.IDENTITY):
					race_seen["spin"] = true
	if state in ["Results", "Finishing"] and race_clock > 5.0 or race_clock > 600.0 or state == "Refused":
		var drawn := str((player.get_node_or_null("Body") as Node3D).get_meta("car_id", "")) if player != null and player.get_node_or_null("Body") != null else ""
		print("RACE_RUN car %s drawn %s track %s state %s racing %.1f s brake_lit %s front_steer_max %.1f deg wheels_spin %s" % [
				car, drawn, race_track, state, race_clock, race_seen["brake_lit"], race_seen["steer_max"], race_seen["spin"]])
		quit(0 if state in ["Results", "Finishing"] else 1)
		return true
	return false


func _states(s: String) -> Dictionary:
	var d := {"lights_on": false, "brake": false, "reverse": false, "indicator_left": false, "indicator_right": false}
	if s != "off":
		for k: String in s.split(","):
			d[k] = true
	return d


## The car on Saltline's grid in the place's light, seen from the chase camera
## (place_chase, 6.5 m behind and 2 m up) or from the front three quarter.
func _place(shot: String) -> void:
	var compat := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	var t := tier
	if compat and not (t in ["low", "medium"]):
		t = "low"
	elif not compat and t in ["low", "medium"]:
		t = "high"
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SALTLINE_DIR + "track.json"))
	var place := (load(SALTLINE_DIR + ("track_low.glb" if compat else "track.glb")) as PackedScene).instantiate() as Node3D
	world.add_child(place)
	place_profile = RenderProfile.resolve({"gfx_preset": t, "gfx_resolution": str(roundi(
			float(RenderProfile.load_tier(t)["viewport"]["scale"]) * 100.0))})
	var lighting: Node3D = load(SALTLINE_LIGHTING).call("build", place_profile)
	world.add_child(lighting)
	cam = Camera3D.new()
	cam.fov = 62.0 if shot == "place_chase" else 38.0
	cam.near = 0.05
	world.add_child(cam)
	RenderProfile.apply(place_profile, root.get_viewport(), lighting.get_node("Environment"), lighting.get_node("Sun"), cam, place)
	var sp: Array = data["spawns"][0]
	var holder := Node3D.new()
	world.add_child(holder)
	holder.global_transform = Transform3D(Basis(Vector3.UP, deg_to_rad(float(sp[3]))), Vector3(sp[0], sp[1], sp[2]))
	var lk := CarLook.make(car, "camera", t)
	holder.add_child(lk)
	if decals == "on":
		CarLook.set_decals(lk, true)
	elif decals == "off":
		CarLook.set_decals(lk, false)
	if lights != "":
		CarLook.set_lights(lk, _states(lights))
	if with_car != "":
		lk.position.x = -1.6
		var lk2 := CarLook.make(with_car, "camera", t)
		holder.add_child(lk2)
		lk2.position.x = 1.6
		CarLook.set_decals(lk2, decals == "on")
		if lights != "":
			CarLook.set_lights(lk2, _states(lights))
	var xf := holder.global_transform
	if shot == "place_chase":
		_look(xf * Vector3(0.0, 2.0, 6.5), xf * Vector3(0.0, 0.8, -4.0))
	else:
		_look(xf * Vector3(-4.2, 1.3, -5.0), xf * Vector3(0.0, 0.5, 0.0))


func _car(car_role: String, pos: Vector3) -> Node3D:
	var look := CarLook.make(car, car_role, tier)
	look.position = pos
	look.rotation_degrees.y = 0.0
	CarLook.set_decals(look, decals == "on")
	if lights != "":
		CarLook.set_lights(look, _states(lights))
	world.add_child(look)
	look.name = "CarLook_" + car_role
	return look


## Centre of the car's front left wheel or pad (car space), else Blade's.
func _front_left(look: Node3D) -> Vector3:
	var data := CarLook.look_data(car)
	var nodes: Dictionary = data.get("nodes", {})
	var names: Array = nodes.get("wheels", [])
	if names.is_empty():
		names = nodes.get("pads", [])
	var model := look.get_node_or_null(CarLook.MODEL_NAME) as Node3D
	if model != null and not names.is_empty():
		var n := model.find_child(str(names[0]), true, false) as Node3D
		if n != null and n.is_inside_tree():
			return n.global_position
	return Vector3(-0.78, 0.33, -1.32)


func _box(node: Node, parent: Transform3D = Transform3D.IDENTITY) -> AABB:
	var xf := parent
	if node is Node3D:
		xf = parent * (node as Node3D).transform
	var out := AABB()
	var have := false
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null and not node.has_meta("not_body"):
		out = xf * (node as MeshInstance3D).mesh.get_aabb()
		have = true
	for child in node.get_children():
		var b := _box(child, xf)
		if b.size != Vector3.ZERO:
			out = b if not have else out.merge(b)
			have = true
	return out


func _look(from: Vector3, at: Vector3) -> void:
	cam.transform = Transform3D(Basis.looking_at(at - from, Vector3.UP), from)
	cam.current = true
