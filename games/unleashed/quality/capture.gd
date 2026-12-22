extends SceneTree
## Screenshot review kit (DESIGN.md section 7A, review gates 1 and 2).
## Captures the style showcase, every menu screen, race views and track views
## at wide and phone shapes, then lays them out on a contact sheet for a
## reviewer (quality/CHECKLIST.md) or an independent critic (quality/CRITIC.md).
##
## Run in a window (not headless), on each renderer:
##   godot --path <project> --script res://games/unleashed/quality/capture.gd -- --set=showcase
##   godot --path <project> --rendering-method gl_compatibility --script res://games/unleashed/quality/capture.gd -- --set=review
## --set=showcase  -> <project>/build/style/      (the design system page)
## --set=review    -> <project>/build/review/     (menus, race, tracks, contact sheet)
## --set=all       -> both
## --out=<dir>     overrides the folder. File names end in the renderer used.

const Style := preload("res://games/unleashed/style/style.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const SHOWCASE := "res://games/unleashed/style/showcase.tscn"
const MENU_APP := "res://games/unleashed/ui/menus/menu_app.gd"
const RACE_DEMO := "res://games/unleashed/race/race_demo.tscn"
const SANDBOX := "res://games/unleashed/sandbox/sandbox.tscn"
const TRACKS := "res://games/unleashed/tracks/"

## Shapes: name -> [pixels, pixels per dp].
const SHAPES := {
	"wide": [Vector2i(1600, 900), 1.25],
	"phone_land": [Vector2i(1688, 780), 2.0],
	"phone_port": [Vector2i(780, 1688), 2.0],
}

var out_dir := ""
var renderer := ""
var shots: Array = []  # [section, label, path]


func _initialize() -> void:
	_run.call_deferred()


func _arg(name: String, fallback: String) -> String:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % name):
			return a.split("=", true, 1)[1]
	return fallback


func _run() -> void:
	renderer = "compat" if RenderingServer.get_current_rendering_method() == "gl_compatibility" else "forward"
	var which := _arg("set", "showcase")
	var base := ProjectSettings.globalize_path("res://").path_join("build")
	if which in ["showcase", "all"]:
		out_dir = _arg("out", base.path_join("style"))
		DirAccess.make_dir_recursive_absolute(out_dir)
		await _showcase()
	if which in ["review", "all"]:
		out_dir = _arg("out", base.path_join("review"))
		DirAccess.make_dir_recursive_absolute(out_dir)
		shots.clear()
		await _menus()
		await _scene_views("race", RACE_DEMO, [2.0, 7.0])
		await _scene_views("sandbox", SANDBOX, [2.0])
		await _tracks()
		await _contact_sheet()
	print("CAPTURE DONE %s" % out_dir)
	quit(0)


func _viewport(px: Vector2i, world: bool = false) -> SubViewport:
	var vp := SubViewport.new()
	vp.size = px
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.transparent_bg = false
	vp.own_world_3d = world
	if renderer != "compat":
		vp.msaa_2d = Viewport.MSAA_4X
	root.add_child(vp)
	return vp


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _seconds(s: float) -> void:
	await create_timer(s).timeout


func _grab(vp: SubViewport) -> Image:
	await RenderingServer.frame_post_draw
	return vp.get_texture().get_image()


func _save(img: Image, file: String, section: String, label: String) -> String:
	var path := out_dir.path_join(file)
	img.save_png(path)
	shots.append([section, label, path])
	print("saved %s (%dx%d)" % [path, img.get_width(), img.get_height()])
	return path


# --- Showcase -------------------------------------------------------------------------

func _showcase() -> void:
	for shape: Array in [["wide", Vector2(1440, 900), 1.0], ["phone", Vector2(390, 844), 2.0]]:
		var dp: float = shape[2]
		var screen: Vector2 = shape[1]
		var vp := _viewport(Vector2i(roundi(screen.x * dp), roundi(screen.y * dp)))
		var page: Control = (load(SHOWCASE) as PackedScene).instantiate()
		page.set("dp", dp)
		page.set("whole_page", true)
		vp.add_child(page)
		await _frames(6)
		var h: float = page.call("content_height")
		var parts := ceili(h / screen.y)
		var name := "showcase_%s_%s" % [shape[0], renderer]
		var whole := Image.create(vp.size.x, ceili(h * dp), false, Image.FORMAT_RGBA8)
		for i in parts:
			var y := minf(i * screen.y, h - screen.y)
			page.call("scroll_to", y)
			await _frames(3)
			var img := await _grab(vp)
			img.convert(Image.FORMAT_RGBA8)
			img.save_png(out_dir.path_join("%s_part%02d.png" % [name, i + 1]))
			whole.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i(0, roundi(y * dp)))
		_save(whole, name + ".png", "showcase", name)
		print("showcase %s: %d dp tall, %d parts" % [shape[0], roundi(h), parts])
		vp.queue_free()
		await _frames(2)


# --- Menus ---------------------------------------------------------------------------------

func _menus() -> void:
	if not ResourceLoader.exists(MENU_APP):
		print("skipped menus: %s not found" % MENU_APP)
		return
	var app_script: GDScript = load(MENU_APP)
	var screens: Dictionary = app_script.get_script_constant_map().get("SCREENS", {})
	for shape: String in SHAPES:
		var px: Vector2i = SHAPES[shape][0]
		app_script.set("dp_override", SHAPES[shape][1])
		for screen: String in screens:
			var vp := _viewport(px)
			var app: Control = app_script.new()
			vp.add_child(app)
			await _frames(2)
			app.call("open", screen)
			await _seconds(0.5)
			var img := await _grab(vp)
			_save(img, "menu_%s_%s_%s.png" % [screen, shape, renderer], "menus", "%s, %s" % [screen, shape])
			vp.queue_free()
			await _frames(2)
	app_script.set("dp_override", 0.0)


# --- Race and sandbox ------------------------------------------------------------------------

func _scene_views(kind: String, path: String, times: Array) -> void:
	if not ResourceLoader.exists(path):
		print("skipped %s: %s not found" % [kind, path])
		return
	for shape: String in SHAPES:
		var vp := _viewport(SHAPES[shape][0], true)
		var scene: Node = (load(path) as PackedScene).instantiate()
		vp.add_child(scene)
		var waited := 0.0
		for t: float in times:
			await _seconds(t - waited)
			waited = t
			var img := await _grab(vp)
			_save(img, "%s_%s_%ds_%s.png" % [kind, shape, roundi(t), renderer], kind, "%s at %d s, %s" % [kind, roundi(t), shape])
		vp.queue_free()
		await _frames(4)


# --- Tracks ------------------------------------------------------------------------------------

func _tracks() -> void:
	var dir := DirAccess.open(TRACKS)
	if dir == null:
		print("skipped tracks: no tracks folder")
		return
	for id in dir.get_directories():
		var glb := TRACKS.path_join(id).path_join("track.glb")
		if not ResourceLoader.exists(glb):
			continue
		for shape: String in ["wide", "phone_land"]:
			var vp := _viewport(SHAPES[shape][0], true)
			var world := Node3D.new()
			vp.add_child(world)
			var track: Node3D = (load(glb) as PackedScene).instantiate()
			world.add_child(track)
			_light(world, id)
			var cams := _track_cams(track)
			var cam := Camera3D.new()
			cam.far = 4000.0
			cam.fov = 60.0
			world.add_child(cam)
			cam.current = true
			var i := 0
			for c: Transform3D in cams:
				cam.global_transform = c
				await _frames(8)
				var img := await _grab(vp)
				_save(img, "track_%s_cam%02d_%s_%s.png" % [id, i, shape, renderer], "tracks", "%s camera %d, %s" % [id, i, shape])
				i += 1
			vp.queue_free()
			await _frames(4)


## Camera points: the track's own cam_* empties when it has them, else three
## views around its bounds (until S13 exports cams).
func _track_cams(track: Node3D) -> Array:
	var out := []
	for n in track.find_children("cam_*", "Node3D", true, false):
		out.append((n as Node3D).global_transform)
	if not out.is_empty():
		return out.slice(0, 12)
	var box := AABB()
	var first := true
	for m in track.find_children("*", "MeshInstance3D", true, false):
		var b := (m as MeshInstance3D).global_transform * (m as MeshInstance3D).get_aabb()
		box = b if first else box.merge(b)
		first = false
	var c := box.get_center()
	var r := maxf(box.size.x, box.size.z) * 0.5
	for a: float in [0.6, 2.4, 4.2]:
		var eye := c + Vector3(cos(a) * r * 0.35, 6.0, sin(a) * r * 0.35)
		var look := c + Vector3(cos(a + 1.2) * r * 0.25, 0.0, sin(a + 1.2) * r * 0.25)
		out.append(Transform3D.IDENTITY.translated(eye).looking_at(look, Vector3.UP))
	return out


## A stand-in light so geometry reads; S14's lighting replaces it.
func _light(world: Node3D, id: String) -> void:
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	var dir := Vector3(0.6, 0.4, -0.4)
	var place := TRACKS.path_join(id).path_join("place.json")
	if FileAccess.file_exists(place):
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(place))
		if data is Dictionary and data.has("sun_dir"):
			var d: Array = data["sun_dir"]
			dir = Vector3(d[0], d[1], d[2])
	world.add_child(sun)
	sun.look_at_from_position(Vector3.ZERO, -dir.normalized(), Vector3.UP if absf(dir.normalized().y) < 0.99 else Vector3.FORWARD)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky_path := TRACKS.path_join(id).path_join("textures/sky.exr")
	if ResourceLoader.exists(sky_path):
		var mat := PanoramaSkyMaterial.new()
		mat.panorama = load(sky_path)
		var sky := Sky.new()
		sky.sky_material = mat
		e.background_mode = Environment.BG_SKY
		e.sky = sky
		e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.environment = e
	world.add_child(env)


# --- Contact sheet ----------------------------------------------------------------------------

func _contact_sheet() -> void:
	if shots.is_empty():
		return
	var cols := 4
	var thumb_w := 440
	var page_w := T.SAFE_DESKTOP * 2 + cols * thumb_w + (cols - 1) * T.S6
	var holder := Control.new()
	Style.adopt(holder)
	var ground := ColorRect.new()
	ground.color = T.NEAR_BLACK
	ground.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.add_child(ground)
	var margin := MarginContainer.new()
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, T.SAFE_DESKTOP)
	margin.position = Vector2.ZERO
	margin.custom_minimum_size.x = page_w
	holder.add_child(margin)
	var page := Style.stack(T.S8)
	margin.add_child(page)
	var head := Style.stack(T.S2)
	head.add_child(Style.slit(T.S12))
	head.add_child(Style.text("Review sheet", "headline"))
	head.add_child(Style.text("%d captures, %s renderer, %s. Judge with quality/CHECKLIST.md." % [shots.size(), renderer, Time.get_date_string_from_system()], "body", T.TEXT_2))
	page.add_child(head)
	var section := ""
	var grid: GridContainer = null
	for s: Array in shots:
		if s[0] != section:
			section = s[0]
			page.add_child(Style.text(section.capitalize(), "title"))
			grid = GridContainer.new()
			grid.columns = cols
			grid.add_theme_constant_override("h_separation", T.S6)
			grid.add_theme_constant_override("v_separation", T.S6)
			page.add_child(grid)
		var img := Image.load_from_file(s[2])
		if img == null or img.is_empty():
			continue
		var th := float(thumb_w) / img.get_width() * img.get_height()
		img.resize(thumb_w, roundi(th), Image.INTERPOLATE_LANCZOS)
		var cell := Style.stack(T.S2)
		var pic := TextureRect.new()
		pic.texture = ImageTexture.create_from_image(img)
		pic.custom_minimum_size = Vector2(thumb_w, minf(th, 520.0))
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		cell.add_child(pic)
		cell.add_child(Style.text(s[1], "label", T.TEXT_2))
		grid.add_child(cell)
	var vp := _viewport(Vector2i(page_w, 2000))
	vp.add_child(holder)
	await _frames(4)
	var h := mini(16000, ceili(margin.get_combined_minimum_size().y))
	vp.size = Vector2i(page_w, h)
	holder.size = Vector2(page_w, h)
	await _frames(4)
	var sheet := await _grab(vp)
	var path := out_dir.path_join("contact_sheet_%s.png" % renderer)
	sheet.save_png(path)
	print("saved %s (%dx%d)" % [path, sheet.get_width(), sheet.get_height()])
	vp.queue_free()
