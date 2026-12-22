extends RefCounted
## The one rule for "can players be sent to this place": it has a track.json that does not say
## "unfinished": true. A place still built from grey boxes carries that flag, so no list the game
## offers (Quick race, Versus, Daily Run, Career, Time attack, Odyssey trials, Story) shows it.
##   const PlaceReady := preload("res://games/unleashed/story/place_ready.gd")
##   PlaceReady.in_dir("res://games/unleashed/tracks/kiln")   # bool
##   PlaceReady.track("kiln")                                 # bool, by track id under tracks/

const TRACKS := "res://games/unleashed/tracks/"


## True when <dir>/track.json exists, reads as JSON and is not flagged unfinished.
static func in_dir(dir: String) -> bool:
	var path := dir.path_join("track.json")
	if not FileAccess.file_exists(path):
		return false
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return not (data is Dictionary and bool((data as Dictionary).get("unfinished", false)))


static func track(id: String) -> bool:
	return in_dir(TRACKS + id)
