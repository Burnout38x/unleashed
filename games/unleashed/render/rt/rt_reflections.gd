extends Node
## Ray traced reflections (the only thing in the game called ray tracing).
## Software tracing in compute shaders against the scene's own triangles:
## sharp reflections on smooth surfaces (car paint, the brine pools, the
## lagoon, smooth road) that include things off screen, which screen space
## reflections cannot show. Desktop renderer (Forward+) only, and only where
## rt_support.gd's check passes.
##
##   const RtReflections := preload("res://games/unleashed/render/rt/rt_reflections.gd")
##   if RtReflections.is_supported():           # settings screen: else show why_not()
##       var rt := RtReflections.new()
##       race_root.add_child(rt)
##       rt.enable(camera_or_viewport, track_root, cars)   # cars: CarLook roots
##       ...
##       rt.set_cars(cars)                      # when the field changes
##       rt.disable()                           # or free the node; both clean up
##
## What enable() does:
##   - adds one CompositorEffect (rt_effect.gd) to the camera's compositor if it
##     has one, else to the WorldEnvironment's (made if missing), first in line
##   - waits two frames, leaves out any track mesh that moved meanwhile (wind
##     turbine rotors), then gathers the track's meshes on the main thread and
##     builds the static hierarchy on a worker thread (no stall); the frame is
##     unchanged until it is ready
##   - builds one small hierarchy per car model, from the lowest level of
##     detail, once; each frame only the cars' transforms (80 bytes a car) go
##     to the GPU
## Quality (set_quality): "resolution" "half" | "full" rays, "bounces" 1 (the
## only value built), "max_distance" metres, "shadows" true | false.

const Bvh := preload("res://games/unleashed/render/rt/rt_bvh.gd")
const Effect := preload("res://games/unleashed/render/rt/rt_effect.gd")
const Support := preload("res://games/unleashed/render/rt/rt_support.gd")
const CarLook := preload("res://games/unleashed/cars/car_look.gd")

## The name players see. Nothing else in the game may be called ray tracing.
const PLAYER_NAME := "Ray traced reflections"
const COLOURS_JSON := "res://games/unleashed/render/rt/surface_colours.json"
const QUALITY_DEFAULT := {"resolution": "half", "bounces": 1, "max_distance": 250.0, "shadows": true}
const SETTLE_FRAMES := 2

## Emitted when the track's hierarchy is on the GPU and reflections show.
signal ready_to_trace(stats: Dictionary)

var quality := QUALITY_DEFAULT.duplicate()
## Track triangles with an edge longer than this (m) are cut (rt_bvh.gd
## split_long); 0 leaves them whole. Off: measured on Saltline, cutting at
## 32 m doubled the triangles and memory and did not make tracing faster.
var split_edge := 0.0
var split_cuts := 4
## build_ms, gather_ms, triangles, nodes, depth, car_models, car_triangles,
## gpu_bytes (hierarchy), moved_meshes (left out), state
var stats := {}
var status := "off"

var _effect: Effect
var _owner_obj: Object
var _made_compositor := false
var _camera: Camera3D
var _viewport: Viewport
var _track: Node
var _cars: Array[Node3D] = []
var _car_model_of: Array[String] = []
var _models := {}          # key -> {"soup", "built", "root", "bounds"}
var _state := "off"        # off, settling, building, ready
var _frames := 0
var _snapshot := {}        # MeshInstance3D -> Transform3D
var _job := -1
var _job_in := {}
var _job_out := {}
var _sun: DirectionalLight3D
var _ambient := Color(0.3, 0.3, 0.32)
var _colours := {}


# --- support ---------------------------------------------------------------

static func is_supported() -> bool:
	return bool(Support.check()["ok"])


## Plain words for the settings screen; empty when supported.
static func why_not() -> String:
	return String(Support.check()["why"])


## The whole support answer (status line, benchmark, hardware ray query).
static func support() -> Dictionary:
	return Support.check()


# --- life -----------------------------------------------------------------

func is_enabled() -> bool:
	return _state != "off"


func is_ready() -> bool:
	return _state == "ready"


## Starts the reflections. target: the Camera3D (or a Viewport, whose camera
## is used). track_root: the loaded track scene. cars: their root nodes
## (CarLook.make results, or any Node3D with meshes). False when not
## supported (status says why) or nothing to attach to.
## measure_only: tools and tests that time the pass on a device that missed
## the budget may skip the budget (never the renderer or compute checks).
func enable(target: Object, track_root: Node, cars: Array = [], measure_only: bool = false) -> bool:
	if _state != "off":
		disable()
	var sup := Support.check()
	if not bool(sup["ok"]) and not (measure_only and float(sup["bench_ms"]) > 0.0):
		status = String(sup["why"])
		return false
	if target is Camera3D:
		_camera = target as Camera3D
		_viewport = _camera.get_viewport()
	elif target is Viewport:
		_viewport = target as Viewport
		_camera = _viewport.get_camera_3d()
	if _viewport == null or track_root == null:
		status = "Ray traced reflections need a camera or viewport and a track."
		return false
	if not is_inside_tree():
		track_root.add_child(self)
	_track = track_root
	_colours = _read_colours()
	_effect = Effect.new()
	_apply_quality()
	if not _attach():
		_effect.release()
		_effect = null
		status = "No camera or environment to draw Ray traced reflections into."
		return false
	_find_light()
	_snapshot.clear()
	for mi: Node in track_root.find_children("*", "MeshInstance3D", true, false):
		_snapshot[mi] = (mi as Node3D).global_transform
	stats = {"state": "settling"}
	_state = "settling"
	_frames = 0
	set_cars(cars)
	status = "preparing"
	return true


## Stops and frees everything: effect, buffers, shaders, textures.
func disable() -> void:
	if _job >= 0:
		WorkerThreadPool.wait_for_task_completion(_job)
		_job = -1
	_detach()
	if _effect != null:
		var e := _effect
		_effect = null
		# the lambda holds the effect until the render thread has freed it all
		RenderingServer.call_on_render_thread(func() -> void:
			e._released = true
			e._free_all())
		e.enabled = false
	_state = "off"
	_snapshot.clear()
	_models.clear()
	_cars.clear()
	_car_model_of.clear()
	_job_in.clear()
	_job_out.clear()
	status = "off"


func _exit_tree() -> void:
	disable()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _effect != null:
		disable()


## The cars to trace (their root nodes). A new car model gets its own small
## hierarchy once; the track's is never rebuilt.
func set_cars(cars: Array) -> void:
	_cars.clear()
	_car_model_of.clear()
	var new_model := false
	for c: Variant in cars:
		if not (c is Node3D) or not is_instance_valid(c):
			continue
		var key := _model_key(c as Node3D)
		if not _models.has(key):
			_models[key] = {"soup": _car_soup(c as Node3D), "built": {}}
			new_model = true
		_cars.append(c as Node3D)
		_car_model_of.append(key)
	if new_model and _state == "ready":
		_start_build(false)


func set_quality(q: Dictionary) -> void:
	for k: String in q:
		if QUALITY_DEFAULT.has(k):
			quality[k] = q[k]
	quality["bounces"] = 1
	_apply_quality()


## GPU time of the whole pass last measured (ms), and of its trace part.
func pass_ms() -> float:
	return _effect.gpu_ms if _effect != null else -1.0


func trace_ms() -> float:
	return _effect.trace_ms if _effect != null else -1.0


func effect() -> Effect:
	return _effect


func _apply_quality() -> void:
	if _effect == null:
		return
	_effect.scale = 1 if String(quality["resolution"]) == "full" else 2
	_effect.max_distance = float(quality["max_distance"])
	_effect.shadows = bool(quality["shadows"])


# --- attaching ---------------------------------------------------------------

func _attach() -> bool:
	var cam := _camera if _camera != null else _viewport.get_camera_3d()
	var env_node: WorldEnvironment = null
	for n: Node in _viewport.find_children("*", "WorldEnvironment", true, false):
		env_node = n as WorldEnvironment
		break
	if cam != null and cam.compositor != null:
		_owner_obj = cam
	elif env_node != null:
		_owner_obj = env_node
	elif cam != null:
		_owner_obj = cam
	else:
		return false
	var comp: Compositor = _owner_obj.get("compositor")
	_made_compositor = comp == null
	if comp == null:
		comp = Compositor.new()
	var list: Array[CompositorEffect] = []
	list.append(_effect)
	for e: CompositorEffect in comp.compositor_effects:
		if e != null:
			list.append(e)
	comp.compositor_effects = list
	_owner_obj.set("compositor", comp)
	if env_node != null and _owner_obj == env_node:
		_ambient = _sky_ambient(env_node.environment)
	return true


func _detach() -> void:
	if _owner_obj == null or not is_instance_valid(_owner_obj):
		_owner_obj = null
		return
	var comp: Compositor = _owner_obj.get("compositor")
	if comp != null:
		var keep: Array[CompositorEffect] = []
		for e: CompositorEffect in comp.compositor_effects:
			if e != null and e != _effect:
				keep.append(e)
		comp.compositor_effects = keep
		if _made_compositor and keep.is_empty():
			_owner_obj.set("compositor", null)
	_owner_obj = null


func _find_light() -> void:
	_sun = null
	for n: Node in _viewport.find_children("*", "DirectionalLight3D", true, false):
		var l := n as DirectionalLight3D
		if l.is_visible_in_tree() and l.light_energy > 0.0:
			_sun = l
			break
	for n: Node in _viewport.find_children("*", "WorldEnvironment", true, false):
		var we := n as WorldEnvironment
		if we.environment != null:
			_ambient = _sky_ambient(we.environment)
			break


## Average sky light, for the ambient term of a hit.
static func _sky_ambient(env: Environment) -> Color:
	if env == null:
		return Color(0.3, 0.3, 0.32)
	var energy := env.ambient_light_energy
	if env.ambient_light_source == Environment.AMBIENT_SOURCE_COLOR:
		return env.ambient_light_color.srgb_to_linear() * energy
	var c := Color(0.3, 0.3, 0.32)
	if env.sky != null and env.sky.sky_material != null:
		var m := env.sky.sky_material
		if m is ProceduralSkyMaterial:
			var p := m as ProceduralSkyMaterial
			c = (p.sky_top_color.srgb_to_linear() + p.sky_horizon_color.srgb_to_linear() * 2.0 + p.ground_horizon_color.srgb_to_linear()) / 4.0
			c *= p.energy_multiplier
		elif m is PanoramaSkyMaterial and (m as PanoramaSkyMaterial).panorama != null:
			c = _tex_average((m as PanoramaSkyMaterial).panorama) * (m as PanoramaSkyMaterial).energy_multiplier
		elif m is ShaderMaterial:
			var sm := m as ShaderMaterial
			for u: Dictionary in sm.shader.get_shader_uniform_list():
				var v: Variant = sm.get_shader_parameter(u["name"])
				if v is Texture2D and String(u["name"]).contains("panorama"):
					c = _tex_average(v as Texture2D)
			var e: Variant = sm.get_shader_parameter("energy")
			if e is float:
				c *= float(e)
			var tint: Variant = sm.get_shader_parameter("tint")
			if tint is Vector3:
				c *= Color((tint as Vector3).x, (tint as Vector3).y, (tint as Vector3).z)
	return Color(c.r, c.g, c.b) * energy


static func _tex_average(tex: Texture2D) -> Color:
	var img := tex.get_image()
	if img == null:
		return Color(0.3, 0.3, 0.32)
	img = img.duplicate() as Image
	if img.is_compressed():
		img.decompress()
	img.clear_mipmaps()
	img.convert(Image.FORMAT_RGBAF)
	while img.get_width() > 16:
		img.resize(maxi(img.get_width() / 2, 1), maxi(img.get_height() / 2, 1), Image.INTERPOLATE_BILINEAR)
	var sum := Color(0, 0, 0, 0)
	for y in img.get_height():
		for x in img.get_width():
			sum += img.get_pixel(x, y)
	var n := float(img.get_width() * img.get_height())
	return Color(sum.r / n, sum.g / n, sum.b / n)


static func _read_colours() -> Dictionary:
	var out := {}
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(COLOURS_JSON)) if FileAccess.file_exists(COLOURS_JSON) else null
	if d is Dictionary:
		for k: String in d:
			if k.begins_with("_") or not (d[k] is Dictionary):
				continue
			var e: Dictionary = d[k]
			var s: Array = e.get("srgb", [0.5, 0.5, 0.5])
			var c := Color(s[0], s[1], s[2]).srgb_to_linear()
			out[k] = {"rgb": [c.r, c.g, c.b], "emit": float(e.get("emit", 0.0)), "paint": bool(e.get("paint", false))}
	return out


# --- cars -------------------------------------------------------------------

func _model_key(car: Node3D) -> String:
	if car.has_meta("car_id"):
		var lods: Array = CarLook.look_data(str(car.get_meta("car_id")))["lods"]
		return str(lods[lods.size() - 1])
	return "node:%d" % car.get_instance_id()


## A car's triangles in its root's space, from its lowest level of detail.
func _car_soup(car: Node3D) -> Dictionary:
	var s := Bvh.soup()
	if car.has_meta("car_id"):
		var path := _model_key(car)
		var model := car.get_node_or_null(CarLook.MODEL_NAME) as Node3D
		var model_xf := model.transform if model != null else Transform3D()
		var scene := load(path) as PackedScene if ResourceLoader.exists(path) else null
		if scene != null:
			var inst := scene.instantiate()
			var colours := _car_colours(inst)
			Bvh.gather(s, inst, model_xf, colours, false)
			inst.free()
			return s
	Bvh.gather(s, car, Transform3D(), _colours, false)
	return s


## Car surfaces by slot (the same names car_look.gd matches), coloured from
## the slot's material file.
func _car_colours(model: Node) -> Dictionary:
	var out := {}
	for mi: Node in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := (mi as MeshInstance3D).mesh
		if mesh == null:
			continue
		for i in mesh.get_surface_count():
			var mat := mesh.surface_get_material(i)
			if mat == null or out.has(mat.resource_name):
				continue
			var n := mat.resource_name.to_lower()
			var slot := "trim"
			for sl: String in CarLook.SLOTS:
				if n == sl or n.begins_with(sl + "."):
					slot = sl
			var file: String = CarLook.MAT_DIR + String(CarLook.MAT_FILES.get(slot, "trim.tres"))
			var look := Bvh.surface_look(load(file) as Material, {})
			var c: Color = look["rgb"]
			out[mat.resource_name] = {"rgb": [c.r, c.g, c.b], "emit": look["emit"], "paint": slot == "paint"}
	return out


func _paint(car: Node3D) -> Color:
	if car.has_meta("paint_material"):
		return CarLook.paint_of(car).srgb_to_linear()
	return Color(0.5, 0.5, 0.5)


# --- building ------------------------------------------------------------------

func _process(_delta: float) -> void:
	match _state:
		"settling":
			_frames += 1
			if _frames >= SETTLE_FRAMES:
				_start_build(true)
		"building":
			if _job >= 0 and WorkerThreadPool.is_task_completed(_job):
				WorkerThreadPool.wait_for_task_completion(_job)
				_job = -1
				_finish_build()
	if _effect != null and _state != "off":
		_push_frame()


func _start_build(with_track: bool) -> void:
	var t0 := Time.get_ticks_usec()
	Bvh.prepare()
	_job_in = {"track": null, "cars": {}}
	if with_track:
		# the cars are traced by their own small hierarchies, never as track
		var exclude: Array = []
		for c in _cars:
			exclude.append(c)
		for mi: Node in _snapshot:
			if is_instance_valid(mi) and not (mi as Node3D).global_transform.is_equal_approx(_snapshot[mi]):
				exclude.append(mi)
		_snapshot.clear()
		var s := Bvh.soup()
		Bvh.gather(s, _track, Transform3D(), _colours, true, exclude)
		_job_in["track"] = s
		stats["moved_meshes"] = exclude.size() - _cars.size()
	else:
		_job_in["track_built"] = _models.get("@track", {}).get("built", {})
	for key: String in _models:
		if key != "@track":
			_job_in["cars"][key] = _models[key]["soup"]
	stats["gather_ms"] = (Time.get_ticks_usec() - t0) / 1000.0
	_state = "building"
	stats["state"] = "building"
	_job = WorkerThreadPool.add_task(_build_job, true, "Ray traced reflections hierarchy")


## Worker thread: touches only _job_in and _job_out.
func _build_job() -> void:
	var t0 := Time.get_ticks_usec()
	var out := {"parts": [], "roots": {}, "bounds": {}, "track": {}}
	var track: Dictionary
	if _job_in["track"] != null:
		var src: Dictionary = _job_in["track"]
		if split_edge > 0.0:
			src = Bvh.split_long(src, split_edge, split_cuts)
		track = Bvh.build(src)
	else:
		track = _job_in["track_built"]
	out["track"] = track
	out["track_ms"] = (Time.get_ticks_usec() - t0) / 1000.0
	var parts: Array = [track]
	var node_off := int(track.get("node_count", 0))
	var tri_off := int(track.get("tri_count", 0))
	var car_tris := 0
	for key: String in _job_in["cars"]:
		var b := Bvh.build(_job_in["cars"][key], node_off, tri_off)
		out["roots"][key] = node_off
		out["bounds"][key] = b["bounds"]
		car_tris += int(b["tri_count"])
		node_off += int(b["node_count"])
		tri_off += int(b["tri_count"])
		parts.append(b)
	var both := Bvh.concat(parts)
	out["nodes"] = both["nodes"]
	out["tris"] = both["tris"]
	out["node_count"] = node_off
	out["tri_count"] = tri_off
	out["car_tris"] = car_tris
	out["ms"] = (Time.get_ticks_usec() - t0) / 1000.0
	_job_out = out


func _finish_build() -> void:
	var out := _job_out
	_job_out = {}
	_job_in = {}
	if _effect == null or out.is_empty():
		return
	var track: Dictionary = out["track"]
	_models["@track"] = {"soup": null, "built": track}
	for key: String in out["roots"]:
		if _models.has(key):
			_models[key]["root"] = out["roots"][key]
			_models[key]["bounds"] = out["bounds"][key]
	_effect.set_scene(out["nodes"], out["tris"])
	stats["build_ms"] = out["ms"]
	stats["track_build_ms"] = out["track_ms"]
	stats["triangles"] = int(track.get("tri_count", 0))
	stats["nodes"] = int(out["node_count"])
	stats["depth"] = int(track.get("depth", 0))
	stats["car_models"] = _models.size() - 1
	stats["car_triangles"] = int(out["car_tris"])
	stats["gpu_bytes"] = (out["nodes"] as PackedFloat32Array).size() * 4 + (out["tris"] as PackedFloat32Array).size() * 4
	stats["state"] = "ready"
	_state = "ready"
	status = "on"
	ready_to_trace.emit(stats)


## Every frame: the cars' transforms and the light. 20 floats a car.
func _push_frame() -> void:
	var data := PackedFloat32Array()
	var count := 0
	for i in _cars.size():
		var car := _cars[i]
		if not is_instance_valid(car) or not car.is_visible_in_tree():
			continue
		var m: Dictionary = _models.get(_car_model_of[i], {})
		if not m.has("root"):
			continue
		data.append_array(Support.instance_row(car.global_transform, m["bounds"], int(m["root"]), _paint(car)))
		count += 1
		if count >= Effect.MAX_CARS:
			break
	_effect.set_instances(data, count)
	if _sun != null and is_instance_valid(_sun):
		var to_sun := _sun.global_transform.basis.z.normalized()
		var col := _sun.light_color.srgb_to_linear() * _sun.light_energy
		var lit := clampf(to_sun.y * 8.0, 0.0, 1.0)
		_effect.set_light(to_sun, Color(col.r, col.g, col.b) * lit, _ambient)
	else:
		_effect.set_light(Vector3.UP, Color(0, 0, 0), _ambient)
