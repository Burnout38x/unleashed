extends CanvasLayer
## The cover screen: gets a scene's graphics programs (shaders) built a few at a
## time, behind a screen with real progress, before the player sees the scene.
##
## Why: the first time a computer runs the game, its graphics driver must build every
## shader for that chip, over a minute of work in all. A frame that draws something
## new waits for its shaders, so a whole new scene drawn at once stops the window for
## half a minute. Here the scene is built, hidden, and then shown object by object
## under the cover: each frame waits for a few shaders only and the bar keeps moving.
## On later starts the driver's cache is full and the cover lasts a moment.
##
##   await GetReady.prepare(self, GetReady.CORE, title)   # before a scene exists: its materials
##   GetReady.cover(scene, title)                         # after add_child(scene): pauses the game,
##                                                        # shows the scene piece by piece, frees itself
##
## Nothing is stored about what was done: a system update can empty the driver's cache,
## and then the same work shows the same screen again.

signal finished

const Style := preload("res://games/unleashed/style/style.gd")
const T := preload("res://games/unleashed/style/tokens.gd")
const ROOT := "res://games/unleashed/"
## Materials that appear during play but are in no scene at its start.
const LATER: PackedStringArray = ["damage", "fx", "skills", "gadgets", "charge"]
## Everything the opening, the garage and the first race draw with.
const CORE: PackedStringArray = ["materials", "driver", "models", "garage", "prologue", "damage", "fx", "render",
	"ui", "style", "skills", "gadgets", "charge", "race", "tracks/lowtide", "tracks/shared"]
const QueueProbe := preload("res://games/unleashed/ready/queue_probe.gd")
const DamageShader := preload("res://games/unleashed/damage/damage_shader.gd")
## Shaders being built at once while loading: more is faster, fewer keeps the bar moving.
const AT_ONCE := 3
## The words and the bar appear only when the work takes longer than this.
const SHOW_AFTER_MS := 900
## Frame times that make the next step larger or smaller.
const QUICK_MS := 45
const SLOW_MS := 350

static var _prepared := {}
static var _kept := []

var _bar: ProgressBar
var _label: Label
var _panel: Control
var _note: Control
var _began := 0
var _share := 0.0
var _last_draw := 0


## False where there is nothing to build ahead: no graphics device (tests without a
## window, phones on the compatibility renderer) and scripted runs (test scripts).
static func wanted() -> bool:
	return RenderingServer.get_rendering_device() != null and DisplayServer.get_name() != "headless" \
			and Engine.get_main_loop().get_script() == null


## Loads the materials of some folders a few at a time, before any scene uses them, so
## building the scene does not wait for all of their shaders at once. Once per folder and run.
static func prepare(near: Node, folders: PackedStringArray, title: String) -> void:
	var list := PackedStringArray()
	for d in folders:
		if not _prepared.has(d):
			_prepared[d] = true
			_list(ROOT + d, list)
	if list.is_empty():
		return
	var c: CanvasLayer = (load("res://games/unleashed/ready/get_ready.gd") as Script).new()
	near.get_tree().root.add_child(c)
	await c.call("_load_all", list, title)


## Covers a scene that was just added, readies it and leaves. Returns the cover.
static func cover(scene: Node, title: String) -> Node:
	var c: CanvasLayer = (load("res://games/unleashed/ready/get_ready.gd") as Script).new()
	scene.get_tree().root.add_child(c)
	c.call("_run", scene, title)
	return c


## Nothing under the cover reacts to keys, taps or a pause while it is up.
func _input(_event: InputEvent) -> void:
	get_viewport().set_input_as_handled()


func _init() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS


func _load_all(list: PackedStringArray, title: String) -> void:
	_began = Time.get_ticks_msec()
	_build(title)
	await _open_every_kind()
	var queue := QueueProbe.new()
	queue.start()
	var every := 1      # files per marker: few while the driver is busy, many when its cache is full
	var since := 0
	for i in list.size():
		var res := load(list[i])
		if res is Shader:
			var m := ShaderMaterial.new()
			m.shader = res
			res = m
		if res is Material:
			(res as Material).get_rid()
			_kept.append(res)
			# A car that is hit wears a second version of its materials, made in code.
			if list[i].contains("/materials/car/"):
				_kept.append(DamageShader.damage_material(res as Material, DamageShader.kind_of(res as Material)))
		since += 1
		if since >= every or i == list.size() - 1:
			since = 0
			# The engine's own step runs at the next frame; the marker must come after it.
			await get_tree().process_frame
			queue.send()
			while queue.waiting() > (0 if i == list.size() - 1 else AT_ONCE):
				_show(float(i) / list.size())
				await get_tree().process_frame
			every = mini(every * 2, 32) if queue.last_ms < 60 else 1
		if Time.get_ticks_msec() - _last_draw > 60:
			_show(float(i) / list.size())
			await get_tree().process_frame
	queue.stop()
	print("unleashed: materials ready in %d ms (%d files)" % [Time.get_ticks_msec() - _began, list.size()])
	queue_free()


func _run(scene: Node, title: String) -> void:
	_began = Time.get_ticks_msec()
	_build(title)
	var tree := get_tree()
	var was_paused := tree.paused
	tree.paused = true
	# Everything but the cars leaves first: a car's body is still needed while it is cut.
	var taken: Array = []
	_take(scene, taken, true)
	# Car bodies are cut into panels on worker threads: let them finish here, not in the race.
	var cutting := scene.find_children("Damage", "", true, false).filter(func(n: Node) -> bool: return n.has_method("settled"))
	while is_instance_valid(scene) and cutting.any(func(n: Node) -> bool: return is_instance_valid(n) and not bool(n.call("settled"))):
		_show(0.0)
		await tree.process_frame
	if is_instance_valid(scene):
		_take(scene, taken, false)
	var extras := _later(scene)
	for e in extras:
		taken.append([e, "visible", true])
	var at := 0
	var step := 1
	while at < taken.size():
		for n in step:
			if at < taken.size():
				var it: Array = taken[at]
				if is_instance_valid(it[0]):
					(it[0] as Node).set(it[1], it[2])
				at += 1
		var t0 := Time.get_ticks_msec()
		await tree.process_frame
		await tree.process_frame
		var took := Time.get_ticks_msec() - t0
		step = mini(step * 2, 64) if took < QUICK_MS else (maxi(1, step / 4) if took > SLOW_MS else step)
		_show(float(at) / taken.size())
	for e in extras:
		if is_instance_valid(e):
			e.queue_free()
	tree.paused = was_paused
	print("unleashed: %s ready in %d ms (%d objects)" % [title, Time.get_ticks_msec() - _began, taken.size()])
	finished.emit()
	var t := create_tween()
	t.tween_method(func(a: float) -> void:
		for c: Node in get_children():
			if c is Control:
				(c as Control).modulate.a = a, 1.0, 0.0, 0.25)
	t.tween_callback(queue_free)


## Takes every mesh under a scene out of it (an object that is only hidden still has its
## shaders built at once) and lists what to put back: [node, property, value].
func _take(scene: Node, out: Array, skip_cars: bool) -> void:
	var cars: Array[Node] = []
	if skip_cars:
		for d: Node in scene.find_children("Damage", "", true, false):
			cars.append(d.get_parent())
	for n: Node in scene.find_children("*", "GeometryInstance3D", true, false):
		if cars.any(func(c: Node) -> bool: return c.is_ancestor_of(n)):
			continue
		var prop := "mesh" if n is MeshInstance3D else ("multimesh" if n is MultiMeshInstance3D else "")
		if prop.is_empty():
			if (n as GeometryInstance3D).visible:
				(n as GeometryInstance3D).visible = false
				out.append([n, "visible", true])
		elif n.get(prop) != null:
			out.append([n, prop, n.get(prop)])
			n.set(prop, null)


## One small card per material that only appears later (sparks, smoke, gadgets), in front of the camera.
func _later(scene: Node) -> Array[GeometryInstance3D]:
	var out: Array[GeometryInstance3D] = []
	var cam := scene.get_viewport().get_camera_3d() if is_instance_valid(scene) else null
	if cam == null:
		return out
	var list := PackedStringArray()
	for d in LATER:
		_list(ROOT + d, list)
	for p in list:
		var res := load(p)
		var mat: Material = res as Material
		if res is Shader:
			mat = ShaderMaterial.new()
			(mat as ShaderMaterial).shader = res
		if mat == null or (mat is ShaderMaterial and (mat as ShaderMaterial).shader != null and (mat as ShaderMaterial).shader.get_mode() != Shader.MODE_SPATIAL):
			continue
		var card := MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2(0.02, 0.02)
		card.mesh = quad
		card.material_override = mat
		card.visible = false
		cam.add_child(card)
		card.position = Vector3(0, 0, -1.0)
		out.append(card)
	return out


static func _list(dir: String, out: PackedStringArray) -> void:
	for f in ResourceLoader.list_directory(dir):
		if f.ends_with("/"):
			_list(dir.path_join(f.trim_suffix("/")), out)
		elif f.ends_with(".tres") or f.ends_with(".gdshader"):
			out.append(dir.path_join(f))


## Reflections and motion make the engine build a second set of every shader. Drawing
## one small box with both on first means the two sets build together, in the background.
func _open_every_kind() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(64, 64)
	vp.own_world_3d = true
	vp.use_taa = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.ssr_enabled = true
	var world := WorldEnvironment.new()
	world.environment = env
	vp.add_child(world)
	var box := MeshInstance3D.new()
	box.mesh = BoxMesh.new()
	box.position.z = -3.0
	vp.add_child(box)
	vp.add_child(Camera3D.new())
	add_child(vp)
	for n in 3:
		await get_tree().process_frame
	vp.queue_free()


func _build(title: String) -> void:
	var back := ColorRect.new()
	back.color = T.NEAR_BLACK
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	_panel = Control.new()
	_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel.modulate.a = 0.0
	_panel.theme = Style.theme()
	add_child(_panel)
	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel.add_child(centre)
	var col := VBoxContainer.new()
	col.custom_minimum_size.x = 560
	col.add_theme_constant_override("separation", T.S4)
	centre.add_child(col)
	col.add_child(Style.text(title, "headline"))
	_note = Style.secondary("The first time on this device takes a minute or two. After that it opens straight away.")
	_note.visible = false
	col.add_child(_note)
	_bar = ProgressBar.new()
	_bar.show_percentage = false
	_bar.max_value = 1.0
	_bar.custom_minimum_size.y = 8
	col.add_child(_bar)
	_label = Style.number("0%", "body_strong")
	col.add_child(_label)


func _show(share: float) -> void:
	_last_draw = Time.get_ticks_msec()
	_share = maxf(_share, share)
	_bar.value = _share
	_label.text = "%d%%" % int(_share * 100.0)
	var ms := Time.get_ticks_msec() - _began
	if ms > SHOW_AFTER_MS:
		_panel.modulate.a = 1.0
	_note.visible = ms > 5000
