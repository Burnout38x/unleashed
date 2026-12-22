extends SceneTree
## Contact sheet and 1:1 crops of the lighting captures (S14).
##   godot --headless --path <project> --script res://games/unleashed/render/capture_sheet.gd -- <build-light dir>
## Reads <dir>/before/<tier>_<view>.png and <dir>/after/<tier>_<view>.png (the
## preview's --shots names) and writes:
##   <dir>/contact_sheet.png   one row per set (before, then each tier after),
##                             one column per view, labelled
##   <dir>/crops_sharpness.png 1:1 crops (no scaling) of the road far ahead and
##                             of the fence and grandstand edges in the grid
##                             view, one row per tier

const VIEWS := ["1_grid", "2_causeway", "3_saltbowl", "4_crest", "5_hairpin", "hero"]
const ROWS := [["before", "low"], ["before", "high"], ["after", "low"], ["after", "medium"],
		["after", "high"], ["after", "ultra"]]
const THUMB := Vector2i(400, 225)
const LABEL_W := 150
## crop rectangles in the 1600x900 grid view: road far ahead, fence and stand edges
const CROPS := {"road far ahead": Rect2i(560, 440, 480, 200), "fence and stand edges": Rect2i(1080, 300, 480, 200)}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var dir := args[0] if args.size() > 0 else ProjectSettings.globalize_path("res://").path_join("../../build-light")
	_sheet(dir)
	_crops(dir)
	quit(0)


func _load(path: String) -> Image:
	if not FileAccess.file_exists(path):
		return null
	var img := Image.load_from_file(path)
	if img != null:
		img.convert(Image.FORMAT_RGB8)
	return img


## Text drawn as blocks would be unreadable; rows are labelled with a tiny
## built-in bitmap font of the letters used.
const GLYPHS := {
	"a": ["0110", "1001", "1111", "1001", "1001"], "b": ["1110", "1001", "1110", "1001", "1110"],
	"d": ["1110", "1001", "1001", "1001", "1110"], "e": ["1111", "1000", "1110", "1000", "1111"],
	"f": ["1111", "1000", "1110", "1000", "1000"], "g": ["0111", "1000", "1011", "1001", "0111"],
	"h": ["1001", "1001", "1111", "1001", "1001"], "i": ["111", "010", "010", "010", "111"],
	"l": ["1000", "1000", "1000", "1000", "1111"], "m": ["10001", "11011", "10101", "10001", "10001"],
	"o": ["0110", "1001", "1001", "1001", "0110"], "r": ["1110", "1001", "1110", "1010", "1001"],
	"t": ["11111", "00100", "00100", "00100", "00100"], "u": ["1001", "1001", "1001", "1001", "0110"],
	"w": ["10001", "10001", "10101", "11011", "10001"], "c": ["0111", "1000", "1000", "1000", "0111"],
	"n": ["1001", "1101", "1011", "1001", "1001"], "s": ["0111", "1000", "0110", "0001", "1110"],
	"k": ["1001", "1010", "1100", "1010", "1001"], "p": ["1110", "1001", "1110", "1000", "1000"],
	"y": ["10001", "01010", "00100", "00100", "00100"], "x": ["1001", "0110", "0110", "0110", "1001"],
	" ": ["00", "00", "00", "00", "00"],
}


func _text(img: Image, at: Vector2i, text: String, scale: int = 3) -> void:
	var x := at.x
	for ch in text.to_lower():
		var g: Array = GLYPHS.get(ch, GLYPHS[" "])
		for row in g.size():
			var line: String = g[row]
			for col in line.length():
				if line[col] == "1":
					img.fill_rect(Rect2i(x + col * scale, at.y + row * scale, scale, scale), Color(0.95, 0.95, 0.95))
		x += (String(g[0]).length() + 1) * scale


func _sheet(dir: String) -> void:
	var sheet := Image.create(LABEL_W + THUMB.x * VIEWS.size(), THUMB.y * ROWS.size(), false, Image.FORMAT_RGB8)
	sheet.fill(Color(0.08, 0.08, 0.09))
	for r in ROWS.size():
		var set_name: String = ROWS[r][0]
		var tier: String = ROWS[r][1]
		_text(sheet, Vector2i(10, r * THUMB.y + 90), set_name)
		_text(sheet, Vector2i(10, r * THUMB.y + 115), tier)
		for v in VIEWS.size():
			var name: String = "%s_%s.png" % [tier, VIEWS[v]] if VIEWS[v] != "hero" else "%s_hero.png" % tier
			var img := _load(dir.path_join(set_name).path_join(name))
			if img == null:
				continue
			img.resize(THUMB.x - 4, THUMB.y - 4, Image.INTERPOLATE_LANCZOS)
			sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i(LABEL_W + v * THUMB.x + 2, r * THUMB.y + 2))
	sheet.save_png(dir.path_join("contact_sheet.png"))
	print("saved " + dir.path_join("contact_sheet.png"))


func _crops(dir: String) -> void:
	var tiers := ["low", "medium", "high", "ultra"]
	var w := 0
	for c: String in CROPS:
		w += (CROPS[c] as Rect2i).size.x + 8
	var h := 0
	for c: String in CROPS:
		h = maxi(h, (CROPS[c] as Rect2i).size.y)
	var sheet := Image.create(LABEL_W + w, (h + 8) * tiers.size(), false, Image.FORMAT_RGB8)
	sheet.fill(Color(0.08, 0.08, 0.09))
	for t in tiers.size():
		_text(sheet, Vector2i(10, t * (h + 8) + h / 2 - 8), tiers[t])
		var img := _load(dir.path_join("after").path_join("%s_1_grid.png" % tiers[t]))
		if img == null:
			continue
		var x := LABEL_W
		for c: String in CROPS:
			var rect: Rect2i = CROPS[c]
			sheet.blit_rect(img, rect, Vector2i(x, t * (h + 8)))
			x += rect.size.x + 8
	sheet.save_png(dir.path_join("crops_sharpness.png"))
	print("saved " + dir.path_join("crops_sharpness.png"))
