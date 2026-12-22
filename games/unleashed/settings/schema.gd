extends RefCounted
## Every setting Unleashed keeps, its choices, its words on screen and its
## default for each device class (DESIGN.md sections 7 and 8).
##
## A row is a Dictionary:
##   key      the stored name (lowercase, at most 32 characters)
##   group    "graphics", "sound", "controls", "vibration" or "gameplay"
##   kind     "choice" (value is one of ids), "percent" (int from min to max by step) or "bool"
##   title, help  the words on screen
##   ids, labels  for "choice": the values and their names
##   min, max, step  for "percent"
##   unit     optional, for "percent": "percent" (the default, 70%) or "degrees" (+5°)
## Rows and choices a device cannot do are left out of rows_for(), and so are
## choices that draw nothing different on the renderer in use (the phone
## renderer has no FXAA and ignores the half size texture bias):
## unavailable_notes() says in plain words what is left out and why.
## Ray traced reflections (gfx_rt_reflections) show only where
## render/rt/rt_reflections.gd says the device passes its check; that row is
## the only thing in the game called ray tracing.
##
## Device classes: "phone_low" (G99 class), "phone_high", "desktop".

const RT_REFLECTIONS := "res://games/unleashed/render/rt/rt_reflections.gd"
const GROUPS: PackedStringArray = ["graphics", "sound", "controls", "vibration", "gameplay"]
const GROUP_TITLES := {
	"graphics": "Graphics", "sound": "Sound", "controls": "Controls",
	"vibration": "Vibration", "gameplay": "Gameplay",
}

## Choices only a desktop on Forward+ can draw.
const DESKTOP_ONLY := {
	"gfx_preset": ["ultra"],
	"gfx_resolution": ["125", "150", "200"],
	"gfx_lighting": ["baked_plus", "dynamic"],
	"gfx_reflections": ["screen_space", "enhanced"],
	"gfx_aa": ["taa_fsr"],
}

## The graphics keys a preset sets (resolution and frame rate are left alone).
const PRESET_KEYS: PackedStringArray = [
	"gfx_shadows", "gfx_lighting", "gfx_reflections", "gfx_aa",
	"gfx_effects", "gfx_textures", "gfx_draw", "gfx_motion_blur",
]
const PRESETS := {
	"low": {"gfx_shadows": "low", "gfx_lighting": "baked", "gfx_reflections": "probes", "gfx_aa": "msaa4",
		"gfx_effects": "low", "gfx_textures": "full", "gfx_draw": "near", "gfx_motion_blur": "off"},
	"medium": {"gfx_shadows": "medium", "gfx_lighting": "baked", "gfx_reflections": "probes", "gfx_aa": "msaa4",
		"gfx_effects": "medium", "gfx_textures": "full", "gfx_draw": "far", "gfx_motion_blur": "off"},
	"high": {"gfx_shadows": "high", "gfx_lighting": "baked_plus", "gfx_reflections": "screen_space", "gfx_aa": "msaa4",
		"gfx_effects": "high", "gfx_textures": "full", "gfx_draw": "far", "gfx_motion_blur": "light"},
	"ultra": {"gfx_shadows": "high", "gfx_lighting": "dynamic", "gfx_reflections": "enhanced", "gfx_aa": "taa_fsr",
		"gfx_effects": "high", "gfx_textures": "full", "gfx_draw": "very_far", "gfx_motion_blur": "light"},
}

const ROWS := [
	# Graphics
	{"key": "gfx_preset", "group": "graphics", "kind": "choice", "title": "Preset",
		"help": "Sets everything below at once. Change any row and it becomes Custom.",
		"ids": ["low", "medium", "high", "ultra", "custom"], "labels": ["Low", "Medium", "High", "Ultra", "Custom"]},
	{"key": "gfx_resolution", "group": "graphics", "kind": "choice", "title": "Resolution scale",
		"help": "How sharp the 3D world is drawn. Auto lowers it to hold the frame rate.",
		"ids": ["auto", "50", "60", "70", "80", "90", "100", "125", "150", "200"],
		"labels": ["Auto", "50%", "60%", "70%", "80%", "90%", "100%", "125%", "150%", "200%"]},
	{"key": "gfx_fps", "group": "graphics", "kind": "choice", "title": "Frame rate target",
		"help": "Frames each second. Lower saves battery.",
		"ids": ["30", "60", "90", "120", "unlimited"], "labels": ["30", "60", "90", "120", "Unlimited"]},
	{"key": "gfx_shadows", "group": "graphics", "kind": "choice", "title": "Shadows",
		"help": "Sharper and further shadows cost more.",
		"ids": ["off", "low", "medium", "high"], "labels": ["Off", "Low", "Medium", "High"]},
	{"key": "gfx_lighting", "group": "graphics", "kind": "choice", "title": "Lighting",
		"help": "Baked plus adds soft contact shade. Dynamic lights the world live.",
		"ids": ["baked", "baked_plus", "dynamic"], "labels": ["Baked", "Baked plus", "Dynamic"]},
	{"key": "gfx_reflections", "group": "graphics", "kind": "choice", "title": "Reflections",
		"help": "Screen space mirrors wet roads and paint. Enhanced looks further.",
		"ids": ["probes", "screen_space", "enhanced"], "labels": ["Probes", "Screen space", "Enhanced"]},
	{"key": "gfx_aa", "group": "graphics", "kind": "choice", "title": "Anti aliasing",
		"help": "Smooths jagged edges.",
		"ids": ["off", "fxaa", "msaa2", "msaa4", "taa_fsr"],
		"labels": ["Off", "FXAA", "MSAA 2x", "MSAA 4x", "TAA with FSR 2"]},
	{"key": "gfx_effects", "group": "graphics", "kind": "choice", "title": "Effects",
		"help": "Glow, smoke and sparks.",
		"ids": ["low", "medium", "high"], "labels": ["Low", "Medium", "High"]},
	{"key": "gfx_textures", "group": "graphics", "kind": "choice", "title": "Textures",
		"help": "Half uses less memory.",
		"ids": ["half", "full"], "labels": ["Half", "Full"]},
	{"key": "gfx_draw", "group": "graphics", "kind": "choice", "title": "Draw distance",
		"help": "How far away the world is drawn in detail.",
		"ids": ["near", "far", "very_far"], "labels": ["Near", "Far", "Very far"]},
	{"key": "gfx_motion_blur", "group": "graphics", "kind": "choice", "title": "Motion blur",
		"help": "Light blurs the world at speed, never the cars.",
		"ids": ["off", "light"], "labels": ["Off", "Light"]},
	{"key": "gfx_rt_reflections", "group": "graphics", "kind": "choice", "title": "Ray traced reflections",
		"help": "Sharp mirror reflections on paint, water and wet road, including things out of view. Costs frame rate.",
		"ids": ["off", "half", "full"], "labels": ["Off", "On", "On, full detail"]},
	# Sound
	{"key": "snd_master", "group": "sound", "kind": "percent", "title": "Game volume",
		"help": "Everything Unleashed plays.", "min": 0, "max": 100, "step": 10},
	{"key": "snd_music", "group": "sound", "kind": "percent", "title": "Music",
		"help": "", "min": 0, "max": 100, "step": 10},
	{"key": "snd_effects", "group": "sound", "kind": "percent", "title": "Effects",
		"help": "Tyres, crashes, gadgets.", "min": 0, "max": 100, "step": 10},
	{"key": "snd_engine", "group": "sound", "kind": "percent", "title": "Engines",
		"help": "", "min": 0, "max": 100, "step": 10},
	{"key": "snd_interface", "group": "sound", "kind": "percent", "title": "Menus",
		"help": "", "min": 0, "max": 100, "step": 10},
	{"key": "snd_ui_sounds", "group": "sound", "kind": "bool", "title": "Interface sounds",
		"help": "Clicks and chimes as you move through the menus."},
	# Controls
	{"key": "ctl_steer_sens", "group": "controls", "kind": "percent", "title": "Steering sensitivity",
		"help": "How far the wheels turn for a small push.", "min": 50, "max": 150, "step": 10},
	{"key": "ctl_auto_accel", "group": "controls", "kind": "bool", "title": "Auto accelerate",
		"help": "The car drives itself forward. You steer, brake and drift."},
	{"key": "ctl_tilt", "group": "controls", "kind": "bool", "title": "Tilt to steer",
		"help": "Steer by tilting the phone instead of touching the left side."},
	{"key": "ctl_trigger_curve", "group": "controls", "kind": "choice", "title": "Trigger curve",
		"help": "Progressive gives fine control at the start of the pull.",
		"ids": ["linear", "progressive", "sharp"], "labels": ["Linear", "Progressive", "Sharp"]},
	{"key": "ctl_trigger_dz", "group": "controls", "kind": "percent", "title": "Trigger dead zone",
		"help": "How far a trigger moves before it counts.", "min": 0, "max": 20, "step": 2},
	{"key": "ctl_trigger_travel", "group": "controls", "kind": "percent", "title": "Full power at",
		"help": "How far you pull a trigger for full throttle or brake.", "min": 70, "max": 100, "step": 5},
	{"key": "ctl_skill_side", "group": "controls", "kind": "choice", "title": "Skill button",
		"help": "Which side of the screen the skill button sits on with touch controls.",
		"ids": ["right", "left"], "labels": ["Right", "Left"]},
	# Vibration
	{"key": "hap_vibration", "group": "vibration", "kind": "percent", "title": "Controller rumble",
		"help": "Strength of every rumble.", "min": 0, "max": 100, "step": 10},
	{"key": "hap_haptics", "group": "vibration", "kind": "choice", "title": "Phone haptics",
		"help": "Taps for cells, pickups and takedowns.",
		"ids": ["off", "light", "full"], "labels": ["Off", "Light", "Full"]},
	{"key": "hap_skills", "group": "vibration", "kind": "bool", "title": "Skill haptics",
		"help": "A tap when your skill is ready and when it fires."},
	# Gameplay
	{"key": "cam_view", "group": "gameplay", "kind": "choice", "title": "Camera view",
		"help": "Where the camera sits behind your car. V or the left stick press changes it in a race.",
		"ids": ["far", "near", "bumper"], "labels": ["Far", "Close", "Bumper"]},
	{"key": "cam_fov", "group": "gameplay", "kind": "percent", "unit": "degrees", "title": "Field of view",
		"help": "Widen or narrow the view.", "min": -5, "max": 10, "step": 1},
	{"key": "cam_shake", "group": "gameplay", "kind": "percent", "title": "Camera shake",
		"help": "How much the camera shakes on bumps, boosts and hits.", "min": 0, "max": 100, "step": 10},
	{"key": "cam_reduce_motion", "group": "gameplay", "kind": "bool", "title": "Reduce motion",
		"help": "No camera shake, roll or field of view kicks."},
	{"key": "hud_opacity", "group": "gameplay", "kind": "choice", "title": "Display opacity",
		"help": "How much of the race shows through the race display. Solid puts it on dark plates.",
		"ids": ["light", "standard", "solid"], "labels": ["Light", "Standard", "Solid"]},
	{"key": "gp_crash_camera", "group": "gameplay", "kind": "choice", "title": "Crash camera",
		"help": "Slow motion wrecks and the takedown inset.",
		"ids": ["full", "inset", "off"], "labels": ["Full", "Inset only", "Off"]},
	{"key": "gp_real_damage", "group": "gameplay", "kind": "bool", "title": "Realistic damage",
		"help": "Damage can cost up to 10% top speed until you respawn."},
	{"key": "gp_story_radio", "group": "gameplay", "kind": "choice", "title": "Story radio",
		"help": "The crew chief and the seat holders talking in story missions.",
		"ids": ["all", "before", "off"], "labels": ["On", "Before race only", "Off"]},
]

## Choices that draw nothing different on the phone renderer (Compatibility),
## with the plain reason shown under the graphics rows.
const PHONE_RENDERER_DRAWS_NOTHING := {
	"gfx_aa": ["fxaa"],
	"gfx_textures": ["half"],
	"gfx_shadows": ["medium", "high"],
}
## What such a stored value really draws there (shown and stepped from).
const PHONE_RENDERER_SAME := {
	"gfx_aa": {"fxaa": "off"},
	"gfx_textures": {"half": "full"},
	"gfx_shadows": {"medium": "low", "high": "low"},
}
## Names a choice takes on the phone renderer: it draws no real-time sun
## shadow, only the soft shadow under each car, so Shadows is on or off.
const PHONE_RENDERER_LABELS := {"gfx_shadows": {"low": "On"}}
## Help lines that read differently on the phone renderer.
const PHONE_RENDERER_HELP := {"gfx_shadows": "A soft shadow under each car."}


## A row's help line for this device's renderer.
static func help_for(key: String, c: Dictionary = {}) -> String:
	if c.is_empty():
		c = caps()
	if not bool(c.get("rendering_device", true)) and PHONE_RENDERER_HELP.has(key):
		return str(PHONE_RENDERER_HELP[key])
	return str(row(key).get("help", ""))
const PHONE_RENDERER_NOTE := "This device draws with the phone renderer, so the lighting, reflections and motion blur rows, FXAA, half size textures and the shadow levels are left out: they would change nothing on screen. Shadows there are the soft shadow under each car, on or off."

## Set by tests to pretend to be another device class ("" means detect).
static var force_class := ""
## Set by tests to pretend the device has other capabilities (merged over caps()).
static var force_caps := {}


static func row(key: String) -> Dictionary:
	for r: Dictionary in ROWS:
		if r["key"] == key:
			return r
	return {}


static func keys() -> PackedStringArray:
	var out := PackedStringArray()
	for r: Dictionary in ROWS:
		out.append(r["key"])
	return out


## What this device can do.
static func caps() -> Dictionary:
	var method := RenderingServer.get_current_rendering_method()
	var mobile := OS.has_feature("mobile")
	var refresh := DisplayServer.screen_get_refresh_rate()
	var memory: Dictionary = OS.get_memory_info()
	var c := {
		"desktop": not mobile,
		"forward_plus": method == "forward_plus",
		"rendering_device": method != "gl_compatibility",
		"refresh": refresh if refresh > 0.0 else 60.0,
		"touch": DisplayServer.is_touchscreen_available(),
		"tilt": mobile,
		"phone_haptics": mobile,
		"ram_gb": float(memory.get("physical", 0)) / 1073741824.0,
	}
	# "rt_reflections" (bool) is worked out only when that row is asked about:
	# the first check on a desktop runs a short benchmark.
	c.merge(force_caps, true)
	return c


static func device_class() -> String:
	if not force_class.is_empty():
		return force_class
	var c := caps()
	if c["desktop"]:
		return "desktop"
	return "phone_high" if float(c["ram_gb"]) >= 7.5 and OS.get_processor_count() >= 8 else "phone_low"


## True if this device can use this choice of key.
static func choice_allowed(key: String, id: String, c: Dictionary = {}) -> bool:
	if c.is_empty():
		c = caps()
	if DESKTOP_ONLY.has(key) and id in DESKTOP_ONLY[key]:
		return bool(c["desktop"]) and bool(c["forward_plus"])
	if key == "gfx_fps":
		if id == "unlimited":
			return bool(c["desktop"])
		return float(id) <= float(c["refresh"]) + 1.0
	return true


## True when the renderer in use draws this choice differently from the others
## (the phone renderer has no FXAA and ignores the half size texture bias).
static func renderer_draws(key: String, id: String, c: Dictionary = {}) -> bool:
	if c.is_empty():
		c = caps()
	if bool(c.get("rendering_device", true)):
		return true
	return not (PHONE_RENDERER_DRAWS_NOTHING.has(key) and id in PHONE_RENDERER_DRAWS_NOTHING[key])


## The choices of a "choice" row this device offers: [ids, labels]. With
## offered false, also the ones it may store but does not offer because the
## renderer draws them no differently (a low phone's half textures default).
static func choices(key: String, c: Dictionary = {}, offered: bool = true) -> Array:
	if c.is_empty():
		c = caps()
	var r := row(key)
	var ids: Array = []
	var labels: Array = []
	for i in (r["ids"] as Array).size():
		var id: String = r["ids"][i]
		if choice_allowed(key, id, c) and (not offered or renderer_draws(key, id, c)):
			ids.append(id)
			labels.append(r["labels"][i])
	# A display faster than the listed rates gets its own rate as a choice.
	if key == "gfx_fps":
		var rate := roundi(float(c["refresh"]))
		if rate > 120 and not ids.has(str(rate)):
			ids.insert(ids.size() - (1 if ids.has("unlimited") else 0), str(rate))
			labels.insert(labels.size() - (1 if labels.has("Unlimited") else 0), str(rate))
	return [ids, labels]


## True if the row is shown on this device: it must have something to choose.
static func row_visible(key: String, c: Dictionary = {}) -> bool:
	if c.is_empty():
		c = caps()
	match key:
		"ctl_tilt":
			return bool(c["tilt"])
		"hap_haptics":
			return bool(c["phone_haptics"])
		"gfx_motion_blur":
			return bool(c["rendering_device"])
		"gfx_rt_reflections":
			return rt_supported(c)
	if NOT_YET_READ.has(key):
		return false
	var r := row(key)
	if r.is_empty():
		return false
	if r["kind"] == "choice":
		return (choices(key, c)[0] as Array).size() > 1
	return true


## Rows kept and stored whose reader is not built yet: hidden so nothing is
## offered that does nothing (the touch controls and haptics adopt them).
const NOT_YET_READ: PackedStringArray = ["ctl_skill_side", "hap_skills"]


## True where Ray traced reflections may be offered (render/rt/rt_support.gd's
## check, worked out once a run); tests set force_caps["rt_reflections"].
static func rt_supported(c: Dictionary = {}) -> bool:
	if c.has("rt_reflections"):
		return bool(c["rt_reflections"])
	if not bool(c.get("forward_plus", RenderingServer.get_current_rendering_method() == "forward_plus")):
		return false
	var rt := load(RT_REFLECTIONS) as Script
	return rt != null and bool(rt.call("is_supported"))


## Why Ray traced reflections are not offered here, in plain words ("" when they are).
static func rt_why_not(c: Dictionary = {}) -> String:
	if rt_supported(c):
		return ""
	if c.has("rt_reflections"):
		return String(c.get("rt_why", "Ray traced reflections are not available on this device."))
	var rt := load(RT_REFLECTIONS) as Script
	return String(rt.call("why_not")) if rt != null else "Ray traced reflections are not available on this device."


## Plain lines for the graphics page: what is left out on this renderer and why.
static func unavailable_notes(c: Dictionary = {}) -> Array:
	if c.is_empty():
		c = caps()
	var out: Array = []
	if not bool(c.get("rendering_device", true)):
		out.append(PHONE_RENDERER_NOTE)
	return out


## The rows of a group this device shows, in order.
static func rows_for(group: String, c: Dictionary = {}) -> Array:
	if c.is_empty():
		c = caps()
	var out: Array = []
	for r: Dictionary in ROWS:
		if r["group"] == group and row_visible(r["key"], c):
			out.append(r)
	return out


## The default of every key for a device class (DESIGN.md section 7 table).
static func defaults_for(device: String, c: Dictionary = {}) -> Dictionary:
	if c.is_empty():
		c = caps()
	var phone := device != "desktop"
	var preset := {"phone_low": "low", "phone_high": "medium"}.get(device, "high") as String
	var d := {
		"gfx_preset": preset,
		"gfx_resolution": "auto",
		"gfx_fps": "60" if phone else display_rate_choice(c),
	}
	d.merge(PRESETS[preset], true)
	if device == "phone_low" and float(c["ram_gb"]) < 4.0:
		d["gfx_textures"] = "half"
	var travel := 100
	var curve := "linear"
	var sensitivity := clampf(float(_shared_trigger_sensitivity()), 0.1, 1.0)
	if sensitivity < 0.4:
		curve = "progressive"
	elif sensitivity > 0.6:
		curve = "sharp"
	travel = clampi(roundi((100.0 - (sensitivity - 0.1) / 0.9 * 30.0) / 5.0) * 5, 70, 100)
	d.merge({
		"snd_master": 100, "snd_music": 70, "snd_effects": 80, "snd_engine": 80, "snd_interface": 70,
		"ctl_steer_sens": 100, "ctl_auto_accel": phone, "ctl_tilt": false,
		"ctl_trigger_curve": curve, "ctl_trigger_dz": 6, "ctl_trigger_travel": travel,
		"hap_vibration": 100, "hap_haptics": "full",
		"gp_crash_camera": "full", "gp_real_damage": false,
		"gfx_rt_reflections": "off", "snd_ui_sounds": true, "ctl_skill_side": "right", "hap_skills": true,
		"cam_view": "far", "cam_fov": 0, "cam_shake": 100, "cam_reduce_motion": false, "hud_opacity": "standard", "gp_story_radio": "all",
	}, true)
	# A default this device cannot draw falls to the nearest choice it can.
	for key: String in d:
		d[key] = fit(key, d[key], c)
	return d


static func _shared_trigger_sensitivity() -> float:
	var store: Script = load("res://games/unleashed/scripts/settings_store.gd")
	return float(store.call("trigger_sensitivity"))


## The frame rate choice that matches the display (60 if it does not say).
static func display_rate_choice(c: Dictionary = {}) -> String:
	if c.is_empty():
		c = caps()
	var rate := roundi(float(c["refresh"]))
	var ids: Array = choices("gfx_fps", c)[0]
	var best := "60"
	for id: String in ids:
		if id != "unlimited" and int(id) <= rate and int(id) >= int(best):
			best = id
	return best


## value made valid for key on this device: a choice it cannot use becomes the
## nearest one below it (or the first), a number is clamped to its range.
static func fit(key: String, value: Variant, c: Dictionary = {}) -> Variant:
	var r := row(key)
	if r.is_empty():
		return value
	match String(r["kind"]):
		"bool":
			return bool(value) if typeof(value) in [TYPE_BOOL, TYPE_INT, TYPE_FLOAT] else false
		"percent":
			var n := float(value) if typeof(value) in [TYPE_INT, TYPE_FLOAT] else float(r["min"])
			var step := int(r["step"])
			var stepped := int(r["min"]) + roundi((n - float(r["min"])) / step) * step
			return clampi(stepped, int(r["min"]), int(r["max"]))
	var allowed: Array = choices(key, c, false)[0]
	var text := str(value)
	if typeof(value) == TYPE_FLOAT and is_equal_approx(float(value), roundf(float(value))):
		text = str(int(value))
	if allowed.has(text):
		return text
	var all_ids: Array = r["ids"]
	var at := all_ids.find(text)
	if at >= 0:
		for i in range(at, -1, -1):
			if allowed.has(all_ids[i]):
				return all_ids[i]
	return allowed[0] if not allowed.is_empty() else text


## The offered choice a stored value draws as on this device (the value
## itself when it is offered).
static func shown_value(key: String, value: Variant, c: Dictionary = {}) -> Variant:
	if c.is_empty():
		c = caps()
	var text := str(value)
	if bool(c.get("rendering_device", true)) or not PHONE_RENDERER_SAME.has(key):
		return value
	return (PHONE_RENDERER_SAME[key] as Dictionary).get(text, value)


## The label of a value, for the screen (on this device's renderer).
static func label(key: String, value: Variant, c: Dictionary = {}) -> String:
	var r := row(key)
	if String(r.get("kind", "")) == "choice":
		if c.is_empty():
			c = caps()
		if not bool(c.get("rendering_device", true)) and PHONE_RENDERER_LABELS.has(key):
			var named: Variant = (PHONE_RENDERER_LABELS[key] as Dictionary).get(str(shown_value(key, value, c)))
			if named != null:
				return str(named)
		value = shown_value(key, value, c)
	match String(r.get("kind", "")):
		"bool":
			return "On" if bool(value) else "Off"
		"percent":
			if String(r.get("unit", "percent")) == "degrees":
				var n := int(value)
				return ("+%d°" % n) if n > 0 else ("%d°" % n)
			return "%d%%" % int(value)
		"choice":
			var at := (r["ids"] as Array).find(str(value))
			if at >= 0:
				return r["labels"][at]
			return str(value)
	return str(value)
