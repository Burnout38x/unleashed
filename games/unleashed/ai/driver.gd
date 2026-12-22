extends RefCounted
## One computer driver. It drives a car.gd car through the same public inputs a
## player's controls set (throttle, brake, steer, handbrake, boosting) with the
## car's input_enabled turned off, so it races on exactly the player's physics.
##
## Each physics step (called by field.gd before the cars step):
## - follows the racing line with a pure pursuit look ahead,
## - holds a speed profile built from the line's curvature at its own pace
##   (sideways grip and braking it plans with; never above the car's top speed),
## - drifts the tightest bends (handbrake flick), boosts on straights,
## - passes slower cars on the side with room, follows when there is none,
##   keeps a car's width from cars alongside, and defends the inside once,
## - side checks or hunts the player at Pro and Legend,
## - makes mistakes at its difficulty's rate (late brake, run wide, lift, tail out),
## - backs out when stuck, turns round when facing the wrong way, and as a last
##   resort respawns by the design's rule: 30 m back on the line at 60% of the
##   line's speed, ghosted for 1.5 s.
## Far from the player it can run "on rails" (no physics): see field.gd.

const Line := preload("res://games/unleashed/ai/racing_line.gd")
const Events := preload("res://games/unleashed/core/events.gd")
const Traffic := preload("res://games/unleashed/charge/traffic.gd")
const GRAVITY := 9.8
const CAR_LAYER := 2
## Corners tighter than this curvature (radius under 28 m) are drifted when drifting is on.
const DRIFT_KAPPA := 1.0 / 28.0
## Stall: no 3 m of progress for this long starts backing out, then respawns (s).
const STALL_REVERSE_AFTER := 0.8
const STALL_RESPAWN_AFTER := 2.0
const RESPAWN_BACK := 30.0
const RESPAWN_SPEED_SHARE := 0.6
const GHOST_TIME := 1.5
## Gap kept to the side of another car (centre to centre, m).
const SIDE_GAP := 2.9
## A car whose centre is within this of ours sideways is in our lane (m): a car's width and 0.4 m.
const LANE_HALF := 2.3
## Following: a car length plus 2 m, plus this many seconds of our speed, closing at most as
## fast as this braking (m/s²) can undo.
const FOLLOW_GAP := 6.2
const FOLLOW_TIME := 0.12
const FOLLOW_BRAKE := 7.0
## The start: hold the grid lane this long before taking the racing line (s).
const START_HOLD := 4.0
## A car joining the rails blends sideways onto the racing line over about this long (s).
const RAIL_BLEND_S := 1.0
const RAIL_BLEND_MAX := 2.0

## Shortcuts: a driver that means to take one lines up on its centre line this far before its entry (m),
## keeps this much clear of a car going in ahead of it (m), and counts a car as just gone in for this far (m).
const CUT_APPROACH := 45.0
const CUT_DECIDE := 130.0
const CUT_GAP := 14.0
const CUT_FRESH := 45.0

signal gadget_wanted(driver_id: String, kind: String)

var id := "bot"
var car: RigidBody3D
var track
var line
var difficulty := "pro"
var tune: Dictionary = {}
var is_rival := false
## Roster style: "drifter" drifts more, "late_braker" brakes later and errs late, "blocker" defends harder.
var style := ""
## Pace scale against the reference lap (1.0 = reference). Set from tuning; Rival runs at the band's top.
var pace_base := 1.0
## Catch up now, as a fraction of pace (+ faster), set by field.gd.
var catch_up := 0.0
var mistakes_on := true
var drift_on := true
var boost_on := true
## The gadget S6 gave this driver ("" for none); Legend asks to drop a Cold Patch at corner entries.
var held_gadget := ""
## Driving only while racing; otherwise it holds the brake.
var racing := false
## Set by field.gd: the human car (or null).
var player: RigidBody3D = null

# State others may read.
var s := 0.0
var lateral := 0.0
var progress := 0.0
var on_rails := false
var stall_time := 0.0
var max_stall := 0.0
## Why and where each respawn happened (for tests and tuning).
var respawn_log: Array[String] = []
var _since_respawn := 99.0
var _grid_lateral := 0.0
var _turn_dir := 0.0
var _keep_turn_dir := false
var _blocked_time := 0.0
var respawns := 0
var mistakes := 0
var last_mistake := ""
var lap_times: Array[float] = []
var race_time := 0.0
## True from the moment it boosts until its speed is back at or below top speed.
var over_top_by_boost := false
var ghost_time := 0.0

var _ref_lat := 12.0
var _ref_brake := 13.0
var _lat_limit := 14.0
var _brake_limit := 16.0
var _straight_cap := 1.0
var _profile := PackedFloat32Array()
var _boost_profile := PackedFloat32Array()
var _profile_pace := -1.0
var _anchor := 0.0
var _lap_start := 0.0
var _laps_seen := 0
var _rng := RandomNumberGenerator.new()
var _next_mistake := 0.0
var _mistake_left := 0.0
var _mistake_dir := 0.0
var _mode := "drive"
var _mode_time := 0.0
var _wrong_time := 0.0
var _flip_time := 0.0
var _side_bias := 0.0
var _defend_left := 0.0
var _defend_cool := 0.0
var _check_left := 0.0
var _check_cool := 0.0
var _check_dir := 0.0
var _drift_left := 0.0
var _drift_cool := 0.0
var _rail_speed := 0.0
var _saved_layer := CAR_LAYER
var _saved_mask := 1
var _gadget_cool := 0.0

## The track's shortcuts (ai/shortcuts.gd, set by field.gd) and whether this driver may use them.
var shortcuts: RefCounted = null
var shortcuts_on := true
## The shortcut this driver is in (-1: none) and how far along its centre line (m).
var cut_index := -1
var cut_u := 0.0
## Each decision it made: [cut id, lap, took]; how often it went through each; [cut id, race time in, race time out].
var cut_log: Array = []
var cuts_taken := {}
var cut_times: Array = []
var _cut_plan := {}
var _cut_lap := {}
var _cut_rng := RandomNumberGenerator.new()
var _cut_lost := false


func _init(p_car: RigidBody3D, adapter: RefCounted, p_id: String, p_difficulty: String, tuning: Dictionary, seed_value: int = 0) -> void:
	car = p_car
	track = adapter
	line = Line.for_track(adapter)
	id = p_id
	difficulty = p_difficulty
	var rows: Dictionary = tuning.get("difficulties", {})
	tune = rows.get(difficulty, rows.get("pro", {}))
	var ref: Dictionary = tuning.get("reference", {})
	_ref_lat = float(ref.get("corner_accel", 12.0))
	_ref_brake = float(ref.get("brake_accel", 13.0))
	var limits: Dictionary = tuning.get("limits", {})
	_lat_limit = float(car.get("tyre_grip")) * GRAVITY * float(limits.get("corner_grip_share", 0.95))
	_brake_limit = float(car.get("brake_deceleration")) * float(limits.get("brake_share", 0.92))
	pace_base = float(tune.get("pace", 1.0))
	_straight_cap = float(tune.get("straight_cap", 1.0))
	_rng.seed = seed_value if seed_value != 0 else hash(id)
	_cut_rng.seed = hash("cut|%s|%d" % [id, seed_value])
	_schedule_mistake()
	car.set("input_enabled", false)
	if "car_id" in car:
		car.set("car_id", id)
	_saved_layer = car.collision_layer
	_saved_mask = car.collision_mask
	sync_from_car()


## Re-reads where the car is (after the race manager places it on the grid).
func sync_from_car() -> void:
	s = track.nearest_s(car.global_position, -1.0)
	lateral = track.lateral_at(car.global_position, s)
	progress = track.delta_s(0.0, s)
	_anchor = progress
	_grid_lateral = lateral
	_laps_seen = floori(progress / track.length)
	stall_time = 0.0
	cut_index = -1
	_cut_lost = false


## The pace (1.0 = reference) the driver is planning with right now.
func pace_now() -> float:
	# A Rival drives at the top of its band, never beyond (section 5).
	var base := float(tune.get("pace_top", pace_base)) if is_rival else pace_base
	return base * (1.0 + catch_up)


func laps_done() -> int:
	return maxi(floori(progress / track.length), 0)


## Target speed (m/s) at s for this driver right now.
func target_speed_at(at_s: float) -> float:
	_ensure_profile()
	return _profile[line.index(at_s)]


func highest_target_speed() -> float:
	_ensure_profile()
	var m := 0.0
	for v in _profile:
		m = maxf(m, v)
	return m


func _ensure_profile() -> void:
	var p := pace_now()
	if absf(p - _profile_pace) < 0.002 and not _profile.is_empty():
		return
	_profile_pace = p
	var lat := minf(_ref_lat * p * p, _lat_limit)
	var brk := minf(_ref_brake * p * p, _brake_limit)
	if style == "late_braker":
		brk = minf(brk * 1.06, _brake_limit)
	# Never plan above the car's own top speed.
	var vmax := float(car.get("top_speed")) * minf(_straight_cap, 1.0)
	_profile = line.profile(lat, brk, vmax)
	# While boosting the car's own top speed is higher: the same corners, a higher cap.
	var factor := float(car.get("boost_top_factor")) if "boost_top_factor" in car else 1.2
	_boost_profile = line.profile(lat, brk, float(car.get("top_speed")) * factor)


# --- The step --------------------------------------------------------------------

func step(delta: float, others: Array) -> void:
	if car == null or not is_instance_valid(car):
		return
	if ghost_time > 0.0:
		ghost_time -= delta
		if ghost_time <= 0.0:
			car.collision_layer = _saved_layer
			car.collision_mask = _saved_mask
	if on_rails:
		_rail_step(delta, others)
		_after_move(delta)
		return
	var prev := s
	if cut_index >= 0:
		_cut_locate()
	else:
		s = track.nearest_s(car.global_position, s)
		lateral = track.lateral_at(car.global_position, s)
	progress += track.delta_s(prev, s)
	_cut_housekeeping()
	_after_move(delta)
	if not racing:
		_controls(0.0, 1.0, 0.0, false, false)
		return
	_ensure_profile()
	var speed: float = car.get("speed")
	var top: float = car.get("top_speed")
	_timers(delta)
	if not _recover(delta, speed):
		_drive(delta, speed, others)
	# After the controls are decided: a boost asked for this step lifts the
	# allowance this step, not the next (the car only reports boosting once it has stepped).
	_track_speed_allowance(speed, top)


## Above its plain top speed a car may only be carried there by what the car
## itself gives every driver: boost (× boost_top_factor), Unleash
## (× unleash_top_factor) or slipstream (+4% top speed). Remembered until the
## speed is back at or below top speed; tests read speed_allowance().
func _track_speed_allowance(speed: float, top: float) -> void:
	var boost_asked: bool = bool(car.get("boosting")) and _meter() > 0.0
	if bool(car.call("is_boosting")) or boost_asked:
		over_top_by_boost = true
		_allow_factor = maxf(_allow_factor, float(car.get("boost_top_factor")) if "boost_top_factor" in car else 1.25)
	if "unleashed" in car and bool(car.get("unleashed")):
		over_top_by_boost = true
		_allow_factor = maxf(_allow_factor, float(car.get("unleash_top_factor")) if "unleash_top_factor" in car else 1.3)
	if "slipstreaming" in car and bool(car.get("slipstreaming")):
		_allow_slip = true
	if speed <= top and not boost_asked:
		over_top_by_boost = false
		_allow_factor = 1.0
		_allow_slip = false


## The highest speed this car may have right now without breaking physics (m/s).
func speed_allowance() -> float:
	var top: float = car.get("top_speed")
	if on_rails:
		return top
	return top * _allow_factor * (Traffic.SLIPSTREAM_TOP_SPEED if _allow_slip else 1.0)


var _allow_factor := 1.0
var _allow_slip := false


## Lap counting, stall clock and the respawn safety net, for rails and physics alike.
func _after_move(delta: float) -> void:
	if not racing:
		return
	race_time += delta
	var done := floori(progress / track.length)
	if done > _laps_seen:
		if done >= 1:
			lap_times.append(race_time - _lap_start)
		_lap_start = race_time
		_laps_seen = done
	if progress > _anchor + 3.0:
		_anchor = progress
		stall_time = 0.0
	else:
		stall_time += delta
	max_stall = maxf(max_stall, stall_time)


func _timers(delta: float) -> void:
	_mode_time += delta
	_defend_left -= delta
	_defend_cool -= delta
	_check_left -= delta
	_check_cool -= delta
	_drift_left -= delta
	_drift_cool -= delta
	_mistake_left -= delta
	_gadget_cool -= delta
	if mistakes_on:
		_next_mistake -= delta


# --- Recovery ---------------------------------------------------------------------

## Returns true when recovery has the controls this step.
func _recover(delta: float, speed: float) -> bool:
	var fwd := -car.global_transform.basis.z
	var t: Vector3 = track.tangent_at(s) if cut_index < 0 else shortcuts.tangent_at(cut_index, cut_u)
	var facing := Vector2(fwd.x, fwd.z).normalized().dot(Vector2(t.x, t.z).normalized())
	_wrong_time = _wrong_time + delta if facing < -0.2 else 0.0
	_flip_time = _flip_time + delta if car.global_transform.basis.y.y < 0.3 else 0.0
	var pos := car.global_position
	_since_respawn += delta
	var stuck := stall_time > STALL_RESPAWN_AFTER
	var reason := ""
	if stuck:
		reason = "stuck"
	elif _flip_time > 1.5:
		reason = "flipped"
	elif cut_index >= 0:
		if _cut_lost:
			reason = "off the shortcut"
	elif not track.in_bounds(pos, _drive_type()) or absf(lateral) > track.width_at(s) * 0.5 + 6.0:
		reason = "off track"
	if reason != "":
		respawn(reason)
		return true
	if _mode == "drive":
		if _wrong_time > 0.5:
			_set_mode("turn")
		elif stall_time > STALL_REVERSE_AFTER and speed < 3.0:
			_set_mode("reverse")
	match _mode:
		"reverse":
			# Back away from what holds the car, steering the nose toward the line.
			var target: Vector3 = track.point_off(s + 12.0, line.offset_at(s + 12.0)) if cut_index < 0 \
					else shortcuts.point_at(cut_index, minf(cut_u + 12.0, shortcuts.length_of(cut_index)))
			var local := car.global_transform.affine_inverse() * target
			var dir := signf(-local.x)
			_controls(0.0, 1.0, -dir, false, false)
			if _mode_time > 1.1 or (_mode_time > 0.6 and facing > 0.5 and absf(lateral) < (track.width_at(s) if cut_index < 0 else 8.0) * 0.5 - 2.0):
				_set_mode("drive")
			return true
		"turn":
			# A tight U turn toward the track direction, slowly, the way chosen
			# when the turn began (fwd × t pointing up: the track runs to the left).
			if _turn_dir == 0.0:
				var side := signf(fwd.cross(t).y)
				# Nearly backwards: swing toward the wider side of the road (facing
				# backwards, the track's right is the car's left).
				_turn_dir = side if absf(fwd.cross(t).y) > 0.2 else (1.0 if lateral > 0.0 else -1.0)
			_blocked_time = _blocked_time + delta if speed < 1.5 else 0.0
			if speed > 9.0:
				_controls(0.0, 0.8, _turn_dir, false, false)
			else:
				_controls(0.55, 0.0, _turn_dir, false, false)
			if facing > 0.6:
				_set_mode("drive")
			elif _blocked_time > 0.6:
				# Nose in a wall: back out with the wheels the other way, then try again.
				_set_mode("back_turn")
			elif _mode_time > 4.0:
				respawn("could not turn round")
			return true
		"back_turn":
			_controls(0.0, 1.0, -_turn_dir, false, false)
			if _mode_time > 1.0:
				_set_mode("turn")
				_keep_turn_dir = true
			return true
	return false


func _set_mode(m: String) -> void:
	if m == "turn" and not _keep_turn_dir:
		_turn_dir = 0.0
	_keep_turn_dir = false
	_blocked_time = 0.0
	_mode = m
	_mode_time = 0.0


## The design's recovery rule: 30 m back on the racing line, at 60% of the line's
## speed there, ghosted (no car contact) for 1.5 s.
func respawn(reason: String = "asked") -> void:
	if cut_index >= 0:
		_respawn_in_cut(reason)
		return
	respawn_log.append("%.1f s %s at s %.0f, %.1f m off centre, %.1f m/s" % [race_time, reason, s, lateral, float(car.get("speed"))])
	_since_respawn = 0.0
	var at := fposmod(s - RESPAWN_BACK, track.length)
	var off: float = line.offset_at(at)
	var p: Vector3 = track.point_off(at, off)
	p.y = track.surface_height(p) + float(car.call("ride_height")) + 0.05
	var t: Vector3 = line.tangent[line.index(at)]
	car.call("place", Transform3D(Basis.looking_at(t, Vector3.UP), p))
	_ensure_profile()
	var v := _profile[line.index(at)] * RESPAWN_SPEED_SHARE
	car.linear_velocity = t * v
	progress += track.delta_s(s, at)
	s = at
	lateral = off
	respawns += 1
	# The car is going again: the stuck clock starts over from here.
	_anchor = progress
	stall_time = 0.0
	_set_mode("drive")
	_wrong_time = 0.0
	_flip_time = 0.0
	ghost_time = GHOST_TIME
	car.collision_layer = 0
	car.collision_mask = _saved_mask & ~CAR_LAYER
	Events.bus().respawned.emit(id)


# --- Driving ------------------------------------------------------------------------

func _drive(delta: float, speed: float, others: Array) -> void:
	if cut_index >= 0:
		_drive_cut(delta, speed, others)
		return
	var top: float = car.get("top_speed")
	var half: float = track.width_at(s) * 0.5
	var look := clampf(6.0 + speed * 0.45, 8.0, 30.0)
	var s_look := s + look
	var line_off: float = line.offset_at(s_look)
	if race_time < START_HOLD:
		# Off the grid every car keeps its lane, then eases onto the line.
		line_off = lerpf(_grid_lateral, line_off, clampf(race_time / START_HOLD, 0.0, 1.0) ** 2)
	var want := _profile[line.index(s + speed * 0.12 + 1.0)]
	var throttle_cap := 1.0
	var flick := false
	# A shortcut it means to take: line up on its centre line and carry the speed it is entered at.
	var pk := planned_cut()
	if pk >= 0:
		var ahead: float = track.delta_s(s, float(shortcuts.get_cut(pk)["s0"]))
		if ahead < CUT_APPROACH:
			line_off = lerpf(line_off, 0.0, clampf((CUT_APPROACH - ahead) / 30.0, 0.0, 1.0))
		if ahead < 70.0:
			want = minf(shortcuts.speed_at(pk, 0.0, _drive_type()) * pace_now(), top)
	# Mistakes.
	if pk < 0 and mistakes_on and _next_mistake <= 0.0 and _mistake_left <= 0.0:
		_try_mistake(speed)
	if _mistake_left > 0.0:
		match last_mistake:
			"late_brake":
				want = maxf(want, _profile[line.index(s - 22.0)])
			"wide":
				line_off += _mistake_dir * 3.2
				want *= 0.98
			"lift":
				throttle_cap = 0.2
			"tail_out":
				flick = _mistake_left > 0.25
	# Traffic: a sideways bias from the line and a speed cap behind a blocked car.
	var cap := _traffic(delta, speed, others, line_off, half)
	if pk >= 0:
		cap = minf(cap, _cut_entry_cap(pk, others))
	want = minf(want, cap)
	var off := clampf(line_off + _side_bias, -(half - 1.4), half - 1.4)
	var target: Vector3 = track.point_off(s_look, off)
	var steer := _pursuit(target, speed)
	# Drift the tightest bends: a handbrake flick at the turn in, then steer the slide.
	if drift_on and _drift_cool <= 0.0 and speed > 17.0 and _mistake_left <= 0.0:
		var c: Array = line.corner_ahead(s, speed * 0.35 + 4.0, DRIFT_KAPPA)
		if c[0] >= 0.0 and c[0] < speed * 0.35 + 4.0 and absf(_side_bias) < 1.0:
			_drift_left = 0.28
			_drift_cool = 4.0
	if _drift_left > 0.0:
		flick = true
		var c2: Array = line.corner_ahead(s, 40.0, DRIFT_KAPPA)
		if c2[1] != 0.0:
			steer = c2[1]
	# Pedals.
	var throttle := 0.0
	var brake := 0.0
	if speed > want + 1.0:
		brake = clampf((speed - want) / 4.0, 0.25, 1.0)
	else:
		throttle = clampf(0.35 + (want - speed) * 0.6, 0.0, 1.0)
	if over_top_by_boost and speed > top and not bool(car.call("is_boosting")):
		throttle = minf(throttle, 0.3)
	throttle = minf(throttle, throttle_cap)
	if flick:
		brake = 0.0
		throttle = maxf(throttle, 0.6)
	# Boost where there is speed to gain (out of bends, down straights) with
	# enough Charge; never while drifting. While boosting the target follows the
	# boost profile: the car's boosted top speed, the same braking points.
	var boosting := false
	if boost_on and _straight_cap >= 1.0 and not bool(car.get("drifting")) and not flick and absf(steer) < 0.3:
		var idx: int = line.index(s + speed * 0.12 + 1.0)
		var bwant := _boost_profile[idx]
		var ahead := _boost_profile[line.index(s + maxf(speed, 15.0) * 1.2)]
		var on := bool(car.call("is_boosting"))
		var room := bwant > speed + 6.0 and ahead > speed + 4.0
		var keep := on and bwant > speed + 0.5 and ahead > speed
		if (room and _meter() >= float(tune.get("boost_from", 0.35))) or (keep and _meter() > 0.0):
			boosting = true
			throttle = 1.0
			brake = 0.0
	_controls(throttle, brake, steer, flick, boosting)
	_maybe_unleash(speed)
	_maybe_gadget(speed)


## Pure pursuit: the front wheel angle that arcs the car through the target,
## as a share of the car's steering lock at this speed.
func _pursuit(target: Vector3, speed: float) -> float:
	var local := car.global_transform.affine_inverse() * target
	var error := atan2(-local.x, -local.z)
	var lock := deg_to_rad(lerpf(float(car.get("steer_angle_slow")), float(car.get("steer_angle_fast")),
			smoothstep(0.0, float(car.get("steer_fade_speed")), speed)))
	var distance := maxf(Vector2(local.x, local.z).length(), 4.0)
	var wheelbase := float(car.get("half_wheelbase")) * 2.0
	var wheel := atan(2.0 * wheelbase * sin(error) / distance)
	return clampf(wheel / lock, -1.0, 1.0)


## Passing, following, spacing, defending and the player checks. Moves
## _side_bias (m, from the racing line) and returns a speed cap.
func _traffic(delta: float, speed: float, others: Array, line_off: float, half: float) -> float:
	var cap := INF
	var want_bias := 0.0
	var room := half - 1.6
	var aggression: String = tune.get("aggression", "none")
	for o: Dictionary in others:
		if o["car"] == car:
			continue
		var ds: float = track.delta_s(s, o["s"])
		var dl: float = float(o["lateral"]) - lateral
		var ov: float = o["speed"]
		var is_player: bool = o.get("is_player", false)
		var closing := speed - ov
		var in_lane := absf(dl) < LANE_HALF
		if ds > 0.0 and ds < 14.0 + maxf(closing, 0.0) * 2.5 and in_lane and closing > -1.0:
			# A car ahead in our lane: pass on the side with room, nearer our line.
			var a := clampf(float(o["lateral"]) + SIDE_GAP + 0.4, -room, room)
			var b := clampf(float(o["lateral"]) - SIDE_GAP - 0.4, -room, room)
			var a_ok := absf(a - float(o["lateral"])) >= SIDE_GAP
			var b_ok := absf(b - float(o["lateral"])) >= SIDE_GAP
			if aggression == "hunt" and is_player and a_ok and b_ok:
				# Hunt: come past on the side that leaves the player nearer the wall.
				var pick := a if float(o["lateral"]) < 0.0 else b
				want_bias = pick - line_off
			elif a_ok or b_ok:
				var pick := a
				if not a_ok or (b_ok and absf(b - line_off) < absf(a - line_off)):
					pick = b
				want_bias = pick - line_off
		if ds > 0.0 and ds < 60.0 and in_lane:
			# Never ram: keep a following gap (a car length, 2 m and 0.12 s), and
			# close on it no faster than a firm brake could take back.
			var gap := ds - FOLLOW_GAP - speed * FOLLOW_TIME
			var c := ov + (sqrt(2.0 * FOLLOW_BRAKE * gap) if gap > 0.0 else gap * 0.8)
			cap = minf(cap, maxf(c, 0.0))
		elif ds < 6.0 and ds > -8.0 and absf(dl) < SIDE_GAP:
			# Alongside, or just passed: keep a car's width (no cutting back in
			# until the other car is 8 m behind).
			want_bias = (lateral - signf(dl if dl != 0.0 else 1.0) * (SIDE_GAP - absf(dl) + 0.4)) - line_off
		elif ds < 0.0 and ds > -22.0 and -closing > 1.0 and absf(dl) < 4.5 and difficulty != "rookie" \
				and _defend_cool <= 0.0:
			# Defend once: take the inside of the next bend, then hold it.
			var c: Array = line.corner_ahead(s, 140.0, 0.01)
			if c[0] >= 0.0:
				_defend_dir_set(c[1] * (room - 0.5))
		if is_player and aggression != "none" and _check_cool <= 0.0 and absf(ds) < 3.5 \
				and absf(dl) > 1.6 and absf(dl) < 3.6 and speed > 15.0 and ov > 15.0:
			# Side check: a short lean into the player (never from behind).
			_check_dir = signf(dl)
			_check_left = 0.45
			_check_cool = 3.0 if aggression == "hunt" or is_rival else 6.0
	if _defend_left > 0.0:
		want_bias = _defend_target - line_off
	if _check_left > 0.0:
		want_bias = (lateral + _check_dir * 1.2) - line_off
	_side_bias = move_toward(_side_bias, want_bias, delta * (4.0 if _check_left > 0.0 else 3.0))
	return cap


var _defend_target := 0.0


func _defend_dir_set(target_off: float) -> void:
	if target_off == 0.0:
		return
	_defend_target = target_off
	_defend_left = 2.0 if style != "blocker" else 3.0
	_defend_cool = 6.0


func _meter() -> float:
	if "charge" in car:
		return float(car.get("charge")) / 3.0
	return float(car.get("boost"))


func _maybe_unleash(speed: float) -> void:
	if not ("unleash_pressed" in car):
		return
	var full := "charge" in car and float(car.get("charge")) >= 3.0
	car.set("unleash_pressed", full and speed > 30.0 and _profile[line.index(s + 120.0)] >= float(car.get("top_speed")) * 0.97)


func _maybe_gadget(_speed: float) -> void:
	if held_gadget == "" or _gadget_cool > 0.0:
		return
	if held_gadget == "cold_patch" and tune.get("aggression", "") == "hunt":
		var c: Array = line.corner_ahead(s, 25.0, 0.012)
		if c[0] >= 0.0 and c[0] < 12.0:
			_gadget_cool = 2.0
			gadget_wanted.emit(id, held_gadget)


func _controls(throttle: float, brake: float, steer: float, handbrake: bool, boosting: bool) -> void:
	car.set("throttle", throttle)
	car.set("brake", brake)
	car.set("steer", steer)
	car.set("handbrake", handbrake)
	car.set("boosting", boosting)


# --- Mistakes -------------------------------------------------------------------------

func _schedule_mistake() -> void:
	var every := float(tune.get("mistake_every_s", 90.0))
	_next_mistake = every * _rng.randf_range(0.5, 1.5)


## A due mistake waits for a place where it makes sense, then plays out.
func _try_mistake(speed: float) -> void:
	var c: Array = line.corner_ahead(s, 90.0, 0.012)
	var kinds := ["lift"]
	if c[0] >= 0.0 and speed > 18.0:
		kinds = ["late_brake", "wide", "tail_out", "lift"]
		if style == "late_braker":
			kinds.append("late_brake")
		if style == "drifter":
			kinds.append("tail_out")
	var kind: String = kinds[_rng.randi() % kinds.size()]
	if kind == "tail_out" and not (c[0] >= 0.0 and c[0] < 10.0):
		return
	if (kind == "late_brake" or kind == "wide") and not (c[0] >= 0.0 and c[0] < 70.0):
		return
	last_mistake = kind
	mistakes += 1
	_mistake_dir = -c[1] if c[1] != 0.0 else 1.0
	_mistake_left = {"late_brake": 2.2, "wide": 1.6, "lift": 1.0, "tail_out": 0.6}[kind]
	_schedule_mistake()


# --- Rails ------------------------------------------------------------------------------

## Leaves physics: the car is frozen and moved along the line by _rail_step.
func enter_rails() -> void:
	if on_rails:
		return
	# Where the car really is now, not where the last step left the bookkeeping:
	# the rails carry on from this spot and blend onto the line (see _rail_step).
	if cut_index < 0:
		var prev := s
		s = track.nearest_s(car.global_position, s)
		lateral = track.lateral_at(car.global_position, s)
		progress += track.delta_s(prev, s)
	on_rails = true
	_rail_speed = maxf(float(car.get("speed")), 0.0)
	_controls(0.0, 0.0, 0.0, false, false)
	car.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	car.freeze = true
	car.set_physics_process(false)
	# A car on rails touches nothing: it is moved, not simulated.
	car.collision_layer = 0
	car.collision_mask = 0


## True while another car is within `gap` metres (leaving the rails then would
## put two bodies into each other).
func crowded(others: Array, gap: float = 5.0) -> bool:
	for o: Dictionary in others:
		if o["car"] != car and (o["car"] as Node3D).global_position.distance_to(car.global_position) < gap:
			return true
	return false


## True in a bend tight enough that switching to physics there could lurch.
func in_tight_bend() -> bool:
	return line.kappa[line.index(s)] > 0.02 or line.kappa[line.index(s + 10.0)] > 0.02


## Back to full physics at the speed and place the rails had reached.
func leave_rails() -> void:
	if not on_rails:
		return
	on_rails = false
	var xf := car.global_transform
	# car.place() starts the springs from zero compression, so a car placed at
	# its ride height gets a damper kick upwards. Placed by the static sag
	# higher, the springs just touch and it settles by 0.1 m instead of hopping.
	xf.origin.y += float(car.get("car_mass")) * 9.8 * 0.25 / float(car.get("spring_stiffness"))
	car.freeze = false
	car.set_physics_process(true)
	car.collision_layer = 0 if ghost_time > 0.0 else _saved_layer
	car.collision_mask = (_saved_mask & ~CAR_LAYER) if ghost_time > 0.0 else _saved_mask
	car.call("place", xf)
	car.linear_velocity = -xf.basis.z * _rail_speed
	# Already turning as the line turns here (yaw rate = speed × curvature).
	var j: int = line.index(s)
	car.angular_velocity = Vector3.UP * _rail_speed * line.kappa[j] * line.turn[j]
	_set_mode("drive")


func _rail_step(delta: float, others: Array) -> void:
	_ensure_profile()
	if not racing and _rail_speed < 0.05:
		# The start hold (and a stopped car after the flag): it stands exactly where it is.
		_rail_speed = 0.0
		car.set("speed", 0.0)
		car.set("forward_speed", 0.0)
		return
	if cut_index >= 0:
		_rail_cut_step(delta, others)
		return
	var top: float = car.get("top_speed")
	var want := _profile[line.index(s + 2.0)] if racing else 0.0
	# The same traffic rules as on physics: a following gap, a passing lane.
	var line_off: float = line.offset_at(s + 10.0)
	_timers(delta)
	var pk := planned_cut()
	if pk >= 0:
		var ahead: float = track.delta_s(s, float(shortcuts.get_cut(pk)["s0"]))
		if ahead < CUT_APPROACH:
			line_off = lerpf(line_off, 0.0, clampf((CUT_APPROACH - ahead) / 30.0, 0.0, 1.0))
		if ahead < 70.0:
			want = minf(shortcuts.speed_at(pk, 0.0, _drive_type()) * pace_now(), top)
	want = minf(want, _traffic(delta, _rail_speed, others, line_off, track.width_at(s) * 0.5))
	if pk >= 0:
		want = minf(want, _cut_entry_cap(pk, others))
	var v := _rail_speed
	if want > v:
		var r := clampf(v / top, 0.0, 1.0)
		v = minf(want, v + float(car.get("launch_acceleration")) * (1.0 - r * r) * delta)
	else:
		v = maxf(want, v - minf(float(car.get("brake_deceleration")) * 0.8, _brake_limit) * delta)
	v = minf(v, top)
	_rail_speed = v
	var j: int = line.index(s)
	var ds: float = v * delta * line.step / maxf(line.seg[j], 0.01)
	s = fposmod(s + ds, track.length)
	progress += ds
	var half: float = track.width_at(s) * 0.5 - 1.4
	var want_lat: float = line.offset_at(s) + _side_bias
	if pk >= 0:
		var ahead2: float = track.delta_s(s, float(shortcuts.get_cut(pk)["s0"]))
		if ahead2 < CUT_APPROACH:
			want_lat = lerpf(want_lat, 0.0, clampf((CUT_APPROACH - ahead2) / 30.0, 0.0, 1.0))
	if race_time < START_HOLD:
		# Off the grid every car keeps its lane, then eases onto the line, as _drive does.
		want_lat = lerpf(_grid_lateral, line.offset_at(s) + _side_bias, clampf(race_time / START_HOLD, 0.0, 1.0) ** 2)
	want_lat = clampf(want_lat, -half, half)
	# Onto the line over about a second (never faster than RAIL_BLEND_MAX m/s, so no step is a visible shift).
	var blend_rate := clampf(absf(want_lat - lateral) / RAIL_BLEND_S, 0.5, RAIL_BLEND_MAX)
	if racing:
		lateral = move_toward(lateral, want_lat, blend_rate * delta)
	# The road height on the line (point_at carries it): cheaper than a surface query.
	var p: Vector3 = track.point_off(s, lateral)
	p.y += float(car.call("ride_height"))
	var t: Vector3 = line.tangent[line.index(s)]
	car.global_transform = Transform3D(Basis.looking_at(t, Vector3.UP), p)
	car.set("speed", v)
	car.set("forward_speed", v)
	over_top_by_boost = false
	_cut_housekeeping()


# --- Shortcuts ------------------------------------------------------------------------

func in_cut() -> bool:
	return cut_index >= 0


func _drive_type() -> String:
	return str(car.get("drive_type")) if "drive_type" in car else "wheels"


## The cut it means to take on this lap and has not yet reached (within CUT_DECIDE of its entry), or -1.
func planned_cut() -> int:
	if shortcuts == null or cut_index >= 0:
		return -1
	var lap := laps_done()
	for k in shortcuts.count():
		if bool(_cut_plan.get(k, false)) and int(_cut_lap.get(k, -1)) == lap:
			var a: float = track.delta_s(s, float(shortcuts.get_cut(k)["s0"]))
			if a > -4.0 and a < CUT_DECIDE:
				return k
	return -1


## Once a lap, before each cut's entry, it decides whether to take it: the cut must allow its drive type and
## difficulty, then a seeded roll under the difficulty's take rate. Then, at the entry, it goes in.
func _cut_housekeeping() -> void:
	if shortcuts == null or not racing or cut_index >= 0:
		return
	var lap := laps_done()
	for k in shortcuts.count():
		var cut: Dictionary = shortcuts.get_cut(k)
		var a: float = track.delta_s(s, float(cut["s0"]))
		if a > 0.0 and a < CUT_DECIDE and int(_cut_lap.get(k, -1)) != lap:
			_cut_lap[k] = lap
			var ok: bool = shortcuts_on and shortcuts.allowed(k, _drive_type(), difficulty)
			var roll := _cut_rng.randf()
			var take: bool = ok and roll < float(shortcuts.take_rate(k, difficulty))
			_cut_plan[k] = take
			if ok:
				cut_log.append([str(cut["id"]), lap, take])
		if bool(_cut_plan.get(k, false)) and int(_cut_lap.get(k, -1)) == lap and a <= 0.5 and a > -8.0:
			_cut_plan[k] = false
			var pr: Array = shortcuts.project(k, car.global_position, -1.0)
			if float(pr[1]) < float(cut["half"]) + 2.0:
				cut_index = k
				cut_u = maxf(float(pr[0]), 0.0)
				_cut_lost = false
				cuts_taken[str(cut["id"])] = int(cuts_taken.get(str(cut["id"]), 0)) + 1
				cut_times.append([str(cut["id"]), race_time, -1.0])
			return


## Where it is in the cut it is in (physics): along its centre line, and the lap distance that stands for.
func _cut_locate() -> void:
	var pos := car.global_position
	var pr: Array = shortcuts.project(cut_index, pos, cut_u)
	var cut: Dictionary = shortcuts.get_cut(cut_index)
	if float(pr[1]) > float(cut["half"]) + 4.0:
		# Out of the shortcut: put back on the lap by the race rules (then it is simply on the road), or thrown out.
		var sn: float = track.nearest_s(pos, -1.0)
		var lat: float = track.lateral_at(pos, sn)
		if absf(lat) < track.width_at(sn) * 0.5 + 1.0:
			_cut_leave(false)
			return
		_cut_lost = true
	else:
		_cut_lost = false
	cut_u = float(pr[0])
	s = fposmod(shortcuts.lap_at(cut_index, cut_u), track.length)
	lateral = shortcuts.lateral_at(cut_index, pos, cut_u)
	if cut_u >= shortcuts.length_of(cut_index) - 1.5:
		_cut_leave(true)


func _cut_leave(finished: bool) -> void:
	var pos := car.global_position
	if finished:
		var cut: Dictionary = shortcuts.get_cut(cut_index)
		for i in range(cut_times.size() - 1, -1, -1):
			if cut_times[i][0] == cut["id"] and float(cut_times[i][2]) < 0.0:
				cut_times[i][2] = race_time
				break
		s = track.nearest_s(pos, fposmod(float(cut["s1"]), track.length))
	else:
		s = track.nearest_s(pos, -1.0)
	lateral = track.lateral_at(pos, s)
	cut_index = -1
	_cut_lost = false


## Driving inside a cut on physics: pure pursuit on its centre line at its speed profile times the driver's pace.
func _drive_cut(_delta: float, speed: float, others: Array) -> void:
	var k := cut_index
	var top: float = car.get("top_speed")
	var look := clampf(6.0 + speed * 0.45, 8.0, 30.0)
	var len: float = shortcuts.length_of(k)
	var target: Vector3
	if cut_u + look <= len:
		target = shortcuts.point_at(k, cut_u + look)
	else:
		# Past the end of the cut the lap's own line goes on from where the cut rejoins it.
		var s1 := float(shortcuts.get_cut(k)["s1"])
		target = track.point_off(s1 + (cut_u + look - len), 0.0)
	var steer := _pursuit(target, speed)
	var want := minf(shortcuts.speed_at(k, cut_u + speed * 0.12 + 1.0, _drive_type()) * pace_now(), top)
	want = minf(want, _cut_follow_cap(k, speed, others))
	var throttle := 0.0
	var brake := 0.0
	if speed > want + 1.0:
		brake = clampf((speed - want) / 4.0, 0.25, 1.0)
	else:
		throttle = clampf(0.35 + (want - speed) * 0.6, 0.0, 1.0)
	_controls(throttle, brake, steer, false, false)


## Never ram: the following gap (as on the road) behind a car ahead on the same cut.
func _cut_follow_cap(k: int, speed: float, others: Array) -> float:
	var cap := INF
	for o: Dictionary in others:
		if o["car"] == car or int(o.get("cut", -1)) != k:
			continue
		var du: float = float(o.get("cut_u", 0.0)) - cut_u
		if du > 0.0 and du < 60.0 and absf(float(o["lateral"]) - lateral) < LANE_HALF:
			var gap := du - FOLLOW_GAP - speed * FOLLOW_TIME
			var ov: float = o["speed"]
			cap = minf(cap, maxf(ov + (sqrt(2.0 * FOLLOW_BRAKE * gap) if gap > 0.0 else gap * 0.8), 0.0))
	return cap


## Two cars never go into a cut side by side: the later one lifts and keeps CUT_GAP behind the other
## (a car that is already in and under CUT_FRESH m along, or one meaning to go in alongside).
func _cut_entry_cap(k: int, others: Array) -> float:
	var cap := INF
	for o: Dictionary in others:
		if o["car"] == car:
			continue
		var ds: float = track.delta_s(s, o["s"])
		var fresh: bool = int(o.get("cut", -1)) == k and float(o.get("cut_u", 0.0)) < CUT_FRESH
		var alongside: bool = int(o.get("plan", -1)) == k and absf(ds) < CUT_GAP
		if not (fresh or alongside):
			continue
		var later := ds > 3.0
		if absf(ds) <= 3.0:
			var their_progress: float = float(o.get("progress", 0.0))
			later = progress < their_progress - 0.01 or (absf(progress - their_progress) <= 0.01 and id > str(o.get("id", "")))
		if not later:
			continue
		var gap := ds - CUT_GAP
		var ov: float = o["speed"]
		cap = minf(cap, maxf(ov + (sqrt(2.0 * FOLLOW_BRAKE * gap) if gap > 0.0 else gap * 0.8), 0.0))
	return cap


## The put back inside a cut: its own nearest point behind, at 60% of the speed planned there, ghosted as on the road.
func _respawn_in_cut(reason: String) -> void:
	var k := cut_index
	respawn_log.append("%.1f s %s in %s at %.0f m, %.1f m/s" % [race_time, reason, str(shortcuts.get_cut(k)["id"]), cut_u, float(car.get("speed"))])
	_since_respawn = 0.0
	var r: Array = shortcuts.respawn_for(k, cut_u)
	var p: Vector3 = r[0]
	p.y += float(car.call("ride_height")) + 0.05
	var dir: Vector3 = r[1]
	car.call("place", Transform3D(Basis.looking_at(dir, Vector3.UP), p))
	car.linear_velocity = dir * shortcuts.speed_at(k, float(r[2]), _drive_type()) * RESPAWN_SPEED_SHARE
	var old_s := s
	cut_u = float(r[2])
	s = fposmod(shortcuts.lap_at(k, cut_u), track.length)
	progress += track.delta_s(old_s, s)
	lateral = 0.0
	respawns += 1
	_anchor = progress
	stall_time = 0.0
	_cut_lost = false
	_set_mode("drive")
	_wrong_time = 0.0
	_flip_time = 0.0
	ghost_time = GHOST_TIME
	car.collision_layer = 0
	car.collision_mask = _saved_mask & ~CAR_LAYER
	Events.bus().respawned.emit(id)


## On rails inside a cut: along its centre line at its speed profile times the pace.
func _rail_cut_step(delta: float, others: Array) -> void:
	var k := cut_index
	var top: float = car.get("top_speed")
	var want := minf(shortcuts.speed_at(k, cut_u + 2.0, _drive_type()) * pace_now(), top) if racing else 0.0
	_timers(delta)
	want = minf(want, _cut_follow_cap(k, _rail_speed, others))
	var v := _rail_speed
	if want > v:
		var r := clampf(v / top, 0.0, 1.0)
		v = minf(want, v + float(car.get("launch_acceleration")) * (1.0 - r * r) * delta)
	else:
		v = maxf(want, v - minf(float(car.get("brake_deceleration")) * 0.8, _brake_limit) * delta)
	v = minf(v, top)
	_rail_speed = v
	var old_s := s
	cut_u += v * delta
	var len: float = shortcuts.length_of(k)
	var done := cut_u >= len
	if done:
		cut_u = len
	var p: Vector3 = shortcuts.point_at(k, cut_u)
	p.y += float(car.call("ride_height"))
	var t: Vector3 = shortcuts.tangent_at(k, cut_u)
	car.global_transform = Transform3D(Basis.looking_at(t, Vector3.UP), p)
	car.set("speed", v)
	car.set("forward_speed", v)
	over_top_by_boost = false
	lateral = 0.0
	if done:
		var cut: Dictionary = shortcuts.get_cut(k)
		for i in range(cut_times.size() - 1, -1, -1):
			if cut_times[i][0] == cut["id"] and float(cut_times[i][2]) < 0.0:
				cut_times[i][2] = race_time
				break
		cut_index = -1
		s = fposmod(float(cut["s1"]), track.length)
	else:
		s = fposmod(shortcuts.lap_at(k, cut_u), track.length)
	progress += track.delta_s(old_s, s)
