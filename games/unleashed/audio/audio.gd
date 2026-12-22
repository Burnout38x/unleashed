extends Node
## Unleashed's sound: one node the game adds when it starts and frees when it leaves.
##
## On entering the tree it makes the buses Music, Effects, Engine and Interface
## under Master (only those that are missing), applies the volume settings, and
## listens to the event bus (core/events.gd). On leaving it stops every sound,
## removes exactly the buses it made and puts back the volume and mute of the
## buses it found, so the launcher's bus layout is as it was.
##
## Use (no autoloads and no class_name):
##   const Audio := preload("res://games/unleashed/audio/audio.gd")
##   var audio: Node = Audio.new()
##   add_child(audio)                       # once, when the game starts
##   Audio.find(get_tree()).ui("select")    # from any menu
##
## Engines (the car slice calls these; ids are "p1" to "p4" or a driver id):
##   register_car(id, node3d, is_hover, roster_car_id = "")   # roster id picks the engine character
##   set_car_state(id, rev_ratio, throttle, speed_ratio, slide_ratio, airborne)   # every physics step
##   set_car_surface(id, "tarmac" | "gravel" | "wet")   # when the ground under the wheels changes
##   set_car_scrape(id, 0..1)   # wall slide amount, 0 when clear of the wall
##   unregister_car(id)
## Engine characters come from engine_characters.json (roster id to perf, heavy, elec or hover);
## each roster car also has a tune there: the recorded set it plays and its own rev or pitch range.
## Music: music("race" | "menu" | "off"), set_intensity(0..1), music_track() (the playing
## song's id, title and genre), music_next() (skip to another song of the mode).
## Ambience (the track calls these):
##   ambience("saltline" | "city" | "crowd" | "pit" | "startline" | "off")   # one bed, crossfaded
##   add_ambience_emitter(name, position, radius) -> id   # a positional loop, heard within radius
##   remove_ambience_emitter(id), clear_ambience(), cheer(at = null)
## Everything else is played from the event bus; play(name, at) plays any sound
## by name, at a Vector3 or a Node3D for a positional sound, or flat with no at.

const Events := preload("res://games/unleashed/core/events.gd")
const Settings := preload("res://games/unleashed/settings/settings.gd")
const Schema := preload("res://games/unleashed/settings/schema.gd")

const GROUP := "unleashed_audio"
const DIR := "res://games/unleashed/audio/"
const BUSES := ["Music", "Effects", "Engine", "Interface"]

## Voice caps and audible engines by platform (DESIGN.md section 8).
const CAPS := {"phone": {"voices": 24, "engines": 4}, "desktop": {"voices": 48, "engines": 8}}

## Interface sound names (match the menu words: move, select, back, error, purchase, reward).
const UI_NAMES := ["move", "select", "back", "error", "purchase", "reward"]

## The ten enabled skills of skills/skills.json; each has tell_<id> (0.2 s) and fx_<id>.
const SKILLS := ["afterglow", "late_apex", "phase_step", "bulwark", "overdrive", "updraft",
		"echo_charge", "ion_lance", "ghostline", "slingshot"]

## Loops (OGG, looping). Everything else in sounds/ is a one shot WAV.
## Engine sets (third pass): five on load layers and the off load loops of each set
## (perf has no prefix; flat4 and v8hi have no overrun_low recording).
const LOOPS := ["eng_idle", "eng_low", "eng_mid", "eng_upper", "eng_high", "eng_overrun", "eng_overrun_low",
		"eng_heavy_idle", "eng_heavy_low", "eng_heavy_mid", "eng_heavy_upper", "eng_heavy_high",
		"eng_heavy_overrun", "eng_heavy_overrun_low",
		"eng_elec_idle", "eng_elec_low", "eng_elec_mid", "eng_elec_upper", "eng_elec_high",
		"eng_elec_overrun", "eng_elec_overrun_low",
		"eng_flat4_idle", "eng_flat4_low", "eng_flat4_mid", "eng_flat4_upper", "eng_flat4_high", "eng_flat4_overrun",
		"eng_v8hi_idle", "eng_v8hi_low", "eng_v8hi_mid", "eng_v8hi_upper", "eng_v8hi_high", "eng_v8hi_overrun",
		"hover_turbine", "hover_whine", "hover_hum", "hover_mantis_turbine", "hover_mantis_whine",
		"hover_halo_turbine", "hover_halo_whine", "hover_zenith_turbine", "hover_zenith_whine",
		"tyre_squeal", "air_shear", "tyre_squeal_light", "tyre_squeal_heavy", "road_tarmac", "road_gravel", "wind_rush", "scrape_loop",
		"amb_saltline", "amb_city", "amb_crowd", "amb_pit", "amb_startline", "amb_machinery", "amb_gulls"]

## Ambience loops (OGG in ambience/, on the Effects bus). Beds play flat, one at a time;
## any of them may also be placed as a positional emitter.
const AMBIENCE := ["amb_saltline", "amb_city", "amb_crowd", "amb_pit", "amb_startline", "amb_machinery", "amb_gulls"]
const AMB_FADE := 1.5  # seconds a bed takes to cross into the next
const AMB_BED_DB := -3.0

## Engine characters by roster car id (see engine_characters.json).
const CHARACTERS_PATH := "res://games/unleashed/audio/engine_characters.json"

## Tyre squeal steps by slide amount: light, mid, heavy (two neighbours crossfade).
const SQUEALS := ["tyre_squeal_light", "tyre_squeal", "tyre_squeal_heavy"]
const SQUEAL_AT := [0.25, 0.55, 0.85]
## Loops only the listener's own car plays (the nearest car): road roll and wind.
const OWN_LOOPS := ["road_tarmac", "road_gravel", "wind_rush"]
## Songs: listed in manifest.json "songs" (id, name, title, genre, file, seconds, plays:
## "menu" or "race"), so a song is added or removed by data alone. MUSIC holds their
## manifest names (music/<name>.ogg, imported as loops).
const MANIFEST_PATH := "res://games/unleashed/audio/manifest.json"
static var SONGS: Array = _load_songs()
static var MUSIC: Array = SONGS.map(func(s: Dictionary) -> String: return str(s["name"]))
## Seconds two songs overlap when one hands over to the next.
const SONG_XFADE := 2.5
## How far the intensity value lifts the playing song: gain (linear, at intensity 0) and the
## race filter opening (Hz at intensity 1; Unleash still opens it fully).
const INTENSITY_FLOOR := 0.84
const FILTER_LIFT := 5400.0

## Priority of one shots: a full pool drops the lowest priority voice first,
## then the furthest, then the oldest. A new sound below every playing one is dropped.
const PRIORITY := {
	"contact_light": 2, "contact_mid": 4, "contact_heavy": 6, "near_miss": 4, "slipstream_on": 3,
	"gadget_pick": 5, "gadget_used": 5, "gadget_hit": 6, "boost_on": 5, "drift_clean": 6, "place_gain": 3,
	"chime_1": 8, "chime_2": 8, "chime_3": 8, "unleash_drop": 9, "unleash_end": 6,
	"takedown_crunch": 9, "takedown_sting": 10, "wreck": 9, "respawn": 6, "knockout_warn": 9,
	"eliminated": 9, "count_tick": 10, "count_go": 10, "lap": 8, "finish": 10, "rival": 7, "coin": 4,
	"skill_ready": 6, "lance_warn": 9, "level_up": 8, "odyssey": 7, "objective": 7, "result": 8,
	"bump_metal": 3, "crash_metal": 8, "glass_break": 7, "gravel_spray": 3, "crowd_cheer": 6,
}

## Which sounds each bus signal plays (the test checks every signal is here or in SILENT).
const EVENT_SOUNDS := {
	"race_state": ["count_tick", "count_go", "crowd_cheer"],
	"lap": ["lap"],
	"position_changed": ["place_gain"],
	"drift_started": ["tyre_squeal"],
	"drift_ended": ["drift_clean"],
	"cell_filled": ["chime_1", "chime_2", "chime_3"],
	"boost": ["boost_on"],
	"unleash": ["unleash_drop", "unleash_end"],
	"near_miss": ["near_miss"],
	"slipstream": ["slipstream_on"],
	"contact": ["contact_light", "contact_mid", "contact_heavy", "bump_metal", "crash_metal"],
	"takedown": ["takedown_crunch", "takedown_sting", "crash_metal"],
	"wreck": ["wreck", "crash_metal", "glass_break"],
	"respawned": ["respawn"],
	"gadget_picked": ["gadget_pick"],
	"gadget_used": ["gadget_used"],
	"gadget_hit": ["gadget_hit"],
	"knockout_warning": ["knockout_warn"],
	"eliminated": ["eliminated"],
	"finished": ["finish", "crowd_cheer"],
	"rival_named": ["rival"],
	"wallet_changed": ["coin"],
	"skill_used": ["tell_*", "fx_*"],
	"skill_ready": ["skill_ready"],
	"skill_mark": ["lance_warn"],
	"event_result": ["result"],
	"grudge_settled": ["takedown_sting"],
	"mastery_level": ["level_up"],
	"car_granted": ["ui_reward"],
	"trial_completed": ["ui_reward"],
	"odyssey_window": ["odyssey"],
	"objective": ["objective"],
	"mission_result": ["result"],
}
## Signals that play nothing on purpose, with the reason.
const SILENT := {"control_changed": "a slot changing hands between human, AI and remote has no sound of its own"}

## Engine layer slots: five on load loops crossfaded by revs (each car's set fills them,
## see engine_characters.json), and two off load slots. The fallbacks below are only
## used when the character file is missing: the perf set's frequencies.
const LAYERS := ["eng_idle", "eng_low", "eng_mid", "eng_upper", "eng_high"]
const OVERRUNS := ["eng_overrun", "eng_overrun_low"]
const LAYER_HZ := [27.08, 34.62, 53.63, 86.56, 136.33]
const REV_HZ := [27.0, 140.0]
## Where two neighbouring layers crossfade: the middle tenth of the gap between them
## (in octaves), so each recording plays close to the revs it was recorded at.
const LAYER_ZONE := 0.45
## Hover drive slots: a main whine (the slot keeps its first pass name), a higher whine, a hum.
const HOVER_SLOTS := ["hover_turbine", "hover_whine", "hover_hum"]

## Music filter: closed a little in the race, fully open while a human Unleash is on.
const FILTER_CLOSED := 3800.0
const FILTER_OPEN := 20500.0
const DUCK_DB := -9.0

static var force_platform := ""

var platform := "desktop"
var cap := 48
var engine_cap := 8

var _made_buses: Array[String] = []
var _found_state := {}
var _streams := {}
var _voices: Array = []
var _cars := {}
var _listener: Node3D = null
var _listener_point := Vector3.ZERO
var _music_mode := "off"
var _music_players := {}  # "a" and "b": the playing song and the one fading out
var _song := {}  # the playing song's entry of SONGS, or {}
var _song_slot := "a"
var _song_t := 0.0  # seconds into the playing song
var _last_race_song := ""
var _resume := {}  # {"id", "t"}: the race song stop_all cut off (a pause), played on from there
var _intensity := 0.0
var _intensity_shown := 0.0
var _unleash_humans := {}
var _filter_cut := FILTER_CLOSED
var _duck_left := 0.0
var _duck_db := 0.0
var _places := {}
var _cells := {}
var _countdown_left: Array = []
var _go_pending := false
var _race_state := ""
var _delayed: Array = []
var _objective_state := {}
var _connected: Array = []
var _bus_obj: Object = null
var _amb_bed := ""
var _amb_players := {}  # bed name -> AudioStreamPlayer (fading in or out)
var _emitters := {}  # id -> AudioStreamPlayer3D
var _next_emitter := 1

static var _characters := {}


class Voice extends RefCounted:
	var flat: AudioStreamPlayer
	var pos: AudioStreamPlayer3D
	var name := ""
	var prio := 0
	var started := 0
	var base_db := 0.0
	var fade := -1.0  # releasing: gain left, 1 to 0
	var pending := {}

	func player() -> Node:
		return pos if pos.playing else flat

	func busy() -> bool:
		return flat.playing or pos.playing or fade >= 0.0 or not pending.is_empty()

	func stop() -> void:
		flat.stop()
		pos.stop()
		fade = -1.0
		pending = {}
		name = ""


## The sound node in the tree, or null.
static func find(tree: SceneTree) -> Node:
	if tree == null:
		return null
	return tree.get_first_node_in_group(GROUP)


func _init() -> void:
	name = "UnleashedAudio"
	process_mode = Node.PROCESS_MODE_ALWAYS


func _enter_tree() -> void:
	add_to_group(GROUP)
	_pick_platform()
	_make_buses()
	Settings.get_value("snd_master")  # loads the stored volumes if nothing has yet
	Settings.apply_audio()
	_make_pool()
	_make_music_players()
	_connect_bus()


func _exit_tree() -> void:
	stop_all()
	_disconnect_bus()
	for c: Node in get_children():
		remove_child(c)
		c.free()
	_voices.clear()
	_music_players.clear()
	_cars.clear()
	_amb_players.clear()
	_emitters.clear()
	_amb_bed = ""
	_remove_buses()


func _process(delta: float) -> void:
	update(delta)


# ---------------------------------------------------------------- platform

func _pick_platform() -> void:
	var p := force_platform
	if p.is_empty():
		p = "desktop" if Schema.device_class() == "desktop" else "phone"
	platform = p
	cap = int(CAPS[p]["voices"])
	engine_cap = int(CAPS[p]["engines"])


# ---------------------------------------------------------------- buses

func _make_buses() -> void:
	_found_state.clear()
	for i in AudioServer.bus_count:
		var n := AudioServer.get_bus_name(i)
		_found_state[n] = [AudioServer.get_bus_volume_db(i), AudioServer.is_bus_mute(i)]
	_made_buses.clear()
	for b: String in BUSES:
		if AudioServer.get_bus_index(b) >= 0:
			continue
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, b)
		AudioServer.set_bus_send(i, "Master")
		_made_buses.append(b)
	var mi := AudioServer.get_bus_index("Music")
	if mi >= 0 and "Music" in _made_buses:
		var lp := AudioEffectLowPassFilter.new()
		lp.cutoff_hz = FILTER_OPEN
		AudioServer.add_bus_effect(mi, lp)
		AudioServer.add_bus_effect(mi, AudioEffectAmplify.new())


func _remove_buses() -> void:
	for b: String in _made_buses:
		var i := AudioServer.get_bus_index(b)
		if i > 0:
			AudioServer.remove_bus(i)
	_made_buses.clear()
	for n: String in _found_state:
		var i := AudioServer.get_bus_index(n)
		if i >= 0:
			AudioServer.set_bus_volume_db(i, float(_found_state[n][0]))
			AudioServer.set_bus_mute(i, bool(_found_state[n][1]))


## The buses this node made (removed again on exit).
func made_buses() -> Array[String]:
	return _made_buses.duplicate()


func _bus_for(sound: String) -> String:
	if sound.begins_with("ui_"):
		return "Interface"
	if sound.begins_with("music_"):
		return "Music"
	if sound in AMBIENCE:
		return "Effects"
	if sound in LOOPS:
		return "Engine"
	return "Effects"


# ---------------------------------------------------------------- streams

## Path of a sound by name.
static func path_of(sound: String) -> String:
	if sound in MUSIC:
		return DIR + "music/" + sound + ".ogg"
	if sound in AMBIENCE:
		return DIR + "ambience/" + sound + ".ogg"
	if sound in LOOPS:
		return DIR + "sounds/" + sound + ".ogg"
	return DIR + "sounds/" + sound + ".wav"


## The stream of a sound (cached). Loops come back marked to loop.
func stream(sound: String) -> AudioStream:
	if _streams.has(sound):
		return _streams[sound]
	var p := path_of(sound)
	var s: AudioStream = null
	if ResourceLoader.exists(p):
		s = load(p) as AudioStream
	elif FileAccess.file_exists(p):
		var abs_path := ProjectSettings.globalize_path(p)
		s = AudioStreamOggVorbis.load_from_file(abs_path) if p.ends_with(".ogg") else AudioStreamWAV.load_from_file(abs_path)
	if s is AudioStreamOggVorbis and (sound in LOOPS or sound in MUSIC):
		(s as AudioStreamOggVorbis).loop = true
	_streams[sound] = s
	return s


# ---------------------------------------------------------------- voices

func _make_pool() -> void:
	_voices.clear()
	for i in cap:
		var v := Voice.new()
		v.flat = AudioStreamPlayer.new()
		v.pos = AudioStreamPlayer3D.new()
		v.pos.unit_size = 12.0
		v.pos.max_distance = 300.0
		v.pos.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		v.flat.finished.connect(_on_voice_finished.bind(v))
		v.pos.finished.connect(_on_voice_finished.bind(v))
		add_child(v.flat)
		add_child(v.pos)
		_voices.append(v)


func _on_voice_finished(v: Voice) -> void:
	if v.fade < 0.0 and v.pending.is_empty():
		v.name = ""


## Plays a one shot. at: null (flat), a Vector3 or a Node3D (positional).
## Returns false when the voice cap dropped it.
func play(sound: String, at: Variant = null, volume_db := 0.0, pitch := 1.0, priority := -1) -> bool:
	var s := stream(sound)
	if s == null:
		return false
	var prio := priority if priority >= 0 else int(PRIORITY.get(sound, 10 if sound.begins_with("ui_") else 5))
	var where: Variant = at
	if at is Node3D:
		where = (at as Node3D).global_position if (at as Node3D).is_inside_tree() else null
	var req := {"sound": sound, "at": where, "db": volume_db, "pitch": pitch, "prio": prio}
	if voices_playing() < cap:
		for v: Voice in _voices:
			if not v.busy():
				_start(v, req)
				return true
	var victim: Voice = _victim(prio)
	if victim == null:
		return false
	victim.fade = 1.0
	victim.pending = req
	return true


func _victim(prio: int) -> Voice:
	var best: Voice = null
	var here := listener_position()
	var best_key := []
	for v: Voice in _voices:
		if not v.busy() or v.fade >= 0.0:
			continue
		var d := 0.0
		if v.pos.playing:
			d = here.distance_to(v.pos.global_position) if v.pos.is_inside_tree() else 0.0
		var key := [v.prio, -d, v.started]
		if best == null or key < best_key:
			best = v
			best_key = key
	if best == null or best.prio > prio:
		return null
	return best


func _start(v: Voice, req: Dictionary) -> void:
	var sound: String = req["sound"]
	v.name = sound
	v.prio = int(req["prio"])
	v.started = Time.get_ticks_usec()
	v.base_db = float(req["db"])
	v.fade = -1.0
	v.pending = {}
	var bus := _bus_for(sound)
	if req["at"] is Vector3:
		v.pos.stream = stream(sound)
		v.pos.bus = bus
		v.pos.volume_db = v.base_db
		v.pos.pitch_scale = float(req["pitch"])
		v.pos.global_position = req["at"]
		v.pos.play()
	else:
		v.flat.stream = stream(sound)
		v.flat.bus = bus
		v.flat.volume_db = v.base_db
		v.flat.pitch_scale = float(req["pitch"])
		v.flat.play()


## Voices sounding now: one shots (including ones fading out), engine loops and ambience.
func voices_playing() -> int:
	var n := 0
	for v: Voice in _voices:
		if v.busy():
			n += 1
	return n + engine_voices_playing() + ambience_voices_playing()


## Names of the one shots sounding now.
func playing_names() -> Array:
	var out := []
	for v: Voice in _voices:
		if v.busy():
			out.append(v.name)
	return out


func _update_voices(delta: float) -> void:
	for v: Voice in _voices:
		if v.fade < 0.0:
			continue
		v.fade -= delta / 0.03  # a 30 ms fade, so a stolen voice never clicks
		if v.fade <= 0.0:
			var req: Dictionary = v.pending
			v.flat.stop()
			v.pos.stop()
			v.fade = -1.0
			v.pending = {}
			v.name = ""
			if not req.is_empty():
				_start(v, req)
		else:
			var p: Node = v.player()
			p.set("volume_db", v.base_db + linear_to_db(maxf(v.fade, 0.0001)))


# ---------------------------------------------------------------- interface

## Plays an interface sound: move, select, back, error, purchase or reward.
func ui(sound_name: String) -> bool:
	var n := sound_name.trim_prefix("ui_")
	if not n in UI_NAMES:
		push_warning("Unleashed audio: no interface sound '%s'" % sound_name)
		return false
	return play("ui_" + n)


# ---------------------------------------------------------------- listener

## The node the engines and positional sounds are heard from (else the active camera).
func set_listener(node: Node3D) -> void:
	_listener = node


## A fixed listening point, used when there is no listener node and no camera.
func set_listener_position(p: Vector3) -> void:
	_listener_point = p


func listener_position() -> Vector3:
	if is_instance_valid(_listener) and _listener.is_inside_tree():
		return _listener.global_position
	var vp := get_viewport()
	var cam := vp.get_camera_3d() if vp != null else null
	if cam != null:
		return cam.global_position
	return _listener_point


# ---------------------------------------------------------------- engines

## The engine character data (engine_characters.json), read once.
static func characters() -> Dictionary:
	if _characters.is_empty():
		var txt := FileAccess.get_file_as_string(CHARACTERS_PATH)
		var doc: Variant = JSON.parse_string(txt) if not txt.is_empty() else null
		_characters = doc if doc is Dictionary else {"default": "perf", "characters": {}, "cars": {}}
	return _characters


## The engine character of a roster car id ("perf", "heavy", "elec" or "hover"); unknown ids get the default.
static func character_for(roster_car_id: String) -> String:
	var doc := characters()
	return str((doc.get("cars", {}) as Dictionary).get(roster_car_id, doc.get("default", "perf")))


## Layer streams, their frequencies and the rev range of a character (the perf layers when unknown).
static func character_data(character: String) -> Dictionary:
	var chars: Dictionary = characters().get("characters", {})
	var c: Dictionary = chars.get(character, {})
	if c.is_empty() or bool(c.get("hover", false)):
		c = chars.get("perf", {})
	if c.is_empty():
		return {"layers": LAYERS, "layer_hz": LAYER_HZ, "overrun": "eng_overrun", "overrun_hz": 131.8,
				"overrun_low": "eng_overrun_low", "overrun_low_hz": 104.55, "rev_hz": REV_HZ}
	return c


## The hover drive set of the default hover character (its turbine, whine and hum loops).
static func hover_data() -> Dictionary:
	var c: Dictionary = characters().get("characters", {}).get("hover", {})
	if not c.has("turbine"):
		return {"turbine": "hover_turbine", "turbine_hz": 554.5, "whine": "hover_whine", "whine_hz": 699.8,
				"hum": "hover_hum", "pitch": [0.85, 1.15], "whine_pitch": [0.85, 1.15], "hover": true}
	return c


## What one roster car plays: its character's set, or the set its tune names, with the
## car's own rev range (or hover pitch range) and mix. Unknown ids get the default.
static func car_data(roster_car_id: String, is_hover: bool) -> Dictionary:
	var doc := characters()
	var character := "hover" if is_hover else character_for(roster_car_id)
	if character == "hover" and not is_hover:
		character = str(doc.get("default", "perf"))
	var tune: Dictionary = (doc.get("tunes", {}) as Dictionary).get(roster_car_id, {})
	var set_name := str(tune.get("set", ""))
	var base: Dictionary = hover_data() if is_hover else character_data(character)
	var used := character
	if not set_name.is_empty():
		var s: Dictionary = (doc.get("sets", {}) as Dictionary).get(set_name, {})
		if not s.is_empty() and bool(s.get("hover", false)) == is_hover:
			base = s
			used = set_name
	var out := base.duplicate()
	out["character"] = character
	out["set"] = used
	if tune.has("rev_hz") and not is_hover:
		out["rev_hz"] = tune["rev_hz"]
	if tune.has("pitch") and is_hover:
		out["pitch"] = tune["pitch"]
	out["overrun_gain"] = float(tune.get("overrun_gain", 0.8))
	out["whine_gain"] = float(tune.get("whine_gain", 0.8))
	return out


## Starts the engine sound of a car. is_hover: the electric hover drive (whines and hum)
## instead of engine layers. roster_car_id (optional): the roster id (blade, bruiser ...)
## that picks the engine character, the set and the car's own tune.
func register_car(id: String, node: Node3D, is_hover: bool, roster_car_id := "") -> void:
	if _cars.has(id):
		unregister_car(id)
	var data := car_data(roster_car_id, is_hover)
	var character := str(data["character"])
	var rec := {"node": node, "hover": is_hover, "rev": 0.0, "throttle": 0.0, "speed": 0.0, "slide": 0.0,
			"air": false, "drift": false, "presence": 0.0, "players": {}, "character": character, "data": data,
			"surface": "tarmac", "scrape": 0.0}
	var names: Array = HOVER_SLOTS + ["air_shear", "wind_rush", "scrape_loop"] if is_hover \
			else LAYERS + OVERRUNS + SQUEALS + ["scrape_loop"] + OWN_LOOPS
	for n: String in names:
		var p := AudioStreamPlayer3D.new()
		# the slot keeps its first pass name; its stream is the car's recording for that slot
		var s := n
		var li := LAYERS.find(n)
		if li >= 0:
			s = str((data["layers"] as Array)[li])
		elif n == "eng_overrun":
			s = str(data.get("overrun", ""))
		elif n == "eng_overrun_low":
			s = str(data.get("overrun_low", ""))
		elif n == "hover_turbine":
			s = str(data.get("turbine", n))
		elif n == "hover_whine":
			s = str(data.get("whine", n))
		elif n == "hover_hum":
			s = str(data.get("hum", n))
		p.stream = stream(s) if not s.is_empty() else null
		p.bus = "Engine"
		p.unit_size = 10.0
		p.max_distance = 250.0
		p.volume_db = -80.0
		add_child(p)
		rec["players"][n] = p
	_cars[id] = rec


## Every physics step: rev_ratio 0..1, throttle 0..1, speed_ratio 0..1 of top speed,
## slide_ratio 0..1 (0 gripping, 1 full slide), airborne true when no wheel or pad holds.
func set_car_state(id: String, rev_ratio: float, throttle: float, speed_ratio: float, slide_ratio: float, airborne: bool) -> void:
	var rec: Dictionary = _cars.get(id, {})
	if rec.is_empty():
		return
	rec["rev"] = clampf(rev_ratio, 0.0, 1.0)
	rec["throttle"] = clampf(throttle, 0.0, 1.0)
	rec["speed"] = clampf(speed_ratio, 0.0, 1.0)
	rec["slide"] = clampf(slide_ratio, 0.0, 1.0)
	rec["air"] = airborne


## The ground under a car: "tarmac", "gravel" or "wet" (wet plays as tarmac with more hiss).
## Going onto gravel at speed throws a spray of stones.
func set_car_surface(id: String, surface: String) -> void:
	var rec: Dictionary = _cars.get(id, {})
	if rec.is_empty():
		return
	var s := surface if surface in ["tarmac", "gravel", "wet"] else "tarmac"
	if s == "gravel" and rec["surface"] != "gravel" and float(rec["speed"]) > 0.2 and not rec["hover"]:
		play("gravel_spray", _car_at(id), -4.0 if is_human(id) else -8.0)
	rec["surface"] = s


## How hard a car slides along a wall, 0..1 (0 when clear of it): the metal scrape loop.
func set_car_scrape(id: String, amount: float) -> void:
	var rec: Dictionary = _cars.get(id, {})
	if not rec.is_empty():
		rec["scrape"] = clampf(amount, 0.0, 1.0)


## The character a registered car plays ("perf", "heavy", "elec" or "hover"), or "".
func car_character(id: String) -> String:
	return str(_cars.get(id, {}).get("character", ""))


func unregister_car(id: String) -> void:
	var rec: Dictionary = _cars.get(id, {})
	if rec.is_empty():
		return
	for p: AudioStreamPlayer3D in rec["players"].values():
		p.stop()
		remove_child(p)
		p.free()
	_cars.erase(id)


## Ids of cars whose engines are sounding now.
func engines_audible() -> Array:
	var out := []
	for id: String in _cars:
		for p: AudioStreamPlayer3D in _cars[id]["players"].values():
			if p.playing:
				out.append(id)
				break
	return out


func engine_voices_playing() -> int:
	var n := 0
	for id: String in _cars:
		for p: AudioStreamPlayer3D in _cars[id]["players"].values():
			if p.playing:
				n += 1
	return n


## The ids of the nearest cars that may sound (engine_cap of them).
func nearest_cars() -> Array:
	var here := listener_position()
	var ids := []
	for id: String in _cars:
		var node: Node3D = _cars[id]["node"]
		if is_instance_valid(node) and node.is_inside_tree():
			ids.append([here.distance_squared_to(node.global_position), id])
	ids.sort()
	var out := []
	for i in mini(engine_cap, ids.size()):
		out.append(ids[i][1])
	return out


func _update_engines(delta: float) -> void:
	var near := nearest_cars()
	var own: String = near[0] if not near.is_empty() else ""
	for id: String in _cars:
		var rec: Dictionary = _cars[id]
		var node: Node3D = rec["node"]
		var target := 1.0 if id in near else 0.0
		rec["presence"] = move_toward(float(rec["presence"]), target, delta * 6.0)
		var levels := _hover_levels(rec, id == own) if rec["hover"] else _engine_levels(rec, id == own)
		var at := node.global_position if is_instance_valid(node) and node.is_inside_tree() else Vector3.ZERO
		for n: String in rec["players"]:
			var p: AudioStreamPlayer3D = rec["players"][n]
			var lv: Array = levels.get(n, [0.0, 1.0])
			var g: float = float(lv[0]) * float(rec["presence"])
			if g > 0.002:
				if p.stream == null:
					continue  # a slot this car's set leaves empty (no off load recording)
				p.global_position = at
				p.pitch_scale = clampf(float(lv[1]), 0.25, 4.0)
				p.volume_db = linear_to_db(g)
				if not p.playing:
					if voices_playing() >= cap and not _make_room():
						continue
					p.play(randf() * 0.9)
			elif p.playing:
				p.stop()  # already silent: no click


## An engine loop needs a voice: start fading the lowest priority one shot.
func _make_room() -> bool:
	var v := _victim(8)
	if v != null:
		v.fade = 1.0
	return false


## Weight of each of the character's layers at a firing frequency: the two layers either
## side of it crossfade (equal power) in the middle of the gap between them (zone trims each end), measured
## in octaves, so each recording plays close to the revs it was recorded at.
static func layer_weights(hz: float, layer_hz: Array, zone := LAYER_ZONE) -> Array:
	var n := layer_hz.size()
	var w := []
	w.resize(n)
	w.fill(0.0)
	var x := log(maxf(hz, 0.0001))
	if x <= log(float(layer_hz[0])):
		w[0] = 1.0
		return w
	if x >= log(float(layer_hz[n - 1])):
		w[n - 1] = 1.0
		return w
	for i in n - 1:
		var a := log(float(layer_hz[i]))
		var b := log(float(layer_hz[i + 1]))
		if x >= a and x <= b:
			var t := smoothstep(zone, 1.0 - zone, (x - a) / (b - a))
			w[i] = cos(t * PI * 0.5)
			w[i + 1] = sin(t * PI * 0.5)
			break
	return w


## Volume and pitch of each engine loop: two neighbouring recorded layers crossfaded by revs,
## load (throttle) lifting the layers; off throttle the off load recordings take over (the
## high one near the top, the low one lower down, each only near the revs it was recorded
## at; a set with no off load recording at some revs keeps its layers there, quieter). Tyres: three squeal steps by slide. The listener's own car also plays road roll by
## surface and wind by speed. A wall slide plays the scrape loop.
func _engine_levels(rec: Dictionary, own := false) -> Dictionary:
	var rev: float = rec["rev"]
	var thr: float = rec["throttle"]
	var spd: float = rec["speed"]
	if rec["air"]:
		thr *= 0.4
	var data: Dictionary = rec.get("data", character_data("perf"))
	var lhz: Array = data["layer_hz"]
	var rhz: Array = data["rev_hz"]
	var hz := lerpf(float(rhz[0]), float(rhz[1]), rev)
	var out := {}
	var off := (1.0 - thr) * smoothstep(0.15, 0.6, rev) * (1.0 - float(rec["slide"]))
	var o_hz := float(data.get("overrun_hz", 0.0))
	var ol_hz := float(data.get("overrun_low_hz", 0.0))
	var has_o := not str(data.get("overrun", "")).is_empty() and o_hz > 0.0
	var has_ol := not str(data.get("overrun_low", "")).is_empty() and ol_hz > 0.0
	var t := 1.0
	if has_o and has_ol:
		t = smoothstep(0.0, 1.0, (log(maxf(hz, 1.0)) - log(ol_hz)) / (log(o_hz) - log(ol_hz)))
	elif has_ol:
		t = 0.0
	var g_o := off * t * (smoothstep(o_hz / 1.3, o_hz / 1.12, hz) if has_o else 0.0)
	var g_ol := off * (1.0 - t) * (smoothstep(ol_hz / 1.3, ol_hz / 1.12, hz) if has_ol else 0.0)
	var heard := minf(1.0, g_o + g_ol)
	var load_gain := lerpf(0.5, 1.0, thr) * lerpf(0.85, 1.0, spd) * lerpf(1.0, 0.45, heard)
	var w := layer_weights(hz, lhz)
	for i in LAYERS.size():
		out[LAYERS[i]] = [float(w[i]) * load_gain, hz / float(lhz[i])]
	var og := float(data.get("overrun_gain", 0.8))
	out["eng_overrun"] = [g_o * og, clampf(hz / maxf(o_hz, 1.0), 0.8, 1.25)]
	out["eng_overrun_low"] = [g_ol * og, clampf(hz / maxf(ol_hz, 1.0), 0.8, 1.25)]
	var slide: float = 0.0 if rec["air"] else maxf(float(rec["slide"]), 0.35 if rec["drift"] else 0.0)
	var sq := smoothstep(0.12, 0.4, slide)
	var sw := layer_weights(slide, SQUEAL_AT, 0.0)  # squeal steps blend across the whole gap
	for i in SQUEALS.size():
		out[SQUEALS[i]] = [sq * float(sw[i]) * 0.9, 0.9 + 0.25 * slide]
	out["scrape_loop"] = [smoothstep(0.02, 0.4, float(rec["scrape"])) * lerpf(0.6, 1.0, spd), 0.85 + 0.35 * spd]
	if own:
		var on_ground := 0.0 if rec["air"] else 1.0
		var roll := smoothstep(0.02, 0.6, spd) * on_ground
		var gravel := 1.0 if rec["surface"] == "gravel" else 0.0
		var wet := 1.0 if rec["surface"] == "wet" else 0.0
		out["road_tarmac"] = [roll * (1.0 - gravel) * lerpf(0.55, 0.8, wet), 0.8 + 0.4 * spd]
		out["road_gravel"] = [roll * gravel * 0.8, 0.85 + 0.3 * spd]
		out["wind_rush"] = [smoothstep(0.35, 1.0, spd) * 0.7, 0.85 + 0.3 * spd]
	return out


func _hover_levels(rec: Dictionary, own := false) -> Dictionary:
	var rev: float = rec["rev"]
	var thr: float = rec["throttle"]
	var spd: float = rec["speed"]
	var slide: float = maxf(float(rec["slide"]), 0.35 if rec["drift"] else 0.0)
	var data: Dictionary = rec.get("data", hover_data())
	var pr: Array = data.get("pitch", [0.85, 1.15])
	var wr: Array = data.get("whine_pitch", [0.85, 1.15])
	var drive := clampf(0.9 * rev + 0.1 * thr, 0.0, 1.0)
	var out := {
		"hover_turbine": [lerpf(0.45, 1.0, maxf(thr, rev)), lerpf(float(pr[0]), float(pr[1]), drive)],
		"hover_whine": [smoothstep(0.3, 0.9, rev) * lerpf(0.4, 1.0, thr) * float(data.get("whine_gain", 0.8)),
				lerpf(float(wr[0]), float(wr[1]), rev)],
		"hover_hum": [lerpf(1.0, 0.7, spd) * 0.8, lerpf(0.88, 1.12, spd)],
		"air_shear": [smoothstep(0.1, 0.5, slide) * (0.5 if rec["air"] else 1.0), 0.9 + 0.4 * slide],
		"scrape_loop": [smoothstep(0.02, 0.4, float(rec["scrape"])) * lerpf(0.6, 1.0, spd), 0.85 + 0.35 * spd],
	}
	if own:
		out["wind_rush"] = [smoothstep(0.3, 1.0, spd) * 0.8, 0.85 + 0.3 * spd]
	return out


# ---------------------------------------------------------------- music

func _make_music_players() -> void:
	for n: String in ["a", "b"]:
		var p := AudioStreamPlayer.new()
		p.bus = "Music"
		p.volume_db = -80.0
		add_child(p)
		_music_players[n] = p


## The song list of manifest.json (read once, when the script loads).
static func _load_songs() -> Array:
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
	if not doc is Dictionary:
		return []
	return ((doc as Dictionary).get("songs", []) as Array).duplicate(true)


## The songs that play in a mode ("menu" or "race").
static func songs_for(mode: String) -> Array:
	return SONGS.filter(func(s: Dictionary) -> bool: return str(s.get("plays", "")) == mode)


## "race", "menu" or "off". Menu plays the menu song (looping); race plays the race
## playlist: a different song each race, never the one the last race started with, the
## next one when a song ends, with a short crossfade. After stop_all (a pause) the race
## song carries on where it stopped.
func music(mode: String) -> void:
	if mode == _music_mode:
		return
	_music_mode = mode
	if mode == "race":
		if not _resume.is_empty():
			var r := _song_by_id(str(_resume["id"]))
			var t := float(_resume["t"])
			_resume = {}
			if not r.is_empty():
				_start_song(r, t)
				return
		_start_song(_pick_race_song([_last_race_song]), 0.0)
	elif mode == "menu":
		_resume = {}
		var menu := songs_for("menu")
		if not menu.is_empty() and str(_song.get("id", "")) != str(menu[0]["id"]):
			_start_song(menu[0], 0.0)
	else:
		_resume = {}


func music_mode() -> String:
	return _music_mode


## The playing song: {"id", "title", "genre", "plays"}, or {} when none plays.
func music_track() -> Dictionary:
	if _song.is_empty():
		return {}
	return {"id": str(_song["id"]), "title": str(_song["title"]), "genre": str(_song["genre"]), "plays": str(_song["plays"])}


## Skips to another song of the playing mode (race: another race song; menu: the next
## menu song, if there is more than one). True when the song changed.
func music_next() -> bool:
	if _song.is_empty() or _music_mode == "off":
		return false
	var pool := songs_for(_music_mode)
	if pool.size() < 2:
		return false
	var nxt: Dictionary = _pick_race_song([str(_song["id"])]) if _music_mode == "race" else pool[(pool.find(_song) + 1) % pool.size()]
	if nxt.is_empty():
		return false
	_start_song(nxt, 0.0)
	return true


func _song_by_id(id: String) -> Dictionary:
	for s: Dictionary in SONGS:
		if str(s["id"]) == id:
			return s
	return {}


## A race song other than those in avoid (picked at random among the rest).
func _pick_race_song(avoid: Array) -> Dictionary:
	var pool := songs_for("race").filter(func(s: Dictionary) -> bool: return not str(s["id"]) in avoid)
	if pool.is_empty():
		pool = songs_for("race")
	if pool.is_empty():
		return {}
	return pool[randi() % pool.size()]


## Starts song at t seconds on the free player; the one playing fades out over SONG_XFADE.
func _start_song(song: Dictionary, t: float) -> void:
	if song.is_empty():
		return
	var s := stream(str(song["name"]))
	if s == null:
		return
	_song_slot = "b" if _song_slot == "a" else "a"
	var p: AudioStreamPlayer = _music_players[_song_slot]
	p.stream = s
	p.volume_db = -80.0 if (t > 0.0 or _other_player().playing) else linear_to_db(0.25)
	p.play(t)
	_song = song
	_song_t = t
	if str(song["plays"]) == "race" and t == 0.0:
		_last_race_song = str(song["id"])


func _other_player() -> AudioStreamPlayer:
	return _music_players["b" if _song_slot == "a" else "a"]


## Music intensity 0..1: a gentle lift of the playing race song (a little louder and
## brighter at 1; the songs have no second layer).
func set_intensity(v: float) -> void:
	_intensity = clampf(v, 0.0, 1.0)


func intensity() -> float:
	return _intensity


func _update_music(delta: float) -> void:
	_intensity_shown = move_toward(_intensity_shown, _intensity, delta * 0.8)
	if _music_players.is_empty():
		return
	var cur: AudioStreamPlayer = _music_players[_song_slot]
	var old: AudioStreamPlayer = _other_player()
	var lift := lerpf(INTENSITY_FLOOR, 1.0, _intensity_shown) if _music_mode == "race" else 1.0
	var level := lift if (_music_mode != "off" and not _song.is_empty()) else 0.0
	var step := delta / SONG_XFADE
	if cur.playing:
		var g := move_toward(db_to_linear(cur.volume_db), level, step if level > 0.0 else delta * 1.2)
		if g <= 0.001 and level <= 0.0:
			cur.stop()
			cur.volume_db = -80.0
			_song = {}
		else:
			cur.volume_db = linear_to_db(maxf(g, 0.0001))
		_song_t += delta
	if old.playing:
		var go := move_toward(db_to_linear(old.volume_db), 0.0, step)
		if go <= 0.001:
			old.stop()
			old.volume_db = -80.0
		else:
			old.volume_db = linear_to_db(go)
	# a race song near its end hands over to the next one
	if _music_mode == "race" and not _song.is_empty() and cur.playing and _song_t >= float(_song["seconds"]) - SONG_XFADE:
		_start_song(_pick_race_song([str(_song["id"])]), 0.0)
	elif _music_mode == "menu" and not _song.is_empty() and _song_t >= float(_song["seconds"]):
		_song_t -= float(_song["seconds"])  # the menu song loops (imported as a loop)
	# Unleash opens the music filter; a takedown sting ducks the music
	var mi := AudioServer.get_bus_index("Music")
	if mi >= 0 and "Music" in _made_buses and AudioServer.get_bus_effect_count(mi) >= 2:
		var race_cut := lerpf(FILTER_CLOSED, FILTER_LIFT, _intensity_shown)
		var want := FILTER_OPEN if (not _unleash_humans.is_empty() or _music_mode != "race") else race_cut
		_filter_cut = lerpf(_filter_cut, want, minf(1.0, delta * (8.0 if want > _filter_cut else 3.0)))
		(AudioServer.get_bus_effect(mi, 0) as AudioEffectLowPassFilter).cutoff_hz = _filter_cut
		_duck_left = maxf(0.0, _duck_left - delta)
		var duck_want := DUCK_DB if _duck_left > 0.0 else 0.0
		_duck_db = move_toward(_duck_db, duck_want, delta * (60.0 if duck_want < _duck_db else 18.0))
		(AudioServer.get_bus_effect(mi, 1) as AudioEffectAmplify).volume_db = _duck_db


## Ducks the music for a while (the takedown sting does this).
func duck(seconds := 1.0) -> void:
	_duck_left = maxf(_duck_left, seconds)


func music_filter_cutoff() -> float:
	return _filter_cut


func duck_db() -> float:
	return _duck_db


# ---------------------------------------------------------------- ambience

## The ambience stream name for a short or full name ("saltline" or "amb_saltline"), or "".
static func ambience_name(n: String) -> String:
	var full := n if n.begins_with("amb_") else "amb_" + n
	return full if full in AMBIENCE else ""


## Plays one ambience bed, flat, crossfading from the one before: "saltline", "city", "crowd",
## "pit", "startline", "machinery" or "gulls"; "off" or "" fades the bed out. False if unknown.
func ambience(bed_name: String) -> bool:
	var n := "" if bed_name in ["", "off"] else ambience_name(bed_name)
	if n.is_empty() and not bed_name in ["", "off"]:
		push_warning("Unleashed audio: no ambience '%s'" % bed_name)
		return false
	if n == _amb_bed:
		return true
	_amb_bed = n
	if not n.is_empty() and not _amb_players.has(n):
		var p := AudioStreamPlayer.new()
		p.stream = stream(n)
		p.bus = "Effects"
		p.volume_db = -80.0
		add_child(p)
		_amb_players[n] = p
		p.play(randf() * 4.0)
	return true


func ambience_bed() -> String:
	return _amb_bed


## Places a positional ambience loop (heard within radius metres, loudest at its centre).
## Returns its id for remove_ambience_emitter, or 0 when the name is unknown.
func add_ambience_emitter(emitter_name: String, position: Vector3, radius: float) -> int:
	var n := ambience_name(emitter_name)
	if n.is_empty():
		push_warning("Unleashed audio: no ambience '%s'" % emitter_name)
		return 0
	var p := AudioStreamPlayer3D.new()
	p.stream = stream(n)
	p.bus = "Effects"
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	p.unit_size = maxf(radius * 0.25, 1.0)
	p.max_distance = maxf(radius, 1.0)
	p.volume_db = AMB_BED_DB
	add_child(p)
	if p.is_inside_tree():
		p.global_position = position
	else:
		p.position = position
	p.play(randf() * 4.0)
	var id := _next_emitter
	_next_emitter += 1
	_emitters[id] = p
	return id


func remove_ambience_emitter(id: int) -> void:
	var p: AudioStreamPlayer3D = _emitters.get(id)
	if p == null:
		return
	p.stop()
	remove_child(p)
	p.free()
	_emitters.erase(id)


## Removes every emitter and fades the bed out (a track calls this when it unloads).
func clear_ambience() -> void:
	for id: int in _emitters.keys():
		remove_ambience_emitter(id)
	ambience("off")


func ambience_emitters() -> Array:
	return _emitters.keys()


## Ambience players sounding now (bed fades and emitters).
func ambience_voices_playing() -> int:
	var n := 0
	for p: AudioStreamPlayer in _amb_players.values():
		if p.playing:
			n += 1
	for p: AudioStreamPlayer3D in _emitters.values():
		if p.playing:
			n += 1
	return n


## The cheer swell, flat or at a point; plays only where there is a crowd to cheer
## (a crowd or start line bed, or a crowd emitter). Returns whether it played.
func cheer(at: Variant = null) -> bool:
	var crowd := _amb_bed in ["amb_crowd", "amb_startline"]
	for p: AudioStreamPlayer3D in _emitters.values():
		if p.stream == stream("amb_crowd") or p.stream == stream("amb_startline"):
			crowd = true
	if not crowd:
		return false
	return play("crowd_cheer", at, -4.0)


func _update_ambience(delta: float) -> void:
	for n: String in _amb_players.keys():
		var p: AudioStreamPlayer = _amb_players[n]
		var want := 1.0 if n == _amb_bed else 0.0
		var g := move_toward(db_to_linear(p.volume_db - AMB_BED_DB), want, delta / AMB_FADE)
		if want <= 0.0 and g <= 0.001:
			p.stop()
			remove_child(p)
			p.free()
			_amb_players.erase(n)
		else:
			p.volume_db = AMB_BED_DB + linear_to_db(maxf(g, 0.0001))


# ---------------------------------------------------------------- update and stop

## Advances fades, engines, music and timers. _process calls it; tests may too.
func update(delta: float) -> void:
	_update_voices(delta)
	_update_engines(delta)
	_update_music(delta)
	_update_ambience(delta)
	_update_timers(delta)


## Stops every sound this node plays.
func stop_all() -> void:
	for v: Voice in _voices:
		v.stop()
	for id: String in _cars:
		for p: AudioStreamPlayer3D in _cars[id]["players"].values():
			p.stop()
	if _music_mode == "race" and not _song.is_empty():
		_resume = {"id": str(_song["id"]), "t": _song_t}
	for p: AudioStreamPlayer in _music_players.values():
		p.stop()
		p.volume_db = -80.0
	_song = {}
	for p: AudioStreamPlayer in _amb_players.values():
		p.stop()
	for p: AudioStreamPlayer3D in _emitters.values():
		p.stop()
	_music_mode = "off"
	_delayed.clear()
	_countdown_left.clear()


## Every player under this node that is still sounding (for the exit test).
func anything_playing() -> bool:
	for c: Node in get_children():
		if (c is AudioStreamPlayer and (c as AudioStreamPlayer).playing) or (c is AudioStreamPlayer3D and (c as AudioStreamPlayer3D).playing):
			return true
	return false


func _update_timers(delta: float) -> void:
	var keep := []
	for d: Array in _delayed:
		d[0] = float(d[0]) - delta
		if float(d[0]) <= 0.0:
			play(d[1], _car_at(d[2]))
		else:
			keep.append(d)
	_delayed = keep
	var left := []
	for t: float in _countdown_left:
		var t2 := t - delta
		if t2 <= 0.0:
			play("count_tick")
		else:
			left.append(t2)
	_countdown_left = left


# ---------------------------------------------------------------- event bus

static func is_human(car: String) -> bool:
	return car == "player" or (car.length() == 2 and car.begins_with("p") and car[1] in ["1", "2", "3", "4"])


## Where a car's sound plays: flat for a human car (it is the listener's own), at the car for others.
func _car_at(car: String) -> Variant:
	if is_human(car):
		return null
	var rec: Dictionary = _cars.get(car, {})
	if rec.is_empty() or not is_instance_valid(rec["node"]):
		return null
	return rec["node"]


func _connect_bus() -> void:
	_bus_obj = Events.bus()
	var map := {
		"race_state": _on_race_state, "lap": _on_lap, "position_changed": _on_position, "drift_started": _on_drift_started,
		"drift_ended": _on_drift_ended, "cell_filled": _on_cell, "boost": _on_boost, "unleash": _on_unleash,
		"near_miss": _on_near_miss, "slipstream": _on_slipstream, "contact": _on_contact, "takedown": _on_takedown,
		"wreck": _on_wreck, "respawned": _on_respawned, "gadget_picked": _on_gadget_picked, "gadget_used": _on_gadget_used,
		"gadget_hit": _on_gadget_hit, "knockout_warning": _on_knockout_warning, "eliminated": _on_eliminated,
		"finished": _on_finished, "rival_named": _on_rival, "wallet_changed": _on_wallet, "skill_used": _on_skill_used,
		"skill_ready": _on_skill_ready, "skill_mark": _on_skill_mark, "event_result": _on_event_result,
		"grudge_settled": _on_grudge, "mastery_level": _on_mastery, "car_granted": _on_car_granted,
		"trial_completed": _on_trial, "odyssey_window": _on_odyssey, "objective": _on_objective,
		"mission_result": _on_mission_result,
	}
	_connected.clear()
	for sig: String in map:
		if _bus_obj.has_signal(sig):
			_bus_obj.connect(sig, map[sig])
			_connected.append([sig, map[sig]])


func _disconnect_bus() -> void:
	if is_instance_valid(_bus_obj):
		for pair: Array in _connected:
			if _bus_obj.is_connected(pair[0], pair[1]):
				_bus_obj.disconnect(pair[0], pair[1])
	_connected.clear()
	_bus_obj = null


## The signal names this node listens to (for the test).
func connected_signals() -> Array:
	var out := []
	for pair: Array in _connected:
		out.append(pair[0])
	return out


func _on_race_state(state: String) -> void:
	var before := _race_state
	_race_state = state
	if state == "Countdown":
		music("race")
		play("count_tick")
		_countdown_left = [1.0, 2.0]
		_go_pending = true
	elif state == "Racing" and _go_pending:
		_go_pending = false
		_countdown_left.clear()
		play("count_go")
		cheer()
	elif state == "Grid":
		music("race")
	elif state == "Results" and before != "Results":
		_unleash_humans.clear()


func _on_lap(car: String, _lap: int, _time: float) -> void:
	if is_human(car):
		play("lap")


func _on_position(car: String, place: int) -> void:
	if not is_human(car):
		return
	var before := int(_places.get(car, place))
	_places[car] = place
	if place < before:
		play("place_gain")
	_drive_intensity()


func _on_drift_started(car: String) -> void:
	if _cars.has(car):
		_cars[car]["drift"] = true


func _on_drift_ended(car: String, clean: bool) -> void:
	if _cars.has(car):
		_cars[car]["drift"] = false
	if clean:
		play("drift_clean", _car_at(car), 0.0 if is_human(car) else -4.0)


func _on_cell(car: String, cells: int) -> void:
	if not is_human(car):
		return
	_cells[car] = cells
	play("chime_%d" % clampi(cells, 1, 3))
	_drive_intensity()


func _on_boost(car: String, on: bool) -> void:
	if on:
		play("boost_on", _car_at(car))


func _on_unleash(car: String, on: bool) -> void:
	if on:
		play("unleash_drop", _car_at(car), 0.0 if is_human(car) else -3.0)
		if is_human(car):
			_unleash_humans[car] = true
			_cells[car] = 0
			set_intensity(1.0)
	else:
		play("unleash_end", _car_at(car), 0.0 if is_human(car) else -4.0)
		_unleash_humans.erase(car)
		if is_human(car):
			_cells[car] = 0
			_drive_intensity()


func _on_near_miss(car: String, other: String) -> void:
	if is_human(car) or is_human(other):
		play("near_miss")


func _on_slipstream(car: String, on: bool) -> void:
	if on and is_human(car):
		play("slipstream_on")


func _on_contact(a: String, b: String, strength: float, point: Vector3) -> void:
	var s := "contact_light"
	if strength >= 12.0:
		s = "contact_heavy"
	elif strength >= 6.0:
		s = "contact_mid"
	var db := clampf(linear_to_db(clampf(strength / 12.0, 0.3, 1.0)), -10.0, 0.0)
	var at: Variant = null if (is_human(a) or is_human(b)) else point
	play(s, at, db)
	# a recorded layer under the first pass hit: metal knock for light and mid, a crunch for heavy
	if s == "contact_heavy":
		play("crash_metal", at, db - 6.0)
	else:
		play("bump_metal", at, db - (9.0 if s == "contact_light" else 5.0))


func _on_takedown(attacker: String, victim: String, _cause: String) -> void:
	play("takedown_crunch", _car_at(victim))
	play("crash_metal", _car_at(victim), -3.0)
	if is_human(attacker) or is_human(victim):
		play("takedown_sting")
		duck(1.2)


func _on_wreck(car: String, point: Vector3, _strength: float) -> void:
	var at: Variant = null if is_human(car) else point
	play("wreck", at)
	play("crash_metal", at, -2.0)
	play("glass_break", at, -5.0)


func _on_respawned(car: String) -> void:
	play("respawn", _car_at(car), 0.0 if is_human(car) else -4.0)


func _on_gadget_picked(car: String, _kind: String) -> void:
	if is_human(car):
		play("gadget_pick")


func _on_gadget_used(car: String, _kind: String) -> void:
	play("gadget_used", _car_at(car))


func _on_gadget_hit(_kind: String, _from: String, to: String) -> void:
	play("gadget_hit", _car_at(to))


func _on_knockout_warning(car: String) -> void:
	if is_human(car):
		play("knockout_warn")


func _on_eliminated(car: String) -> void:
	if is_human(car):
		play("eliminated")


func _on_finished(car: String, _place: int, _time: float) -> void:
	if is_human(car):
		play("finish")
		cheer()


func _on_rival(_driver: String) -> void:
	play("rival")


func _on_wallet(_coins: int, _embers: int, source: String) -> void:
	if source != "purchase":
		play("coin")


## A skill's tell plays at once (0.2 s), its effect when the tell ends.
func _on_skill_used(car: String, skill: String) -> void:
	var tell_name := "tell_" + skill
	if stream(tell_name) == null:
		return
	play(tell_name, _car_at(car), 0.0, 1.0, 8)
	_delayed.append([0.2, "fx_" + skill, car])


func _on_skill_ready(car: String, _skill: String) -> void:
	if is_human(car):
		play("skill_ready")


func _on_skill_mark(_attacker: String, victim: String, on: bool) -> void:
	if on and is_human(victim):
		play("lance_warn")


func _on_event_result(_e: String, _m: String, _d: String, _place: int, _car: String, _cap: String) -> void:
	play("result")


func _on_grudge(_driver: String) -> void:
	play("takedown_sting")
	duck(1.2)


func _on_mastery(_car_id: String, _level: int) -> void:
	play("level_up")


func _on_car_granted(_car_id: String, _route: String) -> void:
	ui("reward")


func _on_trial(_car_id: String, _trial: int) -> void:
	ui("reward")


func _on_odyssey(_car_id: String, open: bool) -> void:
	if open:
		play("odyssey")


func _on_objective(mission_id: String, state: String, _progress: float) -> void:
	if str(_objective_state.get(mission_id, "")) == state:
		return
	_objective_state[mission_id] = state
	play("objective")


func _on_mission_result(_mission_id: String, _stars: int) -> void:
	play("result")


## Intensity from the best placed human and their Charge: leading and full of Charge is loudest.
func _drive_intensity() -> void:
	if not _unleash_humans.is_empty():
		set_intensity(1.0)
		return
	var best := 0.0
	for car: String in _places.keys() + _cells.keys():
		var place := int(_places.get(car, 8))
		var cells := int(_cells.get(car, 0))
		var v := clampf(1.0 - float(place - 1) / 5.0, 0.0, 1.0) * 0.6 + clampf(cells / 3.0, 0.0, 1.0) * 0.4
		best = maxf(best, v)
	set_intensity(best)
