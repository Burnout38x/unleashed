extends RefCounted
## What the home screen shows, apart from how it looks: the car you drive (name, level, rating, paint),
## what Continue does next with its rating verdict, and today's Daily Run. Everything is looked up at run
## time, so Home works while the story, daily or economy slices are missing.

const Data := preload("res://games/unleashed/ui/menus/game_data.gd")
const GarageData := preload("res://games/unleashed/garage/garage_data.gd")
const Rating := preload("res://games/unleashed/rating/rating.gd")
const STORY := "res://games/unleashed/story/story.gd"
const DAILY := "res://games/unleashed/daily/daily_run.gd"


## {id, name, level, rating, paint (a Color, alpha 0 = stock), paint_name}
static func car() -> Dictionary:
	var id := Data.selected_car()
	var c := GarageData.car(id)
	if c.is_empty():
		id = "blade"
		c = GarageData.car(id)
	var worn := GarageData.equipped(id)
	var wearing := not worn.is_empty() and Data.owns("cosmetic", worn)
	var paint := Color(0, 0, 0, 0)
	var paint_name := "Stock paint"
	if wearing:
		paint = GarageData.colour_of(worn)
		for p: Dictionary in GarageData.paints(id):
			if str(p["id"]) == worn:
				paint_name = str(p["name"])
	return {"id": id, "name": str(c.get("name", id.capitalize())), "level": str(c.get("level", "common")),
			"rating": GarageData.rating(id), "paint": paint, "paint_name": paint_name}


## What Continue opens: {kind ("story", "career", "garage"), id, title, line, race_rating, car_rating, tone, words, colour}.
## Story first (the next open mission), then the first Career event without a star, else the garage.
static func next_step() -> Dictionary:
	var mine := car()
	var out := {"kind": "career", "id": "", "title": "Career", "line": "Pick an event", "race_rating": 0,
			"car_rating": int(mine["rating"]), "tone": "", "words": "", "colour": Color.WHITE}
	if ResourceLoader.exists(STORY):
		var story: Object = (load(STORY) as Script).call("shared")
		var id := str(story.call("next_mission"))
		if not id.is_empty() and bool(story.call("mission_open", id)) and bool(story.call("playable", id)):
			var m: Dictionary = story.call("mission", id)
			out.kind = "story"
			out.id = id
			out.title = str(m.get("title", ""))
			out.line = "Chapter %d" % int(m.get("chapter", 1))
			var view: Dictionary = story.call("race_view", id, str(mine["id"]))
			if not view.is_empty():
				_verdict(out, view)
			return out
	for d in range(1, Data.DISTRICTS + 1):
		if not Data.district_unlocked(d):
			continue
		for i in range(1, Data.EVENTS_PER_DISTRICT + 1):
			if Data.event_stars(d, i) == 0:
				var eid := str(Data.event_id(d, i))
				out.id = eid
				out.title = "District %d, event %d" % [d, i]
				out.line = "Career"
				var race: Dictionary = Rating.race_for_event(eid)
				if not race.is_empty():
					_verdict(out, Rating.compare(int(mine["rating"]), int(race["rating"])).merged({"race_rating": int(race["rating"]), "car_rating": int(mine["rating"])}))
				return out
	return out


static func _verdict(out: Dictionary, v: Dictionary) -> void:
	out.race_rating = int(v["race_rating"])
	out.car_rating = int(v["car_rating"])
	out.tone = str(v["tone"])
	out.words = str(v["words"])
	out.colour = v["colour"]


## Today's Daily Run card (daily/daily_run.gd card()), or {} when that slice is missing.
static func daily() -> Dictionary:
	if not ResourceLoader.exists(DAILY):
		return {}
	var script := load(DAILY) as Script
	var profile := Data.profile_data()
	var unix := int(script.call("now"))
	var cal: Variant = profile.get("calendar", {})
	var day := int(script.call("today", cal if cal is Dictionary else {}, unix))
	var ev: Dictionary = script.call("event", day)
	return script.call("card", profile, ev, unix)
