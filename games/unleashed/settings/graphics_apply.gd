extends RefCounted
## Puts the graphics settings into effect on the running scene through the
## render profile (render/render_profile.gd): the gfx_* values are resolved to
## a tier profile for the renderer in use, then applied to the scene's
## viewport, WorldEnvironment, sun and near detail meshes. The scene to change
## is registered with set_scene() (the sandbox, a race); with none, only the
## viewport and the frame rate are set.
##
## What each key changes is render/keys.json's table; this file adds:
##   resolution Auto   render/auto_resolution_driver.gd runs in the scene and
##                     walks the scale between the tier's start and floor
##   draw distance     the near detail meshes end at the tier's distance; the
##                     camera's far plane is never cut (the backdrop stays)
##   gfx_rt_reflections  render/rt/rt_reflections.gd on the race's camera,
##                     track and cars, only where it is supported
##
## Everything engine-wide is recorded by the render profile on first use and
## put back by restore_globals() (RenderProfile.restore()).

const Schema := preload("res://games/unleashed/settings/schema.gd")
const RenderProfile := preload("res://games/unleashed/render/render_profile.gd")
const AutoDriver := preload("res://games/unleashed/render/auto_resolution_driver.gd")
const RT_REFLECTIONS := "res://games/unleashed/render/rt/rt_reflections.gd"
const AUTO_NODE := "AutoResolution"
const RT_NODE := "RtReflections"

static var _scene: WeakRef = null
## The profile last applied (tests and the settings screen read it).
static var profile := {}


## The scene the graphics apply to (null clears it).
static func set_scene(node: Node) -> void:
	_scene = weakref(node) if node != null else null


static func scene() -> Node:
	if _scene == null:
		return null
	var node: Variant = _scene.get_ref()
	return node as Node if node != null and is_instance_valid(node) and (node as Node).is_inside_tree() else null


## The viewport the game draws in.
static func viewport() -> Viewport:
	var s := scene()
	if s != null:
		return s.get_viewport()
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root if tree != null else null


## The scale Auto starts from on this device's tier (the driver may lower it).
static func auto_scale() -> float:
	var p := profile if not profile.is_empty() else RenderProfile.resolve({"gfx_preset": RenderProfile.tier_for_device(Schema.device_class())})
	return float(p.get("viewport", {}).get("scale", 1.0))


## The percentage the Auto row shows: the running driver's, else the start scale.
static func auto_percent() -> int:
	var s := scene()
	if s != null and s.get_node_or_null(AUTO_NODE) != null:
		return AutoDriver.current_percent()
	return roundi(auto_scale() * 100.0)


static func scale_for(value: String) -> float:
	return auto_scale() if value == "auto" else float(value) / 100.0


static func apply(values: Dictionary) -> void:
	var vp := viewport()
	if vp == null:
		return
	profile = RenderProfile.resolve(values)
	var s := scene()
	var world_env: WorldEnvironment = _first(s, "WorldEnvironment") as WorldEnvironment if s != null else null
	var sun: DirectionalLight3D = _first(s, "DirectionalLight3D") as DirectionalLight3D if s != null else null
	# No camera: the far plane stays where the scene set it.
	RenderProfile.apply(profile, vp, world_env, sun, null, s)
	if s != null:
		for light: Node in _all(s, "DirectionalLight3D"):
			if light != sun:
				RenderProfile.apply_sun(profile, light as DirectionalLight3D)
		_auto_driver(s, vp)
		_rt(s, String(values.get("gfx_rt_reflections", "off")))


## Auto resolution runs in the scene while the row says Auto.
static func _auto_driver(s: Node, vp: Viewport) -> void:
	var d := s.get_node_or_null(AUTO_NODE)
	if bool(profile["viewport"].get("auto", false)):
		if d == null:
			d = AutoDriver.new()
			d.call("setup", profile, vp)
			s.add_child(d)
		else:
			d.call("setup", profile, vp)
	elif d != null:
		s.remove_child(d)
		d.queue_free()
		AutoDriver.shown_percent = roundi(float(profile["viewport"]["scale"]) * 100.0)


## Ray traced reflections on a race (camera, track, cars) where supported.
static func _rt(s: Node, value: String) -> void:
	var node := s.get_node_or_null(RT_NODE)
	var want := value != "off" and Schema.rt_supported(Schema.caps())
	var camera: Variant = s.get("camera") if "camera" in s else null
	var track: Variant = s.get("track") if "track" in s else null
	if not want or not (camera is Camera3D) or not (track is Node):
		if node != null:
			node.call("disable")
			s.remove_child(node)
			node.queue_free()
		return
	var script := load(RT_REFLECTIONS) as Script
	if script == null:
		return
	if node == null:
		node = script.new()
		node.name = RT_NODE
		s.add_child(node)
	var q: Dictionary = (node.get("quality") as Dictionary).duplicate()
	q["resolution"] = "full" if value == "full" else "half"
	node.call("set_quality", q)
	if not bool(node.call("is_enabled")):
		node.call("enable", camera, track, _car_nodes(s))


static func _car_nodes(s: Node) -> Array:
	var out: Array = []
	var cars: Variant = s.get("race_cars") if "race_cars" in s else null
	if cars is Array:
		for c: Variant in cars:
			var n: Variant = (c as Object).get("node") if c is Object else null
			if n is Node3D:
				out.append(n)
	elif "car" in s and s.get("car") is Node3D:
		out.append(s.get("car"))
	return out


## True when the scene's WorldEnvironment carries an enabled motion blur effect.
static func motion_blur_on(s: Node) -> bool:
	return RenderProfile.motion_blur_on(_first(s, "WorldEnvironment") as WorldEnvironment)


static func _all(s: Node, type: String) -> Array:
	var out: Array = s.find_children("*", type, true, false)
	if s.is_class(type):
		out.push_front(s)
	return out


static func _first(s: Node, type: String) -> Node:
	var found := _all(s, type)
	return found[0] if not found.is_empty() else null


## Puts back every engine-wide value the graphics changed. Safe to call twice.
static func restore_globals() -> void:
	var s := scene()
	if s != null:
		for n: String in [AUTO_NODE, RT_NODE]:
			var c := s.get_node_or_null(n)
			if c != null:
				s.remove_child(c)
				c.queue_free()
	RenderProfile.restore()
	profile = {}
	_scene = null
