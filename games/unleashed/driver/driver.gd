extends Node3D
## Someone is driving (DESIGN.md 4D): the race driver in a car's cabin. No class_name:
##
##   const Driver := preload("res://games/unleashed/driver/driver.gd")
##   Driver.attach(car, look, look_id, who) -> Node3D (or null when the car has no seat entry)
##
##   car      the car body (scripts/car.gd) whose state moves the driver, or null
##            (garage, photo): then the driver sits still and only breathes and looks round.
##   look     the CarLook root (cars/car_look.gd make()): the driver is its child
##            "Driver", in look space (nose -Z, ground y = 0), so set_role keeps it.
##   look_id  the drawn look id (seats.json key); "" reads look meta "car_id".
##   who      a helmets.json design: "player", a story/drivers.json rival id
##            ("vex" ...), "versus_1".."versus_4". "" reads car meta "driver_id",
##            then look meta "driver_id", else "player". Changing the meta later
##            is picked up within half a second.
##
## Detail follows the look's role (meta "role", set by CarLook.set_role):
##   camera, garage  full figure (LOD0), animated; Low and Medium (phones) use LOD1
##   near            light figure (LOD1), animated; on Low the still silhouette
##   far             a still silhouette (LOD2), no wheel, no updates
## Movement comes only from the car's state, never from clips: hands hold the rim
## and turn with steer_angle, the head looks into the bend and now and then at a
## close rival (group "unleashed_cars") or a mirror, the body leans with the car's
## own acceleration (braking, throttle, cornering) on damped springs, jolts on
## car.impacted, and tenses while car.unleashed. Nothing updates while the driver
## is off screen (VisibleOnScreenNotifier3D) or at the far level.

const CarLook := preload("res://games/unleashed/cars/car_look.gd")
const SELF_PATH := "res://games/unleashed/driver/driver.gd"
const MODEL := "res://games/unleashed/models/driver/driver.glb"
const RIG := "res://games/unleashed/models/driver/driver_rig.json"
const SEATS := "res://games/unleashed/driver/seats.json"
const HELMETS := "res://games/unleashed/driver/helmets.json"
const SHADER := "res://games/unleashed/driver/driver.gdshader"
const NODE_NAME := "Driver"
const CARS_GROUP := "unleashed_cars"

## Steering wheel turn per degree of front wheel angle, and its stop (degrees).
const WHEEL_RATIO := 10.0
const WHEEL_STOP := 200.0
## The hands stay where they grip up to this wheel angle, then the rim slides through them.
const HAND_FOLLOW := 90.0
## The wheel sits this much nearer the chest than modelled, so the arms keep their bend
## and the far hand can follow the rim further over the top.
const WHEEL_PULL := Vector3(0.0, -0.015, 0.06)

static var _seats: Dictionary = {}
static var _helmets: Dictionary = {}
static var _rig: Dictionary = {}
static var _scene: PackedScene = null
static var _shader: Shader = null
static var _night := false
static var _night_checked := -100000

## Night is when the scene's key light (the first DirectionalLight3D) is a moon:
## the dash and instrument light then lifts the driver a little (shader cabin_light);
## by day the sky through the glass does (CABIN_LIGHT_DAY).
const NIGHT_KEY := 0.6
const CABIN_LIGHT_NIGHT := 0.22
## By day: the sky light that comes in through the glass, which the renderer's
## ambient misses inside a closed cabin.
const CABIN_LIGHT_DAY := 0.16

var car: Node = null
var look: Node3D = null
var look_id := ""
var who := ""
var fit: Dictionary = {}
var level := -1
## Tests set this to animate without a camera.
var force_animate := false
## Updates done (tests read it to see that off screen drivers cost nothing).
var updates := 0

var _model: Node3D
var _skel: Skeleton3D
var _lods: Array = [null, null, null]
var _wheel: MeshInstance3D
var _seat: MeshInstance3D
var _mat: ShaderMaterial
var _mat_still: ShaderMaterial
var _notifier: VisibleOnScreenNotifier3D
var _on_screen := true
var _who_explicit := false
var _design := ""
var _paint := Color(0, 0, 0, 0)
var _check_t := 0.0

var _bone := {}
var _parent := {}
var _rest_local := {}
var _rest_global := {}
var _order: Array = []
var _skel_inv := Transform3D.IDENTITY
var _wheel_c := Vector3.ZERO
var _wheel_axis := Vector3.BACK
var _wheel_offset := Vector3.ZERO
var _wheel_angle := 0.0

# body state (radians), springs
var _roll := 0.0
var _roll_v := 0.0
var _pitch := 0.0
var _pitch_v := 0.0
var _yaw := 0.0
var _yaw_v := 0.0
var _hpitch := 0.0
var _hpitch_v := 0.0
var _jolt := 0.0
var _tense := 0.0
var _acc := Vector3.ZERO
var _v_prev := Vector3.ZERO
var _p_prev := Vector3.ZERO
var _have_prev := false
var _t := 0.0
var _glance_t := 0.0
var _glance_left := 0.0
var _glance_yaw := 0.0
var _glance_pitch := 0.0
var _rival_rel := Vector3.ZERO
var _rival_t := 0.0
var _rng := RandomNumberGenerator.new()


# --- Public -------------------------------------------------------------

static func attach(p_car: Node, p_look: Node3D, p_look_id: String = "", p_who: String = "") -> Node3D:
	if p_look == null:
		return null
	var id := p_look_id if p_look_id != "" else str(p_look.get_meta("car_id", ""))
	var f := seat_of(id)
	if f.is_empty() or not bool(f.get("driver", true)):
		return null
	var old := p_look.get_node_or_null(NODE_NAME)
	if old != null:
		p_look.remove_child(old)
		old.free()
	if _model_scene() == null:
		return null
	var d: Node3D = (load(SELF_PATH) as GDScript).new()
	d.name = NODE_NAME
	d.car = p_car
	d.look = p_look
	d.look_id = id
	d.fit = f
	d._who_explicit = p_who != ""
	d.who = p_who
	d._build()
	p_look.add_child(d)
	return d


## The driver under a look (or null).
static func of(p_look: Node) -> Node3D:
	return p_look.get_node_or_null(NODE_NAME) as Node3D if p_look != null else null


## seats.json entry of a look id, {} when the car has none (then no driver is drawn).
static func seat_of(id: String) -> Dictionary:
	if _seats.is_empty():
		_seats = _read(SEATS)
	var cars: Dictionary = _seats.get("cars", {})
	return cars.get(id.to_lower(), {})


static func helmet_designs() -> Dictionary:
	if _helmets.is_empty():
		_helmets = _read(HELMETS)
	return _helmets.get("designs", {})


static func rig() -> Dictionary:
	if _rig.is_empty():
		_rig = _read(RIG)
	return _rig


## Forget cached data files (the fitting tool calls it after editing seats.json).
static func reload_data() -> void:
	_seats = {}
	_helmets = {}
	_rig = {}


## Sets the design (see helmets.json); "" goes back to the car's meta or "player".
func set_design(p_who: String) -> void:
	_who_explicit = p_who != ""
	who = p_who
	_apply_design()


func design() -> String:
	return _design


## Triangles drawn now (figure, wheel and seat).
func triangles() -> int:
	var n := 0
	for m: Variant in _lods + [_wheel, _seat]:
		if m != null and (m as MeshInstance3D).visible:
			n += _tris((m as MeshInstance3D).mesh)
	return n


## The wheel angle drawn (degrees, + to the left) and the head's look angle (radians, + right).
func wheel_angle() -> float:
	return _wheel_angle


func head_yaw() -> float:
	return _yaw


func body_lean() -> Vector2:
	return Vector2(_roll, _pitch)


## The level of detail and the meshes (tests and the fitting tool).
func meshes() -> Dictionary:
	return {"lod0": _lods[0], "lod1": _lods[1], "lod2": _lods[2], "wheel": _wheel, "seat": _seat, "skeleton": _skel}


## Joint positions in look space (the fitting tool tests these for clearance).
func joint_points() -> Dictionary:
	var out := {}
	var j: Dictionary = rig().get("joints", {})
	for k: String in j:
		out[k] = transform * _v(j[k])
	out["helmet_top"] = transform * (_v(rig().get("helmet_centre", [0, 0.68, 0.15])) + Vector3(0, 0.15, 0))
	out["helmet_centre"] = transform * _v(rig().get("helmet_centre", [0, 0.68, 0.15]))
	return out


## Run one update now (tests).
func step(delta: float) -> void:
	_update(delta)


# --- Building -----------------------------------------------------------

func _build() -> void:
	_rng.seed = hash(str(look_id) + str(get_instance_id()))
	var hip := _v(fit.get("hip", [-0.34, 0.45, 0.2]))
	var size := float(fit.get("size", 0.92))
	var recline := deg_to_rad(float(fit.get("recline", 0.0)))
	transform = Transform3D(Basis(Vector3.RIGHT, recline).scaled(Vector3(size, size, size)), hip)
	_model = _model_scene().instantiate() as Node3D
	_model.name = "Model"
	add_child(_model)
	_lods = [_model.find_child("driver_lod0", true, false), _model.find_child("driver_lod1", true, false),
			_model.find_child("driver_lod2", true, false)]
	_wheel = _model.find_child("steering_rim", true, false) as MeshInstance3D
	if _wheel == null:
		# Godot's importer reads a name ending in "_wheel" as a vehicle wheel: lift the mesh out of it.
		var vw := _model.find_child("steering", true, false)
		var mesh_node := vw.find_child("steering", true, false) if vw != null else null
		if mesh_node is MeshInstance3D:
			vw.remove_child(mesh_node)
			_model.add_child(mesh_node)
			mesh_node.name = "steering_wheel"
			vw.get_parent().remove_child(vw)
			vw.free()
			_wheel = mesh_node as MeshInstance3D
	_seat = _model.find_child("seat", true, false) as MeshInstance3D
	var sk := _model.find_children("*", "Skeleton3D", true, false)
	_skel = sk[0] as Skeleton3D if not sk.is_empty() else null
	if _shader == null:
		_shader = load(SHADER) as Shader
	_mat = ShaderMaterial.new()
	_mat.shader = _shader
	var r := rig()
	var hc := _v(r.get("helmet_centre", [0, 0.68, 0.15]))
	_mat.set_shader_parameter("helmet_centre", Vector3(hc.x, -hc.z, hc.y))
	var neck := _v((r.get("joints", {}) as Dictionary).get("neck", [0, 0.51, 0.2]))
	_mat.set_shader_parameter("neck_z", neck.y)
	_mat_still = _mat.duplicate() as ShaderMaterial
	_mat_still.set_shader_parameter("detail", 0.0)
	for m: Variant in _lods + [_wheel, _seat]:
		if m is MeshInstance3D:
			(m as MeshInstance3D).material_override = _mat
	if _lods[2] is MeshInstance3D:
		(_lods[2] as MeshInstance3D).material_override = _mat_still
	if _seat != null:
		_seat.visible = bool(fit.get("seat", false))
	_wheel_offset = _v(fit.get("wheel", [0, 0, 0])) + WHEEL_PULL
	_wheel_c = _v(r.get("wheel_centre", [0, 0.4, -0.33])) + _wheel_offset
	_wheel_axis = _v(r.get("wheel_axis", [0, 0.37, 0.93])).normalized()
	if _wheel != null:
		_wheel.position = _wheel_offset
	_setup_bones()
	_notifier = VisibleOnScreenNotifier3D.new()
	_notifier.aabb = AABB(Vector3(-0.35, -0.2, -1.0), Vector3(0.7, 1.2, 1.4))
	_notifier.screen_entered.connect(_on_screen_entered)
	_notifier.screen_exited.connect(_on_screen_exited)
	add_child(_notifier)
	_apply_design()
	_pick_level(true)


func _setup_bones() -> void:
	if _skel == null:
		return
	var xf := Transform3D.IDENTITY
	var n: Node = _skel
	while n != null and n != self:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	_skel_inv = xf.affine_inverse()
	for i in _skel.get_bone_count():
		var nm := _skel.get_bone_name(i)
		_bone[nm] = i
		_parent[i] = _skel.get_bone_parent(i)
		_rest_local[i] = _skel.get_bone_rest(i)
		_rest_global[i] = _skel.get_bone_global_rest(i)
	# parents first
	var todo: Array = range(_skel.get_bone_count())
	var done := {}
	while not todo.is_empty():
		var rest: Array = []
		for i: int in todo:
			var p: int = _parent[i]
			if p < 0 or done.has(p):
				_order.append(i)
				done[i] = true
			else:
				rest.append(i)
		if rest.size() == todo.size():
			_order += rest
			break
		todo = rest


func _on_screen_entered() -> void:
	_on_screen = true


func _on_screen_exited() -> void:
	_on_screen = false


func _apply_design() -> void:
	var id := who
	if not _who_explicit:
		id = ""
		if car != null and car.has_meta("driver_id"):
			id = str(car.get_meta("driver_id"))
		elif look != null and look.has_meta("driver_id"):
			id = str(look.get_meta("driver_id"))
	var designs := helmet_designs()
	if id == "" or not designs.has(id):
		id = "player"
	_design = id
	var d: Dictionary = designs.get(id, {})
	_paint = CarLook.paint_of(look) if look != null and look.has_meta("paint_material") else Color(0.16, 0.3, 0.62)
	var map := {"helmet_a": "a", "helmet_b": "b", "helmet_c": "c", "suit_main": "suit", "suit_accent": "accent",
			"suit_trim": "trim", "glove_colour": "gloves", "belt_colour": "belts", "visor_tint": "visor"}
	for m: ShaderMaterial in [_mat, _mat_still]:
		for k: String in map:
			m.set_shader_parameter(k, _colour(str(d.get(map[k], "#808080"))))
		m.set_shader_parameter("helmet_pattern", int(d.get("pattern", 0)))
		m.set_shader_parameter("helmet_metal", float(d.get("metal", 0.0)))


func _colour(s: String) -> Color:
	if s == "paint":
		return _paint
	if s == "contrast":
		# a shell that stands apart from the car: dark on light paint, light on dark paint
		return Color("#202226") if _paint.get_luminance() > 0.42 else Color("#eeeeea")
	return Color(s)


func _pick_level(force: bool = false) -> void:
	var role := str(look.get_meta("role", "camera")) if look != null else "camera"
	var tier := str(look.get_meta("tier", "high")) if look != null else "high"
	var want := 0
	if role == "far" or (role == "near" and tier == "low"):
		want = 2
	elif role == "near" or tier == "low" or tier == "medium":
		want = 1
	if want == level and not force:
		return
	level = want
	for i in 3:
		if _lods[i] != null:
			(_lods[i] as MeshInstance3D).visible = i == level
	if _wheel != null:
		_wheel.visible = level < 2
	if _seat != null:
		_seat.visible = bool(fit.get("seat", false)) and level < 2
	for m: Variant in _lods:
		if m is GeometryInstance3D:
			(m as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if level == 0 \
					else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _wheel != null:
		_wheel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if level > 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON


## Whether the scene is lit by night (cached for the whole scene, checked every 2 s).
static func is_night(tree: SceneTree) -> bool:
	var now := Time.get_ticks_msec()
	if now - _night_checked > 2000 and tree != null:
		_night_checked = now
		var key: DirectionalLight3D = null
		for n: Node in tree.root.find_children("*", "DirectionalLight3D", true, false):
			if (n as DirectionalLight3D).is_visible_in_tree():
				key = n
				break
		_night = key == null or key.light_energy < NIGHT_KEY
	return _night


func _update_night() -> void:
	if not is_inside_tree():
		return
	var v := CABIN_LIGHT_NIGHT if is_night(get_tree()) else CABIN_LIGHT_DAY
	# The parameter reads null until it has been set once: float(null) is an invalid call.
	var cur: Variant = _mat.get_shader_parameter("cabin_light")
	if cur == null or float(cur) != v:
		_mat.set_shader_parameter("cabin_light", v)
		_mat_still.set_shader_parameter("cabin_light", v * 0.6)


# --- Per frame ----------------------------------------------------------

func _process(delta: float) -> void:
	_check_t -= delta
	if _check_t <= 0.0:
		_check_t = 0.5
		_pick_level()
		_update_night()
		if not _who_explicit or _design == "player":
			var want_paint := CarLook.paint_of(look) if look != null and look.has_meta("paint_material") else _paint
			var meta_who := ""
			if not _who_explicit and car != null and car.has_meta("driver_id"):
				meta_who = str(car.get_meta("driver_id"))
			if want_paint != _paint or (meta_who != "" and meta_who != _design):
				_apply_design()
	if level >= 2:
		return
	if not _on_screen and not force_animate:
		return
	_update(delta)


func _update(delta: float) -> void:
	if delta <= 0.0 or _skel == null:
		return
	updates += 1
	_t += delta
	var steer_deg := 0.0
	var unleashed := false
	var slide := 0.0
	if car != null:
		steer_deg = float(car.get("steer_angle")) if "steer_angle" in car else 0.0
		unleashed = bool(car.get("unleashed")) if "unleashed" in car else false
		slide = float(car.get("slide_angle")) if "slide_angle" in car else 0.0
		_read_motion(delta)
		_find_rival(delta)
	# steering wheel (+ = to the left, counter clockwise as the driver sees it)
	var want_wheel := clampf(steer_deg * WHEEL_RATIO, -WHEEL_STOP, WHEEL_STOP)
	_wheel_angle = lerpf(_wheel_angle, want_wheel, 1.0 - exp(-delta * 22.0))
	if _wheel != null:
		var b := Basis(_wheel_axis, deg_to_rad(_wheel_angle))
		_wheel.transform = Transform3D(b, _wheel_c - b * (_wheel_c - _wheel_offset))
	# body: thrown against the car's acceleration (local: x right, z back)
	_tense = move_toward(_tense, 1.0 if unleashed else 0.0, delta * 2.5)
	var roll_t := clampf(-_acc.x * 0.012, -0.17, 0.17)
	var pitch_t := clampf(_acc.z * 0.011, -0.07, 0.15) + _tense * 0.06
	var k := 70.0 + _tense * 40.0
	var c := 2.0 * sqrt(k) * 0.55
	_roll_v += ((roll_t - _roll) * k - _roll_v * c) * delta
	_roll += _roll_v * delta
	_pitch_v += ((pitch_t - _pitch) * k - _pitch_v * c) * delta
	_pitch += _pitch_v * delta
	# head: into the bend, at a close rival or a mirror now and then
	var yaw_t := clampf(-deg_to_rad(steer_deg) * 1.6 - deg_to_rad(slide) * 0.4, -0.65, 0.65)
	var hp_t := _pitch * 0.4 - _tense * 0.05
	_glance(delta, absf(steer_deg))
	if _glance_left > 0.0:
		yaw_t = _glance_yaw
		hp_t += _glance_pitch
	var kh := 90.0
	var ch := 2.0 * sqrt(kh) * 0.75
	_yaw_v += ((yaw_t - _yaw) * kh - _yaw_v * ch) * delta
	_yaw += _yaw_v * delta
	_hpitch_v += ((hp_t - _hpitch) * kh - _hpitch_v * ch) * delta
	_hpitch += _hpitch_v * delta
	_jolt = move_toward(_jolt, 0.0, delta * 3.0)
	_pose()


func _read_motion(delta: float) -> void:
	var n := car as Node3D
	if n == null or not n.is_inside_tree():
		return
	var v := Vector3.ZERO
	if "linear_velocity" in n:
		v = n.get("linear_velocity")
	else:
		v = (n.global_position - _p_prev) / delta if _have_prev else Vector3.ZERO
	_p_prev = n.global_position
	if not _have_prev:
		_v_prev = v
		_have_prev = true
		if n.has_signal("impacted") and not n.is_connected("impacted", _on_impact):
			n.connect("impacted", _on_impact)
	var a := (v - _v_prev) / delta
	_v_prev = v
	var local := n.global_transform.basis.inverse() * a
	_acc = _acc.lerp(local, 1.0 - exp(-delta * 10.0))


func _on_impact(strength: float) -> void:
	var s := clampf(strength / 8.0, 0.0, 1.0)
	if s < 0.05:
		return
	_jolt = maxf(_jolt, s)
	_roll_v += _rng.randf_range(-1.0, 1.0) * s * 3.0
	_pitch_v += s * 2.2
	_hpitch_v += s * 3.0
	_yaw_v += _rng.randf_range(-1.0, 1.0) * s * 2.0


## Feed a hit by hand (tests, or a car without the signal).
func impact(strength: float) -> void:
	_on_impact(strength)


func _find_rival(delta: float) -> void:
	_rival_t -= delta
	if _rival_t > 0.0:
		return
	_rival_t = 0.5
	_rival_rel = Vector3.ZERO
	var me := car as Node3D
	if me == null or not me.is_inside_tree():
		return
	var inv := me.global_transform.affine_inverse()
	var best := 14.0
	for o: Node in me.get_tree().get_nodes_in_group(CARS_GROUP):
		if o == me or not (o is Node3D):
			continue
		var rel := inv * (o as Node3D).global_position
		var d := rel.length()
		if d < best and rel.z > -6.0:
			best = d
			_rival_rel = rel


func _glance(delta: float, steer_abs: float) -> void:
	if _glance_left > 0.0:
		_glance_left -= delta
		return
	_glance_t -= delta
	if _glance_t > 0.0:
		return
	_glance_t = _rng.randf_range(2.5, 7.0) if _rival_rel != Vector3.ZERO else _rng.randf_range(5.0, 11.0)
	if steer_abs > 12.0 or _tense > 0.5:
		return
	_glance_left = _rng.randf_range(0.45, 0.9)
	if _rival_rel != Vector3.ZERO:
		var yaw := atan2(_rival_rel.x, -_rival_rel.z)
		if absf(yaw) < 1.25:
			_glance_yaw = yaw
			_glance_pitch = 0.0
			return
		# behind: the mirror on that side, or the one in the middle
		if _rival_rel.x < -0.5:
			_glance_yaw = -0.85
			_glance_pitch = 0.05
		else:
			_glance_yaw = 0.42
			_glance_pitch = -0.14
		return
	if _rng.randf() < 0.6:
		_glance_yaw = 0.42
		_glance_pitch = -0.14
	else:
		_glance_yaw = -0.85
		_glance_pitch = 0.05


func _pose() -> void:
	var G := {}
	var breathe := sin(_t * 1.7) * 0.012
	var tremor := sin(_t * 23.0) * 0.004 * _tense + sin(_t * 31.0 + 1.3) * 0.003 * _jolt
	var roll := _roll + tremor
	var pitch := _pitch + breathe
	var fwd := Vector3(0, 0, -1)
	var q_lean_sp := Quaternion(fwd, roll * 0.45) * Quaternion(Vector3.RIGHT, -pitch * 0.45)
	var q_lean_ch := Quaternion(fwd, roll * 0.55) * Quaternion(Vector3.RIGHT, -pitch * 0.55)
	var q_neck := Quaternion(Vector3.UP, -_yaw * 0.35) * Quaternion(fwd, -roll * 0.3) * Quaternion(Vector3.RIGHT, -_hpitch * 0.4)
	var q_head := Quaternion(Vector3.UP, -_yaw * 0.65) * Quaternion(fwd, -roll * 0.35) * Quaternion(Vector3.RIGHT, -_hpitch * 0.6)
	var shrug := 0.09 * _tense + 0.03 * _jolt
	for i: int in _order:
		var nm := _skel.get_bone_name(i)
		var p: int = _parent[i]
		var base: Transform3D = (G[p] as Transform3D) * (_rest_local[i] as Transform3D) if p >= 0 else _rest_local[i]
		var q := Quaternion.IDENTITY
		match nm:
			"spine":
				q = q_lean_sp
			"chest":
				q = q_lean_ch
			"neck":
				q = q_neck
			"head":
				q = q_head
			"clavicle_l":
				q = Quaternion(Vector3.BACK, -shrug)
			"clavicle_r":
				q = Quaternion(Vector3.BACK, shrug)
		if q != Quaternion.IDENTITY:
			base.basis = Basis(q) * base.basis
		if nm.begins_with("upper_arm_"):
			_arm(nm.substr(10), G, i, base)
			continue
		if nm.begins_with("forearm_") or nm.begins_with("hand_"):
			if G.has(i):
				continue
		G[i] = base
	for i: int in _order:
		var p: int = _parent[i]
		var g: Transform3D = G[i]
		var local := (G[p] as Transform3D).affine_inverse() * g if p >= 0 else g
		_skel.set_bone_pose_rotation(i, local.basis.get_rotation_quaternion())


## Two bone reach from the shoulder to the grip on the turned rim.
func _arm(side: String, G: Dictionary, i_up: int, up_base: Transform3D) -> void:
	var i_fore: int = _bone.get("forearm_" + side, -1)
	var i_hand: int = _bone.get("hand_" + side, -1)
	if i_fore < 0 or i_hand < 0:
		G[i_up] = up_base
		return
	var axis_s := (_skel_inv.basis * _wheel_axis).normalized()
	var c_s := _skel_inv * _wheel_c
	var c_rest_s := _skel_inv * (_wheel_c - _wheel_offset)
	var hand_rest: Transform3D = _rest_global[i_hand]
	var S := up_base.origin
	var la := ((_rest_local[i_fore] as Transform3D).origin).length()
	var lb := ((_rest_local[i_hand] as Transform3D).origin).length()
	# the grip turns with the rim; a hand that would have to reach too far lets the
	# rim slide through it (it stays on the rim, a little behind the turn)
	var hand_ang := clampf(_wheel_angle, -HAND_FOLLOW, HAND_FOLLOW)
	var rot := Basis(axis_s, deg_to_rad(hand_ang))
	for k in 8:
		var o := c_s + rot * (hand_rest.origin - c_rest_s)
		if o.distance_to(S) <= (la + lb) * 0.985:
			break
		hand_ang *= 0.8
		rot = Basis(axis_s, deg_to_rad(hand_ang))
	var target := Transform3D(rot * hand_rest.basis, c_s + rot * (hand_rest.origin - c_rest_s))
	var T := target.origin
	var d := T - S
	var dist := clampf(d.length(), absf(la - lb) + 0.001, (la + lb) * 0.999)
	var dn := d.normalized()
	# elbow: where it is in the rest pose (moved with the shoulder), so the arm keeps its shape
	var elbow_rest: Vector3 = (up_base * (_rest_local[i_fore] as Transform3D)).origin
	var pole := elbow_rest + Vector3(0, -0.05, 0) + (elbow_rest - S).slide(dn) * 0.5
	var x := (la * la - lb * lb + dist * dist) / (2.0 * dist)
	var h := sqrt(maxf(la * la - x * x, 0.0))
	var perp := (pole - S).slide(dn).normalized()
	var E := S + dn * x + perp * h
	var up := up_base
	var dir_now := (up.basis * (_rest_local[i_fore] as Transform3D).origin).normalized()
	up.basis = Basis(Quaternion(dir_now, (E - S).normalized())) * up.basis
	G[i_up] = up
	var fore := up * (_rest_local[i_fore] as Transform3D)
	var dir_f := (fore.basis * (_rest_local[i_hand] as Transform3D).origin).normalized()
	fore.basis = Basis(Quaternion(dir_f, (T - fore.origin).normalized())) * fore.basis
	G[i_fore] = fore
	var hand := fore * (_rest_local[i_hand] as Transform3D)
	hand.basis = target.basis
	G[i_hand] = hand


# --- Helpers ------------------------------------------------------------

static func _model_scene() -> PackedScene:
	if _scene == null and ResourceLoader.exists(MODEL):
		_scene = load(MODEL) as PackedScene
	return _scene


static func _v(a: Variant) -> Vector3:
	if a is Vector3:
		return a
	var arr: Array = a if a is Array else [0, 0, 0]
	return Vector3(float(arr[0]), float(arr[1]), float(arr[2])) if arr.size() >= 3 else Vector3.ZERO


static func _tris(m: Mesh) -> int:
	if m == null:
		return 0
	var n := 0
	for s in m.get_surface_count():
		var a := m.surface_get_arrays(s)
		var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		n += idx.size() / 3 if idx.size() > 0 else (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return n


static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var p: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return p if p is Dictionary else {}
