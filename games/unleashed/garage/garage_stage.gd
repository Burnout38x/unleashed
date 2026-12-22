extends Control
## The showroom: a lit studio with the chosen car on a turntable, drawn into its
## own SubViewport and shown in this control. No class_name:
##   const Stage := preload("res://games/unleashed/garage/garage_stage.gd")
##
## What it does
##   show_car(id, level)      puts a roster car on the turntable with a short transition
##                            (old car out about 0.18 s, new car in about 0.36 s; a first
##                            look rolls in, Epic and up get a 2 s light sweep, an Odyssey
##                            car lowers from the ceiling rig the first time it is shown)
##   set_paint(colour)        the paint of the shown car, live (alpha 0: the stock paint)
##   set_lights(on)           headlamps on or off (CarLook.set_lights)
##   orbit(dx, dy), zoom_by(f), reset_view(), set_spin(on)
##   Input: mouse drag or one finger orbits, wheel, pinch, two fingers, the right stick and the
##          triggers (or + and -) zoom, left and right on the focused stage turn it, accept
##          stops and starts the idle turn.
## The look follows the graphics tier: model detail (CarLook), samples, shadows, glow
## and the floor reflection (a mirrored low detail copy, none on Low).

const GarageData := preload("res://games/unleashed/garage/garage_data.gd")
const CarLook := preload("res://games/unleashed/cars/car_look.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const SKY_SHADER := "res://games/unleashed/garage/garage_sky.gdshader"
const FLOOR_SHADER := "res://games/unleashed/garage/garage_floor.gdshader"
const BACKDROP_SHADER := "res://games/unleashed/garage/garage_backdrop.gdshader"

const DISC := 3.1
const TARGET := Vector3(0.0, 0.62, 0.0)
const DIST_DEFAULT := 7.9
const DIST_MIN := 4.8
const DIST_MAX := 12.5
const PITCH_DEFAULT := 0.2
const PITCH_MIN := 0.05
const PITCH_MAX := 0.68
const YAW_DEFAULT := 2.55
const IDLE_SPEED := 0.2
const OUT_TIME := 0.18
const IN_TIME := 0.36
const ROLL_TIME := 0.7
const SWEEP_TIME := 2.0
const LOWER_TIME := 1.3
const FOV := 36.0
## Seconds the first car stands still at the front three quarter angle before the turn starts.
const START_HOLD := 3.5
## Exposure for the darkest and the palest paints (the room follows the paint), key light energy.
const EXPOSURE_DARK := 1.25
const EXPOSURE_PALE := 0.66
const KEY_ENERGY := 0.9
## Per tier: samples, viewport scale, pixel cap on the long side, shadows, glow, reflection.
const TIERS := {
	"low": {"msaa": 0, "scale": 0.8, "cap": 1100, "shadows": false, "glow": false, "reflection": false},
	"medium": {"msaa": 1, "scale": 1.0, "cap": 1600, "shadows": false, "glow": false, "reflection": true},
	"high": {"msaa": 2, "scale": 1.0, "cap": 2200, "shadows": true, "glow": true, "reflection": true},
	"ultra": {"msaa": 2, "scale": 1.0, "cap": 2800, "shadows": true, "glow": true, "reflection": true},
	"apex": {"msaa": 3, "scale": 1.0, "cap": 3200, "shadows": true, "glow": true, "reflection": true},
}

signal car_shown(id: String)

## Cars shown at least once this session (their entrance runs once).
static var revealed := {}

## "" until built: the settings tier. Set it before the stage enters the tree to pick another.
var tier := ""
var car_id := ""
var level := "common"
var yaw := YAW_DEFAULT
var pitch := PITCH_DEFAULT
var dist := DIST_DEFAULT
var spin_on := true
var lights_on := true
var paint := Color(0, 0, 0, 0)
## Seconds until the idle turn picks up again after the player turned it.
var hold := 0.0

var viewport: SubViewport
var camera: Camera3D
var rig: SpotLight3D
var key_light: DirectionalLight3D

var _image: TextureRect
var _world: Node3D
var _units: Array[Node3D] = []
var _env: Environment
var _sky_mat: ShaderMaterial
var _floor_mat: ShaderMaterial
var _backdrop_mat: ShaderMaterial
var _rim_lights: Array[OmniLight3D] = []
var _target_dist := DIST_DEFAULT
var _vel := 0.0
var _dragging := false
var _touches := {}
var _pinch_last := 0.0
var _pinching := false
var _clock := 0.0
var _tween: Tween
var _sweep: Tween
var _frame_check := 0
var _built := false
var _focus_pulse := 0.0
## Rig energy at rest.
var _rig_rest := 2.0


func _ready() -> void:
	clip_contents = true
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()


## Builds the scene. Safe to call early; _ready calls it.
func _build() -> void:
	if _built:
		return
	_built = true
	if not TIERS.has(tier):
		tier = GarageData.tier()
	var prof: Dictionary = TIERS.get(tier, TIERS["high"])
	viewport = SubViewport.new()
	viewport.name = "ShowroomView"
	viewport.own_world_3d = true
	viewport.msaa_3d = int(prof["msaa"]) as Viewport.MSAA
	viewport.size = Vector2i(640, 360)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.handle_input_locally = false
	viewport.gui_disable_input = true
	add_child(viewport)
	_world = Node3D.new()
	_world.name = "Studio"
	viewport.add_child(_world)
	_build_environment(prof)
	_build_lights(prof)
	_build_floor()
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = FOV
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.near = 0.1
	camera.far = 80.0
	_world.add_child(camera)
	camera.current = true
	_image = TextureRect.new()
	_image.name = "Picture"
	_image.texture = viewport.get_texture()
	_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_image.stretch_mode = TextureRect.STRETCH_SCALE
	_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_image.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_image)
	move_child(_image, 0)
	_update_camera()
	_fit_viewport()
	resized.connect(_fit_viewport)
	visibility_changed.connect(_on_visibility)
	_on_visibility()


func _build_environment(prof: Dictionary) -> void:
	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.background_color = T.NEAR_BLACK
	var sky := Sky.new()
	_sky_mat = ShaderMaterial.new()
	_sky_mat.shader = load(SKY_SHADER) as Shader
	sky.sky_material = _sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_256 if tier == "low" else Sky.RADIANCE_SIZE_512
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.ambient_light_energy = 0.7
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_env.tonemap_exposure = 1.0
	if bool(prof["glow"]):
		_env.glow_enabled = true
		_env.glow_intensity = 0.5
		_env.glow_bloom = 0.04
		_env.glow_hdr_threshold = 1.1
	var we := WorldEnvironment.new()
	we.environment = _env
	_world.add_child(we)


func _build_lights(prof: Dictionary) -> void:
	key_light = DirectionalLight3D.new()
	key_light.name = "Key"
	key_light.light_energy = KEY_ENERGY
	key_light.light_color = Color(1.0, 0.97, 0.94)
	key_light.rotation = Vector3(deg_to_rad(-38), deg_to_rad(-52), 0)
	key_light.shadow_enabled = bool(prof["shadows"])
	key_light.directional_shadow_max_distance = 16.0
	_world.add_child(key_light)
	# The ceiling rig: one spot straight down, in the level colour.
	rig = SpotLight3D.new()
	rig.name = "CeilingRig"
	rig.position = Vector3(0, 7.5, 0)
	rig.rotation = Vector3(deg_to_rad(-90), 0, 0)
	rig.spot_range = 14.0
	rig.spot_angle = 34.0
	rig.spot_attenuation = 0.7
	rig.light_energy = _rig_rest
	_world.add_child(rig)
	# Two low rim lights behind the car, in the level colour, no shadows.
	for i in 2:
		var o := OmniLight3D.new()
		o.name = "Rim%d" % i
		o.position = Vector3(-4.2 if i == 0 else 4.2, 1.5, -4.5)
		o.omni_range = 11.0
		o.light_energy = 1.6
		o.shadow_enabled = false
		_world.add_child(o)
		_rim_lights.append(o)


func _build_floor() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(44, 44)
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.name = "Floor"
	floor_mesh.mesh = plane
	floor_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_floor_mat = ShaderMaterial.new()
	_floor_mat.shader = load(FLOOR_SHADER) as Shader
	_floor_mat.set_shader_parameter("disc_radius", DISC)
	_floor_mat.set_shader_parameter("reflection", 0.34 if bool(TIERS.get(tier, TIERS["high"])["reflection"]) else 0.0)
	floor_mesh.material_override = _floor_mat
	_world.add_child(floor_mesh)
	var wall := QuadMesh.new()
	wall.size = Vector2(34, 16)
	var back := MeshInstance3D.new()
	back.name = "Backdrop"
	back.mesh = wall
	back.position = Vector3(0, 6.0, -16)
	back.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_backdrop_mat = ShaderMaterial.new()
	_backdrop_mat.shader = load(BACKDROP_SHADER) as Shader
	back.material_override = _backdrop_mat
	_world.add_child(back)


# --- Cars -------------------------------------------------------------------------

## Puts a roster car on the turntable. animate false places it with no transition.
func show_car(id: String, car_level: String = "common", animate: bool = true) -> void:
	_build()
	if id == car_id and not _units.is_empty():
		return
	_settle()
	var first := not revealed.has(id)
	revealed[id] = true
	var old: Node3D = _units[0] if not _units.is_empty() else null
	if old == null and is_equal_approx(yaw, YAW_DEFAULT):
		# A first car at the default front three quarter angle holds it a few seconds before the turn starts
		# (a caller that chose its own yaw, like the rival stage, keeps its own timing).
		hold = maxf(hold, START_HOLD)
	var unit := _make_unit(id)
	car_id = id
	level = car_level
	_units.append(unit)
	_world.add_child(unit)
	_tint(level)
	if not animate:
		if old != null:
			_drop(old)
		unit.position = Vector3.ZERO
		car_shown.emit(id)
		return
	_tween = create_tween()
	_tween.set_parallel(false)
	if old != null:
		_tween.tween_method(_slide.bind(old, false), 0.0, 1.0, OUT_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		_tween.tween_callback(_drop.bind(old))
		unit.position = Vector3(6.5, 0, 0)
		_tween.tween_method(_slide.bind(unit, true), 0.0, 1.0, IN_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	elif level == "odyssey" and first:
		unit.position = Vector3(0, 5.0, 0)
		_tween.tween_method(_lower.bind(unit), 0.0, 1.0, LOWER_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	else:
		unit.position = Vector3(6.5, 0, 0)
		_tween.tween_method(_slide.bind(unit, true), 0.0, 1.0, ROLL_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if level in ["epic", "legendary", "odyssey"] and (first or old != null):
		_tween.tween_callback(_light_sweep)
	_tween.tween_callback(func() -> void: car_shown.emit(id))


func _make_unit(id: String) -> Node3D:
	var unit := Node3D.new()
	unit.name = "Car_" + id
	var turn := Node3D.new()
	turn.name = "Turn"
	turn.rotation.y = yaw
	unit.add_child(turn)
	var look := GarageData.make_look(id, "garage", tier)
	look.name = "Look"
	turn.add_child(look)
	preload("res://games/unleashed/driver/driver.gd").attach(null, look, str(look.get_meta("car_id", id)))
	CarLook.set_lights(look, {"lights_on": lights_on})
	var prof: Dictionary = TIERS.get(tier, TIERS["high"])
	if bool(prof["reflection"]):
		var mirror := Node3D.new()
		mirror.name = "Mirror"
		mirror.scale = Vector3(1, -1, 1)
		var copy := GarageData.make_look(id, "far", tier)
		copy.name = "Look"
		mirror.add_child(copy)
		turn.add_child(mirror)
		# The reflection has no lamps of its own: a lit lamp strip mirrored under the car read as a stray white line.
		CarLook.set_lights(copy, {"lights_on": false})
	_apply_paint(unit, id)
	return unit


func _looks(unit: Node3D) -> Array:
	var out: Array = []
	var turn := unit.get_node_or_null("Turn")
	if turn == null:
		return out
	var main := turn.get_node_or_null("Look")
	if main != null:
		out.append(main)
	var mirror := turn.get_node_or_null("Mirror")
	if mirror != null and mirror.get_node_or_null("Look") != null:
		out.append(mirror.get_node("Look"))
	return out


func look_of(unit: Node3D = null) -> Node3D:
	var u := unit if unit != null else current_unit()
	var l := _looks(u) if u != null else []
	return l[0] if not l.is_empty() else null


func current_unit() -> Node3D:
	return _units[_units.size() - 1] if not _units.is_empty() else null


func _is_hover(unit: Node3D) -> bool:
	var l := look_of(unit)
	return l != null and str(CarLook.look_data(str(l.get_meta("car_id", ""))).get("drive_type", "wheels")) == "hover"


func _apply_paint(unit: Node3D, id: String) -> void:
	var c := paint if paint.a > 0.0 else GarageData.stock_colour(id, tier)
	for l: Node3D in _looks(unit):
		CarLook.set_paint(l, c)
	_expose_for(c)


## The room's light follows the paint, so every paint keeps its shape: a pale or saturated
## paint gets less light (no flat white, no yellow burnt to white), a dark paint more
## (its edges and the dark room reflected in it stay readable).
func _expose_for(c: Color) -> void:
	if _env == null:
		return
	var lum := clampf(0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b, 0.0, 1.0)
	var k := lerpf(EXPOSURE_DARK, EXPOSURE_PALE, smoothstep(0.03, 0.6, lum))
	_env.tonemap_exposure = k
	key_light.light_energy = KEY_ENERGY * lerpf(1.0, 0.8, smoothstep(0.03, 0.6, lum))


## The paint of the shown car, live. alpha 0 shows the stock paint.
func set_paint(colour: Color) -> void:
	paint = colour
	var u := current_unit()
	if u != null:
		_apply_paint(u, car_id)


func set_lights(on: bool) -> void:
	lights_on = on
	for u: Node3D in _units:
		for l: Node3D in _looks(u):
			CarLook.set_lights(l, {"lights_on": on and l.get_parent().name != "Mirror"})
	var e := 5.0 if on else 3.0
	_sky_mat.set_shader_parameter("box_energy", e if on else 4.0)


func _slide(t: float, unit: Node3D, incoming: bool) -> void:
	if not is_instance_valid(unit):
		return
	var from_x := 6.5 if incoming else 0.0
	var to_x := 0.0 if incoming else -6.5
	var x := lerpf(from_x, to_x, t)
	_roll(unit, x - unit.position.x)
	unit.position.x = x


func _roll(unit: Node3D, dx: float) -> void:
	if _is_hover(unit):
		return
	for l: Node3D in _looks(unit):
		CarLook.spin_wheels(l, -dx)


func _lower(t: float, unit: Node3D) -> void:
	if is_instance_valid(unit):
		unit.position.y = lerpf(5.0, 0.0, t)
		rig.light_energy = lerpf(_rig_rest * 3.0, _rig_rest, t)


func _drop(unit: Node3D) -> void:
	_units.erase(unit)
	if is_instance_valid(unit):
		unit.queue_free()


## Ends a transition in progress at once (the next car may start from a snap).
func _settle() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
	if _sweep != null and _sweep.is_valid():
		_sweep.kill()
	_sweep = null
	rig.rotation = Vector3(deg_to_rad(-90), 0, 0)
	rig.light_energy = _rig_rest
	while _units.size() > 1:
		_drop(_units[0])
	for u: Node3D in _units:
		u.position = Vector3.ZERO


func _light_sweep() -> void:
	if _sweep != null and _sweep.is_valid():
		_sweep.kill()
	_sweep = create_tween()
	rig.rotation = Vector3(deg_to_rad(-90), 0, 0)
	_sweep.tween_method(func(t: float) -> void:
		var tilt := deg_to_rad(-90.0 + lerpf(-38.0, 38.0, t))
		rig.rotation = Vector3(tilt, 0, 0)
		rig.light_energy = _rig_rest * (1.0 + 2.6 * sin(t * PI)), 0.0, 1.0, SWEEP_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_sweep.tween_callback(func() -> void:
		rig.rotation = Vector3(deg_to_rad(-90), 0, 0)
		rig.light_energy = _rig_rest)


## The showroom light takes the car's level colour.
func _tint(car_level: String) -> void:
	var c := GarageData.level_colour(car_level, _clock)
	rig.light_color = c
	for o: OmniLight3D in _rim_lights:
		o.light_color = c
	_sky_mat.set_shader_parameter("rig_colour", Vector3(c.r, c.g, c.b))
	_floor_mat.set_shader_parameter("rim_colour", Vector3(c.r, c.g, c.b))
	_backdrop_mat.set_shader_parameter("glow_colour", Vector3(c.r, c.g, c.b))


# --- View -------------------------------------------------------------------------

func orbit(dx: float, dy: float = 0.0) -> void:
	yaw += dx
	pitch = clampf(pitch + dy, PITCH_MIN, PITCH_MAX)
	hold = 2.4


func zoom_by(factor: float) -> void:
	_target_dist = clampf(_target_dist * factor, DIST_MIN, DIST_MAX)
	hold = maxf(hold, 1.0)


func reset_view() -> void:
	pitch = PITCH_DEFAULT
	_target_dist = DIST_DEFAULT


func set_spin(on: bool) -> void:
	spin_on = on


## The idle turn runs and nobody is holding the car.
func spinning() -> bool:
	return spin_on and hold <= 0.0 and not _dragging


func _on_visibility() -> void:
	if viewport == null:
		return
	var on := is_visible_in_tree()
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	set_process(on)


func _process(delta: float) -> void:
	_clock += delta
	hold = maxf(0.0, hold - delta)
	_poll_devices(delta)
	if spinning():
		_vel = move_toward(_vel, IDLE_SPEED, delta * 0.35)
	elif not _dragging:
		_vel = move_toward(_vel, 0.0, delta * 2.2)
	yaw += _vel * delta
	yaw = fposmod(yaw, TAU)
	dist = lerpf(dist, _target_dist, clampf(delta * 8.0, 0.0, 1.0))
	for u: Node3D in _units:
		var turn := u.get_node_or_null("Turn") as Node3D
		if turn != null:
			turn.rotation.y = yaw
	var cur := current_unit()
	if cur != null and _is_hover(cur):
		var bob := sin(_clock * 1.7) * 0.025
		for l: Node3D in _looks(cur):
			l.position.y = bob if l.get_parent().name == "Turn" else -bob
	if level == "odyssey":
		_tint(level)
	_floor_mat.set_shader_parameter("yaw", yaw)
	_update_camera()
	_frame_check += 1
	if _frame_check % 20 == 0:
		_fit_viewport()
	if has_focus() or _focus_pulse > 0.0:
		queue_redraw()


func _poll_devices(delta: float) -> void:
	if not is_visible_in_tree():
		return
	for dev: int in Input.get_connected_joypads():
		var rx := Input.get_joy_axis(dev, JOY_AXIS_RIGHT_X)
		var ry := Input.get_joy_axis(dev, JOY_AXIS_RIGHT_Y)
		if absf(rx) > 0.2 or absf(ry) > 0.2:
			orbit(rx * 2.6 * delta, ry * 0.9 * delta)
			_vel = 0.0
		var zoom := Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_LEFT)
		if absf(zoom) > 0.15:
			zoom_by(1.0 - zoom * 1.1 * delta)
	var k := 0.0
	if Input.is_key_pressed(KEY_EQUAL) or Input.is_key_pressed(KEY_KP_ADD) or Input.is_key_pressed(KEY_PAGEUP):
		k += 1.0
	if Input.is_key_pressed(KEY_MINUS) or Input.is_key_pressed(KEY_KP_SUBTRACT) or Input.is_key_pressed(KEY_PAGEDOWN):
		k -= 1.0
	if k != 0.0:
		zoom_by(1.0 - k * 0.9 * delta)


func _update_camera() -> void:
	if camera == null:
		return
	var offset := Vector3(0.0, sin(pitch), cos(pitch)) * dist
	camera.position = TARGET + offset
	camera.look_at(TARGET)


## The picture is drawn at the pixels it is shown in (not more than the tier allows).
func _fit_viewport() -> void:
	if viewport == null or size.x < 1.0 or size.y < 1.0:
		return
	var prof: Dictionary = TIERS.get(tier, TIERS["high"])
	var sc := get_global_transform_with_canvas().get_scale()
	var px := Vector2(size.x * maxf(sc.x, 0.01), size.y * maxf(sc.y, 0.01)) * float(prof["scale"])
	var cap := float(prof["cap"])
	var longest := maxf(px.x, px.y)
	if longest > cap:
		px *= cap / longest
	var want := Vector2i(maxi(int(px.x), 64), maxi(int(px.y), 64))
	if absi(want.x - viewport.size.x) > 2 or absi(want.y - viewport.size.y) > 2:
		viewport.size = want


# --- Input ------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed and not _pinching
			if mb.pressed:
				grab_focus()
				_vel = 0.0
				hold = 2.4
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_by(0.9)
			accept_event()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_by(1.1)
			accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging and not _pinching:
			var dx := mm.relative.x * 0.0095
			orbit(dx, mm.relative.y * 0.004)
			_vel = dx / maxf(get_process_delta_time(), 0.008)
			_vel = clampf(_vel, -6.0, 6.0)
	elif event is InputEventMagnifyGesture:
		zoom_by(1.0 / maxf((event as InputEventMagnifyGesture).factor, 0.2))
	elif event is InputEventPanGesture:
		orbit((event as InputEventPanGesture).delta.x * 0.03, (event as InputEventPanGesture).delta.y * 0.01)
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_touches[st.index] = st.position
		else:
			_touches.erase(st.index)
		_pinching = _touches.size() >= 2
		_pinch_last = _touch_span()
		if _pinching:
			_dragging = false
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		_touches[sd.index] = sd.position
		if _touches.size() >= 2:
			var span := _touch_span()
			if _pinch_last > 4.0 and span > 4.0:
				zoom_by(_pinch_last / span)
			_pinch_last = span


func _touch_span() -> float:
	if _touches.size() < 2:
		return 0.0
	var pts: Array = _touches.values()
	return (pts[0] as Vector2).distance_to(pts[1] as Vector2)


## Left and right on the focused stage turn the car (menu_app calls this).
func menu_step(dir: int) -> void:
	orbit(float(dir) * 0.38)
	_vel = float(dir) * 1.2


## Accept stops or starts the idle turn.
func menu_accept() -> void:
	spin_on = not spin_on
	hold = 0.0


func _draw() -> void:
	if has_focus():
		draw_rect(Rect2(Vector2.ZERO, size).grow(-1.0), T.TEAL, false, 2.0)
	else:
		draw_rect(Rect2(Vector2.ZERO, size).grow(-0.5), T.LINE, false, 1.0)
