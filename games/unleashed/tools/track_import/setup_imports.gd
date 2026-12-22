extends SceneTree
## Sets the import options of a track's files so they follow DESIGN.md
## section 7 ("no artifacts"): textures VRAM compressed with mipmaps (normal
## maps flagged as normal maps), the sky as an HDR panorama, and the track
## scenes run through post_import.gd. Run, then import again:
##   godot --headless --path <project> --script res://games/unleashed/tools/track_import/setup_imports.gd -- saltline
##   godot --headless --path <project> --import

const TRACKS := "res://games/unleashed/tracks/"
const POST := "res://games/unleashed/tools/track_import/post_import.gd"
## Kept lossless: distance fields (block compression moves their edges).
const LOSSLESS := ["signs.png", "road_lap.png"]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var id := args[0] if args.size() > 0 else "saltline"
	var dir := TRACKS + id
	var changed := 0
	for f in DirAccess.get_files_at(dir + "/textures"):
		if not f.ends_with(".import"):
			continue
		var path := dir + "/textures/" + f
		var cfg := ConfigFile.new()
		if cfg.load(path) != OK:
			continue
		var src := f.get_basename()
		var is_normal := src.contains("_nor") or src.ends_with("_n.png")
		if src.ends_with(".exr") or src.ends_with(".hdr"):
			# the sky belongs to the lighting builder: set it up once, then leave it
			if bool(cfg.get_value("params", "mipmaps/generate", false)):
				continue
			cfg.set_value("params", "compress/mode", 0)  # lossless: no blocks in the sky
			cfg.set_value("params", "mipmaps/generate", true)
		elif LOSSLESS.has(src):
			cfg.set_value("params", "compress/mode", 0)
			cfg.set_value("params", "mipmaps/generate", true)
			cfg.set_value("params", "compress/normal_map", 2)
			cfg.set_value("params", "detect_3d/compress_to", 0)
		else:
			cfg.set_value("params", "compress/mode", 2)  # VRAM compressed
			cfg.set_value("params", "compress/high_quality", false)
			cfg.set_value("params", "mipmaps/generate", true)
			cfg.set_value("params", "compress/normal_map", 1 if is_normal else 2)
			cfg.set_value("params", "detect_3d/compress_to", 0)
		cfg.save(path)
		changed += 1
	for f: String in ["track.glb.import", "track_low.glb.import"]:
		var path := dir + "/" + f
		var cfg := ConfigFile.new()
		if cfg.load(path) != OK:
			continue
		cfg.set_value("params", "import_script/path", POST)
		# no automatic LODs: they decimate whole merged sector meshes, so at the
		# phone's LOD bias stands lose their seats and crowd and buildings their
		# detail. Both variants are already built to their tier's budget.
		cfg.set_value("params", "meshes/generate_lods", false)
		cfg.set_value("params", "meshes/create_shadow_meshes", true)
		cfg.set_value("params", "meshes/ensure_tangents", true)
		cfg.save(path)
		changed += 1
	print("setup_imports: %d files set for %s" % [changed, id])
	quit(0)
