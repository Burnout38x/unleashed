extends SceneTree
## Before and after sheets for Lowtide's art pass: for each tier and view,
## <dir>/before/<tier>_night_<view>.png beside <dir>/after/<same>.png at
## half size (before on the left), one file per view and one tall sheet per
## tier. Headless:
##   godot --headless --path <project> --script res://games/unleashed/tracks/lowtide/art_sheet.gd -- <dir>

const VIEWS := ["1_grid", "2_harbour_straight", "3_hairpin", "4_tunnel_approach", "5_tunnel_inside", "6_pond"]


func _initialize() -> void:
	var dir: String = OS.get_cmdline_user_args()[0]
	for tier: String in ["high", "low"]:
		var rows: Array[Image] = []
		for v: String in VIEWS:
			var name := "%s_night_%s.png" % [tier, v]
			var a := Image.load_from_file(dir.path_join("before").path_join(name))
			var b := Image.load_from_file(dir.path_join("after").path_join(name))
			if a == null or b == null:
				continue
			for im: Image in [a, b]:
				im.convert(Image.FORMAT_RGB8)
				im.resize(960, 540, Image.INTERPOLATE_LANCZOS)
			var pair := Image.create(1924, 540, false, Image.FORMAT_RGB8)
			pair.fill(Color(1, 1, 1))
			pair.blit_rect(a, Rect2i(0, 0, 960, 540), Vector2i(0, 0))
			pair.blit_rect(b, Rect2i(0, 0, 960, 540), Vector2i(964, 0))
			pair.save_png(dir.path_join("%s_%s.png" % [tier, v]))
			rows.append(pair)
		if rows.is_empty():
			continue
		var sheet := Image.create(1924, rows.size() * 544, false, Image.FORMAT_RGB8)
		sheet.fill(Color(1, 1, 1))
		for k in rows.size():
			sheet.blit_rect(rows[k], Rect2i(0, 0, 1924, 540), Vector2i(0, k * 544))
		sheet.save_png(dir.path_join("sheet_%s.png" % tier))
		print("sheet ", tier, " ", rows.size(), " views")
	quit()
