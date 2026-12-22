extends SceneTree
## Release check: a public pack must not contain the admin bypass. Final line:
##   RELEASE PASS <n> checks   or   RELEASE FAIL <reason>
## Run: godot --headless --path <project> --script res://games/unleashed/tests/release_check.gd
## Options after "--":  presets=<export_presets.cfg path>   pack=<built .pck or .zip to scan>
##
## What it proves
##  1. Export filter: the release preset "pack_release" exists, and every file of
##     res://games/unleashed/admin/ (scripts, data, uids) and of res://games/unleashed/tests/ is matched by
##     its exclude_filter ("games/unleashed/admin/*", "games/unleashed/tests/*"), so the exported
##     pack is built without them. The plain "pack" preset keeps admin for the owner's test builds and is
##     not held to this; any other preset whose name ends in "release" is.
##  2. Source: nothing outside admin/ and tests/ names the admin files except the one guarded
##     load in progress/admin_loader.gd, and nothing outside economy/ and admin/ calls an admin_*
##     door of the economy.
##  3. Behaviour: with the admin folder gone, the loader returns nothing (acted out by pointing it
##     at a missing path), so menus show no admin entry.
##  4. A built pack, when given with pack=, holds no byte string "unleashed/admin/" (pck and zip
##     both store file names in the clear).
## How the pack is built without it: export_presets.cfg preset "pack_release" has
##   exclude_filter="project.godot,card/*,art_src/*,design/*,build/*,*.md,games/unleashed/admin/*,games/unleashed/tests/*"
## and Godot leaves every matching file out of the .pck/.zip. The dev tree keeps the folder.

const G := "res://games/unleashed"
const ADMIN_DIR := "res://games/unleashed/admin"
const TESTS_DIR := "res://games/unleashed/tests"
const LOADER := "res://games/unleashed/progress/admin_loader.gd"
const Loader := preload("res://games/unleashed/progress/admin_loader.gd")
const NAMES := ["games/unleashed/admin", "admin_core", "admin_panel", "admin_trigger", "set_code.gd"]
const RELEASE_PRESET := "pack_release"
const DOORS := ["admin_grant_coins", "admin_grant_embers", "admin_give_item", "admin_set_stars",
		"admin_set_district", "admin_reset_rivals", "admin_store_grant", "admin_reset_game", "apply_admin",
		"admin_grant_car", "admin_set_mastery", "admin_set_skill_rank", "admin_set_unlock_counter", "admin_open_window",
		"admin_close_window", "admin_mark_trial", "admin_finish_odyssey", "admin_clock_offset", "admin_reset_calendar"]

var checks := 0
var problems: Array[String] = []


func _initialize() -> void:
	var presets := ProjectSettings.globalize_path("res://export_presets.cfg")
	var pack := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("presets="):
			presets = arg.trim_prefix("presets=")
		elif arg.begins_with("pack="):
			pack = arg.trim_prefix("pack=")
	var admin_files := _walk(ADMIN_DIR)
	ok(admin_files.size() >= 4, "the admin folder lists %d files (expected the panel, core, trigger and data)" % admin_files.size())
	_check_filter(presets, admin_files, _walk(TESTS_DIR))
	_check_sources()
	_check_behaviour()
	if not pack.is_empty():
		_check_pack(pack)
	if problems.is_empty():
		print("RELEASE PASS %d checks" % checks)
		quit(0)
	else:
		for p in problems:
			print("  - " + p)
		print("RELEASE FAIL " + problems[0])
		quit(1)


func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond:
		problems.append(what)


func _walk(dir: String) -> Array[String]:
	var out: Array[String] = []
	for f in DirAccess.get_files_at(dir):
		out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_walk(dir.path_join(d)))
	return out


# ---- 1. export filter ----

static func filter_hits(path: String, filters: PackedStringArray) -> bool:
	var rel := path.trim_prefix("res://")
	for f in filters:
		var pat := f.strip_edges()
		if pat.is_empty():
			continue
		if rel.matchn(pat) or path.matchn(pat) or rel.get_file().matchn(pat):
			return true
	return false


func _check_filter(presets_path: String, admin_files: Array[String], test_files: Array[String]) -> void:
	var cfg := ConfigFile.new()
	if cfg.load(presets_path) != OK:
		ok(false, "cannot read export presets at " + presets_path)
		return
	var found := 0
	var release_found := false
	for section in cfg.get_sections():
		if section.ends_with(".options") or not section.begins_with("preset."):
			continue
		found += 1
		var name := String(cfg.get_value(section, "name", section))
		if name == RELEASE_PRESET:
			release_found = true
		# Only release presets are held to the rule; "pack" keeps admin in for the owner's test builds.
		if not (name == RELEASE_PRESET or name.ends_with("release")):
			continue
		var mode := String(cfg.get_value(section, "export_filter", "all_resources"))
		var filters := String(cfg.get_value(section, "exclude_filter", "")).split(",")
		for path in admin_files:
			ok(filter_hits(path, filters), "preset '%s' does not exclude %s: add games/unleashed/admin/* to its exclude_filter" % [name, path])
		for path in test_files:
			ok(filter_hits(path, filters), "preset '%s' does not exclude %s: add games/unleashed/tests/* to its exclude_filter" % [name, path])
		if mode == "resources":
			var listed := PackedStringArray(cfg.get_value(section, "export_files", PackedStringArray()))
			for p in listed:
				ok(not p.contains("unleashed/admin"), "preset '%s' lists %s for export" % [name, p])
	ok(found > 0, "no export preset found in " + presets_path)
	ok(release_found, "no release preset named '%s' in %s" % [RELEASE_PRESET, presets_path])


# ---- 2. sources ----

func _check_sources() -> void:
	var seen_loader := false
	for path in _walk(G):
		if path.begins_with(ADMIN_DIR + "/") or path.begins_with(G + "/tests/"):
			continue
		if not (path.ends_with(".gd") or path.ends_with(".tscn") or path.ends_with(".tres") or path.ends_with(".json") or path.ends_with(".cfg")):
			continue
		var text := FileAccess.get_file_as_string(path)
		if path == LOADER:
			seen_loader = true
			ok(text.contains("ResourceLoader.exists"), "admin_loader.gd must guard its load with ResourceLoader.exists")
			continue
		for n in NAMES:
			ok(not text.contains(n), "%s refers to '%s'; only progress/admin_loader.gd may" % [path, n])
		if not path.begins_with(G + "/economy/"):
			for d in DOORS:
				ok(not text.contains(d), "%s calls the economy admin door '%s'" % [path, d])
	ok(seen_loader, "progress/admin_loader.gd is missing")


# ---- 3. behaviour ----

func _check_behaviour() -> void:
	ok(Loader.available(), "dev tree: loader should find the admin folder")
	var saved_panel: String = Loader.panel_path
	var saved_trigger: String = Loader.trigger_path
	Loader.panel_path = "res://games/unleashed/admin/__removed__/admin_panel.gd"
	Loader.trigger_path = "res://games/unleashed/admin/__removed__/admin_trigger.gd"
	ok(not Loader.available(), "release: loader must report no admin")
	ok(Loader.make_trigger() == null and Loader.make_panel(null) == null, "release: loader hands out nothing")
	Loader.panel_path = saved_panel
	Loader.trigger_path = saved_trigger


# ---- 4. a built pack ----

func _check_pack(pack: String) -> void:
	var bytes := FileAccess.get_file_as_bytes(pack)
	ok(bytes.size() > 0, "cannot read pack " + pack)
	var needle := "unleashed/admin/".to_utf8_buffer()
	var hit := _find(bytes, needle)
	ok(hit < 0, "pack %s contains admin files (byte offset %d)" % [pack, hit])
	# the pack should hold the game, or the scan proves nothing
	ok(_find(bytes, "unleashed/".to_utf8_buffer()) >= 0, "pack %s holds no game files; the scan proves nothing" % pack)


static func _find(hay: PackedByteArray, needle: PackedByteArray) -> int:
	var n := needle.size()
	var first := needle[0]
	var limit := hay.size() - n
	var i := 0
	while i <= limit:
		if hay[i] == first:
			var j := 1
			while j < n and hay[i + j] == needle[j]:
				j += 1
			if j == n:
				return i
		i += 1
	return -1
