extends RefCounted
## Hover pads: the suspension branch of a hover car (DESIGN.md section 4C).
##
## A hover car is the ordinary car (scripts/car.gd) with drive_type "hover" and
## its numbers from hover/hover_defaults.json. Its four suspension rays become
## repulsor pads. The car keeps doing everything else (steering, drift assist,
## Charge, boost, Unleash, air levelling, self righting); only its per-wheel
## loops are replaced by one call to suspension_step() below.
##
## The hook (in scripts/car.gd, member `pads`):
##   _ready():             if drive_type == "hover": pads = HoverPads.new(); pads.attach(self),
##                         before the body boxes, which it raises by pads.hull_lift()
##   _physics_process():   drive_accel and downforce are worked out first, then
##                         if pads: wheels_on_ground = pads.suspension_step(self, delta, drive_accel, downforce)
##                         else: the wheeled loops; surface = pads.surface
##   place():              if pads: pads.reset()
##   _integrate_forces():  if pads: pads.shove(state, velocity_before_this_step)
##   rest_clearance():     pads.rest_gap()
##
## What a pad does differently from a wheel:
## - The repulsor: a soft spring and damper (15,000 N/m, 2,400 for Skiff) over
##   hover_height (0.70 m) below each pad, so the pads, and the hull underside
##   with them, ride 0.55 m above the road at rest. Past that the field reaches
##   pad_reach (0.60 m) further with a weak tail (10% of the pad's share of the
##   weight, fading to nothing at 1.30 m). A pad counts as in reach anywhere
##   within 1.30 m: the car keeps its grip and drive over a crest or a bump and
##   only falls ("airborne") once every pad is out of reach. Close to the road
##   the field stiffens, so a 0.4 m bump is swallowed without the hull touching.
## - Lateral grip by the same tyre model with the hover numbers, applied at the
##   centre of mass height (a hover car does not roll outward on its "tyres").
##   Grip is multiplied, and drag added, by the surface under each pad.
## - Drive and brake are one push at the centre of mass along the ground: no
##   pitch under throttle, no per-wheel brake split.
## - Attitude: the pads bank the body into a turn (up to 7 degrees) and lift
##   the nose under braking (air brakes, up to 3 degrees) by changing each
##   pad's free length; extra levelling keeps it from ever rolling over a kerb.
##
## Feel values for effects and sound (read them after the step, all 0 to 1 unless named):
##   gap            pad height above the ground, mean of the pads in reach (m; 0.55 at rest)
##   glow           ground glow strength: 1 at rest height or lower, fades to 0 at full reach
##   ring_radius    radius of the dust or spray ring on the ground (m)
##   thrust_dir     where the thrusters push, in the car's own frame (unit Vector3; -Z is forward)
##   thrust         how hard they push
##   hum_pitch      hum pitch by pad compression (1.0 at rest; about 0.8 high, 1.5 squashed)
##   turbine_pitch  turbine whine pitch by speed (0.6 standing, 1.6 at top speed)
##   shear          air shear hiss in a slide (replaces tyre squeal)
##   pads_in_reach  how many pads reach the ground (0 to 4)
##   ground_point   the point on the ground under the car (world)
##   ground_normal  the ground's mean normal (world)
##   surface        the surface under most pads ("road", "water", ...)

const Surfaces := preload("res://games/unleashed/hover/surfaces.gd")
const Data := preload("res://games/unleashed/core/data.gd")
const CarScript := preload("res://games/unleashed/scripts/car.gd")
const DEFAULTS_PATH := "res://games/unleashed/hover/hover_defaults.json"
const GRAVITY := 9.8
const WORLD_LAYER := 1
const CAR_LAYER := 2
## The car's body box bottom sits this far above the ground at rest (car.gd _build_shapes:
## box centre 0.62 above the ground, 0.55 tall).
const CAR_BODY_CLEARANCE := 0.345

## The field's tail past hover_height: this fraction of the pad's share of the weight.
const FIELD_TAIL := 0.1
## Damping left in the tail (fraction of spring_damping).
const TAIL_DAMPING := 0.8
## Pad height below which the cushion stiffens (m), and how much stiffer it gets.
const CUSHION_GAP := 0.25
const CUSHION_MULT := 6.0
## Bank into a turn: degrees per g of sideways acceleration, and the most.
const BANK_PER_G := 6.0
const BANK_MAX := 7.0
## Nose lift under braking: degrees per g of slowing, and the most.
const PITCH_PER_G := 3.0
const PITCH_MAX := 3.0
## How quickly bank and pitch follow (per second).
const ATTITUDE_RESPONSE := 5.0
## Anti roll between the left and right pads (N per m), softer than a wheeled car's.
const ANTI_ROLL := 6000.0
## Tilt from the ground normal past which extra levelling acts (degrees), and its strength.
const ROLL_GUARD_DEG := 12.0
const ROLL_GUARD := 14.0
## Most force one pad gives, as a multiple of its share of the weight: enough to
## land a jump, never enough to launch the car off a kerb or a wall edge.
const MAX_PAD_FORCE := 5.0
## Most yaw (rad/s) one step of wall contact may add to a hover car.
const WALL_YAW_KICK := 1.5
## Most vertical speed (m/s) one step of wall contact may add or take away.
const WALL_VERTICAL_KICK := 0.5
## Compression speed is clamped to this (m/s) so a teleport or a landing never spikes the damper.
const MAX_COMPRESSION_SPEED := 8.0

var car: RigidBody3D
var hover_height := 0.70
var pad_reach := 0.60
var grip_scale := 1.0
var shove_scale := 1.15

# Feel values (see above).
var gap := 0.55
var glow := 1.0
var ring_radius := 1.6
var thrust_dir := Vector3.BACK
var thrust := 0.0
var hum_pitch := 1.0
var turbine_pitch := 0.6
var shear := 0.0
var pads_in_reach := 0
var ground_point := Vector3.ZERO
var ground_normal := Vector3.UP
var surface := "road"
## Body bank and nose lift being asked of the pads (degrees, + = left side down / nose up).
var bank := 0.0
var pitch := 0.0
## Per pad, for effects and tests.
var pad_contact: Array[bool] = [false, false, false, false]
var pad_gap: Array[float] = [0.0, 0.0, 0.0, 0.0]
var pad_surface: Array[String] = ["road", "road", "road", "road"]
var pad_point: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]

var _mounts: Array[Vector3] = []
# Reused every step (no allocation in the physics step).
var _query := PhysicsRayQueryParameters3D.new()
var _loads: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _compression: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _normals: Array[Vector3] = [Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP]
## surface name -> Vector2(grip, drag) for hover.
var _surf := {}
var _prev_distance: Array[float] = [-1.0, -1.0, -1.0, -1.0]
var _prev_forward_speed := 0.0
var _long_accel := 0.0
var _rest_gap := 0.55
var _prev_spin := Vector3.ZERO
var _spin_seen := false

static var _defaults: Dictionary = {}


# --- Making a car a hover car ---------------------------------------------

## The Skiff numbers keyed by the car's export names (hover/hover_defaults.json).
static func defaults() -> Dictionary:
	if _defaults.is_empty():
		var r := Data.load_json(DEFAULTS_PATH)
		if r.ok:
			_defaults = r.data.get("car", {})
	return _defaults


## Sets a car's exports to a hover profile (defaults() unless given), before it
## enters the tree. Keys the car does not have are skipped and returned.
static func apply_profile(target: Object, profile: Dictionary = {}) -> Array:
	var p := profile if not profile.is_empty() else defaults()
	var skipped := []
	for key in p:
		if key in target:
			target.set(key, p[key])
		else:
			skipped.append(key)
	return skipped


# --- The hook ---------------------------------------------------------------

## Called once from the car's _ready().
func attach(target: RigidBody3D) -> void:
	car = target
	hover_height = _num("hover_height", float(target.get("suspension_rest_length")))
	pad_reach = _num("pad_reach", 0.60)
	grip_scale = _num("hover_grip_scale", 1.0)
	shove_scale = _num("shove_scale", 1.15)
	var tw := float(car.get("half_track_width"))
	var wb := float(car.get("half_wheelbase"))
	_mounts = [Vector3(-tw, 0.0, -wb), Vector3(tw, 0.0, -wb), Vector3(-tw, 0.0, wb), Vector3(tw, 0.0, wb)]
	_rest_gap = rest_gap()
	reset()


func _num(key: String, fallback: float) -> float:
	if key in car:
		return float(car.get(key))
	return float(defaults().get(key, fallback))


## Full pad reach: the ray length (m).
func reach() -> float:
	return hover_height + pad_reach


## Pad (and hull underside) height above flat ground at rest (m): the spring's
## free length, less the sag under a quarter of the weight the tail does not carry.
func rest_gap() -> float:
	var k := float(car.get("spring_stiffness"))
	var share := float(car.get("car_mass")) * GRAVITY * 0.25
	return hover_height - share * (1.0 - FIELD_TAIL) / k


## How far the car's body boxes must be raised so the hull underside sits at
## the pads' height, the car origin (m). car.gd builds its boxes
## CAR_BODY_CLEARANCE above the ground it expects at ride_height() below the origin.
func hull_lift() -> float:
	return maxf(0.0, float(car.call("ride_height")) - CAR_BODY_CLEARANCE)


## The car was placed somewhere new.
func reset() -> void:
	for i in 4:
		_prev_distance[i] = -1.0
		pad_contact[i] = false
	bank = 0.0
	pitch = 0.0
	_prev_forward_speed = 0.0
	_long_accel = 0.0
	_spin_seen = false


## One physics step of the four pads. Applies every pad force to the car and
## returns how many pads reach the ground (the car's wheels_on_ground).
## drive_accel: the car's drive and brake acceleration this step (m/s², + forward);
## downforce: the car's downforce this step (N), which the car applies itself.
func suspension_step(c: RigidBody3D, delta: float, drive_accel: float, downforce: float) -> int:
	car = c
	var xf := c.global_transform
	var up := xf.basis.y
	var fwd := -xf.basis.z
	var right := xf.basis.x
	var vel := c.linear_velocity
	var mass := c.mass
	var space := c.get_world_3d().direct_space_state
	var k := float(c.get("spring_stiffness"))
	var damping := float(c.get("spring_damping"))
	var tyre_grip := float(c.get("tyre_grip")) * grip_scale
	var stiffness := float(c.get("grip_stiffness"))
	var drifting := bool(c.get("drifting"))
	var rear_grip := float(c.get("rear_grip"))
	var steer_angle := float(c.get("steer_angle"))
	var speed := float(c.get("speed"))
	var top := float(c.get("top_speed"))
	var com := xf * c.center_of_mass
	var com_height := c.center_of_mass.y

	_update_attitude(delta, up, fwd, vel, speed)
	var tan_bank := tan(deg_to_rad(bank))
	var tan_pitch := tan(deg_to_rad(pitch))
	var full := reach()
	var ray_len := full + absf(_mounts[0].x * tan_bank) + absf(_mounts[0].z * tan_pitch)
	var tail := mass * GRAVITY * 0.25 * FIELD_TAIL

	var loads := _loads
	var compression := _compression
	var normals := _normals
	var count := 0
	var rid := c.get_rid()
	_query.collision_mask = WORLD_LAYER
	_query.exclude = [rid]
	var normal_sum := Vector3.ZERO
	var point_sum := Vector3.ZERO
	var gap_sum := 0.0
	for i in 4:
		loads[i] = 0.0
		compression[i] = 0.0
		var m := _mounts[i]
		var mount := xf * m
		_query.from = mount
		_query.to = mount - up * ray_len
		var hit := space.intersect_ray(_query)
		# A pad over a wall top looks through it to the ground: pads never ride walls.
		if not hit.is_empty() and Surfaces.is_wall(hit.get("collider")):
			_query.exclude = [rid, (hit["collider"] as CollisionObject3D).get_rid()]
			hit = space.intersect_ray(_query)
			_query.exclude = [rid]
		# A hit that is not ground (a solid wall's face, by the car's own rule) is no pad contact.
		if not hit.is_empty() and not CarScript.is_ground_normal(hit["normal"] as Vector3, up):
			hit = {}
		# Spring length of this pad: left side shorter to bank left, front longer to lift the nose.
		var offset := signf(m.x) * absf(m.x) * tan_bank - signf(m.z) * absf(m.z) * tan_pitch
		var free_len := hover_height + offset
		var pad_end := full + offset
		var distance := ray_len + 1.0
		if not hit.is_empty():
			distance = mount.distance_to(hit["position"])
		if distance >= pad_end:
			pad_contact[i] = false
			_prev_distance[i] = -1.0
			pad_gap[i] = distance
			continue
		pad_contact[i] = true
		count += 1
		var comp := free_len - distance
		var comp_speed := 0.0
		if _prev_distance[i] >= 0.0:
			comp_speed = clampf((_prev_distance[i] - distance) / delta, -MAX_COMPRESSION_SPEED, MAX_COMPRESSION_SPEED)
		_prev_distance[i] = distance
		var force := 0.0
		if comp > 0.0:
			force = k * comp + tail + damping * comp_speed
		else:
			# The tail: weak, fading to nothing at the end of the pad's reach.
			force = tail * clampf((pad_end - distance) / maxf(pad_reach, 0.01), 0.0, 1.0) + damping * TAIL_DAMPING * comp_speed
		if distance < CUSHION_GAP:
			# The field stiffens close to the road, so the hull never touches down.
			force += k * CUSHION_MULT * (CUSHION_GAP - distance) + damping * comp_speed
		loads[i] = clampf(force, 0.0, tail / FIELD_TAIL * MAX_PAD_FORCE)
		compression[i] = comp
		normals[i] = hit["normal"]
		normal_sum += normals[i]
		point_sum += hit["position"]
		gap_sum += distance
		pad_gap[i] = distance
		pad_point[i] = hit["position"]
		pad_surface[i] = Surfaces.surface_of(hit.get("collider"))
	pads_in_reach = count

	# Anti roll between left and right pads.
	for pair in [[0, 1], [2, 3]]:
		var a: int = pair[0]
		var b: int = pair[1]
		if pad_contact[a] and pad_contact[b]:
			var roll := (maxf(compression[a], 0.0) - maxf(compression[b], 0.0)) * ANTI_ROLL
			loads[a] = maxf(loads[a] + roll, 0.0)
			loads[b] = maxf(loads[b] - roll, 0.0)

	if count == 0:
		_feel(delta, up, fwd, speed, top, drive_accel, steer_angle, 0.0)
		return 0

	ground_normal = normal_sum.normalized()
	ground_point = point_sum / count
	gap = gap_sum / count
	# The surface under most pads in reach.
	var best := 0
	for i in 4:
		if not pad_contact[i]:
			continue
		var n := 0
		for j in 4:
			if pad_contact[j] and pad_surface[j] == pad_surface[i]:
				n += 1
		if n > best:
			best = n
			surface = pad_surface[i]

	var share := mass / 4.0
	var drag_total := 0.0
	for i in 4:
		if not pad_contact[i]:
			continue
		var m := _mounts[i]
		var mount := xf * m
		var normal := normals[i]
		# Lift along the body's up, at the pad.
		c.apply_force(up * loads[i], mount - c.global_position)
		# Sideways grip at the pad, at the centre of mass height.
		var front := i < 2
		var pad_fwd := fwd
		if front:
			pad_fwd = fwd.rotated(up, deg_to_rad(steer_angle))
		pad_fwd = (pad_fwd - normal * pad_fwd.dot(normal)).normalized()
		var pad_right := pad_fwd.cross(normal).normalized()
		var at := xf * Vector3(m.x, com_height, m.z)
		var point_vel := vel + c.angular_velocity.cross(at - com)
		var slip := point_vel.dot(pad_right)
		var g := rear_grip if (not front or drifting) else 1.0
		var surf := _surface_numbers(pad_surface[i])
		var sg := surf.x
		var pad_load := loads[i] + downforce * 0.25
		var limit := tyre_grip * pad_load * g * sg
		var lateral := clampf(-slip * share / delta * stiffness * g * sg, -limit, limit)
		c.apply_force(pad_right * lateral, at - c.global_position)
		drag_total += surf.y * 0.25

	# Drive and brake: one push at the centre of mass, along the ground.
	var along := (fwd - ground_normal * fwd.dot(ground_normal)).normalized()
	var drive := drive_accel * mass
	if drifting and drive > 0.0:
		drive *= 1.0 - float(c.get("drift_speed_keep"))
	c.apply_central_force(along * drive)
	# Surface drag against the direction of travel.
	var flat := vel - ground_normal * vel.dot(ground_normal)
	if drag_total > 0.0 and flat.length() > 0.5:
		c.apply_central_force(-flat.normalized() * mass * minf(drag_total, flat.length() / delta))

	_guard_roll(up)
	_feel(delta, up, fwd, speed, top, drive_accel, steer_angle, float(count))
	return count


func _surface_numbers(name: String) -> Vector2:
	if not _surf.has(name):
		var n := Surfaces.numbers(name, "hover")
		_surf[name] = Vector2(float(n.get("grip", 1.0)), float(n.get("drag", 0.0)))
	return _surf[name]


## Bank into the turn and lift the nose under braking.
func _update_attitude(delta: float, up: Vector3, fwd: Vector3, vel: Vector3, speed: float) -> void:
	var fs := vel.dot(fwd)
	var a := (fs - _prev_forward_speed) / maxf(delta, 0.0001)
	_prev_forward_speed = fs
	_long_accel = lerpf(_long_accel, a, 1.0 - exp(-8.0 * delta))
	var yaw := car.angular_velocity.dot(up)
	var lateral_g := yaw * speed / GRAVITY
	var want_bank := clampf(lateral_g * BANK_PER_G, -BANK_MAX, BANK_MAX) if speed > 4.0 else 0.0
	var want_pitch := clampf(-_long_accel / GRAVITY * PITCH_PER_G, 0.0, PITCH_MAX) if fs > 2.0 and float(car.get("brake")) > 0.05 else 0.0
	var f := 1.0 - exp(-ATTITUDE_RESPONSE * delta)
	bank = lerpf(bank, want_bank, f)
	pitch = lerpf(pitch, want_pitch, f)


## Past ROLL_GUARD_DEG from the ground (a kerb strike, a shove), pull level hard.
func _guard_roll(up: Vector3) -> void:
	var axis := up.cross(ground_normal)
	var s := axis.length()
	var tilt := rad_to_deg(asin(clampf(s, 0.0, 1.0)))
	if up.dot(ground_normal) < 0.0:
		tilt = 180.0 - tilt
	if tilt <= ROLL_GUARD_DEG or s < 0.0001:
		return
	var excess := deg_to_rad(tilt - ROLL_GUARD_DEG)
	var spin := car.angular_velocity - ground_normal * car.angular_velocity.dot(ground_normal)
	car.apply_torque((axis.normalized() * excess * ROLL_GUARD - spin * 2.0) * car.mass * 1.2)


func _feel(delta: float, _up: Vector3, _fwd: Vector3, speed: float, top: float, drive_accel: float, steer_angle: float, pads: float) -> void:
	var f := 1.0 - exp(-10.0 * delta)
	if pads <= 0.0:
		# Nothing in reach: the glow and the ring fade as if the road fell away.
		gap = lerpf(gap, reach() + 1.0, 1.0 - exp(-3.0 * delta))
	var fade := maxf(reach() - _rest_gap, 0.05)
	glow = clampf(1.0 - (gap - _rest_gap) / fade, 0.0, 1.0)
	ring_radius = 1.2 + clampf(gap, 0.0, 3.0) * 1.1 + clampf(speed / maxf(top, 1.0), 0.0, 1.0) * 0.8
	hum_pitch = clampf(maxf(_rest_gap, 0.05) / maxf(gap, 0.08), 0.6, 1.8)
	turbine_pitch = 0.6 + clampf(speed / maxf(top, 1.0), 0.0, 1.3)
	var slide := absf(float(car.get("slide_angle")))
	shear = clampf((slide - 5.0) / 40.0, 0.0, 1.0) * clampf(speed / 15.0, 0.0, 1.0)
	# Thrusters push opposite their exhaust: drive blows back (+Z), steering blows to the side.
	var push := Vector3(-sin(deg_to_rad(steer_angle)), 0.0, -1.0) * clampf(drive_accel / 12.0, -1.0, 1.0)
	thrust = clampf(push.length(), 0.0, 1.0)
	if push.length() > 0.05:
		thrust_dir = thrust_dir.lerp(push.normalized(), f).normalized()


## Everything the sound, effects and haptics slices read, in one dictionary.
func feel_state() -> Dictionary:
	return {"gap": gap, "glow": glow, "ring_radius": ring_radius, "thrust_dir": thrust_dir, "thrust": thrust,
			"hum_pitch": hum_pitch, "turbine_pitch": turbine_pitch, "shear": shear,
			"pads_in_reach": pads_in_reach, "surface": surface, "bank": bank, "pitch": pitch}


## Contact rule for walls: a hover car sliding along a wall is turned and slowed
## by it, but never rolled, pitched or thrown up. A wheeled car's tyres hold it
## flat; the hull of a hover car is raised on a long lever above its centre of
## mass, so a corner hit on a wall (its seams, its end faces) kicks the hull's
## roll and pitch by several radians a second, the pads on the low side then
## answer with their full force and the car is thrown over the wall. Here the
## wall's change to the spin is cut down to its yaw (capped) and its change to
## the vertical speed is capped. Called from shove() with the body velocity seen last step.
func _wall_glance(state: PhysicsDirectBodyState3D, before: Vector3) -> void:
	var touched := false
	for i in state.get_contact_count():
		var other := state.get_contact_collider_object(i)
		if other != null and Surfaces.is_wall(other):
			touched = true
			break
	if touched and _spin_seen:
		var up := state.transform.basis.y
		var change := state.angular_velocity - _prev_spin
		var yaw := clampf(change.dot(up), -WALL_YAW_KICK, WALL_YAW_KICK)
		state.angular_velocity = _prev_spin + up * yaw
		# A wall is vertical: whatever speed up or down its corners and seams
		# add beyond what gravity and the pads gave in a step is a solver artefact.
		var dy := clampf(state.linear_velocity.y - before.y, -WALL_VERTICAL_KICK, WALL_VERTICAL_KICK)
		state.linear_velocity.y = before.y + dy
	_prev_spin = state.angular_velocity
	_spin_seen = true


## Contact rule: a hover car takes shove_scale times the push from a car hit.
## Call from the car's _integrate_forces with the body velocity seen in the
## previous call; scales the velocity change along the contact normal.
func shove(state: PhysicsDirectBodyState3D, before: Vector3) -> void:
	_wall_glance(state, before)
	if is_equal_approx(shove_scale, 1.0):
		return
	var change := state.linear_velocity - before
	var best := Vector3.ZERO
	for i in state.get_contact_count():
		var other := state.get_contact_collider_object(i)
		if not (other is RigidBody3D) or other == car:
			continue
		if (int((other as RigidBody3D).collision_layer) & CAR_LAYER) == 0:
			continue
		var n := state.get_contact_local_normal(i)
		n.y = 0.0
		if n.length() < 0.3:
			continue
		n = n.normalized()
		var along := change.dot(n)
		if absf(along) > best.length():
			best = n * along
	if best.length() > 0.3:
		state.linear_velocity += best * (shove_scale - 1.0)
