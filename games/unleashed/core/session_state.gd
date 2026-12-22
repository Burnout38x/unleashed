extends RefCounted
## Leaves the engine exactly as the game found it. The game runs inside a launcher
## that keeps running after the game closes, so everything the game changes
## globally is recorded by capture() and put back by restore().
##
## Use (no autoloads and no class_name):
##   const SessionState := preload("res://games/unleashed/core/session_state.gd")
##   SessionState.capture(get_tree())   # once, first thing when the game starts
##   ...                                # the game changes engine state freely
##   SessionState.restore()             # on every way out (exit, back to launcher)
##
## Restored: physics ticks per second, time scale, max fps, physics interpolation,
## every InputMap action the game added (removed again), audio buses the game
## added (removed) and the volume / mute / solo / bypass of the ones that existed,
## the root viewport's 3D scaling and anti aliasing, the mouse mode and the tree's
## paused flag, and everything the render profile changed (render/render_profile.gd
## restore(): viewport scaling, filtering, the shadow atlas and the other
## rendering server globals). It also frees the event bus (core/events.gd) so no connection
## outlives the game. restore() twice is harmless; restore() with no capture does
## nothing. A second capture() while one is held is ignored (the first, truer
## snapshot is kept).

const Events := preload("res://games/unleashed/core/events.gd")
const RenderProfile := preload("res://games/unleashed/render/render_profile.gd")

static var _held := false
static var _tree: SceneTree = null
static var _ticks := 60
static var _time_scale := 1.0
static var _max_fps := 0
static var _interpolation := false
static var _actions: Array = []
static var _bus_names: Array = []
static var _bus_state := {}
static var _scaling_mode := 0
static var _scaling_scale := 1.0
static var _fsr_sharpness := 0.2
static var _msaa_3d := 0
static var _screen_aa := 0
static var _taa := false
static var _debanding := false
static var _mouse_mode := 0
static var _paused := false


## True while a snapshot is held (captured and not yet restored).
static func is_captured() -> bool:
	return _held


## Records the engine state. Call once, when the game starts.
static func capture(tree: SceneTree) -> void:
	if _held or tree == null:
		return
	_held = true
	_tree = tree
	_ticks = Engine.physics_ticks_per_second
	_time_scale = Engine.time_scale
	_max_fps = Engine.max_fps
	_interpolation = tree.physics_interpolation
	_actions = InputMap.get_actions()
	_bus_names = []
	_bus_state = {}
	for i in AudioServer.bus_count:
		var bus_name := AudioServer.get_bus_name(i)
		_bus_names.append(bus_name)
		_bus_state[bus_name] = [
			AudioServer.get_bus_volume_db(i), AudioServer.is_bus_mute(i),
			AudioServer.is_bus_solo(i), AudioServer.is_bus_bypassing_effects(i)]
	var vp := tree.root
	_scaling_mode = vp.scaling_3d_mode
	_scaling_scale = vp.scaling_3d_scale
	_fsr_sharpness = vp.fsr_sharpness
	_msaa_3d = vp.msaa_3d
	_screen_aa = vp.screen_space_aa
	_taa = vp.use_taa
	_debanding = vp.use_debanding
	_mouse_mode = Input.mouse_mode
	_paused = tree.paused


## Puts everything back. Safe to call twice, and when capture never ran.
static func restore() -> void:
	if not _held:
		return
	_held = false
	# First, so the snapshot below has the last word on the root viewport.
	RenderProfile.restore()
	Engine.physics_ticks_per_second = _ticks
	Engine.time_scale = _time_scale
	Engine.max_fps = _max_fps
	Input.mouse_mode = _mouse_mode as Input.MouseMode
	for action in InputMap.get_actions():
		if not _actions.has(action):
			InputMap.erase_action(action)
	# Buses: drop the ones added (from the end so indexes stay valid), then reset the rest.
	for i in range(AudioServer.bus_count - 1, -1, -1):
		if not _bus_names.has(AudioServer.get_bus_name(i)):
			AudioServer.remove_bus(i)
	for i in AudioServer.bus_count:
		var saved: Array = _bus_state.get(AudioServer.get_bus_name(i), [])
		if saved.size() == 4:
			AudioServer.set_bus_volume_db(i, saved[0])
			AudioServer.set_bus_mute(i, saved[1])
			AudioServer.set_bus_solo(i, saved[2])
			AudioServer.set_bus_bypass_effects(i, saved[3])
	if is_instance_valid(_tree):
		_tree.physics_interpolation = _interpolation
		_tree.paused = _paused
		var vp := _tree.root
		vp.scaling_3d_mode = _scaling_mode as Viewport.Scaling3DMode
		vp.scaling_3d_scale = _scaling_scale
		vp.fsr_sharpness = _fsr_sharpness
		vp.msaa_3d = _msaa_3d as Viewport.MSAA
		vp.screen_space_aa = _screen_aa as Viewport.ScreenSpaceAA
		vp.use_taa = _taa
		vp.use_debanding = _debanding
	_tree = null
	Events.reset()
