extends RefCounted
## Split screen budgets (DESIGN.md 5B and 10), one table, read by the join screen,
## the local race config and tests/local_test.gd. The race builds the views
## (race/race.gd, Race.split_tier); this says what a device may ask of them.
##
##   device class      players  tier    cars  draw calls a view   frame target
##   phone             1        -       -     -                   -  (no split screen)
##   tablet (8 in up)  2        low     6     -                   60, Auto resolution floor 45%
##   desktop           2        high    8     1000                60
##   desktop           3 or 4   medium  8     600                 60  (3: the fourth quarter is the race map)
##
## Split screen reductions (race.gd applies them): one shadow cascade a view, probes
## only for reflections, particles at half, draw distance one step nearer, no
## takedown inset, no slow motion, loose parts at the Low cap, opponents beyond 80 m on rails.

const PHONE := "phone"
const TABLET := "tablet"
const DESKTOP := "desktop"
const TABLET_MIN_INCHES := 8.0
const FRAME_TARGET_MS := 1000.0 / 60.0
const AUTO_RESOLUTION_FLOOR := 0.45
const RAILS_BEYOND_M := 80.0


## "phone", "tablet" (8 inches or more) or "desktop". diagonal_inches is the screen's.
static func device_class(mobile: bool, diagonal_inches: float) -> String:
	if not mobile:
		return DESKTOP
	return TABLET if diagonal_inches >= TABLET_MIN_INCHES else PHONE


## The class this device is, from the engine.
static func this_device() -> String:
	var size := Vector2(DisplayServer.screen_get_size())
	var dpi := maxf(float(DisplayServer.screen_get_dpi()), 1.0)
	return device_class(OS.has_feature("mobile"), size.length() / dpi)


static func max_players(klass: String) -> int:
	match klass:
		PHONE:
			return 1
		TABLET:
			return 2
	return 4


## {tier, cars, draw_calls, shadow_cascades} for a view count on a device class ({} when it cannot split).
static func for_views(klass: String, views: int) -> Dictionary:
	if views < 2 or views > max_players(klass):
		return {}
	if klass == TABLET:
		return {"tier": "low", "cars": 6, "draw_calls": 0, "shadow_cascades": 1, "auto_resolution_floor": AUTO_RESOLUTION_FLOOR}
	if views == 2:
		return {"tier": "high", "cars": 8, "draw_calls": 1000, "shadow_cascades": 1, "auto_resolution_floor": 1.0}
	return {"tier": "medium", "cars": 8, "draw_calls": 600, "shadow_cascades": 1, "auto_resolution_floor": 1.0}
