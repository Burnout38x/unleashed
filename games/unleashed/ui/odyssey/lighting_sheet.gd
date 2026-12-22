extends SceneTree
## Lighting check for the shared showroom stage (garage/garage_stage.gd): four paints
## (Meridian silver, a black paint, a red Bruiser, a yellow Tempest) on the desktop tier
## ("high") and a phone tier ("low"), saved as one sheet and measured.
##   godot --path <project> --script res://games/unleashed/ui/odyssey/lighting_sheet.gd -- before
## Writes <project>/build-odyssey/lighting_<label>.png and prints, per picture, the share of
## the middle of the frame brighter than 90% ("hot") and the share darker than 4% ("crushed").

const Stage := preload("res://games/unleashed/garage/garage_stage.gd")
const CASES := [
	{"id": "meridian", "level": "odyssey", "paint": "", "name": "Meridian silver"},
	{"id": "blade", "level": "common", "paint": "#07080a", "name": "Black paint"},
	{"id": "bruiser", "level": "common", "paint": "#b8141f", "name": "Red Bruiser"},
	{"id": "tempest", "level": "epic", "paint": "#f2c200", "name": "Yellow Tempest"},
]
const TIER_SIZES := {"high": Vector2i(640, 400), "low": Vector2i(420, 260)}

var label := "after"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		label = args[0]
	_run.call_deferred()


func _run() -> void:
	var out_dir := ProjectSettings.globalize_path("res://").path_join("build-odyssey")
	DirAccess.make_dir_recursive_absolute(out_dir)
	var cell := Vector2i(640, 400)
	var sheet := Image.create_empty(cell.x * 4, cell.y * 2, false, Image.FORMAT_RGB8)
	var row := 0
	for tier: String in ["high", "low"]:
		var col := 0
		for c: Dictionary in CASES:
			var holder := Control.new()
			holder.size = root.get_visible_rect().size
			root.add_child(holder)
			var stage: Control = Stage.new()
			stage.set("tier", tier)
			holder.add_child(stage)
			stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			stage.custom_minimum_size = holder.size
			await process_frame
			stage.call("show_car", c.id, c.level, false)
			stage.call("set_spin", false)
			if str(c.paint) != "":
				stage.call("set_paint", Color.html(str(c.paint)))
			await create_timer(2.2).timeout
			await RenderingServer.frame_post_draw
			var img := root.get_texture().get_image()
			var crop := img
			crop.convert(Image.FORMAT_RGB8)
			print("%s %s: %s  (image %s, stage %s)" % [tier, c.name, _measure(crop), str(img.get_size()), str(stage.size)])
			crop.resize(cell.x, cell.y)
			sheet.blit_rect(crop, Rect2i(Vector2i.ZERO, cell), Vector2i(col * cell.x, row * cell.y))
			holder.queue_free()
			await process_frame
			col += 1
		row += 1
	sheet.save_png(out_dir.path_join("lighting_%s.png" % label))
	print("saved lighting_%s.png" % label)
	var before_path := out_dir.path_join("lighting_before.png")
	if label == "after" and FileAccess.file_exists(before_path):
		var before := Image.load_from_file(before_path)
		before.convert(Image.FORMAT_RGB8)
		before.resize(sheet.get_width(), sheet.get_height())
		var both := Image.create_empty(sheet.get_width(), sheet.get_height() * 2, false, Image.FORMAT_RGB8)
		both.blit_rect(before, Rect2i(Vector2i.ZERO, before.get_size()), Vector2i.ZERO)
		both.blit_rect(sheet, Rect2i(Vector2i.ZERO, sheet.get_size()), Vector2i(0, sheet.get_height()))
		both.resize(both.get_width() / 2, both.get_height() / 2)
		both.save_png(out_dir.path_join("lighting_before_after.png"))
		print("saved lighting_before_after.png (top: before, bottom: after; each has desktop tier on top, phone tier below)")
	quit()


func _measure(img: Image) -> String:
	var w := img.get_width()
	var h := img.get_height()
	var hot := 0
	var dark := 0
	var n := 0
	for y in range(int(h * 0.25), int(h * 0.8), 2):
		for x in range(int(w * 0.2), int(w * 0.8), 2):
			var p := img.get_pixel(x, y)
			var l := 0.2126 * p.r + 0.7152 * p.g + 0.0722 * p.b
			n += 1
			if l > 0.9:
				hot += 1
			elif l < 0.04:
				dark += 1
	return "hot %.1f%%  crushed %.1f%%" % [100.0 * hot / n, 100.0 * dark / n]
