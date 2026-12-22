extends SceneTree
## The style and quality gate (S24, DESIGN.md section 7A), headless:
##   godot --headless --path <project> --script res://games/unleashed/tests/style_check.gd
##   ... -- --strict-all     hold every file to strict (the lead's switch; also quality/gate.json)
##
## Strict scope (quality/gate.json strict_paths, today games/unleashed/style/)
## must pass; problems anywhere else are listed as REPORT lines with the slice
## that owns the file, and do not fail the run until the lead switches the
## gate to strict everywhere. Full list: <project>/build/style/style_report.txt.
## Last line: STYLE PASS <n> checks, or STYLE FAIL <count> problems.

const Checker := preload("res://games/unleashed/quality/checker.gd")
const GAME := "res://games/unleashed/"
const GATE := "res://games/unleashed/quality/gate.json"
const SHOWCASE := "res://games/unleashed/style/showcase.tscn"
const MENU_APP := "res://games/unleashed/ui/menus/menu_app.gd"
const RACE_DEMO := "res://games/unleashed/race/race_demo.tscn"

var c: Checker


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	c = Checker.new()
	_read_gate()
	_static_checks()
	await _showcase_checks()
	await _menu_checks()
	await _race_checks()
	_scene_material_checks()
	_finish()


func _read_gate() -> void:
	if FileAccess.file_exists(GATE):
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(GATE))
		if data is Dictionary:
			c.strict_prefixes = data.get("strict_paths", c.strict_prefixes)
			c.strict_all = bool(data.get("strict_everywhere", false))
	if OS.get_cmdline_user_args().has("--strict-all"):
		c.strict_all = true
	print("style_check: strict on %s" % ("everything" if c.strict_all else ", ".join(c.strict_prefixes)))


func _static_checks() -> void:
	c.check_contrast()
	for path: String in Checker.files_under(GAME, [".godot/"]):
		var ext := path.get_extension().to_lower()
		if ext == "import" or ext == "uid":
			continue
		if not Checker.shipped(path):
			continue
		if ext == "gd":
			c.check_script(path)
		elif ext == "tscn":
			c.check_scene_file(path)
		if Checker.ASSET_EXT.has(ext):
			c.check_credits(path)
			if ext in ["png", "jpg", "jpeg", "webp", "exr", "hdr", "tga", "bmp"]:
				c.check_texture_import(path)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _viewport(size: Vector2i) -> SubViewport:
	var vp := SubViewport.new()
	vp.size = size
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	return vp


## The showcase is the reference: wide and phone, held to strict.
func _showcase_checks() -> void:
	for shape: Array in [[Vector2i(1440, 900), false], [Vector2i(390, 844), true], [Vector2i(844, 390), true]]:
		var vp := _viewport(shape[0])
		var page: Control = (load(SHOWCASE) as PackedScene).instantiate()
		page.set("dp", 1.0)
		vp.add_child(page)
		await _frames(4)
		# Check the whole page, not only what fits on screen.
		vp.size = Vector2i(vp.size.x, mini(16000, ceili(float(page.call("content_height")))))
		await _frames(4)
		c.check_tree(page, SHOWCASE, 1.0, shape[1])
		vp.queue_free()
		await _frames(1)


## Every menu screen, at phone portrait, phone landscape and wide (S9's menus).
func _menu_checks() -> void:
	if not ResourceLoader.exists(MENU_APP):
		return
	var app_script: GDScript = load(MENU_APP)
	var screens: Dictionary = app_script.get_script_constant_map().get("SCREENS", {})
	for shape: Array in [[Vector2i(412, 844), true], [Vector2i(844, 390), true], [Vector2i(1280, 720), false]]:
		app_script.set("dp_override", 1.0)
		for screen: String in screens:
			var vp := _viewport(shape[0])
			var app: Control = app_script.new()
			vp.add_child(app)
			await _frames(2)
			app.call("open", screen)
			await _frames(4)
			c.check_tree(app, screens[screen], 1.0, shape[1])
			vp.queue_free()
			await _frames(1)
	app_script.set("dp_override", 0.0)


## The race scene's HUD and its 3D materials (S3's scene).
func _race_checks() -> void:
	if not ResourceLoader.exists(RACE_DEMO):
		return
	var vp := _viewport(Vector2i(1600, 900))
	vp.own_world_3d = true
	var race: Node = (load(RACE_DEMO) as PackedScene).instantiate()
	vp.add_child(race)
	await _frames(30)
	c.check_tree(race, RACE_DEMO, 1.0, false)
	c.check_materials(race, RACE_DEMO)
	vp.queue_free()
	await _frames(2)


## 3D scenes and models: textures on materials need mipmaps.
func _scene_material_checks() -> void:
	for path: String in Checker.files_under(GAME, [".godot/"]):
		if not Checker.shipped(path) or path == RACE_DEMO or path == SHOWCASE:
			continue
		var ext := path.get_extension().to_lower()
		if ext != "tscn" and ext != "glb" and ext != "gltf":
			continue
		var res := load(path)
		if not res is PackedScene:
			continue
		var node := (res as PackedScene).instantiate()
		if node == null:
			continue
		c.check_materials(node, path)
		node.free()


func _finish() -> void:
	var strict := c.strict_problems()
	var report := c.report_problems()
	var lines := PackedStringArray()
	for p: Dictionary in strict:
		var l := "STRICT %s" % Checker.line_of(p)
		print(l)
		lines.append(l)
	var by_owner := {}
	for p: Dictionary in report:
		by_owner[p["owner"]] = by_owner.get(p["owner"], 0) + 1
		lines.append("REPORT [%s] %s" % [p["owner"], Checker.line_of(p)])
	var owners := by_owner.keys()
	owners.sort()
	for o: String in owners:
		print("REPORT %s: %d problems (report only)" % [o, by_owner[o]])
	var shown := 0
	for p: Dictionary in report:
		if shown < 40:
			print("REPORT [%s] %s" % [p["owner"], Checker.line_of(p)])
		shown += 1
	if shown > 40:
		print("REPORT ... %d more in build/style/style_report.txt" % (shown - 40))
	var out := ProjectSettings.globalize_path("res://").path_join("build/style")
	DirAccess.make_dir_recursive_absolute(out)
	var f := FileAccess.open(out.path_join("style_report.txt"), FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(lines) + "\n")
		f.close()
	if strict.is_empty():
		print("STYLE PASS %d checks" % c.checks)
		quit(0)
	else:
		print("STYLE FAIL %d problems" % strict.size())
		quit(1)
