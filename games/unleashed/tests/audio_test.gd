extends SceneTree
## Headless sound test (S11). Final line:  AUDIO PASS <n> checks   or   AUDIO FAIL <reason>
## Run: godot --headless --path <project> --script res://games/unleashed/tests/audio_test.gd
## Checks: buses made and removed with the layout restored (also when a bus of the
## same name already existed); every bus signal has a sound or a stated reason for
## none; every enabled skill has a 0.2 s tell and an effect, all different; events
## start their sounds; the voice cap holds under a burst of 200 plays; only the
## nearest engines sound; every manifest file exists, loads and has a credits line;
## loops are marked as loops and their seams are clean; loudness and peaks are in
## band; the total size is under budget; nothing sounds after exit.
## Second pass (recorded sounds): every recorded file names its Freesound source, author,
## CC0 or CC BY licence and credit line, its licence file exists, CC BY credit lines are in
## CREDITS.md, and earshot heard it as what it is; every download in art_src/audio/recorded
## has its licence file; all sixteen roster cars map to an engine character whose layers
## exist; a roster id picks that character's recordings; layers stay near their recorded
## pitch; surface, wall scrape and ambience players are made and removed; the phone set is
## under 30 MB.
## Third pass: every roster car has a tune naming a set that exists (hover cars a hover set);
## every loop a set names is a manifest loop whose file exists, loops cleanly (seam no bigger
## than a normal sample step) and was heard by earshot as an engine (engines) or an electric
## motor whine (hover whines); no on load layer is ever pitched more than 1.4 times from its
## recording over a car's whole rev range, off load and hover loops stay within 0.8 to 1.25;
## no two cars share the same set, range and mix; each of the sixteen cars plays its own set.
## Songs: every listed song file exists, loads and is a manifest loop at the music level
## (as played: race -16, menu -18 LUFS, within 1 LU) with true peak at or under -1.5 dBTP;
## there is a menu song and at least two race songs; menu mode plays the menu song, race
## mode a race song; two races in a row start different songs; a song ending moves the
## playlist on; music_next() changes the song; a pause carries the race song on.

const Audio := preload("res://games/unleashed/audio/audio.gd")
const Events := preload("res://games/unleashed/core/events.gd")

const MANIFEST := "res://games/unleashed/audio/manifest.json"
const SKILLS_JSON := "res://games/unleashed/skills/skills.json"
const CREDITS := "res://CREDITS.md"
const BUDGET_BYTES := 12 * 1024 * 1024

var checks := 0
var failed := ""


func _initialize() -> void:
	_run.call_deferred()  # the root joins the tree after _initialize


func _run() -> void:
	_buses()
	_buses_with_existing_music()
	var a := _add("phone")
	_signals(a)
	_skills()
	_events(a)
	_voice_cap(a)
	_engines(a)
	_exit_silence(a)
	_desktop_caps()
	_manifest()
	_recorded_files()
	_downloads_have_licences()
	_engine_characters()
	_character_engines()
	_engine_sets()
	_car_tunes_play()
	_songs()
	_song_playback()
	_ground_and_walls()
	_ambience()
	_phone_budget()
	Events.reset()
	if failed.is_empty():
		print("AUDIO PASS %d checks" % checks)
		quit(0)
	else:
		print("AUDIO FAIL " + failed)
		quit(1)


func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond and failed.is_empty():
		failed = what


func _add(platform: String) -> Node:
	Audio.force_platform = platform
	var a: Node = Audio.new()
	root.add_child(a)
	return a


func _layout() -> Array:
	var out := []
	for i in AudioServer.bus_count:
		out.append([AudioServer.get_bus_name(i), snappedf(AudioServer.get_bus_volume_db(i), 0.001),
				AudioServer.is_bus_mute(i), AudioServer.get_bus_effect_count(i), AudioServer.get_bus_send(i)])
	return out


func _buses() -> void:
	AudioServer.set_bus_volume_db(0, -3.0)
	var before := _layout()
	var a := _add("phone")
	for b: String in ["Music", "Effects", "Engine", "Interface"]:
		var i := AudioServer.get_bus_index(b)
		ok(i > 0, "bus %s not made" % b)
		ok(AudioServer.get_bus_send(i) == "Master", "bus %s does not send to Master" % b)
	ok(Audio.find(self) == a, "find() does not return the sound node")
	var mi := AudioServer.get_bus_index("Music")
	ok(AudioServer.get_bus_effect_count(mi) == 2, "music bus lacks its filter and duck effects")
	root.remove_child(a)
	a.free()
	ok(_layout() == before, "bus layout not restored: %s vs %s" % [_layout(), before])
	AudioServer.set_bus_volume_db(0, 0.0)


func _buses_with_existing_music() -> void:
	AudioServer.add_bus()
	AudioServer.set_bus_name(AudioServer.bus_count - 1, "Music")
	var before := _layout()
	var a := _add("phone")
	ok(not "Music" in a.call("made_buses"), "made a second Music bus over the launcher's")
	ok(AudioServer.get_bus_index("Effects") > 0, "Effects bus missing beside an existing Music bus")
	root.remove_child(a)
	a.free()
	ok(_layout() == before, "existing Music bus not left as found")
	AudioServer.remove_bus(AudioServer.get_bus_index("Music"))


func _signals(a: Node) -> void:
	var mapped: Dictionary = Audio.EVENT_SOUNDS
	var silent: Dictionary = Audio.SILENT
	var connected: Array = a.call("connected_signals")
	var plain := Object.new()
	var own := []
	for s: Dictionary in Events.bus().get_signal_list():
		if not plain.has_signal(s["name"]):
			own.append(s["name"])
	plain.free()
	ok(own.size() >= 34, "event bus lists only %d signals" % own.size())
	for sig: String in own:
		ok(mapped.has(sig) or silent.has(sig), "signal %s has no sound and no reason" % sig)
		if mapped.has(sig):
			ok(sig in connected, "signal %s mapped but not listened to" % sig)
			for n: String in mapped[sig]:
				if n.ends_with("*"):
					continue
				ok(a.call("stream", n) != null, "sound %s of signal %s does not load" % [n, sig])
		if silent.has(sig):
			ok(str(silent[sig]).length() > 10, "silent signal %s gives no reason" % sig)


func _skills() -> void:
	var doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SKILLS_JSON))
	var skills: Dictionary = doc["skills"]
	var enabled := []
	for id: String in skills:
		if bool(skills[id].get("enabled", true)):
			enabled.append(id)
	ok(enabled.size() == 10, "expected ten enabled skills, found %d" % enabled.size())
	var hashes := {}
	for id: String in enabled:
		ok(id in Audio.SKILLS, "skill %s missing from audio.gd SKILLS" % id)
		for kind: String in ["tell_", "fx_"]:
			var p: String = Audio.path_of(kind + id)
			ok(FileAccess.file_exists(p), "no %s sound for skill %s" % [kind, id])
			var s: AudioStream = load(p)
			ok(s != null, "%s%s does not load" % [kind, id])
			if s != null and kind == "tell_":
				ok(absf(s.get_length() - 0.2) < 0.011, "tell of %s is %.3f s, not 0.2 s" % [id, s.get_length()])
			var h := FileAccess.get_md5(p)
			ok(not hashes.has(h), "%s%s is the same file as %s" % [kind, id, hashes.get(h, "")])
			hashes[h] = kind + id


func _events(a: Node) -> void:
	var bus := Events.bus()
	bus.cell_filled.emit("p1", 1)
	ok("chime_1" in a.call("playing_names"), "first Charge cell plays no chime")
	bus.cell_filled.emit("p1", 3)
	ok("chime_3" in a.call("playing_names"), "third Charge cell plays no resolving chime")
	bus.skill_used.emit("p1", "bulwark")
	ok("tell_bulwark" in a.call("playing_names"), "skill tell did not play")
	a.call("update", 0.25)
	ok("fx_bulwark" in a.call("playing_names"), "skill effect did not follow its tell")
	bus.race_state.emit("Countdown")
	ok(a.call("music_mode") == "race", "countdown did not start the race music")
	ok("count_tick" in a.call("playing_names"), "countdown plays no tick")
	bus.race_state.emit("Racing")
	ok("count_go" in a.call("playing_names"), "race start plays no go")
	for i in 40:
		a.call("update", 0.05)
	var closed: float = a.call("music_filter_cutoff")
	ok(closed < 6000.0, "race music filter did not close to its race setting (%.0f Hz)" % closed)
	bus.unleash.emit("p1", true)
	for i in 20:
		a.call("update", 0.05)
	ok("unleash_drop" in a.call("playing_names"), "Unleash plays no drop")
	ok(float(a.call("music_filter_cutoff")) > closed + 10000.0, "Unleash did not open the music filter")
	ok(is_equal_approx(float(a.call("intensity")), 1.0), "Unleash did not raise the music intensity")
	bus.unleash.emit("p1", false)
	bus.position_changed.emit("p1", 6)
	ok(float(a.call("intensity")) < 0.3, "place 6 with no Charge left the music intense")
	bus.position_changed.emit("p1", 1)
	ok(float(a.call("intensity")) > 0.5, "leading did not raise the music intensity")
	a.call("set_intensity", 0.25)
	ok(is_equal_approx(float(a.call("intensity")), 0.25), "set_intensity ignored")
	bus.takedown.emit("p1", "d_vex", "unleash")
	for i in 10:
		a.call("update", 0.05)
	ok("takedown_sting" in a.call("playing_names"), "takedown plays no sting")
	ok(float(a.call("duck_db")) < -4.0, "music not ducked under the takedown sting")
	for n: String in ["move", "select", "back", "error", "purchase", "reward"]:
		ok(bool(a.call("ui", n)), "interface sound %s did not play" % n)
	ok(not bool(a.call("ui", "nonsense")), "an unknown interface sound played")
	a.call("stop_all")


func _voice_cap(a: Node) -> void:
	var cap: int = a.get("cap")
	ok(cap == 24, "phone voice cap is %d, not 24" % cap)
	var names := ["contact_light", "contact_mid", "near_miss", "gadget_used", "boost_on", "wreck", "coin", "chime_1"]
	var worst := 0
	var r := RandomNumberGenerator.new()
	r.seed = 7
	for i in 200:
		var at: Variant = null if i % 3 == 0 else Vector3(r.randf_range(-80, 80), 0, r.randf_range(-80, 80))
		a.call("play", names[i % names.size()], at)
		worst = maxi(worst, int(a.call("voices_playing")))
		if i % 10 == 0:
			a.call("update", 0.016)
		worst = maxi(worst, int(a.call("voices_playing")))
	ok(worst <= cap, "voice cap broken: %d voices at once" % worst)
	ok(int(a.call("voices_playing")) == cap, "pool not full after a burst of 200 (%d)" % int(a.call("voices_playing")))
	# a high priority sound still gets in by fading out the lowest one, never more than the cap
	ok(bool(a.call("play", "takedown_sting")), "a priority sound was dropped by a full pool")
	ok(int(a.call("voices_playing")) <= cap, "stealing a voice went over the cap")
	for i in 5:
		a.call("update", 0.016)
	ok("takedown_sting" in a.call("playing_names"), "stolen voice did not start the priority sound")
	ok(int(a.call("voices_playing")) <= cap, "voice cap broken after the steal")
	a.call("stop_all")


func _engines(a: Node) -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	a.call("set_listener_position", Vector3.ZERO)
	var ids := []
	for i in 8:
		var n := Node3D.new()
		holder.add_child(n)
		n.position = Vector3(10.0 * (i + 1), 0, 0)
		var id := "d%d" % i
		ids.append(id)
		a.call("register_car", id, n, i % 2 == 1)
		a.call("set_car_state", id, 0.6, 1.0, 0.5, 0.0, false)
	for i in 30:
		a.call("update", 0.05)
	var aud: Array = a.call("engines_audible")
	aud.sort()
	ok(aud == ["d0", "d1", "d2", "d3"], "phone engines sounding are %s, not the nearest four" % [aud])
	ok(int(a.call("engine_voices_playing")) <= 4 * 4, "too many engine voices")
	a.call("set_listener_position", Vector3(90, 0, 0))
	for i in 30:
		a.call("update", 0.05)
	aud = a.call("engines_audible")
	aud.sort()
	ok(aud == ["d4", "d5", "d6", "d7"], "after moving, engines sounding are %s" % [aud])
	# revs pick the layers; a slide brings in the squeal; at most two layers at once
	a.call("set_car_state", "d6", 0.0, 0.2, 0.0, 0.0, false)
	a.call("set_car_state", "d4", 0.6, 1.0, 0.5, 0.8, false)
	for i in 10:
		a.call("update", 0.05)
	var rec: Dictionary = a.get("_cars")["d4"]
	var playing := []
	for n: String in rec["players"]:
		if (rec["players"][n] as AudioStreamPlayer3D).playing:
			playing.append(n)
	ok("tyre_squeal" in playing, "a slide did not bring in the tyre squeal")
	var layers := 0
	for n: String in playing:
		if n in Audio.LAYERS:
			layers += 1
	ok(layers <= 2, "more than two engine layers at once: %s" % [playing])
	var idle_rec: Dictionary = a.get("_cars")["d6"]
	ok((idle_rec["players"]["eng_idle"] as AudioStreamPlayer3D).playing, "rev 0 does not play the idle layer")
	ok(not (idle_rec["players"]["eng_high"] as AudioStreamPlayer3D).playing, "rev 0 plays the high layer")
	var hover: Dictionary = a.get("_cars")["d5"]
	ok((hover["players"]["hover_turbine"] as AudioStreamPlayer3D).playing, "hover car plays no turbine")
	ok(not hover["players"].has("eng_mid"), "hover car has wheeled engine layers")
	a.call("play", "wreck")
	ok(int(a.call("voices_playing")) <= int(a.get("cap")), "engines and effects together broke the cap")
	for id: String in ids:
		a.call("unregister_car", id)
	ok(a.call("engines_audible").is_empty(), "unregistered cars still sound")
	root.remove_child(holder)
	holder.free()


func _exit_silence(a: Node) -> void:
	var n := Node3D.new()
	root.add_child(n)
	a.call("register_car", "p1", n, false)
	a.call("set_car_state", "p1", 0.5, 1.0, 0.5, 0.5, false)
	a.call("music", "race")
	a.call("play", "finish")
	a.call("update", 0.1)
	ok(bool(a.call("anything_playing")), "nothing playing before exit (test set up wrong)")
	var players := []
	for c: Node in a.get_children():
		players.append(c)
	root.remove_child(a)
	ok(not bool(a.call("anything_playing")), "a sound kept playing after exit")
	ok(a.get_child_count() == 0, "players left under the sound node after exit")
	var alive := 0
	for p: Variant in players:
		if is_instance_valid(p):
			alive += 1
	ok(alive == 0, "%d players not freed on exit" % alive)
	for b: String in ["Music", "Effects", "Engine", "Interface"]:
		ok(AudioServer.get_bus_index(b) < 0, "bus %s left after exit" % b)
	a.free()
	root.remove_child(n)
	n.free()


func _desktop_caps() -> void:
	var a := _add("desktop")
	ok(int(a.get("cap")) == 48 and int(a.get("engine_cap")) == 8, "desktop caps are not 48 voices and 8 engines")
	root.remove_child(a)
	a.free()
	Audio.force_platform = ""


func _manifest() -> void:
	var doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
	var files: Array = doc["files"]
	var credits := FileAccess.get_file_as_string(CREDITS)
	var total := 0
	var names := {}
	for e: Dictionary in files:
		var p: String = e["file"]
		var nm: String = e["name"]
		names[nm] = true
		ok(FileAccess.file_exists(p), "manifest file missing: " + p)
		ok(Audio.path_of(nm) == p, "audio.gd would look for %s at %s, manifest says %s" % [nm, Audio.path_of(nm), p])
		var s: AudioStream = ResourceLoader.load(p, "", ResourceLoader.CACHE_MODE_IGNORE)
		ok(s != null, "manifest file does not load: " + p)
		ok(credits.contains(p.get_file()), "no credits line for " + p.get_file())
		ok(not str(e.get("made_by", "")).is_empty(), "manifest does not say how %s was made" % nm)
		var f := FileAccess.open(p, FileAccess.READ)
		total += f.get_length() if f != null else 0
		var loop: bool = e["loop"]
		ok(loop == (nm in Audio.LOOPS or nm in Audio.MUSIC), "%s loop flag disagrees with audio.gd" % nm)
		if loop:
			ok(s is AudioStreamOggVorbis and (s as AudioStreamOggVorbis).loop, "%s is not imported as a loop" % nm)
			ok(float(e["seam_ratio"]) <= 1.2, "%s loop seam jumps (%.2f)" % [nm, float(e["seam_ratio"])])
		else:
			ok(not (s is AudioStreamOggVorbis and (s as AudioStreamOggVorbis).loop), "%s one shot is marked as a loop" % nm)
		var tp: Variant = e["true_peak_dbtp"]
		ok(tp != null and float(tp) <= -1.0, "%s peaks at %s dBTP (over -1)" % [nm, str(tp)])
		var meas: Variant = e["integrated_lufs"] if loop else e["momentary_max_lufs"]
		ok(meas != null and absf(float(meas) - float(e["target_lufs"])) <= 3.0,
				"%s loudness %s is not within 3 LU of its group target %s" % [nm, str(meas), str(e["target_lufs"])])
	for nm: String in Audio.LOOPS + Audio.MUSIC + Audio.PRIORITY.keys():
		ok(names.has(nm), "audio.gd uses %s but the manifest has no such file" % nm)
	for id: String in Audio.SKILLS:
		ok(names.has("tell_" + id) and names.has("fx_" + id), "manifest lacks the sounds of skill " + id)
	for n: String in Audio.UI_NAMES:
		ok(names.has("ui_" + n), "manifest lacks interface sound " + n)
	var both: Dictionary = doc["race_music_together"]
	ok(absf(float(both["integrated_lufs"]) - float(both["target_lufs"])) <= 2.0, "race layers together are %s LUFS, target %s" % [str(both["integrated_lufs"]), str(both["target_lufs"])])
	ok(float(both["true_peak_dbtp"]) <= -1.0, "race layers together peak at %s dBTP" % str(both["true_peak_dbtp"]))
	ok(total == int(doc["total_bytes"]), "manifest total %d differs from the files on disk %d" % [int(doc["total_bytes"]), total])
	ok(total < BUDGET_BYTES, "sound is %.1f MB, over the 12 MB first pass budget" % (total / 1048576.0))


# ---------------------------------------------------------------- second pass

const RECORDED_DIR := "res://art_src/audio/recorded"
const ROSTER := "res://games/unleashed/roster/cars.json"
const PHONE_BUDGET_BYTES := 30 * 1024 * 1024
const ENGINE_WORDS_Z := 2.5  # earshot: an engine loop must be heard as a car engine at least "plausible"


func _manifest_doc() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))


func _recorded_files() -> void:
	var doc := _manifest_doc()
	var credits := FileAccess.get_file_as_string(CREDITS)
	var recorded := 0
	for e: Dictionary in doc["files"]:
		if not bool(e.get("recorded", false)):
			continue
		recorded += 1
		var nm: String = e["name"]
		var srcs: Array = e.get("sources", [])
		ok(not srcs.is_empty(), "recorded %s names no source" % nm)
		for s: Dictionary in srcs:
			ok(int(s.get("freesound_id", 0)) > 0, "%s source has no Freesound id" % nm)
			ok(not str(s.get("author", "")).is_empty(), "%s source has no author" % nm)
			var lic := str(s.get("licence", ""))
			ok(lic == "CC0 1.0" or lic.begins_with("CC BY "), "%s source licence is %s, not CC0 or CC BY" % [nm, lic])
			ok(not lic.contains("NC") and not lic.contains("ND") and not lic.contains("SA"), "%s source licence %s forbids a sold game" % [nm, lic])
			ok(str(s.get("page", "")).begins_with("https://freesound.org/"), "%s source is not a Freesound page" % nm)
			ok(not str(s.get("credit_line", "")).is_empty(), "%s source has no credit line" % nm)
			ok(FileAccess.file_exists("res://" + str(s.get("licence_file", ""))), "%s licence file missing: %s" % [nm, str(s.get("licence_file", ""))])
			if lic.begins_with("CC BY"):
				ok(credits.contains(str(s["credit_line"])), "CC BY credit line for %s is not in CREDITS.md" % nm)
			ok(credits.contains("Freesound %d" % int(s.get("freesound_id", 0))), "CREDITS.md does not name Freesound %d (%s)" % [int(s.get("freesound_id", 0)), nm])
		var es: Dictionary = e.get("earshot", {})
		ok(not es.is_empty(), "recorded %s was not checked with earshot" % nm)
		if nm.begins_with("eng_"):
			ok(str(es.get("words", "")) == "a car engine running" and float(es.get("z", 0.0)) >= ENGINE_WORDS_Z,
					"engine loop %s not heard as a car engine (z %s)" % [nm, str(es.get("z", ""))])
		if bool(e["loop"]):
			ok(float(e.get("seam_ratio", 99.0)) <= 1.0, "recorded loop %s seam %.2f is above a normal step" % [nm, float(e.get("seam_ratio", 99.0))])
	ok(recorded >= 30, "only %d recorded files in the manifest" % recorded)


## Every file downloaded into art_src/audio/recorded keeps its licence file beside it.
func _downloads_have_licences() -> void:
	var n := 0
	for sub: String in DirAccess.get_directories_at(RECORDED_DIR):
		var dir := RECORDED_DIR + "/" + sub
		for f: String in DirAccess.get_files_at(dir):
			if f.ends_with(".licence.json"):
				var lic: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "/" + f))
				ok(FileAccess.file_exists(dir + "/" + f.trim_suffix(".licence.json")), "licence file %s has no sound beside it" % f)
				var l := str(lic.get("licence", ""))
				ok(l == "CC0 1.0" or l.begins_with("CC BY "), "download %s is %s, not CC0 or CC BY" % [f, l])
				ok(str(lic.get("source", "")) == "Freesound", "download %s is not from Freesound" % f)
				continue
			n += 1
			ok(FileAccess.file_exists(dir + "/" + f + ".licence.json"), "download %s has no licence file" % f)
	ok(n >= 15, "only %d downloads found in %s" % [n, RECORDED_DIR])


func _engine_characters() -> void:
	var roster: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ROSTER))
	var cars := {}
	for c: Dictionary in roster["cars"]:
		cars[str(c["id"])] = c
	ok(cars.size() == 16, "roster has %d cars, not sixteen" % cars.size())
	var doc: Dictionary = Audio.characters()
	var chars: Dictionary = doc.get("characters", {})
	var mapped: Dictionary = doc.get("cars", {})
	ok(chars.has(str(doc.get("default", ""))), "engine character default is not a character")
	for ch: String in ["perf", "heavy", "elec", "hover"]:
		ok(chars.has(ch), "engine character %s missing" % ch)
	var used := {}
	for id: String in cars:
		ok(mapped.has(id), "roster car %s has no engine character" % id)
		var c := str(Audio.character_for(id))
		ok(chars.has(c), "roster car %s maps to unknown character %s" % [id, c])
		ok((c == "hover") == bool(cars[id].get("hover", false)), "roster car %s: hover %s but character %s" % [id, str(cars[id].get("hover", false)), c])
		used[c] = true
	ok(used.size() == 4, "roster uses %d engine characters, not all four" % used.size())
	ok(Audio.character_for("no_such_car") == str(doc["default"]), "an unknown car does not get the default character")
	var names := {}
	for e: Dictionary in _manifest_doc()["files"]:
		names[e["name"]] = true
	for ch: String in chars:
		var c: Dictionary = chars[ch]
		if bool(c.get("hover", false)):
			continue
		var layers: Array = c["layers"]
		var lhz: Array = c["layer_hz"]
		ok(layers.size() == Audio.LAYERS.size() and lhz.size() == layers.size(), "character %s does not have one frequency per layer" % ch)
		for n: String in layers + [str(c["overrun"])]:
			ok(n in Audio.LOOPS and names.has(n), "character %s layer %s is not a manifest loop" % [ch, n])
		for i in lhz.size() - 1:
			ok(float(lhz[i]) < float(lhz[i + 1]), "character %s layers are not in rising order" % ch)
		# each layer is heard only near the revs it was recorded at
		var worst := 1.0
		for k in 101:
			var rhz: Array = c["rev_hz"]
			var hz := lerpf(float(rhz[0]), float(rhz[1]), k / 100.0)
			var w: Array = Audio.layer_weights(hz, lhz)
			var on := 0
			for i in w.size():
				if float(w[i]) > 0.001:
					on += 1
				if float(w[i]) > 0.1:
					var r := hz / float(lhz[i])
					worst = maxf(worst, maxf(r, 1.0 / r))
			ok(on >= 1 and on <= 2, "character %s plays %d layers at %.0f Hz" % [ch, on, hz])
		ok(worst <= 1.8, "character %s pitches a layer %.2f times from its recording" % [ch, worst])


func _layer_stream(a: Node, id: String, slot: String) -> String:
	var rec: Dictionary = a.get("_cars")[id]
	var s: AudioStream = (rec["players"][slot] as AudioStreamPlayer3D).stream
	return s.resource_path.get_file().get_basename()


func _character_engines() -> void:
	var a := _add("phone")
	var holder := Node3D.new()
	root.add_child(holder)
	a.call("set_listener_position", Vector3.ZERO)
	var want := {"blade": "eng_idle", "bruiser": "eng_heavy_idle", "tempest": "eng_elec_idle", "": "eng_idle"}
	var i := 0
	for rid: String in want:
		var n := Node3D.new()
		holder.add_child(n)
		n.position = Vector3(5.0 * (i + 1), 0, 0)
		var id := "c%d" % i
		a.call("register_car", id, n, false, rid)
		ok(_layer_stream(a, id, "eng_idle") == want[rid], "car %s idle plays %s, not %s" % [rid, _layer_stream(a, id, "eng_idle"), want[rid]])
		i += 1
	ok(_layer_stream(a, "c1", "eng_overrun") == "eng_heavy_overrun", "heavy car overrun is not the heavy recording")
	ok(a.call("car_character", "c1") == "heavy" and a.call("car_character", "c2") == "elec", "car_character does not report the roster character")
	var hn := Node3D.new()
	holder.add_child(hn)
	a.call("register_car", "h", hn, true, "halo")
	ok(a.call("car_character", "h") == "hover" and (a.get("_cars")["h"]["players"] as Dictionary).has("hover_turbine"), "hover car has no turbine")
	# a hover roster id on a wheeled car falls back to the default engine, never silence
	var wn := Node3D.new()
	holder.add_child(wn)
	a.call("register_car", "w", wn, false, "skiff")
	ok(a.call("car_character", "w") == "perf", "a wheeled car with a hover roster id got no engine")
	# revs move through the heavy character's own layers
	a.call("set_car_state", "c1", 1.0, 1.0, 1.0, 0.0, false)
	for k in 20:
		a.call("update", 0.05)
	var hp: Dictionary = a.get("_cars")["c1"]["players"]
	ok((hp["eng_high"] as AudioStreamPlayer3D).playing and not (hp["eng_idle"] as AudioStreamPlayer3D).playing, "heavy car at full revs does not play its high layer alone")
	ok((hp["eng_high"] as AudioStreamPlayer3D).pitch_scale <= 1.25, "heavy high layer pitched %.2f at full revs" % (hp["eng_high"] as AudioStreamPlayer3D).pitch_scale)
	# off throttle at high revs the overrun recording comes in
	a.call("set_car_state", "c0", 0.9, 0.0, 0.8, 0.0, false)
	for k in 20:
		a.call("update", 0.05)
	ok((a.get("_cars")["c0"]["players"]["eng_overrun"] as AudioStreamPlayer3D).playing, "lifting off at high revs plays no overrun")
	ok(int(a.call("voices_playing")) <= int(a.get("cap")), "character engines broke the voice cap")
	root.remove_child(a)
	a.free()
	root.remove_child(holder)
	holder.free()


func _ground_and_walls() -> void:
	var a := _add("phone")
	var holder := Node3D.new()
	root.add_child(holder)
	a.call("set_listener_position", Vector3.ZERO)
	var near := Node3D.new()
	holder.add_child(near)
	near.position = Vector3(2, 0, 0)
	var far := Node3D.new()
	holder.add_child(far)
	far.position = Vector3(40, 0, 0)
	a.call("register_car", "p1", near, false, "blade")
	a.call("register_car", "d1", far, false, "rook")
	for id: String in ["p1", "d1"]:
		a.call("set_car_state", id, 0.6, 1.0, 0.9, 0.0, false)
	for k in 10:
		a.call("update", 0.05)
	var own: Dictionary = a.get("_cars")["p1"]["players"]
	var other: Dictionary = a.get("_cars")["d1"]["players"]
	ok((own["road_tarmac"] as AudioStreamPlayer3D).playing, "own car at speed plays no tarmac roll")
	ok((own["wind_rush"] as AudioStreamPlayer3D).playing, "own car at speed plays no wind rush")
	ok(not (other["road_tarmac"] as AudioStreamPlayer3D).playing and not (other["wind_rush"] as AudioStreamPlayer3D).playing, "a far car plays road and wind (own car only)")
	a.call("set_car_surface", "p1", "gravel")
	ok("gravel_spray" in a.call("playing_names"), "going onto gravel at speed throws no spray")
	for k in 10:
		a.call("update", 0.05)
	ok((own["road_gravel"] as AudioStreamPlayer3D).playing and not (own["road_tarmac"] as AudioStreamPlayer3D).playing, "gravel does not swap the road roll")
	ok(not (own["scrape_loop"] as AudioStreamPlayer3D).playing, "scrape plays with no wall")
	a.call("set_car_scrape", "p1", 0.8)
	for k in 5:
		a.call("update", 0.05)
	ok((own["scrape_loop"] as AudioStreamPlayer3D).playing, "a wall slide plays no scrape")
	a.call("set_car_scrape", "p1", 0.0)
	for k in 5:
		a.call("update", 0.05)
	ok(not (own["scrape_loop"] as AudioStreamPlayer3D).playing, "scrape keeps playing off the wall")
	# squeal steps: a light slide plays the light squeal, a full slide the heavy one
	a.call("set_car_state", "p1", 0.6, 1.0, 0.9, 0.25, false)
	for k in 5:
		a.call("update", 0.05)
	ok((own["tyre_squeal_light"] as AudioStreamPlayer3D).playing and not (own["tyre_squeal_heavy"] as AudioStreamPlayer3D).playing, "a light slide is not the light squeal")
	a.call("set_car_state", "p1", 0.6, 1.0, 0.9, 1.0, false)
	for k in 5:
		a.call("update", 0.05)
	ok((own["tyre_squeal_heavy"] as AudioStreamPlayer3D).playing and not (own["tyre_squeal_light"] as AudioStreamPlayer3D).playing, "a full slide is not the heavy squeal")
	# impacts bring their recorded layers
	var bus := Events.bus()
	bus.contact.emit("p1", "d1", 14.0, Vector3.ZERO)
	ok("crash_metal" in a.call("playing_names"), "a heavy contact plays no recorded crunch")
	bus.wreck.emit("p1", Vector3.ZERO, 20.0)
	ok("glass_break" in a.call("playing_names"), "a wreck plays no glass")
	a.call("stop_all")
	root.remove_child(a)
	a.free()
	root.remove_child(holder)
	holder.free()


func _ambience() -> void:
	var a := _add("phone")
	var before := a.get_child_count()
	ok(bool(a.call("ambience", "saltline")), "ambience saltline refused")
	ok(a.get_child_count() == before + 1, "ambience made no player")
	for k in 20:
		a.call("update", 0.1)
	ok(int(a.call("ambience_voices_playing")) == 1, "the saltline bed is not playing")
	ok(not bool(a.call("ambience", "no_such_place")), "an unknown ambience was accepted")
	ok(a.call("ambience_bed") == "amb_saltline", "an unknown ambience changed the bed")
	a.call("ambience", "city")
	a.call("update", 0.5)
	ok(int(a.call("ambience_voices_playing")) == 2, "beds do not crossfade (both should sound mid fade)")
	for k in 40:
		a.call("update", 0.1)
	ok(int(a.call("ambience_voices_playing")) == 1 and a.get_child_count() == before + 1, "the old bed was not removed after its fade")
	for n: String in ["crowd", "pit", "startline", "amb_machinery", "gulls"]:
		ok(bool(a.call("ambience", n)), "ambience %s refused" % n)
	var holder := Node3D.new()
	root.add_child(holder)
	var c0 := a.get_child_count()
	var id1: int = a.call("add_ambience_emitter", "machinery", Vector3(10, 0, 0), 60.0)
	var id2: int = a.call("add_ambience_emitter", "crowd", Vector3(-20, 0, 5), 80.0)
	ok(id1 > 0 and id2 > 0 and id1 != id2, "emitters got no ids")
	ok(a.get_child_count() == c0 + 2, "emitters made no players")
	var p: AudioStreamPlayer3D = null
	for ch: Node in a.get_children():
		if ch is AudioStreamPlayer3D and (ch as AudioStreamPlayer3D).stream == a.call("stream", "amb_machinery"):
			p = ch
	ok(p != null and p.playing and is_equal_approx(p.max_distance, 60.0) and p.global_position.is_equal_approx(Vector3(10, 0, 0)), "machinery emitter not placed and playing with its radius")
	ok(int(a.call("add_ambience_emitter", "nowhere", Vector3.ZERO, 10.0)) == 0, "an unknown emitter was made")
	ok(a.get_child_count() == c0 + 2, "an unknown emitter left a player")
	ok(bool(a.call("cheer")), "the cheer did not play by a crowd emitter")
	a.call("remove_ambience_emitter", id1)
	ok(a.get_child_count() == c0 + 1 and not a.call("ambience_emitters").has(id1), "removing an emitter left its player")
	a.call("clear_ambience")
	ok(a.call("ambience_emitters").is_empty(), "clear_ambience left emitters")
	for k in 30:
		a.call("update", 0.1)
	ok(int(a.call("ambience_voices_playing")) == 0, "ambience still sounds after clear_ambience")
	ok(not bool(a.call("cheer")), "the cheer played with no crowd")
	a.call("ambience", "crowd")
	a.call("add_ambience_emitter", "gulls", Vector3.ZERO, 30.0)
	a.call("update", 0.1)
	var players := []
	for ch: Node in a.get_children():
		players.append(ch)
	root.remove_child(a)
	ok(not bool(a.call("anything_playing")), "ambience kept playing after exit")
	var alive := 0
	for q: Variant in players:
		if is_instance_valid(q):
			alive += 1
	ok(alive == 0, "%d ambience players not freed on exit" % alive)
	a.free()
	root.remove_child(holder)
	holder.free()


## One sound set serves phone and desktop: it must fit the phone base budget.
func _phone_budget() -> void:
	var doc := _manifest_doc()
	var total := 0
	for e: Dictionary in doc["files"]:
		var f := FileAccess.open(e["file"], FileAccess.READ)
		total += f.get_length() if f != null else 0
	ok(total < PHONE_BUDGET_BYTES, "sound is %.1f MB, over the 30 MB phone budget" % (total / 1048576.0))
	var dirs := ["res://games/unleashed/audio/sounds", "res://games/unleashed/audio/music", "res://games/unleashed/audio/ambience"]
	var on_disk := 0
	for d: String in dirs:
		for f: String in DirAccess.get_files_at(d):
			if f.ends_with(".import"):
				continue
			on_disk += 1
			var listed := false
			for e: Dictionary in doc["files"]:
				if str(e["file"]) == d + "/" + f:
					listed = true
					break
			ok(listed, "sound file %s/%s is not in the manifest" % [d, f])
	ok(on_disk == doc["files"].size(), "%d sound files on disk, %d in the manifest" % [on_disk, doc["files"].size()])


# ---------------------------------------------------------------- third pass

const LAYER_PITCH_MAX := 1.4  # worst on load layer pitch over a car's rev range (most sets stay under 1.3)
const WHINE_WORDS_Z := 2.5


func _engine_sets() -> void:
	var roster: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ROSTER))
	var doc: Dictionary = Audio.characters()
	var sets: Dictionary = doc.get("sets", {})
	var tunes: Dictionary = doc.get("tunes", {})
	var man := {}
	for e: Dictionary in _manifest_doc()["files"]:
		man[e["name"]] = e
	var all_sets := {}
	for k: String in doc.get("characters", {}):
		all_sets[k] = doc["characters"][k]
	for k: String in sets:
		all_sets[k] = sets[k]
	# every loop a set names exists, is a loop, loops cleanly and was heard as what it is
	for k: String in all_sets:
		var c: Dictionary = all_sets[k]
		var names := []
		if bool(c.get("hover", false)):
			if c.has("turbine"):
				names = [str(c["turbine"]), str(c["whine"]), str(c["hum"])]
				for r: String in ["pitch", "whine_pitch"]:
					var pr: Array = c[r]
					ok(float(pr[0]) >= 0.8 and float(pr[1]) <= 1.25 and float(pr[0]) < float(pr[1]), "hover set %s %s %s is not within 0.8 to 1.25" % [k, r, str(pr)])
		else:
			names = (c["layers"] as Array).duplicate()
			ok(names.size() == Audio.LAYERS.size(), "set %s has %d layers, not %d" % [k, names.size(), Audio.LAYERS.size()])
			for i in (c["layer_hz"] as Array).size() - 1:
				ok(float(c["layer_hz"][i]) < float(c["layer_hz"][i + 1]), "set %s layers are not in rising order" % k)
			for o: String in ["overrun", "overrun_low"]:
				if not str(c.get(o, "")).is_empty():
					names.append(str(c[o]))
					ok(float(c.get(o + "_hz", 0.0)) > 0.0, "set %s %s has no frequency" % [k, o])
		for n: String in names:
			ok(man.has(n) and n in Audio.LOOPS, "set %s loop %s is not a manifest loop" % [k, n])
			if not man.has(n):
				continue
			var e: Dictionary = man[n]
			ok(FileAccess.file_exists(str(e["file"])), "set %s file %s is missing" % [k, str(e["file"])])
			ok(bool(e["loop"]) and float(e.get("seam_ratio", 99.0)) <= 1.0, "set %s loop %s does not loop cleanly (seam %s)" % [k, n, str(e.get("seam_ratio", ""))])
			ok(bool(e.get("recorded", false)) and not (e.get("sources", []) as Array).is_empty(), "set %s loop %s names no recording" % [k, n])
			var es: Dictionary = e.get("earshot", {})
			if n.begins_with("hover_") and n != "hover_hum":
				ok(str(es.get("words", "")) == "an electric motor whine" and float(es.get("z", 0.0)) >= WHINE_WORDS_Z,
						"hover whine %s not heard as an electric motor whine (z %s)" % [n, str(es.get("z", ""))])
	# every roster car: a tune, a set that exists, a pitch range that keeps every loop near its recording
	var seen := {}
	for c: Dictionary in roster["cars"]:
		var id := str(c["id"])
		var hover := bool(c.get("hover", false))
		ok(tunes.has(id), "roster car %s has no tune" % id)
		var t: Dictionary = tunes.get(id, {})
		var sn := str(t.get("set", ""))
		ok(sn.is_empty() or (sets.has(sn) and bool(sets[sn].get("hover", false)) == hover), "roster car %s tune names set %s, not a %s set" % [id, sn, "hover" if hover else "wheeled"])
		var d: Dictionary = Audio.car_data(id, hover)
		var key := ""
		if hover:
			ok(d.has("turbine") and d.has("whine"), "hover car %s has no whine set" % id)
			var pr: Array = d.get("pitch", [])
			ok(pr.size() == 2 and float(pr[0]) >= 0.8 and float(pr[1]) <= 1.25, "hover car %s pitch range %s is outside 0.8 to 1.25" % [id, str(pr)])
			key = "%s %s %s" % [str(d.get("turbine", "")), str(pr), str(d.get("whine_gain", ""))]
		else:
			var lhz: Array = d["layer_hz"]
			var rhz: Array = d["rev_hz"]
			var worst := 1.0
			for k in 201:
				var hz := lerpf(float(rhz[0]), float(rhz[1]), k / 200.0)
				var w: Array = Audio.layer_weights(hz, lhz)
				var on := 0
				for i in w.size():
					if float(w[i]) > 0.001:
						on += 1
					if float(w[i]) > 0.1:
						var r := hz / float(lhz[i])
						worst = maxf(worst, maxf(r, 1.0 / r))
				ok(on >= 1 and on <= 2, "car %s plays %d layers at %.0f Hz" % [id, on, hz])
			ok(worst <= LAYER_PITCH_MAX, "car %s pitches a layer %.2f times from its recording" % [id, worst])
			key = "%s %s %s" % [str(d["layers"][0]), str(rhz), str(d.get("overrun_gain", ""))]
		ok(not seen.has(key), "cars %s and %s sound the same (%s)" % [str(seen.get(key, "")), id, key])
		seen[key] = id


## Each roster car, registered, plays its own set's recordings within their pitch ranges.
func _car_tunes_play() -> void:
	var roster: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ROSTER))
	var a := _add("desktop")
	var holder := Node3D.new()
	root.add_child(holder)
	a.call("set_listener_position", Vector3.ZERO)
	var played := {}
	for c: Dictionary in roster["cars"]:
		var id := str(c["id"])
		var hover := bool(c.get("hover", false))
		var n := Node3D.new()
		holder.add_child(n)
		n.position = Vector3(3, 0, 0)
		a.call("register_car", "t_" + id, n, hover, id)
		var d: Dictionary = Audio.car_data(id, hover)
		var slot := "hover_turbine" if hover else "eng_idle"
		var want := str(d["turbine"]) if hover else str(d["layers"][0])
		ok(_layer_stream(a, "t_" + id, slot) == want, "car %s plays %s in %s, not %s" % [id, _layer_stream(a, "t_" + id, slot), slot, want])
		for rv: float in [0.0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1.0]:
			for th: float in [1.0, 0.0]:
				a.call("set_car_state", "t_" + id, rv, th, rv, 0.0, false)
				for k in 8:
					a.call("update", 0.05)
				var pl: Dictionary = a.get("_cars")["t_" + id]["players"]
				for s: String in pl:
					var p := pl[s] as AudioStreamPlayer3D
					if not p.playing:
						continue
					played[s] = true
					if s in Audio.LAYERS:
						ok(p.pitch_scale <= LAYER_PITCH_MAX and p.pitch_scale >= 1.0 / LAYER_PITCH_MAX, "car %s layer %s pitched %.2f at rev %.1f" % [id, s, p.pitch_scale, rv])
					elif s in Audio.OVERRUNS or s in Audio.HOVER_SLOTS:
						ok(p.pitch_scale >= 0.79 and p.pitch_scale <= 1.26, "car %s loop %s pitched %.2f at rev %.1f" % [id, s, p.pitch_scale, rv])
		ok(int(a.call("voices_playing")) <= int(a.get("cap")), "car %s broke the voice cap" % id)
		a.call("unregister_car", "t_" + id)
	for s: String in Audio.LAYERS + ["eng_overrun", "eng_overrun_low", "hover_turbine", "hover_whine", "hover_hum"]:
		ok(played.has(s), "no roster car ever played the %s slot" % s)
	root.remove_child(a)
	a.free()
	root.remove_child(holder)
	holder.free()


# ---------------------------------------------------------------- songs

const SONG_TP_MAX := -1.5
const SONG_PLAYED_LUFS := {"race": -16.0, "menu": -18.0}


func _songs() -> void:
	var doc := _manifest_doc()
	var songs: Array = doc.get("songs", [])
	var man := {}
	for e: Dictionary in doc["files"]:
		man[e["name"]] = e
	ok(Audio.songs_for("menu").size() >= 1, "no menu song listed")
	ok(Audio.songs_for("race").size() >= 2, "fewer than two race songs listed")
	ok(Audio.SONGS.size() == songs.size(), "audio.gd reads %d songs, the manifest lists %d" % [Audio.SONGS.size(), songs.size()])
	var ids := {}
	for s: Dictionary in songs:
		var nm := str(s.get("name", ""))
		ok(not str(s.get("title", "")).is_empty() and not str(s.get("genre", "")).is_empty(), "song %s has no title or genre" % nm)
		ok(str(s.get("plays", "")) in ["menu", "race"], "song %s plays in %s" % [nm, str(s.get("plays", ""))])
		ok(not ids.has(str(s["id"])), "song id %s listed twice" % str(s["id"]))
		ids[str(s["id"])] = true
		ok(man.has(nm) and nm in Audio.MUSIC, "song %s is not a manifest music file" % nm)
		ok(FileAccess.file_exists(str(s["file"])) and Audio.path_of(nm) == str(s["file"]), "song file %s missing or not where audio.gd looks" % str(s["file"]))
		var st := ResourceLoader.load(str(s["file"]), "", ResourceLoader.CACHE_MODE_IGNORE) as AudioStreamOggVorbis
		ok(st != null and st.get_length() > 30.0, "song %s does not load as a song" % nm)
		if st != null:
			ok(absf(st.get_length() - float(s["seconds"])) < 0.5, "song %s is %.1f s, the list says %.1f" % [nm, st.get_length(), float(s["seconds"])])
		if not man.has(nm):
			continue
		var e: Dictionary = man[nm]
		ok(float(e["true_peak_dbtp"]) <= SONG_TP_MAX, "song %s peaks at %.1f dBTP, over %.1f" % [nm, float(e["true_peak_dbtp"]), SONG_TP_MAX])
		var want: float = SONG_PLAYED_LUFS.get(str(s["plays"]), -18.0)
		ok(absf(float(e.get("as_played_lufs", 0.0)) - want) <= 1.0, "song %s plays at %s LUFS, not %.0f" % [nm, str(e.get("as_played_lufs", "")), want])
		ok(float(e["integrated_lufs"]) > -24.0, "song %s is too quiet (%s LUFS)" % [nm, str(e["integrated_lufs"])])


func _song_playback() -> void:
	var a := _add("phone")
	var menu_id := str(Audio.songs_for("menu")[0]["id"])
	a.call("music", "menu")
	a.call("update", 0.1)
	ok(str((a.call("music_track") as Dictionary).get("id", "")) == menu_id, "menu mode does not play the menu song")
	ok(str((a.call("music_track") as Dictionary).get("title", "")) != "", "music_track gives no title")
	var race_ids := Audio.songs_for("race").map(func(s: Dictionary) -> String: return str(s["id"]))
	var last := ""
	for i in 6:
		a.call("music", "race")
		for k in 5:
			a.call("update", 0.1)
		var id := str((a.call("music_track") as Dictionary).get("id", ""))
		ok(id in race_ids, "race mode plays %s, not a race song" % id)
		ok(id != last, "two races in a row started the same song %s" % id)
		last = id
		a.call("music", "off")
		for k in 30:
			a.call("update", 0.1)
		ok((a.call("music_track") as Dictionary).is_empty(), "music off still has a song playing")
	a.call("music", "race")
	a.call("update", 0.1)
	var first := str((a.call("music_track") as Dictionary).get("id", ""))
	# the song nears its end: the playlist moves on
	var secs := 0.0
	for s: Dictionary in Audio.SONGS:
		if str(s["id"]) == first:
			secs = float(s["seconds"])
	a.set("_song_t", secs - 1.0)
	for k in 4:
		a.call("update", 0.25)
	var after := str((a.call("music_track") as Dictionary).get("id", ""))
	ok(after != first and after in race_ids, "a race song ending did not move to the next (%s then %s)" % [first, after])
	ok(bool(a.call("music_next")), "music_next did nothing in a race")
	ok(str((a.call("music_track") as Dictionary).get("id", "")) != after, "music_next did not change the song")
	# a pause (stop_all) then race again: the same song carries on
	var before := str((a.call("music_track") as Dictionary).get("id", ""))
	a.call("stop_all")
	ok((a.call("music_track") as Dictionary).is_empty(), "stop_all left a song playing")
	a.call("music", "race")
	ok(str((a.call("music_track") as Dictionary).get("id", "")) == before, "after a pause the race song changed")
	a.call("set_intensity", 1.0)
	for k in 20:
		a.call("update", 0.1)
	ok(float(a.call("music_filter_cutoff")) < 6000.0 and float(a.call("intensity")) == 1.0, "intensity lift opened the race filter too far")
	root.remove_child(a)
	a.free()
