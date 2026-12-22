extends RefCounted
## Unleashed's settings: read with get_value(), changed with set_value(). Every
## change is checked against schema.gd, stored at once through
## scripts/settings_store.gd (the launcher's kit/game_settings.gd when present,
## else a file of the same shape), and put into effect: graphics through
## graphics_apply.gd, sound volumes on the audio buses.
##
## Other slices read settings here, by path:
##   const Settings := preload("res://games/unleashed/settings/settings.gd")
##   var dz := int(Settings.get_value("ctl_trigger_dz")) / 100.0
##   Settings.changed().connect(func(key, value): ...)
##
## Picking a preset sets the graphics rows it covers; changing one of those rows
## by hand makes the preset Custom (or the preset it now matches).

const Schema := preload("res://games/unleashed/settings/schema.gd")
const Store := preload("res://games/unleashed/scripts/settings_store.gd")
const GraphicsApply := preload("res://games/unleashed/settings/graphics_apply.gd")
const Notifier := preload("res://games/unleashed/settings/settings_notifier.gd")
const STORY := "res://games/unleashed/story/story.gd"

## The prototype's keys (stored as "graphics_<name>"), read once as fallbacks.
const OLD_PREFIX := "graphics_"

static var _values := {}
static var _loaded := false
static var _notifier: Object = null


## The emitter of changed(key, value), made on first use.
static func notifier() -> Object:
	if _notifier == null:
		_notifier = Notifier.new()
	return _notifier


## The changed(key: String, value: Variant) signal.
static func changed() -> Signal:
	return notifier().changed


## Reads every key (stored value, else the prototype's old key, else the
## device default), made valid for this device.
static func load_all() -> void:
	_values = {}
	var defaults := Schema.defaults_for(Schema.device_class())
	var old := _old_values()
	for key: String in Schema.keys():
		var fallback: Variant = old.get(key, defaults[key])
		var stored: Variant = Store.get_value(key, fallback)
		_values[key] = Schema.fit(key, stored, {})
	_loaded = true


static func _ensure() -> void:
	if not _loaded:
		load_all()


## Forgets the values in memory; the next read loads them again.
static func reload() -> void:
	_loaded = false
	_values = {}


static func get_value(key: String) -> Variant:
	_ensure()
	return _values.get(key)


static func all() -> Dictionary:
	_ensure()
	return _values.duplicate()


## Changes one setting: checks it, stores it, applies it. Returns the value kept.
static func set_value(key: String, value: Variant) -> Variant:
	_ensure()
	if not _values.has(key):
		push_warning("unleashed settings: unknown key " + key)
		return null
	var clean: Variant = Schema.fit(key, value, {})
	_put(key, clean)
	if key == "gfx_preset" and Schema.PRESETS.has(clean):
		var preset: Dictionary = Schema.PRESETS[clean]
		for k: String in preset:
			var v: Variant = preset[k]
			if k == "gfx_textures" and float(Schema.caps()["ram_gb"]) < 4.0 and Schema.device_class() == "phone_low":
				v = "half"
			_put(k, Schema.fit(k, v, {}))
	elif key in Schema.PRESET_KEYS:
		_put("gfx_preset", matching_preset())
	apply()
	return clean


static func _put(key: String, value: Variant) -> void:
	var before: Variant = _values.get(key)
	_values[key] = value
	Store.set_value(key, value)
	if typeof(before) != typeof(value) or before != value:
		notifier().changed.emit(key, value)


## The preset the current graphics rows equal, or "custom".
static func matching_preset() -> String:
	for preset: String in ["low", "medium", "high", "ultra"]:
		if not Schema.choice_allowed("gfx_preset", preset, Schema.caps()):
			continue
		var same := true
		for k: String in Schema.PRESET_KEYS:
			if Schema.fit(k, Schema.PRESETS[preset][k], {}) != _values.get(k):
				same = false
				break
		if same:
			return preset
	return "custom"


## Story radio (gp_story_radio: "all", "before" or "off") lives in the story's
## own progress too (story/story.gd set_radio_mode): this hands it over. The
## game calls it when it starts and the settings screen when the row changes
## (set_value itself never touches the story, so tests can step every key).
## story: a story/story.gd instance, else the shared one when the story is in the pack.
static func sync_story_radio(story: Object = null) -> void:
	if story == null:
		if not ResourceLoader.exists(STORY):
			return
		story = (load(STORY) as Script).call("shared")
	if story == null or not story.has_method("set_radio_mode"):
		return
	var mode := str(get_value("gp_story_radio"))
	if story.has_method("radio_mode") and str(story.call("radio_mode")) == mode:
		return
	story.call("set_radio_mode", mode)


## Puts every value back to this device's defaults (and stores them).
static func reset_to_defaults(group: String = "") -> void:
	_ensure()
	var defaults := Schema.defaults_for(Schema.device_class())
	for key: String in Schema.keys():
		if group.is_empty() or Schema.row(key)["group"] == group:
			_put(key, defaults[key])
	apply()


## Puts everything into effect: graphics on the registered scene, volumes on the buses.
static func apply() -> void:
	_ensure()
	GraphicsApply.apply(_values)
	apply_audio()


## Volumes: "Game volume" scales the launcher's master volume on the Master bus;
## the Music, Effects, Engine and Interface buses (made by the sound slice) get theirs.
static func apply_audio() -> void:
	var launcher_master := float(Store.shared("master_volume")) if Store.shared("master_volume") != null else 1.0
	var game := float(_values.get("snd_master", 100)) / 100.0
	_set_bus("Master", launcher_master * game)
	for pair: Array in [["Music", "snd_music"], ["Effects", "snd_effects"], ["Engine", "snd_engine"], ["Interface", "snd_interface"]]:
		_set_bus(pair[0], float(_values.get(pair[1], 100)) / 100.0)


static func _set_bus(bus_name: String, linear: float) -> void:
	var i := AudioServer.get_bus_index(bus_name)
	if i < 0:
		return
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(linear, 0.0001)))
	AudioServer.set_bus_mute(i, linear <= 0.0)


## The prototype's graphics keys, translated to the new ones.
static func _old_values() -> Dictionary:
	var out := {}
	var quality: Variant = Store.get_value(OLD_PREFIX + "quality", null)
	if quality != null and Schema.PRESETS.has(str(quality)):
		out["gfx_preset"] = str(quality)
		out.merge(Schema.PRESETS[str(quality)], true)
	var scale: Variant = Store.get_value(OLD_PREFIX + "resolution_scale", null)
	if typeof(scale) == TYPE_STRING and scale == "auto":
		out["gfx_resolution"] = "auto"
	elif typeof(scale) in [TYPE_INT, TYPE_FLOAT]:
		var best := "100"
		for id: String in ["50", "60", "70", "80", "90", "100", "125", "150", "200"]:
			if absf(float(id) / 100.0 - float(scale)) < absf(float(best) / 100.0 - float(scale)):
				best = id
		out["gfx_resolution"] = best
	var shadows: Variant = Store.get_value(OLD_PREFIX + "shadows", null)
	if typeof(shadows) == TYPE_BOOL and not shadows:
		out["gfx_shadows"] = "off"
	var aa: Variant = Store.get_value(OLD_PREFIX + "anti_aliasing", null)
	if typeof(aa) == TYPE_STRING and aa in ["off", "fxaa", "msaa2", "msaa4"]:
		out["gfx_aa"] = aa
	var fps: Variant = Store.get_value(OLD_PREFIX + "fps_cap", null)
	if typeof(fps) in [TYPE_INT, TYPE_FLOAT]:
		out["gfx_fps"] = "unlimited" if int(fps) == 0 else str(int(fps))
	if out.has("gfx_preset"):
		var preset: Dictionary = Schema.PRESETS[out["gfx_preset"]]
		for k: String in Schema.PRESET_KEYS:
			if out.get(k, preset[k]) != preset[k]:
				out["gfx_preset"] = "custom"
				break
	return out


## Frees the change notifier (on leaving the game) and forgets the values.
static func shutdown() -> void:
	if _notifier != null:
		_notifier.free()
		_notifier = null
	reload()
