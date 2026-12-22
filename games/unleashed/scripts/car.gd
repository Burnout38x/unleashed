extends RigidBody3D
## Arcade car: a rigid body held up by four ray cast suspensions (no wheel
## colliders). Each wheel pushes with a spring and damper, grips sideways up to
## a friction limit and drives all four wheels. Tuned fast, grippy and forgiving:
## speed sensitive steering, automatic counter steer, downforce, a low centre of
## mass, levelling in the air and self righting. A hover car is this same script
## with drive_type "hover": its four rays become pads (hover/hover_pads.gd).
##
## Drift: holding the handbrake, or steering hard while lifting off at speed,
## drops rear grip so the tail slides.
##
## Charge (charge/charge.gd, DESIGN.md section 4): three cells filled by
## drifting through bends, clean drift exits, slipstream, near misses and
## takedowns. Boost spends a cell per seconds_per_cell (never while drifting)
## for a shove and a higher top speed. With all three cells full, Boost and
## Drift pressed together (or the Unleash action) Unleash the car: four
## seconds, faster still, any contact with a car is a takedown, the meter drains.
##
## Forward is -Z. Units: metres, seconds, kilograms, degrees where named.
##
## ============================== HOOKS ===================================
## Stable names other slices code against (DESIGN.md sections 4, 4B, 4C, 5B, 9).
## Names marked (S2) were left open by the design and chosen here. Never rename.
##
## INPUT: one structure per car per physics tick (charge/car_input.gd)
##   apply_input(input: Dictionary) -> void
##       keys throttle, brake (0..1), steer (-1 right..+1 left), handbrake, boost
##       (held), unleash, skill, gadget (a press this tick; latched until used).
##       Missing keys read as released. The same call for keyboard, touch,
##       gamepad, computer drivers, replays and the network.
##   current_input() -> Dictionary                 (S2) what the car follows now
##   input_enabled: bool   true: the child DeviceInput (charge/device_input.gd)
##       reads this player's actions and calls apply_input before each step;
##       false: driven by code (apply_input, or the fields below directly).
##   device_input() -> Node                        (S2) that reader; set its
##       `actions` dictionary to give a split screen player their own actions.
##   Fields (the structure, as the car holds it): throttle, brake, steer,
##   handbrake, boosting, unleash_pressed, skill_pressed, gadget_pressed.
##   The physics step never reads the global Input, the wall clock or the
##   global random generator, and nothing here assumes one human car.
##
## CHARGE (section 4, 4B)
##   charge (0..3, read only), unleashed, drifting, slide_angle, speed
##   add_charge(cells: float, source: String = "") -> float   cells really added
##   spend_charge(cells: float) -> bool   false (nothing paid) without enough
##       Charge or during Unleash
##   rules: Dictionary   this car's Charge numbers, read every step; keys and
##       defaults in charge/charge.gd DEFAULT_RULES (clean_exit_bonus,
##       slipstream_length, slipstream_half_width, slipstream_fill,
##       slipstream_delay, slipstream_top_mult, boost_draft_fill_mult,
##       seconds_per_cell, boost_top_mult, unleash_time, unleash_top_mult,
##       unleash_refund, unleash_refund_per_takedown, unleash_refund_max,
##       near_miss_*, drift_*, takedown_bonus, brake_mult, steer_mult,
##       top_speed_mult). Change values; never remove keys.
##   is_boosting() -> bool, unleash_time_left() -> float, cancel_unleash()
##
## SKILLS (section 4B; the skills slice owns the logic)
##   level: int (0 Common .. 4 Odyssey), skills: Array (skill ids)
##   skill_pressed: bool   set by apply_input; the skill runner reads and
##       clears it. The car clears it itself during Unleash (skills locked).
##   skills_locked() -> bool                       (S2) true during Unleash
##   skill_state: Dictionary                       (S2) cooldowns and active
##       effects the skill runner keeps here, plain values, saved by snapshot()
##
## CONTACT (section 4)
##   contact_mass_mult: float (1.0)   counts as this many times its mass in
##       shoves between cars (x3 more while Unleashed)
##   wreck_threshold: float (18.0)    m/s of velocity change within 40 degrees
##       of the nose that wrecks the car (judged only with impact_wrecks on)
##   impact_wrecks: bool (false)      (S2) the car itself sends wreck on such a
##       hit; off until the race slice wants the car to judge its own wrecks
##   ghost_until: float   on the car's own clock (`clock`, physics seconds):
##       until then it does not collide with cars (walls stay solid);
##       ghosted (read only) is true meanwhile; ghost_for(seconds)    (S2)
##   damage_stage: int                             (S2) kept for the damage slice
##   Bus contact(a, b, strength, point): each car reports the hits it feels;
##       a = this car, b = the other car's id or "wall"; strength = its own
##       velocity change along the contact normal (m/s), at most once per
##       other every 0.25 s, from 2 m/s up. Ground contacts are not reported.
##   Signals impacted(strength), landed(strength), boost_started,
##       wrecked(cause: String, strength: float)   (S2) "water" or "impact";
##       the bus wreck(car, point, strength) is sent with it.
##
## HOVER AND SURFACES (section 4C; the hover slice owns hover/)
##   drive_type: "wheels" | "hover";  offroad: bool (Ridge's surface row; also
##       on when offroad_grip > 0, the roster's key)
##   Export group "Hover": hover_height, pad_reach, hover_grip_scale, shove_scale
##   pads: Object   with drive_type "hover", res://games/unleashed/hover/hover_pads.gd
##       made in _ready before the body boxes; the car then calls on it:
##       attach(car); hull_lift() -> float (body boxes raised by it);
##       suspension_step(car, delta, drive_accel, downforce) -> int  (in place of
##       the wheel loops: applies every pad force, returns pads on the ground);
##       surface (String, read after the step); reset() from place();
##       shove(state, velocity_before) from _integrate_forces; rest_gap().
##       Missing file or method: the wheel behaviour with the hover numbers.
##   Surfaces: res://games/unleashed/hover/surfaces.gd surface_of(collider),
##       numbers(surface, drive_type, offroad) -> {grip, drag, wreck}, wrecks();
##       grip multiplies each wheel's lateral grip, drag (m/s²) slows the car;
##       a wheeled car on "water" is wrecked. Missing script: all road.
##   surface: String  under most rays (the last one touched while airborne)
##   ride_height(), rest_clearance()
##   is_ground_normal(normal, body_up) -> bool  (S2, static) a ray hit is ground
##       only within MAX_GROUND_SLOPE (50 degrees) of the body's and the world's
##       up; the wheels use it, and the pads should, so no car rides up a wall.
##
## LOOK (cars/car_look.gd draws every racer)
##   look_id ("blade": the roster id drawn; car_id stays the bus id), look_role
##   ("camera" | "near" | "far"), look_tier ("" = settings tier); set_look_role(role).
##   The body node is "Body"; wheels spin with forward speed. Hover cars and a
##   look that cannot load fall back to models/car.glb.
##   Read-only state for sound and effects: speed, top_speed, throttle,
##   slide_ratio (0..1, slip angle over drift_angle_full), airborne, drive_type.
##
## ENGINE SOUND STATE (read only; never feeds back into handling)
##   rev_ratio: float  0 idle to 1 the limiter, from a small automatic gearbox:
##       forward speed through gear_count gears (gear_tops: the top of each
##       gear as a share of top_speed; empty = the default spread), free revs
##       with throttle at a standstill, wheel spin (airborne or sliding) pulling
##       the revs up to the throttle, a short dip on each upshift and a blip on
##       each downshift; smoothed exactly in time (frame rate independent).
##       Hover cars spool with speed and throttle instead.
##   gear: int         1 to gear_count for wheeled cars, 0 for hover cars.
##   wall_touching: bool  the body touched a wall (not the ground) in the last
##       physics step, whatever the strength (a slide along a barrier).
##   surface_sound: String  the ground for sound: "tarmac", "gravel" or "wet".
##   gear_step(state, delta, ratio, throttle, spin, air, hover, tops) (static):
##       the same model for a body that is not a car.gd car (rail stand ins).
##
## STATS, SAVE AND RESTORE (sections 4A, 5B)
##   apply_stats(stats: Dictionary)   (S2) export names as keys (cars/<id>.json
##       or roster car_stats()); level may be a name ("epic"); a hover car gets
##       the hover defaults for keys it does not give. Call before add_child.
##   snapshot() -> Dictionary        whole car state as plain JSON-safe values
##   restore(state: Dictionary)      puts it back (into this or a fresh car)
##   place(pose: Transform3D)        standing still at a pose
## ========================================================================

signal impacted(strength: float)
signal landed(strength: float)
signal boost_started
signal wrecked(cause: String, strength: float)

const InputSetup := preload("res://games/unleashed/scripts/input_setup.gd")
const Charge := preload("res://games/unleashed/charge/charge.gd")
const Traffic := preload("res://games/unleashed/charge/traffic.gd")
const ChargeInput := preload("res://games/unleashed/charge/charge_input.gd")
const CarInput := preload("res://games/unleashed/charge/car_input.gd")
const DeviceInput := preload("res://games/unleashed/charge/device_input.gd")
const Events := preload("res://games/unleashed/core/events.gd")
## Fallback body only (headless tests, a hover car until its model exists): the look loader draws every car.
const CAR_MODEL := "res://games/unleashed/models/car.glb"
const CarLook := preload("res://games/unleashed/cars/car_look.gd")
## Roster cars drawn by a generated look (art_src/cars/generated): roster id ->
## look id and the tiers it is used at; any other tier, or a look whose files
## are missing, keeps the roster's own look.
const LOOK_MAP := "res://games/unleashed/cars/look_map.json"
const Store := preload("res://games/unleashed/scripts/settings_store.gd")
## The hover slice's files, loaded when present (never preloaded, so the car runs without them).
const HOVER_PADS_PATH := "res://games/unleashed/hover/hover_pads.gd"
const SURFACES_PATH := "res://games/unleashed/hover/surfaces.gd"
const WORLD_LAYER := 1
const CAR_LAYER := 2
const GRAVITY := 9.8
const LEVELS: PackedStringArray = ["common", "rare", "epic", "legendary", "odyssey"]
## Hover numbers for keys a hover car's stats leave out when hover/ is missing (Skiff, DESIGN.md 4C).
const HOVER_FALLBACK := {
	"suspension_rest_length": 0.70, "wheel_radius": 0.0, "spring_stiffness": 15000.0, "spring_damping": 2400.0,
	"tyre_grip": 1.15, "grip_stiffness": 0.40, "drift_entry_speed": 9.0, "drift_tyre_grip": 0.28,
	"drift_drag": 5.5, "drift_angle_full": 48.0, "drift_yaw_response": 11.0, "brake_deceleration": 15.0,
	"downforce_at_top_speed": 0.25, "air_gravity": 1.1, "car_mass": 950.0,
	"hover_height": 0.70, "pad_reach": 0.60, "hover_grip_scale": 1.0, "shove_scale": 1.15,
}
## Contacts: reported from this velocity change (m/s), at most once per other car (or wall) this often (s).
const CONTACT_MIN := 2.0
const CONTACT_REPEAT := 0.25
## A wall contact whose normal is steeper than this (|y|) is the ground, not a wall.
const GROUND_NORMAL_Y := 0.7
## A suspension ray only rides on ground at most this steep against the body's up
## (degrees): a wall face found by a ray is not ground, so a car cannot climb a wall on it.
const MAX_GROUND_SLOPE := 50.0
## Impact wrecks count within this angle of the nose (degrees).
const WRECK_NOSE_ANGLE := 40.0
## Gearbox (sound only). The top of each of five gears as a share of top speed.
const GEAR_TOPS_5: Array[float] = [0.2, 0.38, 0.56, 0.76, 1.0]
## Change up at this share of a gear's top; change down when the lower gear
## would turn at this share of its own top.
const GEAR_UP_AT := 0.97
const GEAR_DOWN_AT := 0.7
## Least time between two changes, the dip after an upshift and its depth,
## the blip on a downshift and its height (s, revs).
const GEAR_SHIFT_GAP := 0.3
const GEAR_DIP_TIME := 0.14
const GEAR_DIP := 0.12
const GEAR_BLIP_TIME := 0.16
const GEAR_BLIP := 0.1
## Revs a full throttle gives with the clutch slipping at a standstill, and under wheel spin.
const GEAR_FREE_REV := 0.55
const GEAR_SPIN_REV := 0.9
## Time constants of the revs rising and falling (s): exact in time.
const GEAR_TAU_UP := 0.07
const GEAR_TAU_DOWN := 0.05

@export_group("Engine and brakes")
## Top speed on the flat without boost (m/s). 60 m/s is 216 km/h.
@export var top_speed := 60.0
## Acceleration from standstill at full throttle (m/s²); fades to zero at top speed.
@export var launch_acceleration := 12.0
## Top speed in reverse (m/s).
@export var reverse_top_speed := 14.0
## Acceleration in reverse (m/s²).
@export var reverse_acceleration := 8.0
## Deceleration at full brake (m/s²).
@export var brake_deceleration := 18.0
## Slowing when no pedal is pressed (m/s²).
@export var coast_deceleration := 2.0

@export_group("Steering")
## Front wheel angle at full lock when slow (degrees).
@export var steer_angle_slow := 32.0
## Front wheel angle at full lock at top speed (degrees).
@export var steer_angle_fast := 6.5
## Speed at which the lock has fallen to the fast angle (m/s).
@export var steer_fade_speed := 50.0
## How quickly the wheel follows the stick (full lock per second).
@export var steer_speed := 5.0
## How quickly the wheel returns to centre when let go (full lock per second).
@export var steer_return_speed := 8.0
## Automatic counter steer: fraction of the slide angle steered into it.
@export var counter_steer_assist := 0.6
## Most automatic counter steer added (degrees).
@export var counter_steer_limit := 22.0

@export_group("Grip")
## Sideways friction limit of a tyre, as a multiple of the load on it (1.0 = 1 g).
@export var tyre_grip := 1.5
## How much of the sideways slip each wheel removes per step (0 to 1).
@export var grip_stiffness := 0.55
## Extra downward force at top speed, as a fraction of the car's weight.
@export var downforce_at_top_speed := 0.5

@export_group("Suspension")
## Spring length at rest, measured from the wheel mount (m).
@export var suspension_rest_length := 0.45
## Spring stiffness per wheel (N/m).
@export var spring_stiffness := 26000.0
## Damper per wheel (N per m/s).
@export var spring_damping := 3200.0
@export var wheel_radius := 0.36
## Half the distance between left and right wheels (m).
@export var half_track_width := 0.82
## Distance from the centre to the front and rear axles (m).
@export var half_wheelbase := 1.35
## The body's collision box (m); a look's "physics" table may set it and the mounts.
@export var body_box := Vector3(1.9, 0.55, 4.2)
## Resists body roll: force per metre of difference between left and right springs.
@export var anti_roll_stiffness := 14000.0

@export_group("Drift")
## Rear grip while the handbrake is held outside a drift (fraction of normal).
@export var handbrake_rear_grip := 0.35
## Tyre grip left on every wheel while drifting: the drift is steered by the assist below.
@export var drift_tyre_grip := 0.2
## Lowest speed at which the handbrake starts a drift (m/s).
@export var drift_entry_speed := 12.0
## Steering this hard while lifting off (no throttle, no brake) starts a drift (0 to 1).
@export var lift_off_steer := 0.85
## Lowest speed for a lift off drift (m/s).
@export var drift_min_speed := 14.0
## Slide angle held with a little steering into the turn, and with full steering (degrees).
@export var drift_angle_light := 18.0
@export var drift_angle_full := 42.0
## How quickly the slide angle follows the stick (per second).
@export var drift_angle_response := 4.0
## How firmly the body's turning follows what the slide needs (per second).
@export var drift_yaw_response := 9.0
## How fast the path curves while sliding at 30 degrees (rad/s); more angle curves more.
@export var drift_carve_rate := 0.85
## Most sideways acceleration the carve may use (g).
@export var drift_max_lateral_g := 2.0
## Slowing from sliding fully sideways (m/s²); scales with the slide angle.
@export var drift_drag := 9.0
## Share of the drive that pushes along the slide rather than the nose (0 to 1).
@export var drift_speed_keep := 0.8
## The drift ends below this slide angle (degrees) once the handbrake and steering let go,
## or below this speed (m/s).
@export var drift_exit_angle := 7.0
@export var drift_exit_speed := 8.0
## Seconds for full grip to come back after the drift ends.
@export var drift_recovery_time := 0.35
## Slowing from the handbrake itself (m/s²).
@export var handbrake_deceleration := 3.0

@export_group("Boost and Unleash")
## Extra acceleration while boosting or Unleashed (m/s²).
@export var boost_acceleration := 11.0
## Top speed while boosting, as a multiple of top_speed (1.2 = 72 m/s for Blade).
## The same number as rules["boost_top_mult"]: reads the rule, setting it sets the rule.
@export var boost_top_factor := 1.2:
	get:
		return _charge.rule("boost_top_mult") if _charge != null else boost_top_factor
	set(value):
		boost_top_factor = value
		if _charge != null:
			_charge.rules["boost_top_mult"] = value
## Top speed while Unleashed, as a multiple of top_speed (1.3 = 78 m/s for Blade).
## The same number as rules["unleash_top_mult"].
@export var unleash_top_factor := 1.3:
	get:
		return _charge.rule("unleash_top_mult") if _charge != null else unleash_top_factor
	set(value):
		unleash_top_factor = value
		if _charge != null:
			_charge.rules["unleash_top_mult"] = value
## Instant shove when a boost or an Unleash starts (m/s).
@export var boost_kick := 3.0

@export_group("Stability")
## Pulls the body upright while it touches the ground (rad/s² per rad of tilt).
@export var upright_strength := 6.0
## Levels the car in the air so it lands on its wheels (rad/s² per rad of tilt).
@export var air_level_strength := 5.0
## Gravity multiplier while airborne, so jumps do not float.
@export var air_gravity := 1.4
## Seconds upside down or on its side, nearly stopped, before the car rights itself.
@export var self_right_delay := 1.2
## Car body mass (kg).
@export var car_mass := 1200.0

@export_group("Level, skills and contact")
## 0 Common, 1 Rare, 2 Epic, 3 Legendary, 4 Odyssey.
@export var level := 0
## Skill ids (skills/skills.json), at most two.
@export var skills: Array = []
## Counts as this many times its mass in shoves between cars (Bulwark 1.6).
@export var contact_mass_mult := 1.0
## Velocity change (m/s) within 40 degrees of the nose that wrecks the car.
@export var wreck_threshold := 18.0
## The car sends wreck itself on a hit over wreck_threshold (water always wrecks a wheeled car).
@export var impact_wrecks := false

@export_group("Hover")
## "wheels" or "hover". Set before the car enters the tree.
@export var drive_type := "wheels"
## Uses the off-road surface row (Ridge).
@export var offroad := false
## The roster's name for the off-road row: above 0 means offroad.
@export var offroad_grip := 0.0
## Pad spring free length below the mount (m).
@export var hover_height := 0.70
## Pad depth: the pad face sits this far below the mount (m).
@export var pad_reach := 0.60
## Extra multiplier on lateral grip for hover cars (tyre_grip is already the hover value).
@export var hover_grip_scale := 1.0
## Contact shove received by a hover car, as a multiple of what the physics gives.
@export var shove_scale := 1.15

@export_group("Look")
## The roster id of the car drawn (cars/car_look.gd; "blade" by default). Not the bus id.
@export var look_id := "blade"
## "camera" (the car a camera follows), "near" or "far" (other cars); see set_look_role().
@export var look_role := "camera"
## Graphics tier for the look ("" = the settings tier, else "high").
@export var look_tier := ""

@export_group("Gearbox (sound only)")
## Gears of a wheeled car (roster data may set it; hover cars have none).
@export var gear_count := 5
## Top of each gear as a share of top_speed, low to high; empty = the default spread.
@export var gear_tops: Array = []

@export_group("")
## The id this car uses on the event bus: "p1" to "p4" for humans ("player" is
## another name for "p1"), or a driver id.
@export var car_id := "player"

## True: this car's DeviceInput child feeds it from the devices. False: driven by code.
var input_enabled := true
## Values the car is following this step (0 to 1, steer -1 right to +1 left).
var throttle := 0.0
var brake := 0.0
var steer := 0.0
## The Drift button.
var handbrake := false
## Boost wanted (held). It burns only with Charge, never while drifting.
var boosting := false
## Set true to Unleash (code drivers set it once; the car clears it). Works only with 3 full cells.
var unleash_pressed := false
## The Skill button was pressed: the skill runner reads and clears it. Cleared by the car during Unleash.
var skill_pressed := false
## The gadget button was pressed: the gadget slot reads and clears it.
var gadget_pressed := false
## Charge in cells, 0 to 3. Read only for other slices; tests and gadgets may set it
## (no events), and add Charge with add_charge().
var charge: float:
	get:
		return _charge.cells
	set(value):
		_charge.set_cells(value)
## True for the four seconds of an Unleash.
var unleashed: bool:
	get:
		return _charge.unleashed
## This car's Charge rules (charge.gd DEFAULT_RULES), read every step. Assigning
## a dictionary copies its values into the car's own.
var rules: Dictionary:
	get:
		return _charge.rules
	set(value):
		for k in value:
			_charge.rules[k] = value[k]
## The prototype's 0 to 1 boost meter, kept so older callers (the prototype HUD)
## still work: it reads and writes Charge as a fraction of the full meter.
var boost: float:
	get:
		return _charge.cells / Charge.CELLS
	set(value):
		_charge.set_cells(value * Charge.CELLS)
## True while in another car's slipstream.
var slipstreaming: bool:
	get:
		return _traffic.slipstreaming
## Seconds on the car's clock until which it does not collide with cars.
var ghost_until := -1.0
var ghosted: bool:
	get:
		return clock < ghost_until
## Cooldowns and active effects kept by the skill runner (plain values; saved by snapshot()).
var skill_state := {}
## Damage stage, kept for the damage slice (saved by snapshot()).
var damage_stage := 0
## Name of the surface under the car ("road", "kerb", "gravel", "grass", "water").
var surface := "road"
## The hover pads (null on a wheeled car or without hover/hover_pads.gd).
var pads: Object = null
## Clock time of the last wreck the car sent (-1 never).
var wrecked_at := -1.0
## Half the body's size, for other cars' near miss and contact checks (m).
var half_width := 0.95
var half_length := 2.1
## True while in a drift (started by the handbrake or a lift off, held by the drift assist).
var drifting := false
## Signed slide angle: from the nose to the direction of travel (degrees, + = left).
var slide_angle := 0.0
## Forward speed (m/s, negative in reverse) and total ground speed.
var forward_speed := 0.0
var speed := 0.0
var wheels_on_ground := 0
var airborne_time := 0.0
## Read-only state other slices read from outside (sound, effects, HUD):
## speed, top_speed, throttle (0 to 1), drive_type above; these three here.
## Slide as 0 to 1: the slip angle over the full drift angle.
var slide_ratio: float:
	get:
		return clampf(absf(slide_angle) / maxf(drift_angle_full, 1.0), 0.0, 1.0)
## True with no wheel or pad on the ground.
var airborne: bool:
	get:
		return wheels_on_ground == 0
## Engine revs (0 idle to 1 the limiter) and the gear engaged (0 on a hover
## car): sound state from the gearbox model, read only (see the header).
var rev_ratio: float:
	get:
		return float(_gearbox["rev"])
var gear: int:
	get:
		return int(_gearbox["gear"])
## The body touched a wall in the last physics step (read only; sound).
var wall_touching := false
## The ground under the car for sound: "tarmac", "gravel" (gravel, grass, dirt, sand) or "wet" (water).
var surface_sound: String:
	get:
		if surface in ["gravel", "grass", "dirt", "sand", "offroad"]:
			return "gravel"
		if surface in ["water", "wet"]:
			return "wet"
		return "tarmac"
## Seconds of the car's own clock (physics steps only).
var clock := 0.0
## Front wheel angle this step (degrees, + = left), and rear grip (fraction).
var steer_angle := 0.0
var rear_grip := 1.0

var _wheel_mounts: Array[Vector3] = []
var _wheel_compression: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _wheel_contact: Array[bool] = [false, false, false, false]
var _wheel_normal: Array[Vector3] = [Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP]
var _wheel_surface: Array[String] = ["road", "road", "road", "road"]
var _steer_smoothed := 0.0
var _drift_dir := 0.0
var _travel_heading := 0.0
var _travel_turn_rate := 0.0
var _upside_down_time := 0.0
var _pending_impact := 0.0
var _last_vertical_speed := 0.0
var _model: Node3D
var _has_look := false
## The look drawn (look_id, or its generated look from LOOK_MAP), the wheels'
## roll angle (rad) and the lamp states last sent to the look.
var _drawn_look := ""
var _wheel_roll := 0.0
var _wheel_rest: Array = []
var _lamp_state := {}
var _charge := Charge.new()
var _traffic := Traffic.new()
var _touching: Array = []
var _boost_active := false
var _prev_body_velocity := Vector3.ZERO
var _device: Node = null
## Contacts felt in the last step: other id -> [strength, point, normal_is_nose].
var _contacts := {}
var _contact_last := {}
var _impact_wreck := [0.0, Vector3.ZERO]
var _ghost_applied := false
var _ghost_layers := [CAR_LAYER, WORLD_LAYER | CAR_LAYER]
## The gearbox model's state (gear_step): gear, rev, shift dip, blip, shift wait.
var _gearbox := new_gearbox()

static var _surfaces_script: Script = null
static var _surfaces_looked := false


func _enter_tree() -> void:
	ChargeInput.acquire()
	add_to_group(Traffic.OTHER_CARS)


func _exit_tree() -> void:
	ChargeInput.release()


func _ready() -> void:
	_charge.car_id = car_id
	mass = car_mass
	collision_layer = CAR_LAYER
	collision_mask = WORLD_LAYER | CAR_LAYER
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 6
	can_sleep = false
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp = 0.8
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, -0.45, 0.05)
	var material := PhysicsMaterial.new()
	material.friction = 0.25
	material.bounce = 0.05
	physics_material_override = material
	_apply_look_physics()
	_wheel_mounts = [
		Vector3(-half_track_width, 0.0, -half_wheelbase), Vector3(half_track_width, 0.0, -half_wheelbase),
		Vector3(-half_track_width, 0.0, half_wheelbase), Vector3(half_track_width, 0.0, half_wheelbase),
	]
	if drive_type == "hover" and ResourceLoader.exists(HOVER_PADS_PATH):
		var script := load(HOVER_PADS_PATH) as Script
		if script != null:
			pads = script.new()
			if pads.has_method("attach"):
				pads.call("attach", self)
	_build_shapes()
	_build_model()
	_device = DeviceInput.new()
	_device.name = "DeviceInput"
	add_child(_device)


## The reader that feeds this car from the devices while input_enabled is true.
func device_input() -> Node:
	return _device


## Height of the body origin above the ground when the car sits at rest.
func ride_height() -> float:
	var sag := car_mass * GRAVITY * 0.25 / spring_stiffness
	return suspension_rest_length + wheel_radius - sag


func _build_shapes() -> void:
	var ground_y := -ride_height()
	var body := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = body_box
	body.shape = box
	body.position = Vector3(0.0, ground_y + 0.62, 0.0)
	add_child(body)
	var cabin := CollisionShape3D.new()
	var cabin_box := BoxShape3D.new()
	cabin_box.size = Vector3(1.4, 0.5, 2.0)
	cabin.shape = cabin_box
	cabin.position = Vector3(0.0, ground_y + 1.12, 0.25)
	add_child(cabin)
	if pads != null and pads.has_method("hull_lift"):
		var lift := float(pads.call("hull_lift"))
		body.position.y += lift
		cabin.position.y += lift


## The pad face height (hover) or ride height (wheels) the car is built for (m).
func rest_clearance() -> float:
	if pads != null and pads.has_method("rest_gap"):
		return float(pads.call("rest_gap"))
	return ride_height()


## The body: drawn by the shared look loader (cars/car_look.gd), which gives
## it in car space (nose -Z, ground at y = 0, 4.2 m long). A hover car keeps
## the plain model (hover/hover_feel.gd hides it behind its stand-in hull until
## a hover model exists), and so does a car whose look cannot load.
func _build_model() -> void:
	# A hover car draws its own model once its look file says it is a hover look
	# (cars/<id>.json drive_type); hover cars with no model yet keep the stand-in.
	if pads == null or str(CarLook.look_data(look_id).get("drive_type", "wheels")) == "hover":
		var tier := look_tier
		if tier.is_empty():
			tier = Store.shared_tier()
		_drawn_look = drawn_look(look_id, tier)
		var look := CarLook.make(_drawn_look, look_role, tier)
		if look != null and look.get_node_or_null(CarLook.MODEL_NAME) != null:
			look.name = "Body"
			add_child(look)
			look.position = Vector3(0.0, -ride_height(), 0.0)
			_model = look
			_has_look = true
			preload("res://games/unleashed/driver/driver.gd").attach(self, look, _drawn_look)
			return
		if look != null:
			look.free()
	_build_fallback_model()


## The look a roster id is drawn with at a tier: its generated look (LOOK_MAP)
## when that tier uses it and its files are there, else the roster id itself.
static func drawn_look(roster_id: String, tier: String = "high") -> String:
	if not FileAccess.file_exists(LOOK_MAP):
		return roster_id
	var map: Variant = JSON.parse_string(FileAccess.get_file_as_string(LOOK_MAP))
	if not (map is Dictionary) or not ((map as Dictionary).get("looks", {}) as Dictionary).has(roster_id):
		return roster_id
	var row: Dictionary = map["looks"][roster_id]
	var gen := str(row.get("look", ""))
	if gen.is_empty() or not (tier in (row.get("tiers", []) as Array)):
		return roster_id
	if not FileAccess.file_exists(CarLook.LOOK_DIR + gen + ".json"):
		return roster_id
	var data := CarLook.look_data(gen)
	for p: Variant in data.get("lods", []):
		if not ResourceLoader.exists(str(p)):
			return roster_id
	return gen


## A look's "physics" table (wheel mounts and body box matched to its model),
## read before the mounts are made. Looks without one keep the defaults.
func _apply_look_physics() -> void:
	if drive_type == "hover":
		return
	var tier := look_tier if not look_tier.is_empty() else Store.shared_tier()
	var lid := drawn_look(look_id, tier)
	if not FileAccess.file_exists(CarLook.LOOK_DIR + lid + ".json"):
		return
	var phys: Dictionary = CarLook.look_data(lid).get("physics", {})
	if phys.is_empty():
		return
	half_track_width = float(phys.get("half_track_width", half_track_width))
	half_wheelbase = float(phys.get("half_wheelbase", half_wheelbase))
	var b: Array = phys.get("body_box", [])
	if b.size() == 3:
		body_box = Vector3(float(b[0]), float(b[1]), float(b[2]))


## The look's wheels roll with the car and the fronts turn with the steering.
func _update_look_wheels(delta: float) -> void:
	var wheels := CarLook.wheel_nodes(_model)
	if wheels.size() != 4:
		return
	if _wheel_rest.size() != 4:
		_wheel_rest = []
		for w: Node3D in wheels:
			_wheel_rest.append(w.basis)
	if wheels_on_ground > 0:
		_wheel_roll = fmod(_wheel_roll + forward_speed * delta / maxf(CarLook.wheel_radius(_model), 0.05), TAU)
	var yaw := deg_to_rad(steer_angle)
	for i in 4:
		var w: Node3D = wheels[i]
		var turn := Basis(Vector3.UP, yaw) if i < 2 else Basis.IDENTITY
		w.basis = turn * Basis(Vector3.RIGHT, _wheel_roll) * (_wheel_rest[i] as Basis)


## Brake lamps light while braking, reverse lamps while backing up; running lights stay on.
func _update_look_lamps() -> void:
	var want := {"lights_on": true, "brake": brake > 0.05 or (throttle <= 0.0 and handbrake),
			"reverse": forward_speed < -0.5 and brake > 0.05}
	if want != _lamp_state:
		_lamp_state = want
		CarLook.set_lights(_model, want)


## Sets how much detail the look draws: "camera", "near" or "far" (the race sets it for other cars).
func set_look_role(role: String) -> void:
	look_role = role
	if _has_look and _model != null:
		CarLook.set_role(_model, role)


## The model's nose points +Z (its bonnet end is the low end of the long axis),
## so it is turned half a turn to face -Z, scaled to 4.2 m long and put on the
## ground with its tyres where the suspension holds them.
func _build_fallback_model() -> void:
	if not ResourceLoader.exists(CAR_MODEL):
		return
	var scene := load(CAR_MODEL) as PackedScene
	if scene == null:
		return
	_model = scene.instantiate() as Node3D
	var holder := Node3D.new()
	holder.name = "Body"
	add_child(holder)
	holder.add_child(_model)
	var box := _model_bounds(_model, Transform3D.IDENTITY)
	if box.size.z <= 0.0:
		return
	var s := 4.2 / box.size.z
	var centre := box.get_center()
	holder.transform = Transform3D(Basis(Vector3.UP, PI).scaled(Vector3(s, s, s)), Vector3.ZERO)
	_model.position = Vector3(-centre.x, -box.position.y, -centre.z)
	holder.position = Vector3(0.0, -ride_height(), 0.0)


func _model_bounds(node: Node, parent: Transform3D) -> AABB:
	var xf := parent
	if node is Node3D:
		xf = parent * (node as Node3D).transform
	var out := AABB()
	var have := false
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		out = xf * (node as MeshInstance3D).mesh.get_aabb()
		have = true
	for child in node.get_children():
		var b := _model_bounds(child, xf)
		if b.size != Vector3.ZERO:
			out = b if not have else out.merge(b)
			have = true
	return out


# --- Input -------------------------------------------------------------

## Takes this tick's input structure (charge/car_input.gd). Presses (unleash,
## skill, gadget) are latched until the car or their slice acts on them.
func apply_input(input: Dictionary) -> void:
	throttle = clampf(float(input.get("throttle", 0.0)), 0.0, 1.0)
	brake = clampf(float(input.get("brake", 0.0)), 0.0, 1.0)
	steer = clampf(float(input.get("steer", 0.0)), -1.0, 1.0)
	handbrake = bool(input.get("handbrake", false))
	boosting = bool(input.get("boost", false))
	if bool(input.get("unleash", false)):
		unleash_pressed = true
	if bool(input.get("skill", false)):
		skill_pressed = true
	if bool(input.get("gadget", false)):
		gadget_pressed = true


## The input structure the car is following now.
func current_input() -> Dictionary:
	return CarInput.make(throttle, brake, steer, handbrake, boosting, unleash_pressed, skill_pressed, gadget_pressed)


# --- Physics -----------------------------------------------------------

func _physics_process(delta: float) -> void:
	clock += delta
	_update_ghost()
	_send_contacts()
	if _charge.unleashed:
		skill_pressed = false
	var xf := global_transform
	var up := xf.basis.y
	var fwd := -xf.basis.z
	var vel := linear_velocity
	speed = Vector3(vel.x, 0.0, vel.z).length()
	forward_speed = vel.dot(fwd)

	_update_slide(fwd, up, vel)
	_update_steering(delta)
	_update_drift(delta)

	# Drive and downforce first, so the wheel loops and the hover pads both use them.
	var drive_accel := _drive_acceleration()
	var speed_ratio := clampf(speed / top_speed, 0.0, 1.5)
	var downforce := mass * GRAVITY * downforce_at_top_speed * speed_ratio * speed_ratio
	if pads != null and pads.has_method("suspension_step"):
		wheels_on_ground = int(pads.call("suspension_step", self, delta, drive_accel, downforce))
		var s: Variant = pads.get("surface")
		if s != null:
			surface = str(s)
	else:
		_wheel_step(delta, xf, up, fwd, vel, drive_accel, downforce)
	_check_water()

	var grounded := wheels_on_ground > 0
	if grounded:
		apply_central_force(-up * downforce)
		_apply_drift_push(fwd, up, vel)
		_apply_upright(up, 1.0, upright_strength)
	else:
		_apply_upright(up, 1.0, air_level_strength)
		apply_central_force(Vector3.DOWN * mass * GRAVITY * (air_gravity - 1.0))

	_update_air_and_landing(delta, grounded)
	_update_self_right(delta, up)
	_update_charge(delta, fwd, grounded)
	# Sound state only: reads this step's numbers, changes nothing the physics uses.
	gear_step(_gearbox, delta, forward_speed / maxf(top_speed, 1.0), throttle,
			drifting or slide_ratio > 0.3, not grounded, drive_type == "hover", gear_tops_of(gear_count, gear_tops))
	if _has_look:
		_update_look_wheels(delta)
		_update_look_lamps()
	_last_vertical_speed = vel.y
	if _pending_impact > 0.0:
		impacted.emit(_pending_impact)
		_pending_impact = 0.0


## The wheels: one ray per wheel from its mount straight down the body, a
## spring and damper, sideways grip and drive at each contact patch, the grip
## and drag of the surface under each wheel.
func _wheel_step(delta: float, xf: Transform3D, up: Vector3, fwd: Vector3, vel: Vector3, drive_accel: float, downforce: float) -> void:
	var space := get_world_3d().direct_space_state
	var max_len := suspension_rest_length + wheel_radius
	var loads: Array[float] = [0.0, 0.0, 0.0, 0.0]
	wheels_on_ground = 0
	var votes := {}
	for i in 4:
		var mount := xf * _wheel_mounts[i]
		var query := PhysicsRayQueryParameters3D.create(mount, mount - up * max_len, WORLD_LAYER, [get_rid()])
		var hit := space.intersect_ray(query)
		if hit.is_empty() or not is_ground_normal((hit["normal"] as Vector3), up):
			_wheel_contact[i] = false
			_wheel_compression[i] = 0.0
			continue
		_wheel_contact[i] = true
		wheels_on_ground += 1
		_wheel_normal[i] = hit["normal"]
		_wheel_surface[i] = surface_of(hit.get("collider"))
		votes[_wheel_surface[i]] = int(votes.get(_wheel_surface[i], 0)) + 1
		var distance := mount.distance_to(hit["position"])
		var compression := max_len - distance
		var compression_speed := (compression - _wheel_compression[i]) / delta
		_wheel_compression[i] = compression
		var force := spring_stiffness * compression + spring_damping * compression_speed
		loads[i] = maxf(force, 0.0)
	# Anti roll: move load from the more compressed side to the less compressed side.
	for axle in [[0, 1], [2, 3]]:
		var a: int = axle[0]
		var b: int = axle[1]
		if _wheel_contact[a] and _wheel_contact[b]:
			var roll := (_wheel_compression[a] - _wheel_compression[b]) * anti_roll_stiffness
			loads[a] = maxf(loads[a] + roll, 0.0)
			loads[b] = maxf(loads[b] - roll, 0.0)
	var best := 0
	for name in votes:
		if int(votes[name]) > best:
			best = int(votes[name])
			surface = name
	var share := mass / 4.0
	var hover_grip := hover_grip_scale if drive_type == "hover" else 1.0
	var drag_total := 0.0
	for i in 4:
		if not _wheel_contact[i]:
			continue
		var mount := xf * _wheel_mounts[i]
		var contact := mount - up * (suspension_rest_length + wheel_radius - _wheel_compression[i])
		var offset := contact - global_position
		var normal: Vector3 = _wheel_normal[i]
		apply_force(up * loads[i], mount - global_position)
		var front := i < 2
		var wheel_fwd := fwd
		if front:
			wheel_fwd = fwd.rotated(up, deg_to_rad(steer_angle))
		wheel_fwd = (wheel_fwd - normal * wheel_fwd.dot(normal)).normalized()
		var wheel_right := wheel_fwd.cross(normal).normalized()
		var point_vel := vel + angular_velocity.cross(contact - global_transform * center_of_mass)
		# Sideways grip, times the surface's grip.
		var surf := surface_numbers(_wheel_surface[i])
		var sg := float(surf.get("grip", 1.0)) * hover_grip
		var slip := point_vel.dot(wheel_right)
		var grip := rear_grip if (not front or drifting) else 1.0
		var wheel_load := loads[i] + downforce * 0.25
		var limit := tyre_grip * wheel_load * grip * sg
		var lateral := clampf(-slip * share / delta * grip_stiffness * grip * sg, -limit, limit)
		apply_force(wheel_right * lateral, offset)
		# Driving and braking, shared by the wheels on the ground.
		var drive := drive_accel * mass / wheels_on_ground
		if drifting and drive > 0.0:
			drive *= 1.0 - drift_speed_keep
		apply_force(wheel_fwd * drive, offset)
		drag_total += float(surf.get("drag", 0.0)) * 0.25
	# Surface drag against the direction of travel.
	var flat := vel - up * vel.dot(up)
	if drag_total > 0.0 and flat.length() > 0.5:
		apply_central_force(-flat.normalized() * mass * minf(drag_total, flat.length() / delta))


## True when a ray hit with this normal is ground a wheel (or pad) may ride on:
## at most MAX_GROUND_SLOPE from the body's up. Hover pads should use it too.
## Checked against the body's up and against the world's up, so a rolled car's
## ray on a wall face is not ground either.
static func is_ground_normal(normal: Vector3, body_up: Vector3) -> bool:
	var limit := cos(deg_to_rad(MAX_GROUND_SLOPE))
	return normal.dot(body_up) >= limit and normal.y >= limit


## A wheeled car on water is wrecked (bus wreck and the wrecked signal), once a second at most.
func _check_water() -> void:
	if wheels_on_ground == 0 or not surface_wrecks(surface):
		return
	_send_wreck("water", 0.0, global_position)


func _send_wreck(cause: String, strength: float, point: Vector3) -> void:
	if wrecked_at >= 0.0 and clock - wrecked_at < 1.0:
		return
	wrecked_at = clock
	wrecked.emit(cause, strength)
	Events.bus().wreck.emit(car_id, point, strength)
	# A wreck a gadget caused in the last 2 s is that gadget owner's takedown.
	var gw: Node = get_tree().get_first_node_in_group("unleashed_gadgets") if is_inside_tree() else null
	if gw != null:
		var by := str(gw.call("credit_for", self, 2.0))
		if not by.is_empty() and by != car_id:
			Events.bus().takedown.emit(by, car_id, "gadget")


# --- Surfaces ------------------------------------------------------------

static func _surfaces() -> Script:
	if not _surfaces_looked:
		_surfaces_looked = true
		if ResourceLoader.exists(SURFACES_PATH):
			_surfaces_script = load(SURFACES_PATH) as Script
	return _surfaces_script


## The surface name of a collider ("road" without the hover slice's table).
static func surface_of(collider: Object) -> String:
	var sc := _surfaces()
	if sc == null:
		return "road"
	return str(sc.call("surface_of", collider))


func uses_offroad() -> bool:
	return offroad or offroad_grip > 0.0


## {grip, drag, ...} of a surface for this car's drive type.
func surface_numbers(name: String) -> Dictionary:
	var sc := _surfaces()
	if sc == null:
		return {"grip": 1.0, "drag": 0.0}
	return sc.call("numbers", name, drive_type, uses_offroad())


## True when this surface wrecks this car (water on wheels).
func surface_wrecks(name: String) -> bool:
	var sc := _surfaces()
	if sc == null:
		return false
	return bool(sc.call("wrecks", name, drive_type))


func _update_slide(fwd: Vector3, up: Vector3, vel: Vector3) -> void:
	var flat_vel := vel - up * vel.dot(up)
	var step := get_physics_process_delta_time()
	if flat_vel.length() > 2.0:
		var heading := atan2(-flat_vel.x, -flat_vel.z)
		_travel_turn_rate = angle_difference(_travel_heading, heading) / step
		_travel_heading = heading
	else:
		_travel_turn_rate = 0.0
	if flat_vel.length() < 3.0:
		slide_angle = 0.0
		return
	slide_angle = rad_to_deg(fwd.signed_angle_to(flat_vel, up))
	if forward_speed < 0.0:
		slide_angle = 0.0


func _update_steering(delta: float) -> void:
	var rate := steer_speed if absf(steer) > absf(_steer_smoothed) or signf(steer) != signf(_steer_smoothed) else steer_return_speed
	if is_zero_approx(steer):
		rate = steer_return_speed
	_steer_smoothed = move_toward(_steer_smoothed, steer, rate * delta)
	var fade := smoothstep(0.0, steer_fade_speed, speed)
	var lock := lerpf(steer_angle_slow, steer_angle_fast, fade) * _charge.rule("steer_mult")
	var angle := _steer_smoothed * lock
	# Counter steer: turn the front wheels toward the direction of travel when the tail slides.
	var assist := counter_steer_assist * (0.35 if handbrake else 1.0)
	angle += clampf(slide_angle * assist, -counter_steer_limit, counter_steer_limit)
	steer_angle = angle


func _update_drift(delta: float) -> void:
	var grounded := wheels_on_ground > 0
	if not drifting:
		var hand_entry := handbrake and absf(steer) > 0.25 and speed > drift_entry_speed
		var lift_entry := throttle < 0.15 and brake < 0.1 and absf(steer) >= lift_off_steer and speed > drift_min_speed
		if grounded and forward_speed > 0.0 and (hand_entry or lift_entry):
			drifting = true
			_drift_dir = signf(steer)
	else:
		var keep := handbrake or steer * _drift_dir > 0.15 or absf(slide_angle) > drift_exit_angle
		if not keep or speed < drift_exit_speed or forward_speed < 0.0 or airborne_time > 0.6:
			drifting = false
	var target := 1.0
	if drifting:
		target = drift_tyre_grip
	elif handbrake and speed > 4.0:
		target = handbrake_rear_grip
	if target < rear_grip:
		rear_grip = move_toward(rear_grip, target, delta * 8.0)
	else:
		rear_grip = move_toward(rear_grip, target, delta / maxf(drift_recovery_time, 0.05))


## The drift assist: holds a slide angle chosen by the stick, curves the path
## toward the nose and carries speed. Steering further into the turn widens the
## angle; easing off or counter steering straightens the car and ends the drift.
func _apply_drift_push(fwd: Vector3, up: Vector3, vel: Vector3) -> void:
	var yaw_rate := angular_velocity.dot(up)
	if not drifting:
		if absf(slide_angle) > 3.0 and speed > 8.0:
			# Gripping: a light yaw damper keeps the car settled at speed.
			apply_torque(-up * (yaw_rate - _travel_turn_rate) * 0.3 * _yaw_inertia() * clampf(speed / top_speed, 0.0, 1.0))
		return
	var into := clampf(steer * _drift_dir, -1.0, 1.0)
	var want := 0.0
	if into > 0.05 or handbrake:
		want = lerpf(drift_angle_light, drift_angle_full, clampf(into, 0.0, 1.0))
	# Turning left (dir +1) the nose points inside the turn: the slide angle is negative.
	var target := -_drift_dir * want
	var error := deg_to_rad(target - slide_angle)
	var want_yaw := _travel_turn_rate - error * drift_angle_response
	apply_torque(up * (want_yaw - yaw_rate) * drift_yaw_response * _yaw_inertia())
	var flat_vel := vel - up * vel.dot(up)
	if flat_vel.length() < 1.0:
		return
	var travel := flat_vel.normalized()
	var toward_nose := fwd - travel * fwd.dot(travel)
	if toward_nose.length() > 0.001:
		var carve := drift_carve_rate * clampf(absf(slide_angle) / 30.0, 0.0, 1.4)
		var lateral := minf(speed * carve, drift_max_lateral_g * GRAVITY)
		apply_central_force(toward_nose.normalized() * mass * lateral)
	var drag := drift_drag * absf(sin(deg_to_rad(slide_angle)))
	var push := throttle * launch_acceleration * (1.0 - pow(clampf(speed / top_speed, 0.0, 1.0), 2.0)) * drift_speed_keep
	apply_central_force(travel * mass * (push - drag))


func _yaw_inertia() -> float:
	return mass * (4.2 * 4.2 + 1.9 * 1.9) / 12.0


## Pulls the body's up toward the ground's up (only pitch and roll).
func _apply_upright(up: Vector3, _unused: float, strength: float) -> void:
	var axis := up.cross(Vector3.UP)
	var tilt := asin(clampf(axis.length(), 0.0, 1.0))
	if up.y < 0.0:
		tilt = PI - tilt
	if axis.length() > 0.0001:
		axis = axis.normalized()
	var spin := angular_velocity - Vector3.UP * angular_velocity.dot(Vector3.UP)
	var inertia := mass * 1.2
	apply_torque((axis * tilt * strength - spin * 1.5) * inertia)


func _drive_acceleration() -> float:
	var accel := 0.0
	var v := forward_speed
	if throttle > 0.0 and v > -1.0:
		var ratio := clampf(v / _engine_top_speed(), 0.0, 1.0)
		accel += throttle * launch_acceleration * (1.0 - ratio * ratio)
	if brake > 0.0:
		if v > 0.5:
			accel -= brake * brake_deceleration * _charge.rule("brake_mult")
		elif throttle <= 0.05:
			var r := clampf(-v / reverse_top_speed, 0.0, 1.0)
			accel -= brake * reverse_acceleration * (1.0 - r * r)
		elif v < -0.5:
			accel += brake * brake_deceleration * _charge.rule("brake_mult")
	if throttle > 0.0 and v < -1.0:
		accel += throttle * brake_deceleration * _charge.rule("brake_mult")
	if throttle <= 0.05 and brake <= 0.05:
		accel -= signf(v) * minf(coast_deceleration, absf(v) * 4.0)
	if handbrake and absf(v) > 0.5:
		accel -= signf(v) * handbrake_deceleration
	# Never overshoot through zero in one step when slowing.
	var step := get_physics_process_delta_time()
	if v > 0.0 and accel < 0.0 and throttle <= 0.05 and brake > 0.0 and v + accel * step < 0.0 and v > 0.5:
		accel = -v / step
	return accel


func _update_air_and_landing(delta: float, grounded: bool) -> void:
	if wheels_on_ground >= 2:
		if airborne_time > 0.3:
			landed.emit(maxf(-_last_vertical_speed, 0.0))
		airborne_time = 0.0
	elif not grounded:
		airborne_time += delta


func _update_self_right(delta: float, up: Vector3) -> void:
	if up.y < 0.35 and speed < 4.0:
		_upside_down_time += delta
	else:
		_upside_down_time = 0.0
	if _upside_down_time > self_right_delay:
		_upside_down_time = 0.0
		var fwd := -global_transform.basis.z
		fwd.y = 0.0
		if fwd.length() < 0.1:
			fwd = Vector3.FORWARD
		place(Transform3D(Basis.looking_at(fwd.normalized(), Vector3.UP), global_position + Vector3.UP * 1.5))


## Charge, boost and Unleash for this step, after the tyres.
func _update_charge(delta: float, fwd: Vector3, grounded: bool) -> void:
	_charge.car_id = car_id
	_charge.update_unleash(delta)
	if unleash_pressed:
		unleash_pressed = false
		if _charge.start_unleash():
			_boost_active = false
			if grounded:
				apply_central_impulse(fwd * boost_kick * mass)
	_traffic.update(delta, self, _charge, _touching)
	_touching.clear()
	_charge.update_drift(delta, drifting, slide_angle, speed, _travel_heading, grounded)
	var was := _boost_active
	_boost_active = _charge.update_boost(delta, boosting, drifting)
	if _boost_active and not was:
		boost_started.emit()
		if grounded:
			apply_central_impulse(fwd * boost_kick * mass)
	var target := 0.0
	var top := top_speed * _charge.rule("top_speed_mult")
	if _charge.unleashed:
		target = top * _charge.rule("unleash_top_mult")
	elif _boost_active:
		target = top * _charge.rule("boost_top_mult")
	if target > 0.0 and grounded and not drifting:
		target *= _traffic.top_speed_scale(_charge)
		if forward_speed < target:
			var ratio := clampf(forward_speed / target, 0.0, 1.0)
			apply_central_force(fwd * mass * (boost_acceleration * (1.0 - ratio * ratio) + _boost_hold()))


## Top speed of the engine alone this step: raised in slipstream (and by the rules' top_speed_mult).
func _engine_top_speed() -> float:
	return top_speed * _charge.rule("top_speed_mult") * _traffic.top_speed_scale(_charge)


## While boosting the normal engine still fades toward top_speed; this keeps
## the push going above it so boost raises the top speed.
func _boost_hold() -> float:
	var top := _engine_top_speed()
	if forward_speed <= top * 0.8:
		return 0.0
	var ratio := clampf(forward_speed / top, 0.0, 1.0)
	return launch_acceleration * ratio * ratio * throttle


func is_boosting() -> bool:
	return _boost_active


## Adds Charge (cells) from outside the car: a recovery's Second Wind, a
## gadget's Spare Cell, a skill's bonus. Sends cell_filled when a cell
## completes. Nothing fills during Unleash; never past 3 cells. Returns the
## cells really added.
func add_charge(cells: float, source: String = "") -> float:
	return _charge.add(cells, source)


## Pays cells at once (a triggered skill, a gadget). False, and nothing paid,
## during Unleash or without that much Charge.
func spend_charge(cells: float) -> bool:
	return _charge.spend(cells)


## True while triggered skills cannot be used (Unleash).
func skills_locked() -> bool:
	return _charge.unleashed


## Ends an Unleash at once (a wreck or a reset); the meter is left empty.
func cancel_unleash() -> void:
	_charge.cancel_unleash()


## Seconds of Unleash left (0 when not Unleashed).
func unleash_time_left() -> float:
	return _charge.unleash_left


## How fast the path has turned over the Charge window (rad/s).
func path_turn_rate() -> float:
	return _charge.path_turn_rate


## Impacts are measured as the sudden change of velocity along a contact's
## normal between two steps (the engine's contact impulses are not reported
## by every physics engine). Wheels never touch: only the body's boxes do.
## Contacts with cars and walls are noted for the bus; the contact mass rule
## and a hover car's shove act on the velocity here.
func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var v := state.linear_velocity
	var before := _prev_body_velocity
	var strongest := 0.0
	var mass_scale := 1.0
	var mass_change := Vector3.ZERO
	wall_touching = false
	for i in state.get_contact_count():
		var other := state.get_contact_collider_object(i)
		if other != null and other != self and not _touching.has(other):
			_touching.append(other)
		var normal := state.get_contact_local_normal(i)
		var change := absf((v - before).dot(normal))
		strongest = maxf(strongest, change)
		var other_mult: Variant = other.get("contact_mass_mult") if other != null else null
		if other_mult != null and other is RigidBody3D:
			var mine := _contact_mass()
			var theirs := float(other_mult) * (3.0 if bool(other.get("unleashed")) else 1.0)
			var flat := Vector3(normal.x, 0.0, normal.z)
			if flat.length() > 0.3 and not is_equal_approx(theirs, mine):
				mass_scale = clampf(theirs / maxf(mine, 0.01), 0.1, 10.0)
				var along := (v - before).dot(flat.normalized())
				if absf(along) > mass_change.length():
					mass_change = flat.normalized() * along
		_note_contact(other, change, state.get_contact_local_position(i), normal)
	if strongest > 2.0:
		_pending_impact = maxf(_pending_impact, strongest)
	if mass_change.length() > 0.3:
		state.linear_velocity += mass_change * (mass_scale - 1.0)
	if pads != null and pads.has_method("shove"):
		pads.call("shove", state, before)
	_prev_body_velocity = state.linear_velocity


## How heavy this car counts in shoves between cars.
func _contact_mass() -> float:
	return contact_mass_mult * (3.0 if _charge.unleashed else 1.0)


func _note_contact(other: Object, strength: float, point: Vector3, normal: Vector3) -> void:
	if other == null or other == self:
		return
	var id := ""
	if other is Node and (other as Node).is_in_group(Traffic.OTHER_CARS):
		var v: Variant = other.get("car_id")
		id = String((other as Node).name) if v == null or str(v).is_empty() else str(v)
	elif other is CollisionObject3D and (int((other as CollisionObject3D).collision_layer) & WORLD_LAYER) != 0:
		if absf(normal.y) > GROUND_NORMAL_Y:
			return
		wall_touching = true
		id = "wall"
	else:
		return
	var rec: Array = _contacts.get(id, [0.0, point])
	if strength >= float(rec[0]):
		_contacts[id] = [strength, point]


## Sends the contacts of the last step (contact on the bus; an impact wreck if on).
func _send_contacts() -> void:
	if _contacts.is_empty():
		return
	var fwd := -global_transform.basis.z
	for id: String in _contacts:
		var rec: Array = _contacts[id]
		var strength: float = rec[0]
		var point: Vector3 = rec[1]
		if strength < CONTACT_MIN:
			continue
		if clock - float(_contact_last.get(id, -100.0)) < CONTACT_REPEAT:
			continue
		_contact_last[id] = clock
		Events.bus().contact.emit(car_id, id, strength, point)
		if impact_wrecks and strength >= wreck_threshold:
			var to := point - global_position
			to.y = 0.0
			var f := Vector3(fwd.x, 0.0, fwd.z)
			if to.length() > 0.01 and f.length() > 0.01 and rad_to_deg(f.angle_to(to)) <= WRECK_NOSE_ANGLE:
				_send_wreck("impact", strength, point)
	_contacts.clear()


## No contact with cars until clock passes ghost_until: the body leaves the car
## layer and stops seeing cars, and comes back as it was.
func _update_ghost() -> void:
	var g := clock < ghost_until
	if g == _ghost_applied:
		return
	_ghost_applied = g
	if g:
		_ghost_layers = [collision_layer, collision_mask]
		collision_layer = 0
		collision_mask = collision_mask & ~CAR_LAYER
	else:
		collision_layer = _ghost_layers[0]
		collision_mask = _ghost_layers[1]


## Ghosted (no car contact) for this many seconds from now.
func ghost_for(seconds: float) -> void:
	ghost_until = maxf(ghost_until, clock + seconds)


## Puts the car at a pose, standing still, the suspension at rest.
func place(pose: Transform3D) -> void:
	var xf := pose
	global_transform = xf
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, xf)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	_wheel_compression = [0.0, 0.0, 0.0, 0.0]
	_prev_body_velocity = Vector3.ZERO
	_steer_smoothed = 0.0
	rear_grip = 1.0
	_drift_dir = 0.0
	drifting = false
	airborne_time = 0.0
	_touching.clear()
	_contacts.clear()
	_charge.reset_motion()
	_traffic.reset(_charge)
	if pads != null and pads.has_method("reset"):
		pads.call("reset")


# --- Gearbox (engine sound state) ---------------------------------------

## A fresh gearbox state for gear_step(): first gear, idle.
static func new_gearbox() -> Dictionary:
	return {"gear": 1, "rev": 0.0, "dip": 0.0, "blip": 0.0, "wait": 0.0}


## The top of each gear as a share of top speed: the car's own list when it
## has one, else five gears as GEAR_TOPS_5, else count gears spread evenly in
## engine terms (each gear's top a fixed step above the one before).
static func gear_tops_of(count: int, tops: Array = []) -> Array:
	if not tops.is_empty():
		return tops
	if count == 5 or count <= 0:
		return GEAR_TOPS_5
	var out: Array = []
	for i in count:
		out.append(pow(float(i + 1) / count, 1.15))
	return out


## One step of the gearbox model on state (new_gearbox()). ratio: forward
## speed over top speed (negative backwards); spin: the driven wheels slip
## (a drift or a slide); air: no wheel on the ground; hover: a hover car
## (no gears: gear 0, revs spool with speed and throttle). Writes state's
## "gear" and "rev" (0 to 1). Exact in time: the revs approach their target
## exponentially and every timer runs in seconds, so the frame rate does not
## change the result. Touches nothing else.
static func gear_step(state: Dictionary, delta: float, ratio: float, throttle_now: float, spin: bool, air: bool,
		hover: bool, tops: Array) -> void:
	var r := clampf(absf(ratio), 0.0, 1.5)
	var t := clampf(throttle_now, 0.0, 1.0)
	var target := 0.0
	if hover:
		state["gear"] = 0
		target = maxf(minf(r, 1.0), t * GEAR_FREE_REV)
		if air:
			target = maxf(target, t * GEAR_SPIN_REV)
	else:
		var n := tops.size()
		var g := clampi(int(state["gear"]), 1, n)
		state["wait"] = maxf(float(state["wait"]) - delta, 0.0)
		state["dip"] = maxf(float(state["dip"]) - delta, 0.0)
		state["blip"] = maxf(float(state["blip"]) - delta, 0.0)
		# No change in the air, while the wheels spin, or backwards (first gear).
		if ratio < -0.01:
			g = 1
		elif not air and not spin and float(state["wait"]) <= 0.0:
			if g < n and r >= float(tops[g - 1]) * GEAR_UP_AT:
				g += 1
				state["wait"] = GEAR_SHIFT_GAP
				state["dip"] = GEAR_DIP_TIME
				state["blip"] = 0.0
			elif g > 1 and r < float(tops[g - 2]) * GEAR_DOWN_AT:
				g -= 1
				state["wait"] = GEAR_SHIFT_GAP
				state["blip"] = GEAR_BLIP_TIME
				state["dip"] = 0.0
		state["gear"] = g
		target = minf(r / maxf(float(tops[g - 1]), 0.01), 1.0)
		if g == 1:
			# The clutch slips off the line: the engine runs ahead of the wheels.
			target = maxf(target, t * GEAR_FREE_REV)
		if air or spin:
			target = maxf(target, t * GEAR_SPIN_REV)
		target -= GEAR_DIP * float(state["dip"]) / GEAR_DIP_TIME
		target += GEAR_BLIP * float(state["blip"]) / GEAR_BLIP_TIME
	target = clampf(target, 0.0, 1.0)
	var rev := float(state["rev"])
	var tau := GEAR_TAU_UP if target > rev else GEAR_TAU_DOWN
	state["rev"] = clampf(target + (rev - target) * exp(-delta / tau), 0.0, 1.0)


# --- Stats ---------------------------------------------------------------

## A level as an index 0 (Common) to 4 (Odyssey), from a name or a number.
static func level_index(value: Variant) -> int:
	if value is int or value is float:
		return clampi(int(value), 0, LEVELS.size() - 1)
	var i := LEVELS.find(str(value).to_lower())
	return maxi(i, 0)


## Sets the car's numbers from a stats dictionary whose keys are this script's
## export names (cars/<id>.json, or the roster's car_stats()). A hover car
## takes the hover defaults (hover/hover_defaults.json) for keys it leaves out.
## Call before the car enters the tree: body, pads and mass are built in _ready.
## Returns the keys the car does not have.
func apply_stats(stats: Dictionary) -> Array:
	var all := {}
	if str(stats.get("drive_type", drive_type)) == "hover":
		var defaults: Dictionary = HOVER_FALLBACK
		if ResourceLoader.exists(HOVER_PADS_PATH):
			var script := load(HOVER_PADS_PATH) as Script
			if script != null and script.has_method("defaults"):
				var d: Variant = script.call("defaults")
				if d is Dictionary and not (d as Dictionary).is_empty():
					defaults = d
		all.merge(defaults)
	all.merge(stats, true)
	var skipped := []
	for key: String in all:
		if key == "level":
			level = level_index(all[key])
		elif key == "skills":
			skills = (all[key] as Array).duplicate()
		elif key in self:
			set(key, all[key])
		else:
			skipped.append(key)
	if is_inside_tree():
		mass = car_mass
	return skipped


# --- Save and restore (respawns, replays, split screen, online) ------------

## The whole car state as plain JSON-safe values (section 5B): pose, velocities,
## input, Charge and its timers, boost, drift, Unleash, ghost, contact numbers,
## skill state, damage stage, and the hover pads' memory.
func snapshot() -> Dictionary:
	var xf := global_transform
	var pad_state := {}
	if pads != null:
		if pads.has_method("snapshot"):
			pad_state = pads.call("snapshot")
		else:
			for k in ["bank", "pitch", "gap", "surface", "_prev_distance", "_prev_forward_speed", "_long_accel"]:
				var v: Variant = pads.get(k)
				if v != null:
					pad_state[k] = (v as Array).duplicate() if v is Array else v
	return {
		"format": 1,
		"car_id": car_id,
		"drive_type": drive_type,
		"level": level,
		"skills": skills.duplicate(),
		"transform": _floats([xf.basis.x, xf.basis.y, xf.basis.z, xf.origin]),
		"linear_velocity": _floats([linear_velocity]),
		"angular_velocity": _floats([angular_velocity]),
		"input": current_input(),
		"input_enabled": input_enabled,
		"car": {
			"clock": clock, "drifting": drifting, "slide_angle": slide_angle, "forward_speed": forward_speed,
			"speed": speed, "wheels_on_ground": wheels_on_ground, "airborne_time": airborne_time,
			"steer_angle": steer_angle, "rear_grip": rear_grip, "steer_smoothed": _steer_smoothed,
			"drift_dir": _drift_dir, "travel_heading": _travel_heading, "travel_turn_rate": _travel_turn_rate,
			"upside_down_time": _upside_down_time, "last_vertical_speed": _last_vertical_speed,
			"prev_body_velocity": _floats([_prev_body_velocity]),
			"wheel_compression": Array(_wheel_compression), "wheel_contact": Array(_wheel_contact),
			"wheel_surface": Array(_wheel_surface), "surface": surface,
			"boost_active": _boost_active, "ghost_until": ghost_until, "contact_mass_mult": contact_mass_mult,
			"wreck_threshold": wreck_threshold, "damage_stage": damage_stage, "wrecked_at": wrecked_at,
			"contact_last": _contact_last.duplicate(), "gearbox": _gearbox.duplicate(),
		},
		"charge": _charge.to_dict(),
		"traffic": _traffic.to_dict(),
		"skill_state": skill_state.duplicate(true),
		"pads": pad_state,
	}


## Puts back a snapshot(): into this car, or into a fresh car made with the
## same stats (it must be in the tree). Sends no events.
func restore(state: Dictionary) -> void:
	var t: Array = state.get("transform", [])
	var xf := global_transform
	if t.size() == 12:
		xf = Transform3D(Basis(_vec(t, 0), _vec(t, 3), _vec(t, 6)), _vec(t, 9))
	var lv := _vec(state.get("linear_velocity", [0, 0, 0]), 0)
	var av := _vec(state.get("angular_velocity", [0, 0, 0]), 0)
	global_transform = xf
	linear_velocity = lv
	angular_velocity = av
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, xf)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, lv)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, av)
	car_id = str(state.get("car_id", car_id))
	_charge.car_id = car_id
	level = int(state.get("level", level))
	skills = (state.get("skills", skills) as Array).duplicate()
	input_enabled = bool(state.get("input_enabled", input_enabled))
	unleash_pressed = false
	skill_pressed = false
	gadget_pressed = false
	apply_input(state.get("input", {}))
	var c: Dictionary = state.get("car", {})
	clock = float(c.get("clock", clock))
	drifting = bool(c.get("drifting", false))
	slide_angle = float(c.get("slide_angle", 0.0))
	forward_speed = float(c.get("forward_speed", 0.0))
	speed = float(c.get("speed", 0.0))
	wheels_on_ground = int(c.get("wheels_on_ground", 0))
	airborne_time = float(c.get("airborne_time", 0.0))
	steer_angle = float(c.get("steer_angle", 0.0))
	rear_grip = float(c.get("rear_grip", 1.0))
	_steer_smoothed = float(c.get("steer_smoothed", 0.0))
	_drift_dir = float(c.get("drift_dir", 0.0))
	_travel_heading = float(c.get("travel_heading", 0.0))
	_travel_turn_rate = float(c.get("travel_turn_rate", 0.0))
	_upside_down_time = float(c.get("upside_down_time", 0.0))
	_last_vertical_speed = float(c.get("last_vertical_speed", 0.0))
	_prev_body_velocity = _vec(c.get("prev_body_velocity", [0, 0, 0]), 0)
	_wheel_compression.assign(c.get("wheel_compression", [0.0, 0.0, 0.0, 0.0]))
	_wheel_contact.assign(c.get("wheel_contact", [false, false, false, false]))
	_wheel_surface.assign(c.get("wheel_surface", ["road", "road", "road", "road"]))
	surface = str(c.get("surface", surface))
	_boost_active = bool(c.get("boost_active", false))
	ghost_until = float(c.get("ghost_until", -1.0))
	contact_mass_mult = float(c.get("contact_mass_mult", contact_mass_mult))
	wreck_threshold = float(c.get("wreck_threshold", wreck_threshold))
	damage_stage = int(c.get("damage_stage", 0))
	wrecked_at = float(c.get("wrecked_at", -1.0))
	_contact_last = (c.get("contact_last", {}) as Dictionary).duplicate()
	var gb: Dictionary = c.get("gearbox", {})
	_gearbox = new_gearbox()
	for k: String in _gearbox:
		if gb.has(k):
			_gearbox[k] = int(gb[k]) if k == "gear" else float(gb[k])
	_contacts.clear()
	_touching.clear()
	_pending_impact = 0.0
	_charge.from_dict(state.get("charge", {}))
	_traffic.from_dict(state.get("traffic", {}), self)
	skill_state = (state.get("skill_state", {}) as Dictionary).duplicate(true)
	var p: Dictionary = state.get("pads", {})
	if pads != null and not p.is_empty():
		if pads.has_method("restore"):
			pads.call("restore", p)
		else:
			for k: String in p:
				var cur: Variant = pads.get(k)
				if cur is Array:
					(cur as Array).assign(p[k])
				elif cur != null:
					pads.set(k, p[k])


static func _floats(vectors: Array) -> Array:
	var out := []
	for v: Vector3 in vectors:
		out.append_array([v.x, v.y, v.z])
	return out


static func _vec(a: Array, i: int) -> Vector3:
	if a.size() < i + 3:
		return Vector3.ZERO
	return Vector3(float(a[i]), float(a[i + 1]), float(a[i + 2]))
