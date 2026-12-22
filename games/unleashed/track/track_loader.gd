extends RefCounted
## Loads tracks for the race.
##
##   const TrackLoader := preload("res://games/unleashed/track/track_loader.gd")
##   var track: Node3D = TrackLoader.load_track("grey")        # the grey test track
##   var track: Node3D = TrackLoader.load_track("saltline")    # tracks/saltline/track.json (+ track.glb)
##   var track: Node3D = TrackLoader.load_track("user://x/track.json")
##
## A real track is res://games/unleashed/tracks/<id>/track.json (DESIGN.md
## section 9): {format, id, length_m, centre: [[x, y, z, width]] every 2 m,
## race, speed_kmh, checkpoints, spawns: [[x, y, z, yaw]], gates, cams,
## blocked_shortcuts: [[s0, s1]], traffic}. Read here:
##   centre            required; the first sample is on the start line, in the
##                     direction of travel; a repeated closing sample is dropped
##   length_m          the loop length; the samples' s are scaled to match it
##   race              per centre sample: an offset in metres (+ left), or a list
##                     of [x, y, z] points (made into offsets); missing = from curvature
##   speed_kmh         per centre sample; missing = from curvature
##   checkpoints, gates  distances s (m) or [x, y, z] points; missing checkpoints = 8 evenly
##   spawns            [x, y, z, yaw degrees about +Y, 0 = facing -Z]; missing = grid
##   blocked_shortcuts [[s0, s1], ...]: the race adds a hidden checkpoint in each span
##   medals            optional {"bronze", "silver", "gold", "unleashed"}: Time attack
##                     race times in seconds
## The scene next to it is added (its -colonly meshes collide): track.json's
## "variants" {"high": "track.glb", "low": "track_low.glb"} picks track_low.glb
## on phones (a mobile device, the Compatibility renderer, or tier "low" or
## "medium") and track.glb otherwise; with no "variants", track.glb. The scene's
## own root script (a place script such as tracks/saltline/place.gd) runs as is.
## Kept as given: place, variants, name, cams ([x, y, z, s]).
## Returns null when the track cannot be read.

const TrackApi := preload("res://games/unleashed/track/track_api.gd")
const GreyTrack := preload("res://games/unleashed/scripts/track.gd")
const TRACKS_DIR := "res://games/unleashed/tracks/"


## "grey", a track id, or a path to a track.json.
static func load_track(id_or_path: String, tier: String = "") -> Node3D:
	if id_or_path.is_empty() or id_or_path == "grey":
		var grey: Node3D = GreyTrack.new()
		grey.name = "Track"
		return grey
	var path := id_or_path
	if not path.ends_with(".json"):
		path = TRACKS_DIR + id_or_path + "/track.json"
	var data := read_json(path)
	if data.is_empty():
		push_warning("track: cannot read %s" % path)
		return null
	var track := from_dict(data)
	var glb := path.get_base_dir() + "/" + scene_file(data, tier)
	if not ResourceLoader.exists(glb):
		glb = path.get_base_dir() + "/track.glb"
	if ResourceLoader.exists(glb):
		track.set_meta("scene_path", glb)
		var scene := load(glb) as PackedScene
		if scene != null:
			track.add_child(scene.instantiate())
	return track


## The scene file for this device: the "low" variant on phones, else "high".
static func scene_file(data: Dictionary, tier: String = "") -> String:
	var variants: Dictionary = data.get("variants", {})
	# The phone renderer always gets the phone scene: "High" chosen on a phone changes its settings, never its scene.
	var low := tier in ["low", "medium"] or is_phone()
	var key := "low" if low else "high"
	return str(variants.get(key, variants.get("high", "track.glb")))


static func is_phone() -> bool:
	if OS.has_feature("mobile"):
		return true
	return RenderingServer.get_current_rendering_method() == "gl_compatibility"


static func read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	return parsed if parsed is Dictionary else {}


## A track node from a track.json dictionary (no scene, just the API).
static func from_dict(data: Dictionary) -> Node3D:
	var track: Node3D = TrackApi.new()
	track.name = "Track"
	track.set("track_id", str(data.get("id", "")))
	track.call("setup_track", data.get("centre", []), data)
	return track


## Writes a track's API data as a track.json (for tools and tests).
static func save_json(track: Node3D, path: String) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(track.call("to_dict")))
	return OK
