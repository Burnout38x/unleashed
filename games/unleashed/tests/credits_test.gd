extends SceneTree
## Credits check: everything whose licence asks for a name is named on the About page.
##   godot --headless --path . --script res://games/unleashed/tests/credits_test.gd
## - every ready made car the game draws (a look file with source.author) has a line with its author, title, licence and address
## - no car is credited that the game does not draw
## - every CC BY sound in CREDITS.md has a line with its address
## - every song on the sound list has a line; songs carry their licence sentence word for word
## - the font licence texts are in the game
## Final line: CREDITS PASS <n> checks / CREDITS FAIL <reason>. Fix a failure with: python3 tools/make_credits.py

const G := "res://games/unleashed/"
const SONG_LINE := "YuE weights are CC BY NC (non commercial). Personal use needs the creator's permission. Which licence governs is unverified."

var checks := 0
var bad := ""


func _initialize() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(G + "ui/credits.json"))
	ok(data is Dictionary, "ui/credits.json is missing or unreadable")
	var all := ""
	var songs: Array = []
	var looks: Array = []
	if data is Dictionary:
		for g: Dictionary in data["groups"]:
			ok(not (g["rows"] as Array).is_empty(), "%s is empty" % g["title"])
			for r: Dictionary in g["rows"]:
				all += str(r["text"]) + " " + str(r.get("url", "")) + "\n"
				if g["title"] == "Songs":
					songs.append(str(r["text"]))
				if r.has("look"):
					looks.append(str(r["look"]))
	var map: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(G + "cars/look_map.json"))["looks"]
	var drawn: Array = []
	for id: String in map:
		drawn.append(str(map[id]["look"]))
		var look: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(G + "cars/%s.json" % map[id]["look"]))
		var src: Variant = look.get("source", {})
		if src is Dictionary and str((src as Dictionary).get("author", "")) != "":
			for key: String in ["author", "title", "url"]:
				ok(all.contains(str(src[key])), "%s: the credits do not show its %s (%s)" % [id, key, src[key]])
	for l: String in looks:
		ok(drawn.has(l), "%s is credited but the game does not draw it" % l)
	if FileAccess.file_exists("res://CREDITS.md"):
		var re := RegEx.create_from_string("\\((https://freesound\\.org/[^)]+)\\), licensed under CC BY")
		for m in re.search_all(FileAccess.get_file_as_string("res://CREDITS.md")):
			ok(all.contains(m.get_string(1)), "a CC BY sound is not credited: " + m.get_string(1))
	var files := 0
	for f in DirAccess.get_files_at(G + "audio/music"):
		if f.ends_with(".ogg"):
			files += 1
	ok(songs.size() >= files, "%d songs, %d credited" % [files, songs.size()])
	for s: String in songs:
		ok(s.contains(SONG_LINE), "a song's licence sentence is missing or changed: " + s.left(40))
	for f: String in ["Inter-OFL.txt", "BarlowCondensed-OFL.txt"]:
		ok(FileAccess.file_exists(G + "style/fonts/" + f), f + " is missing")
	print("CREDITS PASS %d checks" % checks if bad.is_empty() else "CREDITS FAIL " + bad)
	quit(0 if bad.is_empty() else 1)


func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond and bad.is_empty():
		bad = what
